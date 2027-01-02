using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;

namespace KfvrLauncher.Core
{
    /// <summary>
    /// Zero-Python pure C# builder for KFVRLocalHands.u (NativeHandLeft/Right + NativeHandArmLeft/Right).
    /// Bakes 1.18x hand/finger scale into hand vertices & finger bones while keeping forearm sleeves
    /// at exact 1.00x unscaled proportions across a smooth C1 Hermite wrist blend, plus KFVRHandsRev0245!
    /// </summary>
    public static class LocalHandsBuilder
    {
        private const float HandScaleBoost = 1.18f;
        private const float WristBlendStart = -1.6f;
        private const float WristBlendEnd = 0.3f;

        private static readonly string[] FingerSuffixes =
        {
            "Thumb1","Thumb2","Thumb3",
            "Finger11","Finger12","Finger13",
            "Finger21","Finger22","Finger23",
            "Finger32","Finger33","Finger34",
            "Finger42","Finger43","Finger44"
        };

        private static readonly string[] NewBoneNames =
        {
            "Palm",
            "Thumb1","Thumb2","Thumb3",
            "Index1","Index2","Index3",
            "Middle1","Middle2","Middle3",
            "Ring1","Ring2","Ring3",
            "Little1","Little2","Little3"
        };

        private static float WristHandScale(float x)
        {
            if (x <= WristBlendStart) return 1.0f;
            if (x >= WristBlendEnd) return HandScaleBoost;
            float s = (x - WristBlendStart) / (WristBlendEnd - WristBlendStart);
            float w = s * s * (3.0f - 2.0f * s);
            return 1.0f + (HandScaleBoost - 1.0f) * w;
        }

        private sealed class HandVert
        {
            public Vec3 Pos;
            public float U, V;
            public Dictionary<int, float> Influences;
        }

