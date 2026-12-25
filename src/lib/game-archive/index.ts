/** Games whose archive the engine cannot open: said in plain words, before starting them. */
import { File, FileMode } from 'expo-file-system';

import { ARCHIVES, readable } from './core';

export { saysUnreadable } from './core';

const uri = (path: string) => 'file://' + path.split('/').map(encodeURIComponent).join('/');

/** The first bytes of the archive the engine cannot open, or null when the game can start. */
export function unreadableArchive(gamePath: string): string | null {
  try {
    for (const name of ARCHIVES) {
      const file = new File(uri(gamePath.replace(/\/+$/, '') + '/' + name));
      if (!file.exists) continue;
      const handle = file.open(FileMode.ReadOnly);
      try {
        const bytes = handle.readBytesSync(8);
        if (!readable(bytes)) return `${name}: ${[...bytes].map((b) => b.toString(16).padStart(2, '0')).join(' ')}`;
      } finally {
        handle.close();
      }
    }
  } catch {
    // In doubt the game starts: the engine has the last word.
  }
  return null;
}
