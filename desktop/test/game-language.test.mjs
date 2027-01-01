// The language of a game, from its own texts (src/lib/game-language), with invented games.
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { after, test } from 'node:test';
import { rmSync } from 'node:fs';

import { decide, spokenIn } from '../../src/lib/game-language/core.ts';
import { GAME, install, make, put, root } from './helpers.mjs';
import { filesOf } from './languages/files.mjs';

after(() => rmSync(root, { recursive: true, force: true }));

const ITA = 'Ma che cosa sono questi? Anche questo è della nonna, non hai visto?';
const ENG = 'What are you doing with this? The path that you have seen was closed.';
const ESP = 'Los caminos y las flores, pero ahora eres muy fuerte.';
/** Texts as RPG Maker keeps them: a mark, the length, the letters. */
const said = (text, times = 20) => Buffer.concat(Array.from({ length: times }, () => Buffer.concat([Buffer.from([0x5b, 6, 0x22, 5]), Buffer.from(text), Buffer.from([6, 0x3b, 0])])));
let n = 0;
function rpg(files) {
  const dir = join(root, `rpg${++n}`);
  for (const [name, data] of Object.entries(files)) put(join(dir, name), data);
  return filesOf(dir);
}

test('an RPG says its language in its maps', async () => {
  assert.deepEqual(await spokenIn(rpg({ 'Data/Map001.rxdata': said(ITA) }), 'rgss'), { language: 'ITA', italian: true });
  assert.deepEqual(await spokenIn(rpg({ 'data/Map001.rvdata2': said(ENG) }), 'rgss'), { language: 'ENG', italian: false });
  // Lines of code in the events are not the game's words, and a few words are not enough.
  assert.deepEqual(await spokenIn(rpg({ 'Data/Map001.rxdata': said('pbWalk(:the) and you with that') }), 'rgss'), { language: null, italian: false });
  assert.deepEqual(await spokenIn(rpg({ 'Data/Map001.rxdata': said(ITA, 2) }), 'rgss'), { language: null, italian: false });
  assert.deepEqual(await spokenIn(rpg({ 'Game.ini': 'x' }), 'rgss'), { language: null, italian: false });
});

test('a translation kept beside the maps, and Italian among the choices', async () => {
  const both = Buffer.concat([said(ENG), said(ITA)]);
  assert.equal((await spokenIn(rpg({ 'Data/Map001.rxdata': said(ENG), 'Data/messages.dat': both }), 'rgss')).language, 'ITA');
  // Of a game in Spanish too; not for the few words that two languages share.
  const spanish = Buffer.concat([said(ESP), said(ITA)]);
  assert.equal((await spokenIn(rpg({ 'Data/Map001.rxdata': said(ESP), 'Data/messages.dat': spanish }), 'rgss')).language, 'ITA');
  assert.equal((await spokenIn(rpg({ 'Data/Map001.rxdata': said(ESP), 'Data/messages.dat': Buffer.concat([said(ESP, 200), said(ITA, 10)]) }), 'rgss')).language, 'ESP');
  assert.deepEqual(await spokenIn(rpg({ 'Data/Map001.rxdata': said(ENG), 'Data/italian.dat': said(ITA) }), 'rgss'), { language: 'ENG', italian: true });
});

test('two languages as much as each other: none', () => {
  assert.equal(decide({ ITA: 100, ESP: 90 }), null);
  assert.equal(decide({ ITA: 100, ENG: 300 }), 'ITA');
  assert.equal(decide({ ITA: 10, ENG: 300 }), 'ENG');
});

const next = (k) => (Math.imul(k, 7) + 3) >>> 0;
function crypt(data, key) {
  const b = Buffer.from(data);
  for (let i = 0; i < b.length; i++) {
    b[i] ^= (key >>> (8 * (i % 4))) & 255;
    if (i % 4 === 3) key = next(key);
  }
  return b;
}
const word = (v) => { const b = Buffer.alloc(4); b.writeUInt32LE(v >>> 0); return b; };

