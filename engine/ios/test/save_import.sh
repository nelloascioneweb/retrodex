#!/bin/bash
# A player's save goes into a real game as the player does it: "Import saves",
# the file picked in Files, then the game started again up to "Continue".
#
#   save_import.sh <slug> [name the file has for the player]
#   save_import.sh <slug> trip
#
# trip: no player's save. The game itself saves (<slug>-test.tar: 1.txt from
# quick.state), the save is exported to Files, the game deleted and added again,
# the file imported, and the game started up to "Continue" (2.txt).
#
# Needs DEVICE (booted), GAMES_REPO, GAMES_TOKEN, KEY, KEY2 and Retrodex.app in
# the current folder. <slug>-save.dsv.enc is in the same private release as the
# games. The log is public: the pictures go in out/<slug>/play/pictures.enc.
set -uo pipefail
GAME=$1; TRIP=; FILE=${2:-"bndlssblck2 v1.0.9.dsv"}; [ "$FILE" = trip ] && TRIP=yes
APP=io.github.nelloascioneweb.retrodex
ROOT=$(pwd); HERE=$(cd "$(dirname "$0")" && pwd); OUT=$ROOT/out/$GAME/play
# Not in the temporary folder of the Mac: simctl did not write the output of the app there.
WORK=$(mktemp -d "$ROOT/work.XXXXXX"); mkdir -p "$OUT" "$WORK/enc"
DATA=
cleanup() { rm -rf "$WORK"; [ -n "$DATA" ] && rm -rf "$DATA/tmp" "$DATA/Library/Application Support/retrodex"; xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1; }
trap cleanup EXIT

GH_TOKEN=$GAMES_TOKEN gh release download ios-test-games -R "$GAMES_REPO" -D "$WORK/enc" -p "$GAME.zip.enc*" -p "$GAME-patch.zip.enc*" -p "$([ -n "$TRIP" ] && echo "$GAME-test.tar.enc*" || echo boundlessblack2-save.dsv.enc)" || exit 1
OPENSSL=$(brew --prefix openssl@3)/bin/openssl
printf '%s' "$KEY" > "$WORK/k1"; printf '%s' "$KEY2" > "$WORK/k2"
for k in 1 2; do perl -0777 -pe 's/^\xEF\xBB\xBF//; s/[\r\n \t]//g' "$WORK/k$k" > "$WORK/k${k}c"; done
opened() { # encrypted name -> where; the end of the check tells a right key from a wrong one
  if ls "$WORK/enc/$1".enc.part* >/dev/null 2>&1; then cat "$WORK/enc/$1".enc.part* > "$WORK/enc/$1.enc"; fi
  [ -f "$WORK/enc/$1.enc" ] || return 1
  for k in k1 k2 k1c k2c; do
    "$OPENSSL" enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass "file:$WORK/$k" -in "$WORK/enc/$1.enc" -out "$2" 2>/dev/null || continue
    case $1 in *.zip|*.tar) bsdtar -tf "$2" >/dev/null 2>&1 && return 0 ;; *) [ "$(stat -f%z "$2")" = 1048576 ] && return 0 ;; esac
  done
  echo "cannot decrypt $1"; exit 1
}
opened "$GAME.zip" "$WORK/$GAME.zip" || { echo "no $GAME"; exit 1; }
if [ -n "$TRIP" ]; then
  opened "$GAME-test.tar" "$WORK/test.tar" || { echo "no test of $GAME"; exit 1; }
  mkdir "$WORK/emu" && tar -xf "$WORK/test.tar" -C "$WORK/emu"
else
  opened boundlessblack2-save.dsv "$WORK/$FILE" || { echo "no save"; exit 1; }
  WANT=$(shasum -a 256 < "$WORK/$FILE")
fi
DONE="import ok"; PATCH=; opened "$GAME-patch.zip" "$WORK/patch.zip" && PATCH=yes && DONE="patch ok"

xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1
xcrun simctl install "$DEVICE" Retrodex.app
xcrun simctl launch "$DEVICE" $APP >/dev/null; sleep 15; xcrun simctl terminate "$DEVICE" $APP
DATA=$(xcrun simctl get_app_container "$DEVICE" $APP data); mkdir -p "$DATA/tmp"

