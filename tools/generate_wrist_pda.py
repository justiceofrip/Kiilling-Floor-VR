"""Generate the chunky rugged outside-wrist tactical PDA 3D model (KFVRWristPDA.lwo),
its 512x512 tactical polymer/strap/keycap texture (KFVRWristPDATex.tga), the
translucent Rig Edit grab-zone sphere (KFVRZoneSphere.lwo), and distinct tactile
PDA audio cues (KFVRPdaClick.wav for physical bezel buttons, KFVRPdaBeep.wav for
touchscreen presses).

Coordinate system matches KFVRStatusPanel.lwo 1:1 (so both share the exact same
DisplayWidthMetres / 100.0 DrawScale and actor origin):
  Screen plane:  X = 0.0
  Screen width:  Y in [-50.0, +50.0]   (+Y = RightAxis, -Y = screen +U left->right)
  Screen height: Z in [-25.0, +25.0]   (+Z = screen top V=0, -Z = screen bottom V=1)
  At DisplayWidthMetres = 0.105 m:
    Screen size:  10.5 cm wide x 5.25 cm tall
    PDA casing:   13.0 cm wide x 9.0 cm tall x 1.9 cm thick (chunky rugged tactical PDA!)
    5 raised physical hardware buttons along lower chin at Z = -34.5, Y = +40, +20, 0, -20, -40!
    Curved wrap-around wrist strap hugs back of forearm behind X = -14 .. -56.

Live-verified UE2 LWO2 & TGA conventions:
  - Emit LWO (ux, +uz, -uy) with unflipped (a, b, c) triangle winding -> solid outward faces.
  - Write standard bottom-left 24-bit TGA (descriptor 0x00, vertical flip before BGR).
"""
import argparse
import math
import pathlib
import struct
import wave
try:
    import numpy as np
    from PIL import Image, ImageDraw
except ImportError:
    np = None
    Image = None
    ImageDraw = None

