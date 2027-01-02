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
const MECH_LeverAction = 4;

const CH_Empty = 0;
const CH_Live  = 1;
const CH_Spent = 2;

var KFVRWeaponRig Rig;
var KFWeapon Gun;
var int MechType;
var int ChamberCount;
var byte Chambers[12]; // Up to 12 shells (KSG)
var bool bOpen, bHoldingRound, bChainReloading, bNeedsPump, bPumpPulled, bButtonReloading, bPumpAnchorValid;
var bool bPumpLatched, bEmptyBreechOpen, bBreechShellWaitingClose;
var bool bGripPrevious, bPumpPrevious, bReloadBtnPrev, bFlickedWhileHoldingB;
var float OpenAngleDeg, PumpStartX, PumpRearX, PumpSlide01, LastSampleTime, ButtonReloadTimer, ChainCooldown;
var float LeverCycleTimer, ExtractorAnim, ReloadHoldTime, FlickCooldownUntil;
var float BottomSlideAnim, BottomSlideDur;
var name FeederBone;
var vector FeederRestX, FeederRestY, FeederRestZ;
var bool bFeederRestCaptured;
var KFVRTraderProp BreechShellProp, SlideShellProp;
var bool bTubeShellPropsInit;
var float TubeShellRadius;
var rotator PrevAimRot;
var bool bHasPrevAim;
var int LastKnownMag, DumpedCount, InsertedCount, ClosedCount, PumpCount;
var name HingeBone;
var vector HingeRestX, HingeRestY, HingeRestZ;
var bool bHingeRestCaptured;
var Sound SndShellIn, SndPump, SndPumpBack, SndOpen, SndClose, SndDump;
var KFVRTraderProp HeldShellProp;
var bool bHeldShellInit;
var float HeldShellRadius;
var KFVRTraderProp ChamberShellProps[2];
var vector ChamberRel[2];
var bool bChamberRelCaptured, bChamberPropsInit;
var float ChamberShellRadius, ChamberBarrelSep;
var KFVRTraderProp RevShellProps[6];
var vector RevShellRel[6];
var bool bRevRelCaptured, bRevPropsInit;
var float RevChamberSep;
var Emitter DumpShellEmitter;

static function int MechanismFor(KFWeapon W)
{
    if (W == None) return MECH_None;
    if (BoomStick(W) != None || M79GrenadeLauncher(W) != None || SPGrenadeLauncher(W) != None)
        return MECH_BreakAction;
    if (M32GrenadeLauncher(W) != None || Magnum44Pistol(W) != None || FlareRevolver(W) != None)
        return MECH_Cylinder;
    if (Winchester(W) != None)
        return MECH_LeverAction;
    // Note: KSGShotgun (HSG-1) & SPSniperRifle (Longmusket) are magazine/bolt rifles in KFVRUniversalReload!
    if (Shotgun(W) != None || BenelliShotgun(W) != None || TrenchGun(W) != None)
        return MECH_TubeShotgun;
    return MECH_None;
}

static function bool UsesSpeedLoader(KFWeapon W)
{
    return Magnum44Pistol(W) != None;
}

function bool UseSingleRoundMode()
{
    return Rig != None && Rig.bCfgSingleRoundReload;
}

function bool EffectiveSpeedLoader()
{
    return UsesSpeedLoader(Gun) && !UseSingleRoundMode();
}

// Pure testable gate for continuous hold-grip chain-loading:
// While the player keeps Offhand Grip held after inserting a shell/bullet, dipping their hand
// back near the chest ammo pouch automatically picks up the next single round with zero re-grab!
static function bool CanAutoPickupChainRound(bool bChainActive, bool bHolding, bool bGripHeld,
    bool bCanLoadNow, int EmptySlots, int Reserve, float PouchDistM, float CooldownS, optional float PouchRadiusM)
{
    if (PouchRadiusM <= 0.0) PouchRadiusM = 0.24;
    return bChainActive && !bHolding && bGripHeld && bCanLoadNow
        && EmptySlots > 0 && Reserve > 0 && PouchDistM < PouchRadiusM && CooldownS <= 0.0;
}

static function bool IsPumpAction(KFWeapon W)
{
    return W != None && (Shotgun(W) != None || TrenchGun(W) != None);
}

// Shotgun bottom loading-port lifter / shell-feeder bone name (verified from stock KF1 .ukx skeletons!)
static function name FeederBoneFor(KFWeapon W)
{
    if (Shotgun(W) != None) return 'Shell Feeder';
    if (TrenchGun(W) != None) return 'Shell_Trap';
    if (BenelliShotgun(W) != None) return 'Load_Tray';
    return '';
}

// Pure testable shotgun empty-reload stage resolver:
//  1 = STAGE_BREECH_LOAD (1st shell drops into open right-side breech / ejection port)
//  2 = STAGE_PUMP_CLOSE  (1st shell seated in open breech -> pump forward to chamber before bottom loading)
//  3 = STAGE_BOTTOM_PORT (breech closed -> remaining shells slide into animated bottom loading port)
static function int TubeShotgunStage(int LiveCount, bool bBreechOpen, bool bWaitingClose)
{
    if (bWaitingClose) return 2;
    if (LiveCount <= 0 && bBreechOpen) return 1;
    return 3;
}

// Aggressive sticky pump-grip retention: once latched on a shotgun forend, fast/violent
// back-and-forth strokes NEVER disengage unless the player releases grip or pulls far off-axis!
static function bool ShouldKeepPumpLatched(bool bWasLatched, bool bSupportHeld, float GripVal, float PerpDistM, float AlongM)
{
    if (bSupportHeld) return True;
    if (bWasLatched)
        return GripVal > 0.16 && PerpDistM < 0.36 && AlongM > -0.10 && AlongM < 0.85;
    return GripVal > 0.65 && PerpDistM < 0.16 && AlongM > 0.10 && AlongM < 0.56;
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
    if (Magnum44Pistol(W) != None) return 'Chamber_Fulcrum';
    if (Winchester(W) != None) return 'Lever';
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
    {
        if (Winchester(Gun) != None) SndPump = Sound(DynamicLoadObject("KF_RifleSnd.Rifle_Reload_242", class'Sound', True));
        if (SndPump == None) SndPump = Sound(DynamicLoadObject("KF_ShotgunDragonsBreathSnd.TrenchGun_Pump_Forward", class'Sound', True));
    }
    if (SndPumpBack == None)
        SndPumpBack = Sound(DynamicLoadObject("KF_ShotgunDragonsBreathSnd.TrenchGun_Pump_Back", class'Sound', True));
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
    if (S == None || Rig == None) return;
    if (Vol <= 0.0) Vol = 0.85;
    Rig.PlayReloadAudio(S, Vol);
}

function bool CanFireNow()
{
    if (Gun == None) return False;
    if (bOpen) return False;
    if ((MechType == MECH_TubeShotgun || MechType == MECH_LeverAction) && bButtonReloading && CountState(CH_Live) > 0)
    {
        // Pulling trigger during tube/lever B-button reload interrupts immediately to fire!
        bButtonReloading = False;
        bNeedsPump = False;
        return True;
    }
    if ((MechType == MECH_TubeShotgun || MechType == MECH_LeverAction) && bNeedsPump) return False;
    if (MechType == MECH_TubeShotgun && (bEmptyBreechOpen || bBreechShellWaitingClose)) return False;
    return CountState(CH_Live) > 0;
}

function CompleteLeverCycle()
{
    bNeedsPump = False;
    bPumpPulled = False;
    LeverCycleTimer = 0.38;
    PumpCount++;
    EnsureSounds();
    PlayChamberSound(SndPump, 0.85);
    if (Rig != None) { Rig.PulseLeft(0.32, 20); Rig.PulseRight(0.42, 26); }
}

