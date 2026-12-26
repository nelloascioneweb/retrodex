/**
 * One real game on the Android emulator: imported from the app with its patch,
 * then started four times with the corrections of SOURCE:
 *   start   as a player: the page of the controls, the title, the first map
 *   maps    maps from all over the game, a save, the texts that name keys
 *   reopen  from the title to the save just made
 *   play    battles, menus, shop, PC, names, egg, evolution
 * What it did is compared with expected/<game>.txt. The log is public: no
 * picture, no file and no words of the game go in it (lines.mjs).
 *   node engine/android/test/games/run.mjs app.apk <slug> <source folder>
 */
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { APP, adb, go, has, install, screen, sh, tap, wait } from '../../../../cloud/phone-test/phone.mjs';
import { gameOf } from './games.mjs';
import { compare, gather, propose } from './lines.mjs';

const [apk, slug, source] = process.argv.slice(2);
const here = fileURLToPath(new URL('.', import.meta.url));
const tools = resolve(here, '../../../ios/test/compat/ingame');
const game = gameOf(slug);
const en = JSON.parse(readFileSync(join(source, 'src/i18n/locales/en.json'), 'utf8'));
const FILES = `/data/data/${APP}/files`;
const QA = `${FILES}/qa`;
const out = resolve('round');
mkdirSync(out, { recursive: true });

// The app's own words: only these may be printed.
const own = new Set();
(function words(o) { for (const v of Object.values(o)) typeof v === 'string' ? own.add(v) : words(v); })(en);
const visible = () => screen().map(([t]) => (own.has(t) ? t : '...')).filter((t, i, all) => t !== all[i - 1]).join(' | ');
const problem = (text) => { rows.push(`step\t${text}`); console.log('PROBLEM', text); };
const rows = [];
const engine = () => sh(`pidof ${APP}:engine || true`).trim();
const size = () => /cur=(\d+)x(\d+)/.exec(sh('dumpsys window displays')).slice(1).map(Number);

async function pick(name) {
  await tap(en.add.choose);
  await wait(4000);
  const row = ([t]) => t.startsWith(name);
  if (!screen().some(row)) {
    await tap('Show roots');
    await tap('Downloads');
    await wait(3000);
  }
  const hit = screen().find(row);
  if (!hit) throw new Error(`the file window does not show ${name}`);
  sh(`input tap ${Math.round(hit[1])} ${Math.round(hit[2])}`);
  // The app copies and reads the whole archive.
  for (const end = Date.now() + 600_000; ; await wait(3000)) {
    const seen = screen().map(([t]) => t);
    if (seen.some((t) => has(t, en.add.change)) && !seen.some((t) => t.startsWith(en.add.checking.slice(0, 8)))) return;
    if (Date.now() > end) throw new Error('the app does not finish reading the file');
  }
}

const notes = () => {
  const file = sh(`find ${FILES}/games -maxdepth 4 -name retrodex.json 2>/dev/null || true`).trim().split('\n')[0];
  if (!file) return null;
  try { return [file, JSON.parse(sh(`cat '${file}'`))]; } catch { return null; }
};

async function importGame() {
  const files = readdirSync('games');
  const patch = files.find((f) => f.startsWith(`${slug}-patch.`));
  const main = files.find((f) => f !== patch);
  for (const f of files) adb('push', join('games', f), `/sdcard/Download/${f}`);
  rmSync('games', { recursive: true });
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await wait(8000);
  if (screen().some(([t]) => has(t, en.guide.skip))) await tap(en.guide.skip);
  await go(en.tabs.add, en.add.choose);
  await pick(main);
  if (patch) await pick(patch);
  await tap(en.add.import);
  const start = Date.now();
  for (;; await wait(5000)) {
    const n = notes();
    if (n && (!patch || n[1].patchedAt)) {
      if (patch) rows.push(`step\timport: the patch changed ${n[1].patchFiles} files, ${n[1].patchNotes ?? 0} notes, ${n[1].patchUnknownSentences ?? 0} unknown sentences`);
      break;
    }
    if (Date.now() - start > 1_500_000) throw new Error(`the import does not finish (screen: ${visible()})`);
    if (screen().some(([t]) => has(t, en.add.importErrorTitle))) throw new Error(`the import failed (screen: ${visible()})`);
  }
  await wait(15_000);
  console.log(`imported in ${Math.round((Date.now() - start) / 1000)} s`);
  sh(`am force-stop ${APP}; rm -f /sdcard/Download/*`);
  const ini = sh(`find ${FILES}/games -maxdepth 5 -iname Game.ini`).trim().split('\n').filter(Boolean);
  if (!ini.length) throw new Error('no Game.ini after the import');
  return ini.sort((a, b) => a.split('/').length - b.split('/').length)[0].trim().replace(/\/[^/]*$/, '');
}

function preload(part) {
  const read = (f) => readFileSync(join(tools, f), 'utf8');
  const mine = (f) => readFileSync(join(here, f), 'utf8');
  const all = [`$RETRODEX_LANG = 'it'\n$RETRODEX_FIRST_TIME = ${part === 'start'}\n$RETRODEX_KEYS = {}`, mine('before.rb'),
    readFileSync(join(source, 'modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb'), 'utf8')];
  if (part === 'start' || part === 'reopen') all.push(mine('start.rb'));
  else {
    all.push(...game.early.map(read), read('qa_core.rb'), read('x_maps.rb'), ...game.late.map(read));
    if (part === 'play') all.push(read('y_play.rb'));
    all.push(...game.own.map(read), mine('round.rb'));
  }
  return all.join('\n');
}

