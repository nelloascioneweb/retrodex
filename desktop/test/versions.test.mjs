// The version of a game and of its patch (modules/retrodex-engine/src/versions.ts):
// the lines are those of real games, read on 30 December 2026.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';

import { compareVersions, gameVersions } from '../../modules/retrodex-engine/src/versions.ts';
import { romVersions, rpgFacts } from './dist/version-facts.mjs';
import { install, make, root, scripts, zip } from './helpers.mjs';

const rpg = (source, code = [], more = {}) => {
  const v = gameVersions({ system: 'rgss', source, code, texts: [], patchTexts: [], rom: [], ...more });
  return [v.game, v.patch].filter(Boolean).join(' + ');
};
const rom = (more) => gameVersions({ system: 'gba', code: [], texts: [], patchTexts: [], rom: [], ...more });

test('the scripts say the version of the game, not of its tools', () => {
  const tools = ['VERSION = "21.1"', 'MKXPZ_VERSION = "2.4.2/d13f35c"', 'VERSION = "1.2.0" # No modificar esto', 'GEN_8_VERSION = "1.1.2"'];
  assert.equal(rpg('Anil.zip', ['GAME_VERSION = "4.1.1"', ...tools]), '4.1.1');
  assert.equal(rpg('gioco.zip', tools), '');
  assert.equal(rpg('Reborn.zip', ["GAMEVERSION = '19.5.0'", "VERSION_URL = 'https://x/Reborn_19.5/version.txt'"]), '19.5.0');
  assert.equal(rpg('Rejuvenation-14.0-windows.zip', ["GAME_VERSION = '14.0.27'", "KIRIN_ASSETS_VERSION = '1.0.0'"]), '14.0.27');
  assert.equal(rpg('a.zip', ['GAME_VERSION = Version.new("1.5.5")']), '1.5.5');
  assert.equal(rpg('a.zip', ['$currentGameVersion = "Final 1.0"']), '1.0');
  assert.equal(rpg('a.zip', ['VERSION_JUEGO = "V2.3"']), '2.3');
  assert.equal(rpg('Perseida [BETA 3.05].zip', ['GAME_VERSION = "BETA 3.5"', 'CURRENTVERSION = "Beta 3"']), 'BETA 3.5');
});

test('of two numbers of the same game, the newest', () => {
  assert.equal(rpg('Fusion.zip', ["GAME_VERSION = '6.6.0'", 'GAME_VERSION_NUMBER = "6.9.5"', 'HOENN_VERSION_NUMBER = "1.3.4"']), '6.9.5');
  assert.equal(rpg('Unbreakable Ties 4.9.1 (ENG).zip', ["GAME_VERSION = '1.0.0'", "PUT_VERSION = '4.9.0'"]), '4.9.1');
  assert.equal(rpg('Unbreakable Ties.zip', ["GAME_VERSION = '1.0.0'", "PUT_VERSION = '4.9.0'"]), '4.9.0');
  assert.equal(rpg('GS Vitro[2.0.2].zip', ['VERSION = "1.7"', 'GAME_VERSION = "2.0.3"'], { texts: ['version.txt\t2.0.0'] }), '2.0.3');
  const log = { texts: ['Changelog.txt\tVersion 3.7.1 (19-07-2026)', 'Changelog.txt\tVersion 3.7 (03-07-2026)'] };
  assert.equal(rpg('FireAsh-ITA-main.zip', ["GAME_VERSION = '3.7.0'"], log), '3.7.1');
  // A constant nobody updates against the name the author gave.
  assert.equal(rpg('TGOM RankUp v0.2.1.zip', ['GAME_VERSION = "5.0.0"', 'VERSION = "20.1"'], { iniTitle: 'This Gym of Mine v20.1' }), '0.2.1');
});

