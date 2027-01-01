import { desktopBridge } from '../../../modules/retrodex-engine';
import type { GameFiles } from './core';

/** The files of a game on a computer, or null in an app older than 0.2.29. */
export function gameFiles(gamePath: string): GameFiles | null {
  const files = desktopBridge()?.gameFiles;
  if (!files) return null;
  return {
    list: (folder) => files('list', gamePath, folder) as Promise<string[]>,
    size: (path) => files('size', gamePath, path) as Promise<number>,
    read: (path, at, length) => files('read', gamePath, path, at, length) as Promise<Uint8Array>,
  };
}
