/**
 * The player's saves of one game. Same rules as CloudSaves.java: what ships
 * with the game is not the player's, and new saves always go both to the save
 * folder and next to Game.ini, because nobody can tell for sure where a game
 * reads.
 */
import { createHash } from 'node:crypto';
import {
  closeSync,
  existsSync,
  fsyncSync,
  mkdirSync,
  openSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  statSync,
  utimesSync,
  writeFileSync,
} from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';

import { SAVE_FILE } from './handheld';

/** Files modified less than this long after the import are the game's own. */
const IMPORT_MARGIN_MS = 60_000;
/** In the game folder: size and SHA-256 of the save files that ship with the game. */
const SHIPPED = 'retrodex-shipped.txt';
/** In the save folder: size, date and name of the files written here in both places. */
const PLACED = 'retrodex-placed.txt';
/** Safety copies kept for each game: the last ones, and the last one of each recent day. */
const KEEP_LAST = 6;
const KEEP_DAYS = 7;
const DAY_MS = 86_400_000;
/** Folders of a game that never hold saves: some have thousands of files. */
const SKIP = new Set(['data', 'graphics', 'audio', 'fonts', 'scripts', 'plugins']);

export const isSaveName = (name: string) => /\.(rxdata|rvdata2?)$/i.test(name);
export const sha256 = (data: Buffer) => createHash('sha256').update(data).digest('hex');

export class Saves {
  constructor(
    private game: string,
    private saves: string,
    private backups: string,
    /** When the game or its patch was imported (ms), 0 if unknown. */
    private installedAt: number,
    /** A GBA or DS game: one save, the cartridge's. */
    private handheld = false
  ) {}

  private isSave = (name: string) => (this.handheld ? name === SAVE_FILE : isSaveName(name));

  /**
   * The current saves by name. Of two files with the same name, one in each
   * place, the one that the game has written since they were put there counts,
   * whatever the clock said; otherwise the last one written.
   */
  list(): Map<string, string> {
    const found = new Map<string, string>();
    if (this.handheld) {
      const file = join(resolve(this.saves), SAVE_FILE);
      if (existsSync(file) && statSync(file).size) found.set(SAVE_FILE, file);
      return found;
    }
    collect(this.saves, found, () => true);
    const inGame = new Map<string, string>();
    collect(this.game, inGame, this.players());
    const placed = new Set(this.placedLines());
    for (const [name, beside] of inGame) {
      const other = found.get(name);
      const [touched, otherTouched] = [beside, other].map((f) => !!f && !placed.has(fileLine(f)));
      if (!other || (touched === otherTouched ? writtenAt(beside) > writtenAt(other) : touched)) found.set(name, beside);
    }
    return found;
  }

  private placedLines(): string[] {
    const file = join(this.saves, PLACED);
    return existsSync(file) ? readFileSync(file, 'utf8').split('\n').filter(Boolean) : [];
  }

  /** Remembers `files` as just written here; what was known of the names in `forget` is gone. */
  private placed(files: string[], forget: (name: string) => boolean): void {
    const known = this.placedLines().filter((l) => !forget(l.split(' ').slice(2).join(' ')));
    const file = join(this.saves, PLACED);
    try {
      writeWhole(file + '.part', Buffer.from([...new Set([...known, ...files.map(fileLine)])].join('\n')));
      renameSync(file + '.part', file);
    } catch {
      // The dates will tell.
      for (const f of [file, file + '.part']) rmSync(f, { force: true });
    }
  }

  /** Tells the player's files in the game folder from the ones that ship with the game. */
  private players(): (path: string) => boolean {
    const file = join(this.game, SHIPPED);
    if (!existsSync(file)) {
      // Installed by an older Retrodex: only the dates can tell. An
      // installation in the future means a wrong clock, and tells nothing.
      const after = this.installedAt > 0 && this.installedAt <= Date.now() ? this.installedAt + IMPORT_MARGIN_MS : 0;
      return (path) => statSync(path).mtimeMs > after;
    }
    const shipped = new Set(readFileSync(file, 'utf8').split('\n'));
    const sizes = new Set([...shipped].map((line) => Number(line.split(' ')[0])));
    return (path) => !sizes.has(statSync(path).size) || !shipped.has(line(readFileSync(path)));
  }

  /** All the player's saves in the game folder, also when the save folder has newer ones. */
  private besideGame(): string[] {
    const mine = this.players();
    const out: string[] = [];
    collect(this.game, new Map(), (path) => {
      if (mine(path)) out.push(path);
      return false;
    });
    return out;
  }

