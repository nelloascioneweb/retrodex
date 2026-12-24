// What moves and answers on a page that is already complete without it.
import { COUNTER, icon, PLAY } from './pages-shared.js';
import { CREATURES, sprite } from './sprites.js';
import { calm, mountScene } from './world.js';

const $ = (q, root = document) => root.querySelector(q);
const $$ = (q, root = document) => [...root.querySelectorAll(q)];
const cap = (s) => s[0].toUpperCase() + s.slice(1);
const store = {
  get(k, d) { try { return JSON.parse(localStorage.getItem('retrodex.' + k)) ?? d; } catch { return d; } },
  set(k, v) { try { localStorage.setItem('retrodex.' + k, JSON.stringify(v)); } catch { /* private window */ } },
};
const outside = 'target="_blank" rel="noopener"';

let text = {}, options = {}, undo = [];
let found = store.get('found', []).filter((n) => CREATURES.includes(n));
const t = (key, vars = {}) => Object.entries(vars).reduce((s, [k, v]) => s.replace(`{${k}}`, v), text[key]);
const count = () => `${found.length}/${CREATURES.length}`;
const showCount = () => { $('#dex b').textContent = count(); };

export function guessDevice() {
  const ua = navigator.userAgent;
  if (/iPhone|iPad|iPod/.test(ua) || (/Mac/.test(ua) && navigator.maxTouchPoints > 1)) return 'ios';
  if (/Android/.test(ua)) return 'play';
  if (/Mac/.test(ua)) return 'mac';
  return /Windows/.test(ua) ? 'win' : '';
}

/* ---------- windows ---------- */

const box = $('#box'), wipe = $('#wipe');
function open(html, cls = '') {
  box.className = cls;
  box.innerHTML = `${html}<button class="shut" data-shut aria-label="${t('close')}">×</button>`;
  paintSprites(box);
  if (!box.open) box.showModal();
}
const shut = () => { if (box.open) box.close(); };
const steps = (p) => `<ol class="steps">${text['install' + cap(p)].map((s) => `<li>${s}</li>`).join('')}</ol>`;
const discordLink = () => (options.discord ? `<a class="btn" href="${options.discord}" ${outside}>${t('discordBtn')}</a>` : `<span class="btn off">${t('discordSoon')}</span>`);

/** The file of the newest release, asked to GitHub; the address in the page if there is no answer. */
async function newest(p, known) {
  try {
    const r = await fetch('https://api.github.com/repos/nelloascioneweb/retrodex/releases/latest', { signal: AbortSignal.timeout(2500) });
    const { assets } = await r.json();
    const end = { apk: '.apk', win: '.exe', mac: '.dmg' }[p];
    return assets.find((a) => a.name.endsWith(end))?.browser_download_url ?? known;
  } catch { return known; }
}
async function download(p, known) {
  open(`<h2>${icon(p)}${t('dlTitle')}</h2>${steps(p)}<a class="btn" id="retry" href="${known}">${t('dlRetry')}</a>`);
  if (options.preview) return;
  const url = await newest(p, known);
  const retry = $('#retry');
  if (retry) retry.href = url;
  location.href = url;
}

function dexWindow() {
  open(`<h2>${t('dex')} ${count()}</h2><p>${t(found.length === CREATURES.length ? 'dexAll' : 'dexText')}</p>
    <ul class="dex">${CREATURES.map((n) => { const has = found.includes(n); return `<li class="${has ? '' : 'dark'}"><canvas data-sprite="${n}" ${has ? '' : 'data-shade="#160B3A"'}></canvas><b>${has ? cap(n) : '?'}</b><span>${text[has ? 'creatures' : 'hints'][n]}</span></li>`; }).join('')}</ul>
    ${found.length ? `<button class="link" id="dexreset">${t('dexReset')}</button>` : ''}`, 'wide');
}

let meeting = false;
function meet(name) {
  if (meeting || box.open) return;
  meeting = true;
  const isNew = !found.includes(name);
  if (isNew) { found = [...found, name]; store.set('found', found); showCount(); }
  const show = () => {
    wipe.className = ''; meeting = false;
    open(`<div class="stage"><canvas data-sprite="${name}" class="${isNew ? 'reveal' : ''}"></canvas></div>
      <div class="speech"><h2>${t(isNew ? 'meetNew' : 'meetOld', { x: cap(name) })}</h2><p>${text.creatures[name]}</p></div>
      <div class="row"><button class="btn" data-shut>${t('meetGo')}</button><button class="btn quiet" id="seedex">${t('dexOpen')} ${count()}</button></div>`, 'meet');
  };
  if (calm.matches) show(); else { wipe.className = 'go'; setTimeout(show, 760); }
}

/* ---------- players online ---------- */

/** Writes how many people are using Retrodex now. With nobody there, or no answer, it shows nothing. */
async function countPlayers() {
  if (document.hidden) return;
  let online = 0;
  try {
    if (options.preview) online = 3;
    else {
      const r = await fetch(COUNTER.url, { method: 'POST', headers: { apikey: COUNTER.key, 'Content-Type': 'application/json' }, body: '{}', signal: AbortSignal.timeout(8000) });
      if (r.ok) online = Number((await r.json()).online) || 0;
    }
  } catch { /* the counter stays hidden */ }
  const [text, now] = t(online === 1 ? 'onlineOne' : 'onlineMany', { x: online }).split('*');
  $$('.online').forEach((p) => {
    const mark = document.createElement('mark');
    mark.textContent = now;
    p.replaceChildren(text, mark);
    p.hidden = !online;
  });
}

