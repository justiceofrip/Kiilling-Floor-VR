// Universal physical VR manual reload controller for ALL non-profiled Killing Floor 1
// firearms (HSG-1 KSG, AK47, M4, M4203, M7A3, M14, AA12, MP7, MP5, Kriss, MAC10, FAL,
// MKb42, Thompson, NailGun, FlameThrower, M99, Crossbow, LAW, SeekerSix, and mods!).
// Uses runtime auto-discovered skeleton bones + 3-axis bone calibration on KFVRWeaponVisual:
//   1. Eject magazine via Right B OR physically grip & pull the mag out of the magwell.
//   2. Grab a fresh 3D magazine/drum/canister/rocket/arrow from the chest ammo pouch (Slot 7).
//   3. Physically guide & insert it into the weapon's real magwell (magnetic rail assist).
//   4. On empty reload (or M99 bolt-action), physically grab & rack the bolt / charging handle / pump
//      (or press Right B to release bolt catch once a fresh mag is seated).
class KFVRUniversalReload extends Info;

var KFVRWeaponRig Rig;
var KFWeapon Gun;
var bool bMagInserted, bChambered, bNeedsRack, bBoltActionSingle, bBoltActionRepeater, bCrossbowDraw, bSingleNoEject, bHasActionRack, bPumpActionMag;
var bool bBoltOpenForLoad, bStringCocked, bPumpPulled, bPumpLatched, bPumpAnchorValid, bEmptyBoltLocked; // M99/Longmusket bolt, Crossbow drawstring, or HSG-1 pump & empty bolt lock
var bool bHoldingMag, bHeldMagFresh, bPullingSeatedMag, bActionHeld, bGripPrev, bPullSoundPlayed, bActionPalmValid, bMagPullPalmValid;
var int LastKnownMag, HeldMagRounds, EjectCount, SeatCount, RackCount, PumpCount;
var float PullStartDist, ActionStartX, ActionTravel, MaxActionTravel, BoltLift, MagFlickSeatCooldown, PumpStartX, PumpRearX;
var bool bBodyRackLatched;
var vector BodyRackAnchor;
var vector MagPullOrigin, ActionPalmWorld, MagPullPalmWorld;
var rotator ActionPalmRotation, MagPullPalmRotation;
var float HeldPropRadius;

// Compact visible 3D ammo prop in offhand whenever a weapon lacks a separable magazine bone
// or is still finishing its initial 4-frame bone calibration, PLUS visible seated .50 BMG
// cartridge inside the open M99 AMR breech, PLUS real isolated skeletal magazine actors
// for holding a 2nd fresh mag during AK tactical mag-flick & tumbling the knocked-out mag!
var KFVRTraderProp HeldProp, BreechRoundProp, EjectedMagProp;
var KFVRHeldMagActor HeldRealMag, EjectedRealMag;
var bool bHeldPropInit, bBreechRoundInit, bEjectedMagInit, bHeldRealMagInit, bEjectedRealMagInit;
var float BreechRoundRadius, EjectedMagTimer;
var vector EjectedMagPos, EjectedMagVel;
var rotator EjectedMagRot;

// Weapon-matched authentic KF1 foley sounds
var Sound SndMagOut, SndMagIn, SndBoltBack, SndBoltFwd, SndDryClick;

static function bool SupportsWeapon(KFWeapon W)
{
    if (W == None) return False;
    if (KFMeleeGun(W) != None || W.Class == class'Frag'
        || Syringe(W) != None || Welder(W) != None || Dualies(W) != None)
        return False;
    if (W.IsA('PipeBombExplosive') || W.IsA('HuskGun') || W.IsA('ZEDGun') || W.IsA('ZEDMKIIWeapon'))
        return False;
    if (class'KFVRWeaponProfile'.static.MagazineBone(W) != '') return False;
    if (class'KFVRChamberReload'.static.MechanismFor(W) != 0) return False;
    if (W.MagCapacity <= 0) return False;
    return True;
}

static function bool IsBoltActionSingle(KFWeapon W)
{
    return W != None && W.IsA('M99SniperRifle');
}

static function bool IsBoltActionRepeater(KFWeapon W)
{
    return W != None && W.IsA('SPSniperRifle');
}

static function bool IsCrossbowDrawWeapon(KFWeapon W)
{
    return W != None && W.IsA('Crossbow');
}

static function bool IsSingleNoEjectWeapon(KFWeapon W)
{
    if (W == None) return False;
    return W.IsA('Crossbuzzsaw') || W.IsA('LAW') || W.IsA('SealSquealHarpoonBomber');
}

// Magazine-fed pump-action shotguns (HSG-1 / KSGShotgun): requires physical forend pump after
// every shot, and locks the bolt visibly open on an empty mag until B (bolt release) is pushed
// or the pump/bolt is manually reset forward after seating a fresh magazine!
static function bool IsPumpActionMagWeapon(KFWeapon W)
{
    return W != None && W.IsA('KSGShotgun');
}

static function bool ShouldHoldPumpLockOpen(bool bIsPumpMag, bool bEmptyLocked, bool bNeedsAct)
{
    return bIsPumpMag && bEmptyLocked && bNeedsAct;
}

static function bool CanPushPumpToCloseBolt(bool bIsPumpMag, bool bEmptyLocked, bool bInserted, int MagAmmo)
{
    return bIsPumpMag && bEmptyLocked && bInserted && MagAmmo > 0;
}

// Paddle-catch rock-and-lock rifles (AK-47 / Golden AK-47) have no push-button mag release:
// physically grip & pull the banana magazine out OR flick it out with a fresh magazine!
static function bool IsPaddleMagRelease(KFWeapon W)
{
    return W != None && W.IsA('AK47AssaultRifle');
}

// Open-bolt firearms (MKb42(H), M1928 Thompson Drum, Dr. T's Lead Delivery System) fire from
// a rear-latched bolt; on empty, the bolt rests FORWARD inside the slot and pulls REARWARD to
// latch back at the sear (preventing Thompson bolts from ever moving back through rear iron sights!).
static function bool IsOpenBoltRifle(KFWeapon W)
{
    if (W == None) return False;
    return W.IsA('MKb42AssaultRifle') || W.IsA('ThompsonDrumSMG') || W.IsA('SPThompsonSMG');
}

static function bool CanMagFlickKnockout(bool bInserted, bool bFreshHeld, float DistMagBody, float KnockRad)
{
    return bInserted && bFreshHeld && DistMagBody < KnockRad;
}

// Resolve offhand Grip priority between two-handed foregrip support and physical magazine pull.
// Prevents front-mounted drum magazines (like the AA-12 Auto Shotgun, whose drum sits 8.7 cm behind
// Hands_LArmPalm) from stealing two-handed foregrip grabs while keeping deliberate bottom-mag pulls
// and AK-47 paddle-release banana-mag pulls effortless!
static function bool ShouldForegripBeatMagPull(bool bHasForegrip, bool bPaddleRelease,
    float DistSupM, float DistMagM, float HandForwardM, float MagForwardM, float HandAboveSupM)
{
    if (!bHasForegrip) return False;
    // Gripping ahead of the magazine/drum center near the handguard ALWAYS grabs the foregrip!
    if (HandForwardM > MagForwardM + 0.035 && DistSupM < 0.145)
        return True;
    if (bPaddleRelease)
    {
        // AK-47 curved banana mag hangs well below the handguard: yield to foregrip when hand is
        // at handguard height and closer to the foregrip, otherwise let banana-mag pull win!
        return HandAboveSupM > -0.025 && DistSupM < DistMagM + 0.015;
    }
    // Non-paddle rifles/shotguns with push-button B mag release (AA-12, M14, M4, FAL, etc.):
    // Require reaching intentionally BELOW the handguard and clearly closer to the magazine body
    // before physical mag-pull can steal a foregrip grab.
    if (DistSupM < 0.135 && !(DistMagM < 0.068 && DistMagM + 0.025 < DistSupM && HandAboveSupM < -0.040))
        return True;
    return False;
}

// On 1-handed pistols handled by UniversalReload (e.g. GoldenDeagle), the magazine sits directly
// inside the grip! Yield to two-handed pistol support unless the offhand reaches deliberately
// below the magazine baseplate (-6.5 cm below GenMagRest).
static function bool ShouldPistolSupportBeatMagPull(bool bIsOneHandPistol, float HandAboveMagTopM)
{
    return bIsOneHandPistol && HandAboveMagTopM > -0.065;
}

static function bool NeedsActionRackOnEmpty(KFWeapon W, bool bVisualHasAction)
{
    if (W == None || !bVisualHasAction) return False;
    if (W.IsA('FlameThrower') || W.IsA('BlowerThrower') || W.IsA('LAW')
        || W.IsA('SeekerSixRocketLauncher') || W.IsA('Crossbuzzsaw')
        || W.IsA('SealSquealHarpoonBomber'))
        return False;
    return True;
}

static function float DistPointToSegment(vector P, vector A, vector B)
{
    local vector AB;
    local float LenSq, T;
    AB = B - A;
    LenSq = AB dot AB;
    if (LenSq < 0.0001) return VSize(P - A);
    T = FClamp(((P - A) dot AB) / LenSq, 0.0, 1.0);
    return VSize(P - (A + AB * T));
}

static function float ComputeActionPullFraction(float DeltaBackMetres, float TravelMetres)
{
    if (TravelMetres <= 0.005) return 0.0;
    return FClamp(DeltaBackMetres / TravelMetres, 0.0, 1.0);
}

static function bool ShouldCompleteRack(float MaxPullFrac, bool bReleased)
{
    if (MaxPullFrac >= 0.88) return True;
    if (bReleased && MaxPullFrac >= 0.60) return True;
    return False;
}

