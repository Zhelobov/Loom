from pathlib import Path
import struct, zlib

def read(p):
    b = p.read_bytes()
    assert b[:8] == b'\x89PNG\r\n\x1a\n'
    w, h, depth, t, c, f, it = struct.unpack_from('>IIBBBBB', b, 16)
    assert (w, h, depth, t, c, f, it) == (800, 320, 8, 6, 0, 0, 0)
    raw = bytearray()
    pos = 8
    while pos < len(b):
        n = struct.unpack_from('>I', b, pos)[0]
        assert zlib.crc32(b[pos + 4:pos + 8 + n]) == struct.unpack_from('>I', b, pos + n + 8)[0]
        if b[pos + 4:pos + 8] == b'IDAT':
            raw.extend(b[pos + 8:pos + n + 8])
        pos += n + 12
    data = zlib.decompress(raw)
    stride = w * 4
    assert len(data) == (stride + 1) * h
    prev = bytearray(stride)
    rows = []
    for y in range(h):
        pos = y * (stride + 1)
        row = bytearray(data[pos + 1:pos + 1 + stride])
        typ = data[pos]
        assert typ in (0, 1, 2, 3, 4)
        if typ:
            for j in range(stride):
                a = row[j - 4] if j >= 4 else 0
                up = prev[j]
                if typ == 1:
                    m = a
                elif typ == 2:
                    m = up
                elif typ == 3:
                    m = (up + a) // 2
                else:
                    x = prev[j - 4] if j >= 4 else 0
                    pa, pb, pc = (abs(up - x), abs(a - x), abs(a + up - 2 * x))
                    m = a if pa <= pb and pa <= pc else up if pb <= pc else x
                row[j] = row[j] + m & 255
        rows.append(row)
        prev = row
    return rows

def extract(rows):
    bg = list(rows[0][:4])
    masks = [set() for _ in range(10)]
    for y, r in enumerate(rows):
        for x in range(800):
            j = 4 * x
            if max((abs(r[j + i] - bg[i]) for i in range(4))) >= 16:
                masks[y // 160 * 5 + x // 160].add(y * 800 + x)
    return (masks, bg)

def iou(a, b):
    return round(100 * len(a & b) / len(a | b), 2)
path = Path(__file__).parent
for theme in ['Day', 'Night']:
    ref, bg = extract(read(path / ('native-' + theme + '.png')))
    print(theme, bg, [len(x) for x in ref])
    for platform in ['Windows', 'Linux']:
        for step in ['before', 'after']:
            cand, b = extract(read(path / (platform + '-' + step + '-' + theme + '.png')))
            print(platform, step, b, iou(set.union(*ref), set.union(*cand)), [iou(x, y) for x, y in zip(ref, cand)])