/** Lines of the engine's own log that say why it stopped, cleaned. */
function why() {
  const said = sh(`tail -c 20000 ${FILES}/.engine-stderr 2>/dev/null || true`).split('\n');
  for (const l of said) {
    const m = /^(.*?:\d+:in [`'].*?'): (.*) \(([\w:]+)\)/.exec(l);
    if (m) rows.push(`error\tthe engine\t${m[3]}\t${m[2]}\t${m[1]}`);
  }
  const crash = adb('logcat', '-d', '-b', 'crash').split('\n').map((l) => l.replace(/^.*?DEBUG\s*:\s*/, ''));
  const frames = crash.filter((l) => /^\s*#0\d pc/.test(l)).slice(0, 8).map((l) => l.replace(/^\s*(#\d+) pc \S+\s+\S*\/([^/\s]+)/, '$1 $2').replace(/\(BuildId.*/, ''));
  const signal = crash.find((l) => /^signal \d+/.test(l));
  if (signal) console.log('the engine crashed:', signal.split(',').slice(0, 2).join(','), '\n' + frames.join('\n'));
}

async function run(part, folder, minutes) {
  console.log(`--- ${part}`);
  sh(`am force-stop ${APP}`);
  await wait(1500);
  const started = Date.now();
  const more = `bmap: ${game.bmap ?? 'nil'}, wild: %i[RATTATA GYARADOS], nt: 2, mn: 8, ${game.more}`;
  writeFileSync('preload.rb', preload(part));
  writeFileSync('cfg.rb', `{game: '${game.name}', parts: [:${part}], scene: true, pl: 0, pics: 1, shots: 3, ${more}}`);
  sh(`mkdir -p ${QA} ${FILES}/retrodex; rm -rf ${QA}/round.txt ${QA}/${game.name}`);
  adb('push', 'preload.rb', `${FILES}/retrodex/win32_wrap.ota.rb`);
  adb('push', 'cfg.rb', `${QA}/cfg.rb`);
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`chown -R ${owner}:${owner} ${QA} ${FILES}/retrodex; restorecon -R ${QA} ${FILES}/retrodex; logcat -c -b all`);
  sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath '${folder}'`);
  let raw = '';
  let last = '';
  let moved = Date.now();
  let gone = 0;
  let end;
  while (!end) {
    await wait(4000);
    raw = sh(`cat ${QA}/round.txt 2>/dev/null || true`);
    const mark = raw.length + sh(`cat ${QA}/${game.name}/*.txt 2>/dev/null | wc -c`);
    if (mark !== last) moved = Date.now();
    last = mark;
    const pages = raw.match(/^page\t\w+/gm) ?? [];
    if (/open$/.test(pages.at(-1) ?? '')) {
      const [w, h] = size();
      sh(`input swipe ${w / 2} ${h / 2} ${w / 2} ${h / 2} 200`);
    }
    gone = engine() ? 0 : gone + 1;
    if (/^done\t/m.test(raw)) end = 'done';
    else if (gone > 2) end = 'the game closed';
    else if (Date.now() - moved > 300_000) end = 'the game hangs';
    else if (Date.now() - started > minutes * 60_000) end = 'the time ended';
  }
  const at = raw.split('\n').filter((l) => /^(at|cur|page)\t/.test(l)).at(-1)?.replace('\t', ' ') ?? 'nothing yet';
  console.log(`${part}: ${end} after ${Math.round((Date.now() - started) / 1000)} s, last ${at}`);
  rows.push(...raw.split('\n'));
  if (end !== 'done') {
    problem(`${part}: ${end}${part === 'start' ? '' : ` at ${at}`}`);
    why();
  }
  sh(`am force-stop ${APP}`);
}

try {
  await install(apk);
  const folder = await importGame();
  for (const [part, minutes] of [['start', 6], ['maps', 25], ['reopen', 6], ['play', 25]]) await run(part, folder, minutes);
} catch (e) {
  problem(`the round stopped: ${String(e.message).split('. There is:')[0].split('\n')[0].slice(0, 300)}`);
  why();
}
// Never keep the game.
sh(`am force-stop ${APP}; rm -rf ${FILES}/games /sdcard/Download/*`);

const lines = gather(rows.join('\n'));
const list = join(here, 'expected', `${slug}.txt`);
const { known, missing, red, news } = compare(lines, existsSync(list) ? readFileSync(list, 'utf8') : '');
writeFileSync(join(out, `${slug}.txt`), propose(lines) + '\n');
console.log(`=== ${slug}: what the round saw`);
console.log(lines.join('\n'));
if (!known) console.log(`=== ${slug}: no list yet, expected/${slug}.txt has to be written`);
if (missing.length) console.log(`=== ${slug}: EXPECTED AND NOT SEEN\n${missing.join('\n')}`);
if (red.length && known) console.log(`=== ${slug}: WRONG, AND NOT KNOWN\n${red.join('\n')}`);
if (news.length && known) console.log(`=== ${slug}: new, to add to the list\n${news.join('\n')}`);
const ok = known && !missing.length && !red.length;
if (process.env.GITHUB_STEP_SUMMARY) {
  writeFileSync(process.env.GITHUB_STEP_SUMMARY, `### ${slug}: ${ok ? 'ok' : 'to look at'}\n\n${[...missing.map((l) => `- not seen: ${l}`), ...(known ? red : ['no list yet']).map((l) => `- wrong: ${l}`)].join('\n')}\n`, { flag: 'a' });
}
console.log(`=== ${slug}: ${ok ? 'OK' : 'RED'}`);
process.exit(ok ? 0 : 1);
