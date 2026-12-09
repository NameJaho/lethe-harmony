"""Build three app icons with the Python standard library."""

import math
from pathlib import Path
import struct
import zlib


PINE = (23, 111, 84, 255)
INK = (15, 86, 63, 255)
PAPER = (249, 253, 250, 255)
FOLD = (159, 211, 184, 255)
CLEAR = (0, 0, 0, 0)


def contains(vertices, x, y):
    inside = False
    previous = vertices[-1]
    for next_point in vertices:
        x1, y1 = previous
        x2, y2 = next_point
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            inside = not inside
        previous = next_point
    return inside


def rgba(x, y):
    # Coordinates use a 100 × 100 design grid.
    if math.hypot(max(abs(x - 50) - 30, 0), max(abs(y - 50) - 30, 0)) > 18:
        return CLEAR
    if contains(((23, 50), (79, 25), (66, 77), (51, 63), (42, 73), (38, 60)), x, y):
        if contains(((79, 25), (42, 73), (38, 60)), x, y):
            return FOLD
        return PAPER
    return PINE if y < 76 else INK


def chunk(name, data):
    return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))


def icon(size):
    rows = bytearray()
    offsets = (0.25, 0.75)
    for y in range(size):
        rows.append(0)
        for x in range(size):
            samples = [rgba((x + dx) * 100 / size, (y + dy) * 100 / size) for dx in offsets for dy in offsets]
            covered = [pixel for pixel in samples if pixel[3]]
            if covered:
                rows.extend(sum(pixel[n] for pixel in covered) // len(covered) for n in range(3))
                rows.append(len(covered) * 255 // len(samples))
            else:
                rows.extend(CLEAR)
    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")


if __name__ == "__main__":
    project = Path(__file__).resolve().parent.parent
    app = icon(256)
    outputs = {
        "AppScope/resources/base/media/app_icon.png": app,
        "entry/src/main/resources/base/media/app_icon.png": app,
        "entry/src/main/resources/base/media/startIcon.png": icon(128),
    }
    for relative, data in outputs.items():
        path = project / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        print(relative)