/* ---------- the two demonstrations of the home page ---------- */

/** Presses one button of a group and tells its scenes. */
function choose(kind, value, scenes, field) {
  $$(`[data-${kind}]`).forEach((b) => b.setAttribute('aria-pressed', String(b.dataset[kind] === value)));
  $$(scenes).forEach((c) => { c.dataset[field] = value; c.dispatchEvent(new Event('chosen')); });
}
const syncTo = (p) => choose('sync', p, '[data-scene="sync"]', 'on');
let syncTimer;
/** The save goes around by itself until the visitor chooses a device. */
function showSync() {
  if (!$('[data-sync]') || calm.matches) return;
  const order = ['play', 'win', 'mac'];
  let n = 0;
  syncTimer = setInterval(() => { if (!document.hidden) syncTo(order[++n % 3]); }, 5500);
  undo.push(() => clearInterval(syncTimer));
}

/* ---------- the page ---------- */

function paintSprites(root) {
  $$('canvas[data-sprite]', root).forEach((c) => {
    const s = sprite(c.dataset.sprite, { shade: c.dataset.shade || '' });
    c.width = s.width; c.height = s.height; c.getContext('2d').drawImage(s, 0, 0);
  });
}

/** Puts the visitor's own device first. */
function suit(device) {
  const card = $(`.card[data-platform="${device}"]`);
  if (card) {
    card.classList.add('mine');
    $('h2, h3', card).insertAdjacentHTML('afterend', `<span class="tag">${t('yours')}</span>`);
    $('.btn', card).classList.remove('quiet');
    card.parentNode.prepend(card);
  }
  const cta = $('#cta'), names = { play: 'Android', win: 'Windows', mac: 'Mac' };
  if (!cta) return;
  if (device === 'play') { cta.href = PLAY; cta.textContent = t('getFor', { x: names.play }); }
  if (device === 'ios') { cta.dataset.get = 'ios'; cta.textContent = t('btnIos'); }
  const file = $(`.card [data-get="${device}"]`);
  if (names[device] && file) { cta.href = file.href; cta.dataset.get = device; cta.textContent = t('getFor', { x: names[device] }); }
}

export function mount(words, opts) {
  text = words; options = opts;
  undo.forEach((f) => f()); undo = [];
  shut(); showCount(); paintSprites(document); suit(opts.device ?? guessDevice());
  $$('canvas[data-scene]').forEach((c) => undo.push(mountScene(c)));
  showSync();
  countPlayers();
  const every = setInterval(countPlayers, 60000);
  undo.push(() => clearInterval(every));
  const hero = $('.hero');
  if (hero) {
    let game, gone = false;
    undo.push(() => { gone = true; game?.destroy(); });
    import('./game.js').then(({ Game }) => { if (!gone) game = new Game(hero, { text: text.story, store, onMeet: meet, download: t('getApp') }); });
  }
}

box.addEventListener('click', (e) => { if (e.target === box) shut(); });
document.addEventListener('click', (e) => {
  const on = (q) => e.target.closest(q);
  let el;
  if ((el = on('[data-get]'))) {
    e.preventDefault();
    if (el.dataset.get === 'ios') open(`<h2>${icon('ios')}${t('dlTester')}</h2>${steps('ios')}${discordLink()}`);
    else download(el.dataset.get, el.href);
  } else if ((el = on('[data-meet]'))) meet(el.dataset.meet);
  else if ((el = on('[data-pad]'))) { $$('[data-pad]').forEach((b) => b.classList.toggle('on', b === el)); $('.say').textContent = t('pad' + el.dataset.pad); }
  else if ((el = on('[data-sync]'))) { clearInterval(syncTimer); syncTo(el.dataset.sync); }
  else if ((el = on('[data-fix]'))) choose('fix', el.dataset.fix, '[data-case]', 'case');
  else if (on('[data-shut]')) shut();
  else if (on('#dex') || on('#seedex')) dexWindow();
  else if (on('#dexreset')) { found = []; store.set('found', found); showCount(); dexWindow(); }
  const burger = $('#burger'), drawer = $('#drawer');
  if (on('#burger')) { drawer.hidden = !drawer.hidden; burger.setAttribute('aria-expanded', String(!drawer.hidden)); } else if (!on('#drawer') || on('#drawer a')) { drawer.hidden = true; burger.setAttribute('aria-expanded', 'false'); }
});
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !$('#drawer').hidden) { $('#drawer').hidden = true; $('#burger').setAttribute('aria-expanded', 'false'); $('#burger').focus(); } });
document.addEventListener('change', (e) => { if (e.target.matches('#lang, #lang2')) options.go(e.target.value); });
document.addEventListener('input', (e) => {
  if (e.target.id !== 'search') return;
  const plain = (s) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  const words = plain(e.target.value).split(/\s+/).filter(Boolean);
  let left = 0;
  $$('#faq details').forEach((d) => { const ok = words.every((w) => plain(d.textContent).includes(w)); d.hidden = !ok; left += ok; });
  $$('#faq section').forEach((x) => { x.hidden = !$('details:not([hidden])', x); });
  $('#none').hidden = left > 0;
});
