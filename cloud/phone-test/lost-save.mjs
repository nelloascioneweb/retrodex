/**
 * A phone that turned off while Retrodex put a GBA or DS save in its place: the
 * save is whole, but still under the name of the unfinished file. The Library
 * offers it when the player opens the game. Then the phone turns off at once, right
 * after a save is put in its place: that save is still there.
 *   node cloud/phone-test/lost-save.mjs app.apk RetrodexDS.nds
 */
import { createHash, randomBytes } from 'node:crypto';
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { check } from './pad-tools.mjs';
import { APP, adb, find, install, screen, sh, shot, tap, wait } from './phone.mjs';
import { en, FILES, PLAY } from './small-game.mjs';

const [apk, nds] = process.argv.slice(2);
const SAVES = `${FILES}/saves/LostDs`;
const dir = mkdtempSync(join(tmpdir(), 'lost-'));
const sha = (data) => createHash('sha256').update(data).digest('hex');
const on = (name) => sh(`sha256sum ${SAVES}/${name} 2>/dev/null || true`).split(' ')[0].trim();
const copies = () => sh(`sha256sum ${FILES}/save-backups/LostDs/*/game.sav 2>/dev/null || true`);

function put(file, to) {
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`mkdir -p ${to.replace(/\/[^/]*$/, '')}`);
  adb('push', file, to);
  sh(`chown -R ${owner}:${owner} ${FILES}/games ${FILES}/saves; restorecon -R ${FILES}/games ${FILES}/saves`);
}
/** A save written an hour ago, whole or not. */
function leave(name, size) {
  const data = randomBytes(size);
  writeFileSync(join(dir, 'save'), data);
  put(join(dir, 'save'), `${SAVES}/${name}`);
  sh(`touch -d "@$(($(date +%s) - 3600))" ${SAVES}/${name}`);
  return sha(data);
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
  await find(PLAY, 60);
}
/** Waits for the phone to turn off and on again. */
async function turnedOn() {
  const id = () => { try { return sh('cat /proc/sys/kernel/random/boot_id').trim(); } catch { return ''; } };
  const before = bootId;
  for (const end = Date.now() + 240_000; ; await wait(2000)) {
    const now = id();
    if (now && now !== before) break;
    if (Date.now() > end) throw new Error('The phone did not turn off and on');
  }
  for (const end = Date.now() + 240_000; ; await wait(2000)) {
    try { if (sh('getprop sys.boot_completed').trim() === '1') break; } catch {}
    if (Date.now() > end) throw new Error('The phone did not finish turning on');
  }
  try { adb('root'); } catch {}
  adb('wait-for-device');
  bootId = id();
  await wait(15_000);
  sh('input keyevent 82');
}
const running = () => /HandheldActivity/.test(sh('dumpsys activity activities | grep -E "ResumedActivity" || true'));
async function opened(what) {
  for (const end = Date.now() + 60_000; !running(); await wait(1000)) if (Date.now() > end) throw new Error(what);
  await wait(5000);
  console.log('ok:', what);
}

