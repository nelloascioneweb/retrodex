/**
 * The whole app, as a player uses it: opens the window, adds a small game,
 * plays it with the real engine and finds the save.
 *   node test/window.mjs [Retrodex.exe | Retrodex.app/Contents/MacOS/Retrodex]   (without: Electron with dist/ and resources/)
 * CONTROLLER=<folder with vgamepad>: a virtual controller plays the first game (Windows, controller.py).
 * Needs playwright-core. Pictures go to test/pictures.
 */
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { _electron } from 'playwright-core';

import { scripts, zip } from './helpers.mjs';

const desktop = fileURLToPath(new URL('..', import.meta.url));
const packed = process.argv[2];
const pictures = join(desktop, 'test', 'pictures');
mkdirSync(pictures, { recursive: true });
// In the home folder on a Mac, where the players' games are: the temporary one
// has two names there (/var and /private/var) and the engine mixes them up.
const data = mkdtempSync(join(process.platform === 'darwin' ? homedir() : tmpdir(), 'retrodex-window-'));

const game = zip(join(data, 'Test game.zip'), [
  ['Test game/Game.ini', '[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Test game\r\n'],
  ['Test game/Data/Scripts.rxdata', scripts(readFileSync(new URL('./game.rb', import.meta.url), 'utf8'))],
  ['Test game/Graphics/Titles/title.png', readFileSync(join(desktop, 'build', 'icon.png'))],
]);

/** Real keys of Windows for the engine's window: [virtual key, scan code, 1 for the keys at the right]. */
const KEYS = { F11: [0x7a, 0x57, 0], left: [0xa4, 0x38, 0], right: [0xa5, 0x38, 1], Enter: [0x0d, 0x1c, 0], numbers: [0x0d, 0x1c, 1] };
function pressKeys(name) {
  const alt = /^(left|right) Alt/.exec(name)?.[1];
  const key = name.startsWith('F11') ? 'F11' : name.includes('numbers') ? 'numbers' : 'Enter';
  const send = (k, up) => `[K.U]::keybd_event(${KEYS[k][0]}, ${KEYS[k][1]}, ${KEYS[k][2] | (up ? 2 : 0)}, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60`;
  const lines = [
    `Add-Type -Name U -Namespace K -MemberDefinition '[DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, UIntPtr e); [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr w);'`,
    `$g = Get-Process mkxp-z`,
    // Windows' notice that there is no Game Bar for the controller stays in front until its OK.
    `for ($i = 0; $i -lt 15 -and [K.U]::GetForegroundWindow() -ne $g.MainWindowHandle; $i++) { [K.U]::keybd_event(0x0d, 0x1c, 0, [UIntPtr]::Zero); [K.U]::keybd_event(0x0d, 0x1c, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 200; $null = [K.U]::SetForegroundWindow($g.MainWindowHandle); Start-Sleep -Milliseconds 400; $g.Refresh() }`,
    `Write-Output "in front: $([K.U]::GetForegroundWindow() -eq $g.MainWindowHandle)"`,
    ...(alt ? [send(alt)] : []),
    ...Array(name.endsWith('held') ? 12 : 1).fill(send(key)),
    send(key, true),
    ...(alt ? [send(alt, true)] : []),
  ];
  const r = spawnSync('powershell', ['-NoProfile', '-Command', lines.join('\n')], { encoding: 'utf8' });
  console.log('keys', name, (r.stdout + r.stderr).trim());
}

const controller = process.env.CONTROLLER
  ? spawn('python', [join(desktop, 'test', 'controller.py'), process.env.CONTROLLER], { stdio: 'inherit' })
  : null;
