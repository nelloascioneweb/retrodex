import { gameKey, slotId, versionLabel, type GameInfo } from './identity.ts';
import {
  CloudError,
  ExpiredError,
  OfflineError,
  type Cloud,
  type CloudFile,
  type CloudRevision,
  type CloudSave,
  type Commit,
  type Device,
  type GameMemory,
  type GameState,
  type LocalFile,
  type Memory,
  type MemoryStore,
  type SyncGame,
} from './types.ts';

/** What to do when the player presses play. */
export type PlayAnswer =
  | { kind: 'go'; note?: 'offline' | 'expired' | 'failed' | 'resumed'; from?: CloudSave }
  | { kind: 'pick'; local: LocalSave; cloud: CloudSave }
  | { kind: 'version'; local: LocalSave | null; label: string; cloud: CloudSave };

/** What happened to a save after a game. */
export type SendResult = 'sent' | 'same' | 'nothing' | 'pick' | 'offline' | 'expired' | 'failed';

export type LocalSave = { savedAt: number; playMs: number; files: LocalFile[] };

type Look = {
  info: GameInfo;
  key: string;
  slot: string;
  files: LocalFile[];
  hash: string;
  memory: GameMemory;
};

/** Same files, same text: tells whether two saves are identical. */
export function setHash(files: CloudFile[]): string {
  return files
    .map((f) => `${f.name}:${f.sha}`)
    .sort()
    .join('|');
}

/**
 * The rules of the cloud saves. The device always has the real save: the cloud
 * only gets copies, and nothing here ever deletes a save without keeping it
 * among the previous versions.
 */
export class Sync {
  private readonly device: Device;
  private readonly cloud: Cloud;
  private readonly store: MemoryStore;
  private readonly now: () => number;
  private memory: Memory = { games: {}, cloud: [] };
  private loaded: Promise<void> | null = null;
  /** One job at a time for each game. */
  private queue = new Map<string, Promise<unknown>>();
  /** Saves being written on this device right now. */
  private writing = new Map<string, Promise<unknown>>();

  constructor(device: Device, cloud: Cloud, store: MemoryStore, now: () => number = Date.now) {
    this.device = device;
    this.cloud = cloud;
    this.store = store;
    this.now = now;
  }

  private ready(): Promise<void> {
    return (this.loaded ??= this.store.load().then((m) => {
      if (m) this.memory = m;
    }));
  }

  private save(): Promise<void> {
    return this.store.save(this.memory);
  }

  private alone<T>(path: string, job: () => Promise<T>): Promise<T> {
    const run = (this.queue.get(path) ?? Promise.resolve()).then(job, job);
    this.queue.set(path, run.catch(() => {}));
    return run;
  }

  /** Forgets everything about the account (signed out). The saves stay where they are. */
  async forget(): Promise<void> {
    await this.ready();
    const games = Object.fromEntries(
      Object.entries(this.memory.games).map(([p, m]) => [p, { playMs: m.playMs, ignore: [] }])
    );
    this.memory = { games, cloud: [] };
    await this.save();
  }

  /** Call when a game is deleted from this device: the cloud keeps its copy. */
  async removed(path: string): Promise<void> {
    await this.ready();
    delete this.memory.games[path];
    await this.save();
  }

  /** Adds a session to the time played on this save. */
  async played(path: string, ms: number, totalHere = 0): Promise<void> {
    await this.ready();
    const m = this.memory.games[path];
    if (m) m.playMs += ms;
    // First time this game is seen: start from what the device counted so far.
    else this.memory.games[path] = { playMs: Math.max(totalHere, ms), ignore: [] };
    await this.save();
  }

  /** Time played on this device before the account (by path): the first copy carries it. */
  async counted(totals: Record<string, number>): Promise<void> {
    await this.ready();
    for (const [path, ms] of Object.entries(totals)) {
      const m = (this.memory.games[path] ??= { playMs: 0, ignore: [] });
      m.playMs = Math.max(m.playMs, ms);
    }
    await this.save();
  }

  /** Reads what is in the cloud. */
  async refresh(): Promise<CloudSave[]> {
    await this.ready();
    this.memory.cloud = await this.cloud.list();
    await this.save();
    return this.memory.cloud;
  }

  /** Last known content of the cloud. */
  async known(): Promise<CloudSave[]> {
    await this.ready();
    return this.memory.cloud;
  }

