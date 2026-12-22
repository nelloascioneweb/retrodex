// After publishing a release on GitHub: writes its version and download links into release.json.
import { readFileSync, writeFileSync } from 'node:fs';

const file = new URL('release.json', import.meta.url);
const old = JSON.parse(readFileSync(file, 'utf8'));
const answer = await fetch('https://api.github.com/repos/nelloascioneweb/retrodex/releases/latest');
if (!answer.ok) throw new Error(`GitHub answered ${answer.status}`);
const { tag_name, assets } = await answer.json();
const version = tag_name.replace(/^v/, '');
const pick = (end) => { const a = assets.find((x) => x.name.endsWith(end)); return a ? { url: a.browser_download_url, size: a.size } : null; };
const files = { apk: pick('.apk'), win: pick('.exe'), mac: pick('.dmg') };
for (const [k, v] of Object.entries(files)) if (!v && old.files[k]) throw new Error(`Release ${tag_name} has no ${k} file: add it on GitHub first.`);
writeFileSync(file, JSON.stringify({ ...old, version, files }, null, 2) + '\n');
console.log(version, files);
console.log('Now check the news in src/strings.js, then run: node build.mjs && node test.mjs');
