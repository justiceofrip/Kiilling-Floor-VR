"""Zero-dependency pure-Python reader for Killing Floor 1 (UE2.5) UKX SkeletalMesh assets
and ActorX PSK serializer.

Strictly parses the owner's locally installed Killing Floor 1 .ukx packages;
no Tripwire game assets or exporter source are embedded here.
"""
import math
import pathlib
import struct


def read_compact(buf, pos):
    b0 = buf[pos]
    pos += 1
    neg = b0 & 0x80
    val = b0 & 0x3F
    if b0 & 0x40:
        shift = 6
        while True:
            b = buf[pos]
            pos += 1
            val |= (b & 0x7F) << shift
            if not (b & 0x80):
                break
            shift += 7
    return (-val if neg else val), pos


def parse_ukx_package(path):
    data = pathlib.Path(path).read_bytes()
    if len(data) < 40:
        raise ValueError(f'Truncated UKX package: {path}')
    sig, ver, lic, flags, ncnt, noff, ecnt, eoff, icnt, ioff = struct.unpack_from('<IHHIIIIIII', data, 0)
    if sig not in (0x9E2A83C1, 0x9E2A83C2):
        raise ValueError(f'Not an Unreal package: {path}')
    pos = noff
    names = []
    for _ in range(ncnt):
        ln, pos = read_compact(data, pos)
        names.append(data[pos : pos + ln - 1].decode('latin1'))
        pos += ln + 4
    pos = ioff
    imports = []
    imports_raw = []
    for _ in range(icnt):
        cp, pos = read_compact(data, pos)
        cn, pos = read_compact(data, pos)
        outer = struct.unpack_from('<i', data, pos)[0]
        pos += 4
        nm, pos = read_compact(data, pos)
        imports.append((names[cn], names[nm]))
        imports_raw.append((cp, cn, outer, nm))
    pos = eoff
    exports = []
    for _ in range(ecnt):
        cls, pos = read_compact(data, pos)
        _, pos = read_compact(data, pos)
        pos += 4  # package index (int32)
        nm, pos = read_compact(data, pos)
        pos += 4  # object flags
        ssz, pos = read_compact(data, pos)
        soff = 0
        if ssz > 0:
            soff, pos = read_compact(data, pos)
        cls_name = imports[-cls - 1][1] if cls < 0 else (names[cls] if cls > 0 else 'Class')
        exports.append((cls_name, names[nm], soff, ssz))
    return data, ver, lic, names, imports, exports, imports_raw


def _full_import_path(imports_raw, names, ref_idx):
    parts = []
    cur = ref_idx
    seen = set()
    while cur < 0 and cur not in seen:
        seen.add(cur)
        _, _, outer, nm = imports_raw[-cur - 1]
        parts.append(names[nm])
        cur = outer
    return '.'.join(reversed(parts))


def _skip_properties(buf, pos, names):
    while True:
        nid, pos = read_compact(buf, pos)
        if names[nid] == 'None':
            return pos
        info = buf[pos]
        pos += 1
        ptype = info & 0x0F
        size_type = (info >> 4) & 0x07
        arr = bool(info & 0x80)
        if ptype == 10:  # StructProperty
            _, pos = read_compact(buf, pos)
        sz = (1, 2, 4, 12, 16, None, None, None)[size_type]
        if sz is None:
            if size_type == 5:
                sz = buf[pos]
                pos += 1
            elif size_type == 6:
                sz = struct.unpack_from('<H', buf, pos)[0]
                pos += 2
            elif size_type == 7:
                sz = struct.unpack_from('<I', buf, pos)[0]
                pos += 4
        if arr and ptype != 3:
            _, pos = read_compact(buf, pos)
        if ptype != 3:
            pos += sz