function LoadSoundsFor(KFWeapon W)
{
    SndMagOut = None; SndMagIn = None; SndBoltBack = None; SndBoltFwd = None;
    SndDryClick = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    if (W == None) return;

    if (W.IsA('KSGShotgun'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_KSGSnd.KSG_Magout", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_KSGSnd.KSG_Magin", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_KSGSnd.KSG_Pullback", class'Sound', True));
        if (SndBoltBack == None) SndBoltBack = Sound(DynamicLoadObject("KF_ShotgunDragonsBreathSnd.TrenchGun_Pump_Back", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_KSGSnd.KSG_Pullfwd", class'Sound', True));
        if (SndBoltFwd == None) SndBoltFwd = Sound(DynamicLoadObject("KF_ShotgunDragonsBreathSnd.TrenchGun_Pump_Forward", class'Sound', True));
    }
    else if (W.IsA('AK47AssaultRifle'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_AK47Snd.AK47_Reload_011", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_AK47Snd.AK47_Reload_047", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_AK47Snd.AK47_Reload_071", class'Sound', True));
    }
    else if (W.IsA('AA12AutoShotgun'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_AA12Snd.AA12_Reload_011", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_AA12Snd.AA12_Reload_043", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_AA12Snd.AA12_Reload_070", class'Sound', True));
    }
    else if (W.IsA('M14EBRBattleRifle'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_M14EBRSnd.M14EBR_Reload_010", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_M14EBRSnd.M14EBR_Reload_050", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_M14EBRSnd.M14EBR_Reload_075", class'Sound', True));
    }
    else if (W.IsA('MP7MMedicGun'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_MP7Snd.MP7_Reload_021", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_MP7Snd.MP7_Reload_047", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_MP7Snd.MP7_Reload_074", class'Sound', True));
    }
    else if (W.IsA('KrissMMedicGun'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_KrissSND.KF_WEP_KRISS_Handling_MagOut", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_KrissSND.KF_WEP_KRISS_Handling_MagIn", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_KrissSND.KF_WEP_KRISS_Handling_BoltBack", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_KrissSND.KF_WEP_KRISS_Handling_BoltForward", class'Sound', True));
    }
    else if (W.IsA('FNFAL_ACOG_AssaultRifle'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_FNFALSnd.FNFAL_Mag_Eject", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_FNFALSnd.FNFAL_Mag_Insert", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_FNFALSnd.FNFAL_Bolt_Back", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_FNFALSnd.FNFAL_Bolt_Forward", class'Sound', True));
    }
    else if (W.IsA('M7A3MMedicGun'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_M7A3Snd.M7A3_Mag_out", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_M7A3Snd.M7A3_Mag_in", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_M7A3Snd.M7A3_bolt_back", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_M7A3Snd.M7A3_Bolt_fwd", class'Sound', True));
    }
    else if (W.IsA('NailGun'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_NailShotgun.Vlad9000_Mag_Eject", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_NailShotgun.Vlad9000_Mag_Insert", class'Sound', True));
    }
    else if (W.IsA('M99SniperRifle'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_M99Snd.M99_BoltUp", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_M99Snd.M99_Bullet_Insert", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_M99Snd.M99_BoltBack", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_M99Snd.M99_BoltForward", class'Sound', True));
    }
    else if (W.IsA('SPSniperRifle'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_SP_LongmusketSnd.KFO_Sniper_Mag_A", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_SP_LongmusketSnd.KFO_Sniper_Mag_B", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_SP_LongmusketSnd.KFO_Sniper_Bolt_B", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_SP_LongmusketSnd.KFO_Sniper_Bolt_C", class'Sound', True));
    }
    else if (W.IsA('Crossbow'))
    {
        SndBoltBack = Sound(DynamicLoadObject("KF_AxeSnd.Crossbow_Reload_015", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_AxeSnd.Crossbow_Reload_075", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_AxeSnd.Crossbow_Reload_040", class'Sound', True));
    }
    else if (W.IsA('FlameThrower') || W.IsA('BlowerThrower'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_FlamethrowerSnd.FT_Reload1", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_FlamethrowerSnd.FT_Reload4", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_FlamethrowerSnd.FT_Reload5", class'Sound', True));
    }
    else if (W.IsA('LAW') || W.IsA('SeekerSixRocketLauncher'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_LAWSnd.LAW_Reload_006", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_LAWSnd.LAW_Reload_076", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_LAWSnd.LAW_Reload_101", class'Sound', True));
    }
    else if (W.IsA('SPThompsonSMG'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_DrumMag_A", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_DrumMag_B", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_Bolt_B", class'Sound', True));
    }
    else if (W.IsA('ThompsonDrumSMG'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_IJC_Summer_Weps1.SMG_M1928_Handling_MagDrum_Eject", class'Sound', True));
        if (SndMagOut == None) SndMagOut = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_DrumMag_A", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_IJC_Summer_Weps1.SMG_M1928_Handling_MagDrum_Insert", class'Sound', True));
        if (SndMagIn == None) SndMagIn = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_DrumMag_B", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_IJC_Summer_Weps1.SMG_M1928_Handling_Bolt_Back", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_Bolt_B", class'Sound', True));
    }
    else if (W.IsA('ThompsonSMG'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_IJC_Halloween_Weps3.Thompson_Handling_Mag_Eject", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_IJC_Halloween_Weps3.Thompson_Handling_Mag_Insert_02", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_IJC_Halloween_Weps3.Thompson_Handling_Bolt_Back", class'Sound', True));
    }
    else if (W.IsA('Deagle'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_HandcannonSnd.50AE_Reload_011", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_HandcannonSnd.50AE_Reload_043", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ChamberBack", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_HandcannonSnd.50AE_Reload_055", class'Sound', True));
    }
    else if (W.IsA('MK23Pistol'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ClipRelease", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ClipInsert", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ChamberBack", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ChamberForward", class'Sound', True));
    }
    else if (W.IsA('Single'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_026", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_036", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ChamberBack", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_049", class'Sound', True));
    }
    else if (W.IsA('MKb42AssaultRifle'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_MKB42Snd.mkb42_Handling_Mag_Eject", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_MKB42Snd.mkb42_Handling_Mag_Insert", class'Sound', True));
        SndBoltBack = Sound(DynamicLoadObject("KF_MKB42Snd.mkb42_Handling_Mag_Unlock", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_MKB42Snd.mkb42_Handling_Bolt_Back", class'Sound', True));
    }

    // Crisp authentic fallbacks so no weapon is ever silent!
    if (SndMagOut == None) SndMagOut = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Mag_Eject", class'Sound', True));
    if (SndMagIn == None) SndMagIn = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Mag_Insert", class'Sound', True));
    if (SndBoltBack == None) SndBoltBack = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Bolt_Back", class'Sound', True));
    if (SndBoltFwd == None) SndBoltFwd = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Bolt_Forward", class'Sound', True));
}

function PlayFoley(Sound S, optional float Vol)
{
    if (S == None || Rig == None) return;
    if (Vol <= 0.0) Vol = 0.85;
    Rig.PlayReloadAudio(S, Vol);
}

function int ReserveRounds()
{
    if (Gun == None) return 0;
    return Max(0, Gun.AmmoAmount(0) - Gun.MagAmmoRemaining);
}

function bool InitializeFor(KFVRWeaponRig R, KFWeapon W)
{
    local bool bHasAct;
    if (R == None || !SupportsWeapon(W)) return False;
    Rig = R; Gun = W;
    bBoltActionSingle = IsBoltActionSingle(W);
    bBoltActionRepeater = IsBoltActionRepeater(W);
    bCrossbowDraw = IsCrossbowDrawWeapon(W);
    bSingleNoEject = IsSingleNoEjectWeapon(W);
    bPumpActionMag = IsPumpActionMagWeapon(W);
    bHasAct = (R.Visual != None && R.Visual.bGenActionFound);
    bHasActionRack = bPumpActionMag || NeedsActionRackOnEmpty(W, bHasAct);
    LastKnownMag = Clamp(W.MagAmmoRemaining, 0, Max(1, W.MagCapacity));
    bMagInserted = (LastKnownMag > 0) || (!bSingleNoEject && !bBoltActionSingle && !bCrossbowDraw);
    bChambered = (LastKnownMag > 0);
    bStringCocked = (LastKnownMag > 0);
    bEmptyBoltLocked = (bPumpActionMag && LastKnownMag <= 0);
    bPumpPulled = bEmptyBoltLocked;
    bPumpLatched = False;
    bPumpAnchorValid = False;
    bNeedsRack = bEmptyBoltLocked || (!bChambered && bMagInserted && bHasActionRack);
    bBoltOpenForLoad = False;
    bHoldingMag = False; bHeldMagFresh = False; bPullingSeatedMag = False; bActionHeld = False;
    bPullSoundPlayed = False; bActionPalmValid = False;
    HeldMagRounds = 0; ActionTravel = 0.0; MaxActionTravel = 0.0; BoltLift = 0.0;
    MagFlickSeatCooldown = 0.0; EjectedMagTimer = 0.0;
    if (EjectedMagProp != None) EjectedMagProp.bHidden = True;
    if (HeldRealMag != None) { HeldRealMag.Destroy(); HeldRealMag = None; }
    if (EjectedRealMag != None) { EjectedRealMag.Destroy(); EjectedRealMag = None; }
    bHeldRealMagInit = False; bEjectedRealMagInit = False;
    if (bCrossbowDraw && bStringCocked) ActionTravel = 1.0;
    else if (bEmptyBoltLocked) ActionTravel = 0.85;
    LoadSoundsFor(W);
    return True;
}

function bool CanFireNow()
{
    if (Gun == None) return False;
    if (bBoltActionSingle && bBoltOpenForLoad) return False;
    if (bCrossbowDraw && (!bStringCocked || !bMagInserted)) return False;
    if (bNeedsRack) return False;
    return bChambered && Gun.MagAmmoRemaining > 0;
}

function vector BreechLoadTarget(float Units)
{
    local vector GX, GY, GZ, ActPos;
    if (Rig == None || Rig.Visual == None) return vect(0, 0, 0);
    if (bBoltActionSingle)
    {
        // M99 AMR Empty_Shell chamber sits right at +0.8cm ahead of the Bolt bone (NOT 4.5cm forward!).
        GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
        ActPos = Rig.Visual.GenActionRest();
        return ActPos + GX * (0.008 * Units) + GY * (0.024 * Units);
    }
    return Rig.Visual.GenMagRest();
}

// Charging handle side classification for anatomically accurate VR hand poses:
//   0 = Left side of receiver (SCAR, Neon SCAR, MKb42, FN FAL ACOG, MP5, Kriss, M7A3)
//   1 = Right side of receiver (AK47, Gold/Neon AK47, Rising Storm Thompson, M14, M99, Longmusket, NailGun)
//   2 = Top / Rear T-handle (M4, Camo M4, M4203, Thompson Drum, Dr. T, AA12, MP7, MAC10)
static function int ActionHandleSide(KFWeapon W)
{
    if (W == None) return 1;
    if (W.IsA('SCARMK17AssaultRifle') || W.IsA('MKb42AssaultRifle') || W.IsA('FNFAL_ACOG_AssaultRifle')
        || W.IsA('MP5MMedicGun') || W.IsA('KrissMMedicGun') || W.IsA('M7A3MMedicGun'))
        return 0;
    if (W.IsA('M4AssaultRifle') || W.IsA('ThompsonDrumSMG') || W.IsA('SPThompsonSMG')
        || W.IsA('AA12AutoShotgun') || W.IsA('MP7MMedicGun') || W.IsA('MAC10MP'))
        return 2;
    return 1;
}

// Compute the actual rendered center of the held magazine / cartridge / crossbow bolt
// matching KFVRWeaponVisual.PoseGenericReload so insertion aligns 1:1 with the visual model!
function vector HeldMagWorldPos(vector OffPos, rotator OffRot, float Units)
{
    local vector HX, HY, HZ, P, BodyOffM;
    local float InwardY;
    if (bBoltActionSingle)
    {
        GetAxes(OffRot, HX, HY, HZ);
        InwardY = 1.0;
        if (Rig != None && Rig.bCfgLeftHanded) InwardY = -1.0;
        return OffPos + HX * (0.095 * Units) + HY * (InwardY * 0.018 * Units);
    }
    if (Rig != None && Rig.Visual != None && Rig.Visual.MagazineGrip != None
        && Rig.Visual.MagazineGrip.bCalibrated && Rig.Visual.MagazineGrip.bGenericMagazine
        && !Rig.bCfgLeftHanded)
    {
        return Rig.Visual.MagazineGrip.HeldMagWorldPos(OffPos, OffRot, Units);
    }
    GetAxes(OffRot, HX, HY, HZ);
    InwardY = 1.0;
    if (Rig != None && Rig.bCfgLeftHanded) InwardY = -1.0;
    BodyOffM = class'KFVRWeaponVisual'.static.HeldMagBodyOffsetM(Gun);
    P = OffPos + HX * ((0.076 + BodyOffM.X) * Units) + HY * (InwardY * (0.024 + BodyOffM.Y) * Units) + HZ * ((0.012 + BodyOffM.Z) * Units);
    return P;
}

// Exact live world position of the physical bolt knob / charging handle / drawstring center
// (using measured stock UKX vertex centroids so grab zones match the visible handle 1:1!).
function vector ActionHandleWorld(float Units)
{
    local vector GX, GY, GZ, ActPos;
    if (Rig == None || Rig.Visual == None) return vect(0, 0, 0);
    GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
    ActPos = Rig.Visual.GenActionRest();
    if (bCrossbowDraw)
        return ActPos + GX * ((1.0 - FClamp(ActionTravel, 0.0, 1.0)) * 0.145 * Units);
    if (bBoltActionSingle)
        return ActPos + GY * (0.052 * Units) - GX * ((0.018 + ActionTravel * 0.115) * Units) + GZ * ((BoltLift * 0.032 - 0.006) * Units);
    if (bBoltActionRepeater)
        return ActPos + GY * (0.048 * Units) - GX * ((0.014 + ActionTravel * 0.082) * Units) + GZ * (BoltLift * 0.028 * Units);
    if (Gun != None)
    {
        if (Gun.IsA('M14EBRBattleRifle'))
            return ActPos + GY * (0.032 * Units) - GX * (ActionTravel * 0.082 * Units);
        if (Gun.IsA('AK47AssaultRifle'))
            return ActPos + GY * (0.022 * Units) - GX * (ActionTravel * 0.082 * Units);
        if (Gun.IsA('MKb42AssaultRifle'))
        {
            // Open-bolt MKb42: when empty/needs-rack the bolt sits FORWARD (+9.5cm at X=81.0, front of slot)
            // and travels smoothly REARWARD to the sear (0.0) as ActionTravel advances 0 -> 1!
            if (bNeedsRack)
                return ActPos + GX * ((0.095 * (1.0 - FClamp(ActionTravel, 0.0, 1.0)) + 0.002) * Units) - GY * (0.027 * Units) - GZ * (0.001 * Units);
            return ActPos + GX * ((0.002 + FClamp(ActionTravel, 0.0, 1.0) * 0.075) * Units) - GY * (0.027 * Units) - GZ * (0.001 * Units);
        }
        if (Gun.IsA('FNFAL_ACOG_AssaultRifle'))
            return ActPos - GX * ((0.056 + ActionTravel * 0.082) * Units) - GY * (0.014 * Units);
        if (Gun.IsA('SCARMK17AssaultRifle'))
            return ActPos - GX * ((0.010 + ActionTravel * 0.082) * Units) - GY * (0.014 * Units);
        if (Gun.IsA('M4AssaultRifle'))
            return ActPos - GX * ((0.012 + ActionTravel * 0.082) * Units) + GZ * (0.010 * Units);
        if (Gun.IsA('ThompsonDrumSMG'))
        {
            // Open-bolt M1928 Thompson Drum: empty bolt rests +9.2cm FORWARD (X=91.3 vs Idle rear sear X=61.7)!
            if (bNeedsRack)
                return ActPos + GX * ((0.025 + 0.092 * (1.0 - FClamp(ActionTravel, 0.0, 1.0))) * Units) + GZ * (0.008 * Units);
            return ActPos + GX * ((0.025 + FClamp(ActionTravel, 0.0, 1.0) * 0.068) * Units) + GZ * (0.008 * Units);
        }
        if (Gun.IsA('SPThompsonSMG'))
        {
            // Open-bolt Dr. T's Lead Delivery System: empty bolt rests +9.2cm FORWARD!
            if (bNeedsRack)
                return ActPos + GX * ((0.092 * (1.0 - FClamp(ActionTravel, 0.0, 1.0))) * Units) + GZ * (0.008 * Units);
            return ActPos + GX * ((FClamp(ActionTravel, 0.0, 1.0) * 0.068) * Units) + GZ * (0.008 * Units);
        }
        if (Gun.IsA('ThompsonSMG'))
            return ActPos + GY * (0.014 * Units) - GX * (ActionTravel * 0.052 * Units);
        if (Gun.IsA('MP7MMedicGun'))
            return ActPos + GX * ((0.047 - ActionTravel * 0.082) * Units);
        if (Gun.IsA('M7A3MMedicGun'))
            return ActPos - GX * ((0.031 + ActionTravel * 0.082) * Units) - GY * (0.018 * Units);
        if (Gun.IsA('KrissMMedicGun'))
            return ActPos + GX * ((0.026 - ActionTravel * 0.082) * Units) - GY * (0.012 * Units);
    }
    return ActPos - GX * (ActionTravel * 0.082 * Units);
}

// Distance from OffPos to the active charging handle / bolt knob / full horizontal Crossbow drawstring.
function float DistanceToActionHandle(vector OffPos, float Units)
{
    local vector Center, GX, GY, GZ;
    Center = ActionHandleWorld(Units);
    if (bCrossbowDraw)
    {
        GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
        // Full horizontal drawstring span (+/-26 cm across the bow limbs) instead of a single center dot!
        return DistPointToSegment(OffPos, Center - GY * (0.26 * Units), Center + GY * (0.26 * Units));
    }
    return VSize(OffPos - Center);
}

// Distance from the visual held mag/bolt/round to the magwell, M99 breech, or full Crossbow bolt rail.
function float DistanceToLoadWell(vector HeldPos, vector MagWell, float Units)
{
    local vector GX, GY, GZ;
    if (bCrossbowDraw)
    {
        GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
        // Forgiving full top bolt rail segment (-13 cm .. +15 cm along track) so bolts seat smoothly!
        return DistPointToSegment(HeldPos, MagWell - GX * (0.13 * Units), MagWell + GX * (0.15 * Units));
    }
    return VSize(HeldPos - MagWell);
}

// Distance from a world point to the actual seated magazine body hanging below GenMagRest()
// (curved banana mag segment on AK-47, straight box-mag drop on other rifles).
function float DistanceToMagBody(vector P, float Units)
{
    local vector MagTop, MagBot, GX, GY, GZ;
    if (Rig == None || Rig.Visual == None) return 999999.0;
    GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
    MagTop = Rig.Visual.GenMagRest();
    if (IsPaddleMagRelease(Gun))
        MagBot = MagTop - GZ * (0.145 * Units) + GX * (0.045 * Units);
    else
        MagBot = MagTop - GZ * (0.110 * Units);
    return DistPointToSegment(P, MagTop, MagBot);
}

// Compute anatomically accurate grasp pose for Left-side, Right-side, and Top/Rear T-handle
// charging handles + Crossbow drawstring, PLUS immediate seated-mag latch pose on pull!
function UpdateActionHandPose(float Units)
{
    local vector HandlePos, GX, GY, GZ, PX, PY, PZ, MagPos, BodyOffM;
    local int Side;
    local bool bLH;

    bMagPullPalmValid = False;
    if (bPullingSeatedMag && Rig != None && Rig.Visual != None)
    {
        if (Rig.Visual.MagazineGrip != None && Rig.Visual.MagazineGrip.bCalibrated
            && Rig.Visual.MagazineGrip.bGenericMagazine && !Rig.bCfgLeftHanded)
        {
            // Seated-mag latching places MagazineGrip directly at (GenMagRest, Visual.Rotation) in UpdateHands!
            bMagPullPalmValid = True;
        }
        else
        {
            GetAxes(Rig.Visual.Rotation, GX, GY, GZ);
            BodyOffM = class'KFVRWeaponVisual'.static.HeldMagBodyOffsetM(Gun);
            MagPos = Rig.Visual.GenMagRest() - GX * (BodyOffM.X * Units) - GZ * (BodyOffM.Z * Units);
            if (Rig.bCfgLeftHanded)
            {
                PX = Normal(GX * 0.72 - GY * 0.68);
                PZ = GZ;
                PY = Normal(PZ cross PX);
                PZ = Normal(PX cross PY);
                MagPullPalmWorld = MagPos - PX * (0.074 * Units) + GY * (0.020 * Units);
            }
            else
            {
                PX = Normal(GX * 0.72 + GY * 0.68);
                PZ = GZ;
                PY = Normal(PZ cross PX);
                PZ = Normal(PX cross PY);
                MagPullPalmWorld = MagPos - PX * (0.074 * Units) - GY * (0.020 * Units);
            }
            MagPullPalmRotation = OrthoRotation(PX, PY, PZ);
            bMagPullPalmValid = True;
        }
    }

    if (!bActionHeld || Rig == None || Rig.Visual == None)
    {
        bActionPalmValid = False;
        return;
    }
    GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
    HandlePos = ActionHandleWorld(Units);
    if (bCrossbowDraw)
    {
        ActionPalmWorld = HandlePos + GY * FClamp(((Rig.OffhandPosition() - HandlePos) dot GY), -0.22 * Units, 0.22 * Units)
            - GX * (0.045 * Units) + GZ * (0.022 * Units);
        PX = Normal(GX * 0.85 - GZ * 0.52);
        PY = GY;
        PZ = Normal(PX cross PY);
        ActionPalmRotation = OrthoRotation(PX, PY, PZ);
        bActionPalmValid = True;
        return;
    }

    Side = ActionHandleSide(Gun);
    bLH = Rig.bCfgLeftHanded;
    if (!bLH)
    {
        // Right-handed player: offhand is LeftHand (+X fingers, +Y palm curl, +Z thumb).
        if (Side == 0)
        {
            if (Gun != None && Gun.IsA('MKb42AssaultRifle'))
            {
                // 3D-verified MKb42 left-side open-bolt hook pose: palm sits cleanly beside left
                // receiver, fingertips hook directly onto the charging handle knob clearing top sights!
                PX = Normal(GX * 0.78 + GY * 0.56 + GZ * 0.27);
                PY = Normal(-GX * 0.28 + GY * 0.10 + GZ * 0.95);
                PY = Normal(PY - PX * (PY dot PX));
                PZ = Normal(PX cross PY);
                ActionPalmWorld = HandlePos - PX * (0.050 * Units) - GY * (0.018 * Units) - GZ * (0.020 * Units);
            }
            else
            {
                // Left-side charging handle (SCAR, Neon SCAR, FN FAL ACOG, MP5, Kriss, M7A3):
                // Reach naturally from the left side with fingers forward-inward and thumb upright!
                PX = Normal(GX * 0.55 + GY * 0.80 - GZ * 0.22);
                PZ = Normal(-GX * 0.30 + GZ * 0.90);
                PY = Normal(PZ cross PX);
                PZ = Normal(PX cross PY);
                ActionPalmWorld = HandlePos - PX * (0.068 * Units) - GY * (0.012 * Units) - GZ * (0.008 * Units);
            }
        }
        else if (Side == 2)
        {
            // Top / Rear T-handle (M4, Camo M4, M4203, Thompson Drum, Dr. T, AA12, MP7, MAC10):
            // Clean overhand hook/pinch across the top-rear handle, thumb pointing back toward chest!
            PX = Normal(GX * 0.32 + GY * 0.90 - GZ * 0.26);
            PZ = Normal(-GX * 0.85 + GZ * 0.50);
            PY = Normal(PZ cross PX);
            PZ = Normal(PX cross PY);
            ActionPalmWorld = HandlePos - PX * (0.066 * Units) + GZ * (0.014 * Units);
        }
        else
        {
            // Right-side charging handle / bolt (AK47, Gold/Neon AK47, Rising Storm Thompson, M14, M99, Longmusket):
            // Overhand reach from left across top onto right-side handle: fingers point RIGHT (+GY) & slightly down,
            // palm faces down-back to hook the bolt handle, thumb points rearward (-GX)!
            PX = Normal(GX * 0.25 + GY * 0.88 - GZ * 0.40);
            PZ = Normal(-GX * 0.88 + GZ * 0.45);
            PY = Normal(PZ cross PX);
            PZ = Normal(PX cross PY);
            ActionPalmWorld = HandlePos - PX * (0.068 * Units) + GZ * (0.012 * Units);
        }
    }
    else
    {
        // Left-handed player: offhand is RightHand (+X fingers, -Y palm curl, +Z thumb).
        if (Side == 1)
        {
            PX = Normal(GX * 0.55 - GY * 0.80 - GZ * 0.22);
            PZ = Normal(-GX * 0.30 + GZ * 0.90);
            PY = Normal(PZ cross PX);
            PZ = Normal(PX cross PY);
            ActionPalmWorld = HandlePos - PX * (0.068 * Units) + GY * (0.012 * Units) - GZ * (0.008 * Units);
        }
        else
        {
            PX = Normal(GX * 0.28 - GY * 0.88 - GZ * 0.36);
            PZ = Normal(-GX * 0.86 + GZ * 0.48);
            PY = Normal(PZ cross PX);
            PZ = Normal(PX cross PY);
            ActionPalmWorld = HandlePos - PX * (0.068 * Units) + GZ * (0.014 * Units);
        }
    }
    ActionPalmRotation = OrthoRotation(PX, PY, PZ);
    bActionPalmValid = True;
}

function bool ForegripClaimsGrab(vector OffPos, float DistWell, float Units)
{
    local vector GunPos, SupPos, MagTop, GX, GY, GZ;
    local float DistSupM, HandFwdM, MagFwdM, HandAboveSupM, HandAboveMagM;
    if (Rig == None || Rig.Visual == None) return False;
    GunPos = Rig.DominantHandPosition();
    GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
    MagTop = Rig.Visual.GenMagRest();
    if (Rig.IsOneHandPistol(Gun))
    {
        HandAboveMagM = ((OffPos - MagTop) dot GZ) / Units;
        return ShouldPistolSupportBeatMagPull(True, HandAboveMagM);
    }
    if (!Rig.Visual.bGenericOffhandSupport) return False;
    SupPos = GunPos + (((Rig.Visual.SupportLocal - Rig.Visual.PalmLocal) * (Units / Rig.Visual.ModelUnitsPerMetre)) >> Rig.DominantHandRotation());
    DistSupM = VSize(OffPos - SupPos) / Units;
    HandFwdM = ((OffPos - GunPos) dot GX) / Units;
    MagFwdM = ((MagTop - GunPos) dot GX) / Units;
    HandAboveSupM = ((OffPos - SupPos) dot GZ) / Units;
    // On magwell-grip rifles (MKb42, M4), Hands_LArmPalm sits right next to GenMagRest:
    // reaching BELOW the magwell onto the hanging magazine body cleanly triggers physical mag pull!
    if (class'KFVRWeaponRig'.static.UsesDiscreteMagwellAndHandguard(Gun)
        && HandAboveSupM < -0.022 && (DistWell / Units) < 0.085)
        return False;
    return ShouldForegripBeatMagPull(True, IsPaddleMagRelease(Gun), DistSupM, DistWell / Units, HandFwdM, MagFwdM, HandAboveSupM);
}

function bool ReservesOffhand()
{
    local vector OffPos, ChestPos, SupPos;
    local float Units, DistWell, DistAct, DistSup, ActRad;
    local bool bPriorityRack;
    if (Rig == None || Gun == None || Rig.Gun != Gun || Rig.bHolstered || Rig.bRigEditMode) return False;
    if (bHoldingMag || bPullingSeatedMag || bActionHeld) return True;
    // NEVER steal an already-held two-handed foregrip (prevents guns forcing you to let go right after firing!).
    if (Rig.bSupportHeld) return False;
    if (!Rig.OffhandTracked()) return False;
    // Only reserve offhand on a fresh grip press edge (matching KFVRManualReload) so aiming near the gun never blocks foregrip grabs!
    if (Rig.OffhandGrip() <= 0.65 || bGripPrev) return False;
    Units = Rig.Tracking.UnitsPerMetre;
    OffPos = Rig.OffhandPosition();
    ChestPos = Rig.ChestAmmoPosition();
    if (ReserveRounds() > 0 && VSize(OffPos - ChestPos) < Rig.GetSlotRadius(7) * Units) return True;
    bPriorityRack = (!bPumpActionMag && bNeedsRack) || (bBoltActionSingle && !bChambered)
        || (bBoltActionRepeater && !bChambered && bMagInserted)
        || (bCrossbowDraw && !bStringCocked);
    if (!bPumpActionMag && (bPriorityRack || (bHasActionRack && bMagInserted && !IsOpenBoltRifle(Gun))) && Rig.Visual != None)
    {
        ActRad = 0.125 * Units;
        if (!bPriorityRack) ActRad = 0.090 * Units;
        DistAct = DistanceToActionHandle(OffPos, Units);
        if (DistAct < ActRad)
        {
            // When the gun actively needs bolt/charging-handle racking, NEVER let the foregrip steal the grab!
            if (!bPriorityRack && Rig.Visual.bGenericOffhandSupport)
            {
                SupPos = Rig.DominantHandPosition() + (((Rig.Visual.SupportLocal - Rig.Visual.PalmLocal) * (Units / Rig.Visual.ModelUnitsPerMetre)) >> Rig.DominantHandRotation());
                DistSup = VSize(OffPos - SupPos);
                if (DistSup < DistAct + 0.025 * Units) return False;
            }
            return True;
        }
    }
    if (bMagInserted && !bSingleNoEject && !bBoltActionSingle && !bCrossbowDraw && Rig.Visual != None)
    {
        DistWell = DistanceToMagBody(OffPos, Units);
        if (DistWell < (0.095 + float(IsPaddleMagRelease(Gun)) * 0.015) * Units)
        {
            if (ForegripClaimsGrab(OffPos, DistWell, Units))
                return False;
            return True;
        }
    }
    return False;
}

function bool EjectSeatedMagazine(optional bool bFlicked, optional bool bPulledIntoHand)
{
    local vector GX, GY, GZ;
    local float Units;
    if (Rig == None || Gun == None || !bMagInserted) return False;
    bMagInserted = False;
    if (bPulledIntoHand)
    {
        bHoldingMag = True;
        bPullingSeatedMag = False;
    }
    else if (!bFlicked)
    {
        bHoldingMag = False;
        bPullingSeatedMag = False;
    }
    // Preserve +1 round in chamber on tactical reload!
    if (Gun.MagAmmoRemaining > 0)
    {
        if (bPumpActionMag && bNeedsRack)
        {
            // Shot fired without pumping yet: spent shell is still in chamber, no live round chambered.
            bChambered = False;
            bNeedsRack = True;
            if (bEmptyBoltLocked) ActionTravel = 0.85;
            Gun.MagAmmoRemaining = 0;
            if (Level.NetMode == NM_Client && Rig.BodyReplica != None) Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, 0, 0);
        }
        else
        {
            bChambered = True;
            bNeedsRack = False;
            bEmptyBoltLocked = False;
            Gun.MagAmmoRemaining = 1;
            if (Level.NetMode == NM_Client && Rig.BodyReplica != None) Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, 1, 0);
        }
    }
    else
    {
        bChambered = False;
        bNeedsRack = bHasActionRack;
        if (bPumpActionMag)
        {
            bEmptyBoltLocked = True;
            bPumpPulled = True;
            bPumpAnchorValid = False;
            ActionTravel = 0.85;
        }
        Gun.MagAmmoRemaining = 0;
        if (Level.NetMode == NM_Client && Rig.BodyReplica != None) Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, 0, 0);
    }
    LastKnownMag = Gun.MagAmmoRemaining;
    // Sync rig's generic shot watcher immediately so dropping MagAmmoRemaining on eject NEVER fakes a gunshot!
    Rig.LastMagAmmo = Gun.MagAmmoRemaining;
    Rig.LastTotalAmmo = Gun.AmmoAmount(0);
    EjectCount++;
    PlayFoley(SndMagOut, 0.86);
    if (bFlicked)
    {
        Rig.PulseLeft(0.46, 28);
        Rig.PulseRight(0.36, 22);
        // Launch a physical dropped magazine tumbling out of the magwell onto the ground!
        if (Rig.Visual != None && Level.NetMode != NM_DedicatedServer)
        {
            Units = Rig.Tracking.UnitsPerMetre;
            GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
            class'KFVRDroppedMag'.static.SpawnForVisual(self, Rig.Visual,
                Rig.Visual.GenMagRest() - GZ * (0.04 * Units), Rig.Visual.Rotation,
                GX * (1.35 * Units) - GZ * (0.55 * Units) + GY * (0.25 * Units),
                Units, False, True);
        }
    }
    else
    {
        Rig.PulseRight(0.32, 22);
        // Physically drop the ejected magazine onto the ground ONLY when ejected without pulling it into hand!
        if (!bPulledIntoHand && !bPullingSeatedMag && !bHoldingMag && Rig.Visual != None && Level.NetMode != NM_DedicatedServer)
        {
            Units = Rig.Tracking.UnitsPerMetre;
            GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
            class'KFVRDroppedMag'.static.SpawnForVisual(self, Rig.Visual,
                Rig.Visual.GenMagRest() - GZ * (0.04 * Units), Rig.Visual.Rotation,
                -GZ * (0.85 * Units) + GY * (0.14 * Units) - GX * (0.10 * Units),
                Units, False, False);
        }
    }
    return True;
}

