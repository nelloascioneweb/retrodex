import { b64url, hex, randomToken, seal, sha256, unb64, unseal } from './crypto';
import { confirmDeletePage, deletePage, donePage, errorPage, homePage, returnPage } from './pages';
import type { PlayerCalls } from './player';
import { authorizeUrl, exchange, providersOn, type Env, type Identity, type Provider } from './providers';

export { Player } from './player';

type State = { exp: number; p: Provider; c: string; r: string; n: string; v?: string };

/** Where a finished login may go back to: the app, or Retrodex on this same PC. */
const REDIRECT = /^(retrodex-login:\/\/auth|http:\/\/127\.0\.0\.1:\d{4,5}\/auth)$/;
const PRIVACY = 'https://github.com/nelloascioneweb/retrodex/blob/main/docs/privacy-policy.md';
const MAX_BODY = 24 * 1024 * 1024;
/** Everything that is not a save file: lists of names, login forms. */
const MAX_TEXT = 1024 * 1024;

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    try {
      if (!env.SESSION_SECRET || env.SESSION_SECRET.length < 32) return json(503, { error: 'setup' });
      if (url.pathname.startsWith('/v1/')) {
        if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
        if (await tooMany(request, env)) return withCors(json(429, { error: 'busy' }));
        return withCors(await api(request, env, url));
      }
      if (await tooMany(request, env)) return html(errorPage(lang(request)), 429);
      return await web(request, env, url);
    } catch (e) {
      if (e instanceof TooBig)
        return url.pathname.startsWith('/v1/') ? withCors(json(413, { error: 'size' })) : html(errorPage(lang(request)), 413);
      console.error(e instanceof Error ? e.message : e);
      return url.pathname.startsWith('/v1/') ? withCors(json(500, { error: 'server' })) : html(errorPage(lang(request)), 500);
    }
  },
} satisfies ExportedHandler<Env>;

/** One address asking far more than any player does (a first copy of a full library is some hundred requests). */
async function tooMany(request: Request, env: Env): Promise<boolean> {
  if (!env.LIMIT) return false;
  const ip = request.headers.get('CF-Connecting-IP') ?? '';
  // With IPv6 every home has a whole /64.
  const key = ip.includes(':') ? ip.split(':').slice(0, 4).join(':') : ip;
  return !(await env.LIMIT.limit({ key })).success;
}

class TooBig extends Error {}

/** The body of a request, never more than `max` bytes whatever it declared. */
async function read(request: Request, max: number): Promise<Uint8Array> {
  if (Number(request.headers.get('Content-Length') ?? 0) > max) throw new TooBig();
  const parts: Uint8Array[] = [];
  let size = 0;
  for await (const part of request.body ?? []) {
    size += part.length;
    if (size > max) throw new TooBig();
    parts.push(part);
  }
  const all = new Uint8Array(size);
  let at = 0;
  for (const part of parts) {
    all.set(part, at);
    at += part.length;
  }
  return all;
}
const readText = async (request: Request, max: number) => new TextDecoder().decode(await read(request, max));

/**
 * The PC app is a web page inside a window, so the browser rules apply. Any
 * origin is fine: a session travels in a header, never in a cookie, and no
 * other page can know it.
 */
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
  'Access-Control-Max-Age': '86400',
};

function withCors(r: Response): Response {
  for (const [k, v] of Object.entries(CORS)) r.headers.set(k, v);
  return r;
}

function json(status: number, body: unknown): Response {
  return Response.json(body ?? {}, { status, headers: { 'Cache-Control': 'no-store' } });
}

function html(page: { body: string }, status = 200, extra: Record<string, string> = {}): Response {
  const nonce = randomToken(12);
  return new Response(page.body.replaceAll('%NONCE%', nonce), {
    status,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-store',
      'Referrer-Policy': 'no-referrer',
      'X-Content-Type-Options': 'nosniff',
      'Content-Security-Policy': `default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}'; base-uri 'none'; frame-ancestors 'none'`,
      ...extra,
    },
  });
}

const lang = (r: Request) => (r.headers.get('Accept-Language') ?? 'en').slice(0, 2).toLowerCase();
const player = (env: Env, uid: string) =>
  env.PLAYERS.get(env.PLAYERS.idFromName(uid)) as unknown as PlayerCalls;
/** "player id.secret": the id only says which object to ask. */
const split = (text: string): [string, string] | null => {
  const m = /^([0-9a-f]{64})\.([\w-]{20,})$/.exec(text);
  return m ? [m[1], m[2]] : null;
};

// ---------- API used by the apps ----------

