#!/usr/bin/env python3
"""What a GBA or DS game did on the simulator (ios_game.sh), without the game:
no words and no pictures of it, only what was measured (the log is public).

    handheld.py <slug> <folder of the pictures and of stdout.txt>

plays.txt has a line for each picture: its number, how many times the game had
started and how many it had been left. Ends with 1 if something is wrong.
"""
import re, struct, subprocess, sys, tempfile
from pathlib import Path


def points(bmp):
    """Colours in a grid of points in the middle, away from the clock and the buttons."""
    data = bmp.read_bytes()
    start, = struct.unpack_from('<I', data, 10)
    width, height = struct.unpack_from('<ii', data, 18)
    size = struct.unpack_from('<H', data, 28)[0] // 8
    row = (width * size + 3) // 4 * 4
    return [data[at:at + 3]
            for y in range(25, 75) for x in range(25, 75)
            for at in [start + abs(height) * y // 100 * row + width * x // 100 * size]]


def look(png):
    with tempfile.TemporaryDirectory() as folder:
        bmp = Path(folder, 'look.bmp')
        subprocess.run(['sips', '-s', 'format', 'bmp', str(png), '--out', str(bmp)], check=True, stdout=subprocess.DEVNULL)
        return points(bmp)


def moved(a, b):
    """How much of the picture is not as before, in hundredths."""
    return sum(p != q for p, q in zip(a, b)) * 100 / len(a)


def changed(a, b):
    """A message of the app over the game is not a new picture: a tenth has to change."""
    return moved(a, b) > 10


def judge(said, looks):
    """said = lines of the emulator, looks = {start: [points of each picture]}: [(fine, words)]."""
    has = lambda text: any(text in line for line in said)
    rows = []
    for start, name in ((1, 'start'), (2, 'opened again')):
        seen = looks.get(start, [])
        colours = max((len(set(p)) for p in seen), default=0)
        news = sum(changed(a, b) for a, b in zip(seen, seen[1:]))
        # The colours of each picture and how much of it is new: to compare two runs of a game.
        each = ' '.join(str(len(set(p))) for p in seen)
        rows.append((colours > 3, f'{name}: {len(seen)} pictures, up to {colours} colours ({each})'))
        # Opened again it can wait at one page: only said, not judged.
        rows.append((news > 1 or start == 2, f'{name}: {news} changes of the picture (%: {" ".join(f"{moved(a, b):.0f}" for a, b in zip(seen, seen[1:]))})'))
    fast = [float(m[1]) for line in said if (m := re.search(r'fps=([\d.]+) speed=3x', line))]
    rows.append((bool(fast), f'3x: up to {max(fast, default=0):.0f} frames a second'))
    rows.append((has('save state 3: ok') and has('load state state-3.state: ok'), 'state saved and loaded'))
    rows.append((has('game closed'), 'left from the menu'))
    rows.append((has('resume: ok'), 'goes on from where it was left'))
    lost = sum('illegal opcode' in line.lower() for line in said)
    rows.append((not lost, f'{lost} illegal opcodes'))
    return rows


def main():
    slug, shots = sys.argv[1], Path(sys.argv[2])
    said = [line for line in (shots / 'stdout.txt').read_text(errors='replace').splitlines() if line.startswith('[retrodex-emu]')]
    looks = {}
    for line in (shots / 'plays.txt').read_text().splitlines():
        number, started, left = line.split()
        png = shots / f'play-{number}.png'
        if int(started) > int(left) and png.exists():
            looks.setdefault(int(started), []).append(look(png))
    rows = judge(said, looks)
    for fine, words in rows:
        print(f"{slug}: handheld {'ok' if fine else 'WRONG'}: {words}")
    return 0 if all(fine for fine, _ in rows) else 1


if __name__ == '__main__':
    sys.exit(main())
