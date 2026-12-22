// The little pixel-art worlds: the playable one on the home page and the small scenes.
import { sprite } from './sprites.js';

const TILE = 16;
export const calm = matchMedia('(prefers-reduced-motion: reduce)');

function seeded(seed) {
  let s = seed;
  return () => ((s = (s * 16807) % 2147483647) / 2147483647);
}
const px = (x, color, a, b, w = 1, h = 1) => { x.fillStyle = color; x.fillRect(a | 0, b | 0, w, h); };

const loops = new Set();
/** Runs draw(time, step) at 30 frames a second, only while the canvas is on screen. */
function animate(canvas, draw) {
  const job = { canvas, draw, seen: false, last: 0 };
  job.watch = new IntersectionObserver((entries) => { job.seen = entries[entries.length - 1].isIntersecting; });
  job.watch.observe(canvas);
  loops.add(job);
  draw(calm.matches ? 4000 : 0, 0);
  return () => { job.watch.disconnect(); loops.delete(job); };
}
function tick(now) {
  if (!document.hidden) for (const job of loops) {
    if (!job.seen || now - job.last < 31) continue;
    if (calm.matches && !job.always) continue;
    const step = Math.min(66, now - job.last);
    job.last = now;
    job.draw(now, step);
  }
  requestAnimationFrame(tick);
}
requestAnimationFrame(tick);

/* ---------- objects ---------- */

function drawTree(x, a, b, tone = 0) {
  const c = [['#0f2c44', '#17475a', '#226970', '#3a9484'], ['#1a1450', '#2a2272', '#3d3498', '#5a4fc0']][tone];
  px(x, '#160B3A', a + 6, b + 19, 4, 5); px(x, '#5a3f66', a + 7, b + 19, 2, 4);
  [[5, 0, 6], [3, 2, 10], [2, 4, 12], [1, 7, 14], [0, 10, 16], [0, 15, 16], [2, 18, 12]].forEach(([i, j, w]) => px(x, c[0], a + i, b + j, w, 4));
  [[5, 2, 5], [4, 4, 8], [2, 8, 11], [2, 11, 12], [3, 15, 9]].forEach(([i, j, w]) => px(x, c[1], a + i, b + j, w, 3));
  [[6, 2, 3], [4, 5, 5], [3, 9, 6], [3, 13, 4]].forEach(([i, j, w]) => px(x, c[2], a + i, b + j, w, 2));
  [[6, 2, 2], [5, 5, 2], [3, 9, 2]].forEach(([i, j, w]) => px(x, c[3], a + i, b + j, w, 1));
}

function drawHouse(x, a, b) {
  const o = '#160B3A';
  px(x, o, a + 3, b + 24, 58, 32); px(x, '#cfc4f5', a + 4, b + 24, 56, 31);
  px(x, '#a598dc', a + 4, b + 24, 56, 4); px(x, '#a598dc', a + 4, b + 50, 56, 5);
  for (let i = 0; i < 24; i += 2) { px(x, o, a + 10 - i * 0.45, b + i, 44 + i * 0.9, 2); }
  for (let i = 1; i < 23; i += 1) px(x, i % 5 === 0 ? '#b3394f' : i < 6 ? '#ff8f7e' : '#e8596a', a + 11 - i * 0.45, b + i, 42 + i * 0.9, 1);
  px(x, o, a, b + 23, 64, 3); px(x, '#ff8f7e', a + 1, b + 23, 62, 1);
  px(x, o, a + 44, b - 6, 9, 12); px(x, '#a598dc', a + 45, b - 5, 7, 10); px(x, '#cfc4f5', a + 45, b - 5, 3, 10);
  px(x, o, a + 26, b + 36, 14, 20); px(x, '#6b3f7a', a + 27, b + 37, 12, 18); px(x, '#8a559b', a + 28, b + 38, 5, 16); px(x, '#ffe08a', a + 36, b + 46, 2, 2);
  for (const i of [9, 45]) { px(x, o, a + i, b + 33, 12, 12); px(x, '#ffe08a', a + i + 1, b + 34, 10, 10); px(x, '#fff6cf', a + i + 1, b + 34, 4, 4); px(x, o, a + i + 6, b + 34, 1, 10); px(x, o, a + i + 1, b + 39, 10, 1); }
}

function drawLamp(x, a, b) {
  px(x, '#160B3A', a + 6, b + 4, 4, 20); px(x, '#8279AD', a + 7, b + 6, 2, 17);
  px(x, '#160B3A', a + 4, b - 3, 8, 9); px(x, '#ffe08a', a + 5, b - 1, 6, 6); px(x, '#fffbe6', a + 6, b, 2, 3); px(x, '#5B3FD9', a + 4, b - 4, 8, 2);
}

function drawSign(x, a, b) {
  px(x, '#160B3A', a + 7, b + 10, 3, 6);
  px(x, '#160B3A', a + 1, b + 1, 14, 10); px(x, '#c69a63', a + 2, b + 2, 12, 8); px(x, '#f0d9a0', a + 2, b + 2, 12, 1);
  px(x, '#6b3f4a', a + 4, b + 4, 8, 1); px(x, '#6b3f4a', a + 4, b + 7, 6, 1);
}

