/**
 * Address of the public server (docs/cloud-setup.md). Every build and update
 * has it; empty hides the accounts.
 */
const PUBLIC_SERVER = 'https://retrodex-cloud.niohammer.workers.dev';

/**
 * Address of the Retrodex cloud server (cloud/server). Without it every
 * account screen stays hidden and the app works exactly as before.
 * EXPO_PUBLIC_CLOUD_URL is for tests.
 */
export const CLOUD_URL = (process.env.EXPO_PUBLIC_CLOUD_URL || PUBLIC_SERVER).trim().replace(/\/+$/, '');

export const PRIVACY_URL = 'https://github.com/nelloascioneweb/retrodex/blob/main/docs/privacy-policy.md';
