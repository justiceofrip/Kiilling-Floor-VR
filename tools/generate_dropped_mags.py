"""Author 4 ultra-lightweight (~110-220 tri, 0-bone StaticMesh!) 3D dropped magazine
models + shared 256x256 blued-steel / polymer / brass-cartridge texture (24-bit TGA)
for KFVRDroppedMag.

Eliminates CPU skeletal skinning on floor magazines (replacing ~18,000 CPU-skinned
weapon triangles x 58 bones per dropped mag with ~120-200 GPU static triangles!).

Verified live UE2 LWO2 conventions:
  - LightWave (ux, +uz, -uy) -> Unreal (ux, +uy, +uz) [det = +1]
  - Unflipped triangle winding (a, b, c) where (vb-va)x(vc-va) points outward
  - Standard bottom-left 24-bit uncompressed TGA (descriptor 0x00)
"""
import math
import pathlib
import struct
import numpy as np
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[1]
MODELS = ROOT / 'unrealscript/KFVRGameplay/Models'
TEX_OUT = ROOT / 'unrealscript/KFVRGameplay/Textures/KFVRDroppedMagTex.tga'


# ---------------------------------------------------------------------------
# 256x256 procedural blued-steel / parkerized gunmetal / polymer / brass atlas
#   [0.00..0.50, 0.00..0.72] : Parkerized blued steel / ribbed mag body + wear
#   [0.50..1.00, 0.00..0.72] : Matte charcoal ribbed polymer basepad / drum face
#   [0.00..0.50, 0.72..1.00] : Brass cartridge casing + copper-jacket bullet nose
#   [0.50..1.00, 0.72..1.00] : Dark recessed feed lips / interior shadow
# ---------------------------------------------------------------------------
def build_mag_texture(size=256):
    rng = np.random.default_rng(4242)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    u = xx / size
    v = yy / size

    fine = rng.normal(0.0, 1.0, (size, size)).astype(np.float32)
    med = rng.normal(0.0, 1.0, (size // 4, size // 4)).astype(np.float32)
    med_img = Image.fromarray(np.clip(med * 35 + 128, 0, 255).astype(np.uint8)).resize((size, size), Image.BILINEAR)
    med_f = (np.asarray(med_img, dtype=np.float32) - 128.0) / 35.0

    # Region 1: Parkerized dark blued-steel magazine body [u: 0..0.5, v: 0..0.72]
    lu = np.clip(u / 0.50, 0.0, 1.0)
    lv = np.clip(v / 0.72, 0.0, 1.0)
    steel_base = np.array([56.0, 60.0, 66.0], dtype=np.float32)
    # Stamped reinforcement ribs & brushed metal streaks + worn silver edge highlights
    ribs = np.sin(lu * math.pi * 6.0) * 0.10
    brush = np.sin(yy * 0.9) * 0.03 + 0.05 * med_f + 0.03 * fine
    edge = np.minimum(lu, 1.0 - lu)
    wear = np.exp(-edge * 18.0) * 0.28
    # Subtle witness holes along spine (lu around 0.50)
    holes = np.zeros_like(lu)
    for hv in (0.28, 0.44, 0.60, 0.76):
        holes += (np.hypot((lu - 0.50) * 2.2, (lv - hv) * 1.6) < 0.055).astype(np.float32)
    steel_luma = np.clip(1.0 + ribs + brush + wear - 0.48 * np.clip(holes, 0.0, 1.0), 0.32, 1.45)
    steel = steel_base[None, None, :] * steel_luma[:, :, None]

    # Region 2: Matte ribbed polymer / drum steel face [u: 0.5..1.0, v: 0..0.72]
    pu = np.clip((u - 0.50) / 0.50, 0.0, 1.0)
    pv = np.clip(v / 0.72, 0.0, 1.0)
    rad = np.hypot(pu - 0.5, pv - 0.5)
    poly_base = np.array([44.0, 46.0, 49.0], dtype=np.float32)
    rings = np.sin(rad * 38.0) * 0.14 + np.exp(-np.abs(rad - 0.36) * 28.0) * 0.26
    poly = poly_base[None, None, :] * np.clip(1.0 + rings + 0.04 * fine + 0.04 * med_f, 0.35, 1.45)[:, :, None]

    # Region 3: Brass cartridge casing + copper FMJ tip [u: 0..0.5, v: 0.72..1.0]
    bu = np.clip(u / 0.50, 0.0, 1.0)
    bv = np.clip((v - 0.72) / 0.28, 0.0, 1.0)
    brass_col = np.array([188.0, 152.0, 68.0], dtype=np.float32)
    copper_col = np.array([178.0, 108.0, 62.0], dtype=np.float32)
    is_nose = bu > 0.62
    sheen = 0.82 + 0.34 * np.sin(bv * math.pi) + 0.04 * fine
    cart = np.where(is_nose[:, :, None], copper_col[None, None, :], brass_col[None, None, :]) * sheen[:, :, None]

    # Region 4: Dark recessed feed lip shadow [u: 0.5..1.0, v: 0.72..1.0]
    dark = np.array([22.0, 24.0, 26.0], dtype=np.float32) * (1.0 + 0.05 * fine)[:, :, None]

    img = np.zeros((size, size, 3), dtype=np.float32)
    m1 = (u < 0.50) & (v < 0.72)
    m2 = (u >= 0.50) & (v < 0.72)
    m3 = (u < 0.50) & (v >= 0.72)
    m4 = (u >= 0.50) & (v >= 0.72)
    img = np.where(m1[:, :, None], steel, img)
    img = np.where(m2[:, :, None], poly, img)
    img = np.where(m3[:, :, None], cart, img)
    img = np.where(m4[:, :, None], dark, img)
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), mode='RGB')


