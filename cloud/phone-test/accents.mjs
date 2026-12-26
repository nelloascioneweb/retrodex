/**
 * Games whose folder has accents ("Ópalo V2.10"), picked as a zip in the app
 * and played: before engine 0.1.19 they closed at the start on every Android
 * phone. Saves already on the phone must go on, and a game without accents
 * must work as always.
 *   node cloud/phone-test/accents.mjs app.apk
 */
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { APP, adb, find, go, has, install, screen, sh, shot, tap, wait } from './phone.mjs';

const { scripts, zip } = await import('../../desktop/test/zip.mjs');
const root = fileURLToPath(new URL('../..', import.meta.url));
const en = JSON.parse(readFileSync(join(root, 'src/i18n/locales/en.json'), 'utf8'));
const tmp = mkdtempSync(join(tmpdir(), 'accents-'));
const FILES = `/data/data/${APP}/files`;
// The app sees the save that is already there, and asks.
const RESUME = en.library.keptYes;
const PLAY = /^\W*(play|continue)\W*$/i;
const GAMES = ['Ópalo V2.10', 'Pokémon Añil çüß', 'Plain Game'];

const saveOf = (game) => sh(`cat "${FILES}/saves/${game}/Game.rxdata" 2>/dev/null || true`).trim();
/** Goes past the page of the controls until the game writes its save. */
async function plays(game, text, seconds = 100) {
  for (const end = Date.now() + seconds * 1000; ; await wait(4000)) {
    const now = saveOf(game);
    if (now === text) break;
    if (now.startsWith('bad')) throw new Error(now);
    if (Date.now() > end) throw new Error(`The save says "${now}", not "${text}"; engine running: ${!!sh(`pidof ${APP}:engine || true`).trim()}`);
    const [, w, h] = /cur=(\d+)x(\d+)/.exec(sh('dumpsys window displays')).map(Number);
    if (sh(`pidof ${APP}:engine || true`).trim()) sh(`input swipe ${w / 2} ${h / 2} ${w / 2} ${h / 2} 200`);
  }
  console.log(`ok: ${game}: ${text}`);
}

async function add(game) {
  const icon = readFileSync(join(root, 'desktop/build/icon.png'));
  const file = zip(join(tmp, 'game.zip'), [
    [`${game}/Game.ini`, `[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=${game}\r\n`],
    [`${game}/Data/Scripts.rxdata`, scripts(readFileSync(new URL('./accents.rb', import.meta.url), 'utf8'))],
    [`${game}/Data/Città.txt`, 'ciao'],
    [`${game}/Data/Città.rxdata`, Buffer.from([4, 8, 0x5b, 7, 0x69, 6, 0x69, 7])],
    [`${game}/Graphics/Pictures/Città.png`, icon],
    [`${game}/Graphics/Titles/title.png`, icon],
  ]);
  sh('rm -f /sdcard/Download/*.zip');
  adb('push', file, `/sdcard/Download/${game}.zip`);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await wait(6000);
  if (screen().some(([t]) => has(t, en.guide.skip))) await tap(en.guide.skip);
  await go(en.tabs.add, en.add.choose);
  // The first of the two boxes: the game, not the patch.
  const [, x, y] = screen().find(([t]) => has(t, en.add.choose));
  sh(`input tap ${Math.round(x)} ${Math.round(y)}`);
  const row = ([t]) => t.normalize('NFC').startsWith(`${game}.zip`);
  await wait(4000);
  if (!screen().some(row)) {
    await tap('Show roots');
    await tap('Downloads');
    await wait(3000);
  }
  const hit = screen().find(row);
  if (!hit) throw new Error('Not in the file window: ' + screen().map(([t]) => t).join(' | '));
  sh(`input tap ${Math.round(hit[1])} ${Math.round(hit[2])}`);
  await wait(2000);
  await tap(en.add.import);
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
  } catch (e) {
    failed++;
    console.log(`FAILED ${game}: ${e.stack}`);
    shot('failed');
    // TRIAL: what a correction without a new engine could do.
    try {
      sh(`am force-stop ${APP}`);
      const folder = sh(`find ${FILES}/games -name Game.ini`).split('\n').find((l) => l.trim().endsWith(`/${game}/Game.ini`)).trim().replace(/\/Game\.ini$/, '');
      const conf = join(tmp, 'mkxp.json');
      const own = sh(`cat "${FILES}/saves/${game}/mkxp.json" 2>/dev/null || true`).trim();
      console.log('own conf', own, '| save', saveOf(game));
      const json = JSON.stringify({ ...JSON.parse(own || '{}'), rubyLoadpath: [folder] });
      writeFileSync(conf, json.replace(/[\u0080-\uffff]/g, (c) => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0')));
      adb('push', conf, `${FILES}/saves/${game}/mkxp.json`);
      const owner = sh(`stat -c %U ${FILES}`).trim();
      sh(`mkdir -p "${FILES}/saves/${game}"; [ -s "${FILES}/saves/${game}/Game.rxdata" ] || printf 'plays 4' > "${FILES}/saves/${game}/Game.rxdata"; chown -R ${owner}:${owner} ${FILES}/saves; restorecon -R ${FILES}/saves`);
      const pre = join(tmp, 'pre.rb');
      const ota = `${FILES}/retrodex/win32_wrap.ota.rb`;
      const text = readFileSync(join(root, 'modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb'), 'utf8');
      {
        writeFileSync(pre, `# TRIAL
class << Dir
	alias retrodex_plain_pwd pwd
	def pwd
		dir = retrodex_plain_pwd
		utf8 = dir.dup.force_encoding('UTF-8')
		utf8.valid_encoding? ? utf8 : dir
	end
	alias getwd pwd
end if Encoding.find('filesystem') == Encoding::US_ASCII
` + text);
        adb('push', pre, ota);
        sh(`chown ${owner}:${owner} ${ota}; restorecon ${ota}`);
      }
      sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath '${folder}'`);
      await plays(game, 'plays 5');
      console.log('TRIAL works with rubyLoadpath');
    } catch (x) { console.log('TRIAL failed: ' + x.stack); shot('trial'); }
    console.log(sh(`tail -c 6000 ${FILES}/.engine-stderr 2>/dev/null || true`).split('\n').slice(0, 60).join('\n'));
    console.log(adb('logcat', '-d').split('\n').filter((l) => /mkxp|ReactNativeJS|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  }
  shot(game.replace(/[^\w]/g, '_'));
  await wait(3000);
  sh(`am force-stop ${APP}`);
}
process.exit(failed ? 1 : 0);
