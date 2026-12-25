/**
 * "Button layout" on an emulator: the player moves and enlarges the on-screen
 * buttons of an RPG Maker, a GBA and a DS game (both ways up), saves, plays,
 * comes back, and puts them back as they were. Also the speed button of the
 * GBA and DS games.
 *   node cloud/phone-test/pad.mjs app.apk hello.gba RetrodexDS.nds
 * (.github/workflows/cloud-android.yml)
 */
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { APP, adb, find, install, screen, sh, shot, tap, wait } from './phone.mjs';

const { scripts } = await import('../../desktop/test/zip.mjs');
const [apk, gba, nds] = process.argv.slice(2);
const FILES = `/data/data/${APP}/files`;
const GAMES = `${FILES}/games`;
const words = Object.fromEntries(
  [...readFileSync(new URL('../../modules/retrodex-engine/android/src/main/res/values/strings.xml', import.meta.url), 'utf8')
    .matchAll(/<string name="(pad_\w+)">(.*)<\/string>/g)].map(([, k, v]) => [k, v.replace(/\\'/g, "'")]),
);

// The DS core writes ARM code as it runs: a computer that only imitates an ARM phone closes the app.
const NO_JIT = " --es variables 'melonds_jit_enable=disabled'";

const check = (ok, what) => {
  if (!ok) throw new Error(what);
  console.log('ok:', what);
};
const near = (a, b, by = 4) => Math.abs(a - b) <= by;

/** Every on-screen button: its name (or place in the list) and box, from Android's list of views. */
function buttons(order) {
  const out = {};
  const parents = [];
  let i = 0;
  for (const line of sh('dumpsys activity top').split('\n')) {
    const m = /^( +)([\w.$]+)\{\w+ (\S+) \S+ (-?\d+),(-?\d+)-(-?\d+),(-?\d+)(?: #\w+ app:id\/(\w+))?/.exec(line);
    if (!m) continue;
    const depth = m[1].length;
    while (parents.length && parents.at(-1).depth >= depth) parents.pop();
    const up = parents.at(-1) ?? { x: 0, y: 0 };
    const [l, t, r, b] = m.slice(4, 8).map(Number);
    parents.push({ depth, x: up.x + l, y: up.y + t });
    if (!/gamepad\.Gamepad(Button|DPad)$/.test(m[2])) continue;
    const name = m[8] ? m[8].replace('button_', '').replace('dpad', '+') : order[i++];
    out[name] = { x: up.x + (l + r) / 2, y: up.y + (t + b) / 2, w: r - l, h: b - t };
  }
  return out;
}
/** The buttons once they stand still: right after a turn or a new start they move. */
async function settled(order, count) {
  for (let before = '', i = 0; i < 40; i++, await wait(1000)) {
    const now = buttons(order);
    const text = JSON.stringify(now);
    if (Object.keys(now).length === count && text === before) return now;
    before = text;
  }
  throw new Error(`Buttons: ${JSON.stringify(buttons(order))}`);
}
const drag = async (from, to) => {
  sh(`input motionevent DOWN ${from.map(Math.round).join(' ')}`);
  for (let i = 1; i <= 6; i++) sh(`input motionevent MOVE ${from.map((v, k) => Math.round(v + ((to[k] - v) * i) / 6)).join(' ')}`);
  return async (picture) => {
    if (picture) shot(picture);
    sh(`input motionevent UP ${to.map(Math.round).join(' ')}`);
    await wait(700);
  };
};
const back = async () => {
  sh('input keyevent BACK');
  await wait(1200);
};
const saved = (kind) => sh(`cat ${FILES}/pad/${kind}.txt 2>/dev/null || true`).trim();
const isOpen = () => screen().some(([t]) => t === words.pad_save);

/** The menu of the game, down to this entry. */
async function menu(entry) {
  for (let i = 0; i < 3; i++) {
    await back();
    for (let j = 0; j < 4; j++) {
      if (screen().some(([t]) => t.toLowerCase() === entry.toLowerCase())) return tap(entry);
      const [w, h] = size();
      // The menus scroll: the left one of RPG Maker games, or the window of the others.
      const x = kindNow === 'rpg' ? w * 0.12 : w / 2;
      sh(`input swipe ${Math.round(x)} ${Math.round(h * 0.7)} ${Math.round(x)} ${Math.round(h * 0.35)} 400`);
      await wait(700);
    }
    await back();
  }
  throw new Error(`Not in the menu: ${entry}`);
}
function size() {
  const m = /cur=(\d+)x(\d+)/.exec(sh('dumpsys window displays'));
  return [Number(m[1]), Number(m[2])];
}

let kindNow;
/**
 * One type of game, from its first start: `move` the button A (or another) by
 * [dx, dy] in tenths of the shorter side.
 */
async function trial(kind, order, count, open) {
  kindNow = kind;
  console.log(`--- ${kind}`);
  await open();
  const home = await settled(order, count);
  const [w, h] = size();
  const unit = Math.min(w, h) / 10;
  shot(`${kind}-home`);

  await menu(words.pad_title);
  await find(words.pad_save);
  await wait(800);
  shot(`${kind}-editor`);

  // A new place for A: up and towards the middle, with a finger. Upright, the
  // letters must go all the way over L and R to have the room to grow.
  const a = home.A;
  const to = [a.x - 0.6 * unit, a.y - (kind === 'ds-portrait' ? 4.8 : 1.1) * unit];
  const drop = await drag([a.x, a.y], to);
  await drop(`${kind}-dragging`);
  await tap(words.pad_bigger);
  await tap(words.pad_bigger);
  shot(`${kind}-moved`);

  // Over another button: it goes back, with a note.
  const s = home.START;
  const drop2 = await drag([s.x, s.y], [home.SELECT.x, home.SELECT.y]);
  await drop2();
  shot(`${kind}-covered`);

  await tap(words.pad_save);
  await wait(1500);
  check(!isOpen(), 'the page is closed');
  const text = saved(kind);
  console.log('saved:', text);
  check(/(^|;)A:/.test(text), 'A is saved');
  const now = await settled(order, count);
  console.log('A', JSON.stringify(a), '->', JSON.stringify(now.A));
  check(near(now.A.w, a.w * 1.2, 3), 'A is 20% bigger');
  check(Math.hypot(now.A.x - a.x, now.A.y - a.y) > 0.5 * unit, 'A moved');
  check(near(now['+'].x, home['+'].x, 2) && near(now['+'].y, home['+'].y, 2) && near(now['+'].w, home['+'].w, 2), 'the d-pad stayed');
  check(now.A.x + now.A.w / 2 <= w + 1 && now.A.y - now.A.h / 2 >= -1, 'A is on the screen');
  shot(`${kind}-playing`);
  return { home, now };
}
const press = async (b, name) => {
  sh(`input motionevent DOWN ${Math.round(b.x)} ${Math.round(b.y)}`);
  await wait(1200);
  if (name) shot(name);
  sh(`input motionevent UP ${Math.round(b.x)} ${Math.round(b.y)}`);
  await wait(400);
};
async function restore(kind, order, count, home) {
  await menu(words.pad_restore_menu);
  await tap(words.pad_restore);
  await wait(1500);
  check(saved(kind) === '', 'nothing is saved any more');
  const again = await settled(order, count);
  for (const [k, b] of Object.entries(home)) if (!near(again[k].x, b.x, 2) || !near(again[k].y, b.y, 2) || !near(again[k].w, b.w, 2)) throw new Error(`${k}: ${JSON.stringify(b)} -> ${JSON.stringify(again[k])}`);
  console.log('ok: every button is back in its place');
  shot(`${kind}-restored`);
}
/** The button 1x: a touch each for 2x and 3x (Android's log says how fast the game really went), then 1x again. */
async function faster(kind, b, least) {
  sh('logcat -c');
  for (let i = 0; i < 2; i++) {
    sh(`input tap ${Math.round(b.x)} ${Math.round(b.y)}`);
    await wait(8000);
  }
  shot(`${kind}-3x`);
  sh(`input tap ${Math.round(b.x)} ${Math.round(b.y)}`);
  await wait(1500);
  const said = [...adb('logcat', '-d').matchAll(/speed (\d)x, reached ([\d.]+)x/g)].map((m) => [m[1], Number(m[2])]);
  console.log(`${kind}:`, said.map(([to, got]) => `${to}x reached ${got}x`).join(', '));
  check(said.map(([to]) => to).join() === '2,3', 'the button goes 2x, 3x, 1x');
  check(said[1][1] > least, `3x is faster than ${least}x`);
}
const kill = async () => {
  sh(`am force-stop ${APP}`);
  await wait(2500);
};

const RPG = ['+', 'A', 'B', 'X', 'Y', 'L', 'R', 'SELECT', 'START'];
const GBA = ['L', 'R', '+', 'A', 'B', 'SELECT', 'START', 'SPEED'];
const DS_UP = ['L', 'R', '+', 'X', 'Y', 'A', 'B', 'SELECT', 'START', 'SPEED'];
const DS_SIDE = ['L', 'R', 'SELECT', 'START', 'SWAP', '+', 'X', 'Y', 'A', 'B', 'SPEED'];

let failed;
try {
  // The first start makes the app's folders; then the games are put in by hand.
  await install(apk);
  const dir = mkdtempSync(join(tmpdir(), 'pad-'));
  mkdirSync(join(dir, 'PadTest/Data'), { recursive: true });
  writeFileSync(join(dir, 'PadTest/Game.ini'), '[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Pad Test\r\n');
  writeFileSync(join(dir, 'PadTest/Data/Scripts.rxdata'), scripts(readFileSync(new URL('./pad.rb', import.meta.url), 'utf8')));
  mkdirSync(join(dir, 'PadGba'));
  writeFileSync(join(dir, 'PadGba/game.gba'), readFileSync(gba));
  mkdirSync(join(dir, 'PadDs'));
  writeFileSync(join(dir, 'PadDs/game.nds'), readFileSync(nds));
  sh(`mkdir -p ${GAMES}`);
  for (const g of ['PadTest', 'PadGba', 'PadDs']) adb('push', join(dir, g), `${GAMES}/`);
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`chown -R ${owner}:${owner} ${GAMES}; restorecon -R ${GAMES}`);

  const rpg = async () => {
    sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath ${GAMES}/PadTest`);
    await wait(25_000);
    // The page of the controls, at the first start.
    const [w, h] = size();
    for (let i = 0; i < 3; i++) {
      sh(`input swipe ${w / 2} ${h / 2} ${w / 2} ${h / 2} 200`);
      await wait(3000);
    }
  };
  const rom = (folder, file, system) => async () => {
    sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath ${GAMES}/${folder} --es rom ${GAMES}/${folder}/${file} --es system ${system} --es title Test${system === 'nds' ? NO_JIT : ''}`);
    await wait(15_000);
  };

  // ------------------------------------------------------------ RPG Maker
  const pressed = () => sh(`cat "${FILES}/saves/PadTest/pressed.txt" 2>/dev/null || true`).trim().split('\n');
  let t = await trial('rpg', RPG, 9, rpg);
  await press(t.now.A, 'rpg-press');
  await wait(1000);
  console.log('the game got:', pressed().join(' | '));
  check(pressed().some((l) => / C /.test(l)), 'the moved A works in the game');
  const before = pressed().length;
  await press({ x: t.home.A.x + t.home.A.w * 0.4, y: t.home.A.y + t.home.A.h * 0.4 });
  check(!pressed().slice(before).some((l) => / C /.test(l)), 'nothing answers in the old place');
  // Another start of the app.
  await kill();
  await rpg();
  const again = await settled(RPG, 9);
  check(near(again.A.x, t.now.A.x, 2) && near(again.A.y, t.now.A.y, 2), 'A is still there after a new start');
  await press(again['+'], null);
  await restore('rpg', RPG, 9, t.home);
  await kill();

  // ------------------------------------------------------------------ GBA
  t = await trial('gba', GBA, 8, rom('PadGba', 'game.gba', 'gba'));
  await faster('gba', t.now.SPEED, 1.2);
  await restore('gba', GBA, 8, t.home);
  await kill();

  // ------------------------------------------------------------------- DS
  const turn = async (r) => {
    sh(`settings put system accelerometer_rotation 0; settings put system user_rotation ${r}`);
    await wait(4000);
  };
  await turn(0);
  t = await trial('ds-portrait', DS_UP, 10, rom('PadDs', 'game.nds', 'nds'));
  await press(t.now.A, 'ds-portrait-press');
  // This computer imitates an ARM phone, without the JIT: how fast a DS game goes here says nothing.
  await faster('ds-portrait', t.now.SPEED, 0);
  const side = await trial('ds-landscape', DS_SIDE, 11, () => turn(1));
  await press(side.now.A, 'ds-landscape-press');

  // Turned with the page open: each way up keeps what was moved, and one "Save" saves both.
  await menu(words.pad_title);
  await find(words.pad_save);
  let hold = await drag([side.now.B.x, side.now.B.y], [side.now.B.x - 60, side.now.B.y + 10]);
  await hold();
  await turn(0);
  await find(words.pad_save);
  shot('ds-turned-page');
  hold = await drag([t.now.L.x, t.now.L.y], [t.now.L.x + 90, t.now.L.y + 5]);
  await hold();
  await back();
  await find(words.pad_save_ask);
  shot('ds-ask');
  await tap(words.pad_save);
  await wait(1500);
  console.log('saved:', saved('ds-portrait'), '/', saved('ds-landscape'));
  check(/(^|;)L:/.test(saved('ds-portrait')) && /(^|;)B:/.test(saved('ds-landscape')), 'both ways up are saved');
  await restore('ds-portrait', DS_UP, 10, t.home);
  check(saved('ds-landscape') !== '', 'the other way up keeps its buttons');
  await turn(1);
  await restore('ds-landscape', DS_SIDE, 11, side.home);

  // Upright, the two screens stay under the camera and above L and R, and the
  // touch screen answers where it is drawn.
  await kill();
  await turn(0);
  const cutouts = 'com.android.internal.display.cutout.emulation';
  for (const [name, wide, tall, cutout] of [['notch', 1080, 2400, 'tall'], ['no-notch', 1080, 2400, ''], ['18-9', 1080, 2160, 'tall'], ['16-9', 1080, 1920, '']]) {
    sh(`wm size ${wide}x${tall}`);
    sh(`cmd overlay disable ${cutouts}.tall`);
    if (cutout) sh(`cmd overlay enable-exclusive --category ${cutouts}.${cutout}`);
    await wait(4000);
    await rom('PadDs', 'game.nds', 'nds')();
    const b = await settled(DS_UP, 9);
    shot(`ds-upright-${name}`);
    console.log(name, 'cutout:', sh('dumpsys window displays | grep -oE "safeInsets=Rect[^}]*" | head -1').trim(), 'L from', b.L.y - b.L.h / 2);
    // On the lower screen, near its top left corner: the program writes the point it got.
    await press({ x: wide * 0.3, y: b.L.y - b.L.h / 2 - wide * 0.45 }, `ds-upright-${name}-touch`);
    await kill();
  }
  sh(`cmd overlay disable ${cutouts}.tall`);

  // A less wide screen: the swap button must not go under SELECT.
  await kill();
  sh('wm size 1080x1920');
  await wait(4000);
  await rom('PadDs', 'game.nds', 'nds')();
  await turn(0);
  await turn(1);
  const short = await settled(DS_SIDE, 11);
  shot('ds-landscape-16-9');
  check(short.SWAP.y - short.SWAP.h / 2 >= short.SELECT.y + short.SELECT.h / 2, 'on a 16:9 screen nothing is over SELECT');
  await turn(0);
  sh('wm size 1600x2560; wm density 320');
  await wait(4000);
  await turn(1);
  await settled(DS_SIDE, 11);
  shot('ds-landscape-tablet');
  sh('wm size reset; wm density reset');
  console.log('The buttons can be moved in every type of game.');
} catch (e) {
  failed = e;
  console.log(String(e.stack ?? e));
  try {
    shot('failed');
    console.log('On the screen:', screen().map(([t]) => t).join(' | '));
  } catch {}
  console.log(sh('dumpsys activity top | grep -iE "gamepad|PadEditor|ACTIVITY" | head -40'));
  console.log(adb('logcat', '-b', 'crash', '-d').split('\n').slice(-120).join('\n'));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /mkxp    :|Handheld|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-80).join('\n'));
}
process.exit(failed ? 1 : 0);
