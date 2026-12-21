/**
 * "Players online now" counter shown in Settings.
 *
 * While the app is open it tells Retrodex's Supabase project "I'm here" once
 * a minute; when a game starts it says "in a game". The app is paused while
 * the game runs: from 0.2.15 the engine sends the same signal once a minute
 * ("live" session, dropped 150 s after the game closes); older APKs cannot,
 * so the server counts their games for up to 3 hours unless the app returns. The only thing sent is a random id made at each app
 * start, not the id of the error reports. It is saved on the phone only while
 * a game runs: Android often closes the app in the background during a game,
 * and the app started again must close that "in a game" session. Users can turn it off in Settings; the counter stays visible.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import { useEffect, useState } from 'react';
import { AppState, Platform } from 'react-native';

import { addGameEndedListener, desktopBridge, setOnlineSession } from '../../modules/retrodex-engine';
import { SUPABASE_KEY, SUPABASE_URL } from './error-report';
import { isUuid, randomUuid } from './random-id';

const ENABLED_KEY = 'retrodex.online.enabled';
/** Id of the session that started a game, until the app is back. */
const GAME_SESSION_KEY = 'retrodex.online.gameSession';
const BEAT_MS = 60_000;
const REFRESH_MS = 30_000;

export type OnlineCount = { online: number; playing: number };

/** New at every app start, kept only in memory. */
const sessionId = randomUuid();
let inGame = false;
/** The engine of this APK sends "in a game" signals itself (0.2.15+). */
let engineSignals = false;

/** Tells the engine which session to report during games ('' = off). */
function syncEngine(enabled: boolean): void {
  engineSignals = setOnlineSession(
    enabled ? JSON.stringify({ id: sessionId, url: SUPABASE_URL, key: SUPABASE_KEY }) : '',
  ) && enabled;
}
let timer: ReturnType<typeof setInterval> | null = null;
/** Last answer, or 'offline' when the server could not be reached. */
export type OnlineState = OnlineCount | 'offline' | null;
let last: OnlineState = null;
const listeners = new Set<(c: OnlineState) => void>();

export async function isOnlineEnabled(): Promise<boolean> {
  return (await AsyncStorage.getItem(ENABLED_KEY)) !== 'false';
}

export async function setOnlineEnabled(enabled: boolean): Promise<void> {
  await AsyncStorage.setItem(ENABLED_KEY, enabled ? 'true' : 'false');
  syncEngine(enabled);
  if (enabled) void beat();
  else await sayBye(sessionId);
  void refreshOnline();
}

async function rpc(name: string, body: object): Promise<unknown> {
  try {
    const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
      method: 'POST',
      headers: {
        apikey: SUPABASE_KEY,
        Authorization: `Bearer ${SUPABASE_KEY}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(body),
    });
    if (!res.ok) return null;
    const text = await res.text();
    return text ? JSON.parse(text) : null;
  } catch {
    return null; // offline: the counter just isn't updated
  }
}

function publish(value: unknown) {
  const v = value as Partial<OnlineCount> | null;
  // No network or no answer: say so instead of an old or endless count.
  last =
    v && typeof v.online === 'number'
      ? { online: v.online, playing: typeof v.playing === 'number' ? v.playing : 0 }
      : 'offline';
  listeners.forEach((l) => l(last));
}

async function beat(): Promise<void> {
  if (!(await isOnlineEnabled())) return;
  const body: Record<string, unknown> = { session_id: sessionId, in_game: inGame };
  // Only sent when true, so the call also works before the server knew it.
  if (inGame && engineSignals) body.live = true;
  publish(await rpc('retrodex_heartbeat', body));
}

/** Reads the counter without counting this phone. */
export async function refreshOnline(): Promise<void> {
  publish(await rpc('retrodex_online', {}));
}

/** Call right after a game is launched. */
export function markInGame(): void {
  inGame = true;
  void AsyncStorage.setItem(GAME_SESSION_KEY, sessionId).catch(() => {});
  void beat();
}

/**
 * Back from a game. Same app run: the next heartbeat says "in the app".
 * App started again (Android closed it during the game): end the old
 * "in a game" session now instead of letting it count for 3 hours.
 */
async function closeGameSession(): Promise<void> {
  try {
    const id = await AsyncStorage.getItem(GAME_SESSION_KEY);
    if (!id) return;
    // Broken ids (saved on emulators by older versions) are just dropped.
    if (isUuid(id) && id !== sessionId && !(await sayBye(id))) return; // offline: retry next time
    await AsyncStorage.removeItem(GAME_SESSION_KEY);
  } catch {
    // ignore
  }
}

/** Removes a session from the counter; false only when it should be retried. */
async function sayBye(id: string): Promise<boolean> {
  try {
    const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/retrodex_bye`, {
      method: 'POST',
      headers: {
        apikey: SUPABASE_KEY,
        Authorization: `Bearer ${SUPABASE_KEY}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ session_id: id }),
    });
    return res.status < 500; // 4xx: retrying would not help
  } catch {
    return false;
  }
}

/** Heartbeat while the app is in the foreground. Call once at start. */
export function startOnlinePresence(): () => void {
  if (Platform.OS === 'web' && !desktopBridge()) return () => {};
  void isOnlineEnabled().then(syncEngine);
  const resume = () => {
    inGame = false;
    void closeGameSession();
    void beat();
    if (!timer) timer = setInterval(() => void beat(), BEAT_MS);
  };
  const pause = () => {
    if (timer) clearInterval(timer);
    timer = null;
    // Left for a game: the "in a game" row stays. Left the app: say bye now.
    if (!inGame) {
      void isOnlineEnabled().then((on) => on && sayBye(sessionId));
    }
  };
  if (AppState.currentState === 'active') resume();
  const sub = AppState.addEventListener('change', (state) => {
    if (state === 'active') resume();
    else if (state === 'background') pause();
  });
  // iOS: the app stays active during a game, so the end of the game is the
  // moment to say "in the app" again.
  const ended = addGameEndedListener(() => {
    if (AppState.currentState === 'active') resume();
  });
  return () => {
    sub.remove();
    ended.remove();
    if (timer) clearInterval(timer);
    timer = null;
  };
}

/** Live counter for the Settings screen (null until the first answer). */
export function useOnlineCount(): OnlineState {
  const [count, setCount] = useState<OnlineState>(last);
  useEffect(() => {
    listeners.add(setCount);
    void refreshOnline();
    const id = setInterval(() => void refreshOnline(), REFRESH_MS);
    return () => {
      listeners.delete(setCount);
      clearInterval(id);
    };
  }, []);
  return count;
}
