// The little game on the home page: a world to walk through, people to help and a dragon to bring home.
import * as art from './game-art.js';
import { at, MAPS, SOLID, ZONES } from './game-map.js';
import { sprite } from './sprites.js';
import { animate, calm, drawDrake, drawGrass, drawHero, drawHouse, drawLamp, drawSign, drawTree, paintMoon, paintRidge, paintSky, px, seeded } from './world.js';

const T = 16;
const WAYS = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] };
const KEYS = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right', w: 'up', s: 'down', a: 'left', d: 'right' };
const SHARDS = ['fish', 'chicks', 'chest', 'cave', 'ice'];
const HATS = [['cap', 5], ['straw', 7], ['crown', 8]];
const FIRES = ['#6fc3ff', '#7CFFC4', '#ffffff'];
const GOLD = { v: '#ffc94c', V: '#e09a2c', p: '#fff3c0', g: '#ffffff' };
const NEW = { talked: [], shards: [], coins: [], chicks: [], hats: [], hat: '', done: false, map: 'world', c: at('village', 9), r: 4 };
const cap = (s) => s[0].toUpperCase() + s.slice(1);

/* ---------- who and what is where ---------- */

/** Everything you can touch. c and r are its first tile, w and h its size in tiles. */
function thingsOf(name, g) {
  const v = (c) => at('village', c), b = (c) => at('beach', c), f = (c) => at('forest', c), u = (c) => at('ruins', c), s = (c) => at('snow', c);
  const who = (id, c, r, act, wants) => ({ id, c, r, solid: true, act, wants, draw: (x, a, y, t) => art.person(x, id, a + 2, y - 1, t) });
  const say = (id) => () => g.say('', id);
  const sign = (id, c, r) => ({ c, r, solid: true, act: say(id), draw: (x, a, y) => drawSign(x, a, y) });
  const roofs = [undefined, ['#2b5ab0', '#7fb0ff', '#3f7fe0'], ['#1f7a6c', '#8fe8c0', '#2fa37f']];
  const house = (c, i, act) => ({ c, r: 1, w: 4, h: 3, solid: true, door: true, act, draw: (x, a, y) => drawHouse(x, a, y - 9, roofs[i]) });
  const lamp = (c, r) => ({ c, r, solid: true, light: true, draw: (x, a, y) => drawLamp(x, a, y - 8) });
  const chest = (id, c, r, act) => ({ c, r, solid: true, act, draw: (x, a, y) => art.chest(x, a, y, g.has(id)) });
  if (name === 'world') return [
    who('fisher', b(3), 3, () => g.fisher(), () => !g.has('fish')),
    { c: b(0), r: 6, draw: (x, a, y, t) => art.boat(x, a + 30, y, t) },
    house(v(3), 0, () => g.enter('home', 4, 6)), house(v(14), 1, say('doorShut')), house(v(25), 2, say('doorShut')),
    { c: v(11), r: 6, w: 4, h: 2, solid: true, act: say('fountain'), draw: (x, a, y, t) => art.fountain(x, a, y, t) },
    who('elder', v(11), 3, () => g.elder(), () => !g.state.talked.includes('elder') || (g.state.shards.length === 5 && !g.state.done)),
    who('mina', v(8), 6, () => g.mina(), () => !g.has('chicks')),
    { c: v(19), r: 3, w: 2, solid: true, act: () => g.shop(), draw: (x, a, y) => art.stall(x, a, y) },
    { c: v(19), r: 2, solid: true, act: () => g.shop(), draw: (x, a, y, t) => art.person(x, 'merchant', a + 9, y + 3, t) },
    { c: v(20), r: 2, solid: true, act: () => g.shop() },
    lamp(v(2), 3), lamp(v(23), 3), lamp(v(24), 6), sign('signVillage', v(30), 3), sign('signForest', f(4), 3),
    who('ranger', f(14), 3, () => g.say('ranger', 'rangerHi')),
    chest('chest', f(33), 1, () => g.riddle()),
    { c: u(14), r: 6, w: 2, h: 2, solid: true, act: say('statue'), draw: (x, a, y) => art.statue(x, a, y) },
    { c: u(14), r: 2, way: ['cave', 9, 10] }, { c: s(4), r: 2, way: ['grotto', 7, 12] },
    who('climber', s(9), 3, () => g.say('climber', g.state.done ? 'climberEnd' : 'climberHi')),
    { c: s(12), r: 3, solid: true, act: say('snowman'), draw: (x, a, y) => art.snowman(x, a, y) },
    { c: s(25), r: 2, w: 3, h: 1, solid: true, act: () => g.altar(), wants: () => g.state.shards.length === 5 && !g.state.done, draw: (x, a, y, t) => art.altar(x, a, y - 16, g.state.done ? 5 : 0, t) },
    lamp(s(23), 2), lamp(s(29), 2),
  ];
  if (name === 'cave') return [
    chest('cave', 9, 1, () => (g.has('cave') ? g.say('', 'empty') : g.shard('cave'))),
    ...[[3, 5, 1], [16, 5, 0], [6, 8, 2]].map(([c, r, i]) => ({ c, r, solid: true, light: true, lit: () => g.fires.includes(i) || g.has('cave') || g.gate, act: () => g.brazier(i), draw(x, a, y, t) { art.brazier(x, a, y, t, this.lit(), FIRES[i]); } })),
    { c: 9, r: 3, w: 2, solid: true, gate: true, act: say('gate') },
    { c: 9, r: 11, w: 2, way: ['world', ...MAPS.cave.back] },
  ];
  if (name === 'grotto') return [
    { c: 7, r: 1, solid: true, act: () => (g.has('ice') ? g.say('', 'empty') : g.shard('ice')), draw: (x, a, y, t) => { if (!g.has('ice')) art.shard(x, a, y - 3, t); else px(x, '#b9d2f5', a + 5, y + 10, 6, 3); } },
    { c: 7, r: 13, way: ['world', ...MAPS.grotto.back] },
  ];
  return [
    { c: 0, r: 2, w: 2, solid: true, act: say('shelf'), draw: (x, a, y) => art.furniture(x, 'k', a, y) },
    { c: 8, r: 2, w: 2, h: 2, solid: true, act: say('bed'), draw: (x, a, y) => art.furniture(x, 'b', a, y) },
    { c: 8, r: 5, w: 2, solid: true, act: say('computer'), draw: (x, a, y, t) => art.furniture(x, 't', a, y, t) },
    ...[[4, 2], [0, 6]].map(([c, r]) => ({ c, r, solid: true, draw: (x, a, y) => art.furniture(x, 'p', a, y) })),
    { c: 4, r: 7, w: 2, way: ['world', ...MAPS.home.back] },
  ];
}

const PETS = {
  world: [['conchillo', at('beach', 14), 6], ['germolo', at('village', 32), 7], ['lumeo', at('forest', 20), 2], ['fungotto', at('forest', 24), 6], ['nevischio', at('snow', 20), 6]],
  cave: [['pietrillo', 14, 8], ['tizzolo', 10, 4]], grotto: [], home: [],
};
const CHICKS = [[at('village', 21), 7], [at('village', 32), 2], [at('forest', 13), 6]];

/* ---------- the still ground ---------- */

const GROUND = {
  beach: ['#a08a9c', '#ab95a4', '#93808f'], village: ['#1c4f5c', '#236470', '#174350'], forest: ['#17454f', '#1d5560', '#123a45'],
  ruins: ['#37406b', '#414b7a', '#2f375e'], snow: ['#9fb8e6', '#b4caf0', '#8ea9da'], cave: ['#2f2958', '#393267', '#28224c'], wood: ['#7a4d5c', '#865767', '#6b4152'],
};

