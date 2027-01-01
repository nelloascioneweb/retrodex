#!/bin/bash
# Compatibility check of one imported game on the iOS simulator, with the
# tools of the Android check (engine/ios/test/compat/ingame).
#
#   qa_ios.sh <slug> <game folder> <out dir>
#
# Needs DEVICE (booted simulator) and the app installed. Runs, each in its
# own launch of the app (a crash or hang restarts after the map it stopped at):
#   1. names events maps   static check of the scripts + tour of every map
#   2. play                battles, menus, shop, PC, naming, egg, evolution
#   3. data audio images   sprites of every species/item, every sound and image
# Results (text logs + screenshots, never game files) go to <out dir>/<part>/.
set -u
SLUG=$1; GAME=$2; mkdir -p "$3"; OUT=$(cd "$3" && pwd)  # absolute: simctl --stdout needs it
APP=io.github.nelloascioneweb.retrodex
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
QA=$HERE/compat/ingame
DATA=$(xcrun simctl get_app_container "$DEVICE" $APP data)
SUP="$DATA/Library/Application Support/retrodex"
PRE="$SUP/qa_pre/preload.rb"
QDIR="$SUP/qa"
mkdir -p "$SUP/qa_pre" "$QDIR" "$OUT"

# Names the Android tools use for game-specific code.
case $SLUG in
  unbreakableties) NAME=ut;; solarlight) NAME=solar;; xenoverse) NAME=xeno;; pokemon-void) NAME=void;; orre-test) NAME=orre;; infinitefusion-test) NAME=infinitefusion;; *) NAME=$SLUG;;
esac
# Outdoor map for the play part (as on Android; the others start from the
# game's start map).
case $NAME in
  reunion) BMAP=32;; opalo) BMAP=2;; fireash) BMAP=33;; reborn) BMAP=36;; ut) BMAP=32;; xeno) BMAP=68;; solar) BMAP=7;; insurgence) BMAP=152;; africanvs) BMAP=33;; perseida) BMAP=48;; reminiscencia) BMAP=2;; orre) BMAP=77;; infinitefusion) BMAP=42;; void) BMAP=2;; flame|ice) BMAP=376;; *) BMAP=nil;;
esac
# Extra settings of the play part: wild species where the usual ones are
# missing, the menu (direction and number of entries).
case $NAME in
  uranium) WILD="wild: %i[CHYINMUNK GYARADOS ARCHILLES],";;
  # The sixth entry of Void's menu closes the game.
  void) WILD="wild: %i[TERRADUA CORELET PETITOUR], mn: 5,";;
  # The Pokemon of its first hero never obey: the second one fights.
  reminiscencia) WILD="pl: 1,";;
  # Another pace for the keys: y_play.rb says why.
  flame|ice) WILD="pace: 9,";;
  solar) WILD="mdir: 'D', mn: 7,";; *) WILD=;;
esac

build_preload() { # $1 = parts
  {
    echo "\$RETRODEX_LANG = 'it'"
    cat "${WRAP:-$ROOT/modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb}"
    [ $NAME = xeno ] && cat "$QA/xeno/qa_extra.rb"
    cat "$QA/qa_core.rb" "$QA/x_maps.rb"
    [ $NAME = xeno ] && cat "$QA/xeno/qa_late.rb"
    case " $1 " in *" play "*|*" data "*|*" strip "*|*" battle "*) cat "$QA/y_play.rb";; esac
    case " $1 " in *" audio "*|*" images "*) cat "$QA/y_media.rb";; esac
    case " $1 " in *" strip "*) cat "$QA/y_strip.rb";; esac
    case " $1 " in *" speed "*|*" walk "*|*" battle "*) cat "$QA/speed.rb";; esac
    [ $NAME = uranium ] && cat "$QA/uranium.rb"
    [ $NAME = solar ] && cat "$QA/solar.rb"
    [ $NAME = insurgence ] && cat "$QA/insurgence.rb"
    [ $NAME = africanvs ] && cat "$QA/africanvs.rb"
    [ $NAME = gadir ] && cat "$QA/gadir.rb"
    [ $NAME = copper ] && cat "$QA/copper.rb"
    [ $NAME = void ] && cat "$QA/void.rb"
    [ $NAME = sevii ] && cat "$QA/sevii.rb"
    [ $NAME = rejuvenation ] && cat "$QA/rejuvenation.rb"
    [ $NAME = reminiscencia ] && cat "$QA/reminiscencia.rb"
    [ $NAME = infinitefusion ] && cat "$QA/infinitefusion.rb"
    [ $NAME = oneshot ] && cat "$QA/oneshot.rb"
    true
  } > "$PRE"
}

