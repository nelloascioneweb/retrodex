/** Temporary: why a DS game closes at its start on this emulator (new or old player library). */
import { mkdtempSync, writeFileSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { APP, adb, sh, shot, wait } from './phone.mjs';
const [apk, nds, old] = process.argv.slice(2);
try { adb('root'); } catch {}
adb('wait-for-device');
sh('settings put global hide_error_dialogs 1; settings put secure immersive_mode_confirmations confirmed');
await wait(15_000);
console.log('image', sh('getprop ro.build.fingerprint; getprop ro.dalvik.vm.native.bridge; getprop ro.product.cpu.abilist').trim());
adb('install', '-r', '--abi', 'arm64-v8a', apk);
sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
await wait(20_000);
const FILES = `/data/data/${APP}/files`;
const dir = mkdtempSync(join(tmpdir(), 'ds-'));
writeFileSync(join(dir, 'game.nds'), readFileSync(nds));
sh(`am force-stop ${APP}; mkdir -p ${FILES}/games/PadDs`);
adb('push', join(dir, 'game.nds'), `${FILES}/games/PadDs/game.nds`);
const owner = sh(`stat -c %U ${FILES}`).trim();
sh(`chown -R ${owner}:${owner} ${FILES}/games; restorecon -R ${FILES}/games`);
const lib = sh(`pm path ${APP}`).trim().replace('package:', '').replace('base.apk', 'lib/arm64/liblibretrodroid.so');
console.log(sh(`ls -l ${lib}`));
for (const name of ['new', 'new again', 'old', 'old again']) {
  if (name === 'old') { adb('push', old, lib); sh(`chmod 755 ${lib}; restorecon ${lib}`); console.log(sh(`ls -l ${lib}`)); }
  sh('logcat -b crash -c');
  sh(`am start -n ${APP}/io.github.nelloascioneweb.retrodex.engine.HandheldActivity --es gamePath ${FILES}/games/PadDs --es rom ${FILES}/games/PadDs/game.nds --es system nds --es title Test`);
  await wait(15_000);
  console.log(`RESULT ${name}:`, sh(`pidof ${APP}:emu || echo closed`).trim());
  shot(name.replace(' ', '-'));
  console.log(sh('logcat -b crash -d | grep -E "signal|name:|#0" | head; ls /data/tombstones | tail -3'));
  sh(`am force-stop ${APP}`);
  await wait(3000);
}
