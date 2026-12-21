// PACT Web About: the app's About page, rebuilt for the browser. The texts
// come from the app itself (about-data.js is generated from the Flutter
// source), so both say the same thing. Everything here is static or fake.
// Real synced notes are only counted, never read, and nothing on this page
// is sent anywhere.
import { appAbout } from './about-data.js';

export const appVersion = '16.5.0';
export const lastChange = 'CHG-0129';
export const lastTestCase = 'TC-114';
export const data = appAbout;

export const committee = appAbout.committee;
export const hotTakes = appAbout.hotTakes;
export const releaseTaglines = appAbout.releaseTaglines;

/** Web-only facts, shown before the app's list of known issues. */
export const webKnownIssues = [
  ['PACT Web forgets everything when the tab closes. On purpose. It is a feature with commitment issues.', 'PACT Web keeps notes only in this tab until you disconnect or the session expires.'],
  ['Photos never come to the browser. They are shy.', 'Photo files are never sent to PACT Web.'],
  ['The Recycle Bin and Private Folders stay home. They are introverts.', 'The Recycle Bin and locked Private Folders are never sent to PACT Web.'],
];

export const storyStages = {
  pain: [
    ['1. QR Roulette', '#FB7185', 'Need 1 command on your PC? WhatsApp Web logs you out while your phone is at 2% battery.'],
    ['2. Meme Burial', '#FBBF24', 'Digging under 47 forwarded memes and a PDF from October just to recover one snippet.'],
    ['3. Family Group Panic', '#FB7185', 'Nearly hitting Send on a secret token in the wrong chat. Never again.'],
  ],
  pact: [
    ['1-Tap Capture', '#38BDF8', 'Paste straight into SQLite offline. Works even when internet vanishes.'],
    ['Direct Wi-Fi Sync', '#34D399', 'Encrypted transfer between Phone & PC. Zero QR scans. Zero memes harmed.'],
    ['Actual Peace', '#34D399', 'Edit cleanly with Notepad++ Mobile tools and go back to sleep.'],
  ],
};

export const snakeSpeeds = [
  ['chill', 'Chill', 245],
  ['classic', 'Classic', 185],
  ['turbo', 'Turbo', 135],
];

/** The app's achievements that can be earned on this page. */
export const webAchievementIds = [
  'openedAbout', 'foundSecret', 'foundInnerRoom', 'wentSerious', 'konami',
  'whackChampion', 'pongPlayer', 'guessedCommit', 'drankWater',
];

// ---------------------------------------------------------------------------
// Pure helpers (tested in web/about.test.mjs)

export function tierForScore(score) {
  if (score >= 600) return 4;
  if (score >= 300) return 3;
  if (score >= 130) return 2;
  if (score >= 50) return 1;
  return 0;
}

/** The app's arcade commentary: a cycling line for the score's tier. */
export function commentForScore({ score, step, pointsAdded = null, golden = false }) {
  const pool = appAbout.commentary[tierForScore(score)];
  const line = pool[step <= 0 ? 0 : step % pool.length];
  return `${golden ? '★ GOLDEN ' : ''}${line}${pointsAdded == null ? '' : ` (+${pointsAdded} pts)`}`;
}

export function dwellRoast(seconds) {
  let message = appAbout.dwellRoasts[0].text;
  for (const entry of appAbout.dwellRoasts) if (seconds >= entry.minSec) message = entry.text;
  return message;
}

/** Quiz rounds built from the real release notes: [plain, version, tagline]. */
export function quizQuestions() {
  return appAbout.releaseTaglines.map(([version, tagline, plain]) => [plain, version, tagline]);
}

export function shuffled(list, random = Math.random) {
  const copy = [...list];
  for (let i = copy.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
}

export function isPactBirthday(now) {
  return now.getMonth() === 10 && now.getDate() === 24;
}

export function pactAge(now) {
  return now.getFullYear() - 2026;
}

/** Tracks the Konami code: up up down down left right left right B A. */
export class KonamiTracker {
  static code = ['U', 'U', 'D', 'D', 'L', 'R', 'L', 'R', 'T', 'T'];

  constructor() { this.seen = []; }

  /** Adds one input token; returns true when the code is complete. */
  add(token) {
    this.seen.push(token === 'B' || token === 'A' ? 'T' : token);
    if (this.seen.length > KonamiTracker.code.length) this.seen.shift();
    if (this.seen.length !== KonamiTracker.code.length) return false;
    const done = this.seen.every((value, i) => value === KonamiTracker.code[i]);
    if (done) this.seen = [];
    return done;
  }

  static keyToken(key) {
    return {
      ArrowUp: 'U', ArrowDown: 'D', ArrowLeft: 'L', ArrowRight: 'R',
      b: 'B', B: 'B', a: 'A', A: 'A',
    }[key] ?? null;
  }

  /** A quick swipe becomes a direction and a short still touch a tap. */
  static gestureToken(dx, dy, ms) {
    if (ms > 600) return null;
    const distance = Math.hypot(dx, dy);
    if (distance < 12) return 'T';
    if (distance < 60) return null;
    if (Math.abs(dx) > Math.abs(dy)) return dx > 0 ? 'R' : 'L';
    return dy > 0 ? 'D' : 'U';
  }
}

/** Cyber Snake, as in the app: walls wrap, only your own tail ends a round. */
export function snakeStart(cols = 14, rows = 10, random = Math.random) {
  const state = {
    cols,
    rows,
    body: [[5, 5], [4, 5], [3, 5]],
    dir: [1, 0],
    queue: [],
    egg: null,
    score: 0,
    step: 0,
    over: false,
  };
  spawnEgg(state, random);
  return state;
}

export function spawnEgg(state, random = Math.random) {
  for (let i = 0; i < 60; i++) {
    const x = Math.floor(random() * state.cols);
    const y = Math.floor(random() * state.rows);
    if (!state.body.some(([bx, by]) => bx === x && by === y)) {
      state.egg = { x, y, golden: random() < 0.22 };
      return;
    }
  }
}

/** Queues a turn (at most two). Reversing straight into the body is ignored. */
export function snakeSteer(state, dx, dy) {
  const [rx, ry] = state.queue.at(-1) ?? state.dir;
  if (rx === dx && ry === dy) return;
  if (dx !== 0 && rx === -dx) return;
  if (dy !== 0 && ry === -dy) return;
  if (state.queue.length < 2) state.queue.push([dx, dy]);
}

/** Moves one cell. Returns 'ate', 'moved' or 'over'. */
export function snakeStep(state, random = Math.random) {
  if (state.over) return 'over';
  if (state.queue.length) state.dir = state.queue.shift();
  const [hx, hy] = state.body[0];
  const nx = (hx + state.dir[0] + state.cols) % state.cols;
  const ny = (hy + state.dir[1] + state.rows) % state.rows;
  const eats = state.egg && nx === state.egg.x && ny === state.egg.y;
  const check = eats ? state.body.slice(1) : state.body.slice(1, Math.max(1, state.body.length - 1));
  if (check.some(([x, y]) => x === nx && y === ny)) {
    state.over = true;
    return 'over';
  }
  state.body.unshift([nx, ny]);
  if (eats) {
    state.lastPoints = state.egg.golden ? 30 : 10;
    state.lastGolden = state.egg.golden;
    state.score += state.lastPoints;
    spawnEgg(state, random);
    return 'ate';
  }
  state.body.pop();
  return 'moved';
}

export function snakeGameOverText(score, length) {
  if (score < 40) return `Bit your own tail at ${score} pts! Classic Nokia trauma.`;
  if (score < 120) return `Length ${length} (${score} pts)! Tangled in spaghetti code.`;
  return `Snake Monarch (${score} pts)! Officially slithering instead of writing notes.`;
}

// ---------------------------------------------------------------------------
// Browser-only page code

const storeKey = 'pact-web-about-v2';

function loadStore() {
  try {
    const value = JSON.parse(localStorage.getItem(storeKey) ?? '{}');
    return {
      unlocked: Array.isArray(value.unlocked) ? value.unlocked.filter((id) => webAchievementIds.includes(id)) : [],
      serious: value.serious === true,
      sounds: value.sounds === true,
      visits: Number.isInteger(value.visits) ? value.visits : 0,
      visitDay: typeof value.visitDay === 'string' ? value.visitDay : '',
      visitsToday: Number.isInteger(value.visitsToday) ? value.visitsToday : 0,
      snakeBest: Number.isInteger(value.snakeBest) ? value.snakeBest : 0,
      laserBest: Number.isInteger(value.laserBest) ? value.laserBest : 0,
      pongBest: Number.isInteger(value.pongBest) ? value.pongBest : 0,
      agreed: value.agreed === true,
    };
  } catch {
    return { unlocked: [], serious: false, sounds: false, visits: 0, visitDay: '', visitsToday: 0, snakeBest: 0, laserBest: 0, pongBest: 0, agreed: false };
  }
}

function saveStore(store) {
  try {
    localStorage.setItem(storeKey, JSON.stringify(store));
  } catch {
    // Storage can be blocked. The page still works; it just forgets.
  }
}

/** Small element builder. Text always goes through textContent. */
function h(tag, attrs = {}, ...children) {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(attrs)) {
    if (value === undefined || value === null || value === false) continue;
    if (key === 'class') node.className = value;
    else if (key === 'text') node.textContent = value;
    else if (key === 'style') node.setAttribute('style', value);
    else if (key.startsWith('on')) node.addEventListener(key.slice(2), value);
    else node.setAttribute(key, value === true ? '' : String(value));
  }
  for (const child of children.flat(Infinity)) {
    if (child === null || child === undefined || child === false) continue;
    node.append(typeof child === 'string' ? document.createTextNode(child) : child);
  }
  return node;
}

