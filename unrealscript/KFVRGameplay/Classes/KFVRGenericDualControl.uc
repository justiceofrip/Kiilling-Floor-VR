// Universal VR dual-wield controller for ALL non-TrackedDualies Dualies weapons:
//   - DualDeagle / GoldenDualDeagle
//   - DualMK23Pistol
//   - Dual44Magnum (swing-out cylinder revolver)
//   - DualFlareRevolver (swing-out cylinder flare revolver)
//   - Stock Dualies in multiplayer co-op
// Provides independent Left & Right hand tracking, independent per-hand ammo counts
// drawing from the single shared KF1 ammo pool, independent trigger firing, and
// weapon-type-specific reload animations (magazines for pistols, cylinder for revolvers).
class KFVRGenericDualControl extends Info;

var KFVRWeaponRig Rig;
var Dualies Gun;
var KFVRWeaponVisual LeftVisual;
var KFVRDualFeedState Feed;
var bool bLeftVisualFailed, bLeftArmed, bRightArmed, bLeftHipLatched, bRightHipLatched;
var float LeftHipDwell, RightHipDwell;
var bool bLeftDwellTicked, bRightDwellTicked;
var float NextLeftFireTime, NextRightFireTime;
var float LeftPitchDeg, LeftKickM, LeftYawDeg;
var vector LeftMuzzle, RightMuzzle;
var rotator LeftAim, RightAim;

// Independent per-hand reload timers (Classic Auto mode & Dual Revolvers)
var bool bLeftReloading, bRightReloading, bLeftFromEmpty, bRightFromEmpty;
var float LeftReloadElapsed, RightReloadElapsed, LeftReloadDur, RightReloadDur;
var int LeftReloadStage, RightReloadStage;

// 3-step physical manual dual pistol reload state (0=Ready, 1=MagOut, 2=NeedsRack)
var int LeftManualStep, RightManualStep;
var float LeftStepTimer, RightStepTimer, LeftSlideSnap, RightSlideSnap, ManualStepIdleSec;
var bool bLeftClearedPouch, bRightClearedPouch;

var bool bHasPrevDualDelta;
var vector PrevDualDelta;
var float DualClackTravel, DualClackCooldown;

// Cached authentic KF1 reload foley sounds
var Sound SndPistolOut, SndPistolIn, SndPistolSlide;
var Sound SndRevOpen, SndRevInsert, SndRevClose;
var Sound SndDryClick;

// Pure testable ammo-pool refill math: refills ONLY the specified hand from the shared total pool.
static function int ComputeHandRefill(int CurHandLoaded, int HandCap, int OtherHandLoaded, int TotalPool)
{
    local int Reserve, Need;
    HandCap = Max(0, HandCap);
    CurHandLoaded = Clamp(CurHandLoaded, 0, HandCap);
    OtherHandLoaded = Max(0, OtherHandLoaded);
    Reserve = Max(0, TotalPool - (CurHandLoaded + OtherHandLoaded));
    Need = Max(0, HandCap - CurHandLoaded);
    return Min(Need, Reserve);
}

// Pure testable simultaneous dual slide-rack refill: fills both racked hands up to capacity,
// splitting remaining reserve fairly when reserve is smaller than the combined need.
static function ComputeDualRackRefill(int CurR, int CapR, int CurL, int CapL, int TotalPool,
    bool bRackR, bool bRackL, out int OutAddR, out int OutAddL)
{
    local int Reserve, NeedR, NeedL, Half, Extra;
    OutAddR = 0;
    OutAddL = 0;
    CapR = Max(0, CapR);
    CapL = Max(0, CapL);
    CurR = Clamp(CurR, 0, CapR);
    CurL = Clamp(CurL, 0, CapL);
    Reserve = Max(0, TotalPool - (CurR + CurL));
    if (Reserve <= 0) return;

    if (bRackR && !bRackL)
    {
        OutAddR = Min(Max(0, CapR - CurR), Reserve);
        return;
    }
    if (bRackL && !bRackR)
    {
        OutAddL = Min(Max(0, CapL - CurL), Reserve);
        return;
    }
    if (!bRackR && !bRackL) return;

    NeedR = Max(0, CapR - CurR);
    NeedL = Max(0, CapL - CurL);
    if (Reserve >= NeedR + NeedL)
    {
        OutAddR = NeedR;
        OutAddL = NeedL;
        return;
    }
    Half = (Reserve + 1) / 2;
    OutAddR = Min(NeedR, Half);
    OutAddL = Min(NeedL, Reserve - OutAddR);
    Extra = Reserve - (OutAddR + OutAddL);
    if (Extra > 0 && OutAddR < NeedR)
        OutAddR += Min(NeedR - OutAddR, Extra);
    Extra = Reserve - (OutAddR + OutAddL);
    if (Extra > 0 && OutAddL < NeedL)
        OutAddL += Min(NeedL - OutAddL, Extra);
}

