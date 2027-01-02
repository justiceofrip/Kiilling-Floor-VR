@echo off
setlocal EnableDelayedExpansion
title Killing Floor 1 VR + Flatscreen Crossplay Dedicated Server

:: ============================================================================
:: Killing Floor 1 VR + Flatscreen Crossplay Dedicated Server Launcher
:: - Runs on ANY Windows PC with Killing Floor 1 installed (NO VR headset needed!)
:: - Vanilla flatscreen Steam players join with ZERO mod install (UE2.5 auto-streams
::   KFVRGameplay.u via ServerPackages so flat players see full VR IK automatically!)
:: - VR players join from VR Main Menu -> Join Multiplayer OR KFVR-Launcher.exe!
:: ============================================================================

set "SCRIPT_DIR=%~dp0"
set "MAP=KF-WestLondon"
set "DIFFICULTY=2"
set "GAMELENGTH=1"
set "PORT=7777"
set "CHURCH_HUB=1"

:: Locate KillingFloor install automatically (or pass as first argument)
set "KF_DIR=%~1"
if "%KF_DIR%"=="" (
    for %%D in (
        "C:\Program Files (x86)\Steam\steamapps\common\KillingFloor"
        "C:\SteamLibrary\steamapps\common\KillingFloor"
        "D:\SteamLibrary\steamapps\common\KillingFloor"
        "E:\SteamLibrary\steamapps\common\KillingFloor"
        "F:\SteamLibrary\steamapps\common\KillingFloor"
    ) do (
        if exist "%%~D\System\ucc.exe" set "KF_DIR=%%~D"
    )
)

if not exist "%KF_DIR%\System\ucc.exe" (
    echo [ERROR] Could not find Killing Floor System\ucc.exe.
    echo Usage: Start-KFVR-DedicatedServer.bat "C:\Path\To\KillingFloor"
    pause
    exit /b 1
)

:: Locate KFVRGameplay.u relative to release folder or repo build folder
set "PKG_SRC="
if exist "%SCRIPT_DIR%package\KFVRGameplay.u" set "PKG_SRC=%SCRIPT_DIR%package\KFVRGameplay.u"
if exist "%SCRIPT_DIR%..\build\unrealscript\KFVRGameplay.u" set "PKG_SRC=%SCRIPT_DIR%..\build\unrealscript\KFVRGameplay.u"
if exist "%SCRIPT_DIR%..\package\KFVRGameplay.u" set "PKG_SRC=%SCRIPT_DIR%..\package\KFVRGameplay.u"

if not "%PKG_SRC%"=="" (
    echo [KFVR] Staging KFVRGameplay.u into "%KF_DIR%\System\"...
    copy /Y "%PKG_SRC%" "%KF_DIR%\System\KFVRGameplay.u" >nul
)

if not exist "%KF_DIR%\System\KFVRGameplay.u" (
    echo [ERROR] KFVRGameplay.u not found in "%KF_DIR%\System\".
    pause
    exit /b 1
)

:: Prepare isolated KFVR-Dedicated.ini (disables dead GameSpy PORTSWAP assert & registers ServerPackages=KFVRGameplay)
set "DED_INI=%KF_DIR%\System\KFVR-Dedicated.ini"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$src = '%KF_DIR%\System\KillingFloor.ini'; if (!(Test-Path $src)) { $src = '%KF_DIR%\System\Default.ini' }; " ^
  "$txt = [IO.File]::ReadAllText($src, [Text.Encoding]::Default); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^UplinkToGamespy=.*$', 'UplinkToGamespy=False'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^bRestartServerOnPortSwap=.*$', 'bRestartServerOnPortSwap=False'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^OldQueryPortNumber=.*$', 'OldQueryPortNumber=0'); " ^
  "if ($txt -notmatch '(?mi)^ServerPackages=KFVRGameplay\s*$') { $txt = [regex]::Replace($txt, '(?mi)(\[Engine\.GameEngine\]\r?\n)', \"`$1ServerPackages=KFVRGameplay`r`n\", 1) }; " ^
  "[IO.File]::WriteAllText('%DED_INI%', $txt, [Text.Encoding]::Default)"

set "URL=%MAP%.rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=%DIFFICULTY%?GameLength=%GAMELENGTH%?KFVRMenu=%CHURCH_HUB%"
echo ============================================================================
echo  Killing Floor 1 VR + Flatscreen Crossplay Dedicated Server
echo  Game Dir : %KF_DIR%
echo  Map      : %MAP%  (Church Hub=%CHURCH_HUB%, Difficulty=%DIFFICULTY%)
echo  UDP Port : %PORT%  (Forward UDP 7777, 7778, 7787, 20560 for internet play)
echo  Flatscreen friends: ZERO mod install required - joins directly via IP/Steam!
echo ============================================================================

pushd "%KF_DIR%\System"
ucc.exe server "%URL%" ini=KFVR-Dedicated.ini -port=%PORT% -nohomedir
popd
endlocal