function drawFire(x, a, b, t) {
  px(x, '#160B3A', a + 1, b + 11, 14, 4); px(x, '#8c5a4a', a + 2, b + 12, 12, 2); px(x, '#c98a63', a + 3, b + 12, 3, 1);
  const f = Math.floor(t / 110) % 4;
  const s = [0, 1, 0, -1][f];
  px(x, '#ff5f6a', a + 4, b + 5, 8, 7); px(x, '#ff5f6a', a + 6 + s, b + 1, 4, 5);
  px(x, '#ff9a4c', a + 5, b + 6, 6, 6); px(x, '#ff9a4c', a + 7 + s, b + 3 + (f % 2), 2, 4);
  px(x, '#ffe08a', a + 6, b + 8, 4, 4); px(x, '#fffbe6', a + 7, b + 10, 2, 2);
}

function drawGrass(x, a, b, sway) {
  for (let i = 0; i < 4; i++) for (let j = 0; j < 2; j++) {
    const u = a + i * 4 + (j ? 1 : 0), v = b + 2 + j * 7, s = sway;
    px(x, '#145a57', u, v + 3, 3, 5); px(x, '#2b9c80', u + (s > 0 ? 1 : 0), v + 1, 1, 6);
    px(x, '#7CFFC4', u + (s > 0 ? 2 : 0), v, 1, 2); px(x, '#3fb98a', u + 2, v + 2, 1, 4);
  }
}

/** A walking character. Legs alternate, the body bobs by one pixel. */
function drawHero(x, a, b, dir, moving, t) {
  const f = moving ? Math.floor(t / 130) % 4 : 0;
  const side = dir === 'left' || dir === 'right';
  const img = sprite(side ? 'heroSide' : dir === 'up' ? 'heroUp' : 'heroDown', { flip: dir === 'left' });
  px(x, 'rgba(10,5,35,.35)', a + 1, b + 15, 10, 2);
  const lift = [0, 1, 0, 1][f];
  const [l, r] = side ? (f === 1 ? [2, 7] : f === 3 ? [4, 5] : [3, 6]) : [3, 7];
  const up = side ? [0, 0] : [f === 1 ? 1 : 0, f === 3 ? 1 : 0];
  px(x, '#160B3A', a + l - 1, b + 13 - up[0], 4, 4); px(x, '#ff8a65', a + l, b + 13 - up[0], 2, 3);
  px(x, '#160B3A', a + r - 1, b + 13 - up[1], 4, 4); px(x, '#ff8a65', a + r, b + 13 - up[1], 2, 3);
  x.drawImage(img, a | 0, (b - lift) | 0);
}

function drawDrake(x, a, b, t, flip) {
  const hop = Math.abs(Math.sin(t / 190)) * 2;
  px(x, 'rgba(10,5,35,.35)', a + 2, b + 11, 10, 2);
  x.drawImage(sprite('drake', { flip }), a | 0, (b - hop) | 0);
}

/* ---------- sky ---------- */

const SKY = ['#0F0A24', '#140d33', '#1b1145', '#25165c', '#321d78', '#432893', '#5a37a8', '#7a4ab0', '#a363b2', '#cf82ad'];

function paintSky(x, w, h, seed = 7) {
  // Flat bands joined by a dithered row, as on an old console.
  const stops = [0, .3, .45, .57, .67, .75, .82, .88, .93, .97, 1];
  SKY.forEach((c, i) => {
    const y0 = Math.round(h * stops[i]), y1 = Math.round(h * stops[i + 1]);
    px(x, c, 0, y0, w, y1 - y0 + 1);
    if (i) for (let u = 0; u < w; u += 2) { px(x, c, u, y0 - 1); px(x, c, u + 1, y0 - 3); px(x, SKY[i - 1], u, y0 + 1); }
  });
  const r = seeded(seed);
  for (let i = 0; i < (w * h) / 420; i++) px(x, ['#ffffff', '#b9b0e0', '#7CFFC4', '#8279AD'][Math.floor(r() * 4)], r() * w, r() * h * .72);
}

function paintMoon(x, cx, cy, r) {
  for (let v = -r - 7; v <= r + 7; v++) for (let u = -r - 7; u <= r + 7; u++) {
    const d = Math.hypot(u, v);
    if (d > r && d < r + 7 && (u + v) % 2 === 0 && (d < r + 3 || (u - v) % 4 === 0)) px(x, 'rgba(255,240,200,.22)', cx + u, cy + v);
    if (d <= r) px(x, Math.hypot(u + r * .28, v + r * .28) > r * 1.02 ? '#e3c9a8' : '#fff3cf', cx + u, cy + v);
  }
  [[-.4, -.3, .2], [.25, .15, .27], [-.2, .5, .14], [.4, -.45, .12]].forEach(([a, b, s]) => {
    const q = r * s;
    for (let v = -q; v <= q; v++) for (let u = -q; u <= q; u++) if (Math.hypot(u, v) <= q) px(x, '#ecd6b0', cx + a * r + u, cy + b * r + v);
  });
}

