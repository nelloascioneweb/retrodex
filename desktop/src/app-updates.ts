/**
 * New versions of the whole program: downloaded and installed from inside the
 * app, like the APK on Android. The page finds the version on GitHub Releases
 * (src/lib/app-updates.ts) and asks for it here. latest.yml and latest-mac.yml,
 * attached to the same release, have the size and the fingerprint of the file;
 * a Mac also refuses a program signed by someone else.
 */
import { autoUpdater as system } from 'electron';
import { autoUpdater, CancellationToken } from 'electron-updater';

const MAC = process.platform === 'darwin';

export class AppUpdates {
  /** Downloaded: it is installed by install(), or when the app is closed. */
  ready = false;
  private downloading: Promise<void> | null = null;

  constructor(
    /** Address of the files of a version. */
    private url: (version: string) => string,
    private progress: (percent: number) => void,
    private log: (text: string) => void
  ) {
    autoUpdater.autoDownload = false;
    autoUpdater.disableWebInstaller = true;
    autoUpdater.logger = { info: log, warn: log, error: log };
    autoUpdater.on('download-progress', (p) => this.progress(Math.floor(p.percent)));
    // Every error also comes from the promises below; without a listener it would close the app.
    autoUpdater.on('error', () => {});
  }

  /** Resolves when the new version only waits for a restart. */
  download(version: string): Promise<void> {
    if (!/^\d+\.\d+\.\d+$/.test(version)) return Promise.reject(new Error('Not a version: ' + version));
    return (this.downloading ??= this.get(version).finally(() => (this.downloading = null)));
  }

  private async get(version: string): Promise<void> {
    if (this.ready) return;
    autoUpdater.setFeedURL({ provider: 'generic', url: this.url(version), useMultipleRangeRequest: false });
    const found = await autoUpdater.checkForUpdates();
    if (!found?.isUpdateAvailable || found.updateInfo.version !== version) throw new Error(`Version ${version} cannot be installed from here`);
    const stop = new CancellationToken();
    if (!MAC) {
      await autoUpdater.downloadUpdate(stop);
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
    this.ready = true;
  }

  install(): void {
    if (!this.ready) throw new Error('No new version is ready');
    // Windows: with its small progress window, then the app opens again.
    autoUpdater.quitAndInstall(false, true);
  }
}
