using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace KfvrLauncher.Core
{
    public sealed class UpdateCheckResult
    {
        public bool UpdateAvailable { get; set; }
        public string LatestTag { get; set; } = KfvrLayout.CurrentVersion;
        public string Url { get; set; } = $"https://github.com/{KfvrLayout.GithubRepo}/releases";
        public string DownloadUrl { get; set; } = "";
        public string AssetName { get; set; } = "";
        public double AssetSizeMb { get; set; }
        public string Summary { get; set; } = "";
        public string Message { get; set; } = "";
    }

    public static class UpdateManager
    {
        public static bool CompareTagNewer(string candidateTag, string currentTag)
        {
            Match m1 = Regex.Match(candidateTag ?? "", @"(\d+)\.(\d+)\.(\d+)");
            Match m2 = Regex.Match(currentTag ?? "", @"(\d+)\.(\d+)\.(\d+)");
            if (!m1.Success || !m2.Success) return !string.Equals(candidateTag, currentTag, StringComparison.OrdinalIgnoreCase);
            var v1 = new Version(int.Parse(m1.Groups[1].Value), int.Parse(m1.Groups[2].Value), int.Parse(m1.Groups[3].Value));
            var v2 = new Version(int.Parse(m2.Groups[1].Value), int.Parse(m2.Groups[2].Value), int.Parse(m2.Groups[3].Value));
            if (v1 > v2) return true;
            if (v1 < v2) return false;
            return !(candidateTag ?? "").Contains("-") && (currentTag ?? "").Contains("-");
        }

        public static bool CanSelfUpdate(KfvrLayout layout)
        {
            return layout != null && layout.IsRelease && !Directory.Exists(Path.Combine(layout.Root, ".git"));
        }

        public static UpdateCheckResult CheckUpdates(bool includePrerelease = true, int timeoutMs = 8000)
        {
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
            string uri = $"https://api.github.com/repos/{KfvrLayout.GithubRepo}/releases?per_page=15";
            var req = (HttpWebRequest)WebRequest.Create(uri);
            req.UserAgent = $"KFVR-Launcher/{KfvrLayout.CurrentVersion}";
            req.Accept = "application/vnd.github+json";
            req.Timeout = timeoutMs;

            string content;
            using (var resp = (HttpWebResponse)req.GetResponse())
            using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                content = sr.ReadToEnd();

            var parsed = new JavaScriptSerializer().Deserialize<ArrayList>(content);
            var filtered = new List<Dictionary<string, object>>();
            if (parsed != null)
            {
                foreach (object item in parsed)
                {
                    if (!(item is Dictionary<string, object> d)) continue;
                    bool draft = d.TryGetValue("draft", out object dr) && dr is bool db && db;
                    bool pre = d.TryGetValue("prerelease", out object pr) && pr is bool pb && pb;
                    if (!draft && (includePrerelease || !pre)) filtered.Add(d);
                }
            }

            if (filtered.Count == 0)
                return new UpdateCheckResult { Message = $"No published releases found. Current: {KfvrLayout.CurrentVersion}." };

            var best = filtered[0];
            string bestTag = best["tag_name"]?.ToString() ?? KfvrLayout.CurrentVersion;
            foreach (var rel in filtered)
            {
                string rt = rel["tag_name"]?.ToString() ?? "";
                if (CompareTagNewer(rt, bestTag)) { best = rel; bestTag = rt; }
            }

            bool newer = CompareTagNewer(bestTag, KfvrLayout.CurrentVersion);
            string dlUrl = "", assetName = "";
            double sizeMb = 0.0;
            if (best.TryGetValue("assets", out object aObj) && aObj is ArrayList assets)
            {
                Dictionary<string, object> pick = null;
                foreach (object ao in assets)
                {
                    if (!(ao is Dictionary<string, object> ad)) continue;
                    string nm = ad.TryGetValue("name", out object nObj) ? nObj?.ToString() ?? "" : "";
                    if (nm.StartsWith("KillingFloor-VR-", StringComparison.OrdinalIgnoreCase) && nm.EndsWith("-win.zip", StringComparison.OrdinalIgnoreCase))
                    { pick = ad; break; }
                    if (pick == null && nm.EndsWith(".zip", StringComparison.OrdinalIgnoreCase)) pick = ad;
                }
                if (pick != null)
                {
                    string u = pick.TryGetValue("browser_download_url", out object uObj) ? uObj?.ToString() ?? "" : "";
                    if (u.StartsWith($"https://github.com/{KfvrLayout.GithubRepo}/releases/download/", StringComparison.OrdinalIgnoreCase))
                    {
                        dlUrl = u;
                        assetName = pick.TryGetValue("name", out object nObj) ? nObj?.ToString() ?? "" : "";
                        if (pick.TryGetValue("size", out object sObj) && double.TryParse(sObj?.ToString(), out double sz))
                            sizeMb = Math.Round(sz / (1024.0 * 1024.0), 2);
                    }
                }
            }

            string summary = "";
            if (best.TryGetValue("body", out object bObj) && bObj != null)
            {
                var lines = new List<string>();
                foreach (string raw in bObj.ToString().Split(new[] { "\r\n", "\n" }, StringSplitOptions.None))
                {
                    string cl = raw.Trim();
                    if (string.IsNullOrEmpty(cl) || cl.StartsWith("### Verification") || cl.StartsWith("## ")) continue;
                    cl = Regex.Replace(cl, @"\*\*(.*?)\*\*", "$1");
                    cl = Regex.Replace(cl, @"`([^`]*)`", "$1");
                    lines.Add(cl);
                    if (lines.Count >= 6) break;
                }
                summary = string.Join("\n", lines);
                if (summary.Length > 480) summary = summary.Substring(0, 477) + "...";
            }

            string sizeNote = sizeMb > 0 ? $" ({sizeMb:0.##} MB)" : "";
            return new UpdateCheckResult
            {
                UpdateAvailable = newer,
                LatestTag = bestTag,
                Url = best.TryGetValue("html_url", out object hObj) ? hObj?.ToString() ?? "" : "",
                DownloadUrl = dlUrl,
                AssetName = assetName,
                AssetSizeMb = sizeMb,
                Summary = summary,
                Message = newer ? $"New release available: {bestTag}{sizeNote} (installed: {KfvrLayout.CurrentVersion})." : $"Up to date ({KfvrLayout.CurrentVersion})."
            };
        }

        public static void DownloadAndLaunchInPlaceUpdater(KfvrLayout layout, KfvrSettings settings, string downloadUrl, string targetTag)
        {
            if (!CanSelfUpdate(layout))
                throw new InvalidOperationException("In-place auto-update only runs on extracted release installs (not inside a git development checkout).");
            string expectedPrefix = $"https://github.com/{KfvrLayout.GithubRepo}/releases/download/";
            if (!downloadUrl.StartsWith(expectedPrefix, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException($"Refused unverified update URL: {downloadUrl}");

            string stageRoot = Path.Combine(layout.DataDir, "update_stage");
            if (Directory.Exists(stageRoot)) { try { Directory.Delete(stageRoot, true); } catch { } }
            Directory.CreateDirectory(stageRoot);

            string zipPath = Path.Combine(stageRoot, "release.zip");
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
            using (var wc = new WebClient())
            {
                wc.Headers.Add("User-Agent", $"KFVR-Launcher/{KfvrLayout.CurrentVersion}");
                wc.DownloadFile(downloadUrl, zipPath);
            }
            if (new FileInfo(zipPath).Length < 250000)
                throw new InvalidOperationException("Downloaded update archive was incomplete or corrupt.");

            string extractDir = Path.Combine(stageRoot, "extracted");
            ZipFile.ExtractToDirectory(zipPath, extractDir);

            string payloadDir = extractDir;
            if (!File.Exists(Path.Combine(payloadDir, @"bin\x86\KFVRLaunch.exe")))
            {
                var subDirs = Directory.GetDirectories(extractDir);
                if (subDirs.Length == 1 && File.Exists(Path.Combine(subDirs[0], @"bin\x86\KFVRLaunch.exe")))
                    payloadDir = subDirs[0];
            }

            foreach (string rel in new[] { @"bin\x86\KFVRLaunch.exe", @"bin\x86\KFVRRuntime.dll", @"bin\x64\KFVRXrHost.exe", @"package\KFVRNetCrossplay.u", @"package\KFVRGameplay.u" })
                if (!File.Exists(Path.Combine(payloadDir, rel)))
                    throw new InvalidOperationException($"Update archive failed integrity check (missing {rel}).");

            SessionRunner.StopSession();

            // Launch tiny hidden batch updater (runs completely invisible via CreateNoWindow=true) to swap files after our EXE exits and relaunch KFVR-Launcher.exe!
            string batPath = Path.Combine(stageRoot, "apply_update.cmd");
            int pid = Process.GetCurrentProcess().Id;
            string gameSys = (!string.IsNullOrEmpty(settings.game_dir) && Directory.Exists(Path.Combine(settings.game_dir, "System")))
                ? Path.Combine(settings.game_dir, "System") : "";
            string bat = $@"@echo off
setlocal
:waitloop
tasklist /FI ""PID eq {pid}"" 2>NUL | find /I ""{pid}"" >NUL
if %ERRORLEVEL%==0 (
    ping -n 2 127.0.0.1 >NUL
    goto waitloop
)
xcopy /E /Y /I /Q ""{payloadDir}\*"" ""{layout.Root}\"" >NUL
{(string.IsNullOrEmpty(gameSys) ? "" : $@"if exist ""{layout.Root}\package\KFVRNetCrossplay.u"" copy /Y ""{layout.Root}\package\KFVRNetCrossplay.u"" ""{gameSys}\KFVRNetCrossplay.u"" >NUL")}
{(string.IsNullOrEmpty(gameSys) ? "" : $@"if exist ""{layout.Root}\package\KFVRGameplay.u"" copy /Y ""{layout.Root}\package\KFVRGameplay.u"" ""{gameSys}\KFVRGameplay.u"" >NUL")}
del /F /Q ""{zipPath}"" 2>NUL
rmdir /S /Q ""{extractDir}"" 2>NUL
if exist ""{layout.Root}\KFVR-Launcher.exe"" (
    start """" ""{layout.Root}\KFVR-Launcher.exe"" --just-updated ""{targetTag}""
)
";
            File.WriteAllText(batPath, bat, Encoding.ASCII);
            Process.Start(new ProcessStartInfo
            {
                FileName = "cmd.exe",
                Arguments = $"/C \"{batPath}\"",
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden,
            });
        }
    }
}
