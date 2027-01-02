/**
 * The languages of the subtitles: Mozilla's models for Firefox Translations
 * (MPL-2.0), one file for each direction, to or from English. They are not in
 * the app: one is downloaded the first time that a game with the subtitles on
 * needs it, then it is shared by all games and works without a network.
 *
 * Plain functions used by the phones (platform.ts) and by the app for
 * computers (desktop/src/engine.ts).
 */
export type Model = { size: number; sha256: string };

const AT = 'https://github.com/nelloascioneweb/retrodex/releases/download/subtitles-1/';

/** gzip of three sizes (uint32), then model, lex and vocab. Another version is another name. */
export const MODELS: Record<string, Model> = {
  enit: { size: 26_454_941, sha256: '8fca8ef6f2c3faec8e75f7366554ae5d00a0ff6953a31f6857320e2dfd75e881' },
  enes: { size: 25_312_412, sha256: '016ace493f2003bfe19cd6569fbba925d1d56f392d4d73e47508438b0fe8e254' },
  enfr: { size: 25_692_853, sha256: '2b7c24e38962775cfd0fd77977a6507f5a6a7fe598fca9c3651b3d8d006e6945' },
  iten: { size: 26_169_175, sha256: 'ffec5b7e538be6a64525ac8a6853508b92d63be21a0423cc2ee0fbf8d7bc38b7' },
  esen: { size: 26_173_706, sha256: '036693abecd7d00dd8ced316a61fe3ef12c7230a38cc2d50b2e3ba5c802444a0' },
  fren: { size: 26_169_166, sha256: '4fb83aae9e162f7515727feb2f986e0459889ecfa5d3045c0f46d7610e8c90ea' },
};

export const fileOf = (pair: string) => `${pair}-1.bin.gz`;
export const urlOf = (pair: string, at = AT) => at + fileOf(pair);

/** From one language to another: one model, or two through English. */
export function pairsOf(from: string, to: string): string[] {
  const pairs = from === 'en' || to === 'en' ? [from + to] : [from + 'en', 'en' + to];
  return pairs.every((p) => MODELS[p]) ? pairs : [];
}

/** Megabytes to download, for the words that ask. */
export const weightOf = (pairs: string[]) => Math.round(pairs.reduce((sum, p) => sum + MODELS[p].size, 0) / 1e6);
