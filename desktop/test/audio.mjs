/**
 * Headphones that go away and come back while a game plays. Only on GitHub's
 * machines, with virtual sound cards.
 *   node test/audio.mjs <folder of the engine> <tool> one|two [times]
 * The tool is peak.cpp (Windows) or output.c (Mac): "off" and "on" for the
 * headphones, nothing to ask if the default output has sound. one: there is
 * nothing but the headphones; two: the computer has its speakers too.
 */
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';

import { scripts } from './zip.mjs';

const MAC = process.platform === 'darwin';
assert.ok(process.env.CI, 'only on GitHub: it changes the sound output');
const [engine, peak, outputs, times = '12'] = process.argv.slice(2);
const wait = (s) => new Promise((r) => setTimeout(r, s * 1000));

const game = mkdtempSync(join(MAC ? homedir() : tmpdir(), 'retrodex-audio-'));
const saves = join(game, 'saves');
for (const f of ['Data', 'Audio/BGM', 'Audio/SE', 'saves']) mkdirSync(join(game, f), { recursive: true });
writeFileSync(join(game, 'Game.ini'), '[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Audio\r\n');
writeFileSync(join(game, 'Data', 'Scripts.rxdata'), scripts(readFileSync(new URL('./audio.rb', import.meta.url), 'utf8')));
writeFileSync(join(game, 'preload.rb'), '');
function tone(file, seconds, hertz) {
  const rate = 44100;
  const wav = Buffer.alloc(44 + seconds * rate * 2);
  wav.write('RIFF', 0);
  wav.writeUInt32LE(wav.length - 8, 4);
  wav.write('WAVEfmt ', 8);
  [16, 0x10001, rate, rate * 2, 0x100002].forEach((n, i) => wav.writeUInt32LE(n, 16 + i * 4));
  wav.write('data', 36);
  wav.writeUInt32LE(wav.length - 44, 40);
  for (let i = 0; i < seconds * rate; i++) wav.writeInt16LE(Math.round(12000 * Math.sin((i * hertz * 2 * Math.PI) / rate)), 44 + i * 2);
  writeFileSync(join(game, file), wav);
}
tone('Audio/BGM/song.wav', 300, 440);
tone('Audio/SE/beep.wav', 1, 880);

// As in src/engine.ts.
const inside = join(engine, 'Retrodex.app', 'Contents');
const lib = join(inside, 'Resources', 'Ruby', '3.1.0');
const exe = MAC ? join(inside, 'MacOS', 'Retrodex') : join(engine, 'mkxp-z.exe');
const ruby = MAC ? join(lib, readdirSync(lib).find((d) => existsSync(join(lib, d, 'rbconfig.rb')))) : join(engine, 'stdlib');

let log = '';
const p = spawn(exe, [], {
  cwd: engine,
  env: {
    ...process.env,
    RETRODEX_GAME_DIR: game,
    RETRODEX_SAVE_DIR: saves,
    RETRODEX_PRELOAD: join(game, 'preload.rb'),
    RETRODEX_RUBYLIB: ruby,
    ...(MAC && { LC_ALL: 'en_US.UTF-8' }),
    ALSOFT_LOGLEVEL: '2',
  },
});
p.stdout.on('data', (d) => (log += d));
p.stderr.on('data', (d) => (log += d));
let code = null;
p.on('exit', (c) => (code = c ?? -1));

const loud = () => execFileSync(peak, { encoding: 'utf8' }).trim();
const headphones = (on) => execFileSync(peak, [on ? 'on' : 'off'], { stdio: 'inherit' });
/** Where the game is: its clock, the place in the song, its longest pause so far. */
const now = () => {
  for (let i = 0; ; i++) {
    try {
      const [clock, song, pause] = readFileSync(join(saves, 'now'), 'utf8').split(' ').map(Number);
      return { clock, song, pause };
    } catch (e) {
      if (i > 50) throw e;
    }
  }
};
/** The sound is there and the song goes on at its own pace. */
async function plays(when) {
  let was, is, level;
  for (let i = 0; i < 15; i++) {
    was = now();
    level = loud();
    await wait(1);
    is = now();
    const pace = (is.song - was.song) / (is.clock - was.clock);
    console.log(`${when}: level ${level}, song at ${is.song} s, pace ${pace.toFixed(2)}, longest pause ${is.pause} s`);
    if (Number(level) > 0.05 && pace > 0.7 && pace < 1.4) return is;
  }
  throw new Error(`${when}: no music`);
}

const failed = [];
const check = async (what, run) => {
  try {
    await run();
    console.log('ok:', what);
  } catch (e) {
    failed.push(what);
    console.log('FAILED:', what, '\n ', e.message);
  }
};
try {
  for (let i = 0; i < 60 && !existsSync(join(saves, 'now')); i++) await wait(0.5);
  await check('music at the start', () => plays('start'));
  await check('a new song after a jingle cut short', async () => {
    writeFileSync(join(saves, 'cut'), '');
    for (let i = 0; i < 20 && existsSync(join(saves, 'cut')); i++) await wait(0.5);
    await plays('after the jingle');
  });
  await check('the headphones come back and so does the music, from where it was', async () => {
    const was = now();
    headphones(false);
    await wait(5);
    if (outputs === 'two') await plays('on the speakers');
    else console.log('without headphones: level', loud(), now());
    headphones(true);
    const is = await plays('headphones back');
    assert.ok(is.song - was.song < is.clock - was.clock + 2, `the song ran ahead: from ${was.song} to ${is.song}`);
  });
  await check(`${times} more times in the middle of a battle`, async () => {
    writeFileSync(join(saves, 'busy'), '');
    for (let i = 0; i < Number(times); i++) {
      await wait(0.5 + Math.random() * 2);
      headphones(false);
      await wait(0.2 + Math.random() * 3);
      if (i % 4 === 3 && outputs === 'two') {
        // To the end on the speakers.
        rmSync(join(saves, 'busy'));
        await plays('on the speakers');
        writeFileSync(join(saves, 'busy'), '');
      }
      headphones(true);
      const { clock } = now();
      await wait(1.5);
      const is = now();
      assert.ok(is.clock > clock && code === null, 'the game stopped');
      console.log(`time ${i + 1}: longest pause ${is.pause} s`);
    }
    rmSync(join(saves, 'busy'));
    await wait(1);
    await plays('after the battle');
  });
  await check('the game closes', async () => {
    writeFileSync(join(saves, 'end'), '');
    for (let i = 0; i < 20 && code === null; i++) await wait(0.5);
    assert.notEqual(code, null, 'still open');
  });
} finally {
  if (code === null) {
    await wait(35); // a frozen game tells where it stands
    p.kill();
  }
  console.log('--- the engine\n' + log.slice(-12000));
}
if (failed.length) {
  console.log('\nFAILED:\n' + failed.join('\n'));
  process.exit(1);
}
