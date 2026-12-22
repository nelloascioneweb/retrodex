// The sync rules of the app (src/cloud/core) against the real server: every
// case of the approved preview, with phones and a PC made of plain objects.
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { after, test } from 'node:test';
import { Miniflare } from 'miniflare';
import { CloudApi } from '../../../src/cloud/core/api.ts';
import { gameKey, versionLabel } from '../../../src/cloud/core/identity.ts';
import { Sync } from '../../../src/cloud/core/sync.ts';

const mf = new Miniflare({
  modules: true,
  scriptPath: 'dist/index.js',
  compatibilityDate: '2026-08-01',
  durableObjects: { PLAYERS: { className: 'Player', useSQLite: true } },
  bindings: { SESSION_SECRET: 'test-secret-test-secret-test-secret-1234', DEV_LOGIN: '1' },
});
after(() => mf.dispose());
const O = 'https://cloud.test';
const sha = (d) => createHash('sha256').update(d).digest('hex');
let clock = 1_800_000_000_000;

/** A phone or PC: games in memory, a switch for the network, a real session. */
async function device(who, name) {
  const net = { on: true };
  const d = { name, games: new Map(), backups: [], net, token: null };
  const api = new CloudApi(O, () => d.token, async (u, i) => {
    if (!net.on) throw new TypeError('Network request failed');
    return mf.dispatchFetch(u, { ...i, redirect: 'manual' });
  });
  d.signIn = async () => {
    const verifier = randomBytes(32).toString('base64url');
    const challenge = createHash('sha256').update(verifier).digest('base64url');
    const a = await mf.dispatchFetch(api.loginUrl('dev', challenge, 'retrodex-login://auth') + '&as=' + who, { redirect: 'manual' });
    const page = await (await mf.dispatchFetch(a.headers.get('location'))).text();
    d.token = (await api.openSession(/code=([\w.-]+)/.exec(page)[1], verifier, name, 'test')).token;
  };
  await d.signIn();
  const g = (path) => d.games.get(path);
  d.install = (id, version, extra = {}) => {
    const path = `/${name}/${id}`;
    d.games.set(path, { files: {}, info: { fp: `${id}-${version}`, system: 'rgss', iniTitle: id, source: `${id} v${version}.zip`, ...extra } });
    return { path, title: id };
  };
  d.write = (game, content, file = 'Game.rxdata') => {
    clock += 60_000;
    g(game.path).files[file] = { data: content, mtime: clock };
  };
  d.content = (game, file = 'Game.rxdata') => g(game.path).files[file]?.data;
  const memory = { text: null };
  d.memory = memory;
  d.api = api;
  d.sync = new Sync(
    {
      info: async (p) => g(p).info,
      saves: async (p) =>
        Object.entries(g(p).files).map(([n, f]) => ({ name: n, size: f.data.length, mtime: f.mtime, sha: sha(f.data) })),
      read: async (p, n) => Buffer.from(g(p).files[n].data).toString('base64'),
      replace: async (p, files) => {
        for (const f of files) assert.equal(sha(Buffer.from(f.data, 'base64')), f.sha);
        d.backups.push(g(p).files);
        g(p).files = Object.fromEntries(files.map((f) => [f.name, { data: Buffer.from(f.data, 'base64').toString(), mtime: ++clock }]));
      },
    },
    api,
    { load: async () => (memory.text ? JSON.parse(memory.text) : null), save: async (m) => void (memory.text = JSON.stringify(m)) }
  );
  return d;
}

test('phone → PC → phone, without questions', async () => {
  const phone = await device('a', 'Phone');
  const pc = await device('a', 'PC');
  const p = phone.install('Opalo', '2.11');
  const c = pc.install('Opalo', '2.11');
  assert.deepEqual(await phone.sync.beforePlay(p), { kind: 'go' });
  assert.equal(await phone.sync.state(p), 'none');
  phone.write(p, 'gym 1');
  await phone.sync.played(p.path, 600_000);
  assert.equal(await phone.sync.state(p), 'wait');
  assert.equal(await phone.sync.send(p), 'sent');
  assert.equal(await phone.sync.send(p), 'same');
  assert.equal(await phone.sync.state(p), 'ok');

  const start = await pc.sync.beforePlay(c);
  assert.equal(start.note, 'resumed');
  assert.equal(start.from.device, 'Phone');
  assert.equal(pc.content(c), 'gym 1');
  pc.write(c, 'gym 2');
  await pc.sync.played(c.path, 300_000);
  assert.equal(await pc.sync.send(c), 'sent');

  assert.equal((await phone.sync.beforePlay(p)).note, 'resumed');
  assert.equal(phone.content(p), 'gym 2');
  const [cloud] = await phone.sync.known();
  assert.equal(cloud.playMs, 900_000);
  assert.equal(cloud.label, '2.11');
  assert.equal(cloud.old, 1);
});

