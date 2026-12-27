/**
 * How smooth RPG Maker games are on the players' phones, sent without anything
 * that tells whose phone it is: a test computer cannot say it, and nobody can
 * try every game on every phone.
 *
 * The game itself counts its frames (win32_wrap.rb, RetrodexSpeedReport) and
 * leaves one small file a session among the error reports. When the app is back
 * this sends: the game's own title, the phone's model, the app's version,
 * how many frames in how much time (all, walking, in battles) and how many came
 * late. No installation id, no time of the day; the server only keeps the sums
 * of a day (supabase/sql/speed.sql). Players can turn it off in Settings. Not
 * on computers, whose model says nothing, nor on simulators.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import Constants from 'expo-constants';
import { AppState, Platform } from 'react-native';

import {
  addGameEndedListener,
  canReportErrors,
  cloudNative,
  deleteErrorReport,
  desktopBridge,
  listErrorReports,
  listGames,
  saveErrorReport,
  type InstalledGame,
} from '../../modules/retrodex-engine';
import { rpgName } from '../../modules/retrodex-engine/src/titles';
import { isReportingEnabled, SUPABASE_KEY, SUPABASE_URL } from './error-report';

const ENABLED_KEY = 'retrodex.speedReports.enabled';
/** Shorter sessions say little about a game. */
const MIN_SECONDS = 60;
/** Kept without network, so that they never push out an error report. */
const MAX_WAITING = 5;

/** Off until the choice has been read. */
let enabled = false;
const loaded = (async () => {
  try {
    const saved = await AsyncStorage.getItem(ENABLED_KEY);
    // Who had already turned the error reports off does not want this either.
    // On iPhone and iPad it stays off until the player says yes.
    enabled = saved === null ? Platform.OS !== 'ios' && (await isReportingEnabled()) : saved === 'true';
  } catch {
    // Not known: nothing is sent.
  }
})();

export function canReportSpeed(): boolean {
  return Platform.OS !== 'web' && desktopBridge() === null && canReportErrors();
}

export async function isSpeedReportEnabled(): Promise<boolean> {
  await loaded;
  return enabled;
}

export async function setSpeedReportEnabled(value: boolean): Promise<void> {
  await loaded;
  enabled = value;
  await AsyncStorage.setItem(ENABLED_KEY, value ? 'true' : 'false').catch(() => {});
  if (!value) await sendSpeedReports(); // throws away the ones that wait
}

/** For launchGame: whether the game that starts now counts its frames. */
export function measuresSpeed(): boolean {
  return enabled && canReportSpeed();
}

type SpeedFile = {
  kind: 'speed';
  /** Path of the game, encoded. */
  game: string;
  seconds: number;
  /** Added on iPhone and iPad by saveErrorReport ("iPhone13,3"). */
  extra?: { ios_model?: string };
  [value: string]: unknown;
};

const NUMBERS = ['target', 'frames', 'seconds', 'walk_frames', 'walk_seconds', 'battle_frames', 'battle_seconds', 'late', 'stalls'];

function waiting(): { id: string; file: SpeedFile }[] {
  return listErrorReports().flatMap(({ id, json }) => {
    try {
      const file = JSON.parse(json) as SpeedFile;
      return file.kind === 'speed' ? [{ id, file }] : [];
    } catch {
      return [];
    }
  });
}

/** The phone's model, or null on a simulator. */
function deviceModel(file: SpeedFile): string | null {
  if (Platform.OS === 'ios') {
    const model = file.extra?.ios_model ?? '';
    return /^(iPhone|iPad|iPod)\d/.test(model) ? model : null;
  }
  const { Manufacturer = '', Model = '', Fingerprint = '' } = Platform.constants as { Manufacturer?: string; Model?: string; Fingerprint?: string };
  if (Model.startsWith('sdk_') || /emulator|Android SDK/i.test(Model) || /generic|emulator/i.test(Fingerprint)) return null;
  return [Manufacturer, Model].filter(Boolean).join(' ') || null;
}

/** The title that the game gives itself, never a name that the player wrote. */
async function gameTitle(path: string, games: InstalledGame[]): Promise<string | null> {
  const game = games.find((g) => g.path.replace(/\/+$/, '') === path.replace(/\/+$/, ''));
  if (!game) return null;
  try {
    const own = (await cloudNative()?.gameInfo(game.path))?.iniTitle;
    return own ? rpgName(own, game.folder) : null;
  } catch {
    return null;
  }
}

let sending = false;

/** Sends the sessions that wait, or deletes them when this is off. Safe to call often. */
export async function sendSpeedReports(): Promise<void> {
  if (sending || !canReportSpeed()) return;
  sending = true;
  try {
    await loaded;
    let files = waiting();
    if (files.length === 0) return;
    files.splice(0, files.length - MAX_WAITING).forEach(({ id }) => deleteErrorReport(id));
    if (!enabled) {
      files.forEach(({ id }) => deleteErrorReport(id));
      return;
    }
    if (Platform.OS === 'ios') {
      // JavaScript only knows "phone" or "pad": the app adds the model to what it saves.
      for (const { id, file } of files.filter((f) => !f.file.extra)) {
        saveErrorReport(file);
        deleteErrorReport(id);
      }
      files = waiting();
    }
    const games = listGames();
    for (const { id, file } of files) {
      const device = deviceModel(file);
      const game = device && file.seconds >= MIN_SECONDS ? await gameTitle(decodeURIComponent(file.game), games) : null;
      if (!device || !game) {
        deleteErrorReport(id);
        continue;
      }
      // Turned off while the ones before were on their way.
      if (!enabled) return;
      const speed = {
        game,
        device,
        app_version: Constants.expoConfig?.version,
        ...Object.fromEntries(NUMBERS.map((name) => [name, file[name]])),
      };
      const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/retrodex_speed`, {
        method: 'POST',
        headers: { apikey: SUPABASE_KEY, Authorization: `Bearer ${SUPABASE_KEY}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ speed }),
      });
      // 4xx: retrying would not help. 5xx: another time.
      if (res.status >= 500) return;
      deleteErrorReport(id);
    }
  } catch {
    // Offline: at the next start or return to the app.
  } finally {
    sending = false;
  }
}

/** At start, when the app comes back and when a game ends. Call once. */
export function startSpeedReports(): () => void {
  if (!canReportSpeed()) return () => {};
  void sendSpeedReports();
  const sub = AppState.addEventListener('change', (state) => {
    if (state === 'active') void sendSpeedReports();
  });
  const ended = addGameEndedListener(() => void sendSpeedReports());
  return () => {
    sub.remove();
    ended.remove();
  };
}
