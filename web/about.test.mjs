import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import {
  KonamiTracker,
  commentForScore,
  committee,
  data,
  dwellRoast,
  hotTakes,
  isPactBirthday,
  quizQuestions,
  releaseTaglines,
  snakeGameOverText,
  snakeStart,
  snakeSteer,
  snakeStep,
  tierForScore,
  webAchievementIds,
} from './public/about.js';
import { renderAboutData } from './tools/about-data.mjs';

test('the web About data is generated from the current app source', () => {
  const committed = readFileSync(new URL('./public/about-data.js', import.meta.url), 'utf8').replace(/\r\n/g, '\n');
  assert.equal(committed, renderAboutData(), 'run: node tools/about-data.mjs');
});

test('the web About has everything the app About has', () => {
  assert.equal(data.excuses.length, 55);
  assert.equal(data.commentary.flat().length, 320);
  assert.equal(data.majorVersions[0].version, 'v16');
  assert.equal(data.majorVersions.at(-1).version, 'v0');
  assert.ok(data.threats.some((t) => t.boss));
  assert.ok(data.deadBugs.length >= 7);
  for (const id of webAchievementIds) assert.ok(data.achievements[id], id);
});

test('Konami code completes from keys and from gestures', () => {
  const keys = ['ArrowUp', 'ArrowUp', 'ArrowDown', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'ArrowLeft', 'ArrowRight', 'b', 'a'];
  const tracker = new KonamiTracker();
  const results = keys.map((key) => tracker.add(KonamiTracker.keyToken(key)));
  assert.equal(results.slice(0, -1).every((done) => !done), true);
  assert.equal(results.at(-1), true);
  assert.equal(KonamiTracker.gestureToken(0, -100, 200), 'U');
  assert.equal(KonamiTracker.gestureToken(3, 2, 100), 'T');
  assert.equal(KonamiTracker.gestureToken(0, -100, 900), null);
});

test('arcade commentary follows the app tiers', () => {
  assert.equal(tierForScore(0), 0);
  assert.equal(tierForScore(50), 1);
  assert.equal(tierForScore(130), 2);
  assert.equal(tierForScore(300), 3);
  assert.equal(tierForScore(600), 4);
  const golden = commentForScore({ score: 10, step: 1, pointsAdded: 30, golden: true });
  assert.match(golden, /^★ GOLDEN .+ \(\+30 pts\)$/);
  assert.ok(data.commentary[4].includes(commentForScore({ score: 700, step: 0 })));
});

test('dwell roasts change with time like the app', () => {
  assert.equal(dwellRoast(0), 'Scanning your curiosity...');
  assert.equal(dwellRoast(125), 'Two minutes on an About page. This is now a relationship.');
});

test('Cyber Snake wraps through walls, eats eggs and ends on its own tail', () => {
  const state = snakeStart(14, 10, () => 0.99);
  state.egg = { x: 6, y: 5, golden: true };
  assert.equal(snakeStep(state, () => 0), 'ate');
  assert.equal(state.score, 30);
  assert.equal(state.body.length, 4);
  // Walls wrap instead of ending the round.
  state.egg = null;
  for (let i = 0; i < 14; i++) assert.notEqual(snakeStep(state), 'over');
  // A reverse turn is ignored; a tight loop bites the tail.
  snakeSteer(state, -1, 0);
  assert.equal(state.queue.length, 0);
  state.body = [[5, 5], [6, 5], [6, 6], [5, 6], [4, 6]];
  state.dir = [-1, 0];
  snakeSteer(state, 0, 1);
  assert.equal(snakeStep(state), 'over');
  assert.match(snakeGameOverText(20, 4), /Nokia/);
});

test('Guess the release asks about every real release', () => {
  const questions = quizQuestions();
  assert.equal(questions.length, releaseTaglines.length);
  for (const [plain, version] of questions) {
    assert.ok(plain.length > 0);
    assert.ok(releaseTaglines.some(([v]) => v === version));
  }
});

test('Birthday is 24 November', () => {
  assert.equal(isPactBirthday(new Date(2027, 10, 24)), true);
  assert.equal(isPactBirthday(new Date(2027, 11, 24)), false);
});

test('Every committee member is the owner and has a hot take', () => {
  for (const [name] of committee) {
    assert.match(name, /^Suvra/);
    assert.ok(hotTakes[name], name);
  }
});

test('Web pages name no assistant and link no code host', () => {
  // Assistant names are stored encoded so they appear in no file as text.
  const names = Buffer.from('Y2xhdWRlfGFudGlncmF2aXR5fGNvZGV4fGdlbWluaXxjb3BpbG90fGNoYXRncHR8b3BlbmFpfGFudGhyb3BpY3xraXJv', 'base64').toString('utf8');
  const pattern = new RegExp(`github|${names}`, 'i');
  for (const file of ['about.js', 'about-data.js', 'index.html', 'connect.html', 'app.js', 'app.css']) {
    const source = readFileSync(new URL(`./public/${file}`, import.meta.url), 'utf8');
    assert.equal(pattern.test(source), false, file);
  }
});