add_game() { # sets DIR, NAME, SAVES and TITLE
  cp -c "$WORK/$GAME.zip" "$DATA/tmp/" 2>/dev/null || cp "$WORK/$GAME.zip" "$DATA/tmp/"; local item="$DATA/tmp/$GAME.zip"
  [ -n "$PATCH" ] && cp "$WORK/patch.zip" "$DATA/tmp/" && item="$item+$DATA/tmp/patch.zip"
  SIMCTL_CHILD_RETRODEX_IMPORT_ZIP="$item" xcrun simctl launch --stdout="$WORK/import.txt" --stderr="$WORK/import-err.txt" "$DEVICE" $APP >/dev/null
  for i in $(seq 600); do [ "$i" != 60 ] || [ -e "$WORK/import.txt" ] || { echo "no output of the app"; exit 1; }; grep -qs "import failed\|$DONE" "$WORK/import.txt" && break; sleep 1; done
  DIR=$(sed -n 's/^\[retrodex\] import ok: //p' "$WORK/import.txt" | tail -1)
  [ -n "$DIR" ] || { echo "$GAME: import failed"; grep "import" "$WORK/import.txt"; exit 1; }
  xcrun simctl terminate "$DEVICE" $APP; rm -rf "$DATA/tmp"/*.zip
  NAME=$(basename "$DIR"); SAVES="$DATA/Library/Application Support/retrodex/saves/$NAME"
  TITLE=$(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["title"]' "$DIR/retrodex.json")
}
RESULT=0
play() { # script, name of its pictures
  rm -f "$SAVES"/test-*.png
  SIMCTL_CHILD_RETRODEX_AUTOPLAY="$NAME" SIMCTL_CHILD_RETRODEX_TEST_EMU_SCRIPT="$1" \
    xcrun simctl launch --stdout="$WORK/play.txt" --stderr="$WORK/play-err.txt" "$DEVICE" $APP >/dev/null
  for i in $(seq 180); do grep -qs "game closed" "$WORK/play.txt" && break; sleep 5; done
  grep -hi "retrodex-emu\|script done" "$WORK/play.txt" | cut -c1-200 | head -40
  grep -q "game closed" "$WORK/play.txt" || { echo "$GAME: did not close"; RESULT=1; }
  xcrun simctl terminate "$DEVICE" $APP >/dev/null 2>&1; sleep 2
  for png in "$SAVES"/test-*.png; do [ -f "$png" ] && cp "$png" "$OUT/$2-$(basename "$png")"; done
}
touched() { # test, file to pick (or nothing)
  TEST_RUNNER_ADD_PICTURES="$OUT" TEST_RUNNER_ADD_NAME=ui TEST_RUNNER_ADD_REAL_GAME="$TITLE" ${2:+env TEST_RUNNER_ADD_REAL_FILE="$2"} \
    xcodebuild test -project "$WORK/project/AddGameTests.xcodeproj" -scheme AddGameTests -destination "id=$DEVICE" \
    -derivedDataPath "$WORK/build" -only-testing:"AddGameTests/AddGameTests/$1" > "$WORK/ui.log" 2>&1
  grep -E "add test:|error:|Test Case.*(passed|failed)" "$WORK/ui.log" | cut -c1-600
  grep -q "$1.*passed" "$WORK/ui.log" || { RESULT=1; tail -20 "$WORK/ui.log" | cut -c1-300; }
}
same() { [ -f "$SAVES/game.sav" ] && [ "$(shasum -a 256 < "$SAVES/game.sav")" = "$WANT" ] && echo same || echo "different ($(stat -f%z "$SAVES/game.sav" 2>/dev/null || echo none) bytes)"; }
add_game

# What the Files app shows as "On My iPhone".
xcrun simctl launch "$DEVICE" com.apple.DocumentsApp >/dev/null 2>&1; sleep 8
for G in "$HOME/Library/Developer/CoreSimulator/Devices/$DEVICE/data/Containers/Shared/AppGroup"/*/; do
  grep -qa "group.com.apple.FileProvider.LocalStorage" "$G/.com.apple.mobile_container_manager.metadata.plist" 2>/dev/null || continue
  mkdir -p "$G/File Provider Storage" && FILES="$G/File Provider Storage"
done
gem list -i xcodeproj >/dev/null || sudo gem install xcodeproj -v 1.27.0 --no-document
mkdir "$WORK/project" && ruby "$HERE/add/project.rb" "$WORK/project"
if [ -n "$TRIP" ]; then
  mkdir -p "$SAVES" && cp "$WORK"/emu/*.state "$SAVES/"
  cp "$WORK/emu/1.txt" "$DATA/tmp/s.txt"; play "$DATA/tmp/s.txt" 1
  # Written by the game: neither missing nor empty.
  KINDS=$(ruby -e 'puts File.binread(ARGV[0]).bytes.uniq.size' "$SAVES/game.sav" 2>/dev/null || echo 0)
  echo "$GAME: the game saved $(stat -f%z "$SAVES/game.sav" 2>/dev/null || echo 0) bytes, $KINDS different ones"
  [ "$KINDS" -gt 100 ] || { echo "$GAME: the game did not save"; exit 1; }
  WANT=$(shasum -a 256 < "$SAVES/game.sav")
  touched test12TripOut
  FILE=$(cd "$FILES" && ls -t | grep -i '\.sav$' | head -1)
  [ -n "$FILE" ] && [ "$(shasum -a 256 < "$FILES/$FILE")" = "$WANT" ] || { echo "$GAME: the exported file is not the save"; exit 1; }
  echo "$GAME: exported, the same bytes"
  [ ! -e "$DIR" ] && [ ! -e "$SAVES/game.sav" ] || { echo "$GAME: something of the game was left"; exit 1; }
  add_game
  [ ! -e "$SAVES/game.sav" ] || { echo "$GAME: a save before the import"; exit 1; }
else
  cp "$WORK/$FILE" "$FILES/"
  printf 'wait 25\nshot 1\nkeys sasa 3\nshot 2\nkeys aa 4\nshot 3\nkeys aaa 4\nshot 4\nwait 10\nshot 5\nkeys rl 1\nwait 2\nshot 6\nexit\n' > "$WORK/2.txt"
fi
[ -n "$TRIP" ] && cp "$WORK/emu/2.txt" "$WORK/2.txt"
touched test11RealSave "${FILE%.*}"
echo "$GAME: the save in the app after the import: $(same)"
[ "$(same)" = same ] || RESULT=1

# Past the title and into "Continue", the first of the menu.
cp "$WORK/2.txt" "$DATA/tmp/s.txt"; play "$DATA/tmp/s.txt" 2
echo "$GAME: the save after playing: $(same)"
tar -cf - -C "$OUT" $(cd "$OUT" && ls ./*.png) | "$OPENSSL" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$WORK/k2c" -out "$OUT/pictures.enc"
rm -f "$OUT"/*.png
exit $RESULT
