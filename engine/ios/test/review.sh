#!/bin/bash
# The battle of the Library (src/lib/review) and Apple's window with the stars,
# on a simulator: writes 5 hours of play, with a game left an hour ago and a save
# half an hour later, in the app's storage and opens the app. Only pictures:
# they are looked at by a person.
#   engine/ios/test/review.sh <device> <name for the pictures>
APP=io.github.nelloascioneweb.retrodex
DEVICE=$1; NAME=$2
mkdir -p shots
DATA=$(xcrun simctl get_app_container "$DEVICE" $APP data)
xcrun simctl terminate "$DEVICE" $APP 2>/dev/null; sleep 2
STORE=$(find "$DATA/Library" -type d -name 'RCTAsyncLocalStorage_V1' | head -1)
[ -n "$STORE" ] || STORE="$DATA/Library/Application Support/$APP/RCTAsyncLocalStorage_V1"
# The reports of the tests before this one would put the battle off for a week.
find "$DATA/Library/Application Support/retrodex" -maxdepth 2 -type d -name '*report*' -print -exec sh -c 'rm -f "$1"/*' _ {} \;
python3 - "$STORE" "$DATA/Library/Application Support/retrodex" <<'PY'
import json, os, sys, time
store, root = sys.argv[1:]
os.makedirs(store, exist_ok=True)
path = os.path.join(store, "manifest.json")
data = json.load(open(path)) if os.path.exists(path) else {}
print("storage:", path, sorted(data))
game = next(d for d, _, files in os.walk(os.path.join(root, "games")) if "retrodex.json" in files or "Game.ini" in files)
start = time.time() - 3600
data.update({
    "retrodex.guide.seen": "1",
    "retrodex.anonymousData.asked": "1",
    "retrodex.lastPlayed": json.dumps({game: {"last": start * 1000 // 1, "totalMs": 5 * 3600 * 1000, "added": start * 1000 // 1, "open": start * 1000 // 1}}),
})
data.pop("retrodex.review", None)
json.dump(data, open(path, "w"))
saves = os.path.join(root, "saves", os.path.basename(game))
os.makedirs(saves, exist_ok=True)
# The test games write no save of their own. An empty one does not count, and of
# a GBA or DS game only game.sav does (RetrodexCloudSaves.swift).
rpg = os.path.exists(os.path.join(game, "Game.ini"))
save = os.path.join(saves, "Game.rxdata" if rpg else "game.sav")
if not os.path.exists(save) or not os.path.getsize(save):
    open(save, "wb").write(b"test")
for d, _, files in os.walk(os.path.join(root, "saves")):
    for f in files:
        os.utime(os.path.join(d, f), (start + 1800, start + 1800))
print("game:", game)
PY
xcrun simctl launch "$DEVICE" $APP
for i in $(seq -w 1 18); do sleep 1; xcrun simctl io "$DEVICE" screenshot "shots/review-$NAME-$i.png" >/dev/null 2>&1 || true; done
xcrun simctl terminate "$DEVICE" $APP 2>/dev/null
KEPT=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("retrodex.review"))' "$STORE/manifest.json")
echo "kept: $KEPT"
[[ $KEPT == *won* ]] || { echo "::error::$NAME: the battle was not seen to its end"; exit 1; }
