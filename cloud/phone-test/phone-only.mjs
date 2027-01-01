/**
 * What the app shows only on a phone, touched one after the other: a zip copied
 * by hand into the folder of the games, the switch of the speed in the
 * Settings, and an import on a phone with little space left.
 *   node cloud/phone-test/phone-only.mjs app.apk
 */
import { check } from './pad-tools.mjs';
import { APP, adb, find, install, screen, sh, shot, tap, wait } from './phone.mjs';
import { en, FILES, importZip, makeZip, PLAY } from './small-game.mjs';

// Where a game is copied by hand, over USB: what a phone shows as Android/data.
const BY_HAND = `/data/media/0/Android/data/${APP}/files/games`;
const games = () => sh(`find ${FILES}/games ${BY_HAND} -name Game.ini`).trim();
async function start() {
  sh(`am force-stop ${APP}`);
  await wait(2500);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await wait(8000);
  if (screen().some(([t]) => t === en.guide.skip)) {
    await tap(en.guide.skip);
    await tap(en.guide.ok);
  }
}
/** The switch with this name: is it on? */
function isOn(name) {
  sh('uiautomator dump /sdcard/ui.xml');
  const node = sh('cat /sdcard/ui.xml').match(/<node [^>]*>/g).find((n) => n.includes(`content-desc="${name}"`));
  return node && node.includes('checked="true"');
}
async function speedSwitch() {
  await tap(en.tabs.settings, 60);
  for (let i = 0; i < 10; i++) {
    if (screen().some(([t]) => t === en.settings.speedBody)) return;
    sh('input swipe 500 1500 500 900 400');
    await wait(1200);
  }
  throw new Error('No switch of the speed in the Settings');
}

await install(process.argv[2]);
try {
  console.log('--- a zip copied by hand');
  makeZip('By Hand');
  const owner = sh(`stat -c %U ${FILES}`).trim();
  // The app makes the folder at its first start; the file is the app's own there.
  sh(`mv "/sdcard/Download/By Hand.zip" ${BY_HAND}/; chown ${owner}:$(stat -c %G ${BY_HAND}) "${BY_HAND}/By Hand.zip"; restorecon "${BY_HAND}/By Hand.zip"`);
  console.log(sh(`ls -l ${BY_HAND}`).trim());
  await start();
  await find(en.library.extract, 60);
  shot('extract');
  await tap(en.library.extract);
  await find(PLAY, 90);
  check(/By Hand/.test(games()), 'the game is in its folder');
  check(!sh(`ls ${BY_HAND}`).includes('.zip'), 'the zip is gone');

  console.log('--- the switch of the speed');
  await speedSwitch();
  shot('speed');
  const before = isOn(en.settings.speedSend);
  await tap(en.settings.speedSend);
  check(isOn(en.settings.speedSend) === !before, 'the switch turns');
  await start();
  await speedSwitch();
  check(isOn(en.settings.speedSend) === !before, 'and stays as it was left');

  console.log('--- a phone with little space');
  makeZip('Little Space');
  await start();
  // Full only once the file is chosen: the phone's own file window does not open
  // without space.
  await importZip('Little Space', () => {
    // As the app counts it: the system keeps a part of the space from the apps.
    const uid = sh(`stat -c %u ${FILES}`).trim();
    const free = () => Number(sh(`su ${uid} df -k ${FILES}`).trim().split('\n').at(-1).trim().split(/\s+/)[3]);
    // The app wants 100 MB more than the game; this leaves 70.
    sh(`fallocate -l ${(free() - 70 * 1024) * 1024} /data/local/tmp/full`);
    console.log(`${free()} KB free for the app`);
  });
  await find(en.add.spaceTitle, 30);
  shot('space');
  await tap(en.library.cancel);
  await wait(1500);
  check(!/Little Space/.test(games()), 'nothing is added after "Cancel"');
  await tap(en.add.import);
  await tap(en.add.spaceAnyway, 30);
  for (const end = Date.now() + 90_000; !/Little Space/.test(games()); await wait(1500)) if (Date.now() > end) throw new Error('The game was not added');
  console.log('ok: the game is added all the same');
} catch (e) {
  console.log(`FAILED ${e.stack}`);
  shot('failed');
  console.log(adb('logcat', '-d').split('\n').filter((l) => /Retrodex|ReactNativeJS|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  process.exit(1);
} finally {
  sh('rm -f /data/local/tmp/full');
}
process.exit(0);
