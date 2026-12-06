import { DurableObject } from 'cloudflare:workers';
import qrcode from 'qrcode-generator';

const headers = {
  'Cache-Control': 'no-store',
  'Content-Security-Policy': "default-src 'none'; script-src 'self'; style-src 'self'; img-src data:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
};
const b64 = /^[A-Za-z0-9_-]+$/;

function reply(code, data) {
  return new Response(JSON.stringify(data), {
    status: code,
    headers: { ...headers, 'Content-Type': 'application/json; charset=utf-8' },
  });
}

function bytesToBase64url(bytes) {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

function decode(value, size) {
  if (typeof value !== 'string' || !b64.test(value)) return null;
  try {
    const padded = value.replaceAll('-', '+').replaceAll('_', '/') + '='.repeat((4 - value.length % 4) % 4);
    const binary = atob(padded);
    const result = Uint8Array.from(binary, (c) => c.charCodeAt(0));
    return result.length === size && bytesToBase64url(result) === value ? result : null;
  } catch { return null; }
}

async function sha256(value) {
  return bytesToBase64url(new Uint8Array(await crypto.subtle.digest('SHA-256', value)));
}

function random(size) {
  return bytesToBase64url(crypto.getRandomValues(new Uint8Array(size)));
}

function exactOrigin(value) {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && url.origin === value &&
      url.pathname === '/' && !url.search && !url.hash && !url.username && !url.password;
  } catch { return false; }
}

async function parseBrowserRequest(request) {
  if (request.headers.get('Content-Type') !== 'application/json' ||
      Number(request.headers.get('Content-Length') || 0) > 1024) return null;
  if (!request.body) return null;
  const reader = request.body.getReader();
  const parts = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > 1024) { await reader.cancel(); return null; }
      parts.push(value);
    }
  } catch { return null; }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const part of parts) { bytes.set(part, offset); offset += part.length; }
  let text;
  try { text = new TextDecoder('utf-8', { fatal: true }).decode(bytes); }
  catch { return null; }
  let data;
  try { data = JSON.parse(text); } catch { return null; }
  if (!data || Array.isArray(data) || typeof data !== 'object' ||
      Object.keys(data).sort().join(',') !== 'nonce,publicKey') return null;
  const publicKey = decode(data.publicKey, 65);
  const nonce = decode(data.nonce, 16);
  if (!publicKey || publicKey[0] !== 4 || !nonce) return null;
  try {
    await crypto.subtle.importKey('raw', publicKey, { name: 'ECDH', namedCurve: 'P-256' }, false, []);
  } catch { return null; }
  return { publicKey: data.publicKey, nonce: data.nonce, keyBytes: publicKey };
}

export class PendingSessions extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`CREATE TABLE IF NOT EXISTS pending (
      sid TEXT PRIMARY KEY, public_key TEXT NOT NULL, nonce TEXT NOT NULL,
      key_digest TEXT NOT NULL, token_digest TEXT NOT NULL, expires_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS quotas (
      ip TEXT PRIMARY KEY, started_at INTEGER NOT NULL, count INTEGER NOT NULL
    );`);
  }

  async issue(row, ip, now) {
    const result = this.ctx.storage.transactionSync(() => {
      this.sql.exec('DELETE FROM pending WHERE expires_at <= ?', now);
      this.sql.exec('DELETE FROM quotas WHERE started_at <= ?', now - 60_000);
      const count = this.sql.exec('SELECT count(*) AS n FROM pending').one().n;
      if (count >= 150) return { code: 503, error: 'PACT Web is busy. Try again shortly.' };
      const quota = this.sql.exec('SELECT count FROM quotas WHERE ip = ?', ip).toArray()[0];
      if (quota && quota.count >= 60) return { code: 429, error: 'Too many requests. Try again shortly.' };
      this.sql.exec(`INSERT INTO quotas(ip, started_at, count) VALUES (?, ?, 1)
        ON CONFLICT(ip) DO UPDATE SET count = count + 1`, ip, now);
      this.sql.exec('INSERT INTO pending VALUES (?, ?, ?, ?, ?, ?)',
        row.sid, row.publicKey, row.nonce, row.keyDigest, row.tokenDigest, row.expiresAtMs);
      return { code: 201, first: count === 0 };
    });
    if (result.first) await this.ctx.storage.setAlarm(row.expiresAtMs);
    return { code: result.code, error: result.error };
  }

  lookup(sid, now) {
    const row = this.sql.exec('SELECT public_key, nonce, key_digest, expires_at FROM pending WHERE sid = ?', sid).toArray()[0];
    if (!row || row.expires_at <= now) return null;
    return { publicKey: row.public_key, nonce: row.nonce,
      browserKeyDigest: row.key_digest, expiresAtSeconds: Math.floor(row.expires_at / 1000) };
  }

  viewer(sid, tokenDigest, now, cancel) {
    return this.ctx.storage.transactionSync(() => {
      const row = this.sql.exec('SELECT token_digest, expires_at FROM pending WHERE sid = ?', sid).toArray()[0];
      if (!row || row.expires_at <= now) return { code: 410, status: 'expired' };
      // The capability is random 256-bit material, hashed before storage.
      if (!tokenDigest || row.token_digest !== tokenDigest) return { code: 403, error: 'Not authorized for this request.' };
      if (cancel) {
        this.sql.exec('DELETE FROM pending WHERE sid = ?', sid);
        return { code: 200, status: 'cancelled' };
      }
      return { code: 200, status: 'pending',
        expiresAtSeconds: Math.floor(row.expires_at / 1000), serverNowSeconds: Math.floor(now / 1000) };
    });
  }

  drop(sid) { this.sql.exec('DELETE FROM pending WHERE sid = ?', sid); }

  async alarm() {
    const now = Date.now();
    this.sql.exec('DELETE FROM pending WHERE expires_at <= ?', now);
    this.sql.exec('DELETE FROM quotas WHERE started_at <= ?', now - 60_000);
    const next = this.sql.exec('SELECT min(expires_at) AS expiry FROM pending').one().expiry;
    if (next !== null) await this.ctx.storage.setAlarm(next);
  }
}

