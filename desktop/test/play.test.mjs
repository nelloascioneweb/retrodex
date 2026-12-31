// Saves, start of a game and sign-in.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { chmodSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, utimesSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { after, test } from 'node:test';

import { Login } from './dist/login.mjs';
import { ENGINE_EXE, GAME, install, make, put, root, zip } from './helpers.mjs';

after(() => rmSync(root, { recursive: true, force: true }));
const item = (name, text) => ({
  name,
  data: Buffer.from(text).toString('base64'),
  sha: createHash('sha256').update(text).digest('hex'),
});
const text = async (app, game, name) => Buffer.from(await app.engine.readSave(game, name), 'base64').toString();

test('saves are found, replaced with a copy, and never by a damaged download', async () => {
  const app = make();
  const game = await install(app, [...GAME(), ['Example.rxdata', 'of the game']]);
  assert.deepEqual(await app.engine.listSaves(game), []);
  const dir = join(app.dir, 'data/saves/Prova');
  put(join(dir, 'Game.rxdata'), 'one');
  put(join(dir, 'Game_2.rxdata'), 'two');
  assert.deepEqual((await app.engine.listSaves(game)).map((s) => s.name), ['Game.rxdata', 'Game_2.rxdata']);
  await assert.rejects(app.engine.replaceSaves(game, [{ ...item('Game.rxdata', 'new'), sha: '00' }]), /Damaged/);
  await assert.rejects(app.engine.replaceSaves(game, [item('../Game.rxdata', 'new')]), /Not a save/);
  await assert.rejects(app.engine.replaceSaves(game, []), /No saves/);
  assert.equal(readFileSync(join(dir, 'Game.rxdata'), 'utf8'), 'one');
  await app.engine.replaceSaves(game, [item('Game.rxdata', 'new')]);
  assert.equal(await text(app, game, 'Game.rxdata'), 'new');
  assert.equal((await app.engine.listSaves(game)).length, 1);
  const copies = join(app.dir, 'data/save-backups/Prova');
  assert.deepEqual(readdirSync(join(copies, readdirSync(copies)[0])).sort(), ['Game.rxdata', 'Game_2.rxdata']);
  // Exported and imported by hand.
  const out = join(app.dir, 'export');
  mkdirSync(out);
  app.host.picks = [[out], [put(join(app.dir, 'in/Game_3.rxdata'), 'three'), put(join(app.dir, 'in/no.txt'))]];
  assert.deepEqual(await app.engine.exportSaves(game), { exported: ['Game.rxdata'] });
  assert.deepEqual(await app.engine.importSaves(game), { imported: ['Game_3.rxdata'], skipped: ['no.txt'] });
  assert.equal((await app.engine.listSaves(game)).length, 2);
  await app.engine.deleteGame(game);
  assert.ok(!existsSync(dir) && existsSync(copies));
});

test('safety copies: made before playing, back in use when asked', async () => {
  const app = make();
  const game = await install(app, GAME());
  const file = join(app.dir, 'data/saves/Prova/Game.rxdata');
  // No engine here: the game does not start, the copy is made all the same.
  const play = async () => {
    try {
      app.engine.launchGame(game);
    } catch {}
    while (app.engine.isRunning()) await new Promise((r) => setTimeout(r, 5));
  };
  await play();
  assert.deepEqual(await app.engine.listSaveCopies(game), []);
  put(file, 'forty hours');
  await play();
  await play();
  assert.equal((await app.engine.listSaveCopies(game)).length, 1);
  writeFileSync(file, 'half');
  const [copy] = await app.engine.listSaveCopies(game);
  assert.deepEqual(copy.names, ['Game.rxdata']);
  await app.engine.restoreSaveCopy(game, copy.id);
  assert.equal(readFileSync(file, 'utf8'), 'forty hours');
  assert.equal((await app.engine.listSaveCopies(game)).length, 2);
  await assert.rejects(app.engine.restoreSaveCopy(game, '../Prova'), /No copy/);
  // The last six, and the last one of each of seven days.
  const copies = join(app.dir, 'data/save-backups/Prova');
  for (let day = 1; day <= 12; day++) for (const n of [0, 1]) put(join(copies, String(1.7e12 + day * 86_400_000 + n), 'Game.rxdata'), `${day}.${n}`);
  for (const id of readdirSync(copies)) if (Number(id) > 1.75e12) rmSync(join(copies, id), { recursive: true });
  writeFileSync(file, 'today');
  await play();
  assert.equal((await app.engine.listSaveCopies(game)).length, 9);
});

