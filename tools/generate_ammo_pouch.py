"""Author a high-detail, original 3D military MOLLE double-mag ammo pouch in LWO2
format with a custom 512x512 woven 1000D Cordura / PALS webbing / polymer buckle
diffuse texture (24-bit TGA) for KFVRGameplay.u.

Real-world dimensions (metres * 100 = centimetres / model units):
  Width  (Unreal Y): 13.8 cm  (-6.9 .. +6.9)
  Height (Unreal Z): 16.4 cm  (-8.0 .. +8.4)
  Depth  (Unreal X):  7.8 cm  (-3.4 .. +4.4)
  Front (+X) faces forward/outward away from the player's torso; Back (-X) hugs hip/vest.

LWO2 coordinate convention verified in generate_status_mesh.py:
  Installed UE2 LWO2 importer maps LightWave (lx, ly, lz) -> Unreal (lx, -lz, -ly).
  Therefore to land at Unreal (ux, uy, uz), we emit LightWave (ux, -uz, -uy).
"""
import math
import pathlib
import struct
import numpy as np
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[1]
MODEL_OUT = ROOT / 'unrealscript/KFVRGameplay/Models/KFVRAmmoPouch.lwo'
TEX_OUT = ROOT / 'unrealscript/KFVRGameplay/Textures/KFVRAmmoPouchTex.tga'


# ---------------------------------------------------------------------------
# High-resolution 512x512 procedural military Cordura & hardware texture atlas
# ---------------------------------------------------------------------------
# Atlas layout (u in [0,1], v in [0,1] where v=0 is TOP of image, v=1 is BOTTOM):
#   [0.00..0.50, 0.00..0.55] : Main Pouch Body (1000D OD/Ranger Green Cordura + flap AO)
#   [0.50..1.00, 0.00..0.55] : Storm Flap (OD Cordura + edge piping + fine stitching + Velcro loop patch)
#   [0.00..0.50, 0.55..0.78] : MOLLE PALS Webbing & Compression Strap (Olive-Coyote ribbed twill + bar-tacks)
#   [0.50..1.00, 0.55..0.78] : Side Gussets & Rear Panel (Heavy ribbed nylon + elastic)
#   [0.00..0.50, 0.78..1.00] : Matte Gunmetal-Charcoal Fastex Polymer Buckle + Hypalon Pull-Tab
#   [0.50..0.75, 0.78..1.00] : Aged Brass Drain Grommets & Gunmetal Snap Caps
#   [0.75..1.00, 0.78..1.00] : Dark Shadowed Pouch Interior

