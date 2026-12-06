const qr = document.getElementById('qr');
const placeholder = document.getElementById('qr-placeholder');
const status = document.getElementById('status');
const timer = document.getElementById('timer');
const origin = document.getElementById('origin');
const message = document.getElementById('message');
const newCode = document.getElementById('new-code');
const cancel = document.getElementById('cancel');

let request = null;
let privateKey = null;
let sequence = 0;
let clockOffsetSeconds = 0;
let polling = false;

function base64url(bytes) {
  let text = '';
  for (const byte of bytes) text += String.fromCharCode(byte);
  return btoa(text).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

function clearView(label, detail = '') {
  qr.hidden = true;
  qr.removeAttribute('src');
  placeholder.hidden = false;
  placeholder.textContent = label;
  status.textContent = label;
  timer.textContent = '';
  origin.textContent = '';
  message.textContent = detail;
  cancel.disabled = true;
  privateKey = null;
}

async function cancelCurrent() {
  const previous = request;
  request = null;
  privateKey = null;
  if (!previous) return;
  try {
    await fetch(`/api/pending/${previous.sid}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${previous.viewerToken}` },
      cache: 'no-store',
    });
  } catch { /* A two-minute server expiry is the fallback. */ }
}

async function createRequest() {
  const mine = ++sequence;
  newCode.disabled = true;
  await cancelCurrent();
  clearView('Creating a request…');
  if (!isSecureContext || !crypto?.subtle) {
    clearView('Secure browser required', 'Open PACT Web over HTTPS, or use localhost for development.');
    newCode.disabled = false;
    return;
  }
  try {
    const keys = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveKey']);
    const publicKey = new Uint8Array(await crypto.subtle.exportKey('raw', keys.publicKey));
    const nonce = crypto.getRandomValues(new Uint8Array(16));
    const response = await fetch('/api/pending', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ publicKey: base64url(publicKey), nonce: base64url(nonce) }),
      cache: 'no-store',
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error || 'Could not create a request.');
    const digest = base64url(new Uint8Array(await crypto.subtle.digest('SHA-256', publicKey)));
    const expected = `${location.origin}/connect/v1?sid=${result.sid}&bk=${digest}&n=${base64url(nonce)}&exp=${result.expiresAtSeconds}`;
    if (result.browserKeyDigest !== digest || result.challenge !== expected ||
        !/^data:image\/(png|svg\+xml);base64,/.test(result.qr || '')) {
      throw new Error('The server request did not match this browser. Try again.');
    }
    if (mine !== sequence) return;
    privateKey = keys.privateKey;
    request = { sid: result.sid, viewerToken: result.viewerToken, expiresAtSeconds: result.expiresAtSeconds };
    clockOffsetSeconds = result.serverNowSeconds - Math.floor(Date.now() / 1000);
    qr.src = result.qr;
    qr.hidden = false;
    placeholder.hidden = true;
    status.textContent = 'Pending request created';
    origin.textContent = `Request site: ${location.origin}`;
    message.textContent = result.localPreview
      ? 'Local test only. This QR cannot pair the phone app yet.'
      : 'Phone approval is not available yet. Scanning cannot share notes.';
    cancel.disabled = false;
    tick();
  } catch (error) {
    if (mine === sequence) clearView('Could not create a request', error.message);
  } finally {
    if (mine === sequence) newCode.disabled = false;
  }
}

function tick() {
  if (!request) return;
  const seconds = Math.max(0, request.expiresAtSeconds - Math.floor(Date.now() / 1000) - clockOffsetSeconds);
  timer.textContent = `Code expires in ${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
  if (seconds === 0) {
    request = null;
    clearView('Code expired', 'Get a new code to create another pending request.');
  }
}

async function checkServer() {
  if (!request || polling) return;
  polling = true;
  const current = request;
  try {
    const response = await fetch(`/api/pending/${current.sid}`, {
      headers: { Authorization: `Bearer ${current.viewerToken}` },
      cache: 'no-store',
    });
    if (request !== current) return;
    if (response.status === 410) {
      request = null;
      clearView('Request ended', 'Get a new code to retry. No notes were shared.');
      return;
    }
    if (!response.ok) throw new Error('Connection check failed.');
    const result = await response.json();
    if (result.status !== 'pending' || result.expiresAtSeconds !== current.expiresAtSeconds) {
      throw new Error('Request state changed unexpectedly.');
    }
    clockOffsetSeconds = result.serverNowSeconds - Math.floor(Date.now() / 1000);
    status.textContent = 'Pending request created';
    tick();
  } catch {
    if (request === current) status.textContent = 'Connection check paused';
  } finally {
    polling = false;
  }
}

newCode.addEventListener('click', createRequest);
cancel.addEventListener('click', async () => {
  ++sequence;
  await cancelCurrent();
  clearView('Request cancelled', 'No notes were shared.');
});
setInterval(tick, 1000);
setInterval(checkServer, 5000);
createRequest();
