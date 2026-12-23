// A small invented patch in the format of the adaptive installers.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';

import { AdaptivePatch } from './dist/adaptive-patch.mjs';
import { put, root } from './helpers.mjs';

after(() => rmSync(root, { recursive: true, force: true }));
const ruby = (what) =>
  execFileSync('ruby', ['-E', 'UTF-8:UTF-8', join(dirname(fileURLToPath(import.meta.url)), 'adaptive.rb'), what, root], {
    encoding: 'utf8',
  });

test('an unknown version is adapted, twice in a row with the same result', () => {
  ruby('make');
  const line = (...cells) => cells.join('\t') + '\r\n';
  put(join(root, 'p/file/Data/Scripts.rxdata'), 'ready');
  put(
    join(root, 'p/impronte.txt'),
    '\uFEFF' + line('Data/Scripts.rxdata', 'aa', 'bb') + line('Data/messages.dat', 'cc', 'dd') + line('Graphics/new.png', '-', 'ee')
  );
  put(join(root, 'p/file/Graphics/new.png'), 'new picture');
  put(join(root, 'p/versioni_verificate.txt'), '');
  put(
    join(root, 'p/regole_codice.txt'),
    line('Menu', 't = "Mochila"', 't = "Borsa"') +
      line('Menu', 'y("Una frase larga aqui")', 'y("Una frase lunga qui")') +
      line('Menu', 'missing', 'x')
  );
  put(join(root, 'p/regole_mappe.txt'), line('*', 'Pueblo', 'Citta'));
  const run = () => new AdaptivePatch(join(root, 'game'), join(root, 'p')).install();
  const first = run();
  assert.equal(first.ready, false);
  assert.equal(first.unknownSentences, 1);
  assert.equal(first.notes, 1);
  assert.equal(first.filesChanged, 5);
  assert.equal(
    ruby('read'),
    `Ciao amico, benvenuto a casa mia!
Hai \\v[1] monete
Frase nueva del todo aqui
Ciao amico, benvenuto a casa mia!
Rosso
Percorso
if x\r
  pbLoadMessages(LANGUAGES[0])\r
  else; pbLoadMessages("Data/messages.dat")\r
end\r
  t = "Borsa"\r
  y("Una frase lunga qui")\r
["Percorso", "Otro"]
["Cartel: Citta", 7, 1.5, :sym, :sym, 5000000000]
`
  );
  const before = readFileSync(join(root, 'game/Data/messages.dat'));
  // Again: it starts from the originals it kept.
  assert.equal(run().filesChanged, 5);
  assert.deepEqual(readFileSync(join(root, 'game/Data/messages.dat')), before);
});
