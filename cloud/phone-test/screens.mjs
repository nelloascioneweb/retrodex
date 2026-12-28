/**
 * The two screens of a DS game on an emulator: where the app puts them on
 * phones of every shape, where the player puts them ("Button and screen
 * layout"), swapped, after every kind of turn; and the touch screen answers
 * where it is drawn.
 *   node cloud/phone-test/screens.mjs app.apk RetrodexDS.nds
 * The DS program (engine/ios/test/handheld/ds) paints its upper screen red and
 * the lower one blue; once touched, the blue one takes the colour of the point.
 */
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { buttons, check, drag, isOpen, menu, near, saved, settled, size, words } from './pad-tools.mjs';
import { APP, adb, find, install, screen, sh, shot, tap, wait } from './phone.mjs';

const [apk, nds] = process.argv.slice(2);
const FILES = `/data/data/${APP}/files`;
const GAME = `${FILES}/games/PadDs`;
const UP = 'ds-portrait-screens';
const SIDE = 'ds-landscape-screens';
const DS_UP = ['L', 'R', '+', 'X', 'Y', 'A', 'B', 'SELECT', 'START', 'SPEED', 'MENU', 'SAVE', 'LOAD'];
const DS_SIDE = ['L', 'R', 'SELECT', 'START', 'SWAP', 'MENU', 'SAVE', 'LOAD', '+', 'X', 'Y', 'A', 'B', 'SPEED'];

// ---------------------------------------------------------- what is drawn

const isUpper = (r, g, b) => r > 70 && r < 130 && g < 25 && b < 25;
const isLower = (r, g, b) => (b > 70 && b < 130 && r < 25 && g < 25) || (b > 235 && g < 205);

/** The box of each screen in a picture of the phone, and the colour of the lower one. */
function look() {
  const raw = execFileSync('adb', ['exec-out', 'screencap'], { maxBuffer: 1 << 26 });
  const [w, h] = [raw.readUInt32LE(0), raw.readUInt32LE(4)];
  const from = raw.length - w * h * 4;
  const box = (is) => {
    const cols = new Uint32Array(w);
    const rows = new Uint32Array(h);
    const colours = new Map();
    for (let y = 0, i = from; y < h; y++)
      for (let x = 0; x < w; x++, i += 4)
        if (is(raw[i], raw[i + 1], raw[i + 2])) {
          cols[x]++;
          rows[y]++;
          const c = raw.readUIntBE(i, 3);
          colours.set(c, (colours.get(c) ?? 0) + 1);
        }
    // The buttons over a screen and its words leave holes; a stray pixel is no edge.
    const span = (n) => {
      const least = Math.max(...n) * 0.3;
      return [n.findIndex((v) => v > least), n.findLastIndex((v) => v > least) + 1];
    };
    const [x, right] = span(cols);
    const [y, bottom] = span(rows);
    const colour = [...colours].sort((a, b) => b[1] - a[1])[0]?.[0] ?? 0;
    return { x, y, w: right - x, h: bottom - y, colour: [colour >> 16, (colour >> 8) & 255, colour & 255] };
  };
  return { w, h, upper: box(isUpper), touch: box(isLower) };
}
const text = (b) => `${b.x},${b.y} ${b.w}x${b.h}`;
const same = (a, b, by = 4) => near(a.x, b.x, by) && near(a.y, b.y, by) && near(a.w, b.w, by * 1.5) && near(a.h, b.h, by * 1.5);

/** The two screens as they are drawn, once they stand still: whole, 4:3, apart. */
async function drawn(name, wide) {
  let now, why;
  for (let i = 0, before = ''; i < 25; i++, await wait(1000)) {
    now = look();
    const { upper: u, touch: t } = now;
    const key = text(u) + text(t);
    const across = Math.min(u.x + u.w, t.x + t.w) - Math.max(u.x, t.x);
    const down = Math.min(u.y + u.h, t.y + t.h) - Math.max(u.y, t.y);
    why = now.w > now.h !== wide ? 'the phone is not turned'
      : [u, t].some((b) => b.w < 100 || !near(b.w * 0.75, b.h, 6)) ? 'a screen is not whole'
      : across > 4 && down > 4 ? 'one over the other' : '';
    if (!why && key === before) break;
    why ||= 'they do not stand still';
    before = key;
  }
  shot(name);
  console.log(`${name}: ${now.w}x${now.h}, upper ${text(now.upper)}, touch ${text(now.touch)}`);
  check(!why, `${name}: both screens are whole and apart${why && ` (${why})`}`);
  return now;
}