test('first sign-in: asks, copies, finds the other phone already there', async () => {
  const phone = await device('b', 'Phone');
  const x = phone.install('One', '1.0');
  const y = phone.install('Two', '1.0');
  const empty = phone.install('Three', '1.0');
  phone.write(x, 'x');
  phone.write(y, 'y');
  // Played before having an account.
  await phone.sync.counted({ [x.path]: 7_200_000, [y.path]: 0 });
  const list = await phone.sync.toCopy([x, y, empty]);
  assert.deepEqual(list.map((l) => l.game.title), ['One', 'Two']);
  assert.deepEqual(await phone.sync.sendAll([x, y, empty]), ['sent', 'sent']);
  assert.equal((await phone.sync.slotOf(x)).playMs, 7_200_000);
  assert.deepEqual(await phone.sync.toCopy([x, y, empty]), []);

  // A new phone: the game is imported and its save is found.
  const fresh = await device('b', 'New phone');
  const n = fresh.install('One', '1.0');
  assert.equal((await fresh.sync.found(n)).device, 'Phone');
  assert.equal((await fresh.sync.beforePlay(n)).note, 'resumed');
  assert.equal(fresh.content(n), 'x');
});

test('start over: the old save stays among the versions', async () => {
  const phone = await device('c', 'Phone');
  const p = phone.install('One', '1.0');
  phone.write(p, 'old adventure');
  await phone.sync.send(p);
  const pc = await device('c', 'PC');
  const c = pc.install('One', '1.0');
  assert.ok(await pc.sync.found(c));
  await pc.sync.startOver(c);
  assert.equal(await pc.sync.state(c), 'none');
  assert.deepEqual(await pc.sync.beforePlay(c), { kind: 'go' });
  assert.equal(pc.content(c), undefined);
  pc.write(c, 'new adventure');
  assert.equal(await pc.sync.send(c), 'sent');
  const { slot } = await pc.sync.slotOf(c);
  const [old] = await pc.sync.versions(slot);
  assert.equal(old.files[0].sha, sha('old adventure'));
  await pc.sync.restore(slot, old.rev);
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  assert.equal(pc.content(c), 'old adventure');
});

async function clash(who) {
  const phone = await device(who, 'Phone');
  const pc = await device(who, 'PC');
  const p = phone.install('One', '1.0');
  const c = pc.install('One', '1.0');
  phone.write(p, 'common');
  await phone.sync.send(p);
  await pc.sync.beforePlay(c);
  phone.net.on = false;
  phone.write(p, 'phone goes on');
  assert.equal(await phone.sync.send(p), 'offline');
  pc.write(c, 'pc goes on');
  await pc.sync.send(c);
  phone.net.on = true;
  assert.equal(await phone.sync.send(p), 'pick', 'never overwrites the PC by itself');
  assert.equal(await phone.sync.state(p), 'pick');
  const ask = await phone.sync.beforePlay(p);
  assert.equal(ask.kind, 'pick');
  assert.equal(ask.cloud.device, 'PC');
  assert.equal(phone.content(p), 'phone goes on');
  return { phone, pc, p, c };
}

test('two different saves: keep this one', async () => {
  const { phone, pc, p, c } = await clash('d');
  await phone.sync.keepLocal(p);
  assert.equal(await phone.sync.state(p), 'ok');
  const { slot } = await phone.sync.slotOf(p);
  assert.ok((await phone.sync.versions(slot)).some((v) => v.files[0].sha === sha('pc goes on')));
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  assert.equal(pc.content(c), 'phone goes on');
});

test('two different saves: take the cloud', async () => {
  const { phone, p } = await clash('e');
  await phone.sync.takeCloud(p);
  assert.equal(phone.content(p), 'pc goes on');
  assert.equal(await phone.sync.state(p), 'ok');
  const { slot } = await phone.sync.slotOf(p);
  assert.ok((await phone.sync.versions(slot)).some((v) => v.files[0].sha === sha('phone goes on')));
  assert.equal(phone.backups.at(-1)['Game.rxdata'].data, 'phone goes on', 'a copy stays on the phone too');
});

test('another version of the game: asked once, never mixed', async () => {
  const phone = await device('f', 'Phone');
  const pc = await device('f', 'PC');
  const p = phone.install('Pokémon Opalo V2.11', '2.11', { patchLanguage: 'ITA' });
  const c = pc.install('Pokemon Opalo', '2.10');
  pc.write(c, 'pc 2.10');
  await pc.sync.send(c);
  phone.write(p, 'phone 2.11');
  await phone.sync.send(p);
  const ask = await pc.sync.beforePlay(c);
  assert.equal(ask.kind, 'version');
  assert.equal(ask.cloud.label, '2.11 · ITA');
  assert.equal(ask.label, '2.10');
  await pc.sync.ignoreVersion(c, ask.cloud.slot);
  assert.deepEqual(await pc.sync.beforePlay(c), { kind: 'go' });
  assert.equal(pc.content(c), 'pc 2.10');
  // Tried anyway: this version gets its own copy, the original is untouched.
  await pc.sync.takeVersion(c, ask.cloud.slot);
  assert.equal(pc.content(c), 'phone 2.11');
  const cloud = await pc.sync.refresh();
  assert.equal(cloud.length, 2);
  assert.equal(cloud.find((s) => s.slot === ask.cloud.slot).rev, 1);
  const mine = await pc.sync.slotOf(c);
  assert.equal((await pc.sync.versions(mine.slot))[0].files[0].sha, sha('pc 2.10'));
  // The phone sees the same content under another version: nothing to ask.
  assert.deepEqual(await phone.sync.beforePlay(p), { kind: 'go' });
});

