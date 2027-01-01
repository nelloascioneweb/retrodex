/**
 * "Problem fixed" notices: when the developers mark an error report as
 * resolved on Supabase (retrodex.resolve(), see supabase/sql/resolved.sql),
 * the phone that sent it shows a notice the next time Retrodex opens, with
 * the game and what was fixed.
 *
 * The phone only sends its random installation id (the same one that goes
 * with error reports), so it stays anonymous. Nothing is asked when the user
 * turned error reports off, unless the player asked to be told about their own.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import { useSyncExternalStore } from 'react';
import { AppState } from 'react-native';

import { installedVersion } from './app-updates';
import { isNewerVersion } from './releases';
import { installId, isReportingEnabled, SUPABASE_KEY, SUPABASE_URL } from './error-report';
import { clearNotifications, notifyChoices } from './notifications';

/**
 * Short description of the fix per language: { it, en, es, fr }. With
 * "partial": true it is news on the report, not a fix: something was
 * corrected but the problem itself may still be there (e.g. a closing we
 * could not reproduce), so the notice must not say "fixed".
 */
export type FixNote = Partial<Record<string, string>> & { partial?: boolean };

/** One fixed problem as shown in the notice (same game + same fix = one row). */
export type FixedProblem = {
  ids: number[];
  game?: string;
  note?: FixNote;
  /** The player wrote the report ("Report a problem"); otherwise Retrodex sent it by itself. */
  reported: boolean;
  /** News on the report, not a fix (note.partial). */
  partial: boolean;
};

type ServerItem = {
  id: number;
  game_title?: string | null;
  game_folder?: string | null;
  note?: FixNote | null;
  fixed_in?: string | null;
  /** Report kind: "user_report" when the player sent it (servers before 23/12 leave it out). */
  kind?: string | null;
};

const SEEN_KEY = 'retrodex.resolved.seen';
const UNSENT_KEY = 'retrodex.resolved.unsent';
const CHECK_EVERY = 10 * 60 * 1000;

let problems: FixedProblem[] = [];
let lastCheck = 0;
let checking = false;
const listeners = new Set<() => void>();

function setProblems(next: FixedProblem[]) {
  problems = next;
  listeners.forEach((l) => l());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/** Problems fixed since the last notice (empty: no notice). */
export function useFixedProblems(): FixedProblem[] {
  return useSyncExternalStore(subscribe, () => problems);
}

/** Text of a fix in the app language, else English, else Italian. */
export function noteFor(note: FixNote | undefined, language: string): string | undefined {
  if (!note) return undefined;
  const lang = language.split('-')[0];
  return [note[lang], note.en, note.it].find((s) => typeof s === 'string' && s.trim())?.trim();
}

async function readIds(key: string): Promise<number[]> {
  try {
    const saved = JSON.parse((await AsyncStorage.getItem(key)) ?? '[]');
    return Array.isArray(saved) ? saved.filter((n) => typeof n === 'number') : [];
  } catch {
    return [];
  }
}

async function rpc(name: string, body: unknown): Promise<Response> {
  return fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: {
      apikey: SUPABASE_KEY,
      Authorization: `Bearer ${SUPABASE_KEY}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(body),
  });
}

/** Tells the server the notice was shown; kept on the phone until it gets there. */
async function sendSeen(ids: number[]): Promise<void> {
  if (ids.length === 0) return;
  try {
    const res = await rpc('retrodex_resolved_seen', { install_id: await installId(), ids });
    if (res.ok || res.status < 500) {
      const unsent = await readIds(UNSENT_KEY);
      await AsyncStorage.setItem(UNSENT_KEY, JSON.stringify(unsent.filter((i) => !ids.includes(i))));
    }
  } catch {
    // offline: sent again at the next check
  }
}

/** Groups the rows: the same error can be reported many times by one phone. */
export function groupProblems(items: ServerItem[]): FixedProblem[] {
  const groups = new Map<string, FixedProblem>();
  for (const item of items) {
    const game = item.game_title?.trim() || item.game_folder?.trim() || undefined;
    const note = item.note && typeof item.note === 'object' ? item.note : undefined;
    const reported = item.kind === 'user_report';
    const key = `${reported ? 'r' : 'a'}\u0000${game ?? ''}\u0000${JSON.stringify(note ?? null)}`;
    const group = groups.get(key);
    if (group) group.ids.push(item.id);
    else groups.set(key, { ids: [item.id], game, note, reported, partial: note?.partial === true });
  }
  return [...groups.values()];
}

/** Asks the server for reports of this phone fixed since the last notice. */
export async function checkFixedProblems(force = false): Promise<void> {
  if (checking || (!force && Date.now() - lastCheck < CHECK_EVERY)) return;
  checking = true;
  lastCheck = Date.now();
  try {
    if (!(await isReportingEnabled()) && !(await notifyChoices()).reports) return;
    const unsent = await readIds(UNSENT_KEY);
    void sendSeen(unsent);
    // news: this version can say "news on your report" instead of "fixed",
    // so the server may also send those (older apps never get them).
    const res = await rpc('retrodex_resolved', { install_id: await installId(), news: true });
    if (!res.ok) return;
    const items: unknown = await res.json();
    if (!Array.isArray(items)) return;
    const seen = new Set([...(await readIds(SEEN_KEY)), ...unsent]);
    const version = installedVersion();
    const fresh = (items as ServerItem[]).filter(
      (i) =>
        typeof i?.id === 'number' &&
        !seen.has(i.id) &&
        // Fixed in a newer APK: wait until the phone has it.
        !(i.fixed_in && isNewerVersion(i.fixed_in, version)),
    );
    setProblems(groupProblems(fresh));
  } catch {
    // The notice is a nicety: never break the app.
  } finally {
    checking = false;
  }
}

/** The notice was closed (or "Restart now"): never show these again. */
export async function markProblemsSeen(): Promise<void> {
  const ids = problems.flatMap((p) => p.ids);
  setProblems([]);
  clearNotifications();
  if (ids.length === 0) return;
  try {
    const seen = await readIds(SEEN_KEY);
    // Keep the list short: the server stops sending them once it knows.
    await AsyncStorage.setItem(SEEN_KEY, JSON.stringify([...seen, ...ids].slice(-200)));
    const unsent = await readIds(UNSENT_KEY);
    await AsyncStorage.setItem(UNSENT_KEY, JSON.stringify([...new Set([...unsent, ...ids])]));
  } catch {
    // ignore
  }
  await sendSeen(ids);
}

/** Checks at start and when the app comes back (at most every 10 minutes). */
export function startFixedProblemChecks(): () => void {
  if (__DEV__) return () => {};
  void checkFixedProblems(true);
  const sub = AppState.addEventListener('change', (s) => {
    if (s === 'active') void checkFixedProblems();
  });
  return () => sub.remove();
}