function SpawnTumblingEjectedMag(vector StartPos, vector StartVel, rotator StartRot, float Units)
{
    local StaticMesh SM;
    if (Rig != None && Rig.Visual != None && Rig.Visual.bGenMagFound && !bBoltActionSingle && !bEjectedRealMagInit)
    {
        bEjectedRealMagInit = True;
        EjectedRealMag = Spawn(class'KFVRHeldMagActor', self);
        if (EjectedRealMag != None && !EjectedRealMag.InitializeFromVisual(Rig.Visual))
        {
            EjectedRealMag.Destroy();
            EjectedRealMag = None;
        }
    }
    if (EjectedRealMag != None && EjectedRealMag.bMagIsolated)
    {
        EjectedMagPos = StartPos;
        EjectedMagVel = StartVel;
        EjectedMagRot = StartRot;
        EjectedMagTimer = 0.65;
        EjectedRealMag.PoseAtWorld(EjectedMagPos, EjectedMagRot, Units);
        if (EjectedMagProp != None) EjectedMagProp.bHidden = True;
        return;
    }
    if (EjectedMagProp == None && !bEjectedMagInit)
    {
        bEjectedMagInit = True;
        SM = class'KFVRDroppedMag'.static.StaticMeshForWeapon(Gun);
        if (SM != None)
        {
            EjectedMagProp = Spawn(class'KFVRTraderProp', self);
            if (EjectedMagProp != None)
            {
                EjectedMagProp.SetupMesh(SM, 1.0, True);
                EjectedMagProp.Skins.Length = 1;
                EjectedMagProp.Skins[0] = class'KFVRDroppedMag'.static.SkinForWeapon(Gun);
                EjectedMagProp.SetDrawScale(Units / 100.0);
                if (class'KFVRDroppedMag'.static.IsNeonWeapon(Gun)) EjectedMagProp.AmbientGlow = 128;
            }
        }
    }
    if (EjectedMagProp != None)
    {
        EjectedMagPos = StartPos;
        EjectedMagVel = StartVel;
        EjectedMagRot = StartRot;
        EjectedMagTimer = 0.65;
        EjectedMagProp.SetLocation(EjectedMagPos);
        EjectedMagProp.SetRotation(EjectedMagRot);
        EjectedMagProp.bHidden = False;
    }
}

