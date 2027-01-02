// The page of menu.html. The same words and sentences as SubtitlesMenu.java.
'use strict';
{
const WORDS = {
  "it": ["Sottotitoli", "Posizione", "Sopra", "In alto", "Libera", "Grandezza", "Colore", "Sfondo", "L’aspetto vale per tutti i giochi", "Ripristina", "Tocca: altra frase", "Trascina il sottotitolo", "Chiudi", "Piccola", "Media", "Grande", "Bianco", "Giallo", "Celeste", "Nessuno", "Leggero", "Medio", "Scuro"],
  "en": ["Subtitles", "Position", "Over", "Top", "Free", "Size", "Colour", "Background", "The same look in every game", "Reset", "Tap: next line", "Drag the subtitle", "Close", "Small", "Medium", "Large", "White", "Yellow", "Light blue", "None", "Light", "Medium", "Dark"],
  "es": ["Subtítulos", "Posición", "Encima", "Arriba", "Libre", "Tamaño", "Color", "Fondo", "El aspecto vale para todos los juegos", "Restablecer", "Toca: otra frase", "Arrastra el subtítulo", "Cerrar", "Pequeño", "Mediano", "Grande", "Blanco", "Amarillo", "Celeste", "Ninguno", "Claro", "Medio", "Oscuro"],
  "fr": ["Sous-titres", "Position", "Au-dessus", "En haut", "Libre", "Taille", "Couleur", "Fond", "Le même aspect dans tous les jeux", "Réinitialiser", "Touchez : autre phrase", "Faites glisser le sous-titre", "Fermer", "Petite", "Moyenne", "Grande", "Blanc", "Jaune", "Bleu clair", "Aucun", "Léger", "Moyen", "Sombre"],
};
const LINES = {
  "en": ["Hey, wait up! The tall grass is full of wild creatures!", "It's getting dark, and the bridge is still broken.", "Take my lantern. Bring it back when you're done."],
  "it": ["Ehi, aspetta! L'erba alta è piena di creature selvagge!", "Si sta facendo buio, e il ponte è ancora rotto.", "Prendi la mia lanterna. Riportala quando hai finito."],
  "es": ["¡Eh, espera! ¡La hierba alta está llena de criaturas salvajes!", "Está oscureciendo, y el puente sigue roto.", "Toma mi linterna. Devuélvemela cuando termines."],
  "fr": ["Hé, attends ! Les hautes herbes sont pleines de créatures sauvages !", "Il commence à faire nuit, et le pont est encore cassé.", "Prends ma lanterne. Rapporte-la quand tu auras fini."],
};
const $ = (id) => document.getElementById(id), ask = new URLSearchParams(location.search);
const to = WORDS[ask.get('to')] ? ask.get('to') : 'en', from = LINES[ask.get('from')] && ask.get('from') !== to ? ask.get('from') : to === 'en' ? 'it' : 'en';
const w = WORDS[to], only = ask.get('only') === '1', FIRST = { place: 0, size: 1, ground: 2, colour: 0, height: 0.45 };
const now = { ...FIRST };
(ask.get('look') || '').split(',').forEach((v, i) => {
  const key = Object.keys(FIRST)[i], n = Number(v);
  if (v && key && n >= 0 && n <= [2, 2, 3, 2, 1][i]) now[key] = key === 'height' ? n : Math.trunc(n);
});
let on = only || ask.get('on') === '1', line = 0, drag = null, moved = false;
const SIZES = [4.3, 5.3, 6.6], GROUNDS = [0, 0.45, 0.68, 0.9], COLOURS = ['#fff', '#ffe04a', '#8fe3ff'];
const CHOICES = {
  place: ['', ' alto', ' lib'].map((c, i) => `<i class="mini${c}"></i>${w[2 + i]}`),
  size: SIZES.map((_, i) => `<span style="font-size:${14 + i * 6}px">Aa</span>`),
  colour: COLOURS.map((c) => `<i class="dot" style="background:${c}"></i>`),
  ground: GROUNDS.map((g, i) => `<span class="gr"><i style="background:rgb(0 0 0/${g});${i ? '' : 'text-shadow:0 0 3px #000,0 1px 2px #000'}">Aa</i></span>`),
};
const NAMES = { place: w.slice(2, 5), size: w.slice(13, 16), colour: w.slice(16, 19), ground: w.slice(19, 23) };
document.documentElement.lang = to;
$('title').textContent = w[0];
$('on').setAttribute('aria-label', w[0]);
$('on').hidden = only;
$('back').setAttribute('aria-label', w[12]);
$('sc').setAttribute('aria-label', w[10]);
$('all').textContent = w[8];
$('re').textContent = w[9];
document.querySelectorAll('.seg').forEach((g, n) => {
  const key = g.dataset.k, name = [w[1], w[5], w[6], w[7]][n];
  g.previousElementSibling.textContent = name;
  g.setAttribute('aria-label', name);
  g.innerHTML = CHOICES[key].map((c, i) => `<button role="radio" aria-label="${NAMES[key][i]}">${c}</button>`).join('');
  [...g.children].forEach((b, i) => (b.onclick = () => { now[key] = i; draw(); tell(); }));
});
const tell = () => Android.look(on, [now.place, now.size, now.ground, now.colour, now.height.toFixed(3)].join(' '));
function draw() {
  $('m').className = (on ? '' : 'off') + (now.place === 2 ? ' lib' : '');
  $('on').setAttribute('aria-checked', on);
  for (const g of document.querySelectorAll('.seg')) [...g.children].forEach((b, i) => b.setAttribute('aria-checked', i === now[g.dataset.k]));
  $('en').textContent = LINES[from][line];
  const t = $('it'), strip = $('sub'), tip = document.querySelector('.tip'), free = now.place === 2;
  t.textContent = LINES[to][line];
  t.style.color = COLOURS[now.colour];
  t.style.background = `rgb(0 0 0/${GROUNDS[now.ground]})`;
  strip.style.fontSize = SIZES[now.size] * 0.667 + 'cqw';
  strip.style.top = now.place === 1 ? '2%' : 'auto';
  strip.style.bottom = now.place === 0 ? '30.5%' : 'auto';
  if (free) strip.style.top = 2 + now.height * (67.5 - (strip.offsetHeight / $('sc').clientHeight) * 100) + '%';
  tip.textContent = free ? w[11] : w[10];
  tip.style.cssText = now.place === 1 || (free && now.height < 0.35) ? 'top:auto;bottom:31%' : '';
}
$('on').onclick = () => { on = !on; draw(); tell(); };
$('back').onclick = () => Android.closed();
$('re').onclick = () => { Object.assign(now, FIRST); draw(); tell(); };
$('sc').onpointerdown = (e) => {
  if (now.place !== 2) return;
  drag = { y: e.clientY, height: now.height };
  moved = false;
  $('sc').setPointerCapture(e.pointerId);
};
$('sc').onpointermove = (e) => {
  if (!drag) return;
  const by = e.clientY - drag.y;
  if (Math.abs(by) > 4) moved = true;
  now.height = Math.max(0, Math.min(1, drag.height + by / ($('sc').clientHeight * 0.675 - $('sub').offsetHeight)));
  draw();
};
$('sc').onpointerup = $('sc').onpointercancel = () => { if (drag && moved) tell(); drag = null; };
$('sc').onclick = () => { if (moved) return void (moved = false); line = (line + 1) % LINES[to].length; draw(); };
addEventListener('keydown', (e) => {
  if (e.key === 'Escape') return Android.closed();
  const by = { ArrowUp: -0.1, ArrowDown: 0.1 }[e.key];
  if (!by || now.place !== 2 || document.activeElement !== $('sc')) return;
  e.preventDefault();
  now.height = Math.max(0, Math.min(1, now.height + by));
  draw();
  tell();
});
addEventListener('resize', draw);
draw();
}
