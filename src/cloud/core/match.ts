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
    return /\.sav$/i.test(name) ? gen3(bytes) : /\.(rxdata|rvdata2?)$/i.test(name) ? new Marshal(bytes).trainer() : null;
  } catch {
    return null;
  }
}

/** Written by an emulator before the player ever saved: every byte 0, or every byte 255. */
export const isBlank = (base64: string): boolean => /^(A+={0,2}|\/*(\/w==|\/\/8=)?)$/.test(base64);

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

/** GBA games of the third generation and the hacks made from them: the newest of the two copies. */
function gen3(b: Uint8Array): string | null {
  const u32 = (at: number) => (b[at] | (b[at + 1] << 8) | (b[at + 2] << 16) | (b[at + 3] << 24)) >>> 0;
  let best = -1;
  let id: number | null = null;
  for (let at = 0; at + 0x1000 <= Math.min(b.length, 0x1c000); at += 0x1000) {
    if (u32(at + 0xff8) !== 0x08012025 || b[at + 0xff4] !== 0 || b[at + 0xff5] !== 0) continue;
    const count = u32(at + 0xffc);
    if (count <= best) continue;
    best = count;
    id = u32(at + 0x0a);
  }
  return id === null ? null : id.toString(16);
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
