import AsyncStorage from '@react-native-async-storage/async-storage';

const STORAGE_KEY = 'retrodex.lastPlayed';

/** Longest session counted, so a game left open overnight doesn't add 10 hours. */
const MAX_SESSION_MS = 8 * 60 * 60 * 1000;

export type GameStats = {
  /** When the game was last started (milliseconds). */
  last: number;
  /** Total time spent in the game (milliseconds). */
  totalMs: number;
  /** When the game was added (milliseconds): it starts on top of the Library. */
  added?: number;
};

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

/** Call when a game starts, or with the time of a save made elsewhere and brought here. */
export function markPlayed(path: string, time = Date.now()): Promise<PlayHistory> {
  return update(path, (s) => ({ ...s, last: Math.max(s.last, time) }));
}

/** Call when a game was just added. */
export function markAdded(path: string): Promise<PlayHistory> {
  return update(path, (s) => ({ ...s, added: Date.now() }));
}

/** Call when the player comes back from the game: adds the session to the total. */
export function addPlayTime(path: string, start: number, now = Date.now()): Promise<PlayHistory> {
  const ms = Math.min(Math.max(0, now - start), MAX_SESSION_MS);
  return update(path, (s) => ({ ...s, totalMs: s.totalMs + ms }));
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
