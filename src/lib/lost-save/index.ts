import { File } from 'expo-file-system';
import { Platform } from 'react-native';

import { cloudNative, saveFolder } from '../../../modules/retrodex-engine';
import { isLostSave, SAVE, UNFINISHED } from './core';

export type LostSave = { savedAt: number; sha: string };

const uri = (path: string) => 'file://' + path.split('/').map(encodeURIComponent).join('/');

function unfinishedFile(gamePath: string): File | null {
  const folder = Platform.OS === 'android' ? saveFolder(gamePath) : null;
  if (!folder) return null;
  const file = new File(uri(`${folder}/${UNFINISHED}`));
  return file.exists ? file : null;
}

/** The save that a phone turned off too early left behind, or null. */
export async function findLostSave(gamePath: string): Promise<LostSave | null> {
  const file = unfinishedFile(gamePath);
  const engine = cloudNative();
  if (!file || !engine) return null;
  const savedAt = file.modificationTime ?? 0;
  const sha = (await file.digest('SHA-256')).toLowerCase();
  const current = (await engine.listSaves(gamePath)).find((s) => s.name === SAVE) ?? null;
  return isLostSave({ size: file.size, mtime: savedAt, sha }, current) ? { savedAt, sha } : null;
}

/** Puts it in use. The save of now becomes a safety copy. */
export async function takeLostSave(gamePath: string, lost: LostSave): Promise<void> {
  const file = unfinishedFile(gamePath);
  const engine = cloudNative();
  if (!file || !engine) throw new Error('The save is not there any more');
  await engine.replaceSaves(gamePath, [{ name: SAVE, sha: lost.sha, data: await file.base64() }]);
}
