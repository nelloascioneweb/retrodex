// Games given out only as an installer: opened like an archive, never run.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { crc32 } from 'node:zlib';

import { archiveType } from './dist/archives.mjs';
import { make, root } from './helpers.mjs';

after(() => rmSync(root, { recursive: true, force: true }));
const maker = join(dirname(fileURLToPath(import.meta.url)), '../../emulators/archive/samples/make.py');
const samples = join(root, 'samples');
const lines = execFileSync(process.platform === 'win32' ? 'python' : 'python3', ['-I', maker, samples, '--print'], { encoding: 'utf8' });
const expected = lines.trim().split(/\r?\n/).map((l) => /^(.+) (\d+) (\w+)$/.exec(l).slice(1));

/** The sample as a player has it. */
function setup(app, sample) {
  const path = join(app.dir, 'gioco_v2_5.exe');
  writeFileSync(path, readFileSync(join(samples, sample + '.bin')));
  return path;
}

for (const sample of ['good', 'old-table'])
  test(`the game inside an installer is imported whole (${sample})`, async () => {
    const app = make();
    const exe = setup(app, sample);
    assert.equal(archiveType(exe), 'exe');
    await app.engine.prepareZip(exe, 1, 'game');
    const info = await app.engine.inspectZip(exe, 'gioco_v2_5.exe');
    assert.equal(info.kind, 'game');
    assert.equal(info.files, expected.length);
    const game = await app.engine.importZip(exe, 'gioco_v2_5.exe');
    assert.match(game, /gioco_v2_5$/);
    for (const [name, size, crc] of expected) {
      const b = readFileSync(join(game, name));
      assert.deepEqual([b.length, crc32(b).toString(16).padStart(8, '0')], [Number(size), crc], name);
    }
    assert.ok(!existsSync(join(game, 'helper.dll')), 'files for other folders are left out');
    assert.equal(app.engine.listGames()[0].title, 'Prova');
    const last = app.host.events.filter(([e]) => e === 'onExtractProgress').at(-1)[1];
    assert.equal(last.done, last.total);
  });

for (const [sample, code] of Object.entries({
  'other-version': 'ERR_INSTALLER',
  'not-inno': 'ERR_INSTALLER',
  'in-pieces': 'ERR_INSTALLER',
  outside: 'ERR_INSTALLER',
  drive: 'ERR_INSTALLER',
  locked: 'ERR_ZIP_PASSWORD',
  'locked-file': 'ERR_ZIP_PASSWORD',
  cut: 'ERR_ZIP_INCOMPLETE',
}))
  test(`an installer that cannot be opened says why (${sample})`, async () => {
    const app = make();
    await assert.rejects(app.engine.prepareZip(setup(app, sample), 1, 'game'), { code });
  });

test('a damaged file stops the import and leaves nothing in the Library', async () => {
  const app = make();
  await assert.rejects(app.engine.importZip(setup(app, 'damaged'), 'gioco.exe'), { code: 'ERR_ZIP_INCOMPLETE' });
  assert.deepEqual(app.engine.listGames(), []);
});
