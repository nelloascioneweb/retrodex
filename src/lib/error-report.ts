/**
 * Error reports sent to Retrodex's own Supabase project, so the developers can
 * read what went wrong on any phone without a cable.
 *
 * Reports are saved on the phone first (native module, filesDir/retrodex/
 * reports) and sent later, so nothing is lost without internet or when the
 * engine process dies. Sent: error text and log, game and patch names, app,
 * update and engine versions, phone model and Android version, and a random
 * id per installation. Never sent: saves, game files, accounts or names.
 * Users can turn sending off in Settings.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import Constants from 'expo-constants';
import { AppState, Platform } from 'react-native';

import { isUuid, randomUuid } from './random-id';
import { noteReports } from './review';
import { runningUpdate } from './running-update';

import {
  addGameEndedListener,
  canReportErrors,
  deleteErrorReport,
  desktopBridge,
  isMac,
  engineTag,
  listErrorReports,
  listGames,
  saveErrorReport,
  type InstalledGame,
} from '../../modules/retrodex-engine';

// Public by design: it can only call retrodex_report(), which adds a row,
// and the online counter functions (online-players.ts).
// Reading reports needs the project's secret key (never in the app).
// EXPO_PUBLIC_REPORTS_URL is for tests.
export const SUPABASE_URL = process.env.EXPO_PUBLIC_REPORTS_URL || 'https://ycwtscqmegwdqnyuhpvk.supabase.co';
export const SUPABASE_KEY = 'sb_publishable_EEne7_2f4HuOAM813AmDdA_LvNPrCsx';

const INSTALL_ID_KEY = 'retrodex.installId';
const ENABLED_KEY = 'retrodex.errorReports.enabled';

/** On iPhone and iPad the anonymous data waits for a yes (consent.ts). */
export const ON_BY_DEFAULT = Platform.OS !== 'ios';

let flushing = false;

/** Random id of this installation (not linked to the person or the phone). */
export async function installId(): Promise<string> {
  let id = await AsyncStorage.getItem(INSTALL_ID_KEY);
  // Ids saved by older versions on broken emulators ("NaN…") are replaced.
  if (!isUuid(id)) {
    id = randomUuid();
    await AsyncStorage.setItem(INSTALL_ID_KEY, id);
  }
  return id;
}

/** What a saved switch means: with nothing saved it is the platform's default. */
export function isOn(saved: string | null): boolean {
  return saved === null ? ON_BY_DEFAULT : saved !== 'false';
}

export async function isReportingEnabled(): Promise<boolean> {
  return isOn(await AsyncStorage.getItem(ENABLED_KEY));
}

export async function setReportingEnabled(enabled: boolean): Promise<void> {
  await AsyncStorage.setItem(ENABLED_KEY, enabled ? 'true' : 'false');
}

function errorText(e: unknown): { message: string; backtrace?: string } {
  if (e instanceof Error) {
    const code = (e as { code?: string }).code;
    return { message: `${code ? `[${code}] ` : ''}${e.name}: ${e.message}`, backtrace: e.stack };
  }
  return { message: String(e) };
}

/**
 * Saves an app-side error (import, patch, covers…) for the next flush.
 * `kind` says where it happened; `extra` holds small context values.
 */
export function reportError(kind: string, e: unknown, extra?: Record<string, unknown>): void {
  try {
    saveErrorReport({ kind, ...errorText(e), extra });
    void flushErrorReports();
  } catch {
    // Reporting must never break the app.
  }
}

/** What the player wrote about a game (Library → menu of the game). */
export function reportProblem(game: InstalledGame, text: string): void {
  saveErrorReport({ kind: 'user_report', message: text.trim().slice(0, 1000), game_path: game.path });
  void flushErrorReports();
}

/** The fewest letters a report must have: "non va" says nothing. */
export const REPORT_MIN_LETTERS = 10;

/**
 * Text of a report made with "Report a problem" in a game's own menu (RPG and
 * GBA/DS, every system): the game only saves it, with the log of that moment.
 * It is sent once the player has said what happened (asked by the app when the
 * game is over), so that no report arrives empty.
 */
const FROM_GAME = 'Problem reported by the player';

function fromGame(json: string): Record<string, unknown> | null {
  try {
    const r = JSON.parse(json) as Record<string, unknown>;
    return r.kind === 'user_report' && r.message === FROM_GAME ? r : null;
  } catch {
    return null;
  }
}

/** Reports from a game's menu still waiting for the player's words, oldest first. */
export function waitingGameReports(): { id: string; gamePath: string }[] {
  if (!canReportErrors()) return [];
  try {
    return listErrorReports().flatMap((item) => {
      const r = fromGame(item.json);
      return r ? [{ id: item.id, gamePath: typeof r.game_path === 'string' ? r.game_path : '' }] : [];
    });
  } catch {
    return [];
  }
}

/** Adds what the player wrote to a report from a game's menu, and sends it. */
export function completeGameReport(id: string, text: string): void {
  try {
    const item = listErrorReports().find((r) => r.id === id);
    const r = item && fromGame(item.json);
    if (!r) return;
    saveErrorReport({ ...r, message: text.trim().slice(0, 1000) });
    deleteErrorReport(id);
    void flushErrorReports();
  } catch {
    // Reporting must never break the app.
  }
}

/** The player chose not to send it. */
export function dropGameReport(id: string): void {
  try {
    deleteErrorReport(id);
  } catch {
    // ignore
  }
}

