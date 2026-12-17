#!/usr/bin/env python3
"""Draw Wayfinder's compass icon and the asset catalog entries."""

import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ICONSET = ROOT / "WayfinderApp" / "Assets.xcassets" / "AppIcon.appiconset"
ACCENT = ROOT / "WayfinderApp" / "Assets.xcassets" / "AccentColor.colorset"


def pixel(size, x, y):
    return y * size + x


def draw(size):
    pixels = [(0, 0, 0, 0)] * (size * size)

    def set_px(x, y, color, coverage):
        if coverage <= 0 or not (0 <= x < size and 0 <= y < size):
            return
        index = pixel(size, x, y)
        dr, dg, db, da = pixels[index]
        sr, sg, sb, sa = color
        alpha = max(0.0, min(1.0, coverage)) * (sa / 255)
        out_a = alpha + (da / 255) * (1 - alpha)
        if out_a <= 0:
            return
        def channel(source, destination):
            blended = source * alpha + destination * (da / 255) * (1 - alpha)
            return max(0, min(255, int(round(blended / out_a))))

        pixels[index] = (
            channel(sr, dr),
            channel(sg, dg),
            channel(sb, db),
            max(0, min(255, int(round(out_a * 255)))),
        )

    def fill_disc(cx, cy, radius, color):
        r = radius + 1
        for y in range(int(cy - r), int(cy + r) + 1):
            for x in range(int(cx - r), int(cx + r) + 1):
                dist = ((x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2) ** 0.5
                set_px(x, y, color, radius - dist + 0.5)

    def fill_round_rect(rect_radius, color):
        inset = size * 0.045
        left, top = inset, inset
        right, bottom = size - inset, size - inset
        radius = rect_radius
        for y in range(size):
            for x in range(size):
                px, py = x + 0.5, y + 0.5
                if px < left or py < top or px > right or py > bottom:
                    continue
                dx = 0.0
                dy = 0.0
                if px < left + radius:
                    dx = left + radius - px
                elif px > right - radius:
                    dx = px - (right - radius)
                if py < top + radius:
                    dy = top + radius - py
                elif py > bottom - radius:
                    dy = py - (bottom - radius)
                if dx == 0 and dy == 0:
                    set_px(x, y, color, 1)
                else:
                    dist = (dx * dx + dy * dy) ** 0.5
                    set_px(x, y, color, radius - dist + 0.5)

    def fill_triangle(points, color):
        xs = [p[0] for p in points]
        ys = [p[1] for p in points]
        min_x, max_x = int(min(xs)) - 1, int(max(xs)) + 2
        min_y, max_y = int(min(ys)) - 1, int(max(ys)) + 2

        def edge(a, b, p):
            return (p[0] - a[0]) * (b[1] - a[1]) - (p[1] - a[1]) * (b[0] - a[0])

        for y in range(max(0, min_y), min(size, max_y)):
            for x in range(max(0, min_x), min(size, max_x)):
                samples = 0
                hits = 0
                for oy in (0.25, 0.75):
                    for ox in (0.25, 0.75):
                        samples += 1
                        p = (x + ox, y + oy)
                        w0 = edge(points[1], points[2], p)
                        w1 = edge(points[2], points[0], p)
                        w2 = edge(points[0], points[1], p)
                        if (w0 >= 0 and w1 >= 0 and w2 >= 0) or (w0 <= 0 and w1 <= 0 and w2 <= 0):
                            hits += 1
                set_px(x, y, color, hits / samples)

    teal = (20, 77, 82, 255)
    amber = (242, 184, 48, 255)
    cream = (226, 238, 236, 255)
    hub = (245, 248, 246, 255)
    fill_round_rect(size * 0.225, teal)
    center = size / 2
    fill_disc(center, center, size * 0.31, (14, 58, 64, 255))
    # Ring is a disc stroke: outer disc of amber minus an inner disc of the same teal.
    fill_disc(center, center, size * 0.285, amber)
    fill_disc(center, center, size * 0.268, (14, 58, 64, 255))
    top = center - size * 0.20
    bottom = center + size * 0.20
    half = size * 0.055
    notch = size * 0.035
    fill_triangle([(center, top), (center + half, center), (center, center - notch)], amber)
    fill_triangle([(center, top), (center, center - notch), (center - half, center)], amber)
    fill_triangle([(center, bottom), (center - half, center), (center, center + notch)], cream)
    fill_triangle([(center, bottom), (center, center + notch), (center + half, center)], cream)
    fill_disc(center, center, size * 0.028, hub)
    return pixels


def write_png(path, size, pixels):
    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for x in range(size):
            r, g, b, a = pixels[pixel(size, x, y)]
            raw.extend((r, g, b, a))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    path.write_bytes(png)


def downsample(source, source_size, target):
    scale = source_size // target
    output = []
    for y in range(target):
        for x in range(target):
            r = g = b = a = 0
            count = scale * scale
            for oy in range(scale):
                for ox in range(scale):
                    pr, pg, pb, pa = source[pixel(source_size, x * scale + ox, y * scale + oy)]
                    r += pr
                    g += pg
                    b += pb
                    a += pa
            output.append((r // count, g // count, b // count, a // count))
    return output


def main():
    ICONSET.mkdir(parents=True, exist_ok=True)
    master_size = 1024
    master = draw(master_size)
    slots = [
        ("icon_16x16.png", 16, "16x16", "1x"),
        ("icon_16x16@2x.png", 32, "16x16", "2x"),
        ("icon_32x32.png", 32, "32x32", "1x"),
        ("icon_32x32@2x.png", 64, "32x32", "2x"),
        ("icon_128x128.png", 128, "128x128", "1x"),
        ("icon_128x128@2x.png", 256, "128x128", "2x"),
        ("icon_256x256.png", 256, "256x256", "1x"),
        ("icon_256x256@2x.png", 512, "256x256", "2x"),
        ("icon_512x512.png", 512, "512x512", "1x"),
        ("icon_512x512@2x.png", 1024, "512x512", "2x"),
    ]
    images = []
    for filename, pixels_size, point, scale in slots:
        if pixels_size == master_size:
            raster = master
        else:
            raster = downsample(master, master_size, pixels_size)
        write_png(ICONSET / filename, pixels_size, raster)
        images.append(
            f'''    {{
      "filename" : "{filename}",
      "idiom" : "mac",
      "scale" : "{scale}",
      "size" : "{point}"
    }}'''
        )
    (ICONSET / "Contents.json").write_text(
        "{\n  \"images\" : [\n" + ",\n".join(images) + "\n  ],\n  \"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  }\n}\n"
    )
    accent = ACCENT
    accent.mkdir(parents=True, exist_ok=True)
    (accent / "Contents.json").write_text(
        """{
  "colors" : [
    {
      "color" : {
        "color-space" : "srgb",
        "components" : {
          "alpha" : "1.000",
          "blue" : "0.420",
          "green" : "0.435",
          "red" : "0.086"
        }
      },
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
"""
    )
    assets = ROOT / "WayfinderApp" / "Assets.xcassets"
    (assets / "Contents.json").write_text(
        "{\n  \"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  }\n}\n"
    )


if __name__ == "__main__":
    main()
