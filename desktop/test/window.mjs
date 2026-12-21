/**
 * The whole app, as a player uses it: opens the window, adds a small game,
 * plays it with the real engine and finds the save.
 *   node test/window.mjs [Retrodex.exe]   (without: Electron with dist/ and resources/)
 * Needs playwright-core. Pictures go to test/pictures.
 */
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { _electron } from 'playwright-core';

import { scripts, zip } from './helpers.mjs';

const desktop = fileURLToPath(new URL('..', import.meta.url));
const packed = process.argv[2];
const pictures = join(desktop, 'test', 'pictures');
mkdirSync(pictures, { recursive: true });
const data = mkdtempSync(join(tmpdir(), 'retrodex-window-'));

const game = zip(join(data, 'Test game.zip'), [
  ['Test game/Game.ini', '[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Test game\r\n'],
  ['Test game/Data/Scripts.rxdata', scripts(readFileSync(new URL('./game.rb', import.meta.url), 'utf8'))],
  ['Test game/Graphics/Titles/title.png', readFileSync(join(desktop, 'build', 'icon.png'))],
]);

const app = await _electron.launch({
  ...(packed ? { executablePath: packed, args: [] } : { args: ['--no-sandbox', desktop] }),
  env: { ...process.env, RETRODEX_DATA: join(data, 'Retrodex') },
});
const errors = [];
let failed = null;
const page = await app.firstWindow();
try {
  page.setDefaultTimeout(20_000);
  page.on('pageerror', (e) => errors.push(String(e)));
  // Nothing of this test may reach the players' counter or the error reports.
  await page.route(/supabase\.co|api\.github\.com/, (r) => r.abort());
  await app.evaluate(({ dialog }, file) => {
    dialog.showOpenDialog = async () => ({ canceled: false, filePaths: [file] });
  }, game);
  const press = (text) => page.getByText(text).first().click();
  const picture = (name) => page.screenshot({ path: join(pictures, name + '.png') });
  await press(/^(Salta|Skip)$/);
  // Dropping a file on the window cannot be imitated; what follows can.
  await press(/^(Aggiungi|Add)$/);
  await press(/^(Scegli file|Choose file)$/);
  await press(/^(Importa|Import)$/);
  await page.getByText(/^\W*(Gioca|Play)\W*$/i).first().waitFor({ timeout: 20_000 });
  await page.waitForTimeout(500);
  await picture('1-library');
  await press(/^\W*(Gioca|Play)\W*$/i);
  const saves = join(data, 'Retrodex', 'saves', 'Test game');
  const log = join(saves, 'Game.rxdata');
  for (let i = 0; i < 120 && !existsSync(log); i++) await page.waitForTimeout(500);
  await page.waitForTimeout(3000);
  await picture('2-after');
  console.log(readdirSync(join(data, 'Retrodex'), { recursive: true }).filter((f) => !/[\\/]?(app|stdlib)[\\/]/.test(f)).join('\n'));
  const reports = join(data, 'Retrodex', 'reports');
  for (const f of existsSync(reports) ? readdirSync(reports) : []) console.log(readFileSync(join(reports, f), 'utf8'));
  if (!existsSync(log)) throw new Error('The game did not save');
  const text = readFileSync(log, 'utf8');
  console.log(text);
  if (/ERROR/.test(text)) throw new Error('The game found an error');
  await page.getByText(/^\W*(Continua|Continue)\W*$/i).first().waitFor();
  if (errors.length) throw new Error(errors.join('\n'));
} catch (e) {
  failed = e;
  await page.screenshot({ path: join(pictures, 'failed.png') }).catch(() => {});
}
await app.close();
if (failed) throw failed;
console.log('The app works.');
process.exit(0);
