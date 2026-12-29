/**
 * Some games (Rejuvenation, Reborn) rename the previous save at every save and
 * keep up to 50 of them for each playthrough: "Game - 12 - Name - 3h 5m - 2
 * badges - Place.rxdata" next to "Game.rxdata". The cloud has versions of its
 * own, and takes 64 files at most for a game: only the saves in use go there.
 */
const OLD_COPY = /^(Game(?:_\d+)?) - .+ - \d+h \d+m - \d+ (?:badges|legendaries) - .*\.rxdata$/i;

/** The old copies among these files. A copy whose save is missing is all that is left of it: it counts as a save. */
export function oldCopies<T extends { name: string }>(files: T[]): Set<T> {
  const names = new Set(files.map((f) => f.name.toLowerCase()));
  return new Set(
    files.filter((f) => {
      const save = OLD_COPY.exec(f.name)?.[1];
      return save !== undefined && names.has(`${save.toLowerCase()}.rxdata`);
    })
  );
}

export function inUse<T extends { name: string }>(files: T[]): T[] {
  const old = oldCopies(files);
  return old.size ? files.filter((f) => !old.has(f)) : files;
}
