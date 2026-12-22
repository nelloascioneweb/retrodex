// Saves, start of a game and sign-in.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { chmodSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, utimesSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { after, test } from 'node:test';

import { Login } from './dist/login.mjs';
import { ENGINE_EXE, GAME, install, make, put, root } from './helpers.mjs';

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
  assert.ok(!existsSync(dir) && !existsSync(copies));
});

test('saves of Game.exe are offered once, and only to a game without saves', async () => {
  const app = make();
  const game = await install(app, GAME());
  assert.equal(await app.engine.outsideSaves(game), null);
  const file = put(join(app.outside, 'Prova Rossa/Game.rxdata'), 'from the exe');
  utimesSync(file, new Date(1e12), new Date(1e12));
  assert.deepEqual(await app.engine.outsideSaves(game), { savedAt: 1e12 });
  await app.engine.takeOutsideSaves(game);
  assert.equal(await text(app, game, 'Game.rxdata'), 'from the exe');
  assert.equal(readFileSync(file, 'utf8'), 'from the exe');
  assert.equal(await app.engine.outsideSaves(game), null);
});

test('a game starts with its own folders and says when it ends', { skip: process.platform === 'win32' }, async () => {
  const engine = join(root, 'engine');
  put(
    join(engine, ENGINE_EXE),
    // The app makes room (started) only when the game's window is open.
    '#!/bin/sh\necho "$RETRODEX_GAME_DIR" > "$RETRODEX_SAVE_DIR/seen"\necho "[Retrodex] preload active: x"\necho boom >&2\nexit $(cat "$RETRODEX_GAME_DIR/code")\n'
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
