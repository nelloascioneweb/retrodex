// GBA, GB and DS games, with invented ROMs.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, utimesSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { crc32, inflateSync } from 'node:zlib';

import { GAME, install, make, put, root, zip } from './helpers.mjs';

after(() => rmSync(root, { recursive: true, force: true }));
const player = [process.execPath, join(dirname(fileURLToPath(import.meta.url)), 'player.mjs')];
const crc = (b) => crc32(b).toString(16).toUpperCase().padStart(8, '0');

function gba(title = 'INVENTED', code = 'ZZZE') {
  const b = Buffer.alloc(4096, 1);
  b.fill(0, 0xa0, 0xb0).write(title, 0xa0, 'latin1');
  b.write(code, 0xac, 'latin1');
  b[0xb2] = 0x96;
  return b;
}
function gb() {
  const b = Buffer.alloc(1024);
  b.write('TINY', 0x134, 'latin1');
  b.set([0xce, 0xed], 0x104);
  return b;
}
/** A DS ROM whose icon has one red pixel, second from the left in the top row. */
function nds(offset = 0x400) {
  const b = Buffer.alloc(8192);
  b.write('TWOSCREENS', 0, 'latin1');
  b.write('YYYE', 0x0c, 'latin1');
  b.set([0x56, 0xcf], 0x15c);
  b.writeUInt32LE(offset, 0x68);
  if (offset + 0x240 <= b.length) {
    b[offset + 0x20] = 0x30; // colour 3
    b.writeUInt16LE(31, offset + 0x220 + 6);
  }
  return b;
}
/** Black 2's code and folders, with one invented text in a/0/0/2. */
function black(sentence, code = 'IREO') {
  const names = Buffer.alloc(8 * 4 + 32);
  const list = (dir, at, file, ...bytes) => {
    names.writeUInt32LE(at, dir * 8);
    names.writeUInt16LE(file, dir * 8 + 4);
    names.set(bytes, at);
  };
  list(0, 32, 0, 0x81, 97, 1, 0xf0, 0); // a/
  list(1, 40, 0, 0x81, 48, 2, 0xf0, 0); // a/0/
  list(2, 48, 0, 0x81, 48, 3, 0xf0, 0); // a/0/0/
  list(3, 56, 0, 1, 49, 1, 50, 0); // files 1 and 2
  const text = Buffer.alloc(16 + 4 + 8 + sentence.length * 2);
  text.writeUInt16LE(1, 0);
  text.writeUInt16LE(1, 2);
  text.writeUInt32LE(16, 12);
  text.writeUInt32LE(12, 16 + 4);
  text.writeUInt16LE(sentence.length, 16 + 8);
  let key = 0x7c89;
  [...sentence].forEach((c, i) => {
    text.writeUInt16LE(c.charCodeAt(0) ^ key, 28 + i * 2);
    key = ((key << 3) | (key >> 13)) & 0xffff;
  });
  const pack = Buffer.alloc(36 + 8 + 8);
  pack.writeUInt32LE(20, 20);
  pack.writeUInt16LE(1, 24);
  pack.writeUInt32LE(text.length, 32);
  pack.writeUInt32LE(8, 40);
  const b = Buffer.concat([nds(), names, Buffer.alloc(16), pack, text]);
  b.write(code, 0x0c, 'latin1');
  const fat = 8192 + names.length;
  b.writeUInt32LE(8192, 0x40);
  b.writeUInt32LE(names.length, 0x44);
  b.writeUInt32LE(fat, 0x48);
  b.writeUInt32LE(fat + 16, fat + 8);
  b.writeUInt32LE(b.length, fat + 12);
  return b;
}
const patch = (word, format = 'UPS1') => Buffer.from(format.padEnd(8, '\0') + word, 'latin1');

