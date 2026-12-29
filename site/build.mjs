// Writes the whole site into dist/. Run: node build.mjs   (add --preview for the one-page preview)
import { createHash } from 'node:crypto';
import { cpSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { site, PAGE_IDS } from './src/pages.js';
import { PLAY, REPO } from './src/pages-shared.js';
import { HIDDEN, LANGS, META, NEWS, SLUGS } from './src/strings.js';

const HERE = dirname(fileURLToPath(import.meta.url));
const ORIGIN = 'https://retrodex.it';
const read = (p) => readFileSync(join(HERE, p), 'utf8');
const release = JSON.parse(read('release.json'));

const news = NEWS.find((n) => n.v === release.version);
if (!news?.d) throw new Error(`Add version ${release.version}, with its date, to NEWS in src/strings.js before building.`);

if (process.argv.includes('--preview')) {
  const out = join(HERE, 'dist-preview');
  rmSync(out, { recursive: true, force: true });
  cpSync(join(HERE, 'static'), out, { recursive: true });
  cpSync(join(HERE, 'src'), join(out, 'src'), { recursive: true });
  cpSync(join(HERE, 'preview'), out, { recursive: true });
  writeFileSync(join(out, 'src/style.css'), read('src/style.css').replaceAll('url(/fonts/', 'url(../fonts/'));
  writeFileSync(join(out, 'release.js'), `export default ${JSON.stringify(release)};\n`);
  process.exit();
}

const OUT = join(HERE, 'dist');
rmSync(OUT, { recursive: true, force: true });
cpSync(join(HERE, 'static'), OUT, { recursive: true });
const write = (p, s) => { mkdirSync(dirname(join(OUT, p)), { recursive: true }); writeFileSync(join(OUT, p), s); };

// Scripts live in a folder named after their content, so browsers can keep them forever.
const scripts = ['live.js', 'client.js', 'pages-shared.js', 'sprites.js', 'world.js', 'game.js', 'game-art.js', 'game-map.js'];
const stamp = createHash('sha256').update(scripts.map((f) => read('src/' + f)).join()).digest('hex').slice(0, 10);
for (const f of scripts) write(`js/${stamp}/${f}`, read('src/' + f));
const css = read('src/style.css').replace(/\n+/g, '\n').trim();

const link = (page, lang) => '/' + [lang === 'it' ? '' : lang, (SLUGS[page] ?? HIDDEN[page])[LANGS.indexOf(lang)]].filter(Boolean).join('/');
const url = (page, lang) => ORIGIN + (link(page, lang) === '/' ? '/' : link(page, lang));
const attr = (s) => s.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;');
const LOCALES = { it: 'it_IT', en: 'en_US', es: 'es_ES', fr: 'fr_FR' };
// The words the browser needs for its own windows; everything else is already in the page.
const CLIENT = /^(close|yours|getFor|btnIos|install|dl|discord|dex|meet|online|pad|creatures|hints)/;
const GAME = /^(story|getApp)$/;

function data(page, lang, s) {
  const [title, description] = META[page][LANGS.indexOf(lang)];
  const app = {
    '@type': 'SoftwareApplication', '@id': `${ORIGIN}/#app`, name: 'Retrodex', url: url('home', lang), description: META.home[LANGS.indexOf(lang)][1],
    applicationCategory: 'GameApplication', operatingSystem: ['Android', ...(release.files.win ? ['Windows'] : []), ...(release.files.mac ? ['macOS'] : [])].join(', '),
    softwareVersion: release.version, datePublished: '2026-12-16', dateModified: news.d, downloadUrl: url('scarica', lang), installUrl: PLAY, releaseNotes: url('novita', lang),
    screenshot: `${ORIGIN}/img/library-${lang}.webp`, image: `${ORIGIN}/icon-512.png`, inLanguage: LANGS, isAccessibleForFree: true,
    license: 'https://www.gnu.org/licenses/gpl-3.0.html', offers: { '@type': 'Offer', price: '0', priceCurrency: 'EUR' }, author: { '@id': `${ORIGIN}/#author` }, sameAs: [REPO, PLAY],
  };
  const graph = [
    { '@type': 'WebSite', '@id': `${ORIGIN}/#site`, name: 'Retrodex', url: `${ORIGIN}/`, inLanguage: LANGS, publisher: { '@id': `${ORIGIN}/#author` } },
    { '@type': 'Person', '@id': `${ORIGIN}/#author`, name: 'niohammer', url: url('crediti', lang) },
    { '@type': page === 'aiuto' ? 'FAQPage' : 'WebPage', '@id': url(page, lang), url: url(page, lang), name: title, description, inLanguage: lang, isPartOf: { '@id': `${ORIGIN}/#site` }, about: { '@id': `${ORIGIN}/#app` }, ...(page === 'aiuto' ? { mainEntity: s.questions.map(([q, a]) => ({ '@type': 'Question', name: q, acceptedAnswer: { '@type': 'Answer', text: a } })) } : {}) },
    ...(page === 'home' || page === 'scarica' ? [app] : []),
    ...(page === 'home' ? [] : [{ '@type': 'BreadcrumbList', itemListElement: [{ '@type': 'ListItem', position: 1, name: 'Retrodex', item: url('home', lang) }, { '@type': 'ListItem', position: 2, name: title.replace(/ \| Retrodex$/, ''), item: url(page, lang) }] }]),
  ];
  return JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replaceAll('<', '\\u003c');
}

function html(page, lang) {
  const s = site({ lang, release, link, asset: (p) => p });
  const [title, description] = META[page][LANGS.indexOf(lang)];
  const lost = page === 'persi';
  const words = Object.fromEntries(Object.entries(s.text).filter(([k]) => CLIENT.test(k) || (page === 'home' && GAME.test(k))));
  const head = lost || HIDDEN[page] ? '<meta name="robots" content="noindex">' : `<meta name="description" content="${attr(description)}">
<meta name="robots" content="index,follow,max-image-preview:large">
<link rel="canonical" href="${url(page, lang)}">
${LANGS.map((l) => `<link rel="alternate" hreflang="${l}" href="${url(page, l)}">`).join('\n')}
<link rel="alternate" hreflang="x-default" href="${url(page, 'en')}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Retrodex">
<meta property="og:title" content="${attr(title)}">
<meta property="og:description" content="${attr(description)}">
<meta property="og:url" content="${url(page, lang)}">
<meta property="og:image" content="${ORIGIN}/og/${lang}.png">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="${attr(s.t('heroTitle'))}">
<meta property="og:locale" content="${LOCALES[lang]}">
${LANGS.filter((l) => l !== lang).map((l) => `<meta property="og:locale:alternate" content="${LOCALES[l]}">`).join('\n')}
<meta name="twitter:card" content="summary_large_image">
<script type="application/ld+json">${data(page, lang, s)}</script>`;
  return `<!DOCTYPE html>
<html lang="${lang}" data-page="${page}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${attr(title)}</title>
${head}
<meta name="theme-color" content="#0F0A24">
<link rel="icon" href="/favicon.ico" sizes="32x32">
<link rel="icon" href="/icon-192.png" type="image/png" sizes="192x192">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="manifest" href="/site.webmanifest">
<link rel="preload" href="/fonts/jersey-15-latin-400-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="preload" href="/fonts/inter-latin-wght-normal.woff2" as="font" type="font/woff2" crossorigin>
${['client', 'pages-shared', 'sprites', 'world', ...(page === 'home' ? ['game', 'game-art', 'game-map'] : [])].map((f) => `<link rel="modulepreload" href="/js/${stamp}/${f}.js">`).join('\n')}
<style>${css}</style>
</head>
<body>
<a id="skip" href="#main">${s.t('skip')}</a>
<header>${s.header(page)}</header>
<main id="main" tabindex="-1">${s.page(page)}</main>
<footer>${s.footer(page)}</footer>
<dialog id="box"></dialog>
<div id="wipe" aria-hidden="true"></div>
<script type="application/json" id="text">${JSON.stringify({ ...words, discord: release.discord }).replaceAll('<', '\\u003c')}</script>
<script type="module" src="/js/${stamp}/live.js"></script>
</body>
</html>
`;
}

for (const lang of LANGS) {
  for (const page of PAGE_IDS) write(`${link(page, lang).slice(1)}${page === 'home' ? `${lang === 'it' ? '' : '/'}index` : ''}.html`, html(page, lang));
  if (release.mac12) for (const page of Object.keys(HIDDEN)) write(`${link(page, lang).slice(1)}.html`, html(page, lang));
  write(`${lang === 'it' ? '' : lang + '/'}404.html`, html('persi', lang));
}

write('sitemap.xml', `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">
${PAGE_IDS.flatMap((p) => LANGS.map((l) => `<url><loc>${url(p, l)}</loc>${['home', 'scarica', 'novita'].includes(p) ? `<lastmod>${news.d}</lastmod>` : ''}${LANGS.map((a) => `<xhtml:link rel="alternate" hreflang="${a}" href="${url(p, a)}"/>`).join('')}<xhtml:link rel="alternate" hreflang="x-default" href="${url(p, 'en')}"/></url>`)).join('\n')}
</urlset>
`);
write('robots.txt', `User-agent: *\nAllow: /\n\nSitemap: ${ORIGIN}/sitemap.xml\n`);
write('site.webmanifest', JSON.stringify({ name: 'Retrodex', short_name: 'Retrodex', start_url: '/', display: 'browser', background_color: '#0F0A24', theme_color: '#0F0A24', icons: [192, 512].map((n) => ({ src: `/icon-${n}.png`, sizes: `${n}x${n}`, type: 'image/png' })) }));
console.log(`${readdirSync(OUT, { recursive: true }).filter((f) => f.endsWith('.html')).length} pages, version ${release.version}`);
