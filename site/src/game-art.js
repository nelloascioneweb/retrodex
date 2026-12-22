// Everything that stands in the little game, painted pixel by pixel.
import { px } from './world.js';
import { sprite } from './sprites.js';

const INK = '#160B3A';

export function palm(x, a, b, t = 0) {
  const s = Math.sin(t / 900 + a) > 0 ? 1 : 0;
  for (let i = 0; i < 7; i++) { const u = a + 5 + Math.round(Math.sin(i / 3) * 2); px(x, INK, u, b + 3 + i * 3, 6, 4); px(x, i % 2 ? '#a86f5a' : '#c98a63', u + 1, b + 3 + i * 3, 4, 3); }
  // Fronds: arcs that fall to both sides, dark first and light on top.
  for (const [grow, dark, light] of [[1, INK, INK], [0, '#1f7a6c', '#3fb98a']]) for (const [reach, fall, rise] of [[13, 9, 1], [12, 3, 5], [7, 10, 2], [6, -1, 7]]) for (const side of [-1, 1]) for (let i = 0; i <= reach; i++) {
    const k = i / reach, u = a + 8 + side * i + s * Math.round(k), v = b + 3 - Math.sin(k * 3.1) * rise + k * k * fall, thick = k > .85 ? 2 : 3;
    px(x, k < .6 ? light : dark, u - grow, v - grow, 1 + grow * 2, thick + grow * 2);
  }
  for (let i = 0; i < 9; i += 2) { px(x, '#7CFFC4', a + 8 + i + s, b + 2 - Math.sin(i / 4) * 3, 1, 1); px(x, '#7CFFC4', a + 7 - i + s, b + 2 - Math.sin(i / 4) * 3, 1, 1); }
  px(x, INK, a + 4, b + 4, 5, 5); px(x, '#ff8a4c', a + 5, b + 5, 3, 3); px(x, '#ffb98f', a + 5, b + 5);
}

export function pine(x, a, b) {
  px(x, INK, a + 6, b + 19, 4, 5); px(x, '#5a3f66', a + 7, b + 19, 2, 4);
  [[6, -2, 4], [4, 1, 8], [2, 5, 12], [4, 8, 8], [1, 12, 14], [0, 16, 16]].forEach(([i, j, w]) => { px(x, INK, a + i - 1, b + j - 1, w + 2, 6); px(x, '#2a5f7d', a + i, b + j, w, 4); px(x, '#eaf4ff', a + i, b + j, w, 2); px(x, '#b9d2f5', a + i + 1, b + j + 2, w - 3, 1); });
}

export function rock(x, a, b, snowy) {
  px(x, INK, a + 2, b + 3, 12, 12); px(x, INK, a + 1, b + 6, 14, 8);
  px(x, '#6f689c', a + 3, b + 4, 10, 10); px(x, '#6f689c', a + 2, b + 7, 12, 6); px(x, '#4d4678', a + 2, b + 11, 12, 3); px(x, snowy ? '#eaf4ff' : '#9d97c9', a + 4, b + 4, 7, snowy ? 4 : 2); px(x, '#4d4678', a + 9, b + 8, 3, 1);
}

export function column(x, a, b, short) {
  const h = short ? 12 : 26, y = b + 14 - h;
  px(x, INK, a + 1, b + 11, 14, 5); px(x, '#8c84bd', a + 2, b + 12, 12, 3);
  px(x, INK, a + 3, y, 10, h); px(x, '#b6aee0', a + 4, y, 8, h - 2); px(x, '#8c84bd', a + 9, y, 3, h - 2); px(x, '#d9d3f5', a + 5, y, 1, h - 2);
  if (short) { px(x, INK, a + 4, y - 1, 4, 1); px(x, INK, a + 9, y - 2, 3, 2); } else { px(x, INK, a + 1, y - 4, 14, 5); px(x, '#cfc8f0', a + 2, y - 3, 12, 3); }
  px(x, '#3fb98a', a + 4, b + 6, 2, 5); px(x, '#3fb98a', a + 6, b + 9, 2, 3);
}

/** A piece of cliff; the lowest one shows its face. */
export function cliff(x, a, b, { face, top, snowy, seed }) {
  px(x, '#3a3470', a, b, 16, 16);
  px(x, '#4b4488', a + (seed * 5) % 9, b + 3, 6, 2); px(x, '#2b2559', a + (seed * 3) % 10, b + 9, 5, 2);
  if (face) { px(x, '#5d559c', a, b, 16, 13); px(x, '#4b4488', a, b + 6, 16, 7); for (let i = 0; i < 16; i += 4) px(x, '#38316c', a + i + (seed % 3), b + 2 + ((i * seed) % 5), 1, 9); px(x, INK, a, b + 13, 16, 3); }
  if (top) { const j = (seed * 7) % 6; px(x, '#3a3470', a, b - 6 - j, 16, 8 + j); px(x, snowy ? '#eaf4ff' : '#7a72ba', a, b - 7 - j, 16, snowy ? 5 : 2); if (snowy) px(x, '#b9d2f5', a + 3, b - 2 - j, 6, 2); }
}

