/**
 * Translation patches shipped as a Windows installer that adapts itself to the
 * version of the game. Same steps and same results as AdaptivePatch.kt, which
 * explains the format. It keeps the installer's own backup folder and log, so
 * a game patched by the installer and one patched here are handled the same way.
 */
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { crc32, deflateSync, inflateSync } from 'node:zlib';

export class PatchStop extends Error {
  constructor(
    public code: string,
    message: string
  ) {
    super(message);
  }
}

export type PatchResult = {
  version: string | null;
  ready: boolean;
  filesChanged: number;
  unknownSentences: number;
  notes: number;
};

const BACKUP = 'Originale spagnolo (non cancellare)';
const LOG = 'registro.txt';
const REPORT = 'Retrodex patch report.txt';

/** Folder of the installer's data inside the archive, or null when it is not such a patch. */
export function dataPrefix(names: string[]): string | null {
  const norm = names.map((n) => n.replaceAll('\\', '/'));
  const hit = norm.find((n) => n.toLowerCase().endsWith('dati/impronte.txt'));
  if (!hit) return null;
  const prefix = hit.slice(0, -'impronte.txt'.length);
  const lower = new Set(norm.map((n) => n.toLowerCase()));
  const wanted = ['impronte.txt', 'regole_codice.txt', 'versioni_verificate.txt'];
  return wanted.every((w) => lower.has((prefix + w).toLowerCase())) ? prefix : null;
}

// ---------- Ruby Marshal 4.8 (the subset RPG Maker data uses) ----------
class UserDef {
  constructor(
    readonly name: Buffer,
    readonly data: Buffer
  ) {}
}
/** A value this patch never changes (hash, object, float...). */
class Opaque {}
type Value = Buffer | UserDef | Opaque | Value[] | number | boolean | null;
const damaged = (what: string) => new PatchStop('ERR_PATCH_DATA', what);

class Reader {
  p = 2;
  private symbols: Buffer[] = [];
  private objects: Value[] = [];
  /** Position of the '"' tag, start of the bytes, length. */
  strings: [number, number, number][] = [];

  constructor(private b: Buffer) {
    if (b.length < 3 || b[0] !== 4 || b[1] !== 8) throw damaged('Unknown data format');
  }

  private int(): number {
    const c = this.b.readInt8(this.p++);
    if (c === 0) return 0;
    if (c > 4) return c - 5;
    if (c < -4) return c + 5;
    let v = 0;
    for (let i = 0; i < Math.abs(c); i++) v += this.b[this.p++] * 2 ** (8 * i);
    if (c < 0) v -= 2 ** (8 * -c);
    return v;
  }

  private bytes(): Buffer {
    const n = this.int();
    if (n < 0 || this.p + n > this.b.length) throw damaged('Damaged data');
    return this.b.subarray(this.p, (this.p += n));
  }

  private symbol(): Buffer {
    const t = this.b[this.p++];
    if (t === 0x3b) return this.symbols[this.int()];
    if (t !== 0x3a) throw damaged('Unexpected symbol');
    const s = this.bytes();
    this.symbols.push(s);
    return s;
  }

  private pairs(symbolKeys: boolean): void {
    for (let n = this.int(); n > 0; n--) {
      if (symbolKeys) this.symbol();
      else this.read();
      this.read();
    }
  }

  private keep<T extends Value>(o: T): T {
    this.objects.push(o);
    return o;
  }

  read(): Value {
    const t = String.fromCharCode(this.b[this.p++]);
    switch (t) {
      case '0':
        return null;
      case 'T':
        return true;
      case 'F':
        return false;
      case 'i':
        return this.int();
      case ':':
      case ';':
        this.p--;
        this.symbol();
        return new Opaque();
      case '@':
        return this.objects[this.int()];
      case '"': {
        const tag = this.p - 1;
        const s = this.bytes();
        this.strings.push([tag, this.p - s.length, s.length]);
        return this.keep(s);
      }
      case '[': {
        const n = this.int();
        const l = this.keep([] as Value[]);
        for (let i = 0; i < n; i++) l.push(this.read());
        return l;
      }
      case 'u': {
        const name = this.symbol();
        return this.keep(new UserDef(name, this.bytes()));
      }
      case 'I': {
        const o = this.read();
        this.pairs(true);
        return o;
      }
      case '{':
      case '}': {
        const o = this.keep(new Opaque());
        this.pairs(false);
        if (t === '}') this.read();
        return o;
      }
      case 'o':
      case 'S': {
        this.symbol();
        const o = this.keep(new Opaque());
        this.pairs(true);
        return o;
      }
      case 'e':
      case 'C':
        this.symbol();
        return this.read();
      case 'U': {
        this.symbol();
        const o = this.keep(new Opaque());
        this.read();
        return o;
      }
      case 'f':
      case 'c':
      case 'm':
      case 'M':
        this.bytes();
        return this.keep(new Opaque());
      case '/':
        this.bytes();
        this.p++;
        return this.keep(new Opaque());
      case 'l': {
        this.p++;
        const words = this.int();
        this.p += 2 * words;
        return this.keep(new Opaque());
      }
    }
    throw damaged('Unknown data type: ' + t.charCodeAt(0));
  }
}

