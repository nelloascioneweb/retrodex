import { b64url, jwtClaims, unb64 } from './crypto';

/** Settings of the Worker. A login whose values are missing is simply off. */
export interface Env {
  PLAYERS: DurableObjectNamespace<import('./player').Player>;
  /** Long random text: signs login states and turns provider ids into player ids. */
  SESSION_SECRET: string;
  /** Absent in the tests. */
  LIMIT?: RateLimit;
  GOOGLE_CLIENT_ID?: string;
  GOOGLE_CLIENT_SECRET?: string;
  /** Apple Services ID, e.g. io.github.nelloascioneweb.retrodex.login */
  APPLE_CLIENT_ID?: string;
  APPLE_TEAM_ID?: string;
  APPLE_KEY_ID?: string;
  /** Content of the AuthKey_XXXX.p8 file. */
  APPLE_PRIVATE_KEY?: string;
  /** Only for local tests: a login without provider. Never set it online. */
  DEV_LOGIN?: string;
}

export type Provider = 'google' | 'apple' | 'dev';
export type Identity = { sub: string; email: string | null; refresh: string | null };

export function providersOn(env: Env): Provider[] {
  const on: Provider[] = [];
  if (env.GOOGLE_CLIENT_ID && env.GOOGLE_CLIENT_SECRET) on.push('google');
  if (env.APPLE_CLIENT_ID && env.APPLE_TEAM_ID && env.APPLE_KEY_ID && env.APPLE_PRIVATE_KEY) on.push('apple');
  if (env.DEV_LOGIN === '1') on.push('dev');
  return on;
}

export function authorizeUrl(env: Env, provider: Provider, callback: string, state: string, nonce: string): string {
  const q = new URLSearchParams({ response_type: 'code', redirect_uri: callback, state, nonce });
  if (provider === 'google') {
    q.set('client_id', env.GOOGLE_CLIENT_ID!);
    q.set('scope', 'openid email');
    q.set('prompt', 'select_account');
    return `https://accounts.google.com/o/oauth2/v2/auth?${q}`;
  }
  q.set('client_id', env.APPLE_CLIENT_ID!);
  // Asking for the e-mail obliges Apple to answer with a form post.
  q.set('scope', 'email');
  q.set('response_mode', 'form_post');
  return `https://appleid.apple.com/auth/authorize?${q}`;
}

export async function exchange(
  env: Env,
  provider: Provider,
  code: string,
  callback: string,
  nonce: string
): Promise<Identity> {
  const google = provider === 'google';
  const clientId = google ? env.GOOGLE_CLIENT_ID! : env.APPLE_CLIENT_ID!;
  const res = await fetch(google ? 'https://oauth2.googleapis.com/token' : 'https://appleid.apple.com/auth/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'authorization_code',
      code,
      redirect_uri: callback,
      client_id: clientId,
      client_secret: google ? env.GOOGLE_CLIENT_SECRET! : await appleSecret(env),
    }),
  });
  if (!res.ok) throw new Error(`${provider} token ${res.status}`);
  const tokens = (await res.json()) as { id_token?: string; refresh_token?: string };
  // The token comes straight from the provider over TLS: checking who issued
  // it, for whom and for which login is enough (OpenID Connect Core 3.1.3.7).
  const claims = jwtClaims(tokens.id_token ?? '');
  const issuers = google ? ['https://accounts.google.com', 'accounts.google.com'] : ['https://appleid.apple.com'];
  if (
    !issuers.includes(String(claims.iss)) ||
    claims.aud !== clientId ||
    Number(claims.exp) * 1000 < Date.now() ||
    claims.nonce !== nonce ||
    !claims.sub
  ) {
    throw new Error(`${provider} identity refused`);
  }
  return {
    sub: String(claims.sub),
    email: typeof claims.email === 'string' ? claims.email : null,
    // Kept only for Apple, which wants it back when the account is deleted.
    refresh: google ? null : (tokens.refresh_token ?? null),
  };
}

/** Apple's client secret: a short-lived JWT signed with the .p8 key. */
async function appleSecret(env: Env): Promise<string> {
  const pem = env.APPLE_PRIVATE_KEY!.replace(/-----[^-]+-----/g, '').replace(/\\n|\s/g, '');
  const key = await crypto.subtle.importKey('pkcs8', unb64(pem), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const now = Math.floor(Date.now() / 1000);
  const part = (v: object) => b64url(new TextEncoder().encode(JSON.stringify(v)));
  const body = `${part({ alg: 'ES256', kid: env.APPLE_KEY_ID })}.${part({
    iss: env.APPLE_TEAM_ID,
    iat: now,
    exp: now + 300,
    aud: 'https://appleid.apple.com',
    sub: env.APPLE_CLIENT_ID,
  })}`;
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(body));
  return `${body}.${b64url(sig)}`;
}

/** Tells Apple that the player no longer uses this login. True when Apple agreed. */
export async function revokeApple(env: Env, refresh: string): Promise<boolean> {
  if (!providersOn(env).includes('apple')) return false;
  const res = await fetch('https://appleid.apple.com/auth/revoke', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      client_id: env.APPLE_CLIENT_ID!,
      client_secret: await appleSecret(env),
      token: refresh,
      token_type_hint: 'refresh_token',
    }),
  });
  return res.ok;
}
