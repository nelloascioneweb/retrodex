/**
 * A controller in the GBA and DS games, on an emulator shaped like a Retroid
 * Pocket 5 (1920x1080): at the first press of a button, the cross or the stick
 * the on-screen buttons go away and the GBA picture grows; a touch brings them
 * back, without pressing the one under the finger; on the DS touch screen the
 * touch is for the game, also where a button was; a controller that goes away
 * leaves the buttons on the screen.
 *   node cloud/phone-test/controller.mjs app.apk hello.gba RetrodexDS.nds
 * The controller is one Android itself sees ("uinput"), not key presses made up
 * by "input": the cross and the stick arrive as movements, as from a real one.
 */
import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { back, buttons, check, menu, near, size, words } from './pad-tools.mjs';
import { APP, adb, find, install, screen, sh, shot, tap, wait } from './phone.mjs';

const [apk, gba, nds] = process.argv.slice(2);
const FILES = `/data/data/${APP}/files`;
const GAMES = `${FILES}/games`;
// Folders of its own: pad.mjs, just before on the same phone, leaves its quick states in the others.
const GBA = ['L', 'R', '+', 'A', 'B', 'SELECT', 'START', 'SPEED', 'MENU', 'SAVE', 'LOAD'];
const DS_UP = ['L', 'R', '+', 'X', 'Y', 'A', 'B', 'SELECT', 'START', 'SPEED', 'MENU', 'SAVE', 'LOAD'];

// ------------------------------------------------------- the controller

const [KEY, ABS] = [1, 3];
const [BTN_A, ABS_X, HAT_X] = [304, 0, 16];
function plug() {
  const p = spawn('adb', ['shell', 'uinput', '-'], { stdio: ['pipe', 'inherit', 'inherit'] });
  const say = (o) => p.stdin.write(JSON.stringify({ id: 1, ...o }) + '\n');
  const axis = (code, most) => ({ code, info: { value: 0, minimum: -most, maximum: most, fuzz: 0, flat: 0, resolution: 0 } });
  say({
    command: 'register', name: 'Retrodex test pad', vid: 0x1234, pid: 0x5678, bus: 'usb',
    configuration: [
      { type: 100, data: [KEY, ABS] },
      { type: 101, data: [304, 305, 307, 308, 310, 311, 314, 315] },
      { type: 103, data: [ABS_X, 1, HAT_X, 17] },
    ],
    abs_info: [axis(ABS_X, 32767), axis(1, 32767), axis(HAT_X, 1), axis(17, 1)],
  });
  const send = (...e) => say({ command: 'inject', events: [...e, 0, 0, 0] });
  return {
    async press(type, code, value) {
      send(type, code, value);
      await wait(400);
      send(type, code, 0);
      await wait(1500);
    },
    async unplug() {
      p.stdin.end();
      p.kill();
      await wait(3000);
    },
  };
}

// ---------------------------------------------------------- what is seen

