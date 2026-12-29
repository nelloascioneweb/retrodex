// Checks the built site: node build.mjs && node test.mjs
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const DIST = fileURLToPath(new URL('dist/', import.meta.url));
const ORIGIN = 'https://retrodex.it';
const problems = [];
const pages = new Map(readdirSync(DIST, { recursive: true }).filter((f) => f.endsWith('.html')).map((f) => {
  const f2 = f.replaceAll('\\', '/');
  return [f2 === 'index.html' ? '/' : '/' + f2.replace(/(\/index)?\.html$/, ''), readFileSync(DIST + f, 'utf8')];
}));
const all = (s, re) => [...s.matchAll(re)].map((m) => m[1]);
const seen = new Map();

for (const [path, page] of pages) {
  const bad = (m) => problems.push(`${path}: ${m}`);
  const lost = path.endsWith('404') || path.endsWith('/macos12');
  if (all(page, /(<h1)/g).length !== 1) bad('needs exactly one h1');
  if (/undefined|NaN|\{[a-z]\}|Pok[eé]mon/.test(page.replace(/<(script|style)[^>]*>.*?<\/\1>/gs, ''))) bad('unfinished text or a name we do not use');
  for (const img of all(page, /(<img[^>]*>)/g)) if (!/ alt="/.test(img) || !/ width="/.test(img)) bad(`image without alt or size: ${img}`);
  if (/"https:\/\/apps\.apple\.com\/(?:it\/)?app\/id(?!\d{9,}")/.test(page)) bad('the App Store link has no app number: set APP_STORE in src/pages-shared.js');
  let level = 0;
  for (const h of all(page, /<h([1-6])/g).map(Number)) { if (h > level + 1) bad(`heading jumps from h${level} to h${h}`); level = h; }
  for (const to of all(page, / (?:href|src)="(\/[^"]*)"/g)) {
    const [p, hash] = to.split('#');
    if (p.endsWith('/macos12') && !path.endsWith('/macos12')) bad('links to the hidden page');
    if (pages.has(p)) { if (hash && !pages.get(p).includes(`id="${hash}"`)) bad(`no such place: ${to}`); } else if (!existsSync(DIST + p)) bad(`broken link: ${to}`);
  }
  if (lost) { if (!page.includes('noindex')) bad('must not be indexed'); continue; }
  const title = all(page, /<title>(.*?)<\/title>/g)[0], about = all(page, /name="description" content="(.*?)"/g)[0];
  if (!title || title.length > 60) bad(`title has ${title?.length} characters`);
  if (!about || about.length > 160 || about.length < 70) bad(`description has ${about?.length} characters`);
  for (const x of [title, about]) { if (seen.has(x)) bad(`same title or description as ${seen.get(x)}`); seen.set(x, path); }
  if (all(page, /rel="canonical" href="(.*?)"/g)[0] !== ORIGIN + path) bad('wrong canonical');
  for (const href of all(page, /rel="alternate" hreflang="[a-z-]+" href="(.*?)"/g)) {
    const other = pages.get(href.slice(ORIGIN.length));
    if (!other?.includes(`href="${ORIGIN}${path}"`)) bad(`${href} does not link back`);
  }
  for (const json of all(page, /<script type="application\/(?:ld\+)?json"[^>]*>(.*?)<\/script>/g)) JSON.parse(json);
}
const map = all(readFileSync(DIST + 'sitemap.xml', 'utf8'), /<loc>(.*?)<\/loc>/g);
const wanted = [...pages.keys()].filter((p) => !p.endsWith('404') && !p.endsWith('/macos12'));
if (map.length !== wanted.length || wanted.some((p) => !map.includes(ORIGIN + p))) problems.push('sitemap and pages differ');

if (problems.length) { console.error(problems.join('\n')); process.exit(1); }
console.log(`${pages.size} pages checked`);
