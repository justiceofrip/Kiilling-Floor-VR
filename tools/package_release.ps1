[CmdletBinding()]
param(
    [string]$Version = 'v0.2.0-preview',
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

function Find-KillingFloorInstall {
    $candidates = New-Object System.Collections.Generic.List[string]
    $steamReg = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue).SteamPath
    if ($steamReg) {
        $steamRoot = $steamReg -replace '/', '\'
        $candidates.Add((Join-Path $steamRoot 'steamapps\common\KillingFloor'))
        $vdf = Join-Path $steamRoot 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($line in (Get-Content -LiteralPath $vdf -ErrorAction SilentlyContinue)) {
                if ($line -match '"path"\s+"([^"]+)"') {
                    $lib = $Matches[1] -replace '\\\\', '\'
                    $candidates.Add((Join-Path $lib 'steamapps\common\KillingFloor'))
                }
            }
        }
    }
    foreach ($drive in @('C','D','E','F','G','H')) {
        $candidates.Add("${drive}:\SteamLibrary\steamapps\common\KillingFloor")
        $candidates.Add("${drive}:\Program Files (x86)\Steam\steamapps\common\KillingFloor")
        $candidates.Add("${drive}:\Program Files\Steam\steamapps\common\KillingFloor")
        $candidates.Add("${drive}:\Games\Steam\steamapps\common\KillingFloor")
    }
    foreach ($dir in $candidates) {
        if ($dir -and (Test-Path -LiteralPath (Join-Path $dir 'System\KillingFloor.exe'))) {
            return [IO.Path]::GetFullPath($dir).TrimEnd('\')
        }
    }
    return $null
}

if (!$Game) {
    $Game = Find-KillingFloorInstall
    if (!$Game) {
        throw 'Could not auto-detect Killing Floor 1 (Steam). Re-run with: .\Play-KFVR.ps1 -Game "C:\Path\To\KillingFloor" -Menu -PhysicalReloads'
    }
    Write-Host "Detected Killing Floor 1 at: $Game"
}
$kfGame = [IO.Path]::GetFullPath($Game).TrimEnd('\')
$kfExe = Join-Path $kfGame 'System\KillingFloor.exe'
if (!(Test-Path -LiteralPath $kfExe)) { throw "KillingFloor.exe not found under $kfGame" }
if (!(Test-Path -LiteralPath (Join-Path $kfGame "Maps\$Map.rom"))) { throw "Map not found: $Map.rom" }
if (@(Get-Process KillingFloor -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $kfExe }).Count) {
    throw 'Close the existing KillingFloor.exe process before launching KFVR.'
}
Stop-Process -Name KFVRXrHost -Force -ErrorAction SilentlyContinue

$launcher = Join-Path $PSScriptRoot 'bin\x86\KFVRLaunch.exe'
$runtimeDll = Join-Path $PSScriptRoot 'bin\x86\KFVRRuntime.dll'
$xrHost = Join-Path $PSScriptRoot 'bin\x64\KFVRXrHost.exe'
$loaderDll = Join-Path $PSScriptRoot 'bin\x64\runtime\openxr\win64\openxr_loader.dll'
$pkgSrc = Join-Path $PSScriptRoot 'package\KFVRGameplay.u'
foreach ($req in @($launcher, $runtimeDll, $xrHost, $loaderDll, $pkgSrc)) {
    if (!(Test-Path -LiteralPath $req)) { throw "Missing release file: $req (extract the full zip before running)" }
}

