/**
 * The picture filters on an emulator, as a player turns them on: in the Settings
 * for an RPG Maker game, then in its menu while it goes on, sideways and upright;
 * a GBA game and a DS one start with the same choice and change it too.
 *   node cloud/phone-test/filters.mjs app.apk hello.gba RetrodexDS.nds
 */
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { check, menu, size, words } from './pad-tools.mjs';
import { APP, adb, find, install, screen, sh, shot, slowDevice, tap, wait } from './phone.mjs';
import { en, FILES } from './small-game.mjs';

const { scripts } = await import('../../desktop/test/zip.mjs');
const [apk, gba, nds] = process.argv.slice(2);
const dir = mkdtempSync(join(tmpdir(), 'filters-'));
const GAMES = `${FILES}/games`;
const chosen = () => sh(`cat ${FILES}/picture-filter 2>/dev/null || true`).trim();
const title = (name) => words[`emu_filter_${name}`];
const entry = (name) => (name === 'none' ? words.emu_filter : words.emu_filter_on.replace('%1$s', title(name)));

// A picture that stands still: slopes in doubled pixels, and words in fine ones.
const GAME = `
Graphics.resize_screen(512, 384)
back = Sprite.new
back.bitmap = b = Bitmap.new(512, 384)
b.fill_rect(0, 0, 512, 384, Color.new(91, 63, 217))
60.times { |y| w = Math.sqrt(900 - (y - 29.5)**2).round; b.fill_rect((128 - w) * 2, 60 + y * 2, w * 4, 2, Color.new(124, 255, 196)) }
b.font.size = 32
b.draw_text(0, 200, 512, 50, 'Words stay as they are', 1)
# How long the pictures take from a change of filter on: the first ones prepare it.
clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
was, times, at = '', [], clock.call
loop do
  Graphics.update
  Input.update
  took, at = ((clock.call - at) * 1000).round, clock.call
  now = Graphics.retrodex_filter
  was, times = now, [] if now != was
  next if times.size == 15
  times << took
  File.open('times.txt', 'a') { |f| f.puts "#{was}: pictures of #{times.join(' ')} ms" } if times.size == 15
end
`;

