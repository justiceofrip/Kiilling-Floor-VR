"""Author 17 bespoke ultra-lightweight (~100-270 tri, 0-bone StaticMesh!) 3D dropped
magazine models + 8 variant 256x256 24-bit TGA textures (blued steel, FDE tan, gold,
camo, neon electric blue, steampunk brass, Horzine medic, industrial fuel red) for
KFVRDroppedMag.

100% pure Python standard library (zero numpy/PIL dependency).

Verified live UE2 LWO2 conventions:
  - LightWave (ux, +uz, -uy) -> Unreal (ux, +uy, +uz) [det = +1]
  - Unflipped triangle winding (a, b, c) where (vb-va)x(vc-va) points outward
  - Standard bottom-left 24-bit uncompressed TGA (descriptor 0x00)
"""
import math
import pathlib
import random
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
MODELS = ROOT / 'unrealscript/KFVRGameplay/Models'
TEXTURES = ROOT / 'unrealscript/KFVRGameplay/Textures'


def clamp_byte(v):
    iv = int(round(v))
    return 0 if iv < 0 else (255 if iv > 255 else iv)


def build_noise_fields(size, seed=4242):
    """Precompute deterministic fine & smooth medium noise grids in pure Python."""
    rng = random.Random(seed)
    fine = [rng.gauss(0.0, 1.0) for _ in range(size * size)]
    ms = size // 4
    coarse = [rng.gauss(0.0, 1.0) for _ in range(ms * ms)]
    med = [0.0] * (size * size)
    for y in range(size):
        fy = y * 0.25
        y0 = int(fy) % ms
        y1 = (y0 + 1) % ms
        ty = fy - int(fy)
        row_off = y * size
        r0 = y0 * ms
        r1 = y1 * ms
        for x in range(size):
            fx = x * 0.25
            x0 = int(fx) % ms
            x1 = (x0 + 1) % ms
            tx = fx - int(fx)
            a = coarse[r0 + x0] * (1.0 - tx) + coarse[r0 + x1] * tx
            b = coarse[r1 + x0] * (1.0 - tx) + coarse[r1 + x1] * tx
            med[row_off + x] = a * (1.0 - ty) + b * ty
    return fine, med