// Generous pouch zone (chest ammo rig OR either hip holster) for inserting fresh mags into ejected dual pistols!
static function bool IsInDualPouchZone(vector HandPos, vector ChestPos, vector HipR, vector HipL, float Units,
    optional float ChestRadM, optional float HipRRadM, optional float HipLRadM)
{
    if (Units < 1.0) return False;
    if (ChestRadM <= 0.0) ChestRadM = 0.24;
    if (HipRRadM <= 0.0) HipRRadM = 0.24;
    if (HipLRadM <= 0.0) HipLRadM = 0.24;
    return VSize(HandPos - ChestPos) <= ChestRadM * Units
        || VSize(HandPos - HipR) <= HipRRadM * Units
        || VSize(HandPos - HipL) <= HipLRadM * Units;
}

// Dual pistol slide-rack ONLY arms after at least one mag-inserted (Step 2) pistol
// has cleared the chest/hip pouch zone (prevents withdrawing hands from the pouch from
// falsely completing Step 3!).
static function bool CanDualSlideRackNow(
    int RightStep, int LeftStep,
    bool bRightCleared, bool bLeftCleared,
    float RightTimer, float LeftTimer,
    bool bRightInPouch, bool bLeftInPouch)
{
    local bool bReadyR, bReadyL;
    bReadyR = (RightStep == 2 && bRightCleared && RightTimer >= 0.22 && !bRightInPouch);
    bReadyL = (LeftStep == 2 && bLeftCleared && LeftTimer >= 0.22 && !bLeftInPouch);
    return bReadyR || bReadyL;
}

// Measures incremental slide-against-each-other travel (metres) along EITHER pistol's slide axis,
// so parallel, crossed, or opposite-angled dual pistol slide-racking all register crisply!
static function float MeasureDualClackTravel(vector PrevDelta, vector CurDelta, vector RightFwd, vector LeftFwd, float Units)
{
    local float DistNow, DistPrev, MoveR, MoveL;
    local vector Move;
    if (Units < 1.0) return 0.0;
    DistNow = VSize(CurDelta) / Units;
    DistPrev = VSize(PrevDelta) / Units;
    if (DistNow > 0.17 || DistPrev > 0.19) return 0.0;
    Move = CurDelta - PrevDelta;
    MoveR = 0.0;
    MoveL = 0.0;
    if (VSize(RightFwd) >= 0.1) MoveR = Abs((Move dot Normal(RightFwd)) / Units);
    if (VSize(LeftFwd) >= 0.1) MoveL = Abs((Move dot Normal(LeftFwd)) / Units);
    return FMax(MoveR, MoveL);
}

// Pure testable dwell helper: requires holding a dual gun deliberately in the
// hip/pouch reload zone for RequiredSec (default 0.45s) to prevent accidental triggers!
static function float AdvanceReloadDwell(float CurDwell, bool bInZone, float Dt)
{
    if (!bInZone || Dt <= 0.0) return 0.0;
    return CurDwell + FClamp(Dt, 0.0, 0.1);
}

static function float ReloadDurationFor(Dualies W)
{
    local float Base;
    if (W == None) return 1.15;
    if (class'KFVRWeaponVisual'.static.IsDualRevolver(W)) Base = 1.48;
    else if (W.IsA('DualDeagle')) Base = 1.25;
    else Base = 1.12;
    return FClamp(Base, 0.75, 2.20);
}

function EnsureSounds()
{
    if (SndPistolOut == None)
        SndPistolOut = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ClipRelease", class'Sound', True));
    if (SndPistolIn == None)
        SndPistolIn = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ClipInsert", class'Sound', True));
    if (SndPistolSlide == None)
        SndPistolSlide = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ChamberForward", class'Sound', True));
    if (SndRevOpen == None)
        SndRevOpen = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Open", class'Sound', True));
    if (SndRevInsert == None)
        SndRevInsert = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Insert", class'Sound', True));
    if (SndRevClose == None)
        SndRevClose = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Close", class'Sound', True));
    if (SndDryClick == None)
        SndDryClick = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
}

function PlayHandSound(Sound S, optional float Vol)
{
    if (S == None || Rig == None) return;
    if (Vol <= 0.0) Vol = 0.85;
    Rig.PlayReloadAudio(S, Vol);
}

function int LeftLoaded()
{
    if (Feed == None) return 0;
    return Feed.LeftLoaded;
}

function int RightLoaded()
{
    if (Feed == None) return 0;
    return Feed.RightLoaded;
}

function int ReserveAmmo()
{
    if (Gun == None || Feed == None) return 0;
    return Max(0, Gun.AmmoAmount(0) - Feed.Total());
}

function BindTo(KFVRWeaponRig R, Dualies W)
{
    if (Gun == W && Rig == R && Feed != None) return;
    ClearCurrent();
    Rig = R;
    Gun = W;
    if (Gun == None) return;
    Feed = new(None) class'KFVRDualFeedState';
    Feed.Initialize(Max(2, Gun.MagCapacity), Clamp(Gun.MagAmmoRemaining, 0, Max(2, Gun.MagCapacity)));
    bLeftVisualFailed = False;
    bLeftArmed = False; bRightArmed = False;
    bLeftHipLatched = False; bRightHipLatched = False;
    LeftHipDwell = 0.0; RightHipDwell = 0.0;
    bLeftDwellTicked = False; bRightDwellTicked = False;
    bLeftReloading = False; bRightReloading = False;
    LeftManualStep = 0; RightManualStep = 0;
    LeftStepTimer = 0.0; RightStepTimer = 0.0;
    LeftSlideSnap = 0.0; RightSlideSnap = 0.0;
    ManualStepIdleSec = 0.0;
    bLeftClearedPouch = False; bRightClearedPouch = False;
    bHasPrevDualDelta = False; DualClackTravel = 0.0; DualClackCooldown = 0.0;
    LeftPitchDeg = 0.0; LeftKickM = 0.0; LeftYawDeg = 0.0;
    NextLeftFireTime = 0.0; NextRightFireTime = 0.0;
    EnsureSounds();
}

