[CmdletBinding()]
param(
    [string]$RootDir = '',
    [switch]$SmokeTest,
    [string]$PreviewPath = '',
    [ValidateSet('','Validate','Stop')][string]$SmokeAction = ''
)
$ErrorActionPreference = 'Stop'

if ([Threading.Thread]::CurrentThread.ApartmentState -ne [Threading.ApartmentState]::STA) {
    $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $reArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', $PSCommandPath)
    if ($RootDir)     { $reArgs += @('-RootDir', $RootDir) }
    if ($SmokeTest)   { $reArgs += '-SmokeTest' }
    if ($PreviewPath) { $reArgs += @('-PreviewPath', $PreviewPath) }
    if ($SmokeAction) { $reArgs += @('-SmokeAction', $SmokeAction) }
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

[xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Killing Floor 1 — VR Launcher" Width="820" Height="750" MinWidth="760" MinHeight="690"
        WindowStartupLocation="CenterScreen" Background="#14171A" Foreground="#EDF0F2"
        FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#2A3036"/>
      <Setter Property="Foreground" Value="#EEF1F3"/>
      <Setter Property="Padding" Value="14,9"/>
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
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bg" Property="Opacity" Value="0.85"/></Trigger>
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
  </Window.Resources>

  <Grid Margin="26,22">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <StackPanel Grid.Row="0" Margin="0,0,0,14">
      <TextBlock Text="HORZINE BIOTECH  /  OPENXR NATIVE VR" Foreground="#DC383C" FontSize="11" FontWeight="Bold"/>
      <DockPanel LastChildFill="False" Margin="0,4,0,0">
        <TextBlock Text="KILLING FLOOR" FontSize="34" FontWeight="Black" Foreground="#F4F6F8"/>
        <TextBlock Text=" VR" FontSize="34" FontWeight="Light" Foreground="#DC383C"/>
      </DockPanel>
      <TextBlock x:Name="BuildLabel" Margin="0,4,0,0" Foreground="#92A0AA" FontSize="12"/>
    </StackPanel>

    <!-- Game Folder Card -->
    <Border Grid.Row="1" Background="#1D2227" Padding="14,11" CornerRadius="4" Margin="0,0,0,12">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0" VerticalAlignment="Center">
          <TextBlock Text="KILLING FLOOR 1 INSTALL FOLDER" Foreground="#DC383C" FontSize="10" FontWeight="Bold"/>
          <TextBlock x:Name="GameDirText" Text="(not detected)" Foreground="#DCE2E7" Margin="0,3,12,0" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
        <Button x:Name="BrowseGame" Grid.Column="1" Content="Choose folder..." Margin="0" VerticalAlignment="Center"/>
      </Grid>
    </Border>

    <!-- Primary Launch Button -->
    <StackPanel Grid.Row="2" Margin="0,0,0,12">
      <Button x:Name="Launch" Content="LAUNCH KILLING FLOOR IN VR" FontWeight="Bold" FontSize="16"
              Background="#C8282C" Foreground="#FFFFFF" Padding="20,15" Margin="0" HorizontalAlignment="Stretch"/>
    </StackPanel>

    <!-- Session Options Card -->
    <Border Grid.Row="3" Background="#1D2227" Padding="14,12" CornerRadius="4" Margin="0,0,0,12">
      <StackPanel>
        <TextBlock Text="SESSION &amp; HEADSET OPTIONS" Foreground="#DC383C" FontSize="10" FontWeight="Bold" Margin="0,0,0,8"/>
        <Grid Margin="0,0,0,10">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="1.2*"/>
            <ColumnDefinition Width="12"/>
            <ColumnDefinition Width="1.1*"/>
            <ColumnDefinition Width="12"/>
            <ColumnDefinition Width="0.9*"/>
          </Grid.ColumnDefinitions>
          <StackPanel Grid.Column="0">
            <TextBlock Text="Start Mode" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
            <ComboBox x:Name="ModeBox"/>
          </StackPanel>
          <StackPanel Grid.Column="2">
            <TextBlock Text="Map (Direct / Sandbox / Co-op)" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
            <ComboBox x:Name="MapBox"/>
          </StackPanel>
          <StackPanel Grid.Column="4">
            <TextBlock Text="Difficulty" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
            <ComboBox x:Name="DiffBox"/>
          </StackPanel>
        </Grid>

        <Grid Margin="0,0,0,10">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="12"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <StackPanel Grid.Column="0">
            <TextBlock Text="OpenXR Runtime" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
            <ComboBox x:Name="RuntimeBox"/>
          </StackPanel>
          <StackPanel Grid.Column="2">
            <TextBlock Text="Render Scale (auto-clamped to bridge limit)" Foreground="#9AA6B0" FontSize="11" Margin="0,0,0,3"/>
            <ComboBox x:Name="ScaleBox"/>
          </StackPanel>
        </Grid>

        <WrapPanel Margin="0,2,0,0">
          <CheckBox x:Name="PhysReloads" Content="Physical reloads"/>
          <CheckBox x:Name="SmoothTurn" Content="Smooth turn"/>
          <CheckBox x:Name="CpuFallback" Content="CPU fallback (compat)"/>
          <CheckBox x:Name="NoMirror" Content="Disable desktop mirror"/>
        </WrapPanel>
      </StackPanel>
    </Border>

    <!-- Action Bar -->
    <WrapPanel Grid.Row="4" Margin="0,0,0,12">
      <Button x:Name="Validate" Content="Check setup"/>
      <Button x:Name="Stop" Content="Stop VR"/>
      <Button x:Name="Diagnostics" Content="Save diagnostics"/>
      <Button x:Name="Logs" Content="Open logs"/>
    </WrapPanel>

    <!-- Live Status & Output Card -->
    <Border Grid.Row="5" Background="#1D2227" Padding="14,12" CornerRadius="4" Margin="0,0,0,12">
      <Grid>
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <TextBlock Text="STATUS &amp; PREFLIGHT" Foreground="#DC383C" FontSize="10" FontWeight="Bold"/>
        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,7,0,8">
          <TextBlock x:Name="Status" Text="Connect your VR headset (Virtual Desktop / Quest Link / SteamVR), then click Check setup or Launch."
                     TextWrapping="Wrap" Foreground="#DDE3E8" FontFamily="Consolas" FontSize="12"/>
        </ScrollViewer>
        <ProgressBar x:Name="Progress" Grid.Row="2" Height="3" Foreground="#DC383C" Background="#2A3036" IsIndeterminate="False" BorderThickness="0"/>
      </Grid>
    </Border>

    <!-- Footer Bar -->
    <DockPanel Grid.Row="6">
      <WrapPanel DockPanel.Dock="Left">
        <Button x:Name="UpdateCheck" Content="Check for updates"/>
        <Button x:Name="ShortcutBtn" Content="Add desktop shortcut"/>
        <Button x:Name="UninstallBtn" Content="Uninstall mod"/>
      </WrapPanel>
      <CheckBox x:Name="Prerelease" Content="Include preview builds" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="8,0,0,0" FontSize="12"/>
    </DockPanel>
  </Grid>
</Window>
'@

$reader = New-Object Xml.XmlNodeReader($markup)
$window = [Windows.Markup.XamlReader]::Load($reader)

$c = @{}
foreach ($n in @('BuildLabel','GameDirText','BrowseGame','Launch','ModeBox','MapBox','DiffBox','RuntimeBox','ScaleBox','PhysReloads','SmoothTurn','CpuFallback','NoMirror','Validate','Stop','Diagnostics','Logs','Status','Progress','UpdateCheck','ShortcutBtn','UninstallBtn','Prerelease')) {
    $c[$n] = $window.FindName($n)
}

$modeLabel = if ($layout.IsRelease) { 'Plug-and-Play Runtime' } else { 'Dev Checkout' }
$c.BuildLabel.Text = "$modeLabel  •  $($layout.Version)  •  Never modifies stock KF1 files or INIs"
$c.GameDirText.Text = if ($settings.game_dir) { $settings.game_dir } else { '(Not found — click Choose folder...)' }

$modes = @(
    @{ Id = 'menu';    Label = '3D Safe-Room Menu (Default)' },
    @{ Id = 'direct';  Label = 'Direct Solo Match' },
    @{ Id = 'sandbox'; Label = 'Sandbox (God Mode, No Zeds)' },
    @{ Id = 'listen';  Label = 'Host Co-op Server (Listen)' }
)
foreach ($m in $modes) { $c.ModeBox.Items.Add($m.Label) | Out-Null }
$modeIdx = 0
for ($i = 0; $i -lt $modes.Count; $i++) { if ($modes[$i].Id -eq $settings.start_mode) { $modeIdx = $i } }
$c.ModeBox.SelectedIndex = $modeIdx

$maps = @('KF-Offices','KF-BioticsLab','KF-WestLondon','KF-Farm','KF-Manor','KF-Foundry','KF-Bedlam','KF-Wyre','KF-Hospitalhorrors','KF-MountainPass')
foreach ($mp in $maps) { $c.MapBox.Items.Add($mp) | Out-Null }
$mapIdx = [Array]::IndexOf($maps, [string]$settings.map)
$c.MapBox.SelectedIndex = if ($mapIdx -ge 0) { $mapIdx } else { 0 }

$diffs = @(
    @{ Val = 1; Label = 'Beginner' },
    @{ Val = 2; Label = 'Normal' },
    @{ Val = 4; Label = 'Hard' },
    @{ Val = 5; Label = 'Suicidal' },
    @{ Val = 7; Label = 'Hell on Earth' }
)
foreach ($d in $diffs) { $c.DiffBox.Items.Add($d.Label) | Out-Null }
$diffIdx = 1
for ($i = 0; $i -lt $diffs.Count; $i++) { if ($diffs[$i].Val -eq [int]$settings.difficulty) { $diffIdx = $i } }
$c.DiffBox.SelectedIndex = $diffIdx

$runtimes = @(
    @{ Id = 'Auto';    Label = 'Auto (VDXR -> SteamVR -> Oculus)' },
    @{ Id = 'SteamVR'; Label = 'Force SteamVR / Steam Link' },
    @{ Id = 'Oculus';  Label = 'Force Meta Quest Link (Oculus)' }
)
foreach ($r in $runtimes) { $c.RuntimeBox.Items.Add($r.Label) | Out-Null }
$rtIdx = 0
for ($i = 0; $i -lt $runtimes.Count; $i++) { if ($runtimes[$i].Id -eq $settings.runtime) { $rtIdx = $i } }
$c.RuntimeBox.SelectedIndex = $rtIdx

$scales = @(
    @{ Val = 100; Label = '100% (Native / Auto-fit)' },
    @{ Val = 90;  Label = '90%' },
    @{ Val = 85;  Label = '85%' },
    @{ Val = 75;  Label = '75% (High FPS)' },
    @{ Val = 60;  Label = '60% (Performance)' }
)
foreach ($sc in $scales) { $c.ScaleBox.Items.Add($sc.Label) | Out-Null }
$scIdx = 0
for ($i = 0; $i -lt $scales.Count; $i++) { if ($scales[$i].Val -eq [int]$settings.scale) { $scIdx = $i } }
$c.ScaleBox.SelectedIndex = $scIdx

$c.PhysReloads.IsChecked = [bool]$settings.physical_reloads
$c.SmoothTurn.IsChecked  = [bool]$settings.smooth_turn
$c.CpuFallback.IsChecked = [bool]$settings.cpu_fallback
$c.NoMirror.IsChecked    = [bool]$settings.no_mirror
$c.Prerelease.IsChecked  = [bool]$settings.prerelease

function Sync-UiToSettings {
    $selMode = $modes[[Math]::Max(0, $c.ModeBox.SelectedIndex)].Id
    $settings.start_mode       = $selMode
    $settings.map              = $maps[[Math]::Max(0, $c.MapBox.SelectedIndex)]
    $settings.difficulty       = $diffs[[Math]::Max(0, $c.DiffBox.SelectedIndex)].Val
    $settings.runtime          = $runtimes[[Math]::Max(0, $c.RuntimeBox.SelectedIndex)].Id
    $settings.scale            = $scales[[Math]::Max(0, $c.ScaleBox.SelectedIndex)].Val
    $settings.physical_reloads = [bool]$c.PhysReloads.IsChecked
    $settings.smooth_turn      = [bool]$c.SmoothTurn.IsChecked
    $settings.cpu_fallback     = [bool]$c.CpuFallback.IsChecked
    $settings.no_mirror        = [bool]$c.NoMirror.IsChecked
    $settings.prerelease       = [bool]$c.Prerelease.IsChecked
    $c.MapBox.IsEnabled        = ($selMode -ne 'menu')
    Save-KfvrSettings -Layout $layout -Settings $settings
}
$c.MapBox.IsEnabled = ($settings.start_mode -ne 'menu')

foreach ($box in @($c.ModeBox, $c.MapBox, $c.DiffBox, $c.RuntimeBox, $c.ScaleBox)) {
    $box.Add_SelectionChanged({ Sync-UiToSettings })
}
foreach ($chk in @($c.PhysReloads, $c.SmoothTurn, $c.CpuFallback, $c.NoMirror, $c.Prerelease)) {
    $chk.Add_Click({ Sync-UiToSettings })
}

$script:job = $null
$script:jobAction = ''
$script:jobStarted = $null
$script:stdoutTask = $null
$script:stderrTask = $null
$busyButtons = @('Launch','Validate','UpdateCheck','UninstallBtn','BrowseGame')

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
        Save-KfvrSettings -Layout $layout -Settings $settings
        Start-WorkerAction 'Validate'
    }
})

