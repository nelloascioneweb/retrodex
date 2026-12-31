/** Reads and extracts .zip, .rar and .7z with 7-Zip, and installers (inno.ts), and tells what they hold. */
import { spawn } from 'node:child_process';
import { closeSync, mkdirSync, openSync, readdirSync, readSync, rmSync, statSync } from 'node:fs';

import { dataPrefix } from './adaptive-patch';
import { unlock } from './clear';
import { isJunk, isRomPatch, romSystem } from './handheld';
import { Inno, InnoError } from './inno';
import { otherNames } from './names';

export class CodedError extends Error {
  constructor(
    public code: string,
    message: string
  ) {
    super(message);
  }
}

export type Entry = { name: string; size: number };
export type Kind = 'game' | 'mvmz' | 'installer' | 'rom' | 'rompatch' | 'files';

/**
 * Old zips do not say how their file names are written. As on the phone:
 * UTF-8 when they are valid UTF-8, otherwise the old DOS table.
 */
export function zipNamesCodepage(path: string): 65001 | 437 | null {
  const fd = openSync(path, 'r');
  try {
    const size = statSync(path).size;
    const read = (at: number, n: number) => {
      const b = Buffer.alloc(Math.max(0, Math.min(n, size - at)));
      readSync(fd, b, 0, b.length, at);
      return b;
    };
    if (read(0, 2).toString('latin1') !== 'PK') return null;
    const tail = read(Math.max(0, size - 66_000), 66_000);
    const end = tail.lastIndexOf('PK\x05\x06', undefined, 'latin1');
    if (end < 0) return null;
    let length = tail.readUInt32LE(end + 12);
    let start = tail.readUInt32LE(end + 16);
    if (start === 0xffffffff || length === 0xffffffff) {
      const loc = tail.lastIndexOf('PK\x06\x07', end, 'latin1');
      if (loc < 0) return null;
      const e64 = read(Number(tail.readBigUInt64LE(loc + 8)), 56);
      length = Number(e64.readBigUInt64LE(40));
      start = Number(e64.readBigUInt64LE(48));
    }
    if (length > 200 * 1024 * 1024) return null;
    const dir = read(start, length);
    const strict = new TextDecoder('utf-8', { fatal: true });
    let legacy = false;
    for (let at = 0; at + 46 <= dir.length && dir.readUInt32LE(at) === 0x02014b50; ) {
      const flags = dir.readUInt16LE(at + 8);
      const n = dir.readUInt16LE(at + 28);
      const name = dir.subarray(at + 46, at + 46 + n);
      if (!(flags & 0x800) && name.some((b) => b > 127)) {
        legacy = true;
        try {
          strict.decode(name);
        } catch {
          return 437;
        }
      }
      at += 46 + n + dir.readUInt16LE(at + 30) + dir.readUInt16LE(at + 32);
    }
    return legacy ? 65001 : null;
  } catch {
    return null;
  } finally {
    closeSync(fd);
  }
}

/** 'exe': a Windows program, that may be an installer Retrodex can open. */
export function archiveType(path: string): 'zip' | 'rar' | '7z' | 'exe' | null {
  const fd = openSync(path, 'r');
  try {
    const b = Buffer.alloc(4096);
    const n = readSync(fd, b, 0, b.length, 0);
    const s = b.toString('latin1', 0, Math.min(n, 6));
    if (/^PK(\x03\x04|\x05\x06|\x07\x08)/.test(s)) return 'zip';
    if (s === 'Rar!\x1a\x07') return 'rar';
    if (s === "7z\xbc\xaf'\x1c") return '7z';
    if (s.startsWith('MZ')) {
      const at = b.readUInt32LE(60);
      if (at <= b.length - 4 && b.toString('latin1', at, at + 4) === 'PE\0\0') return 'exe';
    }
    return null;
  } finally {
    closeSync(fd);
  }
}

const INSTALLER_CODES = { installer: 'ERR_INSTALLER', password: 'ERR_ZIP_PASSWORD', damaged: 'ERR_ZIP_INCOMPLETE' };
async function installerErrors<T>(work: () => Promise<T>): Promise<T> {
  try {
    return await work();
  } catch (e) {
    throw e instanceof InnoError ? new CodedError(INSTALLER_CODES[e.why], 'exe: ' + e.message) : e;
  }
}

export class SevenZip {
  constructor(private exe: string) {}