app_pid() { pgrep -f "Retrodex.app/Retrodex" | head -1; }

launch() { # $1 = cfg options
  xcrun simctl terminate "$DEVICE" $APP >/dev/null 2>&1 || true
  sleep 2
  echo "{game: '$NAME', $1}" > "$QDIR/cfg.rb"
  rm -f "$QDIR/$NAME/done.txt"
  # The simulator sometimes refuses a launch right after a terminate: retry.
  local i
  for i in 1 2 3 4 5 6; do
    SIMCTL_CHILD_RETRODEX_TEST_PRELOAD="$PRE" SIMCTL_CHILD_RETRODEX_AUTOPLAY="$GAME" SIMCTL_CHILD_RETRODEX_TEST_PRESS_A=30 \
    SIMCTL_CHILD_RETRODEX_AUTOPLAY_TIMES=${TIMES:-1} \
      xcrun simctl launch --stdout="$OUT/stdout-$TAG.txt" --stderr="$OUT/stderr-$TAG.txt" \
      "$DEVICE" $APP >/dev/null && return 0
    echo "launch refused, retry $i"; sleep 5
  done
  return 1
}

# A slow phone: stops the app for SLOW ms in every 10 (a Mac's own processor is
# much faster than a phone's, and the simulator has no Low Power Mode).
slow_down() {
  ruby -e '
    off = ARGV[0].to_f / 1000
    loop do
      pid = `pgrep -f Retrodex.app/Retrodex`.to_i
      (sleep 0.5; next) if pid == 0
      begin
        loop { Process.kill("STOP", pid); sleep off; Process.kill("CONT", pid); sleep 0.010 - off }
      rescue Errno::ESRCH
      end
    end' "$1" &
  SLOW_PID=$!
}

