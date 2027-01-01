/** The emulator, for the trials in this folder: its screen, taps and pictures. */
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const APP = 'io.github.nelloascioneweb.retrodex';
const pictures = fileURLToPath(new URL('./pictures', import.meta.url));
mkdirSync(pictures, { recursive: true });

export const adb = (...args) => execFileSync('adb', args, { encoding: 'utf8', maxBuffer: 1 << 26 });
export const sh = (command) => adb('shell', command);
export const wait = (ms) => new Promise((r) => setTimeout(r, ms));
let shots = 0;
export function shot(name) {
  const png = execFileSync('adb', ['exec-out', 'screencap', '-p'], { maxBuffer: 1 << 26 });
  const file = join(pictures, `${String(++shots).padStart(2, '0')}-${name}`);
  writeFileSync(file + '.png', png);
  // Also in the log: small, for whoever cannot open the artifacts.
  if (process.env.CI) {
    const jpg = execFileSync('convert', ['-', '-resize', process.env.PICTURE_SIZE ?? '360x', '-quality', '55', 'jpg:-'], { input: png, maxBuffer: 1 << 26 });
    console.log(`picture ${String(shots).padStart(2, '0')}-${name}: ${jpg.toString('base64')}`);
  }
}

/** Installs the app and opens it once, which makes its folders. */
export async function install(apk) {
  try { adb('root'); } catch {}
  adb('wait-for-device');
  sh('settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 0');
  sh('settings put global hide_error_dialogs 1; settings put secure immersive_mode_confirmations confirmed');
  await wait(15_000);
  adb('install', '-r', '--abi', 'arm64-v8a', apk);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await wait(20_000);
  sh(`am force-stop ${APP}`);
  await wait(2500);
}

/**
 * Android's list of what is on the screen. On a slow emulator uiautomator can
 * answer "null root node" without an error and write nothing: the file of the
 * time before is taken away first, or a tap would land where a button was.
 */
export function nodes() {
  for (let i = 0; i < 3; i++) {
    try {
      sh('rm -f /sdcard/ui.xml; uiautomator dump /sdcard/ui.xml');
      return sh('cat /sdcard/ui.xml');
    } catch {}
  }
  return '';
}
/** What is on the screen: [text, x, y] of every node, top to bottom. */
export function screen() {
  const xml = nodes();
  const plain = (s) => s.replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(n)).replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
  return [...xml.matchAll(/<node [^>]*>/g)].flatMap(([n]) => {
    const at = (k) => plain(new RegExp(` ${k}="([^"]*)"`).exec(n)?.[1] ?? '');
    const b = /\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]/.exec(at('bounds'))?.slice(1).map(Number);
    if (!b || b[2] <= b[0] || b[3] <= b[1]) return [];
    return [at('text'), at('content-desc')].filter(Boolean).map((t) => [t.trim(), (b[0] + b[2]) / 2, (b[1] + b[3]) / 2]);
  });
}
export const has = (t, what) => (typeof what === 'string' ? t.toLowerCase() === what.toLowerCase() : what.test(t));
export async function find(what, seconds = 40) {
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
export async function tap(what, seconds) {
  const [t, x, y] = await find(what, seconds);
  console.log('tap', t.slice(0, 60));
  sh(`input tap ${Math.round(x)} ${Math.round(y)}`);
  await wait(900);
}
/**
 * Past the tutorial of the first start, if it is there. A slow computer shows
 * the app late, and the tutorial after the tabs: waits for one of the two, and
 * looks once more before saying that there is no tutorial. With neither (a
 * message over them) the test goes on, and says itself what it does not find.
 */
export async function passGuide(en, seconds = 90) {
  const there = (what) => screen().some(([t]) => has(t, what));
  for (const end = Date.now() + seconds * 1000; !there(en.guide.skip); await wait(1000)) {
    if (Date.now() > end) return;
    if (!there(en.tabs.add)) continue;
    await wait(4000);
    if (!there(en.guide.skip)) return;
    break;
  }
  await tap(en.guide.skip);
  await tap(en.guide.ok);
}
/** Taps until the next screen comes: right after a rotation a tap can get lost. */
export async function go(what, next) {
  for (let i = 0; ; i++) {
    await tap(what);
    try {
      return await find(next, 12);
    } catch (e) {
      if (i === 3) throw e;
    }
  }
}

/**
 * GitHub's emulator draws with the processor: the first picture of the message
 * alone has taken 5 seconds there, the time after which Android calls an app
 * stuck and, with its own dialogs hidden (above), ends it. Android's own
 * setting for slow devices gives it four times as long. It is read when Android
 * starts, so Android starts again.
 */
export async function slowDevice() {
  try { adb('root'); } catch {}
  adb('wait-for-device');
  sh('setprop ro.hw_timeout_multiplier 4; setprop sys.boot_completed 0; stop; start');
  for (const end = Date.now() + 180_000; sh('getprop sys.boot_completed').trim() !== '1'; ) {
    if (Date.now() > end) throw new Error('Android did not start again');
    await wait(2000);
  }
  if (sh('getprop ro.hw_timeout_multiplier').trim() !== '4') throw new Error('The time limits of Android did not change');
}