function paintGround(map) {
  const { rows, ground } = map, C = rows[0].length, R = rows.length;
  const c = document.createElement('canvas');
  c.width = C * T; c.height = R * T + 24;
  const x = c.getContext('2d'), rnd = seeded(5);
  x.translate(0, 24);
  const is = (a, b) => rows[b]?.[a];
  const zone = (u) => ground ?? ZONES.find((z) => u < z.to * T)?.name ?? 'snow';
  // Small blocks, so that one kind of ground fades into the next.
  for (let v = 0; v < R * T; v += 4) for (let u = 0; u < C * T; u += 4) {
    const tone = GROUND[zone(Math.max(0, u + (rnd() - .5) * (ground ? 0 : 40)))], k = rnd();
    px(x, tone[0], u, v, 4, 4);
    if (k > .8) px(x, tone[k > .9 ? 1 : 2], u + rnd() * 2, v + rnd() * 3, 1 + rnd() * 3, 1);
  }
  const each = (kinds, f) => rows.forEach((row, r) => [...row].forEach((k, q) => { if (kinds.includes(k)) f(q * T, r * T, q, r, k); }));
  const edges = (a, b, q, r, same, color, w = 2) => {
    if (r && !same(is(q, r - 1))) px(x, color, a, b, T, w); if (r < R - 1 && !same(is(q, r + 1))) px(x, color, a, b + T - w, T, w);
    if (q && !same(is(q - 1, r))) px(x, color, a, b, w, T); if (q < C - 1 && !same(is(q + 1, r))) px(x, color, a + T - w, b, w, T);
  };
  const paved = (k) => k === '=' || k === 'W' || k === 'P' || k === undefined;
  each('#', (a, b) => px(x, '#123a45', a, b, T, T));
  each('=W', (a, b, q, r) => {
    const snowy = zone(a) === 'snow', [m, l, d] = snowy ? ['#7f93c9', '#8fa3d6', '#7184ba'] : zone(a) === 'beach' ? ['#7d6b94', '#8b79a3', '#6f5e86'] : ['#7566ad', '#8a7bc4', '#65569d'];
    px(x, m, a, b, T, T);
    for (let i = 0; i < 9; i++) px(x, rnd() > .5 ? l : d, a + rnd() * 14, b + 1 + rnd() * 14, 2, 1);
    edges(a, b, q, r, paved, snowy ? '#6578b0' : '#4d3f86', 1);
  });
  each('~', (a, b, q, r) => {
    px(x, '#3149b8', a, b, T, T);
    const wet = (k) => k === '~' || k === 'P';
    if (map.dark) px(x, '#1f6f8f', a, b, T, T);
    edges(a, b, q, r, wet, zone(a) === 'beach' ? '#dfe9ff' : '#174350', 2);
    if (wet(is(q, r - 1)) === false) px(x, '#24378f', a, b + 2, T, 3);
  });
  each('P', (a, b) => { px(x, '#a8785a', a, b, T, T); for (let i = 0; i < 16; i += 5) px(x, '#7a4f48', a + i, b, 1, T); px(x, '#c79a78', a + 1, b + 2, 3, 1); px(x, '#c79a78', a + 11, b + 9, 3, 1); });
  each('PP', (a, b, q, r) => { if (is(q, r - 1) !== 'P') px(x, '#5a3547', a, b, T, 2); if (is(q, r + 1) !== 'P') px(x, '#5a3547', a, b + 14, T, 3); });
  each('i', (a, b, q, r) => {
    px(x, '#7fc0ee', a, b, T, T); px(x, '#a5d8fa', a + 2 + rnd() * 6, b + 3 + rnd() * 3, 6, 1); px(x, '#d8f1ff', a + 4 + rnd() * 6, b + 8 + rnd() * 4, 3, 1); px(x, '#6aaee0', a, b + 15, T, 1); px(x, '#6aaee0', a + 15, b, 1, T);
    edges(a, b, q, r, (k) => k === 'i' || k === 'o', '#5c94cc', 1);
  });
  each(',', (a, b) => { for (let i = 0; i < 3; i++) { const u = a + 3 + i * 5, v = b + 4 + rnd() * 8, k = ['#ff8fa3', '#ffe08a', '#c4b6ff'][i]; px(x, k, u - 1, v); px(x, k, u + 1, v); px(x, k, u, v - 1); px(x, k, u, v + 1); px(x, '#fff', u, v); } });
  each('f', (a, b) => { for (const [i, k] of [[2, '#e8596a'], [9, '#ff9a4c']]) { const v = b + 3 + rnd() * 6; px(x, '#160B3A', a + i - 1, v - 1, 7, 5); px(x, k, a + i, v, 5, 3); px(x, '#fff', a + i + 1, v, 1, 1); px(x, '#f0d9a0', a + i + 1, v + 3, 3, 3); } });
  each('r', (a, b, q, r) => { px(x, '#5B3FD9', a, b, T, T); px(x, '#7A62F0', a + 4, b + 4, 8, 8); edges(a, b, q, r, (k) => k === 'r', '#7CFFC4', 1); });
  each('w', (a, b, q, r) => { px(x, r < 2 ? '#4a3a7a' : '#160B3A', a, b, T, T); if (r === 1) { px(x, '#2b2050', a, b + 11, T, 5); px(x, '#5c4a92', a, b + 10, T, 1); } if (r === 0 && q % 3 === 1) { px(x, '#160B3A', a + 1, b + 6, 14, 14); px(x, '#1b1145', a + 2, b + 7, 12, 12); px(x, '#fff3cf', a + 9, b + 9, 3, 3); } });
  each('X', (a, b) => { px(x, '#ffe08a', a, b + 2, T, 3); px(x, '#fff6cf', a, b + 6, T, 2); });
  each('MD', (a, b, q, r, k) => art.cliff(x, a, b, { face: is(q, r + 1) !== undefined && !'MD'.includes(is(q, r + 1)), top: r === 0 && !map.dark && ground === undefined, snowy: zone(a) === 'snow' && ground === undefined, seed: (q * 7 + r * 13) % 11 + (k === 'D' ? 0 : 1) }));
  each('D', (a, b) => { px(x, '#160B3A', a - 1, b - 5, 18, 21); px(x, '#0a0618', a + 1, b - 3, 14, 19); px(x, '#8c84bd', a - 3, b - 7, 22, 3); px(x, '#8c84bd', a - 3, b - 4, 3, 20); px(x, '#8c84bd', a + 16, b - 4, 3, 20); });
  return c;
}

/* ---------- the game ---------- */

export class Game {
  constructor(hero, { text, store, onMeet, download }) {
    Object.assign(this, { root: hero, text, store, onMeet, download });
    this.canvas = hero.querySelector('canvas'); this.x = this.canvas.getContext('2d');
    this.state = { ...structuredClone(NEW), ...store.get('game', {}) };
    this.keys = new Set(); this.fires = []; this.sparks = []; this.idle = 0; this.sound = store.get('sound', false);
    this.makeUi();
    if (this.state.map !== 'world') { [this.state.c, this.state.r] = MAPS[this.state.map].back; this.state.map = 'world'; }
    this.resize();
    this.load('world', this.state.c, this.state.r);
    const on = (el, type, f, opts) => { el.addEventListener(type, f, opts); this.undo.push(() => el.removeEventListener(type, f, opts)); };
    this.undo = [];
    on(this.canvas, 'pointerup', (e) => this.tap(e));
    on(document, 'keydown', (e) => this.key(e, true)); on(document, 'keyup', (e) => this.key(e, false));
    on(window, 'blur', () => this.keys.clear());
    const sizes = new ResizeObserver(() => this.resize());
    sizes.observe(this.canvas); this.undo.push(() => sizes.disconnect());
    this.stop = animate(this.canvas, (t, dt) => this.frame(t, dt));
    this.ready = true;
    if (calm.matches) this.frame(4000, 0);
  }