async function api(request: Request, env: Env, url: URL): Promise<Response> {
  const path = url.pathname.slice(4);
  if (request.method === 'GET' && path === 'status') return json(200, { ok: true, providers: providersOn(env) });

  if (request.method === 'POST' && path === 'session') {
    const b = JSON.parse(await readText(request, MAX_TEXT)) as Record<string, string>;
    const code = split(String(b.code ?? ''));
    if (!code || !b.verifier) return json(400, { error: 'code' });
    const r = await player(env, code[0]).openSession(
      code[1],
      String(b.verifier),
      String(b.device ?? '').slice(0, 60),
      String(b.platform ?? '').slice(0, 12)
    );
    const body = r.body as { token?: string };
    if (body.token) body.token = `${code[0]}.${body.token}`;
    return json(r.status, body);
  }

  const token = split((request.headers.get('Authorization') ?? '').replace(/^Bearer /, ''));
  if (!token) return json(401, { error: 'session' });
  const who = player(env, token[0]);

  if (request.method === 'PUT' && path.startsWith('blobs/')) {
    // The apps send base64 text: React Native has no reliable binary upload.
    const raw = request.headers.get('Content-Type')?.startsWith('text/plain')
      ? unb64(await readText(request, MAX_BODY))
      : await read(request, MAX_BODY);
    const r = await who.putBlob(token[1], path.slice(6), raw);
    return json(r.status, r.body);
  }
  const body = request.method === 'POST' ? JSON.parse(await readText(request, MAX_TEXT)) : null;
  const r = await who.call(token[1], request.method, path, body);
  if (r.body instanceof Uint8Array) {
    if (url.searchParams.get('as') === 'base64')
      return new Response(b64url(r.body).replaceAll('-', '+').replaceAll('_', '/'), {
        headers: { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' },
      });
    return new Response(r.body, { headers: { 'Content-Type': 'application/octet-stream' } });
  }
  return json(r.status, r.body);
}

// ---------- pages seen in the browser ----------

async function web(request: Request, env: Env, url: URL): Promise<Response> {
  const l = lang(request);
  const path = url.pathname;
  if (path === '/') return html(homePage(l));
  if (path === '/privacy') return new Response(null, { status: 302, headers: { Location: PRIVACY } });
  if (path === '/auth/start') return start(env, url, l);
  if (path.startsWith('/auth/callback/')) return callback(request, env, url, l);
  if (path === '/account/delete' && request.method === 'GET') return html(deletePage(l, providersOn(env)));
  if (path === '/account/delete/start') {
    // Same login as in the app, but this page keeps both halves of the proof.
    const v = randomToken();
    return login(env, url, url.searchParams.get('provider') as Provider, b64url(await sha256(v)), 'delete', v, l);
  }
  if (path === '/account/delete' && request.method === 'POST') {
    const form = new URLSearchParams(await readText(request, MAX_TEXT));
    const proof = await unseal<{ exp: number; code: string; v: string }>(env.SESSION_SECRET, String(form.get('proof')));
    const code = proof && split(proof.code);
    if (!proof || !code) return html(errorPage(l), 400);
    const r = await player(env, code[0]).eraseWithCode(code[1], proof.v);
    return r.status === 200 ? html(donePage(l)) : html(errorPage(l), 400);
  }
  return html(errorPage(l), 404);
}

async function start(env: Env, url: URL, l: string): Promise<Response> {
  const q = url.searchParams;
  const redirect = q.get('redirect') ?? '';
  const challenge = q.get('challenge') ?? '';
  if (!REDIRECT.test(redirect) || !/^[\w-]{43}$/.test(challenge)) return html(errorPage(l), 400);
  return login(env, url, q.get('provider') as Provider, challenge, redirect, undefined, l);
}

async function login(env: Env, url: URL, p: Provider, c: string, r: string, v: string | undefined, l: string) {
  if (!providersOn(env).includes(p)) return html(errorPage(l), 400);
  const n = randomToken(16);
  const state = await seal(env.SESSION_SECRET, { exp: Date.now() + 15 * 60_000, p, c, r, n, v } satisfies State);
  const callbackUrl = `${url.origin}/auth/callback/${p}`;
  return new Response(null, {
    status: 302,
    headers: {
      Location: p === 'dev' ? `${callbackUrl}?${new URLSearchParams({ state, code: url.searchParams.get('as') ?? 'tester' })}` : authorizeUrl(env, p, callbackUrl, state, n),
      'Cache-Control': 'no-store',
    },
  });
}

async function callback(request: Request, env: Env, url: URL, l: string): Promise<Response> {
  const q = request.method === 'POST' ? new URLSearchParams(await readText(request, MAX_TEXT)) : url.searchParams;
  const state = await unseal<State>(env.SESSION_SECRET, q.get('state') ?? '');
  const p = url.pathname.split('/').pop() as Provider;
  if (!state || state.p !== p || !providersOn(env).includes(p)) return html(errorPage(l), 400);
  const code = q.get('code');
  // The player closed the provider's page: back to the app, nothing changed.
  if (!code) return state.r === 'delete' ? html(errorPage(l), 400) : html(returnPage(l, `${state.r}?error=cancelled`));
  const who: Identity =
    p === 'dev'
      ? { sub: code, email: `${code}@example.com`, refresh: null }
      : await exchange(env, p, code, `${url.origin}${url.pathname}`, state.n);
  // The provider's id never leaves this server.
  const uid = hex(await sha256(`${env.SESSION_SECRET}:${p}:${who.sub}`));
  const one = `${uid}.${await player(env, uid).loginCode(p, who.email, who.refresh, state.c)}`;
  if (state.r === 'delete') {
    const proof = await seal(env.SESSION_SECRET, { exp: Date.now() + 4 * 60_000, code: one, v: state.v });
    return html(confirmDeletePage(l, who.email, proof));
  }
  return html(returnPage(l, `${state.r}?code=${one}`));
}
