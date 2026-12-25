#!/bin/bash
# Runs AddGameTests.swift with a small and a big iPhone and an iPad, on every
# iOS version of this Mac.
#   engine/ios/test/add/run.sh <Retrodex.app> <folder for the pictures>
# ADD_ONLY="iPhone SE" tries just the devices with that in their name.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$1" && pwd)
mkdir -p "$2"; OUT=$(cd "$2" && pwd)
ID=io.github.nelloascioneweb.retrodex
WORK=$(mktemp -d); FAILED=

ruby "$HERE/../make_test_game.rb" "$WORK/AddGame"
mkdir -p "$WORK/patch/Data" && echo "a translation" > "$WORK/patch/Data/patch-test.txt"
(cd "$WORK" && zip -qr AddGame.zip AddGame && cd patch && zip -qr ../Patch.zip Data)
mkdir "$WORK/project" && ruby "$HERE/project.rb" "$WORK/project"
xcodebuild build-for-testing -project "$WORK/project/AddGameTests.xcodeproj" -scheme AddGameTests \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$WORK/build" ARCHS=arm64 > "$OUT/build.log" 2>&1 ||
  { tail -40 "$OUT/build.log"; exit 1; }
XCTESTRUN=$(ls "$WORK"/build/Build/Products/*.xctestrun)

picked() { # file -> how the app describes a chosen file
  echo "{\"uri\":\"file://$DATA/tmp/$1\",\"name\":\"$1\",\"size\":$(stat -f%z "$WORK/$1")}"
}

xcrun simctl list runtimes
for RUNTIME in $(xcrun simctl list runtimes available -j | ruby -rjson -e 'puts JSON.parse(STDIN.read)["runtimes"].select{|r| r["platform"]=="iOS"}.group_by{|r| r["version"].to_i}.values.map{|v| v.max_by{|r| Gem::Version.new(r["version"])}["identifier"]}'); do
  for TYPE in "iPhone SE (3rd generation)" "iPhone 16 Pro Max" "iPad (10th generation)"; do
    [[ $TYPE == *"${ADD_ONLY:-}"* ]] || continue
    NAME=$(echo "$TYPE-${RUNTIME##*.}" | tr -cs 'A-Za-z0-9\n' '-')
    DEVICE=$(xcrun simctl create "$NAME" "$TYPE" "$RUNTIME") || { echo "::warning::no $NAME"; continue; }
    xcrun simctl bootstatus "$DEVICE" -b >/dev/null
    xcrun simctl install "$DEVICE" "$SRC"
    DATA=$(xcrun simctl get_app_container "$DEVICE" $ID data)
    mkdir -p "$DATA/tmp" && cp "$WORK/AddGame.zip" "$WORK/Patch.zip" "$DATA/tmp/"
    TEST_RUNNER_ADD_GAME="[$(picked AddGame.zip)]" TEST_RUNNER_ADD_GAME_PATCH="[$(picked AddGame.zip),$(picked Patch.zip)]" \
    TEST_RUNNER_ADD_PICTURES="$OUT" TEST_RUNNER_ADD_NAME="$NAME" \
      xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$DEVICE" > "$OUT/$NAME.log" 2>&1
    CODE=$?
    grep -E "add test:|error:|Test Case.*(passed|failed)" "$OUT/$NAME.log"
    GAMES="$DATA/Library/Application Support/retrodex/games"
    N=$(find "$GAMES" -name Game.ini | wc -l | tr -d ' '); P=$(find "$GAMES" -name patch-test.txt | wc -l | tr -d ' ')
    echo "$NAME: $N games, $P with the patch"
    [ $CODE -eq 0 ] && [ "$N" -ge 1 ] && [ "$P" -eq 1 ] || { echo "::error::$NAME: the game was not added"; FAILED=1; }
    xcrun simctl delete "$DEVICE"
  done
done
[ -z "$FAILED" ]
