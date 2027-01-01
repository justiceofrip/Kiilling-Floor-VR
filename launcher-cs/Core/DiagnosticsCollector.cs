using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Management;
using System.Text;
using System.Text.RegularExpressions;

namespace KfvrLauncher.Core
{
    public static class DiagnosticsCollector
    {
        public static string ProtectText(string text)
        {
            if (string.IsNullOrEmpty(text)) return string.Empty;
            string o = text;
            string user = Environment.UserName;
            if (!string.IsNullOrEmpty(user))
            {
                string ue = Regex.Escape(user);
                o = Regex.Replace(o, $@"(?i)([A-Z]:\\Users\\){ue}", "$1<USER>");
                o = Regex.Replace(o, $@"(?i)\b{ue}\b", "<USER>");
            }
            string pc = Environment.MachineName;
            if (!string.IsNullOrEmpty(pc))
                o = Regex.Replace(o, $@"(?i)\b{Regex.Escape(pc)}\b", "<PC>");
            o = Regex.Replace(o, @"KFVR1:[A-Za-z0-9_-]+", "KFVR1:<redacted>");
            o = Regex.Replace(o, @"(?i)(Password|GamePassword)=[^\s?&""]+", "$1=<redacted>");
            o = Regex.Replace(o, @"id=[0-9a-fA-F]{16,}", "id=<redacted>");
            o = Regex.Replace(o, @"\b\d{1,3}(?:\.\d{1,3}){3}(?::\d{2,5})?\b", "<IP>");
            return o;
        }

        private static string QueryWmi(string wql, string prop, string fallback)
        {
            try
            {
                using (var searcher = new ManagementObjectSearcher(wql))
                {
                    var vals = new List<string>();
                    foreach (ManagementObject obj in searcher.Get())
                    {
                        string v = obj[prop]?.ToString()?.Trim();
                        if (!string.IsNullOrEmpty(v)) vals.Add(v);
                    }
                    if (vals.Count > 0) return string.Join("; ", vals);
                }
            }
            catch { }
            return fallback;
        }

        private static string QueryGpus()
        {
            try
            {
                using (var searcher = new ManagementObjectSearcher("SELECT Name, DriverVersion FROM Win32_VideoController"))
                {
                    var vals = new List<string>();
                    foreach (ManagementObject obj in searcher.Get())
                    {
                        string n = obj["Name"]?.ToString()?.Trim();
                        string d = obj["DriverVersion"]?.ToString()?.Trim();
                        if (!string.IsNullOrEmpty(n)) vals.Add($"{n} (driver {d})");
                    }
                    if (vals.Count > 0) return string.Join("; ", vals);
                }
            }
            catch { }
            return "Unknown";
        }

