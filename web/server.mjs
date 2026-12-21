import { createHash, createECDH, randomBytes, timingSafeEqual } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import QRCode from 'qrcode';

const base = new URL('./public/', import.meta.url);
const assets = new Map([
  ['/', ['index.html', 'text/html; charset=utf-8']],
  ['/connect/v1', ['connect.html', 'text/html; charset=utf-8']],
  ['/app.css', ['app.css', 'text/css; charset=utf-8']],
  ['/app.js', ['app.js', 'text/javascript; charset=utf-8']],
  ['/about.js', ['about.js', 'text/javascript; charset=utf-8']],
  ['/about-data.js', ['about-data.js', 'text/javascript; charset=utf-8']],
  ['/favicon.svg', ['favicon.svg', 'image/svg+xml']],
  ['/android-download-qr.svg', ['android-download-qr.svg', 'image/svg+xml']],
  ['/windows-download-qr.svg', ['windows-download-qr.svg', 'image/svg+xml']],
]);
const downloads = new Map([
  ['/download/android', 'https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/download/v16.6.0-preview.1/PACT-Android-v16.6.0-preview.1-signed.apk'],
  ['/download/windows', 'https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/download/v16.6.0-preview.1/PACT-Windows-v16.6.0-preview.1-unsigned.zip'],
]);
const twoMinutes = 120_000;
const minute = 60_000;
const base64url = /^[A-Za-z0-9_-]+$/;
const securityHeaders = {
  'Cache-Control': 'no-store',
  'Content-Security-Policy': "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
};

function send(res, code, value, type = 'application/json; charset=utf-8') {
  res.writeHead(code, { ...securityHeaders, 'Content-Type': type });
  res.end(type.startsWith('application/json') ? JSON.stringify(value) : value);
}

function decodeCanonical(value, length) {
  if (typeof value !== 'string' || !base64url.test(value)) return null;
  const bytes = Buffer.from(value, 'base64url');
  return bytes.length === length && bytes.toString('base64url') === value
    ? bytes
    : null;
}

