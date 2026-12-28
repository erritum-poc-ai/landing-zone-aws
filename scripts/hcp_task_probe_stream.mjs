/*
 * OFFLINE PROOF OF CONCEPT ONLY — not deployable or production ready.
 *
 * Demonstrates the API Gateway REST STREAM / Lambda InvokeWithResponseStream
 * shape with the runtime's streamifyResponse and HttpResponseStream.from.
 * Both the signing-key loader and HCP transport are REQUIRED injections; this
 * module supplies neither AWS SDK integration nor network access.
 *
 * The writable's local completion precedes GET and PATCH, which are awaited
 * before the handler resolves. Local completion does NOT prove remote receipt
 * of the HTTP 200 or its ordering relative to the callback. API Gateway test
 * invocation may buffer. HCP registration's test POST shape/signing and actual
 * interoperability are unverified; unsigned requests are never accepted.
 * Post-acknowledgement failures cannot change the HTTP response. No durable
 * retry, deduplication, replay protection, or delivery guarantee is provided.
 *
 * A future real transport must enforce HTTPS to HOST only, never follow
 * redirects, enforce timeout and MAX_RESPONSE while reading (not after
 * buffering), honor AbortSignal, and avoid logging credentials, URLs or bodies.
 * It must send Authorization: Bearer <token> and Accept: application/vnd.api+json,
 * plus Content-Type: application/vnd.api+json for PATCH. These requirements
 * are not implemented or verified by this offline prototype.
 * Timeouts bound awaited I/O, not synchronous parsing or non-cooperative
 * injected functions. Fixed return markers help offline tests only; a streaming client cannot use
 * them to observe post-acknowledgement success or failure.
 * An injected registration-only mode acknowledges signed bodies without
 * starting work. It is offline-only, must never be used with an associated run
 * task, and does not prove that HCP's registration POST is signed or nonempty.
 * No configuration here authorizes deployment or HCP/AWS changes.
 */
import { createHmac, timingSafeEqual } from 'node:crypto';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { TextDecoder } from 'node:util';

export const HOST = 'app.terraform.io';
export const MAX_BODY = 131072;
export const MAX_RESPONSE = 1048576;
const TIMEOUT_MS = 5000;
const ID = '[A-Za-z0-9]{16}';
const namePattern = /^[A-Za-z0-9_-]{1,90}(?![\s\S])/;
const workspacePattern = new RegExp(`^ws-${ID}(?![\\s\\S])`);
const runPattern = new RegExp(`^run-${ID}(?![\\s\\S])`);
const taskPattern = new RegExp(`^taskrs-${ID}(?![\\s\\S])`);
const callbackPattern = /^\/api\/v2\/task-results\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/callback(?![\s\S])/;
const tokenPattern = /^[A-Za-z0-9._~+/-]{1,4096}={0,2}(?![\s\S])/;
const object = x => x !== null && typeof x === 'object' && !Array.isArray(x);
const invalid = () => { throw new Error('Invalid'); };

// JSON.parse silently accepts duplicate keys. Scan the JSON grammar first,
// checking decoded key names at every nesting level and limiting depth.
function strictJson(raw) {
  const s = new TextDecoder('utf-8', { fatal: true }).decode(raw);
  let i = 0;
  const ws = () => { while (/[\x20\t\r\n]/.test(s[i] ?? '\0')) i++; };
  const string = () => {
    if (s[i] !== '"') invalid();
    const start = i++;
    while (i < s.length) {
      if (s[i] === '"') { i++; return JSON.parse(s.slice(start, i)); }
      if (s[i] === '\\') i++;
      i++;
    }
    invalid();
  };
  const value = depth => {
    if (depth > 32) invalid();
    ws();
    if (s[i] === '{') {
      i++; ws();
      const keys = new Set();
      if (s[i] === '}') { i++; return; }
      for (;;) {
        ws(); const key = string();
        if (keys.has(key)) invalid();
        keys.add(key); ws();
        if (s[i++] !== ':') invalid();
        value(depth + 1); ws();
        if (s[i] === '}') { i++; return; }
        if (s[i++] !== ',') invalid();
      }
    }
    if (s[i] === '[') {
      i++; ws();
      if (s[i] === ']') { i++; return; }
      for (;;) {
        value(depth + 1); ws();
        if (s[i] === ']') { i++; return; }
        if (s[i++] !== ',') invalid();
      }
    }
    if (s[i] === '"') { string(); return; }
    const match = /^(?:true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)/.exec(s.slice(i));
    if (!match) invalid();
    i += match[0].length;
  };
  value(0); ws();
  if (i !== s.length) invalid();
  return JSON.parse(s);
}

