import { app, BrowserWindow, dialog, ipcMain, Menu, net, protocol, safeStorage, screen, shell } from 'electron';
import { appendFile, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join, normalize, sep } from 'node:path';
import { pathToFileURL } from 'node:url';

import { openLook, Subtitles, translatorFile } from './subtitles';
import { AppUpdates } from './app-updates';
import { Engine } from './engine';
import { Login } from './login';
import { macMenu } from './mac-menu';
import { emulatorRoots } from './outside';
import { PageUpdates } from './page-updates';

const MAC = process.platform === 'darwin';
const ORIGIN = 'app://retrodex';
const resources = app.isPackaged ? process.resourcesPath : join(__dirname, '..', 'resources');
/** New versions are attached to releases "v0.2.18", their corrections to "desktop-pages-0.2.18". */
const DOWNLOADS = 'https://github.com/nelloascioneweb/retrodex/releases/download/';
/** New pages that have not opened the app by then are not good (a slow computer takes a few seconds). */
const MUST_OPEN_IN = 60_000;
const LOOK_EVERY = 30 * 60_000;

// A normal, secure page address: the app's settings stay between two runs.
protocol.registerSchemesAsPrivileged([
  { scheme: 'app', privileges: { standard: true, secure: true, supportFetchAPI: true, stream: true } },
]);

// Everything in one place, not in the folder that Windows copies between PCs: games are big.
// On a Mac: Library/Application Support.
const data = process.env.RETRODEX_DATA || join(process.env.LOCALAPPDATA || app.getPath('appData'), 'Retrodex');
mkdirSync(data, { recursive: true });
app.setPath('userData', join(data, 'app'));

let win: BrowserWindow | null = null;
let quitting = false;

if (!app.requestSingleInstanceLock()) app.quit();
else {
  app.on('second-instance', show);
  app.on('activate', show);
  app.on('before-quit', () => (quitting = true));
  app.on('window-all-closed', () => app.quit());
  void app.whenReady().then(start);
}

function show(): void {
  if (!win) return;
  if (MAC) app.show();
  if (win.isMinimized()) win.restore();
  win.show();
  // Windows leaves a window behind the others when another program had the focus.
  win.setAlwaysOnTop(true);
  win.setAlwaysOnTop(false);
  win.focus();
  if (MAC) app.focus({ steal: true });
}

/** Where the players' saves can be on this computer (outside.ts). */
function placesToSearch() {
  const home = app.getPath('home');
  const appData = app.getPath('appData');
  const steam = join(process.env['ProgramFiles(x86)'] ?? '', 'Steam', 'steamapps', 'common', 'RetroArch');
  const own = (['desktop', 'documents', 'downloads'] as const).map((name) => ({ path: app.getPath(name), depth: 5 }));
  return {
    titled: [join(home, 'Saved Games'), appData],
    near: [...emulatorRoots(appData), ...(MAC ? [] : ['C:\\RetroArch-Win64', 'C:\\RetroArch', steam].map((path) => ({ path, depth: 3 })))],
    wide: [...own, { path: home, depth: 4 }],
    everywhere: (MAC ? ['/Volumes'] : [...'CDEFGH'].map((d) => d + ':\\')).map((path) => ({ path, depth: 4 })),
  };
}