/** Are the on-screen buttons there? From Android's list of views: the box that holds them. */
function shown() {
  const parents = [];
  for (const line of sh('dumpsys activity top').split('\n')) {
    const m = /^( +)([\w.$]+)\{\w+ (\S)/.exec(line);
    if (!m) continue;
    const depth = m[1].length;
    while (parents.length && parents.at(-1).depth >= depth) parents.pop();
    if (/gamepad\.GamepadDPad$/.test(m[2])) return parents.every((p) => p.flag === 'V') && m[3] === 'V';
    parents.push({ depth, flag: m[3] });
  }
  throw new Error('no buttons in the list of views');
}
/**
 * And to the eye: Android can have them in its list and not draw them. The
 * place of L is of one colour without the button, and of many with it.
 */
let place;
function drawn() {
  const p = pixels();
  const colours = new Set();
  for (let x = place.x - place.w / 2; x < place.x + place.w / 2; x += 2) colours.add(p.at(Math.round(x), Math.round(place.y)).join());
  return colours.size > 4;
}
const are = async (there, what) => {
  const now = () => shown() === there && (!place || drawn() === there);
  for (let i = 0; i < 6 && !now(); i++) await wait(700);
  check(now(), `${what}${place ? '' : ' (from the list only)'}`);
};
function pixels() {
  const raw = execFileSync('adb', ['exec-out', 'screencap'], { maxBuffer: 1 << 26 });
  const [w, h] = [raw.readUInt32LE(0), raw.readUInt32LE(4)];
  const from = raw.length - w * h * 4;
  return { w, h, at: (x, y) => [...raw.subarray(from + (y * w + x) * 4, from + (y * w + x) * 4 + 3)] };
}
/** How wide the words of the GBA program are, looking only where the smaller picture is. */
function wordsWide() {
  const p = pixels();
  let [least, most] = [p.w, -1];
  for (let y = Math.round(p.h * 0.2); y < p.h * 0.8; y += 2)
    for (let x = Math.round(p.w * 0.19); x < p.w * 0.81; x++)
      if (p.at(x, y).every((v) => v > 180)) {
        least = Math.min(least, x);
        most = Math.max(most, x);
      }
  return most - least;
}
const touchAt = async (x, y) => {
  sh(`input motionevent DOWN ${Math.round(x)} ${Math.round(y)}`);
  await wait(1200);
  const seen = pixels();
  sh(`input motionevent UP ${Math.round(x)} ${Math.round(y)}`);
  await wait(1200);
  return seen;
};
const start = async (folder, file, system) => {
  sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath ${GAMES}/${folder} --es rom ${GAMES}/${folder}/${file} --es system ${system} --es title Test${system === 'nds' ? " --es variables 'melonds_jit_enable=disabled'" : ''}`);
  await wait(15_000);
};
const turn = async (r) => {
  sh(`settings put system accelerometer_rotation 0; settings put system user_rotation ${r}`);
  await wait(4000);
};

let failed;
let pad;
try {
  await install(apk);
  const dir = mkdtempSync(join(tmpdir(), 'controller-'));
  for (const [name, file, from] of [['ControllerGba', 'game.gba', gba], ['ControllerDs', 'game.nds', nds]]) {
    mkdirSync(join(dir, name));
    writeFileSync(join(dir, name, file), readFileSync(from));
  }
  sh(`mkdir -p ${GAMES}; rm -rf ${FILES}/pad`);
  for (const g of ['ControllerGba', 'ControllerDs']) adb('push', join(dir, g), `${GAMES}/`);
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`chown -R ${owner}:${owner} ${GAMES}; restorecon -R ${GAMES}`);
  sh('wm size 1080x1920; wm density 420');
  await turn(0);

  console.log('--- gba');
  await start('ControllerGba', 'game.gba', 'gba');
  await are(true, 'the buttons are there at the start');
  const small = wordsWide();
  shot('gba-touch');
  const at = buttons(GBA);
  place = at.L;
  await are(true, 'and are drawn');
  pad = plug();
  await wait(4000);
  await are(true, 'a controller only connected changes nothing');
  await pad.press(ABS, HAT_X, 1);
  await are(false, 'the cross of the controller hides the buttons');
  const big = wordsWide();
  shot('gba-controller');
  console.log('words:', small, '->', big);
  check(near(big / small, 4 / 3, 0.05), 'the picture is as tall as the screen');
  await touchAt(at.SAVE.x, at.SAVE.y);
  await are(true, 'a touch brings them back');
  check(near(wordsWide(), small, 4), 'and the picture makes room for them');
  check(!sh(`ls ${FILES}/saves/ControllerGba`).includes('rapid'), 'without pressing the one under the finger');
  await pad.press(ABS, ABS_X, -32767);
  await are(false, 'the stick hides them');
  await touchAt(at.L.x, at.L.y);
  await are(true, 'back again');
  await pad.press(KEY, BTN_A, 1);
  await are(false, 'a button hides them');
  await back();
  await find(words.emu_continue);
  await tap(words.emu_continue);
  await are(false, 'the menu opens without them, and they stay away after it');
  await menu(words.pad_title);
  await find(words.pad_save);
  shot('gba-page');
  await tap(words.pad_save);
  await wait(1500);
  await are(true, 'after the page of the buttons they are there');
  await pad.press(KEY, BTN_A, 1);
  await are(false, 'away');
  await pad.unplug();
  await are(true, 'the controller goes away: the buttons are back');
  sh(`am force-stop ${APP}`);
  await wait(2500);

  console.log('--- ds');
  place = undefined;
  pad = plug();
  await start('ControllerDs', 'game.nds', 'nds');
  await are(true, 'the buttons are there at the start');
  const keys = buttons(DS_UP);
  place = keys.L;
  await are(true, 'and are drawn');
  const [w, h] = size();
  await pad.press(ABS, HAT_X, 1);
  await are(false, 'the cross hides them');
  shot('ds-controller');
  // On this shape L lies on the touch screen, the lower half of the picture.
  const lower = { top: Math.min(w * 1.5, h) / 2, wide: Math.min(w, h / 1.5) };
  check(keys.L.y > lower.top && keys.L.y < lower.top + lower.wide * 0.75, 'L was over the touch screen');
  const seen = await touchAt(keys.L.x, keys.L.y);
  // The colour that most of that screen has: the program writes words on it too.
  const colours = new Map();
  for (let x = 0.3; x < 0.9; x += 0.03)
    for (let y = 0.1; y < 0.6; y += 0.03) {
      const c = seen.at(Math.round(w * x), Math.round(lower.top + lower.wide * y)).join();
      colours.set(c, (colours.get(c) ?? 0) + 1);
    }
  const [r, , b] = [...colours].sort((p, q) => q[1] - p[1])[0][0].split(',').map(Number);
  console.log('the game drew', r, b, 'for', keys.L.x / w);
  const left = (w - lower.wide) / 2;
  check(b > 235 && near((r / 255) * 31 * 8 + 4, ((keys.L.x - left) / lower.wide) * 256, 14), 'the game gets the touch where the button was');
  await are(false, 'and the buttons stay away');
  place = undefined; // L is elsewhere
  await turn(1);
  await are(false, 'also when the console is turned');
  shot('ds-controller-sideways');
  await turn(0);
  place = keys.L;
  await are(false, 'and turned back');
  await touchAt(w / 2, lower.top / 2);
  await are(true, 'a touch on the other screen brings them back');
  shot('ds-touch');
  console.log('The on-screen buttons leave when there is a controller.');
} catch (e) {
  failed = e;
  console.log(String(e.stack ?? e));
  try {
    shot('failed');
    console.log('On the screen:', screen().map(([t]) => t).join(' | '));
    console.log(sh('dumpsys input | grep -A12 "Retrodex test pad" | head -40'));
  } catch {}
  console.log(adb('logcat', '-b', 'crash', '-d').split('\n').slice(-80).join('\n'));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /Handheld|FATAL|uinput/i.test(l)).slice(-60).join('\n'));
}
await pad?.unplug();
sh('wm size reset; wm density reset');
process.exit(failed ? 1 : 0);
