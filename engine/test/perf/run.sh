#!/bin/bash
# One game through the test. perf/run.sh GAME_DIR OUT_DIR [force]
# ENGINE = folder of the Windows engine (mkxp-z.exe, stdlib), PRELOAD = win32_wrap.rb,
# T = seconds at most (default 120). GAME_DIR must be a copy: saving is off, but the
# game's own scripts run. "force" = frames to wait at the title before the test takes over.
set -u; here=$(cd "$(dirname "$0")" && pwd); game=$(cygpath -m "$(cd "$1" && pwd)"); mkdir -p "$2/save" "$2/pre"; out=$(cygpath -m "$(cd "$2" && pwd)"); name=$(basename "$1")
rm -rf "$out/qa"; mkdir -p "$out/qa/$name"
{
  printf '$RETRODEX_DESKTOP = false\n$RETRODEX_SCREEN = [1920, 1080]\n$RETRODEX_LANG = "it"\n'
  tr -d '\r' < "$PRELOAD" | sed 's/NATIVE_ON_WINDOWS = !\$RETRODEX_DESKTOP/NATIVE_ON_WINDOWS = false/; s/^\t\treturn if \$RETRODEX_DESKTOP$/\t\treturn/'
  # Xenoverse asks for a language and loads its achievements at the title.
  case $name in *xeno*) cat "$here/xenoverse_first.rb";; esac
  cat "$here/core.rb" "$here/maps.rb"
  case $name in *xeno*) cat "$here/xenoverse_last.rb";; esac
  cat "$here/play.rb" "$here/parts.rb"
} > "$out/pre/pre.rb"
echo "{game: '$name', scene: true, parts: [:uno]${3:+, force: $3}}" > "$out/qa/cfg.rb"
cd "$ENGINE"; export RETRODEX_GAME_DIR="$game" RETRODEX_SAVE_DIR="$out/save" RETRODEX_PRELOAD="$out/pre/pre.rb" RETRODEX_RUBYLIB="$(cygpath -m "$PWD")/stdlib"
./mkxp-z.exe > "$out/log" 2>&1 & p=$!
for i in $(seq "${T:-120}"); do sleep 1; [ -f "$out/qa/$name/done.txt" ] && break; kill -0 $p 2>/dev/null || break; done
if kill -0 $p 2>/dev/null; then kill $p; echo "$name: $i s"; else wait $p; echo "$name: $i s, closed by itself with code $?"; fi
