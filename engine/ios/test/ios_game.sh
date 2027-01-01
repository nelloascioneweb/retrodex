#!/bin/bash
# Checks one game on the booted simulator: decrypt, import through the real
# zip import (plus its patch), play, compatibility check, crash reports,
# clean up. Results (screenshots and logs, never game files) go to out/<slug>.
#
#   ios_game.sh <slug>
#
# Needs DEVICE, GAMES_REPO, GAMES_TOKEN, KEY, KEY2 and Retrodex.app in the
# current folder. The app is installed fresh, so every game starts clean.
#
# KEEP=true leaves the app and its games installed, for ios_switch.sh.
set -uo pipefail
GAME=$1
APP=io.github.nelloascioneweb.retrodex
ROOT=$(pwd)
OUT=$ROOT/out/$GAME
rm -rf "$OUT" games enc; mkdir -p "$OUT/shots" games enc
START=$ROOT/out/.start-$GAME; touch "$START"
DATA=

cleanup() {
  # Never keep the game files.
  rm -rf "$ROOT/games" "$ROOT/enc" "$ROOT"/key*.txt
  if [ "${KEEP:-}" = true ]; then [ -n "$DATA" ] && rm -rf "$DATA/tmp"/*; return 0; fi
  [ -n "$DATA" ] && rm -rf "$DATA/tmp" "$DATA/Library/Application Support/retrodex/games"
  xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1 || true
}
trap cleanup EXIT

step() { echo; echo "::group::$GAME: $1"; }
endstep() { echo "::endgroup::"; }

step "decrypt"
GH_TOKEN=$GAMES_TOKEN gh release download ios-test-games -R "$GAMES_REPO" -D enc -p "$GAME.zip.enc*" -p "$GAME.rar.enc*" -p "$GAME.exe.enc*" -p "$GAME-patch.zip.enc*" -p "$GAME-test.tar.enc" || exit 1
ls -l enc
OPENSSL=$(brew --prefix openssl@3)/bin/openssl
# Games added later may use the second key (IOS_GAMES_KEY2): try both.
printf '%s' "$KEY" > key.txt
printf '%s' "$KEY2" > key2.txt
# A secret set from Windows PowerShell can carry a BOM, a CR or a final
# newline: also try each key without them.
for k in key key2; do perl -0777 -pe 's/^\xEF\xBB\xBF//; s/[\r\n \t]//g' "$k.txt" > "$k-clean.txt"; done
# A game is a zip, or a rar as players have it (imported as it is).
# Or a Windows installer: only looked at, never run.
opens() { case $1 in *.exe) [ "$(head -c 2 games/"$1")" = MZ ];; *) bsdtar -tf games/"$1" >/dev/null 2>&1;; esac; }
# <slug>-test.tar: save states and scripts for a longer test of a GBA game.
for item in "$GAME.zip" "$GAME.rar" "$GAME.exe" "$GAME-patch.zip" "$GAME-test.tar"; do
  if ls enc/"$item".enc.part* >/dev/null 2>&1; then cat enc/"$item".enc.part* > enc/"$item".enc; fi
  [ -f enc/"$item".enc ] || continue
  ok=no
  for k in key.txt key2.txt key-clean.txt key2-clean.txt; do
    [ -s "$k" ] || continue
    if "$OPENSSL" enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass file:$k -in enc/"$item".enc -out games/"$item" 2>/dev/null \
       && opens "$item"; then ok=yes; break; fi
  done
  [ "$ok" = yes ] || { echo "cannot decrypt $item"; exit 1; }
done
rm -rf enc key*.txt
for z in games/*; do shasum -a 256 "$z"; done
endstep

step "import and play"
if [ "${KEEP:-}" != true ] || ! xcrun simctl get_app_container "$DEVICE" $APP >/dev/null 2>&1; then
  xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1 || true
  xcrun simctl install "$DEVICE" Retrodex.app
fi
xcrun simctl launch "$DEVICE" $APP; sleep 8
xcrun simctl terminate "$DEVICE" $APP || true
DATA=$(xcrun simctl get_app_container "$DEVICE" $APP data)
mkdir -p "$DATA/tmp"
mv games/* "$DATA/tmp/"
ITEM="$DATA/tmp/$GAME.zip"
[ -f "$ITEM" ] || ITEM="$DATA/tmp/$GAME.rar"
[ -f "$ITEM" ] || ITEM="$DATA/tmp/$GAME.exe"
[ -f "$DATA/tmp/$GAME-patch.zip" ] && ITEM="$ITEM+$DATA/tmp/$GAME-patch.zip"
SHOTS=$OUT/shots
xcrun simctl spawn "$DEVICE" log stream --level debug --predicate 'process == "Retrodex"' > "$OUT/app.log" 2>&1 &
LOGPID=$!
# GBA/DS games (the RPG engine ignores these): START/A pressed for 40 s, 3x
# from 45 s, save state 3 at 70 s and load it back, back to the Library at
# 100 s, then the game starts a second time. handheld.py judges it.
SIMCTL_CHILD_RETRODEX_IMPORT_ZIP="$ITEM" SIMCTL_CHILD_RETRODEX_AUTOPLAY=@imported \
SIMCTL_CHILD_RETRODEX_TEST_EMU_PRESS=40 SIMCTL_CHILD_RETRODEX_TEST_EMU_STATES=70 SIMCTL_CHILD_RETRODEX_TEST_EMU_SPEED=45 \
SIMCTL_CHILD_RETRODEX_TEST_EMU_EXIT=100 SIMCTL_CHILD_RETRODEX_AUTOPLAY_TIMES=2 \
  xcrun simctl launch --stdout="$SHOTS/stdout.txt" --stderr="$SHOTS/stderr.txt" "$DEVICE" $APP
# Wait for the import (big games take minutes), then watch the game.
for i in $(seq 1 900); do grep -q "import ok\|import failed" "$SHOTS/stdout.txt" 2>/dev/null && break; sleep 1; done
grep "import\|archive\|patch\|retrodex-emu" "$SHOTS/stdout.txt" || true
if grep -q "import ok" "$SHOTS/stdout.txt"; then
  # The first ones close together: some games change their page only in the first
  # seconds, and with one every four the same game was at times "still".
  for i in $(seq -w 1 ${QA_SHOTS:-40}); do
    if [ -z "${QA_SHOTS:-}" ] && [ "$((10#$i))" -le 12 ]; then sleep 1; else sleep 4; fi
    echo "$i $(grep -c '^\[retrodex-emu\] ready:' "$SHOTS/stdout.txt") $(grep -c '^\[retrodex-emu\] game closed' "$SHOTS/stdout.txt")" >> "$SHOTS/plays.txt"
    xcrun simctl io "$DEVICE" screenshot "$SHOTS/play-$i.png" >/dev/null 2>&1 || true
  done
  # Two minutes later the app must still be open: closed, the pictures only show
  # the Home screen and the parts below, each with its own launch, can pass.
  pgrep -f "Retrodex.app/Retrodex" >/dev/null || CLOSED=yes
fi
kill $LOGPID 2>/dev/null || true
# Pictures of the game in the job log (the artifact needs a download): the
# first 30 seconds (how long the screen stays black), then later on.
for n in 01 02 03 04 05 06 08 12 20 30; do
  [ -f "$SHOTS/play-$n.png" ] || continue
  sips -s format jpeg -s formatOptions 45 -Z 420 "$SHOTS/play-$n.png" --out /tmp/play-shot.jpg >/dev/null 2>&1 && \
    echo "picture $GAME-play-$n: $(base64 < /tmp/play-shot.jpg | tr -d '\n')"
done
GAMES="$DATA/Library/Application Support/retrodex/games"
echo "--- imported"; ls "$GAMES"; find "$GAMES" -maxdepth 3 -name retrodex.json -exec cat {} \; ; echo
echo "--- stdout"; tail -150 "$SHOTS/stdout.txt" || true
echo "--- stderr"; tail -100 "$SHOTS/stderr.txt" || true
echo "--- app log (Retrodex lines)"; grep -i "retrodex\|ruby\|error" "$OUT/app.log" | tail -150 || true
rm -rf "$DATA/tmp"/*.zip "$DATA/tmp"/*.rar "$DATA/tmp"/*.exe
GAME_PATH=$(sed -n 's/^\[retrodex\] import ok: //p' "$SHOTS/stdout.txt" | tail -1)
echo "$GAME_PATH" > "$OUT/path.txt"
endstep
grep -q "import ok" "$SHOTS/stdout.txt" || { echo "$GAME: import failed"; RESULT=1; }

RESULT=${RESULT:-0}
IMPORTED=$RESULT # 0 = the game is there: a part that fails does not hide the next ones
# The player leaves the game from its menu and opens it again from the Library:
# on iPhone the same Ruby runs every start. A is pressed, so the game gets past
# its title. Nello's iPad closed the app here (26/12): no test had done it.
if [ $RESULT = 0 ] && { [ -z "${QA_ONLY:-}" ] || [[ " $QA_ONLY " == *" reopen "* ]]; } && ! grep -q '"system"' "$GAME_PATH/retrodex.json" 2>/dev/null; then
  TIMES=${REOPEN_TIMES:-6}
  step "leave and open again, $TIMES times"
  xcrun simctl terminate "$DEVICE" $APP >/dev/null 2>&1 || true
  SIMCTL_CHILD_RETRODEX_AUTOPLAY="$GAME_PATH" SIMCTL_CHILD_RETRODEX_AUTOPLAY_TIMES=$TIMES \
  SIMCTL_CHILD_RETRODEX_TEST_RPG_EXIT=${REOPEN_SECONDS:-35} SIMCTL_CHILD_RETRODEX_TEST_PRESS_A=9999 \
  SIMCTL_CHILD_MallocScribble=1 SIMCTL_CHILD_MallocPreScribble=1 \
    xcrun simctl launch --stdout="$SHOTS/reopen.txt" --stderr="$SHOTS/reopen-err.txt" "$DEVICE" $APP
  ENDS=0
  for i in $(seq 1 $((TIMES * 20))); do
    sleep 5
    ENDS=$(cat "$SHOTS/reopen.txt" "$SHOTS/reopen-err.txt" 2>/dev/null | grep -c "\[Retrodex\] game ended")
    [ "$ENDS" -ge "$TIMES" ] && break
    pgrep -f "Retrodex.app/Retrodex" >/dev/null || break
  done
  echo "$GAME: opened and left $ENDS of $TIMES times"
  # A game that stops with an error can still be left: it is a failure too.
  if "$(dirname "$0")/game_errors.sh" "$SHOTS/reopen.txt" "$SHOTS/reopen-err.txt"; then
    echo "$GAME: stopped with an error"; RESULT=1
  fi
  if [ "$ENDS" -lt "$TIMES" ]; then
    RESULT=1
    pgrep -f "Retrodex.app/Retrodex" >/dev/null && echo "$GAME: stuck while opening it again" || echo "$GAME: the app closed while opening it again"
    tail -60 "$SHOTS/reopen.txt" "$SHOTS/reopen-err.txt"
    sleep 20 # the crash report is written a little later
  fi
  xcrun simctl terminate "$DEVICE" $APP >/dev/null 2>&1 || true
  endstep
fi
if [ $IMPORTED = 0 ] && [ "${ONLY_REOPEN:-}" != true ]; then
  step "compatibility check (maps, battles, menus, sounds, images)"
  mkdir -p "$OUT/qa"
  # The map/battle tools are for RPG Maker games only: GBA/DS are checked above.
  if grep -q '"system"' "$GAME_PATH/retrodex.json" 2>/dev/null; then
    python3 "$(dirname "$0")/handheld.py" "$GAME" "$SHOTS" || RESULT=1
    # QA_ONLY=start: without the long scripts.
    if [ -f "$DATA/tmp/$GAME-test.tar" ] && [ "${QA_ONLY:-}" != start ]; then bash engine/ios/test/emu_play.sh "$GAME" "$GAME_PATH" "$DATA" "$OUT/play" || RESULT=1; fi
  else
    xcrun simctl spawn "$DEVICE" log stream --level debug --predicate 'process == "Retrodex"' > "$OUT/qa-app.log" 2>&1 &
    LOGPID=$!
    bash engine/ios/test/qa_ios.sh "$GAME" "$GAME_PATH" "$OUT/qa" || RESULT=1
    kill $LOGPID 2>/dev/null || true
    grep -i "ruby\|error\|crash\|\[QA\]" "$OUT/qa-app.log" | tail -300 > "$OUT/qa/app-log.txt" || true
    rm -f "$OUT/qa-app.log"
    echo "--- problems"; cat "$OUT/qa/problems.txt" 2>/dev/null || echo none
    # What the artifact holds, also in the job log: errors, the flight speed.
    for f in "$OUT"/qa/*/errors.txt "$OUT"/qa/*/flight.txt "$OUT"/qa/*/gsave.txt "$OUT"/qa/*/speed.txt "$OUT"/qa/*/walk.txt "$OUT"/qa/*/battle.txt "$OUT"/qa/battle/play.txt "$OUT"/qa/battle/fatal.txt "$OUT"/qa/speed/fatal.txt; do
      [ -f "$f" ] && { echo "--- $(basename "$(dirname "$f")")/$(basename "$f")"; head -${QA_LINES:-60} "$f"; }
    done
    find "$OUT/qa" \( -name 'flight_*.png' -o -name 'speed_*.png' \) | while read -r png; do
      sips -s format jpeg -s formatOptions 50 -Z 480 "$png" --out /tmp/qa-shot.jpg >/dev/null 2>&1 && \
        echo "picture $(basename "$png" .png): $(base64 < /tmp/qa-shot.jpg | tr -d '\n')"
    done
    # What the screen showed when a part crashed or hung, and the end of its
    # log, also in the job log (the artifact needs a download to be seen).
    for png in "$OUT"/qa/*-HANG-*.png "$OUT"/qa/*-CRASH-*.png "$OUT"/qa/*-TIME-*.png; do
      [ -f "$png" ] || continue
      part=$(basename "$png" | cut -d- -f1)
      echo "--- $part log (end)"; tail -40 "$OUT/qa/$part/$part.txt" 2>/dev/null || ls "$OUT/qa/$part"
      sips -s format jpeg -s formatOptions 50 -Z 480 "$png" --out /tmp/qa-shot.jpg >/dev/null 2>&1 && \
        echo "picture $(basename "$png" .png): $(base64 < /tmp/qa-shot.jpg | tr -d '\n')"
    done
  fi
  endstep
fi
[ "${CLOSED:-no}" = yes ] && { echo "$GAME: the app closed while the game was left alone after the import"; RESULT=1; }

step "crash reports"
mkdir -p "$SHOTS/crashes"
# Only the reports written while this game ran (the lane runs several games).
find ~/Library/Logs/DiagnosticReports -name 'Retrodex*' -newer "$START" -exec cp {} "$SHOTS/crashes/" \; 2>/dev/null || true
for f in "$SHOTS"/crashes/*.ips; do [ -f "$f" ] && python3 engine/ios/test/ips_summary.py "$f"; done || true
endstep
exit $RESULT
