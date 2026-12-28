"""Generate a clean, anatomically proportioned, zero-distortion 3D tactical humanoid
mannequin StaticMesh (KFVRMannequin.lwo) and 512x512 texture (KFVRMannequinTex.tga)
for the Killing Floor 1 VR 3D Rig Editor.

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
import struct
import numpy as np
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[1]
MAN_LWO = ROOT / 'unrealscript/KFVRGameplay/Models/KFVRMannequin.lwo'
MAN_TGA = ROOT / 'unrealscript/KFVRGameplay/Textures/KFVRMannequinTex.tga'
U = 50.0  # 50 Unreal Units = 1.0 metre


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
        """Loft a list of rings [(x, y, z), ...] ordered bottom->top (or start->end).
        Each ring has the same number of points, ordered CCW when viewed from +end.
        """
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
                # Outward winding (verified against UE2 LWO2 convention: a,b,c / a,c,d)
                self.add_tri(a, b, c)
                self.add_tri(a, c, d)

        if closed_caps:
            # Bottom cap (reversed)
            bc = np.mean(np.array(rings[0]), axis=0)
            bi = self.add_vert(bc[0], bc[1], bc[2], 0.5 * (u0 + u1), v0)
            for s_i in range(n_seg):
                self.add_tri(bi, grid[0][s_i + 1], grid[0][s_i])
            # Top cap
            tc = np.mean(np.array(rings[-1]), axis=0)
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
        """Swept tube along 3D polyline pts with (rx, ry) or scalar radius at each point."""
        rings = []
        for i, p in enumerate(pts):
            p = np.array(p, dtype=np.float64)
            if i == 0:
                t = np.array(pts[1]) - p
            elif i == len(pts) - 1:
                t = p - np.array(pts[-2])
            else:
                t = np.array(pts[i + 1]) - np.array(pts[i - 1])
            t = t / (np.linalg.norm(t) + 1e-9)
            ref = np.array([1.0, 0.0, 0.0]) if abs(t[0]) < 0.85 else np.array([0.0, 0.0, 1.0])
            n1 = np.cross(t, ref)
            n1 /= (np.linalg.norm(n1) + 1e-9)
            n2 = np.cross(t, n1)
            rad = radii[i]
            r1, r2 = (rad, rad) if isinstance(rad, (int, float)) else rad
            ring = []
            for s in range(segs):
                a = 2.0 * math.pi * (s / segs)
                pt = p + (math.cos(a) * r1) * n1 + (math.sin(a) * r2) * n2
                ring.append((pt[0], pt[1], pt[2]))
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


def build_mannequin_texture(size=512):
    """4-quadrant 512x512 tactical mannequin texture:
      Top-Left  (0.00..0.50, 0.00..0.50): Matte slate-grey articulated mannequin body + subtle grid
      Top-Right (0.50..1.00, 0.00..0.50): Dark tactical ballistic vest / chest-rig plate texture
      Bot-Left  (0.00..0.50, 0.50..1.00): Dark brushed carbon joint / belt / boot finish
      Bot-Right (0.50..1.00, 0.50..1.00): Tactical visor strip (dark glass + Horzine red edge)
    """
    img = Image.new('RGB', (size, size), (84, 92, 102))
    draw = ImageDraw.Draw(img)
    half = size // 2

    # Q1: Matte athletic mannequin body with subtle seam/grid lines
    draw.rectangle([0, 0, half - 1, half - 1], fill=(92, 100, 112))
    for g in range(0, half, 16):
        draw.line([(g, 0), (g, half - 1)], fill=(80, 88, 99), width=1)
        draw.line([(0, g), (half - 1, g)], fill=(80, 88, 99), width=1)
    # Centerline subtle spine/sternum reference seam
    draw.line([(half // 2, 0), (half // 2, half - 1)], fill=(122, 132, 145), width=2)

    # Q2: Tactical vest / plate carrier silhouette (rich charcoal + MOLLE webbing stripes)
    draw.rectangle([half, 0, size - 1, half - 1], fill=(50, 56, 62))
    for y in range(12, half - 12, 22):
        draw.rectangle([half + 8, y, size - 9, y + 8], fill=(38, 43, 49))
        for x in range(half + 16, size - 16, 28):
            draw.line([(x, y), (x, y + 8)], fill=(66, 74, 82), width=2)
    draw.rectangle([half + 4, 4, size - 5, half - 5], outline=(112, 34, 38), width=3)

    # Q3: Articulated joints / belt / tactical boots (dark graphite + subtle metallic sheen)
    draw.rectangle([0, half, half - 1, size - 1], fill=(42, 46, 52))
    for y in range(half, size, 12):
        draw.line([(0, y), (half - 1, y)], fill=(52, 58, 66), width=2)
    draw.rectangle([0, half + 64, half - 1, half + 80], fill=(78, 84, 92))

    # Q4: Head visor strip (glossy dark slate with unmistakable Horzine crimson brow accent)
    draw.rectangle([half, half, size - 1, size - 1], fill=(22, 26, 32))
    draw.rectangle([half, half + 20, size - 1, half + 54], fill=(176, 32, 36))
    draw.rectangle([half, half + 92, size - 1, size - 56], fill=(34, 48, 62))
    draw.rectangle([half, half + 116, size - 1, half + 132], fill=(64, 108, 136))

    # Add gentle procedural micro-grain so surfaces look matte & tactile under UE2 lighting
    arr = np.asarray(img, dtype=np.int16)
    rng = np.random.default_rng(2026)
    noise = rng.integers(-4, 5, size=(size, size, 1))
    arr = np.clip(arr + noise, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, mode='RGB')


def build_mannequin_mesh():
    mb = MeshBuilder()
    UV_BODY  = (0.04, 0.04, 0.46, 0.46)
    UV_VEST  = (0.54, 0.04, 0.96, 0.46)
    UV_JOINT = (0.04, 0.54, 0.46, 0.96)
    UV_VISOR = (0.54, 0.54, 0.96, 0.96)

    # 1. Head & Jaw (eye level Z = 0.00 m, facing +X!)
    mb.add_ellipsoid(0.0 * U, 0.0 * U, 0.015 * U, 0.105 * U, 0.088 * U, 0.118 * U, UV_BODY, rings=10, segs=18)
    # Forward-facing tactical visor strip on +X so front vs back is 100% obvious at a glance!
    visor_rings = []
    for zv, rv in [(-0.025, 0.112), (0.005, 0.116), (0.038, 0.111)]:
        ring = []
        for k in range(10):
            a = -0.36 * math.pi + (0.72 * math.pi) * (k / 9.0)
            ring.append((rv * math.cos(a) * U, 0.094 * math.sin(a) * U, zv * U))
        # Close visor band cleanly into head interior
        ring.append((0.02 * U, 0.06 * U, zv * U))
        ring.append((0.02 * U, -0.06 * U, zv * U))
        visor_rings.append(ring)
    mb.add_loft(visor_rings, UV_VISOR, closed_caps=True)

    # 2. Neck + Collar Joint
    neck_rings = [
        make_ellipse_ring(-0.005 * U, 0.0, -0.205 * U, 0.062 * U, 0.066 * U, 14),
        make_ellipse_ring(-0.003 * U, 0.0, -0.150 * U, 0.055 * U, 0.057 * U, 14),
        make_ellipse_ring(0.000 * U, 0.0, -0.095 * U, 0.056 * U, 0.058 * U, 14),
    ]
    mb.add_loft(neck_rings, UV_JOINT, closed_caps=True)

    # 3. Sculpted Upright Athletic Torso (Pelvis -> Waist -> Ribs -> Chest -> Shoulders -> Collar)
    # 100% upright along Z, zero combat hunch!
    torso_spec = [
        # (z_m, cx_m, rx_m, ry_m, front_boost, squircle)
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

    # 4. Sculpted Tactical Plate-Carrier Chest & Back Rig Relief (clear visual anchor for chest/back slots!)
    # Front plate (X = +0.122 .. +0.148 m, Z = -0.25 .. -0.49 m)
    mb.add_box(0.118 * U, 0.144 * U, -0.128 * U, 0.128 * U, -0.485 * U, -0.255 * U, UV_VEST)
    # Back plate (X = -0.140 .. -0.114 m, Z = -0.25 .. -0.49 m)
    mb.add_box(-0.138 * U, -0.114 * U, -0.124 * U, 0.124 * U, -0.485 * U, -0.255 * U, UV_VEST)
    # Shoulder straps connecting front & back plates
    for sgn in (-1.0, 1.0):
        mb.add_box(-0.125 * U, 0.132 * U, sgn * 0.085 * U - 0.028 * U, sgn * 0.085 * U + 0.028 * U,
                   -0.265 * U, -0.212 * U, UV_VEST)
    # Cummerbund / Tactical Belt ring around waist/hips (Z = -0.58 .. -0.64 m)
    belt_rings = [
        make_ellipse_ring(0.002 * U, 0.0, -0.645 * U, 0.124 * U, 0.190 * U, 20, 1.03, 0.42),
        make_ellipse_ring(0.002 * U, 0.0, -0.585 * U, 0.122 * U, 0.186 * U, 20, 1.03, 0.42),
    ]
    mb.add_loft(belt_rings, UV_JOINT, closed_caps=True)

    # 5. Clean Symmetrical T-Pose / Gentle-A-Pose Arms (outstretched cleanly out of holster zone!)
    for sgn in (-1.0, 1.0):
        # Shoulder joint sphere
        mb.add_ellipsoid(0.0 * U, sgn * 0.215 * U, -0.270 * U, 0.062 * U, 0.064 * U, 0.062 * U, UV_JOINT, rings=8, segs=12)
        # Upper arm -> Elbow -> Forearm -> Wrist (angled 10 deg slightly downward for natural stance)
        pts = [
            (0.000 * U, sgn * 0.215 * U, -0.270 * U),
            (0.005 * U, sgn * 0.340 * U, -0.292 * U),
            (0.010 * U, sgn * 0.465 * U, -0.315 * U),
            (0.018 * U, sgn * 0.585 * U, -0.335 * U),
            (0.022 * U, sgn * 0.680 * U, -0.352 * U),
        ]
        radii = [0.052 * U, 0.048 * U, 0.042 * U, 0.037 * U, 0.030 * U]
        mb.add_tube(pts, radii, UV_BODY, segs=12)
        # Elbow joint band
        mb.add_ellipsoid(0.010 * U, sgn * 0.465 * U, -0.315 * U, 0.046 * U, 0.046 * U, 0.046 * U, UV_JOINT, rings=6, segs=10)
        # Sculpted mannequin hand paddle
        mb.add_ellipsoid(0.026 * U, sgn * 0.735 * U, -0.362 * U, 0.038 * U, 0.062 * U, 0.020 * U, UV_JOINT, rings=6, segs=10)

    # 6. Upright Standing Legs + Knees + Boots (base at Z = -1.62 m)
    for sgn in (-1.0, 1.0):
        mb.add_ellipsoid(0.0 * U, sgn * 0.100 * U, -0.760 * U, 0.074 * U, 0.076 * U, 0.070 * U, UV_JOINT, rings=6, segs=12)
        leg_pts = [
            (0.000 * U, sgn * 0.100 * U, -0.760 * U),
            (0.006 * U, sgn * 0.106 * U, -0.960 * U),
            (0.008 * U, sgn * 0.112 * U, -1.160 * U),  # Knee
            (-0.004 * U, sgn * 0.116 * U, -1.360 * U), # Calf
            (-0.002 * U, sgn * 0.118 * U, -1.530 * U), # Ankle
        ]
        leg_r = [0.076 * U, 0.066 * U, 0.056 * U, 0.054 * U, 0.044 * U]
        mb.add_tube(leg_pts, leg_r, UV_BODY, segs=12)
        # Knee pad joint
        mb.add_ellipsoid(0.014 * U, sgn * 0.112 * U, -1.160 * U, 0.058 * U, 0.056 * U, 0.054 * U, UV_JOINT, rings=6, segs=10)
        # Tactical boot resting cleanly on base Z = -1.62 m
        mb.add_box(-0.062 * U, 0.142 * U, sgn * 0.118 * U - 0.052 * U, sgn * 0.118 * U + 0.052 * U,
                   -1.620 * U, -1.525 * U, UV_JOINT)

    return mb


def write_tga_24(img, path):
    rgb = np.asarray(img.convert('RGB'), dtype=np.uint8)
    h, w, _ = rgb.shape
    bgr = rgb[::-1, :, ::-1]
    header = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, w, h, 24, 0x00)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + bgr.tobytes())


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
    tex = build_mannequin_texture(512)
    write_tga_24(tex, MAN_TGA)
    mb = build_mannequin_mesh()
    export_lwo2(mb, MAN_LWO)
    print(f'Wrote {MAN_LWO.name}: {len(mb.verts)} verts, {len(mb.tris)} tris ({MAN_LWO.stat().st_size} bytes)')
    print(f'Wrote {MAN_TGA.name}: 512x512 TGA ({MAN_TGA.stat().st_size} bytes)')


if __name__ == '__main__':
    main()
