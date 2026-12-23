/**
 * Sign-in on the iPhone simulator against the real server code running on the
 * same Mac (test login, no account): Settings → Account → Test, the system
 * sheet that asks to open the sign-in page, the page, and back in the app.
 * Uses idb for the screen tree and the taps.
 *   node cloud/phone-test/ios-login.mjs <simulator udid>
 * The app must be built with EXPO_PUBLIC_CLOUD_URL=http://127.0.0.1:8799.
 */
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../..', import.meta.url));
const { Miniflare } = createRequire(join(root, 'cloud/server/package.json'))('miniflare');
const UDID = process.argv[2];
const APP = 'io.github.nelloascioneweb.retrodex';
const pictures = join(root, 'cloud/phone-test/pictures-ios');
mkdirSync(pictures, { recursive: true });
const en = JSON.parse(readFileSync(join(root, 'src/i18n/locales/en.json'), 'utf8'));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const idb = (...a) => execFileSync('idb', [...a, '--udid', UDID], { encoding: 'utf8', maxBuffer: 1 << 26 });
let shots = 0;
function shot(name) {
  const file = join(pictures, `${String(++shots).padStart(2, '0')}-${name}.png`);
  execFileSync('xcrun', ['simctl', 'io', UDID, 'screenshot', file]);
}

/** [label, x, y] of everything on the screen (the app, and system sheets). */
function screen() {
  let all = [];
  try {
    all = JSON.parse(idb('ui', 'describe-all', '--json'));
  } catch {
    try {
      all = idb('ui', 'describe-all', '--json').trim().split('\n').map((l) => JSON.parse(l));
    } catch {
      return [];
    }
  }
  return all.flatMap((e) => {
    const f = e.frame ?? {};
    const texts = [e.AXLabel, e.AXValue, e.title].filter((t) => typeof t === 'string' && t.trim());
    return texts.map((t) => [t.trim(), f.x + f.width / 2, f.y + f.height / 2]);
  });
}
const has = (t, what) => (typeof what === 'string' ? t.toLowerCase() === what.toLowerCase() : what.test(t));
async function find(what, seconds = 40) {
  for (const end = Date.now() + seconds * 1000; ; await wait(700)) {
    const seen = screen();
    const hit = seen.findLast(([t]) => has(t, what));
    if (hit) return hit;
    if (Date.now() > end) throw new Error(`Not on the screen: ${what}. There is: ${seen.map(([t]) => t).join(' | ')}`);
  }
}
async function tap(what, seconds) {
  const [t, x, y] = await find(what, seconds);
  console.log('tap', t.slice(0, 60));
  idb('ui', 'tap', String(Math.round(x)), String(Math.round(y)));
  await wait(1200);
}

const server = new Miniflare({
  host: '127.0.0.1',
  port: 8799,
  workers: [
    {
      name: 'cloud',
      modules: true,
      scriptPath: join(root, 'cloud/server/dist/index.js'),
      compatibilityDate: '2026-08-01',
      durableObjects: { PLAYERS: { className: 'Player', useSQLite: true } },
      bindings: { SESSION_SECRET: 'test-secret-test-secret-test-secret-1234', DEV_LOGIN: '1' },
    },
  ],
});
await server.ready;

const ACCOUNT = new RegExp(`^${en.cloud.notConnected}\\W*$`, 'i');
const DONE = /Copy your saves|✓ Signed in/;
let failed;
try {
  execFileSync('xcrun', ['simctl', 'launch', UDID, APP]);
  await wait(8000);
  shot('start');
  // First start: the guide.
  try {
    await tap(en.guide.skip, 30);
  } catch {}
  // The tab bar is one single element for the accessibility tree: the empty
  // Library has its own way in, the same sign-in.
  await tap(new RegExp('^' + en.library.signIn.replace(/[?.]/g, '\\$&') + '$', 'i'));
  shot('account');
  await tap(/^(sign in with )?Test$/i);
  // iOS asks whether the app may open the sign-in page; then the page itself
  // (a real one would be Google's or Apple's) goes back with its button.
  for (const end = Date.now() + 90_000; ; await wait(800)) {
    const seen = screen();
    if (seen.some(([t]) => DONE.test(t))) break;
    if (Date.now() > end) throw new Error('The sign-in did not come back to the app. On the screen: ' + seen.map(([t]) => t).join(' | '));
    const next = seen.find(([t]) => /^(continue|back to retrodex|open|sign in|test)$/i.test(t));
    if (!next) continue;
    shot('browser');
    console.log('browser:', next[0]);
    idb('ui', 'tap', String(Math.round(next[1])), String(Math.round(next[2])));
  }
  shot('signed-in');
  console.log('SIGN-IN OK: back in the app and signed in');
} catch (e) {
  failed = e;
  shot('failed');
  console.log(screen().map(([t]) => t).join(' | '));
} finally {
  await server.dispose();
}
if (failed) {
  console.error(failed);
  process.exit(1);
}
