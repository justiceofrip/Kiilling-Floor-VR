// Physical VR reload controller for Killing Floor outlier weapon families:
//   1. Break-Action (BoomStick 2-shell, M79 1-shell, SPGrenadeLauncher 1-shell):
//      Right B hinges breech open -> tilt/flick to physically dump spent shells ->
//      insert fresh shell(s) from chest -> flick wrist upward to snap barrel shut.
//   2. Swing-Out Cylinder (M32 6-grenade, .44 Magnum, Flare Revolver):
//      Right B swings cylinder open -> tilt barrel up to dump spent brass ->
//      insert rounds from chest -> sideways wrist flick snaps cylinder shut.
//   3. Tube-Fed Pump / Lever (Shotgun, Benelli, TrenchGun, KSG, Winchester):
//      Insert shells one-by-one from chest into bottom loading port ->
//      rack foregrip back & forward if loaded from empty (interruptible anytime).
class KFVRChamberReload extends Info;

const MECH_None        = 0;
const MECH_BreakAction = 1;
const MECH_Cylinder    = 2;
const MECH_TubeShotgun = 3;

const CH_Empty = 0;
const CH_Live  = 1;
const CH_Spent = 2;

var KFVRWeaponRig Rig;
var KFWeapon Gun;
var int MechType;
var int ChamberCount;
var byte Chambers[12]; // Up to 12 shells (KSG)
var bool bOpen, bHoldingRound, bNeedsPump, bPumpPulled, bButtonReloading;
var bool bGripPrevious, bPumpPrevious;
var float OpenAngleDeg, PumpStartX, LastSampleTime, ButtonReloadTimer;
var rotator PrevAimRot;
var bool bHasPrevAim;
var int LastKnownMag, DumpedCount, InsertedCount, ClosedCount, PumpCount;
var name HingeBone;
var vector HingeRestX, HingeRestY, HingeRestZ;
var bool bHingeRestCaptured;
var Sound SndShellIn, SndPump, SndOpen, SndClose, SndDump;
var KFVRTraderProp HeldShellProp;
var bool bHeldShellInit;
var float HeldShellRadius;
var Emitter DumpShellEmitter;

static function int MechanismFor(KFWeapon W)
{
    if (W == None) return MECH_None;
    if (BoomStick(W) != None || M79GrenadeLauncher(W) != None || SPGrenadeLauncher(W) != None)
        return MECH_BreakAction;
    if (M32GrenadeLauncher(W) != None || Magnum44Pistol(W) != None || FlareRevolver(W) != None)
        return MECH_Cylinder;
    // Note: KSGShotgun (HSG-1) is magazine-fed (12-rd detachable mag), NOT shell-by-shell tube!
    if (Shotgun(W) != None || BenelliShotgun(W) != None || TrenchGun(W) != None
        || Winchester(W) != None || SPSniperRifle(W) != None)
        return MECH_TubeShotgun;
    return MECH_None;
}

static function int CapacityFor(KFWeapon W, int Mech)
{
    if (W == None) return 0;
    if (BoomStick(W) != None) return 2;
    if (M79GrenadeLauncher(W) != None || SPGrenadeLauncher(W) != None) return 1;
    if (Mech == MECH_Cylinder) return Clamp(W.MagCapacity, 1, 6);
    return Clamp(W.MagCapacity, 1, 12);
}

static function name HingeBoneFor(KFWeapon W)
{
    if (BoomStick(W) != None || M79GrenadeLauncher(W) != None || SPGrenadeLauncher(W) != None) return 'Barrel';
    if (M32GrenadeLauncher(W) != None) return 'Upper_Reciever';
    return '';
}

function int CountState(byte St)
{
    local int I, N;
    for (I = 0; I < ChamberCount; I++) if (Chambers[I] == St) N++;
    return N;
}

function int ReserveRounds()
{
    if (Gun == None) return 0;
    return Max(0, Gun.AmmoAmount(0) - CountState(CH_Live));
}

