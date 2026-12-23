/**
 * GBA, GB/GBC and DS games: a folder with one ROM ("game.gba", "game.nds"…)
 * and retrodex.json with "system" set. Same rules as Handheld.kt on Android
 * and RetrodexHandheld.swift on iPhone, so that a save is shared with them.
 * The ROM always comes from the player.
 */
import { closeSync, createReadStream, openSync, readSync, writeFileSync } from 'node:fs';
import { crc32, deflateSync } from 'node:zlib';

import type { Entry } from './archives';

const ROMS: Record<string, string> = { gba: 'gba', gb: 'gb', gbc: 'gbc', sgb: 'gb', nds: 'nds' };
const PATCHES = ['ips', 'ups', 'bps', 'xdelta', 'xdelta3', 'vcdiff'];
/** Cartridge saves of other emulators. */
export const SAVE_TYPES = ['sav', 'srm', 'dsv', 'sa1'];
export const SAVE_FILE = 'game.sav';
export const MAX_SAVE = 16 * 1024 * 1024;

const ext = (name: string) => /\.([^./\\]+)$/.exec(name)?.[1].toLowerCase() ?? '';
const base = (name: string) => name.slice(name.lastIndexOf('/') + 1);
export const romSystem = (name: string): string | null => (Object.hasOwn(ROMS, ext(name)) ? ROMS[ext(name)] : null);
export const isSystem = (system: unknown): system is string => Object.values(ROMS).includes(system as string);
export const isRomPatch = (name: string) => PATCHES.includes(ext(name));
export const isCartridgeSave = (name: string) => SAVE_TYPES.includes(ext(name));
/** Entries to ignore in zips made on a Mac. */
export const isJunk = (name: string) => name.startsWith('__MACOSX/') || base(name).startsWith('._');

const largest = (entries: Entry[], good: (name: string) => boolean) =>
  entries.filter((e) => !isJunk(e.name) && good(e.name)).reduce<Entry | null>((a, e) => (a && a.size >= e.size ? a : e), null);
export const romEntry = (entries: Entry[]) => largest(entries, (n) => !!romSystem(n));
export const patchEntry = (entries: Entry[]) => largest(entries, isRomPatch);

export function readHead(path: string, n: number): Buffer {
  const fd = openSync(path, 'r');
  try {
    const b = Buffer.alloc(n);
    return b.subarray(0, readSync(fd, b, 0, n, 0));
  } finally {
    closeSync(fd);
  }
}

/** Kind of patch from its first bytes, or null. */
export function patchFormat(path: string): 'IPS' | 'UPS' | 'BPS' | 'VCDIFF' | null {
  const h = readHead(path, 8).toString('latin1');
  if (h.startsWith('PATCH')) return 'IPS';
  if (h.startsWith('UPS1')) return 'UPS';
  if (h.startsWith('BPS1')) return 'BPS';
  return h.startsWith('\xd6\xc3\xc4') && h.length >= 4 ? 'VCDIFF' : null;
}

/** Title and code in the header; null when the file is not a ROM of this system. */
export function romHeader(path: string, system: string): { title: string; code: string } | null {
  const h = Buffer.alloc(0x200);
  readHead(path, h.length).copy(h);
  const text = (at: number, n: number) =>
    h
      .toString('latin1', at, at + n)
      .replace(/[\0 ]+$/, '')
      .replace(/[^\x20-\x7e]/g, '');
  // Fixed value in every GBA header.
  if (system === 'gba') return h[0xb2] === 0x96 ? { title: text(0xa0, 12), code: text(0xac, 4) } : null;
  // Start of the maker's logo.
  if (system === 'gb' || system === 'gbc')
    return h[0x104] === 0xce && h[0x105] === 0xed ? { title: text(0x134, 11), code: text(0x13f, 4) } : null;
  // Checksum of the logo, always the same.
  if (system === 'nds') return h[0x15c] === 0x56 && h[0x15d] === 0xcf ? { title: text(0, 12), code: text(0x0c, 4) } : null;
  return null;
}

/** The ROM's checksum as the phones write it: it tells two versions apart. */
export async function romCrc(path: string): Promise<string> {
  let crc = 0;
  for await (const chunk of createReadStream(path, { highWaterMark: 1024 * 1024 })) crc = crc32(chunk as Buffer, crc);
  return crc.toString(16).toUpperCase().padStart(8, '0');
}

