// Starts the real site: the page is already written, this only wakes it up.
const root = document.documentElement;
const LANGS = ['it', 'en', 'es', 'fr'];
const store = (k, v) => { try { if (v !== undefined) localStorage.setItem(k, v); return localStorage.getItem(k); } catch { return null; } };

// The server has one "not found" page, in Italian: under /en, /es and /fr show the right one.
const here = location.pathname.split('/')[1];
if (root.dataset.page === 'persi' && LANGS.includes(here) && here !== root.lang) {
  try {
    const other = new DOMParser().parseFromString(await (await fetch(`/${here}/404`)).text(), 'text/html');
    if (other.documentElement.dataset.page === 'persi') {
      root.lang = here; document.title = other.title;
      for (const part of ['header', 'main', 'footer']) document.querySelector(part).replaceWith(other.querySelector(part));
      document.querySelector('#text').textContent = other.querySelector('#text').textContent;
    }
  } catch { /* the Italian page stays */ }
}

const { mount } = await import('./client.js');
const { discord, ...words } = JSON.parse(document.querySelector('#text').textContent);
mount(words, { discord, go(url) { store('retrodex.lang', 'chosen'); location.href = url; } });

// Offer the visitor's language, never force it: search engines must see every page.
const SUGGEST = { it: 'Leggi questa pagina in italiano', en: 'Read this page in English', es: 'Lee esta página en español', fr: 'Lire cette page en français' };
const mine = (navigator.languages ?? [navigator.language]).map((l) => l.slice(0, 2)).find((l) => LANGS.includes(l));
const page = mine && document.querySelector(`link[rel=alternate][hreflang=${mine}]`);
if (page && mine !== root.lang && store('retrodex.lang') !== 'chosen') {
  const bar = document.createElement('div');
  bar.id = 'suggest'; bar.lang = mine;
  bar.innerHTML = `<a href="${new URL(page.href).pathname}">${SUGGEST[mine]}</a><button aria-label="${words.close}">×</button>`;
  bar.addEventListener('click', (e) => { store('retrodex.lang', 'chosen'); if (e.target.matches('button')) bar.remove(); });
  document.querySelector('header').after(bar);
}
