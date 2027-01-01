"""Generate a clean, anatomically proportioned, zero-distortion, ARMLESS 3D tactical
humanoid mannequin StaticMesh (KFVRMannequin.lwo) and 512x512 texture
(KFVRMannequinTex.tga) for the Killing Floor 1 VR 3D Rig Editor.

100% pure Python standard library (zero numpy/PIL dependency).
Arms and hands are intentionally omitted so the mannequin never obstructs hip/chest
holster nodes or clips into the side controls guide board.

Coordinate system (50 UU = 1.0 m, origin at eye level = MannequinHead):
  +X = forward (visor / chest facing the player)
  +Y = mannequin's right side
  +Z = up (cranium top ~ +0.12 m, boots base ~ -1.62 m)
  Every landmark matches KFVRWeaponRig holster offsets 1:1 to the millimetre:
    - Head / Eyes:   Z =  0.00 m
    - Chest Rig:     Z = -0.24 .. -0.48 m, X = +0.13 m
    - Waist / Belt:  Z = -0.58 .. -0.66 m, Y = +/-0.18 m
    - Back Holsters: Z = -0.24 .. -0.45 m, X = -0.13 m
"""
import math
import pathlib
import random
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
MAN_LWO = ROOT / 'unrealscript/KFVRGameplay/Models/KFVRMannequin.lwo'
MAN_TGA = ROOT / 'unrealscript/KFVRGameplay/Textures/KFVRMannequinTex.tga'
U = 50.0  # 50 Unreal Units = 1.0 metre


def v_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def v_norm(a):
    l = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]) + 1e-9
    return (a[0] / l, a[1] / l, a[2] / l)


class MeshBuilder:
    def __init__(self):
        self.verts = []
        self.uvs = []
        self.tris = []

    def add_vert(self, x, y, z, u, v):
        idx = len(self.verts)
        self.verts.append((float(x), float(y), float(z)))
        self.uvs.append((float(u), float(v)))
        return idx

    def add_tri(self, a, b, c):
        self.tris.append((a, b, c))

    def add_loft(self, rings, uv_rect, closed_caps=True):
        u0, v0, u1, v1 = uv_rect
        n_rings = len(rings)
        n_seg = len(rings[0])
        grid = []
        for r_i, ring in enumerate(rings):
            v = v0 + (v1 - v0) * (r_i / max(1, n_rings - 1))
            row = []
            for s_i in range(n_seg + 1):
                p = ring[s_i % n_seg]
                u = u0 + (u1 - u0) * (s_i / n_seg)
                row.append(self.add_vert(p[0], p[1], p[2], u, v))
            grid.append(row)

        for r_i in range(n_rings - 1):
            for s_i in range(n_seg):
                a = grid[r_i][s_i]
                b = grid[r_i][s_i + 1]
                c = grid[r_i + 1][s_i + 1]
                d = grid[r_i + 1][s_i]
                self.add_tri(a, b, c)
                self.add_tri(a, c, d)

        if closed_caps:
            bc = [sum(p[k] for p in rings[0]) / n_seg for k in range(3)]
            bi = self.add_vert(bc[0], bc[1], bc[2], 0.5 * (u0 + u1), v0)
            for s_i in range(n_seg):
                self.add_tri(bi, grid[0][s_i + 1], grid[0][s_i])
            tc = [sum(p[k] for p in rings[-1]) / n_seg for k in range(3)]
            ti = self.add_vert(tc[0], tc[1], tc[2], 0.5 * (u0 + u1), v1)
            for s_i in range(n_seg):
                self.add_tri(ti, grid[-1][s_i], grid[-1][s_i + 1])

    def add_ellipsoid(self, cx, cy, cz, rx, ry, rz, uv_rect, rings=10, segs=18):
        u0, v0, u1, v1 = uv_rect
        grid = []
        for r in range(rings + 1):
            phi = -0.5 * math.pi + math.pi * (r / rings)
            sp, cp = math.sin(phi), math.cos(phi)
            v = v0 + (v1 - v0) * (1.0 - r / rings)
            row = []
            for s in range(segs + 1):
                theta = 2.0 * math.pi * (s / segs)
                ct, st = math.cos(theta), math.sin(theta)
                x = cx + rx * cp * ct
                y = cy + ry * cp * st
                z = cz + rz * sp
                u = u0 + (u1 - u0) * (s / segs)
                row.append(self.add_vert(x, y, z, u, v))
            grid.append(row)
        for r in range(rings):
            for s in range(segs):
                a = grid[r][s]
                b = grid[r][s + 1]
                c = grid[r + 1][s + 1]
                d = grid[r + 1][s]
                if r > 0:
                    self.add_tri(a, b, c)
                if r < rings - 1:
                    self.add_tri(a, c, d)

    def add_tube(self, pts, radii, uv_rect, segs=12):
        rings = []
        for i, p in enumerate(pts):
            if i == 0:
                t = v_sub(pts[1], p)
            elif i == len(pts) - 1:
                t = v_sub(p, pts[-2])
            else:
                t = v_sub(pts[i + 1], pts[i - 1])
            t = v_norm(t)
            ref = (1.0, 0.0, 0.0) if abs(t[0]) < 0.85 else (0.0, 0.0, 1.0)
            n1 = v_norm(v_cross(t, ref))
            n2 = v_cross(t, n1)
            rad = radii[i]
            r1, r2 = (rad, rad) if isinstance(rad, (int, float)) else rad
            ring = []
            for s in range(segs):
                a = 2.0 * math.pi * (s / segs)
                ca, sa = math.cos(a) * r1, math.sin(a) * r2
                ring.append((
                    p[0] + ca * n1[0] + sa * n2[0],
                    p[1] + ca * n1[1] + sa * n2[1],
                    p[2] + ca * n1[2] + sa * n2[2],
                ))
            rings.append(ring)
        self.add_loft(rings, uv_rect, closed_caps=True)

    def add_box(self, x0, x1, y0, y1, z0, z1, uv_rect):
        u0, v0, u1, v1 = uv_rect
        faces = [
            ((x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)),
            ((x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1)),
            ((x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1)),
            ((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)),
            ((x1, y0, z1), (x1, y1, z1), (x0, y1, z1), (x0, y0, z1)),
            ((x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)),
        ]
        for p0, p1, p2, p3 in faces:
            i0 = self.add_vert(*p0, u0, v1)
            i1 = self.add_vert(*p1, u1, v1)
            i2 = self.add_vert(*p2, u1, v0)
            i3 = self.add_vert(*p3, u0, v0)
            self.add_tri(i0, i1, i2)
            self.add_tri(i0, i2, i3)


