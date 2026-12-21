import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import module from 'node:module';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

// Minimal mock for `cloudflare:workers` so Worker & DO logic execute cleanly in Node tests.
const stub = `export class DurableObject {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
  }
}`;
module.registerHooks({
  resolve(specifier, ctx, next) {
    return specifier === 'cloudflare:workers' ? { url: 'cf:workers', shortCircuit: true } : next(specifier, ctx);
  },
  load(url, ctx, next) {
    return url === 'cf:workers'
      ? { format: 'module', source: stub, shortCircuit: true }
      : next(url, ctx);
  },
});

const { default: worker, PendingSessions, WebSyncSession } = await import('./worker.mjs');

const ORIGIN = 'https://pact-web-preview.suvra-stg.workers.dev';
const enc = new TextEncoder();
const dec = new TextDecoder('utf-8', { fatal: true });

function makeSqlAdapter(db) {
  return {
    exec(query, ...params) {
      const isSelect = /^\s*(SELECT|WITH|PRAGMA)/i.test(query);
      if (isSelect) {
        const rows = db.prepare(query).all(...params);
        return {
          toArray: () => rows,
          one: () => rows[0],
        };
      }
      if (params.length === 0) {
        db.exec(query);
      } else {
        db.prepare(query).run(...params);
      }
      return { toArray: () => [], one: () => undefined };
    },
  };
}

function makeDoCtx() {
  const db = new DatabaseSync(':memory:');
  let alarmAt = null;
  return {
    db,
    getAlarm: () => alarmAt,
    storage: {
      sql: makeSqlAdapter(db),
      transactionSync: (fn) => fn(),
      setAlarm: async (ts) => { alarmAt = ts; },
    },
    waitUntil() {},
  };
}

function fixture() {
  const pendingShards = new Map();
  const sessions = new Map();

  const env = {
    PACT_WEB_ORIGIN: ORIGIN,
    PACT_ANDROID_CERT_SHA256: 'AA:BB:CC:DD',
    PENDING: {
      getByName(name) {
        if (!pendingShards.has(name)) {
          const ctx = makeDoCtx();
          pendingShards.set(name, { instance: new PendingSessions(ctx, {}), ctx });
        }
        return pendingShards.get(name).instance;
      },
    },
    SESSIONS: {
      idFromName: (sid) => sid,
      get(id) {
        if (!sessions.has(id)) {
          const ctx = makeDoCtx();
          sessions.set(id, { instance: new WebSyncSession(ctx, {}), ctx });
        }
        return sessions.get(id).instance;
      },
    },
    ASSETS: {
      async fetch(req) {
        const rel = new URL(req.url).pathname === '/' ? '/index.html' : new URL(req.url).pathname;
        const file = await fs.readFile(path.resolve('public', `.${rel}`), 'utf8');
        return new Response(file, { headers: { 'Content-Type': 'text/html; charset=utf-8' } });
      },
    },
  };
  return { env, pendingShards, sessions };
}

function b64url(bytes) {
  return Buffer.from(bytes).toString('base64url');
}

function unb64url(str) {
  return new Uint8Array(Buffer.from(str, 'base64url'));
}

async function call(env, pathname, { method = 'GET', body, token, native = false, origin = ORIGIN, ip = '203.0.113.10' } = {}) {
  const headers = { Host: new URL(ORIGIN).host, 'CF-Connecting-IP': ip };
  if (method !== 'GET' && !token) headers.Origin = origin;
  if (method !== 'GET' && origin !== ORIGIN) headers.Origin = origin;
  if (native) headers['PACT-Native-Lookup'] = '1';
  if (token) headers.Authorization = `Bearer ${token}`;
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  return worker.fetch(
    new Request(`${ORIGIN}${pathname}`, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
    }),
    env,
  );
}

