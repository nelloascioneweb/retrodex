/**
 * Every button, switch and menu line of the app is pressed with the mouse, in
 * the real window, and something must come of it.
 *
 *   RETRODEX_TOUCHES=1 EXPO_PUBLIC_CLOUD_URL=http://127.0.0.1:8799 npx expo export -p web --output-dir desktop/resources/web
 *   cd desktop && npm run build && node test/every-button.mjs [scene…]
 *
 * scripts/touches.cjs reads from the code all that can be touched: whatever no
 * scene here presses must be in buttons/elsewhere.json, with the test that does
 * it on a phone. So a new button without a test makes this one fail.
 * Needs playwright-core and the cloud server's packages; on Linux a screen (xvfb-run).
 */
import { existsSync, readFileSync, readdirSync, statSync, utimesSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';

import { cartridge, closeAll, cloud, en, escape, gba, programs, rpg, show, slowUpdates, start, tmp, touched, wait } from './buttons/app.mjs';
import { put, zip } from './helpers.mjs';

const check = (ok, what) => {
  if (!ok) throw new Error('Not true: ' + what);
};
const GAME = 'Test Quest';
const quest = rpg(GAME);
const patch = zip(join(tmp, 'Test Quest ITA by Nobody.zip'), [['Data/Italian.dat', 'ciao'], ['readme.txt', 'x']]);
const picture = join(tmp, 'cover.png');
const at = (file, time) => (utimesSync(file, new Date(time), new Date(time)), file);
const HOUR = 3_600_000;

const SCENES = {
  /** The first start: the guide, then the empty Library. */
  async guide() {
    const a = await start('guide', { guide: true });
    await a.tap('guide.next');
    await a.see('guide.back');
    await a.tap('guide.back');
    await a.gone('guide.back');
    await a.tap('guide.skip');
    await a.gone('guide.skip');
    await a.tap('library.signIn');
    await a.see('cloud.intro');
    await a.tap('cloud.privacy');
    await a.until(async () => (await a.opened()).some((u) => u.includes('privacy')), 'the privacy page');
    await a.tap('cloud.back');
    await a.gone('cloud.intro');
    await a.tap('library.addFirst');
    await a.see('add.intro');
    await a.go('settings');
    await a.tap('settings.openGuide');
    for (let i = 0; i < 12 && !(await a.page.getByText(new RegExp(`^${en.guide.start}$`)).filter({ visible: true }).count()); i++) {
      await a.tap('guide.next');
      await wait(400);
    }
    await a.tap('guide.start');
    await a.see('settings.openGuide');
    return a;
  },

  async settings() {
    const a = await start('settings');
    await a.go('settings');
    // The switches: what they say stays after the app opens again.
    const states = () => a.page.getByRole('switch').filter({ visible: true }).evaluateAll((all) => all.map((s) => s.checked));
    await a.until(async () => (await states()).length === 2, 'two switches');
    const before = await states();
    for (let i = 0; i < before.length; i++) await a.press(a.page.getByRole('switch').filter({ visible: true }).nth(i));
    check((await states()).every((s, i) => s !== before[i]), 'every switch turned');
    await wait(300);
    await a.reload();
    await a.go('settings');
    await a.until(async () => (await states()).join() === before.map((s) => !s).join(), 'the switches stay as they were left');

    await a.label(en.settings.language);
    await a.tap(/^Italiano$/);
    await a.until(async () => (await a.page.getByText('Impostazioni', { exact: true }).count()) > 0, 'the app in Italian');
    await a.label('Lingua dell\u2019app').catch(() => a.page.getByText(/^Italiano$/).first().click());
    await a.tap(/^English$/);
    await a.see('settings.sourceCode');

    const filters = Object.keys(en.settings.filters).filter((f) => !f.endsWith('Note'));
    for (const f of filters.slice(1)) {
      const line = a.page.getByRole('radio').filter({ hasText: new RegExp(`^${escape(en.settings.filters[f])}`) }).first();
      if (!(await line.count())) continue;
      await a.press(line);
      await a.until(() => readFileSync(join(a.data, 'handheld', 'filter.txt'), 'utf8').includes(f), 'the filter is chosen: ' + f);
    }

    await a.tap('settings.expert');
    await a.see(new RegExp(escape(join(a.data, 'games'))));
    await a.tap('settings.sourceCode');
    await a.tap('cloud.privacy');
    await a.tap('settings.components');
    await a.tap(/^mkxp-z$/, { nth: 0 });
    const links = [];
    await a.until(async () => links.push(...(await a.opened())) >= 3, 'three links open');
    await a.tap('updates.checkNow');
    await a.see('updates.upToDate').catch(() => a.see('updates.checkError'));
    return a;
  },

  /** Adding: files, a patch chosen and taken away, a patch on a game that is already here. */
  async add() {
    const a = await start('add');
    await a.go('add');
    await a.picks(quest, patch);
    await a.tap('add.choose', { nth: 0 });
    await a.see('add.change');
    await a.tap('add.choose');
    await a.until(async () => (await a.page.getByText(en.add.remove, { exact: true }).filter({ visible: true }).count()) === 2, 'both files are chosen');
    await a.tap('add.remove');
    await a.see('add.choose');
    await a.tap('add.import');
    await a.see('library.neverPlayed').catch(() => a.see('library.readyToPlay'));
    // Two games: which one gets the patch?
    await a.add(rpg('Other Quest'));
    await a.go('add');
    await a.picks(patch);
    await a.tap('add.choose');
    await a.see('add.applyToTitle');
    await a.press(a.page.getByRole('radio').filter({ hasText: GAME }));
    await a.tap('add.applyPatch');
    await a.until(() => existsSync(join(a.data, 'games', GAME, 'Data', 'Italian.dat')), 'the patch is on the game');
    check(!existsSync(join(a.data, 'games', 'Other Quest', 'Data', 'Italian.dat')), 'the other game has no patch');
    await a.menu('Other Quest', 'library.applyPatch');
    await a.see(/Pick the patch for Other Quest/);
    await a.tap('add.newInstead');
    await a.see('add.intro');
    return a;
  },

  /** The menu of a game, from top to bottom. */
  async menu() {
    const a = await start('menu', { art: ['Test Quest'] });
    await a.add(quest);
    a.plays({ saves: { 'Game.rxdata': 'my save 1' } });

    // Closed without choosing: outside it, and with its last line.
    await a.options(GAME);
    await a.page.mouse.click(20, 20);
    await a.gone('library.deleteGame');
    await a.options(GAME);
    await a.tap('library.cancel');
    await a.gone('library.deleteGame');
    // Holding the big picture and holding the button do the same.
    await a.press(a.page.getByLabel(new RegExp(`${GAME}$`)).filter({ visible: true }).first(), { position: { x: 40, y: 40 }, hold: 900 });
    await a.see('library.deleteGame');
    await a.tap('library.cancel');

    await a.menu(GAME, 'library.rename');
    await a.write('Named');
    await a.tap('library.cancel');
    await a.gone('library.renameHint');
    await a.menu(GAME, 'library.rename');
    await a.see('library.renameHint');
    await wait(400);
    await a.page.mouse.click(8, 8);
    await a.gone('library.renameHint');
    await a.menu(GAME, 'library.rename');
    await a.write('Named');
    await a.tap('library.renameGo');
    await a.see(/^Named$/);
    await a.menu('Named', 'library.rename');
    await a.write(GAME);
    await a.page.keyboard.press('Enter');
    await a.see(new RegExp(`^${GAME}$`));

    // Nothing to export yet; then a game that saves.
    const out = join(tmp, 'exported');
    put(join(out, 'keep.txt'));
    await a.menu(GAME, 'library.copies');
    await a.see('library.copiesNone');
    await a.tap(/^OK$/);
    await a.play(GAME);
    await a.until(() => a.save(GAME, 'Game.rxdata'), 'the game saved');
    await a.see('library.lastSession');
    await a.picks(out);
    await a.menu(GAME, 'library.exportSaves');
    await a.see('library.exportDone');
    await a.tap(/^OK$/);
    const file = readdirSync(out, { recursive: true }).find((f) => f.endsWith('Game.rxdata'));
    check(file && readFileSync(join(out, file), 'utf8') === 'my save 1', 'the exported file is the save');
    a.plays({ saves: { 'Game.rxdata': 'my save 2' } });
    await a.play(GAME);
    await a.until(() => String(a.save(GAME, 'Game.rxdata')) === 'my save 2', 'the second save');
    await wait(600);
    await a.picks(join(out, file));
    await a.menu(GAME, 'library.importSaves');
    await a.see(/^Imported 1 file/);
    await a.tap(/^OK$/);
    check(String(a.save(GAME, 'Game.rxdata')) === 'my save 1', 'the imported save is in its place');
    // A safety copy: back to the second save.
    await a.menu(GAME, 'library.copies');
    await a.see('library.copiesNote');
    await wait(400);
    await a.press(a.page.getByText(/today at|yesterday at/).filter({ visible: true }).first());
    await a.tap('library.copyGo');
    await a.see('library.copyDone');
    await a.tap(/^OK$/);
    check(String(a.save(GAME, 'Game.rxdata')) === 'my save 2', 'the copy is in its place');

    // Its save of another program.
    const old = put(join(a.home, 'Downloads', 'Old copy', 'Game.rxdata'), 'from Windows');
    put(join(a.home, 'Downloads', 'Old copy', 'Game.ini'), `[Game]\r\nTitle=${GAME}\r\n`);
    at(old, Date.now() - HOUR);
    await a.menu(GAME, 'library.searchSaves');
    await a.see('cloud.outReplaces');
    await a.tap('cloud.cancel');
    await a.gone('cloud.outReplaces');
    await a.menu(GAME, 'library.searchSaves');
    await a.tap('cloud.outTake');
    await a.see('cloud.outDone');
    check(String(a.save(GAME, 'Game.rxdata')) === 'from Windows', 'the save of the other program is here');
    await a.tap('cloud.ok');
    await a.gone('cloud.outDone');
    // It went on there: what is the same as here is not offered again.
    put(old, 'from Windows, later');
    await a.menu(GAME, 'library.searchSaves');
    await a.tap('cloud.outTake');
    await a.tap('cloud.outToPhone');
    await a.see('cloud.intro');
    await a.tap('cloud.back');

    await a.picks(patch);
    await a.menu(GAME, 'library.patchIncluded');
    await a.see('library.patchIncludedDone');
    await a.tap(/^OK$/);

    // Covers. The site of the covers knows the game, but has no picture for it.
    await a.picks(put(picture, readFileSync(new URL('../build/icon.png', import.meta.url))));
    await a.menu(GAME, 'library.coverPick');
    const custom = () => existsSync(join(a.data, 'art', GAME)) && readdirSync(join(a.data, 'art', GAME)).some((f) => f.startsWith('custom'));
    await a.until(custom, 'the cover is chosen');
    await a.menu(GAME, 'library.coverReset');
    await a.until(() => !custom(), 'the cover is gone');
    await a.menu(GAME, 'library.coverNext');
    await a.see('library.coverNone');
    await a.tap(/^OK$/);
    await a.menu(GAME, 'library.coverSearch');
    await a.write('Zzz');
    await a.tap('library.coverSearchGo');
    await a.see('library.coverNotFound');
    await a.tap(/^OK$/);

    await a.menu(GAME, 'library.report');
    await a.write('The test pressed this button.');
    await a.tap('library.reportGo');
    await a.see('library.reportDone');
    await a.tap(/^OK$/);
    await a.until(() => a.sent.some(([, body]) => body?.includes('The test pressed this button.')), 'the report is sent');

    // Deleted, changed one's mind first; added again, its save is offered.
    await a.menu(GAME, 'library.deleteGame');
    await a.see('library.deleteTitle');
    await a.tap('library.cancel');
    await a.gone('library.deleteTitle');
    check(existsSync(join(a.data, 'games', GAME)), 'the game is still here');
    await a.menu(GAME, 'library.deleteGame');
    await a.see('library.deleteTitle');
    await a.press(a.page.getByRole('alertdialog').getByText(en.library.deleteGame, { exact: true }));
    await a.see('library.emptyTitle');
    check(!existsSync(join(a.data, 'games', GAME)), 'the game is gone');
    at(old, 1000);
    for (const f of ['Game.rxdata', 'Game.ini']) put(join(a.home, 'Downloads', 'Old copy', f), '');
    await a.add(quest);
    await a.tap('library.keptYes');
    await a.see('cloud.outDone');
    check(String(a.save(GAME, 'Game.rxdata')) === 'from Windows, later', 'the kept save is back');
    await a.tap('cloud.ok');
    return a;
  },

  /** An import that was cut, a small window with cartridges, saves of other programs before playing, reports from a game. */
  async library() {
    const a = await start('library', { width: 520 });
    await a.add(quest);
    await a.add(rpg('Other Quest'));
    const path = join(a.data, 'games', GAME);
    await a.store('retrodex.cutImports', JSON.stringify({ [path]: 'Cut.zip' }));
    await a.play(GAME);
    await a.see('library.cutTitle');
    await a.tap('library.cutAdd');
    await a.see('add.intro');
    await a.go('library');
    await a.play(GAME);
    await a.tap('library.cutOpen');
    await a.until(() => a.played() === 1, 'the cut game opens anyway');
    await a.store('retrodex.cutImports', '{}');
    await wait(800);
    await a.store('retrodex.importing', JSON.stringify({ name: 'Third.zip', before: [path, join(a.data, 'games', 'Other Quest')] }));
    await a.reload();
    await a.see('library.cutTitle');
    await a.tap('library.cutAdd');
    await a.see('add.intro');
    await a.go('library');

    // The cartridge of the second game: played, held, its own button.
    const second = a.page.getByLabel(`${en.library.play} Other Quest`, { exact: true });
    await a.press(second, { hold: 900 });
    await a.see('library.deleteGame');
    await a.tap('library.cancel');
    await a.gone('library.deleteGame');
    // In a wide window it has its own button.
    await a.width(1100);
    await a.press(a.page.getByLabel(`${en.library.options} Other Quest`, { exact: true }));
    await a.see('library.deleteGame');
    await a.tap('library.cancel');
    await a.gone('library.deleteGame');
    // A save made with Game.exe, next to the file the game came from.
    put(join(a.home, 'Saved Games', 'Other Quest', 'Game.rxdata'), 'other program');
    a.plays({ report: true });
    await a.press(second, { position: { x: 30, y: 30 } });
    await a.tap('cloud.verNew');
    await a.until(() => a.played() === 2, 'the second game opens');
    // "Report a problem" was used in the game: the words are asked here.
    await a.see('library.reportFromGame');
    await a.write('Written after the game.');
    await a.tap('library.reportGo');
    await a.see('library.reportDone');
    await a.tap(/^OK$/);
    await a.until(() => a.sent.some(([, body]) => body?.includes('Written after the game.')), 'the report is sent');
    return a;
  },

  async cheats() {
    const a = await start('cheats');
    await a.add(gba('Small Cartridge'));
    const file = () => {
      const f = readdirSync(a.data, { recursive: true }).find((x) => /cheats/.test(x) && statSync(join(a.data, x)).isFile());
      return f ? readFileSync(join(a.data, f), 'utf8') : '';
    };
    await a.menu('Small Cartridge', 'cheats.menu');
    await a.see('cheats.none');
    const add = async (name, code) => {
      await a.tap('cheats.add');
      await a.label(en.cheats.name);
      await a.page.getByLabel(en.cheats.name, { exact: true }).fill(name);
      await a.page.getByLabel(en.cheats.code, { exact: true }).fill(code);
      await a.tap('cheats.save');
      await a.see('cheats.added');
    };
    await add('Money', '82025838 270F');
    await add('Life', '82025840 03E7');
    check(file().includes('Money') && file().includes('Life'), 'the cheats are on the disk');
    await a.press(a.page.getByLabel('Money', { exact: true }));
    await a.see('cheats.warnTitle');
    await a.tap('library.cancel');
    await a.gone('cheats.warnTitle');
    await a.press(a.page.getByLabel('Money', { exact: true }));
    await a.tap('cheats.warnGo');
    await a.see('cheats.copied');
    await a.press(a.page.getByLabel('Life', { exact: true }));
    await a.tap('cheats.allOff');
    await a.see('cheats.allOffDone');
    await a.label(`${en.cheats.edit}: Life`);
    await a.tap('cheats.delete');
    await a.see('cheats.deleted');
    check(!file().includes('Life'), 'the cheat is gone');
    await a.label(en.cheats.back);
    await a.gone('cheats.add');
    return a;
  },

  /** What shows over the Library: news on a report, corrections, a new version, the little battle. */
  async updates() {
    const slow = await slowUpdates();
    const row = (id) => ({ id, game_title: GAME, note: { en: 'We fixed it.' }, kind: 'user_report' });
    const a = await start('updates', { notices: [row(1)], updates: slow.url });
    await a.tap('resolved.backToPlaying');
    await a.gone('resolved.backToPlaying');
    a.answers.notices = [];
    const pages = () => a.app.evaluate(({ BrowserWindow }) => BrowserWindow.getAllWindows()[0].webContents.send('event', 'onPageUpdate', { build: 7, commit: 'c0ffee1', created: new Date().toISOString() }));
    await pages();
    await a.see('updates.otaTitle');
    await a.tap('updates.later');
    await a.gone('updates.otaTitle');
    // Also in Settings, where it stays.
    const restart = async () => {
      const load = a.page.waitForEvent('load');
      await a.page.evaluate(() => {
        addEventListener('pagehide', () => localStorage.setItem('test.touched', JSON.stringify(globalThis.__touched ?? {})));
      });
      await a.tap('updates.restartNow');
      await load;
      for (const [id, n] of Object.entries(JSON.parse((await a.store('test.touched')) ?? '{}'))) touched[id] = (touched[id] ?? 0) + n;
      await a.see('tabs.library');
    };
    await a.go('settings');
    await a.see('updates.otaBody');
    await restart();
    await a.store('retrodex.updates.dismissed', '{}');
    await a.reload();
    await pages();
    await a.see('updates.otaTitle');
    await restart();
    // With news on a report the same popup says both.
    for (const button of ['updates.later', 'updates.restartNow']) {
      await a.store('retrodex.resolved.seen', '[]');
      await a.store('retrodex.updates.dismissed', '{}');
      a.answers.notices = [row(2)];
      await a.reload();
      await a.see('resolved.titleOne');
      await pages();
      await a.see('resolved.hintRestart');
      if (button === 'updates.later') await a.tap(button);
      else await restart();
      await a.gone('resolved.titleOne');
    }
    a.answers.notices = [];

    // A new version of the program: put off, asked again, downloaded while playing, then from the browser.
    const asset = (name) => ({ name, size: 90e6, browser_download_url: 'https://github.com/nelloascioneweb/retrodex/releases/' + name });
    a.answers.releases = [{ tag_name: 'v99.0.0', html_url: 'https://github.com/', body: '- Something new', draft: false, assets: [asset('Retrodex.exe'), asset('Retrodex.dmg')] }];
    await a.store('retrodex.updates.apkCheck', 'null');
    await a.page.evaluate(() => localStorage.removeItem('retrodex.updates.apkCheck'));
    await a.reload();
    await a.see(/New version 99\.0\.0/);
    await a.tap('updates.later');
    await a.gone('updates.later');
    await a.store('retrodex.updates.dismissed', '{}');
    await a.reload();
    // A download that does not end well: only an installed program can download.
    await a.page.evaluate(() => (globalThis.__RETRODEX_WEB_PREVIEW__.desktop.downloadApp = () => new Promise((_, no) => setTimeout(() => no(new Error('test')), 3000))));
    await a.tap('updates.install');
    await a.tap('updates.keepPlaying');
    await a.gone('updates.keepPlaying');
    await a.see('updates.fromBrowser');
    await a.opened();
    await a.tap('updates.fromBrowser');
    await a.until(async () => (await a.opened()).some((u) => u.includes('Retrodex.')), 'the browser downloads it');
    a.answers.releases = [];
    slow.close();

    // Five hours of play: the little battle, with its link.
    await a.page.evaluate(() => localStorage.removeItem('retrodex.updates.apkCheck'));
    await a.reload();
    await a.add(quest);
    const path = join(a.data, 'games', GAME);
    const begun = Date.now() - HOUR;
    await a.store('retrodex.lastPlayed', JSON.stringify({ [path]: { last: begun, totalMs: 5 * HOUR, open: begun } }));
    put(join(a.data, 'saves', GAME, 'Game.rxdata'), 'now');
    await a.reload();
    await a.press(a.page.getByText(en.review.githubLink).last());
    await a.until(async () => (await a.opened()).some((u) => u.includes('github.com')), 'the page of the stars');
    return a;
  },

  /** The account: first sign-in, the saves copied, the list, an older version, out and away. */
  async account() {
    const a = await start('account');
    await a.add(quest);
    a.plays({ saves: { 'Game.rxdata': 'first' } });
    await a.play(GAME);
    await a.until(() => a.save(GAME, 'Game.rxdata'), 'the game saved');
    await wait(600);
    // A sign-in that the player gives up.
    await a.app.evaluate(() => void (globalThis.noBrowser = true));
    await a.signIn();
    await a.see('cloud.signing');
    await a.tap('cloud.cancel');
    await a.gone('cloud.signing');
    await a.app.evaluate(() => void (globalThis.noBrowser = false));
    await a.tap(/^Test$/);
    await a.see('cloud.firstTitle');
    await a.tap('cloud.notNow');
    await a.gone('cloud.firstTitle');
    const auto = a.page.getByLabel(en.cloud.auto);
    check(!(await auto.isChecked()), 'not copying was chosen: the switch is off');
    await a.tap('cloud.signOut');
    await a.see('cloud.signOutTitle');
    await a.tap('cloud.cancel');
    await a.gone('cloud.signOutTitle');
    await a.tap('cloud.signOut');
    await a.tap('cloud.signOutYes');
    await a.see('cloud.intro');
    await a.tap(/^Test$/);
    await a.tap('cloud.firstYes');
    await a.see('cloud.doneTitle');
    await a.tap('cloud.toLibrary');
    await a.see('library.lastSession');
    // Two more saves: the older ones are among the versions.
    for (const save of ['second', 'third']) {
      a.plays({ saves: { 'Game.rxdata': save } });
      await a.play(GAME);
      await a.until(() => String(a.save(GAME, 'Game.rxdata')) === save, save);
      await a.see('cloud.sent');
      await a.gone('cloud.sent');
    }
    await a.menu(GAME, 'cloud.versionsMenu');
    await a.see('cloud.inUse');
    await a.tap('cloud.restore');
    await a.see('cloud.restoreTitle');
    await a.tap('cloud.cancel');
    await a.gone('cloud.restoreTitle');
    await a.tap('cloud.restore');
    await a.see('cloud.restoreTitle');
    await wait(300);
    await a.tap('cloud.restore');
    await a.see('cloud.restored');
    await a.tap('cloud.back');
    a.plays({});
    await a.play(GAME);
    await a.until(() => ['first', 'second'].includes(String(a.save(GAME, 'Game.rxdata'))), 'the restored save is here');
    await wait(800);
    await a.go('settings');
    await a.tap('cloud.mySaves');
    await a.see('cloud.listTitle');
    await a.tap('cloud.versions');
    await a.see('cloud.inUse');
    await a.tap('cloud.back');
    await a.tap('cloud.back');
    await a.tap('cloud.account');
    await a.press(auto);
    check(!(await auto.isChecked()), 'the switch is off');
    await a.see('cloud.stateOff');
    await a.press(auto);
    await a.see('cloud.stateOk');
    await a.tap('cloud.mySaves');
    await a.see('cloud.listTitle');
    await a.tap('cloud.back');
    // The server no longer knows this device.
    await a.page.route('http://127.0.0.1:8799/v1/**', (r) => (r.request().url().includes('status') ? r.continue() : r.fulfill({ status: 401, json: { error: 'expired' }, headers: { 'Access-Control-Allow-Origin': '*' } })));
    await a.tap('cloud.mySaves');
    await a.tap('cloud.back');
    await a.see('cloud.expiredTitle');
    await a.page.unroute('http://127.0.0.1:8799/v1/**');
    await a.tap('cloud.signInAgainShort');
    await a.gone('cloud.expiredTitle');
    await a.see('cloud.stateOk');
    await a.tap('cloud.delete');
    await a.see('cloud.deleteTitle');
    await a.tap('cloud.cancel');
    await a.gone('cloud.deleteTitle');
    await a.tap('cloud.delete');
    await a.see('cloud.deleteTitle');
    await a.tap('cloud.delete');
    await a.see('cloud.deleted');
    await a.see('cloud.intro');
    check(a.save(GAME, 'Game.rxdata'), 'the save of this computer is still here');
    return a;
  },
};

/** Two computers of one player: every question about which save to go on with. */
async function twoComputers(name, first, second, here, there) {
  const [a, b] = await Promise.all([start(name + '-a', { who: name }), start(name + '-b', { who: name })]);
  await a.add(first);
  a.plays({ saves: here });
  return { a, b, second, there };
}
void twoComputers;

const asked = process.argv.slice(2);
const names = asked.length ? asked : Object.keys(SCENES);
programs();
const server = await cloud();
const failures = [];
const one = async (name) => {
  const begun = Date.now();
    try {
    const apps = [await SCENES[name]()].flat();
    for (const a of apps) {
      if (a.errors.length) throw new Error(a.errors.join('\n'));
      await a.close();
    }
    console.log(`ok ${name} (${Math.round((Date.now() - begun) / 1000)} s)`);
  } catch (e) {
    failures.push(name);
    console.log(`FAILED ${name}: ${e.stack ?? e}`);
    await show(name);
  }
};
await Promise.all(names.map(one));
await closeAll();
await server.dispose();

const { list } = createRequire(import.meta.url)('../../scripts/touches.cjs');
const elsewhere = JSON.parse(readFileSync(new URL('./buttons/elsewhere.json', import.meta.url), 'utf8'));
const all = list().map((t) => t.id);
const missing = all.filter((id) => !touched[id] && !elsewhere[id]);
console.log(`${all.length} things to touch, ${all.filter((id) => touched[id]).length} pressed here, ${all.filter((id) => !touched[id] && elsewhere[id]).length} only on a phone.`);
if (!asked.length || process.env.MISSING) {
  for (const id of missing) console.log('Never pressed:', id);
  const old = Object.keys(elsewhere).filter((id) => !all.includes(id) || (touched[id] && !failures.length));
  for (const id of old) console.log('No longer needed in elsewhere.json:', id);
  if (missing.length || old.length) failures.push('list');
}
process.exit(failures.length ? 1 : 0);