        private static (byte[] Psk, byte[] Psa) ExtractHandFromPsk(byte[] pskBytes, bool left, float cutX)
        {
            // Parse PSK chunks produced by UkxMeshReader.BuildPskBytes
            var points = new List<Vec3>();
            var wedges = new List<(uint pt, float u, float v, byte mat)>();
            var faces = new List<(ushort a, ushort b, ushort c, byte mat, byte aux, uint sm)>();
            var bones = new List<(string name, uint flags, int nchild, int par, Quat q, Vec3 pos)>();
            var weights = new Dictionary<int, List<(float w, int b)>>();

            using (var ms = new MemoryStream(pskBytes))
            using (var br = new BinaryReader(ms, Encoding.ASCII))
            {
                while (ms.Position + 32 <= ms.Length)
                {
                    string tag = Encoding.ASCII.GetString(br.ReadBytes(20)).TrimEnd('\0');
                    br.ReadInt32(); // version
                    int size = br.ReadInt32();
                    int count = br.ReadInt32();
                    long next = ms.Position + (long)size * count;
                    if (tag == "PNTS0000")
                    {
                        for (int i = 0; i < count; i++) points.Add(new Vec3(br.ReadSingle(), br.ReadSingle(), br.ReadSingle()));
                    }
                    else if (tag == "VTXW0000")
                    {
                        for (int i = 0; i < count; i++)
                        {
                            uint pt = br.ReadUInt32();
                            float u = br.ReadSingle(), v = br.ReadSingle();
                            byte mat = br.ReadByte();
                            br.ReadBytes(3);
                            wedges.Add((pt, u, v, mat));
                        }
                    }
                    else if (tag == "FACE0000")
                    {
                        for (int i = 0; i < count; i++)
                            faces.Add((br.ReadUInt16(), br.ReadUInt16(), br.ReadUInt16(), br.ReadByte(), br.ReadByte(), br.ReadUInt32()));
                    }
                    else if (tag == "REFSKELT")
                    {
                        for (int i = 0; i < count; i++)
                        {
                            string nm = Encoding.ASCII.GetString(br.ReadBytes(64)).Split('\0')[0];
                            uint fl = br.ReadUInt32();
                            int nc = br.ReadInt32(), par = br.ReadInt32();
                            var q = new Quat(br.ReadSingle(), br.ReadSingle(), br.ReadSingle(), br.ReadSingle());
                            var pos = new Vec3(br.ReadSingle(), br.ReadSingle(), br.ReadSingle());
                            br.ReadBytes(16); // length + size
                            bones.Add((nm, fl, nc, par, q, pos));
                        }
                    }
                    else if (tag == "RAWWEIGHTS")
                    {
                        for (int i = 0; i < count; i++)
                        {
                            float w = br.ReadSingle();
                            int p = br.ReadInt32(), b = br.ReadInt32();
                            if (!weights.TryGetValue(p, out var lst)) { lst = new List<(float, int)>(); weights[p] = lst; }
                            lst.Add((w, b));
                        }
                    }
                    ms.Position = next;
                }
            }

            string side = left ? "L" : "R";
            string prefix = "Hands_" + side + "Arm";
            int FindBone(string nm) => bones.FindIndex(b => b.name == nm);
            int palm = FindBone(prefix + "Palm");
            var selected = new int[16];
            selected[0] = palm;
            for (int i = 0; i < 15; i++) selected[i + 1] = FindBone(prefix + FingerSuffixes[i]);

            var worldQ = new Quat[bones.Count];
            var worldP = new Vec3[bones.Count];
            for (int i = 0; i < bones.Count; i++)
            {
                var q = bones[i].q;
                float len = (float)Math.Sqrt(q.X * q.X + q.Y * q.Y + q.Z * q.Z + q.W * q.W);
                q = new Quat(q.X / len, q.Y / len, q.Z / len, q.W / len);
                if (i > 0) q = q.Conj();
                var p = bones[i].pos;
                if (i > 0)
                {
                    int par = bones[i].par;
                    p = worldP[par] + Quat.Rotate(worldQ[par], p);
                    q = Quat.Mul(worldQ[par], q);
                }
                worldQ[i] = q;
                worldP[i] = p;
            }

            Quat pq = worldQ[palm];
            Vec3 pp = worldP[palm];
            Quat rootTurn = left ? Quat.Identity : new Quat(1, 0, 0, 0);
            Quat worldTurn = Quat.Mul(rootTurn, pq.Conj());

            var targets = new Vec3[16];
            var rotations = new Quat[16];
            var parents = new int[16];
            var offsets = new Vec3[16];
            var localRots = new Quat[16];
            rotations[0] = Quat.Identity;
            localRots[0] = Quat.Identity;

            for (int i = 1; i < 16; i++)
            {
                int old = selected[i];
                int par = ((i - 1) % 3 == 0) ? 0 : i - 1;
                Vec3 pos = Quat.Rotate(worldTurn, worldP[old] - pp) * HandScaleBoost;
                Quat ori = Quat.Mul(worldTurn, worldQ[old]);
                Vec3 off = Quat.Rotate(rotations[par].Conj(), pos - targets[par]);
                Quat rel = Quat.Mul(rotations[par].Conj(), ori);
                parents[i] = par;
                offsets[i] = off;
                targets[i] = pos;
                rotations[i] = ori;
                localRots[i] = rel.Conj();
            }

            var selectedMap = new Dictionary<int, int>();
            for (int i = 0; i < 16; i++) selectedMap[selected[i]] = i;

            int lowerArm = FindBone(prefix + "2");
            int upperArm = FindBone(prefix + "1");
            var eligible = new HashSet<int> { lowerArm };
            if (cutX < -0.5f) eligible.Add(upperArm);
            for (int i = 0; i < bones.Count; i++)
                if (i != lowerArm && eligible.Contains(bones[i].par)) eligible.Add(i);

            float SideWeight(int p)
            {
                if (!weights.TryGetValue(p, out var lst)) return 0f;
                float s = 0f;
                foreach (var it in lst) if (eligible.Contains(it.b)) s += it.w;
                return s;
            }

            Vec3 alignAxis = new Vec3(0, 0, 0);
            float alignAngle = 0f;
            if (cutX < -0.5f)
            {
                Vec3 foreV = Quat.Rotate(worldTurn, worldP[lowerArm] - pp);
                float fl = foreV.Length;
                if (fl > 1.0f)
                {
                    Vec3 d = foreV * (1.0f / fl);
                    alignAxis = new Vec3(0f, -d.Z, d.Y);
                    float an = (float)Math.Sqrt(alignAxis.Y * alignAxis.Y + alignAxis.Z * alignAxis.Z);
                    alignAngle = (float)Math.Atan2(an, -d.X);
                }
            }

            var newPoints = new List<Vec3>();
            var newWeights = new List<(float w, int pt, int bone)>();
            var newWedges = new List<(uint pt, float u, float v, byte mat)>();
            var newFaces = new List<(ushort a, ushort b, ushort c, byte mat, byte aux, uint sm)>();
            var rim = new Dictionary<string, Vec3>();
            var pointMap = new Dictionary<string, int>();

            HandVert MakeVert(int wedgeIdx)
            {
                var w = wedges[wedgeIdx];
                int p = (int)w.pt;
                var lst = weights[p];
                float total = 0f;
                foreach (var it in lst) total += it.w;
                var infs = new Dictionary<int, float>();
                foreach (var it in lst)
                {
                    int nb = selectedMap.TryGetValue(it.b, out int mapped) ? mapped : 0;
                    infs[nb] = (infs.TryGetValue(nb, out float cur) ? cur : 0f) + it.w / total;
                }
                Vec3 pos = Quat.Rotate(worldTurn, points[p] - pp);
                if (cutX < -0.5f && pos.X < 0f && alignAngle > 1e-4f)
                {
                    float s = Math.Min(1f, Math.Max(0f, -pos.X / 1.8f));
                    float blend = s * s * (3f - 2f * s);
                    pos = Quat.Rotate(Quat.FromAxisAngle(alignAxis, alignAngle * blend), pos);
                }
                float hs = (cutX >= -0.5f) ? HandScaleBoost : WristHandScale(pos.X);
                if (hs != 1.0f) pos = pos * hs;
                return new HandVert { Pos = pos, U = w.u, V = w.v, Influences = infs };
            }

            HandVert Crossing(HandVert a, HandVert b)
            {
                float t = (cutX - a.Pos.X) / (b.Pos.X - a.Pos.X);
                var pos = new Vec3(cutX, a.Pos.Y + t * (b.Pos.Y - a.Pos.Y), a.Pos.Z + t * (b.Pos.Z - a.Pos.Z));
                string rk = $"{Math.Round(pos.X, 5):F5}|{Math.Round(pos.Y, 5):F5}|{Math.Round(pos.Z, 5):F5}";
                rim[rk] = pos;
                return new HandVert
                {
                    Pos = pos,
                    U = a.U + t * (b.U - a.U),
                    V = a.V + t * (b.V - a.V),
                    Influences = new Dictionary<int, float> { [0] = 1f }
                };
            }

            void AddTri(HandVert v0, HandVert v1, HandVert v2, byte mat, uint sm)
            {
                ushort first = (ushort)newWedges.Count;
                foreach (var hv in new[] { v0, v1, v2 })
                {
                    var sorted = hv.Influences.Where(kv => kv.Value > 0f)
                        .OrderByDescending(kv => kv.Value).ThenBy(kv => kv.Key).ToList();
                    var keySb = new StringBuilder();
                    keySb.Append(BitConverter.ToInt32(BitConverter.GetBytes(hv.Pos.X), 0)).Append(':')
                         .Append(BitConverter.ToInt32(BitConverter.GetBytes(hv.Pos.Y), 0)).Append(':')
                         .Append(BitConverter.ToInt32(BitConverter.GetBytes(hv.Pos.Z), 0));
                    foreach (var kv in sorted)
                        keySb.Append('|').Append(kv.Key).Append('=').Append(BitConverter.ToInt32(BitConverter.GetBytes(kv.Value), 0));
                    string key = keySb.ToString();
                    if (!pointMap.TryGetValue(key, out int ptIdx))
                    {
                        ptIdx = newPoints.Count;
                        pointMap[key] = ptIdx;
                        newPoints.Add(hv.Pos);
                        foreach (var kv in sorted) newWeights.Add((kv.Value, ptIdx, kv.Key));
                    }
                    newWedges.Add(((uint)ptIdx, hv.U, hv.V, mat));
                }
                newFaces.Add((first, (ushort)(first + 1), (ushort)(first + 2), mat, 0, sm));
            }

            foreach (var f in faces)
            {
                if (f.mat != 1) continue;
                if (SideWeight((int)wedges[f.a].pt) < 0.5f || SideWeight((int)wedges[f.b].pt) < 0.5f || SideWeight((int)wedges[f.c].pt) < 0.5f)
                    continue;
                var poly = new[] { MakeVert(f.a), MakeVert(f.b), MakeVert(f.c) };
                var clipped = new List<HandVert>(4);
                for (int i = 0; i < 3; i++)
                {
                    var a = poly[i];
                    var b = poly[(i + 1) % 3];
                    if (a.Pos.X >= cutX) clipped.Add(a);
                    if ((a.Pos.X >= cutX) != (b.Pos.X >= cutX)) clipped.Add(Crossing(a, b));
                }
                for (int i = 1; i < clipped.Count - 1; i++)
                    AddTri(clipped[0], clipped[i], clipped[i + 1], 0, f.sm);
            }

            if (rim.Count < 6) throw new InvalidOperationException("No closed wrist intersection found in 9mm_Trip.");
            float cy = rim.Values.Average(p => p.Y);
            float cz = rim.Values.Average(p => p.Z);
            var centre = new HandVert { Pos = new Vec3(cutX, cy, cz), U = 0.5f, V = 0.5f, Influences = new Dictionary<int, float> { [0] = 1f } };
            var ring = rim.Values.OrderBy(p => Math.Atan2(p.Z - cz, p.Y - cy)).ToList();
            for (int i = 0; i < ring.Count; i++)
            {
                var ra = new HandVert { Pos = ring[i], U = 0.5f, V = 0.5f, Influences = new Dictionary<int, float> { [0] = 1f } };
                var rb = new HandVert { Pos = ring[(i + 1) % ring.Count], U = 0.5f, V = 0.5f, Influences = new Dictionary<int, float> { [0] = 1f } };
                AddTri(centre, ra, rb, 1, 1);
            }

            // Serialize PSK
            byte[] outPsk;
            using (var ms = new MemoryStream())
            using (var bw = new BinaryWriter(ms, Encoding.ASCII))
            {
                UkxMeshReader.WriteChunkHeader(bw, "ACTRHEAD", 0, 0);
                UkxMeshReader.WriteChunkHeader(bw, "PNTS0000", 12, newPoints.Count);
                foreach (var pt in newPoints) { bw.Write(pt.X); bw.Write(pt.Y); bw.Write(pt.Z); }
                UkxMeshReader.WriteChunkHeader(bw, "VTXW0000", 16, newWedges.Count);
                foreach (var w in newWedges) { bw.Write(w.pt); bw.Write(w.u); bw.Write(w.v); bw.Write(w.mat); bw.Write((byte)0); bw.Write((ushort)0); }
                UkxMeshReader.WriteChunkHeader(bw, "FACE0000", 12, newFaces.Count);
                foreach (var f in newFaces) { bw.Write(f.a); bw.Write(f.b); bw.Write(f.c); bw.Write(f.mat); bw.Write(f.aux); bw.Write(f.sm); }
                UkxMeshReader.WriteChunkHeader(bw, "MATT0000", 88, 2);
                string[] matNames = { "InstalledKFHands", "WristCap" };
                for (int i = 0; i < 2; i++)
                {
                    UkxMeshReader.WriteFixedString(bw, matNames[i], 64);
                    bw.Write(i); bw.Write(0u); bw.Write(0); bw.Write(0u); bw.Write(0); bw.Write(0);
                }
                UkxMeshReader.WriteChunkHeader(bw, "REFSKELT", 120, 16);
                WriteBones(bw, parents, offsets, localRots);
                UkxMeshReader.WriteChunkHeader(bw, "RAWWEIGHTS", 12, newWeights.Count);
                foreach (var wt in newWeights) { bw.Write(wt.w); bw.Write(wt.pt); bw.Write(wt.bone); }
                bw.Flush();
                outPsk = ms.ToArray();
            }

            // Serialize PSA
            byte[] outPsa;
            using (var ms = new MemoryStream())
            using (var bw = new BinaryWriter(ms, Encoding.ASCII))
            {
                UkxMeshReader.WriteChunkHeader(bw, "ANIMHEAD", 0, 0);
                UkxMeshReader.WriteChunkHeader(bw, "BONENAMES", 120, 16);
                WriteBones(bw, parents, offsets, localRots);
                UkxMeshReader.WriteChunkHeader(bw, "ANIMINFO", 168, 1);
                UkxMeshReader.WriteFixedString(bw, "Idle", 64);
                UkxMeshReader.WriteFixedString(bw, "None", 64);
                bw.Write(16); bw.Write(1); bw.Write(0); bw.Write(16);
                bw.Write(0f); bw.Write(1f); bw.Write(30f);
                bw.Write(0); bw.Write(0); bw.Write(1);
                UkxMeshReader.WriteChunkHeader(bw, "ANIMKEYS", 32, 16);
                for (int i = 0; i < 16; i++)
                {
                    bw.Write(offsets[i].X); bw.Write(offsets[i].Y); bw.Write(offsets[i].Z);
                    bw.Write(localRots[i].X); bw.Write(localRots[i].Y); bw.Write(localRots[i].Z); bw.Write(localRots[i].W);
                    bw.Write(1f);
                }
                bw.Flush();
                outPsa = ms.ToArray();
            }

            return (outPsk, outPsa);
        }

