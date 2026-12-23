import { DurableObject } from 'cloudflare:workers';

import { b64url, gunzip, gzip, hex, randomToken, sha256 } from './crypto';
import { revokeApple, type Env, type Provider } from './providers';

/** Previous versions kept for each save. */
export const KEEP_VERSIONS = 5;
const MAX_FILE = 16 * 1024 * 1024;
const MAX_FILES = 64;
const MAX_SLOTS = 60;
/** Space of one player, compressed. */
const MAX_ACCOUNT = 60 * 1024 * 1024;
/** Rows of the database hold 2 MB at most on every plan. */
const CHUNK = 1_500_000;
const SESSION_MS = 180 * 86_400_000;
const CODE_MS = 5 * 60_000;
/** An uploaded file that no save uses is dropped after this time. */
const ORPHAN_MS = 60 * 60_000;

export type SaveFile = {
  name: string;
  sha: string;
  size: number;
  /** The playthrough it belongs to, when the app can tell. */
  match?: string;
};
export type CommitBody = {
  /** Revision this copy started from (0 = none). */
  base: number;
  /** Keep it only among the previous versions, leaving the current save alone. */
  archive?: boolean;
  files: SaveFile[];
  game: string;
  title: string;
  fp: string;
  label: string;
  system: string;
  savedAt: number;
  playMs: number;
};
export type Reply = { status: number; body?: unknown };
/** What the Worker may ask a player's object (its RPC types do not know `unknown`). */
export type PlayerCalls = Pick<Player, 'loginCode' | 'openSession' | 'call' | 'putBlob' | 'eraseWithCode'>;
type Row = Record<string, SqlStorageValue>;

const no = (status: number, error: string, extra: object = {}): Reply => ({ status, body: { error, ...extra } });

/** Everything about one player: sessions, saves and their previous versions. */
export class Player extends DurableObject<Env> {
  private sql = this.ctx.storage.sql;

  /** Any id reaches an object: only a login fills it, and one never filled answers "signed out". */
  private exists(): boolean {
    return this.sql.exec("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sessions'").toArray().length > 0;
  }

