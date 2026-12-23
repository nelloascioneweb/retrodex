/**
 * Small corrections that reach the computer without a new installer, like EAS
 * Update on the phone: the app's pages (src/, with the script loaded before
 * every game) come from the installer or, when there is one, from a newer
 * "pack" downloaded for this same version. A pack that does not open the app is
 * dropped and the last good pages come back.
 *
 * Packs are made by .github/workflows/desktop-update.yml with
 * scripts/pack-pages.mjs. No Electron here, so that the tests can run it.
 */
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readdirSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, sep } from 'node:path';
import { gunzipSync } from 'node:zlib';

/** update.json, next to the packs of a version. */
export type PackInfo = {
  /** Version of the app the pack is for. */
  version: string;
  /** Always growing: a pack never replaces a newer one. */
  build: number;
  commit: string;
  created: string;
  file: string;
  size: number;
  sha256: string;
};
export type Pack = Pick<PackInfo, 'build' | 'commit' | 'created'>;

type State = {
  version: string;
  /** Has opened the app at least once. */
  good: Pack | null;
  /** Not proved yet. */
  next: (Pack & { tries: number }) | null;
  /** Packs that did not open the app. */
  bad: number[];
};

const MAX_SIZE = 100 * 1024 * 1024;
const MAX_UNPACKED = 300 * 1024 * 1024;
/** Closed by the player (or a power cut) before it opened: one more chance. */
const MAX_TRIES = 2;

export type PageOptions = {
  /** Folder of the packs, in the app's data. */
  dir: string;
  version: string;
  /** The pages of the installer. */
  builtIn: string;
  /** Address of the folder with update.json. */
  url: string;
  fetch: typeof fetch;
};

export class PageUpdates {
  private state: State;
  /** The pack in use; null: the installer's pages. */
  running: Pack | null = null;
  private checking: Promise<boolean> | null = null;

  constructor(private o: PageOptions) {
    this.state = this.read();
    this.tidy();
  }

  private folder = (build: number) => join(this.o.dir, `${this.o.version}-${build}`);
  private complete = (p: Pack | null): boolean => !!p && existsSync(join(this.folder(p.build), 'index.html'));

  private read(): State {
    const empty: State = { version: this.o.version, good: null, next: null, bad: [] };
    try {
      const s = JSON.parse(readFileSync(join(this.o.dir, 'state.json'), 'utf8')) as State;
      // A new installer has newer pages than any pack of the version before.
      if (s.version !== this.o.version || !Array.isArray(s.bad)) return empty;
      return { ...s, good: this.complete(s.good) ? s.good : null, next: this.complete(s.next) ? s.next : null };
    } catch {
      return empty;
    }
  }

  private save(): void {
    mkdirSync(this.o.dir, { recursive: true });
    const file = join(this.o.dir, 'state.json');
    writeFileSync(file + '.new', JSON.stringify(this.state));
    renameSync(file + '.new', file);
  }

  /** Removes the packs nobody needs any more. */
  private tidy(): void {
    if (!existsSync(this.o.dir)) return;
    const wanted = [this.state.good, this.state.next, this.running].map((p) => p && `${this.o.version}-${p.build}`);
    for (const name of readdirSync(this.o.dir)) {
      if (name === 'state.json' || wanted.includes(name)) continue;
      try {
        rmSync(join(this.o.dir, name), { recursive: true, force: true });
      } catch {
        // In use: next time.
      }
    }
  }

  /** Chooses the pages to open now. True: they are new, works() must follow. */
  open(): boolean {
    const { next } = this.state;
    this.running = this.state.good;
    if (!next) return false;
    if (next.tries >= MAX_TRIES) {
      this.drop(next.build);
      return false;
    }
    next.tries++;
    try {
      this.save();
    } catch {
      // Not written (full disk): without counting the tries it is not safe to try.
      next.tries--;
      return false;
    }
    this.running = { build: next.build, commit: next.commit, created: next.created };
    return true;
  }

  /** Folder of the pages in use. */
  root(): string {
    return this.running ? this.folder(this.running.build) : this.o.builtIn;
  }

  /** The app has opened with the pages in use. */
  works(): void {
    const { next } = this.state;
    if (!next || this.running?.build !== next.build) return;
    this.state.good = this.running = { build: next.build, commit: next.commit, created: next.created };
    this.state.next = null;
    this.save();
    this.tidy();
  }

  /** The new pages did not open: never again. True if they were the ones in use. */
  failed(): boolean {
    const { next } = this.state;
    if (!next || this.running?.build !== next.build) return false;
    this.running = this.state.good;
    this.drop(next.build);
    return true;
  }

  private drop(build: number): void {
    this.state.bad = [...this.state.bad, build].slice(-20);
    this.state.next = null;
    try {
      this.save();
    } catch {
      // The tries already written keep it from starting again.
    }
    this.tidy();
  }

  /** Downloaded and waiting for a restart. */
  waiting(): Pack | null {
    const { next } = this.state;
    return next && next.build !== this.running?.build ? { build: next.build, commit: next.commit, created: next.created } : null;
  }

  /** Looks for a newer pack and downloads it. True: one is waiting for a restart. */
  check(): Promise<boolean> {
    return (this.checking ??= this.look().finally(() => (this.checking = null)));
  }

  private async look(): Promise<boolean> {
    const res = await this.o.fetch(this.o.url + 'update.json', { cache: 'no-store' });
    // No correction for this version yet.
    if (res.status === 404) return !!this.waiting();
    if (!res.ok) throw new Error('Corrections: HTTP ' + res.status);
    const info = (await res.json()) as PackInfo;
    if (info.version !== this.o.version || !Number.isSafeInteger(info.build) || !/^[\w.-]+$/.test(info.file)) throw new Error('Corrections: wrong update.json');
    const newest = Math.max(this.state.good?.build ?? 0, this.state.next?.build ?? 0);
    if (info.build <= newest || this.state.bad.includes(info.build)) return !!this.waiting();
    if (!(info.size > 0 && info.size <= MAX_SIZE)) throw new Error('Corrections: wrong size');

    const pack = await this.o.fetch(this.o.url + info.file);
    if (!pack.ok) throw new Error('Corrections: HTTP ' + pack.status);
    const bytes = Buffer.from(await pack.arrayBuffer());
    if (bytes.length !== info.size || createHash('sha256').update(bytes).digest('hex') !== info.sha256) throw new Error('Corrections: the file did not arrive whole');
    this.unpack(bytes, this.folder(info.build));
    // The one that has just opened may not have said so yet: it stays in use until the restart.
    this.state.next = { build: info.build, commit: String(info.commit), created: String(info.created), tries: 0 };
    this.save();
    this.tidy();
    return true;
  }

  /** The folder appears only when every file is in it. */
  private unpack(bytes: Buffer, to: string): void {
    const { files } = JSON.parse(gunzipSync(bytes, { maxOutputLength: MAX_UNPACKED }).toString('utf8')) as { files: Record<string, string> };
    if (!files['index.html']) throw new Error('Corrections: no page');
    const temp = to + '.part';
    rmSync(temp, { recursive: true, force: true });
    for (const [name, content] of Object.entries(files)) {
      const file = join(temp, name);
      if (!file.startsWith(temp + sep)) throw new Error('Corrections: wrong name ' + name);
      mkdirSync(dirname(file), { recursive: true });
      writeFileSync(file, Buffer.from(content, 'base64'));
    }
    rmSync(to, { recursive: true, force: true });
    renameSync(temp, to);
  }
}