function ClearCurrent()
{
    if (Rig != None && Rig.Visual != None) Rig.Visual.ClearDualReloadAnim();
    if (LeftVisual != None)
    {
        LeftVisual.ClearDualReloadAnim();
        LeftVisual.Destroy();
        LeftVisual = None;
    }
    bLeftReloading = False; bRightReloading = False;
    LeftManualStep = 0; RightManualStep = 0;
    LeftStepTimer = 0.0; RightStepTimer = 0.0;
    LeftSlideSnap = 0.0; RightSlideSnap = 0.0;
    ManualStepIdleSec = 0.0;
    bLeftClearedPouch = False; bRightClearedPouch = False;
    bLeftArmed = False; bRightArmed = False;
    bLeftHipLatched = False; bRightHipLatched = False;
    LeftHipDwell = 0.0; RightHipDwell = 0.0;
    bLeftDwellTicked = False; bRightDwellTicked = False;
    LeftPitchDeg = 0.0; LeftKickM = 0.0; LeftYawDeg = 0.0;
    Gun = None;
    Feed = None;
}

function HideVisual()
{
    if (LeftVisual != None) LeftVisual.bHidden = True;
    bLeftArmed = False; bRightArmed = False;
}

function AddOffhandKick(float Scale)
{
    LeftPitchDeg = FMin(LeftPitchDeg + 7.5 * Scale, 24.0);
    LeftKickM = FMin(LeftKickM + 0.026 * Scale, 0.085);
    LeftYawDeg = FClamp(LeftYawDeg + (FRand() - 0.5) * 2.2 * Scale, -5.0, 5.0);
}

function StartHandReload(int Hand)
{
    local float Dur, PerkMod;
    local KFPlayerReplicationInfo KFPRI;
    if (Gun == None || Feed == None || Rig == None) return;
    if (ReserveAmmo() <= 0) return;

    if (Hand == 1)
    {
        if (bLeftReloading || Feed.LeftLoaded >= Feed.LeftCapacity) return;
    }
    else
    {
        if (bRightReloading || Feed.RightLoaded >= Feed.RightCapacity) return;
    }

    EnsureSounds();
    Dur = ReloadDurationFor(Gun);
    if (Rig.PC != None)
    {
        KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
        if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        {
            PerkMod = KFPRI.ClientVeteranSkill.static.GetReloadSpeedModifier(KFPRI, Gun);
            if (PerkMod > 0.2) Dur = FClamp(Dur / PerkMod, 0.55, 2.20);
        }
    }

    if (Hand == 1)
    {
        bLeftReloading = True;
        bLeftFromEmpty = (Feed.LeftLoaded <= 0);
        LeftReloadElapsed = 0.0;
        LeftReloadDur = Dur;
        LeftReloadStage = 0;
        Rig.PulseLeft(0.32, 22);
    }
    else
    {
        bRightReloading = True;
        bRightFromEmpty = (Feed.RightLoaded <= 0);
        RightReloadElapsed = 0.0;
        RightReloadDur = Dur;
        RightReloadStage = 0;
        Rig.PulseRight(0.32, 22);
    }

    if (class'KFVRWeaponVisual'.static.IsDualRevolver(Gun))
        PlayHandSound(SndRevOpen, 0.78);
    else
        PlayHandSound(SndPistolOut, 0.75);
}

function bool IsManualDualMode()
{
    return Gun != None && !class'KFVRWeaponVisual'.static.IsDualRevolver(Gun)
        && Rig != None && !Rig.UseClassicDualAutoReload();
}

function PressMagEject()
{
    local int Reserve;
    local bool bEjected;
    if (Gun == None || Feed == None || Rig == None) return;
    if (!IsManualDualMode())
    {
        StartBothNeededReloads();
        return;
    }
    EnsureSounds();
    Reserve = ReserveAmmo();
    bEjected = False;
    if (RightManualStep == 0 && Feed.RightLoaded < Feed.RightCapacity && Reserve > 0)
    {
        RightManualStep = 1;
        RightStepTimer = 0.0;
        RightSlideSnap = 0.0;
        bRightClearedPouch = False;
        bEjected = True;
        Rig.PulseRight(0.34, 22);
        if (Rig.Visual != None)
            class'KFVRDroppedMag'.static.SpawnForVisual(self, Rig.Visual, Rig.Visual.GenMagRest(), Rig.Visual.Rotation, -vect(0, 0, 0.9) * Rig.Tracking.UnitsPerMetre, Rig.Tracking.UnitsPerMetre, False, False);
    }
    if (LeftManualStep == 0 && Feed.LeftLoaded < Feed.LeftCapacity && Reserve > 0)
    {
        LeftManualStep = 1;
        LeftStepTimer = 0.0;
        LeftSlideSnap = 0.0;
        bLeftClearedPouch = False;
        bEjected = True;
        Rig.PulseLeft(0.34, 22);
        if (LeftVisual != None)
            class'KFVRDroppedMag'.static.SpawnForVisual(self, LeftVisual, LeftVisual.GenMagRest(), LeftVisual.Rotation, -vect(0, 0, 0.9) * Rig.Tracking.UnitsPerMetre, Rig.Tracking.UnitsPerMetre, False, False);
    }
    if (bEjected)
    {
        ManualStepIdleSec = 0.0;
        PlayHandSound(SndPistolOut, 0.80);
    }
    else if (RightManualStep > 0 || LeftManualStep > 0)
    {
        // Re-surface the KF1 hint tooltip immediately if the player presses eject again mid-reload.
        ManualStepIdleSec = FMax(ManualStepIdleSec, 2.0);
    }
}

