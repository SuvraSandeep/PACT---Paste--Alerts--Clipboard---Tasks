const enc = new TextEncoder();
const dec = new TextDecoder('utf-8', { fatal: true });

const el = {
  connPill: document.getElementById('conn-pill'),
  headerDisconnect: document.getElementById('header-disconnect'),
  pairingPanel: document.getElementById('pairing-panel'),
  notesPanel: document.getElementById('notes-panel'),
  statusDot: document.getElementById('status-dot'),
  status: document.getElementById('status'),
  qrSection: document.getElementById('qr-section'),
  qr: document.getElementById('qr'),
  qrPlaceholder: document.getElementById('qr-placeholder'),
  shortCodeBox: document.getElementById('short-code-box'),
  shortCode: document.getElementById('short-code'),
  copyCode: document.getElementById('copy-code'),
  safetyBox: document.getElementById('safety-box'),
  safetyCode: document.getElementById('safety-code'),
  timer: document.getElementById('timer'),
  origin: document.getElementById('origin'),
  newCode: document.getElementById('new-code'),
  cancel: document.getElementById('cancel'),
  message: document.getElementById('message'),
  scopeBadge: document.getElementById('scope-badge'),
  accessBadge: document.getElementById('access-badge'),
  copyPolicyBadge: document.getElementById('copy-policy-badge'),
  transportBadge: document.getElementById('transport-badge'),
  verifyBadge: document.getElementById('verify-badge'),
  sessionCount: document.getElementById('session-count'),
  searchInput: document.getElementById('search-input'),
  refreshBtn: document.getElementById('refresh-btn'),
  disconnectBtn: document.getElementById('disconnect-btn'),
  clipboardBox: document.getElementById('clipboard-box'),
  clipboardStatus: document.getElementById('clipboard-status'),
  clipboardAuto: document.getElementById('clipboard-auto'),
  clipboardInput: document.getElementById('clipboard-input'),
  clipboardPull: document.getElementById('clipboard-pull'),
  clipboardPush: document.getElementById('clipboard-push'),
  clipboardCopy: document.getElementById('clipboard-copy'),
  composeBox: document.getElementById('compose-box'),
  composeHeading: document.getElementById('compose-heading'),
  composeHint: document.getElementById('compose-hint'),
  composeStatus: document.getElementById('compose-status'),
  composeFolder: document.getElementById('compose-folder'),
  composeBody: document.getElementById('compose-body'),
  composeSubmit: document.getElementById('compose-submit'),
  composeCancel: document.getElementById('compose-cancel'),
  notesStatus: document.getElementById('notes-status'),
  emptyNotes: document.getElementById('empty-notes'),
  notesList: document.getElementById('notes-list'),
};

let session = null;
let sequence = 0;
let clockOffsetSeconds = 0;
let polling = false;
let framesPolling = false;
let streamSocket = null;
let lastAckedSeq = 0;
let frameQueue = Promise.resolve();
let commitTimer = null;
let wsReconnectTimer = null;
let wsBackoffMs = 2000;
let wsPingTimer = null;
let editingNoteId = null;
let lastSentClipboard = '';
const resumedSessionKey = 'pact-web-active-session-v1';

function forgetSavedSession() {
  try { sessionStorage.removeItem(resumedSessionKey); } catch {}
}

// Keep only the approved tab session. The relay still enforces revoke and
// expiry; a refreshed page validates the bearer before displaying saved notes.
function saveApprovedSession(current) {
  if (session !== current || current.stage !== 'approved' || !current.resumeTrafficKeyB64) return false;
  try {
    sessionStorage.setItem(resumedSessionKey, JSON.stringify({
      sid: current.sid,
      browserToken: current.browserToken,
      scopeEpoch: current.scopeEpoch,
      trafficKey: current.resumeTrafficKeyB64,
      lastSequence: current.lastSequence,
      grant: current.grant,
      notes: [...current.notes.values()],
      expectedDigest: current.expectedDigest,
      expectedCount: current.expectedCount,
    }));
    return true;
  } catch {
    el.notesStatus.hidden = false;
    el.notesStatus.textContent = 'This browser cannot retain this tab session. Keep it open, or reconnect after refresh.';
    return false;
  }
}

async function resumeApprovedSession() {
  try {
    const raw = sessionStorage.getItem(resumedSessionKey);
    if (!raw) return false;
    const saved = JSON.parse(raw);
    if (!/^[A-Za-z0-9_-]{22}$/.test(saved.sid) ||
        typeof saved.browserToken !== 'string' ||
        !/^[A-Za-z0-9_-]{32,}$/.test(saved.browserToken) ||
        !Number.isInteger(saved.scopeEpoch) || saved.scopeEpoch < 1 ||
        !Number.isSafeInteger(saved.lastSequence) || saved.lastSequence < 0 ||
        !Array.isArray(saved.notes) || saved.notes.length > 2500 ||
        !saved.notes.every((note) =>
          note && typeof note.id === 'string' && note.id.length <= 128 &&
          typeof note.body === 'string')) {
      throw new Error('Invalid saved tab session.');
    }
    const trafficRaw = unbase64url(saved.trafficKey);
    if (trafficRaw.length !== 32) throw new Error('Invalid saved tab key.');
    const trafficKey = await crypto.subtle.importKey(
      'raw', trafficRaw, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt'],
    );
    trafficRaw.fill(0);
    session = {
      sid: saved.sid,
      browserToken: saved.browserToken,
      viewerToken: null,
      stage: 'resuming',
      trafficKey,
      resumeTrafficKeyB64: saved.trafficKey,
      scopeEpoch: saved.scopeEpoch,
      grant: saved.grant && typeof saved.grant === 'object' ? saved.grant : null,
      grantRaw: null,
      lastSequence: saved.lastSequence,
      notes: new Map(saved.notes.map((note) => [note.id, note])),
      chunks: new Map(),
      expectedDigest: saved.expectedDigest || null,
      expectedCount: saved.expectedCount ?? null,
    };
    lastAckedSeq = saved.lastSequence;
    showPlaceholderState('Reconnecting to PACT', 'Checking your approved browser session…');
    await pollFrames();
    return session !== null;
  } catch {
    clearSessionMemory();
    return false;
  }
}