function paintRidge(x, w, base, height, color, edge, seed, step) {
  const r = seeded(seed);
  const pts = [];
  for (let i = -step; i <= w + step * 2; i += step) pts.push([i + r() * step * .4, base - height * (pts.length % 2 ? .35 + r() * .25 : .65 + r() * .35)]);
  let k = 0;
  for (let u = 0; u < w; u++) {
    while (pts[k + 1][0] < u) k++;
    const [a, b] = [pts[k], pts[k + 1]];
    const y = Math.round((a[1] + (b[1] - a[1]) * (u - a[0]) / (b[0] - a[0])) / 2) * 2;
    px(x, color, u, y, 1, base - y + 2);
    if (b[1] > a[1]) px(x, edge, u, y, 1, 3 + ((u * 7) % 5));
  }
}

/* ---------- the playable world ---------- */

export class World {
  constructor(canvas, { onMeet, onPlay }) {
    this.canvas = canvas; this.x = canvas.getContext('2d'); this.onMeet = onMeet; this.onPlay = onPlay;
    this.keys = new Set(); this.hero = null; this.idle = 0; this.sparks = [];
    this.resize();
    this.sizes = new ResizeObserver(() => this.resize());
    this.sizes.observe(canvas);
    canvas.addEventListener('pointerup', (e) => this.tap(e));
    canvas.addEventListener('keydown', (e) => this.key(e, true));
    canvas.addEventListener('keyup', (e) => this.key(e, false));
    canvas.addEventListener('blur', () => this.keys.clear());
    this.stop = animate(canvas, (t, dt) => this.frame(t, dt));
  }

  destroy() { this.stop(); this.sizes.disconnect(); }

  resize() {
    const { width, height } = this.canvas.getBoundingClientRect();
    if (!width) return;
    const scale = width < 700 ? 2 : width < 1700 ? 3 : 4;
    const w = Math.ceil(width / scale), h = Math.ceil(height / scale);
    if (w === this.w && h === this.h) return;
    Object.assign(this, { w, h, scale });
    this.canvas.width = w; this.canvas.height = h;
    this.build();
  }

