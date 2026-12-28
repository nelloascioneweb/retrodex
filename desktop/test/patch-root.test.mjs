// Which folder of a patch goes into the game folder (src/archives.ts; Android and
// iPhone have the same rule in RetrodexEngineModule.kt and RetrodexImport.swift).
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import { patchRoot } from './dist/archives.mjs';

const files = (folder, n) => Array.from({ length: n }, (_, i) => `${folder}/${i}.png`);

test('the folder of the game in a patch', () => {
  const game = mkdtempSync(join(tmpdir(), 'patch-root-'));
  try {
    mkdirSync(join(game, 'Graphics'));
    for (const f of ['Game.rgssad', 'Game.ini', 'Uranium.ini']) writeFileSync(join(game, f), '');
    // A translation with more pictures in its own folder than in Graphics.
    for (const top of ['', 'Patch ITA/'])
      for (const own of [5, 400])
        assert.equal(patchRoot([`${top}Uranium.rgssad`, ...files(`${top}Graphics/Pictures`, 10), ...files(`${top}Italiano/Graphics/Pictures`, own)], game), top);
    // Without the archive: where most of the known folders are, as before.
    assert.equal(patchRoot(['ITA/read me.txt', ...files('ITA/Files/Graphics', 3)], game), 'ITA/Files/');
    assert.equal(patchRoot(files('Graphics/Pictures', 3), game), '');
  } finally {
    rmSync(game, { recursive: true, force: true });
  }
});
