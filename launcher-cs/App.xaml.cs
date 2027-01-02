using System;
using System.IO;
using System.Threading;
using System.Windows;
using KfvrLauncher.Core;

namespace KfvrLauncher
{
    public partial class App : Application
    {
        private Mutex _instanceMutex;
        public static Kf1ThemeAssets ThemeAssets { get; private set; }

        public static void ReloadKf1Theme(KfvrLayout layout, string gameDir, bool silent = false)
        {
            var loaded = Kf1ThemeAssets.LoadForGame(layout, gameDir);
            if (silent) loaded.SfxEnabled = false;
            ThemeAssets = loaded;
            if (Current != null)
                loaded.ApplyToResources(Current.Resources);
        }

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);

            string rootDir = null;
            string justUpdated = null;
            string previewPath = null;
            string buildAssetsGame = null;
            bool smokeTest = false;
            bool buildAssets = false;
            int initialTab = 0;

            for (int i = 0; i < e.Args.Length; i++)
            {
                string a = e.Args[i];
                if (a.Equals("--root", StringComparison.OrdinalIgnoreCase) && i + 1 < e.Args.Length)
                    rootDir = e.Args[++i];
                else if (a.Equals("--just-updated", StringComparison.OrdinalIgnoreCase) && i + 1 < e.Args.Length)
                    justUpdated = e.Args[++i];
                else if (a.Equals("--preview", StringComparison.OrdinalIgnoreCase) && i + 1 < e.Args.Length)
                    previewPath = e.Args[++i];
                else if (a.Equals("--tab", StringComparison.OrdinalIgnoreCase) && i + 1 < e.Args.Length && int.TryParse(e.Args[++i], out int parsedTab))
                    initialTab = Math.Max(0, Math.Min(2, parsedTab));
                else if (a.Equals("--smoke-test", StringComparison.OrdinalIgnoreCase))
                    smokeTest = true;
                else if (a.Equals("--build-assets", StringComparison.OrdinalIgnoreCase))
                    buildAssets = true;
                else if (a.Equals("--game", StringComparison.OrdinalIgnoreCase) && i + 1 < e.Args.Length)
                    buildAssetsGame = e.Args[++i];
            }

            var layout = new KfvrLayout(rootDir);
            layout.EnsureDirs();

            if (buildAssets)
            {
                try
                {
                    var settings = KfvrSettings.Load(layout);
                    string gdir = !string.IsNullOrWhiteSpace(buildAssetsGame) ? buildAssetsGame : settings.game_dir;
                    string hDst = LocalHandsBuilder.BuildAndInstall(layout, gdir);
                    string wDst = LocalWeaponsBuilder.BuildAndInstall(layout, gdir);
                    File.WriteAllText(Path.Combine(layout.LogDir, "build-assets-cli.log"),
                        $"OK\r\nHands={hDst}\r\nWeapons={wDst}\r\n");
                    Shutdown(0);
                }
                catch (Exception ex)
                {
                    try { File.WriteAllText(Path.Combine(layout.LogDir, "build-assets-cli.log"), "ERROR\r\n" + ex); } catch { }
                    Shutdown(1);
                }
                return;
            }

            if (!smokeTest)
            {
                bool created;
                _instanceMutex = new Mutex(true, @"Local\KFVR.DesktopLauncher", out created);
                if (!created)
                {
                    MessageBox.Show("The Killing Floor VR launcher is already open.", "Killing Floor VR",
                        MessageBoxButton.OK, MessageBoxImage.Information);
                    Shutdown(0);
                    return;
                }
            }

            var main = new MainWindow(layout, smokeTest, previewPath, justUpdated, initialTab);
            MainWindow = main;
            main.Show();
        }

        protected override void OnExit(ExitEventArgs e)
        {
            if (_instanceMutex != null)
            {
                try { _instanceMutex.ReleaseMutex(); } catch { }
                _instanceMutex.Dispose();
                _instanceMutex = null;
            }
            base.OnExit(e);
        }
    }
}
