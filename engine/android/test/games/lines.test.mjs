/** node engine/android/test/games/lines.test.mjs */
import assert from 'node:assert/strict';
import { clean, compare, gather, propose } from './lines.mjs';

// Nothing the game says may pass.
assert.deepEqual(clean('fix\t[Retrodex] event script fixed for Ruby 1.8: "pbMessage(secret words)"'), ['fix', 'event script fixed for Ruby 1.8']);
assert.deepEqual(clean('fix\t[Retrodex] change to Data/Map012.rxdata not made: NoMethodError: undefined method for "secret"'), ['fix', 'change to Data/Map012.rxdata not made: NoMethodError']);
assert.deepEqual(clean("error\tmaps Map012\tNoMethodError\tundefined method `foo' for \"secret words\":String\t044:Text:12:in `draw' < /data/x/win32_wrap.ota.rb:9:in `update'"),
  ['error', "maps Map012: NoMethodError undefined method `foo' @ 044:Text in draw < win32_wrap.ota.rb in update"]);
assert.deepEqual(clean('error\tsave\tRuntimeError\tsecret words\t'), ['error', 'save: RuntimeError @ ?']);
assert.equal(clean('fix\t[Retrodex] missing file: Audio/BGM/Secret.ogg'), null);
assert.equal(clean('fix\t[Retrodex] path case: a/Secret.png -> a/secret.PNG'), null);
assert.equal(clean('fix\t[Retrodex] QA::Stop: 500 | x.rb:3'), null);
assert.equal(clean('cur\tmap 3'), null);
assert.equal(clean('fix\t[Retrodex] Errno::ENOENT: No such file or directory - Secret.rxdata'), null);
assert.equal(clean('fix\t[Retrodex] map 12: 38 of 40 frames per second, scripts 4 ms a frame'), null);
assert.match(clean('fix\t[Retrodex] Opalo: X: script differs ("def update" not found), left as it is')[1], /"def update"/);

const good = gather('fix\t[Retrodex] Opalo: X: changed\nstep\tsave: done\ninfo\t3 s\nfix\t[Retrodex] Opalo: X: changed');
assert.equal(good.length, 3);
const list = propose(good);
assert.deepEqual(compare(good, list), { known: true, missing: [], red: [], news: [] });
// A correction that no longer finds its sentence is red, twice.
const lost = compare(gather('fix\t[Retrodex] Opalo: X: script differs ("a" not found), left as it is\nstep\tsave: done'), list);
assert.deepEqual([lost.missing.length, lost.red.length], [1, 1]);
// A new error is red, a known one is not; a new correction is only told.
const error = 'error\tplay\tTypeError\tx\t';
assert.equal(compare([...good, ...gather(error)], list).red.length, 1);
assert.equal(compare([...good, ...gather(error)], `${list}\n~ ${gather(error)[0]}`).red.length, 0);
assert.deepEqual(compare([...good, 'fix: Opalo: Y: changed'], list).news, ['fix: Opalo: Y: changed']);
// A third of the battles and menus that end late are only told, more are red.
const plays = (n, end) => [1, 2, 3, 4, 5, 6].map((i) => `step: play battle_${i}: ${i <= n ? end : 'done'}`);
const late = (n) => compare(plays(n, 'not finished in its time'), propose(plays(0)));
assert.deepEqual([late(2).missing.length, late(2).red.length, late(2).news.length], [0, 0, 2]);
assert.equal(late(3).missing.length, 3);
assert.equal(compare(plays(1, 'ERROR'), propose(plays(0))).red.length, 1);
assert.equal(compare(good, '').known, false);
console.log('lines: ok');
