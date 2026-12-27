# Drawing work of a game, measured without a phone

Runs a real game in the Windows engine with the preload in the way it has on phones,
takes over at the title and does four things: walks (`camminata`, 480 frames), enters six
maps of different sizes (`cambio`), opens the menus (`menu`) and fights a whole battle
with real key presses (`lotta`, 900 frames). In the games with the "Fancy Badges" scene and
its pictures it also plays the badge turning around (`medaglia`); a game without them has no
such part, and that is not a failure. It counts copies, new pictures, pixels read
after a change, changes of target and text in each frame, and turns them into milliseconds
with the costs measured on an iPad 2022 and an iPhone 14 (table at the top of `parts.rb`).

    ENGINES="engine-a engine-b" PRELOAD=modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb \
      bash engine/test/perf/all.sh GAMES OUT

GAMES holds one folder per game, always a copy: game files never go into the repository.
A few games are told by their folder name: xeno, tgom, gadir, afri, pz, uran, ties, fireash.
A part is `PESANTE` (heavy) when a frame takes more than half of its time on average, when
more than 1 in 20 go over it, or when more than 1 in 20 have over 300 copies or 4 new
pictures; entering a map, when its worst frame takes over 100 ms. A part that did not run
(`NON PARTITA`) counts as failed. Under each heavy part: the scripts and lines that cost most.

What it does not see: the time of the scripts themselves, what the graphics chip does
afterwards, copies from pictures larger than the chip's limit (much dearer than counted).
Known: Uranium's trainer card stops on a value the made-up trainer lacks. A new game may
need a line in `all.sh` (frames at the title); look at OUT/game/qa/game/fatal.txt first.

Comparing pictures of two preloads (a checksum of the screen every 10 frames) needs a second
run of each one first: a difference counts only where two equal runs agree. Indigo, Re:Union
and Copper change from one run to the next almost everywhere, so there the comparison says
little: look at the pictures. Insurgence draws the trainer's number and the Pokémon's HP by
lot. Call `GC.start` before `lotta`: this test cuts the menu short, and what is left of it
goes away only when Ruby cleans its memory, at a different moment with each preload.
