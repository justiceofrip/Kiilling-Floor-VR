# Developer Handoff & Code Map

## Code map

| Area | Files |
| --- | --- |
| Persistent launcher & pre-entry gate | `src/platform/windows/KFVRLaunch.cpp`, `src/native/RuntimeLaunchProtocol.h`, `Play-KFVR.ps1` |
| Persistent x86 VR runtime & hooks | `src/native/KFVRRuntime.cpp`, `src/native/Ue2Reflection.cpp`, `src/native/NativeCamera.cpp`, `src/native/NativeWeaponRig.cpp` |
| Stereo GPU/CPU transfer & eye mirror | `src/native/NativeEyeBridge.cpp`, `src/graphics/d3d9/D3D9GpuPair.cpp`, `src/graphics/d3d9/D3D9CpuPair.cpp`, `src/graphics/d3d11/D3D11SharedPair.cpp` |
| x64 OpenXR host, 10 headset profiles & IPC | `src/xr/OpenXrHost.cpp`, `src/xr/Actions.h`, `src/platform/windows/OpenXrHostMain.cpp`, `src/platform/windows/FrameChannel.cpp`, `src/ipc/` |
| Shared math, UE2 camera & locomotion | `src/engine/Ue2Camera.cpp`, `src/math/`, `src/interaction/`, `src/runtime/FrameCoordinator.cpp` |
| Gameplay mutator, rig, visuals, sights, doors, holsters & 3D menus | `unrealscript/KFVRGameplay/Classes/KFVRDevMutator.uc`, `KFVRWeaponRig.uc`, `KFVRWeaponVisual.uc`, `KFVRHandVisual.uc`, `KFVRHoloSight.uc`, `KFVRHoloFrame.uc`, `KFVRDoorControl.uc`, `KFVRHolsterProps.uc`, `KFVRFlashlight.uc`, `KFVRPhysicalMelee.uc`, `KFVRTraderPanel.uc`, `KFVRTraderProp.uc`, `KFVRTraderArrow.uc`, `KFVRStatusDisplay.uc`, `KFVRMainMenu.uc`, `KFVRNativeVRTests.uc` |
| Multiplayer visible VR IK | `unrealscript/KFVRGameplay/Classes/KFVRBodyReplica.uc`, `KFVRBodyIKMath.uc`, `KFVRBodyIKTests.uc` |
| Magnetic reload rails, outlier chambers & specialized adapters | `KFVRManualReload.uc`, `KFVRChamberReload.uc`, `KFVRChamberTests.uc`, `KFVRMagazineGuide.uc`, `KFVRMagazineState.uc`, `KFVRMagazinePull.uc`, `KFVRActionRail.uc`, `KFVRDualBeltReload.uc`, `KFVRTracked*.uc` |
| Build & asset scripts | `Build.ps1`, `tools/build_scripts.py`, `tools/stage_dev_package.py`, `tools/prepare_vr_profile.py`, `tools/prepare_native_hands.py` |

## Open roadmap items

1. **In-headset verification & tuning**: Verify BoomStick/M79/M32/Revolver/Shotgun physical chamber dump angles and flick thresholds, LAW/HuskGun combat feel, Left-Handed & Seated mode ergonomics, map travel, and D3D9 Alt+Tab/resize recovery on real hardware across Quest, Valve Index, Pico, and Reverb G2.
2. **Multiplayer playtesting**: Test Listen Server (`Play-KFVR.ps1 -Listen`) and Dedicated Server (`?Mutator=KFVRGameplay.KFVRDevMutator`) with both VR and flat-screen clients to verify package auto-download, visible waving/head-tracking IK across all character meshes, and server-side firing alignment.
3. **In-VR server browser**: Extend `KFVRMainMenu` with LAN/favorites server list browsing directly inside VR.
4. **Visual polish**: VR-friendly treatment of flickering hallway lights, ceiling light rays, and missing rear faces on some flat-game weapon viewmodels.
5. **Full-body lower-body IK**: Extend `KFVRBodyReplica` upper-body IK with procedural foot/leg planting (see `docs/BODY_IK_PLAN.md`).