export function fence(x, a, b, sides) {
  px(x, INK, a + 5, b + 1, 6, 14); px(x, '#e0c08e', a + 6, b + 2, 4, 12); px(x, '#c69a63', a + 8, b + 2, 2, 12);
  if (sides) for (const v of [5, 10]) { px(x, INK, a, b + v - 1, 16, 4); px(x, '#e0c08e', a, b + v, 16, 2); }
}

export function fountain(x, a, b, t) {
  px(x, INK, a + 3, b + 6, 58, 26); px(x, INK, a, b + 11, 64, 17);
  px(x, '#a598dc', a + 4, b + 7, 56, 24); px(x, '#a598dc', a + 1, b + 12, 62, 15); px(x, '#cfc4f5', a + 4, b + 7, 56, 3); px(x, '#7f73bd', a + 4, b + 27, 56, 4);
  px(x, INK, a + 7, b + 11, 50, 14); px(x, '#3149b8', a + 8, b + 12, 48, 12); px(x, '#24378f', a + 8, b + 12, 48, 3);
  for (let i = 0; i < 5; i++) px(x, '#7f9bff', a + 10 + ((i * 11 + Math.floor(t / 220)) % 40), b + 16 + (i % 3) * 3, 5, 1);
  px(x, INK, a + 27, b - 8, 10, 27); px(x, '#cfc4f5', a + 28, b - 7, 8, 25); px(x, '#a598dc', a + 33, b - 7, 3, 25); px(x, INK, a + 22, b - 10, 20, 5); px(x, '#cfc4f5', a + 23, b - 9, 18, 3);
  for (let i = 0; i < 14; i++) { const k = (t / 900 + i / 7) % 1, side = i % 2 ? 1 : -1; px(x, i % 3 ? '#a9c4ff' : '#fff', a + 31 + side * k * 17, b - 14 - Math.sin(k * 3.1) * 10 + k * k * 30, 2, 2); }
}

export function statue(x, a, b) {
  px(x, INK, a + 1, b + 14, 30, 18); px(x, '#8c84bd', a + 2, b + 15, 28, 16); px(x, '#cfc8f0', a + 2, b + 15, 28, 2); px(x, '#5d559c', a + 7, b + 20, 18, 7);
  for (const [u, c] of [[9, '#6fc3ff'], [14, '#7CFFC4'], [19, '#ffffff']]) px(x, c, a + u, b + 22, 3, 3);
  x.drawImage(sprite('shape', { shade: INK }), a + 5, b - 7); x.drawImage(sprite('shape', { shade: '#a39bd4' }), 0, 0, 22, 19, a + 6, b - 6, 20, 18);
  px(x, INK, a + 13, b - 1, 2, 2); px(x, INK, a + 18, b - 1, 2, 2);
}

export function chest(x, a, b, open) {
  px(x, INK, a + 1, b + 2, 14, 13); px(x, '#c98a4c', a + 2, b + 8, 12, 6); px(x, '#8c5a4a', a + 2, b + 12, 12, 2);
  if (open) { px(x, '#0f0a24', a + 2, b + 4, 12, 4); px(x, '#c98a4c', a + 2, b, 12, 3); px(x, INK, a + 1, b - 1, 14, 1); } else { px(x, '#e8a860', a + 2, b + 3, 12, 4); px(x, '#ffcf8f', a + 2, b + 3, 12, 1); px(x, INK, a + 2, b + 7, 12, 1); }
  px(x, '#ffe08a', a + 7, b + (open ? 8 : 6), 2, 4);
}

export function coin(x, a, b, t) {
  const k = Math.floor(t / 130 + a) % 6, w = [6, 4, 2, 2, 4, 6][k], y = b + 4 + (Math.sin(t / 300 + a) > 0 ? 0 : 1);
  px(x, 'rgba(10,5,35,.35)', a + 5, b + 14, 6, 1);
  px(x, INK, a + 7 - w / 2, y - 1, w + 2, 10); px(x, '#ffc94c', a + 8 - w / 2, y, w, 8); px(x, '#fff3c0', a + 8 - w / 2, y, Math.max(1, w / 3), 8);
}

