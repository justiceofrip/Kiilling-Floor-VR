using System;
using System.IO;
using System.Text.RegularExpressions;

namespace KfvrLauncher.Core
{
    public sealed class KfvrLayout
    {
        public const string CurrentVersion = "v0.2.57-preview";
        public const string GithubRepo = "justiceofrip/Kiilling-Floor-VR";

        public string Root { get; }
        public string PersistRoot { get; }
        public bool IsRelease { get; }
        public string Version => CurrentVersion;
        public string LauncherExe { get; }
        public string RuntimeDll { get; }
        public string XrHostExe { get; }
        public string LoaderDll { get; }
        public string NetPackageSrc { get; }
        public string PackageSrc { get; }
        public string DataDir { get; }
        public string LogDir { get; }
        public string ProfileDir { get; }
        public string LegacyDataDir { get; }
        public string LegacyProfDir { get; }

        public KfvrLayout(string rootDir = null)
        {
            if (string.IsNullOrWhiteSpace(rootDir))
            {
                string exeDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');
                // Support both release root (KFVR-Launcher.exe next to bin\) and dev build output (launcher-cs\bin\Release)
                if (File.Exists(Path.Combine(exeDir, @"bin\x86\KFVRLaunch.exe"))
                    || File.Exists(Path.Combine(exeDir, @"build\x86\KFVRLaunch.exe")))
                {
                    rootDir = exeDir;
                }
                else
                {
                    DirectoryInfo cur = new DirectoryInfo(exeDir);
                    while (cur != null)
                    {
                        if (File.Exists(Path.Combine(cur.FullName, @"bin\x86\KFVRLaunch.exe"))
                            || File.Exists(Path.Combine(cur.FullName, @"build\x86\KFVRLaunch.exe")))
                        {
                            rootDir = cur.FullName;
                            break;
                        }
                        cur = cur.Parent;
                    }
                    if (string.IsNullOrWhiteSpace(rootDir)) rootDir = exeDir;
                }
            }

            Root = Path.GetFullPath(rootDir).TrimEnd('\\', '/');
            IsRelease = File.Exists(Path.Combine(Root, @"bin\x86\KFVRLaunch.exe"));
            if (IsRelease)
            {
                LauncherExe   = Path.Combine(Root, @"bin\x86\KFVRLaunch.exe");
                RuntimeDll    = Path.Combine(Root, @"bin\x86\KFVRRuntime.dll");
                XrHostExe     = Path.Combine(Root, @"bin\x64\KFVRXrHost.exe");
                LoaderDll     = Path.Combine(Root, @"bin\x64\runtime\openxr\win64\openxr_loader.dll");
                NetPackageSrc = Path.Combine(Root, @"package\KFVRNetCrossplay.u");
                PackageSrc    = Path.Combine(Root, @"package\KFVRGameplay.u");
            }
            else
            {
                LauncherExe   = Path.Combine(Root, @"build\x86\KFVRLaunch.exe");
                RuntimeDll    = Path.Combine(Root, @"build\x86\KFVRRuntime.dll");
                XrHostExe     = Path.Combine(Root, @"build\x64\KFVRXrHost.exe");
                LoaderDll     = Path.Combine(Root, @"build\x64\runtime\openxr\win64\openxr_loader.dll");
                NetPackageSrc = Path.Combine(Root, @"build\unrealscript\KFVRNetCrossplay.u");
                PackageSrc    = Path.Combine(Root, @"build\unrealscript\KFVRGameplay.u");
            }

            string localApp = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            PersistRoot = !string.IsNullOrWhiteSpace(localApp) ? Path.Combine(localApp, "KFVR") : Root;
            DataDir = Path.Combine(PersistRoot, "data");
            LogDir = Path.Combine(PersistRoot, "logs");

            // UE2 ini= / userini= CLI flags cannot contain whitespace or quotes.
            if (!Regex.IsMatch(PersistRoot, @"[\s""]"))
                ProfileDir = Path.Combine(PersistRoot, "profile");
            else if (!Regex.IsMatch(Root, @"[\s""]"))
                ProfileDir = Path.Combine(Root, "profile");
            else
                ProfileDir = @"C:\KFVR_Profile";

            LegacyDataDir = Path.Combine(Root, "data");
            LegacyProfDir = Path.Combine(Root, "profile");
        }

        public void EnsureDirs()
        {
            Directory.CreateDirectory(DataDir);
            Directory.CreateDirectory(LogDir);
            Directory.CreateDirectory(ProfileDir);

            // One-time migration from legacy per-folder storage into %LOCALAPPDATA%\KFVR
            string dstSettings = Path.Combine(DataDir, "settings.json");
            string oldSettings = Path.Combine(LegacyDataDir, "settings.json");
            if (!File.Exists(dstSettings) && !string.Equals(oldSettings, dstSettings, StringComparison.OrdinalIgnoreCase) && File.Exists(oldSettings))
            {
                try { File.Copy(oldSettings, dstSettings, true); } catch { }
            }

            string dstUserIni = Path.Combine(ProfileDir, "KFVRUser.ini");
            string oldUserIni = Path.Combine(LegacyProfDir, "KFVRUser.ini");
            if (!File.Exists(dstUserIni) && !string.Equals(oldUserIni, dstUserIni, StringComparison.OrdinalIgnoreCase) && File.Exists(oldUserIni))
            {
                try { File.Copy(oldUserIni, dstUserIni, true); } catch { }
            }
        }
    }
}