test('the maps inside the archives of RPG Maker', async () => {
  const files = [['Graphics\\a.png', Buffer.alloc(5000, 7)], ['Data\\Map001.rxdata', said(ITA)], ['Data\\Map002.rxdata', said(ITA)]];
  let key = 0xdeadcafe;
  const old = [Buffer.from('RGSSAD\0\x01', 'latin1')];
  for (const [name, data] of files) {
    old.push(word(name.length ^ key));
    key = next(key);
    for (const c of Buffer.from(name)) { old.push(Buffer.from([c ^ (key & 255)])); key = next(key); }
    old.push(word(data.length ^ key));
    key = next(key);
    old.push(crypt(data, key));
  }
  assert.equal((await spokenIn(rpg({ 'Game.rgssad': Buffer.concat(old) }), 'rgss')).language, 'ITA');
  // A file outside the archive is the one in use.
  assert.equal((await spokenIn(rpg({ 'Game.rgssad': Buffer.concat(old), 'Data/Map001.rxdata': said(ESP), 'Data/Map002.rxdata': said(ESP) }), 'rgss')).language, 'ESP');

  const seed = 0x1234;
  const k = (Math.imul(seed, 9) + 3) >>> 0;
  const table = [];
  let at = 12 + files.reduce((a, [name]) => a + 16 + name.length, 0) + 16;
  for (const [i, [name, data]] of files.entries()) {
    table.push(word(at ^ k), word(data.length ^ k), word((99 + i) ^ k), word(name.length ^ k), Buffer.from([...Buffer.from(name)].map((c, j) => c ^ ((k >>> (8 * (j % 4))) & 255))));
    at += data.length;
  }
  const ace = Buffer.concat([Buffer.from('RGSSAD\0\x03', 'latin1'), word(seed), ...table, word(k), Buffer.alloc(12), ...files.map(([, data], i) => crypt(data, 99 + i))]);
  assert.equal((await spokenIn(rpg({ 'Game.rgss3a': ace }), 'rgss')).language, 'ITA');
});

const gba = (text) => Buffer.from([...text.toLowerCase()].map((c) => (c === ' ' ? 0 : c >= 'a' && c <= 'z' ? c.charCodeAt(0) - 97 + 0xd5 : 0xff)));

test('a GBA game, also with the translation at the end of the ROM', async () => {
  const rom = (...parts) => Buffer.concat(parts.map(([t, kb]) => Buffer.alloc(kb * 1024, t ? gba(`${t} `) : 0xff)));
  assert.equal((await spokenIn(rpg({ 'g.gba': rom(['', 600], [ENG, 300]) }), 'gba')).language, 'ENG');
  assert.equal((await spokenIn(rpg({ 'g.gba': rom([ENG, 900], ['', 300], [ITA, 600]) }), 'gba')).language, 'ITA');
  assert.equal((await spokenIn(rpg({ 'g.gba': rom(['', 900]) }), 'gba')).language, null);
  // The one in use is the one the notes name.
  const two = rpg({ 'a.gba': rom([ENG, 900]), 'b.gba': rom([ITA, 900]), 'retrodex.json': '{"rom":"b.gba"}' });
  assert.equal((await spokenIn(two, 'gba')).language, 'ITA');
});