function StartButtonReload()
{
    if ((MechType != MECH_TubeShotgun && MechType != MECH_LeverAction) || Gun == None) return;
    if (UseSingleRoundMode())
    {
        // In Single-Round Realism Mode, pressing B only cycles/chambers an already-loaded round
        // instead of magically auto-feeding shells into the tube!
        if (bNeedsPump && CountState(CH_Live) > 0)
        {
            if (MechType == MECH_LeverAction) CompleteLeverCycle();
            else
            {
                bNeedsPump = False; bEmptyBreechOpen = False; bBreechShellWaitingClose = False; bPumpPulled = False; PumpSlide01 = 0.0; PumpCount++;
                EnsureSounds(); PlayChamberSound(SndPump, 0.85);
                if (Rig != None) { Rig.PulseLeft(0.36, 24); Rig.PulseRight(0.32, 22); }
            }
        }
        return;
    }
    if (CountState(CH_Empty) <= 0 || ReserveRounds() <= 0)
    {
        if (bNeedsPump && CountState(CH_Live) > 0)
        {
            if (MechType == MECH_LeverAction) CompleteLeverCycle();
            else
            {
                bNeedsPump = False; bEmptyBreechOpen = False; bBreechShellWaitingClose = False; bPumpPulled = False; PumpSlide01 = 0.0; PumpCount++;
                EnsureSounds(); PlayChamberSound(SndPump, 0.85);
                if (Rig != None) { Rig.PulseLeft(0.36, 24); Rig.PulseRight(0.32, 22); }
            }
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
    // Keep offhand locked out of foregrip & holsters for the entire continuous hold-grip chain
    // until the player releases Grip!
    if (MechType == MECH_TubeShotgun) return bHoldingRound || bChainReloading;
    return bHoldingRound || bChainReloading || bPumpPulled;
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
    if (Level.NetMode == NM_Client && Rig != None && Rig.BodyReplica != None)
        Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, Live, 1);
}

function bool InitializeFor(KFVRWeaponRig R, KFWeapon W)
{
    local int I, Loaded;
    Rig = R; Gun = W;
    MechType = MechanismFor(W);
    if (MechType == MECH_None) return False;
    ChamberCount = CapacityFor(W, MechType);
    HingeBone = HingeBoneFor(W);
    FeederBone = FeederBoneFor(W);
    Loaded = Clamp(W.MagAmmoRemaining, 0, ChamberCount);
    if (BoomStick(W) != None) Loaded = Clamp(BoomStick(W).SingleShotCount, 0, 2);
    for (I = 0; I < 12; I++)
    {
        if (I < Loaded) Chambers[I] = CH_Live;
        else Chambers[I] = CH_Empty;
    }
    bOpen = False; bHoldingRound = False; bChainReloading = False; bNeedsPump = False; bPumpPulled = False; bButtonReloading = False; bPumpAnchorValid = False;
    bPumpLatched = False; bEmptyBreechOpen = False; bBreechShellWaitingClose = False;
    bHasPrevAim = False; bHingeRestCaptured = False; bFeederRestCaptured = False; bChamberRelCaptured = False; bRevRelCaptured = False;
    bReloadBtnPrev = False; bFlickedWhileHoldingB = False; ReloadHoldTime = 0.0; FlickCooldownUntil = 0.0; ChainCooldown = 0.0;
    OpenAngleDeg = 0.0; PumpSlide01 = 0.0; ButtonReloadTimer = 0.0; LeverCycleTimer = 0.0; ExtractorAnim = 0.0;
    BottomSlideAnim = 0.0; BottomSlideDur = 0.22;
    if (MechType == MECH_TubeShotgun && Loaded == 0)
    {
        // Starting completely empty: breech locked open ready for 1st shell in right-side port!
        bEmptyBreechOpen = True;
        bNeedsPump = True;
        bPumpPulled = True;
        PumpSlide01 = 1.0;
    }
    if (HeldShellProp != None) { HeldShellProp.Destroy(); HeldShellProp = None; }
    bHeldShellInit = False;
    HideChamberShellProps();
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
                if (MechType == MECH_TubeShotgun || MechType == MECH_LeverAction) Chambers[I] = CH_Empty;
                else Chambers[I] = CH_Spent;
                Delta--;
            }
        }
        if (MechType == MECH_LeverAction)
        {
            // Require manual downward arm flick (or lever pull) after EVERY shot before the next round can fire!
            bNeedsPump = True;
        }
        else if (MechType == MECH_TubeShotgun && IsPumpAction(Gun))
        {
            // Pump-action shotguns (Shotgun / TrenchGun): require manual 2H foregrip pump after EVERY shot!
            // If that was the final shell (CurMag == 0), pulling the pump back will lock the breech open
            // for direct right-side ejection-port empty loading!
            bNeedsPump = True;
            bPumpPulled = False;
            bPumpAnchorValid = False;
            bEmptyBreechOpen = False;
            bBreechShellWaitingClose = False;
            PumpSlide01 = 0.0;
        }
        else if (MechType == MECH_TubeShotgun && CurMag == 0)
        {
            // Semi-auto Benelli locks bolt open on last round for direct right-side breech loading!
            bNeedsPump = True;
            bEmptyBreechOpen = True;
            bBreechShellWaitingClose = False;
            bPumpPulled = True;
            PumpSlide01 = 1.0;
        }
    }
    else if (CurMag > LastKnownMag && !bOpen)
    {
        // External ammo grant (e.g. pickup when empty): keep ledger in sync without inventing ammo.
        SyncToGun();
        return;
    }
    LastKnownMag = CountState(CH_Live);
}

function OpenMechanism()
{
    if (bOpen || (MechType != MECH_BreakAction && MechType != MECH_Cylinder)) return;
    bOpen = True;
    bHasPrevAim = False;
    FlickCooldownUntil = Level.TimeSeconds + 0.38;
    EnsureSounds();
    PlayChamberSound(SndOpen, 0.82);
    if (Gun != None) { Gun.StopFire(0); Gun.StopFire(1); }
    if (Rig != None) Rig.PulseRight(0.32, 24);
}

function ToggleOpen()
{
    if (MechType != MECH_BreakAction && MechType != MECH_Cylinder) return;
    if (bOpen) CloseMechanism();
    else OpenMechanism();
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
    if (Magnum44Pistol(Gun) != None && Rig.Visual != None)
    {
        BreechPos = Rig.Visual.GetBoneCoords('Chamber').Origin;
        if (VSize(BreechPos - Rig.DominantHandPosition()) > 0.5 * Rig.Tracking.UnitsPerMetre)
            BreechPos = Rig.DominantHandPosition() + AimDir * (0.14 * Rig.Tracking.UnitsPerMetre);
    }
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
        if (Magnum44Pistol(Gun) != None) ExtractorAnim = 1.0;
        EnsureSounds();
        PlayChamberSound(SndDump, 0.86);
        SpawnDumpedShellEffects(Dumped);
        if (Rig != None) Rig.PulseRight(0.32, 24);
    }
    return Dumped;
}

function int InsertSpeedLoader()
{
    local int I, Added, Avail;
    if (!bOpen || !UsesSpeedLoader(Gun)) return 0;
    Avail = ReserveRounds();
    if (Avail <= 0) return 0;
    for (I = 0; I < ChamberCount && Avail > 0; I++)
    {
        if (Chambers[I] == CH_Empty)
        {
            Chambers[I] = CH_Live;
            InsertedCount++;
            Added++;
            Avail--;
        }
    }
    if (Added > 0)
    {
        SyncToGun();
        EnsureSounds();
        PlayChamberSound(SndShellIn, 0.88);
        if (Rig != None) { Rig.PulseLeft(0.42, 26); Rig.PulseRight(0.32, 20); Rig.ReloadCount++; }
    }
    return Added;
}

function bool InsertOneRound()
{
    local int I;
    if (MechType != MECH_TubeShotgun && MechType != MECH_LeverAction && !bOpen) return False;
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
    bChainReloading = False;
    bHasPrevAim = False;
    FlickCooldownUntil = Level.TimeSeconds + 0.38;
    ClosedCount++;
    SyncToGun();
    EnsureSounds();
    PlayChamberSound(SndClose, 0.85);
    if (Rig != None) Rig.PulseRight(0.45, 32);
}

// Pure gesture detector for unit-testing flick closure (pitch-up for break-action, strong sideways snap for cylinder).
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
        // Deliberate, crisp sideways wrist snap (roll or yaw) closes M32 / Revolver cylinder (never normal aiming).
        DegPerSec = FMax(Abs(dRoll), Abs(dYaw)) / Dt;
        return DegPerSec >= 340.0 && FMax(Abs(dRoll), Abs(dYaw)) >= 12.0;
    }
    return False;
}

static function bool DetectCylinderOpenFlick(rotator PrevRot, rotator CurRot, float Dt)
{
    local float dRoll, dYaw, DegPerSec;
    if (Dt < 0.002 || Dt > 0.15) return False;
    dRoll = float(class'KFVRBodyIKMath'.static.NormalizeAngle(CurRot.Roll - PrevRot.Roll)) * (360.0 / 65536.0);
    dYaw  = float(class'KFVRBodyIKMath'.static.NormalizeAngle(CurRot.Yaw - PrevRot.Yaw)) * (360.0 / 65536.0);
    DegPerSec = FMax(Abs(dRoll), Abs(dYaw)) / Dt;
    return DegPerSec >= 320.0 && FMax(Abs(dRoll), Abs(dYaw)) >= 11.0;
}

