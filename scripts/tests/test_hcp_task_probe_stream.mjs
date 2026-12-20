import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { Writable } from 'node:stream';
import { createProbe, HOST, MAX_BODY, MAX_RESPONSE } from '../hcp_task_probe_stream.mjs';

const KEY = 'synthetic-signing-key-for-tests-only-0000';
const TOKEN = 'synthetic.token-value';
const RUN = 'run-abcdefghijklmnop';
const WORKSPACE = 'ws-abcdefghijklmnop';
const PATH = '/api/v2/task-results/5ea8d46c-2ceb-42cd-83f2-82e54697bddd/callback';
const CONFIG = { organization: 'example', workspace: 'test', workspaceId: WORKSPACE };
const metadata = () => Buffer.from(JSON.stringify({ data: { id: RUN, type: 'runs', attributes: { source: 'api', 'is-destroy': false }, relationships: { workspace: { data: { type: 'workspaces', id: WORKSPACE } } } } }));
const payload = () => ({ payload_version: 1, stage: 'post_apply', is_speculative: false, organization_name: 'example', workspace_name: 'test', workspace_id: WORKSPACE, run_id: RUN, task_result_id: 'taskrs-abcdefghijklmnop', access_token: TOKEN, task_result_callback_url: `https://${HOST}${PATH}` });
function signed(raw, encoded = false) {
  const bytes = Buffer.isBuffer(raw) ? raw : Buffer.from(raw);
  return { headers: { 'X-TFC-Task-Signature': createHmac('sha512', KEY).update(bytes).digest('hex') }, body: encoded ? bytes.toString('base64') : bytes.toString('utf8'), isBase64Encoded: encoded };
}
const event = (p = payload(), encoded = false) => signed(JSON.stringify(p), encoded);
const deferred = () => { let resolve; const promise = new Promise(r => { resolve = r; }); return { promise, resolve }; };
const tick = () => new Promise(resolve => setImmediate(resolve));

function setup({ transport, loadSecret = async () => KEY, timeoutMs = 200, stream, runtime, registrationOnly = false } = {}) {
  const calls = [];
  const capture = { status: null, body: '' };
  const output = stream ?? new Writable({ write(chunk, _encoding, done) { capture.body += chunk; done(); } });
  const runtimeFake = runtime ?? {
    streamifyResponse(fn) { return fn; },
    HttpResponseStream: { from(s, info) { capture.status = info.statusCode; return s; } },
  };
  const handler = createProbe({ runtime: runtimeFake, config: CONFIG, loadSecret, timeoutMs, registrationOnly, transport: async request => {
    calls.push(request);
    return transport ? transport(request) : { status: 200, body: request.method === 'GET' ? metadata() : Buffer.alloc(0) };
  } });
  return { handler, output, capture, calls };
}
async function run(e, options) {
  const t = setup(options);
  t.outcome = await t.handler(e, t.output, {});
  return t;
}

for (const encoded of [false, true]) {
  test(`signed request probes metadata and sends callback (base64=${encoded})`, async () => {
    const t = await run(event(payload(), encoded));
    assert.deepEqual(t.capture, { status: 200, body: 'Accepted' });
    assert.equal(t.outcome, 'probe_passed');
    assert.deepEqual(t.calls.map(({ method, host, path }) => ({ method, host, path })), [
      { method: 'GET', host: HOST, path: `/api/v2/runs/${RUN}` },
      { method: 'PATCH', host: HOST, path: PATH },
    ]);
    assert.equal(t.calls[0].token, TOKEN);
    assert.equal(t.calls[1].token, TOKEN);
    assert.deepEqual(JSON.parse(t.calls[1].body), { data: { type: 'task-results', attributes: {
      status: 'passed', message: 'Credential capability probe passed',
    } } });
  });
}

test('accepts independently generated synthetic HMAC fixture', async () => {
  // Fixture generated independently with Python's standard hmac implementation.
  const signature = 'ee8158fda3bc34ded3c805343309b0ecba865f1a0b2379925f4f60219a115791b9a4625adeae250a9dbe72acd71b5764529461af99c6c521eaabbb5fdb034a50';
  const e = { headers: { 'X-TFC-Task-Signature': signature }, body: JSON.stringify(payload()), isBase64Encoded: false };
  const t = await run(e);
  assert.equal(t.capture.status, 200);
  assert.equal(t.outcome, 'probe_passed');
});

