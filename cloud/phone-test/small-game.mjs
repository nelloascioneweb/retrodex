/** A small game (accents.rb) for the trials in this folder: made here, added by hand like a player, played until it saves. */
import { mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { APP, adb, go, has, screen, sh, tap, wait } from './phone.mjs';

const { scripts, zip } = await import('../../desktop/test/zip.mjs');
const root = fileURLToPath(new URL('../..', import.meta.url));
export const en = JSON.parse(readFileSync(join(root, 'src/i18n/locales/en.json'), 'utf8'));
const tmp = mkdtempSync(join(tmpdir(), 'small-game-'));
export const FILES = `/data/data/${APP}/files`;
export const PLAY = /^\W*(play|continue)\W*$/i;

/** The save in this folder of files/saves. */
export const saveOf = (folder) => sh(`cat "${FILES}/saves/${folder}/Game.rxdata" 2>/dev/null || true`).trim();
/** Goes past the page of the controls until the game writes its save. */
export async function plays(game, text, seconds = 100) {
  for (const end = Date.now() + seconds * 1000; ; await wait(4000)) {
    const now = saveOf(game);
    if (now === text) break;
    if (now.startsWith('bad')) throw new Error(now);
    if (Date.now() > end) throw new Error(`The save says "${now}", not "${text}"; engine running: ${!!sh(`pidof ${APP}:engine || true`).trim()}`);
    const [, w, h] = /cur=(\d+)x(\d+)/.exec(sh('dumpsys window displays')).map(Number);
    if (sh(`pidof ${APP}:engine || true`).trim()) sh(`input swipe ${w / 2} ${h / 2} ${w / 2} ${h / 2} 200`);
  }
  console.log(`ok: ${game}: ${text}`);
}

/** Puts <name>.zip in Downloads: the game is in the folder [inside], as [title]. */
export function makeZip(name, inside = name, title = name) {
  const icon = readFileSync(join(root, 'desktop/build/icon.png'));
  const file = zip(join(tmp, 'game.zip'), [
    [`${inside}/Game.ini`, `[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=${title}\r\n`],
    [`${inside}/Data/Scripts.rxdata`, scripts(readFileSync(new URL('./accents.rb', import.meta.url), 'utf8'))],
    [`${inside}/Data/Città.txt`, 'ciao'],
    [`${inside}/Data/Città.rxdata`, Buffer.from([4, 8, 0x5b, 7, 0x69, 6, 0x69, 7])],
    [`${inside}/Graphics/Pictures/Città.png`, icon],
    [`${inside}/Graphics/Titles/title.png`, icon],
  ]);
  sh('rm -f /sdcard/Download/*.zip');
  adb('push', file, `/sdcard/Download/${name}.zip`);
}

/** Adds <name>.zip from the app, up to the button that imports it; `ready` runs just before that. */
export async function importZip(name, ready = () => {}) {
  sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
  await wait(6000);
  // The welcome page of the first start, which a slow computer shows later.
  for (let i = 0; i < 10 && !screen().some(([t]) => has(t, en.guide.skip) || has(t, en.tabs.add)); i++) await wait(3000);
  if (screen().some(([t]) => has(t, en.guide.skip))) {
    await tap(en.guide.skip);
    await tap(en.guide.ok);
  }
  await go(en.tabs.add, en.add.choose);
  // The first of the two boxes: the game, not the patch.
  const [, x, y] = screen().find(([t]) => has(t, en.add.choose));
  sh(`input tap ${Math.round(x)} ${Math.round(y)}`);
  const row = ([t]) => t.normalize('NFC').startsWith(`${name}.zip`);
  await wait(4000);
  if (!screen().some(row)) {
    await tap('Show roots');
    await tap('Downloads');
    await wait(3000);
  }
  const hit = screen().find(row);
  if (!hit) throw new Error('Not in the file window: ' + screen().map(([t]) => t).join(' | '));
  sh(`input tap ${Math.round(hit[1])} ${Math.round(hit[2])}`);
  await wait(2000);
  await ready();
  await tap(en.add.import);
}
