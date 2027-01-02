/**
 * What the phone's native module does, for Windows: installed games, import of
 * archives and patches, saves, covers and the start of the game. No Electron
 * here, so that the tests can run it anywhere.
 */
import { createHash, randomUUID } from 'node:crypto';
import {
  copyFileSync,
  createReadStream,
  createWriteStream,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  statSync,
  utimesSync,
  writeFileSync,
} from 'node:fs';
import { copyFile, cp, open, rename } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, dirname, extname, join, relative, resolve, sep } from 'node:path';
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
  type Entry,
  guessAuthor,
  guessLanguage,
  innerArchives,
  ownPatchFolder,
  patchRoot,
  SevenZip,
} from './archives';
import { discard, remove, unlock } from './clear';
import { child, fingerprint, fingerprintStamp } from './fingerprint';
import { isPaper, MAX_PAPER, MAX_PAPERS, paperLines, romVersions, rpgFacts } from './version-facts';
import {
  isCartridgeSave,
  isEncrypted,
  isJunk,
  isRomPatch,
  isSystem,
  MAX_SAVE,
  patchEntry,
  patchError,
  patchFormat,
  plainSave,
  readSave,
  romCrc,
  romEntry,
  romHeader,
  romSystem,
  SAVE_FILE,
  romLanguage,
  romTitle,
  titleFromName,
  writeNdsIcon,
} from './handheld';
import { adoptNames, gameIni } from './names';
import { findCartridge, findRpg, placeOf, type Root } from './outside';
import { isSaveName, Saves, sha256, writeWhole } from './saves';
import { hasVoidArchive, openVoidArchive } from './void-archive';
import { parseCheats } from '../../src/lib/cheats/core';
import { type Disk, needsSpare, setSpare, SPARE_SOUND } from '../../src/lib/spare-sound/core';
import { fileOf as modelName, MODELS, urlOf as modelUrl } from '../../src/lib/subtitle-models/core';

export type Paths = {
  /** Games, saves, covers: %LOCALAPPDATA%\Retrodex, on a Mac Library/Application Support/Retrodex. */
  data: string;
  /** mkxp-z.exe, its DLLs and stdlib; on a Mac a program of its own, Retrodex.app. */
  engine: string;
  /** The program for GBA and DS games (engine/handheld); on a Mac inside its own Retrodex.app. */
  handheld: string;
  /** Beside the translator: the names of the creatures, for the subtitles over the DS games. */
  species?: string;
  /** Another program in its place, with its first arguments (tests). */
  player?: string[];
  sevenZip: string;
  /** Where to look for saves made with other programs (outside.ts). */
  search: {
    /** Folders where Game.exe keeps saves by title: "Saved Games" and %APPDATA%. */
    titled: string[];
    /** Folders of the emulators. */
    near: Root[];
    /** The player's own folders. */
    wide: Root[];
    /** The disks. */
    everywhere: Root[];
  };
  /** Another spare sound bank or another address (tests). */
  sound?: Partial<typeof SPARE_SOUND>;
  /** Milliseconds for a game to close when asked (tests). */
  patience?: number;
};

export type Host = {
  emit(event: string, value: unknown): void;
  pickFiles(options: { title?: string; folder?: boolean; many?: boolean; extensions?: string[] }): Promise<string[]>;
  /** Free space for the game's window, in the engine's units: pixels, on a Mac points. */
  screen(): { width: number; height: number };
  /** The game's window is open. */
  gameStarted(): void;
  gameEnded(): void;
  /** Subtitles over a game (subtitles.ts); where they are not, no game has them. */
  subtitles?: { start(from: string, to: string): void; stop(): void; filter(text: string): string };
};

const MAC = process.platform === 'darwin';

type Meta = Record<string, string | number | boolean | undefined | { of: string; lines: string[] }>;
type Prepared = { path: string; inner: string | null; dir: string };
type Picked = { uri: string; name: string; size: number };

/** First enlarged by whole pixels, then smoothed to the window: sharp at any size. */
const SCREEN = {
  winResizable: true,
  fixedAspectRatio: true,
  integerScalingActive: true,
  integerScalingLastMile: true,
  smoothScaling: 1,
  // F1 shows the controls (retrodex-keys-page in the preload), not the engine's own window.
  enableSettings: false,
};

/** The same in a file written before, whatever else the player put in it. */
function withoutSettings(file: string): void {
  try {
    const conf = JSON.parse(readFileSync(file, 'utf8'));
    if (!('enableSettings' in conf)) writeFileSync(file, JSON.stringify({ ...conf, enableSettings: false }, null, 2));
  } catch {
    // Not plain JSON: the player's own.
  }
}

/** The names in modules/retrodex-engine/ios/RetrodexFilter.h. */
const FILTERS = ['none', 'smooth', 'lcd', 'crt'];
/** The player's cheats, in the game's folder: engine/handheld reads it too. */
const CHEATS_FILE = 'cheats.txt';
const ART = ['custom', 'hero', 'grid'] as const;
const IMAGES = ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'];

/** Changes with the game and its patch: what was found for another key is looked for again. */
const versionBase = (meta: Meta) => [meta.importedAt ?? 0, meta.patchedAt ?? 0, meta.patchName ?? ''].join('|');

/** Lines of the patch's own papers, unless they are of an older patch. */
function patchTexts(meta: Meta): string[] | null {
  const kept = meta.versionTexts as { of: string; lines: string[] } | undefined;
  return kept?.of === versionBase(meta) ? kept.lines : null;
}

const versionKey = (meta: Meta) => `${versionBase(meta)}|${patchTexts(meta)?.length ?? '-'}`;

