#!/usr/bin/env python3
"""How many times a Pokemon game of the GBA was saved, from its save file:
"no file", "none" (never saved) or "saved N times".

    gen3_save.py <game.sav>

The save is two copies of 14 blocks of 4 KB. A block ends with its number, the
sum of its data, a mark and how many times the game was saved. Only a copy with
all its blocks whole counts: the others are what the game would call corrupted.
"""
import struct
import sys
from pathlib import Path

BLOCK, BLOCKS, MARK = 0x1000, 14, 0x08012025


def saved(data):
    counts = []
    for copy in range(2):
        numbers, times = set(), set()
        for i in range(BLOCKS):
            block = data[(copy * BLOCKS + i) * BLOCK:][:BLOCK]
            if len(block) < BLOCK:
                break
            number, _, mark, count = struct.unpack_from('<HHII', block, 0xFF4)
            if mark == MARK:
                numbers.add(number)
                times.add(count)
        if len(numbers) == BLOCKS and len(times) == 1:
            counts.append(times.pop())
    return max(counts, default=None)


def main():
    file = Path(sys.argv[1])
    if not file.is_file():
        return 'no file'
    times = saved(file.read_bytes())
    return 'none' if times is None else f'saved {times} times'


if __name__ == '__main__':
    print(main())
