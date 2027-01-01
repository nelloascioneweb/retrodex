// Only to look for the cause of the tutorial seen again after it was closed (not for main).
import { execFileSync, spawn } from 'node:child_process';
import { createReadStream, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { _electron } from 'playwright-core';
const D = fileURLToPath(new URL('..', import.meta.url));
const { version } = JSON.parse(readFileSync(join(D, 'package.json'), 'utf8'));
// The finished app (a Mac's .app folder): a new copy at every start, as just installed.
const bundle = process.argv[3];
const web = bundle ? join(bundle, 'Contents', 'Resources', 'web') : join(D, 'resources', 'web');
const js = join(web, '_expo', 'static', 'js', 'web');
const spy = () => {
  const L = (window.__ev = []);
  const t = () => Math.round(performance.now());
  L.push('document ' + Math.round(performance.timeOrigin) + ' ' + innerWidth + 'x' + innerHeight + ' ' + performance.getEntriesByType('navigation')[0]?.type);
  for (const e of ['mousedown', 'mouseup', 'click', 'keydown', 'resize', 'blur', 'focus', 'visibilitychange', 'error', 'unhandledrejection'])
    addEventListener(e, (x) => (e === 'blur' || e === 'focus') && x.target !== window ? 0 : L.push(t() + ' ' + e + ' ' + (x.key ?? '') + (x.message ?? '') + String(x.target?.textContent ?? '').slice(0, 25) + ' @' + x.clientX + ',' + x.clientY + ' ' + innerWidth + 'x' + innerHeight), true);
  // What is drawn: which page of the tutorial comes and goes, and when.
  new MutationObserver((ms) => { for (const m of ms) for (const [how, ns] of [['+', m.addedNodes], ['-', m.removedNodes]]) for (const n of ns) {
    const x = n.textContent ?? '';
    const what = ['Salta', 'Skip', 'Ho capito', 'Got it', 'Riavvia ora', 'Restart now'].filter((w) => x.includes(w));
    if (what.length && n.nodeName !== 'SCRIPT') L.push(t() + ' ' + how + what.join('+') + ' in ' + (m.target.id || m.target.nodeName) + ' ' + x.length);
  } }).observe(document, { childList: true, subtree: true });
  for (const m of ['setItem', 'getItem', 'removeItem', 'clear']) {
    const was = Storage.prototype[m];
    Storage.prototype[m] = function (k, v) { const r = m === 'setItem' ? was.call(this, k, v) : was.call(this, k); if (!k || k.includes('guide')) L.push(t() + ' ' + m + ' ' + k + ' ' + (v ?? r)); return r; };
  }
};
if (!bundle) for (const f of readdirSync(js).filter((f) => f.startsWith('entry-'))) writeFileSync(join(js, f), `(${spy})();\n` + readFileSync(join(js, f), 'utf8'));
const files = mkdtempSync(join(tmpdir(), 'srv-'));
execFileSync(process.execPath, [join(D, '..', 'scripts', 'pack-pages.mjs'), web, join(files, 'desktop-pages-' + version), '1', 'c0ffee1']);
const server = createServer((q, r) => {
  const f = join(files, ...decodeURIComponent(new URL(q.url, 'http://x').pathname).split('/').filter((p) => p && p !== '..'));
  if (!existsSync(f)) return void r.writeHead(404).end();
  r.writeHead(200); createReadStream(f).pipe(r);
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
mkdirSync(join(D, 'test', 'pictures'), { recursive: true });
const end = Date.now() + Number(process.argv[2]) * 1000;
const tried = {};
let n = 0, bad = 0;
while (Date.now() < end) {
  n++;
  // Every second start on a busy computer.
  const busy = n % 2 ? [] : Array.from({ length: 6 }, () => spawn(process.execPath, ['-e', 'for(;;);']));
  const home = mkdtempSync(join(tmpdir(), 'app-'));
  if (bundle) execFileSync('ditto', [bundle, join(home, 'Retrodex.app')]);
  const app = await _electron.launch({ timeout: 90_000, ...(bundle ? { executablePath: join(home, 'Retrodex.app', 'Contents', 'MacOS', 'Retrodex'), args: [] } : { args: ['--no-sandbox', D] }), env: { ...process.env, RETRODEX_DATA: mkdtempSync(join(tmpdir(), 'rdx-')), RETRODEX_UPDATES_URL: `http://127.0.0.1:${server.address().port}/` } });
  const proc = app.process();
  const navigated = [];
  try {
    const page = await app.firstWindow();
    if (bundle) await page.evaluate(spy);
    page.on('framenavigated', (f) => navigated.push(new Date().toISOString() + ' ' + f.url()));
    page.on('crash', () => navigated.push('crash'));
    await page.route(/^https:\/\/([^/]+\.supabase\.co|api\.github\.com)\//, (r) => r.abort());
    const failed = [];
    const t0 = Date.now();
    for (let tries = 0; ; tries++) {
      try {
        const gotIt = page.getByText(/^(Ho capito|Got it)$/).first();
        if (!(await gotIt.isVisible())) await page.getByText(/^(Salta|Skip)$/).first().click({ timeout: tries < 20 ? 1500 : 30_000 });
        await gotIt.click({ timeout: 3000 });
        tried[tries] = (tried[tries] ?? 0) + 1;
        break;
      } catch (e) { failed.push(new Date().toISOString() + ' ' + e.message.split('\n')[0]); if (tries >= 20) throw e; }
    }
    const closedAt = Date.now() - t0;
    await page.getByText(/^(Riavvia ora|Restart now)$/).first().waitFor({ timeout: 20_000 }).catch(() => failed.push('no popup'));
    const open = await page.getByText(/^(Salta|Skip|Ho capito|Got it)$/).first().isVisible();
    const log = [...(await page.evaluate(() => window.__ev)), ...failed, ...navigated].join('\n');
    if (open || failed.includes('no popup')) { bad++; console.log(`=== ${n} STILL OPEN\n${log}`); await page.screenshot({ path: join(D, 'test', 'pictures', `open-${n}.png`) }); }
    else console.log(`=== ${n} closed after ${closedAt} ms, busy ${busy.length}` + (n < 3 ? '\n' + log : ''));
  } catch (e) { console.log(`=== ${n} ${e.message.slice(0, 300)}\n${navigated.join('\n')}`); }
  await Promise.race([app.close().catch(() => {}), new Promise((r) => setTimeout(r, 5000))]);
  proc.kill('SIGKILL');
  busy.forEach((p) => p.kill('SIGKILL'));
  rmSync(home, { recursive: true, force: true });
}
console.log(`${n} starts, ${bad} still open, tries ${JSON.stringify(tried)}`);
process.exit(0);