# ---------------------------------------------------------------------------
# Shared 4-region 256x256 UV layout across all 8 variant magazine textures:
#   [0.00..0.50, 0.00..0.72] : Main magazine body (ribbed metal / polymer / camo / neon / gold)
#   [0.50..1.00, 0.00..0.72] : Floorplate / bumper / drum face (concentric rings / grip pad)
#   [0.00..0.50, 0.72..1.00] : Brass cartridge casing + copper FMJ nose (or nozzle/valve)
#   [0.50..1.00, 0.72..1.00] : Dark recessed feed lips / shadow accent
# ---------------------------------------------------------------------------
def write_variant_tga(path, variant, fine, med, size=256):
    # Palettes: (body_rgb, poly_rgb, accent_rgb)
    palettes = {
        'steel':    ((56.0, 60.0, 66.0), (44.0, 46.0, 49.0), (84.0, 90.0, 98.0)),
        'fde':      ((168.0, 142.0, 102.0), (118.0, 98.0, 70.0), (192.0, 168.0, 126.0)),
        'gold':     ((218.0, 174.0, 56.0), (146.0, 112.0, 34.0), (252.0, 224.0, 112.0)),
        'camo':     ((78.0, 86.0, 58.0), (54.0, 60.0, 44.0), (112.0, 104.0, 74.0)),
        'neon':     ((24.0, 28.0, 36.0), (20.0, 24.0, 32.0), (18.0, 236.0, 255.0)),
        'neon_red': ((28.0, 20.0, 22.0), (24.0, 18.0, 20.0), (252.0, 24.0, 32.0)),
        'brass':    ((166.0, 118.0, 54.0), (96.0, 66.0, 34.0), (208.0, 152.0, 76.0)),
        'medic':    ((44.0, 50.0, 58.0), (34.0, 40.0, 46.0), (56.0, 198.0, 216.0)),
        'red':      ((156.0, 36.0, 32.0), (52.0, 48.0, 46.0), (204.0, 66.0, 44.0)),
    }
    body_col, poly_col, accent_col = palettes[variant]
    bgr = bytearray(size * size * 3)
    inv = 1.0 / size

    for y in range(size):
        v = y * inv
        row_tga = (size - 1 - y) * size * 3  # bottom-left TGA origin
        row_idx = y * size
        sin_y = math.sin(y * 0.9)
        for x in range(size):
            u = x * inv
            f = fine[row_idx + x]
            m = med[row_idx + x]

            if u < 0.50 and v < 0.72:
                lu = u * 2.0
                lv = v / 0.72
                ribs = math.sin(lu * math.pi * 6.0) * 0.10
                brush = sin_y * 0.03 + 0.05 * m + 0.03 * f
                edge = lu if lu < 1.0 - lu else 1.0 - lu
                wear = math.exp(-edge * 18.0) * 0.28
                hole = 0.0
                for hv in (0.28, 0.44, 0.60, 0.76):
                    if math.hypot((lu - 0.50) * 2.2, (lv - hv) * 1.6) < 0.055:
                        hole = 1.0
                        break
                luma = max(0.32, min(1.48, 1.0 + ribs + brush + wear - 0.48 * hole))
                r = body_col[0] * luma
                g = body_col[1] * luma
                b = body_col[2] * luma

                if variant == 'gold':
                    # Bright brushed metallic specular sheen across curved gold faces
                    sheen = 0.85 + 0.36 * math.sin(lu * math.pi) + 0.14 * math.sin((lu + lv) * math.pi * 3.0)
                    r = body_col[0] * sheen + 28.0 * wear + 6.0 * f
                    g = body_col[1] * sheen + 22.0 * wear + 5.0 * f
                    b = body_col[2] * sheen + 10.0 * wear + 3.0 * f
                elif variant == 'camo':
                    # Multi-tone woodland / tactical camo blotches
                    w1 = math.sin(lu * 9.0 + lv * 4.5 + m * 2.2)
                    w2 = math.cos(lu * 5.5 - lv * 10.0 + m * 1.8)
                    if w1 > 0.32:
                        c = (42.0, 48.0, 34.0)      # dark forest green
                    elif w2 > 0.28:
                        c = (116.0, 102.0, 72.0)    # khaki / sand
                    elif w1 + w2 < -0.55:
                        c = (52.0, 44.0, 36.0)      # dark earth brown
                    else:
                        c = body_col                 # olive drab base
                    l2 = max(0.45, min(1.30, 1.0 + ribs * 0.7 + 0.04 * f - 0.42 * hole))
                    r, g, b = c[0] * l2, c[1] * l2, c[2] * l2
                elif variant in ('neon', 'neon_red'):
                    # Matte black carbon-weave + vivid glowing electric blue (SCAR/Kriss) or crimson red (AK47/KSG) neon strips!
                    weave = 0.07 * math.sin(x * 1.3) * math.sin(y * 1.3)
                    r = body_col[0] * (1.0 + weave + 0.04 * f)
                    g = body_col[1] * (1.0 + weave + 0.04 * f)
                    b = body_col[2] * (1.0 + weave + 0.04 * f)
                    # Crisp vertical edge rail + horizontal tech circuit bands + diagonal chevron
                    d_stripe = min(
                        abs(lu - 0.14), abs(lu - 0.86),
                        abs(lv - 0.20) * 1.15, abs(lv - 0.78) * 1.15,
                        abs((lu - 0.50) * 0.8 + (lv - 0.49) * 0.6) * 1.3
                    )
                    glow = math.exp(-d_stripe * 34.0)
                    core = 1.0 if d_stripe < 0.026 else 0.0
                    if glow > 0.04:
                        if variant == 'neon_red':
                            r = r * (1.0 - glow) + accent_col[0] * glow + 55.0 * core
                            g = g * (1.0 - glow) + accent_col[1] * glow + 18.0 * core
                            b = b * (1.0 - glow) + accent_col[2] * glow + 14.0 * core
                        else:
                            r = r * (1.0 - glow) + accent_col[0] * glow + 32.0 * core
                            g = g * (1.0 - glow) + accent_col[1] * glow + 42.0 * core
                            b = b * (1.0 - glow) + accent_col[2] * glow + 20.0 * core
                elif variant == 'brass':
                    # Riveted weathered steampunk bronze/brass plates + verdigris patina hints
                    patina = max(0.0, m - 0.7) * 0.35
                    rivet = 0.0
                    for rx in (0.12, 0.88):
                        for ry in (0.14, 0.38, 0.62, 0.86):
                            if math.hypot((lu - rx) * 2.0, (lv - ry) * 1.6) < 0.048:
                                rivet = 1.0
                    r = r * (1.0 - patina) + 74.0 * patina + 42.0 * rivet
                    g = g * (1.0 - patina) + 114.0 * patina + 32.0 * rivet
                    b = b * (1.0 - patina) + 96.0 * patina + 16.0 * rivet
                elif variant == 'medic':
                    # Horzine dark polymer + glowing cyan-teal medic status stripe + white trim
                    if 0.44 < lv < 0.56:
                        r, g, b = accent_col[0] * (0.95 + 0.05 * f), accent_col[1] * (0.95 + 0.05 * f), accent_col[2] * (0.95 + 0.05 * f)
                    elif 0.41 < lv <= 0.44 or 0.56 <= lv < 0.59:
                        r, g, b = 205.0, 214.0, 218.0
                elif variant == 'red':
                    # Industrial red fuel canister with crisp dark stencil warning band
                    if 0.42 < lv < 0.54:
                        r, g, b = 212.0 * (0.92 + 0.06 * f), 178.0 * (0.92 + 0.06 * f), 42.0
                    elif 0.40 < lv <= 0.42 or 0.54 <= lv < 0.56:
                        r, g, b = 26.0, 26.0, 28.0

            elif u >= 0.50 and v < 0.72:
                pu = (u - 0.50) * 2.0
                pv = v / 0.72
                rad = math.hypot(pu - 0.5, pv - 0.5)
                rings = math.sin(rad * 38.0) * 0.14 + math.exp(-abs(rad - 0.36) * 28.0) * 0.26
                luma = max(0.35, min(1.45, 1.0 + rings + 0.04 * f + 0.04 * m))
                r = poly_col[0] * luma
                g = poly_col[1] * luma
                b = poly_col[2] * luma
                if variant in ('neon', 'neon_red'):
                    ring_glow = math.exp(-abs(rad - 0.34) * 32.0) + math.exp(-abs(rad - 0.14) * 42.0) * 0.8
                    ring_glow = min(1.0, ring_glow)
                    r = r * (1.0 - ring_glow) + accent_col[0] * ring_glow
                    g = g * (1.0 - ring_glow) + accent_col[1] * ring_glow
                    b = b * (1.0 - ring_glow) + accent_col[2] * ring_glow
                elif variant == 'medic' and abs(rad - 0.34) < 0.045:
                    r, g, b = accent_col[0], accent_col[1], accent_col[2]
                elif variant == 'gold':
                    r = min(255.0, r * 1.15)
                    g = min(255.0, g * 1.12)

            elif u < 0.50 and v >= 0.72:
                bu = u * 2.0
                bv = (v - 0.72) / 0.28
                sheen = 0.82 + 0.34 * math.sin(bv * math.pi) + 0.04 * f
                if bu > 0.62:
                    r, g, b = 178.0 * sheen, 108.0 * sheen, 62.0 * sheen
                else:
                    r, g, b = 188.0 * sheen, 152.0 * sheen, 68.0 * sheen
            else:
                luma = 1.0 + 0.05 * f
                r, g, b = 22.0 * luma, 24.0 * luma, 26.0 * luma

            idx = row_tga + x * 3
            bgr[idx] = clamp_byte(b)
            bgr[idx + 1] = clamp_byte(g)
            bgr[idx + 2] = clamp_byte(r)

    header = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, size, size, 24, 0x00)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + bytes(bgr))