// Winchester lever-action manual cycle: deliberate DOWNWARD wrist/arm flick!
static function bool DetectLeverFlick(rotator PrevRot, rotator CurRot, float Dt)
{
    local float dPitch;
    if (Dt < 0.002 || Dt > 0.15) return False;
    dPitch = float(class'KFVRBodyIKMath'.static.NormalizeAngle(CurRot.Pitch - PrevRot.Pitch)) * (360.0 / 65536.0);
    return (-dPitch / Dt) >= 165.0 && dPitch <= -6.5;
}

// Pure testable gun-space hinge rotation:
//  - Break-action: -Pitch swings front (+X) barrels DOWNWARD toward floor.
//  - Lever-action: +Pitch swings rear (-X) lever loop DOWNWARD toward floor!
//  - Cylinder:     -Roll swings cylinder out cleanly to the LEFT side.
static function rotator HingeLocalTurn(int Mech, float AngleDeg)
{
    local rotator R;
    if (Mech == MECH_Cylinder)
        R.Roll = -int(AngleDeg * (65536.0 / 360.0));
    else if (Mech == MECH_LeverAction)
        R.Pitch = int(AngleDeg * (65536.0 / 360.0));
    else
        R.Pitch = -int(AngleDeg * (65536.0 / 360.0));
    return R;
}

static function name RevShellBoneName(int Idx)
{
    if (Idx == 0) return 'bullet_Shell';
    if (Idx == 1) return 'Bullet_Shell01';
    if (Idx == 2) return 'Bullet_Shell02';
    if (Idx == 3) return 'Bullet_Shell03';
    if (Idx == 4) return 'Bullet_Shell04';
    return 'Bullet_Shell05';
}

function HideChamberShellProps()
{
    local int I;
    for (I = 0; I < 2; I++)
        if (ChamberShellProps[I] != None) ChamberShellProps[I].bHidden = True;
    for (I = 0; I < 6; I++)
        if (RevShellProps[I] != None) RevShellProps[I].bHidden = True;
    if (BreechShellProp != None) BreechShellProp.bHidden = True;
    if (SlideShellProp != None) SlideShellProp.bHidden = True;
}

function EnsureTubeShellProps()
{
    local StaticMesh SM;
    local plane Bounds;
    if (bTubeShellPropsInit) return;
    bTubeShellPropsInit = True;
    SM = StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.12Guage_Shell", class'StaticMesh', True));
    if (SM == None) return;
    BreechShellProp = Spawn(class'KFVRTraderProp', self);
    if (BreechShellProp != None)
    {
        BreechShellProp.SetupMesh(SM, 1.0, True);
        BreechShellProp.SetDrawScale(1.0);
        Bounds = BreechShellProp.GetRenderBoundingSphere();
        TubeShellRadius = FMax(0.1, Bounds.W);
        BreechShellProp.bHidden = True;
    }
    SlideShellProp = Spawn(class'KFVRTraderProp', self);
    if (SlideShellProp != None)
    {
        SlideShellProp.SetupMesh(SM, 1.0, True);
        SlideShellProp.SetDrawScale(1.0);
        SlideShellProp.bHidden = True;
    }
}

function vector TubeBreechWorldPos(float Units)
{
    local vector GX, GY, GZ, GunPos;
    local coords BC;
    if (Rig == None) return vect(0, 0, 0);
    GunPos = Rig.DominantHandPosition();
    if (Rig.Visual != None && !Rig.Visual.bHidden)
    {
        GetAxes(Rig.Visual.Rotation, GX, GY, GZ);
        if (Rig.Visual.bGenSecActionFound && Rig.Visual.GenSecActionBone != '')
        {
            BC = Rig.Visual.GetBoneCoords(Rig.Visual.GenSecActionBone);
            if (VSize(BC.Origin - GunPos) > 0.02 * Units && VSize(BC.Origin - GunPos) < 0.65 * Units)
                return BC.Origin - GX * (0.012 * Units) + GY * (0.008 * Units);
        }
        return Rig.Visual.Location
            + GX * ((Rig.Visual.PalmLocal.X + 0.155 * Rig.Visual.ModelUnitsPerMetre) * Rig.Visual.DrawScale)
            + GY * (Rig.Visual.TipLocal.Y * Rig.Visual.DrawScale + 0.018 * Units)
            + GZ * (Rig.Visual.TipLocal.Z * Rig.Visual.DrawScale - 0.022 * Units);
    }
    GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
    return GunPos + GX * (0.155 * Units) + GY * (0.022 * Units) + GZ * (0.085 * Units);
}

function vector TubeBottomPortWorldPos(float Units)
{
    local vector GX, GY, GZ, GunPos;
    local coords FC;
    if (Rig == None) return vect(0, 0, 0);
    GunPos = Rig.DominantHandPosition();
    if (Rig.Visual != None && !Rig.Visual.bHidden)
    {
        GetAxes(Rig.Visual.Rotation, GX, GY, GZ);
        if (FeederBone != '')
        {
            FC = Rig.Visual.GetBoneCoords(FeederBone);
            if (VSize(FC.Origin - GunPos) > 0.02 * Units && VSize(FC.Origin - GunPos) < 0.65 * Units)
                return FC.Origin - GZ * (0.012 * Units);
        }
        return Rig.Visual.Location
            + GX * ((Rig.Visual.PalmLocal.X + 0.135 * Rig.Visual.ModelUnitsPerMetre) * Rig.Visual.DrawScale)
            + GY * (Rig.Visual.TipLocal.Y * Rig.Visual.DrawScale)
            + GZ * (Rig.Visual.TipLocal.Z * Rig.Visual.DrawScale - 0.072 * Units);
    }
    GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
    return GunPos + GX * (0.135 * Units) + GZ * (0.032 * Units);
}

