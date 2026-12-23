import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import { startInstaller } from './dist/installer.mjs';

test('an installer that goes on running has started', async () => {
  await startInstaller(process.execPath, ['-e', 'setTimeout(() => {}, 2500)']);
});

test('an installer that is closed at once has not started', async () => {
  await assert.rejects(startInstaller(process.execPath, ['-e', 'process.exit(5)'], 5000), /ended at once: 5/);
});

test('an installer that the system refuses has not started', async () => {
  const file = join(mkdtempSync(join(tmpdir(), 'retrodex-installer-')), 'Setup.exe');
  writeFileSync(file, 'not a program');
  await assert.rejects(startInstaller(file, []));
  await assert.rejects(startInstaller(file + '.missing', []), /ENOENT/);
});
