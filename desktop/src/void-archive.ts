// Pokémon Void packs its files in an encrypted archive of its own ("VOIDPAK1"),
// which only its Game.exe reads. Its developers let Retrodex open it: the files
// are taken out once, next to Game.ini, and the archive is removed. The key is
// not here: it is found in the Game.exe of the player's own copy, and the
// archive's header says when it is the right one. Same code as VoidArchive.java
// and RetrodexVoidArchive.swift, tested with the same invented archive
// (modules/retrodex-engine/test/void).
import { createHmac } from 'node:crypto';
import { closeSync, mkdirSync, openSync, readdirSync, readFileSync, readSync, rmSync, statfsSync } from 'node:fs';
import { type FileHandle, open, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { crc32, inflate, inflateSync } from 'node:zlib';

import { CodedError } from './archives';

const HEAD = 0x50;
const ROOM = 50 * 1024 * 1024;
const MOST = 2 ** 30;
const unzip = promisify(inflate);

type Entry = { name: string; offset: number; stored: number; size: number; crc: number; packed: boolean; ordinal: Buffer };

const hmac = (key: Buffer, ...parts: (Buffer | string)[]) => {
  const h = createHmac('sha256', key);
  for (const p of parts) h.update(p);
  return h.digest();
};
const damaged = (what: string) => new CodedError('ERR_ARCHIVE_DAMAGED', 'Damaged archive: ' + what);
const noKey = (why: string) => new CodedError('ERR_ARCHIVE_KEY', why);

/** The name on the disk of `name` in `dir`, whatever its letter case. */
const at = (names: string[], name: string) => names.find((n) => n.toLowerCase() === name.toLowerCase());

/** True when the game has an archive of this kind. */
export function hasVoidArchive(game: string): boolean {
  const name = at(readdirSync(game), 'Game.rgssad');
  if (!name) return false;
  const file = openSync(join(game, name), 'r');
  try {
    const first = Buffer.alloc(8);
    readSync(file, first, 0, 8, 0);
    return first.toString('latin1') === 'VOIDPAK1';
  } finally {
    closeSync(file);
  }
}

/** False when the game has no such archive. It goes only at the end: after an interruption it is done again. */
export async function openVoidArchive(game: string, progress: (done: number, total: number) => void): Promise<boolean> {
  const top = readdirSync(game);
  const name = at(top, 'Game.rgssad');
  if (!name) return false;
  const path = join(game, name);
  const file = await open(path, 'r');
  try {
    const end = (await file.stat()).size;
    if (end < HEAD) return false;
    const head = await take(file, 0, HEAD);
    if (head.toString('latin1', 0, 8) !== 'VOIDPAK1') return false;
    const salt = head.subarray(8, 24);
    const exe = at(top, 'Game.exe');
    if (!exe) throw noKey('Game.exe is missing');
    const key = findKey(readFileSync(join(game, exe)), head);
    const dataKey = hmac(key, salt, 'VOID_DATA_KEY');
    const entries = await index(file, end, head, hmac(key, salt, 'VOID_TABLE_KEY'));
    const total = entries.reduce((n, e) => n + e.size, 0);
    const disk = statfsSync(game);
    if (disk.bavail * disk.bsize < total + ROOM) throw new CodedError('ERR_NO_SPACE', `Not enough space: ${total + ROOM} bytes needed`);

    // Folders and files already there keep the letter case they have.
    const folders = new Map([['', { dir: game, names: top }]]);
    const folder = (rel: string): { dir: string; names: string[] } => {
      const known = folders.get(rel.toLowerCase());
      if (known) return known;
      const cut = rel.lastIndexOf('/');
      const parent = folder(rel.slice(0, Math.max(cut, 0)));
      const own = rel.slice(cut + 1);
      const dir = join(parent.dir, at(parent.names, own) ?? own);
      mkdirSync(dir, { recursive: true });
      const made = { dir, names: readdirSync(dir) };
      folders.set(rel.toLowerCase(), made);
      return made;
    };
    let done = 0;
    let said = 0;
    for (const e of entries) {
      let data = await take(file, e.offset, e.stored);
      chacha(dataKey, hmac(dataKey, 'FILE_NONCE:', e.ordinal), data);
      if (e.packed) {
        data = await unzip(data, { maxOutputLength: Math.max(1, e.size) }).catch(() => {
          throw damaged(e.name);
        });
      }
      if (data.length !== e.size || crc32(data) !== e.crc) throw damaged(e.name);
      const cut = e.name.lastIndexOf('/');
      const { dir, names } = folder(e.name.slice(0, Math.max(cut, 0)));
      const own = e.name.slice(cut + 1);
      await writeFile(join(dir, at(names, own) ?? own), data);
      done += e.size;
      if (done - said > 4 * 1024 * 1024) progress((said = done), total);
    }
    progress(total, total);
  } finally {
    await file.close();
  }
  rmSync(path, { maxRetries: 3, retryDelay: 200 });
  return true;
}

async function take(file: FileHandle, from: number, length: number): Promise<Buffer> {
  // Its own memory, so that the cipher finds it aligned.
  const data = Buffer.from(new ArrayBuffer(length));
  for (let got = 0; got < length; ) {
    const { bytesRead } = await file.read(data, got, length - got, from + got);
    if (!bytesRead) throw damaged('it ends early');
    got += bytesRead;
  }
  return data;
}

async function index(file: FileHandle, end: number, head: Buffer, key: Buffer): Promise<Entry[]> {
  const [count, from, length] = [0x18, 0x20, 0x28].map((p) => Number(head.readBigUInt64LE(p)));
  if (from < HEAD || !length || length > 64 * 1024 * 1024 || from + length > end) throw damaged('index');
  const packed = await take(file, from, length);
  chacha(key, hmac(key, 'TABLE_NONCE'), packed);
  const out: Entry[] = [];
  try {
    const t = inflateSync(packed, { maxOutputLength: 256 * 1024 * 1024 });
    for (let p = 0; p < t.length; ) {
      const n = t.readUInt16LE(p);
      const name = t.toString('utf8', p + 2, p + 2 + n);
      p += 2 + n;
      const [offset, stored, size] = [0, 8, 16].map((o) => Number(t.readBigUInt64LE(p + o)));
      const e = { name, offset, stored, size, crc: t.readUInt32LE(p + 24), packed: t.readUInt8(p + 28) === 1, ordinal: t.subarray(p + 29, p + 37) };
      p += 37;
      if (p > t.length || !safe(name) || offset < HEAD || offset + stored > end || size > MOST || stored > MOST) throw damaged(name);
      out.push(e);
    }
  } catch (e) {
    throw e instanceof CodedError ? e : damaged('index');
  }
  if (out.length !== count) throw damaged('index');
  return out;
}

/** Only paths inside the game's folder, and never the files Retrodex reads there. */
const safe = (name: string) =>
  !/[\\:\0]/.test(name) && name.split('/').every((p) => p && p !== '.' && p !== '..') && !/^(game\.rgssad|retrodex\.json)$/i.test(name);

/** The 32 bytes of the game's program that give the check in the archive's header. */
function findKey(exe: Buffer, head: Buffer): Buffer {
  const salt = head.subarray(8, 24);
  const numbers = head.subarray(0x18, 0x30);
  const want = head.subarray(0x30, HEAD);
  try {
    const start = exe.readUInt32LE(0x3c);
    const table = start + 24 + exe.readUInt16LE(start + 20);
    const sections = Array.from({ length: exe.readUInt16LE(start + 6) }, (_, i) => {
      const s = table + i * 40;
      const from = exe.readUInt32LE(s + 20);
      return {
        name: exe.toString('latin1', s, s + 8).replace(/\0+$/, ''),
        from,
        to: Math.min(exe.length, from + Math.min(exe.readUInt32LE(s + 8), exe.readUInt32LE(s + 16))),
      };
    });
    for (const step of [16, 8, 4]) {
      for (const name of ['.rodata', '.rdata', '.data']) {
        for (const { from, to } of sections.filter((s) => s.name === name)) {
          for (let a = from; a + 32 <= to; a += step) {
            // Tried in the round before.
            if (step < 16 && (a - from) % (step * 2) === 0) continue;
            let zeros = 0;
            for (let i = 0; i < 32; i++) if (!exe[a + i]) zeros++;
            if (zeros > 4) continue;
            const key = exe.subarray(a, a + 32);
            if (hmac(hmac(key, salt, 'VOID_AUTH_KEY'), salt, numbers).equals(want)) return Buffer.from(key);
          }
        }
      }
    }
  } catch {
    throw noKey('Game.exe is not a Windows program');
  }
  throw noKey('The key is not in Game.exe');
}

/** The original ChaCha20, in place: a 64-bit block counter that starts from the first 8 bytes of `iv`. */
function chacha(key: Buffer, iv: Buffer, data: Buffer) {
  const s = new Int32Array(16);
  s.set([0x61707865, 0x3320646e, 0x79622d32, 0x6b206574]);
  for (let i = 0; i < 8; i++) s[4 + i] = key.readInt32LE(i * 4);
  for (let i = 0; i < 4; i++) s[12 + i] = iv.readInt32LE(i * 4);
  const x = new Int32Array(16);
  const bytes = new Uint8Array(x.buffer);
  // Every computer Retrodex runs on is little endian, as the cipher wants.
  const words = new Int32Array(data.buffer, data.byteOffset, data.length >> 2);
  const whole = data.length - (data.length % 64);
  for (let p = 0; p < data.length; p += 64) {
    block(s, x);
    if (p < whole) for (let i = 0, w = p >> 2; i < 16; i++) words[w + i] ^= x[i];
    else for (let i = 0; p + i < data.length; i++) data[p + i] ^= bytes[i];
    s[12] = (s[12] + 1) | 0;
    if (s[12] === 0) s[13] = (s[13] + 1) | 0;
  }
}

function block(s: Int32Array, out: Int32Array) {
  let [a, b, c, d] = [s[0], s[1], s[2], s[3]];
  let [e, f, g, h] = [s[4], s[5], s[6], s[7]];
  let [i, j, k, l] = [s[8], s[9], s[10], s[11]];
  let [m, n, o, q] = [s[12], s[13], s[14], s[15]];
  for (let r = 0; r < 10; r++) {
    a = (a + e) | 0; m ^= a; m = (m << 16) | (m >>> 16); i = (i + m) | 0; e ^= i; e = (e << 12) | (e >>> 20);
    a = (a + e) | 0; m ^= a; m = (m << 8) | (m >>> 24); i = (i + m) | 0; e ^= i; e = (e << 7) | (e >>> 25);
    b = (b + f) | 0; n ^= b; n = (n << 16) | (n >>> 16); j = (j + n) | 0; f ^= j; f = (f << 12) | (f >>> 20);
    b = (b + f) | 0; n ^= b; n = (n << 8) | (n >>> 24); j = (j + n) | 0; f ^= j; f = (f << 7) | (f >>> 25);
    c = (c + g) | 0; o ^= c; o = (o << 16) | (o >>> 16); k = (k + o) | 0; g ^= k; g = (g << 12) | (g >>> 20);
    c = (c + g) | 0; o ^= c; o = (o << 8) | (o >>> 24); k = (k + o) | 0; g ^= k; g = (g << 7) | (g >>> 25);
    d = (d + h) | 0; q ^= d; q = (q << 16) | (q >>> 16); l = (l + q) | 0; h ^= l; h = (h << 12) | (h >>> 20);
    d = (d + h) | 0; q ^= d; q = (q << 8) | (q >>> 24); l = (l + q) | 0; h ^= l; h = (h << 7) | (h >>> 25);
    a = (a + f) | 0; q ^= a; q = (q << 16) | (q >>> 16); k = (k + q) | 0; f ^= k; f = (f << 12) | (f >>> 20);
    a = (a + f) | 0; q ^= a; q = (q << 8) | (q >>> 24); k = (k + q) | 0; f ^= k; f = (f << 7) | (f >>> 25);
    b = (b + g) | 0; m ^= b; m = (m << 16) | (m >>> 16); l = (l + m) | 0; g ^= l; g = (g << 12) | (g >>> 20);
    b = (b + g) | 0; m ^= b; m = (m << 8) | (m >>> 24); l = (l + m) | 0; g ^= l; g = (g << 7) | (g >>> 25);
    c = (c + h) | 0; n ^= c; n = (n << 16) | (n >>> 16); i = (i + n) | 0; h ^= i; h = (h << 12) | (h >>> 20);
    c = (c + h) | 0; n ^= c; n = (n << 8) | (n >>> 24); i = (i + n) | 0; h ^= i; h = (h << 7) | (h >>> 25);
    d = (d + e) | 0; o ^= d; o = (o << 16) | (o >>> 16); j = (j + o) | 0; e ^= j; e = (e << 12) | (e >>> 20);
    d = (d + e) | 0; o ^= d; o = (o << 8) | (o >>> 24); j = (j + o) | 0; e ^= j; e = (e << 7) | (e >>> 25);
  }
  out[0] = a + s[0]; out[1] = b + s[1]; out[2] = c + s[2]; out[3] = d + s[3];
  out[4] = e + s[4]; out[5] = f + s[5]; out[6] = g + s[6]; out[7] = h + s[7];
  out[8] = i + s[8]; out[9] = j + s[9]; out[10] = k + s[10]; out[11] = l + s[11];
  out[12] = m + s[12]; out[13] = n + s[13]; out[14] = o + s[14]; out[15] = q + s[15];
}
