// After a deploy: do Google and Apple accept our values? Nobody signs in here.
//   node check-logins.mjs SERVER   (values in the environment, as in the deploy)
// A made-up code must be refused as a bad code ("invalid_grant"): any other
// answer means that the id, the secret or the key is wrong.
import { randomBytes } from 'node:crypto';
import { exchange, providersOn } from './dist/providers.js';

const server = process.argv[2];
let bad = 0;
const say = (ok, text) => {
  console.log(`${ok ? 'ok ' : '::error::'}${text}`);
  if (!ok) bad++;
};

const realFetch = globalThis.fetch;
for (const provider of ['google', 'apple']) {
  if (!providersOn(process.env).includes(provider)) {
    console.log(`::warning::${provider}: values missing, this login is off`);
    continue;
  }
  let answer = null;
  globalThis.fetch = async (...args) => {
    const res = await realFetch(...args);
    answer = await res.clone().json().catch(() => null);
    return res;
  };
  let failure = '';
  await exchange(process.env, provider, 'made-up', `${server}/auth/callback/${provider}`, 'x').catch((e) => (failure = e.message));
  globalThis.fetch = realFetch;
  say(answer?.error === 'invalid_grant', `${provider}: id and secret, answer "${answer?.error ?? failure}"`);

  // The sign-in page must open: it also checks the return address.
  const q = new URLSearchParams({
    provider,
    challenge: randomBytes(32).toString('base64url'),
    redirect: 'http://127.0.0.1:45678/auth',
  });
  const first = await fetch(`${server}/auth/start?${q}`, { redirect: 'manual' });
  const to = first.headers.get('location') ?? '';
  const page = to ? await fetch(to) : null;
  const text = page ? await page.text() : '';
  const wrong = /oauth\/error|redirect_uri_mismatch|invalid_client|invalid_request/.exec(`${page?.url} ${text}`)?.[0];
  say(!!page?.ok && !wrong, `${provider}: sign-in page, ${page ? `${new URL(page.url).host} ${page.status}` : `server ${first.status}`}${wrong ? `, "${wrong}"` : ''}`);
}
process.exit(bad ? 1 : 0);
