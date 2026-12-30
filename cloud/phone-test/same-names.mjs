/**
 * Games whose folder inside the zip has the same name ("Game"): each keeps its
 * own saves. Two were installed by an older Retrodex, which let them share, and
 * must both go on; then one more is added, then another version of the first.
 *   node cloud/phone-test/same-names.mjs app.apk
 */
import { APP, adb, find, install, sh, shot, tap, wait } from './phone.mjs';
import { en, FILES, importZip, makeZip, plays, saveOf } from './small-game.mjs';

const start = (top) => sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath '${FILES}/games/${top}/Game'`);
const folders = () => Object.fromEntries(sh(`cat ${FILES}/save-folders.txt`).trim().split('\n').map((l) => l.trim().split('\t')));
function same(what, got, wanted) {
  if (JSON.stringify(got) !== JSON.stringify(wanted)) throw new Error(`${what}: ${JSON.stringify(got)}, not ${JSON.stringify(wanted)}`);
  console.log('ok:', what);
}
async function play(top, folder, text) {
  start(top);
  await plays(folder, text);
  await wait(6000);
  sh(`am force-stop ${APP}`);
  // Android is still closing the old one: a game started at once was closed with it.
  await wait(2500);
}
/** Added from the app; the Library is then on screen. */
async function add(name, title) {
  makeZip(name, 'Game', title);
  await importZip(name);
  for (const end = Date.now() + 90_000; !folders()[name]; await wait(1000)) if (Date.now() > end) throw new Error('Not added: ' + name);
}

await install(process.argv[2]);
try {
  const owner = sh(`stat -c %U ${FILES}`).trim();
  for (const top of ['Blue', 'Red']) {
    makeZip(top, 'Game');
    sh(`mkdir -p ${FILES}/games/${top}; unzip -q -o /sdcard/Download/${top}.zip -d ${FILES}/games/${top}`);
  }
  sh(`mkdir -p ${FILES}/saves/Game ${FILES}/save-backups/Game/1700000000000; rm -f ${FILES}/save-folders.txt`);
  sh(`printf 'plays 4' > ${FILES}/saves/Game/Game.rxdata; printf 'plays 3' > ${FILES}/save-backups/Game/1700000000000/Game.rxdata`);
  sh(`chown -R ${owner}:${owner} ${FILES}; restorecon -R ${FILES}`);

  // Opening the app is enough.
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await wait(10_000);
  same('folders', folders(), { Blue: 'Game', Red: 'Game 2' });
  same('both go on', [saveOf('Game'), saveOf('Game 2')], ['plays 4', 'plays 4']);
  same('safety copies', sh(`cat "${FILES}/save-backups/Game 2/1700000000000/Game.rxdata"`), 'plays 3');
  sh(`am force-stop ${APP}`);
  await play('Red', 'Game 2', 'plays 5');
  await play('Red', 'Game 2', 'plays 6');
  same('the other did not move', saveOf('Game'), 'plays 4');
  await play('Blue', 'Game', 'plays 5');

  await add('Green', 'Green');
  await wait(3000);
  shot('green');
  sh(`am force-stop ${APP}`);
  same('a third game starts with nothing', [folders().Green, saveOf('Game 3')], ['Game 3', '']);
  await play('Green', 'Game 3', 'plays 1');

  // Another version of Red: the app offers to go on from there.
  await add('Red v2', 'Red');
  await find(en.library.keptYes, 90);
  shot('red-v2');
  await tap(en.library.keptYes);
  await wait(4000);
  sh(`am force-stop ${APP}`);
  await play('Red v2', 'Game 4', 'plays 7');
  same('everyone at their point', ['Game', 'Game 2', 'Game 3', 'Game 4'].map(saveOf), ['plays 5', 'plays 6', 'plays 1', 'plays 7']);
} catch (e) {
  console.log(`FAILED ${e.stack}`);
  shot('failed');
  console.log(sh(`cat ${FILES}/save-folders.txt; find ${FILES}/saves ${FILES}/save-backups; tail -c 3000 ${FILES}/.engine-stderr 2>/dev/null || true`));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /mkxp|ReactNativeJS|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  process.exit(1);
}
process.exit(0);
