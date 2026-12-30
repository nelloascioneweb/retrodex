/**
 * Tells two versions of a game apart from the game's own code. The rules are
 * explained in GameFingerprint.java and must give the same text on every
 * device (modules/retrodex-engine/test/cloud/expected.txt).
 */
import { createHash, type Hash } from 'node:crypto';
import { closeSync, existsSync, openSync, readdirSync, readFileSync, readSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { inflateSync } from 'node:zlib';

const MB = 1024 * 1024;
const MAX_CODE = 128 * MB;

export function fingerprint(game: string): string {
  const sha = createHash('sha256');
  const scripts = scriptsFile(game);
  if (scripts) {
    const raw = readFileSync(scripts);
    const codes = scriptCodes(raw);
    if (!codes) sha.update(raw);
    else
      for (const code of codes) {
        const n = Buffer.alloc(4);
        n.writeUInt32BE(code.length);
        sha.update(n);
        sha.update(code);
      }
  } else {
    for (const name of ['Game.rgssad', 'Game.rgss2a', 'Game.rgss3a']) {
      const archive = child(game, name);
      if (archive && statSync(archive).isFile()) {
        ends(archive, sha);
        break;
      }
    }
  }
  const folder = child(game, 'Scripts');
  if (folder && statSync(folder).isDirectory()) {
    const files: [Buffer, string][] = [];
    rubyFiles(folder, '', files, 0);
    files.sort((a, b) => Buffer.compare(a[0], b[0]));
    for (const [name, path] of files) {
      sha.update(name);
      sha.update(readFileSync(path));
    }
  }
  return sha.digest('hex').slice(0, 32);
}

/** Changes whenever the code changes: lets the caller keep the result. */
export function fingerprintStamp(game: string): string {
  const one = (path: string | null) => {
    if (!path || !existsSync(path)) return '-';
    const s = statSync(path);
    return `${s.size}:${s.mtimeMs}`;
  };
  return [scriptsFile(game), child(game, 'Scripts'), join(game, 'retrodex.json')].map(one).join('|');
}

/** A file or folder of `dir` whatever its letter case. */
export function child(dir: string, path: string): string | null {
  if (existsSync(join(dir, path))) return join(dir, path);
  let at = dir;
  for (const part of path.split('/').filter(Boolean)) {
    let names: string[];
    try {
      names = readdirSync(at);
    } catch {
      return null;
    }
    const hit = names.find((n) => n.toLowerCase() === part.toLowerCase());
    if (!hit) return null;
    at = join(at, hit);
  }
  return at;
}

export function scriptsFile(game: string): string | null {
  const tries: string[] = [];
  const ini = child(game, 'Game.ini');
  if (ini) {
    for (const line of readFileSync(ini, 'latin1').split(/[\r\n]+/)) {
      const eq = line.indexOf('=');
      if (eq > 0 && line.slice(0, eq).trim().toLowerCase() === 'scripts')
        tries.push(line.slice(eq + 1).trim().replaceAll('\\', '/'));
    }
  }
  tries.push('Data/Scripts.rxdata', 'Data/Scripts.rvdata', 'Data/Scripts.rvdata2');
  for (const t of tries) {
    if (!t || t.includes('..') || t.startsWith('/') || t.includes(':')) continue;
    const f = child(game, t);
    if (f && statSync(f).isFile()) return f;
  }
  return null;
}

export function rubyFiles(dir: string, prefix: string, out: [Buffer, string][], depth: number): void {
  if (depth > 6) return;
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const name = prefix + e.name.toLowerCase();
    if (e.isDirectory()) rubyFiles(join(dir, e.name), name + '/', out, depth + 1);
    else if (name.endsWith('.rb')) out.push([Buffer.from(name), join(dir, e.name)]);
  }
}

function ends(path: string, sha: Hash): void {
  const fd = openSync(path, 'r');
  try {
    const size = statSync(path).size;
    const head = Buffer.alloc(8);
    head.writeBigUInt64BE(BigInt(size));
    sha.update(head);
    const part = Buffer.alloc(Math.min(size, MB));
    readSync(fd, part, 0, part.length, 0);
    sha.update(part);
    if (size > MB) {
      readSync(fd, part, 0, part.length, size - MB);
      sha.update(part);
    }
  } finally {
    closeSync(fd);
  }
}

// ---------- the scripts file: a Ruby Marshal array of [number, name, zlib text] ----------

export function scriptCodes(raw: Buffer): Buffer[] | null {
  try {
    const m = new Marshal(raw);
    if (m.next() !== 4 || m.next() !== 8 || m.next() !== 0x5b) return null;
    const count = m.integer();
    if (count < 0) return null;
    const out: Buffer[] = [];
    let total = 0;
    for (let i = 0; i < count; i++) {
      if (m.next() !== 0x5b || m.integer() !== 3) return null;
      m.skipSmall();
      m.skipSmall();
      const code = inflateSync(m.string(), { maxOutputLength: MAX_CODE });
      total += code.length;
      if (total > MAX_CODE) return null;
      out.push(code);
    }
    return m.at === raw.length ? out : null;
  } catch {
    return null;
  }
}

const c = (s: string) => s.charCodeAt(0);

class Marshal {
  at = 0;
  constructor(private b: Buffer) {}

  next(): number {
    if (this.at >= this.b.length) throw new Error('end');
    return this.b[this.at++];
  }

  integer(): number {
    const n = (this.next() << 24) >> 24;
    if (n === 0) return 0;
    if (n > 4) return n - 5;
    if (n < -4) return n + 5;
    let v = n < 0 ? -1 : 0;
    for (let i = 0; i < Math.abs(n); i++) {
      v &= ~(255 << (8 * i));
      v |= this.next() << (8 * i);
    }
    return v;
  }

  bytes(): Buffer {
    const n = this.integer();
    if (n < 0 || this.at + n > this.b.length) throw new Error('length');
    return this.b.subarray(this.at, (this.at += n));
  }

  string(): Buffer {
    let t = this.next();
    const ivars = t === c('I');
    if (ivars) t = this.next();
    if (t !== c('"')) throw new Error('string');
    const out = this.bytes();
    if (ivars) {
      for (let i = this.integer(); i > 0; i--) {
        const k = this.next();
        if (k === c(':')) this.bytes();
        else if (k === c(';')) this.integer();
        else throw new Error('ivar');
        const v = this.next();
        if (v === c('"')) this.bytes();
        else if (v === c('@')) this.integer();
        else if (v !== c('T') && v !== c('F')) throw new Error('ivar');
      }
    }
    return out;
  }

  /** The number and the name of a script: read and forgotten. */
  skipSmall(): void {
    const t = this.b[this.at];
    if (t === c('"') || t === c('I')) return void this.string();
    this.at++;
    if (t === c('i') || t === c('@')) this.integer();
    else if (t === c('l')) {
      this.at++;
      const words = this.integer();
      this.at += 2 * words;
    } else if (t !== c('0') && t !== c('T') && t !== c('F')) throw new Error('value');
  }
}
