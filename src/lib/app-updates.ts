/**
 * Tells the user when a newer Retrodex is available, so friends testing the
 * app stay up to date without asking:
 *
 * - EAS Update (OTA, JS only): expo-updates downloads it in the background at
 *   start (checkAutomatically ON_LOAD) and here when the app comes back to the
 *   foreground; the prompt then offers "Restart now" instead of having to
 *   close and reopen the app twice.
 * - New APK (native changes): published as a GitHub Release with a tag like
 *   "v0.2.9" and the .apk attached. The app downloads it and opens Android's
 *   installer, which always asks the user to confirm. Builds without the
 *   native download (0.2.7) open the download in the browser instead.
 * - Windows and Mac: both ways too, without Expo. The program looks for newer
 *   pages by itself (desktop/src/page-updates.ts) and says when they are ready:
 *   same popup, "Restart now". A new .exe or .dmg in the releases is downloaded
 *   in the background, then "Restart and install" (desktop/src/app-updates.ts);
 *   if that fails, or before 0.2.18, the browser downloads it.
 *
 * The Google Play build never looks for APKs (apkUpdatesAllowed): it asks
 * Google Play instead (in-app updates). Usually a "flexible" update: Play
 * downloads it while the user plays, then "Restart and install". When the
 * update has been waiting for IMMEDIATE_AFTER_DAYS, Google's full-screen
 * update opens by itself. Both builds get EAS Updates.
 * When Play says the app was not taken from Play on this phone (-10: e.g.
 * the 0.2.16 APK on GitHub was the Play build by mistake, or another
 * account), a newer version on GitHub is only announced ("elsewhere"):
 * Play's rules forbid updating a Play app from another source.
 *
 * Shown as a popup when the app opens (UpdatePrompt) and in Settings.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import Constants from 'expo-constants';
import * as Linking from 'expo-linking';
import * as Updates from 'expo-updates';
import { useSyncExternalStore } from 'react';
import { AppState, Platform } from 'react-native';

import {
  addPageUpdateListener,
  apkUpdatesAllowed,
  canInstallApkUpdates,
  canInstallApks,
  canUsePlayUpdates,
  completePlayUpdate,
  desktopBridge,
  isMac,
  downloadApk,
  downloadDesktopApp,
  installApk,
  openInstallPermission,
  playUpdateCheck,
  startPlayUpdate,
  type PagePack,
  type PlayUpdateState,
} from '../../modules/retrodex-engine';
import i18n from '@/i18n';
import { Alert } from '@/lib/alert';
import { reportError } from '@/lib/error-report';

const RELEASES_URL = 'https://api.github.com/repos/nelloascioneweb/retrodex/releases?per_page=20';
/** Release tags of the app: "v0.2.9" or "0.2.9" (engine releases are "engine-…"). */
const APP_TAG = /^v?(\d+)\.(\d+)\.(\d+)$/;

const APK_CHECK_KEY = 'retrodex.updates.apkCheck';
const ELSEWHERE_CHECK_KEY = 'retrodex.updates.elsewhereCheck';
const DISMISSED_KEY = 'retrodex.updates.dismissed';
/** Automatic checks: GitHub at most every 3 hours, EAS Update every 30 minutes. */
const APK_CHECK_EVERY = 3 * 60 * 60 * 1000;
const OTA_CHECK_EVERY = 30 * 60 * 1000;
/** Play build: after this many days with the update waiting, Google's full-screen update opens. */
const IMMEDIATE_AFTER_DAYS = 7;
/** "Later" hides the popup for the same update for a day (Settings still shows it). */
const DISMISS_FOR = 24 * 60 * 60 * 1000;

export type ApkRelease = {
  version: string;
  /** Bullet points from the release description ("- …" lines). */
  notes: string[];
  /** Direct download of the .apk asset. */
  url: string;
  /** Size in bytes. */
  size: number;
  /** Release page on GitHub. */
  page: string;
};

/** A newer version on Google Play (Play build). */
export type PlayUpdate = {
  version: string;
  versionCode: number;
  /** Google's full-screen update instead of the download in the background. */
  immediate: boolean;
};

export type PlayDownload =
  | { phase: 'idle' }
  | { phase: 'downloading'; percent: number }
  /** Downloaded by Play: "Restart and install". */
  | { phase: 'downloaded' }
  | { phase: 'error' };

export type ApkDownload =
  | { phase: 'idle' }
  | { phase: 'downloading'; percent: number }
  /** Downloaded, waiting for the user to allow "install unknown apps". */
  | { phase: 'permission'; path: string }
  /** Android's installer was opened. */
  | { phase: 'installing'; path: string }
  /** On a computer: "Restart and install". */
  | { phase: 'downloaded' }
  | { phase: 'error' };