  destroy() { this.leave(); this.stop(); this.undo.forEach((f) => f()); this.ui.remove(); }

  /* ----- the parts made of text and buttons ----- */

  t(key, n) { return this.text[key].replace('{n}', n); }

  makeUi() {
    const ui = this.ui = document.createElement('div');
    ui.className = 'game';
    ui.innerHTML = `<div class="hud"><span class="count" title="${this.text.shards}"><i class="moon"></i><b class="n-shards"></b></span><span class="count" title="${this.text.coins}"><i class="gold"></i><b class="n-coins"></b></span>
        <button class="sound"></button><button class="leave">${this.text.exit}</button></div>
      <p class="goal"></p><p class="place"></p>
      <div class="talk" hidden><b></b><p aria-hidden="true"></p><span class="sr" aria-live="polite"></span><div class="pick"></div></div>`;
    this.root.append(ui);
    const $ = (q) => ui.querySelector(q);
    this.el = { talk: $('.talk'), name: $('.talk b'), words: $('.talk p'), live: $('.talk .sr'), pick: $('.pick'), place: $('.place'), goal: $('.goal'), shards: $('.n-shards'), coins: $('.n-coins'), sound: $('.sound') };
    $('.leave').onclick = () => this.leave();
    this.el.sound.onclick = () => { this.sound = !this.sound; this.store.set('sound', this.sound); this.hud(); this.beep('coin'); };
    this.el.talk.onclick = (e) => { if (!e.target.closest('.pick')) this.next(); };
  }

  /** Back to the page: the hero goes on alone. */
  leave() {
    if (!this.played) return;
    this.keys.clear(); this.fishing = null; this.ending = null; this.wipe = null; this.hush();
    this.ui.querySelector('.finish')?.remove();
    if (this.map !== 'world') this.load('world', ...MAPS[this.map].back);
    this.played = false; this.idle = 0; this.save();
    this.root.classList.remove('played');
  }

  /** The visitor has taken the controls. */
  begin() {
    if (this.played) return;
    this.played = true; this.stop.always(); this.hero.route = [];
    this.root.classList.add('played');
    // On a phone or a low window the game takes the height of the screen: bring all of it into view.
    if (matchMedia('(max-width:700px), (max-height:800px)').matches) this.root.scrollIntoView({ block: 'start' });
    this.banner(this.zone); this.hud();
  }

  hud() {
    const { shards, coins, done, talked, chicks } = this.state, e = this.el;
    e.shards.textContent = `${shards.length}/5`; e.coins.textContent = this.purse();
    e.sound.textContent = '♪'; e.sound.classList.toggle('off', !this.sound); e.sound.setAttribute('aria-label', this.text[this.sound ? 'soundOff' : 'soundOn']);
    const missing = SHARDS.find((s) => !shards.includes(s));
    const [key, col, n] = done ? [coins.length === 20 ? 'goalAll' : 'goalCoins', null, coins.length]
      : !talked.includes('elder') && !shards.length ? ['goalStart', at('village', 11)]
        : !missing ? ['goalAltar', at('snow', 26)]
          : { fish: ['goalFish', at('beach', 3)], chicks: ['goalChicks', at('village', 8), chicks.length], chest: ['goalChest', at('forest', 32)], cave: ['goalCave', at('ruins', 14)], ice: ['goalIce', at('snow', 4)] }[missing];
    this.goal = { col, text: this.t(key, n) }; this.arrow = null;
  }

  banner(zone) { const p = this.el.place; p.textContent = this.text[zone]; p.classList.remove('show'); void p.offsetWidth; p.classList.add('show'); }
  purse() { return this.state.coins.length - HATS.reduce((s, [h, price]) => s + (this.state.hats.includes(h) ? price : 0), 0); }
  has(id) { return this.state.shards.includes(id); }
  save() { this.store.set('game', this.state); }

  beep(name) {
    if (!this.sound) return;
    const notes = { step: [[330, .03]], talk: [[520, .025]], coin: [[988, .07], [1319, .16]], shard: [[523, .1], [659, .1], [784, .1], [1047, .3]], no: [[196, .12], [147, .2]], chick: [[1500, .05], [1900, .06]], fire: [[240, .05], [360, .08]], door: [[300, .06], [220, .08]], end: [[523, .16], [659, .16], [784, .16], [1047, .16], [988, .16], [1047, .5]] }[name];
    try {
      this.audio ??= new AudioContext(); this.audio.resume();
      let when = this.audio.currentTime;
      for (const [hz, long] of notes) {
        const o = this.audio.createOscillator(), v = this.audio.createGain();
        o.type = 'square'; o.frequency.value = hz; v.gain.setValueAtTime(name === 'talk' ? .012 : .035, when); v.gain.exponentialRampToValueAtTime(.0005, when + long);
        o.connect(v).connect(this.audio.destination); o.start(when); o.stop(when + long); when += long * .85;
      }
    } catch { /* no sound on this device */ }
  }

  /* ----- talking ----- */

  /** Shows a text, one box at a time. picks: [[label, what it does]]. */
  say(who, key, { n, then, picks } = {}) {
    this.keys.clear(); this.hero.route = [];
    this.talk = { pages: this.t(key, n).split('|'), i: 0, then, picks };
    this.el.name.textContent = who ? this.text[who] : ''; this.el.name.hidden = !who;
    this.el.talk.hidden = false; this.root.classList.add('talking');
    this.page();
  }

  page() {
    const { pages, i } = this.talk, e = this.el;
    this.talk.shown = calm.matches ? 999 : 0; this.talk.ready = false;
    e.live.textContent = pages[i]; e.words.textContent = ''; e.pick.replaceChildren(); e.talk.classList.remove('more');
    this.type(0);
  }

  type(dt) {
    const k = this.talk;
    if (!k || k.ready) return;
    const page = k.pages[k.i], before = Math.floor(k.shown);
    k.shown += dt / 20;
    if (Math.floor(k.shown) !== before && Math.floor(k.shown) % 3 === 0) this.beep('talk');
    this.el.words.textContent = page.slice(0, k.shown);
    if (k.shown < page.length) return;
    k.ready = true; this.el.talk.classList.add('more');
    if (k.i === k.pages.length - 1 && k.picks) {
      this.el.talk.classList.remove('more');
      this.el.pick.append(...k.picks.map(([label, does]) => { const b = document.createElement('button'); b.textContent = label; b.onclick = () => { this.hush(); this.canvas.focus({ preventScroll: true }); does?.(); }; return b; }));
      this.el.pick.firstChild.focus({ preventScroll: true });
    }
  }

  next() {
    const k = this.talk;
    if (!k) return;
    if (!k.ready) { k.shown = 999; this.type(0); return; }
    if (k.i < k.pages.length - 1) { k.i++; this.page(); return; }
    if (k.picks || k.wait) return;
    this.hush(); k.then?.();
  }

  hush() { this.talk = null; this.el.talk.hidden = true; this.root.classList.remove('talking'); }

  /* ----- the story ----- */

