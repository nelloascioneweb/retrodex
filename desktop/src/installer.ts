import { spawn } from 'node:child_process';

/**
 * Starts the installer of a new version and leaves it running. Rejects if it
 * cannot start or ends at once: an antivirus that has never seen a file can
 * hold it or close it, and then the app must stay open.
 */
export function startInstaller(file: string, args: string[], settle = 1000): Promise<void> {
  return new Promise((resolve, reject) => {
    const child = spawn(file, args, { detached: true, stdio: 'ignore' });
    const timer = setTimeout(() => {
      child.removeAllListeners('exit');
      child.unref();
      resolve();
    }, settle);
    child.once('error', (e) => {
      clearTimeout(timer);
      reject(e);
    });
    child.once('exit', (code, signal) => {
      clearTimeout(timer);
      reject(new Error(`The installer ended at once: ${code ?? signal}`));
    });
  });
}
