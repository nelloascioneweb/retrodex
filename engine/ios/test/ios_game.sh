#!/bin/bash
# Checks one game on the booted simulator: decrypt, import through the real
# zip import (plus its patch), play, compatibility check, crash reports,
# clean up. Results (screenshots and logs, never game files) go to out/<slug>.
#
#   ios_game.sh <slug>
#
# Needs DEVICE, GAMES_REPO, GAMES_TOKEN, KEY, KEY2 and Retrodex.app in the
# current folder. The app is installed fresh, so every game starts clean.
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
  [ -n "$DATA" ] && rm -rf "$DATA/tmp" "$DATA/Library/Application Support/retrodex/games"
  xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1 || true
}
trap cleanup EXIT

step() { echo; echo "::group::$GAME: $1"; }
endstep() { echo "::endgroup::"; }

step "decrypt"
GH_TOKEN=$GAMES_TOKEN gh release download ios-test-games -R "$GAMES_REPO" -D enc -p "$GAME.zip.enc*" -p "$GAME-patch.zip.enc*" || exit 1
ls -l enc
OPENSSL=$(brew --prefix openssl@3)/bin/openssl
# Games added later may use the second key (IOS_GAMES_KEY2): try both.
printf '%s' "$KEY" > key.txt
printf '%s' "$KEY2" > key2.txt
# A secret set from Windows PowerShell can carry a BOM, a CR or a final
# newline: also try each key without them.
for k in key key2; do perl -0777 -pe 's/^\xEF\xBB\xBF//; s/[\r\n \t]//g' "$k.txt" > "$k-clean.txt"; done
for base in "$GAME" "$GAME-patch"; do
  if ls enc/"$base".zip.enc.part* >/dev/null 2>&1; then cat enc/"$base".zip.enc.part* > enc/"$base".zip.enc; fi
  [ -f enc/"$base".zip.enc ] || continue
  ok=no
  for k in key.txt key2.txt key-clean.txt key2-clean.txt; do
    [ -s "$k" ] || continue
    if "$OPENSSL" enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass file:$k -in enc/"$base".zip.enc -out games/"$base".zip 2>/dev/null \
       && unzip -tqq games/"$base".zip >/dev/null 2>&1; then ok=yes; break; fi
  done
  [ "$ok" = yes ] || { echo "cannot decrypt $base"; exit 1; }
