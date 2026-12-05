#!/usr/bin/env python3
"""브랜드 PNG의 크기, RGB, 압축 해제, 배경색 및 glyph 색상 확인."""
import json
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BG = bytes((18, 60, 50))
FG = bytes((169, 235, 201))


def check(path, size):
    raw = path.read_bytes()
    assert raw[:8] == b'\x89PNG\r\n\x1a\n', path
    p, compressed = 8, []
    dimensions = None
    while p < len(raw):
        length = struct.unpack_from('>I', raw, p)[0]
        kind = raw[p+4:p+8]
        data = raw[p+8:p+8+length]
        crc = struct.unpack_from('>I', raw, p+8+length)[0]
        assert zlib.crc32(kind+data) == crc, path
        p += 12+length
        if kind == b'IHDR':
            dimensions = struct.unpack('>IIBBBBB', data)
        elif kind == b'IDAT':
            compressed.append(data)
        elif kind == b'IEND':
            break
    assert dimensions == (size, size, 8, 2, 0, 0, 0), (path, dimensions)
    assert p == len(raw), path
    data = zlib.decompress(b''.join(compressed))
    stride = size*3
    assert len(data) == size*(stride+1), path
    previous = bytes(stride)
    foreground = False
    for y in range(size):
        row = data[y*(stride+1):(y+1)*(stride+1)]
        assert row[0] == 2, (path, 'unexpected filter')
        previous = bytes((a+b)&255 for a,b in zip(row[1:], previous))
        if y == 0 or y == size-1:
            assert previous == BG*size, path
        foreground |= any(previous[i:i+3] == FG for i in range(0,stride,3))
    assert foreground, (path, 'missing mint glyph')


icons = ROOT/'ios/Runner/Assets.xcassets/AppIcon.appiconset'
for row in json.loads((icons/'Contents.json').read_text())['images']:
    check(icons/row['filename'], int(float(row['size'].split('x')[0])*float(row['scale'][:-1])))
for density, size in {'mdpi':48,'hdpi':72,'xhdpi':96,'xxhdpi':144,'xxxhdpi':192}.items():
    check(ROOT/f'android/app/src/main/res/mipmap-{density}/ic_launcher.png', size)
check(ROOT/'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png', 1024)
print('OK: full-bleed forest/mint PNGs, all sizes, RGB and CRC')
