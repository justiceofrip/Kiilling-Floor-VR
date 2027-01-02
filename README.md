# Killing Floor 1 VR

![Killing Floor VR](assets/kfvr_banner.png)

Native OpenXR 6DoF VR mod for **original Killing Floor 1** on Windows.

## Architecture (v0.2 — Persistent Runtime)

- **Persistent native runtime (`KFVRRuntime.dll` + `KFVRLaunch.exe`)**: Launches `KillingFloor.exe` with an audited pre-entry gate, intercepts `Direct3DCreate9` → `Direct3DCreate9On12` for GPU-only stereo eye transfer, resolves UE2 `GObjObjects`/`GNames`/`UProperty` offsets **in-process**, and stays resident across menus, deaths, map changes, and D3D9 device resets—with **no session time limit**.
- **Persistent OpenXR host (`KFVRXrHost.exe`)**: x64 OpenXR presenter using D3D11 shared textures + keyed mutexes, running continuously until you close Killing Floor. Ships with 10 OpenXR controller profiles out of the box: **Meta Quest / Oculus Touch, Valve Index (full A/B + capacitive touch + stick-click menu), Pico 4, Pico Neo 3, HP Reverb G2, HTC Vive Focus 3 / XR Elite, HTC Vive Cosmos, WMR, HTC Vive Wands, and Khronos Simple**.
- **Desktop eye mirror**: Enabled by default so successful stereo frames replace the extra desktop world render (~2.2x faster stereo throughput).
- **All KF1 weapons supported (including outlier weapons)**:
  - **Specialized VR adapters**: 9mm, Dual 9mm, Deagle, MK23, Bullpup, SCAR (comfy magnetic magazine reload rails, action slides/pull-out, two-handed rifle grip), plus physical knife swings, contact syringe, tracked welder, and throwable frag grenades.
  - **Physical outlier reloads (`KFVRChamberReload`)**:
    - **Break-action (`BoomStick` Hunting Shotgun, `M79`, `SPGrenadeLauncher`)**: Press Dominant B to crack the barrel open (`Barrel` bone hinges open), physically **tilt the barrel upward/back** to dump spent shells out while keeping live rounds in, feed shells from your chest pouch, and **flick your wrist up** (or press B) to snap the barrel shut.
    - **Swing-out cylinders (`M32`, `.44 Magnum`, `Flare Revolver`)**: Press B to swing the cylinder/receiver open, physically **tilt upright** to eject spent casings, feed fresh rounds from your chest pouch, and **flick sideways** to snap the cylinder closed.
    - **Tube-fed shotguns & lever-actions (`Shotgun`, `Benelli`, `Trenchgun`, `KSG`, `Winchester`, `SPSniperRifle`)**: Feed shells one-by-one from your chest pouch directly into the loading gate and **pump the foregrip** with your off-hand to chamber.
    - **Outlier weapon fixes**: `LAW` rocket launcher unlocks its flat-screen `bAimingRifle` fire gate automatically in VR, `HuskGun` charges on trigger hold with haptic ramp and fires cleanly on release, and `Shotgun`/`Benelli` alt-fire flashlights reroute to the 6DoF `KFVRFlashlight`.
  - **Universal physical Berserker melee (`KFVRPhysicalMelee`)**: Swing any `KFMeleeGun` (Katana, Fire Axe, Claymore, Machete, Dwarf Axe, Scythe, Bat) in VR to slash; two-handed or high-speed chops trigger heavy alt-fire decapitation strikes and turn the blade bloody on hit.
  - **Comfy hip-dip dual reloads**: Dip any dual pistol (`Dualies`, `DualDeagle`, `DualMK23`, `Dual44Magnum`, `DualFlareRevolver`) down to your hip to auto-reload cleanly.
  - **Generic 6DoF firearms**: Every other Killing Floor weapon (rifles, SMGs, snipers, medic guns, flamethrower) gets 6DoF aiming, alt-fire on off-hand trigger, automatic two-hand stabilization on long guns & pistols, and button reload.
  - **Authentic KF1 3D sights (`KFVRHoloSight`)**: Every iron-sight weapon uses its real 3D Killing Floor 1 iron sights with zero invented geometry, while optional depth-collimated 3D reticles are available in VR Settings for KF1 weapons with built-in optics/scopes (SCAR, Bullpup, M4, EBR, Crossbow, M99, Medic SMGs)—blocking nauseating flat-screen FOV zoom.
  - **Half-Life: Alyx style physical door interactions (`KFVRDoorControl`)**: Reach out with either free hand to feel doors, squeeze **Grip** to latch onto the door handle/panel and physically **push or pull** it open or slam it shut (with directional swing matching your push vs pull and heavy metallic rattle resistance on welded/locked doors), or **briskly palm-shove** unlocked closed doors open on the run.
  - **Visible 3D holstered weapons on your body (`KFVRHolsterProps`)**: Look down and see your actual Killing Floor 3D weapon pickup meshes hanging on your hips, chest rig, and shoulders—reaching near a holstered weapon gives a subtle tactile brush haptic and highlight before you Grip to draw it.
  - **Full-Body IK vs Hands-Only (`KFVRBodyReplica`)**: Switch live between clean floating VR hands or first-person **Full-Body IK** (your actual Killing Floor character torso, legs, and 0ms-latency 2-bone tracked arms with only your head bone hidden so nothing clips into the VR camera). Also replicates 6DoF head + hands at 20 Hz in multiplayer to VR and unmodified flat-screen clients (`bAddToServerPackages=True`).
  - **Zed-Time real-time VR hands**: Compensates for KF1's `0.2x` Zed-Time `TimeDilation` so physical melee swings, magnetic reloads, chamber flicks, door interactions, and recoil recovery stay responsive in real time while Zeds move in slow motion.
