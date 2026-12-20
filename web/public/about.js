// PACT Web About: the same jokes, games and secrets as the app's About page.
// Everything here is static or fake. Real synced notes are only counted, never
// read, and nothing on this page is sent anywhere.

export const appVersion = '16.4.0';
export const lastChange = 'CHG-0125';

export const fakeNoteTitles = [
  'Groceries (fake)',
  'Totally real plan',
  'Ideas at 3 AM',
  'Wi-Fi password (not really)',
  'Birthday list',
  'Meeting notes nobody read',
  'Recipe: toast',
  'Things to sync',
];

// [name, when, epitaph, plain]
export const deadBugs = [
  ['Scan document', 'v16.2, 2026', 'Failed every time. Cause of death: a catch block that said the same thing to everyone.', 'The document scanner failed and its error hid the cause. It was removed in v16.3.'],
  ['The invisible Camera button', 'v16.0.1, 2026', 'Lived in a layout the app never showed. Very private. Too private.', 'The Camera button was only in a layout the app did not use. Fixed in v16.2.'],
  ['Photos that were never in Photos', 'v16.2, 2026', 'Only counted photos that came with a note attached. Loners were ignored.', 'The Photos view only listed notes with attached photos. Fixed in v16.3.'],
  ['Empty Bin (photos edition)', 'v16.2, 2026', 'Emptied the notes, kept the photos. Selective hearing.', 'Empty Bin removed notes but left photos. Fixed in v16.3.'],
  ['The 100-photo ceiling', 'v16.2, 2026', 'Photo 101 waited outside forever. Nobody told it why.', 'The photo list stopped at 100 items. Fixed in v16.3.'],
  ['R8 vs optional OCR scripts', 'v16.0.1, 2026', 'Release build died looking for Korean it was never asked to read.', 'The Android release build failed on missing optional text-recognition classes. Fixed with shrinker rules.'],
  ['Lint crash on Java 17', 'v16.0.1, 2026', 'Tripped over List.removeLast() and took the whole build with it.', 'A build-tool lint step crashed on Java 17. Fixed by updating the Android Gradle plugin.'],
];

// [version, tagline, plain]
export const releaseTaglines = [
  ['16.3', 'The one where photos got names, and a bouncer.', 'Photos become notes with unique names, editing tools, PDF export and backup.'],
  ['16.2', 'The Camera button finally left the witness protection program.', 'Camera, file and scan buttons in the real app shell.'],
  ['16.1', 'We spelled out our own name. Took a while.', 'Full product name in About and Settings.'],
  ['16.0.1', 'A patch release that exists because a build tool had feelings.', 'Release build fixes for the Android shrinker and lint.'],
  ['16.0', 'Everything folds now. Folders, topics, our patience.', 'Collapsed folders, topics and spaces; Android camera capture.'],
  ['15.6', 'Pairing got a tour guide and a six-character code.', 'Easier pairing, first-run tour and Help.'],
];

// [name, joke, plain]
export const committee = [
  ['Suvra the product owner', 'Writes the wish list. Then adds three more wishes.', 'Product owner.'],
  ['Suvra the developer', 'Writes the code, the tests and the excuses. Has opinions about checksums.', 'Developer: app, sync, releases and signing.'],
  ['Suvra the tester', 'The only member who can actually hold a phone.', 'Tester on Android, Windows and PACT Web.'],
  ['Suvra at 2 AM', 'Responsible for the DO NOT PRESS button. Denies everything.', 'Late-night maintainer.'],
];

export const hotTakes = {
  'Suvra the product owner': '“If it is not in the change log, it did not happen.”',
  'Suvra the developer': '“Checksums are a love language.”',
  'Suvra the tester': '“Every catch block deserves its own error message.”',
  'Suvra at 2 AM': '“Gravity is just a default setting.”',
};

// [joke, plain]
export const knownIssues = [
  ['PACT Web forgets everything when the tab closes. On purpose. It is a feature with commitment issues.', 'PACT Web keeps notes only in this tab until you disconnect or the session expires.'],
  ['Photos never come to the browser. They are shy.', 'Photo files are never sent to PACT Web.'],
  ['The Recycle Bin and Private Folders stay home. They are introverts.', 'The Recycle Bin and locked Private Folders are never sent to PACT Web.'],
  ['Windows is unsigned. SmartScreen has opinions.', 'The Windows app is not signed, so Windows may warn before opening it.'],
  ['v16.4 has not been on a real phone. It is an optimist.', 'This version has not passed physical device tests.'],
];

