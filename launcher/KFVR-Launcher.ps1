[CmdletBinding()]
param(
    [string]$RootDir = '',
    [switch]$SmokeTest,
    [string]$PreviewPath = '',
    [ValidateSet('','Validate','Stop','Repair','Diagnostics')][string]$SmokeAction = '',
    [string]$JustUpdated = ''
)
$ErrorActionPreference = 'Stop'

# Hand off directly to the native C# KFVR-Launcher.exe (zero CMD prompt, zero Python, custom horror KFVR icon!)
# Kept as a tiny compatibility shim so pre-v0.2.45 auto-updaters seamlessly launch the new C# launcher.
if (!$SmokeTest) {
    $rootGuess = if ($RootDir) { $RootDir } else { Split-Path -Parent $PSScriptRoot }
    foreach ($candExe in @(
        (Join-Path $rootGuess 'KFVR-Launcher.exe'),
        (Join-Path $rootGuess 'build\launcher\KFVR-Launcher.exe')
    )) {
        if (Test-Path -LiteralPath $candExe) {
            $csArgs = @()
            if ($RootDir)     { $csArgs += @('--root', $RootDir) }
            if ($JustUpdated) { $csArgs += @('--just-updated', $JustUpdated) }
            if ($csArgs.Count -gt 0) {
                Start-Process -FilePath $candExe -ArgumentList $csArgs -WorkingDirectory $rootGuess | Out-Null
            } else {
                Start-Process -FilePath $candExe -WorkingDirectory $rootGuess | Out-Null
            }
            return
        }
    }
}

if ([Threading.Thread]::CurrentThread.ApartmentState -ne [Threading.ApartmentState]::STA) {
    $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $reArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', $PSCommandPath)
    if ($RootDir)     { $reArgs += @('-RootDir', $RootDir) }
    if ($SmokeTest)   { $reArgs += '-SmokeTest' }
    if ($PreviewPath) { $reArgs += @('-PreviewPath', $PreviewPath) }
    if ($SmokeAction) { $reArgs += @('-SmokeAction', $SmokeAction) }
    if ($JustUpdated) { $reArgs += @('-JustUpdated', $JustUpdated) }
    $p = Start-Process -FilePath $psExe -ArgumentList $reArgs -PassThru -Wait
    exit $p.ExitCode
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
. (Join-Path $PSScriptRoot 'KFVR-Core.ps1')

$layout = Get-KfvrLayout -RootDir $RootDir
Ensure-KfvrDirs $layout
$settings = Read-KfvrSettings -Layout $layout

$mutex = New-Object Threading.Mutex($false, 'Local\KFVR.DesktopLauncher')
$ownsMutex = $false
if (!$SmokeTest) {
    try { $ownsMutex = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $ownsMutex = $true }
    if (!$ownsMutex) {
        [Windows.MessageBox]::Show('The Killing Floor VR launcher is already open.', 'Killing Floor VR') | Out-Null
        $mutex.Dispose()
        return
    }
}

function Show-KfvrSetupWizard {
    param($OwnerWindow, $SettingsObj)
    [xml]$wizXml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Killing Floor VR — First-Time Setup" Width="540" Height="490"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#14171A" Foreground="#EDF0F2" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="22">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="0,0,0,14">
      <TextBlock Text="FIRST-TIME VR SETUP" Foreground="#DC383C" FontSize="11" FontWeight="Bold"/>
      <TextBlock Text="Dial in your comfort &amp; graphics defaults" FontSize="20" FontWeight="Bold" Foreground="#F4F6F8" Margin="0,2,0,4"/>
      <TextBlock Text="Saved to your persistent %LOCALAPPDATA%\KFVR profile and synced with the 3D headset menu." Foreground="#9AA6B0" FontSize="12" TextWrapping="Wrap"/>
    </StackPanel>
    <StackPanel Grid.Row="1">
      <TextBlock Text="Dominant Hand" Foreground="#CDD3D8" FontSize="11" Margin="0,0,0,3"/>
      <ComboBox x:Name="WizHand" Height="30" Margin="0,0,0,10" Foreground="#14171A"/>

      <TextBlock Text="Play Posture" Foreground="#CDD3D8" FontSize="11" Margin="0,0,0,3"/>
      <ComboBox x:Name="WizPosture" Height="30" Margin="0,0,0,10" Foreground="#14171A"/>

      <TextBlock Text="Turning Style" Foreground="#CDD3D8" FontSize="11" Margin="0,0,0,3"/>
      <ComboBox x:Name="WizTurn" Height="30" Margin="0,0,0,10" Foreground="#14171A"/>

      <TextBlock Text="Reload Style" Foreground="#CDD3D8" FontSize="11" Margin="0,0,0,3"/>
      <ComboBox x:Name="WizReload" Height="30" Margin="0,0,0,10" Foreground="#14171A"/>

      <TextBlock Text="Graphics &amp; AMD CAS Sharpening Preset" Foreground="#CDD3D8" FontSize="11" Margin="0,0,0,3"/>
      <ComboBox x:Name="WizGfx" Height="30" Margin="0,0,0,10" Foreground="#14171A"/>
    </StackPanel>
    <DockPanel Grid.Row="2" Margin="0,12,0,0">
      <Button x:Name="WizSkip" Content="Use defaults" Padding="14,8" Background="#2A3036" Foreground="#EEF1F3" BorderThickness="0" DockPanel.Dock="Left" Cursor="Hand"/>
      <Button x:Name="WizSave" Content="Save &amp; Continue" Padding="18,8" Background="#C8282C" Foreground="#FFFFFF" FontWeight="Bold" BorderThickness="0" DockPanel.Dock="Right" Cursor="Hand"/>
    </DockPanel>
  </Grid>
</Window>
'@
    $wiz = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader($wizXml)))
    if ($OwnerWindow) { $wiz.Owner = $OwnerWindow }
    $wHand    = $wiz.FindName('WizHand')
    $wPosture = $wiz.FindName('WizPosture')
    $wTurn    = $wiz.FindName('WizTurn')
    $wReload  = $wiz.FindName('WizReload')
    $wGfx     = $wiz.FindName('WizGfx')

    @('Right-Handed (Recommended)', 'Left-Handed') | ForEach-Object { $wHand.Items.Add($_) | Out-Null }
    $wHand.SelectedIndex = if ($SettingsObj.left_handed) { 1 } else { 0 }

    @('Standing (Physical crouch)', 'Seated (+35 cm eye offset)') | ForEach-Object { $wPosture.Items.Add($_) | Out-Null }
    $wPosture.SelectedIndex = if ($SettingsObj.seated_mode) { 1 } else { 0 }

    @('Snap Turn 30° (Recommended for comfort)', 'Smooth Turn') | ForEach-Object { $wTurn.Items.Add($_) | Out-Null }
    $wTurn.SelectedIndex = if ($SettingsObj.smooth_turn) { 1 } else { 0 }

    @('Physical VR Reloads (Recommended — grab mags & rack slides)', 'Button Reloads (Press B to reload)') | ForEach-Object { $wReload.Items.Add($_) | Out-Null }
    $wReload.SelectedIndex = if ($SettingsObj.physical_reloads) { 0 } else { 1 }

    @('Quality — 100% Scale + AMD CAS 50% (Recommended)', 'Balanced — 85% Scale + AMD CAS 65%', 'High FPS — 75% Scale + AMD CAS 75%') | ForEach-Object { $wGfx.Items.Add($_) | Out-Null }
    $wGfx.SelectedIndex = if ([int]$SettingsObj.scale -le 75) { 2 } elseif ([int]$SettingsObj.scale -le 85) { 1 } else { 0 }

    $wiz.FindName('WizSave').Add_Click({
        $SettingsObj.left_handed      = ($wHand.SelectedIndex -eq 1)
        $SettingsObj.seated_mode      = ($wPosture.SelectedIndex -eq 1)
        $SettingsObj.smooth_turn      = ($wTurn.SelectedIndex -eq 1)
        $SettingsObj.physical_reloads = ($wReload.SelectedIndex -eq 0)
        if ($wGfx.SelectedIndex -eq 2)     { $SettingsObj.scale = 75;  $SettingsObj.cas_sharpness = 75 }
        elseif ($wGfx.SelectedIndex -eq 1) { $SettingsObj.scale = 85;  $SettingsObj.cas_sharpness = 65 }
        else                               { $SettingsObj.scale = 100; $SettingsObj.cas_sharpness = 50 }
        $SettingsObj.setup_completed = $true
        $wiz.DialogResult = $true
        $wiz.Close()
    })
    $wiz.FindName('WizSkip').Add_Click({
        $SettingsObj.setup_completed = $true
        $wiz.DialogResult = $false
        $wiz.Close()
    })
    return $wiz.ShowDialog()
}

[xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Killing Floor 1 — VR Launcher" Width="860" Height="790" MinWidth="800" MinHeight="730"
        WindowStartupLocation="CenterScreen" Background="#14171A" Foreground="#EDF0F2"
        FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#2A3036"/>
      <Setter Property="Foreground" Value="#EEF1F3"/>
      <Setter Property="Padding" Value="13,8"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bg" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}" CornerRadius="3">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bg" Property="Opacity" Value="0.86"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="bg" Property="Opacity" Value="0.38"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#CDD3D8"/>
      <Setter Property="Margin" Value="0,0,18,6"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Background" Value="#252B31"/>
      <Setter Property="Foreground" Value="#14171A"/>
      <Setter Property="Padding" Value="8,5"/>
      <Setter Property="Height" Value="30"/>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="#252B31"/>
      <Setter Property="Foreground" Value="#F0F3F5"/>
      <Setter Property="CaretBrush" Value="#F0F3F5"/>
      <Setter Property="BorderBrush" Value="#3B434C"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="8,5"/>
      <Setter Property="Height" Value="30"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style TargetType="TabItem">
      <Setter Property="Foreground" Value="#A8B3BD"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TabItem">
            <Border x:Name="tabBd" Background="#1A1F24" Padding="14,7" Margin="0,0,4,0" CornerRadius="3,3,0,0">
              <ContentPresenter ContentSource="Header"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="tabBd" Property="Background" Value="#2A3138"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid Margin="24,18">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <StackPanel Grid.Row="0" Margin="0,0,0,10">
      <TextBlock Text="HORZINE BIOTECH  /  OPENXR NATIVE VR" Foreground="#DC383C" FontSize="11" FontWeight="Bold"/>
      <DockPanel LastChildFill="False" Margin="0,2,0,0">
        <TextBlock Text="KILLING FLOOR" FontSize="32" FontWeight="Black" Foreground="#F4F6F8"/>
        <TextBlock Text=" VR" FontSize="32" FontWeight="Light" Foreground="#DC383C"/>
      </DockPanel>
      <TextBlock x:Name="BuildLabel" Margin="0,2,0,0" Foreground="#92A0AA" FontSize="12"/>
    </StackPanel>

    <!-- Silent Background Update Banner (collapsed unless a newer GitHub release exists or just updated) -->
    <Border x:Name="UpdateBanner" Grid.Row="1" Visibility="Collapsed" Background="#3B191C" BorderBrush="#DC383C" BorderThickness="1" Padding="12,8" CornerRadius="4" Margin="0,0,0,10">
      <DockPanel>
        <Button x:Name="DismissUpdateBtn" Content="x" DockPanel.Dock="Right" Padding="8,4" Margin="6,0,0,0" Background="#2A3036"/>
        <Button x:Name="OpenUpdateBtn" Content="Notes" DockPanel.Dock="Right" Padding="10,4" Margin="6,0,0,0" Background="#2A3036"/>
        <Button x:Name="InstallUpdateBtn" Content="Install update" DockPanel.Dock="Right" Padding="12,4" Margin="8,0,0,0" Background="#C8282C" FontWeight="Bold"/>
        <TextBlock x:Name="UpdateBannerText" VerticalAlignment="Center" Foreground="#FFE3B3" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
      </DockPanel>
    </Border>

    <!-- Game Folder Card -->
    <Border Grid.Row="2" Background="#1D2227" Padding="14,10" CornerRadius="4" Margin="0,0,0,10">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0" VerticalAlignment="Center">
          <TextBlock Text="KILLING FLOOR 1 INSTALL FOLDER" Foreground="#DC383C" FontSize="10" FontWeight="Bold"/>
          <TextBlock x:Name="GameDirText" Text="(not detected)" Foreground="#DCE2E7" Margin="0,2,12,0" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
        <Button x:Name="BrowseGame" Grid.Column="1" Content="Choose folder..." Margin="0" VerticalAlignment="Center"/>
      </Grid>
    </Border>

    <!-- Primary Launch / Play Again Button -->
    <StackPanel Grid.Row="3" Margin="0,0,0,10">
      <Button x:Name="Launch" Content="LAUNCH KILLING FLOOR IN VR" FontWeight="Bold" FontSize="16"
              Background="#C8282C" Foreground="#FFFFFF" Padding="18,13" Margin="0" HorizontalAlignment="Stretch"/>
    </StackPanel>

    <!-- Tabbed Configuration Card -->
    <TabControl Grid.Row="4" Background="#1D2227" BorderBrush="#2A3138" BorderThickness="1" Padding="12,10" Margin="0,0,0,10">
      <!-- Tab 1: Play & Co-op -->
      <TabItem Header="Play &amp; Co-op">
        <StackPanel>
          <Grid Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="1.25*"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="1.15*"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="0.85*"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0">
              <TextBlock Text="Start Mode" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="ModeBox"/>
            </StackPanel>
            <StackPanel Grid.Column="2">
              <TextBlock x:Name="MapLabel" Text="Map (Stock + Custom/Workshop)" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="MapBox"/>
            </StackPanel>
            <StackPanel Grid.Column="4">
              <TextBlock Text="Difficulty" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="DiffBox"/>
            </StackPanel>
          </Grid>

          <!-- Host Co-op Row -->
          <Grid x:Name="HostRow" Visibility="Collapsed" Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="110"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0">
              <TextBlock Text="Server Password (optional)" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <TextBox x:Name="HostPasswordBox"/>
            </StackPanel>
            <StackPanel Grid.Column="2">
              <TextBlock Text="UDP Port" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <TextBox x:Name="HostPortBox"/>
            </StackPanel>
            <Button x:Name="CopyJoinCodeBtn" Grid.Column="4" Content="Copy join code" VerticalAlignment="Bottom" Margin="0"/>
          </Grid>

          <!-- Join Friend Row -->
          <Grid x:Name="JoinRow" Visibility="Collapsed" Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0">
              <TextBlock Text="Friend Join Code (KFVR1:...) or Server IP:Port" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <TextBox x:Name="JoinTargetBox"/>
            </StackPanel>
            <Button x:Name="PasteJoinBtn" Grid.Column="2" Content="Paste" VerticalAlignment="Bottom" Margin="0"/>
          </Grid>

          <WrapPanel Margin="0,2,0,0">
            <CheckBox x:Name="DesktopModeChk" Content="Play on Desktop (No Headset — Co-op Companion)"/>
            <CheckBox x:Name="PhysReloads" Content="Physical VR reloads"/>
          </WrapPanel>
        </StackPanel>
      </TabItem>

      <!-- Tab 2: VR & Comfort (Synced with 3D Headset Menu) -->
      <TabItem Header="VR &amp; Comfort">
        <StackPanel>
          <Grid Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0">
              <TextBlock Text="Dominant Hand" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="HandBox"/>
            </StackPanel>
            <StackPanel Grid.Column="2">
              <TextBlock Text="Snap Turn Angle" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="SnapBox"/>
            </StackPanel>
            <StackPanel Grid.Column="4">
              <TextBlock Text="Comfort Vignette" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="VignetteBox"/>
            </StackPanel>
          </Grid>
          <WrapPanel>
            <CheckBox x:Name="SmoothTurn" Content="Smooth turn"/>
            <CheckBox x:Name="SeatedMode" Content="Seated mode (+35 cm)"/>
            <CheckBox x:Name="HeadMove" Content="Head-oriented movement"/>
            <CheckBox x:Name="HideBileBlood" Content="Hide Bloat bile &amp; blood overlays"/>
            <CheckBox x:Name="FullBodyIk" Content="Full-body IK"/>
            <CheckBox x:Name="HoloSights" Content="3D Holo sights"/>
            <CheckBox x:Name="VisorHud" Content="Floating classic HUD"/>
            <CheckBox x:Name="SingleRoundReload" Content="1-by-1 realistic reloads"/>
            <CheckBox x:Name="DualAutoReload" Content="Classic auto dual pistol reload"/>
            <CheckBox x:Name="ScopeSmoothing" Content="Scope view smoothing"/>
            <CheckBox x:Name="WheelSlowMo" Content="Wheel ZED-time (Solo)"/>
          </WrapPanel>
        </StackPanel>
      </TabItem>

      <!-- Tab 3: Graphics, Runtime & Local Hands -->
      <TabItem Header="Graphics &amp; Tools">
        <StackPanel>
          <Grid Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="1.1*"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="10"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0">
              <TextBlock Text="OpenXR Runtime" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="RuntimeBox"/>
            </StackPanel>
            <StackPanel Grid.Column="2">
              <TextBlock Text="Render Scale" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="ScaleBox"/>
            </StackPanel>
            <StackPanel Grid.Column="4">
              <TextBlock Text="AMD FidelityFX CAS Sharpening" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
              <ComboBox x:Name="CasBox"/>
            </StackPanel>
          </Grid>
          <WrapPanel Margin="0,0,0,8">
            <CheckBox x:Name="CpuFallback" Content="CPU fallback (compat)"/>
            <CheckBox x:Name="NoMirror" Content="Disable desktop mirror"/>
            <CheckBox x:Name="AutoUpdateChk" Content="Check updates on start"/>
            <CheckBox x:Name="AutoInstallChk" Content="Auto-install updates on launch"/>
            <CheckBox x:Name="Prerelease" Content="Include preview builds"/>
          </WrapPanel>
          <DockPanel LastChildFill="True">
            <Button x:Name="BuildHandsBtn" Content="Build KF1 hands &amp; 360-deg guns..." DockPanel.Dock="Right" Margin="10,0,0,0" Padding="12,6"/>
            <TextBlock x:Name="HandsStatusText" VerticalAlignment="Center" Foreground="#B4C0CA" FontSize="12" TextTrimming="CharacterEllipsis"/>
          </DockPanel>
        </StackPanel>
      </TabItem>
    </TabControl>

    <!-- Action Bar -->
    <WrapPanel Grid.Row="5" Margin="0,0,0,10">
      <Button x:Name="Validate" Content="Check setup"/>
      <Button x:Name="Stop" Content="Stop VR"/>
      <Button x:Name="RepairBtn" Content="Repair after crash"/>
      <Button x:Name="Diagnostics" Content="Bug report ZIP"/>
      <Button x:Name="Logs" Content="Open logs"/>
    </WrapPanel>

    <!-- Live Status & Output Card -->
    <Border Grid.Row="6" Background="#1D2227" Padding="14,10" CornerRadius="4" Margin="0,0,0,10">
      <Grid>
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <TextBlock Text="STATUS &amp; PREFLIGHT" Foreground="#DC383C" FontSize="10" FontWeight="Bold"/>
        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,6,0,6">
          <TextBlock x:Name="Status" Text="Connect your VR headset (Virtual Desktop / Quest Link / SteamVR), then click Check setup or Launch."
                     TextWrapping="Wrap" Foreground="#DDE3E8" FontFamily="Consolas" FontSize="12"/>
        </ScrollViewer>
        <ProgressBar x:Name="Progress" Grid.Row="2" Height="3" Foreground="#DC383C" Background="#2A3036" IsIndeterminate="False" BorderThickness="0"/>
      </Grid>
    </Border>

    <!-- Footer Bar -->
    <DockPanel Grid.Row="7">
      <WrapPanel DockPanel.Dock="Left">
        <Button x:Name="UpdateCheck" Content="Check updates"/>
        <Button x:Name="WizardBtn" Content="Setup wizard"/>
        <Button x:Name="ShortcutBtn" Content="Desktop shortcut"/>
        <Button x:Name="UninstallBtn" Content="Uninstall mod"/>
      </WrapPanel>
      <TextBlock x:Name="ProfileHint" DockPanel.Dock="Right" VerticalAlignment="Center" Foreground="#7A8691" FontSize="11"/>
    </DockPanel>
  </Grid>
</Window>
'@

$reader = New-Object Xml.XmlNodeReader($markup)
$window = [Windows.Markup.XamlReader]::Load($reader)

$c = @{}
foreach ($n in @(
    'BuildLabel','UpdateBanner','UpdateBannerText','InstallUpdateBtn','OpenUpdateBtn','DismissUpdateBtn',
    'GameDirText','BrowseGame','Launch','ModeBox','MapBox','MapLabel','DiffBox',
    'HostRow','HostPasswordBox','HostPortBox','CopyJoinCodeBtn','JoinRow','JoinTargetBox','PasteJoinBtn',
    'DesktopModeChk','PhysReloads','HandBox','SnapBox','VignetteBox','SmoothTurn','SeatedMode',
    'HeadMove','HideBileBlood','FullBodyIk','HoloSights','VisorHud','SingleRoundReload','DualAutoReload','ScopeSmoothing','WheelSlowMo','RuntimeBox','ScaleBox','CasBox',
    'CpuFallback','NoMirror','AutoUpdateChk','AutoInstallChk','Prerelease','BuildHandsBtn','HandsStatusText',
    'Validate','Stop','RepairBtn','Diagnostics','Logs','Status','Progress',
    'UpdateCheck','WizardBtn','ShortcutBtn','UninstallBtn','ProfileHint'
)) {
    $c[$n] = $window.FindName($n)
}

$script:suppressSync = $true
$script:installedMaps = @()
$script:updateUrl = ''
$script:updateTag = ''
$script:updateDownloadUrl = ''
$script:updatePrompted = $false

$modeLabel = if ($layout.IsRelease) { 'Plug-and-Play Runtime' } else { 'Dev Checkout' }
$c.BuildLabel.Text = "$modeLabel  •  $($layout.Version)  •  OpenXR + AMD CAS  •  Special thanks: Euphoria"
$c.ProfileHint.Text = "Profile: $($layout.ProfileDir)"

$modes = @(
    @{ Id = 'menu';    Label = 'West London Church Hub Menu (Default)' },
    @{ Id = 'direct';  Label = 'Direct Solo Match' },
    @{ Id = 'listen';  Label = 'Host Co-op Server (Listen)' },
    @{ Id = 'join';    Label = 'Join Friend (Co-op)' },
    @{ Id = 'sandbox'; Label = 'Sandbox (God Mode, No Zeds)' }
)
foreach ($m in $modes) { $c.ModeBox.Items.Add($m.Label) | Out-Null }

$diffs = @(
    @{ Val = 1; Label = 'Beginner' },
    @{ Val = 2; Label = 'Normal' },
    @{ Val = 4; Label = 'Hard' },
    @{ Val = 5; Label = 'Suicidal' },
    @{ Val = 7; Label = 'Hell on Earth' }
)
foreach ($d in $diffs) { $c.DiffBox.Items.Add($d.Label) | Out-Null }

$handsOpts = @('Right-Handed', 'Left-Handed')
foreach ($h in $handsOpts) { $c.HandBox.Items.Add($h) | Out-Null }

$snapOpts = @(15, 30, 45, 60)
foreach ($sn in $snapOpts) { $c.SnapBox.Items.Add("$sn degrees") | Out-Null }

$vigOpts = @('Off', 'Low', 'High')
foreach ($v in $vigOpts) { $c.VignetteBox.Items.Add($v) | Out-Null }

$runtimes = @(
    @{ Id = 'Auto';    Label = 'Auto (VDXR -> SteamVR -> Oculus)' },
    @{ Id = 'SteamVR'; Label = 'Force SteamVR / Steam Link' },
    @{ Id = 'Oculus';  Label = 'Force Meta Quest Link (Oculus)' }
)
foreach ($r in $runtimes) { $c.RuntimeBox.Items.Add($r.Label) | Out-Null }

$scales = @(
    @{ Val = 100; Label = '100% (Native / Auto-fit)' },
    @{ Val = 90;  Label = '90%' },
    @{ Val = 85;  Label = '85% (Balanced)' },
    @{ Val = 75;  Label = '75% (High FPS)' },
    @{ Val = 60;  Label = '60% (Performance)' },
    @{ Val = 50;  Label = '50% (Max FPS)' }
)
foreach ($sc in $scales) { $c.ScaleBox.Items.Add($sc.Label) | Out-Null }

$casOpts = @(
    @{ Val = 0;   Label = 'Off (0%)' },
    @{ Val = 35;  Label = 'Subtle (35%)' },
    @{ Val = 50;  Label = 'Default (50%)' },
    @{ Val = 75;  Label = 'Crisp (75%)' },
    @{ Val = 100; Label = 'Max (100%)' }
)
foreach ($ca in $casOpts) { $c.CasBox.Items.Add($ca.Label) | Out-Null }

function Refresh-MapDropdown {
    $script:installedMaps = @(Get-KfvrInstalledMaps -GameDir $settings.game_dir)
    $c.MapBox.Items.Clear()
    foreach ($mp in $script:installedMaps) { $c.MapBox.Items.Add($mp) | Out-Null }
    $idx = [Array]::IndexOf($script:installedMaps, [string]$settings.map)
    $c.MapBox.SelectedIndex = if ($idx -ge 0) { $idx } else { 0 }
    $c.MapLabel.Text = "Map ($($script:installedMaps.Count) installed)"
}

function Refresh-HandsStatus {
    $hs = Test-KfvrLocalHandsStatus -GameDir $settings.game_dir
    $ws = Test-KfvrLocalWeaponsStatus -GameDir $settings.game_dir
    $hLbl = if ($hs.Installed) { 'KF1 Hands' } else { 'Gloves' }
    $wLbl = if ($ws.Installed) { '360-deg Solid Guns' } else { 'Stock Guns' }
    $c.HandsStatusText.Text = "Local assets: $hLbl  |  $wLbl"
}

function Refresh-DynamicRowsAndLaunchLabel {
    $selMode = $modes[[Math]::Max(0, $c.ModeBox.SelectedIndex)].Id
    $c.MapBox.IsEnabled  = ($selMode -ne 'menu' -and $selMode -ne 'join')
    $c.DiffBox.IsEnabled = ($selMode -ne 'join')
    $c.HostRow.Visibility = if ($selMode -eq 'listen') { [Windows.Visibility]::Visible } else { [Windows.Visibility]::Collapsed }
    $c.JoinRow.Visibility = if ($selMode -eq 'join')   { [Windows.Visibility]::Visible } else { [Windows.Visibility]::Collapsed }

    if ([bool]$c.DesktopModeChk.IsChecked) {
        $c.Launch.Content = 'LAUNCH KILLING FLOOR (DESKTOP COMPANION)'
    } elseif ($settings.last_played_summary) {
        $c.Launch.Content = "LAUNCH VR  —  $($settings.last_played_summary)"
    } else {
        $c.Launch.Content = 'LAUNCH KILLING FLOOR IN VR'
    }
}

function Load-SettingsToUi {
    $script:suppressSync = $true
    try {
        $c.GameDirText.Text = if ($settings.game_dir) { $settings.game_dir } else { '(Not found — click Choose folder...)' }
        Refresh-MapDropdown
        Refresh-HandsStatus

        $modeIdx = 0
        for ($i = 0; $i -lt $modes.Count; $i++) { if ($modes[$i].Id -eq $settings.start_mode) { $modeIdx = $i } }
        $c.ModeBox.SelectedIndex = $modeIdx

        $diffIdx = 1
        for ($i = 0; $i -lt $diffs.Count; $i++) { if ($diffs[$i].Val -eq [int]$settings.difficulty) { $diffIdx = $i } }
        $c.DiffBox.SelectedIndex = $diffIdx

        $c.HostPasswordBox.Text = [string]$settings.host_password
        $c.HostPortBox.Text     = "$([int]$settings.host_port)"
        $c.JoinTargetBox.Text   = [string]$settings.join_target

        $c.HandBox.SelectedIndex     = if ($settings.left_handed) { 1 } else { 0 }
        $snIdx = [Array]::IndexOf($snapOpts, [int]$settings.snap_degrees)
        $c.SnapBox.SelectedIndex     = if ($snIdx -ge 0) { $snIdx } else { 1 }
        $c.VignetteBox.SelectedIndex = [Math]::Max(0, [Math]::Min(2, [int]$settings.vignette_level))

        $rtIdx = 0
        for ($i = 0; $i -lt $runtimes.Count; $i++) { if ($runtimes[$i].Id -eq $settings.runtime) { $rtIdx = $i } }
        $c.RuntimeBox.SelectedIndex = $rtIdx

        $scIdx = 0
        for ($i = 0; $i -lt $scales.Count; $i++) { if ($scales[$i].Val -eq [int]$settings.scale) { $scIdx = $i } }
        $c.ScaleBox.SelectedIndex = $scIdx

        $caIdx = 2
        for ($i = 0; $i -lt $casOpts.Count; $i++) { if ($casOpts[$i].Val -eq [int]$settings.cas_sharpness) { $caIdx = $i } }
        $c.CasBox.SelectedIndex = $caIdx

        $c.DesktopModeChk.IsChecked = [bool]$settings.desktop_mode
        $c.PhysReloads.IsChecked    = [bool]$settings.physical_reloads
        $c.SmoothTurn.IsChecked     = [bool]$settings.smooth_turn
        $c.SeatedMode.IsChecked     = [bool]$settings.seated_mode
        $c.HeadMove.IsChecked       = [bool]$settings.head_move
        $c.HideBileBlood.IsChecked  = [bool]$settings.hide_bile_blood
        $c.FullBodyIk.IsChecked     = [bool]$settings.full_body_ik
        $c.HoloSights.IsChecked     = [bool]$settings.holo_sights
        $c.VisorHud.IsChecked          = [bool]$settings.visor_hud
        $c.SingleRoundReload.IsChecked = [bool]$settings.single_round_reload
        $c.DualAutoReload.IsChecked    = [bool]$settings.dual_auto_reload
        $c.ScopeSmoothing.IsChecked    = [bool]$settings.scope_smoothing
        $c.WheelSlowMo.IsChecked       = [bool]$settings.wheel_slow_mo
        $c.CpuFallback.IsChecked       = [bool]$settings.cpu_fallback
        $c.NoMirror.IsChecked       = [bool]$settings.no_mirror
        $c.AutoUpdateChk.IsChecked  = [bool]$settings.auto_update_check
        $c.AutoInstallChk.IsChecked = [bool]$settings.auto_install_updates
        $c.Prerelease.IsChecked     = [bool]$settings.prerelease
        Refresh-DynamicRowsAndLaunchLabel
    } finally {
        $script:suppressSync = $false
    }
}

function Sync-UiToSettings {
    if ($script:suppressSync) { return }
    $selMode = $modes[[Math]::Max(0, $c.ModeBox.SelectedIndex)].Id
    $settings.start_mode        = $selMode
    if ($script:installedMaps.Count -gt 0 -and $c.MapBox.SelectedIndex -ge 0) {
        $settings.map = $script:installedMaps[$c.MapBox.SelectedIndex]
    }
    $settings.difficulty        = $diffs[[Math]::Max(0, $c.DiffBox.SelectedIndex)].Val
    $settings.host_password     = $c.HostPasswordBox.Text.Trim()
    $parsedPort = 7777
    if ([int]::TryParse($c.HostPortBox.Text.Trim(), [ref]$parsedPort)) {
        $settings.host_port = [Math]::Max(1024, [Math]::Min(65535, $parsedPort))
    }
    $settings.join_target       = $c.JoinTargetBox.Text.Trim()
    $settings.desktop_mode      = [bool]$c.DesktopModeChk.IsChecked
    $settings.physical_reloads  = [bool]$c.PhysReloads.IsChecked
    $settings.left_handed       = ($c.HandBox.SelectedIndex -eq 1)
    $settings.snap_degrees      = $snapOpts[[Math]::Max(0, $c.SnapBox.SelectedIndex)]
    $settings.vignette_level    = [Math]::Max(0, [Math]::Min(2, $c.VignetteBox.SelectedIndex))
    $settings.smooth_turn       = [bool]$c.SmoothTurn.IsChecked
    $settings.seated_mode       = [bool]$c.SeatedMode.IsChecked
    $settings.head_move         = [bool]$c.HeadMove.IsChecked
    $settings.hide_bile_blood   = [bool]$c.HideBileBlood.IsChecked
    $settings.full_body_ik      = [bool]$c.FullBodyIk.IsChecked
    $settings.holo_sights       = [bool]$c.HoloSights.IsChecked
    $settings.visor_hud           = [bool]$c.VisorHud.IsChecked
    $settings.single_round_reload = [bool]$c.SingleRoundReload.IsChecked
    $settings.dual_auto_reload    = [bool]$c.DualAutoReload.IsChecked
    $settings.scope_smoothing     = [bool]$c.ScopeSmoothing.IsChecked
    $settings.wheel_slow_mo       = [bool]$c.WheelSlowMo.IsChecked
    $settings.runtime             = $runtimes[[Math]::Max(0, $c.RuntimeBox.SelectedIndex)].Id
    $settings.scale             = $scales[[Math]::Max(0, $c.ScaleBox.SelectedIndex)].Val
    $settings.cas_sharpness     = $casOpts[[Math]::Max(0, $c.CasBox.SelectedIndex)].Val
    $settings.cpu_fallback      = [bool]$c.CpuFallback.IsChecked
    $settings.no_mirror         = [bool]$c.NoMirror.IsChecked
    $settings.auto_update_check    = [bool]$c.AutoUpdateChk.IsChecked
    $settings.auto_install_updates = [bool]$c.AutoInstallChk.IsChecked
    $settings.prerelease           = [bool]$c.Prerelease.IsChecked
    Refresh-DynamicRowsAndLaunchLabel
    Save-KfvrSettings -Layout $layout -Settings $settings
}

Load-SettingsToUi

foreach ($box in @($c.ModeBox, $c.MapBox, $c.DiffBox, $c.HandBox, $c.SnapBox, $c.VignetteBox, $c.RuntimeBox, $c.ScaleBox, $c.CasBox)) {
    $box.Add_SelectionChanged({ Sync-UiToSettings })
}
foreach ($chk in @($c.DesktopModeChk, $c.PhysReloads, $c.SmoothTurn, $c.SeatedMode, $c.HeadMove, $c.HideBileBlood, $c.FullBodyIk, $c.HoloSights, $c.VisorHud, $c.SingleRoundReload, $c.DualAutoReload, $c.ScopeSmoothing, $c.WheelSlowMo, $c.CpuFallback, $c.NoMirror, $c.AutoUpdateChk, $c.AutoInstallChk, $c.Prerelease)) {
    $chk.Add_Click({ Sync-UiToSettings })
}
foreach ($tb in @($c.HostPasswordBox, $c.HostPortBox, $c.JoinTargetBox)) {
    $tb.Add_LostFocus({ Sync-UiToSettings })
}

$script:job = $null
$script:jobAction = ''
$script:jobStarted = $null
$script:stdoutTask = $null
$script:stderrTask = $null
$script:bgUpdateProc = $null
$script:bgUpdateOut = $null
$busyButtons = @('Launch','Validate','RepairBtn','UpdateCheck','InstallUpdateBtn','WizardBtn','BuildHandsBtn','UninstallBtn','BrowseGame')

function Set-UiBusy([bool]$Busy) {
    foreach ($n in $busyButtons) { $c[$n].IsEnabled = (-not $Busy) }
    $c.Progress.IsIndeterminate = $Busy
}

function Start-WorkerAction([string]$Action) {
    Sync-UiToSettings
    try {
        $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $worker = Join-Path $PSScriptRoot 'KFVR-Worker.ps1'
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $psExe
        $psi.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$worker`" -RootDir `"$($layout.Root)`" -Action $Action"
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true

        $script:jobStarted = [DateTime]::UtcNow
        $script:jobAction = $Action
        $script:job = [Diagnostics.Process]::Start($psi)
        $script:stdoutTask = $script:job.StandardOutput.ReadToEndAsync()
        $script:stderrTask = $script:job.StandardError.ReadToEndAsync()
        $c.Status.Text = "Running $Action..."
        Set-UiBusy $true
    } catch {
        $c.Status.Text = $_.Exception.Message
        Set-UiBusy $false
    }
}

function Start-SilentUpdateCheck {
    if ($SmokeTest -or !$settings.auto_update_check) { return }
    try {
        $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $core  = Join-Path $PSScriptRoot 'KFVR-Core.ps1'
        $pre   = if ($settings.prerelease) { '$true' } else { '$false' }
        $cmd   = ". '$core'; try { `$u = Check-KfvrUpdates -IncludePrerelease $pre -TimeoutSec 6; if (`$u.UpdateAvailable) { `$u | ConvertTo-Json -Compress } } catch {}"
        $psi   = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $psExe
        $psi.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command `"$cmd`""
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $script:bgUpdateProc = [Diagnostics.Process]::Start($psi)
        $script:bgUpdateOut  = $script:bgUpdateProc.StandardOutput.ReadToEndAsync()
    } catch {}
}

function Invoke-BeginInPlaceUpdate {
    if (Test-KfvrCanSelfUpdate -Layout $layout) {
        Start-WorkerAction 'SelfUpdate'
    } elseif ($script:updateUrl) {
        [Windows.MessageBox]::Show("You are running from a git dev checkout, so automatic file replacement is skipped.`nOpening the GitHub release page instead.", 'Dev Checkout', [Windows.MessageBoxButton]::OK, [Windows.MessageBoxImage]::Information) | Out-Null
        Start-Process $script:updateUrl
    }
}

$c.InstallUpdateBtn.Add_Click({
    Invoke-BeginInPlaceUpdate
})
$c.OpenUpdateBtn.Add_Click({
    if ($script:updateUrl) { Start-Process $script:updateUrl }
})
$c.DismissUpdateBtn.Add_Click({
    $c.UpdateBanner.Visibility = [Windows.Visibility]::Collapsed
})

$c.BrowseGame.Add_Click({
    $dlg = New-Object Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Select your Steam KillingFloor folder (the one containing System\KillingFloor.exe)'
    if ($settings.game_dir -and (Test-Path -LiteralPath $settings.game_dir)) { $dlg.SelectedPath = $settings.game_dir }
    if ($dlg.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) {
        $chosen = $dlg.SelectedPath.TrimEnd('\')
        if ((Split-Path -Leaf $chosen) -ieq 'System' -and (Test-Path -LiteralPath (Join-Path $chosen 'KillingFloor.exe'))) {
            $chosen = Split-Path -Parent $chosen
        }
        $settings.game_dir = $chosen
        $c.GameDirText.Text = $chosen
        Refresh-MapDropdown
        Refresh-HandsStatus
        Save-KfvrSettings -Layout $layout -Settings $settings
        Start-WorkerAction 'Validate'
    }
})

$c.CopyJoinCodeBtn.Add_Click({
    Sync-UiToSettings
    $lanIp = Get-KfvrLocalLanIp
    $code = New-KfvrJoinCode -HostAddress $lanIp -Port ([int]$settings.host_port) -Map ([string]$settings.map) -Password ([string]$settings.host_password) -Version $layout.Version
    try { [Windows.Clipboard]::SetText($code) } catch {}
    $pwNote = if ($settings.host_password) { ' (contains your password — send privately)' } else { '' }
    $c.Status.Text = "Copied join code to clipboard$pwNote!`r`n$code`r`nLAN IP: ${lanIp}:$($settings.host_port) • Friends outside your LAN need UDP $($settings.host_port) forwarded (or ZeroTier/Tailscale) and the same version ($($layout.Version))."
})

$c.PasteJoinBtn.Add_Click({
    try {
        $txt = [Windows.Clipboard]::GetText()
        if ($txt) {
            $c.JoinTargetBox.Text = $txt.Trim()
            Sync-UiToSettings
            $parsed = Parse-KfvrJoinCode -InputText $txt.Trim()
            $verNote = if ($parsed.Version) { " • Version $($parsed.Version)" } else { '' }
            $c.Status.Text = "Ready to join $($parsed.Host):$($parsed.Port)$verNote"
        }
    } catch {
        $c.Status.Text = $_.Exception.Message
    }
})

function Show-KfvrBuildHandsDialog {
    param($OwnerWindow, $LayoutObj, $SettingsObj)
    [xml]$handsXml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Build Local Killing Floor 1 VR Assets" Width="610" Height="420"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#14171A" Foreground="#EDF0F2" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="22">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="0,0,0,14">
      <TextBlock Text="LOCAL KF1 VR ASSET BUILDER (NO UMODEL NEEDED)" Foreground="#DC383C" FontSize="11" FontWeight="Bold"/>
      <TextBlock Text="Build native KF1 hands &amp; solid 360-deg VR weapons locally" FontSize="19" FontWeight="Bold" Foreground="#F4F6F8" Margin="0,2,0,4"/>
      <TextBlock Text="Extracts native gloved hands (KFVRLocalHands.u) AND repairs missing right-side/rear polygons on 9 stock weapons (M14, AK47, Bullpup, SCAR, Flamethrower, M32, Winchester, M79, FAL -> KFVRLocalWeapons.u) directly from your own Steam install:" Foreground="#9AA6B0" FontSize="12" TextWrapping="Wrap"/>
    </StackPanel>

    <StackPanel Grid.Row="1">
      <Border Background="#1D2227" Padding="12,10" CornerRadius="4" Margin="0,0,0,8">
        <DockPanel>
          <Button x:Name="InstallSdkBtn" Content="Install in Steam" DockPanel.Dock="Right" Padding="12,6" Background="#2A3036" Foreground="#EEF1F3" BorderThickness="0" Cursor="Hand"/>
          <StackPanel>
            <TextBlock x:Name="SdkStatus" FontWeight="Bold" FontSize="13"/>
            <TextBlock Text="Free Steam tool: Killing Floor SDK (App ID 1260 — provides ucc.exe)" Foreground="#9AA6B0" FontSize="11"/>
          </StackPanel>
        </DockPanel>
      </Border>

      <Border Background="#1D2227" Padding="12,10" CornerRadius="4" Margin="0,0,0,12">
        <DockPanel>
          <Button x:Name="GetPyBtn" Content="Get Python 3" DockPanel.Dock="Right" Padding="12,6" Background="#2A3036" Foreground="#EEF1F3" BorderThickness="0" Cursor="Hand"/>
          <StackPanel>
            <TextBlock x:Name="PyStatus" FontWeight="Bold" FontSize="13"/>
            <TextBlock Text="Python 3 (check 'Add python.exe to PATH' if installing fresh — reads .ukx directly!)" Foreground="#9AA6B0" FontSize="11"/>
          </StackPanel>
        </DockPanel>
      </Border>

      <TextBlock x:Name="HandsReadyHint" Foreground="#B4C0CA" FontSize="12" TextWrapping="Wrap"/>
    </StackPanel>

    <DockPanel Grid.Row="2" Margin="0,12,0,0">
      <StackPanel Orientation="Horizontal" DockPanel.Dock="Left">
        <Button x:Name="RefreshHandsBtn" Content="Refresh checks" Padding="12,8" Margin="0,0,8,0" Background="#2A3036" Foreground="#EEF1F3" BorderThickness="0" Cursor="Hand"/>
        <Button x:Name="CancelHandsBtn" Content="Close" Padding="12,8" Background="#2A3036" Foreground="#EEF1F3" BorderThickness="0" Cursor="Hand"/>
      </StackPanel>
      <Button x:Name="RunHandsBuildBtn" Content="Build &amp; Install Local KF1 Assets" Padding="18,8" Background="#C8282C" Foreground="#FFFFFF" FontWeight="Bold" BorderThickness="0" DockPanel.Dock="Right" Cursor="Hand"/>
    </DockPanel>
  </Grid>
</Window>
'@
    $dlg = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader($handsXml)))
    if ($OwnerWindow) { $dlg.Owner = $OwnerWindow }

    $sdkTxt    = $dlg.FindName('SdkStatus')
    $pyTxt     = $dlg.FindName('PyStatus')
    $hintTxt   = $dlg.FindName('HandsReadyHint')
    $runBtn    = $dlg.FindName('RunHandsBuildBtn')

    $refreshPrereqs = {
        $p = Get-KfvrHandsPrereqs -Layout $LayoutObj -Settings $SettingsObj
        if ($p.SdkOk) {
            $sdkTxt.Text = "[OK] 1. Killing Floor SDK found ($($p.SdkPath))"
            $sdkTxt.Foreground = [Windows.Media.Brushes]::LightGreen
        } else {
            $sdkTxt.Text = '[MISSING] 1. Killing Floor SDK (ucc.exe)'
            $sdkTxt.Foreground = [Windows.Media.Brushes]::Salmon
        }
        if ($p.PythonOk) {
            $pyTxt.Text = '[OK] 2. Python 3 detected (pure-Python UKX extractor ready)'
            $pyTxt.Foreground = [Windows.Media.Brushes]::LightGreen
        } else {
            $pyTxt.Text = '[MISSING] 2. Python 3 not found in PATH'
            $pyTxt.Foreground = [Windows.Media.Brushes]::Salmon
        }
        $runBtn.IsEnabled = $p.AllReady
        if ($p.AllReady) {
            $bothDone = ($p.Installed -and $p.WeaponsInstalled)
            $hintTxt.Text = if ($bothDone) { 'Both requirements are ready (KFVRLocalHands.u & KFVRLocalWeapons.u are already installed — click below to rebuild).' } else { 'Both requirements are ready! Click Build & Install Local KF1 Assets to generate native KF1 hands and all 9 solid 360-degree VR weapon meshes automatically (~35 seconds).' }
        } else {
            $hintTxt.Text = 'Install any item marked [MISSING] above, then click Refresh checks. No umodel.exe download is required anymore!'
        }
    }

    & $refreshPrereqs

    $dlg.FindName('InstallSdkBtn').Add_Click({ Start-Process 'steam://install/1260' })
    $dlg.FindName('GetPyBtn').Add_Click({ Start-Process 'https://www.python.org/downloads/' })
    $dlg.FindName('RefreshHandsBtn').Add_Click({ & $refreshPrereqs })
    $dlg.FindName('CancelHandsBtn').Add_Click({ $dlg.DialogResult = $false; $dlg.Close() })
    $runBtn.Add_Click({ $dlg.DialogResult = $true; $dlg.Close() })

    return ($dlg.ShowDialog() -eq $true)
}

