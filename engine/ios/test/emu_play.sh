#!/bin/bash
# Longer test of a GBA game just imported on the booted simulator: puts its save
# states in the slots and plays the scripts of <slug>-test.tar one after the
# other (RETRODEX_TEST_EMU_SCRIPT). 1 = a trainer battle, then a save in the
# game; 2 = started again from that save; 3 = many places at 3x.
#
#   emu_play.sh <slug> <game folder> <app data folder> <results folder>
#
# Needs DEVICE. The log of GitHub is public: it only gets what was measured. The
# pictures, for us, go in <results folder>/pictures.enc, closed with KEY2.
set -uo pipefail
GAME=$1; NAME=$(basename "$2"); DATA=$3; OUT=$4
APP=io.github.nelloascioneweb.retrodex
SAVES="$DATA/Library/Application Support/retrodex/saves/$NAME"
mkdir -p "$OUT" "$DATA/tmp/emu" "$SAVES"
tar -xf "$DATA/tmp/$GAME-test.tar" -C "$DATA/tmp/emu" && rm -f "$DATA/tmp/$GAME-test.tar"
xcrun simctl terminate "$DEVICE" $APP >/dev/null 2>&1; sleep 2
RESULT=0
HERE=$(cd "$(dirname "$0")" && pwd)
for n in 1 2 3; do
  [ -f "$DATA/tmp/emu/$n.txt" ] || continue
  cp "$DATA"/tmp/emu/*.state "$SAVES/"
  # From the save of the game, not from where part 1 was left.
  rm -f "$SAVES/resume.state" "$SAVES"/test-*.png
  LOG=$OUT/part-$n.txt
  BEFORE=$(python3 "$HERE/gen3_save.py" "$SAVES/game.sav")
  PID=$(SIMCTL_CHILD_RETRODEX_AUTOPLAY="$NAME" SIMCTL_CHILD_RETRODEX_TEST_EMU_SCRIPT="$DATA/tmp/emu/$n.txt" \
    xcrun simctl launch --stdout="$LOG" --stderr="$OUT/part-$n-err.txt" "$DEVICE" $APP | sed 's/.*: //')
  START=$SECONDS; END=timeout; FIRST=
  while [ $((SECONDS - START)) -lt 1200 ]; do
    sleep 5
    MEM=$(ps -o rss= -p "$PID" | tr -d ' ')
    [ -n "$MEM" ] || { END="the app closed"; break; }
    # The memory once the game runs.
    [ -z "$FIRST" ] && [ $((SECONDS - START)) -ge 30 ] && FIRST=$MEM
    LAST=$MEM
    grep -q "script done" "$LOG" 2>/dev/null && { END=ok; break; }
  done
  # The scripts end with "exit": the save is written, back to the Library.
  if [ "$END" = ok ]; then for i in $(seq 30); do grep -q "game closed" "$LOG" && break; sleep 1; done; fi
  grep -q "game closed" "$LOG" || [ "$END" != ok ] || END="the game did not close"
  xcrun simctl io "$DEVICE" screenshot "$OUT/part-$n-end.png" >/dev/null 2>&1
  xcrun simctl terminate "$DEVICE" $APP >/dev/null 2>&1; sleep 2
  grep -i "failed\|not saved\|error" "$LOG" | head -5
  FINE=ok; [ "$END" = ok ] || { FINE=WRONG; RESULT=1; }
  echo "$GAME: handheld $FINE: script $n: $END, $((SECONDS - START)) s, memory ${FIRST:-?} -> ${LAST:-?} KB, save $BEFORE -> $(python3 "$HERE/gen3_save.py" "$SAVES/game.sav")"
  for png in "$SAVES"/test-*.png; do
    [ -f "$png" ] && cp "$png" "$OUT/part-$n-$(basename "$png" .png | sed 's/^test-//').png"
  done
done
rm -rf "$DATA/tmp/emu"
if [ -n "${KEY2:-}" ] && ls "$OUT"/*.png >/dev/null 2>&1; then
  # The same key and cleaning as the games (ios_game.sh).
  printf '%s' "$KEY2" | perl -0777 -pe 's/^\xEF\xBB\xBF//; s/[\r\n \t]//g' > "$OUT/key.txt"
  tar -cf - -C "$OUT" $(cd "$OUT" && ls ./*.png) | \
    "$(brew --prefix openssl@3)/bin/openssl" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$OUT/key.txt" -out "$OUT/pictures.enc"
  rm -f "$OUT/key.txt"
fi
exit $RESULT