  /**
   * Call when the game, or something over it, has just been installed: the
   * save files that are there now ship with it, apart from the player's.
   */
  installed(players: Buffer[] = []): void {
    if (this.handheld) return;
    const lines = new Set<string>();
    collect(this.game, new Map(), (path) => {
      lines.add(line(readFileSync(path)));
      return false;
    });
    for (const data of players) lines.delete(line(data));
    const file = join(this.game, SHIPPED);
    try {
      writeWhole(file + '.part', Buffer.from([...lines].sort().join('\n')));
      renameSync(file + '.part', file);
    } catch {
      // The dates will tell, as before.
      for (const f of [file, file + '.part']) rmSync(f, { force: true });
    }
  }

  /** Changes at every save. */
  stamp(): string {
    return [...this.list()]
      .map(([name, path]) => {
        const s = statSync(path);
        return `${name}:${s.size}:${s.mtimeMs}`;
      })
      .sort()
      .join('|');
  }

  /** A game installed by an older Retrodex: from now on the clock no longer matters for it either. */
  private adopt(): void {
    if (this.handheld || !existsSync(this.game) || existsSync(join(this.game, SHIPPED))) return;
    this.installed(this.besideGame().map((path) => readFileSync(path)));
  }

  /** Puts `files` in place of the current saves, after a copy of the old ones. */
  replace(files: Map<string, Buffer>): void {
    if (!files.size) throw new Error('No saves to write');
    for (const name of files.keys()) {
      if (/[\\/:]/.test(name) || name.startsWith('.') || !this.isSave(name)) throw new Error('Not a save: ' + name);
    }
    this.adopt();
    const old = this.list();
    mkdirSync(this.saves, { recursive: true });

    // 1. A copy of what is there now, and of the game's own files about to be replaced.
    const kept = new Map(old);
    if (!this.handheld)
      for (const name of files.keys()) {
        const beside = join(this.game, name);
        if (!kept.has(name) && existsSync(beside) && statSync(beside).size) kept.set(name, beside);
      }
    // Two different files with the same name: both are kept, the one in use last.
    const others = new Map(kept);
    if (!this.handheld)
      for (const [name, path] of kept)
        for (const f of [join(resolve(this.saves), name), join(resolve(this.game), name)])
          if (f !== path && existsSync(f) && statSync(f).size && !readFileSync(f).equals(readFileSync(path))) others.set(name, f);
    if ([...others].some(([name, path]) => kept.get(name) !== path)) this.keep(others);
    this.keep(kept);

    // 2. The new files, complete, next to where they go.
    const moves: [string, string][] = [];
    try {
      for (const [name, data] of files) {
        const targets = new Set([join(resolve(this.saves), name)]);
        if (!this.handheld) targets.add(join(resolve(this.game), name));
        if (old.has(name)) targets.add(old.get(name)!);
        for (const target of targets) {
          const part = join(dirname(target), basename(target) + '.cloudpart');
          moves.push([part, target]);
          writeWhole(part, data);
        }
      }
    } catch (e) {
      for (const [part] of moves) rmSync(part, { force: true });
      throw e;
    }

    // 3. Renames only: each one happens completely or not at all.
    const now = new Date();
    for (const [part, target] of moves) {
      renameSync(part, target);
      utimesSync(target, now, now);
    }
    if (!this.handheld) this.placed(moves.map(([, target]) => target), () => true);

    // 4. Slots that the other save does not have (their copy is in step 1).
    for (const [name, path] of old) {
      if (files.has(name)) continue;
      for (const f of [path, join(this.saves, name)]) rmSync(f, { force: true });
      const beside = join(this.game, name);
      if (!this.handheld && existsSync(beside) && this.players()(beside)) rmSync(beside);
    }

    // 5. Where the player had left the game: it belongs to the old save.
    if (this.handheld) rmSync(join(this.saves, 'resume.state'), { force: true });
  }

  // ---------- safety copies ----------

  /**
   * A copy of the current saves, unless the last copy is the same. Made
   * before every game starts and before anything touches the saves: it needs
   * no account and is what "Safety copies" in the game's menu shows.
   */
  snapshot(): void {
    this.adopt();
    this.keep(this.list());
  }

  /** The safety copies, newest first. */
  copies(): { id: string; savedAt: number; names: string[] }[] {
    if (!existsSync(this.backups)) return [];
    return readdirSync(this.backups)
      .filter((name) => /^\d{1,15}$/.test(name))
      .sort((a, b) => Number(b) - Number(a))
      .map((id) => {
        const names = readdirSync(join(this.backups, id)).sort();
        return { id, names, savedAt: Math.max(0, ...names.map((n) => Math.floor(statSync(join(this.backups, id, n)).mtimeMs))) };
      });
  }