done
rm -rf enc key*.txt
for z in games/*.zip; do shasum -a 256 "$z"; done
endstep

step "import and play"
xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1 || true
xcrun simctl install "$DEVICE" Retrodex.app
xcrun simctl launch "$DEVICE" $APP; sleep 8
xcrun simctl terminate "$DEVICE" $APP || true
DATA=$(xcrun simctl get_app_container "$DEVICE" $APP data)
mkdir -p "$DATA/tmp"
mv games/*.zip "$DATA/tmp/"
ITEM="$DATA/tmp/$GAME.zip"
[ -f "$DATA/tmp/$GAME-patch.zip" ] && ITEM="$ITEM+$DATA/tmp/$GAME-patch.zip"
SHOTS=$OUT/shots
xcrun simctl spawn "$DEVICE" log stream --level debug --predicate 'process == "Retrodex"' > "$OUT/app.log" 2>&1 &
LOGPID=$!
# GBA/DS games (the RPG engine ignores these): START/A pressed for 40 s,
# the DS touch screen tapped from 40 to 100 s, save state 3 at 70 s and load
# it back, back to the Library at 100 s, then the game starts a second time.
SIMCTL_CHILD_RETRODEX_IMPORT_ZIP="$ITEM" SIMCTL_CHILD_RETRODEX_AUTOPLAY=@imported \
SIMCTL_CHILD_RETRODEX_TEST_EMU_PRESS=40 SIMCTL_CHILD_RETRODEX_TEST_EMU_STATES=70 \
SIMCTL_CHILD_RETRODEX_TEST_EMU_EXIT=100 SIMCTL_CHILD_RETRODEX_TEST_EMU_TOUCH=100 \
SIMCTL_CHILD_RETRODEX_TEST_EMU_ROTATE=45 SIMCTL_CHILD_RETRODEX_TEST_EMU_REPORT=85 \
SIMCTL_CHILD_RETRODEX_AUTOPLAY_TIMES=2 \
  xcrun simctl launch --stdout="$SHOTS/stdout.txt" --stderr="$SHOTS/stderr.txt" "$DEVICE" $APP
# Wait for the import (big games take minutes), then watch the game.
for i in $(seq 1 180); do grep -q "import ok\|import failed" "$SHOTS/stdout.txt" 2>/dev/null && break; sleep 5; done
grep "import\|patch\|retrodex-emu" "$SHOTS/stdout.txt" || true
if grep -q "import ok" "$SHOTS/stdout.txt"; then
  for i in $(seq -w 1 30); do sleep 4; xcrun simctl io "$DEVICE" screenshot "$SHOTS/play-$i.png" >/dev/null 2>&1 || true; done
fi
kill $LOGPID 2>/dev/null || true
GAMES="$DATA/Library/Application Support/retrodex/games"
echo "--- imported"; ls "$GAMES"; find "$GAMES" -maxdepth 3 -name retrodex.json -exec cat {} \; ; echo
# GBA/DS: what the emulator left on disk (cartridge save, states, resume).
echo "--- saves"; find "$DATA/Library/Application Support/retrodex/saves" -type f -exec ls -l {} \; 2>/dev/null | sed 's|.*/saves/||' | head -20
echo "--- sound and speed"; grep -E "ready:|fps=|test touch|test rotate|test report|clock:|resume:" "$SHOTS/stdout.txt" | head -30 || true
# "Report a problem" from the game menu: saved, or already sent from the Library.
echo "--- reports"; ls "$DATA/Library/Application Support/retrodex/reports" 2>/dev/null; grep -ho '"kind":"[a-z_]*"' "$DATA/Library/Application Support/retrodex/reports"/*.json 2>/dev/null || true
grep -iE "report" "$OUT/app.log" | grep -v "test report" | tail -10 || true
# GBA/DS: a few pictures of the game in the job log (title screen, language, turning).
if grep -q "test touch" "$SHOTS/stdout.txt"; then
  for n in 05 12 14 16 25 29; do
    [ -f "$SHOTS/play-$n.png" ] || continue
    sips -s format jpeg -s formatOptions 45 -Z 420 "$SHOTS/play-$n.png" --out /tmp/play-shot.jpg >/dev/null 2>&1 && \
      echo "picture $GAME-play-$n: $(base64 < /tmp/play-shot.jpg | tr -d '\n')"
  done
fi
echo "--- stdout"; tail -150 "$SHOTS/stdout.txt" || true
echo "--- stderr"; tail -100 "$SHOTS/stderr.txt" || true
echo "--- app log (Retrodex lines)"; grep -i "retrodex\|ruby\|error" "$OUT/app.log" | tail -150 || true
rm -rf "$DATA/tmp"/*.zip
GAME_PATH=$(sed -n 's/^\[retrodex\] import ok: //p' "$SHOTS/stdout.txt" | tail -1)
endstep
grep -q "import ok" "$SHOTS/stdout.txt" || { echo "$GAME: import failed"; RESULT=1; }
# GBA/DS: the patched ROM must be the same as on the other systems.
WANT=$(awk -v g="$GAME" '$1 == g { print $2 }' engine/ios/test/rom-sha256.txt 2>/dev/null)
if [ -n "$WANT" ]; then
  ROM=$(find "$GAME_PATH" -maxdepth 2 -type f \( -iname '*.nds' -o -iname '*.gba' \) 2>/dev/null | head -1)
  GOT=$([ -n "$ROM" ] && shasum -a 256 "$ROM" | cut -d' ' -f1)
  if [ "$GOT" = "$WANT" ]; then echo "$GAME: patched ROM ok ($WANT)"
  else echo "$GAME: patched ROM is ${GOT:-missing}, expected $WANT"; RESULT=1; fi
fi

RESULT=${RESULT:-0}
if [ $RESULT = 0 ]; then
  step "compatibility check (maps, battles, menus, sounds, images)"
  mkdir -p "$OUT/qa"
  # The map/battle tools are for RPG Maker games only: GBA/DS are checked above.
  if grep -q '"system"' "$GAME_PATH/retrodex.json" 2>/dev/null; then
    echo "GBA/DS game: checked in the step above"
  else
    xcrun simctl spawn "$DEVICE" log stream --level debug --predicate 'process == "Retrodex"' > "$OUT/qa-app.log" 2>&1 &
    LOGPID=$!
    bash engine/ios/test/qa_ios.sh "$GAME" "$GAME_PATH" "$OUT/qa" || RESULT=1
    kill $LOGPID 2>/dev/null || true
    grep -i "ruby\|error\|crash\|\[QA\]" "$OUT/qa-app.log" | tail -300 > "$OUT/qa/app-log.txt" || true
    rm -f "$OUT/qa-app.log"
    echo "--- problems"; cat "$OUT/qa/problems.txt" 2>/dev/null || echo none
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

step "crash reports"
mkdir -p "$SHOTS/crashes"
# Only the reports written while this game ran (the lane runs several games).
find ~/Library/Logs/DiagnosticReports -name 'Retrodex*' -newer "$START" -exec cp {} "$SHOTS/crashes/" \; 2>/dev/null || true
for f in "$SHOTS"/crashes/*.ips; do [ -f "$f" ] && python3 engine/ios/test/ips_summary.py "$f"; done || true
endstep
exit $RESULT
