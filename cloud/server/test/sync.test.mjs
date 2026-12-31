// The sync rules of the app (src/cloud/core) against the real server: every
// case of the approved preview, with phones and a PC made of plain objects.
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { after, test } from 'node:test';
import { Miniflare } from 'miniflare';
import { CloudApi } from '../../../src/cloud/core/api.ts';
import { gameKey, related, versionLabel } from '../../../src/cloud/core/identity.ts';
import { isBlank, matchOf } from '../../../src/cloud/core/match.ts';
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
/** The same numbers at every run. */
let seed = 7;
const random = () => (seed = (seed * 48271) % 2147483647) / 2147483647;

/** A phone or PC: games in memory, a switch for the network, a real session. */
async function device(who, name) {
  /** [weak]: how often a request is lost, half of the times after the server has done its job. */
  const net = { on: true, weak: 0 };
  const d = { name, games: new Map(), backups: [], net, token: null };
  const api = new CloudApi(
    O,
    () => d.token,
    async (u, i) => {
      if (!net.on) throw new TypeError('Network request failed');
      const lost = random() < net.weak;
      if (lost && random() < 0.5) throw new TypeError('Network request failed');
      const answer = await mf.dispatchFetch(u, { ...i, redirect: 'manual' });
      if (lost) throw new TypeError('Network request failed');
      return answer;
    },
  );
  d.signIn = async () => {
    const verifier = randomBytes(32).toString('base64url');
    const challenge = createHash('sha256').update(verifier).digest('base64url');
    const a = await mf.dispatchFetch(api.loginUrl('dev', challenge, 'retrodex-login://auth') + '&as=' + who, {
      redirect: 'manual',
    });
    const page = await (await mf.dispatchFetch(a.headers.get('location'))).text();
    d.token = (await api.openSession(/code=([\w.-]+)/.exec(page)[1], verifier, name, 'test')).token;
  };
  await d.signIn();
  const g = (path) => d.games.get(path);
  d.install = (id, version, extra = {}) => {
    const path = `/${name}/${id}`;
    d.games.set(path, {
      files: {},
      info: { fp: `${id}-${version}`, system: 'rgss', iniTitle: id, source: `${id} v${version}.zip`, ...extra },
    });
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
  d.errors = [];
  /** The app opened again: only what it had written down is left. */
  d.restart = () => {
    d.sync = new Sync(
      {
        info: async (p) => g(p).info,
        saves: async (p) =>
          Object.entries(g(p).files).map(([n, f]) => ({
            name: n,
            size: f.data.length,
            mtime: f.mtime,
            sha: sha(f.data),
          })),
        read: async (p, n) => Buffer.from(g(p).files[n].data).toString('base64'),
        replace: async (p, files) => {
          for (const f of files) assert.equal(sha(Buffer.from(f.data, 'base64')), f.sha);
          d.backups.push(g(p).files);
          g(p).files = Object.fromEntries(
            files.map((f) => [f.name, { data: /sav$/.test(f.name) ? Buffer.from(f.data, 'base64') : Buffer.from(f.data, 'base64').toString(), mtime: ++clock }]),
          );
        },
      },
      api,
      {
        load: async () => (memory.text ? JSON.parse(memory.text) : null),
        save: async (m) => void (memory.text = JSON.stringify(m)),
      },
      () => clock,
      (e) => d.errors.push(e),
    );
  };
  d.restart();
  return d;
}

test('a cartridge that was never saved is not a save', async () => {
  for (const n of [512, 8192, 131072])
    for (const b of [0, 0xff]) assert.ok(isBlank('game.sav', Buffer.alloc(n, b).toString('base64')));
  assert.ok(!isBlank('game.sav', Buffer.concat([Buffer.alloc(8191, 0xff), Buffer.from([1])]).toString('base64')));
  const phone = await device('blank', 'Phone');
  const pc = await device('blank', 'PC');
  const rom = { system: 'gba', romCode: 'BPRE', romTitle: 'FIRE' };
  const p = phone.install('Unbound', '2', rom);
  const c = pc.install('Unbound', '2', rom);
  phone.write(p, '\0'.repeat(8192), 'game.sav');
  assert.equal(await phone.sync.send(p), 'nothing');
  assert.deepEqual(await phone.sync.toCopy([p]), []);
  assert.deepEqual(await phone.sync.refresh(), []);
  // The real one arrives without a question, and is never against the blank one.
  pc.write(c, 'a real save', 'game.sav');
  assert.equal(await pc.sync.send(c), 'sent');
  assert.equal((await phone.sync.beforePlay(p)).note, 'resumed');
  assert.equal(String(phone.content(p, 'game.sav')), 'a real save');
});

test('old copies made by the game stay on the device, however many they are', async () => {
  const phone = await device('copies', 'Phone');
  const pc = await device('copies', 'PC');
  const p = phone.install('Copies', '1');
  const c = pc.install('Copies', '1');
  const old = (slot, n) => `${slot} - ${n} - Ann - 1h ${n}m - 2 badges - Town.rxdata`;
  for (let n = 1; n <= 50; n++) {
    phone.write(p, `one ${n}`, old('Game', n));
    phone.write(p, `two ${n}`, old('Game_2', n));
  }
  phone.write(p, 'one');
  phone.write(p, 'two', 'Game_2.rxdata');
  // The save of this one is gone: the copy is all that is left.
  phone.write(p, 'three', old('Game_3', 1));
  assert.equal(await phone.sync.send(p), 'sent');
  const sent = (await phone.sync.known())[0].files.map((f) => f.name).sort();
  assert.deepEqual(sent, ['Game.rxdata', old('Game_3', 1), 'Game_2.rxdata'].sort());

  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  // The game renames the save in use and writes a new one.
  pc.write(c, 'one', old('Game', 51));
  pc.write(c, 'one, later');
  assert.equal(await pc.sync.send(c), 'sent');
  // Only an old copy went away: nothing new to say.
  delete pc.games.get(c.path).files[old('Game', 51)];
  assert.equal(await pc.sync.send(c), 'same');

  assert.equal((await phone.sync.beforePlay(p)).note, 'resumed');
  assert.equal(phone.content(p), 'one, later');
  assert.equal(phone.content(p, old('Game', 1)), 'one 1');
  assert.equal(phone.content(p, old('Game_2', 50)), 'two 50');
  assert.equal(Object.keys(phone.games.get(p.path).files).length, 103);
  assert.equal(await phone.sync.send(p), 'same');
  assert.deepEqual([...phone.errors, ...pc.errors], []);
});

test("Infinite Fusion's ten copies of each save stay on the device", async () => {
  const phone = await device('copies-fusion', 'Phone');
  const p = phone.install('Fusion', '1');
  const slots = ['File A', 'File B', 'File H', 'Auto 1', 'Auto 2'];
  for (const slot of slots) {
    for (let n = 10; n < 20; n++) phone.write(p, `${slot} ${n}`, `${slot}_202612301159${n}.rxdata`);
    phone.write(p, slot, `${slot}.rxdata`);
  }
  // Deleted in the game: only its copy is left. And a copy made before updating an old save.
  phone.write(p, 'gone', 'File C_20261230115900.rxdata');
  phone.write(p, 'before', 'Backup000.rxdata');
  assert.equal(await phone.sync.send(p), 'sent');
  const sent = (await phone.sync.known())[0].files.map((f) => f.name).sort();
  assert.deepEqual(sent, [...slots.map((s) => `${s}.rxdata`), 'File C_20261230115900.rxdata', 'Backup000.rxdata'].sort());
});

test('old copies sent by an older app are not a different save', async () => {
  const phone = await device('copies-older', 'Phone');
  const p = phone.install('Older', '1');
  const copy = 'Game - 1 - Ann - 0h 1m - 0 badges - Town.rxdata';
  phone.write(p, 'now');
  assert.equal(await phone.sync.send(p), 'sent');
  // The same save, sent again with its copy by the app of before.
  const e = (await phone.sync.known())[0];
  await phone.api.put(sha('before'), Buffer.from('before').toString('base64'));
  const files = [...e.files, { name: copy, size: 6, sha: sha('before') }];
  const { game, title, fp, label, system, savedAt, playMs } = e;
  assert.ok((await phone.api.commit(e.slot, { base: e.rev, files, game, title, fp, label, system, savedAt, playMs })).ok);
  assert.deepEqual(await phone.sync.beforePlay(p), { kind: 'go' });
  assert.equal(phone.content(p), 'now');
  // Where there is nothing yet, they still arrive.
  const pc = await device('copies-older', 'PC');
  const c = pc.install('Older', '1');
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  assert.equal(pc.content(c, copy), 'before');
});

test('two playthroughs, a cloud filled by the older app, then one device goes on: no question, nothing lost', async () => {
  const pc = await device('copies-update', 'PC');
  const phone = await device('copies-update', 'Phone');
  const c = pc.install('Update', '1');
  const p = phone.install('Update', '1');
  const old = (slot, n) => `${slot} - ${n} - Ann - 1h ${n}m - 2 badges - Town.rxdata`;
  pc.write(c, 'one');
  pc.write(c, 'two', 'Game_2.rxdata');
  assert.equal(await pc.sync.send(c), 'sent');
  // What the older app had sent and written down: the old copies too.
  for (const [file, text] of [[old('Game', 1), 'before one'], [old('Game_2', 1), 'before two']]) pc.write(c, text, file);
  const e = (await pc.sync.known())[0];
  const files = [...e.files];
  for (const name of [old('Game', 1), old('Game_2', 1)]) {
    const text = pc.content(c, name);
    await pc.api.put(sha(text), Buffer.from(text).toString('base64'));
    files.push({ name, size: text.length, sha: sha(text) });
  }
  const { game, title, fp, label, system, savedAt, playMs } = e;
  const r = await pc.api.commit(e.slot, { base: e.rev, files, game, title, fp, label, system, savedAt, playMs });
  const m = JSON.parse(pc.memory.text);
  m.games[c.path].base = {
    rev: r.current.rev, savedAt, playMs, matches: [],
    hash: files.map((f) => `${f.name}:${f.sha}`).sort().join('|'),
  };
  pc.memory.text = JSON.stringify(m);

  // The phone, already updated, takes everything and goes on.
  assert.equal((await phone.sync.beforePlay(p)).note, 'resumed');
  phone.write(p, 'one, later');
  assert.equal(await phone.sync.send(p), 'sent');

  // The PC is updated now.
  pc.restart();
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  assert.equal(pc.content(c), 'one, later');
  assert.equal(pc.content(c, 'Game_2.rxdata'), 'two');
  assert.equal(pc.content(c, old('Game', 1)), 'before one');
  assert.equal(pc.content(c, old('Game_2', 1)), 'before two');
});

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
  assert.deepEqual(
    list.map((l) => l.game.title),
    ['One', 'Two'],
  );
  assert.deepEqual(await phone.sync.sendAll([x, y, empty]), ['sent', 'sent']);
  assert.equal((await phone.sync.slotOf(x)).playMs, 7_200_000);
  assert.deepEqual(await phone.sync.toCopy([x, y, empty]), []);

  // A new phone: the game is imported and its save is found.
  const fresh = await device('b', 'New phone');
  const n = fresh.install('One', '1.0');
  assert.equal((await fresh.sync.found(n)).device, 'Phone');
  fresh.net.on = false;
  assert.equal((await fresh.sync.found(n)).device, 'Phone', 'known from before, also when the cloud does not answer');
  fresh.net.on = true;
  assert.equal((await fresh.sync.beforePlay(n)).note, 'resumed');
  assert.equal(fresh.content(n), 'x');
});