function requestBytes(event) {
  if (!object(event) || !object(event.headers) || Object.keys(event.headers).length > 64) invalid();
  const signatures = [];
  for (const [key, value] of Object.entries(event.headers)) {
    if (key.length > 128 || typeof value !== 'string' || value.length > 8192) invalid();
    if (key.toLowerCase() === 'x-tfc-task-signature') signatures.push(value);
  }
  if (event.multiValueHeaders != null) {
    if (!object(event.multiValueHeaders) || Object.keys(event.multiValueHeaders).length > 64) invalid();
    let seen = 0;
    for (const [key, values] of Object.entries(event.multiValueHeaders)) {
      if (key.length > 128 || !Array.isArray(values) || values.length < 1 || values.length > 8 || values.some(v => typeof v !== 'string' || v.length > 8192)) invalid();
      if (key.toLowerCase() === 'x-tfc-task-signature') {
        if (++seen !== 1 || values.length !== 1 || signatures.length !== 1 || values[0] !== signatures[0]) invalid();
      }
    }
  }
  if (signatures.length !== 1 || !/^[0-9a-f]{128}(?![\s\S])/.test(signatures[0])) invalid();
  const encoded = event.isBase64Encoded ?? false;
  if (typeof encoded !== 'boolean' || typeof event.body !== 'string' || event.body.length > MAX_BODY * 2) invalid();
  let raw;
  if (encoded) {
    if (!/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(event.body)) invalid();
    raw = Buffer.from(event.body, 'base64');
    if (raw.toString('base64') !== event.body) invalid();
  } else {
    raw = Buffer.from(event.body, 'utf8');
    // Reject replacement of malformed UTF-16: original bytes cannot be recovered.
    if (raw.toString('utf8') !== event.body) invalid();
  }
  if (!raw.length || raw.length > MAX_BODY) invalid();
  return { raw, signature: Buffer.from(signatures[0], 'hex') };
}

function validateConfig(config) {
  if (!object(config) || typeof config.organization !== 'string' || !namePattern.test(config.organization) ||
      typeof config.workspace !== 'string' || !namePattern.test(config.workspace) ||
      typeof config.workspaceId !== 'string' || !workspacePattern.test(config.workspaceId)) invalid();
}

function validatePayload(raw, config) {
  const p = strictJson(raw);
  if (!object(p) || p.payload_version !== 1 || p.stage !== 'post_apply' || p.is_speculative !== false ||
      p.organization_name !== config.organization || p.workspace_name !== config.workspace || p.workspace_id !== config.workspaceId ||
      typeof p.run_id !== 'string' || !runPattern.test(p.run_id) || typeof p.task_result_id !== 'string' || !taskPattern.test(p.task_result_id) ||
      typeof p.access_token !== 'string' || !tokenPattern.test(p.access_token) || typeof p.task_result_callback_url !== 'string') invalid();
  const prefix = `https://${HOST}`;
  if (!p.task_result_callback_url.startsWith(prefix + '/')) invalid();
  const path = p.task_result_callback_url.slice(prefix.length);
  if (!callbackPattern.test(path)) invalid();
  return { runId: p.run_id, token: p.access_token, path };
}

async function bounded(operation, timeoutMs) {
  const controller = new AbortController();
  let timer;
  try {
    return await Promise.race([
      Promise.resolve().then(() => operation(controller.signal)),
      new Promise((_, reject) => { timer = setTimeout(() => { controller.abort(); reject(new Error('Timeout')); }, timeoutMs); }),
    ]);
  } finally { clearTimeout(timer); }
}

async function respond(stream, runtime, status, timeoutMs) {
  const response = runtime.HttpResponseStream.from(stream, {
    statusCode: status, headers: { 'content-type': 'text/plain; charset=utf-8' },
  });
  await bounded(signal => pipeline(Readable.from([status === 200 ? 'Accepted' : 'Rejected']), response, { signal }), timeoutMs);
  // A destroyed stream can close without ever reaching writable finish.
  if (response.writableFinished !== true) invalid();
}