  private run(args: string[], onOut: (text: string) => void): Promise<void> {
    return new Promise((done, fail) => {
      // An empty password: a protected archive answers with an error instead of asking.
      const p = spawn(this.exe, ['-p', '-sccUTF-8', ...args], {
        windowsHide: true,
        stdio: ['ignore', 'pipe', 'pipe'],
        // A Mac app starts with no language set, and 7-Zip would write accented names wrong.
        env: process.platform === 'darwin' ? { ...process.env, LC_ALL: 'en_US.UTF-8' } : process.env,
      });
      let err = '';
      p.stdout.setEncoding('utf8').on('data', onOut);
      p.stderr.setEncoding('utf8').on('data', (d: string) => (err = (err + d).slice(-4000)));
      p.on('error', fail);
      p.on('close', (code) => {
        // 1 = warnings only (e.g. extra bytes at the end), the files are complete.
        if (code === 0 || code === 1) return done();
        const line = err.split(/\r?\n/).find((l) => /error/i.test(l)) ?? err.trim().slice(0, 300);
        if (/password|encrypted/i.test(err)) fail(new CodedError('ERR_ZIP_PASSWORD', line));
        else if (/unsupported method/i.test(err)) fail(new CodedError('ERR_ZIP_UNSUPPORTED', line));
        else if (/no space|not enough space|disk full/i.test(err)) fail(new Error(line));
        else fail(new CodedError('ERR_ZIP_INCOMPLETE', line || `7-Zip ${code}`));
      });
    });
  }

  private names(path: string): string[] {
    const page = zipNamesCodepage(path);
    return page ? [`-mcp=${page}`] : [];
  }

  /** The installer at [path]; null when it is an archive. */
  private async installer(path: string): Promise<Inno | null> {
    return archiveType(path) === 'exe' ? installerErrors(() => Inno.open(this.exe, path)) : null;
  }

  async list(path: string): Promise<Entry[]> {
    const installer = await this.installer(path);
    if (installer) return installer.files();
    let text = '';
    await this.run(['l', '-slt', '-ba', '-spd', ...this.names(path), path], (t) => (text += t));
    const out: Entry[] = [];
    for (const block of text.split(/\r?\n\r?\n/)) {
      const get = (k: string) => new RegExp(`^${k} = (.*)$`, 'm').exec(block)?.[1]?.trim();
      const name = get('Path');
      if (!name || get('Folder') === '+' || /^D/.test(get('Attributes') ?? '')) continue;
      const plain = name.replaceAll('\\', '/');
      // Folders are chosen from these names: none may lead out of the archive.
      if (plain.split('/').includes('..')) throw new CodedError('ERR_ZIP_INCOMPLETE', 'Name outside the archive: ' + name);
      out.push({ name: plain, size: Number(get('Size') ?? 0) || 0 });
    }
    return out;
  }

  /** Extracts everything (or only `only`) into `dest`; progress from 0 to 1. */
  async extract(path: string, dest: string, onProgress: (part: number) => void, only: string[] = []): Promise<void> {
    mkdirSync(dest, { recursive: true });
    const installer = await this.installer(path);
    if (installer) {
      await installerErrors(() => installer.extract(dest, onProgress, only));
      return onProgress(1);
    }
    await this.run(['x', '-y', '-bso0', '-bsp1', '-spd', ...this.names(path), `-o${dest}`, '--', path, ...only], (t) => {
      const all = t.match(/(\d+)%/g);
      if (all) onProgress(Number.parseInt(all[all.length - 1], 10) / 100);
    });
    await unlock(dest);
    onProgress(1);
  }
}

const ext = (name: string) => /\.([^./]+)$/.exec(name)?.[1].toLowerCase() ?? '';
const base = (name: string) => name.slice(name.lastIndexOf('/') + 1);