test('the save is only in the cloud and the cloud does not answer: never a new game by surprise', async () => {
  const phone = await device('slow', 'Phone');
  const p = phone.install('Opalo', '2.11');
  phone.write(p, 'gym 3');
  assert.equal(await phone.sync.send(p), 'sent');

  const pc = await device('slow', 'PC');
  const c = pc.install('Opalo', '2.11');
  assert.equal((await pc.sync.found(c)).device, 'Phone');
  pc.net.on = false;
  const answer = await pc.sync.beforePlay(c);
  assert.equal(answer.kind, 'away');
  assert.equal(answer.cloud.device, 'Phone');
  assert.equal(pc.content(c), undefined);
  // The list arrives, the file does not.
  pc.net.on = true;
  const get = pc.api.get;
  pc.api.get = async () => {
    pc.net.on = false;
    return get.call(pc.api, 'x');
  };
  assert.equal((await pc.sync.beforePlay(c)).kind, 'away');
  pc.api.get = get;
  pc.net.on = true;
  // Tried again: it goes on from there.
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  assert.equal(pc.content(c), 'gym 3');

  // Whoever starts over without network plays, in a place of its own.
  const other = await device('slow', 'Tablet');
  const o = other.install('Opalo', '2.11');
  await other.sync.found(o);
  other.net.on = false;
  await other.sync.startOver(o);
  assert.deepEqual(await other.sync.beforePlay(o), { kind: 'go', note: 'offline' });
});

