import { gameKey, related, slotId, versionLabel, type GameInfo } from './identity.ts';
import { isBlank, matchOf } from './match.ts';
import { inUse, oldCopies } from './old-copies.ts';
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
  | { kind: 'go'; note?: 'offline' | 'expired' | 'failed' | 'resumed'; from?: CloudSave; kept?: boolean }
  /** The save is only in the cloud and did not arrive: the game would start from zero. */
  | { kind: 'away'; cloud: CloudSave }
  /** The cloud has a later save, which did not arrive or could not be written here. */
  | { kind: 'behind'; cloud: CloudSave; note: 'offline' | 'failed' }
  | { kind: 'pick'; local: LocalSave; cloud: CloudSave }
  /** Another playthrough of the same game went on somewhere else. */
  | { kind: 'match'; local: LocalSave; cloud: CloudSave }
  | { kind: 'version'; local: LocalSave | null; label: string; cloud: CloudSave };

/** What happened to a save after a game. */
/** In place of a playthrough: a file without a save in it. */
const BLANK = 'blank';

export type SendResult = 'sent' | 'same' | 'nothing' | 'pick' | 'offline' | 'expired' | 'failed';

export type LocalSave = { savedAt: number; playMs: number; files: LocalFile[] };

/** Is this cloud save the one played here, another playthrough of it, or of another version? */
export type Place = 'here' | 'match' | 'other';

type Look = {
  info: GameInfo;
  title: string;
  key: string;
  slot: string;
  files: LocalFile[];
  hash: string;
  /** Playthroughs these files belong to, as far as it can be told. */
  matches: string[];
  /** What is remembered about [slot]: without a base when it is a new place. */
  memory: GameMemory;
};

/** How many save files' playthroughs are remembered. */
/** How long to wait for the cloud when the save is only there. */
const AWAY_WAIT = 20_000;
const KEEP_MATCHES = 300;
/** Old copies that stay next to a save arriving from the cloud: they go through memory, a phone has little. */
const KEEP_OLD_BYTES = 24 * 1024 * 1024;

/** Same files, same text: tells whether two saves are identical. An older app may have sent the game's old copies too. */
export function setHash(files: CloudFile[]): string {
  return inUse(files)
    .map((f) => `${f.name}:${f.sha}`)
    .sort()
    .join('|');
}

/** The same of a hash made by [setHash]: names have no "|", what follows the last ":" is the text. */
function withoutOldCopies(hash: string): string {
  const files = hash.split('|').map((text) => ({ name: text.slice(0, text.lastIndexOf(':')), text }));
  return inUse(files)
    .map((f) => f.text)
    .join('|');
}

function matchesOf(files: CloudFile[]): string[] {
  return [...new Set(inUse(files).flatMap((f) => (f.match ? [f.match] : [])))].sort();
}

