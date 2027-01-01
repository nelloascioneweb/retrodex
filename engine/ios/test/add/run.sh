#!/bin/bash
# Runs AddGameTests.swift (adding a game and the other pages, touched as a
# player does) with a small and a big iPhone and an iPad, on every iOS version
# of this Mac.
#   engine/ios/test/add/run.sh <Retrodex.app> <folder for the pictures>
# Only "Add game", typing a name in a game and playing with the phone upright,
# unless ADD_ALL=1: the other pages take much longer.
# ADD_ONLY="iPhone SE" tries just the devices with that in their name.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$1" && pwd)
mkdir -p "$2"; OUT=$(cd "$2" && pwd)
ID=io.github.nelloascioneweb.retrodex
WORK=$(mktemp -d); touch "$WORK/started"; FAILED=
TESTS=(-only-testing:AddGameTests/AddGameTests/test0Handheld -only-testing:AddGameTests/AddGameTests/test1Game -only-testing:AddGameTests/AddGameTests/test2GameAndPatch -only-testing:AddGameTests/AddGameTests/test7Keyboard
  -only-testing:AddGameTests/AddGameTests/test8UprightPad -only-testing:AddGameTests/AddGameTests/test9Fast -only-testing:AddGameTests/AddGameTests/test9PadSetup
  -only-testing:AddGameTests/AddGameTests/test9UprightKeyboard -only-testing:AddGameTests/AddGameTests/test10Saves -only-testing:AddGameTests/AddGameTests/test13Cover -only-testing:AddGameTests/AddGameTests/test3FilePicker)
[ "${ADD_ALL:-}" = 1 ] && TESTS=(-only-testing:AddGameTests)
# ADD_TEST=test0Handheld runs just that one: minutes, to look into something.
[ -n "${ADD_TEST:-}" ] && TESTS=("-only-testing:AddGameTests/AddGameTests/$ADD_TEST")

ruby "$HERE/../make_test_game.rb" "$WORK/AddGame"
mkdir -p "$WORK/patch/Data" && echo "a translation" > "$WORK/patch/Data/patch-test.txt"
(cd "$WORK" && zip -qr AddGame.zip AddGame && cd patch && zip -qr ../Patch.zip Data)
ruby "$HERE/touch_game.rb" "$WORK/TouchTest" && (cd "$WORK" && zip -qr TouchTest.zip TouchTest)
ruby "$HERE/touch_game.rb" "$WORK/TypeTest" type && (cd "$WORK" && zip -qr TypeTest.zip TypeTest)
# The same two for the phone upright, with saves of their own.
ruby "$HERE/touch_game.rb" "$WORK/UprightTouch" touch "Upright Touch" && (cd "$WORK" && zip -qr UprightTouch.zip UprightTouch)
ruby "$HERE/touch_game.rb" "$WORK/UprightType" type "Upright Type" && (cd "$WORK" && zip -qr UprightType.zip UprightType)
ruby "$HERE/touch_game.rb" "$WORK/FastTest" fast && (cd "$WORK" && zip -qr FastTest.zip FastTest)
# jsmolka's test ROM (MIT) and, when the workflow built it, our own DS program.
curl -sSfL -o "$WORK/StartGba.gba" https://raw.githubusercontent.com/jsmolka/gba-tests/master/arm/arm.gba || exit 1
# test10Saves: a game, and saves with the names and contents other emulators give them.
cp "$WORK/StartGba.gba" "$WORK/SaveTrip.gba"
mkdir "$WORK/saves"
head -c 1048576 /dev/urandom > "$WORK/saves/SenzaEstensione"
head -c 524288 /dev/urandom > "$WORK/Other.sav" && (cd "$WORK" && zip -q saves/InUnoZip.zip Other.sav)
{ cat "$WORK/Other.sav"; printf '|<--Snip above here to create a raw sav by excluding this DeSmuME savedata footer:'; head -c 40 /dev/zero; } > "$WORK/saves/DaDesmume.dsv"
head -c 1900000 /dev/urandom > "$WORK/saves/StatoRapido.svs"
[ -n "${ADD_DS_ROM:-}" ] && cp "$ADD_DS_ROM" "$WORK/StartDs.nds"
mkdir "$WORK/project" && ruby "$HERE/project.rb" "$WORK/project"
xcodebuild build-for-testing -project "$WORK/project/AddGameTests.xcodeproj" -scheme AddGameTests \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$WORK/build" ARCHS=arm64 > "$OUT/build.log" 2>&1 ||
  { tail -40 "$OUT/build.log"; exit 1; }