function UpdateTumblingEjectedMag(float Delta, float Units)
{
    if (EjectedMagTimer <= 0.0)
    {
        if (EjectedRealMag != None) EjectedRealMag.bHidden = True;
        if (EjectedMagProp != None) EjectedMagProp.bHidden = True;
        return;
    }
    EjectedMagTimer = FMax(0.0, EjectedMagTimer - Delta);
    EjectedMagVel.Z -= 9.8 * Units * Delta;
    EjectedMagPos += EjectedMagVel * Delta;
    EjectedMagRot.Pitch = (EjectedMagRot.Pitch - int(Delta * 82000.0)) & 65535;
    EjectedMagRot.Roll = (EjectedMagRot.Roll + int(Delta * 26000.0)) & 65535;
    if (EjectedRealMag != None && EjectedRealMag.bMagIsolated)
    {
        if (EjectedMagTimer > 0.0) EjectedRealMag.PoseAtWorld(EjectedMagPos, EjectedMagRot, Units);
        else EjectedRealMag.bHidden = True;
        if (EjectedMagProp != None) EjectedMagProp.bHidden = True;
    }
    else if (EjectedMagProp != None)
    {
        EjectedMagProp.SetLocation(EjectedMagPos);
        EjectedMagProp.SetRotation(EjectedMagRot);
        EjectedMagProp.bHidden = (EjectedMagTimer <= 0.0);
    }
}