export default {
  async fetch(request, env) {
    const configured = env.PACT_WEB_ORIGIN;
    const local = env.PACT_WEB_LOCAL_DEV === '1' &&
      /^http:\/\/127\.0\.0\.1:[0-9]{2,5}$/.test(configured);
    if (!exactOrigin(configured) && !local) return reply(503, { error: 'PACT Web HTTPS origin is not configured.' });
    const url = new URL(request.url);
    if (url.origin !== configured || request.headers.get('Host') !== url.host) {
      return reply(421, { error: 'Unrecognized host.' });
    }
    if (url.search && url.pathname !== '/connect/v1') return reply(404, { error: 'Not found.' });
    if (url.pathname.startsWith('/api/')) {
      const requestOrigin = request.headers.get('Origin');
      if ((request.method !== 'GET' && requestOrigin !== configured) ||
          (request.method === 'GET' && requestOrigin && requestOrigin !== configured)) {
        return reply(403, { error: 'Untrusted origin.' });
      }
      const store = env.PENDING.getByName('pending-v1');
      const now = Date.now();
      if (url.pathname === '/api/pending' && request.method === 'POST') {
        const body = await parseBrowserRequest(request);
        if (!body) return reply(400, { error: 'Invalid browser request.' });
        const sid = random(16);
        const viewerToken = random(32);
        const keyDigest = await sha256(body.keyBytes);
        const tokenDigest = await sha256(decode(viewerToken, 32));
        const expiresAtSeconds = Math.floor(now / 1000) + 120;
        const record = { sid, publicKey: body.publicKey, nonce: body.nonce,
          keyDigest, tokenDigest, expiresAtMs: expiresAtSeconds * 1000 };
        const ipDigest = await sha256(new TextEncoder().encode(request.headers.get('CF-Connecting-IP') || 'unknown'));
        const admitted = await store.issue(record, ipDigest, now);
        if (admitted.code !== 201) return reply(admitted.code, { error: admitted.error });
        const challenge = `${configured}/connect/v1?sid=${sid}&bk=${keyDigest}&n=${body.nonce}&exp=${expiresAtSeconds}`;
        try {
          const matrix = qrcode(0, 'M');
          matrix.addData(challenge);
          matrix.make();
          const qr = `data:image/svg+xml;base64,${btoa(matrix.createSvgTag({ cellSize: 4, margin: 16 }))}`;
          return reply(201, { challenge, qr, sid, browserKeyDigest: keyDigest,
            expiresAtSeconds, serverNowSeconds: Math.floor(now / 1000), viewerToken, localPreview: false });
        } catch {
          await store.drop(sid);
          return reply(500, { error: 'Could not create a QR. Try again.' });
        }
      }
      const match = /^\/api\/pending\/([A-Za-z0-9_-]{22})$/.exec(url.pathname);
      if (match && request.method === 'GET' && request.headers.get('PACT-Native-Lookup') === '1') {
        // A lookup reveals only the QR-bound public key, nonce and expiry.
        // It has no approval, note, account or scope capability.
        const value = await store.lookup(match[1], now);
        return value ? reply(200, value) : reply(410, { status: 'expired' });
      }
      if (match && (request.method === 'GET' || request.method === 'DELETE')) {
        const bearer = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(request.headers.get('Authorization') || '');
        const token = bearer && decode(bearer[1], 32);
        const value = await store.viewer(match[1], token ? await sha256(token) : null, now, request.method === 'DELETE');
        return reply(value.code, Object.fromEntries(Object.entries(value).filter(([key]) => key !== 'code')));
      }
      return reply(404, { error: 'Not found.' });
    }
    if (url.pathname === '/health') return reply(200, { status: 'pending-only' });
    const path = url.pathname === '/connect/v1' ? '/connect.html' : url.pathname;
    const asset = await env.ASSETS.fetch(new Request(new URL(path, configured), request));
    const copy = new Response(asset.body, asset);
    for (const [key, value] of Object.entries(headers)) copy.headers.set(key, value);
    return copy;
  },
};
