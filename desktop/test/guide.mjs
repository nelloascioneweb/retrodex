// The tutorial of the first start, touched step by step as a player would: only
// what is really in sight, at the size of small and large screens.
//   node desktop/test/guide.mjs <folder of expo export -p web> [language] [WIDTHxHEIGHT] [phone|windows|mac] [pictures folder]
import { mkdirSync, readdirSync, readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { extname, join, relative, sep } from 'node:path';

const { chromium } = createRequire(import.meta.url)('playwright');
const [web, language = 'it', size = '360x660', os = 'phone', pictures] = process.argv.slice(2);
const [width, height] = size.split('x').map(Number);
const words = JSON.parse(readFileSync(new URL(`../../src/i18n/locales/${language}.json`, import.meta.url), 'utf8'));
// The texts of a computer are the usual ones, with these over them.
if (os !== 'phone') Object.assign(words.guide, words.pc.guide, os === 'mac' ? words.mac.guide : {});
if (pictures) mkdirSync(pictures, { recursive: true });
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.png': 'image/png', '.ttf': 'font/ttf', '.css': 'text/css', '.svg': 'image/svg+xml' };
// Only the files of the export are served, by name: an address never becomes a path.
const files = new Map(readdirSync(web, { recursive: true, withFileTypes: true }).filter((f) => f.isFile())
  .map((f) => join(f.parentPath, f.name)).map((f) => [`/${relative(web, f).split(sep).join('/')}`, f]));
const server = createServer((q, r) => {
  const file = files.get(decodeURIComponent(q.url.split('?')[0])) ?? files.get('/index.html');
  r.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'application/octet-stream' });
  r.end(readFileSync(file));
}).listen(0, 'localhost');
await new Promise((r) => server.once('listening', r));
const address = `http://localhost:${server.address().port}/`;
const browser = await chromium.launch();
const errors = [];

async function open(stored = {}) {
  const context = await browser.newContext({ viewport: { width, height }, locale: language, hasTouch: width < 700 });
  await context.route((u) => u.hostname !== 'localhost', (r) => r.abort());
  await context.addInitScript((s) => {
    for (const [k, v] of Object.entries(s)) if (localStorage.getItem(k) === null) localStorage.setItem(k, v);
  }, { 'retrodex.language': language, ...stored });
  // Stands in for the computer app, with no game.
  if (os !== 'phone') {
    await context.addInitScript((os) => {
      const any = (own, answer) => new Proxy(own, { get: (t, k) => (k in t ? t[k] : k === 'then' ? undefined : answer) });
      globalThis.__RETRODEX_WEB_PREVIEW__ = any({ desktop: any({ os, pageRunning: () => null }, async () => null), addListener: () => ({ remove() {} }) }, () => []);
    }, os);
  }
  const page = await context.newPage();
  page.on('pageerror', (e) => errors.push(e.message));
  await page.goto(address);
  return page;
}
const button = (page, name) => page.getByRole('button', { name, exact: true });
/** Its centre must be in the window and on top: Playwright alone would scroll to it, a player does not know they have to. */
async function touch(page, what, name) {
  await what.waitFor({ timeout: 8000 });
  const box = await what.boundingBox();
  const [x, y] = [box.x + box.width / 2, box.y + box.height / 2];
  if (box.y < 0 || box.y + box.height > height + 1 || box.x < 0 || box.x + box.width > width + 1) throw new Error(`${name}: out of the window ${JSON.stringify(box)}`);
  const top = await what.evaluate((e, [x, y]) => { const t = document.elementFromPoint(x, y); return e === t || e.contains(t); }, [x, y]);
  if (!top) throw new Error(`${name}: something covers it`);
  await page.mouse.click(x, y);
}
const boxHeight = (page) => page.locator('[aria-live=polite]').first().evaluate((e) => e.parentElement.parentElement.getBoundingClientRect().height);
const spoken = (page) => page.locator('[aria-live=polite]').first().getAttribute('aria-label');

