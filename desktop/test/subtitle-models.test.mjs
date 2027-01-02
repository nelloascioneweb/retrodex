// The languages of the subtitles: downloaded only when asked, checked, and nothing is left after a failure.
import assert from 'node:assert/strict';
import { readdirSync, rmSync } from 'node:fs';
import { createServer } from 'node:http';
import { join } from 'node:path';
import { after, before, test } from 'node:test';

import { make, root } from './helpers.mjs';

let server;
let answer;
const asked = [];
before(async () => {
  server = createServer((q, s) => (asked.push(q.url), answer(s)));
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  process.env.RETRODEX_SUBTITLES_URL = `http://127.0.0.1:${server.address().port}/`;
});
after(() => {
  server.close();
  rmSync(root, { recursive: true, force: true });
});

test('a file that is not the right one is never kept', async () => {
  const a = make({});
  for (answer of [(s) => s.writeHead(404).end(), (s) => s.end('something else')]) {
    await assert.rejects(a.engine.getSubtitleModel('enit'));
    assert.equal(a.engine.hasSubtitleModel('enit'), false);
    assert.deepEqual(readdirSync(join(a.dir, 'data/subtitles/models')), []);
  }
  assert.deepEqual(asked, ['/enit-1.bin.gz', '/enit-1.bin.gz']);
});

test('only the languages that are known', async () => {
  const a = make({});
  for (const pair of ['itit', '../x', 'constructor', '']) {
    assert.equal(a.engine.hasSubtitleModel(pair), false);
    await assert.rejects(a.engine.getSubtitleModel(pair), /Unknown language/);
  }
  assert.equal(asked.length, 2);
});
