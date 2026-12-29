/**
 * A large DS game whose code is in no list (engine/handheld/test/own-code.s) on an
 * emulator: it writes in the second half of its save and finds it at the next start,
 * also over the 8 KB that the engine before 0.1.9 left.
 *   node cloud/phone-test/own-save.mjs app.apk own-code.nds
 * (.github/workflows/cloud-android.yml)
 */
import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { check } from './pad-tools.mjs';
import { APP, adb, install, sh, shot, wait } from './phone.mjs';
import { FILES } from './small-game.mjs';

const [apk, nds] = process.argv.slice(2);
const GAME = `${FILES}/games/OwnDs`;
const SAVES = `${FILES}/saves/OwnDs`;
const read = (from, count) => sh(`dd if=${SAVES}/game.sav bs=1 skip=${from} count=${count} 2>/dev/null | od -An -v -tx1`).replace(/\s/g, '');
const size = () => Number(sh(`stat -c %s ${SAVES}/game.sav 2>/dev/null || echo 0`));

/** How much of the screen is the game's green and its red, in hundredths. */
function colours() {
  const raw = execFileSync('adb', ['exec-out', 'screencap'], { maxBuffer: 1 << 27 });
  const points = raw.readUInt32LE(0) * raw.readUInt32LE(4);
  const from = raw.length - points * 4;
  let green = 0, red = 0;
  for (let i = 0; i < points; i += 7) {
    const [r, g, b] = raw.subarray(from + i * 4, from + i * 4 + 3);
    if (g > 200 && r < 60 && b < 60) green++;
    if (r > 200 && g < 60 && b < 60) red++;
  }
  return { green: (green * 700) / points, red: (red * 700) / points };
}
async function play(what, wanted) {
  sh(`am force-stop ${APP}`);
  await wait(1500);
  // Without the JIT: a computer that only imitates an ARM phone closes the app (pad.mjs).
  sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath ${GAME} --es rom ${GAME}/game.nds --es system nds --es title Test --es variables 'melonds_jit_enable=disabled'`);
  for (const end = Date.now() + 90_000; ; ) {
    await wait(3000);
    const now = colours();
    if (wanted(now)) break;
    if (Date.now() > end) throw new Error(`${what}: ${JSON.stringify(now)}`);
  }
  shot(what.replace(/\W+/g, '-'));
  console.log('ok:', what);
}
const both = ({ green, red }) => green > 5 && red > 5; // written now, not there before
const again = ({ green, red }) => green > 10 && red < 1; // there from the time before
async function written(what) {
  for (const end = Date.now() + 90_000; size() !== 524288 || read(0x40000, 2) !== '5aa5'; await wait(2000)) {
    if (Date.now() > end) throw new Error(`${what}: ${size()} bytes, ${read(0x40000, 2) || 'nothing'} at 0x40000`);
  }
  console.log('ok:', what);
}
/** The next start is from the game's own save, not from where the player left. */
const forget = () => sh(`am force-stop ${APP}; rm -f ${SAVES}/resume.state*`);

await install(apk);
try {
  const owner = sh(`stat -c %U ${FILES}`).trim();
  const mine = () => sh(`chown -R ${owner}:${owner} ${FILES}/games ${FILES}/saves; restorecon -R ${FILES}/games ${FILES}/saves`);
  const dir = mkdtempSync(join(tmpdir(), 'own-'));
  writeFileSync(join(dir, 'retrodex.json'), JSON.stringify({ system: 'nds', rom: 'game.nds', title: 'Own code', source: 'own-code.nds' }));
  sh(`mkdir -p ${GAME} ${SAVES}`);
  adb('push', nds, `${GAME}/game.nds`);
  adb('push', join(dir, 'retrodex.json'), `${GAME}/retrodex.json`);
  mine();

  await play('the game saves', both);
  await written('the save is whole on the phone');
  forget();
  await play('and finds it again', again);

  // The file of the engine before: 8 KB.
  forget();
  const old = randomBytes(8192);
  writeFileSync(join(dir, 'game.sav'), old);
  sh(`rm -f ${SAVES}/game.sav*`);
  adb('push', join(dir, 'game.sav'), `${SAVES}/game.sav`);
  mine();
  await play('over a save of 8 KB it saves too', both);
  await written('that save has grown');
  check(read(0, 8192) === old.toString('hex'), 'what was in it is still there');
  forget();
  await play('and is found again too', again);
} catch (e) {
  console.log(`FAILED ${e.stack}`);
  shot('failed');
  console.log(sh(`ls -laR ${SAVES} ${GAME} 2>&1 || true`));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /Retrodex|Handheld|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  process.exit(1);
}
process.exit(0);