function load(x: Buffer): Value {
  const r = new Reader(x);
  const o = r.read();
  if (r.p !== x.length) throw damaged('Extra data at the end of the file');
  return o;
}

function int(v: number): Buffer {
  if (v === 0) return Buffer.from([0]);
  if (v > 0 && v < 123) return Buffer.from([v + 5]);
  if (v < 0 && v > -124) return Buffer.from([(v - 5) & 255]);
  const r: number[] = [];
  let x = v;
  while (r.length < 4) {
    r.push(x & 255);
    x = x >> 8;
    if (x === 0 || x === -1) break;
  }
  return Buffer.from([(v > 0 ? r.length : -r.length) & 255, ...r]);
}

function dump(root: Value): Buffer {
  const out: Buffer[] = [Buffer.from([4, 8])];
  const symbols: string[] = [];
  const tag = (t: string) => out.push(Buffer.from(t));
  const put = (o: Value): void => {
    if (o === null) tag('0');
    else if (typeof o === 'boolean') tag(o ? 'T' : 'F');
    else if (typeof o === 'number') out.push(Buffer.from('i'), int(o));
    else if (Buffer.isBuffer(o)) out.push(Buffer.from('"'), int(o.length), o);
    else if (Array.isArray(o)) {
      out.push(Buffer.from('['), int(o.length));
      o.forEach(put);
    } else if (o instanceof UserDef) {
      tag('u');
      const n = o.name.toString();
      const i = symbols.indexOf(n);
      if (i < 0) {
        symbols.push(n);
        out.push(Buffer.from(':'), int(o.name.length), o.name);
      } else out.push(Buffer.from(';'), int(i));
      out.push(int(o.data.length), o.data);
    } else throw damaged('Unexpected data while writing');
  };
  put(root);
  const bytes = Buffer.concat(out);
  load(bytes);
  return bytes;
}

// ---------- PNG (decoded by hand: exact pixel values are compared) ----------
class Png {
  constructor(
    readonly w: number,
    readonly h: number,
    /** RGBA, one number per pixel. */
    readonly px: Uint32Array
  ) {}

