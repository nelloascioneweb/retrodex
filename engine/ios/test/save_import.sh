#!/bin/bash
# A player's save goes into a real game as the player does it: "Import saves",
# the file picked in Files, then the game started again up to "Continue".
#
#   save_import.sh <slug> [name the file has for the player]
#
# Needs DEVICE (booted), GAMES_REPO, GAMES_TOKEN, KEY, KEY2 and Retrodex.app in
# the current folder. <slug>-save.dsv.enc is in the same private release as the
# games. The log is public: the pictures go in out/<slug>/play/pictures.enc.
set -uo pipefail
GAME=$1; FILE=${2:-"bndlssblck2 v1.0.9.dsv"}
APP=io.github.nelloascioneweb.retrodex
ROOT=$(pwd); HERE=$(cd "$(dirname "$0")" && pwd); OUT=$ROOT/out/$GAME/play
WORK=$(mktemp -d); mkdir -p "$OUT" "$WORK/enc"
DATA=
cleanup() { rm -rf "$WORK"; [ -n "$DATA" ] && rm -rf "$DATA/tmp" "$DATA/Library/Application Support/retrodex"; xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1; }
trap cleanup EXIT

GH_TOKEN=$GAMES_TOKEN gh release download ios-test-games -R "$GAMES_REPO" -D "$WORK/enc" -p "$GAME.zip.enc*" -p "$GAME-patch.zip.enc*" -p "boundlessblack2-save.dsv.enc" || exit 1
OPENSSL=$(brew --prefix openssl@3)/bin/openssl
printf '%s' "$KEY" > "$WORK/k1"; printf '%s' "$KEY2" > "$WORK/k2"
for k in 1 2; do perl -0777 -pe 's/^\xEF\xBB\xBF//; s/[\r\n \t]//g' "$WORK/k$k" > "$WORK/k${k}c"; done
opened() { # encrypted name -> where; the end of the check tells a right key from a wrong one
  if ls "$WORK/enc/$1".enc.part* >/dev/null 2>&1; then cat "$WORK/enc/$1".enc.part* > "$WORK/enc/$1.enc"; fi
  [ -f "$WORK/enc/$1.enc" ] || return 1
  for k in k1 k2 k1c k2c; do
    "$OPENSSL" enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass "file:$WORK/$k" -in "$WORK/enc/$1.enc" -out "$2" 2>/dev/null || continue
    case $1 in *.zip) bsdtar -tf "$2" >/dev/null 2>&1 && return 0 ;; *) [ "$(stat -f%z "$2")" = 1048576 ] && return 0 ;; esac
  done
  echo "cannot decrypt $1"; exit 1
}
opened "$GAME.zip" "$WORK/$GAME.zip" || { echo "no $GAME"; exit 1; }
opened boundlessblack2-save.dsv "$WORK/$FILE" || { echo "no save"; exit 1; }
DONE="import ok"; PATCH=; opened "$GAME-patch.zip" "$WORK/patch.zip" && PATCH=yes && DONE="patch ok"
WANT=$(shasum -a 256 < "$WORK/$FILE")

xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1
xcrun simctl install "$DEVICE" Retrodex.app
xcrun simctl launch "$DEVICE" $APP >/dev/null; sleep 15; xcrun simctl terminate "$DEVICE" $APP
DATA=$(xcrun simctl get_app_container "$DEVICE" $APP data); mkdir -p "$DATA/tmp"
mv "$WORK/$GAME.zip" "$DATA/tmp/"; ITEM="$DATA/tmp/$GAME.zip"
[ -n "$PATCH" ] && mv "$WORK/patch.zip" "$DATA/tmp/" && ITEM="$ITEM+$DATA/tmp/patch.zip"
SIMCTL_CHILD_RETRODEX_IMPORT_ZIP="$ITEM" xcrun simctl launch --stdout="$WORK/import.txt" --stderr="$WORK/import-err.txt" "$DEVICE" $APP >/dev/null
for i in $(seq 600); do grep -q "import failed\|$DONE" "$WORK/import.txt" && break; sleep 1; done
DIR=$(sed -n 's/^\[retrodex\] import ok: //p' "$WORK/import.txt" | tail -1)
[ -n "$DIR" ] || { echo "$GAME: import failed"; grep "import" "$WORK/import.txt"; exit 1; }
xcrun simctl terminate "$DEVICE" $APP; rm -rf "$DATA/tmp"/*.zip
NAME=$(basename "$DIR"); SAVES="$DATA/Library/Application Support/retrodex/saves/$NAME"
TITLE=$(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["title"]' "$DIR/retrodex.json")

# What the Files app shows as "On My iPhone".
xcrun simctl launch "$DEVICE" com.apple.DocumentsApp >/dev/null 2>&1; sleep 8
for G in "$HOME/Library/Developer/CoreSimulator/Devices/$DEVICE/data/Containers/Shared/AppGroup"/*/; do
  grep -qa "group.com.apple.FileProvider.LocalStorage" "$G/.com.apple.mobile_container_manager.metadata.plist" 2>/dev/null || continue
  mkdir -p "$G/File Provider Storage" && cp "$WORK/$FILE" "$G/File Provider Storage/" && echo "the save is in Files"
done
gem list -i xcodeproj >/dev/null || sudo gem install xcodeproj -v 1.27.0 --no-document
mkdir "$WORK/project" && ruby "$HERE/add/project.rb" "$WORK/project"
STEM=${FILE%.*}
TEST_RUNNER_ADD_PICTURES="$OUT" TEST_RUNNER_ADD_NAME=ui TEST_RUNNER_ADD_REAL_GAME="$TITLE" TEST_RUNNER_ADD_REAL_FILE="$STEM" \
  xcodebuild test -project "$WORK/project/AddGameTests.xcodeproj" -scheme AddGameTests -destination "id=$DEVICE" \
  -derivedDataPath "$WORK/build" -only-testing:AddGameTests/AddGameTests/test11RealSave > "$WORK/ui.log" 2>&1
grep -E "add test:|error:|Test Case.*(passed|failed)" "$WORK/ui.log" | cut -c1-600
RESULT=0
grep -q "test11RealSave.*passed" "$WORK/ui.log" || { RESULT=1; tail -20 "$WORK/ui.log" | cut -c1-300; }
same() { [ -f "$SAVES/game.sav" ] && [ "$(shasum -a 256 < "$SAVES/game.sav")" = "$WANT" ] && echo same || echo "different ($(stat -f%z "$SAVES/game.sav" 2>/dev/null || echo none) bytes)"; }
echo "$GAME: the save in the app after the import: $(same)"
[ "$(same)" = same ] || RESULT=1

# Past the title and into "Continue", the first of the menu.
printf 'wait 25\nshot 1\nkeys sasa 3\nshot 2\nkeys aa 4\nshot 3\nkeys aaa 4\nshot 4\nwait 10\nshot 5\nkeys rl 1\nwait 2\nshot 6\nexit\n' > "$DATA/tmp/s.txt"
SIMCTL_CHILD_RETRODEX_AUTOPLAY="$NAME" SIMCTL_CHILD_RETRODEX_TEST_EMU_SCRIPT="$DATA/tmp/s.txt" \
  xcrun simctl launch --stdout="$WORK/play.txt" --stderr="$WORK/play-err.txt" "$DEVICE" $APP >/dev/null
for i in $(seq 60); do grep -q "game closed" "$WORK/play.txt" && break; sleep 5; done
grep -hi "retrodex-emu\|script done" "$WORK/play.txt" | cut -c1-200 | head -40
grep -q "game closed" "$WORK/play.txt" || { echo "$GAME: did not close"; RESULT=1; }
echo "$GAME: the save after playing: $(same)"
cp "$SAVES"/test-*.png "$OUT/" 2>/dev/null
tar -cf - -C "$OUT" $(cd "$OUT" && ls ./*.png) | "$OPENSSL" enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass "file:$WORK/k2c" -out "$OUT/pictures.enc"
rm -f "$OUT"/*.png
exit $RESULT