  build() {
    const { w, h } = this;
    const small = w < 260;
    this.cols = Math.ceil(w / TILE);
    this.rows = small ? 9 : 7;
    this.top = h - this.rows * TILE;
    const C = this.cols, R = this.rows;
    const path = small ? 4 : 3;
    this.path = path;
    this.solid = new Set(); this.grass = []; this.things = []; this.water = null;
    const block = (c, r) => this.solid.add(c + ',' + r);
    for (let c = 0; c < C; c++) block(c, 0);
    const house = small ? C - 5 : Math.round(C * .74);
    for (let c = 0; c < 4; c++) for (let r = 0; r < path; r++) block(house + c, r);
    this.things.push({ y: this.top + path * TILE - 2, draw: (x) => drawHouse(x, house * TILE, this.top + path * TILE - 57) });
    const smoke = [house * TILE + 48, this.top + path * TILE - 64];
    this.smoke = smoke;
    // Pond, below the path.
    const pond = small ? [0, path + 2, 4, 2] : [Math.round(C * .52), path + 1, 6, 2];
    this.water = pond;
    for (let c = 0; c < pond[2]; c++) for (let r = 0; r < pond[3]; r++) block(pond[0] + c, pond[1] + r);
    // Tall grass.
    const patch = (c0, r0, cw, rh) => { for (let c = c0; c < c0 + cw; c++) for (let r = r0; r < r0 + rh; r++) if (c < C && !this.solid.has(c + ',' + r)) this.grass.push([c, r]); };
    if (small) { patch(1, 1, 4, 2); patch(C - 6, path + 2, 5, 3); } else { patch(Math.round(C * .1), path + 1, 6, 3); patch(Math.round(C * .4), 1, 4, 2); patch(C - 6, path + 2, 5, 2); }
    this.tall = new Set(this.grass.map((g) => g.join()));
    const lamp = (c, r) => { block(c, r); this.things.push({ y: this.top + r * TILE + 15, draw: (x) => drawLamp(x, c * TILE, this.top + r * TILE - 8), lamp: [c * TILE + 8, this.top + r * TILE - 6] }); };
    lamp(house - 1, path - 1); lamp(small ? 5 : Math.round(C * .33), path - 1);
    const sign = small ? 6 : house + 5;
    block(sign, path - 1); this.things.push({ y: this.top + path * TILE - 1, draw: (x) => drawSign(x, sign * TILE, this.top + (path - 1) * TILE) });
    const tree = (c, r) => { if (this.solid.has(c + ',' + r) || this.tall.has(c + ',' + r)) return; block(c, r); this.things.push({ y: this.top + r * TILE + 15, draw: (x) => drawTree(x, c * TILE, this.top + r * TILE - 8) }); };
    if (!small) { tree(1, path + 1); tree(0, path + 2); tree(Math.round(C * .33) + 2, path + 2); tree(C - 1, 1); tree(house - 3, 1); tree(house - 4, 2); tree(Math.round(C * .22), 1); }
    // Still parts, painted once.
    const still = this.still = document.createElement('canvas');
    still.width = w; still.height = h;
    const x = still.getContext('2d');
    paintSky(x, w, this.top + 10);
    this.moon = small ? [w - 27, this.top - 50, 13] : [Math.round(w * .8), Math.round(this.top * .34), 27];
    paintMoon(x, ...this.moon);
    const base = this.top + 8;
    paintRidge(x, w, base, small ? 58 : 72, '#6a3f9e', '#8a57b0', 11, 46);
    paintRidge(x, w, base, small ? 36 : 44, '#3d2784', '#54389c', 29, 34);
    for (let u = -6; u < w; u += 11) drawTree(x, u, base - 25 + ((u * 13) % 5), 1);
    // Ground.
    const r = seeded(5);
    px(x, '#1c4f5c', 0, this.top, w, R * TILE);
    for (let i = 0; i < w * R / 5; i++) px(x, r() > .5 ? '#236470' : '#174350', r() * w, this.top + r() * R * TILE, 1 + r() * 2, 1);
    for (let i = 0; i < w / 14; i++) { const a = r() * w, b = this.top + 20 + r() * (R * TILE - 26), c = ['#ff8fa3', '#ffe08a', '#c4b6ff'][i % 3]; px(x, c, a - 1, b); px(x, c, a + 1, b); px(x, c, a, b - 1); px(x, c, a, b + 1); px(x, '#fff', a, b); }
    const py = this.top + path * TILE;
    const road = (a, b, cw, ch) => {
      px(x, '#4d3f86', a, b, cw, ch); px(x, '#7566ad', a, b + 1, cw, ch - 2);
      for (let i = 0; i < cw * ch / 26; i++) px(x, r() > .5 ? '#8a7bc4' : '#65569d', a + r() * cw, b + 1 + r() * (ch - 3), 2, 1);
    };
    road(0, py, w, TILE);
    for (let u = 0; u < w; u += 5) { px(x, '#1c4f5c', u + r() * 3, py, 2, 1); px(x, '#1c4f5c', u + r() * 3, py + 15, 2, 1); }
    for (let u = -8; u < w; u += 13) drawTree(x, u, this.top - 13 + ((u * 7) % 4));
    // Who lives here.
    const g = this.grass, at = (i) => g[Math.floor(i * (g.length - 1))];
    this.pets = [['germolo', at(.12)], ['lumeo', at(.55)], ['tizzolo', at(.95)]].map(([name, [c, q]], i) => ({ name, x: c * TILE, y: this.top + q * TILE, hx: c * TILE, phase: i * 2.1 }));
    const start = small ? 2 : Math.round(C * .3);
    this.hero = { x: start * TILE + 2, y: py - 2, dir: 'right', moving: false, route: [] };
    this.trail = Array.from({ length: 16 }, () => [this.hero.x - 14, this.hero.y + 4]);
    const f = seeded(99);
    this.flies = Array.from({ length: small ? 9 : 18 }, () => [f() * w, this.top - 6 + f() * (R * TILE - 10), f() * 7]);
    if (calm.matches) this.frame(4000, 0);
  }

  tileOf(a, b) { return [Math.floor((a + 6) / TILE), Math.floor((b + 13 - this.top) / TILE)]; }
  free(c, r) { return c >= 0 && r > 0 && c < this.cols && r < this.rows && !this.solid.has(c + ',' + r); }

  /** Shortest way between two tiles, or none. */
  route(from, to) {
    const key = (p) => p.join();
    const came = new Map([[key(from), null]]);
    const queue = [from];
    while (queue.length) {
      const p = queue.shift();
      if (key(p) === key(to)) { const out = []; let q = p; while (q && key(q) !== key(from)) { out.unshift(q); q = came.get(key(q)); } return out; }
      for (const [a, b] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const n = [p[0] + a, p[1] + b];
        if (this.free(...n) && !came.has(key(n))) { came.set(key(n), p); queue.push(n); }
      }
    }
    return [];
  }

  point(e) { const b = this.canvas.getBoundingClientRect(); return [(e.clientX - b.left) / this.scale, (e.clientY - b.top) / this.scale]; }

  tap(e) {
    const [a, b] = this.point(e);
    const pet = this.pets.find((p) => Math.abs(p.x + 8 - a) < 15 && Math.abs(p.y + 6 - b) < 15);
    if (pet) return this.onMeet(pet.name);
    const to = [Math.floor(a / TILE), Math.floor((b - this.top) / TILE)];
    if (!this.free(...to)) return;
    this.idle = -9000; this.played = true; this.onPlay();
    this.hero.route = this.route(this.tileOf(this.hero.x, this.hero.y), to);
  }

  key(e, down) {
    const dir = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right', w: 'up', s: 'down', a: 'left', d: 'right' }[e.key];
    if (dir) { e.preventDefault(); this.keys[down ? 'add' : 'delete'](dir); this.hero.route = []; this.idle = -9000; this.played = true; this.onPlay(); return; }
    if (down && (e.key === 'Enter' || e.key === ' ')) {
      const pet = this.near(30);
      if (pet) { e.preventDefault(); this.onMeet(pet.name); }
    }
  }

