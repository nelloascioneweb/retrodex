# The ground of the map, pixel by pixel

Runs a game's own CustomTilemap script outside the game, on its real maps, as
it is and with Retrodex's change (win32_wrap.rb, section retrodex-map-layer),
and prints a digest of every picture: the two lists have to be the same. It
also counts the copies made in each frame. No game file goes in the repository.

    ruby bench.rb orig game.json > a; ruby bench.rb new game.json > b; diff a b

`game.json`: `scripts` (the game's script files, in order), `map`, `tilesets`
(their .rxdata), `graphics` (the folder with Tilesets and Autotiles); and, when
needed, `size` ([w, h]), `rate`, `steps`, `before` and `after` (Ruby code).