export const excuses = [
  'No, I didn’t ignore your ping. I was hunting a semicolon for 4 hours.',
  'Why rent a cloud server just to store 3 grocery items?',
  'My code doesn’t fail; it performs unexpected feature discoveries.',
  'Hot reload fixed it, please never ask me why.',
  'Today’s forecast: 100% chance of blaming cache invalidation.',
  'Every “quick 5-minute fix” is a trap laid by future regret.',
  'If SQLite can’t save it, honestly it wasn’t meant to survive.',
  'I wrote tests so my future self stops yelling at my past self.',
  'Wi-Fi works great until two devices actually try to talk to each other.',
  'Real engineers read the error log before rebooting twice.',
  'Don’t touch that cable, localhost is currently emotionally fragile.',
  'Not procrastinating. Just waiting for Gradle to finish indexing reality.',
  'Naming variables is 60% of software work; crying is the other 40%.',
  'The deadline is close enough that bugs are now reclassified as lore.',
  'This browser tab has more encryption than my diary.',
];

export const sponsorAds = [
  'Tired of losing photos? Try the Recycle Bin. Your chosen number of days, no subscription.',
  'Feeling disorganized? Folders. Now with unique topic names. Order is sexy.',
  'Lost in your own notes? Search finds words inside photos too. Results may vary with handwriting.',
  'Two devices, one Wi-Fi, zero cloud bills. Restrictions: a safety code. Worth it.',
  'Want your notes in a browser for exactly one tab? PACT Web. Commitment-free.',
  'Too many jokes on this page? Serious mode. One switch. Total silence.',
];

export const chat = [
  ['Suvra (product owner)', 'The web About page needs to be as fun as the app.'],
  ['Suvra (developer)', 'The web has no database. It has a tab. The tab has feelings.'],
  ['Suvra (tester)', 'Does Sync Pong work with arrow keys?'],
  ['Suvra at 2 AM', 'It works with arrow keys, swipes and hope.'],
  ['Suvra (product owner)', 'Can it ship before the competition?'],
  ['Suvra (developer)', 'It can ship before the tests run. Whether it should is a different meeting.'],
  ['Suvra (tester)', 'Logged it. Test result: Not run. Honesty: Pass.'],
];

export const madeUpFacts = [
  '17 meetings were held about the DO NOT PRESS button. 0 were necessary.',
  'Coffee consumed: unmeasured, because PACT does not track you either.',
  'Times someone said "it works on my machine": classified.',
];

export const achievements = {
  secretRoom: ['Curious tapper', 'Tapped the mark seven times.'],
  innerRoom: ['Room inside a room', 'Found the smaller room.'],
  whackChampion: ['Bug exterminator', 'Squashed 10 bugs in one round.'],
  guessedRelease: ['Release historian', 'Matched 4 of 5 changes to a release.'],
  pongPlayer: ['Sync rally', 'Kept a note in sync for 10 hits.'],
  snakeSnack: ['Note muncher', 'Fed 10 fake notes to the snake.'],
  konami: ['Old school', 'Entered the Konami code.'],
  pressedTooMuch: ['Button rebel', 'Pressed DO NOT PRESS ten times.'],
  drankWater: ['Hydrated', 'Signed the footer contract.'],
  seriousVisitor: ['All business', 'Turned on Serious mode.'],
};

/** Escalating replies for the DO NOT PRESS button. */
export function pressMessage(count) {
  if (count <= 0) return 'Please do not press this button.';
  const replies = [
    'You pressed it. Nothing happened. Happy now?',
    'Again? The button is filing a complaint.',
    'Three times. HR has been notified. PACT has no HR.',
    'This is not a sync button. It syncs nothing. Not even feelings.',
    'The button is now asking for a raise.',
    'Okay, the button is crying a little.',
    'Seven. That is the secret number, but this is the wrong place.',
    'The bugs in the museum are watching you.',
    'One more and something will happen. Probably.',
    'Fine. You win a medal. Please stop now.',
  ];
  if (count <= replies.length) return replies[count - 1];
  return `${count} presses. The button has accepted its fate.`;
}

/** Quiz rounds built from the real release notes: [plain, version, tagline]. */
export function quizQuestions() {
  return releaseTaglines.map(([version, tagline, plain]) => [plain, version, tagline]);
}

