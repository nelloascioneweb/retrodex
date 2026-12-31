/**
 * Games with the phone upright (Settings, "Games screen") on an emulator: an
 * RPG Maker game and a GBA one open upright and stay so, with the picture above
 * the buttons and in the shape of the game; the player moves and resizes the
 * picture and a button, saves, comes back, restores. What was saved sideways
 * stays as it was, a DS game still turns, and the choice in Settings reaches
 * the game.
 *   node cloud/phone-test/upright.mjs app.apk hello.gba RetrodexDS.nds
 * (.github/workflows/cloud-android.yml)
 */
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { check, drag, isOpen, menu, near, saved, settled, size, words } from './pad-tools.mjs';
import { APP, adb, find, go, install, screen, sh, shot, tap, wait } from './phone.mjs';

const { scripts } = await import('../../desktop/test/zip.mjs');
const en = JSON.parse(readFileSync(new URL('../../src/i18n/locales/en.json', import.meta.url), 'utf8'));
const [apk, gba, nds] = process.argv.slice(2);
const FILES = `/data/data/${APP}/files`;
const GAMES = `${FILES}/games`;
const NO_JIT = " --es variables 'melonds_jit_enable=disabled'";
const RPG = ['+', 'A', 'B', 'X', 'Y', 'L', 'R', 'SELECT', 'START', 'SPEED'];
const GBA = ['L', 'R', '+', 'A', 'B', 'SELECT', 'START', 'SPEED', 'MENU', 'SAVE', 'LOAD'];
const DS_SIDE = ['L', 'R', 'SELECT', 'START', 'SWAP', 'MENU', 'SAVE', 'LOAD', '+', 'X', 'Y', 'A', 'B', 'SPEED'];
// What a player had saved sideways before this version: it must not change.
const SIDEWAYS = { rpg: 'A:1:1:40:60:120', gba: 'B:1:1:50:40:110' };

/** The box of the game's picture (pad.rb paints it one colour) in a picture of the phone. */
function picture() {
  const raw = execFileSync('adb', ['exec-out', 'screencap'], { maxBuffer: 1 << 26 });
  const [w, h] = [raw.readUInt32LE(0), raw.readUInt32LE(4)];
  const from = raw.length - w * h * 4;
  const cols = new Uint32Array(w);
  const rows = new Uint32Array(h);
  for (let y = 0, i = from; y < h; y++)
    for (let x = 0; x < w; x++, i += 4)
      if (near(raw[i], 91, 12) && near(raw[i + 1], 63, 12) && near(raw[i + 2], 217, 14)) {
        cols[x]++;
        rows[y]++;
      }
  // The buttons over the picture and its words leave holes; a stray pixel is no edge.
  const span = (n) => {
    const least = Math.max(...n) * 0.3;
    return [n.findIndex((v) => v > least), n.findLastIndex((v) => v > least) + 1];
  };
  const [x, right] = span(cols);
  const [y, bottom] = span(rows);
  return { x, y, w: right - x, h: bottom - y };
}
const text = (b) => `${b.x},${b.y} ${b.w}x${b.h}`;
const isUpright = () => {
  const [w, h] = size();
  return h > w;
};
const kill = async () => {
  sh(`am force-stop ${APP}`);
  await wait(2500);
};
const turn = async (r) => {
  sh(`settings put system accelerometer_rotation 0; settings put system user_rotation ${r}`);
  await wait(4000);
};
const rpg = (folder, upright) => async () => {
  sh('logcat -c');
  sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath ${GAMES}/${folder}${upright ? ' --ez upright true' : ''}`);
  await wait(25_000);
  // The page of the controls, at the first start.
  const [w, h] = size();
  for (let i = 0; i < 3; i++) {
    sh(`input swipe ${w / 2} ${h * 0.3} ${w / 2} ${h * 0.3} 200`);
    await wait(3000);
  }
};
/** The sizes the picture had since the game was started, as SDL wrote them. */
const sizes = () => adb('logcat', '-d', '-s', 'SDL').split('\n').map((l) => /Window size: (\d+x\d+)/.exec(l)?.[1]).filter(Boolean);
/**
 * A 4:3 game has its place before SDL makes its window: whole screen first and
 * the place after, the change could be lost and the game was cut.
 */
const oneSize = (p, what) => {
  const all = sizes();
  console.log('sizes:', all.join(' '));
  const right = (v) => near(Number(v.split('x')[0]), p.w) && near(Number(v.split('x')[1]), p.h);
  check(all.length > 0 && all.every(right), `${what}: the picture has its size from the first moment`);
};
const rom = (folder, file, system, upright) => async () => {
  sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath ${GAMES}/${folder} --es rom ${GAMES}/${folder}/${file} --es system ${system} --es title Test${upright ? ' --ez upright true' : ''}${system === 'nds' ? NO_JIT : ''}`);
  await wait(15_000);
};
const pressed = (folder) => sh(`cat "${FILES}/saves/${folder}/pressed.txt" 2>/dev/null || true`).trim().split('\n');
const press = async (b) => {
  sh(`input motionevent DOWN ${Math.round(b.x)} ${Math.round(b.y)}`);
  await wait(1200);
  sh(`input motionevent UP ${Math.round(b.x)} ${Math.round(b.y)}`);
  await wait(1400);
};
/** Every button whole on the screen, none over another. */
function apart(buttons, w, h) {
  const all = Object.entries(buttons);
  for (const [k, b] of all) check(b.x - b.w / 2 >= -1 && b.x + b.w / 2 <= w + 1 && b.y - b.h / 2 >= -1 && b.y + b.h / 2 <= h + 1, `${k} is on the screen`);
  // The cross is its two arms: SELECT sits in the corner they leave free, as under a DS.
  const parts = (k, b) => (k === '+' ? [{ ...b, h: b.h / 3 }, { ...b, w: b.w / 3 }] : [b]);
  const meet = (a, b) => Math.abs(a.x - b.x) < (a.w + b.w) / 2 - 2 && Math.abs(a.y - b.y) < (a.h + b.h) / 2 - 2;
  for (const [k, a] of all)
    for (const [j, b] of all)
      if (k < j && parts(k, a).some((p) => parts(j, b).some((q) => meet(p, q)))) {
        // Round buttons side by side in a diamond: their boxes meet at the corners, they do not.
        const round = k !== '+' && j !== '+' && a.w === a.h && b.w === b.h && Math.hypot(a.x - b.x, a.y - b.y) >= (a.w + b.w) / 2 - 2;
        if (!round) throw new Error(`${k} is over ${j}: ${JSON.stringify(a)} ${JSON.stringify(b)}`);
      }
  console.log('ok: no button is over another');
}

