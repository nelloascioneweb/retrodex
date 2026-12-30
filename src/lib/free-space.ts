import { Paths } from 'expo-file-system';

/** Left free after an import, for the saves and the system. */
const MARGIN = 100 * 1024 ** 2;

/** What [bytes] more would need and what is free, in bytes, when that is too little, else null. */
export function shortOfSpace(bytes: number): { need: number; free: number } | null {
  try {
    const free = Paths.availableDiskSpace;
    const need = bytes + MARGIN;
    return Number.isFinite(free) && free >= 0 && free < need ? { need, free } : null;
  } catch {
    // Unknown: the import tries, and says so if a file cannot be written.
    return null;
  }
}
