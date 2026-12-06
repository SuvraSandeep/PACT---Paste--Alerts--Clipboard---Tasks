import assert from 'node:assert/strict';
import { createECDH } from 'node:crypto';
import { spawn } from 'node:child_process';

const origin = 'http://127.0.0.1:8788';
const args = [
  'node_modules/wrangler/bin/wrangler.js', 'dev', '--local',
  '--ip', '127.0.0.1', '--port', '8788',
  '--var', `PACT_WEB_ORIGIN:${origin}`, '--var', 'PACT_WEB_LOCAL_DEV:1',
];
const child = spawn(process.execPath, args, {
  cwd: new URL('..', import.meta.url),
  env: { ...process.env, WRANGLER_SEND_METRICS: 'false' },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let output = '';
for (const stream of [child.stdout, child.stderr]) {
  stream.on('data', (chunk) => { output = (output + chunk.toString()).slice(-5000); });
}

try {
  let ready = false;
  for (let attempt = 0; attempt < 60 && child.exitCode === null; attempt++) {
    try {
      const health = await fetch(`${origin}/health`, { signal: AbortSignal.timeout(1000) });
      ready = health.ok;
      if (ready) break;
    } catch { /* Server is starting. */ }
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  assert.ok(ready, `Wrangler did not start: ${output}`);
  const key = createECDH('prime256v1');
  const publicKey = key.generateKeys().toString('base64url');
  const nonce = Buffer.alloc(16, 5).toString('base64url');
  const issuedResponse = await fetch(`${origin}/api/pending`, {
    method: 'POST',
    headers: { Origin: origin, 'Content-Type': 'application/json' },
    body: JSON.stringify({ publicKey, nonce }),
  });
  if (issuedResponse.status !== 201) {
    assert.fail(`Issue failed (${issuedResponse.status}): ${await issuedResponse.text()}`);
  }
  const issued = await issuedResponse.json();
  assert.match(issued.qr, /^data:image\/svg\+xml;base64,/);
  assert.match(Buffer.from(issued.qr.split(',')[1], 'base64').toString('utf8'), /<svg\b/);
  const lookup = await fetch(`${origin}/api/pending/${issued.sid}`, {
    headers: { 'PACT-Native-Lookup': '1' },
  });
  assert.equal(lookup.status, 200);
  assert.equal((await lookup.json()).publicKey, publicKey);
  const cancelled = await fetch(`${origin}/api/pending/${issued.sid}`, {
    method: 'DELETE', headers: { Origin: origin, Authorization: `Bearer ${issued.viewerToken}` },
  });
  assert.equal(cancelled.status, 200);
  console.log('Cloudflare local runtime: issue, SVG QR, lookup and cancellation passed.');
} finally {
  child.kill();
}
