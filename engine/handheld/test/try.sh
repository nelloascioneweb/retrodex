#!/usr/bin/env bash
# Tries the finished player with free test programs: play, save, save states,
# going on from where the player left, touch screen, patches.
#   try.sh PLAYER ROMS WORK
# ROMS holds slow-save.gba (slow-save.s), flash-bank.gba (flash-bank.s), own-code.nds (own-code.s), cheats.gba (cheats.s), sram.gba and hello.gba (jsmolka/gba-tests, MIT) and RetrodexDS.nds
# (engine/ios/test/handheld/ds) with a.xdelta, which adds "hello world" to it. The pictures stay in WORK.
set -euo pipefail
player=$1 roms=$2 work=$3
export SDL_AUDIODRIVER=${SDL_AUDIODRIVER:-dummy}
rm -rf "$work"; mkdir -p "$work/data"
fail() { echo "FAILED: $*"; tail -n 30 "$work"/*.log; exit 1; }

play() { # name system rom script [other options]
  local saves="$work/sàve ñ $2-${3%%.*}"
  mkdir -p "$saves"
  echo "== $1"
  RETRODEX_HANDHELD_SCRIPT=$4 "$player" --system "$2" --rom "$work/gàme/$3" --saves "$saves" \
    --copies "$work/còpie $2-${3%%.*}" --data "$work/data" --title "Prova é" --lang it "${@:5}" >"$work/$1.log" 2>&1 || fail "$1: exit $?"
  cat "$work/$1.log"
  grep -q "window open" "$work/$1.log" || fail "$1: no window"
  ! grep -q "shot .* failed" "$work/$1.log" || fail "$1: no picture"
}
# The DS clock inside a saved point: set far back, or checked against now.
clock='
import datetime, struct, sys
path, what = sys.argv[1:]
b = bytearray(open(path, "rb").read())
at = 16
while b[at:at + 4] != b"RTC.": at += struct.unpack_from("<I", b, at + 4)[0]
at += 46
if what == "old":
    b[at:at + 7] = bytes.fromhex("20022906010203")
    open(path, "wb").write(b)
else:
    y, m, d, _, h, mi, s = b[at:at + 7].hex(" ").split()
    then = datetime.datetime(2000 + int(y), int(m), int(d), int("%02x" % (int(h, 16) & 0x3f)), int(mi), int(s))
    away = abs((datetime.datetime.now() - then).total_seconds())
    print("DS clock", then, "away from now by", away)
    sys.exit(away > 60)
'
mkdir -p "$work/gàme"; cp "$roms"/* "$work/gàme/"

play gba-1 gba sram.gba "wait 60;shot $work/gba-1.png;quit"
s="$work/sàve ñ gba-sram"
[ "$(wc -c <"$s/game.sav")" -eq 32768 ] || fail "no cartridge save"
[ -s "$s/resume.state" ] || fail "no resume state"
play gba-2 gba sram.gba "wait 30;quit"
grep -q "resume: ok" "$work/gba-2.log" || fail "did not go on from where it was"
# A later cartridge save (the app closed at once, or one put there by hand) wins, whatever the dates say.
printf X | dd of="$s/game.sav" bs=1 seek=9 conv=notrunc 2>/dev/null
touch -t 203001010000 "$s/resume.state"
play gba-3 gba sram.gba "wait 30;quit"
grep -q "normal start" "$work/gba-3.log" || fail "an old resume state was used"
# A point of an older Retrodex (no mark), dated tomorrow: good once, then a save made after going on from it wins.
head -c $(($(wc -c <"$s/resume.state") - 16)) "$s/resume.state" >"$work/old.state"; mv "$work/old.state" "$s/resume.state"; touch -t 203001010000 "$s/resume.state"
play gba-old gba sram.gba "wait 5;die"
grep -q "resume: ok" "$work/gba-old.log" || fail "a point of before was not used"
printf Y | dd of="$s/game.sav" bs=1 seek=9 conv=notrunc 2>/dev/null
touch -t 203001010000 "$s/resume.state"
play gba-old-2 gba sram.gba "wait 30;quit"
grep -q "normal start" "$work/gba-old-2.log" || fail "a point of before hid a later save"

# Leaving while the game writes its save (300 bytes): never half of it.
play gba-slow gba slow-save.gba "wait 150;quit"
[ "$(tr -dc Z <"$work/sàve ñ gba-slow-save/game.sav" | wc -c)" -eq 300 ] || fail "half a save"

# 128 KB flash (FireRed and the games made from it): a state saved and loaded while
# the game writes its save in the second half keeps writing there, never in the first.
play gba-flash gba flash-bank.gba "wait 120;key Escape;wait 5;key Down;key Return;wait 5;key Right;key Return;wait 20;wait 100;key Escape;key Down;key Down;key Return;wait 5;key Return;wait 400;quit"
python3 - "$work/sàve ñ gba-flash-bank/game.sav" <<'PY' || fail "a save state sent the flash save to the wrong half"
import sys
b = open(sys.argv[1], "rb").read()
first = sum(x != 0xFF for x in b[:0x10000]); second = b[0x10000:0x10000 + 300].count(0x5A)
print("flash: %d bytes of %d, first half %d changed, second half %d of 300" % (len(b), 0x20000, first, second))
sys.exit(len(b) != 0x20000 or first or second != 300)
PY

play gba-4 gba hello.gba "wait 60;key Escape;wait 5;shot $work/menu.png;key Down;key Return;wait 5;key Right;key Return;wait 20;key Escape;key Down;key Down;key Return;wait 5;shot $work/load.png;key Return;wait 10;shot $work/loaded.png;quit"
s="$work/sàve ñ gba-hello"
[ -s "$s/state-2.state" ] && [ -s "$s/state-2.png" ] || fail "no save state"
[ ! -e "$s/game.sav" ] || fail "a cartridge save out of nothing"

# A quick state loaded by mistake: the save of the game it replaces is among the safety copies.
play gba-5 gba sram.gba "wait 60;key Escape;wait 5;key Down;key Return;wait 5;key Right;key Return;wait 20;key Escape;key Down;key Down;key Return;wait 5;key Return;wait 10;quit"
cmp "$work/còpie gba-sram"/[0-9]*/game.sav "$work/sàve ñ gba-sram/game.sav" || fail "no copy before loading a state"

# F5 and F8: the last three quick states stay, apart from the slots of the menu, and the moment
# before a load can be taken back from the menu, in this run of the game only.
play gba-6 gba hello.gba "wait 60;key F5;wait 20;key F5;wait 20;key F5;wait 20;key F5;wait 20;key F8;wait 20;shot $work/quick-loaded.png;key Escape;wait 5;shot $work/menu-undo.png;key Down;key Down;key Return;wait 5;shot $work/load-quick.png;key Escape;key Down;key Down;key Down;key Return;wait 20;shot $work/undone.png;quit"
s="$work/sàve ñ gba-hello"
for n in 1 2 3; do [ -s "$s/rapid-$n.state" ] && [ -s "$s/rapid-$n.png" ] || fail "no quick state $n"; done
[ ! -e "$s/rapid-4.state" ] || fail "a fourth quick state"
[ -s "$s/state-2.state" ] || fail "a quick state took a slot of the menu"
[ -s "$s/before-load.state" ] || fail "the moment before the load is not kept"
play gba-7 gba hello.gba "wait 60;quit"
[ ! -e "$s/before-load.state" ] || fail "the way back of another run is still there"

play nds-1 nds RetrodexDS.nds "wait 240;down C;touch 0.5 0.75;wait 30;shot $work/nds-touch.png;release;up C;size 1100 620;wait 60;shot $work/nds-wide.png;key Tab;wait 60;shot $work/nds-swap.png;wait 1000;quit"
grep -q "fps=" "$work/nds-1.log" || fail "no speed"
! grep -qE "undefined ARM|abort" "$work/nds-1.log" || fail "the DS emulator runs the program wrong"
play nds-2 nds RetrodexDS.nds "wait 120;shot $work/nds-again.png;quit"
grep -q "resume: ok" "$work/nds-2.log" || fail "DS did not go on from where it was"
# A large DS game whose code is in no list has room for its save, and finds it again.
s="$work/sàve ñ nds-own-code"
play nds-own nds own-code.nds "wait 240;shot $work/nds-own.png;quit"
rm -f "$s"/resume.*
play nds-own-2 nds own-code.nds "wait 240;shot $work/nds-own-2.png;quit"
python3 - "$s/game.sav" <<'PY' || fail "a DS game with a code of its own cannot save"
import sys
b = open(sys.argv[1], "rb").read()
print("DS save: %d bytes, at 0x40000 %s" % (len(b), b[0x40000:0x40002].hex()))
sys.exit(len(b) != 0x80000 or b[0x40000:0x40002] != b"\x5a\xa5")
PY
! cmp -s "$work/nds-own.png" "$work/nds-own-2.png" || fail "the DS game did not find its save again"
# The console's clock is the one of now, also going on from a point left long ago.
s="$work/sàve ñ nds-RetrodexDS"
python3 - "$s/resume.state" old <<<"$clock" || fail "the DS clock"
play nds-3 nds RetrodexDS.nds "wait 60;quit"
grep -q "resume: ok" "$work/nds-3.log" || fail "DS did not go on from a point left long ago"
python3 - "$s/resume.state" now <<<"$clock" || fail "the DS clock is still the one of then"

# F: two, then three times faster, and back. A DS game goes as far as the computer lets it.
fast() { # name system rom least-fps
  play "$1" "$2" "$3" "wait 60;key F;key F;wait 1500;shot $work/$1.png;key F;wait 1000;quit"
  fps=$(sed -n 's/.*fps=\([0-9]*\).* speed=3x.*/\1/p' "$work/$1.log" | sort -n | tail -n 1)
  echo "$1: ${fps:-no} frames a second at 3x"
  [ "${fps:-0}" -ge "$4" ] || fail "$1: the 3x speed does not work"
  grep -q "speed=1x" "$work/$1.log" || fail "$1: not back at 1x"
}
fast gba-fast gba hello.gba 150
fast nds-fast nds RetrodexDS.nds 61

# Many states of a DS game, one after the other, at 1x and at 3x, some loaded back: the game never stops.
many="wait 60"
for n in $(seq 100); do
  [ "$n" != 50 ] || many+=";key F;key F"
  if [ $((n % 5)) = 0 ]; then many+=";key F8;wait 3"; else many+=";key F5;wait 3"; fi
done
play nds-many nds RetrodexDS.nds "$many;wait 1500;shot $work/nds-many.png;quit"
grep -q "fps=.* speed=3x" "$work/nds-many.log" || fail "the DS game stopped after many states"
! grep -q "Impossibile" "$work/nds-many.log" || fail "a DS state not saved or not loaded"
for n in 1 2 3; do [ -s "$work/sàve ñ nds-RetrodexDS/rapid-$n.state" ] || fail "no DS quick state $n"; done

# The first time the page of the controls is over the game: its button starts it. Then F1 is the
# panel, the small panel, nothing: over the game, which goes on and gets the keys.
play first gba hello.gba "wait 30;shot $work/first-keys.png;key Return;wait 1300;shot $work/first-game.png;key F1;wait 5;shot $work/panel.png;down W;wait 5;shot $work/panel-lit.png;up W;key F1;wait 5;shot $work/panel-small.png;key F1;wait 5;shot $work/reminder.png;wait 1000;shot $work/first-back.png;quit" --keys first
different() { for a in "${@:2}"; do ! cmp -s "$work/$1.png" "$work/$a.png" || fail "$1 and $a are the same picture"; done; }
different first-game first-keys panel panel-small reminder
different panel first-keys panel-lit panel-small
cmp "$work/first-game.png" "$work/first-back.png" || fail "F1 does not close the panel"
play panel-ds nds RetrodexDS.nds "size 1100 620;wait 60;key F1;wait 5;shot $work/panel-ds.png;down C;wait 60;shot $work/panel-ds-lit.png;up C;key F1;wait 5;shot $work/panel-ds-small.png;size 400 600;wait 60;shot $work/panel-ds-narrow.png;quit"
play panel-pad gba hello.gba "wait 60;pad on;wait 20;key F1;wait 5;shot $work/panel-pad.png;key F1;wait 5;key F1;wait 5;shot $work/panel-pad-again.png;quit"
different panel-pad panel panel-small
play first-ds nds RetrodexDS.nds "size 900 560;wait 30;shot $work/first-ds.png;quit" --keys first

# Cheats: cheats.gba writes in its save the money (100) and the price (17) it sees. One that was
# left on is on from the start; the first one turned on from the menu asks, and makes a copy of the save.
sees() { python3 -c 'import sys; b = open(sys.argv[1], "rb").read(); print(b[0], b[1])' "$work/sàve ñ gba-cheats/game.sav"; }
list="$work/gàme/cheats.txt"
printf 'retrodex-cheats 1\n- Money é\n82000000 00FF\n- Price\n60000188 00000022\n' >"$list"
play cheats-1 gba cheats.gba "wait 60;key Escape;wait 5;shot $work/cheats-menu.png;quit"
[ "$(sees)" = "100 17" ] || fail "cheats that are off: $(sees)"
open="key Escape;wait 5;key Down;key Down;key Down;key Down;key Return;wait 5"
play cheats-2 gba cheats.gba "wait 60;$open;shot $work/cheats-off.png;key Return;wait 5;shot $work/cheats-warn.png;key Escape;wait 5;key Escape;key Escape;wait 20;quit"
grep -q "^- Money" "$list" || fail "a cheat went on without the yes"
play cheats-3 gba cheats.gba "wait 60;$open;key Down;key Return;wait 5;key Return;wait 5;shot $work/cheats-on.png;key Up;key Return;wait 5;key Escape;key Escape;wait 60;quit"
[ "$(sees)" = "255 34" ] || fail "two cheats on: $(sees)"
[ "$(head -n 1 "$list")" = "retrodex-cheats 1 ok" ] && [ "$(grep -c '^+ ' "$list")" -eq 2 ] || fail "the list of the cheats: $(cat "$list")"
[ -s "$(ls "$work/còpie gba-cheats"/[0-9]*/game.sav | head -n 1)" ] || fail "no copy before the first cheat"
play cheats-4 gba cheats.gba "wait 30;shot $work/cheats-start.png;wait 60;$open;key Down;key Return;wait 5;key Escape;key Escape;wait 60;quit"
grep -q "cheats on: 2" "$work/cheats-4.log" || fail "the cheats did not stay on"
[ "$(sees)" = "255 17" ] || fail "a cheat turned off leaves its mark: $(sees)"
# More than fit in the window: the list follows the chosen one.
{ echo "retrodex-cheats 1 ok"; for n in $(seq 40); do printf -- '- Cheat %s\n82000000 00FF\n' "$n"; done; } >"$list"
play cheats-5 gba cheats.gba "wait 60;$open;shot $work/cheats-many.png;key Up;key Up;wait 5;shot $work/cheats-last.png;key Return;wait 5;quit"
[ "$(grep -n '^+' "$list" | tail -n 1)" = "80:+ Cheat 40" ] || fail "the last of many cheats: $(grep -n '^+' "$list")"
# DS: the program's upper screen turns yellow with the cheat, here in 400 equal lines.
# Its colour is looked for in the whole picture: on a small monitor the window is
# smaller than asked, with black at the sides.
upper() { python3 -c '
import struct, sys, zlib
b = open(sys.argv[1], "rb").read(); at = 8; data = b""
w, h = struct.unpack(">II", b[16:24]); size = 3 if b[25] == 2 else 4
while at < len(b):
    n = struct.unpack(">I", b[at:at + 4])[0]
    if b[at + 4:at + 8] == b"IDAT": data += b[at + 8:at + 8 + n]
    at += n + 12
rows = zlib.decompress(data); line = w * size; yellow = red = 0; up = bytearray(line)
for y in range(h):
    at = y * (line + 1); how = rows[at]; row = bytearray(rows[at + 1:at + 1 + line])
    for i in range(line) if how else ():
        a = row[i - size] if i >= size else 0; b = up[i]; c = up[i - size] if i >= size else 0
        near = min((abs(b - c), 0, a), (abs(a - c), 1, b), (abs(a + b - 2 * c), 2, c))[2]
        row[i] = (row[i] + (0, a, b, (a + b) // 2, near)[how]) & 255
    up = row
    for x in range(0, line if y % 4 == 0 else 0, size * 4):
        r, g, b = row[x:x + 3]
        yellow += r > 200 and g > 200 and b < 60
        red += 60 < r < 140 and g < 30 and b < 30
print("picture", w, h, "yellow", yellow, "red", red, file=sys.stderr)
print("on" if yellow > 1000 > red else "off" if red > 1000 > yellow else "neither")' "$work/$1.png"; }
{ printf 'retrodex-cheats 1 ok\n+ Yellow\n'; for n in $(seq 400); do echo "02300000 12345678"; done; } >"$list"
rm -f "$work/sàve ñ nds-RetrodexDS/resume.state"
play cheats-ds nds RetrodexDS.nds "size 512 768;wait 240;shot $work/cheats-ds-on.png;$open;key Return;wait 5;key Escape;key Escape;wait 60;shot $work/cheats-ds-off.png;quit"
[ "$(upper cheats-ds-on)" = on ] || fail "the DS cheat does nothing: $(upper cheats-ds-on)"
[ "$(upper cheats-ds-off)" = off ] || fail "the DS cheat does not turn off: $(upper cheats-ds-off)"
rm "$list"

# The picture filters: none until chosen, seen at once behind the menu, kept for the next game
# (the app's Settings read and write the same file), and with none the picture is the one of before.
menu="key Escape;wait 5;key Down;key Down;key Down;key Down;key Down;key Return;wait 5"
[ ! -e "$work/data/filter.txt" ] || fail "a filter nobody chose"
play filter-0 gba hello.gba "wait 60;quit"
play filter-1 gba hello.gba "size 960 640;wait 60;shot $work/filter-none.png;$menu;shot $work/filter-menu.png;key Down;key Return;wait 5;shot $work/filter-smooth-menu.png;key Down;key Return;wait 5;key Escape;key Escape;wait 20;shot $work/filter-lcd.png;quit"
[ "$(cat "$work/data/filter.txt")" = lcd ] || fail "the filter is not kept"
different filter-menu filter-smooth-menu filter-none
play filter-2 gba hello.gba "size 960 640;wait 60;shot $work/filter-again.png;quit"
grep -q "filter lcd" "$work/filter-2.log" || fail "the filter is not there at the next start"
different filter-none filter-again
for f in smooth crt; do
  echo $f >"$work/data/filter.txt"
  play filter-$f gba hello.gba "size 960 640;wait 60;shot $work/filter-$f.png;quit"
  play filter-ds-$f nds RetrodexDS.nds "size 512 768;wait 240;shot $work/filter-ds-$f.png;size 1100 620;wait 60;shot $work/filter-ds-wide-$f.png;quit"
done
different filter-none filter-smooth filter-crt filter-lcd
echo nonsense >"$work/data/filter.txt"
play filter-off gba hello.gba "size 960 640;wait 60;shot $work/filter-off.png;quit"
cmp "$work/filter-none.png" "$work/filter-off.png" || fail "without a filter the picture is not the one of before"
rm "$work/data/filter.txt"

# "Report a problem" in the menu: one line for the app, with the console and the ROM's name.
play report gba hello.gba "wait 60;key Escape;wait 5;key Up;key Up;key Return;wait 10;shot $work/report.png;quit"
grep -q '^\[Retrodex\] report {"console":"gba","title":"[^"]*","rom_name":"hello.gba"' "$work/report.log" || fail "Report a problem does not tell the app"

# A controller connected while playing: its buttons, its menu, its page of the
# controls (and the keyboard's again once it is gone).
play pad nds RetrodexDS.nds "wait 60;pad on;wait 20;pad down a;pad down dpup;wait 20;shot $work/pad-play.png;pad up a;pad up dpup;wait 10;pad down rightstick;wait 5;pad up rightstick;wait 5;pad down dpup;wait 3;pad up dpup;wait 3;pad down dpup;wait 3;pad up dpup;wait 3;pad down dpup;wait 3;pad up dpup;wait 3;pad down dpup;wait 3;pad up dpup;wait 3;pad down a;wait 3;pad up a;wait 5;shot $work/pad-keys.png;pad off;wait 20;shot $work/pad-gone.png;quit"
grep -q "controller ok" "$work/pad.log" || fail "no controller"
! cmp -s "$work/pad-keys.png" "$work/pad-gone.png" || fail "the controls page does not follow the controller"

echo "== patches"
p="$work/gàme"
printf 'hello world' >"$p/src"
printf 'PATCH\0\0\6\0\5THEREEOF' >"$p/a.ips"
"$player" --patch "$p/src" "$p/a.ips" "$p/out" || fail "ips"
[ "$(cat "$p/out")" = "hello THERE" ] || fail "ips result: $(cat "$p/out")"
"$player" --patch "$p/src" "$p/a.ips" "$p/out" || fail "ips over an old result"
printf 'not a patch' >"$p/no"
! "$player" --patch "$p/src" "$p/no" "$p/out2" 2>"$work/no.log" || fail "a bad patch was accepted"
grep -q "^patch:" "$work/no.log" || fail "reason of the bad patch"
[ ! -e "$p/out2" ] || fail "something was left after a bad patch"
cat "$p/RetrodexDS.nds" "$p/src" >"$p/want"
"$player" --patch "$p/RetrodexDS.nds" "$p/a.xdelta" "$p/out" || fail "xdelta"
cmp "$p/out" "$p/want" || fail "xdelta result"
! "$player" --patch "$p/sram.gba" "$p/a.xdelta" "$p/out3" 2>"$work/no2.log" || fail "xdelta on another game"
cat "$work/no2.log"
echo "ALL FINE"
