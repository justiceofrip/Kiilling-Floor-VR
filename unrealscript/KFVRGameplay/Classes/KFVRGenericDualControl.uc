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

// Independent per-hand reload timers (left hand can reload while right keeps firing & vice versa!)
var bool bLeftReloading, bRightReloading, bLeftFromEmpty, bRightFromEmpty;
var float LeftReloadElapsed, RightReloadElapsed, LeftReloadDur, RightReloadDur;
var int LeftReloadStage, RightReloadStage;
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
    if (S == None || Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return;
    if (Vol <= 0.0) Vol = 0.78;
    Rig.PC.Pawn.PlaySound(S, SLOT_Misc, Vol, , 120.0);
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
        if (Rig != None) Rig.ReloadCount++;
    }
}

function bool FireSide(int Side)
{
    local WeaponFire FM;
    local KFPlayerReplicationInfo KFPRI;
    local vector SavedMuzzle, ShotMuzzle;
    local rotator SavedAim, ShotAim;
    local float Cooldown, FireSpd, Scale, HapticAmp;
    local int BeforeTotal, HapticMs;

    if (Rig == None || Gun == None || Feed == None || Rig.PC == None || Rig.PC.Pawn == None) return False;
    if (Side == 1)
    {
        if (bLeftReloading) return False;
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
        Gun.StartFire(0);
        Gun.StopFire(0);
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
    local vector LPos, HipR, HipL, ChestPos, DirR, DirL, CurDelta, SlideAxis;
    local rotator LR;
    local coords Mz;
    local float Units, Decay, DistR, DistL, ClackStep;
    local bool bLeftTracked, bRightTracked, bRevGun;

    if (R == None || W == None || R.bHolstered || !R.bTracking)
    {
        HideVisual();
        return;
    }

    BindTo(R, W);
    if (Feed == None) return;

    // Keep Feed reconciled if player bought ammo at Trader or picked up ammo box
    if (!bLeftReloading && !bRightReloading)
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

    // Deliberate per-hand hip-dip or chest-pouch hold reload (tight 18cm/15cm zone + 0.45s dwell
    // so merely moving guns near your body NEVER triggers an accidental reload!)
    HipR = Rig.DockPosition(0);
    HipL = Rig.DockPosition(1);
    ChestPos = Rig.ChestAmmoPosition();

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

    // Advance per-hand reload animations & sounds
    UpdateHandReload(0, RealDelta);
    UpdateHandReload(1, RealDelta);

    // Action-hero Dual Pistol Slide-Clack Rack: bring two non-revolver dual pistols together
    // and slide them along each other to rack slides immediately (snaps reload shut or kicks off
    // a fast action-hero reload if either pistol is empty/low)!
    bRevGun = class'KFVRWeaponVisual'.static.IsDualRevolver(Gun);
    if (DualClackCooldown > 0.0) DualClackCooldown = FMax(0.0, DualClackCooldown - RealDelta);
    if (!bRevGun && bLeftTracked && bRightTracked && DualClackCooldown <= 0.0)
    {
        CurDelta = Rig.Tracking.LeftPosition - Rig.Tracking.RightPosition;
        if (bHasPrevDualDelta)
        {
            SlideAxis = Normal(vector(Rig.Tracking.RightRotation) + vector(Rig.Tracking.LeftRotation));
            if (VSize(SlideAxis) < 0.1) SlideAxis = vector(Rig.Tracking.RightRotation);
            ClackStep = class'KFVRManualReload'.static.MeasureDualSlideClackStep(PrevDualDelta, CurDelta, SlideAxis, Units);
            if (ClackStep > 0.002) DualClackTravel += ClackStep;
            else DualClackTravel = FMax(0.0, DualClackTravel - RealDelta * 0.25);

            if (DualClackTravel >= 0.055)
            {
                DualClackTravel = 0.0;
                DualClackCooldown = 0.45;
                if (bRightReloading || bLeftReloading)
                {
                    // Instant crisp slide-rack completion if already inserting/finishing reload!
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