def make_ellipse_ring(cx, cy, cz, rx, ry, segs=18, front_boost=1.0, squircle=0.0):
    ring = []
    for s in range(segs):
        a = 2.0 * math.pi * (s / segs)
        ca, sa = math.cos(a), math.sin(a)
        if squircle > 0.0:
            p = 1.0 - 0.35 * squircle
            ca_s = math.copysign(abs(ca) ** p, ca)
            sa_s = math.copysign(abs(sa) ** p, sa)
        else:
            ca_s, sa_s = ca, sa
        x_scale = rx * (front_boost if ca_s > 0 else 1.0)
        ring.append((cx + x_scale * ca_s, cy + ry * sa_s, cz))
    return ring


def write_mannequin_tga(path, size=512):
    """4-quadrant 512x512 tactical mannequin texture in pure Python (24-bit TGA)."""
    half = size // 2
    rng = random.Random(2026)
    bgr = bytearray(size * size * 3)

    for y in range(size):
        row_tga = (size - 1 - y) * size * 3
        for x in range(size):
            if x < half and y < half:
                # Q1: Matte slate mannequin body + subtle 16px grid + centerline seam
                r, g, b = 92, 100, 112
                if x % 16 == 0 or y % 16 == 0:
                    r, g, b = 80, 88, 99
                if abs(x - half // 2) <= 1:
                    r, g, b = 122, 132, 145
            elif x >= half and y < half:
                # Q2: Tactical ballistic vest / plate carrier + MOLLE webbing + Horzine red trim
                lx, ly = x - half, y
                r, g, b = 50, 56, 62
                if 12 <= ly < half - 12 and 8 <= lx < half - 8:
                    ry = (ly - 12) % 22
                    if ry <= 8:
                        r, g, b = 38, 43, 49
                        if 16 <= lx < half - 16 and (lx - 16) % 28 <= 1:
                            r, g, b = 66, 74, 82
                if lx < 7 or lx >= half - 7 or ly < 7 or ly >= half - 7:
                    if lx >= 4 and lx < half - 4 and ly >= 4 and ly < half - 4:
                        r, g, b = 112, 34, 38
            elif x < half and y >= half:
                # Q3: Dark graphite joints / belt / tactical boots
                ly = y - half
                r, g, b = 42, 46, 52
                if ly % 12 < 2:
                    r, g, b = 52, 58, 66
                if 64 <= ly <= 80:
                    r, g, b = 78, 84, 92
            else:
                # Q4: Head visor strip (dark glass + Horzine crimson brow accent)
                ly = y - half
                r, g, b = 22, 26, 32
                if 20 <= ly <= 54:
                    r, g, b = 176, 32, 36
                elif 116 <= ly <= 132:
                    r, g, b = 64, 108, 136
                elif 92 <= ly <= half - 56:
                    r, g, b = 34, 48, 62

            n = rng.randint(-4, 4)
            idx = row_tga + x * 3
            bgr[idx]     = max(0, min(255, b + n))
            bgr[idx + 1] = max(0, min(255, g + n))
            bgr[idx + 2] = max(0, min(255, r + n))

    header = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, size, size, 24, 0x00)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + bytes(bgr))


