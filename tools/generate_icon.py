"""Generate a crisp, multi-resolution horror-style KFVR Windows icon (assets/kfvr.ico)
in 100% pure Python stdlib (zero PIL/numpy dependency).

Renders at 512x512 with a charred Horzine biohazard plaque, sharp chiseled gothic
horror polygons ('KF' in distressed weathered bone-white over 'VR' in blood-crimson),
organic tapered blood drips, razor claw-slash accents, and crisp dark bevels.
Packs 256, 128, 64, 48, 32, 24, and 16 px PNG-in-ICO frames.
"""
import math
import pathlib
import random
import struct
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
ICO_OUT = ROOT / 'assets/kfvr.ico'


def clamp(v, lo=0.0, hi=255.0):
    return lo if v < lo else (hi if v > hi else v)


def write_png_bytes(w, h, rgba):
    def chunk(tag, data):
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = bytearray()
    stride = w * 4
    for y in range(h):
        raw.append(0)
        raw.extend(rgba[y * stride : (y + 1) * stride])
    ihdr = struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')


def dist_seg(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    l2 = vx * vx + vy * vy
    t = 0.0 if l2 < 1e-9 else max(0.0, min(1.0, (wx * vx + wy * vy) / l2))
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy)), t


def sdf_poly(px, py, pts):
    """Exact signed distance to a closed 2D polygon (negative inside, positive outside)."""
    n = len(pts)
    d2 = 1e9
    inside = False
    for i in range(n):
        ax, ay = pts[i]
        bx, by = pts[(i + 1) % n]
        vx, vy = bx - ax, by - ay
        wx, wy = px - ax, py - ay
        l2 = vx * vx + vy * vy
        t = 0.0 if l2 < 1e-12 else max(0.0, min(1.0, (wx * vx + wy * vy) / l2))
        dx, dy = px - (ax + t * vx), py - (ay + t * vy)
        c2 = dx * dx + dy * dy
        if c2 < d2:
            d2 = c2
        if ((ay > py) != (by > py)) and (px < (bx - ax) * (py - ay) / (by - ay + 1e-12) + ax):
            inside = not inside
    d = math.sqrt(d2)
    return -d if inside else d