ROOT = pathlib.Path(__file__).resolve().parents[1]
PDA_LWO = ROOT / 'unrealscript/KFVRGameplay/Models/KFVRWristPDA.lwo'
PDA_TGA = ROOT / 'unrealscript/KFVRGameplay/Textures/KFVRWristPDATex.tga'
SPHERE_LWO = ROOT / 'unrealscript/KFVRGameplay/Models/KFVRZoneSphere.lwo'
CLICK_WAV = ROOT / 'unrealscript/KFVRGameplay/Sounds/KFVRPdaClick.wav'
BEEP_WAV = ROOT / 'unrealscript/KFVRGameplay/Sounds/KFVRPdaBeep.wav'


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

    def add_quad(self, a, b, c, d, flip=False):
        if flip:
            self.add_tri(a, c, b)
            self.add_tri(a, d, c)
        else:
            self.add_tri(a, b, c)
            self.add_tri(a, c, d)

    def add_box(self, x0, x1, y0, y1, z0, z1, uv_rect, bevel=0.0):
        """Add an outward-facing box or beveled box in Unreal (X,Y,Z) coordinates."""
        u0, v0, u1, v1 = uv_rect
        if bevel <= 0.0:
            # 6 distinct faces with proper outward normals & clean UVs
            faces = [
                # +X front
                ((x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)),
                # -X back
                ((x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1)),
                # +Y left-axis side
                ((x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1)),
                # -Y right-axis side
                ((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)),
                # +Z top
                ((x1, y0, z1), (x1, y1, z1), (x0, y1, z1), (x0, y0, z1)),
                # -Z bottom
                ((x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)),
            ]
            for p0, p1, p2, p3 in faces:
                i0 = self.add_vert(*p0, u0, v1)
                i1 = self.add_vert(*p1, u1, v1)
                i2 = self.add_vert(*p2, u1, v0)
                i3 = self.add_vert(*p3, u0, v0)
                self.add_quad(i0, i1, i2, i3)
            return

        # Beveled box via 4-ring loft along X (back -> back-inset -> front-inset -> front)
        b = min(bevel, (x1 - x0) * 0.42, (y1 - y0) * 0.42, (z1 - z0) * 0.42)
        cx, cy, cz = 0.5 * (x0 + x1), 0.5 * (y0 + y1), 0.5 * (z0 + z1)
        hx, hy, hz = 0.5 * (x1 - x0), 0.5 * (y1 - y0), 0.5 * (z1 - z0)

        def oct_ring(rx, ry, rz, xv):
            # 8-point chamfered rectangle in (Y,Z) at depth xv, CCW looking from +X
            dy = max(0.05, ry - b)
            dz = max(0.05, rz - b)
            return [
                (xv, cy - dy, cz - rz),
                (xv, cy + dy, cz - rz),
                (xv, cy + ry, cz - dz),
                (xv, cy + ry, cz + dz),
                (xv, cy + dy, cz + rz),
                (xv, cy - dy, cz + rz),
                (xv, cy - ry, cz + dz),
                (xv, cy - ry, cz - dz),
            ]

        rings = [
            oct_ring(hx, hy - b * 0.65, hz - b * 0.65, x0),
            oct_ring(hx, hy, hz, x0 + b * 0.85),
            oct_ring(hx, hy, hz, x1 - b * 0.85),
            oct_ring(hx, hy - b * 0.65, hz - b * 0.65, x1),
        ]
        # Stitch side rings
        for r in range(len(rings) - 1):
            r0, r1 = rings[r], rings[r + 1]
            v_a = v0 + (v1 - v0) * (r / (len(rings) - 1))
            v_b = v0 + (v1 - v0) * ((r + 1) / (len(rings) - 1))
            for k in range(8):
                kn = (k + 1) % 8
                u_a = u0 + (u1 - u0) * (k / 8.0)
                u_b = u0 + (u1 - u0) * ((k + 1) / 8.0)
                i0 = self.add_vert(*r0[k], u_a, v_a)
                i1 = self.add_vert(*r0[kn], u_b, v_a)
                i2 = self.add_vert(*r1[kn], u_b, v_b)
                i3 = self.add_vert(*r1[k], u_a, v_b)
                # Outward normal for CCW ring advancing along +X: flip=False!
                # (flip=True inverted all 48 beveled side walls inward, causing see-through PDA sides.)
                self.add_quad(i0, i1, i2, i3, flip=False)

        # Front (+X) cap
        front = rings[-1]
        fc = self.add_vert(x1, cy, cz, 0.5 * (u0 + u1), 0.5 * (v0 + v1))
        f_idx = [
            self.add_vert(p[0], p[1], p[2],
                          u0 + (u1 - u0) * ((p[1] - (cy - hy)) / max(0.01, 2 * hy)),
                          v1 - (v1 - v0) * ((p[2] - (cz - hz)) / max(0.01, 2 * hz)))
            for p in front
        ]
        for k in range(8):
            self.add_tri(fc, f_idx[k], f_idx[(k + 1) % 8])

        # Back (-X) cap
        back = rings[0]
        bc = self.add_vert(x0, cy, cz, 0.5 * (u0 + u1), 0.5 * (v0 + v1))
        b_idx = [
            self.add_vert(p[0], p[1], p[2],
                          u0 + (u1 - u0) * ((p[1] - (cy - hy)) / max(0.01, 2 * hy)),
                          v1 - (v1 - v0) * ((p[2] - (cz - hz)) / max(0.01, 2 * hz)))
            for p in back
        ]
        for k in range(8):
            self.add_tri(bc, b_idx[(k + 1) % 8], b_idx[k])

    def add_strap_loop(self, uv_rect):
        """Curved ergonomic wristwatch strap wrapping behind the PDA around a wrist."""
        u0, v0, u1, v1 = uv_rect
        # Cross-section in (X, Z) behind the PDA (100 LWO = DisplayWidthMetres = 11.2 cm, so 1 LWO = 1.12 mm).
        # With WristOutM = 4.7 cm, forearm centerline is at X = -42.0 LWO; real KF1 NativeHandArm sleeve
        # extends to ~3.7 cm (~33 LWO) on volar underside and sides -> inner 34.5 LWO (3.86 cm), outer 38.5 LWO!
        n_seg = 28
        y_half = 24.0
        cx, cz = -42.0, -1.0
        rx_out, rz_out = 38.5, 38.5
        thick = 4.0
        outer_pts = []
        inner_pts = []
        for i in range(n_seg + 1):
            t = i / n_seg
            ang = math.radians(32.0 + t * 296.0)  # 32 deg -> 328 deg (embeds solidly into PDA body at both lugs!)
            ca, sa = math.cos(ang), math.sin(ang)
            outer_pts.append((cx + rx_out * ca, cz + rz_out * sa))
            inner_pts.append((cx + (rx_out - thick) * ca, cz + (rz_out - thick) * sa))

        for i in range(n_seg):
            t0, t1 = i / n_seg, (i + 1) / n_seg
            va, vb = v0 + (v1 - v0) * t0, v0 + (v1 - v0) * t1
            ox0, oz0 = outer_pts[i]; ox1, oz1 = outer_pts[i + 1]
            ix0, iz0 = inner_pts[i]; ix1, iz1 = inner_pts[i + 1]
            # Outer face
            a = self.add_vert(ox0, -y_half, oz0, u0, va)
            b = self.add_vert(ox0, +y_half, oz0, u1, va)
            c = self.add_vert(ox1, +y_half, oz1, u1, vb)
            d = self.add_vert(ox1, -y_half, oz1, u0, vb)
            self.add_quad(a, b, c, d, flip=False)
            # Inner face
            a = self.add_vert(ix0, -y_half, iz0, u0, va)
            b = self.add_vert(ix0, +y_half, iz0, u1, va)
            c = self.add_vert(ix1, +y_half, iz1, u1, vb)
            d = self.add_vert(ix1, -y_half, iz1, u0, vb)
            self.add_quad(a, b, c, d, flip=True)
            # +Y edge (outward normal +Y requires flip=True)
            a = self.add_vert(ix0, +y_half, iz0, u0, va)
            b = self.add_vert(ox0, +y_half, oz0, u0 + 0.08 * (u1 - u0), va)
            c = self.add_vert(ox1, +y_half, oz1, u0 + 0.08 * (u1 - u0), vb)
            d = self.add_vert(ix1, +y_half, iz1, u0, vb)
            self.add_quad(a, b, c, d, flip=True)
            # -Y edge (outward normal -Y requires flip=True)
            a = self.add_vert(ox0, -y_half, oz0, u0, va)
            b = self.add_vert(ix0, -y_half, iz0, u0 + 0.08 * (u1 - u0), va)
            c = self.add_vert(ix1, -y_half, iz1, u0 + 0.08 * (u1 - u0), vb)
            d = self.add_vert(ox1, -y_half, oz1, u0, vb)
            self.add_quad(a, b, c, d, flip=True)

        # Closed watertight end caps at i=0 and i=n_seg
        ox0, oz0 = outer_pts[0]; ix0, iz0 = inner_pts[0]
        a = self.add_vert(ix0, -y_half, iz0, u0, v0)
        b = self.add_vert(ix0, +y_half, iz0, u1, v0)
        c = self.add_vert(ox0, +y_half, oz0, u1, v0 + 0.05 * (v1 - v0))
        d = self.add_vert(ox0, -y_half, oz0, u0, v0 + 0.05 * (v1 - v0))
        self.add_quad(a, b, c, d, flip=False)

        ox1, oz1 = outer_pts[-1]; ix1, iz1 = inner_pts[-1]
        a = self.add_vert(ox1, -y_half, oz1, u0, v1 - 0.05 * (v1 - v0))
        b = self.add_vert(ox1, +y_half, oz1, u1, v1 - 0.05 * (v1 - v0))
        c = self.add_vert(ix1, +y_half, iz1, u1, v1)
        d = self.add_vert(ix1, -y_half, iz1, u0, v1)
        self.add_quad(a, b, c, d, flip=False)


