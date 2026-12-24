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
var bool bMagInserted, bChambered, bNeedsRack, bBoltActionSingle, bBoltActionRepeater, bCrossbowDraw, bSingleNoEject, bHasActionRack;
var bool bBoltOpenForLoad, bStringCocked; // M99/Longmusket bolt pulled back, or Crossbow drawstring cocked
var bool bHoldingMag, bHeldMagFresh, bPullingSeatedMag, bActionHeld, bGripPrev, bPullSoundPlayed, bActionPalmValid;
var int LastKnownMag, HeldMagRounds, EjectCount, SeatCount, RackCount;
var float PullStartDist, ActionStartX, ActionTravel, MaxActionTravel, BoltLift;
var vector MagPullOrigin, ActionPalmWorld;
var rotator ActionPalmRotation;
var float HeldPropRadius;

// Compact visible 3D ammo prop in offhand whenever a weapon lacks a separable magazine bone
// or is still finishing its initial 4-frame bone calibration, PLUS visible seated .50 BMG
// cartridge inside the open M99 AMR breech until the bolt is pushed forward & locked!
var KFVRTraderProp HeldProp, BreechRoundProp;
var bool bHeldPropInit, bBreechRoundInit;
var float BreechRoundRadius;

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
        SndBoltBack = Sound(DynamicLoadObject("KF_ShotgunDragonsBreathSnd.TrenchGun_Pump_Back", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_ShotgunDragonsBreathSnd.TrenchGun_Pump_Forward", class'Sound', True));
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
    else if (W.IsA('SPThompsonSMG') || W.IsA('ThompsonDrumSMG'))
    {
        SndMagOut = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_DrumMag_A", class'Sound', True));
        SndMagIn = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_DrumMag_B", class'Sound', True));
        SndBoltFwd = Sound(DynamicLoadObject("KF_SP_ThompsonSnd.KFO_SP_Thompson_Bolt_B", class'Sound', True));
    }

    // Crisp authentic fallbacks so no weapon is ever silent!
    if (SndMagOut == None) SndMagOut = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Mag_Eject", class'Sound', True));
    if (SndMagIn == None) SndMagIn = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Mag_Insert", class'Sound', True));
    if (SndBoltBack == None) SndBoltBack = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Bolt_Back", class'Sound', True));
    if (SndBoltFwd == None) SndBoltFwd = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Bolt_Forward", class'Sound', True));
}

function PlayFoley(Sound S, optional float Vol)
{
    if (S == None || Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return;
    if (Vol <= 0.0) Vol = 0.82;
    Rig.PC.Pawn.PlaySound(S, SLOT_Misc, Vol, , 120.0);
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
    bHasAct = (R.Visual != None && R.Visual.bGenActionFound);
    bHasActionRack = NeedsActionRackOnEmpty(W, bHasAct);
    LastKnownMag = Clamp(W.MagAmmoRemaining, 0, Max(1, W.MagCapacity));
    bMagInserted = (LastKnownMag > 0) || (!bSingleNoEject && !bBoltActionSingle && !bCrossbowDraw);
    bChambered = (LastKnownMag > 0);
    bStringCocked = (LastKnownMag > 0);
    bNeedsRack = (!bChambered && bMagInserted && bHasActionRack);
    bBoltOpenForLoad = False;
    bHoldingMag = False; bHeldMagFresh = False; bPullingSeatedMag = False; bActionHeld = False;
    bPullSoundPlayed = False; bActionPalmValid = False;
    HeldMagRounds = 0; ActionTravel = 0.0; MaxActionTravel = 0.0; BoltLift = 0.0;
    if (bCrossbowDraw && bStringCocked) ActionTravel = 1.0;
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

// Compute the actual rendered center of the held magazine / cartridge / crossbow bolt
// matching KFVRWeaponVisual.PoseGenericReload so insertion aligns 1:1 with the visual model!
function vector HeldMagWorldPos(vector OffPos, rotator OffRot, float Units)
{
    local vector HX, HY, HZ, P;
    local float InwardY;
    GetAxes(OffRot, HX, HY, HZ);
    InwardY = 1.0;
    if (Rig != None && Rig.bCfgLeftHanded) InwardY = -1.0;
    if (bBoltActionSingle)
        return OffPos + HX * (0.095 * Units) + HY * (InwardY * 0.018 * Units);
    P = OffPos + HX * (0.076 * Units) + HY * (InwardY * 0.024 * Units) + HZ * (0.012 * Units);
    if (Gun != None && Gun.IsA('M14EBRBattleRifle'))
        P += HZ * (0.048 * Units);
    return P;
}

// Exact live world position of the physical bolt knob / charging handle / drawstring center
// (shifted from bone root onto the right-side knob and tracking rearward with ActionTravel!).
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
        return ActPos + GY * (0.048 * Units) - GX * ((0.014 + ActionTravel * 0.078) * Units) + GZ * (BoltLift * 0.028 * Units);
    if (Gun != None && Gun.IsA('M14EBRBattleRifle'))
        return ActPos + GY * (0.032 * Units) - GX * (ActionTravel * 0.078 * Units);
    return ActPos - GX * (ActionTravel * 0.078 * Units);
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

// Compute a clean physical grasp pose on the right-side bolt handle / charging handle / drawstring!
function UpdateActionHandPose(float Units)
{
    local vector HandlePos, GX, GY, GZ, PX, PY, PZ;
    local float HandSign;
    if (!bActionHeld || Rig == None || Rig.Visual == None)
    {
        bActionPalmValid = False;
        return;
    }
    GetAxes(Rig.DominantHandRotation(), GX, GY, GZ);
    HandlePos = ActionHandleWorld(Units);
    if (bCrossbowDraw)
    {
        // Hook fingers over drawstring: hand stays laterally where the player grabbed along the string!
        ActionPalmWorld = HandlePos + GY * FClamp(((Rig.OffhandPosition() - HandlePos) dot GY), -0.22 * Units, 0.22 * Units)
            - GX * (0.045 * Units) + GZ * (0.022 * Units);
        PX = Normal(GX * 0.85 - GZ * 0.52);
        PY = GY;
        PZ = Normal(PX cross PY);
        ActionPalmRotation = OrthoRotation(PX, PY, PZ);
        bActionPalmValid = True;
        return;
    }
    // Bolt-action knob (Longmusket / M99) & M14 right-side charging handle:
    // Reach cleanly from the right/top so curled fingers pinch the bolt knob directly!
    HandSign = 1.0;
    if (Rig.bCfgLeftHanded) HandSign = -1.0;
    PX = Normal(GX * 0.48 - GY * (HandSign * 0.78) - GZ * 0.38);
    PZ = Normal(GZ * 0.88 + GX * 0.35);
    PY = Normal(PZ cross PX);
    PZ = Normal(PX cross PY);
    ActionPalmWorld = HandlePos - PX * (0.072 * Units) + GY * (0.014 * Units) + GZ * (0.012 * Units);
    ActionPalmRotation = OrthoRotation(PX, PY, PZ);
    bActionPalmValid = True;
}

function bool ReservesOffhand()
{
    local vector OffPos, MagPos, ChestPos, SupPos;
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
    if (ReserveRounds() > 0 && VSize(OffPos - ChestPos) < 0.22 * Units) return True;
    bPriorityRack = bNeedsRack || (bBoltActionSingle && !bChambered)
        || (bBoltActionRepeater && !bChambered && bMagInserted)
        || (bCrossbowDraw && !bStringCocked);
    if ((bPriorityRack || (Gun.IsA('M14EBRBattleRifle') && bMagInserted)) && Rig.Visual != None)
    {
        ActRad = 0.110 * Units;
        if (bCrossbowDraw && !bStringCocked) ActRad = 0.125 * Units;
        else if (Gun.IsA('M14EBRBattleRifle') && !bNeedsRack) ActRad = 0.085 * Units;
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
    if (bMagInserted && !bSingleNoEject && !bBoltActionSingle && !bCrossbowDraw
        && Rig.Visual != None && Gun.MagAmmoRemaining < Gun.MagCapacity)
    {
        MagPos = Rig.Visual.GenMagRest();
        DistWell = VSize(OffPos - MagPos);
        if (DistWell < 0.075 * Units)
        {
            if (Rig.Visual.bGenericOffhandSupport)
            {
                SupPos = Rig.DominantHandPosition() + (((Rig.Visual.SupportLocal - Rig.Visual.PalmLocal) * (Units / Rig.Visual.ModelUnitsPerMetre)) >> Rig.DominantHandRotation());
                DistSup = VSize(OffPos - SupPos);
                if (DistSup < DistWell + 0.03 * Units) return False;
            }
            return True;
        }
    }
    return False;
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
    if (bMagInserted && bNeedsRack && Gun.MagAmmoRemaining > 0)
    {
        CompleteRack();
        return True;
    }
    if (bSingleNoEject) return False;
    // 2. Otherwise B drops the magazine out of the magwell!
    if (bMagInserted)
    {
        bMagInserted = False;
        bHoldingMag = False;
        bPullingSeatedMag = False;
        // Preserve +1 round in chamber on tactical reload!
        if (Gun.MagAmmoRemaining > 0)
        {
            bChambered = True;
            bNeedsRack = False;
            if (Level.NetMode != NM_Client) Gun.MagAmmoRemaining = 1;
        }
        else
        {
            bChambered = False;
            bNeedsRack = bHasActionRack;
            if (Level.NetMode != NM_Client) Gun.MagAmmoRemaining = 0;
        }
        LastKnownMag = Gun.MagAmmoRemaining;
        // Sync rig's generic shot watcher immediately so dropping MagAmmoRemaining on eject NEVER fakes a gunshot!
        Rig.LastMagAmmo = Gun.MagAmmoRemaining;
        Rig.LastTotalAmmo = Gun.AmmoAmount(0);
        EjectCount++;
        PlayFoley(SndMagOut, 0.84);
        Rig.PulseRight(0.32, 22);
        return True;
    }
    return False;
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
        if (Level.NetMode != NM_Client) Gun.MagAmmoRemaining = Min(1, Total);
        else Gun.ReloadMeNow();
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
        if (Level.NetMode != NM_Client) Gun.MagAmmoRemaining = Min(1, Total);
        else Gun.ReloadMeNow();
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
        if (Level.NetMode != NM_Client)
        {
            Gun.MagAmmoRemaining = DesiredLoaded;
            Gun.bIsReloading = False;
            Gun.ClientState = WS_ReadyToFire;
        }
        else
        {
            Gun.ReloadMeNow();
        }
        Rig.ReloadCount++;
    }
    else
    {
        if (Level.NetMode != NM_Client)
            Gun.MagAmmoRemaining = Clamp(PartialRounds, 0, Min(Gun.MagCapacity, Total));
    }

    LastKnownMag = Gun.MagAmmoRemaining;
    Rig.LastMagAmmo = Gun.MagAmmoRemaining;
    Rig.LastTotalAmmo = Gun.AmmoAmount(0);
    if (!bChambered)
    {
        if (bHasActionRack && Gun.MagAmmoRemaining > 0)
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
    ActionTravel = 0.0;
    MaxActionTravel = 0.0;
    BoltLift = 0.0;
    RackCount++;
    if (bMagInserted && Gun.MagAmmoRemaining > 0)
    {
        bChambered = True;
        bNeedsRack = False;
        if (bBoltActionSingle) Rig.ReloadCount++;
    }
    PlayFoley(SndBoltFwd, 0.88);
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
    local vector HX, HY, HZ;
    local float InwardY, Scale;
    if (!bShow)
    {
        if (HeldProp != None) HeldProp.bHidden = True;
        return;
    }
    if (HeldProp == None && !bHeldPropInit)
    {
        bHeldPropInit = True;
        if (bBoltActionSingle)
            SM = StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.winchester_shell", class'StaticMesh', True));
        if (SM == None)
            SM = StaticMesh(DynamicLoadObject(class'KFVRAmmoSupplyProfile'.static.NativeMeshPath(), class'StaticMesh', True));
        if (SM != None)
        {
            HeldProp = Spawn(class'KFVRTraderProp', self);
            if (HeldProp != None)
            {
                HeldProp.SetupMesh(SM, 1.0, True);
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
            // Real 13.8 cm .50 BMG brass cartridge held nose-forward in fingertips!
            Scale = FClamp((0.069 * Units) / FMax(0.1, HeldPropRadius), 0.35, 5.0);
            HeldProp.SetLocation(HandPos + HX * (0.095 * Units) + HY * (InwardY * 0.018 * Units));
            HeldProp.SetRotation(OrthoRotation(-HX, -HY, HZ));
            HeldProp.SetDrawScale(Scale);
            HeldProp.AmbientGlow = 80;
        }
        else
        {
            HeldProp.SetLocation(HandPos + HX * (0.075 * Units) + HY * (InwardY * 0.022 * Units));
            HeldProp.SetRotation(HandRot);
            HeldProp.SetDrawScale(FClamp(Units * 0.0042, 0.14, 0.32));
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
        ChamberSlide = (1.0 - FClamp(ActionTravel, 0.0, 1.0)) * 0.075;
        RoundPos = ActPos + GX * ((0.008 + ChamberSlide) * Units) + GY * (0.006 * Units);
        Scale = FClamp((0.069 * Units) / FMax(0.1, BreechRoundRadius), 0.35, 5.0);
        BreechRoundProp.SetLocation(RoundPos);
        BreechRoundProp.SetRotation(OrthoRotation(-GX, -GY, GZ));
        BreechRoundProp.SetDrawScale(Scale);
        BreechRoundProp.AmbientGlow = 85;
        BreechRoundProp.bHidden = False;
    }
}

function Update(float RealDelta)
{
    local vector OffPos, GunPos, MagWell, HeldPos, ChestPos, RelHand, RenderMagPos;
    local rotator OffRot, GunRot, RenderMagRot;
    local float Units, DistWell, DistChest, DistAct, GuideAlpha, PullM, TravelM, ActRad, SeatRad;
    local bool bGrip, bUseBoneMag, bNeedsBoltPull;

    if (Rig == None || Gun == None || Rig.Gun != Gun || Rig.Visual == None || Rig.bHolstered)
    {
        bHoldingMag = False; bPullingSeatedMag = False; bActionHeld = False; bActionPalmValid = False;
        UpdateHeldFallbackProp(False, vect(0,0,0), rot(0,0,0), 50.0);
        UpdateBreechRoundVisual(50.0);
        return;
    }

    // Refresh action-rack flag once visual bone discovery settles
    if (!bHasActionRack && Rig.Visual.bGenActionFound)
        bHasActionRack = NeedsActionRackOnEmpty(Gun, True);

    ReconcileShots();
    Units = Rig.Tracking.UnitsPerMetre;
    GunPos = Rig.DominantHandPosition();
    GunRot = Rig.DominantHandRotation();
    OffPos = Rig.OffhandPosition();
    OffRot = Rig.OffhandRotation();
    MagWell = BreechLoadTarget(Units);
    ActRad = 0.110 * Units;
    if (bCrossbowDraw && !bStringCocked) ActRad = 0.125 * Units;
    else if (Gun.IsA('M14EBRBattleRifle') && !bNeedsRack) ActRad = 0.085 * Units;
    ChestPos = Rig.ChestAmmoPosition();
    bGrip = Rig.OffhandTracked() && (Rig.OffhandGrip() > 0.65);

    if (!Rig.OffhandTracked())
    {
        bHoldingMag = False; bPullingSeatedMag = False; bActionHeld = False;
    }
    else
    {
        // 1. Grabbing bolt/drawstring, fresh magazine from chest pouch, or seated magazine (never while holding foregrip!)
        if (!Rig.bSupportHeld && !bHoldingMag && !bPullingSeatedMag && !bActionHeld && bGrip && !bGripPrev)
        {
            DistChest = VSize(OffPos - ChestPos);
            DistAct = DistanceToActionHandle(OffPos, Units);
            DistWell = VSize(OffPos - MagWell);
            bNeedsBoltPull = bNeedsRack || (bBoltActionSingle && !bChambered)
                || (bBoltActionRepeater && !bChambered && bMagInserted)
                || (bCrossbowDraw && !bStringCocked)
                || (Gun.IsA('M14EBRBattleRifle') && bMagInserted);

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
            else if (DistChest < 0.22 * Units && ReserveRounds() > 0 && (!bCrossbowDraw || bStringCocked))
            {
                // Grab fresh magazine/round/arrow from chest pouch!
                bHoldingMag = True;
                bHeldMagFresh = True;
                HeldMagRounds = Min(Gun.MagCapacity, Gun.AmmoAmount(0));
                if (Rig.bCfgLeftHanded) Rig.PulseRight(0.20, 14); else Rig.PulseLeft(0.20, 14);
            }
            else if (bMagInserted && !bSingleNoEject && !bBoltActionSingle && !bCrossbowDraw
                && Gun.MagAmmoRemaining < Gun.MagCapacity && DistWell < 0.075 * Units)
            {
                // Physically grab seated magazine to pull it out (tight zone & never overrides 2-hand foregrip!)
                bPullingSeatedMag = True;
                MagPullOrigin = OffPos;
                if (Rig.bCfgLeftHanded) Rig.PulseRight(0.16, 12); else Rig.PulseLeft(0.16, 12);
            }
        }

        // 2. Pulling a seated magazine physically out of the magwell (require deliberate 9cm pull!)
        if (bPullingSeatedMag)
        {
            if (!bGrip || Rig.bSupportHeld)
            {
                bPullingSeatedMag = False;
            }
            else if (VSize(OffPos - MagPullOrigin) > 0.09 * Units)
            {
                bPullingSeatedMag = False;
                bHoldingMag = True;
                bHeldMagFresh = False;
                HeldMagRounds = Max(0, Gun.MagAmmoRemaining - 1);
                EjectOrReleaseAction();
            }
        }

        // 3. Holding a detached or fresh magazine -> insert physically into magwell/breech/bolt-rail!
        // Measure from HeldMagWorldPos (the ACTUAL visual magazine/round center, NOT the wrist!)
        // so M14 magazines, M99 .50 BMG rounds, and Crossbow bolts insert right where they visually meet!
        if (bHoldingMag)
        {
            HeldPos = HeldMagWorldPos(OffPos, OffRot, Units);
            DistWell = DistanceToLoadWell(HeldPos, MagWell, Units);
            SeatRad = 0.072 * Units;
            if (bBoltActionSingle) SeatRad = 0.082 * Units;
            else if (bCrossbowDraw) SeatRad = 0.110 * Units;
            if (!bGrip)
            {
                // Released magazine outside magwell -> drops/returns safely to ammo ledger
                bHoldingMag = False;
                bHeldMagFresh = False;
            }
            else if (DistWell < SeatRad)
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
                else if (bHeldMagFresh && Gun.MagAmmoRemaining < Gun.MagCapacity)
                {
                    // Tactical AK/MP5/M14-style mag swap!
                    EjectOrReleaseAction();
                    SeatMagazine(True, HeldMagRounds);
                }
            }
        }

        // 4. Physically pulling/pushing the bolt, Crossbow drawstring, or charging handle!
        if (bActionHeld)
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
                // M99 & Single Piston Longmusket: physically push bolt FORWARD into locked position!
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
                        bActionHeld = False;
                        ActionTravel = 1.0;
                        BoltLift = 1.0;
                        if (!bPullSoundPlayed)
                        {
                            bPullSoundPlayed = True;
                            PlayFoley(SndBoltBack, 0.86);
                        }
                        Rig.PulseLeft(0.34, 22); Rig.PulseRight(0.26, 18);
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
    UpdateActionHandPose(Units);

    // 5. Render the weapon's REAL 3D magazine/action bones (subtle close-range guide near magwell!)
    RenderMagPos = OffPos;
    RenderMagRot = OffRot;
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
        Rig.Visual.PoseGenericReload(bMagInserted, bHoldingMag && bUseBoneMag, RenderMagPos, RenderMagRot, ActionTravel, BoltLift, Rig.bCfgLeftHanded);
    UpdateHeldFallbackProp(bHoldingMag && !bUseBoneMag, RenderMagPos, RenderMagRot, Units);
    UpdateBreechRoundVisual(Units);
}

function ClearPose()
{
    bHoldingMag = False; bPullingSeatedMag = False; bActionHeld = False; bActionPalmValid = False;
    ActionTravel = 0.0;
    if (Rig != None && Rig.Visual != None) Rig.Visual.ClearGenericPhysicalPose();
    UpdateHeldFallbackProp(False, vect(0,0,0), rot(0,0,0), 50.0);
    if (BreechRoundProp != None) BreechRoundProp.bHidden = True;
}

function Destroyed()
{
    ClearPose();
    if (HeldProp != None) { HeldProp.Destroy(); HeldProp = None; }
    if (BreechRoundProp != None) { BreechRoundProp.Destroy(); BreechRoundProp = None; }
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
}