  private create() {
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v TEXT);
      CREATE TABLE IF NOT EXISTS codes (hash TEXT PRIMARY KEY, challenge TEXT, exp INTEGER);
      CREATE TABLE IF NOT EXISTS sessions (hash TEXT PRIMARY KEY, device TEXT, platform TEXT, seen INTEGER);
      CREATE TABLE IF NOT EXISTS slots (id TEXT PRIMARY KEY, game TEXT, title TEXT, fp TEXT, label TEXT, system TEXT, cur INTEGER, seq INTEGER);
      CREATE TABLE IF NOT EXISTS revs (slot TEXT, rev INTEGER, saved_at INTEGER, device TEXT, platform TEXT, play_ms INTEGER, files TEXT, PRIMARY KEY (slot, rev));
      CREATE TABLE IF NOT EXISTS blobs (sha TEXT PRIMARY KEY, size INTEGER, packed INTEGER, at INTEGER);
      CREATE TABLE IF NOT EXISTS chunks (sha TEXT, i INTEGER, data BLOB, PRIMARY KEY (sha, i));
    `);
  }

  private meta(k: string): string | null {
    return (this.sql.exec('SELECT v FROM meta WHERE k = ?', k).toArray()[0]?.v as string) ?? null;
  }

  private setMeta(k: string, v: string | null) {
    if (v === null) this.sql.exec('DELETE FROM meta WHERE k = ?', k);
    else this.sql.exec('INSERT OR REPLACE INTO meta VALUES (?, ?)', k, v);
  }

  // ---------- login ----------

  /** After the provider said who this is: a one-time code for the app that asked. */
  async loginCode(provider: Provider, email: string | null, refresh: string | null, challenge: string): Promise<string> {
    const code = randomToken();
    const hash = hex(await sha256(code));
    this.create();
    this.setMeta('provider', provider);
    if (email) this.setMeta('email', email);
    if (refresh) this.setMeta('refresh', refresh);
    this.sql.exec('DELETE FROM codes WHERE exp < ?', Date.now());
    this.sql.exec('INSERT INTO codes VALUES (?, ?, ?)', hash, challenge, Date.now() + CODE_MS);
    await this.ctx.storage.setAlarm(Date.now() + ORPHAN_MS);
    return code;
  }

  /** Swaps the one-time code for a session. Only the app that started the login knows the verifier. */
  async openSession(code: string, verifier: string, device: string, platform: string): Promise<Reply> {
    const hash = hex(await sha256(code));
    const proof = b64url(await sha256(verifier));
    if (!this.exists()) return no(401, 'code');
    const row = this.sql.exec('SELECT * FROM codes WHERE hash = ?', hash).toArray()[0];
    this.sql.exec('DELETE FROM codes WHERE hash = ?', hash);
    if (!row || (row.exp as number) < Date.now() || row.challenge !== proof) return no(401, 'code');
    const token = randomToken();
    this.sql.exec('INSERT INTO sessions VALUES (?, ?, ?, ?)', hex(await sha256(token)), device, platform, Date.now());
    return { status: 200, body: { token, ...this.who() } };
  }

  private who() {
    return { provider: this.meta('provider'), email: this.meta('email') };
  }

  // ---------- requests of a signed-in device ----------

  /** The device that is asking, or null when its session ended. */
  private async session(token: string): Promise<Row | null> {
    const hash = hex(await sha256(token));
    if (!this.exists()) return null;
    const row = this.sql.exec('SELECT * FROM sessions WHERE hash = ?', hash).toArray()[0];
    if (!row) return null;
    const now = Date.now();
    if ((row.seen as number) < now - SESSION_MS) {
      this.sql.exec('DELETE FROM sessions WHERE hash = ?', hash);
      return null;
    }
    if ((row.seen as number) < now - 86_400_000) this.sql.exec('UPDATE sessions SET seen = ? WHERE hash = ?', now, hash);
    return row;
  }

  async call(token: string, method: string, path: string, body: unknown): Promise<Reply> {
    const session = await this.session(token);
    if (!session) return no(401, 'session');

    const [kind, id, what] = path.split('/').map(decodeURIComponent);
    const route = `${method} ${kind}${id ? '/:id' : ''}${what ? `/${what}` : ''}`;
    switch (route) {
      case 'GET me':
        return { status: 200, body: this.who() };
      case 'DELETE me':
        return this.erase();
      case 'DELETE session':
        this.sql.exec('DELETE FROM sessions WHERE hash = ?', session.hash);
        return { status: 200, body: {} };
      case 'GET saves':
        return { status: 200, body: { saves: this.list() } };
      case 'POST saves/:id':
        return this.commit(id, body as CommitBody, session);
      case 'GET saves/:id/versions':
        return { status: 200, body: { versions: this.versions(id) } };
      case 'POST saves/:id/restore':
        return this.restore(id, Number((body as { rev?: number })?.rev));
      case 'GET blobs/:id':
        return this.blob(id);
      default:
        return no(404, 'route');
    }
  }

  private slotView(s: Row) {
    const rev = this.sql.exec('SELECT * FROM revs WHERE slot = ? AND rev = ?', s.id, s.cur).toArray()[0];
    const old = this.sql.exec('SELECT COUNT(*) AS n FROM revs WHERE slot = ? AND rev <> ?', s.id, s.cur).one().n;
    return { slot: s.id, game: s.game, title: s.title, fp: s.fp, label: s.label, system: s.system, old, ...revView(rev) };
  }

  private list() {
    return this.sql.exec('SELECT * FROM slots').toArray().map((s) => this.slotView(s));
  }

  private one(id: string) {
    const s = this.sql.exec('SELECT * FROM slots WHERE id = ?', id).toArray()[0];
    return s ? this.slotView(s) : null;
  }

  /** Newest first, the current one excluded. */
  private versions(id: string) {
    return this.sql
      .exec(
        'SELECT r.* FROM revs r JOIN slots s ON s.id = r.slot WHERE r.slot = ? AND r.rev <> s.cur ORDER BY r.rev DESC',
        id
      )
      .toArray()
      .map(revView);
  }

  private commit(id: string, b: CommitBody, session: Row): Reply {
    if (!validCommit(id, b)) return no(400, 'commit');
    const slot = this.sql.exec('SELECT * FROM slots WHERE id = ?', id).toArray()[0];
    const cur = (slot?.cur as number) ?? 0;
    // Somebody else saved in the meantime: the player chooses, never us.
    if (!b.archive && cur !== b.base) return no(409, 'conflict', { current: this.one(id) });
    if (b.archive && !slot) return no(409, 'conflict', { current: null });
    if (!slot && (this.sql.exec('SELECT COUNT(*) AS n FROM slots').one().n as number) >= MAX_SLOTS)
      return no(413, 'slots');
    const missing = [...new Set(b.files.map((f) => f.sha))].filter(
      (sha) => !this.sql.exec('SELECT 1 FROM blobs WHERE sha = ?', sha).toArray().length
    );
    if (missing.length) return { status: 422, body: { error: 'missing', missing } };

    const rev = ((slot?.seq as number) ?? 0) + 1;
    this.ctx.storage.transactionSync(() => {
      this.sql.exec(
        'INSERT OR REPLACE INTO slots VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        id, b.game, b.title, b.fp, b.label, b.system, b.archive ? cur : rev, rev
      );
      this.sql.exec(
        'INSERT INTO revs VALUES (?, ?, ?, ?, ?, ?, ?)',
        id, rev, b.savedAt, session.device, session.platform, b.playMs, JSON.stringify(b.files)
      );
      this.trim(id);
    });
    return { status: 200, body: { current: this.one(id) } };
  }

  /** A previous version becomes the current save again, as a new revision. */
  private restore(id: string, rev: number): Reply {
    const slot = this.sql.exec('SELECT * FROM slots WHERE id = ?', id).toArray()[0];
    const old = this.sql.exec('SELECT * FROM revs WHERE slot = ? AND rev = ?', id, rev).toArray()[0];
    if (!slot || !old || slot.cur === rev) return no(404, 'version');
    const next = (slot.seq as number) + 1;
    this.ctx.storage.transactionSync(() => {
      this.sql.exec('UPDATE revs SET rev = ? WHERE slot = ? AND rev = ?', next, id, rev);
      this.sql.exec('UPDATE slots SET cur = ?, seq = ? WHERE id = ?', next, next, id);
      this.trim(id);
    });
    return { status: 200, body: { current: this.one(id) } };
  }

  /** The last versions stay, and always the last one of each device: many saves on one never push out another's. */
  private trim(id: string) {
    this.sql.exec(
      `DELETE FROM revs WHERE slot = ?1 AND rev <> (SELECT cur FROM slots WHERE id = ?1)
         AND rev NOT IN (
           SELECT rev FROM revs WHERE slot = ?1 AND rev <> (SELECT cur FROM slots WHERE id = ?1) ORDER BY rev DESC LIMIT ?2)
         AND rev NOT IN (SELECT MAX(rev) FROM revs WHERE slot = ?1 GROUP BY device, platform)`,
      id, KEEP_VERSIONS
    );
    this.sweep();
  }

  /** Drops files no version uses any more. */
  private sweep() {
    const used = new Set(
      this.sql.exec('SELECT files FROM revs').toArray().flatMap((r) => (JSON.parse(r.files as string) as SaveFile[]).map((f) => f.sha))
    );
    for (const { sha, at } of this.sql.exec('SELECT sha, at FROM blobs').toArray()) {
      if (used.has(sha as string) || (at as number) > Date.now() - ORPHAN_MS) continue;
      this.sql.exec('DELETE FROM blobs WHERE sha = ?', sha);
      this.sql.exec('DELETE FROM chunks WHERE sha = ?', sha);
    }
  }

  // ---------- files ----------

  async putBlob(token: string, sha: string, data: Uint8Array): Promise<Reply> {
    if (!(await this.session(token))) return no(401, 'session');
    if (data.length > MAX_FILE) return no(413, 'size');
    if (hex(await sha256(data)) !== sha) return no(400, 'sha');
    if (this.sql.exec('SELECT 1 FROM blobs WHERE sha = ?', sha).toArray().length) return { status: 200, body: {} };
    const packed = await gzip(data);
    const used = (this.sql.exec('SELECT COALESCE(SUM(packed), 0) AS n FROM blobs').one().n as number) + packed.length;
    if (used > MAX_ACCOUNT) return no(413, 'account');
    this.ctx.storage.transactionSync(() => {
      this.sql.exec('INSERT OR REPLACE INTO blobs VALUES (?, ?, ?, ?)', sha, data.length, packed.length, Date.now());
      this.sql.exec('DELETE FROM chunks WHERE sha = ?', sha);
      for (let i = 0; i * CHUNK < packed.length; i++)
        this.sql.exec('INSERT INTO chunks VALUES (?, ?, ?)', sha, i, packed.slice(i * CHUNK, (i + 1) * CHUNK));
    });
    return { status: 200, body: {} };
  }

  private async blob(sha: string): Promise<Reply> {
    const parts = this.sql.exec('SELECT data FROM chunks WHERE sha = ? ORDER BY i', sha).toArray();
    if (!parts.length) return no(404, 'file');
    const all = new Uint8Array(await new Blob(parts.map((p) => p.data as ArrayBuffer)).arrayBuffer());
    return { status: 200, body: await gunzip(all) };
  }

  // ---------- goodbye ----------

  /** Deletes the account and every copy, at once and for good. */
  private async erase(): Promise<Reply> {
    const refresh = this.meta('refresh');
    if (refresh) await revokeApple(this.env, refresh).catch(() => false);
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
    return { status: 200, body: {} };
  }

  /** Used by the web page: the code proves who is asking. */
  async eraseWithCode(code: string, verifier: string): Promise<Reply> {
    const session = await this.openSession(code, verifier, 'web', 'web');
    return session.status === 200 ? this.erase() : session;
  }

  /** Housekeeping after logins that were never finished and after uploads left halfway. */
  async alarm() {
    if (!this.exists()) return;
    this.sql.exec('DELETE FROM codes WHERE exp < ?', Date.now());
    this.sql.exec('DELETE FROM sessions WHERE seen < ?', Date.now() - SESSION_MS);
    this.sweep();
    const empty = !this.sql.exec('SELECT 1 FROM sessions UNION ALL SELECT 1 FROM slots').toArray().length;
    // A login that never became an account leaves nothing behind.
    if (empty && !this.meta('refresh')) await this.erase();
  }
}

function revView(r: Row) {
  return {
    rev: r.rev,
    savedAt: r.saved_at,
    device: r.device,
    platform: r.platform,
    playMs: r.play_ms,
    files: JSON.parse(r.files as string) as SaveFile[],
  };
}

const text = (v: unknown, max: number) => typeof v === 'string' && v.length <= max;
const count = (v: unknown) => typeof v === 'number' && Number.isSafeInteger(v) && v >= 0;

function validCommit(id: string, b: CommitBody): boolean {
  return (
    !!b &&
    /^[a-z0-9~._-]{3,120}$/.test(id) &&
    count(b.base) &&
    count(b.savedAt) &&
    count(b.playMs) &&
    text(b.game, 80) &&
    text(b.title, 120) &&
    text(b.fp, 64) &&
    text(b.label, 120) &&
    text(b.system, 8) &&
    Array.isArray(b.files) &&
    // An empty save never replaces a full one.
    b.files.length > 0 &&
    b.files.length <= MAX_FILES &&
    b.files.every((f) => validName(f?.name) && /^[0-9a-f]{64}$/.test(f.sha) && count(f.size) && f.size <= MAX_FILE) &&
    b.files.every((f) => f.match === undefined || (typeof f.match === 'string' && /^-?[0-9a-f]{1,32}$/.test(f.match))) &&
    new Set(b.files.map((f) => f.name.toLowerCase())).size === b.files.length
  );
}

/** A plain save file name: it will be written on other devices. */
export function validName(name: unknown): boolean {
  return (
    typeof name === 'string' &&
    name.length <= 120 &&
    // eslint-disable-next-line no-control-regex
    !/[/\\:*?"<>|\x00-\x1f]/.test(name) &&
    /[^.]\.(rxdata|rvdata2?|sav)$/i.test(name)
  );
}