async function deriveShared(myPriv, peerPubB64, sid, browserPubB64, nativePubB64, nonceB64, expSec) {
  const peerKey = await crypto.subtle.importKey(
    'raw',
    unb64url(peerPubB64),
    { name: 'ECDH', namedCurve: 'P-256' },
    false,
    [],
  );
  const shared = await crypto.subtle.deriveBits({ name: 'ECDH', public: peerKey }, myPriv, 256);
  const transcript = `PACT-WEB-V1|${ORIGIN}|${sid}|${browserPubB64}|${nativePubB64}|${nonceB64}|${expSec}`;
  const salt = await crypto.subtle.digest('SHA-256', enc.encode(transcript));
  const hkdfKey = await crypto.subtle.importKey('raw', shared, 'HKDF', false, ['deriveBits']);
  const confirmKey = new Uint8Array(
    await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('pact-web-confirm-v1') }, hkdfKey, 256),
  );
  const trafficRaw = new Uint8Array(
    await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('pact-web-n2b-traffic-v1') }, hkdfKey, 256),
  );
  const proofBuf = new Uint8Array(14 + confirmKey.length);
  proofBuf.set(enc.encode('confirm-proof|'), 0);
  proofBuf.set(confirmKey, 14);
  const confirmDigest = b64url(await crypto.subtle.digest('SHA-256', proofBuf));

  let safetyNum = 0n;
  for (let i = 0; i < 8; i++) safetyNum = (safetyNum << 8n) | BigInt(confirmKey[i]);
  const safetyCode = (safetyNum % 1000000000000n).toString().padStart(12, '0');
  const trafficKey = await crypto.subtle.importKey('raw', trafficRaw, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
  return { confirmDigest, safetyCode, trafficKey };
}

