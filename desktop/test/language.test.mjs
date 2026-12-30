// The language written beside a game or a patch, guessed from its files' names.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { guessLanguage } from './dist/archives.mjs';

test('a translation is recognised from its files', () => {
  assert.equal(guessLanguage('Patch.zip', ['Data/italian.dat', 'Leggimi.txt']), 'ITA');
  assert.equal(guessLanguage('Patch.zip', ['Data/french.dat']), 'FRA');
  assert.equal(guessLanguage('Game ITA.zip', ['Data/english.dat', 'Data/french.dat']), 'ITA');
});

test('a game with several languages to choose from has none of its own', () => {
  assert.equal(guessLanguage('Pokemon Infinite Fusion.zip', ['Data/french.dat', 'Data/chinese.dat', 'Data/messages.dat']), null);
});
