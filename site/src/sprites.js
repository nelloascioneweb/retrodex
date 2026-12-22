// Every character, creature and object on the site, drawn as text.
// "half" sprites are mirrored to the right; "full" ones are written whole.
const PALETTE = {
  o: '#160B3A', h: '#7A62F0', H: '#5B3FD9', L: '#a897ff', s: '#ffd9b8', S: '#e8b48f', e: '#160B3A',
  m: '#7CFFC4', M: '#3FB98A', b: '#ff8a65', w: '#ffffff', v: '#6a50e6', V: '#4a30bd', p: '#c4b6ff',
  g: '#7CFFC4', G: '#2fa37f', c: '#f0d9a0', C: '#c69a63', r: '#ff8fa3', f: '#ff8a4c', y: '#ffe08a',
  k: '#ffd2a6', n: '#ff9fb4', R: '#8c3b2a', a: '#6fc3ff', A: '#3f7fe0', l: '#dff3ff', t: '#9a93b8',
  T: '#6b6390', i: '#22e6ff', I: '#0d2f55', x: '#ff5fa8',
  d: '#ffc2d4', D: '#d9688f', K: '#e8596a', j: '#8a5a3c', J: '#6b4028', q: '#7A62F0', Q: '#5B3FD9', z: '#f3efff',
};

const mirror = (rows) => rows.map((r) => r + [...r].reverse().join(''));

