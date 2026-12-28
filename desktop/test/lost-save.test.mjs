// A save left under its unfinished name by a phone that turned off (src/lib/lost-save).
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { isLostSave } from '../../src/lib/lost-save/core.ts';

const NOW = 1_800_000_000_000;
const file = (size, sha = 'a', mtime = NOW - 3_600_000) => ({ size, sha, mtime });

test('a whole save under the unfinished name is found', () => {
  assert.equal(isLostSave(file(524288), null, NOW), true);
  assert.equal(isLostSave(file(524288), file(524288, 'b'), NOW), true);
});

test('a half written file, a copy of the save in use and one being written now are not', () => {
  assert.equal(isLostSave(file(300000), null, NOW), false);
  assert.equal(isLostSave(file(0), null, NOW), false);
  assert.equal(isLostSave(file(262144), file(524288, 'b'), NOW), false);
  assert.equal(isLostSave(file(524288, 'A'), file(524288), NOW), false);
  assert.equal(isLostSave(file(524288, 'a', NOW - 1000), null, NOW), false);
});
