# Shared core helpers for Killing Floor 1 VR Launcher & CLI (Windows PowerShell 5.1+)
Set-StrictMode -Version Latest

$script:KfvrVersion = 'v0.2.66-preview'
$script:KfvrRepo = 'justiceofrip/Kiilling-Floor-VR'

$script:AuditedHashes = @{
    'KillingFloor.exe' = 'e4110d7c2b4971a764fc2ff0af457fff362aaf38d38f16f58e1cac5cbfb9876e'
    'Core.dll'         = '570c6edc97a61d3f8ae8096e30b1ec8860d1239d05f4f532e65965cd1660953c'
    'D3D9Drv.dll'      = '13e554b730f246d5361742348eb1c1409cf5068d027374121ee4d3d61cb79690'
}

$script:StockMaps = @(
    'KF-Offices', 'KF-BioticsLab', 'KF-WestLondon', 'KF-Farm', 'KF-Manor',
    'KF-Foundry', 'KF-Bedlam', 'KF-Wyre', 'KF-Hospitalhorrors', 'KF-MountainPass',
    'KF-Suburbia', 'KF-Waterworks', 'KF-Crash', 'KF-FilthsCross', 'KF-Departed',
    'KF-Icebreaker', 'KF-Biohazard', 'KF-AbusementPark', 'KF-Aperture',
    'KF-Hellride', 'KF-HillbillyHorror', 'KF-MoonBase', 'KF-Stronghold', 'KF-Transit',
    'KF-FrightYard', 'KF-Steamland', 'KF-ThrillsChills',
    'KF-Clandestine', 'KF-EvilSantasLair', 'KF-Forgotten', 'KF-Hell', 'KF-IceCave',
    'KF-SirensBelch', 'KF-Deck16', 'KF-SirenBelly'
)
$script:StockObjectiveMaps = @('KFO-FrightYard', 'KFO-Steamland', 'KFO-Transit')
$script:ExcludedSystemMaps = @('Entry', 'KFintro', 'KF-Intro', 'KF-Menu', 'Autoplay', 'NoEntry')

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
        $netPkgSrc   = Join-Path $root 'package\KFVRNetCrossplay.u'
        $pkgSrc      = Join-Path $root 'package\KFVRGameplay.u'
    } else {
        $launcherExe = Join-Path $root 'build\x86\KFVRLaunch.exe'
        $runtimeDll  = Join-Path $root 'build\x86\KFVRRuntime.dll'
        $xrHostExe   = Join-Path $root 'build\x64\KFVRXrHost.exe'
        $loaderDll   = Join-Path $root 'build\x64\runtime\openxr\win64\openxr_loader.dll'
        $netPkgSrc   = Join-Path $root 'build\unrealscript\KFVRNetCrossplay.u'
        $pkgSrc      = Join-Path $root 'build\unrealscript\KFVRGameplay.u'
    }

    # Persistent user state in %LOCALAPPDATA%\KFVR survives release-folder upgrades.
    $persistRoot = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'KFVR' } else { $root }
    $dataDir = Join-Path $persistRoot 'data'
    $logDir  = Join-Path $persistRoot 'logs'
    # UE2 ini= / userini= CLI flags cannot contain whitespace or quotes.
    if ($persistRoot -notmatch '[\s"]') {
        $profileDir = Join-Path $persistRoot 'profile'
    } elseif ($root -notmatch '[\s"]') {
        $profileDir = Join-Path $root 'profile'
    } else {
        $profileDir = 'C:\KFVR_Profile'
    }

    return [pscustomobject]@{
        Root          = $root
        PersistRoot   = $persistRoot
        IsRelease     = $isRelease
        Version       = $script:KfvrVersion
        LauncherExe   = $launcherExe
        RuntimeDll    = $runtimeDll
        XrHostExe     = $xrHostExe
        LoaderDll     = $loaderDll
        NetPackageSrc = $netPkgSrc
        PackageSrc    = $pkgSrc
        DataDir       = $dataDir
        LogDir        = $logDir
        ProfileDir    = $profileDir
        LegacyDataDir = (Join-Path $root 'data')
        LegacyProfDir = (Join-Path $root 'profile')
    }
}

