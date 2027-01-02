import { Platform } from 'react-native';
import { requireOptionalNativeModule, type EventSubscription } from 'expo-modules-core';
import { PRELOAD_SOURCE } from './preload.generated';
import { romName, rpgName } from './titles';
import { gameVersions, VERSION_RULES, type GameVersions, type VersionFacts } from './versions';

export { hackOfCode } from './titles';

/** Which engine runs a game: RPG Maker (mkxp-z) or a handheld emulator. */
export type GameSystem = 'rgss' | 'gba' | 'gb' | 'gbc' | 'nds';

export type InstalledGame = {
  /** Folder name inside the games directory. */
  folder: string;
  /** Missing in builds without the GBA/DS emulators (always RPG Maker there). */
  system?: GameSystem;
  /** Absolute path of the game folder (contains Game.ini). */
  path: string;
  /** Title read from Game.ini, or the folder name. */
  title: string;
  /** Title-screen image (absolute path), when the game has one. Missing in builds before 0.2. */
  cover?: string;
  /** Language of the translation patch (e.g. "ITA"), when it was imported separately. */
  patchLanguage?: string;
  /** Who made the translation patch, when known. */
  patchAuthor?: string;
  /** Cover picked by the user from the phone (absolute path). */
  customArt?: string;
  /** Wide cover for the featured game, downloaded (e.g. from SteamGridDB). */
  heroArt?: string;
  /** Cover for the cartridges, downloaded (e.g. from SteamGridDB). */
  gridArt?: string;
  /** Who made the downloaded covers. */
  heroCredit?: string;
  gridCredit?: string;
  /** GBA/GB/DS games, 0.2.18 and later: what they are, for their name (titles.ts). */
  romCrc?: string;
  romTitle?: string;
  headerCode?: string;
  source?: string;
  patchName?: string;
  patchSource?: string;
  /** "1" when the player chose the name. */
  renamed?: string;
  /** "1" when its name and language were already looked for. */
  described?: string;
  /** How many of the player's cheats are on, when there are: 0.2.25 and later. */
  cheatsOn?: string;
  /** Changes with the game and its patch, and what was found for it (versions.ts): 0.2.28 and later. */
  versionKey?: string;
  versions?: string;
  /** "4.1.1", "BETA 3.5": when the files or their names say it. */
  gameVersion?: string;
  patchVersion?: string;
};

export type GameArchive = {
  /** File name, e.g. "ReUnion.zip". */
  name: string;
  /** Absolute path of the archive. */
  path: string;
  /** Size in bytes. */
  size: number;
};

export type ExtractProgress = {
  path: string;
  done: number;
  total: number;
  /** While a picked zip is made ready: "download" (copy from a cloud) or "unpack" (zip inside the zip). */
  phase?: 'download' | 'unpack';
};

/** What prepareZip did to a picked zip. */
export type PreparedZip = {
  /** Name of the zip found inside the picked one (null if none). */
  inner: string | null;
  /** Size in bytes of the zip that will be read. */
  size: number;
  /** True when the file was copied to the phone from a cloud (Drive, OneDrive…). */
  copied: boolean;
};

/** Install state of a Google Play update. */
export type PlayInstallStatus =
  | 'idle'
  | 'pending'
  | 'downloading'
  | 'downloaded'
  | 'installing'
  | 'installed'
  | 'failed'
  | 'canceled';

/** What Google Play says about a newer Retrodex (Play build only). */
export type PlayUpdateInfo = {
  availability: 'available' | 'inProgress' | 'none';
  versionCode: number;
  /** Days since Play first saw the update on this phone; null when unknown. */
  stalenessDays: number | null;
  flexibleAllowed: boolean;
  immediateAllowed: boolean;
  status: PlayInstallStatus;
  downloaded: number;
  total: number;
};

export type PlayUpdateState = {
  status: PlayInstallStatus;
  downloaded: number;
  total: number;
  error: number;
};

export type PickedZip = { uri: string; name: string; size: number };

/** What a picked archive contains, read from its index (nothing is extracted). */
export type ZipInfo = {
  /** "game": a complete RPG Maker XP/VX/VX Ace game; "mvmz": RPG Maker MV/MZ (not supported); "installer": a Windows installer (.bat/.ps1/.exe) instead of files; "rom": a GBA/GB/DS ROM (raw or zipped); "rompatch": a ROM hack patch (.ips/.ups/.bps/.xdelta); "files": anything else (e.g. a patch). */
  kind: 'game' | 'mvmz' | 'installer' | 'rom' | 'rompatch' | 'files';
  /** For a ROM: its console. */
  system?: GameSystem;
  /** For a ROM or ROM patch: a readable name taken from the file name. */
  title?: string;
  files: number;
  /** Uncompressed size in bytes. */
  bytes: number;
  /** Translation language guessed from the file names (e.g. "ITA"). */
  language?: string | null;
  /** Patch author guessed from the archive name ("… by Name"). */
  author?: string | null;
  /** Name of the zip found inside the picked one, when the picked zip only wrapped it. */
  inner?: string | null;
};