  /** Puts a safety copy back in use; the saves of now become a copy too. */
  restore(id: string): void {
    const copy = this.copies().find((c) => c.id === id);
    if (!copy) throw new Error('No copy ' + id);
    this.replace(new Map(copy.names.map((n) => [n, readFileSync(join(this.backups, id, n))])));
  }

  private keep(now: Map<string, string>): void {
    if (!now.size) return;
    const last = this.copies()[0];
    const same = (name: string) => {
      const path = now.get(name);
      return !!path && readFileSync(path).equals(readFileSync(join(this.backups, last.id, name)));
    };
    if (last && last.names.length === now.size && last.names.every(same)) return;
    // Complete or not there at all: it gets its name only at the end.
    const part = join(this.backups, 'part');
    rmSync(part, { recursive: true, force: true });
    mkdirSync(part, { recursive: true });
    try {
      for (const [name, path] of now) {
        const s = statSync(path);
        writeWhole(join(part, name), readFileSync(path));
        utimesSync(join(part, name), s.atime, s.mtime);
      }
    } catch (e) {
      rmSync(part, { recursive: true, force: true });
      throw e;
    }
    // Always after the others, even if the clock went back.
    renameSync(part, join(this.backups, String(Math.max(Date.now(), Number(last?.id ?? 0) + 1))));

    const days = new Set<number>();
    this.copies().forEach(({ id }, n) => {
      const day = Math.floor(Number(id) / DAY_MS);
      const lastOfDay = !days.has(day) && days.size < KEEP_DAYS;
      days.add(day);
      if (n >= KEEP_LAST && !lastOfDay) rmSync(join(this.backups, id), { recursive: true, force: true });
    });
  }

  // ---------- files put over an installed game ----------

  /**
   * Call before a patch is extracted over the game: a save next to Game.ini
   * could be overwritten by one that ships with it, and would look older than
   * the installation. The result puts them back.
   */
  protect(): () => void {
    this.snapshot();
    const now = this.list();
    const kept = (this.handheld ? [] : this.besideGame()).map((path) => {
      const name = basename(path);
      const data = readFileSync(path);
      const { atime, mtime } = statSync(path);
      if (now.get(name) !== path) return { path, data, atime, mtime };
      // In the save folder it stays the player's whatever happens to the game.
      mkdirSync(this.saves, { recursive: true });
      writeWhole(join(this.saves, name), data);
      utimesSync(join(this.saves, name), atime, mtime);
      this.placed([join(this.saves, name)], (n) => n === name);
      return { path, data, atime, mtime };
    });
    return () => {
      this.installed(kept.map(({ data }) => data));
      for (const { path, data, atime, mtime } of kept) {
        writeWhole(path, data);
        // With its own date: an old copy must not look newer than the save in use.
        utimesSync(path, atime, mtime);
      }
    };
  }
}

/** Returns only once the file is on the disk. */
export function writeWhole(path: string, data: Buffer): void {
  const fd = openSync(path, 'w');
  try {
    writeFileSync(fd, data);
    fsyncSync(fd);
  } finally {
    closeSync(fd);
  }
}

const fileLine = (path: string) => {
  const s = statSync(path);
  return `${s.size} ${Math.round(s.mtimeMs)} ${basename(path)}`;
};
const line = (data: Buffer) => `${data.length} ${sha256(data)}`;

/** A date in the future comes from a clock that was wrong: anything written since is newer. */
function writtenAt(path: string): number {
  const time = statSync(path).mtimeMs;
  return time > Date.now() + 2_000 ? time - 1e15 : time;
}

export function collect(dir: string, out: Map<string, string>, players: (path: string) => boolean, depth = 0): void {
  if (depth > 4 || !existsSync(dir)) return;
  for (const e of readdirSync(dir, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) {
    const path = join(resolve(dir), e.name);
    if (e.isDirectory()) {
      if (!SKIP.has(e.name.toLowerCase())) collect(path, out, players, depth + 1);
    } else if (isSaveName(e.name)) {
      if (!statSync(path).size || !players(path)) continue;
      const other = out.get(e.name);
      if (!other || writtenAt(path) > writtenAt(other)) out.set(e.name, path);
    }
  }
}

export const readSaveFile = (path: string) => readFileSync(path);
