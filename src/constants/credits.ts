/**
 * Whose work Retrodex is made of. The end-of-game roll in Settings shows
 * CREDITS; the list under "Components and licences" shows COMPONENTS, only the
 * ones that are in the app being used. Adding a library to the engine, the
 * emulators or an app means adding it here (versions: emulators/versions.env,
 * engine/handheld/versions.env, .github/workflows/engine*.yml).
 */
export const CREDITS: { role: string; names: string[] }[] = [
  { role: 'settings.creditsIdea', names: ['niohammer'] },
  { role: 'settings.creditsPatches', names: ['itsDEEZ'] },
  { role: 'settings.creditsEngine', names: ['mkxp-z', 'Ancurio · Struma · warmwinter'] },
  { role: 'settings.creditsHandheld', names: ['mGBA', 'endrift'] },
  { role: '', names: ['melonDS', 'Arisotura · melonDS team'] },
  { role: '', names: ['melonDS DS', 'Jesse Talavera'] },
  { role: 'settings.creditsFilters', names: ['xBRZ', 'Zenju · Hyllian · DeSmuME team', 'bsnes · Splendide Imaginarius'] },
  { role: '', names: ['LCD · CRT', 'Filippo Scognamiglio'] },
  { role: 'settings.creditsMidi', names: ['FluidSynth', 'GeneralUser GS · S. Christian Collins'] },
  { role: 'settings.creditsSubtitles', names: ['Firefox Translations · Mozilla', 'Bergamot Translator'] },
  { role: 'settings.creditsCovers', names: ['SteamGridDB'] },
  { role: 'settings.creditsLibraries', names: ['SDL · Ruby', 'OpenAL Soft · FreeType · Xiph.Org', 'libarchive · xdelta · XZ Utils'] },
  { role: 'settings.creditsCode', names: ['Claude'] },
];

export type App = 'android' | 'ios' | 'desktop';

export type Component = {
  name: string;
  by: string;
  license: string;
  url: string;
  /** The apps it is in, when not in all of them. */
  only?: App[];
};