$c.BuildHandsBtn.Add_Click({
    Sync-UiToSettings
    if (!$SmokeTest) {
        $go = Show-KfvrBuildHandsDialog -OwnerWindow $window -LayoutObj $layout -SettingsObj $settings
        if (!$go) {
            $c.Status.Text = 'Local KF1 hands builder closed.'
            return
        }
    }
    Start-WorkerAction 'BuildHands'
})

$c.WizardBtn.Add_Click({
    $null = Show-KfvrSetupWizard -OwnerWindow $window -SettingsObj $settings
    Save-KfvrSettings -Layout $layout -Settings $settings
    Load-SettingsToUi
    $c.Status.Text = 'Setup preferences saved and synced to persistent KFVR profile.'
})

$c.Launch.Add_Click({ Start-WorkerAction 'Launch' })
$c.Validate.Add_Click({ Start-WorkerAction 'Validate' })
$c.RepairBtn.Add_Click({ Start-WorkerAction 'Repair' })
$c.Stop.Add_Click({
    if ($script:job -and !$script:job.HasExited) {
        $n = Stop-KfvrSession
        $c.Status.Text = if ($n -gt 0) { "Stopped $n active KFVR / KillingFloor process(es)." } else { 'Requested stop for active session.' }
    } else {
        Start-WorkerAction 'Stop'
    }
})
$c.Diagnostics.Add_Click({
    if ($script:job -and !$script:job.HasExited) {
        try {
            Sync-UiToSettings
            $zip = Save-KfvrDiagnosticsZip -Layout $layout -Settings $settings
            try { [Windows.Clipboard]::SetText($zip) } catch {}
            $c.Status.Text = "Saved anonymized bug-report ZIP to Desktop (path copied):`r`n$zip"
            if (!$SmokeTest -and (Test-Path -LiteralPath $zip)) { Start-Process explorer.exe -ArgumentList ('/select,"' + $zip + '"') }
        } catch {
            $c.Status.Text = "Diagnostics error: $($_.Exception.Message)"
        }
    } else {
        Start-WorkerAction 'Diagnostics'
    }
})
$c.UpdateCheck.Add_Click({ Start-WorkerAction 'UpdateCheck' })
$c.UninstallBtn.Add_Click({
    $confirm = [Windows.MessageBox]::Show(
        "Remove KFVRGameplay.u and optional KFVRLocalHands.u / KFVRLocalWeapons.u from KillingFloor\System?`nStock Killing Floor files and saves are untouched.",
        'Uninstall Killing Floor VR',
        [Windows.MessageBoxButton]::YesNo,
        [Windows.MessageBoxImage]::Question
    )
    if ($confirm -eq [Windows.MessageBoxResult]::Yes) { Start-WorkerAction 'Uninstall' }
})
$c.Logs.Add_Click({
    Ensure-KfvrDirs $layout
    Start-Process explorer.exe -ArgumentList ('"' + $layout.LogDir + '"')
})
$c.ShortcutBtn.Add_Click({
    try {
        $lnk = New-KfvrDesktopShortcut -Layout $layout -GameDir $settings.game_dir
        $c.Status.Text = "Created Desktop shortcut:`r`n$lnk"
    } catch {
        $c.Status.Text = "Could not create shortcut: $($_.Exception.Message)"
    }
})

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(350)
$timer.Add_Tick({
    try {
        # Check silent background GitHub release check
        if ($script:bgUpdateProc -and $script:bgUpdateProc.HasExited) {
            try {
                $rawJson = ($script:bgUpdateOut.GetAwaiter().GetResult()).Trim()
                if ($rawJson -and $rawJson.StartsWith('{')) {
                    $uInfo = $rawJson | ConvertFrom-Json
                    $script:updateTag = [string]$uInfo.LatestTag
                    $script:updateUrl = [string]$uInfo.Url
                    $script:updateDownloadUrl = [string]$uInfo.DownloadUrl
                    $sizeTxt = if ($uInfo.AssetSizeMb -and [double]$uInfo.AssetSizeMb -gt 0) { " ($($uInfo.AssetSizeMb) MB)" } else { '' }
                    $c.UpdateBanner.Background = [Windows.Media.BrushConverter]::new().ConvertFromString('#3B191C')
                    $c.UpdateBanner.BorderBrush = [Windows.Media.BrushConverter]::new().ConvertFromString('#DC383C')
                    $c.UpdateBannerText.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#FFE3B3')
                    $c.InstallUpdateBtn.Visibility = [Windows.Visibility]::Visible
                    $c.OpenUpdateBtn.Visibility = [Windows.Visibility]::Visible
                    $c.UpdateBannerText.Text = "New update available: $($script:updateTag)$sizeTxt (installed: $($layout.Version))"
                    $c.UpdateBanner.Visibility = [Windows.Visibility]::Visible

                    if (!$SmokeTest -and !$script:updatePrompted -and !$script:job) {
                        $script:updatePrompted = $true
                        $canSelf = (Test-KfvrCanSelfUpdate -Layout $layout) -and [bool]$script:updateDownloadUrl
                        if ($canSelf -and $settings.auto_install_updates) {
                            $c.Status.Text = "Auto-installing $($script:updateTag)..."
                            Start-WorkerAction 'SelfUpdate'
                        } elseif ($canSelf) {
                            $notesBlock = if ($uInfo.Summary) { "`n`nHighlights:`n$($uInfo.Summary)" } else { '' }
                            $prompt = "A new Killing Floor VR update is available!`n`nInstalled: $($layout.Version)`nLatest: $($script:updateTag)$sizeTxt$notesBlock`n`nInstall in place now and restart the launcher?`n(Updates directly inside this folder — no extra ZIPs in Downloads!)"
                            $ask = [Windows.MessageBox]::Show($prompt, "Killing Floor VR Update Available ($($script:updateTag))", [Windows.MessageBoxButton]::YesNo, [Windows.MessageBoxImage]::Information)
                            if ($ask -eq [Windows.MessageBoxResult]::Yes) {
                                Start-WorkerAction 'SelfUpdate'
                            }
                        }
                    }
                }
            } catch {}
            $script:bgUpdateProc.Dispose()
            $script:bgUpdateProc = $null
            $script:bgUpdateOut  = $null
        }

        $opPath = Join-Path $layout.DataDir 'operation.json'
        $lastState = $null
        if (Test-Path -LiteralPath $opPath) {
            try {
                $op = Get-Content -LiteralPath $opPath -Raw | ConvertFrom-Json
                if (!$script:jobStarted -or [DateTimeOffset]::Parse($op.utc).UtcDateTime -ge $script:jobStarted.AddSeconds(-1)) {
                    $c.Status.Text = $op.message
                    $lastState = $op
                }
            } catch {}
        }
        if ($script:job -and $script:job.HasExited) {
            $out = $script:stdoutTask.GetAwaiter().GetResult()
            $err = $script:stderrTask.GetAwaiter().GetResult()
            $logBody = $out + [Environment]::NewLine + $err
            if ($logBody.Length -gt 262144) { $logBody = $logBody.Substring($logBody.Length - 262144) }
            [IO.File]::WriteAllText((Join-Path $layout.LogDir 'launcher-last.log'), $logBody, (New-Object Text.UTF8Encoding($false)))

            $exitCode = $script:job.ExitCode
            $doneAction = $script:jobAction
            $script:job.Dispose()
            $script:job = $null
            $script:jobAction = ''
            Set-UiBusy $false

            # Re-sync any headset changes made during Launch or hands status after BuildHands/Uninstall
            if ($doneAction -in @('Launch','BuildHands','Uninstall','Repair')) {
                $settings = Read-KfvrSettings -Layout $layout
                Load-SettingsToUi
            }

            if ($doneAction -eq 'Diagnostics' -and $exitCode -eq 0 -and !$SmokeTest) {
                $zipLine = ($out -split "`r?`n" | Where-Object { $_ -like '*.zip' } | Select-Object -Last 1)
                if ($zipLine -and (Test-Path -LiteralPath $zipLine.Trim())) {
                    try { [Windows.Clipboard]::SetText($zipLine.Trim()) } catch {}
                    Start-Process explorer.exe -ArgumentList ('/select,"' + $zipLine.Trim() + '"')
                }
            } elseif ($doneAction -eq 'SelfUpdate' -and $exitCode -eq 0 -and $lastState -and $lastState.state -eq 'update_ready') {
                # Staged update verified! Spawn detached applier, close this launcher to release mutex, and auto-relaunch updated version!
                Start-KfvrApplyStagedUpdate -Layout $layout -ParentPid $PID
                $window.Close()
                return
            } elseif ($doneAction -eq 'UpdateCheck' -and $lastState -and $lastState.state -eq 'update_available' -and !$SmokeTest) {
                $url = ($lastState.message -split "`r?`n" | Where-Object { $_ -like 'https://*' } | Select-Object -First 1)
                if ($url) { $script:updateUrl = $url }
                if (Test-KfvrCanSelfUpdate -Layout $layout) {
                    $ask = [Windows.MessageBox]::Show("$($lastState.message)`n`nInstall this update in place now and restart the launcher?`n(Nothing will be saved to Downloads; your settings & hands stay intact.)", 'Update Available', [Windows.MessageBoxButton]::YesNo, [Windows.MessageBoxImage]::Information)
                    if ($ask -eq [Windows.MessageBoxResult]::Yes) { Start-WorkerAction 'SelfUpdate' }
                } elseif ($url) {
                    $ask = [Windows.MessageBox]::Show("$($lastState.message)`n`nOpen release page in your browser?", 'Update Available', [Windows.MessageBoxButton]::YesNo, [Windows.MessageBoxImage]::Information)
                    if ($ask -eq [Windows.MessageBoxResult]::Yes) { Start-Process $url }
                }
            } elseif ($exitCode -ne 0 -and $err) {
                if ($c.Status.Text -notmatch 'Bug report') {
                    $c.Status.Text = "$($c.Status.Text)`r`n(Full output saved in Open logs -> launcher-last.log)"
                }
            }
        }
    } catch {
        $c.Status.Text = $_.Exception.Message
    }
})

