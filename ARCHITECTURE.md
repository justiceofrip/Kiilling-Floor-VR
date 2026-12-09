# Architecture

## Overview

Killing Floor 1 (`KillingFloor.exe`, `Core.dll`, `Engine.dll`, `D3D9Drv.dll`) is 32-bit x86 running UE2 (version 128 / licensee 29) on non-Ex Direct3D 9. Windows OpenXR runtimes such as SteamVR expose an x64 loader.

The runtime pipeline is:

`KFVRLaunch.exe (x86)` → `KillingFloor.exe + KFVRRuntime.dll (x86)` → `D3D9On12 GPU stereo pair (or D3D9 CPU fallback)` → `D3D11 shared texture + FrameChannel IPC` → `KFVRXrHost.exe (x64 OpenXR)`

Gameplay, hands, weapon visuals, magnetic reload rails, holsters, status card, and trader UI run in UnrealScript (`KFVRGameplay.u`) layered cleanly on top of the stock Killing Floor classes.

## Persistent Native Runtime (`src/native/`)

- **Pre-entry startup (`KFVRLaunch.cpp` + `KFVRRuntime.cpp`)**: Launches `KillingFloor.exe` suspended, verifies the audited KF 1065 PE hashes, loads `KFVRRuntime.dll` via a small pre-entry gate outside `DllMain`, restores the original entry bytes, and intercepts `D3D9Drv.dll`'s `Direct3DCreate9` import to route through `Direct3DCreate9On12` (with `--cpu` fallback). There is no session duration limit.
- **In-process UE2 reflection (`Ue2Reflection.cpp`)**: Verifies `Core.dll`'s `UObject`/`FName` accessor signatures once and resolves `UProperty` offsets and `FName` IDs directly in-process. `RefreshWorld()` dynamically tracks the active `KFPlayerController`, `UViewport`, `LevelInfo`, `Pawn`, and `KFVRWeaponRig` across menus, deaths, respawns, and map transitions.
- **Minimal engine hooks (7 total)**:
  1. `UGameEngine::Draw` — marks valid local viewport draw passes
  2. `FPlayerSceneNode::Render` — tracks player scene depth
  3. `FLevelSceneNode::Render` — renders both asymmetric OpenXR eye views via `FAuxRenderTarget` + `FCameraSceneNode` (`NativeCamera.cpp`) with exact RHI state preservation + optional D3D9 radial **Comfort Vignette** (`IDirect3DStateBlock9` state-preserving overlay driven by live motion/turning), skipping the redundant desktop world render when the desktop eye mirror is active
  4. `UD3D9RenderDevice::Present` — transfers the stereo pair over D3D9On12 GPU textures (or CPU fallback) and blits the MSAA-compatible eye mirror to the backbuffer
  5. `UViewport::ReadInput` — marks fresh `PlayerTick` input timing
  6. `UObject::ProcessEvent` — drives `KFVRWeaponRig.Tick` (144-byte tracking including head rotation, 28-byte haptics, and 24-byte `LiveSettings` live accessibility bridge), `PlayerController.PlayerTick` locomotion (HMD/body direction, stick swap, seated crouch), and generic stock-weapon `RenderOverlays` suppression + `ClientStopFire` trigger hold/release
  7. `UObject::CallFunction` — drives `PlayerController.UpdateRotation` snap/smooth turning (respecting live `LiveSettings` snap angle, smooth speed, and stick swap) and stack-safe generic 6DoF weapon overrides (`WeaponFire.AdjustAim`, `WeaponFire.GetFireStart`, and `Pawn.EyePosition` during `ModeDoFire`/`DoFireEffect`)
- **Reset & lifecycle resilience (`NativeEyeBridge.cpp`)**: `IDirect3DDevice9::Reset` releases default-pool eye/mirror resources without closing the OpenXR IPC channel, and menus/deaths/map transitions cleanly skip frames until a living local pawn returns.

## Persistent OpenXR Host (`src/xr/`, `src/ipc/`, `src/graphics/d3d11/`)

