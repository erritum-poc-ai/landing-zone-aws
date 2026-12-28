import test from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { PassThrough } from 'node:stream';
import { createSecretLoader, createTransport } from '../hcp_task_probe_transport.mjs';

const host = 'app.terraform.io';
const run = '/api/v2/runs/run-0123456789abcdef';
const callback = '/api/v2/task-results/01234567-89ab-cdef-0123-456789abcdef/callback';
const token = 'sensitive-token';
const args = { host, method: 'GET', path: run, token };
const arn = 'arn:aws:secretsmanager:ap-southeast-2:123456789012:secret:example-Ab12Cd';
const secret = 'sensitive-secret-value-0123456789';
class Command { constructor(input) { this.input = input; } }
function loader(send, overrides = {}) {
  return createSecretLoader({ client: { send }, GetSecretValueCommand: Command, secretArn: arn,
    accountId: '123456789012', region: 'ap-southeast-2', ...overrides });
}
function fake({ status = 200, chunks = [Buffer.from('{}')], hang = false, error = false } = {}) {
  const calls = [];
  const request = (options, cb) => {
    const req = new EventEmitter();
    req.destroy = () => { req.destroyed = true; };
    req.end = body => {
      calls.push({ options, body, req });
      if (hang) return;
      queueMicrotask(() => {
        if (error) { req.emit('error', new Error(`leak ${token}`)); return; }
        const res = new PassThrough();
        res.statusCode = status;
        res.complete = false;
        cb(res);
        for (const chunk of chunks) res.write(chunk);
        res.complete = true;
        res.end();
      });
    };
    return req;
  };
  return { request, calls };
}

test('allowed GET and PATCH use fixed destination and headers', async () => {
  const f = fake(); const transport = createTransport({ request: f.request });
  assert.deepEqual(await transport(args), { status: 200, body: Buffer.from('{}') });
  const body = Buffer.from('{}');
  await transport({ ...args, method: 'PATCH', path: callback, body });
  assert.deepEqual(f.calls[0].options, { protocol: 'https:', hostname: host, port: 443, method: 'GET', path: run,
    headers: { authorization: `Bearer ${token}`, accept: 'application/vnd.api+json' } });
  assert.equal(f.calls[1].options.headers['content-type'], 'application/vnd.api+json');
  assert.deepEqual(f.calls[1].body, body);
});

test('invalid requests never reach request implementation', async () => {
  const f = fake(); const transport = createTransport({ request: f.request });
  for (const changes of [{ host: 'evil.test' }, { host: `${host}:443` }, { path: `${run}?x=1` },
    { path: `${run}#x` }, { path: `${run}\n` }, { path: '/api/v2/runs/run-short' },
    { token: 'secret\r\nheader: x' }, { method: 'POST' }, { method: 'PATCH', path: callback, body: Buffer.alloc(16385) },
    { method: 'PATCH', path: callback.toUpperCase(), body: Buffer.from('{}') }, { body: Buffer.from('x') }]) {
    await assert.rejects(transport({ ...args, ...changes }), /^Error: Request failed$/);
  }
  assert.equal(f.calls.length, 0);
});

test('redirects, streaming overflow and transport errors fail without leakage', async () => {
  for (const config of [{ status: 302 }, { chunks: [Buffer.alloc(1048576), Buffer.alloc(1)] }, { error: true }]) {
    const f = fake(config);
    await assert.rejects(createTransport({ request: f.request })(args), e => e.message === 'Request failed' && !String(e.stack).includes(token));
    assert.equal(f.calls[0].req.destroyed, true);
  }
});

test('fragmented responses are bounded without a chunk list', async () => {
  const chunks = Array.from({ length: 20000 }, () => Buffer.from('x'));
  const f = fake({ chunks });
  const result = await createTransport({ request: f.request })(args);
  assert.equal(result.body.length, chunks.length);
  assert.equal(result.body.toString('utf8'), 'x'.repeat(chunks.length));
});

