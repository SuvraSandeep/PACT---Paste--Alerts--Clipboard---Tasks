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
  composeTitle: document.getElementById('compose-title'),
  composeBody: document.getElementById('compose-body'),
  composeSubmit: document.getElementById('compose-submit'),
  composeSubmitLabel: document.getElementById('compose-submit-label'),
  composeCancel: document.getElementById('compose-cancel'),
  composeError: document.getElementById('compose-error'),
  composeMeta: document.getElementById('compose-meta'),
  composeMode: document.getElementById('compose-mode'),
  folderOptions: document.getElementById('folder-options'),
  editor: document.getElementById('editor'),
  editorCopy: document.getElementById('editor-copy'),
  notesStatus: document.getElementById('notes-status'),
  emptyNotes: document.getElementById('empty-notes'),
  notesList: document.getElementById('notes-list'),
  notesView: document.getElementById('notes-view'),
  sectionLabel: document.getElementById('section-label'),
  sectionLabelText: document.getElementById('section-label-text'),
  accessBanner: document.getElementById('access-banner'),
  viewTitle: document.getElementById('view-title'),
  viewCount: document.getElementById('view-count'),
  viewToggle: document.getElementById('view-toggle'),
  viewToggleIco: document.getElementById('view-toggle-ico'),
  liveChip: document.getElementById('live-chip'),
  liveChipText: document.getElementById('live-chip-text'),
  searchMobile: document.getElementById('search-input-mobile'),
  menuBtn: document.getElementById('menu-btn'),
  sidebarClose: document.getElementById('sidebar-close'),
  scrim: document.getElementById('scrim'),
  newNoteBtn: document.getElementById('new-note-btn'),
  pasteNoteBtn: document.getElementById('paste-note-btn'),
  fabNew: document.getElementById('fab-new'),
  notesGroup: document.getElementById('notes-group'),
  folderList: document.getElementById('folder-list'),
  navAll: document.getElementById('nav-all'),
  navPinned: document.getElementById('nav-pinned'),
  navCode: document.getElementById('nav-code'),
  navTodo: document.getElementById('nav-todo'),
  navClipboard: document.getElementById('nav-clipboard'),
  countAll: document.getElementById('count-all'),
  countPinned: document.getElementById('count-pinned'),
  countCode: document.getElementById('count-code'),
  countTodo: document.getElementById('count-todo'),
  clipboardPaste: document.getElementById('clipboard-paste'),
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
// What the workspace shows, like the app's sidebar selection.
let view = { kind: 'all', folder: null, topic: null };
let gridMode = false;
let searchQuery = '';
let editorMode = null; // 'new' | 'edit' | 'view' while the editor is open
let editorStart = { title: '', body: '', folder: '' };
let clipboardAckTimer = null;
let toastTimer = null;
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
  el.liveChipText.textContent = label;
  el.liveChip.className = `live-chip ${tone === 'ok' ? '' : 'warn'}`.trim();
}

function setStatus(label, detail = '', tone = '') {
  el.status.textContent = label;
  el.statusDot.className = `status-dot ${tone}`.trim();
  el.message.textContent = detail;
}

function showToast(text) {
  el.composeStatus.textContent = text;
  el.composeStatus.hidden = !text;
  if (toastTimer) clearTimeout(toastTimer);
  toastTimer = text ? setTimeout(() => { el.composeStatus.hidden = true; }, 6000) : null;
}

function resetComposeForm() {
  editingNoteId = null;
  editorMode = null;
  el.editor.hidden = true;
  el.composeTitle.value = '';
  el.composeBody.value = '';
  el.composeFolder.value = '';
  el.composeError.hidden = true;
}

