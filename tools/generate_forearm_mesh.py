"""Author a contoured 3D tactical half-forearm combat sleeve mesh (LWO2) and
256x256 ripstop BDU fabric diffuse texture (24-bit TGA) for KFVRGameplay.u.

Real-world dimensions (100 model units = 1 metre, so DrawScale = Units / 100.0):
  X: +1.4 cm (tucked inside glove cuff) .. -18.5 cm (solid mid-forearm behind Wrist PDA)
  Y: wrist thickness (+/- 2.35 cm -> +/- 3.55 cm anatomical forearm taper)
  Z: wrist width     (+/- 3.05 cm -> +/- 4.15 cm anatomical forearm taper)
"""
import math
import pathlib
import sys
import numpy as np
from PIL import Image

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from generate_wrist_pda import MeshBuilder, export_lwo2, write_tga_24

ROOT = pathlib.Path(__file__).resolve().parents[1]
SLEEVE_LWO = ROOT / 'unrealscript/KFVRGameplay/Models/KFVRForearmSleeve.lwo'
SLEEVE_TGA = ROOT / 'unrealscript/KFVRGameplay/Textures/KFVRForearmTex.tga'


def build_forearm_texture(size=256):
    rng = np.random.default_rng(2033)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    u = xx / size
    v = yy / size

    coarse = rng.normal(0.0, 1.0, (size // 8, size // 8)).astype(np.float32)
    coarse_f = (np.asarray(Image.fromarray(np.clip(coarse * 32 + 128, 0, 255).astype(np.uint8))
                           .resize((size, size), Image.BILINEAR), dtype=np.float32) - 128.0) / 32.0
    fine = rng.normal(0.0, 1.0, (size, size)).astype(np.float32)

    # Ripstop military combat shirt weave (dark tactical charcoal-olive that matches KF1 gloves/sleeves)
    weave = 0.055 * np.sin(xx * 2.1) * np.sin(yy * 2.1)
    ripstop = ((np.floor(xx) % 10 == 0) | (np.floor(yy) % 10 == 0)).astype(np.float32) * 0.06
    folds = 0.08 * np.sin(v * 26.0 + 1.4 * coarse_f) + 0.05 * np.sin(v * 52.0 - u * 6.0)

    # Base dark charcoal-olive tactical combat fabric matching KF1 dark fingerless gloves
    rear_fade = np.clip((v - 0.78) / 0.22, 0.0, 1.0) * 0.65
    base = np.array([34.0, 37.0, 35.0], dtype=np.float32)
    luma = np.clip(1.0 + weave + ripstop + folds + 0.06 * coarse_f + 0.025 * fine - rear_fade, 0.14, 1.28)
    img = base[None, None, :] * luma[:, :, None]

    # Reinforced darker neoprene/leather wrist cuff collar (v in 0.00..0.15)
    cuff_mask = v < 0.15
    cuff_rib = 0.06 * np.sin(xx * 1.6) + 0.03 * fine
    cuff_col = np.array([26.0, 27.0, 29.0], dtype=np.float32)[None, None, :] * np.clip(1.0 + cuff_rib, 0.45, 1.30)[:, :, None]
    img[cuff_mask] = cuff_col[cuff_mask]

    # Subtle dark tone-on-tone double-stitched cuff edge & recessed dark inner sleeve cap
    stitch_h = ((xx.astype(np.int32) // 4) % 2 == 0)
    seam_h = ((np.abs(v - 0.155) < 0.006) | (np.abs(v - 0.185) < 0.004)) & stitch_h
    img[seam_h] = np.array([50.0, 53.0, 50.0], dtype=np.float32)

    # Subtle matte fabric crease shadows along sleeve length
    seam_shadow = np.exp(-((u - 0.25) / 0.022) ** 2) * 0.18 + np.exp(-((u - 0.75) / 0.022) ** 2) * 0.18
    img *= (1.0 - seam_shadow * (v > 0.16))[:, :, None]

    # Subtle dark shadow directly along cuff lip + deep dark shadow inside rear elbow opening
    lip_ao = np.exp(-((v - 0.162) / 0.015) ** 2) * 0.35
    img *= (1.0 - lip_ao)[:, :, None]
    img[v > 0.93] *= 0.22

    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), mode='RGB')


def build_forearm_mesh():
    mb = MeshBuilder()
    # Profile rings along forearm X (centimetres): (x, ry, rz, v)
    # Slim athletic anatomical forearm taper matching KF1 tactical fingerless glove wrist (X=+1.4..-17.2 cm)
    rings = [
        ( +1.4, 1.85, 2.28, 0.00),  # Tucked cleanly inside glove wrist cuff
        ( +0.2, 2.08, 2.52, 0.05),  # Glove cuff junction
        ( -1.0, 2.20, 2.66, 0.11),  # Tactical cuff lip
        ( -2.4, 2.24, 2.70, 0.16),  # Cuff Velcro band
        ( -4.2, 2.18, 2.64, 0.25),  # Narrow wrist / PDA strap seat
        ( -6.5, 2.34, 2.80, 0.38),  # Lower forearm (under rear edge of PDA)
        ( -9.4, 2.56, 3.00, 0.55),  # Forearm muscle swell
        (-12.6, 2.78, 3.18, 0.72),  # Mid-forearm combat sleeve
        (-15.2, 2.90, 3.26, 0.86),  # Upper half-forearm rolled cuff
        (-16.4, 2.78, 3.14, 0.92),  # Crisp cuff bevel
        (-17.0, 2.05, 2.32, 0.97),  # Recessed shadowed sleeve edge
    ]
    sides = 16
    ring_verts = []
    for r_i, (x, ry, rz, v) in enumerate(rings):
        row = []
        # Subtle organic sleeve cloth ripple on mid-forearm rings
        ripple_amp = 0.045 if 4 <= r_i <= 8 else 0.0
        for s in range(sides + 1):
            u = s / sides
            ang = 2.0 * math.pi * u
            rip = 1.0 + ripple_amp * math.sin(ang * 3.0 + r_i * 0.8)
            y = ry * math.cos(ang) * rip
            z = rz * math.sin(ang) * rip
            row.append(mb.add_vert(x, y, z, u, v))
        ring_verts.append(row)

    for r_i in range(len(rings) - 1):
        a_row = ring_verts[r_i]
        b_row = ring_verts[r_i + 1]
        for s in range(sides):
            # Outward normals around forearm tube
            mb.add_quad(a_row[s], a_row[s + 1], b_row[s + 1], b_row[s], flip=True)

    # Closed front cap (+X inside glove) & recessed dark cap (-X mid-forearm)
    fc = mb.add_vert(rings[0][0], 0.0, 0.0, 0.5, 0.0)
    for s in range(sides):
        mb.add_tri(fc, ring_verts[0][s], ring_verts[0][s + 1])

    bc = mb.add_vert(-15.8, 0.0, 0.0, 0.5, 0.99)
    last_row = ring_verts[-1]
    for s in range(sides):
        mb.add_tri(bc, last_row[s + 1], last_row[s])

    return mb


def main():
    tex = build_forearm_texture(256)
    write_tga_24(tex, SLEEVE_TGA)
    mesh = build_forearm_mesh()
    export_lwo2(mesh, SLEEVE_LWO, 'ForearmMat', 'ForearmSleeve')
    print(f'Wrote {SLEEVE_LWO.name}: {len(mesh.verts)} verts, {len(mesh.tris)} tris ({SLEEVE_LWO.stat().st_size} bytes)')
    print(f'Wrote {SLEEVE_TGA.name}: 256x256 TGA ({SLEEVE_TGA.stat().st_size} bytes)')


if __name__ == '__main__':
    main()
