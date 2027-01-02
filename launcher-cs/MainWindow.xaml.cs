using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using KfvrLauncher.Core;

namespace KfvrLauncher
{
    public partial class MainWindow : Window
    {
        private readonly KfvrLayout _layout;
        private readonly KfvrSettings _settings;
        private readonly bool _smokeTest;
        private readonly string _previewPath;
        private readonly string _justUpdated;
        private readonly int _initialTab;

        private bool _suppressSync = true;
        private bool _busy;
        private List<string> _installedMaps = new List<string>();
        private string _updateUrl = "";
        private string _updateTag = "";
        private string _updateDownloadUrl = "";

        private DispatcherTimer _backdropTimer;
        private int _backdropIndex;
        private bool _backdropUseB;

        private static readonly (string Id, string Label)[] Modes =
        {
            ("menu",    "West London Church Hub Menu (Default)"),
            ("direct",  "Direct Solo Match"),
            ("listen",  "Host Co-op Server (Listen)"),
            ("join",    "Join Friend (Co-op)"),
            ("sandbox", "Sandbox (God Mode, No Zeds)"),
        };

        private static readonly (int Val, string Label)[] Diffs =
        {
            (1, "Beginner"),
            (2, "Normal"),
            (4, "Hard"),
            (5, "Suicidal"),
            (7, "Hell on Earth"),
        };

        private static readonly int[] SnapAngles = { 15, 30, 45, 60 };
        private static readonly (string Id, string Label)[] Runtimes =
        {
            ("Auto",    "Auto (VDXR -> SteamVR -> Oculus)"),
            ("SteamVR", "Force SteamVR / Steam Link"),
            ("Oculus",  "Force Meta Quest Link (Oculus)"),
        };
        private static readonly (int Val, string Label)[] Scales =
        {
            (100, "100% (Native / Auto-fit)"),
            (90,  "90%"),
            (85,  "85% (Balanced)"),
            (75,  "75% (High FPS)"),
            (60,  "60% (Performance)"),
            (50,  "50% (Max FPS)"),
        };
        private static readonly (int Val, string Label)[] CasOpts =
        {
            (0,   "Off (0%)"),
            (35,  "Subtle (35%)"),
            (50,  "Default (50%)"),
            (75,  "Crisp (75%)"),
            (100, "Max (100%)"),
        };

        public MainWindow(KfvrLayout layout, bool smokeTest, string previewPath, string justUpdated, int initialTab = 0)
        {
            _layout = layout;
            _smokeTest = smokeTest;
            _previewPath = previewPath;
            _justUpdated = justUpdated;
            _initialTab = initialTab;
            _settings = KfvrSettings.Load(layout);

            // Load authentic stock Killing Floor 1 UI art (.utx) & menu SFX (.uax) from the user's install BEFORE building visual tree.
            App.ReloadKf1Theme(_layout, _settings.game_dir, silent: smokeTest);

            InitializeComponent();

            PopulateDropdowns();
            LoadSettingsToUi();
            ApplyBackdropArtwork();
            WireKf1MenuAudio();

            if (_initialTab > 0 && _initialTab < MainTabs.Items.Count)
                MainTabs.SelectedIndex = _initialTab;

            string modeLabel = _layout.IsRelease ? "Native C# Launcher" : "Dev Checkout";
            BuildLabel.Text = $"{modeLabel}  •  {_layout.Version}  •  OpenXR + AMD CAS  •  Zero Python  •  Special thanks: Euphoria";
            ProfileHint.Text = $"Profile: {_layout.ProfileDir}";

            Loaded += MainWindow_Loaded;
            Closed += (_, __) => _backdropTimer?.Stop();
        }

        private void ApplyBackdropArtwork()
        {
            var theme = App.ThemeAssets;
            if (theme != null && theme.LoadedFromGame)
            {
                ThemeStatusText.Text = "STOCK KF1 ART ACTIVE";
                if (theme.MenuBackdrops.Count > 0)
                {
                    _backdropIndex = 0;
                    _backdropUseB = false;
                    BackdropImgA.Source = theme.MenuBackdrops[0];
                    BackdropImgA.Opacity = 0.56;
                    BackdropImgB.Opacity = 0.0;

                    if (!_smokeTest && theme.MenuBackdrops.Count > 1 && _backdropTimer == null)
                    {
                        _backdropTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(14) };
                        _backdropTimer.Tick += (_, __) => AdvanceBackdropSlideshow();
                        _backdropTimer.Start();
                    }
                }
            }
            else
            {
                ThemeStatusText.Text = "SELECT KF1 FOR ART";
                BackdropImgA.Source = null;
                BackdropImgB.Source = null;
            }
        }

