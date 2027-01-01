import { accessSync, constants, readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';

/**
 * Why macOS did not put the new version in place. The app has closed by then,
 * so only the system's installer (ShipIt) writes it down: its last lines, and
 * where the app is, go with the error report. Without the name of the user,
 * which is in the addresses of the files.
 */
export function macUpdateReason(program: string, home = homedir()): string {
  const bundle = program.replace(/\/Contents\/MacOS\/[^/]*$/, '');
  const canWrite = (path: string) => {
    try {
      accessSync(path, constants.W_OK);
      return 'yes';
    } catch {
      return 'no';
    }
  };
  let last = 'no log';
  try {
    const log = readFileSync(join(home, 'Library/Caches/io.github.nelloascioneweb.retrodex.ShipIt/ShipIt_stderr.log'), 'utf8');
    last = log.trim().split('\n').slice(-12).join('\n').slice(-1500);
  } catch {}
  const text = `app: ${bundle} (can be replaced: ${canWrite(bundle)}, its folder: ${canWrite(dirname(bundle))})\n${last}`;
  return text.replaceAll(home, '~').replace(/\/Users\/(?!Shared\b)[^/\s"']+/g, '/Users/…');
}
