import { Paths } from 'expo-file-system';

/** Left free after an import, for the saves and the system. */
const MARGIN = 100 * 1024 ** 2;

/** The free space in bytes when it is too little for [bytes] more, else null. */
export function shortOfSpace(bytes: number): number | null {
  try {
    const free = Paths.availableDiskSpace;
    return Number.isFinite(free) && free >= 0 && free < bytes + MARGIN ? free : null;
  } catch {
    // Unknown: the import tries, and says so if a file cannot be written.
    return null;
  }
}