/** Picks a file, looks at it and imports it, as the app does. */
async function add(app, path) {
  const picked = app.engine.picked(path);
  await app.engine.prepareZip(path, picked.size, 'game');
  const info = await app.engine.inspectZip(path, picked.name);
  return [info, await app.engine.importZip(path, picked.name)];
}
async function apply(app, path, game) {
  const picked = app.engine.picked(path);
  await app.engine.prepareZip(path, picked.size, 'patch');
  return app.engine.applyPatch(path, picked.name, picked.size, game);
}
const meta = (game) => JSON.parse(readFileSync(join(game, 'retrodex.json'), 'utf8'));
const ended = async (app, n = 1) => {
  while (app.host.events.filter(([e]) => e === 'onGameEnded').length < n) await new Promise((r) => setTimeout(r, 20));
  return app.host.events.filter(([e]) => e === 'onGameEnded')[n - 1][1];
};

test('a ROM is imported as it is, with the same notes as on the phones', async () => {
  const app = make({ player, data: 'dati di Niccolò' });
  assert.ok(app.engine.emulatorsInstalled());
  assert.ok(!make().engine.emulatorsInstalled());
  const rom = gba();
  const [info, game] = await add(app, put(join(app.dir, '1636 - la città_blu v1.2 (U) [a1].GBA'), rom));
  assert.deepEqual([info.kind, info.system, info.title], ['rom', 'gba', 'La città blu']);
  assert.ok(readFileSync(join(game, 'game.gba')).equals(rom));
  const { importedAt, ...notes } = meta(game);
  assert.ok(Date.now() - importedAt < 60_000);
  assert.deepEqual(notes, {
    system: 'gba',
    rom: 'game.gba',
    title: 'La città blu',
    romTitle: 'INVENTED',
    romCode: 'ZZZE',
    romCrc: crc(rom),
    source: '1636 - la città_blu v1.2 (U) [a1].GBA',
    from: app.dir,
  });
  const [g] = app.engine.listGames();
  assert.deepEqual([g.title, g.system, g.path, g.cover], ['La città blu', 'gba', game, undefined]);
  assert.deepEqual(await app.engine.gameInfo(game), {
    fp: crc(rom),
    system: 'gba',
    iniTitle: null,
    source: notes.source,
    patchName: null,
    patchLanguage: null,
    romCode: 'ZZZE',
    romTitle: 'INVENTED',
  });
  assert.equal(app.engine.needsSpareSound(game), false);
  assert.equal(await app.engine.outsideSaves(game), null);
  assert.deepEqual(readdirSync(join(app.dir, 'dati di Niccolò/temp')), []);
  // Again: another folder.
  assert.match((await add(app, join(app.dir, notes.source)))[1], / 2$/);
});

test('the saves of other emulators are found by the name or by the ROM next to them', async () => {
  const app = make({ player });
  const rom = gba();
  const [, game] = await add(app, put(join(app.dir, 'Rossa 2 (I).gba'), rom));
  const at = (file, data, time) => {
    put(file, data);
    utimesSync(file, new Date(time), new Date(time));
    return file;
  };
  const look = (when) => app.engine.outsideSaves(game, when);
  // Another game, never written, of another kind, next to another ROM.
  at(join(app.dir, 'emulators/saves/Rossa.srm'), 'no', 1.5e12);
  at(join(app.dir, 'emulators/saves/Rossa 2.sav'), Buffer.alloc(64, 0xff), 1.5e12);
  at(join(app.dir, 'emulators/BATTERY/Rossa 2.SAV'), 'NocashGbaBackupMediaSavDataFile', 1.5e12);
  put(join(app.dir, 'home/other/Rossa 2.gba'), gba('OTHER', 'YYYE'));
  at(join(app.dir, 'home/other/Rossa 2.sav'), 'no', 1.5e12);
  assert.equal(await look('asked'), null);
  await assert.rejects(app.engine.takeOutsideSaves(game), /No saves found/);
  at(join(app.dir, 'emulators/saves/Rossa 2 (I).srm'), 'retroarch', 1.1e12);
  assert.deepEqual(await look('play'), { savedAt: 1.1e12, place: join('saves', 'Rossa 2 (I).srm') });
  // The same ROM with a name of its own.
  put(join(app.dir, 'home/Desktop/gba/il mio gioco.gba'), rom);
  const mine = at(join(app.dir, 'home/Desktop/gba/il mio gioco.sav'), 'mgba', 1.2e12);
  assert.equal((await look('play')).savedAt, 1.1e12);
  assert.deepEqual(await look('asked'), { savedAt: 1.2e12, place: join('gba', 'il mio gioco.sav') });
  await app.engine.takeOutsideSaves(game);
  assert.equal(Buffer.from(await app.engine.readSave(game, 'game.sav'), 'base64').toString(), 'mgba');
  assert.equal(readFileSync(mine, 'utf8'), 'mgba');
  assert.equal(await look('added'), null);
});