  private async look(game: SyncGame): Promise<Look> {
    const [info, files] = await Promise.all([this.device.info(game.path), this.device.saves(game.path)]);
    const key = gameKey(info, game.title);
    const memory = this.memory.games[game.path] ?? { playMs: 0, ignore: [] };
    // Same code, same save: even if one of the two folders has another title.
    const same = this.memory.cloud.filter((c) => c.fp === info.fp && c.system === info.system);
    const slot = (same.find((c) => c.game === key) ?? same[0])?.slot ?? slotId(key, info.fp);
    return { info, key, slot, files, hash: setHash(files), memory };
  }

  private entry(slot: string): CloudSave | undefined {
    return this.memory.cloud.find((c) => c.slot === slot);
  }

  private stateOf(l: Look): GameState {
    const e = this.entry(l.slot);
    const base = l.memory.base;
    if (!l.files.length) {
      if (!e) return 'none';
      // "Start over" was chosen for this very revision: nothing to bring back.
      return base?.rev === e.rev && base.hash === '' ? 'none' : 'new';
    }
    if (!e) return 'wait';
    if (setHash(e.files) === l.hash) return 'ok';
    if (base?.rev === e.rev) return 'wait';
    return base && base.hash === l.hash ? 'new' : 'pick';
  }

  /** State of a game from what is already known (no network). */
  async state(game: SyncGame): Promise<GameState> {
    await this.ready();
    return this.stateOf(await this.look(game));
  }

  /** The save of this device, for a comparison. */
  private local(l: Look): LocalSave {
    const base = l.memory.base;
    const savedAt = base && base.hash === l.hash ? base.savedAt : Math.max(0, ...l.files.map((f) => f.mtime));
    return { savedAt, playMs: l.memory.playMs, files: l.files };
  }

  /** The most recent save of another version of the same game, if worth a question. */
  private other(l: Look): CloudSave | undefined {
    const mine = l.files.length ? this.local(l).savedAt : 0;
    return this.memory.cloud
      .filter(
        (c) =>
          c.game === l.key &&
          c.slot !== l.slot &&
          c.system === l.info.system &&
          c.savedAt > mine &&
          !l.memory.ignore.includes(c.slot) &&
          setHash(c.files) !== l.hash
      )
      .sort((a, b) => b.savedAt - a.savedAt)[0];
  }

  private async remember(path: string, memory: GameMemory): Promise<void> {
    this.memory.games[path] = memory;
    await this.save();
  }

  private setEntry(current: CloudSave) {
    this.memory.cloud = [...this.memory.cloud.filter((c) => c.slot !== current.slot), current];
  }

  private body(l: Look, game: SyncGame, base: number): Commit {
    const { savedAt, playMs } = this.local(l);
    return {
      base,
      files: l.files.map(({ name, size, sha }) => ({ name, size, sha })),
      game: l.key,
      title: game.title.slice(0, 120),
      fp: l.info.fp,
      label: versionLabel(l.info).slice(0, 120),
      system: l.info.system,
      savedAt: Math.round(savedAt),
      playMs: Math.round(playMs),
    };
  }

  /** Commits, sending only the files the cloud does not have yet. */
  private async push(path: string, slot: string, body: Commit) {
    for (let round = 0; ; round++) {
      const r = await this.cloud.commit(slot, body);
      if (r.ok || 'conflict' in r) return r;
      if (round > 1) throw new CloudError(422, 'missing');
      for (const sha of r.missing) {
        const file = body.files.find((f) => f.sha === sha);
        if (!file) throw new CloudError(422, 'missing');
        // The cloud refuses content that does not match its hash, so a file
        // the game is writing right now is never stored halfway.
        await this.cloud.put(sha, await this.device.read(path, file.name));
      }
    }
  }

  private async upload(game: SyncGame, l: Look, base = l.memory.base?.rev ?? 0): Promise<'sent' | 'pick'> {
    const body = this.body(l, game, base);
    const r = await this.push(game.path, l.slot, body);
    if (r.ok) {
      this.setEntry(r.current);
      await this.remember(game.path, { ...l.memory, base: { rev: r.current.rev, hash: l.hash, savedAt: body.savedAt } });
      return 'sent';
    }
    if ('conflict' in r) {
      if (r.conflict) this.setEntry(r.conflict);
      else this.memory.cloud = this.memory.cloud.filter((c) => c.slot !== l.slot);
      await this.save();
      // Somebody already sent this same save, or the cloud was emptied meanwhile.
      if (r.conflict && setHash(r.conflict.files) === l.hash) {
        await this.adopt(game.path, l, r.conflict);
        return 'sent';
      }
      if (!r.conflict && base !== 0) return this.upload(game, l, 0);
    }
    return 'pick';
  }