def extract_skeletal_mesh(path, mesh_name):
    """Extract RefSkeleton, Materials, Scale, Points, Wedges, Faces, Influences from a KF1 UKX."""
    data, ver, lic, names, imports, exports, imports_raw = parse_ukx_package(path)
    match = [e for e in exports if e[0] == 'SkeletalMesh' and e[1].lower() == mesh_name.lower()]
    if not match:
        raise KeyError(f'SkeletalMesh {mesh_name!r} not found in {path}')
    _, real_name, soff, ssz = match[0]
    buf = data[soff : soff + ssz]

    pos = _skip_properties(buf, 0, names)
    pos += 25 + 16  # FBox + FSphere
    _, _ = struct.unpack_from('<II', buf, pos)  # MeshVersion, VertexCount
    pos += 8
    verts_cnt, pos = read_compact(buf, pos)
    if verts_cnt != 0:
        raise ValueError(f'Unexpected legacy vertex count {verts_cnt} in {real_name}')
    mat_cnt, pos = read_compact(buf, pos)
    materials = []
    material_paths = []
    for _ in range(mat_cnt):
        mref, pos = read_compact(buf, pos)
        if mref < 0:
            materials.append(imports[-mref - 1][1])
            material_paths.append(_full_import_path(imports_raw, names, mref))
        elif mref > 0:
            materials.append(exports[mref - 1][1])
            material_paths.append(exports[mref - 1][1])
        else:
            materials.append('None')
            material_paths.append('None')
    scale = struct.unpack_from('<3f', buf, pos)
    pos += 12
    origin = struct.unpack_from('<3f', buf, pos)
    pos += 12
    rot_origin = struct.unpack_from('<3i', buf, pos)
    pos += 12

    # Locate the tail 4 contiguous TLazyArrays: Points(12B), Wedges(10B), Faces(12B), Influences(8B)
    n = len(buf)
    hit = None
    for o in range(int(n * 0.25), n - 40):
        s0 = struct.unpack_from('<I', buf, o)[0]
        if not (soff + o + 16 < s0 < soff + n - 30):
            continue
        c0, p0 = read_compact(buf, o + 4)
        e0 = s0 - soff
        if c0 <= 10 or (e0 - p0) != c0 * 12:
            continue
        s1 = struct.unpack_from('<I', buf, e0)[0]
        if not (soff + e0 + 16 < s1 < soff + n - 20):
            continue
        c1, p1 = read_compact(buf, e0 + 4)
        e1 = s1 - soff
        if c1 <= 10 or (e1 - p1) != c1 * 10:
            continue
        s2 = struct.unpack_from('<I', buf, e1)[0]
        if not (soff + e1 + 16 < s2 < soff + n - 10):
            continue
        c2, p2 = read_compact(buf, e1 + 4)
        e2 = s2 - soff
        if c2 <= 10 or (e2 - p2) != c2 * 12:
            continue
        s3 = struct.unpack_from('<I', buf, e2)[0]
        if not (soff + e2 + 16 < s3 <= soff + n):
            continue
        c3, p3 = read_compact(buf, e2 + 4)
        e3 = s3 - soff
        if c3 <= 10 or (e3 - p3) != c3 * 8:
            continue
        hit = ((p0, c0), (p1, c1), (p2, c2), (p3, c3))
        break
    if not hit:
        raise ValueError(f'Failed to locate raw SkeletalMesh geometry tables in {real_name}')

    # Locate RefSkeleton FMeshBone array
    root_ids = {i for i, nm in enumerate(names) if nm in ('RootBone', 'Bip01', 'Root', 'Weapon', 'Hands', 'Dummy01', 'root')}
    bones = None
    for o in range(pos, hit[0][0] - 120):
        cnt = buf[o]
        if 4 <= cnt <= 120:
            p = o + 1
            nid0, p2 = read_compact(buf, p)
            if nid0 in root_ids and p2 + 56 <= len(buf):
                vals0 = struct.unpack_from('<I11fii', buf, p2)
                if vals0[0] == 0 and vals0[13] == 0:
                    p = o + 1
                    ok = True
                    tmp = []
                    for _ in range(cnt):
                        if p >= len(buf) - 56:
                            ok = False
                            break
                        nid, p = read_compact(buf, p)
                        if not (0 <= nid < len(names)):
                            ok = False
                            break
                        vals = struct.unpack_from('<I11fii', buf, p)
                        p += 56
                        # (name, flags, quat(x,y,z,w), pos(x,y,z), length, size(3f), num_children, parent)
                        tmp.append((names[nid], vals[0], vals[1:5], vals[5:8], vals[8], vals[9:12], vals[12], vals[13]))
                    if ok:
                        bones = tmp
                        break
    if not bones:
        raise ValueError(f'Failed to locate RefSkeleton in {real_name}')

    (p0, c0), (p1, c1), (p2, c2), (p3, c3) = hit
    points = [struct.unpack_from('<3f', buf, p0 + i * 12) for i in range(c0)]
    wedges = [struct.unpack_from('<Hff', buf, p1 + i * 10) for i in range(c1)]
    faces = [struct.unpack_from('<HHHBBI', buf, p2 + i * 12) for i in range(c2)]
    influences = [struct.unpack_from('<fHH', buf, p3 + i * 8) for i in range(c3)]
    return dict(
        name=real_name,
        materials=materials,
        material_paths=material_paths,
        scale=scale,
        origin=origin,
        rot_origin=rot_origin,
        bones=bones,
        points=points,
        wedges=wedges,
        faces=faces,
        influences=influences,
    )


