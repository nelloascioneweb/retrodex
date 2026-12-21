/**
 * Address of the Retrodex cloud server (cloud/server). Without it every
 * account screen stays hidden and the app works exactly as before.
 */
export const CLOUD_URL = (process.env.EXPO_PUBLIC_CLOUD_URL ?? '').trim().replace(/\/+$/, '');

export const PRIVACY_URL = 'https://github.com/nelloascioneweb/retrodex/blob/main/docs/privacy-policy.md';
