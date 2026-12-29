/**
 * Which playthrough is a save? Pokémon-style games give the player a random
 * number at "New game" and write it in every save. Two saves with different
 * numbers are two playthroughs, and one must never take the place of the other.
 *
 * Only reads bytes, creates nothing from them. Null = cannot tell: the caller
 * then falls back to asking the player.
 */
export function matchOf(name: string, base64: string): string | null {
  try {
    const bytes = decode(base64);
    return /\.sav$/i.test(name) ? (gba(bytes) ?? ds4(bytes) ?? ds5(bytes)) : /\.(rxdata|rvdata2?)$/i.test(name) ? new Marshal(bytes).trainer() : null;
  } catch {
    return null;
  }
}

/**
 * Written before the player ever saved: every byte 0 or 255 by an emulator, or
 * the empty save that Black, White, Black 2 and White 2 make at their first
 * start. When in doubt it is not blank: then the player is asked.
 */
export function isBlank(name: string, base64: string): boolean {
  if (/^(A+={0,2}|\/*(\/w==|\/\/8=)?)$/.test(base64)) return true;
  if (!/\.sav$/i.test(name)) return false;
  const b = decode(base64);
  return b.length >= 0x80000 && gba(b) === null && ds4(b) === null && ds5Empty(b);
}

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const VALUE = new Int8Array(128).fill(-1);
for (let i = 0; i < 64; i++) VALUE[ALPHABET.charCodeAt(i)] = i;

function decode(text: string): Uint8Array {
  const out = new Uint8Array(Math.floor((text.length * 3) / 4));
  let n = 0;
  let bits = 0;
  let have = 0;
  for (let i = 0; i < text.length; i++) {
    const v = VALUE[text.charCodeAt(i)] ?? -1;
    if (v < 0) continue;
    bits = ((bits << 6) | v) & 0xffffff;
    have += 6;
    if (have >= 8) {
      have -= 8;
      out[n++] = (bits >> have) & 255;
    }
  }
  return out.subarray(0, n);
}

const u16 = (b: Uint8Array, at: number) => b[at] | (b[at + 1] << 8);
const u32 = (b: Uint8Array, at: number) => (u16(b, at) | (u16(b, at + 2) << 16)) >>> 0;
/** The player's number as text: none is "cannot tell". */
const number = (id: number): string | null => (id === 0 || id === 0xffffffff ? null : id.toString(16));

const SECTOR = 0x1000;
const SECTORS = 14;

/**
 * GBA games and the hacks made from them: two copies of 14 sectors each, the
 * newest whole one counts. Hacks sign their sectors in their own way, so the
 * signature is not compared with a known one: it only has to be the same in all.
 */
function gba(b: Uint8Array): string | null {
  let best = -1;
  let id: string | null = null;
  for (let copy = 0; copy + SECTORS * SECTOR <= Math.min(b.length, 2 * SECTORS * SECTOR); copy += SECTORS * SECTOR) {
    const sign = u32(b, copy + 0xff8);
    const count = u32(b, copy + 0xffc);
    if (sign === 0 || sign === 0xffffffff || count <= best) continue;
    let first = -1;
    let seen = 0;
    for (let at = copy; at < copy + SECTORS * SECTOR; at += SECTOR) {
      const section = u16(b, at + 0xff4);
      if (section >= SECTORS || u32(b, at + 0xff8) !== sign || u32(b, at + 0xffc) !== count) break;
      seen |= 1 << section;
      if (section === 0) first = at;
    }
    if (seen !== (1 << SECTORS) - 1) continue;
    best = count;
    id = number(u32(b, first + 0x0a));
  }
  return id;
}

/** DS, fourth generation: two halves, each ends with its own size and a date that is always the same. */
function ds4(b: Uint8Array): string | null {
  let best = -1;
  let id: string | null = null;
  for (const half of [0, 0x40000]) {
    // Hacks may have a longer block: its end is where the size written there says.
    for (let size = 0xc000; size <= 0x12000 && half + size <= b.length; size += 4) {
      const date = u32(b, half + size - 8);
      if ((date !== 0x20060623 && date !== 0x20070903) || u32(b, half + size - 12) !== size) continue;
      const major = u32(b, half + size - 20);
      const minor = u32(b, half + size - 16);
      const count = major === 0xffffffff ? 0 : major * 0x100000000 + minor;
      if (count > best) id = number(u32(b, half + ds4Name(b, half, size) + 0x10));
      best = Math.max(best, count);
      break;
    }
  }
  return id;
}

/**
 * Where the player's name is, with the number 16 bytes after it. The game of the
 * middle keeps both four bytes later, and so do its hacks, whose block may have
 * any size: there the letters tell. Read four bytes too early the "number" would
 * be the end of the name, the same in two playthroughs.
 */
function ds4Name(b: Uint8Array, half: number, size: number): number {
  if (size === 0xcf2c) return 0x68;
  return !isDs4Name(b, half + 0x64) && isDs4Name(b, half + 0x68) ? 0x68 : 0x64;
}

/** One to seven letters, never 0, then the 0xffff that ends them. */
function isDs4Name(b: Uint8Array, at: number): boolean {
  for (let i = 0; i < 8; i++) {
    const letter = u16(b, at + i * 2);
    if (letter === 0xffff) return i > 0;
    if (letter === 0) return false;
  }
  return false;
}

/** DS, fifth generation: the player's block has its own checksum, at a distance that depends on the game. */
const DS5_PLAYER = 0x19400;
/** Size of the player's block, and how far the second copy of the save is. */
const DS5_KINDS = [
  [0x68, 0x24000],
  [0xb0, 0x26000],
];
/** Boundless Black 2 has a save of 1 MB: its second copy of the player's block is here. */
const DS5_LONG_SECOND = 0xde400;
const ds5Kind = (b: Uint8Array) =>
  DS5_KINDS.find(([size]) => DS5_PLAYER + size + 4 <= b.length && crc(b, DS5_PLAYER, size) === u16(b, DS5_PLAYER + size + 2));
const ds5 = (b: Uint8Array): string | null => (ds5Kind(b) ? number(u32(b, DS5_PLAYER + 0x14)) : null);

/** No name and no number in the first copy, and nobody anywhere else. */
function ds5Empty(b: Uint8Array): boolean {
  const kind = ds5Kind(b);
  if (!kind) return false;
  const [size, away] = kind;
  const nobody = (at: number) => b.subarray(at + 4, at + 0x18).every((x) => x === 0);
  const seconds = [DS5_PLAYER + away, ...(b.length > 0x80000 ? [DS5_LONG_SECOND] : [])];
  // Also a copy left half written counts as somebody: here the checksum is not asked for.
  if (![DS5_PLAYER, ...seconds].every((at, i) => nobody(at) || (i > 0 && b.subarray(at, at + size).every((x) => x === 0xff)))) return false;
  // Other hacks may keep the second copy anywhere: any whole player's block counts.
  for (let at = 0; at + size + 4 <= b.length; at += 0x100)
    if (!nobody(at) && crc(b, at, size) === u16(b, at + size + 2)) return false;
  return true;
}

/** CRC-16/CCITT. */
function crc(b: Uint8Array, at: number, size: number): number {
  let c = 0xffff;
  for (let i = at; i < at + size; i++) {
    c ^= b[i] << 8;
    for (let k = 0; k < 8; k++) c = (c & 0x8000 ? (c << 1) ^ 0x1021 : c << 1) & 0xffff;
  }
  return c;
}

const TRAINER = /^(?:\w+::)*(?:\w*Trainer|Player)$/;

class Found extends Error {
  readonly id: string;
  constructor(id: string) {
    super('found');
    this.id = id;
  }
}

/** Walks a Ruby save (one or more Marshal dumps in a row) up to the player's number. */
class Marshal {
  private at = 0;
  private symbols: string[] = [];
  private readonly b: Uint8Array;

  constructor(b: Uint8Array) {
    this.b = b;
  }

  trainer(): string | null {
    try {
      while (this.at + 2 < this.b.length) {
        if (this.byte() !== 4 || this.byte() !== 8) return null;
        this.symbols = [];
        this.value();
      }
    } catch (e) {
      if (e instanceof Found) return e.id;
      throw e;
    }
    return null;
  }

  private byte(): number {
    if (this.at >= this.b.length) throw new Error('end');
    return this.b[this.at++];
  }

  private skip(n: number) {
    if (n < 0 || this.at + n > this.b.length) throw new Error('end');
    this.at += n;
  }

  private int(): number {
    const c = (this.byte() << 24) >> 24;
    if (c === 0) return 0;
    if (c > 4) return c - 5;
    if (c < -4) return c + 5;
    let v = c > 0 ? 0 : -1;
    for (let i = 0; i < Math.abs(c); i++) v = (v & ~(255 << (8 * i))) | (this.byte() << (8 * i));
    return v;
  }

  private symbol(): string {
    let type = this.byte();
    const encoded = type === 0x49; // I
    if (encoded) type = this.byte();
    if (type === 0x3b) {
      const s = this.symbols[this.int()];
      if (s === undefined) throw new Error('symbol');
      return s;
    }
    if (type !== 0x3a) throw new Error('symbol');
    const s = this.name();
    this.symbols.push(s);
    if (encoded) this.pairs();
    return s;
  }

  private name(): string {
    const n = this.int();
    const from = this.at;
    this.skip(n);
    let s = '';
    for (let i = from; i < this.at; i++) s += String.fromCharCode(this.b[i]);
    return s;
  }

  /** Instance variables: names and values. */
  private pairs(owner = '') {
    const player = TRAINER.test(owner);
    for (let n = this.int(); n > 0; n--) {
      const key = this.symbol();
      const id = this.value();
      if (player && key === '@id' && id) throw new Found(id);
    }
  }

  /** Skips a value; whole numbers are returned as text. */
  private value(): string | null {
    const type = String.fromCharCode(this.byte());
    switch (type) {
      case '0':
      case 'T':
      case 'F':
        return null;
      case 'i':
        return this.int().toString(16);
      case 'l': {
        const sign = this.byte();
        let hex = '';
        for (let n = this.int() * 2; n > 0; n--) hex = this.byte().toString(16).padStart(2, '0') + hex;
        return (sign === 0x2d ? '-' : '') + hex.replace(/^0+(?=.)/, '');
      }
      case ':':
      case ';':
        this.at--;
        this.symbol();
        return null;
      case '@':
        this.int();
        return null;
      case '"':
      case 'f':
      case 'c':
      case 'm':
      case 'M':
        this.skip(this.int());
        return null;
      case '/':
        this.skip(this.int());
        this.byte();
        return null;
      case 'I':
        this.value();
        this.pairs();
        return null;
      case '[':
        for (let n = this.int(); n > 0; n--) this.value();
        return null;
      case '{':
      case '}':
        for (let n = this.int(); n > 0; n--) {
          this.value();
          this.value();
        }
        if (type === '}') this.value();
        return null;
      case 'o':
        this.pairs(this.symbol());
        return null;
      case 'S':
        this.symbol();
        this.pairs();
        return null;
      case 'u':
        this.symbol();
        this.skip(this.int());
        return null;
      case 'U':
      case 'C':
      case 'e':
      case 'd':
        this.symbol();
        this.value();
        return null;
      default:
        throw new Error('type');
    }
  }
}
