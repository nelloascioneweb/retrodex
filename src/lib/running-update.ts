import * as Updates from 'expo-updates';

import { desktopBridge } from '../../modules/retrodex-engine';

/**
 * The correction in use, when it is newer than the installed app: an EAS
 * Update on the phone, newer pages on a computer. Null: the app as installed.
 */
export function runningUpdate(): { id: string; created: Date | null } | null {
  const desktop = desktopBridge();
  if (desktop) {
    const pages = desktop.pageRunning?.();
    return pages ? { id: pages.commit, created: new Date(pages.created) } : null;
  }
  if (Updates.isEmbeddedLaunch || !Updates.updateId) return null;
  return { id: Updates.updateId, created: Updates.createdAt };
}
