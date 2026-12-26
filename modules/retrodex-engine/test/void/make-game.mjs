// An invented game packed like Pokémon Void: node make-game.mjs <empty folder>
// The cipher here is OpenSSL's, not a fourth copy of ours. The key is random,
// in a tiny Game.exe. Beside the game, expected.json: SHA-256 of every file.
import { createCipheriv, createHash, createHmac, randomBytes } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { crc32, deflateSync } from 'node:zlib';

const hmac = (key, ...parts) => parts.reduce((h, p) => h.update(p), createHmac('sha256', key)).digest();
const u64 = (n) => (n = BigInt(n), Buffer.from(Array.from({ length: 8 }, (_, i) => Number((n >> BigInt(8 * i)) & 255n))));
/** Node's IV is the same 16 bytes: counter, then nonce. The carry between the two halves of the counter is made here. */
function chacha(key, iv, data) {
  const out = [];
  let low = iv.readUInt32LE(0);
  let high = iv.readUInt32LE(4);
  for (let at = 0; at < data.length; ) {
    const n = Math.min(data.length - at, (2 ** 32 - low) * 64);
    const v = Buffer.from(iv);
    v.writeUInt32LE(low, 0);
    v.writeUInt32LE(high, 4);
    out.push(createCipheriv('chacha20', key, v).update(data.subarray(at, at + n)));
    at += n;
    low = 0;
    high = (high + 1) >>> 0;
  }
  return Buffer.concat(out);
}

export const FILES = () => [
  ['Data/Scripts.rxdata', Buffer.from('scripts '.repeat(5000)), true],
  ['Data/Big.rxdata', Buffer.from(Array.from({ length: 3_000_000 }, (_, i) => (i * i) >> 7)), true],
  ['Graphics/Titles/title.png', randomBytes(64), false],
  ['graphics/characters/Hero é “1”.png', randomBytes(100_001), false],
  ['Audio/BGM/long.ogg', randomBytes(2_500_000), false],
  ['Audio/SE/empty.wav', Buffer.alloc(0), false],
  ['empty.txt', Buffer.alloc(0), true],
];

/** `change` can spoil things on purpose: the entries, or the finished files. */
export function makeGame(dir, { files = FILES(), change = (x) => x } = {}) {
  const key = randomBytes(32);
  const salt = randomBytes(16);
  const tableKey = hmac(key, salt, 'VOID_TABLE_KEY');
  const dataKey = hmac(key, salt, 'VOID_DATA_KEY');
  const parts = [];
  const table = [];
  let at = 0x50;
  let ordinal = 0;
  for (const [name, data, packed] of files) {
    const stored = packed ? deflateSync(data) : data;
    // The long one also crosses the end of the counter's first half.
    let iv;
    do iv = hmac(dataKey, 'FILE_NONCE:', u64(ordinal++)).subarray(0, 16);
    while (name.includes('long') && 2 ** 32 - iv.readUInt32LE(0) > stored.length / 64 - 1);
    parts.push(chacha(dataKey, iv, stored));
    const n = Buffer.from(name);
    const tail = Buffer.alloc(5);
    tail.writeUInt32LE(crc32(data));
    tail[4] = packed ? 1 : 0;
    table.push(Buffer.from([n.length & 255, n.length >> 8]), n, u64(at), u64(stored.length), u64(data.length), tail, u64(ordinal - 1));
    at += stored.length;
  }
  const index = chacha(tableKey, hmac(tableKey, 'TABLE_NONCE').subarray(0, 16), deflateSync(Buffer.concat(table)));
  const numbers = Buffer.concat([u64(files.length), u64(at), u64(index.length)]);
  const mac = hmac(hmac(key, salt, 'VOID_AUTH_KEY'), salt, numbers);
  const pak = Buffer.concat([Buffer.from('VOIDPAK1'), salt, numbers, mac, ...parts, index]);

  // The smallest thing with a section table: the key is in .rdata.
  const exe = Buffer.concat([Buffer.alloc(1024), randomBytes(4096), key, randomBytes(512)]);
  exe.writeUInt32LE(64, 0x3c);
  exe.writeUInt16LE(2, 64 + 6);
  exe.writeUInt16LE(0, 64 + 20);
  exe.write('.text\0\0\0', 88, 'latin1');
  exe.write('.rdata\0\0', 128, 'latin1');
  exe.writeUInt32LE(exe.length - 1024, 128 + 8);
  exe.writeUInt32LE(exe.length - 1024, 128 + 16);
  exe.writeUInt32LE(1024, 128 + 20);

  const made = change({ pak, exe });
  mkdirSync(join(dir, 'Graphics/Characters'), { recursive: true });
  writeFileSync(join(dir, 'Game.ini'), '[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Packed\r\n');
  writeFileSync(join(dir, 'Graphics/Characters/loose.png'), 'loose');
  writeFileSync(join(dir, 'Graphics/Characters/HERO é “1”.png'), 'old');
  writeFileSync(join(dir, 'Game.rgssad'), made.pak);
  if (made.exe) writeFileSync(join(dir, 'Game.exe'), made.exe);
  // Where each file ends up: folders and files already there keep their names.
  const place = (n) => n.replace('graphics/characters/Hero', 'Graphics/Characters/HERO');
  return files.map(([n, data]) => [place(n), createHash('sha256').update(data).digest('hex')]);
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const root = process.argv[2];
  const lines = makeGame(join(root, 'good')).map(([n, sha]) => `${sha} ${n}`);
  writeFileSync(join(root, 'expected.txt'), lines.join('\n') + '\n');
  makeGame(join(root, 'no-key'), { change: ({ pak, exe }) => (exe.fill(7, 1024), { pak, exe }) });
  makeGame(join(root, 'no-exe'), { change: ({ pak }) => ({ pak }) });
  makeGame(join(root, 'damaged'), { change: ({ pak, exe }) => (pak[0x60] ^= 1, { pak, exe }) });
  makeGame(join(root, 'cut'), { change: ({ pak, exe }) => ({ pak: pak.subarray(0, pak.length - 10), exe }) });
  makeGame(join(root, 'outside'), { files: [['../outside.txt', Buffer.from('no'), false]] });
}