const chip = (label, color) => h('span', { class: 'realm-chip', style: `--c:${color}`, text: label });

function initAbout() {
  const dialog = document.getElementById('about-dialog');
  const body = document.getElementById('about-body');
  const openers = document.querySelectorAll('[data-open-about]');
  if (!dialog || !body) return;

  const store = loadStore();
  const reducedMotion = () => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false;
  const cleanups = [];
  const konami = new KonamiTracker();
  let audio = null;

  // Visit state (reset each time the page opens).
  let view = 'main';
  let retro = false;
  let chaos = false;
  let presses = 0;
  let coreTaps = 0;
  let truthLog = false;
  let narrator = null;
  let dwell = 0;
  let dwellTimer = null;
  let excuseIndex = 0;
  let story = 'pain';
  let expanded = new Set(['v16']);
  let arcadeMode = 'snake';
  const sessionAchievements = new Set();
  let bannerTimer = null;

  const toast = (text) => {
    const region = document.getElementById('about-toast');
    if (!region) return;
    region.textContent = text;
    region.hidden = false;
    clearTimeout(region.hideTimer);
    region.hideTimer = setTimeout(() => { region.hidden = true; }, 3600);
  };

  const click = () => {
    if (!store.sounds) return;
    try {
      audio ??= new AudioContext();
      const osc = audio.createOscillator();
      const gain = audio.createGain();
      osc.frequency.value = 660;
      gain.gain.value = 0.05;
      osc.connect(gain).connect(audio.destination);
      osc.start();
      osc.stop(audio.currentTime + 0.05);
      navigator.vibrate?.(15);
    } catch {
      // No sound is fine.
    }
  };

  const unlock = (id) => {
    if (store.unlocked.includes(id)) return;
    store.unlocked.push(id);
    saveStore(store);
    const [title] = appAbout.achievements[id] ?? [id];
    if (!store.serious) toast(`Achievement unlocked: ${title}`);
    refreshAchievements();
  };

  /** The app's yellow banner for arcade and page moments. */
  const sessionAchievement = (text) => {
    if (store.serious || sessionAchievements.has(text)) return;
    sessionAchievements.add(text);
    const banner = document.getElementById('realm-achievement');
    if (!banner) return;
    banner.textContent = `🏆 ${text}`;
    banner.hidden = false;
    clearTimeout(bannerTimer);
    bannerTimer = setTimeout(() => { banner.hidden = true; }, 5000);
  };

  const say = (line) => {
    if (store.serious || narrator === line) return;
    narrator = line;
    const node = document.getElementById('about-narrator');
    if (node) {
      node.textContent = `🎙 ${line}`;
      node.hidden = false;
    }
  };

  // A joke line that screen readers hear as the plain fact.
  const line = (bold, joke, plain) => {
    const serious = store.serious;
    const text = h('p', { class: 'about-line' }, h('strong', { text: bold }), ` ${serious ? plain : joke}`);
    if (!serious && plain) {
      text.setAttribute('aria-hidden', 'true');
      return h('div', {}, text, h('span', { class: 'sr-only', text: `${bold} ${plain}` }));
    }
    return text;
  };

  const card = (id, title, subtitle, ...children) =>
    h('section', { class: 'about-card', id, 'aria-labelledby': `${id}-title` },
      h('h3', { id: `${id}-title`, text: title }),
      subtitle ? h('p', { class: 'about-sub', text: subtitle }) : null,
      ...children);

  const eyebrow = (text, color) => h('p', { class: 'realm-eyebrow', style: `--c:${color}`, text });

  const stopAll = () => {
    while (cleanups.length) cleanups.pop()();
  };

  const toggleChaos = () => {
    chaos = !chaos;
    if (chaos) {
      sessionAchievement('IMPULSE CONTROL 0/10: Pressed the big red forbidden button.');
      toast('TOLD YOU NOT TO PRESS IT! Hold onto your screen.');
    } else {
      toast('Crisis averted. SQLite notes untouched.');
    }
    render();
  };

  const selfDestruct = () => {
    let left = 5;
    const title = h('h2', { id: 'self-destruct-title', text: `SELF-DESTRUCT IN ${left}` });
    const text = h('p', { text: 'You pressed it three times. There is no self-destruct. There never was.' });
    const close = h('button', { type: 'button', class: 'small', id: 'self-destruct-close', text: 'Abort' });
    const overlay = h('div', { class: 'realm-overlay', role: 'alertdialog', 'aria-modal': 'true', 'aria-labelledby': 'self-destruct-title' },
      h('div', { class: 'realm-modal' }, title, text, close));
    const timer = setInterval(() => {
      left--;
      if (left > 0) {
        title.textContent = `SELF-DESTRUCT IN ${left}`;
        return;
      }
      clearInterval(timer);
      title.textContent = 'Just kidding.';
      text.textContent = 'Your notes are fine. They were always fine. Please stop pressing that.';
      close.textContent = 'I promise';
    }, 1000);
    close.addEventListener('click', () => { clearInterval(timer); overlay.remove(); });
    cleanups.push(() => { clearInterval(timer); overlay.remove(); });
    dialog.append(overlay);
    close.focus();
  };

  const pressForbidden = () => {
    click();
    if (chaos) return toggleChaos();
    presses++;
    if (presses === 1) return toggleChaos();
    if (presses === 2) {
      toast('Pressed it AGAIN? Fine. Have the world upside down.');
      if (!reducedMotion()) {
        body.classList.add('flipped');
        const timer = setTimeout(() => body.classList.remove('flipped'), 3000);
        cleanups.push(() => { clearTimeout(timer); body.classList.remove('flipped'); });
      }
      return;
    }
    presses = 0;
    selfDestruct();
  };

  const tapCore = () => {
    coreTaps++;
    click();
    if (coreTaps >= 7) {
      coreTaps = 0;
      truthLog = true;
      sessionAchievement('7-TAP HACKER: Unlocked the secret Truth Log instead of sleeping.');
      unlock('foundSecret');
      document.getElementById('about-toast')?.setAttribute('hidden', '');
      view = 'secret';
      render();
      return;
    }
    if (store.serious) return;
    const left = 7 - coreTaps;
    toast(`Monolith Core resonant (${left} more tap${left === 1 ? '' : 's'})`);
  };

  // --- Sections -----------------------------------------------------------

  const topBar = () => h('header', { class: 'realm-top' },
    h('button', { type: 'button', class: 'secondary small', id: 'about-close', text: '← Back', 'aria-label': 'Close About', onclick: () => dialog.close() }),
    h('h2', { id: 'about-title', text: 'About PACT' }),
    h('span', { class: 'realm-chip strong', style: '--c:#86D7E8', text: 'REALM_04' }));

  const switchCard = (id, icon, title, subtitle, checked, onchange) =>
    h('label', { class: 'about-card realm-switch', for: id },
      h('span', { class: 'realm-switch-icon', 'aria-hidden': 'true', text: icon }),
      h('span', { class: 'realm-switch-text' }, h('strong', { text: title }), h('span', { class: 'about-sub', text: subtitle })),
      h('input', { type: 'checkbox', role: 'switch', id, checked, onchange }));

  const seriousSwitch = () => switchCard('about-serious', '😐', 'Serious mode',
    store.serious ? 'Plain facts only. Turn off to bring the jokes back.' : 'Turns off the jokes, games and animations on this page.',
    store.serious,
    (event) => {
      store.serious = event.target.checked;
      saveStore(store);
      if (store.serious) {
        unlock('wentSerious');
        chaos = false;
        retro = false;
        narrator = null;
      }
      render();
    });

  const soundSwitch = () => switchCard('about-sounds', '🔊', 'Sounds on this page',
    'Small clicks for games and badges. Off by default.',
    store.sounds,
    (event) => { store.sounds = event.target.checked; saveStore(store); click(); });

  const mark = (big = false) => h('button', {
    type: 'button',
    class: `realm-mark${big ? ' big' : ''}`,
    id: 'about-monolith-core',
    'aria-label': 'PACT mark',
    onclick: tapCore,
  }, h('span', { class: 'bar b1' }), h('span', { class: 'bar b2' }), h('span', { class: 'bar b3' }), h('span', { class: 'line' }));

  const cyberHeader = () => {
    const identity = h('div', { class: 'realm-identity' },
      mark(),
      h('div', {},
        h('div', { class: 'about-row wrap tight' }, h('h3', { class: 'realm-name', text: 'PACT // REALM_04' }), chip('0% CLOUD', '#34D399')),
        h('p', { class: 'realm-strong', text: 'Personal Archive & Collaboration Tool' }),
        h('p', { class: 'about-mono dim', text: store.serious
          ? 'Version 16.5. Local-first notes and photos for Android and Windows, with this optional browser view.'
          : 'Welcome to About. You’re one of ~4 humans who ever click this.' })));
    if (store.serious) return h('section', { class: 'about-card realm-header' }, identity);
    const dwellBox = h('div', { class: 'realm-box' },
      h('p', { class: 'about-mono accent', id: 'about-dwell', text: `DWELL: ${String(dwell).padStart(2, '0')}s` }),
      h('p', { class: 'about-mono amber', id: 'about-dwell-roast', text: dwellRoast(dwell) }));
    const forbidden = h('button', {
      type: 'button',
      class: 'realm-forbidden',
      id: 'do-not-press-btn',
      onclick: pressForbidden,
    }, '⚠ ', chaos ? 'STOP SHAKING' : 'DO NOT PRESS');
    return h('section', { class: `about-card realm-header${chaos ? ' chaos-border' : ''}` },
      identity, h('div', { class: 'about-row wrap' }, dwellBox, forbidden));
  };

  const chaosBanner = () => chaos ? h('section', { class: 'realm-chaos', id: 'chaos-warning-banner', role: 'alert' },
    h('p', { text: '⚠ EARTHQUAKE TRIGGERED — I LITERALLY SAID “DO NOT PRESS”. YOUR SQLITE NOTES ARE SAFE.' }),
    h('button', { type: 'button', class: 'small light', text: 'STOP SHAKING', onclick: pressForbidden })) : null;

  const truthBanner = () => truthLog && !store.serious ? h('section', { class: 'realm-truth', id: 'truth-log-banner' },
    h('div', { class: 'about-row' }, chip('7-TAP // TRUTH LOG', '#E879F9'),
      h('button', { type: 'button', class: 'secondary small', 'aria-label': 'Close truth log', text: '✕', onclick: () => { truthLog = false; render(); } })),
    h('p', { class: 'about-mono', text: '> No trackers, no ad SDKs, no cloud login wall. You shouldn’t have to pay cloud rent just to pass 3 lines of text from your phone to your laptop.' })) : null;

  const quirk = (label, value, color) => h('div', { class: 'realm-quirk', style: `--c:${color}` },
    h('span', { class: 'about-mono', text: label }), h('strong', { text: value }));

  const dossier = () => {
    const excuses = appAbout.excuses;
    const counter = h('span', { class: 'about-mono accent', id: 'excuse-counter', text: `#${String(excuseIndex + 1).padStart(2, '0')} / ${excuses.length}` });
    const excuse = h('p', { class: 'about-mono', id: 'dev-excuse-text', 'aria-live': 'polite', text: `“${excuses[excuseIndex]}”` });
    const roll = () => {
      let next = excuseIndex;
      while (next === excuseIndex) next = Math.floor(Math.random() * excuses.length);
      excuseIndex = next;
      counter.textContent = `#${String(excuseIndex + 1).padStart(2, '0')} / ${excuses.length}`;
      excuse.textContent = `“${excuses[excuseIndex]}”`;
      click();
      if (excuseIndex === 50) sessionAchievement('EXCUSE CONNOISSEUR: Discovered excuse #51!');
    };
    const copy = async (value, message) => {
      try {
        await navigator.clipboard.writeText(value);
        toast(message);
      } catch {
        toast(`Copy blocked by this browser: ${value}`);
      }
    };
    return h('section', { class: `about-card realm-dossier${chaos ? ' chaos-border' : ''}`, id: 'about-dossier', 'aria-labelledby': 'dossier-name' },
      h('div', { class: 'realm-blade', 'aria-hidden': 'true' }),
      h('div', { class: 'realm-dossier-body' },
        h('div', { class: 'about-row spread' },
          h('div', {},
            eyebrow('// CREATOR_DOSSIER', '#38BDF8'),
            h('h3', { id: 'dossier-name', class: 'realm-person', text: 'Suvra Sandeep Dwibedy' }),
            h('div', { class: 'about-row wrap tight' }, chip('ENGINEER', '#F59E0B'), chip('127.0.0.1', '#94A3B8'))),
          h('div', { class: 'realm-box right', 'aria-hidden': 'true' },
            h('p', { class: 'about-mono rose', text: 'SLEEP: 404' }),
            h('p', { class: 'about-mono amber', text: 'COFFEE: CRIT' }))),
        h('blockquote', { class: 'realm-manifesto' },
          h('p', { class: 'about-mono accent', text: '> CRAFT_MANIFESTO:' }),
          h('p', { text: '“Today everyone copies two tutorials and calls themselves a Software Engineer — while real software designing is an art. Balancing offline conflicts, local encryption, and calm UX takes craft, not buzzwords.”' })),
        h('div', { class: 'realm-quirks' },
          quirk('DEBUG WEAPON', 'Breakpoints + Spite', '#38BDF8'),
          quirk('CLOUD SERVERS', '0 (Zero Rent)', '#34D399'),
          quirk('CREDO', 'Craft > Clutter', '#F59E0B')),
        h('div', { class: 'realm-box' },
          h('div', { class: 'about-row spread' }, h('span', { class: 'about-mono dim', text: 'DEV EXCUSE GENERATOR' }), counter),
          excuse,
          h('div', { class: 'about-row end' }, h('button', { type: 'button', class: 'secondary small', id: 'roll-excuse-btn', text: '🎲 New Excuse', onclick: roll }))),
        h('div', { class: 'about-row wrap' },
          h('button', { type: 'button', class: 'secondary small', id: 'copy-email-btn', text: '✉ suvra.stg@gmail.com', onclick: () => copy('suvra.stg@gmail.com', 'Copied suvra.stg@gmail.com') }),
          h('button', { type: 'button', class: 'secondary small', id: 'copy-linkedin-btn', text: '💼 LinkedIn', onclick: () => copy('https://www.linkedin.com/in/suvra13', 'Copied LinkedIn URL: linkedin.com/in/suvra13') })),
        h('p', { class: 'about-mono dim', text: '© 2026 Suvra Sandeep Dwibedy · Local-first Android & Windows software · Zero clouds, zero trackers.' })));
  };

  const whatsapp = () => {
    const stages = h('div', { class: 'realm-story', id: 'about-story' });
    const paint = () => {
      stages.className = `realm-story ${story}`;
      stages.replaceChildren(...storyStages[story].map(([title, color, text]) =>
        h('div', { class: 'realm-stage', style: `--c:${color}` }, h('strong', { text: title }), h('p', { text }))));
      pain.setAttribute('aria-pressed', String(story === 'pain'));
      pact.setAttribute('aria-pressed', String(story === 'pact'));
    };
    const pain = h('button', { type: 'button', class: 'segment', text: 'WhatsApp Pain', onclick: () => { story = 'pain'; click(); paint(); } });
    const pact = h('button', { type: 'button', class: 'segment', text: 'PACT Sanity', onclick: () => { story = 'pact'; click(); paint(); } });
    const section = h('section', { class: `about-card${chaos ? ' chaos-border' : ''}`, id: 'about-whatsapp', 'aria-labelledby': 'whatsapp-title' },
      eyebrow('// WHY_PACT_EXISTS · 2 AM TRUE STORY', '#F59E0B'),
      h('h3', { id: 'whatsapp-title', text: 'The “Text Yourself on WhatsApp” Trauma' }),
      h('div', { class: 'segments', role: 'group', 'aria-label': 'Story' }, pain, pact),
      stages,
      h('p', { class: 'about-mono dim italic', text: '“Built because WhatsApp self-chat was never a note system.”' }));
    paint();
    return section;
  };

  const intro = () => card('about-start', 'PACT in one minute', store.serious ? null : 'For anyone who arrived here by accident and stayed on purpose.',
    h('p', { text: 'PACT keeps notes and photos on your Android phone or Windows computer. Every note has a name at the top, which is also its topic. Open the app to save and organize them, even when you are offline. When two devices can reach each other on Wi-Fi or a hotspot, you can approve a direct sync.' }),
    h('p', { text: 'This website is an optional temporary view of selected notes. Open PACT on your device, choose Devices → PACT Web, scan the QR on this page or enter its code, compare the safety code, and choose what this browser may access. Disconnect whenever you are done.' }),
    h('p', { class: 'about-row wrap' }, h('a', { class: 'realm-link', href: '/download/android', text: '⬇ Android app' }), h('a', { class: 'realm-link', href: '/download/windows', text: '⬇ Windows app' })));

  const browserNumbers = () => {
    const synced = document.querySelectorAll('#notes-list .note-card').length;
    const facts = [
      [`Notes synced into this tab: ${synced}.`, synced ? 'They leave the moment you disconnect, like guests who read the room.' : 'An empty tab. Very minimalist. Marie Kondo is taking notes.'],
      [`About opened ${store.visitsToday} time${store.visitsToday === 1 ? '' : 's'} today, ${store.visits} in total.`, store.visitsToday > 1 ? 'We should talk.' : 'Welcome, rare reader.'],
      [`Best Snake score: ${store.snakeBest}. Best Laser score: ${store.laserBest}. Best Sync Pong rally: ${store.pongBest}.`, store.snakeBest + store.laserBest + store.pongBest ? 'The arcade remembers.' : 'The arcade is waiting further down.'],
      ['Trackers on this page: 0.', 'We count things, we just never send them anywhere.'],
    ];
    return card('about-year-review', store.serious ? 'This browser in numbers' : 'Your browser year in review', null,
      facts.map(([fact, joke]) => h('p', { 'aria-label': fact }, h('span', { 'aria-hidden': 'true', text: store.serious ? fact : `${fact} ${joke}` }))),
      h('p', { class: 'about-sub', text: 'Counted in this browser just now. Nothing is shared.' }));
  };

  let achievementsBox = null;
  const refreshAchievements = () => {
    if (!achievementsBox) return;
    const unlocked = store.unlocked.length;
    const total = webAchievementIds.length;
    achievementsBox.replaceChildren(
      h('h3', { id: 'about-achievements-title', text: store.serious ? `Achievements (${unlocked} of ${total})` : `Achievements (${unlocked}/${total}, nobody is watching)` }),
      h('div', { class: 'about-chips' }, webAchievementIds.map((id) => {
        const [title, detail] = appAbout.achievements[id] ?? [id, ''];
        const got = store.unlocked.includes(id);
        return h('span', { class: `about-chip${got ? ' got' : ''}`, id: `achievement-${id}`, title: got ? detail : 'Not unlocked yet', text: `${got ? '🏆' : '🔒'} ${got || store.serious ? title : '???'}` });
      })),
      h('p', { class: 'about-sub', text: 'Saved only in this browser’s storage. Nothing is tracked or sent anywhere.' }));
  };
  const achievementsCard = () => {
    achievementsBox = h('section', { class: 'about-card', id: 'about-achievements', 'aria-labelledby': 'about-achievements-title' });
    refreshAchievements();
    return achievementsBox;
  };

  const museum = () => card('about-dead-bugs', store.serious ? 'Fixed bugs' : 'Museum of dead bugs', null,
    appAbout.deadBugs.map(([name, when, epitaph, plain]) => line(store.serious ? `${name} (${when}).` : `${name}, ${when}.`, epitaph, plain)));

  const releases = () => card('about-release-notes', store.serious ? 'Release notes' : 'Release notes by someone who has seen things', null,
    appAbout.releaseTaglines.map(([version, tagline, plain]) => line(`${version}:`, tagline, plain)));

  const committeeCard = () => {
    const members = appAbout.committee.map(([name, joke, plain]) => {
      if (store.serious) return line(`${name}:`, joke, plain);
      let hold = null;
      let held = false;
      const show = () => toast(`${name}: ${appAbout.hotTakes[name] ?? '“No comment.”'}`);
      return h('button', {
        type: 'button',
        class: 'about-member',
        id: `committee-${name.replace(/\W+/g, '-')}`,
        title: 'Press and hold, right-click or press Enter for a hot take',
        'aria-label': `${name}: ${plain} Press for a hot take.`,
        onclick: () => { if (!held) show(); held = false; },
        oncontextmenu: (event) => { event.preventDefault(); show(); },
        onpointerdown: () => { held = false; hold = setTimeout(() => { held = true; show(); }, 550); },
        onpointerup: () => clearTimeout(hold),
        onpointerleave: () => clearTimeout(hold),
      }, h('strong', { text: `${name}:` }), ` ${joke}`);
    });
    return card('about-committee', store.serious ? 'Contributors' : 'Meet the committee',
      store.serious
        ? 'PACT is designed, built and tested by Suvra Sandeep Dwibedy.'
        : 'The committee has four members. They are all the same person. Meetings are very short.',
      members);
  };

  const issues = () => card('about-known-issues', store.serious ? 'Known issues' : 'Known issues (honest edition)', null,
    [...webKnownIssues, ...appAbout.knownIssues].map(([joke, plain]) => line('•', joke, plain)));

  const sponsor = () => {
    let index = 0;
    const text = h('p', { id: 'about-sponsor-text', 'aria-live': 'polite', text: appAbout.sponsorAds[0] });
    const next = () => { index = (index + 1) % appAbout.sponsorAds.length; text.textContent = appAbout.sponsorAds[index]; };
    if (!reducedMotion()) {
      const timer = setInterval(next, 8000);
      cleanups.push(() => clearInterval(timer));
    }
    return h('section', { class: 'about-card sponsor', id: 'about-sponsor', 'aria-label': 'Sponsored by nobody' },
      h('p', { class: 'realm-eyebrow', style: '--c:#9DB7BE', text: 'SPONSORED BY NOBODY' }),
      text,
      h('button', { type: 'button', class: 'secondary small', text: 'Another ad', onclick: () => { click(); next(); } }),
      h('p', { class: 'about-sub', text: 'Every ad is for PACT. We are our only client.' }));
  };

  const chatCard = () => card('about-committee-chat', '#pact-committee', 'Dramatization. One person, four hats, zero meetings.',
    h('div', { class: 'realm-chat', 'aria-hidden': 'true' }, appAbout.chat.map(([who, text], i) =>
      h('p', { class: `bubble ${i % 2 ? 'right' : ''}` }, h('strong', { text: who }), h('span', { text })))),
    h('span', { class: 'sr-only', text: 'A made-up chat between the four hats of the developer.' }));

  const howMade = () => h('section', { class: 'about-card terminal', id: 'about-how-made', 'aria-labelledby': 'about-how-made-title' },
    h('h3', { id: 'about-how-made-title', text: '> how_this_page_was_made --verbose' }),
    h('p', { text: 'REAL FACTS' }),
    [
      `App version: ${appVersion}`,
      `Database schema: ${appAbout.schemaVersion}`,
      `Change IDs so far: CHG-0001 to ${lastChange}`,
      `Numbered test cases: TC-001 to ${lastTestCase}`,
      `Dead bugs in the museum: ${appAbout.deadBugs.length}`,
      `Developer excuses: ${appAbout.excuses.length}. Arcade commentary lines: ${appAbout.commentary.flat().length}.`,
      'Trackers on this page: 0',
    ].map((fact) => h('p', { text: `  ✓ ${fact}` })),
    store.serious ? null : h('p', { text: 'MADE-UP COMMENTARY (clearly fake)' }),
    store.serious ? null : h('div', { 'aria-hidden': 'true' }, appAbout.madeUp.map((fact) => h('p', { text: `  ~ ${fact}` }))));

  // --- Arcade realm: Cyber Snake & Laser Defense --------------------------

  const hud = (label, color) => h('span', { class: 'realm-hud', style: `--c:${color}`, text: label });

  const snakePanel = () => {
    const canvas = h('canvas', { class: 'realm-board', id: 'snake-board', tabindex: 0, role: 'img', 'aria-label': 'Cyber Snake board. Arrow keys or W A S D steer.' });
    const score = hud('SCORE: 0', '#38BDF8');
    const length = hud('LEN: 3', '#34D399');
    const best = hud(`BEST: ${store.snakeBest}`, '#A855F7');
    const status = h('p', { class: 'about-mono', 'aria-live': 'polite', text: '> Tap board toward direction, swipe, or use D-Pad. Chill speed active.' });
    const play = h('button', { type: 'button', class: 'small', id: 'snake-play-btn', text: '▶ PLAY SNAKE' });
    let speed = snakeSpeeds[0];
    let cols = 14;
    let rows = 10;
    let state = snakeStart(cols, rows);
    let timer = null;
    let comment = 0;
    let touch = null;

    const resize = () => {
      const width = canvas.clientWidth || 320;
      const nextCols = width < 460 ? 14 : 18;
      const nextRows = width < 460 ? 10 : 11;
      if (nextCols !== cols || nextRows !== rows) {
        cols = nextCols;
        rows = nextRows;
        state.cols = cols;
        state.rows = rows;
        state.body = state.body.map(([x, y]) => [x % cols, y % rows]);
        if (!state.egg || state.egg.x >= cols || state.egg.y >= rows) spawnEgg(state);
      }
      const ratio = window.devicePixelRatio || 1;
      canvas.width = Math.round(width * ratio);
      canvas.height = Math.round(220 * ratio);
      draw();
    };
    const draw = () => {
      const g = canvas.getContext('2d');
      if (!g) return;
      const ratio = window.devicePixelRatio || 1;
      const w = canvas.width / ratio;
      const ht = canvas.height / ratio;
      g.setTransform(ratio, 0, 0, ratio, 0, 0);
      g.fillStyle = '#04070D';
      g.fillRect(0, 0, w, ht);
      const cell = Math.min(w / cols, ht / rows);
      const ox = (w - cols * cell) / 2;
      const oy = (ht - rows * cell) / 2;
      g.strokeStyle = 'rgba(56,189,248,0.07)';
      g.lineWidth = 1;
      for (let x = 0; x <= cols; x++) { g.beginPath(); g.moveTo(ox + x * cell, oy); g.lineTo(ox + x * cell, oy + rows * cell); g.stroke(); }
      for (let y = 0; y <= rows; y++) { g.beginPath(); g.moveTo(ox, oy + y * cell); g.lineTo(ox + cols * cell, oy + y * cell); g.stroke(); }
      if (state.egg) {
        g.fillStyle = state.egg.golden ? '#FBBF24' : '#FB7185';
        g.beginPath();
        g.ellipse(ox + (state.egg.x + 0.5) * cell, oy + (state.egg.y + 0.5) * cell, cell * 0.31, cell * 0.39, 0, 0, Math.PI * 2);
        g.fill();
      }
      for (let i = state.body.length - 1; i >= 0; i--) {
        const [x, y] = state.body[i];
        g.fillStyle = i === 0 ? '#38BDF8' : i % 2 === 0 ? '#34D399' : '#059669';
        g.beginPath();
        g.roundRect(ox + x * cell + 1.5, oy + y * cell + 1.5, cell - 3, cell - 3, i === 0 ? 5 : 3);
        g.fill();
      }
    };
    const hudRefresh = () => {
      score.textContent = `SCORE: ${state.score}`;
      length.textContent = `LEN: ${state.body.length}`;
      best.textContent = `BEST: ${store.snakeBest}`;
    };
    const stop = () => {
      clearInterval(timer);
      timer = null;
      play.textContent = state.over ? '↻ RETRY SNAKE' : '▶ PLAY SNAKE';
    };
    const run = () => {
      clearInterval(timer);
      timer = setInterval(tick, speed[2]);
    };
    const tick = () => {
      const result = snakeStep(state);
      if (result === 'over') {
        stop();
        status.textContent = `> ${snakeGameOverText(state.score, state.body.length)}`;
        status.classList.add('rose');
        navigator.vibrate?.(store.sounds ? 60 : 0);
      } else if (result === 'ate') {
        click();
        if (state.score > store.snakeBest) { store.snakeBest = state.score; saveStore(store); }
        const meal = appAbout.fakeNoteTitles[comment % appAbout.fakeNoteTitles.length];
        status.textContent = `> ${commentForScore({ score: state.score, step: comment++, pointsAdded: state.lastPoints, golden: state.lastGolden })} Ate: “${meal}”.`;
        if (state.body.length === 8) sessionAchievement('SQLITE SERPENT: Reached length 8 without hitting a single cloud.');
        if (state.score >= 100) sessionAchievement('EGG HUNTER: 100+ pts in Cyber Snake!');
      }
      hudRefresh();
      draw();
    };
    const steer = (dx, dy) => { if (timer) snakeSteer(state, dx, dy); };
    play.addEventListener('click', () => {
      if (timer) return stop();
      if (state.over) {
        state = snakeStart(cols, rows);
        status.classList.remove('rose');
      }
      status.textContent = `> Eat Note Eggs! Walls wrap cleanly (${speed[1]} mode).`;
      play.textContent = '❚❚ PAUSE';
      canvas.focus();
      run();
    });
    const speedButtons = snakeSpeeds.map((entry) => h('button', {
      type: 'button',
      class: `segment small${entry === speed ? ' on' : ''}`,
      id: `snake-speed-${entry[0]}`,
      'aria-pressed': String(entry === speed),
      text: entry[1],
      onclick: (event) => {
        speed = entry;
        speedButtons.forEach((b) => { b.classList.toggle('on', b === event.currentTarget); b.setAttribute('aria-pressed', String(b === event.currentTarget)); });
        if (timer) run();
      },
    }));
    canvas.addEventListener('keydown', (event) => {
      const map = { ArrowUp: [0, -1], w: [0, -1], W: [0, -1], ArrowDown: [0, 1], s: [0, 1], S: [0, 1], ArrowLeft: [-1, 0], a: [-1, 0], A: [-1, 0], ArrowRight: [1, 0], d: [1, 0], D: [1, 0] };
      const dir = map[event.key];
      if (!dir) return;
      event.preventDefault();
      event.stopPropagation();
      steer(...dir);
    });
    canvas.addEventListener('pointerdown', (event) => { touch = [event.clientX, event.clientY]; });
    canvas.addEventListener('pointerup', (event) => {
      if (!touch) return;
      const dx = event.clientX - touch[0];
      const dy = event.clientY - touch[1];
      touch = null;
      if (Math.hypot(dx, dy) >= 18) {
        steer(...(Math.abs(dx) > Math.abs(dy) ? [dx > 0 ? 1 : -1, 0] : [0, dy > 0 ? 1 : -1]));
        return;
      }
      // A tap steers toward the tapped side of the head, like the app.
      const rect = canvas.getBoundingClientRect();
      const cell = Math.min(rect.width / cols, rect.height / rows);
      const hx = rect.left + (rect.width - cols * cell) / 2 + (state.body[0][0] + 0.5) * cell;
      const hy = rect.top + (rect.height - rows * cell) / 2 + (state.body[0][1] + 0.5) * cell;
      const [cx] = state.queue.at(-1) ?? state.dir;
      if (cx !== 0) { if (Math.abs(event.clientY - hy) > 8) steer(0, event.clientY > hy ? 1 : -1); }
      else if (Math.abs(event.clientX - hx) > 8) steer(event.clientX > hx ? 1 : -1, 0);
    });
    const pad = (label, text, dx, dy) => h('button', { type: 'button', class: 'realm-dpad', 'aria-label': label, text, onclick: () => steer(dx, dy) });
    const observer = new ResizeObserver(resize);
    observer.observe(canvas);
    cleanups.push(() => { clearInterval(timer); observer.disconnect(); });
    return h('div', {},
      h('div', { class: 'about-row wrap spread' },
        h('div', { class: 'about-row wrap tight' }, score, length, best),
        h('div', { class: 'about-row wrap tight' }, speedButtons, play)),
      canvas,
      status,
      h('div', { class: 'realm-dpad-grid' },
        pad('Snake Up', '▲', 0, -1), pad('Snake Left', '◀', -1, 0), pad('Snake Down', '▼', 0, 1), pad('Snake Right', '▶', 1, 0)));
  };

  const laserPanel = () => {
    const canvas = h('canvas', { class: 'realm-board laser', id: 'laser-board', tabindex: 0, role: 'img', 'aria-label': 'Laser Defense board. Move the pointer, or use the up and down arrow keys, to aim. Space fires an EMP.' });
    const wave = hud('WAVE 1', '#FBBF24');
    const score = hud('SCORE: 0', '#38BDF8');
    const best = hud(`BEST: ${store.laserBest}`, '#A855F7');
    const shield = hud('SHIELD: 100%', '#34D399');
    const status = h('p', { class: 'about-mono', 'aria-live': 'polite', text: '> Chill mode tuned! 3x Combo unlocks Twin Overdrive Lasers.' });
    const emp = h('button', { type: 'button', class: 'secondary small', id: 'laser-emp-btn', text: 'EMP', disabled: true });
    const play = h('button', { type: 'button', class: 'small', id: 'laser-play-btn', text: '▶ PLAY LASER' });
    const s = { running: false, over: false, score: 0, combo: 1, hp: 100, wave: 1, ticks: 0, cooldown: 0, comment: 0, aimX: 280, aimY: 100, w: 420, h: 210, bullets: [], threats: [] };
    let timer = null;

    const resize = () => {
      const ratio = window.devicePixelRatio || 1;
      s.w = canvas.clientWidth || 420;
      s.h = 210;
      canvas.width = Math.round(s.w * ratio);
      canvas.height = Math.round(s.h * ratio);
      draw();
    };
    const draw = () => {
      const g = canvas.getContext('2d');
      if (!g) return;
      const ratio = window.devicePixelRatio || 1;
      g.setTransform(ratio, 0, 0, ratio, 0, 0);
      g.fillStyle = '#04070D';
      g.fillRect(0, 0, s.w, s.h);
      const tx = 28;
      const ty = s.h / 2;
      const angle = Math.atan2(s.aimY - ty, s.aimX - tx);
      const hot = s.combo >= 3 ? '#E879F9' : '#38BDF8';
      g.strokeStyle = 'rgba(56,189,248,0.22)';
      g.beginPath(); g.moveTo(tx + 18, 0); g.lineTo(tx + 18, s.h); g.stroke();
      g.strokeStyle = s.combo >= 3 ? 'rgba(232,121,249,0.28)' : 'rgba(56,189,248,0.28)';
      g.lineWidth = 1.2;
      g.beginPath(); g.moveTo(tx, ty); g.lineTo(s.aimX, s.aimY); g.stroke();
      g.save();
      g.translate(tx, ty);
      g.rotate(angle);
      g.strokeStyle = hot;
      g.lineWidth = 2;
      g.beginPath(); g.roundRect(-12, -12, 24, 24, 6); g.stroke();
      g.fillStyle = '#38BDF8';
      g.fillRect(8, -3, 12, 6);
      g.restore();
      for (const b of s.bullets) { g.fillStyle = b.color; g.beginPath(); g.arc(b.x, b.y, 3.5, 0, Math.PI * 2); g.fill(); }
      g.font = '700 10.5px ui-monospace, monospace';
      g.textAlign = 'center';
      g.textBaseline = 'middle';
      for (const t of s.threats) {
        const w = t.label.length * 7.2 + 16;
        const ht = t.boss ? 28 : 22;
        g.fillStyle = '#080C16';
        g.beginPath(); g.roundRect(t.x - w / 2, t.y - ht / 2, w, ht, 7); g.fill();
        g.strokeStyle = t.color;
        g.lineWidth = t.boss ? 2.2 : 1.5;
        g.stroke();
        g.fillStyle = t.color;
        g.fillText(t.label, t.x, t.y);
      }
    };
    const hudRefresh = () => {
      wave.textContent = `WAVE ${s.wave}`;
      score.textContent = `SCORE: ${s.score}`;
      best.textContent = `BEST: ${store.laserBest}`;
      shield.textContent = `SHIELD: ${s.hp}%`;
      emp.disabled = !s.running || s.cooldown > 0;
      emp.textContent = s.cooldown > 0 ? `${Math.ceil(s.cooldown / 45)}s` : 'EMP';
    };
    const bestCheck = () => { if (s.score > store.laserBest) { store.laserBest = s.score; saveStore(store); } };
    const pause = () => {
      clearInterval(timer);
      timer = null;
      s.running = false;
      play.textContent = s.over ? '↻ RETRY LASER' : '▶ PLAY LASER';
      hudRefresh();
    };
    const step = () => {
      s.ticks++;
      if (s.cooldown > 0) s.cooldown--;
      s.wave = Math.min(8, 1 + Math.floor(s.ticks / 500));
      const tx = 28;
      const ty = s.h / 2;
      const angle = Math.atan2(s.aimY - ty, s.aimX - tx);
      const fire = s.combo >= 3 ? 6 : 9;
      if (s.ticks % fire === 0) {
        const speed = 7.5;
        const vx = Math.cos(angle) * speed;
        const vy = Math.sin(angle) * speed;
        if (s.combo >= 3) {
          s.bullets.push({ x: tx + Math.cos(angle) * 14, y: ty - 6 + Math.sin(angle) * 14, vx, vy, color: '#E879F9' });
          s.bullets.push({ x: tx + Math.cos(angle) * 14, y: ty + 6 + Math.sin(angle) * 14, vx, vy, color: '#38BDF8' });
        } else {
          s.bullets.push({ x: tx + Math.cos(angle) * 16, y: ty + Math.sin(angle) * 16, vx, vy, color: '#38BDF8' });
        }
      }
      if (s.ticks % Math.max(24, 46 - (s.wave - 1) * 3) === 0) {
        const tpl = appAbout.threats[Math.floor(Math.random() * appAbout.threats.length)];
        s.threats.push({ ...tpl, maxHp: tpl.hp, speed: tpl.speed * (1 + (s.wave - 1) * 0.08), x: s.w + 50, y: 24 + Math.random() * Math.max(40, s.h - 48) });
      }
      for (let i = s.bullets.length - 1; i >= 0; i--) {
        const b = s.bullets[i];
        b.x += b.vx;
        b.y += b.vy;
        if (b.x > s.w + 12 || b.y < -12 || b.y > s.h + 12) s.bullets.splice(i, 1);
      }
      for (let i = s.threats.length - 1; i >= 0; i--) {
        const t = s.threats[i];
        t.x -= t.speed;
        let destroyed = false;
        for (let j = s.bullets.length - 1; j >= 0; j--) {
          const b = s.bullets[j];
          if (Math.abs(b.x - t.x) <= 46 && Math.abs(b.y - t.y) <= 16) {
            s.bullets.splice(j, 1);
            t.hp--;
            if (t.hp <= 0) {
              destroyed = true;
              s.combo = Math.min(s.combo + 1, 6);
              const gained = t.pts * s.combo;
              s.score += gained;
              bestCheck();
              status.textContent = `> ${t.boss ? t.roast : commentForScore({ score: s.score, step: s.comment++, pointsAdded: gained })}`;
              click();
              if (s.score >= 150) sessionAchievement('CERTIFIED QR SLAYER: 150+ pts. WhatsApp Web fears you.');
              if (s.combo === 3) sessionAchievement('TWIN OVERDRIVE: 3x Combo unlocked!');
              s.threats.splice(i, 1);
            }
            break;
          }
        }
        if (destroyed) continue;
        if (t.x - 42 <= tx + 18) {
          s.hp -= t.dmg;
          s.combo = 1;
          s.threats.splice(i, 1);
          status.textContent = `> ${t.label} slipped past (-${t.dmg}% shield)!`;
          if (s.hp <= 0) {
            s.hp = 0;
            s.over = true;
            status.textContent = `> GAME OVER! Breached by ${t.label} at ${s.score} pts. Local SQLite is fine.`;
            status.classList.add('rose');
            pause();
            draw();
            return;
          }
        }
      }
      hudRefresh();
      draw();
    };
    play.addEventListener('click', () => {
      if (s.running) return pause();
      if (s.over) {
        Object.assign(s, { over: false, score: 0, combo: 1, hp: 100, wave: 1, ticks: 0, cooldown: 0, bullets: [], threats: [] });
        status.classList.remove('rose');
      }
      s.running = true;
      status.textContent = '> Chill Laser Mode LIVE! Sweep cursor across threats.';
      play.textContent = '❚❚ PAUSE';
      canvas.focus();
      timer = setInterval(step, 22);
      hudRefresh();
    });
    const fireEmp = () => {
      if (!s.running || s.cooldown > 0) return;
      s.cooldown = 360;
      const count = s.threats.length;
      for (const t of s.threats) s.score += t.pts * s.combo;
      bestCheck();
      s.threats = [];
      status.textContent = `> EMP BLAST! Vaporized ${count} nightmares cleanly!`;
      if (count >= 3) sessionAchievement(`OVERKILL ENGINEER: Cleared ${count} threats with one EMP blast!`);
      click();
      hudRefresh();
    };
    emp.addEventListener('click', fireEmp);
    const aim = (event) => {
      const rect = canvas.getBoundingClientRect();
      s.aimX = event.clientX - rect.left;
      s.aimY = event.clientY - rect.top;
      if (!s.running) draw();
    };
    canvas.addEventListener('pointermove', aim);
    canvas.addEventListener('pointerdown', aim);
    canvas.addEventListener('keydown', (event) => {
      if (event.key === 'ArrowUp' || event.key === 'ArrowDown') {
        s.aimX = Math.max(s.aimX, s.w * 0.6);
        s.aimY = Math.max(0, Math.min(s.h, s.aimY + (event.key === 'ArrowUp' ? -14 : 14)));
        event.preventDefault();
        event.stopPropagation();
        if (!s.running) draw();
      } else if (event.key === ' ') {
        event.preventDefault();
        fireEmp();
      }
    });
    const observer = new ResizeObserver(resize);
    observer.observe(canvas);
    cleanups.push(() => { clearInterval(timer); observer.disconnect(); });
    return h('div', {},
      h('div', { class: 'about-row wrap spread' },
        h('div', { class: 'about-row wrap tight' }, wave, score, best, shield),
        h('div', { class: 'about-row wrap tight' }, emp, play)),
      canvas,
      status);
  };

  const arcade = () => {
    const panel = h('div', { id: 'arcade-panel' });
    const title = h('h3', { id: 'arcade-title' });
    const snakeTab = h('button', { type: 'button', class: 'segment', id: 'arcade-snake-tab', text: 'Snake & Egg' });
    const laserTab = h('button', { type: 'button', class: 'segment', id: 'arcade-laser-tab', text: 'Laser Defense' });
    const show = (mode) => {
      // Switching stops the other game, like the app.
      while (panelCleanups.length) panelCleanups.pop()();
      arcadeMode = mode;
      title.textContent = mode === 'snake' ? 'Cyber Snake & Note Eggs' : 'Zero-Cloud Laser Defense (Chill Edition)';
      snakeTab.setAttribute('aria-pressed', String(mode === 'snake'));
      laserTab.setAttribute('aria-pressed', String(mode === 'laser'));
      const before = cleanups.length;
      panel.replaceChildren(mode === 'snake' ? snakePanel() : laserPanel());
      panelCleanups.push(...cleanups.splice(before));
    };
    const panelCleanups = [];
    cleanups.push(() => { while (panelCleanups.length) panelCleanups.pop()(); });
    snakeTab.addEventListener('click', () => show('snake'));
    laserTab.addEventListener('click', () => show('laser'));
    const section = h('section', { class: `about-card${chaos ? ' chaos-border' : ''}`, id: 'about-arcade', 'aria-labelledby': 'arcade-title' },
      h('div', { class: 'about-row wrap spread' },
        h('div', {}, eyebrow('// ARCADE_REALM · NO WIFI REQUIRED', '#34D399'), title),
        h('div', { class: 'segments', role: 'group', 'aria-label': 'Choose a game' }, snakeTab, laserTab)),
      panel);
    show(arcadeMode);
    return section;
  };

  // --- Bug Whack-a-mole, Guess the release, Sync Pong ---------------------

  const bugWhack = () => {
    let hole = -1;
    let bug = null;
    let score = 0;
    let left = 0;
    let pop = null;
    let clock = null;
    const status = h('span', { 'aria-live': 'polite', text: 'Score 0' });
    const epitaph = h('p', { class: 'about-sub', id: 'bug-whack-epitaph', text: 'Real bugs from PACT history. Squash them again.' });
    const start = h('button', { type: 'button', class: 'small', id: 'bug-whack-start', text: 'Start round' });
    const holes = [];
    const paint = () => holes.forEach((button, i) => {
      const live = i === hole && bug;
      button.textContent = live ? '🐞' : '○';
      button.classList.toggle('live', Boolean(live));
      button.setAttribute('aria-label', live ? `Bug ${bug[0]} in hole ${i + 1}. Press to squash.` : `Empty hole ${i + 1}`);
    });
    const stop = () => {
      clearInterval(pop);
      clearInterval(clock);
      pop = clock = null;
      hole = -1;
      bug = null;
      paint();
      start.textContent = 'Start round';
      epitaph.textContent = score >= 10
        ? `Round over: ${score} bugs. QA would like a word with you, in a good way.`
        : `Round over: ${score} bugs. They respawn in production. Try again.`;
      if (score >= 10) unlock('whackChampion');
    };
    const next = () => {
      let n = Math.floor(Math.random() * 9);
      if (n === hole) n = (n + 1) % 9;
      hole = n;
      bug = appAbout.deadBugs[Math.floor(Math.random() * appAbout.deadBugs.length)];
      paint();
    };
    for (let i = 0; i < 9; i++) {
      holes.push(h('button', {
        type: 'button',
        class: 'whack-hole',
        id: `bug-hole-${i}`,
        onclick: () => {
          if (!pop || i !== hole || !bug) return;
          click();
          navigator.vibrate?.(store.sounds ? 20 : 0);
          score++;
          epitaph.textContent = `${bug[0]}: ${bug[2]}`;
          hole = -1;
          bug = null;
          status.textContent = `Score ${score} · ${left}s left`;
          paint();
        },
      }));
    }
    paint();
    start.addEventListener('click', () => {
      if (pop) return stop();
      score = 0;
      left = 20;
      start.textContent = 'Stop';
      epitaph.textContent = 'Go!';
      status.textContent = `Score 0 · ${left}s left`;
      next();
      pop = setInterval(next, 900);
      clock = setInterval(() => {
        left--;
        status.textContent = `Score ${score} · ${left}s left`;
        if (left <= 0) stop();
      }, 1000);
    });
    cleanups.push(() => { clearInterval(pop); clearInterval(clock); });
    return card('game-bug-whack', 'Bug Whack-a-mole', 'The bugs from the museum, back for one last round.',
      h('div', { class: 'about-row' }, start, status),
      h('div', { class: 'whack-grid' }, holes),
      epitaph);
  };

  const guessRelease = () => {
    const rounds = 5;
    const box = h('div');
    let order;
    let round;
    let correct;
    let feedback = '';
    const reset = () => {
      order = shuffled(quizQuestions()).slice(0, rounds);
      round = 0;
      correct = 0;
      feedback = '';
      render();
    };
    const render = () => {
      const parts = [];
      if (round >= rounds) {
        parts.push(h('p', { text: `You got ${correct} of ${rounds}. ${correct >= 4 ? 'You know this project better than its documentation does.' : 'The release notes are right there, a little further down.'}` }));
        parts.push(h('button', { type: 'button', class: 'secondary small', id: 'guess-commit-restart', text: 'Play again', onclick: reset }));
      } else {
        const [plain] = order[round];
        parts.push(h('p', { class: 'about-sub', text: `Question ${round + 1} of ${rounds}` }));
        parts.push(h('p', { id: 'guess-commit-question', text: `“${plain}”` }));
        parts.push(h('div', { class: 'about-row wrap' }, appAbout.releaseTaglines.map(([version]) =>
          h('button', {
            type: 'button',
            class: 'secondary small',
            id: `guess-commit-${version}`,
            text: `v${version}`,
            onclick: () => {
              const [, answer, tagline] = order[round];
              click();
              if (answer === version) correct++;
              feedback = answer === version ? `Correct: v${answer}. “${tagline}”` : `Nope. That was v${answer}. “${tagline}”`;
              round++;
              if (round >= rounds && correct >= 4) unlock('guessedCommit');
              render();
            },
          }))));
      }
      if (feedback) parts.push(h('p', { 'aria-live': 'polite', text: feedback }));
      box.replaceChildren(...parts);
    };
    reset();
    return card('game-guess-commit', 'Guess the release', 'Real release notes. Which version shipped each one?', box);
  };

  const syncPong = () => {
    const canvas = h('canvas', { class: 'realm-board pong', tabindex: 0, role: 'img', 'aria-label': 'Sync Pong board. Left and right arrow keys move your paddle.' });
    const status = h('p', { 'aria-live': 'polite', text: 'Phone (top) vs Laptop (you, bottom). Keep the note alive.' });
    const best = h('span', { text: `Best rally ${store.pongBest}` });
    const start = h('button', { type: 'button', class: 'small', id: 'sync-pong-start', text: 'Start' });
    const paddle = 0.24;
    const s = { player: 0.5, phone: 0.5, bx: 0.5, by: 0.5, vx: 0, vy: 0, rally: 0, title: appAbout.fakeNoteTitles[0] };
    let timer = null;
    const serve = () => {
      Object.assign(s, {
        bx: 0.5, by: 0.4, vx: (Math.random() < 0.5 ? -1 : 1) * (0.006 + Math.random() * 0.006), vy: 0.012, rally: 0,
        title: appAbout.fakeNoteTitles[Math.floor(Math.random() * appAbout.fakeNoteTitles.length)],
      });
    };
    const draw = () => {
      const g = canvas.getContext('2d');
      if (!g) return;
      const ratio = window.devicePixelRatio || 1;
      const w = canvas.width / ratio;
      const ht = canvas.height / ratio;
      g.setTransform(ratio, 0, 0, ratio, 0, 0);
      g.fillStyle = '#0E171B';
      g.fillRect(0, 0, w, ht);
      g.fillStyle = '#86D7E8';
      g.fillRect(s.phone * w - (w * paddle) / 2, ht * 0.04 - 4, w * paddle, 8);
      g.fillRect(s.player * w - (w * paddle) / 2, ht * 0.96 - 4, w * paddle, 8);
      g.beginPath();
      g.arc(s.bx * w, s.by * ht, 7, 0, Math.PI * 2);
      g.fill();
      g.font = '10px sans-serif';
      g.textAlign = 'left';
      g.fillText(s.title, s.bx * w + 10, s.by * ht - 6);
      g.globalAlpha = 0.6;
      g.fillText('PHONE', 6, ht * 0.12);
      g.fillText('LAPTOP (YOU)', 6, ht * 0.86);
      g.globalAlpha = 1;
    };
    const resize = () => {
      const ratio = window.devicePixelRatio || 1;
      canvas.width = Math.round((canvas.clientWidth || 420) * ratio);
      canvas.height = Math.round(220 * ratio);
      draw();
    };
    const step = () => {
      s.bx += s.vx;
      s.by += s.vy;
      if (s.bx < 0.02 || s.bx > 0.98) s.vx = -s.vx;
      s.phone += Math.max(-0.02, Math.min(0.02, (s.bx - s.phone) * 0.08));
      if (s.by <= 0.06 && s.vy < 0) {
        if (Math.abs(s.bx - s.phone) <= paddle / 2 + 0.02) s.vy = -s.vy;
        else { status.textContent = 'Phone missed. Laptop wins this round. Somehow.'; serve(); }
      }
      if (s.by >= 0.94 && s.vy > 0) {
        if (Math.abs(s.bx - s.player) <= paddle / 2 + 0.02) {
          s.vy = -s.vy * 1.04;
          s.vx += (s.bx - s.player) * 0.04;
          s.rally++;
          if (s.rally > store.pongBest) { store.pongBest = s.rally; saveStore(store); best.textContent = `Best rally ${store.pongBest}`; }
          click();
          status.textContent = `Rally ${s.rally}. “${s.title}” is still in sync.`;
          if (s.rally === 10) unlock('pongPlayer');
        } else {
          status.textContent = 'Verification failed. Retry sync.';
          navigator.vibrate?.(store.sounds ? 30 : 0);
          serve();
        }
      }
      draw();
    };
    const nudge = (delta) => {
      s.player = Math.max(paddle / 2, Math.min(1 - paddle / 2, s.player + delta));
      if (!timer) draw();
    };
    const pause = () => { clearInterval(timer); timer = null; start.textContent = 'Start'; };
    start.addEventListener('click', () => {
      if (timer) return pause();
      serve();
      status.textContent = `Syncing “${s.title}”…`;
      start.textContent = 'Pause';
      canvas.focus();
      timer = setInterval(step, 16);
    });
    canvas.addEventListener('keydown', (event) => {
      if (event.key === 'ArrowLeft') { nudge(-0.06); event.preventDefault(); event.stopPropagation(); }
      if (event.key === 'ArrowRight') { nudge(0.06); event.preventDefault(); event.stopPropagation(); }
    });
    canvas.addEventListener('pointermove', (event) => {
      if (event.pointerType === 'mouse' && event.buttons === 0 && !timer) return;
      const rect = canvas.getBoundingClientRect();
      nudge((event.clientX - rect.left) / rect.width - s.player);
    });
    const observer = new ResizeObserver(resize);
    observer.observe(canvas);
    cleanups.push(() => { pause(); observer.disconnect(); });
    return card('game-sync-pong', 'Sync Pong', 'Move the mouse or drag over the board, or use the left and right arrow keys, to move your paddle.',
      h('div', { class: 'about-row' }, start, best), canvas, status);
  };

  // --- Version history ----------------------------------------------------

  const versionArchive = () => {
    const list = h('div', {});
    const toggleAll = h('button', { type: 'button', class: 'secondary small', id: 'toggle-all-versions' });
    const paint = () => {
      const all = expanded.size === appAbout.majorVersions.length;
      toggleAll.textContent = all ? 'Collapse All' : 'Expand All';
      list.replaceChildren(...appAbout.majorVersions.map((info) => {
        const open = expanded.has(info.version);
        const head = h('button', {
          type: 'button',
          class: 'realm-version-head',
          'aria-expanded': String(open),
          'aria-controls': `version-body-${info.version}`,
          onclick: () => { if (open) expanded.delete(info.version); else expanded.add(info.version); click(); paint(); },
        },
        h('span', { class: 'realm-chip strong', style: `--c:${info.accent}`, text: info.version }),
        h('span', { class: 'realm-version-text' }, h('strong', { text: info.title }), h('span', { class: 'about-mono', style: `color:${info.accent}`, text: info.tagline })),
        h('span', { 'aria-hidden': 'true', text: open ? '▴' : '▾' }));
        return h('div', { class: `realm-version${open ? ' open' : ''}`, id: `version-dropdown-${info.version}`, style: `--c:${info.accent}` },
          head,
          open ? h('div', { class: 'realm-version-body', id: `version-body-${info.version}` },
            info.items.map(([label, text]) => h('p', {}, h('strong', { class: 'about-mono', style: `color:${info.accent}`, text: `${label}: ` }), text))) : null);
      }));
    };
    toggleAll.addEventListener('click', () => {
      if (expanded.size === appAbout.majorVersions.length) expanded.clear();
      else expanded = new Set(appAbout.majorVersions.map((v) => v.version));
      paint();
    });
    paint();
    const newest = appAbout.majorVersions[0]?.version ?? 'v16';
    return h('section', { class: `about-card${chaos ? ' chaos-border' : ''}`, id: 'about-versions', 'aria-labelledby': 'versions-title' },
      h('div', { class: 'about-row spread' },
        h('div', {}, eyebrow('// MAJOR_VERSIONS_ONLY', '#86D7E8'), h('h3', { id: 'versions-title', text: `Version History (${newest} → v0)` })),
        toggleAll),
      list);
  };

  const contract = () => {
    const box = h('div');
    const signed = () => h('p', { text: 'Contract signed. Your kidneys thank you.' });
    box.append(store.agreed
      ? signed()
      : h('button', {
        type: 'button',
        class: 'small',
        id: 'about-contract-agree',
        text: 'I agree',
        onclick: () => { click(); store.agreed = true; saveStore(store); unlock('drankWater'); box.replaceChildren(signed()); },
      }));
    return card('about-contract', 'The fine print', 'By scrolling this far you agree to drink a glass of water.', box);
  };

  const carnival = (now) => isPactBirthday(now)
    ? h('section', { class: 'about-card carnival', id: 'about-carnival' },
      h('p', { text: pactAge(now) <= 0
        ? 'Bug carnival! Today PACT got its very first commit. Every bug in the museum says hello.'
        : `Bug carnival! PACT turns ${pactAge(now)} today. Every bug in the museum gets a party hat.` }))
    : null;

  // --- Secret rooms -------------------------------------------------------

  const room = (inner) => {
    let doorTaps = 0;
    const lines = store.serious
      ? ['This screen lists a few facts about how PACT is built.', 'Notes are stored in SQLite on each device.', 'Devices sync directly over Wi-Fi after you compare a safety code.', 'PACT Web gets only the notes you approve, end-to-end encrypted.']
      : ['You tapped a logo seven times. We are a little worried, but mostly flattered.', 'Classified fact: every change here gets a CHG number and a test log entry. Even this room.', 'Rejected feature ideas: blockchain notes, auto-generated grocery lists, a second committee.', 'Lines of this page written after midnight: most. Lines reviewed by a linter: hopefully all.', 'Fake data only. Your real notes are not in this room. They are not even nearby.'];
    const back = h('button', { type: 'button', class: 'small', id: 'secret-room-leave', text: store.serious ? 'Back' : 'Leave quietly', onclick: () => { view = 'main'; render(); } });
    if (inner) {
      return h('section', { class: 'about-card realm-room', id: 'inner-room' },
        h('h3', { text: store.serious ? 'Inner room' : 'A smaller room' }),
        h('p', { class: 'about-big', text: store.serious ? 'There is nothing else here.' : 'Okay, there’s nothing here. You win.' }),
        back);
    }
    return h('section', { class: 'about-card realm-room', id: 'secret-room' },
      h('h3', { text: store.serious ? 'Behind the scenes' : 'The room behind the mark' }),
      h('button', {
        type: 'button',
        class: 'about-door secondary',
        id: 'secret-room-door',
        'aria-label': 'Door',
        text: '🚪',
        onclick: () => {
          doorTaps++;
          click();
          if (doorTaps < 7) return;
          unlock('foundInnerRoom');
          view = 'inner';
          render();
        },
      }),
      lines.map((text) => h('p', { text })),
      back);
  };

  // --- Page ---------------------------------------------------------------

  const render = () => {
    stopAll();
    achievementsBox = null;
    dialog.classList.toggle('retro', retro && !store.serious);
    body.classList.toggle('chaos', chaos && !reducedMotion());
    const toastRegion = h('p', { id: 'about-toast', class: 'about-toast', role: 'status', 'aria-live': 'polite', hidden: true });
    const banner = h('p', { id: 'realm-achievement', class: 'realm-achievement', role: 'status', hidden: true });
    const narratorLine = h('p', { id: 'about-narrator', class: 'realm-narrator', 'aria-hidden': 'true', hidden: !narrator || store.serious, text: narrator ? `🎙 ${narrator}` : '' });
    const page = h('div', { class: 'realm-page' });
    if (view !== 'main') {
      page.append(room(view === 'inner'));
      body.replaceChildren(topBar(), page, toastRegion);
      return;
    }
    const fun = !store.serious;
    const now = new Date();
    page.append(...[
      seriousSwitch(),
      fun ? narratorLine : null,
      fun ? carnival(now) : null,
      fun ? chaosBanner() : null,
      cyberHeader(),
      fun ? truthBanner() : null,
      fun ? banner : null,
      fun ? h('div', { class: 'realm-grid' }, dossier(), whatsapp()) : null,
      intro(),
      browserNumbers(),
      achievementsCard(),
      museum(),
      releases(),
      committeeCard(),
      issues(),
      fun ? sponsor() : null,
      fun ? chatCard() : null,
      howMade(),
      fun ? soundSwitch() : null,
      fun ? arcade() : null,
      fun ? bugWhack() : null,
      fun ? guessRelease() : null,
      fun ? syncPong() : null,
      fun ? versionArchive() : null,
      fun ? h('p', { class: 'about-mono dim center', text: 'End of About Realm. Now go write an actual note before your brain drops it.' }) : null,
      fun ? contract() : null,
      store.serious ? h('p', { class: 'about-sub center', text: '© 2026 Suvra Sandeep Dwibedy · suvra.stg@gmail.com' }) : null,
    ].filter(Boolean));
    body.replaceChildren(topBar(), page, toastRegion);
  };

  /** Updates the dwell counter in place, without rebuilding the games. */
  const tickDwell = () => {
    dwell++;
    const counter = document.getElementById('about-dwell');
    const roast = document.getElementById('about-dwell-roast');
    if (counter) counter.textContent = `DWELL: ${String(dwell).padStart(2, '0')}s`;
    if (roast) roast.textContent = dwellRoast(dwell);
    if (dwell === 180) {
      say('I’ve been up since the last build. Give me a second.');
      if (!store.serious && !reducedMotion()) body.classList.add('tired');
    }
  };

  // Konami code from keys, or swipes and taps on the page.
  dialog.addEventListener('keydown', (event) => {
    if (store.serious) return;
    const token = KonamiTracker.keyToken(event.key);
    if (token && konami.add(token)) toggleRetro();
  });
  let down = null;
  dialog.addEventListener('pointerdown', (event) => { down = [event.clientX, event.clientY, performance.now()]; });
  dialog.addEventListener('pointerup', (event) => {
    if (!down || store.serious || event.target.closest?.('canvas, button, input, label, a')) { down = null; return; }
    const token = KonamiTracker.gestureToken(event.clientX - down[0], event.clientY - down[1], performance.now() - down[2]);
    down = null;
    if (token && konami.add(token)) toggleRetro();
  });
  function toggleRetro() {
    retro = !retro;
    click();
    dialog.classList.toggle('retro', retro);
    if (retro) {
      unlock('konami');
      toast('Konami code accepted. Welcome to 1986. Enter it again to leave.');
    } else {
      toast('Back to the present. Your notes never left.');
    }
  }

  // Speed-reading narrator.
  let lastTop = 0;
  dialog.addEventListener('scroll', () => {
    if (Math.abs(dialog.scrollTop - lastTop) > 90) say('Speed-reading the About page. Bold.');
    lastTop = dialog.scrollTop;
  }, { passive: true });

  // Rotating the phone gets a remark, as in the app.
  const landscape = window.matchMedia?.('(orientation: landscape)');
  landscape?.addEventListener?.('change', (event) => {
    if (!dialog.open) return;
    say(event.matches ? 'Ah, landscape. A person of culture.' : 'Portrait again. Back to business.');
  });

  dialog.addEventListener('close', () => {
    stopAll();
    clearInterval(dwellTimer);
    clearTimeout(bannerTimer);
    body.classList.remove('chaos', 'flipped', 'tired');
    view = 'main';
    chaos = false;
    document.body.classList.remove('about-open');
  });
  openers.forEach((opener) => opener.addEventListener('click', () => {
    const today = new Date().toISOString().slice(0, 10);
    store.visitsToday = store.visitDay === today ? store.visitsToday + 1 : 1;
    store.visitDay = today;
    store.visits++;
    saveStore(store);
    unlock('openedAbout');
    presses = 0;
    coreTaps = 0;
    chaos = false;
    truthLog = false;
    narrator = null;
    dwell = 0;
    view = 'main';
    if (store.visitsToday >= 2 && !store.serious) {
      narrator = store.visitsToday === 2
        ? 'Back already? We should talk.'
        : `Visit number ${store.visitsToday} today. The About page is flattered and slightly concerned.`;
    }
    render();
    if (typeof dialog.showModal === 'function') dialog.showModal();
    else dialog.setAttribute('open', '');
    document.body.classList.add('about-open');
    dialog.scrollTop = 0;
    lastTop = 0;
    clearInterval(dwellTimer);
    dwellTimer = setInterval(tickDwell, 1000);
    document.getElementById('about-close')?.focus();
  }));
}

if (typeof document !== 'undefined' && typeof window !== 'undefined') {
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', initAbout);
  else initAbout();
}