test('local stream completion precedes GET and PATCH; handler awaits callback', async () => {
  const finishGate = deferred();
  const callbackGate = deferred();
  const order = [];
  let responseBody = '';
  const output = new Writable({
    write(chunk, _encoding, done) { responseBody += chunk; done(); },
    final(done) { order.push('end-called'); finishGate.promise.then(() => { order.push('local-finish'); done(); }); },
  });
  const t = setup({ stream: output, transport: async ({ method }) => {
    order.push(method);
    if (method === 'PATCH') await callbackGate.promise;
    return { status: 200, body: method === 'GET' ? metadata() : Buffer.alloc(0) };
  } });
  let returned = false;
  const pending = t.handler(event(), output).then(() => { returned = true; order.push('handler-return'); });
  await tick();
  assert.deepEqual(order, ['end-called']);
  assert.equal(t.capture.status, 200);
  assert.equal(responseBody, 'Accepted');
  finishGate.resolve();
  await tick();
  assert.deepEqual(order, ['end-called', 'local-finish', 'GET', 'PATCH']);
  assert.equal(returned, false);
  callbackGate.resolve();
  await pending;
  assert.deepEqual(order, ['end-called', 'local-finish', 'GET', 'PATCH', 'handler-return']);
});

test('offline registration-only mode acknowledges signed requests without processing', async () => {
  for (const candidate of [signed('{}'), signed('{}', true), signed('not-json'), event()]) {
    const t = await run(candidate, { registrationOnly: true });
    assert.deepEqual(t.capture, { status: 200, body: 'Accepted' });
    assert.equal(t.outcome, 'registration_ack');
    assert.equal(t.calls.length, 0);
  }
  const unsigned = signed('{}');
  unsigned.headers = {};
  const tampered = signed('{}');
  tampered.body += ' ';
  for (const candidate of [unsigned, tampered]) {
    const rejected = await run(candidate, { registrationOnly: true });
    assert.equal(rejected.capture.status, 400);
    assert.equal(rejected.calls.length, 0);
  }
  const unavailable = await run(signed('{}'), {
    registrationOnly: true, loadSecret: async () => { throw new Error(TOKEN); },
  });
  assert.equal(unavailable.capture.status, 503);
  assert.equal(unavailable.calls.length, 0);
  assert.equal(unavailable.capture.body.includes(TOKEN), false);
});

test('invalid or absent signatures and modified raw body cannot trigger a request', async () => {
  const missing = event(); missing.headers = {};
  const tampered = event(); tampered.body += ' ';
  const wrong = event(); wrong.headers['X-TFC-Task-Signature'] = '0'.repeat(128);
  const newline = event(); newline.headers['X-TFC-Task-Signature'] += '\n';
  const duplicate = event(); duplicate.headers['x-tfc-task-signature'] = duplicate.headers['X-TFC-Task-Signature'];
  const multi = event(); multi.multiValueHeaders = { 'x-tfc-task-signature': [multi.headers['X-TFC-Task-Signature'], 'other'] };
  for (const e of [missing, tampered, wrong, newline, duplicate, multi]) {
    const t = await run(e);
    assert.deepEqual(t.capture, { status: 400, body: 'Rejected' });
    assert.equal(t.calls.length, 0);
  }
});

test('strict identity, stage, token and exact callback path checks', async () => {
  const changes = {
    payload_version: true, stage: 'pre_apply', is_speculative: true, organization_name: 'other', workspace_name: 'other',
    workspace_id: 'ws-bad', run_id: '../evil', task_result_id: 'invalid', access_token: 'bad\r\ntoken',
  };
  for (const [field, value] of Object.entries(changes)) {
    const t = await run(event({ ...payload(), [field]: value }));
    assert.equal(t.capture.status, 400, field); assert.equal(t.calls.length, 0, field);
  }
  for (const suffix of ['', ':443', '.evil.test']) {
    const t = await run(event({ ...payload(), task_result_callback_url: `http${suffix ? 's' : ''}://${HOST}${suffix}${PATH}` }));
    assert.equal(t.capture.status, 400); assert.equal(t.calls.length, 0);
  }
  for (const url of [`https://user@${HOST}${PATH}`, `https://${HOST}${PATH}?x=1`, `https://${HOST}${PATH}#x`, `https://${HOST}${PATH}\n`, `https://${HOST}/api/v2/runs/x`]) {
    const t = await run(event({ ...payload(), task_result_callback_url: url }));
    assert.equal(t.capture.status, 400); assert.equal(t.calls.length, 0);
  }
  const missing = payload(); delete missing.is_speculative;
  assert.equal((await run(event(missing))).calls.length, 0);
});

