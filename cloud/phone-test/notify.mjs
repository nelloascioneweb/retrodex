/**
 * The notifications on an emulator: the question after a report, the phone's
 * permission, a notification that arrives with the app closed, during a game
 * and with the app on screen, and what a tap opens. A running game must
 * survive the tap: Google's own notifications close it.
 *   node cloud/phone-test/notify.mjs app.apk
 * The app must be built with EXPO_PUBLIC_REPORTS_URL=http://127.0.0.1:8797,
 * EXPO_PUBLIC_PUSH_TOKEN and a stand-in google-services.json
 * (.github/workflows/notify-android.yml): neither Google nor our server is used.
 */
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { APP, adb, find, go, install, screen, sh, shot, tap, wait } from './phone.mjs';

const { scripts } = await import('../../desktop/test/zip.mjs');
const en = JSON.parse(readFileSync(new URL('../../src/i18n/locales/en.json', import.meta.url), 'utf8'));
const GAMES = `/data/data/${APP}/files/games`;
const sdk = Number(sh('getprop ro.build.version.sdk'));

/** Stands in for Supabase. */
const calls = [];
let resolved = [];
let waiting = 'error';
createServer((q, res) => {
  let body = '';
  q.on('data', (d) => (body += d));
  q.on('end', () => {
    const name = q.url.split('/').pop();
    const sent = body ? JSON.parse(body) : {};
    calls.push([name, sent]);
    if (name === 'retrodex_resolved_seen') resolved = resolved.filter((r) => !sent.ids.includes(r.id));
    const answer = { retrodex_resolved: resolved, retrodex_waiting: waiting }[name] ?? null;
    res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(answer));
  });
}).listen(8797, '0.0.0.0');
const last = (name) => calls.findLast(([n]) => n === name)?.[1];
async function until(what, test, seconds = 60) {
  for (const end = Date.now() + seconds * 1000; !test(); await wait(700)) {
    if (Date.now() > end) throw new Error(`Never happened: ${what}. Calls: ${JSON.stringify(calls.slice(-6))}`);
  }
  console.log('ok:', what);
}