const times = () => sh(`cat ${GAMES}/FilterGame/times.txt 2>/dev/null || true`);
function look() {
  const raw = execFileSync('adb', ['exec-out', 'screencap'], { maxBuffer: 1 << 27 });
  const points = raw.readUInt32LE(0) * raw.readUInt32LE(4);
  return raw.subarray(raw.length - points * 4);
}
/** How much of the screen differs, in hundredths. */
function apart(a, b) {
  let hits = 0;
  for (let i = 0; i < a.length; i += 4) if (Math.abs(a[i] - b[i]) + Math.abs(a[i + 1] - b[i + 1]) + Math.abs(a[i + 2] - b[i + 2]) > 24) hits++;
  return (hits * 400) / a.length;
}
/** Chooses a filter in the menu of the game that is on. */
async function pick(from, to, rpg, picture) {
  await menu(entry(from), rpg);
  await find(new RegExp(`^${title('lcd')}\\n`));
  if (picture) shot(`${picture}-list`);
  await tap(new RegExp(`^${title(to).replace(/[()]/g, '\\$&')}\\n`));
  await wait(1500);
  if (picture) shot(`${picture}-behind`);
  await tap(words.emu_cheats_back);
  await wait(2500);
  check(chosen() === to, `${to} is the choice from now on`);
}
async function round(name, rpg, order) {
  const seen = {};
  let now = order[0];
  await wait(1500);
  seen[now] = look();
  shot(`${name}-${now}`);
  for (const to of order.slice(1)) {
    await pick(now, to, rpg, to === order[1] ? name : null);
    seen[to] = look();
    shot(`${name}-${to}`);
    const by = apart(seen[now], seen[to]);
    check(by > 0.02, `${name}: the picture changes from ${now} to ${to}, by ${by.toFixed(2)}%`);
    now = to;
  }
}
const kill = async () => {
  sh(`am force-stop ${APP}`);
  await wait(2500);
};
async function rpg(upright) {
  await kill();
  sh(`am start -n ${APP}/com.mkxpz.MainActivity --es gamePath ${GAMES}/FilterGame${upright ? ' --ez upright true' : ''}`);
  await wait(25_000);
  // The page of the controls, at the first start.
  const [w, h] = size();
  for (let i = 0; i < 3; i++) {
    sh(`input swipe ${w / 2} ${h * 0.3} ${w / 2} ${h * 0.3} 200`);
    await wait(3000);
  }
}
async function rom(folder, file, system) {
  await kill();
  sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath ${GAMES}/${folder} --es rom ${GAMES}/${folder}/${file} --es system ${system} --es title Test${system === 'nds' ? " --es variables 'melonds_jit_enable=disabled'" : ''}`);
  await wait(15_000);
}

await slowDevice();
await install(apk);
// The pictures are drawn by the processor here: a slightly smaller screen, but
// not less than this, or lcd and crt fade away because their lines have no room.
sh('wm size 900x2000; wm density 350');
await wait(3000);
try {
  mkdirSync(join(dir, 'FilterGame/Data'), { recursive: true });
  writeFileSync(join(dir, 'FilterGame/Game.ini'), '[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=FilterGame\r\n');
  writeFileSync(join(dir, 'FilterGame/Data/Scripts.rxdata'), scripts(GAME));
  for (const [folder, file, from, system] of [['FilterGba', 'game.gba', gba, 'gba'], ['FilterDs', 'game.nds', nds, 'nds']]) {
    mkdirSync(join(dir, folder));
    writeFileSync(join(dir, folder, file), readFileSync(from));
    writeFileSync(join(dir, folder, 'retrodex.json'), JSON.stringify({ system, rom: file, title: folder, source: file }));
  }
  const owner = sh(`stat -c %U ${FILES}`).trim();
  sh(`mkdir -p ${GAMES}`);
  for (const g of ['FilterGame', 'FilterGba', 'FilterDs']) adb('push', join(dir, g), `${GAMES}/`);
  sh(`chown -R ${owner}:${owner} ${GAMES}; restorecon -R ${GAMES}`);
  check(chosen() === '', 'no filter until the player chooses one');

  // The Settings.
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await wait(8000);
  if (screen().some(([t]) => t === en.guide.skip)) {
    await tap(en.guide.skip);
    await tap(en.guide.ok);
  }
  await tap(en.tabs.settings);
  const [w, h] = size();
  for (let i = 0; i < 15 && !screen().some(([t, , y]) => t === en.settings.filters.crt && y < h * 0.8); i++) {
    sh(`input swipe ${w / 2} ${Math.round(h * 0.7)} ${w / 2} ${Math.round(h * 0.45)} 500`);
    await wait(900);
  }
  shot('settings');
  await tap(en.settings.filters.smooth);
  shot('settings-smooth');
  check(chosen() === 'smooth', 'chosen in the Settings');

  await rpg(false);
  await round('rpg', true, ['smooth', 'lcd', 'crt', 'sharp', 'none']);
  await pick('none', 'crt', true);
  await rpg(true);
  await round('rpg-upright', true, ['crt', 'smooth', 'none', 'smooth', 'none']);
  await pick('none', 'lcd', true);
  await rom('FilterGba', 'game.gba', 'gba');
  await round('gba', false, ['lcd', 'smooth', 'crt', 'sharp', 'none']);
  await pick('none', 'smooth', false);
  await rom('FilterDs', 'game.nds', 'nds');
  await round('ds', false, ['smooth', 'lcd', 'none']);
  console.log('The filters work from the Settings to the games.');
  console.log(times());
} catch (e) {
  console.log(`FAILED ${e.stack}`);
  console.log(times());
  shot('failed');
  console.log(sh(`tail -c 3000 ${FILES}/.engine-stderr 2>/dev/null || true`));
  console.log(adb('logcat', '-d').split('\n').filter((l) => /Retrodex|Handheld|mkxp|filter|ReactNativeJS|FATAL|AndroidRuntime: (?!Calling|Using|Leaving|Shutting|>>>)/.test(l)).slice(-60).join('\n'));
  process.exit(1);
}
process.exit(0);