/** The 32x32 icon of a DS game, four times larger, as a PNG. False when the ROM has none. */
export function writeNdsIcon(rom: string, dest: string): boolean {
  const fd = openSync(rom, 'r');
  const banner = Buffer.alloc(0x240);
  try {
    const at = Buffer.alloc(4);
    readSync(fd, at, 0, 4, 0x68);
    const offset = at.readUInt32LE();
    if (!offset || readSync(fd, banner, 0, banner.length, offset) !== banner.length) return false;
  } finally {
    closeSync(fd);
  }
  const scale = 4;
  const side = 32 * scale;
  const rows = Buffer.alloc(side * (1 + side * 4));
  let empty = true;
  // 4 bits per pixel, in 8x8 tiles, 4x4 tiles. Colour 0 is transparent.
  for (let y = 0; y < side; y++)
    for (let x = 0; x < side; x++) {
      const px = Math.floor(x / scale);
      const py = Math.floor(y / scale);
      const tile = (py >> 3) * 4 + (px >> 3);
      const byte = banner[0x20 + tile * 32 + (py & 7) * 4 + ((px & 7) >> 1)];
      const color = px & 1 ? byte >> 4 : byte & 15;
      if (!color) continue;
      empty = false;
      const c = banner.readUInt16LE(0x220 + color * 2);
      const out = y * (1 + side * 4) + 1 + x * 4;
      for (let i = 0; i < 3; i++) rows[out + i] = Math.floor((((c >> (5 * i)) & 31) * 255) / 31);
      rows[out + 3] = 255;
    }
  if (empty) return false;
  const head = Buffer.alloc(13);
  head.writeUInt32BE(side, 0);
  head.writeUInt32BE(side, 4);
  head.set([8, 6], 8); // 8 bits, red green blue alpha
  const part = (type: string, data: Buffer) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const size = Buffer.alloc(4);
    size.writeUInt32BE(data.length);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(crc32(body));
    return Buffer.concat([size, body, crc]);
  };
  writeFileSync(
    dest,
    Buffer.concat([
      Buffer.from('\x89PNG\r\n\x1a\n', 'latin1'),
      part('IHDR', head),
      part('IDAT', deflateSync(rows)),
      part('IEND', Buffer.alloc(0)),
    ])
  );
  return true;
}

/** "v1.0.9", "4.0.3b", "patch 2". A number on its own stays: it can be the game's ("Black 2"). */
const VERSIONS = /(?<![a-z0-9])((v\d+([._]\d+)*|\d+(\.\d+)+)[a-z]?|(patch|rev|beta|alpha|rc)[\s_-]+\d+)(?![a-z0-9])/gi;
const NOISE =
  /^(rc\d*|beta\d*|alpha\d*|official|patch(ed)?|final|full|en|eng|english|it|ita|es|esp|fr|fre|de|ger|jp|jpn|usa|eur|europe|u|e|j|rom|hack|romhack|version|ver)$/i;

/** "boundless-black-2-v1.0.9.xdelta" -> "Boundless black 2": without tags in brackets and version numbers. */
export function titleFromName(fileName: string): string {
  const words = base(fileName)
    .replace(/\.[^.]*$/, '')
    .replace(/[[(][^\])]*[\])]/g, ' ')
    .replace(/^\d{3,5}\s*-\s*/, '') // "1636 - " numbering of ROM sets
    .replace(VERSIONS, ' ')
    .split(/[\s_\-.]+/)
    .filter(Boolean);
  const kept = words.filter((w) => !NOISE.test(w));
  const title = (kept.length ? kept : words).join(' ');
  return title === title.toLowerCase() ? title.charAt(0).toUpperCase() + title.slice(1) : title;
}

const FOOTER = '|<--Snip above here to create a raw sav by excluding this DeSmuME savedata footer:';

/** Drops what DeSmuME adds at the end of its .dsv saves. */
export function plainSave(data: Buffer): Buffer {
  const at = data.lastIndexOf(FOOTER, undefined, 'latin1');
  return at >= 0 && at >= data.length - 256 ? data.subarray(0, at) : data;
}

/**
 * A DS ROM as it is on the cartridge, with its first 2 KB (secure area)
 * encrypted: it plays, but patches are made for the usual decrypted copies.
 */
export function isEncrypted(rom: string, system: string): boolean {
  const h = readHead(rom, 0x4008);
  // Only programs that start at 0x4000 have a secure area.
  if (system !== 'nds' || h.length < 0x4008 || h.readUInt32LE(0x20) !== 0x4000) return false;
  const start = h.toString('hex', 0x4000);
  return start !== 'ffdeffe7ffdeffe7' && start !== '0000000000000000';
}

/** What the player says when a patch fails ("kind:message"), as the app's error codes. */
export function patchError(text: string): { code: string; message: string } {
  const line = /^(wrong|source|already|patch|io):.*$/m.exec(text);
  const codes: Record<string, string> = {
    wrong: 'ERR_ROM_WRONG',
    source: 'ERR_ROM_WRONG',
    already: 'ERR_ROM_ALREADY_PATCHED',
    patch: 'ERR_PATCH_DAMAGED',
  };
  return { code: codes[line?.[1] ?? ''] ?? 'ERR_PATCH_IO', message: line?.[0].trim() ?? text.trim().slice(-300) };
}
