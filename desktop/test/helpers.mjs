// Invented games and archives for the tests. Everything stays in one temporary folder.
import { chmodSync, mkdirSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { crc32, deflateSync } from 'node:zlib';
import sevenBin from '7zip-bin';

import { Engine } from './dist/engine.mjs';

// The Linux 7-Zip writes accents only in a UTF-8 session.
process.env.LC_ALL ??= 'C.UTF-8';
export const root = mkdtempSync(join(tmpdir(), 'retrodex-'));
/** The app ships the full 7-Zip; the one of npm (older, no .rar) is enough here. */
export const seven = process.env.RETRODEX_7Z || sevenBin.path7za;
if (!process.env.RETRODEX_7Z && process.platform !== 'win32') chmodSync(seven, 0o755);

export const put = (path, data = 'x') => (mkdirSync(dirname(path), { recursive: true }), writeFileSync(path, data), path);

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
    { data: join(dir, 'data'), engine: options.engine ?? join(dir, 'none'), sevenZip: seven, outside: [outside] },
    host
  );
  return { dir, engine, host, outside };
}

/** A zip written by hand: names as given, without saying how they are written. */
export function zip(path, files) {
  const parts = [];
  const central = [];
  let at = 0;
  for (const [name, text] of files) {
    const n = Buffer.from(name);
    const d = Buffer.from(text);
    const h = Buffer.alloc(26);
    h.writeUInt16LE(20, 0);
    h.writeUInt16LE(0x5a21, 8);
    h.writeUInt32LE(crc32(d), 10);
    h.writeUInt32LE(d.length, 14);
    h.writeUInt32LE(d.length, 18);
    h.writeUInt16LE(n.length, 22);
    parts.push(Buffer.from('PK\x03\x04', 'latin1'), h, n, d);
    const tail = Buffer.alloc(14);
    tail.writeUInt32LE(at, 10);
    central.push(Buffer.from('PK\x01\x02\x14\x00', 'latin1'), h, tail, n);
    at += 30 + n.length + d.length;
  }
  const dir = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.write('PK\x05\x06', 'latin1');
  end.writeUInt16LE(files.length, 8);
  end.writeUInt16LE(files.length, 10);
  end.writeUInt32LE(dir.length, 12);
  end.writeUInt32LE(at, 16);
  return put(path, Buffer.concat([...parts, dir, end]));
}

export const scripts = (code) => {
  const z = deflateSync(Buffer.from(code));
  // Marshal's way to write a number.
  const n = z.length < 123 ? [z.length + 5] : z.length < 256 ? [1, z.length] : [2, z.length & 255, z.length >> 8];
  return Buffer.concat([Buffer.from([4, 8, 0x5b, 6, 0x5b, 8, 0x69, 6, 0x22, 6, 0x61, 0x22, ...n]), z]);
};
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
