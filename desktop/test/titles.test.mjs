// The names GBA, GB and DS games get by themselves (modules/retrodex-engine/src/titles.ts).
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { nameOfFile, romName, rpgName } from '../../modules/retrodex-engine/src/titles.ts';

test('a tried hack has its name whatever its file is called', () => {
  const rom = (facts) => romName({ title: 'Old', ...facts });
  assert.equal(rom({ romCrc: '57FB78BD', headerCode: 'IMWE', source: 'mio.nds' }), 'Boundless Black 2 DEFINITIVE');
  assert.equal(rom({ romCrc: '4457580c', headerCode: 'IMWE', source: 'BB2.nds' }), 'Boundless Black 2 STANDARD');
  // A version never seen: its header tells the hack, the file the rest.
  assert.equal(rom({ romCrc: '1', headerCode: 'IMWE', source: 'BB2 DEFINITIVE 1.2.0.nds' }), 'Boundless Black 2 DEFINITIVE');
  assert.equal(rom({ romCrc: '1', headerCode: 'IMWE', source: 'Pokemon - Black Version 2 (USA).nds', patchName: 'boundless-black-2-v1.0.9.xdelta' }), 'Boundless Black 2');
  assert.equal(rom({ romCrc: '1', headerCode: 'IMWE', source: 'Black 2.nds', patchName: 'la patch.xdelta' }), 'Boundless Black 2');
  assert.equal(rom({ romCrc: '4B3D4957', headerCode: 'BPRE', source: 'Fire Red.gba', patchName: 'a.ups' }), 'Unbound');
  assert.equal(rom({ romCrc: '4B3D4957', headerCode: 'BPRE', source: 'Fire Red.gba', patchName: 'Pokemon Unbound Official.ups' }), 'Pokemon Unbound');
  assert.equal(rom({ romCrc: 'BD59369C', headerCode: 'IPKJ', source: 'originhg-4.0.3-EN-1.0.0-RC8.nds' }), 'Origin HeartGold');
  assert.equal(rom({ romCrc: 'F2D16EBD', headerCode: 'BPRE', source: 'Fire Red.gba', patchName: 'Rocket_Edition_FINAL_v102.ips' }), 'Rocket Edition');
  assert.equal(rom({ romCrc: 'E6CEE6CB', headerCode: 'AXVE', source: 'Ruby.gba', patchName: '1.0.ips' }), 'Light Platinum');
  assert.equal(rom({ romCrc: 'E6CEE6CB', headerCode: 'AXVE', source: 'Ruby.gba', patchName: 'Pokemon Light Platinum (Ruby USA 1.0).ips' }), 'Pokemon Light Platinum');
  assert.equal(rom({ romCrc: 'CEC21496', headerCode: 'BPEE', source: 'Emerald.gba', patchName: 'Pkmn Team Rocket Edition - Dragonsden -.ups' }), 'Pkmn Team Rocket Edition Dragonsden');
  assert.equal(rom({ romCrc: 'D8C8F65F', headerCode: 'BPEE', source: 'PkmnTeamRocket.gba' }), 'Team Rocket Edition');
  // The names its authors give to the patches, English and Italian.
  assert.equal(rom({ romCrc: '1838FA94', headerCode: 'BPEE', source: 'Emerald.gba', patchName: 'Wishes-of-Tomorrow-ITA-0.9-da-Emerald-USA.bps' }), 'Wishes of Tomorrow');
  assert.equal(rom({ romCrc: '2C2B73A9', headerCode: 'BPEE', source: 'Emerald.gba', patchName: 'wishes-of-tomorrow-1.3.3.bps' }), 'Wishes of Tomorrow');
});

test('the cartridge a patch is for is not part of the name', () => {
  assert.equal(nameOfFile('Wishes-of-Tomorrow-ITA-1.0-da-Emerald-USA.bps'), 'Wishes of Tomorrow');
  assert.equal(nameOfFile('Tiny-Hero-ITA-0.8.2-beta-da-Big-Platinum-USA-Rev1.bps'), 'Tiny Hero');
  assert.equal(nameOfFile('Tiny Hero from Fire Red (USA).ups'), 'Tiny Hero from Fire Red');
  assert.equal(nameOfFile('Quest for Emerald.gba'), 'Quest for Emerald');
  assert.equal(nameOfFile('da Emerald USA.bps'), 'da Emerald');
});

test('other games: from the patch or the file, from the header when those say nothing', () => {
  const rom = (facts) => romName({ title: 'Old', romCrc: '1', romTitle: 'TINY HERO', headerCode: 'ZZZE', ...facts });
  assert.equal(rom({ source: '1636 - Tiny Hero (U)(Someone).gba' }), 'Tiny Hero');
  assert.equal(rom({ source: 'tiny_hero_2 v1.4.gba' }), 'Tiny hero 2');
  assert.equal(rom({ source: '1.gba' }), 'Tiny Hero');
  assert.equal(rom({ source: 'Tiny Hero.gba', patchName: 'big-adventure-3-v2.0b.ups' }), 'Big adventure 3');
  assert.equal(rom({ source: 'Tiny Hero.gba', patchName: 'patch.ups', patchSource: 'Big Adventure (ITA).zip' }), 'Big Adventure');
  assert.equal(rom({ source: 'game.gb', romTitle: '' }), 'Old');
  assert.equal(nameOfFile('Città 2.nds'), 'Città 2');
});

test('two betas of a game do not get the same name', () => {
  assert.equal(nameOfFile('tiny-hero-beta30.nds'), 'Tiny hero beta30');
  assert.equal(nameOfFile('tiny-hero-beta30d.nds'), 'Tiny hero beta30d');
  assert.equal(nameOfFile('Tiny Hero Beta 3.gba'), 'Tiny Hero Beta3');
  assert.equal(nameOfFile('Tiny Hero (Beta 3) (U).gba'), 'Tiny Hero Beta3');
  assert.equal(nameOfFile('Tiny Hero (Beta).gba'), 'Tiny Hero');
  assert.equal(nameOfFile('Tiny Hero beta v1.2.gba'), 'Tiny Hero');
  assert.equal(nameOfFile('Alphabeta 2.gba'), 'Alphabeta 2');
  assert.equal(nameOfFile('beta30.nds'), null);
});

test('an RPG Maker game whose author left "Untitled" takes the name of its folder', () => {
  assert.equal(rpgName('Untitled', 'OneShot The Pancake Episode v1-26-12-10-00'), 'OneShot The Pancake Episode');
  assert.equal(rpgName('Untitled', 'Game'), 'Untitled');
  assert.equal(rpgName('Pokemon Opalo', 'Opalo v2-1-1-0'), 'Pokemon Opalo');
  // Pokemon Infinite Fusion's Game.ini.
  assert.equal(rpgName('infinitefusion', 'Pokemon Infinite Fusion 6.9.5'), 'Infinite Fusion');
});