class MagMesh:
    def __init__(self):
        self.verts, self.uvs, self.tris = [], [], []

    def v(self, p, uv):
        i = len(self.verts)
        self.verts.append((float(p[0]), float(p[1]), float(p[2])))
        self.uvs.append((float(uv[0]), float(uv[1])))
        return i

    def quad(self, a, b, c, d):
        self.tris.append((a, b, c))
        self.tris.append((a, c, d))

    def loft_prism(self, rings, uv_rect, cap_bot=True, cap_top=True):
        u0, v0, u1, v1 = uv_rect
        nr = len(rings)
        nc = len(rings[0])
        grid = []
        for r in range(nr):
            vt = r / max(1, nr - 1)
            row = []
            for c in range(nc + 1):
                ut = c / nc
                row.append(self.v(rings[r][c % nc], (u0 + ut * (u1 - u0), v0 + (1.0 - vt) * (v1 - v0))))
            grid.append(row)
        for r in range(nr - 1):
            for c in range(nc):
                self.quad(grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c])
        if cap_bot:
            pts = rings[0]
            cx = sum(p[0] for p in pts) / nc
            cy = sum(p[1] for p in pts) / nc
            cz = sum(p[2] for p in pts) / nc
            ci = self.v((cx, cy, cz), ((u0 + u1) * 0.5, (v0 + v1) * 0.5))
            ri = [self.v(p, (u0 + (c / nc) * (u1 - u0), v1)) for c, p in enumerate(pts)]
            for c in range(nc):
                self.tris.append((ci, ri[(c + 1) % nc], ri[c]))
        if cap_top:
            pts = rings[-1]
            cx = sum(p[0] for p in pts) / nc
            cy = sum(p[1] for p in pts) / nc
            cz = sum(p[2] for p in pts) / nc
            ci = self.v((cx, cy, cz), ((u0 + u1) * 0.5, (v0 + v1) * 0.5))
            ri = [self.v(p, (u0 + (c / nc) * (u1 - u0), v0)) for c, p in enumerate(pts)]
            for c in range(nc):
                self.tris.append((ci, ri[c], ri[(c + 1) % nc]))

    def add_top_cartridge(self, cx, cy, cz, length_x, radius):
        uv = (0.04, 0.75, 0.46, 0.97)
        segs = 8
        xs = [(-0.5, 0.82), (-0.45, 1.0), (0.15, 1.0), (0.35, 0.65), (0.50, 0.16)]
        rings = []
        for xf, rf in xs:
            px = cx + xf * length_x
            ring = []
            for j in range(segs):
                a = 2.0 * math.pi * j / segs
                ring.append((px, cy + radius * rf * math.cos(a), cz + radius * rf * math.sin(a)))
            rings.append(ring)
        u0, v0, u1, v1 = uv
        grid = []
        for r, ring in enumerate(rings):
            ut = r / (len(rings) - 1)
            row = [self.v(ring[j % segs], (u0 + ut * (u1 - u0), v0 + (j / segs) * (v1 - v0))) for j in range(segs + 1)]
            grid.append(row)
        for r in range(len(rings) - 1):
            for j in range(segs):
                self.quad(grid[r][j], grid[r][j + 1], grid[r + 1][j + 1], grid[r + 1][j])

    def add_box(self, cx, cy, cz, hx, hy, hz, uv_rect, ch=0.14):
        rings = [
            chamfer_rect(cx, cy, cz - hz, hx, hy, min(ch, hx * 0.4, hy * 0.4)),
            chamfer_rect(cx, cy, cz + hz, hx, hy, min(ch, hx * 0.4, hy * 0.4)),
        ]
        self.loft_prism(rings, uv_rect, cap_bot=True, cap_top=True)


def chamfer_rect(cx, cy, cz, hx, hy, ch=0.25, pitch_rad=0.0):
    cp, sp = math.cos(pitch_rad), math.sin(pitch_rad)
    pts2 = [
        (hx, -hy + ch), (hx, hy - ch),
        (hx - ch, hy), (-hx + ch, hy),
        (-hx, hy - ch), (-hx, -hy + ch),
        (-hx + ch, -hy), (hx - ch, -hy),
    ]
    out = []
    for x, y in pts2:
        rx = x * cp
        rz = -x * sp
        out.append((cx + rx, cy + y, cz + rz))
    return out


