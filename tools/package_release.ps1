[CmdletBinding()]
param(
    [string]$Version = 'v0.2.2-preview',
    [string]$OutputDir = ''
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
if (!$OutputDir) { $OutputDir = Join-Path $root 'local\release' }
$stageDir = Join-Path $OutputDir "KillingFloor-VR-$Version"
$zipPath = Join-Path $OutputDir "KillingFloor-VR-$Version-win.zip"

$files = @(
    @{ Src = (Join-Path $root 'build\x86\KFVRLaunch.exe'); Dst = 'bin\x86\KFVRLaunch.exe' },
    @{ Src = (Join-Path $root 'build\x86\KFVRRuntime.dll'); Dst = 'bin\x86\KFVRRuntime.dll' },
    @{ Src = (Join-Path $root 'build\x64\KFVRXrHost.exe'); Dst = 'bin\x64\KFVRXrHost.exe' },
    @{ Src = (Join-Path $root 'build\x64\runtime\openxr\win64\openxr_loader.dll'); Dst = 'bin\x64\runtime\openxr\win64\openxr_loader.dll' },
    @{ Src = (Join-Path $root 'build\unrealscript\KFVRGameplay.u'); Dst = 'package\KFVRGameplay.u' },
    @{ Src = (Join-Path $root 'launcher\KFVR-Core.ps1'); Dst = 'launcher\KFVR-Core.ps1' },
    @{ Src = (Join-Path $root 'launcher\KFVR-Worker.ps1'); Dst = 'launcher\KFVR-Worker.ps1' },
    @{ Src = (Join-Path $root 'launcher\KFVR-Launcher.ps1'); Dst = 'launcher\KFVR-Launcher.ps1' },
    @{ Src = (Join-Path $root 'KFVR-Launcher.bat'); Dst = 'KFVR-Launcher.bat' },
    @{ Src = (Join-Path $root 'LICENSE'); Dst = 'LICENSE.txt' },
    @{ Src = (Join-Path $root 'THIRD_PARTY_NOTICES.md'); Dst = 'THIRD_PARTY_NOTICES.txt' }
)

foreach ($f in $files) {
    if (!(Test-Path -LiteralPath $f.Src)) {
        throw "Missing required build artifact: $($f.Src) (build x86, x64, and UnrealScript first)"
    }
}

if (Test-Path -LiteralPath $stageDir) { Remove-Item -LiteralPath $stageDir -Recurse -Force }
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
New-Item -ItemType Directory -Path $stageDir -Force | Out-Null

foreach ($f in $files) {
    $dstPath = Join-Path $stageDir $f.Dst
    $dstParent = Split-Path -Parent $dstPath
    if (!(Test-Path -LiteralPath $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
    Copy-Item -LiteralPath $f.Src -Destination $dstPath -Force
}

# Stamp exact release version into packaged KFVR-Core.ps1
$coreDst = Join-Path $stageDir 'launcher\KFVR-Core.ps1'
$coreText = [IO.File]::ReadAllText($coreDst, [Text.Encoding]::UTF8)
$coreText = [regex]::Replace($coreText, "\`$script:KfvrVersion\s*=\s*'[^']*'", "`$script:KfvrVersion = '$Version'", 1)
[IO.File]::WriteAllText($coreDst, $coreText, (New-Object Text.UTF8Encoding($false)))

$playPs1 = @'
[CmdletBinding()]
param(
    [string]$Game = '',
    [ValidatePattern('^KF-[A-Za-z0-9_-]+$')][string]$Map = 'KF-Offices',
    [ValidateRange(1,7)][int]$Difficulty = 2,
    [ValidateRange(25,100)][int]$Scale = 100,
    [ValidateRange(15,90)][int]$SnapDegrees = 30,
    [ValidateRange(60,240)][int]$MaxFps = 144,
    [switch]$PhysicalReloads,
    [switch]$Menu,
    [switch]$Sandbox,
    [switch]$Listen,
    [string]$Server = '',
    [switch]$SmoothTurn,
    [switch]$CpuFallback,
    [switch]$NoMirror,
    [ValidateSet('Auto','SteamVR','Oculus')][string]$Runtime = 'Auto'
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'launcher\KFVR-Core.ps1')

$layout = Get-KfvrLayout -RootDir $PSScriptRoot
$settings = Read-KfvrSettings -Layout $layout
if ($Game) { $settings.game_dir = $Game }
if (!$settings.game_dir) {
    throw 'Could not auto-detect Killing Floor 1 (Steam). Open KFVR-Launcher.bat to choose your folder, or pass -Game "C:\Path\To\KillingFloor".'
}

if ($Server) {
    # Direct multiplayer server join via CLI
    Ensure-KfvrDirs $layout
    $kfGame = [IO.Path]::GetFullPath($settings.game_dir).TrimEnd('\')
    $kfExe = Join-Path $kfGame 'System\KillingFloor.exe'
    if (!(Test-Path -LiteralPath $kfExe)) { throw "KillingFloor.exe not found under $kfGame" }
    Stop-Process -Name KFVRXrHost -Force -ErrorAction SilentlyContinue
    $probe = Invoke-KfvrXrProbe -XrHostExe $layout.XrHostExe -Runtime $Runtime
    if (!$probe.Ok) { throw 'VR headset not connected. Connect your headset first.' }
    $eff = Resolve-KfvrEffectiveScale -Width ([int]$probe.Json.eye_width) -Height ([int]$probe.Json.eye_height) -RequestedScale $Scale -CpuFallback ([bool]$CpuFallback)
    Copy-Item -LiteralPath $layout.PackageSrc -Destination (Join-Path $kfGame 'System\KFVRGameplay.u') -Force
    $prof = Prepare-KfvrProfile -Layout $layout -GameDir $kfGame -MaxFps $MaxFps
    $launchArgs = @('--game', $kfGame, '--dll', $layout.RuntimeDll, '--host', $layout.XrHostExe, '--url', $Server, '--engine-ini', $prof.EngineIni, '--user-ini', $prof.UserIni, '--log-dir', $layout.LogDir, '--scale', "$($eff.Scale)", '--snap-degrees', "$SnapDegrees")
    if ($SmoothTurn) { $launchArgs += '--smooth-turn' }
    if ($CpuFallback) { $launchArgs += '--cpu' }
    if ($NoMirror) { $launchArgs += '--no-mirror' }
    if ($probe.XrRuntimeEnv) { $env:XR_RUNTIME_JSON = $probe.XrRuntimeEnv }
    & $layout.LauncherExe @launchArgs
    if ($LASTEXITCODE -ne 0) { throw "KFVR exited with code $LASTEXITCODE" }
    return
}

$settings.start_mode       = if ($Menu) { 'menu' } elseif ($Sandbox) { 'sandbox' } elseif ($Listen) { 'listen' } else { 'direct' }
$settings.map              = $Map
$settings.difficulty       = $Difficulty
$settings.runtime          = $Runtime
$settings.scale            = $Scale
$settings.snap_degrees     = $SnapDegrees
$settings.max_fps          = $MaxFps
$settings.physical_reloads = [bool]$PhysicalReloads
$settings.smooth_turn      = [bool]$SmoothTurn
$settings.cpu_fallback     = [bool]$CpuFallback
$settings.no_mirror        = [bool]$NoMirror

Invoke-KfvrLaunch -Layout $layout -Settings $settings
'@

$playBat = @'
@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Play-KFVR.ps1" -Menu -PhysicalReloads %*
if errorlevel 1 (
    echo.
    echo Launch failed. See the error message above, or open KFVR-Launcher.bat and click Save diagnostics.
    pause
)
'@

$uninstallBat = @'
@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". '%~dp0launcher\KFVR-Core.ps1'; $r = @(Uninstall-KfvrMod ''); if ($r.Count -gt 0) { Write-Host ('Removed: ' + ($r -join ', ')) } else { Write-Host 'KFVRGameplay.u not found in detected Steam libraries.' }"
pause
'@

$readmeTxt = @"
Killing Floor 1 VR ($Version) - Plug-and-Play Preview
======================================================
Source: https://github.com/justiceofrip/Kiilling-Floor-VR

REQUIREMENTS
- Original Killing Floor 1 installed on Steam (build 1065; launch it once in flat mode if freshly installed)
- Windows 10 / 11 with a connected OpenXR VR headset (Virtual Desktop / VDXR, Meta Quest Link, or SteamVR / Steam Link)
- Microsoft Visual C++ 2015-2022 Redistributable (x86 + x64) - already installed on most Steam PCs

HOW TO PLAY (DESKTOP LAUNCHER - RECOMMENDED)
1. Extract this ENTIRE zip to a folder (e.g. C:\KFVR).
2. Connect your VR headset (Virtual Desktop / Quest Link / SteamVR).
3. Double-click KFVR-Launcher.bat!
   - Auto-detects your Steam Killing Floor 1 install (or click Choose folder...)
   - Click Check setup to verify KF1 1065 hashes, OpenXR headset, eye resolution, and active overlays
   - Click LAUNCH KILLING FLOOR IN VR (auto-fits high-res Quest 3 / Index resolutions cleanly)
   - Click Add desktop shortcut to place a Killing Floor VR shortcut on your Desktop
   - If anything goes wrong, click Save diagnostics to generate KFVR-diagnostics-*.zip for Discord/GitHub

QUICK CLI LAUNCH
- Double-click Play-KFVR.bat to boot straight into the 3D Safe-Room Menu with Physical Reloads enabled.
- Custom PowerShell options:
    .\Play-KFVR.ps1 -Menu -PhysicalReloads -Scale 85
    .\Play-KFVR.ps1 -Map KF-BioticsLab -Difficulty 2 -PhysicalReloads
    .\Play-KFVR.ps1 -Sandbox -PhysicalReloads
    .\Play-KFVR.ps1 -Listen -PhysicalReloads
    .\Play-KFVR.ps1 -Menu -PhysicalReloads -Runtime SteamVR
    .\Play-KFVR.ps1 -Menu -PhysicalReloads -CpuFallback

CONTROLS
- Left Stick: Move (head-oriented) | Right Stick: Turn (Push Up = Jump, Push Down = Crouch, or crouch IRL)
- Right Trigger: Fire | Left Trigger: Alt-fire (medic darts, M203, both shotgun barrels, heavy melee)
- Right Grip: Holster / draw from hip, chest, and shoulder slots
- Left Grip: Two-hand pistol & rifle grip, grab magazine from lower-left belt pouch, rack slide, pull rifle mags, push/pull doors
- Right A: Use / open 3D Armory Trader | Right B: Reload / eject mag / open break-action or cylinder
- Left X: Cycle weapon | Left Y: Toggle physical reloads | Left Menu: 6DoF weapon flashlight
- Wrist PDA: Raise left wrist and look directly at it to view Wave/Zeds/HP/Ammo and poke MENU/PERK/DOSH/LITE/3RD

UNINSTALL
- Click Uninstall mod inside KFVR-Launcher.bat (or double-click Uninstall-KFVR.bat) and delete this folder.
"@

[IO.File]::WriteAllText((Join-Path $stageDir 'Play-KFVR.ps1'), $playPs1, (New-Object Text.UTF8Encoding($false)))
[IO.File]::WriteAllText((Join-Path $stageDir 'Play-KFVR.bat'), $playBat, [Text.Encoding]::ASCII)
[IO.File]::WriteAllText((Join-Path $stageDir 'Uninstall-KFVR.bat'), $uninstallBat, [Text.Encoding]::ASCII)
[IO.File]::WriteAllText((Join-Path $stageDir 'README.txt'), $readmeTxt, [Text.Encoding]::ASCII)

Compress-Archive -Path (Join-Path $stageDir '*') -DestinationPath $zipPath -CompressionLevel Optimal -Force
$info = Get-Item -LiteralPath $zipPath
Write-Host "Packaged release zip: $($info.FullName) ($([Math]::Round($info.Length / 1MB, 2)) MB)"