test('malformed JSON, duplicate decoded keys, invalid encoding and size reject', async () => {
  const text = JSON.stringify(payload());
  const duplicate = text.slice(0, -1) + ',"st\\u0061ge":"post_apply"}';
  const nestedDuplicate = text.slice(0, -1) + ',"extra":{"a":1,"a":2}}';
  const events = [signed(duplicate), signed(nestedDuplicate), signed(text + ' trailing'), signed(Buffer.from([0xff]), true)];
  const malformed64 = event(payload(), true); malformed64.body += '!'; events.push(malformed64);
  const oversized = event(); oversized.body = 'x'.repeat(MAX_BODY * 2 + 1); events.push(oversized);
  const flag = event(); flag.isBase64Encoded = 'false'; events.push(flag);
  for (const e of events) {
    const t = await run(e); assert.equal(t.capture.status, 400); assert.equal(t.calls.length, 0);
  }
});

test('stream error, premature close and stream timeout cannot trigger metadata or callback', async () => {
  for (const output of [
    new Writable({ write(_chunk, _enc, done) { done(new Error(TOKEN)); } }),
    new Writable({ write(_chunk, _enc, done) { this.destroy(); done(); } }),
    new Writable({ write(_chunk, _enc, _done) {} }),
  ]) {
    const t = setup({ stream: output, timeoutMs: 20 });
    await t.handler(event(), output);
    assert.equal(t.calls.length, 0);
  }
});

test('bad metadata, oversized body, non-200, and timeout yield failed callback', async () => {
  const cases = [
    { status: 403, body: Buffer.alloc(0) },
    { status: 302, body: Buffer.alloc(0) },
    { status: 200, body: Buffer.alloc(MAX_RESPONSE + 1) },
    { status: 200, body: Buffer.from('{') },
    { status: 200, body: Buffer.from(JSON.stringify({ data: { type: 'runs', id: RUN,
      attributes: { source: 'api', 'is-destroy': 0 },
      relationships: { workspace: { data: { type: 'workspaces', id: WORKSPACE } } },
    } })) },
    { status: 200, body: Buffer.from(JSON.stringify({ data: { type: 'runs', id: RUN,
      attributes: { source: 'api', 'is-destroy': false },
      relationships: { workspace: { data: { type: 'workspaces', id: 'ws-1234567890abcdef' } } },
    } })) },
    { status: 200, body: Buffer.from('{"data":{"type":"runs","id":"run-abcdefghijklmnop","attributes":{"source":"api","source":"api","is-destroy":false}}}') },
    null,
  ];
  for (const result of cases) {
    let aborted = false;
    const t = await run(event(), { timeoutMs: 15, transport: ({ method, signal }) => {
      if (method === 'PATCH') return { status: 200, body: Buffer.alloc(0) };
      if (result !== null) return result;
      signal.addEventListener('abort', () => { aborted = true; });
      return new Promise(() => {});
    } });
    assert.equal(t.calls.length, 2);
    assert.equal(JSON.parse(t.calls[1].body).data.attributes.status, 'failed');
    if (result === null) assert.equal(aborted, true);
  }
});

test('missing and malformed workspace relationships fail closed', async () => {
  const relationships = [undefined, null, [], {}, { workspace: null }, { workspace: { data: null } },
    { workspace: { data: { type: 'other', id: WORKSPACE } } },
    { workspace: { data: { type: 'workspaces' } } }];
  for (const relation of relationships) {
    const body = Buffer.from(JSON.stringify({ data: { id: RUN, type: 'runs',
      attributes: { source: 'api', 'is-destroy': false }, relationships: relation } }));
    const t = await run(event(), { transport: async ({ method }) => ({ status: 200,
      body: method === 'GET' ? body : Buffer.alloc(0) }) });
    assert.equal(JSON.parse(t.calls[1].body).data.attributes.status, 'failed');
  }
});