  static read(b: Buffer): Png | null {
    if (b.length < 33 || b.readUInt32BE(0) !== 0x89504e47) return null;
    let w = 0;
    let h = 0;
    let bit = 0;
    let type = 0;
    let pal: Buffer | null = null;
    let tr: Buffer | null = null;
    const data: Buffer[] = [];
    for (let i = 8; i + 8 <= b.length; ) {
      const n = b.readUInt32BE(i);
      const t = b.toString('latin1', i + 4, i + 8);
      const q = i + 8;
      if (t === 'IHDR') {
        w = b.readUInt32BE(q);
        h = b.readUInt32BE(q + 4);
        bit = b[q + 8];
        type = b[q + 9];
        if (b[q + 12] !== 0 || bit === 16) return null;
      } else if (t === 'PLTE') pal = b.subarray(q, q + n);
      else if (t === 'tRNS') tr = b.subarray(q, q + n);
      else if (t === 'IDAT') data.push(b.subarray(q, q + n));
      else if (t === 'IEND') break;
      i = q + n + 4;
    }
    const x = inflateSync(Buffer.concat(data));
    const ch = type === 6 ? 4 : type === 2 ? 3 : type === 4 ? 2 : 1;
    const bpp = Math.max(1, (ch * bit) >> 3);
    const row = (w * ch * bit + 7) >> 3;
    let pr = Buffer.alloc(row);
    let cu = Buffer.alloc(row);
    const px = new Uint32Array(w * h);
    let s = 0;
    for (let y = 0; y < h; y++) {
      const f = x[s++];
      for (let k = 0; k < row; k++) {
        const a = k >= bpp ? cu[k - bpp] : 0;
        const up = pr[k];
        const c = k >= bpp ? pr[k - bpp] : 0;
        let v = x[s++];
        if (f === 1) v += a;
        else if (f === 2) v += up;
        else if (f === 3) v += (a + up) >> 1;
        else if (f === 4) {
          const e = a + up - c;
          const pa = Math.abs(e - a);
          const pb = Math.abs(e - up);
          const pc = Math.abs(e - c);
          v += pa <= pb && pa <= pc ? a : pb <= pc ? up : c;
        }
        cu[k] = v;
      }
      for (let c = 0; c < w; c++) {
        let r: number;
        let g: number;
        let bl: number;
        let al = 255;
        if (bit === 8 && type !== 3) {
          const o = c * ch;
          r = cu[o];
          if (ch >= 3) {
            g = cu[o + 1];
            bl = cu[o + 2];
            if (ch === 4) al = cu[o + 3];
            else if (tr && r === tr[1] && g === tr[3] && bl === tr[5]) al = 0;
          } else {
            g = r;
            bl = r;
            if (ch === 2) al = cu[o + 1];
            else if (tr && r === tr[1]) al = 0;
          }
        } else {
          const v = bit === 8 ? cu[c] : (cu[(c * bit) >> 3] >> (8 - bit - ((c * bit) % 8))) & ((1 << bit) - 1);
          if (type === 3) {
            if (!pal) return null;
            r = pal[v * 3];
            g = pal[v * 3 + 1];
            bl = pal[v * 3 + 2];
            if (tr && v < tr.length) al = tr[v];
          } else {
            r = Math.floor((v * 255) / ((1 << bit) - 1));
            g = r;
            bl = r;
            if (tr && v === tr[1]) al = 0;
          }
        }
        px[y * w + c] = ((r << 24) | (g << 16) | (bl << 8) | al) >>> 0;
      }
      [pr, cu] = [cu, pr];
    }
    return new Png(w, h, px);
  }

  write(): Buffer {
    const chunk = (t: string, d: Buffer) => {
      const x = Buffer.alloc(d.length + 12);
      x.writeUInt32BE(d.length, 0);
      x.write(t, 4, 'latin1');
      d.copy(x, 8);
      x.writeUInt32BE(crc32(x.subarray(4, d.length + 8)), d.length + 8);
      return x;
    };
    const head = Buffer.alloc(13);
    head.writeUInt32BE(this.w, 0);
    head.writeUInt32BE(this.h, 4);
    head[8] = 8;
    head[9] = 6;
    const x = Buffer.alloc(this.h * (this.w * 4 + 1));
    let s = 0;
    for (let y = 0; y < this.h; y++) {
      s++;
      for (let c = 0; c < this.w; c++, s += 4) x.writeUInt32BE(this.px[y * this.w + c], s);
    }
    return Buffer.concat([
      Buffer.from([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]),
      chunk('IHDR', head),
      chunk('IDAT', deflateSync(x)),
      chunk('IEND', Buffer.alloc(0)),
    ]);
  }
}

// ---------- sentence matching ----------
const CODE = /\\(?:[A-Za-z]+\[[^\]]*\]|[A-Za-z]|[^A-Za-z\s])|\{\d+[^}]*\}|<[^>]+>|#\{[^}]*\}/g;
const sha = (x: Buffer) => createHash('sha256').update(x).digest('hex');
const flat = (s: string) =>
  s
    .normalize('NFD')
    .replace(/\p{Mn}/gu, '')
    .replace(/[^\p{L}\p{Nd}]/gu, ' ')
    .toLowerCase()
    .replace(/ +/g, ' ')
    .trim();
const codes = (s: string) =>
  (s.match(CODE) ?? [])
    .filter((x) => x !== '\\n')
    .sort()
    .join('|');
const clean = (s: string) => s.replace(CODE, ' ');

