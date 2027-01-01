import { Directory, File, FileMode } from 'expo-file-system';

import type { GameFiles } from './core';

const uri = (path: string) => 'file://' + path.split('/').map(encodeURIComponent).join('/');

/** The files of a game on a phone. */
export function gameFiles(gamePath: string): GameFiles | null {
  const at = (path: string) => uri(`${gamePath.replace(/\/+$/, '')}/${path}`);
  return {
    async list(folder) {
      const dir = new Directory(at(folder).replace(/\/+$/, ''));
      return dir.exists ? dir.list().map((f) => f.name) : [];
    },
    size: async (path) => new File(at(path)).size ?? 0,
    async read(path, from, length) {
      const handle = new File(at(path)).open(FileMode.ReadOnly);
      try {
        handle.offset = from;
        return await handle.readBytes(Math.max(0, Math.min(length, (handle.size ?? 0) - from)));
      } finally {
        handle.close();
      }
    },
  };
}
