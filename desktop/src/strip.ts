import { contextBridge, ipcRenderer } from 'electron';

/**
 * The subtitles' window over a game (subtitles.ts). Its page is the translator
 * of the phones (assets/subs/index.html), which calls "Android": here this file
 * answers, and draws the strip as Subtitles.java does.
 */
/** Place: over the box, at the top, where the player dragged it (height), off. */
export type Look = { place: number; size: number; ground: number; colour: number; height: number };
type Shown = { box: [number, number]; asks: boolean; fight: boolean };

const SIZES = [0.043, 0.053, 0.066];
const GROUNDS = [0, 0.45, 0.68, 0.9];
const COLOURS = ['#fff', '#ffe04a', '#8fe3ff'];

const strip = document.createElement('div');
strip.style.cssText =
  'position:fixed;left:0;top:0;box-sizing:border-box;color:#fff;text-align:center;white-space:pre-wrap;visibility:hidden;font-family:"Segoe UI",-apple-system,sans-serif;font-weight:600;line-height:1.28;text-shadow:0 1px 3px rgba(0,0,0,.8),0 0 2px rgba(0,0,0,.8)';
const ready = new Promise<void>((done) => document.addEventListener('DOMContentLoaded', () => done()));
void ready.then(() => {
  document.documentElement.style.cssText = 'overflow:hidden;background:transparent';
  document.body.append(strip);
});

let look: Look = { place: 0, size: 1, ground: 2, colour: 0, height: 0.45 };
let shape = 0.75;
let now: Shown = { box: [-1, -1], asks: false, fight: false };
let id = 0;
let note: ReturnType<typeof setTimeout> | undefined;

/** Where the game's picture is in its window: in the middle, with its own shape. */
function picture() {
  const w = Math.min(innerWidth, innerHeight / shape);
  return { x: (innerWidth - w) / 2, y: (innerHeight - w * shape) / 2, w, h: w * shape };
}

function put() {
  const p = picture();
  const [top, bottom] = now.box[0] < 0 ? [720, 1000] : now.box;
  // In a battle the health of ours is over the box at the right, the foe's high at the left.
  const beside = now.fight && top > 250;
  const px = p.h * SIZES[look.size];
  strip.style.fontSize = px + 'px';
  strip.style.padding = `${px * 0.2}px ${px * 0.7}px ${px * 0.28}px`;
  strip.style.borderRadius = px * 0.4 + 'px';
  strip.style.background = `rgba(0,0,0,${GROUNDS[look.ground]})`;
  strip.style.color = COLOURS[look.colour];
  strip.style.maxWidth = p.w * (beside ? 0.52 : 0.97) + 'px';
  const { width, height } = strip.getBoundingClientRect();
  const gap = p.h * 0.012;
  let y: number;
  // Where the player dragged it, never over the game's own box.
  if (look.place === 2 && top > 250 && (!now.asks || now.fight)) y = p.y + gap + Math.max(0, (p.h * top) / 1000 - 2 * gap - height) * look.height;
  // The list of answers stands over the box: not on top of it.
  else if ((look.place === 1 || (now.asks && !now.fight)) && top > 250) y = p.y + gap;
  else if (top > 250) y = p.y + (p.h * top) / 1000 - gap - height;
  // A box at the top, its list under it: at the foot of the picture.
  else if (now.asks) y = p.y + p.h - gap - height;
  else y = p.y + (p.h * bottom) / 1000 + gap;
  y = Math.max(p.y, Math.min(y, p.y + p.h - height));
  const free = p.w - width;
  const x = p.x + (!beside ? free / 2 : look.place === 1 ? free - p.w * 0.015 : p.w * 0.015);
  strip.style.transform = `translate(${Math.round(x)}px,${Math.round(y)}px)`;
}

function write(text: string, answers: string[] = [], chosen = 0) {
  strip.replaceChildren(text);
  answers.forEach((a, i) => {
    if (i || text) strip.append(i && text ? '   ' : '\n');
    const one = document.createElement('span');
    one.textContent = (i === chosen ? '▸\u00a0' : '') + a.replaceAll(' ', '\u00a0');
    if (i === chosen) one.style.color = '#FFD23E';
    strip.append(one);
  });
  put();
  strip.style.visibility = 'visible';
}
const hide = () => (strip.style.visibility = 'hidden');

contextBridge.exposeInMainWorld('Android', {
  ready: (ms: number) => ipcRenderer.send('subtitles', 'ready', ms),
  failed: (why: string) => ipcRenderer.send('subtitles', 'failed', why),
  show: (of: number, text: string, choices: string, chosen: number, ms: number) => {
    ipcRenderer.send('subtitles', 'shown', ms);
    if (of !== id) return;
    clearTimeout(note);
    if (!text && !choices) hide();
    else write(text, choices ? choices.split('\x1f') : [], chosen);
  },
});

ipcRenderer.on('look', (_e, value: Look) => {
  look = value;
  put();
});
ipcRenderer.on('shape', (_e, value: number) => {
  shape = value;
  put();
});
/** What the game shows now, before its translation: the strip leaves the place of a list at once. */
ipcRenderer.on('now', (_e, of: number, shown: Shown | null) => {
  id = of;
  clearTimeout(note);
  if (!shown) return void hide();
  now = shown;
  if (strip.style.visibility === 'visible') put();
});
/** Words of the app, not of the game: what the key has just changed. */
ipcRenderer.on('note', (_e, text: string, ms: number) => {
  void ready.then(() => {
    clearTimeout(note);
    write(text);
    note = setTimeout(hide, ms);
  });
});
addEventListener('resize', put);