/** Saves JS crashes before React Native shows the red screen / closes. */
export function installJsErrorHandler(): void {
  const g = globalThis as unknown as {
    ErrorUtils?: {
      getGlobalHandler(): (error: unknown, isFatal?: boolean) => void;
      setGlobalHandler(handler: (error: unknown, isFatal?: boolean) => void): void;
    };
  };
  const utils = g.ErrorUtils;
  if (!utils || !canReportErrors()) return;
  const previous = utils.getGlobalHandler();
  utils.setGlobalHandler((error, isFatal) => {
    try {
      saveErrorReport({ kind: isFatal ? 'js_fatal' : 'js', ...errorText(error) });
    } catch {
      // ignore
    }
    previous(error, isFatal);
  });
}

function gameFor(path: unknown, games: InstalledGame[]): InstalledGame | undefined {
  if (typeof path !== 'string' || !path) return undefined;
  const clean = path.replace(/[\\/]+$/, '');
  return games.find((g) => g.path.replace(/[\\/]+$/, '') === clean);
}

/** Sends the saved reports (oldest first). Safe to call often. */
export async function flushErrorReports(): Promise<void> {
  if (flushing || !canReportErrors()) return;
  flushing = true;
  try {
    // The speed of the games goes its own way (speed-report.ts).
    let pending = listErrorReports().filter((r) => !r.json.includes('"kind":"speed"'));
    if (pending.length === 0) return;
    await noteReports(pending);
    if (!(await isReportingEnabled())) {
      // Turned off: only what the player chose to send, the others are not kept
      // forever. Not asked yet (iPhone and iPad): the others wait for the answer.
      const chosen = pending.filter((r) => r.json.includes('"user_report"'));
      if ((await AsyncStorage.getItem(ENABLED_KEY)) !== null) {
        pending.filter((r) => !chosen.includes(r)).forEach((r) => deleteErrorReport(r.id));
      }
      pending = chosen;
    }
    const id = await installId();
    let games: InstalledGame[] = [];
    try {
      games = listGames();
    } catch {
      // ignore
    }
    const constants = Platform.constants as {
      Model?: string;
      Manufacturer?: string;
      Release?: string;
      osVersion?: string;
      interfaceIdiom?: string;
    };
    const ios = Platform.OS === 'ios';
    const pc = desktopBridge() !== null;
    for (const item of pending) {
      let report: Record<string, unknown>;
      try {
        report = JSON.parse(item.json);
      } catch {
        deleteErrorReport(item.id);
        continue;
      }
      // Waits for the player's words (waitingGameReports).
      if (report.kind === 'user_report' && report.message === FROM_GAME) continue;
      const game = gameFor(report.game_path, games);
      const folder =
        game?.folder ??
        (typeof report.game_path === 'string' ? report.game_path.split(/[\\/]/).pop() : undefined);
      // mkxp-z shows fatal Ruby errors ("Script 'X' line N: Y occurred.")
      // in a plain dialog, so the native side cannot always tell them apart.
      const kind =
        report.kind === 'engine_message' && / occurred\./.test(String(report.message ?? ''))
          ? 'ruby'
          : report.kind;
      const body = {
        install_id: id,
        kind,
        occurred_at: report.occurred_at,
        message: report.message,
        backtrace: report.backtrace,
        log_tail: report.log_tail,
        app_version: Constants.expoConfig?.version,
        update_id: runningUpdate()?.id ?? 'embedded',
        engine_tag: engineTag(),
        device_model: pc
          ? isMac()
            ? 'Mac'
            : 'PC'
          : ios
            ? `Apple ${constants.interfaceIdiom ?? ''}`.trim()
            : [constants.Manufacturer, constants.Model].filter(Boolean).join(' '),
        // On iPhone/iPad the same column holds the iOS version, on a computer its system.
        android_version: pc
          ? (/Windows NT [\d.]+|Mac OS X [\d_.]+/.exec(globalThis.navigator?.userAgent ?? '')?.[0] ?? (isMac() ? 'macOS' : 'Windows'))
          : ios
            ? `iOS ${constants.osVersion ?? ''}`
            : `${constants.Release ?? ''} (API ${Platform.Version})`,
        game_title: game?.title,
        game_folder: folder,
        patch_name: game?.patchLanguage
          ? [game.patchLanguage, game.patchAuthor].filter(Boolean).join(' · ')
          : undefined,
        dedupe_key: `${kind}:${String(report.message ?? '').slice(0, 150)}`,
        extra: report.extra,
      };
      let res: Response;
      try {
        res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/retrodex_report`, {
          method: 'POST',
          headers: {
            apikey: SUPABASE_KEY,
            Authorization: `Bearer ${SUPABASE_KEY}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ report: body }),
        });
      } catch {
        return; // offline: try again at the next start or return to the app
      }
      // 2xx: stored (or dropped by the server's limits). 4xx: the report is
      // malformed, retrying would not help. 5xx: keep it for later.
      if (res.status < 500) deleteErrorReport(item.id);
      else return;
    }
  } catch {
    // Reporting must never break the app.
  } finally {
    flushing = false;
  }
}

/**
 * Flushes at start, every time the app comes back, and when a game ends:
 * on iPhone and on a computer the app stays active during a game, so a
 * report written in the game ("Report a problem") would otherwise wait for
 * the next start.
 */
export function startErrorReporting(): () => void {
  installJsErrorHandler();
  void flushErrorReports();
  const sub = AppState.addEventListener('change', (state) => {
    if (state === 'active') void flushErrorReports();
  });
  const ended = addGameEndedListener(() => void flushErrorReports());
  return () => {
    sub.remove();
    ended.remove();
  };
}
