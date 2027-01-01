// The newest version of the app among GitHub's releases (src/lib/releases.ts).
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { isNewerVersion, newestRelease } from '../../src/lib/releases.ts';
import { github } from './github.mjs';

const release = (tag_name, files = [], more = {}) => ({
  tag_name, html_url: '', body: '', draft: false, prerelease: false, ...more,
  assets: files.map((name) => ({ name, size: 1, browser_download_url: 'https://github.com/' + name })),
});
const ALL = ['retrodex.apk', 'Retrodex.exe', 'Retrodex.dmg'];
const engines = (n) => Array.from({ length: n }, (_, i) => release(`engine-build--${i}`, ['engine.tar.gz'], { prerelease: true }));

/** A fetch that answers as GitHub does. */
const answers = (releases, asked = []) => async (url) => {
  asked.push(String(url));
  const { status, json } = github(url, releases);
  return Response.json(json, { status });
};
const version = async (wanted, releases, asked) => (await newestRelease(wanted, answers(releases, asked)))?.version;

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

test('something else answering for GitHub is an error too, unless the list is right', async () => {
  const both = (latest, list) => async (url) => Response.json(String(url).endsWith('/latest') ? latest : list);
  for (const odd of [{}, [], { message: 'blocked' }])
    for (const list of [[], {}, [{}]]) await assert.rejects(newestRelease('.dmg', both(odd, list)), /not an answer of GitHub/);
  assert.equal((await newestRelease('.dmg', both({}, [release('v0.2.28', ALL)]))).version, '0.2.28');
});

test('versions compare as numbers', () => {
  assert.ok(isNewerVersion('0.2.10', '0.2.9'));
  assert.ok(!isNewerVersion('0.2.27', '0.2.27'));
  assert.ok(!isNewerVersion('engine-9', '0.2.27'));
});
