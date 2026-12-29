/**
 * A save of a GBA or DS game is written next to its place and then renamed. A
 * phone that dies at that moment can come back without the rename: the new save
 * is whole, but under the name of the unfinished file, and the game starts from
 * the save before or from nothing.
 */
export const SAVE = 'game.sav';
export const UNFINISHED = 'game.sav.cloudpart';

export type SaveFile = { size: number; mtime: number; sha: string };

/** Younger than this it can be a save that the game just closed is still writing. */
const SETTLED_MS = 30_000;

/** Half written files are shorter: the memory of a cartridge is a power of two, or the size of the save before. */
export function isLostSave(unfinished: SaveFile, current: SaveFile | null, now = Date.now()): boolean {
  if (Math.abs(now - unfinished.mtime) < SETTLED_MS) return false;
  if (current) return unfinished.size === current.size && unfinished.sha.toLowerCase() !== current.sha.toLowerCase();
  return unfinished.size >= 512 && (unfinished.size & (unfinished.size - 1)) === 0;
}
