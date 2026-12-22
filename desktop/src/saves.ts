/** The player's saves of one game. Same rules as CloudSaves.java. */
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
import { basename, dirname, join, resolve, sep } from 'node:path';

import { SAVE_FILE } from './handheld';

/** Files modified less than this long after the import are the game's own. */
const IMPORT_MARGIN_MS = 60_000;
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

  /** The current saves by name; with two files of the same name the last one written counts. */
  list(): Map<string, string> {
    const found = new Map<string, string>();
    if (this.handheld) {
      const file = join(resolve(this.saves), SAVE_FILE);
      if (existsSync(file) && statSync(file).size) found.set(SAVE_FILE, file);
      return found;
    }
    collect(this.saves, found, 0, 0);
    collect(this.game, found, this.installedAt > 0 ? this.installedAt + IMPORT_MARGIN_MS : 0, 0);
    return found;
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

  /** Puts `files` in place of the current saves, after a copy of the old ones. */
  replace(files: Map<string, Buffer>): void {
    if (!files.size) throw new Error('No saves to write');
    for (const name of files.keys()) {
      if (/[\\/:]/.test(name) || name.startsWith('.') || !this.isSave(name)) throw new Error('Not a save: ' + name);
    }
    const old = this.list();
    mkdirSync(this.saves, { recursive: true });

    // 1. A copy of what is there now, and of the game's own files about to be replaced.
    const kept = new Map(old);
    if (!this.handheld)
      for (const name of files.keys()) {
        const beside = join(this.game, name);
        if (!kept.has(name) && existsSync(beside) && statSync(beside).size) kept.set(name, beside);
      }
    this.keep(kept);

    // 2. The new files, complete, next to where they go.
    const inGame = !this.handheld && (!old.size || [...old].some(([name, p]) => !this.inSaves(p) || existsSync(join(this.game, name))));
    const moves: [string, string][] = [];
    try {
      for (const [name, data] of files) {
        const targets = [join(this.saves, name)];
        const was = old.get(name);
        if (was && was !== targets[0]) targets.push(was);
        else if (inGame || (!this.handheld && existsSync(join(this.game, name)))) targets.push(join(this.game, name));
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

    // 4. Slots that the other save does not have (their copy is in step 1).
    for (const [name, path] of this.list()) if (!files.has(name)) rmSync(path);

    // 5. Where the player had left the game: it belongs to the old save.
    if (this.handheld) rmSync(join(this.saves, 'resume.state'), { force: true });
  }

  private inSaves = (path: string) => path.startsWith(resolve(this.saves) + sep);

  // ---------- safety copies ----------

  /**
   * A copy of the current saves, unless the last copy is the same. Made
   * before every game starts and before anything touches the saves: it needs
   * no account and is what "Safety copies" in the game's menu shows.
   */
  snapshot(): void {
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
    const beside = this.handheld ? [] : [...this.list()].filter(([, path]) => !this.inSaves(path));
    const kept = beside.map(([name, path]) => {
      const data = readFileSync(path);
      const { atime, mtime } = statSync(path);
      mkdirSync(this.saves, { recursive: true });
      // The save folder has no date limit: there it stays the player's.
      writeWhole(join(this.saves, name), data);
      utimesSync(join(this.saves, name), atime, mtime);
      return { path, data };
    });
    return () => kept.forEach(({ path, data }) => writeWhole(path, data));
  }
}

/** Returns only once the file is on the disk. */
function writeWhole(path: string, data: Buffer): void {
  const fd = openSync(path, 'w');
  try {
    writeFileSync(fd, data);
    fsyncSync(fd);
  } finally {
    closeSync(fd);
  }
}

export function collect(dir: string, out: Map<string, string>, after: number, depth: number): void {
  if (depth > 4 || !existsSync(dir)) return;
  for (const e of readdirSync(dir, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) {
    const path = join(resolve(dir), e.name);
    if (e.isDirectory()) {
      if (!SKIP.has(e.name.toLowerCase())) collect(path, out, after, depth + 1);
    } else if (isSaveName(e.name)) {
      const s = statSync(path);
      if (!s.size || s.mtimeMs <= after) continue;
      const other = out.get(e.name);
      if (!other || s.mtimeMs > statSync(other).mtimeMs) out.set(e.name, path);
    }
  }
}

export const readSaveFile = (path: string) => readFileSync(path);
