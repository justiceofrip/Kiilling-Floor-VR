"""Generate crisp anti-aliased UI icons & CRT TV-static textures for KFVRGameplay.

Produces uncompressed bottom-left TGA assets imported by KFVRTraderPanel.uc:
  - KFVRStarFilled.tga  (128x128 32-bit RGBA: mathematically uniform 5-point star)
  - KFVRStarOutline.tga (128x128 32-bit RGBA: matching uniform 5-point star outline)
  - KFVRNoDlcBadge.tga  (256x128 24-bit RGB: crisp 'DLC' text with bright red X cross)
  - KFVRTVStatic0..3.tga (256x256 24-bit RGB: animated Horzine CRT TV static w/ scanlines)
"""
import math
import pathlib
import random
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
TEX_DIR = ROOT / 'unrealscript' / 'KFVRGameplay' / 'Textures'


def write_tga_rgba(path: pathlib.Path, w: int, h: int, pixels):
    """Write 32-bit uncompressed BGRA TGA (bottom-left origin, alpha=8 bits)."""
    hdr = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x08)
    buf = bytearray()
    for y in range(h - 1, -1, -1):
        row = pixels[y]
        for r, g, b, a in row:
            buf.extend((b, g, r, a))
    path.write_bytes(hdr + bytes(buf))


def write_tga_rgb(path: pathlib.Path, w: int, h: int, pixels):
    """Write 24-bit uncompressed BGR TGA (bottom-left origin, descriptor 0x00)."""
    hdr = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, w, h, 24, 0x00)
    buf = bytearray()
    for y in range(h - 1, -1, -1):
        row = pixels[y]
        for r, g, b in row:
            buf.extend((b, g, r))
    path.write_bytes(hdr + bytes(buf))


def point_in_poly(x, y, poly):
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if ((y1 > y) != (y2 > y)) and (x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-12) + x1):
            inside = not inside
    return inside


