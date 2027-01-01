#!/bin/bash
# Takes one game (and its patch) from the private repository and opens it in
# games/. Nothing of it is ever printed, and run.mjs deletes it once imported.
#   open.sh <slug>      needs GAMES_REPO GAMES_TOKEN KEY KEY2
set -euo pipefail
GAME=$1
mkdir -p games enc
trap 'rm -rf enc key*.txt' EXIT
GH_TOKEN=$GAMES_TOKEN gh release download ios-test-games -R "$GAMES_REPO" -D enc \
  -p "$GAME.*.enc*" -p "$GAME-patch.*.enc*"
printf '%s' "$KEY" > key1.txt
printf '%s' "$KEY2" > key2.txt
# A secret set from Windows can carry a BOM, a CR or a final newline.
for k in key1 key2; do perl -0777 -pe 's/^\xEF\xBB\xBF//; s/[\r\n \t]//g' $k.txt > $k-clean.txt; done
for first in enc/*.enc enc/*.enc.part00; do
  [ -f "$first" ] || continue
  item=$(basename "${first%.part00}" .enc)
  opened=no
  for k in key1.txt key2.txt key1-clean.txt key2-clean.txt; do
    [ -s $k ] || continue
    if [[ "$first" = *.part00 ]]; then cat "${first%00}"*; else cat "$first"; fi |
      openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass file:$k -out "games/$item" 2>/dev/null || true
    # A wrong key can still give bytes: the archive must look like one.
    case $item in
      *.zip|*.rar|*.7z) 7z l "games/$item" >/dev/null 2>&1 || continue;;
      # A Windows installer: only looked at, never run.
      *.exe) [ "$(head -c 2 "games/$item")" = MZ ] || continue;;
    esac
    [ -s "games/$item" ] && { opened=yes; break; }
  done
  [ $opened = yes ] || { echo "cannot open $item"; exit 1; }
  rm -f "${first%00}"* "$first"
done
ls games | sed "s/^/opened: /"