def write_tga_24(pil_img, path):
    w, h = pil_img.size
    rgb = np.asarray(pil_img.convert('RGB'), dtype=np.uint8)
    bgr = rgb[::-1, :, ::-1].copy()
    header = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, w, h, 24, 0x00)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + bgr.tobytes())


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
        """Loft a sequence of closed 2D/3D cross-section loops [(x,y,z), ...] with outward normals."""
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
        """Visible brass cartridge resting in the top feed lips."""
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
        # Note: loft along +X -> ring CCW in (Y,Z) gives outward normal!
        u0, v0, u1, v1 = uv
        grid = []
        for r, ring in enumerate(rings):
            ut = r / (len(rings) - 1)
            row = [self.v(ring[j % segs], (u0 + ut * (u1 - u0), v0 + (j / segs) * (v1 - v0))) for j in range(segs + 1)]
            grid.append(row)
        for r in range(len(rings) - 1):
            for j in range(segs):
                self.quad(grid[r][j], grid[r][j + 1], grid[r + 1][j + 1], grid[r + 1][j])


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


def build_rifle_mag():
    """Curved 30-rd rifle magazine (~6.8 x 2.6 x 19.5 cm)."""
    m = MagMesh()
    steel = (0.03, 0.03, 0.47, 0.69)
    poly = (0.53, 0.03, 0.97, 0.69)
    # Curved banana/STANAG sweep from bottom (-9.5) to top (+9.5)
    body_rings = []
    for k in range(7):
        t = k / 6.0  # 0=bottom, 1=top
        z = -9.2 + t * 18.4
        curve_x = ((1.0 - t) ** 2) * 3.2 - 0.8
        pitch = -0.32 * (1.0 - t)
        body_rings.append(chamfer_rect(curve_x, 0.0, z, 3.3, 1.25, 0.28, pitch))
    m.loft_prism(body_rings, steel, cap_bot=True, cap_top=True)
    # Chunky flared bottom floorplate
    fp = [
        chamfer_rect(2.55, 0.0, -9.95, 3.65, 1.48, 0.30, -0.32),
        chamfer_rect(2.35, 0.0, -9.05, 3.65, 1.48, 0.30, -0.32),
    ]
    m.loft_prism(fp, poly, cap_bot=True, cap_top=True)
    m.add_top_cartridge(-0.7, 0.0, 9.45, 5.2, 0.45)
    return m


def build_drum_mag():
    """Cylindrical military drum magazine (~14.2 cm diameter x 4.8 cm deep + feed tower)."""
    m = MagMesh()
    steel = (0.03, 0.03, 0.47, 0.69)
    poly = (0.53, 0.03, 0.97, 0.69)
    segs = 20
    # Drum axis along X (front-to-back thickness 4.6 cm, radius 7.0 cm in YZ plane!)
    xs = [(-2.35, 0.88), (-2.05, 1.0), (2.05, 1.0), (2.35, 0.88)]
    rings = []
    for xv, rf in xs:
        ring = []
        for j in range(segs):
            a = 2.0 * math.pi * j / segs
            ring.append((xv, 7.0 * rf * math.cos(a), 7.0 * rf * math.sin(a) - 1.2))
        rings.append(ring)
    # Loft drum cylinder along +X (outward normals)
    u0, v0, u1, v1 = steel
    grid = []
    for r, ring in enumerate(rings):
        vt = r / (len(rings) - 1)
        grid.append([m.v(ring[j % segs], (u0 + (j / segs) * (u1 - u0), v0 + vt * (v1 - v0))) for j in range(segs + 1)])
    for r in range(len(rings) - 1):
        for j in range(segs):
            m.quad(grid[r][j], grid[r][j + 1], grid[r + 1][j + 1], grid[r + 1][j])
    # Front (+X) & Back (-X) ribbed drum caps (mapped to Region 2 concentric rings!)
    pu0, pv0, pu1, pv1 = poly
    pcu, pcv = (pu0 + pu1) * 0.5, (pv0 + pv1) * 0.5
    pru, prv = (pu1 - pu0) * 0.46, (pv1 - pv0) * 0.46
    for x_cap, is_front in ((-2.35, False), (2.35, True)):
        ci = m.v((x_cap + (0.18 if is_front else -0.18), 0.0, -1.2), (pcu, pcv))
        ri = []
        for j in range(segs):
            a = 2.0 * math.pi * j / segs
            ca, sa = math.cos(a), math.sin(a)
            ri.append(m.v((x_cap, 7.0 * 0.88 * ca, 7.0 * 0.88 * sa - 1.2), (pcu + pru * ca, pcv + prv * sa)))
        for j in range(segs):
            jn = (j + 1) % segs
            if is_front:
                m.tris.append((ci, ri[j], ri[jn]))
            else:
                m.tris.append((ci, ri[jn], ri[j]))
    # Top feed tower
    tower = [
        chamfer_rect(0.0, 0.0, 5.2, 2.0, 1.35, 0.22),
        chamfer_rect(0.0, 0.0, 8.6, 1.9, 1.25, 0.22),
    ]
    m.loft_prism(tower, steel, cap_bot=False, cap_top=True)
    m.add_top_cartridge(0.0, 0.0, 8.85, 3.2, 0.42)
    return m