        public static string SaveDiagnosticsZip(KfvrLayout layout, KfvrSettings settings)
        {
            layout.EnsureDirs();
            string desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            string outDir = (!string.IsNullOrEmpty(desktop) && Directory.Exists(desktop)) ? desktop : Path.Combine(layout.LogDir, "feedback");
            Directory.CreateDirectory(outDir);
            string stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss");
            string stage = Path.Combine(layout.LogDir, "diag-stage-" + stamp);
            string zipPath = Path.Combine(outDir, $"KFVR-BugReport-{stamp}.zip");
            Directory.CreateDirectory(stage);

            try
            {
                var check = SessionRunner.RunSetupCheck(layout, settings);
                string os = QueryWmi("SELECT Caption FROM Win32_OperatingSystem", "Caption", Environment.OSVersion.VersionString);
                string cpu = QueryWmi("SELECT Name FROM Win32_Processor", "Name", "Unknown");
                string gpus = QueryGpus();

                var rep = new List<string>
                {
                    $"Killing Floor 1 VR Anonymized Bug Report ({layout.Version})",
                    $"Generated UTC: {DateTime.UtcNow:o}",
                    $"OS:  {os}",
                    $"CPU: {cpu}",
                    $"GPU: {gpus}",
                    $"Game Dir: {settings.game_dir}",
                    $"Profile Dir: {layout.ProfileDir}",
                    $"Mode={settings.start_mode} Map={settings.map} Diff={settings.difficulty} Runtime={settings.runtime} Scale={settings.scale}% CAS={settings.cas_sharpness}% Desktop={settings.desktop_mode} CpuFallback={settings.cpu_fallback} NoMirror={settings.no_mirror}",
                    $"VR Prefs: LeftHanded={settings.left_handed} Seated={settings.seated_mode} SmoothTurn={settings.smooth_turn} PhysReloads={settings.physical_reloads} SingleRound={settings.single_round_reload} DualAuto={settings.dual_auto_reload} ScopeSmooth={settings.scope_smoothing} WheelSlowMo={settings.wheel_slow_mo} FullBodyIK={settings.full_body_ik} HoloSights={settings.holo_sights} VisorHUD={settings.visor_hud} HideBileBlood={settings.hide_bile_blood} Vignette={settings.vignette_level}",
                    "",
                    "=== Setup Check ===",
                    check.Summary,
                    ""
                };

                if (check.Probe != null && !string.IsNullOrEmpty(check.Probe.Raw))
                {
                    rep.Add("=== OpenXR Probe ===");
                    rep.Add(check.Probe.Raw);
                    rep.Add("");
                }

                string kfvrIni = Path.Combine(layout.ProfileDir, "KFVR.ini");
                if (File.Exists(kfvrIni))
                {
                    rep.Add("=== KFVR.ini Key Settings ===");
                    foreach (string l in File.ReadAllLines(kfvrIni))
                    {
                        if (Regex.IsMatch(l, "^(RenderDevice|UseVSync|MultiSamples|Bloom|Coronas|StartupFullscreen|MaxClientFrameRate|SoundVolume|NVidiaGPU|Use16bit)="))
                            rep.Add(l);
                    }
                }

                foreach (string tailName in new[] { "launcher-last.log", "kfvr_xrhost.log", "kfvr_bridge.log" })
                {
                    string tp = Path.Combine(layout.LogDir, tailName);
                    if (File.Exists(tp))
                    {
                        var lines = File.ReadAllLines(tp);
                        var tail = lines.Skip(Math.Max(0, lines.Length - 25)).ToArray();
                        if (tail.Length > 0)
                        {
                            rep.Add("");
                            rep.Add($"=== {tailName} (last {tail.Length} lines) ===");
                            rep.AddRange(tail);
                        }
                    }
                }

                try
                {
                    var cutoff = DateTime.Now.AddHours(-24);
                    using (var evLog = new EventLog("Application"))
                    {
                        var hits = new List<EventLogEntry>();
                        for (int i = evLog.Entries.Count - 1; i >= 0 && hits.Count < 5; i--)
                        {
                            var ent = evLog.Entries[i];
                            if (ent.TimeGenerated < cutoff) break;
                            if ((ent.InstanceId & 0xFFFF) == 1000 && Regex.IsMatch(ent.Message ?? "", @"KillingFloor\.exe|KFVRXrHost\.exe|KFVRLaunch\.exe", RegexOptions.IgnoreCase))
                                hits.Add(ent);
                        }
                        if (hits.Count > 0)
                        {
                            rep.Add("");
                            rep.Add("=== Recent Windows Crash Events (Application EventID 1000) ===");
                            foreach (var ev in hits)
                            {
                                rep.Add($"[{ev.TimeGenerated.ToUniversalTime():o}]");
                                foreach (string ml in (ev.Message ?? "").Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries))
                                    if (Regex.IsMatch(ml, "Faulting application|Faulting module|Exception code|Fault offset|Faulting process|Report Id"))
                                        rep.Add("  " + ml.Trim());
                            }
                        }
                    }
                }
                catch { }

                File.WriteAllText(Path.Combine(stage, "Report.txt"), ProtectText(string.Join("\r\n", rep)), new UTF8Encoding(false));

                var logCands = new List<(string Src, string Name)>
                {
                    (Path.Combine(layout.LogDir, "kfvr_bridge.log"), "kfvr_bridge.log"),
                    (Path.Combine(layout.LogDir, "kfvr_xrhost.log"), "kfvr_xrhost.log"),
                    (Path.Combine(layout.LogDir, "launcher-last.log"), "launcher-last.log"),
                };
                if (!string.IsNullOrEmpty(settings.game_dir))
                {
                    logCands.Add((Path.Combine(settings.game_dir, @"System\KillingFloor.log"), "KillingFloor.log"));
                    logCands.Add((Path.Combine(settings.game_dir, @"System\trip_postfx.log"), "trip_postfx.log"));
                }
                foreach (var (src, name) in logCands)
                {
                    if (!File.Exists(src)) continue;
                    string txt = File.ReadAllText(src, Encoding.UTF8);
                    if (txt.Length > 262144) txt = txt.Substring(txt.Length - 262144);
                    File.WriteAllText(Path.Combine(stage, name), ProtectText(txt), new UTF8Encoding(false));
                }

                if (File.Exists(zipPath)) File.Delete(zipPath);
                ZipFile.CreateFromDirectory(stage, zipPath, CompressionLevel.Optimal, false);
                return zipPath;
            }
            finally
            {
                try { Directory.Delete(stage, true); } catch { }
            }
        }
    }
}
