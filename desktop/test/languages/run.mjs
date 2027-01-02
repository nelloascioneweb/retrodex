/**
 * The language found in a real game (language-games.yml), without and with its
 * patch, against expected.txt. The log is public: labels and numbers only.
 *   node desktop/test/languages/run.mjs <slug>     its archives in games/
 */
import { readdirSync, readFileSync, rmSync, statSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { dsCount, gbaCount, rpgCounts, spokenIn } from '../../../src/lib/game-language/core.ts';
import { make, root } from '../helpers.mjs';
import { filesOf } from './files.mjs';

const slug = process.argv[2];
const plain = slug.replace(/-test$/, '');
const expected = Object.fromEntries(
  readFileSync(new URL('expected.txt', import.meta.url), 'utf8').split('\n').filter((l) => l && l[0] !== '#').map((l) => [l.split(' ')[0], l.split(/ +/).slice(1)])
)[plain];
const { engine } = make({ player: [process.execPath, fileURLToPath(new URL('patcher.mjs', import.meta.url))] });
const all = readdirSync('games');
const patch = all.find((f) => f.startsWith(`${slug}-patch.`));
const game = all.find((f) => f !== patch);

process.on('exit', () => rmSync(root, { recursive: true, force: true }));

async function add(name) {
  const path = resolve('games', name);
  const size = statSync(path).size;
  await engine.prepareZip(path, size, 'game');
  return engine.importZip(path, name);
}
async function say(path) {
  const { system = 'rgss', patchLanguage } = engine.listGames().find((g) => g.path === path);
  const files = filesOf(path);
  const from = Date.now();
  const spoken = await spokenIn(files, system);
  const ms = Date.now() - from;
  const c = system === 'rgss' ? await rpgCounts(files) : system === 'nds' ? await dsCount(files, readdirSync(path).find((n) => /\.nds$/i.test(n))) : await gbaCount(files, readdirSync(path).find((n) => /\.gba$/i.test(n)));
  console.log(system, JSON.stringify(spoken), `${ms} ms`, JSON.stringify(c), `from the patch's name: ${patchLanguage ?? '-'}`);
  return (spoken.language ?? 'none') + (spoken.italian && spoken.language !== 'ITA' ? '+ITA' : '');
}

const path = await add(game);
rmSync(join('games', game), { force: true });
// As at the first start, for the games in an archive of their own.
await engine.openArchive(path);
const found = [await say(path)];
if (patch) {
  const file = resolve('games', patch);
  await engine.prepareZip(file, statSync(file).size, 'patch');
  await engine.applyPatch(file, patch, statSync(file).size, path);
  found.push(await say(path));
}
console.log(`RESULT ${plain} ${found.join(' ')}`);
if (!expected) console.log(`::warning::${plain} is not in expected.txt`);
else if (expected.join(' ') !== found.join(' ')) {
  console.log(`::error::${plain}: expected ${expected.join(' ')}, found ${found.join(' ')}`);
  process.exitCode = 1;
}