const quote = (s) => `'${s.replace(/'/g, `'\\''`)}'`;
let n = 0;
/** What Google's services hand to the app when a notification comes. */
function push(channel, title, body) {
  const extras = {
    'google.message_id': `test-${++n}`,
    'gcm.n.e': '1',
    'gcm.n.title': title,
    'gcm.n.body': body,
    'gcm.n.android_channel_id': channel,
    'gcm.n.tag': channel,
    from: '1',
  };
  const args = Object.entries(extras).map(([k, v]) => `--es ${quote(k)} ${quote(v)}`).join(' ');
  console.log(sh(`am broadcast -a com.google.android.c2dm.intent.RECEIVE -n ${APP}/com.google.firebase.iid.FirebaseInstanceIdReceiver ${args}`).trim());
}
const shown = (title) => sh('dumpsys notification --noredact').includes(`android.title=String (${title})`);
async function tapNotification(title) {
  sh('cmd statusbar expand-notifications');
  await wait(1500);
  shot('notification');
  await tap(title, 30);
}
const start = () => sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
const engine = () => sh(`pidof ${APP}:engine || true`).trim();
const report = (id, note, kind = 'user_report') => ({ id, kind, game_title: 'Notify Test', note: { en: note }, resolved_at: new Date().toISOString() });

let failed;
try {
  await install(process.argv[2]);
  // Through the cable: from the Android 12 emulator the usual 10.0.2.2 never answered.
  adb('reverse', 'tcp:8797', 'tcp:8797');
  const dir = mkdtempSync(join(tmpdir(), 'notify-'));
  mkdirSync(join(dir, 'NotifyTest/Data'), { recursive: true });
  writeFileSync(join(dir, 'NotifyTest/Game.ini'), '[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Notify Test\r\n');
  writeFileSync(
    join(dir, 'NotifyTest/Data/Scripts.rxdata'),
    scripts("Graphics.resize_screen(512, 384)\ns = Sprite.new\ns.bitmap = Bitmap.new(512, 384)\ns.bitmap.fill_rect(0, 0, 512, 384, Color.new(200, 40, 40))\nloop { Graphics.update; Input.update }\n"),
  );
  sh(`mkdir -p ${GAMES}`);
  adb('push', join(dir, 'NotifyTest'), `${GAMES}/`);
  const owner = sh(`stat -c %U /data/data/${APP}/files`).trim();
  sh(`chown -R ${owner}:${owner} ${GAMES}; restorecon -R ${GAMES}`);
  resolved = [report(9, 'An error nobody wrote about', 'ruby')];
  start();
  await tap(en.guide.skip, 90);
  await tap(en.guide.ok);

  console.log('--- a notice about an error, then the question, closed without an answer');
  await find('An error nobody wrote about', 60);
  await tap(en.resolved.backToPlaying);
  await find(en.notify.reportsAskError, 30);
  shot('question-after-a-notice');
  waiting = null;
  sh('input keyevent BACK');

  console.log('--- nothing before the yes');
  if (last('retrodex_push_set')) throw new Error('This phone was sent before the player said yes');

  console.log('--- a report, the question, the permission');
  await find(/Notify Test/, 60);
  const [, x, y] = await find(/Notify Test/);
  sh(`input swipe ${Math.round(x)} ${Math.round(y)} ${Math.round(x)} ${Math.round(y)} 1200`);
  await tap(en.library.report);
  await find(en.library.reportHint);
  sh('input text "The%sdialogue%sfreezes"');
  // The button wakes up only once the slow emulator has taken the text in.
  await wait(3000);
  shot('report');
  // One tap must do, with the keyboard open.
  await tap(en.library.reportGo);
  await find(en.notify.reportsAsk);
  shot('question');
  if (sdk >= 33) {
    await go(en.notify.yes, /^Allow$/);
    shot('permission');
    await go(/^Allow$/, en.notify.reportsOn);
  } else {
    await go(en.notify.yes, en.notify.reportsOn);
  }
  shot('yes');
  await tap(en.notify.ok);
  await until('the server knows this phone', () => last('retrodex_push_set')?.device?.reports === true);
  const device = last('retrodex_push_set').device;
  if (device.versions !== false || device.store !== 'github' || device.language !== 'en' || !/^\d+\.\d+\.\d+$/.test(device.app_version))
    throw new Error('Wrong device: ' + JSON.stringify(device));

  console.log('--- fixed, with the app closed');
  sh('input keyevent HOME');
  await wait(1500);
  sh(`am kill ${APP}`);
  await wait(1500);
  resolved = [report(1, 'The dialogue goes on')];
  push('reports', 'Problem fixed!', 'We fixed the problem you reported. Tap to see what changed.');
  await until('the notification is there', () => shown('Problem fixed!'));
  await tapNotification('Problem fixed!');
  await find('The dialogue goes on', 90);
  shot('notice');
  await tap(en.resolved.backToPlaying);
  await until('the notice was read', () => last('retrodex_resolved_seen')?.ids?.includes(1));

  console.log('--- during a game');
  const PLAY = /^\W*(play|continue)\W*$/i;
  await tap(PLAY);
  await until('the game runs', engine, 60);
  await wait(15_000);
  const pid = engine();
  resolved = [report(2, 'Another one fixed')];
  push('reports', 'Problem fixed!', 'During the game');
  await until('the notification is there', () => shown('Problem fixed!'));
  await tapNotification('Problem fixed!');
  await wait(4000);
  shot('game-after-the-tap');
  if (engine() !== pid) throw new Error('The tap closed the game');
  const top = sh('dumpsys activity activities').split('\n').find((l) => /ResumedActivity/.test(l)) ?? '';
  if (!/com\.mkxpz\.MainActivity/.test(top)) throw new Error('The game is no longer on the screen: ' + top);
  console.log('ok: the game is still there');
  // A minute of play, then out: the notice is waiting, and after it the question about versions.
  await wait(45_000);
  sh(`kill ${pid}`);
  await find('Another one fixed', 60);
  await tap(en.resolved.backToPlaying);
  await find(en.notify.versionsAsk, 30);
  shot('versions-question');
  await tap(en.notify.yes);
  await find(en.notify.versionsOn);
  await tap(en.notify.ok);
  await until('versions are on too', () => last('retrodex_push_set')?.device?.versions === true);

  console.log('--- with the app on screen: the notice, no notification');
  resolved = [report(3, 'Seen at once')];
  push('reports', 'Problem fixed!', 'On screen');
  await find('Seen at once', 30);
  if (shown('Problem fixed!')) throw new Error('Notification and notice together');
  await tap(en.resolved.backToPlaying);

  console.log('--- off');
  await tap(en.tabs.settings);
  for (let i = 0; i < 8 && !screen().some(([t]) => t === en.notify.versionsBody); i++) {
    sh('input swipe 500 1500 500 900 400');
    await wait(1200);
  }
  shot('settings');
  await tap(en.notify.reportsSwitch);
  await tap(en.notify.versionsSwitch);
  await until('forgotten when off', () => {
    const d = last('retrodex_push_set')?.device;
    return d && Object.keys(d).length === 0;
  });

  console.log('--- "No, thanks", on a phone as new');
  sh(`pm clear ${APP}`);
  waiting = 'error';
  resolved = [report(9, 'An error nobody wrote about', 'ruby')];
  const before = calls.length;
  start();
  await tap(en.guide.skip, 90);
  await tap(en.guide.ok);
  await tap(en.resolved.backToPlaying, 60);
  await tap(en.notify.no, 30);
  await find(en.notify.reportsOff);
  shot('no');
  await tap(en.notify.ok);
  await wait(3000);
  if (screen().some(([t]) => t === en.notify.reportsAskError)) throw new Error('Asked again after a no');
  if (calls.slice(before).some(([name]) => name === 'retrodex_push_set')) throw new Error('This phone was sent after a no');
} catch (e) {
  failed = e;
  shot('failed');
  console.log(adb('logcat', '-d', '-b', 'crash').slice(-6000));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /Firebase|FCM|Retrodex|expo-notif|ReactNativeJS|AndroidRuntime|ActivityTaskManager|lowmemorykiller/i.test(l) && !/uiautomator|RuntimeInit|Shutting down VM|boot image|lock profiling/.test(l)).slice(-120).join('\n'));
}
console.log(failed ? `FAILED: ${failed.stack}` : 'ok');
process.exit(failed ? 1 : 0);
