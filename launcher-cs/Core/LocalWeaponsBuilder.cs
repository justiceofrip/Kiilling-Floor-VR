using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

namespace KfvrLauncher.Core
{
    /// <summary>
    /// Zero-Python pure C# builder for KFVRLocalWeapons.u (solid 360-degree VR meshes for all 9
    /// incomplete stock Tripwire 1st-person viewmodels, including FN FAL recessed ejection port &
    /// stepped bolt carrier, tagged with KFVRWeaponsRev0238).
    /// </summary>
    public static class LocalWeaponsBuilder
    {
        private sealed class WeaponSpec
        {
            public string Ukx, StockMesh, StockAnim, OutMesh;
            public bool MirrorRight, CapRear;
            public float? MaxMirrorDy;
        }

        private static readonly WeaponSpec[] Specs =
        {
            new WeaponSpec { Ukx="KF_Weapons2_Trip.ukx", StockMesh="M14_EBR_Trip",      StockAnim="M14_EBR_anim",      OutMesh="M14_EBR_VR",      MirrorRight=true,  MaxMirrorDy=null, CapRear=true  },
            new WeaponSpec { Ukx="KF_Weapons2_Trip.ukx", StockMesh="AK47_Trip",         StockAnim="AK47_anim",         OutMesh="AK47_VR",         MirrorRight=true,  MaxMirrorDy=null, CapRear=true  },
            new WeaponSpec { Ukx="KF_Weapons_Trip.ukx",  StockMesh="Bullpup_Trip",      StockAnim="BullPup_anim",      OutMesh="Bullpup_VR",      MirrorRight=true,  MaxMirrorDy=null, CapRear=true  },
            new WeaponSpec { Ukx="KF_Weapons2_Trip.ukx", StockMesh="SCAR_Trip",         StockAnim="SCAR_anim",         OutMesh="SCAR_VR",         MirrorRight=true,  MaxMirrorDy=null, CapRear=true  },
            new WeaponSpec { Ukx="KF_Weapons_Trip.ukx",  StockMesh="Flamethrower_Trip", StockAnim="Flamethrower_anim", OutMesh="Flamethrower_VR", MirrorRight=true,  MaxMirrorDy=3.4f, CapRear=true  },
            new WeaponSpec { Ukx="KF_Weapons2_Trip.ukx", StockMesh="M32_MGL_Trip",      StockAnim="M32_MGL_anim",      OutMesh="M32_MGL_VR",      MirrorRight=true,  MaxMirrorDy=2.4f, CapRear=false },
            new WeaponSpec { Ukx="KF_Weapons_Trip.ukx",  StockMesh="Winchester_Trip",   StockAnim="Winchester_anim",   OutMesh="Winchester_VR",   MirrorRight=false, MaxMirrorDy=null, CapRear=true  },
            new WeaponSpec { Ukx="KF_Weapons2_Trip.ukx", StockMesh="M79_Trip",          StockAnim="M79_anim",          OutMesh="M79_VR",          MirrorRight=false, MaxMirrorDy=null, CapRear=true  },
            new WeaponSpec { Ukx="KF_Wep_Fal_Acog.ukx",  StockMesh="FAL_ACOG",          StockAnim="FAL_ACOG_anim",     OutMesh="FAL_ACOG_VR",     MirrorRight=true,  MaxMirrorDy=null, CapRear=true  },
        };

        private static readonly string[] SkipMirrorKeywords =
        {
            "bolt","charging","eject","shell","bullet","hammer",
            "release","selector","safety","light","laser","gauge","pressure","dial"
        };

        private static Dictionary<string, Vec3> BoneWorldPositions(List<UkxBone> bones)
        {
            var wp = new Vec3[bones.Count];
            var wq = new Quat[bones.Count];
            var map = new Dictionary<string, Vec3>(StringComparer.OrdinalIgnoreCase);
            for (int i = 0; i < bones.Count; i++)
            {
                var b = bones[i];
                if (i == 0)
                {
                    wp[i] = b.Position;
                    wq[i] = b.Orientation;
                }
                else
                {
                    int par = b.ParentIndex;
                    Vec3 rt = Quat.Rotate(wq[par].Conj(), b.Position);
                    wp[i] = wp[par] + rt;
                    wq[i] = Quat.Mul(b.Orientation, wq[par]);
                }
                map[b.Name] = wp[i];
            }
            return map;
        }

        private static (Vec3 Nrm, float Area) TriNormal(Vec3 a, Vec3 b, Vec3 c)
        {
            Vec3 ab = b - a, ac = c - a;
            float nx = -(ab.Y * ac.Z - ab.Z * ac.Y);
            float ny = -(ab.Z * ac.X - ab.X * ac.Z);
            float nz = -(ab.X * ac.Y - ab.Y * ac.X);
            float nl = (float)Math.Sqrt(nx * nx + ny * ny + nz * nz);
            if (nl < 1e-7f) return (new Vec3(0, 0, 0), 0f);
            return (new Vec3(nx / nl, ny / nl, nz / nl), 0.5f * nl);
        }