function CompleteManualRack(bool bRackR, bool bRackL)
{
    local int AddR, AddL;
    if (Gun == None || Feed == None || Rig == None) return;
    if (!bRackR && !bRackL) return;
    EnsureSounds();
    ComputeDualRackRefill(Feed.RightLoaded, Feed.RightCapacity, Feed.LeftLoaded, Feed.LeftCapacity,
        Gun.AmmoAmount(0), bRackR, bRackL, AddR, AddL);
    if (bRackR)
    {
        Feed.RightLoaded += AddR;
        RightManualStep = 0;
        RightStepTimer = 0.0;
        RightSlideSnap = 1.0;
        bRightClearedPouch = False;
        Rig.PulseRight(0.46, 28);
    }
    if (bRackL)
    {
        Feed.LeftLoaded += AddL;
        LeftManualStep = 0;
        LeftStepTimer = 0.0;
        LeftSlideSnap = 1.0;
        bLeftClearedPouch = False;
        Rig.PulseLeft(0.46, 28);
    }
    Gun.MagAmmoRemaining = Feed.Total();
    Gun.bIsReloading = False;
    if (Level.NetMode == NM_Client && Rig != None && Rig.BodyReplica != None)
        Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, Gun.MagAmmoRemaining, 2);
    ManualStepIdleSec = 0.0;
    PlayHandSound(SndPistolSlide, 0.90);
    Rig.ReloadCount++;
    Rig.DualManualCompletions++;
}

function StartBothNeededReloads()
{
    if (Gun == None || Feed == None) return;
    if (Feed.RightLoaded < Feed.RightCapacity) StartHandReload(0);
    if (Feed.LeftLoaded < Feed.LeftCapacity) StartHandReload(1);
}

function UpdateHandReload(int Hand, float RealDelta)
{
    local float Phase;
    local bool bRev, bReloading, bEmpty;
    local int Stage, Add;
    local KFVRWeaponVisual Vis;

    if (Hand == 1)
    {
        bReloading = bLeftReloading; bEmpty = bLeftFromEmpty;
        Vis = LeftVisual;
    }
    else
    {
        bReloading = bRightReloading; bEmpty = bRightFromEmpty;
        if (Rig != None) Vis = Rig.Visual;
    }

    if (!bReloading)
    {
        if (Vis != None && Vis.bDualAnimActive) Vis.ClearDualReloadAnim();
        return;
    }

    bRev = class'KFVRWeaponVisual'.static.IsDualRevolver(Gun);
    if (Hand == 1)
    {
        LeftReloadElapsed += RealDelta;
        Phase = FClamp(LeftReloadElapsed / FMax(0.25, LeftReloadDur), 0.0, 1.0);
        Stage = LeftReloadStage;
    }
    else
    {
        RightReloadElapsed += RealDelta;
        Phase = FClamp(RightReloadElapsed / FMax(0.25, RightReloadDur), 0.0, 1.0);
        Stage = RightReloadStage;
    }

    if (Vis != None) { Vis.ApplyDualReloadAnim(Phase, bEmpty); Vis.BoneRefresh(); }

    if (bRev)
    {
        if (Stage < 1 && Phase >= 0.34)
        {
            Stage = 1;
            PlayHandSound(SndRevInsert, 0.72);
            if (Hand == 1) Rig.PulseLeft(0.22, 16); else Rig.PulseRight(0.22, 16);
        }
        else if (Stage < 2 && Phase >= 0.58)
        {
            Stage = 2;
            PlayHandSound(SndRevInsert, 0.76);
            if (Hand == 1) Rig.PulseLeft(0.24, 16); else Rig.PulseRight(0.24, 16);
        }
        else if (Stage < 3 && Phase >= 0.84)
        {
            Stage = 3;
            PlayHandSound(SndRevClose, 0.85);
            if (Hand == 1) Rig.PulseLeft(0.45, 30); else Rig.PulseRight(0.45, 30);
        }
    }
    else
    {
        if (Stage < 1 && Phase >= 0.72)
        {
            Stage = 1;
            PlayHandSound(SndPistolIn, 0.80);
            if (Hand == 1) Rig.PulseLeft(0.36, 22); else Rig.PulseRight(0.36, 22);
        }
        else if (Stage < 2 && Phase >= 0.88)
        {
            Stage = 2;
            PlayHandSound(SndPistolSlide, 0.82);
            if (Hand == 1) Rig.PulseLeft(0.42, 26); else Rig.PulseRight(0.42, 26);
        }
    }

    if (Hand == 1) LeftReloadStage = Stage;
    else RightReloadStage = Stage;

    if (Phase >= 1.0)
    {
        if (Vis != None) { Vis.ClearDualReloadAnim(); Vis.BoneRefresh(); }
        if (Hand == 1)
        {
            bLeftReloading = False;
            Add = ComputeHandRefill(Feed.LeftLoaded, Feed.LeftCapacity, Feed.RightLoaded, Gun.AmmoAmount(0));
            Feed.LeftLoaded += Add;
        }
        else
        {
            bRightReloading = False;
            Add = ComputeHandRefill(Feed.RightLoaded, Feed.RightCapacity, Feed.LeftLoaded, Gun.AmmoAmount(0));
            Feed.RightLoaded += Add;
        }
        Gun.MagAmmoRemaining = Feed.Total();
        Gun.bIsReloading = False;
        if (Level.NetMode == NM_Client && Rig != None && Rig.BodyReplica != None)
            Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, Gun.MagAmmoRemaining, 2);
        if (Rig != None) Rig.ReloadCount++;
    }
}

