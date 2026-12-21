#!/usr/bin/env python3
"""Deterministic launcher icon generator for Overmind (issue #11).

Draws a bold EEG trace (alpha spindles + a biphasic spike) on a dark navy
radial field, in the duel palette: cyan -> white -> red along the trace.

Outputs (all reproducible, byte-identical for a given run; Python stdlib only,
no generative AI, no third-party art):

  docs/icon-1024.png                     1024x1024 opaque master (store listing)
  tool/icon_512.png                      512x512 opaque
  android/.../mipmap-mdpi/ic_launcher.png        48
  android/.../mipmap-hdpi/ic_launcher.png        72
  android/.../mipmap-xhdpi/ic_launcher.png       96
  android/.../mipmap-xxhdpi/ic_launcher.png      144
  android/.../mipmap-xxxhdpi/ic_launcher.png     192
  android/.../mipmap-*/ic_launcher_foreground.png (108/162/216/324/432, transparent)
  android/.../mipmap-*/ic_launcher_background.png (same sizes, opaque field)
  android/.../mipmap-anydpi-v26/ic_launcher.xml   adaptive icon

Usage:  python3 tool/gen_icon.py [--preview]
"""
from __future__ import annotations

import math
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RES = os.path.join(ROOT, "android", "app", "src", "main", "res")

CYAN = (53, 182, 255)     # 0xFF35B6FF
WHITE = (235, 244, 255)
RED = (255, 75, 75)       # 0xFFFF4B4B
NAVY_TOP = (18, 25, 44)
NAVY_BOTTOM = (6, 9, 16)

# Stroke geometry in normalised units of the canvas side.
STROKE_HALF = 0.025       # ~2.4 px half-width at 512 -> ~0.25 canvas units
TRACE_SPAN = 0.47         # half horizontal span around the centre


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else hi if v > hi else v


# Vertices of the trace (u in [-1, 1], y up, 0 = centre). A plotted EEG:
# flat lead, two alpha cycles, one tall spike, flat tail. Few features on
# purpose: at 48 px there are only ~40 px of horizontal space.
TRACE_POINTS = (
    (-1.00, 0.000),
    (-0.92, 0.000),
    (-0.78, 0.140),
    (-0.50, -0.140),
    (-0.22, 0.140),
    (0.02, -0.140),
    (0.18, 0.000),
    (0.30, 0.330),
    (0.52, -0.250),
    (0.66, 0.000),
    (0.78, 0.075),
    (0.90, -0.075),
    (1.00, 0.000),
)


def trace_y(u: float) -> float:
    """EEG trace height at horizontal position u in [-1, 1]: linear
    interpolation over TRACE_POINTS. Deterministic, no randomness."""
    if u <= TRACE_POINTS[0][0] or u >= TRACE_POINTS[-1][0]:
        return 0.0
    for (u0, y0), (u1, y1) in zip(TRACE_POINTS, TRACE_POINTS[1:]):
        if u0 <= u <= u1:
            t = (u - u0) / (u1 - u0) if u1 > u0 else 0.0
            return y0 + (y1 - y0) * t
    return 0.0


def trace_color(u: float):
    """Cyan -> white -> red along the trace (the duel's two players)."""
    if u <= 0:
        return CYAN
    if u >= 1:
        return RED
    mid = 0.5
    if u < mid:
        k = u / mid
        return tuple(CYAN[i] * (1 - k) + WHITE[i] * k for i in range(3))
    k = (u - mid) / (1 - mid)
    return tuple(WHITE[i] * (1 - k) + RED[i] * k for i in range(3))


def bg_color(nx: float, ny: float):
    """Dark navy vertical gradient plus a soft centre glow."""
    t = ny
    r = NAVY_TOP[0] * (1 - t) + NAVY_BOTTOM[0] * t
    g = NAVY_TOP[1] * (1 - t) + NAVY_BOTTOM[1] * t
    b = NAVY_TOP[2] * (1 - t) + NAVY_BOTTOM[2] * t
    dx, dy = nx - 0.5, ny - 0.5
    d = math.sqrt(dx * dx + dy * dy) / 0.62
    if d < 1.0:
        a = (1.0 - d) ** 2.0 * 0.55
        r += (26 - r) * a
        g += (48 - g) * a
        b += (86 - b) * a
    return r, g, b