# Preflight OpenXR headset check with automatic fallback (VDXR -> SteamVR -> Oculus Link).
function Find-SteamXrJson {
    $steamReg = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue).SteamPath
    $candidates = @()
    if ($steamReg) { $candidates += Join-Path ($steamReg -replace '/', '\') 'steamapps\common\SteamVR\steamxr_win64.json' }
    $candidates += @(
        'C:\Program Files (x86)\Steam\steamapps\common\SteamVR\steamxr_win64.json',
        'D:\Program Files\Steam\steamapps\common\SteamVR\steamxr_win64.json',
        'C:\Program Files\Steam\steamapps\common\SteamVR\steamxr_win64.json'
    )
    foreach ($p in $candidates) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return $null
}
function Find-OculusXrJson {
    $oculusBase = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\WOW6432Node\Oculus VR, LLC\Oculus' -Name Base -ErrorAction SilentlyContinue).Base
    $candidates = @()
    if ($oculusBase) { $candidates += Join-Path $oculusBase 'Support\oculus-runtime\oculus_openxr_64.json' }
    $candidates += 'C:\Program Files\Oculus\Support\oculus-runtime\oculus_openxr_64.json'
    foreach ($p in $candidates) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return $null
}
function Test-XrProbe {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $xrHost --probe 2>&1 | Where-Object { $_ -is [string] }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    $ok = ($code -eq 0)
    $json = $null
    try { $json = ($out -join "`n") | ConvertFrom-Json } catch {}
    return [pscustomobject]@{ Ok = $ok; Json = $json; Code = $code }
}

if ($Runtime -eq 'SteamVR') {
    $sJson = Find-SteamXrJson
    if (!$sJson) { throw 'SteamVR OpenXR manifest (steamxr_win64.json) not found.' }
    $env:XR_RUNTIME_JSON = $sJson
} elseif ($Runtime -eq 'Oculus') {
    $oJson = Find-OculusXrJson
    if (!$oJson) { throw 'Oculus OpenXR manifest (oculus_openxr_64.json) not found.' }
    $env:XR_RUNTIME_JSON = $oJson
}

$probeRes = Test-XrProbe
if (!$probeRes.Ok -and $Runtime -eq 'Auto') {
    $fallbacks = @()
    if (Get-Process -Name vrserver, vrmonitor -ErrorAction SilentlyContinue) {
        $sJson = Find-SteamXrJson
        if ($sJson) { $fallbacks += [pscustomobject]@{ Name = 'SteamVR'; Path = $sJson } }
    }
    $oJson = Find-OculusXrJson
    if ($oJson) { $fallbacks += [pscustomobject]@{ Name = 'Oculus'; Path = $oJson } }
    foreach ($fb in $fallbacks) {
        $env:XR_RUNTIME_JSON = $fb.Path
        $tryRes = Test-XrProbe
        if ($tryRes.Ok) {
            $oldRt = if ($probeRes.Json -and $probeRes.Json.runtime) { $probeRes.Json.runtime } else { 'default runtime' }
            Write-Host "Default OpenXR runtime ($oldRt) has no headset connected; using $($fb.Name) ($($tryRes.Json.runtime))."
            $probeRes = $tryRes
            break
        }
    }
}
if (!$probeRes.Ok) {
    $rt = if ($probeRes.Json -and $probeRes.Json.runtime) { $probeRes.Json.runtime } else { 'your OpenXR runtime' }
    $err = if ($probeRes.Json -and $probeRes.Json.error) { $probeRes.Json.error } else { "exit code $($probeRes.Code)" }
    throw "VR headset not connected to $rt ($err). Connect your headset in SteamVR / Virtual Desktop / Link first, then re-run."
}

# Stage KFVRGameplay.u into KillingFloor\System (never modifies any stock KF1 files).
$pkgDst = Join-Path $kfGame 'System\KFVRGameplay.u'
Copy-Item -LiteralPath $pkgSrc -Destination $pkgDst -Force

# Prepare separate VR INI profile outside the game install (path must have no spaces for UE2 ini= args).
if ($PSScriptRoot -notmatch '[\s"]') {
    $profileDir = Join-Path $PSScriptRoot 'profile'
} elseif ($env:LOCALAPPDATA -and $env:LOCALAPPDATA -notmatch '[\s"]') {
    $profileDir = Join-Path $env:LOCALAPPDATA 'KFVR\profile'
} else {
    $profileDir = 'C:\KFVR_Profile'
}
if (!(Test-Path -LiteralPath $profileDir)) { New-Item -ItemType Directory -Path $profileDir -Force | Out-Null }

function Set-IniValue([string]$text, [string]$section, [string]$key, [string]$value) {
    $secEsc = [regex]::Escape($section)
    $keyEsc = [regex]::Escape($key)
    $secMatch = [regex]::Match($text, "(?mi)^\[$secEsc\][ \t]*\r?$")
    if (!$secMatch.Success) { return $text }
    $bodyStart = $secMatch.Index + $secMatch.Length
    $nextSec = [regex]::Match($text.Substring($bodyStart), '(?m)^\[')
    $bodyEnd = if ($nextSec.Success) { $bodyStart + $nextSec.Index } else { $text.Length }
    $body = $text.Substring($bodyStart, $bodyEnd - $bodyStart)
    $newBody = [regex]::Replace($body, "(?mi)^$keyEsc=[^\r\n]*", "${key}=${value}", 1)
    return $text.Substring(0, $bodyStart) + $newBody + $text.Substring($bodyEnd)
}

$engineIni = Join-Path $profileDir 'KFVR.ini'
$userIni = Join-Path $profileDir 'KFVRUser.ini'
$srcEngine = Join-Path $kfGame 'System\KillingFloor.ini'
$srcUser = Join-Path $kfGame 'System\User.ini'
if (!(Test-Path -LiteralPath $srcEngine) -or !(Test-Path -LiteralPath $srcUser)) {
    throw 'Launch normal Killing Floor 1 once first so Steam generates KillingFloor.ini and User.ini.'
}
$engText = if (Test-Path -LiteralPath $engineIni) { [IO.File]::ReadAllText($engineIni, [Text.Encoding]::Default) } else { [IO.File]::ReadAllText($srcEngine, [Text.Encoding]::Default) }
$engText = Set-IniValue $engText 'D3D9Drv.D3D9RenderDevice' 'UseVSync' 'False'
$engText = Set-IniValue $engText 'Engine.LevelInfo' 'MaxClientFrameRate' "$MaxFps.000000"
$engText = Set-IniValue $engText 'WinDrv.WindowsClient' 'Bloom' 'False'
$engText = Set-IniValue $engText 'WinDrv.WindowsClient' 'Coronas' 'False'
$engText = Set-IniValue $engText 'SDLDrv.SDLClient' 'Coronas' 'False'
$engText = Set-IniValue $engText 'D3D9Drv.D3D9RenderDevice' 'MultiSamples' '0'
if ($engText -match '(?mi)^SoundVolume=0(\.0+)?\r?$') {
    $engText = Set-IniValue $engText 'ALAudio.ALAudioSubsystem' 'SoundVolume' '0.800000'
    $engText = Set-IniValue $engText 'ALAudio.ALAudioSubsystem' 'MusicVolume' '0.350000'
    $engText = Set-IniValue $engText 'ALAudio.ALAudioSubsystem' 'Use3DSound' 'True'
}
[IO.File]::WriteAllText($engineIni, $engText, [Text.Encoding]::Default)

$usrText = if (Test-Path -LiteralPath $userIni) { [IO.File]::ReadAllText($userIni, [Text.Encoding]::Default) } else { [IO.File]::ReadAllText($srcUser, [Text.Encoding]::Default) }
$usrText = Set-IniValue $usrText 'ROEngine.ROPlayer' 'bUseBlurEffect' 'False'
[IO.File]::WriteAllText($userIni, $usrText, [Text.Encoding]::Default)

if ($Server) {
    $url = $Server
} else {
    $url = "$Map.rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=$Difficulty"
    if ($Menu) { $url += '?KFVRMenu=1' }
    if ($Listen) { $url += '?Listen' }
    if ($PhysicalReloads) { $url += '?KFVRPhysicalReloads=1' }
    if ($Sandbox) { $url += '?KFVRSandbox=1' }
}

$launchArgs = @(
    '--game', $kfGame,
    '--dll', $runtimeDll,
    '--host', $xrHost,
    '--url', $url,
    '--engine-ini', $engineIni,
    '--user-ini', $userIni,
    '--scale', "$Scale",
    '--snap-degrees', "$SnapDegrees"
)
if ($SmoothTurn) { $launchArgs += '--smooth-turn' }
if ($CpuFallback) { $launchArgs += '--cpu' }
if ($NoMirror) { $launchArgs += '--no-mirror' }

Write-Host "Launching Killing Floor VR ($Map, Difficulty $Difficulty, Scale $Scale%, Snap ${SnapDegrees}deg)..."
& $launcher @launchArgs
if ($LASTEXITCODE -ne 0) { throw "KFVR exited with code $LASTEXITCODE" }
'@

$playBat = @'
@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Play-KFVR.ps1" -Menu -PhysicalReloads %*
if errorlevel 1 (
    echo.
    echo Launch failed. See the error message above.
    pause
)
'@

$uninstallBat = @'
@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=(Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue).SteamPath; $dirs=@(); if($s){$r=$s -replace '/','\'; $dirs+=(Join-Path $r 'steamapps\common\KillingFloor'); $v=Join-Path $r 'steamapps\libraryfolders.vdf'; if(Test-Path $v){foreach($l in Get-Content $v){if($l -match '\"path\"\s+\"([^\"]+)\"'){$dirs+=(Join-Path ($Matches[1] -replace '\\\\','\') 'steamapps\common\KillingFloor')}}}}; foreach($d in @('C','D','E','F','G','H')){$dirs+=\"${d}:\SteamLibrary\steamapps\common\KillingFloor\"}; $found=$false; foreach($p in ($dirs|Select-Object -Unique)){$u=Join-Path $p 'System\KFVRGameplay.u'; if(Test-Path $u){Remove-Item -LiteralPath $u -Force; Write-Host \"Removed $u\"; $found=$true}}; if(!$found){Write-Host 'KFVRGameplay.u not found in detected Steam libraries.'}"
pause
'@

$readmeTxt = @"
Killing Floor 1 VR ($Version) - Plug-and-Play Preview
======================================================
Source: https://github.com/justiceofrip/Kiilling-Floor-VR

REQUIREMENTS
- Original Killing Floor 1 installed on Steam (build 1065; launch it once in flat mode if freshly installed)
- Windows 10 / 11 with a connected OpenXR VR headset (SteamVR / Steam Link, Virtual Desktop, or Meta Quest Link)
- Microsoft Visual C++ 2015-2022 Redistributable (x86 + x64) - already installed on most Steam PCs

HOW TO PLAY
1. Extract this ENTIRE zip to a folder (e.g. C:\KFVR).
2. Connect your VR headset (SteamVR / Virtual Desktop / Quest Link).
3. Double-click Play-KFVR.bat!
   - Automatically finds your Steam Killing Floor 1 install
   - Stages KFVRGameplay.u (never touches or modifies any stock KF1 files or INIs)
   - Boots into the 3D Safe-Room Menu with Physical Reloads enabled

CUSTOM LAUNCH EXAMPLES (PowerShell)
- Specify KF1 path manually:
    .\Play-KFVR.ps1 -Game "D:\SteamLibrary\steamapps\common\KillingFloor" -Menu -PhysicalReloads
- Jump straight into a map without the menu:
    .\Play-KFVR.ps1 -Map KF-BioticsLab -Difficulty 2 -PhysicalReloads
- Sandbox mode (god mode + no Zeds, for testing guns/reloads):
    .\Play-KFVR.ps1 -Sandbox -PhysicalReloads
- Host co-op server (friends in VR or flat-screen can join and see your VR IK):
    .\Play-KFVR.ps1 -Listen -PhysicalReloads
- Force SteamVR or Oculus runtime:
    .\Play-KFVR.ps1 -Menu -PhysicalReloads -Runtime SteamVR

CONTROLS
- Left Stick: Move (head-oriented) | Right Stick: Turn (Push Up = Jump, Push Down = Crouch, or crouch IRL)
- Right Trigger: Fire | Left Trigger: Alt-fire (medic darts, M203, both shotgun barrels, heavy melee)
- Right Grip: Holster / draw from hip, chest, and shoulder slots
- Left Grip: Two-hand pistol & rifle grip, grab magazine from lower-left belt pouch, rack slide, pull rifle mags, push/pull doors
- Right A: Use / open 3D Armory Trader | Right B: Reload / eject mag / open break-action or cylinder
- Left X: Cycle weapon | Left Y: Toggle physical reloads | Left Menu: 6DoF weapon flashlight
- Wrist PDA: Raise left wrist and look directly at it to view Wave/Zeds/HP/Ammo and poke MENU/PERK/DOSH/LITE/3RD

UNINSTALL
- Double-click Uninstall-KFVR.bat (removes KFVRGameplay.u from KillingFloor\System) and delete this folder.
"@

[IO.File]::WriteAllText((Join-Path $stageDir 'Play-KFVR.ps1'), $playPs1, (New-Object Text.UTF8Encoding($false)))
[IO.File]::WriteAllText((Join-Path $stageDir 'Play-KFVR.bat'), $playBat, [Text.Encoding]::ASCII)
[IO.File]::WriteAllText((Join-Path $stageDir 'Uninstall-KFVR.bat'), $uninstallBat, [Text.Encoding]::ASCII)
[IO.File]::WriteAllText((Join-Path $stageDir 'README.txt'), $readmeTxt, [Text.Encoding]::ASCII)

Compress-Archive -Path (Join-Path $stageDir '*') -DestinationPath $zipPath -CompressionLevel Optimal -Force
$info = Get-Item -LiteralPath $zipPath
Write-Host "Packaged release zip: $($info.FullName) ($([Math]::Round($info.Length / 1MB, 2)) MB)"