test('without a number in the scripts: the names, the title, version.txt', () => {
  assert.equal(rpg('OPALO V2.11.zip'), '2.11');
  assert.equal(rpg('gioco.zip', [], { folder: 'Pokemon Z v2.19' }), '2.19');
  assert.equal(rpg('ReminiscenciaV2_3.zip'), '2.3');
  assert.equal(rpg('PokemonInsurgence-2.0.3-windows-x86_64.zip'), '2.0.3');
  assert.equal(rpg('Insurgence-windows-x86_64.zip'), '');
  assert.equal(rpg('SolarLight1.0.1.zip'), '1.0.1');
  assert.equal(rpg('gioco.zip', [], { iniTitle: 'Pokémon Void 0.1.5' }), '0.1.5');
  assert.equal(rpg('gioco.zip', ['VERSION = "20.1"'], { iniTitle: 'My game v20.1' }), '');
  assert.equal(rpg('Desolation.zip', ['GAMEVERSION = "e6"'], { texts: ['version.txt\t6.0.0'] }), '6.0.0');
  assert.equal(rpg('OneShot v1-26-12-10-00.zip'), '');
  assert.equal(rpg('Uranium 141.zip', [], { texts: ['README Uranium 1.0.txt\tPokemon Uranium 1.0 Contents'] }), '');
  assert.equal(rpg('Africanvs Definitive Edition ITA [PC].zip', [], { texts: ['Changelog.txt\t-Bugs reportados desde la 1.10'] }), '');
});

test('dots in place of spaces in a name', () => {
  assert.equal(rpg('Void.Part.1.REDUX.-.1.0.0.zip'), '1.0.0');
  assert.equal(rpg('Prova.v.2.11.ENG.zip'), '2.11');
});

test('the patch has a version of its own', () => {
  const z = ['CHANGELOG.txt\tv1.0  -  dicembre 2026  -  Prima uscita', 'CHANGELOG.txt\tVersione del gioco provata: v2.19 in spagnolo', 'LEGGIMI PRIMA.txt\tTraduzione di itsDEEZ  -  patch v1.0', 'LEGGIMI PRIMA.txt\tIMPORTANTE: la patch funziona SOLO con la v2.19 del gioco,'];
  const patch = { patchName: 'Z - Patch Italiana by itsDEEZ.zip', patchLanguage: 'ITA' };
  assert.equal(rpg('Z V2.19.zip', [], { ...patch, patchTexts: z }), '2.19 + 1.0');
  // Put on before 0.2.28: its papers are beside the game.
  assert.equal(rpg('Z V2.19.zip', [], { ...patch, texts: z }), '2.19 + 1.0');
  // Added already patched.
  assert.equal(rpg('Z V2.19 ITA.zip', [], { texts: z }), '2.19 + 1.0');
  assert.equal(rpg('Rejuvenation-14.0.zip', [], { patchName: 'rejuvenation-ita-patch-v1.1.zip', patchTexts: ['README.md\t**135.033 stringhe su 135.033**, il 99,9% del testo'] }), '14.0 + 1.1');
  assert.equal(rpg('Uranium.zip', [], { ...patch, patchTexts: ['CHANGELOG.txt\tv1.2  -  29 dicembre 2026', 'CHANGELOG.txt\t* Il resto è uguale alla v1.1'] }), '1.2');
  assert.equal(rpg('Reunion.zip', ['GAME_VERSION = "3.8.0"'], patch), '3.8.0');
  // Already translated, with the number of the translation in the name.
  assert.equal(rpg('Reunion ITA v2.0.zip', ['GAME_VERSION = "3.8.0"']), '3.8.0 + 2.0');
});

test('a ROM: the number of its patch, or the one written inside', () => {
  const of = (more) => rom(more).game;
  assert.equal(of({ source: 'FireRed.gba', patchName: 'Unbound Official.ups', patchSource: 'Unbound Official Patch 2.1.1+.zip' }), '2.1.1');
  assert.equal(of({ source: 'FireRed.gba', patchName: 'Odyssey.ups', rom: ['4.1.1'] }), '4.1.1');
  assert.equal(of({ source: 'FireRed (USA 1.0).gba' }), undefined);
  assert.equal(of({ patchName: 'Light Platinum (Ruby USA 1.0).ips' }), undefined);
  assert.equal(of({ patchName: 'a.ips', rom: ['1.5', '3.2'] }), undefined);
  assert.equal(of({ patchName: 'a 1.5.ips', rom: ['1.5', '3.2'] }), '1.5');
  assert.equal(of({ patchName: 'boundless-black-2-v1.0.9.xdelta' }), '1.0.9');
  assert.equal(of({ source: 'originhg-4.0.3-EN-1.0.0-RC8.nds' }), '4.0.3');
  assert.equal(of({ source: 'Quetzal English Alpha 9v1.gba' }), 'ALPHA 9v1');
  assert.equal(of({ source: 'leggende-sa-beta30d.nds' }), 'BETA 30d');
  assert.deepEqual(rom({ source: 'x.nds' }), { game: undefined });
  // Wishes of Tomorrow 1.3.1: the Italian patch has a number of its own.
  assert.deepEqual(rom({ patchName: 'Wishes-of-Tomorrow-ITA-0.9-da-Emerald-USA.bps', rom: ['1.3.1'] }), { game: '1.3.1', patch: '0.9' });
  assert.deepEqual(rom({ patchName: 'wishes-of-tomorrow-1.3.3.bps', rom: ['1.3.3'] }), { game: '1.3.3' });
  assert.deepEqual(rom({ patchName: 'Hack ITA 1.5.1.bps', rom: ['1.5'] }), { game: '1.5.1' });
});

