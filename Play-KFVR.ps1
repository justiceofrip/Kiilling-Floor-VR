[CmdletBinding()]
param(
    [string]$Game = 'F:\SteamLibrary\steamapps\common\KillingFloor',
    [ValidatePattern('^KF-[A-Za-z0-9_-]+$')][string]$Map = 'KF-Offices',
    [ValidateRange(1,7)][int]$Difficulty = 2,
    [ValidateRange(25,100)][int]$Scale = 100,
    [ValidateRange(15,90)][int]$SnapDegrees = 30,
    [ValidateRange(60,240)][int]$MaxFps = 144,
    [switch]$NativeHands,
    [switch]$PhysicalReloads,
    [switch]$Menu,
    [switch]$Sandbox,
    [switch]$Listen,
    [string]$Server = '',
    [switch]$SmoothTurn,
    [switch]$CpuFallback,
    [switch]$NoMirror
)
$ErrorActionPreference = 'Stop'

$kfGame = [IO.Path]::GetFullPath($Game).TrimEnd('\')
$kfExe = Join-Path $kfGame 'System\KillingFloor.exe'
if (!(Test-Path -LiteralPath $kfExe)) { throw "KillingFloor.exe not found under $kfGame" }
if (!(Test-Path -LiteralPath (Join-Path $kfGame "Maps\$Map.rom"))) { throw "Map not found: $Map.rom" }
if (@(Get-Process KillingFloor -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $kfExe }).Count) {
    throw 'Close the existing KillingFloor.exe process before launching KFVR.'
}

$launcher = Join-Path $PSScriptRoot 'build\x86\KFVRLaunch.exe'
$runtimeDll = Join-Path $PSScriptRoot 'build\x86\KFVRRuntime.dll'
$xrHost = Join-Path $PSScriptRoot 'build\x64\KFVRXrHost.exe'
$loaderDll = Join-Path $PSScriptRoot 'build\x64\runtime\openxr\win64\openxr_loader.dll'
foreach ($req in @($launcher, $runtimeDll, $xrHost, $loaderDll)) {
    if (!(Test-Path -LiteralPath $req)) { throw "Missing build artifact: $req (run Build.ps1 -Architecture x86 and x64 first)" }
}

# Preflight OpenXR headset check so we fail cleanly instead of crashing KF1 with Direct3DCreate8 failed.
$probeOut = & $xrHost --probe 2>$null
if ($LASTEXITCODE -ne 0) {
    $probe = $null
    try { $probe = $probeOut | ConvertFrom-Json } catch {}
    $rt = if ($probe -and $probe.runtime) { $probe.runtime } else { 'your OpenXR runtime' }
    $err = if ($probe -and $probe.error) { $probe.error } else { "exit code $LASTEXITCODE" }
    throw "VR headset not connected to $rt ($err). Connect your headset in Virtual Desktop / SteamVR first, then re-run Play-KFVR.ps1."
}

$stageArgs = @('--game', $kfGame)
if ($NativeHands) { $stageArgs += '--native-hands' }
& py -3.12 (Join-Path $PSScriptRoot 'tools\stage_dev_package.py') @stageArgs
if ($LASTEXITCODE -ne 0) { throw 'Failed to stage KFVRGameplay.u' }

$profileJson = & py -3.12 (Join-Path $PSScriptRoot 'tools\prepare_vr_profile.py') --game $kfGame --output (Join-Path $PSScriptRoot 'local\play-profile') --max-fps $MaxFps
if ($LASTEXITCODE -ne 0) { throw 'Failed to prepare separate VR INI profile.' }
$profile = $profileJson | ConvertFrom-Json
if ($profile.engine_ini -match '[\s"]' -or $profile.user_ini -match '[\s"]') {
    throw 'The project checkout path must not contain spaces or quotes (e.g. C:\KFVR).'
}

if ($Server) {
    $url = $Server
} else {
    $url = "$Map.rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=$Difficulty"
    if ($Menu) { $url += '?KFVRMenu=1' }
    if ($Listen) { $url += '?Listen' }
    if ($NativeHands) { $url += '?KFVRNativeHands=1' }
    if ($PhysicalReloads) { $url += '?KFVRPhysicalReloads=1' }
    if ($Sandbox) { $url += '?KFVRSandbox=1' }
}

$launchArgs = @(
    '--game', $kfGame,
    '--dll', $runtimeDll,
    '--host', $xrHost,
    '--url', $url,
    '--engine-ini', $profile.engine_ini,
    '--user-ini', $profile.user_ini,
    '--scale', "$Scale",
    '--snap-degrees', "$SnapDegrees"
)
if ($SmoothTurn) { $launchArgs += '--smooth-turn' }
if ($CpuFallback) { $launchArgs += '--cpu' }
if ($NoMirror) { $launchArgs += '--no-mirror' }

Write-Host "Launching Killing Floor VR ($Map, Difficulty $Difficulty, Scale $Scale%, Snap ${SnapDegrees}deg)..."
if ($Sandbox) { Write-Host 'Sandbox mode enabled: god mode on, Zed spawning paused.' }
& $launcher @launchArgs
if ($LASTEXITCODE -ne 0) { throw "KFVR exited with code $LASTEXITCODE" }
