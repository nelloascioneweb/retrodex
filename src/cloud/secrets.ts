import * as SecureStore from 'expo-secure-store';

import { desktopBridge } from '../../modules/retrodex-engine';

/** Small secrets (the session), kept encrypted by the system. */
export async function getSecret(key: string): Promise<string | null> {
  const desktop = desktopBridge();
  return desktop ? desktop.getSecret(key) : SecureStore.getItemAsync(key);
}

export async function setSecret(key: string, value: string | null): Promise<void> {
  const desktop = desktopBridge();
  if (desktop) return desktop.setSecret(key, value);
  if (value === null) await SecureStore.deleteItemAsync(key);
  else await SecureStore.setItemAsync(key, value);
}
