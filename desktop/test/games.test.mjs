// Import of games and patches.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';

import { GAME, install, make, put, root, scripts, seven, zip } from './helpers.mjs';

after(() => rmSync(root, { recursive: true, force: true }));
const here = dirname(fileURLToPath(import.meta.url));

test('fingerprints are the same as on the phones', async () => {
  const T = join(here, '../../modules/retrodex-engine/test/cloud');
  const { engine, dir } = make();
  const games = join(dir, 'data/games');
  execFileSync('ruby', [join(T, 'make-games.rb'), games]);
  for (const line of readFileSync(join(T, 'expected.txt'), 'utf8').trim().split('\n')) {
    const [name, fp] = line.split(' ');
    if (!existsSync(join(games, name, 'Game.ini'))) put(join(games, name, 'Game.ini'), '[Game]\n');
    assert.equal((await engine.gameInfo(join(games, name))).fp, fp, name);
  }
});

test('a game in a folder is imported whole, with accents in the names', async () => {
  const app = make();
  const path = await install(app, [...GAME('Prova v1/'), ['Prova v1/Graphics/Pokè.png', 'utf8']]);
  assert.equal(readFileSync(join(path, 'Graphics/Pokè.png'), 'utf8'), 'utf8');
  const [g] = app.engine.listGames();
  assert.equal(g.title, 'Prova: Rossa');
  assert.equal(g.path, path);
  assert.ok(g.cover.endsWith('title.png'));
  assert.ok(app.engine.isPicture(g.cover));
  assert.ok(!app.engine.isPicture(join(path, 'Game.ini')));
  assert.ok(!app.engine.isPicture(join(path, '../../../secret.png')));
  // DOS names (code page 437): è is 0x8A. The old 7-Zip of npm does not know them on Linux.
  if (process.platform === 'win32') {
    const old = await install(app, [...GAME(), [Buffer.from([0x50, 0x8a, 0x2e, 0x74, 0x78, 0x74]), 'dos']], 'Old.zip');
    assert.equal(readFileSync(join(old, 'Pè.txt'), 'utf8'), 'dos');
  }
  // The same name again: another folder, never on top of the first one.
  assert.match(await install(app, GAME()), /Prova 2$/);
  assert.deepEqual(readdirSync(join(app.dir, 'data/temp')), []);
});

test('a game whose program is not called Game gets the usual names', async () => {
  const app = make();
  const ini = '[Game]\r\nLibrary=RGSS102E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Pokemon Uranium\r\n';
  const files = [
    ['Uranium/Uranium.ini', ini],
    ['Uranium/Uranium.exe', 'x'],
    ['Uranium/Uranium.rgssad', 'archive'],
    ['Uranium/Graphics/Titles/title.png', 'png'],
  ];
  const path = await install(app, files, 'Uranium.zip');
  assert.equal(readFileSync(join(path, 'Game.ini'), 'latin1'), ini);
  assert.equal(readFileSync(join(path, 'Uranium.ini'), 'latin1'), ini);
  assert.equal(readFileSync(join(path, 'Game.rgssad'), 'utf8'), 'archive');
  assert.ok(!existsSync(join(path, 'Uranium.rgssad')));
  assert.equal(app.engine.listGames()[0].title, 'Pokemon Uranium');
  // Its patch brings the game's own names again.
  const patch = zip(join(app.dir, 'p.zip'), [['patch/Uranium.rgssad', 'new archive']]);
  await app.engine.applyPatch(patch, 'p.zip', 0, path);
  assert.equal(readFileSync(join(path, 'Game.rgssad'), 'utf8'), 'new archive');
  assert.ok(!existsSync(join(path, 'Uranium.rgssad')));
  // From its folder, by its program: nothing changes there.
  const folder = join(app.dir, 'here/Uranium');
  for (const [name, text] of files) put(join(app.dir, 'here', name), text);
  const picked = app.engine.picked(join(folder, 'Uranium.exe'));
  assert.equal(picked.uri, folder);
  const second = await app.engine.importZip(picked.uri, picked.name);
  assert.ok(existsSync(join(second, 'Game.rgssad')));
  assert.deepEqual(readdirSync(folder).sort(), ['Graphics', 'Uranium.exe', 'Uranium.ini', 'Uranium.rgssad']);
  // Without an archive its .exe tells; any other .ini does not make a game.
  const plain = [['A.ini', ini], ['A.exe', 'x'], ['Data/Scripts.rxdata', 's'], ['mkxp.json', '{ "execName": "A" }']];
  const third = await install(app, plain, 'A.zip');
  assert.equal(readFileSync(join(third, 'mkxp.json'), 'utf8'), '{ "execName": "Game" }');
  const other = zip(join(app.dir, 'o.zip'), [['Setup.ini', '[x]'], ['Data/Scripts.rxdata', 's']]);
  assert.equal((await app.engine.inspectZip(other, 'o.zip')).kind, 'files');
});