function bool EjectOrReleaseAction()
{
    if (Rig == None || Gun == None) return False;
    if (bBoltActionSingle)
    {
        // M99: B opens bolt when empty (still requires physically inserting round & pushing bolt forward to lock!)
        if (!bChambered && !bBoltOpenForLoad)
        {
            bBoltOpenForLoad = True; ActionTravel = 1.0; BoltLift = 1.0;
            PlayFoley(SndBoltBack, 0.84);
            Rig.PulseRight(0.28, 20);
            return True;
        }
        return False;
    }
    if (bCrossbowDraw)
    {
        // Crossbow: B cocks the drawstring if player taps B instead of physically drawing it back
        if (!bStringCocked)
        {
            bStringCocked = True; ActionTravel = 1.0;
            PlayFoley(SndBoltFwd, 0.84);
            Rig.PulseRight(0.32, 22);
            return True;
        }
        return False;
    }
    if (bBoltActionRepeater && bMagInserted && bNeedsRack && Gun.MagAmmoRemaining > 0)
    {
        // Longmusket: B can also cycle bolt if needed
        CompleteRack();
        return True;
    }
    // 1. If fresh mag is already seated and bolt just needs release, B acts as bolt catch release!
    // On HSG-1 pump-action shotgun, B releases an empty-locked bolt after inserting a fresh mag
    // (between normal shots, the player must physically pump the forend!).
    if (bMagInserted && bNeedsRack && Gun.MagAmmoRemaining > 0 && (!bPumpActionMag || bEmptyBoltLocked))
    {
        CompleteRack();
        return True;
    }
    if (bSingleNoEject) return False;
    // AK-47 paddle-catch rifle has no push-button mag release: physically pull the mag out
    // or flick it out with a fresh magazine!
    if (IsPaddleMagRelease(Gun)) return False;
    // 2. Otherwise B drops the magazine out of the magwell!
    return EjectSeatedMagazine(False);
}

function SeatMagazine(bool bFresh, int PartialRounds)
{
    local int Total, ChamberBonus, DesiredLoaded;
    if (Gun == None || Rig == None) return;
    bHoldingMag = False;
    bPullingSeatedMag = False;
    bMagInserted = True;
    SeatCount++;

    Total = Gun.AmmoAmount(0);
    if (bBoltActionSingle)
    {
        Gun.MagAmmoRemaining = Min(1, Total);
        if (Level.NetMode == NM_Client)
        {
            if (Rig.BodyReplica != None) Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, Gun.MagAmmoRemaining, 2);
            else Gun.ReloadMeNow();
        }
        bChambered = False;
        bNeedsRack = True; // Reload is ONLY complete once bolt is pushed all the way forward & locked!
        LastKnownMag = Gun.MagAmmoRemaining;
        Rig.LastMagAmmo = Gun.MagAmmoRemaining;
        Rig.LastTotalAmmo = Gun.AmmoAmount(0);
        PlayFoley(SndMagIn, 0.88);
        Rig.PulseLeft(0.38, 24); Rig.PulseRight(0.28, 18);
        return;
    }
    if (bCrossbowDraw)
    {
        Gun.MagAmmoRemaining = Min(1, Total);
        if (Level.NetMode == NM_Client)
        {
            if (Rig.BodyReplica != None) Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, Gun.MagAmmoRemaining, 2);
            else Gun.ReloadMeNow();
        }
        bChambered = bStringCocked;
        bNeedsRack = !bStringCocked;
        LastKnownMag = Gun.MagAmmoRemaining;
        Rig.LastMagAmmo = Gun.MagAmmoRemaining;
        Rig.LastTotalAmmo = Gun.AmmoAmount(0);
        PlayFoley(SndMagIn, 0.86);
        Rig.PulseLeft(0.36, 22); Rig.PulseRight(0.26, 18);
        Rig.ReloadCount++;
        return;
    }

    if (bFresh)
    {
        ChamberBonus = 0;
        if (bChambered) ChamberBonus = 0; // Keep within stock KF1 MagCapacity so ammo math never exceeds stock limits
        DesiredLoaded = Min(Gun.MagCapacity, Total + ChamberBonus);
        Gun.MagAmmoRemaining = DesiredLoaded;
        Gun.bIsReloading = False;
        Gun.ClientState = WS_ReadyToFire;
        if (Level.NetMode == NM_Client)
        {
            if (Rig.BodyReplica != None) Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, DesiredLoaded, 2);
            else Gun.ReloadMeNow();
        }
        Rig.ReloadCount++;
    }
    else
    {
        Gun.MagAmmoRemaining = Clamp(PartialRounds, 0, Min(Gun.MagCapacity, Total));
        if (Level.NetMode == NM_Client && Rig.BodyReplica != None)
            Rig.BodyReplica.ServerVRSyncMagAmmo(Gun, Gun.MagAmmoRemaining, 2);
    }

    LastKnownMag = Gun.MagAmmoRemaining;
    Rig.LastMagAmmo = Gun.MagAmmoRemaining;
    Rig.LastTotalAmmo = Gun.AmmoAmount(0);
    if (!bChambered)
    {
        if (bPumpActionMag && bEmptyBoltLocked)
        {
            // Keep HSG-1 bolt visibly locked open until player pushes Reload (B) or manually resets the bolt/pump forward!
            bChambered = False;
            bNeedsRack = True;
            bPumpPulled = True;
            bPumpAnchorValid = False;
            ActionTravel = 0.85;
        }
        else if (bHasActionRack && Gun.MagAmmoRemaining > 0)
            bNeedsRack = True;
        else if (Gun.MagAmmoRemaining > 0)
        {
            bChambered = True;
            bNeedsRack = False;
        }
    }
    PlayFoley(SndMagIn, 0.86);
    Rig.PulseLeft(0.38, 24);
    Rig.PulseRight(0.30, 20);
}

