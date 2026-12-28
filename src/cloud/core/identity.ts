/**
 * Which game is this, and which version? Two devices share a save only when
 * the game's own code is the same, whatever the folder or the zip is called.
 */

/** What the native side reads from an installed game. */
export type GameInfo = {
  /** Hash of the game's code (RPG Maker scripts), or the ROM's CRC. */
  fp: string;
  system: string;
  /** Title in Game.ini, before the player renamed anything. */
  iniTitle?: string | null;
  /** Name of the zip it came from. */
  source?: string | null;
  patchName?: string | null;
  patchLanguage?: string | null;
  romCode?: string | null;
  romTitle?: string | null;
};

const VERSION = /(?:^|[\s_\-([v])v?\.?(\d{1,3}(?:\.\d{1,3}){1,3}[a-z]?)(?![\d.]*\d)/i;
const LANGUAGE_WORDS =
  /\b(ita|eng|esp|spa|fra|deu|ger|por|italiano|italiana|italian|english|inglese|espanol|spanish|french|francais|patch|by|deez|itsdeez)\b/g;

function plain(text: string): string {
  return text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase();
}

/**
 * "Untitled" is what RPG Maker writes when the author gives no title: two such
 * games are not the same one. The zip's name, without the date some have as a
 * version ("v1-26-12-10-00"), tells them apart.
 */
function ownTitle(info: GameInfo): string | null | undefined {
  if (!/^untitled$/i.test(info.iniTitle?.trim() ?? '')) return info.iniTitle;
  return info.source?.replace(/\.(zip|rar|7z)$/i, '').replace(/\bv?\d+(-\d+){2,}/gi, ' ');
}

/** The same for every version and translation of a game: "Pokémon Opalo V2.11" → "opalo". */
export function gameKey(info: GameInfo, title: string): string {
  if (info.romCode) return slug(`${info.romCode} ${info.romTitle ?? ''}`) || 'rom';
  const own = ownTitle(info) || title;
  const name = plain(own)
    .replace(/pok.?mon/g, ' ')
    .replace(/\bv(er(sion)?)?\.?\s*\d[\w.]*/g, ' ')
    .replace(/\b\d+(\.\d+)+[a-z]?\b/g, ' ')
    .replace(LANGUAGE_WORDS, ' ');
  return slug(name) || slug(plain(own)) || 'game';
}

/**
 * Can this cloud save be of another version of the game that is here? Many
 * hacks keep the code and title of the ROM they start from: those are told
 * apart by their names.
 */
export function related(info: GameInfo, title: string, other: string): boolean {
  if (!info.romCode) return true;
  // Of a patched game, the file it came from only tells which ROM is under it.
  const here = [title, info.patchName || info.source].flatMap((s) => words(s ?? ''));
  const there = words(other);
  return !here.length || !there.length || there.some((a) => here.some((b) => a.includes(b) || b.includes(a)));
}

/** The words that tell a game from another. */
function words(name: string): string[] {
  return plain(name)
    .replace(/pok.?mon/g, ' ')
    .replace(LANGUAGE_WORDS, ' ')
    .split(/[^a-z]+/)
    .filter((w) => w.length > 3 && !/^(versione?|game|patch(ed)?|xdelta|beta|alpha)$/.test(w));
}

function slug(text: string): string {
  return plain(text)
    .replace(/[^a-z0-9]+/g, '')
    .slice(0, 40);
}

/** Place of a save in the cloud: one per game and version. */
export function slotId(key: string, fp: string): string {
  return `${key}~${fp.toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 24)}`;
}

/** Version for people, e.g. "2.11 · ITA". Empty when nothing is known. */
export function versionLabel(info: GameInfo): string {
  const version = [info.source, info.iniTitle].map((s) => (s ? VERSION.exec(s.replace(/\.(zip|rar|7z)$/i, ''))?.[1] : null)).find(Boolean);
  return [version, info.patchLanguage].filter(Boolean).join(' · ');
}
