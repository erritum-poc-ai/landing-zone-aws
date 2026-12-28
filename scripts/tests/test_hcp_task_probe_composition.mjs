// Offline-only composition test. All AWS, HCP and Lambda interfaces are fakes.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { EventEmitter } from 'node:events';
import { PassThrough, Writable } from 'node:stream';
import { createProbe } from '../hcp_task_probe_stream.mjs';
import { createSecretLoader, createTransport } from '../hcp_task_probe_transport.mjs';

const secret = 'synthetic-signing-key-for-tests-only-0000';
const secretArn = 'arn:aws:secretsmanager:ap-southeast-2:123456789012:secret:example-Ab12Cd';
const runId = 'run-abcdefghijklmnop';
const workspaceId = 'ws-abcdefghijklmnop';
const taskPath = '/api/v2/task-results/01234567-89ab-cdef-0123-456789abcdef/callback';
const callbackToken = 'synthetic.callback-token';

function makeCase({ registrationOnly = false } = {}) {
  const requests = [];
  const output = new Writable({ write(_chunk, _encoding, done) { done(); } });
  const runtime = {
    streamifyResponse(fn) { return fn; },
    HttpResponseStream: { from(stream, metadata) { stream.statusCode = metadata.statusCode; return stream; } },
  };
  class Command { constructor(input) { this.input = input; } }
  const client = { async send(command, options) {
    assert.equal(command.input.SecretId, secretArn);
    assert.ok(options.abortSignal instanceof AbortSignal);
    return { ARN: secretArn, SecretString: secret };
  } };
  const loadSecret = createSecretLoader({ client, GetSecretValueCommand: Command, secretArn,
    accountId: '123456789012', region: 'ap-southeast-2' });
  const request = (options, callback) => {
    const req = new EventEmitter();
    req.destroy = () => {};
    req.end = body => {
      requests.push({ method: options.method, path: options.path, body, afterLocalFinish: output.writableFinished });
      queueMicrotask(() => {
        const response = new PassThrough();
        response.statusCode = 200;
        response.complete = false;
        callback(response);
        if (options.method === 'GET') response.write(Buffer.from(JSON.stringify({ data: {
          id: runId, type: 'runs', attributes: { source: 'tfe-configuration-version', 'is-destroy': false },
          relationships: { workspace: { data: { type: 'workspaces', id: workspaceId } } },
        } })));
        response.complete = true;
        response.end();
      });
    };
    return req;
  };
  const transport = createTransport({ request });
  const handler = createProbe({ runtime, config: { organization: 'example', workspace: 'test', workspaceId },
    loadSecret, transport, registrationOnly });
  const payload = { payload_version: 1, stage: 'post_apply', is_speculative: false,
    organization_name: 'example', workspace_name: 'test', workspace_id: workspaceId,
    run_id: runId, task_result_id: 'taskrs-abcdefghijklmnop', access_token: callbackToken,
    task_result_callback_url: `https://app.terraform.io${taskPath}` };
  const body = JSON.stringify(payload);
  const event = { headers: { 'X-TFC-Task-Signature': createHmac('sha512', secret).update(body).digest('hex') }, body };
  return { handler, output, event, requests };
}

test('composed fakes finish the local stream before the bounded probe and callback', async () => {
  const t = makeCase();
  const result = await t.handler(t.event, t.output, {});
  assert.equal(result, 'probe_passed');
  assert.equal(t.output.statusCode, 200);
  assert.deepEqual(t.requests.map(x => x.method), ['GET', 'PATCH']);
  assert.ok(t.requests.every(x => x.afterLocalFinish));
  assert.equal(JSON.parse(t.requests[1].body).data.attributes.status, 'passed');
});

test('tampering with a valid-looking callback path cannot invoke the transport', async () => {
  const t = makeCase();
  const changed = JSON.parse(t.event.body);
  changed.task_result_callback_url = 'https://app.terraform.io/api/v2/task-results/ffffffff-ffff-ffff-ffff-ffffffffffff/callback';
  t.event.body = JSON.stringify(changed); // retain the original signature
  assert.equal(await t.handler(t.event, t.output, {}), 'rejected');
  assert.equal(t.output.statusCode, 400);
  assert.deepEqual(t.requests, []);
});

test('registration-only composition performs no outbound HCP request', async () => {
  const t = makeCase({ registrationOnly: true });
  assert.equal(await t.handler(t.event, t.output, {}), 'registration_ack');
  assert.equal(t.output.statusCode, 200);
  assert.deepEqual(t.requests, []);
});