export type UpdatesState = {
  /** Newer APK on GitHub Releases, if any. */
  apk: ApkRelease | null;
  apkDownload: ApkDownload;
  /** Newer version on Google Play (Play build), if any. */
  play: PlayUpdate | null;
  /** Play build that Play does not own: a newer version exists, only announced. */
  elsewhere: ApkRelease | null;
  playDownload: PlayDownload;
  /** On a computer: newer pages, downloaded and waiting for a restart. */
  pages: PagePack | null;
  /** A manual check from Settings is running. */
  checking: boolean;
  /** Result of the last manual check, for Settings ("You're up to date"). */
  checkResult: 'none' | 'upToDate' | 'error' | null;
  /** Popups hidden with "Later": update key -> time. */
  dismissed: Record<string, number>;
  loaded: boolean;
};

let state: UpdatesState = {
  apk: null,
  apkDownload: { phase: 'idle' },
  play: null,
  elsewhere: null,
  playDownload: { phase: 'idle' },
  pages: null,
  checking: false,
  checkResult: null,
  dismissed: {},
  loaded: false,
};
const listeners = new Set<() => void>();

function setState(patch: Partial<UpdatesState>) {
  state = { ...state, ...patch };
  listeners.forEach((l) => l());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/** App-side update state (new APK, download). For the small updates see useSmallUpdate(). */
export function useAppUpdates(): UpdatesState {
  return useSyncExternalStore(subscribe, () => state);
}

/** A correction that only needs a restart: an EAS Update, on a computer newer pages. */
export function useSmallUpdate(): { pending: boolean; id: string; busy: boolean } {
  const { isUpdatePending, downloadedUpdate, isChecking, isDownloading } = Updates.useUpdates();
  const { pages } = useAppUpdates();
  if (desktopBridge()) return { pending: !!pages, id: pages ? String(pages.build) : 'pending', busy: false };
  return { pending: isUpdatePending, id: downloadedUpdate?.updateId ?? 'pending', busy: isChecking || isDownloading };
}

/** Version of the installed app (runtimeVersion follows it; on a computer it is empty, not null). */
export function installedVersion(): string {
  return Updates.runtimeVersion || (Constants.expoConfig?.version ?? '0.0.0');
}

function parseVersion(v: string): number[] | null {
  const m = APP_TAG.exec(v.trim());
  return m ? [Number(m[1]), Number(m[2]), Number(m[3])] : null;
}

export function isNewerVersion(candidate: string, current: string): boolean {
  const a = parseVersion(candidate);
  const b = parseVersion(current);
  if (!a || !b) return false;
  for (let i = 0; i < 3; i++) if (a[i] !== b[i]) return a[i] > b[i];
  return false;
}

/** Bullet points of a release description, without Markdown decorations. */
export function releaseNotes(body: string | null | undefined): string[] {
  return (body ?? '')
    .split(/\r?\n/)
    .map((line) => /^\s*[-*•]\s+(.+)$/.exec(line)?.[1])
    .filter((line): line is string => !!line)
    .map((line) => line.replace(/\*\*|__|`/g, '').replace(/\[([^\]]+)\]\([^)]+\)/g, '$1').trim())
    .slice(0, 8);
}

type GitHubRelease = {
  tag_name: string;
  html_url: string;
  body: string | null;
  draft: boolean;
  assets: { name: string; size: number; browser_download_url: string }[];
};

/** Newest app release with an .apk (for a computer, the .exe or .dmg), if newer than the installed one. */
async function fetchNewerApk(): Promise<ApkRelease | null> {
  const res = await fetch(RELEASES_URL, { headers: { Accept: 'application/vnd.github+json' } });
  if (!res.ok) throw new Error(`GitHub releases: HTTP ${res.status}`);
  const wanted = isMac() ? '.dmg' : desktopBridge() ? '.exe' : '.apk';
  const releases = (await res.json()) as GitHubRelease[];
  let best: ApkRelease | null = null;
  for (const r of releases) {
    if (r.draft || !parseVersion(r.tag_name)) continue;
    const asset = r.assets.find((a) => a.name.toLowerCase().endsWith(wanted));
    if (!asset) continue;
    const version = r.tag_name.replace(/^v/, '');
    if (best && !isNewerVersion(version, best.version)) continue;
    best = { version, notes: releaseNotes(r.body), url: asset.browser_download_url, size: asset.size, page: r.html_url };
  }
  return best && isNewerVersion(best.version, installedVersion()) ? best : null;
}

/** "0.2.15" from versionCode 215 (major*10000 + minor*100 + patch). */
export function versionFromCode(code: number): string {
  return `${Math.floor(code / 10000)}.${Math.floor(code / 100) % 100}.${code % 100}`;
}

function playPercent(e: { downloaded: number; total: number }): number {
  return e.total > 0 ? Math.floor((e.downloaded / e.total) * 100) : 0;
}

let immediateShown = false;

/**
 * Answers of Google Play meaning that in-app updates cannot work on this
 * phone, not that something is broken: the Play Store cannot be reached or is
 * missing ("Failed to bind to the service", -9), the API or the install is
 * not available (-3, -5, -6), or Play does not count the app as bought by the
 * account on the phone (-10, e.g. installed for another account). The Play
 * Store still updates the app by itself.
 */
const PLAY_UNAVAILABLE = /Failed to bind to the service|Install Error\((-3|-5|-6|-9|-10)\)/;

export function isPlayUnavailable(e: unknown): boolean {
  const message = e instanceof Error ? e.message : String(e ?? '');
  return PLAY_UNAVAILABLE.test(message);
}

/** Play build that Play offers no update for: is there a newer version on GitHub? (announced only, never downloaded) */
async function checkElsewhere(force: boolean): Promise<boolean> {
  if (Platform.OS !== 'android') return false;
  const saved = await AsyncStorage.getItem(ELSEWHERE_CHECK_KEY);
  let found: ApkRelease | null;
  const cached = saved && !force ? (JSON.parse(saved) as { at: number; apk: ApkRelease | null }) : null;
  if (cached && Date.now() - cached.at < APK_CHECK_EVERY) {
    found = cached.apk && isNewerVersion(cached.apk.version, installedVersion()) ? cached.apk : null;
  } else {
    found = await fetchNewerApk();
    await AsyncStorage.setItem(ELSEWHERE_CHECK_KEY, JSON.stringify({ at: Date.now(), apk: found }));
  }
  setState({ elsewhere: found });
  return found !== null;
}

/** Play build: asks Google Play about a newer version. */
async function checkPlay(force: boolean): Promise<boolean> {
  if (!canUsePlayUpdates()) return false;
  let info: Awaited<ReturnType<typeof playUpdateCheck>>;
  try {
    info = await playUpdateCheck();
  } catch (e) {
    if (!isPlayUnavailable(e)) throw e;
    setState({ play: null });
    return checkElsewhere(force);
  }
  if (!info) {
    setState({ play: null });
    return checkElsewhere(force);
  }
  if (info.status === 'downloaded') {
    setState({
      play: state.play ?? { version: versionFromCode(info.versionCode), versionCode: info.versionCode, immediate: false },
      playDownload: { phase: 'downloaded' },
    });
    return true;
  }
  // Google's full-screen update was left half way: Google asks to resume it.
  if (info.availability === 'inProgress') {
    if (info.immediateAllowed) await startPlayUpdate(true).catch((e) => reportError('updates.play', e));
    return true;
  }
  if (info.availability !== 'available' || (!info.flexibleAllowed && !info.immediateAllowed)) {
    setState({ play: null, playDownload: { phase: 'idle' } });
    // Play offers nothing: a version still under review or rolling out, or
    // an install that Play does not manage. Never say "up to date" while a
    // newer Retrodex is out; the notice only tells where to get it.
    return checkElsewhere(force);
  }
  const immediate =
    info.immediateAllowed && (!info.flexibleAllowed || (info.stalenessDays ?? 0) >= IMMEDIATE_AFTER_DAYS);
  const play = { version: versionFromCode(info.versionCode), versionCode: info.versionCode, immediate };
  const downloading = info.status === 'downloading' || info.status === 'pending';
  setState({
    play,
    playDownload: downloading ? { phase: 'downloading', percent: playPercent(info) } : state.playDownload,
  });
  if (immediate && !immediateShown) {
    immediateShown = true;
    void installPlayUpdate();
  }
  return true;
}

/** "Update" on a Play update: Google's dialog, then Play downloads it (or installs a downloaded one). */
export async function installPlayUpdate(): Promise<void> {
  const play = state.play;
  if (!play) return;
  if (state.playDownload.phase === 'downloaded') {
    completePlayUpdate();
    return;
  }
  if (state.playDownload.phase === 'downloading') return;
  try {
    // Google needs fresh update info for every update screen.
    await playUpdateCheck();
    const accepted = await startPlayUpdate(play.immediate, onPlayState);
    if (accepted && !play.immediate && state.playDownload.phase === 'idle') {
      setState({ playDownload: { phase: 'downloading', percent: 0 } });
    }
  } catch (e) {
    reportError('updates.play', e, { version: play.version });
    setState({ playDownload: { phase: 'error' } });
  }
}

function onPlayState(e: PlayUpdateState) {
  switch (e.status) {
    case 'pending':
    case 'downloading':
      setState({ playDownload: { phase: 'downloading', percent: playPercent(e) } });
      break;
    case 'downloaded':
      setState({ playDownload: { phase: 'downloaded' } });
      break;
    case 'failed':
      reportError('updates.play', new Error(`Play update failed: ${e.error}`));
      setState({ playDownload: { phase: 'error' } });
      break;
    case 'canceled':
      setState({ playDownload: { phase: 'idle' } });
      break;
  }
}

/** Looks for a new version of the app itself: on GitHub, or on Play for the Play build. */
async function checkNative(force: boolean): Promise<boolean> {
  if (!apkUpdatesAllowed()) {
    setState({ apk: null });
    return checkPlay(force);
  }
  return (await checkApk(force)) !== null;
}

/** Looks for a new APK, using the saved result when it is recent. */
async function checkApk(force: boolean): Promise<ApkRelease | null> {
  // APKs are Android only: on iPhone a new app version comes from the App
  // Store or TestFlight, which tell the user themselves.
  if (Platform.OS !== 'android' && !desktopBridge()) {
    setState({ apk: null });
    return null;
  }
  const saved = await AsyncStorage.getItem(APK_CHECK_KEY);
  if (saved && !force) {
    const { at, apk } = JSON.parse(saved) as { at: number; apk: ApkRelease | null };
    if (Date.now() - at < APK_CHECK_EVERY) {
      const still = apk && isNewerVersion(apk.version, installedVersion()) ? apk : null;
      setState({ apk: still });
      return still;
    }
  }
  const apk = await fetchNewerApk();
  await AsyncStorage.setItem(APK_CHECK_KEY, JSON.stringify({ at: Date.now(), apk }));
  setState({ apk });
  return apk;
}

let lastOtaCheck = 0;

/** Checks EAS Update and downloads a new update; Updates.useUpdates() then says it is pending. */
async function checkOta(): Promise<boolean> {
  const desktop = desktopBridge();
  if (desktop) return (await desktop.checkPage?.()) ?? false;
  if (__DEV__ || !Updates.isEnabled) return false;
  lastOtaCheck = Date.now();
  const result = await Updates.checkForUpdateAsync();
  if (!result.isAvailable) return false;
  const fetched = await Updates.fetchUpdateAsync();
  return fetched.isNew;
}

/** "Check for updates" in Settings. */
export async function checkNow(): Promise<void> {
  if (state.checking) return;
  setState({ checking: true, checkResult: null });
  let found = false;
  let failed = false;
  try {
    found = await checkNative(true);
  } catch (e) {
    failed = true;
    reportError('updates.apk', e);
  }
  if (!found) {
    try {
      found = await checkOta();
    } catch (e) {
      failed = true;
      reportError('updates.ota', e);
    }
  }
  setState({ checking: false, checkResult: found ? 'none' : failed ? 'error' : 'upToDate' });
}

/** The player tapped "a new version is out": its popup, also after a "Later". */
export async function showNewVersion(): Promise<void> {
  setState({ dismissed: {} });
  await checkNative(true).catch(() => {});
}

/** Reloads the app on the downloaded EAS Update. */
export function restartOnUpdate(): void {
  const desktop = desktopBridge();
  (desktop?.restartPage ? desktop.restartPage() : Updates.reloadAsync()).catch((e) => {
    if (!closeTheGameFirst(e)) reportError('updates.reload', e);
  });
}

/** On a computer the game has its own window: a restart now would lose what it has not saved, so the player is told. */
function closeTheGameFirst(e: unknown): boolean {
  if (!desktopBridge() || !(e instanceof Error) || !e.message.includes('A game is open')) return false;
  Alert.alert(i18n.t('updates.gameOpenTitle'), i18n.t('updates.gameOpenBody'), [{ text: i18n.t('cloud.ok') }]);
  return true;
}

/** On a computer: downloads the new version while the player goes on, then installs it with a restart. */
async function installDesktopUpdate(apk: ApkRelease): Promise<void> {
  const { phase } = state.apkDownload;
  if (phase === 'downloading') return;
  try {
    if (phase === 'downloaded') {
      await desktopBridge()?.installApp?.();
      return;
    }
    setState({ apkDownload: { phase: 'downloading', percent: 0 } });
    await downloadDesktopApp(apk.version, (percent) => setState({ apkDownload: { phase: 'downloading', percent } }));
    setState({ apkDownload: { phase: 'downloaded' } });
  } catch (e) {
    // Still downloaded: the same button works once the game is closed.
    if (closeTheGameFirst(e)) return;
    reportError('updates.desktop', e, { version: apk.version });
    setState({ apkDownload: { phase: 'error' } });
  }
}

/** Downloads the new APK and opens Android's installer (the user confirms there). */
export async function installApkUpdate(apk: ApkRelease): Promise<void> {
  const desktop = !!desktopBridge();
  // On a computer that could not do it alone, the browser: nobody stays behind.
  if (desktop && canInstallApkUpdates() && state.apkDownload.phase !== 'error') return installDesktopUpdate(apk);
  if (desktop || !canInstallApkUpdates()) {
    // Older APK: let the browser download it; the user opens it from the notification.
    await Linking.openURL(apk.url);
    return;
  }
  const current = state.apkDownload;
  let path: string;
  if (current.phase === 'permission' || current.phase === 'installing') {
    path = current.path;
  } else if (current.phase === 'downloading') {
    return;
  } else {
    setState({ apkDownload: { phase: 'downloading', percent: 0 } });
    try {
      path = await downloadApk(apk.url, apk.size, (done, total) => {
        const percent = total > 0 ? Math.floor((done / total) * 100) : 0;
        setState({ apkDownload: { phase: 'downloading', percent } });
      });
    } catch (e) {
      reportError('updates.download', e, { version: apk.version });
      setState({ apkDownload: { phase: 'error' } });
      return;
    }
  }
  if (!canInstallApks()) {
    setState({ apkDownload: { phase: 'permission', path } });
    return;
  }
  try {
    installApk(path);
    setState({ apkDownload: { phase: 'installing', path } });
  } catch (e) {
    reportError('updates.install', e, { version: apk.version });
    setState({ apkDownload: { phase: 'error' } });
  }
}

/** Opens the Android page to allow installs; the install resumes on return. */
export function allowInstalls(): void {
  openInstallPermission();
}

/** Key of an update for "Later". */
export function updateKey(kind: 'apk' | 'play' | 'ota' | 'elsewhere', id: string): string {
  return `${kind}:${id}`;
}

/**
 * `dismissed` comes from useAppUpdates(): a component that did not name it
 * would not be drawn again after "Later" (React Compiler), and the popup would stay.
 */
export function isDismissed(dismissed: UpdatesState['dismissed'], key: string): boolean {
  const at = dismissed[key];
  return !!at && Date.now() - at < DISMISS_FOR;
}

export function dismiss(key: string): void {
  const dismissed = { ...state.dismissed, [key]: Date.now() };
  setState({ dismissed });
  void AsyncStorage.setItem(DISMISSED_KEY, JSON.stringify(dismissed));
}

/**
 * Starts the checks: new APK at start, both again when the app comes back to
 * the foreground (EAS Update itself is checked by expo-updates at start).
 */
export function startUpdateChecks(): () => void {
  if (__DEV__) return () => {};
  AsyncStorage.getItem(DISMISSED_KEY)
    .then((saved) => setState({ dismissed: saved ? JSON.parse(saved) : {}, loaded: true }))
    .catch(() => setState({ loaded: true }));
  lastOtaCheck = Date.now();
  checkNative(false).catch(() => {});
  // The program looks for newer pages by itself, also while this window stays open for days.
  const pages = addPageUpdateListener((pack) => setState({ pages: pack }));
  if (pages) {
    desktopBridge()?.pageWaiting?.().then((pack) => pack && setState({ pages: pack })).catch(() => {});
  }
  const often = desktopBridge() ? setInterval(() => checkNative(false).catch(() => {}), OTA_CHECK_EVERY) : undefined;

  const sub = AppState.addEventListener('change', (s) => {
    if (s !== 'active') return;
    // Back from Android's "install unknown apps" page: go on with the install.
    const d = state.apkDownload;
    if (d.phase === 'permission' && canInstallApks() && state.apk) void installApkUpdate(state.apk);
    checkNative(false).catch(() => {});
    if (!desktopBridge() && Date.now() - lastOtaCheck > OTA_CHECK_EVERY) checkOta().catch(() => {});
  });
  return () => {
    sub.remove();
    pages?.remove();
    clearInterval(often);
  };
}

/** The first screen is on: the program keeps these pages (see PageUpdates.works). */
export function pagesWork(): void {
  void desktopBridge()?.pageWorks?.().catch(() => {});
}
