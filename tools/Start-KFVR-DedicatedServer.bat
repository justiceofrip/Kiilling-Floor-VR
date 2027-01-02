@echo off
setlocal EnableDelayedExpansion
title Killing Floor 1 VR + Flatscreen Crossplay Dedicated Server

:: ============================================================================
:: Killing Floor 1 VR + Flatscreen Crossplay Dedicated Server Launcher
:: - Runs on ANY Windows PC with Killing Floor 1 installed (NO VR headset needed!)
:: - Vanilla flatscreen Steam players join with ZERO mod install: UE2.5 auto-streams
::   ONLY the tiny KFVRNetCrossplay.u (~201 KB, seconds over stock KF1!) so
::   flatscreen players see full 3P VR IK, 30 finger bones & spine lean automatically!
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

:: Locate tiny KFVRNetCrossplay.u (~201 KB) relative to release folder or repo build folder
set "PKG_SRC="
if exist "%SCRIPT_DIR%package\KFVRNetCrossplay.u" set "PKG_SRC=%SCRIPT_DIR%package\KFVRNetCrossplay.u"
if exist "%SCRIPT_DIR%..\build\unrealscript\KFVRNetCrossplay.u" set "PKG_SRC=%SCRIPT_DIR%..\build\unrealscript\KFVRNetCrossplay.u"
if exist "%SCRIPT_DIR%..\package\KFVRNetCrossplay.u" set "PKG_SRC=%SCRIPT_DIR%..\package\KFVRNetCrossplay.u"

if not "%PKG_SRC%"=="" (
    echo [KFVR] Staging tiny KFVRNetCrossplay.u into "%KF_DIR%\System\"...
    copy /Y "%PKG_SRC%" "%KF_DIR%\System\KFVRNetCrossplay.u" >nul
)

if not exist "%KF_DIR%\System\KFVRNetCrossplay.u" (
    echo [ERROR] KFVRNetCrossplay.u not found in "%KF_DIR%\System\".
    pause
    exit /b 1
)

:: Prepare isolated KFVR-Dedicated.ini (disables dead GameSpy PORTSWAP assert, raises download rate, registers ServerPackages=KFVRNetCrossplay ONLY!)
set "DED_INI=%KF_DIR%\System\KFVR-Dedicated.ini"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$src = '%KF_DIR%\System\KillingFloor.ini'; if (!(Test-Path $src)) { $src = '%KF_DIR%\System\Default.ini' }; " ^
  "$txt = [IO.File]::ReadAllText($src, [Text.Encoding]::Default); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^UplinkToGamespy=.*$', 'UplinkToGamespy=False'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^bRestartServerOnPortSwap=.*$', 'bRestartServerOnPortSwap=False'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^OldQueryPortNumber=.*$', 'OldQueryPortNumber=0'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^AllowDownloads=.*$', 'AllowDownloads=True'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^MaxClientRate=.*$', 'MaxClientRate=100000'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^MaxInternetClientRate=.*$', 'MaxInternetClientRate=50000'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^bEnableVoiceChat=.*$', 'bEnableVoiceChat=True'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^bAllowLocalBroadcast=.*$', 'bAllowLocalBroadcast=True'); " ^
  "$txt = [regex]::Replace($txt, '(?mi)^ServerPackages=KFVRGameplay\r?\n', ''); " ^
  "if ($txt -notmatch '(?mi)^ServerPackages=KFVRNetCrossplay\s*$') { $txt = [regex]::Replace($txt, '(?mi)(\[Engine\.GameEngine\]\r?\n)', \"`$1ServerPackages=KFVRNetCrossplay`r`n\", 1) }; " ^
  "[IO.File]::WriteAllText('%DED_INI%', $txt, [Text.Encoding]::Default)"

set "URL=%MAP%.rom?Game=KFMod.KFGameType?Mutator=KFVRNetCrossplay.KFVRCrossplayMutator?Difficulty=%DIFFICULTY%?GameLength=%GAMELENGTH%?KFVRMenu=%CHURCH_HUB%"
echo ============================================================================
echo  Killing Floor 1 VR + Flatscreen Crossplay Dedicated Server
echo  Game Dir : %KF_DIR%
echo  Map      : %MAP%  (Church Hub=%CHURCH_HUB%, Difficulty=%DIFFICULTY%)
echo  UDP Port : %PORT%  (Forward UDP 7777, 7778, 7787, 20560 for internet play)
echo  Flatscreen friends: ZERO mod install - auto-downloads tiny KFVRNetCrossplay.u!
echo ============================================================================

pushd "%KF_DIR%\System"
ucc.exe server "%URL%" ini=KFVR-Dedicated.ini -port=%PORT% -nohomedir
popd
endlocal
