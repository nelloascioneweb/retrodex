/**
 * Address of the public server, written here once it is online (see
 * docs/cloud-setup.md): every build and update then has it.
 */
const PUBLIC_SERVER = '';

/**
 * Address of the Retrodex cloud server (cloud/server). Without it every
 * account screen stays hidden and the app works exactly as before.
 * EXPO_PUBLIC_CLOUD_URL is for tests.
 */
export const CLOUD_URL = (process.env.EXPO_PUBLIC_CLOUD_URL || PUBLIC_SERVER).trim().replace(/\/+$/, '');

export const PRIVACY_URL = 'https://github.com/nelloascioneweb/retrodex/blob/main/docs/privacy-policy.md';
