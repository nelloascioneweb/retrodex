/**
 * Downloads the languages that the subtitles need, only for games that have
 * them on. Games start normally meanwhile, without subtitles.
 */
import { useSyncExternalStore } from 'react';

import { downloader } from '../spare-sound/core';
import { pairsOf } from './core';
import * as platform from './platform';

export { pairsOf, weightOf } from './core';

// Short: the player has just asked for them, and waits for an answer.
const PAUSES = [3_000, 10_000];

const downloads = new Map<string, () => Promise<boolean>>();
const coming = new Set<string>();
const listeners = new Set<() => void>();
let now = '';

function tell(): void {
  now = [...coming].join(' ');
  listeners.forEach((l) => l());
}

export function missing(from: string, to: string): string[] {
  try {
    return pairsOf(from, to).filter((p) => !platform.has(p));
  } catch {
    return [];
  }
}

/** True when everything is there at the end. Asked twice, it is downloaded once. */
export async function fetchModels(from: string, to: string): Promise<boolean> {
  const all = await Promise.all(
    missing(from, to).map(async (pair) => {
      if (!downloads.has(pair)) downloads.set(pair, downloader(() => platform.get(pair), undefined, PAUSES));
      coming.add(pair);
      tell();
      try {
        return await downloads.get(pair)!();
      } finally {
        coming.delete(pair);
        tell();
      }
    }),
  );
  return all.every(Boolean);
}

/** True while one of the languages of this pair is being downloaded. */
export function useModelsComing(pair: [string, string] | null): boolean {
  const list = useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => now,
    () => '',
  );
  return !!pair && pairsOf(...pair).some((p) => list.split(' ').includes(p));
}