function UpdateTubeReloadVisuals(float Delta)
{
    local vector GX, GY, GZ, PortPos, ShellPos, SX, SY, SZ, WX, WY, WZ;
    local rotator VisRot, ShellRot, LiftTurn;
    local float Units, Scale, Phase, LiftDeg;
    local coords FC;

    if (MechType != MECH_TubeShotgun || Rig == None || Rig.Visual == None || Rig.Visual.bHidden)
    {
        if (BreechShellProp != None) BreechShellProp.bHidden = True;
        if (SlideShellProp != None) SlideShellProp.bHidden = True;
        return;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    VisRot = Rig.Visual.Rotation;
    GetAxes(VisRot, GX, GY, GZ);
    EnsureTubeShellProps();
    Scale = FClamp((0.034 * Units) / FMax(0.1, TubeShellRadius), 0.15, 3.8);

    // 1. Visible red 12-gauge shell seated directly inside the open right-side breech / ejection port!
    if (BreechShellProp != None)
    {
        if (bBreechShellWaitingClose)
        {
            PortPos = TubeBreechWorldPos(Units);
            // 12Guage_Shell nose is -X -> orient nose forward along barrel (+GX)
            ShellRot = OrthoRotation(-GX, -GY, GZ);
            BreechShellProp.SetLocation(PortPos);
            BreechShellProp.SetRotation(ShellRot);
            BreechShellProp.SetDrawScale(Scale);
            BreechShellProp.AmbientGlow = 72;
            BreechShellProp.bHidden = False;
        }
        else
        {
            BreechShellProp.bHidden = True;
        }
    }

    // 2. Animated bottom loading port: shell smoothly slides up & forward directly across the real
    //    shotgun lifter bone (Shell Feeder / Shell_Trap / Load_Tray) into the magazine tube!
    if (BottomSlideAnim > 0.0)
    {
        BottomSlideAnim = FMax(0.0, BottomSlideAnim - Delta);
        Phase = 1.0 - FClamp(BottomSlideAnim / FMax(0.05, BottomSlideDur), 0.0, 1.0);
        if (SlideShellProp != None)
        {
            PortPos = TubeBottomPortWorldPos(Units);
            ShellPos = PortPos - GX * (0.020 * Units) - GZ * (0.016 * Units)
                + GX * (Phase * 0.078 * Units) + GZ * (Phase * 0.022 * Units);
            SX = Normal(-GX * 0.94 - GZ * 0.34);
            SY = -GY;
            SZ = Normal(SX cross SY);
            SlideShellProp.SetLocation(ShellPos);
            SlideShellProp.SetRotation(OrthoRotation(SX, SY, SZ));
            SlideShellProp.SetDrawScale(Scale);
            SlideShellProp.AmbientGlow = 72;
            SlideShellProp.bHidden = False;
        }
    }
    else if (SlideShellProp != None)
    {
        SlideShellProp.bHidden = True;
    }

    // Pivot real bottom loading-port lifter flap upward into receiver during shell slide!
    if (FeederBone != '')
    {
        if (!bFeederRestCaptured)
        {
            Rig.Visual.SetBoneDirection(FeederBone, rot(0, 0, 0), , 0.0, 1);
            Rig.Visual.BoneRefresh();
            FC = Rig.Visual.GetBoneCoords(FeederBone);
            if (VSize(FC.XAxis) > 0.5 && VSize(FC.YAxis) > 0.5 && VSize(FC.ZAxis) > 0.5)
            {
                FeederRestX = Normal(FC.XAxis << VisRot);
                FeederRestY = Normal(FC.YAxis << VisRot);
                FeederRestZ = Normal(FC.ZAxis << VisRot);
                bFeederRestCaptured = True;
            }
        }
        if (bFeederRestCaptured)
        {
            if (BottomSlideAnim > 0.005)
            {
                Phase = 1.0 - FClamp(BottomSlideAnim / FMax(0.05, BottomSlideDur), 0.0, 1.0);
                LiftDeg = Sin(Phase * 3.14159265) * 34.0;
                LiftTurn.Pitch = int(LiftDeg * (65536.0 / 360.0));
                WX = (FeederRestX >> LiftTurn) >> VisRot;
                WY = (FeederRestY >> LiftTurn) >> VisRot;
                WZ = (FeederRestZ >> LiftTurn) >> VisRot;
                Rig.Visual.SetBoneDirection(FeederBone, OrthoRotation(WX, WY, WZ), vect(0, 0, 0), 1.0, 1);
            }
            else
            {
                Rig.Visual.SetBoneDirection(FeederBone, rot(0, 0, 0), , 0.0, 1);
            }
        }
    }
}

function EnsureRevShellProps()
{
    local StaticMesh SM;
    local int I;
    if (bRevPropsInit) return;
    bRevPropsInit = True;
    SM = StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.Handcannon_Shell", class'StaticMesh', True));
    if (SM == None) return;
    for (I = 0; I < 6; I++)
    {
        RevShellProps[I] = Spawn(class'KFVRTraderProp', self);
        if (RevShellProps[I] != None)
        {
            RevShellProps[I].SetupMesh(SM, 1.0, True);
            RevShellProps[I].SetDrawScale(1.0);
            RevShellProps[I].bHidden = True;
        }
    }
}

function EnsureChamberShellProps()
{
    local StaticMesh SM;
    local plane Bounds;
    local int I;
    if (bChamberPropsInit) return;
    bChamberPropsInit = True;
    SM = StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.12Guage_Shell", class'StaticMesh', True));
    if (SM == None) return;
    for (I = 0; I < 2; I++)
    {
        ChamberShellProps[I] = Spawn(class'KFVRTraderProp', self);
        if (ChamberShellProps[I] != None)
        {
            ChamberShellProps[I].SetupMesh(SM, 1.0, True);
            ChamberShellProps[I].SetDrawScale(1.0);
            if (ChamberShellRadius < 0.05)
            {
                Bounds = ChamberShellProps[I].GetRenderBoundingSphere();
                ChamberShellRadius = FMax(0.1, Bounds.W);
            }
            ChamberShellProps[I].bHidden = True;
        }
    }
}

// Exact Double Barrel (BoomStick_Trip) flush shell X offset relative to the Barrel hinge bone.
// Measured from KF_Weapons_Trip.ukx :: BoomStick_Trip:
//   Barrel hinge X=13.506, Barrel breech face X=10.090 (-3.416 = -2.556 * BarrelSep),
//   12Guage_Shell (diameter 1.005 scaled to 0.84*BarrelSep) has brass rim at -1.180 (-0.883 * BarrelSep)
//   behind its origin when oriented with crimp forward. Assigning X = -1.71 * BarrelSep seats the brass
//   rim right flush (~1.2 mm proud lip) at X=10.04 against the 10.09 breech face instead of deep inside!
static function float BoomStickFlushShellOffsetX(float BarrelSep)
{
    return -BarrelSep * 1.71;
}

// Generous, bolt-anchored M4 Combat Shotgun (BenelliShotgun + GoldenBenelliShotgun) bolt-reset check.
// Triggers cleanly on either a Grip press within 15 cm of the real right-side Bolt bone OR touching/slapping
// the bolt directly within 9.5 cm with Grip held (never finicky or reliant on a dead-center barrel guess).
static function bool CanTriggerBenelliBoltReset(vector HandPos, vector BoltPos, float Units, bool bGripNow, bool bGripPrev)
{
    local float Dist;
    if (!bGripNow || Units < 1.0) return False;
    Dist = VSize(HandPos - BoltPos);
    if (!bGripPrev && Dist < 0.15 * Units) return True;
    if (Dist < 0.095 * Units) return True;
    return False;
}

function ApplyVisualHinge(float Delta)
{
    local float TargetDeg, Scale, Units;
    local rotator LocalTurn, VisRot, ShellRot;
    local coords C, SL, SR;
    local vector WX, WY, WZ, SX, SY, SZ, BarrelOrigin, ShellPos;
    local int I;
    if (Rig == None || Rig.Visual == None) return;

    if (HingeBone == '')
    {
        HideChamberShellProps();
        return;
    }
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
            if (BoomStick(Gun) != None && Rig.Visual.DrawScale > 0.001)
            {
                SL = Rig.Visual.GetBoneCoords('Shell_left');
                SR = Rig.Visual.GetBoneCoords('Shell_right');
                if (VSize(SL.Origin - C.Origin) > 0.1 && VSize(SR.Origin - C.Origin) > 0.1)
                {
                    ChamberBarrelSep = VSize(SR.Origin - SL.Origin) / Rig.Visual.DrawScale;
                    ChamberRel[0] = ((SL.Origin - C.Origin) << VisRot) / Rig.Visual.DrawScale;
                    ChamberRel[1] = ((SR.Origin - C.Origin) << VisRot) / Rig.Visual.DrawScale;
                    // Seat both shells coaxially on the twin bore Y/Z centerlines with brass rims flush at the breech!
                    ChamberRel[0].X = BoomStickFlushShellOffsetX(ChamberBarrelSep);
                    ChamberRel[1].X = BoomStickFlushShellOffsetX(ChamberBarrelSep);
                    bChamberRelCaptured = True;
                }
            }
            if (Magnum44Pistol(Gun) != None && Rig.Visual.DrawScale > 0.001)
            {
                bRevRelCaptured = True;
                for (I = 0; I < 6; I++)
                {
                    SL = Rig.Visual.GetBoneCoords(RevShellBoneName(I));
                    if (VSize(SL.Origin - C.Origin) < 0.05) { bRevRelCaptured = False; break; }
                    RevShellRel[I] = ((SL.Origin - C.Origin) << VisRot) / Rig.Visual.DrawScale;
                }
                if (bRevRelCaptured)
                    RevChamberSep = VSize(RevShellRel[1] - RevShellRel[0]);
            }
        }
    }

    TargetDeg = 0.0;
    if (MechType == MECH_LeverAction)
    {
        if (LeverCycleTimer > 0.0)
        {
            LeverCycleTimer = FMax(0.0, LeverCycleTimer - Delta);
            TargetDeg = Sin((LeverCycleTimer / 0.42) * 3.14159) * 58.0;
            OpenAngleDeg = TargetDeg;
        }
        else if (bPumpPulled)
        {
            TargetDeg = 54.0;
            OpenAngleDeg += (TargetDeg - OpenAngleDeg) * FClamp(Delta * 18.0, 0.0, 1.0);
        }
        else
        {
            OpenAngleDeg += (0.0 - OpenAngleDeg) * FClamp(Delta * 18.0, 0.0, 1.0);
        }
        if (Rig.Visual != None && Rig.Visual.bGenActionCalibrated && Rig.Visual.GenActionBone == 'Bolt')
        {
            if (OpenAngleDeg > 1.0)
                Rig.Visual.SetBoneLocation('Bolt', Rig.Visual.GenModelToBoneOffset(vect(-1, 0, 0) * ((OpenAngleDeg / 58.0) * 0.068 * Rig.Visual.ModelUnitsPerMetre), True), 1.0);
            else
                Rig.Visual.SetBoneLocation('Bolt', vect(0, 0, 0), 1.0);
        }
    }
    else
    {
        if (bOpen)
        {
            if (BoomStick(Gun) != None) TargetDeg = 54.0;
            else if (Magnum44Pistol(Gun) != None) TargetDeg = 72.0;
            else if (M32GrenadeLauncher(Gun) != None) TargetDeg = 50.0;
            else TargetDeg = 38.0;
        }
        OpenAngleDeg += (TargetDeg - OpenAngleDeg) * FClamp(Delta * 16.0, 0.0, 1.0);
    }

    // .44 Magnum ejector rod unloading animation!
    if (Magnum44Pistol(Gun) != None)
    {
        if (ExtractorAnim > 0.0)
        {
            ExtractorAnim = FMax(0.0, ExtractorAnim - Delta * 3.2);
            Rig.Visual.SetBoneLocation('Bullet_Ejector_Button', vect(-1, 0, 0) * (Sin(ExtractorAnim * 3.14159) * 1.8), 1.0);
        }
        else
        {
            Rig.Visual.SetBoneLocation('Bullet_Ejector_Button', vect(0, 0, 0), 1.0);
        }
    }
    if (OpenAngleDeg < 0.5 || !bHingeRestCaptured)
    {
        Rig.Visual.SetBoneDirection(HingeBone, rot(0, 0, 0), , 0.0, 1);
        HideChamberShellProps();
        if (BoomStick(Gun) != None)
        {
            if (Chambers[0] != CH_Empty) Rig.Visual.SetBoneScale(4, 1.0, 'Shell_left');
            else Rig.Visual.SetBoneScale(4, 0.0, 'Shell_left');
            if (Chambers[1] != CH_Empty) Rig.Visual.SetBoneScale(5, 1.0, 'Shell_right');
            else Rig.Visual.SetBoneScale(5, 0.0, 'Shell_right');
        }
        if (Magnum44Pistol(Gun) != None)
        {
            for (I = 0; I < 6; I++)
            {
                if (Chambers[I] != CH_Empty) Rig.Visual.SetBoneScale(6 + I, 1.0, RevShellBoneName(I));
                else Rig.Visual.SetBoneScale(6 + I, 0.0, RevShellBoneName(I));
            }
        }
        return;
    }

    // Rotate the captured bone rest frame in GUN SPACE (not ambiguous bone-local space!)
    LocalTurn = HingeLocalTurn(MechType, OpenAngleDeg);
    WX = (HingeRestX >> LocalTurn) >> VisRot;
    WY = (HingeRestY >> LocalTurn) >> VisRot;
    WZ = (HingeRestZ >> LocalTurn) >> VisRot;
    Rig.Visual.SetBoneDirection(HingeBone, OrthoRotation(WX, WY, WZ), vect(0, 0, 0), 1.0, 1);

    // .44 Magnum's stock bullet_Shell..05 bones are children of the Revolver frame (not Chamber_Fulcrum),
    // so hide them while swung open and render 6 real Handcannon_Shells seated INSIDE the swung-out cylinder!
    if (Magnum44Pistol(Gun) != None)
    {
        for (I = 0; I < 6; I++)
            Rig.Visual.SetBoneScale(6 + I, 0.0, RevShellBoneName(I));
        if (bRevRelCaptured)
        {
            EnsureRevShellProps();
            Units = Rig.Tracking.UnitsPerMetre;
            C = Rig.Visual.GetBoneCoords(HingeBone);
            BarrelOrigin = C.Origin;
            SX = (vect(1, 0, 0) >> LocalTurn) >> VisRot;
            SY = (vect(0, 1, 0) >> LocalTurn) >> VisRot;
            SZ = (vect(0, 0, 1) >> LocalTurn) >> VisRot;
            // 12Guage_Shell's front star-crimp nose points along -X and its brass rim flange sits at +X;
            // rotate 180 deg around Z (-SX, -SY, SZ) so the crimp points down the barrel & brass sits flush at breech!
            ShellRot = OrthoRotation(-SX, -SY, SZ);
            if (RevChamberSep > 0.1)
                Scale = FClamp((RevChamberSep * Rig.Visual.DrawScale * 0.72) / 0.737, 0.12, 3.0);
            else
                Scale = FClamp((0.011 * Units) / 0.737, 0.12, 3.0);
            for (I = 0; I < 6; I++)
            {
                if (RevShellProps[I] == None) continue;
                if (Chambers[I] != CH_Empty)
                {
                    ShellPos = BarrelOrigin + (((RevShellRel[I] >> LocalTurn) * Rig.Visual.DrawScale) >> VisRot);
                    RevShellProps[I].SetLocation(ShellPos);
                    RevShellProps[I].SetRotation(ShellRot);
                    RevShellProps[I].SetDrawScale(Scale);
                    RevShellProps[I].AmbientGlow = 56;
                    RevShellProps[I].bHidden = False;
                }
                else
                {
                    RevShellProps[I].bHidden = True;
                }
            }
        }
    }

    // BoomStick's stock Shell_left / Shell_right bones are children of the receiver (not Barrel),
    // so when Barrel hinges downward they stay floating at the breech. Hide those two stock bones
    // while open and render real 12-gauge shells seated coaxially INSIDE the hinged barrels!
    if (BoomStick(Gun) != None)
    {
        Rig.Visual.SetBoneScale(4, 0.0, 'Shell_left');
        Rig.Visual.SetBoneScale(5, 0.0, 'Shell_right');
        if (bChamberRelCaptured)
        {
            EnsureChamberShellProps();
            Units = Rig.Tracking.UnitsPerMetre;
            C = Rig.Visual.GetBoneCoords(HingeBone);
            BarrelOrigin = C.Origin;
            SX = (vect(1, 0, 0) >> LocalTurn) >> VisRot;
            SY = (vect(0, 1, 0) >> LocalTurn) >> VisRot;
            SZ = (vect(0, 0, 1) >> LocalTurn) >> VisRot;
            // 12Guage_Shell's front star-crimp nose points along -X and its brass rim flange sits at +X;
            // rotate 180 deg around Z (-SX, -SY, SZ) so the crimp points down the barrel & brass sits flush at breech!
            ShellRot = OrthoRotation(-SX, -SY, SZ);
            // Match 12Guage_Shell diameter (1.005 UU) cleanly to 84% of the measured twin-barrel separation!
            if (ChamberBarrelSep > 0.1)
                Scale = FClamp((ChamberBarrelSep * Rig.Visual.DrawScale * 0.84) / 1.005, 0.15, 4.0);
            else
                Scale = FClamp((0.036 * Units) / FMax(0.1, ChamberShellRadius), 0.15, 4.0);
            for (I = 0; I < 2; I++)
            {
                if (ChamberShellProps[I] == None) continue;
                if (Chambers[I] != CH_Empty)
                {
                    ShellPos = BarrelOrigin + (((ChamberRel[I] >> LocalTurn) * Rig.Visual.DrawScale) >> VisRot);
                    ChamberShellProps[I].SetLocation(ShellPos);
                    ChamberShellProps[I].SetRotation(ShellRot);
                    ChamberShellProps[I].SetDrawScale(Scale);
                    ChamberShellProps[I].AmbientGlow = 48;
                    ChamberShellProps[I].bHidden = False;
                }
                else
                {
                    ChamberShellProps[I].bHidden = True;
                }
            }
        }
    }
}

