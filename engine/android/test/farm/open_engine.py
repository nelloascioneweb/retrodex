"""The published app with the engine's window open to adb (exported): the test
starts a game without going through the Library. Nothing else changes.
    open_engine.py <in.apk> <out.apk, not aligned nor signed>"""
import struct, sys, zipfile

EXPORTED, NAME = 0x01010010, 0x01010003


def opened(xml):
    xml = bytearray(xml)
    at, strings, ids, done = 8, [], [], 0
    while at < len(xml):
        kind, head, size = struct.unpack_from("<HHI", xml, at)
        if kind == 0x0001:  # the strings
            count, _, flags, start = struct.unpack_from("<IIII", xml, at + 8)
            for i in range(count):
                p = at + start + struct.unpack_from("<I", xml, at + head + i * 4)[0]
                if flags & 0x100:
                    p += 2 if xml[p] & 0x80 else 1
                    n = xml[p]
                    p += 1
                    if n & 0x80:
                        n, p = (n & 0x7F) << 8 | xml[p], p + 1
                    strings.append(xml[p:p + n].decode("utf-8", "replace"))
                else:
                    n = struct.unpack_from("<H", xml, p)[0]
                    strings.append(xml[p + 2:p + 2 + n * 2].decode("utf-16-le", "replace"))
        elif kind == 0x0180:  # the numbers of the attributes
            ids = struct.unpack_from(f"<{(size - 8) // 4}I", xml, at + 8)
        elif kind == 0x0102:  # an element
            tag = strings[struct.unpack_from("<I", xml, at + 20)[0]]
            first, each, count = struct.unpack_from("<HHH", xml, at + 24)
            places = {}
            for i in range(count):
                p = at + 16 + first + i * each
                name = struct.unpack_from("<I", xml, p + 4)[0]
                places[ids[name] if name < len(ids) else None] = p
            if tag == "activity" and strings[struct.unpack_from("<I", xml, places[NAME] + 16)[0]] == "com.mkxpz.MainActivity":
                struct.pack_into("<I", xml, places[EXPORTED] + 16, 0xFFFFFFFF)
                done += 1
        at += size
    assert done == 1, done
    return bytes(xml)


with zipfile.ZipFile(sys.argv[1]) as old, zipfile.ZipFile(sys.argv[2], "w") as new:
    for item in old.infolist():
        if item.filename.startswith("META-INF/") and item.filename.endswith((".RSA", ".SF", ".MF")):
            continue
        data = old.read(item)
        new.writestr(item, opened(data) if item.filename == "AndroidManifest.xml" else data, item.compress_type)
