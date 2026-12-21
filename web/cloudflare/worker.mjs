import { DurableObject } from 'cloudflare:workers';
import qrcode from 'qrcode-generator';

const headers = {
  'Cache-Control': 'no-store',
  'Content-Security-Policy':
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self' wss:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
};
const b64 = /^[A-Za-z0-9_-]+$/;
const codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const codePattern = /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$/;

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
    const padded =
      value.replaceAll('-', '+').replaceAll('_', '/') +
      '='.repeat((4 - (value.length % 4)) % 4);
    const binary = atob(padded);
    const result = Uint8Array.from(binary, (c) => c.charCodeAt(0));
    if (size != null && result.length !== size) return null;
    return bytesToBase64url(result) === value ? result : null;
  } catch {
    return null;
  }
}

async function sha256(value) {
  return bytesToBase64url(new Uint8Array(await crypto.subtle.digest('SHA-256', value)));
}

function random(size) {
  return bytesToBase64url(crypto.getRandomValues(new Uint8Array(size)));
}

function randomCode(prefix = '') {
  const remaining = 6 - prefix.length;
  const bytes = crypto.getRandomValues(new Uint8Array(remaining));
  let code = prefix;
  for (const b of bytes) code += codeAlphabet[b & 31];
  return code;
}

function pendingStoreFor(env, key) {
  const first = typeof key === 'string' && key.length > 0 ? key[0] : 'A';
  const shard = codeAlphabet.includes(first) ? first : codeAlphabet[0];
  return env.PENDING.getByName(`pending-${shard}`);
}

function exactOrigin(value) {
  try {
    const url = new URL(value);
    return (
      url.protocol === 'https:' &&
      url.origin === value &&
      url.pathname === '/' &&
      !url.search &&
      !url.hash &&
      !url.username &&
      !url.password
    );
  } catch {
    return false;
  }
}

async function readJsonLimited(request, maxBytes) {
  const ct = (request.headers.get('Content-Type') || '').toLowerCase();
  if (
    (ct !== 'application/json' && !ct.startsWith('application/json;')) ||
    Number(request.headers.get('Content-Length') || 0) > maxBytes
  ) {
    return null;
  }
  if (!request.body) return null;
  const reader = request.body.getReader();
  const parts = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > maxBytes) {
        await reader.cancel();
        return null;
      }
      parts.push(value);
    }
  } catch {
    return null;
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const part of parts) {
    bytes.set(part, offset);
    offset += part.length;
  }
  try {
    const text = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
    const parsed = JSON.parse(text);
    return parsed && !Array.isArray(parsed) && typeof parsed === 'object' ? parsed : null;
  } catch {
    return null;
  }
}

async function validateUncompressedP256Key(b64Key) {
  const raw = decode(b64Key, 65);
  if (!raw || raw[0] !== 4) return null;
  try {
    await crypto.subtle.importKey(
      'raw',
      raw,
      { name: 'ECDH', namedCurve: 'P-256' },
      false,
      [],
    );
    return raw;
  } catch {
    return null;
  }
}

function bearerTokenDigestPromise(request) {
  const match = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(
    request.headers.get('Authorization') || '',
  );
  if (match) {
    const raw = decode(match[1], 32);
    return raw ? sha256(raw) : Promise.resolve(null);
  }
  const protoHeader = request.headers.get('Sec-WebSocket-Protocol') || '';
  for (const part of protoHeader.split(',')) {
    const tokenMatch = /^bearer\.([A-Za-z0-9_-]{43})$/.exec(part.trim());
    if (tokenMatch) {
      const raw = decode(tokenMatch[1], 32);
      return raw ? sha256(raw) : Promise.resolve(null);
    }
  }
  return Promise.resolve(null);
}

/**
 * Global coordinator Durable Object holding short-lived (2-min) pending QR
 * requests, unique lookup codes, and per-IP rate budgets. Never holds notes.
 */
