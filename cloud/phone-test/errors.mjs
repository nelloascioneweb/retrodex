/**
 * What the engine shows when a game stops with an error: always its message,
 * also when Ruby gives no backtrace (the memory is full). Before engine 0.1.17
 * the whole game closed without a word.
 *   node cloud/phone-test/errors.mjs app.apk
 */
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { APP, adb, find, install, sh, shot, slowDevice, tap, wait } from './phone.mjs';

const { scripts } = await import('../../desktop/test/zip.mjs');
const { makeGame } = await import('../../modules/retrodex-engine/test/void/make-game.mjs');
const GAMES = `/data/data/${APP}/files/games`;
const START = 'Graphics.resize_screen(512, 384)\n60.times { Graphics.update }\n';
const ERRORS = [
  ['ErrPlain', 'raise "an ordinary error"', /RuntimeError occurred[^]*an ordinary error/],
  ['ErrMemory', '"a" * (1 << 46)', /NoMemoryError occurred[^]*failed to allocate memory/],
  ['ErrNoTrace', 'class Bare < StandardError\n  def backtrace; nil; end\nend\nraise Bare, "no trace"', /Bare occurred[^]*no trace/],
];

let failed = 0;
await slowDevice();
await install(process.argv[2]);
sh(`mkdir -p ${GAMES}`);
const dir = mkdtempSync(join(tmpdir(), 'errors-'));
const owner = sh(`stat -c %U /data/data/${APP}/files`).trim();
// More than once: the message used to close by itself, one time in four.
for (const [name, code, message] of [...ERRORS, ...ERRORS, ...ERRORS]) {
  sh(`am force-stop ${APP}; logcat -c -b all`);
  mkdirSync(join(dir, name, 'Data'), { recursive: true });
  writeFileSync(join(dir, name, 'Game.ini'), `[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=${name}\r\n`);
  writeFileSync(join(dir, name, 'Data/Scripts.rxdata'), scripts(START + code + '\n'));
  adb('push', join(dir, name), `${GAMES}/`);
  sh(`chown -R ${owner}:${owner} ${GAMES}; restorecon -R ${GAMES}`);
  sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath ${GAMES}/${name}`);
  await wait(20_000);
  const pid = /^\d+/m.exec(sh(`pidof ${APP}:engine || true`))?.[0];
  // The page of the controls, at the first start.
  const [, w, h] = /cur=(\d+)x(\d+)/.exec(sh('dumpsys window displays')).map(Number);
  for (let i = 0; i < 3; i++) {
    sh(`input swipe ${w / 2} ${h / 2} ${w / 2} ${h / 2} 200`);
    await wait(2000);
  }
  try {
    const [text] = await find(message, 60);
    console.log(`ok: ${name}: ${text.replace(/\s+/g, ' ')}`);
  } catch (e) {
    failed++;
    console.log(`FAILED ${name}: ${e.message}`);
    const log = adb('logcat', '-d', '-b', 'all').split('\n');
    const own = pid ?? / (\d+) +\d+ D mkxp/.exec(log.findLast((l) => / D mkxp/.test(l)) ?? '')?.[1];
    console.log(log.filter((l) => own && l.includes(` ${own} `)).slice(-90).join('\n'));
    // Why the game is gone: an ANR, a kill, a crash or the message closed.
    const why = /ANR in|am_anr|am_kill|am_proc_died|am_crash|am_finish_activity|am_focused_root_task|Force (finishing|stopping)|Killing \d+|has died|wm_task_removed|SDLActivity|messagebox/i;
    const events = adb('logcat', '-d', '-b', 'events').split('\n');
    console.log('-- why:\n' + [...log, ...events].filter((l) => why.test(l)).slice(-60).join('\n'));
  }
  shot(name);
}
sh(`am force-stop ${APP}`);

// Android asks a slow app what it is doing with a signal that Ruby took as an
// order to stop (retrodex-quit-signal in win32_wrap.rb): the game goes on.
try {
  const name = 'Asked';
  mkdirSync(join(dir, name, 'Data'), { recursive: true });
  writeFileSync(join(dir, name, 'Game.ini'), `[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=${name}\r\n`);
  writeFileSync(join(dir, name, 'Data/Scripts.rxdata'), scripts('loop { Graphics.update }\n'));
  adb('push', join(dir, name), `${GAMES}/`);
  sh(`chown -R ${owner}:${owner} ${GAMES}; restorecon -R ${GAMES}; logcat -c -b all`);
  sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath ${GAMES}/${name}`);
  await wait(20_000);
  const pid = sh(`pidof ${APP}:engine || true`).trim();
  if (!pid) throw new Error('The game did not start');
  sh(`kill -3 ${pid}`);
  await wait(8000);
  const log = adb('logcat', '-d');
  if (sh(`pidof ${APP}:engine || true`).trim() !== pid || /SignalException/.test(log)) throw new Error('The game closed');
  console.log(`ok: Asked: the game goes on (Android ${/Wrote stack traces/.test(log) ? 'got' : 'did not get'} its answer)`);
} catch (e) {
  failed++;
  console.log(`FAILED Asked: ${e.message}`);
}
// The next ones look for the only game of the Library.
sh(`am force-stop ${APP}; rm -rf ${GAMES}/Asked`);