- **Physical 3D VR Menus & Accessibility (no flat laser spreadsheet required)**:
  - **3D Armory Trader Gun Rack (`KFVRTraderPanel` + `KFVRTraderProp`)**: Rotating 3D KF1 weapon pickup meshes, Metal Ammo Crate, Kevlar Vest, and First Aid Kit float in front of you—reach out and physically grab them to buy/sell/refill.
  - **Gaze-gated Wrist PDA (`KFVRStatusDisplay` + `KFVRTraderArrow`)**: Raise your off-hand wrist and look directly at it to view Health/Armor/Cash, **Wave X/Y & Zeds Left**, **Trader countdown** (plus a glowing **3D Trader waypoint beacon** pointing to the open shop), and **Patriarch Boss HP%**, and poke 5 physical buttons with your dominant index finger (`MENU`, `PERK`, `DOSH` £50 throw, `LITE` 6DoF flashlight, `3RD` IK mirror).
  - **3D Safe-Room Main Menu & Live VR Settings (`KFVRMainMenu`)**: Launch with `-Menu` (or poke `MENU` on your wrist anytime) to pick Map, Difficulty, Solo/Co-op/Sandbox Mode, and Perk—or open the 2-page **VR SETTINGS & ACCESSIBILITY** menu to live-configure **Left-Handed Dominant Mode**, **Snap vs Smooth Turn**, **Snap Angle / Smooth Speed**, **Head vs Body Move Direction**, **Stereo Comfort Vignette (`OFF` / `LOW` / `HIGH`)**, **Body Mode (`HANDS ONLY` / `FULL BODY IK`)**, **3D VR Holo Sights (`ON` / `OFF`)**, **Standing vs Seated Posture**, **One-Poke Height Auto-Calibration**, **Swap Thumbsticks**, and **Physical Reloads**—all auto-saved to `KFVRUser.ini` with zero restart.
- **Normal Killing Floor gameplay**: Runs real Zed waves by default; pass `-Sandbox` for god mode and paused Zed spawning.

## Plug-and-play preview download & Desktop Launcher

Don't want to compile from source? Download the latest zip from [GitHub Releases](https://github.com/justiceofrip/Kiilling-Floor-VR/releases), extract it (e.g. `C:\KFVR`), connect your VR headset, and double-click **`KFVR-Launcher.bat`** (or **`Play-KFVR.bat`** for instant launch).

