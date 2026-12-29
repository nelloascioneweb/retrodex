/**
 * Cloud saves in the app: the account, what each screen shows and the dialogs.
 * The rules of the sync are in core/sync.ts; the look is in
 * components/cloud-screens.tsx.
 *
 * Nothing here runs until the player signs in: without an account the app
 * works as if this file did not exist.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import i18n, { t } from 'i18next';
import { useSyncExternalStore } from 'react';
import { AppState, Platform, ToastAndroid } from 'react-native';

import {
  cloudNative,
  desktopBridge,
  listGames,
  listSaveCopies,
  restoreSaveCopy,
  type InstalledGame,
} from '../../modules/retrodex-engine';
import { Alert } from '@/lib/alert';
import { reportError } from '@/lib/error-report';
import { loadPlayHistory, markPlayed } from '@/lib/play-history';

import { CLOUD_URL } from './config';
import { CloudApi, type Account, type Provider } from './core/api';
import { Sync, type LocalSave, type Place, type SendResult } from './core/sync';
import {
  ExpiredError,
  OfflineError,
  type CloudRevision,
  type CloudSave,
  type Device,
  type GameState,
  type Memory,
  type SyncGame,
} from './core/types';
import { cancelSignIn, resumeSignIn, signIn } from './login';
import { getSecret, setSecret } from './secrets';

const ACCOUNT_KEY = 'retrodex.cloud.account';
const AUTO_KEY = 'retrodex.cloud.auto';
const MEMORY_KEY = 'retrodex.cloud.memory';
/** How long the "checking" window stays away: with a good connection it never shows. */
const CHECK_AFTER = 350;
const RETRY_EVERY = 60_000;
/** With the app in sight. */
const REFRESH_EVERY = 5 * 60_000;
/** Coming back to the app: the player may just have played on another device. */
const REFRESH_BACK = 30_000;

type SavedAccount = Account & { expired?: boolean };

export type Dialog =
  | { kind: 'busy'; text: 'signing' | 'copying' | 'switching' | 'searching'; count?: number; cancel?: boolean }
  | { kind: 'first'; games: { game: SyncGame; savedAt: number }[] }
  | { kind: 'done'; games: SyncGame[] }
  /** failed: the save did not arrive, the player can try again. */
  | { kind: 'found'; game: SyncGame; cloud: CloudSave; failed?: boolean }
  /** The cloud has a later save and it did not get here. */
  | { kind: 'behind'; game: SyncGame; cloud: CloudSave; note: 'offline' | 'failed' }
  /** bringing: the player chose the cloud's save, so the game never starts without it. */
  | { kind: 'check'; game: SyncGame; bringing?: boolean }
  | { kind: 'pick'; game: SyncGame; local: LocalSave; cloud: CloudSave }
  | { kind: 'match'; game: SyncGame; local: LocalSave; cloud: CloudSave }
  | { kind: 'version'; game: SyncGame; local: LocalSave | null; label: string; cloud: CloudSave }
  /** Saves of another program: then the game opens, unless it was only a search. */
  | { kind: 'outside'; game: SyncGame; savedAt: number; place: string; from: 'play' | 'added' | 'asked'; replaces: boolean }
  | { kind: 'broughtIn'; game: SyncGame; next: 'signIn' | 'inCloud' | 'later' | null }
  | { kind: 'restore'; cloud: CloudSave; revision: CloudRevision }
  | { kind: 'signOut' }
  | { kind: 'delete' }
  | { kind: 'info'; title: string; text: string };

export type Page = { name: 'account' } | { name: 'cloud' } | { name: 'versions'; slot: string; title: string };

export type CloudState = {
  account: { provider: Provider; email: string | null } | null;
  expired: boolean;
  auto: boolean;
  offline: boolean;
  /** How to sign in, as the server offers it. */
  providers: Provider[];
  /** State of each installed game, by path. */
  games: Record<string, GameState>;
  saves: CloudSave[];
  places: Record<string, Place>;
  pages: Page[];
  versions: CloudRevision[] | null;
  dialog: Dialog | null;
  toast: string | null;
};

