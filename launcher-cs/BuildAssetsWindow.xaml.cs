using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Media;
using KfvrLauncher.Core;

namespace KfvrLauncher
{
    public partial class BuildAssetsWindow : Window
    {
        private readonly string _gameDir;
        public bool ShouldBuild { get; private set; }

        public BuildAssetsWindow(string gameDir)
        {
            InitializeComponent();
            _gameDir = gameDir ?? "";
            RefreshStatus();
        }

        private void RefreshStatus()
        {
            bool gameOk = !string.IsNullOrWhiteSpace(_gameDir) && File.Exists(Path.Combine(_gameDir, @"System\KillingFloor.exe"));
            var status = SteamLocator.GetLocalAssetsStatus(_gameDir);

            GameStatus.Text = gameOk
                ? $"[OK] Killing Floor 1 found: {_gameDir}"
                : "[MISSING] Select a valid Killing Floor 1 install folder first.";
            GameStatus.Foreground = new SolidColorBrush(gameOk ? Color.FromRgb(118, 224, 140) : Color.FromRgb(240, 120, 120));

            SdkStatus.Text = status.SdkPresent
                ? $"[OK] Killing Floor SDK (ucc.exe) found: {status.SdkPath}"
                : "[MISSING] Free 'Killing Floor SDK' tool not installed yet in Steam (App ID 1260).";
            SdkStatus.Foreground = new SolidColorBrush(status.SdkPresent ? Color.FromRgb(118, 224, 140) : Color.FromRgb(240, 190, 96));

            InstallSdkBtn.Visibility = status.SdkPresent ? Visibility.Collapsed : Visibility.Visible;
            CurrentStatus.Text = $"Hands:   {status.HandsLabel}\r\nWeapons: {status.WeaponsLabel}";
            BuildBtn.IsEnabled = gameOk && status.SdkPresent;
        }

        private void InstallSdkBtn_Click(object sender, RoutedEventArgs e)
        {
            try { Process.Start(new ProcessStartInfo("steam://install/1260") { UseShellExecute = true }); } catch { }
        }

        private void RefreshBtn_Click(object sender, RoutedEventArgs e) => RefreshStatus();

        private void BuildBtn_Click(object sender, RoutedEventArgs e)
        {
            ShouldBuild = true;
            DialogResult = true;
            Close();
        }

        private void Cancel_Click(object sender, RoutedEventArgs e)
        {
            ShouldBuild = false;
            DialogResult = false;
            Close();
        }
    }
}
