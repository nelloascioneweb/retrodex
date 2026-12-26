/** What the tools of engine/ios/test/compat/ingame need to know of each game
 * (the same as qa_ios.sh): its name there, an outdoor map for the battles, more
 * settings, and the Ruby files of its own, before and after the common ones. */
const GAMES = {
  reunion: { bmap: 32 },
  opalo: { bmap: 2 },
  fireash: { bmap: 33 },
  reborn: { bmap: 36 },
  unbreakableties: { name: 'ut', bmap: 32 },
  xenoverse: { name: 'xeno', bmap: 68, early: ['xeno/qa_extra.rb'], late: ['xeno/qa_late.rb'] },
  uranium: { more: 'wild: %i[CHYINMUNK GYARADOS],', own: ['uranium.rb'] },
  solarlight: { name: 'solar', bmap: 7, more: "mdir: 'D', mn: 7,", own: ['solar.rb'] },
  insurgence: { bmap: 152, own: ['insurgence.rb'] },
  africanvs: { bmap: 33, own: ['africanvs.rb'] },
  gadir: { own: ['gadir.rb'] },
  copper: { own: ['copper.rb'] },
  sevii: { own: ['sevii.rb'] },
  // The sixth entry of Void's menu closes the game.
  'pokemon-void': { name: 'void', bmap: 2, more: 'wild: %i[TERRADUA CORELET], mn: 5,', own: ['void.rb'] },
};
export const gameOf = (slug) => ({ name: slug, more: '', early: [], late: [], own: [], ...GAMES[slug] });
