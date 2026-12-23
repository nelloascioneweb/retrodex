#!/usr/bin/env python3
"""Commands for the button layout tests: a few by hand, then many at random.

  make_script.py hand     the commands whose answers are in expected.txt
  make_script.py random   random moves on every layout and many screens
"""
import random
import sys


def rpg(w, h):
    u = min(w, h) / 300
    out = [f"screen {w} {h} {u}"]
    k = lambda *a: out.append("key " + " ".join(str(v) for v in a))
    k("+", 14 * u, h - 134 * u, 120 * u, 120 * u, 0)
    fx, fy, b = w - 142 * u, h - 140 * u, 44 * u
    k("X", fx + b, fy, b, b, 1); k("Y", fx, fy + b, b, b, 1); k("A", fx + 2 * b, fy + b, b, b, 1); k("B", fx + b, fy + 2 * b, b, b, 1)
    k("L", 14 * u, 14 * u, 60 * u, 22 * u, 0); k("R", w - 74 * u, 14 * u, 60 * u, 22 * u, 0)
    k("SELECT", 18 * u, 46 * u, 52 * u, 22 * u, 0); k("START", w - 70 * u, 46 * u, 52 * u, 22 * u, 0)
    out.append(f"menu {w / 2 - 15 * u} {6 * u} {30 * u} {30 * u}")
    return out


def gba(w, h):
    s = h / 380
    out = [f"screen {w} {h} {s}"]
    k = lambda i, x, y, kw, kh, r: out.append(f"key {i} {x * s} {y * s} {kw * s} {kh * s} {r}")
    e = w / s
    k("L", 14, 14, 96, 32, 0); k("R", e - 110, 14, 96, 32, 0); k("+", 14, 198, 102, 102, 0)
    k("A", e - 66, 194, 54, 54, 1); k("B", e - 118, 250, 54, 54, 1)
    k("SELECT", 18, 332, 90, 28, 0); k("START", e - 108, 332, 90, 28, 0)
    return out


def ds(w, h):
    s = w / 380
    t = h / s - 780
    out = [f"screen {w} {h} {s}"]
    k = lambda i, x, y, kw, kh, r: out.append(f"key {i} {x * s} {(t + y) * s} {kw * s} {kh * s} {r}")
    k("L", 14, 584, 84, 30, 0); k("R", 282, 584, 84, 30, 0); k("+", 24, 626, 120, 120, 0)
    k("X", 274, 620, 44, 44, 1); k("Y", 226, 664, 44, 44, 1); k("A", 322, 664, 44, 44, 1); k("B", 274, 708, 44, 44, 1)
    k("SELECT", 132, 722, 54, 24, 0); k("START", 194, 722, 54, 24, 0)
    out.append(f"menu {175 * s} {(t + 584) * s} {30 * s} {30 * s}")
    return out


HAND = [
    *rpg(900, 420),
    "load", "pick 100 330", "pick 450 200",
    # Out to the corner, then near its mirrored place.
    "begin +", "move 40 -70", "end", "begin A", "move -38 -68", "end", "undo", "undo",
    # L left over SELECT goes back; it cannot leave the screen.
    "begin L", "move 0 14", "move 0 32", "end", "begin R", "move 500 -500", "end", "reset *",
    # Mirrored: the other side follows, in place and in size.
    "set mirror 1", "begin SELECT", "move 60 30", "end", "resize SELECT 30", "reset SELECT", "reset *", "set mirror 0",
    # One button alone, once A B X Y are parted.
    "set group 0", "begin A", "move -5 -60", "end", "reset A", "set group 1",
    "resize * 10", "resize * 10", "resize * 100", "resize * -10", "reset *",
    # No snapping: exactly where the finger is.
    "set snap 0", "begin +", "move 3 -3", "end", "set snap 1", "reset *",
    # Its place was taken in the meantime.
    "begin START", "move -60 40", "end", "begin R", "move -2 32", "end", "reset START",
    # Texts that are broken, or of a later version.
    "load +:0:1:9000", "load +:0:1:abc:9000:100", "load Z:0:1:9000:9000:100;L:0:0:5000:9000:120", "load L:0:0:999999:-5000:120", "load L:0:0:5000:9000:900",
    *ds(400, 860), "load", "resize * 10", "reset *", "begin L", "move 60 0", "end",
]


def main():
    if sys.argv[1] == "hand":
        print("\n".join(HAND))
        return
    r = random.Random(7)
    for make, sizes in ((rpg, [(900, 420), (640, 360), (1024, 768), (1180, 820)]), (gba, [(900, 420), (640, 360), (1024, 768)]), (ds, [(400, 860), (768, 1366), (360, 640)])):
        for size in sizes:
            print("\n".join(make(*size)))
            ids = ["+", "A", "B", "L", "R", "SELECT", "START"] + (["X", "Y"] if make is not gba else [])
            for _ in range(400):
                c = r.random()
                if c < 0.1:
                    print("set", r.choice(["guides", "snap", "mirror", "group"]), r.randint(0, 1))
                elif c < 0.6:
                    print("begin", r.choice(ids))
                    for _ in range(r.randint(1, 4)):
                        print("move", r.randint(-200, 200) / 2, r.randint(-200, 200) / 2)
                    print("end")
                elif c < 0.8:
                    print("resize", r.choice(ids + ["*", "*"]), r.choice([-10, 10, 10]))
                elif c < 0.9:
                    print("undo")
                else:
                    print("reset", r.choice(ids + ["*"]))


main()
