"""Build optional solid 360-degree VR weapon meshes (KFVRLocalWeapons.u) directly
from the owner's locally installed Killing Floor 1 .ukx packages.

Fixes the 9 first-person Tripwire viewmodels that originally omitted right-side
or rear buttstock polygons (invisible on 2009 flat-screen, visible in 6DoF VR):
  - Right-side + rear cap: M14_EBR_Trip, SCAR_Trip, Flamethrower_Trip, FAL_ACOG
  - Right-side mirror:     AK47_Trip, Bullpup_Trip, M32_MGL_Trip
  - Rear buttstock cap:    Winchester_Trip, M79_Trip

Preserves 100% of original RefSkeleton bones, bone weights, high-res 1st-person
material slots/UVs, and links directly to the stock Tripwire MeshAnimation.
Requires NO umodel.exe — only Python 3 and Steam's Killing Floor SDK (ucc.exe).
Generated game assets remain strictly local and are never redistributed.
"""
import argparse
import collections
import hashlib
import json
import math
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
if str(pathlib.Path(__file__).resolve().parent) not in sys.path:
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ukx_mesh import build_psk_bytes, extract_skeletal_mesh

# (ukx_filename, stock_mesh, stock_anim, output_mesh, mirror_right, max_mirror_dy, cap_rear)
WEAPON_SPECS = [
    ('KF_Weapons2_Trip.ukx', 'M14_EBR_Trip',      'M14_EBR_anim',      'M14_EBR_VR',      True,  None, True),
    ('KF_Weapons2_Trip.ukx', 'AK47_Trip',         'AK47_anim',         'AK47_VR',         True,  None, True),
    ('KF_Weapons_Trip.ukx',  'Bullpup_Trip',      'BullPup_anim',      'Bullpup_VR',      True,  None, True),
    ('KF_Weapons2_Trip.ukx', 'SCAR_Trip',         'SCAR_anim',         'SCAR_VR',         True,  None, True),
    ('KF_Weapons_Trip.ukx',  'Flamethrower_Trip', 'Flamethrower_anim', 'Flamethrower_VR', True,  3.4,  True),
    ('KF_Weapons2_Trip.ukx', 'M32_MGL_Trip',      'M32_MGL_anim',      'M32_MGL_VR',      True,  2.4,  False),
    ('KF_Weapons_Trip.ukx',  'Winchester_Trip',   'Winchester_anim',   'Winchester_VR',   False, None, True),
    ('KF_Weapons2_Trip.ukx', 'M79_Trip',          'M79_anim',          'M79_VR',          False, None, True),
    ('KF_Wep_Fal_Acog.ukx',  'FAL_ACOG',          'FAL_ACOG_anim',     'FAL_ACOG_VR',     True,  None, True),
]

SKIP_MIRROR_BONE_KEYWORDS = (
    'bolt', 'charging', 'eject', 'shell', 'bullet', 'hammer',
    'release', 'selector', 'safety', 'light', 'laser', 'gauge', 'pressure', 'dial',
)


def _qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz,
    )


def _qconj(q):
    return (-q[0], -q[1], -q[2], q[3])


def _qrot(q, v):
    x, y, z, w = q
    vx, vy, vz = v
    tx = 2.0 * (y * vz - z * vy)
    ty = 2.0 * (z * vx - x * vz)
    tz = 2.0 * (x * vy - y * vx)
    return (
        vx + w * tx + (y * tz - z * ty),
        vy + w * ty + (z * tx - x * tz),
        vz + w * tz + (x * ty - y * tx),
    )


def _bone_world_positions(bones):
    wpos = {}
    wrot = {}
    for i, (bn, _, q, t, _, _, _, par) in enumerate(bones):
        if i == 0:
            wpos[i] = t
            wrot[i] = q
        else:
            pq = wrot[par]
            pp = wpos[par]
            rt = _qrot(_qconj(pq), t)
            wpos[i] = (pp[0] + rt[0], pp[1] + rt[1], pp[2] + rt[2])
            wrot[i] = _qmul(q, pq)
    return {bn: wpos[i] for i, (bn, *_) in enumerate(bones)}


def _tri_normal(a, b, c):
    ab = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    ac = (c[0] - a[0], c[1] - a[1], c[2] - a[2])
    nx = -(ab[1] * ac[2] - ab[2] * ac[1])
    ny = -(ab[2] * ac[0] - ab[0] * ac[2])
    nz = -(ab[0] * ac[1] - ab[1] * ac[0])
    nl = math.sqrt(nx * nx + ny * ny + nz * nz)
    if nl < 1e-7:
        return (0.0, 0.0, 0.0), 0.0
    return (nx / nl, ny / nl, nz / nl), 0.5 * nl


