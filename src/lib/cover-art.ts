import AsyncStorage from '@react-native-async-storage/async-storage';

import { canManageArt, downloadArt, type InstalledGame } from '../../modules/retrodex-engine';

/**
 * Cover art from SteamGridDB (community artwork, the same source used by
 * Playnite and LaunchBox). Images are downloaded to the phone, never hosted
 * by Retrodex. Calls go through Retrodex's Supabase function "retrodex-steamgriddb"
 * (supabase/functions/retrodex-steamgriddb), which holds the API key: the key is never
 * inside the app.
 */
const PROXY = 'https://ycwtscqmegwdqnyuhpvk.supabase.co/functions/v1/retrodex-steamgriddb';
const STATE_KEY = 'retrodex.coverArt.v2';
/** Wait this long before searching again for a game that had no art. */
const RETRY_MS = 3 * 24 * 3600 * 1000;

type Image = { url: string; width: number; height: number; author?: { name?: string } };
/**
 * none: when SteamGridDB last answered that it has nothing for the game. (Up to
 * 0.2.23 it was "tried", also set by a failed attempt of the user: not read any more.)
 */
type ArtEntry = { index?: number; none?: number; id?: number };
type ArtState = Record<string, ArtEntry>;

export function onlineArtAvailable(): boolean {
  return canManageArt();
}

async function api<T>(path: string): Promise<T[]> {
  const res = await fetch(`${PROXY}?path=${encodeURIComponent(path)}`);
  if (!res.ok) throw new Error(`SteamGridDB: HTTP ${res.status}`);
  const body = (await res.json()) as { success: boolean; data?: T[] };
  return body.success && Array.isArray(body.data) ? body.data : [];
}

/** Search terms for a game title: as written, then without the "Pokémon" prefix. */
function searchTerms(title: string): string[] {
  const clean = title.replace(/[_]+/g, ' ').replace(/\s+/g, ' ').trim();
  const accented = clean.replace(/^pokemon\b/i, 'Pokémon');
  const short = clean.replace(/^pok[eé]mon\s*[:\-–]?\s*/i, '').trim();
  const plain = short.replace(/[^\p{L}\p{N}\s]/gu, ' ').replace(/\s+/g, ' ').trim();
  return [...new Set([clean, accented, short, plain].filter((t) => t.length > 1))];
}

/** Lowercase words without accents, punctuation and the "pokemon" prefix. */
function words(text: string): string[] {
  return text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .split(' ')
    .filter((w) => w && w !== 'pokemon');
}

/**
 * True when every word searched for appears in the result's name (spaces
 * ignored, so "ReUnion" matches "Re:Union DX"). Stops automatic searches
 * from taking an unrelated first result ("Projet Reunion" → "Projet Océara").
 */
export function nameMatches(term: string, name: string): boolean {
  const wanted = words(term);
  const found = words(name).join('');
  return wanted.length > 0 && wanted.every((w) => found.includes(w));
}

/**
 * SteamGridDB game id: the one the user chose, else the first result for the
 * title in Game.ini, then for the folder name (some games have an internal
 * title that differs from their public name, e.g. Re:Union is "Projet Reunion").
 */
async function findGameId(game: InstalledGame, chosen?: number): Promise<number | null> {
  if (chosen) return chosen;
  const title = game.title.replace(/ (beta|alpha)\d+[a-z]?\b/i, '');
  const names = [title, game.folder.replace(/[._-]+/g, ' ').replace(/\bv?\d+(\.\d+)+\b/gi, '')];
  for (const term of [...new Set(names.flatMap(searchTerms))]) {
    const results = await api<{ id: number; name: string }>(
      `/search/autocomplete/${encodeURIComponent(term)}`
    );
    console.log(
      `[Retrodex] cover search "${term}": ${results.slice(0, 3).map((r) => `${r.name} (${r.id})`).join(', ') || 'nothing'}`
    );
    const match = results.find((r) => nameMatches(term, r.name));
    if (match) return match.id;
  }
  return null;
}

const FILTERS = 'types=static&nsfw=false&humor=false&epilepsy=false';
const isWide = (i: Image) => i.width > i.height;

/** The index-th choice (wrapping) of each kind: [hero, grid] for the Library. */
async function pickArt(gameId: number, index: number): Promise<{ hero?: Image; grid?: Image }> {
  const [heroes, grids] = await Promise.all([
    api<Image>(`/heroes/game/${gameId}?${FILTERS}`),
    api<Image>(`/grids/game/${gameId}?${FILTERS}`),
  ]);
  const wideGrids = grids.filter(isWide);
  const tallGrids = grids.filter((g) => !isWide(g));
  // Featured game: wide banner first. Cartridges (4:3 thumbnails): wide
  // cover first, then the banner, and a tall box art only as a last resort.
  const heroChoices = [...heroes, ...wideGrids, ...tallGrids];
  const gridChoices = [...wideGrids, ...heroes, ...tallGrids];
  const at = (list: Image[]) => (list.length ? list[index % list.length] : undefined);
  return { hero: at(heroChoices), grid: at(gridChoices) };
}

