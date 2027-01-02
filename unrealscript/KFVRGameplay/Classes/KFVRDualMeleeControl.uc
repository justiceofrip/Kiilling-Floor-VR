// Blade & Sorcery-inspired Berserker Melee Controller:
//  1. Free shaft sliding anywhere along the weapon's real UKX handle:
//       - Dominant hand: hold Trigger + Grip to slide freely from pommel to head/guard.
//       - Offhand: squeeze Grip anywhere along the shaft for true 2-handed pivoting & dynamic sliding!
//  2. True Dual-Wielding Melee:
//       - Grab a 2nd owned melee weapon from your holster with your offhand (e.g. Katana + Machete,
//         Axe + Knife), OR buy a 2nd copy of a melee weapon in the Trader for Dual Fire Axes / Dual Katanas!
//       - Independent offhand shaft sliding (Offhand Trigger + Grip) and independent blade sweeps & gibbing.
//  3. Leverage / Center-of-Gravity Inertia (ONLY when dual-wielding heavy weapons!):
//       - Normal 1H / 2H single-weapon use stays 100% crisp 1:1 (zero rubbery drag).
//       - Dual-wielding heavy weapons (Weight >= 4.5, e.g. Fire Axe, Claymore, Dwarf Axe, Scythe):
//         choking up near the middle/CoG gives snappy agile balance with shorter reach, while gripping
//         down at the bottom pommel adds realistic rotational inertia & subtle tip-droop!
class KFVRDualMeleeControl extends Info;

var KFVRWeaponRig Rig;

// Dominant melee shaft sliding state
var KFMeleeGun LastDomGun;
var float DomGripAlong, LastDomTickAlong;
var bool bDomSliding, bDomSlidePrev;
var vector PrevDomHandPos;

// Two-handed melee shaft grip & dynamic offhand sliding (Offhand Grip locks firmly; Grip + Trigger slides!)
var bool bTwoHandedMelee, bOffShaftGripArmed, bOffShaftGripPrev, bOff2HSliding;
var float OffhandShaftAlong, LastOffShaftTickAlong, TwoHandSideSign, TwoHandGrabTime;
var vector TwoHandOffhandWorldPos, TwoHandGrabOffsetLocal;
var rotator TwoHandOffhandWorldRot;

// Dual-wield melee offhand state (either a 2nd owned melee OR a Trader-bought duplicate!)
var class<KFMeleeGun> BoughtSecondMeleeClass;
var int BoughtSecondSellValue;
var float BoughtSecondWeight;
var KFMeleeGun OffhandWeapon;      // Real owned KFMeleeGun (same as Rig.Gun when wielding Trader 2nd copy!)
var bool bOffhandIsBoughtTwin;
var bool bDualActive, bOffhandAutoArmed;
var KFVRWeaponVisual OffhandVisual;
var KFVRPhysicalMelee OffhandSwinger;
var float OffhandGripAlong, LastOffDualTickAlong;
var bool bOffDualSliding;
var vector PrevOffHandPos;
var bool bOffHolsterGripArmed, bOffHolsterGripPrev;

// Dual-wield leverage CoG smoothed orientations (ONLY active when bDualActive && Weight > 3.5!)
var rotator SmoothedDomRot, SmoothedOffRot, LastOffhandAimRot;
var bool bSmoothedDomInit, bSmoothedOffInit;
var float LastDomSpeedMul;

// Physical Hit-Stop ("Blade Bite") visual freeze on Zed contact (makes impacts meaty & stops sawing!)
var float DomHitStopUntil, OffHitStopUntil;
var vector DomHitStopPos, OffHitStopPos, LastDomPosePos, LastOffPosePos;
var rotator DomHitStopRot, OffHitStopRot, LastDomPoseRot, LastOffPoseRot;
var float DomHitStopGrip, OffHitStopGrip;

// Weapons eligible for buying a 2nd copy in Trader for true Dual Melee (Dual Fire Axes, Dual Katanas, etc.)
// ClaymoreSword is excluded: full 2H greatsword is far too large to dual-wield.
static function bool CanDualWieldMeleeClass(class<KFWeapon> WClass)
{
    if (WClass == None || !ClassIsChildOf(WClass, class'KFMeleeGun')) return False;
    if (ClassIsChildOf(WClass, class'ClaymoreSword')
        || ClassIsChildOf(WClass, class'Knife') || ClassIsChildOf(WClass, class'Chainsaw')
        || ClassIsChildOf(WClass, class'Syringe') || ClassIsChildOf(WClass, class'Welder'))
        return False;
    return True;
}