static function string ShellMeshPathFor(KFWeapon W, out float OutLengthM)
{
    OutLengthM = 0.072;
    if (W == None) return "kf_generic_sm.Bullet_Shells.12Guage_Shell";
    if (M79GrenadeLauncher(W) != None || SPGrenadeLauncher(W) != None || M32GrenadeLauncher(W) != None)
    {
        OutLengthM = 0.105;
        return "kf_generic_sm.Bullet_Shells.40mm_Warhead";
    }
    if (Magnum44Pistol(W) != None || FlareRevolver(W) != None)
    {
        OutLengthM = 0.052;
        return "kf_generic_sm.Bullet_Shells.Handcannon_Shell";
    }
    if (Winchester(W) != None || SPSniperRifle(W) != None)
    {
        OutLengthM = 0.068;
        return "kf_generic_sm.Bullet_Shells.winchester_shell";
    }
    return "kf_generic_sm.Bullet_Shells.12Guage_Shell";
}

function UpdateHeldShellVisual(bool bShow, vector HandPos, rotator HandRot, float Units)
{
    local StaticMesh SM;
    local plane Bounds;
    local string MeshPath;
    local float DesiredLenM, Scale, InwardY;
    local vector HX, HY, HZ;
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
        if (SM == None) SM = StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.12Guage_Shell", class'StaticMesh', True));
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
        Scale = FClamp((DesiredLenM * 0.5 * Units) / HeldShellRadius, 0.12, 4.0);
        GetAxes(HandRot, HX, HY, HZ);
        InwardY = 1.0;
        if (Rig != None && Rig.bCfgLeftHanded) InwardY = -1.0;
        // Seat the pinched shell forward in the offhand fingertips (+9.5 cm ahead of wrist cut).
        HeldShellProp.SetLocation(HandPos + HX * (0.095 * Units) + HY * (InwardY * 0.018 * Units));
        if (Winchester(Gun) != None)
        {
            // winchester_shell bullet nose points along -X; flip & angle 35 deg inward into side loading gate!
            HeldShellProp.SetRotation(OrthoRotation(Normal(-HX * 0.80 + HY * (InwardY * 0.60)), Normal(HZ cross Normal(-HX * 0.80 + HY * (InwardY * 0.60))), HZ));
        }
        else if (EffectiveSpeedLoader())
        {
            // Scale speedloader round bundle cleanly upright/forward in hand for .44 Magnum standard mode!
            Scale = FClamp(Scale * 1.45, 0.25, 4.5);
            HeldShellProp.SetRotation(HandRot);
        }
        else if (Magnum44Pistol(Gun) != None || FlareRevolver(Gun) != None)
        {
            // Single realistic brass .44 / flare cartridge pointed nose-forward in fingertips!
            HeldShellProp.SetRotation(OrthoRotation(-HX, -HY, HZ));
        }
        else if (BoomStick(Gun) != None || Shotgun(Gun) != None || BenelliShotgun(Gun) != None || TrenchGun(Gun) != None)
        {
            // 12Guage_Shell's plastic crimp nose points along -X and brass rim at +X -> point nose forward!
            HeldShellProp.SetRotation(OrthoRotation(-HX, -HY, HZ));
        }
        else
        {
            HeldShellProp.SetRotation(HandRot);
        }
        HeldShellProp.SetDrawScale(Scale);
        HeldShellProp.AmbientGlow = 80;
        HeldShellProp.bHidden = False;
    }
}