test('a ROM in an archive: the largest one, whatever is around it', async () => {
  const app = make({ player });
  const z = zip(join(app.dir, 'Pack.zip'), [
    ['readme.txt', 'x'],
    ['__MACOSX/big.gba', Buffer.alloc(9000)],
    ['roms/demo.gb', gb()],
    ['-Città [b1] (E).gba', gba('CITY')],
    ['fix.ips', patch('ok', 'PATCH')],
  ]);
  const [info, game] = await add(app, z);
  assert.deepEqual([info.kind, info.system, info.files, info.bytes, info.title], ['rom', 'gba', 5, 4096, 'Città']);
  assert.deepEqual([meta(game).romTitle, meta(game).source], ['CITY', '-Città [b1] (E).gba']);
  // An archive in an archive.
  const [, tiny] = await add(app, zip(join(app.dir, 'Wrap.zip'), [['in.zip', readFileSync(zip(join(app.dir, 'in.zip'), [['Tiny.gbc', gb()]]))]]));
  assert.deepEqual([meta(tiny).system, meta(tiny).rom, meta(tiny).romTitle], ['gbc', 'game.gbc', 'TINY']);
});

test('a file that only has the name of a ROM is refused and leaves nothing', async () => {
  const app = make({ player });
  for (const name of ['a.gba', 'b.nds', 'c.gb']) {
    const file = put(join(app.dir, name), Buffer.alloc(name === 'c.gb' ? 20 : 5000));
    await assert.rejects(add(app, file), { code: 'ERR_NOT_A_ROM' });
  }
  await assert.rejects(add(app, put(join(app.dir, 'd.txt'))), { code: 'ERR_NOT_A_GAME' });
  assert.deepEqual(app.engine.listGames(), []);
  assert.deepEqual(readdirSync(join(app.dir, 'data/temp')), []);
});

test('the title from a file name keeps the number of the game, not the version', async () => {
  const app = make({ player });
  for (const [name, title] of [
    ['boundless-black-2-v1.0.9.xdelta', 'Boundless black 2'],
    ['Unbound Official Patch 2.1.1.ups', 'Unbound'],
    ['Luna 2 patch 3.ups', 'Luna 2'],
    ['originhg-4.0.3-EN-1.0.0-RC8.ups', 'Originhg'],
  ])
    assert.equal((await app.engine.inspectZip(put(join(app.dir, name), patch('ok')), name)).title, title);
});

test('a DS game has its icon as cover', async () => {
  const app = make({ player });
  const [, game] = await add(app, put(join(app.dir, 'Two.nds'), nds()));
  const [g] = app.engine.listGames();
  assert.equal(g.cover, join(game, 'cover.png'));
  assert.ok(app.engine.isPicture(g.cover));
  const png = readFileSync(g.cover);
  assert.deepEqual([png.readUInt32BE(16), png.readUInt32BE(20)], [128, 128]);
  const data = inflateSync(png.subarray(41, 41 + png.readUInt32BE(33)));
  const pixel = (x, y) => [...data.subarray(y * 513 + 1 + x * 4, y * 513 + 5 + x * 4)];
  assert.deepEqual([pixel(3, 0), pixel(4, 0), pixel(7, 3), pixel(8, 0), pixel(4, 4)], [
    [0, 0, 0, 0],
    [255, 0, 0, 255],
    [255, 0, 0, 255],
    [0, 0, 0, 0],
    [0, 0, 0, 0],
  ]);
  // No icon, or one outside the file: a game without a cover.
  for (const at of [0, 8000]) assert.ok(!existsSync(join((await add(app, put(join(app.dir, `No${at}.nds`), nds(at))))[1], 'cover.png')));
});