// Strict 2-Handed Melee Eligibility: ONLY long-haft / long-hilt melee weapons with physical room
// for two hands! Short 1-handed hilts (Machete, Knife, Pipe/Bat) NEVER allow 2-handing so your
// second hand can never clip through your primary hand or short grip!
static function bool CanTwoHandMeleeWeapon(class<KFWeapon> WClass)
{
    if (WClass == None || !ClassIsChildOf(WClass, class'KFMeleeGun')) return False;
    if (ClassIsChildOf(WClass, class'Machete')
        || ClassIsChildOf(WClass, class'Knife')
        || ClassIsChildOf(WClass, class'Bat')
        || ClassIsChildOf(WClass, class'Chainsaw')
        || ClassIsChildOf(WClass, class'Syringe')
        || ClassIsChildOf(WClass, class'Welder'))
        return False;
    return ClassIsChildOf(WClass, class'Axe')
        || ClassIsChildOf(WClass, class'Katana')
        || ClassIsChildOf(WClass, class'ClaymoreSword')
        || ClassIsChildOf(WClass, class'DwarfAxe')
        || ClassIsChildOf(WClass, class'Scythe');
}

// Smooth 2H shaft-pivot blend weight: zero jitter when hands are close (<7cm), smoothly ramps
// to full two-hand steering at >=15cm separation AND eases in over 90ms on grab (zero sudden snap!).
static function float ComputeTwoHandPivotBlend(float HandSepMetres, float GrabElapsedSec)
{
    local float SepW, TimeW;
    if (HandSepMetres <= 0.07) return 0.0;
    SepW = FClamp((HandSepMetres - 0.07) / 0.08, 0.0, 1.0);
    TimeW = FClamp(GrabElapsedSec / 0.09, 0.0, 1.0);
    return SepW * TimeW;
}

static function float ClampMeleeSlide(float Val, float MinAlong, float MaxAlong)
{
    if (MinAlong > MaxAlong) return MinAlong;
    return FClamp(Val, MinAlong, MaxAlong);
}

// Pure testable leverage angular follow rate (rad/s; 0.0 = instant 1:1 tracking):
//  - Normal 1H / 2H single-weapon use: ALWAYS 0.0 (zero lag / zero jank!).
//  - Dual-wielding light blades (Weight <= 3.5: Knife, Machete, Katana, Bat): ALWAYS 0.0 (razor snappy!).
//  - Dual-wielding heavy weapons (Weight >= 4.5: Fire Axe, Claymore, Dwarf Axe, Scythe):
//      Choked up within 8 cm of Center of Gravity -> 0.0 (balanced, crisp, less reach!).
//      Held down at the pommel (30-50 cm from CoG) -> weighted angular inertia (6.8..22.0/s)!
static function float ComputeDualMeleeFollowRate(float WeaponWeight, float GripAlongModel, float CoGModel, float ModelUPM, bool bDualWielding)
{
    local float LeverM, ExcessW, T;
    if (!bDualWielding || WeaponWeight <= 3.5 || ModelUPM < 1.0) return 0.0;
    LeverM = Abs(GripAlongModel - CoGModel) / ModelUPM;
    if (LeverM <= 0.08) return 0.0;
    ExcessW = FClamp((WeaponWeight - 3.5) / 2.5, 0.25, 1.25);
    T = FClamp((LeverM - 0.08) / 0.36, 0.0, 1.0);
    return FClamp(24.0 - T * ExcessW * 17.2, 6.8, 24.0);
}

// Subtle realistic gravity tip-sag (degrees) ONLY when holding a heavy weapon away from CoG in dual-wield!
static function float ComputeDualMeleeTipSagDeg(float WeaponWeight, float GripAlongModel, float CoGModel, float ModelUPM, bool bDualWielding)
{
    local float LeverM, ExcessW, T;
    if (!bDualWielding || WeaponWeight <= 3.5 || ModelUPM < 1.0) return 0.0;
    LeverM = Abs(GripAlongModel - CoGModel) / ModelUPM;
    if (LeverM <= 0.08) return 0.0;
    ExcessW = FClamp((WeaponWeight - 3.5) / 2.5, 0.25, 1.25);
    T = FClamp((LeverM - 0.08) / 0.36, 0.0, 1.0);
    return FClamp(T * ExcessW * 10.5, 0.0, 11.5);
}

// Shortest signed projection along infinite line A + t*Dir, clamped to [MinT, MaxT]
static function float ProjectPointAlongLine(vector Pt, vector LineOrigin, vector LineDir, float MinT, float MaxT)
{
    return FClamp((Pt - LineOrigin) dot LineDir, MinT, MaxT);
}

