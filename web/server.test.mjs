import assert from 'node:assert/strict';
import { createECDH } from 'node:crypto';
import { request as httpRequest } from 'node:http';
import { createServer } from 'node:net';
import { afterEach, test } from 'node:test';
import { createWebServer } from './server.mjs';

const active = [];
afterEach(async () => {
  for (const server of active.splice(0)) {
    await new Promise((resolve) => server.close(resolve));
  }
});

async function freePort() {
  const socket = createServer();
  await new Promise((resolve) => socket.listen(0, '127.0.0.1', resolve));
  const port = socket.address().port;
  await new Promise((resolve) => socket.close(resolve));
  return port;
}

async function fixture(options = {}) {
  const port = await freePort();
  const origin = `http://127.0.0.1:${port}`;
  const server = createWebServer({ publicOrigin: origin, ...options });
  active.push(server);
  await new Promise((resolve) => server.listen(port, '127.0.0.1', resolve));
  return { origin };
}

function body() {
  const key = createECDH('prime256v1');
  return {
    publicKey: key.generateKeys().toString('base64url'),
    nonce: Buffer.alloc(16, 7).toString('base64url'),
  };
}

async function issue(origin, value = body()) {
  return fetch(`${origin}/api/pending`, {
    method: 'POST',
    headers: { Origin: origin, 'Content-Type': 'application/json' },
    body: JSON.stringify(value),
  });
}

test('server issues a bound, scannable, two-minute pending request with no note access', async () => {
  let time = Date.UTC(2026, 11, 6, 10);
  const { origin } = await fixture({ now: () => time });
  const home = await fetch(origin);
  assert.equal(home.status, 200);
  assert.match(await home.text(), /PACT Web/);
  assert.match(home.headers.get('content-security-policy'), /frame-ancestors 'none'/);
  assert.equal(home.headers.get('cache-control'), 'no-store');

  const response = await issue(origin);
  assert.equal(response.status, 201);
  const result = await response.json();
  assert.match(result.sid, /^[A-Za-z0-9_-]{22}$/);
  assert.match(result.browserKeyDigest, /^[A-Za-z0-9_-]{43}$/);
  assert.equal(result.expiresAtSeconds, time / 1000 + 120);
  assert.equal(result.serverNowSeconds, time / 1000);
  assert.equal(result.challenge,
    `${origin}/connect/v1?sid=${result.sid}&bk=${result.browserKeyDigest}&n=${body().nonce}&exp=${result.expiresAtSeconds}`);
  assert.match(result.qr, /^data:image\/png;base64,/);
  assert.deepEqual(Buffer.from(result.qr.split(',')[1], 'base64').subarray(0, 8),
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]));
  assert.equal(result.localPreview, true);
  assert.equal(result.note, undefined);

  const phonePath = await fetch(result.challenge);
  assert.equal(phonePath.status, 200);
  assert.match(await phonePath.text(), /Open PACT on this device/);
  assert.equal((await fetch(`${origin}/api/notes`, { headers: { Origin: origin } })).status, 404);

  const statusUrl = `${origin}/api/pending/${result.sid}`;
  const anonymous = await fetch(statusUrl);
  assert.equal(anonymous.status, 403);
  const status = await fetch(statusUrl, { headers: { Authorization: `Bearer ${result.viewerToken}` } });
  assert.deepEqual(await status.json(), { status: 'pending', expiresAtSeconds: result.expiresAtSeconds, serverNowSeconds: time / 1000 });
  time += 120_000;
  const expired = await fetch(statusUrl, { headers: { Authorization: `Bearer ${result.viewerToken}` } });
  assert.equal(expired.status, 410);
});

test('wrong origin, invalid key and host poisoning do not create pending requests', async () => {
  const { origin } = await fixture();
  const wrongOrigin = await fetch(`${origin}/api/pending`, {
    method: 'POST',
    headers: { Origin: 'https://evil.example', 'Content-Type': 'application/json' },
    body: JSON.stringify(body()),
  });
  assert.equal(wrongOrigin.status, 403);
  assert.equal((await issue(origin, { ...body(), publicKey: 'bad' })).status, 400);
  assert.equal((await issue(origin, { ...body(), nonce: 'bad' })).status, 400);
  assert.equal((await issue(origin, { ...body(), extra: 'all' })).status, 400);
  const poisoned = await new Promise((resolve, reject) => {
    const req = httpRequest(`${origin}/api/pending`, {
      method: 'POST',
      headers: { Host: 'evil.example', Origin: origin, 'Content-Type': 'application/json' },
    }, (res) => {
      res.resume();
      res.on('end', () => resolve(res.statusCode));
    });
    req.on('error', reject);
    req.end(JSON.stringify(body()));
  });
  assert.equal(poisoned, 421);
  assert.throws(() => createWebServer({ publicOrigin: 'http://public.example' }), /HTTPS/);
});

test('viewer capability cancels a request; capacity and rate limits are bounded', async () => {
  const { origin } = await fixture({ maxPending: 1, maxPerMinute: 2 });
  const first = await (await issue(origin)).json();
  assert.equal((await issue(origin)).status, 503);
  const url = `${origin}/api/pending/${first.sid}`;
  assert.equal((await fetch(url, {
    method: 'DELETE',
    headers: { Origin: origin, Authorization: 'Bearer ' + 'A'.repeat(43) },
  })).status, 403);
  assert.equal((await fetch(url, {
    method: 'DELETE',
    headers: { Origin: origin, Authorization: `Bearer ${first.viewerToken}` },
  })).status, 200);
  assert.equal((await fetch(url, { headers: { Authorization: `Bearer ${first.viewerToken}` } })).status, 410);
  const second = await (await issue(origin)).json();
  assert.equal((await fetch(`${origin}/api/pending/${second.sid}`, {
    method: 'DELETE',
    headers: { Origin: origin, Authorization: `Bearer ${second.viewerToken}` },
  })).status, 200);
  assert.equal((await issue(origin)).status, 429);
});

test('50 simultaneous pending browsers remain isolated', async () => {
  const { origin } = await fixture();
  const responses = await Promise.all(Array.from({ length: 50 }, () => issue(origin)));
  assert.ok(responses.every((response) => response.status === 201));
  const sessions = await Promise.all(responses.map((response) => response.json()));
  assert.equal(new Set(sessions.map((session) => session.sid)).size, 50);
  assert.equal(new Set(sessions.map((session) => session.viewerToken)).size, 50);
  const firstUrl = `${origin}/api/pending/${sessions[0].sid}`;
  const wrongToken = await fetch(firstUrl, {
    headers: { Authorization: `Bearer ${sessions[1].viewerToken}` },
  });
  assert.equal(wrongToken.status, 403);
  const rightToken = await fetch(firstUrl, {
    headers: { Authorization: `Bearer ${sessions[0].viewerToken}` },
  });
  assert.equal(rightToken.status, 200);
});

test('download endpoints redirect to the current public release assets', async () => {
  const { origin } = await fixture();
  const android = await fetch(`${origin}/download/android`, { redirect: 'manual' });
  assert.equal(android.status, 302);
  assert.match(android.headers.get('location'), /v16\.6\.0-preview\.1\/PACT-Android-v16\.6\.0-preview\.1-signed\.apk$/);
  const windows = await fetch(`${origin}/download/windows`, { redirect: 'manual' });
  assert.equal(windows.status, 302);
  assert.match(windows.headers.get('location'), /v16\.6\.0-preview\.1\/PACT-Windows-v16\.6\.0-preview\.1-unsigned\.zip$/);
});
