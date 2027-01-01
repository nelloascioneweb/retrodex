/** What GitHub answers about these releases, the newest first: pre-releases are in the list, a page at a time, and never the latest. */
export function github(url, releases) {
  const { pathname, searchParams } = new URL(url);
  if (!pathname.endsWith('/latest')) return { status: 200, json: releases.slice(0, Number(searchParams.get('per_page') ?? 30)) };
  const latest = releases.find((r) => !r.draft && !r.prerelease);
  return latest ? { status: 200, json: latest } : { status: 404, json: { message: 'Not Found' } };
}