def build_pda_texture(size=512):
    rng = np.random.default_rng(2031)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    u = xx / size
    v = yy / size
    fine = rng.normal(0.0, 1.0, (size, size)).astype(np.float32)
    coarse = rng.normal(0.0, 1.0, (size // 8, size // 8)).astype(np.float32)
    coarse_f = (np.asarray(Image.fromarray(np.clip(coarse * 32 + 128, 0, 255).astype(np.uint8))
                           .resize((size, size), Image.BILINEAR), dtype=np.float32) - 128.0) / 32.0

    img = np.zeros((size, size, 3), dtype=np.float32)

    # Region 1 [u: 0..0.50, v: 0..0.50]: Matte rugged dark-slate tactical polymer casing
    poly_base = np.array([38.0, 42.0, 47.0], dtype=np.float32)
    lu = np.clip(u / 0.50, 0.0, 1.0); lv = np.clip(v / 0.50, 0.0, 1.0)
    edge = np.minimum(np.minimum(lu, 1.0 - lu), np.minimum(lv, 1.0 - lv))
    bevel_hi = np.exp(-np.abs(edge - 0.05) * 32.0) * 0.28
    grain = 1.0 + 0.045 * fine + 0.04 * coarse_f + bevel_hi
    reg1 = poly_base[None, None, :] * np.clip(grain, 0.45, 1.40)[:, :, None]

    # Region 2 [u: 0.50..1.00, v: 0..0.50]: Rubberized dark-charcoal grip bumpers + ribbing
    bu = np.clip((u - 0.50) / 0.50, 0.0, 1.0); bv = np.clip(v / 0.50, 0.0, 1.0)
    rib = np.sin(yy * 1.65) * 0.14
    bump_base = np.array([25.0, 28.0, 31.0], dtype=np.float32)
    reg2 = bump_base[None, None, :] * np.clip(1.0 + rib + 0.06 * fine + 0.03 * coarse_f, 0.40, 1.35)[:, :, None]

    # Region 3 [u: 0..0.50, v: 0.50..0.78]: Woven black-olive tactical wristwatch strap + stitch edge
    su = np.clip(u / 0.50, 0.0, 1.0); sv = np.clip((v - 0.50) / 0.28, 0.0, 1.0)
    weave = 0.09 * np.sin(xx * 1.8) * np.sin(yy * 1.8) + 0.05 * np.sin(yy * 2.5)
    strap_base = np.array([30.0, 33.0, 32.0], dtype=np.float32)
    reg3 = strap_base[None, None, :] * np.clip(1.0 + weave + 0.04 * fine, 0.45, 1.30)[:, :, None]
    st_dash = ((yy.astype(np.int32) // 4) % 2 == 0)
    st_line = ((np.abs(su - 0.12) < 0.012) | (np.abs(su - 0.88) < 0.012)) & st_dash
    reg3[st_line] = np.array([96.0, 94.0, 82.0], dtype=np.float32)

    # Region 4 [u: 0.50..1.00, v: 0.50..0.78]: Anodized gunmetal bezel trim + Horzine red accent strip
    au = np.clip((u - 0.50) / 0.50, 0.0, 1.0); av = np.clip((v - 0.50) / 0.28, 0.0, 1.0)
    brush = 0.07 * np.sin(xx * 0.9) + 0.035 * fine
    reg4 = np.array([58.0, 62.0, 68.0], dtype=np.float32)[None, None, :] * np.clip(1.0 + brush, 0.5, 1.35)[:, :, None]
    accent = (av > 0.78) & (av < 0.92)
    reg4[accent] = np.array([175.0, 28.0, 32.0], dtype=np.float32)

    # Region 5 [u: 0..1.00, v: 0.78..1.00]: Physical tactile hardware button keycap (dark metallic cap + edge sheen + LED pip)
    ku = np.clip(u, 0.0, 1.0); kv = np.clip((v - 0.78) / 0.22, 0.0, 1.0)
    k_edge = np.minimum(np.minimum(ku, 1.0 - ku), np.minimum(kv, 1.0 - kv))
    k_bevel = np.exp(-np.abs(k_edge - 0.08) * 26.0) * 0.55
    k_center = ((ku > 0.14) & (ku < 0.86) & (kv > 0.16) & (kv < 0.84)).astype(np.float32)
    reg5 = np.array([46.0, 50.0, 56.0], dtype=np.float32)[None, None, :] * np.clip(1.0 + k_bevel - 0.12 * k_center + 0.03 * fine, 0.45, 1.65)[:, :, None]
    # Crisp Horzine crimson indicator line along top edge of each physical button!
    led_bar = (ku > 0.24) & (ku < 0.76) & (kv > 0.14) & (kv < 0.26)
    reg5[led_bar] = np.array([210.0, 44.0, 48.0], dtype=np.float32)

    # Assemble atlas
    m_top = v < 0.50
    m_mid = (v >= 0.50) & (v < 0.78)
    m_bot = v >= 0.78
    m_left = u < 0.50
    img[m_top & m_left] = reg1[m_top & m_left]
    img[m_top & (~m_left)] = reg2[m_top & (~m_left)]
    img[m_mid & m_left] = reg3[m_mid & m_left]
    img[m_mid & (~m_left)] = reg4[m_mid & (~m_left)]
    img[m_bot] = reg5[m_bot]

    out = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), mode='RGB')
    return out


def build_pda_mesh():
    mb = MeshBuilder()
    poly_uv = (0.02, 0.02, 0.48, 0.48)
    bump_uv = (0.52, 0.02, 0.98, 0.48)
    strap_uv = (0.02, 0.52, 0.48, 0.76)
    trim_uv = (0.52, 0.52, 0.98, 0.71)
    red_uv = (0.55, 0.72, 0.95, 0.76)
    key_uv = (0.04, 0.80, 0.96, 0.98)

    # 1. Chunky rugged main polymer chassis behind the recessed display (X: -14.5 .. -1.2)
    #    Width Y: [-61, +61] (12.8 cm at 10.5cm screen), Height Z: [-42, +34] (8.0 cm + chin)
    mb.add_box(-14.5, -1.2, -61.0, 61.0, -42.0, 34.0, poly_uv, bevel=5.5)

    # 1b. Solid dark powered-off OLED glass backing directly behind screen plane (X = -1.4 .. -0.35)
    #     so when the display sleeps (turned away or not gazed at), the PDA shows sleek dark glass!
    mb.add_box(-1.4, -0.35, -50.8, 50.8, -25.8, 25.8, bump_uv, bevel=0.0)

    # 2. Raised protective front bezel frame around screen opening (Y: [-50.5,+50.5], Z: [-25.5,+25.5])
    #    Screen itself sits cleanly recessed at X = 0.0, behind front bezel lip at X = +2.4!
    # Top bezel wall + tactical sensor bar
    mb.add_box(-2.2, +2.6, -58.5, 58.5, +25.4, +33.5, bump_uv, bevel=1.8)
    # Left & Right ruggedized side armor rails
    mb.add_box(-2.6, +2.6, +50.4, +61.5, -40.0, +33.0, bump_uv, bevel=2.0)
    mb.add_box(-2.6, +2.6, -61.5, -50.4, -40.0, +33.0, bump_uv, bevel=2.0)
    # Bottom button-chin housing below screen (Z: -43.0 .. -25.4)
    mb.add_box(-2.2, +2.2, -57.0, +57.0, -43.0, -25.4, poly_uv, bevel=2.0)

    # 3. Four chunky corner shock bumpers (signature rugged tactical computer silhouette!)
    for sy in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            yc = sy * 58.0
            zc = 31.5 if sz > 0 else -40.0
            mb.add_box(-14.8, +3.2, yc - 6.0, yc + 6.0, zc - 5.5, zc + 5.5, bump_uv, bevel=2.2)

    # 4. Metallic inner screen trim frame + top Horzine crimson status bar + sensor bump
    mb.add_box(-1.6, +1.0, -51.8, +51.8, +25.0, +26.8, trim_uv, bevel=0.4)
    mb.add_box(-1.6, +1.0, -51.8, +51.8, -26.8, -25.0, trim_uv, bevel=0.4)
    mb.add_box(-1.6, +1.0, +50.0, +51.8, -26.8, +26.8, trim_uv, bevel=0.4)
    mb.add_box(-1.6, +1.0, -51.8, -50.0, -26.8, +26.8, trim_uv, bevel=0.4)
    # Top Horzine crimson LED strip + recessed sensor lens
    mb.add_box(+2.0, +3.1, -18.0, +18.0, +28.4, +30.6, red_uv, bevel=0.3)
    mb.add_box(-10.0, +2.2, -26.0, +26.0, +33.0, +36.2, bump_uv, bevel=1.2)
    # Side power/volume rocker ribs on +Y and -Y flanks
    for sy in (-1.0, 1.0):
        x0, x1 = -10.5, -3.5
        y0, y1 = (60.8, 63.6) if sy > 0 else (-63.6, -60.8)
        mb.add_box(x0, x1, y0, y1, -14.0, +14.0, trim_uv, bevel=0.8)

    # 5. FIVE DISTINCT RAISED PHYSICAL HARDWARE BEZEL BUTTONS along bottom chin!
    #    Centered at Y = +40, +20, 0, -20, -40 (matching U = 0.10, 0.30, 0.50, 0.70, 0.90!)
    #    Z = -34.5 (proud at X = +1.8 .. +4.6 so finger presses real sculpted physical keys!)
    for idx in range(5):
        cy = 40.0 - idx * 20.0
        # Recessed key well bezel
        mb.add_box(+1.2, +2.5, cy - 8.6, cy + 8.6, -40.2, -28.8, bump_uv, bevel=0.6)
        # Raised beveled physical hardware button cap!
        mb.add_box(+2.0, +4.7, cy - 7.4, cy + 7.4, -39.0, -30.0, key_uv, bevel=1.3)

    # 6. Rear curved cushion pad + strap lugs + wrap-around black nylon/TPU wrist strap + under-wrist buckle!
    mb.add_box(-16.5, -13.5, -48.0, +48.0, -30.0, +24.0, bump_uv, bevel=2.5)
    # Rugged rear watch-band lug brackets connecting body seamlessly to strap
    mb.add_box(-21.0, -11.5, -27.5, +27.5, +15.0, +24.0, trim_uv, bevel=1.5)
    mb.add_box(-21.0, -11.5, -27.5, +27.5, -31.0, -22.0, trim_uv, bevel=1.5)
    mb.add_strap_loop(strap_uv)
    # Rugged under-wrist polymer clasp buckle at X = -58.5
    mb.add_box(-61.5, -55.0, -25.5, +25.5, -13.5, +5.5, trim_uv, bevel=1.8)

    return mb


def build_zone_sphere_mesh(radius=100.0, rings=8, segs=16):
    """Lightweight smooth UV sphere (radius=100 UU = 1.0 m at DrawScale=Units/100)
    for live resizable grab-zone bubbles in Rig Edit Mode."""
    mb = MeshBuilder()
    # Grid of vertices from south pole to north pole
    grid = []
    for r in range(rings + 1):
        v = r / rings
        phi = -0.5 * math.pi + v * math.pi
        cp, sp = math.cos(phi), math.sin(phi)
        row = []
        for s in range(segs + 1):
            u = s / segs
            theta = u * 2.0 * math.pi
            x = radius * cp * math.cos(theta)
            y = radius * cp * math.sin(theta)
            z = radius * sp
            row.append(mb.add_vert(x, y, z, u, v))
        grid.append(row)
    for r in range(rings):
        for s in range(segs):
            a = grid[r][s]
            b = grid[r][s + 1]
            c = grid[r + 1][s + 1]
            d = grid[r + 1][s]
            if r > 0:
                mb.add_tri(a, b, c)
            if r < rings - 1:
                mb.add_tri(a, c, d)
    return mb


def write_tga_24(img, path):
    rgb = np.asarray(img.convert('RGB'), dtype=np.uint8)
    h, w, _ = rgb.shape
    # UE2 ucc.exe TGA importer always reads standard bottom-left origin (descriptor 0x00)!
    bgr = rgb[::-1, :, ::-1]
    header = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, w, h, 24, 0x00)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + bgr.tobytes())