function resetNotesUi() {
  el.notesPanel.hidden = true;
  el.pairingPanel.hidden = false;
  el.headerDisconnect.hidden = true;
  el.clipboardBox.hidden = true;
  el.composeBox.hidden = true;
  el.fabNew.hidden = true;
  showToast('');
  el.clipboardInput.value = '';
  el.notesList.replaceChildren();
  el.folderList.replaceChildren();
  el.emptyNotes.hidden = true;
  el.notesStatus.hidden = true;
  el.notesStatus.textContent = '';
  el.searchInput.value = '';
  el.searchMobile.value = '';
  searchQuery = '';
  view = { kind: 'all', folder: null, topic: null };
  lastSentClipboard = '';
  if (clipboardAckTimer) { clearTimeout(clipboardAckTimer); clipboardAckTimer = null; }
  setDrawer(false);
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

function isClipboardOnly() {
  return session?.grant?.scopeKind === 'clipboard_only';
}

// ---------- Note helpers, matching the app (note_title.dart, inbox_panel.dart) ----------

const autoTitleMaxLength = 40;
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const listPrefix = /^\s*(?:#{1,6}\s+|>\s*|[-*+•]\s+|\d+[.)]\s+|\[[ xX]?\]\s*)+/;
const edgePunctuation = /^[\s:;,.\-–—]+|[\s:;,\-–—]+$/g;
const todoLine = /^(\s*(?:[-*]\s+)?)\[([ xX])\](?:\s+(.*))?$/;
const maxNoteChars = 60000;

/** The first written line of a note, cleaned up to read as a name. */
function titleFromText(body) {
  for (const raw of String(body || '').split('\n')) {
    const line = raw.trim();
    if (!line || line.startsWith('```')) continue;
    const text = line
      .replace(listPrefix, '')
      .replace(/[*_`]/g, '')
      .replace(/\s+/g, ' ')
      .replace(edgePunctuation, '');
    if (!/[\p{L}\p{N}]/u.test(text)) continue;
    if (text.length <= autoTitleMaxLength) return text;
    const cut = text.slice(0, autoTitleMaxLength);
    const space = cut.lastIndexOf(' ');
    return (space >= 12 ? cut.slice(0, space) : cut).replace(edgePunctuation, '');
  }
  return '';
}

/** The name PACT gives a note saved without one. */
function defaultNoteTitle(body, now = new Date()) {
  const fromText = titleFromText(body);
  return fromText || `Note ${now.getDate()} ${months[now.getMonth()]} ${now.getFullYear()}`;
}

function isTodoBody(body) {
  return String(body || '').split('\n').some((line) => todoLine.test(line.trimStart()));
}

function parseTodoLines(body) {
  return String(body || '').split('\n').map((raw) => {
    const match = todoLine.exec(raw.trimStart());
    return match
      ? { done: match[2].toLowerCase() === 'x', text: (match[3] || '').trimEnd() }
      : { done: false, text: raw.trimEnd() };
  });
}

function serializeTodoLines(entries) {
  return entries
    .filter((entry) => entry.text.trim())
    .map((entry) => `${entry.done ? '[x]' : '[ ]'} ${entry.text.trim()}`)
    .join('\n');
}

function noteType(note) {
  const body = String(note.body || '');
  if (isTodoBody(body)) return 'todo';
  if (body.includes('```') || body.includes('=>') || body.includes('final ') ||
      body.includes('class ') || body.includes('function ') || body.includes('import ') ||
      (body.includes('{') && body.includes('}'))) {
    return 'code';
  }
  return 'note';
}

function noteTitle(note) {
  const names = Array.isArray(note.topicNames)
    ? note.topicNames.map((name) => String(name).trim()).filter(Boolean)
    : [];
  return names.join(' · ');
}

/** The body without the name line, so the name shows once. */
function noteRest(note, title) {
  const body = String(note.body || '');
  if (!title) return body;
  if (body.trim() === title.trim()) return '';
  const lines = body.split('\n');
  return lines[0].trim() === title || titleFromText(lines[0]) === title
    ? lines.slice(1).join('\n').trim()
    : body;
}

function folderOf(note) {
  return String(note.folderName || '').trim() || 'Inbox';
}

function plural(count, word) {
  return `${count} ${word}${count === 1 ? '' : 's'}`;
}

function lineCount(text) {
  return String(text || '').split('\n').length;
}

function icon(name, extra = '') {
  const span = document.createElement('span');
  span.className = `ico i-${name}${extra ? ` ${extra}` : ''}`;
  span.setAttribute('aria-hidden', 'true');
  return span;
}

function textNode(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  node.textContent = text;
  return node;
}

function sortedNotes() {
  return [...(session?.notes?.values() || [])].sort((a, b) => {
    if (Boolean(a.isPinned) !== Boolean(b.isPinned)) return a.isPinned ? -1 : 1;
    return (b.updatedAtMs || 0) - (a.updatedAtMs || 0);
  });
}

function viewTitleText() {
  switch (view.kind) {
    case 'pinned': return 'Pinned notes';
    case 'code': return '#code notes';
    case 'todo': return 'To-Do';
    case 'clipboard': return 'Clipboard';
    case 'folder': return view.topic ? `#${view.topic}` : view.folder;
    default: return 'All notes';
  }
}

function notesInView(all) {
  let list;
  switch (view.kind) {
    case 'pinned': list = all.filter((n) => n.isPinned); break;
    case 'code': list = all.filter((n) => noteType(n) === 'code'); break;
    case 'todo': list = all.filter((n) => noteType(n) === 'todo'); break;
    case 'folder':
      list = all.filter((n) => folderOf(n) === view.folder &&
        (!view.topic || (n.topicNames || []).includes(view.topic)));
      break;
    default: list = all.filter((n) => noteType(n) !== 'todo');
  }
  const query = searchQuery.trim().toLowerCase();
  if (!query) return list;
  return list.filter((n) =>
    `${noteTitle(n)} ${n.body || ''} ${folderOf(n)}`.toLowerCase().includes(query));
}

function setView(next) {
  view = { kind: next.kind, folder: next.folder || null, topic: next.topic || null };
  setDrawer(false);
  renderNotes();
  el.notesList.scrollIntoView?.({ block: 'nearest' });
}

function setDrawer(open) {
  el.notesPanel.className = open ? 'shell drawer-open' : 'shell';
  el.scrim.hidden = !open;
  if (open) el.sidebarClose.focus?.();
}

// ---------- Access level: what this browser may do ----------

function updateAccessChrome() {
  if (!session || session.stage !== 'approved') return;
  const grant = session.grant;
  const mode = currentAccessMode();
  const clipAllowed = currentAllowsClipboard();
  const writable = canComposeInBrowser();
  const clipOnly = isClipboardOnly();

  if (mode === 'admin') {
    el.accessBadge.textContent = 'Admin';
    el.accessBadge.className = 'badge admin';
    setPill('Connected · Admin', 'ok');
    el.accessBanner.className = 'access-banner admin';
    el.accessBanner.textContent = 'Admin access: new notes and edits save straight to your device.';
  } else if (mode === 'review_write') {
    el.accessBadge.textContent = 'Review & Save';
    el.accessBadge.className = 'badge write';
    setPill('Connected · Review & Save', 'ok');
    el.accessBanner.className = 'access-banner review';
    el.accessBanner.textContent = 'Review & Save access: you can write and edit notes here. Your device asks you to approve each change before it is saved.';
  } else {
    el.accessBadge.textContent = 'Read-only';
    el.accessBadge.className = 'badge muted';
    setPill('Connected · Read-only', 'ok');
    el.accessBanner.className = 'access-banner';
    el.accessBanner.textContent = clipOnly
      ? 'Clipboard-only access: no notes are shared with this browser.'
      : `Read-only access: you can read${grant?.allowCopy ? ' and copy' : ''} these notes. To write or edit, connect again and choose Review & Save or Admin on your device.`;
  }
  if (clipOnly && view.kind !== 'clipboard') view = { kind: 'clipboard', folder: null, topic: null };
  if (!clipAllowed && view.kind === 'clipboard') view = { kind: 'all', folder: null, topic: null };

  el.composeBox.hidden = !writable;
  el.notesGroup.hidden = clipOnly;
  el.navClipboard.hidden = !clipAllowed;
  if (grant) {
    el.scopeBadge.textContent = grant.scopeLabel || 'Synced notes';
    el.copyPolicyBadge.textContent = grant.allowCopy ? 'Copy allowed' : 'Copy blocked';
  }
}

function renderSidebar(all) {
  const nonTodo = all.filter((n) => noteType(n) !== 'todo');
  el.countAll.textContent = String(nonTodo.length);
  el.countPinned.textContent = String(all.filter((n) => n.isPinned).length);
  el.countCode.textContent = String(all.filter((n) => noteType(n) === 'code').length);
  el.countTodo.textContent = String(all.filter((n) => noteType(n) === 'todo').length);
  const rows = [
    [el.navAll, 'all'], [el.navPinned, 'pinned'], [el.navCode, 'code'],
    [el.navTodo, 'todo'], [el.navClipboard, 'clipboard'],
  ];
  for (const [row, kind] of rows) {
    const selected = view.kind === kind;
    row.className = `nav-row${selected ? ' selected' : ''}`;
    row.setAttribute('aria-current', selected ? 'page' : 'false');
  }

  const folders = new Map();
  for (const note of all) {
    const name = folderOf(note);
    const entry = folders.get(name) || { count: 0, topics: new Map() };
    entry.count += 1;
    for (const topic of note.topicNames || []) {
      entry.topics.set(topic, (entry.topics.get(topic) || 0) + 1);
    }
    folders.set(name, entry);
  }
  const names = [...folders.keys()].sort((a, b) =>
    a === 'Inbox' ? -1 : b === 'Inbox' ? 1 : a.localeCompare(b));
  el.folderList.replaceChildren();
  el.folderOptions.replaceChildren();
  for (const name of names) {
    const entry = folders.get(name);
    const selected = view.kind === 'folder' && view.folder === name && !view.topic;
    const row = document.createElement('button');
    row.type = 'button';
    row.className = `nav-row${selected ? ' selected' : ''}`;
    row.setAttribute('aria-current', selected ? 'page' : 'false');
    row.appendChild(icon(name === 'Inbox' ? 'folder-in' : 'folder'));
    row.appendChild(textNode('span', 'nav-label', name));
    row.appendChild(textNode('span', 'nav-count', String(entry.count)));
    row.addEventListener('click', () => setView({ kind: 'folder', folder: name }));
    el.folderList.appendChild(row);
    const option = document.createElement('option');
    option.value = name;
    el.folderOptions.appendChild(option);
    if (view.kind === 'folder' && view.folder === name) {
      for (const [topic, count] of [...entry.topics].sort((a, b) => a[0].localeCompare(b[0]))) {
        const on = view.topic === topic;
        const sub = document.createElement('button');
        sub.type = 'button';
        sub.className = `nav-row sub${on ? ' selected' : ''}`;
        sub.setAttribute('aria-current', on ? 'page' : 'false');
        sub.appendChild(icon('tag'));
        sub.appendChild(textNode('span', 'nav-label', topic));
        sub.appendChild(textNode('span', 'nav-count', String(count)));
        sub.addEventListener('click', () => setView({ kind: 'folder', folder: name, topic }));
        el.folderList.appendChild(sub);
      }
    }
  }
  if (view.kind === 'folder' && !folders.has(view.folder)) view = { kind: 'all', folder: null, topic: null };
}

function buildCardContent(note, type, title, writable) {
  const box = document.createElement('div');
  if (title) box.appendChild(textNode('h3', 'card-title', title));
  if (type === 'todo') {
    const items = parseTodoLines(note.body).filter((entry) => entry.text.trim());
    const canToggle = writable && currentAccessMode() === 'admin';
    items.slice(0, 5).forEach((entry, index) => {
      const row = document.createElement(canToggle ? 'button' : 'div');
      row.className = `todo-row${entry.done ? ' done' : ''}`;
      if (canToggle) {
        row.type = 'button';
        row.setAttribute('aria-pressed', entry.done ? 'true' : 'false');
        row.setAttribute('aria-label', `${entry.done ? 'Mark not done' : 'Mark done'}: ${entry.text}`);
        row.addEventListener('click', (event) => {
          event?.stopPropagation?.();
          toggleTodo(note, index).catch(() => {});
        });
      }
      row.appendChild(icon(entry.done ? 'boxed' : 'box'));
      row.appendChild(textNode('span', 'todo-text', entry.text || 'Untitled task'));
      box.appendChild(row);
    });
    if (items.length) {
      box.appendChild(textNode('p', 'todo-progress',
        `${items.filter((entry) => entry.done).length} of ${items.length} complete`));
    }
    return box;
  }
  const rest = noteRest(note, title);
  if (type === 'code') {
    const pre = document.createElement('div');
    pre.className = 'code-box-preview';
    rest.split('\n').slice(0, 4).forEach((line, index) => {
      const row = document.createElement('div');
      row.className = 'code-line';
      row.appendChild(textNode('span', 'ln', String(index + 1)));
      row.appendChild(textNode('span', '', line));
      pre.appendChild(row);
    });
    box.appendChild(pre);
    return box;
  }
  if (rest) box.appendChild(textNode('p', title ? 'card-text' : 'card-text big', rest));
  return box;
}

function buildNoteCard(note, writable, allowCopy) {
  const type = noteType(note);
  const title = noteTitle(note);
  const card = document.createElement('article');
  card.className = `note-card ${type}${note.isPinned ? ' pinned' : ''}`;
  card.setAttribute('role', 'listitem');
  card.setAttribute('tabindex', '0');
  card.setAttribute('aria-label', `${title || titleFromText(note.body) || 'Note'}. ${writable ? 'Open to edit' : 'Open to read'}.`);
  card.addEventListener('click', () => openEditor(note));
  card.addEventListener('keydown', (event) => {
    if (event?.key === 'Enter' || event?.key === ' ') {
      event.preventDefault?.();
      openEditor(note);
    }
  });

  card.appendChild(textNode('span', 'blade', ''));
  const main = document.createElement('div');
  main.className = 'card-main';
  const top = document.createElement('div');
  top.className = 'card-top';
  top.appendChild(textNode('span', 'type-badge', type === 'code' ? '#code' : type === 'todo' ? '#todo' : 'NOTE'));
  if (note.isPinned) {
    const pin = icon('pin', 'small card-pin');
    pin.setAttribute('aria-hidden', 'false');
    pin.setAttribute('role', 'img');
    pin.setAttribute('aria-label', 'Pinned');
    top.appendChild(pin);
  }
  main.appendChild(top);
  main.appendChild(buildCardContent(note, type, title, writable));

  const folder = document.createElement('p');
  folder.className = 'card-folder';
  folder.appendChild(icon(folderOf(note) === 'Inbox' ? 'folder-in' : 'folder'));
  folder.appendChild(textNode('span', '', folderOf(note)));
  if (note.hasPhoto) {
    folder.appendChild(icon('photo'));
    folder.appendChild(textNode('span', '', 'Photos stay on the device'));
  }
  main.appendChild(folder);

  const foot = document.createElement('div');
  foot.className = 'card-foot';
  const body = String(note.body || '');
  foot.appendChild(textNode('span', 'card-stats',
    `${plural(lineCount(body), 'line')} · ${plural(body.length, 'char')}${note.updatedAtMs ? ` · ${formatTime(note.updatedAtMs)}` : ''}`));
  if (allowCopy) {
    const copy = document.createElement('button');
    copy.type = 'button';
    copy.className = 'icon-btn';
    copy.title = 'Copy note';
    copy.setAttribute('aria-label', 'Copy note');
    copy.appendChild(icon('copy'));
    copy.addEventListener('click', (event) => {
      event?.stopPropagation?.();
      copyText(title && noteRest(note, title) ? `${title}\n\n${noteRest(note, title)}` : body, 'Note copied.');
    });
    foot.appendChild(copy);
  }
  const open = document.createElement('button');
  open.type = 'button';
  open.className = 'icon-btn';
  open.title = writable ? 'Edit note' : 'Open note';
  open.setAttribute('aria-label', writable ? 'Edit note' : 'Open note');
  open.appendChild(icon(writable ? 'edit' : 'eye'));
  open.addEventListener('click', (event) => {
    event?.stopPropagation?.();
    openEditor(note);
  });
  foot.appendChild(open);
  main.appendChild(foot);
  card.appendChild(main);
  return card;
}

function emptyText(total) {
  if (searchQuery.trim()) return 'No notes match this search.';
  if (total === 0) return 'No text notes were shared with this browser.';
  switch (view.kind) {
    case 'pinned': return 'No pinned notes here.';
    case 'code': return 'No #code notes here.';
    case 'todo': return 'No to-do lists here.';
    case 'folder': return 'No notes in this folder.';
    default: return 'No notes yet.';
  }
}

function renderNotes() {
  if (!session || session.stage !== 'approved') return;
  updateAccessChrome();
  const grant = session.grant;
  const writable = canComposeInBrowser();
  const all = sortedNotes();
  renderSidebar(all);

  const clipView = view.kind === 'clipboard';
  el.clipboardBox.hidden = !clipView;
  el.notesView.hidden = clipView;
  el.viewTitle.textContent = viewTitleText();
  el.viewToggle.hidden = clipView;
  el.fabNew.hidden = !writable || clipView;
  el.fabNew.className = 'fab can-show';
  el.notesList.className = gridMode ? 'notes-grid grid' : 'notes-grid';
  el.viewToggleIco.className = `ico ${gridMode ? 'i-list' : 'i-grid'}`;
  el.viewToggle.setAttribute('aria-label', gridMode ? 'Show list' : 'Show grid');
  el.viewToggle.title = gridMode ? 'Show list' : 'Show grid';

  const visible = clipView ? [] : notesInView(all);
  el.viewCount.hidden = clipView;
  el.viewCount.textContent = String(visible.length);
  el.sessionCount.textContent = clipView ? '' : `Showing ${visible.length} of ${all.length} shared notes`;
  el.notesList.replaceChildren();
  el.sectionLabel.hidden = clipView || !visible.some((n) => n.isPinned);
  el.sectionLabelText.textContent = view.kind === 'pinned'
    ? 'PINNED'
    : view.kind === 'todo' ? 'PINNED & RECENT TO-DO' : 'PINNED & RECENT NOTES';
  el.emptyNotes.hidden = clipView || visible.length > 0;
  if (!el.emptyNotes.hidden) {
    el.emptyNotes.replaceChildren();
    el.emptyNotes.appendChild(icon(view.kind === 'todo' ? 'checklist' : 'inbox'));
    el.emptyNotes.appendChild(textNode('p', '', emptyText(all.length)));
    if (writable && !searchQuery.trim()) {
      const add = document.createElement('button');
      add.type = 'button';
      add.className = 'btn primary';
      add.appendChild(icon('add'));
      add.appendChild(textNode('span', '', 'New Note'));
      add.addEventListener('click', () => openEditor(null));
      el.emptyNotes.appendChild(add);
    }
  }
  for (const note of visible) {
    el.notesList.appendChild(buildNoteCard(note, writable, Boolean(grant?.allowCopy)));
  }
}

// ---------- Note editor ----------

function updateEditorMeta() {
  const body = el.composeBody.value || '';
  el.composeMeta.textContent = `${plural(lineCount(body), 'line')} · ${plural(body.length, 'char')}`;
  if (editorMode === 'new' || (editorMode === 'edit' && !el.composeTitle.value.trim())) {
    el.composeTitle.placeholder = body.trim()
      ? `${defaultNoteTitle(body)} (automatic)`
      : 'Title';
  }
}

function openEditor(note, { body = '', error = '' } = {}) {
  if (!session || session.stage !== 'approved') return;
  const writable = canComposeInBrowser();
  if (!note && !writable) return;
  const admin = currentAccessMode() === 'admin';
  const allowCopy = Boolean(session.grant?.allowCopy);
  editorMode = !note ? 'new' : writable ? 'edit' : 'view';
  editingNoteId = note ? note.id : null;
  const title = note ? noteTitle(note) : '';
  const text = note ? (String(note.body || '').trim() === title.trim() && title ? '' : String(note.body || '')) : body;
  const folder = note ? folderOf(note) : (view.kind === 'folder' ? view.folder : '');

  el.composeHeading.textContent = editorMode === 'new' ? 'New note' : (title || titleFromText(text) || (writable ? 'Edit note' : 'Note'));
  el.composeTitle.value = title;
  el.composeTitle.placeholder = 'Title';
  el.composeBody.value = text;
  el.composeFolder.value = folder;
  const readOnly = editorMode === 'view';
  el.composeTitle.readOnly = readOnly;
  el.composeBody.readOnly = readOnly;
  el.composeFolder.readOnly = editorMode !== 'new';
  el.composeFolder.title = editorMode === 'new' ? 'Folder for this note. A new name creates the folder.' : 'Move notes between folders in the PACT app.';
  el.composeSubmit.hidden = readOnly;
  el.composeSubmitLabel.textContent = admin ? 'Save' : 'Send for review';
  el.composeMode.textContent = readOnly ? 'READ-ONLY' : admin ? 'SAVES TO DEVICE' : 'NEEDS APPROVAL';
  el.composeMode.className = readOnly ? 'badge muted' : admin ? 'badge admin' : 'badge write';
  el.composeHint.textContent = readOnly
    ? 'Read-only. To edit, connect again and choose Review & Save or Admin on your device.'
    : editorMode === 'new'
      ? 'Give the note a name, or leave it blank and PACT names it from the first line. Ctrl+S saves.'
      : 'Ctrl+S saves. Esc goes back.';
  el.editorCopy.hidden = !note || !allowCopy;
  el.editor.className = `editor${readOnly ? ' readonly' : ''}${allowCopy ? '' : ' no-copy'}`;
  el.composeError.textContent = error;
  el.composeError.hidden = !error;
  editorStart = { title: el.composeTitle.value, body: el.composeBody.value, folder: el.composeFolder.value };
  updateEditorMeta();
  setDrawer(false);
  el.editor.hidden = false;
  if (editorMode === 'new' && !body) el.composeTitle.focus?.();
  else if (!readOnly) el.composeBody.focus?.();
  else el.composeCancel.focus?.();
}

function editorDirty() {
  return editorMode && editorMode !== 'view' && (
    el.composeTitle.value !== editorStart.title ||
    el.composeBody.value !== editorStart.body ||
    el.composeFolder.value !== editorStart.folder);
}

function closeEditor({ force = false } = {}) {
  if (el.editor.hidden) return;
  if (!force && editorDirty() && typeof globalThis.confirm === 'function' &&
      !globalThis.confirm('Discard the changes to this note?')) {
    return;
  }
  resetComposeForm();
}

async function submitEditor() {
  if (!canComposeInBrowser() || editorMode === 'view') return;
  const title = (el.composeTitle.value || '').trim();
  const body = el.composeBody.value || '';
  const folderName = (el.composeFolder.value || '').trim();
  const isEdit = editorMode === 'edit' && Boolean(editingNoteId);
  const showError = (text) => {
    el.composeError.textContent = text;
    el.composeError.hidden = false;
  };
  let kind = isEdit ? 'note_edit' : 'note_create';
  if (!title && !body.trim()) {
    if (isEdit || !folderName) {
      showError('Write a name or a note before saving.');
      return;
    }
    kind = 'folder_create';
  }
  if (title.length + body.length > maxNoteChars) {
    showError(`This note is too long for PACT Web. Keep it under ${maxNoteChars.toLocaleString('en')} characters, or write it in the app.`);
    return;
  }
  el.composeSubmit.disabled = true;
  try {
    await sendBrowserCommand('write', {
      kind,
      id: isEdit ? editingNoteId : undefined,
      folderName: folderName || undefined,
      title: title || undefined,
      body,
      createdAtMs: Date.now(),
    });
    showToast(currentAccessMode() === 'admin'
      ? 'Saving on your device…'
      : 'Sent. Approve it on your device to save it.');
    resetComposeForm();
  } catch (err) {
    showError(err.message || 'Could not send the note. Check the connection and try again.');
  } finally {
    el.composeSubmit.disabled = false;
  }
}

async function toggleTodo(note, index) {
  const items = parseTodoLines(note.body).filter((entry) => entry.text.trim());
  if (!items[index]) return;
  items[index].done = !items[index].done;
  const body = serializeTodoLines(items);
  // Show the tick at once; the device sends the saved note back.
  session.notes.set(note.id, { ...note, body });
  renderNotes();
  try {
    await sendBrowserCommand('write', {
      kind: 'note_edit', id: note.id, title: noteTitle(note) || undefined, body, createdAtMs: Date.now(),
    });
  } catch (err) {
    session?.notes?.set(note.id, note);
    renderNotes();
    showToast(err.message || 'Could not update the list.');
  }
}

async function copyText(text, done) {
  try {
    await navigator.clipboard.writeText(text);
    showToast(done);
  } catch {
    showToast('Your browser blocked copying. Select the text and press Ctrl+C.');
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
      setClipStatus(nextText
        ? `Received your device's clipboard at ${formatTime(payload.updatedAtMs || Date.now())} (${nextText.length} characters).`
        : "Your device's clipboard is empty.", nextText ? 'ok' : '');
      if (el.clipboardAuto?.checked && nextText && document.hasFocus?.()) {
        navigator.clipboard?.writeText(nextText).catch(() => {});
      }
      dirty = true;
    } else if (payload.kind === 'clipboard_ack') {
      if (clipboardAckTimer) { clearTimeout(clipboardAckTimer); clipboardAckTimer = null; }
      if (payload.ok) {
        setClipStatus(`Copied on your device at ${formatTime(payload.updatedAtMs || Date.now())} (${Number(payload.chars) || 0} characters). Paste it anywhere there.`, 'ok');
      } else {
        setClipStatus(String(payload.message || 'Your device could not copy the text.'), 'err');
      }
      dirty = true;
    } else if (payload.kind === 'proposal_notice') {
      showToast(String(payload.message || 'Your device reviewed the change.'));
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

function onSearch(source, other) {
  searchQuery = source.value || '';
  other.value = searchQuery;
  renderNotes();
}
el.searchInput.addEventListener('input', () => onSearch(el.searchInput, el.searchMobile));
el.searchMobile.addEventListener('input', () => onSearch(el.searchMobile, el.searchInput));

for (const [row, kind] of [
  [el.navAll, 'all'], [el.navPinned, 'pinned'], [el.navCode, 'code'],
  [el.navTodo, 'todo'], [el.navClipboard, 'clipboard'],
]) {
  row.addEventListener('click', () => setView({ kind }));
}
el.menuBtn.addEventListener('click', () => setDrawer(true));
el.sidebarClose.addEventListener('click', () => setDrawer(false));
el.scrim.addEventListener('click', () => setDrawer(false));
el.viewToggle.addEventListener('click', () => {
  gridMode = !gridMode;
  renderNotes();
});
el.newNoteBtn.addEventListener('click', () => openEditor(null));
el.fabNew.addEventListener('click', () => openEditor(null));
// Like the app's Paste button: a new note from this computer's clipboard.
el.pasteNoteBtn.addEventListener('click', async () => {
  let text = '';
  try { text = (await navigator.clipboard?.readText?.()) || ''; } catch {}
  openEditor(null, text
    ? { body: text }
    : { error: 'This browser did not share its clipboard. Click in the note and press Ctrl+V to paste.' });
});

el.composeCancel.addEventListener('click', () => closeEditor());
el.composeSubmit.addEventListener('click', submitEditor);
el.composeBody.addEventListener('input', updateEditorMeta);
el.composeTitle.addEventListener('input', () => {
  el.composeError.hidden = true;
  el.composeHeading.textContent = el.composeTitle.value.trim() || (editorMode === 'new' ? 'New note' : 'Edit note');
});
el.composeTitle.addEventListener('keydown', (event) => {
  if (event?.key === 'Enter') {
    event.preventDefault?.();
    el.composeBody.focus?.();
  }
});
el.editorCopy.addEventListener('click', () => {
  const title = el.composeTitle.value.trim();
  const body = el.composeBody.value;
  copyText(title && body.trim() ? `${title}\n\n${body}` : body || title, 'Note copied.');
});

document.addEventListener('keydown', (event) => {
  if (!event) return;
  if (!el.editor.hidden) {
    if (event.key === 'Escape') {
      event.preventDefault?.();
      closeEditor();
    } else if ((event.ctrlKey || event.metaKey) && (event.key === 's' || event.key === 'S')) {
      event.preventDefault?.();
      submitEditor();
    }
  } else if (event.key === 'Escape' && el.notesPanel.className.includes('drawer-open')) {
    setDrawer(false);
  }
});

el.refreshBtn?.addEventListener('click', async () => {
  if (!session || session.stage !== 'approved') return;
  el.refreshBtn.disabled = true;
  try {
    await sendBrowserCommand('refresh_request', {
      kind: 'refresh_request',
      requestedAtMs: Date.now(),
    });
    showToast('Asked your device for the latest notes.');
    await pollFrames();
  } catch (err) {
    showToast(err.message || 'Could not ask your device to refresh.');
  } finally {
    el.refreshBtn.disabled = false;
  }
});

// ---------- Shared clipboard ----------

function setClipStatus(text, tone = '') {
  el.clipboardStatus.textContent = text;
  el.clipboardStatus.className = `clip-status ${tone}`.trim();
}

async function readBrowserClipboard() {
  try {
    const text = await navigator.clipboard?.readText?.();
    return typeof text === 'string' ? text : null;
  } catch {
    return null;
  }
}

async function sendClipboardToDevice(text) {
  if (clipboardAckTimer) clearTimeout(clipboardAckTimer);
  await sendBrowserCommand('clipboard', {
    kind: 'clipboard_push',
    text,
    updatedAtMs: Date.now(),
  });
  lastSentClipboard = text;
  setClipStatus(`Sent ${text.length} characters. Waiting for your device to confirm…`, 'wait');
  // Older PACT versions copy the text without confirming.
  clipboardAckTimer = setTimeout(() => {
    clipboardAckTimer = null;
    setClipStatus('Sent, but your device has not confirmed yet. Keep PACT open on the device: it checks for new text every 2 seconds.', 'wait');
  }, 12_000);
}

el.clipboardPull?.addEventListener('click', async () => {
  if (!currentAllowsClipboard()) return;
  el.clipboardPull.disabled = true;
  setClipStatus("Asking your device for its clipboard…", 'wait');
  try {
    await sendBrowserCommand('clipboard', {
      kind: 'clipboard_get',
      requestedAtMs: Date.now(),
    });
  } catch (err) {
    setClipStatus(err.message || "Could not ask your device for its clipboard.", 'err');
  } finally {
    el.clipboardPull.disabled = false;
  }
});

el.clipboardPush?.addEventListener('click', async () => {
  if (!currentAllowsClipboard()) return;
  el.clipboardPush.disabled = true;
  try {
    let text = el.clipboardInput.value || '';
    if (!text) {
      // Nothing typed: send what this computer has copied.
      text = (await readBrowserClipboard()) || '';
      el.clipboardInput.value = text;
    }
    if (!text) {
      setClipStatus('Type or paste some text into the box first (Ctrl+V), then Send to device.', 'err');
      el.clipboardInput.focus?.();
      return;
    }
    await sendClipboardToDevice(text);
  } catch (err) {
    setClipStatus(err.message || 'Could not send the text to your device.', 'err');
  } finally {
    el.clipboardPush.disabled = false;
  }
});

el.clipboardPaste?.addEventListener('click', async () => {
  const text = await readBrowserClipboard();
  if (text === null) {
    setClipStatus('Your browser did not share its clipboard. Click in the box and press Ctrl+V.', 'err');
    el.clipboardInput.focus?.();
  } else if (!text) {
    setClipStatus("This computer's clipboard is empty.", '');
  } else {
    el.clipboardInput.value = text;
    setClipStatus(`Pasted ${text.length} characters. Press Send to device.`, '');
  }
});

el.clipboardCopy?.addEventListener('click', async () => {
  const text = el.clipboardInput.value || '';
  if (!text) return;
  try {
    await navigator.clipboard.writeText(text);
    setClipStatus('Copied to this computer.', 'ok');
  } catch {
    setClipStatus('Your browser blocked copying. Select the text and press Ctrl+C.', 'err');
  }
});

async function tryFocusClipboardSync() {
  if (!el.clipboardAuto?.checked || !currentAllowsClipboard() || document.hidden) return;
  const clipText = await readBrowserClipboard();
  if (typeof clipText === 'string' && clipText && clipText !== lastSentClipboard) {
    el.clipboardInput.value = clipText;
    await sendClipboardToDevice(clipText);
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
