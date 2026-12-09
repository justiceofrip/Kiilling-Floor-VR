# Testing

## Native C++ tests (x86 and x64)

```powershell
.\Build.ps1 -Architecture x86
.\Build.ps1 -Architecture x64
```

Both scripts configure, build, and run `ctest --output-on-failure`:
- **x86 (17 tests)**: core math, stereo culling, UE2 camera matrices, IPC/frame/input protocols, controller locomotion, sample clock, finger poses, tracked weapon math, OpenXR action bindings, MinHook x86 `__thiscall` trampoline ABI (`NativeAbi`), and launcher entry-gate/file-identity self-test (`LaunchGate`).
- **x64 (15 tests)**: all portable core/IPC/OpenXR action tests plus `KFVRXrHost.exe`.

## UnrealScript build & commandlet tests

```powershell
py -3.12 tools\build_scripts.py --game 'F:\SteamLibrary\steamapps\common\KillingFloor'
```

Compiles `KFVRGameplay.u` in an isolated SDK copy and runs 15 UCC commandlet test suites covering live magazine ledgers, magnetic insertion guidance, magazine pull-out, action rails, dual-pistol feeds/magazines, pistol/SCAR stock compatibility, two-hand support grips, melee swings, throw velocity, and arm geometry.

## OpenXR headset smoke check (optional)

```powershell
.\build\x64\KFVRXrHost.exe --probe
.\build\x64\KFVRXrHost.exe --test-scene --seconds 10
```

## Live game launch

```powershell
.\Check-KFVR.ps1 -Game 'F:\SteamLibrary\steamapps\common\KillingFloor'
.\Play-KFVR.ps1 -Game 'F:\SteamLibrary\steamapps\common\KillingFloor'
```

Use `-Sandbox` for god mode + paused Zed spawning during weapon/reload testing.
