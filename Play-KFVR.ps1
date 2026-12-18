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
    [switch]$NoMirror,
    [ValidateSet('Auto','SteamVR','Oculus')][string]$Runtime = 'Auto'
)
$ErrorActionPreference = 'Stop'

$kfGame = [IO.Path]::GetFullPath($Game).TrimEnd('\')
$kfExe = Join-Path $kfGame 'System\KillingFloor.exe'
if (!(Test-Path -LiteralPath $kfExe)) { throw "KillingFloor.exe not found under $kfGame" }
if (!(Test-Path -LiteralPath (Join-Path $kfGame "Maps\$Map.rom"))) { throw "Map not found: $Map.rom" }
if (@(Get-Process KillingFloor -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $kfExe }).Count) {
    throw 'Close the existing KillingFloor.exe process before launching KFVR.'
}
Stop-Process -Name KFVRXrHost -Force -ErrorAction SilentlyContinue

$launcher = Join-Path $PSScriptRoot 'build\x86\KFVRLaunch.exe'
$runtimeDll = Join-Path $PSScriptRoot 'build\x86\KFVRRuntime.dll'
$xrHost = Join-Path $PSScriptRoot 'build\x64\KFVRXrHost.exe'
$loaderDll = Join-Path $PSScriptRoot 'build\x64\runtime\openxr\win64\openxr_loader.dll'
foreach ($req in @($launcher, $runtimeDll, $xrHost, $loaderDll)) {
    if (!(Test-Path -LiteralPath $req)) { throw "Missing build artifact: $req (run Build.ps1 -Architecture x86 and x64 first)" }
}

# Preflight OpenXR headset check with automatic runtime fallback (handles switching
# between Virtual Desktop VDXR, Steam Link / SteamVR, and Meta Quest Link seamlessly).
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
    # Common PCVR scenario: Virtual Desktop set VDXR as active runtime, then user switched to Steam Link / SteamVR or Oculus Link.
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
            Write-Host "Default OpenXR runtime ($oldRt) has no headset connected; automatically using $($fb.Name) ($($tryRes.Json.runtime))."
            $probeRes = $tryRes
            break
        }
    }
}
if (!$probeRes.Ok) {
    $rt = if ($probeRes.Json -and $probeRes.Json.runtime) { $probeRes.Json.runtime } else { 'your OpenXR runtime' }
    $err = if ($probeRes.Json -and $probeRes.Json.error) { $probeRes.Json.error } else { "exit code $($probeRes.Code)" }
    throw "VR headset not connected to $rt ($err). Connect your headset in Virtual Desktop / SteamVR / Link first, then re-run Play-KFVR.ps1."
}

$effectiveScale = $Scale
if ($probeRes.Json -and $probeRes.Json.eye_width -gt 0 -and $probeRes.Json.eye_height -gt 0) {
    $rawW = [int]$probeRes.Json.eye_width
    $rawH = [int]$probeRes.Json.eye_height
    $budgetBytes = if ($CpuFallback) { [int64]512 * 1024 * 1024 } else { [int64]768 * 1024 * 1024 }
    for ($cand = $Scale; $cand -ge 25; $cand--) {
        $cw = if ($cand -eq 100) { $rawW } else { [Math]::Max(64, (([int][Math]::Floor($rawW * $cand / 100)) -band (-bnot 3))) }
        $ch = if ($cand -eq 100) { $rawH } else { [Math]::Max(64, (([int][Math]::Floor($rawH * $cand / 100)) -band (-bnot 3))) }
        if ($cw -le 4096 -and $ch -le 4096 -and ([int64]$cw * $ch * 40) -le $budgetBytes) {
            $effectiveScale = $cand
            break
        }
    }
    if ($effectiveScale -ne $Scale) {
        Write-Host "Auto-adjusted render scale from ${Scale}% to ${effectiveScale}% to fit native bridge budget (runtime recommended ${rawW}x${rawH})."
    }
}

$logDir = Join-Path $PSScriptRoot 'reports\session-logs'
if (!(Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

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
    '--log-dir', $logDir,
    '--scale', "$effectiveScale",
    '--snap-degrees', "$SnapDegrees"
)
if ($SmoothTurn) { $launchArgs += '--smooth-turn' }
if ($CpuFallback) { $launchArgs += '--cpu' }
if ($NoMirror) { $launchArgs += '--no-mirror' }

Write-Host "Launching Killing Floor VR ($Map, Difficulty $Difficulty, Scale $effectiveScale%, Snap ${SnapDegrees}deg)..."
if ($Sandbox) { Write-Host 'Sandbox mode enabled: god mode on, Zed spawning paused.' }
& $launcher @launchArgs
if ($LASTEXITCODE -ne 0) { throw "KFVR exited with code $LASTEXITCODE" }
