// Runs the real Worker (bundled by `npm test`) inside Miniflare and plays the
// part of two devices of the same player.
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { after, test } from 'node:test';
import { Miniflare } from 'miniflare';

const bindings = { SESSION_SECRET: 'test-secret-test-secret-test-secret-1234', DEV_LOGIN: '1' };
const make = (extra, more = {}) =>
  new Miniflare({
    workers: [
      {
        name: 'cloud',
        modules: true,
        scriptPath: 'dist/index.js',
        compatibilityDate: '2026-08-01',
        durableObjects: { PLAYERS: { className: 'Player', useSQLite: true } },
        bindings: { ...bindings, ...extra },
        ...more,
      },
    ],
  });
const mf = make({});
after(() => mf.dispose());

const O = 'https://cloud.test';
const sha = (d) => createHash('sha256').update(d).digest('hex');
const go = (path, init = {}) => mf.dispatchFetch(O + path, { redirect: 'manual', ...init });

async function code(as, verifier, redirect = 'retrodex-login://auth') {
  const challenge = createHash('sha256').update(verifier).digest('base64url');
  const a = await go(`/auth/start?${new URLSearchParams({ provider: 'dev', challenge, redirect, as })}`);
  assert.equal(a.status, 302);
  const b = await go(a.headers.get('location').replace(O, ''));
  const page = await b.text();
  assert.equal(b.status, 200, page);
  return /code=([\w.-]+)/.exec(page)[1];
}

async function device(as, name) {
  const verifier = randomBytes(32).toString('base64url');
  const c = await code(as, verifier);
  const res = await go('/v1/session', {
    method: 'POST',
    body: JSON.stringify({ code: c, verifier, device: name, platform: 'test' }),
  });
  const session = await res.json();
  assert.equal(res.status, 200);
  const call = async (method, path, body, headers = {}) => {
    const r = await go('/v1/' + path, {
      method,
      headers: { Authorization: `Bearer ${session.token}`, ...headers },
      body: body === undefined ? undefined : typeof body === 'string' || body instanceof Uint8Array ? body : JSON.stringify(body),
    });
    return { status: r.status, body: await r.json() };
  };
  const put = async (slot, base, data, more = {}) => {
    const files = [{ name: 'Game.rxdata', sha: sha(data), size: data.length }];
    const body = { base, files, game: 'reunion', title: 'Re:Union', fp: 'f1', label: '1.0', system: 'rgss', savedAt: 5, playMs: 60000, ...more };
    let r = await call('POST', 'saves/' + slot, body);
    if (r.status !== 422) return r;
    for (const m of r.body.missing) {
      const up = await call('PUT', 'blobs/' + m, Buffer.from(data).toString('base64'), { 'Content-Type': 'text/plain' });
      assert.equal(up.status, 200, JSON.stringify(up.body));
    }
    return call('POST', 'saves/' + slot, body);
  };
  const get = async (h) =>
    Buffer.from(await (await go(`/v1/blobs/${h}?as=base64`, { headers: { Authorization: `Bearer ${session.token}` } })).text(), 'base64');
  return { session, call, put, get };
}

test('a save goes up on one device and comes down on another', async () => {
  const phone = await device('anna', 'Phone');
  const pc = await device('anna', 'PC');
  assert.equal(phone.session.email, 'anna@example.com');
  const data = randomBytes(3_400_000); // bigger than one database row
  const up = await phone.put('reunion~f1', 0, data);
  assert.equal(up.status, 200);
  assert.equal(up.body.current.rev, 1);
  const list = (await pc.call('GET', 'saves')).body.saves;
  assert.equal(list.length, 1);
  assert.equal(list[0].device, 'Phone');
  assert.ok((await pc.get(list[0].files[0].sha)).equals(data));
});

test('an id nobody has is only signed out', async () => {
  const headers = { Authorization: `Bearer ${'ab'.repeat(32)}.${'x'.repeat(32)}` };
  for (const [method, path] of [['GET', 'saves'], ['PUT', 'blobs/' + sha('x')], ['DELETE', 'me']])
    assert.equal((await go('/v1/' + path, { method, headers, body: method === 'PUT' ? 'eA==' : undefined })).status, 401, path);
  const body = JSON.stringify({ code: `${'cd'.repeat(32)}.${'x'.repeat(32)}`, verifier: 'v' });
  assert.equal((await go('/v1/session', { method: 'POST', body })).status, 401);
});