def export_lwo2(mb, path, surf_name='PDAMaterial', layer_name='WristPDA'):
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

    # Verified live in KillingFloor.exe: LightWave (ux, uz, -uy) -> Unreal (ux, uy, uz), unflipped tris!
    pnts = b''.join(be('fff', ux, uz, -uy) for (ux, uy, uz) in mb.verts)
    vmap_rows = b''.join(vx(i) + be('ff', u, 1.0 - v) for i, (u, v) in enumerate(mb.uvs))
    pols = b'FACE' + b''.join(be('H', 3) + vx(a) + vx(b) + vx(c) for (a, b, c) in mb.tris)
    ptag = b'SURF' + b''.join(vx(i) + be('H', 0) for i in range(len(mb.tris)))

    image = sub('IMAP', name_z('1') + sub('CHAN', b'COLR')) + sub('PROJ', be('H', 5)) + sub('VMAP', name_z('UVTexture'))
    surface = (
        name_z(surf_name) + name_z('') +
        sub('COLR', be('fffH', 1.0, 1.0, 1.0, 0)) +
        sub('SMAN', be('f', math.radians(48.0))) +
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


def write_wav_mono16(samples, path, sr=22050):
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = np.clip(samples * 32767.0, -32767, 32767).astype(np.int16)
    with wave.open(str(path), 'wb') as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())


