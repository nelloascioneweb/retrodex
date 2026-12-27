/**
 * "Button and screen layout" opened from the Settings, without a game, on an
 * emulator: the page comes for RPG Maker, GBA and DS games around a picture
 * in place of the game, upright or sideways as "Games screen" says (a DS turns
 * with the phone), what is saved there is what a game then uses, and closing
 * the page goes back to the Settings.
 *
 * Run after upright.mjs, which installs the app and leaves a game (PadTest)
 * in the Library:
 *   node cloud/phone-test/pad-setup.mjs
 * (.github/workflows/cloud-android.yml)
 */
import { readFileSync } from 'node:fs';
import { back, check, drag, isOpen, saved, settled, size, words } from './pad-tools.mjs';
import { APP, adb, find, go, screen, sh, shot, tap, wait } from './phone.mjs';

const en = JSON.parse(readFileSync(new URL('../../src/i18n/locales/en.json', import.meta.url), 'utf8'));
const FILES = `/data/data/${APP}/files`;
const RPG = ['+', 'A', 'B', 'X', 'Y', 'L', 'R', 'SELECT', 'START', 'SPEED'];
const isUpright = () => {
  const [w, h] = size();
  return h > w;
};
const turn = async (r) => {
  sh(`settings put system accelerometer_rotation 0; settings put system user_rotation ${r}`);
  await wait(4000);
};
const top = () => sh('dumpsys activity top | grep ACTIVITY | tail -1');
const says = (word) => screen().some(([t]) => t === word);
/** From the Settings: the choice of "Games screen", then the page for this kind of games. */
const open = async (upright, kind) => {
  await tap(upright ? en.settings.gamesUpright : en.settings.gamesSideways);
  // One tap: a second one folds the kinds away again. The page scrolls to show them.
  await tap(en.settings.padSetup);
  await tap(en.settings.padSetupKind[kind], 12);
  await find(words.pad_save);
  await wait(1500);
};
/** Back in the Settings, with the kinds folded away again. */
const closed = async (what) => {
  await find(en.settings.padSetup, 20);
  check(!says(en.settings.padSetupKind.rpg), what);
};