export class PendingSessions extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`CREATE TABLE IF NOT EXISTS pending (
      sid TEXT PRIMARY KEY,
      short_code TEXT NOT NULL DEFAULT '',
      public_key TEXT NOT NULL,
      nonce TEXT NOT NULL,
      key_digest TEXT NOT NULL,
      token_digest TEXT NOT NULL,
      native_public_key TEXT,
      confirm_digest TEXT,
      expires_at INTEGER NOT NULL
    );
    CREATE UNIQUE INDEX IF NOT EXISTS pending_short_code ON pending(short_code) WHERE short_code != '';
    CREATE TABLE IF NOT EXISTS quotas (
      ip TEXT PRIMARY KEY,
      started_at INTEGER NOT NULL,
      count INTEGER NOT NULL
    );`);
    // Handle upgrades cleanly if pending schema existed earlier.
    const cols = this.sql.exec('PRAGMA table_info(pending)').toArray().map((c) => c.name);
    if (!cols.includes('short_code')) {
      this.sql.exec("ALTER TABLE pending ADD COLUMN short_code TEXT NOT NULL DEFAULT ''");
    }
    if (!cols.includes('native_public_key')) {
      this.sql.exec('ALTER TABLE pending ADD COLUMN native_public_key TEXT');
    }
    if (!cols.includes('confirm_digest')) {
      this.sql.exec('ALTER TABLE pending ADD COLUMN confirm_digest TEXT');
    }
  }

  async issue(row, ip, now) {
    const result = this.ctx.storage.transactionSync(() => {
      this.sql.exec('DELETE FROM pending WHERE expires_at <= ?', now);
      this.sql.exec('DELETE FROM quotas WHERE started_at <= ?', now - 60_000);
      const count = this.sql.exec('SELECT count(*) AS n FROM pending').one().n;
      if (count >= 200) {
        return { code: 503, error: 'PACT Web is busy. Try again shortly.' };
      }
      const quota = this.sql.exec('SELECT count FROM quotas WHERE ip = ?', ip).toArray()[0];
      if (quota && quota.count >= 90) {
        return { code: 429, error: 'Too many requests. Try again shortly.' };
      }
      // Guarantee unique short code within this shard (preserving shard prefix).
      const shardPrefix = row.shortCode[0];
      let shortCode = row.shortCode;
      let unique = false;
      for (let i = 0; i < 16; i++) {
        const hit = this.sql
          .exec('SELECT 1 FROM pending WHERE short_code = ?', shortCode)
          .toArray();
        if (hit.length === 0) {
          unique = true;
          break;
        }
        shortCode = randomCode(shardPrefix);
      }
      if (!unique) {
        return { code: 503, error: 'PACT Web is busy. Try again shortly.' };
      }
      this.sql.exec(
        `INSERT INTO quotas(ip, started_at, count) VALUES (?, ?, 1)
         ON CONFLICT(ip) DO UPDATE SET count = count + 1`,
        ip,
        now,
      );
      this.sql.exec(
        `INSERT INTO pending
         (sid, short_code, public_key, nonce, key_digest, token_digest, native_public_key, confirm_digest, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, ?)`,
        row.sid,
        shortCode,
        row.publicKey,
        row.nonce,
        row.keyDigest,
        row.tokenDigest,
        row.expiresAtMs,
      );
      return { code: 201, first: count === 0, shortCode };
    });
    if (result.first) await this.ctx.storage.setAlarm(row.expiresAtMs);
    return result;
  }

  lookupBySid(sid, now) {
    const row = this.sql
      .exec(
        'SELECT sid, short_code, public_key, nonce, key_digest, expires_at FROM pending WHERE sid = ?',
        sid,
      )
      .toArray()[0];
    if (!row || row.expires_at <= now || row.short_code.length !== 6) return null;
    return {
      sid: row.sid,
      shortCode: row.short_code,
      publicKey: row.public_key,
      nonce: row.nonce,
      browserKeyDigest: row.key_digest,
      expiresAtSeconds: Math.floor(row.expires_at / 1000),
    };
  }

  lookupByCode(shortCode, ip, now) {
    return this.ctx.storage.transactionSync(() => {
      this.sql.exec('DELETE FROM quotas WHERE started_at <= ?', now - 60_000);
      const qKey = `code:${ip}`;
      const quota = this.sql.exec('SELECT count FROM quotas WHERE ip = ?', qKey).toArray()[0];
      if (quota && quota.count >= 20) {
        return { code: 429, error: 'Too many invalid code attempts. Wait a minute.' };
      }
      const row = this.sql
        .exec(
          'SELECT sid, short_code, public_key, nonce, key_digest, expires_at FROM pending WHERE short_code = ?',
          shortCode,
        )
        .toArray()[0];
      if (!row || row.expires_at <= now || row.short_code.length !== 6) {
        // Charge quota only on failed/missing lookups so valid shared-NAT traffic is not blocked.
        this.sql.exec(
          `INSERT INTO quotas(ip, started_at, count) VALUES (?, ?, 1)
           ON CONFLICT(ip) DO UPDATE SET count = count + 1`,
          qKey,
          now,
        );
        return { code: 410, error: 'Code expired or unavailable.' };
      }
      return {
        code: 200,
        body: {
          sid: row.sid,
          shortCode: row.short_code,
          publicKey: row.public_key,
          nonce: row.nonce,
          browserKeyDigest: row.key_digest,
          expiresAtSeconds: Math.floor(row.expires_at / 1000),
        },
      };
    });
  }

  attachNativeJoin(sid, nativePublicKey, confirmDigest, now) {
    return this.ctx.storage.transactionSync(() => {
      const row = this.sql
        .exec(
          'SELECT sid, public_key, nonce, key_digest, native_public_key, expires_at FROM pending WHERE sid = ?',
          sid,
        )
        .toArray()[0];
      if (!row || row.expires_at <= now) return { ok: false, code: 410 };
      if (row.native_public_key) return { ok: false, code: 409 };
      this.sql.exec(
        'UPDATE pending SET native_public_key = ?, confirm_digest = ? WHERE sid = ?',
        nativePublicKey,
        confirmDigest,
        sid,
      );
      return {
        ok: true,
        browserPublicKey: row.public_key,
        nonce: row.nonce,
        browserKeyDigest: row.key_digest,
        expiresAtSeconds: Math.floor(row.expires_at / 1000),
      };
    });
  }

  viewerStatus(sid, tokenDigest, now, cancel) {
    return this.ctx.storage.transactionSync(() => {
      const row = this.sql
        .exec(
          'SELECT token_digest, native_public_key, confirm_digest, expires_at FROM pending WHERE sid = ?',
          sid,
        )
        .toArray()[0];
      if (!row || row.expires_at <= now) return { code: 410, status: 'expired' };
      if (!tokenDigest || row.token_digest !== tokenDigest) {
        return { code: 403, error: 'Not authorized for this request.' };
      }
      if (cancel) {
        this.sql.exec('DELETE FROM pending WHERE sid = ?', sid);
        return { code: 200, status: 'cancelled' };
      }
      if (row.native_public_key) {
        return {
          code: 200,
          status: 'awaiting_approval',
          nativePublicKey: row.native_public_key,
          expiresAtSeconds: Math.floor(row.expires_at / 1000),
          serverNowSeconds: Math.floor(now / 1000),
        };
      }
      return {
        code: 200,
        status: 'pending',
        expiresAtSeconds: Math.floor(row.expires_at / 1000),
        serverNowSeconds: Math.floor(now / 1000),
      };
    });
  }

  markApproved(sid) {
    // Invalidate shortCode lookup immediately while letting browser finish /prove.
    this.sql.exec('UPDATE pending SET short_code = sid WHERE sid = ?', sid);
  }

  drop(sid) {
    this.sql.exec('DELETE FROM pending WHERE sid = ?', sid);
  }

  async alarm() {
    const now = Date.now();
    this.sql.exec('DELETE FROM pending WHERE expires_at <= ?', now);
    this.sql.exec('DELETE FROM quotas WHERE started_at <= ?', now - 60_000);
    const next = this.sql.exec('SELECT min(expires_at) AS expiry FROM pending').one().expiry;
    if (next !== null) await this.ctx.storage.setAlarm(next);
  }
}

