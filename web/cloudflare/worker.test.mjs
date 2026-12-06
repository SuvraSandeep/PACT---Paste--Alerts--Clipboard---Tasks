import assert from 'node:assert/strict';
import { createECDH } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import { registerHooks } from 'node:module';
import { test } from 'node:test';

registerHooks({
  resolve(source, context, nextResolve) {
    if (source === 'cloudflare:workers') {
      return { url: 'data:text/javascript,export class DurableObject { constructor(ctx,env) { this.ctx=ctx; this.env=env; } }', shortCircuit: true };
    }
    return nextResolve(source, context);
  },
});

const { PendingSessions, default: worker } = await import('./worker.mjs');
const origin = 'https://pact-web.example.test';

function fixture() {
  const db = new DatabaseSync(':memory:');
  const sql = {
    exec(query, ...values) {
      if (!values.length && query.includes('CREATE TABLE')) { db.exec(query); return {}; }
      const statement = db.prepare(query);
      if (/^\s*SELECT/i.test(query)) {
        return { one: () => {
          const rows = statement.all(...values);
          if (rows.length !== 1) throw new Error('Expected one row');
          return rows[0];
        }, toArray: () => statement.all(...values) };
      }
      statement.run(...values);
      return {};
    },
  };
  const ctx = { storage: { sql, async setAlarm() {}, transactionSync(callback) {
    db.exec('BEGIN');
    try { const result = callback(); db.exec('COMMIT'); return result; }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  } } };
  let object = new PendingSessions(ctx, {});
  const env = {
    PACT_WEB_ORIGIN: origin,
    PENDING: { getByName() { return object; } },
    ASSETS: { fetch() { return new Response('asset'); } },
  };
  return { db, env, restart: () => { object = new PendingSessions(ctx, {}); } };
}

function browserRequest() {
  const key = createECDH('prime256v1');
  return { publicKey: key.generateKeys().toString('base64url'),
    nonce: Buffer.from(crypto.getRandomValues(new Uint8Array(16))).toString('base64url') };
}

function call(env, path, { method = 'GET', body, token, native = false, requestOrigin = origin } = {}) {
  const headers = { Host: new URL(origin).host, Origin: requestOrigin };
  if (body) headers['Content-Type'] = 'application/json';
  if (token) headers.Authorization = `Bearer ${token}`;
  if (native) headers['PACT-Native-Lookup'] = '1';
  return worker.fetch(new Request(origin + path, {
    method, headers, body: body ? JSON.stringify(body) : undefined,
  }), env);
}

test('durable issuer returns key-bound QR and phone lookup but no note endpoint', async () => {
  const { env, restart } = fixture();
  const input = browserRequest();
  const response = await call(env, '/api/pending', { method: 'POST', body: input });
  assert.equal(response.status, 201);
  const issued = await response.json();
  assert.match(issued.qr, /^data:image\/svg\+xml;base64,/);
  assert.match(Buffer.from(issued.qr.split(',')[1], 'base64').toString('utf8'), /<svg\b/);
  assert.equal(issued.challenge,
    `${origin}/connect/v1?sid=${issued.sid}&bk=${issued.browserKeyDigest}&n=${input.nonce}&exp=${issued.expiresAtSeconds}`);
  assert.equal(issued.localPreview, false);
  restart();
  const lookup = await call(env, `/api/pending/${issued.sid}`, { native: true });
  assert.deepEqual(await lookup.json(), { publicKey: input.publicKey, nonce: input.nonce,
    browserKeyDigest: issued.browserKeyDigest, expiresAtSeconds: issued.expiresAtSeconds });
  assert.equal((await call(env, '/api/notes')).status, 404);
  assert.equal((await call(env, `/api/pending/${issued.sid}`)).status, 403);
  assert.equal((await call(env, `/api/pending/${issued.sid}`, { token: issued.viewerToken })).status, 200);
  assert.equal((await call(env, `/api/pending/${issued.sid}`, { method: 'DELETE', token: issued.viewerToken })).status, 200);
  assert.equal((await call(env, `/api/pending/${issued.sid}`, { native: true })).status, 410);
});

test('invalid origin, key, duplicate fields, expired lookup and 50 isolated browsers fail safely', async () => {
  const { env, db } = fixture();
  assert.equal((await call(env, '/api/pending', { method: 'POST', body: browserRequest(), requestOrigin: 'https://evil.test' })).status, 403);
  assert.equal((await call(env, '/api/pending', { method: 'POST', body: { ...browserRequest(), publicKey: 'bad' } })).status, 400);
  assert.equal((await call(env, '/api/pending', { method: 'POST', body: { ...browserRequest(), extra: true } })).status, 400);
  const responses = await Promise.all(Array.from({ length: 50 }, () => call(env, '/api/pending', { method: 'POST', body: browserRequest() })));
  assert.ok(responses.every((response) => response.status === 201));
  const issued = await Promise.all(responses.map((response) => response.json()));
  assert.equal(new Set(issued.map((row) => row.sid)).size, 50);
  assert.equal((await call(env, `/api/pending/${issued[0].sid}`, { token: issued[1].viewerToken })).status, 403);
  db.prepare('UPDATE pending SET expires_at = 1 WHERE sid = ?').run(issued[0].sid);
  assert.equal((await call(env, `/api/pending/${issued[0].sid}`, { native: true })).status, 410);
  assert.equal((await call(env, `/api/pending/${issued[0].sid}`, { token: issued[0].viewerToken })).status, 410);
});
