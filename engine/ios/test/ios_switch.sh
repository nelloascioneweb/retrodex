#!/bin/bash
# One game after another, without closing the app: on iPhone and iPad the same
# Ruby runs them all, so what a game leaves behind can break the next one
# (Re:Union, then Opalo: Nello's iPad, 26/12).
#
#   ios_switch.sh <slug> <slug> ...
#
# The games are those ios_game.sh imported with KEEP=true. Needs DEVICE.
set -uo pipefail
APP=io.github.nelloascioneweb.retrodex
ROOT=$(pwd)
OUT=$ROOT/out/switch; rm -rf "$OUT"; mkdir -p "$OUT"
LIST=
for g in "$@"; do
  path=$(cat "$ROOT/out/$g/path.txt" 2>/dev/null)
  [ -n "$path" ] || { echo "$g was not imported"; exit 1; }
  LIST="$LIST$path"$'\n'
done
# Every game after every other one, and each twice.
TIMES=$(($# * 2 + 1))
DATA=$(xcrun simctl get_app_container "$DEVICE" $APP data)
trap 'rm -rf "$DATA/tmp" "$DATA/Library/Application Support/retrodex/games"; xcrun simctl uninstall "$DEVICE" $APP >/dev/null 2>&1 || true' EXIT

xcrun simctl terminate "$DEVICE" $APP >/dev/null 2>&1 || true
SIMCTL_CHILD_RETRODEX_AUTOPLAY="$LIST" SIMCTL_CHILD_RETRODEX_AUTOPLAY_TIMES=$TIMES \
SIMCTL_CHILD_RETRODEX_TEST_RPG_EXIT=${REOPEN_SECONDS:-60} SIMCTL_CHILD_RETRODEX_TEST_PRESS_A=9999 \
  xcrun simctl launch --stdout="$OUT/out.txt" --stderr="$OUT/err.txt" "$DEVICE" $APP
ENDS=0
for i in $(seq 1 $((TIMES * 30))); do
  sleep 5
  [ $((i % 4)) = 0 ] && xcrun simctl io "$DEVICE" screenshot "$OUT/$(printf %03d "$i").png" >/dev/null 2>&1
  ENDS=$(cat "$OUT/out.txt" "$OUT/err.txt" 2>/dev/null | grep -c "\[Retrodex\] game ended")
  [ "$ENDS" -ge "$TIMES" ] && break
  pgrep -f "Retrodex.app/Retrodex" >/dev/null || break
done
RESULT=0
echo "one game after another: $ENDS of $TIMES starts"
grep -h "autoplay\|previous game" "$OUT/out.txt" "$OUT/err.txt" || true
if grep -hE '\([A-Z][A-Za-z:]*Error\)$' "$OUT/out.txt" "$OUT/err.txt" | sort | uniq -c; then
  echo "a game stopped with an error"; RESULT=1
fi
if [ "$ENDS" -lt "$TIMES" ]; then
  RESULT=1
  pgrep -f "Retrodex.app/Retrodex" >/dev/null && echo "stuck" || echo "the app closed"
fi
[ $RESULT = 0 ] || tail -80 "$OUT/out.txt" "$OUT/err.txt"
# Pictures in the job log: artifacts need a download.
for png in "$OUT"/*.png; do
  [ -f "$png" ] || continue
  sips -s format jpeg -s formatOptions 40 -Z 320 "$png" --out /tmp/switch.jpg >/dev/null 2>&1 && \
    echo "picture switch-$(basename "$png" .png): $(base64 < /tmp/switch.jpg | tr -d '\n')"
done
exit $RESULT
