/**
 * Finds the newest Retrodex among the releases on GitHub. Plain functions,
 * tried by desktop/test/releases.test.mjs.
 */
const RELEASES_URL = 'https://api.github.com/repos/nelloascioneweb/retrodex/releases';
/** Release tags of the app: "v0.2.9" or "0.2.9" (engine releases are "engine-…"). */
const APP_TAG = /^v?(\d+)\.(\d+)\.(\d+)$/;

export type GitHubRelease = {
  tag_name: string;
  html_url: string;
  body: string | null;
  draft: boolean;
  prerelease?: boolean;
  assets: { name: string; size: number; browser_download_url: string }[];
};
type Asset = GitHubRelease['assets'][number];

function parseVersion(v: string): number[] | null {
  const m = APP_TAG.exec(v.trim());
  return m ? [Number(m[1]), Number(m[2]), Number(m[3])] : null;
}

export function isNewerVersion(candidate: string, current: string): boolean {
  const a = parseVersion(candidate);
  const b = parseVersion(current);
  if (!a || !b) return false;
  for (let i = 0; i < 3; i++) if (a[i] !== b[i]) return a[i] > b[i];
  return false;
}

/** The newest of these releases that has a file of the wanted kind (".apk", ".exe", ".dmg"). */
function pick(releases: GitHubRelease[], wanted: string): { version: string; release: GitHubRelease; asset: Asset } | null {
  let best: ReturnType<typeof pick> = null;
  for (const release of releases) {
    if (release.draft || !parseVersion(release.tag_name)) continue;
    const asset = release.assets.find((a) => a.name.toLowerCase().endsWith(wanted));
    const version = release.tag_name.replace(/^v/, '');
    if (asset && (!best || isNewerVersion(version, best.version))) best = { version, release, asset };
  }
  return best;
}

/**
 * The engines and the corrections for computers are releases too, several a
 * day, and push the app's own down the list: a page of it may hold none. They
 * are all marked as pre-releases, which "latest" skips, so GitHub is asked for
 * that one. The list is only for a version still without this device's file:
 * the one before it may have it.
 */
export async function newestRelease(wanted: string, get: typeof fetch = fetch): Promise<ReturnType<typeof pick>> {
  const ask = async <T>(path: string): Promise<T | null> => {
    const res = await get(RELEASES_URL + path, { headers: { Accept: 'application/vnd.github+json' } });
    if (res.status === 404) return null;
    if (!res.ok) throw new Error(`GitHub releases: HTTP ${res.status}`);
    return (await res.json()) as T;
  };
  // Something between the player and GitHub can answer for it with a 200 and
  // no version in it (report 306): that is not "up to date" either.
  const isRelease = (r: GitHubRelease | null) => typeof r?.tag_name === 'string';
  const latest = await ask<GitHubRelease>('/latest');
  const found = latest && isRelease(latest) ? pick([latest], wanted) : null;
  if (found) return found;
  const list = (await ask<GitHubRelease[]>('?per_page=100')) ?? [];
  const strange = !Array.isArray(list) ? list : !list.every(isRelease) ? list[0] : latest && !isRelease(latest) && !list.length ? latest : null;
  if (strange) throw new Error(`GitHub releases: not an answer of GitHub: ${JSON.stringify(strange).slice(0, 200)}`);
  return pick(list, wanted);
}
