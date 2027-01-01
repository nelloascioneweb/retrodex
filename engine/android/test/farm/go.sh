#!/usr/bin/env bash
# On the farm's computer, with the phone attached: the test game once for each
# mode, its lines and a picture of the screen.
APP=io.github.nelloascioneweb.retrodex
HERE=$(dirname "$0")
a() { adb -s "$DEVICEFARM_DEVICE_UDID" "$@"; }
a shell input keyevent KEYCODE_WAKEUP
echo "[pages] $(a shell getprop ro.product.model) Android $(a shell getprop ro.build.version.release)"
for mode in "none" "zero" "one" "app" "none crt" "zero crt"; do
  name=${mode// /-}
  echo "$mode" > "$HERE/game/mode.txt"
  a shell rm -rf "/data/local/tmp/$name"
  a push "$HERE/game" "/data/local/tmp/$name" > /dev/null
  a shell chmod -R a+rX "/data/local/tmp/$name"
  a logcat -c
  a shell am start -n "$APP/com.mkxpz.MainActivity" --es gamePath "/data/local/tmp/$name" | tail -1
  for _ in $(seq 40); do
    sleep 1
    a logcat -d | grep -q 'RESULT pages' && break
  done
  a exec-out screencap -p > "$DEVICEFARM_LOG_DIR/$name.png"
  a logcat -d > "$DEVICEFARM_LOG_DIR/$name.txt"
  grep -hoE '\[pages\].*|GL Renderer.*|GL Version.*' "$DEVICEFARM_LOG_DIR/$name.txt" | sort -u | sed 's/^GL/[pages] GL/'
  grep -q 'RESULT pages' "$DEVICEFARM_LOG_DIR/$name.txt" || { echo "[pages] $mode: NO RESULT"; grep -iE 'mkxp|SDL|AndroidRuntime|avc.*retrodex' "$DEVICEFARM_LOG_DIR/$name.txt" | tail -25; }
  a shell am force-stop "$APP"
done