function CompleteRack()
{
    if (Gun == None || Rig == None) return;
    bActionHeld = False;
    bBoltOpenForLoad = False;
    if (bPumpActionMag)
    {
        bEmptyBoltLocked = False;
        bPumpPulled = False;
        bPumpAnchorValid = False;
        ActionTravel = 0.0;
        BoltLift = 0.0;
        PumpCount++;
    }
    // Keep ActionTravel pulled back on release so closed-bolt rifle bolts visibly slam forward!
    // Open-bolt MKb42 latches cleanly at rear sear (0.0 in Idle space).
    else if (bBoltActionSingle || bBoltActionRepeater || IsOpenBoltRifle(Gun))
    {
        ActionTravel = 0.0;
        BoltLift = 0.0;
    }
    else
    {
        ActionTravel = FMax(ActionTravel, 0.85);
        BoltLift = 0.0;
    }
    MaxActionTravel = 0.0;
    RackCount++;
    if (bMagInserted && Gun.MagAmmoRemaining > 0)
    {
        bChambered = True;
        bNeedsRack = False;
        if (bBoltActionSingle) Rig.ReloadCount++;
    }
    PlayFoley(SndBoltFwd, 1.15);
    Rig.PulseLeft(0.42, 26);
    Rig.PulseRight(0.36, 24);
}

function ReconcileShots()
{
    local int CurMag;
    if (Gun == None) return;
    CurMag = Clamp(Gun.MagAmmoRemaining, 0, Max(1, Gun.MagCapacity));
    if (CurMag < LastKnownMag)
    {
        if (bCrossbowDraw)
        {
            // Firing Crossbow snaps drawstring forward & launches bolt!
            bStringCocked = False;
            bMagInserted = False;
            bChambered = False;
            bNeedsRack = True;
            ActionTravel = 0.0;
        }
        else if (bBoltActionRepeater)
        {
            // Single Piston Longmusket requires bolt pull-back & push-forward after EVERY shot!
            bChambered = False;
            bBoltOpenForLoad = False;
            if (CurMag <= 0) bNeedsRack = True;
            else bNeedsRack = True;
        }
        else if (bPumpActionMag)
        {
            // HSG-1 Shotgun: pump-action after every shot; firing the last round locks the bolt open
            // until a fresh magazine is seated AND either Reload (B) is pushed or the bolt/pump is manually reset!
            bChambered = False;
            bNeedsRack = True;
            bPumpAnchorValid = False;
            if (CurMag <= 0)
            {
                bEmptyBoltLocked = True;
                bPumpPulled = True;
                ActionTravel = 0.85;
            }
            else
            {
                bEmptyBoltLocked = False;
                bPumpPulled = False;
            }
        }
        else if (CurMag <= 0)
        {
            bChambered = False;
            if (bSingleNoEject)
            {
                bMagInserted = False;
                bNeedsRack = False;
            }
            else if (bBoltActionSingle)
            {
                bMagInserted = False;
                bBoltOpenForLoad = False;
                bNeedsRack = False;
            }
            else if (bMagInserted)
            {
                bNeedsRack = bHasActionRack;
            }
        }
        else
        {
            bChambered = True;
        }
    }
    LastKnownMag = CurMag;
}

function UpdateHeldFallbackProp(bool bShow, vector HandPos, rotator HandRot, float Units)
{
    local StaticMesh SM;
    local plane Bounds;
    local vector HX, HY, HZ, MagPos;
    local float InwardY, Scale;
    if (!bShow)
    {
        if (HeldRealMag != None) HeldRealMag.bHidden = True;
        if (HeldProp != None) HeldProp.bHidden = True;
        return;
    }
    // Prefer the weapon's REAL isolated 3D magazine mesh (e.g. AK-47 curved banana magazine!)
    // whenever holding a 2nd fresh mag while the old mag is still seated in the rifle!
    if (!bBoltActionSingle && Rig != None && Rig.Visual != None && Rig.Visual.bGenMagFound)
    {
        if (HeldRealMag == None && !bHeldRealMagInit)
        {
            bHeldRealMagInit = True;
            HeldRealMag = Spawn(class'KFVRHeldMagActor', self);
            if (HeldRealMag != None && !HeldRealMag.InitializeFromVisual(Rig.Visual))
            {
                HeldRealMag.Destroy();
                HeldRealMag = None;
            }
        }
        if (HeldRealMag != None && HeldRealMag.bMagIsolated)
        {
            if (Rig.Visual.MagazineGrip != None && Rig.Visual.MagazineGrip.bCalibrated
                && Rig.Visual.MagazineGrip.bGenericMagazine && !Rig.bCfgLeftHanded)
            {
                Rig.Visual.MagazineGrip.PoseAt(HandPos, HandRot, Units);
                HeldRealMag.PoseAtWorld(Rig.Visual.MagazineGrip.Location, HandRot, Units);
            }
            else
            {
                MagPos = HeldMagWorldPos(HandPos, HandRot, Units);
                HeldRealMag.PoseAtWorld(MagPos, HandRot, Units);
            }
            if (HeldProp != None) HeldProp.bHidden = True;
            return;
        }
    }
    if (HeldRealMag != None) HeldRealMag.bHidden = True;
    if (HeldProp == None && !bHeldPropInit)
    {
        bHeldPropInit = True;
        if (bBoltActionSingle)
            SM = StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.winchester_shell", class'StaticMesh', True));
        if (SM == None)
            SM = class'KFVRDroppedMag'.static.StaticMeshForWeapon(Gun);
        if (SM != None)
        {
            HeldProp = Spawn(class'KFVRTraderProp', self);
            if (HeldProp != None)
            {
                HeldProp.SetupMesh(SM, 1.0, True);
                if (!bBoltActionSingle)
                {
                    HeldProp.Skins.Length = 1;
                    HeldProp.Skins[0] = class'KFVRDroppedMag'.static.SkinForWeapon(Gun);
                }
                HeldProp.SetDrawScale(1.0);
                Bounds = HeldProp.GetRenderBoundingSphere();
                HeldPropRadius = FMax(0.1, Bounds.W);
            }
        }
    }
    if (HeldProp != None)
    {
        GetAxes(HandRot, HX, HY, HZ);
        InwardY = 1.0;
        if (Rig != None && Rig.bCfgLeftHanded) InwardY = -1.0;
        if (bBoltActionSingle)
        {
            // Realistic slim .50 BMG cartridge (~9.4 cm long x ~1.5 cm diameter) held nose-forward in fingertips!
            Scale = FClamp((0.047 * Units) / FMax(0.1, HeldPropRadius), 0.22, 2.35);
            HeldProp.SetLocation(HandPos + HX * (0.095 * Units) + HY * (InwardY * 0.018 * Units));
            HeldProp.SetRotation(OrthoRotation(-HX, -HY, HZ));
            HeldProp.SetDrawScale(Scale);
            HeldProp.SetDrawScale3D(vect(1.0, 0.56, 0.56));
            HeldProp.AmbientGlow = 80;
        }
        else
        {
            // Weapon-specific low-poly magazine mesh authored in real-world cm (never generic ammo pouch prop!)
            HeldProp.SetLocation(HandPos + HX * (0.075 * Units) + HY * (InwardY * 0.022 * Units));
            HeldProp.SetRotation(HandRot);
            HeldProp.SetDrawScale(Units / 100.0);
            HeldProp.SetDrawScale3D(vect(1.0, 1.0, 1.0));
            if (class'KFVRDroppedMag'.static.IsNeonWeapon(Gun)) HeldProp.AmbientGlow = 128;
            else if (class'KFVRDroppedMag'.static.IsGoldWeapon(Gun)) HeldProp.AmbientGlow = 52;
            else HeldProp.AmbientGlow = 28;
        }
        HeldProp.bHidden = False;
    }
}

function UpdateBreechRoundVisual(float Units)
{
    local StaticMesh SM;
    local plane Bounds;
    local vector GX, GY, GZ, ActPos, RoundPos;
    local float Scale, ChamberSlide;
    if (!bBoltActionSingle || !bMagInserted || (!bBoltOpenForLoad && ActionTravel <= 0.05) || Rig == None || Rig.Visual == None)
    {
        if (BreechRoundProp != None) BreechRoundProp.bHidden = True;
        return;
    }
    if (BreechRoundProp == None && !bBreechRoundInit)
    {
        bBreechRoundInit = True;
        SM = StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.winchester_shell", class'StaticMesh', True));
        if (SM != None)
        {
            BreechRoundProp = Spawn(class'KFVRTraderProp', self);
            if (BreechRoundProp != None)
            {
                BreechRoundProp.SetupMesh(SM, 1.0, True);
                BreechRoundProp.SetDrawScale(1.0);
                Bounds = BreechRoundProp.GetRenderBoundingSphere();
                BreechRoundRadius = FMax(0.1, Bounds.W);
            }
        }
    }
    if (BreechRoundProp != None)
    {
        GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
        ActPos = Rig.Visual.GenActionRest();
        // Visibly seat the loaded .50 BMG cartridge inside the open M99 breech; slides forward into
        // the chamber as the player pushes the bolt forward!
        ChamberSlide = (1.0 - FClamp(ActionTravel, 0.0, 1.0)) * 0.060;
        // Tuck slim .50 BMG cartridge dead-center inside the open M99 breech so nothing protrudes from the receiver!
        RoundPos = ActPos + GX * ((0.004 + ChamberSlide) * Units) - GZ * (0.005 * Units);
        Scale = FClamp((0.044 * Units) / FMax(0.1, BreechRoundRadius), 0.20, 2.15);
        BreechRoundProp.SetLocation(RoundPos);
        BreechRoundProp.SetRotation(OrthoRotation(-GX, -GY, GZ));
        BreechRoundProp.SetDrawScale(Scale);
        BreechRoundProp.SetDrawScale3D(vect(1.0, 0.54, 0.54));
        BreechRoundProp.AmbientGlow = 75;
        BreechRoundProp.bHidden = False;
    }
}

