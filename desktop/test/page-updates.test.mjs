// Corrections without an installer: a pack made by scripts/pack-pages.mjs, from a small server.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { gzipSync } from 'node:zlib';

import { PageUpdates } from './dist/page-updates.mjs';
import { put, root } from './helpers.mjs';

const script = fileURLToPath(new URL('../../scripts/pack-pages.mjs', import.meta.url));
const version = JSON.parse(readFileSync(new URL('../../app.json', import.meta.url), 'utf8')).expo.version;
let count = 0;

function setup() {
  const dir = join(root, 'pages' + ++count);
  const builtIn = join(dir, 'installer');
  put(join(builtIn, 'index.html'), 'installer');
  const server = join(dir, 'server');
  const o = {
    dir: join(dir, 'packs'),
    version,
    builtIn,
    url: '',
    fetch: async (name) => (existsSync(join(server, name)) ? new Response(readFileSync(join(server, name))) : new Response(null, { status: 404 })),
  };
  return {
    o,
    server,
    start: (more) => new PageUpdates({ ...o, ...more }),
    publish(build) {
      const web = join(dir, 'web' + build);
      put(join(web, 'index.html'), 'pages ' + build);
      put(join(web, '_expo', 'static', 'app.js'), 'code ' + build);
      execFileSync(process.execPath, [script, web, server, String(build), 'c0ffee' + build]);
    },
  };
}
const shown = (p) => readFileSync(join(p.root(), 'index.html'), 'utf8');

test('without corrections: the pages of the installer', async () => {
  const p = setup().start();
  assert.equal(p.open(), false);
  assert.equal(await p.check(), false);
  assert.equal(shown(p), 'installer');
  assert.equal(p.running, null);
});

test('a correction waits for the restart, then stays', async () => {
  const s = setup();
  s.publish(3);
  const p = s.start();
  p.open();
  assert.equal(await p.check(), true);
  assert.equal(shown(p), 'installer');
  assert.equal(p.waiting().commit, 'c0ffee3');
  assert.equal(p.open(), true);
  assert.equal(shown(p), 'pages 3');
  assert.equal(readFileSync(join(p.root(), '_expo', 'static', 'app.js'), 'utf8'), 'code 3');
  p.works();
  assert.equal(p.waiting(), null);
  assert.equal(await p.check(), false);

  const later = s.start();
  assert.equal(later.open(), false);
  assert.equal(shown(later), 'pages 3');
  s.publish(4);
  assert.equal(await later.check(), true);
  later.open();
  later.works();
  assert.equal(shown(later), 'pages 4');
  assert.deepEqual(readdirSync(s.o.dir).sort(), [`${version}-4`, 'state.json']);
  // An older one never comes back.
  s.publish(2);
  assert.equal(await later.check(), false);
});

test('a correction that does not open: the good one before comes back, and it is not taken again', async () => {
  const s = setup();
  s.publish(1);
  const p = s.start();
  p.open();
  await p.check();
  p.open();
  p.works();
  s.publish(2);
  await p.check();
  p.open();
  assert.equal(shown(p), 'pages 2');
  assert.equal(p.failed(), true);
  p.open();
  assert.equal(shown(p), 'pages 1');
  assert.equal(await p.check(), false);
  s.publish(3);
  assert.equal(await p.check(), true);
});

test('the app closed twice before it opened: back to the pages before', async () => {
  const s = setup();
  s.publish(1);
  const first = s.start();
  first.open();
  await first.check();
  assert.equal(s.start().open(), true);
  assert.equal(s.start().open(), true);
  const p = s.start();
  assert.equal(p.open(), false);
  assert.equal(shown(p), 'installer');
  assert.equal(await p.check(), false);
});

test('a new installer leaves the old corrections behind', async () => {
  const s = setup();
  s.publish(1);
  const p = s.start();
  p.open();
  await p.check();
  p.open();
  p.works();
  const newer = s.start({ version: '99.0.0' });
  newer.open();
  assert.equal(shown(newer), 'installer');
  assert.deepEqual(readdirSync(s.o.dir), ['state.json']);
  await assert.rejects(newer.check(), /wrong update\.json/);
});

test('damaged, cut or dishonest files are refused', async () => {
  const s = setup();
  s.publish(1);
  const p = s.start();
  p.open();
  const info = JSON.parse(readFileSync(join(s.server, 'update.json'), 'utf8'));
  const good = readFileSync(join(s.server, info.file));
  writeFileSync(join(s.server, info.file), good.subarray(0, -5));
  await assert.rejects(p.check(), /whole/);

  const bad = gzipSync(JSON.stringify({ files: { 'index.html': 'aGk=', '../../outside.txt': 'aGk=' } }));
  writeFileSync(join(s.server, info.file), bad);
  writeFileSync(join(s.server, 'update.json'), JSON.stringify({ ...info, size: bad.length, sha256: createHash('sha256').update(bad).digest('hex') }));
  await assert.rejects(p.check(), /wrong name/);
  assert.equal(existsSync(join(s.o.dir, '..', 'outside.txt')), false);
  assert.equal(p.waiting(), null);
  p.open();
  assert.equal(shown(p), 'installer');
  // A half-written state file does not stop the app.
  writeFileSync(put(join(s.o.dir, 'state.json')), '{"ver');
  s.start().open();
});
