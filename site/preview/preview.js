// The preview: every page of the site in one, with a bar to jump around and pretend to be another device.
import release from './release.js';
import { guessDevice, mount } from './src/client.js';
import { PAGE_IDS, site } from './src/pages.js';

let lang = 'it', device = guessDevice() || 'win', next = false;
const after = { ...release, version: release.next, files: { ...release.files, win: { url: '#' }, mac: { url: '#' } } };
const link = (page, l) => `#${page}${l === lang ? '' : '-' + l}`;

const bar = document.createElement('div');
bar.id = 'preview';
const choice = (id, label, list) => `<label>${label} <select id="${id}">${list.map(([v, n]) => `<option value="${v}">${n}</option>`).join('')}</select></label>`;
bar.innerHTML = `<b>Anteprima</b>
  ${choice('pvpage', 'Schermata', [['home', 'Inizio'], ['scarica', 'Scarica'], ['guida', 'Guida'], ['novita', 'Novità'], ['aiuto', 'Aiuto'], ['assistenza', 'Assistenza'], ['privacy', 'Privacy'], ['crediti', 'Crediti'], ['persi', 'Pagina non trovata']])}
  ${choice('pvdevice', 'Come da', [['play', 'Android'], ['ios', 'iPhone'], ['win', 'Windows'], ['mac', 'Mac']])}
  ${choice('pvwhen', 'Quando', [['now', `Oggi (${release.version})`], ['next', `Dopo la ${release.next}`]])}`;
document.body.prepend(bar);
const pick = (id) => bar.querySelector(id);

function render(top) {
  const [wanted, other] = (location.hash.slice(1) || 'home').split('-');
  if (['it', 'en', 'es', 'fr'].includes(other)) { lang = other; history.replaceState(null, '', '#' + wanted); }
  const page = PAGE_IDS.includes(wanted) ? wanted : 'persi';
  const s = site({ lang, release: next ? after : release, link, asset: (p) => p.slice(1) });
  document.documentElement.lang = lang;
  document.querySelector('header').innerHTML = s.header(page);
  document.querySelector('main').innerHTML = s.page(page).replaceAll('#scarica#ios', '#scarica');
  document.querySelector('footer').innerHTML = s.footer(page);
  mount(s.text, { discord: release.discord, device, preview: true, go: (to) => { location.hash = to; } });
  pick('#pvpage').value = page; pick('#pvdevice').value = device;
  if (top) scrollTo(0, 0);
}
pick('#pvpage').addEventListener('change', (e) => { location.hash = e.target.value; });
pick('#pvdevice').addEventListener('change', (e) => { device = e.target.value; render(); });
pick('#pvwhen').addEventListener('change', (e) => { next = e.target.value === 'next'; render(); });
addEventListener('hashchange', () => render(true));
render();