function EnsureSounds()
{
    if (SndShellIn == None)
    {
        if (BoomStick(Gun) != None)
            SndShellIn = Sound(DynamicLoadObject("KF_DoubleSGSnd.Barrel_Reload_065", class'Sound', True));
        else if (MechType == MECH_Cylinder)
            SndShellIn = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Insert", class'Sound', True));
        else if (Winchester(Gun) != None || SPSniperRifle(Gun) != None)
            SndShellIn = Sound(DynamicLoadObject("KF_RifleSnd.Rifle_Reload_037", class'Sound', True));
        else if (TrenchGun(Gun) != None)
            SndShellIn = Sound(DynamicLoadObject("KF_ShotgunDragonsBreathSnd.TrenchGun_Shell_Insert", class'Sound', True));
        else
            SndShellIn = Sound(DynamicLoadObject("KF_PumpSGSnd.SG_Reload_033", class'Sound', True));
    }
    if (SndPump == None)
        SndPump = Sound(DynamicLoadObject("KF_ShotgunDragonsBreathSnd.TrenchGun_Pump_Forward", class'Sound', True));
    if (SndOpen == None)
    {
        if (BoomStick(Gun) != None) SndOpen = Sound(DynamicLoadObject("KF_DoubleSGSnd.Barrel_Reload_000", class'Sound', True));
        else SndOpen = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Open", class'Sound', True));
    }
    if (SndClose == None)
    {
        if (BoomStick(Gun) != None) SndClose = Sound(DynamicLoadObject("KF_DoubleSGSnd.Barrel_Reload_106", class'Sound', True));
        else SndClose = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Close", class'Sound', True));
    }
    if (SndDump == None)
    {
        if (BoomStick(Gun) != None) SndDump = Sound(DynamicLoadObject("KF_DoubleSGSnd.Barrel_Reload_028", class'Sound', True));
        else SndDump = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Eject", class'Sound', True));
    }
}