function validMetadata(status, data, runId, workspaceId) {
  if (status !== 200) return false;
  const parsed = strictJson(data);
  const run = parsed?.data;
  const workspace = run?.relationships?.workspace?.data;
  return object(run) && run.type === 'runs' && run.id === runId && object(run.attributes) &&
    object(workspace) && workspace.type === 'workspaces' && workspace.id === workspaceId &&
    typeof run.attributes.source === 'string' && run.attributes.source.length > 0 && typeof run.attributes['is-destroy'] === 'boolean';
}

// The injected request accepts {host, method, path, token, body, signal} and
// returns {status, body: Buffer}. It must enforce the bounds described above.
async function request(transport, timeoutMs, method, path, token, body) {
  const result = await bounded(signal => transport({ host: HOST, method, path, token, body, signal }), timeoutMs);
  if (!object(result) || !Number.isInteger(result.status) || !Buffer.isBuffer(result.body) || result.body.length > MAX_RESPONSE) invalid();
  return result;
}

/** Supply a runtime (e.g. awslambda), config, loadSecret(signal), and transport.
 * Returns a streamifyResponse-wrapped handler; nothing is exported as a live handler.
 */
export function createProbe({ runtime, config, loadSecret, transport, timeoutMs = TIMEOUT_MS, registrationOnly = false }) {
  validateConfig(config);
  if (!object(runtime) || typeof runtime.streamifyResponse !== 'function' || typeof runtime.HttpResponseStream?.from !== 'function' ||
      typeof loadSecret !== 'function' || typeof transport !== 'function' || typeof registrationOnly !== 'boolean' ||
      !Number.isInteger(timeoutMs) || timeoutMs < 1 || timeoutMs > TIMEOUT_MS) invalid();
  // Snapshot configuration so callers cannot mutate expected identity mid-flight.
  const expected = { organization: config.organization, workspace: config.workspace, workspaceId: config.workspaceId };
  return runtime.streamifyResponse(async (event, stream) => {
    let payload;
    let raw;
    let signature;
    try {
      ({ raw, signature } = requestBytes(event));
    } catch {
      try { await respond(stream, runtime, 400, timeoutMs); } catch { /* no logs */ }
      return 'rejected';
    }
    let secret;
    try {
      secret = await bounded(signal => loadSecret(signal), timeoutMs);
      if (typeof secret !== 'string' || Buffer.byteLength(secret, 'utf8') < 32 || Buffer.byteLength(secret, 'utf8') > 4096) invalid();
    } catch {
      try { await respond(stream, runtime, 503, timeoutMs); } catch { /* no logs */ }
      return 'unavailable';
    }
    try {
      const digest = createHmac('sha512', secret).update(raw).digest();
      if (!timingSafeEqual(digest, signature)) invalid();
    } catch {
      try { await respond(stream, runtime, 400, timeoutMs); } catch { /* no logs */ }
      return 'rejected';
    }
    if (registrationOnly) {
      try { await respond(stream, runtime, 200, timeoutMs); } catch { return 'stream_failed'; }
      return 'registration_ack';
    }
    try {
      payload = validatePayload(raw, expected);
    } catch {
      try { await respond(stream, runtime, 400, timeoutMs); } catch { /* no logs */ }
      return 'rejected';
    }
    try { await respond(stream, runtime, 200, timeoutMs); } catch { return 'stream_failed'; }
    let passed = false;
    try {
      const res = await request(transport, timeoutMs, 'GET', `/api/v2/runs/${payload.runId}`, payload.token);
      passed = validMetadata(res.status, res.body, payload.runId, expected.workspaceId);
    } catch { /* callback reports failure without exposing exception */ }
    const body = Buffer.from(JSON.stringify({ data: { type: 'task-results', attributes: {
      status: passed ? 'passed' : 'failed', message: passed ? 'Credential capability probe passed' : 'Credential capability probe failed',
    } } }));
    try {
      const result = await request(transport, timeoutMs, 'PATCH', payload.path, payload.token, body);
      if (result.status !== 200) return 'callback_failed';
    } catch { return 'callback_failed'; }
    return passed ? 'probe_passed' : 'probe_failed';
  });
}