test('without internet everything goes on, then it catches up', async () => {
  const phone = await device('g', 'Phone');
  const p = phone.install('One', '1.0');
  phone.net.on = false;
  assert.deepEqual(await phone.sync.beforePlay(p), { kind: 'go', note: 'offline' });
  phone.write(p, 'on the train');
  assert.equal(await phone.sync.send(p), 'offline');
  assert.equal(await phone.sync.state(p), 'wait');
  phone.net.on = true;
  assert.deepEqual(await phone.sync.sendAll([p]), ['sent']);
});

test('session ended: the game starts anyway, after a new sign-in it syncs', async () => {
  const phone = await device('h', 'Phone');
  const p = phone.install('One', '1.0');
  phone.write(p, 'mine');
  const good = phone.token;
  phone.token = good.slice(0, -4) + 'AAAA';
  assert.deepEqual(await phone.sync.beforePlay(p), { kind: 'go', note: 'expired' });
  assert.equal(phone.content(p), 'mine');
  phone.token = good;
  assert.equal(await phone.sync.send(p), 'sent');
});

test('a game deleted here, added again: the save comes back', async () => {
  const phone = await device('i', 'Phone');
  let p = phone.install('One', '1.0');
  phone.write(p, 'before');
  await phone.sync.send(p);
  await phone.sync.removed(p.path);
  p = phone.install('One', '1.0');
  assert.ok(await phone.sync.found(p));
  await phone.sync.beforePlay(p);
  assert.equal(phone.content(p), 'before');
});

test('an emptied save folder never empties the cloud', async () => {
  const phone = await device('j', 'Phone');
  const p = phone.install('One', '1.0');
  phone.write(p, 'precious');
  await phone.sync.send(p);
  phone.games.get(p.path).files = {};
  assert.equal(await phone.sync.send(p), 'nothing');
  assert.equal((await phone.sync.beforePlay(p)).note, 'resumed');
  assert.equal(phone.content(p), 'precious');
});

test('account deleted and made again: saves are still here and go up again', async () => {
  const phone = await device('k', 'Phone');
  const pc = await device('k', 'PC');
  const p = phone.install('One', '1.0');
  const c = pc.install('One', '1.0');
  phone.write(p, 'mine');
  await phone.sync.send(p);
  await pc.sync.beforePlay(c);
  await phone.api.deleteAccount();
  await phone.sync.forget();
  assert.equal(phone.content(p), 'mine');
  // The PC did not know: it only sees an ended session.
  pc.write(c, 'mine 2');
  assert.equal(await pc.sync.send(c), 'expired');
  await pc.signIn();
  assert.equal(await pc.sync.send(c), 'sent', 'the old base no longer exists: a new save is made');
  await phone.signIn();
  assert.equal((await phone.sync.beforePlay(p)).kind, 'pick');
});

test('two sends at once from the same device', async () => {
  const phone = await device('l', 'Phone');
  const p = phone.install('One', '1.0');
  phone.write(p, 'a');
  phone.write(p, 'b', 'Game_1.rxdata');
  const r = await Promise.all([phone.sync.send(p), phone.sync.send(p), phone.sync.beforePlay(p)]);
  assert.deepEqual(r, ['sent', 'same', { kind: 'go' }]);
  assert.equal((await phone.sync.known())[0].files.length, 2);
});

test('names and versions', () => {
  const key = (t) => gameKey({ fp: 'x', system: 'rgss', iniTitle: t }, t);
  assert.equal(key('Pokémon Opalo V2.11'), 'opalo');
  assert.equal(key('Pokemon Opalo'), 'opalo');
  assert.equal(key('Pokémon Re:Union'), 'reunion');
  assert.equal(key('Pokemon Reborn'), 'reborn');
  assert.equal(key('Pokémon Z'), 'z');
  assert.equal(key('Pokémon'), 'pokemon');
  assert.equal(key('ポケモン'), 'game');
  assert.equal(gameKey({ fp: 'x', system: 'gba', romCode: 'BPRE', romTitle: 'POKEMON FIRE' }, 'Unbound'), 'bprepokemonfire');
  const label = (source, patchLanguage) => versionLabel({ fp: 'x', system: 'rgss', source, patchLanguage });
  assert.equal(label('Pokemon Opalo V2.11.zip', 'ITA'), '2.11 · ITA');
  assert.equal(label('Xenoverse-public-1.5.5.zip'), '1.5.5');
  assert.equal(label('ReUnion_ITA.zip'), '');
  assert.equal(label('Pokemon Reborn 19.5.zip'), '19.5');
});
