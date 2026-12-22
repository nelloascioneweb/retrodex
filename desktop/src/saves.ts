/** The player's saves of one game. Same rules as CloudSaves.java. */
import { createHash } from 'node:crypto';
import {
  closeSync,
  copyFileSync,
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
  writeSync,
} from 'node:fs';
import { basename, dirname, join, resolve, sep } from 'node:path';

import { SAVE_FILE } from './handheld';

/** Files modified less than this long after the import are the game's own. */
const IMPORT_MARGIN_MS = 60_000;
/** Copies of replaced saves kept on the PC for each game. */
const KEEP_BACKUPS = 5;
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

    // 1. A copy of what is there now.
    if (old.size) {
      const copy = join(this.backups, String(Date.now()));
      mkdirSync(copy, { recursive: true });
      for (const [name, path] of old) {
        copyFileSync(path, join(copy, name));
        const s = statSync(path);
        utimesSync(join(copy, name), s.atime, s.mtime);
      }
    }

    // 2. The new files, complete, next to where they go.
    const inGame = !this.handheld && (!old.size || [...old.values()].some((p) => !p.startsWith(resolve(this.saves) + sep)));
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
          const fd = openSync(part, 'w');
          try {
            writeSync(fd, data);
            fsyncSync(fd);
          } finally {
            closeSync(fd);
          }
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
    this.trim();
  }

  private trim(): void {
    if (!existsSync(this.backups)) return;
    const all = readdirSync(this.backups).sort();
    for (const name of all.slice(0, Math.max(0, all.length - KEEP_BACKUPS)))
      rmSync(join(this.backups, name), { recursive: true, force: true });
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
