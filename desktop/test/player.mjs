// Stands for the program that plays GBA and DS games (engine/handheld): same arguments, same answers.
// A "patch" for it is the usual first bytes and then one word that says what to do.
import { appendFileSync, copyFileSync, existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const args = process.argv.slice(2);
if (args[0] === '--patch') {
  const [, rom, patch, out] = args;
  const word = readFileSync(patch, 'latin1').slice(8);
  if (word !== 'ok' && word !== 'broken') {
    process.stderr.write(`${word}:Invented reason\n`);
    process.exit(1);
  }
  copyFileSync(rom, out);
  if (word === 'ok') appendFileSync(out, 'patched');
  else writeFileSync(out, 'no longer a ROM');
} else {
  const o = {};
  for (let i = 0; i < args.length; i += 2) o[args[i].slice(2)] = args[i + 1];
  writeFileSync(join(o.data, 'arguments.json'), JSON.stringify(o));
  if (!existsSync(o.rom) || !existsSync(o.saves)) process.exit(3);
  if (o.title === 'Broken') {
    process.stderr.write('some line\nNo picture on this PC\n');
    process.exit(1);
  }
  process.stdout.write('[Retrodex] window open\n');
  if (o.title === 'Crash') setTimeout(() => process.exit(5), 100);
  else {
    writeFileSync(join(o.saves, 'game.sav'), 'played');
    writeFileSync(join(o.saves, 'quick.state'), 'state');
  }
}