  shard(id) {
    if (this.has(id)) return;
    this.state.shards.push(id); this.save(); this.hud(); this.beep('shard'); this.burst(this.hero.x + 6, this.hero.y - 6, 26); this.lift = 1600;
    // The ice would make the way back as long as the way in.
    this.say('', 'gotShard', { n: this.state.shards.length, then: () => { if (id === 'ice') this.enter('world', ...MAPS.grotto.back); } });
  }

  elder() {
    const { shards, done, talked } = this.state;
    if (done) this.say('elder', 'elderEnd');
    else if (shards.length === 5) this.say('elder', 'elderAll');
    else if (talked.includes('elder')) this.say('elder', 'elderMid', { n: shards.length });
    else { talked.push('elder'); this.save(); this.hud(); this.say('elder', 'elderStart'); }
  }

  mina() {
    if (this.has('chicks')) return this.say('mina', 'minaEnd');
    const left = 3 - this.state.chicks.length;
    if (!left) return this.say('mina', 'minaWin', { then: () => this.shard('chicks') });
    const known = this.state.talked.includes('mina');
    if (!known) { this.state.talked.push('mina'); this.save(); }
    return this.say('mina', known ? 'minaMid' : 'minaStart', { n: left });
  }

  fisher() {
    if (this.has('fish')) return this.say('fisher', 'fishEnd');
    return this.say('fisher', 'fishStart', { picks: [[this.text.fishYes, () => this.fish(0)], [this.text.fishNo]] });
  }

  fish(caught) {
    this.hero.dir = 'left';
    this.fishing = { caught, left: 1200 + Math.random() * 1900, bite: 0 };
    this.say('', 'fishWait'); this.talk.wait = true;
  }

  pull() {
    const f = this.fishing;
    if (!f.bite) return;
    this.fishing = null; this.hush();
    if (f.caught) this.say('fisher', 'fishWin', { then: () => this.shard('fish') });
    else { this.beep('no'); this.say('fisher', 'fishBoot', { then: () => this.fish(1) }); }
  }

  shop() {
    const { hats, hat } = this.state;
    const label = (h) => this.text['hat' + cap(h)];
    const wear = (h) => { this.state.hat = h; this.save(); this.hud(); this.beep('coin'); this.say('merchant', 'shopDone'); };
    this.say('merchant', 'shopHi', { n: this.purse(), picks: [
      ...HATS.map(([h, price]) => [`${label(h)}: ${hats.includes(h) ? this.text.hatMine : price}`, () => {
        if (hats.includes(h)) return wear(h);
        if (this.purse() < price) { this.beep('no'); return this.say('merchant', 'shopPoor', { n: price - this.purse() }); }
        hats.push(h); return wear(h);
      }]),
      ...(hat ? [[this.text.hatNone, () => { this.state.hat = ''; this.save(); }]] : []), [this.text.fishNo],
    ] });
  }

  riddle() {
    if (this.has('chest')) return this.say('', 'empty');
    const no = () => { this.beep('no'); this.say('', 'chestNo'); };
    return this.say('', 'chestAsk', { picks: [[this.text.chestRun, no], [this.text.chestSave, () => this.say('', 'chestYes', { then: () => this.shard('chest') })], [this.text.chestSkip, no]] });
  }

  brazier(i) {
    if (this.fires.includes(i) || this.gate || this.has('cave')) return;
    this.fires.push(i); this.beep('fire');
    if (this.fires.some((f, k) => f !== k)) { if (this.fires.length === 3) { this.beep('no'); this.say('', 'brazierNo', { then: () => { this.fires = []; } }); } return; }
    if (this.fires.length === 3) { this.gate = true; this.say('', 'brazierYes', { then: () => { this.open(); this.beep('door'); } }); }
  }

  /** The gate of the cave is gone. */
  open() { this.things = this.things.filter((o) => !o.gate); this.solidify(); }

  altar() {
    const n = this.state.shards.length;
    if (this.state.done) return this.say('dragon', 'dragonSays');
    if (n < 5) return this.say('', 'altarNo', { n });
    return this.say('', 'altarGo', { then: () => { this.root.classList.add('inside'); this.ending = { time: 0 }; this.beep('end'); } });
  }

  endingFrame(dt) {
    const e = this.ending;
    e.time += dt;
    if (Math.random() < .3) this.burst(this.cx + Math.random() * this.w, this.cy + Math.random() * this.h * .5, 5);
    if (e.time > 4200 && !e.spoke) {
      e.spoke = true;
      this.say('dragon', 'dragonSays', { then: () => {
        this.state.done = true; this.save(); this.hud(); this.beep('shard'); this.burst(this.trail[0][0] + 7, this.trail[0][1] + 6, 50);
        this.say('', 'golden', { then: () => { e.leave = e.time; } });
      } });
    }
    if (e.leave && e.time - e.leave > 3400) { this.ending = null; this.root.classList.remove('inside'); this.finish(); }
  }

  finish() {
    const box = document.createElement('div');
    box.className = 'finish';
    box.innerHTML = `<h2>${this.text.theEnd}</h2><p>${this.text.endText}</p><button class="btn">${this.text.endMore}</button><button class="btn quiet get">${this.download}</button><button class="link again">${this.text.endAgain}</button>`;
    this.ui.append(box);
    box.querySelector('.btn').focus();
    box.addEventListener('click', (e) => {
      if (!e.target.closest('button')) return;
      box.remove(); this.canvas.focus({ preventScroll: true });
      if (e.target.closest('.get')) { this.leave(); document.querySelector('#cta')?.click(); }
      if (e.target.closest('.again')) { this.state = structuredClone(NEW); this.fires = []; this.gate = false; this.save(); this.load('world', NEW.c, NEW.r); this.hud(); }
    });
  }

  /* ----- places ----- */

  enter(map, c, r) {
    if (this.wipe) return;
    this.keys.clear(); this.hero.route = []; this.beep('door');
    this.wipe = { time: 0, go: () => this.load(map, c, r) };
  }

  load(map, c, r) {
    const m = MAPS[map];
    this.map = map; this.rows = m.rows; this.cols = m.rows[0].length;
    m.painted ??= paintGround(m);
    this.things = thingsOf(map, this);
    if (map === 'cave') { this.gate = this.has('cave'); this.fires = []; if (this.gate) this.things = this.things.filter((o) => !o.gate); }
    this.tiles = [];
    this.rows.forEach((row, j) => [...row].forEach((k, i) => { if ('#ATCo|G"*~'.includes(k)) this.tiles.push([k, i, j]); }));
    this.solidify();
    this.pets = PETS[map].map(([name, a, b], i) => ({ name, x: a * T, hx: a * T, y: b * T, phase: i * 2.1 }));
    this.chicks = map === 'world' ? CHICKS.map(([a, b], id) => ({ id, x: a * T, hx: a * T, y: b * T + 5 })) : [];
    this.hero = { x: c * T + 2, y: r * T - 1, dir: map === 'world' ? 'down' : 'up', moving: false, route: [] };
    this.trail = Array.from({ length: 14 }, () => [this.hero.x - (map === 'world' ? 14 : 0), this.hero.y]);
    this.slide = null; this.pending = null; this.zone = null; this.sparks = [];
    this.root.classList.toggle('inside', map !== 'world');
    this.look(true); this.where();
  }

