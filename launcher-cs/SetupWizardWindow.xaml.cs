using System.Windows;
using KfvrLauncher.Core;

namespace KfvrLauncher
{
    public partial class SetupWizardWindow : Window
    {
        private readonly KfvrSettings _settings;

        public SetupWizardWindow(KfvrSettings settings)
        {
            InitializeComponent();
            _settings = settings;

            WizHand.Items.Add("Right-Handed (Recommended)");
            WizHand.Items.Add("Left-Handed");
            WizHand.SelectedIndex = settings.left_handed ? 1 : 0;

            WizPosture.Items.Add("Standing (Physical crouch)");
            WizPosture.Items.Add("Seated (+35 cm eye offset)");
            WizPosture.SelectedIndex = settings.seated_mode ? 1 : 0;

            WizTurn.Items.Add("Snap Turn 30° (Recommended for comfort)");
            WizTurn.Items.Add("Smooth Turn");
            WizTurn.SelectedIndex = settings.smooth_turn ? 1 : 0;

            WizReload.Items.Add("Physical VR Reloads (Recommended — grab mags & rack slides)");
            WizReload.Items.Add("Button Reloads (Press B to reload)");
            WizReload.SelectedIndex = settings.physical_reloads ? 0 : 1;

            WizGfx.Items.Add("Quality — 100% Scale + AMD CAS 50% (Recommended)");
            WizGfx.Items.Add("Balanced — 85% Scale + AMD CAS 65%");
            WizGfx.Items.Add("High FPS — 75% Scale + AMD CAS 75%");
            WizGfx.SelectedIndex = settings.scale <= 75 ? 2 : settings.scale <= 85 ? 1 : 0;
        }

        private void WizSave_Click(object sender, RoutedEventArgs e)
        {
            _settings.left_handed      = WizHand.SelectedIndex == 1;
            _settings.seated_mode      = WizPosture.SelectedIndex == 1;
            _settings.smooth_turn      = WizTurn.SelectedIndex == 1;
            _settings.physical_reloads = WizReload.SelectedIndex == 0;
            if (WizGfx.SelectedIndex == 2)      { _settings.scale = 75;  _settings.cas_sharpness = 75; }
            else if (WizGfx.SelectedIndex == 1) { _settings.scale = 85;  _settings.cas_sharpness = 65; }
            else                                { _settings.scale = 100; _settings.cas_sharpness = 50; }
            _settings.setup_completed = true;
            DialogResult = true;
            Close();
        }

        private void WizSkip_Click(object sender, RoutedEventArgs e)
        {
            _settings.setup_completed = true;
            DialogResult = false;
            Close();
        }
    }
}
