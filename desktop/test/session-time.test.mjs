// Play time of a session, also of one the phone cut short (src/lib/session-time).
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { counted } from '../../src/lib/session-time.ts';

const MIN = 60_000;
const stats = { last: 100 * MIN, totalMs: 8 * MIN, open: 100 * MIN };

test('the session goes in the total and is no longer open', () => {
  assert.deepEqual(counted(stats, 100 * MIN, 130 * MIN), { last: 100 * MIN, totalMs: 38 * MIN });
  assert.deepEqual(counted({ ...stats, added: 5 }, 100 * MIN, 130 * MIN), { last: 100 * MIN, totalMs: 38 * MIN, added: 5 });
});

test('nothing written since the start adds nothing, and a night adds 8 hours at most', () => {
  assert.equal(counted(stats, 100 * MIN, 0).totalMs, 8 * MIN);
  assert.equal(counted(stats, 100 * MIN, 3000 * MIN).totalMs, 488 * MIN);
});