try {
  // 1. A new player: every step, first with a wrong touch where something has to be touched.
  let page = await open();
  await button(page, words.guide.skip).waitFor({ timeout: 20_000 });
  await page.waitForTimeout(2600);
  const tall = await boxHeight(page);
  let steps = 0;
  for (; steps < 40; steps++) {
    if (pictures) await page.screenshot({ path: join(pictures, `${String(steps).padStart(2, '0')}.png`) });
    if ((await boxHeight(page)) !== tall) throw new Error(`Step ${steps}: the box changed size`);
    if (await button(page, words.guide.yesHere).count()) break;
    const before = await spoken(page);
    const target = page.getByTestId('guide-target');
    if (await target.count()) {
      const wrong = page.getByTestId('guide-wrong').first();
      const challenge = (await wrong.count()) > 0;
      if (challenge) {
        await touch(page, wrong, `step ${steps}, wrong answer`);
        await page.waitForTimeout(400);
        if ((await spoken(page)) === before) throw new Error(`Step ${steps}: a wrong answer said nothing`);
      } else {
        await page.mouse.click(width / 2, (await page.locator('[aria-live=polite]').first().boundingBox()).y - 60);
        await page.waitForTimeout(150);
        if (!(await target.count()) || (await spoken(page)) !== before) throw new Error(`Step ${steps}: a touch elsewhere went on`);
      }
      await touch(page, target, `step ${steps}, target`);
      if (challenge) {
        await page.waitForTimeout(500);
        if (pictures) await page.screenshot({ path: join(pictures, `${String(steps).padStart(2, '0')}-won.png`) });
        await touch(page, button(page, words.guide.next), `step ${steps}, next`);
      }
    } else {
      await touch(page, button(page, words.guide.next), `step ${steps}, next`);
    }
    await page.waitForFunction((b) => document.querySelector('[aria-live=polite]')?.getAttribute('aria-label') !== b, before, { timeout: 3000 });
    await page.waitForTimeout(pictures ? 2700 : 1300);
  }
  if (steps < 20) throw new Error(`Only ${steps} steps`);
  await touch(page, button(page, words.guide.yesHere), 'the last answer');
  await page.waitForURL(/\/add/, { timeout: 5000 });
  await page.reload();
  await page.waitForTimeout(2500);
  if (await button(page, words.guide.skip).count()) throw new Error('The tutorial came back');
  console.log(`${os} ${language} ${size}: ${steps + 1} steps, box ${tall}`);

  // 2. Who skips sees the three things to know, and can go back to where they were.
  page = await open();
  await touch(page, button(page, words.guide.skip), 'skip');
  await touch(page, button(page, words.guide.resume), 'resume');
  await touch(page, button(page, words.guide.skip), 'skip again');
  await page.waitForTimeout(700);
  if (pictures) await page.screenshot({ path: join(pictures, 'recap.png') });
  await touch(page, button(page, words.guide.ok), 'got it');
  await page.waitForTimeout(900);
  if (await button(page, words.guide.ok).count()) throw new Error('Skipping did not close it');

  // 3. Who had the app: nothing opens by itself; the Library asks once.
  page = await open({ 'retrodex.guide.seen': '1' });
  await button(page, words.guide.inviteNo).waitFor({ timeout: 20_000 });
  if (await button(page, words.guide.skip).count()) throw new Error('It opened by itself');
  if (pictures) await page.screenshot({ path: join(pictures, 'invite.png') });
  await touch(page, button(page, words.guide.inviteNo), 'no, thanks');
  await page.reload();
  await page.waitForTimeout(2500);
  if (await button(page, words.guide.inviteNo).count()) throw new Error('It asked again');

  // 4. Settings: the chapters.
  await page.goto(address + 'settings');
  const row = page.getByRole('button', { name: words.settings.openGuide });
  await row.waitFor({ timeout: 10_000 });
  await row.click();
  await page.waitForTimeout(900);
  if (pictures) await page.screenshot({ path: join(pictures, 'chapters.png') });
  await touch(page, page.getByRole('button', { name: words.guide.ch3 }), 'chapter 3');
  await page.getByTestId('guide-target').waitFor({ timeout: 5000 });
  await touch(page, button(page, words.guide.skip), 'skip from the Settings');
  await page.waitForTimeout(900);
  if (await button(page, words.guide.skip).count()) throw new Error('It did not close');
  if (errors.length) throw new Error('Errors in the page: ' + errors.join('\n'));
  console.log('Skip, invitation and chapters: fine');
} finally {
  await browser.close();
  server.close();
}
