/* OFFLINE CANDIDATE ONLY. Not production-ready; no handler, registration,
 * deployment, SDK client, credentials, or network request is configured here.
 * Callers must inject both the SDK objects and HTTPS request implementation.
 * Real HCP interoperability and secret representation remain unverified.
 */
const HOST = 'app.terraform.io';
const MAX_RESPONSE = 1048576;
const MAX_CALLBACK = 16384;
const tokenPattern = /^[A-Za-z0-9._~+/-]{1,4096}={0,2}(?![\s\S])/;
const getPath = /^\/api\/v2\/runs\/run-[A-Za-z0-9]{16}(?![\s\S])/;
const patchPath = /^\/api\/v2\/task-results\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/callback(?![\s\S])/;
const fail = () => new Error('Request failed');
const validTimeout = n => Number.isInteger(n) && n >= 1 && n <= 5000;

// SecretString is treated as the literal signing secret, not as JSON or binary.
// The exact ARN is supplied by a trusted configuration, not a request.
export function createSecretLoader({ client, GetSecretValueCommand, secretArn, accountId, region, timeoutMs = 5000 }) {
  if (!client || typeof client.send !== 'function' || typeof GetSecretValueCommand !== 'function' ||
      typeof accountId !== 'string' || !/^[0-9]{12}(?![\s\S])/.test(accountId) ||
      typeof region !== 'string' || !/^[a-z]{2}(?:-gov)?-[a-z]+-\d(?![\s\S])/.test(region) ||
      typeof secretArn !== 'string' || !validTimeout(timeoutMs)) throw fail();
  const prefix = `arn:aws:secretsmanager:${region}:${accountId}:secret:`;
  if (!secretArn.startsWith(prefix) || !/^[A-Za-z0-9/_+=.@-]{1,512}-[A-Za-z0-9]{6}(?![\s\S])/.test(secretArn.slice(prefix.length))) throw fail();
  return async signal => {
    const controller = new AbortController();
    let timer;
    let onAbort;
    try {
      if (signal?.aborted) throw fail();
      const stopped = new Promise((_, reject) => {
        onAbort = () => { controller.abort(); reject(fail()); };
        signal?.addEventListener('abort', onAbort, { once: true });
        timer = setTimeout(onAbort, timeoutMs);
      });
      const result = await Promise.race([
        Promise.resolve().then(() => {
          if (controller.signal.aborted || signal?.aborted) throw fail();
          return client.send(new GetSecretValueCommand({ SecretId: secretArn }), { abortSignal: controller.signal });
        }),
        stopped,
      ]);
      if (signal?.aborted || !result || result.ARN !== secretArn || result.SecretBinary != null ||
          typeof result.SecretString !== 'string' || Buffer.byteLength(result.SecretString, 'utf8') < 32 ||
          Buffer.byteLength(result.SecretString, 'utf8') > 4096 ||
          Buffer.from(result.SecretString, 'utf8').toString('utf8') !== result.SecretString) throw fail();
      return result.SecretString;
    } catch { throw fail(); }
    finally { clearTimeout(timer); if (onAbort) signal?.removeEventListener('abort', onAbort); }
  };
}

export function createTransport({ request, timeoutMs = 5000 }) {
  if (typeof request !== 'function' || !validTimeout(timeoutMs)) throw fail();
  return ({ host, method, path, token, body, signal }) => {
    if (host !== HOST || typeof token !== 'string' || !tokenPattern.test(token) ||
        typeof path !== 'string' || !((method === 'GET' && getPath.test(path) && body === undefined) ||
        (method === 'PATCH' && patchPath.test(path) && Buffer.isBuffer(body) && body.length > 0 && body.length <= MAX_CALLBACK))) {
      return Promise.reject(fail());
    }
    return new Promise((resolve, reject) => {
      let req, response, timer, done = false;
      const finish = (error, value) => {
        if (done) return;
        done = true;
        clearTimeout(timer);
        signal?.removeEventListener('abort', onAbort);
        if (error) {
          try { response?.destroy(); } catch { /* keep cleaning up */ }
          try { req?.destroy(); } catch { /* keep cleaning up */ }
          reject(fail());
        } else resolve(value);
      };
      const onAbort = () => finish(true);
      if (signal?.aborted) { finish(true); return; }
      try {
        signal?.addEventListener('abort', onAbort, { once: true });
        timer = setTimeout(onAbort, timeoutMs);
        const headers = { authorization: `Bearer ${token}`, accept: 'application/vnd.api+json' };
        if (method === 'PATCH') headers['content-type'] = 'application/vnd.api+json';
        req = request({ protocol: 'https:', hostname: HOST, port: 443, method, path, headers }, res => {
          if (done) { try { res.destroy(); } catch { /* already failed */ } return; }
          response = res;
          res.on('error', () => finish(true));
          res.on('aborted', () => finish(true));
          res.on('close', () => { if (!res.complete) finish(true); });
          if (!Number.isInteger(res.statusCode) || res.statusCode < 100 || res.statusCode > 599 ||
              (res.statusCode >= 300 && res.statusCode < 400)) { finish(true); return; }
          // Fixed storage bounds memory overhead even for many tiny chunks.
          const storage = Buffer.alloc(MAX_RESPONSE);
          let size = 0;
          res.on('data', chunk => {
            if (!Buffer.isBuffer(chunk) || size + chunk.length > MAX_RESPONSE) { finish(true); return; }
            chunk.copy(storage, size);
            size += chunk.length;
          });
          res.on('end', () => finish(false, { status: res.statusCode, body: storage.subarray(0, size) }));
        });
        // Native HTTPS callbacks are asynchronous; clean up even if an injected
        // implementation invokes the callback synchronously during request().
        if (done) { try { req?.destroy(); } catch { /* already failed */ } return; }
        req.on('error', () => finish(true));
        if (body) req.end(body); else req.end();
      } catch { finish(true); }
    });
  };
}