test('a patch makes the hack, a wrong one leaves the game as it was', async () => {
  const app = make({ player, data: 'dati di Niccolò' });
  const rom = gba();
  const [, game] = await add(app, put(join(app.dir, 'Base.gba'), rom));
  const codes = {
    wrong: 'ERR_ROM_WRONG',
    source: 'ERR_ROM_WRONG',
    already: 'ERR_ROM_ALREADY_PATCHED',
    patch: 'ERR_PATCH_DAMAGED',
    io: 'ERR_PATCH_IO',
    broken: 'ERR_PATCH_DAMAGED',
  };
  // A DS ROM still encrypted as on the cartridge: the reason is that, not another version.
  for (const [start, code] of [['0123456789abcdef', 'ERR_ROM_ENCRYPTED'], ['ffdeffe7ffdeffe7', 'ERR_ROM_WRONG']]) {
    const ds = Buffer.concat([nds(), Buffer.alloc(0x6000)]);
    ds.writeUInt32LE(0x4000, 0x20);
    ds.write(start, 0x4000, 'hex');
    const [, two] = await add(app, put(join(app.dir, start + '.nds'), ds));
    for (const word of ['wrong', 'source']) await assert.rejects(apply(app, put(join(app.dir, 'a.xdelta'), patch(word, '\xd6\xc3\xc4\0')), two), { code });
    await assert.rejects(apply(app, put(join(app.dir, 'a.xdelta'), patch('patch', '\xd6\xc3\xc4\0')), two), { code: 'ERR_PATCH_DAMAGED' });
    assert.ok(readFileSync(join(two, 'game.nds')).equals(ds));
  }
  const before = meta(game);
  for (const [word, code] of Object.entries(codes))
    await assert.rejects(apply(app, put(join(app.dir, word + '.ups'), patch(word)), game), { code }, word);
  await assert.rejects(apply(app, put(join(app.dir, 'no.ups'), 'text'), game), { code: 'ERR_NOT_A_PATCH' });
  await assert.rejects(apply(app, zip(join(app.dir, 'no.zip'), [['a.txt', 'x']]), game), { code: 'ERR_NOT_A_PATCH' });
  assert.ok(readFileSync(join(game, 'game.gba')).equals(rom));
  assert.deepEqual(meta(game), before);

  const z = zip(join(app.dir, 'Hack.zip'), [['readme.txt', 'x'], ['Città Nuova Official Patch 2.1.1.ups', patch('ok')]]);
  const info = await app.engine.inspectZip(z, 'Hack.zip');
  assert.deepEqual([info.kind, info.title], ['rompatch', 'Città Nuova']);
  assert.equal(await apply(app, z, game), 1);
  const now = Buffer.concat([rom, Buffer.from('patched')]);
  assert.ok(readFileSync(join(game, 'game.gba')).equals(now));
  const m = meta(game);
  assert.deepEqual(
    [m.title, m.patchName, m.patchSource, m.patchFormat, m.romCrc, m.source],
    ['Città Nuova', 'Città Nuova Official Patch 2.1.1.ups', 'Hack.zip', 'UPS', crc(now), 'Base.gba']
  );
  assert.equal((await app.engine.gameInfo(game)).fp, crc(now));
  // The player's own name for the game stays.
  await app.engine.renameGame(game, 'Mio');
  await apply(app, put(join(app.dir, 'x.xdelta'), patch('ok', '\xd6\xc3\xc4\0')), game);
  assert.deepEqual([meta(game).title, meta(game).patchFormat], ['Mio', 'VCDIFF']);
  assert.deepEqual(readdirSync(game).sort(), ['game.gba', 'retrodex.json']);
  assert.deepEqual(readdirSync(join(app.dir, 'dati di Niccolò/temp')), []);
});

