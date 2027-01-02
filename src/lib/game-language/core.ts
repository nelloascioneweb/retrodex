/**
 * The language a game speaks, read from its own texts: the name of its file
 * often does not say it. One implementation for every device: only the
 * reading of the files differs (files.ts, files.web.ts).
 *
 * Unsure means null: a wrong label is worse than none.
 */

/** Reads the files of one game. Paths are inside its folder, with "/". */
export type GameFiles = {
  /** Names in a folder ("" = the game's), [] when it is not there. */
  list(folder: string): Promise<string[]>;
  size(path: string): Promise<number>;
  /** Fewer bytes at the end of the file. */
  read(path: string, at: number, length: number): Promise<Uint8Array>;
};

export type Spoken = {
  language: string | null;
  /** The player can choose Italian in the game, whatever it starts with. */
  italian: boolean;
};

/** Raise it when the rules change: every game is looked at again, once. */
export const LANGUAGE_RULES = 1;

/** Common words of one language that the others here do not have: three letters or more, no accents. */
const COMMON: Record<string, string[]> = {
  ITA: ['che', 'sono', 'della', 'anche', 'questo', 'questa', 'hai', 'gli', 'qui', 'sei', 'nella', 'molto'],
  ENG: ['the', 'you', 'and', 'this', 'that', 'have', 'your', 'what', 'with', 'are', 'was', 'will'],
  ESP: ['los', 'las', 'pero', 'muy', 'eres', 'tienes', 'esto', 'hay', 'aqui', 'donde', 'ahora'],
  FRA: ['les', 'est', 'vous', 'dans', 'pour', 'avec', 'pas', 'cette', 'mais', 'nous', 'sont', 'bien'],
  DEU: ['und', 'der', 'ist', 'nicht', 'das', 'ich', 'ein', 'sie', 'mit', 'auch', 'dich', 'wir'],
  POR: ['uma', 'isso', 'ele', 'seu', 'muito', 'mas', 'foi', 'ela', 'dos', 'esse', 'sua', 'pelo'],
};
const LANGUAGE_OF = new Map(Object.entries(COMMON).flatMap(([label, words]) => words.map((w) => [w, label] as const)));

export type Count = Record<string, number>;

function countWords(text: string, count: Count): void {
  for (const word of text.toLowerCase().split(/[^a-z\u0080-\uffff]+/)) {
    const label = LANGUAGE_OF.get(word);
    if (label) count[label] = (count[label] ?? 0) + 1;
  }
}

const ENOUGH = 30;

/**
 * The language of these words. English is what translations are made from, and
 * some of it stays inside: another language wins with a quarter of its words.
 */
export function decide(count: Count): string | null {
  const [first, next] = Object.entries(count)
    .filter(([label]) => label !== 'ENG')
    .sort((a, b) => b[1] - a[1]);
  const english = count.ENG ?? 0;
  if (first && first[1] >= ENOUGH && first[1] * 4 >= english) return first[1] >= 2 * (next?.[1] ?? 0) ? first[0] : null;
  return english >= ENOUGH ? 'ENG' : null;
}