// ---------- playthroughs ----------

/** A Ruby integer as Marshal writes it. */
function int(n) {
  if (n === 0) return Buffer.from([0]);
  if (n < 123) return Buffer.from([n + 5]);
  const b = [];
  for (; n; n = Math.floor(n / 256)) b.push(n % 256);
  return Buffer.from([b.length, ...b]);
}
const sym = (s) => Buffer.concat([Buffer.from(':'), int(s.length), Buffer.from(s)]);
const str = (s) => Buffer.concat([Buffer.from('"'), int(s.length), Buffer.from(s)]);
const num = (n) => {
  if (n < 2 ** 30) return Buffer.concat([Buffer.from('i'), int(n)]);
  const b = Buffer.alloc(4);
  b.writeUInt32LE(n);
  return Buffer.concat([Buffer.from('l+'), int(2), b]);
};
const obj = (name, vars) =>
  Buffer.concat([Buffer.from('o'), sym(name), int(vars.length), ...vars.flatMap(([k, v]) => [sym(k), v])]);
/** The save of a player: old Essentials (several dumps) or new (one hash). */
function rpg(id, text, modern = false) {
  const me = obj(modern ? 'Player' : 'PokeBattle_Trainer', [
    ['@name', str(text)],
    ['@id', num(id)],
    ['@party', Buffer.from('[\0')],
  ]);
  const body = modern ? Buffer.concat([Buffer.from('{'), int(2), sym('version'), str('21'), sym('player'), me]) : me;
  return Buffer.concat([Buffer.from([4, 8]), body, Buffer.from([4, 8]), num(7)]).toString('latin1');
}
const b64 = (s) => Buffer.from(s, 'latin1').toString('base64');

test('the playthrough is read from the save', () => {
  for (const id of [5, 255, 65_535, 2 ** 29, 2 ** 31 + 9, 4_294_967_295])
    for (const modern of [false, true])
      assert.equal(matchOf('Game.rxdata', b64(rpg(id, 'RED', modern))), id.toString(16));
  assert.equal(matchOf('Game.rxdata', b64('plays 1')), null);
  assert.equal(matchOf('Game.rxdata', b64(rpg(5, 'RED').slice(0, 20))), null);
  assert.equal(matchOf('Game.rxdata', ''), null);
});

test('OneShot: the number that Retrodex writes after the game, and the end of the story', () => {
  const dump = (...values) => values.map((v) => Buffer.concat([Buffer.from([4, 8]), v]).toString('latin1')).join('');
  const game = [num(1200), obj('Game_System', [['@save_count', num(3)]]), obj('Game_Oneshot', [['@player_name', str('Player')]])];
  // A save without the number: cannot tell.
  assert.equal(matchOf('save.rxdata', b64(dump(...game))), null);
  for (const id of [1, 70_000, 0xfffffffe])
    assert.equal(matchOf('save.rxdata', b64(dump(...game, obj('RetrodexOneShot::Trainer', [['@id', num(id)]])))), id.toString(16));
  // What stays when the story is over: a save like the others, not a blank one.
  const over = b64(dump(Buffer.from('0')));
  assert.equal(isBlank('save.rxdata', over), false);
  assert.equal(matchOf('save.rxdata', over), null);
});