STEEL = (0.03, 0.03, 0.47, 0.69)
POLY  = (0.53, 0.03, 0.97, 0.69)
BRASS = (0.04, 0.75, 0.46, 0.97)
DARK  = (0.55, 0.75, 0.95, 0.95)


# 1. STANAG 5.56 curved box mag (M4 / Camo M4 / M4203 / Bullpup)
def build_stanag_mag():
    m = MagMesh()
    rings = []
    for k in range(7):
        t = k / 6.0
        z = -9.0 + t * 18.0
        # Straight upper insertion neck (t > 0.65), gentle curve below!
        curve_x = max(0.0, (0.68 - t) / 0.68) ** 2 * 2.5 - 0.5
        pitch = -0.22 * max(0.0, (0.68 - t) / 0.68)
        rings.append(chamfer_rect(curve_x, 0.0, z, 3.15, 1.18, 0.24, pitch))
    m.loft_prism(rings, STEEL)
    fp = [
        chamfer_rect(2.15, 0.0, -9.75, 3.55, 1.42, 0.26, -0.22),
        chamfer_rect(1.98, 0.0, -8.85, 3.55, 1.42, 0.26, -0.22),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(-0.5, 0.0, 9.20, 5.0, 0.42)
    return m


# 2. AK-47 deeply curved 7.62x39 banana magazine (AK47 / Gold AK47 / Neon AK47)
def build_ak_mag():
    m = MagMesh()
    rings = []
    for k in range(9):
        t = k / 8.0
        ang = (1.0 - t) * 0.66  # sweeping banana arc
        rad = 26.5
        x = rad * (1.0 - math.cos(ang)) - 1.6
        z = -10.4 + rad * math.sin(ang) * 1.24
        # Normalize z roughly -10.4..+10.2
        z = -10.5 + t * 20.8
        x = ((1.0 - t) ** 1.75) * 6.4 - 1.8
        pitch = -0.58 * (1.0 - t)
        rings.append(chamfer_rect(x, 0.0, z, 3.25, 1.32, 0.28, pitch))
    m.loft_prism(rings, STEEL)
    # Chunky slanted AK floorplate + rear spine rib + front locking lug
    fp = [
        chamfer_rect(4.95, 0.0, -11.35, 3.65, 1.52, 0.30, -0.58),
        chamfer_rect(4.50, 0.0, -10.35, 3.65, 1.52, 0.30, -0.58),
    ]
    m.loft_prism(fp, POLY)
    m.add_box(1.55, 0.0, 8.6, 0.55, 0.72, 0.65, POLY, 0.12)
    m.add_top_cartridge(-1.8, 0.0, 10.52, 5.2, 0.48)
    return m


# 3. MKb42(H) long slender curved 7.92 Kurz magazine
def build_mkb42_mag():
    m = MagMesh()
    rings = []
    for k in range(9):
        t = k / 8.0
        z = -11.8 + t * 23.6
        x = ((1.0 - t) ** 1.85) * 5.2 - 1.4
        pitch = -0.44 * (1.0 - t)
        # Distinct narrower, taller Sturmgewehr profile with crisp side waist
        hy = 1.12 if (0.15 < t < 0.82) else 1.22
        rings.append(chamfer_rect(x, 0.0, z, 2.85, hy, 0.24, pitch))
    m.loft_prism(rings, STEEL)
    fp = [
        chamfer_rect(4.05, 0.0, -12.45, 3.20, 1.35, 0.26, -0.44),
        chamfer_rect(3.75, 0.0, -11.65, 3.20, 1.35, 0.26, -0.44),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(-1.4, 0.0, 12.02, 4.7, 0.44)
    return m


# 4. SCAR-H / Neon SCAR straight heavy 7.62 NATO waffle box magazine with rubber bumper
def build_scar_mag():
    m = MagMesh()
    rings = []
    for k in range(6):
        t = k / 5.0
        z = -7.6 + t * 15.2
        x = (1.0 - t) * 0.5 - 0.25
        # Slight waffle step bands along height
        bulge = 0.12 if (k % 2 == 1) else 0.0
        rings.append(chamfer_rect(x, 0.0, z, 3.85 + bulge, 1.42 + bulge * 0.6, 0.24, -0.04))
    m.loft_prism(rings, STEEL)
    # Chunky SCAR polymer ranger bumper pad
    fp = [
        chamfer_rect(0.32, 0.0, -8.85, 4.25, 1.72, 0.34, -0.04),
        chamfer_rect(0.28, 0.0, -7.45, 4.25, 1.72, 0.34, -0.04),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(-0.25, 0.0, 7.82, 6.2, 0.52)
    return m


# 5. FN FAL ACOG straight flat-sided 20-rd metric steel 7.62 box mag (distinct from M4!)
def build_fal_mag():
    m = MagMesh()
    rings = [
        chamfer_rect(0.4, 0.0, -8.2, 3.75, 1.34, 0.18, -0.10),
        chamfer_rect(0.2, 0.0, -2.5, 3.75, 1.34, 0.18, -0.05),
        chamfer_rect(0.0, 0.0,  3.5, 3.70, 1.32, 0.18,  0.00),
        chamfer_rect(0.0, 0.0,  8.2, 3.65, 1.30, 0.18,  0.00),
    ]
    m.loft_prism(rings, STEEL)
    # Angled stamped FAL steel floorplate + metric front beak
    fp = [
        chamfer_rect(0.48, 0.0, -8.85, 4.05, 1.50, 0.20, -0.12),
        chamfer_rect(0.40, 0.0, -8.05, 4.05, 1.50, 0.20, -0.12),
    ]
    m.loft_prism(fp, POLY)
    m.add_box(3.85, 0.0, 6.4, 0.42, 0.52, 0.55, STEEL, 0.08)
    m.add_top_cartridge(0.0, 0.0, 8.42, 6.2, 0.52)
    return m


# 6. M14 EBR / Longmusket chunky straight steel 20-rd 7.62 box magazine
def build_m14_mag():
    m = MagMesh()
    rings = [
        chamfer_rect(0.0, 0.0, -7.8, 3.90, 1.44, 0.20, 0.0),
        chamfer_rect(0.0, 0.0,  0.0, 3.90, 1.44, 0.20, 0.0),
        chamfer_rect(0.0, 0.0,  7.8, 3.82, 1.40, 0.20, 0.0),
    ]
    m.loft_prism(rings, STEEL)
    fp = [
        chamfer_rect(0.0, 0.0, -8.40, 4.18, 1.62, 0.22, 0.0),
        chamfer_rect(0.0, 0.0, -7.65, 4.18, 1.62, 0.22, 0.0),
    ]
    m.loft_prism(fp, POLY)
    # Rear locking lug distinctive to M14 rock-in magazine
    m.add_box(-4.05, 0.0, 5.2, 0.45, 0.65, 0.85, POLY, 0.08)
    m.add_top_cartridge(0.0, 0.0, 8.05, 6.4, 0.54)
    return m


# 7. Rising Storm M1A1 Thompson thick straight .45 ACP box stick mag with rear guide rib
def build_thompson_stick_mag():
    m = MagMesh()
    body = [
        chamfer_rect(0.0, 0.0, -10.5, 2.05, 1.28, 0.16),
        chamfer_rect(0.0, 0.0,   0.0, 2.05, 1.28, 0.16),
        chamfer_rect(0.0, 0.0,  10.5, 2.00, 1.24, 0.16),
    ]
    m.loft_prism(body, STEEL)
    # Iconic Thompson rear vertical sliding guide rail
    m.add_box(-2.22, 0.0, 0.2, 0.36, 0.44, 9.8, POLY, 0.08)
    fp = [
        chamfer_rect(0.0, 0.0, -11.05, 2.28, 1.42, 0.18),
        chamfer_rect(0.0, 0.0, -10.35, 2.28, 1.42, 0.18),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(0.0, 0.0, 10.72, 3.1, 0.52)
    return m


# Helper for circular drums (Thompson Type-L flat drum vs AA-12 chunky shotgun drum)
def build_drum_common(radius, half_thick, tower_hx, tower_hy, tower_h, add_wind_key=False, add_ribs=False):
    m = MagMesh()
    segs = 20
    xs = [(-half_thick, 0.88), (-half_thick * 0.84, 1.0), (half_thick * 0.84, 1.0), (half_thick, 0.88)]
    rings = []
    for xv, rf in xs:
        ring = []
        for j in range(segs):
            a = 2.0 * math.pi * j / segs
            ring.append((xv, radius * rf * math.cos(a), radius * rf * math.sin(a) - 1.0))
        rings.append(ring)
    u0, v0, u1, v1 = STEEL
    grid = []
    for r, ring in enumerate(rings):
        vt = r / (len(rings) - 1)
        grid.append([m.v(ring[j % segs], (u0 + (j / segs) * (u1 - u0), v0 + vt * (v1 - v0))) for j in range(segs + 1)])
    for r in range(len(rings) - 1):
        for j in range(segs):
            m.quad(grid[r][j], grid[r][j + 1], grid[r + 1][j + 1], grid[r + 1][j])

    pu0, pv0, pu1, pv1 = POLY
    pcu, pcv = (pu0 + pu1) * 0.5, (pv0 + pv1) * 0.5
    pru, prv = (pu1 - pu0) * 0.46, (pv1 - pv0) * 0.46
    for x_cap, is_front in ((-half_thick, False), (half_thick, True)):
        bulge = 0.25 if is_front else -0.25
        ci = m.v((x_cap + bulge, 0.0, -1.0), (pcu, pcv))
        ri = []
        for j in range(segs):
            a = 2.0 * math.pi * j / segs
            ca, sa = math.cos(a), math.sin(a)
            ri.append(m.v((x_cap, radius * 0.88 * ca, radius * 0.88 * sa - 1.0), (pcu + pru * ca, pcv + prv * sa)))
        for j in range(segs):
            jn = (j + 1) % segs
            if is_front:
                m.tris.append((ci, ri[j], ri[jn]))
            else:
                m.tris.append((ci, ri[jn], ri[j]))

    if add_wind_key:
        # Iconic Thompson Type-L central winding key bar across front face
        m.add_box(half_thick + 0.35, 0.0, -1.0, 0.30, 2.35, 0.52, BRASS, 0.08)
    if add_ribs:
        # AA-12 heavy exterior radial reinforcement spine ribs
        m.add_box(0.0,  radius * 0.96, -1.0, half_thick * 0.92, 0.45, 0.72, POLY, 0.10)
        m.add_box(0.0, -radius * 0.96, -1.0, half_thick * 0.92, 0.45, 0.72, POLY, 0.10)
        m.add_box(0.0, 0.0, -1.0 - radius * 0.96, half_thick * 0.92, 0.72, 0.45, POLY, 0.10)

    tower = [
        chamfer_rect(0.0, 0.0, radius - 2.0, tower_hx, tower_hy, 0.22),
        chamfer_rect(0.0, 0.0, radius - 2.0 + tower_h, tower_hx * 0.94, tower_hy * 0.94, 0.22),
    ]
    m.loft_prism(tower, STEEL, cap_bot=False, cap_top=True)
    m.add_top_cartridge(0.0, 0.0, radius - 2.0 + tower_h + 0.25, tower_hx * 1.55, min(0.68, tower_hy * 0.38))
    return m


# 8. Thompson Drum / Dr. T's Lead Delivery System (thin wide Type-L 50-rd drum + winding key!)
def build_thompson_drum_mag():
    return build_drum_common(radius=7.4, half_thick=1.85, tower_hx=1.65, tower_hy=1.18, tower_h=2.8, add_wind_key=True)


# 9. AA-12 / Gold AA-12 chunky 12-gauge combat shotgun drum
def build_aa12_drum_mag():
    return build_drum_common(radius=7.6, half_thick=3.45, tower_hx=3.10, tower_hy=1.65, tower_h=3.6, add_ribs=True)


# 10. HSG-1 (KSG) / Neon KSG futuristic chunky Horzine trapezoidal shotgun box magazine
def build_ksg_mag():
    m = MagMesh()
    rings = [
        chamfer_rect( 1.2, 0.0, -7.2, 4.40, 2.25, 0.48, -0.18),
        chamfer_rect( 0.6, 0.0, -2.0, 4.55, 2.35, 0.48, -0.14),
        chamfer_rect( 0.0, 0.0,  3.5, 4.30, 2.18, 0.42, -0.06),
        chamfer_rect(-0.3, 0.0,  7.4, 3.85, 1.92, 0.36,  0.00),
    ]
    m.loft_prism(rings, STEEL)
    fp = [
        chamfer_rect(1.38, 0.0, -8.35, 4.75, 2.52, 0.52, -0.18),
        chamfer_rect(1.22, 0.0, -7.05, 4.75, 2.52, 0.52, -0.18),
    ]
    m.loft_prism(fp, POLY)
    # Twin side-by-side 12ga shotgun shells visible at feed top!
    m.add_top_cartridge(-0.3, -0.78, 7.68, 5.8, 0.62)
    m.add_top_cartridge(-0.3,  0.78, 7.68, 5.8, 0.62)
    return m


# 11. MP5M / Camo MP5M iconic narrow curved 9mm banana stick magazine
def build_mp5_mag():
    m = MagMesh()
    rings = []
    for k in range(8):
        t = k / 7.0
        z = -10.2 + t * 20.4
        x = ((1.0 - t) ** 1.8) * 4.4 - 1.1
        pitch = -0.36 * (1.0 - t)
        rings.append(chamfer_rect(x, 0.0, z, 1.72, 1.02, 0.22, pitch))
    m.loft_prism(rings, STEEL)
    fp = [
        chamfer_rect(3.48, 0.0, -10.85, 1.98, 1.22, 0.24, -0.36),
        chamfer_rect(3.25, 0.0, -10.05, 1.98, 1.22, 0.24, -0.36),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(-1.1, 0.0, 10.42, 2.7, 0.36)
    return m


# 12. Straight slender SMG stick mag (Kriss / Neon Kriss / MP7M / MAC-10)
def build_smg_stick_mag():
    m = MagMesh()
    body = [
        chamfer_rect(-0.8, 0.0, -10.2, 1.68, 0.96, 0.22, 0.08),
        chamfer_rect( 0.0, 0.0,   0.0, 1.68, 0.96, 0.22, 0.08),
        chamfer_rect( 0.8, 0.0,  10.2, 1.62, 0.92, 0.22, 0.08),
    ]
    m.loft_prism(body, STEEL)
    fp = [
        chamfer_rect(-0.88, 0.0, -11.15, 2.08, 1.24, 0.26, 0.08),
        chamfer_rect(-0.78, 0.0, -10.00, 2.08, 1.24, 0.26, 0.08),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(0.8, 0.0, 10.42, 2.7, 0.38)
    return m


# 13. M7A3M Horzine futuristic angled polymer rifle magazine
def build_m7a3_mag():
    m = MagMesh()
    rings = [
        chamfer_rect( 1.9, 0.0, -8.4, 3.45, 1.48, 0.34, -0.22),
        chamfer_rect( 0.9, 0.0, -2.8, 3.55, 1.54, 0.34, -0.16),
        chamfer_rect( 0.1, 0.0,  2.8, 3.42, 1.46, 0.30, -0.08),
        chamfer_rect(-0.3, 0.0,  8.4, 3.22, 1.36, 0.26,  0.00),
    ]
    m.loft_prism(rings, STEEL)
    # Chunky ergonomic Horzine futuristic bumper
    fp = [
        chamfer_rect(2.15, 0.0, -9.60, 4.05, 1.82, 0.38, -0.22),
        chamfer_rect(1.90, 0.0, -8.25, 3.85, 1.72, 0.38, -0.22),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(-0.3, 0.0, 8.62, 5.2, 0.46)
    return m


# 14. Standard angled double-stack handgun mag (9mm / Dual 9mm / MK23 / Dual MK23)
def build_pistol_mag():
    m = MagMesh()
    body = [
        chamfer_rect(-1.2, 0.0, -5.6, 1.62, 0.94, 0.24),
        chamfer_rect( 0.0, 0.0,  0.0, 1.62, 0.94, 0.24),
        chamfer_rect( 1.2, 0.0,  5.6, 1.52, 0.88, 0.24),
    ]
    m.loft_prism(body, STEEL)
    fp = [
        chamfer_rect(-1.28, 0.0, -6.45, 2.08, 1.18, 0.26),
        chamfer_rect(-1.18, 0.0, -5.45, 2.08, 1.18, 0.26),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(1.2, 0.0, 5.82, 2.5, 0.36)
    return m


# 15. Desert Eagle .50 AE heavy wide handgun magazine (Deagle / Dual / Gold Deagle)
def build_deagle_mag():
    m = MagMesh()
    body = [
        chamfer_rect(-1.55, 0.0, -6.8, 2.28, 1.12, 0.26),
        chamfer_rect( 0.00, 0.0,  0.0, 2.28, 1.12, 0.26),
        chamfer_rect( 1.55, 0.0,  6.8, 2.15, 1.05, 0.26),
    ]
    m.loft_prism(body, STEEL)
    # Chunky flared .50 AE steel/rubber baseplate
    fp = [
        chamfer_rect(-1.68, 0.0, -7.85, 2.85, 1.42, 0.30),
        chamfer_rect(-1.52, 0.0, -6.65, 2.75, 1.38, 0.30),
    ]
    m.loft_prism(fp, POLY)
    m.add_top_cartridge(1.55, 0.0, 7.05, 3.6, 0.56)
    return m


# 16. Pressurized fuel/bile canister (Flamethrower / Gold FT / Blower Thrower)
def build_canister_mag():
    m = MagMesh()
    segs = 16
    profile = [
        (-10.5, 3.2), (-9.6, 4.2), (6.4, 4.2), (8.2, 3.1), (9.2, 1.45),
    ]
    rings = []
    for z, rad in profile:
        rings.append([(rad * math.cos(2.0 * math.pi * j / segs), rad * math.sin(2.0 * math.pi * j / segs), z) for j in range(segs)])
    m.loft_prism(rings, STEEL, cap_bot=True, cap_top=True)
    # Brass valve collar & top stem
    neck = []
    for z, rad in ((9.0, 1.45), (10.6, 1.45), (10.8, 0.92), (12.2, 0.92)):
        neck.append([(rad * math.cos(2.0 * math.pi * j / segs), rad * math.sin(2.0 * math.pi * j / segs), z) for j in range(segs)])
    m.loft_prism(neck, BRASS, cap_bot=False, cap_top=True)
    # Bottom dark protective boot ring
    boot = []
    for z, rad in ((-11.1, 4.0), (-9.2, 4.35)):
        boot.append([(rad * math.cos(2.0 * math.pi * j / segs), rad * math.sin(2.0 * math.pi * j / segs), z) for j in range(segs)])
    m.loft_prism(boot, POLY, cap_bot=True, cap_top=False)
    return m


# 17. Vlad-9000 NailGun chunky ribbed industrial nail-cartridge pack
def build_nailbox_mag():
    m = MagMesh()
    rings = [
        chamfer_rect(0.0, 0.0, -5.8, 4.2, 2.5, 0.42),
        chamfer_rect(0.0, 0.0,  0.0, 4.4, 2.6, 0.42),
        chamfer_rect(0.0, 0.0,  5.8, 4.1, 2.4, 0.42),
    ]
    m.loft_prism(rings, STEEL)
    fp = [
        chamfer_rect(0.0, 0.0, -6.6, 4.6, 2.8, 0.45),
        chamfer_rect(0.0, 0.0, -5.6, 4.6, 2.8, 0.45),
    ]
    m.loft_prism(fp, POLY)
    # Brass nail-feed collar block on top
    m.add_box(0.0, 0.0, 6.5, 2.6, 1.35, 0.75, BRASS, 0.16)
    return m


def export_lwo2(mb, path, name_str):
    def be(fmt, *vals):
        return struct.pack('>' + fmt, *vals)
    def name_z(s):
        d = s.encode('ascii') + b'\0'
        return d + b'\0' * (len(d) % 2)
    def chunk(tag, data):
        return tag.encode('ascii') + be('I', len(data)) + data + b'\0' * (len(data) % 2)
    def sub(tag, data):
        return tag.encode('ascii') + be('H', len(data)) + data + b'\0' * (len(data) % 2)
    def vx(i):
        return be('H', i)

    pnts = b''.join(be('fff', ux, uz, -uy) for (ux, uy, uz) in mb.verts)
    vmap_rows = b''.join(vx(i) + be('ff', u, 1.0 - v) for i, (u, v) in enumerate(mb.uvs))
    pols = b'FACE' + b''.join(be('H', 3) + vx(a) + vx(b) + vx(c) for (a, b, c) in mb.tris)
    ptag = b'SURF' + b''.join(vx(i) + be('H', 0) for i in range(len(mb.tris)))

    image = sub('IMAP', name_z('1') + sub('CHAN', b'COLR')) + sub('PROJ', be('H', 5)) + sub('VMAP', name_z('UVTexture'))
    surface = (
        name_z('MagMat') + name_z('') +
        sub('COLR', be('fffH', 1.0, 1.0, 1.0, 0)) +
        sub('SMAN', be('f', math.radians(40.0))) +
        sub('BLOK', image)
    )
    body = (
        b'LWO2' +
        chunk('TAGS', name_z('MagMat')) +
        chunk('LAYR', be('HHfff', 0, 0, 0.0, 0.0, 0.0) + name_z(name_str)) +
        chunk('PNTS', pnts) +
        chunk('VMAP', b'TXUV' + be('H', 2) + name_z('UVTexture') + vmap_rows) +
        chunk('POLS', pols) +
        chunk('PTAG', ptag) +
        chunk('SURF', surface)
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(chunk('FORM', body))


def write_flame_nade_tga(path, fine, med, size=256):
    """Incendiary Firebug grenade skin: crimson/charcoal canister with bright orange-yellow thermal bands."""
    bgr = bytearray(size * size * 3)
    inv = 1.0 / size
    for y in range(size):
        v = y * inv
        row_tga = (size - 1 - y) * size * 3
        row_idx = y * size
        for x in range(size):
            u = x * inv
            f = fine[row_idx + x]
            m = med[row_idx + x]
            luma = max(0.45, min(1.35, 1.0 + 0.06 * m + 0.04 * f))
            # Crisp crimson incendiary canister body + fiery orange warning bands + charred steel spoon/cap
            if (0.18 < v < 0.28) or (0.64 < v < 0.74):
                # Bright flame-orange thermal hazard band with diagonal caution stripes
                diag = ((u * 10.0 + v * 6.0) % 1.0)
                if diag < 0.28:
                    r, g, b = 34.0 * luma, 22.0 * luma, 18.0 * luma
                else:
                    r, g, b = 248.0 * luma, 118.0 * luma, 22.0 * luma
            elif (0.28 <= v <= 0.64):
                # Deep incendiary crimson-red painted hull with subtle ribbed texture
                rib = 0.08 * math.sin(u * math.pi * 16.0)
                r = 188.0 * (luma + rib)
                g = 34.0 * (luma + rib)
                b = 20.0 * (luma + rib)
            else:
                # Scorched gunmetal fuse / top cap / spoon
                r, g, b = 62.0 * luma, 56.0 * luma, 54.0 * luma
            idx = row_tga + x * 3
            bgr[idx] = clamp_byte(b)
            bgr[idx + 1] = clamp_byte(g)
            bgr[idx + 2] = clamp_byte(r)
    header = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, size, size, 24, 0x00)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + bytes(bgr))


def main():
    fine, med = build_noise_fields(256, seed=4242)
    tex_variants = [
        ('KFVRDroppedMagTex.tga',     'steel'),
        ('KFVRDroppedMagFDE.tga',     'fde'),
        ('KFVRDroppedMagGold.tga',    'gold'),
        ('KFVRDroppedMagCamo.tga',    'camo'),
        ('KFVRDroppedMagNeon.tga',    'neon'),
        ('KFVRDroppedMagNeonRed.tga', 'neon_red'),
        ('KFVRDroppedMagBrass.tga',   'brass'),
        ('KFVRDroppedMagMedic.tga',   'medic'),
        ('KFVRDroppedMagRed.tga',     'red'),
    ]
    for fname, variant in tex_variants:
        out = TEXTURES / fname
        write_variant_tga(out, variant, fine, med, 256)
        print(f'Wrote {out.name}: 256x256 24-bit TGA ({out.stat().st_size} bytes)')
    flame_out = TEXTURES / 'KFVRFlameNadeTex.tga'
    write_flame_nade_tga(flame_out, fine, med, 256)
    print(f'Wrote {flame_out.name}: 256x256 24-bit TGA ({flame_out.stat().st_size} bytes)')

    specs = [
        # Backward-compatible core archetype names + 13 bespoke weapon-family models!
        ('KFVRMagRifle',         build_stanag_mag()),
        ('KFVRMagAK',            build_ak_mag()),
        ('KFVRMagMKb42',         build_mkb42_mag()),
        ('KFVRMagSCAR',          build_scar_mag()),
        ('KFVRMagFAL',           build_fal_mag()),
        ('KFVRMagM14',           build_m14_mag()),
        ('KFVRMagThompsonStick', build_thompson_stick_mag()),
        ('KFVRMagThompsonDrum',  build_thompson_drum_mag()),
        ('KFVRMagDrum',          build_aa12_drum_mag()),
        ('KFVRMagKSG',           build_ksg_mag()),
        ('KFVRMagMP5',           build_mp5_mag()),
        ('KFVRMagSMG',           build_smg_stick_mag()),
        ('KFVRMagM7A3',          build_m7a3_mag()),
        ('KFVRMagPistol',        build_pistol_mag()),
        ('KFVRMagDeagle',        build_deagle_mag()),
        ('KFVRMagCanister',      build_canister_mag()),
        ('KFVRMagNailBox',       build_nailbox_mag()),
    ]
    for name_str, mb in specs:
        out = MODELS / f'{name_str}.lwo'
        export_lwo2(mb, out, name_str)
        print(f'Wrote {out.name}: {len(mb.verts)} verts, {len(mb.tris)} tris, {out.stat().st_size} bytes')


if __name__ == '__main__':
    main()