def build_texture(size=512):
    rng = np.random.default_rng(1337)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    u = xx / size
    v = yy / size

    # Multi-scale organic fabric noise
    coarse = rng.normal(0.0, 1.0, (size // 10, size // 10)).astype(np.float32)
    coarse_img = Image.fromarray(np.clip((coarse * 36 + 128), 0, 255).astype(np.uint8)).resize((size, size), Image.BILINEAR)
    coarse_f = (np.asarray(coarse_img, dtype=np.float32) - 128.0) / 36.0

    med = rng.normal(0.0, 1.0, (size // 3, size // 3)).astype(np.float32)
    med_img = Image.fromarray(np.clip((med * 36 + 128), 0, 255).astype(np.uint8)).resize((size, size), Image.BILINEAR)
    med_f = (np.asarray(med_img, dtype=np.float32) - 128.0) / 36.0

    fine = rng.normal(0.0, 1.0, (size, size)).astype(np.float32)

    # 1000D Cordura ripstop basketweave
    wx = np.sin(xx * (math.pi * 0.90))
    wy = np.sin(yy * (math.pi * 0.90))
    weave = 0.55 * (wx * wy) + 0.30 * np.sin((xx + yy) * 0.75)
    ripstop = ((np.floor(xx) % 12 == 0) | (np.floor(yy) % 12 == 0)).astype(np.float32) * 0.25

    # Olive-drab / NATO Ranger Green base color (gritty tactical KF1 look)
    od_base = np.array([76.0, 86.0, 62.0], dtype=np.float32)

    # --- Region A: Main Pouch Body [u: 0..0.50, v: 0..0.55] ---
    # theta wraps -pi (back) -> -pi/2 (left side, lu=0.25) -> 0 (front center, lu=0.50) -> +pi/2 (right side, lu=0.75) -> +pi (back)
    lu = np.clip(u / 0.50, 0.0, 1.0)
    lv = np.clip(v / 0.55, 0.0, 1.0)
    shade = 1.0 + 0.075 * weave + 0.035 * ripstop + 0.055 * coarse_f + 0.030 * med_f + 0.022 * fine
    # Front-face wear & bottom field grime
    front_mask = np.exp(-((lu - 0.50) / 0.24) ** 2)
    bottom_grime = np.clip((lv - 0.68) / 0.32, 0.0, 1.0) * 0.16
    # Realistic soft AO shadow directly under the overhanging storm flap on the front face
    flap_shadow = front_mask * np.exp(-np.maximum(0.0, lv - 0.42) * 14.0) * (lv < 0.60) * 0.36
    # Subtle AO shadows behind the 3 horizontal front MOLLE webbing straps
    molle_ao = front_mask * (
        np.exp(-((lv - 0.62) / 0.048) ** 2) * 0.18 +
        np.exp(-((lv - 0.75) / 0.048) ** 2) * 0.18 +
        np.exp(-((lv - 0.88) / 0.048) ** 2) * 0.18
    )
    # Subtle vertical crease between the two side-by-side magazine cells
    center_crease = np.exp(-((lu - 0.50) / 0.020) ** 2) * 0.13
    # Light edge scuffing along the vertical pouch corners (lu ~ 0.30 and 0.70)
    corner_wear = (np.exp(-((lu - 0.30) / 0.025) ** 2) + np.exp(-((lu - 0.70) / 0.025) ** 2)) * 0.12
    body_luma = np.clip(shade + corner_wear - bottom_grime - flap_shadow - molle_ao - center_crease, 0.32, 1.32)
    body = od_base[None, None, :] * body_luma[:, :, None]
    # Crisp thin side-seam piping & stitching at left/right flanks (lu = 0.275 and 0.725)
    stitch_dash_v = ((yy.astype(np.int32) // 2) % 2 == 0)
    flank_stitch = ((np.abs(lu - 0.275) < 0.004) | (np.abs(lu - 0.725) < 0.004)) & stitch_dash_v
    body[flank_stitch] = np.array([122.0, 120.0, 92.0], dtype=np.float32)

    # --- Region B: Storm Flap [u: 0.50..1.00, v: 0..0.55] ---
    fu = np.clip((u - 0.50) / 0.50, 0.0, 1.0)
    fv = np.clip(v / 0.55, 0.0, 1.0)
    flap_base = np.array([82.0, 92.0, 66.0], dtype=np.float32)
    flap_shade = 1.0 + 0.080 * weave + 0.035 * ripstop + 0.050 * coarse_f + 0.028 * med_f + 0.022 * fine
    # Natural top crest highlight & slight wear along curved front top fold (fv ~ 0.24..0.46)
    crest_hi = np.exp(-((fv - 0.34) / 0.14) ** 2) * 0.14
    flap = flap_base[None, None, :] * np.clip(flap_shade + crest_hi, 0.45, 1.35)[:, :, None]

    # Heavy olive-charcoal woven edge-binding tape hugging outer flap border
    f_edge = np.minimum(np.minimum(fu, 1.0 - fu), np.minimum(fv, 1.0 - fv))
    is_binding = f_edge < 0.052
    bind_rib = 1.0 + 0.07 * np.sin((xx - yy) * 1.3) + 0.03 * fine
    binding_col = np.array([48.0, 54.0, 42.0], dtype=np.float32) * bind_rib[:, :, None]
    flap = np.where(is_binding[:, :, None], binding_col, flap)

    # Fine, crisp single-pixel military nylon stitch line right inside the binding tape!
    st_x = ((xx.astype(np.int32) // 3) % 2 == 0)
    st_y = ((yy.astype(np.int32) // 3) % 2 == 0)
    h_border_st = ((np.abs(fv - 0.060) < 0.004) | (np.abs(fv - 0.940) < 0.004)) & (fu >= 0.060) & (fu <= 0.940) & st_x
    v_border_st = ((np.abs(fu - 0.060) < 0.004) | (np.abs(fu - 0.940) < 0.004)) & (fv >= 0.060) & (fv <= 0.940) & st_y
    flap[h_border_st | v_border_st] = np.array([128.0, 124.0, 94.0], dtype=np.float32)

    # Subtle matte tactical Velcro loop patch panel on the upper-front face of the flap (fv = 0.56..0.76)
    in_velcro = (fu > 0.16) & (fu < 0.84) & (fv > 0.56) & (fv < 0.76)
    velcro_tex = np.array([60.0, 66.0, 49.0], dtype=np.float32) * (1.0 + 0.13 * fine + 0.05 * med_f)[:, :, None]
    flap = np.where(in_velcro[:, :, None], velcro_tex, flap)
    vh_st = ((np.abs(fv - 0.565) < 0.004) | (np.abs(fv - 0.755) < 0.004)) & (fu >= 0.16) & (fu <= 0.84) & st_x
    vv_st = ((np.abs(fu - 0.165) < 0.004) | (np.abs(fu - 0.835) < 0.004)) & (fv >= 0.56) & (fv <= 0.76) & st_y
    flap[vh_st | vv_st] = np.array([116.0, 114.0, 86.0], dtype=np.float32)

    # Soft cast shadow down the center of the flap underneath the vertical compression strap
    strap_ao = np.exp(-((fu - 0.50) / 0.12) ** 2) * (fv > 0.25) * 0.26
    flap *= (1.0 - strap_ao[:, :, None])

    # --- Region C: MOLLE PALS Webbing & Compression Straps [u: 0..0.50, v: 0.55..0.78] ---
    mu = np.clip(u / 0.50, 0.0, 1.0)
    mv = np.clip((v - 0.55) / 0.23, 0.0, 1.0)
    # Contrast military coyote-olive heavy ribbed nylon webbing
    web_base = np.array([96.0, 94.0, 68.0], dtype=np.float32)
    rib_v = np.sin(yy * 2.1) * 0.10 + np.sin(xx * 0.85) * 0.035
    edge_rib = ((mv < 0.08) | (mv > 0.92)).astype(np.float32) * (-0.18)
    web_luma = np.clip(1.0 + rib_v + edge_rib + 0.04 * coarse_f + 0.022 * fine, 0.45, 1.32)
    web = web_base[None, None, :] * web_luma[:, :, None]
    # Crisp reinforced vertical bar-tack stitch columns at MOLLE loop dividers
    for bx in (0.045, 0.34, 0.66, 0.955):
        in_bar = (np.abs(mu - bx) < 0.013) & (mv > 0.12) & (mv < 0.88)
        zigzag = ((yy.astype(np.int32) % 2) == 0)
        web[in_bar & zigzag] = np.array([144.0, 138.0, 104.0], dtype=np.float32)
        web[in_bar & (~zigzag)] = np.array([62.0, 60.0, 46.0], dtype=np.float32)

    # --- Region D: Side Gussets & Rear Loops [u: 0.50..1.00, v: 0.55..0.78] ---
    gu = np.clip((u - 0.50) / 0.50, 0.0, 1.0)
    gus_base = np.array([62.0, 70.0, 50.0], dtype=np.float32)
    elastic_ribs = np.sin(xx * 1.5) * 0.09 + 0.04 * weave + 0.04 * coarse_f + 0.022 * fine
    gus_edge = np.minimum(gu, 1.0 - gu)
    gus_ao = np.exp(-gus_edge * 12.0) * 0.22
    gus = gus_base[None, None, :] * np.clip(1.0 + elastic_ribs - gus_ao, 0.42, 1.28)[:, :, None]

    # --- Region E: Matte Gunmetal-Charcoal Fastex Polymer Buckle + Pull-Tab [u: 0..0.50, v: 0.78..1.00] ---
    bu = np.clip(u / 0.50, 0.0, 1.0)
    bv = np.clip((v - 0.78) / 0.22, 0.0, 1.0)
    buck_base = np.array([48.0, 50.0, 52.0], dtype=np.float32)
    b_edge = np.minimum(np.minimum(bu, 1.0 - bu), np.minimum(bv, 1.0 - bv))
    bevel_hi = np.exp(-np.abs(b_edge - 0.065) * 28.0) * 0.42
    # Center recessed slot visual detail + side knurling
    center_recess = ((bu > 0.34) & (bu < 0.66) & (bv > 0.28) & (bv < 0.72)).astype(np.float32) * (-0.16)
    knurl = (((bu < 0.22) | (bu > 0.78)) & (bv > 0.18) & (bv < 0.82)).astype(np.float32) * np.sin(yy * 2.4) * 0.20
    buck_luma = np.clip(1.0 + bevel_hi + center_recess + knurl + 0.04 * fine + 0.03 * med_f, 0.38, 1.55)
    buck = buck_base[None, None, :] * buck_luma[:, :, None]

    # --- Region F: Aged Brass Grommets & Gunmetal Snap Caps [u: 0.50..0.75, v: 0.78..1.00] ---
    ru = np.clip((u - 0.50) / 0.25, 0.0, 1.0)
    rv = np.clip((v - 0.78) / 0.22, 0.0, 1.0)
    rad = np.hypot(ru - 0.5, rv - 0.5)
    brass_base = np.array([138.0, 118.0, 68.0], dtype=np.float32)
    ring_hi = np.exp(-((rad - 0.30) / 0.12) ** 2) * 0.32
    hole_dark = (rad < 0.16).astype(np.float32) * 0.72
    brass = brass_base[None, None, :] * np.clip(0.84 + ring_hi - hole_dark + 0.04 * fine, 0.18, 1.32)[:, :, None]

    # --- Region G: Dark Shadowed Pouch Interior [u: 0.75..1.00, v: 0.78..1.00] ---
    interior = np.array([20.0, 22.0, 17.0], dtype=np.float32) * (1.0 + 0.06 * weave + 0.04 * fine)[:, :, None]

    img = np.zeros((size, size, 3), dtype=np.float32)
    m_a = (u < 0.50) & (v < 0.55)
    m_b = (u >= 0.50) & (v < 0.55)
    m_c = (u < 0.50) & (v >= 0.55) & (v < 0.78)
    m_d = (u >= 0.50) & (v >= 0.55) & (v < 0.78)
    m_e = (u < 0.50) & (v >= 0.78)
    m_f = (u >= 0.50) & (u < 0.75) & (v >= 0.78)
    m_g = (u >= 0.75) & (v >= 0.78)

    img = np.where(m_a[:, :, None], body, img)
    img = np.where(m_b[:, :, None], flap, img)
    img = np.where(m_c[:, :, None], web, img)
    img = np.where(m_d[:, :, None], gus, img)
    img = np.where(m_e[:, :, None], buck, img)
    img = np.where(m_f[:, :, None], brass, img)
    img = np.where(m_g[:, :, None], interior, img)

    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), mode='RGB')


def write_tga_24(pil_img, path):
    """Write an uncompressed 24-bit bottom-left TGA (UE2 ucc.exe always reads TGA bottom-up)."""
    w, h = pil_img.size
    rgb = np.asarray(pil_img.convert('RGB'), dtype=np.uint8)
    # Flip rows vertically for bottom-left TGA origin (descriptor 0x00) and swap RGB -> BGR
    bgr = rgb[::-1, :, ::-1].copy()
    header = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, w, h, 24, 0x00)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + bgr.tobytes())


# ---------------------------------------------------------------------------
# Sculpted 3D Geometry Builder (Unreal coords: +X front, +Y right, +Z up, cm)
# Winding invariant: for EVERY triangle (a, b, c), (vb - va) x (vc - va) points OUTWARD!
# ---------------------------------------------------------------------------
class MeshBuilder:
    def __init__(self):
        self.verts = []
        self.uvs = []
        self.tris = []

    def add_v(self, p, uv):
        idx = len(self.verts)
        self.verts.append((float(p[0]), float(p[1]), float(p[2])))
        self.uvs.append((float(uv[0]), float(uv[1])))
        return idx

    def add_quad(self, a, b, c, d):
        self.tris.append((a, b, c))
        self.tris.append((a, c, d))

    def add_grid(self, grid_pts, grid_uvs, flip=False):
        """Add an (nr x nc) surface patch.
        Note: (r,c)->(r,c+1) is dc; (r,c)->(r+1,c) is dr.
        flip=False gives normal along (dc x dr); flip=True gives normal along (dr x dc)!
        """
        nr = len(grid_pts)
        nc = len(grid_pts[0])
        idxs = [[self.add_v(grid_pts[r][c], grid_uvs[r][c]) for c in range(nc)] for r in range(nr)]
        for r in range(nr - 1):
            for c in range(nc - 1):
                a, b = idxs[r][c], idxs[r][c + 1]
                d, e = idxs[r + 1][c], idxs[r + 1][c + 1]
                if flip:
                    self.add_quad(a, d, e, b)
                else:
                    self.add_quad(a, b, e, d)

    def add_beveled_box(self, cx, cy, cz, sx, sy, sz, bevel, uv_rect, rot_pitch_deg=0.0):
        u0, v0, u1, v1 = uv_rect
        hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
        bx = min(bevel, hx * 0.45)
        by = min(bevel, hy * 0.45)
        bz = min(bevel, hz * 0.45)
        pr = math.radians(rot_pitch_deg)
        cp, sp = math.cos(pr), math.sin(pr)

        def xform(x, y, z):
            rx = x * cp - z * sp
            rz = x * sp + z * cp
            return (cx + rx, cy + y, cz + rz)

        zs = [(-hz, 0.0, 0.72), (-hz + bz, 0.14, 1.0), (hz - bz, 0.86, 1.0), (hz, 1.0, 0.72)]

        def ring_xy(scale_xy):
            ax = hx - bx * (1.0 - scale_xy)
            ay = hy - by * (1.0 - scale_xy)
            ix = max(0.01, ax - bx * 0.85)
            iy = max(0.01, ay - by * 0.85)
            return [
                (ax, -iy), (ax, iy),
                (ix, ay), (-ix, ay),
                (-ax, iy), (-ax, -iy),
                (-ix, -ay), (ix, -ay),
            ]

        pts_grid, uvs_grid = [], []
        for z_val, vt, sc in zs:
            ring = ring_xy(sc)
            ring.append(ring[0])
            row_p, row_u = [], []
            for j, (px, py) in enumerate(ring):
                ut = j / (len(ring) - 1)
                row_p.append(xform(px, py, z_val))
                row_u.append((u0 + ut * (u1 - u0), v0 + (1.0 - vt) * (v1 - v0)))
            pts_grid.append(row_p)
            uvs_grid.append(row_u)
        self.add_grid(pts_grid, uvs_grid, flip=False)

        for cap_idx, is_top in ((0, False), (-1, True)):
            z_val = zs[cap_idx][0]
            ring = ring_xy(zs[cap_idx][2])
            c_idx = self.add_v(xform(0.0, 0.0, z_val), ((u0 + u1) * 0.5, (v0 + v1) * 0.5))
            r_idxs = []
            for px, py in ring:
                uu = u0 + (py / (2.0 * hy) + 0.5) * (u1 - u0)
                vv = v0 + (px / (2.0 * hx) + 0.5) * (v1 - v0)
                r_idxs.append(self.add_v(xform(px, py, z_val), (uu, vv)))
            n = len(r_idxs)
            for j in range(n):
                a, b = r_idxs[j], r_idxs[(j + 1) % n]
                if is_top:
                    self.tris.append((c_idx, a, b))
                else:
                    self.tris.append((c_idx, b, a))

    def add_cylinder_z(self, cx, cy, z0, z1, r_outer, r_inner, segs, uv_rect):
        u0, v0, u1, v1 = uv_rect
        uc, vc = (u0 + u1) * 0.5, (v0 + v1) * 0.5
        ru, rv = (u1 - u0) * 0.45, (v1 - v0) * 0.45
        for z_val, is_bot in ((z0, True), (z1, False)):
            ring_out, ring_in = [], []
            for j in range(segs):
                a = 2.0 * math.pi * j / segs
                ca, sa = math.cos(a), math.sin(a)
                ring_out.append(self.add_v((cx + r_outer * ca, cy + r_outer * sa, z_val), (uc + ru * ca, vc + rv * sa)))
                ring_in.append(self.add_v((cx + r_inner * ca, cy + r_inner * sa, z_val), (uc + ru * 0.45 * ca, vc + rv * 0.45 * sa)))
            for j in range(segs):
                jn = (j + 1) % segs
                if is_bot:
                    self.add_quad(ring_out[j], ring_in[j], ring_in[jn], ring_out[jn])
                else:
                    self.add_quad(ring_out[j], ring_out[jn], ring_in[jn], ring_in[j])
        b_ring, t_ring = [], []
        for j in range(segs + 1):
            a = 2.0 * math.pi * (j % segs) / segs
            ca, sa = math.cos(a), math.sin(a)
            b_ring.append(self.add_v((cx + r_outer * ca, cy + r_outer * sa, z0), (uc + ru * ca, vc + rv * sa)))
            t_ring.append(self.add_v((cx + r_outer * ca, cy + r_outer * sa, z1), (uc + ru * ca, vc + rv * sa)))
        for j in range(segs):
            self.add_quad(b_ring[j], b_ring[j + 1], t_ring[j + 1], t_ring[j])

    def add_stud_x(self, x_base, cy, cz, height_x, radius, segs, uv_rect):
        """Rounded metallic snap stud pointing along -X on the rear MOLLE straps."""
        u0, v0, u1, v1 = uv_rect
        uc, vc = (u0 + u1) * 0.5, (v0 + v1) * 0.5
        ru, rv = (u1 - u0) * 0.42, (v1 - v0) * 0.42
        x_tip = x_base - height_x
        c_idx = self.add_v((x_tip - 0.04, cy, cz), (uc, vc))
        r_base, r_tip = [], []
        for j in range(segs):
            a = 2.0 * math.pi * j / segs
            ca, sa = math.cos(a), math.sin(a)
            r_base.append(self.add_v((x_base, cy + radius * ca, cz + radius * sa), (uc + ru * ca, vc + rv * sa)))
            r_tip.append(self.add_v((x_tip, cy + radius * 0.85 * ca, cz + radius * 0.85 * sa), (uc + ru * 0.7 * ca, vc + rv * 0.7 * sa)))
        for j in range(segs):
            jn = (j + 1) % segs
            # Facing -X: (r_tip[j]-c) x (r_tip[jn]-c) -> -X when stepping CCW in (-Y, Z), i.e., (c, jn, j)
            self.tris.append((c_idx, r_tip[jn], r_tip[j]))
            self.add_quad(r_base[j], r_tip[j], r_tip[jn], r_base[jn])


def superellipse(theta, rx, ry, power=4.6):
    ca, sa = math.cos(theta), math.sin(theta)
    exp = 2.0 / power
    x = rx * math.copysign(abs(ca) ** exp, ca)
    y = ry * math.copysign(abs(sa) ** exp, sa)
    return x, y


def build_pouch_mesh():
    mb = MeshBuilder()

    # =========================================================================
    # 1. MAIN SCULPTED DOUBLE-MAG CORDURA POUCH BODY
    #    13.2 cm wide (Y), 6.2 cm deep (X), 15.2 cm tall (Z: -7.7 .. +7.4)
    # =========================================================================
    n_seg = 40
    z_rings = [
        (-7.75, 0.84, 0.82, 0.00),
        (-7.45, 0.96, 0.95, 0.05),
        (-6.75, 1.00, 1.00, 0.14),
        (-4.80, 1.03, 1.04, 0.30),
        (-2.20, 1.04, 1.05, 0.48),
        ( 0.60, 1.03, 1.04, 0.65),
        ( 3.40, 1.01, 1.02, 0.80),
        ( 5.80, 0.99, 0.99, 0.92),
        ( 7.10, 0.97, 0.96, 0.98),
        ( 7.40, 0.94, 0.93, 1.00),
    ]
    base_rx, base_ry = 3.05, 6.55

    def body_point(theta, z_val, sx, sy):
        x, y = superellipse(theta, base_rx * sx, base_ry * sy, power=4.8)
        # Subtle twin-mag front swell (two ergonomic magazine cells)
        if x > 0.4:
            twin = math.cos(y / base_ry * math.pi) ** 2
            cell_swell = 0.22 * math.sin(abs(y / base_ry) * math.pi)
            mid_val = max(0.0, 1.0 - abs(z_val) / 7.6)
            x += (cell_swell - 0.06 * twin) * mid_val
        # Flatten back face slightly to sit cleanly flush on hip/belt
        if x < -2.35:
            x = -2.35 + (x + 2.35) * 0.45
        return (x, y, z_val)

    pts_grid, uvs_grid = [], []
    for z_val, sx, sy, vt in z_rings:
        row_p, row_u = [], []
        for j in range(n_seg + 1):
            theta = -math.pi + (2.0 * math.pi * j / n_seg)
            p = body_point(theta, z_val, sx, sy)
            u = 0.01 + (j / n_seg) * 0.48
            v = 0.53 - vt * 0.50
            row_p.append(p)
            row_u.append((u, v))
        pts_grid.append(row_p)
        uvs_grid.append(row_u)
    # dc = CCW around +Z, dr = +Z -> dc x dr = outward! (flip=False)
    mb.add_grid(pts_grid, uvs_grid, flip=False)

    # Bottom cap (outward normal = -Z)
    bot_c = mb.add_v((0.0, 0.0, -7.82), (0.25, 0.51))
    bot_ring = []
    for j in range(n_seg):
        theta = -math.pi + (2.0 * math.pi * j / n_seg)
        p = body_point(theta, z_rings[0][0], z_rings[0][1], z_rings[0][2])
        bot_ring.append(mb.add_v(p, (0.25 + p[1] * 0.024, 0.48 + p[0] * 0.014)))
    for j in range(n_seg):
        mb.tris.append((bot_c, bot_ring[(j + 1) % n_seg], bot_ring[j]))

    # Dark recessed interior cavity at top mouth (subtle depth when glancing under flap sides)
    rim_outer, rim_inner, cavity_bot = [], [], []
    for j in range(n_seg + 1):
        theta = -math.pi + (2.0 * math.pi * j / n_seg)
        po = body_point(theta, 7.40, 0.94, 0.93)
        pi = (po[0] * 0.78, po[1] * 0.88, 7.34)
        pb = (po[0] * 0.74, po[1] * 0.85, 4.40)
        uu = 0.77 + (j / n_seg) * 0.20
        rim_outer.append(mb.add_v(po, (uu, 0.80)))
        rim_inner.append(mb.add_v(pi, (uu, 0.84)))
        cavity_bot.append(mb.add_v(pb, (uu, 0.96)))
    for j in range(n_seg):
        mb.add_quad(rim_outer[j], rim_outer[j + 1], rim_inner[j + 1], rim_inner[j])
        mb.add_quad(rim_inner[j], rim_inner[j + 1], cavity_bot[j + 1], cavity_bot[j])
    cav_c = mb.add_v((0.0, 0.0, 4.40), (0.87, 0.90))
    for j in range(n_seg):
        mb.tris.append((cav_c, cavity_bot[j], cavity_bot[j + 1]))
    mb.add_beveled_box(0.0, 0.0, 5.85, 4.2, 0.34, 2.6, 0.08, (0.78, 0.80, 0.96, 0.96))

    # =========================================================================
    # 2. SCULPTED DRAPED STORM FLAP (Curves smoothly OVER top and down front
    #    with generous clearance over body + classic beveled trapezoid tongue!)
    # =========================================================================
    flap_profile = [
        # (x, z, half_width_y, thickness, v_frac)
        (-2.82,  5.55, 6.45, 0.34, 0.00),
        (-2.82,  6.70, 6.62, 0.36, 0.09),
        (-2.22,  7.65, 6.76, 0.38, 0.18),
        (-0.75,  8.18, 6.84, 0.40, 0.28),
        ( 1.05,  8.16, 6.86, 0.40, 0.38),
        ( 2.68,  7.62, 6.84, 0.38, 0.48),
        ( 3.68,  6.55, 6.78, 0.38, 0.58),
        ( 3.92,  4.85, 6.66, 0.38, 0.69),
        ( 3.94,  2.75, 6.48, 0.38, 0.80),
        ( 3.86,  0.70, 6.10, 0.38, 0.90),
        ( 3.72, -0.70, 5.25, 0.38, 0.96),
        ( 3.62, -1.50, 3.95, 0.36, 1.00),
    ]
    n_fy = 18
    outer_pts, outer_uvs = [], []
    inner_pts, inner_uvs = [], []
    for k, (px, pz, hy, th, vf) in enumerate(flap_profile):
        k0 = max(0, k - 1)
        k1 = min(len(flap_profile) - 1, k + 1)
        tx = flap_profile[k1][0] - flap_profile[k0][0]
        tz = flap_profile[k1][1] - flap_profile[k0][1]
        tl = math.hypot(tx, tz) + 1e-6
        # Profile moves back->top->front->down (+X then -Z), so outward normal is (-tz, +tx)
        nx, nz = -tz / tl, tx / tl
        row_op, row_ou = [], []
        row_ip, row_iu = [], []
        for j in range(n_fy + 1):
            yf = -1.0 + 2.0 * (j / n_fy)
            y_val = yf * hy
            # Gentle superellipse-matched hug so outer flap NEVER clips into pouch front
            curve_back = (abs(yf) ** 4.2) * 0.44
            bulge = (1.0 - yf * yf) * 0.14
            chevron_drop = max(0.0, (vf - 0.82) / 0.18) * (1.0 - abs(yf)) * 0.50
            ox = px + nx * (th * 0.5 + bulge) - curve_back * max(0.0, nx)
            oz = pz + nz * (th * 0.5 + bulge) - chevron_drop
            ix = px - nx * (th * 0.5) - curve_back * max(0.0, nx)
            iz = pz - nz * (th * 0.5) - chevron_drop
            u_tex = 0.51 + (j / n_fy) * 0.48
            v_tex = 0.02 + vf * 0.51
            row_op.append((ox, y_val, oz))
            row_ou.append((u_tex, v_tex))
            row_ip.append((ix, y_val, iz))
            row_iu.append((u_tex, v_tex))
        outer_pts.append(row_op)
        outer_uvs.append(row_ou)
        inner_pts.append(row_ip)
        inner_uvs.append(row_iu)

    # IMPORTANT WINDING: dr advances (+X on top, -Z on front), dc advances (+Y).
    # dr x dc = (+X x +Y = +Z on top) and (-Z x +Y = +X on front) = OUTWARD!
    # Therefore outer_pts MUST use flip=True (dr x dc), inner_pts MUST use flip=False!
    mb.add_grid(outer_pts, outer_uvs, flip=True)
    mb.add_grid(inner_pts, inner_uvs, flip=False)

    # Stitch thick perimeter edge binding around ALL 4 borders of the storm flap with outward normals!
    nr_f = len(flap_profile)
    # Left border (j=0, outward = -Y): dr=(+X/-Z), dc=(outer->inner = -n) -> dc x dr = (-n x t) = -Y (flip=False)
    mb.add_grid([[outer_pts[r][0], inner_pts[r][0]] for r in range(nr_f)],
                [[(0.51, 0.02 + r / (nr_f - 1) * 0.51), (0.53, 0.02 + r / (nr_f - 1) * 0.51)] for r in range(nr_f)], flip=False)
    # Right border (j=n_fy, outward = +Y): flip=True
    mb.add_grid([[outer_pts[r][n_fy], inner_pts[r][n_fy]] for r in range(nr_f)],
                [[(0.97, 0.02 + r / (nr_f - 1) * 0.51), (0.99, 0.02 + r / (nr_f - 1) * 0.51)] for r in range(nr_f)], flip=True)
    # Bottom tongue edge (r=nr_f-1, outward = -Z): dr=(+Y), dc=(outer->inner = -X) -> dr x dc = (+Y x -X) = +Z -> flip=False gives -Z!
    mb.add_grid([[outer_pts[-1][c], inner_pts[-1][c]] for c in range(n_fy + 1)],
                [[(0.51 + c / n_fy * 0.48, 0.52), (0.51 + c / n_fy * 0.48, 0.54)] for c in range(n_fy + 1)], flip=False)
    # Back anchor edge (r=0, outward = -Z): dr=(+Y), dc=(outer->inner = +X) -> dr x dc = (+Y x +X) = -Z -> flip=True!
    mb.add_grid([[outer_pts[0][c], inner_pts[0][c]] for c in range(n_fy + 1)],
                [[(0.51 + c / n_fy * 0.48, 0.01), (0.51 + c / n_fy * 0.48, 0.03)] for c in range(n_fy + 1)], flip=True)

    # =========================================================================
    # 3. 3D RAISED PALS / MOLLE WEBBING STRAPS (3 rows on front lower body +
    #    flush side gusset loops!)
    # =========================================================================
    web_uv = (0.02, 0.56, 0.48, 0.77)

    def add_curved_molle_strap(z_center, height, x_lift, y_span, x_at_y_fn):
        n_c = 24
        zs = [z_center - height * 0.5, z_center + height * 0.5]
        f_pts, f_uvs = [], []
        b_pts, b_uvs = [], []
        for zi, zv in enumerate(zs):
            rp, ru = [], []
            bp, bu = [], []
            for j in range(n_c + 1):
                t = j / n_c
                yv = (-1.0 + 2.0 * t) * y_span
                bx = x_at_y_fn(yv, zv)
                pinch = 0.0
                for bt in (0.04, 0.34, 0.66, 0.96):
                    pinch = max(pinch, math.exp(-((t - bt) / 0.032) ** 2))
                thick = x_lift * (1.0 - 0.42 * pinch)
                rp.append((bx + thick, yv, zv))
                bp.append((bx - 0.10, yv, zv))
                u_val = web_uv[0] + t * (web_uv[2] - web_uv[0])
                v_val = web_uv[3] if zi == 0 else web_uv[1]
                ru.append((u_val, v_val))
                bu.append((u_val, v_val))
            f_pts.append(rp); f_uvs.append(ru)
            b_pts.append(bp); b_uvs.append(bu)
        # Front face: dr=+Z, dc=+Y -> dc x dr = (+Y x +Z) = +X outward! (flip=False)
        mb.add_grid(f_pts, f_uvs, flip=False)
        # Top edge (outward = +Z): dr=front->back (-X), dc=+Y -> dc x dr = (+Y x -X) = +Z! (flip=False)
        mb.add_grid([f_pts[1], b_pts[1]], [f_uvs[1], b_uvs[1]], flip=False)
        # Bottom edge (outward = -Z): dr=back->front (+X), dc=+Y -> dc x dr = (+Y x +X) = -Z! (flip=False)
        mb.add_grid([b_pts[0], f_pts[0]], [b_uvs[0], f_uvs[0]], flip=False)
        # Left cap (outward = -Y): dr=+Z, dc=+X -> dc x dr = (+X x +Z) = -Y! (flip=False)
        mb.add_grid([[b_pts[0][0], f_pts[0][0]], [b_pts[1][0], f_pts[1][0]]],
                    [[(web_uv[0], web_uv[3]), (web_uv[0] + 0.02, web_uv[3])],
                     [(web_uv[0], web_uv[1]), (web_uv[0] + 0.02, web_uv[1])]], flip=False)
        # Right cap (outward = +Y): dr=+Z, dc=-X -> dc x dr = (-X x +Z) = +Y! (flip=False)
        mb.add_grid([[f_pts[0][-1], b_pts[0][-1]], [f_pts[1][-1], b_pts[1][-1]]],
                    [[(web_uv[2] - 0.02, web_uv[3]), (web_uv[2], web_uv[3])],
                     [(web_uv[2] - 0.02, web_uv[1]), (web_uv[2], web_uv[1])]], flip=False)

    def front_surface_x(y_val, z_val):
        yf = max(-0.98, min(0.98, y_val / base_ry))
        base_x = base_rx * 1.03 * ((1.0 - abs(yf) ** 4.8) ** (1.0 / 4.8))
        mid_val = max(0.0, 1.0 - abs(z_val) / 7.6)
        swell = 0.20 * math.sin(abs(yf) * math.pi) * mid_val
        return base_x + swell

    for zc in (-2.55, -4.60, -6.45):
        add_curved_molle_strap(zc, 1.50, 0.34, 5.95, front_surface_x)

    # Flush side gusset elastic reinforcement panels + proud side MOLLE loops (zero clipping!)
    gus_uv = (0.52, 0.56, 0.98, 0.77)
    for side in (-1.0, 1.0):
        mb.add_beveled_box(0.0, side * 6.86, -0.40, 3.70, 0.24, 11.2, 0.08, gus_uv)
        for zc in (-4.4, -1.2, 2.0):
            mb.add_beveled_box(0.05, side * 6.98, zc, 3.25, 0.24, 1.45, 0.06, web_uv)

    # =========================================================================
    # 4. VERTICAL COMPRESSION WEBBING STRAP + 3D SIDE-RELEASE FASTEX BUCKLE
    #    + RUBBERIZED HYPALON PULL-TAB
    # =========================================================================
    # Compute vertical compression strap directly from the storm flap's exact outer centerline
    # (+0.18cm outward along local normal) so it sits 100% proud over the crest & front face!
    strap_pts, strap_uvs = [], []
    strap_back, strap_buvs = [], []
    mid_c = n_fy // 2
    s_indices = list(range(3, len(flap_profile)))
    for si, k in enumerate(s_indices):
        k0, k1 = max(0, k - 1), min(len(flap_profile) - 1, k + 1)
        tx, tz = flap_profile[k1][0] - flap_profile[k0][0], flap_profile[k1][1] - flap_profile[k0][1]
        tl = math.hypot(tx, tz) + 1e-6
        nx, nz = -tz / tl, tx / tl
        cx_p, _, cz_p = outer_pts[k][mid_c]
        vt = si / max(1, len(s_indices) - 1)
        row_f, row_uf = [], []
        row_b, row_ub = [], []
        for j, yv in enumerate((-1.32, -0.55, 0.55, 1.32)):
            ut = j / 3.0
            row_f.append((cx_p + nx * 0.22, yv, cz_p + nz * 0.22))
            row_b.append((cx_p - nx * 0.05, yv, cz_p - nz * 0.05))
            row_uf.append((web_uv[0] + ut * (web_uv[2] - web_uv[0]), web_uv[1] + vt * (web_uv[3] - web_uv[1])))
            row_ub.append((web_uv[0] + ut * (web_uv[2] - web_uv[0]), web_uv[1] + vt * (web_uv[3] - web_uv[1])))
        strap_pts.append(row_f); strap_uvs.append(row_uf)
        strap_back.append(row_b); strap_buvs.append(row_ub)
    # Same dr/dc winding as outer flap -> flip=True faces outward!
    mb.add_grid(strap_pts, strap_uvs, flip=True)
    # Left & right strap thickness edges
    mb.add_grid([[strap_pts[r][0], strap_back[r][0]] for r in range(len(s_indices))],
                [[(web_uv[0], web_uv[1]), (web_uv[0] + 0.02, web_uv[3])] for _ in range(len(s_indices))], flip=False)
    mb.add_grid([[strap_pts[r][-1], strap_back[r][-1]] for r in range(len(s_indices))],
                [[(web_uv[2] - 0.02, web_uv[1]), (web_uv[2], web_uv[3])] for _ in range(len(s_indices))], flip=True)

    # Lower vertical anchor webbing strap beneath buckle down to bottom seam
    mb.add_beveled_box(3.48, 0.0, -5.00, 0.36, 2.65, 4.10, 0.06, web_uv)

    # 3D Tactical ITW-Nexus Fastex Side-Release Buckle (proud & crisp on front face!)
    buck_uv = (0.03, 0.80, 0.47, 0.98)
    # Lower female buckle housing
    mb.add_beveled_box(3.96, 0.0, -2.88, 0.98, 3.25, 2.02, 0.18, buck_uv)
    # Raised center bridge bar on female housing
    mb.add_beveled_box(4.42, 0.0, -2.88, 0.22, 1.50, 1.40, 0.06, buck_uv)
    # Upper male latch body + top strap crossbar
    mb.add_beveled_box(3.98, 0.0, -1.22, 0.94, 3.20, 1.32, 0.16, buck_uv)
    mb.add_beveled_box(4.00, 0.0, -0.44, 0.62, 3.20, 0.42, 0.10, buck_uv)
    # Left & Right serrated squeeze-release prong tabs protruding from buckle side windows!
    for side in (-1.0, 1.0):
        mb.add_beveled_box(3.96, side * 1.68, -2.04, 0.72, 0.58, 1.12, 0.12, buck_uv)
    # Bottom strap keeper bar
    mb.add_beveled_box(3.88, 0.0, -4.06, 0.60, 3.22, 0.42, 0.10, buck_uv)

    # Rubberized Hypalon Pull-Tab angled slightly forward below buckle
    mb.add_beveled_box(4.20, 0.0, -4.82, 0.28, 1.80, 1.40, 0.08, buck_uv, rot_pitch_deg=-18.0)

    # =========================================================================
    # 5. REAR BELT / MOLLE ATTACHMENT STRAPS & ROUND SNAP STUDS (Back -X face)
    #    + TWIN AGED-BRASS DRAINAGE GROMMETS (Bottom -Z face)
    # =========================================================================
    brass_uv = (0.52, 0.80, 0.73, 0.98)
    for sy_pos in (-3.20, 3.20):
        mb.add_beveled_box(-2.98, sy_pos, -0.40, 0.34, 2.30, 13.0, 0.08, web_uv)
        mb.add_beveled_box(-2.86, sy_pos,  3.50, 0.26, 2.60, 1.55, 0.06, gus_uv)
        mb.add_beveled_box(-2.86, sy_pos, -3.30, 0.26, 2.60, 1.55, 0.06, gus_uv)
        # Round matte charcoal metal snap stud on rear strap
        mb.add_stud_x(-3.14, sy_pos, -5.65, 0.24, 0.56, 14, buck_uv)

    for gy_pos in (-3.10, 3.10):
        mb.add_cylinder_z(0.0, gy_pos, -7.95, -7.68, 0.58, 0.28, 16, brass_uv)

    return mb


def export_lwo2(mb, path):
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

    # Verified live in KillingFloor.exe: UE2 LWO2 importer maps LightWave (lx, ly, lz) -> Unreal (lx, -lz, +ly)
    # (det=+1 with (ux, +uz, -uy)) and expects unflipped (a, b, c) for solid outward front faces!
    pnts = b''.join(be('fff', ux, uz, -uy) for (ux, uy, uz) in mb.verts)
    vmap_rows = b''.join(vx(i) + be('ff', u, 1.0 - v) for i, (u, v) in enumerate(mb.uvs))
    pols = b'FACE' + b''.join(be('H', 3) + vx(a) + vx(b) + vx(c) for (a, b, c) in mb.tris)
    ptag = b'SURF' + b''.join(vx(i) + be('H', 0) for i in range(len(mb.tris)))

    image = sub('IMAP', name_z('1') + sub('CHAN', b'COLR')) + sub('PROJ', be('H', 5)) + sub('VMAP', name_z('UVTexture'))
    surface = (
        name_z('PouchMaterial') + name_z('') +
        sub('COLR', be('fffH', 1.0, 1.0, 1.0, 0)) +
        sub('SMAN', be('f', math.radians(52.0))) +
        sub('BLOK', image)
    )

    body = (
        b'LWO2' +
        chunk('TAGS', name_z('PouchMaterial')) +
        chunk('LAYR', be('HHfff', 0, 0, 0.0, 0.0, 0.0) + name_z('AmmoPouch')) +
        chunk('PNTS', pnts) +
        chunk('VMAP', b'TXUV' + be('H', 2) + name_z('UVTexture') + vmap_rows) +
        chunk('POLS', pols) +
        chunk('PTAG', ptag) +
        chunk('SURF', surface)
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(chunk('FORM', body))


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
        ('Front 3/4', 32.0, 16.0),
        ('VR Hip Look-Down', -24.0, 48.0),
        ('Side Profile', 82.0, 12.0),
        ('Rear MOLLE Straps', 155.0, 14.0),
    ]
    W, H = 360, 360
    canvas = Image.new('RGB', (W * 2, H * 2), (26, 28, 32))

    for idx, (label, yaw_deg, pitch_deg) in enumerate(views):
        ya, pa = math.radians(yaw_deg), math.radians(pitch_deg)
        cam_dir = np.array([math.cos(pa) * math.cos(ya), math.cos(pa) * math.sin(ya), math.sin(pa)], dtype=np.float32)
        up_ref = np.array([0.0, 0.0, 1.0], dtype=np.float32)
        right = np.cross(up_ref, cam_dir)
        right /= (np.linalg.norm(right) + 1e-8)
        up = np.cross(cam_dir, right)

        cam_pos = cam_dir * 32.0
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
            lit = albedo * (0.40 + 0.85 * ndotl[:, None])
            color_buf[ymin:ymax + 1, xmin:xmax + 1][vis] = np.clip(lit, 0, 255)

        panel = Image.fromarray(color_buf.astype(np.uint8), mode='RGB')
        draw = ImageDraw.Draw(panel)
        draw.rectangle([6, 6, 175, 28], fill=(16, 18, 22))
        draw.text((12, 11), label, fill=(230, 226, 200))
        canvas.paste(panel, ((idx % 2) * W, (idx // 2) * H))

    out_png.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_png)


def main(preview_dir=None):
    tex = build_texture(512)
    write_tga_24(tex, TEX_OUT)
    mb = build_pouch_mesh()
    export_lwo2(mb, MODEL_OUT)
    verts = np.array(mb.verts)
    lo, hi = verts.min(axis=0), verts.max(axis=0)
    ext = hi - lo
    center = 0.5 * (lo + hi)
    radius = float(np.linalg.norm(verts - center, axis=1).max())
    print(f'Wrote {MODEL_OUT.name}: {len(mb.verts)} verts, {len(mb.tris)} tris, {MODEL_OUT.stat().st_size} bytes')
    print(f'Wrote {TEX_OUT.name}: 512x512 24-bit TGA ({TEX_OUT.stat().st_size} bytes)')
    print(f'Dimensions (cm): X={ext[0]:.2f} (depth), Y={ext[1]:.2f} (width), Z={ext[2]:.2f} (height), sphere_diam={2*radius:.2f} cm')
    if preview_dir is not None:
        pdir = pathlib.Path(preview_dir)
        tex.save(pdir / 'pouch_atlas.png')
        render_preview(mb, tex, pdir / 'pouch_preview.png')
        print(f'Rendered previews into {pdir}')


if __name__ == '__main__':
    import sys
    main(sys.argv[1] if len(sys.argv) > 1 else None)