  solidify() {
    this.solid = new Set();
    this.rows.forEach((row, j) => [...row].forEach((k, i) => { if (SOLID.has(k) && !(k === 'G' && !this.things.some((o) => o.gate))) this.solid.add(i + ',' + j); }));
    for (const o of this.things) if (o.solid) for (let i = 0; i < (o.w ?? 1); i++) for (let j = 0; j < (o.h ?? 1); j++) this.solid.add((o.c + i) + ',' + (o.r + j));
  }

  /** Which place the hero is in, with its name when it changes. */
  where() {
    const c = this.tile()[0], zone = this.map === 'world' ? ZONES.find((z) => c < z.to).name : this.map;
    if (zone === this.zone) return;
    if (this.played) this.banner(zone);
    this.zone = zone;
  }

  resize() {
    const { width, height } = this.canvas.getBoundingClientRect();
    if (!width) return;
    const dpr = window.devicePixelRatio || 1, snap = (s) => Math.max(1, Math.floor(s * dpr) / dpr);
    const scale = Math.min(snap(height / 168), width < 700 ? 2 : width < 1700 || height < 920 ? 3 : 4);
    const w = Math.ceil(width / scale), h = Math.ceil(height / scale);
    if (w === this.w && h === this.h) return;
    Object.assign(this, { w, h, scale });
    this.canvas.width = w; this.canvas.height = h;
    this.paintBack();
    if (this.ready) { this.look(true); this.frame(this.last ?? 4000, 0); }
  }

  /** Sky, moon and mountains: they move less than the ground, or not at all. */
  paintBack() {
    const { w, h } = this, top = this.top = h - 9 * T, small = w < 260;
    const layer = (width, f) => { const c = document.createElement('canvas'); c.width = width; c.height = h; f(c.getContext('2d'), width); return c; };
    const span = Math.max(0, 162 * T - w);
    this.sky = layer(w, (x) => { paintSky(x, w, top + 10); this.moon = small ? [w - 27, Math.max(26, top - 74), 13] : [Math.round(w * .8), Math.max(36, Math.round(top * .3)), Math.min(27, Math.round(top * .22))]; paintMoon(x, ...this.moon); });
    this.far = layer(Math.ceil(w + span * .06), (x, l) => paintRidge(x, l, top + 8, small ? 58 : 72, '#6a3f9e', '#8a57b0', 11, 46));
    this.near = layer(Math.ceil(w + span * .16), (x, l) => { paintRidge(x, l, top + 8, small ? 36 : 44, '#3d2784', '#54389c', 29, 34); for (let u = -6; u < l; u += 11) drawTree(x, u, top - 17 + ((u * 13) % 5), 1); });
  }

  /* ----- moving ----- */

  tile() { return [Math.floor((this.hero.x + 6) / T), Math.floor((this.hero.y + 13) / T)]; }
  kind(c, r) { return this.rows[r]?.[c]; }
  free(c, r) { return this.kind(c, r) !== undefined && !this.solid.has(c + ',' + r); }
  over(o, c, r, d = 0) { return c >= o.c - d && c < o.c + (o.w ?? 1) + d && r >= o.r - d && r < o.r + (o.h ?? 1) + d; }

  /** The way to the free tile nearest to a place. Ice can only be the last step. */
  route(to, touch) {
    const from = this.tile(), came = new Map([[from.join(), null]]), queue = [from];
    let best = from, near = Infinity;
    while (queue.length) {
      const p = queue.shift();
      const d = touch ? (this.beside(touch, ...p) ? 0 : 9 + Math.hypot(p[0] - touch.c, p[1] - touch.r)) : Math.hypot(p[0] - to[0], p[1] - to[1]);
      if (d < near) { near = d; best = p; }
      if (!d) break;
      if (this.kind(...p) === 'i' && p !== from) continue;
      for (const [a, b] of Object.values(WAYS)) { const n = [p[0] + a, p[1] + b]; if (this.free(...n) && !came.has(n.join())) { came.set(n.join(), p); queue.push(n); } }
    }
    const out = [];
    for (let q = best; q && q !== from; q = came.get(q.join())) out.unshift(q);
    return { way: out, near };
  }

  beside(o, c, r) { return (c >= o.c && c < o.c + (o.w ?? 1) && (r === o.r - 1 || r === o.r + (o.h ?? 1))) || (r >= o.r && r < o.r + (o.h ?? 1) && (c === o.c - 1 || c === o.c + (o.w ?? 1))); }

  tap(e) {
    this.canvas.focus({ preventScroll: true });
    if (this.ending || this.wipe) { if (this.talk) this.next(); return; }
    if (this.fishing) { this.pull(); return; }
    if (this.talk) { this.next(); return; }
    this.begin();
    const box = this.canvas.getBoundingClientRect(), a = (e.clientX - box.left) / this.scale + this.cx, b = (e.clientY - box.top) / this.scale + this.cy;
    const pet = this.pets.find((p) => Math.abs(p.x + 8 - a) < 15 && Math.abs(p.y + 6 - b) < 15);
    const to = [Math.floor(a / T), Math.floor(b / T)], h = this.hero;
    if (pet && Math.hypot(pet.x - h.x, pet.y - h.y) < 60) { this.onMeet(pet.name); return; }
    if (this.slide || b < -40) return;
    if (this.kind(...this.tile()) === 'i') { const u = a - h.x - 6, v = b - h.y - 8; this.step(Math.abs(u) > Math.abs(v) ? (u > 0 ? 'right' : 'left') : v > 0 ? 'down' : 'up'); return; }
    // People and houses are taller than their tile.
    const o = this.things.find((i) => i.act && this.over(i, ...to)) ?? this.things.find((i) => i.act && this.over(i, to[0], Math.floor((b + 12) / T)));
    const { way, near } = this.route(to, o);
    h.route = way; this.pending = o && !near ? o : null; this.spot = o ? null : { x: a, y: b, time: 0 };
    if (o && !way.length && !near) { this.pending = null; this.face(o); o.act(); }
  }

  /** An arrow key goes down. */
  press(d) {
    this.begin();
    if (this.talk || this.ending || this.wipe) return;
    this.keys.delete(d); this.keys.add(d); this.hero.route = []; this.pending = null;
  }

  key(e, down) {
    const active = document.activeElement;
    if (active !== this.canvas && !this.ui.contains(active)) return;
    if (document.querySelector('dialog[open]') || e.ctrlKey || e.metaKey || e.altKey) return;
    const dir = KEYS[e.key.length === 1 ? e.key.toLowerCase() : e.key];
    if (this.el.pick.childElementCount && dir) {
      if (down && !e.repeat) { const all = [...this.el.pick.children], i = all.indexOf(active) + (dir === 'up' || dir === 'left' ? -1 : 1); all[(i + all.length) % all.length].focus({ preventScroll: true }); }
      e.preventDefault(); return;
    }
    if (dir) { e.preventDefault(); if (!down) this.keys.delete(dir); else if (!e.repeat) this.press(dir); return; }
    if (!down) return;
    if (e.key === 'Escape') { this.leave(); return; }
    if ((e.key === 'Enter' || e.key === ' ') && active.tagName !== 'BUTTON') { e.preventDefault(); if (!e.repeat) this.act(); }
  }

  /** The A button: go on with the talk, or touch what is in front of the hero. */
  act() {
    if (this.fishing) { this.pull(); return; }
    if (this.talk) { this.next(); return; }
    if (this.ending || this.wipe || this.slide) return;
    this.begin();
    const h = this.hero, [c, r] = this.tile(), [a, b] = WAYS[h.dir];
    const pet = this.pets.find((p) => Math.hypot(p.x - h.x, p.y - h.y) < 26);
    const o = this.things.find((i) => i.act && this.over(i, c + a, r + b)) ?? (pet ? null : this.things.find((i) => i.act && this.beside(i, c, r)));
    if (o) { this.face(o); o.act(); } else if (pet) this.onMeet(pet.name);
  }

