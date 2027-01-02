import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { freemem } from 'node:os';
import { dirname, join } from 'node:path';

import { BrowserWindow, ipcMain, screen } from 'electron';

import { SubtitleLines } from './subtitle-lines';
import { fileOf } from '../../src/lib/subtitle-models/core';
import type { Look } from './strip';

/**
 * Subtitles in the language of the app over a game in another one, as on the phones (Subtitles.java):
 * the preload (RetrodexSubs in win32_wrap.rb) prints which dialogue is on the
 * screen and where the game's window is; a window of ours without borders, that
 * the mouse goes through, lies over it with the translator and the strip.
 */
const OFF = 3;
const FIRST: Look = { place: 0, size: 1, ground: 2, colour: 0, height: 0.45 };
const LAST = { place: 2, size: 2, ground: 3, colour: 2, height: 1 };
const KEYS = ['place', 'size', 'ground', 'colour', 'height'] as const;
type Words = { places: string[]; room: string; failed: string; missing: string };
const WORDS: Record<string, Words> = {
  it: {
    places: ['Sottotitoli: sopra il riquadro', 'Sottotitoli: in alto', 'Sottotitoli: posizione libera', 'Sottotitoli spenti. F10 per riaccenderli'],
    room: 'Sottotitoli fermi: poca memoria libera. Chiudi qualche programma e riapri il gioco',
    failed: 'Sottotitoli non partiti: ',
    missing: 'Sottotitoli: la lingua non è ancora scaricata. Torna alla Libreria con internet attivo, poi riapri il gioco',
  },
  en: {
    places: ['Subtitles: over the box', 'Subtitles: at the top', 'Subtitles: free position', 'Subtitles off. F10 to turn them on again'],
    room: 'Subtitles stopped: little free memory. Close some programs and open the game again',
    failed: 'The subtitles did not start: ',
    missing: 'Subtitles: the language is not downloaded yet. Go back to the Library with the internet on, then open the game again',
  },
  es: {
    places: ['Subtítulos: encima del cuadro', 'Subtítulos: arriba', 'Subtítulos: posición libre', 'Subtítulos apagados. F10 para volver a activarlos'],
    room: 'Subtítulos detenidos: poca memoria libre. Cierra algún programa y abre de nuevo el juego',
    failed: 'Los subtítulos no se han iniciado: ',
    missing: 'Subtítulos: el idioma aún no está descargado. Vuelve a la Biblioteca con internet activado y abre de nuevo el juego',
  },
  fr: {
    places: ['Sous-titres : au-dessus du cadre', 'Sous-titres : en haut', 'Sous-titres : position libre', 'Sous-titres désactivés. F10 pour les réactiver'],
    room: 'Sous-titres arrêtés : peu de mémoire libre. Fermez quelques programmes et rouvrez le jeu',
    failed: "Les sous-titres n'ont pas démarré : ",
    missing: "Sous-titres : la langue n'est pas encore téléchargée. Revenez à la Bibliothèque avec internet activé, puis rouvrez le jeu",
  },
};
/** Free memory in bytes: to start the translator, and to keep it. */
const NEEDED = 800 * 2 ** 20;
const MUST_STAY = 200 * 2 ** 20;
/** Through English there are two models. */
const SECOND = 250 * 2 ** 20;
/** The translator ended by the system comes back twice. */
const LIVES = 2;

export class Subtitles {
  private win: BrowserWindow | null = null;
  private ready = false;
  private failure = '';
  private look: Look = FIRST;
  private from = 'en';
  private to = 'it';
  private get words() { return WORDS[this.to] ?? WORDS.en; }
  private id = 0;
  private said = '';
  private names = '';
  private bounds = '';
  private front = false;
  private deaths = 0;
  private guard: ReturnType<typeof setInterval> | undefined;
  private resting: ReturnType<typeof setTimeout> | undefined;
  private lines = new SubtitleLines((what, rest) => this.heard(what, rest));

  constructor(
    private files: { page: string; preload: string; look: string },
    private log: (text: string) => void
  ) {
    ipcMain.on('subtitles', (e, what: string, value: unknown) => {
      if (e.sender !== this.win?.webContents) return;
      if (what === 'shown') return this.log(`translated in ${value} ms`);
      this.log(`${what}: ${value}`);
      if (what === 'ready') this.begin();
      else if (!this.ready) {
        this.failure = value === 'missing' ? this.words.missing : this.words.failed + value;
      }
    });
  }