/** One of the player's saves (cloud saves). */
export type SaveItem = { name: string; size: number; mtime: number; sha: string };

/** Which game and version is installed (cloud saves). */
export type InstalledGameInfo = {
  fp: string;
  system: string;
  iniTitle?: string | null;
  source?: string | null;
  patchName?: string | null;
  patchLanguage?: string | null;
  romCode?: string | null;
  romTitle?: string | null;
};

/** Newer pages of the computer app, downloaded without a new installer (desktop/src/page-updates.ts). */
export type PagePack = { build: number; commit: string; created: string };

/** What the Windows app adds to the phone's functions. */
export type DesktopBridge = {
  os: 'windows' | 'mac';
  /** Opens the login in the computer's browser; the address it comes back to, or null when cancelled. */
  login(url: string): Promise<string | null>;
  cancelLogin(): void;
  /** Values kept encrypted by the system for this user. */
  getSecret(key: string): Promise<string | null>;
  setSecret(key: string, value: string | null): Promise<void>;
  /**
   * The last save of this game made with another program (Game.exe, an
   * emulator). Unless 'asked', only for a game without saves and once.
   */
  outsideSaves(gamePath: string, when: 'play' | 'added' | 'asked'): Promise<{ savedAt: number; place: string } | null>;
  takeOutsideSaves(gamePath: string): Promise<void>;
  ignoreOutsideSaves(gamePath: string): Promise<void>;
  /** The spare sound bank for MIDI music (src/lib/spare-sound). */
  hasSpareSound?(): Promise<boolean>;
  needsSpareSound?(gamePath: string): Promise<boolean>;
  getSpareSound?(): Promise<void>;
  /** The languages of the subtitles (src/lib/subtitle-models). */
  hasSubtitleModel?(pair: string): boolean;
  getSubtitleModel?(pair: string): Promise<void>;
  /** Italian subtitles over the games: a game's switch, and how they look in all. */
  getSubtitles?(path: string): string;
  setSubtitles?(path: string, value: string): void;
  subtitlesLook?(): { place: number; size: number; ground: number };
  setSubtitlesLook?(look: { place: number; size: number; ground: number }): void;
  /** The pages in use, when they are newer than the installer's. */
  pageRunning?(): PagePack | null;
  /** Downloaded, waiting for a restart. */
  pageWaiting?(): Promise<PagePack | null>;
  /** The app has opened: these pages are good. */
  pageWorks?(): Promise<void>;
  /** Looks for newer pages now and downloads them; true when some wait for a restart. */
  checkPage?(): Promise<boolean>;
  restartPage?(): Promise<void>;
  /** Downloads a new version of the program; the percent comes with 'onAppUpdate'. */
  downloadApp?(version: string): Promise<void>;
  /** Closes the app, installs the downloaded version and opens it. */
  installApp?(): Promise<void>;
  /** Closes the open game, also one that no longer answers (since 0.2.28). */
  closeGame?(): Promise<void>;
  /** Reads the files of a game, for its language (since 0.2.29): src/lib/game-language/files.web.ts. */
  gameFiles?(what: 'list' | 'size' | 'read', gamePath: string, name: string, at?: number, length?: number): Promise<string[] | number | Uint8Array>;
  /** Files dragged over the window, then dropped (at most two). */
  onFiles?(listener: (over: boolean, files?: PickedZip[]) => void): () => void;
};

