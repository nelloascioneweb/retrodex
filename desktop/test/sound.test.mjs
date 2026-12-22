// The spare sound bank for games with MIDI music and no bank of their own.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { existsSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import { createServer } from 'node:http';
import { basename, join } from 'node:path';
import { after, before, test } from 'node:test';

import { GAME, install, make, put, root } from './helpers.mjs';

const BANK = Buffer.alloc(300_000, 'sound');
let server;
let address;
let answer;
before(async () => {
  server = createServer((q, s) => answer(q, s));
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  address = `http://127.0.0.1:${server.address().port}/bank.sf2`;
});
after(() => {
  server.close();
  rmSync(root, { recursive: true, force: true });
});

const app = (url = address, data) =>
  make({ data, sound: { url, size: BANK.length, sha256: createHash('sha256').update(BANK).digest('hex') } });
const MIDI = ['Audio/BGM/Town.MID', 'MThd'];
const CONF = '{\n // "midiSoundFont": "old.sf2",\n "midiSoundFont": "Bank.sf2", /* own */\n}';

test('only a game with MIDI and no bank of its own needs it', async () => {
  const a = app();
  const needs = async (files, name) => a.engine.needsSpareSound(await install(a, [...GAME(), ...files], name + '.zip'));
  assert.equal(await needs([MIDI], 'Midi'), true);
  assert.equal(await needs([['Audio/ME/x/y/win.midi', 'MThd']], 'Deep'), true);
  assert.equal(await needs([['Audio/BGM/a.ogg', 'x']], 'Ogg'), false);
  assert.equal(await needs([], 'Silent'), false);
  assert.equal(await needs([MIDI, ['mkxp.json', CONF], ['bank.SF2', 'x']], 'Own'), false);
  assert.equal(await needs([MIDI, ['mkxp.json', CONF]], 'Lost'), true);
  assert.equal(await needs([MIDI, ['mkxp.json', '{ // "midiSoundFont": "a.sf2",\n}']], 'Comment'), true);
});

test('downloaded once, checked, and nothing is left after a failure', async () => {
  const a = app();
  const dir = join(a.dir, 'data/soundfont');
  const bad = [
    (_q, s) => s.writeHead(404).end(),
    (_q, s) => s.end(BANK.subarray(0, 1000)),
    (_q, s) => s.end(Buffer.alloc(BANK.length)),
    (_q, s) => s.end(Buffer.alloc(BANK.length + 1)),
    (_q, s) => (s.writeHead(200, { 'Content-Length': BANK.length }), s.write(BANK.subarray(0, 1000), () => s.destroy())),
  ];
  for (answer of bad) {
    await assert.rejects(a.engine.getSpareSound());
    assert.equal(a.engine.hasSpareSound(), false);
    assert.deepEqual(readdirSync(dir), []);
  }
  await assert.rejects(app('http://127.0.0.1:9/').engine.getSpareSound());
  let asked = 0;
  answer = (_q, s) => (asked++, s.end(BANK));
  await a.engine.getSpareSound();
  await a.engine.getSpareSound();
  assert.equal(asked, 1);
  assert.equal(a.engine.hasSpareSound(), true);
  assert.equal(readdirSync(dir).length, 1);
});

test('the engine is told where the bank is, only for the games that need it', async () => {
  const a = app(address, 'Niccolò');
  const conf = (path) => JSON.parse(readFileSync(join(a.dir, 'Niccolò/saves', path.split(/[\\/]/).pop(), 'mkxp.json'), 'utf8'));
  const start = async (path) => {
    a.engine.launchGame(path); // No engine in this test: it ends at once.
    while (a.engine.isRunning()) await new Promise((r) => setTimeout(r, 20));
    return conf(path);
  };
  const midi = await install(a, [...GAME(), MIDI], 'Midi.zip');
  const own = await install(a, [...GAME(), MIDI, ['mkxp.json', CONF], ['Bank.sf2', 'x']], 'Own.zip');
  const first = await start(midi);
  assert.match(first.midiSoundFont, /soundfont[\\/]GeneralUser-GS/);
  assert.equal(first.winResizable, true);
  // The engine guesses the encoding: no accents in the file.
  const saved = readFileSync(join(a.dir, 'Niccolò/saves', basename(midi), 'mkxp.json'), 'utf8');
  assert.match(saved, /^[\x00-\x7f]*$/);
  assert.match(first.midiSoundFont, /Niccolò/);
  assert.equal((await start(own)).midiSoundFont, undefined);
  assert.equal(readFileSync(join(own, 'mkxp.json'), 'utf8'), CONF);
  assert.ok(!existsSync(join(midi, 'mkxp.json')));
  // A patch brings a bank: the game's own from now on.
  put(join(midi, 'mkxp.json'), CONF);
  put(join(midi, 'Bank.sf2'));
  assert.equal((await start(midi)).midiSoundFont, undefined);
  // A bank chosen by the player stays, and so does a file written by hand.
  const other = await install(a, [...GAME(), MIDI], 'Other.zip');
  put(join(a.dir, 'Niccolò/saves/Other/mkxp.json'), '{"midiSoundFont":"C:/mine.sf2"}');
  assert.equal((await start(other)).midiSoundFont, 'C:/mine.sf2');
});
