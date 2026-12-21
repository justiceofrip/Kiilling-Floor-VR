[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RootDir,
    [Parameter(Mandatory)][ValidateSet('Launch','Stop','Validate','Diagnostics','Repair','UpdateCheck','SelfUpdate','BuildHands','Uninstall')][string]$Action
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'KFVR-Core.ps1')

$layout = Get-KfvrLayout -RootDir $RootDir
Ensure-KfvrDirs $layout
$settings = Read-KfvrSettings -Layout $layout

try {
    switch ($Action) {
        'Validate' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Running setup & OpenXR headset check...'
            $res = Invoke-KfvrSetupCheck -Layout $layout -Settings $settings
            $state = if ($res.Ok) { 'ok' } else { 'warn' }
            Write-KfvrOperation -Layout $layout -State $state -Message $res.Summary
            Write-Output $res.Summary
        }
        'Launch' {
            Invoke-KfvrLaunch -Layout $layout -Settings $settings
            Write-KfvrOperation -Layout $layout -State 'ok' -Message 'Killing Floor VR session closed cleanly.'
        }
        'Stop' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Stopping Killing Floor VR session...'
            $n = Stop-KfvrSession
            $msg = if ($n -gt 0) { "Stopped $n running KFVR / KillingFloor process(es)." } else { 'No active Killing Floor VR session was running.' }
            Write-KfvrOperation -Layout $layout -State 'ok' -Message $msg
            Write-Output $msg
        }
        'Repair' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Running post-crash cleanup and verification...'
            $rep = Repair-KfvrAfterCrash -Layout $layout -Settings $settings
            Write-KfvrOperation -Layout $layout -State 'ok' -Message $rep
            Write-Output $rep
        }
        'Diagnostics' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Collecting anonymized logs and OpenXR diagnostics ZIP...'
            $zip = Save-KfvrDiagnosticsZip -Layout $layout -Settings $settings
            Write-KfvrOperation -Layout $layout -State 'diagnostics_ready' -Message "Saved anonymized bug-report ZIP to Desktop:`r`n$zip`r`nPersonal paths, usernames, IPs, and passwords were redacted. Review before sharing on Discord/GitHub."
            Write-Output $zip
        }
        'UpdateCheck' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Checking GitHub releases for updates...'
            $upd = Check-KfvrUpdates -IncludePrerelease ([bool]$settings.prerelease)
            $state = if ($upd.UpdateAvailable) { 'update_available' } else { 'ok' }
            $msg = if ($upd.UpdateAvailable) { "$($upd.Message)`r`n$($upd.Url)" } else { $upd.Message }
            Write-KfvrOperation -Layout $layout -State $state -Message $msg
            Write-Output $msg
        }
        'SelfUpdate' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Checking latest Killing Floor VR release on GitHub...'
            $upd = Check-KfvrUpdates -IncludePrerelease ([bool]$settings.prerelease) -TimeoutSec 15
            if (!$upd.UpdateAvailable) {
                Write-KfvrOperation -Layout $layout -State 'ok' -Message "Already up to date ($($layout.Version))."
                Write-Output $upd.Message
                break
            }
            if (!$upd.DownloadUrl) {
                throw "Release $($upd.LatestTag) has no downloadable ZIP asset yet. Open $($upd.Url) to check."
            }
            Write-KfvrOperation -Layout $layout -State 'running' -Message "Downloading $($upd.LatestTag) ($($upd.AssetSizeMb) MB) in place (nothing saved to Downloads)..."
            $staged = Stage-KfvrSelfUpdate -Layout $layout -Settings $settings -DownloadUrl $upd.DownloadUrl -TargetTag $upd.LatestTag
            Write-KfvrOperation -Layout $layout -State 'update_ready' -Message "Verified $($staged.target_tag). Installing update in place and restarting launcher..."
            Write-Output $staged.target_tag
        }
        'BuildHands' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Building local KF1 native hands (KFVRLocalHands.u) from your installed game assets...'
            $dst = Build-KfvrLocalHands -Layout $layout -Settings $settings
            $msg = "Built and installed local authentic KF1 hands:`r`n$dst`r`nYour next VR session will automatically use native Killing Floor gloved hands!"
            Write-KfvrOperation -Layout $layout -State 'ok' -Message $msg
            Write-Output $msg
        }
        'Uninstall' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Removing staged KFVR packages from Killing Floor...'
            Stop-KfvrSession | Out-Null
            $removed = @(Uninstall-KfvrMod -GameDir $settings.game_dir)
            $msg = if ($removed.Count -gt 0) { 'Removed: ' + ($removed -join ', ') + '. Stock Killing Floor files were untouched.' } else { 'No KFVR packages were found in your Killing Floor install (already clean).' }
            Write-KfvrOperation -Layout $layout -State 'ok' -Message $msg
            Write-Output $msg
        }
    }
} catch {
    $errMsg = $_.Exception.Message
    Write-KfvrOperation -Layout $layout -State 'error' -Message $errMsg
    Write-Error $errMsg
    exit 1
}
