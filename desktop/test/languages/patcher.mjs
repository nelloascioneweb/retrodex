// Stands for engine/handheld, only to put a patch on a ROM: with Floating IPS and xdelta3.
import { execFileSync } from 'node:child_process';
import { copyFileSync, readFileSync, renameSync } from 'node:fs';

const [what, rom, patch, out] = process.argv.slice(2);
if (what !== '--patch') process.exit(3);
const head = readFileSync(patch).subarray(0, 4).toString('latin1');
if (head.startsWith('\xd6\xc3\xc4')) execFileSync('xdelta3', ['-d', '-f', '-s', rom, patch, out], { stdio: 'ignore' });
else {
  // Floating IPS goes by the name of the patch's file.
  const kind = head.startsWith('BPS') ? 'bps' : head.startsWith('UPS') ? 'ups' : 'ips';
  copyFileSync(patch, `${patch}.${kind}`);
  execFileSync(process.env.FLIPS, ['--apply', '--ignore-checksum', `${patch}.${kind}`, rom, `${out}.new`], { stdio: 'ignore' });
  renameSync(`${out}.new`, out);
}