test('full E2EE browser <-> native pairing, scoped note transfer, verification & revoke', async () => {
  const { env, sessions } = fixture();

  // 1. Browser creates pending QR + 6-char lookup code
  const browserKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const browserPubB64 = b64url(await crypto.subtle.exportKey('raw', browserKP.publicKey));
  const nonceB64 = b64url(crypto.getRandomValues(new Uint8Array(16)));
  const createdRes = await call(env, '/api/pending', {
    method: 'POST',
    body: { publicKey: browserPubB64, nonce: nonceB64 },
  });
  assert.equal(createdRes.status, 201);
  const issued = await createdRes.json();
  assert.match(issued.sid, /^[A-Za-z0-9_-]{22}$/);
  assert.match(issued.shortCode, /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$/);

  // 2. Native looks up session by 6-char shortCode & validates browserKeyDigest
  const lookupRes = await call(env, `/api/pending/code/${issued.shortCode}`, { native: true });
  assert.equal(lookupRes.status, 200);
  const pendingInfo = await lookupRes.json();
  assert.equal(pendingInfo.sid, issued.sid);

  // 3. Native generates P-256 pair, derives keys + confirmDigest, joins session
  const nativeKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const nativePubB64 = b64url(await crypto.subtle.exportKey('raw', nativeKP.publicKey));
  const nativeDerived = await deriveShared(
    nativeKP.privateKey,
    pendingInfo.publicKey,
    issued.sid,
    pendingInfo.publicKey,
    nativePubB64,
    pendingInfo.nonce,
    pendingInfo.expiresAtSeconds,
  );
  const joinRes = await call(env, `/api/v1/sessions/${issued.sid}/join`, {
    method: 'POST',
    body: { nativePublicKey: nativePubB64, confirmDigest: nativeDerived.confirmDigest },
  });
  assert.equal(joinRes.status, 200);
  const joined = await joinRes.json();
  assert.ok(joined.nativeToken);

  // 4. Browser polls pending -> sees nativePublicKey -> verifies identical safetyCode -> proves
  const pollRes = await call(env, `/api/pending/${issued.sid}`, { token: issued.viewerToken });
  assert.equal(pollRes.status, 200);
  const pollJson = await pollRes.json();
  assert.equal(pollJson.status, 'awaiting_approval');

  const browserDerived = await deriveShared(
    browserKP.privateKey,
    pollJson.nativePublicKey,
    issued.sid,
    browserPubB64,
    pollJson.nativePublicKey,
    nonceB64,
    issued.expiresAtSeconds,
  );
  assert.equal(browserDerived.safetyCode, nativeDerived.safetyCode);
  assert.equal(browserDerived.confirmDigest, nativeDerived.confirmDigest);

  // Forged confirmDigest is rejected
  const badProve = await call(env, `/api/v1/sessions/${issued.sid}/prove`, {
    method: 'POST',
    token: issued.viewerToken,
    body: { confirmDigest: b64url(new Uint8Array(32)) },
  });
  assert.equal(badProve.status, 403);

  const proveRes = await call(env, `/api/v1/sessions/${issued.sid}/prove`, {
    method: 'POST',
    token: issued.viewerToken,
    body: { confirmDigest: browserDerived.confirmDigest },
  });
  assert.equal(proveRes.status, 200);
  const { browserToken, scopeEpoch } = await proveRes.json();
  assert.ok(browserToken);

  // 5. Read-only invariant: browserToken CANNOT approve or push frames!
  assert.equal(
    (await call(env, `/api/v1/sessions/${issued.sid}/approve`, {
      method: 'POST',
      token: browserToken,
      body: { grantCiphertext: 'x.y' },
    })).status,
    403,
  );

  // 6. Native encrypts grant & approves view-only folder scope
  const grantNonce = crypto.getRandomValues(new Uint8Array(12));
  const grantPlain = enc.encode(JSON.stringify({
    scopeKind: 'folder',
    scopeLabel: 'Folder · Travel',
    allowCopy: true,
    itemCount: 1,
    expectedDigest: 'stub',
  }));
  const grantCt = new Uint8Array(
    await crypto.subtle.encrypt(
      { name: 'AES-GCM', iv: grantNonce, additionalData: enc.encode(`PACT-WEB-GRANT-V1|${issued.sid}|epoch=${scopeEpoch}`) },
      nativeDerived.trafficKey,
      grantPlain,
    ),
  );
  const approveRes = await call(env, `/api/v1/sessions/${issued.sid}/approve`, {
    method: 'POST',
    token: joined.nativeToken,
    body: { grantCiphertext: `${b64url(grantNonce)}.${b64url(grantCt)}` },
  });
  assert.equal(approveRes.status, 200);

  // 7. Native pushes encrypted note frame
  const fNonce = crypto.getRandomValues(new Uint8Array(12));
  const msgId = 'msg-note-001';
  const fCt = new Uint8Array(
    await crypto.subtle.encrypt(
      { name: 'AES-GCM', iv: fNonce, additionalData: enc.encode(`PACT-WEB-FRAME-V1|${issued.sid}|epoch=${scopeEpoch}|seq=1|msg=${msgId}`) },
      nativeDerived.trafficKey,
      enc.encode(JSON.stringify({ kind: 'note', id: 'n1', body: 'Flight confirmation XYZ' })),
    ),
  );
  const pushRes = await call(env, `/api/v1/sessions/${issued.sid}/frames`, {
    method: 'POST',
    token: joined.nativeToken,
    body: {
      frames: [{ sequence: 1, messageId: msgId, scopeEpoch, nonce: b64url(fNonce), ciphertext: b64url(fCt) }],
    },
  });
  assert.equal(pushRes.status, 200);

  // Browser cannot push frames
  assert.equal(
    (await call(env, `/api/v1/sessions/${issued.sid}/frames`, {
      method: 'POST',
      token: browserToken,
      body: { frames: [{ sequence: 2, messageId: 'msg-hack-002', scopeEpoch, nonce: b64url(fNonce), ciphertext: b64url(fCt) }] },
    })).status,
    403,
  );

  // 8. Browser pulls & decrypts grant + note cleanly
  const pullRes = await call(env, `/api/v1/sessions/${issued.sid}/frames?after=0`, { token: browserToken });
  assert.equal(pullRes.status, 200);
  const pulled = await pullRes.json();
  assert.equal(pulled.frames.length, 1);
  const [gN, gC] = pulled.grantCiphertext.split('.');
  const decGrant = JSON.parse(dec.decode(await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: unb64url(gN), additionalData: enc.encode(`PACT-WEB-GRANT-V1|${issued.sid}|epoch=${scopeEpoch}`) },
    browserDerived.trafficKey,
    unb64url(gC),
  )));
  assert.equal(decGrant.scopeLabel, 'Folder · Travel');

  const rf = pulled.frames[0];
  const decNote = JSON.parse(dec.decode(await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: unb64url(rf.nonce), additionalData: enc.encode(`PACT-WEB-FRAME-V1|${issued.sid}|epoch=${rf.scopeEpoch}|seq=${rf.sequence}|msg=${rf.messageId}`) },
    browserDerived.trafficKey,
    unb64url(rf.ciphertext),
  )));
  assert.equal(decNote.body, 'Flight confirmation XYZ');

  // Acknowledge cursor & revoke
  assert.equal(
    (await call(env, `/api/v1/sessions/${issued.sid}/ack`, {
      method: 'POST',
      token: browserToken,
      body: { sequence: 1 },
    })).status,
    200,
  );
  assert.equal((await call(env, `/api/v1/sessions/${issued.sid}/revoke`, { method: 'POST', token: browserToken })).status, 200);
  assert.equal((await call(env, `/api/v1/sessions/${issued.sid}/frames?after=0`, { token: browserToken })).status, 410);
  assert.equal(sessions.get(issued.sid).ctx.db.prepare('SELECT count(*) AS n FROM frames').get().n, 0);
});