let failed;
try {
  await install(apk);
  const dir = mkdtempSync(join(tmpdir(), 'upright-'));
  const script = readFileSync(new URL('./pad.rb', import.meta.url), 'utf8');
  const game = (name, source) => {
    mkdirSync(join(dir, `${name}/Data`), { recursive: true });
    writeFileSync(join(dir, `${name}/Game.ini`), `[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=${name}\r\n`);
    writeFileSync(join(dir, `${name}/Data/Scripts.rxdata`), scripts(source));
  };
  game('PadTest', script);
  // A game that draws wider (16:9): the picture takes its shape.
  game('PadWide', script.replaceAll('512, 384', '640, 360').replaceAll('0, 150, 512', '0, 150, 640'));
  mkdirSync(join(dir, 'PadGba'));
  writeFileSync(join(dir, 'PadGba/game.gba'), readFileSync(gba));
  mkdirSync(join(dir, 'PadDs'));
  writeFileSync(join(dir, 'PadDs/game.nds'), readFileSync(nds));
  sh(`mkdir -p ${GAMES} ${FILES}/pad`);
  for (const g of ['PadTest', 'PadWide', 'PadGba', 'PadDs']) adb('push', join(dir, g), `${GAMES}/`);
  for (const [kind, layout] of Object.entries(SIDEWAYS)) sh(`echo -n '${layout}' > ${FILES}/pad/${kind}.txt`);
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`chown -R ${owner}:${owner} ${GAMES} ${FILES}/pad; restorecon -R ${GAMES} ${FILES}/pad`);
  await turn(0);

  // ------------------------------------------------- RPG Maker, upright
  console.log('--- rpg upright');
  await rpg('PadTest', true)();
  check(isUpright(), 'the game opens upright');
  const [w, h] = size();
  const home = await settled(RPG, 10);
  shot('rpg-upright');
  apart(home, w, h);
  const at = picture();
  console.log('picture:', text(at), 'on', `${w}x${h}`);
  check(near(at.x, 0) && near(at.w, w), 'the picture is as wide as the phone');
  check(near(at.h, (w * 3) / 4, 6), 'the picture has the shape of the game (4:3)');
  oneSize(at, 'upright');
  check(at.y + at.h <= home.L.y - home.L.h / 2 + 2, 'the picture is above the buttons');
  check(Object.values(home).every((b) => b.y > at.y + at.h), 'every button is under the picture');
  await press(home.A);
  check(pressed('PadTest').some((l) => / C /.test(l)), 'A works upright');

  // Turning the phone changes nothing.
  await turn(1);
  check(isUpright(), 'it stays upright when the phone is turned');
  const turned = picture();
  check(near(turned.y, at.y) && near(turned.w, at.w), 'and the picture stays where it was');
  await turn(0);

  // The page: on the picture first. Down, then smaller by its corner.
  await menu(words.pad_screens_title, true);
  await find(words.pad_save);
  await wait(800);
  shot('rpg-upright-page');
  check(screen().some(([t]) => t === words.pad_tab_screen), 'the page has the tab of the picture');
  let drop = await drag([at.x + at.w / 2, at.y + at.h / 2], [at.x + at.w / 2, at.y + at.h / 2 + 260]);
  await drop('rpg-upright-dragging');
  // The corner is where the picture is now: the page says nothing of it, so from where it was put.
  const corner = [at.x + at.w - 30, at.y + 260 + at.h - 30];
  drop = await drag(corner, [corner[0] - 250, corner[1] - 100]);
  await drop();
  shot('rpg-upright-smaller');
  // A button too, on the other tab.
  await tap(words.pad_tab_buttons);
  await wait(800);
  drop = await drag([home.A.x, home.A.y], [home.A.x - 0.06 * w, home.A.y - 0.2 * w]);
  await drop();
  await tap(words.pad_save);
  await wait(3000);
  check(!isOpen(), 'the page is closed');
  console.log('saved:', saved('rpg-portrait'), '/', saved('rpg-portrait-screens'));
  check(/(^|;)A:/.test(saved('rpg-portrait')), 'the button is saved for upright');
  check(/^upper:/.test(saved('rpg-portrait-screens')), 'the picture is saved for upright');
  check(saved('rpg') === SIDEWAYS.rpg, 'what was saved sideways is as it was');
  await settled(RPG, 10);
  const moved = picture();
  console.log('picture:', text(moved));
  shot('rpg-upright-moved');
  check(moved.y > at.y + 150, 'the picture is lower');
  check(moved.w < at.w - 100 && near(moved.h, (moved.w * 3) / 4, 6), 'and smaller, in the same shape');
  const now = await settled(RPG, 10);
  await press(now.A);
  check(pressed('PadTest').filter((l) => / C /.test(l)).length >= 2, 'the game goes on in its new place');

  // Another start: the same.
  await kill();
  await rpg('PadTest', true)();
  await settled(RPG, 10);
  const again = picture();
  oneSize(again, 'moved');
  check(near(again.x, moved.x) && near(again.y, moved.y) && near(again.w, moved.w), 'the picture is still there after a new start');

  await menu(words.pad_screens_restore_menu, true);
  await find(words.pad_screen_restore_ask);
  await tap(words.pad_restore);
  await wait(3000);
  check(saved('rpg-portrait') === '' && saved('rpg-portrait-screens') === '', 'nothing is saved for upright any more');
  check(saved('rpg') === SIDEWAYS.rpg, 'and sideways is still as it was');
  const back = picture();
  check(near(back.y, at.y) && near(back.w, at.w), 'the picture is back');
  const restored = await settled(RPG, 10);
  check(near(restored.A.x, home.A.x, 2) && near(restored.A.y, home.A.y, 2), 'and so is the button');
  await kill();

  // The same game sideways: as before this version, with what the player had saved.
  console.log('--- rpg sideways');
  await rpg('PadTest', false)();
  check(!isUpright(), 'without the choice the game is sideways');
  const side = await settled(RPG, 10);
  check(side.A.x > size()[0] / 2 && side['+'].x < size()[0] / 2, 'with its buttons at the sides');
  check(saved('rpg') === SIDEWAYS.rpg, 'its saved buttons are untouched');
  const wide = picture();
  check(near(wide.h, Math.min(...size())), 'the picture fills the height, as always');
  shot('rpg-sideways');
  await kill();

  // A wider game: the place takes its shape once the game says its size.
  console.log('--- rpg upright, 16:9');
  await rpg('PadWide', true)();
  await settled(RPG, 10);
  const p169 = picture();
  console.log('picture:', text(p169));
  shot('rpg-upright-16-9');
  check(near(p169.w, w) && near(p169.h, (w * 9) / 16, 6), 'a 16:9 game has a 16:9 picture');
  await kill();

  // A less tall phone and a tablet: still whole, buttons apart.
  // The last one starts held sideways: the first layout is wide, the picture waits for the turn.
  const tablet = 'wm size 1600x2560; wm density 320';
  for (const [name, wm, held] of [['16-9', 'wm size 1080x1920', 0], ['tablet', tablet, 0], ['tablet-sideways', tablet, 1]]) {
    sh(wm);
    await turn(held);
    await rpg('PadTest', true)();
    const b = await settled(RPG, 10);
    const [sw, sh2] = size();
    shot(`rpg-upright-${name}`);
    apart(b, sw, sh2);
    const p = picture();
    console.log(name, 'picture:', text(p), 'on', `${sw}x${sh2}`);
    check(p.w > sw * 0.5 && near(p.h, (p.w * 3) / 4, 8) && p.x >= -1 && p.x + p.w <= sw + 1 && p.y >= -1, `${name}: the picture is whole`);
    oneSize(p, name);
    await kill();
    sh('wm size reset; wm density reset');
    await turn(0);
  }

  // ------------------------------------------------------------------ GBA
  console.log('--- gba upright');
  await rom('PadGba', 'game.gba', 'gba', true)();
  check(isUpright(), 'the GBA game opens upright');
  const gbaHome = await settled(GBA, 11);
  shot('gba-upright');
  apart(gbaHome, w, h);
  await turn(1);
  check(isUpright(), 'it stays upright when the phone is turned');
  await turn(0);
  await menu(words.pad_screens_title);
  await find(words.pad_save);
  await wait(800);
  shot('gba-upright-page');
  // The picture is 3:2, as wide as the phone, in the middle of the room above L and R.
  const room = gbaHome.L.y - gbaHome.L.h / 2;
  drop = await drag([w / 2, room / 2], [w / 2, room / 2 + 200]);
  await drop('gba-upright-dragging');
  await tap(words.pad_save);
  await wait(2500);
  console.log('saved:', saved('gba-portrait-screens'));
  check(/^upper:/.test(saved('gba-portrait-screens')), 'the GBA picture is saved for upright');
  check(saved('gba') === SIDEWAYS.gba, 'what was saved sideways is as it was');
  shot('gba-upright-moved');
  await menu(words.pad_screens_restore_menu);
  await tap(words.pad_restore);
  await wait(2000);
  check(saved('gba-portrait-screens') === '', 'restored');
  await kill();
  await rom('PadGba', 'game.gba', 'gba', false)();
  check(!isUpright(), 'without the choice the GBA game is sideways');
  await settled(GBA, 11);
  await kill();

  // ------------------------------------------------------------------- DS
  console.log('--- ds');
  await rom('PadDs', 'game.nds', 'nds', true)();
  await turn(1);
  check(!isUpright(), 'a DS game still turns with the phone');
  await settled(DS_SIDE, 14);
  await turn(0);
  await kill();

  // ----------------------------------------------- the choice in Settings
  console.log('--- settings');
  // One game in the Library: the one its big button starts.
  sh(`rm -rf ${GAMES}/PadWide ${GAMES}/PadGba ${GAMES}/PadDs`);
  const PLAY = /^\W*(play|continue)\W*$/i;
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await tap(en.guide.skip, 90);
  await tap(en.guide.ok);
  await go(en.tabs.settings, en.settings.gamesScreen);
  shot('settings');
  await tap(en.settings.gamesUpright);
  await wait(1000);
  shot('settings-upright');
  await go(en.tabs.library, PLAY);
  await tap(PLAY);
  await wait(25_000);
  shot('from-settings');
  check(sh('dumpsys activity top').includes('com.mkxpz.MainActivity') && isUpright(), 'the game started from the Library is upright');
  check(Object.keys(await settled(RPG, 10)).length === 10 && near(picture().w, w), 'with its picture above the buttons');
  console.log('Games can be played with the phone upright.');
} catch (e) {
  failed = e;
  console.log(String(e.stack ?? e));
  try {
    shot('failed');
    console.log('On the screen:', screen().map(([t]) => t).join(' | '));
  } catch {}
  console.log(sh('dumpsys activity top | grep -iE "gamepad|PadEditor|SDLSurface|ACTIVITY" | head -40'));
  console.log(adb('logcat', '-b', 'crash', '-d').split('\n').slice(-120).join('\n'));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /mkxp    :|SDL     :|Handheld|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-80).join('\n'));
}
sh('wm size reset; wm density reset');
process.exit(failed ? 1 : 0);
