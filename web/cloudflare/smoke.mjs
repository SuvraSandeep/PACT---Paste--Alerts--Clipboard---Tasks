import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import net from 'node:net';
import path from 'node:path';

const enc = new TextEncoder();
const dec = new TextDecoder('utf-8', { fatal: true });

function freePort() {
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.listen(0, '127.0.0.1', () => {
      const { port } = srv.address();
      srv.close((err) => (err ? reject(err) : resolve(port)));
    });
  });
}

function b64url(bytes) {
  return Buffer.from(bytes).toString('base64url');
}

function unb64url(str) {
  return new Uint8Array(Buffer.from(str, 'base64url'));
}

async function waitReady(origin, child) {
  for (let i = 0; i < 60; i++) {
    if (child.exitCode !== null) throw new Error(`wrangler dev exited prematurely (${child.exitCode})`);
    try {
      const res = await fetch(`${origin}/health`);
      if (res.ok) return;
    } catch {}
    await new Promise((r) => setTimeout(r, 400));
  }
  throw new Error('wrangler dev did not become ready within 24s');
}

async function deriveShared(origin, myPriv, peerPubB64, sid, browserPubB64, nativePubB64, nonceB64, expSec) {
  const peerKey = await globalThis.crypto.subtle.importKey(
    'raw',
    unb64url(peerPubB64),
    { name: 'ECDH', namedCurve: 'P-256' },
    false,
    [],
  );
  const shared = await globalThis.crypto.subtle.deriveBits({ name: 'ECDH', public: peerKey }, myPriv, 256);
  const transcript = `PACT-WEB-V1|${origin}|${sid}|${browserPubB64}|${nativePubB64}|${nonceB64}|${expSec}`;
  const salt = await globalThis.crypto.subtle.digest('SHA-256', enc.encode(transcript));
  const hkdfKey = await globalThis.crypto.subtle.importKey('raw', shared, 'HKDF', false, ['deriveBits']);
  const confirmKey = new Uint8Array(
    await globalThis.crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('pact-web-confirm-v1') }, hkdfKey, 256),
  );
  const trafficRaw = new Uint8Array(
    await globalThis.crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('pact-web-n2b-traffic-v1') }, hkdfKey, 256),
  );
  const proofBuf = new Uint8Array(14 + confirmKey.length);
  proofBuf.set(enc.encode('confirm-proof|'), 0);
  proofBuf.set(confirmKey, 14);
  const confirmDigest = b64url(await globalThis.crypto.subtle.digest('SHA-256', proofBuf));
  const trafficKey = await globalThis.crypto.subtle.importKey('raw', trafficRaw, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
  return { confirmDigest, trafficKey };
}

const port = await freePort();
const origin = `http://127.0.0.1:${port}`;
const wranglerJs = path.resolve('node_modules/wrangler/bin/wrangler.js');
const child = spawn(
  process.execPath,
  [
    wranglerJs,
    'dev',
    '--ip',
    '127.0.0.1',
    '--port',
    String(port),
    '--inspector-port',
    '0',
    '--var',
    'PACT_WEB_LOCAL_DEV:1',
    '--var',
    `PACT_WEB_ORIGIN:${origin}`,
  ],
  { stdio: ['ignore', 'pipe', 'pipe'] },
);

let logs = '';
child.stdout.on('data', (d) => { logs += d; });
child.stderr.on('data', (d) => { logs += d; });

