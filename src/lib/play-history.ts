import AsyncStorage from '@react-native-async-storage/async-storage';

import { counted, type GameStats } from './session-time';

export type { GameStats };

const STORAGE_KEY = 'retrodex.lastPlayed';

/** Play stats keyed by game folder path. */
export type PlayHistory = Record<string, GameStats>;

export async function loadPlayHistory(): Promise<PlayHistory> {
  try {
    const raw = await AsyncStorage.getItem(STORAGE_KEY);
    const parsed = raw ? (JSON.parse(raw) as Record<string, GameStats | number>) : {};
    // First version stored only the last-played time.
    return Object.fromEntries(
      Object.entries(parsed).map(([path, v]) => [
        path,
        typeof v === 'number' ? { last: v, totalMs: 0 } : v,
      ])
    );
  } catch {
    return {};
  }
}

async function update(path: string, change: (s: GameStats) => GameStats): Promise<PlayHistory> {
  const history = await loadPlayHistory();
  history[path] = change(history[path] ?? { last: 0, totalMs: 0 });
  await AsyncStorage.setItem(STORAGE_KEY, JSON.stringify(history));
  return history;
}

/** Call when a game starts: until addPlayTime, its session is an open one. */
export function markStarted(path: string, start: number): Promise<PlayHistory> {
  return update(path, (s) => ({ ...s, last: Math.max(s.last, start), open: start }));
}

/** Call with the time of a save made elsewhere and brought here. */
export function markPlayed(path: string, time = Date.now()): Promise<PlayHistory> {
  return update(path, (s) => ({ ...s, last: Math.max(s.last, time) }));
}

/** Call when a game was just added. */
export function markAdded(path: string): Promise<PlayHistory> {
  return update(path, (s) => ({ ...s, added: Date.now() }));
}

/** Call when the player comes back from the game: adds the session to the total. */
export function addPlayTime(path: string, start: number, now = Date.now()): Promise<PlayHistory> {
  return update(path, (s) => counted(s, start, now));
}

/**
 * Call once, when the app opens. The sessions left open by a phone that turned
 * off, or by an app that was closed, count until the last file the game wrote:
 * how long it went on after that is not known. Returns the longest of them.
 */
export async function closeOpenSessions(lastSign: (path: string) => Promise<number>): Promise<number> {
  let longest = 0;
  for (const [path, { open }] of Object.entries(await loadPlayHistory())) {
    if (!open) continue;
    const end = await lastSign(path).catch(() => 0);
    await update(path, (s) => (s.open === open ? counted(s, open, end) : s));
    longest = Math.max(longest, end - open);
  }
  return longest;
}

/** All the games together. */
export function totalPlayed(history: PlayHistory): number {
  return Object.values(history).reduce((sum, s) => sum + s.totalMs, 0);
}

/** Whole days between [time] and today, counted on calendar days. */
export function daysAgo(time: number, now = Date.now()): number {
  const day = (t: number) => {
    const d = new Date(t);
    return Date.UTC(d.getFullYear(), d.getMonth(), d.getDate());
  };
  return Math.round((day(now) - day(time)) / 86_400_000);
}

/** Total play time split for display: { hours, minutes }, or null under a minute. */
export function playTime(totalMs: number): { hours: number; minutes: number } | null {
  const minutes = Math.floor(totalMs / 60_000);
  if (minutes < 1) return null;
  return { hours: Math.floor(minutes / 60), minutes: minutes % 60 };
}