let failed;
try {
  sh(`am force-stop ${APP}; rm -f ${FILES}/pad/*-portrait*.txt ${FILES}/pad/ds-*.txt`);
  await turn(0);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await go(en.tabs.settings, en.settings.gamesScreen);
  // The button is under the choice: lower on the page.
  for (let i = 0; i < 4 && !says(en.settings.padSetup); i++) {
    const [w, h] = size();
    sh(`input swipe ${w / 2} ${Math.round(h * 0.7)} ${w / 2} ${Math.round(h * 0.45)} 400`);
    await wait(800);
  }
  const sideways = saved('rpg');

  // ------------------------------------------------- RPG Maker, upright
  console.log('--- rpg upright');
  await open(true, 'rpg');
  shot('setup-rpg-upright');
  check(top().includes('PadSetupActivity') && isUpright(), 'the page of RPG games opens upright, without a game');
  check(says(words.pad_tab_screen), 'with the tab of the picture');
  const [w] = size();
  const home = await settled(RPG, 10);
  await tap(words.pad_tab_buttons);
  await wait(800);
  // A little to the left, where nothing is: A, B, X and Y go together, and over R they would be sent back.
  let drop = await drag([home.A.x, home.A.y], [home.A.x - 0.04 * w, home.A.y]);
  await drop('setup-rpg-dragging');
  await tap(words.pad_save);
  await wait(2500);
  await closed('saving goes back to the Settings');
  console.log('saved:', saved('rpg-portrait'));
  check(/(^|;)A:/.test(saved('rpg-portrait')), 'the button is saved for upright');
  check(saved('rpg') === sideways, 'what was saved sideways is as it was');

  // The game has it there.
  sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath ${FILES}/games/PadTest --ez upright true`);
  await wait(20_000);
  const game = await settled(RPG, 10);
  shot('setup-rpg-game');
  console.log('A:', JSON.stringify(home.A), JSON.stringify(game.A));
  check(game.A.x < home.A.x - 0.02 * w && Math.abs(game.A.y - home.A.y) < 0.02 * w, 'a game then has the button where it was put');
  check(Math.abs(game.B.x - game.A.x - (home.B.x - home.A.x)) < 3, 'with B, X and Y beside it as before');
  check(Math.abs(game.L.x - home.L.x) < 3 && Math.abs(game.L.y - home.L.y) < 3, 'and the others where the page showed them');
  sh(`am force-stop ${APP}; rm -f ${FILES}/pad/rpg-portrait*.txt`);
  await wait(2500);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await go(en.tabs.settings, en.settings.gamesScreen);
  for (let i = 0; i < 4 && !says(en.settings.padSetup); i++) {
    const [, h] = size();
    sh(`input swipe ${w / 2} ${Math.round(h * 0.7)} ${w / 2} ${Math.round(h * 0.45)} 400`);
    await wait(800);
  }

  // ------------------------------------------------ RPG Maker, sideways
  console.log('--- rpg sideways');
  // upright.mjs wrote the sideways places by hand, not as the page writes them: with those
  // the page rightly asks to save on the way out. Set aside while Back is tried.
  sh(`cd ${FILES}/pad && mv rpg.txt rpg.kept && mv gba.txt gba.kept`);
  await open(false, 'rpg');
  shot('setup-rpg-sideways');
  check(top().includes('PadSetupActivity') && !isUpright(), 'sideways when the Settings say so');
  check(!says(words.pad_tab_screen), 'with the buttons only');
  check(Object.keys(await settled(RPG, 10)).length === 10, 'all ten of them');
  await back();
  await wait(2500);
  check(isUpright(), 'Back closes a page where nothing was moved');
  await closed('and goes back to the Settings');

  // ------------------------------------------------------- GBA, upright
  console.log('--- gba upright');
  await open(true, 'gba');
  shot('setup-gba-upright');
  check(top().includes('HandheldActivity') && isUpright(), 'the page of GBA games opens upright, without a game');
  check(says(words.pad_tab_screen), 'with the tab of the picture');
  // The picture, lower.
  const [, h] = size();
  // It is in the middle of the room above the buttons: its own middle is near 0.4 of the height.
  drop = await drag([w / 2, h * 0.4], [w / 2, h * 0.4 + 120]);
  await drop('setup-gba-dragging');
  await tap(words.pad_save);
  await wait(2500);
  await closed('saving goes back to the Settings');
  console.log('saved:', saved('gba-portrait-screens'));
  check(/^upper:/.test(saved('gba-portrait-screens')), 'the picture is saved for upright');
  sh(`rm -f ${FILES}/pad/gba-portrait*.txt`);

  // ------------------------------------------------------- GBA, sideways
  console.log('--- gba sideways');
  await open(false, 'gba');
  shot('setup-gba-sideways');
  check(top().includes('HandheldActivity') && !isUpright(), 'sideways when the Settings say so');
  await back();
  await wait(2500);
  await closed('Back goes to the Settings');
  sh(`cd ${FILES}/pad && mv rpg.kept rpg.txt && mv gba.kept gba.txt`);

  // ------------------------------------------------------------------ DS
  console.log('--- ds');
  await open(true, 'ds');
  shot('setup-ds-upright');
  check(top().includes('HandheldActivity') && isUpright(), 'the page of DS games opens as the phone is held');
  check(says(words.pad_tab_screens), 'with the tab of the two screens');
  await turn(1);
  shot('setup-ds-sideways');
  check(isOpen() && !isUpright(), 'and turns with the phone, whatever the Settings say');
  await turn(0);
  check(isOpen() && isUpright(), 'both ways');
  await back();
  await wait(2500);
  await closed('Back goes to the Settings');
  check(saved('rpg') === sideways, 'what was saved before all this is as it was');
  console.log('The Settings open "Button and screen layout" without a game.');
} catch (e) {
  failed = e;
  console.log(String(e.stack ?? e));
  try {
    shot('setup-failed');
    console.log('On the screen:', screen().map(([t]) => t).join(' | '));
  } catch {}
  console.log(top());
  console.log(adb('logcat', '-b', 'crash', '-d').split('\n').slice(-120).join('\n'));
}
await turn(0);
process.exit(failed ? 1 : 0);