test('an archive inside an archive is opened, a wrong one is refused', async () => {
  const app = make();
  const inner = readFileSync(zip(join(app.dir, 'i/Gioco.zip'), GAME()));
  const patch = readFileSync(zip(join(app.dir, 'i/Patch.zip'), [['Data/a.dat', 'n'.repeat(9000)]]));
  const z = zip(join(app.dir, 'Wrap.zip'), [
    ['readme.txt', 'x'],
    ['Patch ITA by someone.zip', patch],
    ['Gioco.zip', inner],
  ]);
  assert.equal((await app.engine.prepareZip(z, 0, 'game')).inner, 'Gioco.zip');
  assert.equal((await app.engine.inspectZip(z, 'Wrap.zip')).kind, 'game');
  assert.equal((await app.engine.prepareZip(z, 0, 'patch')).inner, 'Patch ITA by someone.zip');
  const info = await app.engine.inspectZip(z, 'Wrap.zip');
  assert.deepEqual([info.kind, info.language, info.author], ['files', 'ITA', 'someone']);
  app.engine.releaseZip(z);
  const cut = put(join(app.dir, 'cut.zip'), readFileSync(z).subarray(0, 4000));
  await assert.rejects(app.engine.prepareZip(cut, 0, 'game'), { code: 'ERR_ZIP_INCOMPLETE' });
  const none = zip(join(app.dir, 'none.zip'), [['a.bin', 'x']]);
  await assert.rejects(app.engine.importZip(none, 'none.zip'), { code: 'ERR_NOT_A_GAME' });
  const locked = join(app.dir, 'locked.7z');
  execFileSync(seven, ['a', '-psecret', '-mhe=on', locked, join(app.dir, 'i/Gioco.zip')], { stdio: 'ignore' });
  await assert.rejects(app.engine.prepareZip(locked, 0, 'game'), { code: 'ERR_ZIP_PASSWORD' });
  assert.deepEqual(app.engine.listGames(), []);
});

test('nothing is written or read outside the games', async () => {
  const app = make();
  await install(app, [...GAME(), ['../../../evil.txt', 'x']]).catch(() => {});
  for (const f of readdirSync(root, { recursive: true }).filter((n) => n.endsWith('evil.txt')))
    assert.match(f, /data[\\/](games|temp)[\\/]/);
  // Every function goes through the same check: tried here with one that only reads.
  for (const path of ['..', '../..', app.dir, join(app.dir, 'data/games'), join(app.dir, 'data/games/x/..')])
    await assert.rejects(app.engine.gameInfo(path), /Not a game/);
});

test('a patch replaces files whatever their letter case', async () => {
  const app = make();
  const game = await install(app, GAME());
  const before = (await app.engine.gameInfo(game)).fp;
  const z = zip(join(app.dir, 'Prova ITA by itsX.zip'), [
    ['Patch/data/scripts.rxdata', scripts('p 2')],
    ['Patch/Data/new.dat', 'n'],
  ]);
  assert.equal(await app.engine.applyPatch(z, 'Prova ITA by itsX.zip', 0, game), 2);
  assert.deepEqual(readdirSync(join(game, 'Data')).sort(), ['Scripts.rxdata', 'new.dat']);
  assert.notEqual((await app.engine.gameInfo(game)).fp, before);
  const [g] = app.engine.listGames();
  assert.deepEqual([g.patchLanguage, g.patchAuthor], ['ITA', 'itsX']);
  const setup = zip(join(app.dir, 'setup.zip'), [['install.bat', 'x']]);
  await assert.rejects(app.engine.applyPatch(setup, 'setup.zip', 0, game), { code: 'ERR_PATCH_INSTALLER' });
  const out = zip(join(app.dir, 'out.zip'), [['../../Data/Scripts.rxdata', 'x']]);
  await assert.rejects(app.engine.applyPatch(out, 'out.zip', 0, game), { code: 'ERR_ZIP_INCOMPLETE' });
});

test("a translation for the game's own patch folder, with its installer beside it", async () => {
  const app = make();
  const own = [['patch/words.dat', 'words'], ['patch/Init/words.rb', 'init'], ['patch/Mods/words.rb', 'mods']];
  const papers = [['install.ps1', 'x'], ['README.md', 'x'], ['LICENSE', 'x'], ['docs/HOW.md', 'x']];
  for (const [i, top] of ['', 'A translation/'].entries()) {
    // With the empty "patch" folder of the game (that also has a README) and without it.
    const files = i ? GAME() : [...GAME(), ['README.md', 'of the game'], ['patch/keep.txt', 'kept']];
    const game = await install(app, files, `Own ${i}.zip`);
    const before = readdirSync(game);
    const z = zip(join(app.dir, `own${i}.zip`), [...papers, ...own].map(([n, d]) => [top + n, d]));
    assert.equal((await app.engine.inspectZip(z, 'Words ITA.zip')).kind, 'files');
    assert.equal(await app.engine.applyPatch(z, 'Words ITA.zip', 0, game), 3);
    for (const [n, d] of own) assert.equal(readFileSync(join(game, n), 'utf8'), d);
    assert.deepEqual(readdirSync(game).sort(), [...new Set([...before, 'patch'])].sort());
    if (!i) {
      assert.equal(readFileSync(join(game, 'README.md'), 'utf8'), 'of the game');
      assert.equal(readFileSync(join(game, 'patch/keep.txt'), 'utf8'), 'kept');
    }
    // Only the installer, or a "patch" folder the game would not read: refused as before.
    for (const only of [papers, [...papers, ['patch/words.dat', 'words']]]) {
      const bad = zip(join(app.dir, 'only.zip'), only.map(([n, d]) => [top + n, d]));
      assert.equal((await app.engine.inspectZip(bad, 'only.zip')).kind, 'installer');
      await assert.rejects(app.engine.applyPatch(bad, 'only.zip', 0, game), { code: 'ERR_PATCH_INSTALLER' });
    }
    // A whole game with its own "patch" folder is still a game.
    const whole = zip(join(app.dir, 'whole.zip'), [...GAME(top), ...own.map(([n, d]) => [top + n, d]), [top + 'Game.exe', 'x']]);
    assert.equal((await app.engine.inspectZip(whole, 'whole.zip')).kind, 'game');
  }
});
