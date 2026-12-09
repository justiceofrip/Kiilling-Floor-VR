# Building Killing Floor VR

Run commands from the repository root in a short writable path without spaces (e.g. `C:\KFVR`).

## Prerequisites

- **Windows x64** and your own installed **Killing Floor 1** (audited build 1065).
- **Killing Floor SDK** (Steam Tools, App ID `1260`) for `System\ucc.exe`.
- **Visual Studio 2022/2026** with Desktop C++ x86/x64 tools, Windows SDK, CMake 3.24+, and Ninja.
- **Python 3.12 x64** (`py -3.12`) for UnrealScript compilation and staging scripts.
- **SteamVR** (or another Windows D3D11 OpenXR runtime) for headset play.

## 1. Supply the x64 OpenXR loader

Build `openxr_loader.dll` from [OpenXR SDK 1.1.61](https://github.com/KhronosGroup/OpenXR-SDK/tree/release-1.1.61) into `runtime/openxr/win64/openxr_loader.dll`:

```powershell
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vsInstall = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
& (Join-Path $vsInstall 'Common7\Tools\Launch-VsDevShell.ps1') -VsInstallationPath $vsInstall -Arch amd64 -HostArch amd64 -SkipAutomaticLocation

git clone --branch release-1.1.61 --depth 1 https://github.com/KhronosGroup/OpenXR-SDK.git local/openxr-sdk
git -C local/openxr-sdk checkout --detach 5267613edf3d937e3d77556a106a65c2f82b25c6
$pyExe = & py -3.12 -c 'import sys; print(sys.executable)'
cmake -S local/openxr-sdk -B local/openxr-sdk-build -G Ninja -DCMAKE_BUILD_TYPE=Release -DDYNAMIC_LOADER=ON -DBUILD_TESTING=OFF "-DPython3_EXECUTABLE=$pyExe"
cmake --build local/openxr-sdk-build --target openxr_loader --parallel 4
New-Item -ItemType Directory -Path runtime/openxr/win64 -Force | Out-Null
Copy-Item -LiteralPath local/openxr-sdk-build/src/loader/openxr_loader.dll -Destination runtime/openxr/win64/openxr_loader.dll
```

## 2. Build C++ runtime (x86) and OpenXR host (x64)

```powershell
.\Build.ps1 -Architecture x86
.\Build.ps1 -Architecture x64
```

This builds and tests:
- `build/x86/KFVRRuntime.dll` — persistent in-process UE2 + D3D9On12 VR runtime
- `build/x86/KFVRLaunch.exe` — persistent launcher & pre-entry gate
- `build/x64/KFVRXrHost.exe` — persistent x64 OpenXR presenter

## 3. Build UnrealScript gameplay package

```powershell
$kfGame = 'F:\SteamLibrary\steamapps\common\KillingFloor'
py -3.12 tools\build_scripts.py --game $kfGame
```

This compiles `build/unrealscript/KFVRGameplay.u` in an isolated copy of the SDK and runs all UnrealScript commandlet tests.

## 4. Optional native Killing Floor hands

Obtain UE Viewer (`umodel_64.exe`) independently and run:

```powershell
py -3.12 tools\prepare_native_hands.py --game $kfGame --umodel 'C:\Tools\umodel\umodel_64.exe'
```

## 5. Verify and play

```powershell
.\Check-KFVR.ps1 -Game $kfGame
.\Play-KFVR.ps1 -Game $kfGame
```
