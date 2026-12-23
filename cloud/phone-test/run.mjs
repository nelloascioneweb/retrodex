/**
 * The Android app with the real server code, on an emulator: a player who
 * never signed in plays, signs in, copies the saves; then a "second phone"
 * (the app's data erased) finds the save and goes on from there.
 * The game has MIDI music and no sound bank: the app must fetch the spare one.
 *   node cloud/phone-test/run.mjs app.apk bank.sf2
 * The app must be built with EXPO_PUBLIC_CLOUD_URL=http://10.0.2.2:8799 and
 * EXPO_PUBLIC_SOUND_URL=http://10.0.2.2:8798/bank.sf2
 * (.github/workflows/cloud-android.yml). The login is the test one: no account.
 */
import { execFileSync } from 'node:child_process';
import { createReadStream, mkdirSync, mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../..', import.meta.url));
const { Miniflare } = createRequire(join(root, 'cloud/server/package.json'))('miniflare');
const { scripts, zip } = await import('../../desktop/test/zip.mjs');
const APP = 'io.github.nelloascioneweb.retrodex';
const pictures = join(root, 'cloud/phone-test/pictures');
mkdirSync(pictures, { recursive: true });
const en = JSON.parse(readFileSync(join(root, 'src/i18n/locales/en.json'), 'utf8'));
const tmp = mkdtempSync(join(tmpdir(), 'retrodex-phone-'));

const adb = (...args) => execFileSync('adb', args, { encoding: 'utf8', maxBuffer: 1 << 26 });
const sh = (command) => adb('shell', command);
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
let shots = 0;
function shot(name) {
  const png = execFileSync('adb', ['exec-out', 'screencap', '-p'], { maxBuffer: 1 << 26 });
  const file = join(pictures, `${String(++shots).padStart(2, '0')}-${name}`);
  writeFileSync(file + '.png', png);
  // Also in the log: small, for whoever cannot open the artifacts.
  if (process.env.CI) {
    const jpg = execFileSync('convert', ['-', '-resize', '360x', '-quality', '55', 'jpg:-'], { input: png, maxBuffer: 1 << 26 });
    console.log(`picture ${String(shots).padStart(2, '0')}-${name}: ${jpg.toString('base64')}`);
  }
}

/** What is on the screen: [text, x, y] of every node, top to bottom. */
function screen() {
  let xml = '';
  try {
    sh('uiautomator dump /sdcard/ui.xml');
    xml = sh('cat /sdcard/ui.xml');
  } catch {
    return [];
  }
  const plain = (s) => s.replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(n)).replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
  return [...xml.matchAll(/<node [^>]*>/g)].flatMap(([n]) => {
    const at = (k) => plain(new RegExp(` ${k}="([^"]*)"`).exec(n)?.[1] ?? '');
    const b = /\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]/.exec(at('bounds'))?.slice(1).map(Number);
    if (!b || b[2] <= b[0] || b[3] <= b[1]) return [];
    return [at('text'), at('content-desc')].filter(Boolean).map((t) => [t.trim(), (b[0] + b[2]) / 2, (b[1] + b[3]) / 2]);
  });
}
const has = (t, what) => (typeof what === 'string' ? t.toLowerCase() === what.toLowerCase() : what.test(t));
async function find(what, seconds = 40) {
  for (const end = Date.now() + seconds * 1000; ; ) {
    const seen = screen();
    const hit = seen.findLast(([t]) => has(t, what));
    if (hit) return hit;
    if (seen.some(([t]) => /isn.t responding/.test(t))) {
      const w = seen.find(([t]) => t === 'Wait');
      if (w) sh(`input tap ${w[1]} ${w[2]}`);
    }
    if (Date.now() > end) throw new Error(`Not on the screen: ${what}. There is: ${seen.map(([t]) => t).join(' | ')}`);
    await wait(700);
  }
}
async function tap(what, seconds) {
  const [t, x, y] = await find(what, seconds);
  console.log('tap', t.slice(0, 60));
  sh(`input tap ${Math.round(x)} ${Math.round(y)}`);
  await wait(900);
}
/** Taps until the next screen comes: right after a rotation a tap can get lost. */
async function go(what, next) {
  for (let i = 0; ; i++) {
    await tap(what);
    try {
      return await find(next, 12);
    } catch (e) {
      if (i === 3) throw e;
    }
  }
}
const FILES = `/data/data/${APP}/files`;
const save = () => sh(`cat "${FILES}/saves/Phone Test/Game.rxdata" 2>/dev/null || true`).trim();
/** The spare sound bank is there, whole, and the engine was told where. */
async function soundReady(seconds = 120) {
  const file = `${FILES}/soundfont/GeneralUser-GS-2.0.3.sf2`;
  for (const end = Date.now() + seconds * 1000; ; await wait(1000)) {
    const size = Number(sh(`stat -c %s ${file} 2>/dev/null || true`));
    if (size === statSync(bank).size) break;
    if (Date.now() > end) throw new Error(`No sound bank (asked ${asked} times): ${sh(`ls -la ${FILES}/soundfont 2>&1 || true`)}`);
  }
  const conf = JSON.parse(sh(`cat "${FILES}/saves/Phone Test/mkxp.json"`));
  if (!conf.midiSoundFont?.endsWith('/files/soundfont/GeneralUser-GS-2.0.3.sf2')) throw new Error('Not set: ' + JSON.stringify(conf));
  if (asked !== 1) throw new Error(`Bank asked ${asked} times`);
  console.log('sound bank:', conf.midiSoundFont);
}
async function saved(text, seconds = 90) {
  for (const end = Date.now() + seconds * 1000; save() !== text; await wait(1000))
    if (Date.now() > end) throw new Error(`The save says "${save()}", not "${text}"`);
  console.log('save:', text);
}

