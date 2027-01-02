[CmdletBinding()]
param(
    [string]$Version = 'v0.2.62-preview',
    [string]$OutputDir = ''
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
if (!$OutputDir) { $OutputDir = Join-Path $root 'local\release' }
$stageDir = Join-Path $OutputDir "KillingFloor-VR-$Version"
$zipPath = Join-Path $OutputDir "KillingFloor-VR-$Version-win.zip"

$files = @(
    @{ Src = (Join-Path $root 'build\launcher\KFVR-Launcher.exe'); Dst = 'KFVR-Launcher.exe' },
    @{ Src = (Join-Path $root 'build\x86\KFVRLaunch.exe'); Dst = 'bin\x86\KFVRLaunch.exe' },
    @{ Src = (Join-Path $root 'build\x86\KFVRRuntime.dll'); Dst = 'bin\x86\KFVRRuntime.dll' },
    @{ Src = (Join-Path $root 'build\x64\KFVRXrHost.exe'); Dst = 'bin\x64\KFVRXrHost.exe' },
    @{ Src = (Join-Path $root 'build\x64\runtime\openxr\win64\openxr_loader.dll'); Dst = 'bin\x64\runtime\openxr\win64\openxr_loader.dll' },
    @{ Src = (Join-Path $root 'build\unrealscript\KFVRNetCrossplay.u'); Dst = 'package\KFVRNetCrossplay.u' },
    @{ Src = (Join-Path $root 'build\unrealscript\KFVRGameplay.u'); Dst = 'package\KFVRGameplay.u' },
    @{ Src = (Join-Path $root 'launcher\KFVR-Core.ps1'); Dst = 'launcher\KFVR-Core.ps1' },
    @{ Src = (Join-Path $root 'launcher\KFVR-Worker.ps1'); Dst = 'launcher\KFVR-Worker.ps1' },
    @{ Src = (Join-Path $root 'launcher\KFVR-Launcher.ps1'); Dst = 'launcher\KFVR-Launcher.ps1' },
    @{ Src = (Join-Path $root 'KFVR-Launcher.bat'); Dst = 'KFVR-Launcher.bat' },
    @{ Src = (Join-Path $root 'tools\Start-KFVR-DedicatedServer.bat'); Dst = 'Start-KFVR-DedicatedServer.bat' },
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
    [ValidatePattern('^[^?"<>|*\r\n\t ]+$')][string]$Map = 'KF-Offices',
    [ValidateRange(1,7)][int]$Difficulty = 2,
    [ValidateRange(25,100)][int]$Scale = 100,
    [ValidateRange(0,100)][int]$CasSharpness = 50,
    [ValidateRange(15,90)][int]$SnapDegrees = 30,
    [ValidateRange(60,240)][int]$MaxFps = 144,
    [switch]$PhysicalReloads,
    [switch]$Menu,
    [switch]$Sandbox,
    [switch]$Listen,
    [switch]$Desktop,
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
    $settings.start_mode    = 'join'
    $settings.join_target   = $Server
    $settings.desktop_mode  = [bool]$Desktop
    $settings.runtime       = $Runtime
    $settings.scale         = $Scale
    $settings.cas_sharpness = $CasSharpness
    $settings.snap_degrees  = $SnapDegrees
    $settings.max_fps       = $MaxFps
    $settings.smooth_turn   = [bool]$SmoothTurn
    $settings.cpu_fallback  = [bool]$CpuFallback
    $settings.no_mirror     = [bool]$NoMirror
    Invoke-KfvrLaunch -Layout $layout -Settings $settings
    return
}

$settings.start_mode       = if ($Menu) { 'menu' } elseif ($Sandbox) { 'sandbox' } elseif ($Listen) { 'listen' } else { 'direct' }
$settings.map              = $Map
$settings.difficulty       = $Difficulty
$settings.runtime          = $Runtime
$settings.scale            = $Scale
$settings.cas_sharpness    = $CasSharpness
$settings.snap_degrees     = $SnapDegrees
$settings.max_fps          = $MaxFps
$settings.physical_reloads = [bool]$PhysicalReloads
$settings.smooth_turn      = [bool]$SmoothTurn
$settings.cpu_fallback     = [bool]$CpuFallback
$settings.no_mirror        = [bool]$NoMirror
$settings.desktop_mode     = [bool]$Desktop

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

HOW TO PLAY (NATIVE C# DESKTOP LAUNCHER - RECOMMENDED)
1. Extract this ENTIRE zip once to a permanent folder (e.g. C:\KFVR). Your settings live in %LOCALAPPDATA%\KFVR and future updates install automatically in place!
2. Connect your VR headset (Virtual Desktop / Quest Link / SteamVR) — or toggle Desktop Companion mode to play flat-screen alongside VR friends.
3. Double-click KFVR-Launcher.exe! (No blank CMD prompt, custom horror KFVR icon, zero Python dependency!)
   - Built-in Auto-Updater: notifies you on launch whenever a new version drops and updates in place with 1 click (zero extra ZIPs in your Downloads folder!)
   - First launch runs a short Setup Wizard (hand, posture, turning, reloads, AMD CAS graphics)
   - Click LAUNCH KILLING FLOOR IN VR (or Host Co-op / Join Friend with copy-pasteable KFVR1: join codes)
   - VR + FLATSCREEN CROSSPLAY: Vanilla flatscreen Steam friends need ZERO mod install! When they join your Host Co-op server or Dedicated Server (Start-KFVR-DedicatedServer.bat), UE2.5 auto-streams ONLY the tiny KFVRNetCrossplay.u package (~201 KB, downloads in seconds!) so flat friends play 100% stock mouse/keyboard while seeing VR teammates' full-body IK, 30 finger bones, spine lean, and aiming live!
   - Click Repair after crash if KF1 ever closed unexpectedly
   - Click Bug report ZIP to drop an anonymized diagnostics archive onto your Desktop for Discord/GitHub
   - Optional: under Graphics & Tools, click Build KF1 hands & 360° guns... (requires ONLY Steam's free Killing Floor SDK — ZERO Python, ZERO umodel.exe!) to build native Killing Floor hands for all 56 playable character skins (KFVRLocalHands.u, 1.18x hands + 1.00x forearms) AND solid 360-degree repaired VR meshes for all 9 incomplete stock viewmodels (KFVRLocalWeapons.u) directly from your own Steam install!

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
- Right Trigger: Fire (or Right gun when dual wielding) | Left Trigger: Left gun fire (when dual wielding) or Alt-fire (medic darts, M203, both shotgun barrels, heavy melee)
- Physical Manual Reloads (ALL KF1 Firearms when Physical Reloads = ON):
  * Magazine/Drum/Canister guns (9mm, Deagle, MK23, Bullpup, SCAR, HSG-1/KSG, AK47, M4, M4203, M7A3, M14, AA12, MP7, MP5, Kriss, MAC10, FAL, MKb42, Thompson, NailGun, FlameThrower, etc.): Press B (or grip & pull the mag out) -> grab a fresh 3D magazine from your visible Chest Ammo Pouch (Left Grip) -> physically insert into the magwell -> on empty reload, physically grip & pull the slide / charging handle / bolt / pump rearward (or press B for bolt release)!
  * Break-Action & Revolvers (BoomStick, M79, M32, .44 Magnum, Flare Revolver): Press B (or on .44 Magnum, HOLD Right B + flick wrist sideways) to swing open -> tilt up to dump spent brass -> grab rounds (or 6-round SpeedLoader on .44 Magnum) from chest pouch -> insert -> flick wrist shut!
  * Lever Action & Tube Shotguns (Winchester, Shotgun, Benelli, TrenchGun): Grab shells from chest pouch & insert into loading port -> flick wrist downward after every shot on Winchester, or pull your offhand back & forward directly while holding the two-handed foregrip after every shot on Pump/Trench Shotguns (or press B for sequential feed, interruptible anytime by firing)!
  * Scoped Bolt-Action Rifles & Crossbow (Single Piston Longmusket, M99 AMR, Crossbow): Crossbow & M99 feature true 3D magnified PiP scopes when raised to your eye! Pull Crossbow drawstring back then seat bolt; pull Longmusket/M99 bolt back, insert .50 BMG round on M99, and physically push the bolt FORWARD to lock before firing!
  * Single-Shot Launchers (Crossbuzzsaw, LAW, SeekerSix): Grab sawblade/rocket from chest pouch -> seat into breech/rail!
  * Dual Wielding (9mm, Deagles, MK23s, .44 Magnums, Flare Revolvers): Independent Left & Right hand tracking, independent per-hand ammo counts drawing from your shared reserve pool, and per-hand reloads (dip either gun to your hip, tap chest pouch with Grip, or press B) with pistol mag/slide or revolver cylinder animations!
  * Want one-button reloads instead? Toggle Physical Reloads: OFF in VR Settings (2/3) to use B-button reload on all weapons!
- Right Grip: Holster / draw from hip, chest, and shoulder slots
- Left Grip: Two-hand pistol & rifle grip, grab magazine/shells from the visible chest ammo pouch, rack slide, pull rifle mags, grab chest Syringe or Frag grenade without dropping your gun, push/pull doors, toggle headlamp/flashlight at your left temple, or clench fist to punch Zeds!
- Offhand Utility: Grab chest Syringe with Left Grip -> jab chest/arm or press Left Trigger to heal; grab Frag grenade with Left Grip -> press Left Trigger to pop pin, release Left Grip to throw (with velocity boost & subtle Zed aim assist)!
- Fist Punching & Weapon Bashing: Clench any free hand (Grip) and punch Zeds, or swing/shove any firearm at close range to bash and stagger Zeds when dry or swarmed!
- Trader Armory: Stand inside the open Trader room and pull Trigger (or press Right A) to open; click any Perk Class tab (SHARP/COMM/SUPP/MEDIC/ZERK/FIRE/DEMO/OFF/EQUIP) and pull Trigger with the crimson 3D laser pointer to buy/sell/sell both/close!
- Right A: Use | Right B: Reload / eject mag / release locked pistol slide / open break-action or cylinder
- Left X: Cycle weapon | Left Y: Toggle physical reloads | Left Menu: Open / Close 3D Pause & Testing Cheats Menu (God Mode, Infinite Ammo, Infinite Dosh, Enemies Ignore You, Open Trader Anywhere, Spawn Shooting Targets) | Left Temple + Left Grip (or Wrist PDA LITE): Toggle flashlight / headlamp
- West London Church Hub: Default Main Menu spawns you inside the KF-WestLondon Church facing the fixed Altar Menu with locked exit doors, a permanently open FREE Trader for zero-stakes weapon testing, a permanent 3D Rig Editor alcove in the left stained-glass corridor, a Firing Range target in the right corridor, and full Co-op Hub Lobby Ready-Up + Host Force Start!
- Custom, Steam Workshop & Objective (KFO-*) Maps: Automatically discovers all installed custom .rom maps (including non-KF-* names and bracketed names like KF-Resident_Evel_4_[Village]), auto-syncs subscribed Steam Workshop maps in the Church Hub, adds ALL / CUSTOM / REFRESH filter pills to the 3D VR Map Gallery, and automatically routes KFO-* Objective maps to KFStoryGameInfo!
- Physical Wrist PDA: Strapped to your left forearm — glance at your wrist for HP, Armor, Dosh, Ammo, Wave, and Live Next Trader Compass; holster your gun and extend your right index finger to poke MENU, PERK, DOSH, LITE, or RIG!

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