function Update(float Delta)
{
    local vector ChestPos, BreechPos, PortPos, AimDir, RelHand, HandPos, GunPos, HeldShellPos, HX, HY, HZ, GX, GY, GZ;
    local rotator CurAim, LocalTurn;
    local float Units, Dt, Now, InsertRad, DistInsert, InwardY, PumpPerpM;
    local bool LeftGrip, bReloadBtn, bCanLoadTubeNow, bOnPumpNow;
    local int TubeStage;
    local coords BarrelC;

    if (Rig == None || Gun == None || Rig.Gun != Gun || Rig.bHolstered)
    {
        bHoldingRound = False; bChainReloading = False; bPumpPulled = False; bPumpLatched = False; bHasPrevAim = False; bButtonReloading = False;
        UpdateHeldShellVisual(False, vect(0,0,0), rot(0,0,0), 50.0);
        HideChamberShellProps();
        return;
    }

    if (ChainCooldown > 0.0) ChainCooldown = FMax(0.0, ChainCooldown - Delta);
    ReconcileFiredShots();
    // Advance sequential B-button tube-shotgun / lever-action reload (interruptible anytime by Trigger!)
    if ((MechType == MECH_TubeShotgun || MechType == MECH_LeverAction) && bButtonReloading)
    {
        if (CountState(CH_Empty) <= 0 || ReserveRounds() <= 0)
        {
            bButtonReloading = False;
            if (bNeedsPump && CountState(CH_Live) > 0)
            {
                if (MechType == MECH_LeverAction) CompleteLeverCycle();
                else
                {
                    bNeedsPump = False; bEmptyBreechOpen = False; bBreechShellWaitingClose = False; bPumpPulled = False; PumpSlide01 = 0.0; PumpCount++;
                    EnsureSounds(); PlayChamberSound(SndPump, 0.85);
                    Rig.PulseLeft(0.38, 26); Rig.PulseRight(0.32, 22);
                }
            }
        }
        else
        {
            ButtonReloadTimer -= Delta;
            if (ButtonReloadTimer <= 0.0)
            {
                if (InsertOneRound())
                {
                    if (MechType == MECH_TubeShotgun)
                    {
                        BottomSlideAnim = BottomSlideDur;
                        bEmptyBreechOpen = False;
                        bBreechShellWaitingClose = False;
                    }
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
    bReloadBtn = (Rig.Tracking.Flags & 32) != 0;

    // 0. .44 Magnum Hold-Reload (Right B) + deliberate sideways wrist flick to swing cylinder OUT and snap IN!
    // Quick-tapping B without flicking still toggles open/closed cleanly.
    if (UsesSpeedLoader(Gun))
    {
        Now = Rig.Tracking.InputSeconds;
        if (bReloadBtn)
        {
            if (!bReloadBtnPrev) { ReloadHoldTime = 0.0; bFlickedWhileHoldingB = False; }
            ReloadHoldTime += Delta;
            if (bHasPrevAim && !bHoldingRound && Level.TimeSeconds >= FlickCooldownUntil)
            {
                Dt = Now - LastSampleTime;
                if (!bOpen && DetectCylinderOpenFlick(PrevAimRot, CurAim, Dt))
                {
                    bFlickedWhileHoldingB = True;
                    OpenMechanism();
                }
                else if (bOpen && DetectClosureFlick(MECH_Cylinder, PrevAimRot, CurAim, Dt))
                {
                    bFlickedWhileHoldingB = True;
                    CloseMechanism();
                }
            }
        }
        else if (bReloadBtnPrev && !bFlickedWhileHoldingB && ReloadHoldTime < 0.45 && Level.TimeSeconds >= FlickCooldownUntil)
        {
            ToggleOpen();
        }
        bReloadBtnPrev = bReloadBtn;
    }

    // 1. Open breech / cylinder: physically tilt barrel up (or break downward) to eject spent shells, flick to snap shut!
    if (bOpen)
    {
        if (CountState(CH_Spent) > 0 && (AimDir.Z > 0.22 || (MechType == MECH_BreakAction && (AimDir.Z < -0.35 || OpenAngleDeg > 32.0))))
            DumpSpentShells();

        Now = Rig.Tracking.InputSeconds;
        if (bHasPrevAim && !bHoldingRound && Level.TimeSeconds >= FlickCooldownUntil)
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
    else if (MechType == MECH_LeverAction)
    {
        // Lever-action manual downward arm/wrist flick cycles the lever after every shot!
        Now = Rig.Tracking.InputSeconds;
        if (bNeedsPump && CountState(CH_Live) > 0 && bHasPrevAim && !bHoldingRound && Level.TimeSeconds >= FlickCooldownUntil)
        {
            Dt = Now - LastSampleTime;
            if (DetectLeverFlick(PrevAimRot, CurAim, Dt))
            {
                FlickCooldownUntil = Level.TimeSeconds + 0.28;
                CompleteLeverCycle();
            }
        }
        PrevAimRot = CurAim; LastSampleTime = Now; bHasPrevAim = True;
    }
    else if (UsesSpeedLoader(Gun))
    {
        PrevAimRot = CurAim; LastSampleTime = Rig.Tracking.InputSeconds; bHasPrevAim = True;
    }
    else
    {
        bHasPrevAim = False;
    }

    // 2. Grab round / speedloader from chest pouch & insert into REAL open breech / swung-out cylinder / side gate!
    ChestPos = Rig.ChestAmmoPosition();
    BreechPos = GunPos + AimDir * (0.14 * Units);
    if (BoomStick(Gun) != None && bOpen && Rig.Visual != None)
    {
        // Target the ACTUAL open twin-breech face on the hinged Barrel bone (never a stale fixed offset!).
        BarrelC = Rig.Visual.GetBoneCoords('Barrel');
        if (bChamberRelCaptured && VSize(BarrelC.Origin - GunPos) < 0.65 * Units)
        {
            LocalTurn = HingeLocalTurn(MECH_BreakAction, OpenAngleDeg);
            BreechPos = BarrelC.Origin + ((((ChamberRel[0] + ChamberRel[1]) * 0.5) >> LocalTurn) * Rig.Visual.DrawScale >> Rig.Visual.Rotation);
        }
        else if (VSize(BarrelC.Origin - GunPos) < 0.65 * Units)
        {
            BreechPos = BarrelC.Origin;
        }
    }
    else if (Magnum44Pistol(Gun) != None && bOpen && Rig.Visual != None)
    {
        // Load directly into the swung-out cylinder outside the left side of the frame (not center of frame)!
        BreechPos = Rig.Visual.GetBoneCoords('Chamber').Origin;
        if (VSize(BreechPos - GunPos) > 0.45 * Units || VSize(BreechPos - GunPos) < 0.02 * Units)
            BreechPos = GunPos + AimDir * (0.13 * Units) - (vect(0, 1, 0) >> CurAim) * (0.045 * Units);
    }
    else if (Winchester(Gun) != None)
    {
        // Winchester side loading gate sits cleanly on the right receiver face ahead of the grip.
        BreechPos = GunPos + AimDir * (0.14 * Units) + (vect(0, 1, 0) >> CurAim) * (0.025 * Units) + (vect(0, 0, 1) >> CurAim) * (0.02 * Units);
    }
    else if (MechType == MECH_TubeShotgun)
    {
        TubeStage = TubeShotgunStage(CountState(CH_Live), bEmptyBreechOpen, bBreechShellWaitingClose);
        if (TubeStage == 1)
            BreechPos = TubeBreechWorldPos(Units);
        else
            BreechPos = TubeBottomPortWorldPos(Units);
    }
    bCanLoadTubeNow = (bOpen || MechType == MECH_LeverAction
        || (MechType == MECH_TubeShotgun && !bBreechShellWaitingClose));
    if (Rig.OffhandTracked())
    {
        if (!LeftGrip)
        {
            bHoldingRound = False;
            bChainReloading = False;
        }
        else if (!bHoldingRound && !bGripPrevious)
        {
            if (bCanLoadTubeNow && ReserveRounds() > 0 && CountState(CH_Empty) > 0
                && VSize(HandPos - ChestPos) < Rig.GetSlotRadius(7) * Units)
            {
                // If completely empty on a shotgun and player grabs a shell before pumping back,
                // smoothly open the right-side breech so the 1st shell always drops cleanly into the breech!
                if (MechType == MECH_TubeShotgun && CountState(CH_Live) == 0 && !bEmptyBreechOpen)
                {
                    bEmptyBreechOpen = True;
                    bNeedsPump = True;
                    bPumpPulled = True;
                    PumpSlide01 = 1.0;
                    EnsureSounds();
                    PlayChamberSound(SndPumpBack, 0.80);
                }
                bHoldingRound = True;
                bChainReloading = !EffectiveSpeedLoader();
                bButtonReloading = False;
                if (Rig.bCfgLeftHanded) Rig.PulseRight(0.20, 14); else Rig.PulseLeft(0.20, 14);
            }
        }
        else if (CanAutoPickupChainRound(bChainReloading, bHoldingRound, LeftGrip,
            bCanLoadTubeNow,
            CountState(CH_Empty), ReserveRounds(), VSize(HandPos - ChestPos) / Units, ChainCooldown, Rig.GetSlotRadius(7)))
        {
            // Continuous hold-grip chain-loading: dipping still-gripping offhand back to chest pouch
            // automatically grabs the next single shell/bullet without needing to release & re-press Grip!
            bHoldingRound = True;
            bButtonReloading = False;
            if (Rig.bCfgLeftHanded) Rig.PulseRight(0.22, 14); else Rig.PulseLeft(0.22, 14);
        }

        if (bHoldingRound)
        {
            if (!LeftGrip || !bCanLoadTubeNow)
            {
                bHoldingRound = False;
                bChainReloading = False;
            }
            else
            {
                GetAxes(Rig.OffhandRotation(), HX, HY, HZ);
                InwardY = 1.0; if (Rig.bCfgLeftHanded) InwardY = -1.0;
                HeldShellPos = HandPos + HX * (0.095 * Units) + HY * (InwardY * 0.018 * Units);
                DistInsert = FMin(VSize(HandPos - BreechPos), VSize(HeldShellPos - BreechPos));
                InsertRad = 0.115 * Units;
                if (MechType == MECH_BreakAction) InsertRad = 0.165 * Units;
                else if (MechType == MECH_TubeShotgun) InsertRad = 0.125 * Units;
                if (DistInsert < InsertRad)
                {
                    if (EffectiveSpeedLoader())
                    {
                        if (InsertSpeedLoader() > 0)
                        {
                            bHoldingRound = False;
                            bChainReloading = False;
                        }
                    }
                    else if (InsertOneRound())
                    {
                        bHoldingRound = False;
                        ChainCooldown = 0.14;
                        if (MechType == MECH_TubeShotgun && bEmptyBreechOpen)
                        {
                            // 1st shell dropped directly into open right-side breech!
                            // Pause chain-loading & require pumping forward to chamber before loading bottom port!
                            bBreechShellWaitingClose = True;
                            bNeedsPump = True;
                            bPumpPulled = True;
                            PumpSlide01 = 1.0;
                            bChainReloading = False;
                        }
                        else
                        {
                            // Bottom loading port shell insertion: play animated shell-slide + lifter flap!
                            if (MechType == MECH_TubeShotgun)
                                BottomSlideAnim = BottomSlideDur;
                            // Keep bChainReloading True while Grip remains held so dipping back to the
                            // chest ammo pouch immediately picks up the next single round!
                            bChainReloading = (CountState(CH_Empty) > 0 && ReserveRounds() > 0);
                        }
                        if (Rig != None) Rig.ReloadCount++;
                    }
                }
            }
        }

        // 3a. Lever-Action (Winchester): grab lever loop under grip & swing down to chamber (tightened radius, never steals foregrip!)
        if (MechType == MECH_LeverAction && bNeedsPump && CountState(CH_Live) > 0 && !bHoldingRound && !Rig.bSupportHeld)
        {
            RelHand = (HandPos - GunPos) << CurAim;
            if (!bPumpPulled && LeftGrip && !bPumpPrevious && VSize(HandPos - (GunPos + AimDir * (0.05 * Units) - vect(0, 0, 1) * (0.04 * Units))) < 0.11 * Units)
            {
                bPumpPulled = True; PumpStartX = RelHand.Z;
                Rig.PulseLeft(0.16, 12);
            }
            if (bPumpPulled)
            {
                if (!LeftGrip) bPumpPulled = False;
                else if (PumpStartX - RelHand.Z > 0.055 * Units)
                    CompleteLeverCycle();
            }
        }

        // 3b. Aggressive Sticky Pump-Action & Semi-Auto Breech Closing:
        //  - Normal shot cycle (Live > 0): pull rearward >= 6.0cm (eject!) -> push forward >= 4.0cm (chamber!).
        //  - Empty shot (Live == 0): pull rearward >= 5.5cm locks breech OPEN (PumpSlide01 = 1.0) so you can
        //    release grip to drop Shell #1 into the open right-side breech!
        //  - Breech Shell Seated (bBreechShellWaitingClose): grip pump & slam FORWARD >= 4.0cm to chamber
        //    Shell #1 and unlock the animated bottom loading port for remaining shells!
        if (MechType == MECH_TubeShotgun && (bNeedsPump || bEmptyBreechOpen || bBreechShellWaitingClose) && !bHoldingRound)
        {
            RelHand = (HandPos - GunPos) << CurAim;
            PumpPerpM = Sqrt(RelHand.Y * RelHand.Y + RelHand.Z * RelHand.Z) / Units;
            if (IsPumpAction(Gun))
            {
                bOnPumpNow = ShouldKeepPumpLatched(bPumpLatched, Rig.bSupportHeld, Rig.OffhandGrip(), PumpPerpM, RelHand.X / Units);
                bPumpLatched = bOnPumpNow;
                if (bOnPumpNow)
                {
                    if (!bPumpAnchorValid)
                    {
                        bPumpAnchorValid = True;
                        PumpStartX = RelHand.X;
                        PumpRearX = RelHand.X;
                    }
                    if (!bPumpPulled)
                    {
                        if (RelHand.X > PumpStartX) PumpStartX = RelHand.X;
                        PumpSlide01 = FClamp(((PumpStartX - RelHand.X) / Units) / 0.072, 0.0, 1.0);
                        if ((PumpStartX - RelHand.X) >= 0.058 * Units)
                        {
                            bPumpPulled = True;
                            PumpRearX = RelHand.X;
                            PumpSlide01 = 1.0;
                            EnsureSounds();
                            PlayChamberSound(SndPumpBack, 0.86);
                            SpawnDumpedShellEffects(1);
                            Rig.PulseLeft(0.32, 18); Rig.PulseRight(0.24, 14);
                            if (CountState(CH_Live) == 0)
                            {
                                // Empty gun pumped rearward -> lock right-side breech OPEN!
                                bEmptyBreechOpen = True;
                            }
                        }
                    }
                    else
                    {
                        if (RelHand.X < PumpRearX) PumpRearX = RelHand.X;
                        if (bEmptyBreechOpen && !bBreechShellWaitingClose && CountState(CH_Live) == 0)
                        {
                            // Keep breech locked visibly open while waiting for the 1st shell in the right-side port!
                            PumpSlide01 = 1.0;
                        }
                        else
                        {
                            PumpSlide01 = FClamp(1.0 - ((RelHand.X - PumpRearX) / Units) / 0.055, 0.0, 1.0);
                            if ((RelHand.X - PumpRearX) >= 0.040 * Units)
                            {
                                bNeedsPump = False; bPumpPulled = False; bPumpAnchorValid = False;
                                bEmptyBreechOpen = False; bBreechShellWaitingClose = False;
                                PumpSlide01 = 0.0; PumpCount++;
                                EnsureSounds(); PlayChamberSound(SndPump, 0.90);
                                Rig.PulseLeft(0.44, 28); Rig.PulseRight(0.36, 24);
                            }
                        }
                    }
                }
                else
                {
                    bPumpAnchorValid = False;
                    if (bEmptyBreechOpen || bBreechShellWaitingClose)
                    {
                        // NEVER auto-close when empty breech is open waiting for Shell #1 or waiting for manual forward pump!
                        PumpSlide01 = 1.0;
                    }
                    else if (bPumpPulled && CountState(CH_Live) > 0)
                    {
                        // Releasing grip after full rearward pull on a non-empty shotgun springs forend forward & chambers!
                        bNeedsPump = False; bPumpPulled = False; PumpSlide01 = 0.0; PumpCount++;
                        EnsureSounds(); PlayChamberSound(SndPump, 0.88);
                        Rig.PulseLeft(0.40, 24); Rig.PulseRight(0.32, 20);
                    }
                    else
                    {
                        PumpSlide01 = FMax(0.0, PumpSlide01 - Delta * 10.0);
                    }
                }
            }
            else
            {
                // Semi-auto M4 Combat Shotgun (BenelliShotgun & GoldenBenelliShotgun variants):
                // Anchor interaction directly on the real right-side 'Bolt' bone (fallback: right side of receiver)
                // so slapping/tapping the bolt handle with Grip (or pressing B) reliably slams the bolt forward!
                if (bEmptyBreechOpen || bBreechShellWaitingClose)
                    PumpSlide01 = 1.0;
                if (bBreechShellWaitingClose || (bNeedsPump && CountState(CH_Live) > 0))
                {
                    PortPos = vect(0, 0, 0);
                    if (Rig.Visual != None && Rig.Visual.bGenActionFound)
                    {
                        PortPos = Rig.Visual.GetBoneCoords(Rig.Visual.GenActionBone).Origin;
                        if (VSize(PortPos) < 1.0) PortPos = Rig.Visual.GenActionRest();
                    }
                    if (VSize(PortPos) < 1.0)
                        PortPos = GunPos + ((vect(0.11, 0.025, 0.045) * Units) >> CurAim);
                    if (CanTriggerBenelliBoltReset(HandPos, PortPos, Units, LeftGrip, bPumpPrevious))
                    {
                        bNeedsPump = False; bPumpPulled = False; bEmptyBreechOpen = False; bBreechShellWaitingClose = False;
                        PumpSlide01 = 0.0; PumpCount++;
                        EnsureSounds(); PlayChamberSound(SndPump, 0.88);
                        Rig.PulseLeft(0.40, 28); Rig.PulseRight(0.32, 22);
                    }
                }
            }
        }
        else if (PumpSlide01 > 0.0 && !bEmptyBreechOpen && !bBreechShellWaitingClose)
        {
            bPumpLatched = False;
            PumpSlide01 = FMax(0.0, PumpSlide01 - Delta * 12.0);
        }
    }
    else
    {
        bHoldingRound = False; bChainReloading = False; bPumpLatched = False; bPumpAnchorValid = False;
        if (!bEmptyBreechOpen && !bBreechShellWaitingClose)
        {
            bPumpPulled = False;
            PumpSlide01 = FMax(0.0, PumpSlide01 - Delta * 12.0);
        }
    }
    bGripPrevious = LeftGrip;
    bPumpPrevious = LeftGrip;

    if (MechType == MECH_TubeShotgun && Rig.Visual != None)
    {
        if (Rig.Visual.bGenActionFound && Rig.Visual.bGenActionCalibrated)
        {
            if (PumpSlide01 > 0.01)
                Rig.Visual.SetBoneLocation(Rig.Visual.GenActionBone, Rig.Visual.GenModelToBoneOffset(vect(-1, 0, 0) * (PumpSlide01 * 0.095 * Rig.Visual.ModelUnitsPerMetre), True), 1.0);
            else
                Rig.Visual.SetBoneLocation(Rig.Visual.GenActionBone, vect(0, 0, 0), 1.0);
        }
        if (Rig.Visual.bGenSecActionFound && Rig.Visual.bGenSecActionCalibrated)
        {
            if (PumpSlide01 > 0.01)
                Rig.Visual.SetBoneLocation(Rig.Visual.GenSecActionBone, Rig.Visual.GenSecModelToBoneOffset(vect(-1, 0, 0) * (PumpSlide01 * 0.065 * Rig.Visual.ModelUnitsPerMetre)), 1.0);
            else
                Rig.Visual.SetBoneLocation(Rig.Visual.GenSecActionBone, vect(0, 0, 0), 1.0);
        }
    }

    UpdateHeldShellVisual(bHoldingRound && Rig.OffhandTracked(), HandPos, Rig.OffhandRotation(), Units);
    UpdateTubeReloadVisuals(Delta);
    ApplyVisualHinge(Delta);
}

function ClearPose()
{
    bHoldingRound = False; bChainReloading = False; bPumpPulled = False; bPumpLatched = False; bPumpAnchorValid = False; bHasPrevAim = False; bButtonReloading = False;
    PumpSlide01 = 0.0; BottomSlideAnim = 0.0;
    UpdateHeldShellVisual(False, vect(0,0,0), rot(0,0,0), 50.0);
    HideChamberShellProps();
    if (Rig != None && Rig.Visual != None)
    {
        if (HingeBone != '') Rig.Visual.SetBoneDirection(HingeBone, rot(0, 0, 0), , 0.0, 1);
        if (FeederBone != '') Rig.Visual.SetBoneDirection(FeederBone, rot(0, 0, 0), , 0.0, 1);
        if (MechType == MECH_TubeShotgun && Rig.Visual.bGenActionFound)
            Rig.Visual.SetBoneLocation(Rig.Visual.GenActionBone, vect(0, 0, 0), 1.0);
        if (MechType == MECH_TubeShotgun && Rig.Visual.bGenSecActionFound)
            Rig.Visual.SetBoneLocation(Rig.Visual.GenSecActionBone, vect(0, 0, 0), 1.0);
        if (BoomStick(Gun) != None)
        {
            Rig.Visual.SetBoneScale(4, 1.0, 'Shell_left');
            Rig.Visual.SetBoneScale(5, 1.0, 'Shell_right');
        }
        if (Winchester(Gun) != None)
            Rig.Visual.SetBoneLocation('Bolt', vect(0, 0, 0), 1.0);
        if (Magnum44Pistol(Gun) != None)
        {
            Rig.Visual.SetBoneLocation('Bullet_Ejector_Button', vect(0, 0, 0), 1.0);
            Rig.Visual.SetBoneScale(6, 1.0, 'bullet_Shell');
            Rig.Visual.SetBoneScale(7, 1.0, 'Bullet_Shell01');
            Rig.Visual.SetBoneScale(8, 1.0, 'Bullet_Shell02');
            Rig.Visual.SetBoneScale(9, 1.0, 'Bullet_Shell03');
            Rig.Visual.SetBoneScale(10, 1.0, 'Bullet_Shell04');
            Rig.Visual.SetBoneScale(11, 1.0, 'Bullet_Shell05');
        }
    }
}

function Destroyed()
{
    local int I;
    ClearPose();
    if (HeldShellProp != None) { HeldShellProp.Destroy(); HeldShellProp = None; }
    for (I = 0; I < 2; I++)
        if (ChamberShellProps[I] != None) { ChamberShellProps[I].Destroy(); ChamberShellProps[I] = None; }
    for (I = 0; I < 6; I++)
        if (RevShellProps[I] != None) { RevShellProps[I].Destroy(); RevShellProps[I] = None; }
    if (BreechShellProp != None) { BreechShellProp.Destroy(); BreechShellProp = None; }
    if (SlideShellProp != None) { SlideShellProp.Destroy(); SlideShellProp = None; }
    if (DumpShellEmitter != None) { DumpShellEmitter.Destroy(); DumpShellEmitter = None; }
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
}