/** Where a saved text puts the screens. */
function placed(kind) {
  const [w, h] = size();
  const out = {};
  for (const [, id, x, y, wide] of saved(kind).matchAll(/(upper|touch):(\d+):(\d+):(\d+)/g)) {
    const sw = (wide / 1e5) * w;
    out[id] = { x: (x / 1e5) * w - sw / 2, y: (y / 1e5) * h - sw * 0.375, w: sw, h: sw * 0.75 };
  }
  return out;
}
/** What is drawn is what was saved. */
async function asSaved(name, kind) {
  const now = await drawn(name, kind === SIDE);
  const at = placed(kind);
  check(at.upper && at.touch && same(now.upper, at.upper) && same(now.touch, at.touch), `${name}: the screens are where they were saved (${saved(kind)})`);
  return now;
}

/** Touches the lower screen in three points: the program must get each of them. */
async function touch(name, now) {
  // On a short phone some buttons are over the lower screen: there the finger is
  // theirs, so each point goes up until it is free.
  const keys = Object.values(buttons(now.w > now.h ? DS_SIDE : DS_UP));
  const free = (box, fx, fy) => {
    const x = Math.round(box.x + fx * box.w);
    for (let at = fy; at > 0.03; at -= 0.02) {
      const y = Math.round(box.y + at * box.h);
      if (!keys.some((k) => Math.abs(x - k.x) < k.w / 2 + 8 && Math.abs(y - k.y) < k.h / 2 + 8)) return [x, y, at];
    }
    throw new Error(`${name}: the buttons cover the screen`);
  };
  for (const [fx, low] of [[0.12, 0.5], [0.5, 0.85], [0.9, 0.62]]) {
    const [x, y, fy] = free(now.touch, fx, low);
    sh(`input motionevent DOWN ${x} ${y}`);
    let got;
    for (let i = 0; i < 10; i++) {
      await wait(700);
      const [r, g, b] = look().touch.colour;
      got = b > 235 ? [(r / 255) * 31 * 8 + 4, (g / 255) * 31 * 8 + 4] : [-1, -1];
      if (near(got[0], fx * 256, 10) && near(got[1], fy * 192, 10)) break;
    }
    sh(`input motionevent UP ${x} ${y}`);
    await wait(300);
    if (!near(got[0], fx * 256, 10) || !near(got[1], fy * 192, 10)) {
      shot(`${name}-touch-wrong`);
      throw new Error(`${name}: touched ${[fx * 256, fy * 192].map(Math.round)}, the game got ${got.map(Math.round)}`);
    }
  }
  // A finger that slides from it onto the other screen stays at its edge.
  const out = [now.upper.x + now.upper.w / 2, now.upper.y + now.upper.h / 2];
  const want = [
    Math.min(Math.max((out[0] - now.touch.x) / now.touch.w, 0), 1) * 256,
    Math.min(Math.max((out[1] - now.touch.y) / now.touch.h, 0), 1) * 192,
  ];
  const lift = await drag(free(now.touch, 0.5, 0.5).slice(0, 2), out);
  let last;
  for (let i = 0; i < 10; i++) {
    await wait(700);
    const [r, g] = look().touch.colour;
    last = [(r / 255) * 31 * 8 + 4, (g / 255) * 31 * 8 + 4];
    if (near(last[0], want[0], 12) && near(last[1], want[1], 12)) break;
  }
  await lift(null);
  check(near(last[0], want[0], 12) && near(last[1], want[1], 12), `${name}: a finger that slides out stays at the edge (${last.map(Math.round)}, expected ${want.map(Math.round)})`);
  // The other screen does not answer.
  await wait(700);
  const before = look().touch.colour.join();
  const [x, y] = free(now.upper, 0.4, 0.6);
  sh(`input motionevent DOWN ${x} ${y}`);
  await wait(1500);
  const after = look().touch.colour.join();
  sh(`input motionevent UP ${x} ${y}`);
  check(before === after, `${name}: the touch screen answers where it is drawn, the upper one does not${before === after ? '' : ` (${before} -> ${after})`}`);
}

// ------------------------------------------------------------ the phone