const blank = (size) => Buffer.alloc(size, 0xff);
/** One copy of a GBA save: 14 sectors, starting from any of them. */
function sectors(b, copy, id, count, sign = 0x08012025, whole = 14) {
  for (let i = 0; i < whole; i++) {
    const at = copy * 0xe000 + i * 0x1000;
    b.fill(count & 255, at, at + 0xff4);
    const section = (i + count) % 14;
    if (section === 0) b.writeUInt32LE(id, at + 0x0a);
    b.writeUInt16LE(section, at + 0xff4);
    b.writeUInt32LE(sign, at + 0xff8);
    b.writeUInt32LE(count, at + 0xffc);
  }
  return b;
}
const gba = (id, count = 8, sign) =>
  sectors(sectors(blank(0x20000), (count - 1) % 2, id, count - 1, sign), count % 2, id, count, sign);
/** One half of a DS save of the fourth generation. */
function half(b, n, id, count, size = 0xf628, at = 0x74) {
  const from = n * 0x40000;
  b.fill(count & 255, from, from + size);
  b.writeUInt32LE(id, from + at);
  b.writeUInt32LE(count, from + size - 20);
  b.writeUInt32LE(count, from + size - 16);
  b.writeUInt32LE(size, from + size - 12);
  b.writeUInt32LE(0x20060623, from + size - 8);
  return b;
}
const ds = (id, count = 8, size, at) =>
  half(half(blank(0x80000), (count - 1) % 2, id, count - 1, size, at), count % 2, id, count, size, at);
const read = (b) => matchOf('game.sav', b.toString('base64'));
/** Black and White (0x68) or Black 2 and White 2 (0xb0). Number 0: only started, never saved. */
const ds5 = (id, count = 8, size = 0xb0) => {
  const b = Buffer.alloc(0x80000);
  b.writeUInt32LE(count, 0x100);
  const at = 0x19400;
  b.writeUInt32LE(0x0202, at);
  if (id) b.write('MMP\uffff', at + 4, 'utf16le');
  b.writeUInt32LE(id, at + 0x14);
  b.writeUInt16LE(0x1702, at + 0x1e);
  let c = 0xffff;
  for (const x of b.subarray(at, at + size)) {
    c ^= x << 8;
    for (let k = 0; k < 8; k++) c = (c & 0x8000 ? (c << 1) ^ 0x1021 : c << 1) & 0xffff;
  }
  b.writeUInt16LE(c, at + size + 2);
  return b;
};

test('the playthrough is read from the cartridges', () => {
  assert.equal(read(blank(0x20000)), null);
  // The signature of the original games and the one of a hack.
  for (const sign of [0x08012025, 0x01121999]) {
    assert.equal(read(gba(0xaaaa1111, 8, sign)), 'aaaa1111');
    // Two copies, the newest counts; one written halfway does not.
    const b = gba(0xaaaa1111, 8, sign);
    assert.equal(read(sectors(Buffer.from(b), 1, 0xbbbb2222, 9, sign)), 'bbbb2222');
    assert.equal(read(sectors(Buffer.from(b), 1, 0xbbbb2222, 9, sign, 13)), 'aaaa1111');
  }
  assert.equal(read(randomBytes(0x20000)), null);
  // DS: original sizes, the game that keeps the player elsewhere, a hack with a longer block.
  for (const [size, at] of [[0xf628], [0xc100], [0xcf2c, 0x78], [0xf7cc]]) {
    assert.equal(read(ds(0x89a86a36, 8, size, at)), '89a86a36');
    assert.equal(read(half(ds(0x89a86a36, 8, size, at), 1, 0x1234, 9, size, at)), '1234');
    // The very first save fills only the second half.
    assert.equal(read(half(blank(0x80000), 1, 0x1234, 1, size, at)), '1234');
  }
  // A hack of the game of the middle with a longer block (Leggende S-A): the number is still four bytes later,
  // and never the last letters of the name.
  for (const name of ['\u012b', '\u012b\u012c\u012d\u012e\u012f\u0130\u0131']) {
    const long = (id) => {
      const b = ds(id, 8, 0xd6c4, 0x78);
      for (const from of [0, 0x40000]) {
        b.writeUInt32LE(2, from + 0x64); // the options, just before the name
        b.write(name + '\uffff', from + 0x68, 'utf16le');
      }
      return b;
    };
    assert.equal(read(long(0x241a0785)), '241a0785');
    assert.equal(read(long(0x1234)), '1234');
  }
  // The other games with a longer block and a name: as before.
  const named = ds(0x89a86a36, 8, 0xf7cc);
  for (const from of [0, 0x40000]) named.write('\u012b\u012c\uffff', from + 0x64, 'utf16le');
  assert.equal(read(named), '89a86a36');
  assert.equal(read(randomBytes(0x80000)), null);
  assert.equal(read(Buffer.alloc(0x80000)), null);
  for (const size of [0x68, 0xb0]) {
    assert.equal(read(ds5(0x16117c68, 8, size)), '16117c68');
    assert.ok(!isBlank('game.sav', ds5(0x16117c68, 8, size).toString('base64')));
    assert.ok(isBlank('game.sav', ds5(0, 1, size).toString('base64')));
  }
  // Anything that may be a real save is not blank.
  const real = ds5(0x1111, 5);
  for (const [size, second] of [[0x68, 0x24000], [0xb0, 0x26000]]) {
    const b = ds5(0, 1, size);
    real.copy(b, second, 0, 0x24000);
    assert.ok(!isBlank('game.sav', b.toString('base64')));
  }
  const empty = ds5(0, 1);
  // Boundless Black 2: a save of 1 MB, with the second copy much further on.
  const long = Buffer.concat([empty, Buffer.alloc(0x80000)]);
  assert.ok(isBlank('game.sav', long.toString('base64')));
  real.copy(long, 0xde400, 0x19400, 0x194b4);
  assert.ok(!isBlank('game.sav', long.toString('base64')));
  // The same copy left half written: its checksum is wrong.
  long[0xde400 + 0x30] ^= 1;
  assert.ok(!isBlank('game.sav', long.toString('base64')));
  assert.ok(!isBlank('Game.rxdata', empty.toString('base64')));
  assert.ok(!isBlank('game.sav', empty.subarray(0, 0x20000).toString('base64')));
  const four = ds(0x89a86a36);
  empty.copy(four, 0x19400, 0x19400, 0x194b4);
  assert.ok(!isBlank('game.sav', four.toString('base64')));
  for (const b of [randomBytes(0x80000), gba(0xaaaa1111, 8), ds(0x89a86a36)]) assert.ok(!isBlank('game.sav', b.toString('base64')));
});