function Update(float RealDelta)
{
    local vector OffPos, GunPos, MagWell, HeldPos, ChestPos, RelHand, RenderMagPos;
    local rotator OffRot, GunRot, RenderMagRot;
    local float Units, DistWell, DistChest, DistAct, GuideAlpha, PullM, TravelM, ActRad, SeatRad, PumpPerpM;
    local bool bGrip, bUseBoneMag, bNeedsBoltPull, bOnPumpNow;

    if (Rig == None || Gun == None || Rig.Gun != Gun || Rig.Visual == None || Rig.bHolstered)
    {
        bHoldingMag = False; bPullingSeatedMag = False; bActionHeld = False; bActionPalmValid = False;
        bPumpLatched = False; bPumpAnchorValid = False;
        UpdateHeldFallbackProp(False, vect(0,0,0), rot(0,0,0), 50.0);
        UpdateBreechRoundVisual(50.0);
        return;
    }

    // Refresh action-rack flag once visual bone discovery settles
    if (!bHasActionRack && Rig.Visual.bGenActionFound)
        bHasActionRack = NeedsActionRackOnEmpty(Gun, True);

    ReconcileShots();
    Units = Rig.Tracking.UnitsPerMetre;
    if (MagFlickSeatCooldown > 0.0) MagFlickSeatCooldown = FMax(0.0, MagFlickSeatCooldown - RealDelta);
    UpdateTumblingEjectedMag(RealDelta, Units);
    GunPos = Rig.DominantHandPosition();
    GunRot = Rig.DominantHandRotation();
    OffPos = Rig.OffhandPosition();
    OffRot = Rig.OffhandRotation();
    MagWell = BreechLoadTarget(Units);
    ActRad = 0.125 * Units;
    if (!bNeedsRack && !bBoltActionSingle && !bBoltActionRepeater && !bCrossbowDraw) ActRad = 0.090 * Units;
    ChestPos = Rig.ChestAmmoPosition();
    bGrip = Rig.OffhandTracked() && (Rig.OffhandGrip() > 0.65);

    if (!Rig.OffhandTracked())
    {
        bHoldingMag = False; bPullingSeatedMag = False; bActionHeld = False;
        bPumpLatched = False; bPumpAnchorValid = False;
        if (ShouldHoldPumpLockOpen(bPumpActionMag, bEmptyBoltLocked, bNeedsRack))
            ActionTravel = 0.85;
    }
    else
    {
        // 1. Grabbing bolt/drawstring, fresh magazine from chest pouch, or seated magazine (never while holding foregrip!)
        if (!Rig.bSupportHeld && !bHoldingMag && !bPullingSeatedMag && !bActionHeld && bGrip && !bGripPrev)
        {
            DistChest = VSize(OffPos - ChestPos);
            DistAct = DistanceToActionHandle(OffPos, Units);
            DistWell = DistanceToMagBody(OffPos, Units);
            bNeedsBoltPull = !bPumpActionMag && (bNeedsRack || (bBoltActionSingle && !bChambered)
                || (bBoltActionRepeater && !bChambered && bMagInserted)
                || (bCrossbowDraw && !bStringCocked)
                || (bHasActionRack && bMagInserted && !IsOpenBoltRifle(Gun)));

            if (bNeedsBoltPull && DistAct < ActRad && (bMagInserted || bBoltActionSingle || bCrossbowDraw))
            {
                // Physically grab the bolt knob / full drawstring / right-side charging handle!
                RelHand = (OffPos - GunPos) << GunRot;
                bActionHeld = True;
                bPullSoundPlayed = False;
                ActionStartX = RelHand.X;
                if (bBoltOpenForLoad) ActionTravel = 1.0;
                else if (bNeedsRack && Gun.IsA('M14EBRBattleRifle')) ActionTravel = 0.78;
                else ActionTravel = 0.0;
                MaxActionTravel = 0.0;
                // Only play pull-back sound immediately on non-bolt weapons (bolt actions play crisp
                // pull-back ONCE when pulling rearward and push-forward ONCE when locking forward!).
                if (!bBoltActionSingle && !bBoltActionRepeater)
                {
                    PlayFoley(SndBoltBack, 0.72);
                    bPullSoundPlayed = True;
                }
                if (Rig.bCfgLeftHanded) Rig.PulseRight(0.22, 16); else Rig.PulseLeft(0.22, 16);
            }
            else if (DistChest < Rig.GetSlotRadius(7) * Units && ReserveRounds() > 0 && (!bCrossbowDraw || bStringCocked))
            {
                // Grab fresh magazine/round/arrow from chest pouch!
                bHoldingMag = True;
                bHeldMagFresh = True;
                HeldMagRounds = Min(Gun.MagCapacity, Gun.AmmoAmount(0));
                if (Rig.bCfgLeftHanded) Rig.PulseRight(0.20, 14); else Rig.PulseLeft(0.20, 14);
            }
            else if (bMagInserted && !bSingleNoEject && !bBoltActionSingle && !bCrossbowDraw
                && DistWell < (0.095 + float(IsPaddleMagRelease(Gun)) * 0.015) * Units
                && !ForegripClaimsGrab(OffPos, DistWell, Units))
            {
                // Physically grab seated magazine (works even on a full mag, anywhere along AK banana mag!)
                bPullingSeatedMag = True;
                MagPullOrigin = OffPos;
                if (Rig.bCfgLeftHanded) Rig.PulseRight(0.18, 14); else Rig.PulseLeft(0.18, 14);
            }
        }

        // 2. Pulling a seated magazine physically out of the magwell (snappy 6.5cm on AK-47, 8.5cm on others!)
        if (bPullingSeatedMag)
        {
            if (!bGrip || Rig.bSupportHeld)
            {
                bPullingSeatedMag = False;
            }
            else if (VSize(OffPos - MagPullOrigin) > (0.085 - float(IsPaddleMagRelease(Gun)) * 0.020) * Units)
            {
                HeldMagRounds = Max(0, Gun.MagAmmoRemaining - 1);
                // Pass bPulledIntoHand=True so pulling a seated magazine into your hand NEVER spawns a floor drop;
                // the physical floor magazine only spawns if/when the player drops the pulled magazine!
                bHoldingMag = True;
                bHeldMagFresh = False;
                bPullingSeatedMag = False;
                EjectSeatedMagazine(False, True);
                bHoldingMag = True;
                bHeldMagFresh = False;
            }
        }

        // 3. Holding a detached or fresh magazine -> knock out seated AK/rifle mag via mag-flick,
        // or insert physically into the open magwell/breech/bolt-rail!
        if (bHoldingMag)
        {
            HeldPos = HeldMagWorldPos(OffPos, OffRot, Units);
            DistWell = DistanceToLoadWell(HeldPos, MagWell, Units);
            SeatRad = 0.072 * Units;
            if (bBoltActionSingle) SeatRad = 0.082 * Units;
            else if (bCrossbowDraw) SeatRad = 0.110 * Units;
            if (!bGrip)
            {
                // Released magazine outside magwell: stow silently if near chest pouch, otherwise drop physically to ground!
                if (VSize(OffPos - ChestPos) >= 0.24 * Units && !bBoltActionSingle && !bCrossbowDraw && Rig.Visual != None)
                {
                    class'KFVRDroppedMag'.static.SpawnForVisual(self, Rig.Visual,
                        HeldPos, OffRot, -vect(0, 0, 0.55) * Units, Units, False, False);
                }
                bHoldingMag = False;
                bHeldMagFresh = False;
            }
            else if (bMagInserted && !bSingleNoEject && !bBoltActionSingle && !bCrossbowDraw
                && CanMagFlickKnockout(bMagInserted, bHeldMagFresh, DistanceToMagBody(HeldPos, Units), 0.115 * Units))
            {
                // Tactical mag-flick reload on ALL magazine rifles & SMGs: bumping the seated
                // magazine with a fresh magazine knocks the old mag tumbling out, then opens
                // the magwell cleanly after 0.22s!
                EjectSeatedMagazine(True);
                MagFlickSeatCooldown = 0.22;
            }
            else if (DistWell < SeatRad && MagFlickSeatCooldown <= 0.0)
            {
                if (bBoltActionSingle)
                {
                    if (bBoltOpenForLoad && !bMagInserted)
                        SeatMagazine(True, 1);
                }
                else if (bCrossbowDraw)
                {
                    if (bStringCocked && !bMagInserted)
                        SeatMagazine(True, 1);
                }
                else if (!bMagInserted)
                {
                    SeatMagazine(bHeldMagFresh, HeldMagRounds);
                }
            }
        }

        // 4. Physically pumping HSG-1 forend (sticky 2H pump + empty bolt-lock manual reset),
        //    OR pulling/pushing rifle bolt, Crossbow drawstring, or charging handle!
        if (bPumpActionMag)
        {
            bActionHeld = False;
            if ((bNeedsRack || bEmptyBoltLocked) && !bHoldingMag && !bPullingSeatedMag)
            {
                RelHand = (OffPos - GunPos) << GunRot;
                PumpPerpM = Sqrt(RelHand.Y * RelHand.Y + RelHand.Z * RelHand.Z) / Units;
                bOnPumpNow = class'KFVRChamberReload'.static.ShouldKeepPumpLatched(bPumpLatched, Rig.bSupportHeld, Rig.OffhandGrip(), PumpPerpM, RelHand.X / Units);
                bPumpLatched = bOnPumpNow;

                if (bEmptyBoltLocked)
                {
                    if (CanPushPumpToCloseBolt(bPumpActionMag, bEmptyBoltLocked, bMagInserted, Gun.MagAmmoRemaining))
                    {
                        if (bOnPumpNow)
                        {
                            if (!bPumpAnchorValid)
                            {
                                bPumpAnchorValid = True;
                                PumpRearX = RelHand.X;
                            }
                            if (RelHand.X < PumpRearX) PumpRearX = RelHand.X;
                            ActionTravel = FClamp(0.85 * (1.0 - ((RelHand.X - PumpRearX) / Units) / 0.050), 0.0, 0.85);
                            if ((RelHand.X - PumpRearX) >= 0.038 * Units)
                                CompleteRack();
                        }
                        else
                        {
                            bPumpAnchorValid = False;
                            // NEVER auto-close empty-locked bolt: stays visibly locked open until Reload (B) or manual forward reset!
                            ActionTravel = 0.85;
                        }
                    }
                    else
                    {
                        bPumpAnchorValid = False;
                        ActionTravel = 0.85;
                    }
                }
                else if (bMagInserted && Gun.MagAmmoRemaining > 0)
                {
                    // Normal between-shot HSG-1 pump: pull rearward >= 5.8cm (KSG_Pullback) -> push forward >= 4.0cm (KSG_Pullfwd)!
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
                            ActionTravel = FClamp(((PumpStartX - RelHand.X) / Units) / 0.072, 0.0, 1.0);
                            if ((PumpStartX - RelHand.X) >= 0.058 * Units)
                            {
                                bPumpPulled = True;
                                PumpRearX = RelHand.X;
                                ActionTravel = 1.0;
                                PlayFoley(SndBoltBack, 0.92);
                                Rig.PulseLeft(0.34, 20); Rig.PulseRight(0.26, 16);
                            }
                        }
                        else
                        {
                            if (RelHand.X < PumpRearX) PumpRearX = RelHand.X;
                            ActionTravel = FClamp(1.0 - ((RelHand.X - PumpRearX) / Units) / 0.055, 0.0, 1.0);
                            if ((RelHand.X - PumpRearX) >= 0.040 * Units)
                                CompleteRack();
                        }
                    }
                    else
                    {
                        bPumpAnchorValid = False;
                        if (bPumpPulled)
                        {
                            // Releasing grip after full rearward pull springs forend forward & chambers next shell!
                            CompleteRack();
                        }
                        else
                        {
                            ActionTravel = FMax(0.0, ActionTravel - RealDelta * 10.0);
                        }
                    }
                }
                else
                {
                    bPumpAnchorValid = False;
                    ActionTravel = FMax(0.0, ActionTravel - RealDelta * 10.0);
                }
            }
            else if (ShouldHoldPumpLockOpen(bPumpActionMag, bEmptyBoltLocked, bNeedsRack))
            {
                bPumpLatched = False; bPumpAnchorValid = False;
                ActionTravel = 0.85;
            }
            else
            {
                bPumpLatched = False; bPumpAnchorValid = False; bPumpPulled = False;
                ActionTravel = FMax(0.0, ActionTravel - RealDelta * 12.0);
            }
        }
        else if (bActionHeld)
        {
            RelHand = (OffPos - GunPos) << GunRot;
            TravelM = 0.075;
            if (bCrossbowDraw) TravelM = 0.13;
            else if (bBoltActionSingle) TravelM = 0.095;

            if (bCrossbowDraw)
            {
                // Crossbow: physically pull drawstring rearward until it locks into the trigger catch!
                PullM = (ActionStartX - RelHand.X) / Units;
                ActionTravel = ComputeActionPullFraction(PullM, TravelM);
                MaxActionTravel = FMax(MaxActionTravel, ActionTravel);
                if (ShouldCompleteRack(MaxActionTravel, !bGrip))
                {
                    bStringCocked = True;
                    bActionHeld = False;
                    ActionTravel = 1.0;
                    PlayFoley(SndBoltFwd, 0.88);
                    Rig.PulseLeft(0.40, 24); Rig.PulseRight(0.32, 20);
                }
                else if (!bGrip)
                {
                    bActionHeld = False;
                    ActionTravel = 0.0;
                }
            }
            else if ((bBoltActionSingle || bBoltActionRepeater) && bBoltOpenForLoad && bMagInserted)
            {
                // M99 & Single Piston Longmusket: push bolt FORWARD into locked position!
                // Re-anchor ActionStartX at the rear-most point if player continues pulling slightly before pushing.
                if (RelHand.X < ActionStartX) ActionStartX = RelHand.X;
                PullM = (RelHand.X - ActionStartX) / Units;
                ActionTravel = 1.0 - ComputeActionPullFraction(PullM, TravelM);
                BoltLift = FClamp(0.35 + ActionTravel * 0.65, 0.0, 1.0);
                MaxActionTravel = FMax(MaxActionTravel, 1.0 - ActionTravel);
                if (ShouldCompleteRack(MaxActionTravel, !bGrip))
                {
                    CompleteRack();
                }
                else if (!bGrip)
                {
                    bActionHeld = False;
                    ActionTravel = 1.0;
                    BoltLift = 1.0;
                }
            }
            else if (bBoltActionSingle && bBoltOpenForLoad && !bMagInserted)
            {
                // Empty M99 breech already opened: stay smoothly held open until player releases to grab .50 BMG!
                ActionTravel = 1.0;
                BoltLift = 1.0;
                if (!bGrip) bActionHeld = False;
            }
            else
            {
                PullM = (ActionStartX - RelHand.X) / Units;
                if (bNeedsRack && Gun.IsA('M14EBRBattleRifle'))
                {
                    ActionTravel = FClamp(0.78 + ComputeActionPullFraction(PullM, 0.045) * 0.22, 0.78, 1.0);
                    MaxActionTravel = FMax(MaxActionTravel, ComputeActionPullFraction(PullM, 0.045));
                }
                else
                {
                    ActionTravel = ComputeActionPullFraction(PullM, TravelM);
                    MaxActionTravel = FMax(MaxActionTravel, ActionTravel);
                }
                if (bBoltActionSingle || bBoltActionRepeater)
                {
                    BoltLift = FClamp(0.45 + ActionTravel * 0.55, 0.0, 1.0);
                    if (!bPullSoundPlayed && ActionTravel >= 0.25)
                    {
                        bPullSoundPlayed = True;
                        PlayFoley(SndBoltBack, 0.86);
                    }
                }
                if ((bBoltActionSingle || bBoltActionRepeater) && !bBoltOpenForLoad)
                {
                    if (ShouldCompleteRack(MaxActionTravel, !bGrip))
                    {
                        bBoltOpenForLoad = True;
                        ActionTravel = 1.0;
                        BoltLift = 1.0;
                        if (!bPullSoundPlayed)
                        {
                            bPullSoundPlayed = True;
                            PlayFoley(SndBoltBack, 0.86);
                        }
                        Rig.PulseLeft(0.34, 22); Rig.PulseRight(0.26, 18);
                        // Keep hand latched on the bolt handle while Grip stays held so the player can
                        // immediately push the bolt forward in ONE continuous motion (no re-grabbing required!).
                        if (bGrip)
                        {
                            ActionStartX = RelHand.X;
                            MaxActionTravel = 0.0;
                        }
                        else
                        {
                            bActionHeld = False;
                        }
                    }
                    else if (!bGrip)
                    {
                        bActionHeld = False;
                        ActionTravel = 0.0;
                        BoltLift = 0.0;
                    }
                }
                else if (ShouldCompleteRack(MaxActionTravel, !bGrip))
                {
                    CompleteRack();
                }
                else if (!bGrip)
                {
                    bActionHeld = False;
                    ActionTravel = 0.0;
                }
            }
        }
        else if (bCrossbowDraw)
        {
            if (bStringCocked) ActionTravel = 1.0;
            else ActionTravel = FMax(0.0, ActionTravel - RealDelta * 14.0);
        }
        else if (bBoltOpenForLoad)
        {
            ActionTravel = 1.0;
            BoltLift = 1.0;
        }
        else if (bNeedsRack && Gun.IsA('M14EBRBattleRifle'))
        {
            // M14 EBR bolt visibly locks back when empty until racked!
            ActionTravel = 0.82;
            BoltLift = 0.0;
        }
        else
        {
            ActionTravel = FMax(0.0, ActionTravel - RealDelta * 12.0);
            BoltLift = FMax(0.0, BoltLift - RealDelta * 12.0);
        }
    }
    bGripPrev = bGrip;
    // Action-hero 1-handed pistol slide rack against body/chest/hip (for GoldenDeagle & other universal pistols)!
    if (bMagInserted && bNeedsRack && !bActionHeld && Rig.IsOneHandPistol(Gun) && Gun.MagAmmoRemaining > 0)
    {
        if (class'KFVRManualReload'.static.IsNearBodyRackZone(GunPos, Rig.Tracking.HeadPosition, Rig.GetTorsoRotation(), Units))
        {
            if (!bBodyRackLatched) { bBodyRackLatched = True; BodyRackAnchor = GunPos; }
            else if (Abs(((GunPos - BodyRackAnchor) dot vector(GunRot)) / Units) >= 0.065)
            {
                bBodyRackLatched = False;
                PlayFoley(SndBoltBack, 1.10);
                CompleteRack();
            }
        }
        else bBodyRackLatched = False;
    }
    else bBodyRackLatched = False;

    UpdateActionHandPose(Units);

    // 5. Render the weapon's REAL 3D magazine/action bones (subtle close-range guide near magwell!)
    RenderMagPos = OffPos;
    RenderMagRot = OffRot;
    GuideAlpha = 0.0;
    if (bHoldingMag)
    {
        HeldPos = HeldMagWorldPos(OffPos, OffRot, Units);
        DistWell = DistanceToLoadWell(HeldPos, MagWell, Units);
        if (DistWell < 0.115 * Units)
        {
            GuideAlpha = FClamp(1.0 - (DistWell / (0.115 * Units)), 0.0, 0.72);
            RenderMagPos = OffPos + (MagWell - HeldPos) * (GuideAlpha * 0.28);
            RenderMagRot = class'KFVRBodyIKMath'.static.LerpRotator(OffRot, Rig.Visual.Rotation, GuideAlpha * 0.65);
        }
    }

    bUseBoneMag = (Rig.Visual.bGenMagFound && Rig.Visual.bGenMagCalibrated && !bBoltActionSingle);
    if (bUseBoneMag || (Rig.Visual.bGenActionFound && Rig.Visual.bGenActionCalibrated))
        Rig.Visual.PoseGenericReload(bMagInserted, bHoldingMag && bUseBoneMag && !bMagInserted, RenderMagPos, RenderMagRot, ActionTravel, BoltLift, Rig.bCfgLeftHanded, GuideAlpha, IsOpenBoltRifle(Gun) && bNeedsRack);
    // When holding a fresh mag while the old mag is STILL seated (e.g. AK tactical mag-flick!),
    // keep the seated gun's bone magazine visually IN the rifle and show a 2nd held magazine prop in your offhand!
    UpdateHeldFallbackProp(bHoldingMag && (!bUseBoneMag || bMagInserted), RenderMagPos, RenderMagRot, Units);
    UpdateBreechRoundVisual(Units);
}