/** Remembers that the save here is the one of [e]. */
function comesFrom(e: CloudSave): Pick<GameMemory, 'slot' | 'base'> {
  return {
    slot: e.slot,
    base: { rev: e.rev, hash: setHash(e.files), savedAt: e.savedAt, playMs: e.playMs, matches: matchesOf(e.files) },
  };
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
  /** Told about errors that are not the network's: the player only reads that it will be tried again. */
  private readonly report: (err: unknown) => void;
  private memory: Memory = { games: {}, cloud: [] };
  private loaded: Promise<void> | null = null;
  /** One job at a time for each game. */
  private queue = new Map<string, Promise<unknown>>();
  /** Saves being written on this device right now. */
  private writing = new Map<string, Promise<unknown>>();

  constructor(device: Device, cloud: Cloud, store: MemoryStore, now: () => number = Date.now, report: (err: unknown) => void = () => {}) {
    this.device = device;
    this.cloud = cloud;
    this.store = store;
    this.now = now;
    this.report = report;
  }

  private ready(): Promise<void> {
    return (this.loaded ??= this.store.load().then((m) => {
      if (!m) return;
      this.memory = m;
      // Written down by an older app, that counted the game's old copies too.
      for (const { base } of Object.values(m.games)) if (base) base.hash = withoutOldCopies(base.hash);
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
  async refresh(ms?: number): Promise<CloudSave[]> {
    await this.ready();
    this.memory.cloud = await this.cloud.list(ms);
    await this.save();
    return this.memory.cloud;
  }

  /** Last known content of the cloud. */
  async known(): Promise<CloudSave[]> {
    await this.ready();
    return this.memory.cloud;
  }

  private async look(game: SyncGame): Promise<Look> {
    const [info, all] = await Promise.all([this.device.info(game.path), this.device.saves(game.path)]);
    const files: LocalFile[] = [];
    const key = gameKey(info, game.title);
    const memory = this.memory.games[game.path] ?? { playMs: 0, ignore: [] };
    for (const f of inUse(all)) {
      const match = await this.matchOf(game.path, f);
      if (match === BLANK) continue;
      files.push(f);
      if (match) f.match = match;
    }
    const matches = matchesOf(files);
    const place = this.place(memory, matches, files.length > 0, key, info);
    return { info, title: game.title, key, files, hash: setHash(files), matches, ...place };
  }

  private async matchOf(path: string, f: LocalFile): Promise<string> {
    const seen = (this.memory.playthroughs ??= {});
    if (seen[f.sha] === undefined) {
      const data = await this.device.read(path, f.name);
      seen[f.sha] = isBlank(f.name, data) ? BLANK : (matchOf(f.name, data) ?? '');
      const all = Object.keys(seen);
      for (const old of all.slice(0, Math.max(0, all.length - KEEP_MATCHES))) delete seen[old];
    }
    return seen[f.sha];
  }

  /**
   * The place in the cloud of the save that is here. Each playthrough has its
   * own: a new game never takes the place of the one played on another device.
   */
  private place(
    m: GameMemory,
    matches: string[],
    full: boolean,
    key: string,
    info: GameInfo
  ): { slot: string; memory: GameMemory } {
    // Same code, same save: even if one of the two folders has another title.
    const same = this.memory.cloud
      .filter((c) => c.fp === info.fp && c.system === info.system)
      .sort((a, b) => Number(b.game === key) - Number(a.game === key) || b.savedAt - a.savedAt);
    const first = slotId(key, info.fp);
    const mine = m.slot;
    if (!full) {
      // Nothing here: the place chosen before, or the last one played anywhere.
      const slot = mine && (!m.base || same.some((c) => c.slot === mine)) ? mine : (same[0]?.slot ?? first);
      return { slot, memory: slot === mine ? m : { ...m, base: undefined } };
    }
    const apart = (from: string, match: string) => ({
      slot: `${first}~${match}`,
      memory: {
        ...m,
        playMs: Math.max(0, m.playMs - (m.base?.playMs ?? 0)),
        base: undefined,
        ignore: [...new Set([...m.ignore, from])],
      },
    });
    if (mine && m.base) {
      const now = new Set(matches);
      const added = matches.filter((x) => !m.base!.matches?.includes(x));
      // A playthrough was here and another one took its place.
      if (added.length && m.base.matches?.some((x) => !now.has(x))) {
        const there = same.find((c) => c.slot !== mine && matchesOf(c.files).includes(added[0]));
        const { slot, memory } = apart(mine, added[0]);
        return { slot: there?.slot ?? slot, memory };
      }
      return { slot: mine, memory: m };
    }
    if (matches.length) {
      const known = same.find((c) => matchesOf(c.files).some((x) => matches.includes(x)));
      if (known) return { slot: known.slot, memory: { ...m, base: undefined } };
      if (same.length && same.every((c) => matchesOf(c.files).length))
        return { slot: `${first}~${matches[0]}`, memory: { ...m, base: undefined } };
    }
    return { slot: mine ?? same[0]?.slot ?? first, memory: { ...m, base: undefined } };
  }

  private entry(slot: string): CloudSave | undefined {
    return this.memory.cloud.find((c) => c.slot === slot);
  }

  private stateOf(l: Look): GameState {
    const e = this.entry(l.slot);
    const base = l.memory.base;
    if (!l.files.length) {
      if (!e) return 'none';
      return 'new';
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
          c.fp !== l.info.fp &&
          c.system === l.info.system &&
          c.savedAt > mine &&
          !l.memory.ignore.includes(c.slot) &&
          related(l.info, l.title, c.title) &&
          setHash(c.files) !== l.hash
      )
      .sort((a, b) => b.savedAt - a.savedAt)[0];
  }

  /** Another playthrough of this same game, more recent than the one here. */
  private rival(l: Look): CloudSave | undefined {
    if (!l.files.length) return undefined;
    const mine = this.local(l).savedAt;
    return this.memory.cloud
      .filter(
        (c) =>
          c.fp === l.info.fp &&
          c.system === l.info.system &&
          c.slot !== l.slot &&
          c.savedAt > mine &&
          !l.memory.ignore.includes(c.slot)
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
      files: l.files.map(({ name, size, sha, match }) => ({ name, size, sha, ...(match && { match }) })),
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
      await this.remember(game.path, {
        ...l.memory,
        slot: l.slot,
        base: { rev: r.current.rev, hash: l.hash, savedAt: body.savedAt, playMs: body.playMs, matches: l.matches },
      });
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

  /** The save here is the same as [e]: what this device can read in it counts, [e] may come from an older app. */
  private adopt(path: string, l: Look, e: CloudSave): Promise<void> {
    const from = comesFrom(e);
    return this.remember(path, {
      ...l.memory,
      playMs: Math.max(l.memory.playMs, e.playMs),
      slot: from.slot,
      base: from.base && { ...from.base, matches: l.matches },
    });
  }

  /** Brings a save here. The native side keeps a copy of the replaced files. */
  private async download(path: string, files: CloudFile[], skipped = () => false): Promise<void> {
    const full: { name: string; sha: string; data: string }[] = [];
    for (const f of files) full.push({ name: f.name, sha: f.sha, data: await this.cloud.get(f.sha) });
    // What is not in the new set is removed from the game: its old copies are not in the cloud and stay,
    // the newest first. All of them are in the safety copy that the native side makes.
    const names = new Set(files.map((f) => f.name.toLowerCase()));
    let room = KEEP_OLD_BYTES;
    for (const f of [...oldCopies(await this.device.saves(path))].sort((a, b) => b.mtime - a.mtime)) {
      if (names.has(f.name.toLowerCase())) continue;
      if ((room -= f.size) < 0) break;
      full.push({ name: f.name, sha: f.sha, data: await this.device.read(path, f.name) });
    }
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
      ...comesFrom(e),
    });
  }

  /** The save of this device goes among the previous versions. Throws if it could not: then nothing may replace it here. */
  private async archive(game: SyncGame, l: Look): Promise<void> {
    const r = await this.push(game.path, l.slot, { ...this.body(l, game, this.entry(l.slot)?.rev ?? 0), archive: true });
    if (!r.ok) throw new CloudError(409, 'conflict');
  }

  // ---------- what the screens call ----------
  // [skipped]: once it says true (the player gave up waiting) nothing more is written here.

  /** Resolves when no save of this game is being written: only then the game may start. */
  async written(path: string): Promise<void> {
    await this.writing.get(path);
  }

  /** The save of a game that has none here, from what is already known (no network). */
  async away(game: SyncGame): Promise<CloudSave | null> {
    await this.ready();
    const l = await this.look(game);
    return l.files.length ? null : (this.entry(l.slot) ?? null);
  }

  /** Like [away], or else the save of another version of the game that the player would be asked about (no network). */
  async elsewhere(game: SyncGame): Promise<{ cloud: CloudSave; version?: string } | null> {
    await this.ready();
    const l = await this.look(game);
    if (l.files.length) return null;
    const own = this.entry(l.slot);
    if (own) return { cloud: own };
    const other = this.other(l);
    return other ? { cloud: other, version: versionLabel(l.info) } : null;
  }

  /** The later save that the cloud has for a game, from what is already known (no network). */
  private async newer(game: SyncGame): Promise<CloudSave | null> {
    const l = await this.look(game);
    return l.files.length && this.stateOf(l) === 'new' ? (this.entry(l.slot) ?? null) : null;
  }

  /**
   * Before a game starts: fetches news, or says what to ask the player. Once
   * [skipped] says true (the player did not want to wait) nothing is written here.
   */
  beforePlay(game: SyncGame, skipped = () => false): Promise<PlayAnswer> {
    return this.alone(game.path, async (): Promise<PlayAnswer> => {
      let away: CloudSave | null = null;
      try {
        away = await this.away(game);
        // Without that save the game starts from zero, or from an older one: worth a longer wait.
        await this.refresh(away || (await this.newer(game)) ? AWAY_WAIT : undefined);
        const l = await this.look(game);
        const e = this.entry(l.slot);
        const state = this.stateOf(l);
        if (!l.files.length) away = e ?? null;
        // A playthrough of this device is not in the later save: never replaced without asking.
        const there = e ? matchesOf(e.files) : [];
        const lost = state === 'new' && there.length > 0 && l.matches.some((x) => !there.includes(x));
        if ((state === 'pick' || lost) && e) return { kind: 'pick', local: this.local(l), cloud: e };
        if (state === 'new' && e) {
          await this.take(game, l, e, skipped);
          // Nobody can tell whether it is the same playthrough: the player is told where the one from here is.
          const kept = l.files.length > 0 && !(l.matches.length && there.length);
          return { kind: 'go', note: 'resumed', from: e, ...(kept && { kept }) };
        }
        if (state === 'ok' && e) await this.adopt(game.path, l, e);
        const rival = this.rival(l);
        if (rival) return { kind: 'match', local: this.local(l), cloud: rival };
        const o = this.other(l);
        if (o)
          return { kind: 'version', local: l.files.length ? this.local(l) : null, label: versionLabel(l.info), cloud: o };
        if (state === 'wait' && (await this.upload(game, l)) === 'pick') {
          const now = this.entry(l.slot);
          if (now) return { kind: 'pick', local: this.local(l), cloud: now };
        }
        return { kind: 'go' };
      } catch (err) {
        const note = noteOf(err);
        // Signed out: asking again would not help, the player has to sign in.
        if (away && note !== 'expired') return { kind: 'away', cloud: away };
        const newer = note === 'expired' ? null : await this.newer(game).catch(() => null);
        if (newer && note !== 'expired') return { kind: 'behind', cloud: newer, note };
        return { kind: 'go', note };
      }
    });
  }

  /** After a game, or while it runs: copies the save to the cloud. */
  send(game: SyncGame): Promise<SendResult> {
    return this.alone(game.path, async (): Promise<SendResult> => {
      try {
        await this.ready();
        for (let changed = 0; ; changed++) {
          const l = await this.look(game);
          if (!l.files.length) return 'nothing';
          const e = this.entry(l.slot);
          const base = l.memory.base;
          // Nothing new to say, even when another device went on meanwhile.
          if (e && base?.hash === l.hash) return 'same';
          try {
            return await this.upload(game, l);
          } catch (err) {
            // The game saved again between the look and the reading: the new save goes instead.
            if (changed > 1 || !(err instanceof CloudError && err.code === 'sha')) throw err;
          }
        }
      } catch (err) {
        const note = noteOf(err);
        if (note === 'failed') this.report(err);
        return note;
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
  takeCloud(game: SyncGame, skipped?: () => boolean): Promise<void> {
    return this.alone(game.path, async () => {
      await this.refresh();
      const l = await this.look(game);
      const e = this.entry(l.slot);
      if (!e) throw new CloudError(404, 'gone');
      if (l.files.length && setHash(e.files) !== l.hash) await this.archive(game, l);
      await this.take(game, l, e, skipped);
    });
  }

  /** The player goes on with another playthrough here; the one of this device stays in the cloud, in its own place. */
  takeMatch(game: SyncGame, slot: string, skipped?: () => boolean): Promise<void> {
    return this.alone(game.path, async () => {
      await this.refresh();
      const e = this.entry(slot);
      if (!e) throw new CloudError(404, 'gone');
      const l = await this.look(game);
      if (l.files.length && l.slot !== slot) {
        const state = this.stateOf(l);
        if (state === 'pick' || (state === 'wait' && (await this.upload(game, l)) === 'pick')) await this.archive(game, l);
      } else if (l.files.length && setHash(e.files) !== l.hash) await this.archive(game, l);
      const ignore = [...new Set([...l.memory.ignore, l.slot])].filter((s) => s !== slot);
      await this.take(game, { ...l, memory: { ...l.memory, ignore } }, e, skipped);
    });
  }

  /** The player does not want this other save here: do not ask again. */
  ignoreVersion(game: SyncGame, slot: string): Promise<void> {
    return this.alone(game.path, async () => {
      await this.ready();
      const m = this.memory.games[game.path] ?? { playMs: 0, ignore: [] };
      await this.remember(game.path, { ...m, ignore: [...new Set([...m.ignore, slot])] });
    });
  }

  /** The player opens the save of another version with this one. The original stays as it is. */
  takeVersion(game: SyncGame, slot: string, skipped?: () => boolean): Promise<void> {
    return this.alone(game.path, async () => {
      await this.refresh();
      const from = this.entry(slot);
      if (!from) throw new CloudError(404, 'gone');
      let l = await this.look(game);
      if (l.files.length) {
        const state = this.stateOf(l);
        if (state === 'pick' || (state === 'wait' && (await this.upload(game, l)) === 'pick')) await this.archive(game, l);
      }
      l = await this.look(game);
      await this.download(game.path, from.files, skipped);
      l = { ...(await this.look(game)), memory: { ...l.memory, playMs: from.playMs } };
      await this.upload(game, l, this.entry(l.slot)?.rev ?? 0);
    });
  }

  /** A save found for a game just added. */
  async found(game: SyncGame): Promise<CloudSave | null> {
    try {
      // With a slow network, what was there the last time is enough to ask.
      await this.refresh().catch((e) => {
        if (!(e instanceof OfflineError)) throw e;
      });
      const l = await this.look(game);
      return !l.files.length ? (this.entry(l.slot) ?? null) : null;
    } catch {
      return null;
    }
  }

  /** The player wants a new game: it gets its own place, next to the saves that are already in the cloud. */
  startOver(game: SyncGame): Promise<void> {
    return this.alone(game.path, async () => {
      await this.ready();
      const l = await this.look(game);
      const others = this.memory.cloud.filter((c) => c.fp === l.info.fp && c.system === l.info.system).map((c) => c.slot);
      if (!others.length) return;
      const first = slotId(l.key, l.info.fp);
      let n = 2;
      while (others.includes(`${first}~n${n}`)) n++;
      await this.remember(game.path, {
        playMs: 0,
        ignore: [...new Set([...l.memory.ignore, ...others])],
        slot: `${first}~n${n}`,
      });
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
  async places(games: SyncGame[]): Promise<Record<string, Place>> {
    await this.ready();
    const looks: Look[] = [];
    for (const g of games) {
      try {
        looks.push(await this.look(g));
      } catch {
        // A damaged game: not a reason to hide the others.
      }
    }
    const out: Record<string, Place> = {};
    for (const c of this.memory.cloud) {
      if (looks.some((l) => l.slot === c.slot)) out[c.slot] = 'here';
      else if (looks.some((l) => l.info.fp === c.fp && l.info.system === c.system)) out[c.slot] = 'match';
      else if (looks.some((l) => l.key === c.game && related(l.info, l.title, c.title))) out[c.slot] = 'other';
    }
    return out;
  }

  /** The installed game that can open this cloud save as it is. */
  async gameFor(games: SyncGame[], slot: string): Promise<SyncGame | null> {
    await this.ready();
    const e = this.entry(slot);
    for (const g of games) {
      const info = await this.device.info(g.path).catch(() => null);
      if (e && info?.fp === e.fp && info.system === e.system) return g;
    }
    return null;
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
