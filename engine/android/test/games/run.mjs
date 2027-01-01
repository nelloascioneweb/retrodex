/**
 * One real game on the Android emulator: imported from the app with its patch,
 * then started four times with the corrections of SOURCE:
 *   start   as a player: the page of the controls, the title, the first map
 *   maps    maps from all over the game, a save, the texts that name keys
 *   reopen  from the title to the save just made
 *   play    battles, menus, shop, PC, names, egg, evolution
 * What it did is compared with expected/<game>.txt. The log is public: no
 * picture, no file and no words of the game go in it (lines.mjs).
 * With FILTERS=1 the picture filters are on, one after the other (filters.rb).
 *   node engine/android/test/games/run.mjs app.apk <slug> <source folder>
 */
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, readlinkSync, rmSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { APP, adb, find, go, has, install, passGuide, screen, sh, tap, wait } from '../../../../cloud/phone-test/phone.mjs';
import { gameOf, plain } from './games.mjs';
import { compare, gather, place, propose } from './lines.mjs';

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
const visible = () => screen().map(([t]) => (own.has(t) ? t.slice(0, 80) : '...')).filter((t, i, all) => t !== all[i - 1]).join(' | ');
const problem = (text) => { rows.push(`step\t${text}`); console.log('PROBLEM', text); };
const rows = [];
const engine = () => sh(`pidof ${APP}:engine || true`).trim();
const size = () => /cur=(\d+)x(\d+)/.exec(sh('dumpsys window displays')).slice(1).map(Number);

/** Chooses a file in the first box still empty: the game's, then the patch's. */
async function pick(name, boxes) {
  await find(en.add.choose);
  const [, x, y] = screen().find(([t]) => has(t, en.add.choose));
  sh(`input tap ${Math.round(x)} ${Math.round(y)}`);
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
  // The app copies and reads the whole archive: then its button says Import.
  let ready = 0;
  for (const end = Date.now() + 300_000; ready < 2; await wait(2000)) {
    const seen = screen();
    // A button is there twice, for its text and for its description.
    const full = new Set(seen.filter(([t]) => has(t, en.add.change)).map(([, , y]) => Math.round(y / 40))).size === boxes;
    ready = full && seen.some(([t]) => has(t, en.add.import)) ? ready + 1 : 0;
    if (Date.now() > end) throw new Error(`the app does not finish reading the file (screen: ${visible()})`);
  }
  console.log(`file ${boxes} chosen`);
}

/** The filter as if chosen in the Settings (PictureFilter.kt reads this file). */
const filters = process.env.FILTERS ? ['smooth', 'lcd', 'crt', 'sharp'] : [];
function choose(name) {
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`echo ${name} > ${FILES}/picture-filter; chown ${owner}:${owner} ${FILES}/picture-filter; restorecon ${FILES}/picture-filter`);
}

/** What the screen looks like, without keeping it: colours in a grid of points. */
function look() {
  const raw = execFileSync('adb', ['exec-out', 'screencap'], { maxBuffer: 1 << 27 });
  const [w, h] = [raw.readUInt32LE(0), raw.readUInt32LE(4)];
  const head = raw.length - w * h * 4;
  const points = [];
  // Down to the bottom, where the texts of a game are: a dialogue that goes on
  // changes nothing in the upper half.
  for (let y = 0.05; y < 0.95; y += 0.01) for (let x = 0.2; x < 0.8; x += 0.005) {
    points.push(raw.readUInt32LE(head + (Math.floor(y * h) * w + Math.floor(x * w)) * 4) & 0xffffff);
  }
  return points;
}

