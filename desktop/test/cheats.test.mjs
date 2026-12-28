// The codes that players add to GBA, GB and DS games (src/lib/cheats).
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { checkCode, parseCheats, writeCheats } from '../../src/lib/cheats/core.ts';

const good = (text, system) => {
  const r = checkCode(text, system);
  assert.ok(r.ok, `${text}: ${JSON.stringify(r)}`);
  return [r.code, r.kinds.join()];
};

test('codes are read as sites write them', () => {
  assert.deepEqual(good('82025840 270f', 'gba'), ['82025840 270F', 'cb']);
  assert.deepEqual(good('82025840270F+82025842 0001', 'gba'), ['82025840 270F\n82025842 0001', 'cb']);
  assert.deepEqual(good('509197D3 542975F4\r\n\r\n  78DA95DF44018CB4 ', 'gba'), ['509197D3 542975F4\n78DA95DF 44018CB4', 'arGs']);
  assert.deepEqual(good('94000130 FFFB0000 12345678 0098967F\nD2000000 00000000', 'nds'), [
    '94000130 FFFB0000\n12345678 0098967F\nD2000000 00000000',
    'ar',
  ]);
  assert.deepEqual(good('01FF56D3', 'gbc'), ['01FF56D3', 'gs']);
  assert.deepEqual(good('00A-17B-C49', 'gb'), ['00A-17B-C49', 'gg']);
  assert.deepEqual(good('12345678 1234\n12345678 12345678', 'gba')[1], 'cb,arGs');
});

test('what is not a code says which line', () => {
  assert.deepEqual(checkCode('82025840 270F\nMoney', 'gba'), { ok: false, reason: 'line', line: 2 });
  assert.deepEqual(checkCode('82025840 270F', 'nds'), { ok: false, reason: 'line', line: 1 });
  assert.deepEqual(checkCode('82025840 270', 'gba'), { ok: false, reason: 'line', line: 1 });
  assert.deepEqual(checkCode('01FF56D3', 'gba'), { ok: false, reason: 'line', line: 1 });
  assert.equal(checkCode(' \n ', 'gba').reason, 'empty');
  assert.equal(checkCode('94000130 FFFB0000\n'.repeat(501), 'nds').reason, 'long');
});

test('the list comes back as it was written', () => {
  const list = {
    accepted: true,
    cheats: [
      { name: '- Soldi è + "tutto"', code: '82025840 270F', on: true },
      { name: 'Muri', code: '509197D3 542975F4\n78DA95DF 44018CB4', on: false },
    ],
  };
  assert.deepEqual(parseCheats(writeCheats(list)), list);
  assert.deepEqual(parseCheats(''), { accepted: false, cheats: [] });
  assert.deepEqual(parseCheats('something else\n+ a\n1'), { accepted: false, cheats: [] });
  // A name never becomes a line of its own.
  assert.equal(parseCheats(writeCheats({ accepted: false, cheats: [{ name: 'a\n+ b', code: '1', on: false }] })).cheats[0].name, 'a + b');
});

test('the line that encrypts the others goes first', () => {
  const key = { name: 'Master', code: '9266FA6C 97BD\n1006AF88 0007', on: true };
  const money = { name: 'Money', code: '82025840 270F', on: true };
  assert.deepEqual(parseCheats(writeCheats({ accepted: true, cheats: [money, key] })).cheats, [key, money]);
});
