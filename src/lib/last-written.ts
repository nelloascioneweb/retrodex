import { Directory, File } from 'expo-file-system';
import { Platform } from 'react-native';

import { cloudNative, saveFolder } from '../../modules/retrodex-engine';

/** When this game last wrote a save or a resume point (milliseconds), or 0. */
export async function lastWritten(gamePath: string): Promise<number> {
  const folder = Platform.OS === 'android' ? saveFolder(gamePath) : null;
  const times = folder
    ? new Directory('file://' + folder.split('/').map(encodeURIComponent).join('/'))
        .list()
        .map((f) => (f instanceof File ? (f.modificationTime ?? 0) : 0))
    : ((await cloudNative()?.listSaves(gamePath)) ?? []).map((s) => s.mtime);
  return Math.max(0, ...times);
}
