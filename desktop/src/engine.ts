/**
 * What the phone's native module does, for Windows: installed games, import of
 * archives and patches, saves, covers and the start of the game. No Electron
 * here, so that the tests can run it anywhere.
 */
import { createHash, randomUUID } from 'node:crypto';
import {
  copyFileSync,
  cpSync,
  createWriteStream,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  statSync,
  utimesSync,
  writeFileSync,
} from 'node:fs';
import { rename } from 'node:fs/promises';
import { basename, dirname, extname, join, relative, resolve } from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import type { ReadableStream as WebStream } from 'node:stream/web';
import { Worker } from 'node:worker_threads';

import { AdaptivePatch, dataPrefix, PatchStop } from './adaptive-patch';
import {
  archiveType,
  classify,
  CodedError,
  emptyDir,
  guessAuthor,
  guessLanguage,
  innerArchives,
  isRomPatch,
  patchRoot,
  romSystem,
  SevenZip,
} from './archives';
import { child, fingerprint, fingerprintStamp } from './fingerprint';
import { collect, isSaveName, Saves, sha256 } from './saves';
import { type Disk, needsSpare, setSpare, SPARE_SOUND } from '../../src/lib/spare-sound/core';

export type Paths = {
  /** Games, saves, covers: %LOCALAPPDATA%\Retrodex, on a Mac Library/Application Support/Retrodex. */
  data: string;
  /** mkxp-z.exe, its DLLs and stdlib; on a Mac a program of its own, Retrodex.app. */
  engine: string;
  sevenZip: string;
  /** Folders where Game.exe keeps saves: "Saved Games" and %APPDATA%. */
  outside: string[];
  /** Another spare sound bank or another address (tests). */
  sound?: Partial<typeof SPARE_SOUND>;
};

export type Host = {
  emit(event: string, value: unknown): void;
  pickFiles(options: { title?: string; folder?: boolean; many?: boolean; extensions?: string[] }): Promise<string[]>;
  /** Free space for the game's window, in the engine's units: pixels, on a Mac points. */
  screen(): { width: number; height: number };
  /** The game's window is open. */
  gameStarted(): void;
  gameEnded(): void;
};

const MAC = process.platform === 'darwin';

type Meta = Record<string, string | number | boolean | undefined>;
type Prepared = { path: string; inner: string | null; dir: string };
type Picked = { uri: string; name: string; size: number };

/** First enlarged by whole pixels, then smoothed to the window: sharp at any size. */
const SCREEN = {
  winResizable: true,
  fixedAspectRatio: true,
  integerScalingActive: true,
  integerScalingLastMile: true,
  smoothScaling: 1,
};

const ART = ['custom', 'hero', 'grid'] as const;
const IMAGES = ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'];

export class Engine {
  private prepared = new Map<string, Prepared>();
  private prints = new Map<string, [string, string]>();
  private preload = '';
  private running: { path: string; process: Worker } | null = null;
  private watching: ReturnType<typeof setInterval> | null = null;
  readonly gamesDir: string;
  private readonly sound: typeof SPARE_SOUND;

  constructor(
    private paths: Paths,
    private host: Host
  ) {
    this.gamesDir = join(paths.data, 'games');
    mkdirSync(this.gamesDir, { recursive: true });
    this.sound = { ...SPARE_SOUND, ...paths.sound };
    // Left by an import that did not finish.
    rmSync(this.temp(), { recursive: true, force: true });
  }

  private temp = (...p: string[]) => join(this.paths.data, 'temp', ...p);
  private saveDir = (game: string) => join(this.paths.data, 'saves', basename(game));
  private backupsDir = (game: string) => join(this.paths.data, 'save-backups', basename(game));
  private artDir = (game: string) => join(this.paths.data, 'art', basename(game));
  private reportsDir = () => join(this.paths.data, 'reports');

  /** Refuses anything that is not one of the installed games. */
  private game(path: string): string {
    const full = resolve(path);
    if (dirname(full) !== resolve(this.gamesDir) || !existsSync(join(full, 'Game.ini'))) throw new Error('Not a game: ' + path);
    return full;
  }

  // ---------- library ----------

