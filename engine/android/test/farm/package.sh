#!/usr/bin/env bash
# The published app, opened to the test, and the test itself, in <folder>.
set -euo pipefail
VERSION=0.2.28
mkdir -p "$1/work/tests"
TOOLS=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
curl -sSfL "https://github.com/nelloascioneweb/retrodex/releases/download/v$VERSION/retrodex-$VERSION.apk" -o "$1/published.apk"
python3 open_engine.py "$1/published.apk" "$1/open.apk"
"$TOOLS/zipalign" -P 16 -f 4 "$1/open.apk" "$1/app.apk"
keytool -genkeypair -keystore "$1/key" -storepass android -keypass android -alias test -keyalg RSA -validity 30 -dname CN=test
"$TOOLS/apksigner" sign --ks "$1/key" --ks-pass pass:android "$1/app.apk"
ruby pages_game.rb "$1/work/tests/game"
cp go.sh "$1/work/tests/"
echo 'def test_nothing(): pass' > "$1/work/tests/test_pages.py"
touch "$1/work/requirements.txt"
(cd "$1/work" && zip -qr ../test.zip .)
cp spec.yml "$1/spec.yml"