def generate_sounds():
    sr = 22050
    rng = np.random.default_rng(77)

    # 1. Crisp physical dome-switch mechanical button CLICK (56 ms)
    n_click = int(sr * 0.056)
    t = np.arange(n_click, dtype=np.float32) / sr
    # Sharp contact transient (2.9 kHz + 5.2 kHz micro-switch snap)
    snap1 = np.exp(-t / 0.0022) * (0.65 * np.sin(2 * math.pi * 2900 * t) + 0.35 * np.sin(2 * math.pi * 5200 * t))
    # Damped rugged polymer casing thock (540 Hz -> 310 Hz)
    thock = np.exp(-t / 0.0065) * 0.55 * np.sin(2 * math.pi * (540 - 230 * (t / 0.056)) * t)
    # Filtered broadband mechanical transient burst
    noise = rng.normal(0.0, 1.0, n_click).astype(np.float32) * np.exp(-t / 0.0018) * 0.40
    # Subtle tactile snap-back click at t = 22 ms
    t2 = np.maximum(0.0, t - 0.022)
    mask2 = (t >= 0.022).astype(np.float32)
    snap2 = mask2 * np.exp(-t2 / 0.0018) * 0.32 * np.sin(2 * math.pi * 3400 * t2)
    click = snap1 + thock + noise + snap2
    click /= (np.max(np.abs(click)) + 1e-6)
    click *= 0.85
    write_wav_mono16(click, CLICK_WAV, sr)

    # 2. Subtle tactical PDA touchscreen BEEP (46 ms, soft-attack modern chime)
    n_beep = int(sr * 0.046)
    tb = np.arange(n_beep, dtype=np.float32) / sr
    env = np.minimum(tb / 0.004, 1.0) * np.exp(-np.maximum(0.0, tb - 0.006) / 0.015)
    # Gentle upward pitch glide 1650 Hz -> 1980 Hz with warm soft harmonic
    freq = 1650.0 + 330.0 * np.minimum(tb / 0.028, 1.0)
    phase = 2.0 * math.pi * np.cumsum(freq) / sr
    beep = env * (0.78 * np.sin(phase) + 0.16 * np.sin(2.0 * phase))
    beep /= (np.max(np.abs(beep)) + 1e-6)
    beep *= 0.52  # Subtle & crisp, never jarring!
    write_wav_mono16(beep, BEEP_WAV, sr)


