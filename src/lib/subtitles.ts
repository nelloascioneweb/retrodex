import { Platform } from 'react-native';

import i18n from '@/i18n';
import { languageOf, speaksItalian } from '@/lib/game-language';
import type { InstalledGame } from '../../modules/retrodex-engine';
import { canHaveSubtitles, readSwitch, writePair, writeSwitch } from '@/lib/subtitles-file';

/**
 * Subtitles in the language of the app over the games in another one: off until
 * the player turns them on, game by game. The game's process (Subtitles.java)
 * reads and writes the same small file, files/subtitles/<game>: "on", "off" or
 * "italian" (nothing to translate); beside it, <game>.lang says "es it".
 */
type Game = InstalledGame;

/** Games that have an Italian patch, much better than a translator. */
const WITH_ITALIAN = /africanvs|\banil\b|\bindigo\b|fire ?ash|opalo|rejuvenation|re ?union|uranium|xenoverse|\bpokemon (z|flame|ice)\b/;
const CODES: Record<string, string> = { ENG: 'en', ESP: 'es', FRA: 'fr', ITA: 'it' };
/** So far only the phone app has every language. */
const ALL = Platform.OS === 'android';

export const readerLanguage = () => i18n.language.slice(0, 2);

/** What the translator would go from and to; null when it cannot. A game not read yet counts as English. */
export function pairOf(game: Game): [string, string] | null {
  const language = languageOf(game);
  const from = language ? CODES[language] : 'en';
  const to = readerLanguage();
  if (!from || from === to || !['en', 'es', 'fr', 'it'].includes(to)) return null;
  return ALL || (from === 'en' && to === 'it') ? [from, to] : null;
}

/** "here": nothing to translate for this player. "patch": an Italian version exists. null: subtitles can be offered. */
export function italianOf(game: Game): 'here' | 'patch' | null {
  if (!pairOf(game)) return 'here';
  if (readerLanguage() !== 'it') return null;
  if (speaksItalian(game)) return 'here';
  const name = [game.title, ...game.path.split('/').slice(-2)].join(' | ').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[_:-]+/g, ' ');
  return WITH_ITALIAN.test(name) ? 'patch' : null;
}

export { canHaveSubtitles };

export function subtitlesOn(path: string): boolean {
  try {
    return readSwitch(path) === 'on';
  } catch {
    return false;
  }
}

export function setSubtitles(path: string, value: 'on' | 'off' | 'italian') {
  writeSwitch(path, value);
}

/** Before a game starts: the menu inside the game must know when there is nothing to translate. */
export function prepareSubtitles(game: Game) {
  try {
    const pair = pairOf(game);
    if (italianOf(game)) setSubtitles(game.path, 'italian');
    else if (!subtitlesOn(game.path)) setSubtitles(game.path, 'off');
    if (pair) writePair(game.path, pair.join(' '));
  } catch {
    // no subtitles, but the game starts
  }
}
