/** The on-screen buttons and the menu of a game, for pad.mjs and screens.mjs. */
import { readFileSync } from 'node:fs';
import { APP, screen, sh, shot, tap, wait } from './phone.mjs';

const FILES = `/data/data/${APP}/files`;
export const words = Object.fromEntries(
  [...readFileSync(new URL('../../modules/retrodex-engine/android/src/main/res/values/strings.xml', import.meta.url), 'utf8')
    .matchAll(/<string name="((?:pad|emu)_\w+)">(.*)<\/string>/g)].map(([, k, v]) => [k, v.replace(/\\'/g, "'")]),
);

export const check = (ok, what) => {
  if (!ok) throw new Error(what);
  console.log('ok:', what);
};
export const near = (a, b, by = 4) => Math.abs(a - b) <= by;

/** Every on-screen button: its name (or place in the list) and box, from Android's list of views. */
export function buttons(order) {
  const out = {};
  const parents = [];
  let i = 0;
  for (const line of sh('dumpsys activity top').split('\n')) {
    const m = /^( +)([\w.$]+)\{\w+ (\S+) \S+ (-?\d+),(-?\d+)-(-?\d+),(-?\d+)(?: #\w+ app:id\/(\w+))?/.exec(line);
    if (!m) continue;
    const depth = m[1].length;
    while (parents.length && parents.at(-1).depth >= depth) parents.pop();
    const up = parents.at(-1) ?? { x: 0, y: 0 };
    const [l, t, r, b] = m.slice(4, 8).map(Number);
    parents.push({ depth, x: up.x + l, y: up.y + t });
    if (!/gamepad\.Gamepad(Button|DPad)$/.test(m[2])) continue;
    // The speed button of RPG Maker games is there but hidden in a game without one.
    if (m[8] && m[3][0] !== 'V') continue;
    const name = m[8] ? m[8].replace('button_', '').replace('dpad', '+') : order[i++];
    out[name] = { x: up.x + (l + r) / 2, y: up.y + (t + b) / 2, w: r - l, h: b - t };
  }
  return out;
}
/** The buttons once they stand still: right after a turn or a new start they move. */
export async function settled(order, count) {
  for (let before = '', i = 0; i < 40; i++, await wait(1000)) {
    const now = buttons(order);
    const text = JSON.stringify(now);
    if (Object.keys(now).length === count && text === before) return now;
    before = text;
  }
  throw new Error(`Buttons: ${JSON.stringify(buttons(order))}`);
}
export const drag = async (from, to) => {
  sh(`input motionevent DOWN ${from.map(Math.round).join(' ')}`);
  for (let i = 1; i <= 6; i++) sh(`input motionevent MOVE ${from.map((v, k) => Math.round(v + ((to[k] - v) * i) / 6)).join(' ')}`);
  return async (picture) => {
    if (picture) shot(picture);
    sh(`input motionevent UP ${to.map(Math.round).join(' ')}`);
    await wait(700);
  };
};
export const back = async () => {
  sh('input keyevent BACK');
  await wait(1200);
};
export const saved = (kind) => sh(`cat ${FILES}/pad/${kind}.txt 2>/dev/null || true`).trim();
export const isOpen = () => screen().some(([t]) => t === words.pad_save);

/** The menu of the game, down to this entry. */
export async function menu(entry, rpg = false) {
  for (let i = 0; i < 3; i++) {
    await back();
    for (let j = 0; j < 4; j++) {
      const seen = screen().find(([t]) => t.toLowerCase() === entry.toLowerCase());
      const [w, h] = size();
      // Only a strip of it at the lower edge: a touch there is lost, so the menu goes on (31/12).
      if (seen && (seen[2] < h * 0.92 || j === 3)) return tap(entry);
      // The menus scroll: the left one of RPG Maker games, or the window of the others.
      const x = rpg ? w * 0.12 : w / 2;
      sh(`input swipe ${Math.round(x)} ${Math.round(h * 0.7)} ${Math.round(x)} ${Math.round(h * 0.35)} 400`);
      await wait(700);
    }
    await back();
  }
  throw new Error(`Not in the menu: ${entry}`);
}
export function size() {
  const m = /cur=(\d+)x(\d+)/.exec(sh('dumpsys window displays'));
  return [Number(m[1]), Number(m[2])];
}