let state: CloudState = {
  account: null,
  expired: false,
  auto: true,
  offline: false,
  providers: ['google', 'apple'],
  games: {},
  saves: [],
  places: {},
  pages: [],
  versions: null,
  dialog: null,
  toast: null,
};
const listeners = new Set<() => void>();

function set(patch: Partial<CloudState>) {
  state = { ...state, ...patch };
  listeners.forEach((l) => l());
}

export function useCloud(): CloudState {
  return useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => state,
    () => state
  );
}

const native = cloudNative();

/** True when this build can sync and a server is configured. */
export const cloudAvailable = !!native && !!CLOUD_URL;

let account: SavedAccount | null = null;
const api = new CloudApi(CLOUD_URL, () => account?.token ?? null);

const device: Device = {
  info: (path) => native!.gameInfo(path),
  saves: (path) => native!.listSaves(path),
  read: (path, name) => native!.readSave(path, name),
  replace: (path, files) => native!.replaceSaves(path, files),
};

const sync = new Sync(
  device,
  api,
  {
    async load() {
      try {
        return JSON.parse((await AsyncStorage.getItem(MEMORY_KEY)) ?? 'null') as Memory | null;
      } catch {
        return null;
      }
    },
    save: (memory) => AsyncStorage.setItem(MEMORY_KEY, JSON.stringify(memory)),
  },
  Date.now,
  (err) => reportError('cloud.send', err)
);

const active = () => cloudAvailable && !!account && !state.expired && state.auto;
const toSync = (g: InstalledGame): SyncGame => ({ path: g.path, title: g.title });
const installed = () => listGames().map(toSync);

// ---------- words ----------

/** Written with a wrong clock, here or on the other device. */
export const inFuture = (time: number) => time > Date.now() + 120_000;