function bool FireSide(int Side)
{
    local WeaponFire FM;
    local KFPlayerReplicationInfo KFPRI;
    local vector SavedMuzzle, ShotMuzzle;
    local rotator SavedAim, ShotAim, RemoteAim;
    local float Cooldown, FireSpd, Scale, HapticAmp, RemoteEyeZ;
    local int BeforeTotal, HapticMs;

    if (Rig == None || Gun == None || Feed == None || Rig.PC == None || Rig.PC.Pawn == None) return False;
    if (Side == 1)
    {
        if (bLeftReloading) return False;
        if (LeftManualStep != 0)
        {
            ManualStepIdleSec = FMax(ManualStepIdleSec, 2.0);
            PlayHandSound(SndDryClick, 0.55);
            Rig.PulseLeft(0.14, 12);
            return False;
        }
        if (Feed.LeftLoaded <= 0)
        {
            PlayHandSound(SndDryClick, 0.55);
            Rig.PulseLeft(0.14, 12);
            return False;
        }
        if (Level.TimeSeconds < NextLeftFireTime) return False;
        ShotMuzzle = LeftMuzzle;
        ShotAim = LeftAim;
    }
    else
    {
        if (bRightReloading) return False;
        if (RightManualStep != 0)
        {
            ManualStepIdleSec = FMax(ManualStepIdleSec, 2.0);
            PlayHandSound(SndDryClick, 0.55);
            Rig.PulseRight(0.14, 12);
            return False;
        }
        if (Feed.RightLoaded <= 0)
        {
            PlayHandSound(SndDryClick, 0.55);
            Rig.PulseRight(0.14, 12);
            return False;
        }
        if (Level.TimeSeconds < NextRightFireTime) return False;
        ShotMuzzle = RightMuzzle;
        ShotAim = RightAim;
    }

    FM = Gun.GetFireMode(0);
    if (FM == None) return False;

    // Ensure stock weapon state permits firing from this independent hand
    Gun.bIsReloading = False;
    Gun.ClientState = WS_ReadyToFire;
    Gun.MagAmmoRemaining = Max(1, Feed.Total());

    SavedMuzzle = Rig.MuzzleLocation;
    SavedAim = Rig.AimRotation;
    Rig.MuzzleLocation = ShotMuzzle;
    Rig.AimRotation = ShotAim;
    Rig.bGenericAimActive = True;

    BeforeTotal = Gun.AmmoAmount(0);
    if (Level.NetMode == NM_Client)
    {
        if (Rig.BodyReplica != None)
        {
            Rig.ComputeRemoteServerAim(ShotMuzzle, ShotAim, RemoteAim, RemoteEyeZ);
            Rig.BodyReplica.ServerVRDualFire(Gun, Side, RemoteAim, RemoteEyeZ);
        }
        else
        {
            Gun.StartFire(0);
            Gun.StopFire(0);
        }
    }
    else
    {
        FM.ModeDoFire();
        // Reset stock shared NextFireTime so the OTHER hand can fire freely without blocking!
        FM.NextFireTime = Level.TimeSeconds;
    }

    Rig.MuzzleLocation = SavedMuzzle;
    Rig.AimRotation = SavedAim;

    // Reconcile per-hand ammo ledger cleanly with stock shared pool
    if (Level.NetMode != NM_Client && Gun.AmmoAmount(0) >= BeforeTotal && BeforeTotal > 0)
        Gun.ConsumeAmmo(0, 1);
    Feed.Consume(Side);
    Gun.MagAmmoRemaining = Feed.Total();

    FireSpd = 1.0;
    if (Rig.PC != None)
    {
        KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
        if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
            FireSpd = KFPRI.ClientVeteranSkill.static.GetFireSpeedMod(KFPRI, Gun);
    }
    if (FireSpd < 0.25) FireSpd = 1.0;
    // DualiesFire.FireRate is halved for alternating single-trigger; scale to realistic per-hand semi-auto speed.
    Cooldown = FClamp((FM.FireRate * 1.75) / FireSpd, 0.14, 0.55);
    if (Side == 1) NextLeftFireTime = Level.TimeSeconds + Cooldown;
    else NextRightFireTime = Level.TimeSeconds + Cooldown;

    Rig.TraceCount++;
    Rig.LastTraceStart = ShotMuzzle;
    Rig.LastTraceDirection = vector(ShotAim);
    Rig.RecordShot(Gun, Side, ShotMuzzle, ShotAim, ShotAim, FM.Spread, 0.0);
    Rig.NotifyShotFired(Gun, ShotMuzzle, ShotAim, 0.0, Side == 1);

    Scale = class'KFVRWeaponEffects'.static.RecoilScaleFor(Gun);
    HapticAmp = FClamp(0.46 * Scale, 0.42, 0.92);
    HapticMs = Clamp(int(36.0 * Scale), 28, 64);
    if (Side == 1) Rig.PulseLeft(HapticAmp, HapticMs);
    else Rig.PulseRight(HapticAmp, HapticMs);
    return True;
}