function start(): void {
  const subtitles = new Subtitles({ page: 'app://subtitles/index.html', preload: join(__dirname, 'strip.js'), look: join(data, 'subtitles', 'look.json') }, (text) =>
    appendFile(join(data, 'subtitles.log'), `${new Date().toISOString()} ${text}\n`, () => {})
  );
  rmSync(join(data, 'subtitles.log'), { force: true });
  const engine = new Engine(
    {
      data,
      engine: join(resources, 'engine'),
      handheld: join(resources, 'handheld'),
      species: join(resources, 'subs', 'species.txt'),
      sevenZip: join(resources, '7zip', process.platform === 'win32' ? '7z.exe' : MAC ? '7zz' : '7z'),
      search: placesToSearch(),
      sound: process.env.RETRODEX_DATA && process.env.RETRODEX_SOUND_URL ? { url: process.env.RETRODEX_SOUND_URL } : undefined,
    },
    {
      emit: (event, value) => win?.webContents.send('event', event, value),
      pickFiles: async ({ folder, many, extensions }) => {
        const r = await dialog.showOpenDialog(win!, {
          properties: [folder ? 'openDirectory' : 'openFile', ...(many ? (['multiSelections'] as const) : []), ...(folder ? (['createDirectory'] as const) : [])],
          filters: extensions ? [{ name: extensions.map((e) => '.' + e).join(', '), extensions }] : undefined,
        });
        return r.canceled ? [] : r.filePaths;
      },
      screen: () => {
        const d = screen.getDisplayMatching(win!.getBounds());
        const scale = MAC ? 1 : d.scaleFactor;
        return { width: Math.floor(d.workAreaSize.width * scale), height: Math.floor(d.workAreaSize.height * scale) };
      },
      // Hidden on a Mac, where a minimized window would fly to the Dock over the game.
      gameStarted: () => (MAC ? app.hide() : win?.minimize()),
      gameEnded: show,
      subtitles,
    }
  );
  const login = new Login((url) => shell.openExternal(url), show);
  const secrets = new Secrets(join(data, 'app', 'secrets.json'));
  // Another address only in the tests.
  const from = (process.env.RETRODEX_DATA && process.env.RETRODEX_UPDATES_URL) || DOWNLOADS;
  const log = (text: unknown) => appendFile(join(data, 'updates.log'), `${new Date().toISOString()} ${String(text)}\n`, () => {});
  rmSync(join(data, 'updates.log'), { force: true });
  log('Retrodex ' + app.getVersion());
  const updates = new AppUpdates(
    (version) => `${from}v${version}`,
    (percent) => win?.webContents.send('event', 'onAppUpdate', { percent }),
    log,
    join(data, 'app', 'installing.txt')
  );
  const pages = new PageUpdates({
    dir: join(data, 'pages'),
    version: app.getVersion(),
    builtIn: join(resources, 'web'),
    url: `${from}desktop-pages-${app.getVersion()}/`,
    fetch: (url, init) => net.fetch(url as string, init),
  });
  let opening: ReturnType<typeof setTimeout> | undefined;
  const openPages = () => {
    clearTimeout(opening);
    if (pages.open()) opening = setTimeout(goBack, MUST_OPEN_IN);
    log(`pages: ${pages.running ? `${pages.running.build} ${pages.running.commit}` : 'of the installer'}`);
    void win?.loadURL(ORIGIN + '/');
  };
  /** The new pages do not work: the ones before come back by themselves. */
  const goBack = () => {
    clearTimeout(opening);
    if (!pages.failed()) return;
    log('the new pages did not open');
    openPages();
  };
  const lookForPages = async () => {
    const found = await pages.check();
    if (found) win?.webContents.send('event', 'onPageUpdate', pages.waiting());
    return found;
  };
  const look = () => void lookForPages().catch(log);
  /** A restart during a game would lose what it has not saved. */
  const notPlaying = () => {
    if (engine.isRunning()) throw new Error('A game is open');
  };

  const own: Record<string, (...args: never[]) => unknown> = {
    dropped: (paths: string[]) => paths.slice(0, 2).map(engine.picked),
    getGamesDirectory: () => engine.gamesDir,
    login: (url: string) => {
      if (!/^https:\/\//.test(url) && !process.env.RETRODEX_DATA) throw new Error('Not a sign-in address');
      return login.start(url, app.getLocale());
    },
    cancelLogin: () => login.cancel(),
    getSecret: (key: string) => secrets.get(key),
    setSecret: (key: string, value: string | null) => secrets.set(key, value),
    pageRunning: () => pages.running,
    subtitlesMenu: (from: string, to: string, on: boolean, only: boolean) => openLook(win!, subtitles, join(__dirname, 'look.js'), from, to, on, only),
    pageWaiting: () => pages.waiting(),
    pageWorks: () => {
      clearTimeout(opening);
      pages.works();
    },
    checkPage: lookForPages,
    restartPage: () => {
      notPlaying();
      // After the answer has reached the page.
      setImmediate(openPages);
    },
    downloadApp: (version: string) => updates.download(version),
    installApp: () => {
      notPlaying();
      return updates.install();
    },
  };
  const allowed = new Set(
    'isEngineInstalled emulatorsInstalled listGames launchGame getSubtitles setSubtitles setSubtitlesPair closeGame setPreload setOnlineSession listFilters getFilter setFilter engineTag listErrorReports deleteErrorReport saveErrorReport releaseZip watchSaves deleteGame renameGame readCheats writeCheats describeRom versionFacts keepVersions patchTexts keepPatchTexts pickZip importZip inspectZip prepareZip applyPatch openArchive exportSaves importSaves setPatchInfo downloadArt pickCover clearArt gameInfo listSaves readSave replaceSaves listSaveCopies restoreSaveCopy outsideSaves takeOutsideSaves ignoreOutsideSaves hasSpareSound needsSpareSound getSpareSound hasSubtitleModel getSubtitleModel gameFiles'.split(
      ' '
    )
  );
  const run = (name: string, args: unknown[]): unknown => {
    if (Object.hasOwn(own, name)) return own[name](...(args as never[]));
    if (!allowed.has(name)) throw new Error('Unknown function: ' + name);
    return (engine as unknown as Record<string, (...a: unknown[]) => unknown>)[name](...args);
  };
  const failed = (e: unknown) => ({ error: { message: (e as Error).message ?? String(e), code: (e as { code?: string }).code } });
  const ours = (e: { senderFrame: { url: string } | null }) => !!e.senderFrame?.url.startsWith(ORIGIN + '/');
  ipcMain.handle('call', async (e, name: string, args: unknown[]) => {
    if (!ours(e)) return failed(new Error('Not allowed'));
    try {
      return { value: await run(name, args) };
    } catch (x) {
      return failed(x);
    }
  });
  ipcMain.on('callNow', (e, name: string, args: unknown[]) => {
    try {
      e.returnValue = ours(e) ? { value: run(name, args) } : failed(new Error('Not allowed'));
    } catch (x) {
      e.returnValue = failed(x);
    }
  });

  protocol.handle('app', (req) => page(req, engine, pages.root()));

  win = new BrowserWindow({
    width: 1100,
    height: 760,
    minWidth: 420,
    minHeight: 520,
    backgroundColor: '#0F0A24',
    title: 'Retrodex',
    icon: join(resources, 'icon.png'),
    autoHideMenuBar: true,
    webPreferences: {
      preload: join(__dirname, 'preload.js'),
      contextIsolation: true,
      sandbox: true,
      nodeIntegration: false,
      // Behind a game the app goes on copying the saves.
      backgroundThrottling: false,
    },
  });
  if (MAC) Menu.setApplicationMenu(macMenu(app.getLocale()));
  else win.removeMenu();
  // Closed during a game: it waits, so that the last save still goes to the cloud.
  win.on('close', (e) => {
    if (engine.isRunning() && !quitting) {
      e.preventDefault();
      if (MAC) app.hide();
      else win?.minimize();
    }
  });
  win.on('closed', () => (win = null));
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (/^(https|mailto):/.test(url)) void shell.openExternal(url);
    return { action: 'deny' };
  });
  win.webContents.on('will-navigate', (e, url) => {
    if (!url.startsWith(ORIGIN + '/')) e.preventDefault();
  });
  win.webContents.session.setPermissionRequestHandler((_w, _p, answer) => answer(false));
  win.webContents.on('render-process-gone', (_e, { reason }) => {
    if (reason !== 'clean-exit') goBack();
  });
  // The new version is installed when the app closes: not under a game that is still open.
  app.on('before-quit', (e) => {
    if (!updates.ready || !engine.isRunning()) return;
    e.preventDefault();
    quitting = false;
  });
  openPages();
  setTimeout(look, 5000);
  setInterval(look, LOOK_EVERY);
}

