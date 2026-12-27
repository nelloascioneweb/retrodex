// Proxy to the SteamGridDB API for Retrodex cover art, so the API key stays
// on the server (secret STEAMGRIDDB_KEY) and never ships inside the app.
// Only the three read-only calls the app needs are allowed:
//   GET ?path=/search/autocomplete/<term>
//   GET ?path=/heroes/game/<id>?<filters>
//   GET ?path=/grids/game/<id>?<filters>
// Deployed without JWT verification (the app has no user accounts).
// The app for Windows and Mac is a web page: it can read an answer, errors too,
// only if the answer says that every page may (Access-Control-Allow-Origin).
const API = 'https://www.steamgriddb.com/api/v2';
const ALLOWED = /^\/(search\/autocomplete\/[^/?#]{1,200}|(heroes|grids)\/game\/\d{1,10}(\?[\w=&,.%-]{0,300})?)$/;
const ANY_PAGE = { 'Access-Control-Allow-Origin': '*' };

Deno.serve(async (req) => {
  if (req.method !== 'GET') return new Response('Method not allowed', { status: 405, headers: ANY_PAGE });
  const path = new URL(req.url).searchParams.get('path') ?? '';
  if (!ALLOWED.test(path)) return new Response('Not allowed', { status: 400, headers: ANY_PAGE });
  const key = Deno.env.get('STEAMGRIDDB_KEY');
  if (!key) return new Response('Not configured', { status: 503, headers: ANY_PAGE });
  const res = await fetch(`${API}${path}`, { headers: { Authorization: `Bearer ${key}` } });
  return new Response(await res.text(), {
    status: res.status,
    headers: { ...ANY_PAGE, 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=3600' },
  });
});
