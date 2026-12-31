"""Generate the sculpted low-poly L85A2 Bullpup right-side hooked charging handle
StaticMesh (KFVRBullpupHandle.lwo) for KFVRWeaponVisual's virtual charging handle.

Coordinates are authored in centimetres (1 unit = 1 cm) in Bullpup model space
relative to SlideLocal = (44.0, 6.4, -21.0) at DrawScale = Visual.DrawScale * 3.0:
  +X = forward toward muzzle
  +Y = right (outboard from right receiver wall)
  +Z = up
Skin uses the parkerized blued-steel quadrant [0.04..0.46, 0.04..0.68] of
KFVRDroppedMagTex so zero extra texture memory is needed.
"""
import math
import pathlib
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / 'unrealscript/KFVRGameplay/Models/KFVRBullpupHandle.lwo'


class HandleMesh:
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

    def loft_y(self, rings, uv_rect):
        """Loft a sequence of closed loops ordered along +Y (rings CCW in XZ plane -> outward normal)."""
        u0, v0, u1, v1 = uv_rect
        nr = len(rings)
        nc = len(rings[0])
        grid = []
        for r in range(nr):
            ut = r / max(1, nr - 1)
            row = []
            for j in range(nc + 1):
                vt = j / nc
                row.append(self.v(rings[r][j % nc], (u0 + ut * (u1 - u0), v0 + vt * (v1 - v0))))
            grid.append(row)
        for r in range(nr - 1):
            for j in range(nc):
                # Ring ordered CCW in (X,Z) looking from -Y toward +Y -> outward normal
                self.quad(grid[r][j], grid[r + 1][j], grid[r + 1][j + 1], grid[r][j + 1])

        # Cap start (-Y) and end (+Y)
        def cap(ring, flip):
            cx = sum(p[0] for p in ring) / nc
            cy = sum(p[1] for p in ring) / nc
            cz = sum(p[2] for p in ring) / nc
            ci = self.v((cx, cy, cz), ((u0 + u1) * 0.5, (v0 + v1) * 0.5))
            ring_i = [self.v(p, (u0 + 0.25 * (u1 - u0), v0 + 0.25 * (v1 - v0))) for p in ring]
            for j in range(nc):
                a, b = ring_i[j], ring_i[(j + 1) % nc]
                if flip:
                    self.tris.append((ci, b, a))
                else:
                    self.tris.append((ci, a, b))

        cap(rings[0], flip=False)
        cap(rings[-1], flip=True)


def chamfer_xz(cx, cy, cz, hx, hz, ch=0.14):
    """8-vertex chamfered rectangle in (X, Z) plane at constant Y (CCW from -Y)."""
    pts = [
        (hx, -hz + ch),
        (hx - ch, -hz),
        (-hx + ch, -hz),
        (-hx, -hz + ch),
        (-hx, hz - ch),
        (-hx + ch, hz),
        (hx - ch, hz),
        (hx, hz - ch),
    ]
    return [(cx + x, cy, cz + z) for (x, z) in pts]


def build_bullpup_handle():
    m = HandleMesh()
    steel = (0.04, 0.04, 0.46, 0.66)

    # 1. Carrier foot tucked flush inside right-side ejection port slot (Y = -1.3 .. +0.3 cm)
    carrier = [
        chamfer_xz(-0.2, -1.30, 0.0, 2.10, 0.58, 0.14),
        chamfer_xz(-0.2,  0.30, 0.0, 2.10, 0.58, 0.14),
    ]
    m.loft_y(carrier, steel)

    # 2. Iconic L85A2 swept/hooked cocking handle extending outboard (+Y = 0.2 .. +3.2 cm),
    #    curving smoothly rearward (-X) and slightly downward (-Z) into a tactile finger-hook lobe!
    hook_rings = [
        chamfer_xz( 0.00, 0.20,  0.00, 0.72, 0.48, 0.12),
        chamfer_xz(-0.15, 1.05, -0.08, 0.68, 0.46, 0.12),
        chamfer_xz(-0.48, 1.90, -0.24, 0.76, 0.54, 0.14),
        chamfer_xz(-0.92, 2.65, -0.44, 0.90, 0.66, 0.16),
        chamfer_xz(-1.18, 3.15, -0.56, 0.82, 0.60, 0.18),
        chamfer_xz(-1.26, 3.35, -0.60, 0.56, 0.42, 0.14),
    ]
    m.loft_y(hook_rings, steel)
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

    image = (
        sub('IMAP', name_z('1') + sub('CHAN', b'COLR'))
        + sub('PROJ', be('H', 5))
        + sub('VMAP', name_z('UVTexture'))
    )
    surface = (
        name_z('HandleMat')
        + name_z('')
        + sub('COLR', be('fffH', 1.0, 1.0, 1.0, 0))
        + sub('SMAN', be('f', math.radians(42.0)))
        + sub('BLOK', image)
    )
    body = (
        b'LWO2'
        + chunk('TAGS', name_z('HandleMat'))
        + chunk('LAYR', be('HHfff', 0, 0, 0.0, 0.0, 0.0) + name_z(name_str))
        + chunk('PNTS', pnts)
        + chunk('VMAP', b'TXUV' + be('H', 2) + name_z('UVTexture') + vmap_rows)
        + chunk('POLS', pols)
        + chunk('PTAG', ptag)
        + chunk('SURF', surface)
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(chunk('FORM', body))


def main():
    mb = build_bullpup_handle()
    export_lwo2(mb, OUT, 'KFVRBullpupHandle')
    print(f'Wrote {OUT.name}: {len(mb.verts)} verts, {len(mb.tris)} tris, {OUT.stat().st_size} bytes')


if __name__ == '__main__':
    main()