The built-in **Desktop Launcher** (Windows PowerShell + WPF, no Python or Visual Studio required):
- Auto-detects your Steam Killing Floor 1 install (with a manual **Choose folder...** browser)
- Runs **Check setup** (verifies KF1 1065 hashes, OpenXR headset/resolution, auto-scale clamping, and active overlay warnings)
- Lets you pick Start Mode (3D Safe-Room Menu / Direct Solo / Sandbox / Listen Co-op), Map, Difficulty, OpenXR Runtime (`Auto` / `SteamVR` / `Oculus`), Render Scale, Physical Reloads, Smooth Turn, and CPU Fallback
- Includes one-click **Save diagnostics** (`KFVR-diagnostics-*.zip` with `kfvr_bridge.log`, `kfvr_xrhost.log`, `KillingFloor.log`, and OpenXR probe output), **Stop VR**, **Add desktop shortcut**, **Check for updates**, and **Uninstall mod** — never editing any stock KF1 files or INIs.

## Build from source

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
- `-Menu` — boot straight into the 3D Safe-Room Main Menu to pick Map, Difficulty, Perk, and Solo/Co-op inside VR
- `-Map KF-BioticsLab` — choose any installed map (default `KF-Offices`)
- `-Difficulty 2` — set difficulty `1..7` (default `2`)
- `-PhysicalReloads` — enable magnetic magazine reload rails by default on supported guns
- `-NativeHands` — use locally converted Killing Floor character hands (see [docs/NATIVE_HANDS.md](docs/NATIVE_HANDS.md))
- `-Listen` — host a multiplayer Listen Server so friends (VR or flat-screen) can join and see your VR IK
- `-Server 192.168.1.50:7707` — join a multiplayer server directly in VR
- `-Sandbox` — god mode + Zed spawning paused for testing
- `-SmoothTurn` — continuous smooth turning on the right stick instead of snap turn
- `-Scale 80` — lower render scale (`25..100`, default `100`)
- `-CpuFallback` — use plain D3D9 CPU transfer instead of D3D9On12 GPU transfer
- `-NoMirror` — disable desktop eye mirror

## Controls

- **Left stick**: HMD-oriented smooth locomotion | **Right stick**: Snap turn (or `-SmoothTurn`), **Push Up** = Jump, **Push Down** = Crouch toggle (or **physically crouch** in real life!)
- **Right trigger**: Primary fire | **Left trigger**: Alt-fire on generic weapons (medic darts, M203, double-barrel, heavy melee)
- **Right grip**: Holster / draw from body slots (hips, shoulders, chest, rear waist)
- **Left grip**: Two-hand foregrip stabilization (long guns **and** two-hand pistol cup-and-saucer stabilization!), magnetic chest magazine draw/insert, pistol slide rack, rifle mag pull-out
- **Left Menu**: Toggle **6DoF Weapon Flashlight** (`KFVRFlashlight`)
- **Right A**: Use / open 3D Armory Trader (reach & grab guns/ammo/vest/medkit; A or B closes)
- **Right B**: Reload (or eject magazine in physical reload mode; dip dual pistols to hip for auto hip-dip reload)
- **Left X**: Cycle weapon | **Left Y**: Toggle physical reload mode | **Wrist PDA**: Tilt left palm & poke `MENU`, `PERK`, `DOSH`, `LITE`, `3RD`

## Documentation

- [BUILDING.md](BUILDING.md) — prerequisites, OpenXR loader build, native & UnrealScript builds
- [ARCHITECTURE.md](ARCHITECTURE.md) — engine boundaries, persistent runtime, D3D9On12 transport, generic weapon interception
- [docs/HANDOFF.md](docs/HANDOFF.md) — code map and open roadmap items

## Credits

- **Euphoria** — Extensive VR playtesting, weapon & physical reload auditing, and Church Hub / UI design feedback.

## License

Authored mod code is MIT-licensed ([LICENSE](LICENSE)); third-party notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Killing Floor assets belong to Tripwire Interactive and are never redistributed here.