export type NativeEngine = {
  canSyncSaves?(): boolean;
  gameInfo?(gamePath: string): Promise<InstalledGameInfo>;
  listSaves?(gamePath: string): Promise<SaveItem[]>;
  /** Where the engine keeps the saves and settings of a game (since 0.2.22). */
  saveFolder?(gamePath: string): string;
  readSave?(gamePath: string, name: string): Promise<string>;
  replaceSaves?(gamePath: string, files: { name: string; sha: string; data: string }[]): Promise<void>;
  listSaveCopies?(gamePath: string): Promise<SaveCopy[]>;
  restoreSaveCopy?(gamePath: string, id: string): Promise<void>;
  watchSaves?(gamePath: string): void;
  takeLoginReturn?(): string | null;
  /** Only in the computer app (desktop/). */
  desktop?: DesktopBridge;
  getGamesDirectory(): string;
  isEngineInstalled(): boolean;
  listGames(): InstalledGame[];
  listArchives?(): GameArchive[];
  extractArchive?(path: string): Promise<string>;
  launchGame(path: string): void;
  /** iPhone, after build 225.39 of 0.2.25: launchGame goes to the main thread by itself. */
  startsOnMainThread?(): boolean;
  setPreload?(source: string): void;
  /** Phones and tablets from 0.2.22: RPG and GBA games with the device upright. */
  setUpright?(on: boolean): void;
  /** Android: false on a TV or a Chromebook, whose screen cannot stand. */
  canPlayUpright?(): boolean;
  /** Phones and tablets from 0.2.23: "Button and screen layout" without a game, from the Settings. */
  openPadSetup?(kind: PadSetupKind, upright: boolean, language: string): void;
  /** From 0.2.25: the picture filters of GBA and DS games there are on this device, and the player's. */
  listFilters?(): string[];
  getFilter?(): string;
  setFilter?(name: string): void;
  setOnlineSession?(json: string): void;
  engineTag?(): string;
  listErrorReports?(): { id: string; json: string }[];
  deleteErrorReport?(id: string): void;
  saveErrorReport?(json: string): void;
  deleteGame?(path: string): Promise<void>;
  renameGame?(path: string, title: string): Promise<void>;
  readCheats?(path: string): Promise<string>;
  writeCheats?(path: string, text: string, copyFirst: boolean): Promise<void>;
  describeRom?(path: string, crc: string, title: string): Promise<void>;
  versionFacts?(path: string): Promise<VersionFacts>;
  keepVersions?(path: string, key: string, versions: string): Promise<void>;
  patchTexts?(uri: string): Promise<string[]>;
  keepPatchTexts?(path: string, lines: string[]): Promise<void>;
  emulatorsInstalled?(): boolean;
  /** Builds that open the installers (.exe) of some games like an archive. */
  readsInstallers?(): boolean;
  pickZip?(): Promise<PickedZip | null>;
  subtitlesMenu?(from: string, to: string, on: boolean, lookOnly: boolean): Promise<boolean>;
  importZip?(uri: string, name: string, size: number): Promise<string>;
  inspectZip?(uri: string, name: string): Promise<ZipInfo>;
  prepareZip?(uri: string, size: number, want: 'game' | 'patch'): Promise<PreparedZip>;
  releaseZip?(uri: string): void;
  applyPatch?(uri: string, name: string, size: number, gamePath: string): Promise<number>;
  openArchive?(gamePath: string): Promise<boolean>;
  canManageSaves?(): boolean;
  exportSaves?(gamePath: string): Promise<SavesExport | null>;
  importSaves?(gamePath: string): Promise<SavesImport | null>;
  setPatchInfo?(gamePath: string, patchName: string, language: string | null, author: string | null): Promise<void>;
  canManageArt?(): boolean;
  downloadArt?(gamePath: string, kind: 'hero' | 'grid', url: string, credit: string | null): Promise<string | null>;
  pickCover?(gamePath: string): Promise<string | null>;
  clearArt?(gamePath: string, kind: 'custom' | 'hero' | 'grid' | 'all'): Promise<void>;
  apkUpdatesAllowed?(): boolean;
  canInstallApks?(): boolean;
  openInstallPermission?(): void;
  downloadApk?(url: string, size: number): Promise<string>;
  installApk?(path: string): void;
  playUpdateCheck?(): Promise<PlayUpdateInfo | null>;
  startPlayUpdate?(immediate: boolean): Promise<boolean>;
  completePlayUpdate?(): void;
  notificationsAvailable?(): boolean;
  takeOpenedNotification?(): string | null;
  addListener(event: 'onExtractProgress', listener: (e: ExtractProgress) => void): EventSubscription;
  addListener(event: 'onPlayUpdate', listener: (e: PlayUpdateState) => void): EventSubscription;
  addListener(event: 'onSavesChanged', listener: (e: { path: string }) => void): EventSubscription;
  addListener(event: 'onLoginReturn', listener: () => void): EventSubscription;
  addListener(event: 'onNotification', listener: (e: { what: string }) => void): EventSubscription;
  addListener(event: 'onGameEnded', listener: (e: { path: string; reason?: string }) => void): EventSubscription;
  addListener(event: 'onGameOpened', listener: (e: { path: string }) => void): EventSubscription;
  addListener(event: 'onPageUpdate', listener: (e: PagePack | null) => void): EventSubscription;
  addListener(event: 'onAppUpdate', listener: (e: { percent: number }) => void): EventSubscription;
};

// Optional: the module is missing on web and in builds made before phase 2.
// On web, a design preview page may provide a fake engine with sample games.
const native =
  Platform.OS === 'android' || Platform.OS === 'ios'
    ? requireOptionalNativeModule<NativeEngine>('RetrodexEngine')
    : ((globalThis as { __RETRODEX_WEB_PREVIEW__?: NativeEngine }).__RETRODEX_WEB_PREVIEW__ ?? null);

/** True when this build contains the mkxp-z engine. */
export function isEngineAvailable(): boolean {
  try {
    return !!native && native.isEngineInstalled();
  } catch {
    return false;
  }
}

/** Absolute path of the folder where games are copied (one subfolder per game). */
export function getGamesDirectory(): string | null {
  return native ? native.getGamesDirectory() : null;
}

/** Names on their way to the games, or that could not be written: once is enough. */
const describing = new Set<string>();

/** Games whose version was looked for since the app opened: one that cannot be read is not tried again. */
const looked = new Set<string>();
let looking: Promise<void> = Promise.resolve();
const versionListeners = new Set<() => void>();

/** Calls [listener] when the version of a game in the list was found. */
export function addVersionsListener(listener: () => void): { remove(): void } {
  versionListeners.add(listener);
  return { remove: () => void versionListeners.delete(listener) };
}