function PlayChamberSound(Sound S, optional float Vol)
{
    if (S == None || Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return;
    if (Vol <= 0.0) Vol = 0.80;
    Rig.PC.Pawn.PlaySound(S, SLOT_Misc, Vol, , 120.0);
}

function bool CanFireNow()
{
    if (Gun == None) return False;
    if (bOpen) return False;
    if (MechType == MECH_TubeShotgun && bButtonReloading && CountState(CH_Live) > 0)
    {
        // Pulling trigger during tube-shotgun B-button reload interrupts immediately to fire!
        bButtonReloading = False;
        bNeedsPump = False;
        return True;
    }
    if (MechType == MECH_TubeShotgun && bNeedsPump) return False;
    return CountState(CH_Live) > 0;
}

function StartButtonReload()
{
    if (MechType != MECH_TubeShotgun || Gun == None) return;
    if (CountState(CH_Empty) <= 0 || ReserveRounds() <= 0)
    {
        if (bNeedsPump && CountState(CH_Live) > 0)
        {
            bNeedsPump = False; PumpCount++;
            EnsureSounds(); PlayChamberSound(SndPump, 0.85);
            if (Rig != None) { Rig.PulseLeft(0.36, 24); Rig.PulseRight(0.32, 22); }
        }
        return;
    }
    EnsureSounds();
    bButtonReloading = True;
    ButtonReloadTimer = 0.14;
    if (Gun != None) { Gun.StopFire(0); Gun.StopFire(1); }
    if (Rig != None) Rig.PulseLeft(0.20, 14);
}

function bool ReservesOffhand()
{
    return bHoldingRound || bPumpPulled;
}

function SyncToGun()
{
    local int Live;
    if (Gun == None) return;
    Live = CountState(CH_Live);
    Gun.MagAmmoRemaining = Live;
    LastKnownMag = Live;
    if (BoomStick(Gun) != None)
    {
        BoomStick(Gun).SingleShotCount = Live;
        BoomStick(Gun).bWaitingToLoadShotty = False;
        BoomStick(Gun).CurrentReloadCountDown = 0.0;
    }
}

function bool InitializeFor(KFVRWeaponRig R, KFWeapon W)
{
    local int I, Loaded;
    Rig = R; Gun = W;
    MechType = MechanismFor(W);
    if (MechType == MECH_None) return False;
    ChamberCount = CapacityFor(W, MechType);
    HingeBone = HingeBoneFor(W);
    Loaded = Clamp(W.MagAmmoRemaining, 0, ChamberCount);
    if (BoomStick(W) != None) Loaded = Clamp(BoomStick(W).SingleShotCount, 0, 2);
    for (I = 0; I < 12; I++)
    {
        if (I < Loaded) Chambers[I] = CH_Live;
        else Chambers[I] = CH_Empty;
    }
    bOpen = False; bHoldingRound = False; bNeedsPump = False; bPumpPulled = False; bButtonReloading = False;
    bHasPrevAim = False; bHingeRestCaptured = False; OpenAngleDeg = 0.0; ButtonReloadTimer = 0.0;
    LastKnownMag = Loaded;
    EnsureSounds();
    return True;
}

// Reconcile shots fired since last Tick: convert Live chambers -> Spent casings!
function ReconcileFiredShots()
{
    local int CurMag, Delta, I;
    if (Gun == None) return;
    if (BoomStick(Gun) != None)
    {
        // Prevent BoomStick's stock auto-reload timer from magically refilling while in VR physical mode!
        if (BoomStick(Gun).bWaitingToLoadShotty)
        {
            BoomStick(Gun).bWaitingToLoadShotty = False;
            BoomStick(Gun).CurrentReloadCountDown = 0.0;
        }
        CurMag = Clamp(BoomStick(Gun).SingleShotCount, 0, ChamberCount);
    }
    else
    {
        CurMag = Clamp(Gun.MagAmmoRemaining, 0, ChamberCount);
    }

    if (CurMag < LastKnownMag)
    {
        Delta = LastKnownMag - CurMag;
        for (I = 0; I < ChamberCount && Delta > 0; I++)
        {
            if (Chambers[I] == CH_Live)
            {
                if (MechType == MECH_TubeShotgun) Chambers[I] = CH_Empty;
                else Chambers[I] = CH_Spent;
                Delta--;
            }
        }
        if (MechType == MECH_TubeShotgun && CurMag == 0) bNeedsPump = True;
    }
    else if (CurMag > LastKnownMag && !bOpen)
    {
        // External ammo grant (e.g. pickup when empty): keep ledger in sync without inventing ammo.
        SyncToGun();
        return;
    }
    LastKnownMag = CountState(CH_Live);
}

function ToggleOpen()
{
    if (MechType != MECH_BreakAction && MechType != MECH_Cylinder) return;
    if (bOpen) CloseMechanism();
    else
    {
        bOpen = True;
        bHasPrevAim = False;
        EnsureSounds();
        PlayChamberSound(SndOpen, 0.82);
        if (Gun != None) { Gun.StopFire(0); Gun.StopFire(1); }
        if (Rig != None) Rig.PulseRight(0.32, 24);
    }
}

function SpawnDumpedShellEffects(int Count)
{
    local class<Emitter> Cls;
    local int I;
    local vector BreechPos, AimDir, UpDir;
    local rotator EjectRot;
    if (Count <= 0 || Rig == None || Rig.PC == None || Rig.PC.Pawn == None || Level.NetMode == NM_DedicatedServer) return;
    if (DumpShellEmitter == None || DumpShellEmitter.bDeleteMe)
    {
        if (MechType == MECH_Cylinder && M32GrenadeLauncher(Gun) == None)
            Cls = class<Emitter>(DynamicLoadObject("ROEffects.KFShellEject", class'Class', True));
        if (Cls == None)
            Cls = class<Emitter>(DynamicLoadObject("ROEffects.KFShellEjectShotty", class'Class', True));
        if (Cls == None) return;
        DumpShellEmitter = Spawn(Cls, self);
        if (DumpShellEmitter == None) return;
        DumpShellEmitter.bHardAttach = False;
        DumpShellEmitter.bHidden = False;
        for (I = 0; I < DumpShellEmitter.Emitters.Length; I++)
            if (DumpShellEmitter.Emitters[I] != None) DumpShellEmitter.Emitters[I].ZTest = True;
        if (DumpShellEmitter.Emitters.Length > 0 && DumpShellEmitter.Emitters[0] != None)
        {
            DumpShellEmitter.Emitters[0].CoordinateSystem = PTCS_Independent;
            DumpShellEmitter.Emitters[0].UseRotationFrom = PTRS_Actor;
            DumpShellEmitter.Emitters[0].StartSizeRange.X.Min = 0.85;
            DumpShellEmitter.Emitters[0].StartSizeRange.X.Max = 0.85;
            DumpShellEmitter.Emitters[0].StartSizeRange.Y.Min = 0.85;
            DumpShellEmitter.Emitters[0].StartSizeRange.Y.Max = 0.85;
            DumpShellEmitter.Emitters[0].StartSizeRange.Z.Min = 0.85;
            DumpShellEmitter.Emitters[0].StartSizeRange.Z.Max = 0.85;
            // Pop spent shells rearward (-X) & slightly upward out of the open chambers so they visibly tumble out!
            DumpShellEmitter.Emitters[0].StartVelocityRange.X.Min = -115.0;
            DumpShellEmitter.Emitters[0].StartVelocityRange.X.Max = -68.0;
            DumpShellEmitter.Emitters[0].StartVelocityRange.Y.Min = -28.0;
            DumpShellEmitter.Emitters[0].StartVelocityRange.Y.Max = 28.0;
            DumpShellEmitter.Emitters[0].StartVelocityRange.Z.Min = 24.0;
            DumpShellEmitter.Emitters[0].StartVelocityRange.Z.Max = 58.0;
            DumpShellEmitter.Emitters[0].Acceleration = vect(0, 0, -480);
            DumpShellEmitter.Emitters[0].LifetimeRange.Min = 1.6;
            DumpShellEmitter.Emitters[0].LifetimeRange.Max = 2.2;
        }
    }
    EjectRot = Rig.DominantHandRotation();
    AimDir = vector(EjectRot);
    UpDir = vect(0, 0, 1);
    BreechPos = Rig.DominantHandPosition() + AimDir * (0.14 * Rig.Tracking.UnitsPerMetre) + UpDir * (0.03 * Rig.Tracking.UnitsPerMetre);
    for (I = 0; I < Min(Count, 6); I++)
    {
        DumpShellEmitter.SetLocation(BreechPos + VRand() * (0.015 * Rig.Tracking.UnitsPerMetre));
        DumpShellEmitter.SetRotation(EjectRot);
        DumpShellEmitter.Trigger(Gun, Rig.PC.Pawn);
    }
}

// Dump spent casings physically when tilting/flicking an open breech or cylinder.
// Live unfired rounds remain seated (tactical reload!).
function int DumpSpentShells()
{
    local int I, Dumped;
    if (!bOpen) return 0;
    for (I = 0; I < ChamberCount; I++)
    {
        if (Chambers[I] == CH_Spent)
        {
            Chambers[I] = CH_Empty;
            Dumped++;
        }
    }
    if (Dumped > 0)
    {
        DumpedCount += Dumped;
        EnsureSounds();
        PlayChamberSound(SndDump, 0.86);
        SpawnDumpedShellEffects(Dumped);
        if (Rig != None) Rig.PulseRight(0.32, 24);
    }
    return Dumped;
}

function bool InsertOneRound()
{
    local int I;
    if (MechType != MECH_TubeShotgun && !bOpen) return False;
    if (ReserveRounds() <= 0) return False;
    for (I = 0; I < ChamberCount; I++)
    {
        if (Chambers[I] == CH_Empty)
        {
            Chambers[I] = CH_Live;
            InsertedCount++;
            SyncToGun();
            EnsureSounds();
            PlayChamberSound(SndShellIn, 0.82);
            if (Rig != None) { Rig.PulseLeft(0.35, 22); Rig.PulseRight(0.22, 16); }
            return True;
        }
    }
    return False;
}

function CloseMechanism()
{
    if (!bOpen) return;
    bOpen = False;
    bHoldingRound = False;
    bHasPrevAim = False;
    ClosedCount++;
    SyncToGun();
    EnsureSounds();
    PlayChamberSound(SndClose, 0.85);
    if (Rig != None) Rig.PulseRight(0.45, 32);
}

// Pure gesture detector for unit-testing flick closure (pitch-up for break-action, roll/yaw for cylinder).
static function bool DetectClosureFlick(int Mech, rotator PrevRot, rotator CurRot, float Dt)
{
    local float dPitch, dRoll, dYaw, DegPerSec;
    if (Dt < 0.002 || Dt > 0.15) return False;
    dPitch = float(class'KFVRBodyIKMath'.static.NormalizeAngle(CurRot.Pitch - PrevRot.Pitch)) * (360.0 / 65536.0);
    dRoll  = float(class'KFVRBodyIKMath'.static.NormalizeAngle(CurRot.Roll - PrevRot.Roll)) * (360.0 / 65536.0);
    dYaw   = float(class'KFVRBodyIKMath'.static.NormalizeAngle(CurRot.Yaw - PrevRot.Yaw)) * (360.0 / 65536.0);
    if (Mech == MECH_BreakAction)
    {
        // Fast upward wrist snap closes BoomStick / M79 barrel!
        DegPerSec = dPitch / Dt;
        return DegPerSec >= 185.0 && dPitch >= 6.0;
    }
    if (Mech == MECH_Cylinder)
    {
        // Fast sideways wrist snap (roll or yaw) closes M32 / Revolver cylinder!
        DegPerSec = FMax(Abs(dRoll), Abs(dYaw)) / Dt;
        return DegPerSec >= 210.0 && FMax(Abs(dRoll), Abs(dYaw)) >= 7.0;
    }
    return False;
}

// Pure testable gun-space hinge rotation: negative Pitch bends break-action barrels
// cleanly DOWNWARD toward the ground (never upward toward the sky!).
static function rotator HingeLocalTurn(int Mech, float AngleDeg)
{
    local rotator R;
    if (Mech == MECH_Cylinder)
        R.Roll = int(AngleDeg * (65536.0 / 360.0));
    else
        R.Pitch = -int(AngleDeg * (65536.0 / 360.0));
    return R;
}

function ApplyVisualHinge(float Delta)
{
    local float TargetDeg;
    local rotator LocalTurn, VisRot;
    local coords C;
    local vector WX, WY, WZ;
    if (Rig == None || Rig.Visual == None) return;

    // Show/hide BoomStick's real chamber shells so spent shells visibly disappear on dump
    // and reappear one-by-one as you physically insert live shells into each barrel!
    if (BoomStick(Gun) != None)
    {
        if (Chambers[0] != CH_Empty) Rig.Visual.SetBoneScale(4, 1.0, 'Shell_left');
        else Rig.Visual.SetBoneScale(4, 0.0, 'Shell_left');
        if (Chambers[1] != CH_Empty) Rig.Visual.SetBoneScale(5, 1.0, 'Shell_right');
        else Rig.Visual.SetBoneScale(5, 0.0, 'Shell_right');
    }

    if (HingeBone == '') return;
    VisRot = Rig.Visual.Rotation;
    if (!bHingeRestCaptured)
    {
        Rig.Visual.SetBoneDirection(HingeBone, rot(0, 0, 0), , 0.0, 1);
        Rig.Visual.BoneRefresh();
        C = Rig.Visual.GetBoneCoords(HingeBone);
        if (VSize(C.XAxis) > 0.5 && VSize(C.YAxis) > 0.5 && VSize(C.ZAxis) > 0.5)
        {
            HingeRestX = Normal(C.XAxis << VisRot);
            HingeRestY = Normal(C.YAxis << VisRot);
            HingeRestZ = Normal(C.ZAxis << VisRot);
            bHingeRestCaptured = True;
        }
    }

    TargetDeg = 0.0;
    if (bOpen)
    {
        if (BoomStick(Gun) != None) TargetDeg = 54.0;
        else if (M32GrenadeLauncher(Gun) != None) TargetDeg = 50.0;
        else TargetDeg = 38.0;
    }
    OpenAngleDeg += (TargetDeg - OpenAngleDeg) * FClamp(Delta * 16.0, 0.0, 1.0);
    if (OpenAngleDeg < 0.5 || !bHingeRestCaptured)
    {
        Rig.Visual.SetBoneDirection(HingeBone, rot(0, 0, 0), , 0.0, 1);
        return;
    }

    // Rotate the captured bone rest frame in GUN SPACE (not ambiguous bone-local space!)
    // so break-action barrels ALWAYS hinge downward toward the floor!
    LocalTurn = HingeLocalTurn(MechType, OpenAngleDeg);
    WX = (HingeRestX >> LocalTurn) >> VisRot;
    WY = (HingeRestY >> LocalTurn) >> VisRot;
    WZ = (HingeRestZ >> LocalTurn) >> VisRot;
    Rig.Visual.SetBoneDirection(HingeBone, OrthoRotation(WX, WY, WZ), vect(0, 0, 0), 1.0, 1);
}

static function string ShellMeshPathFor(KFWeapon W, out float OutLengthM)
{
    OutLengthM = 0.075;
    if (W == None) return "kf_generic_sm.shells.Guage_Shell";
    if (M79GrenadeLauncher(W) != None || SPGrenadeLauncher(W) != None || M32GrenadeLauncher(W) != None)
    {
        OutLengthM = 0.11;
        return "kf_generic_sm.shells.Guage_Shell";
    }
    if (Magnum44Pistol(W) != None || FlareRevolver(W) != None)
    {
        OutLengthM = 0.055;
        return "kf_generic_sm.shells.Handcannon_Shell";
    }
    if (Winchester(W) != None || SPSniperRifle(W) != None)
    {
        OutLengthM = 0.065;
        return "kf_generic_sm.shells.winchester_shell";
    }
    return "kf_generic_sm.shells.Guage_Shell";
}

function UpdateHeldShellVisual(bool bShow, vector HandPos, rotator HandRot, float Units)
{
    local StaticMesh SM;
    local plane Bounds;
    local string MeshPath;
    local float DesiredLenM, Scale;
    if (!bShow)
    {
        if (HeldShellProp != None) HeldShellProp.bHidden = True;
        return;
    }
    MeshPath = ShellMeshPathFor(Gun, DesiredLenM);
    if (HeldShellProp == None && !bHeldShellInit)
    {
        bHeldShellInit = True;
        SM = StaticMesh(DynamicLoadObject(MeshPath, class'StaticMesh', True));
        if (SM == None) SM = StaticMesh(DynamicLoadObject(class'KFVRAmmoSupplyProfile'.static.NativeMeshPath(), class'StaticMesh', True));
        if (SM != None)
        {
            HeldShellProp = Spawn(class'KFVRTraderProp', self);
            if (HeldShellProp != None)
            {
                HeldShellProp.SetupMesh(SM, 1.0, True);
                HeldShellProp.SetDrawScale(1.0);
                Bounds = HeldShellProp.GetRenderBoundingSphere();
                HeldShellRadius = FMax(0.1, Bounds.W);
            }
        }
    }
    if (HeldShellProp != None && HeldShellRadius > 0.05)
    {
        Scale = FClamp((DesiredLenM * 0.5 * Units) / HeldShellRadius, 0.08, 4.0);
        HeldShellProp.SetLocation(HandPos + vector(HandRot) * (0.025 * Units));
        HeldShellProp.SetRotation(HandRot);
        HeldShellProp.SetDrawScale(Scale);
        HeldShellProp.AmbientGlow = 80;
        HeldShellProp.bHidden = False;
    }
}

function Update(float Delta)
{
    local vector ChestPos, BreechPos, AimDir, RelHand, HandPos, GunPos;
    local rotator CurAim;
    local float Units, Dt, Now;
    local bool LeftGrip;

    if (Rig == None || Gun == None || Rig.Gun != Gun || Rig.bHolstered)
    {
        bHoldingRound = False; bPumpPulled = False; bHasPrevAim = False; bButtonReloading = False;
        UpdateHeldShellVisual(False, vect(0,0,0), rot(0,0,0), 50.0);
        return;
    }

    ReconcileFiredShots();
    // Advance sequential B-button tube-shotgun / lever-action reload (interruptible anytime by Trigger!)
    if (MechType == MECH_TubeShotgun && bButtonReloading)
    {
        if (CountState(CH_Empty) <= 0 || ReserveRounds() <= 0)
        {
            bButtonReloading = False;
            if (bNeedsPump && CountState(CH_Live) > 0)
            {
                bNeedsPump = False; PumpCount++;
                EnsureSounds(); PlayChamberSound(SndPump, 0.85);
                Rig.PulseLeft(0.38, 26); Rig.PulseRight(0.32, 22);
            }
        }
        else
        {
            ButtonReloadTimer -= Delta;
            if (ButtonReloadTimer <= 0.0)
            {
                if (InsertOneRound())
                {
                    ButtonReloadTimer = 0.36;
                    if (Rig != None) Rig.ReloadCount++;
                }
                else
                {
                    bButtonReloading = False;
                }
            }
        }
    }
    Units = Rig.Tracking.UnitsPerMetre;
    GunPos = Rig.DominantHandPosition();
    HandPos = Rig.OffhandPosition();
    CurAim = Rig.DominantHandRotation();
    AimDir = vector(CurAim);
    LeftGrip = Rig.OffhandGrip() > 0.7;

    // 1. Open breech / cylinder: physically tilt barrel up (or break downward) to eject spent shells, flick to snap shut!
    if (bOpen)
    {
        if (CountState(CH_Spent) > 0 && (AimDir.Z > 0.22 || (MechType == MECH_BreakAction && (AimDir.Z < -0.35 || OpenAngleDeg > 32.0))))
            DumpSpentShells();

        Now = Rig.Tracking.InputSeconds;
        if (bHasPrevAim && !bHoldingRound)
        {
            Dt = Now - LastSampleTime;
            if (DetectClosureFlick(MechType, PrevAimRot, CurAim, Dt))
            {
                CloseMechanism();
                ApplyVisualHinge(Delta);
                return;
            }
        }
        PrevAimRot = CurAim; LastSampleTime = Now; bHasPrevAim = True;
    }
    else
    {
        bHasPrevAim = False;
    }

    // 2. Grab round from chest pouch & magnetically insert into open breech / cylinder / shotgun loading port!
    ChestPos = Rig.ChestAmmoPosition();
    BreechPos = GunPos + AimDir * (0.14 * Units);
    if (Rig.OffhandTracked())
    {
        if (!bHoldingRound && LeftGrip && !bGripPrevious)
        {
            if ((bOpen || MechType == MECH_TubeShotgun) && ReserveRounds() > 0 && CountState(CH_Empty) > 0
                && VSize(HandPos - ChestPos) < 0.28 * Units)
            {
                bHoldingRound = True;
                bButtonReloading = False;
                Rig.PulseLeft(0.18, 14);
            }
        }
        if (bHoldingRound)
        {
            if (!LeftGrip)
            {
                bHoldingRound = False;
            }
            else if (VSize(HandPos - BreechPos) < 0.22 * Units)
            {
                if (InsertOneRound()) bHoldingRound = False;
            }
        }

        // 3. Tube shotgun foregrip pump rack after loading from empty
        if (MechType == MECH_TubeShotgun && bNeedsPump && CountState(CH_Live) > 0 && !bHoldingRound)
        {
            RelHand = (HandPos - GunPos) << CurAim;
            if (!bPumpPulled && LeftGrip && !bPumpPrevious && RelHand.X > 0.14 * Units && VSize(HandPos - (GunPos + AimDir * (0.28 * Units))) < 0.24 * Units)
            {
                bPumpPulled = True; PumpStartX = RelHand.X;
                Rig.PulseLeft(0.15, 12);
            }
            if (bPumpPulled)
            {
                if (!LeftGrip) bPumpPulled = False;
                else if (PumpStartX - RelHand.X > 0.07 * Units)
                {
                    bNeedsPump = False; bPumpPulled = False; PumpCount++;
                    EnsureSounds(); PlayChamberSound(SndPump, 0.85);
                    Rig.PulseLeft(0.40, 28); Rig.PulseRight(0.32, 22);
                }
            }
        }
    }
    else
    {
        bHoldingRound = False; bPumpPulled = False;
    }
    bGripPrevious = LeftGrip;
    bPumpPrevious = LeftGrip;

    UpdateHeldShellVisual(bHoldingRound && Rig.OffhandTracked(), HandPos, Rig.OffhandRotation(), Units);
    ApplyVisualHinge(Delta);
}

function ClearPose()
{
    bHoldingRound = False; bPumpPulled = False; bHasPrevAim = False; bButtonReloading = False;
    UpdateHeldShellVisual(False, vect(0,0,0), rot(0,0,0), 50.0);
    if (Rig != None && Rig.Visual != None)
    {
        if (HingeBone != '') Rig.Visual.SetBoneDirection(HingeBone, rot(0, 0, 0), , 0.0, 1);
        if (BoomStick(Gun) != None)
        {
            Rig.Visual.SetBoneScale(4, 1.0, 'Shell_left');
            Rig.Visual.SetBoneScale(5, 1.0, 'Shell_right');
        }
    }
}

function Destroyed()
{
    ClearPose();
    if (HeldShellProp != None) { HeldShellProp.Destroy(); HeldShellProp = None; }
    if (DumpShellEmitter != None) { DumpShellEmitter.Destroy(); DumpShellEmitter = None; }
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
}