export function shard(x, a, b, t) {
  const y = b + Math.sin(t / 350) * 2;
  [[6, 0, 4], [5, 2, 6], [4, 4, 8], [5, 9, 6], [6, 11, 4], [7, 13, 2]].forEach(([u, v, w]) => px(x, INK, a + u - 1, y + v - 1, w + 2, 4));
  [[6, 0, 4, 2], [5, 2, 6, 2], [4, 4, 8, 5], [5, 9, 6, 2], [6, 11, 4, 2], [7, 13, 2, 1]].forEach(([u, v, w, h]) => { px(x, '#ffe9b0', a + u, y + v, w, h); px(x, '#fffdf2', a + u, y + v, w / 2, h); });
}

export function brazier(x, a, b, t, lit, color) {
  px(x, INK, a + 3, b + 6, 10, 10); px(x, '#5d559c', a + 4, b + 8, 8, 7); px(x, INK, a + 1, b + 4, 14, 5); px(x, '#8c84bd', a + 2, b + 5, 12, 3); px(x, color, a + 6, b + 10, 4, 4);
  if (!lit) return;
  const s = [0, 1, 0, -1][Math.floor(t / 110) % 4];
  px(x, '#ff5f6a', a + 4, b - 2, 8, 7); px(x, '#ff9a4c', a + 5, b - 1, 6, 6); px(x, '#ff9a4c', a + 7 + s, b - 6, 3, 5); px(x, '#ffe08a', a + 6, b + 1, 4, 4);
}

export function altar(x, a, b, n, t) {
  px(x, INK, a, b + 12, 48, 20); px(x, '#8c84bd', a + 1, b + 13, 46, 18); px(x, '#cfc8f0', a + 1, b + 13, 46, 3); px(x, INK, a + 6, b + 4, 36, 12); px(x, '#b6aee0', a + 7, b + 5, 34, 10); px(x, '#eaf4ff', a + 7, b + 5, 34, 2);
  for (let i = 0; i < 5; i++) { px(x, INK, a + 9 + i * 6, b + 8, 5, 5); if (i < n) { px(x, '#fff3c0', a + 10 + i * 6, b + 9, 3, 3); if (Math.sin(t / 300 + i) > .5) px(x, '#fff', a + 11 + i * 6, b + 6, 1, 2); } }
}

export function snowman(x, a, b) {
  px(x, INK, a + 1, b + 4, 14, 12); px(x, INK, a + 3, b - 5, 10, 10); px(x, '#eaf4ff', a + 2, b + 5, 12, 10); px(x, '#b9d2f5', a + 2, b + 12, 12, 3); px(x, '#eaf4ff', a + 4, b - 4, 8, 8);
  px(x, INK, a + 5, b - 2, 1, 2); px(x, INK, a + 10, b - 2, 1, 2); px(x, '#ff8a4c', a + 7, b, 4, 1); px(x, '#e8596a', a + 3, b + 3, 10, 2); px(x, '#5B3FD9', a + 4, b - 8, 8, 4); px(x, INK, a + 2, b - 5, 12, 1);
}

export function stall(x, a, b) {
  px(x, INK, a, b + 2, 32, 14); px(x, '#c98a63', a + 1, b + 3, 30, 12); px(x, '#e0b088', a + 1, b + 3, 30, 3);
  px(x, '#e8596a', a + 4, b - 2, 7, 4); px(x, '#f0d9a0', a + 13, b - 1, 8, 3); px(x, '#ffc94c', a + 23, b - 3, 6, 5); px(x, INK, a + 24, b - 3, 1, 2); px(x, INK, a + 27, b - 3, 1, 2);
}

export function boat(x, a, b, t) {
  const y = b + Math.round(Math.sin(t / 800) * 1.5);
  px(x, INK, a + 2, y + 8, 28, 9); px(x, '#b3546a', a + 3, y + 9, 26, 6); px(x, '#ff8f7e', a + 1, y + 7, 30, 3); px(x, INK, a + 15, y - 14, 2, 22);
  for (let i = 0; i < 9; i++) px(x, i % 3 ? '#f3efff' : '#c4b6ff', a + 17, y - 13 + i * 2, 1 + i * 1.3, 2);
}