test('Black 2 only started on the PC: the save of the phone comes, without questions', async () => {
  const phone = await device('ds5', 'Phone');
  const pc = await device('ds5', 'PC');
  const p = phone.install('One', '1.0');
  const c = pc.install('One', '1.0');
  // Started and never saved: nothing to keep in the cloud.
  phone.write(p, ds5(0, 1), 'game.sav');
  await phone.sync.send(p);
  assert.equal((await phone.sync.refresh()).length, 0);
  phone.write(p, ds5(0x1111, 2), 'game.sav');
  assert.equal(await phone.sync.send(p), 'sent');
  pc.write(c, ds5(0, 1), 'game.sav');
  // An older app had already read that file, and could not tell.
  pc.memory.text = JSON.stringify({ games: {}, cloud: [], numbers: { [sha(ds5(0, 1))]: '' } });
  pc.restart();
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  assert.deepEqual(pc.content(c, 'game.sav'), ds5(0x1111, 2));
});

/** A phone with a saved playthrough and a PC that got it from the cloud. */
async function two(who, make = rpg) {
  const phone = await device(who, 'Phone');
  const pc = await device(who, 'PC');
  const p = phone.install('One', '1.0');
  const c = pc.install('One', '1.0');
  phone.write(p, make(111, 'phone 1'));
  assert.equal(await phone.sync.send(p), 'sent');
  return { phone, pc, p, c };
}

test('a new game from the menu of the game never replaces the save of the phone', async () => {
  const { phone, pc, p, c } = await two('m1');
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  await pc.sync.played(c.path, 60_000);
  for (let i = 0; i < 12; i++) {
    pc.write(c, rpg(222, `pc ${i}`));
    assert.equal(await pc.sync.send(c), 'sent');
  }
  const cloud = await phone.sync.refresh();
  assert.equal(cloud.length, 2);
  const mine = cloud.find((s) => s.device === 'Phone');
  const other = cloud.find((s) => s.device === 'PC');
  assert.equal(mine.files[0].sha, sha(Buffer.from(rpg(111, 'phone 1'))));
  assert.equal(other.playMs, 60_000);
  assert.deepEqual(await phone.sync.places([p]), { [mine.slot]: 'here', [other.slot]: 'match' });
  assert.equal(await phone.sync.state(p), 'ok');

  // The phone is asked once, and goes on with its own.
  const q = await phone.sync.beforePlay(p);
  assert.equal(q.kind, 'match');
  assert.equal(q.cloud.slot, other.slot);
  assert.equal(phone.content(p), rpg(111, 'phone 1'));
  await phone.sync.ignoreVersion(p, other.slot);
  assert.deepEqual(await phone.sync.beforePlay(p), { kind: 'go' });
  phone.write(p, rpg(111, 'phone 2'));
  assert.equal(await phone.sync.send(p), 'sent');

  // The PC goes on with its own, without questions.
  assert.deepEqual(await pc.sync.beforePlay(c), { kind: 'go' });
  assert.equal(pc.content(c), rpg(222, 'pc 11'));

  // Then it takes the phone's one, and back: nothing is lost.
  await pc.sync.takeMatch(c, mine.slot);
  assert.equal(pc.content(c), rpg(111, 'phone 2'));
  assert.deepEqual(await pc.sync.beforePlay(c), { kind: 'go' });
  pc.write(c, rpg(111, 'phone 3, on the PC'));
  assert.equal(await pc.sync.send(c), 'sent');
  assert.equal((await phone.sync.beforePlay(p)).note, 'resumed');
  assert.equal(phone.content(p), rpg(111, 'phone 3, on the PC'));
  await pc.sync.takeMatch(c, other.slot);
  assert.equal(pc.content(c), rpg(222, 'pc 11'));
  assert.equal((await pc.sync.refresh()).length, 2);
});

test('GBA and DS: a new game on one device never replaces the one of the other', async () => {
  const kinds = { gba, hack: (id, n) => gba(id, n, 0x01121999), ds, ds5, longer: (id, n) => ds(id, n, 0xf7cc) };
  for (const [kind, make] of Object.entries(kinds)) {
    const phone = await device(`c-${kind}`, 'Phone');
    const pc = await device(`c-${kind}`, 'PC');
    const p = phone.install('One', '1.0');
    const c = pc.install('One', '1.0');
    phone.write(p, make(0xaaaa1111, 8), 'game.sav');
    assert.equal(await phone.sync.send(p), 'sent');
    assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
    // Going on with the same game asks nothing.
    pc.write(c, make(0xaaaa1111, 9), 'game.sav');
    assert.equal(await pc.sync.send(c), 'sent');
    const next = await phone.sync.beforePlay(p);
    assert.equal(next.note, 'resumed');
    assert.equal(next.kept, undefined);
    // A new game does not touch the one of the phone.
    pc.write(c, make(0xbbbb2222, 10), 'game.sav');
    assert.equal(await pc.sync.send(c), 'sent');
    assert.equal((await phone.sync.beforePlay(p)).kind, 'match');
    assert.deepEqual(phone.content(p, 'game.sav'), make(0xaaaa1111, 9));
    assert.equal((await phone.sync.refresh()).length, 2);
  }
});