/** Same answers as classify() on the phone. */
export function classify(names: string[]): Kind {
  const real = names.filter((n) => !isJunk(n));
  const lower = names.map((n) => n.toLowerCase());
  const bases = lower.map(base);
  if (lower.some((n) => /js\/rmmz_core\.js$|js\/rpg_core\.js$|^www\/|\/www\/js\//.test(n))) return 'mvmz';
  if (real.some(romSystem)) return 'rom';
  if (real.some(isRomPatch)) return 'rompatch';
  const scripts = lower.some((n) => /data\/scripts\.(rxdata|rvdata2?)$/.test(n));
  const archive = bases.some((n) => /^game\.(rgssad|rgss2a|rgss3a)$/.test(n));
  if ((bases.includes('game.ini') && (scripts || archive)) || otherNames(names)) return 'game';
  if (dataPrefix(names) !== null) return 'files';
  return onlyInstaller(names) && ownPatchFolder(names) === null ? 'installer' : 'files';
}

/** A Windows installer without the usual game folders beside it. */
function onlyInstaller(names: string[]): boolean {
  const lower = names.map((n) => n.toLowerCase());
  const top = new Set(['data', 'graphics', 'audio', 'fonts', 'plugins']);
  return lower.some((n) => /\.(bat|ps1|cmd|exe)$/.test(n)) && !lower.some((n) => n.split('/').slice(0, -1).some((p) => top.has(p)));
}

/**
 * Some games (Reborn, Rejuvenation) load the Ruby files of their own "patch"
 * folder, from "Init" and "Mods". A translation made for it comes with an
 * installer that only copies that folder: this is the folder it is in ('' = top),
 * null when the archive is anything else.
 */
export function ownPatchFolder(names: string[]): string | null {
  if (!onlyInstaller(names)) return null;
  const folders = names
    .filter((n) => !isJunk(n))
    .flatMap((n) => /^((?:.*\/)?)patch\/(?:init|mods)\/[^/]+\.rb$/i.exec(n)?.[1] ?? []);
  return folders.sort((a, b) => a.length - b.length)[0] ?? null;
}

const EXTRAS = new Set('txt md url nfo htm html pdf rtf jpg jpeg png gif webp lnk db'.split(' '));
export const isArchiveName = (name: string) => ['zip', 'rar', '7z'].includes(ext(name));

/** The archives inside one that holds only archives (plus readmes and the like). */
export function innerArchives(entries: Entry[]): Entry[] | null {
  const real = entries.filter((e) => !isJunk(e.name));
  const inner = real.filter((e) => isArchiveName(e.name));
  if (!inner.length || real.some((e) => !isArchiveName(e.name) && !EXTRAS.has(ext(e.name)))) return null;
  return inner.sort((a, b) => b.size - a.size);
}

const LANGUAGES: [string, string[]][] = [
  ['ITA', ['ita', 'italian', 'italiano', 'leggimi', 'traduzione']],
  ['ESP', ['esp', 'spa', 'spanish', 'espanol', 'español', 'leeme', 'léeme', 'traduccion', 'traducción']],
  ['FRA', ['fra', 'fre', 'french', 'francais', 'français', 'lisezmoi', 'lisez-moi']],
  ['DEU', ['deu', 'ger', 'german', 'deutsch', 'liesmich']],
  ['POR', ['por', 'ptbr', 'pt-br', 'portuguese', 'portugues', 'português', 'leia-me', 'leiame']],
];

export function guessLanguage(archive: string, names: string[]): string | null {
  const inside = names.map((n) => base(n).toLowerCase());
  // Several of these: the game itself lets the player choose the language.
  const choice = new Set(inside.filter((n) => /^(english|italian|spanish|french|german|portuguese|chinese|japanese|korean)\.dat$/.test(n)));
  const words = [archive, ...(choice.size > 1 ? inside.filter((n) => !choice.has(n)) : inside)].join(' ').toLowerCase();
  for (const [code, keys] of LANGUAGES)
    if (keys.some((k) => new RegExp(`(^|[^a-zà-ü])${k}($|[^a-zà-ü])`).test(words))) return code;
  return null;
}

export function guessAuthor(archive: string): string | null {
  const m = /(?:^|[ _.-])(?:by|di|por|par|von)[ _]+([A-Za-z0-9][A-Za-z0-9_.-]{1,30})/i.exec(archive.replace(/\.[^.]*$/, ''));
  return m ? m[1].replace(/[._-]+$/, '') : null;
}

/** Folder of the patch that corresponds to the game folder. */
export function patchRoot(names: string[], game: string): string {
  const top = new Set(['data', 'graphics', 'audio', 'fonts', 'plugins', 'game.ini']);
  for (const n of readdirSync(game)) {
    top.add(n.toLowerCase());
    // Uranium.ini here: Uranium.rgssad in the patch is the game's (see names.ts).
    if (/\.ini$/i.test(n)) top.add(n.toLowerCase().replace(/ini$/, 'rgssad'));
  }
  const prefixes = new Set<string>(['']);
  for (const n of names) {
    const parts = n.split('/').slice(0, -1);
    for (let i = 1; i <= parts.length; i++) prefixes.add(parts.slice(0, i).join('/') + '/');
  }
  let best = '';
  let score = -Infinity;
  for (const p of prefixes) {
    const here = names.filter((n) => n.startsWith(p) && top.has(n.slice(p.length).split('/')[0].toLowerCase())).map((n) => n.slice(p.length));
    // The game's archive says where the game folder is, also when a folder of the
    // patch beside it ("Italiano/Graphics") holds more pictures than "Graphics".
    const archive = here.some((n) => /^[^/]+\.rgss(ad|2a|3a)$/i.test(n)) ? names.length * 1000 : 0;
    const points = here.length * 1000 + archive - p.length;
    if (points > score) {
      score = points;
      best = p;
    }
  }
  return best;
}

export const emptyDir = (dir: string) => {
  rmSync(dir, { recursive: true, force: true });
  mkdirSync(dir, { recursive: true });
  return dir;
};