  face(o) {
    const [c, r] = this.tile();
    this.hero.dir = c < o.c ? 'right' : c >= o.c + (o.w ?? 1) ? 'left' : r < o.r ? 'down' : 'up';
  }

  /** One slide on the ice, up to the first thing in the way. */
  step(dir) {
    const [a, b] = WAYS[dir];
    let [c, r] = this.tile(), moved = false;
    this.hero.dir = dir;
    while (this.free(c + a, r + b)) { c += a; r += b; moved = true; if (this.kind(c, r) !== 'i') break; }
    if (moved || this.kind(c, r) === 'i') this.slide = { x: c * T + 2, y: r * T - 1 };
  }

  move(dt) {
    const h = this.hero, speed = dt * .074;
    h.moving = false;
    if (this.slide) {
      const s = this.slide, k = dt * .15, go = (v, to) => (Math.abs(to - v) <= k ? to : v + Math.sign(to - v) * k);
      h.x = go(h.x, s.x); h.y = go(h.y, s.y);
      if (h.x === s.x && h.y === s.y) { this.slide = null; this.keys.clear(); }
    } else if (!this.talk && !this.ending && !this.wipe) {
      const dir = [...this.keys].pop();
      if (dir) {
        const [u, v] = WAYS[dir];
        h.dir = dir; h.moving = true;
        if (this.kind(...this.tile()) === 'i') { this.step(dir); return; }
        const nx = h.x + u * speed, ny = h.y + v * speed;
        const probe = (x, y) => [Math.floor((x + 6 + u * 4) / T), Math.floor((y + 13 + (v < 0 ? -3 : v * 2)) / T)];
        const to = probe(nx, ny);
        if (this.free(...to)) { h.x = nx; h.y = ny; } else {
          h.moving = false;
          // A door opens by walking into it; near a corner the hero slips past it.
          const o = this.things.find((i) => i.door && dir === 'up' && this.over(i, ...to) && to[0] > i.c && to[0] < i.c + 3);
          if (o) { this.keys.clear(); o.act(); return; }
          for (const s of [-6, 6]) if (this.free(...probe(nx + (v ? s : 0), ny + (u ? s : 0)))) { if (v) h.x += Math.sign(s) * speed; else h.y += Math.sign(s) * speed; h.moving = true; break; }
        }
      } else if (h.route.length) {
        const [c, r] = h.route[0], tx = c * T + 2, ty = r * T - 1;
        if (Math.abs(tx - h.x) > speed) { h.dir = tx > h.x ? 'right' : 'left'; h.x += Math.sign(tx - h.x) * speed; } else if (Math.abs(ty - h.y) > speed) { h.dir = ty > h.y ? 'down' : 'up'; h.y += Math.sign(ty - h.y) * speed; h.x = tx; } else { h.x = tx; h.y = ty; h.route.shift(); }
        h.moving = true;
        if (!h.route.length && this.pending) { const o = this.pending; this.pending = null; h.moving = false; this.face(o); o.act(); return; }
      } else if (!this.played) this.stroll(dt);
      if (h.moving && this.kind(...this.tile()) === 'i') { h.route = []; this.step(h.dir); }
    }
    if (h.moving || this.slide) { this.trail.push([h.x, h.y]); this.trail.shift(); this.arrive(); }
  }

  /** Nobody at the controls: the hero shows the way around. */
  stroll(dt) {
    if (calm.matches) return;
    this.idle += dt;
    if (this.idle < 1600) return;
    this.idle = 0; this.heading ??= 1;
    const c = this.tile()[0];
    if (c > at('snow', 20)) this.heading = -1; else if (c < at('beach', 12)) this.heading = 1;
    this.hero.route = this.route([c + this.heading * (5 + Math.floor(Math.random() * 7)), Math.random() < .6 ? 4 : 3 + Math.floor(Math.random() * 3)]).way;
  }

  /** What happens on the tile the hero has just reached. */
  arrive() {
    const [c, r] = this.tile();
    this.where();
    if (!this.played) return;
    const id = `${this.map}:${c},${r}`;
    if (this.kind(c, r) === '*' && !this.state.coins.includes(id)) { this.state.coins.push(id); this.burst(c * T + 8, r * T + 6, 10); this.beep('coin'); this.save(); this.hud(); }
    const h = this.hero, chick = this.chicks.find((k) => !this.state.chicks.includes(k.id) && Math.hypot(k.x - h.x, k.y - h.y - 4) < 15);
    if (chick) { this.state.chicks.push(chick.id); this.save(); this.hud(); this.beep('chick'); this.burst(chick.x + 4, chick.y, 12); this.say('', 'chick', { n: this.state.chicks.length }); }
    const way = this.things.find((o) => o.way && this.over(o, c, r));
    if (way) this.enter(...way.way);
    else if (this.map === 'world' && this.state.c !== c) { this.state.c = c; this.state.r = r; if (c % 4 === 0) this.save(); }
  }

  look(now) {
    if (!this.hero) return;
    const W = this.cols * T, H = this.rows.length * T, h = this.hero;
    const fit = (v, size, view) => (size <= view ? (size - view) / 2 : Math.max(0, Math.min(size - view, v)));
    const cx = fit(h.x + 6 - this.w / 2, W, this.w), high = Math.ceil((this.w * this.scale < 700 ? 112 : 64) / this.scale);
    // Inside, the first rows must not end up under the counters.
    const cy = this.map === 'world' ? H - this.h : fit(h.y + 8 - this.h / 2 + high, H + high, this.h) - high;
    const k = now ? 1 : .14;
    this.fx = now ? cx : this.fx + (cx - this.fx) * k; this.fy = now ? cy : this.fy + (cy - this.fy) * k;
    this.cx = Math.round(this.fx); this.cy = Math.round(this.fy);
  }

  burst(a, b, n) { if (this.sparks.length < 160) for (let i = 0; i < n; i++) { const k = Math.random() * 6.3, s = .02 + Math.random() * .06; this.sparks.push([a, b, Math.cos(k) * s, Math.sin(k) * s - .03, 500 + Math.random() * 700, ['#ffe08a', '#7CFFC4', '#fff', '#c4b6ff'][i % 4]]); } }

  /* ----- drawing ----- */