$c.Launch.Add_Click({ Start-WorkerAction 'Launch' })
$c.Validate.Add_Click({ Start-WorkerAction 'Validate' })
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
            $c.Status.Text = "Saved diagnostics archive:`r`n$zip`r`nAttach this ZIP when reporting issues on Discord or GitHub."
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
        "Remove KFVRGameplay.u from KillingFloor\System?`nStock Killing Floor files and saves are untouched.",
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

            if ($doneAction -eq 'Diagnostics' -and $exitCode -eq 0 -and !$SmokeTest) {
                $zipLine = ($out -split "`r?`n" | Where-Object { $_ -like '*.zip' } | Select-Object -Last 1)
                if ($zipLine -and (Test-Path -LiteralPath $zipLine.Trim())) {
                    Start-Process explorer.exe -ArgumentList ('/select,"' + $zipLine.Trim() + '"')
                }
            } elseif ($doneAction -eq 'UpdateCheck' -and $lastState -and $lastState.state -eq 'update_available' -and !$SmokeTest) {
                $url = ($lastState.message -split "`r?`n" | Where-Object { $_ -like 'https://*' } | Select-Object -First 1)
                if ($url) {
                    $ask = [Windows.MessageBox]::Show("$($lastState.message)`n`nOpen release page in your browser?", 'Update Available', [Windows.MessageBoxButton]::YesNo, [Windows.MessageBoxImage]::Information)
                    if ($ask -eq [Windows.MessageBoxResult]::Yes) { Start-Process $url }
                }
            } elseif ($exitCode -ne 0 -and $err) {
                if ($c.Status.Text -notmatch 'Save diagnostics') {
                    $c.Status.Text = "$($c.Status.Text)`r`n(Full output saved in Open logs -> launcher-last.log)"
                }
            }
        }
    } catch {
        $c.Status.Text = $_.Exception.Message
    }
})

$window.Add_Closed({ $timer.Stop() })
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