function dist(a: string, b: string): number {
  if (Math.abs(a.length - b.length) > 1) return 9;
  let p = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) {
    const q = [i];
    for (let j = 1; j <= b.length; j++)
      q[j] = Math.min(q[j - 1] + 1, p[j] + 1, p[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    p = q;
  }
  return p[b.length];
}

/** The same sentence with one typo fixed. */
function typo(a: string, b: string): boolean {
  const x = a.split(' ');
  const y = b.split(' ');
  if (x.length !== y.length || x.length < 4) return false;
  let d = 0;
  for (let i = 0; i < x.length; i++)
    if (x[i] !== y[i]) {
      if (++d > Math.max(1, Math.floor(x.length / 12))) return false;
      if (x[i].length < 4 || y[i].length < 4 || /\p{Nd}/u.test(x[i] + y[i]) || dist(x[i], y[i]) > 1) return false;
    }
  return true;
}

class Index {
  private exact = new Map<string, string>();
  private flats = new Map<string, [string, string]>();
  private words = new Map<number, string[]>();

  put(k: string, v: string): void {
    if (this.exact.has(k)) return;
    this.exact.set(k, v);
    const f = flat(clean(k));
    if (f.length < 8 || this.flats.has(f)) return;
    this.flats.set(f, [codes(k), v]);
    const n = f.split(' ').length;
    if (!this.words.has(n)) this.words.set(n, []);
    this.words.get(n)!.push(f);
  }

  find(k: string): string | null {
    const hit = this.exact.get(k);
    if (hit !== undefined) return hit;
    const f = flat(clean(k));
    if (f.length < 8) return null;
    const c = codes(k);
    const same = this.flats.get(f);
    if (same) return same[0] === c ? same[1] : null;
    for (const x of this.words.get(f.split(' ').length) ?? []) {
      const e = this.flats.get(x)!;
      if (Math.abs(x.length - f.length) <= 4 && e[0] === c && typo(x, f)) return e[1];
    }
    return null;
  }
}

/** Paths as keys whatever their letter case, in order. */
class PathMap<T> {
  private map = new Map<string, [string, T]>();
  has = (k: string) => this.map.has(k.toLowerCase());
  get = (k: string) => this.map.get(k.toLowerCase())?.[1];
  set(k: string, v: T): void {
    this.map.set(k.toLowerCase(), [this.map.get(k.toLowerCase())?.[0] ?? k, v]);
  }
  get size() {
    return this.map.size;
  }
  entries = () => [...this.map.entries()].sort((a, b) => (a[0] < b[0] ? -1 : 1)).map(([, e]) => e);
}

// ---------- the installer ----------
const text = (o: Value | undefined) => (Buffer.isBuffer(o) ? o.toString('utf8') : '');
const isText = (s: string) => /\p{L}/u.test(s);
const unescape = (s: string) => s.replaceAll('<<tab>>', '\t').replaceAll('<<n>>', '\n').replaceAll('<<t>>', '\t');

export class AdaptivePatch {
  private unknown: string[] = [];
  private notes: string[] = [];
  private log = new PathMap<string>();
  private changed = new PathMap<Buffer>();
  private sources = new PathMap<Buffer>();
  private mapNames = new Map<string, string>();

  constructor(
    private game: string,
    private data: string,
    private say: (step: string) => void = () => {},
    /** Only for tests: adapt even when ready-made files exist. */
    private alwaysAdapt = false
  ) {}

  /** Paths come from the patch's lists: never let one leave its folder. */
  private safe(r: string): string {
    const n = r.replaceAll('\\', '/');
    if (n.startsWith('/') || n.split('/').includes('..') || n.includes(':'))
      throw damaged('Invalid path in the patch: ' + r);
    return n;
  }
  private gamePath = (r: string) => join(this.game, this.safe(r));
  private backupPath = (r: string) => join(this.game, BACKUP, this.safe(r));
  private dataFile = (r: string) => readFileSync(join(this.data, this.safe(r)));
  private rows = (file: Buffer) =>
    file
      .toString('utf8')
      .replace(/^\uFEFF/, '')
      .split(/\r?\n/)
      .filter(Boolean)
      .map((l) => l.split('\t'));

  private source(r: string): Buffer | null {
    const known = this.sources.get(r);
    if (known) return known;
    const f = this.gamePath(r);
    if (!existsSync(f)) return null;
    let x = readFileSync(f);
    // Written by an earlier install of this patch: start again from the kept original.
    if (this.log.get(r) === sha(x) && existsSync(this.backupPath(r))) x = readFileSync(this.backupPath(r));
    this.sources.set(r, x);
    return x;
  }

  private pairs(u: UserDef): [Value[], Value[]] {
    const l = load(u.data) as Value[];
    return [l[0] as Value[], l[1] as Value[]];
  }

  private merge(t: UserDef, r: UserDef | null, index: Index, where: string, n: { total: number; ok: number }): UserDef {
    const [k, v] = this.pairs(t);
    const [rk, rv] = r ? this.pairs(r) : [[], []];
    const ref = new Map<string, Value>();
    rk.forEach((key, j) => ref.set(text(key), rv[j]));
    const seen = new Set<string>();
    for (let j = 0; j < k.length; j++) {
      const x = text(k[j]);
      seen.add(x);
      const counts = isText(x);
      if (counts) n.total++;
      if (ref.has(x)) {
        v[j] = ref.get(x)!;
        if (counts) n.ok++;
        continue;
      }
      const z = index.find(x);
      if (z !== null) {
        v[j] = Buffer.from(z);
        if (counts) n.ok++;
      } else if (counts) this.unknown.push(`${where}\t${x}`);
    }
    rk.forEach((key, j) => {
      if (!seen.has(text(key))) {
        k.push(key);
        v.push(rv[j]);
      }
    });
    return new UserDef(t.name, dump([k, v]));
  }

  private messages(src: Buffer): void {
    this.say('messages');
    const t = load(src) as Value[];
    const it = load(this.dataFile('file/Data/messages.dat')) as Value[];
    const es = load(this.dataFile('liste_spagnole.dat')) as Value[];
    if (!Array.isArray(t) || t.length !== it.length || !Array.isArray(t[0]))
      throw new PatchStop('ERR_PATCH_VERSION', 'The texts of this game version have a different shape');
    const tm = t[0] as Value[];
    const im = it[0] as Value[];
    const common = new Index();
    const learn = (u: Value, into: Index) => {
      if (!(u instanceof UserDef)) return;
      const [k, v] = this.pairs(u);
      k.forEach((key, j) => into.put(text(key), text(v[j])));
    };
    for (let i = im.length - 1; i >= 1; i--) learn(im[i], common);
    learn(im[0], common);
    const maps = { total: 0, ok: 0 };
    for (let i = 0; i < Math.max(tm.length, im.length); i++) {
      if (i >= tm.length) tm.push(im[i]);
      else if (tm[i] instanceof UserDef) {
        const other = im[i];
        tm[i] = this.merge(tm[i] as UserDef, other instanceof UserDef ? other : null, common, `Map ${i}`, maps);
      } else if (tm[i] === null && i < im.length) tm[i] = im[i];
    }
    if (!maps.total || maps.ok * 2 < maps.total)
      throw new PatchStop('ERR_PATCH_WRONG_GAME', `Only ${maps.ok} of ${maps.total} sentences recognised`);
    for (let sec = 1; sec < t.length; sec++) {
      const tu = t[sec];
      const iu = it[sec];
      if (!(tu instanceof UserDef) || !(iu instanceof UserDef)) continue;
      const x = new Index();
      learn(iu, x);
      t[sec] = this.merge(tu, iu, x, `Section ${sec}`, { total: 0, ok: 0 });
    }
    const head: Record<number, number> = { 2: 1, 3: 1, 6: 5, 8: 7, 9: 7, 11: 10 };
    const orig = load(src) as Value[]; // names still in the original language
    for (let sec = 1; sec < t.length; sec++) {
      const a = t[sec];
      const e = es[sec];
      const bl = it[sec];
      if (!Array.isArray(a) || !Array.isArray(e) || !Array.isArray(bl)) continue;
      const first = (list: Value[]) => {
        const m = new Map<string, number>();
        for (let i = list.length - 1; i >= 0; i--) if (Buffer.isBuffer(list[i])) m.set(text(list[i]), i);
        return m;
      };
      const where = first(e);
      if (sec === 21) e.forEach((x, i) => Buffer.isBuffer(x) && this.mapNames.set(text(x), text(bl[i])));
      const hs = head[sec];
      const ca = hs !== undefined && Array.isArray(orig[hs]) ? (orig[hs] as Value[]) : null;
      const ce = hs !== undefined && Array.isArray(es[hs]) ? (es[hs] as Value[]) : null;
      const cd = ce && first(ce);
      // Name and text together: some items share the same name.
      const pair = new Map<string, number>();
      if (ce) for (let i = Math.min(ce.length, e.length) - 1; i >= 0; i--) pair.set(`${text(ce[i])}\0${text(e[i])}`, i);
      const numbers = (s: string) => s.replace(/\D+/g, ' ').trim();
      for (let i = 0; i < a.length; i++) {
        const x = text(a[i]);
        if (!Buffer.isBuffer(a[i]) || !x.trim()) continue;
        let j = -1;
        if (ca && i < ca.length) {
          const name = text(ca[i]);
          let c = pair.get(`${name}\0${x}`) ?? -1;
          if (c < 0) {
            if (ce && i < ce.length && text(ce[i]) === name) c = i;
            else if (name) c = cd?.get(name) ?? -1;
          }
          if (c >= 0 && c < e.length) {
            const y = text(e[c]);
            if (y === x || sec <= 3 || numbers(x) === numbers(y)) j = c;
          }
        } else if (!ca && i < e.length && text(e[i]) === x) j = i;
        if (j < 0) j = where.get(x) ?? -1;
        const tr = j >= 0 ? bl[j] : null;
        if (Buffer.isBuffer(tr)) a[i] = tr;
        else if (isText(x)) this.unknown.push(`List ${sec} #${i}\t${x}`);
      }
    }
    this.changed.set('Data/messages.dat', dump(t));
  }

  private scripts(src: Buffer): void {
    this.say('scripts');
    const l = load(src);
    if (!Array.isArray(l)) throw new PatchStop('ERR_PATCH_VERSION', 'Game code not recognised');
    const rules = new Map<string, [string, string][]>();
    for (const c of this.rows(this.dataFile('regole_codice.txt'))) {
      if (c.length < 3) continue;
      if (!rules.has(c[0])) rules.set(c[0], []);
      rules.get(c[0])!.push([unescape(c[1]), unescape(c[2])]);
    }
    let loads = false;
    const seen = new Set<string>();
    for (const sc of l) {
      if (!Array.isArray(sc) || sc.length < 3) continue;
      const name = text(sc[1]);
      const system = name === 'PSystem_System';
      if (!rules.has(name) && !system) continue;
      seen.add(name);
      const before = inflateSync(sc[2] as Buffer).toString('utf8');
      const rows = before.split('\n');
      if (system)
        for (let i = 0; i < rows.length; i++)
          if (rows[i].includes('pbLoadMessages(') && rows[i].includes('LANGUAGES[') && rows[i + 1]?.trim() === 'end') {
            rows.splice(i + 1, 0, `  else; pbLoadMessages("Data/messages.dat")${rows[i].endsWith('\r') ? '\r' : ''}`);
            loads = true;
            i++;
          }
      for (const [oldLine, newLine] of rules.get(name) ?? []) {
        let n = 0;
        const a = oldLine.trim();
        for (let i = 0; i < rows.length; i++) {
          if (rows[i].trim() !== a) continue;
          const indent = rows[i].slice(0, rows[i].length - rows[i].trimStart().length);
          const end = rows[i].endsWith('\r') ? '\r' : '';
          const parts = newLine.split('\n');
          rows[i] = parts
            .map((p) => p.replace(/\r+$/, ''))
            .map((x) => (parts.length === 1 ? indent + x.trim() : x) + end)
            .join('\n');
          n++;
        }
        if (!n) {
          // The line changed: try with just the quoted sentence.
          const ma = /"(?:[^"\\]|\\.){10,}"/.exec(a)?.[0];
          const mb = /"(?:[^"\\]|\\.){4,}"/.exec(newLine)?.[0];
          if (ma && mb && a.replaceAll(ma, '') === newLine.trim().replaceAll(mb, ''))
            for (let i = 0; i < rows.length; i++)
              if (rows[i].includes(ma)) {
                rows[i] = rows[i].replaceAll(ma, () => mb);
                n++;
              }
        }
        if (!n) this.notes.push(`Code, section ${name}: not found -> ${a}`);
      }
      const after = rows.join('\n');
      if (after !== before) sc[2] = deflateSync(Buffer.from(after));
    }
    for (const n of rules.keys()) if (!seen.has(n)) this.notes.push(`Code: missing section ${n}`);
    if (!loads) throw new PatchStop('ERR_PATCH_VERSION', 'The place where the game loads translations was not found');
    this.changed.set('Data/Scripts.rxdata', dump(l));
  }

  private replaceStrings(x: Buffer, f: (s: string) => string): Buffer | null {
    const r = new Reader(x);
    r.read();
    const out: Buffer[] = [];
    let p = 0;
    for (const [tag, start, length] of r.strings) {
      const a = x.toString('utf8', start, start + length);
      const b = f(a);
      if (b === a) continue;
      const y = Buffer.from(b);
      out.push(x.subarray(p, tag), Buffer.from('"'), int(y.length), y);
      p = start + length;
    }
    if (!out.length) return null;
    const all = Buffer.concat([...out, x.subarray(p)]);
    load(all);
    return all;
  }

  private maps(): void {
    this.say('maps');
    const infos = this.source('Data/MapInfos.rxdata');
    const named = infos && this.replaceStrings(infos, (a) => this.mapNames.get(a) ?? a);
    if (named) this.changed.set('Data/MapInfos.rxdata', named);
    const rules = this.rows(this.dataFile('regole_mappe.txt')).filter((r) => r.length >= 3);
    for (const n of readdirSync(this.gamePath('Data')).filter((f) => /^Map\d+\.rxdata$/i.test(f)).sort()) {
      const x = this.source('Data/' + n);
      if (!x) continue;
      const all = x.toString('utf8');
      const mine = rules.filter((r) => (r[0] === '*' || r[0].toLowerCase() === n.toLowerCase()) && all.includes(r[1]));
      if (!mine.length) continue;
      const y = this.replaceStrings(x, (a) => mine.reduce((s, r) => s.replaceAll(r[1], () => r[2]), a));
      if (y) this.changed.set('Data/' + n, y);
    }
  }

  /** Each translated picture is split in zones: one changes only if identical to the known original. */
  private picture(r: string, x: Buffer): Buffer | null {
    const p = Png.read(x);
    if (!p) {
      this.notes.push('Picture in an unexpected format: ' + r);
      return null;
    }
    const zones = this.dataFile(`zone/${r}.bin`);
    const w = zones.readInt32LE(0);
    const total = zones.readInt32LE(8);
    let at = 12;
    let done = 0;
    const same = (a: number, b: number) => a === b || ((a & 255) === 0 && (b & 255) === 0);
    for (let z = 0; z < total; z++) {
      const n = zones.readInt32LE(at);
      const start = at + 4;
      at = start + n * 12;
      let ok = p.w === w;
      for (let i = start; ok && i < at; i += 12) {
        const px = zones.readUInt16LE(i);
        const py = zones.readUInt16LE(i + 2);
        ok = px < p.w && py < p.h && same(p.px[py * w + px], zones.readUInt32LE(i + 4));
      }
      if (!ok) continue;
      done++;
      for (let i = start; i < at; i += 12)
        p.px[zones.readUInt16LE(i + 2) * w + zones.readUInt16LE(i)] = zones.readUInt32LE(i + 8);
    }
    if (done < total)
      this.notes.push(
        done
          ? `Picture differs in this version, translated in part (${done} of ${total} zones): ${r}`
          : 'Picture differs in this version, left as it is: ' + r
      );
    return done ? p.write() : null;
  }

  install(): PatchResult {
    const logFile = join(this.game, BACKUP, LOG);
    if (existsSync(logFile))
      for (const c of this.rows(readFileSync(logFile))) if (c.length === 2) this.log.set(c[0], c[1]);
    const msg = this.source('Data/messages.dat');
    const scr = this.source('Data/Scripts.rxdata');
    if (!msg || !scr) throw new PatchStop('ERR_PATCH_WRONG_GAME', 'Game data missing');
    /** path → [original, translated] */
    const prints = new PathMap<[string, string]>();
    for (const c of this.rows(this.dataFile('impronte.txt'))) if (c.length >= 3) prints.set(c[0], [c[1], c[2]]);
    if (sha(scr) === prints.get('Data/Scripts.rxdata')?.[1] || sha(msg) === prints.get('Data/messages.dat')?.[1])
      throw new PatchStop('ERR_PATCH_ALREADY', 'This game is already translated');
    let version: string | null = null;
    const isData = (r: string) => r.startsWith('Data/');
    const data = prints.entries().filter(([r]) => isData(r));
    const ready = !this.alwaysAdapt && data.every(([r, h]) => {
      const y = this.source(r);
      return !!y && sha(y) === h[0];
    });
    if (ready) for (const [r] of data) this.changed.set(r, this.dataFile('file/' + r));
    else {
      for (const c of this.rows(this.dataFile('versioni_verificate.txt')))
        if (c.length >= 3 && sha(scr) === c[1] && sha(msg) === c[2]) version = c[0];
      this.scripts(scr);
      this.messages(msg);
      this.maps();
    }
    this.say('pictures');
    for (const [r, h] of prints.entries().filter(([p]) => !isData(p))) {
      if (h[0] === '-') {
        if (!existsSync(this.gamePath(r)) || this.log.has(r)) this.changed.set(r, this.dataFile('file/' + r));
        continue;
      }
      const x = this.source(r);
      if (!x) {
        this.notes.push('Picture missing in this version: ' + r);
        continue;
      }
      const hash = sha(x);
      if (hash === h[1]) continue;
      if (hash === h[0]) {
        this.changed.set(r, this.dataFile('file/' + r));
        continue;
      }
      try {
        const y = this.picture(r, x);
        if (y) this.changed.set(r, y);
      } catch (e) {
        this.notes.push(`Picture not readable: ${r} (${(e as Error).message})`);
      }
    }
    this.say('writing');
    this.write(logFile);
    const report = [
      'TRANSLATION PATCH REPORT',
      ready
        ? 'Ready-made files for this version.'
        : version
          ? `Version ${version}: the patch was verified on this version.`
          : 'Version never tested by the patch author: translation adapted.',
      `Files changed: ${this.changed.size}`,
      '',
      `SENTENCES THE PATCH DOES NOT KNOW (left untranslated): ${this.unknown.length}`,
      ...this.unknown.map((u) => u.replaceAll('\r', '').replaceAll('\n', '\\n')),
      '',
      `OTHER NOTES: ${this.notes.length}`,
      ...this.notes,
    ];
    writeFileSync(join(this.game, REPORT), report.join('\n') + '\n');
    return {
      version,
      ready,
      filesChanged: this.changed.size,
      unknownSentences: this.unknown.length,
      notes: this.notes.length,
    };
  }

  /** 1) keep the originals; 2) log; 3) write. On failure everything is put back. */
  private write(logFile: string): void {
    const put = (path: string, x: Buffer | string) => {
      mkdirSync(dirname(path), { recursive: true });
      writeFileSync(path, x);
    };
    const before: [string, Buffer | null][] = [];
    for (const [r] of this.changed.entries()) {
      const f = this.gamePath(r);
      const was = existsSync(f) ? readFileSync(f) : null;
      before.push([f, was]);
      const s = this.sources.get(r);
      if (!was || !s) continue;
      put(this.backupPath(r), s);
      if (statSync(this.backupPath(r)).size !== s.length || sha(readFileSync(this.backupPath(r))) !== sha(s))
        throw new PatchStop('ERR_PATCH_WRITE', 'Cannot keep the original files (disk full?)');
    }
    // Files translated by an earlier install that are no longer translated stay in the log.
    const log = new PathMap<string>();
    for (const [r, h] of this.log.entries()) {
      const f = this.gamePath(r);
      if (!this.changed.has(r) && existsSync(this.backupPath(r)) && existsSync(f) && sha(readFileSync(f)) === h) log.set(r, h);
    }
    for (const [r, x] of this.changed.entries()) log.set(r, sha(x));
    const oldLog = existsSync(logFile) ? readFileSync(logFile) : null;
    try {
      put(logFile, log.entries().map(([r, h]) => `${r}\t${h}\r\n`).join(''));
      for (const [r, x] of this.changed.entries()) {
        put(this.gamePath(r), x);
        if (sha(readFileSync(this.gamePath(r))) !== log.get(r)) throw new Error('Write failed: ' + r);
      }
    } catch (e) {
      for (const [f, x] of [...before, [logFile, oldLog] as [string, Buffer | null]])
        try {
          if (x) writeFileSync(f, x);
          else rmSync(f, { force: true });
        } catch {
          // Put back as much as possible.
        }
      throw new PatchStop('ERR_PATCH_WRITE', `Cannot write into the game folder: ${(e as Error).message}`);
    }
  }
}