test('a patch that brings a save of its own never takes the place of the player\'s', async () => {
  const app = make();
  const game = await install(app, GAME());
  // An old game: it saves next to Game.ini.
  const file = put(join(game, 'Game.rxdata'), 'forty hours');
  const later = new Date(Date.now() + 120_000);
  utimesSync(file, later, later);
  assert.equal((await app.engine.listSaves(game)).length, 1);
  const z = zip(join(app.dir, 'patch.zip'), [['Data/Map001.rxdata', 'translated'], ['Game.rxdata', 'of the patch']]);
  await app.engine.prepareZip(z, 1, 'patch');
  await app.engine.applyPatch(z, 'patch.zip', 1, game);
  assert.equal(readFileSync(join(game, 'Data/Map001.rxdata'), 'utf8'), 'translated');
  assert.equal(readFileSync(file, 'utf8'), 'forty hours');
  assert.equal(await text(app, game, 'Game.rxdata'), 'forty hours');
});

test('a save goes where the game reads it, whatever the clock says', async () => {
  const app = make();
  const game = await install(app, [...GAME(), ['Sample.rxdata', 'of the game']]);
  // Only in the save folder, for a game that reads next to Game.ini (seen on Android on 22/12/2026).
  put(join(app.dir, 'data/saves/Prova/Game.rxdata'), 'left');
  await app.engine.replaceSaves(game, [item('Game.rxdata', 'cloud'), item('Game_1.rxdata', 'slot')]);
  assert.equal(readFileSync(join(game, 'Game.rxdata'), 'utf8'), 'cloud');
  await app.engine.replaceSaves(game, [item('Game.rxdata', 'cloud')]);
  assert.deepEqual((await app.engine.listSaves(game)).map((s) => s.name), ['Game.rxdata']);
  // A patch with a save of its own, when both places have the player's.
  const z = zip(join(app.dir, 'patch.zip'), [['Data/Map001.rxdata', 'translated'], ['Game.rxdata', 'of the patch']]);
  await app.engine.prepareZip(z, 1, 'patch');
  await app.engine.applyPatch(z, 'patch.zip', 1, game);
  assert.equal(readFileSync(join(game, 'Game.rxdata'), 'utf8'), 'cloud');
  // The clock of the PC goes back, and the other file comes from the future.
  const file = put(join(game, 'Game.rxdata'), 'played');
  const [past, future] = [new Date(Date.now() - 864e5), new Date(Date.now() + 864e5)];
  utimesSync(file, past, past);
  utimesSync(join(app.dir, 'data/saves/Prova/Game.rxdata'), future, future);
  assert.equal(await text(app, game, 'Game.rxdata'), 'played');
  // Put back today, played with the clock behind, then the clock put right.
  await app.engine.replaceSaves(game, [item('Game.rxdata', 'put back')]);
  writeFileSync(file, 'played after');
  utimesSync(file, past, past);
  assert.equal(await text(app, game, 'Game.rxdata'), 'played after');
  await app.engine.prepareZip(z, 1, 'patch');
  await app.engine.applyPatch(z, 'patch.zip', 1, game);
  assert.equal(await text(app, game, 'Game.rxdata'), 'played after');
});

