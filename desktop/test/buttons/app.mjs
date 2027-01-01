// The app in its window, for every-button.mjs: real clicks on what a player sees,
// a cloud of its own, invented games, and nothing that leaves this computer.
import { chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { _electron } from 'playwright-core';

import { put, scripts, seven, zip } from '../helpers.mjs';

export const desktop = fileURLToPath(new URL('../..', import.meta.url));
export const root = join(desktop, '..');
export const en = JSON.parse(readFileSync(join(root, 'src/i18n/locales/en.json'), 'utf8'));
export const pictures = join(desktop, 'test', 'pictures');
export const tmp = mkdtempSync(join(tmpdir(), 'retrodex-buttons-'));
/** How long something may take to come: GitHub's machines are slow. */
const PATIENCE = process.env.CI ? 30_000 : 10_000;
export const wait = (ms) => new Promise((r) => setTimeout(r, ms));
export const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
/** A text of the app as it is drawn, whatever goes in its {{places}}. */
export const words = (key) => {
  const find = (from) => key.split('.').reduce((o, k) => o?.[k], from);
  const text = find(en.pc) ?? find(en);
  if (typeof text !== 'string') throw new Error('No text ' + key);
  return new RegExp(`^[^\\p{L}\\p{N}"]*${text.split(/\{\{\w+\}\}/).map(escape).join('.*')}[^\\p{L}\\p{N}.!?…"]*$`, 'iu');
};

// ---------------------------------------------------------- the programs

const PROGRAM = `#!/usr/bin/env node
// Stands for the programs that play the games: what it does is written in play.json, next to the app's data.
const fs = require('node:fs');
const { join, dirname } = require('node:path');
const args = Object.fromEntries([...process.argv.join('\\n').matchAll(/\\n--(\\w+)\\n(.*)/g)].map((m) => [m[1], m[2]]));
if (process.argv[2] === '--patch') {
  fs.writeFileSync(process.argv[5], Buffer.concat([fs.readFileSync(process.argv[3]), Buffer.from('patched')]));
  process.exit(0);
}
const saves = args.saves ?? process.env.RETRODEX_SAVE_DIR;
const data = process.env.RETRODEX_DATA;
const todo = (() => { try { return JSON.parse(fs.readFileSync(join(data, 'play.json'), 'utf8')); } catch { return {}; } })();
fs.appendFileSync(join(data, 'played.txt'), saves + '\\n');
console.log(args.saves ? '[Retrodex] window open' : '[Retrodex] preload active');
for (const [name, base64] of Object.entries(todo.saves ?? {})) fs.writeFileSync(join(saves, name), Buffer.from(base64, 'base64'));
if (todo.report) console.log('[Retrodex] report {}');
setTimeout(() => process.exit(0), todo.ms ?? 300);
`;

/** Electron looks for the programs in desktop/resources. */
export function programs() {
  const at = join(desktop, 'resources');
  for (const file of ['engine/mkxp-z.exe', 'handheld/handheld.exe']) {
    put(join(at, file), PROGRAM);
    chmodSync(join(at, file), 0o755);
  }
  mkdirSync(join(at, '7zip'), { recursive: true });
  copyFileSync(seven, join(at, '7zip/7z'));
  chmodSync(join(at, '7zip/7z'), 0o755);
  copyFileSync(join(desktop, 'build/icon.png'), join(at, 'icon.png'));
}

// ---------------------------------------------------------- the games

/** Games with the same code are the same game for the cloud, whatever their names: each has its own. */
export const rpg = (title, { version = '1', name = title } = {}) =>
  zip(join(tmp, `${name}.zip`), [
    [`${name}/Game.ini`, `[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=${title}\r\n`],
    [`${name}/Data/Scripts.rxdata`, scripts(`p "${title} ${version}"`)],
    [`${name}/Graphics/Titles/title.png`, readFileSync(join(desktop, 'build', 'icon.png'))],
  ]);
export function gba(name, code = 'ZZZE') {
  const b = Buffer.alloc(4096, 1);
  b.fill(0, 0xa0, 0xb0).write(name.toUpperCase().slice(0, 12), 0xa0, 'latin1');
  b.write(code, 0xac, 'latin1');
  b[0xb2] = 0x96;
  return put(join(tmp, `${name}.gba`), b);
}
/** A cartridge save of the player with this number. */
export function cartridge(id, count = 8) {
  const b = Buffer.alloc(0x20000, 0xff);
  for (const [copy, n] of [[(count - 1) % 2, count - 1], [count % 2, count]])
    for (let i = 0; i < 14; i++) {
      const at = copy * 0xe000 + i * 0x1000;
      b.fill(n & 255, at, at + 0xff4);
      const section = (i + n) % 14;
      if (section === 0) b.writeUInt32LE(id, at + 0x0a);
      b.writeUInt16LE(section, at + 0xff4);
      b.writeUInt32LE(0x08012025, at + 0xff8);
      b.writeUInt32LE(n, at + 0xffc);
    }
  return b;
}

// ---------------------------------------------------------- the cloud

/** The real server's code. The pages were built with this address (EXPO_PUBLIC_CLOUD_URL). */
export async function cloud() {
  const { Miniflare } = createRequire(join(root, 'cloud/server/package.json'))('miniflare');
  const server = new Miniflare({
    host: '127.0.0.1',
    port: 8799,
    workers: [
      {
        name: 'cloud',
        modules: [{ type: 'ESModule', path: 'index.js', contents: readFileSync(join(root, 'cloud/server/dist/index.js'), 'utf8') }],
        compatibilityDate: '2026-08-01',
        durableObjects: { PLAYERS: { className: 'Player', useSQLite: true } },
        bindings: { SESSION_SECRET: 'test-secret-test-secret-test-secret-1234', DEV_LOGIN: '1' },
      },
    ],
  });
  await server.ready;
  return server;
}

/** A place for the corrections and the new versions that never answers in time. */
export async function slowUpdates() {
  const server = createServer((_q, res) => void setTimeout(() => res.writeHead(404).end(), 6000));
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  return { url: `http://127.0.0.1:${server.address().port}/`, close: () => (server.closeAllConnections(), server.close()) };
}

// ------------------------------------------------------------ the app

/** What was touched in all the windows: name of the button → how many times. */
export const touched = {};
const open = new Set();
export const closeAll = () => Promise.all([...open].map((a) => a.close().catch(() => {})));
/** What the windows of a scene show when it stops. */
export const show = (scene) => Promise.all([...open].filter((a) => a.name === scene || a.name.startsWith(scene + '-')).map((a) => a.failed()));

/**
 * Opens the app of one player. `who`: the account of the cloud; `data`: a
 * computer that already has something; `before(storage)`: what its pages had kept.
 */
export async function start(name, { data = join(tmp, name), who = name, guide = false, invite = false, updates = 'http://127.0.0.1:9/', releases = [], notices = [], art = [], width } = {}) {
  mkdirSync(data, { recursive: true });
  const home = join(tmp, name + '-home');
  for (const d of ['Desktop', 'Documents', 'Downloads', '.config']) mkdirSync(join(home, d), { recursive: true });
  writeFileSync(join(home, '.config/user-dirs.dirs'), ['DESKTOP', 'DOCUMENTS', 'DOWNLOAD'].map((d) => `XDG_${d}_DIR="$HOME/${d === 'DOWNLOAD' ? 'Downloads' : d[0] + d.slice(1).toLowerCase()}"\n`).join(''));
  const app = await _electron.launch({
    // No other computer can be reached; what the pages ask of them is answered below.
    args: ['--no-sandbox', '--lang=en-US', '--password-store=basic', '--no-proxy-server', '--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1', desktop],
    env: { ...process.env, HOME: home, XDG_CONFIG_HOME: join(home, '.config'), LANGUAGE: 'en', LC_ALL: 'en_US.UTF-8', RETRODEX_DATA: data, RETRODEX_UPDATES_URL: updates },
  });
  const page = await app.firstWindow();
  page.setDefaultTimeout(PATIENCE);
  const errors = [];
  page.on('pageerror', (e) => errors.push(String(e.stack ?? e)));
  const sent = [];
  // Saves that this computer has put in the cloud.
  let copied = 0;
  page.on('response', (r) => void (r.url().includes(':8799/v1/saves/') && r.request().method() !== 'GET' && r.ok() && copied++));
  const answers = { releases, notices, art };
  // Nothing of this test reaches the players' counter, the reports or GitHub.
  await page.route(/^https?:\/\/(?!127\.0\.0\.1)/, async (route) => {
    const url = route.request().url();
    const json = (x) => route.fulfill({ json: x, headers: { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*' } });
    sent.push([url, route.request().postData()]);
    const { hostname } = new URL(url);
    if (hostname === 'api.github.com') {
      // As GitHub does: pre-releases are in the list, a page at a time, and never the latest.
      const { pathname, searchParams } = new URL(url);
      if (!pathname.endsWith('/latest')) return json(answers.releases.slice(0, Number(searchParams.get('per_page') ?? 30)));
      const latest = answers.releases.find((r) => !r.draft && !r.prerelease);
      return latest ? json(latest) : route.fulfill({ status: 404, json: { message: 'Not Found' }, headers: { 'Access-Control-Allow-Origin': '*' } });
    }
    if (url.includes('rpc/retrodex_resolved_seen')) return json(null);
    if (url.includes('rpc/retrodex_resolved')) return json(answers.notices);
    if (url.includes('retrodex-steamgriddb')) return json({ success: true, data: url.includes('autocomplete') ? answers.art.map((n, i) => ({ id: i + 1, name: n })) : [] });
    if (/rpc\/retrodex_(online|heartbeat)/.test(url)) return json({ online: 3, playing: 1 });
    if (hostname.endsWith('.supabase.co')) return json(null);
    return route.abort();
  });
  await app.evaluate(({ dialog, shell, safeStorage }, as) => {
    const g = globalThis;
    // This machine has no keychain.
    if (process.platform === 'linux') safeStorage.setUsePlainTextEncryption(true);
    g.picks = [];
    g.opened = [];
    dialog.showOpenDialog = async () => ({ canceled: !g.picks.length, filePaths: g.picks.shift() ?? [] });
    shell.openExternal = async (url) => {
      g.opened.push(url);
      // The browser of this player, already signed in at the test's provider.
      if (!url.startsWith('http://127.0.0.1:8799/') || g.noBrowser) return;
      const answer = await fetch(`${url}&as=${as}`).then((r) => r.text());
      const back = /http:\/\/127\.0\.0\.1:\d+\/auth\?[^"'<>\s]+/.exec(answer)?.[0].replaceAll('&amp;', '&');
      if (back) await fetch(back);
    };
  }, who);
  // Reloaded with the answers above in place, and past the guide and its invitation.
  await page.evaluate(([g, i]) => {
    localStorage.setItem('retrodex.language', 'en');
    if (!g) localStorage.setItem('retrodex.guide.seen', '1');
    if (!g && !i) localStorage.setItem('retrodex.guide.tutorial', '1');
  }, [guide, invite]);
  const me = {
    name, app, page, data, home, sent, answers, errors,
    /** Real mouse, in the middle of what shows the text. */
    async tap(what, { nth, ...options } = {}) {
      const all = page.getByText(typeof what === 'string' ? words(what) : what).filter({ visible: true });
      await me.press(nth === undefined ? all.last() : all.nth(nth), options);
    },
    /** Something that is on the screen, free, and gets the click; for a while, or away from its middle. */
    async press(what, { hold = 0, position } = {}) {
      await what.click({ trial: true, position });
      // A link in a text may start at the end of a line: its first piece, not the middle of all.
      const b = await what.evaluate((e) => (({ x, y, width, height }) => ({ x, y, width, height }))(e.getClientRects()[0]));
      await page.mouse.move(b.x + (position?.x ?? b.width / 2), b.y + (position?.y ?? b.height / 2));
      await page.mouse.down();
      if (hold) await wait(hold);
      await page.mouse.up();
    },
    /** With the keys, in the box that has just opened: it must be ready by itself. */
    async write(text) {
      const box = page.getByRole('textbox').filter({ visible: true });
      await box.waitFor();
      await me.until(() => box.evaluate((e) => e === document.activeElement), 'the box is ready to be written in');
      await page.keyboard.press('ControlOrMeta+a');
      await page.keyboard.type(text);
    },
    label: (what, options) => me.press(page.getByLabel(what, { exact: true }).filter({ visible: true }).first(), options),
    async see(what) {
      await page.getByText(typeof what === 'string' ? words(what) : what).filter({ visible: true }).first().waitFor();
    },
    async gone(what) {
      for (let i = 0; i < PATIENCE / 100; i++, await wait(100)) if (!(await page.getByText(typeof what === 'string' ? words(what) : what).filter({ visible: true }).count())) {
        // A sheet keeps the keys until it has gone down.
        await wait(300);
        return;
      }
      throw new Error('Still there: ' + what);
    },
    picks: (...files) => app.evaluate((_, f) => void globalThis.picks.push(...f), files.map((f) => [f].flat())),
    opened: () => app.evaluate(() => globalThis.opened.splice(0)),
    /** What the next games do. */
    plays: (todo) => writeFileSync(join(data, 'play.json'), JSON.stringify({ ...todo, saves: Object.fromEntries(Object.entries(todo.saves ?? {}).map(([n, d]) => [n, Buffer.from(d).toString('base64')])) })),
    copied: () => copied,
    played: () => (existsSync(join(data, 'played.txt')) ? readFileSync(join(data, 'played.txt'), 'utf8').trim().split('\n').length : 0),
    save: (game, file) => {
      const dir = join(data, 'saves');
      const folder = existsSync(dir) && readdirSync(dir).find((d) => d.startsWith(game));
      const path = folder && join(dir, folder, file);
      return path && existsSync(path) ? readFileSync(path) : null;
    },
    store: (key, value) => page.evaluate(([k, v]) => (v === undefined ? localStorage.getItem(k) : localStorage.setItem(k, v)), [key, value]),
    async keep() {
      for (const [id, n] of Object.entries(await page.evaluate(() => globalThis.__touched ?? {}).catch(() => ({})))) touched[id] = (touched[id] ?? 0) + n;
    },
    width: (w) => app.evaluate(({ BrowserWindow }, x) => BrowserWindow.getAllWindows()[0].setSize(x, 800), w),
    async reload() {
      await me.keep();
      await page.reload();
      await page.getByText(words('tabs.library')).first().waitFor();
    },
    async go(tab) {
      await me.press(page.getByText(words(`tabs.${tab}`)).filter({ visible: true }).last());
    },
    async options(game) {
      const big = page.getByLabel(new RegExp(`^(${en.library.continue}|${en.library.play}) ${escape(game)}(, .+)?$`, 'i')).filter({ visible: true }).first();
      const small = page.getByLabel(`${en.library.options} ${game}`, { exact: true }).filter({ visible: true }).first();
      if (await small.count()) await me.press(small);
      else await me.press(big.getByLabel(en.library.options, { exact: true }));
      await me.see('library.deleteGame');
      // The sheet slides up.
      await wait(400);
    },
    async menu(game, line) {
      await me.options(game);
      await me.tap(line);
    },
    async play(game) {
      await me.press(page.getByLabel(new RegExp(`^(${en.library.continue}|${en.library.play}) ${escape(game)}(, .+)?$`, 'i')).filter({ visible: true }).first(), { position: { x: 40, y: 40 } });
    },
    async until(test, what) {
      for (let i = 0; i < PATIENCE / 100; i++, await wait(100)) if (await test()) return;
      throw new Error('Never happened: ' + what);
    },
    async add(game, { patch } = {}) {
      await me.go('add');
      await me.picks(game, ...(patch ? [patch] : []));
      await me.tap('add.choose', { nth: 0 });
      await me.see('add.change');
      if (patch) {
        await me.tap('add.choose');
        await me.until(async () => (await page.getByText(words('add.change')).filter({ visible: true }).count()) === 2, 'the patch is chosen');
      }
      await me.tap('add.import');
      await me.gone('add.import');
    },
    async signIn() {
      await me.go('settings');
      await me.tap('cloud.account');
      await me.tap(/^Test$/);
    },
    async close() {
      await me.keep();
      open.delete(me);
      await app.close();
    },
    async failed() {
      mkdirSync(pictures, { recursive: true });
      await page.screenshot({ path: join(pictures, `buttons-${name}.png`), timeout: 5000 }).catch(() => {});
      // What is on top comes last.
      const [text, pressed] = await page.evaluate(() => [document.body.innerText, Object.keys(globalThis.__touched ?? {})]).catch(() => ['', []]);
      console.log(`${name}, on the screen: ${text.replace(/\s+/g, ' ').slice(-900)}\npressed since the start of the page: ${pressed.join(', ')}`);
    },
  };
  open.add(me);
  if (width) await me.width(width);
  await page.reload();
  await page.getByText(words(guide ? 'guide.skip' : 'tabs.library')).first().waitFor();
  return me;
}
