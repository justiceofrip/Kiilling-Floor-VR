@echo off
cd /d "%~dp0"
if exist "%~dp0KFVR-Launcher.exe" (
    start "" "%~dp0KFVR-Launcher.exe" %*
    exit /b 0
)
if exist "%~dp0build\launcher\KFVR-Launcher.exe" (
    start "" "%~dp0build\launcher\KFVR-Launcher.exe" %*
    exit /b 0
)
start "" /b powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0launcher\KFVR-Launcher.ps1" %*