test('the saves of a game in a folder are found, the last playthrough only', async () => {
  const app = make();
  const game = await install(app, [...GAME(), ['Example.rxdata', 'of the game']]);
  const old = put(join(app.outside, 'Prova Rossa/Game.rxdata'), 'old');
  utimesSync(old, new Date(1e12), new Date(1e12));
  const folder = join(app.dir, 'home/Giochi/Prova v1');
  for (const [name, data] of GAME()) put(join(folder, name), data);
  put(join(folder, 'Example.rxdata'), 'of the game');
  put(join(app.dir, 'home/Giochi/Altro/Game.ini'), '[Game]\nTitle=Altro\n');
  put(join(app.dir, 'home/Giochi/Altro/Game.rxdata'), 'of another game');
  // Only the copy that came with the game: not a save of the player.
  assert.deepEqual(await app.engine.outsideSaves(game, 'asked'), { savedAt: 1e12, place: join('Prova Rossa', 'Game.rxdata') });
  const last = put(join(folder, 'Game_2.rxdata'), 'last');
  utimesSync(last, new Date(1.1e12), new Date(1.1e12));
  // Before playing only the usual places, to start at once.
  assert.equal((await app.engine.outsideSaves(game, 'play')).savedAt, 1e12);
  assert.deepEqual(await app.engine.outsideSaves(game, 'asked'), { savedAt: 1.1e12, place: join('Prova v1', 'Game_2.rxdata') });
  await app.engine.takeOutsideSaves(game);
  assert.deepEqual((await app.engine.listSaves(game)).map((s) => s.name), ['Game_2.rxdata']);
  await assert.rejects(app.engine.takeOutsideSaves(game), /No saves found/);
  // Asked again, also with a save here: the one of now stays among the copies.
  put(join(folder, 'Game_2.rxdata'), 'later');
  assert.equal(await app.engine.outsideSaves(game, 'added'), null);
  assert.ok(await app.engine.outsideSaves(game, 'asked'));
  await app.engine.takeOutsideSaves(game);
  assert.equal(await text(app, game, 'Game_2.rxdata'), 'later');
  const copies = join(app.dir, 'data/save-backups/Prova');
  assert.equal(readFileSync(join(copies, readdirSync(copies)[0], 'Game_2.rxdata'), 'utf8'), 'last');
});

test("a game's own data left next to Game.ini is not a save", async () => {
  const app = make();
  const game = await install(app, GAME());
  const folder = join(app.dir, 'home/Giochi/Prova v1');
  for (const [name, data] of GAME()) put(join(folder, name), data);
  for (const name of ['Scripts.rxdata', 'Map012.rxdata', 'MapInfos.rxdata', 'System.rvdata2']) put(join(folder, name), 'of the older version');
  assert.equal(await app.engine.outsideSaves(game, 'added'), null);
  assert.equal(await app.engine.outsideSaves(game, 'asked'), null);
  // With a real save there, only that one comes in.
  put(join(folder, 'Game.rxdata'), 'mine');
  assert.ok(await app.engine.outsideSaves(game, 'asked'));
  await app.engine.takeOutsideSaves(game);
  assert.deepEqual((await app.engine.listSaves(game)).map((s) => s.name), ['Game.rxdata']);
});

test('a game that is already in a folder is added from its Game.exe, with its saves', async () => {
  const app = make();
  const folder = join(app.dir, 'Prova v2.1');
  for (const [name, data] of GAME()) put(join(folder, name), data);
  put(join(folder, 'Game.exe'));
  const save = put(join(folder, 'Game.rxdata'), 'mine');
  utimesSync(save, new Date(1e12), new Date(1e12));
  for (const path of [join(folder, 'Game.exe'), folder]) {
    const picked = app.engine.picked(path);
    assert.deepEqual([picked.uri, picked.name], [folder, 'Prova v2.1']);
    const { size, inner } = await app.engine.prepareZip(picked.uri, picked.size, 'game');
    assert.deepEqual([size, inner], [picked.size, null]);
    assert.equal((await app.engine.inspectZip(picked.uri, picked.name)).kind, 'game');
    const game = await app.engine.importZip(picked.uri, picked.name);
    assert.ok(existsSync(join(game, 'Data/Scripts.rxdata')));
    assert.deepEqual(await app.engine.listSaves(game), []);
    assert.equal((await app.engine.outsideSaves(game, 'play')).savedAt, 1e12);
    await app.engine.takeOutsideSaves(game);
    assert.equal(await text(app, game, 'Game.rxdata'), 'mine');
  }
  assert.equal(readFileSync(save, 'utf8'), 'mine');
  const none = join(app.dir, 'empty');
  mkdirSync(none);
  await assert.rejects(app.engine.prepareZip(app.engine.picked(none).uri, 0, 'game'), { code: 'ERR_NOT_A_GAME' });
});