/** The versions found before; otherwise they are looked for, one game at a time, also in games added long ago. */
function knownVersions(game: InstalledGame): Pick<InstalledGame, 'gameVersion' | 'patchVersion'> {
  if (!native?.versionFacts || !native.keepVersions || !game.versionKey) return {};
  const key = `${VERSION_RULES}|${game.versionKey}`;
  try {
    const known = JSON.parse(game.versions || '{}') as GameVersions & { key?: string };
    if (known.key === key) return { gameVersion: known.game, patchVersion: known.patch };
  } catch {
    // Looked for again.
  }
  const task = `${game.path}\n${key}`;
  if (!looked.has(task)) {
    looked.add(task);
    looking = looking.then(async () => {
      try {
        const found = gameVersions(await native.versionFacts!(game.path));
        await native.keepVersions!(game.path, game.versionKey!, JSON.stringify({ key, ...found }));
        if (found.game || found.patch) versionListeners.forEach((listener) => listener());
      } catch (e) {
        console.warn('[Retrodex] version', e);
      }
    });
  }
  return {};
}

/** What the papers of a picked patch say of its version. Never a reason to refuse the patch. */
export async function patchTexts(zip: PickedZip): Promise<string[] | null> {
  try {
    return (await native?.patchTexts?.(zip.uri)) ?? null;
  } catch (e) {
    console.warn('[Retrodex] patch version', e);
    return null;
  }
}

async function keepPatchTexts(gamePath: string, texts: string[] | null): Promise<void> {
  if (texts) await native?.keepPatchTexts?.(gamePath, texts).catch((e) => console.warn('[Retrodex] patch version', e));
}

/** Games found in the games folder (subfolders that contain Game.ini). */
export function listGames(): InstalledGame[] {
  if (!native) return [];
  const games = native.listGames().map((game) => ({
    ...game,
    ...((game.system ?? 'rgss') === 'rgss' && { title: rpgName(game.title, game.folder) }),
    ...knownVersions(game),
  }));
  if (!native.describeRom) return games;
  return games.map((game) => {
    if (!game.romCrc) return game;
    const title = game.renamed ? game.title : romName(game);
    const task = `${game.path}\n${game.romCrc}\n${title}`;
    if ((title !== game.title || !game.described) && !describing.has(task)) {
      // Kept in the game too, for the menu inside it and the exported saves.
      describing.add(task);
      native.describeRom!(game.path, game.romCrc, title).catch((e) => console.warn('[Retrodex] name', e));
    }
    return { ...game, title };
  });
}

/** .zip files waiting in the games folder. */
export function listArchives(): GameArchive[] {
  return native?.listArchives ? native.listArchives() : [];
}

/**
 * Extracts games/<name>.zip into games/<name>/ (deleting the zip when done).
 * Resolves with the game folder path.
 */
export async function extractArchive(
  path: string,
  onProgress?: (done: number, total: number) => void
): Promise<string> {
  if (!native?.extractArchive) throw new Error('Engine not available in this build');
  const sub = onProgress
    ? native.addListener('onExtractProgress', (e) => {
        if (e.path === path) onProgress(e.done, e.total);
      })
    : null;
  try {
    return await native.extractArchive(path);
  } finally {
    sub?.remove();
  }
}

let pickerAskedAt = 0;

/**
 * The button tapped twice before the phone's file picker shows: the second
 * tap was told "a file picker is already open" and the player saw an error.
 * It counts as nothing chosen; the first one goes on.
 */
async function onePicker<T>(open: () => Promise<T | null>): Promise<T | null> {
  const before = pickerAskedAt;
  pickerAskedAt = Date.now();
  try {
    return await open();
  } catch (e) {
    if ((e as { code?: string }).code === 'ERR_PICK_PENDING' && Date.now() - before < 3000) return null;
    throw e;
  }
}

/** Opens the system file picker for a .zip. Resolves with null if cancelled. */
/** The page of the subtitles, over the Library; answers whether they are on when it closes. */
export async function subtitlesMenuPage(from: string, to: string, on: boolean, lookOnly = false): Promise<boolean> {
  return (await native?.subtitlesMenu?.(from, to, on, lookOnly)) ?? on;
}

export const canLookSubtitles = () => !!native?.subtitlesMenu;

export async function pickZip(): Promise<PickedZip | null> {
  if (!native?.pickZip) throw new Error('Engine not available in this build');
  return onePicker(() => native!.pickZip!());
}

/**
 * Extracts a zip chosen with pickZip() into the app's games folder.
 * Progress is reported in bytes read. Resolves with the game folder path.
 */
export async function importZip(
  zip: PickedZip,
  onProgress?: (done: number, total: number) => void
): Promise<string> {
  if (!native?.importZip) throw new Error('Engine not available in this build');
  const sub = onProgress
    ? native.addListener('onExtractProgress', (e) => {
        if (e.path === zip.uri) onProgress(e.done, e.total);
      })
    : null;
  try {
    return await native.importZip(zip.uri, zip.name, zip.size);
  } finally {
    sub?.remove();
  }
}

/** True when a game's installer (.exe) can be picked like an archive. */
export function canReadInstallers(): boolean {
  return !!native?.readsInstallers?.();
}

