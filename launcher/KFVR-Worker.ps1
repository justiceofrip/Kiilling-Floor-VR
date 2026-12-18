[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RootDir,
    [Parameter(Mandatory)][ValidateSet('Launch','Stop','Validate','Diagnostics','UpdateCheck','Uninstall')][string]$Action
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
        'Diagnostics' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Collecting logs and OpenXR diagnostics ZIP...'
            $zip = Save-KfvrDiagnosticsZip -Layout $layout -Settings $settings
            Write-KfvrOperation -Layout $layout -State 'diagnostics_ready' -Message "Saved diagnostics archive:`r`n$zip`r`nAttach this ZIP when reporting issues on Discord or GitHub."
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
        'Uninstall' {
            Write-KfvrOperation -Layout $layout -State 'running' -Message 'Removing staged KFVRGameplay.u from Killing Floor...'
            Stop-KfvrSession | Out-Null
            $removed = @(Uninstall-KfvrMod -GameDir $settings.game_dir)
            $msg = if ($removed.Count -gt 0) { 'Removed: ' + ($removed -join ', ') + '. Stock Killing Floor files were untouched.' } else { 'KFVRGameplay.u was not found in your Killing Floor install (already clean).' }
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