test('language of the DS games from their own words, and the full name of BB2', async () => {
  const app = make({ player });
  const words = { ITA: 'Non sono della città, che anche ', ESP: 'Los que para usted, pero muy ', FRA: 'Vous dans les pour est ', DEU: 'Und der ist nicht das ' };
  for (const [lang, text] of Object.entries({ ...words, none: 'The one who is not with you ' })) {
    const [, game] = await add(app, put(join(app.dir, `Due ${lang === 'none' ? 0 : lang.length + lang.charCodeAt(0)}.nds`), black(text.repeat(20))));
    assert.equal(meta(game).patchLanguage, lang === 'none' ? undefined : lang);
  }
  const [, bb2] = await add(app, put(join(app.dir, 'BB2 DEFINITIVE 1.1.0.nds'), black(words.ITA.repeat(20), 'IMWE')));
  assert.deepEqual([meta(bb2).title, meta(bb2).patchLanguage], ['Boundless Black 2 DEFINITIVE', 'ITA']);
  // Cut short, or another game with those letters: only no language.
  const cut = black(words.ITA.repeat(20)).subarray(0, 8400);
  const [, short] = await add(app, put(join(app.dir, 'BB2.nds'), cut));
  assert.deepEqual([meta(short).title, meta(short).patchLanguage], ['BB2', undefined]);
});

test('the name found for a game is kept, never over the player\'s', async () => {
  const app = make({ player });
  const [, game] = await add(app, put(join(app.dir, 'due.nds'), black('Non sono della città, che anche '.repeat(20))));
  // As an older version left it: no language, a name from the file.
  const old = meta(game);
  delete old.patchLanguage;
  writeFileSync(join(game, 'retrodex.json'), JSON.stringify(old));
  const listed = () => app.engine.listGames()[0];
  assert.deepEqual([listed().headerCode, listed().romCrc, listed().source, listed().described], ['IREO', old.romCrc, 'due.nds', undefined]);
  await app.engine.describeRom(game, 'another', 'No');
  assert.equal(listed().title, 'Due');
  await app.engine.describeRom(game, old.romCrc, 'Nuovo nome');
  assert.deepEqual([listed().title, listed().patchLanguage, listed().described, listed().path], ['Nuovo nome', 'ITA', '1', game]);
  assert.deepEqual({ ...meta(game), title: 0 }, { ...old, title: 0, patchLanguage: 'ITA', described: true });
  await app.engine.renameGame(game, 'Il mio');
  await app.engine.describeRom(game, old.romCrc, 'Altro');
  assert.deepEqual([listed().title, listed().renamed], ['Il mio', '1']);
});

test('the picture filter is kept where the player for GBA and DS games reads it', () => {
  const app = make({ player });
  const { engine } = app;
  assert.deepEqual(engine.listFilters(), ['none', 'smooth', 'lcd', 'crt']);
  assert.equal(engine.getFilter(), 'none');
  engine.setFilter('crt');
  assert.equal(engine.getFilter(), 'crt');
  const file = join(engine.paths.data, 'handheld/filter.txt');
  assert.equal(readFileSync(file, 'utf8'), 'crt');
  engine.setFilter('sharp'); // only on Android
  assert.equal(engine.getFilter(), 'crt');
  writeFileSync(file, 'nonsense');
  assert.equal(engine.getFilter(), 'none');
});

