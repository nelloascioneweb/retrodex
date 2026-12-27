#!/bin/bash
# All the games: perf/all.sh GAMES_DIR OUT_DIR [game...]   (PRELOAD as in run.sh)
# ENGINES = one or two copies of the engine's folder, separated by a space: one game at a
# time in each. More than two can use up the graphics driver's memory (blank pictures).
here=$(cd "$(dirname "$0")" && pwd); games=$(cd "$1" && pwd); mkdir -p "$2"; out=$(cd "$2" && pwd); shift 2
[ $# = 0 ] && set -- $(ls "$games")
i=0; n=$(echo $ENGINES | wc -w); all="$*"
for e in $ENGINES; do
  ( k=0; for g in $all; do
      if [ $((k % n)) = $i ]; then
        # Frames at the title before the test takes over, for games that need it.
        case $g in *gadir*|*afri*|*pz*|*uran*) f=400;; *ties*|*fireash*|*fa16*) f=60;; *) f=;; esac
        ENGINE=$e bash "$here/run.sh" "$games/$g" "$out/$g" $f
      fi; k=$((k+1)); done ) &
  i=$((i+1))
done; wait
python -I "$here/table.py" "$out" $all
