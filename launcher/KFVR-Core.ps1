# Shared core helpers for Killing Floor 1 VR Launcher & CLI (Windows PowerShell 5.1+)
Set-StrictMode -Version Latest

$script:KfvrVersion = 'v0.2.2-preview'
$script:KfvrRepo = 'justiceofrip/Kiilling-Floor-VR'

$script:AuditedHashes = @{
    'KillingFloor.exe' = 'e4110d7c2b4971a764fc2ff0af457fff362aaf38d38f16f58e1cac5cbfb9876e'
    'Core.dll'         = '570c6edc97a61d3f8ae8096e30b1ec8860d1239d05f4f532e65965cd1660953c'
    'D3D9Drv.dll'      = '13e554b730f246d5361742348eb1c1409cf5068d027374121ee4d3d61cb79690'
}

function Get-KfvrLayout {
    param([string]$RootDir)
    if (!$RootDir) {
        $RootDir = Split-Path -Parent $PSScriptRoot
    }
    $root = [IO.Path]::GetFullPath($RootDir).TrimEnd('\')
    $isRelease = (Test-Path -LiteralPath (Join-Path $root 'bin\x86\KFVRLaunch.exe'))
    if ($isRelease) {
        $launcherExe = Join-Path $root 'bin\x86\KFVRLaunch.exe'
        $runtimeDll  = Join-Path $root 'bin\x86\KFVRRuntime.dll'
        $xrHostExe   = Join-Path $root 'bin\x64\KFVRXrHost.exe'
        $loaderDll   = Join-Path $root 'bin\x64\runtime\openxr\win64\openxr_loader.dll'
        $pkgSrc      = Join-Path $root 'package\KFVRGameplay.u'
    } else {
        $launcherExe = Join-Path $root 'build\x86\KFVRLaunch.exe'
        $runtimeDll  = Join-Path $root 'build\x86\KFVRRuntime.dll'
        $xrHostExe   = Join-Path $root 'build\x64\KFVRXrHost.exe'
        $loaderDll   = Join-Path $root 'build\x64\runtime\openxr\win64\openxr_loader.dll'
        $pkgSrc      = Join-Path $root 'build\unrealscript\KFVRGameplay.u'
    }
    $dataDir = Join-Path $root 'data'
    $logDir  = Join-Path $root 'logs'
    if ($root -notmatch '[\s"]') {
        $profileDir = Join-Path $root 'profile'
    } elseif ($env:LOCALAPPDATA -and $env:LOCALAPPDATA -notmatch '[\s"]') {
        $profileDir = Join-Path $env:LOCALAPPDATA 'KFVR\profile'
    } else {
        $profileDir = 'C:\KFVR_Profile'
    }
    return [pscustomobject]@{
        Root        = $root
        IsRelease   = $isRelease
        Version     = $script:KfvrVersion
        LauncherExe = $launcherExe
        RuntimeDll  = $runtimeDll
        XrHostExe   = $xrHostExe
        LoaderDll   = $loaderDll
        PackageSrc  = $pkgSrc
        DataDir     = $dataDir
        LogDir      = $logDir
        ProfileDir  = $profileDir
    }
}

function Ensure-KfvrDirs {
    param($Layout)
    foreach ($d in @($Layout.DataDir, $Layout.LogDir, $Layout.ProfileDir)) {
        if ($d -and !(Test-Path -LiteralPath $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }
}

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

function Read-KfvrSettings {
    param($Layout)
    Ensure-KfvrDirs $Layout
    $defaults = [ordered]@{
        game_dir         = ''
        start_mode       = 'menu'
        map              = 'KF-Offices'
        difficulty       = 2
        runtime          = 'Auto'
        scale            = 100
        snap_degrees     = 30
        max_fps          = 144
        physical_reloads = $true
        smooth_turn      = $false
        cpu_fallback     = $false
        no_mirror        = $false
        prerelease       = $true
    }
    $path = Join-Path $Layout.DataDir 'settings.json'
    if (Test-Path -LiteralPath $path) {
        try {
            $parsed = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
            foreach ($k in @($defaults.Keys)) {
                if ($parsed.PSObject.Properties.Name -contains $k) {
                    $defaults[$k] = $parsed.$k
                }
            }
        } catch {}
    }
    if (!$defaults.game_dir -or !(Test-Path -LiteralPath (Join-Path $defaults.game_dir 'System\KillingFloor.exe'))) {
        $detected = Find-KillingFloorInstall
        if ($detected) { $defaults.game_dir = $detected }
    }
    return [pscustomobject]$defaults
}

function Save-KfvrSettings {
    param($Layout, $Settings)
    Ensure-KfvrDirs $Layout
    $path = Join-Path $Layout.DataDir 'settings.json'
    $tmp  = "$path.tmp"
    $json = $Settings | ConvertTo-Json -Depth 4
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Write-KfvrOperation {
    param($Layout, [string]$State, [string]$Message)
    Ensure-KfvrDirs $Layout
    $path = Join-Path $Layout.DataDir 'operation.json'
    $tmp  = "$path.tmp"
    $payload = [ordered]@{
        utc     = [DateTime]::UtcNow.ToString('o')
        state   = $State
        message = $Message
    } | ConvertTo-Json
    [IO.File]::WriteAllText($tmp, $payload, (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Find-SteamXrJson {
    $steamReg = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue).SteamPath
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($steamReg) {
        $steamRoot = $steamReg -replace '/', '\'
        $candidates.Add((Join-Path $steamRoot 'steamapps\common\SteamVR\steamxr_win64.json'))
        $vdf = Join-Path $steamRoot 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($line in (Get-Content -LiteralPath $vdf -ErrorAction SilentlyContinue)) {
                if ($line -match '"path"\s+"([^"]+)"') {
                    $lib = $Matches[1] -replace '\\\\', '\'
                    $candidates.Add((Join-Path $lib 'steamapps\common\SteamVR\steamxr_win64.json'))
                }
            }
        }
    }
    foreach ($p in @(
        'C:\Program Files (x86)\Steam\steamapps\common\SteamVR\steamxr_win64.json',
        'D:\Program Files\Steam\steamapps\common\SteamVR\steamxr_win64.json',
        'C:\Program Files\Steam\steamapps\common\SteamVR\steamxr_win64.json'
    )) { $candidates.Add($p) }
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

function Test-KfvrXrProbeOnce {
    param([string]$XrHostExe)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $raw = & $XrHostExe --probe 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    $textLines = @($raw | ForEach-Object { "$_" })
    $json = $null
    $joined = $textLines -join "`n"
    $start = $joined.IndexOf('{')
    $end   = $joined.LastIndexOf('}')
    if ($start -ge 0 -and $end -gt $start) {
        try { $json = $joined.Substring($start, $end - $start + 1) | ConvertFrom-Json } catch {}
    }
    return [pscustomobject]@{
        Ok   = ($code -eq 0)
        Code = $code
        Json = $json
        Raw  = $joined
    }
}

function Invoke-KfvrXrProbe {
    param(
        [string]$XrHostExe,
        [ValidateSet('Auto','SteamVR','Oculus')][string]$Runtime = 'Auto'
    )
    $prevXrEnv = $env:XR_RUNTIME_JSON
    $chosenEnv = $null
    $fallbackNote = ''
    try {
        if ($Runtime -eq 'SteamVR') {
            $sJson = Find-SteamXrJson
            if (!$sJson) { throw 'SteamVR OpenXR manifest (steamxr_win64.json) not found.' }
            $env:XR_RUNTIME_JSON = $sJson
            $chosenEnv = $sJson
        } elseif ($Runtime -eq 'Oculus') {
            $oJson = Find-OculusXrJson
            if (!$oJson) { throw 'Oculus OpenXR manifest (oculus_openxr_64.json) not found.' }
            $env:XR_RUNTIME_JSON = $oJson
            $chosenEnv = $oJson
        } else {
            if ($prevXrEnv) { $chosenEnv = $prevXrEnv }
        }

        $res = Test-KfvrXrProbeOnce -XrHostExe $XrHostExe
        if (!$res.Ok -and $Runtime -eq 'Auto') {
            $fallbacks = @()
            if (Get-Process -Name vrserver, vrmonitor -ErrorAction SilentlyContinue) {
                $sJson = Find-SteamXrJson
                if ($sJson) { $fallbacks += [pscustomobject]@{ Name = 'SteamVR'; Path = $sJson } }
            }
            $oJson = Find-OculusXrJson
            if ($oJson) { $fallbacks += [pscustomobject]@{ Name = 'Oculus'; Path = $oJson } }
            foreach ($fb in $fallbacks) {
                $env:XR_RUNTIME_JSON = $fb.Path
                $tryRes = Test-KfvrXrProbeOnce -XrHostExe $XrHostExe
                if ($tryRes.Ok) {
                    $oldRt = if ($res.Json -and $res.Json.runtime) { $res.Json.runtime } else { 'default runtime' }
                    $fallbackNote = "Default OpenXR runtime ($oldRt) had no headset; auto-switched to $($fb.Name) ($($tryRes.Json.runtime))."
                    $chosenEnv = $fb.Path
                    $res = $tryRes
                    break
                }
            }
        }
        return [pscustomobject]@{
            Ok           = $res.Ok
            Code         = $res.Code
            Json         = $res.Json
            Raw          = $res.Raw
            XrRuntimeEnv = $chosenEnv
            FallbackNote = $fallbackNote
        }
    } finally {
        if ($null -eq $prevXrEnv) { Remove-Item Env:XR_RUNTIME_JSON -ErrorAction SilentlyContinue }
        else { $env:XR_RUNTIME_JSON = $prevXrEnv }
    }
}

function Resolve-KfvrEffectiveScale {
    param(
        [int]$Width,
        [int]$Height,
        [int]$RequestedScale = 100,
        [bool]$CpuFallback = $false
    )
    if ($Width -le 0 -or $Height -le 0) {
        return [pscustomobject]@{ Scale = $RequestedScale; Width = $Width; Height = $Height; Adjusted = $false }
    }
    $budgetBytes = if ($CpuFallback) { [int64]512 * 1024 * 1024 } else { [int64]768 * 1024 * 1024 }
    for ($cand = $RequestedScale; $cand -ge 25; $cand--) {
        $cw = if ($cand -eq 100) { $Width } else { [Math]::Max(64, (([int][Math]::Floor($Width * $cand / 100)) -band (-bnot 3))) }
        $ch = if ($cand -eq 100) { $Height } else { [Math]::Max(64, (([int][Math]::Floor($Height * $cand / 100)) -band (-bnot 3))) }
        if ($cw -le 4096 -and $ch -le 4096 -and ([int64]$cw * $ch * 40) -le $budgetBytes) {
            return [pscustomobject]@{ Scale = $cand; Width = $cw; Height = $ch; Adjusted = ($cand -ne $RequestedScale) }
        }
    }
    return [pscustomobject]@{ Scale = 25; Width = [Math]::Max(64, (([int][Math]::Floor($Width * 25 / 100)) -band (-bnot 3))); Height = [Math]::Max(64, (([int][Math]::Floor($Height * 25 / 100)) -band (-bnot 3))); Adjusted = $true }
}

function Set-KfvrIniValue {
    param([string]$Text, [string]$Section, [string]$Key, [string]$Value)
    $nl = if ($Text -match "`r`n") { "`r`n" } else { "`n" }
    $secEsc = [regex]::Escape($Section)
    $keyEsc = [regex]::Escape($Key)
    $secMatch = [regex]::Match($Text, "(?mi)^\[$secEsc\][ \t]*\r?$")
    if (!$secMatch.Success) {
        $prefix = if (!$Text -or $Text.EndsWith("`n")) { '' } else { $nl }
        return $Text + $prefix + "[$Section]$nl${Key}=${Value}$nl"
    }
    $bodyStart = $secMatch.Index + $secMatch.Length
    $nextSec = [regex]::Match($Text.Substring($bodyStart), '(?m)^\[')
    $bodyEnd = if ($nextSec.Success) { $bodyStart + $nextSec.Index } else { $Text.Length }
    $body = $Text.Substring($bodyStart, $bodyEnd - $bodyStart)
    if ([regex]::IsMatch($body, "(?mi)^$keyEsc=[^\r\n]*")) {
        $newBody = [regex]::Replace($body, "(?mi)^$keyEsc=[^\r\n]*", "${Key}=${Value}", 1)
    } else {
        $lead = if (!$body -or $body.StartsWith("`r") -or $body.StartsWith("`n")) { $nl } else { $nl }
        $trimmed = $body.TrimStart("`r", "`n")
        $newBody = "$nl${Key}=${Value}$nl$trimmed"
    }
    return $Text.Substring(0, $bodyStart) + $newBody + $Text.Substring($bodyEnd)
}

function Prepare-KfvrProfile {
    param($Layout, [string]$GameDir, [int]$MaxFps = 144)
    Ensure-KfvrDirs $Layout
    $engineIni = Join-Path $Layout.ProfileDir 'KFVR.ini'
    $userIni   = Join-Path $Layout.ProfileDir 'KFVRUser.ini'
    $srcEngine = Join-Path $GameDir 'System\KillingFloor.ini'
    $srcUser   = Join-Path $GameDir 'System\User.ini'
    if (!(Test-Path -LiteralPath $srcEngine) -or !(Test-Path -LiteralPath $srcUser)) {
        throw 'Launch normal Killing Floor 1 once first so Steam generates KillingFloor.ini and User.ini.'
    }

    $engText = if (Test-Path -LiteralPath $engineIni) { [IO.File]::ReadAllText($engineIni, [Text.Encoding]::Default) } else { [IO.File]::ReadAllText($srcEngine, [Text.Encoding]::Default) }
    $engText = Set-KfvrIniValue $engText 'Engine.Engine' 'RenderDevice' 'D3D9Drv.D3D9RenderDevice'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'UseVSync' 'False'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'MultiSamples' '0'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'Use16bit' 'False'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'Use16bitTextures' 'False'
    $engText = Set-KfvrIniValue $engText 'Engine.LevelInfo' 'MaxClientFrameRate' "$MaxFps.000000"
    $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'StartupFullscreen' 'False'
    $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'Bloom' 'False'
    $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'Coronas' 'False'
    $engText = Set-KfvrIniValue $engText 'SDLDrv.SDLClient' 'Coronas' 'False'
    if ($engText -match '(?mi)^SoundVolume=0(\.0+)?\r?$') {
        $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'SoundVolume' '0.800000'
        $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'MusicVolume' '0.350000'
        $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'Use3DSound' 'True'
    }
    [IO.File]::WriteAllText($engineIni, $engText, [Text.Encoding]::Default)

    $usrText = if (Test-Path -LiteralPath $userIni) { [IO.File]::ReadAllText($userIni, [Text.Encoding]::Default) } else { [IO.File]::ReadAllText($srcUser, [Text.Encoding]::Default) }
    $usrText = Set-KfvrIniValue $usrText 'ROEngine.ROPlayer' 'bUseBlurEffect' 'False'
    [IO.File]::WriteAllText($userIni, $usrText, [Text.Encoding]::Default)

    return [pscustomobject]@{ EngineIni = $engineIni; UserIni = $userIni }
}

function Get-KfvrDetectedOverlays {
    $watch = @(
        @{ Proc = 'NVIDIA Overlay'; Label = 'NVIDIA App Overlay' },
        @{ Proc = 'nvsphelper64';   Label = 'NVIDIA ShadowPlay/Overlay' },
        @{ Proc = 'RTSS';           Label = 'RivaTuner Statistics Server (RTSS)' },
        @{ Proc = 'MSIAfterburner'; Label = 'MSI Afterburner' },
        @{ Proc = 'Discord';        Label = 'Discord (in-game overlay if enabled)' },
        @{ Proc = 'obs64';          Label = 'OBS Game Capture' }
    )
    $found = New-Object System.Collections.Generic.List[string]
    $procs = @(Get-Process -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName)
    foreach ($w in $watch) {
        if ($procs -contains $w.Proc) { $found.Add($w.Label) }
    }
    return @($found | Select-Object -Unique)
}

function Test-KfvrGameInstall {
    param([string]$GameDir)
    $issues = New-Object System.Collections.Generic.List[string]
    if (!$GameDir -or !(Test-Path -LiteralPath $GameDir)) {
        $issues.Add('Killing Floor 1 folder not found. Select your Steam KillingFloor directory.')
        return [pscustomobject]@{ Ok = $false; Issues = @($issues); Hashes = @{} }
    }
    $hashes = [ordered]@{}
    foreach ($file in @('KillingFloor.exe', 'Core.dll', 'D3D9Drv.dll')) {
        $p = Join-Path $GameDir "System\$file"
        if (!(Test-Path -LiteralPath $p)) {
            $issues.Add("Missing $file in $GameDir\System")
            continue
        }
        $actual = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()
        $hashes[$file] = $actual
        if ($actual -ne $script:AuditedHashes[$file]) {
            $issues.Add("$file hash mismatch (expected Steam KF1 build 1065).")
        }
    }
    if (!(Test-Path -LiteralPath (Join-Path $GameDir 'System\KillingFloor.ini')) -or
        !(Test-Path -LiteralPath (Join-Path $GameDir 'System\User.ini'))) {
        $issues.Add('KillingFloor.ini or User.ini missing — launch normal Killing Floor 1 once in Steam first.')
    }
    return [pscustomobject]@{ Ok = ($issues.Count -eq 0); Issues = @($issues); Hashes = $hashes }
}

function Invoke-KfvrSetupCheck {
    param($Layout, $Settings)
    $lines = New-Object System.Collections.Generic.List[string]
    $ok = $true

    # 1. Mod files
    $missing = @()
    foreach ($req in @($Layout.LauncherExe, $Layout.RuntimeDll, $Layout.XrHostExe, $Layout.LoaderDll, $Layout.PackageSrc)) {
        if (!(Test-Path -LiteralPath $req)) { $missing += $req }
    }
    if ($missing.Count -gt 0) {
        $ok = $false
        $lines.Add('[FAIL] Missing mod files: ' + ($missing -join ', '))
    } else {
        $lines.Add("[OK] Mod files verified ($($Layout.Version)).")
    }

    # 2. Killing Floor 1 install & KF 1065 hashes
    $gameCheck = Test-KfvrGameInstall -GameDir $Settings.game_dir
    if ($gameCheck.Ok) {
        $lines.Add("[OK] Killing Floor 1 (build 1065) verified at: $($Settings.game_dir)")
    } else {
        $ok = $false
        foreach ($iss in $gameCheck.Issues) { $lines.Add("[FAIL] $iss") }
    }

    # 3. OpenXR headset probe
    $probe = $null
    if (Test-Path -LiteralPath $Layout.XrHostExe) {
        try {
            $probe = Invoke-KfvrXrProbe -XrHostExe $Layout.XrHostExe -Runtime $Settings.runtime
            if ($probe.Ok -and $probe.Json) {
                $rt = $probe.Json.runtime
                $sys = $probe.Json.system
                $w = [int]$probe.Json.eye_width
                $h = [int]$probe.Json.eye_height
                $eff = Resolve-KfvrEffectiveScale -Width $w -Height $h -RequestedScale ([int]$Settings.scale) -CpuFallback ([bool]$Settings.cpu_fallback)
                $scaleInfo = if ($eff.Adjusted) { " -> auto-fit $($eff.Scale)% ($($eff.Width)x$($eff.Height))" } else { " at $($eff.Scale)% ($($eff.Width)x$($eff.Height))" }
                $lines.Add("[OK] OpenXR headset ready: $rt / $sys (${w}x${h} per eye$scaleInfo)")
                if ($probe.FallbackNote) { $lines.Add("[INFO] $($probe.FallbackNote)") }
            } else {
                $ok = $false
                $rt = if ($probe.Json -and $probe.Json.runtime) { $probe.Json.runtime } else { $Settings.runtime }
                $err = if ($probe.Json -and $probe.Json.error) { $probe.Json.error } else { "exit $($probe.Code)" }
                $lines.Add("[WARN] No active headset detected on $rt ($err). Connect Quest Link / Virtual Desktop / SteamVR before launching.")
            }
        } catch {
            $ok = $false
            $lines.Add("[WARN] OpenXR check error: $($_.Exception.Message)")
        }
    }

    # 4. Running overlays note (advisory only)
    $overlays = @(Get-KfvrDetectedOverlays)
    if ($overlays.Count -gt 0) {
        $lines.Add('[NOTE] Active overlay software detected: ' + ($overlays -join ', ') + '. If you hit a black screen or flicker, try disabling overlays for KillingFloor.exe.')
    }

    return [pscustomobject]@{
        Ok        = $ok
        Summary   = ($lines -join "`r`n")
        GameCheck = $gameCheck
        Probe     = $probe
        Overlays  = $overlays
    }
}

function Invoke-KfvrLaunch {
    param($Layout, $Settings)
    Ensure-KfvrDirs $Layout
    foreach ($req in @($Layout.LauncherExe, $Layout.RuntimeDll, $Layout.XrHostExe, $Layout.LoaderDll, $Layout.PackageSrc)) {
        if (!(Test-Path -LiteralPath $req)) { throw "Missing required mod file: $req" }
    }
    $kfGame = [IO.Path]::GetFullPath($Settings.game_dir).TrimEnd('\')
    $kfExe = Join-Path $kfGame 'System\KillingFloor.exe'
    if (!(Test-Path -LiteralPath $kfExe)) { throw "KillingFloor.exe not found under $kfGame" }
    if (@(Get-Process KillingFloor -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $kfExe }).Count) {
        throw 'KillingFloor.exe is already running. Close it (or click Stop VR) before launching.'
    }
    Stop-Process -Name KFVRXrHost -Force -ErrorAction SilentlyContinue

    $map = if ($Settings.start_mode -eq 'menu') { 'KF-Offices' } else { [string]$Settings.map }
    if (!(Test-Path -LiteralPath (Join-Path $kfGame "Maps\$map.rom"))) { throw "Map not found: $map.rom" }

    Write-KfvrOperation -Layout $Layout -State 'running' -Message 'Checking OpenXR headset connection...'
    $probe = Invoke-KfvrXrProbe -XrHostExe $Layout.XrHostExe -Runtime $Settings.runtime
    if (!$probe.Ok) {
        $rt = if ($probe.Json -and $probe.Json.runtime) { $probe.Json.runtime } else { 'your OpenXR runtime' }
        $err = if ($probe.Json -and $probe.Json.error) { $probe.Json.error } else { "exit code $($probe.Code)" }
        throw "VR headset not connected to $rt ($err). Connect your headset in Virtual Desktop / SteamVR / Quest Link first."
    }
    if ($probe.FallbackNote) { Write-Host $probe.FallbackNote }

    $reqScale = [Math]::Max(25, [Math]::Min(100, [int]$Settings.scale))
    $eff = Resolve-KfvrEffectiveScale -Width ([int]$probe.Json.eye_width) -Height ([int]$probe.Json.eye_height) -RequestedScale $reqScale -CpuFallback ([bool]$Settings.cpu_fallback)
    if ($eff.Adjusted) {
        Write-Host "Auto-adjusted render scale from ${reqScale}% to $($eff.Scale)% ($($eff.Width)x$($eff.Height) per eye) to fit native bridge."
    }

    Write-KfvrOperation -Layout $Layout -State 'running' -Message 'Staging KFVRGameplay.u and preparing isolated VR INI profile...'
    $pkgDst = Join-Path $kfGame 'System\KFVRGameplay.u'
    Copy-Item -LiteralPath $Layout.PackageSrc -Destination $pkgDst -Force
    $prof = Prepare-KfvrProfile -Layout $Layout -GameDir $kfGame -MaxFps ([int]$Settings.max_fps)

    $diff = [int]$Settings.difficulty
    $url = "$map.rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=$diff"
    if ($Settings.start_mode -eq 'menu')    { $url += '?KFVRMenu=1' }
    if ($Settings.start_mode -eq 'listen')  { $url += '?Listen' }
    if ($Settings.start_mode -eq 'sandbox') { $url += '?KFVRSandbox=1' }
    if ($Settings.physical_reloads)         { $url += '?KFVRPhysicalReloads=1' }

    $launchArgs = @(
        '--game', $kfGame,
        '--dll', $Layout.RuntimeDll,
        '--host', $Layout.XrHostExe,
        '--url', $url,
        '--engine-ini', $prof.EngineIni,
        '--user-ini', $prof.UserIni,
        '--log-dir', $Layout.LogDir,
        '--scale', "$($eff.Scale)",
        '--snap-degrees', "$([int]$Settings.snap_degrees)"
    )
    if ($Settings.smooth_turn)  { $launchArgs += '--smooth-turn' }
    if ($Settings.cpu_fallback) { $launchArgs += '--cpu' }
    if ($Settings.no_mirror)    { $launchArgs += '--no-mirror' }

    $prevXrEnv = $env:XR_RUNTIME_JSON
    try {
        if ($probe.XrRuntimeEnv) { $env:XR_RUNTIME_JSON = $probe.XrRuntimeEnv }
        $rtLabel = if ($probe.Json -and $probe.Json.runtime) { $probe.Json.runtime } else { $Settings.runtime }
        Write-KfvrOperation -Layout $Layout -State 'running' -Message "Killing Floor VR active ($map • $($eff.Width)x$($eff.Height) • $rtLabel). Close Killing Floor to end session."
        Write-Host "Launching Killing Floor VR ($map, Difficulty $diff, Scale $($eff.Scale)%, $rtLabel)..."
        & $Layout.LauncherExe @launchArgs
        $exitCode = $LASTEXITCODE
        if ($exitCode -ne 0) { throw "KFVR exited with code $exitCode. Click 'Save diagnostics' to inspect logs." }
    } finally {
        if ($null -eq $prevXrEnv) { Remove-Item Env:XR_RUNTIME_JSON -ErrorAction SilentlyContinue }
        else { $env:XR_RUNTIME_JSON = $prevXrEnv }
    }
}

function Stop-KfvrSession {
    $closed = 0
    foreach ($p in @(Get-Process -Name KillingFloor -ErrorAction SilentlyContinue)) {
        try {
            if ($p.CloseMainWindow()) {
                $p.WaitForExit(4000) | Out-Null
            }
            if (!$p.HasExited) { $p.Kill() }
            $closed++
        } catch {}
    }
    foreach ($p in @(Get-Process -Name KFVRXrHost, KFVRLaunch -ErrorAction SilentlyContinue)) {
        try { $p.Kill(); $closed++ } catch {}
    }
    return $closed
}

function Save-KfvrDiagnosticsZip {
    param($Layout, $Settings)
    Ensure-KfvrDirs $Layout
    $feedbackDir = Join-Path $Layout.LogDir 'feedback'
    if (!(Test-Path -LiteralPath $feedbackDir)) { New-Item -ItemType Directory -Path $feedbackDir -Force | Out-Null }
    $stamp = [DateTime]::Now.ToString('yyyyMMdd-HHmmss')
    $stage = Join-Path $feedbackDir "stage-$stamp"
    $zipPath = Join-Path $feedbackDir "KFVR-diagnostics-$stamp.zip"
    New-Item -ItemType Directory -Path $stage -Force | Out-Null

    try {
        $check = Invoke-KfvrSetupCheck -Layout $Layout -Settings $Settings
        $os = try { (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption } catch { [Environment]::OSVersion.VersionString }
        $gpus = try { @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object { "$($_.Name) (driver $($_.DriverVersion))" }) -join '; ' } catch { 'Unknown' }
        $cpu = try { (Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1 -ExpandProperty Name) } catch { 'Unknown' }

        $rep = New-Object System.Collections.Generic.List[string]
        $rep.Add("Killing Floor 1 VR Diagnostics Report ($($Layout.Version))")
        $rep.Add("Generated UTC: $([DateTime]::UtcNow.ToString('o'))")
        $rep.Add("OS:  $os")
        $rep.Add("CPU: $cpu")
        $rep.Add("GPU: $gpus")
        $rep.Add("Game Dir: $($Settings.game_dir)")
        $rep.Add("Profile Dir: $($Layout.ProfileDir)")
        $rep.Add("Mode=$($Settings.start_mode) Map=$($Settings.map) Diff=$($Settings.difficulty) Runtime=$($Settings.runtime) Scale=$($Settings.scale)% CpuFallback=$($Settings.cpu_fallback) NoMirror=$($Settings.no_mirror)")
        $rep.Add('')
        $rep.Add('=== Setup Check ===')
        $rep.Add($check.Summary)
        $rep.Add('')
        if ($check.Probe -and $check.Probe.Raw) {
            $rep.Add('=== OpenXR Probe ===')
            $rep.Add($check.Probe.Raw)
            $rep.Add('')
        }
        $kfvrIni = Join-Path $Layout.ProfileDir 'KFVR.ini'
        if (Test-Path -LiteralPath $kfvrIni) {
            $rep.Add('=== KFVR.ini Key Settings ===')
            $iniLines = Get-Content -LiteralPath $kfvrIni -ErrorAction SilentlyContinue | Where-Object {
                $_ -match '^(RenderDevice|UseVSync|MultiSamples|Bloom|Coronas|StartupFullscreen|MaxClientFrameRate|SoundVolume|NVidiaGPU|Use16bit)='
            }
            foreach ($l in $iniLines) { $rep.Add($l) }
        }
        [IO.File]::WriteAllText((Join-Path $stage 'Report.txt'), ($rep -join "`r`n"), (New-Object Text.UTF8Encoding($false)))

        # Copy bounded text logs (max 256 KB each; never include dumps, saves, or game assets)
        $logCandidates = @(
            @{ Src = (Join-Path $Layout.LogDir 'kfvr_bridge.log');   Name = 'kfvr_bridge.log' },
            @{ Src = (Join-Path $Layout.LogDir 'kfvr_xrhost.log');   Name = 'kfvr_xrhost.log' },
            @{ Src = (Join-Path $Layout.LogDir 'launcher-last.log'); Name = 'launcher-last.log' }
        )
        if ($Settings.game_dir) {
            $logCandidates += @{ Src = (Join-Path $Settings.game_dir 'System\KillingFloor.log'); Name = 'KillingFloor.log' }
            $logCandidates += @{ Src = (Join-Path $Settings.game_dir 'System\trip_postfx.log');  Name = 'trip_postfx.log' }
        }
        foreach ($item in $logCandidates) {
            if (Test-Path -LiteralPath $item.Src) {
                $content = [IO.File]::ReadAllText($item.Src, [Text.Encoding]::UTF8)
                if ($content.Length -gt 262144) { $content = $content.Substring($content.Length - 262144) }
                $content = [regex]::Replace($content, 'id=[0-9a-fA-F]{16,}', 'id=<redacted>')
                [IO.File]::WriteAllText((Join-Path $stage $item.Name), $content, (New-Object Text.UTF8Encoding($false)))
            }
        }

        if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zipPath -CompressionLevel Optimal -Force
        return $zipPath
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Check-KfvrUpdates {
    param([bool]$IncludePrerelease = $true)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $uri = "https://api.github.com/repos/$($script:KfvrRepo)/releases?per_page=15"
    $headers = @{ 'User-Agent' = "KFVR-Launcher/$($script:KfvrVersion)"; 'Accept' = 'application/vnd.github+json' }
    $releases = @(Invoke-RestMethod -Uri $uri -Headers $headers -TimeoutSec 12)
    $filtered = @($releases | Where-Object { !$_.draft -and ($IncludePrerelease -or !$_.prerelease) })
    if ($filtered.Count -eq 0) {
        return [pscustomobject]@{ UpdateAvailable = $false; LatestTag = $script:KfvrVersion; Url = "https://github.com/$($script:KfvrRepo)/releases"; Message = "No published releases found. Current: $($script:KfvrVersion)." }
    }
    $latest = $filtered[0]
    $newer = ($latest.tag_name -ne $script:KfvrVersion)
    $msg = if ($newer) { "New release available: $($latest.tag_name) (installed: $($script:KfvrVersion))." } else { "Up to date ($($script:KfvrVersion))." }
    return [pscustomobject]@{
        UpdateAvailable = $newer
        LatestTag       = $latest.tag_name
        Url             = $latest.html_url
        Message         = $msg
    }
}

function Uninstall-KfvrMod {
    param([string]$GameDir)
    $dirs = New-Object System.Collections.Generic.List[string]
    if ($GameDir) { $dirs.Add($GameDir) }
    $auto = Find-KillingFloorInstall
    if ($auto) { $dirs.Add($auto) }
    $removed = @()
    foreach ($d in ($dirs | Select-Object -Unique)) {
        $u = Join-Path $d 'System\KFVRGameplay.u'
        if (Test-Path -LiteralPath $u) {
            Remove-Item -LiteralPath $u -Force
            $removed += $u
        }
    }
    return $removed
}

function New-KfvrDesktopShortcut {
    param($Layout, [string]$GameDir)
    $desktop = [Environment]::GetFolderPath('Desktop')
    $lnkPath = Join-Path $desktop 'Killing Floor VR.lnk'
    $launcherPs1 = Join-Path $Layout.Root 'launcher\KFVR-Launcher.ps1'
    if (!(Test-Path -LiteralPath $launcherPs1)) { throw "Launcher script not found at $launcherPs1" }
    $shell = New-Object -ComObject WScript.Shell
    $sc = $shell.CreateShortcut($lnkPath)
    $sc.TargetPath = (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe')
    $sc.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$launcherPs1`""
    $sc.WorkingDirectory = $Layout.Root
    $sc.Description = "Killing Floor 1 VR Launcher ($($Layout.Version))"
    $kfExe = if ($GameDir) { Join-Path $GameDir 'System\KillingFloor.exe' } else { '' }
    if ($kfExe -and (Test-Path -LiteralPath $kfExe)) { $sc.IconLocation = "$kfExe,0" }
    $sc.Save()
    return $lnkPath
}
