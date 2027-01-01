// The newest version of the app among GitHub's releases (src/lib/releases.ts).
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { isNewerVersion, newestRelease } from '../../src/lib/releases.ts';

const release = (tag_name, files = [], more = {}) => ({
  tag_name, html_url: '', body: '', draft: false, prerelease: false, ...more,
  assets: files.map((name) => ({ name, size: 1, browser_download_url: 'https://github.com/' + name })),
});
const ALL = ['retrodex.apk', 'Retrodex.exe', 'Retrodex.dmg'];
const engines = (n) => Array.from({ length: n }, (_, i) => release(`engine-build--${i}`, ['engine.tar.gz'], { prerelease: true }));

/** GitHub, with these releases, the newest first. */
function github(releases, asked = []) {
  return async (url) => {
    asked.push(String(url));
    const { pathname, searchParams } = new URL(url);
    if (!pathname.endsWith('/latest')) return Response.json(releases.slice(0, Number(searchParams.get('per_page') ?? 30)));
    const latest = releases.find((r) => !r.draft && !r.prerelease);
    return latest ? Response.json(latest) : Response.json({}, { status: 404 });
  };
}
const version = async (wanted, releases, asked) => (await newestRelease(wanted, github(releases, asked)))?.version;

test('the app is found behind any number of engine releases, on every kind of device', async () => {
  for (const n of [0, 19, 20, 100, 500])
    for (const wanted of ['.apk', '.exe', '.dmg']) {
      const asked = [];
      assert.equal(await version(wanted, [...engines(n), release('v0.2.28', ALL), release('v0.2.27', ALL)], asked), '0.2.28', `${n} ${wanted}`);
      assert.equal(asked.length, 1);
    }
});

test('a version still without the file of this device: the one before it', async () => {
  const releases = [...engines(30), release('v0.2.28', ['retrodex.apk']), release('v0.2.27', ALL), release('v0.2.9', ALL)];
  assert.equal(await version('.dmg', releases), '0.2.27');
  assert.equal(await version('.apk', releases), '0.2.28');
});

test('drafts and what is not the app are never offered', async () => {
  assert.equal(await version('.apk', [release('v0.2.28', ALL, { draft: true }), release('v0.2.27', ALL)]), '0.2.27');
  assert.equal(await version('.apk', [release('soundfont-1', ['x.apk']), release('v0.2.27', ALL)]), '0.2.27');
  assert.equal(await version('.apk', engines(3)), undefined);
});

test('GitHub not answering is an error, never "up to date"', async () => {
  await assert.rejects(newestRelease('.apk', async () => Response.json({}, { status: 403 })), /HTTP 403/);
});

test('versions compare as numbers', () => {
  assert.ok(isNewerVersion('0.2.10', '0.2.9'));
  assert.ok(!isNewerVersion('0.2.27', '0.2.27'));
  assert.ok(!isNewerVersion('engine-9', '0.2.27'));
});