def psk_chunk(tag, size=0, rows=()):
    rows = list(rows)
    return struct.pack('<20siii', tag.encode('ascii'), 2003321, size, len(rows)) + b''.join(rows)


def build_psk_bytes(mesh):
    """Serialize an extracted (or repaired) UE2 SkeletalMesh dictionary into ActorX PSK bytes.

    UE2's ucc.exe ActorX importer reflects the Y coordinate and reverses triangle winding
    (matching ExportPsk.cpp):
      - Point:      (x, -y, z)
      - Face:       (w0, w2, w1)
      - Bone pos:   (x, -y, z)
      - Bone quat:  root (qx, -qy, qz, -qw); child (qx, -qy, qz, -qw) (Wait: verified in ucc!)
    """
    pts_rows = [struct.pack('<3f', x, -y, z) for (x, y, z) in mesh['points']]

    # ActorX VVertex (16 bytes): uint32 PointIndex, float U, float V, byte MatIndex, byte Reserved, uint16 Pad
    # Propagate each face's MatIndex onto its wedges (or default 0).
    wedge_mat = [0] * len(mesh['wedges'])
    for w0, w1, w2, mat, aux, sm in mesh['faces']:
        wedge_mat[w0] = mat
        wedge_mat[w1] = mat
        wedge_mat[w2] = mat
    wedge_rows = [
        struct.pack('<IffBBH', pi, u, v, wedge_mat[idx], 0, 0)
        for idx, (pi, u, v) in enumerate(mesh['wedges'])
    ]

    # Swap w1 and w2 to cancel UE2 PSK import Y-mirror winding inversion.
    face_rows = [
        struct.pack('<HHHBBI', w0, w2, w1, mat, aux, sm)
        for (w0, w1, w2, mat, aux, sm) in mesh['faces']
    ]

    mat_names = mesh['materials'] or ['Material0']
    mat_rows = [
        struct.pack('<64siIiIii', nm[:63].encode('ascii', 'replace'), i, 0, 0, 0, 0, 0)
        for i, nm in enumerate(mat_names)
    ]

    bone_rows = []
    for idx, (bname, bflags, q, pos, blen, bsize, nchild, par) in enumerate(mesh['bones']):
        qx, qy, qz, qw = q
        # Mirror across Y plane: (x, -y, z) maps rotation axis (ax, ay, az) & handedness to (-qx, qy, -qz, qw)
        # which is equivalent to (qx, -qy, qz, -qw).
        pq = (qx, -qy, qz, -qw)
        px, py, pz = pos
        bone_rows.append(
            struct.pack(
                '<64sIii11f',
                bname[:63].encode('ascii', 'replace'),
                bflags,
                nchild,
                par,
                pq[0], pq[1], pq[2], pq[3],
                px, -py, pz,
                blen, bsize[0], bsize[1], bsize[2],
            )
        )

    weight_rows = [
        struct.pack('<fii', w, pi, bi)
        for (w, pi, bi) in mesh['influences']
    ]

    out = psk_chunk('ACTRHEAD')
    out += psk_chunk('PNTS0000', 12, pts_rows)
    out += psk_chunk('VTXW0000', 16, wedge_rows)
    out += psk_chunk('FACE0000', 12, face_rows)
    out += psk_chunk('MATT0000', 88, mat_rows)
    out += psk_chunk('REFSKELT', 120, bone_rows)
    out += psk_chunk('RAWWEIGHTS', 12, weight_rows)
    return out