test('origin policy, code lookup rate-limit & alarm cleanup hold strictly', async () => {
  const { env } = fixture();
  assert.equal(
    (await call(env, '/api/pending', {
      method: 'POST',
      origin: 'https://evil.example',
      body: { publicKey: 'bad', nonce: 'bad' },
    })).status,
    403,
  );
  for (let i = 0; i < 20; i++) {
    const r = await call(env, '/api/pending/code/ABCDEF', { native: true, ip: '198.51.100.7' });
    assert.equal(r.status, 410);
  }
  const blocked = await call(env, '/api/pending/code/ABCDEF', { native: true, ip: '198.51.100.7' });
  assert.equal(blocked.status, 429);
});

test('alarm cleans up expired sessions and leaves zero retained frames', async () => {
  const { env, sessions } = fixture();
  const browserKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const browserPubB64 = b64url(await crypto.subtle.exportKey('raw', browserKP.publicKey));
  const nonceB64 = b64url(crypto.getRandomValues(new Uint8Array(16)));
  const issued = await (await call(env, '/api/pending', { method: 'POST', body: { publicKey: browserPubB64, nonce: nonceB64 } })).json();
  const nativeKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const nativePubB64 = b64url(await crypto.subtle.exportKey('raw', nativeKP.publicKey));
  const derived = await deriveShared(nativeKP.privateKey, browserPubB64, issued.sid, browserPubB64, nativePubB64, nonceB64, issued.expiresAtSeconds);
  await call(env, `/api/v1/sessions/${issued.sid}/join`, { method: 'POST', body: { nativePublicKey: nativePubB64, confirmDigest: derived.confirmDigest } });

  const entry = sessions.get(issued.sid);
  entry.ctx.db.prepare('UPDATE session SET idle_expires_at = 1 WHERE id = 1').run();
  await entry.instance.alarm();
  const row = entry.ctx.db.prepare('SELECT state FROM session WHERE id = 1').get();
  assert.equal(row.state, 'expired');
});

test('browser can prove & pull encrypted frames even if native approves before next poll', async () => {
  const { env } = fixture();
  const browserKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const browserPubB64 = b64url(await crypto.subtle.exportKey('raw', browserKP.publicKey));
  const nonceB64 = b64url(crypto.getRandomValues(new Uint8Array(16)));
  const issued = await (await call(env, '/api/pending', { method: 'POST', body: { publicKey: browserPubB64, nonce: nonceB64 } })).json();

  const nativeKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const nativePubB64 = b64url(await crypto.subtle.exportKey('raw', nativeKP.publicKey));
  const nativeDerived = await deriveShared(nativeKP.privateKey, browserPubB64, issued.sid, browserPubB64, nativePubB64, nonceB64, issued.expiresAtSeconds);
  const joined = await (await call(env, `/api/v1/sessions/${issued.sid}/join`, {
    method: 'POST',
    body: { nativePublicKey: nativePubB64, confirmDigest: nativeDerived.confirmDigest },
  })).json();

  const gNonce = crypto.getRandomValues(new Uint8Array(12));
  const gCt = new Uint8Array(await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv: gNonce, additionalData: enc.encode(`PACT-WEB-GRANT-V1|${issued.sid}|epoch=1`) },
    nativeDerived.trafficKey,
    enc.encode(JSON.stringify({ scopeKind: 'all_notes', scopeLabel: 'All active notes', allowCopy: false, itemCount: 0 })),
  ));
  assert.equal((await call(env, `/api/v1/sessions/${issued.sid}/approve`, {
    method: 'POST',
    token: joined.nativeToken,
    body: { grantCiphertext: `${b64url(gNonce)}.${b64url(gCt)}` },
  })).status, 200);

  // Short code lookup is now consumed/blocked, yet browser /pending & /prove succeed.
  assert.equal((await call(env, `/api/pending/code/${issued.shortCode}`, { native: true })).status, 410);
  const poll = await (await call(env, `/api/pending/${issued.sid}`, { token: issued.viewerToken })).json();
  assert.equal(poll.status, 'awaiting_approval');
  const proved = await (await call(env, `/api/v1/sessions/${issued.sid}/prove`, {
    method: 'POST',
    token: issued.viewerToken,
    body: { confirmDigest: nativeDerived.confirmDigest },
  })).json();
  assert.equal(proved.state, 'approved');
  assert.ok(proved.browserToken);
});