/** True when this build can import a translation patch separately. */
export function canApplyPatches(): boolean {
  return !!native?.applyPatch && !!native?.inspectZip;
}

/**
 * Reads what a picked zip contains (game, MV/MZ game, or other files such as
 * a patch). Builds that can do it first make the zip ready: a file in a cloud
 * (Drive, OneDrive…) is copied to the phone once, and a zip that only wraps
 * other zips is opened to the one with the game (want "game") or the patch.
 * Resolves with the info and the size of the zip that will really be read.
 */
export async function inspectZip(
  zip: PickedZip,
  want: 'game' | 'patch' = 'game',
  onProgress?: (phase: 'download' | 'unpack', done: number, total: number) => void
): Promise<ZipInfo & { size: number }> {
  if (!native?.inspectZip) throw new Error('Engine not available in this build');
  let size = zip.size;
  if (native.prepareZip) {
    const sub = onProgress
      ? native.addListener('onExtractProgress', (e) => {
          if (e.path === zip.uri && e.phase) onProgress(e.phase, e.done, e.total);
        })
      : null;
    try {
      size = (await native.prepareZip(zip.uri, zip.size, want)).size;
    } finally {
      sub?.remove();
    }
  }
  const info = await native.inspectZip(zip.uri, zip.name);
  return { ...info, size };
}

/** Deletes the copies made on the phone for a picked zip (safe to call any time). */
export function releaseZip(zip: PickedZip | null | undefined): void {
  if (!zip) return;
  try {
    native?.releaseZip?.(zip.uri);
  } catch {
    // Only a cache.
  }
}

/** Where a picked zip comes from, e.g. "com.google.android.apps.docs.storage" (for error reports). */
export function zipSource(zip: PickedZip | null | undefined): string | undefined {
  const m = zip?.uri.match(/^([a-z]+):\/\/([^/]*)/i);
  return m ? (m[1] === 'content' ? m[2] : m[1]) : undefined;
}

/**
 * Extracts a translation patch over an installed game, replacing files with
 * the same path (whatever their letter case). Resolves with the files written.
 */
export async function applyPatch(
  zip: PickedZip,
  gamePath: string,
  onProgress?: (done: number, total: number) => void
): Promise<number> {
  if (!native?.applyPatch) throw new Error('Engine not available in this build');
  const sub = onProgress
    ? native.addListener('onExtractProgress', (e) => {
        if (e.path === zip.uri) onProgress(e.done, e.total);
      })
    : null;
  try {
    const texts = await patchTexts(zip);
    const files = await native.applyPatch(zip.uri, zip.name, zip.size, gamePath);
    await keepPatchTexts(gamePath, texts);
    return files;
  } finally {
    sub?.remove();
  }
}

/**
 * Takes the files of an installed game out of an archive that only the game's
 * own program reads (Pokémon Void). False when it has none, or in builds
 * before 0.2.22. Fails with ERR_ARCHIVE_KEY, ERR_ARCHIVE_DAMAGED or
 * ERR_NO_SPACE, and then the archive stays as it is.
 */
export async function openArchive(gamePath: string, onProgress?: (done: number, total: number) => void): Promise<boolean> {
  if (!native?.openArchive) return false;
  const sub = onProgress
    ? native.addListener('onExtractProgress', (e) => {
        if (e.path === gamePath) onProgress(e.done, e.total);
      })
    : null;
  try {
    const opened = await native.openArchive(gamePath);
    // Its scripts can be read only now: the version is looked for again.
    const game = opened && native.listGames().find((g) => g.path === gamePath);
    if (game && game.versionKey) {
      looked.delete(`${gamePath}\n${VERSION_RULES}|${game.versionKey}`);
      await native.keepVersions?.(gamePath, game.versionKey, '').catch(() => {});
    }
    return opened;
  } finally {
    sub?.remove();
  }
}

/** True when this build can export and import save files from the Library. */
export function canManageSaves(): boolean {
  try {
    return !!native?.canManageSaves && native.canManageSaves();
  } catch {
    return false;
  }
}

/** Save files written by exportSaves. */
export type SavesExport = { exported: string[] };

/** Save files copied by importSaves, and the ones left out (not save files). */
export type SavesImport = { imported: string[]; skipped: string[] };

/**
 * Lets the user pick a folder and copies the player's saves there (not the
 * save files that ship inside the game). Null if cancelled.
 */
export async function exportSaves(gamePath: string): Promise<SavesExport | null> {
  if (!native?.exportSaves) throw new Error('Engine not available in this build');
  return onePicker(() => native!.exportSaves!(gamePath));
}

/** Lets the user pick save files (e.g. from a PC) and copies them into the game. Null if cancelled. */
export async function importSaves(gamePath: string): Promise<SavesImport | null> {
  if (!native?.importSaves) throw new Error('Engine not available in this build');
  return onePicker(() => native!.importSaves!(gamePath));
}

/** Functions of the native module used by the cloud saves (src/cloud), or null in builds before 0.2.17. */
export function cloudNative(): Required<
  Pick<NativeEngine, 'gameInfo' | 'listSaves' | 'readSave' | 'replaceSaves' | 'watchSaves'>
