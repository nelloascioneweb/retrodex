/**
 * The files inside an installer made with Inno Setup, read without running it.
 * The same layout as emulators/archive/rdx_inno.c, which explains it; here the
 * bundled 7-Zip unpacks the data, one long stream that it writes back to us.
 */
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { closeSync, copyFileSync, mkdirSync, openSync, readSync, statSync, writeSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { crc32 } from 'node:zlib';

const VERSION = 'Inno Setup Setup Data (6.6.1)';
const MARK = Buffer.from('72446c507453cde6d77b0b2a', 'hex');
const PLACE = 89;
const CALLS = 4;
const LOCKED = 8;
const PACKED = 16;

/** "installer": Retrodex can't open it; "password"; "damaged". */
export class InnoError extends Error {
  constructor(
    public why: 'installer' | 'password' | 'damaged',
    message: string
  ) {
    super(message);
  }
}
const damaged = (what = 'The installer is incomplete or damaged') => new InnoError('damaged', what);

type Place = { start: number; from: number; size: number; stored: number; sha: Buffer; flags: number; names: string[] };

function read(fd: number, at: number, length: number): Buffer {
  const b = Buffer.alloc(length);
  let n = 0;
  for (let k = 1; k > 0 && n < length; n += k) k = readSync(fd, b, n, length - n, at + n);
  return b.subarray(0, n);
}

/** Runs 7-Zip on a stream: `head`, then the bytes of the file; `onData` gets what comes out. */
function unpack(exe: string, type: 'lzma' | 'xz', source: () => Generator<Buffer>, onData: (b: Buffer) => void, anyEnd = false): Promise<void> {
  return new Promise((done, fail) => {
    const p = spawn(exe, ['e', `-t${type}`, '-si', '-so', '-bd'], { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    let err = '';
    let failure: unknown = null;
    const stop = (e: unknown) => {
      failure ??= e;
      p.kill();
    };
    p.stderr.setEncoding('utf8').on('data', (d: string) => (err = (err + d).slice(-2000)));
    p.stdout.on('data', (b: Buffer) => {
      if (failure) return;
      try {
        onData(b);
      } catch (e) {
        stop(e);
      }
    });
    // It may close its input as soon as it has all it needs.
    p.stdin.on('error', () => {});
    p.on('error', fail);
    p.on('close', (code) => {
      if (failure) fail(failure);
      else if (code === 0 || code === 1 || anyEnd) done();
      else fail(damaged(err.split(/\r?\n/).find((l) => /error/i.test(l)) ?? `7-Zip ${code}`));
    });
    const chunks = source();
    const more = () => {
      try {
        for (;;) {
          const c = chunks.next();
          if (c.done) return void p.stdin.end();
          if (!p.stdin.write(c.value)) return void p.stdin.once('drain', more);
        }
      } catch (e) {
        stop(e);
      }
    };
    more();
  });
}

function* part(fd: number, at: number, length: number): Generator<Buffer> {
  for (let n = 0; n < length; ) {
    const b = read(fd, at + n, Math.min(1 << 20, length - n));
    if (!b.length) throw damaged();
    yield b;
    n += b.length;
  }
}

/** The 13 bytes of a .lzma file: settings and size (-1 = not known). */
function lzmaHead(props: Buffer, size: number): Buffer {
  const b = Buffer.alloc(13);
  props.copy(b, 0, 0, 5);
  b.writeBigInt64LE(BigInt(size), 5);
  return b;
}

const word = (n: number) => {
  const b = Buffer.alloc(4);
  b.writeUInt32LE(n >>> 0);
  return b;
};
const varint = (n: number) => {
  const b: number[] = [];
  for (; n >= 128; n = Math.floor(n / 128)) b.push((n % 128) + 128);
  return Buffer.from([...b, n]);
};
const sealed = (b: Buffer) => {
  const full = Buffer.concat([b, Buffer.alloc((4 - (b.length % 4)) % 4)]);
  return Buffer.concat([full, word(crc32(full))]);
};

/** LZMA2 data dressed as an .xz file, the only way 7-Zip reads it. */
export function* xz(props: number, data: Generator<Buffer>, packed: number, size: number): Generator<Buffer> {
  const flags = Buffer.from([0, 0]);
  yield Buffer.concat([Buffer.from([0xfd, 0x37, 0x7a, 0x58, 0x5a, 0]), flags, word(crc32(flags))]);
  const head = sealed(Buffer.from([2, 0, 0x21, 1, props]));
  yield head;
  yield* data;
  yield Buffer.alloc((4 - (packed % 4)) % 4);
  const index = sealed(Buffer.concat([Buffer.from([0, 1]), varint(head.length + packed), varint(size)]));
  yield index;
  const tail = Buffer.concat([word(index.length / 4 - 1), flags]);
  yield Buffer.concat([word(crc32(tail)), tail, Buffer.from('YZ')]);
}

/** A block of the lists: pieces of 4 KB with their CRC, LZMA inside. */
async function block(exe: string, fd: number, at: number, end: number): Promise<{ data: Buffer; next: number }> {
  const head = read(fd, at, 9);
  if (head.length < 9 || crc32(head.subarray(4)) !== head.readUInt32LE(0)) throw damaged();
  const stored = head.readUInt32LE(4);
  const next = at + 9 + stored;
  if (next > end || stored > 256 << 20) throw damaged();
  const raw = read(fd, at + 9, stored);
  const pieces: Buffer[] = [];
  for (let i = 0; i < raw.length; i += 4100) {
    const p = raw.subarray(i + 4, i + 4100);
    if (raw.length - i < 5 || crc32(p) !== raw.readUInt32LE(i)) throw damaged();
    pieces.push(p);
  }
  const all = Buffer.concat(pieces);
  if (!head[8]) return { data: all, next };
  if (all.length < 5) throw damaged();
  const out: Buffer[] = [];
  let size = 0;
  // How long it is is written nowhere: 7-Zip gives everything, then says that the
  // end is missing. The CRC above already says that the data is good.
  const source = function* () {
    yield Buffer.concat([lzmaHead(all, -1), all.subarray(5)]);
  };
  const keep = (b: Buffer) => {
    if ((size += b.length) > 256 << 20) throw damaged();
    out.push(b);
  };
  await unpack(exe, 'lzma', source, keep, true);
  return { data: Buffer.concat(out), next };
}

/** "{app}\Data\x" as "Data/x"; null when it is not in the game's folder. */
function gamePath(name: string): string | null {
  if (!/^\{app\}\\/i.test(name)) return null;
  const path = name.slice(6).replaceAll('\\', '/');
  // eslint-disable-next-line no-control-regex
  if (/[\x00-\x1f:{]/.test(path) || path.split('/').some((p) => !p || p === '..')) throw new InnoError('installer', 'A file with a name that is not allowed');
  return path;
}

function takeNames(lists: Buffer, places: Place[]): void {
  const named = new Set<number>();
  for (let i = 8; i + 2 <= lists.length; i++) {
    // Before it, the source: empty when the file is in the installer.
    if (lists[i] !== 0x7b || lists[i + 1] || lists.readUInt32LE(i - 8)) continue;
    const n = lists.readUInt32LE(i - 4);
    if (n < 4 || n % 2 || n > 2048 || n > lists.length - i) continue;
    let at = i + n;
    let t = 0;
    for (; t < 14 && lists.length - at >= 4; t++) {
      const m = lists.readUInt32LE(at);
      if (m > 65536 || m > lists.length - at - 4) break;
      at += 4 + m;
    }
    if (t < 14 || lists.length - at < 33 + 20 + 16) continue;
    at += 33 + 20;
    const place = lists.readUInt32LE(at);
    if (place >= places.length || lists.subarray(at - 10, at).some(Boolean)) continue;
    named.add(place);
    const path = gamePath(lists.toString('utf16le', i, i + n));
    if (path && !places[place].names.includes(path)) places[place].names.push(path);
    i += n - 1;
  }
  if (named.size < places.length) throw new InnoError('installer', 'Some files have no name');
}

/** Undoes the change of the jump instructions of programs (see rdx_inno.c). */
function undoCalls(b: Buffer): void {
  for (let i = 0; i + 5 <= b.length; ) {
    if ((b[i] !== 0xe8 && b[i] !== 0xe9) || 0x10000 - (i % 0x10000) < 5) {
      i++;
      continue;
    }
    i += 5;
    if (b[i - 1] !== 0 && b[i - 1] !== 0xff) continue;
    const to = (b.readUIntLE(i - 4, 3) - i) & 0xffffff;
    b.writeUIntLE(to, i - 4, 3);
    if (to & 0x800000) b[i - 1] ^= 0xff;
  }
}

export class Inno {
  private constructor(
    private exe: string,
    private path: string,
    private data: number,
    private places: Place[]
  ) {}

  static async open(exe: string, path: string): Promise<Inno> {
    const fd = openSync(path, 'r');
    try {
      const end = statSync(path).size;
      const program = read(fd, 0, 4 << 20);
      const t = program.indexOf(MARK);
      if (t < 0 || t + 64 > program.length) throw new InnoError('installer', 'Not made with Inno Setup');
      const kind = program.readUInt32LE(t + 12);
      if (kind !== 1 && kind !== 2) throw new InnoError('installer', 'Unknown kind of Inno Setup');
      const [total, lists, data] =
        kind === 2
          ? [16, 40, 48].map((o) => Number(program.readBigInt64LE(t + o)))
          : [16, 32, 36].map((o) => program.readUInt32LE(t + o));
      if (total > end || lists <= 0 || lists + 121 > end) throw damaged();
      const head = read(fd, lists, 121);
      const version = head.toString('latin1', 0, 64).replace(/\0+$/, '');
      if (version !== VERSION) throw new InnoError('installer', 'Another version: ' + version.replace(/[^ -~]/g, '?'));
      if (head[68]) throw new InnoError('password', 'The installer has a password');
      if (data <= 0) throw new InnoError('installer', 'Its data is in separate files');
      const first = await block(exe, fd, lists + 117, end);
      const { data: b } = await block(exe, fd, first.next, end);
      if (!b.length || b.length % PLACE) throw new InnoError('installer', 'Unexpected list of files');
      const places: Place[] = [];
      for (let i = 0; i < b.length; i += PLACE) {
        const n = (o: number) => Number(b.readBigInt64LE(i + o));
        const p: Place = { start: n(8), from: n(16), size: n(24), stored: n(32), sha: b.subarray(i + 40, i + 72), flags: b[i + 88], names: [] };
        if (b.readInt32LE(i) || b.readInt32LE(i + 4)) throw new InnoError('installer', 'Its data is in separate files');
        if (p.flags & LOCKED) throw new InnoError('password', 'The installer has a password');
        if ([p.start, p.from, p.size, p.stored].some((v) => v < 0 || v > 2 ** 44)) throw new InnoError('installer', 'Unexpected list of files');
        places.push(p);
      }
      takeNames(first.data, places);
      return new Inno(exe, path, data, places);
    } finally {
      closeSync(fd);
    }
  }

  files(): { name: string; size: number }[] {
    return this.places.flatMap((p) => p.names.map((name) => ({ name, size: p.size })));
  }

  /** Writes the files (or only `only`) in `dest`, each checked with its SHA-256. */
  async extract(dest: string, onProgress: (part: number) => void, only: string[] = []): Promise<void> {
    const wanted = (p: Place) => p.names.filter((n) => !only.length || only.includes(n));
    const streams = [...new Set(this.places.map((p) => p.start))].map((start) => this.places.filter((p) => p.start === start));
    const useful = streams.filter((s) => s.some((p) => wanted(p).length));
    const all = useful.flat().reduce((n, p) => n + p.size, 0) || 1;
    let before = 0;
    const fd = openSync(this.path, 'r');
    try {
      for (const places of useful) {
        const out = new Files(dest, [...places].sort((a, b) => a.from - b.from), wanted);
        const size = Math.max(...places.map((p) => p.from + p.size));
        const { start, stored, flags } = places[0];
        const at = this.data + start;
        const head = read(fd, at, 9);
        if (head.length < 5 || head.toString('latin1', 0, 4) !== 'zlb\x1a') throw damaged();
        const take = (b: Buffer) => {
          out.take(b);
          onProgress(Math.min(1, (before + out.at) / all));
        };
        if (!(flags & PACKED)) {
          for (const b of part(fd, at + 4, size)) {
            take(b);
            await new Promise(setImmediate);
          }
        } else if (size > 0) {
          const two = head[4] <= 40;
          if (!two && head[4] !== 0x5d) throw new InnoError('installer', 'Unknown compression');
          const props = two ? 1 : 5;
          const packed = stored - props;
          if (packed < 0 || at + 4 + stored > statSync(this.path).size) throw damaged();
          const bytes = part(fd, at + 4 + props, packed);
          const lzma = function* () {
            yield lzmaHead(head.subarray(4), size);
            yield* bytes;
          };
          await unpack(this.exe, two ? 'xz' : 'lzma', two ? () => xz(head[4], bytes, packed, size) : lzma, take);
        }
        out.end();
        before += size;
      }
    } finally {
      closeSync(fd);
    }
  }
}

/** Cuts a stream in its files. */
class Files {
  at = 0;
  private i = 0;
  private fd = -1;
  private path = '';
  private sha = createHash('sha256');
  private held: Buffer[] | null = null;
  private folders = new Set<string>();

  constructor(
    private dest: string,
    private places: Place[],
    private wanted: (p: Place) => string[]
  ) {}

  private create(name: string): string {
    const path = join(this.dest, ...name.split('/'));
    const dir = dirname(path);
    if (!this.folders.has(dir)) mkdirSync(dir, { recursive: true });
    this.folders.add(dir);
    return path;
  }

  private put(b: Buffer): void {
    this.sha.update(b);
    for (let n = 0; this.fd >= 0 && n < b.length; ) n += writeSync(this.fd, b, n);
  }

  /** Starts the files that begin here, closes those that end here. */
  private step(): void {
    for (; this.i < this.places.length; this.i++) {
      const p = this.places[this.i];
      if (this.at < p.from) return;
      if (this.at === p.from && !this.path) {
        const [name] = this.wanted(p);
        this.path = name ? this.create(name) : '-';
        this.fd = name ? openSync(this.path, 'w') : -1;
        this.sha = createHash('sha256');
        this.held = p.flags & CALLS ? [] : null;
      }
      if (this.at < p.from + p.size) return;
      if (this.held) {
        const b = Buffer.concat(this.held);
        undoCalls(b);
        this.put(b);
      }
      this.close();
      if (!this.sha.digest().equals(p.sha)) throw damaged('The installer is damaged: a file is not the one it was made with (' + p.names[0] + ')');
      for (const other of this.wanted(p).slice(1)) copyFileSync(this.path, this.create(other));
      this.path = '';
    }
  }

  private close(): void {
    if (this.fd >= 0) closeSync(this.fd);
    this.fd = -1;
  }

  take(b: Buffer): void {
    try {
      for (let n = 0; n < b.length; ) {
        this.step();
        const p = this.places[this.i];
        if (!p) return;
        const inside = this.at >= p.from;
        const k = Math.min(b.length - n, (inside ? p.from + p.size : p.from) - this.at);
        const piece = b.subarray(n, n + k);
        if (inside) {
          if (this.held) this.held.push(Buffer.from(piece));
          else this.put(piece);
        }
        n += k;
        this.at += k;
      }
      this.step();
    } catch (e) {
      this.close();
      throw e;
    }
  }

  end(): void {
    this.take(Buffer.alloc(0));
    this.close();
    if (this.i < this.places.length) throw damaged();
  }
}
