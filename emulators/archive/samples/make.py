#!/usr/bin/env python3
"""Small installers laid out like those of Inno Setup 6.6.1, with invented files,
for the tests of rdx_inno.c and of desktop/src/inno.ts. Nothing in them can run.

python3 make.py FOLDER [--print]  writes them; --print also writes "name size crc32" of the files of "good".
"""
import hashlib, lzma, os, struct, sys, zlib

MARK = b'rDlPtS\xcd\xe6\xd7\x7b\x0b\x2a'
CALLS, LOCKED, PACKED = 4, 8, 16
TWO = {'id': lzma.FILTER_LZMA2, 'dict_size': 1 << 20}
ONE = {'id': lzma.FILTER_LZMA1, 'dict_size': 8 << 20}

GAME = {
    'Game.ini': b'[Game]\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Prova\r\n',
    'Data\\Scripts.rxdata': b'\x04\x08[\x00' + bytes(range(256)) * 300,
    'Data\\Map001.rxdata': b'map one ' * 900,
    'Graphics\\Titles\\Pok\u00e8 \U0001F30E.png': b'png' * 1000,
    'Audio\\empty.ogg': b'',
}
# Jumps forward, back, across 64 KB and in the last bytes.
PROGRAM = bytearray(b'MZ' + b'\x90' * 70000)
for at, to in ((10, 500), (100, -60), (300, 0x123456), (900, 0x7000000), (65533, 40), (65600, -65000), (69998, 3)):
    PROGRAM[at:at + 5] = (b'\xe8' if at % 200 else b'\xe9') + struct.pack('<i', to)
PROGRAM = bytes(PROGRAM[:70002])

PROGRAM_HEAD = (b'MZ' + b'\0' * 58 + struct.pack('<I', 64) + b'PE\0\0').ljust(512, b'\0')


def packed_calls(data):
    """What the compiler does to a program before packing it."""
    b, i = bytearray(data), 0
    while i <= len(b) - 5:
        if b[i] in (0xE8, 0xE9) and 0x10000 - i % 0x10000 >= 5:
            if b[i + 4] in (0, 0xFF):
                to = b[i + 1] | b[i + 2] << 8 | b[i + 3] << 16
                if to & 0x800000:
                    b[i + 4] ^= 0xFF
                to = (to + i + 5) & 0xFFFFFF
                b[i + 1:i + 4] = struct.pack('<I', to)[:3]
            i += 5
        else:
            i += 1
    return bytes(b)


def text(s):
    b = s.encode('utf-16-le')
    return struct.pack('<I', len(b)) + b


def raw(data, how):
    return lzma.compress(data, lzma.FORMAT_RAW, filters=[how])


def one_props(how=ONE):
    return b'\x5d' + struct.pack('<I', how['dict_size'])


def block(data):
    out, data = b'', one_props() + raw(data, ONE)
    for i in range(0, len(data), 4096):
        out += struct.pack('<I', zlib.crc32(data[i:i + 4096])) + data[i:i + 4096]
    head = struct.pack('<IB', len(out), 1)
    return struct.pack('<I', zlib.crc32(head)) + head + out


def installer(chunks, names=None, version='6.6.1', locked=False, revision=2, spoil=None, pieces=0):
    """chunks: [(how or None, [(name(s), data, flags)])]"""
    data, places, entries = b'', [], []
    for how, files in chunks:
        start, body = len(data), b''
        for name, content, flags in files:
            stored = packed_calls(content) if flags & CALLS else content
            places.append([start, len(body), len(content), hashlib.sha256(content).digest(), flags | (PACKED if how else 0)])
            for n in [name] if isinstance(name, str) else name:
                entries.append((n, len(places) - 1))
            body += stored
        if how is None:
            pack = body
        elif how['id'] == lzma.FILTER_LZMA2:
            pack = b'\x10' + raw(body, how)
        else:
            pack = one_props(how) + raw(body, how)
        data += b'zlb\x1a' + pack
        for p in places:
            if len(p) == 5 and p[0] == start:
                p.append(len(pack))
    if spoil is not None:
        places[spoil][3] = bytes(32)
    header = text('Prova') + text('Prova 1.0') + text('{app}\\not a file') + b'\0' * 40
    for n, i in entries:
        header += text('') + text(n if n[0] == '{' else '{app}\\' + n) + b'\0' * 4 * 14 + b'\0' * 33 + b'\0' * 20 + struct.pack('<iiq', i, 32, 0) + b'\0' * 12
    table = b''.join(struct.pack('<iiqqqq32sQIIB', pieces, pieces, s, f, n, p, h, 0, 0, 0, fl) for s, f, n, h, fl, p in places)
    lists = ('Inno Setup Setup Data (%s)' % version).encode().ljust(64, b'\0')
    lists += struct.pack('<I', 0) + bytes([1 if locked else 0]) + b'\0' * 48 + block(header) + block(table)
    program = PROGRAM_HEAD
    at1 = len(program) + 64
    at0 = at1 + len(data)
    total = at0 + len(lists)
    if revision == 2:
        t = MARK + struct.pack('<I', 2) + struct.pack('<qqIiqq', total, 0, 0, 0, at0, at1)
    else:
        t = MARK + struct.pack('<I', 1) + struct.pack('<IIIiII', total, 0, 0, 0, at0, at1)
    return program + t.ljust(64, b'\0') + data + lists


def samples():
    files = [(n, c, 0) for n, c in GAME.items()]
    program = [(('Game.exe', 'Copy of Game.exe', '{tmp}\\Game.exe'), PROGRAM, CALLS), ('{tmp}\\helper.dll', b'not the game', 0)]
    good = [(ONE, files[:2] + program), (TWO, files[2:4]), (None, files[4:] + [('stored.txt', b'as it is', 0)])]
    return {
        'good': installer(good),
        'old-table': installer(good, revision=1),
        'other-version': installer(good, version='6.4.0'),
        'locked': installer(good, locked=True),
        'locked-file': installer([(ONE, [('Game.ini', b'x', LOCKED)])]),
        'in-pieces': installer(good, pieces=1),
        'damaged': installer(good, spoil=1),
        'outside': installer([(ONE, [('..\\..\\evil.rb', b'x', 0)])]),
        'drive': installer([(ONE, [('C:\\evil.rb', b'x', 0)])]),
        'cut': installer(good)[:-300],
        'not-inno': PROGRAM_HEAD + b'\0' * 5000,
    }


if __name__ == '__main__':
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, b in samples().items():
        with open(os.path.join(out, name + '.bin'), 'wb') as f:
            f.write(b)
    if '--print' in sys.argv:
        sys.stdout.reconfigure(encoding='utf-8')
        for n, c in [*GAME.items(), ('Game.exe', PROGRAM), ('Copy of Game.exe', PROGRAM), ('stored.txt', b'as it is')]:
            print(n.replace('\\', '/'), len(c), '%08x' % zlib.crc32(c))