/** A DS ROM with one text file at [path], made by [write]. */
function ds(code, path, text) {
  const parts = path.split('/');
  const names = Buffer.alloc(parts.length * 8 + 64 * parts.length);
  for (const [i, part] of parts.entries()) {
    const at = parts.length * 8 + 64 * i;
    names.writeUInt32LE(at, i * 8);
    const last = i === parts.length - 1;
    names[at] = part.length | (last ? 0 : 0x80);
    names.write(part, at + 1, 'latin1');
    if (!last) names.writeUInt16LE(0xf001 + i, at + 1 + part.length);
  }
  const narc = Buffer.alloc(16 + 20 + 8 + 8);
  narc.writeUInt32LE(20, 20);
  narc.writeUInt16LE(1, 24);
  narc.writeUInt32LE(text.length, 32);
  narc.writeUInt32LE(8, 40);
  const pack = Buffer.concat([narc, text]);
  const head = Buffer.alloc(0x200);
  head.write(code, 0x0c, 'latin1');
  const fat = 0x200 + names.length;
  head.writeUInt32LE(0x200, 0x40);
  head.writeUInt32LE(names.length, 0x44);
  head.writeUInt32LE(fat, 0x48);
  return Buffer.concat([head, names, word(fat + 8), word(fat + 8 + pack.length), pack]);
}
function gen4(text) {
  const b = Buffer.alloc(12 + text.length * 2);
  const seed = 0x1357;
  const half = Math.imul(seed, 0x2fd) & 0xffff;
  const key = ((half << 16) | half) >>> 0;
  b.writeUInt16LE(1, 0);
  b.writeUInt16LE(seed, 2);
  word(12 ^ key).copy(b, 4);
  word(text.length ^ key).copy(b, 8);
  let k = 0x91bd3 & 0xffff;
  for (const [i, c] of [...text.toLowerCase()].entries()) {
    b.writeUInt16LE((c >= 'a' && c <= 'z' ? c.charCodeAt(0) - 97 + 0x145 : 0x1de) ^ k, 12 + i * 2);
    k = (k + 0x493d) & 0xffff;
  }
  return b;
}
function gen5(text) {
  const b = Buffer.alloc(28 + text.length * 2);
  b.writeUInt16LE(1, 0);
  b.writeUInt16LE(1, 2);
  b.writeUInt32LE(16, 12);
  b.writeUInt32LE(12, 20);
  b.writeUInt16LE(text.length, 24);
  let k = 0x7c89;
  for (let i = 0; i < text.length; i++) {
    b.writeUInt16LE(text.charCodeAt(i) ^ k, 28 + i * 2);
    k = ((k << 3) | (k >> 13)) & 0xffff;
  }
  return b;
}

test('the DS games of both kinds', async () => {
  const many = (t) => `${t} `.repeat(20);
  assert.equal((await spokenIn(rpg({ 'g.nds': ds('IPKE', 'a/0/2/7', gen4(many(ITA))) }), 'nds')).language, 'ITA');
  assert.equal((await spokenIn(rpg({ 'g.nds': ds('CPUE', 'msgdata/pl_msg.narc', gen4(many(ENG))) }), 'nds')).language, 'ENG');
  assert.equal((await spokenIn(rpg({ 'g.nds': ds('IREO', 'a/0/0/3', gen5(many(ENG))) }), 'nds')).language, 'ENG');
  assert.equal((await spokenIn(rpg({ 'g.nds': ds('IREO', 'a/0/0/3', gen5(many(ITA))) }), 'nds')).language, 'ITA');
  // Another game: nothing is known of its texts.
  assert.equal((await spokenIn(rpg({ 'g.nds': ds('ZZZE', 'a/0/0/3', gen5(many(ITA))) }), 'nds')).language, null);
});

test('the computer app reads only inside the game', async () => {
  const app = make();
  const path = await install(app, [...GAME(), ['Data/Map001.rxdata', said(ITA)]]);
  const { engine } = app;
  const files = {
    list: (f) => engine.gameFiles('list', path, f),
    size: (f) => engine.gameFiles('size', path, f),
    read: (f, at, length) => engine.gameFiles('read', path, f, at, length),
  };
  assert.deepEqual(await spokenIn(files, 'rgss'), { language: 'ITA', italian: true });
  assert.equal((await files.read('Game.ini', 1, 4)).length, 4);
  await assert.rejects(files.list('../..'), /Not in the game/);
  await assert.rejects(files.read('../other', 0, 9), /Not in the game/);
});