const SPRITES = {
  heroDown: mirror(['.oo...', '.ohooo', '.ohhhh', 'ohhhhh', 'ohHsss', 'ohsess', 'ohsess', 'oHHsss', '.ommmm', '.oHmmm', 'ohHhhh', 'oshhhh', '.oHhhh', '.oHHHH']),
  heroUp: mirror(['.oo...', '.ohooo', '.ohhhh', 'ohhhhh', 'ohhhhh', 'ohhhhh', 'ohhhhh', 'oHhhhh', '.oHHHH', '.ommmm', 'ohHmMm', 'oshhmh', '.oHhhh', '.oHHHH']),
  heroSide: ['..oo........', '..ohoooo....', '..ohhhhhoo..', '.ohhhhhhhho.', '.ohhhHsssso.', '.ohhHssseso.', '.ohhHssseso.', '.oHhHsssso..', '..ommmmmmo..', '.mmoHmmmo...', 'mM.ohhhho...', '...ohshho...', '...oHhhho...', '...oHHHHo...'],
  drake: mirror(['..o....', '..oo.oo', '..ovovv', '...ovvv', 'o..ovgv', 'oo.ovgv', 'ovoovvv', 'ovvovpp', '.oVovpp', '..oovpp', '...oVoo', '...oo..']),
  drakeSleep: ['................', '....o...........', '...ovo..........', '..ovvvoooooo....', '.ovvvvovvvvvoo..', '.ovoovovVVvvvvo.', '.ovvvvvoVVvvvvvo', '..ovvvvvoovvvvvo', 'oooVVVVVVVVVVVo.', 'ovvvvvvvvvvvvo..', '.oooooooooooo...'],
  // The dragon of the logo, for the shape that crosses the moon.
  shape: mirror(['......o....', '......oo...', '.......oooo', '.......oooo', '......ooooo', '......ooooo', '.......oooo', '........ooo', 'o.......ooo', 'oo.....oooo', 'ooo..oooooo', 'ooooooooooo', '.oooooooooo', '..ooooooooo', '...oooooooo', '....ooooooo', '....ooooooo', '.....oooooo', '.....ooo...', '....oooo...']),

  germolo: mirror(['..gg....', '.gGGg...', '..gGGg..', '....gGgo', '...ooogG', '..occccc', '.occcccc', '.occoccc', '.occoccc', '.orccccC', '.oCccccc', '..oCCCCC', '...ooooo', '..oo....']),
  tizzolo: mirror(['.......y', '......yf', '...y.yff', '..yfyfff', '..offfff', '.offRRRR', '.ofRkkkk', 'ofRkokkk', 'ofRkokkk', '.oRkkkkn', '.oofkkkk', '..ooffff', '...oo...']),
  gocciolo: mirror(['.......o', '......oa', '.....oaa', 'n.n.oaaa', '.nnoaaaa', 'nnoaawaa', '.noaaoaa', 'nnoaaoaa', '..oaaaan', '..oAaaaa', '...oAAll', '..oaooll', '..oo..oo']),
  lumeo: mirror(['...o....', '....o...', 'oo...ooo', 'opvo.occ', 'opwvoccc', 'opvvocoC', '.opvoccc', '..opvoyy', '.opvvoyw', '.opwvoyw', '..ovo.oy', '...o...o']),
  muschiotto: mirror(['....gggg', '..ggGGgg', '.ogGtGGG', '.ottttGt', 'otttottt', 'otttottt', 'otTtttnn', '.oTTtttt', 'oooTTTTT', 'otoootoo', '.oo..oo.']),
  glitcho: mirror(['..oooooo', '..oxxxxx', 'x.oxIIII', '..oxIiII', '.xoxIiII', '..oxIIII', '..oxIIIi', 'x.oxxxxx', '...oxxxx', '..o.oooo', '...x..x.']),
  conchillo: mirror(['.....ooo', '...ooddd', '..odddDD', '..oddDdd', '.oddDddd', '.odDdddd', '.ooooooo', 'offofkkk', 'offokokk', '.oookokk', '..ofkkkk', '..oooooo', '..oo.oo.']),
  fungotto: mirror(['...ooooo', '..oKKKKK', '.oKKwwKK', 'oKKKwwKK', 'oKwKKKKK', 'oKKKKKKw', '.ooooooo', '..occccc', '..ococcc', '..ococcc', '..occccn', '..oCcccc', '...ooooo', '...oo...']),
  pietrillo: mirror(['....oo..', '...oio..', '..oiio.o', '.ooiiooo', 'otttottt', 'ottttttt', 'ottwottt', 'ottoottt', 'ottttttt', 'oTTttttt', '.oTTTTTT', '.ooooooo', '.oo..oo.']),
  nevischio: mirror(['....oooo', '..oollll', '.ollwwww', '.olwwwww', 'olwwwwww', 'olwowwww', 'olwowwwn', '.olwwwww', '.oxxxxxx', 'oooxxxxx', 'olwwwwww', '.ollwwww', '..oollll', '...ooooo']),

  // The people of the village. Hair (j J) and clothes (q Q) change with each of them.
  folk: mirror(['..oooo', '.ojjjj', 'ojjjjj', 'ojjJjj', 'ojssss', 'ojsess', 'ojsess', '.ossss', '..oqqq', '.oqqqq', 'osqqqq', 'osQqqq', '.oQqqq', '.oQQQQ']),
  elder: mirror(['..oooo', '.ossss', 'ozssss', 'ozzzss', 'ozsess', 'ozsess', '.ozzss', '.ozzzz', '.oqzzz', 'oqqzzz', 'osqqzz', 'osQqqq', '.oQqqq', '.oQQQQ']),
  fisher: mirror(['...ooo', '..occc', '.occcc', 'oCCCCC', 'oooooo', '.osess', '.osess', '.ozsss', '..ozzz', '.oqqqq', 'osqqqq', 'osQqqq', '.oQqqq', '.oQQQQ']),
  chick: ['...ooo..', '..oyyyo.', '..oyeyoo', 'o.oyyyfo', 'oyoyyyo.', 'oyyyyyo.', '.oyyyo..', '..f.f...'],
};

export const CREATURES = ['germolo', 'lumeo', 'tizzolo', 'muschiotto', 'gocciolo', 'glitcho', 'conchillo', 'fungotto', 'pietrillo', 'nevischio'];

const spriteCache = new Map();
/** The sprite as a small canvas, optionally flipped, in other colours or as a plain silhouette. */
export function sprite(name, { flip = false, shade = '', swap } = {}) {
  const key = name + flip + shade + (swap ? JSON.stringify(swap) : '');
  if (spriteCache.has(key)) return spriteCache.get(key);
  const rows = SPRITES[name];
  const c = document.createElement('canvas');
  c.width = Math.max(...rows.map((r) => r.length));
  c.height = rows.length;
  const x = c.getContext('2d');
  rows.forEach((row, j) => [...row].forEach((ch, i) => {
    if (ch === '.' || ch === ' ') return;
    x.fillStyle = shade || swap?.[ch] || PALETTE[ch];
    x.fillRect(flip ? c.width - 1 - i : i, j, 1, 1);
  }));
  spriteCache.set(key, c);
  return c;
}