  private adopt(path: string, l: Look, e: CloudSave): Promise<void> {
    return this.remember(path, {
      ...l.memory,
      playMs: Math.max(l.memory.playMs, e.playMs),
      base: { rev: e.rev, hash: setHash(e.files), savedAt: e.savedAt },
    });
  }

  /** Brings a save here. The native side keeps a copy of the replaced files. */
  private async download(path: string, files: CloudFile[], skipped = () => false): Promise<void> {
    const full: { name: string; sha: string; data: string }[] = [];
    for (const f of files) full.push({ name: f.name, sha: f.sha, data: await this.cloud.get(f.sha) });
    // The game may have been opened in the meantime: its saves are not touched.
    if (skipped()) throw new OfflineError('skipped');
    const write = this.device.replace(path, full);
    this.writing.set(path, write.catch(() => {}));
    await write;
  }

  private async take(game: SyncGame, l: Look, e: CloudSave, skipped?: () => boolean): Promise<void> {
    await this.download(game.path, e.files, skipped);
    await this.remember(game.path, {
      ...l.memory,
      playMs: e.playMs,
      base: { rev: e.rev, hash: setHash(e.files), savedAt: e.savedAt },
    });
  }

  // ---------- what the screens call ----------

  /** Resolves when no save of this game is being written: only then the game may start. */
  async written(path: string): Promise<void> {
    await this.writing.get(path);
  }

  /**
   * Before a game starts: fetches news, or says what to ask the player. Once
   * [skipped] says true (the player did not want to wait) nothing is written here.
   */
  beforePlay(game: SyncGame, skipped = () => false): Promise<PlayAnswer> {
    return this.alone(game.path, async (): Promise<PlayAnswer> => {
      try {
        await this.refresh();
        const l = await this.look(game);
        const e = this.entry(l.slot);
        const state = this.stateOf(l);
        if (state === 'pick' && e) return { kind: 'pick', local: this.local(l), cloud: e };
        if (state === 'new' && e) {
          await this.take(game, l, e, skipped);
          return { kind: 'go', note: 'resumed', from: e };
        }
        if (state === 'ok' && e) await this.adopt(game.path, l, e);
        const o = this.other(l);
        if (o)
          return { kind: 'version', local: l.files.length ? this.local(l) : null, label: versionLabel(l.info), cloud: o };
        if (state === 'wait' && (await this.upload(game, l)) === 'pick') {
          const now = this.entry(l.slot);
          if (now) return { kind: 'pick', local: this.local(l), cloud: now };
        }
        return { kind: 'go' };
      } catch (err) {
        return { kind: 'go', note: noteOf(err) };
      }
    });
  }

  /** After a game, or while it runs: copies the save to the cloud. */
  send(game: SyncGame): Promise<SendResult> {
    return this.alone(game.path, async (): Promise<SendResult> => {
      try {
        await this.ready();
        const l = await this.look(game);
        if (!l.files.length) return 'nothing';
        const e = this.entry(l.slot);
        const base = l.memory.base;
        // Nothing new to say, even when another device went on meanwhile.
        if (e && base?.hash === l.hash) return 'same';
        return await this.upload(game, l);
      } catch (err) {
        return noteOf(err);
      }
    });
  }

  /** The player keeps the save of this device; the cloud's one becomes a previous version. */
  keepLocal(game: SyncGame): Promise<void> {
    return this.alone(game.path, async () => {
      await this.refresh();
      const l = await this.look(game);
      if ((await this.upload(game, l, this.entry(l.slot)?.rev ?? 0)) === 'pick') throw new CloudError(409, 'conflict');
    });
  }

  /** The player takes the cloud's save; the one of this device becomes a previous version. */
  takeCloud(game: SyncGame): Promise<void> {
    return this.alone(game.path, async () => {
      await this.refresh();
      const l = await this.look(game);
      const e = this.entry(l.slot);
      if (!e) return;
      if (l.files.length && setHash(e.files) !== l.hash)
        await this.push(game.path, l.slot, { ...this.body(l, game, e.rev), archive: true });
      await this.take(game, l, e);
    });
  }

