#!/bin/sh
# The rules of the on-screen buttons, on Android (PadLayout.java) and iPhone
# (RetrodexPadLayout.h), and those of the two DS screens and of the one picture
# of an upright RPG or GBA game (DsScreens.java and RetrodexDsScreens.h): both
# must answer the same, and as in expected*.txt.
#   run.sh            check
#   run.sh update     write expected*.txt again
set -e
cd "$(dirname "$0")"
OUT=$(mktemp -d)
javac -d "$OUT" ../../android/src/main/java/com/mkxpz/gamepad/PadLayout.java \
  ../../android/src/main/java/com/mkxpz/gamepad/DsScreens.java PadTest.java DsTest.java
${CXX:-c++} -std=c++17 -Wall -o "$OUT/pad" pad_test.cpp
${CXX:-c++} -std=c++17 -Wall -o "$OUT/ds" ds_test.cpp
for s in hand random; do
  python3 make_script.py $s > "$OUT/$s"
  java -cp "$OUT" PadTest "$OUT/$s" > "$OUT/$s.java"
  "$OUT/pad" "$OUT/$s" > "$OUT/$s.cpp"
  cmp "$OUT/$s.java" "$OUT/$s.cpp" || { diff "$OUT/$s.java" "$OUT/$s.cpp" | head -20; exit 1; }
  if grep -m3 OUTSIDE "$OUT/$s.java"; then echo "a button left the screen"; exit 1; fi
done
# No answer of the random moves may leave a button over another one.
if grep -E '^(end|resize|reset|undo)' "$OUT/random.java" | grep -m5 -E '\] .+$'; then echo "a button is over another one"; exit 1; fi
if [ "$1" = update ]; then cp "$OUT/hand.java" expected.txt; fi
diff expected.txt "$OUT/hand.java"
for s in hand random; do
  python3 make_ds_script.py $s > "$OUT/ds-$s"
  java -cp "$OUT" DsTest "$OUT/ds-$s" > "$OUT/ds-$s.java"
  "$OUT/ds" "$OUT/ds-$s" > "$OUT/ds-$s.cpp"
  cmp "$OUT/ds-$s.java" "$OUT/ds-$s.cpp" || { diff "$OUT/ds-$s.java" "$OUT/ds-$s.cpp" | head -20; exit 1; }
  if grep -m5 -E "OUTSIDE|OVER" "$OUT/ds-$s.java"; then echo "a DS screen left the phone or covers the other one"; exit 1; fi
done
if [ "$1" = update ]; then cp "$OUT/ds-hand.java" expected-ds.txt; fi
diff expected-ds.txt "$OUT/ds-hand.java"
for s in one-hand one-random; do
  python3 make_ds_script.py $s > "$OUT/$s"
  java -cp "$OUT" DsTest "$OUT/$s" > "$OUT/$s.java"
  "$OUT/ds" "$OUT/$s" > "$OUT/$s.cpp"
  cmp "$OUT/$s.java" "$OUT/$s.cpp" || { diff "$OUT/$s.java" "$OUT/$s.cpp" | head -20; exit 1; }
  if grep -m5 OUTSIDE "$OUT/$s.java"; then echo "the picture of a game left the phone"; exit 1; fi
done
if [ "$1" = update ]; then cp "$OUT/one-hand.java" expected-one.txt; fi
diff expected-one.txt "$OUT/one-hand.java"
echo "ok: $(wc -l < "$OUT/random.java") + $(wc -l < "$OUT/ds-random.java") random answers, the same on both sides"
