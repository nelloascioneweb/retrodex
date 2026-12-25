/**
 * Does the app open? Installs it, starts it, and looks for its first page.
 *   node cloud/phone-test/opens.mjs app.apk
 */
import { basename } from 'node:path';
import { APP, adb, find, sh, shot, wait } from './phone.mjs';

const apk = process.argv[2];
adb('wait-for-device');
try { adb('uninstall', APP); } catch {}
await wait(10_000);
adb('install', '--abi', 'arm64-v8a', apk);
sh('logcat -c -b all');
sh(`monkey -p ${APP} -c android.intent.category.LAUNCHER 1`);
try {
  await find(/^(Skip|Salta)$/, 90);
  console.log(`RESULT ${basename(apk)}: it opens`);
} catch {
  const crash = adb('logcat', '-d', '-b', 'crash').split('\n').filter((l) => /Fatal signal|name: |#0\d|FATAL|Caused by/.test(l)).slice(0, 14);
  console.log(`RESULT ${basename(apk)}: it does not open\n${crash.join('\n')}`);
}
shot(basename(apk, '.apk'));
