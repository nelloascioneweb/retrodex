/** The spare sound bank on Android and iPhone: next to the games, in the app's own files. */
import { Directory, File, Paths } from 'expo-file-system';
import { Platform } from 'react-native';

import { getGamesDirectory } from '../../../modules/retrodex-engine';
import { type Disk, needsSpare, SPARE_SOUND, setLoadPath, setSpare } from './core';

const uri = (path: string) => 'file://' + path.split('/').map(encodeURIComponent).join('/');
const plain = (address: string) => decodeURIComponent(address.replace(/^file:\/\//, '')).replace(/\/+$/, '');

const disk: Disk = {
  list(dir) {
    const d = new Directory(uri(dir));
    if (!d.exists) return [];
    return d.list().map((e) => plain(e.uri).split('/').pop() + (e instanceof Directory ? '/' : ''));
  },
  read(file) {
    const f = new File(uri(file));
    return f.exists ? f.textSync() : null;
  },
  write(file, text) {
    const f = new File(uri(file));
    f.create({ intermediates: true, overwrite: true });
    f.write(text);
  },
};

/** The app's own folder: files/ on Android, Library/Application Support/retrodex/ on iPhone. */
function base(): string {
  if (Platform.OS === 'android') return plain(Paths.document.uri);
  const games = getGamesDirectory();
  if (!games) throw new Error('No engine');
  return games.replace(/\/games\/?$/, '');
}
const folder = () => base() + '/soundfont';
const bank = () => new File(uri(folder() + '/' + SPARE_SOUND.file));

export async function ready(): Promise<boolean> {
  const f = bank();
  return f.exists && f.size === SPARE_SOUND.size;
}

export const needs = async (game: string) => needsSpare(disk, game);

/** Written under another name until it is complete and checked. */
export async function get(): Promise<void> {
  if (await ready()) return;
  new Directory(uri(folder())).create({ intermediates: true, idempotent: true });
  const part = new File(uri(folder() + '/' + SPARE_SOUND.file + '.part'));
  try {
    await File.downloadFileAsync(process.env.EXPO_PUBLIC_SOUND_URL || SPARE_SOUND.url, part, { idempotent: true });
    if (part.size !== SPARE_SOUND.size || (await part.digest('SHA-256')).toLowerCase() !== SPARE_SOUND.sha256)
      throw new Error('Wrong file');
    await part.move(bank());
  } catch (e) {
    if (part.exists) part.delete();
    throw e;
  }
}

/** Right before a game starts. */
export function prepare(game: string): void {
  const saves = base() + '/saves/' + game.split('/').filter(Boolean).pop();
  // Old Android versions kept all saves together: the first start of a game
  // takes them, as long as its own folder is not there yet (installSaveDir).
  if (
    Platform.OS === 'android' &&
    !new Directory(uri(saves)).exists &&
    disk.list(base()).some((n) => /\.(rx|rv)data2?$/i.test(n))
  )
    return;
  if (Platform.OS === 'android') setLoadPath(disk, saves, game);
  setSpare(disk, saves, needsSpare(disk, game) ? folder() + '/' + SPARE_SOUND.file : null);
}
