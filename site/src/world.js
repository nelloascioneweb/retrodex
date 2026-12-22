// What the pixel-art scenes share: the clock, the sky, trees, houses, the hero. And the small scenes themselves.
import { sprite } from './sprites.js';

export const calm = matchMedia('(prefers-reduced-motion: reduce)');

export function seeded(seed) {
  let s = seed;
  return () => ((s = (s * 16807) % 2147483647) / 2147483647);
}
export const px = (x, color, a, b, w = 1, h = 1) => { x.fillStyle = color; x.fillRect(a | 0, b | 0, w, h); };

const loops = new Set();
/** Runs draw(time, step) at 30 frames a second, only while the canvas is on screen. */
export function animate(canvas, draw) {
  const job = { canvas, draw, seen: false, last: 0 };
  job.watch = new IntersectionObserver((entries) => { job.seen = entries[entries.length - 1].isIntersecting; });
  job.watch.observe(canvas);
  loops.add(job);
  draw(calm.matches ? 4000 : 0, 0);
  const stop = () => { job.watch.disconnect(); loops.delete(job); };
  /** For something the visitor asked for: it moves even when they prefer less motion. */
  stop.always = () => { job.always = true; };
  return stop;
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

export function drawTree(x, a, b, tone = 0) {
  const c = [['#0f2c44', '#17475a', '#226970', '#3a9484'], ['#1a1450', '#2a2272', '#3d3498', '#5a4fc0']][tone];
  px(x, '#160B3A', a + 6, b + 19, 4, 5); px(x, '#5a3f66', a + 7, b + 19, 2, 4);
  [[5, 0, 6], [3, 2, 10], [2, 4, 12], [1, 7, 14], [0, 10, 16], [0, 15, 16], [2, 18, 12]].forEach(([i, j, w]) => px(x, c[0], a + i, b + j, w, 4));
  [[5, 2, 5], [4, 4, 8], [2, 8, 11], [2, 11, 12], [3, 15, 9]].forEach(([i, j, w]) => px(x, c[1], a + i, b + j, w, 3));
  [[6, 2, 3], [4, 5, 5], [3, 9, 6], [3, 13, 4]].forEach(([i, j, w]) => px(x, c[2], a + i, b + j, w, 2));
  [[6, 2, 2], [5, 5, 2], [3, 9, 2]].forEach(([i, j, w]) => px(x, c[3], a + i, b + j, w, 1));
}

export function drawHouse(x, a, b, roof = ['#b3394f', '#ff8f7e', '#e8596a']) {
  const o = '#160B3A';
  px(x, o, a + 3, b + 24, 58, 32); px(x, '#cfc4f5', a + 4, b + 24, 56, 31);
  px(x, '#a598dc', a + 4, b + 24, 56, 4); px(x, '#a598dc', a + 4, b + 50, 56, 5);
  for (let i = 0; i < 24; i += 2) { px(x, o, a + 10 - i * 0.45, b + i, 44 + i * 0.9, 2); }
  for (let i = 1; i < 23; i += 1) px(x, i % 5 === 0 ? roof[0] : i < 6 ? roof[1] : roof[2], a + 11 - i * 0.45, b + i, 42 + i * 0.9, 1);
  px(x, o, a, b + 23, 64, 3); px(x, roof[1], a + 1, b + 23, 62, 1);
  px(x, o, a + 44, b - 6, 9, 12); px(x, '#a598dc', a + 45, b - 5, 7, 10); px(x, '#cfc4f5', a + 45, b - 5, 3, 10);
  px(x, o, a + 26, b + 36, 14, 20); px(x, '#6b3f7a', a + 27, b + 37, 12, 18); px(x, '#8a559b', a + 28, b + 38, 5, 16); px(x, '#ffe08a', a + 36, b + 46, 2, 2);
  for (const i of [9, 45]) { px(x, o, a + i, b + 33, 12, 12); px(x, '#ffe08a', a + i + 1, b + 34, 10, 10); px(x, '#fff6cf', a + i + 1, b + 34, 4, 4); px(x, o, a + i + 6, b + 34, 1, 10); px(x, o, a + i + 1, b + 39, 10, 1); }
}

export function drawLamp(x, a, b) {
  px(x, '#160B3A', a + 6, b + 4, 4, 20); px(x, '#8279AD', a + 7, b + 6, 2, 17);
  px(x, '#160B3A', a + 4, b - 3, 8, 9); px(x, '#ffe08a', a + 5, b - 1, 6, 6); px(x, '#fffbe6', a + 6, b, 2, 3); px(x, '#5B3FD9', a + 4, b - 4, 8, 2);
}

export function drawSign(x, a, b) {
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

export function drawGrass(x, a, b, sway) {
  for (let i = 0; i < 4; i++) for (let j = 0; j < 2; j++) {
    const u = a + i * 4 + (j ? 1 : 0), v = b + 2 + j * 7, s = sway;
    px(x, '#145a57', u, v + 3, 3, 5); px(x, '#2b9c80', u + (s > 0 ? 1 : 0), v + 1, 1, 6);
    px(x, '#7CFFC4', u + (s > 0 ? 2 : 0), v, 1, 2); px(x, '#3fb98a', u + 2, v + 2, 1, 4);
  }
}

/** A walking character. Legs alternate, the body bobs by one pixel. */
export function drawHero(x, a, b, dir, moving, t) {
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

export function drawDrake(x, a, b, t, flip, swap) {
  const hop = Math.abs(Math.sin(t / 190)) * 2;
  px(x, 'rgba(10,5,35,.35)', a + 2, b + 11, 10, 2);
  x.drawImage(sprite('drake', { flip, swap }), a | 0, (b - hop) | 0);
}

/* ---------- sky ---------- */

const SKY = ['#0F0A24', '#140d33', '#1b1145', '#25165c', '#321d78', '#432893', '#5a37a8', '#7a4ab0', '#a363b2', '#cf82ad'];

export function paintSky(x, w, h, seed = 7) {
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

export function paintMoon(x, cx, cy, r) {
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

export function paintRidge(x, w, base, height, color, edge, seed, step) {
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