const start = () => sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath ${GAME} --es rom ${GAME}/game.nds --es system nds --es title Test --es variables 'melonds_jit_enable=disabled'`);
const open = async () => {
  start();
  await wait(12_000);
};
const kill = async () => {
  sh(`am force-stop ${APP}`);
  await wait(2500);
};
const rotate = (r) => sh(`settings put system accelerometer_rotation 0; settings put system user_rotation ${r}`);
/**
 * With the game open the display must follow. Android on the emulator sometimes
 * loses a turn that comes in the middle of another one, or of a new display
 * size: it is written down, and the phone turned again as a hand would.
 */
const follow = async (r) => {
  const ok = () => {
    const [w, h] = size();
    return w > h === (r % 2 === 1);
  };
  if (!sh(`pidof ${APP}:emu || true`).trim() || ok()) return;
  await wait(4000);
  if (ok()) return;
  console.log(`the turn to ${r} is lost: setting ${sh('settings get system user_rotation').trim()};`, sh("dumpsys window displays | grep -E 'mUserRotation|mRotation=|mLastOrientation|mCurrentAppOrientation|mDeferredRotationPauseCount' | head -12").replace(/\s+/g, ' '));
  rotate(r ? 0 : 1);
  await wait(3500);
  rotate(r);
  await wait(3500);
  check(ok(), `the display is turned to ${r}`);
};
const turn = async (r) => {
  rotate(r);
  await wait(3500);
  await follow(r);
};
const forget = () => sh(`rm -f ${FILES}/pad/ds-*`);
const page = async () => {
  await menu(words.pad_screens_title);
  await find(words.pad_flip);
};
const save = async () => {
  await tap(words.pad_save);
  await wait(1200);
  check(!isOpen(), 'the page is closed');
};
const middle = (b) => [b.x + b.w / 2, b.y + b.h / 2];
const pull = async (from, to, picture) => (await drag(from, to))(picture);

/** In the page: the upper screen smaller, the two swapped. */
async function change(now) {
  // Sideways − and + are for the big screen at once; upright it must be picked.
  if (now.w < now.h) await pull(middle(now.upper), middle(now.upper));
  for (let i = 0; i < 4; i++) await tap(words.pad_smaller);
  await tap(words.pad_flip);
}

/** One way up: everything the player can do there. */
async function trial(kind, order, count) {
  const wide = kind === SIDE;
  console.log(`--- ${kind}`);
  const home = await drawn(`${kind}-home`, wide);
  check(saved(kind) === '', 'nothing is saved yet');
  await touch(`${kind}-home`, home);

  await page();
  shot(`${kind}-page`);
  await change(home);
  shot(`${kind}-page-changed`);
  await save();
  let now = await asSaved(`${kind}-swapped`, kind);
  // Swapped: each is where the other was.
  check(wide ? now.touch.x > now.upper.x : now.touch.y < now.upper.y, 'the two screens changed places');
  await touch(`${kind}-swapped`, now);

  // Moved, pulled by the corner, and one over the other: that goes back.
  await page();
  const by = Math.min(now.w, now.h) * 0.06;
  const t = middle(now.touch);
  await pull(t, [t[0] + by, t[1] - by / 3], `${kind}-dragging`);
  await pull([now.upper.x + now.upper.w - 12, now.upper.y + now.upper.h - 12], [now.upper.x + now.upper.w - 12 - by, now.upper.y + now.upper.h - 12 - by]);
  await pull([now.upper.x + now.upper.w * 0.4, now.upper.y + now.upper.h * 0.5], [now.touch.x + now.touch.w * 0.5, now.touch.y + now.touch.h * 0.5]);
  shot(`${kind}-page-covered`);
  await save();
  const moved = await asSaved(`${kind}-moved`, kind);
  check(moved.touch.x > now.touch.x + by / 2, 'the touch screen moved');
  check(moved.upper.w < now.upper.w - by / 2, 'the corner makes the screen smaller');
  await touch(`${kind}-moved`, moved);

  // Symmetrical: the two become alike, then follow each other; "Undo" goes back.
  const text = saved(kind);
  if (!wide) {
    await page();
    await tap(new RegExp(`^${words.pad_mirror}, `));
    await wait(500);
    shot(`${kind}-page-mirror`);
    await save();
    let pair = await asSaved(`${kind}-mirror`, kind);
    const alike = (p, what) => check(near(p.upper.w, p.touch.w, 6) && near(p.upper.x + p.touch.x + p.touch.w, p.w, 6), what);
    alike(pair, 'the two screens are symmetrical');
    await page();
    await tap(new RegExp(`^${words.pad_mirror}, `));
    const m = middle(pair.touch);
    await pull(m, [m[0] + (m[0] < pair.w / 2 ? -by : by), m[1]], `${kind}-mirror-dragging`);
    await tap(words.pad_smaller);
    await save();
    const before = pair.touch.x;
    pair = await asSaved(`${kind}-mirror-moved`, kind);
    alike(pair, 'and stay so when one moves and gets smaller');
    check(Math.abs(pair.touch.x - before) > 4, 'the touch screen moved with them');
    await touch(`${kind}-mirror`, pair);
    sh(`printf %s '${text}' > ${FILES}/pad/${kind}.txt`);
    await turn(1);
    await turn(0);
    await asSaved(`${kind}-as-before-mirror`, kind);
  }

  // Changed and undone, or not saved: nothing changes.
  await page();
  await tap(words.pad_flip);
  await tap(words.pad_undo);
  await save();
  check(saved(kind) === text, 'undone is as before');
  await page();
  await tap(words.pad_restore);
  await tap(words.pad_quit);
  await tap(words.pad_discard);
  await wait(1200);
  check(saved(kind) === text, '"Do not save" saves nothing');
  now = await asSaved(`${kind}-again`, kind);

  // The button in the game (only sideways there is one).
  if (wide) {
    const b = await settled(order, count);
    sh(`input tap ${Math.round(b.SWAP.x)} ${Math.round(b.SWAP.y)}`);
    await wait(1500);
    const swapped = await asSaved(`${kind}-button`, kind);
    check(same(swapped.upper, now.touch) && same(swapped.touch, now.upper), 'the button swaps the screens where they are');
    await touch(`${kind}-button`, swapped);
  }
  return home;
}

let failed;
try {
  await install(apk);
  const dir = mkdtempSync(join(tmpdir(), 'screens-'));
  mkdirSync(join(dir, 'PadDs'));
  writeFileSync(join(dir, 'PadDs/game.nds'), readFileSync(nds));
  sh(`mkdir -p ${FILES}/games`);
  adb('push', join(dir, 'PadDs'), `${FILES}/games/`);
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`chown -R ${owner}:${owner} ${FILES}/games; restorecon -R ${FILES}/games`);

  await turn(0);
  await open();
  const up = await trial(UP, DS_UP, 13);
  await turn(1);
  const side = await trial(SIDE, DS_SIDE, 14);

  // ------------------------------------------------------------- turns
  console.log('--- turns');
  await turn(0);
  await touch('upright-again', await asSaved('upright-again', UP));
  await turn(3); // on the other side
  await touch('other-side', await asSaved('other-side', SIDE));
  // Faster than the phone can follow.
  for (const r of [0, 1, 0, 3, 0, 1, 0]) {
    rotate(r);
    await wait(250);
  }
  await wait(3500);
  await touch('many-turns', await asSaved('many-turns', UP));

  // With the page open: what is not saved waits on both ways up, and one "Save" saves both.
  const before = { [UP]: saved(UP), [SIDE]: saved(SIDE) };
  await page();
  await tap(words.pad_flip);
  await turn(1);
  await find(words.pad_flip);
  shot('page-turned');
  await tap(words.pad_flip);
  for (const r of [0, 1, 0]) await turn(r);
  await find(words.pad_flip);
  shot('page-turned-back');
  check(saved(UP) === before[UP] && saved(SIDE) === before[SIDE], 'nothing is saved before "Save"');
  await save();
  check(saved(UP) !== before[UP] && saved(SIDE) !== before[SIDE], 'one "Save" saves both ways up');
  await touch('page-saved-upright', await asSaved('page-saved-upright', UP));
  await turn(1);
  await touch('page-saved-sideways', await asSaved('page-saved-sideways', SIDE));

  // Turned with the menu open, and while the finger is on the touch screen.
  sh('input keyevent BACK');
  await wait(1000);
  await turn(0);
  await wait(500);
  sh('input keyevent BACK');
  await wait(1200);
  const held = await asSaved('menu-turned', UP);
  sh(`input motionevent DOWN ${middle(held.touch).map(Math.round).join(' ')}`);
  await turn(1);
  sh('input motionevent UP 5 5');
  await touch('finger-turned', await asSaved('finger-turned', SIDE));

  // Another start, turned while the game loads, both ways.
  for (const [last, kind, turns] of [[1, SIDE, [0, 1]], [0, UP, [1, 0]], [1, SIDE, [0, 1, 0, 1]]]) {
    await kill();
    await turn(last);
    start();
    for (const r of turns) {
      await wait(700);
      rotate(r);
    }
    await wait(12_000);
    await follow(last);
    await touch(`loading-${last}-${turns.length}`, await asSaved(`loading-${last}-${turns.length}`, kind));
  }

  // Back as they were, one way up at a time.
  for (const [r, kind, home, other] of [[1, SIDE, side, UP], [0, UP, up, SIDE]]) {
    await turn(r);
    const kept = saved(other);
    await menu(words.pad_screens_restore_menu);
    await tap(words.pad_restore);
    await wait(1200);
    check(saved(kind) === '' && saved(other) === kept, 'only this way up is restored');
    const now = await drawn(`${kind}-restored`, r === 1);
    check(same(now.upper, home.upper) && same(now.touch, home.touch), 'both screens are back in their places');
    await touch(`${kind}-restored`, now);
  }

  // ------------------------------------------------------ other phones
  const cutouts = 'com.android.internal.display.cutout.emulation';
  for (const [name, wide, tall, density, cutout] of [
    ['16-9', 1080, 1920, 420, ''],
    ['small', 720, 1600, 320, ''],
    ['tablet', 1600, 2560, 320, ''],
    ['notch', 1080, 2400, 420, 'tall'],
    ['no-notch', 1080, 2400, 420, ''],
    ['18-9', 1080, 2160, 420, 'tall'],
  ]) {
    console.log(`--- ${name}`);
    await kill();
    forget();
    await turn(0);
    sh(`wm size ${wide}x${tall}; wm density ${density}`);
    sh(`cmd overlay disable ${cutouts}.tall`);
    if (cutout) sh(`cmd overlay enable-exclusive --category ${cutouts}.${cutout}`);
    await wait(4000);
    await open();
    await follow(0);
    const b = await settled(DS_UP, 13);
    const now = await drawn(`${name}-upright`, false);
    // Never under the camera, nor under L and R where there is room for both.
    const camera = Math.max(0, ...[...sh('dumpsys window displays').matchAll(/DisplayCutout\{insets=Rect\(\d+, (\d+)/g)].map((m) => Number(m[1])));
    console.log('camera down to', camera);
    if (cutout) check(camera > 0, 'this phone has a camera at the top');
    check(now.upper.y >= camera - 2, `${name}: the camera does not cover the game`);
    const top = b.L.y - b.L.h / 2;
    if (top - camera >= now.w * 1.5) check(now.touch.y + now.touch.h <= top + 4, `${name}: the buttons do not cover the game`);
    await touch(`${name}-upright`, now);
    await page();
    await change(now);
    await turn(1);
    await find(words.pad_flip);
    shot(`${name}-page-sideways`);
    await tap(words.pad_flip);
    await save();
    await touch(`${name}-sideways-swapped`, await asSaved(`${name}-sideways-swapped`, SIDE));
    await turn(0);
    await touch(`${name}-upright-swapped`, await asSaved(`${name}-upright-swapped`, UP));
    await menu(words.pad_screens_restore_menu);
    await tap(words.pad_restore);
    await turn(1);
    await menu(words.pad_screens_restore_menu);
    await tap(words.pad_restore);
    await wait(1200);
    await touch(`${name}-sideways`, await drawn(`${name}-sideways`, true));
  }
  sh(`cmd overlay disable ${cutouts}.tall; wm size reset; wm density reset`);
  console.log('The two screens go where the player puts them, whichever way the phone is.');
} catch (e) {
  failed = e;
  console.log(String(e.stack ?? e));
  try {
    shot('failed');
    console.log('On the screen:', screen().map(([t]) => t).join(' | '));
    console.log('saved:', saved(UP), '/', saved(SIDE));
  } catch {}
  console.log(adb('logcat', '-b', 'crash', '-d').split('\n').slice(-120).join('\n'));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /Handheld|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-80).join('\n'));
}
process.exit(failed ? 1 : 0);