function base64url(bytes) {
  let text = '';
  for (const byte of bytes) text += String.fromCharCode(byte);
  return btoa(text).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

function unbase64url(text) {
  if (typeof text !== 'string' || !/^[A-Za-z0-9_-]+$/.test(text)) {
    throw new Error('Malformed encoded payload.');
  }
  const padded = text.replaceAll('-', '+').replaceAll('_', '/') + '='.repeat((4 - (text.length % 4)) % 4);
  const bin = atob(padded);
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

async function sha256B64(bytes) {
  return base64url(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)));
}

function setPill(label, tone = '') {
  el.connPill.textContent = label;
  el.connPill.className = `pill ${tone}`.trim();
}

function setStatus(label, detail = '', tone = '') {
  el.status.textContent = label;
  el.statusDot.className = `status-dot ${tone}`.trim();
  el.message.textContent = detail;
}

function resetComposeForm() {
  editingNoteId = null;
  el.composeHeading.textContent = 'Write back to PACT';
  el.composeBody.value = '';
  el.composeSubmit.textContent = session?.grant?.accessMode === 'admin' ? 'Save on Device' : 'Send for Review & Save';
  el.composeCancel.hidden = true;
}

function resetNotesUi() {
  el.notesPanel.hidden = true;
  el.pairingPanel.hidden = false;
  el.headerDisconnect.hidden = true;
  el.clipboardBox.hidden = true;
  el.composeBox.hidden = true;
  el.composeStatus.hidden = true;
  el.composeStatus.textContent = '';
  el.clipboardInput.value = '';
  el.notesList.replaceChildren();
  el.emptyNotes.hidden = true;
  el.notesStatus.hidden = true;
  el.notesStatus.textContent = '';
  el.searchInput.value = '';
  lastSentClipboard = '';
  resetComposeForm();
}

function clearSessionMemory() {
  forgetSavedSession();
  if (commitTimer) { clearTimeout(commitTimer); commitTimer = null; }
  if (wsReconnectTimer) { clearTimeout(wsReconnectTimer); wsReconnectTimer = null; }
  if (wsPingTimer) { clearInterval(wsPingTimer); wsPingTimer = null; }
  wsBackoffMs = 2000;
  if (streamSocket) {
    try { streamSocket.close(1000, 'Done'); } catch {}
    streamSocket = null;
  }
  session = null;
  lastAckedSeq = 0;
}

function showPlaceholderState(label, detail = '', tone = '') {
  el.qrSection.hidden = false;
  el.qr.hidden = true;
  el.qr.removeAttribute('src');
  el.qrPlaceholder.hidden = false;
  el.qrPlaceholder.textContent = label;
  el.shortCodeBox.hidden = true;
  el.safetyBox.hidden = true;
  el.timer.textContent = '';
  el.origin.textContent = '';
  el.cancel.disabled = true;
  setStatus(label, detail, tone);
  setPill(label, tone === 'err' ? 'err' : 'warn');
}

function formatSafetyCode(confirmKeyBytes) {
  let num = 0n;
  for (let i = 0; i < 8; i++) {
    num = (num << 8n) | BigInt(confirmKeyBytes[i]);
  }
  const digits = (num % 1000000000000n).toString().padStart(12, '0');
  return `${digits.slice(0, 3)} ${digits.slice(3, 6)} ${digits.slice(6, 9)} ${digits.slice(9, 12)}`;
}

async function deriveSessionKeys(current, nativePubB64) {
  const nativeRaw = unbase64url(nativePubB64);
  if (nativeRaw.length !== 65 || nativeRaw[0] !== 4) {
    throw new Error('Invalid device public key.');
  }
  const peerKey = await crypto.subtle.importKey(
    'raw',
    nativeRaw,
    { name: 'ECDH', namedCurve: 'P-256' },
    false,
    [],
  );
  const sharedBits = new Uint8Array(
    await crypto.subtle.deriveBits({ name: 'ECDH', public: peerKey }, current.privateKey, 256),
  );
  const transcript = `PACT-WEB-V1|${location.origin}|${current.sid}|${current.publicKeyB64}|${nativePubB64}|${current.nonceB64}|${current.expiresAtSeconds}`;
  const salt = new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(transcript)));
  const hkdfKey = await crypto.subtle.importKey('raw', sharedBits, 'HKDF', false, ['deriveBits']);

  const confirmKey = new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('pact-web-confirm-v1') },
      hkdfKey,
      256,
    ),
  );
  const trafficRaw = new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('pact-web-n2b-traffic-v1') },
      hkdfKey,
      256,
    ),
  );
  const resumeTrafficKeyB64 = base64url(trafficRaw);
  const trafficKey = await crypto.subtle.importKey(
    'raw',
    trafficRaw,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  );

  const proofInput = new Uint8Array(14 + confirmKey.length);
  proofInput.set(enc.encode('confirm-proof|'), 0);
  proofInput.set(confirmKey, 14);
  const confirmDigest = await sha256B64(proofInput);
  const safetyCode = formatSafetyCode(confirmKey);

  sharedBits.fill(0);
  trafficRaw.fill(0);
  confirmKey.fill(0);
  return { trafficKey, resumeTrafficKeyB64, confirmDigest, safetyCode };
}