function Update(KFVRWeaponRig R, Dualies W, float RealDelta)
{
    local vector LPos, HipR, HipL, ChestPos, DirR, DirL, CurDelta, RightFwd, LeftFwd;
    local rotator LR;
    local coords Mz;
    local float Units, Decay, DistR, DistL, ClackStep, AnimR, AnimL;
    local bool bLeftTracked, bRightTracked, bRevGun, bManualMode, bInPouchR, bInPouchL;

    if (R == None || W == None || R.bHolstered || !R.bTracking)
    {
        HideVisual();
        return;
    }

    BindTo(R, W);
    if (Feed == None) return;

    // Keep Feed reconciled if player bought ammo at Trader or picked up ammo box
    if (!bLeftReloading && !bRightReloading && LeftManualStep == 0 && RightManualStep == 0)
    {
        if (Gun.MagCapacity > 0 && (Feed.LeftCapacity + Feed.RightCapacity) != Gun.MagCapacity)
            Feed.Initialize(Gun.MagCapacity, Clamp(Gun.MagAmmoRemaining, 0, Gun.MagCapacity));
        if (Feed.Total() > Gun.AmmoAmount(0))
            Feed.Reconcile(Gun.AmmoAmount(0));
        Gun.MagAmmoRemaining = Feed.Total();
    }

    Units = Rig.Tracking.UnitsPerMetre;
    bLeftTracked = (Rig.Tracking.Flags & 1) != 0;
    bRightTracked = (Rig.Tracking.Flags & 2) != 0;

    // Spawn independent Left-hand weapon visual (hides right gun root, shows left gun root)
    if (LeftVisual == None && !bLeftVisualFailed)
    {
        LeftVisual = Spawn(class'KFVRWeaponVisual', self);
        if (LeftVisual != None)
        {
            LeftVisual.bOffhandGun = True;
            if (!LeftVisual.Initialize(Gun))
            {
                LeftVisual.Destroy();
                LeftVisual = None;
                bLeftVisualFailed = True;
            }
        }
    }

    // Pose independent Left gun on left controller with its own recoil & blowback!
    if (LeftVisual != None)
    {
        LR = Rig.Tracking.LeftRotation;
        if (LeftPitchDeg > 0.01 || LeftKickM > 0.0005)
        {
            LR.Pitch += int(LeftPitchDeg * 182.044);
            LR.Yaw += int(LeftYawDeg * 182.044);
            LPos = Rig.Tracking.LeftPosition - vector(LR) * (LeftKickM * Units);
        }
        else
        {
            LPos = Rig.Tracking.LeftPosition;
        }
        LeftVisual.PoseAt(LPos, LR, Units);
        LeftVisual.UpdateFireBlowback(RealDelta, bLeftReloading);
        LeftVisual.bHidden = !bLeftTracked || Rig.bHolstered;
        LeftVisual.BoneRefresh();
        Mz = LeftVisual.GetBoneCoords(LeftVisual.TipBone);
        if (VSize(Mz.Origin - LPos) < 1.2 * Units && VSize(Mz.Origin) > 1.0)
            LeftMuzzle = Mz.Origin;
        else
            LeftMuzzle = LeftVisual.Location + ((LeftVisual.TipLocal * LeftVisual.DrawScale) >> LR);
        LeftAim = LR;
    }

    RightMuzzle = Rig.MuzzleLocation;
    RightAim = Rig.AimRotation;

    // Smooth independent left recoil recovery
    Decay = FClamp(RealDelta * 9.5, 0.0, 0.85);
    LeftPitchDeg = FMax(0.0, LeftPitchDeg * (1.0 - Decay) - RealDelta * 14.0);
    LeftKickM = FMax(0.0, LeftKickM * (1.0 - Decay) - RealDelta * 0.05);
    LeftYawDeg *= (1.0 - Decay);
    if (Abs(LeftYawDeg) < 0.05) LeftYawDeg = 0.0;

    HipR = Rig.DockPosition(0);
    HipL = Rig.DockPosition(1);
    ChestPos = Rig.ChestAmmoPosition();
    bRevGun = class'KFVRWeaponVisual'.static.IsDualRevolver(Gun);
    bManualMode = IsManualDualMode();
    if (DualClackCooldown > 0.0) DualClackCooldown = FMax(0.0, DualClackCooldown - RealDelta);

    if (bManualMode)
    {
        // Cancel any lingering classic timed reload if the player switched into manual mode
        bLeftReloading = False;
        bRightReloading = False;
        RightStepTimer += RealDelta;
        LeftStepTimer += RealDelta;
        RightSlideSnap = FMax(0.0, RightSlideSnap - RealDelta * 8.5);
        LeftSlideSnap = FMax(0.0, LeftSlideSnap - RealDelta * 8.5);
        if (RightManualStep > 0 || LeftManualStep > 0) ManualStepIdleSec += RealDelta;
        else ManualStepIdleSec = 0.0;

        // Step 2: Bring ejected pistol(s) down to chest or hip pouch to seat fresh magazines!
        bInPouchR = bRightTracked && IsInDualPouchZone(Rig.Tracking.RightPosition, ChestPos, HipR, HipL, Units, Rig.GetSlotRadius(7), Rig.GetSlotRadius(0), Rig.GetSlotRadius(1));
        bInPouchL = bLeftTracked && IsInDualPouchZone(Rig.Tracking.LeftPosition, ChestPos, HipR, HipL, Units, Rig.GetSlotRadius(7), Rig.GetSlotRadius(0), Rig.GetSlotRadius(1));

        if (RightManualStep == 1 && RightStepTimer >= 0.20 && bInPouchR)
        {
            RightManualStep = 2;
            RightStepTimer = 0.0;
            ManualStepIdleSec = 0.0;
            bRightClearedPouch = False;
            PlayHandSound(SndPistolIn, 0.84);
            Rig.PulseRight(0.38, 24);
        }
        if (LeftManualStep == 1 && LeftStepTimer >= 0.20 && bInPouchL)
        {
            LeftManualStep = 2;
            LeftStepTimer = 0.0;
            ManualStepIdleSec = 0.0;
            bLeftClearedPouch = False;
            PlayHandSound(SndPistolIn, 0.84);
            Rig.PulseLeft(0.38, 24);
        }

        // Wait until the freshly-inserted pistol has cleanly exited the pouch zone before arming Step 3!
        if (RightManualStep == 2 && !bInPouchR && RightStepTimer >= 0.14) bRightClearedPouch = True;
        if (LeftManualStep == 2 && !bInPouchL && LeftStepTimer >= 0.14) bLeftClearedPouch = True;

        // Step 3: Action-hero dual slide-rack — raise pistols clear of pouch, bring them together,
        // and slide them along each other (>= 6.5 cm) to slam the slides shut and finish the reload!
        if (CanDualSlideRackNow(RightManualStep, LeftManualStep, bRightClearedPouch, bLeftClearedPouch,
                RightStepTimer, LeftStepTimer, bInPouchR, bInPouchL)
            && bLeftTracked && bRightTracked && DualClackCooldown <= 0.0)
        {
            CurDelta = Rig.Tracking.LeftPosition - Rig.Tracking.RightPosition;
            if (bHasPrevDualDelta)
            {
                RightFwd = vector(Rig.Tracking.RightRotation);
                LeftFwd = vector(Rig.Tracking.LeftRotation);
                ClackStep = MeasureDualClackTravel(PrevDualDelta, CurDelta, RightFwd, LeftFwd, Units);
                if (ClackStep > 0.002) DualClackTravel += ClackStep;
                else DualClackTravel = FMax(0.0, DualClackTravel - RealDelta * 0.22);

                if (DualClackTravel >= 0.065)
                {
                    DualClackTravel = 0.0;
                    DualClackCooldown = 0.35;
                    CompleteManualRack(RightManualStep == 2 && bRightClearedPouch,
                        LeftManualStep == 2 && bLeftClearedPouch);
                }
            }
            PrevDualDelta = CurDelta;
            bHasPrevDualDelta = True;
        }
        else
        {
            bHasPrevDualDelta = False;
            DualClackTravel = 0.0;
        }

        // Pose physical magazine & slide bones cleanly on both visuals!
        AnimR = 0.0;
        if (RightManualStep == 1) AnimR = FClamp(RightStepTimer / 0.20, 0.0, 1.0);
        else if (RightManualStep == 2) AnimR = FClamp(RightStepTimer / 0.16, 0.0, 1.0);
        if (Rig.Visual != None)
        {
            Rig.Visual.ApplyDualManualPose(RightManualStep, AnimR, Feed.RightLoaded <= 0, RightSlideSnap);
            Rig.Visual.BoneRefresh();
        }
        AnimL = 0.0;
        if (LeftManualStep == 1) AnimL = FClamp(LeftStepTimer / 0.20, 0.0, 1.0);
        else if (LeftManualStep == 2) AnimL = FClamp(LeftStepTimer / 0.16, 0.0, 1.0);
        if (LeftVisual != None)
        {
            LeftVisual.ApplyDualManualPose(LeftManualStep, AnimL, Feed.LeftLoaded <= 0, LeftSlideSnap);
            LeftVisual.BoneRefresh();
        }
    }
    else
    {
        LeftManualStep = 0; RightManualStep = 0;
        LeftSlideSnap = 0.0; RightSlideSnap = 0.0;
        ManualStepIdleSec = 0.0;

        // Classic Auto mode & Dual Revolvers: deliberate per-hand hip-dip or chest-pouch hold reload
        if (bRightTracked && !bRightReloading && Feed.RightLoaded < Feed.RightCapacity && ReserveAmmo() > 0)
        {
            DirR = vector(Rig.Tracking.RightRotation);
            DistR = VSize(Rig.Tracking.RightPosition - HipR);
            if ((DistR < 0.18 * Units && DirR.Z < -0.68)
                || (VSize(Rig.Tracking.RightPosition - ChestPos) < 0.15 * Units && Rig.Tracking.RightGrip > 0.70))
            {
                if (!bRightHipLatched)
                {
                    RightHipDwell = AdvanceReloadDwell(RightHipDwell, True, RealDelta);
                    if (RightHipDwell >= 0.15 && !bRightDwellTicked) { bRightDwellTicked = True; Rig.PulseRight(0.14, 10); }
                    if (RightHipDwell >= 0.45) { bRightHipLatched = True; RightHipDwell = 0.0; bRightDwellTicked = False; StartHandReload(0); }
                }
            }
            else
            {
                RightHipDwell = 0.0; bRightDwellTicked = False;
                if (DistR > 0.24 * Units) bRightHipLatched = False;
            }
        }
        else if (!bRightReloading) { RightHipDwell = 0.0; bRightDwellTicked = False; bRightHipLatched = False; }

        if (bLeftTracked && !bLeftReloading && Feed.LeftLoaded < Feed.LeftCapacity && ReserveAmmo() > 0)
        {
            DirL = vector(Rig.Tracking.LeftRotation);
            DistL = VSize(Rig.Tracking.LeftPosition - HipL);
            if ((DistL < 0.18 * Units && DirL.Z < -0.68)
                || (VSize(Rig.Tracking.LeftPosition - ChestPos) < 0.15 * Units && Rig.Tracking.LeftGrip > 0.70))
            {
                if (!bLeftHipLatched)
                {
                    LeftHipDwell = AdvanceReloadDwell(LeftHipDwell, True, RealDelta);
                    if (LeftHipDwell >= 0.15 && !bLeftDwellTicked) { bLeftDwellTicked = True; Rig.PulseLeft(0.14, 10); }
                    if (LeftHipDwell >= 0.45) { bLeftHipLatched = True; LeftHipDwell = 0.0; bLeftDwellTicked = False; StartHandReload(1); }
                }
            }
            else
            {
                LeftHipDwell = 0.0; bLeftDwellTicked = False;
                if (DistL > 0.24 * Units) bLeftHipLatched = False;
            }
        }
        else if (!bLeftReloading) { LeftHipDwell = 0.0; bLeftDwellTicked = False; bLeftHipLatched = False; }

        UpdateHandReload(0, RealDelta);
        UpdateHandReload(1, RealDelta);

        // Classic Auto mode slide-clack bonus: snap-finish an active non-revolver reload
        if (!bRevGun && bLeftTracked && bRightTracked && DualClackCooldown <= 0.0)
        {
            CurDelta = Rig.Tracking.LeftPosition - Rig.Tracking.RightPosition;
            if (bHasPrevDualDelta)
            {
                RightFwd = vector(Rig.Tracking.RightRotation);
                LeftFwd = vector(Rig.Tracking.LeftRotation);
                ClackStep = MeasureDualClackTravel(PrevDualDelta, CurDelta, RightFwd, LeftFwd, Units);
                if (ClackStep > 0.002) DualClackTravel += ClackStep;
                else DualClackTravel = FMax(0.0, DualClackTravel - RealDelta * 0.25);

                if (DualClackTravel >= 0.050)
                {
                    DualClackTravel = 0.0;
                    DualClackCooldown = 0.45;
                    if (bRightReloading || bLeftReloading)
                    {
                        if (bRightReloading) { RightReloadElapsed = RightReloadDur; UpdateHandReload(0, 0.01); }
                        if (bLeftReloading)  { LeftReloadElapsed = LeftReloadDur; UpdateHandReload(1, 0.01); }
                        PlayHandSound(SndPistolSlide, 0.90);
                        Rig.PulseLeft(0.45, 28); Rig.PulseRight(0.45, 28);
                    }
                    else if (ReserveAmmo() > 0 && (Feed.RightLoaded < Feed.RightCapacity || Feed.LeftLoaded < Feed.LeftCapacity))
                    {
                        StartBothNeededReloads();
                        PlayHandSound(SndPistolSlide, 0.85);
                        Rig.PulseLeft(0.42, 26); Rig.PulseRight(0.42, 26);
                    }
                }
            }
            PrevDualDelta = CurDelta;
            bHasPrevDualDelta = True;
        }
        else
        {
            bHasPrevDualDelta = False;
            DualClackTravel = 0.0;
        }
    }

    // Independent Left & Right Trigger semi-auto firing!
    if (!bRightTracked) bRightArmed = False;
    else if (Rig.Tracking.RightTrigger < 0.20) bRightArmed = True;
    else if (bRightArmed && Rig.Tracking.RightTrigger > 0.72)
    {
        bRightArmed = False;
        FireSide(0);
    }

    if (!bLeftTracked) bLeftArmed = False;
    else if (Rig.Tracking.LeftTrigger < 0.20) bLeftArmed = True;
    else if (bLeftArmed && Rig.Tracking.LeftTrigger > 0.72)
    {
        bLeftArmed = False;
        FireSide(1);
    }
}

function Destroyed()
{
    ClearCurrent();
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
}
