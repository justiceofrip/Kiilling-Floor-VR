using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace KfvrLauncher.Core
{
    public sealed class XrProbeResult
    {
        public bool Ok { get; set; }
        public int ExitCode { get; set; }
        public string Runtime { get; set; } = "";
        public string SystemName { get; set; } = "";
        public string Error { get; set; } = "";
        public int EyeWidth { get; set; }
        public int EyeHeight { get; set; }
        public string Raw { get; set; } = "";
        public string XrRuntimeEnv { get; set; }
        public string FallbackNote { get; set; } = "";
    }

    public static class XrProbe
    {
        public static string FindSteamXrJson()
        {
            var cands = new List<string>();
            foreach (string lib in SteamLocator.GetSteamLibraryRoots())
                cands.Add(Path.Combine(lib, @"steamapps\common\SteamVR\steamxr_win64.json"));
            cands.Add(@"C:\Program Files (x86)\Steam\steamapps\common\SteamVR\steamxr_win64.json");
            cands.Add(@"D:\Program Files\Steam\steamapps\common\SteamVR\steamxr_win64.json");
            cands.Add(@"C:\Program Files\Steam\steamapps\common\SteamVR\steamxr_win64.json");
            return cands.FirstOrDefault(File.Exists);
        }

        public static string FindOculusXrJson()
        {
            var cands = new List<string>();
            try
            {
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\WOW6432Node\Oculus VR, LLC\Oculus"))
                {
                    string oBase = k?.GetValue("Base") as string;
                    if (!string.IsNullOrWhiteSpace(oBase))
                        cands.Add(Path.Combine(oBase, @"Support\oculus-runtime\oculus_openxr_64.json"));
                }
            }
            catch { }
            cands.Add(@"C:\Program Files\Oculus\Support\oculus-runtime\oculus_openxr_64.json");
            return cands.FirstOrDefault(File.Exists);
        }

        private static XrProbeResult ProbeOnce(string xrHostExe, string xrEnvOverride)
        {
            var psi = new ProcessStartInfo
            {
                FileName = xrHostExe,
                Arguments = "--probe",
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            if (xrEnvOverride != null) psi.EnvironmentVariables["XR_RUNTIME_JSON"] = xrEnvOverride;

            string raw;
            int code;
            using (var p = Process.Start(psi))
            {
                string so = p.StandardOutput.ReadToEnd();
                string se = p.StandardError.ReadToEnd();
                p.WaitForExit(15000);
                code = p.HasExited ? p.ExitCode : -1;
                raw = string.IsNullOrEmpty(se) ? so : (so + "\n" + se);
            }

            var res = new XrProbeResult { Ok = (code == 0), ExitCode = code, Raw = raw, XrRuntimeEnv = xrEnvOverride };
            int s = raw.IndexOf('{');
            int e = raw.LastIndexOf('}');
            if (s >= 0 && e > s)
            {
                try
                {
                    var d = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(raw.Substring(s, e - s + 1));
                    if (d != null)
                    {
                        if (d.TryGetValue("runtime", out object rt) && rt != null) res.Runtime = rt.ToString();
                        if (d.TryGetValue("system", out object sy) && sy != null) res.SystemName = sy.ToString();
                        if (d.TryGetValue("error", out object er) && er != null) res.Error = er.ToString();
                        if (d.TryGetValue("eye_width", out object ew) && ew != null) int.TryParse(ew.ToString(), out int w); else ew = null;
                        if (ew != null && int.TryParse(ew.ToString(), out int wVal)) res.EyeWidth = wVal;
                        if (d.TryGetValue("eye_height", out object eh) && eh != null && int.TryParse(eh.ToString(), out int hVal)) res.EyeHeight = hVal;
                    }
                }
                catch { }
            }
            return res;
        }

        public static XrProbeResult Probe(string xrHostExe, string runtime = "Auto")
        {
            string chosenEnv = Environment.GetEnvironmentVariable("XR_RUNTIME_JSON");
            if (runtime == "SteamVR")
            {
                string sj = FindSteamXrJson();
                if (string.IsNullOrEmpty(sj)) throw new InvalidOperationException("SteamVR OpenXR manifest (steamxr_win64.json) not found.");
                chosenEnv = sj;
            }
            else if (runtime == "Oculus")
            {
                string oj = FindOculusXrJson();
                if (string.IsNullOrEmpty(oj)) throw new InvalidOperationException("Oculus OpenXR manifest (oculus_openxr_64.json) not found.");
                chosenEnv = oj;
            }

            var res = ProbeOnce(xrHostExe, chosenEnv);
            if (!res.Ok && runtime == "Auto")
            {
                var fallbacks = new List<(string Name, string Path)>();
                if (Process.GetProcessesByName("vrserver").Length > 0 || Process.GetProcessesByName("vrmonitor").Length > 0)
                {
                    string sj = FindSteamXrJson();
                    if (!string.IsNullOrEmpty(sj)) fallbacks.Add(("SteamVR", sj));
                }
                string oj = FindOculusXrJson();
                if (!string.IsNullOrEmpty(oj)) fallbacks.Add(("Oculus", oj));

                foreach (var fb in fallbacks)
                {
                    var tryRes = ProbeOnce(xrHostExe, fb.Path);
                    if (tryRes.Ok)
                    {
                        string oldRt = !string.IsNullOrEmpty(res.Runtime) ? res.Runtime : "default runtime";
                        tryRes.FallbackNote = $"Default OpenXR runtime ({oldRt}) had no headset; auto-switched to {fb.Name} ({tryRes.Runtime}).";
                        return tryRes;
                    }
                }
            }
            return res;
        }

        public static (int Scale, int Width, int Height, bool Adjusted) ResolveEffectiveScale(int width, int height, int requestedScale = 100, bool cpuFallback = false)
        {
            if (width <= 0 || height <= 0) return (requestedScale, width, height, false);
            // Keep 32-bit KillingFloor.exe + D3D9On12 well within 4 GB VA headroom (~5.2M px/eye max,
            // e.g. ~2208x2348 on VD Godlike -> upscaled cleanly to full HMD res by 64-bit AMD CAS!).
            long maxPixels = cpuFallback ? 4000000L : 5200000L;
            for (int cand = requestedScale; cand >= 25; cand--)
            {
                int cw = cand == 100 ? width : Math.Max(64, ((int)Math.Floor(width * cand / 100.0)) & ~3);
                int ch = cand == 100 ? height : Math.Max(64, ((int)Math.Floor(height * cand / 100.0)) & ~3);
                if (cw <= 4096 && ch <= 4096 && (long)cw * ch <= maxPixels)
                    return (cand, cw, ch, cand != requestedScale);
            }
            int fw = Math.Max(64, ((int)Math.Floor(width * 25 / 100.0)) & ~3);
            int fh = Math.Max(64, ((int)Math.Floor(height * 25 / 100.0)) & ~3);
            return (25, fw, fh, true);
        }
    }
}
