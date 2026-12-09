"""Saves the icon pixels drawn by tool/icon/render_icon_test.dart as PNGs in
the iOS AppIcon set and the Android launcher folders.

  flutter test tool/icon/render_icon_test.dart
  python tool/icon/make_icons.py

PNGs are written as 8-bit RGB with no alpha channel: App Store Connect
rejects an app icon that has one (ITMS-90717), even a fully opaque one.
"""
import json
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'build' / 'icon'


def rgb_png(path, size):
    raw = (SRC / f'icon_{size}.rgba').read_bytes()
    assert len(raw) == size * size * 4, path
    rows = bytearray()
    for y in range(size):
        rows.append(0)  # no filter
        line = raw[y * size * 4:(y + 1) * size * 4]
        for x in range(size):
            rows += line[x * 4:x * 4 + 3]  # drop alpha (the icon is opaque)

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xFFFFFFFF)

    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 2, 0, 0, 0)) \
        + chunk(b'IDAT', zlib.compress(bytes(rows), 9)) + chunk(b'IEND', b'')
    path.write_bytes(png)


# iOS: every slot in the asset catalog, by its own size and scale.
icons = ROOT / 'ios' / 'Runner' / 'Assets.xcassets' / 'AppIcon.appiconset'
for image in json.loads((icons / 'Contents.json').read_text())['images']:
    points = float(image['size'].split('x')[0])
    scale = int(image['scale'].rstrip('x'))
    rgb_png(icons / image['filename'], round(points * scale))

# Android launcher icons.
for folder, size in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    rgb_png(ROOT / 'android' / 'app' / 'src' / 'main' / 'res' / f'mipmap-{folder}' / 'ic_launcher.png', size)
print('icons written')