  /** What the game prints, without the lines that are only for us. */
  filter = (text: string) => this.lines.read(text);

  start(from: string, to: string): void {
    this.stop();
    this.from = from;
    this.to = to;
    this.look = this.readLook();
    this.deaths = 0;
    this.told = false;
    this.open();
    this.guard = setInterval(() => {
      // The game comes first: with the memory almost over, the translator goes.
      if (!this.ready || freemem() > MUST_STAY) return;
      this.log('little memory: stopped');
      this.ready = false;
      this.failure = this.words.room;
      this.told = true;
      this.tell(this.words.room, 5000);
      setTimeout(() => this.failure && this.stop(), 5500);
    }, 10_000);
  }

  stop(): void {
    clearTimeout(this.resting);
    clearInterval(this.guard);
    this.win?.destroy();
    this.win = null;
    this.ready = this.front = false;
    this.failure = this.said = this.names = this.bounds = this.lastAt = '';
  }

  private open(): void {
    this.ready = false;
    const free = freemem();
    if (free < NEEDED + (this.from === 'en' || this.to === 'en' ? 0 : SECOND)) {
      this.log(`little memory: ${Math.round(free / 2 ** 20)} MB free`);
      this.failure = this.words.room;
    }
    const win = new BrowserWindow({
      show: false,
      frame: false,
      transparent: true,
      focusable: false,
      resizable: false,
      skipTaskbar: true,
      hasShadow: false,
      alwaysOnTop: true,
      title: 'Retrodex',
      webPreferences: { preload: this.files.preload, contextIsolation: true, sandbox: true, nodeIntegration: false, backgroundThrottling: false },
    });
    this.win = win;
    win.setAlwaysOnTop(true, 'screen-saver');
    win.setIgnoreMouseEvents(true);
    win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
    // Never the game with it.
    win.webContents.on('render-process-gone', (_e, { reason }) => {
      if (this.win !== win) return;
      this.log(`the translator was closed: ${reason}`);
      win.destroy();
      this.win = null;
      this.ready = false;
      this.bounds = '';
      if (++this.deaths <= LIVES) setTimeout(() => !this.win && this.lastAt && this.open(), 2000);
    });
    win.webContents.on('did-finish-load', () => {
      win.webContents.send('look', this.look);
      if (this.lastAt) this.at(this.lastAt);
    });
    // Without room for the translator, only the window that says it.
    void win.loadURL(this.failure ? 'data:text/html,' : `${this.files.page}?from=${this.from}&to=${this.to}`);
  }

  private begin(): void {
    this.ready = true;
    if (this.names) this.run('names', this.names);
    if (this.said) this.say(this.said);
  }

  /** Base64 only: nothing of a game's words is read as code. */
  private run(name: 'say' | 'names', base64: string, id?: number): void {
    const text = base64.replace(/[^A-Za-z0-9+/=]/g, '');
    this.win?.webContents.executeJavaScript(`${name}(${id === undefined ? '' : id + ','}'${text}')`).catch((e: Error) => this.log(e.message));
  }

  private lastAt = '';

  private heard(what: string, rest: string): void {
    if (what === 'at') this.at((this.lastAt = rest));
    else if (what === 'say') this.say((this.said = rest));
    else if (what === 'key') this.turn();
    else if (what === 'names') {
      this.names = rest;
      if (this.ready) this.run('names', rest);
    }
  }

  private say(rest: string): void {
    const [fight, words] = rest.split(' ');
    this.id++;
    if (!words || this.look.place === OFF) {
      this.win?.webContents.send('now', this.id, null);
      return this.rest();
    }
    if (this.failure) {
      // Said over one dialogue, not over all of them.
      if (!this.told) this.tell(this.failure, 5000);
      else if (!this.noting) this.rest();
      this.told = true;
      return;
    }
    const p = Buffer.from(words, 'base64').toString('utf8').split('\x1f');
    this.win?.webContents.send('now', this.id, { box: [Number(p[3]), Number(p[4])], asks: p.length > 7, fight: fight === '1' });
    this.wake();
    if (this.ready) this.run('say', words, this.id);
  }

  /** x y width height of the inside of the game's window, the game's own size, and if it is in front. */
  private at(rest: string): void {
    const [x, y, width, height, gw, gh, front] = rest.split(' ').map(Number);
    if (!this.win || !(width > 0 && height > 0)) return this.behind();
    const key = [x, y, width, height].join();
    if (key !== this.bounds) {
      this.bounds = key;
      this.win.setBounds(process.platform === 'win32' ? screen.screenToDipRect(null, { x, y, width, height }) : { x, y, width, height });
    }
    if (gw && gh) this.win.webContents.send('shape', gh / gw);
    this.front = front === 1;
    if (this.front) this.wake();
    else this.behind();
  }

