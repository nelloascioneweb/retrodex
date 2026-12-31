/**
 * Runs NotifyTests.swift on a simulator where Retrodex is installed.
 *   node engine/ios/test/notify/run.mjs <device> <folder for the pictures>
 * The app must be built with EXPO_PUBLIC_REPORTS_URL=http://127.0.0.1:8797 and
 * EXPO_PUBLIC_PUSH_TOKEN (.github/workflows/ios-notify.yml): neither Apple nor
 * our server is used.
 */
import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const APP = 'io.github.nelloascioneweb.retrodex';
const [device, out] = process.argv.slice(2);
const pictures = resolve(out);
mkdirSync(pictures, { recursive: true });
const en = JSON.parse(readFileSync(new URL('../../../../src/i18n/locales/en.json', import.meta.url), 'utf8'));
const work = mkdtempSync(join(tmpdir(), 'notify-'));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

/** Stands in for Supabase (/rest/v1/rpc/…) and answers the test (/test/…). */
const calls = [];
// An error the app sent by itself, fixed before the player was ever asked.
let fixed = [{ id: 1, kind: 'ruby', game_title: 'Notify Test', note: { en: 'An-error-nobody-wrote-about' }, resolved_at: new Date().toISOString() }];
const last = (name) => calls.findLast(([n]) => n === name)?.[1];
async function until(test) {
  for (let i = 0; i < 40; i++, await wait(500)) if (test()) return;
  throw new Error(`Never happened. Calls: ${JSON.stringify(calls.slice(-6))}`);
}
const texts = {
  skip: en.guide.skip,
  gotIt: en.guide.ok,
  help: en.consent.yes,
  privacy: en.cloud.privacy,
  askError: en.notify.reportsAskError,
  yes: en.notify.yes,
  on: en.notify.reportsOn,
  ok: en.notify.ok,
  back: en.resolved.backToPlaying,
};

async function test(what, arg) {
  if (what === 'texts') return texts;
  if (what === 'picture') execFileSync('xcrun', ['simctl', 'io', device, 'screenshot', join(pictures, `${arg}.png`)]);
  if (what === 'nothing-sent' && last('retrodex_push_set')) throw new Error('This phone was sent before the player said yes');
  if (what === 'known') {
    await until(() => last('retrodex_push_set')?.device?.reports === true);
    const d = last('retrodex_push_set').device;
    if (d.versions !== false || d.store !== 'ios' || d.language !== 'en') throw new Error(`Wrong device: ${JSON.stringify(d)}`);
  }
  if (what === 'push') {
    fixed = [{ id: fixed.length + calls.length, kind: 'user_report', game_title: 'Notify Test', note: { en: arg }, resolved_at: new Date().toISOString() }];
    const file = join(work, 'push.json');
    // As Expo writes them: its "data" is under "body".
    writeFileSync(file, JSON.stringify({ aps: { alert: { title: 'Problem fixed!', body: 'Tap to see what changed.' } }, body: { open: 'reports' } }));
    execFileSync('xcrun', ['simctl', 'push', device, APP, file]);
  }
  if (what === 'seen') await until(() => fixed.length === 0);
  return null;
}

const server = createServer((q, res) => {
  let body = '';
  q.on('data', (d) => (body += d));
  q.on('end', async () => {
    const [, area, ...rest] = q.url.split('/');
    let status = 200;
    let answer = null;
    if (area === 'test') {
      try {
        answer = await test(...rest.map(decodeURIComponent));
      } catch (e) {
        status = 500;
        answer = e.message;
      }
      console.log(status === 200 ? 'ok:' : 'FAILED:', `${rest.join(' ')} ${status === 200 ? '' : answer}`.replace(/\n|\r/g, ''));
    } else {
      const name = rest.at(-1);
      const sent = body ? JSON.parse(body) : {};
      calls.push([name, sent]);
      if (/^\w+$/.test(name)) console.log('app:', name);
      if (name === 'retrodex_resolved_seen') fixed = fixed.filter((r) => !sent.ids.includes(r.id));
      answer = { retrodex_resolved: fixed, retrodex_waiting: 'error' }[name] ?? null;
    }
    res.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(answer));
  });
}).listen(8797, '127.0.0.1');

execFileSync('ruby', [new URL('project.rb', import.meta.url).pathname, work], { stdio: 'inherit' });
const xcode = spawn(
  'xcodebuild',
  ['test', '-project', join(work, 'NotifyTests.xcodeproj'), '-scheme', 'NotifyTests', '-destination', `id=${device}`,
    '-derivedDataPath', join(work, 'build'), '-resultBundlePath', join(pictures, 'result.xcresult')],
  { stdio: 'inherit' },
);
xcode.on('exit', (code) => {
  if (code) execFileSync('xcrun', ['simctl', 'io', device, 'screenshot', join(pictures, 'failed.png')]);
  server.close();
  process.exit(code ?? 1);
});
