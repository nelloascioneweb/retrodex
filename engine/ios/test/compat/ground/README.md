# The ground of the map, pixel by pixel

Runs a game's own CustomTilemap script outside the game, on its real maps, as
it is and with Retrodex's change (win32_wrap.rb, section retrodex-map-layer),
and prints a digest of every picture: the two lists have to be the same. It
also counts the copies made in each frame. No game file goes in the repository.

    ruby bench.rb orig game.json > a; ruby bench.rb new game.json > b; diff a b

`game.json`: `scripts` (the game's script files, in order), `map`, `tilesets`
(their .rxdata), `graphics` (the folder with Tilesets and Autotiles); and, when
needed, `size` ([w, h]), `rate`, `steps`, `before` and `after` (Ruby code).

A whole game at once, on its widest maps, the ones with most moving tiles and
the ones with most reflecting water:

    ruby game.rb game.json            # or: ruby game.rb game.json 12 34

with `data` (the folder of Map*.rxdata) in place of `map` and `tilesets`; `args`
for what CustomTilemap.new takes after the viewport ("tileset" is the map's
tileset) and `only` for scripts to be read for that class alone. `PRELOAD` and
`JOBS` can be set.

Two differences that are the game's own, not ours:
- semi-transparent ground on maps over 100 tiles gets darker and darker in the
  original, which paints it over itself. `SOLID=1` makes every tile solid: the
  two then have to match.
- Fire Ash forgets which moving tiles it has kept, and shows old ones for a few
  frames; without the `@visibleAutotileIds = {}` line in refreshLayer0 its own
  pictures match ours.

`MAX_TEX` is the largest picture the pretended GPU takes (8192 when not given):
games that fold their tall tilesets have to show the same ground with any value.

`skip` (every how many steps the game jumps 12 frames, as on a slow phone or
after a wait) can make the two differ. `ruby bench.rb fresh game.json` draws the
whole ground again from the map in every frame, and says which one is right.