test('it starts with its own folders, and tells when it cannot', async () => {
  const app = make({ player, data: 'dati di Niccolò' });
  const [, game] = await add(app, put(join(app.dir, 'Città.gba'), gba()));
  app.engine.setPreload("$RETRODEX_LANG = 'it'\n$RETRODEX_FIRST_TIME = true\n");
  app.engine.launchGame(game);
  assert.throws(() => app.engine.launchGame(game), /già aperto/);
  assert.deepEqual(await ended(app), { path: game });
  const data = join(app.dir, 'dati di Niccolò');
  const saves = join(data, 'saves', 'Citt_');
  assert.deepEqual(JSON.parse(readFileSync(join(data, 'handheld/arguments.json'), 'utf8')), {
    system: 'gba',
    rom: join(game, 'game.gba'),
    saves,
    copies: join(data, 'save-backups', 'Citt_'),
    data: join(data, 'handheld'),
    title: 'Città',
    lang: 'it',
    keys: 'first',
  });
  assert.deepEqual(app.host.events.filter(([e]) => e !== 'onExtractProgress').map(([e]) => e), ['started', 'onGameOpened', 'ended', 'onGameEnded']);
  // Nothing of the RPG Maker engine; save states are not saves.
  assert.deepEqual(readdirSync(saves).sort(), ['game.sav', 'quick.state']);
  assert.deepEqual((await app.engine.listSaves(game)).map((s) => s.name), ['game.sav']);
  assert.deepEqual(app.engine.listErrorReports(), []);

  await app.engine.renameGame(game, 'Broken');
  app.engine.launchGame(game);
  assert.deepEqual(await ended(app, 2), { path: game, reason: 'No picture on this PC' });
  await app.engine.renameGame(game, 'Crash');
  app.engine.launchGame(game);
  assert.deepEqual(await ended(app, 3), { path: game });
  const reports = app.engine.listErrorReports().map((r) => JSON.parse(r.json).message);
  assert.equal(reports.length, 2);
  assert.match(reports[0], /No picture on this PC/);
  assert.match(reports[1], /code 5/);
});

test('with the subtitles on, the player tells its words', async () => {
  const app = make({ player });
  const [, game] = await add(app, put(join(app.dir, 'Uno.gba'), gba()));
  const seen = [];
  app.engine.host.subtitles = { start: (...pair) => seen.push(pair.join(' ')), stop: () => seen.push('stop'), filter: (text) => text };
  app.engine.paths.species = 'species.txt';
  const told = () => JSON.parse(readFileSync(join(app.engine.paths.data, 'handheld/arguments.json'), 'utf8')).subs;
  app.engine.launchGame(game);
  await ended(app);
  assert.equal(told(), undefined);
  assert.deepEqual(seen, []);
  app.engine.setSubtitles(game, 'on');
  app.engine.setSubtitlesPair(game, 'en fr');
  app.engine.launchGame(game);
  await ended(app, 2);
  assert.equal(told(), 'species.txt');
  assert.deepEqual(seen, ['en fr', 'stop']);
});