def build_smg_mag():
    """Straight slender SMG stick magazine (~3.6 x 2.0 x 19.0 cm)."""
    m = MagMesh()
    steel = (0.03, 0.03, 0.47, 0.69)
    poly = (0.53, 0.03, 0.97, 0.69)
    body = [
        chamfer_rect(0.0, 0.0, -9.2, 1.75, 0.98, 0.22),
        chamfer_rect(0.0, 0.0,  0.0, 1.75, 0.98, 0.22),
        chamfer_rect(0.0, 0.0,  9.2, 1.68, 0.94, 0.22),
    ]
    m.loft_prism(body, steel, cap_bot=True, cap_top=True)
    fp = [
        chamfer_rect(0.0, 0.0, -9.85, 2.05, 1.18, 0.24),
        chamfer_rect(0.0, 0.0, -9.05, 2.05, 1.18, 0.24),
    ]
    m.loft_prism(fp, poly, cap_bot=True, cap_top=True)
    m.add_top_cartridge(0.0, 0.0, 9.40, 2.8, 0.38)
    return m


def build_pistol_mag():
    """Angled double-stack handgun magazine (~3.4 x 2.0 x 12.2 cm)."""
    m = MagMesh()
    steel = (0.03, 0.03, 0.47, 0.69)
    poly = (0.53, 0.03, 0.97, 0.69)
    body = [
        chamfer_rect(-1.2, 0.0, -5.6, 1.65, 0.96, 0.24),
        chamfer_rect( 0.0, 0.0,  0.0, 1.65, 0.96, 0.24),
        chamfer_rect( 1.2, 0.0,  5.6, 1.55, 0.90, 0.24),
    ]
    m.loft_prism(body, steel, cap_bot=True, cap_top=True)
    fp = [
        chamfer_rect(-1.25, 0.0, -6.45, 2.10, 1.18, 0.26),
        chamfer_rect(-1.15, 0.0, -5.45, 2.10, 1.18, 0.26),
    ]
    m.loft_prism(fp, poly, cap_bot=True, cap_top=True)
    m.add_top_cartridge(1.2, 0.0, 5.82, 2.5, 0.36)
    return m


def export_lwo2(mb, path, name_str):
    def be(fmt, *vals): return struct.pack('>' + fmt, *vals)
    def name_z(s):
        d = s.encode('ascii') + b'\0'
        return d + b'\0' * (len(d) % 2)
    def chunk(tag, data): return tag.encode('ascii') + be('I', len(data)) + data + b'\0' * (len(data) % 2)
    def sub(tag, data): return tag.encode('ascii') + be('H', len(data)) + data + b'\0' * (len(data) % 2)
    def vx(i): return be('H', i)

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


def main():
    tex = build_mag_texture(256)
    write_tga_24(tex, TEX_OUT)
    specs = [
        ('KFVRMagRifle', build_rifle_mag()),
        ('KFVRMagDrum', build_drum_mag()),
        ('KFVRMagSMG', build_smg_mag()),
        ('KFVRMagPistol', build_pistol_mag()),
    ]
    for name_str, mb in specs:
        out = MODELS / f'{name_str}.lwo'
        export_lwo2(mb, out, name_str)
        print(f'Wrote {out.name}: {len(mb.verts)} verts, {len(mb.tris)} tris, {out.stat().st_size} bytes')
    print(f'Wrote {TEX_OUT.name}: 256x256 24-bit TGA ({TEX_OUT.stat().st_size} bytes)')


if __name__ == '__main__':
    main()
