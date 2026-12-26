#!/bin/bash
# Why does the keyboard not open in a game? Looks inside the app with the
# debugger, in the Library and in a game that asks for a name.
#   engine/ios/test/add/keyboard_why.sh <Retrodex.app>
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); SRC=$(cd "$1" && pwd); ID=io.github.nelloascioneweb.retrodex
WORK=$(mktemp -d)
ruby "$HERE/touch_game.rb" "$WORK/TypeTest" type && (cd "$WORK" && zip -qr TypeTest.zip TypeTest)
look() {
  WHY=$1 perl -e 'alarm 240; exec @ARGV' xcrun lldb --batch -o "command script import $HERE/keyboard_why.py" -o why 2>&1 | grep -E "why:|picture|error" 
}
for RUNTIME in $(xcrun simctl list runtimes available -j | ruby -rjson -e 'puts JSON.parse(STDIN.read)["runtimes"].select{|r| r["platform"]=="iOS"}.max_by{|r| Gem::Version.new(r["version"])}["identifier"]'); do
  export DEVICE=$(xcrun simctl create why "iPad (10th generation)" "$RUNTIME")
  echo "why: $RUNTIME"
  xcrun simctl bootstatus "$DEVICE" -b >/dev/null
  xcrun simctl install "$DEVICE" "$SRC"
  export APP_PID=$(xcrun simctl launch "$DEVICE" $ID | awk '{print $NF}'); sleep 25
  look library
  xcrun simctl terminate "$DEVICE" $ID
  DATA=$(xcrun simctl get_app_container "$DEVICE" $ID data); mkdir -p "$DATA/tmp"; cp "$WORK/TypeTest.zip" "$DATA/tmp/"
  xcrun simctl spawn "$DEVICE" log stream --level debug --predicate 'process == "Retrodex"' > "$WORK/app.log" 2>&1 & LOG=$!
  export APP_PID=$(SIMCTL_CHILD_RETRODEX_IMPORT_ZIP="$DATA/tmp/TypeTest.zip" SIMCTL_CHILD_RETRODEX_AUTOPLAY=@imported \
    xcrun simctl launch --stdout="$WORK/out.txt" --stderr="$WORK/err.txt" "$DEVICE" $ID | awk '{print $NF}')
  sleep 45
  look game
  kill $LOG; cat "$WORK/out.txt" "$WORK/err.txt" | tail -30
  grep -iE "keyboard|responder|textinput" "$WORK/app.log" | cut -c1-260 | head -120
  xcrun simctl delete "$DEVICE"
done