test('only the cartridge save is shared, imported and exported', async () => {
  const app = make({ player });
  const [, game] = await add(app, put(join(app.dir, 'Uno: due.gba'.replace(':', '')), gba()));
  await app.engine.renameGame(game, 'Uno: due?');
  const item = (name, text) => ({
    name,
    data: Buffer.from(text).toString('base64'),
    sha: createHash('sha256').update(text).digest('hex'),
  });
  const dir = join(app.dir, 'data/saves/Uno due');
  const now = () => readFileSync(join(dir, 'game.sav'), 'utf8');
  for (const name of ['Game.rxdata', 'quick.state', 'other.sav']) await assert.rejects(app.engine.replaceSaves(game, [item(name, 'x')]), /Not a save/);
  await app.engine.replaceSaves(game, [item('game.sav', 'one')]);
  put(join(dir, 'quick.state'), 'state');
  put(join(dir, 'resume.state'), 'where the game was left');
  assert.equal(now(), 'one');
  assert.deepEqual((await app.engine.listSaves(game)).map((s) => s.name), ['game.sav']);
  assert.ok(!existsSync(join(game, 'game.sav')));

  const footer = '|<--Snip above here to create a raw sav by excluding this DeSmuME savedata footer:';
  const files = ['no.txt', 'big.sav', 'mine.dsv', 'more.srm'].map((f) => join(app.dir, 'in', f));
  put(files[0]);
  put(files[1], Buffer.alloc(16 * 1024 * 1024 + 1));
  put(files[2], 'two' + footer + 'xxxx');
  put(files[3], 'three');
  app.host.picks = [files];
  assert.ok(existsSync(join(dir, 'resume.state')));
  assert.deepEqual(await app.engine.importSaves(game), { imported: ['mine.dsv'], skipped: ['no.txt', 'big.sav', 'more.srm'] });
  assert.equal(now(), 'two');
  assert.equal(readFileSync(join(dir, 'quick.state'), 'utf8'), 'state');
  // It belongs to the save that was replaced.
  assert.ok(!existsSync(join(dir, 'resume.state')));
  // Without an extension, or in a zip: told by its size. A zip of other things is not a save.
  const plain = join(app.dir, 'in/GameSave-1');
  put(plain, Buffer.alloc(1024 * 1024, 7));
  app.host.picks = [[plain]];
  assert.deepEqual(await app.engine.importSaves(game), { imported: ['GameSave-1'], skipped: [] });
  assert.equal(readFileSync(join(dir, 'game.sav')).length, 1024 * 1024);
  const zipped = zip(join(app.dir, 'in/save.zip'), [['readme.txt', 'hello'], ['__MACOSX/._a.sav', 'no'], ['a/game.sav', 'zipped']]);
  const others = zip(join(app.dir, 'in/other.zip'), [['readme.txt', 'hello'], ['x.gba', Buffer.alloc(32768)]]);
  const quick = put(join(app.dir, 'in/quick.svs'), Buffer.alloc(1_900_000));
  app.host.picks = [[others, quick, zipped]];
  assert.deepEqual(await app.engine.importSaves(game), { imported: ['save.zip'], skipped: ['other.zip', 'quick.svs'] });
  assert.equal(now(), 'zipped');
  await app.engine.replaceSaves(game, [item('game.sav', 'one')]);
  app.host.picks = [[files[2]]];
  await app.engine.importSaves(game);
  assert.equal(now(), 'two');

  const copies = join(app.dir, 'data/save-backups/Uno due');
  assert.equal(readFileSync(join(copies, readdirSync(copies)[0], 'game.sav'), 'utf8'), 'one');

  const out = join(app.dir, 'out');
  mkdirSync(out);
  app.host.picks = [[out]];
  assert.deepEqual(await app.engine.exportSaves(game), { exported: ['Uno due.sav'] });
  assert.equal(readFileSync(join(out, 'Uno due.sav'), 'utf8'), 'two');
  await app.engine.deleteGame(game);
  assert.ok(!existsSync(game) && !existsSync(dir));
  assert.equal((await app.engine.listSaveCopies(game).catch(() => []))[0], undefined);
  // Added again: the save of before is offered.
  const [, again] = await add(app, put(join(app.dir, 'Uno due.gba'), gba()));
  assert.equal(again, game);
  assert.deepEqual(await app.engine.listSaves(again), []);
  await app.engine.restoreSaveCopy(again, (await app.engine.listSaveCopies(again))[0].id);
  assert.equal(now(), 'two');
});

test('the two kinds of games do not mix', async () => {
  const app = make({ player });
  const rpg = await install(app, GAME());
  const [, rom] = await add(app, put(join(app.dir, 'Uno.gba'), gba()));
  assert.deepEqual(app.engine.listGames().map((g) => g.system), ['rgss', 'gba']);
  await assert.rejects(apply(app, put(join(app.dir, 'p.ups'), patch('ok')), rpg), { code: 'ERR_PATCH_DATA' });
  await assert.rejects(app.engine.replaceSaves(rpg, [{ name: 'game.sav', data: '', sha: createHash('sha256').digest('hex') }]), /Not a save/);
  // A folder that says it is something else is not a game.
  writeFileSync(join(rom, 'retrodex.json'), '{"system":"toString"}');
  assert.equal(app.engine.listGames().length, 1);
});
