/**
 * RPG Maker lets a game rename its program: with Uranium.exe the engine reads
 * Uranium.ini and Uranium.rgssad instead of Game.ini and Game.rgssad. In the
 * Library these games get the usual names. X.ini stays too: the preload reads
 * the game's own name from it. Same rules as GameNames.kt and RetrodexNames
 * on the phones.
 */
import { copyFileSync, readdirSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const ARCHIVES = ['rgssad', 'rgss2a', 'rgss3a'];
const SCRIPTS = ['data/scripts.rxdata', 'data/scripts.rvdata', 'data/scripts.rvdata2'];

/**
 * Folder ('' or 'a/b/', in lower case) and name of a game with other names in
 * this list of files, the closest to the top: X.ini next to X.rgssad, or to
 * X.exe and Data/Scripts.
 */
export function otherNames(names: string[]): { dir: string; name: string } | null {
  const all = new Set(names.map((n) => n.toLowerCase()));
  const found = [...all].flatMap((n) => {
    const [, dir, name] = /^((?:.*\/)?)([^/]+)\.ini$/.exec(n) ?? [];
    if (!name || name === 'game') return [];
    const game =
      ARCHIVES.some((e) => all.has(`${dir}${name}.${e}`)) ||
      (all.has(`${dir}${name}.exe`) && SCRIPTS.some((s) => all.has(dir + s)));
    return game ? [{ dir, name }] : [];
  });
  const key = (f: { dir: string; name: string }) => f.dir + '\0' + f.name;
  return found.sort((a, b) => a.dir.length - b.dir.length || (key(a) < key(b) ? -1 : 1))[0] ?? null;
}

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();

/** The game's .ini in this folder, whatever its name; null when it is not a game. Changes nothing. */
export function gameIni(dir: string): string | null {
  try {
    const top = readdirSync(dir);
    const usual = top.find((n) => same(n, 'Game.ini'));
    if (usual) return join(dir, usual);
    if (!top.some((n) => /\.ini$/i.test(n))) return null;
    const data = top.find((n) => same(n, 'Data'));
    const inData = () => {
      try {
        return data ? readdirSync(join(dir, data)).map((n) => 'data/' + n) : [];
      } catch {
        return [];
      }
    };
    const other = otherNames([...top, ...inData()]);
    if (!other || other.dir) return null;
    const ini = join(dir, top.find((n) => same(n, other.name + '.ini'))!);
    return /^\s*Scripts\s*=/im.test(readFileSync(ini, 'latin1')) ? ini : null;
  } catch {
    return null;
  }
}

/** Gives the usual names to a game that has others. Also after a patch, which may bring them again. */
export function adoptNames(dir: string): void {
  const top = readdirSync(dir);
  const usual = top.filter((n) => same(n, 'Game.ini'));
  // With a Game.exe the other program is not the game.
  if (usual.length && top.some((n) => same(n, 'Game.exe'))) return;
  const data = top.find((n) => same(n, 'Data'));
  const other = otherNames([...top, ...(data ? readdirSync(join(dir, data)).map((n) => 'data/' + n) : [])]);
  if (!other || other.dir) return;
  const ini = join(dir, top.find((n) => same(n, other.name + '.ini'))!);
  if (!/^\s*Scripts\s*=/im.test(readFileSync(ini, 'latin1'))) return;
  for (const ext of ARCHIVES) {
    const archive = top.find((n) => same(n, `${other.name}.${ext}`));
    if (!archive) continue;
    for (const old of top.filter((n) => same(n, 'Game.' + ext))) rmSync(join(dir, old));
    renameSync(join(dir, archive), join(dir, 'Game.' + ext));
  }
  // mkxp.json can hold the program's name for the engine.
  const json = top.find((n) => same(n, 'mkxp.json'));
  if (json) {
    const text = readFileSync(join(dir, json), 'latin1');
    const fixed = text.replace(/("execName"\s*:\s*")([^"]*)"/i, (all, start, name) => (same(name, other.name) ? `${start}Game"` : all));
    if (fixed !== text) writeFileSync(join(dir, json), fixed, 'latin1');
  }
  copyFileSync(ini, join(dir, usual[0] ?? 'Game.ini'));
}
