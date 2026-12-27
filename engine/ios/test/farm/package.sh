#!/bin/bash
# Makes what the device farm needs: the app and its test, each in an .ipa. Both
# are signed only for show, the farm signs them again for its own iPhones.
#   engine/ios/test/farm/package.sh <Retrodex.app for real iPhones> <output folder>
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); APP=$(cd "$1" && pwd); mkdir -p "$2"; OUT=$(cd "$2" && pwd)
WORK=$(mktemp -d)
ruby "$HERE/stress_game.rb" "$WORK/StressTest"
(cd "$WORK" && zip -qr game.zip StressTest)
mkdir "$WORK/project"
GAME=$(base64 -i "$WORK/game.zip" | tr -d '\n') ruby "$HERE/project.rb" "$WORK/project"
xcodebuild build-for-testing -project "$WORK/project/FarmTests.xcodeproj" -scheme FarmTests \
  -destination 'generic/platform=iOS' -derivedDataPath "$WORK/build" > "$OUT/build.log" 2>&1 || { tail -40 "$OUT/build.log"; exit 1; }

pack() { # app name
  mkdir -p "$WORK/$2/Payload" && cp -R "$1" "$WORK/$2/Payload/"
  local bundle; bundle=$(ls -d "$WORK/$2/Payload/"*.app)
  find "$bundle" \( -name '*.framework' -o -name '*.dylib' -o -name '*.xctest' \) -depth -print0 | xargs -0 -n1 codesign --force --sign -
  codesign --force --sign - "$bundle"
  (cd "$WORK/$2" && zip -qry "$OUT/$2.ipa" Payload)
}
pack "$APP" app
pack "$(ls -d "$WORK"/build/Build/Products/*-iphoneos/*-Runner.app)" test
ls -la "$OUT"