test('near-limit metadata remains bounded and is parsed', async () => {
  const large = Buffer.from(JSON.stringify({ data: { id: RUN, type: 'runs', attributes: {
    source: 'api', 'is-destroy': false, padding: 'x'.repeat(MAX_RESPONSE - 512),
  }, relationships: { workspace: { data: { type: 'workspaces', id: WORKSPACE } } } } }));
  assert.ok(large.length < MAX_RESPONSE);
  const t = await run(event(), { transport: async ({ method }) => ({
    status: 200, body: method === 'GET' ? large : Buffer.alloc(0),
  }) });
  assert.equal(t.outcome, 'probe_passed');
});

test('non-200 callback and callback exception are not reported as success', async () => {
  for (const failure of ['status', 'exception']) {
    const t = await run(event(), { transport: ({ method }) => {
      if (method === 'GET') return { status: 200, body: metadata() };
      if (failure === 'exception') throw new Error(TOKEN);
      return { status: 403, body: Buffer.alloc(0) };
    } });
    assert.equal(t.capture.status, 200); // Already sent; cannot change it now.
    assert.equal(t.outcome, 'callback_failed');
  }
});

test('secret loader and downstream exceptions do not leak into response or console', async () => {
  const secretText = `${KEY} ${TOKEN} https://${HOST}${PATH} ${'b'.repeat(128)}`;
  const logged = [];
  const originalLog = console.log, originalError = console.error, originalWarn = console.warn;
  console.log = console.error = console.warn = (...args) => logged.push(args.join(' '));
  try {
    const a = await run(event(), { loadSecret: async () => { throw new Error(secretText); } });
    assert.deepEqual(a.capture, { status: 503, body: 'Rejected' });
    assert.equal(a.calls.length, 0);
    const b = await run(event(), { transport: async () => { throw new Error(secretText); } });
    assert.deepEqual(b.capture, { status: 200, body: 'Accepted' });
    assert.equal(b.calls.length, 2);
    assert.deepEqual(logged, []);
    for (const response of [a.capture.body, b.capture.body]) {
      for (const secret of [KEY, TOKEN, PATH, 'b'.repeat(128)]) assert.equal(response.includes(secret), false);
    }
  } finally { console.log = originalLog; console.error = originalError; console.warn = originalWarn; }
});

test('secret loader timeout rejects without network, callback timeout is awaited', async () => {
  const short = await run(event(), { loadSecret: async () => 'too-short' });
  assert.equal(short.capture.status, 503);
  assert.equal(short.calls.length, 0);
  let aborted = false;
  const a = await run(event(), { timeoutMs: 15, loadSecret: signal => {
    signal.addEventListener('abort', () => { aborted = true; }); return new Promise(() => {});
  } });
  assert.equal(aborted, true); assert.equal(a.capture.status, 503); assert.equal(a.calls.length, 0);
  let callbackAborted = false;
  const b = await run(event(), { timeoutMs: 15, transport: ({ method, signal }) => {
    if (method === 'GET') return { status: 200, body: metadata() };
    signal.addEventListener('abort', () => { callbackAborted = true; }); return new Promise(() => {});
  } });
  assert.equal(callbackAborted, true); assert.equal(b.calls.length, 2);
});

test('config is validated and runtime streamifyResponse is used', () => {
  let wrapped = false;
  const runtime = { streamifyResponse(fn) { wrapped = true; return fn; }, HttpResponseStream: { from: s => s } };
  const required = { runtime, config: CONFIG, loadSecret: async () => KEY, transport: async () => ({}) };
  assert.equal(typeof createProbe(required), 'function'); assert.equal(wrapped, true);
  assert.throws(() => createProbe({ ...required, config: { ...CONFIG, workspaceId: WORKSPACE + '\n' } }));
  assert.throws(() => createProbe({ ...required, transport: null }));
  assert.throws(() => createProbe({ ...required, registrationOnly: 'true' }));
});
