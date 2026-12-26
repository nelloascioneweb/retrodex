#!/bin/bash
# "Button layout" on a simulator: moves the on-screen buttons of an RPG Maker,
# a GBA and a DS game (upright and on its side), and the two DS screens, with the pages' own test
# script (RETRODEX_TEST_PAD), saves, and starts the game again. Then the RPG
# Maker and the GBA game with the phone upright, the choice of the Settings
# (RETRODEX_TEST_UPRIGHT): the picture above the buttons, moved too, and the
# places of the phone on its side left as they were.
#   engine/ios/test/pad.sh <device> <name for the pictures>
# Needs TestGame.zip and hb/ (see .github/workflows/ios-check.yml).
APP=io.github.nelloascioneweb.retrodex
DEVICE=$1; NAME=$2; FAILED=
mkdir -p shots
DATA=$(xcrun simctl get_app_container "$DEVICE" $APP data)
mkdir -p "$DATA/tmp"
shot() { xcrun simctl io "$DEVICE" screenshot "shots/pad-$NAME-$1.png" >/dev/null 2>&1 || true; }

# trial <kind> <game file> [VAR=value...]
trial() {
  local kind=$1 file=$2; shift 2
  local log="$PWD/shots/pad-$NAME-$kind.txt"
  cp "$file" "$DATA/tmp/"
  xcrun simctl terminate "$DEVICE" $APP 2>/dev/null
  env "$@" SIMCTL_CHILD_RETRODEX_IMPORT_ZIP="$DATA/tmp/$(basename "$file")" SIMCTL_CHILD_RETRODEX_AUTOPLAY=@imported \
    SIMCTL_CHILD_RETRODEX_TEST_PAD=8 xcrun simctl launch --stdout="$log" "$DEVICE" $APP
  # Pictures all along: how long a start takes changes from one Mac to another.
  for i in $(seq -w 1 21); do
    sleep 2; shot "$kind-$i"
    if grep -q "pad test: $kind saved" "$log" 2>/dev/null; then sleep 2; shot "$kind-saved"; break; fi
  done
  grep "pad test" "$log"
  grep -q "pad test: $kind START back ok" "$log" && grep -q "pad test: $kind clashes 0" "$log" &&
    grep -Eq "pad test: $kind saved (.*;)?A:" "$log" && ! grep -q WRONG "$log" &&
    { [[ $kind != ds-* ]] || grep -Eq "pad test: $kind screens saved upper:.*;touch:" "$log"; } || { echo "::error::$NAME $kind: the buttons were not moved"; FAILED=1; }
  [[ $kind != *-portrait || $kind == ds-* ]] && return
  grep "upright test" "$log"
  grep -q "upright test: start ok" "$log" && grep -q "pad test: $kind picture moved ok" "$log" &&
    grep -Eq "pad test: $kind screens saved upper:" "$log" || { echo "::error::$NAME $kind: the game is not upright with its picture above the buttons"; FAILED=1; }
}
# What is kept on this simulator for a kind of layout.
kept() {
  xcrun simctl terminate "$DEVICE" $APP 2>/dev/null; sleep 2
  python3 -c 'import plistlib, sys; print(plistlib.load(open(sys.argv[1], "rb")).get(sys.argv[2], ""))' \
    "$DATA/Library/Preferences/$APP.plist" "retrodex.pad.$1" 2>/dev/null
}

# The test game closes itself after 10 seconds: here it must stay.
trial rpg TestGame.zip SIMCTL_CHILD_RETRODEX_TEST_FRAMES=6000
# Another start: the buttons are where they were left, and the menu says so.
xcrun simctl terminate "$DEVICE" $APP 2>/dev/null
SIMCTL_CHILD_RETRODEX_TEST_FRAMES=6000 SIMCTL_CHILD_RETRODEX_AUTOPLAY=TestGame SIMCTL_CHILD_RETRODEX_TEST_MENU=9 xcrun simctl launch "$DEVICE" $APP
for i in 1 2 3 4 5; do sleep 3; shot "rpg-again-$i"; done
trial gba hb/arm.gba
# Upright: other places, and those of the phone on its side stay.
RPG=$(kept rpg); GBA=$(kept gba)
trial rpg-portrait TestGame.zip SIMCTL_CHILD_RETRODEX_TEST_FRAMES=6000 SIMCTL_CHILD_RETRODEX_TEST_UPRIGHT=1
grep -q "upright test: turned ok" "$PWD/shots/pad-$NAME-rpg-portrait.txt" || { echo "::error::$NAME: an upright game turned with the phone"; FAILED=1; }
# Another start: picture and buttons where they were left.
xcrun simctl terminate "$DEVICE" $APP 2>/dev/null
SIMCTL_CHILD_RETRODEX_TEST_FRAMES=6000 SIMCTL_CHILD_RETRODEX_TEST_UPRIGHT=1 SIMCTL_CHILD_RETRODEX_AUTOPLAY=TestGame SIMCTL_CHILD_RETRODEX_TEST_MENU=9 xcrun simctl launch "$DEVICE" $APP
for i in 1 2 3 4 5; do sleep 3; shot "rpg-portrait-again-$i"; done
trial gba-portrait hb/arm.gba SIMCTL_CHILD_RETRODEX_TEST_UPRIGHT=1
[ -n "$RPG" ] && [ "$(kept rpg)" = "$RPG" ] && [ "$(kept gba)" = "$GBA" ] ||
  { echo "::error::$NAME: playing upright changed the places of the phone on its side ($RPG / $(kept rpg), $GBA / $(kept gba))"; FAILED=1; }
if [ -f hb/RetrodexDS.nds ]; then
  trial ds-portrait hb/RetrodexDS.nds
  trial ds-landscape hb/RetrodexDS.nds SIMCTL_CHILD_RETRODEX_TEST_TURN=1
  # Turned while it starts, with the page open, and many times in a row.
  log="$PWD/shots/pad-$NAME-turns.txt"
  cp hb/RetrodexDS.nds "$DATA/tmp/"
  xcrun simctl terminate "$DEVICE" $APP 2>/dev/null
  SIMCTL_CHILD_RETRODEX_IMPORT_ZIP="$DATA/tmp/RetrodexDS.nds" SIMCTL_CHILD_RETRODEX_AUTOPLAY=@imported SIMCTL_CHILD_RETRODEX_TEST_TURNS=1 \
    xcrun simctl launch --stdout="$log" "$DEVICE" $APP
  for i in $(seq -w 1 40); do
    sleep 1.5; shot "turns-$i"
    grep -q "turn test: done" "$log" 2>/dev/null && break
  done
  grep "turn test" "$log"
  grep -q "turn test: done" "$log" && ! grep -q "turn test:.*WRONG" "$log" || { echo "::error::$NAME: the screens after a turn"; FAILED=1; }
fi
xcrun simctl terminate "$DEVICE" $APP 2>/dev/null
[ -z "$FAILED" ]