        private void AdvanceBackdropSlideshow()
        {
            var theme = App.ThemeAssets;
            if (theme == null || theme.MenuBackdrops.Count < 2) return;
            _backdropIndex = (_backdropIndex + 1) % theme.MenuBackdrops.Count;
            var nextImg = theme.MenuBackdrops[_backdropIndex];

            var fadeIn = new DoubleAnimation(0.0, 0.56, TimeSpan.FromSeconds(2.2));
            var fadeOut = new DoubleAnimation(0.56, 0.0, TimeSpan.FromSeconds(2.2));
            if (_backdropUseB)
            {
                BackdropImgA.Source = nextImg;
                BackdropImgA.BeginAnimation(OpacityProperty, fadeIn);
                BackdropImgB.BeginAnimation(OpacityProperty, fadeOut);
            }
            else
            {
                BackdropImgB.Source = nextImg;
                BackdropImgB.BeginAnimation(OpacityProperty, fadeIn);
                BackdropImgA.BeginAnimation(OpacityProperty, fadeOut);
            }
            _backdropUseB = !_backdropUseB;
        }

        private void WireKf1MenuAudio()
        {
            if (_smokeTest) return;
            AddHandler(ButtonBase.ClickEvent, new RoutedEventHandler((s, ev) =>
            {
                if (ev.OriginalSource is Button || ev.OriginalSource is CheckBox)
                    App.ThemeAssets?.PlayClick();
            }));
            AddHandler(UIElement.MouseEnterEvent, new MouseEventHandler((s, ev) =>
            {
                if (ev.OriginalSource is Button || ev.OriginalSource is TabItem)
                    App.ThemeAssets?.PlayHover();
            }), handledEventsToo: true);
        }

        private void SfxToggleBtn_Click(object sender, RoutedEventArgs e)
        {
            var theme = App.ThemeAssets;
            if (theme == null) return;
            theme.SfxEnabled = !theme.SfxEnabled;
            SfxToggleBtn.Content = theme.SfxEnabled ? "SFX: ON" : "SFX: OFF";
            if (theme.SfxEnabled) theme.PlayClick();
        }