test('a save copied by an app that could not read the player yet', async () => {
  const phone = await device('older', 'Phone');
  const p = phone.install('One', '1.0');
  phone.write(p, gba(0xaaaa1111, 8), 'game.sav');
  assert.equal(await phone.sync.send(p), 'sent');
  // What the older app had written down, here and in the cloud.
  const strip = (l) => l.map((e) => ({ ...e, files: e.files.map(({ match: _, ...f }) => f) }));
  const list = phone.api.list.bind(phone.api);
  phone.api.list = async (...a) => strip(await list(...a));
  const m = JSON.parse(phone.memory.text);
  m.games[p.path].base.matches = [];
  delete m.numbers;
  phone.memory.text = JSON.stringify({ ...m, cloud: strip(m.cloud), matches: { [sha(gba(0xaaaa1111, 8))]: '' } });
  phone.restart();
  assert.deepEqual(await phone.sync.beforePlay(p), { kind: 'go' });
  phone.write(p, gba(0xbbbb2222, 9), 'game.sav');
  assert.equal(await phone.sync.send(p), 'sent');
  assert.equal((await phone.sync.refresh()).length, 2);
});

test('another playthrough in the same place of the cloud: asked, not replaced', async () => {
  const { phone, pc, p, c } = await two('hole');
  await pc.sync.beforePlay(c);
  // A device that does not know which playthrough it had.
  const m = JSON.parse(pc.memory.text);
  m.games[c.path].base.matches = [];
  pc.memory.text = JSON.stringify(m);
  pc.restart();
  pc.write(c, rpg(222, 'pc'));
  assert.equal(await pc.sync.send(c), 'sent');
  assert.equal((await phone.sync.beforePlay(p)).kind, 'pick');
  assert.equal(phone.content(p), rpg(111, 'phone 1'));
  await phone.sync.keepLocal(p);
  assert.equal((await phone.sync.refresh())[0].files[0].sha, sha(rpg(111, 'phone 1')));
  assert.equal((await pc.sync.beforePlay(c)).kind, 'pick');
  await pc.sync.takeCloud(c);
  assert.equal(pc.content(c), rpg(111, 'phone 1'));
  assert.deepEqual(await pc.sync.beforePlay(c), { kind: 'go' });
});

test('start over: the new game has its own place', async () => {
  for (const [who, make] of [
    ['m2', rpg],
    ['m3', (id, text) => text],
  ]) {
    const { phone, pc, p, c } = await two(who, make);
    assert.ok(await pc.sync.found(c));
    await pc.sync.startOver(c);
    assert.equal(await pc.sync.state(c), 'none');
    assert.deepEqual(await pc.sync.beforePlay(c), { kind: 'go' });
    assert.equal(pc.content(c), undefined);
    for (let i = 0; i < 8; i++) {
      pc.write(c, make(222, `pc ${i}`));
      assert.equal(await pc.sync.send(c), 'sent');
      assert.deepEqual(await pc.sync.beforePlay(c), { kind: 'go' });
    }
    assert.equal((await phone.sync.refresh()).length, 2);
    const q = await phone.sync.beforePlay(p);
    assert.equal(q.kind, 'match');
    assert.equal(phone.content(p), make(111, 'phone 1'));
    await phone.sync.takeMatch(p, q.cloud.slot);
    assert.equal(phone.content(p), make(222, 'pc 7'));
    assert.deepEqual(await phone.sync.beforePlay(p), { kind: 'go' });
    assert.equal((await phone.sync.refresh()).length, 2);
  }
});

test('two devices that started different games before the account', async () => {
  const phone = await device('m4', 'Phone');
  const pc = await device('m4', 'PC');
  const p = phone.install('One', '1.0');
  const c = pc.install('One', '1.0');
  pc.write(c, rpg(222, 'pc'));
  phone.write(p, rpg(111, 'phone'));
  assert.deepEqual(await pc.sync.sendAll([c]), ['sent']);
  assert.deepEqual(await phone.sync.sendAll([p]), ['sent']);
  assert.equal((await pc.sync.refresh()).length, 2);
  assert.equal((await pc.sync.beforePlay(c)).kind, 'match');
});

test('more slots in one game travel together', async () => {
  const { phone, pc, p, c } = await two('m5');
  await pc.sync.beforePlay(c);
  // A second playthrough in another slot of the game: nothing is replaced.
  pc.write(c, rpg(222, 'pc'), 'Game_B.rxdata');
  assert.equal(await pc.sync.send(c), 'sent');
  assert.equal((await phone.sync.beforePlay(p)).note, 'resumed');
  assert.equal(phone.content(p), rpg(111, 'phone 1'));
  assert.equal(phone.content(p, 'Game_B.rxdata'), rpg(222, 'pc'));
  assert.equal((await phone.sync.known()).length, 1);
  // The phone's own slot is overwritten on the PC: the old set stays.
  pc.write(c, rpg(333, 'pc again'));
  assert.equal(await pc.sync.send(c), 'sent');
  assert.equal((await phone.sync.refresh()).length, 2);
  assert.equal((await phone.sync.beforePlay(p)).kind, 'match');
  assert.equal(phone.content(p), rpg(111, 'phone 1'));
});

