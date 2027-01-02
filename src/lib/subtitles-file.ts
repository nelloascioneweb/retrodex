import { Directory, File, Paths } from 'expo-file-system';

/** Where the phone keeps the switch of a game's subtitles: Subtitles.java and RetrodexSubtitles.mm read the same file. */
const fileOf = (path: string, more = '') =>
  new File(Paths.document, 'subtitles', path.replace(/\/+$/, '').split(/\/files\/|\/retrodex\/(?=games\/)/).pop()!.replace(/[^A-Za-z0-9]/g, '_') + more);

export const canHaveSubtitles = () => true;

export function readSwitch(path: string): string {
  const file = fileOf(path);
  return file.exists ? file.textSync().trim() : '';
}

export const writeSwitch = (path: string, value: string) => write(path, '', value);
/** "es it": from the language of the game to the one of the app. */
export const writePair = (path: string, value: string) => write(path, '.lang', value);

function write(path: string, more: string, value: string): void {
  const folder = new Directory(Paths.document, 'subtitles');
  if (!folder.exists) folder.create({ intermediates: true });
  const file = fileOf(path, more);
  if (!file.exists) file.create();
  file.write(value);
}
