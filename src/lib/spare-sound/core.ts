/**
 * The spare sound bank. MIDI music needs a file with the instruments (a
 * SoundFont). Most games ship their own; for the others Windows played it with
 * its own bank, and in Retrodex they were silent. This one is downloaded once,
 * only when an installed game needs it, and shared by all games.
 *
 * Plain functions used by the phones (index.ts) and by the Windows app
 * (desktop/src/engine.ts). The game never waits for any of this.
 */
export const SPARE_SOUND = {
  // The author asks to host a copy instead of linking to his files.
  url: 'https://github.com/nelloascioneweb/retrodex/releases/download/soundfont-1/GeneralUser-GS-2.0.3.sf2',
  file: 'GeneralUser-GS-2.0.3.sf2',
  size: 32_319_396,
  sha256: '9575028c7a1f589f5770fccc8cff2734566af40cd26ed836944e9a5152688cfe',
};

/** What the checks need from a disk. Paths use "/". */
export type Disk = {
  /** Names in a folder, folders with a final "/"; empty when it does not exist. */
  list(dir: string): string[];
  /** Null when it does not exist. */
  read(file: string): string | null;
  write(file: string, text: string): void;
};

/** Finds a file whatever the case of its letters, as the engine does. */
function find(disk: Disk, dir: string, path: string): boolean {
  const parts = path.replaceAll('\\', '/').split('/').filter((p) => p && p !== '.');
  let at = dir;
  for (const [i, part] of parts.entries()) {
    const want = (part + (i < parts.length - 1 ? '/' : '')).toLowerCase();
    const hit = disk.list(at).find((n) => n.toLowerCase() === want);
    if (!hit) return false;
    at += '/' + hit.replace(/\/$/, '');
  }
  return parts.length > 0;
}

/** An mkxp.json without its comments. */
const bare = (json: string) =>
  json.replace(/("(?:[^"\\]|\\.)*")|\/\/[^\r\n]*|\/\*[\s\S]*?\*\//g, (_, text?: string) => text ?? '');

/** The bank set in an mkxp.json, which may contain comments. */
export function bankIn(json: string): string | null {
  const m = /"midiSoundFont"\s*:\s*("(?:[^"\\]|\\.)*")/.exec(bare(json));
  try {
    return m ? (JSON.parse(m[1]) as string) || null : null;
  } catch {
    return null;
  }
}

const isAbsolute = (path: string) => /^([/\\]|[a-z]:)/i.test(path);

function hasMidi(disk: Disk, dir: string, depth = 0): boolean {
  const names = disk.list(dir);
  if (names.some((n) => /\.midi?$/i.test(n))) return true;
  return depth < 3 && names.some((n) => n.endsWith('/') && hasMidi(disk, dir + '/' + n.slice(0, -1), depth + 1));
}

/** True for a game with MIDI music and no bank of its own. */
export function needsSpare(disk: Disk, game: string): boolean {
  const audio = disk.list(game).find((n) => n.toLowerCase() === 'audio/');
  if (!audio) return false;
  const own = bankIn(disk.read(game + '/mkxp.json') ?? '');
  // An absolute path is a bank of the author's own computer.
  if (own && !isAbsolute(own) && find(disk, game, own)) return false;
  return hasMidi(disk, game + '/' + audio.slice(0, -1));
}

function save(disk: Disk, file: string, conf: Record<string, unknown>): void {
  // Plain ASCII, because the engine guesses the encoding: a single accent (a
  // Windows user called Niccolò) may be read as something else.
  const json = JSON.stringify(conf, null, 2);
  disk.write(file, json.replace(/[\u0080-\uffff]/g, (c) => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0')));
}

/**
 * Tells the engine to use the spare bank, or no longer, in the mkxp.json of
 * the game's save folder (read after the game's own, which stays as it is).
 * The file with the bank may still be on its way: the engine opens it at the
 * first MIDI, and without it the music is silent.
 */
export function setSpare(disk: Disk, saves: string, bank: string | null): void {
  const file = saves + '/mkxp.json';
  const text = disk.read(file);
  const now = bankIn(text ?? '');
  // A bank chosen by the player stays.
  if (now && !now.endsWith(SPARE_SOUND.file)) return;
  if (now === bank) return;
  let conf: Record<string, unknown>;
  try {
    conf = JSON.parse(text ?? '{}') as Record<string, unknown>;
  } catch {
    return; // Written by hand, with comments.
  }
  delete conf.midiSoundFont;
  if (bank) conf.midiSoundFont = bank;
  save(disk, file, conf);
}

/**
 * Engines before 0.1.19 on Android: in a folder with an accent ("Ópalo V2.10")
 * the first require called itself until the stack ended, and on some phones the
 * game closed at the start. The same folder given here as the place of the scripts reaches
 * Ruby as plain bytes, with nothing to convert. For the game nothing changes:
 * without this setting the engine uses the game's folder too.
 */
export function setLoadPath(disk: Disk, saves: string, game: string): void {
  if (/^[\x00-\x7f]*$/.test(game)) return;
  // Set by the game's author: it already goes that way.
  if (/"rubyLoadpath"\s*:/.test(bare(disk.read(game + '/mkxp.json') ?? ''))) return;
  const file = saves + '/mkxp.json';
  let conf: Record<string, unknown>;
  try {
    conf = JSON.parse(disk.read(file) ?? '{}') as Record<string, unknown>;
  } catch {
    return; // Written by hand, with comments.
  }
  const now = conf.rubyLoadpath;
  const name = game.split('/').filter(Boolean).pop();
  // Ours, from when the game was in another place.
  const old = Array.isArray(now) && now.length === 1 && now[0] !== game && String(now[0]).endsWith('/' + name);
  if (now !== undefined && !old) return;
  save(disk, file, { ...conf, rubyLoadpath: [game] });
}

/** Pauses before trying a failed download again; then at the next occasion. */
const PAUSES = [5_000, 30_000, 120_000];

/** Runs one download at a time, trying again for a while. Never rejects. */
export function downloader(get: () => Promise<void>, wait = (ms: number) => new Promise<void>((r) => setTimeout(r, ms))) {
  let running: Promise<boolean> | null = null;
  return (): Promise<boolean> =>
    (running ??= (async () => {
      for (let i = 0; ; i++) {
        try {
          await get();
          return true;
        } catch {
          if (i >= PAUSES.length) return false;
          await wait(PAUSES[i]);
        }
      }
    })().finally(() => (running = null)));
}