/**
 * Per-session SQLite Durable Object handling key confirmation, explicit
 * approval, bounded encrypted note-frame queue, WebSocket streaming, and leases.
 * Never holds content keys or plaintext note content.
 */
export class WebSyncSession extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`CREATE TABLE IF NOT EXISTS session (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      sid TEXT NOT NULL,
      state TEXT NOT NULL,
      scope_epoch INTEGER NOT NULL DEFAULT 1, access_mode TEXT NOT NULL DEFAULT 'view_only', allow_clipboard INTEGER NOT NULL DEFAULT 0,
      native_public_key TEXT NOT NULL,
      confirm_digest TEXT NOT NULL,
      grant_ciphertext TEXT,
      created_at INTEGER NOT NULL,
      idle_expires_at INTEGER NOT NULL,
      absolute_expires_at INTEGER NOT NULL,
      revoked_at INTEGER
    );
    CREATE TABLE IF NOT EXISTS roles (
      role TEXT PRIMARY KEY CHECK (role IN ('native', 'browser')),
      token_digest TEXT NOT NULL,
      bound_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS frames (
      sequence INTEGER PRIMARY KEY,
      message_id TEXT NOT NULL UNIQUE,
      scope_epoch INTEGER NOT NULL,
      ciphertext TEXT NOT NULL,
      nonce TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS cursors (
      role TEXT PRIMARY KEY,
      last_acked INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL
    );`);
    this.sql.exec(`CREATE TABLE IF NOT EXISTS browser_frames (
      sequence INTEGER PRIMARY KEY AUTOINCREMENT,
      frame_kind TEXT NOT NULL,
      message_id TEXT NOT NULL UNIQUE,
      scope_epoch INTEGER NOT NULL,
      ciphertext TEXT NOT NULL,
      nonce TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );`);
    const sessionCols = this.sql.exec('PRAGMA table_info(session)').toArray().map((c) => c.name);
    if (!sessionCols.includes('access_mode')) {
      this.sql.exec("ALTER TABLE session ADD COLUMN access_mode TEXT NOT NULL DEFAULT 'view_only'");
    }
    if (!sessionCols.includes('allow_clipboard')) {
      this.sql.exec('ALTER TABLE session ADD COLUMN allow_clipboard INTEGER NOT NULL DEFAULT 0');
    }
    this.sockets = new Map();
  }

  async initFromNative(data, now) {
    const existing = this.sql.exec('SELECT state FROM session LIMIT 1').toArray();
    if (existing.length > 0) return { ok: false, code: 409 };
    const nativeTokenDigest = await sha256(decode(data.nativeToken, 32));
    const idleMs = now + 5 * 60_000;
    const absMs = now + 8 * 3600_000;
    this.ctx.storage.transactionSync(() => {
      this.sql.exec(
        `INSERT INTO session
         (id, sid, state, scope_epoch, native_public_key, confirm_digest, grant_ciphertext, created_at, idle_expires_at, absolute_expires_at, revoked_at)
         VALUES (1, ?, 'awaiting_approval', 1, ?, ?, NULL, ?, ?, ?, NULL)`,
        data.sid,
        data.nativePublicKey,
        data.confirmDigest,
        now,
        idleMs,
        absMs,
      );
      this.sql.exec(
        "INSERT INTO roles (role, token_digest, bound_at) VALUES ('native', ?, ?)",
        nativeTokenDigest,
        now,
      );
    });
    await this.ctx.storage.setAlarm(idleMs);
    return { ok: true, idleExpiresAt: idleMs };
  }

  async bindBrowserRole(confirmDigest, browserToken, now) {
    const tokenDigest = await sha256(decode(browserToken, 32));
    return this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session unavailable or expired.' };
      if (s.state !== 'awaiting_approval' && s.state !== 'approved') {
        return { code: 409, error: 'Invalid session state.' };
      }
      if (confirmDigest !== s.confirm_digest) {
        return { code: 403, error: 'Safety confirmation digest mismatch.' };
      }
      const priorBrowser = this.sql
        .exec("SELECT 1 FROM roles WHERE role = 'browser'")
        .toArray();
      if (priorBrowser.length > 0) {
        return { code: 409, error: 'A browser is already bound to this session.' };
      }
      this.sql.exec(
        "INSERT INTO roles (role, token_digest, bound_at) VALUES ('browser', ?, ?)",
        tokenDigest,
        now,
      );
      return { code: 200, state: s.state, scopeEpoch: s.scope_epoch };
    });
  }

  async approve(tokenDigest, grantCiphertext, now, accessMode = 'view_only', allowClipboard = false) {
    const result = this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session expired.' };
      if (!this._hasRole('native', tokenDigest)) {
        return { code: 403, error: 'Unauthorized role.' };
      }
      if (s.state !== 'awaiting_approval') {
        return { code: 409, error: 'Session is already decided.' };
      }
      const nextIdle = Math.min(s.absolute_expires_at, now + 5 * 60_000);
      this.sql.exec(
        "UPDATE session SET state = 'approved', grant_ciphertext = ?, idle_expires_at = ? WHERE id = 1",
        grantCiphertext || null,
        nextIdle,
      );
      const normalizedMode = ['view_only', 'review_write', 'admin'].includes(accessMode) ? accessMode : 'view_only';
      const clipFlag = normalizedMode === 'admin' || Boolean(allowClipboard) ? 1 : 0;
      this.sql.exec(
        'UPDATE session SET access_mode = ?, allow_clipboard = ? WHERE id = 1',
        normalizedMode,
        clipFlag,
      );
      return {
        code: 200,
        status: 'approved',
        scopeEpoch: s.scope_epoch,
        accessMode: normalizedMode,
        allowClipboard: clipFlag === 1,
      };
    });
    if (result.code === 200) {
      this._broadcastToRole('browser', {
        type: 'approved',
        scopeEpoch: result.scopeEpoch,
        accessMode: result.accessMode,
        allowClipboard: result.allowClipboard,
        grantCiphertext: grantCiphertext || null,
      });
    }
    return result;
  }

  async deny(tokenDigest, now) {
    const result = this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session expired.' };
      if (!this._hasRole('native', tokenDigest)) {
        return { code: 403, error: 'Unauthorized role.' };
      }
      this.sql.exec(
        "UPDATE session SET state = 'denied', revoked_at = ? WHERE id = 1",
        now,
      );
      this.sql.exec('DELETE FROM frames');
      this.sql.exec('DELETE FROM browser_frames');
      return { code: 200, status: 'denied' };
    });
    this._closeAllSockets(4403, 'Session denied');
    return result;
  }

  async pushFrames(tokenDigest, frames, now) {
    if (!Array.isArray(frames) || frames.length === 0 || frames.length > 50) {
      return { code: 400, error: 'Invalid frame batch (1-50 frames).' };
    }
    const result = this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session expired.' };
      if (!this._hasRole('native', tokenDigest)) {
        return { code: 403, error: 'Only native PACT may push encrypted note frames.' };
      }
      if (s.state !== 'approved') {
        return { code: 409, error: 'Session is not approved.' };
      }
      const totalCount = this.sql.exec('SELECT count(*) AS n FROM frames').one().n;
      if (totalCount + frames.length > 2500) {
        return { code: 429, error: 'Session frame buffer is full. Retry after browser sync.' };
      }
      const inserted = [];
      for (const f of frames) {
        if (
          !f ||
          typeof f !== 'object' ||
          typeof f.sequence !== 'number' ||
          !Number.isInteger(f.sequence) ||
          f.sequence <= 0 ||
          typeof f.messageId !== 'string' ||
          f.messageId.length < 8 ||
          f.messageId.length > 64 ||
          f.scopeEpoch !== s.scope_epoch ||
          !decode(f.nonce, 12) ||
          typeof f.ciphertext !== 'string' ||
          f.ciphertext.length < 16 ||
          f.ciphertext.length > 96_000 ||
          !b64.test(f.ciphertext)
        ) {
          return { code: 400, error: 'Malformed encrypted frame.' };
        }
        const dup = this.sql
          .exec('SELECT ciphertext FROM frames WHERE sequence = ?', f.sequence)
          .toArray();
        if (dup.length > 0) {
          if (dup[0].ciphertext === f.ciphertext) continue;
          return { code: 409, error: 'Conflicting frame sequence.' };
        }
        this.sql.exec(
          'INSERT INTO frames (sequence, message_id, scope_epoch, ciphertext, nonce, created_at) VALUES (?, ?, ?, ?, ?, ?)',
          f.sequence,
          f.messageId,
          f.scopeEpoch,
          f.ciphertext,
          f.nonce,
          now,
        );
        inserted.push({
          sequence: f.sequence,
          messageId: f.messageId,
          scopeEpoch: f.scopeEpoch,
          nonce: f.nonce,
          ciphertext: f.ciphertext,
        });
      }
      const nextIdle = Math.min(s.absolute_expires_at, now + 5 * 60_000);
      this.sql.exec('UPDATE session SET idle_expires_at = ? WHERE id = 1', nextIdle);
      return { code: 200, accepted: inserted.length, inserted, nextIdle };
    });
    if (result.code === 200) {
      await this.ctx.storage.setAlarm(result.nextIdle);
      for (const f of result.inserted) {
        this._broadcastToRole('browser', { type: 'frame', frame: f });
      }
      return { code: 200, accepted: result.accepted };
    }
    return result;
  }

  async pullFrames(tokenDigest, afterSeq, now) {
    const result = this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session expired or revoked.' };
      if (!this._hasRole('browser', tokenDigest)) {
        return { code: 403, error: 'Unauthorized role.' };
      }
      const nextIdle = Math.min(s.absolute_expires_at, now + 5 * 60_000);
      this.sql.exec('UPDATE session SET idle_expires_at = ? WHERE id = 1', nextIdle);
      const rows =
        s.state === 'approved'
          ? this.sql
              .exec(
                'SELECT sequence, message_id AS messageId, scope_epoch AS scopeEpoch, nonce, ciphertext FROM frames WHERE sequence > ? ORDER BY sequence ASC LIMIT 50',
                afterSeq,
              )
              .toArray()
          : [];
      return {
        code: 200,
        state: s.state,
        scopeEpoch: s.scope_epoch,
        grantCiphertext: s.state === 'approved' ? s.grant_ciphertext : null,
        frames: rows,
        nextIdle,
      };
    });
    if (result.code === 200) {
      await this.ctx.storage.setAlarm(result.nextIdle);
      const { nextIdle, ...publicPayload } = result;
      return publicPayload;
    }
    return result;
  }

  async ackFrames(tokenDigest, sequence, now) {
    const result = this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session expired.' };
      if (!this._hasRole('browser', tokenDigest)) {
        return { code: 403, error: 'Unauthorized role.' };
      }
      const nextIdle = Math.min(s.absolute_expires_at, now + 5 * 60_000);
      this.sql.exec('UPDATE session SET idle_expires_at = ? WHERE id = 1', nextIdle);
      this.sql.exec(
        "INSERT INTO cursors (role, last_acked, updated_at) VALUES ('browser', ?, ?) ON CONFLICT(role) DO UPDATE SET last_acked = max(last_acked, excluded.last_acked), updated_at = excluded.updated_at",
        sequence,
        now,
      );
      // Prune delivered frames once ACKed by the sole bound browser so Push latest stays unbounded.
      this.sql.exec('DELETE FROM frames WHERE sequence <= ?', sequence);
      return { code: 200, acked: sequence, nextIdle };
    });
    if (result.code === 200) {
      await this.ctx.storage.setAlarm(result.nextIdle);
      this._broadcastToRole('native', { type: 'ack', sequence });
      return { code: 200, acked: result.acked };
    }
    return result;
  }

  async pushBrowserFrame(tokenDigest, frame, now) {
    if (
      !frame ||
      typeof frame !== 'object' ||
      !['refresh_request', 'write', 'clipboard'].includes(frame.frameKind) ||
      typeof frame.messageId !== 'string' ||
      !/^[A-Za-z0-9_-]{8,64}$/.test(frame.messageId) ||
      !decode(frame.nonce, 12) ||
      typeof frame.ciphertext !== 'string' ||
      frame.ciphertext.length < 16 ||
      frame.ciphertext.length > 96_000 ||
      !b64.test(frame.ciphertext)
    ) {
      return { code: 400, error: 'Malformed browser command frame.' };
    }
    const result = this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session expired or revoked.' };
      if (!this._hasRole('browser', tokenDigest)) {
        return { code: 403, error: 'Unauthorized role.' };
      }
      if (s.state !== 'approved') {
        return { code: 409, error: 'Session is not approved.' };
      }
      if (frame.scopeEpoch !== s.scope_epoch) {
        return { code: 409, error: 'Stale scope epoch.' };
      }
      if (frame.frameKind === 'write' && s.access_mode === 'view_only') {
        return { code: 403, error: 'Read-only browser session.' };
      }
      if (frame.frameKind === 'clipboard' && s.access_mode !== 'admin' && s.allow_clipboard !== 1) {
        return { code: 403, error: 'Clipboard sharing is not enabled for this browser session.' };
      }
      const dup = this.sql
        .exec('SELECT sequence, frame_kind AS frameKind FROM browser_frames WHERE message_id = ?', frame.messageId)
        .toArray();
      if (dup.length > 0) {
        return { code: 200, sequence: dup[0].sequence, duplicate: true };
      }
      const total = this.sql.exec('SELECT count(*) AS n FROM browser_frames').one().n;
      if (total >= 200) {
        return { code: 429, error: 'Browser command queue is full. Wait for device sync.' };
      }
      this.sql.exec(
        'INSERT INTO browser_frames (frame_kind, message_id, scope_epoch, ciphertext, nonce, created_at) VALUES (?, ?, ?, ?, ?, ?)',
        frame.frameKind,
        frame.messageId,
        frame.scopeEpoch,
        frame.ciphertext,
        frame.nonce,
        now,
      );
      const inserted = this.sql
        .exec(
          'SELECT sequence, frame_kind AS frameKind, message_id AS messageId, scope_epoch AS scopeEpoch, nonce, ciphertext FROM browser_frames WHERE message_id = ?',
          frame.messageId,
        )
        .one();
      const nextIdle = Math.min(s.absolute_expires_at, now + 5 * 60_000);
      this.sql.exec('UPDATE session SET idle_expires_at = ? WHERE id = 1', nextIdle);
      return { code: 200, sequence: inserted.sequence, frame: inserted, nextIdle };
    });
    if (result.code === 200 && !result.duplicate) {
      await this.ctx.storage.setAlarm(result.nextIdle);
      this._broadcastToRole('native', { type: 'browser_frame', frame: result.frame });
      return { code: 200, sequence: result.sequence };
    }
    if (result.code === 200) return { code: 200, sequence: result.sequence };
    return result;
  }

  async pullBrowserFrames(tokenDigest, afterSeq, now) {
    const result = this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session expired or revoked.' };
      if (!this._hasRole('native', tokenDigest)) {
        return { code: 403, error: 'Unauthorized role.' };
      }
      const nextIdle = Math.min(s.absolute_expires_at, now + 5 * 60_000);
      this.sql.exec('UPDATE session SET idle_expires_at = ? WHERE id = 1', nextIdle);
      const rows = this.sql
        .exec(
          'SELECT sequence, frame_kind AS frameKind, message_id AS messageId, scope_epoch AS scopeEpoch, nonce, ciphertext FROM browser_frames WHERE sequence > ? ORDER BY sequence ASC LIMIT 50',
          afterSeq,
        )
        .toArray();
      return { code: 200, state: s.state, frames: rows, nextIdle };
    });
    if (result.code === 200) {
      await this.ctx.storage.setAlarm(result.nextIdle);
      return { code: 200, state: result.state, frames: result.frames };
    }
    return result;
  }

  async ackBrowserFrames(tokenDigest, sequence, now) {
    const result = this.ctx.storage.transactionSync(() => {
      const s = this._activeSession(now);
      if (!s) return { code: 410, error: 'Session expired.' };
      if (!this._hasRole('native', tokenDigest)) {
        return { code: 403, error: 'Unauthorized role.' };
      }
      const nextIdle = Math.min(s.absolute_expires_at, now + 5 * 60_000);
      this.sql.exec('UPDATE session SET idle_expires_at = ? WHERE id = 1', nextIdle);
      this.sql.exec(
        "INSERT INTO cursors (role, last_acked, updated_at) VALUES ('native', ?, ?) ON CONFLICT(role) DO UPDATE SET last_acked = max(last_acked, excluded.last_acked), updated_at = excluded.updated_at",
        sequence,
        now,
      );
      this.sql.exec('DELETE FROM browser_frames WHERE sequence <= ?', sequence);
      return { code: 200, acked: sequence, nextIdle };
    });
    if (result.code === 200) {
      await this.ctx.storage.setAlarm(result.nextIdle);
      return { code: 200, acked: result.acked };
    }
    return result;
  }

  async revoke(tokenDigest, now) {
    const result = this.ctx.storage.transactionSync(() => {
      const rows = this.sql.exec('SELECT state FROM session LIMIT 1').toArray();
      if (rows.length === 0) return { code: 200, status: 'ended' };
      if (
        !this._hasRole('native', tokenDigest) &&
        !this._hasRole('browser', tokenDigest)
      ) {
        return { code: 403, error: 'Unauthorized role.' };
      }
      this.sql.exec(
        "UPDATE session SET state = 'revoked', revoked_at = ? WHERE id = 1",
        now,
      );
      this.sql.exec('DELETE FROM frames');
      this.sql.exec('DELETE FROM browser_frames');
      this.sql.exec('DELETE FROM roles');
      return { code: 200, status: 'ended' };
    });
    if (result.code === 200) {
      this._broadcastToAll({ type: 'revoked' });
      this._closeAllSockets(4403, 'Session revoked');
    }
    return result;
  }

  async fetch(request) {
    if (request.headers.get('Upgrade') !== 'websocket') {
      return reply(426, { error: 'Expected WebSocket upgrade.' });
    }
    const role = new URL(request.url).searchParams.get('role');
    if (role !== 'browser' && role !== 'native') {
      return reply(400, { error: 'Missing role.' });
    }
    const tokenDigest = await bearerTokenDigestPromise(request);
    if (!tokenDigest || !this._activeSession(Date.now()) || !this._hasRole(role, tokenDigest)) {
      return reply(403, { error: 'Unauthorized WebSocket session.' });
    }
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    if (typeof this.ctx.acceptWebSocket === 'function') {
      this.ctx.acceptWebSocket(server, [role]);
    } else {
      server.accept();
      const id = random(8);
      this.sockets.set(id, { role, ws: server });
      server.addEventListener('close', () => this.sockets.delete(id));
      server.addEventListener('error', () => this.sockets.delete(id));
      server.addEventListener('message', (event) =>
        this._handleWsMessage(server, role, event.data),
      );
    }
    const protoHeader = request.headers.get('Sec-WebSocket-Protocol') || '';
    const hasPactProto = protoHeader.split(',').some((p) => p.trim() === 'pact.v1');
    return new Response(null, {
      status: 101,
      webSocket: client,
      headers: hasPactProto ? { 'Sec-WebSocket-Protocol': 'pact.v1' } : undefined,
    });
  }

  async webSocketMessage(ws, message) {
    const role = this.ctx.getTags(ws)[0] || 'browser';
    await this._handleWsMessage(ws, role, message);
  }

  async webSocketClose() {}
  async webSocketError() {}

  async _handleWsMessage(ws, role, raw) {
    try {
      const msg = JSON.parse(String(raw));
      // Read-only security invariant: reject any browser write message.
      if (role === 'browser' && msg.type !== 'ping' && msg.type !== 'ack') {
        ws.send(JSON.stringify({ type: 'error', error: 'Read-only browser session.' }));
        ws.close(4403, 'Read-only policy');
        return;
      }
      if (msg.type === 'ping') {
        const now = Date.now();
        const nextIdle = this.ctx.storage.transactionSync(() => {
          const s = this._activeSession(now);
          if (!s) return null;
          const next = Math.min(s.absolute_expires_at, now + 5 * 60_000);
          this.sql.exec('UPDATE session SET idle_expires_at = ? WHERE id = 1', next);
          return next;
        });
        if (nextIdle === null) {
          ws.close(4408, 'Session expired');
        } else {
          await this.ctx.storage.setAlarm(nextIdle);
        }
      }
    } catch {
      ws.close(4400, 'Malformed message');
    }
  }

  async alarm() {
    const now = Date.now();
    const s = this.sql
      .exec('SELECT idle_expires_at, absolute_expires_at, revoked_at FROM session LIMIT 1')
      .toArray()[0];
    if (!s || s.revoked_at !== null || now >= s.idle_expires_at || now >= s.absolute_expires_at) {
      this.sql.exec("UPDATE session SET state = 'expired', revoked_at = ? WHERE id = 1", now);
      this.sql.exec('DELETE FROM frames');
      this.sql.exec('DELETE FROM browser_frames');
      this.sql.exec('DELETE FROM roles');
      this._closeAllSockets(4408, 'Session expired');
    } else {
      await this.ctx.storage.setAlarm(Math.min(s.idle_expires_at, s.absolute_expires_at));
    }
  }

  _activeSession(now) {
    const s = this.sql.exec('SELECT * FROM session LIMIT 1').toArray()[0];
    if (!s || s.revoked_at !== null || s.state === 'denied' || s.state === 'revoked' || s.state === 'expired') {
      return null;
    }
    if (now >= s.idle_expires_at || now >= s.absolute_expires_at) return null;
    return s;
  }

  _hasRole(role, tokenDigest) {
    if (!tokenDigest) return false;
    const rows = this.sql
      .exec('SELECT token_digest FROM roles WHERE role = ?', role)
      .toArray();
    return rows.length === 1 && rows[0].token_digest === tokenDigest;
  }

  _broadcastToRole(role, payload) {
    const text = JSON.stringify(payload);
    if (typeof this.ctx.getWebSockets === 'function') {
      for (const ws of this.ctx.getWebSockets(role)) {
        try { ws.send(text); } catch {}
      }
    }
    for (const entry of this.sockets.values()) {
      if (entry.role === role) {
        try { entry.ws.send(text); } catch {}
      }
    }
  }

  _broadcastToAll(payload) {
    const text = JSON.stringify(payload);
    if (typeof this.ctx.getWebSockets === 'function') {
      for (const ws of this.ctx.getWebSockets()) {
        try { ws.send(text); } catch {}
      }
    }
    for (const entry of this.sockets.values()) {
      try { entry.ws.send(text); } catch {}
    }
  }

  _closeAllSockets(code, reason) {
    if (typeof this.ctx.getWebSockets === 'function') {
      for (const ws of this.ctx.getWebSockets()) {
        try { ws.close(code, reason); } catch {}
      }
    }
    for (const entry of this.sockets.values()) {
      try { entry.ws.close(code, reason); } catch {}
    }
    this.sockets.clear();
  }
}

