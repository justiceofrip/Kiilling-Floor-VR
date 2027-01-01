using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace KfvrLauncher.Core
{
    public struct Vec3
    {
        public float X, Y, Z;
        public Vec3(float x, float y, float z) { X = x; Y = y; Z = z; }
        public static Vec3 operator +(Vec3 a, Vec3 b) => new Vec3(a.X + b.X, a.Y + b.Y, a.Z + b.Z);
        public static Vec3 operator -(Vec3 a, Vec3 b) => new Vec3(a.X - b.X, a.Y - b.Y, a.Z - b.Z);
        public static Vec3 operator *(Vec3 a, float s) => new Vec3(a.X * s, a.Y * s, a.Z * s);
        public float Length => (float)Math.Sqrt(X * X + Y * Y + Z * Z);
    }

    public struct Quat
    {
        public float X, Y, Z, W;
        public Quat(float x, float y, float z, float w) { X = x; Y = y; Z = z; W = w; }
        public static Quat Identity => new Quat(0, 0, 0, 1);
        public Quat Conj() => new Quat(-X, -Y, -Z, W);

        public static Quat Mul(Quat a, Quat b) => new Quat(
            a.W * b.X + a.X * b.W + a.Y * b.Z - a.Z * b.Y,
            a.W * b.Y - a.X * b.Z + a.Y * b.W + a.Z * b.X,
            a.W * b.Z + a.X * b.Y - a.Y * b.X + a.Z * b.W,
            a.W * b.W - a.X * b.X - a.Y * b.Y - a.Z * b.Z);

        public static Vec3 Rotate(Quat q, Vec3 v)
        {
            Quat r = Mul(Mul(q, new Quat(v.X, v.Y, v.Z, 0f)), q.Conj());
            return new Vec3(r.X, r.Y, r.Z);
        }

        public static Quat FromAxisAngle(Vec3 axis, float angle)
        {
            float n = axis.Length;
            if (n < 1e-8f || Math.Abs(angle) < 1e-8f) return Identity;
            float h = 0.5f * angle;
            float s = (float)Math.Sin(h) / n;
            return new Quat(axis.X * s, axis.Y * s, axis.Z * s, (float)Math.Cos(h));
        }
    }

    public sealed class UkxBone
    {
        public string Name;
        public uint Flags;
        public Quat Orientation;
        public Vec3 Position;
        public float Length;
        public Vec3 Size;
        public int NumChildren;
        public int ParentIndex;
    }

    public struct UkxWedge { public ushort PointIndex; public float U; public float V; }
    public struct UkxFace { public ushort W0, W1, W2; public byte MatIndex, AuxMat; public uint Smoothing; }
    public struct UkxInfluence { public float Weight; public ushort PointIndex; public ushort BoneIndex; }

    public sealed class UkxSkeletalMesh
    {
        public string Name;
        public List<string> Materials = new List<string>();
        public List<string> MaterialPaths = new List<string>();
        public Vec3 Scale;
        public Vec3 Origin;
        public int RotPitch, RotYaw, RotRoll;
        public List<UkxBone> Bones = new List<UkxBone>();
        public List<Vec3> Points = new List<Vec3>();
        public List<UkxWedge> Wedges = new List<UkxWedge>();
        public List<UkxFace> Faces = new List<UkxFace>();
        public List<UkxInfluence> Influences = new List<UkxInfluence>();
    }

    /// <summary>
    /// Zero-dependency pure C# reader for Killing Floor 1 (UE2.5) .ukx SkeletalMesh assets
    /// and ActorX PSK serializer. Eliminates Python completely for local hands & 360-deg weapon builds!
    /// </summary>
    public static class UkxMeshReader
    {
        public static int ReadCompact(byte[] buf, ref int pos)
        {
            byte b0 = buf[pos++];
            bool neg = (b0 & 0x80) != 0;
            int val = b0 & 0x3F;
            if ((b0 & 0x40) != 0)
            {
                int shift = 6;
                while (true)
                {
                    byte b = buf[pos++];
                    val |= (b & 0x7F) << shift;
                    if ((b & 0x80) == 0) break;
                    shift += 7;
                }
            }
            return neg ? -val : val;
        }

        private static string FullImportPath(List<(int cp, int cn, int outer, int nm)> importsRaw, List<string> names, int refIdx)
        {
            var parts = new List<string>();
            var seen = new HashSet<int>();
            int cur = refIdx;
            while (cur < 0 && seen.Add(cur))
            {
                var imp = importsRaw[-cur - 1];
                parts.Add(names[imp.nm]);
                cur = imp.outer;
            }
            parts.Reverse();
            return string.Join(".", parts);
        }

        private static int SkipProperties(byte[] buf, int pos, List<string> names)
        {
            while (true)
            {
                int nid = ReadCompact(buf, ref pos);
                if (names[nid] == "None") return pos;
                byte info = buf[pos++];
                int ptype = info & 0x0F;
                int sizeType = (info >> 4) & 0x07;
                bool isArr = (info & 0x80) != 0;
                if (ptype == 10) ReadCompact(buf, ref pos); // StructProperty
                int sz;
                switch (sizeType)
                {
                    case 0: sz = 1; break;
                    case 1: sz = 2; break;
                    case 2: sz = 4; break;
                    case 3: sz = 12; break;
                    case 4: sz = 16; break;
                    case 5: sz = buf[pos++]; break;
                    case 6: sz = BitConverter.ToUInt16(buf, pos); pos += 2; break;
                    case 7: sz = (int)BitConverter.ToUInt32(buf, pos); pos += 4; break;
                    default: sz = 0; break;
                }
                if (isArr && ptype != 3) ReadCompact(buf, ref pos);
                if (ptype != 3) pos += sz;
            }
        }

        public static UkxSkeletalMesh ExtractSkeletalMesh(string ukxPath, string meshName)
        {
            byte[] data = File.ReadAllBytes(ukxPath);
            if (data.Length < 40) throw new InvalidDataException($"Truncated UKX package: {ukxPath}");
            uint sig = BitConverter.ToUInt32(data, 0);
            if (sig != 0x9E2A83C1u && sig != 0x9E2A83C2u)
                throw new InvalidDataException($"Not an Unreal package: {ukxPath}");

            uint ncnt = BitConverter.ToUInt32(data, 12);
            uint noff = BitConverter.ToUInt32(data, 16);
            uint ecnt = BitConverter.ToUInt32(data, 20);
            uint eoff = BitConverter.ToUInt32(data, 24);
            uint icnt = BitConverter.ToUInt32(data, 28);
            uint ioff = BitConverter.ToUInt32(data, 32);

            var latin1 = Encoding.GetEncoding(28591);
            var names = new List<string>((int)ncnt);
            int pos = (int)noff;
            for (int i = 0; i < ncnt; i++)
            {
                int ln = ReadCompact(data, ref pos);
                names.Add(ln > 1 ? latin1.GetString(data, pos, ln - 1) : string.Empty);
                pos += ln + 4;
            }

            var imports = new List<(string cls, string nm)>((int)icnt);
            var importsRaw = new List<(int cp, int cn, int outer, int nm)>((int)icnt);
            pos = (int)ioff;
            for (int i = 0; i < icnt; i++)
            {
                int cp = ReadCompact(data, ref pos);
                int cn = ReadCompact(data, ref pos);
                int outer = BitConverter.ToInt32(data, pos); pos += 4;
                int nm = ReadCompact(data, ref pos);
                imports.Add((names[cn], names[nm]));
                importsRaw.Add((cp, cn, outer, nm));
            }

            var exports = new List<(string cls, string nm, int soff, int ssz)>((int)ecnt);
            pos = (int)eoff;
            for (int i = 0; i < ecnt; i++)
            {
                int cls = ReadCompact(data, ref pos);
                ReadCompact(data, ref pos); // super
                pos += 4; // package index
                int nm = ReadCompact(data, ref pos);
                pos += 4; // object flags
                int ssz = ReadCompact(data, ref pos);
                int soff = ssz > 0 ? ReadCompact(data, ref pos) : 0;
                string clsName = cls < 0 ? imports[-cls - 1].nm : (cls > 0 ? names[cls] : "Class");
                exports.Add((clsName, names[nm], soff, ssz));
            }

            int matchIdx = exports.FindIndex(e => e.cls == "SkeletalMesh" && e.nm.Equals(meshName, StringComparison.OrdinalIgnoreCase));
            if (matchIdx < 0)
                throw new KeyNotFoundException($"SkeletalMesh '{meshName}' not found in {ukxPath}");

            var target = exports[matchIdx];
            byte[] buf = new byte[target.ssz];
            Buffer.BlockCopy(data, target.soff, buf, 0, target.ssz);

            pos = SkipProperties(buf, 0, names);
            pos += 25 + 16 + 8; // FBox + FSphere + MeshVersion/VertexCount
            int vertsCnt = ReadCompact(buf, ref pos);
            if (vertsCnt != 0) throw new InvalidDataException($"Unexpected legacy vertex count {vertsCnt} in {target.nm}");

            int matCnt = ReadCompact(buf, ref pos);
            var mesh = new UkxSkeletalMesh { Name = target.nm };
            for (int i = 0; i < matCnt; i++)
            {
                int mref = ReadCompact(buf, ref pos);
                if (mref < 0)
                {
                    mesh.Materials.Add(imports[-mref - 1].nm);
                    mesh.MaterialPaths.Add(FullImportPath(importsRaw, names, mref));
                }
                else if (mref > 0)
                {
                    mesh.Materials.Add(exports[mref - 1].nm);
                    mesh.MaterialPaths.Add(exports[mref - 1].nm);
                }
                else
                {
                    mesh.Materials.Add("None");
                    mesh.MaterialPaths.Add("None");
                }
            }

            mesh.Scale = new Vec3(BitConverter.ToSingle(buf, pos), BitConverter.ToSingle(buf, pos + 4), BitConverter.ToSingle(buf, pos + 8)); pos += 12;
            mesh.Origin = new Vec3(BitConverter.ToSingle(buf, pos), BitConverter.ToSingle(buf, pos + 4), BitConverter.ToSingle(buf, pos + 8)); pos += 12;
            mesh.RotPitch = BitConverter.ToInt32(buf, pos);
            mesh.RotYaw = BitConverter.ToInt32(buf, pos + 4);
            mesh.RotRoll = BitConverter.ToInt32(buf, pos + 8);
            pos += 12;

            // Locate tail 4 contiguous TLazyArrays: Points(12B), Wedges(10B), Faces(12B), Influences(8B)
            int n = buf.Length;
            int p0 = 0, c0 = 0, p1 = 0, c1 = 0, p2 = 0, c2 = 0, p3 = 0, c3 = 0;
            bool foundHit = false;
            int soffBase = target.soff;
            for (int o = (int)(n * 0.25); o < n - 40; o++)
            {
                uint s0 = BitConverter.ToUInt32(buf, o);
                if (!(soffBase + o + 16 < s0 && s0 < soffBase + n - 30)) continue;
                int t0 = o + 4;
                int tc0 = ReadCompact(buf, ref t0);
                int e0 = (int)s0 - soffBase;
                if (tc0 <= 10 || (e0 - t0) != tc0 * 12) continue;

                uint s1 = BitConverter.ToUInt32(buf, e0);
                if (!(soffBase + e0 + 16 < s1 && s1 < soffBase + n - 20)) continue;
                int t1 = e0 + 4;
                int tc1 = ReadCompact(buf, ref t1);
                int e1 = (int)s1 - soffBase;
                if (tc1 <= 10 || (e1 - t1) != tc1 * 10) continue;

                uint s2 = BitConverter.ToUInt32(buf, e1);
                if (!(soffBase + e1 + 16 < s2 && s2 < soffBase + n - 10)) continue;
                int t2 = e1 + 4;
                int tc2 = ReadCompact(buf, ref t2);
                int e2 = (int)s2 - soffBase;
                if (tc2 <= 10 || (e2 - t2) != tc2 * 12) continue;

                uint s3 = BitConverter.ToUInt32(buf, e2);
                if (!(soffBase + e2 + 16 < s3 && s3 <= soffBase + n)) continue;
                int t3 = e2 + 4;
                int tc3 = ReadCompact(buf, ref t3);
                int e3 = (int)s3 - soffBase;
                if (tc3 <= 10 || (e3 - t3) != tc3 * 8) continue;

                p0 = t0; c0 = tc0; p1 = t1; c1 = tc1; p2 = t2; c2 = tc2; p3 = t3; c3 = tc3;
                foundHit = true;
                break;
            }
            if (!foundHit) throw new InvalidDataException($"Failed to locate raw SkeletalMesh geometry tables in {target.nm}");

            var rootIds = new HashSet<int>();
            for (int i = 0; i < names.Count; i++)
            {
                string nm = names[i];
                if (nm == "RootBone" || nm == "Bip01" || nm == "Root" || nm == "Weapon" || nm == "Hands" || nm == "Dummy01" || nm == "root")
                    rootIds.Add(i);
            }

            List<UkxBone> bones = null;
            for (int o = pos; o < p0 - 120; o++)
            {
                int cnt = buf[o];
                if (cnt < 4 || cnt > 120) continue;
                int p = o + 1;
                int nid0 = ReadCompact(buf, ref p);
                if (!rootIds.Contains(nid0) || p + 56 > buf.Length) continue;
                uint flags0 = BitConverter.ToUInt32(buf, p);
                int par0 = BitConverter.ToInt32(buf, p + 52);
                if (flags0 != 0 || par0 != 0) continue;

                p = o + 1;
                bool ok = true;
                var tmp = new List<UkxBone>(cnt);
                for (int bi = 0; bi < cnt; bi++)
                {
                    if (p >= buf.Length - 56) { ok = false; break; }
                    int nid = ReadCompact(buf, ref p);
                    if (nid < 0 || nid >= names.Count) { ok = false; break; }
                    var b = new UkxBone
                    {
                        Name = names[nid],
                        Flags = BitConverter.ToUInt32(buf, p),
                        Orientation = new Quat(BitConverter.ToSingle(buf, p + 4), BitConverter.ToSingle(buf, p + 8), BitConverter.ToSingle(buf, p + 12), BitConverter.ToSingle(buf, p + 16)),
                        Position = new Vec3(BitConverter.ToSingle(buf, p + 20), BitConverter.ToSingle(buf, p + 24), BitConverter.ToSingle(buf, p + 28)),
                        Length = BitConverter.ToSingle(buf, p + 32),
                        Size = new Vec3(BitConverter.ToSingle(buf, p + 36), BitConverter.ToSingle(buf, p + 40), BitConverter.ToSingle(buf, p + 44)),
                        NumChildren = BitConverter.ToInt32(buf, p + 48),
                        ParentIndex = BitConverter.ToInt32(buf, p + 52),
                    };
                    p += 56;
                    tmp.Add(b);
                }
                if (ok) { bones = tmp; break; }
            }
            if (bones == null) throw new InvalidDataException($"Failed to locate RefSkeleton in {target.nm}");
            mesh.Bones = bones;

            for (int i = 0; i < c0; i++)
            {
                int off = p0 + i * 12;
                mesh.Points.Add(new Vec3(BitConverter.ToSingle(buf, off), BitConverter.ToSingle(buf, off + 4), BitConverter.ToSingle(buf, off + 8)));
            }
            for (int i = 0; i < c1; i++)
            {
                int off = p1 + i * 10;
                mesh.Wedges.Add(new UkxWedge { PointIndex = BitConverter.ToUInt16(buf, off), U = BitConverter.ToSingle(buf, off + 2), V = BitConverter.ToSingle(buf, off + 6) });
            }
            for (int i = 0; i < c2; i++)
            {
                int off = p2 + i * 12;
                mesh.Faces.Add(new UkxFace
                {
                    W0 = BitConverter.ToUInt16(buf, off),
                    W1 = BitConverter.ToUInt16(buf, off + 2),
                    W2 = BitConverter.ToUInt16(buf, off + 4),
                    MatIndex = buf[off + 6],
                    AuxMat = buf[off + 7],
                    Smoothing = BitConverter.ToUInt32(buf, off + 8),
                });
            }
            for (int i = 0; i < c3; i++)
            {
                int off = p3 + i * 8;
                mesh.Influences.Add(new UkxInfluence
                {
                    Weight = BitConverter.ToSingle(buf, off),
                    PointIndex = BitConverter.ToUInt16(buf, off + 4),
                    BoneIndex = BitConverter.ToUInt16(buf, off + 6),
                });
            }
            return mesh;
        }

        public static void WriteChunkHeader(BinaryWriter bw, string tag, int size, int count)
        {
            byte[] tagBytes = new byte[20];
            byte[] src = Encoding.ASCII.GetBytes(tag);
            Buffer.BlockCopy(src, 0, tagBytes, 0, Math.Min(20, src.Length));
            bw.Write(tagBytes);
            bw.Write(2003321);
            bw.Write(size);
            bw.Write(count);
        }

        public static void WriteFixedString(BinaryWriter bw, string text, int len)
        {
            byte[] buf = new byte[len];
            if (!string.IsNullOrEmpty(text))
            {
                byte[] src = Encoding.ASCII.GetBytes(text);
                Buffer.BlockCopy(src, 0, buf, 0, Math.Min(len - 1, src.Length));
            }
            bw.Write(buf);
        }

        public static byte[] BuildPskBytes(UkxSkeletalMesh mesh)
        {
            using (var ms = new MemoryStream())
            using (var bw = new BinaryWriter(ms, Encoding.ASCII))
            {
                WriteChunkHeader(bw, "ACTRHEAD", 0, 0);

                WriteChunkHeader(bw, "PNTS0000", 12, mesh.Points.Count);
                foreach (var pt in mesh.Points) { bw.Write(pt.X); bw.Write(-pt.Y); bw.Write(pt.Z); }

                byte[] wedgeMat = new byte[mesh.Wedges.Count];
                foreach (var f in mesh.Faces)
                {
                    wedgeMat[f.W0] = f.MatIndex;
                    wedgeMat[f.W1] = f.MatIndex;
                    wedgeMat[f.W2] = f.MatIndex;
                }
                WriteChunkHeader(bw, "VTXW0000", 16, mesh.Wedges.Count);
                for (int i = 0; i < mesh.Wedges.Count; i++)
                {
                    var w = mesh.Wedges[i];
                    bw.Write((uint)w.PointIndex);
                    bw.Write(w.U);
                    bw.Write(w.V);
                    bw.Write(wedgeMat[i]);
                    bw.Write((byte)0);
                    bw.Write((ushort)0);
                }

                WriteChunkHeader(bw, "FACE0000", 12, mesh.Faces.Count);
                foreach (var f in mesh.Faces)
                {
                    bw.Write(f.W0);
                    bw.Write(f.W2);
                    bw.Write(f.W1);
                    bw.Write(f.MatIndex);
                    bw.Write(f.AuxMat);
                    bw.Write(f.Smoothing);
                }

                var mats = mesh.Materials.Count > 0 ? mesh.Materials : new List<string> { "Material0" };
                WriteChunkHeader(bw, "MATT0000", 88, mats.Count);
                for (int i = 0; i < mats.Count; i++)
                {
                    WriteFixedString(bw, mats[i], 64);
                    bw.Write(i); bw.Write(0u); bw.Write(0); bw.Write(0u); bw.Write(0); bw.Write(0);
                }

                WriteChunkHeader(bw, "REFSKELT", 120, mesh.Bones.Count);
                foreach (var b in mesh.Bones)
                {
                    WriteFixedString(bw, b.Name, 64);
                    bw.Write(b.Flags);
                    bw.Write(b.NumChildren);
                    bw.Write(b.ParentIndex);
                    bw.Write(b.Orientation.X);
                    bw.Write(-b.Orientation.Y);
                    bw.Write(b.Orientation.Z);
                    bw.Write(-b.Orientation.W);
                    bw.Write(b.Position.X);
                    bw.Write(-b.Position.Y);
                    bw.Write(b.Position.Z);
                    bw.Write(b.Length);
                    bw.Write(b.Size.X);
                    bw.Write(b.Size.Y);
                    bw.Write(b.Size.Z);
                }

                WriteChunkHeader(bw, "RAWWEIGHTS", 12, mesh.Influences.Count);
                foreach (var inf in mesh.Influences)
                {
                    bw.Write(inf.Weight);
                    bw.Write((int)inf.PointIndex);
                    bw.Write((int)inf.BoneIndex);
                }

                bw.Flush();
                return ms.ToArray();
            }
        }
    }
}