export class Engine {
  private prepared = new Map<string, Prepared>();
  private prints = new Map<string, [string, string]>();
  private preload = '';
  /** What outsideSaves() last found, by game. */
  private outside = new Map<string, string[]>();
  private running: { path: string; stop: Stop; stuck?: boolean; over: Promise<void> } | null = null;
  private lastLog: { game: string; text: string; card: string } | null = null;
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
    discard(this.temp());
  }

  private temp = (...p: string[]) => join(this.paths.data, 'temp', ...p);
  private saveDir = (game: string) => join(this.paths.data, 'saves', basename(game));
  private backupsDir = (game: string) => join(this.paths.data, 'save-backups', basename(game));
  private artDir = (game: string) => join(this.paths.data, 'art', basename(game));
  private reportsDir = () => join(this.paths.data, 'reports');

  /** Refuses anything that is not one of the installed games. */
  private game(path: string): string {
    const full = resolve(path);
    if (dirname(full) !== resolve(this.gamesDir) || !this.isGame(full)) throw new Error('Not a game: ' + path);
    return full;
  }

  private isGame = (path: string) => existsSync(join(path, 'Game.ini')) || !!this.system(path);

  /** "gba", "gb", "gbc" or "nds"; null for an RPG Maker game. */
  private system(path: string): string | null {
    const { system } = this.meta(path);
    return isSystem(system) ? system : null;
  }

  private rom(game: string): string {
    const file = join(game, basename(String(this.meta(game).rom ?? '')));
    if (!existsSync(file) || !statSync(file).isFile()) throw new CodedError('ERR_NO_GAME', 'ROM missing in ' + game);
    return file;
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

  /** The program for GBA and DS games, to be started with these arguments. */
  private emulator(...args: string[]): Program {
    const own = join(this.paths.handheld, ...(MAC ? ['Retrodex.app', 'Contents', 'MacOS', 'Retrodex'] : ['handheld.exe']));
    const [exe, ...first] = this.paths.player ?? [own];
    return { exe, args: [...first, ...args], cwd: dirname(exe), env: process.env };
  }

  emulatorsInstalled = () => existsSync(this.emulator().exe);

  engineTag(): string | null {
    try {
      return `engine-${MAC ? 'mac' : 'windows'}-` + readFileSync(join(this.paths.engine, 'engine-commit.txt'), 'utf8').slice(0, 7);
    } catch {
      return null;
    }
  }

  listGames() {
    return readdirSync(this.gamesDir, { withFileTypes: true })
      .filter((d) => d.isDirectory() && this.isGame(join(this.gamesDir, d.name)))
      .map((d) => d.name)
      .sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()))
      .map((folder) => {
        const path = join(this.gamesDir, folder);
        const meta = this.meta(path);
        const art = this.artInfo(path);
        const system = this.system(path);
        const icon = join(path, 'cover.png');
        const optional: Record<string, string | undefined> = {
          cover: !system ? this.findCover(path) : existsSync(icon) ? icon : undefined,
          customArt: this.artFile(path, 'custom'),
          heroArt: this.artFile(path, 'hero'),
          gridArt: this.artFile(path, 'grid'),
          heroCredit: art.heroCredit,
          gridCredit: art.gridCredit,
          patchLanguage: meta.patchLanguage as string | undefined,
          patchAuthor: meta.patchAuthor as string | undefined,
          versionKey: versionKey(meta),
          versions: meta.versions as string | undefined,
          ...(system && { ...this.romFacts(path, system, meta), cheatsOn: this.cheatsOn(path) }),
        };
        return {
          folder,
          path,
          title: (meta.title as string) || (!system && this.iniTitle(path)) || folder,
          system: system ?? 'rgss',
          ...Object.fromEntries(Object.entries(optional).filter(([, v]) => v)),
        };
      });
  }

  /** What titles.ts names the game from. */
  private romFacts(path: string, system: string, meta: Meta): Record<string, string | undefined> {
    const text = (key: string) => (meta[key] ? String(meta[key]) : undefined);
    let headerCode: string | undefined;
    try {
      headerCode = romHeader(this.rom(path), system)?.code;
    } catch {
      // The ROM is missing or being replaced.
    }
    return {
      headerCode,
      romCrc: text('romCrc'),
      romTitle: text('romTitle'),
      source: text('source'),
      patchName: text('patchName'),
      patchSource: text('patchSource'),
      renamed: meta.renamed ? '1' : undefined,
      described: meta.described ? '1' : undefined,
    };
  }

  /** What versions.ts needs to say which version of the game and of the patch this is. */
  async versionFacts(path: string) {
    const game = this.game(path);
    const meta = this.meta(game);
    const system = this.system(game);
    const text = (key: string) => (meta[key] ? String(meta[key]) : null);
    return {
      system: system ?? 'rgss',
      ...(system ? { code: [], texts: [] } : rpgFacts(game)),
      patchTexts: patchTexts(meta) ?? [],
      rom: system === 'gba' ? romVersions(this.rom(game)) : [],
      iniTitle: system ? null : this.iniTitle(game),
      source: text('source'),
      folder: basename(game),
      patchName: text('patchName'),
      patchSource: text('patchSource'),
      patchLanguage: text('patchLanguage'),
    };
  }

  /** Names in a folder of a game, the size of a file and its bytes, for src/lib/game-language. */
  async gameFiles(what: 'list' | 'size' | 'read', path: string, name: string, at = 0, length = 0): Promise<string[] | number | Uint8Array> {
    const game = this.game(path);
    const full = resolve(game, name);
    if (full !== game && !full.startsWith(game + sep)) throw new Error('Not in the game: ' + name);
    if (what === 'list') return existsSync(full) ? readdirSync(full) : [];
    if (what === 'size') return statSync(full).size;
    const file = await open(full, 'r');
    try {
      const buffer = new Uint8Array(Math.max(0, Math.min(length, (await file.stat()).size - at)));
      const { bytesRead } = await file.read(buffer, 0, buffer.length, at);
      return buffer.subarray(0, bytesRead);
    } finally {
      await file.close();
    }
  }

  /** Keeps what versions.ts found, unless the game changed meanwhile. */
  async keepVersions(path: string, key: string, versions: string): Promise<void> {
    const game = this.game(path);
    if (versionKey(this.meta(game)) === key) this.writeMeta(game, { versions });
  }

  /** The same lines from the readme and changelog of a picked patch. */
  async patchTexts(uri: string): Promise<string[]> {
    const path = this.source(uri);
    if (isFolder(path) || !archiveType(path)) return [];
    const papers = (await this.zip().list(path))
      .filter((e) => !isJunk(e.name) && e.name.split('/').length <= 3 && e.size <= MAX_PAPER && isPaper(basename(e.name)))
      .sort((a, b) => Buffer.compare(Buffer.from(a.name), Buffer.from(b.name)))
      .slice(0, MAX_PAPERS);
    const work = this.temp(randomUUID());
    try {
      const lines: string[] = [];
      for (const [i, e] of papers.entries()) {
        const file = join(work, String(i));
        mkdirSync(work, { recursive: true });
        await this.takeFile(uri, path, e.name, file, () => {});
        lines.push(...paperLines(basename(e.name), readFileSync(file, 'utf8')));
      }
      return lines;
    } finally {
      discard(work);
    }
  }

  /** Called once the patch is in the game. */
  async keepPatchTexts(path: string, lines: string[]): Promise<void> {
    const game = this.game(path);
    this.writeMeta(game, { versionTexts: { of: versionBase(this.meta(game)), lines } });
  }

  /** Keeps the name found by titles.ts, never over the player's, and the language of games added by older versions. */
  async describeRom(path: string, crc: string, title: string): Promise<void> {
    const game = this.game(path);
    const system = this.system(game);
    if (!system) return;
    const language = this.meta(game).patchLanguage || romLanguage(this.rom(game), system) || undefined;
    const meta = this.meta(game);
    // A patch arrived meanwhile: it is another game now.
    if (meta.romCrc !== crc) return;
    this.writeMeta(game, { ...(!meta.renamed && title && { title }), patchLanguage: language, described: true });
  }

  private iniTitle(game: string): string | null {
    try {
      const raw = readFileSync(gameIni(game)!);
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

  /** The player's cheats for a GBA or DS game (src/lib/cheats/core.ts): "" without any. */
  async readCheats(path: string): Promise<string> {
    const file = join(this.game(path), CHEATS_FILE);
    return existsSync(file) ? readFileSync(file, 'utf8') : '';
  }

  /** With [copyFirst] the saves of now become a safety copy before the first cheat goes on: without it nothing changes. */
  async writeCheats(path: string, text: string, copyFirst: boolean): Promise<void> {
    const game = this.game(path);
    if (!this.system(game)) throw new Error('Not a ROM: ' + path);
    if (copyFirst) this.saves(game).snapshot();
    writeWhole(join(game, CHEATS_FILE), Buffer.from(text));
  }

  private cheatsOn(game: string): string | undefined {
    try {
      const on = parseCheats(readFileSync(join(game, CHEATS_FILE), 'utf8')).cheats.filter((c) => c.on).length;
      return on ? String(on) : undefined;
    } catch {
      return undefined;
    }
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
    // The saves become a safety copy: adding the game again offers it.
    try {
      this.saves(game).snapshot();
    } catch {
      // No space left, maybe the reason for deleting: the pictures go first.
      remove(join(game, 'Graphics'));
      this.saves(game).snapshot();
    }
    // The game first: if a file is in use the saves stay.
    remove(game, 5);
    for (const dir of [this.saveDir(game), this.artDir(game)])
      remove(dir, 5);
  }

  // ---------- import ----------

  async pickZip(): Promise<Picked | null> {
    const [path] = await this.host.pickFiles({});
    return path ? this.picked(path) : null;
  }

  /** The file, or the whole folder for an extracted game: the player picks its Game.exe or drops the folder. */
  picked = (path: string): Picked => {
    const inGame = /\.(exe|ini)$/i.test(path) && !!gameIni(dirname(path));
    const uri = isFolder(path) ? (findGame(path) ?? path) : inGame ? dirname(path) : path;
    const size = isFolder(uri) ? filesIn(uri).reduce((n, f) => n + f.size, 0) : statSync(uri).size;
    return { uri, name: basename(uri), size };
  };

  private progress(uri: string, phase?: string) {
    const total = this.picked(uri).size;
    return (part: number) =>
      this.host.emit('onExtractProgress', { path: uri, ...(phase && { phase }), done: total * part, total });
  }

  private zip = () => new SevenZip(this.paths.sevenZip);
  private source = (uri: string) => this.prepared.get(uri)?.path ?? uri;

  /** An archive that only holds archives: opens it to the one that is needed. */
  async prepareZip(uri: string, size: number, want: 'game' | 'patch') {
    this.releaseZip(uri);
    if (isFolder(uri)) {
      if (findGame(uri) !== uri) throw new CodedError('ERR_NOT_A_GAME', 'No game in ' + basename(uri));
      return { inner: null, size, copied: false };
    }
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
            else discard(out);
          }
          if (best) break;
        }
        path = best ?? join(dir, `${level}-0`, ...candidates[0].name.split('/'));
        inner = basename(path);
      }
      if (inner) this.prepared.set(uri, { path, inner, dir });
      return { inner, size: statSync(path).size, copied: false };
    } catch (e) {
      discard(dir);
      throw e;
    }
  }

  releaseZip(uri: string): void {
    const p = this.prepared.get(uri);
    if (p) discard(p.dir);
    this.prepared.delete(uri);
  }

  async inspectZip(uri: string, name: string) {
    const path = this.source(uri);
    const inner = this.prepared.get(uri)?.inner ?? null;
    if (!isFolder(path) && !archiveType(path)) {
      const shown = inner ?? name;
      const system = romSystem(shown) ?? undefined;
      const kind = system ? 'rom' : isRomPatch(shown) || patchFormat(path) ? 'rompatch' : 'files';
      return { kind, system, files: 1, bytes: 0, inner, ...(kind !== 'files' && { title: titleFromName(shown) }) };
    }
    const entries = isFolder(path) ? filesIn(path) : await this.zip().list(path);
    const rom = isFolder(path) ? null : romEntry(entries);
    const found = rom ?? (isFolder(path) ? null : patchEntry(entries));
    if (found)
      return {
        kind: rom ? 'rom' : 'rompatch',
        system: romSystem(found.name) ?? undefined,
        files: entries.length,
        bytes: found.size,
        inner,
        title: titleFromName(found.name),
      };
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
    const folder = isFolder(path);
    const packed = folder || !!archiveType(path);
    const entry = packed && !folder ? romEntry(await this.zip().list(path)) : null;
    if (entry || (!packed && romSystem(name))) return this.importRom(uri, path, entry?.name ?? null, name);
    if (!packed) throw new CodedError('ERR_NOT_A_GAME', 'Not an archive: ' + name);
    // Same disk as the games: at the end one rename, never half a game in the Library.
    const work = this.temp(randomUUID());
    try {
      if (folder) {
        await copyFolder(path, work, filesIn(path), this.progress(uri));
        await unlock(work);
      } else await this.zip().extract(path, work, this.progress(uri));
      const found = findGame(work);
      if (!found) throw new CodedError('ERR_NOT_A_GAME', 'Game.ini not found in the archive');
      const base = (folder ? name : name.replace(/\.[^.]*$/, '')).replace(/[^A-Za-z0-9 ._-]/g, '_').replace(/[ .]+$/, '').trim() || 'game';
      const dest = this.freeFolder(base);
      adoptNames(found);
      turnUpdaterOff(found);
      await move(found, dest);
      this.writeMeta(dest, {
        source: name,
        importedAt: Date.now(),
        from: folder ? path : dirname(uri),
        ...(folder && { fromFolder: true }),
      });
      this.saves(dest).installed();
      return dest;
    } finally {
      discard(work);
    }
  }

  /** One file, from an archive or as it is, copied to `dest`. */
  private async takeFile(uri: string, path: string, entry: string | null, dest: string, report = this.progress(uri)): Promise<void> {
    if (entry === null) {
      const total = statSync(path).size;
      let done = 0;
      await pipeline(
        createReadStream(path, { highWaterMark: 1024 * 1024 }),
        async function* (chunks: AsyncIterable<Buffer>) {
          for await (const c of chunks) {
            report((done += c.length) / total);
            yield c;
          }
        },
        createWriteStream(dest)
      );
      return;
    }
    const out = dest + '.files';
    await this.zip().extract(path, out, report, [entry]);
    // Only this file is there: its name may have changed, Windows does not allow them all.
    const file = readdirSync(out, { recursive: true, withFileTypes: true }).find((f) => f.isFile());
    if (!file) throw new CodedError('ERR_ZIP_INCOMPLETE', 'Not extracted: ' + entry);
    await move(join(file.parentPath, file.name), dest);
    discard(out);
  }

  /** A ROM becomes a game folder of its own. */
  private async importRom(uri: string, path: string, entry: string | null, name: string): Promise<string> {
    const source = basename(entry ?? name);
    const system = romSystem(source)!;
    const title = titleFromName(source);
    const work = this.temp(randomUUID());
    try {
      mkdirSync(work, { recursive: true });
      const rom = join(work, 'game.' + system);
      await this.takeFile(uri, path, entry, rom);
      const header = romHeader(rom, system);
      if (!header) throw new CodedError('ERR_NOT_A_ROM', `${source} is not a valid ${system} ROM`);
      if (system === 'nds') writeNdsIcon(rom, join(work, 'cover.png'));
      this.writeMeta(work, {
        system,
        rom: basename(rom),
        title: romTitle(source, header.code),
        patchLanguage: romLanguage(rom, system) ?? undefined,
        romTitle: header.title,
        romCode: header.code,
        romCrc: await romCrc(rom),
        source,
        importedAt: Date.now(),
        from: dirname(uri),
      });
      const dest = this.freeFolder(title.replace(/[^A-Za-z0-9 ._-]/g, '_').replace(/[ .]+$/, '').trim() || 'game');
      await move(work, dest);
      return dest;
    } finally {
      discard(work);
    }
  }

  /** A ROM hack's patch. One made for another ROM is refused and the game stays as it was. */
  private async applyRomPatch(uri: string, path: string, name: string, pickedName: string, game: string): Promise<number> {
    const system = this.system(game)!;
    const rom = this.rom(game);
    const entry = archiveType(path) ? patchEntry(await this.zip().list(path)) : null;
    if (archiveType(path) && !entry) throw new CodedError('ERR_NOT_A_PATCH', 'No ROM patch in ' + name);
    const work = this.temp(randomUUID());
    try {
      mkdirSync(work, { recursive: true });
      const patch = join(work, 'patch');
      await this.takeFile(uri, path, entry?.name ?? null, patch);
      const format = patchFormat(patch);
      if (!format) throw new CodedError('ERR_NOT_A_PATCH', 'Unknown patch format: ' + name);
      const out = join(work, basename(rom));
      let said = '';
      const code = await new Promise<number | null>((done, fail) =>
        start(
          this.emulator('--patch', rom, patch, out),
          (text) => (said += text),
          (c, e) => (e ? fail(new CodedError('ERR_PATCH_IO', e.message)) : done(c))
        )
      );
      if (code !== 0) {
        const e = patchError(said);
        throw new CodedError(e.code === 'ERR_ROM_WRONG' && isEncrypted(rom, system) ? 'ERR_ROM_ENCRYPTED' : e.code, e.message);
      }
      if (!existsSync(out) || !romHeader(out, system))
        throw new CodedError('ERR_PATCH_DAMAGED', `The patched file is not a ${system} ROM`);
      const crc = await romCrc(out);
      const patchName = basename(entry?.name ?? name);
      await move(out, rom);
      if (system === 'nds') writeNdsIcon(rom, join(game, 'cover.png'));
      this.writeMeta(game, {
        // The hack's name, unless the player already renamed the game.
        ...(!this.meta(game).renamed && { title: titleFromName(patchName) }),
        patchLanguage: romLanguage(rom, system) ?? undefined,
        patchName,
        patchSource: pickedName,
        patchFormat: format,
        romCrc: crc,
        patchedAt: Date.now(),
      });
      return 1;
    } finally {
      discard(work);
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
    if (this.system(game)) return this.applyRomPatch(uri, path, name, pickedName, game);
    if (!archiveType(path)) throw new CodedError('ERR_PATCH_DATA', 'Not an archive: ' + name);
    const giveBack = this.saves(game).protect();
    const names = (await this.zip().list(path)).map((e) => e.name);
    const adaptive = dataPrefix(names);
    if (adaptive === null && classify(names) === 'installer')
      throw new CodedError('ERR_PATCH_INSTALLER', 'The patch is a Windows installer');
    const work = this.temp(randomUUID());
    const report = this.progress(uri);
    try {
      await this.zip().extract(path, work, (p) => report(p / 2));
      // Read-only files of an earlier import or patch.
      await unlock(game);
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
        const own = ownPatchFolder(names);
        const root = join(work, ...(own ?? patchRoot(names, game)).split('/'));
        // Of a translation with its installer, not the installer and its papers.
        const wanted = (path: string) => own === null || /^patch[\\/]/i.test(relative(root, path));
        const files = readdirSync(root, { recursive: true, withFileTypes: true }).filter(
          (f) => f.isFile() && wanted(join(f.parentPath, f.name))
        );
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
      adoptNames(game);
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
      giveBack();
      discard(work);
    }
  }

  /** Takes the files out of an archive only the game's own program reads (Pokémon Void); false when it has none. */
  async openArchive(gamePath: string): Promise<boolean> {
    const game = this.game(gamePath);
    if (this.system(game) || !hasVoidArchive(game)) return false;
    const giveBack = this.saves(game).protect();
    try {
      return await openVoidArchive(game, (done, total) => this.host.emit('onExtractProgress', { path: gamePath, done, total }));
    } finally {
      giveBack();
    }
  }

  // ---------- saves ----------

  private saves(path: string): Saves {
    const game = this.game(path);
    const meta = this.meta(game);
    const at = Math.max(Number(meta.importedAt) || 0, Number(meta.patchedAt) || 0);
    return new Saves(game, this.saveDir(game), this.backupsDir(game), at, !!this.system(game));
  }

  async gameInfo(path: string) {
    const game = this.game(path);
    const meta = this.meta(game);
    const system = this.system(game);
    if (system)
      return {
        fp: meta.romCrc || (await romCrc(this.rom(game))),
        system,
        iniTitle: null,
        source: meta.source || null,
        patchName: meta.patchName || null,
        patchLanguage: meta.patchLanguage || null,
        romCode: meta.romCode || null,
        romTitle: meta.romTitle || null,
      };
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

  /** The safety copies kept on this computer, newest first. */
  async listSaveCopies(path: string) {
    return this.saves(path).copies();
  }

  async restoreSaveCopy(path: string, id: string): Promise<void> {
    this.saves(path).restore(id);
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
    const game = this.game(path);
    const saves = this.saves(game).list();
    const [folder] = await this.host.pickFiles({ folder: true });
    if (!folder) return null;
    const cartridge = this.system(game) && saves.get(SAVE_FILE);
    if (cartridge) {
      // The name other emulators look for next to the ROM.
      const title = String(this.meta(game).title || basename(game));
      const name = (title.replace(/[\\/:*?"<>|]/g, '').trim() || 'game') + '.sav';
      copyFileSync(cartridge, join(folder, name));
      return { exported: [name] };
    }
    for (const [name, file] of saves) copyFileSync(file, join(folder, name));
    return { exported: [...saves.keys()] };
  }

  /** The cartridge save in a picked file, or in an archive: named like one, or the only one that can be. */
  private async cartridgeSaveIn(path: string): Promise<Buffer | null> {
    const { size } = statSync(path);
    if (!size || size > MAX_SAVE) return null;
    if (!archiveType(path)) return readSave(path);
    const out = mkdtempSync(join(tmpdir(), 'retrodex-save-'));
    try {
      const inside = (await this.zip().list(path)).filter((e) => !isJunk(e.name) && e.size > 0 && e.size <= MAX_SAVE);
      if (!inside.length) return null;
      await this.zip().extract(path, out, () => {}, inside.map((e) => e.name));
      const found = readdirSync(out, { recursive: true, withFileTypes: true })
        .filter((f) => f.isFile())
        .map((f) => join(f.parentPath, f.name))
        .flatMap((file) => {
          const save = archiveType(file) ? null : readSave(file);
          return save ? [{ file, save }] : [];
        });
      return (found.find((f) => isCartridgeSave(f.file)) ?? (found.length === 1 ? found[0] : null))?.save ?? null;
    } catch {
      return null; // a damaged archive
    } finally {
      rmSync(out, { recursive: true, force: true });
    }
  }

  async importSaves(path: string) {
    const game = this.game(path);
    const handheld = !!this.system(game);
    // A cartridge save may have no extension or be in a zip: any file can be picked.
    const files = await this.host.pickFiles({ many: true, extensions: handheld ? undefined : ['rxdata', 'rvdata', 'rvdata2'] });
    if (!files.length) return null;
    if (handheld) {
      // One game has one save: the first good file. The old one is kept among the copies.
      let file: string | undefined;
      for (const f of files) {
        const save = await this.cartridgeSaveIn(f);
        if (!save) continue;
        this.saves(game).replace(new Map([[SAVE_FILE, save]]));
        file = f;
        break;
      }
      return { imported: file ? [basename(file)] : [], skipped: files.filter((f) => f !== file).map((f) => basename(f)) };
    }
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

  // ---------- saves made with other programs ----------

  /**
   * The last playthrough made on this computer outside Retrodex. Before
   * playing it looks only where emulators and Game.exe keep saves, once a game
   * is added also in the player's folders, and when asked everywhere.
   */
  async outsideSaves(path: string, when: 'play' | 'added' | 'asked' = 'play') {
    const game = this.game(path);
    const meta = this.meta(game);
    this.outside.delete(game);
    if (when !== 'asked' && (meta.outside || this.saves(game).list().size)) return null;
    const { near, wide, everywhere } = this.paths.search;
    const roots = [...near];
    // A Mac asks the player for permission at each of these folders: only when they want the search.
    if (typeof meta.from === 'string' && (!MAC || meta.fromFolder || when === 'asked')) roots.push({ path: meta.from, depth: 1 });
    if (when === 'asked' || (when === 'added' && !MAC)) roots.push(...wide);
    if (when === 'asked') roots.push(...everywhere);
    const until = Date.now() + { play: 1000, added: 4000, asked: 20_000 }[when];
    const found = await this.findOutside(game, meta, roots, until);
    if (!found) return null;
    this.outside.set(game, found.files);
    return { savedAt: found.savedAt, place: placeOf(found.files[0]) };
  }

  private async findOutside(game: string, meta: Meta, roots: Root[], until: number) {
    const system = this.system(game);
    if (system) {
      // The save of the original game is not the hack's.
      const names = meta.patchName ? [meta.patchName, meta.title] : [meta.source];
      return findCartridge(
        {
          system,
          size: statSync(this.rom(game)).size,
          crc: String(meta.romCrc ?? ''),
          code: String(meta.romCode ?? ''),
          names: names.filter((n) => typeof n === 'string'),
        },
        roots,
        until
      );
    }
    const title = this.iniTitle(game);
    if (!title) return null;
    const own = (file: string) => {
      const mine = join(game, basename(file));
      return !meta.fromFolder && existsSync(mine) && readFileSync(mine).equals(readFileSync(file));
    };
    return findRpg({ title, titleOf: (f) => this.iniTitle(f) ?? undefined, own, titled: this.paths.search.titled }, roots, until);
  }

  /** Copies in the saves that outsideSaves() found; the ones that were here stay among the copies. */
  async takeOutsideSaves(path: string): Promise<void> {
    const game = this.game(path);
    const files = this.outside.get(game);
    if (!files) throw new Error('No saves found for ' + game);
    const read = this.system(game)
      ? new Map([[SAVE_FILE, plainSave(readFileSync(files[0]))]])
      : new Map(files.map((f) => [basename(f), readFileSync(f)]));
    this.saves(game).replace(read);
    this.outside.delete(game);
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
    const game = this.game(path);
    return !this.system(game) && needsSpare(disk, game);
  }

  /** Written under another name until it is complete and checked. */
  private async download(url: string, file: string, max: number, sha256: string): Promise<void> {
    const part = file + '.part';
    mkdirSync(dirname(file), { recursive: true });
    // Open before anything can fail: a stream could still create the file after the clean-up.
    const out = await open(part, 'w');
    try {
      const res = await fetch(url, {
        headers: { 'User-Agent': 'Retrodex' },
        signal: AbortSignal.timeout(20 * 60_000),
      });
      if (!res.ok || !res.body) throw new Error('HTTP ' + res.status);
      const hash = createHash('sha256');
      let size = 0;
      for await (const c of Readable.fromWeb(res.body as WebStream)) {
        if ((size += c.length) > max) throw new Error('Wrong file');
        hash.update(c);
        await out.writeFile(c);
      }
      await out.close();
      if (hash.digest('hex') !== sha256) throw new Error('Wrong file');
      await move(part, file);
    } finally {
      await out.close();
      rmSync(part, { force: true });
    }
  }

  async getSpareSound(): Promise<void> {
    if (!this.hasSpareSound()) await this.download(this.sound.url, this.soundFile(), this.sound.size, this.sound.sha256);
  }

  // ---------- languages of the subtitles (src/lib/subtitle-models) ----------

  private modelFile = (pair: string) => join(this.paths.data, 'subtitles', 'models', modelName(pair));

  hasSubtitleModel(pair: string): boolean {
    return Object.hasOwn(MODELS, pair) && existsSync(this.modelFile(pair)) && statSync(this.modelFile(pair)).size === MODELS[pair].size;
  }

  async getSubtitleModel(pair: string): Promise<void> {
    if (!Object.hasOwn(MODELS, pair)) throw new Error('Unknown language: ' + pair);
    if (!this.hasSubtitleModel(pair)) await this.download(modelUrl(pair, process.env.RETRODEX_SUBTITLES_URL), this.modelFile(pair), MODELS[pair].size, MODELS[pair].sha256);
  }

  // ---------- play ----------

  setPreload(source: string): void {
    this.preload = source;
  }

  /** The app's language: it comes with the preload before every game. */
  private language = () => /^\$RETRODEX_LANG = '(\w+)'/.exec(this.preload)?.[1] ?? 'en';

  /** Never played on this computer: the game opens on the page of its controls. */
  private firstTime = () => /^\$RETRODEX_FIRST_TIME = true$/m.test(this.preload.slice(0, 200));

  isRunning = () => !!this.running;

  /** "on", "off" or "italian" (nothing to translate), game by game: the same small files as on the phone. */
  private subtitlesFile = (path: string) =>
    join(this.paths.data, 'subtitles', relative(this.paths.data, this.game(path)).replace(/[^A-Za-z0-9]/g, '_'));

  getSubtitles(path: string): string {
    const file = this.subtitlesFile(path);
    return existsSync(file) ? readFileSync(file, 'utf8').trim() : '';
  }

  setSubtitles(path: string, value: string): void {
    if (!['on', 'off', 'italian'].includes(value)) return;
    const file = this.subtitlesFile(path);
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, value);
  }

  /** "es it": from the language of the game to the one of the app. */
  setSubtitlesPair(path: string, pair: string): void {
    if (!/^(en|es|fr|it) (en|es|fr|it)$/.test(pair)) return;
    const file = this.subtitlesFile(path) + '.lang';
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, pair);
  }

  private subtitlesOver = (path: string) => (this.getSubtitles(path) === 'on' ? this.host.subtitles : undefined);

  private subtitlesPair(path: string): string[] {
    const file = this.subtitlesFile(path) + '.lang';
    return existsSync(file) ? readFileSync(file, 'utf8').split(' ') : ['en', 'it'];
  }

  /**
   * Closes the open game for the player, who may not find its window or finds
   * it frozen (report 290). First as its X does; a game that does not answer
   * (the engine itself gives its scripts 10 seconds) is ended.
   */
  async closeGame(): Promise<void> {
    const game = this.running;
    if (!game) return;
    game.stop('ask');
    const late = setTimeout(() => {
      game.stuck = true;
      game.stop('end');
    }, this.paths.patience ?? 12_000);
    await game.over;
    clearTimeout(late);
  }

  launchGame(path: string): void {
    const game = this.game(path);
    if (this.running) throw Object.assign(new Error(ALREADY_OPEN[this.language()] ?? ALREADY_OPEN.en), { code: 'ERR_GAME_RUNNING' });
    const saves = this.saveDir(game);
    mkdirSync(saves, { recursive: true });
    try {
      // Whatever happens during the game, the saves of before are kept.
      this.saves(game).snapshot();
    } catch (e) {
      console.error('No safety copy of the saves', e);
    }
    const system = this.system(game);
    if (system) {
      const own = this.handheldData();
      mkdirSync(own, { recursive: true });
      const title = String(this.meta(game).title || basename(game));
      const { species } = this.paths;
      const subtitles = species ? this.subtitlesOver(game) : undefined;
      const args = { system, rom: this.rom(game), saves, copies: this.backupsDir(game), data: own, title, lang: this.language(), keys: this.firstTime() ? 'first' : '', ...(subtitles && species ? { subs: species } : {}) };
      this.run(
        game,
        this.emulator(...Object.entries(args).flatMap(([name, value]) => ['--' + name, value])),
        // Its last words when it does not open.
        { open: '[Retrodex] window open', failed: (log, code) => (code ? log.trim().split(/\r?\n/).pop() || undefined : undefined) },
        subtitles,
        this.subtitlesPair(game)
      );
      return;
    }
    const { exe, ruby } = this.program();
    mkdirSync(this.handheldData(), { recursive: true }); // for the filter chosen in the game
    const { width, height } = this.host.screen();
    const preload = join(this.paths.data, 'retrodex-preload.rb');
    const subtitles = this.subtitlesOver(game);
    writeFileSync(preload, `$RETRODEX_DESKTOP = true\n$RETRODEX_SCREEN = [${width}, ${height}]\n${subtitles ? '$RETRODEX_SUBS = true\n' : ''}${this.preload}`);
    // Read by the engine after the game's own settings; the player may change it.
    const conf = join(saves, 'mkxp.json');
    if (!existsSync(conf)) writeFileSync(conf, JSON.stringify(SCREEN, null, 2));
    else withoutSettings(conf);
    try {
      setSpare(disk, saves, needsSpare(disk, game) ? this.soundFile() : null);
    } catch {
      // Silent music, as without the bank.
    }

    this.run(
      game,
      {
        exe,
        args: [],
        cwd: this.paths.engine,
        env: {
          ...process.env,
          // Ruby reads the encoding of the game's files from here; a Mac app has none set.
          ...(MAC && { LC_ALL: 'en_US.UTF-8' }),
          RETRODEX_GAME_DIR: game,
          RETRODEX_SAVE_DIR: saves,
          RETRODEX_PRELOAD: preload,
          RETRODEX_RUBYLIB: ruby,
          RETRODEX_FILTER: this.getFilter(),
          RETRODEX_FILTER_FILE: this.filterFile(),
        },
      },
      {
        open: '[Retrodex] preload active',
        // The engine's own words (engine/windows/patches/0203).
        failed: (log) => /\[Retrodex\] cannot start: ([^\r\n]*)/.exec(log)?.[1].trim(),
      },
      subtitles,
      this.subtitlesPair(game)
    );
  }

  /** Starts a game's program: the app steps aside when its window opens and is back at the end. */
  private run(
    game: string,
    program: Program,
    words: { open: string; failed: (log: string, code: number | null) => string | undefined },
    subtitles?: Host['subtitles'],
    pair = ['en', 'it']
  ): void {
    let log = '';
    // The graphics card, written at the start: the log's end alone would not say it.
    let first = '';
    let card = '';
    let open = false;
    // "Report a problem" in the GBA/DS menu: saved with this game's log when it closes.
    let line = '';
    const asked: Record<string, unknown>[] = [];
    // The last game's log, to look at when something goes wrong.
    const file = createWriteStream(join(this.paths.data, 'engine.log')).on('error', () => {});
    const keep = (said: string) => {
      const d = subtitles ? subtitles.filter(said) : said;
      if (!d) return;
      if (!card && first.length < 8000) card = /^GL Renderer\s*:.*(?=\r?\n)/m.exec((first += d))?.[0] ?? '';
      log = (log + d).slice(-60_000);
      this.lastLog = { game, text: log, card };
      const lines = (line + d).split(/\r?\n/);
      line = lines.pop() ?? '';
      for (const l of lines) {
        const said = /^\[Retrodex\] report (\{.*\})$/.exec(l)?.[1];
        if (!said) continue;
        try {
          asked.push(JSON.parse(said) as Record<string, unknown>);
        } catch {
          asked.push({});
        }
      }
      file.write(d);
      // Only now the game has its window: earlier, Windows would bring another
      // program to the front and could open the game behind it.
      if (!open && log.includes(words.open)) {
        open = true;
        this.host.gameStarted();
        this.host.emit('onGameOpened', { path: game });
      }
    };
    const end = (code: number | null, error?: Error) => {
      if (!this.running) return;
      const { stuck } = this.running;
      this.running = null;
      subtitles?.stop();
      file.end(`\n[app] closed: ${error?.message ?? code}\n`);
      const reason = error?.message ?? (open ? undefined : words.failed(log, code));
      if (stuck) this.reportCrash(game, code, new Error('the game did not answer, ended by the player'), log, card);
      else if (error || code || reason) this.reportCrash(game, code, reason ? new Error(reason) : undefined, log, card);
      for (const extra of asked) {
        this.saveErrorReport(
          JSON.stringify({ kind: 'user_report', message: 'Problem reported by the player', game_path: game.replaceAll('\\', '/'), log_tail: logTail(log, card), extra })
        );
      }
      this.host.gameEnded();
      this.host.emit('onGameEnded', reason ? { path: game, reason } : { path: game });
      over();
    };
    let over = () => {};
    const ended = new Promise<void>((done) => (over = done));
    this.running = { path: game, stop: start(program, keep, end), over: ended };
    // After the game: if they do not start, it is open all the same.
    try {
      subtitles?.start(pair[0], pair[1]);
    } catch (e) {
      console.error('No subtitles', e);
    }
  }

  // ---------- the picture filter ----------

  /** Where engine/handheld keeps its settings, the filter among them: its menu changes it too. */
  private handheldData(): string {
    return join(this.paths.data, 'handheld');
  }

  /** One for all games: the RPG ones read and write it too (retrodex-filter in the preload). */
  private filterFile = () => join(this.handheldData(), 'filter.txt');

  listFilters(): string[] {
    return FILTERS;
  }

  getFilter(): string {
    try {
      const name = readFileSync(this.filterFile(), 'utf8').trim();
      return FILTERS.includes(name) ? name : 'none';
    } catch {
      return 'none'; // never chosen
    }
  }

  setFilter(name: string): void {
    if (!FILTERS.includes(name)) return;
    mkdirSync(this.handheldData(), { recursive: true });
    writeFileSync(this.filterFile(), name);
  }

  /** "Players online": here the app's page stays open during a game and does the counting. */
  setOnlineSession(): void {}

  // ---------- error reports ----------

  private reportCrash(game: string, code: number | null, error: Error | undefined, log: string, card: string): void {
    this.saveErrorReport(
      JSON.stringify({
        kind: 'native',
        message: `${MAC ? 'Mac' : 'Windows'}: ${error ? error.message : `engine closed with code ${code}`}`,
        game_path: game.replaceAll('\\', '/'),
        log_tail: logTail(log, card),
      })
    );
  }

  saveErrorReport(json: string): void {
    const dir = this.reportsDir();
    mkdirSync(dir, { recursive: true });
    const said = JSON.parse(json) as Record<string, unknown>;
    // Written by the player: what the game did the last time helps to understand.
    if (said.kind === 'user_report' && this.lastLog && this.lastLog.game === said.game_path) said.log_tail = logTail(this.lastLog.text, this.lastLog.card);
    const report = { occurred_at: new Date().toISOString(), ...said };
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

/** Asks a program to close, as the X of its window does, or ends it. */
type Stop = (how: 'ask' | 'end') => void;
type Program = { exe: string; args: string[]; cwd: string; env: NodeJS.ProcessEnv };

/**
 * Starts a program and passes on what it writes and how it ends, once. In a
 * thread of its own: an antivirus that checks a new program holds whoever
 * starts it, even for half a minute, and the app would freeze.
 */
function start(program: Program, onText: (text: string) => void, onEnd: (code: number | null, error?: Error) => void): Stop {
  let ended = false;
  const end = (code: number | null, error?: Error) => {
    if (!ended) onEnd(code, error);
    ended = true;
  };
  const p = new Worker(STARTER, { eval: true, workerData: { ...program, env: { ...program.env } } });
  p.on('message', (m: { text?: string; error?: string; code?: number | null }) => {
    if (m.text !== undefined) onText(m.text);
    else end(m.code ?? null, m.error ? new Error(m.error) : undefined);
  });
  p.on('error', (e) => end(null, e as Error));
  return (how) => p.postMessage(how);
}

const STARTER = `
const { parentPort, workerData: d } = require('node:worker_threads');
const send = (m) => parentPort.postMessage(m);
const { spawn } = require('node:child_process');
const p = spawn(d.exe, d.args, { cwd: d.cwd, env: d.env, stdio: ['ignore', 'pipe', 'pipe'] });
parentPort.on('message', (how) => {
  if (how === 'end') p.kill('SIGKILL');
  else if (process.platform !== 'win32') p.kill('SIGTERM');
  // On Windows kill() always ends a program at once: taskkill without /F closes its window.
  else spawn('taskkill', ['/PID', String(p.pid)], { stdio: 'ignore', windowsHide: true }).on('error', () => {});
});
parentPort.unref(); // Lasts as long as the game.
for (const s of [p.stdout, p.stderr]) s?.setEncoding('utf8').on('data', (text) => send({ text }));
p.on('error', (e) => send({ error: e.message })).on('close', (code) => send({ code }));
`;

const ALREADY_OPEN: Record<string, string> = {
  it: 'Un gioco è già aperto. Chiudilo per aprirne un altro.',
  en: 'A game is already open. Close it to open another one.',
  es: 'Ya hay un juego abierto. Ciérralo para abrir otro.',
  fr: 'Un jeu est déjà ouvert. Ferme-le pour en ouvrir un autre.',
};

const logTail = (log: string, card: string) =>
  (card && card + '\n') +
  log
    .split('\n')
    .filter((l) => !l.includes('warning:') && !l.includes('bLocation'))
    .join('\n')
    .slice(-8000);

const isFolder = (path: string) => statSync(path).isDirectory();

function filesIn(folder: string): Entry[] {
  return readdirSync(folder, { recursive: true, withFileTypes: true })
    .filter((e) => e.isFile())
    .map((e) => {
      const path = join(e.parentPath, e.name);
      return { name: relative(folder, path).replaceAll('\\', '/'), size: statSync(path).size };
    });
}

async function copyFolder(from: string, to: string, files: Entry[], report: (part: number) => void): Promise<void> {
  const total = files.reduce((n, f) => n + f.size, 0) || 1;
  let done = 0;
  for (const f of files) {
    mkdirSync(dirname(join(to, f.name)), { recursive: true });
    await copyFile(join(from, f.name), join(to, f.name));
    report((done += f.size) / total);
  }
}

/** The folder with Game.ini: this one or a subfolder (at most 3 levels). */
function findGame(dir: string, depth = 0): string | null {
  if (gameIni(dir)) return dir;
  const names = readdirSync(dir, { withFileTypes: true });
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
  // Not cpSync: the window would stop answering for minutes with a big game.
  await cp(from, to, { recursive: true, preserveTimestamps: true });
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
