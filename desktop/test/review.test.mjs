// When the battle of the Library shows, and when the store's stars follow (src/lib/review/core.ts).
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { isTrouble, plan } from '../../src/lib/review/core.ts';

const HOUR = 3_600_000;
const DAY = 24 * HOUR;
const now = 1_800_000_000_000;
const played = (hours, more) => ({ totalMs: hours * HOUR, sessionMs: HOUR, now, ...more });

test('a battle at 5, 25 and 100 hours, each once', () => {
  assert.equal(plan({}, played(4.9)), null);
  assert.deepEqual(plan({}, played(5)), { battle: 5, ask: true });
  assert.equal(plan({ won: 5 }, played(24)), null);
  assert.deepEqual(plan({ won: 5 }, played(25)), { battle: 25, ask: true });
  assert.equal(plan({ won: 100 }, played(5000)), null);
});

test('who already played a lot sees only the last one', () => {
  assert.deepEqual(plan({}, played(300)), { battle: 100, ask: true });
});

test('the stars at most every 120 days, the battle anyway', () => {
  assert.deepEqual(plan({ won: 5, asked: now - 119 * DAY }, played(30)), { battle: 25, ask: false });
  assert.deepEqual(plan({ won: 5, asked: now - 121 * DAY }, played(30)), { battle: 25, ask: true });
});

test('stars still owed come alone the next time', () => {
  assert.deepEqual(plan({ won: 5, owed: true }, played(6)), { battle: null, ask: true });
  assert.equal(plan({ won: 5, owed: true, asked: now - DAY }, played(6)), null);
});

test('not after a short session, nor for a week after something went wrong', () => {
  assert.equal(plan({}, played(6, { sessionMs: 9 * 60_000 })), null);
  assert.equal(plan({ trouble: now - 6 * DAY }, played(6)), null);
  assert.ok(plan({ trouble: now - 8 * DAY }, played(6)));
});

test('a clock put back a long way does not stop it for ever', () => {
  assert.ok(plan({ asked: now + 400 * DAY, trouble: now + 400 * DAY }, played(6))?.ask);
});

test('which reports are trouble', () => {
  assert.ok(isTrouble({ kind: 'ruby', game_path: '/x' }));
  assert.ok(isTrouble({ kind: 'js_fatal' }));
  assert.ok(!isTrouble({ kind: 'speed', game_path: '/x' }));
  assert.ok(!isTrouble({ kind: 'js' }));
});