export const COMPONENTS: { group: string; items: Component[] }[] = [
  {
    group: 'settings.creditsEngine',
    items: [
      { name: 'mkxp-z', by: 'Ancurio, Struma, warmwinter', license: 'GPL-2.0+', url: 'https://codeberg.org/warmwinter/mkxp-z' },
      { name: 'Ruby', by: 'Yukihiro Matsumoto', license: 'BSD-2-Clause', url: 'https://www.ruby-lang.org' },
      { name: 'SDL', by: 'Sam Lantinga', license: 'zlib', url: 'https://www.libsdl.org' },
      { name: 'SDL_image, SDL_ttf', by: 'Sam Lantinga', license: 'zlib', url: 'https://github.com/libsdl-org' },
      { name: 'SDL_sound', by: 'Ryan C. Gordon', license: 'zlib', url: 'https://github.com/icculus/SDL_sound' },
      { name: 'PhysicsFS', by: 'Ryan C. Gordon', license: 'zlib', url: 'https://github.com/icculus/physfs' },
      { name: 'OpenAL Soft', by: 'Chris Robinson', license: 'LGPL-2.0+', url: 'https://github.com/kcat/openal-soft' },
      { name: 'FluidSynth', by: 'Peter Hanappe, Tom Moebert', license: 'LGPL-2.1+', url: 'https://www.fluidsynth.org' },
      { name: 'GeneralUser GS', by: 'S. Christian Collins', license: 'GeneralUser GS 2.0', url: 'https://github.com/mrbumpy409/GeneralUser-GS' },
      { name: 'Ogg, Vorbis, Theora', by: 'Xiph.Org Foundation', license: 'BSD-3-Clause', url: 'https://xiph.org' },
      { name: 'FreeType', by: 'The FreeType Project', license: 'FTL', url: 'https://freetype.org' },
      { name: 'Pixman', by: 'freedesktop.org', license: 'MIT', url: 'https://gitlab.freedesktop.org/pixman/pixman' },
      { name: 'libpng', by: 'The PNG Reference Library Authors', license: 'libpng', url: 'http://www.libpng.org/pub/png/libpng.html' },
      { name: 'zlib', by: 'Jean-loup Gailly, Mark Adler', license: 'zlib', url: 'https://zlib.net' },
      { name: 'uchardet', by: 'freedesktop.org', license: 'MPL-1.1', url: 'https://gitlab.freedesktop.org/uchardet/uchardet' },
      { name: 'OpenSSL', by: 'The OpenSSL Project', license: 'Apache-2.0', url: 'https://www.openssl.org', only: ['android', 'desktop'] },
      { name: 'Liberation Sans', by: 'Red Hat', license: 'OFL-1.1', url: 'https://github.com/liberationfonts/liberation-fonts' },
    ],
  },
  {
    group: 'settings.creditsHandheld',
    items: [
      { name: 'mGBA', by: 'endrift', license: 'MPL-2.0', url: 'https://mgba.io' },
      { name: 'melonDS', by: 'Arisotura, melonDS team', license: 'GPL-3.0+', url: 'https://melonds.kuribo64.net' },
      { name: 'melonDS DS', by: 'Jesse Talavera', license: 'GPL-3.0', url: 'https://github.com/JesseTG/melonds-ds' },
      { name: 'LibretroDroid', by: 'Filippo Scognamiglio', license: 'GPL-3.0+', url: 'https://github.com/Swordfish90/LibretroDroid', only: ['android'] },
      { name: 'stb', by: 'Sean Barrett', license: 'MIT', url: 'https://github.com/nothings/stb', only: ['desktop'] },
    ],
  },
  {
    group: 'settings.creditsFilters',
    items: [
      { name: 'xBRZ', by: 'Zenju, Hyllian, DeSmuME team, bsnes contributors, Splendide Imaginarius', license: 'GPL-3.0+', url: 'https://sourceforge.net/projects/xbrz' },
      { name: 'LCD, CRT', by: 'Filippo Scognamiglio (LibretroDroid)', license: 'GPL-3.0+', url: 'https://github.com/Swordfish90/LibretroDroid' },
    ],
  },
  {
    group: 'settings.creditsSubtitles',
    items: [
      { name: 'Bergamot Translator', by: 'Bergamot project, Mozilla', license: 'MPL-2.0', url: 'https://github.com/mozilla/bergamot-translator' },
      { name: 'Firefox Translations models', by: 'Mozilla', license: 'MPL-2.0', url: 'https://github.com/mozilla/firefox-translations-models' },
    ],
  },
  {
    group: 'settings.creditsFiles',
    items: [
      { name: 'xdelta3', by: 'Joshua MacDonald', license: 'GPL-2.0+', url: 'https://github.com/jmacd/xdelta' },
      { name: 'XZ Utils', by: 'The Tukaani Project', license: '0BSD', url: 'https://tukaani.org/xz' },
      { name: 'libarchive', by: 'Tim Kientzle', license: 'BSD-2-Clause', url: 'https://www.libarchive.org', only: ['android', 'ios'] },
      { name: 'Commons Compress', by: 'Apache Software Foundation', license: 'Apache-2.0', url: 'https://commons.apache.org/proper/commons-compress', only: ['android'] },
      { name: 'ZIPFoundation', by: 'Thomas Zoechling', license: 'MIT', url: 'https://github.com/weichsel/ZIPFoundation', only: ['ios'] },
      { name: '7-Zip', by: 'Igor Pavlov', license: 'LGPL-2.1+, unRAR', url: 'https://www.7-zip.org', only: ['desktop'] },
    ],
  },
  {
    group: 'settings.creditsApp',
    items: [
      { name: 'React Native', by: 'Meta', license: 'MIT', url: 'https://reactnative.dev' },
      { name: 'Expo', by: '650 Industries', license: 'MIT', url: 'https://expo.dev' },
      { name: 'Electron', by: 'OpenJS Foundation', license: 'MIT', url: 'https://www.electronjs.org', only: ['desktop'] },
      { name: 'electron-updater', by: 'Vladimir Krivosheev', license: 'MIT', url: 'https://www.electron.build', only: ['desktop'] },
      { name: 'i18next', by: 'i18next', license: 'MIT', url: 'https://www.i18next.com' },
      { name: 'Press Start 2P', by: 'CodeMan38', license: 'OFL-1.1', url: 'https://fonts.google.com/specimen/Press+Start+2P' },
      { name: 'Silkscreen', by: 'Jason Kottke', license: 'OFL-1.1', url: 'https://fonts.google.com/specimen/Silkscreen' },
      { name: 'Jersey 15', by: 'Sarah Cadigan-Fried', license: 'OFL-1.1', url: 'https://fonts.google.com/specimen/Jersey+15' },
    ],
  },
];