const server = new Miniflare({
  host: '0.0.0.0',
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
const bank = process.argv[3];
let asked = 0;
const sounds = createServer((_q, res) => {
  asked++;
  res.writeHead(200, { 'Content-Length': statSync(bank).size });
  createReadStream(bank).pipe(res);
}).listen(8798, '0.0.0.0');
/** One note, held for a while. */
const MIDI = Buffer.from('4d546864000000060000000100604d54726b0000001000c00000903c648300803c0000ff2f00', 'hex');

const PLAY = /^\W*(play|continue)\W*$/i;
async function addGame() {
  await go(en.tabs.add, en.add.choose);
  // The first of the two boxes: the game, not the patch.
  await find(en.add.choose);
  const [, x, y] = screen().find(([t]) => has(t, en.add.choose));
  sh(`input tap ${Math.round(x)} ${Math.round(y)}`);
  // Android's own file window: open the Downloads folder.
  await find(/Show roots|Phone Test\.zip/i);
  if (!screen().some(([t]) => /^Phone Test\.zip/.test(t))) {
    await tap('Show roots');
    await tap('Downloads');
  }
  await tap(/^Phone Test\.zip/);
  shot('file-chosen');
  await tap(en.add.import);
}
const ACCOUNT = new RegExp(`^${en.cloud.notConnected}\\W*$`, 'i');
async function signIn() {
  await wait(2000);
  await go(en.tabs.settings, ACCOUNT);
  await go(ACCOUNT, /^(sign in with )?Test$/i);
  shot('sign-in');
  await tap(/^(sign in with )?Test$/i);
  // The browser's page (a real one would be Google's or Apple's) goes back to
  // the app by itself, or with its button.
  for (const end = Date.now() + 60_000; Date.now() < end; await wait(700)) {
    const seen = screen();
    if (seen.some(([t]) => /Copy your saves|✓ Signed in/.test(t))) return;
    const next = seen.find(([t]) => /^(back to retrodex|continue|open|use without an account|accept & continue|no thanks|got it)$/i.test(t));
    if (!next) continue;
    shot('browser');
    console.log('browser:', next[0]);
    sh(`input tap ${Math.round(next[1])} ${Math.round(next[2])}`);
  }
  throw new Error('The browser did not come back to the app');
}
async function play() {
  await wait(1000);
  if (screen().some(([t]) => /^\W*back$/i.test(t))) await go(/^\W*back$/i, en.tabs.library);
  await go(en.tabs.library, PLAY);
  await tap(PLAY);
}

/** A game new to this phone opens on the page of its controls: a tap goes on. */
async function pastControls() {
  const [w, h] = /(\d+)x(\d+)/.exec(sh('wm size')).slice(1).map(Number);
  let opened = false;
  for (const end = Date.now() + 120_000; Date.now() < end; ) {
    await wait(5000);
    const running = !!sh(`pidof ${APP}:engine || true`).trim();
    if (!running && opened) return;
    if (!running) continue;
    if (!opened) {
      opened = true;
      await wait(3000);
      shot('controls');
    }
    // The middle of the picture (landscape), away from the buttons.
    sh(`input swipe ${Math.round(h / 2)} ${Math.round(w / 2)} ${Math.round(h / 2)} ${Math.round(w / 2)} 200`);
  }
}

let failed;
try {
  const zipFile = zip(join(tmp, 'Phone Test.zip'), [
    ['Phone Test/Game.ini', '[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Phone Test\r\n'],
    ['Phone Test/Data/Scripts.rxdata', scripts(readFileSync(new URL('./game.rb', import.meta.url), 'utf8'))],
    ['Phone Test/Audio/BGM/Town.mid', MIDI],
    ['Phone Test/Graphics/Titles/title.png', readFileSync(join(root, 'desktop/build/icon.png'))],
  ]);
  console.log('processors', sh('getprop ro.product.cpu.abilist').trim());
  try { adb('root'); } catch {}
  adb('wait-for-device');
  sh('settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 0');
  // A machine this slow makes Android complain about its own programs.
  sh('settings put global hide_error_dialogs 1; settings put secure immersive_mode_confirmations confirmed');
  await wait(20_000);
  // Chrome without its welcome pages.
  sh(`echo "chrome --disable-fre --no-default-browser-check --no-first-run" > /data/local/tmp/chrome-command-line; am set-debug-app --persistent com.android.chrome`);
  adb('push', zipFile, '/sdcard/Download/Phone Test.zip');
  adb('install', '-r', '--abi', 'arm64-v8a', process.argv[2]);

  console.log('--- network', sh('ip addr; ip route show table all | head -20; curl -sv -m 5 http://10.0.2.2:8798/bank.sf2 -o /dev/null 2>&1 | tail -15; dumpsys connectivity | grep -i "NetworkAgentInfo" | head -5'));
  asked = 0;
  console.log('--- first phone, before the account');
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await tap(en.guide.skip, 90);
  await addGame();
  await find(PLAY, 90);
  shot('library');
  await play();
  await pastControls();
  await saved('plays 1');
  await find(PLAY, 60);
  await soundReady();

  console.log('--- sign-in');
  await signIn();
  await tap(en.cloud.firstYes, 60);
  await find(en.cloud.doneTitle, 60);
  shot('copied');
  await tap(en.cloud.toLibrary);
  await play();
  await saved('plays 2');
  await find(/^(In the cloud|✓.*cloud.*)$/i, 60);
  shot('in-the-cloud');

  console.log('--- second phone');
  sh(`pm clear ${APP}`);
  // Android still closes the old app for a moment, and would close the new one too.
  await wait(8000);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  // Signed in first: as soon as the game is added, its save is offered.
  await tap(en.guide.skip, 90);
  await signIn();
  shot('second-signed-in');
  await go(/^\W*back$/i, en.tabs.library);
  await addGame();
  await find(en.cloud.foundResume, 90);
  shot('found');
  await tap(en.cloud.foundResume);
  const controls = pastControls();
  // On a machine this slow the save may not arrive in time: the app says so
  // and the player tries again. It must never start a new game instead.
  for (const end = Date.now() + 90_000; save() !== 'plays 3' && Date.now() < end; await wait(1000)) {
    if (save() === 'plays 1') throw new Error('A new game instead of the save of the cloud');
    if (!save() && screen().some(([t]) => t === en.cloud.foundFailed)) {
      console.log('the cloud was slow: trying again');
      shot('found-failed');
      await tap(en.cloud.foundResume);
    }
  }
  await controls;
  await saved('plays 3');
  await find(PLAY, 60);
  shot('end');
  console.log('The phone app works with the cloud.');
} catch (e) {
  failed = e;
  console.log(String(e.stack ?? e));
  try { shot('failed'); } catch {}
  // Where an app that does not answer is waiting.
  const pid = sh(`pidof ${APP} || true`).trim().split(' ')[0];
  if (pid) console.log(sh(`debuggerd -b ${pid} | grep -A12 -E 'sysTid=${pid}$|mqt|main' | head -120; logcat -d --pid=${pid} | tail -80`));
  console.log(sh(`find ${FILES}/saves ${FILES}/games | head -40`));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /ReactNativeJS|mkxp    :|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-150).join('\n'));
}
sounds.close();
await server.dispose();
process.exit(failed ? 1 : 0);