function PulseDom(float Amp, int Ms)
{
    if (Rig == None) return;
    if (Rig.bCfgLeftHanded) Rig.PulseLeft(Amp, Ms);
    else Rig.PulseRight(Amp, Ms);
}

function PulseOff(float Amp, int Ms)
{
    if (Rig == None) return;
    if (Rig.bCfgLeftHanded) Rig.PulseRight(Amp, Ms);
    else Rig.PulseLeft(Amp, Ms);
}

function bool HasBoughtSecondCopyOf(class<KFWeapon> WClass)
{
    return BoughtSecondMeleeClass != None && WClass != None && ClassIsChildOf(WClass, BoughtSecondMeleeClass);
}

function bool IsHoldingOffhandMelee()
{
    return bDualActive && OffhandWeapon != None && OffhandVisual != None && !OffhandVisual.bHidden;
}

function bool IsHoldingOffhandWeapon(KFWeapon W)
{
    return bDualActive && !bOffhandIsBoughtTwin && OffhandWeapon != None && OffhandWeapon == W;
}

function bool ReservesOffhand()
{
    return bTwoHandedMelee || bDualActive;
}

function ClearBoughtSecondCopy()
{
    if (bOffhandIsBoughtTwin) StowOffhandMelee();
    BoughtSecondMeleeClass = None;
    BoughtSecondSellValue = 0;
    BoughtSecondWeight = 0.0;
}

function TriggerHitStop(bool bIsOffhand, float DurationSec)
{
    local float RealDur;
    RealDur = FClamp(DurationSec, 0.015, 0.085) * FClamp(Level.TimeDilation, 0.25, 1.0);
    if (bIsOffhand)
    {
        OffHitStopUntil = Level.TimeSeconds + RealDur;
        OffHitStopPos = LastOffPosePos;
        OffHitStopRot = LastOffPoseRot;
        OffHitStopGrip = OffhandGripAlong;
    }
    else
    {
        DomHitStopUntil = Level.TimeSeconds + RealDur;
        DomHitStopPos = LastDomPosePos;
        DomHitStopRot = LastDomPoseRot;
        DomHitStopGrip = DomGripAlong;
    }
}

function StowOffhandMelee()
{
    bDualActive = False;
    bOffhandIsBoughtTwin = False;
    OffhandWeapon = None;
    bOffDualSliding = False;
    bSmoothedDomInit = False;
    bSmoothedOffInit = False;
    OffHitStopUntil = 0.0;
    if (OffhandVisual != None) OffhandVisual.bHidden = True;
    if (OffhandSwinger != None) OffhandSwinger.ResetMotion();
}

function ResetAll()
{
    bDomSliding = False;
    bTwoHandedMelee = False;
    bOff2HSliding = False;
    DomHitStopUntil = 0.0;
    OffHitStopUntil = 0.0;
    StowOffhandMelee();
}

function bool EquipOffhandMelee(KFMeleeGun W, bool bAsBoughtTwin)
{
    if (Rig == None || W == None || ClaymoreSword(W) != None) return False;
    if (OffhandVisual != None && OffhandVisual.SourceWeapon != W)
    {
        OffhandVisual.Destroy();
        OffhandVisual = None;
    }
    if (OffhandVisual == None)
    {
        OffhandVisual = Spawn(class'KFVRWeaponVisual', self);
        if (OffhandVisual == None || !OffhandVisual.Initialize(W))
        {
            if (OffhandVisual != None) { OffhandVisual.Destroy(); OffhandVisual = None; }
            return False;
        }
    }
    OffhandWeapon = W;
    bOffhandIsBoughtTwin = bAsBoughtTwin;
    bDualActive = True;
    bTwoHandedMelee = False;
    bOffDualSliding = False;
    bSmoothedDomInit = False;
    bSmoothedOffInit = False;
    OffhandGripAlong = OffhandVisual.MeleeDefaultGrip;
    LastOffDualTickAlong = OffhandGripAlong;
    PulseOff(0.28, 20);
    return True;
}