test('a body bigger than allowed is refused, declared or not', async () => {
  const a = await device('otto', 'A');
  const headers = { Authorization: `Bearer ${a.session.token}`, 'Content-Type': 'application/octet-stream' };
  // One byte too many, the last: a server that refuses earlier may cut the connection while the rest is still leaving.
  const pieces = [...Array(24).fill(new Uint8Array(1024 * 1024)), new Uint8Array(1)];
  const stream = new ReadableStream({ pull: (c) => (pieces.length ? c.enqueue(pieces.shift()) : c.close()) });
  const r = await go('/v1/blobs/' + sha('x'), { method: 'PUT', headers, body: stream, duplex: 'half' });
  assert.equal(r.status, 413);
  assert.equal((await a.call('POST', 'saves/x~1', 'x'.repeat(1024 * 1024 + 1))).status, 413);
  assert.equal((await a.put('x~1', 0, 'one')).status, 200);
});

test('too many requests from one address: busy, and the others go on', async () => {
  const few = make({}, { ratelimits: { LIMIT: { namespace_id: '1', simple: { limit: 5, period: 60 } } } });
  const ask = async (ip) => {
    const r = await few.dispatchFetch(O + '/v1/status', { headers: { 'CF-Connecting-IP': ip } });
    await r.text();
    return r.status;
  };
  const many = [];
  for (let i = 0; i < 8; i++) many.push(await ask('192.0.2.1'));
  assert.deepEqual([many[0], many.at(-1)], [200, 429]);
  assert.equal(await ask('192.0.2.2'), 200);
  await few.dispose();
});

test('two different games of the same title: nobody overwrites anybody', async () => {
  const a = await device('bruno', 'A');
  const b = await device('bruno', 'B');
  await a.put('x~1', 0, 'one');
  const clash = await b.put('x~1', 0, 'two');
  assert.equal(clash.status, 409);
  assert.equal(clash.body.current.rev, 1);
  // B keeps the cloud's: its own copy is archived among the versions.
  const arch = await b.put('x~1', 1, 'two', { archive: true });
  assert.equal(arch.status, 200);
  assert.equal(arch.body.current.files[0].sha, sha('one'));
  assert.equal(arch.body.current.rev, 1);
  const versions = (await b.call('GET', 'saves/x~1/versions')).body.versions;
  assert.deepEqual(versions.map((v) => v.files[0].sha), [sha('two')]);
  // A goes on from its base: the archive did not disturb it.
  assert.equal((await a.put('x~1', 1, 'three')).body.current.rev, 3);
});

test('last five previous versions, and restore', async () => {
  const a = await device('carla', 'A');
  let base = 0;
  for (let i = 1; i <= 8; i++) base = (await a.put('y~1', base, 'save ' + i)).body.current.rev;
  let versions = (await a.call('GET', 'saves/y~1/versions')).body.versions;
  assert.deepEqual(versions.map((v) => v.rev), [7, 6, 5, 4, 3]);
  const r = await a.call('POST', 'saves/y~1/restore', { rev: 5 });
  assert.equal(r.body.current.rev, 9);
  assert.equal(r.body.current.files[0].sha, sha('save 5'));
  versions = (await a.call('GET', 'saves/y~1/versions')).body.versions;
  assert.deepEqual(versions.map((v) => v.rev), [8, 7, 6, 4, 3]);
  assert.equal((await a.get(sha('save 5'))).toString(), 'save 5');
  assert.equal((await a.put('y~1', 8, 'late')).status, 409);
});

test('players never see each other', async () => {
  const a = await device('dario', 'A');
  await a.put('z~1', 0, 'secret');
  const b = await device('elena', 'B');
  assert.deepEqual((await b.call('GET', 'saves')).body.saves, []);
  assert.equal((await b.call('GET', 'blobs/' + sha('secret'))).status, 404);
  // A token of one player with the id of another opens nothing.
  const mixed = a.session.token.split('.')[0] + '.' + b.session.token.split('.')[1];
  assert.equal((await go('/v1/saves', { headers: { Authorization: 'Bearer ' + mixed } })).status, 401);
});

