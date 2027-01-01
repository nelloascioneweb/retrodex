/**
 * New versions of the whole program: downloaded and installed from inside the
 * app, like the APK on Android. The page finds the version on GitHub Releases
 * (src/lib/app-updates.ts) and asks for it here. latest.yml and latest-mac.yml,
 * attached to the same release, have the size and the fingerprint of the file;
 * a Mac also refuses a program signed by someone else.
 */
import { app, autoUpdater as system } from 'electron';
import { autoUpdater, CancellationToken } from 'electron-updater';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';

import { startInstaller } from './installer';
import { macUpdateReason } from './mac-update-log';

const MAC = process.platform === 'darwin';

export class AppUpdates {
  /** Downloaded: it is installed by install(), or when the app is closed. */
  ready = false;
  private downloading: Promise<void> | null = null;
  private installer = '';
  private version = '';

  constructor(
    /** Address of the files of a version. */
    private url: (version: string) => string,
    private progress: (percent: number) => void,
    private log: (text: string) => void,
    /** Remembers the version being installed, to know at the next start that it did not go in. */
    private tried: string
  ) {
    if (this.lastTried() === app.getVersion()) rmSync(tried, { force: true });
    autoUpdater.autoDownload = false;
    autoUpdater.disableWebInstaller = true;
    autoUpdater.logger = { info: log, warn: log, error: log };
    autoUpdater.on('download-progress', (p) => this.progress(Math.floor(p.percent)));
    // Every error also comes from the promises below; without a listener it would close the app.
    autoUpdater.on('error', () => {});
  }

  private lastTried(): string | null {
    try {
      return readFileSync(this.tried, 'utf8');
    } catch {
      return null;
    }
  }

  /** Resolves when the new version only waits for a restart. */
  download(version: string): Promise<void> {
    if (!/^\d+\.\d+\.\d+$/.test(version)) return Promise.reject(new Error('Not a version: ' + version));
    return (this.downloading ??= this.get(version).finally(() => (this.downloading = null)));
  }

  private async get(version: string): Promise<void> {
    if (this.ready) return;
    if (this.lastTried() === version) {
      // An antivirus can stop the installer after the app has closed. The page
      // now offers the browser; the time after, this is tried again.
      rmSync(this.tried, { force: true });
      throw new Error(`Version ${version} did not install last time${MAC ? '\n' + macUpdateReason(process.execPath) : ''}`);
    }
    autoUpdater.setFeedURL({ provider: 'generic', url: this.url(version), useMultipleRangeRequest: false });
    const found = await autoUpdater.checkForUpdates();
    if (!found?.isUpdateAvailable || found.updateInfo.version !== version) throw new Error(`Version ${version} cannot be installed from here`);
    autoUpdater.autoInstallOnAppQuit = true;
    const stop = new CancellationToken();
    if (!MAC) {
      [this.installer] = await autoUpdater.downloadUpdate(stop);
    } else {
      // The system checks the signature and prepares the new program: only then it is ready.
      let accepted!: () => void;
      let refused!: (e: Error) => void;
      const prepared = new Promise<void>((resolve, reject) => ([accepted, refused] = [resolve, reject]));
      system.once('update-downloaded', accepted);
      system.once('error', refused);
      try {
        await Promise.all([autoUpdater.downloadUpdate(stop), prepared]);
      } finally {
        system.off('update-downloaded', accepted);
        system.off('error', refused);
      }
    }
    this.version = version;
    this.ready = true;
  }

  /** Closes the app and installs. Rejects, with the app still open, if the installer does not start. */
  async install(): Promise<void> {
    if (!this.ready) throw new Error('No new version is ready');
    mkdirSync(dirname(this.tried), { recursive: true });
    writeFileSync(this.tried, this.version);
    if (MAC) return autoUpdater.quitAndInstall(false, true);
    // Not quitAndInstall: it closes the app even when the installer was refused.
    // From here on the installer is ours, also when the app closes.
    autoUpdater.autoInstallOnAppQuit = false;
    try {
      // With its small progress window, then the app opens again.
      await startInstaller(this.installer, ['--updated', '--force-run']);
    } catch (e) {
      this.log(`installer: ${String(e)}`);
      rmSync(this.tried, { force: true });
      this.ready = false;
      throw e;
    }
    app.quit();
  }
}
