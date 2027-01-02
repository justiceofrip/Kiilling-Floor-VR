using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace KfvrLauncher.Core
{
    public sealed class SetupCheckResult
    {
        public bool Ok { get; set; }
        public string Summary { get; set; } = "";
        public GameInstallCheck GameCheck { get; set; }
        public XrProbeResult Probe { get; set; }
        public List<string> Overlays { get; set; } = new List<string>();
    }

    public sealed class ParsedJoinCode
    {
        public bool IsJoinCode;
        public string Host = "", Password = "", Version = "", Map = "", Url = "";
        public int Port = 7777;
    }

    public static class SessionRunner
    {
        public static void AtomicCopyFile(string sourcePath, string destPath)
        {
            var srcInfo = new FileInfo(sourcePath);
            if (!srcInfo.Exists || srcInfo.Length <= 0)
                throw new InvalidOperationException($"Source file missing or empty: {sourcePath}");
            string tmpPath = destPath + ".kfvr_tmp";
            if (File.Exists(tmpPath)) File.Delete(tmpPath);
            File.Copy(sourcePath, tmpPath, true);
            var tmpInfo = new FileInfo(tmpPath);
            if (!tmpInfo.Exists || tmpInfo.Length != srcInfo.Length)
            {
                try { File.Delete(tmpPath); } catch { }
                throw new IOException($"Incomplete copy staging {Path.GetFileName(destPath)} ({tmpInfo.Length}/{srcInfo.Length} bytes).");
            }
            if (File.Exists(destPath)) File.Delete(destPath);
            File.Move(tmpPath, destPath);
        }

        public static List<string> GetDetectedOverlays()
        {
            var watch = new (string Proc, string Label)[]
            {
                ("NVIDIA Overlay", "NVIDIA App Overlay"),
                ("nvsphelper64",   "NVIDIA ShadowPlay/Overlay"),
                ("RTSS",           "RivaTuner Statistics Server (RTSS)"),
                ("MSIAfterburner", "MSI Afterburner"),
                ("Discord",        "Discord (in-game overlay if enabled)"),
                ("obs64",          "OBS Game Capture"),
            };
            var running = new HashSet<string>(Process.GetProcesses().Select(p => { try { return p.ProcessName; } catch { return ""; } }), StringComparer.OrdinalIgnoreCase);
            return watch.Where(w => running.Contains(w.Proc)).Select(w => w.Label).Distinct().ToList();
        }

        public static string GetLocalLanIp()
        {
            try
            {
                foreach (var addr in Dns.GetHostAddresses(Dns.GetHostName()))
                {
                    if (addr.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(addr) && !addr.ToString().StartsWith("169.254."))
                        return addr.ToString();
                }
            }
            catch { }
            return "127.0.0.1";
        }

        public static string NewJoinCode(string hostAddress, int port, string map, string password, string version)
        {
            if (string.IsNullOrWhiteSpace(hostAddress)) hostAddress = GetLocalLanIp();
            var payload = new Dictionary<string, object>
            {
                ["v"] = string.IsNullOrWhiteSpace(version) ? KfvrLayout.CurrentVersion : version,
                ["host"] = hostAddress.Trim(),
                ["port"] = Math.Max(1024, Math.Min(65535, port)),
                ["map"] = map ?? "KF-Offices",
                ["pw"] = password ?? "",
            };
            string json = new JavaScriptSerializer().Serialize(payload);
            string b64 = Convert.ToBase64String(Encoding.UTF8.GetBytes(json)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
            return "KFVR1:" + b64;
        }

        public static ParsedJoinCode ParseJoinCode(string input)
        {
            string raw = (input ?? "").Trim();
            if (string.IsNullOrEmpty(raw))
                throw new InvalidOperationException("Enter a friend join code (KFVR1:...) or server address (IP:port).");
            if (raw.StartsWith("KFVR1:", StringComparison.OrdinalIgnoreCase))
            {
                string b64 = raw.Substring(6).Trim().Replace('-', '+').Replace('_', '/');
                while (b64.Length % 4 != 0) b64 += "=";
                Dictionary<string, object> obj;
                try
                {
                    string json = Encoding.UTF8.GetString(Convert.FromBase64String(b64));
                    obj = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(json);
                }
                catch { throw new InvalidOperationException("Invalid KFVR join code. Copy the full KFVR1:... code from your host."); }

                if (obj == null || !obj.TryGetValue("host", out object hObj) || string.IsNullOrWhiteSpace(hObj?.ToString()))
                    throw new InvalidOperationException("Join code is missing the host address.");
                string host = hObj.ToString().Trim();
                int port = (obj.TryGetValue("port", out object pObj) && int.TryParse(pObj?.ToString(), out int pv) && pv > 0) ? pv : 7777;
                string pw = obj.TryGetValue("pw", out object pwObj) ? pwObj?.ToString() ?? "" : "";
                string ver = obj.TryGetValue("v", out object vObj) ? vObj?.ToString() ?? "" : "";
                string map = obj.TryGetValue("map", out object mObj) ? mObj?.ToString() ?? "" : "";
                string url = $"{host}:{port}" + (string.IsNullOrEmpty(pw) ? "" : $"?Password={pw}");
                return new ParsedJoinCode { IsJoinCode = true, Host = host, Port = port, Password = pw, Version = ver, Map = map, Url = url };
            }
            if (Regex.IsMatch(raw, @"[\s""]"))
                throw new InvalidOperationException("Server address cannot contain spaces or quotes.");
            string addrPart = raw.Split(new[] { '?' }, 2)[0];
            string hostOnly = addrPart;
            int rawPort = 7777;
            Match m = Regex.Match(addrPart, @"^([^:]+):(\d+)$");
            if (m.Success) { hostOnly = m.Groups[1].Value; rawPort = int.Parse(m.Groups[2].Value); }
            return new ParsedJoinCode { IsJoinCode = false, Host = hostOnly, Port = rawPort, Url = raw };
        }

        public static SetupCheckResult RunSetupCheck(KfvrLayout layout, KfvrSettings settings)
        {
            var lines = new List<string>();
            bool ok = true;

            var reqs = new[] { layout.LauncherExe, layout.RuntimeDll, layout.XrHostExe, layout.LoaderDll, layout.NetPackageSrc, layout.PackageSrc };
            var missing = reqs.Where(r => !File.Exists(r)).ToList();
            if (missing.Count > 0) { ok = false; lines.Add("[FAIL] Missing mod files: " + string.Join(", ", missing)); }
            else lines.Add($"[OK] Mod files verified ({layout.Version}).");

            var gameCheck = SteamLocator.VerifyGameInstall(settings.game_dir);
            if (gameCheck.Ok)
            {
                var allMaps = SteamLocator.GetInstalledMaps(settings.game_dir);
                int mapsCount = allMaps.Count;
                int customCount = allMaps.Count(SteamLocator.IsCustomMap);
                string mapNote = customCount > 0 ? $"{mapsCount} maps ({customCount} custom)" : $"{mapsCount} maps";
                var assets = SteamLocator.GetLocalAssetsStatus(settings.game_dir);
                lines.Add($"[OK] Killing Floor 1 (build 1065) verified ({mapNote}) at: {settings.game_dir}");
                lines.Add($"[INFO] Hands: {assets.HandsLabel}");
                lines.Add($"[INFO] Weapons: {assets.WeaponsLabel}");
            }
            else
            {
                ok = false;
                foreach (string iss in gameCheck.Issues) lines.Add("[FAIL] " + iss);
            }

            XrProbeResult probe = null;
            if (File.Exists(layout.XrHostExe))
            {
                try
                {
                    probe = XrProbe.Probe(layout.XrHostExe, settings.runtime);
                    if (probe.Ok)
                    {
                        var eff = XrProbe.ResolveEffectiveScale(probe.EyeWidth, probe.EyeHeight, settings.scale, settings.cpu_fallback);
                        string casInfo = settings.cas_sharpness > 0 ? $", AMD CAS {settings.cas_sharpness}%" : ", AMD CAS Off";
                        string scaleInfo = eff.Adjusted
                            ? $" -> auto-fit {eff.Scale}% ({eff.Width}x{eff.Height}{casInfo})"
                            : $" at {eff.Scale}% ({eff.Width}x{eff.Height}{casInfo})";
                        lines.Add($"[OK] OpenXR headset ready: {probe.Runtime} / {probe.SystemName} ({probe.EyeWidth}x{probe.EyeHeight} per eye{scaleInfo})");
                        if (!string.IsNullOrEmpty(probe.FallbackNote)) lines.Add("[INFO] " + probe.FallbackNote);
                    }
                    else
                    {
                        if (!settings.desktop_mode) ok = false;
                        string rt = !string.IsNullOrEmpty(probe.Runtime) ? probe.Runtime : settings.runtime;
                        string err = !string.IsNullOrEmpty(probe.Error) ? probe.Error : $"exit {probe.ExitCode}";
                        lines.Add($"[WARN] No active headset detected on {rt} ({err}). Connect Quest Link / Virtual Desktop / SteamVR before VR launch (or enable Desktop Companion mode).");
                    }
                }
                catch (Exception ex)
                {
                    if (!settings.desktop_mode) ok = false;
                    lines.Add("[WARN] OpenXR check error: " + ex.Message);
                }
            }

            lines.Add($"[INFO] Persistent profile: {layout.ProfileDir}");
            var overlays = GetDetectedOverlays();
            if (overlays.Count > 0)
                lines.Add("[NOTE] Active overlay software detected: " + string.Join(", ", overlays) + ". If you hit a black screen or flicker, try disabling overlays for KillingFloor.exe.");

            return new SetupCheckResult
            {
                Ok = ok,
                Summary = string.Join("\r\n", lines),
                GameCheck = gameCheck,
                Probe = probe,
                Overlays = overlays,
            };
        }

        public static void Launch(KfvrLayout layout, KfvrSettings settings, Action<string> onStatus)
        {
            layout.EnsureDirs();
            string kfGame = Path.GetFullPath(settings.game_dir).TrimEnd('\\', '/');
            string kfExe = Path.Combine(kfGame, @"System\KillingFloor.exe");
            if (!File.Exists(kfExe)) throw new InvalidOperationException($"KillingFloor.exe not found under {kfGame}");

            foreach (var p in Process.GetProcessesByName("KillingFloor"))
            {
                try
                {
                    if (string.Equals(p.MainModule?.FileName, kfExe, StringComparison.OrdinalIgnoreCase))
                        throw new InvalidOperationException("KillingFloor.exe is already running. Close it (or click Repair / Stop VR) before launching.");
                }
                catch (InvalidOperationException) { throw; }
                catch { }
            }
            foreach (var p in Process.GetProcessesByName("KFVRXrHost")) { try { p.Kill(); } catch { } }

            string mode = settings.start_mode ?? "menu";
            int diff = settings.difficulty;
            string map = settings.map ?? "KF-Offices";
            if (mode == "menu")
            {
                map = "KF-WestLondon";
                if (!File.Exists(Path.Combine(kfGame, $@"Maps\{map}.rom")))
                {
                    foreach (string cand in new[] { "KF-Biohazard", "KF-Stronghold", "KF-Aperture", "KF-Offices" })
                        if (File.Exists(Path.Combine(kfGame, $@"Maps\{cand}.rom"))) { map = cand; break; }
                }
            }

            string url, summaryLabel;
            if (mode == "join")
            {
                var pj = ParseJoinCode(settings.join_target);
                if (!string.IsNullOrEmpty(pj.Version) && !pj.Version.Equals(layout.Version, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException($"Version mismatch! The host is running {pj.Version}, but you have {layout.Version}. Everyone in a co-op match needs the same KFVR version.");
                url = pj.Url + (settings.desktop_mode ? "?KFVRDesktop=1" : "");
                summaryLabel = $"Join {pj.Host}:{pj.Port}";
            }
            else
            {
                map = SteamLocator.StripRomExtension(map);
                if (SteamLocator.FindMapFile(kfGame, map) == null)
                    throw new InvalidOperationException($"Map not found: {map}.rom (checked Maps\\, TestMaps\\, and KillingFloor.ini Paths=)");
                string gameType = SteamLocator.GameTypeForMap(map);
                var sb = new StringBuilder($"{map}.rom?Game={gameType}?Mutator=KFVRNetCrossplay.KFVRCrossplayMutator?Difficulty={diff}");
                if (settings.desktop_mode)
                {
                    sb.Append("?KFVRDesktop=1");
                    if (mode == "listen")
                    {
                        sb.Append("?Listen");
                        if (!string.IsNullOrEmpty(settings.host_password)) sb.Append("?GamePassword=").Append(settings.host_password);
                    }
                    if (mode == "sandbox") sb.Append("?KFVRSandbox=1");
                }
                else
                {
                    if (mode == "menu") sb.Append("?KFVRMenu=1");
                    if (mode == "listen")
                    {
                        sb.Append("?Listen");
                        if (!string.IsNullOrEmpty(settings.host_password)) sb.Append("?GamePassword=").Append(settings.host_password);
                    }
                    if (mode == "sandbox") sb.Append("?KFVRSandbox=1");
                    if (settings.physical_reloads) sb.Append("?KFVRPhysicalReloads=1");
                }
                url = sb.ToString();
                string modeShort = mode == "menu" ? "Church Hub" : mode == "listen" ? $"Host {map}" : mode == "sandbox" ? $"Sandbox {map}" : $"Solo {map}";
                summaryLabel = settings.desktop_mode ? $"{modeShort} (Desktop)" : modeShort;
            }

            onStatus?.Invoke("Staging KFVRNetCrossplay.u + KFVRGameplay.u and syncing persistent VR INI profile...");
            if (!File.Exists(layout.NetPackageSrc)) throw new InvalidOperationException($"Missing required mod file: {layout.NetPackageSrc}");
            if (!File.Exists(layout.PackageSrc)) throw new InvalidOperationException($"Missing required mod file: {layout.PackageSrc}");
            AtomicCopyFile(layout.NetPackageSrc, Path.Combine(kfGame, @"System\KFVRNetCrossplay.u"));
            AtomicCopyFile(layout.PackageSrc, Path.Combine(kfGame, @"System\KFVRGameplay.u"));

            // Seamlessly upgrade any pre-v0.2.45 KFVRLocalHands.u (1.18x hands / 1.00x forearms) or pre-v0.2.38 KFVRLocalWeapons.u in pure C# (zero Python!)
            var assets = SteamLocator.GetLocalAssetsStatus(kfGame);
            if (assets.SdkPresent)
            {
                if (assets.HandsInstalled && !assets.HandsHasRev0245)
                {
                    try
                    {
                        onStatus?.Invoke("Upgrading local KFVRLocalHands.u to v0.2.45 (1.18x hands / 1.00x forearms)...");
                        LocalHandsBuilder.BuildAndInstall(layout, kfGame);
                    }
                    catch { }
                }
                if (assets.WeaponsInstalled && !assets.WeaponsHasRev0238)
                {
                    try
                    {
                        onStatus?.Invoke("Upgrading local KFVRLocalWeapons.u with recessed FAL port & 360-deg repairs...");
                        LocalWeaponsBuilder.BuildAndInstall(layout, kfGame);
                    }
                    catch { }
                }
            }

            var prof = settings.PrepareProfile(layout);
            settings.last_played_summary = summaryLabel;
            settings.Save(layout);

            if (settings.desktop_mode)
            {
                string cli = $"{url} -windowed ini={prof.EngineIni} userini={prof.UserIni}";
                onStatus?.Invoke($"Killing Floor Desktop Companion active ({summaryLabel}). Close Killing Floor to end session.");
                var psi = new ProcessStartInfo { FileName = kfExe, Arguments = cli, WorkingDirectory = Path.Combine(kfGame, "System"), UseShellExecute = false };
                using (var proc = Process.Start(psi))
                {
                    proc.WaitForExit();
                    if (proc.ExitCode != 0) throw new InvalidOperationException($"Killing Floor Desktop Companion exited with code {proc.ExitCode}.");
                }
                return;
            }

            foreach (string req in new[] { layout.LauncherExe, layout.RuntimeDll, layout.XrHostExe, layout.LoaderDll })
                if (!File.Exists(req)) throw new InvalidOperationException($"Missing required mod file: {req}");

            onStatus?.Invoke("Checking OpenXR headset connection...");
            var probe = XrProbe.Probe(layout.XrHostExe, settings.runtime);
            if (!probe.Ok)
            {
                string rt = !string.IsNullOrEmpty(probe.Runtime) ? probe.Runtime : "your OpenXR runtime";
                string err = !string.IsNullOrEmpty(probe.Error) ? probe.Error : $"exit code {probe.ExitCode}";
                throw new InvalidOperationException($"VR headset not connected to {rt} ({err}). Connect your headset in Virtual Desktop / SteamVR / Quest Link first (or toggle Desktop Companion mode).");
            }

            int reqScale = Math.Max(25, Math.Min(100, settings.scale));
            int casSharp = Math.Max(0, Math.Min(100, settings.cas_sharpness));
            var eff = XrProbe.ResolveEffectiveScale(probe.EyeWidth, probe.EyeHeight, reqScale, settings.cpu_fallback);

            var argList = new List<string>
            {
                "--game", kfGame,
                "--dll", layout.RuntimeDll,
                "--host", layout.XrHostExe,
                "--url", url,
                "--engine-ini", prof.EngineIni,
                "--user-ini", prof.UserIni,
                "--log-dir", layout.LogDir,
                "--scale", eff.Scale.ToString(),
                "--cas-sharpness", casSharp.ToString(),
                "--snap-degrees", settings.snap_degrees.ToString(),
            };
            if (settings.smooth_turn) argList.Add("--smooth-turn");
            if (settings.cpu_fallback) argList.Add("--cpu");
            if (settings.no_mirror) argList.Add("--no-mirror");

            string rtLabel = !string.IsNullOrEmpty(probe.Runtime) ? probe.Runtime : settings.runtime;
            string hostNote = mode == "listen" ? $" | Port {settings.host_port} (UDP)" : "";
            onStatus?.Invoke($"Killing Floor VR active ({summaryLabel} • {eff.Width}x{eff.Height} • CAS {casSharp}% • {rtLabel}{hostNote}). Close Killing Floor to end session.");

            var launchPsi = new ProcessStartInfo
            {
                FileName = layout.LauncherExe,
                Arguments = string.Join(" ", argList.Select(QuoteArg)),
                WorkingDirectory = layout.Root,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            if (!string.IsNullOrEmpty(probe.XrRuntimeEnv))
                launchPsi.EnvironmentVariables["XR_RUNTIME_JSON"] = probe.XrRuntimeEnv;

            var lines = new List<string> { $"Launching Killing Floor VR ({summaryLabel}, Scale {eff.Scale}%, CAS {casSharp}%, {rtLabel})..." };
            int exitCode;
            using (var p = Process.Start(launchPsi))
            {
                p.OutputDataReceived += (_, e) => { if (e.Data != null) lock (lines) lines.Add(e.Data); };
                p.ErrorDataReceived += (_, e) => { if (e.Data != null) lock (lines) lines.Add(e.Data); };
                p.BeginOutputReadLine();
                p.BeginErrorReadLine();
                p.WaitForExit();
                exitCode = p.ExitCode;
            }

            try { File.WriteAllText(Path.Combine(layout.LogDir, "launcher-last.log"), string.Join("\r\n", lines), new UTF8Encoding(false)); } catch { }
            if (exitCode != 0)
            {
                string errLine = lines.LastOrDefault(l => Regex.IsMatch(l, "error:|FAIL|exception", RegexOptions.IgnoreCase))
                    ?? lines.LastOrDefault(l => !string.IsNullOrWhiteSpace(l));
                string detail = !string.IsNullOrEmpty(errLine) ? $" ({errLine})" : "";
                throw new InvalidOperationException($"KFVR exited with code {exitCode}{detail}. Click 'Bug report ZIP' or 'Repair' to recover.");
            }
        }

        private static string QuoteArg(string a) => (a.Contains(" ") || a.Contains("\"")) ? "\"" + a.Replace("\"", "\\\"") + "\"" : a;

        public static int StopSession()
        {
            int closed = 0;
            foreach (var p in Process.GetProcessesByName("KillingFloor"))
            {
                try
                {
                    if (p.CloseMainWindow()) p.WaitForExit(4000);
                    if (!p.HasExited) p.Kill();
                    closed++;
                }
                catch { }
            }
            foreach (string name in new[] { "KFVRXrHost", "KFVRLaunch" })
            {
                foreach (var p in Process.GetProcessesByName(name)) { try { p.Kill(); closed++; } catch { } }
            }
            return closed;
        }

        public static string RepairAfterCrash(KfvrLayout layout, KfvrSettings settings)
        {
            layout.EnsureDirs();
            var notes = new List<string>();
            int killed = StopSession();
            notes.Add($"1. Closed {killed} lingering KillingFloor / KFVR process(es).");

            int cleaned = 0;
            foreach (string dir in new[] { layout.DataDir, layout.ProfileDir })
            {
                if (!Directory.Exists(dir)) continue;
                foreach (string tmp in Directory.GetFiles(dir, "*.tmp"))
                {
                    try { File.Delete(tmp); cleaned++; } catch { }
                }
            }
            notes.Add($"2. Cleared {cleaned} temporary lock/staging file(s).");

            var chk = SteamLocator.VerifyGameInstall(settings.game_dir);
            if (chk.Ok)
            {
                notes.Add("3. Verified stock Killing Floor 1 (build 1065) binaries are intact and unmodified.");
                if (File.Exists(layout.NetPackageSrc))
                    AtomicCopyFile(layout.NetPackageSrc, Path.Combine(settings.game_dir, @"System\KFVRNetCrossplay.u"));
                if (File.Exists(layout.PackageSrc))
                {
                    AtomicCopyFile(layout.PackageSrc, Path.Combine(settings.game_dir, @"System\KFVRGameplay.u"));
                    notes.Add($"4. Re-staged fresh KFVRNetCrossplay.u + KFVRGameplay.u ({layout.Version}).");
                }
                settings.PrepareProfile(layout, rebuildEngineIni: true);
                notes.Add("5. Rebuilt clean KFVR.ini while preserving your VR settings & height calibration in KFVRUser.ini.");
            }
            else
            {
                notes.Add("3. [WARN] Killing Floor 1 install check reported issues: " + string.Join("; ", chk.Issues));
            }
            notes.Add("Repair complete. Normal Killing Floor and KFVR are ready.");
            return string.Join("\r\n", notes);
        }

        public static List<string> UninstallMod(string gameDir)
        {
            var removed = new List<string>();
            var dirs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (!string.IsNullOrWhiteSpace(gameDir)) dirs.Add(gameDir);
            string detected = SteamLocator.FindKillingFloorInstall();
            if (!string.IsNullOrWhiteSpace(detected)) dirs.Add(detected);

            foreach (string d in dirs)
            {
                foreach (string pkg in new[] { "KFVRNetCrossplay.u", "KFVRGameplay.u", "KFVRLocalHands.u", "KFVRLocalWeapons.u" })
                {
                    string p = Path.Combine(d, "System", pkg);
                    if (File.Exists(p))
                    {
                        try { File.Delete(p); removed.Add(p); } catch { }
                    }
                }
            }
            return removed;
        }

        public static string CreateDesktopShortcut(KfvrLayout layout)
        {
            string exe = Process.GetCurrentProcess().MainModule?.FileName;
            if (string.IsNullOrEmpty(exe) || !File.Exists(exe))
                exe = Path.Combine(layout.Root, "KFVR-Launcher.exe");
            string desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            string lnkPath = Path.Combine(desktop, "Killing Floor VR.lnk");
            Type shellType = Type.GetTypeFromProgID("WScript.Shell");
            dynamic shell = Activator.CreateInstance(shellType);
            dynamic sc = shell.CreateShortcut(lnkPath);
            sc.TargetPath = exe;
            sc.WorkingDirectory = Path.GetDirectoryName(exe);
            sc.IconLocation = exe + ",0";
            sc.Description = "Killing Floor 1 VR Launcher";
            sc.Save();
            return lnkPath;
        }
    }
}