XCTESTRUN=$(ls "$WORK"/build/Build/Products/*.xctestrun)

# A simulator that has just been made keeps the Mac busy for minutes: on a slow
# Mac the first tests then ran out of time to start the app, to take a picture
# or to have a file from the picker. So they start once the Mac is quiet.
settle() { # name
  local start=$SECONDS quiet=0 idle
  while [ $((SECONDS - start)) -lt 420 ]; do
    idle=$(top -l 2 -n 0 -s 4 | awk '/CPU usage/ { i = $7 } END { print int(i) }')
    [ "${idle:-0}" -ge 50 ] && quiet=$((quiet + 1)) || quiet=0
    [ $quiet -ge 3 ] && break
  done
  echo "$1: the Mac is ${idle:-?}% idle after $((SECONDS - start)) s"
  [ $quiet -ge 3 ] || top -l 2 -n 8 -s 4 -o cpu -stats command,cpu | tail -8 | sed 's/^/busy: /'
}

# A test that stands still, or for which the app is never at rest (Xcode waits
# a minute for that before each touch), is ended after 15 minutes, and the log
# then says nothing of why. So it is looked at while it happens, up to three
# times a device: the last lines, and where the app and the test are.
RESTLESS='notification not received|never became idle|not idle'
stuck() { # name, device, log
  local size=-1 still=0 seen=0 told=0 now restless pid
  while sleep 20; do
    [ -f "$3" ] || continue
    now=$(stat -f%z "$3"); restless=$(grep -cE "$RESTLESS" "$3")
    [ "$now" = "$size" ] && still=$((still + 1)) || still=0
    size=$now
    [ $still -eq 12 ] || [ "$restless" -gt $((seen + 1)) ] || continue
    seen=$restless
    [ $((told += 1)) -le 3 ] || continue
    echo "stuck: $1, $restless waits for an app that does not rest, $((still * 20)) s without a line, after:"
    tail -25 "$3" | cut -c1-220 | sed 's/^/stuck:   /'
    for pid in $(pgrep -f "$2.*(Retrodex.app/Retrodex|AddGameTests-Runner)"); do
      echo "stuck: $(ps -o pid=,%cpu=,state=,comm= -p "$pid" | sed 's/.*\/Bundle\///')"
      sample "$pid" 2 -mayDie 2>/dev/null | sed -n '/^Call graph/,/^Total number/p' | head -90 | cut -c1-200 | sed 's/^/stuck:   /'
    done
  done
}

picked() { # file -> how the app describes a chosen file
  echo "{\"uri\":\"file://$DATA/tmp/$1\",\"name\":\"$1\",\"size\":$(stat -f%z "$WORK/$1")}"
}

xcrun simctl list runtimes
for RUNTIME in $(xcrun simctl list runtimes available -j | ruby -rjson -e 'puts JSON.parse(STDIN.read)["runtimes"].select{|r| r["platform"]=="iOS"}.group_by{|r| r["version"].to_i}.values.map{|v| v.max_by{|r| Gem::Version.new(r["version"])}["identifier"]}'); do
  for TYPE in "iPhone SE (3rd generation)" "iPhone 16 Pro Max" "iPad (10th generation)"; do
    [[ $TYPE == *"${ADD_ONLY:-}"* ]] || continue
    TRIED=1
    NAME=$(echo "$TYPE-${RUNTIME##*.}" | tr -cs 'A-Za-z0-9\n' '-')
    DEVICE=$(xcrun simctl create "$NAME" "$TYPE" "$RUNTIME") || { echo "::warning::no $NAME"; continue; }
    xcrun simctl bootstatus "$DEVICE" -b >/dev/null
    # The tests look for the Italian words, and ask for them each time they start
    # the app. On iOS 18 an app closed in the middle of a game sometimes came
    # back without what they asked, in the language of the device: a Library
    # that was there, in English, and was not found. So the device is Italian too.
    xcrun simctl spawn "$DEVICE" defaults write -g AppleLanguages -array it
    xcrun simctl spawn "$DEVICE" defaults write -g AppleLocale -string it_IT
    # A simulator has the Mac's keyboard attached: without this no app ever
    # shows the one on the screen, whatever it does.
    for D in com.apple.keyboard.preferences com.apple.Preferences; do
      xcrun simctl spawn "$DEVICE" defaults write $D AutomaticMinimizationEnabled -bool false
    done
    xcrun simctl install "$DEVICE" "$SRC"
    DATA=$(xcrun simctl get_app_container "$DEVICE" $ID data)
    mkdir -p "$DATA/tmp" && cp "$WORK/AddGame.zip" "$WORK/Patch.zip" "$WORK/TouchTest.zip" "$WORK/TypeTest.zip" "$WORK/UprightTouch.zip" "$WORK/UprightType.zip" "$WORK/FastTest.zip" "$WORK/StartGba.gba" "$WORK/SaveTrip.gba" "$DATA/tmp/"
    [ -f "$WORK/StartDs.nds" ] && cp "$WORK/StartDs.nds" "$DATA/tmp/" && export TEST_RUNNER_ADD_DS="[$(picked StartDs.nds)]"
    # The first start on a new simulator can take longer than the test waits.
    xcrun simctl launch "$DEVICE" $ID >/dev/null; sleep 20; xcrun simctl terminate "$DEVICE" $ID
    # What the Files app shows as "On My iPhone".
    xcrun simctl launch "$DEVICE" com.apple.DocumentsApp >/dev/null 2>&1; sleep 5
    SHARED="$HOME/Library/Developer/CoreSimulator/Devices/$DEVICE/data/Containers/Shared/AppGroup"
    for G in "$SHARED"/*/; do
      grep -qa "group.com.apple.FileProvider.LocalStorage" "$G/.com.apple.mobile_container_manager.metadata.plist" 2>/dev/null || continue
      mkdir -p "$G/File Provider Storage" && cp "$WORK/AddGame.zip" "$G/File Provider Storage/PickedGame.zip" && cp "$WORK"/saves/* "$G/File Provider Storage/" && FILES="$G/File Provider Storage" && echo "$NAME: a zip in Files"
    done
    settle "$NAME"
    stuck "$NAME" "$DEVICE" "$OUT/$NAME.log" & STUCK=$!
    TEST_RUNNER_ADD_SAID="$DATA/Library/Application Support/retrodex/saves" \
    TEST_RUNNER_ADD_GBA="[$(picked StartGba.gba)]" TEST_RUNNER_ADD_SAVES="[$(picked SaveTrip.gba)]" \
    TEST_RUNNER_ADD_GAME="[$(picked AddGame.zip)]" TEST_RUNNER_ADD_GAME_PATCH="[$(picked AddGame.zip),$(picked Patch.zip)]" \
    TEST_RUNNER_ADD_TOUCH="[$(picked TouchTest.zip)]" TEST_RUNNER_ADD_TYPE="[$(picked TypeTest.zip)]" \
    TEST_RUNNER_ADD_UPRIGHT_TOUCH="[$(picked UprightTouch.zip)]" TEST_RUNNER_ADD_UPRIGHT_TYPE="[$(picked UprightType.zip)]" TEST_RUNNER_ADD_FAST="[$(picked FastTest.zip)]" \
    TEST_RUNNER_ADD_TIMES="${ADD_TEST:+15}" TEST_RUNNER_ADD_PICTURES="$OUT" TEST_RUNNER_ADD_NAME="$NAME" \
      xcodebuild test-without-building -xctestrun "$XCTESTRUN" "${TESTS[@]}" -destination "id=$DEVICE" \
      -test-timeouts-enabled YES -default-test-execution-time-allowance 900 -maximum-test-execution-time-allowance 900 > "$OUT/$NAME.log" 2>&1
    CODE=$?
    kill $STUCK; wait $STUCK 2>/dev/null
    # A test that did not pass: what it did, with its times, to its last line.
    awk '/^Test Case .* started/ { n = 0; name = $0 } { line[n++] = $0 } /^Test Case .* passed/ { n = 0; name = "" }
      /^Test Case .* failed|exceeded execution time/ { if (name != "") { print "story: " name; for (i = (n > 120 ? n - 120 : 1); i < n; i++) print "story: " substr(line[i], 1, 200) } n = 0; name = "" }' "$OUT/$NAME.log"
    grep -E "add test:|error:|Test Case.*(passed|failed)|exceeded|Restarting after" "$OUT/$NAME.log"
    # What closed the app, if something did.
    for C in $(find ~/Library/Logs/DiagnosticReports "$DATA/../../../../Library/Logs/CrashReporter" -name 'Retrodex*.ips' -newer "$WORK/started" 2>/dev/null); do
      echo "::warning::$NAME: the app crashed"
      ruby -rjson -e 'a = JSON.parse(File.read(ARGV[0]).split("\n", 2)[1]); puts "crash: #{a["exception"]} #{a["termination"]} #{a["asi"]}"
        frame = ->(f) { "#{a["usedImages"][f["imageIndex"]]["name"]} #{f["symbol"]} +#{f["symbolLocation"] || f["imageOffset"]}" }
        a["threads"].each_with_index { |t, i|
          f = t["frames"] || []
          # Idle threads say nothing.
          next unless i == a["faultingThread"] || i == 0 || f.any? { |x| a["usedImages"][x["imageIndex"]]["name"] =~ /Retrodex|GL|QuartzCore/ }
          puts "crash: thread #{i} #{t["name"]} #{t["queue"]}#{" CRASHED" if i == a["faultingThread"]}"
          f.first(30).each { |x| puts "crash:   #{frame[x]}" } }
        r = a["vmRegionInfo"] and puts "crash: #{r}"' "$C" | cut -c1-400
    done
    touch "$WORK/started"
    for P in "$OUT/$NAME"-failed*.png; do
      [ -f "$P" ] || continue
      sips -s format jpeg -s formatOptions 40 -Z 480 "$P" --out "$WORK/shot.jpg" >/dev/null 2>&1 &&
        echo "picture $(basename "$P" .png): $(base64 -i "$WORK/shot.jpg" | tr -d '\n')"
    done
    if grep -q "test10Saves.*passed" "$OUT/$NAME.log"; then
      SAV=$(find "$DATA/Library/Application Support/retrodex/saves" -path "*SaveTrip*" -name game.sav | head -1)
      if cmp "$WORK/saves/SenzaEstensione" "$FILES/SaveTrip.sav" && cmp "$WORK/saves/SenzaEstensione" "$SAV"; then echo "$NAME: the save came back from its file, byte for byte"
      else echo "::error::$NAME: the save that came back is another one"; FAILED=1; fi
    fi
    # A file that the system's picker does not hand over: what the system says of it.
    if grep -q "'Open' does nothing" "$OUT/$NAME.log"; then
      xcrun simctl spawn "$DEVICE" log show --last 20m --style compact --predicate '(process CONTAINS "fileprovider" OR process CONTAINS "FileProvider" OR process CONTAINS "DocumentManager" OR process == "Retrodex" OR process == "Files" OR process CONTAINS "filecoordination") AND (eventMessage CONTAINS "DaDelta" OR eventMessage CONTAINS[c] "import" OR eventMessage CONTAINS[c] "pick" OR messageType == error OR messageType == fault)' 2>/dev/null | cut -c1-500 | tail -300 | sed 's/^/files: /'
    fi
    if [ -n "${ADD_TEST:-}" ]; then
      xcrun simctl spawn "$DEVICE" log show --last 10m --style compact --predicate 'process == "Retrodex" AND (eventMessage CONTAINS[c] "retrodex" OR eventMessage CONTAINS "xception" OR eventMessage CONTAINS "main thread")' 2>/dev/null | cut -c1-600 | tail -150
      [ $CODE -eq 0 ] || { echo "::error::$NAME: $ADD_TEST failed"; FAILED=1; }
      xcrun simctl delete "$DEVICE"
      continue
    fi
    for P in "$OUT/$NAME"-keyboard*.png "$OUT/$NAME"-typed*.png "$OUT/$NAME"-pad.png "$OUT/$NAME"-speed*.png "$OUT/$NAME"-upright*.png; do
      [ -f "$P" ] || continue
      sips -s format jpeg -s formatOptions 40 -Z 480 "$P" --out "$WORK/shot.jpg" >/dev/null 2>&1 &&
        echo "picture $(basename "$P" .png): $(base64 -i "$WORK/shot.jpg" | tr -d '\n')"
    done
    GAMES="$DATA/Library/Application Support/retrodex/games"
    N=$(find "$GAMES" -name Game.ini | wc -l | tr -d ' '); P=$(find "$GAMES" -name patch-test.txt | wc -l | tr -d ' ')
    echo "$NAME: $N games, $P with the patch"
    [ $CODE -eq 0 ] && [ "$N" -ge 1 ] && [ "$P" -eq 1 ] || { echo "::error::$NAME: a test failed or the game was not added"; FAILED=1; }
    SAVES="$DATA/Library/Application Support/retrodex/saves"
    said() { find "$SAVES" -path "*/$1/*" -name "$2" -exec cat {} + 2>/dev/null; } # game folder, file -> what the game wrote
    TYPED=$(said TypeTest typed.txt)
    echo "$NAME: typed in the game: '$TYPED'"
    [ "$TYPED" = "ciao ciao ciao " ] || { echo "::error::$NAME: typing a name in a game does not work"; FAILED=1; }
    FAST=$(said FastTest fast.txt)
    echo "$NAME: words typed fast: $(echo "$FAST" | grep -cx caprioletasdorata) of 12 right"
    [ "$(echo "$FAST" | grep -cx caprioletasdorata)" = 12 ] || {
      echo "::error::$NAME: letters are lost while typing fast"; FAILED=1; echo "$FAST"
      xcrun simctl spawn "$DEVICE" log show --last 20m --style compact --predicate 'eventMessage CONTAINS "[Retrodex] typing"' 2>/dev/null | grep -o "typing .*"; }
    TYPED=$(said UprightType typed.txt)
    echo "$NAME: typed in the game, upright: '$TYPED'"
    [ "$TYPED" = "ciao ciao ciao " ] || { echo "::error::$NAME: typing a name in a game played upright does not work"; FAILED=1; }
    # X and START send the same key.
    for GAME in UprightTouch $([ "${ADD_ALL:-}" = 1 ] && echo TouchTest); do
      KEYS=$(said $GAME touches.txt | sort -u | tr '\n' ' ')
      echo "$NAME: keys $GAME got: $KEYS"
      [ "$KEYS" = "A C D DOWN LEFT Q RIGHT UP W X Z " ] || { echo "::error::$NAME: some buttons do not reach $GAME"; FAILED=1; }
      SPEEDS=$(said $GAME speeds.txt | tr '\n' ' ')
      echo "$NAME: speeds of $GAME: $SPEEDS"
      [ "$SPEEDS" = "1x 2x 3x 1x " ] || { echo "::error::$NAME: the speed button does not go 2x, 3x, 1x in $GAME"; FAILED=1; }
    done
    xcrun simctl delete "$DEVICE"
  done
done
[ -n "${TRIED:-}" ] || { echo "::error::no device has \"${ADD_ONLY:-}\" in its name"; exit 1; }
[ -z "$FAILED" ]