def repair_weapon_mesh(mesh, mirror_right=True, max_mirror_dy=None, cap_rear=True):
    """Return a copy of mesh with missing right-side walls mirrored and hollow rear stocks capped."""
    bones = mesh['bones']
    points = list(mesh['points'])
    wedges = list(mesh['wedges'])
    faces = list(mesh['faces'])
    influences = list(mesh['influences'])

    wmap = _bone_world_positions(bones)
    hand_bones = {
        i for i, (bn, *_) in enumerate(bones)
        if any(k in bn.lower() for k in ('hand', 'sleeve', 'arm'))
    }
    skip_bones = set(hand_bones)
    for i, (bn, *_) in enumerate(bones):
        low = bn.lower()
        if any(k in low for k in SKIP_MIRROR_BONE_KEYWORDS):
            skip_bones.add(i)

    pt_infs = collections.defaultdict(list)
    pt_dom_bone = {}
    for w, pi, bi in influences:
        pt_infs[pi].append((w, bi))
        if pi not in pt_dom_bone or w > pt_dom_bone[pi][0]:
            pt_dom_bone[pi] = (w, bi)

    # Determine gun centerline Y_sym: trust exact CAD bone symmetry plane (e.g. tip/M14_EBR at Y=0)
    # instead of letting asymmetric right-side bolts/charging handles skew bin midpoints off-center!
    y_sym = 0.0
    found_bone_sym = False
    for cand in ('tip', 'Tip_Right', 'M14_EBR', 'AK47', 'Bullpup', 'SCAR', 'Flamethrower', 'M32', 'Upper_Reciever', 'Trigger'):
        for bn, pos in wmap.items():
            if bn.lower() == cand.lower():
                y_sym = pos[1]
                found_bone_sym = True
                break
        else:
            continue
        break

    gun_pts = [points[pi] for pi in range(len(points)) if pt_dom_bone.get(pi, (0.0, -1))[1] not in hand_bones]
    if not found_bone_sym or abs(y_sym) > 0.05:
        xbins = collections.defaultdict(list)
        for x, y, _ in gun_pts:
            xbins[int(round(x / 2.0))].append(y)
        mids = [0.5 * (min(ys) + max(ys)) for ys in xbins.values() if len(ys) >= 12 and (max(ys) - min(ys)) < 6.0]
        if mids:
            mids.sort()
            est = mids[len(mids) // 2]
            if abs(est - y_sym) < 1.5:
                y_sym = est

    cell = 0.30
    grid = collections.defaultdict(list)
    gun_tris = []
    for fi, (w0, w1, w2, mat, aux, sm) in enumerate(faces):
        i0, i1, i2 = wedges[w0][0], wedges[w1][0], wedges[w2][0]
        b0 = pt_dom_bone.get(i0, (0.0, -1))[1]
        b1 = pt_dom_bone.get(i1, (0.0, -1))[1]
        b2 = pt_dom_bone.get(i2, (0.0, -1))[1]
        if b0 in hand_bones and b1 in hand_bones:
            continue
        a, b, c = points[i0], points[i1], points[i2]
        nrm, area = _tri_normal(a, b, c)
        if area < 1e-6:
            continue
        is_skip = (b0 in skip_bones or b1 in skip_bones or b2 in skip_bones)
        gun_tris.append((fi, a, b, c, nrm, area, (i0, i1, i2), (w0, w1, w2), mat, aux, sm, is_skip))
        if not is_skip:
            cx = (a[0] + b[0] + c[0]) / 3.0
            cy = (a[1] + b[1] + c[1]) / 3.0
            cz = (a[2] + b[2] + c[2]) / 3.0
            for sx, sy, sz in (
                (cx, cy, cz), a, b, c,
                (0.5 * (a[0] + b[0]), 0.5 * (a[1] + b[1]), 0.5 * (a[2] + b[2])),
                (0.5 * (b[0] + c[0]), 0.5 * (b[1] + c[1]), 0.5 * (b[2] + c[2])),
                (0.5 * (c[0] + a[0]), 0.5 * (c[1] + a[1]), 0.5 * (c[2] + a[2])),
            ):
                gx, gy, gz = int(math.floor(sx / cell)), int(math.floor(sy / cell)), int(math.floor(sz / cell))
                grid[(gx, gy, gz)].append((sx, sy, sz, nrm[0], nrm[1], nrm[2]))

    def has_existing_surface(px, py, pz, nx, ny, nz, radius=0.12, min_dot=0.78):
        r2 = radius * radius
        gx, gy, gz = int(math.floor(px / cell)), int(math.floor(py / cell)), int(math.floor(pz / cell))
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    for sx, sy, sz, snx, sny, snz in grid.get((gx + dx, gy + dy, gz + dz), ()):
                        dd = (px - sx) ** 2 + (py - sy) ** 2 + (pz - sz) ** 2
                        if dd <= r2 and (nx * snx + ny * sny + nz * snz) > min_dot:
                            return True
        return False

    mirrored_pt_map = {}
    mirrored_wedge_map = {}
    added_mirror_faces = 0
    mirrored_verts_for_cap = []

    def get_mirrored_point(orig_pi):
        if orig_pi in mirrored_pt_map:
            return mirrored_pt_map[orig_pi]
        x, y, z = points[orig_pi]
        new_pi = len(points)
        points.append((x, 2.0 * y_sym - y, z))
        for w, bi in pt_infs[orig_pi]:
            influences.append((w, new_pi, bi))
        mirrored_pt_map[orig_pi] = new_pi
        return new_pi

    def get_mirrored_wedge(orig_wi):
        if orig_wi in mirrored_wedge_map:
            return mirrored_wedge_map[orig_wi]
        pi, u, v = wedges[orig_wi]
        new_wi = len(wedges)
        wedges.append((get_mirrored_point(pi), u, v))
        mirrored_wedge_map[orig_wi] = new_wi
        return new_wi

    if mirror_right:
        is_fal = (mesh.get('name', '').upper() == 'FAL_ACOG')
        for _, a, b, c, nrm, _, (i0, i1, i2), (w0, w1, w2), mat, aux, sm, is_skip in gun_tris:
            if is_skip:
                continue
            cy = (a[1] + b[1] + c[1]) / 3.0
            if cy > y_sym + 0.12 or nrm[1] > 0.30:
                continue
            if max_mirror_dy is not None:
                if max(abs(a[1] - y_sym), abs(b[1] - y_sym), abs(c[1] - y_sym)) > max_mirror_dy:
                    continue
            ma = (a[0], 2.0 * y_sym - a[1], a[2])
            mb = (b[0], 2.0 * y_sym - b[1], b[2])
            mc = (c[0], 2.0 * y_sym - c[1], c[2])
            mnrm = (nrm[0], -nrm[1], nrm[2])
            mcx = (ma[0] + mb[0] + mc[0]) / 3.0
            mcy = (ma[1] + mb[1] + mc[1]) / 3.0
            mcz = (ma[2] + mb[2] + mc[2]) / 3.0
            # Keep the FN FAL's right-side shell ejection port opening (X=13.46..16.28, Z=-3.34..-1.88)
            # visibly recessed: check full triangle X/Z overlap (not just centroid, since long left-side
            # dust-cover strips span X=5.38..16.71 and would otherwise plaster right across the port!).
            if is_fal and mcy > 0.18:
                min_mx = min(ma[0], mb[0], mc[0])
                max_mx = max(ma[0], mb[0], mc[0])
                min_mz = min(ma[2], mb[2], mc[2])
                max_mz = max(ma[2], mb[2], mc[2])
                if max_mx > 13.55 and min_mx < 16.20 and max_mz > -3.32 and min_mz < -1.85:
                    continue
            test_pts = (
                (mcx, mcy, mcz),
                (0.65 * ma[0] + 0.175 * mb[0] + 0.175 * mc[0], 0.65 * ma[1] + 0.175 * mb[1] + 0.175 * mc[1], 0.65 * ma[2] + 0.175 * mb[2] + 0.175 * mc[2]),
                (0.175 * ma[0] + 0.65 * mb[0] + 0.175 * mc[0], 0.175 * ma[1] + 0.65 * mb[1] + 0.175 * mc[1], 0.175 * ma[2] + 0.65 * mb[2] + 0.175 * mc[2]),
                (0.175 * ma[0] + 0.175 * mb[0] + 0.65 * mc[0], 0.175 * ma[1] + 0.175 * mb[1] + 0.65 * mc[1], 0.175 * ma[2] + 0.175 * mb[2] + 0.65 * mc[2]),
            )
            center_cov = has_existing_surface(mcx, mcy, mcz, mnrm[0], mnrm[1], mnrm[2], radius=0.13)
            covered = sum(1 for tp in test_pts if has_existing_surface(tp[0], tp[1], tp[2], mnrm[0], mnrm[1], mnrm[2], radius=0.11))
            if (not center_cov) or covered <= 2:
                mw0 = get_mirrored_wedge(w0)
                mw1 = get_mirrored_wedge(w1)
                mw2 = get_mirrored_wedge(w2)
                # Flip winding (mw0, mw2, mw1) so outward normal points +Y!
                faces.append((mw0, mw2, mw1, mat, aux, sm))
                added_mirror_faces += 1
                mirrored_verts_for_cap.append((mw0, mw2, mw1, mat))

        # Seal open underside / top-seam slots left where Tripwire omitted BOTH left and right
        # bottom faces (e.g. underside of M14 EBR buttstock, pistol grip, and handguard seam):
        # any single-use boundary edge on the left chassis whose mirrored right edge is also
        # single-use and has no existing horizontal surface spanning between them gets a clean
        # outward-facing bridge quad (u, v, mv, mu).
        all_chassis = [((w0, w1, w2), mat) for _, _, _, _, _, _, _, (w0, w1, w2), mat, _, _, is_skip in gun_tris if not is_skip]
        all_chassis += [((w0, w1, w2), mat) for (w0, w1, w2, mat) in mirrored_verts_for_cap]
        q_edge_cnt = collections.Counter()
        left_edge_meta = {}
        for (w0, w1, w2), mat in all_chassis:
            ws = (w0, w1, w2)
            qs = tuple(tuple(round(c, 2) for c in points[wedges[w][0]]) for w in ws)
            for idx in range(3):
                qa, qb = qs[idx], qs[(idx + 1) % 3]
                key = (qa, qb) if qa < qb else (qb, qa)
                q_edge_cnt[key] += 1
                if qa[1] < y_sym - 0.08 and qb[1] < y_sym - 0.08:
                    left_edge_meta[key] = (ws[idx], ws[(idx + 1) % 3], mat)
        added_bridge_faces = 0
        for key, (wa, wb, mat) in left_edge_meta.items():
            if q_edge_cnt[key] != 1:
                continue
            pa = points[wedges[wa][0]]
            pb = points[wedges[wb][0]]
            # Skip vertical edges (only bridge longitudinal/angled underside & top seams) and wide gaps
            if abs(pa[0] - pb[0]) < 0.05 and abs(pa[2] - pb[2]) > 0.15:
                continue
            if max(abs(pa[1] - y_sym), abs(pb[1] - y_sym)) > 1.85:
                continue
            if abs(pa[1] - pb[1]) > 0.45:
                continue
            mwa = get_mirrored_wedge(wa)
            mwb = get_mirrored_wedge(wb)
            mpa = points[wedges[mwa][0]]
            mpb = points[wedges[mwb][0]]
            mid_x = 0.5 * (pa[0] + pb[0])
            mid_z = 0.5 * (pa[2] + pb[2])
            # Determine outward normal sign for the bridge quad (downward for underside, upward for top)
            n1, a1 = _tri_normal(pa, pb, mpb)
            if a1 < 1e-5 or abs(n1[2]) < 0.55:
                continue
            # Check if a horizontal surface ALREADY covers the midpoint at y_sym
            if has_existing_surface(mid_x, y_sym, mid_z, 0.0, 0.0, -1.0, radius=0.45) or has_existing_surface(mid_x, y_sym, mid_z, 0.0, 0.0, 1.0, radius=0.45):
                continue
            # Only bridge genuine underside seams (below local Z centerline of the gun at this X)
            x_win = max(2.5, abs(pa[0] - pb[0]) * 0.65)
            local_zs = [p[2] for p in gun_pts if abs(p[0] - mid_x) <= x_win]
            if not local_zs:
                continue
            z_mid_local = 0.5 * (min(local_zs) + max(local_zs))
            want_nz = -1.0 if mid_z < z_mid_local else 1.0
            if want_nz > 0.0:
                continue  # Keep top iron-sight / Picatinny channels open; seal underside holes!
            if (n1[2] * want_nz) > 0.0:
                faces.append((wa, wb, mwb, mat, 0, 1))
                faces.append((wa, mwb, mwa, mat, 0, 1))
            else:
                faces.append((wa, mwb, wb, mat, 0, 1))
                faces.append((wa, mwa, mwb, mat, 0, 1))
            added_bridge_faces += 2
            mirrored_verts_for_cap.append((wa, wb, mwb, mat))
            mirrored_verts_for_cap.append((wa, mwb, mwa, mat))
        added_mirror_faces += added_bridge_faces

        # Build a crisp, solid, recessed shell ejection port cavity + 3D stepped bolt carrier on FAL_ACOG
        # matched to Tripwire's exact measured receiver rim (X=13.44..16.30, Z=-3.38..-2.02, Y=+0.72)
        # so the ejection port clearly exists with recessed bolt-carrier depth and ZERO see-through holes!
        if is_fal:
            fal_bone = next((i for i, b in enumerate(bones) if b[0].lower() == 'fal_acog'), 0)
            x0, x1 = 13.44, 16.30
            z0, z1 = -3.38, -2.02
            y_in, y_bolt, y_out = 0.20, 0.42, 0.72
            # Dark shadow recess walls (charging-handle shadow steel) vs brighter steel bolt carrier (dust cover / metallic steel)
            dark_uv = (0.550, 0.606, 0.562, 0.618)
            steel_uv = (0.748, 0.036, 0.762, 0.088)

            def add_fal_quad(p0, p1, p2, p3, want_n, uv_rect=dark_uv):
                nonlocal added_mirror_faces
                u0, v0, u1, v1 = uv_rect
                wids = []
                uvs = ((u0, v0), (u1, v0), (u1, v1), (u0, v1))
                for pt, (uu, vv) in zip((p0, p1, p2, p3), uvs):
                    pi = len(points)
                    points.append(pt)
                    influences.append((1.0, pi, fal_bone))
                    wi = len(wedges)
                    wedges.append((pi, uu, vv))
                    wids.append(wi)
                n_chk, _ = _tri_normal(p0, p1, p2)
                dot = n_chk[0] * want_n[0] + n_chk[1] * want_n[1] + n_chk[2] * want_n[2]
                if dot >= 0.0:
                    faces.append((wids[0], wids[1], wids[2], 0, 0, 1))
                    faces.append((wids[0], wids[2], wids[3], 0, 0, 1))
                else:
                    faces.append((wids[0], wids[2], wids[1], 0, 0, 1))
                    faces.append((wids[0], wids[3], wids[2], 0, 0, 1))
                added_mirror_faces += 2

            # 1. Deep dark sealed backing plate across the full port cutout (guarantees zero see-through holes)
            add_fal_quad((x0 - 0.06, y_in, z0 - 0.04), (x1 + 0.06, y_in, z0 - 0.04),
                         (x1 + 0.06, y_in, z1 + 0.04), (x0 - 0.06, y_in, z1 + 0.04), (0.0, 1.0, 0.0), dark_uv)
            # 2. Four recessed beveled rim walls sealing the port cavity cleanly inside the outer receiver skin
            add_fal_quad((x0, y_in, z0), (x0, y_out, z0), (x0, y_out, z1), (x0, y_in, z1), (1.0, 0.0, 0.0), dark_uv)
            add_fal_quad((x1, y_in, z0), (x1, y_in, z1), (x1, y_out, z1), (x1, y_out, z0), (-1.0, 0.0, 0.0), dark_uv)
            add_fal_quad((x0, y_in, z0), (x1, y_in, z0), (x1, y_out, z0), (x0, y_out, z0), (0.0, 0.0, 1.0), dark_uv)
            add_fal_quad((x0, y_in, z1), (x0, y_out, z1), (x1, y_out, z1), (x1, y_in, z1), (0.0, 0.0, -1.0), dark_uv)
            # 3. 3D stepped FN FAL bolt carrier slab recessed cleanly inside the ejection port (Y=0.42 < rim 0.72),
            #    split into rear + front bolt flats with an authentic recessed finger-cutout notch at X=14.38..14.88!
            bz0, bz1 = -3.26, -2.18
            nx0, nx1 = 14.38, 14.88
            # Rear bolt carrier face + top/bottom bevels
            add_fal_quad((x0 + 0.08, y_bolt, bz0), (nx0, y_bolt, bz0), (nx0, y_bolt, bz1), (x0 + 0.08, y_bolt, bz1), (0.0, 1.0, 0.0), steel_uv)
            add_fal_quad((x0 + 0.08, y_bolt, bz1), (nx0, y_bolt, bz1), (nx0, y_in, bz1 + 0.08), (x0 + 0.08, y_in, bz1 + 0.08), (0.0, 0.5, 0.85), steel_uv)
            add_fal_quad((x0 + 0.08, y_in, bz0 - 0.06), (nx0, y_in, bz0 - 0.06), (nx0, y_bolt, bz0), (x0 + 0.08, y_bolt, bz0), (0.0, 0.5, -0.85), steel_uv)
            add_fal_quad((nx0, y_in, bz0), (nx0, y_bolt, bz0), (nx0, y_bolt, bz1), (nx0, y_in, bz1), (1.0, 0.0, 0.0), dark_uv)
            # Front bolt carrier face + top/bottom bevels
            add_fal_quad((nx1, y_bolt, bz0), (x1 - 0.08, y_bolt, bz0), (x1 - 0.08, y_bolt, bz1), (nx1, y_bolt, bz1), (0.0, 1.0, 0.0), steel_uv)
            add_fal_quad((nx1, y_bolt, bz1), (x1 - 0.08, y_bolt, bz1), (x1 - 0.08, y_in, bz1 + 0.08), (nx1, y_in, bz1 + 0.08), (0.0, 0.5, 0.85), steel_uv)
            add_fal_quad((nx1, y_in, bz0 - 0.06), (x1 - 0.08, y_in, bz0 - 0.06), (x1 - 0.08, y_bolt, bz0), (nx1, y_bolt, bz0), (0.0, 0.5, -0.85), steel_uv)
            add_fal_quad((nx1, y_in, bz0), (nx1, y_in, bz1), (nx1, y_bolt, bz1), (nx1, y_bolt, bz0), (-1.0, 0.0, 0.0), dark_uv)

    added_cap_faces = 0
    if cap_rear:
        # Build open boundary edges along the rear buttstock (X <= min_x + 1.0)
        combined = [((w0, w1, w2), mat) for _, _, _, _, _, _, _, (w0, w1, w2), mat, _, _, _ in gun_tris]
        combined += [((w0, w1, w2), mat) for (w0, w1, w2, mat) in mirrored_verts_for_cap]
        min_x = min(min(points[wedges[w0][0]][0], points[wedges[w1][0]][0], points[wedges[w2][0]][0]) for (w0, w1, w2), _ in combined)
        edge_use = collections.Counter()
        q_to_wedge = {}
        q_to_mat = {}
        for (w0, w1, w2), mat in combined:
            ws = (w0, w1, w2)
            qs = tuple(tuple(round(c, 2) for c in points[wedges[w][0]]) for w in ws)
            for idx in range(3):
                q_to_wedge[qs[idx]] = ws[idx]
                q_to_mat[qs[idx]] = mat
            for u, v in ((qs[0], qs[1]), (qs[1], qs[2]), (qs[2], qs[0])):
                edge_use[(u, v) if u < v else (v, u)] += 1
        rear_pts = []
        for (u, v), cnt in edge_use.items():
            if cnt == 1 and u[0] <= min_x + 1.0 and v[0] <= min_x + 1.0:
                rear_pts.append(u)
                rear_pts.append(v)
        uniq = list(dict.fromkeys(rear_pts))
        if len(uniq) >= 6:
            rear_existing = sum(
                area for _, a, b, c, nrm, area, *_ in gun_tris
                if nrm[0] < -0.7 and (a[0] + b[0] + c[0]) / 3.0 <= min_x + 1.2
            )
            ys = [p[1] for p in uniq]
            zs = [p[2] for p in uniq]
            bbox = (max(ys) - min(ys)) * (max(zs) - min(zs))
            if bbox > 1.0 and rear_existing < bbox * 0.35:
                cx = sum(p[0] for p in uniq) / len(uniq)
                cy = sum(p[1] for p in uniq) / len(uniq)
                cz = sum(p[2] for p in uniq) / len(uniq)
                ring = sorted(uniq, key=lambda p: math.atan2(p[2] - cz, p[1] - cy))
                # Pick dominant bone & UV from the rim wedges so the cap matches the stock texture & moves with the gun
                rim_wedges = [q_to_wedge[p] for p in ring]
                cap_mat = collections.Counter(q_to_mat[p] for p in ring).most_common(1)[0][0]
                cap_bone = collections.Counter(pt_dom_bone.get(wedges[w][0], (0.0, 0))[1] for w in rim_wedges).most_common(1)[0][0]
                avg_u = sum(wedges[w][1] for w in rim_wedges) / len(rim_wedges)
                avg_v = sum(wedges[w][2] for w in rim_wedges) / len(rim_wedges)
                center_pi = len(points)
                points.append((cx, cy, cz))
                influences.append((1.0, center_pi, cap_bone))
                center_wi = len(wedges)
                wedges.append((center_pi, avg_u, avg_v))
                for idx in range(len(ring)):
                    wa = rim_wedges[idx]
                    wb = rim_wedges[(idx + 1) % len(ring)]
                    nrm, _ = _tri_normal(points[center_pi], points[wedges[wa][0]], points[wedges[wb][0]])
                    if nrm[0] < 0.0:
                        faces.append((center_wi, wa, wb, cap_mat, 0, 1))
                    else:
                        faces.append((center_wi, wb, wa, cap_mat, 0, 1))
                    added_cap_faces += 1

    if len(points) >= 65535 or len(wedges) >= 65535:
        raise ValueError(f"{mesh['name']} exceeded UE2 16-bit vertex/wedge limit ({len(points)}/{len(wedges)})")

    repaired = dict(mesh)
    repaired['points'] = points
    repaired['wedges'] = wedges
    repaired['faces'] = faces
    repaired['influences'] = influences
    stats = dict(
        y_sym=round(y_sym, 4),
        original_faces=len(mesh['faces']),
        added_mirror_faces=added_mirror_faces,
        added_cap_faces=added_cap_faces,
        total_faces=len(faces),
        total_wedges=len(wedges),
        total_points=len(points),
        bones=len(bones),
        materials=mesh['materials'],
    )
    return repaired, stats


def ensure_compiler_env(game, ucc_path=None):
    source = game / 'System'
    work = ROOT / 'local/compiler'
    system = work / 'System'
    system.mkdir(parents=True, exist_ok=True)
    ucc_src = pathlib.Path(ucc_path) if ucc_path else (source / 'ucc.exe')
    if not ucc_src.exists():
        raise FileNotFoundError('Install official Killing Floor SDK (Steam app 1260) to obtain ucc.exe')
    for p in source.iterdir():
        if not p.is_file() or (p.suffix.lower() not in ('.dll', '.u', '.int') and p.name.lower() != 'ucc.exe'):
            continue
        if p.name.lower() in ('kfvrgameplay.u', 'kfvrlocalweapons.u'):
            continue
        dest = system / p.name
        if not dest.exists() or dest.stat().st_size != p.stat().st_size or dest.stat().st_mtime_ns != p.stat().st_mtime_ns:
            shutil.copy2(p, dest)
    ucc_dst = system / 'ucc.exe'
    if not ucc_dst.exists() or ucc_dst.stat().st_size != ucc_src.stat().st_size or ucc_dst.stat().st_mtime_ns != ucc_src.stat().st_mtime_ns:
        shutil.copy2(ucc_src, ucc_dst)
    # Build an isolated ucc.exe ini pointing Paths= at the user's real Steam KF1 Animations/Textures/Sounds!
    configuration = (source / 'Default.ini').read_text(encoding='utf-8-sig')
    lines = []
    for line in configuration.splitlines():
        if line.lower().startswith('editpackages='):
            name = line.split('=', 1)[1].strip()
            if not (system / (name + '.u')).exists():
                continue
        if line.lower().startswith('paths='):
            value = line.split('=', 1)[1].strip().replace('\\', '/')
            if value.lower().startswith('../system/'):
                line = 'Paths=../System/*.u'
            elif value.startswith('../'):
                line = 'Paths=' + str(game / value[3:])
        lines.append(line)
    last = max(i for i, line in enumerate(lines) if line.lower().startswith('editpackages='))
    lines.insert(last + 1, 'EditPackages=KFVRLocalWeapons')
    ini_path = system / 'KFVRWeaponsMake.ini'
    ini_path.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    shutil.copy2(source / 'defuser.ini', system / 'User.ini')
    return work, system, ini_path


def build(game, install=False, ucc_path=None):
    anims_dir = game / 'Animations'
    work_out = ROOT / 'local/local-weapons'
    work_out.mkdir(parents=True, exist_ok=True)
    compiler, system, ini_path = ensure_compiler_env(game, ucc_path=ucc_path)

    pkg_dir = compiler / 'KFVRLocalWeapons'
    models_dir = pkg_dir / 'Models'
    classes_dir = pkg_dir / 'Classes'
    models_dir.mkdir(parents=True, exist_ok=True)
    classes_dir.mkdir(parents=True, exist_ok=True)

    uc_lines = [
        '// Locally generated 360-degree VR weapon meshes from the owner\'s installed KF1 assets.',
        'class KFVRLocalWeaponAssets extends Object;',
        'var string WeaponsRevTag;',
        '',
    ]
    loaded_ukx = set()
    loaded_utx = set()
    textures_dir = game / 'Textures'
    stats = {}
    hashes = {}
    for ukx_name, stock_mesh, stock_anim, out_mesh, mirror_right, max_dy, cap_rear in WEAPON_SPECS:
        ukx_path = anims_dir / ukx_name
        if not ukx_path.exists():
            print(f'Skipping {out_mesh}: missing {ukx_path}')
            continue
        if ukx_name not in loaded_ukx:
            loaded_ukx.add(ukx_name)
            hashes[ukx_name] = hashlib.sha256(ukx_path.read_bytes()).hexdigest()
            uc_lines.append(f'#exec OBJ LOAD FILE="{ukx_path}"')
        raw = extract_skeletal_mesh(ukx_path, stock_mesh)
        repaired, st = repair_weapon_mesh(raw, mirror_right=mirror_right, max_mirror_dy=max_dy, cap_rear=cap_rear)
        psk_bytes = build_psk_bytes(repaired)
        (models_dir / f'{out_mesh}.psk').write_bytes(psk_bytes)
        sx, sy, sz = repaired['scale']
        for mat_path in repaired.get('material_paths', []):
            if '.' in mat_path:
                pkg = mat_path.split('.', 1)[0]
                if pkg not in loaded_utx:
                    utx_path = textures_dir / f'{pkg}.utx'
                    if utx_path.exists():
                        loaded_utx.add(pkg)
                        uc_lines.append(f'#exec OBJ LOAD FILE="{utx_path}"')
        uc_lines.extend([
            f'#exec MESH MODELIMPORT MESH={out_mesh} MODELFILE=Models\\{out_mesh}.psk',
            f'#exec MESH ORIGIN MESH={out_mesh} X=0 Y=0 Z=0 YAW=0 PITCH=0 ROLL=0',
            f'#exec MESH SCALE MESH={out_mesh} X={sx:.4f} Y={sy:.4f} Z={sz:.4f}',
            f'#exec MESH DEFAULTANIM MESH={out_mesh} ANIM={stock_anim}',
        ])
        for slot_idx, mat_path in enumerate(repaired.get('material_paths', [])):
            if mat_path and mat_path != 'None':
                uc_lines.append(f'#exec MESHMAP SETTEXTURE MESHMAP={out_mesh} NUM={slot_idx} TEXTURE={mat_path}')
        uc_lines.append('')
        stats[out_mesh] = st
        print(f"  Repaired {stock_mesh:18s} -> {out_mesh:16s} (+{st['added_mirror_faces']} right, +{st['added_cap_faces']} rear cap)")

    uc_lines.extend([
        'defaultproperties',
        '{',
        '    WeaponsRevTag="KFVRWeaponsRev0238"',
        '}',
    ])
    (classes_dir / 'KFVRLocalWeaponAssets.uc').write_text('\n'.join(uc_lines) + '\n', encoding='utf-8')

    output = system / 'KFVRLocalWeapons.u'
    output.unlink(missing_ok=True)
    result = subprocess.run(
        [str(system / 'ucc.exe'), 'make', 'ini=KFVRWeaponsMake.ini', '-unattended'],
        cwd=system,
        capture_output=True,
        timeout=120,
        creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0),
    )
    log_bytes = result.stdout + result.stderr
    (work_out / 'compile.log').write_bytes(log_bytes)
    if result.returncode or not output.exists():
        tail = log_bytes.decode('utf-8', errors='replace')[-2500:]
        raise RuntimeError(f'KFVRLocalWeapons.u compile failed:\n{tail}')

    pkg_data = output.read_bytes()
    local_pkg = work_out / 'KFVRLocalWeapons.u'
    local_pkg.write_bytes(pkg_data)
    if install:
        shutil.copy2(local_pkg, game / 'System/KFVRLocalWeapons.u')

    manifest = dict(
        package=str(local_pkg),
        package_sha256=hashlib.sha256(pkg_data).hexdigest(),
        package_bytes=len(pkg_data),
        sources=hashes,
        weapons=stats,
        redistributable=False,
    )
    (work_out / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
    print(f'Built {local_pkg} ({len(pkg_data) / 1024:.1f} KB, {len(stats)} solid 360-deg VR weapons).')
    return local_pkg


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Build local 360-degree repaired KF1 VR weapon meshes (KFVRLocalWeapons.u).')
    parser.add_argument('--game', type=pathlib.Path, required=True)
    parser.add_argument('--ucc', type=pathlib.Path, default=None, help='Optional explicit path to Killing Floor SDK ucc.exe')
    parser.add_argument('--install', action='store_true', help='Also copy KFVRLocalWeapons.u into KillingFloor\\System')
    args = parser.parse_args()
    build(args.game.resolve(), install=args.install, ucc_path=(args.ucc.resolve() if args.ucc else None))
