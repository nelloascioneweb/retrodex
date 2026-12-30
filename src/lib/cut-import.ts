import AsyncStorage from '@react-native-async-storage/async-storage';

/**
 * An import the app did not finish: closed by the system or by the player, or
 * a phone that turned off. What was copied stays, and with its Game.ini it
 * looks like a whole game. Written down when an import starts and taken away
 * when it ends, well or badly, so what is still there was cut.
 */
const RUNNING = 'retrodex.importing';
/** Games known to be cut: path → file to add again. */
const CUT = 'retrodex.cutImports';

type Running = { name: string; path?: string; before: string[] };
export type CutImport = { name: string; path?: string };

let running = false;

async function read<T>(key: string, empty: T): Promise<T> {
  try {
    const raw = await AsyncStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : empty;
  } catch {
    return empty;
  }
}

/** Before writing [name]: on the game at [path], or a new one beside those in [before]. */
export async function importStarts(name: string, before: string[], path?: string): Promise<void> {
  running = true;
  const now: Running = { name, path, before };
  await AsyncStorage.setItem(RUNNING, JSON.stringify(now)).catch(() => {});
}

/** After it, with the game that is whole now, or without one when it failed. */
export async function importEnds(whole?: string): Promise<void> {
  running = false;
  await AsyncStorage.removeItem(RUNNING).catch(() => {});
  if (!whole) return;
  const cut = await cutGames();
  if (!(whole in cut)) return;
  delete cut[whole];
  await AsyncStorage.setItem(CUT, JSON.stringify(cut)).catch(() => {});
}

export const cutGames = () => read<Record<string, string>>(CUT, {});

/** The import cut the last time, told once; its game stays among cutGames(). */
export async function takeCutImport(installed: string[]): Promise<CutImport | null> {
  if (running) return null;
  const last = await read<Running | null>(RUNNING, null);
  if (!last || running) return null;
  const path = last.path ?? installed.find((p) => !last.before.includes(p));
  if (path && installed.includes(path)) {
    await AsyncStorage.setItem(CUT, JSON.stringify({ ...(await cutGames()), [path]: last.name })).catch(() => {});
  }
  await AsyncStorage.removeItem(RUNNING).catch(() => {});
  return { name: last.name, path };
}