// A game packed with its author's own encryption, started from the Library:
// the app explains it, the engine does not start.
const en = JSON.parse(readFileSync(new URL('../../src/i18n/locales/en.json', import.meta.url), 'utf8'));
try {
  const name = 'Locked';
  mkdirSync(join(dir, name));
  writeFileSync(join(dir, name, 'Game.ini'), `[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=${name}\r\n`);
  writeFileSync(join(dir, name, 'Game.rgssad'), Buffer.concat([Buffer.from('VOIDPAK1'), Buffer.alloc(5000, 7)]));
  sh(`rm -rf ${GAMES}/Err*`);
  adb('push', join(dir, name), `${GAMES}/`);
  sh(`chown -R ${owner}:${owner} ${GAMES}; restorecon -R ${GAMES}; logcat -c -b all`);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await tap(en.guide.skip, 90);
  await tap(en.guide.ok);
  await tap(/^\W*play$/i, 60);
  await find(en.library.archiveTitle, 30);
  await find(en.library.archiveText, 10);
  if (sh(`pidof ${APP}:engine || true`).trim()) throw new Error('The engine started');
  console.log('ok: Locked: explained by the app');
} catch (e) {
  failed++;
  console.log(`FAILED Locked: ${e.message}`);
}
shot('Locked');
sh(`am force-stop ${APP}`);

// The same encryption, with the key in the game's own program: the Library
// takes the files out, once, and the game starts.
try {
  const name = 'Packed';
  const files = makeGame(join(dir, name), {
    files: [
      ['Data/Scripts.rxdata', scripts(START + 'raise "the packed game runs"\n'), true],
      ['Audio/BGM/long.ogg', Buffer.alloc(2_000_000, 'long'), false],
    ],
  });
  sh(`rm -rf ${GAMES}/Locked`);
  adb('push', join(dir, name), `${GAMES}/`);
  sh(`chown -R ${owner}:${owner} ${GAMES}; restorecon -R ${GAMES}; logcat -c -b all`);
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await tap(/^\W*play$/i, 60);
  await wait(20_000);
  const [, w, h] = /cur=(\d+)x(\d+)/.exec(sh('dumpsys window displays')).map(Number);
  for (let i = 0; i < 3; i++) {
    sh(`input swipe ${w / 2} ${h / 2} ${w / 2} ${h / 2} 200`);
    await wait(2000);
  }
  await find(/the packed game runs/, 60);
  for (const [file, sha] of files) {
    if (!sh(`sha256sum ${GAMES}/${name}/${file}`).startsWith(sha)) throw new Error(`${file} is not as it was packed`);
  }
  if (/Game\.rgssad/.test(sh(`ls ${GAMES}/${name}`))) throw new Error('The archive is still there');
  console.log('ok: Packed: opened by the app, and the game runs');
} catch (e) {
  failed++;
  console.log(`FAILED Packed: ${e.message}`);
}
shot('Packed');
sh(`am force-stop ${APP}`);
process.exit(failed ? 1 : 0);