test('saves that say nothing: the last one of each device stays among the versions', async () => {
  const { phone, pc, p, c } = await two('m6', (id, text) => text);
  await pc.sync.beforePlay(c);
  for (let i = 0; i < 9; i++) {
    pc.write(c, `pc ${i}`);
    assert.equal(await pc.sync.send(c), 'sent');
  }
  const { slot } = await pc.sync.slotOf(c);
  const versions = await phone.sync.versions(slot);
  assert.equal(versions.length, 6);
  const old = versions.find((v) => v.device === 'Phone');
  assert.equal(old.files[0].sha, sha('phone 1'));
  // And the player is told that the save of this device was put aside.
  const next = await phone.sync.beforePlay(p);
  assert.equal(next.note, 'resumed');
  assert.equal(next.kept, true);
  await phone.sync.restore(slot, old.rev);
  assert.equal((await phone.sync.beforePlay(p)).note, 'resumed');
  assert.equal(phone.content(p), 'phone 1');
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  assert.equal(pc.content(c), 'phone 1');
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

test('the cloud has a later save and it does not arrive: never an older game without saying it', async () => {
  const phone = await device('behind', 'Phone');
  const p = phone.install('Opalo', '2.11');
  phone.write(p, 'gym 3');
  assert.equal(await phone.sync.send(p), 'sent');
  const pc = await device('behind', 'PC');
  const c = pc.install('Opalo', '2.11');
  assert.equal((await pc.sync.beforePlay(c)).note, 'resumed');
  phone.write(p, 'gym 4');
  assert.equal(await phone.sync.send(p), 'sent');

  // The list arrives, the file does not.
  const get = pc.api.get;
  pc.api.get = async () => {
    pc.net.on = false;
    return get.call(pc.api, 'x');
  };
  const answer = await pc.sync.beforePlay(c);
  assert.equal(answer.kind, 'behind');
  assert.equal(answer.note, 'offline');
  assert.equal(answer.cloud.device, 'Phone');
  assert.equal(pc.content(c), 'gym 3');
  // Known from before, also with no network at all.
  assert.equal((await pc.sync.beforePlay(c)).kind, 'behind');

  // Plays anyway: later both are there, and the player chooses.
  pc.write(c, 'gym 3, more');
  assert.equal((await pc.sync.beforePlay(c)).note, 'offline');
  pc.api.get = get;
  pc.net.on = true;
  assert.equal((await pc.sync.beforePlay(c)).kind, 'pick');
  assert.equal(pc.content(c), 'gym 3, more');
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

test('the game saves again while its save is being sent: the new one goes, without an error', async () => {
  const d = await device('again', 'Phone');
  const game = d.install('Again', '1');
  d.write(game, 'first');
  // The game writes right after the cloud has been told what is coming.
  const commit = d.api.commit.bind(d.api);
  let writes = 0;
  let last = 2;
  d.api.commit = async (...args) => {
    const r = await commit(...args);
    if (!r.ok && writes < last) d.write(game, `later ${++writes}`);
    return r;
  };
  assert.equal(await d.sync.send(game), 'sent');
  assert.equal(writes, 2);
  assert.deepEqual(d.errors, []);
  assert.equal(d.content(game), 'later 2');
  assert.equal((await d.sync.refresh())[0].files[0].sha, sha('later 2'));

  // A file that never stops changing is said, and what was in the cloud stays.
  d.write(game, 'more');
  last = Infinity;
  assert.equal(await d.sync.send(game), 'failed');
  assert.equal(d.errors.length, 1);
  assert.equal((await d.sync.refresh())[0].files[0].sha, sha('later 2'));
});

test('two hacks of the same ROM are two games, two versions of one hack are not', async () => {
  const phone = await device('hacks', 'Phone');
  const rom = {
    system: 'gba',
    iniTitle: null,
    romCode: 'BPRE',
    romTitle: 'POKEMON FIRE',
    source: 'Pokemon Fire Red (U).gba',
  };
  const unbound = phone.install('Unbound 2.1', '2.1', { ...rom, patchName: 'Pokemon Unbound 2.1.ups' });
  phone.write(unbound, 'unbound', 'game.sav');
  await phone.sync.send(unbound);
  const plain = phone.install('Fire Red', '1.0', rom);
  assert.deepEqual(await phone.sync.beforePlay(plain), { kind: 'go' });
  assert.deepEqual(await phone.sync.places([plain]), {});
  const newer = phone.install('Pokemon Unbound 2.2', '2.2', { ...rom, patchName: 'Unbound v2.2.bps' });
  assert.equal((await phone.sync.beforePlay(newer)).kind, 'version');
  assert.equal(related({ fp: 'x', system: 'nds', romCode: 'IPKE' }, 'originhg', 'Pokémon Origin HeartGold'), true);
  assert.equal(related({ fp: 'x', system: 'gba', romCode: 'BPRE' }, 'ポケモン', 'Unbound'), true);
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
  // Two games without a title are two games; a later version is the same one.
  const untitled = (source) => gameKey({ fp: 'x', system: 'rgss', iniTitle: 'Untitled', source }, 'Untitled');
  assert.equal(untitled('OneShot The Pancake Episode v1-26-12-10-00.zip'), 'oneshotthepancakeepisode');
  assert.equal(untitled('OneShot The Pancake Episode v1-27-01-02-00.zip'), 'oneshotthepancakeepisode');
  assert.notEqual(untitled('Another.zip'), untitled('OneShot.zip'));
  assert.equal(untitled(null), 'untitled');
  assert.equal(
    gameKey({ fp: 'x', system: 'gba', romCode: 'BPRE', romTitle: 'POKEMON FIRE' }, 'Unbound'),
    'bprepokemonfire',
  );
  const label = (source, patchLanguage) => versionLabel({ fp: 'x', system: 'rgss', source, patchLanguage });
  assert.equal(label('Pokemon Opalo V2.11.zip', 'ITA'), '2.11 · ITA');
  assert.equal(label('Xenoverse-public-1.5.5.zip'), '1.5.5');
  assert.equal(label('ReUnion_ITA.zip'), '');
  assert.equal(label('Pokemon Reborn 19.5.zip'), '19.5');
});

test('the cloud refuses the copy of the save that is here: it is not replaced', async () => {
  const phone = await device('refuse', 'Phone');
  const pc = await device('refuse', 'PC');
  const p = phone.install('Opalo', '2.11');
  const c = pc.install('Opalo', '2.11');
  phone.write(p, 'phone');
  await phone.sync.send(p);
  pc.write(c, 'pc');
  assert.equal((await pc.sync.beforePlay(c)).kind, 'pick');
  const commit = pc.api.commit.bind(pc.api);
  pc.api.commit = async () => ({ ok: false, conflict: null });
  await assert.rejects(pc.sync.takeCloud(c));
  assert.equal(pc.content(c), 'pc');
  pc.api.commit = async () => {
    throw new Error('full');
  };
  await assert.rejects(pc.sync.takeCloud(c));
  assert.equal(pc.content(c), 'pc');
  assert.equal(await pc.sync.send(c), 'failed');
  assert.equal(pc.errors.length, 1);
  pc.api.commit = commit;
  await pc.sync.takeCloud(c);
  assert.equal(pc.content(c), 'phone');
});

test('opening the save of another version keeps the one that is here, also when both went on', async () => {
  const phone = await device('both', 'Phone');
  const pc = await device('both', 'PC');
  const old = phone.install('Opalo old', '2.10', { iniTitle: 'Opalo' });
  const p = phone.install('Opalo', '2.11');
  const c = pc.install('Opalo', '2.11');
  phone.write(p, 'phone, new version');
  await phone.sync.send(p);
  phone.write(old, 'old version');
  await phone.sync.send(old);
  pc.write(c, 'pc, never sent');
  const slot = (await pc.sync.refresh()).find((x) => x.fp === 'Opalo old-2.10').slot;
  await pc.sync.takeVersion(c, slot);
  assert.equal(pc.content(c), 'old version');
  const mine = (await pc.sync.slotOf(c)).slot;
  const shas = (await pc.sync.versions(mine)).flatMap((v) => v.files.map((f) => f.sha));
  assert.ok(shas.includes(sha('pc, never sent')) && shas.includes(sha('phone, new version')));
});

test('hundreds of random moves on a bad network: the last save of every device is never lost', async () => {
  const names = ['Phone', 'PC', 'Tablet'];
  for (let round = 0; round < 6; round++) {
    const all = [];
    for (const n of names) {
      const d = await device('chaos' + round, n);
      all.push({ d, game: d.install('Opalo', '2.11'), last: null, wrong: (random() - 0.5) * 4 * 86_400_000 });
    }
    const someone = () => all[Math.floor(random() * all.length)];
    const everywhere = async () => {
      const kept = new Set(
        all
          .map(({ d, game }) => d.content(game))
          .filter(Boolean)
          .map(sha),
      );
      const reader = all[0].d;
      const weak = reader.net.weak;
      reader.net.weak = 0;
      for (const slot of await reader.api.list()) {
        for (const f of slot.files) kept.add(f.sha);
        for (const v of await reader.api.versions(slot.slot)) for (const f of v.files) kept.add(f.sha);
      }
      reader.net.weak = weak;
      return kept;
    };
    const check = async (step) => {
      const kept = await everywhere();
      for (const x of all) if (x.last) assert.ok(kept.has(sha(x.last)), `round ${round}, step ${step}: lost the save of ${x.d.name}`);
    };
    for (let step = 0; step < 70; step++) {
      const me = someone();
      const { d, game } = me;
      d.net.weak = random() < 0.5 ? 0.35 : 0;
      const move = random();
      if (move < 0.15) d.restart();
      if (move < 0.6) {
        // Plays: the answer to each question is any of the buttons.
        const a = await d.sync.beforePlay(game);
        const any = random();
        try {
          if (a.kind === 'pick') await (any < 0.5 ? d.sync.keepLocal(game) : d.sync.takeCloud(game));
          else if (a.kind === 'match')
            await (any < 0.5 ? d.sync.ignoreVersion(game, a.cloud.slot) : d.sync.takeMatch(game, a.cloud.slot));
          else if (a.kind === 'away') continue;
        } catch {
          continue; // "It did not work, try again": the game does not open.
        }
        await check(step);
        const text = d.content(game);
        // Goes on with the save that is here, or starts a new game over it.
        const id = text && random() < 0.85 ? Number(/id(\d+)/.exec(text)[1]) : 1 + Math.floor(random() * 110);
        me.last = rpg(id, `id${id} step ${step} ${d.name}`);
        d.write(game, me.last);
        // The clock of each device is wrong in its own way.
        d.games.get(game.path).files['Game.rxdata'].mtime += me.wrong;
        if (random() < 0.7) await d.sync.send(game);
      } else if (move < 0.8) await d.sync.sendAll([game]).catch(() => {});
      else {
        const slot = (await d.sync.known())[0];
        const v = slot && (await d.sync.versions(slot.slot).catch(() => []))[0];
        if (v) await d.sync.restore(slot.slot, v.rev).catch(() => {});
      }
      await check(step);
    }
  }
});
