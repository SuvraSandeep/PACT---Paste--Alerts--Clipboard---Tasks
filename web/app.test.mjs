import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { webcrypto } from 'node:crypto';
import vm from 'node:vm';

const appSource = readFileSync(new URL('./public/app.js', import.meta.url), 'utf8');
const keyName = 'pact-web-active-session-v1';

function element() {
  return {
    hidden: false,
    textContent: '',
    value: '',
    className: '',
    children: [],
    listeners: {},
    addEventListener(name, callback) { this.listeners[name] = callback; },
    appendChild(child) { this.children.push(child); },
    replaceChildren() { this.children = []; },
    removeAttribute() {},
    setAttribute() {},
    get childElementCount() { return this.children.length; },
  };
}

function page(storage, fetch) {
  const elements = new Map();
  const listeners = {};
  const document = {
    hidden: false,
    getElementById(id) {
      if (!elements.has(id)) elements.set(id, element());
      return elements.get(id);
    },
    createElement: element,
    addEventListener(name, callback) { listeners[name] = callback; },
  };
  const window = {
    listeners: {},
    addEventListener(name, callback) { this.listeners[name] = callback; },
  };
  class FakeWebSocket {
    static OPEN = 1;
    readyState = 1;
    addEventListener() {}
    close() {}
  }
  const context = vm.createContext({
    document, window, sessionStorage: storage, fetch, crypto: webcrypto,
    TextEncoder, TextDecoder, Uint8Array, Date, BigInt,
    location: { origin: 'https://pact.example', host: 'pact.example', protocol: 'https:' },
    WebSocket: FakeWebSocket, setTimeout, clearTimeout,
    setInterval: () => 0, clearInterval() {}, atob, btoa, isSecureContext: true,
  });
  vm.runInContext(
    appSource + '\nglobalThis.pactTest = { getSession: () => session };',
    context,
    { filename: 'app.js' },
  );
  return { context, elements, window };
}

function tabStorage() {
  const values = new Map();
  return {
    values,
    getItem(key) { return values.get(key) ?? null; },
    setItem(key, value) { values.set(key, value); },
    removeItem(key) { values.delete(key); },
  };
}

test('approved browser reconnects after refresh and explicit Disconnect wipes it', async () => {
  const storage = tabStorage();
  const trafficKey = Buffer.alloc(32, 7).toString('base64url');
  storage.setItem(keyName, JSON.stringify({
    sid: 'A'.repeat(22),
    browserToken: 'B'.repeat(43),
    scopeEpoch: 1,
    trafficKey,
    lastSequence: 3,
    notes: [{ id: 'note-1', body: 'Fake test note', isPinned: false }],
    expectedDigest: null,
    expectedCount: null,
  }));
  const requests = [];
  const fetch = async (url) => {
    requests.push(url);
    if (url.includes('/frames?')) {
      return { ok: true, status: 200, json: async () => ({
        state: 'approved', grantCiphertext: null, frames: [],
      }) };
    }
    return { ok: true, status: 200, json: async () => ({}) };
  };

  const first = page(storage, fetch);
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(first.context.pactTest.getSession()?.stage, 'approved');
  assert.equal(first.elements.get('notes-list').children.length, 1);
  assert.equal(first.window.listeners.pagehide, undefined);

  const refreshed = page(storage, fetch);
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(refreshed.context.pactTest.getSession()?.stage, 'approved');
  assert.equal(refreshed.elements.get('notes-list').children.length, 1);
  assert.ok(requests.some((url) => url.includes('/frames?after=3')));

  await refreshed.elements.get('disconnect-btn').listeners.click();
  assert.equal(storage.getItem(keyName), null);
  assert.ok(requests.some((url) => url.endsWith('/revoke')));
});

test('expired relay session cannot restore saved notes after refresh', async () => {
  const storage = tabStorage();
  storage.setItem(keyName, JSON.stringify({
    sid: 'C'.repeat(22),
    browserToken: 'D'.repeat(43),
    scopeEpoch: 1,
    trafficKey: Buffer.alloc(32, 9).toString('base64url'),
    lastSequence: 1,
    notes: [{ id: 'note-2', body: 'Expired fake note' }],
  }));
  const browser = page(storage, async () => ({ ok: false, status: 410 }));
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(browser.context.pactTest.getSession(), null);
  assert.equal(storage.getItem(keyName), null);
  assert.equal(browser.elements.get('notes-panel').hidden, true);
});

test('approved admin session sends encrypted refresh, note create, and clipboard pull frames', async () => {
  const storage = tabStorage();
  const trafficKey = Buffer.alloc(32, 11).toString('base64url');
  storage.setItem(keyName, JSON.stringify({
    sid: 'E'.repeat(22),
    browserToken: 'F'.repeat(43),
    scopeEpoch: 1,
    trafficKey,
    lastSequence: 1,
    grant: {
      scopeKind: 'all_notes',
      scopeLabel: 'All active notes',
      allowCopy: true,
      accessMode: 'admin',
      allowClipboard: true,
    },
    notes: [{ id: 'note-1', body: 'Admin note', isPinned: false }],
  }));
  const postedFrames = [];
  const fetch = async (url, init = {}) => {
    if (url.includes('/frames?')) {
      return { ok: true, status: 200, json: async () => ({
        state: 'approved', grantCiphertext: null, frames: [],
      }) };
    }
    if (url.endsWith('/browser-frames') && init.method === 'POST') {
      postedFrames.push(JSON.parse(init.body).frame);
      return { ok: true, status: 200, json: async () => ({ sequence: postedFrames.length }) };
    }
    return { ok: true, status: 200, json: async () => ({}) };
  };

  const browser = page(storage, fetch);
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(browser.elements.get('access-badge').textContent, 'Admin');
  assert.equal(browser.elements.get('clipboard-box').hidden, false);
  assert.equal(browser.elements.get('compose-box').hidden, false);

  await browser.elements.get('refresh-btn').listeners.click();
  browser.elements.get('compose-body').value = 'Created from browser';
  await browser.elements.get('compose-submit').listeners.click();
  await browser.elements.get('clipboard-pull').listeners.click();

  assert.deepEqual(
    postedFrames.map((f) => f.frameKind),
    ['refresh_request', 'write', 'clipboard'],
  );
});