def build_mannequin_mesh():
    mb = MeshBuilder()
    UV_BODY  = (0.04, 0.04, 0.46, 0.46)
    UV_VEST  = (0.54, 0.04, 0.96, 0.46)
    UV_JOINT = (0.04, 0.54, 0.46, 0.96)
    UV_VISOR = (0.54, 0.54, 0.96, 0.96)

    # 1. Head & Jaw (eye level Z = 0.00 m, facing +X!)
    mb.add_ellipsoid(0.0 * U, 0.0 * U, 0.015 * U, 0.105 * U, 0.088 * U, 0.118 * U, UV_BODY, rings=10, segs=18)
    visor_rings = []
    for zv, rv in [(-0.025, 0.112), (0.005, 0.116), (0.038, 0.111)]:
        ring = []
        for k in range(10):
            a = -0.36 * math.pi + (0.72 * math.pi) * (k / 9.0)
            ring.append((rv * math.cos(a) * U, 0.094 * math.sin(a) * U, zv * U))
        ring.append((0.02 * U, 0.06 * U, zv * U))
        ring.append((0.02 * U, -0.06 * U, zv * U))
        visor_rings.append(ring)
    mb.add_loft(visor_rings, UV_VISOR, closed_caps=True)

    # 2. Neck + Collar Joint
    neck_rings = [
        make_ellipse_ring(-0.005 * U, 0.0, -0.205 * U, 0.062 * U, 0.066 * U, 14),
        make_ellipse_ring(-0.003 * U, 0.0, -0.150 * U, 0.055 * U, 0.057 * U, 14),
        make_ellipse_ring( 0.000 * U, 0.0, -0.095 * U, 0.056 * U, 0.058 * U, 14),
    ]
    mb.add_loft(neck_rings, UV_JOINT, closed_caps=True)

    # 3. Sculpted Upright Athletic Torso (cleanly armless tailor/tactical mannequin silhouette!)
    torso_spec = [
        (-0.77, -0.005, 0.105, 0.168, 1.00, 0.35),  # Pelvis base
        (-0.68,  0.000, 0.116, 0.182, 1.02, 0.40),  # Hips (matching L/R hip holsters)
        (-0.58,  0.002, 0.106, 0.162, 1.02, 0.35),  # Waist / Belt line
        (-0.48,  0.004, 0.114, 0.174, 1.06, 0.40),  # Lower ribs
        (-0.37,  0.006, 0.126, 0.198, 1.10, 0.45),  # Mid chest (matching Frag / Syringe / Welder)
        (-0.27,  0.002, 0.120, 0.214, 1.06, 0.45),  # Upper chest / Shoulder shelf
        (-0.21, -0.004, 0.088, 0.150, 1.00, 0.25),  # Trapezius / Base of neck
    ]
    torso_rings = [make_ellipse_ring(cx * U, 0.0, z * U, rx * U, ry * U, 20, fb, sq)
                   for (z, cx, rx, ry, fb, sq) in torso_spec]
    mb.add_loft(torso_rings, UV_BODY, closed_caps=True)

    # Clean dark flush shoulder caps (no arms or hands extending into side boards or holsters!)
    for sgn in (-1.0, 1.0):
        mb.add_ellipsoid(0.0 * U, sgn * 0.202 * U, -0.278 * U, 0.056 * U, 0.022 * U, 0.058 * U, UV_JOINT, rings=6, segs=12)

    # 4. Sculpted Tactical Plate-Carrier Chest & Back Rig Relief
    mb.add_box( 0.118 * U,  0.144 * U, -0.128 * U, 0.128 * U, -0.485 * U, -0.255 * U, UV_VEST)
    mb.add_box(-0.138 * U, -0.114 * U, -0.124 * U, 0.124 * U, -0.485 * U, -0.255 * U, UV_VEST)
    for sgn in (-1.0, 1.0):
        mb.add_box(-0.125 * U, 0.132 * U, sgn * 0.085 * U - 0.028 * U, sgn * 0.085 * U + 0.028 * U,
                   -0.265 * U, -0.212 * U, UV_VEST)
    belt_rings = [
        make_ellipse_ring(0.002 * U, 0.0, -0.645 * U, 0.124 * U, 0.190 * U, 20, 1.03, 0.42),
        make_ellipse_ring(0.002 * U, 0.0, -0.585 * U, 0.122 * U, 0.186 * U, 20, 1.03, 0.42),
    ]
    mb.add_loft(belt_rings, UV_JOINT, closed_caps=True)

    # 5. Upright Standing Legs + Knees + Boots (base at Z = -1.62 m)
    for sgn in (-1.0, 1.0):
        mb.add_ellipsoid(0.0 * U, sgn * 0.100 * U, -0.760 * U, 0.074 * U, 0.076 * U, 0.070 * U, UV_JOINT, rings=6, segs=12)
        leg_pts = [
            ( 0.000 * U, sgn * 0.100 * U, -0.760 * U),
            ( 0.006 * U, sgn * 0.106 * U, -0.960 * U),
            ( 0.008 * U, sgn * 0.112 * U, -1.160 * U),
            (-0.004 * U, sgn * 0.116 * U, -1.360 * U),
            (-0.002 * U, sgn * 0.118 * U, -1.530 * U),
        ]
        leg_r = [0.076 * U, 0.066 * U, 0.056 * U, 0.054 * U, 0.044 * U]
        mb.add_tube(leg_pts, leg_r, UV_BODY, segs=12)
        mb.add_ellipsoid(0.014 * U, sgn * 0.112 * U, -1.160 * U, 0.058 * U, 0.056 * U, 0.054 * U, UV_JOINT, rings=6, segs=10)
        mb.add_box(-0.062 * U, 0.142 * U, sgn * 0.118 * U - 0.052 * U, sgn * 0.118 * U + 0.052 * U,
                   -1.620 * U, -1.525 * U, UV_JOINT)

    return mb