        private void MainTabs_SelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            if (!_suppressSync && e.Source == MainTabs)
                App.ThemeAssets?.PlayOpen();
        }

        private void MinBtn_Click(object sender, RoutedEventArgs e) => WindowState = WindowState.Minimized;
        private void CloseBtn_Click(object sender, RoutedEventArgs e) => Close();

        private void PopulateDropdowns()
        {
            foreach (var m in Modes) ModeBox.Items.Add(m.Label);
            foreach (var d in Diffs) DiffBox.Items.Add(d.Label);
            HandBox.Items.Add("Right-Handed");
            HandBox.Items.Add("Left-Handed");
            foreach (int a in SnapAngles) SnapBox.Items.Add($"{a} degrees");
            VignetteBox.Items.Add("Off");
            VignetteBox.Items.Add("Low");
            VignetteBox.Items.Add("High");
            foreach (var r in Runtimes) RuntimeBox.Items.Add(r.Label);
            foreach (var s in Scales) ScaleBox.Items.Add(s.Label);
            foreach (var c in CasOpts) CasBox.Items.Add(c.Label);
        }

        private void RefreshMapDropdown()
        {
            _installedMaps = SteamLocator.GetInstalledMaps(_settings.game_dir);
            MapBox.Items.Clear();
            int customCount = 0;
            foreach (string mp in _installedMaps)
            {
                if (SteamLocator.IsCustomMap(mp))
                {
                    customCount++;
                    MapBox.Items.Add(SteamLocator.IsObjectiveMap(mp) ? $"[Custom Objective] {mp}" : $"[Custom] {mp}");
                }
                else if (SteamLocator.IsObjectiveMap(mp))
                {
                    MapBox.Items.Add($"[Objective] {mp}");
                }
                else
                {
                    MapBox.Items.Add(mp);
                }
            }
            int idx = _installedMaps.FindIndex(m => m.Equals(_settings.map, StringComparison.OrdinalIgnoreCase));
            MapBox.SelectedIndex = idx >= 0 ? idx : 0;
            MapLabel.Text = customCount > 0
                ? $"MAP ({_installedMaps.Count} INSTALLED — {customCount} CUSTOM)"
                : $"MAP ({_installedMaps.Count} INSTALLED — DROP CUSTOM .ROM IN MAPS\\)";
        }

        private void RefreshAssetsStatus()
        {
            var st = SteamLocator.GetLocalAssetsStatus(_settings.game_dir);
            string hLbl = st.HandsInstalled ? (st.HandsHasRev0245 ? "KF1 Hands (56 skins, v0.2.45)" : "KF1 Hands (upgrade ready)") : "Standalone Gloves";
            string wLbl = st.WeaponsInstalled ? (st.WeaponsHasRev0238 ? "360° Solid Guns" : "360° Guns (upgrade ready)") : "Stock Guns";
            HandsStatusText.Text = $"Local assets (pure C#): {hLbl}  |  {wLbl}";
        }

        private void RefreshDynamicState()
        {
            string selMode = Modes[Math.Max(0, ModeBox.SelectedIndex)].Id;
            MapBox.IsEnabled = (selMode != "menu" && selMode != "join");
            DiffBox.IsEnabled = (selMode != "join");
            HostRow.Visibility = selMode == "listen" ? Visibility.Visible : Visibility.Collapsed;
            JoinRow.Visibility = selMode == "join" ? Visibility.Visible : Visibility.Collapsed;

            bool smooth = SmoothTurn.IsChecked == true;
            SnapBox.IsEnabled = !smooth;
            SnapLabel.Text = smooth ? "SNAP TURN ANGLE (OVERRIDDEN BY SMOOTH TURN)" : "SNAP TURN ANGLE";

            if (DesktopModeChk.IsChecked == true)
                LaunchBtnLabel.Text = "LAUNCH KILLING FLOOR (DESKTOP COMPANION)";
            else if (!string.IsNullOrWhiteSpace(_settings.last_played_summary))
                LaunchBtnLabel.Text = $"LAUNCH VR  —  {_settings.last_played_summary.ToUpperInvariant()}";
            else
                LaunchBtnLabel.Text = "LAUNCH KILLING FLOOR IN VR";
        }

        private void LoadSettingsToUi()
        {
            _suppressSync = true;
            try
            {
                GameDirText.Text = !string.IsNullOrWhiteSpace(_settings.game_dir) ? _settings.game_dir : "(Not found — click CHOOSE FOLDER...)";
                RefreshMapDropdown();
                RefreshAssetsStatus();

                int modeIdx = Array.FindIndex(Modes, m => m.Id == _settings.start_mode);
                ModeBox.SelectedIndex = modeIdx >= 0 ? modeIdx : 0;

                int diffIdx = Array.FindIndex(Diffs, d => d.Val == _settings.difficulty);
                DiffBox.SelectedIndex = diffIdx >= 0 ? diffIdx : 1;

                HostPasswordBox.Text = _settings.host_password ?? "";
                HostPortBox.Text = _settings.host_port.ToString();
                JoinTargetBox.Text = _settings.join_target ?? "";

                HandBox.SelectedIndex = _settings.left_handed ? 1 : 0;
                int snIdx = Array.IndexOf(SnapAngles, _settings.snap_degrees);
                SnapBox.SelectedIndex = snIdx >= 0 ? snIdx : 1;
                VignetteBox.SelectedIndex = Math.Max(0, Math.Min(2, _settings.vignette_level));

                int rtIdx = Array.FindIndex(Runtimes, r => r.Id == _settings.runtime);
                RuntimeBox.SelectedIndex = rtIdx >= 0 ? rtIdx : 0;

                int scIdx = Array.FindIndex(Scales, s => s.Val == _settings.scale);
                ScaleBox.SelectedIndex = scIdx >= 0 ? scIdx : 0;

                int caIdx = Array.FindIndex(CasOpts, c => c.Val == _settings.cas_sharpness);
                CasBox.SelectedIndex = caIdx >= 0 ? caIdx : 2;

                DesktopModeChk.IsChecked    = _settings.desktop_mode;
                PhysReloads.IsChecked       = _settings.physical_reloads;
                SmoothTurn.IsChecked        = _settings.smooth_turn;
                SeatedMode.IsChecked        = _settings.seated_mode;
                HeadMove.IsChecked          = _settings.head_move;
                HideBileBlood.IsChecked     = _settings.hide_bile_blood;
                FullBodyIk.IsChecked        = _settings.full_body_ik;
                HoloSights.IsChecked        = _settings.holo_sights;
                VisorHud.IsChecked          = _settings.visor_hud;
                SingleRoundReload.IsChecked = _settings.single_round_reload;
                DualAutoReload.IsChecked    = _settings.dual_auto_reload;
                ScopeSmoothing.IsChecked    = _settings.scope_smoothing;
                WheelSlowMo.IsChecked       = _settings.wheel_slow_mo;
                CpuFallback.IsChecked       = _settings.cpu_fallback;
                NoMirror.IsChecked          = _settings.no_mirror;
                AutoUpdateChk.IsChecked     = _settings.auto_update_check;
                AutoInstallChk.IsChecked    = _settings.auto_install_updates;
                Prerelease.IsChecked        = _settings.prerelease;
                RefreshDynamicState();
            }
            finally { _suppressSync = false; }
        }

        private void SyncUiToSettings()
        {
            if (_suppressSync) return;
            _settings.start_mode = Modes[Math.Max(0, ModeBox.SelectedIndex)].Id;
            if (_installedMaps.Count > 0 && MapBox.SelectedIndex >= 0 && MapBox.SelectedIndex < _installedMaps.Count)
                _settings.map = _installedMaps[MapBox.SelectedIndex];
            _settings.difficulty    = Diffs[Math.Max(0, DiffBox.SelectedIndex)].Val;
            _settings.host_password = HostPasswordBox.Text.Trim();
            if (int.TryParse(HostPortBox.Text.Trim(), out int port))
                _settings.host_port = Math.Max(1024, Math.Min(65535, port));
            _settings.join_target   = JoinTargetBox.Text.Trim();

            _settings.desktop_mode         = DesktopModeChk.IsChecked == true;
            _settings.physical_reloads     = PhysReloads.IsChecked == true;
            _settings.left_handed          = HandBox.SelectedIndex == 1;
            _settings.snap_degrees         = SnapAngles[Math.Max(0, SnapBox.SelectedIndex)];
            _settings.vignette_level       = Math.Max(0, Math.Min(2, VignetteBox.SelectedIndex));
            _settings.smooth_turn          = SmoothTurn.IsChecked == true;
            _settings.seated_mode          = SeatedMode.IsChecked == true;
            _settings.head_move            = HeadMove.IsChecked == true;
            _settings.hide_bile_blood      = HideBileBlood.IsChecked == true;
            _settings.full_body_ik         = FullBodyIk.IsChecked == true;
            _settings.holo_sights          = HoloSights.IsChecked == true;
            _settings.visor_hud            = VisorHud.IsChecked == true;
            _settings.single_round_reload  = SingleRoundReload.IsChecked == true;
            _settings.dual_auto_reload     = DualAutoReload.IsChecked == true;
            _settings.scope_smoothing      = ScopeSmoothing.IsChecked == true;
            _settings.wheel_slow_mo        = WheelSlowMo.IsChecked == true;
            _settings.runtime              = Runtimes[Math.Max(0, RuntimeBox.SelectedIndex)].Id;
            _settings.scale                = Scales[Math.Max(0, ScaleBox.SelectedIndex)].Val;
            _settings.cas_sharpness        = CasOpts[Math.Max(0, CasBox.SelectedIndex)].Val;
            _settings.cpu_fallback         = CpuFallback.IsChecked == true;
            _settings.no_mirror            = NoMirror.IsChecked == true;
            _settings.auto_update_check    = AutoUpdateChk.IsChecked == true;
            _settings.auto_install_updates = AutoInstallChk.IsChecked == true;
            _settings.prerelease           = Prerelease.IsChecked == true;

            RefreshDynamicState();
            _settings.Save(_layout);
            if (!string.IsNullOrWhiteSpace(_settings.game_dir) && File.Exists(Path.Combine(_settings.game_dir, @"System\KillingFloor.ini")))
            {
                try { _settings.PrepareProfile(_layout); } catch { }
            }
        }

        private void UiSettingChanged(object sender, RoutedEventArgs e) => SyncUiToSettings();
        private void UiTextChanged(object sender, TextChangedEventArgs e) => SyncUiToSettings();

        private void SetBusy(bool busy, string status = null)
        {
            _busy = busy;
            Progress.IsIndeterminate = busy;
            LaunchBtn.IsEnabled = !busy;
            ValidateBtn.IsEnabled = !busy;
            RepairBtn.IsEnabled = !busy;
            DiagnosticsBtn.IsEnabled = !busy;
            BuildHandsBtn.IsEnabled = !busy;
            UpdateCheckBtn.IsEnabled = !busy;
            UninstallBtn.IsEnabled = !busy;
            BrowseGame.IsEnabled = !busy;
            if (status != null) StatusText.Text = status;
        }

        private async void MainWindow_Loaded(object sender, RoutedEventArgs e)
        {
            if (_smokeTest)
            {
                await Dispatcher.InvokeAsync(() =>
                {
                    UpdateLayout();
                    if (!string.IsNullOrWhiteSpace(_previewPath))
                    {
                        var rtb = new RenderTargetBitmap((int)ActualWidth, (int)ActualHeight, 96, 96, PixelFormats.Pbgra32);
                        rtb.Render(this);
                        var enc = new PngBitmapEncoder();
                        enc.Frames.Add(BitmapFrame.Create(rtb));
                        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(_previewPath)));
                        using (var fs = File.Create(_previewPath)) enc.Save(fs);
                    }
                    Close();
                }, DispatcherPriority.ApplicationIdle);
                return;
            }

            if (!string.IsNullOrWhiteSpace(_justUpdated))
            {
                UpdateBannerText.Text = $"Updated in place to {_justUpdated}! Your settings & persistent profile were preserved.";
                InstallUpdateBtn.Visibility = Visibility.Collapsed;
                OpenUpdateBtn.Visibility = Visibility.Collapsed;
                UpdateBanner.Visibility = Visibility.Visible;
            }

            if (!_settings.setup_completed)
            {
                var wiz = new SetupWizardWindow(_settings) { Owner = this };
                wiz.ShowDialog();
                _settings.Save(_layout);
                LoadSettingsToUi();
            }

            if (_settings.auto_update_check && string.IsNullOrWhiteSpace(_justUpdated))
            {
                _ = CheckUpdatesBackgroundAsync();
            }
        }

        private async Task CheckUpdatesBackgroundAsync()
        {
            try
            {
                var res = await Task.Run(() => UpdateManager.CheckUpdates(_settings.prerelease, 6000));
                if (res.UpdateAvailable)
                {
                    _updateUrl = res.Url;
                    _updateTag = res.LatestTag;
                    _updateDownloadUrl = res.DownloadUrl;
                    UpdateBannerText.Text = res.Message;
                    InstallUpdateBtn.Visibility = (UpdateManager.CanSelfUpdate(_layout) && !string.IsNullOrEmpty(_updateDownloadUrl))
                        ? Visibility.Visible : Visibility.Collapsed;
                    OpenUpdateBtn.Visibility = Visibility.Visible;
                    UpdateBanner.Visibility = Visibility.Visible;
                }
            }
            catch { }
        }

        private void BrowseGame_Click(object sender, RoutedEventArgs e)
        {
            using (var dlg = new System.Windows.Forms.FolderBrowserDialog())
            {
                dlg.Description = "Select your Steam Killing Floor 1 folder (contains System\\KillingFloor.exe)";
                if (!string.IsNullOrWhiteSpace(_settings.game_dir) && Directory.Exists(_settings.game_dir))
                    dlg.SelectedPath = _settings.game_dir;
                if (dlg.ShowDialog() == System.Windows.Forms.DialogResult.OK)
                {
                    _settings.game_dir = dlg.SelectedPath;
                    _settings.Save(_layout);
                    App.ReloadKf1Theme(_layout, _settings.game_dir, silent: _smokeTest);
                    ApplyBackdropArtwork();
                    LoadSettingsToUi();
                    StatusText.Text = $"Selected Killing Floor folder: {_settings.game_dir}";
                }
            }
        }

        private async void LaunchBtn_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            SyncUiToSettings();
            SetBusy(true, "Preparing Killing Floor 1 VR session...");
            try
            {
                await Task.Run(() => SessionRunner.Launch(_layout, _settings, msg => Dispatcher.Invoke(() => StatusText.Text = msg)));
                LoadSettingsToUi();
                StatusText.Text = "Killing Floor VR session closed cleanly.";
            }
            catch (Exception ex)
            {
                StatusText.Text = "Launch failed:\r\n" + ex.Message;
            }
            finally { SetBusy(false); }
        }

        private async void ValidateBtn_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            SyncUiToSettings();
            SetBusy(true, "Running setup & OpenXR headset check...");
            try
            {
                var res = await Task.Run(() => SessionRunner.RunSetupCheck(_layout, _settings));
                StatusText.Text = res.Summary;
                RefreshMapDropdown();
                RefreshAssetsStatus();
            }
            catch (Exception ex) { StatusText.Text = "Setup check failed:\r\n" + ex.Message; }
            finally { SetBusy(false); }
        }

        private async void StopBtn_Click(object sender, RoutedEventArgs e)
        {
            int n = await Task.Run(SessionRunner.StopSession);
            StatusText.Text = n > 0 ? $"Stopped {n} running KFVR / KillingFloor process(es)." : "No active Killing Floor VR session was running.";
        }

        private async void RepairBtn_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            SyncUiToSettings();
            SetBusy(true, "Running post-crash cleanup and verification...");
            try
            {
                string rep = await Task.Run(() => SessionRunner.RepairAfterCrash(_layout, _settings));
                StatusText.Text = rep;
            }
            catch (Exception ex) { StatusText.Text = "Repair failed:\r\n" + ex.Message; }
            finally { SetBusy(false); }
        }

        private async void DiagnosticsBtn_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            SyncUiToSettings();
            SetBusy(true, "Collecting anonymized logs and OpenXR diagnostics ZIP...");
            try
            {
                string zip = await Task.Run(() => DiagnosticsCollector.SaveDiagnosticsZip(_layout, _settings));
                StatusText.Text = $"Saved anonymized bug-report ZIP to Desktop:\r\n{zip}\r\nPersonal paths, usernames, IPs, and passwords were redacted.";
            }
            catch (Exception ex) { StatusText.Text = "Diagnostics failed:\r\n" + ex.Message; }
            finally { SetBusy(false); }
        }

        private void LogsBtn_Click(object sender, RoutedEventArgs e)
        {
            _layout.EnsureDirs();
            try { Process.Start(new ProcessStartInfo("explorer.exe", _layout.LogDir) { UseShellExecute = true }); } catch { }
        }

        private async void BuildHandsBtn_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            SyncUiToSettings();
            var dlg = new BuildAssetsWindow(_settings.game_dir) { Owner = this };
            if (dlg.ShowDialog() != true || !dlg.ShouldBuild) return;

            SetBusy(true, "Building authentic KF1 hands (all 56 character skins, 1.18x hands / 1.00x forearms) & 360° solid weapons in pure C#...");
            var logLines = new List<string>();
            void AppendLog(string line)
            {
                lock (logLines) logLines.Add(line);
                Dispatcher.Invoke(() => StatusText.Text = string.Join("\r\n", logLines));
            }

            try
            {
                string hDst = await Task.Run(() => LocalHandsBuilder.BuildAndInstall(_layout, _settings.game_dir, AppendLog));
                string wDst = await Task.Run(() => LocalWeaponsBuilder.BuildAndInstall(_layout, _settings.game_dir, AppendLog));
                RefreshAssetsStatus();
                StatusText.Text = $"Built and installed local KF1 VR assets (zero Python used!):\r\n- Hands:   {hDst} (1.18x hands / 1.00x forearms, all 56 skins)\r\n- Weapons: {wDst} (9 solid 360° repaired viewmodels)\r\nYour next VR session will automatically load both!";
            }
            catch (Exception ex)
            {
                StatusText.Text = "Local asset build failed:\r\n" + ex.Message;
            }
            finally { SetBusy(false); }
        }

        private async void UpdateCheckBtn_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            SyncUiToSettings();
            SetBusy(true, "Checking GitHub releases for updates...");
            try
            {
                var upd = await Task.Run(() => UpdateManager.CheckUpdates(_settings.prerelease, 12000));
                StatusText.Text = upd.Message + (upd.UpdateAvailable ? $"\r\n{upd.Url}\r\n{upd.Summary}" : "");
                if (upd.UpdateAvailable)
                {
                    _updateUrl = upd.Url;
                    _updateTag = upd.LatestTag;
                    _updateDownloadUrl = upd.DownloadUrl;
                    UpdateBannerText.Text = upd.Message;
                    InstallUpdateBtn.Visibility = (UpdateManager.CanSelfUpdate(_layout) && !string.IsNullOrEmpty(_updateDownloadUrl))
                        ? Visibility.Visible : Visibility.Collapsed;
                    OpenUpdateBtn.Visibility = Visibility.Visible;
                    UpdateBanner.Visibility = Visibility.Visible;
                }
            }
            catch (Exception ex) { StatusText.Text = "Update check failed:\r\n" + ex.Message; }
            finally { SetBusy(false); }
        }

        private async void InstallUpdateBtn_Click(object sender, RoutedEventArgs e)
        {
            if (_busy || string.IsNullOrEmpty(_updateDownloadUrl)) return;
            SetBusy(true, $"Downloading and staging {_updateTag} in place...");
            try
            {
                await Task.Run(() => UpdateManager.DownloadAndLaunchInPlaceUpdater(_layout, _settings, _updateDownloadUrl, _updateTag));
                Close();
            }
            catch (Exception ex)
            {
                SetBusy(false, "In-place update failed:\r\n" + ex.Message);
            }
        }

        private void OpenUpdateBtn_Click(object sender, RoutedEventArgs e)
        {
            if (!string.IsNullOrEmpty(_updateUrl))
                try { Process.Start(new ProcessStartInfo(_updateUrl) { UseShellExecute = true }); } catch { }
        }

        private void DismissUpdateBtn_Click(object sender, RoutedEventArgs e) => UpdateBanner.Visibility = Visibility.Collapsed;

        private void WizardBtn_Click(object sender, RoutedEventArgs e)
        {
            var wiz = new SetupWizardWindow(_settings) { Owner = this };
            if (wiz.ShowDialog() == true)
            {
                _settings.Save(_layout);
                LoadSettingsToUi();
                StatusText.Text = "Updated VR comfort & graphics defaults from Setup Wizard.";
            }
        }

        private void ShortcutBtn_Click(object sender, RoutedEventArgs e)
        {
            try
            {
                string lnk = SessionRunner.CreateDesktopShortcut(_layout);
                StatusText.Text = $"Created Desktop shortcut with custom KFVR horror icon:\r\n{lnk}";
            }
            catch (Exception ex) { StatusText.Text = "Shortcut creation failed:\r\n" + ex.Message; }
        }

        private async void UninstallBtn_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            if (MessageBox.Show("Remove staged KFVR packages (KFVRGameplay.u, KFVRNetCrossplay.u, KFVRLocalHands.u, KFVRLocalWeapons.u) from Killing Floor? Stock game files will remain untouched.",
                "Uninstall Killing Floor VR Mod", MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
                return;
            SetBusy(true, "Removing staged KFVR packages...");
            try
            {
                var removed = await Task.Run(() =>
                {
                    SessionRunner.StopSession();
                    return SessionRunner.UninstallMod(_settings.game_dir);
                });
                RefreshAssetsStatus();
                StatusText.Text = removed.Count > 0
                    ? "Removed: " + string.Join(", ", removed) + ". Stock Killing Floor files were untouched."
                    : "No KFVR packages were found in your Killing Floor install (already clean).";
            }
            finally { SetBusy(false); }
        }

        private void CopyJoinCodeBtn_Click(object sender, RoutedEventArgs e)
        {
            SyncUiToSettings();
            string code = SessionRunner.NewJoinCode(null, _settings.host_port, _settings.map, _settings.host_password, _layout.Version);
            Clipboard.SetText(code);
            StatusText.Text = $"Copied co-op join code to clipboard:\r\n{code}";
        }

        private void PasteJoinBtn_Click(object sender, RoutedEventArgs e)
        {
            if (Clipboard.ContainsText()) JoinTargetBox.Text = Clipboard.GetText().Trim();
        }
    }
}