test('synchronous injected failure and throwing cleanup remain contained', async () => {
  let requestDestroyed = false;
  const request = (_options, callback) => {
    const response = new EventEmitter();
    response.statusCode = 302;
    response.destroy = () => { throw new Error(token); };
    callback(response);
    const req = new EventEmitter();
    req.destroy = () => { requestDestroyed = true; throw new Error(token); };
    return req;
  };
  await assert.rejects(createTransport({ request })(args), e => e.message === 'Request failed' && !String(e.stack).includes(token));
  assert.equal(requestDestroyed, true);
});

test('late response after a timeout is destroyed without processing', async () => {
  let callback;
  const request = (_options, cb) => {
    callback = cb;
    const req = new EventEmitter();
    req.destroy = () => {};
    req.end = () => {};
    return req;
  };
  await assert.rejects(createTransport({ request, timeoutMs: 10 })(args));
  let destroyed = false;
  const late = new EventEmitter();
  late.destroy = () => { destroyed = true; };
  callback(late);
  assert.equal(destroyed, true);
  assert.equal(late.listenerCount('data'), 0);
});

test('timeout and abort destroy requests', async () => {
  const f = fake({ hang: true }); const transport = createTransport({ request: f.request, timeoutMs: 10 });
  await assert.rejects(transport(args));
  assert.equal(f.calls[0].req.destroyed, true);
  const controller = new AbortController();
  const pending = transport({ ...args, signal: controller.signal }); controller.abort();
  await assert.rejects(pending);
  assert.equal(f.calls[1].req.destroyed, true);
  await assert.rejects(transport({ ...args, signal: controller.signal }));
  assert.equal(f.calls.length, 2);
});

test('loader validates exact ARN, value and sends abort signal', async () => {
  let seen;
  const load = loader(async (cmd, options) => { seen = { cmd, options }; return { ARN: arn, SecretString: secret }; });
  assert.equal(await load(new AbortController().signal), secret);
  assert.equal(seen.cmd.input.SecretId, arn);
  assert.ok(seen.options.abortSignal instanceof AbortSignal);
  for (const value of [{ ARN: arn, SecretString: 'short' }, { ARN: arn, SecretBinary: Buffer.from(secret) },
    { ARN: `${arn}other`, SecretString: secret }, { ARN: arn, SecretString: secret, SecretBinary: Buffer.from('x') }]) {
    await assert.rejects(loader(async () => value)(), /^Error: Request failed$/);
  }
  assert.throws(() => loader(async () => ({}), { accountId: '000000000000' }));
  assert.throws(() => loader(async () => ({}), { accountId: '123456789012\n' }));
  assert.throws(() => loader(async () => ({}), { region: 'us-east-1' }));
  assert.throws(() => loader(async () => ({}), { region: 'ap-southeast-2\n' }));
  assert.throws(() => loader(async () => ({}), { secretArn: `${arn}\n` }));
  await assert.rejects(loader(async () => { throw new Error(secret); })(), e => !String(e.stack).includes(secret));
});

test('immediate abort prevents the SDK operation from being dispatched', async () => {
  let calls = 0;
  const load = loader(async () => { calls += 1; return { ARN: arn, SecretString: secret }; });
  const controller = new AbortController();
  const pending = load(controller.signal);
  controller.abort();
  await assert.rejects(pending);
  await Promise.resolve();
  assert.equal(calls, 0);
});

test('loader abort and timeout bound noncooperative SDK injection', async () => {
  let inner;
  const load = loader((_cmd, options) => { inner = options.abortSignal; return new Promise(() => {}); }, { timeoutMs: 10 });
  await assert.rejects(load());
  assert.equal(inner.aborted, true);
  const controller = new AbortController();
  const pending = load(controller.signal);
  await Promise.resolve(); controller.abort();
  await assert.rejects(pending);
  assert.equal(inner.aborted, true);
});
