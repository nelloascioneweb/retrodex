/**
 * Saves made on this computer with other programs: Game.exe and the emulators
 * for GBA and DS. Many players do not know where they are. Only reads.
 */
import { readFileSync, type Dirent } from 'node:fs';
import { readdir, stat } from 'node:fs/promises';
import { basename, dirname, join } from 'node:path';

import { isCartridgeSave, MAX_SAVE, plainSave, romCrc, romHeader, romSystem } from './handheld';
import { collect } from './saves';

export type Root = { path: string; depth: number };
export type Found = { files: string[]; savedAt: number };

/** Programs that keep the saves in a folder of their own, not next to the ROM. */
const EMULATORS = ['RetroArch', 'OpenEmu', 'DeSmuME', 'mGBA', 'melonDS', 'visualboyadvance-m', 'VisualBoyAdvance-M'];
export const emulatorRoots = (appData: string): Root[] => EMULATORS.map((name) => ({ path: join(appData, name), depth: 4 }));

/** Never the player's games, and some have a huge number of files. */
const SKIP = new Set([
  ...['appdata', 'library', 'windows', 'program files', 'program files (x86)', 'programdata', '$recycle.bin'],
  ...['system volume information', 'users', 'node_modules', 'graphics', 'audio', 'data'],
]);

/** Folders with their files, the nearest ones first, until the time is over. */
async function* folders(roots: Root[], until: number): AsyncGenerator<{ path: string; entries: Dirent[] }> {
  const seen = new Set<string>();
  let level = roots;
  while (level.length) {
    const next: Root[] = [];
    for (const { path, depth } of level) {
      const left = until - Date.now();
      if (left <= 0) return;
      if (seen.has(path)) continue;
      seen.add(path);
      // A disk that does not answer (network, asleep) must not stop the search.
      let timer: NodeJS.Timeout | undefined;
      const late = new Promise<Dirent[]>((done) => (timer = setTimeout(done, left, [])));
      const entries = await Promise.race([readdir(path, { withFileTypes: true }).catch(() => []), late]);
      clearTimeout(timer);
      if (!entries.length) continue;
      yield { path, entries };
      if (depth > 0)
        for (const e of entries)
          if (e.isDirectory() && !e.name.startsWith('.') && !SKIP.has(e.name.toLowerCase()))
            next.push({ path: join(path, e.name), depth: depth - 1 });
    }
    level = next;
  }
}

const newest = (all: Found[]): Found | null => all.reduce<Found | null>((a, b) => (a && a.savedAt >= b.savedAt ? a : b), null);

async function group(files: string[]): Promise<Found | null> {
  if (!files.length) return null;
  const times = await Promise.all(files.map(async (f) => Math.floor((await stat(f)).mtimeMs)));
  return { files, savedAt: Math.max(...times) };
}

// ---------- RPG Maker ----------

export type Rpg = {
  /** Title in Game.ini. */
  title: string;
  /** Title in the Game.ini of another folder. */
  titleOf(folder: string): string | undefined;
  /** The save came with the game: every player has it. */
  own(file: string): boolean;
  /** Where Game.exe keeps saves by the game's title. */
  titled: string[];
};

/** Windows does not allow some characters in a folder's name: games replace or drop them. */
const plain = (s: string) => s.toLowerCase().replace(/[\\/:*?"<>|_\s]/g, '');

/** Games whose scripts keep the saves in a folder that is not called like the title. */
const OTHER_FOLDERS: [RegExp, string][] = [[/^Pok[e\u00e9]mon Rejuvenation\b/i, 'rejuv']];

/**
 * The game's own data (RPG Maker's names) have the ending of a save. A copy left
 * next to Game.ini by who made the game, in another version of it, is not one.
 */
const GAME_DATA =
  /^(Actors|Animations|Armors|Classes|CommonEvents|Enemies|Items|Map\d+|MapInfos|messages|PluginScripts|Scripts|Skills|States|System|Tilesets|Troops|Weapons)\.(rxdata|rvdata2?)$/i;

/** One playthrough only, the last one: two folders can hold different ones. */
export async function findRpg(game: Rpg, roots: Root[], until: number): Promise<Found | null> {
  const all: Found[] = [];
  const add = async (dir: string) => {
    const found = new Map<string, string>();
    collect(dir, found, () => true, 2);
    const g = await group([...found.values()].filter((f) => !GAME_DATA.test(basename(f)) && !game.own(f)));
    if (g) all.push(g);
  };
  const names = [plain(game.title), ...OTHER_FOLDERS.filter(([title]) => title.test(game.title)).map(([, name]) => name)];
  for await (const { path, entries } of folders(game.titled.map((t) => ({ path: t, depth: 0 })), until))
    for (const e of entries) if (e.isDirectory() && names.includes(plain(e.name))) await add(join(path, e.name));
  for await (const { path, entries } of folders(roots, until))
    if (entries.some((e) => /\.ini$/i.test(e.name)) && plain(game.titleOf(path) ?? '') === plain(game.title))
      await add(path);
  return newest(all);
}

// ---------- GBA and DS ----------

export type Cartridge = { system: string; size: number; crc: string; code: string; /** File names it may have had. */ names: string[] };

/** Numbers stay: "White" and "White 2" are two games. */
const stem = (name: string) =>
  basename(name)
    .replace(/\.[^.]*$/, '')
    .replace(/[[(][^\])]*[\])]/g, '')
    .replace(/^\d{3,5}\s*-\s*/, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]/gu, '');

/** The cartridge's memory, or null when it was never written or is of another kind. */
export function cartridgeSave(path: string): Buffer | null {
  const data = plainSave(readFileSync(path));
  const written = data.some((b) => b !== 0 && b !== 0xff);
  return written && !data.subarray(0, 32).toString('latin1').startsWith('NocashGba') ? data : null;
}

export async function findCartridge(game: Cartridge, roots: Root[], until: number): Promise<Found | null> {
  const names = new Set(game.names.map(stem).filter(Boolean));
  const all: Found[] = [];
  for await (const { path, entries } of folders(roots, until)) {
    const files = entries.filter((e) => e.isFile()).map((e) => e.name);
    for (const name of files.filter(isCartridgeSave)) {
      const file = join(path, name);
      const base = name.replace(/\.[^.]*$/, '').toLowerCase();
      const rom = files.find((f) => romSystem(f) === game.system && f.replace(/\.[^.]*$/, '').toLowerCase() === base);
      const same = rom ? await sameRom(game, join(path, rom), until) : null;
      if (same === false || (!same && !names.has(stem(name)))) continue;
      try {
        const size = (await stat(file)).size;
        const g = size && size <= MAX_SAVE && cartridgeSave(file) ? await group([file]) : null;
        if (g) all.push(g);
      } catch {
        // In use or not readable: the others may be good.
      }
    }
  }
  return newest(all);
}

/** The ROM next to a save: this game (true), another one (false) or only its name can tell (null). */
async function sameRom(game: Cartridge, rom: string, until: number): Promise<boolean | null> {
  try {
    const s = await stat(rom);
    // Only in the cloud (OneDrive): reading it would download it.
    if (!s.blocks) return null;
    if (romHeader(rom, game.system)?.code !== game.code) return false;
    if (s.size !== game.size || Date.now() > until) return null;
    return (await romCrc(rom)) === game.crc || null;
  } catch {
    return null;
  }
}

/** The folder's name is what a player recognizes. */
export const placeOf = (file: string) => join(basename(dirname(file)), basename(file));