test('login: one use, right verifier, allowed return only', async () => {
  const c = await code('fabio', 'v'.repeat(43));
  const post = (verifier) => go('/v1/session', { method: 'POST', body: JSON.stringify({ code: c, verifier }) });
  assert.equal((await post('wrong')).status, 401);
  assert.equal((await post('v'.repeat(43))).status, 401, 'a failed try burns the code');
  const challenge = 'a'.repeat(43);
  for (const redirect of ['https://evil.example/auth', 'http://127.0.0.1:80@evil.example/auth', 'retrodex-login://auth.evil', 'http://127.0.0.1:5000/auth?x=']) {
    const r = await go(`/auth/start?${new URLSearchParams({ provider: 'dev', challenge, redirect })}`);
    assert.equal(r.status, 400, redirect);
    await r.text();
  }
  const forged = await go('/auth/callback/dev?code=fabio&state=e30.AAAA');
  assert.equal(forged.status, 400);
  await forged.text();
  assert.ok(await code('fabio', 'v'.repeat(43), 'http://127.0.0.1:49152/auth'));
});

test('bad saves are refused', async () => {
  const a = await device('gino', 'A');
  const f = (name) => [{ name, sha: sha('x'), size: 1 }];
  for (const name of ['../Game.rxdata', 'a/b.rxdata', 'C:x.rxdata', 'Game.exe', '.rxdata', 'x\u0000.rxdata', 'evil.rb'])
    assert.equal((await a.put('w~1', 0, 'x', { files: f(name) })).status, 400, name);
  assert.equal((await a.put('w~1', 0, 'x', { files: [] })).status, 400, 'empty save');
  assert.equal((await a.put('W/1', 0, 'x')).status, 404);
  assert.equal((await a.call('PUT', 'blobs/' + sha('x'), 'eQ==', { 'Content-Type': 'text/plain' })).status, 400, 'wrong content');
});

test('sign out and delete account', async () => {
  const a = await device('ivo', 'A');
  const b = await device('ivo', 'B');
  await a.put('k~1', 0, 'data');
  assert.equal((await b.call('DELETE', 'session')).status, 200);
  assert.equal((await b.call('GET', 'saves')).status, 401);
  assert.equal((await a.call('GET', 'saves')).status, 200);
  assert.equal((await a.call('DELETE', 'me')).status, 200);
  assert.equal((await a.call('GET', 'me')).status, 401);
  const again = await device('ivo', 'A');
  assert.deepEqual((await again.call('GET', 'saves')).body.saves, []);
});

test('delete account from the web page', async () => {
  const a = await device('lia', 'A');
  await a.put('k~1', 0, 'data');
  const s = await go('/account/delete/start?provider=dev&as=lia');
  const page = await (await go(s.headers.get('location').replace(O, ''))).text();
  assert.match(page, /lia@example\.com/);
  assert.equal((await a.call('GET', 'saves')).body.saves.length, 1, 'nothing before the confirmation');
  const proof = /name="proof" value="([^"]+)"/.exec(page)[1];
  const done = await go('/account/delete', { method: 'POST', body: new URLSearchParams({ proof }) });
  assert.equal(done.status, 200);
  await done.text();
  assert.equal((await a.call('GET', 'saves')).status, 401);
});

test('online the test login is off, and no secret means no service', async () => {
  const live = make({ DEV_LOGIN: '', GOOGLE_CLIENT_ID: 'g', GOOGLE_CLIENT_SECRET: 's' });
  const s = await (await live.dispatchFetch(O + '/v1/status')).json();
  assert.deepEqual(s.providers, ['google']);
  const q = new URLSearchParams({ challenge: 'a'.repeat(43), redirect: 'retrodex-login://auth', provider: 'dev' });
  const dev = await live.dispatchFetch(`${O}/auth/start?${q}`, { redirect: 'manual' });
  assert.equal(dev.status, 400);
  await dev.text();
  q.set('provider', 'google');
  const g = await live.dispatchFetch(`${O}/auth/start?${q}`, { redirect: 'manual' });
  const to = new URL(g.headers.get('location'));
  assert.equal(to.host, 'accounts.google.com');
  assert.equal(to.searchParams.get('redirect_uri'), O + '/auth/callback/google');
  await live.dispose();
  const bare = make({ SESSION_SECRET: '' });
  assert.equal((await bare.dispatchFetch(O + '/v1/status')).status, 503);
  await bare.dispose();
});