// Find another melee weapon in the player's inventory (different from Rig.Gun) for offhand dual-wielding!
function KFMeleeGun FindAlternateOwnedMelee(KFWeapon ExcludeGun)
{
    local int I;
    local KFMeleeGun M, FallbackKnife;
    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return None;
    for (I = 0; I < Rig.InventoryCount; I++)
    {
        M = KFMeleeGun(Rig.InventoryWeapons[I]);
        if (M == None || M == ExcludeGun || M.Owner != Rig.PC.Pawn || M.bDeleteMe) continue;
        if (ClaymoreSword(M) != None || Chainsaw(M) != None || Syringe(M) != None || Welder(M) != None) continue;
        if (Knife(M) != None || KFVRTrackedKnife(M) != None)
        {
            if (FallbackKnife == None) FallbackKnife = M;
            continue;
        }
        return M;
    }
    return FallbackKnife;
}

static function rotator BlendRotationWithSag(rotator CurRot, rotator TargetRot, float FollowRate, float SagDeg, float RealDelta)
{
    local vector CX, CY, CZ, TX, TY, TZ, NX, NY, NZ;
    local float Alpha;
    local rotator OutRot;
    if (FollowRate <= 0.01) return TargetRot;
    GetAxes(CurRot, CX, CY, CZ);
    GetAxes(TargetRot, TX, TY, TZ);
    if (SagDeg > 0.1)
    {
        // Gently bias weapon tip downward under gravity when held far from CoG in dual-wield
        TX = Normal(TX - vect(0, 0, 1) * (SagDeg * 0.0174533));
        TY = Normal(TY - TX * (TY dot TX));
        TZ = Normal(TX cross TY);
    }
    Alpha = FClamp(RealDelta * FollowRate, 0.06, 0.92);
    NX = Normal(CX + (TX - CX) * Alpha);
    NY = Normal(CY + (TY - CY) * Alpha);
    NY = Normal(NY - NX * (NY dot NX));
    NZ = Normal(NX cross NY);
    OutRot = OrthoRotation(NX, NY, NZ);
    return OutRot;
}

