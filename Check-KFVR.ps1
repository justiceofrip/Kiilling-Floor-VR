[CmdletBinding()]
param([string]$Game = 'F:\SteamLibrary\steamapps\common\KillingFloor')
$ErrorActionPreference = 'Stop'

$expected = @{
    'System\KillingFloor.exe' = 'e4110d7c2b4971a764fc2ff0af457fff362aaf38d38f16f58e1cac5cbfb9876e'
    'System\Core.dll'         = '570c6edc97a61d3f8ae8096e30b1ec8860d1239d05f4f532e65965cd1660953c'
    'System\D3D9Drv.dll'      = '13e554b730f246d5361742348eb1c1409cf5068d027374121ee4d3d61cb79690'
}
$failed = $false
foreach ($rel in $expected.Keys) {
    $full = Join-Path $Game $rel
    if (!(Test-Path -LiteralPath $full)) { Write-Host "MISSING: $full"; $failed = $true; continue }
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $full).Hash.ToLowerInvariant()
    if ($hash -ne $expected[$rel]) { Write-Host "HASH MISMATCH: $rel ($hash)"; $failed = $true }
    else { Write-Host "OK: $rel (KF 1065)" }
}
foreach ($rel in @('build\x86\KFVRLaunch.exe','build\x86\KFVRRuntime.dll','build\x64\KFVRXrHost.exe','build\x64\runtime\openxr\win64\openxr_loader.dll','build\unrealscript\KFVRGameplay.u')) {
    $full = Join-Path $PSScriptRoot $rel
    if (Test-Path -LiteralPath $full) { Write-Host "OK: $rel" }
    else { Write-Host "MISSING: $rel"; $failed = $true }
}
if ($failed) { throw 'KFVR verification failed. See missing/mismatched items above.' }
Write-Host 'All KFVR runtime binaries, UnrealScript package, and audited KF 1065 hashes verified.'