  /** The program that plays the games, and Ruby's own files. */
  private program(): { exe: string; ruby: string } {
    if (!MAC) return { exe: join(this.paths.engine, 'mkxp-z.exe'), ruby: join(this.paths.engine, 'stdlib') };
    const inside = join(this.paths.engine, 'Retrodex.app', 'Contents');
    // The engine finds the library by itself, not the folder with rbconfig.rb.
    const lib = join(inside, 'Resources', 'Ruby', '3.1.0');
    const arch = existsSync(lib) ? readdirSync(lib).find((d) => existsSync(join(lib, d, 'rbconfig.rb'))) : undefined;
    return { exe: join(inside, 'MacOS', 'Retrodex'), ruby: join(lib, arch ?? '') };
  }

  isEngineInstalled = () => existsSync(this.program().exe);

  engineTag(): string | null {
    try {
      return `engine-${MAC ? 'mac' : 'windows'}-` + readFileSync(join(this.paths.engine, 'engine-commit.txt'), 'utf8').slice(0, 7);
    } catch {
      return null;
    }
  }

  listGames() {
    return readdirSync(this.gamesDir, { withFileTypes: true })
      .filter((d) => d.isDirectory() && existsSync(join(this.gamesDir, d.name, 'Game.ini')))
      .map((d) => d.name)
      .sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()))
      .map((folder) => {
        const path = join(this.gamesDir, folder);
        const meta = this.meta(path);
        const art = this.artInfo(path);
        const optional: Record<string, string | undefined> = {
          cover: this.findCover(path),
          customArt: this.artFile(path, 'custom'),
          heroArt: this.artFile(path, 'hero'),
          gridArt: this.artFile(path, 'grid'),
          heroCredit: art.heroCredit,
          gridCredit: art.gridCredit,
          patchLanguage: meta.patchLanguage as string | undefined,
          patchAuthor: meta.patchAuthor as string | undefined,
        };
        return {
          folder,
          path,
          title: (meta.title as string) || this.iniTitle(path) || folder,
          system: 'rgss',
          ...Object.fromEntries(Object.entries(optional).filter(([, v]) => v)),
        };
      });
  }

  private iniTitle(game: string): string | null {
    try {
      const raw = readFileSync(join(game, 'Game.ini'));
      let text = raw.toString('utf8');
      if (text.includes('\uFFFD')) text = new TextDecoder('windows-1252').decode(raw);
      return /^\uFEFF?\s*title\s*=\s*(.+?)\s*$/im.exec(text)?.[1] ?? null;
    } catch {
      return null;
    }
  }

  private meta(game: string): Meta {
    try {
      return JSON.parse(readFileSync(join(game, 'retrodex.json'), 'utf8')) as Meta;
    } catch {
      return {};
    }
  }

  private writeMeta(game: string, change: Meta): void {
    // JSON leaves out what is undefined.
    writeFileSync(join(game, 'retrodex.json'), JSON.stringify({ ...this.meta(game), ...change }, null, 2));
  }

  async renameGame(path: string, title: string): Promise<void> {
    const clean = title.trim().slice(0, 80);
    this.writeMeta(this.game(path), clean ? { title: clean, renamed: true } : { title: undefined, renamed: undefined });
  }

  async setPatchInfo(path: string, patchName: string, language: string | null, author: string | null): Promise<void> {
    this.writeMeta(this.game(path), {
      patchName,
      patchLanguage: language ?? undefined,
      patchAuthor: author ?? undefined,
    });
  }

  async deleteGame(path: string): Promise<void> {
    const game = this.game(path);
    if (this.running?.path === game) throw new Error('The game is open');
    // The game first: if a file is in use the saves stay.
    rmSync(game, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
    for (const dir of [this.saveDir(game), this.artDir(game), this.backupsDir(game)])
      rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  }

  // ---------- import ----------

  async pickZip(): Promise<Picked | null> {
    const [path] = await this.host.pickFiles({});
    return path ? this.picked(path) : null;
  }

  picked = (path: string): Picked => ({ uri: path, name: basename(path), size: statSync(path).size });

  private progress(uri: string, phase?: string) {
    const total = statSync(uri).size;
    return (part: number) =>
      this.host.emit('onExtractProgress', { path: uri, ...(phase && { phase }), done: total * part, total });
  }

  private zip = () => new SevenZip(this.paths.sevenZip);
  private source = (uri: string) => this.prepared.get(uri)?.path ?? uri;

  /** An archive that only holds archives: opens it to the one that is needed. */
  async prepareZip(uri: string, _size: number, want: 'game' | 'patch') {
    this.releaseZip(uri);
    const dir = this.temp(randomUUID());
    let path = uri;
    let inner: string | null = null;
    try {
      for (let level = 0; level < 3 && archiveType(path); level++) {
        const entries = await this.zip().list(path);
        if (classify(entries.map((e) => e.name)) !== 'files') break;
        const candidates = innerArchives(entries);
        if (!candidates) break;
        let best: string | null = null;
        for (const c of candidates) {
          const out = join(dir, `${level}-${candidates.indexOf(c)}`);
          await this.zip().extract(path, out, this.progress(uri, 'unpack'), [c.name]);
          const file = join(out, ...c.name.split('/'));
          if (candidates.length === 1) best = file;
          else {
            const k = classify((await this.zip().list(file)).map((e) => e.name));
            if (want === 'patch' ? k !== 'game' && k !== 'mvmz' : k === 'game') best = file;
            else if (c === candidates[0]) continue;
            else rmSync(out, { recursive: true, force: true });
          }
          if (best) break;
        }
        path = best ?? join(dir, `${level}-0`, ...candidates[0].name.split('/'));
        inner = basename(path);
      }
      if (inner) this.prepared.set(uri, { path, inner, dir });
      return { inner, size: statSync(path).size, copied: false };
    } catch (e) {
      rmSync(dir, { recursive: true, force: true });
      throw e;
    }
  }

  releaseZip(uri: string): void {
    const p = this.prepared.get(uri);
    if (p) rmSync(p.dir, { recursive: true, force: true });
    this.prepared.delete(uri);
  }

  async inspectZip(uri: string, name: string) {
    const path = this.source(uri);
    const inner = this.prepared.get(uri)?.inner ?? null;
    if (!archiveType(path)) {
      const shown = inner ?? name;
      const kind = romSystem(shown) ? 'rom' : isRomPatch(shown) ? 'rompatch' : 'files';
      return { kind, system: romSystem(shown) ?? undefined, files: 1, bytes: 0, inner };
    }
    const entries = await this.zip().list(path);
    const names = entries.map((e) => e.name);
    return {
      kind: classify(names),
      files: entries.length,
      bytes: entries.reduce((n, e) => n + e.size, 0),
      language: guessLanguage([name, inner].filter(Boolean).join(' '), names),
      author: (inner && guessAuthor(inner)) || guessAuthor(name),
      inner,
    };
  }

  async importZip(uri: string, pickedName: string): Promise<string> {
    const path = this.source(uri);
    const name = this.prepared.get(uri)?.inner ?? pickedName;
    if (!archiveType(path)) throw new CodedError('ERR_NOT_A_GAME', 'Not an archive: ' + name);
    // Same disk as the games: at the end one rename, never half a game in the Library.
    const work = this.temp(randomUUID());
    try {
      await this.zip().extract(path, work, this.progress(uri));
      const found = findGame(work);
      if (!found) throw new CodedError('ERR_NOT_A_GAME', 'Game.ini not found in the archive');
      const base = name.replace(/\.[^.]*$/, '').replace(/[^A-Za-z0-9 ._-]/g, '_').replace(/[ .]+$/, '').trim() || 'game';
      const dest = this.freeFolder(base);
      turnUpdaterOff(found);
      await move(found, dest);
      this.writeMeta(dest, { source: name, importedAt: Date.now() });
      return dest;
    } finally {
      rmSync(work, { recursive: true, force: true, maxRetries: 3, retryDelay: 200 });
    }
  }

  private freeFolder(base: string): string {
    // Windows keeps these names for itself.
    if (/^(con|prn|aux|nul|com\d|lpt\d)$/i.test(base)) base += '_';
    let dest = join(this.gamesDir, base);
    // Not only the game's folder: saves of a deleted game must never meet a new one.
    for (let n = 2; existsSync(dest) || existsSync(this.saveDir(dest)); n++) dest = join(this.gamesDir, `${base} ${n}`);
    return dest;
  }

  async applyPatch(uri: string, pickedName: string, _size: number, gamePath: string): Promise<number> {
    const game = this.game(gamePath);
    const path = this.source(uri);
    const name = this.prepared.get(uri)?.inner ?? pickedName;
    if (!archiveType(path)) throw new CodedError('ERR_PATCH_DATA', 'Not an archive: ' + name);
    const names = (await this.zip().list(path)).map((e) => e.name);
    const adaptive = dataPrefix(names);
    if (adaptive === null && classify(names) === 'installer')
      throw new CodedError('ERR_PATCH_INSTALLER', 'The patch is a Windows installer');
    const work = this.temp(randomUUID());
    const report = this.progress(uri);
    try {
      await this.zip().extract(path, work, (p) => report(p / 2));
      let written = 0;
      let notes: Meta = {};
      if (adaptive !== null) {
        const steps = ['scripts', 'messages', 'maps', 'pictures', 'writing'];
        try {
          const r = new AdaptivePatch(game, join(work, ...adaptive.split('/')), (step) => {
            const i = steps.indexOf(step);
            if (i >= 0) report(0.5 + (0.5 * (i + 1)) / (steps.length + 1));
          }).install();
          written = r.filesChanged;
          notes = { patchUnknownSentences: r.unknownSentences, patchNotes: r.notes };
        } catch (e) {
          if (e instanceof PatchStop) throw new CodedError(e.code, e.message);
          throw e;
        }
      } else {
        const root = join(work, ...patchRoot(names, game).split('/'));
        const files = readdirSync(root, { recursive: true, withFileTypes: true }).filter((f) => f.isFile());
        const now = new Date();
        for (const f of files) {
          const from = join(f.parentPath, f.name);
          const rel = relative(root, from).split(/[\\/]/).join('/');
          // Whatever the letter case, the file of the game is replaced.
          const folder = dirname(rel) === '.' ? game : (child(game, dirname(rel)) ?? join(game, dirname(rel)));
          mkdirSync(folder, { recursive: true });
          const to = child(folder, f.name) ?? join(folder, f.name);
          copyFileSync(from, to);
          utimesSync(to, now, now);
          if (++written % 50 === 0) report(0.5 + (0.5 * written) / files.length);
        }
      }
      turnUpdaterOff(game);
      this.writeMeta(game, {
        patchName: name,
        patchFiles: written,
        patchedAt: Date.now(),
        patchLanguage: guessLanguage(`${pickedName} ${name}`, names) ?? undefined,
        patchAuthor: guessAuthor(name) ?? guessAuthor(pickedName) ?? undefined,
        ...notes,
      });
      report(1);
      return written;
    } finally {
      rmSync(work, { recursive: true, force: true, maxRetries: 3, retryDelay: 200 });
    }
  }

  // ---------- saves ----------

  private saves(path: string): Saves {
    const game = this.game(path);
    const meta = this.meta(game);
    const at = Math.max(Number(meta.importedAt) || 0, Number(meta.patchedAt) || 0);
    return new Saves(game, this.saveDir(game), this.backupsDir(game), at);
  }

  async gameInfo(path: string) {
    const game = this.game(path);
    const meta = this.meta(game);
    const stamp = fingerprintStamp(game);
    if (this.prints.get(game)?.[0] !== stamp) this.prints.set(game, [stamp, fingerprint(game)]);
    return {
      fp: this.prints.get(game)![1],
      system: 'rgss',
      iniTitle: this.iniTitle(game),
      source: meta.source ?? null,
      patchName: meta.patchName ?? null,
      patchLanguage: meta.patchLanguage ?? null,
      romCode: null,
      romTitle: null,
    };
  }

  async listSaves(path: string) {
    return [...this.saves(path).list()].map(([name, file]) => {
      const data = readFileSync(file);
      return { name, size: data.length, mtime: Math.floor(statSync(file).mtimeMs), sha: sha256(data) };
    });
  }

  async readSave(path: string, name: string): Promise<string> {
    const file = this.saves(path).list().get(name);
    if (!file) throw new Error('Save not found: ' + name);
    return readFileSync(file).toString('base64');
  }

  async replaceSaves(path: string, files: { name: string; sha: string; data: string }[]): Promise<void> {
    const content = new Map<string, Buffer>();
    for (const f of files) {
      const data = Buffer.from(f.data, 'base64');
      if (sha256(data) !== f.sha) throw new Error('Damaged download: ' + f.name);
      content.set(f.name, data);
    }
    this.saves(path).replace(content);
  }

  /** While a game runs, "onSavesChanged" when it has finished writing a save. */
  watchSaves(path: string): void {
    if (this.watching) clearInterval(this.watching);
    this.watching = null;
    if (!path) return;
    const saves = this.saves(path);
    let sent = saves.stamp();
    let last = sent;
    this.watching = setInterval(() => {
      try {
        const now = saves.stamp();
        if (now !== sent && now === last) {
          sent = now;
          this.host.emit('onSavesChanged', { path });
        }
        last = now;
      } catch {
        // A file being replaced right now: look again at the next turn.
      }
    }, 3000);
    this.watching.unref?.();
  }

  async exportSaves(path: string) {
    const saves = this.saves(path).list();
    const [folder] = await this.host.pickFiles({ folder: true });
    if (!folder) return null;
    for (const [name, file] of saves) copyFileSync(file, join(folder, name));
    return { exported: [...saves.keys()] };
  }

  async importSaves(path: string) {
    const game = this.game(path);
    const files = await this.host.pickFiles({ many: true, extensions: ['rxdata', 'rvdata', 'rvdata2'] });
    if (!files.length) return null;
    const good = files.filter((f) => isSaveName(f) && statSync(f).size > 0);
    this.copyInto(game, good);
    return { imported: good.map((f) => basename(f)), skipped: files.filter((f) => !good.includes(f)).map((f) => basename(f)) };
  }

  /** Adds saves to a game, keeping a copy of the ones it had. */
  private copyInto(game: string, files: string[]): void {
    if (!files.length) return;
    const saves = this.saves(game);
    const all = new Map([...saves.list()].map(([name, file]) => [name, readFileSync(file)]));
    for (const f of files) all.set(basename(f), readFileSync(f));
    saves.replace(all);
  }

  // ---------- saves made with Game.exe ----------

  private findOutside(game: string): string[] {
    const title = this.iniTitle(game)?.toLowerCase();
    if (!title) return [];
    const found = new Map<string, string>();
    // Windows does not allow some characters in a folder's name: games replace or drop them.
    const plain = (s: string) => s.toLowerCase().replace(/[\\/:*?"<>|_\s]/g, '');
    for (const root of this.paths.outside) {
      if (!existsSync(root)) continue;
      for (const e of readdirSync(root, { withFileTypes: true }))
        if (e.isDirectory() && plain(e.name) === plain(title)) collect(join(root, e.name), found, 0, 2);
    }
    return [...found.values()];
  }

  async outsideSaves(path: string): Promise<{ savedAt: number } | null> {
    const game = this.game(path);
    if (this.meta(game).outside || this.saves(game).list().size) return null;
    const files = this.findOutside(game);
    return files.length ? { savedAt: Math.max(...files.map((f) => Math.floor(statSync(f).mtimeMs))) } : null;
  }

  async takeOutsideSaves(path: string): Promise<void> {
    const game = this.game(path);
    this.copyInto(game, this.findOutside(game));
    this.writeMeta(game, { outside: 'taken' });
  }

  async ignoreOutsideSaves(path: string): Promise<void> {
    this.writeMeta(this.game(path), { outside: 'ignored' });
  }

  // ---------- covers ----------

  private artFile(game: string, kind: string): string | undefined {
    try {
      return readdirSync(this.artDir(game))
        .filter((f) => f.startsWith(kind + '-') && !f.endsWith('.part'))
        .sort()
        .map((f) => join(this.artDir(game), f))
        .pop();
    } catch {
      return undefined;
    }
  }

  private artInfo(game: string): Record<string, string> {
    try {
      return JSON.parse(readFileSync(join(this.artDir(game), 'art.json'), 'utf8')) as Record<string, string>;
    } catch {
      return {};
    }
  }

  private findCover(game: string): string | undefined {
    const titles = child(game, 'Graphics/Titles');
    if (!titles || !statSync(titles).isDirectory()) return undefined;
    const images = readdirSync(titles)
      .filter((f) => ['.png', '.jpg', '.jpeg', '.bmp'].includes(extname(f).toLowerCase()))
      .map((f) => ({ path: join(titles, f), name: basename(f, extname(f)).toLowerCase(), size: statSync(join(titles, f)).size }));
    const largest = (list: typeof images) => [...list].sort((a, b) => b.size - a.size)[0];
    const art = ['poster', 'cover', 'keyart', 'key_art', 'artwork'];
    return (
      art.map((a) => images.find((i) => i.name === a)).find(Boolean) ??
      images.find((i) => i.name === 'title') ??
      largest(images.filter((i) => i.name.includes('title'))) ??
      largest(images)
    )?.path;
  }

  private storeArt(game: string, kind: string, ext: string, credit: string | null, data: Buffer): string {
    if (!data.length) throw new Error('Empty image');
    const dir = this.artDir(game);
    mkdirSync(dir, { recursive: true });
    const old = readdirSync(dir).filter((f) => f.startsWith(kind + '-'));
    const dest = join(dir, `${kind}-${Date.now()}.${IMAGES.includes(ext) ? ext : 'png'}`);
    writeFileSync(dest + '.part', data);
    renameSync(dest + '.part', dest);
    for (const f of old) if (join(dir, f) !== dest) rmSync(join(dir, f), { force: true });
    writeFileSync(join(dir, 'art.json'), JSON.stringify({ ...this.artInfo(game), [`${kind}Credit`]: credit ?? undefined }));
    return dest;
  }

  async downloadArt(path: string, kind: string, url: string, credit: string | null): Promise<string> {
    const game = this.game(path);
    if (kind !== 'hero' && kind !== 'grid') throw new Error('Unknown art kind: ' + kind);
    if (!url.startsWith('https://')) throw new Error('Only https images');
    const res = await fetch(url, { headers: { 'User-Agent': 'Retrodex' }, signal: AbortSignal.timeout(30_000) });
    if (!res.ok) throw new Error('HTTP ' + res.status);
    const ext = extname(new URL(url).pathname).slice(1).toLowerCase();
    return this.storeArt(game, kind, ext, credit, Buffer.from(await res.arrayBuffer()));
  }

  async pickCover(path: string): Promise<string | null> {
    const game = this.game(path);
    const [file] = await this.host.pickFiles({ extensions: IMAGES });
    return file ? this.storeArt(game, 'custom', extname(file).slice(1).toLowerCase(), null, readFileSync(file)) : null;
  }

  async clearArt(path: string, kind: string): Promise<void> {
    const dir = this.artDir(this.game(path));
    if (kind === 'all') rmSync(dir, { recursive: true, force: true });
    else if (existsSync(dir) && (ART as readonly string[]).includes(kind))
      for (const f of readdirSync(dir)) if (f.startsWith(kind + '-')) rmSync(join(dir, f), { force: true });
  }

  /** The only files the app's page may show. */
  isPicture(path: string): boolean {
    const full = resolve(path);
    const inside = [this.gamesDir, join(this.paths.data, 'art')].some((d) => {
      const rel = relative(resolve(d), full);
      return !!rel && !rel.startsWith('..') && resolve(d, rel) === full;
    });
    return inside && IMAGES.includes(extname(full).slice(1).toLowerCase());
  }

  // ---------- spare sound bank (src/lib/spare-sound) ----------

  private soundFile = () => join(this.paths.data, 'soundfont', SPARE_SOUND.file);

  hasSpareSound(): boolean {
    const file = this.soundFile();
    return existsSync(file) && statSync(file).size === this.sound.size;
  }

  needsSpareSound(path: string): boolean {
    return needsSpare(disk, this.game(path));
  }

  /** Written under another name until it is complete and checked. */
  async getSpareSound(): Promise<void> {
    if (this.hasSpareSound()) return;
    const file = this.soundFile();
    const part = file + '.part';
    const max = this.sound.size;
    mkdirSync(dirname(file), { recursive: true });
    try {
      const res = await fetch(this.sound.url, {
        headers: { 'User-Agent': 'Retrodex' },
        signal: AbortSignal.timeout(20 * 60_000),
      });
      if (!res.ok || !res.body) throw new Error('HTTP ' + res.status);
      const hash = createHash('sha256');
      await pipeline(
        Readable.fromWeb(res.body as WebStream),
        async function* (chunks: AsyncIterable<Uint8Array>) {
          let size = 0;
          for await (const c of chunks) {
            if ((size += c.length) > max) throw new Error('Wrong file');
            hash.update(c);
            yield c;
          }
        },
        createWriteStream(part)
      );
      if (hash.digest('hex') !== this.sound.sha256) throw new Error('Wrong file');
      await move(part, file);
    } finally {
      rmSync(part, { force: true });
    }
  }

  // ---------- play ----------

  setPreload(source: string): void {
    this.preload = source;
  }

  isRunning = () => !!this.running;

  launchGame(path: string): void {
    const game = this.game(path);
    if (this.running) throw new Error(ALREADY_OPEN[/^\$RETRODEX_LANG = '(\w+)'/.exec(this.preload)?.[1] ?? ''] ?? ALREADY_OPEN.en);
    const saves = this.saveDir(game);
    mkdirSync(saves, { recursive: true });
    const { exe, ruby } = this.program();
    const { width, height } = this.host.screen();
    const preload = join(this.paths.data, 'retrodex-preload.rb');
    writeFileSync(preload, `$RETRODEX_DESKTOP = true\n$RETRODEX_SCREEN = [${width}, ${height}]\n${this.preload}`);
    // Read by the engine after the game's own settings; the player may change it.
    const conf = join(saves, 'mkxp.json');
    if (!existsSync(conf)) writeFileSync(conf, JSON.stringify(SCREEN, null, 2));
    try {
      setSpare(disk, saves, needsSpare(disk, game) ? this.soundFile() : null);
    } catch {
      // Silent music, as without the bank.
    }

    // In a thread of its own: an antivirus that checks a new program holds
    // whoever starts it, even for half a minute, and the app would freeze.
    const p = new Worker(STARTER, {
      eval: true,
      workerData: {
        exe,
        cwd: this.paths.engine,
        env: {
          ...process.env,
          // Ruby reads the encoding of the game's files from here; a Mac app has none set.
          ...(MAC && { LC_ALL: 'en_US.UTF-8' }),
          RETRODEX_GAME_DIR: game,
          RETRODEX_SAVE_DIR: saves,
          RETRODEX_PRELOAD: preload,
          RETRODEX_RUBYLIB: ruby,
        },
      },
    });
    this.running = { path: game, process: p };
    let log = '';
    let open = false;
    // The last game's log, to look at when something goes wrong.
    const file = createWriteStream(join(this.paths.data, 'engine.log')).on('error', () => {});
    const keep = (d: string) => {
      log = (log + d).slice(-60_000);
      file.write(d);
      // Only now the game has its window: earlier, Windows would bring another
      // program to the front and could open the game behind it.
      if (!open && log.includes('[Retrodex] preload active')) {
        open = true;
        this.host.gameStarted();
        this.host.emit('onGameOpened', { path: game });
      }
    };
    const end = (code: number | null, error?: Error) => {
      if (this.running?.process !== p) return;
      this.running = null;
      file.end(`\n[app] closed: ${error?.message ?? code}\n`);
      // The engine's own words (engine/windows/patches/0203).
      const reason = error?.message ?? (open ? undefined : /\[Retrodex\] cannot start: ([^\r\n]*)/.exec(log)?.[1].trim());
      if (error || code || reason) this.reportCrash(game, code, reason ? new Error(reason) : undefined, log);
      this.host.gameEnded();
      this.host.emit('onGameEnded', reason ? { path: game, reason } : { path: game });
    };
    p.on('message', (m: { text?: string; error?: string; code?: number | null }) => {
      if (m.text !== undefined) keep(m.text);
      else end(m.code ?? null, m.error ? new Error(m.error) : undefined);
    });
    p.on('error', (e) => end(null, e as Error));
  }

  /** "Players online": here the app's page stays open during a game and does the counting. */
  setOnlineSession(): void {}

  // ---------- error reports ----------

  private reportCrash(game: string, code: number | null, error: Error | undefined, log: string): void {
    const tail = log
      .split('\n')
      .filter((l) => !l.includes('warning:') && !l.includes('bLocation'))
      .join('\n')
      .slice(-8000);
    this.saveErrorReport(
      JSON.stringify({
        kind: 'native',
        message: `${MAC ? 'Mac' : 'Windows'}: ${error ? error.message : `engine closed with code ${code}`}`,
        game_path: game.replaceAll('\\', '/'),
        log_tail: tail,
      })
    );
  }

  saveErrorReport(json: string): void {
    const dir = this.reportsDir();
    mkdirSync(dir, { recursive: true });
    const report = { occurred_at: new Date().toISOString(), ...(JSON.parse(json) as object) };
    writeFileSync(join(dir, `${Date.now()}-${randomUUID().slice(0, 8)}.json`), JSON.stringify(report));
    const all = readdirSync(dir).sort();
    for (const f of all.slice(0, Math.max(0, all.length - 20))) rmSync(join(dir, f), { force: true });
  }

  listErrorReports(): { id: string; json: string }[] {
    if (!existsSync(this.reportsDir())) return [];
    return readdirSync(this.reportsDir())
      .filter((f) => f.endsWith('.json'))
      .sort()
      .map((f) => ({ id: f.slice(0, -5), json: readFileSync(join(this.reportsDir(), f), 'utf8') }));
  }

  deleteErrorReport(id: string): void {
    if (/^[\w-]+$/.test(id)) rmSync(join(this.reportsDir(), id + '.json'), { force: true });
  }
}

const disk: Disk = {
  list: (dir) =>
    existsSync(dir) ? readdirSync(dir, { withFileTypes: true }).map((e) => e.name + (e.isDirectory() ? '/' : '')) : [],
  read: (file) => (existsSync(file) ? readFileSync(file, 'utf8') : null),
  write: (file, text) => writeFileSync(file, text),
};

/** Starts the game and passes on what it writes and how it ends. */
const STARTER = `
const { parentPort, workerData: d } = require('node:worker_threads');
const send = (m) => parentPort.postMessage(m);
const p = require('node:child_process').spawn(d.exe, [], { cwd: d.cwd, env: d.env, stdio: ['ignore', 'pipe', 'pipe'] });
for (const s of [p.stdout, p.stderr]) s?.setEncoding('utf8').on('data', (text) => send({ text }));
p.on('error', (e) => send({ error: e.message })).on('close', (code) => send({ code }));
`;

const ALREADY_OPEN: Record<string, string> = {
  it: 'Un gioco è già aperto. Chiudilo per aprirne un altro.',
  en: 'A game is already open. Close it to open another one.',
  es: 'Ya hay un juego abierto. Ciérralo para abrir otro.',
  fr: 'Un jeu est déjà ouvert. Ferme-le pour en ouvrir un autre.',
};

/** The folder with Game.ini: this one or a subfolder (at most 3 levels). */
function findGame(dir: string, depth = 0): string | null {
  const names = readdirSync(dir, { withFileTypes: true });
  if (names.some((n) => n.isFile() && n.name.toLowerCase() === 'game.ini')) return dir;
  if (depth >= 3) return null;
  for (const n of names.filter((x) => x.isDirectory()).sort((a, b) => (a.name < b.name ? -1 : 1))) {
    const hit = findGame(join(dir, n.name), depth + 1);
    if (hit) return hit;
  }
  return null;
}

/** The antivirus may still be reading the new files: try again for a while, then copy. */
async function move(from: string, to: string): Promise<void> {
  for (let i = 0; i < 20; i++) {
    try {
      return await rename(from, to);
    } catch (e) {
      if (!['EPERM', 'EACCES', 'EBUSY'].includes((e as NodeJS.ErrnoException).code ?? '')) throw e;
      await new Promise((r) => setTimeout(r, 250));
    }
  }
  cpSync(from, to, { recursive: true, preserveTimestamps: true });
}

/** The plugin updater of some games would download files over the patched ones. */
function turnUpdaterOff(game: string): void {
  const look = (dir: string, depth: number) => {
    for (const e of readdirSync(dir, { withFileTypes: true })) {
      const path = join(dir, e.name);
      if (e.isDirectory()) {
        if (depth < 2) look(path, depth + 1);
      } else if (/^pu_config(\.|$)/i.test(e.name) && statSync(path).size < 256 * 1024) {
        const text = readFileSync(path, 'utf8');
        const fixed = text
          .replace(/^(\s*VERSION_PASTEBIN\s*=).*$/gm, '$1')
          .replace(/^(\s*FORCE_VERSION_CHECK\s*=).*$/gm, '$1false');
        if (fixed !== text) writeFileSync(path, fixed);
      }
    }
  };
  look(game, 0);
}