> &
  Pick<NativeEngine, 'takeLoginReturn' | 'addListener'> | null {
  try {
    if (!native?.canSyncSaves?.()) return null;
    return native as ReturnType<typeof cloudNative>;
  } catch {
    return null;
  }
}

/** Where the engine keeps the saves and settings of a game; null in builds that name it like the game's own folder. */
export function saveFolder(gamePath: string): string | null {
  return native?.saveFolder?.(gamePath) ?? null;
}

/** A safety copy of a game's saves, made by itself before each session and before every replacement. */
export type SaveCopy = { id: string; savedAt: number; names: string[] };

/** The safety copies on this device, newest first; none in builds that do not make them. */
export async function listSaveCopies(gamePath: string): Promise<SaveCopy[]> {
  return (await native?.listSaveCopies?.(gamePath)) ?? [];
}

export function canRestoreSaves(): boolean {
  return !!native?.restoreSaveCopy;
}

/** Puts a safety copy back in use; the saves of now become a copy too. */
export async function restoreSaveCopy(gamePath: string, id: string): Promise<void> {
  if (!native?.restoreSaveCopy) throw new Error('Engine not available in this build');
  await native.restoreSaveCopy(gamePath, id);
}

/** The Windows app's own functions, or null on phones. */
export function desktopBridge(): DesktopBridge | null {
  return native?.desktop ?? null;
}

export function isMac(): boolean {
  return desktopBridge()?.os === 'mac';
}

/** True when this build has the GBA / GB / DS emulators. */
export function emulatorsAvailable(): boolean {
  try {
    return !!native?.emulatorsInstalled && native.emulatorsInstalled();
  } catch {
    return false;
  }
}

/** True when this build can rename games in the Library. */
export function canRenameGames(): boolean {
  return !!native?.renameGame;
}

/** Changes the name shown in the Library ('' goes back to the game's own name). */
export async function renameGame(path: string, title: string): Promise<void> {
  if (!native?.renameGame) throw new Error('Engine not available in this build');
  await native.renameGame(path, title);
}

/** True when this build can use cheats in GBA, GB and DS games (0.2.25 and later). */
export function canUseCheats(): boolean {
  return !!native?.readCheats && !!native.writeCheats;
}

/** The text of the game's cheats (src/lib/cheats/core.ts): "" without any. */
export async function readCheats(path: string): Promise<string> {
  return (await native?.readCheats?.(path)) ?? '';
}

/** With [copyFirst] the saves of now become a safety copy first: without it nothing is written. */
export async function writeCheats(path: string, text: string, copyFirst: boolean): Promise<void> {
  if (!native?.writeCheats) throw new Error('Engine not available in this build');
  await native.writeCheats(path, text, copyFirst);
}

/** True when this build can delete games (0.2 and later). */
export function canDeleteGames(): boolean {
  return !!native?.deleteGame;
}

/** Deletes an installed game folder and its saves. */
export async function deleteGame(path: string): Promise<void> {
  if (!native?.deleteGame) throw new Error('Engine not available in this build');
  await native.deleteGame(path);
}

/**
 * True in the apps for iPhone and iPad that open GBA and DS games on
 * JavaScript's thread: iOS refuses their screen, so the game goes on with no
 * picture until the app is closed. Only a new app corrects it.
 */
export function handheldNeedsNewApp(): boolean {
  return Platform.OS === 'ios' && !!native && !native.startsOnMainThread;
}

/**
 * Starts the engine on the given game folder (opens a full-screen activity).
 * `language` is the app's language (e.g. "it"): pages that Retrodex draws
 * inside the game, such as the phone controls, use it. `firstTime`: never
 * played on this device, so the game opens on the page of its controls. `keys`:
 * the names of the keys on this computer's keyboard, by phone button.
 * `upright`: the player holds the phone upright (not for DS games, which turn
 * with it). `measure`: the game counts its frames for speed-report.ts.
 */
export function launchGame(
  path: string,
  language?: string,
  {
    firstTime = false,
    keys = {},
    upright = false,
    measure = false,
  }: { firstTime?: boolean; keys?: Record<string, string>; upright?: boolean; measure?: boolean } = {}
): void {
  if (!native) throw new Error('Engine not available in this build');
  // Hand the engine the preload script from this JS bundle, so fixes to it
  // arrive with EAS Update. Older APKs without setPreload use their own copy.
  const lang = /^[a-z]{2,3}$/.test(language ?? '') ? language : 'en';
  const names = Object.entries(keys).filter(([button, key]) => /^[A-Z]+$/.test(button) && /^[A-Z0-9]$/.test(key));
  const start = [
    `$RETRODEX_LANG = '${lang}'`,
    `$RETRODEX_FIRST_TIME = ${firstTime}`,
    `$RETRODEX_KEYS = {${names.map(([button, key]) => `'${button}' => '${key}'`).join(', ')}}`,
    // Encoded: only letters, digits and % in the script, whatever the folder is called.
    ...(measure ? [`$RETRODEX_SPEED_REPORT = '${encodeURIComponent(path).replaceAll("'", '%27')}'`] : []),
  ];
  native.setPreload?.(`${start.join('\n')}\n${PRELOAD_SOURCE}`);
  native.setUpright?.(upright);
  native.launchGame(path);
}