test('the older of two', () => {
  assert.ok(compareVersions('2.9', '2.11') < 0);
  assert.ok(compareVersions('2.0', '2.0.0') === 0);
  assert.ok(compareVersions('BETA 3.5', '3.5') < 0);
});

test('the lines are found in the files, kept with the game, and looked for again after a patch', async () => {
  const app = make();
  const game = await install(app, [
    ['Game.ini', '[Game]\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Prova\r\n'],
    ['Data/Scripts.rxdata', scripts('module Settings\r\n  GAME_VERSION = "2.0.3"\r\n  if VERSION == "9.9.9"\r\nend')],
    ['Data/Scripts/002_b.rb', "ESSENTIALS_VERSION = '21.1'\n"],
    ['CHANGELOG.txt', '\uFEFFVersion 2.0.4\n\tFixed 1.1 things\nno number'],
    ['notes.txt', '7.7'],
  ], 'Prova.zip');
  const facts = await app.engine.versionFacts(game);
  assert.deepEqual(facts.code, ['GAME_VERSION = "2.0.3"', "ESSENTIALS_VERSION = '21.1'"]);
  assert.deepEqual(facts.texts, ['CHANGELOG.txt\tVersion 2.0.4', 'CHANGELOG.txt\tFixed 1.1 things']);
  assert.deepEqual(gameVersions(facts), { game: '2.0.4', patch: undefined });

  const key = () => app.engine.listGames()[0].versionKey;
  const before = key();
  await app.engine.keepVersions(game, before, 'found');
  assert.equal(app.engine.listGames()[0].versions, 'found');

  const patch = zip(join(app.dir, 'Prova ITA.zip'), [['Patch/LEGGIMI.txt', 'Versione patch: v1.6\n'], ['Patch/Data/Map001.rxdata', 'ita']]);
  const size = app.engine.picked(patch).size;
  await app.engine.prepareZip(patch, size, 'patch');
  const texts = await app.engine.patchTexts(patch);
  assert.deepEqual(texts, ['LEGGIMI.txt\tVersione patch: v1.6']);
  await app.engine.applyPatch(patch, 'Prova ITA.zip', size, game);
  await app.engine.keepPatchTexts(game, texts);
  assert.notEqual(key(), before);
  // Found for the game as it was: too late.
  await app.engine.keepVersions(game, before, 'old');
  assert.equal(app.engine.listGames()[0].versions, 'found');
  assert.equal(gameVersions(await app.engine.versionFacts(game)).patch, '1.6');
});

test('the same lines as on the phones', { skip: !hasRuby() }, () => {
  const cloud = new URL('../../modules/retrodex-engine/test/cloud/', import.meta.url).pathname;
  const games = mkdtempSync(join(root, 'games-'));
  execFileSync('ruby', [join(cloud, 'make-games.rb'), games]);
  const { code, texts } = rpgFacts(join(games, 'v'));
  const found = [...code.map((l) => `code ${l}`), ...texts.map((l) => `text ${l}`), ...romVersions(join(games, 'v.gba')).map((l) => `rom ${l}`)];
  assert.deepEqual(found, readFileSync(join(cloud, 'versions-expected.txt'), 'utf8').trimEnd().split('\n'));
});

function hasRuby() {
  try {
    execFileSync('ruby', ['-v']);
    return process.platform !== 'win32';
  } catch {
    return false;
  }
}
