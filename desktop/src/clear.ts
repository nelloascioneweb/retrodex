/**
 * Archives made on Windows can hold files marked read-only, and they stay so
 * when extracted or copied: Windows then refuses to replace or delete them.
 */
import { chmodSync, lstatSync, readdirSync, rmSync } from 'node:fs';
import { chmod, lstat, readdir } from 'node:fs/promises';
import { join } from 'node:path';

const WRITE = 0o200;

/** Makes a folder and all it holds writable, without stopping the window. */
export async function unlock(path: string): Promise<void> {
  const s = await lstat(path);
  if (s.isSymbolicLink()) return;
  if (!(s.mode & WRITE)) await chmod(path, s.mode | WRITE);
  if (s.isDirectory()) for (const name of await readdir(path)) await unlock(join(path, name));
}

function unlockNow(path: string): void {
  const s = lstatSync(path, { throwIfNoEntry: false });
  if (!s || s.isSymbolicLink()) return;
  if (!(s.mode & WRITE)) chmodSync(path, s.mode | WRITE);
  if (s.isDirectory()) for (const name of readdirSync(path)) unlockNow(join(path, name));
}

/** Deletes a folder, read-only files too. */
export function remove(path: string, retries = 3): void {
  try {
    rmSync(path, { recursive: true, force: true });
  } catch {
    unlockNow(path);
    rmSync(path, { recursive: true, force: true, maxRetries: retries, retryDelay: 200 });
  }
}

/** Deletes temporary files. What Windows still holds goes at the next start: it must not undo or hide what was done. */
export function discard(path: string): void {
  try {
    remove(path);
  } catch (e) {
    console.warn('Not deleted: ' + path, e);
  }
}