await install(apk);
let bootId = sh('cat /proc/sys/kernel/random/boot_id').trim();
try {
  mkdirSync(join(dir, 'LostDs'));
  writeFileSync(join(dir, 'LostDs/game.nds'), readFileSync(nds));
  writeFileSync(join(dir, 'LostDs/retrodex.json'), JSON.stringify({ system: 'nds', rom: 'game.nds', title: 'Lost save', source: 'lost-save.nds' }));
  for (const f of ['game.nds', 'retrodex.json']) put(join(dir, 'LostDs', f), `${FILES}/games/LostDs/${f}`);

  // The first save of a game: nothing else is there.
  const first = leave('game.sav.cloudpart', 524288);
  await library();
  await tap(PLAY);
  await find(en.library.lostTitle, 30);
  shot('first');
  check(!on('game.sav'), 'nothing moves before the answer');
  await tap(en.library.cancel);
  await wait(1500);
  check(!running() && on('game.sav.cloudpart') === first, 'closing the question changes nothing');
  await tap(PLAY);
  await tap(en.library.lostYes, 30);
  await opened('the game starts after the answer');
  check(on('game.sav') === first, 'the first save is back');
  check(!on('game.sav.cloudpart'), 'nothing is left to ask about');

  // A later one: the save of now becomes a safety copy.
  sh(`am force-stop ${APP}`);
  const later = leave('game.sav.cloudpart', 524288);
  await library();
  await tap(PLAY);
  await find(en.library.lostTitle, 30);
  shot('later');
  await tap(en.library.lostNo);
  await opened('the game starts with the save of before, when the player wants that one');
  check(on('game.sav') === first && on('game.sav.cloudpart') === later, 'both saves are still there');
  await library();
  await tap(PLAY);
  await tap(en.library.lostYes, 30);
  await opened('the game starts with the later save');
  check(on('game.sav') === later, 'the later save is in use');
  check(copies().includes(first), 'the save before is among the safety copies');

  // Turned off half way through the writing: there is nothing good to offer.
  sh(`am force-stop ${APP}`);
  leave('game.sav.cloudpart', 300000);
  await library();
  await tap(PLAY);
  await opened('a half written save is not offered');
  check(on('game.sav') === later, 'and the save in use stays');

  // The phone turns off just after a save got its name, with no time to tidy up:
  // what was on the storage is all there is. Five times, on nothing and then over a save.
  sh(`am force-stop ${APP}`);
  sh(`rm -f ${SAVES}/game.sav* ${SAVES}/resume.state*`);
  console.log(sh('mount | grep " /data " || true').trim());
  for (let i = 1; i <= 5; i++) {
    const wanted = leave('game.sav.cloudpart', 524288);
    const before = on('game.sav');
    await library();
    await tap(PLAY);
    await find(en.library.lostTitle, 30);
    const off = `while [ "$(sha256sum ${SAVES}/game.sav 2>/dev/null | cut -c1-64)" != ${wanted} ]; do sleep 0.02; done; sleep 0.2; echo b > /proc/sysrq-trigger`;
    sh(`nohup sh -c '${off}' >/dev/null 2>&1 &`);
    await tap(en.library.lostYes);
    await turnedOn();
    const now = on('game.sav');
    console.log(`after turning off ${i}: ${now === wanted ? 'the new save' : now === before ? 'the save before' : now || 'nothing'}`);
    check(now === wanted, `a save survives the phone turning off (${i})`);
  }

  // Would it have been lost otherwise? Names given one after the other without
  // flushing them, up to the moment the phone turns off: the last ones must be
  // missing. Anything the phone flushes meanwhile takes along those before it, so
  // how many are missing says how long a name stays in danger: from nothing to more
  // than half a second, so it is tried until it is longer than the wait above.
  const names = `${FILES}/names`;
  const rename = 'i=0; while [ $i -lt 200 ]; do mv $i.part $i; i=$((i+1)); done';
  const fresh = `rm -rf ${names}; mkdir ${names}; cd ${names}; i=0; while [ $i -lt 200 ]; do echo $i > $i.part; i=$((i+1)); done; sync`;
  sh(`am force-stop ${APP}`);
  // With the time since the start: a phone just turned on sets its clock, also backwards.
  const [from, to] = sh(`${fresh}; cat /proc/uptime; ${rename}; cat /proc/uptime`).trim().split('\n').map((l) => parseFloat(l) * 1000);
  const took = to - from;
  check(took > 0, `200 names take ${Math.round(took)} ms`);
  let most = 0;
  for (let i = 1; i <= 8 && most < 200; i++) {
    sh(fresh);
    sh(`cd ${names}; nohup sh -c '${rename}; echo b > /proc/sysrq-trigger' >/dev/null 2>&1 &`);
    await turnedOn();
    const missing = Number(sh(`ls ${names} | grep -c part || true`).trim());
    console.log(`names not flushed ${i}: ${missing} of 200 lost, about the last ${Math.round((missing * took) / 200)} ms`);
    most = Math.max(most, (missing * took) / 200);
  }
  sh(`rm -rf ${names}`);
  check(most >= 200, 'a name that is not flushed can be lost 0.2 s later');
} catch (e) {
  console.log(`FAILED ${e.stack}`);
  shot('failed');
  console.log(sh(`ls -laR ${FILES}/saves ${FILES}/save-backups ${FILES}/games 2>&1 || true`));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /Retrodex|ReactNativeJS|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  process.exit(1);
}
process.exit(0);
