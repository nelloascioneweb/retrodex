/** Reads the files of a game for src/lib/game-language, here and in the tests. */
import { closeSync, existsSync, openSync, readdirSync, readSync, statSync } from 'node:fs';
import { join } from 'node:path';

export const filesOf = (game) => ({
  list: async (folder) => (existsSync(join(game, folder)) ? readdirSync(join(game, folder)) : []),
  size: async (path) => statSync(join(game, path)).size,
  read: async (path, at, length) => {
    const fd = openSync(join(game, path), 'r');
    try {
      const b = Buffer.alloc(length);
      return new Uint8Array(b.subarray(0, readSync(fd, b, 0, length, at)));
    } finally {
      closeSync(fd);
    }
  },
});