async function encryptJsonEnvelope(trafficKey, payloadObj, aadText) {
  const nonce = crypto.getRandomValues(new Uint8Array(12));
  const plain = enc.encode(JSON.stringify(payloadObj));
  const sealed = new Uint8Array(
    await crypto.subtle.encrypt(
      { name: 'AES-GCM', iv: nonce, additionalData: enc.encode(aadText), tagLength: 128 },
      trafficKey,
      plain,
    ),
  );
  return { nonceB64: base64url(nonce), cipherB64: base64url(sealed) };
}

async function decryptJsonEnvelope(trafficKey, nonceB64, cipherB64, aadText) {
  const nonce = unbase64url(nonceB64);
  const ciphertext = unbase64url(cipherB64);
  if (nonce.length !== 12 || ciphertext.length < 16) {
    throw new Error('Invalid encrypted envelope.');
  }
  const plain = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: nonce, additionalData: enc.encode(aadText), tagLength: 128 },
    trafficKey,
    ciphertext,
  );
  return JSON.parse(dec.decode(new Uint8Array(plain)));
}

async function sendBrowserCommand(frameKind, payloadObj) {
  const current = session;
  if (!current || current.stage !== 'approved' || !current.browserToken || !current.trafficKey) {
    throw new Error('Session is not ready.');
  }
  const msgBytes = crypto.getRandomValues(new Uint8Array(12));
  const messageId = base64url(msgBytes);
  const aad = `PACT-WEB-BFRAME-V1|${current.sid}|epoch=${current.scopeEpoch}|kind=${frameKind}|msg=${messageId}`;
  const { nonceB64, cipherB64 } = await encryptJsonEnvelope(current.trafficKey, payloadObj, aad);
  const res = await fetch(`/api/v1/sessions/${current.sid}/browser-frames`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${current.browserToken}`,
    },
    body: JSON.stringify({
      frame: {
        frameKind,
        messageId,
        scopeEpoch: current.scopeEpoch,
        nonce: nonceB64,
        ciphertext: cipherB64,
      },
    }),
    cache: 'no-store',
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(body.error || 'Could not send request to device.');
  return body;
}

async function computeNotesDigest(notesMap) {
  const sorted = [...notesMap.values()].sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  let canonical = `${sorted.length}\n`;
  for (const n of sorted) {
    const topics = Array.isArray(n.topicNames) ? n.topicNames.join(',') : '';
    canonical += `${n.id}|${n.isPinned ? 1 : 0}|${n.hasPhoto ? 1 : 0}|${n.folderName || ''}|${topics}|${n.body || ''}\n`;
  }
  return sha256B64(enc.encode(canonical));
}

function formatTime(ms) {
  if (!ms) return '';
  try {
    return new Date(ms).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  } catch {
    return '';
  }
}

function currentAccessMode() {
  return session?.grant?.accessMode || 'view_only';
}

function currentAllowsClipboard() {
  const grant = session?.grant;
  if (!grant) return false;
  return grant.accessMode === 'admin' || Boolean(grant.allowClipboard) || grant.scopeKind === 'clipboard_only';
}

function canComposeInBrowser() {
  const grant = session?.grant;
  if (!grant) return false;
  if (grant.scopeKind === 'clipboard_only') return false;
  return grant.accessMode === 'review_write' || grant.accessMode === 'admin';
}

function updateAccessChrome() {
  if (!session || session.stage !== 'approved') return;
  const grant = session.grant;
  const mode = currentAccessMode();
  const clipAllowed = currentAllowsClipboard();
  const writable = canComposeInBrowser();

  if (mode === 'admin') {
    el.accessBadge.textContent = 'Admin';
    el.accessBadge.className = 'badge admin';
    setPill('Connected · Admin', 'ok');
  } else if (mode === 'review_write') {
    el.accessBadge.textContent = 'Review & Save';
    el.accessBadge.className = 'badge write';
    setPill('Connected · Review & Save', 'ok');
  } else {
    el.accessBadge.textContent = 'Read-only';
    el.accessBadge.className = 'badge muted';
    setPill('Connected · Read-only', 'ok');
  }

  el.clipboardBox.hidden = !clipAllowed;
  el.composeBox.hidden = !writable;
  if (writable && !editingNoteId) {
    el.composeSubmit.textContent = mode === 'admin' ? 'Save on Device' : 'Send for Review & Save';
    el.composeHint.textContent = mode === 'admin'
      ? 'Notes and edits save directly onto your paired PACT device.'
      : 'Your PACT phone/PC will pop up a Review & Save prompt before saving.';
  }
  if (grant) {
    el.scopeBadge.textContent = grant.scopeLabel || 'Synced notes';
    el.copyPolicyBadge.textContent = grant.allowCopy ? 'Copy allowed' : 'Copy blocked by phone';
  }
}

function renderNotes() {
  if (!session || session.stage !== 'approved') return;
  updateAccessChrome();
  const grant = session.grant;
  const writable = canComposeInBrowser();
  const query = el.searchInput.value.trim().toLowerCase();
  const sorted = [...session.notes.values()].sort((a, b) => {
    if (Boolean(a.isPinned) !== Boolean(b.isPinned)) return a.isPinned ? -1 : 1;
    return (b.updatedAtMs || 0) - (a.updatedAtMs || 0);
  });
  const visible = query
    ? sorted.filter((n) =>
        `${n.body || ''} ${n.folderName || ''} ${(n.topicNames || []).join(' ')}`
          .toLowerCase()
          .includes(query),
      )
    : sorted;

  el.sessionCount.textContent = `${visible.length} of ${sorted.length} notes`;
  el.notesList.replaceChildren();
  el.emptyNotes.hidden = grant?.scopeKind === 'clipboard_only' || visible.length > 0;
  if (visible.length === 0 && grant?.scopeKind !== 'clipboard_only') {
    el.emptyNotes.textContent = sorted.length === 0
      ? 'No text notes were in the approved scope.'
      : 'No synced notes match your filter.';
  }

  for (const note of visible) {
    const card = document.createElement('article');
    card.className = `note-card${note.isPinned ? ' pinned' : ''}`;
    card.setAttribute('role', 'listitem');

    const top = document.createElement('div');
    const meta = document.createElement('div');
    meta.className = 'note-meta';
    if (note.isPinned) {
      const pin = document.createElement('span');
      pin.className = 'tag pin';
      pin.textContent = 'Pinned';
      meta.appendChild(pin);
    }
    if (note.folderName) {
      const folder = document.createElement('span');
      folder.className = 'tag';
      folder.textContent = note.folderName;
      meta.appendChild(folder);
    }
    if (Array.isArray(note.topicNames)) {
      for (const topic of note.topicNames.slice(0, 3)) {
        const tag = document.createElement('span');
        tag.className = 'tag';
        tag.textContent = `#${topic}`;
        meta.appendChild(tag);
      }
    }
    if (note.hasPhoto) {
      const photo = document.createElement('span');
      photo.className = 'tag photo';
      photo.textContent = 'Has attached photos';
      meta.appendChild(photo);
    }
    if (meta.childElementCount > 0) top.appendChild(meta);

    const body = document.createElement('p');
    body.className = 'note-body';
    body.textContent = note.body || '';
    top.appendChild(body);
    card.appendChild(top);

    const foot = document.createElement('div');
    foot.className = 'note-foot';
    const stamp = document.createElement('span');
    stamp.textContent = note.updatedAtMs ? `Updated ${formatTime(note.updatedAtMs)}` : 'Synced';
    foot.appendChild(stamp);

    const footActions = document.createElement('div');
    footActions.className = 'subcard-actions';
    if (writable) {
      const editBtn = document.createElement('button');
      editBtn.type = 'button';
      editBtn.className = 'secondary small';
      editBtn.textContent = 'Edit';
      editBtn.addEventListener('click', () => {
        editingNoteId = note.id;
        el.composeHeading.textContent = 'Edit note';
        el.composeFolder.value = note.folderName || '';
        el.composeBody.value = note.body || '';
        el.composeSubmit.textContent = currentAccessMode() === 'admin' ? 'Update on Device' : 'Propose Edit';
        el.composeCancel.hidden = false;
        el.composeBody.focus?.();
      });
      footActions.appendChild(editBtn);
    }
    if (grant?.allowCopy) {
      const copyBtn = document.createElement('button');
      copyBtn.type = 'button';
      copyBtn.className = 'secondary small';
      copyBtn.textContent = 'Copy text';
      copyBtn.addEventListener('click', async () => {
        try {
          await navigator.clipboard.writeText(note.body || '');
          copyBtn.textContent = 'Copied';
          setTimeout(() => { copyBtn.textContent = 'Copy text'; }, 1500);
        } catch {
          copyBtn.textContent = 'Copy failed';
        }
      });
      footActions.appendChild(copyBtn);
    }
    if (footActions.childElementCount > 0) foot.appendChild(footActions);
    card.appendChild(foot);
    el.notesList.appendChild(card);
  }
}

