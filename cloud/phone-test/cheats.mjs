/**
 * Cheats of a DS game on an emulator: written in the Library, turned on and off
 * in the game (its upper screen turns yellow, engine/ios/test/handheld/ds), and
 * still on at the next start.
 *   node cloud/phone-test/cheats.mjs app.apk RetrodexDS.nds
 */
import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { back, check, menu, words } from './pad-tools.mjs';
import { APP, adb, find, install, screen, sh, shot, tap, wait } from './phone.mjs';
import { en, FILES } from './small-game.mjs';

const [apk, nds] = process.argv.slice(2);
const GAME = `${FILES}/games/CheatDs`;
const dir = mkdtempSync(join(tmpdir(), 'cheats-'));
const list = () => sh(`cat ${GAME}/cheats.txt 2>/dev/null || true`).trim();
const copies = () => sh(`ls ${FILES}/save-backups/CheatDs 2>/dev/null || true`).trim().split('\n').filter(Boolean).length;
const on = (n) => words.emu_cheats.replace('%1$d', n);

/** How much of the screen is the yellow of the cheat, in hundredths. */
function yellow() {
  const raw = execFileSync('adb', ['exec-out', 'screencap'], { maxBuffer: 1 << 27 });
  const points = raw.readUInt32LE(0) * raw.readUInt32LE(4);
  const from = raw.length - points * 4;
  let hits = 0;
  for (let i = 0; i < points; i += 7) {
    const p = from + i * 4;
    if (raw[p] > 200 && raw[p + 1] > 200 && raw[p + 2] < 80) hits++;
  }
  return (hits * 700) / points;
}
async function shows(cheat, what) {
  let now;
  for (const end = Date.now() + 30_000; ; await wait(1500)) {
    now = yellow();
    if (cheat ? now > 8 : now < 1) break;
    if (Date.now() > end) throw new Error(`${what}: ${now.toFixed(1)}% of the screen is yellow`);
  }
  console.log('ok:', what);
}
async function library() {
  sh(`am force-stop ${APP}`);
  await wait(1500);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await wait(8000);
  if (screen().some(([t]) => t === en.guide.skip)) {
    await tap(en.guide.skip);
    await tap(en.guide.ok);
  }
  await find(en.library.options, 60);
}
async function play() {
  sh(`am force-stop ${APP}`);
  await wait(1500);
  // Without the JIT: a computer that only imitates an ARM phone closes the app (pad.mjs).
  sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath ${GAME} --es rom ${GAME}/game.nds --es system nds --es title Test --es variables 'melonds_jit_enable=disabled'`);
  await wait(15_000);
}

await install(apk);
try {
  mkdirSync(join(dir, 'CheatDs'));
  writeFileSync(join(dir, 'CheatDs/game.nds'), readFileSync(nds));
  writeFileSync(join(dir, 'CheatDs/retrodex.json'), JSON.stringify({ system: 'nds', rom: 'game.nds', title: 'Cheat test', source: 'cheat-test.nds' }));
  writeFileSync(join(dir, 'game.sav'), randomBytes(524288));
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`mkdir -p ${FILES}/games ${FILES}/saves/CheatDs`);
  adb('push', join(dir, 'CheatDs'), `${FILES}/games/`);
  adb('push', join(dir, 'game.sav'), `${FILES}/saves/CheatDs/game.sav`);
  sh(`chown -R ${owner}:${owner} ${FILES}/games ${FILES}/saves; restorecon -R ${FILES}/games ${FILES}/saves`);

  // The Library: an empty list, a wrong code, a good one.
  await library();
  await tap(en.library.options);
  await tap(en.cheats.menu);
  await find(en.cheats.none);
  shot('empty');
  await tap(en.cheats.add);
  await tap(en.cheats.name);
  sh('input text Yellow');
  await tap(en.cheats.code);
  sh('input text 02300000%s1234');
  await wait(1000);
  shot('wrong-code');
  check(screen().some(([t]) => t.startsWith(en.cheats.badLine.split('{{')[0]) && /DS/.test(t)), 'a code cut short is not accepted');
  sh('input text 5678');
  await wait(1000);
  shot('good-code');
  await back(); // the keyboard
  await tap(en.cheats.save);
  await find(en.cheats.added);
  shot('list');
  check(/^retrodex-cheats 1\n- Yellow\n02300000 12345678$/.test(list()), 'the cheat is written, off');

  // In the game: the warning first, once, with a copy of the save.
  await play();
  await shows(false, 'nothing changes with the cheat off');
  await menu(words.emu_cheats_title);
  await find('Yellow');
  shot('game-list');
  await tap('Yellow');
  await find(words.emu_cheats_warn_title);
  shot('game-warning');
  check(/- Yellow/.test(list()), 'nothing is on before the answer');
  const before = copies();
  await tap(words.emu_cheats_warn_go);
  await shows(true, 'the cheat works in the game');
  shot('game-on');
  check(/^retrodex-cheats 1 ok\n\+ Yellow/.test(list()), 'and is written as on');
  check(copies() === before + 1, 'the save was copied first');

  await menu(on(1));
  await tap('Yellow');
  await find(words.emu_cheats_title);
  await tap(words.emu_cheats_back);
  await shows(false, 'off again, the game is as before');
  await menu(words.emu_cheats_title);
  await tap('Yellow');
  await find(on(1));
  await tap(words.emu_cheats_back);
  await shows(true, 'on again, with no more warnings');
  check(copies() === before + 1, 'and no more copies');

  await library();
  await find(new RegExp(`${en.cheats.onCount.replace('{{count}}', 1)}$`)); // after the hours played
  shot('library');
  // The same cheat, as long as the longest: the engine has to read all of it (emulators/patches/melondsds/0002).
  sh(`for i in $(seq 400); do echo '02300000 12345678'; done >> ${GAME}/cheats.txt`);
  await play();
  await shows(true, 'still on at the next start, and a long code does not stop the game');
  shot('next-start');
  console.log('Cheats work from the Library to the game.');
} catch (e) {
  console.log(`FAILED ${e.stack}`);
  shot('failed');
  console.log(list());
  console.log(sh(`ls -laR ${FILES}/saves ${FILES}/save-backups ${GAME} 2>&1 || true`));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /Retrodex|Handheld|ReactNativeJS|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  process.exit(1);
}
process.exit(0);
