// What the app does with the player's answers (src/cloud/cloud.ts), with the
// phone and the cloud made of plain objects.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { test } from 'node:test';
import { build } from 'esbuild';

const root = fileURLToPath(new URL('../../../src/', import.meta.url));
const sha = (d) => createHash('sha256').update(d).digest('hex');
const base64 = (d) => Buffer.from(d).toString('base64');

const { outputFiles } = await build({
  entryPoints: [root + 'cloud/cloud.ts'],
  bundle: true,
  format: 'cjs',
  platform: 'node',
  write: false,
  logLevel: 'error',
  plugins: [
    {
      name: 'phone',
      setup(b) {
        // Everything outside src/cloud is given by the test.
        b.onResolve({ filter: /.*/ }, (a) =>
          a.kind === 'entry-point' || (/^\.\//.test(a.path) && !/\/(config|login|secrets)$/.test(a.path))
            ? undefined
            : { path: a.path, external: true },
        );
      },
    },
  ],
});

/** The app on a phone with one game, and a cloud that has a save of another version of it. */
async function app(account = { token: 'x', provider: 'dev', email: null }) {
  const cloudSave = 'the game played in English';
  const save = {
    slot: 'fireash~english', game: 'fireash', title: 'Fire Ash', fp: 'english', label: '', system: 'rgss',
    rev: 1, old: 0, savedAt: 1_800_000_000_000, device: 'Phone', platform: 'android', playMs: 0,
    files: [{ name: 'Game.rxdata', size: cloudSave.length, sha: sha(cloudSave) }],
  };
  const game = { path: '/games/ita', title: 'Fire Ash' };
  const phone = { files: {}, saves: [save], commits: [], started: [], replaced: 0, slowDisk: 0, list: null };
  /** The save travels until the test lets it arrive. */
  const travel = new Promise((r) => (phone.arrive = r));
  const store = new Map();
  const native = {
    gameInfo: async () => ({ fp: 'italian', system: 'rgss', iniTitle: 'Fire Ash' }),
    listSaves: async () => {
      if (phone.slowDisk) await new Promise((r) => setTimeout(r, phone.slowDisk));
      return Object.entries(phone.files).map(([name, d]) => ({ name, size: d.length, mtime: 1, sha: sha(d) }));
    },
    readSave: async (_, name) => base64(phone.files[name]),
    replaceSaves: async (_, files) => {
      phone.replaced++;
      phone.files = Object.fromEntries(files.map((f) => [f.name, Buffer.from(f.data, 'base64').toString()]));
    },
    watchSaves() {},
  };
  const t = (key) => key;
  const given = {
    '@react-native-async-storage/async-storage': {
      __esModule: true,
      default: { getItem: async (k) => store.get(k) ?? null, setItem: async (k, v) => void store.set(k, v) },
    },
    i18next: { __esModule: true, default: { language: 'it' }, t },
    react: {},
    'react-native': {
      AppState: { currentState: 'active', addEventListener: (_, f) => (phone.back = f, { remove() {} }) },
      Platform: { OS: 'android' },
      ToastAndroid: { show() {} },
    },
    '../../modules/retrodex-engine': { cloudNative: () => native, desktopBridge: () => null, listGames: () => [game] },
    '@/lib/alert': {},
    '@/lib/error-report': { reportError() {} },
    '@/lib/play-history': { loadPlayHistory: async () => ({}) },
    './config': { CLOUD_URL: 'https://cloud.test' },
    './login': { resumeSignIn: async () => null, signIn: async () => ({ token: 'x', provider: 'dev', email: null }) },
    './secrets': { getSecret: async () => account && JSON.stringify(account), setSecret: async () => {} },
  };
  const fetch = async (url, { method, body }) => {
    const path = new URL(url).pathname.replace('/v1/', '');
    if (path === 'status') return Response.json({ providers: ['dev'] });
    if (path === 'saves' && phone.list) return phone.list();
    if (path === 'saves') return Response.json({ saves: phone.saves });
    if (path.startsWith('blobs/')) {
      await travel;
      return new Response(base64(cloudSave));
    }
    assert.equal(method, 'POST');
    const slot = decodeURIComponent(path.slice('saves/'.length));
    phone.commits.push(slot);
    const current = { ...JSON.parse(body), slot, rev: 1, old: 0, device: 'Phone', platform: 'android' };
    phone.saves = [...phone.saves.filter((s) => s.slot !== slot), current];
    return Response.json({ current });
  };
  const module = { exports: {} };
  const node = createRequire(import.meta.url);
  // The app's global fetch and timers: the ones that repeat would keep the test alive.
  new Function('module', 'exports', 'require', 'fetch', 'setInterval', outputFiles[0].text)(
    module, module.exports, (id) => given[id] ?? node(id), fetch, () => 0,
  );
  const cloud = module.exports;
  cloud.startCloud();
  await soon();
  Object.assign(phone, { game, save });
  return { cloud, phone, game, save, cloudSave, play: () => cloud.play(game, () => !!phone.started.push({ ...phone.files })) };
}

const soon = () => new Promise((r) => setTimeout(r, 50));

test('the save of the cloud was chosen: the game never starts without it', async () => {
  const { cloud, phone, game, save, cloudSave, play } = await app();
  await play();
  const chosen = cloud.tryOtherVersion(game, save.slot);
  await soon();
  // The save is still travelling: the way out of the window is not a new game.
  cloud.closeDialog();
  await soon();
  assert.deepEqual(phone.started, []);
  phone.arrive();
  await chosen;
  // Given up: nothing was written, and the next time it is asked again.
  assert.deepEqual(phone.files, {});
  assert.deepEqual(phone.started, []);
  await play();
  await cloud.tryOtherVersion(game, save.slot);
  assert.deepEqual(phone.started, [{ 'Game.rxdata': cloudSave }]);
  // The original has its own place, which this game never writes to.
  assert.ok(phone.commits.length && phone.commits.every((slot) => slot !== save.slot));
});

test('"Play now" on a slow network never hides a save of another version', async () => {
  for (const slowDisk of [0, 500]) {
    const { cloud, phone, play } = await app();
    phone.list = () => new Promise(() => {});
    phone.slowDisk = slowDisk;
    void play();
    await new Promise((r) => setTimeout(r, 400));
    await cloud.skipCheck();
    assert.deepEqual(phone.started, []);
    // The question is on screen: "a new game" is an answer, and it is not asked twice.
    const { game, save } = phone;
    await cloud.stayWithMine(game, save.slot);
    assert.deepEqual(phone.started, [{}]);
  }
});

test('the session ended with a save in the cloud: said before a new game', async () => {
  const { phone, cloud, play } = await app();
  phone.list = async () => Response.json({ error: 'session' }, { status: 401 });
  await play();
  assert.deepEqual(phone.started, []);
  cloud.closeDialog();
  await play();
  assert.deepEqual(phone.started, [{}]);
});

test('the chosen save is no longer in the cloud: the game does not start', async () => {
  const { cloud, phone, game, save, play } = await app();
  await play();
  phone.saves = [];
  await cloud.tryOtherVersion(game, save.slot);
  assert.deepEqual(phone.started, []);
});

test('the same answer pressed twice counts once', async () => {
  const { cloud, phone, game, save, play } = await app();
  phone.arrive();
  await play();
  await Promise.all([cloud.tryOtherVersion(game, save.slot), cloud.tryOtherVersion(game, save.slot)]);
  await soon();
  assert.equal(phone.replaced, 1);
  assert.equal(phone.started.length, 1);
});

test('the first sign-in asks before copying, also when the app comes back to the front meanwhile', async () => {
  const { cloud, phone } = await app(null);
  phone.saves = [];
  phone.files = { 'Game.rxdata': 'mine' };
  // Android says that the app is back when it likes: here at every step.
  const beat = setInterval(() => phone.back('active'), 1);
  phone.slowDisk = 20;
  await cloud.startSignIn('dev');
  await soon();
  clearInterval(beat);
  assert.deepEqual(phone.commits, []);
  await cloud.copyFirst(true);
  assert.equal(phone.commits.length, 1);
});