def export_lwo2(mb, path, surf_name='MannequinMaterial', layer_name='KFVRMannequin'):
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
        assert i < 0xFF00, f'Vertex count {i} exceeds 2-byte VX range'
        return be('H', i)

    pnts = b''.join(be('fff', ux, uz, -uy) for (ux, uy, uz) in mb.verts)
    vmap_rows = b''.join(vx(i) + be('ff', u, 1.0 - v) for i, (u, v) in enumerate(mb.uvs))
    pols = b'FACE' + b''.join(be('H', 3) + vx(a) + vx(b) + vx(c) for (a, b, c) in mb.tris)
    ptag = b'SURF' + b''.join(vx(i) + be('H', 0) for i in range(len(mb.tris)))

    image = sub('IMAP', name_z('1') + sub('CHAN', b'COLR')) + sub('PROJ', be('H', 5)) + sub('VMAP', name_z('UVTexture'))
    surface = (
        name_z(surf_name) + name_z('') +
        sub('COLR', be('fffH', 1.0, 1.0, 1.0, 0)) +
        sub('SMAN', be('f', math.radians(52.0))) +
        sub('BLOK', image)
    )
    body = (
        b'LWO2' +
        chunk('TAGS', name_z(surf_name)) +
        chunk('LAYR', be('HHfff', 0, 0, 0.0, 0.0, 0.0) + name_z(layer_name)) +
        chunk('PNTS', pnts) +
        chunk('VMAP', b'TXUV' + be('H', 2) + name_z('UVTexture') + vmap_rows) +
        chunk('POLS', pols) +
        chunk('PTAG', ptag) +
        chunk('SURF', surface)
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(chunk('FORM', body))


def main():
    write_mannequin_tga(MAN_TGA, 512)
    mb = build_mannequin_mesh()
    export_lwo2(mb, MAN_LWO)
    ys = [v[1] for v in mb.verts]
    print(f'Wrote {MAN_LWO.name} (armless): {len(mb.verts)} verts, {len(mb.tris)} tris, Y=[{min(ys)/U:.3f}..{max(ys)/U:.3f}]m ({MAN_LWO.stat().st_size} bytes)')
    print(f'Wrote {MAN_TGA.name}: 512x512 TGA ({MAN_TGA.stat().st_size} bytes)')


if __name__ == '__main__':
    main()