async function loadState(): Promise<ArtState> {
  try {
    return JSON.parse((await AsyncStorage.getItem(STATE_KEY)) ?? '{}') as ArtState;
  } catch {
    return {};
  }
}

/** Read again each time: another search may have ended in the meantime. */
async function remember(path: string, news: ArtEntry) {
  const state = await loadState();
  await AsyncStorage.setItem(STATE_KEY, JSON.stringify({ ...state, [path]: { ...state[path], ...news } }));
}

const credit = (i?: Image) => (i?.author?.name ? `${i.author.name} · SteamGridDB` : 'SteamGridDB');

/**
 * Downloads the index-th art choice for a game. Resolves true if something
 * was saved, false if the game or its art is not on SteamGridDB. Throws on
 * network or storage errors.
 */
async function fetchArt(game: InstalledGame, index: number, chosen?: number): Promise<boolean> {
  const id = await findGameId(game, chosen);
  if (id == null) return false;
  const { hero, grid } = await pickArt(id, index);
  let saved = false;
  if (hero) saved = !!(await downloadArt(game.path, 'hero', hero.url, credit(hero))) || saved;
  if (grid) saved = !!(await downloadArt(game.path, 'grid', grid.url, credit(grid))) || saved;
  return saved;
}

/**
 * Downloads art for games that have none yet (one search per game, retried
 * after a few days if nothing was found). Resolves true if any art was saved.
 */
export async function fetchMissingArt(games: InstalledGame[]): Promise<boolean> {
  if (!onlineArtAvailable()) return false;
  const state = await loadState();
  let changed = false;
  for (const game of games) {
    if (game.heroArt || game.gridArt) continue;
    const entry = state[game.path];
    if (entry?.none && Date.now() - entry.none < RETRY_MS) continue;
    const index = entry?.index ?? 0;
    try {
      const saved = await fetchArt(game, index, entry?.id);
      changed = saved || changed;
      // Wait before searching again only when SteamGridDB has nothing for
      // this game; after an error (no network…) try again next time.
      await remember(game.path, { none: saved ? undefined : Date.now() });
    } catch (e) {
      console.warn('[Retrodex] cover art', game.title, e);
    }
  }
  return changed;
}

/** Replaces a game's downloaded art with the next choice on SteamGridDB. */
export async function nextArt(game: InstalledGame): Promise<boolean> {
  const entry = (await loadState())[game.path];
  const index = (entry?.index ?? 0) + 1;
  // After an error nothing is remembered: the automatic search must try again.
  const saved = await fetchArt(game, index, entry?.id);
  await remember(game.path, { index, none: saved ? undefined : Date.now() });
  return saved;
}

/**
 * Looks the game up on SteamGridDB by a name typed by the user, or by a
 * SteamGridDB link (…/game/<id>), and downloads its art. Resolves the name
 * of the game found, or null if nothing was found.
 */
export async function searchArt(game: InstalledGame, query: string): Promise<string | null> {
  const text = query.trim();
  if (!text) return null;
  let id: number | null = null;
  let name: string | null = null;
  const link = text.match(/steamgriddb\.com\/game\/(\d+)/i) ?? text.match(/^(\d+)$/);
  if (link) {
    id = Number(link[1]);
    name = `SteamGridDB ${id}`;
  } else {
    const results = await api<{ id: number; name: string }>(`/search/autocomplete/${encodeURIComponent(text)}`);
    console.log(`[Retrodex] cover search "${text}": ${results.slice(0, 3).map((r) => `${r.name} (${r.id})`).join(', ') || 'nothing'}`);
    // Typed by the user: prefer a result that contains their words.
    const pick = results.find((r) => nameMatches(text, r.name)) ?? results[0];
    if (pick) {
      id = pick.id;
      name = pick.name;
    }
  }
  if (id == null) return null;
  // The choice stays even if the download fails: the automatic search ends it.
  await remember(game.path, { index: 0, id, none: undefined });
  const saved = await fetchArt(game, 0, id);
  if (!saved) await remember(game.path, { none: Date.now() });
  return saved ? name : null;
}

/** Cover for the featured game: picked by the user, then downloaded, then the game's title screen. */
export function heroCover(game: InstalledGame): string | undefined {
  return game.customArt ?? game.heroArt ?? game.gridArt ?? game.cover;
}

/** Cover for a cartridge. */
export function cartridgeCover(game: InstalledGame): string | undefined {
  return game.customArt ?? game.gridArt ?? game.heroArt ?? game.cover;
}

/** Credit line for the downloaded art shown on the featured game, if any. */
export function heroCredit(game: InstalledGame): string | undefined {
  if (game.customArt) return undefined;
  if (game.heroArt) return game.heroCredit;
  if (game.gridArt) return game.gridCredit;
  return undefined;
}