function Ensure-KfvrDirs {
    param($Layout)
    foreach ($d in @($Layout.DataDir, $Layout.LogDir, $Layout.ProfileDir)) {
        if ($d -and !(Test-Path -LiteralPath $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }
    # One-time migration of legacy per-folder settings/profile into %LOCALAPPDATA%\KFVR.
    $dstSettings = Join-Path $Layout.DataDir 'settings.json'
    $oldSettings = Join-Path $Layout.LegacyDataDir 'settings.json'
    if (!(Test-Path -LiteralPath $dstSettings) -and ($oldSettings -ne $dstSettings) -and (Test-Path -LiteralPath $oldSettings)) {
        try { Copy-Item -LiteralPath $oldSettings -Destination $dstSettings -Force } catch {}
    }
    $dstUserIni = Join-Path $Layout.ProfileDir 'KFVRUser.ini'
    $oldUserIni = Join-Path $Layout.LegacyProfDir 'KFVRUser.ini'
    if (!(Test-Path -LiteralPath $dstUserIni) -and ($oldUserIni -ne $dstUserIni) -and (Test-Path -LiteralPath $oldUserIni)) {
        try { Copy-Item -LiteralPath $oldUserIni -Destination $dstUserIni -Force } catch {}
    }
}

function Get-KfvrSteamLibraryRoots {
    $roots = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($regInfo in @(
        @{ Path = 'HKCU:\Software\Valve\Steam'; Name = 'SteamPath' },
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam'; Name = 'InstallPath' },
        @{ Path = 'HKLM:\SOFTWARE\Valve\Steam'; Name = 'InstallPath' }
    )) {
        $steamReg = (Get-ItemProperty -Path $regInfo.Path -Name $regInfo.Name -ErrorAction SilentlyContinue).($regInfo.Name)
        if ($steamReg) {
            $steamRoot = ($steamReg -replace '/', '\').TrimEnd('\')
            if ($steamRoot -and $seen.Add($steamRoot)) { $roots.Add($steamRoot) }
            $vdf = Join-Path $steamRoot 'steamapps\libraryfolders.vdf'
            if (Test-Path -LiteralPath $vdf) {
                foreach ($line in (Get-Content -LiteralPath $vdf -ErrorAction SilentlyContinue)) {
                    if ($line -match '"path"\s+"([^"]+)"') {
                        $lib = ($Matches[1] -replace '\\\\', '\').TrimEnd('\')
                        if ($lib -and $seen.Add($lib)) { $roots.Add($lib) }
                    }
                }
            }
        }
    }
    $drives = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue |
        Where-Object { $_.Name.Length -eq 1 -and $_.Name -match '^[A-Za-z]$' } |
        Select-Object -ExpandProperty Name)
    if ($drives.Count -eq 0) { $drives = @('C','D','E','F','G','H','I','J','K','L','M','N','O','P','Q','R','S','T','U','V','W','X','Y','Z') }
    foreach ($drive in $drives) {
        foreach ($rel in @('SteamLibrary', 'Steam', 'Program Files (x86)\Steam', 'Program Files\Steam', 'Games\Steam', 'Games\SteamLibrary')) {
            $cand = "${drive}:\$rel"
            if ($seen.Add($cand)) { $roots.Add($cand) }
        }
    }
    return @($roots)
}

function Find-KillingFloorInstall {
    foreach ($lib in (Get-KfvrSteamLibraryRoots)) {
        $dir = [IO.Path]::Combine($lib, 'steamapps\common\KillingFloor')
        if ($dir -and (Test-Path -LiteralPath ([IO.Path]::Combine($dir, 'System\KillingFloor.exe')) -ErrorAction SilentlyContinue)) {
            return [IO.Path]::GetFullPath($dir).TrimEnd('\')
        }
    }
    return $null
}

function Find-KfvrSdkUcc {
    param([string]$GameDir = '')
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($GameDir) {
        try {
            $cleanGame = [IO.Path]::GetFullPath($GameDir).TrimEnd('\')
            $candidates.Add([IO.Path]::Combine($cleanGame, 'System\ucc.exe'))
        } catch {}
    }
    foreach ($lib in (Get-KfvrSteamLibraryRoots)) {
        $candidates.Add([IO.Path]::Combine($lib, 'steamapps\common\KillingFloor\System\ucc.exe'))
        $candidates.Add([IO.Path]::Combine($lib, 'steamapps\common\Killing Floor SDK\System\ucc.exe'))
    }
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue)) {
            return [IO.Path]::GetFullPath($p)
        }
    }
    return $null
}

function Get-KfvrMapSearchDirs {
    param([string]$GameDir)
    $dirs = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    if (!$GameDir) { return @() }
    foreach ($sub in @('Maps', 'TestMaps')) {
        $cand = Join-Path $GameDir $sub
        if (Test-Path -LiteralPath $cand) {
            $full = [IO.Path]::GetFullPath($cand).TrimEnd('\')
            if ($seen.Add($full)) { $dirs.Add($full) }
        }
    }
    $sysDir = Join-Path $GameDir 'System'
    $kfIni = Join-Path $sysDir 'KillingFloor.ini'
    if (Test-Path -LiteralPath $kfIni) {
        foreach ($line in (Get-Content -LiteralPath $kfIni -ErrorAction SilentlyContinue)) {
            if ($line -match '^(?i)\s*Paths=(.+\.rom)\s*$') {
                $pat = $Matches[1].Trim().Replace('/', '\')
                $dirPart = Split-Path -Parent $pat
                if ($dirPart) {
                    $resolved = if ([IO.Path]::IsPathRooted($dirPart)) { $dirPart } else { Join-Path $sysDir $dirPart }
                    if (Test-Path -LiteralPath $resolved) {
                        $full = [IO.Path]::GetFullPath($resolved).TrimEnd('\')
                        if ($seen.Add($full)) { $dirs.Add($full) }
                    }
                }
            }
        }
    }
    return @($dirs)
}

function Find-KfvrMapFile {
    param([string]$GameDir, [string]$MapName)
    $clean = ([string]$MapName).Trim() -replace '(?i)\.(rom|ut2)$', ''
    if (!$clean) { return $null }
    foreach ($d in (Get-KfvrMapSearchDirs -GameDir $GameDir)) {
        $p = Join-Path $d "$clean.rom"
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Get-KfvrInstalledMaps {
    param([string]$GameDir)
    $result = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    if ($GameDir) {
        $disk = New-Object System.Collections.Generic.List[string]
        $diskSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($mapsDir in (Get-KfvrMapSearchDirs -GameDir $GameDir)) {
            foreach ($f in (Get-ChildItem -LiteralPath $mapsDir -Filter '*.rom' -File -ErrorAction SilentlyContinue)) {
                $n = [IO.Path]::GetFileNameWithoutExtension($f.Name)
                if (!$n) { continue }
                if ($script:ExcludedSystemMaps -contains $n) { continue }
                if ($n -match '[?"\r\n\t .]') { continue }
                if ($diskSet.Add($n)) { $disk.Add($n) }
            }
        }
        # 1. Official Survival maps first in familiar order
        foreach ($sm in $script:StockMaps) {
            if ($diskSet.Contains($sm) -and $seen.Add($sm)) { $result.Add($sm) }
        }
        # 2. Official Objective (KFO-*) maps next
        foreach ($om in $script:StockObjectiveMaps) {
            if ($diskSet.Contains($om) -and $seen.Add($om)) { $result.Add($om) }
        }
        # 3. All Custom / Steam Workshop maps (KF-*, KFO-*, and non-KF-* names) alphabetically
        foreach ($cm in ($disk | Sort-Object)) {
            if ($seen.Add($cm)) { $result.Add($cm) }
        }
    }
    if ($result.Count -eq 0) {
        foreach ($m in @('KF-Offices','KF-BioticsLab','KF-WestLondon','KF-Farm','KF-Manor','KF-Foundry','KF-Bedlam','KF-Wyre','KF-Hospitalhorrors','KF-MountainPass')) {
            $result.Add($m)
        }
    }
    return @($result)
}

function Get-KfvrIniValue {
    param([string]$Text, [string]$Section, [string]$Key)
    if (!$Text) { return $null }
    $secEsc = [regex]::Escape($Section)
    $keyEsc = [regex]::Escape($Key)
    $secMatch = [regex]::Match($Text, "(?mi)^\[$secEsc\][ \t]*\r?$")
    if (!$secMatch.Success) { return $null }
    $bodyStart = $secMatch.Index + $secMatch.Length
    $nextSec = [regex]::Match($Text.Substring($bodyStart), '(?m)^\[')
    $bodyEnd = if ($nextSec.Success) { $bodyStart + $nextSec.Index } else { $Text.Length }
    $body = $Text.Substring($bodyStart, $bodyEnd - $bodyStart)
    $m = [regex]::Match($body, "(?mi)^$keyEsc=([^\r\n]*)")
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return $null
}

function Read-KfvrSettings {
    param($Layout)
    Ensure-KfvrDirs $Layout
    $defaults = [ordered]@{
        game_dir            = ''
        start_mode          = 'menu'
        map                 = 'KF-Offices'
        difficulty          = 2
        runtime             = 'Auto'
        scale               = 100
        cas_sharpness       = 50
        snap_degrees        = 30
        max_fps             = 144
        physical_reloads    = $true
        smooth_turn         = $false
        left_handed         = $false
        seated_mode         = $false
        head_move           = $true
        full_body_ik        = $false
        holo_sights         = $false
        visor_hud           = $false
        single_round_reload = $false
        dual_auto_reload    = $false
        scope_smoothing     = $true
        wheel_slow_mo       = $false
        hide_bile_blood     = $true
        visual_polish       = $true
        vignette_level      = 0
        cpu_fallback        = $false
        no_mirror           = $false
        desktop_mode        = $false
        join_target         = ''
        host_password       = ''
        host_port           = 7777
        prerelease          = $true
        auto_update_check   = $true
        auto_install_updates = $false
        setup_completed     = $false
        last_played_summary = ''
        umodel_path         = ''
    }
    $path = Join-Path $Layout.DataDir 'settings.json'
    $settingsMtime = [DateTime]::MinValue
    if (Test-Path -LiteralPath $path) {
        try {
            $settingsMtime = (Get-Item -LiteralPath $path).LastWriteTimeUtc
            $parsed = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
            foreach ($k in @($defaults.Keys)) {
                if ($parsed.PSObject.Properties.Name -contains $k) {
                    $defaults[$k] = $parsed.$k
                }
            }
        } catch {}
    }

    # Sync back settings changed inside the 3D headset menu (KFVRUser.ini) if newer.
    $userIni = Join-Path $Layout.ProfileDir 'KFVRUser.ini'
    if (Test-Path -LiteralPath $userIni) {
        try {
            $iniMtime = (Get-Item -LiteralPath $userIni).LastWriteTimeUtc
            if ($iniMtime -gt $settingsMtime) {
                $txt = [IO.File]::ReadAllText($userIni, [Text.Encoding]::Default)
                $sec = 'KFVRGameplay.KFVRWeaponRig'
                $v = Get-KfvrIniValue $txt $sec 'bCfgLeftHanded';    if ($null -ne $v) { $defaults['left_handed']     = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgSmoothTurn';    if ($null -ne $v) { $defaults['smooth_turn']     = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgSeatedMode';    if ($null -ne $v) { $defaults['seated_mode']     = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgHeadMove';      if ($null -ne $v) { $defaults['head_move']       = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgFullBodyIK';    if ($null -ne $v) { $defaults['full_body_ik']    = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgHoloSights';    if ($null -ne $v) { $defaults['holo_sights']     = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgVisorHUD';          if ($null -ne $v) { $defaults['visor_hud']           = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgSingleRoundReload'; if ($null -ne $v) { $defaults['single_round_reload'] = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgDualAutoReload';    if ($null -ne $v) { $defaults['dual_auto_reload']    = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgScopeSmoothing';    if ($null -ne $v) { $defaults['scope_smoothing']     = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgWheelSlowMo';       if ($null -ne $v) { $defaults['wheel_slow_mo']       = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgHideBileBlood';     if ($null -ne $v) { $defaults['hide_bile_blood']     = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'bCfgVisualPolish';      if ($null -ne $v) { $defaults['visual_polish']       = ($v -ieq 'True') }
                $v = Get-KfvrIniValue $txt $sec 'CfgVignetteLevel';  if ($v -match '^\d+$') { $defaults['vignette_level'] = [Math]::Max(0, [Math]::Min(2, [int]$v)) }
                $v = Get-KfvrIniValue $txt $sec 'CfgSnapDegrees';    if ($v -match '^\d+(\.\d+)?$') { $defaults['snap_degrees'] = [Math]::Max(15, [Math]::Min(90, [int][double]$v)) }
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
    # Cap per-eye 32-bit render pixel budget (5.2M GPU / 4.0M CPU, ~2200x2350 max per eye)
    # so NVIDIA D3D9/D3D12 32-bit virtual-address allocations stay safe on high-res HMDs
    # (VD Godlike 3072x3264 -> ~2208x2348 in 32-bit KF1, upscaled crisply by 64-bit AMD CAS).
    $maxPixels = if ($CpuFallback) { [int64]4000000 } else { [int64]5200000 }
    for ($cand = $RequestedScale; $cand -ge 25; $cand--) {
        $cw = if ($cand -eq 100) { $Width } else { [Math]::Max(64, (([int][Math]::Floor($Width * $cand / 100)) -band (-bnot 3))) }
        $ch = if ($cand -eq 100) { $Height } else { [Math]::Max(64, (([int][Math]::Floor($Height * $cand / 100)) -band (-bnot 3))) }
        if ($cw -le 3072 -and $ch -le 3072 -and ([int64]$cw * $ch) -le $maxPixels) {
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
        $trimmed = $body.TrimStart("`r", "`n")
        $newBody = "$nl${Key}=${Value}$nl$trimmed"
    }
    return $Text.Substring(0, $bodyStart) + $newBody + $Text.Substring($bodyEnd)
}

function Prepare-KfvrProfile {
    param($Layout, [string]$GameDir, [int]$MaxFps = 144, $Settings = $null, [switch]$RebuildEngineIni)
    Ensure-KfvrDirs $Layout
    $engineIni = Join-Path $Layout.ProfileDir 'KFVR.ini'
    $userIni   = Join-Path $Layout.ProfileDir 'KFVRUser.ini'
    $srcEngine = Join-Path $GameDir 'System\KillingFloor.ini'
    $srcUser   = Join-Path $GameDir 'System\User.ini'
    if (!(Test-Path -LiteralPath $srcEngine) -or !(Test-Path -LiteralPath $srcUser)) {
        throw 'Launch normal Killing Floor 1 once first so Steam generates KillingFloor.ini and User.ini.'
    }

    $engText = if (!$RebuildEngineIni -and (Test-Path -LiteralPath $engineIni)) { [IO.File]::ReadAllText($engineIni, [Text.Encoding]::Default) } else { [IO.File]::ReadAllText($srcEngine, [Text.Encoding]::Default) }
    $engText = Set-KfvrIniValue $engText 'Engine.Engine' 'RenderDevice' 'D3D9Drv.D3D9RenderDevice'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'UseVSync' 'False'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'MultiSamples' '0'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'Use16bit' 'False'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'Use16bitTextures' 'False'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'UseTripleBuffering' 'False'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'ReduceMouseLag' 'False'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'UsePrecaching' 'False'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'UseCompressedLightmaps' 'True'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'LevelOfAnisotropy' '16'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'UseTrilinear' 'True'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'DefaultTexMipBias' '0.0'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'DetailTexMipBias' '0.0'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'DetailTextures' 'True'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'HighDetailActors' 'True'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'SuperHighDetailActors' 'True'
    $engText = Set-KfvrIniValue $engText 'D3D9Drv.D3D9RenderDevice' 'UseCubemaps' 'True'
    $engText = Set-KfvrIniValue $engText 'Engine.GameEngine' 'CacheSizeMegs' '32'
    $engText = Set-KfvrIniValue $engText 'Engine.LevelInfo' 'MaxClientFrameRate' "$MaxFps.000000"
    $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'StartupFullscreen' 'False'
    # In VR mode the 64-bit KFVRXrHost spectator mirror handles desktop display, so shrink
    # KillingFloor.exe's unused hidden desktop viewport to 640x360 (saves ~80-120 MB of 32-bit
    # virtual address space + TripPostFX buffers on 1440p/4K monitors, preventing OOM on big maps!).
    if ($Settings -and $Settings.desktop_mode) {
        if ($engText -match '(?mi)^WindowedViewportX=(\d+)' -and [int]$Matches[1] -lt 800) {
            $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'WindowedViewportX' '1280'
            $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'WindowedViewportY' '720'
        }
    } else {
        $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'WindowedViewportX' '640'
        $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'WindowedViewportY' '360'
    }
    $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'Bloom' 'False'
    $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'Coronas' 'False'
    $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'AnimMeshDynamicLOD' '0.0'
    $engText = Set-KfvrIniValue $engText 'WinDrv.WindowsClient' 'DrawDistanceLOD' '1.0'
    $engText = Set-KfvrIniValue $engText 'SDLDrv.SDLClient' 'Coronas' 'False'
    if ($Settings -and $Settings.host_port) {
        $port = [Math]::Max(1024, [Math]::Min(65535, [int]$Settings.host_port))
        $engText = Set-KfvrIniValue $engText 'URL' 'Port' "$port"
    }
    if ($engText -match '(?mi)^SoundVolume=0(\.0+)?\r?$') {
        $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'SoundVolume' '0.800000'
        $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'MusicVolume' '0.350000'
    }
    $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'Use3DSound' 'True'
    $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'UseVoIP' 'True'
    $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'UseSpatializedVoice' 'True'
    $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'SpatializedVoiceRadius' '1400'
    $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'UseVAD' 'True'
    $engText = Set-KfvrIniValue $engText 'ALAudio.ALAudioSubsystem' 'EnhancedDenoiser' 'True'
    $engText = Set-KfvrIniValue $engText 'Engine.VoiceChatReplicationInfo' 'bEnableVoiceChat' 'True'
    $engText = Set-KfvrIniValue $engText 'Engine.VoiceChatReplicationInfo' 'bAllowLocalBroadcast' 'True'
    [IO.File]::WriteAllText($engineIni, $engText, [Text.Encoding]::Default)

    $usrText = if (Test-Path -LiteralPath $userIni) { [IO.File]::ReadAllText($userIni, [Text.Encoding]::Default) } else { [IO.File]::ReadAllText($srcUser, [Text.Encoding]::Default) }
    $usrText = Set-KfvrIniValue $usrText 'ROEngine.ROPlayer' 'bUseBlurEffect' 'False'
    $usrText = Set-KfvrIniValue $usrText 'Engine.PlayerController' 'VoiceChatCodec' 'CODEC_96WB'
    $usrText = Set-KfvrIniValue $usrText 'Engine.PlayerController' 'VoiceChatLANCodec' 'CODEC_96WB'
    $usrText = Set-KfvrIniValue $usrText 'Engine.PlayerController' 'bEnableInitialChatRoom' 'True'
    $usrText = Set-KfvrIniValue $usrText 'Engine.PlayerController' 'AutoJoinMask' '7'
    if ($Settings) {
        $hideBile = if ($Settings.hide_bile_blood) { 'False' } else { 'True' }
        $usrText = Set-KfvrIniValue $usrText 'KFMod.KFHumanPawn' 'bUseBlurEffect' $hideBile
        $sec = 'KFVRGameplay.KFVRWeaponRig'
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgLeftHanded'    ([string][bool]$Settings.left_handed)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgSmoothTurn'    ([string][bool]$Settings.smooth_turn)
        $usrText = Set-KfvrIniValue $usrText $sec 'CfgSnapDegrees'    ("$([int]$Settings.snap_degrees).000000")
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgSeatedMode'    ([string][bool]$Settings.seated_mode)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgHeadMove'      ([string][bool]$Settings.head_move)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgFullBodyIK'    ([string][bool]$Settings.full_body_ik)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgHoloSights'    ([string][bool]$Settings.holo_sights)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgVisorHUD'          ([string][bool]$Settings.visor_hud)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgSingleRoundReload' ([string][bool]$Settings.single_round_reload)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgDualAutoReload'    ([string][bool]$Settings.dual_auto_reload)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgScopeSmoothing'    ([string][bool]$Settings.scope_smoothing)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgWheelSlowMo'       ([string][bool]$Settings.wheel_slow_mo)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgHideBileBlood'     ([string][bool]$Settings.hide_bile_blood)
        $usrText = Set-KfvrIniValue $usrText $sec 'bCfgVisualPolish'      ([string][bool]$Settings.visual_polish)
        $usrText = Set-KfvrIniValue $usrText $sec 'CfgVignetteLevel'  ("$([int]$Settings.vignette_level)")
    }
    [IO.File]::WriteAllText($userIni, $usrText, [Text.Encoding]::Default)

    return [pscustomobject]@{ EngineIni = $engineIni; UserIni = $userIni }
}

function Get-KfvrLocalLanIp {
    try {
        $addrs = [Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName()) | Where-Object {
            $_.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork -and
            ![Net.IPAddress]::IsLoopback($_) -and
            $_.ToString() -notlike '169.254.*'
        }
        $pick = $addrs | Select-Object -First 1
        if ($pick) { return $pick.ToString() }
    } catch {}
    return '127.0.0.1'
}

function New-KfvrJoinCode {
    param(
        [string]$HostAddress = '',
        [int]$Port = 7777,
        [string]$Map = 'KF-Offices',
        [string]$Password = '',
        [string]$Version = ''
    )
    if (!$HostAddress) { $HostAddress = Get-KfvrLocalLanIp }
    if (!$Version) { $Version = $script:KfvrVersion }
    $payload = [ordered]@{
        v    = $Version
        host = $HostAddress.Trim()
        port = [Math]::Max(1024, [Math]::Min(65535, $Port))
        map  = $Map
        pw   = $Password
    }
    $json = $payload | ConvertTo-Json -Compress
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    return "KFVR1:$b64"
}

function Parse-KfvrJoinCode {
    param([string]$InputText)
    $raw = if ($null -ne $InputText) { $InputText.Trim() } else { '' }
    if (!$raw) { throw 'Enter a friend join code (KFVR1:...) or server address (IP:port).' }
    if ($raw -like 'KFVR1:*') {
        $b64 = $raw.Substring(6).Trim().Replace('-', '+').Replace('_', '/')
        while (($b64.Length % 4) -ne 0) { $b64 += '=' }
        try {
            $json = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
            $obj = $json | ConvertFrom-Json
        } catch {
            throw 'Invalid KFVR join code. Copy the full KFVR1:... code from your host.'
        }
        if (!$obj.host) { throw 'Join code is missing the host address.' }
        $port = if ($obj.PSObject.Properties.Name -contains 'port' -and $obj.port) { [int]$obj.port } else { 7777 }
        $pw   = if ($obj.PSObject.Properties.Name -contains 'pw' -and $obj.pw) { [string]$obj.pw } else { '' }
        $ver  = if ($obj.PSObject.Properties.Name -contains 'v' -and $obj.v) { [string]$obj.v } else { '' }
        $map  = if ($obj.PSObject.Properties.Name -contains 'map' -and $obj.map) { [string]$obj.map } else { '' }
        $url = "$($obj.host):$port"
        if ($pw) { $url += "?Password=$pw" }
        return [pscustomobject]@{
            IsJoinCode = $true
            Host       = [string]$obj.host
            Port       = $port
            Password   = $pw
            Version    = $ver
            Map        = $map
            Url        = $url
        }
    }
    # Raw host, host:port, or host:port?Password=...
    if ($raw -match '[\s"]') { throw 'Server address cannot contain spaces or quotes.' }
    $addrPart = ($raw -split '\?', 2)[0]
    $hostOnly = $addrPart
    $port = 7777
    if ($addrPart -match '^([^:]+):(\d+)$') {
        $hostOnly = $Matches[1]
        $port = [int]$Matches[2]
    }
    return [pscustomobject]@{
        IsJoinCode = $false
        Host       = $hostOnly
        Port       = $port
        Password   = ''
        Version    = ''
        Map        = ''
        Url        = $raw
    }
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

function Test-KfvrLocalHandsStatus {
    param([string]$GameDir)
    $installed = $false
    $hasArms = $false
    $sdkPresent = $false
    if ($GameDir) {
        $handsPath = Join-Path $GameDir 'System\KFVRLocalHands.u'
        $installed = Test-Path -LiteralPath $handsPath
        if ($installed) {
            try {
                $rawBytes = [IO.File]::ReadAllBytes($handsPath)
                $ascii = [Text.Encoding]::ASCII.GetString($rawBytes)
                $hasArms = $ascii.Contains('NativeHandArmLeft') -and $ascii.Contains('KFVRHandsRev0245')
            } catch {}
        }
        $sdkPresent = [bool](Find-KfvrSdkUcc -GameDir $GameDir)
    }
    return [pscustomobject]@{
        Installed  = $installed
        HasArms    = $hasArms
        SdkPresent = $sdkPresent
        Label      = if ($installed -and $hasArms) { 'Native KF1 hands + forearms installed (KFVRLocalHands.u)' }
                     elseif ($installed) { 'Native KF1 hands installed (will auto-upgrade with real KF1 forearms on launch)' }
                     else { 'Standalone tactical gloves (optional: build local KF1 assets)' }
    }
}

function Test-KfvrLocalWeaponsStatus {
    param([string]$GameDir)
    $installed = $false
    $hasRev0238 = $false
    if ($GameDir) {
        $weapPath = Join-Path $GameDir 'System\KFVRLocalWeapons.u'
        $installed = Test-Path -LiteralPath $weapPath
        if ($installed) {
            try {
                $rawBytes = [IO.File]::ReadAllBytes($weapPath)
                $ascii = [Text.Encoding]::ASCII.GetString($rawBytes)
                $hasRev0238 = $ascii.Contains('KFVRWeaponsRev0238')
            } catch {}
        }
    }
    return [pscustomobject]@{
        Installed  = $installed
        HasRev0238 = $hasRev0238
        Label      = if ($installed -and $hasRev0238) { 'Solid 360-deg VR weapons installed (KFVRLocalWeapons.u - 9 repaired meshes, v0.2.38)' }
                     elseif ($installed) { 'Solid 360-deg VR weapons installed (will auto-upgrade FAL recessed port & furniture repairs on launch)' }
                     else { 'Stock viewmodels (two-sided fallback active; build local assets for solid 360-deg meshes)' }
    }
}

function Find-KfvrUmodel {
    param($Layout, [string]$HintPath = '')
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($HintPath) { $candidates.Add($HintPath) }
    $candidates.Add((Join-Path $Layout.Root 'tools\umodel.exe'))
    $candidates.Add((Join-Path $Layout.Root 'local\tools\umodel.exe'))
    $candidates.Add((Join-Path $Layout.PersistRoot 'tools\umodel.exe'))
    if ($env:USERPROFILE) {
        $candidates.Add((Join-Path $env:USERPROFILE 'Downloads\umodel.exe'))
        $candidates.Add((Join-Path $env:USERPROFILE 'Downloads\umodel_win32\umodel.exe'))
        $candidates.Add((Join-Path $env:USERPROFILE 'Desktop\umodel.exe'))
        $candidates.Add((Join-Path $env:USERPROFILE 'Desktop\umodel_win32\umodel.exe'))
    }
    $cmd = Get-Command umodel.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates.Add($cmd.Source) }
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p)) { return [IO.Path]::GetFullPath($p) }
    }
    return $null
}

function Get-KfvrHandsPrereqs {
    param($Layout, $Settings)
    $kfGame = if ($Settings.game_dir) { [IO.Path]::GetFullPath([string]$Settings.game_dir).TrimEnd('\') } else { '' }
    $gameOk = ($kfGame -and (Test-Path -LiteralPath (Join-Path $kfGame 'System\KillingFloor.exe')))
    $uccPath = if ($gameOk) { Find-KfvrSdkUcc -GameDir $kfGame } else { '' }
    $sdkOk = ($gameOk -and [bool]$uccPath)
    $pyExe = $null
    if (Get-Command py -ErrorAction SilentlyContinue) { $pyExe = (Get-Command py).Source }
    elseif (Get-Command python -ErrorAction SilentlyContinue) { $pyExe = (Get-Command python).Source }
    $umodel = Find-KfvrUmodel -Layout $Layout -HintPath ([string]$Settings.umodel_path)
    $installed = ($gameOk -and (Test-Path -LiteralPath (Join-Path $kfGame 'System\KFVRLocalHands.u')))
    $weaponsInstalled = ($gameOk -and (Test-Path -LiteralPath (Join-Path $kfGame 'System\KFVRLocalWeapons.u')))
    return [pscustomobject]@{
        GameOk           = [bool]$gameOk
        SdkOk            = [bool]$sdkOk
        SdkPath          = $uccPath
        PythonOk         = [bool]($null -ne $pyExe)
        PythonPath       = if ($pyExe) { $pyExe } else { '' }
        UmodelOk         = [bool]($null -ne $umodel)
        UmodelPath       = if ($umodel) { $umodel } else { '' }
        Installed        = [bool]$installed
        WeaponsInstalled = [bool]$weaponsInstalled
        # Pure-Python UKX extractor removes the umodel.exe requirement!
        AllReady         = [bool]($gameOk -and $sdkOk -and ($null -ne $pyExe))
    }
}

function Build-KfvrLocalHands {
    param($Layout, $Settings)
    $kfGame = [IO.Path]::GetFullPath($Settings.game_dir).TrimEnd('\')
    if (!$kfGame -or !(Test-Path -LiteralPath (Join-Path $kfGame 'System\KillingFloor.exe'))) {
        throw 'Select a valid Killing Floor 1 install folder first.'
    }
    $ucc = Find-KfvrSdkUcc -GameDir $kfGame
    if (!$ucc) {
        throw "Killing Floor SDK (ucc.exe) not found in $kfGame\System or any Steam library. Install the free 'Killing Floor SDK' tool in Steam (App ID 1260), then retry."
    }
    $prepScript = Join-Path $Layout.Root 'tools\prepare_native_hands.py'
    if (!(Test-Path -LiteralPath $prepScript)) {
        throw "Local hand builder script missing: $prepScript"
    }
    $pyCmd = $null
    if (Get-Command py -ErrorAction SilentlyContinue) { $pyCmd = @{ Exe = 'py'; Prefix = @('-3') } }
    elseif (Get-Command python -ErrorAction SilentlyContinue) { $pyCmd = @{ Exe = 'python'; Prefix = @() } }
    if (!$pyCmd) {
        throw 'Python 3 was not found in PATH. Install Python 3 from python.org (or Microsoft Store) to build local KF1 assets.'
    }

    # Ensure isolated compiler workspace exists with KFVRMake.ini & KFVRGameplay.u
    $compSys = Join-Path $Layout.Root 'local\compiler\System'
    if (!(Test-Path -LiteralPath $compSys)) { New-Item -ItemType Directory -Path $compSys -Force | Out-Null }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $kfGame 'System') -File -ErrorAction SilentlyContinue)) {
        if ($f.Extension -in @('.dll','.u','.int') -or $f.Name -ieq 'ucc.exe') {
            $dst = Join-Path $compSys $f.Name
            if (!(Test-Path -LiteralPath $dst) -or (Get-Item -LiteralPath $dst).Length -ne $f.Length) {
                Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
            }
        }
    }
    Copy-Item -LiteralPath $ucc -Destination (Join-Path $compSys 'ucc.exe') -Force
    if ($Layout.NetPackageSrc -and (Test-Path -LiteralPath $Layout.NetPackageSrc)) {
        Copy-Item -LiteralPath $Layout.NetPackageSrc -Destination (Join-Path $compSys 'KFVRNetCrossplay.u') -Force
    }
    Copy-Item -LiteralPath $Layout.PackageSrc -Destination (Join-Path $compSys 'KFVRGameplay.u') -Force
    $defIni = [IO.File]::ReadAllText((Join-Path $kfGame 'System\Default.ini'), [Text.Encoding]::Default)
    $iniLines = New-Object System.Collections.Generic.List[string]
    foreach ($line in ($defIni -split "`r?`n")) {
        if ($line -match '^(?i)EditPackages=(.+)$') {
            $pkg = $Matches[1].Trim()
            if (!(Test-Path -LiteralPath (Join-Path $compSys "$pkg.u"))) { continue }
        }
        if ($line -match '^(?i)Paths=(.+)$') {
            $val = $Matches[1].Trim() -replace '\\', '/'
            if ($val -match '^(?i)\.\./system/') { $line = 'Paths=../System/*.u' }
            elseif ($val.StartsWith('../')) { $line = 'Paths=' + (Join-Path $kfGame $val.Substring(3)) }
        }
        $iniLines.Add($line)
    }
    $lastEdit = -1
    for ($i = 0; $i -lt $iniLines.Count; $i++) { if ($iniLines[$i] -match '^(?i)EditPackages=') { $lastEdit = $i } }
    if ($lastEdit -ge 0) { $iniLines.Insert($lastEdit + 1, 'EditPackages=KFVRNetCrossplay'); $iniLines.Insert($lastEdit + 2, 'EditPackages=KFVRGameplay') } else { $iniLines.Add('EditPackages=KFVRNetCrossplay'); $iniLines.Add('EditPackages=KFVRGameplay') }
    $cfgText = ($iniLines -join "`r`n") + "`r`n"
    foreach ($n in @('KFVRMake.ini','Default.ini','KillingFloor.ini')) {
        [IO.File]::WriteAllText((Join-Path $compSys $n), $cfgText, [Text.Encoding]::ASCII)
    }
    Copy-Item -LiteralPath (Join-Path $kfGame 'System\defuser.ini') -Destination (Join-Path $compSys 'User.ini') -Force

    $args = @($pyCmd.Prefix) + @($prepScript, '--game', $kfGame)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $pyCmd.Exe @args 2>&1
        $ec = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    if ($ec -ne 0) {
        throw ("Local native hands build failed (exit $ec):`r`n" + (($out | ForEach-Object { "$_" }) -join "`r`n"))
    }
    $built = Join-Path $Layout.Root 'local\native-hands\KFVRLocalHands.u'
    if (!(Test-Path -LiteralPath $built)) { throw "Expected output missing: $built" }
    $dstHands = Join-Path $kfGame 'System\KFVRLocalHands.u'
    Copy-Item -LiteralPath $built -Destination $dstHands -Force
    return $dstHands
}

function Build-KfvrLocalWeapons {
    param($Layout, $Settings)
    $kfGame = [IO.Path]::GetFullPath($Settings.game_dir).TrimEnd('\')
    if (!$kfGame -or !(Test-Path -LiteralPath (Join-Path $kfGame 'System\KillingFloor.exe'))) {
        throw 'Select a valid Killing Floor 1 install folder first.'
    }
    $ucc = Find-KfvrSdkUcc -GameDir $kfGame
    if (!$ucc) {
        throw "Killing Floor SDK (ucc.exe) not found in $kfGame\System or any Steam library. Install the free 'Killing Floor SDK' tool in Steam (App ID 1260), then retry."
    }
    $prepScript = Join-Path $Layout.Root 'tools\prepare_local_weapons.py'
    if (!(Test-Path -LiteralPath $prepScript)) {
        throw "Local 360-degree weapon builder script missing: $prepScript"
    }
    $pyCmd = $null
    if (Get-Command py -ErrorAction SilentlyContinue) { $pyCmd = @{ Exe = 'py'; Prefix = @('-3') } }
    elseif (Get-Command python -ErrorAction SilentlyContinue) { $pyCmd = @{ Exe = 'python'; Prefix = @() } }
    if (!$pyCmd) {
        throw 'Python 3 was not found in PATH. Install Python 3 from python.org (or Microsoft Store) to build local KF1 assets.'
    }

    $args = @($pyCmd.Prefix) + @($prepScript, '--game', $kfGame, '--ucc', $ucc, '--install')
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $pyCmd.Exe @args 2>&1
        $ec = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    if ($ec -ne 0) {
        throw ("Local 360-degree weapon build failed (exit $ec):`r`n" + (($out | ForEach-Object { "$_" }) -join "`r`n"))
    }
    $dstWeapons = Join-Path $kfGame 'System\KFVRLocalWeapons.u'
    if (!(Test-Path -LiteralPath $dstWeapons)) { throw "Expected output missing: $dstWeapons" }
    return $dstWeapons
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
        $mapsCount = @(Get-KfvrInstalledMaps -GameDir $Settings.game_dir).Count
        $hands = Test-KfvrLocalHandsStatus -GameDir $Settings.game_dir
        $weaps = Test-KfvrLocalWeaponsStatus -GameDir $Settings.game_dir
        $lines.Add("[OK] Killing Floor 1 (build 1065) verified ($mapsCount maps) at: $($Settings.game_dir)")
        $lines.Add("[INFO] Hands: $($hands.Label)")
        $lines.Add("[INFO] Weapons: $($weaps.Label)")
    } else {
        $ok = $false
        foreach ($iss in $gameCheck.Issues) { $lines.Add("[FAIL] $iss") }
    }

    # 3. OpenXR headset probe (informational if Desktop Companion mode is toggled)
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
                $casInfo = if ([int]$Settings.cas_sharpness -gt 0) { ", AMD CAS $($Settings.cas_sharpness)%" } else { ', AMD CAS Off' }
                $scaleInfo = if ($eff.Adjusted) { " -> auto-fit $($eff.Scale)% ($($eff.Width)x$($eff.Height)$casInfo)" } else { " at $($eff.Scale)% ($($eff.Width)x$($eff.Height)$casInfo)" }
                $lines.Add("[OK] OpenXR headset ready: $rt / $sys (${w}x${h} per eye$scaleInfo)")
                if ($probe.FallbackNote) { $lines.Add("[INFO] $($probe.FallbackNote)") }
            } else {
                if (!$Settings.desktop_mode) { $ok = $false }
                $rt = if ($probe.Json -and $probe.Json.runtime) { $probe.Json.runtime } else { $Settings.runtime }
                $err = if ($probe.Json -and $probe.Json.error) { $probe.Json.error } else { "exit $($probe.Code)" }
                $lines.Add("[WARN] No active headset detected on $rt ($err). Connect Quest Link / Virtual Desktop / SteamVR before VR launch (or enable Desktop Companion mode).")
            }
        } catch {
            if (!$Settings.desktop_mode) { $ok = $false }
            $lines.Add("[WARN] OpenXR check error: $($_.Exception.Message)")
        }
    }

    # 4. Persistent profile & overlays
    $lines.Add("[INFO] Persistent profile: $($Layout.ProfileDir)")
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
    $kfGame = [IO.Path]::GetFullPath($Settings.game_dir).TrimEnd('\')
    $kfExe = Join-Path $kfGame 'System\KillingFloor.exe'
    if (!(Test-Path -LiteralPath $kfExe)) { throw "KillingFloor.exe not found under $kfGame" }
    if (@(Get-Process KillingFloor -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $kfExe }).Count) {
        throw 'KillingFloor.exe is already running. Close it (or click Repair / Stop) before launching.'
    }
    Stop-Process -Name KFVRXrHost -Force -ErrorAction SilentlyContinue

    $mode = [string]$Settings.start_mode
    $diff = [int]$Settings.difficulty
    if ($mode -eq 'menu') {
        # Exclusive West London Church Hub Main Menu (fixed Altar board, permanently open free Trader,
        # permanent 3D Rig Editor alcove, permanent corridor Firing Range, and Co-op Lobby).
        $map = 'KF-WestLondon'
        if (!(Test-Path -LiteralPath (Join-Path $kfGame "Maps\$map.rom"))) {
            foreach ($cand in @('KF-Biohazard', 'KF-Stronghold', 'KF-Aperture', 'KF-Offices')) {
                if (Test-Path -LiteralPath (Join-Path $kfGame "Maps\$cand.rom")) { $map = $cand; break }
            }
        }
    } else {
        $map = [string]$Settings.map
    }
    $url  = ''
    $summaryLabel = ''

    if ($mode -eq 'join') {
        $parsedJoin = Parse-KfvrJoinCode -InputText ([string]$Settings.join_target)
        if ($parsedJoin.Version -and $parsedJoin.Version -ne $Layout.Version) {
            throw "Version mismatch! The host is running $($parsedJoin.Version), but you have $($Layout.Version). Everyone in a co-op match needs the same KFVR version."
        }
        $url = $parsedJoin.Url
        if ($Settings.desktop_mode) {
            $sep = if ($url -like '*?*') { '?' } else { '?' }
            $url += "${sep}KFVRDesktop=1"
        }
        $summaryLabel = "Join $($parsedJoin.Host):$($parsedJoin.Port)"
    } else {
        $map = ($map.Trim()) -replace '(?i)\.(rom|ut2)$', ''
        if (!(Find-KfvrMapFile -GameDir $kfGame -MapName $map)) { throw "Map not found: $map.rom (checked Maps\, TestMaps\, and KillingFloor.ini Paths=)" }
        $gameType = if ($map -like 'KFO-*') { 'KFStoryGame.KFStoryGameInfo' } else { 'KFMod.KFGameType' }
        $url = "$map.rom?Game=$gameType?Mutator=KFVRNetCrossplay.KFVRCrossplayMutator?Difficulty=$diff"
        if ($Settings.desktop_mode) {
            $url += '?KFVRDesktop=1'
            if ($mode -eq 'listen') {
                $url += '?Listen'
                if ($Settings.host_password) { $url += "?GamePassword=$($Settings.host_password)" }
            }
            if ($mode -eq 'sandbox') { $url += '?KFVRSandbox=1' }
        } else {
            if ($mode -eq 'menu')    { $url += '?KFVRMenu=1' }
            if ($mode -eq 'listen')  {
                $url += '?Listen'
                if ($Settings.host_password) { $url += "?GamePassword=$($Settings.host_password)" }
            }
            if ($mode -eq 'sandbox') { $url += '?KFVRSandbox=1' }
            if ($Settings.physical_reloads) { $url += '?KFVRPhysicalReloads=1' }
        }
        $modeShort = switch ($mode) { 'menu' { 'Church Hub' } 'listen' { "Host $map" } 'sandbox' { "Sandbox $map" } default { "Solo $map" } }
        $summaryLabel = if ($Settings.desktop_mode) { "$modeShort (Desktop)" } else { $modeShort }
    }

    Write-KfvrOperation -Layout $Layout -State 'running' -Message 'Staging KFVRNetCrossplay.u + KFVRGameplay.u and syncing persistent VR INI profile...'
    if (!(Test-Path -LiteralPath $Layout.NetPackageSrc)) { throw "Missing required mod file: $($Layout.NetPackageSrc)" }
    if (!(Test-Path -LiteralPath $Layout.PackageSrc)) { throw "Missing required mod file: $($Layout.PackageSrc)" }
    $netDst = Join-Path $kfGame 'System\KFVRNetCrossplay.u'
    Copy-Item -LiteralPath $Layout.NetPackageSrc -Destination "$netDst.tmp" -Force
    Move-Item -LiteralPath "$netDst.tmp" -Destination $netDst -Force
    $pkgDst = Join-Path $kfGame 'System\KFVRGameplay.u'
    $pkgTmp = "$pkgDst.tmp"
    Copy-Item -LiteralPath $Layout.PackageSrc -Destination $pkgTmp -Force
    Move-Item -LiteralPath $pkgTmp -Destination $pkgDst -Force
    # If user previously built KFVRLocalHands.u without the v0.2.35 real KF1 forearm meshes,
    # automatically rebuild it once in ~5 seconds so they get authentic KF1 sleeves seamlessly!
    $handsStat = Test-KfvrLocalHandsStatus -GameDir $kfGame
    $weapStat  = Test-KfvrLocalWeaponsStatus -GameDir $kfGame
    if (($handsStat.Installed -and !$handsStat.HasArms) -or ($weapStat.Installed -and !$weapStat.HasRev0238)) {
        $handsPrereqs = Get-KfvrHandsPrereqs -Layout $Layout -Settings $Settings
        if ($handsPrereqs.AllReady) {
            if ($handsStat.Installed -and !$handsStat.HasArms) {
                try {
                    Write-KfvrOperation -Layout $Layout -State 'running' -Message 'Upgrading local KFVRLocalHands.u with authentic KF1 forearms...'
                    Build-KfvrLocalHands -Layout $Layout -Settings $Settings | Out-Null
                } catch {
                    Write-Host "Optional KFVRLocalHands forearm upgrade skipped: $($_.Exception.Message)"
                }
            }
            if ($weapStat.Installed -and !$weapStat.HasRev0238) {
                try {
                    Write-KfvrOperation -Layout $Layout -State 'running' -Message 'Upgrading local KFVRLocalWeapons.u with recessed FAL ejection port & repairs...'
                    Build-KfvrLocalWeapons -Layout $Layout -Settings $Settings | Out-Null
                } catch {
                    Write-Host "Optional KFVRLocalWeapons upgrade skipped: $($_.Exception.Message)"
                }
            }
        }
    }
    $prof = Prepare-KfvrProfile -Layout $Layout -GameDir $kfGame -MaxFps ([int]$Settings.max_fps) -Settings $Settings

    $Settings.last_played_summary = $summaryLabel
    Save-KfvrSettings -Layout $Layout -Settings $Settings

    # Desktop Companion Mode: flat-screen play with VR multiplayer body IK visibility (no headset required)
    if ($Settings.desktop_mode) {
        $cli = "$url -windowed ini=$($prof.EngineIni) userini=$($prof.UserIni)"
        Write-KfvrOperation -Layout $Layout -State 'running' -Message "Killing Floor Desktop Companion active ($summaryLabel). Close Killing Floor to end session."
        Write-Host "Launching Killing Floor Desktop Companion ($url)..."
        $proc = Start-Process -FilePath $kfExe -ArgumentList $cli -WorkingDirectory (Join-Path $kfGame 'System') -PassThru
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 0) { throw "Killing Floor Desktop Companion exited with code $($proc.ExitCode)." }
        return
    }

    foreach ($req in @($Layout.LauncherExe, $Layout.RuntimeDll, $Layout.XrHostExe, $Layout.LoaderDll)) {
        if (!(Test-Path -LiteralPath $req)) { throw "Missing required mod file: $req" }
    }

    Write-KfvrOperation -Layout $Layout -State 'running' -Message 'Checking OpenXR headset connection...'
    $probe = Invoke-KfvrXrProbe -XrHostExe $Layout.XrHostExe -Runtime $Settings.runtime
    if (!$probe.Ok) {
        $rt = if ($probe.Json -and $probe.Json.runtime) { $probe.Json.runtime } else { 'your OpenXR runtime' }
        $err = if ($probe.Json -and $probe.Json.error) { $probe.Json.error } else { "exit code $($probe.Code)" }
        throw "VR headset not connected to $rt ($err). Connect your headset in Virtual Desktop / SteamVR / Quest Link first (or toggle Desktop Companion mode)."
    }
    if ($probe.FallbackNote) { Write-Host $probe.FallbackNote }

    $reqScale = [Math]::Max(25, [Math]::Min(100, [int]$Settings.scale))
    $casSharp = [Math]::Max(0, [Math]::Min(100, [int]$Settings.cas_sharpness))
    $eff = Resolve-KfvrEffectiveScale -Width ([int]$probe.Json.eye_width) -Height ([int]$probe.Json.eye_height) -RequestedScale $reqScale -CpuFallback ([bool]$Settings.cpu_fallback)
    if ($eff.Adjusted) {
        Write-Host "Auto-adjusted render scale from ${reqScale}% to $($eff.Scale)% ($($eff.Width)x$($eff.Height) per eye) to fit native bridge."
    }

    $launchArgs = @(
        '--game', $kfGame,
        '--dll', $Layout.RuntimeDll,
        '--host', $Layout.XrHostExe,
        '--url', $url,
        '--engine-ini', $prof.EngineIni,
        '--user-ini', $prof.UserIni,
        '--log-dir', $Layout.LogDir,
        '--scale', "$($eff.Scale)",
        '--cas-sharpness', "$casSharp",
        '--snap-degrees', "$([int]$Settings.snap_degrees)"
    )
    if ($Settings.smooth_turn)  { $launchArgs += '--smooth-turn' }
    if ($Settings.cpu_fallback) { $launchArgs += '--cpu' }
    if ($Settings.no_mirror)    { $launchArgs += '--no-mirror' }

    $prevXrEnv = $env:XR_RUNTIME_JSON
    try {
        if ($probe.XrRuntimeEnv) { $env:XR_RUNTIME_JSON = $probe.XrRuntimeEnv }
        $rtLabel = if ($probe.Json -and $probe.Json.runtime) { $probe.Json.runtime } else { $Settings.runtime }
        $hostNote = if ($mode -eq 'listen') { " | Port $($Settings.host_port) (UDP)" } else { '' }
        Write-KfvrOperation -Layout $Layout -State 'running' -Message "Killing Floor VR active ($summaryLabel • $($eff.Width)x$($eff.Height) • CAS ${casSharp}% • $rtLabel$hostNote). Close Killing Floor to end session."
        Write-Host "Launching Killing Floor VR ($summaryLabel, Scale $($eff.Scale)%, CAS ${casSharp}%, $rtLabel)..."
        $launchLogPath = Join-Path $Layout.LogDir 'launcher-last.log'
        $prevEap = $ErrorActionPreference
        $launchLines = New-Object System.Collections.Generic.List[string]
        try {
            $ErrorActionPreference = 'Continue'
            & $Layout.LauncherExe @launchArgs 2>&1 | ForEach-Object {
                $line = $_.ToString()
                $launchLines.Add($line)
                Write-Host $line
            }
            $exitCode = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $prevEap
        }
        try {
            [IO.File]::WriteAllText($launchLogPath, ($launchLines -join "`r`n"), (New-Object Text.UTF8Encoding($false)))
        } catch {}
        if ($exitCode -ne 0) {
            $errLine = ($launchLines | Where-Object { $_ -match 'error:|FAIL|exception' } | Select-Object -Last 1)
            if (!$errLine) { $errLine = ($launchLines | Where-Object { $_.Trim().Length -gt 0 } | Select-Object -Last 1) }
            $detail = if ($errLine) { " ($errLine)" } else { '' }
            throw "KFVR exited with code $exitCode$detail. Click 'Bug report ZIP' or 'Repair' to recover."
        }
    } finally {
        if ($null -eq $prevXrEnv) { Remove-Item Env:XR_RUNTIME_JSON -ErrorAction SilentlyContinue }
        else { $env:XR_RUNTIME_JSON = $prevXrEnv }
    }
}

function Stop-KfvrSession {
    $closed = 0
    foreach ($p in @(Get-Process -Name KillingFloor -ErrorAction SilentlyContinue)) {
        try {
            if ($p.CloseMainWindow()) { $p.WaitForExit(4000) | Out-Null }
            if (!$p.HasExited) { $p.Kill() }
            $closed++
        } catch {}
    }
    foreach ($p in @(Get-Process -Name KFVRXrHost, KFVRLaunch -ErrorAction SilentlyContinue)) {
        try { $p.Kill(); $closed++ } catch {}
    }
    return $closed
}

function Repair-KfvrAfterCrash {
    param($Layout, $Settings)
    Ensure-KfvrDirs $Layout
    $notes = New-Object System.Collections.Generic.List[string]
    $killed = Stop-KfvrSession
    $notes.Add("1. Closed $killed lingering KillingFloor / KFVR process(es).")

    $cleaned = 0
    foreach ($dir in @($Layout.DataDir, $Layout.ProfileDir)) {
        foreach ($tmp in @(Get-ChildItem -LiteralPath $dir -Filter '*.tmp' -File -ErrorAction SilentlyContinue)) {
            Remove-Item -LiteralPath $tmp.FullName -Force -ErrorAction SilentlyContinue
            $cleaned++
        }
    }
    $notes.Add("2. Cleared $cleaned temporary lock/staging file(s).")

    $gameCheck = Test-KfvrGameInstall -GameDir $Settings.game_dir
    if ($gameCheck.Ok) {
        $notes.Add('3. Verified stock Killing Floor 1 (build 1065) binaries are intact and unmodified.')
        if ($Layout.NetPackageSrc -and (Test-Path -LiteralPath $Layout.NetPackageSrc)) {
            Copy-Item -LiteralPath $Layout.NetPackageSrc -Destination (Join-Path $Settings.game_dir 'System\KFVRNetCrossplay.u') -Force
        }
        if (Test-Path -LiteralPath $Layout.PackageSrc) {
            Copy-Item -LiteralPath $Layout.PackageSrc -Destination (Join-Path $Settings.game_dir 'System\KFVRGameplay.u') -Force
            $notes.Add("4. Re-staged fresh KFVRNetCrossplay.u + KFVRGameplay.u ($($Layout.Version)).")
        }
        $prof = Prepare-KfvrProfile -Layout $Layout -GameDir $Settings.game_dir -MaxFps ([int]$Settings.max_fps) -Settings $Settings -RebuildEngineIni
        $notes.Add("5. Rebuilt clean KFVR.ini while preserving your VR settings & height calibration in KFVRUser.ini.")
    } else {
        $notes.Add('3. [WARN] Killing Floor 1 install check reported issues: ' + ($gameCheck.Issues -join '; '))
    }
    $notes.Add('Repair complete. Normal Killing Floor and KFVR are ready.')
    return ($notes -join "`r`n")
}

function Protect-KfvrLogText {
    param([string]$Text)
    if (!$Text) { return '' }
    $out = $Text
    if ($env:USERNAME) {
        $uEsc = [regex]::Escape($env:USERNAME)
        $out = [regex]::Replace($out, "(?i)([A-Z]:\\Users\\)$uEsc", '$1<USER>')
        $out = [regex]::Replace($out, "(?i)\b$uEsc\b", '<USER>')
    }
    if ($env:COMPUTERNAME) {
        $cEsc = [regex]::Escape($env:COMPUTERNAME)
        $out = [regex]::Replace($out, "(?i)\b$cEsc\b", '<PC>')
    }
    $out = [regex]::Replace($out, 'KFVR1:[A-Za-z0-9_-]+', 'KFVR1:<redacted>')
    $out = [regex]::Replace($out, '(?i)(Password|GamePassword)=[^\s?&"]+', '$1=<redacted>')
    $out = [regex]::Replace($out, 'id=[0-9a-fA-F]{16,}', 'id=<redacted>')
    $out = [regex]::Replace($out, '\b\d{1,3}(?:\.\d{1,3}){3}(?::\d{2,5})?\b', '<IP>')
    return $out
}

function Save-KfvrDiagnosticsZip {
    param($Layout, $Settings)
    Ensure-KfvrDirs $Layout
    $desktop = [Environment]::GetFolderPath('Desktop')
    $outDir = if ($desktop -and (Test-Path -LiteralPath $desktop)) { $desktop } else { Join-Path $Layout.LogDir 'feedback' }
    if (!(Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
    $stamp = [DateTime]::Now.ToString('yyyyMMdd-HHmmss')
    $stage = Join-Path $Layout.LogDir "diag-stage-$stamp"
    $zipPath = Join-Path $outDir "KFVR-BugReport-$stamp.zip"
    New-Item -ItemType Directory -Path $stage -Force | Out-Null

    try {
        $check = Invoke-KfvrSetupCheck -Layout $Layout -Settings $Settings
        $os = try { (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption } catch { [Environment]::OSVersion.VersionString }
        $gpus = try { @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object { "$($_.Name) (driver $($_.DriverVersion))" }) -join '; ' } catch { 'Unknown' }
        $cpu = try { (Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1 -ExpandProperty Name) } catch { 'Unknown' }

        $rep = New-Object System.Collections.Generic.List[string]
        $rep.Add("Killing Floor 1 VR Anonymized Bug Report ($($Layout.Version))")
        $rep.Add("Generated UTC: $([DateTime]::UtcNow.ToString('o'))")
        $rep.Add("OS:  $os")
        $rep.Add("CPU: $cpu")
        $rep.Add("GPU: $gpus")
        $rep.Add("Game Dir: $($Settings.game_dir)")
        $rep.Add("Profile Dir: $($Layout.ProfileDir)")
        $rep.Add("Mode=$($Settings.start_mode) Map=$($Settings.map) Diff=$($Settings.difficulty) Runtime=$($Settings.runtime) Scale=$($Settings.scale)% CAS=$($Settings.cas_sharpness)% Desktop=$($Settings.desktop_mode) CpuFallback=$($Settings.cpu_fallback) NoMirror=$($Settings.no_mirror)")
        $rep.Add("VR Prefs: LeftHanded=$($Settings.left_handed) Seated=$($Settings.seated_mode) SmoothTurn=$($Settings.smooth_turn) PhysReloads=$($Settings.physical_reloads) SingleRound=$($Settings.single_round_reload) DualAuto=$($Settings.dual_auto_reload) ScopeSmooth=$($Settings.scope_smoothing) WheelSlowMo=$($Settings.wheel_slow_mo) FullBodyIK=$($Settings.full_body_ik) HoloSights=$($Settings.holo_sights) VisorHUD=$($Settings.visor_hud) HideBileBlood=$($Settings.hide_bile_blood) Vignette=$($Settings.vignette_level)")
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
        foreach ($tailName in @('launcher-last.log', 'kfvr_xrhost.log', 'kfvr_bridge.log')) {
            $tailPath = Join-Path $Layout.LogDir $tailName
            if (Test-Path -LiteralPath $tailPath) {
                $tailLines = @(Get-Content -LiteralPath $tailPath -Tail 25 -ErrorAction SilentlyContinue)
                if ($tailLines.Count -gt 0) {
                    $rep.Add('')
                    $rep.Add("=== $tailName (last $($tailLines.Count) lines) ===")
                    foreach ($tl in $tailLines) { $rep.Add($tl) }
                }
            }
        }
        try {
            $cutoff = (Get-Date).AddHours(-24)
            $crashEvents = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000; StartTime = $cutoff } -MaxEvents 40 -ErrorAction SilentlyContinue |
                Where-Object { $_.Message -match 'KillingFloor\.exe|KFVRXrHost\.exe|KFVRLaunch\.exe' } |
                Select-Object -First 5)
            if ($crashEvents.Count -gt 0) {
                $rep.Add('')
                $rep.Add('=== Recent Windows Crash Events (Application EventID 1000) ===')
                foreach ($ev in $crashEvents) {
                    $rep.Add("[$($ev.TimeCreated.ToUniversalTime().ToString('o'))]")
                    foreach ($ml in ($ev.Message -split "`r?`n")) {
                        if ($ml -match 'Faulting application|Faulting module|Exception code|Fault offset|Faulting process|Report Id') {
                            $rep.Add("  $($ml.Trim())")
                        }
                    }
                }
            }
        } catch {}
        $repText = Protect-KfvrLogText ($rep -join "`r`n")
        [IO.File]::WriteAllText((Join-Path $stage 'Report.txt'), $repText, (New-Object Text.UTF8Encoding($false)))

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
                $content = Protect-KfvrLogText $content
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

function Compare-KfvrTagNewer {
    param([string]$CandidateTag, [string]$CurrentTag)
    $m1 = [regex]::Match("$CandidateTag", '(\d+)\.(\d+)\.(\d+)')
    $m2 = [regex]::Match("$CurrentTag", '(\d+)\.(\d+)\.(\d+)')
    if (!$m1.Success -or !$m2.Success) { return ($CandidateTag -ne $CurrentTag) }
    $v1 = [Version]::new([int]$m1.Groups[1].Value, [int]$m1.Groups[2].Value, [int]$m1.Groups[3].Value)
    $v2 = [Version]::new([int]$m2.Groups[1].Value, [int]$m2.Groups[2].Value, [int]$m2.Groups[3].Value)
    if ($v1 -gt $v2) { return $true }
    if ($v1 -lt $v2) { return $false }
    # Same major.minor.patch: stable beats preview/alpha/beta
    $c1Pre = ($CandidateTag -match '-')
    $c2Pre = ($CurrentTag -match '-')
    return (!$c1Pre -and $c2Pre)
}

function Check-KfvrUpdates {
    param([bool]$IncludePrerelease = $true, [int]$TimeoutSec = 8)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $uri = "https://api.github.com/repos/$($script:KfvrRepo)/releases?per_page=15"
    $headers = @{ 'User-Agent' = "KFVR-Launcher/$($script:KfvrVersion)"; 'Accept' = 'application/vnd.github+json' }
    $resp = Invoke-WebRequest -UseBasicParsing -Uri $uri -Headers $headers -TimeoutSec $TimeoutSec
    $parsed = ConvertFrom-Json -InputObject $resp.Content
    $releases = New-Object System.Collections.Generic.List[object]
    foreach ($item in $parsed) {
        if ($item) { $releases.Add($item) }
    }
    $filtered = @($releases | Where-Object { !$_.draft -and ($IncludePrerelease -or !$_.prerelease) })
    if ($filtered.Count -eq 0) {
        return [pscustomobject]@{
            UpdateAvailable = $false
            LatestTag       = $script:KfvrVersion
            Url             = "https://github.com/$($script:KfvrRepo)/releases"
            DownloadUrl     = ''
            AssetName       = ''
            AssetSizeMb     = 0.0
            Summary         = ''
            Message         = "No published releases found. Current: $($script:KfvrVersion)."
        }
    }
    $best = $filtered[0]
    foreach ($rel in $filtered) {
        if (Compare-KfvrTagNewer -CandidateTag $rel.tag_name -CurrentTag $best.tag_name) { $best = $rel }
    }
    $newer = Compare-KfvrTagNewer -CandidateTag $best.tag_name -CurrentTag $script:KfvrVersion

    $dlUrl = ''
    $assetName = ''
    $sizeMb = 0.0
    if ($best.PSObject.Properties['assets'] -and $best.assets) {
        $assetList = New-Object System.Collections.Generic.List[object]
        foreach ($a in $best.assets) { if ($a) { $assetList.Add($a) } }
        $zipAsset = @($assetList | Where-Object { $_.name -like 'KillingFloor-VR-*-win.zip' }) | Select-Object -First 1
        if (!$zipAsset) {
            $zipAsset = @($assetList | Where-Object { $_.name -like '*.zip' }) | Select-Object -First 1
        }
        if ($zipAsset -and $zipAsset.browser_download_url -like "https://github.com/$($script:KfvrRepo)/releases/download/*") {
            $dlUrl = [string]$zipAsset.browser_download_url
            $assetName = [string]$zipAsset.name
            if ($zipAsset.PSObject.Properties['size'] -and $zipAsset.size) {
                $sizeMb = [Math]::Round(([double]$zipAsset.size / 1MB), 2)
            }
        }
    }

    $summary = ''
    if ($best.PSObject.Properties['body'] -and $best.body) {
        $lines = New-Object System.Collections.Generic.List[string]
        foreach ($rawLine in (([string]$best.body) -split "`r?`n")) {
            $clean = $rawLine.Trim()
            if (!$clean -or $clean.StartsWith('### Verification') -or $clean.StartsWith('## ')) { continue }
            $clean = [regex]::Replace($clean, '\*\*(.*?)\*\*', '$1')
            $clean = [regex]::Replace($clean, '`([^`]*)`', '$1')
            $lines.Add($clean)
            if ($lines.Count -ge 6) { break }
        }
        $summary = ($lines -join "`n")
        if ($summary.Length -gt 480) { $summary = $summary.Substring(0, 477) + '...' }
    }

    $sizeNote = if ($sizeMb -gt 0) { " ($sizeMb MB)" } else { '' }
    $msg = if ($newer) { "New release available: $($best.tag_name)$sizeNote (installed: $($script:KfvrVersion))." } else { "Up to date ($($script:KfvrVersion))." }
    return [pscustomobject]@{
        UpdateAvailable = $newer
        LatestTag       = [string]$best.tag_name
        Url             = [string]$best.html_url
        DownloadUrl     = $dlUrl
        AssetName       = $assetName
        AssetSizeMb     = $sizeMb
        Summary         = $summary
        Message         = $msg
    }
}

function Test-KfvrCanSelfUpdate {
    param($Layout)
    if (!$Layout -or !$Layout.IsRelease) { return $false }
    if (Test-Path -LiteralPath (Join-Path $Layout.Root '.git')) { return $false }
    return $true
}

function Stage-KfvrSelfUpdate {
    param(
        $Layout,
        $Settings,
        [Parameter(Mandatory)][string]$DownloadUrl,
        [Parameter(Mandatory)][string]$TargetTag,
        [switch]$AllowLocalZip
    )
    if (!(Test-KfvrCanSelfUpdate -Layout $Layout)) {
        throw 'In-place auto-update only runs on extracted release installs (not inside a git development checkout).'
    }
    $isLocal = $AllowLocalZip -and (Test-Path -LiteralPath $DownloadUrl)
    if (!$isLocal) {
        $expectedPrefix = "https://github.com/$($script:KfvrRepo)/releases/download/"
        if (!$DownloadUrl.StartsWith($expectedPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Refused unverified update URL: $DownloadUrl"
        }
    }

    $stageRoot = Join-Path $Layout.DataDir 'update_stage'
    if (Test-Path -LiteralPath $stageRoot) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null

    $zipPath = Join-Path $stageRoot 'release.zip'
    if ($isLocal) {
        Copy-Item -LiteralPath $DownloadUrl -Destination $zipPath -Force
    } else {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object Net.WebClient
        try {
            $wc.Headers.Add('User-Agent', "KFVR-Launcher/$($script:KfvrVersion)")
            $wc.DownloadFile($DownloadUrl, $zipPath)
        } finally {
            $wc.Dispose()
        }
    }

    $zipInfo = Get-Item -LiteralPath $zipPath
    if (!$zipInfo -or $zipInfo.Length -lt 250000) {
        throw 'Downloaded update archive was incomplete or corrupt.'
    }

    $extractDir = Join-Path $stageRoot 'extracted'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $extractDir)

    # Support either flat zip root or single top-level directory
    $payloadDir = $extractDir
    if (!(Test-Path -LiteralPath (Join-Path $payloadDir 'launcher\KFVR-Launcher.ps1'))) {
        $subDirs = @(Get-ChildItem -LiteralPath $extractDir -Directory)
        if ($subDirs.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $subDirs[0].FullName 'launcher\KFVR-Launcher.ps1'))) {
            $payloadDir = $subDirs[0].FullName
        }
    }

    $required = @(
        'bin\x86\KFVRLaunch.exe',
        'bin\x86\KFVRRuntime.dll',
        'bin\x64\KFVRXrHost.exe',
        'package\KFVRNetCrossplay.u',
        'package\KFVRGameplay.u',
        'launcher\KFVR-Core.ps1',
        'launcher\KFVR-Worker.ps1',
        'launcher\KFVR-Launcher.ps1'
    )
    foreach ($rel in $required) {
        if (!(Test-Path -LiteralPath (Join-Path $payloadDir $rel))) {
            throw "Update archive failed integrity check (missing $rel)."
        }
    }

    Stop-KfvrSession | Out-Null

    $applyScript = Join-Path $stageRoot 'apply_update.ps1'
    $applyBody = @'
param(
    [Parameter(Mandatory)][string]$PayloadDir,
    [Parameter(Mandatory)][string]$TargetRoot,
    [string]$GameDir = '',
    [Parameter(Mandatory)][string]$TargetTag,
    [string]$DataDir = '',
    [int]$ParentPid = 0,
    [switch]$NoRelaunch
)
$ErrorActionPreference = 'Stop'

if ($ParentPid -gt 0) {
    for ($w = 0; $w -lt 40; $w++) {
        $p = Get-Process -Id $ParentPid -ErrorAction SilentlyContinue
        if (!$p) { break }
        Start-Sleep -Milliseconds 200
    }
}

$files = Get-ChildItem -LiteralPath $PayloadDir -Recurse -File
foreach ($f in $files) {
    $rel = $f.FullName.Substring($PayloadDir.Length).TrimStart('\','/')
    $dst = Join-Path $TargetRoot $rel
    $dstDir = Split-Path -Parent $dst
    if (!(Test-Path -LiteralPath $dstDir)) {
        New-Item -ItemType Directory -Path $dstDir -Force | Out-Null
    }
    $copied = $false
    for ($try = 0; $try -lt 6; $try++) {
        try {
            Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
            $copied = $true
            break
        } catch {
            Start-Sleep -Milliseconds 350
        }
    }
    if (!$copied) { throw "Failed to update file: $dst" }
}

# Also stage freshly updated KFVRNetCrossplay.u + KFVRGameplay.u directly into Killing Floor System folder if configured
if ($GameDir -and (Test-Path -LiteralPath (Join-Path $GameDir 'System\KillingFloor.exe'))) {
    foreach ($uName in @('KFVRNetCrossplay.u', 'KFVRGameplay.u')) {
        $pkgSrc = Join-Path $TargetRoot "package\$uName"
        $pkgDst = Join-Path $GameDir "System\$uName"
        if (Test-Path -LiteralPath $pkgSrc) {
            try { Copy-Item -LiteralPath $pkgSrc -Destination $pkgDst -Force } catch {}
        }
    }
}

# Remove downloaded zip & extracted payload immediately (zero Downloads or staging clutter!)
$stageRoot = Split-Path -Parent $PayloadDir
if ($stageRoot -and (Split-Path -Leaf $stageRoot) -eq 'extracted') { $stageRoot = Split-Path -Parent $stageRoot }
$zipFile = Join-Path $stageRoot 'release.zip'
$extDir  = Join-Path $stageRoot 'extracted'
if (Test-Path -LiteralPath $zipFile) { Remove-Item -LiteralPath $zipFile -Force -ErrorAction SilentlyContinue }
if (Test-Path -LiteralPath $extDir)  { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }

if ($DataDir) {
    $resPath = Join-Path $DataDir 'update_result.json'
    @{ tag = $TargetTag; utc = ([DateTime]::UtcNow.ToString('o')); ok = $true } | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $resPath -Encoding UTF8
}

if (!$NoRelaunch) {
    $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $launcher = Join-Path $TargetRoot 'launcher\KFVR-Launcher.ps1'
    if (Test-Path -LiteralPath $launcher) {
        Start-Process -FilePath $psExe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-STA','-WindowStyle','Hidden','-File',$launcher,'-JustUpdated',$TargetTag) -WorkingDirectory $TargetRoot | Out-Null
    }
}
'@
    [IO.File]::WriteAllText($applyScript, $applyBody, (New-Object Text.UTF8Encoding($false)))

    $meta = [ordered]@{
        apply_script = $applyScript
        payload_dir  = $payloadDir
        target_root  = $Layout.Root
        game_dir     = if ($Settings -and $Settings.game_dir) { [string]$Settings.game_dir } else { '' }
        target_tag   = $TargetTag
        data_dir     = $Layout.DataDir
        utc          = [DateTime]::UtcNow.ToString('o')
    }
    $metaPath = Join-Path $stageRoot 'pending_update.json'
    [IO.File]::WriteAllText($metaPath, ($meta | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($false)))
    return [pscustomobject]$meta
}

function Start-KfvrApplyStagedUpdate {
    param(
        [Parameter(Mandatory)]$Layout,
        [int]$ParentPid = 0,
        [switch]$NoRelaunch,
        [switch]$Wait
    )
    $metaPath = Join-Path $Layout.DataDir 'update_stage\pending_update.json'
    if (!(Test-Path -LiteralPath $metaPath)) { throw 'No staged update metadata found.' }
    $meta = Get-Content -LiteralPath $metaPath -Raw | ConvertFrom-Json
    $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argList = @(
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', [string]$meta.apply_script,
        '-PayloadDir', [string]$meta.payload_dir,
        '-TargetRoot', [string]$meta.target_root,
        '-TargetTag', [string]$meta.target_tag,
        '-DataDir', [string]$meta.data_dir,
        '-ParentPid', "$ParentPid"
    )
    if ($meta.game_dir) { $argList += @('-GameDir', [string]$meta.game_dir) }
    if ($NoRelaunch)    { $argList += '-NoRelaunch' }
    if ($Wait) {
        $p = Start-Process -FilePath $psExe -ArgumentList $argList -WindowStyle Hidden -PassThru -Wait
        if ($p.ExitCode -ne 0) { throw "Update applier exited with code $($p.ExitCode)." }
    } else {
        Start-Process -FilePath $psExe -ArgumentList $argList -WindowStyle Hidden | Out-Null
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
        foreach ($pkg in @('KFVRNetCrossplay.u', 'KFVRGameplay.u', 'KFVRLocalHands.u', 'KFVRLocalWeapons.u')) {
            $u = Join-Path $d "System\$pkg"
            if (Test-Path -LiteralPath $u) {
                Remove-Item -LiteralPath $u -Force
                $removed += $u
            }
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