        private struct SurfSample { public float X, Y, Z, Nx, Ny, Nz; }

        private sealed class GunTri
        {
            public Vec3 A, B, C, Nrm;
            public float Area;
            public ushort W0, W1, W2;
            public byte Mat, Aux;
            public uint Sm;
            public bool IsSkip;
        }

        private static (int AddedMirror, int AddedCap) RepairWeaponMesh(UkxSkeletalMesh mesh, WeaponSpec spec)
        {
            var bones = mesh.Bones;
            var points = mesh.Points;
            var wedges = mesh.Wedges;
            var faces = mesh.Faces;
            var influences = mesh.Influences;

            var wmap = BoneWorldPositions(bones);
            var handBones = new HashSet<int>();
            var skipBones = new HashSet<int>();
            for (int i = 0; i < bones.Count; i++)
            {
                string low = bones[i].Name.ToLowerInvariant();
                if (low.Contains("hand") || low.Contains("sleeve") || low.Contains("arm"))
                {
                    handBones.Add(i);
                    skipBones.Add(i);
                }
                else if (SkipMirrorKeywords.Any(k => low.Contains(k)))
                {
                    skipBones.Add(i);
                }
            }

            var ptInfs = new Dictionary<int, List<(float w, ushort b)>>();
            var ptDomBone = new Dictionary<int, (float w, int b)>();
            foreach (var inf in influences)
            {
                int pi = inf.PointIndex;
                if (!ptInfs.TryGetValue(pi, out var lst)) { lst = new List<(float, ushort)>(); ptInfs[pi] = lst; }
                lst.Add((inf.Weight, inf.BoneIndex));
                if (!ptDomBone.TryGetValue(pi, out var cur) || inf.Weight > cur.w)
                    ptDomBone[pi] = (inf.Weight, inf.BoneIndex);
            }

            float ySym = 0f;
            bool foundSym = false;
            foreach (string cand in new[] { "tip", "Tip_Right", "M14_EBR", "AK47", "Bullpup", "SCAR", "Flamethrower", "M32", "Upper_Reciever", "Trigger" })
            {
                if (wmap.TryGetValue(cand, out Vec3 pos)) { ySym = pos.Y; foundSym = true; break; }
            }

            var gunPts = new List<Vec3>();
            for (int pi = 0; pi < points.Count; pi++)
            {
                int b = ptDomBone.TryGetValue(pi, out var d) ? d.b : -1;
                if (!handBones.Contains(b)) gunPts.Add(points[pi]);
            }
            if (!foundSym || Math.Abs(ySym) > 0.05f)
            {
                var xbins = new Dictionary<int, List<float>>();
                foreach (var pt in gunPts)
                {
                    int k = (int)Math.Round(pt.X / 2.0f);
                    if (!xbins.TryGetValue(k, out var ys)) { ys = new List<float>(); xbins[k] = ys; }
                    ys.Add(pt.Y);
                }
                var mids = new List<float>();
                foreach (var ys in xbins.Values)
                {
                    if (ys.Count < 12) continue;
                    float mn = ys.Min(), mx = ys.Max();
                    if (mx - mn < 6.0f) mids.Add(0.5f * (mn + mx));
                }
                if (mids.Count > 0)
                {
                    mids.Sort();
                    float est = mids[mids.Count / 2];
                    if (Math.Abs(est - ySym) < 1.5f) ySym = est;
                }
            }

            const float cell = 0.30f;
            var grid = new Dictionary<(int, int, int), List<SurfSample>>();
            void AddSample(float sx, float sy, float sz, Vec3 nrm)
            {
                var key = ((int)Math.Floor(sx / cell), (int)Math.Floor(sy / cell), (int)Math.Floor(sz / cell));
                if (!grid.TryGetValue(key, out var lst)) { lst = new List<SurfSample>(); grid[key] = lst; }
                lst.Add(new SurfSample { X = sx, Y = sy, Z = sz, Nx = nrm.X, Ny = nrm.Y, Nz = nrm.Z });
            }

            var gunTris = new List<GunTri>();
            foreach (var f in faces)
            {
                int i0 = wedges[f.W0].PointIndex, i1 = wedges[f.W1].PointIndex, i2 = wedges[f.W2].PointIndex;
                int b0 = ptDomBone.TryGetValue(i0, out var d0) ? d0.b : -1;
                int b1 = ptDomBone.TryGetValue(i1, out var d1) ? d1.b : -1;
                int b2 = ptDomBone.TryGetValue(i2, out var d2) ? d2.b : -1;
                if (handBones.Contains(b0) && handBones.Contains(b1)) continue;
                Vec3 a = points[i0], b = points[i1], c = points[i2];
                var (nrm, area) = TriNormal(a, b, c);
                if (area < 1e-6f) continue;
                bool isSkip = skipBones.Contains(b0) || skipBones.Contains(b1) || skipBones.Contains(b2);
                gunTris.Add(new GunTri { A = a, B = b, C = c, Nrm = nrm, Area = area, W0 = f.W0, W1 = f.W1, W2 = f.W2, Mat = f.MatIndex, Aux = f.AuxMat, Sm = f.Smoothing, IsSkip = isSkip });
                if (!isSkip)
                {
                    AddSample((a.X + b.X + c.X) / 3f, (a.Y + b.Y + c.Y) / 3f, (a.Z + b.Z + c.Z) / 3f, nrm);
                    AddSample(a.X, a.Y, a.Z, nrm);
                    AddSample(b.X, b.Y, b.Z, nrm);
                    AddSample(c.X, c.Y, c.Z, nrm);
                    AddSample(0.5f * (a.X + b.X), 0.5f * (a.Y + b.Y), 0.5f * (a.Z + b.Z), nrm);
                    AddSample(0.5f * (b.X + c.X), 0.5f * (b.Y + c.Y), 0.5f * (b.Z + c.Z), nrm);
                    AddSample(0.5f * (c.X + a.X), 0.5f * (c.Y + a.Y), 0.5f * (c.Z + a.Z), nrm);
                }
            }

            bool HasSurface(float px, float py, float pz, float nx, float ny, float nz, float radius = 0.12f, float minDot = 0.78f)
            {
                float r2 = radius * radius;
                int gx = (int)Math.Floor(px / cell), gy = (int)Math.Floor(py / cell), gz = (int)Math.Floor(pz / cell);
                for (int dx = -1; dx <= 1; dx++)
                for (int dy = -1; dy <= 1; dy++)
                for (int dz = -1; dz <= 1; dz++)
                {
                    if (!grid.TryGetValue((gx + dx, gy + dy, gz + dz), out var lst)) continue;
                    foreach (var s in lst)
                    {
                        float ddx = px - s.X, ddy = py - s.Y, ddz = pz - s.Z;
                        if (ddx * ddx + ddy * ddy + ddz * ddz <= r2 && (nx * s.Nx + ny * s.Ny + nz * s.Nz) > minDot)
                            return true;
                    }
                }
                return false;
            }

            var mirroredPtMap = new Dictionary<int, ushort>();
            var mirroredWedgeMap = new Dictionary<ushort, ushort>();
            int addedMirror = 0;
            var mirroredForCap = new List<(ushort w0, ushort w1, ushort w2, byte mat)>();

            ushort GetMirroredPoint(int origPi)
            {
                if (mirroredPtMap.TryGetValue(origPi, out ushort ex)) return ex;
                Vec3 pt = points[origPi];
                ushort newPi = (ushort)points.Count;
                points.Add(new Vec3(pt.X, 2f * ySym - pt.Y, pt.Z));
                if (ptInfs.TryGetValue(origPi, out var lst))
                    foreach (var (w, bi) in lst) influences.Add(new UkxInfluence { Weight = w, PointIndex = newPi, BoneIndex = bi });
                mirroredPtMap[origPi] = newPi;
                return newPi;
            }

            ushort GetMirroredWedge(ushort origWi)
            {
                if (mirroredWedgeMap.TryGetValue(origWi, out ushort ex)) return ex;
                var w = wedges[origWi];
                ushort newWi = (ushort)wedges.Count;
                wedges.Add(new UkxWedge { PointIndex = GetMirroredPoint(w.PointIndex), U = w.U, V = w.V });
                mirroredWedgeMap[origWi] = newWi;
                return newWi;
            }

            if (spec.MirrorRight)
            {
                bool isFal = mesh.Name.Equals("FAL_ACOG", StringComparison.OrdinalIgnoreCase);
                foreach (var gt in gunTris)
                {
                    if (gt.IsSkip) continue;
                    float cy = (gt.A.Y + gt.B.Y + gt.C.Y) / 3f;
                    if (cy > ySym + 0.12f || gt.Nrm.Y > 0.30f) continue;
                    if (spec.MaxMirrorDy.HasValue)
                    {
                        float dyMax = Math.Max(Math.Abs(gt.A.Y - ySym), Math.Max(Math.Abs(gt.B.Y - ySym), Math.Abs(gt.C.Y - ySym)));
                        if (dyMax > spec.MaxMirrorDy.Value) continue;
                    }
                    Vec3 ma = new Vec3(gt.A.X, 2f * ySym - gt.A.Y, gt.A.Z);
                    Vec3 mb = new Vec3(gt.B.X, 2f * ySym - gt.B.Y, gt.B.Z);
                    Vec3 mc = new Vec3(gt.C.X, 2f * ySym - gt.C.Y, gt.C.Z);
                    Vec3 mnrm = new Vec3(gt.Nrm.X, -gt.Nrm.Y, gt.Nrm.Z);
                    float mcx = (ma.X + mb.X + mc.X) / 3f, mcy = (ma.Y + mb.Y + mc.Y) / 3f, mcz = (ma.Z + mb.Z + mc.Z) / 3f;
                    if (isFal && mcy > 0.18f)
                    {
                        float minMx = Math.Min(ma.X, Math.Min(mb.X, mc.X)), maxMx = Math.Max(ma.X, Math.Max(mb.X, mc.X));
                        float minMz = Math.Min(ma.Z, Math.Min(mb.Z, mc.Z)), maxMz = Math.Max(ma.Z, Math.Max(mb.Z, mc.Z));
                        if (maxMx > 13.55f && minMx < 16.20f && maxMz > -3.32f && minMz < -1.85f) continue;
                    }

                    bool centerCov = HasSurface(mcx, mcy, mcz, mnrm.X, mnrm.Y, mnrm.Z, 0.13f);
                    int covered = 0;
                    if (HasSurface(mcx, mcy, mcz, mnrm.X, mnrm.Y, mnrm.Z, 0.11f)) covered++;
                    if (HasSurface(0.65f * ma.X + 0.175f * mb.X + 0.175f * mc.X, 0.65f * ma.Y + 0.175f * mb.Y + 0.175f * mc.Y, 0.65f * ma.Z + 0.175f * mb.Z + 0.175f * mc.Z, mnrm.X, mnrm.Y, mnrm.Z, 0.11f)) covered++;
                    if (HasSurface(0.175f * ma.X + 0.65f * mb.X + 0.175f * mc.X, 0.175f * ma.Y + 0.65f * mb.Y + 0.175f * mc.Y, 0.175f * ma.Z + 0.65f * mb.Z + 0.175f * mc.Z, mnrm.X, mnrm.Y, mnrm.Z, 0.11f)) covered++;
                    if (HasSurface(0.175f * ma.X + 0.175f * mb.X + 0.65f * mc.X, 0.175f * ma.Y + 0.175f * mb.Y + 0.65f * mc.Y, 0.175f * ma.Z + 0.175f * mb.Z + 0.65f * mc.Z, mnrm.X, mnrm.Y, mnrm.Z, 0.11f)) covered++;
                    if (!centerCov || covered <= 2)
                    {
                        ushort mw0 = GetMirroredWedge(gt.W0), mw1 = GetMirroredWedge(gt.W1), mw2 = GetMirroredWedge(gt.W2);
                        faces.Add(new UkxFace { W0 = mw0, W1 = mw2, W2 = mw1, MatIndex = gt.Mat, AuxMat = gt.Aux, Smoothing = gt.Sm });
                        addedMirror++;
                        mirroredForCap.Add((mw0, mw2, mw1, gt.Mat));
                    }
                }

                // Bridge underside open chassis seams
                var allChassis = new List<(ushort w0, ushort w1, ushort w2, byte mat)>();
                foreach (var gt in gunTris) if (!gt.IsSkip) allChassis.Add((gt.W0, gt.W1, gt.W2, gt.Mat));
                allChassis.AddRange(mirroredForCap);

                (int, int, int) QKey(Vec3 pt) => ((int)Math.Round(pt.X * 100f), (int)Math.Round(pt.Y * 100f), (int)Math.Round(pt.Z * 100f));
                var edgeCnt = new Dictionary<((int, int, int), (int, int, int)), int>();
                var leftMeta = new Dictionary<((int, int, int), (int, int, int)), (ushort wa, ushort wb, byte mat)>();
                foreach (var tri in allChassis)
                {
                    ushort[] ws = { tri.w0, tri.w1, tri.w2 };
                    var qs = new[] { QKey(points[wedges[ws[0]].PointIndex]), QKey(points[wedges[ws[1]].PointIndex]), QKey(points[wedges[ws[2]].PointIndex]) };
                    for (int idx = 0; idx < 3; idx++)
                    {
                        var qa = qs[idx];
                        var qb = qs[(idx + 1) % 3];
                        var key = qa.CompareTo(qb) < 0 ? (qa, qb) : (qb, qa);
                        edgeCnt[key] = (edgeCnt.TryGetValue(key, out int c) ? c : 0) + 1;
                        if (qa.Item2 < (int)Math.Round((ySym - 0.08f) * 100f) && qb.Item2 < (int)Math.Round((ySym - 0.08f) * 100f))
                            leftMeta[key] = (ws[idx], ws[(idx + 1) % 3], tri.mat);
                    }
                }

                foreach (var kv in leftMeta)
                {
                    if (edgeCnt[kv.Key] != 1) continue;
                    var (wa, wb, mat) = kv.Value;
                    Vec3 pa = points[wedges[wa].PointIndex], pb = points[wedges[wb].PointIndex];
                    if (Math.Abs(pa.X - pb.X) < 0.05f && Math.Abs(pa.Z - pb.Z) > 0.15f) continue;
                    if (Math.Max(Math.Abs(pa.Y - ySym), Math.Abs(pb.Y - ySym)) > 1.85f) continue;
                    if (Math.Abs(pa.Y - pb.Y) > 0.45f) continue;
                    ushort mwa = GetMirroredWedge(wa), mwb = GetMirroredWedge(wb);
                    Vec3 mpb = points[wedges[mwb].PointIndex];
                    float midX = 0.5f * (pa.X + pb.X), midZ = 0.5f * (pa.Z + pb.Z);
                    var (n1, a1) = TriNormal(pa, pb, mpb);
                    if (a1 < 1e-5f || Math.Abs(n1.Z) < 0.55f) continue;
                    if (HasSurface(midX, ySym, midZ, 0f, 0f, -1f, 0.45f) || HasSurface(midX, ySym, midZ, 0f, 0f, 1f, 0.45f)) continue;
                    float xWin = Math.Max(2.5f, Math.Abs(pa.X - pb.X) * 0.65f);
                    float zMin = float.MaxValue, zMax = float.MinValue;
                    foreach (var p in gunPts)
                        if (Math.Abs(p.X - midX) <= xWin) { if (p.Z < zMin) zMin = p.Z; if (p.Z > zMax) zMax = p.Z; }
                    if (zMin > zMax) continue;
                    if (midZ >= 0.5f * (zMin + zMax)) continue;
                    if (n1.Z < 0f)
                    {
                        faces.Add(new UkxFace { W0 = wa, W1 = wb, W2 = mwb, MatIndex = mat, Smoothing = 1 });
                        faces.Add(new UkxFace { W0 = wa, W1 = mwb, W2 = mwa, MatIndex = mat, Smoothing = 1 });
                        mirroredForCap.Add((wa, wb, mwb, mat)); mirroredForCap.Add((wa, mwb, mwa, mat));
                    }
                    else
                    {
                        faces.Add(new UkxFace { W0 = wa, W1 = mwb, W2 = wb, MatIndex = mat, Smoothing = 1 });
                        faces.Add(new UkxFace { W0 = wa, W1 = mwa, W2 = mwb, MatIndex = mat, Smoothing = 1 });
                        mirroredForCap.Add((wa, mwb, wb, mat)); mirroredForCap.Add((wa, mwa, mwb, mat));
                    }
                    addedMirror += 2;
                }

                // FN FAL recessed right-side ejection port & 3D stepped bolt carrier
                if (isFal)
                {
                    ushort falBone = (ushort)Math.Max(0, bones.FindIndex(b => b.Name.Equals("fal_acog", StringComparison.OrdinalIgnoreCase)));
                    float x0 = 13.44f, x1 = 16.30f, z0 = -3.38f, z1 = -2.02f;
                    float yIn = 0.20f, yBolt = 0.42f, yOut = 0.72f;
                    var darkUv = (0.550f, 0.606f, 0.562f, 0.618f);
                    var steelUv = (0.748f, 0.036f, 0.762f, 0.088f);

                    void AddFalQuad(Vec3 p0, Vec3 p1, Vec3 p2, Vec3 p3, Vec3 wantN, (float u0, float v0, float u1, float v1) uv)
                    {
                        Vec3[] pts4 = { p0, p1, p2, p3 };
                        float[] us = { uv.u0, uv.u1, uv.u1, uv.u0 };
                        float[] vs = { uv.v0, uv.v0, uv.v1, uv.v1 };
                        ushort[] wids = new ushort[4];
                        for (int k = 0; k < 4; k++)
                        {
                            ushort pi = (ushort)points.Count;
                            points.Add(pts4[k]);
                            influences.Add(new UkxInfluence { Weight = 1f, PointIndex = pi, BoneIndex = falBone });
                            wids[k] = (ushort)wedges.Count;
                            wedges.Add(new UkxWedge { PointIndex = pi, U = us[k], V = vs[k] });
                        }
                        var (nc, _) = TriNormal(p0, p1, p2);
                        float dot = nc.X * wantN.X + nc.Y * wantN.Y + nc.Z * wantN.Z;
                        if (dot >= 0f)
                        {
                            faces.Add(new UkxFace { W0 = wids[0], W1 = wids[1], W2 = wids[2], Smoothing = 1 });
                            faces.Add(new UkxFace { W0 = wids[0], W1 = wids[2], W2 = wids[3], Smoothing = 1 });
                        }
                        else
                        {
                            faces.Add(new UkxFace { W0 = wids[0], W1 = wids[2], W2 = wids[1], Smoothing = 1 });
                            faces.Add(new UkxFace { W0 = wids[0], W1 = wids[3], W2 = wids[2], Smoothing = 1 });
                        }
                        addedMirror += 2;
                    }

                    AddFalQuad(new Vec3(x0 - 0.06f, yIn, z0 - 0.04f), new Vec3(x1 + 0.06f, yIn, z0 - 0.04f), new Vec3(x1 + 0.06f, yIn, z1 + 0.04f), new Vec3(x0 - 0.06f, yIn, z1 + 0.04f), new Vec3(0, 1, 0), darkUv);
                    AddFalQuad(new Vec3(x0, yIn, z0), new Vec3(x0, yOut, z0), new Vec3(x0, yOut, z1), new Vec3(x0, yIn, z1), new Vec3(1, 0, 0), darkUv);
                    AddFalQuad(new Vec3(x1, yIn, z0), new Vec3(x1, yIn, z1), new Vec3(x1, yOut, z1), new Vec3(x1, yOut, z0), new Vec3(-1, 0, 0), darkUv);
                    AddFalQuad(new Vec3(x0, yIn, z0), new Vec3(x1, yIn, z0), new Vec3(x1, yOut, z0), new Vec3(x0, yOut, z0), new Vec3(0, 0, 1), darkUv);
                    AddFalQuad(new Vec3(x0, yIn, z1), new Vec3(x0, yOut, z1), new Vec3(x1, yOut, z1), new Vec3(x1, yIn, z1), new Vec3(0, 0, -1), darkUv);
                    float bz0 = -3.26f, bz1 = -2.18f, nx0 = 14.38f, nx1 = 14.88f;
                    AddFalQuad(new Vec3(x0 + 0.08f, yBolt, bz0), new Vec3(nx0, yBolt, bz0), new Vec3(nx0, yBolt, bz1), new Vec3(x0 + 0.08f, yBolt, bz1), new Vec3(0, 1, 0), steelUv);
                    AddFalQuad(new Vec3(x0 + 0.08f, yBolt, bz1), new Vec3(nx0, yBolt, bz1), new Vec3(nx0, yIn, bz1 + 0.08f), new Vec3(x0 + 0.08f, yIn, bz1 + 0.08f), new Vec3(0, 0.5f, 0.85f), steelUv);
                    AddFalQuad(new Vec3(x0 + 0.08f, yIn, bz0 - 0.06f), new Vec3(nx0, yIn, bz0 - 0.06f), new Vec3(nx0, yBolt, bz0), new Vec3(x0 + 0.08f, yBolt, bz0), new Vec3(0, 0.5f, -0.85f), steelUv);
                    AddFalQuad(new Vec3(nx0, yIn, bz0), new Vec3(nx0, yBolt, bz0), new Vec3(nx0, yBolt, bz1), new Vec3(nx0, yIn, bz1), new Vec3(1, 0, 0), darkUv);
                    AddFalQuad(new Vec3(nx1, yBolt, bz0), new Vec3(x1 - 0.08f, yBolt, bz0), new Vec3(x1 - 0.08f, yBolt, bz1), new Vec3(nx1, yBolt, bz1), new Vec3(0, 1, 0), steelUv);
                    AddFalQuad(new Vec3(nx1, yBolt, bz1), new Vec3(x1 - 0.08f, yBolt, bz1), new Vec3(x1 - 0.08f, yIn, bz1 + 0.08f), new Vec3(nx1, yIn, bz1 + 0.08f), new Vec3(0, 0.5f, 0.85f), steelUv);
                    AddFalQuad(new Vec3(nx1, yIn, bz0 - 0.06f), new Vec3(x1 - 0.08f, yIn, bz0 - 0.06f), new Vec3(x1 - 0.08f, yBolt, bz0), new Vec3(nx1, yBolt, bz0), new Vec3(0, 0.5f, -0.85f), steelUv);
                    AddFalQuad(new Vec3(nx1, yIn, bz0), new Vec3(nx1, yIn, bz1), new Vec3(nx1, yBolt, bz1), new Vec3(nx1, yBolt, bz0), new Vec3(-1, 0, 0), darkUv);
                }
            }

            int addedCap = 0;
            if (spec.CapRear)
            {
                var combined = new List<(ushort w0, ushort w1, ushort w2, byte mat)>();
                foreach (var gt in gunTris) combined.Add((gt.W0, gt.W1, gt.W2, gt.Mat));
                combined.AddRange(mirroredForCap);

                float minX = combined.Min(t => Math.Min(points[wedges[t.w0].PointIndex].X, Math.Min(points[wedges[t.w1].PointIndex].X, points[wedges[t.w2].PointIndex].X)));
                (int, int, int) QKey(Vec3 pt) => ((int)Math.Round(pt.X * 100f), (int)Math.Round(pt.Y * 100f), (int)Math.Round(pt.Z * 100f));
                var edgeUse = new Dictionary<((int, int, int), (int, int, int)), int>();
                var qToWedge = new Dictionary<(int, int, int), ushort>();
                var qToMat = new Dictionary<(int, int, int), byte>();

                foreach (var t in combined)
                {
                    ushort[] ws = { t.w0, t.w1, t.w2 };
                    var qs = new[] { QKey(points[wedges[ws[0]].PointIndex]), QKey(points[wedges[ws[1]].PointIndex]), QKey(points[wedges[ws[2]].PointIndex]) };
                    for (int k = 0; k < 3; k++) { qToWedge[qs[k]] = ws[k]; qToMat[qs[k]] = t.mat; }
                    for (int k = 0; k < 3; k++)
                    {
                        var u = qs[k]; var v = qs[(k + 1) % 3];
                        var key = u.CompareTo(v) < 0 ? (u, v) : (v, u);
                        edgeUse[key] = (edgeUse.TryGetValue(key, out int c) ? c : 0) + 1;
                    }
                }

                int maxRearX = (int)Math.Round((minX + 1.0f) * 100f);
                var uniqSet = new HashSet<(int, int, int)>();
                var uniq = new List<(int, int, int)>();
                foreach (var kv in edgeUse)
                {
                    if (kv.Value == 1 && kv.Key.Item1.Item1 <= maxRearX && kv.Key.Item2.Item1 <= maxRearX)
                    {
                        if (uniqSet.Add(kv.Key.Item1)) uniq.Add(kv.Key.Item1);
                        if (uniqSet.Add(kv.Key.Item2)) uniq.Add(kv.Key.Item2);
                    }
                }
                if (uniq.Count >= 6)
                {
                    float rearExisting = gunTris.Where(gt => gt.Nrm.X < -0.7f && (gt.A.X + gt.B.X + gt.C.X) / 3f <= minX + 1.2f).Sum(gt => gt.Area);
                    float yMin = uniq.Min(p => p.Item2) / 100f, yMax = uniq.Max(p => p.Item2) / 100f;
                    float zMin = uniq.Min(p => p.Item3) / 100f, zMax = uniq.Max(p => p.Item3) / 100f;
                    float bbox = (yMax - yMin) * (zMax - zMin);
                    if (bbox > 1.0f && rearExisting < bbox * 0.35f)
                    {
                        float cx = (float)uniq.Average(p => p.Item1) / 100f, cy = (float)uniq.Average(p => p.Item2) / 100f, cz = (float)uniq.Average(p => p.Item3) / 100f;
                        var ring = uniq.OrderBy(p => Math.Atan2(p.Item3 / 100f - cz, p.Item2 / 100f - cy)).ToList();
                        var rimWedges = ring.Select(p => qToWedge[p]).ToList();
                        byte capMat = ring.GroupBy(p => qToMat[p]).OrderByDescending(g => g.Count()).First().Key;
                        ushort capBone = (ushort)rimWedges.GroupBy(w => ptDomBone.TryGetValue(wedges[w].PointIndex, out var d) ? d.b : 0).OrderByDescending(g => g.Count()).First().Key;
                        float avgU = rimWedges.Average(w => wedges[w].U);
                        float avgV = rimWedges.Average(w => wedges[w].V);
                        ushort centerPi = (ushort)points.Count;
                        points.Add(new Vec3(cx, cy, cz));
                        influences.Add(new UkxInfluence { Weight = 1f, PointIndex = centerPi, BoneIndex = capBone });
                        ushort centerWi = (ushort)wedges.Count;
                        wedges.Add(new UkxWedge { PointIndex = centerPi, U = avgU, V = avgV });
                        for (int idx = 0; idx < ring.Count; idx++)
                        {
                            ushort wa = rimWedges[idx], wb = rimWedges[(idx + 1) % ring.Count];
                            var (nrm, _) = TriNormal(points[centerPi], points[wedges[wa].PointIndex], points[wedges[wb].PointIndex]);
                            if (nrm.X < 0f) faces.Add(new UkxFace { W0 = centerWi, W1 = wa, W2 = wb, MatIndex = capMat, Smoothing = 1 });
                            else faces.Add(new UkxFace { W0 = centerWi, W1 = wb, W2 = wa, MatIndex = capMat, Smoothing = 1 });
                            addedCap++;
                        }
                    }
                }
            }

            if (points.Count >= 65535 || wedges.Count >= 65535)
                throw new InvalidOperationException($"{mesh.Name} exceeded UE2 16-bit vertex/wedge limit.");
            return (addedMirror, addedCap);
        }