async function bodyJson(req) {
  if (req.headers['content-type'] !== 'application/json') return null;
  const declared = Number(req.headers['content-length']);
  if (Number.isFinite(declared) && declared > 1024) return null;
  let text = '';
  for await (const part of req) {
    text += part.toString('utf8');
    if (text.length > 1024) return null;
  }
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

function validPublicKey(value) {
  const bytes = decodeCanonical(value, 65);
  if (!bytes || bytes[0] !== 4) return null;
  try {
    const validator = createECDH('prime256v1');
    validator.generateKeys();
    validator.computeSecret(bytes);
    return bytes;
  } catch {
    return null;
  }
}

function allowedOrigin(value) {
  const url = new URL(value);
  if (url.origin !== value || url.pathname !== '/' || url.search || url.hash || url.username || url.password) {
    throw new Error('PACT_WEB_ORIGIN must be a canonical origin with no path or credentials.');
  }
  const local = url.hostname === 'localhost' || url.hostname === '127.0.0.1';
  if (url.protocol !== 'https:' && !(local && url.protocol === 'http:')) {
    throw new Error('PACT_WEB_ORIGIN must use HTTPS, except loopback development.');
  }
  return url;
}

/** Pending requests only. No approval, user lookup, note access or durable login. */
export function createWebServer({
  publicOrigin,
  now = () => Date.now(),
  maxPending = 150,
  maxPerMinute = 60,
} = {}) {
  const origin = allowedOrigin(publicOrigin);
  const pending = new Map();
  const requests = new Map();

  function clean(time) {
    for (const [id, item] of pending) {
      if (time >= item.expiresAtMs) pending.delete(id);
    }
    for (const [ip, item] of requests) {
      if (time - item.startedAt >= minute) requests.delete(ip);
    }
  }

  const server = createServer(async (req, res) => {
    const time = now();
    clean(time);
    if (req.headers.host !== origin.host) {
      send(res, 421, { error: 'Unrecognized host.' });
      return;
    }
    const url = new URL(req.url, publicOrigin);
    if (url.origin !== publicOrigin) {
      send(res, 421, { error: 'Unrecognized origin.' });
      return;
    }
    if (req.method === 'GET' && !url.search && downloads.has(url.pathname)) {
      res.writeHead(302, { ...securityHeaders, Location: downloads.get(url.pathname) });
      res.end();
      return;
    }
    if (req.method === 'GET' && assets.has(url.pathname) &&
        (!url.search || url.pathname === '/connect/v1')) {
      const [name, type] = assets.get(url.pathname);
      send(res, 200, await readFile(fileURLToPath(new URL(name, base))), type);
      return;
    }
    if (req.method === 'GET' && url.pathname === '/health' && !url.search) {
      send(res, 200, { status: 'pending-only' });
      return;
    }
    if (url.pathname.startsWith('/api/')) {
      if ((req.method !== 'GET' && req.headers.origin !== publicOrigin) ||
          (req.method === 'GET' && req.headers.origin && req.headers.origin !== publicOrigin)) {
        send(res, 403, { error: 'Untrusted origin.' });
        return;
      }
      if (req.method === 'POST' && url.pathname === '/api/pending' && !url.search) {
        const ip = req.socket.remoteAddress ?? 'unknown';
        const quota = requests.get(ip);
        if (quota && quota.count >= maxPerMinute) {
          send(res, 429, { error: 'Too many requests. Try again shortly.' });
          return;
        }
        if (pending.size >= maxPending) {
          send(res, 503, { error: 'PACT Web is busy. Try again shortly.' });
          return;
        }
        requests.set(ip, quota
          ? { startedAt: quota.startedAt, count: quota.count + 1 }
          : { startedAt: time, count: 1 });
        const body = await bodyJson(req);
        if (!body || typeof body !== 'object' || Array.isArray(body) ||
            Object.keys(body).sort().join(',') !== 'nonce,publicKey') {
          send(res, 400, { error: 'Invalid browser request.' });
          return;
        }
        const key = validPublicKey(body.publicKey);
        const nonce = decodeCanonical(body.nonce, 16);
        if (!key || !nonce) {
          send(res, 400, { error: 'Invalid browser request.' });
          return;
        }
        let sid;
        do { sid = randomBytes(16).toString('base64url'); }
        while (pending.has(sid));
        const viewerToken = randomBytes(32).toString('base64url');
        const expiresAtSeconds = Math.floor(time / 1000) + 120;
        const expiresAtMs = expiresAtSeconds * 1000;
        const browserKeyDigest = createHash('sha256').update(key).digest('base64url');
        const challenge = `${publicOrigin}/connect/v1?sid=${sid}&bk=${browserKeyDigest}&n=${body.nonce}&exp=${expiresAtSeconds}`;
        pending.set(sid, {
          publicKey: key,
          nonce,
          expiresAtMs,
          viewerTokenHash: createHash('sha256').update(viewerToken).digest(),
        });
        try {
          const qr = await QRCode.toDataURL(challenge, { errorCorrectionLevel: 'M', margin: 4, width: 256 });
          send(res, 201, { challenge, qr, sid, browserKeyDigest, expiresAtSeconds, serverNowSeconds: Math.floor(time / 1000), viewerToken, localPreview: origin.protocol === 'http:' });
        } catch {
          pending.delete(sid);
          send(res, 500, { error: 'Could not create a QR. Try again.' });
        }
        return;
      }
      const match = /^\/api\/pending\/([A-Za-z0-9_-]{22})$/.exec(url.pathname);
      if (match && !url.search && (req.method === 'GET' || req.method === 'DELETE')) {
        const sid = match[1];
        const item = pending.get(sid);
        if (!item) {
          send(res, 410, { status: 'expired' });
          return;
        }
        const token = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(req.headers.authorization ?? '');
        const tokenHash = token && createHash('sha256').update(token[1]).digest();
        if (!tokenHash || !timingSafeEqual(tokenHash, item.viewerTokenHash)) {
          send(res, 403, { error: 'Not authorized for this request.' });
          return;
        }
        if (req.method === 'DELETE') {
          pending.delete(sid);
          send(res, 200, { status: 'cancelled' });
        } else {
          send(res, 200, { status: 'pending', expiresAtSeconds: Math.floor(item.expiresAtMs / 1000), serverNowSeconds: Math.floor(time / 1000) });
        }
        return;
      }
      send(res, 404, { error: 'Not found.' });
      return;
    }
    send(res, 404, { error: 'Not found.' });
  });
  server.requestTimeout = 10_000;
  server.headersTimeout = 5_000;
  server.maxRequestsPerSocket = 100;
  return server;
}