/** A GBA or DS game: it draws, answers to the buttons, and goes on from where it was left. */
async function handheld(folder, info) {
  // Held for a moment, as a finger does: "input keyevent" presses and releases
  // at once, and a slow machine draws no frame between the two, so the game
  // never sees the button. The command wants two keys: MUTE is not the game's.
  const hold = (k) => sh(`input keycombination -t 200 KEYCODE_MUTE KEYCODE_${k}`);
  const key = async (k) => { hold(`BUTTON_${k}`); await wait(500); };
  const emu = () => sh(`pidof ${APP}:emu || true`).trim();
  const open = () => sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath '${folder}' --es rom '${folder}/${info.rom}' --es system ${info.system} --es title Test${info.system === 'nds' ? " --es variables 'melonds_jit_enable=disabled'" : ''}`);
  const resume = () => sh(`find ${FILES}/saves -name resume.state -size +0 2>/dev/null || true`).trim();
  for (const part of ['start', 'reopen']) {
    console.log(`--- ${part}`);
    if (filters.length) choose(part === 'start' ? 'smooth' : 'crt');
    sh('logcat -c -b all');
    open();
    const looks = [];
    for (let i = 0; i < 24; i++) {
      await key(part === 'start' ? (i % 4 === 3 ? 'START' : 'A') : ['A', 'B', 'START', 'R1'][i % 4]);
      if (part === 'reopen') hold(`DPAD_${['DOWN', 'RIGHT', 'UP', 'LEFT'][i % 4]}`);
      await wait(1800);
      looks.push(look());
    }
    const running = emu();
    sh('input keyevent HOME');
    await wait(5000);
    // A page of the game can wait for one button and nothing else: what the
    // console has in its memory tells a game that runs from one that is stuck.
    const state = resume().split('\n')[0];
    const moved = part === 'reopen' && state ? Number(sh(`cmp -l /data/local/tmp/left.state '${state}' | wc -l`).trim()) || 0 : 0;
    if (state) sh(`cp '${state}' /data/local/tmp/left.state`);
    const colors = Math.max(...looks.map((l) => new Set(l).size));
    const changes = looks.filter((l, i) => i && l.some((c, k) => c !== looks[i - 1][k])).length;
    // One character for each look: a new picture or the same.
    console.log(`${part}: up to ${colors} colours, ${changes} changes, ${moved} bytes moved since it was left (${looks.map((l, i) => (i && l.some((c, k) => c !== looks[i - 1][k]) ? 'x' : '.')).join('')})`);
    rows.push(`step\t${part}: the emulator ${running ? 'is running' : 'CLOSED'}, the picture ${colors > 3 ? 'is there' : 'is EMPTY'} and ${changes > 1 || moved > 100 ? 'changes' : 'is STILL'}`);
    const said = adb('logcat', '-d', '-s', 'Retrodex[Handheld]:E').split('\n').filter((l) => / E /.test(l)).length;
    if (said) rows.push(`step\t${part}: ${said} errors in the log`);
    if (!running) why();
    rows.push(`step\t${part}: the point to go on from ${state ? 'is kept' : 'is NOT kept'}`);
    sh(`am force-stop ${APP}`);
    await wait(2000);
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
  await passGuide(en);
  await go(en.tabs.add, en.add.choose);
  await pick(main, 1);
  if (patch) await pick(patch, 2);
  await tap(en.add.import);
  const start = Date.now();
  for (;; await wait(5000)) {
    const n = notes();
    if (n && (!patch || n[1].patchedAt)) {
      if (patch) rows.push(n[1].system ? 'step\timport: the patch is applied' : `step\timport: the patch changed ${n[1].patchFiles} files, ${n[1].patchNotes ?? 0} notes, ${n[1].patchUnknownSentences ?? 0} unknown sentences`);
      break;
    }
    if (Date.now() - start > 1_500_000) throw new Error(`the import does not finish (screen: ${visible()})`);
    if (screen().some(([t]) => has(t, en.add.importErrorTitle))) throw new Error(`the import failed (screen: ${visible()})`);
  }
  await wait(15_000);
  console.log(`imported in ${Math.round((Date.now() - start) / 1000)} s`);
  sh(`am force-stop ${APP}; rm -f /sdcard/Download/*`);
  const [file, info] = notes();
  if (info.system) return { folder: file.replace(/\/[^/]*$/, ''), info };
  const ini = sh(`find ${FILES}/games -maxdepth 5 -iname Game.ini`).trim().split('\n').filter(Boolean);
  if (!ini.length) throw new Error('no Game.ini after the import');
  return { folder: ini.sort((a, b) => a.split('/').length - b.split('/').length)[0].trim().replace(/\/[^/]*$/, ''), info };
}

function preload(part) {
  const read = (f) => readFileSync(join(tools, f), 'utf8');
  const mine = (f) => readFileSync(join(here, f), 'utf8');
  const all = [`$RETRODEX_LANG = 'it'\n$RETRODEX_FIRST_TIME = ${part === 'start'}\n$RETRODEX_KEYS = {}`, mine('before.rb'),
    readFileSync(join(source, 'modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb'), 'utf8'), mine('gone.rb')];
  if (slug === 'oneshot') all.push(read('qa_core.rb'), read('x_maps.rb'), read('y_play.rb'), read('oneshot.rb'), mine('round_oneshot.rb'));
  else if (part === 'start' || part === 'reopen') all.push(mine('start.rb'), game.start ? mine(game.start) : '');
  else {
    all.push(...game.early.map(read), read('qa_core.rb'), read('x_maps.rb'), ...game.late.map(read));
    if (part === 'play' || part === 'fights') all.push(read('y_play.rb'));
    all.push(...game.own.map(read), mine('round.rb'), part === 'fights' ? read('fights.rb') : '');
  }
  if (filters.length) all.push(mine('filters.rb'));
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

/**
 * MB of the emulator itself on this machine, without the phone's memory (its
 * huge pieces): the pictures given to the graphics are there, and
 * dumpsys says 0 for them.
 */
function graphics() {
  try {
    const pid = readdirSync('/proc').find((p) => /^\d+$/.test(p) && readlink(`/proc/${p}/exe`).includes('qemu-system'));
    let huge = false;
    let kb = 0;
    for (const l of readFileSync(`/proc/${pid}/smaps`, 'utf8').split('\n')) {
      const piece = /^([0-9a-f]+)-([0-9a-f]+) /.exec(l);
      if (piece) huge = parseInt(piece[2], 16) - parseInt(piece[1], 16) > 1.5 * 2 ** 30;
      else if (!huge && l.startsWith('Rss:')) kb += Number(/\d+/.exec(l)[0]);
    }
    return Math.round(kb / 1024);
  } catch {
    return '?';
  }
}

function readlink(path) {
  try {
    return readlinkSync(path);
  } catch {
    return '';
  }
}

async function run(part, folder, minutes) {
  console.log(`--- ${part}`);
  sh(`am force-stop ${APP}`);
  await wait(1500);
  const started = Date.now();
  const more = `bmap: ${game.bmap ?? 'nil'}, wild: %i[RATTATA GYARADOS], nt: 2, mn: 8, ${game.more}`;
  writeFileSync('preload.rb', preload(part));
  writeFileSync('cfg.rb', `{game: '${game.name}', parts: [:${part}], scene: true, pl: 0, pics: 1, shots: 3, ${more}}`);
  sh(`mkdir -p ${QA} ${FILES}/retrodex; rm -rf ${QA}/round.txt ${QA}/stack.txt ${QA}/${game.name}`);
  adb('push', 'preload.rb', `${FILES}/retrodex/win32_wrap.ota.rb`);
  adb('push', 'cfg.rb', `${QA}/cfg.rb`);
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`chown -R ${owner}:${owner} ${QA} ${FILES}/retrodex; restorecon -R ${QA} ${FILES}/retrodex; logcat -c -b all`);
  if (filters.length) choose('smooth');
  sh(`rm -f ${QA}/filter.txt`);
  sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath '${folder}'`);
  const drawn = {};
  let raw = '';
  let last = '';
  let moved = Date.now();
  let gone = 0;
  let real = 0;
  let scene = Date.now();
  let seen = 0;
  let end;
  const memory = [];
  let weighed = 0;
  while (!end) {
    await wait(4000);
    raw = sh(`cat ${QA}/round.txt 2>/dev/null || true`);
    if (filters.length) {
      // What reaches the screen: the scripts only see the picture before the filter.
      const now = () => sh(`cat ${QA}/filter.txt 2>/dev/null || true`).trim();
      const name = now();
      const colors = new Set(look()).size;
      if (name && name === now()) (drawn[name] ??= []).push(colors);
    }
    // The app's own lines go on also while the game waits for something.
    const mark = raw.split('\n').filter((l) => !l.startsWith('fix\t')).length + sh(`cat ${QA}/${game.name}/*.txt 2>/dev/null | wc -c`);
    if (mark !== last) moved = Date.now();
    last = mark;
    const steps = raw.split('\n').filter((l) => /^(at|page|step)\t/.test(l)).length;
    if (steps !== seen) scene = Date.now();
    seen = steps;
    const pages = raw.match(/^page\t\w+/gm) ?? [];
    if (/open$/.test(pages.at(-1) ?? '')) {
      const [w, h] = size();
      sh(`input swipe ${w / 2} ${h / 2} ${w / 2} ${h / 2} 200`);
    }
    // A game that reads the buttons in its own way (the languages of Uranium): a real key.
    if ((part === 'start' || part === 'reopen') && Date.now() - scene > 45_000) {
      sh(`input keyevent --longpress KEYCODE_${['ENTER', 'ENTER', 'DPAD_LEFT', 'ENTER', 'DPAD_UP'][real++ % 5]}`);
    }
    const running = engine();
    gone = running ? 0 : gone + 1;
    if (running && Date.now() - weighed > 30_000) {
      weighed = Date.now();
      const m = sh(`dumpsys meminfo ${running} 2>/dev/null || true`);
      const mb = (r) => Math.round((r.exec(m)?.[1] ?? 0) / 1024);
      memory.push(`${mb(/TOTAL PSS:\s*(\d+)/)}/${mb(/Native Heap:\s*(\d+)/)}/${graphics()}`);
    }
    if (/^done\t/m.test(raw)) end = 'done';
    else if (gone > 2) end = 'the game closed';
    else if (Date.now() - moved > (part === 'start' || part === 'reopen' ? 600_000 : 300_000)) end = 'the game hangs';
    else if (Date.now() - started > minutes * 60_000) end = 'the time ended';
  }
  const at = raw.split('\n').filter((l) => /^(at|cur|page)\t/.test(l)).at(-1)?.replaceAll('\t', ' ') ?? 'nothing yet';
  const growing = sh(`cd ${QA}/${game.name} 2>/dev/null && wc -c *.txt || true`).trim().split('\n').map((l) => l.trim().replace(/^(\d+) (.*)\.txt$/, '$2 $1')).join(', ');
  if (end !== 'done') console.log(`written by the tools: ${growing}`);
  console.log(`${part}: ${end} after ${Math.round((Date.now() - started) / 1000)} s, last ${at}`);
  console.log(`${part}: MB in use/native heap/emulator's graphics, every 30 s: ${memory.join(' ')}`);
  rows.push(...raw.split('\n'));
  if (filters.length) {
    console.log(`${part}: colours on the screen with each filter: ${Object.entries(drawn).map(([n, c]) => `${n} ${Math.max(...c)} (${c.filter((x) => x < 4).length} of ${c.length} empty)`).join(', ')}`);
    const refused = sh(`grep -ah 'filter not possible' ${FILES}/.engine-stderr 2>/dev/null || true`).trim() || adb('logcat', '-d').split('\n').filter((l) => l.includes('filter not possible')).join('\n');
    if (refused) problem(`${part}: the engine refuses a filter`), console.log(refused.slice(0, 2000));
    // A quick part ends before every filter had its turn; a loading screen may be black.
    for (const [n, c] of Object.entries(drawn)) if (c.length > 6 && !c.some((x) => x > 3)) problem(`${part}: nothing seen with the filter ${n}`);
  }
  if (end !== 'done') {
    problem(`${part}: ${end}${part === 'start' ? '' : ` at ${at}`}`);
    why();
    const stack = sh(`cat ${QA}/stack.txt 2>/dev/null || true`).trim();
    const pid = engine();
    if (pid) {
      // What the engine does when its scripts say nothing.
      console.log('processor and memory:', sh(`top -b -n 1 -p ${pid} | tail -1`).trim().split(/\s+/).slice(4, 11).join(' '));
      console.log(sh(`debuggerd -b ${pid} 2>/dev/null | grep -E 'lib(mkxp|ruby|SDL)' | head -40 || true`).replace(/^\s*(#\d+) pc (\S+)\s+\S*\/([^/\s]+)/gm, '$1 $2 $3').replace(/\(BuildId.*/g, ''));
    }
    const tables = raw.split('\n').filter((l) => l.startsWith('reading\t')).slice(-3).map((l) => l.slice(8));
    if (tables.length) console.log(`last tables read: ${tables.join(', ')}`);
    if (stack) console.log(`the scripts were at: ${stack.split(' < ').filter((l, i) => !i || !l.includes('win32_wrap')).slice(0, 16).map((l) => `${place(l)}:${/:(\d+)(?::in |$)/.exec(l)?.[1]}`).join(' < ')}`);
  }
  console.log(`${part}: chip:\n` + adb('logcat', '-d').split('\n').filter((l) => /Adreno|graphics chip|pictures emptied/.test(l)).join('\n') + '\n' + sh(`cat ${FILES}/saves/*/mkxp.json 2>/dev/null || true`));
  sh(`am force-stop ${APP}`);
}

