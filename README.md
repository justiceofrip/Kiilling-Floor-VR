# Kiilling Floor VR

Native OpenXR 6DoF VR mod for **original Killing Floor 1** on Windows.

## Architecture (v0.2 — Persistent Runtime)

- **Persistent native runtime (`KFVRRuntime.dll` + `KFVRLaunch.exe`)**: Launches `KillingFloor.exe` with an audited pre-entry gate, intercepts `Direct3DCreate9` → `Direct3DCreate9On12` for GPU-only stereo eye transfer, resolves UE2 `GObjObjects`/`GNames`/`UProperty` offsets **in-process**, and stays resident across menus, deaths, map changes, and D3D9 device resets—with **no session time limit**.
- **Persistent OpenXR host (`KFVRXrHost.exe`)**: x64 OpenXR presenter using D3D11 shared textures + keyed mutexes, running continuously until you close Killing Floor.
- **Desktop eye mirror**: Enabled by default so successful stereo frames replace the extra desktop world render (~2.2x faster stereo throughput).
- **All KF1 weapons supported**:
  - **Specialized VR adapters**: 9mm, Dual 9mm, Deagle, MK23, Bullpup, SCAR (comfy magnetic magazine reload rails, action slides/pull-out, two-handed rifle grip), plus physical knife swings, contact syringe, tracked welder, and throwable frag grenades.
  - **Generic 6DoF weapon support**: Every other Killing Floor weapon (shotguns, rifles, SMGs, launchers, sniper rifles, medic guns, melee) is tracked automatically—with 6DoF muzzle origin, 6DoF aim direction, alt-fire on left trigger, automatic two-hand stabilization on long guns, suppressed flat overlays/view-shake, and stock button reload.
- **Full-catalog VR Trader**: Paginated world-space trader reading all buyable weapons from `KFLevelRules`, plus auto-fill ammo, armor, and healing.
- **Multiplayer visible VR IK (`KFVRBodyReplica` + `KFVRBodyIKMath`)**: Replicates 6DoF head rotation and both hands at 20 Hz to all nearby players (VR and unmodified flat-screen clients via `bAddToServerPackages=True`). Remote viewers see real-time 2-bone arm IK + head/neck tracking so you can wave, point, nod, and aim together on Listen or Dedicated Servers.
- **Normal Killing Floor gameplay**: Runs real Zed waves by default; pass `-Sandbox` for god mode and paused Zed spawning.

## Quick start

Clone into a short path without spaces (e.g. `C:\KFVR`), install prerequisites in [BUILDING.md](BUILDING.md), and build:

```powershell
$kfGame = 'F:\SteamLibrary\steamapps\common\KillingFloor'
.\Build.ps1 -Architecture x86
.\Build.ps1 -Architecture x64
py -3.12 tools\build_scripts.py --game $kfGame
.\Check-KFVR.ps1 -Game $kfGame
```

Launch directly into Killing Floor VR with a single command (SteamVR running, headset connected):

```powershell
.\Play-KFVR.ps1 -Game $kfGame
```

Useful launch flags:
- `-Map KF-BioticsLab` — choose any installed map (default `KF-Offices`)
- `-Difficulty 2` — set difficulty `1..7` (default `2`)
- `-PhysicalReloads` — enable magnetic magazine reload rails by default on supported guns
- `-NativeHands` — use locally converted Killing Floor character hands (see [docs/NATIVE_HANDS.md](docs/NATIVE_HANDS.md))
- `-Listen` — host a multiplayer Listen Server so friends (VR or flat-screen) can join and see your VR IK
- `-Server 192.168.1.50:7707` — join a multiplayer server directly in VR
- `-Sandbox` — god mode + Zed spawning paused for testing
- `-Scale 80` — lower render scale (`25..100`, default `100`)
- `-CpuFallback` — use plain D3D9 CPU transfer instead of D3D9On12 GPU transfer
- `-NoMirror` — disable desktop eye mirror

## Controls

- **Left stick**: Smooth locomotion | **Right stick**: Snap turn (`-SnapDegrees 30`)
- **Right trigger**: Primary fire | **Left trigger**: Alt-fire on generic weapons (medic darts, M203, double-barrel, heavy swing)
- **Right grip**: Holster / draw from body slots (hips, shoulders, chest, rear waist)
- **Left grip**: Two-hand foregrip stabilization, magnetic chest magazine draw/insert, pistol slide rack, rifle mag pull-out
- **Right A**: Use / open VR Trader (point + right trigger to buy/sell; A or B closes)
- **Right B**: Reload (or eject magazine in physical reload mode)
- **Left X**: Cycle weapon | **Left Y**: Toggle physical reload mode

## Documentation

- [BUILDING.md](BUILDING.md) — prerequisites, OpenXR loader build, native & UnrealScript builds
- [ARCHITECTURE.md](ARCHITECTURE.md) — engine boundaries, persistent runtime, D3D9On12 transport, generic weapon interception
- [docs/HANDOFF.md](docs/HANDOFF.md) — code map and open roadmap items

## License

Authored mod code is MIT-licensed ([LICENSE](LICENSE)); third-party notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Killing Floor assets belong to Tripwire Interactive and are never redistributed here.