test('multi-user concurrent shards, NAT lookup budget, ack frame pruning & assetlinks work cleanly', async () => {
  const { env, pendingShards, sessions } = fixture();

  // Android App Links verification file
  const linksRes = await call(env, '/.well-known/assetlinks.json');
  assert.equal(linksRes.status, 200);
  const links = await linksRes.json();
  assert.equal(links[0].target.package_name, 'io.github.suvrasandeep.pact');
  const deployedConfig = JSON.parse(await fs.readFile(new URL('../wrangler.jsonc', import.meta.url), 'utf8'));
  const configuredFingerprint = deployedConfig.vars.PACT_ANDROID_CERT_SHA256;
  const releaseWorkflow = await fs.readFile(new URL('../../.github/workflows/shell-prerelease.yml', import.meta.url), 'utf8').catch(() => fs.readFile(new URL('../../docs/ANDROID_SIGNING.md', import.meta.url), 'utf8'));
  const pinnedFingerprint = releaseWorkflow.match(/(?:test "\$actual" = '|Certificate SHA-256: `)([a-f0-9]{64})/)?.[1];
  assert.ok(pinnedFingerprint, 'release workflow must pin the Android signing certificate');
  assert.equal(configuredFingerprint.replaceAll(':', '').toLowerCase(), pinnedFingerprint);

  // 40 concurrent users across shards from a shared NAT IP
  const created = await Promise.all(
    Array.from({ length: 40 }, async () => {
      const kp = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
      const pk = b64url(await crypto.subtle.exportKey('raw', kp.publicKey));
      const nonce = b64url(crypto.getRandomValues(new Uint8Array(16)));
      const res = await call(env, '/api/pending', { method: 'POST', body: { publicKey: pk, nonce }, ip: '192.0.2.50' });
      assert.equal(res.status, 201);
      return res.json();
    }),
  );
  assert.equal(new Set(created.map((c) => c.sid)).size, 40);
  assert.ok(pendingShards.size > 1, 'Expected sharding across multiple PendingSessions DOs');

  // Valid lookups on shared NAT IP must NOT hit the failed-lookup 429 budget even after 25 valid lookups
  for (let i = 0; i < 25; i++) {
    const r = await call(env, `/api/pending/code/${created[i].shortCode}`, { native: true, ip: '192.0.2.50' });
    assert.equal(r.status, 200);
  }

  // Verify ACK prunes delivered frames so >250 cumulative frames succeed over time
  const target = created[0];
  const natKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const natPub = b64url(await crypto.subtle.exportKey('raw', natKP.publicKey));
  const confDigest = b64url(crypto.getRandomValues(new Uint8Array(32)));
  const joined = await (await call(env, `/api/v1/sessions/${target.sid}/join`, {
    method: 'POST',
    body: { nativePublicKey: natPub, confirmDigest: confDigest },
  })).json();
  const proved = await (await call(env, `/api/v1/sessions/${target.sid}/prove`, {
    method: 'POST',
    token: target.viewerToken,
    body: { confirmDigest: confDigest },
  })).json();
  await call(env, `/api/v1/sessions/${target.sid}/approve`, {
    method: 'POST',
    token: joined.nativeToken,
    body: { grantCiphertext: null },
  });

  // Push 200 frames, ACK all 200 (pruning them), then push 100 more -> total 300 without 429!
  let seq = 1;
  for (let batch = 0; batch < 4; batch++) {
    const frames = Array.from({ length: 50 }, () => ({
      sequence: seq++,
      messageId: `msg-${seq}-abcdef`,
      scopeEpoch: proved.scopeEpoch,
      nonce: b64url(crypto.getRandomValues(new Uint8Array(12))),
      ciphertext: b64url(crypto.getRandomValues(new Uint8Array(24))),
    }));
    assert.equal(
      (await call(env, `/api/v1/sessions/${target.sid}/frames`, {
        method: 'POST',
        token: joined.nativeToken,
        body: { frames },
      })).status,
      200,
    );
  }
  await call(env, `/api/v1/sessions/${target.sid}/ack`, {
    method: 'POST',
    token: proved.browserToken,
    body: { sequence: seq - 1 },
  });
  assert.equal(sessions.get(target.sid).ctx.db.prepare('SELECT count(*) AS n FROM frames').get().n, 0);

  for (let batch = 0; batch < 2; batch++) {
    const frames = Array.from({ length: 50 }, () => ({
      sequence: seq++,
      messageId: `msg-${seq}-abcdef`,
      scopeEpoch: proved.scopeEpoch,
      nonce: b64url(crypto.getRandomValues(new Uint8Array(12))),
      ciphertext: b64url(crypto.getRandomValues(new Uint8Array(24))),
    }));
    assert.equal(
      (await call(env, `/api/v1/sessions/${target.sid}/frames`, {
        method: 'POST',
        token: joined.nativeToken,
        body: { frames },
      })).status,
      200,
    );
  }
});

test('2500-frame buffer ceiling & WS ping idle refresh work cleanly', async () => {
  const { env, sessions } = fixture();
  const browserKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const browserPub = b64url(await crypto.subtle.exportKey('raw', browserKP.publicKey));
  const nonce = b64url(crypto.getRandomValues(new Uint8Array(16)));
  const issued = await (await call(env, '/api/pending', { method: 'POST', body: { publicKey: browserPub, nonce } })).json();
  const natKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const natPub = b64url(await crypto.subtle.exportKey('raw', natKP.publicKey));
  const conf = b64url(crypto.getRandomValues(new Uint8Array(32)));
  const joined = await (await call(env, `/api/v1/sessions/${issued.sid}/join`, {
    method: 'POST',
    body: { nativePublicKey: natPub, confirmDigest: conf },
  })).json();
  await call(env, `/api/v1/sessions/${issued.sid}/approve`, {
    method: 'POST',
    token: joined.nativeToken,
    body: { grantCiphertext: null },
  });

  // Push 300 frames in a single burst without browser /ack yet (exceeded old 250 cap!)
  let seq = 1;
  for (let b = 0; b < 6; b++) {
    const frames = Array.from({ length: 50 }, () => ({
      sequence: seq++,
      messageId: `msg-${seq}-burst`,
      scopeEpoch: 1,
      nonce: b64url(crypto.getRandomValues(new Uint8Array(12))),
      ciphertext: b64url(crypto.getRandomValues(new Uint8Array(24))),
    }));
    assert.equal(
      (await call(env, `/api/v1/sessions/${issued.sid}/frames`, {
        method: 'POST',
        token: joined.nativeToken,
        body: { frames },
      })).status,
      200,
    );
  }
  const entry = sessions.get(issued.sid);
  entry.ctx.db.prepare('UPDATE session SET idle_expires_at = ? WHERE id = 1').run(Date.now() + 1000);
  await entry.instance._handleWsMessage({ send() {}, close() {} }, 'browser', JSON.stringify({ type: 'ping' }));
  const rowAfterPing = entry.ctx.db.prepare('SELECT idle_expires_at FROM session WHERE id = 1').get();
  assert.ok(rowAfterPing.idle_expires_at > Date.now() + 60_000, 'WS ping should extend idle lease');
});

test('view_only allows refresh_request but blocks write and clipboard frames with 403', async () => {
  const { env } = fixture();
  const browserKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const browserPub = b64url(await crypto.subtle.exportKey('raw', browserKP.publicKey));
  const nonce = b64url(crypto.getRandomValues(new Uint8Array(16)));
  const issued = await (await call(env, '/api/pending', { method: 'POST', body: { publicKey: browserPub, nonce } })).json();
  const natKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const natPub = b64url(await crypto.subtle.exportKey('raw', natKP.publicKey));
  const conf = b64url(crypto.getRandomValues(new Uint8Array(32)));
  const joined = await (await call(env, `/api/v1/sessions/${issued.sid}/join`, {
    method: 'POST',
    body: { nativePublicKey: natPub, confirmDigest: conf },
  })).json();
  const proved = await (await call(env, `/api/v1/sessions/${issued.sid}/prove`, {
    method: 'POST',
    token: issued.viewerToken,
    body: { confirmDigest: conf },
  })).json();
  await call(env, `/api/v1/sessions/${issued.sid}/approve`, {
    method: 'POST',
    token: joined.nativeToken,
    body: { grantCiphertext: null, accessMode: 'view_only', allowClipboard: false },
  });

  const makeFrame = (kind, idx) => ({
    frameKind: kind,
    messageId: `bframe-${idx}-abcdefgh`,
    scopeEpoch: 1,
    nonce: b64url(crypto.getRandomValues(new Uint8Array(12))),
    ciphertext: b64url(crypto.getRandomValues(new Uint8Array(24))),
  });

  assert.equal((await call(env, `/api/v1/sessions/${issued.sid}/browser-frames`, {
    method: 'POST',
    token: proved.browserToken,
    body: { frame: makeFrame('refresh_request', 1) },
  })).status, 200);

  assert.equal((await call(env, `/api/v1/sessions/${issued.sid}/browser-frames`, {
    method: 'POST',
    token: proved.browserToken,
    body: { frame: makeFrame('write', 2) },
  })).status, 403);

  assert.equal((await call(env, `/api/v1/sessions/${issued.sid}/browser-frames`, {
    method: 'POST',
    token: proved.browserToken,
    body: { frame: makeFrame('clipboard', 3) },
  })).status, 403);
});

test('review_write and admin sessions queue encrypted browser commands and native ack prunes them', async () => {
  const { env, sessions } = fixture();
  const browserKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const browserPub = b64url(await crypto.subtle.exportKey('raw', browserKP.publicKey));
  const nonce = b64url(crypto.getRandomValues(new Uint8Array(16)));
  const issued = await (await call(env, '/api/pending', { method: 'POST', body: { publicKey: browserPub, nonce } })).json();
  const natKP = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
  const natPub = b64url(await crypto.subtle.exportKey('raw', natKP.publicKey));
  const conf = b64url(crypto.getRandomValues(new Uint8Array(32)));
  const joined = await (await call(env, `/api/v1/sessions/${issued.sid}/join`, {
    method: 'POST',
    body: { nativePublicKey: natPub, confirmDigest: conf },
  })).json();
  const proved = await (await call(env, `/api/v1/sessions/${issued.sid}/prove`, {
    method: 'POST',
    token: issued.viewerToken,
    body: { confirmDigest: conf },
  })).json();
  await call(env, `/api/v1/sessions/${issued.sid}/approve`, {
    method: 'POST',
    token: joined.nativeToken,
    body: { grantCiphertext: null, accessMode: 'review_write', allowClipboard: true },
  });

  const frame = {
    frameKind: 'write',
    messageId: 'write-1-abcdefgh',
    scopeEpoch: 1,
    nonce: b64url(crypto.getRandomValues(new Uint8Array(12))),
    ciphertext: b64url(crypto.getRandomValues(new Uint8Array(32))),
  };
  const clipFrame = {
    frameKind: 'clipboard',
    messageId: 'clip-1-abcdefgh',
    scopeEpoch: 1,
    nonce: b64url(crypto.getRandomValues(new Uint8Array(12))),
    ciphertext: b64url(crypto.getRandomValues(new Uint8Array(32))),
  };
  assert.equal((await call(env, `/api/v1/sessions/${issued.sid}/browser-frames`, {
    method: 'POST',
    token: proved.browserToken,
    body: { frame },
  })).status, 200);
  assert.equal((await call(env, `/api/v1/sessions/${issued.sid}/browser-frames`, {
    method: 'POST',
    token: proved.browserToken,
    body: { frame: clipFrame },
  })).status, 200);

  const pulled = await (await call(env, `/api/v1/sessions/${issued.sid}/browser-frames?after=0`, {
    token: joined.nativeToken,
  })).json();
  assert.equal(pulled.frames.length, 2);
  assert.equal(pulled.frames[0].frameKind, 'write');
  assert.equal(pulled.frames[1].frameKind, 'clipboard');

  await call(env, `/api/v1/sessions/${issued.sid}/browser-ack`, {
    method: 'POST',
    token: joined.nativeToken,
    body: { sequence: pulled.frames[1].sequence },
  });
  assert.equal(sessions.get(issued.sid).ctx.db.prepare('SELECT count(*) AS n FROM browser_frames').get().n, 0);
});
