/**
 * The two kinds of updates, as a player sees them, from a small server on this computer:
 * a correction without an installer, one that does not open, and a new version.
 *   node test/updates.mjs [the app's program]   (without: Electron with dist/ and resources/)
 * PAGES=<folder of expo export>: these pages instead of the app's own (desktop-update.yml).
 * NEWER=<folder with latest.yml or latest-mac.yml and its file>, NEWER_VERSION: also installs
 *   that version over the program, which must be an installed one.
 * Needs playwright-core. Pictures go to test/pictures.
 */
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { createReadStream, cpSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { homedir, tmpdir } from 'node:os';
import { basename, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { _electron } from 'playwright-core';

const desktop = fileURLToPath(new URL('..', import.meta.url));
const packed = process.argv[2];
const { NEWER, NEWER_VERSION } = process.env;
const { version } = JSON.parse(readFileSync(join(desktop, 'package.json'), 'utf8'));
const pictures = join(desktop, 'test', 'pictures');
mkdirSync(pictures, { recursive: true });
const temp = mkdtempSync(join(tmpdir(), 'retrodex-updates-'));
const data = join(temp, 'Retrodex');
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

const asked = [];
const files = join(temp, 'server');
const server = createServer((req, res) => {
  const [folder, name] = decodeURIComponent(new URL(req.url, 'http://x').pathname).slice(1).split('/');
  asked.push(folder + '/' + name);
  const file = NEWER && folder === 'v' + NEWER_VERSION ? join(NEWER, basename(name)) : join(files, folder, basename(name ?? ''));
  if (!existsSync(file) || !statSync(file).isFile()) return void res.writeHead(404).end();
  res.writeHead(200, { 'Content-Length': statSync(file).size });
  createReadStream(file).pipe(res);
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));

const publish = (web, build) =>
  execFileSync(process.execPath, [join(desktop, '..', 'scripts', 'pack-pages.mjs'), web, join(files, 'desktop-pages-' + version), String(build), 'c0ffee' + build]);
const web = process.env.PAGES || join(desktop, 'resources', 'web');
publish(web, 1);

const app = await _electron.launch({
  ...(packed ? { executablePath: packed, args: [] } : { args: ['--no-sandbox', desktop] }),
  env: { ...process.env, RETRODEX_DATA: data, RETRODEX_UPDATES_URL: `http://127.0.0.1:${server.address().port}/` },
});
const page = await app.firstWindow();
page.setDefaultTimeout(30_000);
// Twice on GitHub's Macs the tutorial was open at its first step after "Got it", and never in 800 tries
// made on purpose: when this test fails, it writes what was touched, saved and drawn.
const notes = [];
await page.evaluate(() => {
  const seen = (globalThis.__seen = [`${innerWidth}x${innerHeight}`]);
  const note = (text) => seen.length < 400 && seen.push(`${Math.round(performance.now())} ${text}`);
  for (const k of ['retrodex.guide.seen', 'retrodex.guide.tutorial']) note(`${k} was ${localStorage.getItem(k)}`);
  for (const type of ['mousedown', 'mouseup', 'click', 'resize', 'error', 'unhandledrejection'])
    addEventListener(type, (e) => note(`${type} ${e.message ?? e.reason ?? ''}${String(e.target?.textContent ?? '').slice(0, 25)} ${e.clientX ?? ''},${e.clientY ?? ''} ${innerWidth}x${innerHeight}`), true);
  const set = Storage.prototype.setItem;
  Storage.prototype.setItem = function (k, v) {
    set.call(this, k, v);
    if (k.startsWith('retrodex.guide')) note(`saved ${k} ${v}`);
  };
  const words = ['Salta', 'Skip', 'Ho capito', 'Got it', 'Riavvia ora', 'Restart now'];
  new MutationObserver((changes) => {
    for (const c of changes)
      for (const [sign, nodes] of [['+', c.addedNodes], ['-', c.removedNodes]])
        for (const n of nodes) {
          const found = words.filter((w) => n.textContent?.includes(w));
          if (found.length) note(sign + found.join());
        }
  }).observe(document, { childList: true, subtree: true });
}).catch((e) => notes.push(`not watched: ${e.message.split('\n')[0]}`));
page.on('framenavigated', (f) => notes.push(`${new Date().toISOString()} opened ${f.url()}`));
const state = () => JSON.parse(readFileSync(join(data, 'pages', 'state.json'), 'utf8'));
const until = async (what, done, seconds = 30) => {
  for (let i = 0; i < seconds * 2; i++) {
    if (await done()) return;
    await wait(500);
  }
  throw new Error('Not in time: ' + what);
};
const good = (build) => () => existsSync(join(data, 'pages', 'state.json')) && state().good?.build === build;
const press = (text) => page.getByText(text).first().click();
const picture = (name) => page.screenshot({ path: join(pictures, name + '.png') });
const call = (name, ...args) => page.evaluate(([n, a]) => window.__retrodexHost.call(n, a), [name, args]);
let failed = null;
try {
  // Nothing of this test may reach the players' counter or the error reports.
  await page.route(/^https:\/\/[^/]+\.supabase\.co\//, (r) => r.abort());
  let releases = [];
  await page.route(/^https:\/\/api\.github\.com\//, (r) => r.fulfill({ json: releases, headers: { 'Access-Control-Allow-Origin': '*' } }));
  // The app may have asked GitHub before the route above was in place: when
  // a newer version is out (a correction for 0.2.18 after 0.2.19), its popup
  // covers the first page. Only that popup, the one with "Download and
  // install", is closed with its own "Later": the correction's popup is the test.
  const install = page.getByText(/^(Scarica e installa|Download and install)$/);
  const laterAtStart = page.getByText(/^(Più tardi|Later)$/);
  // The popups wait for the guide: when the correction is offered, Skip was
  // pressed, also when a slow Mac answered that click too late.
  const restart = page.getByText(/^(Riavvia ora|Restart now)$/);
  const closeNewVersion = async () => {
    if (!(await install.first().isVisible().catch(() => false))) return;
    await page.locator('div').filter({ has: install }).filter({ has: laterAtStart }).last().getByText(/^(Più tardi|Later)$/).first().click();
    await install.first().waitFor({ state: 'detached' });
    console.log('A real new version was offered at start: closed.');
  };
  for (let tries = 0; ; tries++) {
    if (await restart.first().isVisible().catch(() => false)) break;
    await closeNewVersion();
    try {
      const gotIt = page.getByText(/^(Ho capito|Got it)$/).first();
      if (!(await gotIt.isVisible())) await page.getByText(/^(Salta|Skip)$/).first().click({ timeout: tries < 20 ? 1500 : 30_000 });
      await gotIt.click({ timeout: 3000 });
      notes.push(`${new Date().toISOString()} try ${tries}: closed the tutorial`);
      break;
    } catch (e) {
      notes.push(`${new Date().toISOString()} try ${tries}: ${e.message.split('\n')[0]}`);
      if (tries >= 20) {
        // What covers the first page, for the log.
        console.log('Covering Skip:\n' + (await page.locator('body').innerText().catch(() => '?')));
        await picture('skip-covered').catch(() => {});
        throw e;
      }
    }
  }

  // The real new version may come only now.
  for (let i = 0; i < 30 && !(await restart.first().isVisible().catch(() => false)); i++) {
    await closeNewVersion();
    await page.waitForTimeout(1000);
  }
  await restart.first().waitFor();
  await picture('update-1-correction');
  await press(/^(Riavvia ora|Restart now)$/);
  await until('the correction in use', good(1));
  await page.getByText(/^(Impostazioni|Settings)$/).first().click();
  await page.getByText(/c0ffee1/).first().waitFor();
  await picture('update-2-settings');
  console.log('A correction arrives and stays.');
  await app.evaluate(({ shell }) => {
    globalThis.links = [];
    shell.openExternal = async (url) => void globalThis.links.push(url);
  });
  await press(/^(Codice sorgente|Source code)$/);
  await until('the source code in the browser', () => app.evaluate(() => globalThis.links.some((l) => l === 'https://github.com/nelloascioneweb/retrodex')));
  console.log('A link opens in the browser.');

  const broken = join(temp, 'broken');
  cpSync(web, broken, { recursive: true });
  writeFileSync(join(broken, 'index.html'), '<!doctype html><html><head></head><body>broken</body></html>');
  publish(broken, 2);
  await call('checkPage');
  await call('restartPage');
  await page.getByText('broken').waitFor();
  await until('the good pages back', () => state().bad.includes(2) && state().next === null, 90);
  await page.getByText(/^(Impostazioni|Settings)$/).first().waitFor();
  if (!good(1)()) throw new Error('The good correction is gone');
  console.log('A correction that does not open goes away by itself.');

  const mac = process.platform === 'darwin';
  const release = (v) => {
    const name = mac ? `Retrodex-${v}.dmg` : `Retrodex-Setup-${v}.exe`;
    const assets = [{ name, size: 200e6, browser_download_url: 'https://example.org/' + name }];
    return { tag_name: 'v' + v, html_url: 'https://example.org', body: '- A test', draft: false, assets };
  };
  // "Later" closes the popup; the offer stays in Settings.
  const refused = '98.0.0';
  releases = [release(refused)];
  await press(/^(Impostazioni|Settings)$/);
  await press(/^(Cerca aggiornamenti|Check for updates)$/);
  const later = page.getByText(/^(Più tardi|Later)$/);
  await later.first().click();
  await later.first().waitFor({ state: 'detached' });
  console.log('"Later" closes the popup.');

  if (NEWER) {
    if (!mac) {
      // An installer that Windows does not start, as when an antivirus holds it.
      const name = `Retrodex-Setup-${refused}.exe`;
      const bytes = Buffer.from('not a program');
      const sha512 = createHash('sha512').update(bytes).digest('base64');
      mkdirSync(join(files, 'v' + refused), { recursive: true });
      writeFileSync(join(files, 'v' + refused, name), bytes);
      writeFileSync(
        join(files, 'v' + refused, 'latest.yml'),
        `version: ${refused}\nfiles:\n  - url: ${name}\n    sha512: ${sha512}\n    size: ${bytes.length}\npath: ${name}\nsha512: ${sha512}\nreleaseDate: '2026-01-01T00:00:00.000Z'\n`
      );
      await page.getByText(/^(Scarica e installa|Download and install)$/).last().click();
      await page.getByText(/^(Riavvia e installa|Restart and install)$/).last().click();
      await page.getByText(/^(Scarica dal browser|Download in the browser)$/).first().waitFor();
      await picture('update-refused');
      await wait(3000);
      if (app.process().exitCode !== null) throw new Error('The app closed without an installer');
      console.log('With the installer refused the app stays open and offers the browser.');
    }
    // The app's own folder, not the test's: the system opens the new version without the test's settings.
    const own = mac ? join(homedir(), 'Library', 'Application Support', 'Retrodex') : join(process.env.LOCALAPPDATA, 'Retrodex');
    if (existsSync(own) && !process.env.CI) throw new Error('Only on a computer without Retrodex: ' + own);
    rmSync(join(own, 'updates.log'), { force: true });
    // As when the app is opened after the new version has come out.
    releases = [release(NEWER_VERSION)];
    await page.evaluate(() => localStorage.removeItem('retrodex.updates.apkCheck'));
    await page.reload();
    await page.getByText(NEWER_VERSION).first().waitFor();
    await page.getByText(/^(Scarica e installa|Download and install)$/).first().waitFor();
    await picture('update-3-new-version');
    await page.getByText(/^(Scarica e installa|Download and install)$/).last().click();
    await page.getByText(/^(Riavvia e installa|Restart and install)$/).last().waitFor({ timeout: 240_000 });
    await picture('update-4-ready');
    const closed = new Promise((r) => app.process().once('exit', r));
    await page.getByText(/^(Riavvia e installa|Restart and install)$/).last().click().catch(() => {});
    await Promise.race([closed, wait(120_000).then(() => Promise.reject(new Error('The app did not close')))]);
    await until('the new version open', () => existsSync(join(own, 'updates.log')) && readFileSync(join(own, 'updates.log'), 'utf8').includes('Retrodex ' + NEWER_VERSION), 240);
    console.log('The new version is installed and open.');
  }
} catch (e) {
  failed = e;
  console.log([...notes, ...(await page.evaluate(() => globalThis.__seen ?? ['the page was opened again']).catch((x) => [x.message]))].join('\n'));
  await page.screenshot({ path: join(pictures, 'update-failed.png'), timeout: 5000 }).catch(() => {});
}
if (failed || !NEWER) {
  console.log(asked.join('\n'));
  if (existsSync(data)) console.log(readdirSync(data).join(' '));
  for (const f of ['updates.log']) if (existsSync(join(data, f))) console.log(readFileSync(join(data, f), 'utf8'));
}
await Promise.race([app.close().catch(() => {}), wait(10_000)]);
if (failed) {
  console.error(failed);
  process.exit(1);
}
console.log('The updates work.');
process.exit(0);