function ClearPose()
{
    bHoldingMag = False; bPullingSeatedMag = False; bActionHeld = False; bActionPalmValid = False; bMagPullPalmValid = False;
    bPumpLatched = False; bPumpAnchorValid = False;
    if (ShouldHoldPumpLockOpen(bPumpActionMag, bEmptyBoltLocked, bNeedsRack)) ActionTravel = 0.85;
    else ActionTravel = 0.0;
    MagFlickSeatCooldown = 0.0; EjectedMagTimer = 0.0;
    if (Rig != None && Rig.Visual != None) Rig.Visual.ClearGenericPhysicalPose();
    UpdateHeldFallbackProp(False, vect(0,0,0), rot(0,0,0), 50.0);
    if (BreechRoundProp != None) BreechRoundProp.bHidden = True;
    if (EjectedMagProp != None) EjectedMagProp.bHidden = True;
    if (EjectedRealMag != None) EjectedRealMag.bHidden = True;
}

function Destroyed()
{
    ClearPose();
    if (HeldProp != None) { HeldProp.Destroy(); HeldProp = None; }
    if (HeldRealMag != None) { HeldRealMag.Destroy(); HeldRealMag = None; }
    if (BreechRoundProp != None) { BreechRoundProp.Destroy(); BreechRoundProp = None; }
    if (EjectedMagProp != None) { EjectedMagProp.Destroy(); EjectedMagProp = None; }
    if (EjectedRealMag != None) { EjectedRealMag.Destroy(); EjectedRealMag = None; }
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
}
