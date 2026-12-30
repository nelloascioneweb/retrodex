// Every page as text. The build uses it to write the site, the preview to draw it in the browser.
import { appStore, icon, MAIL, PLAY, POLICY, REPO } from './pages-shared.js';
import { COMPONENTS, CREDITS } from './credits.js';
import { CREATURES } from './sprites.js';
import { FAQ, LANGS, LANG_NAMES, NEWS, SLUGS, textIn } from './strings.js';

const PLATFORMS = ['play', 'apk', 'win', 'mac', 'ios'];
// The stores' badge files, in the order of LANGS: width and height of the file, then of the badge drawn in it.
// Google leaves an empty edge around its own, wider in English, so files alone would not come out equally tall.
const APPLE = [120, 40, 120, 40], GOOGLE = [646, 250, 646, 191];
const BADGES = { 'app-store.svg': [APPLE, APPLE, APPLE, [127, 40, 127, 40]], 'google-play.png': [GOOGLE, [646, 250, 564, 168], GOOGLE, GOOGLE] };
const cap = (s) => s[0].toUpperCase() + s.slice(1);
const outside = 'target="_blank" rel="noopener"';

const newer = (a, b) => a.localeCompare(b, 'en', { numeric: true }) > 0;

/**
 * The site in one language.
 * link(page, lang) gives a page's address, asset(path) a file's.
 */