        private static void WriteBones(BinaryWriter bw, int[] parents, Vec3[] offsets, Quat[] localRots)
        {
            for (int i = 0; i < 16; i++)
            {
                int children = 0;
                for (int j = 0; j < 16; j++) if (j != i && parents[j] == i) children++;
                UkxMeshReader.WriteFixedString(bw, NewBoneNames[i], 64);
                bw.Write(0u);
                bw.Write(children);
                bw.Write(parents[i]);
                bw.Write(localRots[i].X); bw.Write(localRots[i].Y); bw.Write(localRots[i].Z); bw.Write(localRots[i].W);
                bw.Write(offsets[i].X); bw.Write(offsets[i].Y); bw.Write(offsets[i].Z);
                bw.Write(0f); bw.Write(0f); bw.Write(0f); bw.Write(0f);
            }
        }

        public static string EnsureCompilerWorkspace(KfvrLayout layout, string gameDir, string uccPath)
        {
            string kfGame = Path.GetFullPath(gameDir).TrimEnd('\\', '/');
            string srcSys = Path.Combine(kfGame, "System");
            string compRoot = Path.Combine(layout.PersistRoot, "compiler");
            string compSys = Path.Combine(compRoot, "System");
            Directory.CreateDirectory(compSys);

            foreach (string f in Directory.GetFiles(srcSys))
            {
                string ext = Path.GetExtension(f).ToLowerInvariant();
                string nm = Path.GetFileName(f);
                if (ext != ".dll" && ext != ".u" && ext != ".int" && !nm.Equals("ucc.exe", StringComparison.OrdinalIgnoreCase))
                    continue;
                if (nm.Equals("KFVRLocalHands.u", StringComparison.OrdinalIgnoreCase) || nm.Equals("KFVRLocalWeapons.u", StringComparison.OrdinalIgnoreCase))
                    continue;
                string dst = Path.Combine(compSys, nm);
                var fi = new FileInfo(f);
                if (!File.Exists(dst) || new FileInfo(dst).Length != fi.Length)
                    File.Copy(f, dst, true);
            }
            File.Copy(uccPath, Path.Combine(compSys, "ucc.exe"), true);
            if (File.Exists(layout.NetPackageSrc))
                File.Copy(layout.NetPackageSrc, Path.Combine(compSys, "KFVRNetCrossplay.u"), true);
            if (File.Exists(layout.PackageSrc))
                File.Copy(layout.PackageSrc, Path.Combine(compSys, "KFVRGameplay.u"), true);
            File.Copy(Path.Combine(srcSys, "defuser.ini"), Path.Combine(compSys, "User.ini"), true);
            return compRoot;
        }