def build_base_rgba(N=512):
    rgba = bytearray(N * N * 4)
    rng = random.Random(6667)

    # Smooth low-freq & sharp high-freq distress noise
    G = 64
    gnoise = [rng.uniform(-1.0, 1.0) for _ in range(G * G)]
    def sample_noise(u, v):
        fx = (u * G) % G
        fy = (v * G) % G
        x0, y0 = int(fx), int(fy)
        x1, y1 = (x0 + 1) % G, (y0 + 1) % G
        tx, ty = fx - x0, fy - y0
        a = gnoise[y0 * G + x0] * (1.0 - tx) + gnoise[y0 * G + x1] * tx
        b = gnoise[y1 * G + x0] * (1.0 - tx) + gnoise[y1 * G + x1] * tx
        return a * (1.0 - ty) + b * ty

    # Sharp razor-edged horror gothic polygons for K, F (top row) and V, R (bottom row)!
    # Top row Y: 0.11 .. 0.46  |  Bottom row Y: 0.53 .. 0.89
    k_polys = [
        # K vertical blade with sharp angled top/bottom serifs
        [(0.125, 0.115), (0.235, 0.115), (0.220, 0.145), (0.220, 0.435), (0.240, 0.460), (0.125, 0.460), (0.142, 0.435), (0.142, 0.145)],
        # K upper diagonal slash
        [(0.380, 0.115), (0.482, 0.115), (0.258, 0.305), (0.205, 0.275)],
        # K lower razor kick
        [(0.232, 0.268), (0.300, 0.248), (0.488, 0.460), (0.385, 0.460)],
    ]
    f_polys = [
        # F vertical blade
        [(0.535, 0.115), (0.642, 0.115), (0.628, 0.145), (0.628, 0.435), (0.648, 0.460), (0.535, 0.460), (0.550, 0.435), (0.550, 0.145)],
        # F sharp top crossbar with downward horror fang!
        [(0.548, 0.115), (0.875, 0.115), (0.842, 0.205), (0.818, 0.178), (0.618, 0.178)],
        # F jagged middle crossbar
        [(0.555, 0.265), (0.805, 0.260), (0.778, 0.322), (0.555, 0.322)],
    ]
    v_polys = [
        # V razor twin blades meeting at dagger point
        [(0.125, 0.532), (0.222, 0.532), (0.322, 0.800), (0.308, 0.892), (0.278, 0.892)],
        [(0.398, 0.532), (0.492, 0.532), (0.338, 0.892), (0.285, 0.892), (0.300, 0.800)],
    ]
    r_polys = [
        # R heavy stem
        [(0.535, 0.532), (0.635, 0.532), (0.625, 0.558), (0.625, 0.865), (0.645, 0.890), (0.535, 0.890), (0.550, 0.865), (0.550, 0.558)],
        # R angular top bar
        [(0.550, 0.532), (0.815, 0.532), (0.868, 0.588), (0.868, 0.675), (0.812, 0.728), (0.555, 0.728), (0.555, 0.668), (0.768, 0.668), (0.790, 0.646), (0.790, 0.614), (0.768, 0.592), (0.550, 0.592)],
        # R aggressive diagonal fang leg
        [(0.680, 0.708), (0.768, 0.702), (0.880, 0.890), (0.778, 0.890)],
    ]

    kf_polys = k_polys + f_polys
    vr_polys = v_polys + r_polys

    # Tapered organic blood drips (wide shoulder melting from letter bottom -> thin neck -> teardrop tip)
    drips = [
        (0.180, 0.448, 0.515, 0.015),
        (0.438, 0.452, 0.508, 0.012),
        (0.588, 0.448, 0.520, 0.014),
        (0.842, 0.188, 0.258, 0.011),
        (0.308, 0.875, 0.942, 0.013),
        (0.832, 0.878, 0.945, 0.014),
        (0.275, 0.045, 0.112, 0.011),
        (0.720, 0.045, 0.098, 0.010),
    ]

    def sdf_drip(u, v):
        best = 9.0
        for dx, y0, y1, r_max in drips:
            if y0 - 0.02 <= v <= y1 + 0.03 and abs(u - dx) < 0.045:
                t = clamp((v - y0) / max(1e-4, y1 - y0), 0.0, 1.0)
                # Taper wide at base, pinch slim in middle, bulge into teardrop at bottom!
                rad = r_max * (0.85 * ((1.0 - t) ** 2.2) + 0.36 + 0.62 * (t ** 3.5))
                if v < y0:
                    d = math.hypot(u - dx, v - y0) - rad
                elif v > y1:
                    d = math.hypot(u - dx, v - y1) - r_max * 0.95
                else:
                    d = abs(u - dx) - rad
                if d < best:
                    best = d
        return best

    # Subtle splatter drops on dark metal plate
    splatters = []
    for _ in range(32):
        ang = rng.uniform(0, 2.0 * math.pi)
        dist = rng.uniform(0.16, 0.44)
        splatters.append((0.5 + math.cos(ang) * dist, 0.5 + math.sin(ang) * dist, rng.uniform(0.005, 0.018)))

    # Biohazard trefoil watermark
    bio_lobes = []
    for k in range(3):
        a = -math.pi * 0.5 + k * (2.0 * math.pi / 3.0)
        bio_lobes.append((0.5 + math.cos(a) * 0.165, 0.5 + math.sin(a) * 0.165, 0.155,
                          0.5 + math.cos(a) * 0.218, 0.5 + math.sin(a) * 0.218, 0.108))

    # Crisp diagonal horror scratch cuts
    scratches = [
        (0.07, 0.495, 0.93, 0.488, 0.006),
        (0.12, 0.506, 0.88, 0.499, 0.003),
    ]

    invN = 1.0 / N
    for py in range(N):
        v = (py + 0.5) * invN
        row_off = py * N * 4
        for px in range(N):
            u = (px + 0.5) * invN

            # Rounded dark metallic badge SDF
            qx = abs(u - 0.5) - 0.345
            qy = abs(v - 0.5) - 0.345
            sdf_box = math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - 0.130
            if sdf_box > 0.006:
                continue
            alpha_plaque = clamp((0.004 - sdf_box) / 0.007, 0.0, 1.0)

            n1 = sample_noise(u * 1.5, v * 1.5)
            n2 = sample_noise(u * 5.2 + 0.4, v * 5.2 + 0.2)
            n3 = sample_noise(u * 11.0, v * 11.0)
            grime = 0.50 * n1 + 0.35 * n2 + 0.15 * n3

            # Deep obsidian-blood metallic plate with subtle brushed sheen
            rad_c = math.hypot(u - 0.5, v - 0.5)
            r = 18.0 + max(0.0, 1.0 - rad_c * 1.45) * 46.0 + grime * 9.0
            g = 9.0 + max(0.0, 1.0 - rad_c * 1.8) * 7.0 + grime * 4.0
            b = 11.0 + max(0.0, 1.0 - rad_c * 1.8) * 9.0 + grime * 5.0

            # Subtle dark biohazard watermark
            in_bio = False
            for lx, ly, lr, hx, hy, hr in bio_lobes:
                if math.hypot(u - lx, v - ly) < lr and math.hypot(u - hx, v - hy) > hr:
                    in_bio = True
                    break
            if in_bio and rad_c > 0.060:
                r += 42.0; g += 4.0; b += 5.0

            # Subtle blood splatters
            for sx, sy, sr in splatters:
                dd = math.hypot(u - sx, v - sy)
                if dd < sr:
                    sa = clamp((sr - dd) / (sr * 0.35), 0.0, 0.55)
                    r = r * (1.0 - sa) + 128.0 * sa
                    g = g * (1.0 - sa) + 9.0 * sa
                    b = b * (1.0 - sa) + 12.0 * sa

            # Horizontal razor crimson divider between KF and VR
            for ax, ay, bx, by, sr in scratches:
                d, t = dist_seg(u, v, ax, ay, bx, by)
                w_loc = sr * math.sin(t * math.pi)
                if d < w_loc + 0.004:
                    sa = clamp((w_loc + 0.002 - d) / 0.005, 0.0, 1.0)
                    r = r * (1.0 - sa) + 185.0 * sa
                    g = g * (1.0 - sa) + 18.0 * sa
                    b = b * (1.0 - sa) + 22.0 * sa

            # Crisp beveled steel & dried-blood rim border
            if sdf_box > -0.052:
                if sdf_box > -0.016:
                    # Crisp outer charcoal frame
                    r, g, b = 20.0, 14.0, 16.0
                elif sdf_box > -0.044:
                    # Sharp metallic crimson bevel
                    lit = clamp(1.18 - v * 0.9, 0.42, 1.25)
                    r = (165.0 + grime * 28.0) * lit
                    g = (22.0 + max(0.0, grime) * 10.0) * lit
                    b = (26.0 + max(0.0, grime) * 10.0) * lit
                else:
                    # Inner dark recessed bevel groove
                    r *= 0.45; g *= 0.45; b *= 0.45

            # Sharp polygon SDFs (tiny micro-chipping ONLY, never fuzzy!)
            chip = 0.0014 * n3
            d_kf = min(sdf_poly(u, v, p) for p in kf_polys) + chip
            d_vr = min(sdf_poly(u, v, p) for p in vr_polys) + chip
            d_dr = sdf_drip(u, v)

            # Crisp offset drop shadow behind letters
            d_sh = min(
                min(sdf_poly(u - 0.015, v - 0.018, p) for p in kf_polys),
                min(sdf_poly(u - 0.015, v - 0.018, p) for p in vr_polys),
            )
            if d_sh < 0.014:
                sh = clamp((0.014 - d_sh) / 0.020, 0.0, 0.88)
                r *= (1.0 - sh); g *= (1.0 - sh); b *= (1.0 - sh)

            # Subtle hot crimson outer glow behind VR
            if d_vr < 0.036:
                gl = clamp((0.036 - d_vr) / 0.036, 0.0, 1.0) ** 2.2
                r += gl * 96.0; g += gl * 8.0; b += gl * 12.0

            # Organic glossy blood drips
            if d_dr < 0.003:
                da = clamp((0.0025 - d_dr) / 0.0045, 0.0, 1.0)
                spec = clamp(-d_dr * 90.0, 0.0, 1.0)
                dr = 162.0 + spec * 72.0
                dg = 10.0 + spec * 18.0
                db = 14.0 + spec * 20.0
                r = r * (1.0 - da) + dr * da
                g = g * (1.0 - da) + dg * da
                b = b * (1.0 - da) + db * da

            # Top row 'KF': sharp chiseled bone-white steel with subtle dark outline, metallic top highlight & blood-dipped base!
            if d_kf < 0.009:
                if d_kf > 0.002:
                    # Crisp 2px black horror outline around letter
                    oa = clamp((0.009 - d_kf) / 0.005, 0.0, 0.90)
                    r *= (1.0 - oa); g *= (1.0 - oa); b *= (1.0 - oa)
                else:
                    ka = clamp((0.0025 - d_kf) / 0.0045, 0.0, 1.0)
                    # Crisp chiseled sheen + subtle inner distressed steel scratches
                    top_hi = clamp(1.12 - (v - 0.11) * 0.72, 0.74, 1.12)
                    scratch = 1.0 - max(0.0, -n2 - 0.42) * 0.38
                    kr = (238.0 * top_hi + 10.0 * n1) * scratch
                    kg = (234.0 * top_hi + 8.0 * n1) * scratch
                    kb = (228.0 * top_hi + 6.0 * n1) * scratch
                    # Blood stain creeping up the lower edge of K & F
                    bf = clamp((v - 0.375) / 0.085, 0.0, 1.0) * (0.72 + 0.28 * max(0.0, n2))
                    kr = kr * (1.0 - bf * 0.30) + 190.0 * (bf * 0.30)
                    kg = kg * (1.0 - bf * 0.88) + 14.0 * (bf * 0.88)
                    kb = kb * (1.0 - bf * 0.88) + 18.0 * (bf * 0.88)
                    r = r * (1.0 - ka) + kr * ka
                    g = g * (1.0 - ka) + kg * ka
                    b = b * (1.0 - ka) + kb * ka

            # Bottom row 'VR': razor-sharp vivid Horzine blood-crimson lettering with dark outline & bright rim highlight!
            if d_vr < 0.009:
                if d_vr > 0.002:
                    oa = clamp((0.009 - d_vr) / 0.005, 0.0, 0.90)
                    r *= (1.0 - oa); g *= (1.0 - oa); b *= (1.0 - oa)
                else:
                    va = clamp((0.0025 - d_vr) / 0.0045, 0.0, 1.0)
                    top_hi = clamp(1.18 - (v - 0.53) * 0.92, 0.68, 1.18)
                    inner_edge = clamp((-d_vr) * 65.0, 0.0, 1.0)
                    scratch = 1.0 - max(0.0, -n2 - 0.48) * 0.32
                    vr_r = (232.0 * top_hi + 26.0 * (1.0 - inner_edge)) * scratch
                    vr_g = (22.0 + 38.0 * (1.0 - inner_edge) * top_hi) * scratch
                    vr_b = (26.0 + 26.0 * (1.0 - inner_edge) * top_hi) * scratch
                    r = r * (1.0 - va) + vr_r * va
                    g = g * (1.0 - va) + vr_g * va
                    b = b * (1.0 - va) + vr_b * va

            idx = row_off + px * 4
            rgba[idx]     = int(clamp(r))
            rgba[idx + 1] = int(clamp(g))
            rgba[idx + 2] = int(clamp(b))
            rgba[idx + 3] = int(clamp(alpha_plaque * 255.0))

    return rgba


