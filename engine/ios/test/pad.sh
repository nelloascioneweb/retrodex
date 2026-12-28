#!/bin/bash
# "Button layout" on a simulator: moves the on-screen buttons of an RPG Maker,
# a GBA and a DS game (upright and on its side), and the two DS screens, with the pages' own test
# script (RETRODEX_TEST_PAD), saves, and starts the game again. Then the RPG
# Maker and the GBA game with the phone upright, the choice of the Settings
# (RETRODEX_TEST_UPRIGHT): the picture above the buttons, moved too, and the
# places of the phone on its side left as they were. Last, the same page opened
# from the Settings, where no game runs.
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
#   kept <kind>          something is expected
#   kept <kind> -        nothing is expected
#   kept <kind> <text>   this text is expected
# The file of the preferences is written some time after the app saved, and
# not at once when the app is closed: read too soon it still tells what was
# there before. So it is read until it tells what is expected, for half a
# minute, and what it tells at the end is the answer.
kept() {
  local now i
  xcrun simctl terminate "$DEVICE" $APP 2>/dev/null
  for i in $(seq 1 15); do
    sleep 2
    now=$(python3 -c 'import plistlib, sys; print(plistlib.load(open(sys.argv[1], "rb")).get(sys.argv[2], ""))' \
      "$DATA/Library/Preferences/$APP.plist" "retrodex.pad.$1" 2>/dev/null)
    case "${2-}" in
      "") [ -n "$now" ] && break ;;
      -) [ -z "$now" ] && break ;;
      *) [ "$now" = "$2" ] && break ;;
    esac
  done
  if [ "$i" -gt 1 ]; then echo "kept $1: read $i times" >&2; fi
  echo "$now"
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
RPG2=$(kept rpg "$RPG"); GBA2=$(kept gba "$GBA")
[ -n "$RPG" ] && [ -n "$GBA" ] && [ "$RPG2" = "$RPG" ] && [ "$GBA2" = "$GBA" ] ||
  { echo "::error::$NAME: playing upright changed the places of the phone on its side ($RPG / $RPG2, $GBA / $GBA2)"; FAILED=1; }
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
# "Button and screen layout" opened from the Settings, with no game running
# (RETRODEX_TEST_PAD_SETUP): the same page over a sample picture, which saves
# and gives the app back.
#   setup <kind of games> <kind of layout it must save> [VAR=value...]
setup() {
  local games=$1 kind=$2; shift 2
  local log="$PWD/shots/pad-$NAME-setup-$games.txt"
  xcrun simctl terminate "$DEVICE" $APP 2>/dev/null; sleep 2
  # The app forgets the places first, in a start of its own: what is kept at
  # the end was saved by the page.
  SIMCTL_CHILD_RETRODEX_TEST_PAD_FORGET=1 xcrun simctl launch "$DEVICE" $APP; sleep 8
  [ -z "$(kept "${kind%%|*}" -)" ] || { echo "::error::$NAME: the places were not forgotten before the page of the Settings"; FAILED=1; }
  env "$@" SIMCTL_CHILD_RETRODEX_TEST_PAD_SETUP="$games" xcrun simctl launch --stdout="$log" "$DEVICE" $APP
  for i in $(seq -w 1 30); do
    sleep 2; shot "setup-$games-$i"
    grep -q "pad setup test: $games closed" "$log" 2>/dev/null && break
  done
  sleep 2; shot "setup-$games-closed"
  grep -E "pad (setup )?test" "$log"
  grep -q "pad setup test: $games open ok" "$log" && grep -q "pad setup test: $games closed ok" "$log" &&
    grep -Eq "pad test: ($kind) saved (.*;)?A:" "$log" && ! grep -q WRONG "$log" ||
    { echo "::error::$NAME: button and screen layout from the Settings, $games games"; FAILED=1; return; }
  local saved; saved=$(sed -En "s/^pad test: ($kind) saved .*/\\1/p" "$log" | head -1)
  local file; file=$(kept "$saved")
  # And what the app itself finds at another start: the page opens again with
  # the buttons where it left them, so the same moves take them further and
  # other places are saved. Not always: upright the moves end against the
  # edge, at the same places again, which tells nothing. So either proof is
  # enough, the file or other places, and one of them there must be.
  local first; first=$(grep -E "^pad test: ($kind) saved " "$log" | head -1)
  xcrun simctl terminate "$DEVICE" $APP 2>/dev/null; sleep 2
  env "$@" SIMCTL_CHILD_RETRODEX_TEST_PAD_SETUP="$games" xcrun simctl launch --stdout="$log.again" "$DEVICE" $APP
  for i in $(seq -w 1 30); do
    sleep 2
    grep -q "pad setup test: $games closed" "$log.again" 2>/dev/null && break
  done
  shot "setup-$games-again"
  local second; second=$(grep -E "^pad test: ($kind) saved " "$log.again" | head -1)
  echo "kept in the file: ${file:-nothing}"
  echo "again: $second"
  [ -n "$second" ] || { echo "::error::$NAME: the page of the Settings did not open and save a second time, $games games"; FAILED=1; }
  [ -n "$file" ] || [ "$second" != "$first" ] ||
    { echo "::error::$NAME: nothing kept for $saved after the page of the Settings"; FAILED=1; }
}
setup rpg rpg
setup gba gba-portrait SIMCTL_CHILD_RETRODEX_TEST_UPRIGHT=1
grep -q "pad test: gba-portrait picture moved ok" "$PWD/shots/pad-$NAME-setup-gba.txt" || { echo "::error::$NAME: the sample picture did not move"; FAILED=1; }
# A DS game turns with the phone, whatever the Settings say: either way here.
setup ds "ds-portrait|ds-landscape" SIMCTL_CHILD_RETRODEX_TEST_UPRIGHT=1
xcrun simctl terminate "$DEVICE" $APP 2>/dev/null
[ -z "$FAILED" ]
