import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import { macUpdateReason } from './dist/mac-update-log.mjs';

const home = mkdtempSync(join(tmpdir(), 'retrodex-home-'));
const app = join(home, 'Applications', 'Retrodex.app');
const program = join(app, 'Contents', 'MacOS', 'Retrodex');
mkdirSync(app, { recursive: true });

test('without a log it still says where the app is', () => {
  assert.equal(macUpdateReason(program, home), `app: ${join('~', 'Applications', 'Retrodex.app')} (can be replaced: yes, its folder: yes)\nno log`);
  assert.match(macUpdateReason('/Volumes/Retrodex 9/Retrodex.app/Contents/MacOS/Retrodex', home), /^app: \/Volumes\/Retrodex 9\/Retrodex\.app \(can be replaced: no, its folder: no\)/);
});

test('the last lines of the log, without the name of the user', () => {
  const folder = join(home, 'Library/Caches/io.github.nelloascioneweb.retrodex.ShipIt');
  mkdirSync(folder, { recursive: true });
  const old = Array.from({ length: 50 }, (_, i) => `old ${i}`);
  writeFileSync(join(folder, 'ShipIt_stderr.log'), [...old, `moving ${app}`, 'from file:///Users/mario.rossi/Library/x', 'Installation error: no permission', ''].join('\n'));
  const said = macUpdateReason(program, home);
  assert.match(said, /Installation error: no permission$/);
  assert.ok(!said.includes(home) && !said.includes('mario') && !said.includes('old 10\n'), said);
});
