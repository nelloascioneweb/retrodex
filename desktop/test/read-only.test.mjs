// Archives made on Windows can hold read-only files: they stay read-only once
// extracted, and Windows does not replace or delete them (src/clear.ts).
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { after, test } from 'node:test';

import { Engine } from './dist/engine.mjs';
import { GAME, install, make, put, root, seven } from './helpers.mjs';

after(() => rmSync(root, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }));

const locked = (path) => !(statSync(path).mode & 0o200);
const again = (app) => new Engine({ data: join(app.dir, 'data'), engine: 'none', sevenZip: seven, handheld: 'none' }, app.host);

/** A patch with a read-only file in a read-only folder. */
function patch(app, text) {
  const from = join(app.dir, 'from ' + text);
  const file = put(join(from, 'Data', 'Mods', 'mod.rb'), text);
  chmodSync(file, 0o444);
  chmodSync(join(from, 'Data', 'Mods'), 0o555);
  const z = join(app.dir, text + '.zip');
  execFileSync(seven, ['a', '-bso0', z, 'Data'], { cwd: from });
  chmodSync(join(from, 'Data', 'Mods'), 0o755);
  chmodSync(file, 0o644);
  return z;
}

test('a patch with read-only files goes in, and a second one replaces it', async () => {
  const app = make();
  const game = await install(app, GAME());
  const mod = join(game, 'Data', 'Mods', 'mod.rb');
  for (const text of ['one', 'two']) {
    assert.equal(await app.engine.applyPatch(patch(app, text), text + '.zip', 0, game), 1);
    assert.equal(readFileSync(mod, 'utf8'), text);
    assert.equal(locked(mod), false);
    assert.deepEqual(readdirSync(join(app.dir, 'data/temp')), []);
  }
  // Left read-only by an earlier version of the app.
  chmodSync(mod, 0o444);
  await app.engine.applyPatch(patch(app, 'three'), 'three.zip', 0, game);
  assert.equal(readFileSync(mod, 'utf8'), 'three');
  chmodSync(mod, 0o444);
  await app.engine.deleteGame(game);
  assert.equal(existsSync(game), false);
});

test('the app starts with read-only files left among the temporary ones', () => {
  const app = make();
  const left = join(app.dir, 'data/temp/left/Data');
  chmodSync(put(join(left, 'mod.rb')), 0o444);
  chmodSync(left, 0o555);
  again(app);
  assert.equal(existsSync(join(app.dir, 'data/temp')), false);
});

test('the app starts also while Windows holds a temporary folder', async () => {
  const app = make();
  const left = join(app.dir, 'data/temp/left');
  mkdirSync(left, { recursive: true });
  const holder = spawn(process.execPath, ['-e', 'console.log(1); setTimeout(() => {}, 30000)'], { cwd: left });
  try {
    await new Promise((r) => holder.stdout.once('data', r));
    again(app);
    if (process.platform === 'win32') assert.equal(existsSync(left), true);
  } finally {
    const gone = new Promise((r) => holder.once('exit', r));
    holder.kill();
    await gone;
  }
});