  near(d) { return this.pets.find((p) => Math.hypot(p.x - this.hero.x, p.y - this.hero.y) < d); }

  move(dt) {
    const h = this.hero, speed = dt * .052;
    let dir = [...this.keys].pop();
    if (!dir && h.route.length) {
      const [c, r] = h.route[0], tx = c * TILE + 2, ty = this.top + r * TILE - 1;
      if (Math.abs(tx - h.x) > speed) { h.dir = tx > h.x ? 'right' : 'left'; h.x += Math.sign(tx - h.x) * speed; }
      else if (Math.abs(ty - h.y) > speed) { h.dir = ty > h.y ? 'down' : 'up'; h.y += Math.sign(ty - h.y) * speed; h.x = tx; }
      else { h.x = tx; h.y = ty; h.route.shift(); }
      h.moving = true;
      if (!h.route.length && this.played) { const pet = this.near(12); if (pet) this.onMeet(pet.name); }
    } else if (dir) {
      const [u, v] = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] }[dir];
      const nx = h.x + u * speed, ny = h.y + v * speed;
      h.dir = dir; h.moving = true;
      if (this.free(...this.tileOf(nx + u * 4, ny + (v < 0 ? -3 : v * 2)))) { h.x = nx; h.y = ny; }
    } else {
      h.moving = false;
      this.idle += dt;
      // Nobody at the controls: the hero wanders on their own.
      if (this.idle > 1500) {
        this.idle = 0;
        for (let i = 0; i < 12; i++) {
          const to = Math.random() < .55 ? [Math.floor(Math.random() * this.cols), this.path] : [Math.floor(Math.random() * this.cols), 1 + Math.floor(Math.random() * (this.rows - 1))];
          if (this.free(...to)) { h.route = this.route(this.tileOf(h.x, h.y), to); break; }
        }
      }
    }
    if (h.moving) { this.trail.push([h.x, h.y]); this.trail.shift(); }
  }

  frame(t, dt) {
    if (!this.hero) return;
    this.move(dt);
    const { x, w } = this, h = this.hero;
    x.drawImage(this.still, 0, 0);
    // Twinkling stars and, now and then, a falling one.
    for (let i = 0; i < 26; i++) if (Math.sin(t / 420 + i * 1.9) > .72) { const a = (i * 97) % w, b = (i * 53) % Math.max(20, this.top * .6); px(x, '#fff', a, b, 1, 1); px(x, '#b9b0e0', a - 1, b, 3, 1); px(x, '#b9b0e0', a, b - 1, 1, 3); }
    const fall = (t % 9000) / 700;
    if (fall < 1) for (let i = 0; i < 12; i++) px(x, i < 3 ? '#fff' : '#8f7de0', w * .62 - fall * 90 + i * 2, 12 + fall * 45 - i, 2, 1);
    // Something large flies in front of the moon.
    const pass = ((t + 9000) % 24000) / 6500;
    if (pass < 1) {
      const [mx, my, mr] = this.moon, a = mx + 62 - pass * 124, img = sprite('shape', { shade: '#160B3A' }), flap = Math.floor(t / 190) % 2;
      x.save(); x.globalAlpha = Math.min(1, pass * 6, (1 - pass) * 6);
      x.drawImage(img, (a - 11) | 0, (my - 8 + Math.sin(t / 400) * 3) | 0, 22, flap ? 20 : 17); x.restore();
    }
    // Smoke.
    for (let i = 0; i < 4; i++) { const k = ((t / 2600 + i / 4) % 1), s = 2 + k * 5; x.globalAlpha = (1 - k) * .5; px(x, '#cfc4f5', this.smoke[0] + Math.sin(k * 6 + i) * 3 + k * 8, this.smoke[1] - k * 26, s, s); }
    x.globalAlpha = 1;
    // Water.
    const [wc, wr, wW, wH] = this.water, wx = wc * TILE, wy = this.top + wr * TILE;
    px(x, '#174350', wx - 2, wy, wW * TILE + 4, wH * TILE); px(x, '#174350', wx, wy - 2, wW * TILE, wH * TILE + 4);
    px(x, '#3149b8', wx, wy + 1, wW * TILE, wH * TILE - 2); px(x, '#24378f', wx, wy + 1, wW * TILE, 4);
    for (let i = 0; i < wW * wH * 2; i++) { const a = (i * 29 + Math.floor(t / 260)) % (wW * TILE - 10), b = 7 + ((i * 17) % (wH * TILE - 11)); px(x, i % 3 ? '#5f7cf0' : '#a9c4ff', wx + a, wy + b, 5 + (i % 3) * 2, 1); }
    // Everything standing, from back to front.
    const list = [...this.things];
    for (const p of this.pets) {
      const seen = this.near(26) === p;
      list.push({ y: p.y + 12, draw: () => {
        if (!seen) p.x = p.hx + Math.sin(t / 2100 + p.phase) * 11;
        const img = sprite(p.name), hop = Math.abs(Math.sin(t / 260 + p.phase)) * (p.name === 'lumeo' ? 5 : 2);
        x.drawImage(img, p.x | 0, (p.y - hop) | 0);
        if (seen) { px(x, '#160B3A', p.x + 5, p.y - 14, 6, 11); px(x, '#fff', p.x + 6, p.y - 13, 4, 9); px(x, '#e8596a', p.x + 7, p.y - 12, 2, 4); px(x, '#e8596a', p.x + 7, p.y - 7, 2, 2); }
      } });
    }
    const d = this.trail[0];
    list.push({ y: d[1] + 12, draw: () => drawDrake(x, d[0], d[1] + 4, h.moving ? t : t / 2, d[0] > h.x) });
    list.push({ y: h.y + 14, draw: () => drawHero(x, h.x, h.y - 2, h.dir, h.moving, t) });
    const walkers = [[h.x + 6, h.y + 12], [d[0] + 6, d[1] + 12]];
    for (const [c, r] of this.grass) {
      const a = c * TILE, b = this.top + r * TILE;
      const hit = walkers.some(([u, v]) => u > a - 2 && u < a + 18 && v > b - 2 && v < b + 18);
      list.push({ y: b + 15.5, draw: () => drawGrass(x, a, b, hit ? Math.sin(t / 60) : Math.sin(t / 700 + c * .8 + r)) });
    }
    list.sort((a, b) => a.y - b.y).forEach((o) => o.draw(x));
    // Light.
    x.globalCompositeOperation = 'lighter';
    for (const o of this.things) if (o.lamp) for (const [s, a] of [[26, .05], [17, .07], [9, .1]]) { x.fillStyle = `rgba(255,214,120,${a + Math.sin(t / 300) * .008})`; x.beginPath(); x.arc(o.lamp[0], o.lamp[1] + 5, s, 0, 7); x.fill(); }
    for (const [a, b, p] of this.flies) { const k = Math.sin(t / 700 + p); if (k > -.2) { const u = a + Math.sin(t / 1500 + p) * 12, v = b + Math.cos(t / 1300 + p) * 7; x.globalAlpha = .5 + k / 2; px(x, '#7CFFC4', u, v); px(x, 'rgba(124,255,196,.25)', u - 1, v - 1, 3, 3); } }
    x.globalAlpha = 1; x.globalCompositeOperation = 'source-over';
  }
}

