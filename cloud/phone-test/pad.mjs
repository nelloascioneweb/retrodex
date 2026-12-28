/**
 * "Button layout" on an emulator: the player moves and enlarges the on-screen
 * buttons of an RPG Maker, a GBA and a DS game (both ways up), saves, plays,
 * comes back, and puts them back as they were. Also the speed button.
 *   node cloud/phone-test/pad.mjs app.apk hello.gba RetrodexDS.nds
 * (.github/workflows/cloud-android.yml)
 */
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { back, check, drag, isOpen, menu, near, saved, settled, size, words } from './pad-tools.mjs';
import { APP, adb, find, install, screen, sh, shot, tap, wait } from './phone.mjs';

const { scripts } = await import('../../desktop/test/zip.mjs');
const [apk, gba, nds] = process.argv.slice(2);
const FILES = `/data/data/${APP}/files`;
const GAMES = `${FILES}/games`;
// The DS core writes ARM code as it runs: a computer that only imitates an ARM phone closes the app.
const NO_JIT = " --es variables 'melonds_jit_enable=disabled'";

/**
 * One type of game, from its first start: `move` the button A (or another) by
 * [dx, dy] in tenths of the shorter side.
 */
async function trial(kind, order, count, open) {
  console.log(`--- ${kind}`);
  await open();
  const home = await settled(order, count);
  const [w, h] = size();
  const unit = Math.min(w, h) / 10;
  shot(`${kind}-home`);

  const ds = kind.startsWith('ds-');
  await menu(ds ? words.pad_screens_title : words.pad_title, kind === 'rpg');
  await find(words.pad_save);
  // The page of a DS game opens on its screens (screens.mjs).
  if (ds) await tap(words.pad_tab_buttons);
  await wait(800);
  shot(`${kind}-editor`);

  // A new place for A: up and towards the middle, with a finger. Upright, the
  // letters must go all the way over L and R to have the room to grow.
  const a = home.A;
  // In a GBA game the quick load button stands above A: less far up, to leave A the room to grow.
  const to = [a.x - 0.6 * unit, a.y - (kind === 'ds-portrait' ? 4.8 : kind === 'gba' ? 0.7 : 1.1) * unit];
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
/** The two buttons of the quick state mirror each other, as L and R do. */
const mirrored = (b, how) => check(near(b.SAVE.y, b.LOAD.y, 2) && near(b.SAVE.w, b.LOAD.w, 2) && near(b.SAVE.x + b.LOAD.x, b.L.x + b.R.x, 3), `${how}: save and load mirror each other`);
const press = async (b, name) => {
  sh(`input motionevent DOWN ${Math.round(b.x)} ${Math.round(b.y)}`);
  await wait(1200);
  if (name) shot(name);
  sh(`input motionevent UP ${Math.round(b.x)} ${Math.round(b.y)}`);
  await wait(400);
};
async function restore(kind, order, count, home) {
  await menu(kind.startsWith('ds-') ? words.pad_screens_restore_menu : words.pad_restore_menu, kind === 'rpg');
  await tap(words.pad_restore);
  await wait(1500);
  check(saved(kind) === '', 'nothing is saved any more');
  const again = await settled(order, count);
  for (const [k, b] of Object.entries(home)) if (!near(again[k].x, b.x, 2) || !near(again[k].y, b.y, 2) || !near(again[k].w, b.w, 2)) throw new Error(`${k}: ${JSON.stringify(b)} -> ${JSON.stringify(again[k])}`);
  console.log('ok: every button is back in its place');
  shot(`${kind}-restored`);
}
/** The button 1x: a touch each for 2x and 3x (Android's log says how fast the game really went), then 1x again. */
async function faster(kind, b, measure) {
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
  // This computer imitates the screen too and draws a few pictures a second, far from
  // the console's speed: what counts is that the game runs more at 3x than at 2x.
  if (measure) check(said[1][1] > said[0][1] * 1.1, '3x is faster than 2x');
}
/**
 * The quick state: four touches of its save button keep the last three, the load
 * button keeps the moment before it, and the menu (from its own button) undoes it.
 */
async function quick(kind, b) {
  const files = () =>
    sh(`find ${FILES}/saves -name 'rapid-*.state' -o -name 'before-load.state'`).trim().split('\n').filter(Boolean).map((f) => f.split('/').pop()).sort().join();
  const touch = async (k) => {
    sh(`input tap ${Math.round(k.x)} ${Math.round(k.y)}`);
    await wait(3000);
  };
  check(files() === '', 'no quick state before the first touch');
  await touch(b.LOAD);
  check(files() === '', 'the load button does nothing without a quick state');
  for (let i = 0; i < 4; i++) await touch(b.SAVE);
  shot(`${kind}-quick-saved`);
  check(files() === 'rapid-1.state,rapid-2.state,rapid-3.state', 'four saves keep the last three');
  await touch(b.LOAD);
  shot(`${kind}-quick-loaded`);
  check(files() === 'before-load.state,rapid-1.state,rapid-2.state,rapid-3.state', 'a load keeps the moment before it');

  await touch(b.MENU);
  shot(`${kind}-menu`);
  const list = screen().map(([t]) => t);
  check(list.includes(words.emu_continue) && list.includes(words.emu_undo_load), 'the menu button opens the menu, with the undo');
  await tap(words.emu_load_state);
  await wait(1500);
  shot(`${kind}-quick-list`);
  const names = screen().map(([t]) => t);
  check(names.includes(words.emu_slot_quick) && [1, 2].every((n) => names.includes(words.emu_slot_quick_before.replace('%1$d', n))), 'the three quick states are in the list');
  await back();
  if (screen().some(([t]) => t === words.emu_continue)) await tap(words.emu_continue);
  await menu(words.emu_undo_load);
  await wait(3000);
  shot(`${kind}-undone`);
  await touch(b.MENU);
  check(!screen().some(([t]) => t === words.emu_undo_load), 'the undo is used once');
  await back();
  await menu(words.emu_quick_keys_on);
  await wait(1500);
}
const kill = async () => {
  sh(`am force-stop ${APP}`);
  await wait(2500);
};

const RPG = ['+', 'A', 'B', 'X', 'Y', 'L', 'R', 'SELECT', 'START', 'SPEED'];
const GBA = ['L', 'R', '+', 'A', 'B', 'SELECT', 'START', 'SPEED', 'MENU', 'SAVE', 'LOAD'];
const DS_UP = ['L', 'R', '+', 'X', 'Y', 'A', 'B', 'SELECT', 'START', 'SPEED', 'MENU', 'SAVE', 'LOAD'];
const DS_SIDE = ['L', 'R', 'SELECT', 'START', 'SWAP', '+', 'X', 'Y', 'A', 'B', 'SPEED', 'MENU', 'SAVE', 'LOAD'];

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
  let t = await trial('rpg', RPG, 10, rpg);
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
  const again = await settled(RPG, 10);
  check(near(again.A.x, t.now.A.x, 2) && near(again.A.y, t.now.A.y, 2), 'A is still there after a new start');
  await press(again['+'], null);
  await faster('rpg', again.SPEED, true);
  await restore('rpg', RPG, 10, t.home);
  await kill();

  // ------------------------------------------------------------------ GBA
  t = await trial('gba', GBA, 11, rom('PadGba', 'game.gba', 'gba'));
  mirrored(t.home, 'gba');
  await faster('gba', t.now.SPEED, true);
  await quick('gba', t.now);
  await settled(GBA, 9);
  await menu(words.emu_quick_keys_off);
  await settled(GBA, 11);
  await restore('gba', GBA, 11, t.home);
  await kill();

  // ------------------------------------------------------------------- DS
  const turn = async (r) => {
    sh(`settings put system accelerometer_rotation 0; settings put system user_rotation ${r}`);
    await wait(4000);
  };
  await turn(0);
  t = await trial('ds-portrait', DS_UP, 13, rom('PadDs', 'game.nds', 'nds'));
  mirrored(t.home, 'ds-portrait');
  await press(t.now.A, 'ds-portrait-press');
  // This computer imitates an ARM phone, without the JIT: how fast a DS game goes here says nothing.
  await faster('ds-portrait', t.now.SPEED, false);
  const side = await trial('ds-landscape', DS_SIDE, 14, () => turn(1));
  mirrored(side.home, 'ds-landscape');
  await press(side.now.A, 'ds-landscape-press');

  // Turned with the page open: each way up keeps what was moved, and one "Save" saves both.
  await menu(words.pad_screens_title);
  await find(words.pad_save);
  await tap(words.pad_tab_buttons);
  let hold = await drag([side.now.B.x, side.now.B.y], [side.now.B.x - 60, side.now.B.y + 10]);
  await hold();
  await turn(0);
  await find(words.pad_save);
  shot('ds-turned-page');
  // Upwards: at its right stands the quick save button.
  hold = await drag([t.now.L.x, t.now.L.y], [t.now.L.x + 5, t.now.L.y - 90]);
  await hold();
  await back();
  await find(words.pad_save_ask);
  shot('ds-ask');
  await tap(words.pad_save);
  await wait(1500);
  console.log('saved:', saved('ds-portrait'), '/', saved('ds-landscape'));
  check(/(^|;)L:/.test(saved('ds-portrait')) && /(^|;)B:/.test(saved('ds-landscape')), 'both ways up are saved');
  await restore('ds-portrait', DS_UP, 13, t.home);
  check(saved('ds-landscape') !== '', 'the other way up keeps its buttons');
  await turn(1);
  await restore('ds-landscape', DS_SIDE, 14, side.home);

  // A less wide screen: the swap button must not go under SELECT.
  await kill();
  sh('wm size 1080x1920');
  await wait(4000);
  await rom('PadDs', 'game.nds', 'nds')();
  await turn(0);
  await turn(1);
  const short = await settled(DS_SIDE, 14);
  mirrored(short, 'ds-landscape 16:9');
  shot('ds-landscape-16-9');
  check(short.SWAP.y - short.SWAP.h / 2 >= short.SELECT.y + short.SELECT.h / 2, 'on a 16:9 screen nothing is over SELECT');
  await turn(0);
  sh('wm size 1600x2560; wm density 320');
  await wait(4000);
  await turn(1);
  mirrored(await settled(DS_SIDE, 14), 'ds-landscape tablet');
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