/** "today at 18:30", "on 3 November at 21:15" */
export function when(time: number): string {
  const day = (x: number) => {
    const d = new Date(x);
    return Date.UTC(d.getFullYear(), d.getMonth(), d.getDate());
  };
  const d = new Date(time);
  const clock = `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
  const days = Math.round((day(Date.now()) - day(time)) / 86_400_000);
  if (days === 0) return t('cloud.today', { time: clock });
  if (days === 1) return t('cloud.yesterday', { time: clock });
  if (days > 1 && days < 7) return t('cloud.daysAgo', { count: days, time: clock });
  const year = d.getFullYear() === new Date().getFullYear() ? undefined : 'numeric';
  const date = d.toLocaleDateString(i18n.language, { day: 'numeric', month: 'long', year });
  // Italian: "l'8 novembre", "l'11 novembre".
  return t([8, 11].includes(d.getDate()) ? 'cloud.onDateVowel' : 'cloud.onDate', { date, time: clock });
}

export function deviceLabel(s: { device: string; platform: string }): string {
  if (s.platform === 'windows') return t('cloud.deviceWindows');
  if (s.platform === 'mac') return t('cloud.deviceMac');
  if (s.platform === 'ios') return s.device || 'iPhone';
  if (s.platform === 'android') return s.device ? t('cloud.deviceBrand', { brand: s.device }) : t('cloud.deviceAndroid');
  return s.device || t('cloud.deviceOther');
}

let toastTimer: ReturnType<typeof setTimeout> | undefined;

function say(text: string, ms = 4500) {
  clearTimeout(toastTimer);
  set({ toast: text });
  toastTimer = setTimeout(() => set({ toast: null }), ms);
}

/** A message to read while the game opens: on Android it stays above the game. */
function sayOverGame(text: string) {
  if (Platform.OS === 'android') ToastAndroid.show(text, ToastAndroid.LONG);
  else say(text);
}

// ---------- errors ----------

function failed(err: unknown) {
  if (err instanceof OfflineError) set({ offline: true });
  else if (err instanceof ExpiredError) expire();
  else reportError('cloud', err);
}

function expire() {
  if (!account || state.expired) return;
  account = { ...account, expired: true };
  void setSecret(ACCOUNT_KEY, JSON.stringify(account)).catch(() => {});
  set({ expired: true });
}

// ---------- what the screens show ----------

let refreshing: Promise<void> | null = null;
let lastRefresh = 0;

/** States of the games from what is known, without network. */
async function redraw(): Promise<void> {
  if (!account) return set({ games: {}, saves: [], places: {} });
  const games = installed();
  const states: Record<string, GameState> = {};
  for (const g of games) {
    try {
      states[g.path] = await sync.state(g);
    } catch {
      // A game that cannot be read has no state.
    }
  }
  set({ games: states, saves: await sync.known(), places: await sync.places(games) });
}

/** Asks the cloud for news and sends what waits. Never shows anything by itself. */
export function refreshCloud(force = false, every = REFRESH_EVERY): Promise<void> {
  if (!active() || playing || entering || state.dialog?.kind === 'first') return Promise.resolve();
  if (!force && Date.now() - lastRefresh < every) return redraw();
  return (refreshing ??= (async () => {
    try {
      await sync.refresh();
      lastRefresh = Date.now();
      set({ offline: false });
      results(await sync.sendAll(installed()));
    } catch (e) {
      failed(e);
    } finally {
      refreshing = null;
      await redraw();
    }
  })());
}

function results(list: SendResult[]) {
  if (list.includes('expired')) expire();
  if (list.includes('offline')) set({ offline: true });
}

// ---------- account ----------

function open(a: SavedAccount | null) {
  account = a;
  set({ account: a && { provider: a.provider, email: a.email }, expired: !!a?.expired });
}

/** Signing in for the first time: nothing is copied before the player says so, not even when the app comes back to the front. */
let entering = false;

async function entered(a: Account): Promise<void> {
  const again = state.expired;
  await setSecret(ACCOUNT_KEY, JSON.stringify(a));
  entering = !again;
  try {
    await welcome(a, again);
  } finally {
    entering = false;
  }
}

async function welcome(a: Account, again: boolean) {
  open(a);
  await setAutoFlag(true);
  if (!again) await sync.forget();
  try {
    if (again) {
      set({ dialog: null });
      say(t('cloud.signedInAgain'));
      await refreshCloud(true);
      return;
    }
    const history = await loadPlayHistory();
    await sync.counted(Object.fromEntries(installed().map((g) => [g.path, history[g.path]?.totalMs ?? 0])));
    const games = await sync.toCopy(installed());
    lastRefresh = Date.now();
    set({ offline: false });
    await redraw();
    if (games.length) set({ dialog: { kind: 'first', games } });
    else {
      set({ dialog: null });
      say(t(state.saves.length ? 'cloud.signedInFound' : 'cloud.signedIn'));
    }
  } catch (e) {
    failed(e);
    set({ dialog: null });
    say(t('cloud.signedIn'));
  }
}

let signing = 0;

export async function startSignIn(provider: Provider): Promise<void> {
  const mine = ++signing;
  set({ dialog: { kind: 'busy', text: 'signing', cancel: true } });
  try {
    await api.providers();
    const a = await signIn(api, provider);
    if (mine !== signing) return;
    if (!a) {
      set({ dialog: null });
      say(t('cloud.signInCancelled'));
      return;
    }
    await entered(a);
  } catch (e) {
    if (mine !== signing) return;
    if (e instanceof OfflineError) set({ dialog: { kind: 'info', title: t('cloud.offline'), text: t('cloud.offlineSignIn') } });
    else {
      reportError('cloud.signIn', e);
      set({ dialog: { kind: 'info', title: t('cloud.signInFailed'), text: t('cloud.signInFailedText') } });
    }
  }
}

export function stopSignIn(): void {
  signing++;
  cancelSignIn();
  set({ dialog: null });
}

/** First sign-in: copies the saves that are already here. */
export async function copyFirst(yes: boolean): Promise<void> {
  if (state.dialog?.kind !== 'first') return;
  const { games } = state.dialog;
  if (!yes) {
    set({ dialog: null });
    await setAutoFlag(false);
    say(t('cloud.firstNo'), 6500);
    return;
  }
  set({ dialog: { kind: 'busy', text: 'copying', count: games.length } });
  const sent: SyncGame[] = [];
  let last: SendResult = 'sent';
  for (const { game } of games) {
    last = await sync.send(game);
    if (last === 'sent' || last === 'same') sent.push(game);
    else if (last === 'offline' || last === 'expired') break;
  }
  results([last]);
  await redraw();
  if (sent.length) set({ dialog: { kind: 'done', games: sent } });
  else set({ dialog: { kind: 'info', title: t('cloud.offline'), text: t('cloud.firstLater') } });
}

async function setAutoFlag(on: boolean) {
  set({ auto: on });
  await AsyncStorage.setItem(AUTO_KEY, on ? '1' : '0');
}

export async function setAuto(on: boolean): Promise<void> {
  await setAutoFlag(on);
  if (on) await refreshCloud(true);
}

export function askSignOut(): void {
  set({ dialog: { kind: 'signOut' } });
}

export async function signOut(): Promise<void> {
  void api.signOut().catch(() => {});
  await leaveAccount();
  say(t('cloud.signedOut'));
}

async function leaveAccount() {
  await setSecret(ACCOUNT_KEY, null);
  await sync.forget();
  open(null);
  set({ dialog: null, games: {}, saves: [], places: {}, pages: state.pages.slice(0, 1) });
}

export function askDelete(): void {
  set({ dialog: { kind: 'delete' } });
}

export async function deleteAccount(): Promise<void> {
  try {
    await api.deleteAccount();
  } catch (e) {
    if (e instanceof ExpiredError) {
      expire();
      set({ dialog: { kind: 'info', title: t('cloud.expiredTitle'), text: t('cloud.deleteExpired') } });
    } else set({ dialog: { kind: 'info', title: t('cloud.offline'), text: t('cloud.offlineDelete') } });
    return;
  }
  await leaveAccount();
  say(t('cloud.deleted'), 6500);
}

// ---------- pages ----------

export function openAccount(): void {
  set({ pages: [{ name: 'account' }] });
  api
    .providers()
    .then((providers) => providers.length && set({ providers, offline: false }))
    .catch(() => {});
  if (account) void refreshCloud(true);
}

export function openCloudList(): void {
  set({ pages: [...state.pages, { name: 'cloud' }] });
  void refreshCloud(true);
}

export function openVersions(slot: string, title: string): void {
  set({ pages: [...state.pages, { name: 'versions', slot, title }], versions: null });
  api
    .versions(slot)
    .then((versions) => set({ versions, offline: false }))
    .catch(failed);
}

/** "Previous versions" in a game's menu. */
export async function openGameVersions(game: InstalledGame): Promise<void> {
  const save = await sync.slotOf(toSync(game)).catch(() => null);
  if (save) openVersions(save.slot, game.title);
  else set({ dialog: { kind: 'info', title: game.title, text: t('cloud.versionsNone') } });
}

export function back(): void {
  if (state.dialog) closeDialog();
  else set({ pages: state.pages.slice(0, -1) });
}

export function closePages(): void {
  set({ pages: [], dialog: null });
}

/** The way out of a dialog that changes nothing. */
export function closeDialog(): void {
  const d = state.dialog;
  if (d?.kind === 'busy') {
    if (d.cancel) stopSignIn();
    return;
  }
  if (d?.kind === 'check') return d.bringing ? stopBringing() : void skipCheck();
  // A real choice: closing it must not turn the sync off without saying it.
  if (d?.kind === 'first') return;
  set({ dialog: null });
}

export function askRestore(cloud: CloudSave, revision: CloudRevision): void {
  set({ dialog: { kind: 'restore', cloud, revision } });
}

export async function restore(cloud: CloudSave, revision: CloudRevision): Promise<void> {
  set({ dialog: null });
  try {
    await sync.restore(cloud.slot, revision.rev);
    say(t('cloud.restored'));
  } catch (e) {
    failed(e);
    say(t(e instanceof OfflineError ? 'cloud.offlineTry' : 'cloud.notWritten'));
  }
  // Also after an error: the cloud may have gone on, and only this device not.
  await api.versions(cloud.slot).then((versions) => set({ versions }), () => {});
  await redraw();
}

// ---------- playing ----------

/** Opens the game; false when it could not start. */
type Launch = () => boolean;
let launch: Launch | null = null;
type Check = { skipped: boolean; game: SyncGame; away?: Promise<Elsewhere | null> };
let checking: Check | null = null;
/** A save that only the cloud has; version: of another version of the game, and this is the one here. */
type Elsewhere = { cloud: CloudSave; version?: string };
let playing: SyncGame | null = null;

/** Opens the game, after closing whatever is on screen. */
async function go(game: SyncGame, message?: string) {
  const start = launch;
  launch = null;
  checking = null;
  const shown = state.dialog !== null;
  if (active()) await sync.written(game.path);
  set({ dialog: null });
  // iOS cannot open the game's window while a dialog is still closing.
  if (shown && Platform.OS === 'ios') await new Promise((r) => setTimeout(r, 400));
  if (message) sayOverGame(message);
  if (active()) {
    playing = game;
    try {
      native!.watchSaves(game.path);
    } catch {
      // The save is copied at the end of the game anyway.
    }
  }
  if (start?.()) return;
  playing = null;
  if (active()) native!.watchSaves('');
}

/**
 * "Play": brings the most recent save here first, or asks. [start] opens the
 * game; without an account it is called right away.
 */
export async function play(g: InstalledGame, start: Launch): Promise<void> {
  const game = toSync(g);
  if (checking || state.dialog) return;
  const desktop = desktopBridge();
  if (desktop) {
    const outside = await desktop.outsideSaves(game.path, 'play').catch(() => null);
    if (outside) {
      launch = start;
      set({ dialog: { kind: 'outside', game, ...outside, from: 'play', replaces: false } });
      return;
    }
  }
  launch = start;
  await check(game);
}

async function check(game: SyncGame): Promise<void> {
  if (!active()) return go(game, state.expired && state.auto ? t('cloud.expiredPlay') : undefined);
  if (checking) return;
  const away = sync.elsewhere(game).catch(() => null);
  const mine: Check = (checking = { skipped: false, game, away });
  const timer = setTimeout(() => {
    if (checking === mine && !state.dialog) set({ dialog: { kind: 'check', game } });
  }, CHECK_AFTER);
  const answer = await sync.beforePlay(game, () => mine.skipped);
  clearTimeout(timer);
  if (mine.skipped) return;
  if (answer.kind === 'away') {
    checking = null;
    set({ dialog: { kind: 'found', game, cloud: answer.cloud, failed: true } });
    return;
  }
  if (answer.kind === 'behind') {
    checking = null;
    set({ dialog: { kind: 'behind', game, cloud: answer.cloud, note: answer.note } });
    return;
  }
  if (answer.kind === 'pick' || answer.kind === 'match') {
    checking = null;
    set({ dialog: { kind: answer.kind, game, local: answer.local, cloud: answer.cloud } });
    return;
  }
  if (answer.kind === 'version') {
    checking = null;
    const { local, label, cloud } = answer;
    set({ dialog: { kind: 'version', game, local, label, cloud } });
    return;
  }
  set({ offline: answer.note === 'offline' });
  if (answer.note === 'expired') {
    expire();
    if (await away) {
      // Said once before starting from zero: the next "Play" opens the game.
      checking = null;
      launch = null;
      set({ dialog: { kind: 'info', title: t('cloud.expiredTitle'), text: t('cloud.expiredAway') } });
      return;
    }
  }
  const message =
    answer.note === 'resumed' && answer.from
      ? t(answer.kept ? 'cloud.resumedKept' : 'cloud.resumed', { when: when(answer.from.savedAt), device: deviceLabel(answer.from) })
      : answer.note === 'expired'
        ? t('cloud.expiredPlay')
        : answer.note === 'offline'
          ? t('cloud.offlinePlay')
          : answer.note === 'failed'
            ? t('cloud.notWritten')
            : undefined;
  await go(game, message);
}

/** "Play now": does not wait for the cloud. */
export async function skipCheck(): Promise<void> {
  if (!checking) return set({ dialog: null });
  if (checking.skipped) return;
  const { game } = checking;
  checking.skipped = true;
  const away = await checking.away;
  if (!away) return go(game);
  // Playing now means starting from zero: never without saying it.
  checking = null;
  const { cloud, version } = away;
  set({
    dialog:
      version === undefined ? { kind: 'found', game, cloud } : { kind: 'version', game, local: null, label: version, cloud },
  });
}

/** The player no longer wants to wait for the save of the cloud: back to the library. The save is written here only if it had already arrived. */
export function stopBringing(): void {
  if (checking) checking.skipped = true;
  checking = null;
  launch = null;
  set({ dialog: null });
}

/** Runs a choice of the player, then opens the game. [bringing]: the choice is the cloud's save. */
async function choose(game: SyncGame, job: (skipped: () => boolean) => Promise<void>, message: string, bringing = true) {
  // The same button pressed twice.
  if (checking) return;
  const mine: Check = (checking = { skipped: false, game });
  set({ dialog: { kind: 'check', game, bringing } });
  try {
    await job(() => mine.skipped);
    if (mine.skipped) return;
    await go(game, message);
  } catch (e) {
    if (mine.skipped) return;
    checking = null;
    failed(e);
    set({ dialog: { kind: 'info', title: t('cloud.choiceFailed'), text: t('cloud.choiceFailedText') } });
  }
}

export function pickLocal(game: SyncGame): Promise<void> {
  return choose(game, () => sync.keepLocal(game), t('cloud.keptLocal'), false);
}

export function pickCloud(game: SyncGame): Promise<void> {
  return choose(game, (skipped) => sync.takeCloud(game, skipped), t('cloud.keptCloud'));
}

/** Two playthroughs of a game: go on with the one that is here. */
export function stayWithMatch(game: SyncGame, slot: string): Promise<void> {
  return stayWithMine(game, slot, t('cloud.matchLocal'));
}

export function pickMatch(game: SyncGame, slot: string): Promise<void> {
  return choose(game, (skipped) => sync.takeMatch(game, slot, skipped), t('cloud.matchCloud'));
}

/** From the list of saves: brings another playthrough here, without opening the game. */
export async function switchTo(slot: string): Promise<void> {
  if (!active()) return;
  const game = await sync.gameFor(installed(), slot);
  if (!game || playing || state.dialog) return;
  set({ dialog: { kind: 'busy', text: 'switching' } });
  try {
    await sync.takeMatch(game, slot);
    set({ dialog: null });
    say(t('cloud.matchDone'));
  } catch (e) {
    failed(e);
    set({ dialog: { kind: 'info', title: t('cloud.choiceFailed'), text: t('cloud.choiceFailedText') } });
  }
  await redraw();
}

/** Another save is in the cloud: play on with what is here. */
export async function stayWithMine(game: SyncGame, slot: string, message?: string): Promise<void> {
  // Not waited for: a check that was skipped may still be asking the cloud.
  sync.ignoreVersion(game, slot).catch(failed);
  void sync.send(game).then((r) => results([r]));
  await go(game, message);
}

export function tryOtherVersion(game: SyncGame, slot: string): Promise<void> {
  return choose(game, (skipped) => sync.takeVersion(game, slot, skipped), t('cloud.otherVersionOpened'));
}

/** From a game's menu: looks for its saves on the whole computer. */
export async function searchOutside(g: InstalledGame): Promise<void> {
  const desktop = desktopBridge();
  if (!desktop || state.dialog) return;
  const game = toSync(g);
  set({ dialog: { kind: 'busy', text: 'searching' } });
  try {
    const outside = await desktop.outsideSaves(game.path, 'asked');
    const replaces = !!outside && (await native!.listSaves!(game.path)).length > 0;
    set({
      dialog: outside
        ? { kind: 'outside', game, ...outside, from: 'asked', replaces }
        : { kind: 'info', title: t('cloud.outNone'), text: t('cloud.outNoneText') },
    });
  } catch (e) {
    reportError('cloud.outside', e);
    set({ dialog: { kind: 'info', title: t('cloud.outNone'), text: t('cloud.outNoneText') } });
  }
}

export async function answerOutside(game: SyncGame, take: boolean, play: boolean): Promise<void> {
  const desktop = desktopBridge();
  const savedAt = state.dialog?.kind === 'outside' ? state.dialog.savedAt : 0;
  set({ dialog: null });
  try {
    if (take) {
      await desktop?.takeOutsideSaves(game.path);
      if (savedAt) await markPlayed(game.path, savedAt);
    } else await desktop?.ignoreOutsideSaves(game.path);
  } catch (e) {
    reportError('cloud.outside', e);
    set({ dialog: { kind: 'info', title: t('cloud.choiceFailed'), text: t('cloud.outsideFailed') } });
    return;
  }
  if (play) return check(game);
  if (take) await broughtIn(game);
}

/** Says that a save is here, and where else it is now. */
async function broughtIn(game: SyncGame): Promise<void> {
  let next: Extract<Dialog, { kind: 'broughtIn' }>['next'] = desktopBridge() && cloudAvailable && !account ? 'signIn' : null;
  if (active()) {
    const sent = await sync.send(game);
    results([sent]);
    // Not there yet, or the cloud has another save: the next start of the game sees to it.
    next = sent === 'sent' || sent === 'same' ? 'inCloud' : 'later';
  }
  set({ dialog: { kind: 'broughtIn', game, next } });
  await redraw();
}

/** A game was just added: is there a save waiting for it, in the cloud or on this computer? */
export async function gameAdded(path: string, start: (g: InstalledGame) => boolean): Promise<void> {
  const g = listGames().find((x) => x.path === path);
  if (!g) return;
  const cloud = active() ? await sync.found(toSync(g)) : null;
  if (active()) await redraw();
  if (!cloud) {
    const outside = await desktopBridge()?.outsideSaves(path, 'added').catch(() => null);
    if (state.dialog || playing) return;
    if (outside) set({ dialog: { kind: 'outside', game: toSync(g), ...outside, from: 'added', replaces: false } });
    else await offerCopy(g);
    return;
  }
  if (state.dialog) return;
  launch = () => start(g);
  set({ dialog: { kind: 'found', game: toSync(g), cloud } });
}

/** The game was here before and was deleted: its saves are still among the safety copies. */
async function offerCopy(g: InstalledGame): Promise<void> {
  const [copy] = await listSaveCopies(g.path).catch(() => []);
  if (!copy || (await native?.listSaves?.(g.path).catch(() => []))?.length) return;
  Alert.alert(t('library.keptTitle'), t('library.keptText', { when: when(copy.savedAt) }), [
    { text: t('library.keptNo'), style: 'cancel' },
    {
      text: t('library.keptYes'),
      onPress: async () => {
        try {
          await restoreSaveCopy(g.path, copy.id);
          await markPlayed(g.path, copy.savedAt);
          await broughtIn(toSync(g));
        } catch (e) {
          reportError('cloud.copy', e);
          Alert.alert(t('library.savesError', { message: (e as Error).message }));
        }
      },
    },
  ]);
}

export async function answerFound(game: SyncGame, resume: boolean): Promise<void> {
  // With nothing on screen a slow cloud would look like a button that does not work.
  set({ dialog: resume ? { kind: 'check', game, bringing: true } : null });
  if (!resume) await sync.startOver(game);
  await check(game);
}

/** The later save did not get here: tries again, or plays with the one of this device. */
export async function answerBehind(game: SyncGame, again: boolean): Promise<void> {
  if (!again) return go(game);
  set({ dialog: { kind: 'check', game, bringing: true } });
  await check(game);
}

/** The player is back from the game. */
export async function gameEnded(path: string, ms: number, totalMs: number): Promise<void> {
  if (!cloudAvailable) return;
  const game = playing ?? installed().find((g) => g.path === path);
  playing = null;
  if (!game || !account) return;
  try {
    native!.watchSaves('');
  } catch {
    // Not watching.
  }
  if (!active()) return;
  await sync.played(path, ms, totalMs);
  const r = await sync.send(game);
  results([r]);
  if (r !== 'offline') set({ offline: false });
  if (r === 'sent' || r === 'same') say(t('cloud.sent'), 3000);
  else if (r === 'offline') say(t('cloud.sentLater'));
  else if (r === 'pick') say(t('cloud.sentPick'), 6500);
  else if (r === 'failed') say(t('cloud.sentFailed'), 6500);
  await redraw();
}

/** Saves were imported by hand. */
export async function savesChanged(game: InstalledGame): Promise<void> {
  if (!active()) return;
  results([await sync.send(toSync(game))]);
  await redraw();
}

/** Text of the "delete game" question: is its save safe in the cloud? */
export async function deleteWarning(g: InstalledGame): Promise<'plain' | 'safe' | 'risk'> {
  if (!active()) return 'plain';
  const game = toSync(g);
  const read = () => sync.state(game).catch(() => 'pick' as const);
  let s = await read();
  if (s === 'wait') {
    await Promise.race([sync.send(game), new Promise((r) => setTimeout(r, 4000))]);
    s = await read();
  }
  return s === 'none' ? 'plain' : s === 'ok' || s === 'new' ? 'safe' : 'risk';
}

export async function gameDeleted(path: string): Promise<void> {
  if (!cloudAvailable || !account) return;
  await sync.removed(path);
  await redraw();
}

// ---------- start ----------

export function startCloud(): () => void {
  if (!cloudAvailable) return () => {};
  const load = (async () => {
    const [saved, auto] = await Promise.all([getSecret(ACCOUNT_KEY).catch(() => null), AsyncStorage.getItem(AUTO_KEY)]);
    set({ auto: auto !== '0' });
    if (saved) open(JSON.parse(saved) as SavedAccount);
    if (Platform.OS === 'android') {
      // The app was closed while the browser was open.
      const a = await resumeSignIn(api).catch(() => null);
      if (a) {
        set({ pages: [{ name: 'account' }] });
        return entered(a);
      }
    }
    await refreshCloud(true);
  })();
  load.catch((e) => reportError('cloud.start', e));

  const back = () => void refreshCloud(false, REFRESH_BACK);
  const app = AppState.addEventListener('change', (s) => {
    if (s === 'active') back();
  });
  // On a computer the window often stays in sight behind the others.
  if (desktopBridge()) globalThis.addEventListener('focus', back);
  // While a game runs: each save goes to the cloud as soon as it is written.
  const saves = native!.addListener?.('onSavesChanged', () => {
    if (playing && active()) void sync.send(playing).then((r) => results([r]));
  });
  const retry = setInterval(() => {
    if (AppState.currentState === 'active') void refreshCloud(Object.values(state.games).includes('wait'));
  }, RETRY_EVERY);
  return () => {
    app.remove();
    if (desktopBridge()) globalThis.removeEventListener('focus', back);
    saves?.remove();
    clearInterval(retry);
  };
}