const app = await _electron.launch({
  ...(packed ? { executablePath: packed, args: [] } : { args: ['--no-sandbox', desktop] }),
  // The GBA player plays by itself: a picture, a save state in slot 1, then back to the Library.
  env: {
    ...process.env,
    RETRODEX_DATA: join(data, 'Retrodex'),
    // No corrections from GitHub: this is a test of the installer's own pages.
    RETRODEX_UPDATES_URL: 'http://127.0.0.1:9/',
    ...(process.platform === 'win32' && process.env.CI && { RETRODEX_TEST_KEYS: '1' }),
    // On GitHub's machine no window is sure to have the focus, and SDL reads controllers only for the one that does.
    ...(controller && { RETRODEX_TEST_CONTROLLER: '1', SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS: '1' }),
    RETRODEX_HANDHELD_SCRIPT: 'wait 400;key Return;wait 200;key Escape;key Down;key Return;wait 5;key Return;wait 60;quit',
  },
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
  // The whole screen, game included; also in the log, where artifacts cannot be opened.
  const wholeScreen = async (name) => {
    if (process.platform === 'darwin') {
      const file = join(pictures, name + '.jpg');
      spawnSync('screencapture', ['-x', '-t', 'jpg', file]);
      spawnSync('sips', ['-Z', '900', '-s', 'formatOptions', '50', file]);
      if (process.env.CI && existsSync(file)) console.log(`picture ${name}: ${readFileSync(file).toString('base64')}`);
      return;
    }
    const jpg = await app.evaluate(async ({ desktopCapturer }) => {
      const [s] = await desktopCapturer.getSources({ types: ['screen'], thumbnailSize: { width: 800, height: 600 } });
      return s.thumbnail.toJPEG(50).toString('base64');
    });
    writeFileSync(join(pictures, name + '.jpg'), Buffer.from(jpg, 'base64'));
    if (process.env.CI) console.log(`picture ${name}: ${jpg}`);
  };
  await press(/^(Salta|Skip)$/);
  await press(/^(Ho capito|Got it)$/);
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
  await page.waitForTimeout(6000);
  await wholeScreen('2-game');
  // A Mac that draws without a graphics card needs seconds for a filter's first picture.
  for (let i = 0; i < 1000 && !existsSync(log); i++) {
    // The game asks for a picture of its panel of the keys, and goes on after it.
    for (const f of readdirSync(saves).filter((name) => name.startsWith('look-'))) {
      await wholeScreen('2-' + f);
      rmSync(join(saves, f), { force: true });
    }
    for (const f of readdirSync(saves).filter((name) => name.startsWith('key-'))) {
      pressKeys(f.slice(4));
      rmSync(join(saves, f), { force: true });
    }
    await page.waitForTimeout(200);
  }
  controller?.kill();
  await page.waitForTimeout(3000);
  await wholeScreen('3-after');
  const state = () =>
    app.evaluate(({ BrowserWindow }) => {
      const [w] = BrowserWindow.getAllWindows();
      return { minimized: w.isMinimized(), visible: w.isVisible(), focused: w.isFocused(), bounds: w.getBounds() };
    });
  /** The library comes back when the game's process is gone: slow machines take their time. */
  const backAfter = async (what) => {
    for (let i = 0; i < 40; i++) {
      const now = await state();
      if (!now.minimized && now.visible) return;
      await page.waitForTimeout(500);
    }
    throw new Error('The library did not come back after ' + what);
  };
  console.log('window', JSON.stringify(await state()));
  if (process.env.GDB && !readFileSync(join(data, 'Retrodex', 'engine.log'), 'utf8').includes('[app] closed')) {
    // The game is over but its process is not: say where it stopped.
    const pid = /"mkxp-z\.exe","(\d+)"/.exec(execFileSync('tasklist', ['/fo', 'csv', '/fi', 'imagename eq mkxp-z.exe'], { encoding: 'utf8' }))?.[1];
    console.log('stuck engine', pid);
    if (pid) {
      const r = spawnSync(process.env.GDB, ['-p', pid, '-batch', '-ex', 'thread apply all bt 40'], { encoding: 'utf8', timeout: 90_000 });
      console.log(String(r.error ?? ''), (r.stdout + r.stderr).slice(-20_000));
    }
  }
  console.log(readdirSync(join(data, 'Retrodex'), { recursive: true }).filter((f) => !/[\\/]?(app|stdlib)[\\/]/.test(f)).join('\n'));
  const reports = join(data, 'Retrodex', 'reports');
  for (const f of existsSync(reports) ? readdirSync(reports) : []) console.log(readFileSync(join(reports, f), 'utf8'));
  console.log(readFileSync(join(data, 'Retrodex', 'engine.log'), 'utf8').slice(-6000));
  if (!existsSync(log)) throw new Error('The game did not save');
  const text = readFileSync(log, 'utf8');
  console.log(text);
  if (/ERROR/.test(text)) throw new Error('The game found an error');
  await page.getByText(/^\W*(Continua|Continue)\W*$/i).first().waitFor();
  await picture('4-library');
  await backAfter('the game');
  // The open game closed from the app: one that plays, then one that is frozen.
  // mac-apple-chip.yml may try the app of main, from before this function.
  const closes = await page.evaluate(() => !!window.__RETRODEX_WEB_PREVIEW__.desktop.closeGame);
  if (!closes) console.log('This app cannot close a game yet: not tried');
  for (const how of closes ? ['open', 'frozen'] : []) {
    const waits = join(saves, 'waits');
    writeFileSync(waits, how);
    await page.evaluate((path) => window.__RETRODEX_WEB_PREVIEW__.launchGame(path), join(data, 'Retrodex', 'games', 'Test game'));
    for (let i = 0; i < 300 && !existsSync(waits + '-now'); i++) await page.waitForTimeout(200);
    if (!existsSync(waits + '-now')) throw new Error(`The ${how} game did not start`);
    await page.waitForTimeout(1000);
    const from = Date.now();
    await page.evaluate(() => window.__RETRODEX_WEB_PREVIEW__.desktop.closeGame());
    const seconds = (Date.now() - from) / 1000;
    const end = readFileSync(join(data, 'Retrodex', 'engine.log'), 'utf8').slice(-12_000);
    console.log(`closed from the app, ${how}: ${seconds} s\n${end}`);
    if (how === 'open' ? seconds > 10 : seconds < 11 || seconds > 25) throw new Error(`The ${how} game: ${seconds} s to close`);
    if (how === 'frozen' && process.platform === 'win32' && !/frozen: no new picture for 10 s[^]*thread of the game: \S+\+[^\n]*\n(?!\[Retrodex\] frozen)/.test(end)) throw new Error('The engine did not tell where it was frozen');
    rmSync(waits, { force: true });
    rmSync(waits + '-now', { force: true });
    await backAfter(`closing the ${how} game`);
  }
  // A GBA game: a free test program (jsmolka/gba-tests), when the workflow brings it.
  if (process.env.GBA_ROM) {
    await app.evaluate(({ dialog }, file) => {
      dialog.showOpenDialog = async () => ({ canceled: false, filePaths: [file] });
    }, process.env.GBA_ROM);
    await press(/^(Aggiungi|Add)$/);
    await press(/^(Scegli file|Choose file)$/);
    await press(/^(Importa|Import)$/);
    const play = page.getByLabel(/^(Gioca|Play|Continua|Continue) Free game(, .+)?$/i).first();
    await play.waitFor();
    await page.waitForTimeout(500);
    await picture('5-library');
    await play.click();
    await page.waitForTimeout(3000);
    await wholeScreen('6-gba');
    const folder = join(data, 'Retrodex', 'saves', readdirSync(join(data, 'Retrodex', 'saves')).find((n) => n !== 'Test game') ?? 'none');
    // The script counts drawn frames, not seconds: a Mac that draws without a graphics card needs over 20 seconds.
    for (let i = 0; i < 180 && !existsSync(join(folder, 'resume.state')); i++) await page.waitForTimeout(500);
    await page.waitForTimeout(3000);
    const kept = existsSync(folder) ? readdirSync(folder) : [];
    console.log('GBA saves:', kept.join(' '));
    console.log(readFileSync(join(data, 'Retrodex', 'engine.log'), 'utf8').slice(-2000));
    for (const f of ['game.sav', 'quick.state', 'state-1.png', 'resume.state']) if (!kept.includes(f)) throw new Error('GBA: no ' + f);
    await backAfter('the GBA game');
    await picture('7-library');
  }
  if (errors.length) throw new Error(errors.join('\n'));
} catch (e) {
  failed = e;
  await page.screenshot({ path: join(pictures, 'failed.png'), timeout: 5000 }).catch(() => {});
}
controller?.kill();
await app.close();
if (failed) throw failed;
console.log('The app works.');
process.exit(0);