// Called from KFVRWeaponRig right before posing the active melee weapon (replaces default static PoseAt!).
// Returns True if this controller took full ownership of posing Visual (and OffhandVisual if dual-wielding).
function bool UpdateAndPoseMelee(KFVRWeaponRig R, float RealDelta, out rotator OutDomAimRot)
{
    local KFMeleeGun DomMelee, AltMelee;
    local vector DomPos, OffPos, CurShaft, ShaftMinW, ShaftMaxW, TargetShaft, BlendedShaft, AnchorOffPos, RawDiff, PerpOff;
    local vector HandDelta, SX, SY, SZ, DomUp, RawAxis;
    local rotator DomRot, OffRot, DesiredDomRot, DesiredOffRot, TwoHandTargetRot;
    local float Units, DomTrig, DomGrip, OffTrig, OffGrip, DistToShaft, ProjAlong, DeltaAlong, FollowR, SagDeg, SpeedMulDom, SpeedMulOff;
    local float MinHandGapModel, HandSepM, PivotW, HandSign;
    local bool bOffTracked, bDomSlideNow, bOffSlideNow, bNearMeleeHolster, bOffHandBusy, bCanTwoHand;

    Rig = R;
    if (R == None || R.bHolstered || R.Visual == None || !R.Visual.bMeleeCalibrated
        || !class'KFVRPhysicalMelee'.static.IsPhysicalSwingWeapon(R.Gun))
    {
        ResetAll();
        return False;
    }

    DomMelee = KFMeleeGun(R.Gun);
    Units = R.Tracking.UnitsPerMetre;
    if (Units < 1.0) return False;

    // Reset slide grip to natural default when switching to a different melee weapon
    if (LastDomGun != DomMelee)
    {
        LastDomGun = DomMelee;
        DomGripAlong = R.Visual.MeleeDefaultGrip;
        LastDomTickAlong = DomGripAlong;
        bDomSliding = False;
        bTwoHandedMelee = False;
        bSmoothedDomInit = False;
        bSmoothedOffInit = False;
        // Auto-draw Trader-bought twin copy when selecting that melee weapon!
        if (BoughtSecondMeleeClass != None && ClassIsChildOf(DomMelee.Class, BoughtSecondMeleeClass))
        {
            EquipOffhandMelee(DomMelee, True);
            bOffhandAutoArmed = True;
        }
        else if (bOffhandIsBoughtTwin || (OffhandWeapon != None && OffhandWeapon == DomMelee))
        {
            StowOffhandMelee();
        }
    }

    // Validate offhand weapon still belongs to player
    if (bDualActive)
    {
        if (bOffhandIsBoughtTwin)
        {
            if (BoughtSecondMeleeClass == None || !ClassIsChildOf(DomMelee.Class, BoughtSecondMeleeClass))
                StowOffhandMelee();
        }
        else if (OffhandWeapon == None || OffhandWeapon.bDeleteMe || OffhandWeapon.Owner != R.PC.Pawn || OffhandWeapon == DomMelee)
        {
            StowOffhandMelee();
        }
    }

    DomPos = R.DominantHandPosition();
    DomRot = R.DominantHandRotation();
    DomTrig = R.DominantTrigger();
    DomGrip = R.DominantGrip();
    bOffTracked = R.OffhandTracked();
    OffPos = R.OffhandPosition();
    OffRot = R.OffhandRotation();
    OffTrig = R.OffhandTrigger();
    OffGrip = R.OffhandGrip();

    bOffHandBusy = (R.OffhandTools != None && R.OffhandTools.IsHolding());

    // 1. DOMINANT HAND FREE SHAFT SLIDING (Dominant Trigger + Dominant Grip held -> slide freely along handle!)
    bDomSlideNow = (DomTrig > 0.65 && DomGrip > 0.65 && !R.IsUiPointerBlockingFire());
    if (bDomSlideNow)
    {
        if (!bDomSliding)
        {
            bDomSliding = True;
            PrevDomHandPos = DomPos;
            PulseDom(0.14, 10);
        }
        else
        {
            CurShaft = R.Visual.GetMeleeShaftWorldAxis();
            HandDelta = DomPos - PrevDomHandPos;
            DeltaAlong = (HandDelta dot CurShaft) * (R.Visual.ModelUnitsPerMetre / Units);
            DomGripAlong = ClampMeleeSlide(DomGripAlong + DeltaAlong, R.Visual.MeleeShaftMin, R.Visual.MeleeShaftMax);
            PrevDomHandPos = DomPos;
            // Tactile micro-click every ~3.5 cm (10.5 model units) so you feel the handle sliding!
            if (Abs(DomGripAlong - LastDomTickAlong) >= 10.5)
            {
                LastDomTickAlong = DomGripAlong;
                PulseDom(0.11, 8);
            }
        }
    }
    else
    {
        bDomSliding = False;
    }

    // 2. OFFHAND HOLSTER DRAW / STOW FOR DUAL-WIELDING MELEE!
    if (bOffTracked && !bOffHandBusy && !bTwoHandedMelee)
    {
        if (OffGrip < 0.30) bOffHolsterGripArmed = True;
        bNearMeleeHolster = (VSize(OffPos - R.DockPosition(3)) < R.GetSlotRadius(3) * Units)
            || (VSize(OffPos - R.DockPosition(1)) < R.GetSlotRadius(1) * Units)
            || R.IsInBackHolsterBox(R.WorldToTorsoLocalM(OffPos, R.Tracking.HeadPosition, R.GetTorsoRotation(), Units));
        if (bOffHolsterGripArmed && OffGrip > 0.72 && !bOffHolsterGripPrev && bNearMeleeHolster)
        {
            bOffHolsterGripArmed = False;
            if (bDualActive)
            {
                StowOffhandMelee();
                PulseOff(0.22, 16);
            }
            else if (CanDualWieldMeleeClass(DomMelee.Class))
            {
                if (BoughtSecondMeleeClass != None && ClassIsChildOf(DomMelee.Class, BoughtSecondMeleeClass))
                {
                    EquipOffhandMelee(DomMelee, True);
                }
                else
                {
                    AltMelee = FindAlternateOwnedMelee(DomMelee);
                    if (AltMelee != None)
                        EquipOffhandMelee(AltMelee, False);
                }
            }
        }
        bOffHolsterGripPrev = (OffGrip > 0.72);
    }

    // 3. TWO-HANDED B&S SHAFT GRIPPING + DYNAMIC OFFHAND SLIDING (ONLY on true 2H long-hilt weapons!)
    // Machete, Knife, and Pipe/Bat are strictly 1-handed -> offhand NEVER clips into a short grip!
    bCanTwoHand = CanTwoHandMeleeWeapon(DomMelee.Class)
        && (R.Visual.MeleeShaftMax - R.Visual.MeleeShaftMin) >= 60.0;
    MinHandGapModel = 28.0; // 9.3 cm full ergonomic glove width -> zero hand overlap/clipping!
    if (!bDualActive && bOffTracked && !bOffHandBusy && bCanTwoHand)
    {
        if (OffGrip < 0.30) bOffShaftGripArmed = True;
        if (bTwoHandedMelee)
        {
            // Release cleanly when player lets go of offhand grip
            if (OffGrip < 0.45)
            {
                bTwoHandedMelee = False;
                bOff2HSliding = False;
                PulseOff(0.12, 10);
            }
            else if (OffTrig > 0.65 && !R.IsUiPointerBlockingFire())
            {
                // Offhand Grip + Offhand Trigger held: reposition/slide freely along the handle!
                // Grip alone stays 100% locked where you grabbed so Scythe/Axe swings never slip!
                if (!bOff2HSliding)
                {
                    bOff2HSliding = True;
                    PulseOff(0.12, 9);
                }
                CurShaft = R.Visual.GetMeleeShaftWorldAxis();
                ProjAlong = DomGripAlong + ((OffPos - DomPos) dot CurShaft) * (R.Visual.ModelUnitsPerMetre / Units);
                if (TwoHandSideSign >= 0.0)
                    ProjAlong = ClampMeleeSlide(ProjAlong, DomGripAlong + MinHandGapModel, R.Visual.MeleeShaftMax);
                else
                    ProjAlong = ClampMeleeSlide(ProjAlong, R.Visual.MeleeShaftMin, DomGripAlong - MinHandGapModel);
                OffhandShaftAlong = ProjAlong;
                if (Abs(OffhandShaftAlong - LastOffShaftTickAlong) >= 12.0)
                {
                    LastOffShaftTickAlong = OffhandShaftAlong;
                    PulseOff(0.09, 7);
                }
            }
            else if (bOff2HSliding)
            {
                // Re-lock perpendicular offset cleanly at the newly repositioned spot (zero yank!)
                bOff2HSliding = False;
                CurShaft = R.Visual.GetMeleeShaftWorldAxis();
                RawDiff = OffPos - DomPos;
                PerpOff = RawDiff - CurShaft * (RawDiff dot CurShaft);
                if (VSize(PerpOff) > 0.12 * Units) PerpOff = Normal(PerpOff) * (0.12 * Units);
                TwoHandGrabOffsetLocal = PerpOff << DomRot;
                PulseOff(0.10, 8);
            }
        }
        else if (bOffShaftGripArmed && OffGrip > 0.65 && !bOffShaftGripPrev)
        {
            // Check distance from OffhandPos to the physical handle shaft segment [ShaftMin .. ShaftMax]
            ShaftMinW = R.Visual.GetMeleeWorldPoint(R.Visual.MeleeShaftMin);
            ShaftMaxW = R.Visual.GetMeleeWorldPoint(R.Visual.MeleeShaftMax);
            DistToShaft = class'KFVRPhysicalMelee'.static.PointToSegmentDist(OffPos, ShaftMinW, ShaftMaxW);
            HandSepM = VSize(OffPos - DomPos) / Units;
            if (DistToShaft <= 0.14 * Units && HandSepM >= 0.075)
            {
                CurShaft = R.Visual.GetMeleeShaftWorldAxis();
                RawDiff = OffPos - DomPos;
                // Lock side strictly from where your offhand PHYSICALLY is relative to your dominant hand!
                if ((RawDiff dot CurShaft) >= 0.0) TwoHandSideSign = 1.0;
                else TwoHandSideSign = -1.0;

                // Never jump or force DomGripAlong! Only engage 2H if there is real handle space on that side.
                if ((TwoHandSideSign >= 0.0 && (R.Visual.MeleeShaftMax - DomGripAlong) >= 16.0)
                    || (TwoHandSideSign < 0.0 && (DomGripAlong - R.Visual.MeleeShaftMin) >= 16.0))
                {
                    bOffShaftGripArmed = False;
                    bTwoHandedMelee = True;
                    TwoHandGrabTime = Level.TimeSeconds;
                    ProjAlong = R.Visual.MeleeShaftMin + ProjectPointAlongLine(OffPos, ShaftMinW, CurShaft, 0.0, VSize(ShaftMaxW - ShaftMinW)) * (R.Visual.ModelUnitsPerMetre / Units);
                    if (TwoHandSideSign >= 0.0)
                        OffhandShaftAlong = ClampMeleeSlide(ProjAlong, DomGripAlong + MinHandGapModel, R.Visual.MeleeShaftMax);
                    else
                        OffhandShaftAlong = ClampMeleeSlide(ProjAlong, R.Visual.MeleeShaftMin, DomGripAlong - MinHandGapModel);

                    // Capture the CONSTANT perpendicular wrist-to-shaft offset at grab time (NEVER decayed to zero!):
                    // Guarantees 0.000 deg angle yank at grab AND while holding steady, while moving your hands
                    // steers the blade 1:1 naturally just like Blade & Sorcery!
                    PerpOff = RawDiff - CurShaft * (RawDiff dot CurShaft);
                    if (VSize(PerpOff) > 0.12 * Units) PerpOff = Normal(PerpOff) * (0.12 * Units);
                    TwoHandGrabOffsetLocal = PerpOff << DomRot;

                    LastOffShaftTickAlong = OffhandShaftAlong;
                    PulseOff(0.24, 18);
                    PulseDom(0.14, 12);
                }
            }
        }
        bOffShaftGripPrev = (OffGrip > 0.65);
    }
    else
    {
        bTwoHandedMelee = False;
    }

    // 4. SOLVE DOMINANT WEAPON ORIENTATION (true B&S zero-yank 2H pivot OR dual-wield leverage CoG OR 1:1!)
    DesiredDomRot = DomRot;
    if (bTwoHandedMelee)
    {
        AnchorOffPos = OffPos - (TwoHandGrabOffsetLocal >> DomRot);
        HandSepM = VSize(AnchorOffPos - DomPos) / Units;
        PivotW = ComputeTwoHandPivotBlend(HandSepM, Level.TimeSeconds - TwoHandGrabTime);
        if (PivotW > 0.01 && HandSepM > 0.06)
        {
            if (TwoHandSideSign >= 0.0) TargetShaft = Normal(AnchorOffPos - DomPos);
            else TargetShaft = Normal(DomPos - AnchorOffPos);
            // CRITICAL: Align controller-space MeleeCtrlShaftAxis (NOT model-space MeleeShaftAxis!)
            // so bToolAligned B&S melee grips rotate smoothly with ZERO axis distortion or angle yank!
            RawAxis = Normal(R.Visual.MeleeCtrlShaftAxis >> DomRot);
            if ((TargetShaft dot RawAxis) > 0.15)
            {
                BlendedShaft = Normal(RawAxis * (1.0 - PivotW) + TargetShaft * PivotW);
                if (VSize(BlendedShaft) > 0.1)
                {
                    TwoHandTargetRot = class'KFVRWeaponVisual'.static.AlignAxisPreservingTwist(DomRot, R.Visual.MeleeCtrlShaftAxis, BlendedShaft);
                    DesiredDomRot = TwoHandTargetRot;
                }
            }
        }
    }

    FollowR = ComputeDualMeleeFollowRate(R.Visual.MeleeWeight, DomGripAlong, R.Visual.MeleeCoG, R.Visual.ModelUnitsPerMetre, bDualActive);
    SagDeg = ComputeDualMeleeTipSagDeg(R.Visual.MeleeWeight, DomGripAlong, R.Visual.MeleeCoG, R.Visual.ModelUnitsPerMetre, bDualActive);
    if (FollowR > 0.01)
    {
        if (!bSmoothedDomInit) { SmoothedDomRot = DesiredDomRot; bSmoothedDomInit = True; }
        SmoothedDomRot = BlendRotationWithSag(SmoothedDomRot, DesiredDomRot, FollowR, SagDeg, RealDelta);
        DesiredDomRot = SmoothedDomRot;
        SpeedMulDom = FClamp(FollowR / 18.0, 0.55, 1.0);
    }
    else
    {
        SmoothedDomRot = DesiredDomRot;
        bSmoothedDomInit = True;
        SpeedMulDom = 1.0;
    }

    if (Level.TimeSeconds < DomHitStopUntil && VSize(DomHitStopPos) > 1.0)
    {
        // Brief physical blade bite: hold blade in Zed flesh with subtle yield toward hand!
        R.Visual.PoseAtMelee(DomHitStopPos + (DomPos - DomHitStopPos) * 0.22, DomHitStopRot, Units, DomHitStopGrip);
        OutDomAimRot = DomHitStopRot;
    }
    else
    {
        R.Visual.PoseAtMelee(DomPos, DesiredDomRot, Units, DomGripAlong);
        LastDomPosePos = DomPos;
        LastDomPoseRot = DesiredDomRot;
        OutDomAimRot = DesiredDomRot;
    }
    LastDomSpeedMul = SpeedMulDom;

    // Cache exact 2H offhand palm target on the shaft for KFVRWeaponRig.UpdateHands()!
    // Both thumbs point UP along the shaft toward the axe/blade head, offset cleanly to the
    // handle exterior so fingers wrap around the shaft without wrist/mesh clipping!
    if (bTwoHandedMelee)
    {
        CurShaft = R.Visual.GetMeleeShaftWorldAxis();
        GetAxes(DesiredDomRot, SX, SY, SZ);
        DomUp = CurShaft;
        SX = Normal(SX - DomUp * (SX dot DomUp));
        if (VSize(SX) < 0.1) SX = Normal(OffPos - R.Tracking.HeadPosition);
        SY = Normal(DomUp cross SX);
        SZ = Normal(SX cross SY);
        TwoHandOffhandWorldRot = OrthoRotation(SX, SY, SZ);
        // For Left offhand (Sign=-1), palm faces +SY so shift wrist -SY*1.4cm to seat handle inside curled fingers!
        if (!R.bCfgLeftHanded) HandSign = -1.0;
        else HandSign = 1.0;
        TwoHandOffhandWorldPos = R.Visual.GetMeleeWorldPoint(OffhandShaftAlong) + SY * (HandSign * 0.014 * Units);
    }

    // 5. POSE & SWING OFFHAND DUAL-WIELD MELEE WEAPON (with independent shaft slide + leverage CoG inertia!)
    if (bDualActive && OffhandVisual != None && OffhandWeapon != None && bOffTracked)
    {
        bOffSlideNow = (OffTrig > 0.65 && OffGrip > 0.65 && !R.IsUiPointerBlockingFire());
        if (bOffSlideNow)
        {
            if (!bOffDualSliding)
            {
                bOffDualSliding = True;
                PrevOffHandPos = OffPos;
                PulseOff(0.14, 10);
            }
            else
            {
                CurShaft = OffhandVisual.GetMeleeShaftWorldAxis();
                DeltaAlong = ((OffPos - PrevOffHandPos) dot CurShaft) * (OffhandVisual.ModelUnitsPerMetre / Units);
                OffhandGripAlong = ClampMeleeSlide(OffhandGripAlong + DeltaAlong, OffhandVisual.MeleeShaftMin, OffhandVisual.MeleeShaftMax);
                PrevOffHandPos = OffPos;
                if (Abs(OffhandGripAlong - LastOffDualTickAlong) >= 10.5)
                {
                    LastOffDualTickAlong = OffhandGripAlong;
                    PulseOff(0.11, 8);
                }
            }
        }
        else
        {
            bOffDualSliding = False;
        }

        DesiredOffRot = OffRot;
        FollowR = ComputeDualMeleeFollowRate(OffhandVisual.MeleeWeight, OffhandGripAlong, OffhandVisual.MeleeCoG, OffhandVisual.ModelUnitsPerMetre, True);
        SagDeg = ComputeDualMeleeTipSagDeg(OffhandVisual.MeleeWeight, OffhandGripAlong, OffhandVisual.MeleeCoG, OffhandVisual.ModelUnitsPerMetre, True);
        if (FollowR > 0.01)
        {
            if (!bSmoothedOffInit) { SmoothedOffRot = DesiredOffRot; bSmoothedOffInit = True; }
            SmoothedOffRot = BlendRotationWithSag(SmoothedOffRot, DesiredOffRot, FollowR, SagDeg, RealDelta);
            DesiredOffRot = SmoothedOffRot;
            SpeedMulOff = FClamp(FollowR / 18.0, 0.55, 1.0);
        }
        else
        {
            SmoothedOffRot = DesiredOffRot;
            bSmoothedOffInit = True;
            SpeedMulOff = 1.0;
        }

        if (Level.TimeSeconds < OffHitStopUntil && VSize(OffHitStopPos) > 1.0)
        {
            OffhandVisual.PoseAtMelee(OffHitStopPos + (OffPos - OffHitStopPos) * 0.22, OffHitStopRot, Units, OffHitStopGrip);
            LastOffhandAimRot = OffHitStopRot;
        }
        else
        {
            OffhandVisual.PoseAtMelee(OffPos, DesiredOffRot, Units, OffhandGripAlong);
            LastOffPosePos = OffPos;
            LastOffPoseRot = DesiredOffRot;
            LastOffhandAimRot = DesiredOffRot;
        }

        if (OffhandSwinger == None) OffhandSwinger = Spawn(class'KFVRPhysicalMelee', self);
        if (OffhandSwinger != None)
            OffhandSwinger.UpdateMelee(R, OffhandWeapon, OffhandVisual, True, False, SpeedMulOff);
    }
    else if (OffhandVisual != None)
    {
        OffhandVisual.bHidden = True;
        if (OffhandSwinger != None) OffhandSwinger.ResetMotion();
    }

    return True;
}

function Destroyed()
{
    if (OffhandVisual != None) { OffhandVisual.Destroy(); OffhandVisual = None; }
    if (OffhandSwinger != None) { OffhandSwinger.Destroy(); OffhandSwinger = None; }
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
}