try {
  await waitReady(origin, child);

  const html = await (await fetch(origin)).text();
  assert.match(html, /PACT Web/);

  const browserKP = await globalThis.crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const browserPub = b64url(await globalThis.crypto.subtle.exportKey('raw', browserKP.publicKey));
  const nonce = b64url(crypto.randomBytes(16));

  const issued = await (
    await fetch(`${origin}/api/pending`, {
      method: 'POST',
      headers: { Origin: origin, 'Content-Type': 'application/json' },
      body: JSON.stringify({ publicKey: browserPub, nonce }),
    })
  ).json();
  assert.match(issued.shortCode, /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$/);

  const lookedUp = await (
    await fetch(`${origin}/api/pending/code/${issued.shortCode}`, {
      headers: { 'PACT-Native-Lookup': '1' },
    })
  ).json();
  assert.equal(lookedUp.sid, issued.sid);

  const nativeKP = await globalThis.crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const nativePub = b64url(await globalThis.crypto.subtle.exportKey('raw', nativeKP.publicKey));
  const nativeKeys = await deriveShared(origin, nativeKP.privateKey, browserPub, issued.sid, browserPub, nativePub, nonce, issued.expiresAtSeconds);

  const joined = await (
    await fetch(`${origin}/api/v1/sessions/${issued.sid}/join`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ nativePublicKey: nativePub, confirmDigest: nativeKeys.confirmDigest }),
    })
  ).json();
  assert.ok(joined.nativeToken);

  const browserKeys = await deriveShared(origin, browserKP.privateKey, nativePub, issued.sid, browserPub, nativePub, nonce, issued.expiresAtSeconds);
  const proved = await (
    await fetch(`${origin}/api/v1/sessions/${issued.sid}/prove`, {
      method: 'POST',
      headers: { Origin: origin, Authorization: `Bearer ${issued.viewerToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ confirmDigest: browserKeys.confirmDigest }),
    })
  ).json();
  assert.ok(proved.browserToken);

  const gNonce = crypto.randomBytes(12);
  const gCt = new Uint8Array(
    await globalThis.crypto.subtle.encrypt(
      { name: 'AES-GCM', iv: gNonce, additionalData: enc.encode(`PACT-WEB-GRANT-V1|${issued.sid}|epoch=${proved.scopeEpoch}`) },
      nativeKeys.trafficKey,
      enc.encode(JSON.stringify({ scopeKind: 'all_notes', scopeLabel: 'All active notes', allowCopy: true, itemCount: 1 })),
    ),
  );
  await fetch(`${origin}/api/v1/sessions/${issued.sid}/approve`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${joined.nativeToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ grantCiphertext: `${b64url(gNonce)}.${b64url(gCt)}` }),
  });

  const fNonce = crypto.randomBytes(12);
  const fCt = new Uint8Array(
    await globalThis.crypto.subtle.encrypt(
      { name: 'AES-GCM', iv: fNonce, additionalData: enc.encode(`PACT-WEB-FRAME-V1|${issued.sid}|epoch=${proved.scopeEpoch}|seq=1|msg=smoke-msg-1`) },
      nativeKeys.trafficKey,
      enc.encode(JSON.stringify({ kind: 'note', id: 'smoke-1', body: 'Workerd smoke verified' })),
    ),
  );
  await fetch(`${origin}/api/v1/sessions/${issued.sid}/frames`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${joined.nativeToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ frames: [{ sequence: 1, messageId: 'smoke-msg-1', scopeEpoch: proved.scopeEpoch, nonce: b64url(fNonce), ciphertext: b64url(fCt) }] }),
  });

  const pulled = await (
    await fetch(`${origin}/api/v1/sessions/${issued.sid}/frames?after=0`, {
      headers: { Origin: origin, Authorization: `Bearer ${proved.browserToken}` },
    })
  ).json();
  assert.equal(pulled.frames.length, 1);
  const plainNote = JSON.parse(dec.decode(await globalThis.crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: unb64url(pulled.frames[0].nonce), additionalData: enc.encode(`PACT-WEB-FRAME-V1|${issued.sid}|epoch=${proved.scopeEpoch}|seq=1|msg=smoke-msg-1`) },
    browserKeys.trafficKey,
    unb64url(pulled.frames[0].ciphertext),
  )));
  assert.equal(plainNote.body, 'Workerd smoke verified');

  const revoked = await fetch(`${origin}/api/v1/sessions/${issued.sid}/revoke`, {
    method: 'POST',
    headers: { Origin: origin, Authorization: `Bearer ${proved.browserToken}` },
  });
  assert.equal(revoked.status, 200);
  console.log('Cloudflare workerd E2EE smoke PASSED cleanly on', origin);
} catch (err) {
  console.error('wrangler dev logs:\n', logs);
  throw err;
} finally {
  child.kill('SIGTERM');
}
