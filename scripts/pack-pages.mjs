// The app's pages in one file, for the computers that have this version
// (desktop/src/page-updates.ts opens it).
//   node scripts/pack-pages.mjs <folder of expo export -p web> <output folder> <build number> <commit>
import { createHash } from 'node:crypto';
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, relative, sep } from 'node:path';
import { gzipSync } from 'node:zlib';

const [web, out, build, commit] = process.argv.slice(2);
if (!(Number(build) > 0) || !commit) throw new Error('pack-pages.mjs <pages> <output> <build> <commit>');
const files = {};
for (const e of readdirSync(web, { recursive: true, withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) {
  if (!e.isFile()) continue;
  const path = join(e.parentPath, e.name);
  files[relative(web, path).split(sep).join('/')] = readFileSync(path).toString('base64');
}
if (!files['index.html']) throw new Error('No index.html in ' + web);
const bytes = gzipSync(JSON.stringify({ files }), { level: 9 });
const info = {
  version: JSON.parse(readFileSync(new URL('../app.json', import.meta.url), 'utf8')).expo.version,
  build: Number(build),
  commit,
  created: new Date().toISOString(),
  file: `pages-${build}.json.gz`,
  size: bytes.length,
  sha256: createHash('sha256').update(bytes).digest('hex'),
};
mkdirSync(out, { recursive: true });
writeFileSync(join(out, info.file), bytes);
writeFileSync(join(out, 'update.json'), JSON.stringify(info, null, 2) + '\n');
console.log(info);