        public static string BuildAndInstall(KfvrLayout layout, string gameDir, Action<string> log = null)
        {
            string kfGame = Path.GetFullPath(gameDir).TrimEnd('\\', '/');
            if (!File.Exists(Path.Combine(kfGame, @"System\KillingFloor.exe")))
                throw new InvalidOperationException("Select a valid Killing Floor 1 install folder first.");

            string ucc = SteamLocator.FindSdkUcc(kfGame);
            if (string.IsNullOrWhiteSpace(ucc))
                throw new InvalidOperationException("Killing Floor SDK (ucc.exe) not found. Install the free 'Killing Floor SDK' tool in Steam (App ID 1260), then retry.");

            log?.Invoke("Extracting 9mm_Trip hands & forearms directly from KF_Weapons_Trip.ukx (pure C#, zero Python)...");
            string ukxPath = Path.Combine(kfGame, @"Animations\KF_Weapons_Trip.ukx");
            var raw = UkxMeshReader.ExtractSkeletalMesh(ukxPath, "9mm_Trip");
            byte[] sourcePsk = UkxMeshReader.BuildPskBytes(raw);

            string compRoot = EnsureCompilerWorkspace(layout, kfGame, ucc);
            string compSys = Path.Combine(compRoot, "System");
            string pkgDir = Path.Combine(compRoot, "KFVRLocalHands");
            string modelsDir = Path.Combine(pkgDir, "Models");
            string classesDir = Path.Combine(pkgDir, "Classes");
            Directory.CreateDirectory(modelsDir);
            Directory.CreateDirectory(classesDir);

            var ucLines = new List<string> { "class KFVRLocalHandAssets extends Object;" };
            foreach (var (variant, cutX) in new[] { ("NativeHand", 0.0f), ("NativeHandArm", -8.2f) })
            {
                foreach (bool left in new[] { false, true })
                {
                    string name = variant + (left ? "Left" : "Right");
                    var (mesh, anim) = ExtractHandFromPsk(sourcePsk, left, cutX);
                    File.WriteAllBytes(Path.Combine(modelsDir, name + ".psk"), mesh);
                    File.WriteAllBytes(Path.Combine(modelsDir, name + ".psa"), anim);
                    ucLines.Add($"#exec MESH MODELIMPORT MESH={name} MODELFILE=Models\\{name}.psk");
                    ucLines.Add($"#exec MESH ORIGIN MESH={name} X=0 Y=0 Z=0 YAW=0 PITCH=0 ROLL=0");
                    ucLines.Add($"#exec MESH SCALE MESH={name} X=1 Y=1 Z=1");
                    ucLines.Add($"#exec ANIM IMPORT ANIM={name}Anim ANIMFILE=Models\\{name}.psa IMPORTSEQS=1");
                    ucLines.Add($"#exec ANIM DIGEST ANIM={name}Anim VERBOSE USERAWINFO");
                    ucLines.Add($"#exec MESH DEFAULTANIM MESH={name} ANIM={name}Anim");
                }
            }
            File.WriteAllText(Path.Combine(classesDir, "KFVRLocalHandAssets.uc"), string.Join("\r\n", ucLines) + "\r\n", Encoding.ASCII);
            File.WriteAllText(Path.Combine(classesDir, "KFVRHandsRev0245.uc"), "class KFVRHandsRev0245 extends Object;\r\n", Encoding.ASCII);

            // Build isolated make INI
            string defIni = File.ReadAllText(Path.Combine(kfGame, @"System\Default.ini"), Encoding.Default);
            var iniLines = new List<string>();
            foreach (string rawLine in defIni.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None))
            {
                string line = rawLine;
                if (line.StartsWith("EditPackages=", StringComparison.OrdinalIgnoreCase))
                {
                    string pkg = line.Substring("EditPackages=".Length).Trim();
                    if (!File.Exists(Path.Combine(compSys, pkg + ".u"))) continue;
                }
                else if (line.StartsWith("Paths=", StringComparison.OrdinalIgnoreCase))
                {
                    string val = line.Substring("Paths=".Length).Trim().Replace('\\', '/');
                    if (val.StartsWith("../system/", StringComparison.OrdinalIgnoreCase)) line = "Paths=../System/*.u";
                    else if (val.StartsWith("../")) line = "Paths=" + Path.Combine(kfGame, val.Substring(3).Replace('/', '\\'));
                }
                iniLines.Add(line);
            }
            int lastEdit = iniLines.FindLastIndex(l => l.StartsWith("EditPackages=", StringComparison.OrdinalIgnoreCase));
            int ins = lastEdit >= 0 ? lastEdit + 1 : iniLines.Count;
            iniLines.Insert(ins, "EditPackages=KFVRLocalHands");
            string iniPath = Path.Combine(compSys, "KFVRHandsMake.ini");
            File.WriteAllText(iniPath, string.Join("\r\n", iniLines) + "\r\n", Encoding.ASCII);

