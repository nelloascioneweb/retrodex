// Pokémon Void's archive, with an invented game packed in the same way.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { existsSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { after, test } from 'node:test';

import { makeGame } from '../../modules/retrodex-engine/test/void/make-game.mjs';
import { make, root } from './helpers.mjs';

after(() => rmSync(root, { recursive: true, force: true }));

test("the author's archive is opened once, and its files are the game's", async () => {
  const { engine, dir, host } = make();
  const game = join(dir, 'data/games/Packed');
  const files = makeGame(game);
  assert.equal(await engine.openArchive(game), true);
  assert.ok(!existsSync(join(game, 'Game.rgssad')));
  for (const [name, sha] of files) assert.equal(createHash('sha256').update(readFileSync(join(game, name))).digest('hex'), sha, name);
  assert.equal(readdirSync(join(game, 'Graphics/Characters')).length, 2);
  const [, last] = host.events.filter(([e]) => e === 'onExtractProgress').at(-1);
  assert.deepEqual([last.path, last.done], [game, last.total]);
  assert.equal(await engine.openArchive(game), false);
  // The game's own files are not the player's saves.
  assert.deepEqual(await engine.listSaves(game), []);
});

test('an archive that cannot be opened stays as it is', async () => {
  const { engine, dir } = make();
  const tries = [
    ['key', 'ERR_ARCHIVE_KEY', { change: ({ pak, exe }) => (exe.fill(7, 1024), { pak, exe }) }],
    ['exe', 'ERR_ARCHIVE_KEY', { change: ({ pak }) => ({ pak }) }],
    ['damaged', 'ERR_ARCHIVE_DAMAGED', { change: ({ pak, exe }) => ((pak[0x60] ^= 1), { pak, exe }) }],
    ['outside', 'ERR_ARCHIVE_DAMAGED', { files: [['../outside.txt', Buffer.from('no'), false]] }],
  ];
  for (const [name, code, options] of tries) {
    const game = join(dir, 'data/games', name);
    makeGame(game, options);
    await assert.rejects(engine.openArchive(game), { code }, name);
    assert.ok(existsSync(join(game, 'Game.rgssad')), name);
  }
  assert.ok(!existsSync(join(dir, 'data/games/outside.txt')));
});