        public static string BuildAndInstall(KfvrLayout layout, string gameDir, Action<string> log = null)
        {
            string kfGame = Path.GetFullPath(gameDir).TrimEnd('\\', '/');
            if (!File.Exists(Path.Combine(kfGame, @"System\KillingFloor.exe")))
                throw new InvalidOperationException("Select a valid Killing Floor 1 install folder first.");

            string ucc = SteamLocator.FindSdkUcc(kfGame);
            if (string.IsNullOrWhiteSpace(ucc))
                throw new InvalidOperationException("Killing Floor SDK (ucc.exe) not found. Install the free 'Killing Floor SDK' tool in Steam (App ID 1260), then retry.");

            string compRoot = LocalHandsBuilder.EnsureCompilerWorkspace(layout, kfGame, ucc);
            string compSys = Path.Combine(compRoot, "System");
            string pkgDir = Path.Combine(compRoot, "KFVRLocalWeapons");
            string modelsDir = Path.Combine(pkgDir, "Models");
            string classesDir = Path.Combine(pkgDir, "Classes");
            Directory.CreateDirectory(modelsDir);
            Directory.CreateDirectory(classesDir);

            string animsDir = Path.Combine(kfGame, "Animations");
            string texturesDir = Path.Combine(kfGame, "Textures");

            var ucLines = new List<string>
            {
                "// Locally generated 360-degree VR weapon meshes from the owner's installed KF1 assets (pure C#).",
                "class KFVRLocalWeaponAssets extends Object;",
                "var string WeaponsRevTag;",
                ""
            };
            var loadedUkx = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var loadedUtx = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            foreach (var spec in Specs)
            {
                string ukxPath = Path.Combine(animsDir, spec.Ukx);
                if (!File.Exists(ukxPath)) continue;
                if (loadedUkx.Add(spec.Ukx))
                    ucLines.Add($"#exec OBJ LOAD FILE=\"{ukxPath}\"");

                var raw = UkxMeshReader.ExtractSkeletalMesh(ukxPath, spec.StockMesh);
                var (mir, cap) = RepairWeaponMesh(raw, spec);
                byte[] pskBytes = UkxMeshReader.BuildPskBytes(raw);
                File.WriteAllBytes(Path.Combine(modelsDir, spec.OutMesh + ".psk"), pskBytes);
                log?.Invoke($"  Repaired {spec.StockMesh} -> {spec.OutMesh} (+{mir} right, +{cap} rear cap)");

                foreach (string mp in raw.MaterialPaths)
                {
                    int dot = mp.IndexOf('.');
                    if (dot > 0)
                    {
                        string pkg = mp.Substring(0, dot);
                        if (loadedUtx.Add(pkg))
                        {
                            string utx = Path.Combine(texturesDir, pkg + ".utx");
                            if (File.Exists(utx)) ucLines.Add($"#exec OBJ LOAD FILE=\"{utx}\"");
                        }
                    }
                }

                ucLines.Add($"#exec MESH MODELIMPORT MESH={spec.OutMesh} MODELFILE=Models\\{spec.OutMesh}.psk");
                ucLines.Add($"#exec MESH ORIGIN MESH={spec.OutMesh} X=0 Y=0 Z=0 YAW=0 PITCH=0 ROLL=0");
                ucLines.Add(string.Format(CultureInfo.InvariantCulture, "#exec MESH SCALE MESH={0} X={1:F4} Y={2:F4} Z={3:F4}", spec.OutMesh, raw.Scale.X, raw.Scale.Y, raw.Scale.Z));
                ucLines.Add($"#exec MESH DEFAULTANIM MESH={spec.OutMesh} ANIM={spec.StockAnim}");
                for (int si = 0; si < raw.MaterialPaths.Count; si++)
                {
                    string mp = raw.MaterialPaths[si];
                    if (!string.IsNullOrEmpty(mp) && mp != "None")
                        ucLines.Add($"#exec MESHMAP SETTEXTURE MESHMAP={spec.OutMesh} NUM={si} TEXTURE={mp}");
                }
                ucLines.Add("");
            }

            ucLines.Add("defaultproperties");
            ucLines.Add("{");
            ucLines.Add("    WeaponsRevTag=\"KFVRWeaponsRev0238\"");
            ucLines.Add("}");
            File.WriteAllText(Path.Combine(classesDir, "KFVRLocalWeaponAssets.uc"), string.Join("\r\n", ucLines) + "\r\n", Encoding.ASCII);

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
            iniLines.Insert(lastEdit >= 0 ? lastEdit + 1 : iniLines.Count, "EditPackages=KFVRLocalWeapons");
            File.WriteAllText(Path.Combine(compSys, "KFVRWeaponsMake.ini"), string.Join("\r\n", iniLines) + "\r\n", Encoding.ASCII);

            string output = Path.Combine(compSys, "KFVRLocalWeapons.u");
            if (File.Exists(output)) File.Delete(output);

            log?.Invoke("Compiling KFVRLocalWeapons.u via Killing Floor SDK ucc.exe...");
            LocalHandsBuilder.RunUccHidden(compSys, "make ini=KFVRWeaponsMake.ini -unattended", Path.Combine(layout.LogDir, "build-weapons.log"), 120000);
            if (!File.Exists(output))
                throw new InvalidOperationException("KFVRLocalWeapons.u compilation failed. Inspect build-weapons.log in logs.");

            string dst = Path.Combine(kfGame, @"System\KFVRLocalWeapons.u");
            SessionRunner.AtomicCopyFile(output, dst);
            return dst;
        }
    }
}
