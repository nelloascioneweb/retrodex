#!/bin/sh
# The rules of the on-screen buttons, on Android (PadLayout.java) and iPhone
# (RetrodexPadLayout.h): both must answer the same, and as in expected.txt.
#   run.sh            check
#   run.sh update     write expected.txt again
set -e
cd "$(dirname "$0")"
OUT=$(mktemp -d)
javac -d "$OUT" ../../android/src/main/java/com/mkxpz/gamepad/PadLayout.java PadTest.java
${CXX:-c++} -std=c++17 -Wall -o "$OUT/pad" pad_test.cpp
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
echo "ok: $(wc -l < "$OUT/random.java") random answers, the same on both sides"
