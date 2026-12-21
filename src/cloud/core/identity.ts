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

/** The same for every version and translation of a game: "Pokémon Opalo V2.11" → "opalo". */
export function gameKey(info: GameInfo, title: string): string {
  if (info.romCode) return slug(`${info.romCode} ${info.romTitle ?? ''}`) || 'rom';
  const name = plain(info.iniTitle || title)
    .replace(/pok[e]?mon/g, ' ')
    .replace(/\bv(er(sion)?)?\.?\s*\d[\w.]*/g, ' ')
    .replace(/\b\d+(\.\d+)+[a-z]?\b/g, ' ')
    .replace(LANGUAGE_WORDS, ' ');
  return slug(name) || slug(plain(info.iniTitle || title)) || 'game';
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