const TYPES: Record<string, string> = {
  html: 'text/html; charset=utf-8',
  js: 'text/javascript; charset=utf-8',
  css: 'text/css; charset=utf-8',
  json: 'application/json',
  svg: 'image/svg+xml',
  png: 'image/png',
  jpg: 'image/jpeg',
  ico: 'image/x-icon',
  ttf: 'font/ttf',
  woff2: 'font/woff2',
};

async function page(req: Request, engine: Engine, web: string): Promise<Response> {
  const url = new URL(req.url);
  if (url.host === 'subtitles') return translatorFile(join(resources, 'subs'), join(data, 'subtitles', 'models'), url.pathname);
  if (url.host !== 'retrodex') return new Response(null, { status: 404 });
  const path = decodeURIComponent(url.pathname);
  if (path.startsWith('/_picture/')) {
    const file = path.slice('/_picture/'.length);
    if (!engine.isPicture(file)) return new Response(null, { status: 404 });
    return net.fetch(pathToFileURL(file).href);
  }
  if (path === '/_retrodex/bridge.js')
    return new Response(readFileSync(join(__dirname, 'bridge.js')), { headers: { 'Content-Type': TYPES.js } });
  let file = normalize(join(web, path));
  if (!file.startsWith(web + sep) || !existsSync(file) || path.endsWith('/')) file = join(web, 'index.html');
  const ext = file.slice(file.lastIndexOf('.') + 1);
  const headers = { 'Content-Type': TYPES[ext] ?? 'application/octet-stream' };
  if (ext !== 'html') return new Response(readFileSync(file), { headers });
  const html = readFileSync(file, 'utf8').replace(
    /<head>/i,
    `<head><style>html,body{background:#0F0A24}</style><script src="/_retrodex/bridge.js"></script>`
  );
  return new Response(html, {
    headers: {
      ...headers,
      'Content-Security-Policy':
        "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' https: data: blob:; font-src 'self' data:; connect-src 'self' https: http://127.0.0.1:*; object-src 'none'; base-uri 'none'; frame-ancestors 'none'",
    },
  });
}

/** Small secrets encrypted by the system for this user. */
class Secrets {
  constructor(private file: string) {}

  private read(): Record<string, string> {
    try {
      return JSON.parse(readFileSync(this.file, 'utf8')) as Record<string, string>;
    } catch {
      return {};
    }
  }

  get(key: string): string | null {
    try {
      const v = this.read()[key];
      return v ? safeStorage.decryptString(Buffer.from(v, 'base64')) : null;
    } catch {
      return null;
    }
  }

  set(key: string, value: string | null): void {
    const all = this.read();
    if (value === null) delete all[key];
    else all[key] = safeStorage.encryptString(value).toString('base64');
    writeFileSync(this.file, JSON.stringify(all));
  }
}