export default {
  async fetch(request, env) {
    const configured = env.PACT_WEB_ORIGIN;
    const local =
      env.PACT_WEB_LOCAL_DEV === '1' &&
      /^http:\/\/127\.0\.0\.1:[0-9]{2,5}$/.test(configured);
    if (!exactOrigin(configured) && !local) {
      return reply(503, { error: 'PACT Web HTTPS origin is not configured.' });
    }
    const url = new URL(request.url);
    if (url.origin !== configured || request.headers.get('Host') !== url.host) {
      return reply(421, { error: 'Unrecognized host.' });
    }
    const allowQuery =
      url.pathname === '/connect/v1' ||
      (url.pathname.startsWith('/api/v1/sessions/') &&
        (url.pathname.endsWith('/frames') ||
          url.pathname.endsWith('/browser-frames') ||
          url.pathname.endsWith('/stream')));
    if (url.search && !allowQuery) {
      return reply(404, { error: 'Not found.' });
    }
    const downloads = {
      '/download/android': 'https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/download/v16.6.0-preview.1/PACT-Android-v16.6.0-preview.1-signed.apk',
      '/download/windows': 'https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/download/v16.6.0-preview.1/PACT-Windows-v16.6.0-preview.1-unsigned.zip',
    };
    if (request.method === 'GET' && Object.hasOwn(downloads, url.pathname)) {
      return Response.redirect(downloads[url.pathname], 302);
    }

    if (url.pathname.startsWith('/api/')) {
      const requestOrigin = request.headers.get('Origin');
      if (requestOrigin && requestOrigin !== configured) {
        return reply(403, { error: 'Untrusted origin.' });
      }

      const now = Date.now();
      const ipRaw = request.headers.get('CF-Connecting-IP') || 'unknown';
      const ipDigest = await sha256(new TextEncoder().encode(ipRaw));

      // 1. Create pending QR & short lookup code (sharded across 32 PendingSessions DOs)
      if (url.pathname === '/api/pending' && request.method === 'POST') {
        if (requestOrigin !== configured) return reply(403, { error: 'Untrusted origin.' });
        const body = await readJsonLimited(request, 1024);
        if (!body || Object.keys(body).sort().join(',') !== 'nonce,publicKey') {
          return reply(400, { error: 'Invalid browser request.' });
        }
        const keyBytes = await validateUncompressedP256Key(body.publicKey);
        const nonceBytes = decode(body.nonce, 16);
        if (!keyBytes || !nonceBytes) return reply(400, { error: 'Invalid browser key.' });

        const shardPrefix = codeAlphabet[crypto.getRandomValues(new Uint8Array(1))[0] & 31];
        const sid = shardPrefix + random(16).slice(1);
        const shortCode = randomCode(shardPrefix);
        const pendingStore = pendingStoreFor(env, shardPrefix);
        const viewerToken = random(32);
        const keyDigest = await sha256(keyBytes);
        const tokenDigest = await sha256(decode(viewerToken, 32));
        const expiresAtSeconds = Math.floor(now / 1000) + 120;
        const admitted = await pendingStore.issue(
          {
            sid,
            shortCode,
            publicKey: body.publicKey,
            nonce: body.nonce,
            keyDigest,
            tokenDigest,
            expiresAtMs: expiresAtSeconds * 1000,
          },
          ipDigest,
          now,
        );
        if (admitted.code !== 201) return reply(admitted.code, { error: admitted.error });
        const challenge = `${configured}/connect/v1?sid=${sid}&bk=${keyDigest}&n=${body.nonce}&exp=${expiresAtSeconds}`;
        try {
          const matrix = qrcode(0, 'M');
          matrix.addData(challenge);
          matrix.make();
          const qr = `data:image/svg+xml;base64,${btoa(
            matrix.createSvgTag({ cellSize: 4, margin: 16 }),
          )}`;
          return reply(201, {
            challenge,
            qr,
            sid,
            shortCode: admitted.shortCode,
            browserKeyDigest: keyDigest,
            expiresAtSeconds,
            serverNowSeconds: Math.floor(now / 1000),
            viewerToken,
            localPreview: false,
          });
        } catch {
          await pendingStore.drop(sid);
          return reply(500, { error: 'Could not create QR. Try again.' });
        }
      }

      // 2. Native lookup by short code
      const codeMatch = /^\/api\/pending\/code\/([A-Za-z0-9]{6})$/.exec(url.pathname);
      if (codeMatch && request.method === 'GET' && request.headers.get('PACT-Native-Lookup') === '1') {
        const cleanCode = codeMatch[1].toUpperCase();
        if (!codePattern.test(cleanCode)) return reply(410, { error: 'Unavailable.' });
        const looked = await pendingStoreFor(env, cleanCode).lookupByCode(cleanCode, ipDigest, now);
        return looked.code === 200 ? reply(200, looked.body) : reply(looked.code, { error: looked.error });
      }

      // 3. Native lookup by sid OR browser viewer status/cancel
      const pendingMatch = /^\/api\/pending\/([A-Za-z0-9_-]{22})$/.exec(url.pathname);
      if (pendingMatch) {
        const pendingStore = pendingStoreFor(env, pendingMatch[1]);
        if (request.method === 'GET' && request.headers.get('PACT-Native-Lookup') === '1') {
          const val = await pendingStore.lookupBySid(pendingMatch[1], now);
          return val ? reply(200, val) : reply(410, { status: 'expired' });
        }
        if (request.method === 'GET' || request.method === 'DELETE') {
          const tokenDigest = await bearerTokenDigestPromise(request);
          const val = await pendingStore.viewerStatus(
            pendingMatch[1],
            tokenDigest,
            now,
            request.method === 'DELETE',
          );
          return reply(
            val.code,
            Object.fromEntries(Object.entries(val).filter(([k]) => k !== 'code')),
          );
        }
      }

      // 4. Per-session active relay endpoints (/api/v1/sessions/{sid}/...)
      const sessionMatch = /^\/api\/v1\/sessions\/([A-Za-z0-9_-]{22})\/(join|prove|approve|deny|frames|ack|browser-frames|browser-ack|revoke|stream)$/.exec(
        url.pathname,
      );
      if (sessionMatch) {
        const [, sid, action] = sessionMatch;
        const pendingStore = pendingStoreFor(env, sid);
        const sessionObj = env.SESSIONS.get(env.SESSIONS.idFromName(sid));

        if (action === 'join' && request.method === 'POST') {
          const body = await readJsonLimited(request, 1024);
          if (!body || typeof body.nativePublicKey !== 'string' || typeof body.confirmDigest !== 'string') {
            return reply(400, { error: 'Invalid join request.' });
          }
          if (!(await validateUncompressedP256Key(body.nativePublicKey)) || !decode(body.confirmDigest, 32)) {
            return reply(400, { error: 'Invalid native key or confirmation digest.' });
          }
          const attached = await pendingStore.attachNativeJoin(
            sid,
            body.nativePublicKey,
            body.confirmDigest,
            now,
          );
          if (!attached.ok) return reply(attached.code, { error: 'Pending request unavailable.' });
          const nativeToken = random(32);
          const init = await sessionObj.initFromNative(
            {
              sid,
              nativeToken,
              nativePublicKey: body.nativePublicKey,
              confirmDigest: body.confirmDigest,
            },
            now,
          );
          if (!init.ok) return reply(init.code, { error: 'Session conflict.' });
          return reply(200, {
            sid,
            nativeToken,
            browserPublicKey: attached.browserPublicKey,
            nonce: attached.nonce,
            browserKeyDigest: attached.browserKeyDigest,
            expiresAtSeconds: attached.expiresAtSeconds,
          });
        }

        if (action === 'prove' && request.method === 'POST') {
          const pendingTokenDigest = await bearerTokenDigestPromise(request);
          const pStatus = await pendingStore.viewerStatus(sid, pendingTokenDigest, now, false);
          if (pStatus.code !== 200 || pStatus.status !== 'awaiting_approval') {
            return reply(pStatus.code === 200 ? 409 : pStatus.code, { error: 'Cannot prove session yet.' });
          }
          const body = await readJsonLimited(request, 512);
          if (!body || !decode(body.confirmDigest, 32)) {
            return reply(400, { error: 'Missing confirmation digest.' });
          }
          const browserToken = random(32);
          const res = await sessionObj.bindBrowserRole(body.confirmDigest, browserToken, now);
          if (res.code !== 200) return reply(res.code, { error: res.error });
          await pendingStore.drop(sid);
          return reply(200, {
            browserToken,
            state: res.state,
            scopeEpoch: res.scopeEpoch,
          });
        }

        const tokenDigest = await bearerTokenDigestPromise(request);

        if (action === 'approve' && request.method === 'POST') {
          const body = await readJsonLimited(request, 16_384);
          if (!body) return reply(400, { error: 'Invalid approval payload.' });
          const grantCiphertext = typeof body.grantCiphertext === 'string' ? body.grantCiphertext : null;
          const accessMode = typeof body.accessMode === 'string' ? body.accessMode : 'view_only';
          const allowClipboard = Boolean(body.allowClipboard);
          const res = await sessionObj.approve(tokenDigest, grantCiphertext, now, accessMode, allowClipboard);
          if (res.code === 200) await pendingStore.markApproved(sid);
          return reply(res.code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'deny' && request.method === 'POST') {
          await pendingStore.drop(sid);
          const res = await sessionObj.deny(tokenDigest, now);
          return reply(res.code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'frames' && request.method === 'POST') {
          const body = await readJsonLimited(request, 128 * 1024);
          if (!body) return reply(400, { error: 'Invalid frames payload.' });
          const res = await sessionObj.pushFrames(tokenDigest, body.frames, now);
          return reply(res.code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'frames' && request.method === 'GET') {
          const afterSeq = Math.max(0, Number(url.searchParams.get('after') || 0) || 0);
          const res = await sessionObj.pullFrames(tokenDigest, afterSeq, now);
          const code = res.code || 200;
          return reply(code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'ack' && request.method === 'POST') {
          const body = await readJsonLimited(request, 256);
          if (!body || typeof body.sequence !== 'number') return reply(400, { error: 'Invalid ack.' });
          const res = await sessionObj.ackFrames(tokenDigest, body.sequence, now);
          return reply(res.code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'browser-frames' && request.method === 'POST') {
          const body = await readJsonLimited(request, 128 * 1024);
          if (!body) return reply(400, { error: 'Invalid browser frame payload.' });
          const res = await sessionObj.pushBrowserFrame(tokenDigest, body.frame, now);
          return reply(res.code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'browser-frames' && request.method === 'GET') {
          const afterSeq = Math.max(0, Number(url.searchParams.get('after') || 0) || 0);
          const res = await sessionObj.pullBrowserFrames(tokenDigest, afterSeq, now);
          const code = res.code || 200;
          return reply(code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'browser-ack' && request.method === 'POST') {
          const body = await readJsonLimited(request, 256);
          if (!body || typeof body.sequence !== 'number') return reply(400, { error: 'Invalid ack.' });
          const res = await sessionObj.ackBrowserFrames(tokenDigest, body.sequence, now);
          return reply(res.code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'revoke' && request.method === 'POST') {
          await pendingStore.drop(sid);
          const res = await sessionObj.revoke(tokenDigest, now);
          return reply(res.code, Object.fromEntries(Object.entries(res).filter(([k]) => k !== 'code')));
        }

        if (action === 'stream') {
          return sessionObj.fetch(request);
        }
      }

      return reply(404, { error: 'Not found.' });
    }

    if (url.pathname === '/.well-known/assetlinks.json') {
      const fingerprint = (env.PACT_ANDROID_CERT_SHA256 || '').trim();
      const statements = fingerprint
        ? [
            {
              relation: ['delegate_permission/common.handle_all_urls'],
              target: {
                namespace: 'android_app',
                package_name: 'io.github.suvrasandeep.pact',
                sha256_cert_fingerprints: [fingerprint],
              },
            },
          ]
        : [];
      return new Response(JSON.stringify(statements), {
        status: 200,
        headers: { ...headers, 'Content-Type': 'application/json; charset=utf-8' },
      });
    }
    if (url.pathname === '/health') return reply(200, { status: 'web-qr-relay-ready' });
    const path =
      url.pathname === '/'
        ? '/index.html'
        : url.pathname === '/connect/v1'
          ? '/connect.html'
          : url.pathname;
    const asset = await env.ASSETS.fetch(new Request(new URL(path, configured), request));
    const copy = new Response(asset.body, asset);
    for (const [key, value] of Object.entries(headers)) copy.headers.set(key, value);
    return copy;
  },
};
