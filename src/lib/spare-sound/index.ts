/**
 * Downloads the spare sound bank in the background when an installed game
 * needs it (see core.ts). Games start normally meanwhile.
 */
import { useSyncExternalStore } from 'react';

import type { InstalledGame } from '../../../modules/retrodex-engine';
import { downloader } from './core';
import * as platform from './platform';

/** Games looked at since the app opened, and whether they need the bank. */
const seen = new Map<string, boolean>();
let coming = false;
const listeners = new Set<() => void>();

function setComing(value: boolean): void {
  coming = value;
  listeners.forEach((l) => l());
}

const download = downloader(async () => {
  setComing(true);
  try {
    await platform.get();
  } finally {
    setComing(false);
  }
});

/** Call with the Library's games, each time it is shown. */
export async function fetchSpareSound(games: InstalledGame[]): Promise<void> {
  try {
    if (await platform.ready()) return;
    for (const g of games) {
      if (g.system && g.system !== 'rgss') continue;
      if (!seen.has(g.path)) seen.set(g.path, await platform.needs(g.path));
    }
    if (games.some((g) => seen.get(g.path))) await download();
  } catch {
    // Silent music, as without the bank.
  }
}

/** Call right before a game starts. Never stops it. */
export function prepareSpareSound(game: InstalledGame): void {
  try {
    if (!game.system || game.system === 'rgss') platform.prepare(game.path);
  } catch {
    // Silent music, as without the bank.
  }
}

/** Something changed in the game (a patch): look again. */
export function forgetSpareSound(path: string): void {
  seen.delete(path);
}

/** True while the bank that this game needs is being downloaded. */
export function useSoundComing(path: string | undefined): boolean {
  const now = useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => coming
  );
  return now && !!path && seen.get(path) === true;
}