export function shuffled(list, random = Math.random) {
  const copy = [...list];
  for (let i = copy.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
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

const opposite = { U: 'D', D: 'U', L: 'R', R: 'L' };
const moves = { U: [0, -1], D: [0, 1], L: [-1, 0], R: [1, 0] };

/** Starts a Snake round on a square grid. */
export function snakeStart(size = 14, random = Math.random) {
  const mid = Math.floor(size / 2);
  const state = {
    size,
    body: [[mid, mid], [mid - 1, mid], [mid - 2, mid]],
    dir: 'R',
    food: null,
    title: fakeNoteTitles[0],
    eaten: 0,
    over: false,
  };
  placeFood(state, random);
  return state;
}

function placeFood(state, random) {
  const free = [];
  for (let x = 0; x < state.size; x++) {
    for (let y = 0; y < state.size; y++) {
      if (!state.body.some(([bx, by]) => bx === x && by === y)) free.push([x, y]);
    }
  }
  state.food = free.length ? free[Math.floor(random() * free.length)] : null;
  state.title = fakeNoteTitles[Math.floor(random() * fakeNoteTitles.length)];
}

/** Moves the snake one cell. A reverse turn is ignored. Walls and the tail end the round. */
export function snakeStep(state, wanted, random = Math.random) {
  if (state.over) return state;
  if (wanted && wanted !== opposite[state.dir]) state.dir = wanted;
  const [dx, dy] = moves[state.dir];
  const [hx, hy] = state.body[0];
  const next = [hx + dx, hy + dy];
  const eats = state.food && next[0] === state.food[0] && next[1] === state.food[1];
  const body = eats ? state.body : state.body.slice(0, -1);
  const hitsWall = next[0] < 0 || next[1] < 0 || next[0] >= state.size || next[1] >= state.size;
  const hitsSelf = body.some(([x, y]) => x === next[0] && y === next[1]);
  if (hitsWall || hitsSelf) {
    state.over = true;
    return state;
  }
  state.body = [next, ...body];
  if (eats) {
    state.eaten++;
    placeFood(state, random);
  }
  return state;
}

export function isPactBirthday(now) {
  return now.getMonth() === 10 && now.getDate() === 24;
}

export function pactAge(now) {
  return now.getFullYear() - 2026;
}

// ---------------------------------------------------------------------------
// Browser-only page code

const storeKey = 'pact-web-about-v1';

function loadStore() {
  try {
    const value = JSON.parse(localStorage.getItem(storeKey) ?? '{}');
    return {
      unlocked: Array.isArray(value.unlocked) ? value.unlocked.filter((id) => id in achievements) : [],
      serious: value.serious === true,
      sounds: value.sounds === true,
      visits: Number.isInteger(value.visits) ? value.visits : 0,
    };
  } catch {
    return { unlocked: [], serious: false, sounds: false, visits: 0 };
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
    else if (key.startsWith('on')) node.addEventListener(key.slice(2), value);
    else node.setAttribute(key, value === true ? '' : String(value));
  }
  for (const child of children.flat()) {
    if (child === null || child === undefined || child === false) continue;
    node.append(typeof child === 'string' ? document.createTextNode(child) : child);
  }
  return node;
}

function initAbout() {
  const dialog = document.getElementById('about-dialog');
  const body = document.getElementById('about-body');
  const openers = document.querySelectorAll('[data-open-about]');
  if (!dialog || !body) return;

  const store = loadStore();
  const reducedMotion = () => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false;
  const cleanups = [];
  let presses = 0;
  let markTaps = 0;
  let view = 'main';
  let retro = false;
  const konami = new KonamiTracker();
  let audio = null;

  const toast = (text) => {
    const region = document.getElementById('about-toast');
    if (!region) return;
    region.textContent = text;
    region.hidden = false;
    clearTimeout(region.hideTimer);
    region.hideTimer = setTimeout(() => { region.hidden = true; }, 3500);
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
    if (!store.serious) toast(`Achievement unlocked: ${achievements[id][0]}`);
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

  const stopAll = () => {
    while (cleanups.length) cleanups.pop()();
  };

  // --- Games -------------------------------------------------------------

  const bugWhack = () => {
    let hole = -1;
    let bug = null;
    let score = 0;
    let left = 0;
    let pop = null;
    let clock = null;
    const status = h('span', { 'aria-live': 'polite', text: 'Score 0' });
    const epitaph = h('p', { class: 'about-sub', text: 'Real bugs from PACT history. Squash them again.' });
    const start = h('button', { type: 'button', class: 'small', text: 'Start round' });
    const holes = [];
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
    const paint = () => holes.forEach((button, i) => {
      const live = i === hole && bug;
      button.textContent = live ? '🐞' : '·';
      button.setAttribute('aria-label', live ? `Bug ${bug[0]} in hole ${i + 1}. Press to squash.` : `Empty hole ${i + 1}`);
    });
    const next = () => {
      let n = Math.floor(Math.random() * 9);
      if (n === hole) n = (n + 1) % 9;
      hole = n;
      bug = deadBugs[Math.floor(Math.random() * deadBugs.length)];
      paint();
    };
    for (let i = 0; i < 9; i++) {
      holes.push(h('button', {
        type: 'button',
        class: 'whack-hole secondary',
        onclick: () => {
          if (!pop || i !== hole || !bug) return;
          click();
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
        parts.push(h('button', { type: 'button', class: 'secondary small', text: 'Play again', onclick: reset }));
      } else {
        const [plain] = order[round];
        parts.push(h('p', { class: 'about-sub', text: `Question ${round + 1} of ${rounds}` }));
        parts.push(h('p', { text: `“${plain}”` }));
        parts.push(h('div', { class: 'about-row wrap' }, releaseTaglines.map(([version]) =>
          h('button', {
            type: 'button',
            class: 'secondary small',
            text: `v${version}`,
            onclick: () => {
              const [, answer, tagline] = order[round];
              click();
              if (answer === version) correct++;
              feedback = answer === version ? `Correct: v${answer}. “${tagline}”` : `Nope. That was v${answer}. “${tagline}”`;
              round++;
              if (round >= rounds && correct >= 4) unlock('guessedRelease');
              render();
            },
          }))));
      }
      if (feedback) parts.push(h('p', { 'aria-live': 'polite', text: feedback }));
      box.replaceChildren(...parts);
    };
    reset();
    return card('game-guess-release', 'Guess the release', 'Real release notes. Which version shipped each one?', box);
  };

  const syncPong = () => {
    const canvas = h('canvas', { width: 420, height: 220, class: 'about-canvas', tabindex: 0, role: 'img', 'aria-label': 'Sync Pong board' });
    const status = h('p', { 'aria-live': 'polite', text: 'Phone (top) vs Laptop (you, bottom). Keep the note alive.' });
    const best = h('span', { text: 'Best rally 0' });
    const start = h('button', { type: 'button', class: 'small', text: 'Start' });
    const paddle = 0.24;
    let s = null;
    let frame = 0;
    let top = 0;
    const serve = () => {
      Object.assign(s, {
        bx: 0.5, by: 0.4, vx: (Math.random() < 0.5 ? -1 : 1) * (0.006 + Math.random() * 0.006), vy: 0.012, rally: 0,
        title: fakeNoteTitles[Math.floor(Math.random() * fakeNoteTitles.length)],
      });
    };
    const draw = () => {
      const g = canvas.getContext('2d');
      if (!g) return;
      const { width: w, height: ht } = canvas;
      const style = getComputedStyle(canvas);
      g.fillStyle = style.getPropertyValue('--pong-bg') || '#0e171b';
      g.fillRect(0, 0, w, ht);
      g.fillStyle = style.getPropertyValue('--pong-fg') || '#86d7e8';
      const state = s ?? { player: 0.5, phone: 0.5, bx: 0.5, by: 0.5, title: '' };
      g.fillRect(state.phone * w - (w * paddle) / 2, ht * 0.04 - 4, w * paddle, 8);
      g.fillRect(state.player * w - (w * paddle) / 2, ht * 0.96 - 4, w * paddle, 8);
      g.beginPath();
      g.arc(state.bx * w, state.by * ht, 7, 0, Math.PI * 2);
      g.fill();
      g.font = '10px sans-serif';
      g.fillText(state.title, state.bx * w + 10, state.by * ht - 6);
      g.globalAlpha = 0.6;
      g.fillText('PHONE', 6, ht * 0.12);
      g.fillText('LAPTOP (YOU)', 6, ht * 0.86);
      g.globalAlpha = 1;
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
          if (s.rally > top) { top = s.rally; best.textContent = `Best rally ${top}`; }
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
      frame = requestAnimationFrame(step);
    };
    const nudge = (delta) => {
      s ??= { player: 0.5, phone: 0.5, bx: 0.5, by: 0.5, title: '' };
      s.player = Math.max(paddle / 2, Math.min(1 - paddle / 2, s.player + delta));
      if (!frame) draw();
    };
    const pause = () => { cancelAnimationFrame(frame); frame = 0; start.textContent = 'Start'; };
    start.addEventListener('click', () => {
      if (frame) return pause();
      s ??= { player: 0.5, phone: 0.5 };
      serve();
      status.textContent = `Syncing “${s.title}”…`;
      start.textContent = 'Pause';
      canvas.focus();
      frame = requestAnimationFrame(step);
    });
    canvas.addEventListener('keydown', (event) => {
      if (event.key === 'ArrowLeft') { nudge(-0.06); event.preventDefault(); event.stopPropagation(); }
      if (event.key === 'ArrowRight') { nudge(0.06); event.preventDefault(); event.stopPropagation(); }
    });
    canvas.addEventListener('pointermove', (event) => {
      if (event.pointerType === 'mouse' && event.buttons === 0 && !frame) return;
      const rect = canvas.getBoundingClientRect();
      nudge((event.clientX - rect.left) / rect.width - (s?.player ?? 0.5));
    });
    cleanups.push(pause);
    queueMicrotask(draw);
    return card('game-sync-pong', 'Sync Pong', 'Move the mouse or drag over the board, or use the left and right arrow keys.',
      h('div', { class: 'about-row' }, start, best), canvas, status);
  };

  const snake = () => {
    const size = 14;
    const canvas = h('canvas', { width: 280, height: 280, class: 'about-canvas square', tabindex: 0, role: 'img', 'aria-label': 'Snake board' });
    const status = h('p', { 'aria-live': 'polite', text: 'The snake only eats fake notes. Your real notes are safe.' });
    const start = h('button', { type: 'button', class: 'small', text: 'Start' });
    let s = snakeStart(size);
    let timer = null;
    let wanted = null;
    let touch = null;
    const draw = () => {
      const g = canvas.getContext('2d');
      if (!g) return;
      const cell = canvas.width / size;
      const style = getComputedStyle(canvas);
      g.fillStyle = style.getPropertyValue('--pong-bg') || '#0e171b';
      g.fillRect(0, 0, canvas.width, canvas.height);
      g.fillStyle = '#f8d88d';
      if (s.food) g.fillRect(s.food[0] * cell + 3, s.food[1] * cell + 3, cell - 6, cell - 6);
      g.fillStyle = style.getPropertyValue('--pong-fg') || '#86d7e8';
      for (const [x, y] of s.body) g.fillRect(x * cell + 1, y * cell + 1, cell - 2, cell - 2);
    };
    const stop = () => { clearInterval(timer); timer = null; start.textContent = 'Start'; };
    const tick = () => {
      const before = s.eaten;
      const title = s.title;
      snakeStep(s, wanted);
      wanted = null;
      if (s.eaten > before) {
        click();
        status.textContent = `Ate “${title}”. ${s.eaten} fake notes eaten.`;
        if (s.eaten === 10) unlock('snakeSnack');
      }
      if (s.over) {
        stop();
        status.textContent = `Game over after ${s.eaten} notes. The snake is now in the Recycle Bin for 30 days.`;
      }
      draw();
    };
    const turn = (dir) => { wanted = dir; };
    start.addEventListener('click', () => {
      if (timer) return stop();
      if (s.over || s.eaten === 0) s = snakeStart(size);
      status.textContent = `Next snack: “${s.title}”.`;
      start.textContent = 'Pause';
      canvas.focus();
      timer = setInterval(tick, reducedMotion() ? 260 : 160);
    });
    canvas.addEventListener('keydown', (event) => {
      const token = KonamiTracker.keyToken(event.key);
      if (token && token in moves) { turn(token); event.preventDefault(); event.stopPropagation(); }
    });
    canvas.addEventListener('pointerdown', (event) => { touch = [event.clientX, event.clientY]; });
    canvas.addEventListener('pointerup', (event) => {
      if (!touch) return;
      const dx = event.clientX - touch[0];
      const dy = event.clientY - touch[1];
      touch = null;
      if (Math.hypot(dx, dy) < 20) return;
      turn(Math.abs(dx) > Math.abs(dy) ? (dx > 0 ? 'R' : 'L') : (dy > 0 ? 'D' : 'U'));
    });
    const pad = h('div', { class: 'about-row wrap' },
      [['U', 'Up'], ['L', 'Left'], ['R', 'Right'], ['D', 'Down']].map(([dir, label]) =>
        h('button', { type: 'button', class: 'secondary small', text: label, onclick: () => turn(dir) })));
    cleanups.push(stop);
    queueMicrotask(draw);
    return card('game-snake', 'Snake eats notes', 'Arrow keys, swipe on the board, or the buttons. Fake notes only.',
      h('div', { class: 'about-row' }, start), canvas, pad, status);
  };

  // --- Page sections ------------------------------------------------------

  const header = () => {
    const mark = h('button', {
      type: 'button',
      class: 'about-mark',
      'aria-label': 'PACT mark',
      onclick: () => {
        markTaps++;
        if (markTaps < 7) return;
        markTaps = 0;
        unlock('secretRoom');
        view = 'secret';
        render();
      },
    });
    const serious = h('label', { class: 'toggle-inline' },
      h('input', {
        type: 'checkbox',
        id: 'about-serious',
        checked: store.serious,
        onchange: (event) => {
          store.serious = event.target.checked;
          saveStore(store);
          if (store.serious) unlock('seriousVisitor');
          render();
        },
      }),
      h('span', { text: 'Serious mode' }));
    const sounds = h('label', { class: 'toggle-inline' },
      h('input', {
        type: 'checkbox',
        id: 'about-sounds',
        checked: store.sounds,
        onchange: (event) => { store.sounds = event.target.checked; saveStore(store); click(); },
      }),
      h('span', { text: 'Sounds and buzz' }));
    return h('div', { class: 'about-head' },
      mark,
      h('div', {},
        h('h2', { id: 'about-title', text: 'About PACT Web' }),
        h('p', { class: 'about-sub', text: store.serious
          ? `Version ${appVersion}. Personal Archive & Collaboration Tool, in your browser for one tab.`
          : `Version ${appVersion}. Your notes, in a browser tab, for exactly as long as you want. Then poof.` })),
      h('div', { class: 'about-row wrap' }, serious, sounds));
  };

  const narrator = () => {
    const text = h('p', { class: 'about-mono', 'aria-live': 'polite', text: excuses[Math.floor(Math.random() * excuses.length)] });
    return card('about-narrator', 'Developer status', 'A random honest excuse from the person who built this.',
      text,
      h('button', {
        type: 'button',
        class: 'secondary small',
        text: 'New excuse',
        onclick: () => { click(); text.textContent = excuses[Math.floor(Math.random() * excuses.length)]; },
      }));
  };

  const doNotPress = () => {
    const reply = h('p', { 'aria-live': 'polite', text: pressMessage(presses) });
    const button = h('button', {
      type: 'button',
      class: 'danger do-not-press',
      id: 'do-not-press-btn',
      text: 'DO NOT PRESS',
      onclick: () => {
        presses++;
        click();
        reply.textContent = pressMessage(presses);
        if (!reducedMotion() && presses >= 5) {
          dialog.classList.remove('shake');
          void dialog.offsetWidth;
          dialog.classList.add('shake');
        }
        if (presses === 10) unlock('pressedTooMuch');
      },
    });
    return card('about-do-not-press', 'The button', null, button, reply);
  };

  const stats = () => {
    const synced = document.querySelectorAll('#notes-list .note-card').length;
    const unlocked = store.unlocked.length;
    const total = Object.keys(achievements).length;
    return card('about-stats', store.serious ? 'This browser' : 'Stats', null,
      h('p', { text: store.serious
        ? `${synced} synced notes in this tab. About opened ${store.visits} time${store.visits === 1 ? '' : 's'} in this browser.`
        : `This tab holds ${synced} synced notes. They leave the moment you disconnect, like guests who read the room. You opened this page ${store.visits} time${store.visits === 1 ? '' : 's'}. We don’t judge. We count.` }),
      h('p', { class: 'about-sub', text: 'Counted in this browser just now. Nothing is sent anywhere.' }),
      h('h4', { text: store.serious ? `Achievements (${unlocked} of ${total})` : `Achievements (${unlocked}/${total}, nobody is watching)` }),
      h('div', { class: 'about-chips' }, Object.entries(achievements).map(([id, [title, detail]]) => {
        const got = store.unlocked.includes(id);
        return h('span', { class: `about-chip${got ? ' got' : ''}`, title: got ? detail : 'Not unlocked yet', text: `${got ? '🏆' : '🔒'} ${got || store.serious ? title : '???'}` });
      })),
      h('p', { class: 'about-sub', text: 'Saved only in this browser’s storage.' }));
  };

  const museum = () => card('about-dead-bugs', store.serious ? 'Fixed bugs' : 'Museum of dead bugs', null,
    deadBugs.map(([name, when, epitaph, plain]) => line(`${name}, ${when}.`, epitaph, plain)));

  const releases = () => card('about-release-notes', store.serious ? 'Release notes' : 'Release notes by someone who has seen things', null,
    releaseTaglines.map(([version, tagline, plain]) => line(`${version}:`, tagline, plain)));

  const committeeCard = () => {
    const members = committee.map(([name, joke, plain]) => {
      if (store.serious) return line(`${name}:`, joke, plain);
      let hold = null;
      let held = false;
      const show = () => toast(`${name}: ${hotTakes[name] ?? '“No comment.”'}`);
      const button = h('button', {
        type: 'button',
        class: 'about-member',
        title: 'Hold, right-click or press Enter for a hot take',
        'aria-label': `${name}: ${plain} Press for a hot take.`,
        onclick: () => { if (!held) show(); held = false; },
        oncontextmenu: (event) => { event.preventDefault(); show(); },
        onpointerdown: () => { held = false; hold = setTimeout(() => { held = true; show(); }, 550); },
        onpointerup: () => clearTimeout(hold),
        onpointerleave: () => clearTimeout(hold),
      }, h('strong', { text: `${name}:` }), ` ${joke}`);
      return button;
    });
    return card('about-committee', store.serious ? 'Who builds PACT' : 'Meet the committee',
      store.serious
        ? 'PACT is designed, built and tested by Suvra Sandeep Dwibedy.'
        : 'The committee has four members. They are all the same person. Meetings are very short.',
      members);
  };

  const chatCard = () => card('about-committee-chat', '#pact-committee', 'Dramatization. One person, four hats, zero meetings.',
    h('div', { 'aria-hidden': 'true' }, chat.map(([who, text]) => h('p', { class: 'about-line' }, h('strong', { text: `${who}: ` }), text))),
    h('span', { class: 'sr-only', text: 'A made-up chat between the four hats of the developer.' }));

  const sponsor = () => {
    let index = 0;
    const text = h('p', { 'aria-live': 'polite', text: sponsorAds[0] });
    const next = () => { index = (index + 1) % sponsorAds.length; text.textContent = sponsorAds[index]; };
    if (!reducedMotion()) {
      const timer = setInterval(next, 8000);
      cleanups.push(() => clearInterval(timer));
    }
    return h('section', { class: 'about-card sponsor', id: 'about-sponsor', 'aria-label': 'Sponsored by nobody' },
      h('p', { class: 'about-eyebrow', text: 'SPONSORED BY NOBODY' }),
      text,
      h('button', { type: 'button', class: 'secondary small', text: 'Another ad', onclick: next }),
      h('p', { class: 'about-sub', text: 'Every ad is for PACT. We are our only client.' }));
  };

  const howMade = () => h('section', { class: 'about-card terminal', id: 'about-how-made', 'aria-labelledby': 'about-how-made-title' },
    h('h3', { id: 'about-how-made-title', text: '> how_this_page_was_made --verbose' }),
    h('p', { text: 'REAL FACTS' }),
    [
      `App version: ${appVersion}`,
      `Change IDs so far: CHG-0001 to ${lastChange}`,
      `Dead bugs in the museum: ${deadBugs.length}`,
      `Games on this page: 4`,
      'Trackers on this page: 0',
    ].map((fact) => h('p', { text: `  ✓ ${fact}` })),
    store.serious ? null : h('p', { text: 'MADE-UP COMMENTARY (clearly fake)' }),
    store.serious ? null : h('div', { 'aria-hidden': 'true' }, madeUpFacts.map((fact) => h('p', { text: `  ~ ${fact}` }))));

  const issues = () => card('about-known-issues', store.serious ? 'Known issues' : 'Known issues (honest edition)', null,
    knownIssues.map(([joke, plain]) => line('•', joke, plain)));

  const contract = () => {
    const box = h('div');
    const agreed = store.unlocked.includes('drankWater');
    box.append(agreed
      ? h('p', { text: 'Contract signed. Your kidneys thank you.' })
      : h('button', {
        type: 'button',
        class: 'small',
        text: 'I agree',
        onclick: () => { click(); unlock('drankWater'); box.replaceChildren(h('p', { text: 'Contract signed. Your kidneys thank you.' })); },
      }));
    return card('about-contract', 'The fine print', 'By scrolling this far you agree to drink a glass of water.', box);
  };

  const maker = () => {
    const copy = async (value, label) => {
      try {
        await navigator.clipboard.writeText(value);
        toast(`Copied ${label}`);
      } catch {
        toast(`Copy blocked by this browser. ${label}: ${value}`);
      }
    };
    return card('about-maker', 'Made by', null,
      h('p', { text: 'Suvra Sandeep Dwibedy · Local-first Android and Windows apps, with an optional approved browser session.' }),
      h('div', { class: 'about-row wrap' },
        h('button', { type: 'button', class: 'secondary small', text: 'suvra.stg@gmail.com', onclick: () => copy('suvra.stg@gmail.com', 'email address') }),
        h('button', { type: 'button', class: 'secondary small', text: 'LinkedIn', onclick: () => copy('https://www.linkedin.com/in/suvra13', 'LinkedIn link') })),
      h('p', { class: 'about-sub', text: '© 2026 Suvra Sandeep Dwibedy' }));
  };

  const carnival = (now) => isPactBirthday(now)
    ? h('section', { class: 'about-card carnival', id: 'about-carnival' },
      h('p', { text: pactAge(now) <= 0
        ? 'Bug carnival! Today PACT got its very first commit. Every bug in the museum says hello.'
        : `Bug carnival! PACT turns ${pactAge(now)} today. Every bug in the museum gets a party hat.` }))
    : null;

  const room = (inner) => {
    let doorTaps = 0;
    const lines = store.serious
      ? ['This screen lists a few facts about how PACT is built.', 'Notes are stored in SQLite on each device.', 'Devices sync directly over Wi-Fi after you compare a safety code.', 'PACT Web gets only the notes you approve, end-to-end encrypted.']
      : ['You tapped a logo seven times. We are a little worried, but mostly flattered.', 'Classified fact: every change here gets a CHG number and a test log entry. Even this room.', 'Rejected feature ideas: blockchain notes, auto-generated grocery lists, a second committee.', 'Lines of this page written after midnight: most. Lines reviewed by a linter: hopefully all.', 'Fake data only. Your real notes are not in this room. They are not even nearby.'];
    const back = h('button', { type: 'button', class: 'small', text: store.serious ? 'Back' : 'Leave quietly', onclick: () => { view = 'main'; render(); } });
    if (inner) {
      return h('div', { class: 'about-room', id: 'inner-room' },
        h('h2', { id: 'about-title', text: store.serious ? 'Inner room' : 'A smaller room' }),
        h('p', { class: 'about-big', text: store.serious ? 'There is nothing else here.' : 'Okay, there’s nothing here. You win.' }),
        back);
    }
    return h('div', { class: 'about-room', id: 'secret-room' },
      h('h2', { id: 'about-title', text: store.serious ? 'Behind the scenes' : 'The room behind the mark' }),
      h('button', {
        type: 'button',
        class: 'about-door secondary',
        'aria-label': 'Door',
        text: '🚪',
        onclick: () => {
          doorTaps++;
          if (doorTaps < 7) return;
          unlock('innerRoom');
          view = 'inner';
          render();
        },
      }),
      lines.map((text) => h('p', { text })),
      back);
  };

  const render = () => {
    stopAll();
    dialog.classList.toggle('retro', retro);
    const close = h('button', { type: 'button', class: 'secondary small about-close', text: 'Close', onclick: () => dialog.close() });
    const toastRegion = h('p', { id: 'about-toast', class: 'about-toast', role: 'status', 'aria-live': 'polite', hidden: true });
    if (view !== 'main') {
      body.replaceChildren(close, room(view === 'inner'), toastRegion);
      return;
    }
    const now = new Date();
    const fun = !store.serious;
    body.replaceChildren(...[
      close,
      header(),
      card('about-start', 'PACT in one minute', 'For anyone who arrived here by accident and stayed on purpose.',
        h('p', { text: 'PACT keeps notes and photos on your Android phone or Windows computer. Open the app to save and organize them, even when you are offline. When two devices can reach each other on Wi-Fi or a hotspot, you can approve a direct sync.' }),
        h('p', { text: 'This website is an optional temporary view of selected notes. Open PACT on your device, choose Devices → PACT Web, scan the QR on this page or enter its code, compare the safety code, and choose what this browser may access. Disconnect whenever you are done.' }),
        h('p', {}, h('a', { href: '/download/android', text: 'Android app' }), ' · ', h('a', { href: '/download/windows', text: 'Windows app' }))),
      carnival(now),
      fun ? narrator() : null,
      fun ? doNotPress() : null,
      stats(),
      fun ? bugWhack() : null,
      fun ? guessRelease() : null,
      fun ? syncPong() : null,
      fun ? snake() : null,
      museum(),
      releases(),
      committeeCard(),
      fun ? chatCard() : null,
      fun ? sponsor() : null,
      howMade(),
      issues(),
      fun ? contract() : null,
      maker(),
      fun ? h('p', { class: 'about-sub center', text: 'Psst. Try the Konami code. Or tap the mark a few times.' }) : null,
      toastRegion,
    ].filter(Boolean));
  };

  // Konami code from keys, or swipes and taps on the page.
  dialog.addEventListener('keydown', (event) => {
    const token = KonamiTracker.keyToken(event.key);
    if (token && konami.add(token)) activateRetro();
  });
  let down = null;
  dialog.addEventListener('pointerdown', (event) => { down = [event.clientX, event.clientY, performance.now()]; });
  dialog.addEventListener('pointerup', (event) => {
    if (!down || event.target.closest?.('canvas, button, input, label')) { down = null; return; }
    const token = KonamiTracker.gestureToken(event.clientX - down[0], event.clientY - down[1], performance.now() - down[2]);
    down = null;
    if (token && konami.add(token)) activateRetro();
  });
  function activateRetro() {
    if (store.serious) return;
    retro = !retro;
    unlock('konami');
    dialog.classList.toggle('retro', retro);
    toast(retro ? 'Retro mode. Press the code again to return to the present.' : 'Welcome back to the present.');
  }

  // Scroll-speed narrator.
  let lastScroll = { top: 0, at: 0, said: 0 };
  dialog.addEventListener('scroll', () => {
    const now = performance.now();
    const speed = Math.abs(dialog.scrollTop - lastScroll.top) / Math.max(1, now - lastScroll.at);
    lastScroll = { ...lastScroll, top: dialog.scrollTop, at: now };
    if (!store.serious && speed > 4 && now - lastScroll.said > 6000) {
      lastScroll.said = now;
      toast('Whoa, slow down. The dead bugs are trying to read.');
    }
  });

  dialog.addEventListener('close', () => { stopAll(); view = 'main'; });
  dialog.addEventListener('animationend', () => dialog.classList.remove('shake'));
  openers.forEach((opener) => opener.addEventListener('click', () => {
    store.visits++;
    saveStore(store);
    presses = 0;
    markTaps = 0;
    view = 'main';
    render();
    if (typeof dialog.showModal === 'function') dialog.showModal();
    else dialog.setAttribute('open', '');
    dialog.scrollTop = 0;
  }));
}

if (typeof document !== 'undefined' && typeof window !== 'undefined') {
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', initAbout);
  else initAbout();
}