  frame(t, dt) {
    if (!this.ready || !this.w) return;
    this.last = t;
    if (this.wipe) { const was = this.wipe.time; this.wipe.time += dt; if (was < 320 && this.wipe.time >= 320) this.wipe.go(); if (this.wipe.time > 640) this.wipe = null; }
    this.type(dt); this.move(dt); if (this.ending) this.endingFrame(dt);
    if (this.fishing && this.talk?.ready !== undefined) this.fishFrame(dt);
    this.look(!dt);
    if (this.lift) this.lift = Math.max(0, this.lift - dt);
    const { x, w, h, cx, cy, hero } = this, world = this.map === 'world';
    if (world) this.paintSky(t); else px(x, '#0b0720', 0, 0, w, h);
    x.setTransform(1, 0, 0, 1, -cx, -cy);
    x.drawImage(MAPS[this.map].painted, 0, -24);
    const seen = (a, size = 40) => a > cx - size - 40 && a < cx + w + 40;
    const list = [], put = (y, draw) => list.push([y, draw]);
    const d = this.trail[0], walkers = [[hero.x + 6, hero.y + 12], [d[0] + 6, d[1] + 12]];
    for (const [k, c, r] of this.tiles) {
      const a = c * T, b = r * T;
      if (!seen(a)) continue;
      if (k === '~') { for (let i = 0; i < 2; i++) { const u = (i * 9 + c * 5 + Math.floor(t / 260)) % 11; px(x, i ? '#a9c4ff' : '#5f7cf0', a + u, b + 6 + ((i * 7 + c * 3 + r * 5) % 9), 3 + i * 2, 1); } } else if (k === '#') put(b + 15, () => drawTree(x, a, b - 8)); else if (k === 'A') put(b + 15, () => art.pine(x, a, b - 8));
      else if (k === 'T') put(b + 15, () => art.palm(x, a, b - 8, t)); else if (k === 'C') put(b + 15, () => art.column(x, a, b, (c * 3 + r) % 4 === 0));
      else if (k === 'o') put(b + 15, () => art.rock(x, a, b, this.zone === 'snow' || this.map === 'grotto')); else if (k === '|') put(b + 14, () => art.fence(x, a, b, this.kind(c + 1, r) === '|' || this.kind(c - 1, r) === '|'));
      else if (k === '*') { if (!this.state.coins.includes(`${this.map}:${c},${r}`)) put(b + 13, () => art.coin(x, a, b, t)); } else if (k === 'G') { if (this.things.some((o) => o.gate)) put(b + 14, () => { for (let i = 1; i < 16; i += 4) { px(x, '#160B3A', a + i - 1, b - 6, 4, 22); px(x, '#b6aee0', a + i, b - 5, 2, 20); } px(x, '#8c84bd', a, b, 16, 2); }); } else if (k === '"') { const hit = walkers.some(([u, v]) => u > a - 2 && u < a + 18 && v > b - 2 && v < b + 18); put(b + 15.5, () => drawGrass(x, a, b, hit ? Math.sin(t / 60) : Math.sin(t / 700 + c * .8 + r))); }
    }
    for (const o of this.things) if (o.draw && seen(o.c * T, 64)) put((o.r + (o.h ?? 1)) * T - 2, () => { o.draw(x, o.c * T, o.r * T, t); if (o.wants?.() && this.played) art.mark(x, o.c * T + (o.w ? o.w * 8 - 6 : 2), o.r * T - 4, t); });
    for (const p of this.pets) if (seen(p.x)) this.drawPet(p, t, put);
    for (const k of this.chicks) {
      const back = this.state.chicks.includes(k.id), a = back ? (at('village', 3) + k.id) * T + Math.sin(t / 900 + k.id * 2) * 6 : k.x = k.hx + Math.sin(t / 1300 + k.id * 2) * 18, b = back ? (7 + k.id % 2 * .7) * T : k.y;
      if (seen(a)) put(b + 8, () => { px(x, 'rgba(10,5,35,.35)', a + 1, b + 7, 6, 2); x.drawImage(sprite('chick', { flip: Math.cos(t / (back ? 900 : 1300) + k.id * 2) < 0 }), a | 0, (b - Math.abs(Math.sin(t / 110)) * 1.5) | 0); });
    }
    const gold = this.state.done ? GOLD : undefined;
    put(d[1] + 12, () => drawDrake(x, d[0], d[1] + 4, hero.moving ? t : t / 2, d[0] > hero.x, gold));
    put(hero.y + 14, () => { drawHero(x, hero.x, hero.y - 2, hero.dir, hero.moving, t); const up = hero.moving && Math.floor(t / 130) % 2 ? 1 : 0; art.hat(x, this.state.hat, hero.x, hero.y - 2 - up, hero.dir); if (this.lift) art.shard(x, hero.x - 2, hero.y - 22, t); });
    if (this.fishing) put(999, () => { const f = this.fishing, a = 1 * T + 2, b = 4 * T + 8 + (f.bite ? Math.sin(t / 40) * 2 : Math.sin(t / 400)); px(x, '#160B3A', a, b, 5, 5); px(x, '#e8596a', a + 1, b + 1, 3, 2); px(x, '#fff', a + 1, b + 3, 3, 1); if (f.bite) art.mark(x, hero.x, hero.y, t); });
    list.sort((a, b) => a[0] - b[0]).forEach(([, f]) => f());
    if (this.spot) { const s = this.spot, k = (s.time += dt) / 380; if (k > 1) this.spot = null; else { x.globalAlpha = 1 - k; for (const [u, v] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) px(x, '#7CFFC4', s.x + u * (3 + k * 6), s.y + v * (2 + k * 4), 2, 2); x.globalAlpha = 1; } }
    this.paintLight(t);
    this.sparks = this.sparks.filter((s) => (s[4] -= dt) > 0);
    for (const s of this.sparks) { s[0] += s[2] * dt; s[1] += s[3] * dt; s[3] += dt * .00006; px(x, s[5], s[0], s[1], s[4] > 400 ? 2 : 1, s[4] > 400 ? 2 : 1); }
    x.setTransform(1, 0, 0, 1, 0, 0);
    if (this.ending) this.paintDragon(t);
    if (world) this.paintAir(t);
    if (this.wipe) { const k = this.wipe.time < 320 ? 1 - this.wipe.time / 320 : (this.wipe.time - 320) / 320; this.iris(Math.max(0, k)); }
    this.pointGoal();
  }

  drawPet(p, t, put) {
    const { x } = this, seen = Math.hypot(p.x - this.hero.x, p.y - this.hero.y) < 26;
    put(p.y + 12, () => {
      if (!seen) p.x = p.hx + Math.sin(t / 2100 + p.phase) * 11;
      const hop = Math.abs(Math.sin(t / 260 + p.phase)) * (p.name === 'lumeo' ? 5 : p.name === 'pietrillo' ? 0 : 2);
      px(x, 'rgba(10,5,35,.3)', p.x + 2, p.y + 12, 12, 2); x.drawImage(sprite(p.name), p.x | 0, (p.y - hop) | 0);
      if (seen) art.mark(x, p.x + 2, p.y - 2, t);
    });
  }

  fishFrame(dt) {
    const f = this.fishing;
    f.left -= dt;
    if (f.left > 0) return;
    if (!f.bite) { f.bite = 1; f.left = 1100; this.beep('chick'); this.el.words.textContent = this.el.live.textContent = this.text.fishNow; this.talk.ready = true; } else { f.bite = 0; f.left = 1100 + Math.random() * 1900; this.el.words.textContent = this.el.live.textContent = this.text.fishLate; }
  }

