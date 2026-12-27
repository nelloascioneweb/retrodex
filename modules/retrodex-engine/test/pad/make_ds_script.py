#!/usr/bin/env python3
"""Commands for the tests of the two DS screens (see make_script.py).

  make_ds_script.py hand     the commands whose answers are in expected-ds.txt
  make_ds_script.py random   random moves, both ways up and on many screens
  make_ds_script.py one-hand, one-random   the same for the one picture of an
                             RPG or GBA game played with the phone upright
"""
import random
import sys


def upright(w, h, camera=0):
    s = w / 380
    width = min(w, (h - camera) / 1.5)
    top = max(camera, (h - 196 * s - 1.5 * width) / 2)
    left = (w - width) / 2
    return [f"screen {w} {h} {s} {camera}", f"home 0 {left} {top} {width}", f"home 1 {left} {top + width * .75} {width}"]


def side(w, h):
    s = h / 380
    f = min(h * 16 / 9, w - 150 * s, w)
    fh = f * 9 / 16
    top = min(max(0, 112 * s - fh / 3), max(0, h - fh))
    return [f"screen {w} {h} {s} 0", f"home 0 {f / 4} {top} {f * .75}", f"home 1 0 {top + fh / 3} {f / 4}"]


def alone(w, h, camera=0, shape=0.75):
    """The picture where the app puts it."""
    return [f"upright {w} {h} {camera} {shape}"]


ONE = [
    *alone(1080, 2400, 100),
    "load", "pick 500 900 -1", "pick 500 300 -1", "pick 1060 1380 -1",
    # Down, then up until it snaps under the camera; in the middle it grows on both sides.
    "begin 0 0", "move 0 300", "end", "begin 0 0", "move 0 -260", "move 0 -500", "end", "begin 0 1", "move -100 0", "end",
    "begin 0 0", "move -60 0", "end", "begin 0 1", "move 40 0", "end", "undo", "undo", "undo", "undo", "undo",
    "resize 0 -10", "resize -1 -10", "resize 1 5", "resize 0 500", "resize 0 -500", "mirror 1", "flip", "reset", "undo",
    # Broken texts, the other screen of a DS, too small, too big, out of the phone.
    "load upper:1:2", "load touch:50000:70000:50000", "load upper:50000:50000:1", "load upper:50000:50000:9999999", "load upper:0:100000:60000",
    # A GBA picture (3:2), and the same text on a tablet and on a phone held sideways.
    *alone(1080, 2400, 100, 2 / 3), "load", "begin 0 1", "move -80 0", "end", "resize 0 5", "reset",
    *alone(1600, 2560, 0), "load upper:50000:20000:80000", *alone(2400, 1080, 0), "load upper:50000:20000:80000",
]