/** The games whose buttons are placed together: each kind has buttons, and saved places, of its own. */
export type PadSetupKind = 'rpg' | 'gba' | 'ds';

/** True where the Settings can open "Button and screen layout": phones and tablets from 0.2.23. */
export function canSetUpPad(): boolean {
  return !!native?.openPadSetup && canPlayUpright();
}

/**
 * Opens "Button and screen layout" around a picture in place of a game.
 * `upright`: as in the Settings, for RPG and GBA games; the page of DS games
 * turns with the phone, as they do. `language` is the app's language, as for
 * a game: no game has told it yet when the app has just been opened.
 */
export function openPadSetup(kind: PadSetupKind, upright: boolean, language?: string): void {
  native?.openPadSetup?.(kind, upright, /^[a-z]{2,3}$/.test(language ?? '') ? language! : 'en');
}

/** True where games can be played with the device upright: phones and tablets from 0.2.22. */
export function canPlayUpright(): boolean {
  return !!native?.setUpright && (native.canPlayUpright?.() ?? true);
}

/** The picture filters of GBA and DS games. "sharp" is only on Android: elsewhere the picture is sharp already. */
const FILTERS = ['none', 'sharp', 'smooth', 'lcd', 'crt'] as const;
export type PictureFilter = (typeof FILTERS)[number];

/** Those this app can use: none of them before 0.2.25. */
export function pictureFilters(): PictureFilter[] {
  const there = native?.setFilter && native.getFilter ? (native.listFilters?.() ?? []) : [];
  return FILTERS.filter((name) => there.includes(name));
}

/** The player's filter: kept by the engine, because the menu of a game changes it too. */
export function pictureFilter(): PictureFilter {
  const name = native?.getFilter?.();
  return FILTERS.find((f) => f === name) ?? 'none';
}

export function setPictureFilter(name: PictureFilter): void {
  native?.setFilter?.(name);
}

/**
 * Calls [listener] when a game ends and the Library is back. Only iOS sends
 * it: there the app stays in the foreground during a game (on Android the
 * app is paused and resumes instead). The Windows app sends it too, with the
 * engine's own words in `reason` when the game could not start.
 */
export function addGameEndedListener(listener: (path: string, reason?: string) => void): { remove(): void } {
  try {
    if (native?.addListener) return native.addListener('onGameEnded', (e) => listener(e?.path ?? '', e?.reason));
  } catch {
    // older builds without the event
  }
  return { remove() {} };
}

/** Windows app only: calls [listener] when the game's window is open. Null elsewhere. */
export function addGameOpenedListener(listener: () => void): { remove(): void } | null {
  return native?.desktop ? native.addListener('onGameOpened', listener) : null;
}

/** Computer app only: newer pages were downloaded and wait for a restart. */
export function addPageUpdateListener(listener: (pack: PagePack | null) => void): { remove(): void } | null {
  return native?.desktop?.pageWaiting ? native.addListener('onPageUpdate', listener) : null;
}

/** Computer app only: downloads a new version of the program (the installer, checked). */
export async function downloadDesktopApp(version: string, onProgress: (percent: number) => void): Promise<void> {
  if (!native?.desktop?.downloadApp) throw new Error('Updates not available in this build');
  const sub = native.addListener('onAppUpdate', (e) => onProgress(e.percent));
  try {
    await native.desktop.downloadApp(version);
  } finally {
    sub.remove();
  }
}

/**
 * Gives the engine the "players online" session (JSON with id, url, key), or
 * '' to stop. Returns false on APKs older than 0.2.15, whose engine sends no
 * signals during a game.
 */
export function setOnlineSession(json: string): boolean {
  try {
    if (!native?.setOnlineSession) return false;
    native.setOnlineSession(json);
    return true;
  } catch {
    return false;
  }
}

/** Android: Google's services, which deliver the notifications, are on this phone and in this build. */
export function notificationsAvailable(): boolean {
  try {
    return native?.notificationsAvailable?.() ?? false;
  } catch {
    return false;
  }
}

/** Android: what the notification just tapped is about ("reports" or "versions"), once. */
export function takeOpenedNotification(): string | null {
  return native?.takeOpenedNotification?.() ?? null;
}

/** Android: a notification arrived with the app on screen (Android shows nothing then). */
export function addNotificationListener(listener: (what: string) => void): { remove(): void } | null {
  return native?.notificationsAvailable ? native.addListener('onNotification', (e) => listener(e.what)) : null;
}

/** True when this build can store cover art for games. */
export function canManageArt(): boolean {
  try {
    return !!native?.canManageArt && native.canManageArt();
  } catch {
    return false;
  }
}

/** Downloads a cover image for a game. Resolves with the saved file path. */
export async function downloadArt(
  gamePath: string,
  kind: 'hero' | 'grid',
  url: string,
  credit: string | null
): Promise<string | null> {
  if (!native?.downloadArt) throw new Error('Engine not available in this build');
  return native.downloadArt(gamePath, kind, url, credit);
}