def dist_to_segment(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    l2 = vx * vx + vy * vy
    t = 0.0 if l2 < 1e-12 else max(0.0, min(1.0, (wx * vx + wy * vy) / l2))
    dx, dy = px - (ax + t * vx), py - (ay + t * vy)
    return math.hypot(dx, dy)


def make_star_poly(cx, cy, r_outer):
    # Mathematically exact regular 5-pointed star: inner radius = r_outer * sin(18 deg) / sin(54 deg)
    r_inner = r_outer * (math.sin(math.radians(18.0)) / math.sin(math.radians(54.0)))
    verts = []
    for k in range(10):
        ang = math.radians(-90.0 + k * 36.0)
        r = r_outer if (k % 2 == 0) else r_inner
        verts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    return verts


def generate_stars():
    w = h = 128
    cx, cy = 63.5, 65.5
    poly = make_star_poly(cx, cy, 54.0)
    filled = [[(0, 0, 0, 0)] * w for _ in range(h)]
    outline = [[(0, 0, 0, 0)] * w for _ in range(h)]
    # 4x4 supersampling for silky-smooth anti-aliased edges with ZERO jaggedness!
    subs = (-0.375, -0.125, 0.125, 0.375)
    stroke_half = 4.6
    for y in range(h):
        for x in range(w):
            in_cnt = 0
            edge_cnt = 0
            for sy in subs:
                py = y + sy
                for sx in subs:
                    px = x + sx
                    inside = point_in_poly(px, py, poly)
                    if inside:
                        in_cnt += 1
                    # Distance to polygon boundary for crisp uniform outline
                    md = 1e9
                    for i in range(10):
                        ax, ay = poly[i]
                        bx, by = poly[(i + 1) % 10]
                        d = dist_to_segment(px, py, ax, ay, bx, by)
                        if d < md:
                            md = d
                    if md <= stroke_half:
                        edge_cnt += 1
            a_fill = int(round(255.0 * in_cnt / 16.0))
            a_out = int(round(255.0 * edge_cnt / 16.0))
            # Premultiplied white RGB so both STY_Alpha (ALPHA=1) and FB_Translucent look razor-sharp!
            filled[y][x] = (255, 255, 255, a_fill) if a_fill > 0 else (0, 0, 0, 0)
            outline[y][x] = (255, 255, 255, a_out) if a_out > 0 else (0, 0, 0, 0)
    write_tga_rgba(TEX_DIR / 'KFVRStarFilled.tga', w, h, filled)
    write_tga_rgba(TEX_DIR / 'KFVRStarOutline.tga', w, h, outline)
    print('Wrote KFVRStarFilled.tga & KFVRStarOutline.tga')


def draw_thick_seg(px, py, segs, half_w):
    for ax, ay, bx, by in segs:
        if dist_to_segment(px, py, ax, ay, bx, by) <= half_w:
            return True
    return False


def generate_no_dlc_badge():
    # Crisp 256x128 badge: dark slate box, crisp bold 'DLC' letters, vivid red diagonal X cross through them!
    w, h = 256, 128
    # Bold geometric vector strokes for 'D', 'L', 'C' centered in [30..226] x [24..104]
    letter_segs = [
        # D (x: 34..84, y: 26..102)
        (38, 28, 38, 100),
        (38, 28, 66, 28),
        (66, 28, 82, 44),
        (82, 44, 82, 84),
        (82, 84, 66, 100),
        (38, 100, 66, 100),
        # L (x: 104..148, y: 26..102)
        (108, 28, 108, 100),
        (108, 100, 148, 100),
        # C (x: 170..218, y: 26..102)
        (216, 40, 202, 28),
        (202, 28, 182, 28),
        (182, 28, 168, 44),
        (168, 44, 168, 84),
        (168, 84, 182, 100),
        (182, 100, 202, 100),
        (202, 100, 216, 88),
    ]
    cross_segs = [
        (20, 18, 236, 110),
        (236, 18, 20, 110),
    ]
    pixels = [[(0, 0, 0)] * w for _ in range(h)]
    subs = (-0.25, 0.25)
    for y in range(h):
        for x in range(w):
            # Badge border & dark charcoal plate
            border = (x < 5 or x >= w - 5 or y < 5 or y >= h - 5)
            inner_edge = (5 <= x < 8 or w - 8 <= x < w - 5 or 5 <= y < 8 or h - 8 <= y < h - 5)
            r_acc = g_acc = b_acc = 0.0
            for sy in subs:
                py = y + sy
                for sx in subs:
                    px = x + sx
                    if border:
                        r, g, b = 152, 32, 36
                    elif inner_edge:
                        r, g, b = 46, 18, 20
                    else:
                        r, g, b = 26, 22, 24
                    if draw_thick_seg(px, py, letter_segs, 6.2):
                        r, g, b = 188, 186, 192
                    # Subtle dark outline around the red X so it pops crisply over 'DLC'
                    if draw_thick_seg(px, py, cross_segs, 8.2):
                        r, g, b = 52, 10, 12
                    if draw_thick_seg(px, py, cross_segs, 5.4):
                        r, g, b = 238, 42, 46
                    r_acc += r; g_acc += g; b_acc += b
            pixels[y][x] = (int(r_acc / 4.0), int(g_acc / 4.0), int(b_acc / 4.0))
    write_tga_rgb(TEX_DIR / 'KFVRNoDlcBadge.tga', w, h, pixels)
    print('Wrote KFVRNoDlcBadge.tga')


def generate_tv_static():
    # 4 distinct 256x256 Horzine CCTV/CRT static frames with subtle scanlines,
    # phosphor vignette, crimson Horzine bezel border, and crisp inner corner brackets!
    w = h = 256
    for frame in range(4):
        rng = random.Random(1065 + frame * 7919)
        pixels = [[(0, 0, 0)] * w for _ in range(h)]
        roll_y = (frame * 64 + 28) % h
        for y in range(h):
            # Subtle horizontal CRT scanline modulation + moving hum bar
            scan = 0.80 if (y % 3 == 0) else 1.0
            hum_d = min(abs(y - roll_y), h - abs(y - roll_y))
            hum = 1.24 if hum_d < 10 else (1.10 if hum_d < 22 else 1.0)
            ny = (y - 127.5) / 127.5
            for x in range(w):
                # Outer metal/crimson Horzine monitor frame (12 px)
                if x < 5 or x >= w - 5 or y < 5 or y >= h - 5:
                    pixels[y][x] = (176, 28, 32)
                    continue
                if x < 11 or x >= w - 11 or y < 11 or y >= h - 11:
                    pixels[y][x] = (24, 16, 17)
                    continue
                if x == 11 or x == w - 12 or y == 11 or y == h - 12:
                    pixels[y][x] = (118, 26, 30)
                    continue
                # Crisp inner corner reticle brackets showing the bounding cavity
                in_x = min(x - 12, w - 13 - x)
                in_y = min(y - 12, h - 13 - y)
                if ((in_x < 22 and in_y in (6, 7)) or (in_y < 22 and in_x in (6, 7))) and min(in_x, in_y) >= 6:
                    pixels[y][x] = (224, 62, 66)
                    continue
                # CRT vignette + realistic monochrome/cold-phosphor TV snow
                nx = (x - 127.5) / 127.5
                r2 = nx * nx + ny * ny
                vig = max(0.32, 1.0 - 0.34 * r2)
                # Coarse 2x1 CRT noise bursts + fine snow
                base = rng.randint(24, 138)
                if rng.random() < 0.08:
                    base = rng.randint(145, 210)
                val = int(max(10, min(230, base * scan * hum * vig)))
                # Subtle cold Horzine CCTV slate-grey tint so silhouettes of dark weapons pop cleanly!
                pixels[y][x] = (int(val * 0.94), int(val * 0.98), min(255, int(val * 1.04)))
        out = TEX_DIR / f'KFVRTVStatic{frame}.tga'
        write_tga_rgb(out, w, h, pixels)
    print('Wrote KFVRTVStatic0..3.tga')


if __name__ == '__main__':
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    generate_stars()
    generate_no_dlc_badge()
    generate_tv_static()
