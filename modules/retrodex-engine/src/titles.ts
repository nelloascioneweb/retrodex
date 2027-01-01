/**
 * The name of a GBA, GB or DS game in the Library, from what the game is: the
 * file can be called anything. The same on phones and computers. A name given
 * by the player always stays, and folders and saves are never touched.
 */

/** What the app knows of an installed ROM (retrodex.json and its header now). */
export type RomFacts = {
  title: string;
  /** Code in the header of the ROM as it is, patch included. */
  headerCode?: string;
  /** Title in the header of the imported ROM. */
  romTitle?: string;
  romCrc?: string;
  /** Names of the files it came from. */
  source?: string;
  patchName?: string;
  patchSource?: string;
};

/** Hacks tried in Retrodex, by checksum of the whole ROM. */
const BY_CRC: Record<string, string> = {
  '4B3D4957': 'Unbound',
  BD59369C: 'Origin HeartGold',
  '57FB78BD': 'Boundless Black 2 DEFINITIVE',
  '4457580C': 'Boundless Black 2 STANDARD',
  F2D16EBD: 'Rocket Edition',
  // The author's patch for Ruby (USA) 1.0.
  E6CEE6CB: 'Light Platinum',
  // English 1.5 and before, Spanish 3.1, unofficial English 3.1.
  CEC21496: 'Team Rocket Edition',
  '67F564C6': 'Team Rocket Edition',
  D8C8F65F: 'Team Rocket Edition',
  '518ADBB7': 'Team Rocket Edition',
  // Italian 0.9 (made from 1.3.1), English from 1.3.0 to 1.3.3: their header is still the one of Emerald.
  '1838FA94': 'Wishes of Tomorrow',
  '5A5FC74F': 'Wishes of Tomorrow',
  '54687F3B': 'Wishes of Tomorrow',
  '0E1F6FBC': 'Wishes of Tomorrow',
  '2C2B73A9': 'Wishes of Tomorrow',
};
/** Hacks with a header code of their own: every version of them. */
const BY_CODE: Record<string, { name: string; short: RegExp }> = {
  IMWE: { name: 'Boundless Black 2', short: /\b(bb2|boundless black 2)\b/i },
};

/** The hack a ROM already is, from its header code: every version of it has the same code. */
export function hackOfCode(code: string | undefined): string | null {
  return BY_CODE[code ?? '']?.name ?? null;
}

/** "beta30d", "(Beta 3)": it stays in the name, or two betas of a game look the same in the Library. */
const BETA = /(^|[^a-z0-9])(beta|alpha)[\s_-]*(\d+[a-z]?)(?![a-z0-9])/gi;
const BETA_WORD = /^(beta|alpha)\d+[a-z]?$/i;

// The same rules as titleFromName in Handheld.kt, RetrodexHandheld.swift and desktop/src/handheld.ts,
// but for the betas: those name the folders of the saves too, and must not change.
const VERSIONS = /(^|[^a-z0-9])(?:(?:v\d+(?:[._]\d+)*|\d+(?:\.\d+)+)[a-z]?|(?:patch|rev|rc)[\s_-]+\d+)(?![a-z0-9])/gi;
const NOISE =
  /^(rc\d*|beta|alpha|official|patch(ed)?|final|full|en|eng|english|it|ita|es|esp|fr|fre|de|ger|jp|jpn|usa|eur|europe|u|e|j|rom|hack|romhack|version|ver)$/i;
/** Words that say nothing about the game. */
const EMPTY = /^(\d+|game|gioco|juego|jeu|rom|roms|gba|gbc|gb|nds|ds|file|download|downloads|xdelta|ups|bps|ips|new|nuovo|nuova|copy|copia|of|di|de|untitled|output|out|temp|tmp|test)$/i;

/** "Some Hack ITA 0.9 da Emerald USA.bps": which cartridge the patch is for, not the game's name. */
const MADE_FROM = /(\S)[\s_-]+(?:da|from|for|per|para|pour|su|on)[\s_-]+[a-z0-9]+(?:[\s_-]+[a-z0-9]+)?[\s_-]+(?:usa|europe|eur|japan)(?![a-z]).*$/i;

/** A readable name from a file's, or null when it says nothing: "1.xdelta", "game (2).nds". */
export function nameOfFile(file: string | undefined): string | null {
  if (!file) return null;
  const words = file
    .replace(/^.*[\\/]/, '')
    .replace(/\.[a-z0-9]{2,6}$/i, '')
    .replace(MADE_FROM, '$1')
    .replace(/[[(][^\])]*[\])]/g, (tag) => ` ${tag.match(BETA)?.[0].slice(1) ?? ''} `)
    .replace(BETA, '$1$2$3')
    .replace(/^\d{3,5}\s*-\s*/, '')
    .replace(VERSIONS, '$1 ')
    .split(/[\s_\-.]+/)
    .filter((w) => w && !NOISE.test(w));
  if (words.every((w) => EMPTY.test(w) || BETA_WORD.test(w))) return null;
  const title = words.join(' ');
  return title === title.toLowerCase() ? title.charAt(0).toUpperCase() + title.slice(1) : title;
}

/** "POKEMON FIRE" → "Pokemon Fire". */
const fromHeader = (title: string | undefined) => {
  const clean = (title ?? '').replace(/[^\x20-\x7e]/g, '').trim();
  return clean.length > 2 ? clean.toLowerCase().replace(/(^|\s)[a-z]/g, (c) => c.toUpperCase()) : null;
};

export function romName(rom: RomFacts): string {
  // The patch tells which game it is now, the ROM only what is under it.
  const file = rom.patchName
    ? nameOfFile(rom.patchName) ?? nameOfFile(rom.patchSource)
    : nameOfFile(rom.source);
  const exact = BY_CRC[(rom.romCrc ?? '').toUpperCase()];
  // "Pokemon Unbound" is already right.
  if (exact) return file?.includes(exact) ? file : exact;
  const hack = BY_CODE[rom.headerCode ?? ''];
  if (hack) return file && hack.short.test(file) ? file.replace(hack.short, hack.name) : hack.name;
  return file ?? fromHeader(rom.romTitle) ?? rom.title;
}

/** RPG Maker's own title for a game whose author never gave it one. */
const NO_TITLE = /^untitled$/i;
/** Titles written as one word, only right as the name of a folder. */
const BY_TITLE: Record<string, string> = { infinitefusion: 'Infinite Fusion' };
/** "v1-26-12-10-00": a version made of a date. */
const DATED = /(^|[\s_-])v?\d+(?:-\d+){2,}(?![a-z0-9])/gi;

/** The name of an RPG Maker game: its title, or its folder's name when it has none. */
export function rpgName(title: string, folder: string): string {
  if (!NO_TITLE.test(title.trim())) return BY_TITLE[title.trim()] ?? title;
  return nameOfFile(folder.replace(DATED, '$1')) ?? title;
}
