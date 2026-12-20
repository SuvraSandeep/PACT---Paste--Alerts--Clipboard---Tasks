import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import {
  KonamiTracker,
  committee,
  hotTakes,
  isPactBirthday,
  pressMessage,
  quizQuestions,
  releaseTaglines,
  snakeStart,
  snakeStep,
} from './public/about.js';

test('Konami code completes from keys and from gestures', () => {
  const keys = ['ArrowUp', 'ArrowUp', 'ArrowDown', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'ArrowLeft', 'ArrowRight', 'b', 'a'];
  const tracker = new KonamiTracker();
  const results = keys.map((key) => tracker.add(KonamiTracker.keyToken(key)));
  assert.deepEqual(results.slice(0, -1).every((done) => !done), true);
  assert.equal(results.at(-1), true);
  assert.equal(KonamiTracker.gestureToken(0, -100, 200), 'U');
  assert.equal(KonamiTracker.gestureToken(3, 2, 100), 'T');
  assert.equal(KonamiTracker.gestureToken(0, -100, 900), null);
});

test('DO NOT PRESS escalates and never runs out of replies', () => {
  assert.match(pressMessage(0), /do not press/i);
  assert.notEqual(pressMessage(1), pressMessage(2));
  assert.match(pressMessage(50), /50 presses/);
});

test('Guess the release asks about every real release', () => {
  const questions = quizQuestions();
  assert.equal(questions.length, releaseTaglines.length);
  for (const [plain, version] of questions) {
    assert.ok(plain.length > 0);
    assert.ok(releaseTaglines.some(([v]) => v === version));
  }
});

test('Snake eats food, grows, and ends at the wall', () => {
  const state = snakeStart(6, () => 0);
  state.food = [state.body[0][0] + 1, state.body[0][1]];
  snakeStep(state, 'R', () => 0);
  assert.equal(state.eaten, 1);
  assert.equal(state.body.length, 4);
  snakeStep(state, 'L');
  assert.equal(state.dir, 'R', 'a reverse turn is ignored');
  for (let i = 0; i < 10 && !state.over; i++) snakeStep(state, 'R');
  assert.equal(state.over, true);
});

test('Birthday is 24 November', () => {
  assert.equal(isPactBirthday(new Date(2027, 10, 24)), true);
  assert.equal(isPactBirthday(new Date(2027, 11, 24)), false);
});

test('Every committee member has a hot take', () => {
  for (const [name] of committee) assert.ok(hotTakes[name], name);
});

test('Web pages credit only the owner and link no code host', () => {
  for (const [name] of committee) assert.match(name, /^Suvra/);
  for (const file of ['about.js', 'index.html', 'connect.html', 'app.js', 'app.css']) {
    const source = readFileSync(new URL(`./public/${file}`, import.meta.url), 'utf8');
    assert.equal(/github/i.test(source), false, file);
  }
});
