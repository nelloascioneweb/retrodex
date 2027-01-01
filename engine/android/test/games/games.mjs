/** What the tools of engine/ios/test/compat/ingame need to know of each game
 * (the same as qa_ios.sh): its name there, an outdoor map for the battles, more
 * settings, and the Ruby files of its own, before and after the common ones
 * (start: one of this folder, for the starts as a player). */
const GAMES = {
  reunion: { bmap: 32 },
  opalo: { bmap: 2 },
  fireash: { bmap: 33 },
  reborn: { bmap: 36 },
  unbreakableties: { name: 'ut', bmap: 32 },
  xenoverse: { name: 'xeno', bmap: 68, early: ['xeno/qa_extra.rb'], late: ['xeno/qa_late.rb'] },
  uranium: { more: 'wild: %i[CHYINMUNK GYARADOS], slot_variable: 20,', own: ['uranium.rb'], start: 'start_uranium.rb' },
  solarlight: { name: 'solar', bmap: 7, more: "mdir: 'D', mn: 7,", own: ['solar.rb'] },
  insurgence: { bmap: 152, own: ['insurgence.rb'] },
  africanvs: { bmap: 33, own: ['africanvs.rb'] },
  gadir: { own: ['gadir.rb'] },
  perseida: { bmap: 48 },
  // The Pokemon of its first hero never obey: the second one fights.
  reminiscencia: { bmap: 2, more: 'pl: 1,', own: ['reminiscencia.rb'] },
  infinitefusion: { bmap: 42, own: ['infinitefusion.rb'] },
  copper: { own: ['copper.rb'] },
  orre: { bmap: 77, own: ['orre.rb'] },
  sevii: { own: ['sevii.rb'] },
  rejuvenation: { own: ['rejuvenation.rb'] },
  flame: { bmap: 376, more: 'pace: 9' },
  ice: { bmap: 376, more: 'pace: 9' },
  solareclipse: { more: 'pace: 9' },
  oneshot: { parts: [['maps', 15], ['play', 25], ['gsave', 10], ['gsave2', 10]] },
  // The sixth entry of Void's menu closes the game.
  'pokemon-void': { name: 'void', bmap: 2, more: 'wild: %i[TERRADUA CORELET], mn: 5,', own: ['void.rb'] },
};
/** The parts of a round, with the minutes each may take. */
const PARTS = [['start', 12], ['maps', 25], ['reopen', 12], ['play', 45]];
/** "<game>-test" in the store: a game being prepared, tried only when asked for by name. */
export const plain = (slug) => slug.replace(/-test$/, '');
export const gameOf = (slug) => ({ parts: PARTS, name: plain(slug), more: '', early: [], late: [], own: [], ...GAMES[plain(slug)] });
