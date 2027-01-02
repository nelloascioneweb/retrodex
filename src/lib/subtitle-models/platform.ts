/** The languages of the subtitles on the phones: Subtitles.java and RetrodexSubtitles.mm read the same folder. */
import { Directory, File, Paths } from 'expo-file-system';

import { fileOf, MODELS, urlOf } from './core';

const folder = () => new Directory(Paths.document, 'subtitles', 'models');
const model = (pair: string) => new File(folder(), fileOf(pair));

export function has(pair: string): boolean {
  const file = model(pair);
  return file.exists && file.size === MODELS[pair].size;
}

/** Written under another name until it is complete and checked. */
export async function get(pair: string): Promise<void> {
  if (has(pair)) return;
  folder().create({ intermediates: true, idempotent: true });
  const part = new File(folder(), fileOf(pair) + '.part');
  try {
    await File.downloadFileAsync(urlOf(pair, process.env.EXPO_PUBLIC_SUBTITLES_URL), part, { idempotent: true });
    if (part.size !== MODELS[pair].size || (await part.digest('SHA-256')).toLowerCase() !== MODELS[pair].sha256) throw new Error('Wrong file');
    const old = model(pair);
    if (old.exists) old.delete();
    await part.move(model(pair));
  } catch (e) {
    if (part.exists) part.delete();
    throw e;
  }
}