/** Lets the user pick a picture from the phone as the game's cover. Null if cancelled. */
export async function pickCover(gamePath: string): Promise<string | null> {
  if (!native?.pickCover) throw new Error('Engine not available in this build');
  return onePicker(() => native!.pickCover!(gamePath));
}

/** Removes stored cover art of one kind, or all of it. */
export async function clearArt(gamePath: string, kind: 'custom' | 'hero' | 'grid' | 'all'): Promise<void> {
  if (!native?.clearArt) throw new Error('Engine not available in this build');
  return native.clearArt(gamePath, kind);
}

/** True when this build can record a patch that is already inside a game. */
export function canSetPatchInfo(): boolean {
  return !!native?.setPatchInfo && !!native?.inspectZip && !!native?.pickZip;
}

/** Records the language and author of a patch already inside the game (files untouched). [texts] from patchTexts(). */
export async function setPatchInfo(
  gamePath: string,
  patchName: string,
  language: string | null,
  author: string | null,
  texts: string[] | null = null
): Promise<void> {
  if (!native?.setPatchInfo) throw new Error('Engine not available in this build');
  await native.setPatchInfo(gamePath, patchName, language, author);
  await keepPatchTexts(gamePath, texts);
}

/** Engine release in this APK (e.g. "engine-0.1.4"), or null on older builds. */
export function engineTag(): string | null {
  try {
    return native?.engineTag?.() ?? null;
  } catch {
    return null;
  }
}

/** True when this build keeps error reports on the phone. */
export function canReportErrors(): boolean {
  return !!native?.listErrorReports;
}

/** Error reports waiting to be sent, oldest first (also collects crash exits). */
export function listErrorReports(): { id: string; json: string }[] {
  return native?.listErrorReports?.() ?? [];
}

export function deleteErrorReport(id: string): void {
  native?.deleteErrorReport?.(id);
}

/** Saves a report on the phone; it is sent by the next flush. */
export function saveErrorReport(report: Record<string, unknown>): void {
  native?.saveErrorReport?.(JSON.stringify(report));
}

// --- App updates (new APKs from GitHub Releases) --------------------------

/**
 * False in the Google Play build, which is updated by the Play Store only
 * (Play forbids apps that update themselves). Builds before 0.2.12 lack the
 * check and are all GitHub builds.
 */
export function apkUpdatesAllowed(): boolean {
  try {
    return native?.apkUpdatesAllowed ? native.apkUpdatesAllowed() : true;
  } catch {
    return true;
  }
}

/** True when this build can download and install a new version by itself (Android 0.2.8, computers 0.2.18 and later). */
export function canInstallApkUpdates(): boolean {
  return (!!native?.downloadApk && !!native?.installApk) || !!native?.desktop?.downloadApp;
}

/** True when the user allowed Retrodex to install apps (Android "unknown apps" setting). */
export function canInstallApks(): boolean {
  try {
    return !!native?.canInstallApks && native.canInstallApks();
  } catch {
    return false;
  }
}

/** Opens the Android page where the user allows Retrodex to install apps. */
export function openInstallPermission(): void {
  native?.openInstallPermission?.();
}

/** Downloads a Retrodex APK and checks it; resolves with the file path. */
export async function downloadApk(
  url: string,
  size: number,
  onProgress?: (done: number, total: number) => void
): Promise<string> {
  if (!native?.downloadApk) throw new Error('APK updates not available in this build');
  const sub = onProgress
    ? native.addListener('onExtractProgress', (e) => {
        if (e.path === url) onProgress(e.done, e.total);
      })
    : null;
  try {
    return await native.downloadApk(url, size);
  } finally {
    sub?.remove();
  }
}

/** Opens Android's installer (it asks the user to confirm) on a downloaded APK. */
export function installApk(path: string): void {
  if (!native?.installApk) throw new Error('APK updates not available in this build');
  native.installApk(path);
}

/** True when this build can update itself through Google Play (0.2.15 and later). */
export function canUsePlayUpdates(): boolean {
  return !!native?.playUpdateCheck && !!native?.startPlayUpdate && !!native?.completePlayUpdate;
}

/** Asks Google Play about a newer version; null when not installed from Play. */
export async function playUpdateCheck(): Promise<PlayUpdateInfo | null> {
  if (!native?.playUpdateCheck) return null;
  return native.playUpdateCheck();
}

/**
 * Opens Google's update screen (flexible: small dialog and download in the
 * background; immediate: full screen). Resolves with true when accepted.
 */
export async function startPlayUpdate(
  immediate: boolean,
  onState?: (e: PlayUpdateState) => void
): Promise<boolean> {
  if (!native?.startPlayUpdate) throw new Error('Play updates not available in this build');
  if (onState) {
    playStateSub?.remove();
    playStateSub = native.addListener('onPlayUpdate', onState);
  }
  return native.startPlayUpdate(immediate);
}
let playStateSub: EventSubscription | null = null;

/** Installs a downloaded Play update; the app restarts. */
export function completePlayUpdate(): void {
  native?.completePlayUpdate?.();
}
