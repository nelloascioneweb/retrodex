/**
 * Some games keep their previous saves, and the cloud has versions of its own
 * and takes 64 files at most for a game: only the saves in use go there.
 *  - Rejuvenation and Reborn, up to 50 for each playthrough: "Game - 12 - Name -
 *    3h 5m - 2 badges - Place.rxdata" next to "Game.rxdata".
 *  - Infinite Fusion, up to 10 for each of its 10 saves, in a folder of their
 *    own: "backups/File A/File A_20261230115900.rxdata" of "File A.rxdata".
 */
const OLD_COPIES = [
  /^(Game(?:_\d+)?) - .+ - \d+h \d+m - \d+ (?:badges|legendaries) - .*\.rxdata$/i,
  /^((?:File [A-H]|Auto \d))_\d{14}\.rxdata$/i,
];

/** The save that this file is an old copy of. */
function saveOf(name: string): string | undefined {
  for (const copy of OLD_COPIES) {
    const save = copy.exec(name)?.[1];
    if (save !== undefined) return save;
  }
  return undefined;
}

/** The old copies among these files. A copy whose save is missing is all that is left of it: it counts as a save. */
export function oldCopies<T extends { name: string }>(files: T[]): Set<T> {
  const names = new Set(files.map((f) => f.name.toLowerCase()));
  return new Set(
    files.filter((f) => {
      const save = saveOf(f.name);
      return save !== undefined && names.has(`${save.toLowerCase()}.rxdata`);
    })
  );
}

export function inUse<T extends { name: string }>(files: T[]): T[] {
  const old = oldCopies(files);
  return old.size ? files.filter((f) => !old.has(f)) : files;
}
