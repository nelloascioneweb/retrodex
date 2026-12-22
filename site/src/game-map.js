// The places of the little game, drawn as text: one character is one tile of 16 pixels.
//   . ground   = path     # tree      A snowy tree   M rock wall   ~ water    P planks
//   " tall grass   , flowers   f mushrooms   T palm   o rock   C column   | fence
//   i ice      * coin     H W a = under a house, the fountain, the statue (solid)
//   k b p t   = shelf, bed, plant, table   r rug   w wall   D way in   X way out   G gate
const beach = [
  '~~~~~~~~~~~~~~~~~#######',
  '~~~~~~~~~~~......*..T.##',
  '~~~~~~~~~..T........,..#',
  '~~PPPPPPP......o........',
  '~~PPPPPPP===============',
  '~~~~~~~~~...............',
  '~~~~~~~~..*....T...o...#',
  '~~~~~~~..........o...*.#',
  '~~~~~~~~~..T......T..###',
];
const village = [
  '######################################',
  '#..HHHH..,....HHHH.......HHHH....,..##',
  '...HHHH.......HHHH..,....HHHH.........',
  '...HHHH.*.....HHHH.......HHHH.........',
  '======================================',
  '...,......======.........,........*...',
  '.|||||||..=WWWW=..,...........""""""..',
  '.|.....|..=WWWW=..#.......*...""""""#.',
  '.|.....|..======..........,....""""".#',
];
const forest = [
  '####################################',
  '~~#..###..#....##..""""..#..####*.##',
  '~~..#.*.#....#....#""""....#..##.###',
  '~~,....#...o....#.......#......#..#.',
  'PP==================================',
  '~~..#......,.#.....#..f....#..,.....',
  '~~.""""..#......#.....ffff.....#....',
  '~~.""""#..*..#...,..#..ff..#..*...#.',
  '~~##..###.#..##.#.####...####.###..#',
];
const ruins = [
  '###MMMMMMMMMMMMMMMMMMMMMMMMMMM',
  '#..MMMMMMMMMMMMMMMMMMMMMMMMMMM',
  '...MMMMMMMMMMMDMMMMMMMMMMMMMMM',
  '....C..*.C.......C...C...o....',
  '==============================',
  '..C......,..C.....C......,....',
  '.....o........aa......C...*...',
  '..*....C......aa..o.......o...',
  '#..o....,...o........C..o...##',
];
const snow = [
  'MMMMMMMMAAAAAAAAAAAAAMMMMMMMMMMMMM',
  'MMMMMMMM...A...*..A..MMMMMMMMMMMMM',
  'MMMMDMMM.A....A......MMMMMMMMMMMMM',
  '..A...............A..............A',
  '=============================....A',
  '......A.......A........*.........A',
  '.A......iiiii....A..............AA',
  '...*..A.iiiii..A.......A..A.A..AAA',
  'AA..A...A..A..AA.AAAA.AAAAAAAAAAAA',
];
const ORDER = [['beach', beach], ['village', village], ['forest', forest], ['ruins', ruins], ['snow', snow]];

export const ZONES = [];
let from = 0;
for (const [name, rows] of ORDER) { ZONES.push({ name, from, to: from + rows[0].length }); from += rows[0].length; }
/** The column of a zone's own column. */
export const at = (zone, c) => ZONES.find((z) => z.name === zone).from + c;

export const MAPS = {
  world: { rows: beach.map((_, i) => ORDER.map(([, z]) => z[i]).join('')) },
  cave: {
    dark: true, ground: 'cave', back: [at('ruins', 14), 3],
    rows: [
      'MMMMMMMMMMMMMMMMMMMM',
      'MMMMMMMM....MMMMMMMM',
      'MMMMMMMM....MMMMMMMM',
      'MMMMMMMMMGGMMMMMMMMM',
      'MM......M..M....*.MM',
      'M....o.............M',
      'M..*.....~~~~...o..M',
      'M........~~~~......M',
      'MM..o..............M',
      'MMM.....*....o...MMM',
      'MMMMMMMM....MMMMMMMM',
      'MMMMMMMMMXXMMMMMMMMM',
    ],
  },
  // Seven slides from the way in to the crystal: change a rock and it may have no way through.
  grotto: {
    ground: 'snow', back: [at('snow', 4), 3],
    rows: [
      'MMMMMMMMMMMMMM',
      'MMMMMM...MMMMM',
      'MMMMMM...MMMMM',
      'MMMMMMM.MMMMMM',
      'Miioiiiiiiioi' + 'M',
      'Mooiiiiioioii' + 'M',
      'Miiiiiioiiiii' + 'M',
      'Miiiiiiiiiiio' + 'M',
      'Miiioiiiiiiii' + 'M',
      'Moiiiiiiiiiii' + 'M',
      'Miiiiiiiiiioi' + 'M',
      'Miooiiiiiiiii' + 'M',
      'MMMMMM...MMMMM',
      'MMMMMMMXMMMMMM',
    ],
  },
  home: {
    ground: 'wood', back: [at('village', 5), 4],
    rows: ['wwwwwwwwww', 'wwwwwwwwww', 'kk..p...bb', '........bb', '..rrrr....', '..rrrr..tt', 'p........*', 'wwwwXXwwww'],
  },
};

export const SOLID = new Set('#AM~ToC|HWakbptwG');
