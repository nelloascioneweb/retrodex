// Invented games and archives for the tests. Everything stays in one temporary folder.
import { chmodSync, mkdirSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import sevenBin from '7zip-bin';

import { Engine } from './dist/engine.mjs';
import { scripts, zip } from './zip.mjs';

export { scripts, zip };

// The Linux 7-Zip writes accents only in a UTF-8 session.
process.env.LC_ALL ??= 'C.UTF-8';
export const root = mkdtempSync(join(tmpdir(), 'retrodex-'));
/** The app ships the full 7-Zip; the one of npm (older, no .rar) is enough here. */
export const seven = process.env.RETRODEX_7Z || sevenBin.path7za;
if (!process.env.RETRODEX_7Z && process.platform !== 'win32') chmodSync(seven, 0o755);

export const put = (path, data = 'x') => (mkdirSync(dirname(path), { recursive: true }), writeFileSync(path, data), path);

/** Where the app looks for the program that plays the games. */
export const ENGINE_EXE = process.platform === 'darwin' ? 'Retrodex.app/Contents/MacOS/Retrodex' : 'mkxp-z.exe';

let count = 0;
export function make(options = {}) {
  const dir = join(root, `app${++count}`);
  const events = [];
  const host = {
    events,
    picks: [],
    emit: (e, v) => events.push([e, v]),
    pickFiles: async () => host.picks.shift() ?? [],
    screen: () => ({ width: 1920, height: 1040 }),
    gameStarted: () => events.push(['started']),
    gameEnded: () => events.push(['ended']),
  };
  const outside = join(dir, 'outside');
  mkdirSync(outside, { recursive: true });
  const engine = new Engine(
    { data: join(dir, options.data ?? 'data'), engine: options.engine ?? join(dir, 'none'), sevenZip: seven, search: { titled: [outside], near: [{ path: join(dir, 'emulators'), depth: 4 }], wide: [{ path: join(dir, 'home'), depth: 5 }], everywhere: [{ path: join(dir, 'disk'), depth: 4 }] }, sound: options.sound, handheld: join(dir, 'none'), player: options.player, patience: options.patience },
    host
  );
  return { dir, engine, host, outside };
}

export const GAME = (top = '') => [
  [top + 'Game.ini', '[Game]\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Prova: Rossa\r\n'],
  [top + 'Data/Scripts.rxdata', scripts('p 1')],
  [top + 'Graphics/Titles/title.png', 'png'],
];

export async function install(app, files, name = 'Prova.zip') {
  const z = zip(join(app.dir, name), files);
  const picked = app.engine.picked(z);
  await app.engine.prepareZip(z, picked.size, 'game');
  return app.engine.importZip(z, name);
}