export function furniture(x, kind, a, b, t) {
  if (kind === 'k') { px(x, INK, a, b - 14, 32, 30); px(x, '#8c5a4a', a + 1, b - 13, 30, 28); for (let j = 0; j < 3; j++) { px(x, '#3a2145', a + 3, b - 11 + j * 9, 26, 7); for (let i = 0; i < 8; i++) px(x, ['#e8596a', '#7CFFC4', '#ffe08a', '#7A62F0'][(i * 3 + j) % 4], a + 4 + i * 3, b - 10 + j * 9 + (i % 3 === 0 ? 1 : 0), 2, i % 3 === 0 ? 5 : 6); } }
  if (kind === 'b') { px(x, INK, a + 1, b - 4, 30, 36); px(x, '#c98a63', a + 2, b - 3, 28, 6); px(x, '#f3efff', a + 3, b + 3, 26, 9); px(x, '#5B3FD9', a + 3, b + 12, 26, 18); px(x, '#7A62F0', a + 3, b + 12, 26, 3); px(x, '#7CFFC4', a + 14, b + 20, 4, 4); }
  if (kind === 'p') { px(x, INK, a + 3, b + 8, 10, 8); px(x, '#c98a63', a + 4, b + 9, 8, 6); px(x, '#1f7a6c', a + 2, b - 4, 12, 12); px(x, '#3fb98a', a + 4, b - 6, 7, 9); px(x, '#7CFFC4', a + 5, b - 5, 2, 3); }
  if (kind === 't') { px(x, INK, a, b, 32, 16); px(x, '#c98a63', a + 1, b + 1, 30, 7); px(x, '#8c5a4a', a + 1, b + 8, 30, 6); px(x, INK, a + 6, b - 13, 20, 16); px(x, '#cfc4f5', a + 7, b - 12, 18, 13); px(x, INK, a + 9, b - 10, 14, 9); px(x, Math.floor(t / 700) % 2 ? '#7CFFC4' : '#5B3FD9', a + 10, b - 9, 12, 7); px(x, INK, a + 14, b - 7, 3, 3); }
}

const HATS = {
  cap(x, a, b, d) { px(x, INK, a + 1, b - 2, 10, 5); px(x, '#e8596a', a + 2, b - 1, 8, 3); px(x, '#ff8f9c', a + 3, b - 1, 4, 1); if (d === 'right') { px(x, INK, a + 9, b + 1, 5, 3); px(x, '#fff', a + 9, b + 2, 4, 1); } else if (d === 'left') { px(x, INK, a - 2, b + 1, 5, 3); px(x, '#fff', a - 1, b + 2, 4, 1); } else if (d === 'down') { px(x, INK, a + 1, b + 2, 10, 2); px(x, '#fff', a + 2, b + 2, 8, 1); } },
  straw(x, a, b) { px(x, INK, a + 2, b - 3, 8, 5); px(x, '#f0d9a0', a + 3, b - 2, 6, 4); px(x, INK, a - 1, b + 1, 14, 3); px(x, '#f0d9a0', a, b + 2, 12, 1); px(x, '#e8596a', a + 3, b + 1, 6, 1); },
  crown(x, a, b) { px(x, INK, a + 1, b - 4, 10, 7); px(x, '#ffc94c', a + 2, b, 8, 2); for (const u of [2, 5, 8]) px(x, '#ffc94c', a + u, b - 3, 2, 4); px(x, '#e8596a', a + 5, b, 2, 1); },
};
export const hat = (x, name, a, b, dir) => HATS[name]?.(x, a | 0, b | 0, dir);

const LOOKS = {
  elder: ['elder', { q: '#5B3FD9', Q: '#432893' }],
  mina: ['folk', { j: '#ff9a5c', J: '#d9703a', q: '#ff8fa3', Q: '#d9688f' }],
  merchant: ['folk', { j: '#4a3a7a', J: '#33266E', q: '#2f8f7a', Q: '#1f6a5c' }],
  fisher: ['fisher', { q: '#3f7fe0', Q: '#2b5ab0' }],
  ranger: ['folk', { j: '#2f7a5c', J: '#1f5a44', q: '#8c5a4a', Q: '#6b3f3a' }],
  climber: ['folk', { j: '#e8596a', J: '#b3394f', q: '#f0a03c', Q: '#c07820' }],
};
export function person(x, who, a, b, t) {
  const [base, swap] = LOOKS[who], up = Math.sin(t / 520 + a) > .3 ? 1 : 0;
  px(x, 'rgba(10,5,35,.35)', a + 1, b + 15, 10, 2);
  for (const u of [2, 6]) { px(x, INK, a + u, b + 13, 4, 4); px(x, '#6b3f4a', a + u + 1, b + 13, 2, 3); }
  x.drawImage(sprite(base, { swap }), a | 0, (b - up) | 0);
}

/** An exclamation mark over whoever has something to say. */
export function mark(x, a, b, t) {
  const y = b - 13 + (Math.sin(t / 200) > 0 ? 1 : 0);
  px(x, INK, a + 3, y - 1, 6, 12); px(x, '#fff', a + 4, y, 4, 10); px(x, '#e8596a', a + 5, y + 1, 2, 5); px(x, '#e8596a', a + 5, y + 7, 2, 2);
}
