/**
 * Runs in the page before the app: gives it the same functions as the phone's
 * native module, answered by the main process (see NativeEngine in
 * modules/retrodex-engine/src/RetrodexEngine.ts).
 */
type Answer = { value?: unknown; error?: { message: string; code?: string } };
type Host = {
  call(name: string, args: unknown[]): Promise<Answer>;
  callNow(name: string, args: unknown[]): Answer;
  onEvent(listener: (event: string, value: unknown) => void): void;
};

const host = (window as unknown as { __retrodexHost: Host }).__retrodexHost;

function open(a: Answer): unknown {
  if (a.error) throw Object.assign(new Error(a.error.message), { code: a.error.code });
  return a.value;
}
const later = (name: string) => async (...args: unknown[]) => open(await host.call(name, args));
const now = (name: string) => (...args: unknown[]) => open(host.callNow(name, args));

const listeners = new Map<string, Set<(e: unknown) => void>>();
host.onEvent((event, value) => listeners.get(event)?.forEach((l) => l(value)));

const all = <T,>(names: string, make: (name: string) => T) => Object.fromEntries(names.split(' ').map((n) => [n, make(n)]));

(globalThis as Record<string, unknown>).__RETRODEX_WEB_PREVIEW__ = {
  ...all(
    'getGamesDirectory isEngineInstalled listGames launchGame setPreload setOnlineSession engineTag listErrorReports deleteErrorReport saveErrorReport releaseZip watchSaves',
    now
  ),
  ...all(
    'deleteGame renameGame pickZip importZip inspectZip prepareZip applyPatch exportSaves importSaves setPatchInfo downloadArt pickCover clearArt gameInfo listSaves readSave replaceSaves',
    later
  ),
  canSyncSaves: () => true,
  canManageSaves: () => true,
  canManageArt: () => true,
  apkUpdatesAllowed: () => true,
  desktop: all('login cancelLogin getSecret setSecret outsideSaves takeOutsideSaves ignoreOutsideSaves', later),
  addListener(event: string, listener: (e: unknown) => void) {
    if (!listeners.has(event)) listeners.set(event, new Set());
    listeners.get(event)!.add(listener);
    return { remove: () => void listeners.get(event)!.delete(listener) };
  },
};