  /** Over the game only while the game is in front, and there is something to say. */
  private wake(): void {
    if (!this.front || !this.bounds || !this.win || (!this.said && !this.noting)) return;
    clearTimeout(this.resting);
    if (!this.win.isVisible()) this.win.showInactive();
  }

  private behind(): void {
    this.front = false;
    this.win?.hide();
  }

  /** Empty for a while: no window at all over the game, so that it draws as if we were not there. */
  private rest(): void {
    clearTimeout(this.resting);
    this.resting = setTimeout(() => this.win?.hide(), 1500);
  }

  private noting = false;
  private told = false;

  private tell(text: string, ms: number): void {
    this.noting = true;
    this.wake();
    this.win?.webContents.send('note', text, ms);
    setTimeout(() => {
      this.noting = false;
      if (this.said && this.look.place !== OFF) this.say(this.said);
      else this.rest();
    }, ms);
  }

  /** F10 in the game: over the box, at the top, free, off. */
  private turn(): void {
    this.setLook({ ...this.look, place: (this.look.place + 1) % (OFF + 1) });
    this.id++;
    this.tell(this.failure || this.words.places[this.look.place], this.failure ? 6000 : 1600);
  }

  readLook(): Look {
    try {
      return checked(JSON.parse(readFileSync(this.files.look, 'utf8')) as Partial<Look>);
    } catch {
      return FIRST;
    }
  }

  setLook(look: Look): void {
    this.look = look;
    this.win?.webContents.send('look', look);
    // Off is for this game and this time only.
    if (look.place === OFF) return;
    mkdirSync(dirname(this.files.look), { recursive: true });
    writeFileSync(this.files.look, JSON.stringify(look));
  }
}

/** Every number in its own range, whatever the file or the page says. */
function checked(look: Partial<Look>): Look {
  const good = { ...FIRST };
  for (const key of KEYS) {
    const n = look[key];
    if (typeof n === 'number' && n >= 0 && n <= LAST[key] && (key === 'height' || Number.isInteger(n))) good[key] = n;
  }
  return good;
}

/** The page with the look, over the Library; answers whether the subtitles are on when it closes. */
export function openLook(parent: BrowserWindow, subtitles: Subtitles, preload: string, from: string, to: string, on: boolean, only: boolean): Promise<boolean> {
  const look = subtitles.readLook();
  const ask = new URLSearchParams({ from, to, on: on ? '1' : '0', only: only ? '1' : '0', look: KEYS.map((k) => look[k]).join() });
  const win = new BrowserWindow({
    parent,
    modal: true,
    width: 900,
    height: 430,
    useContentSize: true,
    minimizable: false,
    maximizable: false,
    backgroundColor: '#0F0A24',
    title: 'Retrodex',
    autoHideMenuBar: true,
    webPreferences: { preload, contextIsolation: true, sandbox: true, nodeIntegration: false },
  });
  win.removeMenu();
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  return new Promise((done) => {
    let now = on;
    const heard = (e: Electron.IpcMainEvent, value?: unknown, text?: unknown) => {
      if (e.sender !== win.webContents) return;
      if (typeof text !== 'string') return win.close();
      now = value === true;
      const n = text.split(' ').map(Number);
      subtitles.setLook(checked(Object.fromEntries(KEYS.map((k, i) => [k, n[i]]))));
    };
    ipcMain.on('subtitles-look', heard);
    win.on('closed', () => {
      ipcMain.off('subtitles-look', heard);
      done(now);
    });
    void win.loadURL('app://subtitles/menu.html?' + ask);
  });
}

/** The translator's files, beside the app, and the languages that were downloaded. */
export function translatorFile(dir: string, models: string, path: string): Response {
  const name = path.slice(1);
  const pair = /^([a-z]{4})\.gz$/.exec(name)?.[1];
  const file = pair ? join(models, fileOf(pair)) : join(dir, name);
  if (!/^[a-z-]+\.[a-z]+$/.test(name) || !existsSync(file)) return new Response(null, { status: 404 });
  const type = name.endsWith('.html') ? 'text/html; charset=utf-8' : name.endsWith('.js') ? 'text/javascript' : name.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream';
  return new Response(readFileSync(file), { headers: { 'Content-Type': type } });
}