test('saves of Game.exe are offered once, and only to a game without saves', async () => {
  const app = make();
  const game = await install(app, GAME());
  assert.equal(await app.engine.outsideSaves(game), null);
  const file = put(join(app.outside, 'Prova Rossa/Game.rxdata'), 'from the exe');
  utimesSync(file, new Date(1e12), new Date(1e12));
  assert.deepEqual(await app.engine.outsideSaves(game), { savedAt: 1e12, place: join('Prova Rossa', 'Game.rxdata') });
  await app.engine.takeOutsideSaves(game);
  assert.equal(await text(app, game, 'Game.rxdata'), 'from the exe');
  assert.equal(readFileSync(file, 'utf8'), 'from the exe');
  assert.equal(await app.engine.outsideSaves(game), null);
});

test("Rejuvenation's saves are found in the folder its scripts use, and only copied", async () => {
  const app = make();
  const ini = (title) => GAME().map(([n, d]) => [n, n === 'Game.ini' ? `[Game]\nTitle=${title}\n` : d]);
  const game = await install(app, ini('Pokemon Rejuvenation 14.0'), 'Rejuvenation.zip');
  const other = await install(app, ini('Pokemon Rejuvenated'), 'Other.zip');
  put(join(app.outside, 'Pokemon Reborn/Game.rxdata'), 'of another game');
  assert.equal(await app.engine.outsideSaves(game), null);
  const files = ['one', 'two'].map((text, i) => {
    const file = put(join(app.outside, 'Rejuv', i ? 'Game_2.rxdata' : 'Game.rxdata'), text);
    utimesSync(file, new Date(1e12 + i), new Date(1e12 + i));
    return file;
  });
  const settings = put(join(app.outside, 'Rejuv/Settings.dat'), 'settings');
  assert.equal(await app.engine.outsideSaves(other), null);
  assert.ok(await app.engine.outsideSaves(game));
  await app.engine.takeOutsideSaves(game);
  assert.deepEqual((await app.engine.listSaves(game)).map((s) => s.name).sort(), ['Game.rxdata', 'Game_2.rxdata']);
  assert.equal(await text(app, game, 'Game.rxdata'), 'one');
  // The originals stay as they were.
  assert.deepEqual(files.map((f) => [readFileSync(f, 'utf8'), Math.round(statSync(f).mtimeMs)]), [['one', 1e12], ['two', 1e12 + 1]]);
  assert.equal(readFileSync(settings, 'utf8'), 'settings');
  // A game with a save here is never offered another one, also when that is newer.
  put(files[0], 'newer');
  for (const when of ['play', 'added']) assert.equal(await app.engine.outsideSaves(game, when), null);
  assert.equal(await text(app, game, 'Game.rxdata'), 'one');
});

test('the open game can be closed from the app, also when it does not answer', { skip: process.platform === 'win32' }, async () => {
  const engine = join(root, 'engine-open');
  const play = (does) => {
    put(join(engine, ENGINE_EXE), `#!/usr/bin/env node\nprocess.on('SIGTERM', () => { ${does} });\nconsole.log('GL Renderer  : Test card\\n[Retrodex] preload active: x' + '.'.repeat(9000));\nsetInterval(() => {}, 1000);\n`);
    chmodSync(join(engine, ENGINE_EXE), 0o755);
  };
  play('process.exit(0)');
  const app = make({ engine, patience: 700 });
  const game = await install(app, GAME());
  const close = async () => {
    app.host.events.length = 0;
    app.engine.launchGame(game);
    while (!app.host.events.some(([e]) => e === 'onGameOpened')) await new Promise((r) => setTimeout(r, 20));
    assert.throws(() => app.engine.launchGame(game), (e) => e.code === 'ERR_GAME_RUNNING');
    const from = Date.now();
    await app.engine.closeGame();
    assert.equal(app.engine.isRunning(), false);
    // It ends as any other time: the Library comes back, with nothing wrong to tell.
    assert.deepEqual(app.host.events.slice(-2), [['ended'], ['onGameEnded', { path: game }]]);
    return Date.now() - from;
  };
  await close();
  assert.deepEqual(app.engine.listErrorReports(), []);
  play('');
  assert.ok((await close()) >= 700);
  const [r] = app.engine.listErrorReports();
  assert.match(JSON.parse(r.json).message, /did not answer/);
  assert.match(JSON.parse(r.json).log_tail, /^GL Renderer  : Test card\n/);
  await app.engine.closeGame(); // Nothing open: nothing to do.
});

