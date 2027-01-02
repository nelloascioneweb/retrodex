/**
 * The language beside each game of the Library ("ITA"): the one of its patch,
 * else the one its file is named after, else the one of its own texts. These
 * are read once, after the Library is on screen, also in games added long ago.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';

import i18n from '@/i18n';
import type { InstalledGame } from '../../../modules/retrodex-engine';
import { LANGUAGE_RULES, spokenIn, type Spoken } from './core';
import { gameFiles } from './files';
import { guessLanguage } from './names';

const STORE = 'retrodex.game-languages';

/** By folder: the path of a game changes on iPhone when the app is updated. */
type Known = Record<string, Spoken & { key: string }>;

let known: Known | undefined;
let working = false;
let waiting: InstalledGame[] = [];
/** Looked for since the app opened: a game that cannot be read is not tried again. */
const looked = new Set<string>();

/** Another patch or another copy of the game: another key. */
const keyOf = (game: InstalledGame) =>
  [LANGUAGE_RULES, game.versionKey ?? [game.patchName, game.source].join(), game.romCrc].join('|');

function spoken(game: InstalledGame): Spoken | undefined {
  const found = known?.[game.folder];
  return found?.key === keyOf(game) ? found : undefined;
}

function named(game: InstalledGame): string | null {
  // Of a patched ROM, the ROM's own file does not tell the language.
  const files = game.patchName ? [game.patchName, game.patchSource] : [game.source];
  return game.patchLanguage ?? guessLanguage(game.path, [game.title, ...files].filter(Boolean).join(' '));
}

export function languageOf(game: InstalledGame): string | null {
  const found = spoken(game);
  // Who uses Retrodex in Italian plays it in Italian, when the game lets them choose.
  return named(game) ?? (found?.italian && i18n.language.startsWith('it') ? 'ITA' : (found?.language ?? null));
}

/** Whether a game can be played in Italian; null when its texts are not read yet or do not tell. */
export function speaksItalian(game: InstalledGame): boolean | null {
  const found = spoken(game);
  if (named(game) === 'ITA' || found?.italian) return true;
  return found?.language ? false : null;
}

/** Reads the texts of the games not read yet, one at a time; [changed] after each language found. */
export async function findLanguages(games: InstalledGame[], changed: () => void): Promise<void> {
  waiting = games;
  if (working) return;
  working = true;
  try {
    if (!known) {
      known = JSON.parse((await AsyncStorage.getItem(STORE).catch(() => null)) ?? '{}') as Known;
      if (Object.keys(known).length) changed();
    }
    for (;;) {
      const game = waiting.find((g) => !spoken(g) && !looked.has(`${g.path}\n${keyOf(g)}`));
      if (!game) break;
      looked.add(`${game.path}\n${keyOf(game)}`);
      const files = gameFiles(game.path);
      if (!files) break;
      try {
        // The Library answers to the fingers between one piece and the next.
        const read: typeof files.read = async (...args) => {
          await new Promise((done) => setTimeout(done, 0));
          return files.read(...args);
        };
        const system = game.system ?? 'rgss';
        const found = await spokenIn({ ...files, read }, system);
        // Its files may still be in an archive of its own, opened at the first start.
        if (system === 'rgss' && !found.language) continue;
        known[game.folder] = { ...found, key: keyOf(game) };
        // Of the games that are still here.
        const here = new Set(waiting.map((g) => g.folder));
        for (const folder of Object.keys(known)) if (!here.has(folder)) delete known[folder];
        await AsyncStorage.setItem(STORE, JSON.stringify(known));
        changed();
      } catch (e) {
        console.warn('[Retrodex] language', e);
      }
    }
  } finally {
    working = false;
  }
}