def render_preview(mb, tex_img, out_png):
    tex = np.asarray(tex_img.convert('RGB'), dtype=np.float32)
    th, tw, _ = tex.shape
    verts = np.array(mb.verts, dtype=np.float32)
    uvs = np.array(mb.uvs, dtype=np.float32)
    tris = np.array(mb.tris, dtype=np.int32)
    v0, v1, v2 = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    vnorm = np.zeros_like(verts)
    for k in range(3):
        np.add.at(vnorm, tris[:, k], fn)
    vnorm /= (np.linalg.norm(vnorm, axis=1, keepdims=True) + 1e-8)

    views = [
        ('Front Watch Face', 18.0, 12.0),
        ('3/4 Rugged Profile', 48.0, 22.0),
        ('Side + Wrist Strap', 86.0, 10.0),
        ('Bottom Chin Buttons', 8.0, -34.0),
    ]
    W, H = 360, 360
    canvas = Image.new('RGB', (W * 2, H * 2), (24, 26, 30))
    center = np.array([-22.0, 0.0, -4.0], dtype=np.float32)

    for idx, (label, yaw_deg, pitch_deg) in enumerate(views):
        ya, pa = math.radians(yaw_deg), math.radians(pitch_deg)
        cam_dir = np.array([math.cos(pa) * math.cos(ya), math.cos(pa) * math.sin(ya), math.sin(pa)], dtype=np.float32)
        right = np.cross(np.array([0.0, 0.0, 1.0], dtype=np.float32), cam_dir)
        right /= (np.linalg.norm(right) + 1e-8)
        up = np.cross(cam_dir, right)
        cam_pos = center + cam_dir * 215.0
        rel = verts - cam_pos[None, :]
        cx, cy, cz = rel @ right, rel @ up, -(rel @ cam_dir)
        f = 420.0
        sx, sy = W * 0.5 + (cx / cz) * f, H * 0.5 - (cy / cz) * f
        color_buf = np.full((H, W, 3), (32.0, 35.0, 40.0), dtype=np.float32)
        z_buf = np.full((H, W), 1e9, dtype=np.float32)
        ld = cam_dir * 0.55 + right * 0.35 + up * 0.65
        ld /= np.linalg.norm(ld)

        for t_i in range(len(tris)):
            i0, i1, i2 = tris[t_i]
            fc = (verts[i0] + verts[i1] + verts[i2]) / 3.0
            if np.dot(fn[t_i], cam_pos - fc) <= 0.0:
                continue
            x0, y0, z0 = sx[i0], sy[i0], cz[i0]
            x1, y1, z1 = sx[i1], sy[i1], cz[i1]
            x2, y2, z2 = sx[i2], sy[i2], cz[i2]
            xmin = max(0, int(math.floor(min(x0, x1, x2))))
            xmax = min(W - 1, int(math.ceil(max(x0, x1, x2))))
            ymin = max(0, int(math.floor(min(y0, y1, y2))))
            ymax = min(H - 1, int(math.ceil(max(y0, y1, y2))))
            if xmin > xmax or ymin > ymax:
                continue
            denom = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
            if abs(denom) < 1e-6:
                continue
            inv_d = 1.0 / denom
            px = np.arange(xmin, xmax + 1, dtype=np.float32)[None, :] + 0.5
            py = np.arange(ymin, ymax + 1, dtype=np.float32)[:, None] + 0.5
            w0 = ((y1 - y2) * (px - x2) + (x2 - x1) * (py - y2)) * inv_d
            w1 = ((y2 - y0) * (px - x2) + (x0 - x2) * (py - y2)) * inv_d
            w2 = 1.0 - w0 - w1
            mask = (w0 >= -1e-4) & (w1 >= -1e-4) & (w2 >= -1e-4)
            if not np.any(mask):
                continue
            z_pix = w0 * z0 + w1 * z1 + w2 * z2
            sub_z = z_buf[ymin:ymax + 1, xmin:xmax + 1]
            vis = mask & (z_pix < sub_z)
            if not np.any(vis):
                continue
            sub_z[vis] = z_pix[vis]
            u_pix = w0[vis] * uvs[i0, 0] + w1[vis] * uvs[i1, 0] + w2[vis] * uvs[i2, 0]
            v_pix = w0[vis] * uvs[i0, 1] + w1[vis] * uvs[i1, 1] + w2[vis] * uvs[i2, 1]
            tx = np.clip((u_pix * (tw - 1)).astype(np.int32), 0, tw - 1)
            ty = np.clip((v_pix * (th - 1)).astype(np.int32), 0, th - 1)
            albedo = tex[ty, tx]
            nx = w0[vis] * vnorm[i0, 0] + w1[vis] * vnorm[i1, 0] + w2[vis] * vnorm[i2, 0]
            ny = w0[vis] * vnorm[i0, 1] + w1[vis] * vnorm[i1, 1] + w2[vis] * vnorm[i2, 1]
            nz = w0[vis] * vnorm[i0, 2] + w1[vis] * vnorm[i1, 2] + w2[vis] * vnorm[i2, 2]
            nl = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
            ndotl = np.clip((nx * ld[0] + ny * ld[1] + nz * ld[2]) / nl, 0.0, 1.0)
            lit = albedo * (0.42 + 0.88 * ndotl[:, None])
            color_buf[ymin:ymax + 1, xmin:xmax + 1][vis] = np.clip(lit, 0, 255)

        panel = Image.fromarray(color_buf.astype(np.uint8), mode='RGB')
        draw = ImageDraw.Draw(panel)
        draw.rectangle([6, 6, 195, 28], fill=(16, 18, 22))
        draw.text((12, 11), label, fill=(230, 226, 200))
        canvas.paste(panel, ((idx % 2) * W, (idx // 2) * H))

    out_png.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_png)


def audit_mesh_winding(mb):
    """Verify every closed sub-part has strictly positive signed volume (100% outward normals)."""
    # Group triangles by spatial sub-parts via shared vertex proximity (exact vertex positions)
    pos_to_canon = {}
    parent = {}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    def union(a, b):
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[ra] = rb

    for i, (x, y, z) in enumerate(mb.verts):
        key = (round(x, 3), round(y, 3), round(z, 3))
        if key not in pos_to_canon:
            pos_to_canon[key] = i
            parent[i] = i
        else:
            parent[i] = pos_to_canon[key]

    for a, b, c in mb.tris:
        union(a, b)
        union(b, c)

    comp_tris = {}
    for t_idx, (a, b, c) in enumerate(mb.tris):
        root = find(a)
        comp_tris.setdefault(root, []).append((a, b, c))

    bad_parts = []
    part_vols = []
    for root, tris in comp_tris.items():
        # Compute signed volume relative to component centroid
        cx = cy = cz = 0.0
        for a, b, c in tris:
            for idx in (a, b, c):
                vx, vy, vz = mb.verts[idx]
                cx += vx; cy += vy; cz += vz
        denom = 3.0 * len(tris)
        cx /= denom; cy /= denom; cz /= denom
        vol6 = 0.0
        for a, b, c in tris:
            ax, ay, az = mb.verts[a][0] - cx, mb.verts[a][1] - cy, mb.verts[a][2] - cz
            bx, by, bz = mb.verts[b][0] - cx, mb.verts[b][1] - cy, mb.verts[b][2] - cz
            dx, dy, dz = mb.verts[c][0] - cx, mb.verts[c][1] - cy, mb.verts[c][2] - cz
            # det([a, b, d]) = a . (b x d)
            vol6 += ax * (by * dz - bz * dy) + ay * (bz * dx - bx * dz) + az * (bx * dy - by * dx)
        vol = vol6 / 6.0
        part_vols.append((len(tris), vol))
        if vol <= 0.0:
            bad_parts.append((root, len(tris), vol))
    return part_vols, bad_parts


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument('--lwo-only', action='store_true', help='Regenerate LWO meshes only (no numpy/PIL required)')
    ap.add_argument('preview_dir', nargs='?', default=None)
    args = ap.parse_args(argv)

    pda = build_pda_mesh()
    part_vols, bad_parts = audit_mesh_winding(pda)
    assert not bad_parts, f'Inverted winding detected on PDA parts: {bad_parts}'
    export_lwo2(pda, PDA_LWO, 'PDAMaterial', 'WristPDA')
    sphere = build_zone_sphere_mesh(100.0, rings=8, segs=16)
    export_lwo2(sphere, SPHERE_LWO, 'ZoneMaterial', 'ZoneSphere')
    print(f'Wrote {PDA_LWO.name}: {len(pda.verts)} verts, {len(pda.tris)} tris ({PDA_LWO.stat().st_size} bytes) '
          f'[winding audit PASS: {len(part_vols)}/{len(part_vols)} solid components outward!]')
    print(f'Wrote {SPHERE_LWO.name}: {len(sphere.verts)} verts, {len(sphere.tris)} tris ({SPHERE_LWO.stat().st_size} bytes)')
    if args.lwo_only:
        return
    if np is None or Image is None:
        raise RuntimeError('numpy and PIL are required for texture/audio regeneration; pass --lwo-only for LWO meshes.')
    tex = build_pda_texture(512)
    write_tga_24(tex, PDA_TGA)
    generate_sounds()
    print(f'Wrote {PDA_TGA.name}: 512x512 TGA ({PDA_TGA.stat().st_size} bytes)')
    print(f'Wrote {CLICK_WAV.name} ({CLICK_WAV.stat().st_size} B) & {BEEP_WAV.name} ({BEEP_WAV.stat().st_size} B)')
    if args.preview_dir:
        pdir = pathlib.Path(args.preview_dir)
        render_preview(pda, tex, pdir / 'wrist_pda_preview.png')
        print(f'Saved preview: {pdir / "wrist_pda_preview.png"}')


if __name__ == '__main__':
    main()