  /** The player does not want the save of another version here: do not ask again. */
  ignoreVersion(game: SyncGame, slot: string): Promise<void> {
    return this.alone(game.path, async () => {
      await this.ready();
      const m = this.memory.games[game.path] ?? { playMs: 0, ignore: [] };
      await this.remember(game.path, { ...m, ignore: [...new Set([...m.ignore, slot])] });
    });
  }

  /** The player opens the save of another version with this one. The original stays as it is. */
  takeVersion(game: SyncGame, slot: string): Promise<void> {
    return this.alone(game.path, async () => {
      await this.refresh();
      const from = this.entry(slot);
      if (!from) return;
      let l = await this.look(game);
      if (l.files.length && this.stateOf(l) === 'wait') await this.upload(game, l);
      l = await this.look(game);
      await this.download(game.path, from.files);
      l = { ...(await this.look(game)), memory: { ...l.memory, playMs: from.playMs } };
      await this.upload(game, l, this.entry(l.slot)?.rev ?? 0);
    });
  }

  /** A save found for a game just added. */
  async found(game: SyncGame): Promise<CloudSave | null> {
    try {
      await this.refresh();
      const l = await this.look(game);
      return !l.files.length ? (this.entry(l.slot) ?? null) : null;
    } catch {
      return null;
    }
  }

  /** The player wants a new game: the first save will replace the cloud's one, which stays among the versions. */
  startOver(game: SyncGame): Promise<void> {
    return this.alone(game.path, async () => {
      await this.ready();
      const l = await this.look(game);
      const e = this.entry(l.slot);
      if (e) await this.remember(game.path, { ...l.memory, playMs: 0, base: { rev: e.rev, hash: '', savedAt: 0 } });
    });
  }

  /** Games whose save has never been in the cloud: what the first sign-in offers to copy. */
  async toCopy(games: SyncGame[]): Promise<{ game: SyncGame; savedAt: number }[]> {
    await this.refresh();
    const out: { game: SyncGame; savedAt: number }[] = [];
    for (const game of games) {
      const l = await this.look(game);
      if (this.stateOf(l) === 'wait') out.push({ game, savedAt: this.local(l).savedAt });
    }
    return out;
  }

  /** Sends everything that waits (connection back, sync switched on again). */
  async sendAll(games: SyncGame[]): Promise<SendResult[]> {
    const results: SendResult[] = [];
    try {
      await this.refresh();
    } catch (err) {
      return games.map(() => noteOf(err));
    }
    for (const game of games) {
      if ((await this.state(game)) !== 'wait') continue;
      const r = await this.send(game);
      results.push(r);
      if (r === 'offline' || r === 'expired') break;
    }
    return results;
  }

  versions(slot: string): Promise<CloudRevision[]> {
    return this.cloud.versions(slot);
  }

  /** Makes a previous version the current one, on every device. */
  async restore(slot: string, rev: number): Promise<CloudSave> {
    await this.ready();
    const current = await this.cloud.restore(slot, rev);
    this.setEntry(current);
    await this.save();
    return current;
  }

  /** Which cloud saves can be played here: with the same version, or only with another one. */
  async places(games: SyncGame[]): Promise<Record<string, 'here' | 'other'>> {
    await this.ready();
    const looks: Look[] = [];
    for (const g of games) {
      try {
        looks.push(await this.look(g));
      } catch {
        // A damaged game: not a reason to hide the others.
      }
    }
    const out: Record<string, 'here' | 'other'> = {};
    for (const c of this.memory.cloud) {
      if (looks.some((l) => l.slot === c.slot)) out[c.slot] = 'here';
      else if (looks.some((l) => l.key === c.game)) out[c.slot] = 'other';
    }
    return out;
  }

  /** The cloud save that belongs to an installed game. */
  async slotOf(game: SyncGame): Promise<CloudSave | null> {
    await this.ready();
    return this.entry((await this.look(game)).slot) ?? null;
  }
}

function noteOf(err: unknown): 'offline' | 'expired' | 'failed' {
  if (err instanceof OfflineError) return 'offline';
  if (err instanceof ExpiredError) return 'expired';
  return 'failed';
}