try {
  await install(apk);
  const { folder, info } = await importGame();
  // The pictures are drawn by the processor here: a quarter of the points, more frames.
  sh('wm size 540x1200; wm density 210');
  if (info.system) await handheld(folder, info);
  else {
    // FIGHTS: many battles too, in every game or in those named; "only" =
    // nothing else (how much memory they take).
    const fights = [slug, 'yes', 'only'].find((word) => (process.env.FIGHTS ?? '').split(/\s+/).includes(word));
    const parts = [...(fights === 'only' ? game.parts.slice(0, 1) : game.parts), ...(fights ? [['fights', 45]] : [])];
    for (const [part, minutes] of parts.filter(([p]) => p === 'start' || p === 'reopen')) await run(part, folder, minutes);
  }
} catch (e) {
  problem(`the round stopped: ${String(e.message).split('. There is:')[0].split('\n')[0].slice(0, 1500)}`);
  why();
}
// Never keep the game.
sh(`am force-stop ${APP}; rm -rf ${FILES}/games /sdcard/Download/*`);

const lines = gather(rows.join('\n'));
const list = join(here, 'expected', `${plain(slug)}.txt`);
const { known, missing, red, news } = compare(lines, existsSync(list) ? readFileSync(list, 'utf8') : '');
writeFileSync(join(out, `${plain(slug)}.txt`), propose(lines) + '\n');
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