export function site({ lang, release, link, asset }) {
  const text = textIn(lang);
  const t = (key, vars = {}) => Object.entries(vars).reduce((s, [k, v]) => s.replace(`{${k}}`, v), text[key]);
  const i = LANGS.indexOf(lang);
  const to = (page) => link(page, lang);
  const { files, version, next } = release;
  // Windows, Mac and cloud saves come out together.
  const waiting = !files.win;
  const soonTag = waiting ? `<span class="tag">${t('dlSoon', { v: next })}</span>` : '';

  const scene = (name, w, h) => `<canvas class="scene ${name}" data-scene="${name}" width="${w}" height="${h}" aria-hidden="true"></canvas>`;
  const critter = (name) => `<button class="critter" data-meet="${name}" aria-label="${text.hints[name]}"><canvas data-sprite="${name}" width="16" height="14"></canvas></button>`;
  const phone = (img, alt) => `<div class="phone"><img src="${asset(`/img/${img}-${lang}.webp`)}" width="547" height="970" alt="${alt}" loading="lazy" decoding="async"></div>`;
  const steps = (p) => `<ol class="steps">${text['install' + cap(p)].map((s) => `<li>${s}</li>`).join('')}</ol>`;
  const notes = (n) => `<ul class="ticks">${n.items[i].map((s) => `<li>${s}</li>`).join('')}</ul>`;
  const questions = FAQ.map((q) => q.text[i]);
  const faq = (list) => list.map(([q, a]) => `<details><summary>${q}</summary><p>${a}</p></details>`).join('');
  const day = (d) => new Date(`${d}T12:00:00Z`).toLocaleDateString(lang, { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });
  const crumbs = (name) => `<nav class="crumbs" aria-label="${t('crumbs')}"><a href="${to('home')}">Retrodex</a> <span aria-hidden="true">›</span> <span aria-current="page">${name}</span></nav>`;
  // Until there is an invite, a plain label instead of a link that leads nowhere.
  const discord = (cls) => {
    if (!release.discord) return `<span class="${cls ? 'btn off' : 'soon'}">${t('discordSoon')}</span>`;
    return `<a class="${cls}" href="${release.discord}" ${outside}>${cls ? t('discordBtn') : 'Discord'}</a>`;
  };

  function button(p) {
    const label = t('btn' + cap(p));
    if (p === 'play') return `<a class="btn quiet" href="${PLAY}" ${outside}>${label}</a>`;
    if (p === 'ios') return `<a class="btn quiet" href="${appStore(lang)}" ${outside}>${label}</a>`;
    return files[p] ? `<a class="btn quiet" href="${files[p].url}" data-get="${p}">${label}</a>` : `<span class="btn off">${t('soon')}</span>`;
  }
  const card = (h) => (p) => `<li class="card" data-platform="${p}"><span class="tile">${icon(p)}</span>
      <div><${h}>${t(p)}</${h}><p>${t(p + 'T')}${p !== 'play' && p !== 'ios' && !files[p] ? ` ${t('dlSoon', { v: next })}` : ''}</p></div>${button(p)}</li>`;
  const cards = (h) => `<ul class="cards">${PLATFORMS.map(card(h)).join('')}</ul>`;

  const pad = `<div class="pad"><div class="keys">
      <button class="dpad" data-pad="D" aria-label="${t('padD')}"><i></i></button>
      <div class="abx">${['X', 'A', 'B'].map((k) => `<button data-pad="${k}" class="k${k}">${k}</button>`).join('')}</div></div>
      <p class="say" aria-live="polite">${t('padStart')}</p></div>`;

  const last = NEWS.find((n) => n.v === version) ?? NEWS[0];
  const PAGES = {
    home: () => `
      <section class="hero">
        <canvas id="world" tabindex="0" role="application" aria-label="${t('worldLabel')}"></canvas>
        <div class="intro"><div>
          <h1>${t('heroTitle')}</h1>
          <p>${t('heroText')}</p>
          <div class="row"><a class="btn big" id="cta" href="${to('scarica')}">${t('getApp')}</a><a class="btn quiet big" href="${to('guida')}">${t('howLink')}</a></div>
          <small>${t('heroNote')}</small>
          <p class="online" hidden></p>
        </div></div>
        <p class="hint"><span class="keys-hint">${t('worldHintKeys')}</span><span class="touch-hint">${t('worldHint')}</span></p>
      </section>
      <section class="band night"><div class="wrap">
        <h2>${t('howTitle')}</h2>
        <ol class="how">${[['files', 1], ['machine', 2], ['play', 3]].map(([s, n]) => `<li>${scene(s, 120, 96)}<h3>${t('how' + n)}</h3><p>${t(`how${n}t`)}</p></li>`).join('')}</ol>
      </div></section>
      <section class="band mint" id="cloud"><div class="wrap">
        <div class="duo">
          <div>${soonTag}<h2>${t('cloudTitle')}</h2><p class="lead">${t('cloudText')}</p><ul class="plain">${[4, 1, 2, 3].map((n) => `<li>${t('cloud' + n)}</li>`).join('')}</ul></div>
          <div class="sync">${scene('sync', 340, 176)}<p id="syncask">${t('syncAsk')}</p>
            <div class="row" role="group" aria-labelledby="syncask">${[['play', 'Android'], ['ios', 'iPhone'], ['win', 'Windows'], ['mac', 'Mac']].map(([p, name], n) => `<button class="pick" data-sync="${p}" aria-pressed="${!n}">${icon(p)}${name}</button>`).join('')}</div></div>
        </div>
        <ol class="facts3 count">${[1, 2, 3].map((n) => `<li><h3>${t('sync' + n)}</h3><p>${t(`sync${n}t`)}</p></li>`).join('')}</ol>
      </div></section>
      <section class="band violet" id="fix"><div class="wrap">
        <h2>${t('fixTitle')}</h2><p class="lead">${t('fixText')}</p>
        <h3 class="ask" id="fixask">${t('fixAsk')}</h3>
        <div class="fixes">
          <div class="screens">${['Off', 'On'].map((k) => `<figure class="${k.toLowerCase()}"><canvas class="scene" data-scene="fix${k}" data-case="crash" width="160" height="104" aria-hidden="true"></canvas><figcaption>${t('fix' + k)}</figcaption></figure>`).join('')}</div>
          <div class="cases" role="group" aria-labelledby="fixask">${['crash', 'stuck', 'ghost', 'keys'].map((k, n) => `<button data-fix="${k}" aria-pressed="${!n}"><b>${t('fix' + k)}</b><span>${t(`fix${k}t`)}</span></button>`).join('')}</div>
        </div>
        <ul class="facts3">${[1, 2, 3].map((n) => `<li><h3>${t('fact' + n)}</h3><p>${t(`fact${n}t`)}</p></li>`).join('')}</ul>
        <p class="fine">${t('fixNote')}</p>
      </div></section>
      <section class="band night"><div class="wrap duo bag">
        <figure>${phone('library', t('screenAlt'))}<figcaption>${t('screenNote')}</figcaption></figure>
        <div><h2>${t('featTitle')}</h2><ul class="menu">${[1, 2, 3, 4, 5].map((n) => `<li><h3>${t('feat' + n)}</h3><p>${t(`feat${n}t`)}</p></li>`).join('')}</ul></div>
      </div></section>
      <section class="band violet"><div class="wrap">
        <h2>${t('getTitle')}</h2><p class="lead">${t('getText', { v: version })}</p>${cards('h3')}<p class="fine">${t('noGames')}</p>
      </div></section>
      <section class="band pale"><div class="wrap duo top">
        <div><h2>${t('newsLast', { v: version })}</h2>${notes(last)}<a class="more" href="${to('novita')}">${t('newsAll')}</a></div>
        <div><h2>${t('faqTitle')}</h2>${faq(FAQ.filter((q) => q.top).map((q) => q.text[i]))}<a class="more" href="${to('aiuto')}">${t('faqAll')}</a></div>
      </div></section>`,

    scarica: () => `
      <section class="band violet first"><div class="wrap">${crumbs(t('navGet'))}
        <div class="head"><div><h1>${t('getApp')}</h1><p class="lead">${t('getText', { v: version })}</p></div>${critter('muschiotto')}</div>
        ${cards('h2')}<p class="fine">${t('noGames')}</p>
      </div></section>
      <section class="band pale"><div class="wrap">
        <h2>${t('installTitle')}</h2>
        <div class="install">${PLATFORMS.map((p) => `<article id="${p}"><h3>${icon(p)}${t(p)}</h3>${steps(p)}</article>`).join('')}</div>
      </div></section>`,

    guida: () => `
      <section class="band night first"><div class="wrap">${crumbs(t('navGuide'))}
        <h1>${t('guideTitle')}</h1><p class="lead">${t('guideText')}</p>
        <ol class="guide">
          <li><div><h2>${t('g1')}</h2><p>${t('g1t')}</p>${discord('btn quiet')}</div></li>
          <li><div><h2>${t('g2')}</h2><p>${t('g2t')}</p><p class="warn">${t('g2w')}</p></div>${scene('files', 120, 96)}</li>
          <li><div><h2>${t('g3')}</h2><p>${t('g3t')}</p><p class="warn">${t('g3w')}</p></div>${phone('add', t('addAlt'))}</li>
          <li><div><h2>${t('g4')}</h2><p>${t('g4t')}</p></div>${pad}</li>
          <li><div><h2>${t('g5')}</h2>${soonTag}<p>${t('g5t')}</p></div>${scene('cloud', 290, 128)}</li>
        </ol>
        <div class="end">${critter('gocciolo')}<a class="btn big" href="${to('scarica')}">${t('getApp')}</a></div>
      </div></section>`,

    novita: () => `
      <section class="band night first"><div class="wrap narrow">${crumbs(t('navNews'))}
        <h1>${t('newsPage')}</h1><p class="lead">${t('newsText')}</p>
        <ol class="log">${NEWS.map((n) => `<li id="v${n.v}"><div><h2>${n.v}</h2>${newer(n.v, version) ? `<span class="tag">${t('soon')}</span>` : `<time datetime="${n.d}">${day(n.d)}</time>`}</div>${notes(n)}</li>`).join('')}</ol>
        <a class="more" href="${REPO}/releases" ${outside}>${t('newsOld')}</a>
      </div></section>`,

    aiuto: () => `
      <section class="band pale first"><div class="wrap narrow">${crumbs(t('navHelp'))}
        <h1>${t('helpTitle')}</h1>
        <input id="search" type="search" placeholder="${t('search')}" aria-label="${t('search')}" autocomplete="off">
        <div id="faq">${[...new Set(FAQ.map((q) => q.group))].map((g) => `<section><h2>${t('faq' + g)}</h2>${faq(FAQ.filter((q) => q.group === g).map((q) => q.text[i]))}</section>`).join('')}</div><p id="none" hidden>${t('searchNone')}</p>
      </div></section>
      <section class="band violet"><div class="wrap duo top">
        <div>${soonTag}<h2>${t('reportTitle')}</h2><p class="lead">${t('reportText')}</p></div>
        <div><h2>${t('discordTitle')}</h2><p class="lead">${t('discordText')}</p>${discord('btn')}</div>
      </div></section>`,

    assistenza: () => `
      <section class="band pale first"><div class="wrap narrow">${crumbs(t('supTitle'))}
        <h1>${t('supTitle')}</h1><p class="lead">${t('supText')}</p>
        <div class="facts"><div><h2>${t('supDisc')}</h2><p>${t('supDisct')}</p><p class="row go">${discord('btn')}</p></div>
          <div><h2>${t('supMail')}</h2><p><a class="more" href="mailto:${MAIL}?subject=Retrodex">${MAIL}</a></p><p>${t('supMailt')}</p></div>
          ${[1, 2, 3].map((n) => `<div><h2>${t('sup' + n)}</h2><p>${t(`sup${n}t`)}</p></div>`).join('')}</div>
        <a class="more" href="${to('aiuto')}">${t('supFaq')}</a>
      </div></section>`,

    privacy: () => `
      <section class="band pale first"><div class="wrap narrow">${crumbs(t('footPrivacy'))}
        <h1>${t('privTitle')}</h1><p class="lead">${t('privText')}</p>
        <div class="facts">${[1, 2, 3, 4].map((n) => `<div>${n === 3 ? soonTag : ''}<h2>${t('priv' + n)}</h2><p>${t(`priv${n}t`)}</p></div>`).join('')}</div>
        <p>${t('privSite')}</p><a class="more" href="${POLICY}" ${outside}>${t('privFull')}</a>
      </div></section>`,

    crediti: () => `
      <section class="band night first"><div class="wrap narrow credits">
        <h1>${t('credTitle')}</h1>
        <dl>${CREDITS.map(([role, ...who]) => `<div><dt>${t(role)}</dt>${who.map(([name, by]) => `<dd>${name}${by ? `<small>${by}</small>` : ''}</dd>`).join('')}</div>`).join('')}</dl>
        <p class="lead">${t('credEnd')}</p><a class="more" href="${REPO}" ${outside}>${t('credOpen')}</a>
      </div></section>
      <section class="band pale"><div class="wrap">
        <h2>${t('credParts')}</h2><p class="lead">${t('credPartsText')}</p>
        <div class="parts">${COMPONENTS.map((g) => `<div><h3>${t(g.group)}</h3><ul>${g.items.map((c) => `<li><a href="${c.url}" ${outside}>${c.name}</a><span>${c.by}</span><span>${c.license}</span></li>`).join('')}</ul></div>`).join('')}</div>
        <p class="fine">${t('credBrands')}</p>
      </div></section>`,

    mac12: () => `
      <section class="band night first"><div class="wrap narrow alone">
        <h1>${t('mac12Title')}</h1><p class="lead">${t('mac12Text')}</p>
        ${release.mac12 ? `<p class="row go"><a class="btn big" href="${release.mac12.url}">${t('mac12Get', { v: release.mac12.version, m: Math.round(release.mac12.size / 1e6) })}</a></p>` : ''}
        <h2>${t('installTitle')}</h2>${steps('mac')}<p class="warn">${t('mac12Note')}</p>
      </div></section>`,

    persi: () => `
      <section class="band night first"><div class="wrap lostpage">
        <div class="lostart">${scene('lost', 300, 130)}${critter('glitcho')}</div>
        <h1>${t('lostTitle')}</h1><p class="lead">${t('lostText')}</p><a class="btn big" href="${to('home')}">${t('lostBtn')}</a>
      </div></section>`,
  };

  const NAV = [['guida', 'navGuide'], ['novita', 'navNews'], ['aiuto', 'navHelp']];
  const anchor = (page) => ([p, k]) => `<a href="${to(p)}" ${p === page ? 'aria-current="page"' : ''}>${t(k)}</a>`;
  const known = (page) => (page === 'persi' ? 'home' : page);
  const picker = (page, id) => `<label class="lang"><span class="sr">${t('language')}</span><select id="${id}">${LANGS.map((l, n) => `<option value="${link(known(page), l)}" ${l === lang ? 'selected' : ''}>${LANG_NAMES[n]}</option>`).join('')}</select></label>`;
  const brand = (size) => `<a class="brand" href="${to('home')}"><img src="${asset('/img/logo.png')}" width="${size}" height="${size}" alt="">Retrodex</a>`;

  const header = (page) => `${brand(40)}
    <nav aria-label="${t('menu')}">${NAV.map(anchor(page)).join('')}</nav>
    ${picker(page, 'lang')}
    <a class="btn get" href="${to('scarica')}">${t('navGet')}</a>
    <button class="btn quiet burger" id="burger" aria-expanded="false" aria-controls="drawer">${t('menu')}</button>
    <div id="drawer" hidden>${[['home', 'navHome'], ['scarica', 'navGet'], ...NAV].map(anchor(page)).join('')}${picker(page, 'lang2')}</div>`;

  // The stores' own badges, unchanged. Apple asks for its badge first, Google for one at least as tall.
  const badge = (file, address, key) => {
    const [w, h, drawnW, drawnH] = BADGES[file][i];
    return `<a href="${address}" ${outside} style="width:${(drawnW / drawnH).toFixed(3)}em"><img src="${asset(`/img/badges/${file.replace('.', `-${lang}.`)}`)}" width="${w}" height="${h}" style="height:${(100 * h / drawnH).toFixed(1)}%" alt="${t(key)}" decoding="async"></a>`;
  };
  const stores = `<div class="stores" role="group" aria-label="${t('footStores')}">${badge('app-store.svg', appStore(lang), 'badgeIos')}${badge('google-play.png', PLAY, 'badgePlay')}</div>`;

  const footer = (page) => `${scene('camp', 400, 90)}
    <div class="ground"><div class="wrap">
      <div class="cols">
        <div><h2>${t('footSite')}</h2>${[['home', 'navHome'], ['scarica', 'navGet'], ...NAV].map(anchor(page)).join('')}</div>
        <div class="mid">${brand(48)}<p>${t('footText')}</p><p class="online" hidden></p>${stores}
          <button class="btn quiet" id="dex">${t('dex')} <b>0/${CREATURES.length}</b></button></div>
        <div><h2>${t('footProject')}</h2>${discord('')}<a href="${REPO}" ${outside}>${t('footCode')}</a>${[['assistenza', 'supTitle'], ['crediti', 'footCredits'], ['privacy', 'footPrivacy']].map(anchor(page)).join('')}</div>
      </div>
      <nav class="langs" aria-label="${t('language')}">${LANGS.map((l, n) => `<a href="${link(known(page), l)}" hreflang="${l}" lang="${l}" ${l === lang ? 'aria-current="true"' : ''}>${LANG_NAMES[n]}</a>`).join('')}</nav>
      <p class="legal">${t('footLegal')}</p><p class="legal">${t('footMade')}</p>
    </div></div>`;

  return { header, footer, page: (id) => PAGES[id](), questions, text, t };
}

export const PAGE_IDS = Object.keys(SLUGS);