# Runs one group of parts until done.txt, restarting after a crash or a hang.
# engine/ios/test/QA_ONLY (optional): only these parts, e.g. "gsave gsave2"
# to check again only the saves after a change.
# The environment wins (ios-speed.yml: QA_ONLY=speed).
ONLY=${QA_ONLY:-$(grep -v '^#' "$HERE/QA_ONLY" 2>/dev/null | tr '\n' ' ')}
run() { # $1 = tag, $2 = parts, $3 = extra cfg, $4 = minutes allowed
  if [ -n "${ONLY// /}" ] && [[ " $ONLY " != *" $1 "* ]]; then echo "== $SLUG $1: skipped (QA_ONLY)"; return 0; fi
  TAG=$1; local parts=$2 extra=$3 limit=$(( $4 * 60 )) start=$SECONDS tries=0
  local p; local list=$(for p in $parts; do printf ':%s,' $p; done)
  rm -rf "$QDIR/$NAME"
  build_preload "$parts"
  echo "== $SLUG $TAG ($parts)"
  launch "parts: [$list], scene: true, pl: 0, pics: 1, $extra"
  [ -n "${SLOW:-}" ] && slow_down "$SLOW"
  local last= same=0 st=
  while :; do
    sleep 10
    if [ -f "$QDIR/$NAME/done.txt" ]; then st=ok; break; fi
    local cur=$(tail -n1 "$QDIR/$NAME/cur.txt" 2>/dev/null)
    if [ $(( SECONDS - start )) -gt $limit ]; then st=TIME; echo "$SLUG $TAG: time limit at $cur"; break; fi
    if [ -z "$(app_pid)" ]; then st=CRASH; fi
    # Progress = the current step or any log growing.
    local sig="$cur $(cat "$QDIR/$NAME"/*.txt 2>/dev/null | wc -c)"
    if [ -z "$st" ] && [ "$sig" = "$last" ]; then same=$((same + 1)); [ $same -ge 30 ] && st=HANG
    elif [ -z "$st" ]; then same=0; last=$sig; fi
    [ -z "$st" ] && continue
    echo "$SLUG $TAG: $st at '$cur'" | tee -a "$OUT/problems.txt"
    xcrun simctl io "$DEVICE" screenshot "$OUT/$TAG-$st-$(echo "$cur" | tr -c 'A-Za-z0-9\n' _).png" >/dev/null 2>&1 || true
    tries=$((tries + 1))
    # Only the map tour can go on from where it stopped.
    if [ $TAG != maps ] || [ $tries -gt 25 ] || ! [[ "$cur" =~ ^[0-9]+$ ]]; then break; fi
    st=; same=0; last=
    launch "parts: [:maps,], scene: true, pl: 0, pics: 1, append: true, from: $((cur + 1)), $extra"
  done
  if [ -n "${SLOW_PID:-}" ]; then
    kill "$SLOW_PID"; wait "$SLOW_PID" 2>/dev/null || true; SLOW_PID=
    kill -CONT "$(app_pid)" 2>/dev/null || true
  fi
  xcrun simctl io "$DEVICE" screenshot "$OUT/$TAG-end.png" >/dev/null 2>&1 || true
  xcrun simctl terminate "$DEVICE" $APP >/dev/null 2>&1 || true
  rm -rf "$OUT/$TAG"; cp -R "$QDIR/$NAME" "$OUT/$TAG" 2>/dev/null || mkdir -p "$OUT/$TAG"
  echo "$st" > "$OUT/$TAG/status.txt"
  echo "-- $SLUG $TAG: $st in $(( (SECONDS - start) / 60 )) min"
  for f in "$OUT/$TAG"/*.txt; do [ -f "$f" ] && printf '   %-14s %s lines\n' "$(basename "$f")" "$(wc -l < "$f" | tr -d ' ')"; done
}

run maps "names events maps" "" 150
run play "play" "bmap: $BMAP, $WILD" 40
# OneShot is not a Pokemon game: no species, trainers and items to look at.
if [ $NAME = oneshot ]; then run media "audio images" "" 60; else run media "data audio images" "" 60; fi
# Insurgence: speed of the flight against a town (flight.txt).
[ $NAME = insurgence ] && run flight "flight" "" 10
# Where the scripts' time goes (speed.txt), only when asked.
[[ " $ONLY " == *" speed "* ]] && run speed "speed" "find: '${QA_FIND:-}'," 25
# Walking (walk.txt): single late frames, and that no step draws all of the map.
[ $NAME != oneshot ] && run walk "walk" "" 25
# Pictures a second in a battle (battle.txt), only when asked.
[[ " $ONLY " == *" battle "* ]] && run battle "battle" "bmap: $BMAP, $WILD" 25
# The same on a slow phone, and both with the preload in QA_WRAP_OLD (main's).
[[ " $ONLY " == *" speedslow "* ]] && SLOW=6 run speedslow "speed" "find: '${QA_FIND:-}'," 25
[[ " $ONLY " == *" speedold "* ]] && WRAP=$QA_WRAP_OLD run speedold "speed" "find: '${QA_FIND:-}'," 25
[[ " $ONLY " == *" speedoldslow "* ]] && WRAP=$QA_WRAP_OLD SLOW=6 run speedoldslow "speed" "find: '${QA_FIND:-}'," 25
# Saving, where the game's file has a check of its own (gsave.txt): Gadir
# (Guardar, a save next to Game.ini moved there), Copper (Game.save, read back), Sevii Islands, Void (second file).
grep -qs "def part_gsave$" "$QA/$NAME.rb" && run gsave "gsave" "" 10 && run gsave2 "gsave2" "append: true," 5
# The game closes itself as when the player goes back to the Library, and starts
# again in the same app: on iPhone the same Ruby runs both.
grep -qs "def part_gclose$" "$QA/$NAME.rb" && TIMES=2 run gclose "gclose" "append: true," 5
# OneShot: an error that stopped a part.
[ $NAME = oneshot ] && cat "$OUT"/*/fatal.txt 2>/dev/null | sed 's/^/oneshot fatal: /' >> "$OUT/problems.txt"
# A check that found something wrong fails the game too.
cat "$OUT"/*/gsave.txt 2>/dev/null | grep -q FAIL && echo "$SLUG gsave: FAIL" >> "$OUT/problems.txt"
cat "$OUT"/*/battle.txt 2>/dev/null | grep -q FAIL && echo "$SLUG battle: FAIL" >> "$OUT/problems.txt"
cat "$OUT"/*/walk.txt 2>/dev/null | grep -q FAIL && echo "$SLUG walk: FAIL" >> "$OUT/problems.txt"
# An error stopped the walk before its last line (the widest map).
[ -d "$OUT/walk" ] && ! grep -q 'copies on map' "$OUT/walk/walk.txt" 2>/dev/null && echo "$SLUG walk: FAIL, stopped" >> "$OUT/problems.txt"
# A part that crashed, hung or ran out of time fails the game.
[ ! -s "$OUT/problems.txt" ]