HAND = [
    *upright(1080, 2400, 100),
    "load", "pick 500 300 -1", "pick 500 1200 -1", "pick 1060 900 -1", "pick 1060 900 0",
    # The lower screen smaller by its corner, moved, then left over the other: it goes back.
    "begin 1 1", "move -100 -40", "end", "begin 1 0", "move 52 40", "end", "begin 1 0", "move 0 -200", "end", "undo", "undo", "undo",
    # Swapped, with sizes of their own.
    "begin 1 1", "move -100 -40", "end", "flip", "resize 0 5", "resize 1 5", "flip", "reset", "undo",
    "resize -1 -5", "resize -1 5", "resize -1 5", "resize -1 5", "resize -1 5", "resize 0 -200", "reset",
    # Not over the camera by a hair: it snaps under it.
    "begin 1 1", "move -200 -40", "end", "begin 0 1", "move -200 -40", "end", "begin 0 0", "move 0 -40", "move 0 -12", "end",
    "set snap 0", "begin 0 0", "move 3 -3", "end", "set snap 1",
    # Broken texts, one over the other, out of the screen, too small, too big.
    "load upper:1:2", "load upper:50000:x:50000", "load upper:50000:-5:50000", "load upper:50000:50000:50000;touch:50000:50000:50000",
    "load upper:0:0:40000;touch:100000:100000:40000", "load upper:50000:10000:1", "load upper:50000:50000:9999999", "load touch:50000:70000:50000",
    # Symmetrical: alike and in the middle, then what one does the other does.
    "load upper:40000:20000:50000;touch:60000:60000:80000", "mirror 1", "begin 0 0", "move -60 -10", "end", "begin 1 1", "move 30 0", "end",
    "resize 0 -10", "flip", "begin 0 0", "move 0 -900", "end", "undo", "undo", "undo", "undo", "undo", "undo", "reset", "mirror 1",
    "begin 0 1", "move -60 0", "end", "begin 1 1", "move -40 0", "end", "mirror 0", "begin 0 0", "move -40 0", "end", "reset",
    *side(2400, 1080), "load", "mirror 1", "begin 0 0", "move 40 -30", "end", "begin 1 1", "move -100 0", "end", "begin 1 0", "move 100 0", "end",
    "resize 1 -10", "flip", "undo", "reset",
    *side(2400, 1080), "load", "pick 100 500 -1", "pick 1000 500 -1", "flip", "undo", "flip", "flip",
    "begin 0 0", "move 60 0", "end", "begin 1 1", "move 20 20", "end", "resize 0 -5", "resize 0 -10", "resize 1 10", "undo", "reset",
    # A phone turned, or another one: the same text on a tablet.
    *side(1366, 1024), "load touch:50000:70000:20000", "load upper:12000:50000:23000;touch:58000:50000:58000",
]


def main():
    if sys.argv[1] == "hand":
        print("\n".join(HAND))
        return
    if sys.argv[1] == "one-hand":
        print("\n".join(ONE))
        return
    r = random.Random(11)
    if sys.argv[1] == "one-random":
        for s in [alone(1080, 2400, 100), alone(1080, 1920, 0, 2 / 3), alone(768, 1366, 0, 0.5625), alone(1600, 2560), alone(1812, 2176, 90, 0.9),
                  alone(2400, 1080), alone(1024, 1366, 0, 2 / 3)] * 2:
            print("\n".join(s))
            for _ in range(400):
                c = r.random()
                if c < 0.05:
                    print("set", r.choice(["guides", "snap"]), r.randint(0, 1))
                elif c < 0.6:
                    print("begin 0", r.randint(0, 1))
                    for _ in range(r.randint(1, 4)):
                        print("move", r.randint(-600, 600) / 2, r.randint(-600, 600) / 2)
                    print("end")
                elif c < 0.8:
                    print("resize", r.randint(-1, 1), r.choice([-10, -5, 5, 10]))
                elif c < 0.9:
                    print("undo")
                elif c < 0.95:
                    print("load", f"upper:{r.randint(0, 100000)}:{r.randint(0, 100000)}:{r.randint(0, 110000)}")
                else:
                    print("reset")
        return
    screens = [upright(1080, 2400, 100), upright(1080, 1920), upright(1440, 3200, 140), upright(768, 1366), upright(1600, 2560), upright(1812, 2176, 90),
               side(2400, 1080), side(1920, 1080), side(1366, 1024), side(844, 390), side(2176, 1812)]
    texts = [""]
    for s in screens * 2:
        print("\n".join(s))
        for _ in range(400):
            c = r.random()
            if c < 0.05:
                print("set", r.choice(["guides", "snap"]), r.randint(0, 1))
            elif c < 0.08:
                print("mirror", r.randint(0, 1))
            elif c < 0.55:
                print("begin", r.randint(0, 1), r.randint(0, 1))
                for _ in range(r.randint(1, 4)):
                    print("move", r.randint(-600, 600) / 2, r.randint(-600, 600) / 2)
                print("end")
            elif c < 0.75:
                print("resize", r.randint(-1, 1), r.choice([-10, -5, 5, 10]))
            elif c < 0.82:
                print("flip")
            elif c < 0.9:
                print("undo")
            elif c < 0.95:
                print("load", ";".join(f"{n}:{r.randint(0, 100000)}:{r.randint(0, 100000)}:{r.randint(0, 110000)}" for n in ("upper", "touch")))
            else:
                print("reset")


main()
