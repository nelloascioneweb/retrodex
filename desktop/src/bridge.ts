/**
 * Runs in the page before the app: gives it the same functions as the phone's
 * native module, answered by the main process (see NativeEngine in
 * modules/retrodex-engine/src/RetrodexEngine.ts).
 */
type Answer = { value?: unknown; error?: { message: string; code?: string } };
type Host = {
  os: 'windows' | 'mac';
  call(name: string, args: unknown[]): Promise<Answer>;
  callNow(name: string, args: unknown[]): Answer;
  pathOf(file: File): string;
  onEvent(listener: (event: string, value: unknown) => void): void;
};

const host = (window as unknown as { __retrodexHost: Host }).__retrodexHost;

function open(a: Answer): unknown {
  if (a.error) throw Object.assign(new Error(a.error.message), { code: a.error.code });
  return a.value;
}
const later = (name: string) => async (...args: unknown[]) => open(await host.call(name, args));
const now = (name: string) => (...args: unknown[]) => open(host.callNow(name, args));

/**
 * This program is for macOS 12: the normal versions ("v0.2.25") do not open there.
 * The page looks for new versions on GitHub and finds only those made for
 * macOS 12 ("macos12-0.2.25"), under the name it expects.
 */
const RELEASES = 'https://api.github.com/repos/nelloascioneweb/retrodex/releases';
const FOR_THIS = 'macos12-';
const realFetch = window.fetch.bind(window);
window.fetch = async (input, init) => {
  const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
  if (!url.startsWith(RELEASES)) return realFetch(input, init);
  // A whole page: the releases of the engines can leave ours far down the list.
  const res = await realFetch(RELEASES + '?per_page=100', init);
  if (!res.ok) return res;
  const found = (await res.json()) as { tag_name: string }[];
  const ours = found.filter((r) => r.tag_name.startsWith(FOR_THIS)).map((r) => ({ ...r, tag_name: 'v' + r.tag_name.slice(FOR_THIS.length) }));
  return new Response(JSON.stringify(ours), { headers: { 'Content-Type': 'application/json' } });
};

const listeners = new Map<string, Set<(e: unknown) => void>>();
host.onEvent((event, value) => listeners.get(event)?.forEach((l) => l(value)));

/** Files dropped on the window: the app gets them as if they had been picked. */
function onFiles(listener: (over: boolean, files?: unknown[]) => void): () => void {
  const over = (e: DragEvent) => {
    if (!e.dataTransfer?.types.includes('Files')) return;
    e.preventDefault();
    listener(true);
  };
  const leave = (e: DragEvent) => {
    if (!e.relatedTarget) listener(false);
  };
  const drop = async (e: DragEvent) => {
    e.preventDefault();
    listener(false);
    const paths = [...(e.dataTransfer?.files ?? [])].map(host.pathOf).filter(Boolean);
    if (paths.length) listener(false, (await later('dropped')(paths)) as unknown[]);
  };
  window.addEventListener('dragover', over);
  window.addEventListener('dragleave', leave);
  window.addEventListener('drop', drop);
  return () => {
    window.removeEventListener('dragover', over);
    window.removeEventListener('dragleave', leave);
    window.removeEventListener('drop', drop);
  };
}

const all = <T,>(names: string, make: (name: string) => T) => Object.fromEntries(names.split(' ').map((n) => [n, make(n)]));

(globalThis as Record<string, unknown>).__RETRODEX_WEB_PREVIEW__ = {
  ...all(
    'getGamesDirectory isEngineInstalled emulatorsInstalled listGames launchGame setPreload setOnlineSession listFilters getFilter setFilter engineTag listErrorReports deleteErrorReport saveErrorReport releaseZip watchSaves',
    now
  ),
  ...all(
    'deleteGame renameGame readCheats writeCheats describeRom versionFacts keepVersions patchTexts keepPatchTexts pickZip importZip inspectZip prepareZip applyPatch openArchive exportSaves importSaves setPatchInfo downloadArt pickCover clearArt gameInfo listSaves readSave replaceSaves listSaveCopies restoreSaveCopy',
    later
  ),
  canSyncSaves: () => true,
  readsInstallers: () => true,
  canManageSaves: () => true,
  canManageArt: () => true,
  apkUpdatesAllowed: () => true,
  desktop: { os: host.os, ...all('login cancelLogin getSecret setSecret outsideSaves takeOutsideSaves ignoreOutsideSaves hasSpareSound needsSpareSound getSpareSound pageWaiting pageWorks checkPage restartPage downloadApp installApp closeGame', later), pageRunning: now('pageRunning'), onFiles },
  addListener(event: string, listener: (e: unknown) => void) {
    if (!listeners.has(event)) listeners.set(event, new Set());
    listeners.get(event)!.add(listener);
    return { remove: () => void listeners.get(event)!.delete(listener) };
  },
};
