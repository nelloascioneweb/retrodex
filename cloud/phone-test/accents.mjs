/**
 * Games whose folder has accents ("Ópalo V2.10"), picked as a zip in the app
 * and played. Before engine 0.1.19 the first require called itself until the
 * stack ended: some phones closed the game, others (this emulator too) went on
 * without Zlib and with errors on such paths. Saves already on the phone must
 * go on, and a game without accents must work as always.
 *   node cloud/phone-test/accents.mjs app.apk
 */
import { APP, adb, find, install, sh, shot, tap, wait } from './phone.mjs';
import { en, FILES, importZip, makeZip, PLAY, plays } from './small-game.mjs';

// The app sees the save that is already there, and asks.
const RESUME = en.library.keptYes;
const GAMES = ['Ópalo V2.10', 'Pokémon Añil çüß', 'Plain Game'];

async function add(game) {
  makeZip(game);
  await importZip(game);
  await find(RESUME, 90);
  const ini = sh(`find ${FILES}/games -name Game.ini`).split('\n').find((l) => l.trim().endsWith(`/${game}/Game.ini`));
  if (!ini) throw new Error('The folder has another name: ' + sh(`find ${FILES}/games -name Game.ini`));
  return ini.trim().replace(/\/Game\.ini$/, '');
}

let failed = 0;
await install(process.argv[2]);
for (const game of GAMES) {
  try {
    console.log('--- ' + game);
    sh('logcat -c -b all');
    // A save that is there already (from a computer, or an older app).
    const owner = sh(`stat -c %U ${FILES}`).trim();
    sh(`mkdir -p "${FILES}/saves/${game}"; printf 'plays 4' > "${FILES}/saves/${game}/Game.rxdata"; chown -R ${owner}:${owner} ${FILES}/saves; restorecon -R ${FILES}/saves`);
    const folder = await add(game);
    console.log('imported in', folder);
    await tap(RESUME);
    await tap(en.cloud.ok);
    await tap(PLAY);
    await plays(game, 'plays 5');
    await wait(6000);
    sh(`am force-stop ${APP}`);
    sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath '${folder}'`);
    await plays(game, 'plays 6');
    if (/Could not load Zlib/.test(adb('logcat', '-d'))) throw new Error('The engine could not load Zlib');
  } catch (e) {
    failed++;
    console.log(`FAILED ${game}: ${e.stack}`);
    shot('failed');
    console.log(sh(`tail -c 6000 ${FILES}/.engine-stderr 2>/dev/null || true`).split('\n').slice(0, 60).join('\n'));
    console.log(adb('logcat', '-d').split('\n').filter((l) => /mkxp|ReactNativeJS|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  }
  shot(game.replace(/[^\w]/g, '_'));
  await wait(3000);
  sh(`am force-stop ${APP}`);
}
process.exit(failed ? 1 : 0);
