// Links and icons used both by the pages and in the browser.
export const REPO = 'https://github.com/nelloascioneweb/retrodex';
export const PLAY = 'https://play.google.com/store/apps/details?id=io.github.nelloascioneweb.retrodex';
/** The number after "id" is Retrodex's own on the App Store. The checks stop the build until it is there. */
export const APP_STORE = 'https://apps.apple.com/app/id6849369371';
/** Italian pages open the Italian store; without a country Apple picks the visitor's own. */
export const appStore = (lang) => (lang === 'it' ? APP_STORE.replace('.com/', '.com/it/') : APP_STORE);
/** The public support address, the same as on Google Play. */
export const MAIL = 'nelloascioneweb@gmail.com';
export const POLICY = `${REPO}/blob/main/docs/privacy-policy.md`;

const DRAWINGS = {
  play: ['............', '.#..........', '.###........', '.#####......', '.#######....', '.#########..', '.#########..', '.#######....', '.#####......', '.###........', '.#..........', '............'],
  apk: ['..#......#..', '...#....#...', '..########..', '.##########.', '.##.####.##.', '.##########.', '............', '.##########.', '.##########.', '.##########.', '.##########.', '..########..'],
  ios: ['..########..', '..#......#..', '..#......#..', '..#......#..', '..#......#..', '..#......#..', '..#......#..', '..#......#..', '..#......#..', '..########..', '..###..###..', '..########..'],
  win: ['............', '.#####.####.', '.#####.####.', '.#####.####.', '.#####.####.', '............', '.#####.####.', '.#####.####.', '.#####.####.', '.#####.####.', '............', '............'],
  mac: ['............', '..########..', '..#......#..', '..#......#..', '..#......#..', '..#......#..', '..#......#..', '..########..', '............', '############', '.##########.', '............'],
};
export function icon(name) {
  const cells = DRAWINGS[name].flatMap((row, y) => [...row.matchAll(/#+/g)].map((m) => `M${m.index} ${y}h${m[0].length}v1h-${m[0].length}z`));
  return `<svg viewBox="0 0 12 12" class="icon" aria-hidden="true" shape-rendering="crispEdges" fill="#160B3A"><path d="${cells.join('')}"/></svg>`;
}

/** The same counter as the app (src/lib/online-players.ts). The key is the public one the app ships with. */
export const COUNTER = { url: 'https://ycwtscqmegwdqnyuhpvk.supabase.co/rest/v1/rpc/retrodex_online', key: 'sb_publishable_EEne7_2f4HuOAM813AmDdA_LvNPrCsx' };