def downsample_box(src_rgba, src_n, dst_n):
    out = bytearray(dst_n * dst_n * 4)
    scale = src_n / dst_n
    for dy in range(dst_n):
        y0 = int(dy * scale)
        y1 = max(y0 + 1, min(src_n, int((dy + 1) * scale)))
        for dx in range(dst_n):
            x0 = int(dx * scale)
            x1 = max(x0 + 1, min(src_n, int((dx + 1) * scale)))
            sr = sg = sb = sa = cnt = 0.0
            for sy in range(y0, y1):
                base = sy * src_n * 4
                for sx in range(x0, x1):
                    i = base + sx * 4
                    a = src_rgba[i + 3] / 255.0
                    sr += src_rgba[i] * a
                    sg += src_rgba[i + 1] * a
                    sb += src_rgba[i + 2] * a
                    sa += a
                    cnt += 1.0
            oi = (dy * dst_n + dx) * 4
            if sa > 1e-4:
                out[oi]     = int(clamp(sr / sa))
                out[oi + 1] = int(clamp(sg / sa))
                out[oi + 2] = int(clamp(sb / sa))
                out[oi + 3] = int(clamp((sa / cnt) * 255.0))
    return out


def build_ico(png_entries):
    count = len(png_entries)
    header = struct.pack('<HHH', 0, 1, count)
    offset = 6 + 16 * count
    dirs = bytearray()
    blobs = bytearray()
    for sz, data in png_entries:
        dim = 0 if sz >= 256 else sz
        dirs.extend(struct.pack('<BBBBHHII', dim, dim, 0, 0, 1, 32, len(data), offset))
        blobs.extend(data)
        offset += len(data)
    return header + bytes(dirs) + bytes(blobs)


def main():
    base = build_base_rgba(512)
    sizes = [256, 128, 64, 48, 32, 24, 16]
    entries = [(sz, write_png_bytes(sz, sz, downsample_box(base, 512, sz))) for sz in sizes]
    ICO_OUT.parent.mkdir(parents=True, exist_ok=True)
    ICO_OUT.write_bytes(build_ico(entries))
    (ICO_OUT.parent / 'kfvr_logo.png').write_bytes(entries[0][1])  # crisp 256x256 PNG for WPF header!
    print(f'Wrote {ICO_OUT} ({ICO_OUT.stat().st_size} bytes, {len(sizes)} sizes) + kfvr_logo.png')
    preview_dir = pathlib.Path(r'C:\Users\outca\.gemini\antigravity\brain\8c554408-f520-4780-ab3e-3deb3a2e40df\scratch')
    if preview_dir.exists():
        (preview_dir / 'kfvr_ico_preview.png').write_bytes(write_png_bytes(512, 512, base))
        print('Wrote scratch/kfvr_ico_preview.png')


if __name__ == '__main__':
    main()