  paintSky(t) {
    const { x, w, top, cx } = this;
    x.drawImage(this.sky, 0, 0);
    for (let i = 0; i < 26; i++) if (Math.sin(t / 420 + i * 1.9) > .72) { const a = (i * 97) % w, b = (i * 53) % Math.max(20, top * .6); px(x, '#b9b0e0', a - 1, b, 3, 1); px(x, '#b9b0e0', a, b - 1, 1, 3); px(x, '#fff', a, b); }
    const fall = (t % 9000) / 700;
    if (fall < 1) for (let i = 0; i < 12; i++) px(x, i < 3 ? '#fff' : '#8f7de0', w * .62 - fall * 90 + i * 2, 12 + fall * 45 - i, 2, 1);
    const [mx, my, mr] = this.moon, { shards, done } = this.state;
    // The moon misses a piece for every shard still lost.
    if (this.played && !done) SHARDS.forEach((s, i) => {
      if (shards.includes(s)) return;
      const [a, b, q] = [[-.45, .3, .2], [.1, -.62, .16], [.55, .1, .22], [-.55, -.3, .14], [.08, .1, .18]][i], n = Math.max(2, Math.round(mr * q));
      for (let v = -n; v <= n; v++) { const k = n - Math.abs(v); px(x, v < -n / 3 ? '#25165c' : '#432893', mx + a * mr - k * .7, my + b * mr + v, k * 1.4 + 1, 1); }
    });
    // Something large flies in front of it.
    const pass = ((t + 9000) % 24000) / 6500;
    if (pass < 1 && !this.ending) {
      x.save(); x.globalAlpha = Math.min(1, pass * 6, (1 - pass) * 6);
      x.drawImage(sprite('shape', { shade: '#160B3A' }), (mx + 62 - pass * 124 - 11) | 0, (my - 8 + Math.sin(t / 400) * 3) | 0, 22, Math.floor(t / 190) % 2 ? 20 : 17); x.restore();
    }
    // Northern lights, over the snow.
    const north = Math.max(0, Math.min(1, (cx + w - at('snow', 0) * T) / 260));
    if (north) { for (let u = 0; u < w; u += 3) for (const [i, c] of [[0, '#7CFFC4'], [1, '#7A62F0']]) { const y = top * .3 + i * 13 + Math.sin(u / 34 + t / 1700 + i) * 10 + Math.sin(u / 13 - t / 1100) * 4; x.globalAlpha = north * (.13 + .07 * Math.sin(u / 9 + t / 500 + i * 2)); px(x, c, u, y, 3, 22 + Math.sin(u / 21 + t / 900) * 8); } x.globalAlpha = 1; }
    x.drawImage(this.far, -Math.round(cx * .06), 0); x.drawImage(this.near, -Math.round(cx * .16), 0);
  }

  /** Leaves in the woods, snow on the peak, fireflies in between. */
  paintAir(t) {
    const { x, w, top, cx } = this, H = this.h;
    for (let i = 0; i < 46; i++) {
      const a = ((((i * 71.3) % 400) + (i % 3 - 1.2) * t / 90 - cx) % (w + 20) + w + 20) % (w + 20) - 10, c = (a + cx) / T;
      if (c > at('snow', 1)) { const b = (i * 37 + t / (28 + i % 5 * 8)) % H; px(x, '#fff', a + Math.sin(t / 700 + i) * 4, b, i % 4 ? 1 : 2, i % 4 ? 1 : 2); } else if (c > at('forest', 2) && c < at('forest', 35)) { if (i % 3) continue; const b = top - 20 + (i * 37 + t / 45) % (H - top + 20); px(x, i % 2 ? '#3fb98a' : '#ff9a4c', a + Math.sin(t / 500 + i) * 6, b, 2, 1); } else if (i % 3 === 0) { const k = Math.sin(t / 700 + i); if (k < -.2) continue; x.globalAlpha = .5 + k / 2; px(x, 'rgba(124,255,196,.3)', a - 1, top + (i * 29) % 130 - 1, 3, 3); px(x, '#7CFFC4', a, top + (i * 29) % 130); x.globalAlpha = 1; }
    }
  }

  paintLight(t) {
    const { x, w, h, cx, cy } = this, lights = this.things.filter((o) => o.light && (!o.lit || o.lit()));
    if (!MAPS[this.map].dark) {
      x.globalCompositeOperation = 'lighter';
      for (const o of lights) for (const [s, a] of [[26, .05], [17, .07], [9, .1]]) { x.fillStyle = `rgba(255,214,120,${a + Math.sin(t / 300) * .008})`; x.beginPath(); x.arc(o.c * T + 8, o.r * T - 1, s, 0, 7); x.fill(); }
      x.globalCompositeOperation = 'source-over';
      return;
    }
    // In the dark you only see around you and around the fires.
    const c = this.shade ??= document.createElement('canvas');
    if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
    const s = c.getContext('2d');
    s.globalCompositeOperation = 'source-over'; s.clearRect(0, 0, w, h); s.fillStyle = 'rgba(7,4,22,.86)'; s.fillRect(0, 0, w, h); s.globalCompositeOperation = 'destination-out';
    const hole = (a, b, r) => { for (const [k, o] of [[1, .35], [.78, .5], [.55, 1]]) { s.fillStyle = `rgba(0,0,0,${o})`; s.beginPath(); s.arc(Math.round(a - cx), Math.round(b - cy), r * k + Math.sin(t / 240) * .8, 0, 7); s.fill(); } };
    hole(this.hero.x + 6, this.hero.y + 6, 50); for (const o of lights) hole(o.c * T + 8, o.r * T, 62);
    hole(11 * T, 7 * T, 40); hole(10 * T, 11 * T, 34);
    for (const o of this.things) if (o.light && !o.lit()) hole(o.c * T + 8, o.r * T + 9, 11);
    x.drawImage(c, cx, cy);
  }

  paintDragon(t) {
    const { x, w } = this, e = this.ending, [mx, my, mr] = this.moon, end = e.leave ? Math.min(1, (e.time - e.leave) / 3000) : 0, k = Math.min(1, e.time / 3600), glide = 1 - (1 - k) ** 3;
    x.globalAlpha = .25 + .15 * Math.sin(t / 200); x.fillStyle = '#fff3cf'; x.beginPath(); x.arc(mx, my, mr + 5 + 4 * Math.sin(t / 260), 0, 7); x.fill(); x.globalAlpha = 1;
    const size = (.4 + 2.8 * glide) * (1 - end * .85), a = mx + (w / 2 - mx) * glide * (1 - end), b = my + Math.max(40, this.top * .55 - my) * glide * (1 - end) + Math.sin(t / 400) * 4, flap = Math.floor(t / 200) % 2 ? 1 : .88;
    const W = Math.round(22 * size), H = Math.round(20 * size * flap), u = Math.round(a - W / 2), v = Math.round(b - H / 2);
    x.imageSmoothingEnabled = false;
    x.drawImage(sprite('shape', { shade: '#7CFFC4' }), u - 1, v - 1, W + 2, H + 2); x.drawImage(sprite('shape', { shade: '#5B3FD9' }), u, v, W, H); x.drawImage(sprite('shape', { shade: '#432893' }), 0, 9, 22, 11, u, v + Math.round(H * .45), W, Math.round(H * .55));
    if (size > 1.4) { const q = Math.round(size); px(x, '#7CFFC4', u + W * .41, v + H * .2, q, q); px(x, '#7CFFC4', u + W * .59 - q, v + H * .2, q, q); }
  }

  iris(k) {
    const { x, w, h } = this, r = k * Math.hypot(w, h) * .6, a = this.hero.x + 6 - this.cx, b = this.hero.y + 6 - this.cy;
    x.fillStyle = '#0b0720';
    for (let v = 0; v < h; v += 4) { const d = Math.abs(v + 2 - b), s = d < r ? Math.floor(Math.sqrt(r * r - d * d) / 4) * 4 : 0; x.fillRect(0, v, Math.max(0, a - s), 4); x.fillRect(a + s, v, w, 4); }
  }

  /** The goal, with an arrow when it is off to one side. */
  pointGoal() {
    const { col, text } = this.goal ?? {};
    if (!text) return;
    const c = this.tile()[0], arrow = this.map !== 'world' || col === null || col === undefined || Math.abs(col - c) < 7 ? '' : col < c ? '◀ ' : ' ▶';
    if (arrow === this.arrow) return;
    this.arrow = arrow; this.el.goal.textContent = arrow === '◀ ' ? arrow + text : text + arrow;
  }
}