test('a game starts with its own folders and says when it ends', { skip: process.platform === 'win32' }, async () => {
  const engine = join(root, 'engine');
  put(
    join(engine, ENGINE_EXE),
    // The app makes room (started) only when the game's window is open.
    '#!/bin/sh\necho "$RETRODEX_GAME_DIR" > "$RETRODEX_SAVE_DIR/seen"\necho "$RETRODEX_FILTER" > "$RETRODEX_SAVE_DIR/filter"\nprintf crt > "$RETRODEX_FILTER_FILE"\necho "[Retrodex] preload active: x"\necho boom >&2\nexit $(cat "$RETRODEX_GAME_DIR/code")\n'
  );
  chmodSync(join(engine, ENGINE_EXE), 0o755);
  const app = make({ engine });
  assert.ok(app.engine.isEngineInstalled());
  const game = await install(app, [...GAME(), ['code', '0']]);
  const run = async () => {
    app.host.events.length = 0;
    app.engine.setPreload("$RETRODEX_LANG = 'it'\n# preload");
    app.engine.launchGame(game);
    assert.throws(() => app.engine.launchGame(game), /già aperto/);
    while (!app.host.events.some(([e]) => e === 'onGameEnded')) await new Promise((r) => setTimeout(r, 20));
  };
  await run();
  assert.deepEqual(app.host.events, [['started'], ['onGameOpened', { path: game }], ['ended'], ['onGameEnded', { path: game }]]);
  assert.equal(readFileSync(join(app.dir, 'data/saves/Prova/seen'), 'utf8').trim(), game);
  // The picture filter goes in, and the one chosen in the game comes out.
  assert.equal(readFileSync(join(app.dir, 'data/saves/Prova/filter'), 'utf8').trim(), 'none');
  assert.equal(app.engine.getFilter(), 'crt');
  assert.match(
    readFileSync(join(app.dir, 'data/retrodex-preload.rb'), 'utf8'),
    /^\$RETRODEX_DESKTOP = true\n\$RETRODEX_SCREEN = \[1920, 1040\]\n\$RETRODEX_LANG = 'it'\n/
  );
  assert.deepEqual(app.engine.listErrorReports(), []);
  writeFileSync(join(game, 'code'), '3');
  await run();
  const [r] = app.engine.listErrorReports();
  assert.match(JSON.parse(r.json).message, /code 3/);
  assert.match(JSON.parse(r.json).log_tail, /boom/);
  app.engine.deleteErrorReport(r.id);
  // What the player writes about this game goes with its last log.
  app.engine.saveErrorReport(JSON.stringify({ kind: 'user_report', message: 'Too dark', game_path: game }));
  app.engine.saveErrorReport(JSON.stringify({ kind: 'user_report', message: 'Other', game_path: game + '2' }));
  const said = app.engine.listErrorReports().map((x) => JSON.parse(x.json)).sort((a, b) => (a.message < b.message ? 1 : -1));
  assert.match(said[0].log_tail, /boom/);
  assert.equal(said[1].log_tail, undefined);
  for (const x of app.engine.listErrorReports()) app.engine.deleteErrorReport(x.id);
  assert.deepEqual(app.engine.listErrorReports(), []);
  // A PC without a graphics card: the engine's words reach the page.
  put(join(engine, ENGINE_EXE), '#!/bin/sh\necho "[Retrodex] cannot start: OpenGL 2.0 is required" >&2\n');
  await run();
  assert.deepEqual(app.host.events, [['ended'], ['onGameEnded', { path: game, reason: 'OpenGL 2.0 is required' }]]);
});

test('the sign-in comes back to this PC', async () => {
  let shown = 0;
  let opened = '';
  const login = new Login(
    async (u) => void (opened = u),
    () => shown++
  );
  const start = 'https://x.test/auth/start?redirect=http%3A%2F%2F127.0.0.1%3A0%2Fauth&a=1';
  const back = login.start(start, 'it-IT');
  while (!opened) await new Promise((r) => setTimeout(r, 5));
  const to = new URL(opened).searchParams.get('redirect');
  assert.equal((await fetch(new URL('/other', to))).status, 404);
  assert.match(await (await fetch(to + '?code=u.123')).text(), /tornare a Retrodex/);
  assert.match(await back, /\/auth\?code=u\.123$/);
  assert.equal(shown, 1);
  const second = login.start(start, 'it');
  login.cancel();
  assert.equal(await second, null);
});
