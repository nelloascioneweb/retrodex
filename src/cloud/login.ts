/**
 * Sign-in with Google or Apple, in the system browser: the password is seen
 * only by them. The server (cloud/server) answers with a one-time code that is
 * worth something only together with the "verifier" kept on this device (PKCE).
 */
import * as Crypto from 'expo-crypto';
import * as WebBrowser from 'expo-web-browser';
import { AppState, Platform } from 'react-native';

import { cloudNative, desktopBridge, isMac } from '../../modules/retrodex-engine';

import type { Account, CloudApi, Provider } from './core/api';
import { getSecret, setSecret } from './secrets';

const PENDING_KEY = 'retrodex.cloud.login';
const RETURN = 'retrodex-login://auth';
/** The PC app puts the port it listens on in place of 0. */
const DESKTOP_RETURN = 'http://127.0.0.1:0/auth';
/** Back in the app without an answer from the browser: the player closed it. */
const CANCEL_AFTER = 1500;

const url64 = (b64: string) => b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

function base64(bytes: Uint8Array): string {
  const abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const n = (bytes[i] << 16) | ((bytes[i + 1] ?? 0) << 8) | (bytes[i + 2] ?? 0);
    out += abc[n >> 18] + abc[(n >> 12) & 63] + abc[(n >> 6) & 63] + abc[n & 63];
  }
  return out.slice(0, Math.ceil((bytes.length * 4) / 3));
}

export function deviceName(): { device: string; platform: string } {
  if (desktopBridge()) return { device: '', platform: isMac() ? 'mac' : 'windows' };
  if (Platform.OS === 'ios') return { device: Platform.isPad ? 'iPad' : 'iPhone', platform: 'ios' };
  if (Platform.OS !== 'android') return { device: '', platform: 'web' };
  const brand = (Platform.constants as { Brand?: string }).Brand ?? '';
  return { device: brand.length > 3 ? brand[0].toUpperCase() + brand.slice(1) : brand.toUpperCase(), platform: 'android' };
}

/** Opens the provider's page. Null when the player changed their mind. */
export async function signIn(api: CloudApi, provider: Provider): Promise<Account | null> {
  const verifier = url64(base64(Crypto.getRandomBytes(32)));
  const challenge = url64(
    await Crypto.digestStringAsync(Crypto.CryptoDigestAlgorithm.SHA256, verifier, {
      encoding: Crypto.CryptoEncoding.BASE64,
    })
  );
  // Kept on the phone too: Android may close the app while the browser is open.
  await setSecret(PENDING_KEY, verifier);
  const desktop = desktopBridge();
  const url = api.loginUrl(provider, challenge, desktop ? DESKTOP_RETURN : RETURN);
  let back: string | null;
  if (desktop) back = await desktop.login(url);
  else if (Platform.OS === 'ios') {
    const r = await WebBrowser.openAuthSessionAsync(url, RETURN);
    back = r.type === 'success' ? r.url : null;
  } else back = await openOnAndroid(url);
  return finish(api, back);
}

export function cancelSignIn(): void {
  desktopBridge()?.cancelLogin();
}

/** A sign-in that ended while the app was closed (Android). */
export async function resumeSignIn(api: CloudApi): Promise<Account | null> {
  const back = cloudNative()?.takeLoginReturn?.() ?? null;
  return back ? finish(api, back) : null;
}

async function finish(api: CloudApi, back: string | null): Promise<Account | null> {
  const verifier = await getSecret(PENDING_KEY);
  await setSecret(PENDING_KEY, null);
  const code = back && /[?&]code=([^&#]+)/.exec(back)?.[1];
  if (!code || !verifier) return null;
  const { device, platform } = deviceName();
  return api.openSession(decodeURIComponent(code), verifier, device, platform);
}

/** The answer arrives through LoginReturnActivity, with an event. */
async function openOnAndroid(url: string): Promise<string | null> {
  const native = cloudNative();
  if (!native?.takeLoginReturn) return null;
  return new Promise((resolve, reject) => {
    let left = false;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const done = (value: string | null) => {
      clearTimeout(timer);
      event?.remove();
      app.remove();
      resolve(value);
    };
    const look = () => {
      const back = native.takeLoginReturn?.() ?? null;
      if (back) done(back);
      return !!back;
    };
    const event = native.addListener?.('onLoginReturn', look);
    const app = AppState.addEventListener('change', (s) => {
      if (s !== 'active') left = true;
      else if (left && !look()) timer = setTimeout(() => !look() && done(null), CANCEL_AFTER);
      if (s !== 'active') clearTimeout(timer);
    });
    WebBrowser.openBrowserAsync(url, { showInRecents: true }).catch((e) => {
      done(null);
      reject(e);
    });
  });
}