def render(size: int, *, background: bool = True, trace: bool = True, safe: float = 1.0):
    """Render a size x size RGBA image as rows of bytes.

    safe shrinks the trace around the centre (1.0 = full canvas, 0.62 = adaptive
    foreground safe zone). 2x2 supersampling, analytic distance to the curve."""
    ss = 2
    n = size
    inv = 1.0 / n
    y_at = [0.0] * (n + 2)
    for i in range(n + 2):
        u = ((i - 0.5) * inv - 0.5) / (TRACE_SPAN * safe)
        # safe shrinks BOTH axes: the adaptive foreground must stay inside
        # the 66% safe zone, not just be horizontally narrower.
        y_at[i] = trace_y(u) * safe
    slope = [0.0] * (n + 2)
    for i in range(1, n + 1):
        # dy/dnx: since y_at is sampled per pixel column, the finite
        # difference already is dy/dnx (no extra 1/TRACE_SPAN factor).
        slope[i] = (y_at[i + 1] - y_at[i - 1]) * 0.5 * n
    half = STROKE_HALF * safe
    glow = half * 2.6

    rows = []
    for py in range(n):
        row = bytearray()
        for px in range(n):
            ar = ag = ab = aa = 0.0
            for sy in range(ss):
                for sx in range(ss):
                    nx = (px + (sx + 0.5) / ss) * inv
                    ny = (py + (sy + 0.5) / ss) * inv
                    r = g = b = 0.0
                    a = 1.0 if background else 0.0
                    if background:
                        r, g, b = bg_color(nx, ny)
                    if trace:
                        fy = 0.5 - ny  # y up, 0 at centre
                        i = min(n - 1, max(0, int(nx * n)))
                        ty = y_at[i]
                        m = slope[i]
                        # Perpendicular distance: constant stroke thickness
                        # even where the trace is steep.
                        dd = abs(fy - ty) / math.sqrt(1.0 + m * m)
                        pxw = 1.0 / n
                        cov = clamp((half - dd) / pxw + 0.5, 0.0, 1.0)
                        u = (nx - 0.5) / (TRACE_SPAN * safe)
                        # Outside the trace span there is no trace at all: the
                        # signal ends at the edges of the leads.
                        if abs(u) > 1.0:
                            cov = 0.0
                        if cov > 0.0:
                            cr, cg, cb = trace_color(u)
                            shade = 0.86 + 0.20 * clamp((half - dd) / half, 0.0, 1.0)
                            cr = min(255.0, cr * shade)
                            cg = min(255.0, cg * shade)
                            cb = min(255.0, cb * shade)
                            if a < 1.0:
                                r, g, b = cr, cg, cb
                                a = cov
                            else:
                                r = r * (1 - cov) + cr * cov
                                g = g * (1 - cov) + cg * cov
                                b = b * (1 - cov) + cb * cov
                        elif dd < glow and abs(u) <= 1.0:
                            ha = (1.0 - (dd - half) / (glow - half)) ** 2.2 * 0.30
                            cr, cg, cb = trace_color(u)
                            if a < 1.0:
                                r, g, b = cr * 0.9, cg * 0.9, cb * 0.9
                                a = ha
                            else:
                                r = r * (1 - ha) + cr * ha
                                g = g * (1 - ha) + cg * ha
                                b = b * (1 - ha) + cb * ha
                    ar += r
                    ag += g
                    ab += b
                    aa += a
            k = ss * ss
            row += bytes(
                (
                    int(clamp(ar / k, 0, 255)),
                    int(clamp(ag / k, 0, 255)),
                    int(clamp(ab / k, 0, 255)),
                    int(clamp(aa / k * 255.0, 0, 255)),
                )
            )
        rows.append(bytes(row))
    return rows


def png_bytes(rows, size: int) -> bytes:
    raw = b"".join(b"\x00" + r for r in rows)

    def chunk(typ: bytes, data: bytes) -> bytes:
        c = struct.pack(">I", len(data)) + typ + data
        return c + struct.pack(">I", zlib.crc32(typ + data) & 0xFFFFFFFF)

    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def write(path: str, rows, size: int) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = png_bytes(rows, size)
    with open(path, "wb") as f:
        f.write(data)
    print(f"  {os.path.relpath(path, ROOT)}  {size}x{size}  {len(data)} B")


def ascii_preview(rows, size: int, cols: int = 72) -> str:
    """Downsample to ASCII so the shape can be checked without an image tool."""
    step = max(1, size // cols)
    out = []
    for y in range(0, size, step * 2):
        line = []
        for x in range(0, size, step):
            r, g, b, a = rows[y][x * 4 : x * 4 + 4]
            lum = (0.3 * r + 0.5 * g + 0.2 * b) * (a / 255.0)
            line.append(" .:-=+*#@"[min(8, int(lum / 30))])
        out.append("".join(line))
    return "\n".join(out)


def main(argv):
    if "--preview" in argv:
        print(ascii_preview(render(256), 256))
        return

    print("Overmind icon (deterministic, stdlib only)")
    write(os.path.join(ROOT, "docs", "icon-1024.png"), render(1024), 1024)
    write(os.path.join(HERE, "icon_512.png"), render(512), 512)

    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for dens, sz in legacy.items():
        write(os.path.join(RES, f"mipmap-{dens}", "ic_launcher.png"), render(sz), sz)

    adaptive = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    for dens, sz in adaptive.items():
        write(
            os.path.join(RES, f"mipmap-{dens}", "ic_launcher_foreground.png"),
            render(sz, background=False, safe=0.58),
            sz,
        )
        write(
            os.path.join(RES, f"mipmap-{dens}", "ic_launcher_background.png"),
            render(sz, trace=False),
            sz,
        )

    anydpi = os.path.join(RES, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, "ic_launcher.xml"), "w", encoding="utf-8") as f:
        f.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@mipmap/ic_launcher_background" />\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
            "</adaptive-icon>\n"
        )
    print("  android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml")


if __name__ == "__main__":
    main(sys.argv[1:])
