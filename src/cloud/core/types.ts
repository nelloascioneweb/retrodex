import type { GameInfo } from './identity.ts';

/** A save file on this device. */
export type LocalFile = { name: string; size: number; mtime: number; sha: string; match?: string };
/** A save file in the cloud. */
export type CloudFile = {
  name: string;
  size: number;
  sha: string;
  /** The playthrough it belongs to (core/match.ts), when it can be told. */
  match?: string;
};

export type CloudRevision = {
  rev: number;
  savedAt: number;
  device: string;
  platform: string;
  playMs: number;
  files: CloudFile[];
};

export type CloudSave = CloudRevision & {
  slot: string;
  game: string;
  title: string;
  fp: string;
  label: string;
  system: string;
  /** How many previous versions there are. */
  old: number;
};

/** A game installed here, as the sync sees it. */
export type SyncGame = { path: string; title: string };

/** The device's side: implemented by the native module (or by the PC app). */
export interface Device {
  info(path: string): Promise<GameInfo>;
  /** The player's saves, not the ones that ship with the game. */
  saves(path: string): Promise<LocalFile[]>;
  /** Content of one save, base64. */
  read(path: string, name: string): Promise<string>;
  /** Puts exactly these files in place of the current saves, keeping a copy of the old ones on the device. */
  replace(path: string, files: { name: string; sha: string; data: string }[]): Promise<void>;
}

export type Commit = {
  base: number;
  archive?: boolean;
  files: CloudFile[];
  game: string;
  title: string;
  fp: string;
  label: string;
  system: string;
  savedAt: number;
  playMs: number;
};

export type CommitResult =
  | { ok: true; current: CloudSave }
  | { ok: false; conflict: CloudSave | null }
  | { ok: false; missing: string[] };

/** The cloud's side. */
export interface Cloud {
  /** [ms]: how long to wait for the answer. */
  list(ms?: number): Promise<CloudSave[]>;
  commit(slot: string, body: Commit): Promise<CommitResult>;
  put(sha: string, base64: string): Promise<void>;
  get(sha: string): Promise<string>;
  versions(slot: string): Promise<CloudRevision[]>;
  restore(slot: string, rev: number): Promise<CloudSave>;
}

/** No answer from the network. Nothing is wrong: try again later. */
export class OfflineError extends Error {}
/** The session ended: the player has to sign in again. */
export class ExpiredError extends Error {}
export class CloudError extends Error {
  readonly status: number;
  readonly code: string;
  constructor(status: number, code: string) {
    super(`cloud ${status} ${code}`);
    this.status = status;
    this.code = code;
  }
}

/** What this device remembers about one game. */
export type GameMemory = {
  /** Revision and content this copy comes from. */
  base?: { rev: number; hash: string; savedAt: number; playMs?: number; matches?: string[] };
  /** The place in the cloud of the playthrough on this device. */
  slot?: string;
  /** Time played on this save, on every device (ms). */
  playMs: number;
  /** Saves of other versions, or other playthroughs, the player does not want here. */
  ignore: string[];
};

export type Memory = {
  games: Record<string, GameMemory>;
  /** Last known content of the cloud, to show it without connection. */
  cloud: CloudSave[];
  /** Playthrough of each save file seen, by content ('' = cannot tell). A new name when more saves can be told, so they are read again. */
  playthroughs?: Record<string, string>;
};

export interface MemoryStore {
  load(): Promise<Memory | null>;
  save(memory: Memory): Promise<void>;
}

/** The state shown next to a game. */
export type GameState =
  | 'ok' // same save here and in the cloud
  | 'wait' // this device has news to send
  | 'new' // the cloud has a more recent save
  | 'pick' // both went on: the player chooses
  | 'none'; // no save yet
