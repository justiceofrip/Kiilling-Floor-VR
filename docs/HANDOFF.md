# Developer Handoff & Code Map

## Code map

| Area | Files |
| --- | --- |
| Persistent launcher & pre-entry gate | `src/platform/windows/KFVRLaunch.cpp`, `src/native/RuntimeLaunchProtocol.h`, `Play-KFVR.ps1` |
| Persistent x86 VR runtime & hooks | `src/native/KFVRRuntime.cpp`, `src/native/Ue2Reflection.cpp`, `src/native/NativeCamera.cpp`, `src/native/NativeWeaponRig.cpp` |
| Stereo GPU/CPU transfer & eye mirror | `src/native/NativeEyeBridge.cpp`, `src/graphics/d3d9/D3D9GpuPair.cpp`, `src/graphics/d3d9/D3D9CpuPair.cpp`, `src/graphics/d3d11/D3D11SharedPair.cpp` |
| x64 OpenXR host & IPC | `src/xr/OpenXrHost.cpp`, `src/platform/windows/OpenXrHostMain.cpp`, `src/platform/windows/FrameChannel.cpp`, `src/ipc/` |
| Shared math, UE2 camera & locomotion | `src/engine/Ue2Camera.cpp`, `src/math/`, `src/interaction/`, `src/runtime/FrameCoordinator.cpp` |
| Gameplay mutator, rig, visuals & 3D menus | `unrealscript/KFVRGameplay/Classes/KFVRDevMutator.uc`, `KFVRWeaponRig.uc`, `KFVRWeaponVisual.uc`, `KFVRHandVisual.uc`, `KFVRPhysicalMelee.uc`, `KFVRTraderPanel.uc`, `KFVRTraderProp.uc`, `KFVRStatusDisplay.uc`, `KFVRMainMenu.uc` |
| Multiplayer visible VR IK | `unrealscript/KFVRGameplay/Classes/KFVRBodyReplica.uc`, `KFVRBodyIKMath.uc`, `KFVRBodyIKTests.uc` |
| Magnetic reload rails & specialized adapters | `KFVRManualReload.uc`, `KFVRMagazineGuide.uc`, `KFVRMagazineState.uc`, `KFVRMagazinePull.uc`, `KFVRActionRail.uc`, `KFVRDualBeltReload.uc`, `KFVRTracked*.uc` |
| Build & asset scripts | `Build.ps1`, `tools/build_scripts.py`, `tools/stage_dev_package.py`, `tools/prepare_vr_profile.py`, `tools/prepare_native_hands.py` |

## Open roadmap items

1. **In-headset verification of persistent runtime & generic weapons**: Verify map travel, D3D9 Alt+Tab/resize recovery, real Wave 1+ Zed combat, pistol sight alignment, and generic weapon aiming/alt-fire across shotguns, SMGs, launchers, and melee weapons.
2. **VR menus & HUD**: Main menu / lobby / server browser / perk selection in VR (currently desktop window handles menus, then VR engages automatically when spawning into a map).
3. **Multiplayer playtesting**: Test Listen Server (`Play-KFVR.ps1 -Listen`) and Dedicated Server (`?Mutator=KFVRGameplay.KFVRDevMutator`) with both VR and flat-screen clients to verify package auto-download, visible waving/head-tracking IK across all character meshes, and server-side firing alignment.
4. **Expanded physical reload profiles**: Additional weapon families (break-action shotguns, revolvers, M32 cylinder launcher — see `docs/DEMOLITIONS_RELOAD_PLAN.md`) and two-handed pistol support.
5. **Visual polish**: VR-friendly treatment of flickering hallway lights, ceiling light rays, and missing rear faces on some flat-game weapon viewmodels.
6. **Full-body IK & remote pose visualization**: See `docs/BODY_IK_PLAN.md` and `docs/NETWORK_VISUALIZER_PLAN.md`.