async function flushNotesCommit(current) {
  if (session !== current) return;
  const actualDigest = await computeNotesDigest(current.notes);
  if (session !== current) return;
  const targetDigest = current.expectedDigest || current.grant?.expectedDigest;
  const targetCount = current.expectedCount ?? current.grant?.itemCount;
  if (current.grant?.scopeKind === 'clipboard_only') {
    el.verifyBadge.textContent = 'Clipboard-only session active';
  } else if (targetDigest && actualDigest === targetDigest && (targetCount == null || current.notes.size === targetCount)) {
    el.verifyBadge.textContent = `${current.notes.size} ${current.notes.size === 1 ? 'note' : 'notes'} in ${current.grant.scopeLabel || 'the approved selection'} verified at ${formatTime(Date.now())}`;
  } else if (targetDigest) {
    el.verifyBadge.textContent = `Receiving ${current.notes.size}${targetCount != null ? ` of ${targetCount}` : ''} encrypted notes…`;
  } else {
    el.verifyBadge.textContent = `${current.notes.size} notes unlocked in this browser`;
  }
  renderNotes();
  // Never ACK frames that could be lost across refresh before the tab copy is saved.
  if (saveApprovedSession(current) && current.lastSequence > lastAckedSeq) {
    lastAckedSeq = current.lastSequence;
    fetch(`/api/v1/sessions/${current.sid}/ack`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${current.browserToken}`,
      },
      body: JSON.stringify({ sequence: lastAckedSeq }),
      cache: 'no-store',
    }).catch(() => {});
  }
}

function scheduleNotesCommit(current, immediate = false) {
  if (commitTimer) { clearTimeout(commitTimer); commitTimer = null; }
  if (immediate) return flushNotesCommit(current);
  commitTimer = setTimeout(() => {
    commitTimer = null;
    flushNotesCommit(current).catch(() => {});
  }, 60);
}

function enqueueFrames(grantCiphertext, frames) {
  const current = session;
  frameQueue = frameQueue
    .then(() => applyGrantAndFrames(current, grantCiphertext, frames))
    .catch((err) => {
      if (session === current && current?.stage === 'approved') {
        el.notesStatus.hidden = false;
        el.notesStatus.textContent = err.message || 'Ignored a malformed update.';
      }
    });
  return frameQueue;
}

async function applyGrantAndFrames(current, grantCiphertext, frames) {
  if (!current || session !== current || !current.trafficKey) return;
  let dirty = false;
  let sawComplete = false;

  if (grantCiphertext && !current.grantRaw) {
    const parts = grantCiphertext.split('.');
    if (parts.length !== 2) throw new Error('Malformed grant envelope.');
    const grant = await decryptJsonEnvelope(
      current.trafficKey,
      parts[0],
      parts[1],
      `PACT-WEB-GRANT-V1|${current.sid}|epoch=${current.scopeEpoch}`,
    );
    current.grant = grant;
    current.grantRaw = grantCiphertext;
    dirty = true;
  }

  for (const frame of frames) {
    if (!frame || frame.sequence <= current.lastSequence) continue;
    const payload = await decryptJsonEnvelope(
      current.trafficKey,
      frame.nonce,
      frame.ciphertext,
      `PACT-WEB-FRAME-V1|${current.sid}|epoch=${frame.scopeEpoch}|seq=${frame.sequence}|msg=${frame.messageId}`,
    );
    current.lastSequence = frame.sequence;
    if (payload.kind === 'note' && typeof payload.id === 'string') {
      current.notes.set(payload.id, payload);
      dirty = true;
    } else if (
      payload.kind === 'note_chunk' &&
      typeof payload.id === 'string' &&
      Number.isInteger(payload.chunkIndex) &&
      Number.isInteger(payload.chunkCount) &&
      payload.chunkCount > 0 &&
      payload.chunkCount <= 64
    ) {
      let entry = current.chunks.get(payload.id);
      if (!entry || entry.chunkCount !== payload.chunkCount) {
        entry = { chunkCount: payload.chunkCount, parts: new Map(), meta: payload };
        current.chunks.set(payload.id, entry);
      }
      if (payload.chunkIndex === 0) entry.meta = payload;
      entry.parts.set(payload.chunkIndex, String(payload.bodyChunk || ''));
      if (entry.parts.size === entry.chunkCount) {
        let fullBody = '';
        for (let i = 0; i < entry.chunkCount; i++) {
          fullBody += entry.parts.get(i) ?? '';
        }
        current.notes.set(payload.id, {
          ...entry.meta,
          kind: 'note',
          body: fullBody,
        });
        current.chunks.delete(payload.id);
        dirty = true;
      }
    } else if (payload.kind === 'note_remove' && typeof payload.id === 'string') {
      current.chunks.delete(payload.id);
      current.notes.delete(payload.id);
      dirty = true;
    } else if (payload.kind === 'sync_complete') {
      current.expectedDigest = payload.expectedDigest || current.expectedDigest;
      current.expectedCount = payload.itemCount;
      dirty = true;
      sawComplete = true;
    } else if (payload.kind === 'clipboard_sync') {
      const nextText = typeof payload.text === 'string' ? payload.text : '';
      lastSentClipboard = nextText;
      el.clipboardInput.value = nextText;
      el.clipboardStatus.textContent = nextText
        ? `Received from device at ${formatTime(payload.updatedAtMs || Date.now())}`
        : 'Device clipboard is currently empty.';
      if (el.clipboardAuto?.checked && nextText && document.hasFocus?.()) {
        navigator.clipboard?.writeText(nextText).catch(() => {});
      }
      dirty = true;
    } else if (payload.kind === 'proposal_notice') {
      el.composeStatus.hidden = false;
      el.composeStatus.textContent = payload.message || 'Device reviewed your proposal.';
      dirty = true;
    }
  }

  if (dirty) {
    await scheduleNotesCommit(current, sawComplete || frames.length > 1);
  }
}

function enterApprovedView() {
  el.pairingPanel.hidden = true;
  el.notesPanel.hidden = false;
  el.headerDisconnect.hidden = false;
  renderNotes();
  saveApprovedSession(session);
}

function scheduleWsReconnect() {
  if (wsReconnectTimer || !session || session.stage !== 'approved') return;
  const delay = wsBackoffMs;
  wsBackoffMs = Math.min(15_000, wsBackoffMs * 2);
  wsReconnectTimer = setTimeout(() => {
    wsReconnectTimer = null;
    connectWebSocket();
  }, delay);
}

function connectWebSocket() {
  if (!session || session.stage !== 'approved' || !session.browserToken) return;
  if (streamSocket) return;
  const wsProto = location.protocol === 'https:' ? 'wss:' : 'ws:';
  const wsUrl = `${wsProto}//${location.host}/api/v1/sessions/${session.sid}/stream?role=browser`;
  try {
    const ws = new WebSocket(wsUrl, ['pact.v1', `bearer.${session.browserToken}`]);
    streamSocket = ws;
    ws.addEventListener('open', () => {
      if (streamSocket !== ws) return;
      wsBackoffMs = 2000;
      el.transportBadge.textContent = 'Live private link';
      if (wsPingTimer) clearInterval(wsPingTimer);
      wsPingTimer = setInterval(() => {
        if (streamSocket === ws && ws.readyState === WebSocket.OPEN) {
          try { ws.send(JSON.stringify({ type: 'ping' })); } catch {}
        }
      }, 90_000);
    });
    ws.addEventListener('message', async (event) => {
      try {
        const msg = JSON.parse(String(event.data));
        if (msg.type === 'approved') {
          await enqueueFrames(msg.grantCiphertext, []);
        } else if (msg.type === 'frame' && msg.frame) {
          await enqueueFrames(null, [msg.frame]);
        } else if (msg.type === 'revoked') {
          handleSessionEnded('Disconnected by PACT device', 'Your device ended this web session and wiped keys.');
        }
      } catch (err) {
        el.notesStatus.hidden = false;
        el.notesStatus.textContent = err.message || 'Ignored a malformed update.';
      }
    });
    ws.addEventListener('close', () => {
      if (streamSocket === ws) {
        streamSocket = null;
        if (wsPingTimer) { clearInterval(wsPingTimer); wsPingTimer = null; }
        if (session?.stage === 'approved') {
          el.transportBadge.textContent = 'Connected (auto-refresh)';
          pollFrames();
          scheduleWsReconnect();
        }
      }
    });
    ws.addEventListener('error', () => {
      if (streamSocket === ws) el.transportBadge.textContent = 'Connected (auto-refresh)';
    });
  } catch {
    el.transportBadge.textContent = 'Connected (auto-refresh)';
    scheduleWsReconnect();
  }
}

function handleSessionEnded(title, detail) {
  clearSessionMemory();
  resetNotesUi();
  showPlaceholderState(title, detail, 'err');
}

async function revokeOrCancel() {
  const previous = session;
  clearSessionMemory();
  resetNotesUi();
  if (!previous) return;
  try {
    if (previous.browserToken) {
      await fetch(`/api/v1/sessions/${previous.sid}/revoke`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${previous.browserToken}` },
        cache: 'no-store',
      });
    } else if (previous.viewerToken) {
      await fetch(`/api/pending/${previous.sid}`, {
        method: 'DELETE',
        headers: { Authorization: `Bearer ${previous.viewerToken}` },
        cache: 'no-store',
      });
    }
  } catch {}
}

async function createRequest() {
  const mine = ++sequence;
  el.newCode.disabled = true;
  await revokeOrCancel();
  showPlaceholderState('Creating secure request…');

  if (!isSecureContext || !crypto?.subtle) {
    showPlaceholderState(
      'Secure HTTPS context required',
      'Open PACT Web over HTTPS to enable browser encryption.',
      'err',
    );
    el.newCode.disabled = false;
    return;
  }

  try {
    const keys = await crypto.subtle.generateKey(
      { name: 'ECDH', namedCurve: 'P-256' },
      false,
      ['deriveBits'],
    );
    const pubBytes = new Uint8Array(await crypto.subtle.exportKey('raw', keys.publicKey));
    const nonce = crypto.getRandomValues(new Uint8Array(16));
    const publicKeyB64 = base64url(pubBytes);
    const nonceB64 = base64url(nonce);

    const response = await fetch('/api/pending', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ publicKey: publicKeyB64, nonce: nonceB64 }),
      cache: 'no-store',
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error || 'Could not create request.');

    const digest = await sha256B64(pubBytes);
    const expected = `${location.origin}/connect/v1?sid=${result.sid}&bk=${digest}&n=${nonceB64}&exp=${result.expiresAtSeconds}`;
    if (
      result.browserKeyDigest !== digest ||
      result.challenge !== expected ||
      !/^data:image\/svg\+xml;base64,/.test(result.qr || '')
    ) {
      throw new Error('Server challenge verification failed.');
    }
    if (mine !== sequence) return;

    session = {
      sid: result.sid,
      shortCode: result.shortCode,
      viewerToken: result.viewerToken,
      browserToken: null,
      expiresAtSeconds: result.expiresAtSeconds,
      privateKey: keys.privateKey,
      publicKeyB64,
      nonceB64,
      stage: 'pending',
      nativePublicKey: null,
      trafficKey: null,
      resumeTrafficKeyB64: null,
      scopeEpoch: 1,
      grant: null,
      grantRaw: null,
      lastSequence: 0,
      notes: new Map(),
      chunks: new Map(),
      expectedDigest: null,
      expectedCount: null,
    };

    clockOffsetSeconds = result.serverNowSeconds - Math.floor(Date.now() / 1000);
    el.qr.src = result.qr;
    el.qr.hidden = false;
    el.qrPlaceholder.hidden = true;
    el.shortCode.textContent = result.shortCode || '------';
    el.shortCodeBox.hidden = !result.shortCode;
    el.origin.textContent = `Site: ${location.origin}`;
    el.cancel.disabled = false;
    setStatus('Waiting for PACT device', 'Scan the QR or enter the 6-character code in PACT.');
    setPill('Waiting for scan', 'warn');
    tick();
  } catch (err) {
    if (mine === sequence) showPlaceholderState('Request failed', err.message, 'err');
  } finally {
    if (mine === sequence) el.newCode.disabled = false;
  }
}

function tick() {
  if (!session || session.stage !== 'pending') return;
  const seconds = Math.max(0, session.expiresAtSeconds - Math.floor(Date.now() / 1000) - clockOffsetSeconds);
  el.timer.textContent = `Code expires in ${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
  if (seconds === 0) {
    clearSessionMemory();
    showPlaceholderState('Code expired', 'Generate a new QR / code to connect.', 'err');
  }
}

async function pollPending() {
  if (!session || (session.stage !== 'pending' && session.stage !== 'awaiting_approval') || polling) {
    return;
  }
  polling = true;
  const current = session;
  try {
    const response = await fetch(`/api/pending/${current.sid}`, {
      headers: { Authorization: `Bearer ${current.viewerToken}` },
      cache: 'no-store',
    });
    if (session !== current) return;
    if (response.status === 410) {
      if (current.browserToken) {
        await pollFrames();
        return;
      }
      handleSessionEnded('Session closed or denied', 'Get a new code if you want to connect again.');
      return;
    }
    if (!response.ok) return;
    const result = await response.json();
    clockOffsetSeconds = result.serverNowSeconds - Math.floor(Date.now() / 1000);

    if (result.status === 'awaiting_approval' && result.nativePublicKey && !current.browserToken) {
      current.stage = 'awaiting_approval';
      current.nativePublicKey = result.nativePublicKey;
      const derived = await deriveSessionKeys(current, result.nativePublicKey);
      current.trafficKey = derived.trafficKey;
      current.resumeTrafficKeyB64 = derived.resumeTrafficKeyB64;

      const proveRes = await fetch(`/api/v1/sessions/${current.sid}/prove`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${current.viewerToken}`,
        },
        body: JSON.stringify({ confirmDigest: derived.confirmDigest }),
        cache: 'no-store',
      });
      const proved = await proveRes.json();
      if (!proveRes.ok || !proved.browserToken) {
        throw new Error(proved.error || 'Safety code check failed.');
      }
      if (session !== current) return;
      current.browserToken = proved.browserToken;
      current.scopeEpoch = proved.scopeEpoch || 1;

      el.qrSection.hidden = true;
      el.safetyCode.textContent = derived.safetyCode;
      el.safetyBox.hidden = false;
      el.timer.textContent = 'Waiting for approval on your device…';
      setStatus('Match this Safety Code', 'Confirm all 12 digits match your phone before approving.', 'ok');
      setPill('Match Safety Code', 'warn');

      if (proved.state === 'approved') {
        current.stage = 'approved';
        enterApprovedView();
        connectWebSocket();
        await pollFrames();
      }
    } else if (current.browserToken) {
      await pollFrames();
    }
  } catch (err) {
    if (session === current) setStatus('Connection error', err.message, 'err');
  } finally {
    polling = false;
  }
}

async function pollFrames() {
  if (!session || !session.browserToken || framesPolling) return;
  framesPolling = true;
  const current = session;
  try {
    const res = await fetch(`/api/v1/sessions/${current.sid}/frames?after=${current.lastSequence}`, {
      headers: { Authorization: `Bearer ${current.browserToken}` },
      cache: 'no-store',
    });
    if (session !== current) return;
    if (res.status === 410) {
      handleSessionEnded('Session ended', 'Disconnected or expired on relay. All notes wiped.');
      return;
    }
    if (res.status === 401 || res.status === 403) {
      handleSessionEnded('Session no longer authorized', 'Connect again with a new code.');
      return;
    }
    if (!res.ok) return;
    const data = await res.json();
    if (data.state === 'approved') {
      const wasResuming = current.stage !== 'approved';
      current.stage = 'approved';
      await enqueueFrames(data.grantCiphertext, data.frames || []);
      if (wasResuming && session === current) {
        enterApprovedView();
        connectWebSocket();
      }
    } else if (data.state === 'denied') {
      handleSessionEnded('Request denied', 'The approval was declined on your PACT device.');
    } else if (current.stage === 'resuming') {
      handleSessionEnded('Session no longer approved', 'Connect again with a new code.');
    }
  } catch (err) {
    if (session === current && current.stage === 'approved') {
      el.notesStatus.hidden = false;
      el.notesStatus.textContent = `Note verification notice: ${err.message}`;
    }
  } finally {
    framesPolling = false;
  }
}

el.copyCode.addEventListener('click', async () => {
  if (!session?.shortCode) return;
  try {
    await navigator.clipboard.writeText(session.shortCode);
    el.copyCode.textContent = 'Copied';
    setTimeout(() => { el.copyCode.textContent = 'Copy code'; }, 1400);
  } catch {}
});

el.newCode.addEventListener('click', createRequest);
el.cancel.addEventListener('click', async () => {
  ++sequence;
  await revokeOrCancel();
  showPlaceholderState('Request cancelled', 'No notes were shared.');
});

for (const btn of [el.disconnectBtn, el.headerDisconnect]) {
  btn.addEventListener('click', async () => {
    ++sequence;
    await revokeOrCancel();
    showPlaceholderState('Disconnected', 'Keys and synced notes were wiped from this tab.');
  });
}

el.searchInput.addEventListener('input', renderNotes);

el.refreshBtn?.addEventListener('click', async () => {
  if (!session || session.stage !== 'approved') return;
  el.refreshBtn.disabled = true;
  el.refreshBtn.textContent = 'Refreshing…';
  try {
    await sendBrowserCommand('refresh_request', {
      kind: 'refresh_request',
      requestedAtMs: Date.now(),
    });
    el.notesStatus.hidden = false;
    el.notesStatus.textContent = 'Refresh requested from your PACT device.';
    await pollFrames();
  } catch (err) {
    el.notesStatus.hidden = false;
    el.notesStatus.textContent = err.message || 'Could not request refresh.';
  } finally {
    el.refreshBtn.disabled = false;
    el.refreshBtn.textContent = 'Refresh';
  }
});

el.composeCancel?.addEventListener('click', () => {
  resetComposeForm();
});

el.composeSubmit?.addEventListener('click', async () => {
  if (!canComposeInBrowser()) return;
  const bodyText = (el.composeBody.value || '').trim();
  const folderName = (el.composeFolder.value || '').trim();
  if (!bodyText && !folderName) return;
  el.composeSubmit.disabled = true;
  try {
    const isEdit = Boolean(editingNoteId);
    await sendBrowserCommand('write', {
      kind: isEdit ? 'note_edit' : (bodyText ? 'note_create' : 'folder_create'),
      id: editingNoteId || undefined,
      folderName: folderName || undefined,
      body: bodyText,
      createdAtMs: Date.now(),
    });
    el.composeStatus.hidden = false;
    el.composeStatus.textContent = currentAccessMode() === 'admin'
      ? 'Sent to device.'
      : 'Sent to phone for Review & Save.';
    resetComposeForm();
  } catch (err) {
    el.composeStatus.hidden = false;
    el.composeStatus.textContent = err.message || 'Could not send note.';
  } finally {
    el.composeSubmit.disabled = false;
  }
});

el.clipboardPull?.addEventListener('click', async () => {
  if (!currentAllowsClipboard()) return;
  el.clipboardPull.disabled = true;
  el.clipboardStatus.textContent = 'Asking device for latest clipboard…';
  try {
    await sendBrowserCommand('clipboard', {
      kind: 'clipboard_get',
      requestedAtMs: Date.now(),
    });
  } catch (err) {
    el.clipboardStatus.textContent = err.message || 'Could not request device clipboard.';
  } finally {
    el.clipboardPull.disabled = false;
  }
});

el.clipboardPush?.addEventListener('click', async () => {
  if (!currentAllowsClipboard()) return;
  const text = el.clipboardInput.value || '';
  el.clipboardPush.disabled = true;
  try {
    await sendBrowserCommand('clipboard', {
      kind: 'clipboard_push',
      text,
      updatedAtMs: Date.now(),
    });
    lastSentClipboard = text;
    el.clipboardStatus.textContent = 'Sent clipboard text to your PACT device.';
  } catch (err) {
    el.clipboardStatus.textContent = err.message || 'Could not push clipboard text.';
  } finally {
    el.clipboardPush.disabled = false;
  }
});

el.clipboardCopy?.addEventListener('click', async () => {
  const text = el.clipboardInput.value || '';
  if (!text) return;
  try {
    await navigator.clipboard.writeText(text);
    el.clipboardStatus.textContent = 'Copied to this browser clipboard.';
  } catch {
    el.clipboardStatus.textContent = 'Browser blocked clipboard copy.';
  }
});

async function tryFocusClipboardSync() {
  if (!el.clipboardAuto?.checked || !currentAllowsClipboard() || document.hidden) return;
  try {
    const clipText = await navigator.clipboard?.readText?.();
    if (typeof clipText === 'string' && clipText && clipText !== lastSentClipboard) {
      lastSentClipboard = clipText;
      el.clipboardInput.value = clipText;
      await sendBrowserCommand('clipboard', {
        kind: 'clipboard_push',
        text: clipText,
        updatedAtMs: Date.now(),
      });
      el.clipboardStatus.textContent = 'Synced browser clipboard on focus.';
    }
  } catch {
    // Browsers may require explicit permission for clipboard.readText().
  }
}

window.addEventListener('focus', () => {
  tryFocusClipboardSync().catch(() => {});
});
// pagehide also fires during refresh. Explicit Disconnect revokes immediately;
// otherwise the relay expiry bounds sessions after the tab/browser closes.

document.addEventListener('visibilitychange', () => {
  if (!document.hidden && session) {
    if (session.stage === 'resuming') {
      pollFrames();
    } else if (session.stage === 'approved') {
      pollFrames();
      connectWebSocket();
      tryFocusClipboardSync().catch(() => {});
    } else pollPending();
  }
});

setInterval(tick, 1000);
setInterval(() => {
  if (!session || document.hidden) return;
  if (session.stage === 'resuming') {
    pollFrames();
  } else if (session.stage === 'approved') {
    if (streamSocket?.readyState === WebSocket.OPEN) return;
    pollFrames();
  } else {
    pollPending();
  }
}, 1500);

resumeApprovedSession().then((resumed) => {
  if (!resumed) createRequest();
});