/* ---------- small scenes ---------- */

/** A tiny game on a screen: the hero crosses a meadow. k goes from 0 to 1. */
function miniGame(x, a, b, w, h, k, t, moving) {
  x.save(); x.beginPath(); x.rect(a, b, w, h); x.clip();
  px(x, '#1b1145', a, b, w, h * .45); px(x, '#432893', a, b + h * .3, w, h * .2); px(x, '#cf82ad', a, b + h * .42, w, 3);
  px(x, '#1c4f5c', a, b + h * .45, w, h); px(x, '#7566ad', a, b + h * .66, w, 13);
  const s = k * 90;
  for (let i = 0; i < 12; i++) drawTree(x, a + i * 17 - (s % 17) - 4, b + h * .45 - 17);
  for (let i = 0; i < 14; i++) drawGrass(x, a + i * 16 - (s % 16) - 2, b + h * .66 + 15, Math.sin(t / 400 + i));
  drawDrake(x, a + w * .42 - 17, b + h * .66 - 3, t); drawHero(x, a + w * .42, b + h * .66 - 8, 'right', moving, t);
  x.restore();
}

const SCENES = {
  // 1. The game and, if there is one, its patch.
  files(x, w, h, t) {
    const k = ((t + 800) % 4200) / 4200;
    px(x, '#33266E', 18, 60, 84, 30); px(x, '#5B3FD9', 18, 56, 34, 8); px(x, '#5B3FD9', 18, 62, 84, 28);
    const file = (u, start, color, mark) => {
      const p = Math.min(1, Math.max(0, (k - start) * 4)), y = -34 + p * p * 74;
      if (p >= 1) return;
      px(x, '#160B3A', u, y, 26, 32); px(x, '#f3efff', u + 1, y + 1, 24, 30); px(x, '#cfc4f5', u + 18, y + 1, 7, 7); px(x, color, u + 1, y + 20, 24, 8); mark(u, y);
    };
    file(28, .05, '#7A62F0', (u, y) => { for (let i = 0; i < 5; i++) px(x, '#160B3A', u + 11 + (i % 2) * 2, y + 3 + i * 3, 2, 2); });
    file(64, .35, '#ff8fa3', (u, y) => { px(x, '#ffb98f', u + 5, y + 8, 14, 6); px(x, '#fff3e2', u + 9, y + 9, 6, 4); });
    px(x, '#7A62F0', 14, 68, 92, 24); px(x, '#a897ff', 14, 68, 92, 2); px(x, '#5B3FD9', 14, 88, 92, 4);
    if (k > .72) { px(x, '#7CFFC4', 50, 80, 4, 4); px(x, '#7CFFC4', 54, 83, 4, 4); px(x, '#7CFFC4', 58, 79, 4, 4); px(x, '#7CFFC4', 62, 75, 4, 4); }
  },
  // 2. Retrodex does the rest.
  machine(x, w, h, t) {
    const k = ((t + 1700) % 4200) / 4200, busy = k > .15 && k < .8, s = busy ? Math.round(Math.sin(t / 30)) : 0;
    px(x, '#160B3A', 22 + s, 22, 76, 56); px(x, '#5B3FD9', 24 + s, 24, 72, 52); px(x, '#7A62F0', 24 + s, 24, 72, 5); px(x, '#432893', 24 + s, 70, 72, 6);
    px(x, '#160B3A', 32 + s, 34, 56, 20); px(x, '#0F0A24', 33 + s, 35, 54, 18);
    if (busy || k >= .8) px(x, '#7CFFC4', 36 + s, 41, Math.min(48, (k - .15) / .65 * 48) | 0, 6);
    for (let i = 0; i < 3; i++) px(x, busy && Math.floor(t / 160) % 3 === i ? '#ffe08a' : '#33266E', 34 + s + i * 9, 60, 5, 5);
    px(x, '#160B3A', 62 + s, 60, 26, 5);
    if (busy) for (let i = 0; i < 3; i++) { const q = (t / 900 + i / 3) % 1; x.globalAlpha = 1 - q; px(x, '#cfc4f5', 34 + i * 24 + q * 5, 18 - q * 16, 3 + q * 4, 3 + q * 4); x.globalAlpha = 1; }
    if (k >= .8) { const y = 58 + Math.min(1, (k - .8) * 9) * 22; px(x, '#160B3A', 60, y, 30, 24); px(x, '#a897ff', 61, y + 1, 28, 22); px(x, '#7CFFC4', 65, y + 6, 20, 12); x.drawImage(sprite('shape', { shade: '#160B3A' }), 70, y + 7, 10, 10); }
  },
  // 3. Play.
  play(x, w, h, t) {
    px(x, '#160B3A', 6, 14, 108, 66); px(x, '#a897ff', 7, 15, 106, 64); px(x, '#7A62F0', 7, 19, 106, 60); px(x, '#160B3A', 28, 20, 64, 54);
    miniGame(x, 30, 22, 60, 50, t / 5000, t, true);
    const o = '#160B3A';
    px(x, o, 11, 42, 13, 5); px(x, o, 15, 38, 5, 13);
    const a = Math.floor(t / 500) % 2;
    px(x, a ? '#7CFFC4' : o, 102, 38, 6, 6); px(x, a ? o : '#ffe08a', 96, 47, 6, 6);
  },
  // The save travels from the phone to the computer.
  cloud(x, w, h, t) {
    const T = 11000, u = t % T, way = u < 4000 ? 0 : u < 6200 ? 1 : 2;

    // Phone.
    px(x, '#160B3A', 8, 62, 84, 50); px(x, '#a897ff', 9, 63, 82, 48); px(x, '#160B3A', 14, 65, 72, 44);
    if (way === 0) miniGame(x, 16, 67, 68, 40, u / 5000, t, true); else { px(x, '#1B1340', 16, 67, 68, 40); px(x, '#5B3FD9', 46, 84, 8, 8); }
    // Computer.
    px(x, '#160B3A', 158, 40, 118, 76); px(x, '#a897ff', 159, 41, 116, 74); px(x, '#160B3A', 163, 45, 108, 66);
    if (way === 2) miniGame(x, 165, 47, 104, 62, (4000 / 5000) + (u - 6200) / 5000, t, true); else { px(x, '#1B1340', 165, 47, 104, 62); px(x, '#5B3FD9', 213, 74, 8, 8); }
    px(x, '#160B3A', 146, 115, 142, 9); px(x, '#c4b6ff', 147, 116, 140, 5); px(x, '#7A62F0', 147, 121, 140, 2); px(x, '#7A62F0', 205, 116, 24, 2);
    // Cloud.
    const y = 14 + Math.round(Math.sin(t / 700) * 2);
    for (const [a, b, c, d] of [[100, 14, 58, 14], [108, 6, 22, 12], [124, 0, 24, 16]]) px(x, '#160B3A', a - 1, y + b - 1, c + 2, d + 2);
    for (const [a, b, c, d] of [[100, 14, 58, 14], [108, 6, 22, 12], [124, 0, 24, 16]]) px(x, '#f3efff', a, y + b, c, d);
    px(x, '#cfc4f5', 100, y + 24, 58, 4); px(x, way === 1 ? '#7CFFC4' : '#a897ff', 126, y + 13, 6, 6);
    // The save.
    if (way === 1) {
      const q = (u - 4000) / 2200, up = q < .5, m = up ? q * 2 : q * 2 - 1;
      const a = up ? 50 + m * 76 : 126 + m * 88, b = up ? 60 - m * 34 : 26 + m * 24;
      for (let i = 1; i < 5; i++) { x.globalAlpha = .5 - i * .1; px(x, '#7CFFC4', a - i * 5, b + (up ? i * 2 : -i), 3, 3); } x.globalAlpha = 1;
      px(x, '#160B3A', a - 1, b - 1, 12, 12); px(x, '#7CFFC4', a, b, 10, 10); px(x, '#3FB98A', a + 2, b, 6, 4); px(x, '#fff', a + 2, b + 6, 6, 4);
    }

  },
  // Camp at night, above the footer.
  camp(x, w, h, t, state) {
    if (!state.bg || state.w !== w) {
      state.w = w; state.bg = document.createElement('canvas'); state.bg.width = w; state.bg.height = h;
      const y = state.bg.getContext('2d'), r = seeded(3);
      for (let i = 0; i < w / 5; i++) px(y, ['#fff', '#8279AD', '#7CFFC4'][i % 3], r() * w, r() * h * .5);
      paintRidge(y, w, h - 34, 34, '#1b1145', '#25165c', 17, 40);
      for (let u = -5; u < w; u += 12) drawTree(y, u, h - 55 + ((u * 5) % 6), 1);
      px(y, '#123644', 0, h - 32, w, 32);
      for (let i = 0; i < w / 2; i++) px(y, r() > .5 ? '#1c4f5c' : '#0f2c38', r() * w, h - 31 + r() * 30, 2, 1);
      for (let u = 4; u < w; u += 44) if (Math.abs(u - w / 2) > 56) drawTree(y, u + ((u * 3) % 13), h - 42 + ((u * 7) % 9));
    }
    x.clearRect(0, 0, w, h); x.drawImage(state.bg, 0, 0);
    const c = w >> 1, f = h - 26;
    x.globalCompositeOperation = 'lighter';
    for (const [s, a] of [[54, .05], [38, .06], [22, .08]]) { x.fillStyle = `rgba(255,150,80,${a + Math.sin(t / 130) * .012})`; x.beginPath(); x.ellipse(c, f + 8, s, s * .5, 0, 0, 7); x.fill(); }
    x.globalCompositeOperation = 'source-over';
    drawFire(x, c - 8, f - 4, t);
    drawHero(x, c - 34, f - 8, 'right', false, t);
    x.drawImage(sprite('drakeSleep', { flip: true }), c + 18, f - 1 + (Math.sin(t / 900) > 0 ? 0 : 1));
    for (let i = 0; i < 2; i++) { const q = (t / 3200 + i / 2) % 1; x.globalAlpha = 1 - q; const a = c + 34 + q * 9, b = f - 6 - q * 18; px(x, '#c4b6ff', a, b, 4, 1); px(x, '#c4b6ff', a + 2, b + 1, 1, 1); px(x, '#c4b6ff', a + 1, b + 2, 1, 1); px(x, '#c4b6ff', a, b + 3, 4, 1); }
    for (let i = 0; i < 6; i++) { const q = (t / 1700 + i / 6) % 1; x.globalAlpha = 1 - q; px(x, i % 2 ? '#ffe08a' : '#ff9a4c', c + Math.sin(i * 9 + q * 4) * 9, f - 4 - q * 34); }
    x.globalAlpha = 1;
  },
  // The road that goes nowhere.
  lost(x, w, h, t, state) {
    if (!state.bg) { state.bg = document.createElement('canvas'); state.bg.width = w; state.bg.height = h; const y = state.bg.getContext('2d'); paintSky(y, w, h - 40, 21); px(y, '#1c4f5c', 0, h - 40, w, 40); for (let u = -6; u < w; u += 12) drawTree(y, u, h - 60 + ((u * 7) % 5), u % 24 ? 0 : 1); px(y, '#7566ad', 0, h - 22, w * .62, 14); drawSign(y, w * .62, h - 32); }
    x.drawImage(state.bg, 0, 0);
    for (let i = 0; i < 16; i++) px(x, ['#ff5fa8', '#22e6ff', '#160B3A'][(i + Math.floor(t / 160)) % 3], w * .72 + ((i * 23) % (w * .28)), h - 38 + ((i * 11) % 34), 9, 3);
    drawHero(x, w * .5, h - 32, Math.floor(t / 1600) % 2 ? 'left' : 'right', false, t); drawDrake(x, w * .5 - 17, h - 26, t / 2);
  },
};

export function mountScene(canvas) {
  const name = canvas.dataset.scene, state = {}, x = canvas.getContext('2d');
  if (name === 'camp') {
    const fit = () => { const b = canvas.getBoundingClientRect(), s = b.width < 700 ? 2 : 3; canvas.width = Math.ceil(b.width / s); canvas.height = Math.ceil(b.height / s); };
    fit();
    const ro = new ResizeObserver(() => { const s = canvas.getBoundingClientRect().width < 700 ? 2 : 3; if (Math.ceil(canvas.getBoundingClientRect().width / s) !== canvas.width) { fit(); SCENES.camp(x, canvas.width, canvas.height, 4000, state); } });
    ro.observe(canvas);
    const stop = animate(canvas, (t) => SCENES.camp(x, canvas.width, canvas.height, t, state));
    return () => { stop(); ro.disconnect(); };
  }
  return animate(canvas, (t) => { if (name !== 'lost') x.clearRect(0, 0, canvas.width, canvas.height); SCENES[name](x, canvas.width, canvas.height, t, state); });
}