$window.Add_ContentRendered({
    # Clean up any tiny leftover update_stage helper from a completed in-place update
    $oldStage = Join-Path $layout.DataDir 'update_stage'
    if (Test-Path -LiteralPath $oldStage) {
        Remove-Item -LiteralPath $oldStage -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($JustUpdated) {
        $c.UpdateBanner.Background = [Windows.Media.BrushConverter]::new().ConvertFromString('#143524')
        $c.UpdateBanner.BorderBrush = [Windows.Media.BrushConverter]::new().ConvertFromString('#38C172')
        $c.UpdateBannerText.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#C8F7DC')
        $c.InstallUpdateBtn.Visibility = [Windows.Visibility]::Collapsed
        $c.OpenUpdateBtn.Visibility = [Windows.Visibility]::Collapsed
        $c.UpdateBannerText.Text = "Updated in place to $JustUpdated! Settings, profile, and native KF1 hands preserved."
        $c.UpdateBanner.Visibility = [Windows.Visibility]::Visible
        $c.Status.Text = "Successfully updated Killing Floor VR to $JustUpdated. Ready to launch!"
    }
    if (!$SmokeTest) {
        if (!$settings.setup_completed) {
            $null = Show-KfvrSetupWizard -OwnerWindow $window -SettingsObj $settings
            Save-KfvrSettings -Layout $layout -Settings $settings
            Load-SettingsToUi
        }
        Start-SilentUpdateCheck
    }
})

$window.Add_Closed({
    $timer.Stop()
    if ($script:bgUpdateProc) { try { $script:bgUpdateProc.Dispose() } catch {} }
})
$window.Add_Closing({
    param($sender, $e)
    if ($script:job -and !$script:job.HasExited) {
        $e.Cancel = $true
        $window.WindowState = 'Minimized'
    }
})

try {
    if ($SmokeTest) {
        $window.Show()
        $window.UpdateLayout()
        if ($SmokeAction) {
            Start-WorkerAction $SmokeAction
            $timer.Start()
            $until = [DateTime]::UtcNow.AddSeconds(30)
            while ($script:job -and [DateTime]::UtcNow -lt $until) {
                $null = $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
                Start-Sleep -Milliseconds 100
            }
            if ($script:job) { throw 'Launcher smoke worker timed out.' }
            $null = $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            Write-Output ('Smoke status: ' + $c.Status.Text)
        }
        if ($PreviewPath) {
            $window.UpdateLayout()
            $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$window.ActualWidth, [int]$window.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
            $bmp.Render($window)
            $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
            $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
            $fs = [IO.File]::Create($PreviewPath)
            try { $enc.Save($fs) } finally { $fs.Dispose() }
        }
        $window.Close()
        Write-Output 'KFVR Launcher UI smoke check passed.'
    } else {
        $timer.Start()
        $null = $window.ShowDialog()
    }
} finally {
    if ($ownsMutex) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
