using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace KfvrLauncher.Core
{
    public sealed class GameInstallCheck
    {
        public bool Ok { get; set; }
        public List<string> Issues { get; } = new List<string>();
        public Dictionary<string, string> Hashes { get; } = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    }

    public sealed class LocalAssetsStatus
    {
        public bool HandsInstalled { get; set; }
        public bool HandsHasRev0245 { get; set; }
        public bool WeaponsInstalled { get; set; }
        public bool WeaponsHasRev0238 { get; set; }
        public bool SdkPresent { get; set; }
        public string SdkPath { get; set; } = "";

        public string HandsLabel =>
            HandsInstalled && HandsHasRev0245 ? "Native KF1 hands + forearms installed (KFVRLocalHands.u, 56 character skins, v0.2.45)" :
            HandsInstalled ? "Native KF1 hands installed (will auto-upgrade to 1.18x hands + 1.00x forearms on launch)" :
            "Standalone tactical gloves (optional: build local KF1 assets — zero Python needed!)";

        public string WeaponsLabel =>
            WeaponsInstalled && WeaponsHasRev0238 ? "Solid 360-deg VR weapons installed (KFVRLocalWeapons.u — 9 repaired meshes)" :
            WeaponsInstalled ? "Solid 360-deg VR weapons installed (will auto-upgrade FAL recessed port & repairs on launch)" :
            "Stock viewmodels (two-sided fallback active; build local assets for solid 360-deg meshes)";
    }

    public static class SteamLocator
    {
        private static readonly Dictionary<string, string> AuditedHashes = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            ["KillingFloor.exe"] = "e4110d7c2b4971a764fc2ff0af457fff362aaf38d38f16f58e1cac5cbfb9876e",
            ["Core.dll"]         = "570c6edc97a61d3f8ae8096e30b1ec8860d1239d05f4f532e65965cd1660953c",
            ["D3D9Drv.dll"]      = "13e554b730f246d5361742348eb1c1409cf5068d027374121ee4d3d61cb79690",
        };

        private static readonly string[] StockMaps =
        {
            "KF-Offices", "KF-BioticsLab", "KF-WestLondon", "KF-Farm", "KF-Manor",
            "KF-Foundry", "KF-Bedlam", "KF-Wyre", "KF-Hospitalhorrors", "KF-MountainPass",
            "KF-Suburbia", "KF-Waterworks", "KF-Crash", "KF-FilthsCross", "KF-Departed",
            "KF-Icebreaker", "KF-Biohazard", "KF-AbusementPark", "KF-Deck16", "KF-Aperture",
            "KF-Hellride", "KF-HillbillyHorror", "KF-MoonBase", "KF-Stronghold", "KF-Transit",
            "KF-FrightYard", "KF-SirenBelly", "KF-Steamland", "KF-ThrillsChills"
        };

        public static List<string> GetSteamLibraryRoots()
        {
            var roots = new List<string>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            void AddRoot(string r)
            {
                if (string.IsNullOrWhiteSpace(r)) return;
                string clean = r.Replace('/', '\\').TrimEnd('\\');
                if (clean.Length > 0 && seen.Add(clean)) roots.Add(clean);
            }

            string[] regCandidates =
            {
                ReadReg(Registry.CurrentUser, @"Software\Valve\Steam", "SteamPath"),
                ReadReg(Registry.LocalMachine, @"SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath"),
                ReadReg(Registry.LocalMachine, @"SOFTWARE\Valve\Steam", "InstallPath"),
            };

            foreach (string steamRoot in regCandidates)
            {
                if (string.IsNullOrWhiteSpace(steamRoot)) continue;
                string norm = steamRoot.Replace('/', '\\').TrimEnd('\\');
                AddRoot(norm);
                string vdf = Path.Combine(norm, @"steamapps\libraryfolders.vdf");
                if (File.Exists(vdf))
                {
                    try
                    {
                        foreach (string line in File.ReadAllLines(vdf))
                        {
                            Match m = Regex.Match(line, "\"path\"\\s+\"([^\"]+)\"");
                            if (m.Success) AddRoot(m.Groups[1].Value.Replace(@"\\", @"\"));
                        }
                    }
                    catch { }
                }
            }

            foreach (DriveInfo drv in DriveInfo.GetDrives())
            {
                try
                {
                    if (drv.DriveType != DriveType.Fixed && drv.DriveType != DriveType.Removable) continue;
                    string root = drv.Name.TrimEnd('\\');
                    foreach (string rel in new[] { "SteamLibrary", "Steam", @"Program Files (x86)\Steam", @"Program Files\Steam", @"Games\Steam", @"Games\SteamLibrary" })
                        AddRoot(root + "\\" + rel);
                }
                catch { }
            }

            return roots;
        }

        private static string ReadReg(RegistryKey hive, string subKey, string valueName)
        {
            try
            {
                using (RegistryKey k = hive.OpenSubKey(subKey))
                    return k?.GetValue(valueName) as string;
            }
            catch { return null; }
        }

        public static string FindKillingFloorInstall()
        {
            foreach (string lib in GetSteamLibraryRoots())
            {
                string dir = Path.Combine(lib, @"steamapps\common\KillingFloor");
                if (File.Exists(Path.Combine(dir, @"System\KillingFloor.exe")))
                    return Path.GetFullPath(dir).TrimEnd('\\');
            }
            return null;
        }

        public static string FindSdkUcc(string gameDir = null)
        {
            var cands = new List<string>();
            if (!string.IsNullOrWhiteSpace(gameDir))
            {
                try { cands.Add(Path.Combine(Path.GetFullPath(gameDir).TrimEnd('\\'), @"System\ucc.exe")); } catch { }
            }
            foreach (string lib in GetSteamLibraryRoots())
            {
                cands.Add(Path.Combine(lib, @"steamapps\common\KillingFloor\System\ucc.exe"));
                cands.Add(Path.Combine(lib, @"steamapps\common\Killing Floor SDK\System\ucc.exe"));
            }
            foreach (string p in cands)
            {
                if (!string.IsNullOrWhiteSpace(p) && File.Exists(p))
                    return Path.GetFullPath(p);
            }
            return null;
        }

        public static List<string> GetInstalledMaps(string gameDir)
        {
            var result = new List<string>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (!string.IsNullOrWhiteSpace(gameDir))
            {
                string mapsDir = Path.Combine(gameDir, "Maps");
                if (Directory.Exists(mapsDir))
                {
                    var disk = Directory.GetFiles(mapsDir, "*.rom")
                        .Select(Path.GetFileNameWithoutExtension)
                        .Where(n => !string.IsNullOrEmpty(n) && Regex.IsMatch(n, @"^[A-Za-z0-9_-]+$"))
                        .ToList();
                    var diskSet = new HashSet<string>(disk, StringComparer.OrdinalIgnoreCase);
                    foreach (string sm in StockMaps)
                        if (diskSet.Contains(sm) && seen.Add(sm)) result.Add(sm);
                    foreach (string cm in disk.Where(n => n.StartsWith("KF-", StringComparison.OrdinalIgnoreCase)).OrderBy(n => n, StringComparer.OrdinalIgnoreCase))
                        if (seen.Add(cm)) result.Add(cm);
                }
            }
            if (result.Count == 0)
            {
                result.AddRange(new[] { "KF-Offices", "KF-BioticsLab", "KF-WestLondon", "KF-Farm", "KF-Manor", "KF-Foundry", "KF-Bedlam", "KF-Wyre", "KF-Hospitalhorrors", "KF-MountainPass" });
            }
            return result;
        }

        public static GameInstallCheck VerifyGameInstall(string gameDir)
        {
            var chk = new GameInstallCheck();
            if (string.IsNullOrWhiteSpace(gameDir) || !Directory.Exists(gameDir))
            {
                chk.Issues.Add("Killing Floor 1 folder not found. Select your Steam KillingFloor directory.");
                return chk;
            }
            foreach (string file in new[] { "KillingFloor.exe", "Core.dll", "D3D9Drv.dll" })
            {
                string p = Path.Combine(gameDir, "System", file);
                if (!File.Exists(p))
                {
                    chk.Issues.Add($"Missing {file} in {gameDir}\\System");
                    continue;
                }
                string actual = Sha256Hex(p);
                chk.Hashes[file] = actual;
                if (!actual.Equals(AuditedHashes[file], StringComparison.OrdinalIgnoreCase))
                    chk.Issues.Add($"{file} hash mismatch (expected Steam KF1 build 1065).");
            }
            if (!File.Exists(Path.Combine(gameDir, @"System\KillingFloor.ini"))
                || !File.Exists(Path.Combine(gameDir, @"System\User.ini")))
            {
                chk.Issues.Add("KillingFloor.ini or User.ini missing — launch normal Killing Floor 1 once in Steam first.");
            }
            chk.Ok = chk.Issues.Count == 0;
            return chk;
        }

        public static LocalAssetsStatus GetLocalAssetsStatus(string gameDir)
        {
            var st = new LocalAssetsStatus();
            if (string.IsNullOrWhiteSpace(gameDir)) return st;
            string handsPath = Path.Combine(gameDir, @"System\KFVRLocalHands.u");
            if (File.Exists(handsPath))
            {
                st.HandsInstalled = true;
                try
                {
                    string ascii = Encoding.ASCII.GetString(File.ReadAllBytes(handsPath));
                    st.HandsHasRev0245 = ascii.Contains("NativeHandArmLeft") && ascii.Contains("KFVRHandsRev0245");
                }
                catch { }
            }
            string weapPath = Path.Combine(gameDir, @"System\KFVRLocalWeapons.u");
            if (File.Exists(weapPath))
            {
                st.WeaponsInstalled = true;
                try
                {
                    string ascii = Encoding.ASCII.GetString(File.ReadAllBytes(weapPath));
                    st.WeaponsHasRev0238 = ascii.Contains("KFVRWeaponsRev0238");
                }
                catch { }
            }
            string ucc = FindSdkUcc(gameDir);
            st.SdkPresent = !string.IsNullOrWhiteSpace(ucc);
            st.SdkPath = ucc ?? "";
            return st;
        }

        public static string Sha256Hex(string filePath)
        {
            using (var sha = SHA256.Create())
            using (var fs = File.OpenRead(filePath))
            {
                byte[] hash = sha.ComputeHash(fs);
                var sb = new StringBuilder(hash.Length * 2);
                foreach (byte b in hash) sb.Append(b.ToString("x2"));
                return sb.ToString();
            }
        }
    }
}
