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

    # Base dark charcoal-leather tactical combat fabric matching KF1 dark fingerless gloves
    rear_fade = np.clip((v - 0.72) / 0.28, 0.0, 1.0) * 0.68
    base = np.array([30.0, 32.0, 31.0], dtype=np.float32)
    luma = np.clip(1.0 + weave + ripstop + folds + 0.05 * coarse_f + 0.025 * fine - rear_fade, 0.14, 1.24)
    img = base[None, None, :] * luma[:, :, None]

    # Reinforced dark weathered leather/neoprene wrist cuff collar (v in 0.00..0.24) matching KF1 gloves
    cuff_mask = v < 0.24
    cuff_rib = 0.05 * np.sin(xx * 1.6) + 0.03 * fine
    cuff_col = np.array([25.0, 24.0, 24.0], dtype=np.float32)[None, None, :] * np.clip(1.0 + cuff_rib, 0.48, 1.28)[:, :, None]
    img[cuff_mask] = cuff_col[cuff_mask]

    # Subtle tone-on-tone double-stitched cuff seam
    stitch_h = ((xx.astype(np.int32) // 4) % 2 == 0)
    seam_h = ((np.abs(v - 0.245) < 0.007) | (np.abs(v - 0.280) < 0.005)) & stitch_h
    img[seam_h] = np.array([46.0, 46.0, 44.0], dtype=np.float32)

    # Subtle matte fabric crease shadows along sleeve length
    seam_shadow = np.exp(-((u - 0.25) / 0.025) ** 2) * 0.16 + np.exp(-((u - 0.75) / 0.025) ** 2) * 0.16
    img *= (1.0 - seam_shadow * (v > 0.24))[:, :, None]

    # Subtle dark AO along cuff lip + deep dark shadow inside rear wrist opening
    lip_ao = np.exp(-((v - 0.252) / 0.018) ** 2) * 0.34
    img *= (1.0 - lip_ao)[:, :, None]
    img[v > 0.90] *= 0.20

    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), mode='RGB')


def build_forearm_mesh():
    mb = MeshBuilder()
    # Short, flush tactical wrist sleeve (~8.6 cm exposed, half the old 17 cm length)
    # Sized specifically to match the measured NativeHandLeft/Right wrist rim (rY=2.26cm, rZ=2.89cm)
    # with zero gap or pinch, extending just past the Wrist PDA rear edge.
    rings = [
        ( +1.4, 2.12, 2.70, 0.00),  # Tucked cleanly inside glove wrist opening
        ( +0.2, 2.36, 2.96, 0.08),  # Flush seam right at NativeHand X=0 wrist rim
        ( -0.8, 2.48, 3.06, 0.18),  # Reinforced leather/neoprene wrist cuff
        ( -2.2, 2.54, 3.10, 0.32),  # Cuff collar band
        ( -4.2, 2.58, 3.14, 0.52),  # Solid Wrist PDA strap seat
        ( -6.2, 2.72, 3.24, 0.74),  # Subtle lower-forearm swell right behind PDA
        ( -7.6, 2.70, 3.22, 0.87),  # Clean rolled wrist-cuff edge
        ( -8.3, 2.52, 3.00, 0.93),  # Beveled cuff rim
        ( -8.7, 1.98, 2.38, 0.97),  # Recessed dark inner cuff lip
    ]
    sides = 16
    ring_verts = []
    for r_i, (x, ry, rz, v) in enumerate(rings):
        row = []
        # Very subtle cloth texture variation on mid-cuff rings
        ripple_amp = 0.03 if 3 <= r_i <= 6 else 0.0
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
            # Outward normals around wrist cuff tube
            mb.add_quad(a_row[s], a_row[s + 1], b_row[s + 1], b_row[s], flip=True)

    # Closed front cap (+X inside glove) & recessed dark inner cap (-X)
    fc = mb.add_vert(rings[0][0], 0.0, 0.0, 0.5, 0.0)
    for s in range(sides):
        mb.add_tri(fc, ring_verts[0][s], ring_verts[0][s + 1])

    bc = mb.add_vert(-7.5, 0.0, 0.0, 0.5, 0.99)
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