/** Counts the words of the sentences in a file of RPG Maker, where texts are between other data. */
export function countSentences(bytes: Uint8Array, count: Count): void {
  let start = 0;
  for (let i = 0; i <= bytes.length; i++) {
    if (i < bytes.length && bytes[i] >= 0x20 && bytes[i] !== 0x7f) continue;
    if (i - start >= 12) {
      for (let at = start; at < i; at += 4096) {
        const text = String.fromCharCode(...bytes.subarray(at, Math.min(at + 4096, i)));
        // Not the lines of code in the events, which are in English.
        if (text.includes(' ') && !/[=_${}]|::|\w\(/.test(text)) countWords(text, count);
      }
    }
    start = i + 1;
  }
}

const u16 = (b: Uint8Array, at: number) => b[at] | (b[at + 1] << 8);
const u32 = (b: Uint8Array, at: number) => (u16(b, at) | (u16(b, at + 2) << 16)) >>> 0;

// ---- RPG Maker ----

type Entry = { name: string; at: number; size: number; key: number };

const nextKey = (key: number) => (Math.imul(key, 7) + 3) >>> 0;

/** The files inside the archive of RPG Maker (.rgssad, .rgss2a, .rgss3a). */
export async function archived(files: GameFiles, archive: string): Promise<Entry[]> {
  const head = await files.read(archive, 0, 12);
  if (String.fromCharCode(...head.subarray(0, 6)) !== 'RGSSAD') return [];
  const size = await files.size(archive);
  const out: Entry[] = [];
  if (head[7] === 3) {
    const key = (Math.imul(u32(head, 8), 9) + 3) >>> 0;
    const table = await files.read(archive, 12, Math.min(size, 8 << 20));
    for (let p = 0; p + 16 <= table.length; ) {
      const at = (u32(table, p) ^ key) >>> 0;
      if (!at) break;
      const length = (u32(table, p + 12) ^ key) >>> 0;
      if (length > 1024 || p + 16 + length > table.length) break;
      let name = '';
      for (let i = 0; i < length; i++) name += String.fromCharCode(table[p + 16 + i] ^ ((key >>> (8 * (i % 4))) & 0xff));
      out.push({ name: name.replaceAll('\\', '/'), at, size: (u32(table, p + 4) ^ key) >>> 0, key: (u32(table, p + 8) ^ key) >>> 0 });
      p += 16 + length;
    }
    return out;
  }
  let key = 0xdeadcafe;
  let window: Uint8Array = new Uint8Array();
  let from = 0;
  for (let at = 8; at + 8 < size; ) {
    // Names of one folder follow each other, each with its file in between.
    if (at < from || at + 300 > from + window.length) {
      window = await files.read(archive, at, 2048);
      from = at;
    }
    let p = at - from;
    const length = (u32(window, p) ^ key) >>> 0;
    if (!length || length > 256 || p + 8 + length > window.length) break;
    key = nextKey(key);
    p += 4;
    let name = '';
    for (let i = 0; i < length; i++) {
      name += String.fromCharCode(window[p++] ^ (key & 0xff));
      key = nextKey(key);
    }
    const bytes = (u32(window, p) ^ key) >>> 0;
    key = nextKey(key);
    at += 8 + length;
    out.push({ name: name.replaceAll('\\', '/'), at, size: bytes, key });
    at += bytes;
  }
  return out;
}

function decrypt(b: Uint8Array, key: number): Uint8Array {
  for (let i = 0; i < b.length; i++) {
    b[i] ^= (key >>> (8 * (i % 4))) & 0xff;
    if (i % 4 === 3) key = nextKey(key);
  }
  return b;
}

const MAP = /^map\d+\.(rxdata|rvdata2?)$/i;
const MESSAGES = /^messages(_game|_core)?\.dat$/i;
/** "italian.dat", "messages_italian_game.dat": a language the player can choose. */
const CHOICE = /^(messages_)?(english|italian|italiano|spanish|french|german|portuguese|chinese|japanese|korean)(_game|_core)?\.(dat|rxdata)$/i;
const MAX_FILE = 512 * 1024;
const PART = 128 * 1024;

export type RpgCounts = { maps: Count; messages: Count; italian: boolean };

export async function rpgCounts(files: GameFiles): Promise<RpgCounts> {
  const data = (await files.list('')).find((n) => n.toLowerCase() === 'data');
  const loose = data ? await files.list(data) : [];
  const readers = new Map<string, (at: number, length: number) => Promise<Uint8Array>>();
  const sizes = new Map<string, () => Promise<number>>();
  const wanted = (n: string) => MAP.test(n) || MESSAGES.test(n) || CHOICE.test(n);
  for (const n of loose.filter(wanted)) {
    readers.set(n, (at, length) => files.read(`${data}/${n}`, at, length));
    sizes.set(n, () => files.size(`${data}/${n}`));
  }
  const archive = (await files.list('')).find((n) => /\.rgss(ad|2a|3a)$/i.test(n));
  if (archive) {
    const have = new Set(loose.map((n) => n.toLowerCase()));
    for (const e of await archived(files, archive)) {
      const n = /^data\/([^/]+)$/i.exec(e.name)?.[1];
      if (!n || !wanted(n) || have.has(n.toLowerCase())) continue;
      sizes.set(n, async () => e.size);
      // From its beginning: the key changes along the file.
      readers.set(n, async (at, length) => decrypt(await files.read(archive, e.at, Math.min(at + length, e.size)), e.key).subarray(at));
    }
  }
  const names = [...readers.keys()].sort();
  const maps: Count = {};
  // Maps from all over the game, until there are words enough.
  const all = names.filter((n) => MAP.test(n));
  const words = (c: Count) => Object.values(c).reduce((a, b) => a + b, 0);
  const jump = Math.max(1, Math.floor(all.length / 24));
  for (let first = 0; first < jump && words(maps) < 400; first++)
    for (let i = first; i < all.length; i += jump) countSentences(await readers.get(all[i])!(0, MAX_FILE), maps);
  const messages: Count = {};
  for (const n of names.filter((n) => MESSAGES.test(n))) {
    const size = await sizes.get(n)!();
    const inArchive = !loose.includes(n);
    if (size <= 8 * PART || inArchive) countSentences(await readers.get(n)!(0, 8 * PART), messages);
    else for (let i = 0; i < 8; i++) countSentences(await readers.get(n)!(Math.floor((i * (size - PART)) / 7), PART), messages);
  }
  return { maps, messages, italian: names.some((n) => CHOICE.test(n) && /italian/i.test(n)) };
}

export function rpgLanguage({ maps, messages, italian }: RpgCounts): Spoken {
  const own = decide(maps);
  let language = own ?? decide(messages);
  if (own) {
    // A translation is kept beside the sentences it translates: in the messages
    // there are both, and the new one is the one that is shown.
    const { [own]: before = 0, ...others } = messages;
    const said = decide(others);
    if (said && said !== 'ENG' && others[said] * 4 >= before) language = said;
  }
  return { language, italian: italian || own === 'ITA' || language === 'ITA' };
}

// ---- GBA ----

/** The letters of the GBA games of this series: 0xBB is "A", 0xD5 is "a", 0x00 the space. */
function countGba(b: Uint8Array, count: Count): void {
  let word = '';
  for (let i = 0; i < b.length; i++) {
    const c = b[i];
    if (c >= 0xbb && c <= 0xee) {
      if (word.length < 16) word += String.fromCharCode(c < 0xd5 ? c - 0xbb + 97 : c - 0xd5 + 97);
      continue;
    }
    // Accented letters are below 0x35: the word is not one of ours.
    if (c > 0 && c < 0x35) word += '\u00e0';
    else if (word) {
      const label = LANGUAGE_OF.get(word);
      if (label) count[label] = (count[label] ?? 0) + 1;
      word = '';
    }
    if (word.length > 64) word = '';
  }
}

export async function gbaCount(files: GameFiles, rom: string): Promise<Count> {
  const size = await files.size(rom);
  const count: Count = {};
  // A piece every so often, from the whole ROM: a translation is often written at its end.
  for (const [step, part] of [[256, 32], [64, 64]]) {
    for (const k of Object.keys(count)) delete count[k];
    for (let at = 0; at < size; at += step * 1024) countGba(await files.read(rom, at, part * 1024), count);
    if (Object.values(count).reduce((a, b) => a + b, 0) >= 200) break;
  }
  return count;
}

// ---- DS ----

/** Where the texts are: the folder of the DS games of this series, by their code. */
function textsOf(code: string): { path: string; kind: 4 | 5 } | null {
  if (/^IR|^IMWE/.test(code)) return { path: 'a/0/0/3', kind: 5 };
  if (/^IP[KG]/.test(code)) return { path: 'a/0/2/7', kind: 4 };
  if (/^CPU/.test(code)) return { path: 'msgdata/pl_msg.narc', kind: 4 };
  if (/^A[DP]A/.test(code)) return { path: 'msgdata/msg.narc', kind: 4 };
  return null;
}

/** Number of a file, from the table of the names. */
function fileNumber(names: Uint8Array, path: string): number | null {
  let id = 0xf000;
  const parts = path.split('/');
  for (const [depth, want] of parts.entries()) {
    const dir = (id & 0xfff) * 8;
    let at = u32(names, dir);
    let file = u16(names, dir + 4);
    let found: number | null = null;
    while (found === null) {
      const n = names[at] & 0x7f;
      if (!n) return null;
      const folder = names[at] > 0x7f;
      const name = String.fromCharCode(...names.subarray(at + 1, at + 1 + n));
      at += 1 + n;
      if (name === want && folder === depth < parts.length - 1) found = folder ? u16(names, at) : file;
      if (folder) at += 2;
      else file++;
    }
    id = found;
  }
  return id;
}

function letter4(c: number): string {
  if (c >= 0x12b && c <= 0x144) return String.fromCharCode(c - 0x12b + 97);
  if (c >= 0x145 && c <= 0x15e) return String.fromCharCode(c - 0x145 + 97);
  return c >= 0x15f && c <= 0x1a0 ? '\u00e0' : ' ';
}

function text4(b: Uint8Array): string {
  const seed = u16(b, 2);
  let out = '';
  for (let i = 0; i < u16(b, 0); i++) {
    const half = (Math.imul(seed, 0x2fd) * (i + 1)) & 0xffff;
    const key = ((half << 16) | half) >>> 0;
    let at = (u32(b, 4 + i * 8) ^ key) >>> 0;
    let k = (0x91bd3 * (i + 1)) & 0xffff;
    for (let n = (u32(b, 8 + i * 8) ^ key) >>> 0; n > 0 && at + 2 <= b.length; n--, at += 2) {
      out += letter4(u16(b, at) ^ k);
      k = (k + 0x493d) & 0xffff;
    }
    out += ' ';
  }
  return out;
}

function text5(b: Uint8Array): string {
  const lines = u32(b, 12);
  let out = '';
  for (let i = 0; i < u16(b, 2); i++) {
    let at = lines + u32(b, lines + 4 + i * 8);
    let key = (0x7c89 + i * 0x2983) & 0xffff;
    for (let n = u16(b, lines + 8 + i * 8); n > 0 && at + 2 <= b.length; n--, at += 2) {
      const c = u16(b, at) ^ key;
      out += c < 0x20 || c > 0xfff ? ' ' : String.fromCharCode(c);
      key = ((key << 3) | (key >> 13)) & 0xffff;
    }
    out += ' ';
  }
  return out;
}

export async function dsCount(files: GameFiles, rom: string): Promise<Count> {
  const count: Count = {};
  const head = await files.read(rom, 0, 0x50);
  const texts = textsOf(String.fromCharCode(...head.subarray(0x0c, 0x10)));
  if (!texts || u32(head, 0x44) > 8 << 20) return count;
  const id = fileNumber(await files.read(rom, u32(head, 0x40), u32(head, 0x44)), texts.path);
  if (id === null) return count;
  const place = await files.read(rom, u32(head, 0x48) + id * 8, 8);
  const from = u32(place, 0);
  const size = u32(place, 4) - from;
  if (size <= 0) return count;
  const index = await files.read(rom, from, Math.min(size, 64 * 1024));
  const many = u16(index, 24);
  const second = 16 + u32(index, 20);
  const data = from + second + u32(index, second + 4) + 8;
  // Texts from all over the game.
  const step = Math.max(1, Math.floor(many / 80));
  for (let t = 0; t < many; t += step) {
    const [start, end] = [u32(index, 28 + t * 8), u32(index, 32 + t * 8)];
    if (!(end > start) || end - start > 1 << 20) continue;
    const b = await files.read(rom, data + start, end - start);
    countWords(texts.kind === 4 ? text4(b) : text5(b), count);
  }
  return count;
}

/** The ROM of a GBA or DS game: its notes name it. */
async function romOf(files: GameFiles, system: string): Promise<string | undefined> {
  const names = await files.list('');
  try {
    const notes = await files.read('retrodex.json', 0, 1 << 20);
    const rom = /"rom"\s*:\s*("(?:[^"\\]|\\.)*")/.exec(new TextDecoder().decode(notes))?.[1];
    if (rom && names.includes(JSON.parse(rom))) return JSON.parse(rom);
  } catch {
    // Its only ROM, then.
  }
  return names.find((n) => n.toLowerCase().endsWith(`.${system}`));
}

/** What a game speaks. */
export async function spokenIn(files: GameFiles, system: string): Promise<Spoken> {
  if (system === 'rgss') return rpgLanguage(await rpgCounts(files));
  const rom = await romOf(files, system);
  const language = rom && system === 'gba' ? decide(await gbaCount(files, rom)) : rom && system === 'nds' ? decide(await dsCount(files, rom)) : null;
  return { language, italian: language === 'ITA' };
}