- `KFVRXrHost.exe --ipc --persistent` opens the OpenXR D3D11 session, registers 10 OpenXR interaction profiles (`Actions.h`: Quest/Touch, Valve Index, Pico 4, Pico Neo 3, HP Reverb G2, HTC Vive Focus 3/XR Elite, HTC Vive Cosmos, WMR, HTC Vive Wands, Khronos Simple) with automatic capacitive-touch fallback, publishes controller/HMD poses over `FrameChannel`, copies incoming shared GPU pairs into the stereo swapchains, and runs until Killing Floor exits (or OpenXR requests exit).
- Retained-frame reprojection preserves each frame's original render poses and FOVs (never substituting new poses on old images).

## UnrealScript Gameplay (`unrealscript/KFVRGameplay/Classes/`)

- **`KFVRDevMutator`**: Runs real Killing Floor waves by default (`?KFVRSandbox=1` enables god mode + paused Zed spawning). Upgrades audited weapons to specialized adapters and registers **every other `KFWeapon`** directly for generic 6DoF VR tracking.
- **`KFVRWeaponRig` + `KFVRWeaponVisual`**: Persists VR accessibility config in `config(KFVRUser)` and streams `LiveSettings` to C++ every tick (Left-Handed dominant swap with mirrored holsters & Wrist PDA, Snap/Smooth turn & speeds, Head/Body move, Standing/Seated `+35 cm` offset, Swap Thumbsticks). Manages up to 16 inventory slots, body holsters, hands (`KFVRHandVisual`), tactile wrist PDA (`KFVRStatusDisplay`), 6DoF weapon flashlight (`KFVRFlashlight`), two-hand rifle & pistol stabilization, and outlier fixes (`LAW` aim gate, `HuskGun` charge/release, `ShotGunLightFire` reroute).
- **Physical reloads & specialized adapters**:
  - Audited firearms (`Single`, `Deagle`, `MK23`, `Bullpup`, `SCAR`, `Dualies`) feature comfy magnetic magazine insertion rails (`KFVRMagazineGuide`, `KFVRManualReload`, `KFVRMagazineState`, `KFVRMagazinePull`, `KFVRActionRail`, `KFVRDualBeltReload`), plus hip-dip auto-reload across all dual pistols.
  - **`KFVRChamberReload`**: Physical break-action hinge + tilt-to-dump spent shells + chest feed + wrist flick closure (`BoomStick`, `M79`, `SPGrenadeLauncher`), swing-out cylinder dump + sideways flick (`M32`, `.44 Magnum`, `Flare Revolver`), and tube-fed shell-by-shell loading + off-hand pump rack (`Shotgun`, `Benelli`, `Trenchgun`, `KSG`, `Winchester`, `SPSniperRifle`).
  - Tools, melee & throwables (`KFVRPhysicalMelee` for all `KFMeleeGun`, `Syringe`, `Welder`, `Frag`) feature physical slashes/heavy decap chops, contact healing/welding, and velocity-based throws.
- **3D VR Menus (`KFVRMainMenu`, `KFVRTraderPanel`, `KFVRTraderProp`, `KFVRTraderArrow`)**: Safe-Room Operations Board (Deploy + Live VR Settings & Accessibility tab), 3D Armory Gun Rack with grabbable rotating weapon pickup meshes + Ammo Crate/Vest/Medkit, and a glowing 3D Trader waypoint arrow.
- **Multiplayer visible VR IK (`KFVRBodyReplica` + `KFVRBodyIKMath`)**: `KFVRDevMutator` runs on Standalone, Listen, and Dedicated servers (`bAddToServerPackages=True`) and spawns one replicated `KFVRBodyReplica` per player. VR clients upload 20 Hz pawn-local head + left/right palm poses via unreliable RPC (`ServerSendVRPose`) and explicit reliable clear (`ServerClearVRPose`). Server validates ownership and clamps offsets within ±2.5 m (`MAX_LOCAL_OFFSET = 125 UU`). All clients (VR and unmodified flat-screen) smoothly interpolate received poses, auto-calibrate `CHR_Head`/`CHR_Neck`/`CHR_*Arm*` lengths and rest bases per character mesh, solve 2-bone arm IK + clamped head/neck look, and clear overrides cleanly on stale timeout (350 ms real time), tracking loss, or pawn death.
