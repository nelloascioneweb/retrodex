/**
 * The version of a game and of its patch in the Library: of games that were
 * there before Retrodex looked for it, two copies of one game among them, and
 * after a patch is put on. And the language of a game whose name does not say
 * it, from its texts (src/lib/game-language).
 *   node cloud/phone-test/versions.mjs app.apk
 */
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { APP, adb, find, go, has, install, screen, sh, shot, tap, wait } from './phone.mjs';
import { en, FILES } from './small-game.mjs';

const { scripts, zip } = await import('../../desktop/test/zip.mjs');
const tmp = mkdtempSync(join(tmpdir(), 'versions-'));
const LETTERS = { ' ': 0, '.': 0xad };
const letters = (text) => [0xff, ...[...text].map((c) => LETTERS[c] ?? (/\d/.test(c) ? 0xa1 + +c : 0xd5 + c.charCodeAt(0) - 97)), 0xff];

function put(folder, files) {
  adb('push', zip(join(tmp, 'game.zip'), files), '/sdcard/Download/game.zip');
  sh(`mkdir -p '${FILES}/games/${folder}'; unzip -q -o /sdcard/Download/game.zip -d '${FILES}/games/${folder}'; rm /sdcard/Download/game.zip`);
}
const words = (text) => Buffer.from(`\x05${text}\0`.repeat(20));
const rpg = (folder, title, version, text) =>
  put(folder, [
    ['Game.ini', `[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=${title}\r\n`],
    ['Data/Scripts.rxdata', scripts(version ? `GAME_VERSION = "${version}"` : 'p 1')],
    ...(text ? [['Data/Map001.rxdata', words(text)]] : []),
  ]);
const kept = (folder) => JSON.parse(sh(`cat '${FILES}/games/${folder}/retrodex.json' 2>/dev/null || echo '{}'`));

await install(process.argv[2]);
try {
  const owner = sh(`stat -c %U ${FILES}`).trim();
  rpg('Sapphire old', 'Sapphire', '2.0.3', 'Ma che cosa sono questi? Anche questo mi piace.');
  rpg('Sapphire new', 'Sapphire', '2.1.0', 'What are you doing with this?');
  rpg('Silent', 'Silent', null);
  const rom = Buffer.alloc(2 << 20, 0x11);
  Buffer.from(letters('continue v4.1.1')).copy(rom, (1 << 20) - 9);
  put('Handheld', [['game.gba', rom], ['retrodex.json', JSON.stringify({ system: 'gba', rom: 'game.gba', title: 'Handheld' })]]);
  sh(`chown -R ${owner}:${owner} ${FILES}; restorecon -R ${FILES}`);

  const open = () => sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  open();
  await wait(6000);
  for (let i = 0; i < 10 && !screen().some(([t]) => has(t, en.guide.skip) || has(t, en.tabs.add)); i++) await wait(3000);
  if (screen().some(([t]) => has(t, en.guide.skip))) {
    await tap(en.guide.skip);
    await tap(en.guide.ok);
  }
  for (const v of ['v2.0.3', 'v2.1.0', 'v4.1.1']) await find(new RegExp(`(^|, )${v.replaceAll('.', '\\.')}$`), 60);
  for (const label of ['ITA', 'ENG']) await find(new RegExp(`(^|, )${label}(,|$)`), 60);
  shot('library');
  console.log('ok: games that were already there');
  const silent = JSON.parse(kept('Silent').versions ?? '{}');
  if (!silent.key || silent.game) throw new Error('A game that says nothing: ' + JSON.stringify(silent));

  // The patch says its version only in the readme of its zip.
  adb('push', zip(join(tmp, 'patch.zip'), [['Silent ITA/LEGGIMI.txt', 'Versione patch: v1.6\r\n'], ['Silent ITA/Data/Map001.rxdata', 'ita']]), '/sdcard/Download/Silent ITA.zip');
  const [, x, y] = await find(/^silent$/i);
  sh(`input swipe ${x} ${y} ${x} ${y} 1200`);
  await wait(1500);
  await go(en.library.applyPatch, en.add.choose);
  await tap(en.add.choose);
  await wait(4000);
  const row = ([t]) => t.startsWith('Silent ITA.zip');
  if (!screen().some(row)) {
    await tap('Show roots');
    await tap('Downloads');
    await wait(3000);
  }
  await tap(/^Silent ITA\.zip/);
  await wait(3000);
  await tap(en.add.applyPatch);
  await find(/patch v1\.6$/, 60);
  shot('patched');
  console.log('ok: the version of the patch');

  // Kept: the next start shows it without looking again.
  sh(`am force-stop ${APP}`);
  await wait(2500);
  const before = kept('Silent').versions;
  open();
  await find(/patch v1\.6$/, 60);
  if (kept('Silent').versions !== before || !before) throw new Error('Not kept: ' + before);
  console.log('ok: after a restart');
} catch (e) {
  console.log(`FAILED ${e.stack}`);
  shot('failed');
  console.log(sh(`cat ${FILES}/games/*/retrodex.json || true`));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /ReactNativeJS|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  process.exit(1);
}
process.exit(0);