            string output = Path.Combine(compSys, "KFVRLocalHands.u");
            if (File.Exists(output)) File.Delete(output);

            log?.Invoke("Compiling KFVRLocalHands.u via Killing Floor SDK ucc.exe...");
            RunUccHidden(compSys, "make ini=KFVRHandsMake.ini -unattended", Path.Combine(layout.LogDir, "build-hands.log"), 90000);
            if (!File.Exists(output))
                throw new InvalidOperationException("KFVRLocalHands.u compilation failed. Inspect build-hands.log in logs.");

            string dst = Path.Combine(kfGame, @"System\KFVRLocalHands.u");
            SessionRunner.AtomicCopyFile(output, dst);
            return dst;
        }

        public static void RunUccHidden(string workingDir, string args, string logPath, int timeoutMs)
        {
            var psi = new ProcessStartInfo
            {
                FileName = Path.Combine(workingDir, "ucc.exe"),
                Arguments = args,
                WorkingDirectory = workingDir,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            using (var proc = Process.Start(psi))
            {
                string stdout = proc.StandardOutput.ReadToEnd();
                string stderr = proc.StandardError.ReadToEnd();
                if (!proc.WaitForExit(timeoutMs))
                {
                    try { proc.Kill(); } catch { }
                    throw new TimeoutException("ucc.exe timed out while building local VR assets.");
                }
                string combined = stdout + "\r\n" + stderr;
                try { File.WriteAllText(logPath, combined, new UTF8Encoding(false)); } catch { }
                if (proc.ExitCode != 0)
                {
                    string tail = combined.Length > 1200 ? combined.Substring(combined.Length - 1200) : combined;
                    throw new InvalidOperationException($"ucc.exe exited with code {proc.ExitCode}:\r\n{tail}");
                }
            }
        }
    }
}
