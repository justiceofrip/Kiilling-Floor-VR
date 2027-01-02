// Universal physical VR melee handler for ALL Killing Floor KFMeleeGun classes
// (Katana, Fire Axe, Claymore, Machete, Dwarf Axe, Scythe, Bat, etc.).
// Uses exact UKX blade-edge swept traces, multi-Zed cleave arcs, two-handed heavy chops,
// independent dual-wield offhand support, and true 3D bone-matched directional limb gibbing
// & decapitation (head, left/right arms, left/right legs launching along your swing vector!).
class KFVRPhysicalMelee extends Info;

var KFVRWeaponRig Rig;
var KFMeleeGun ActiveMelee;
var KFVRMeleeState Motion;
var bool bMotionArmed, bArmSettling, bMotionSampled, bHeavySwing, bOffhandInstance, bPrevSampleValid;
var vector ArmPoint, BladeBase, BladeTip, GripOriginLocal, LiveSwingDir;
var vector PrevLocalTip, PrevLocalBase, PrevLocalGrip, StrokeTipOrigin, StrokeGripOrigin;
var float ArmTime, LastMotionTime, WindowUntil, SwingSpeed, LastOriginTimeSynced, SlowHoldTime;
var float PeakStrokeSpeed, StrokeTipTravelM, StrokeHandTravelM, NextWhooshTime, LastAnyHitTime, LastWorldHitTime;
var float LastSwingCommitTime, ActiveStrokePower;
var float SwingFatigue, LastFatigueUpdateTime, LastHandTravelM, LastTipTravelM, LastSwingQuality, LastCadenceScale;
var int LastMotionSerial, SwingCount, HitCount, MaxCleaveTargets, StrokeCleaveCount;
var Pawn HitPawns[8];
var float HitPawnTimes[8];
var int HitPawnsCount;
var Sound HeadShotCrunchSound;

function ResetMotion()
{
    local int I;
    if (Motion != None) Motion.ResetTracking();
    WindowUntil = 0; SwingSpeed = 0; SlowHoldTime = 0; LiveSwingDir = vect(0, 0, 0);
    PeakStrokeSpeed = 0; StrokeTipTravelM = 0; StrokeHandTravelM = 0;
    StrokeCleaveCount = 0; LastCadenceScale = 1.0; ActiveStrokePower = 1.0;
    bMotionArmed = False; bArmSettling = False; bPrevSampleValid = False;
    bMotionSampled = False; bHeavySwing = False;
    LastMotionSerial = 0; LastMotionTime = 0; LastOriginTimeSynced = -1.0;
    LastHandTravelM = 0; LastTipTravelM = 0; LastSwingQuality = 1.0; MaxCleaveTargets = 3;
    HitPawnsCount = 0;
    for (I = 0; I < 8; I++) { HitPawns[I] = None; HitPawnTimes[I] = -10.0; }
}

// Smooth cadence scaling (retained for compatibility + per-swing timer check).
static function float ComputeCadenceDamageScale(float ElapsedSec, float NominalFireRate)
{
    if (NominalFireRate <= 0.05) return 1.0;
    return FClamp(ElapsedSec / NominalFireRate, 0.42, 1.0);
}

// True stock-FireRate Anti-Waggle Power Curve (preserves 100% instant continuous contact feel while
// killing Wiimote wrist-waggling dead!):
//  - Committed swing at/past ~85% of the weapon's real KF1 FireRate (0.67s Katana, 1.10s Axe, 1.20s Scythe)
//    with real arm travel (>=16 cm hand / >=30 cm tip): 1.00x full lethal KF1 power, gore, decap & stuns!
//  - Rapid waggling before half the swing timer (<55%) OR tiny wrist twitches (<8 cm hand & <18 cm tip):
//    still connects physically (zero ghost pass-throughs!) but drops to 10%-14% dull glancing chip damage,
//    no headshot multiplier, no decap, no heavy stun!
static function float ComputeAntiWaggleScale(float SwingElapsedSec, float NominalFireRate, float HandTravelM, float TipTravelM)
{
    local float TimeRatio, TimeMul, HandRatio, TipRatio, ArcMul;
    if (NominalFireRate <= 0.05)
        TimeMul = 1.0;
    else
    {
        TimeRatio = SwingElapsedSec / NominalFireRate;
        if (TimeRatio >= 0.85) TimeMul = 1.0;
        else if (TimeRatio >= 0.55) TimeMul = 0.28 + 0.72 * ((TimeRatio - 0.55) / 0.30);
        else TimeMul = 0.12;
    }

    if (HandTravelM >= 0.16 && TipTravelM >= 0.30)
    {
        ArcMul = 1.0;
    }
    else if (HandTravelM < 0.08 && TipTravelM < 0.18)
    {
        ArcMul = 0.14;
    }
    else
    {
        HandRatio = FClamp((HandTravelM - 0.08) / 0.08, 0.0, 1.0);
        TipRatio  = FClamp((TipTravelM - 0.18) / 0.12, 0.0, 1.0);
        ArcMul = 0.14 + 0.86 * FMax(HandRatio * 0.75 + TipRatio * 0.25, FMin(HandRatio, TipRatio));
    }
    return FClamp(TimeMul * ArcMul, 0.10, 1.0);
}

// Per-weapon max cleave targets per single committed sweeping arc (matches KF1 WideDamageMinHitAngle roles!):
//  - Scythe: 5 Zeds (wide 105-range crowd reaper) | Claymore / 2H Axe / 2H DwarfAxe: 4 Zeds
//  - 1H Axe / Katana / Machete / Bat: 3 Zeds (Katana shines via its fast 0.67s swing cadence!)
static function int MaxCleaveForWeapon(KFMeleeGun M, bool bTwoHanded)
{
    if (M == None) return 3;
    if (M.IsA('Scythe')) return 5;
    if (M.IsA('ClaymoreSword')) return 4;
    if (M.IsA('Axe') || M.IsA('DwarfAxe'))
    {
        if (bTwoHanded) return 4;
        return 3;
    }
    return 3;
}

static function float ComputeWideCleaveFalloff(int HitOrderIndex, bool bWideSweeper)
{
    if (!bWideSweeper) return ComputeCleaveFalloff(HitOrderIndex);
    if (HitOrderIndex <= 0) return 1.00;
    if (HitOrderIndex == 1) return 0.82;
    if (HitOrderIndex == 2) return 0.68;
    if (HitOrderIndex == 3) return 0.55;
    return 0.45;
}

// Continuous swing-speed + arm-arc quality multiplier (kills wrist-flick "Wiimote waggle"!):
//  - Slow brush (1.2 m/s) -> 0.55x; solid slash (2.6 m/s) -> 1.00x; fierce chop (4.2+ m/s) -> 1.12x.
//  - Pure wrist flick with <14 cm actual hand movement is capped as a weak glancing hit (0.38..0.58x)!
static function float ComputeSwingSpeedDamageScale(float SwingSpeedMS, float HandTravelM, float TipTravelM)
{
    local float SpeedF, HandF, ArcF;
    if (SwingSpeedMS <= 2.6)
        SpeedF = 0.55 + 0.45 * FClamp((SwingSpeedMS - 1.2) / 1.4, 0.0, 1.0);
    else
        SpeedF = 1.00 + 0.12 * FClamp((SwingSpeedMS - 2.6) / 1.6, 0.0, 1.0);
    HandF = FClamp(0.45 + 0.55 * (HandTravelM / 0.14), 0.45, 1.0);
    ArcF  = FClamp(0.75 + 0.25 * (TipTravelM / 0.30), 0.75, 1.0);
    return FClamp(SpeedF * HandF * ArcF, 0.32, 1.12);
}

// 1-Handed vs 2-Handed vs Dual-Wield stance scaling (rewards real 2H grips & balances dual melee!):
//  - Heavy 2H weapons (Wt > 3.5: Fire Axe, Claymore, Dwarf Axe, Scythe):
//      2-Handed = 1.08x | 1-Handed single = 0.82x | Dual-Wield = 0.70x per blade
//  - Agile 1H weapons (Wt <= 3.5: Katana, Machete, Bat, Knife):
//      2-Handed = 1.15x | 1-Handed single = 1.00x | Dual-Wield = 0.78x per blade
static function float ComputeStanceDamageScale(float WeaponWeight, bool bTwoHanded, bool bDualWielding)
{
    if (WeaponWeight > 3.5)
    {
        if (bDualWielding) return 0.70;
        if (bTwoHanded) return 1.08;
        return 0.82;
    }
    if (bDualWielding) return 0.78;
    if (bTwoHanded) return 1.15;
    return 1.00;
}

// Blade edge-plane alignment against measured UKX blade flat-face normal:
//  - Blunt weapons (Bat/Pipe): always 1.00x.
//  - Clean cutting-plane slash (within ~38 deg of edge plane): 1.00x + full decap/sever!
//  - Flat-of-blade slap: tapers smoothly down to 0.42x blunt damage (no decap/sever!).
static function float ComputeEdgeAlignmentScale(vector SwingDir, vector BladeFlatNormal, bool bBluntWeapon)
{
    local float FlatDot, T;
    if (bBluntWeapon || VSize(BladeFlatNormal) < 0.1 || VSize(SwingDir) < 0.1) return 1.0;
    FlatDot = Abs(Normal(SwingDir) dot Normal(BladeFlatNormal));
    if (FlatDot <= 0.62) return 1.0;
    T = FClamp((FlatDot - 0.62) / 0.38, 0.0, 1.0);
    return FClamp(1.0 - T * 0.58, 0.42, 1.0);
}

// Multi-Zed cleave falloff: primary target takes 100%, 2nd takes 58%, 3rd takes 32%.
static function float ComputeCleaveFalloff(int HitOrderIndex)
{
    if (HitOrderIndex <= 0) return 1.00;
    if (HitOrderIndex == 1) return 0.58;
    return 0.32;
}

// Subtle anti-flail swing fatigue (NO UI bar, NEVER freezes your arms!):
//  - Normal 1..3 swing combos (Fatigue <= 0.75): 1.00x full power.
//  - Frantic nonstop 5+ swing flailing: smoothly eases down to 0.65x until a ~0.5s breather.
static function float ComputeSwingFatigueScale(float Fatigue)
{
    if (Fatigue <= 0.75) return 1.00;
    return FClamp(1.00 - ((Fatigue - 0.75) / 0.75) * 0.35, 0.65, 1.00);
}

// Heavy Alt-Fire (Scrake stun + high decap power) commitment gate:
//  - Heavy dual-wielding cannot trigger Heavy Alt-Fire stuns (need 2 hands on 1 weapon!).
//  - Wrist-flicks (<14 cm hand travel) and frantic flailing cannot trigger Heavy Alt-Fire!
static function bool QualifiesForHeavyChop(float WeaponWeight, float SwingSpeedMS, float HandTravelM, float TipTravelM, bool bTwoHanded, bool bDualWielding, float Fatigue)
{
    if (bDualWielding && WeaponWeight > 3.5) return False;
    if (Fatigue > 0.90 || HandTravelM < 0.14) return False;
    if (bTwoHanded && SwingSpeedMS >= 2.2 && TipTravelM >= 0.34) return True;
    if (!bDualWielding && SwingSpeedMS >= 3.5 && HandTravelM >= 0.24 && TipTravelM >= 0.50) return True;
    return False;
}

static function float BladeLengthFor(KFMeleeGun M)
{
    local KFMeleeFire MF;
    local float RangeM;
    if (M == None) return 0.55;
    MF = KFMeleeFire(M.GetFireMode(0));
    if (MF != None && MF.weaponRange > 10.0)
    {
        RangeM = FClamp(MF.weaponRange / 100.0, 0.45, 0.95);
        return RangeM;
    }
    return 0.65;
}

static function bool IsPhysicalSwingWeapon(KFWeapon W)
{
    // Knife has its own specialized KFVRTrackedKnife; Chainsaw is trigger-driven.
    return KFMeleeGun(W) != None && KFVRTrackedKnife(W) == None && Chainsaw(W) == None;
}

// Shortest distance from a 3D point P to line segment A->B (for accurate blade-to-bone dismemberment!).
static function float PointToSegmentDist(vector P, vector A, vector B)
{
    local vector AB;
    local float LenSq, T;
    AB = B - A;
    LenSq = AB dot AB;
    if (LenSq < 0.0001) return VSize(P - A);
    T = FClamp(((P - A) dot AB) / LenSq, 0.0, 1.0);
    return VSize(P - (A + AB * T));
}

// Match the actual swept blade segment against the Zed's real 3D skeleton bones so killing blows
// sever the EXACT limb you cleaved (head, left/right arm, left/right leg) instead of KF1's random Rand(4)!
static function name FindClosestMeleeHitBone(KFMonster Zed, vector BladeA, vector BladeB, vector ImpactPos, out vector OutBoneWorldPos, out byte OutIsHeadHit)
{
    local name CandBones[5];
    local name BestBone;
    local float BestDist, D, HeadDist;
    local vector HeadPos, BonePos;
    local int I;

    OutIsHeadHit = 0;
    BestBone = '';
    OutBoneWorldPos = ImpactPos;
    if (Zed == None) return '';

    // 1. Check exact HeadBone first with generous VR decapitation accuracy (16 UU ~ 32 cm head/neck zone)
    if (Zed.HeadBone != '')
    {
        HeadPos = Zed.GetBoneCoords(Zed.HeadBone).Origin;
        if (VSize(HeadPos) > 1.0)
        {
            HeadDist = FMin(PointToSegmentDist(HeadPos, BladeA, BladeB), VSize(HeadPos - ImpactPos));
            if (HeadDist <= 16.5)
            {
                OutIsHeadHit = 1;
                OutBoneWorldPos = HeadPos;
                return Zed.HeadBone;
            }
        }
    }

    // 2. Match exact limb bones (Head fallback, Left/Right Forearm, Left/Right Thigh)
    CandBones[0] = Zed.HeadBone;
    CandBones[1] = Zed.LeftFArmBone;
    CandBones[2] = Zed.RightFArmBone;
    CandBones[3] = Zed.LeftThighBone;
    CandBones[4] = Zed.RightThighBone;

    BestDist = 22.0; // within 22 UU of a limb bone -> directional limb sever!
    for (I = 0; I < 5; I++)
    {
        if (CandBones[I] == '') continue;
        BonePos = Zed.GetBoneCoords(CandBones[I]).Origin;
        if (VSize(BonePos) < 1.0) continue;
        D = FMin(PointToSegmentDist(BonePos, BladeA, BladeB), VSize(BonePos - ImpactPos));
        if (D < BestDist)
        {
            BestDist = D;
            BestBone = CandBones[I];
            OutBoneWorldPos = BonePos;
            if (I == 0) OutIsHeadHit = 1;
            else OutIsHeadHit = 0;
        }
    }

    // 3. Height-based fallback if the Zed's animation skeleton didn't expose forearm/thigh names cleanly
    if (BestBone == '' && Zed.CollisionHeight > 10.0)
    {
        if (ImpactPos.Z >= Zed.Location.Z + Zed.CollisionHeight * 0.52)
        {
            BestBone = Zed.HeadBone;
            OutIsHeadHit = 1;
        }
        else if (ImpactPos.Z <= Zed.Location.Z - Zed.CollisionHeight * 0.12)
        {
            if (((ImpactPos - Zed.Location) dot (vect(0, 1, 0) >> Zed.Rotation)) >= 0.0)
                BestBone = Zed.RightThighBone;
            else
                BestBone = Zed.LeftThighBone;
        }
    }
    return BestBone;
}

function bool AlreadyHitRecently(Pawn P, float Now, float PerZedCooldown)
{
    local int I;
    if (P == None) return True;
    for (I = 0; I < 8; I++)
    {
        if (HitPawns[I] == P && (Now - HitPawnTimes[I]) < PerZedCooldown)
            return True;
    }
    return False;
}

function RecordHitPawnAt(Pawn P, float Now)
{
    local int I, OldestIdx;
    local float OldestTime;
    if (P == None) return;
    OldestIdx = 0; OldestTime = 1e12;
    for (I = 0; I < 8; I++)
    {
        if (HitPawns[I] == P)
        {
            HitPawnTimes[I] = Now;
            return;
        }
        if (HitPawns[I] == None || HitPawns[I].bDeleteMe)
        {
            HitPawns[I] = P;
            HitPawnTimes[I] = Now;
            return;
        }
        if (HitPawnTimes[I] < OldestTime)
        {
            OldestTime = HitPawnTimes[I];
            OldestIdx = I;
        }
    }
    HitPawns[OldestIdx] = P;
    HitPawnTimes[OldestIdx] = Now;
}

function Update(KFVRWeaponRig R, KFMeleeGun M)
{
    local bool bTwoHand;
    if (R != None)
    {
        bTwoHand = R.bSupportHeld || (R.DualMelee != None && R.DualMelee.bTwoHandedMelee);
        UpdateMelee(R, M, R.Visual, False, bTwoHand, 1.0);
    }
}

function UpdateMelee(KFVRWeaponRig R, KFMeleeGun M, KFVRWeaponVisual Vis, bool bIsOffhand, bool bTwoHandedBonus, float SpeedMul)
{
    local vector GripPos, TipPos, BasePos, LocalTip, LocalBase, LocalGrip, StepVec, StartTipW, StartBaseW;
    local KFMeleeFire LightMode, HeavyMode, UseMode;
    local float Now, BladeLenM, FireRateInterval, PerZedCd, StepDt, RealDt, WeaponWt, RawTipSpeed, ElapsedHit;
    local bool bTracked, bDualActiveNow, bReversedOrStopped;

    Rig = R;
    bOffhandInstance = bIsOffhand;
    if (R == None || M == None || R.PC == None || R.PC.Pawn == None || Vis == None || !Vis.bCalibrated)
    {
        ActiveMelee = None; ResetMotion(); return;
    }
    if (!bIsOffhand && R.bHolstered) { ActiveMelee = None; ResetMotion(); return; }
    if (bIsOffhand) bTracked = R.OffhandTracked();
    else bTracked = R.DominantTracked();
    if (!bTracked) { ActiveMelee = None; ResetMotion(); return; }

    if (ActiveMelee != M)
    {
        ActiveMelee = M; ResetMotion();
    }

    if (bIsOffhand) GripPos = R.OffhandPosition();
    else GripPos = R.DominantHandPosition();

    // Use the EXACT calibrated UKX cutting blade segment (Base -> Tip)
    if (Vis.bMeleeCalibrated)
    {
        Vis.GetMeleeBladeWorldSegment(BasePos, TipPos);
    }
    else
    {
        BladeLenM = BladeLengthFor(M);
        BasePos = GripPos;
        TipPos = GripPos + vector(R.AimRotation) * (BladeLenM * R.Tracking.UnitsPerMetre);
    }
    BladeBase = BasePos; BladeTip = TipPos;

    Now = R.Tracking.InputSeconds;
    if (R.Tracking.InputSerial <= 0 || !(Now >= 0 && Now <= 1000000000)) { ResetMotion(); return; }
    if (bMotionSampled && (R.Tracking.InputSerial <= LastMotionSerial || Now <= LastMotionTime)) return;

    if (LastMotionTime > 0.0 && Now > LastMotionTime) StepDt = Now - LastMotionTime;
    else StepDt = 0.016;
    RealDt = FClamp(StepDt, 0.002, 0.25);
    LastFatigueUpdateTime = Now;
    SwingFatigue = FMax(0.0, SwingFatigue - RealDt * 0.42);

    bMotionSampled = True; LastMotionSerial = R.Tracking.InputSerial; LastMotionTime = Now;

    if (!bIsOffhand && VSize(GripPos - R.DockPosition(3)) < R.GetSlotRadius(3) * R.Tracking.UnitsPerMetre)
    { ResetMotion(); return; }

    LightMode = KFMeleeFire(M.GetFireMode(0));
    HeavyMode = KFMeleeFire(M.GetFireMode(1));
    if (LightMode == None) return;

    LocalTip = ((TipPos - R.PC.Pawn.Location) << R.Tracking.BodyRotation) / R.Tracking.UnitsPerMetre;
    LocalBase = ((BasePos - R.PC.Pawn.Location) << R.Tracking.BodyRotation) / R.Tracking.UnitsPerMetre;
    LocalGrip = ((GripPos - R.PC.Pawn.Location) << R.Tracking.BodyRotation) / R.Tracking.UnitsPerMetre;

    // Brief 0.10s settling guard only on fresh equip/unholster so weapon spawn doesn't swing!
    if (!bMotionArmed)
    {
        if (!bArmSettling || VSize(LocalTip - ArmPoint) > 0.045)
        { bArmSettling = True; ArmPoint = LocalTip; ArmTime = Now; return; }
        if (Now - ArmTime < 0.09) return;
        bMotionArmed = True;
        bPrevSampleValid = False;
    }

    if (!bPrevSampleValid || StepDt > 0.15)
    {
        PrevLocalTip = LocalTip; PrevLocalBase = LocalBase; PrevLocalGrip = LocalGrip;
        StrokeTipOrigin = LocalTip; StrokeGripOrigin = LocalGrip;
        PeakStrokeSpeed = 0.0; StrokeTipTravelM = 0.0; StrokeHandTravelM = 0.0;
        LiveSwingDir = vect(0, 0, 0); StrokeCleaveCount = 0;
        bPrevSampleValid = True;
        return;
    }

    StepVec = LocalTip - PrevLocalTip;
    RawTipSpeed = VSize(StepVec) / FMax(0.002, StepDt);
    // Reject OpenXR tracking teleports (>16 m/s)
    if (RawTipSpeed > 16.0)
    {
        PrevLocalTip = LocalTip; PrevLocalBase = LocalBase; PrevLocalGrip = LocalGrip;
        StrokeTipOrigin = LocalTip; StrokeGripOrigin = LocalGrip;
        PeakStrokeSpeed = 0.0; StrokeTipTravelM = 0.0; StrokeHandTravelM = 0.0;
        LiveSwingDir = vect(0, 0, 0); StrokeCleaveCount = 0;
        return;
    }

    SwingSpeed = RawTipSpeed * FMax(0.45, SpeedMul);

    // Continuous B&S stroke tracker: resets smoothly on pause or swing-direction change,
    // NEVER locks out valid follow-up swings or cuts off curved arcs!
    bReversedOrStopped = (RawTipSpeed < 0.60);
    if (!bReversedOrStopped && VSize(StepVec) > 0.003 && VSize(LiveSwingDir) > 0.1
        && (Normal(StepVec) dot LiveSwingDir) < 0.25)
    {
        bReversedOrStopped = True;
    }

    if (bReversedOrStopped)
    {
        StrokeTipOrigin = LocalTip;
        StrokeGripOrigin = LocalGrip;
        PeakStrokeSpeed = SwingSpeed;
        StrokeTipTravelM = 0.0;
        StrokeHandTravelM = 0.0;
        StrokeCleaveCount = 0;
        if (VSize(StepVec) > 0.003) LiveSwingDir = Normal(StepVec);
        else LiveSwingDir = vect(0, 0, 0);
    }
    else
    {
        if (VSize(StepVec) > 0.002)
        {
            if (VSize(LiveSwingDir) < 0.1) LiveSwingDir = Normal(StepVec);
            else LiveSwingDir = Normal(LiveSwingDir * 0.50 + Normal(StepVec) * 0.50);
        }
        if (SwingSpeed > PeakStrokeSpeed) PeakStrokeSpeed = SwingSpeed;
        StrokeTipTravelM = FMax(StrokeTipTravelM, VSize(LocalTip - StrokeTipOrigin));
        StrokeHandTravelM = FMax(StrokeHandTravelM, VSize(LocalGrip - StrokeGripOrigin));
    }

    bDualActiveNow = bIsOffhand || (R.DualMelee != None && R.DualMelee.bDualActive);
    WeaponWt = Vis.MeleeWeight;
    if (!Vis.bMeleeCalibrated) WeaponWt = M.Weight;

    // Compensate nominal KF1 fire-rate interval for Zed-Time so VR swings stay crisp in real time!
    FireRateInterval = FMax(0.22, LightMode.default.FireRate / FMax(0.2, LightMode.GetFireSpeed())) * FClamp(Level.TimeDilation, 0.2, 1.0);
    PerZedCd = FClamp(FireRateInterval * 0.55, 0.26, 0.55);
    MaxCleaveTargets = MaxCleaveForWeapon(M, bTwoHandedBonus);

    // Audible whoosh once per committed swing arc
    if (SwingSpeed >= 1.85 && StrokeTipTravelM >= 0.22 && Now >= NextWhooshTime)
    {
        NextWhooshTime = Now + FClamp(FireRateInterval * 0.72, 0.24, 0.55);
        SwingCount++;
        if (LightMode.FireSound == None && LightMode.default.FireSoundRef != "")
            LightMode.static.PreloadAssets(LightMode);
        if (LightMode.FireSound != None)
            M.PlayOwnedSound(LightMode.FireSound, SLOT_Interact, FClamp(LightMode.TransientSoundVolume, 0.45, 1.2), , LightMode.TransientSoundRadius, , False);
    }

    // Continuous physical blade contact: ANY deliberate blade motion (>= 0.90 m/s) is 100% solid!
    // One wide sweep cleaves up to MaxCleaveTargets (Scythe=5, Claymore/2H Axe=4, Katana=3) at the
    // SAME locked swing power, while waggling inside the stock FireRate drops to dull 10%-14% taps!
    if (SwingSpeed >= 0.90 && StrokeCleaveCount < MaxCleaveTargets)
    {
        if (StrokeCleaveCount == 0)
        {
            ElapsedHit = Level.TimeSeconds - LastSwingCommitTime;
            if (LastSwingCommitTime <= 0.0 || ElapsedHit < 0.0) ElapsedHit = FireRateInterval;
            LastCadenceScale = ComputeAntiWaggleScale(ElapsedHit, FireRateInterval, StrokeHandTravelM, StrokeTipTravelM);
        }
        else
        {
            // Subsequent Zeds inside the SAME wide sweeping arc inherit the committed swing's power!
            LastCadenceScale = ActiveStrokePower;
        }
        LastHandTravelM = StrokeHandTravelM;
        LastTipTravelM = StrokeTipTravelM;
        LastSwingQuality = ComputeSwingSpeedDamageScale(FMax(SwingSpeed, PeakStrokeSpeed), StrokeHandTravelM, StrokeTipTravelM);

        bHeavySwing = (HeavyMode != None) && (LastCadenceScale >= 0.85)
            && QualifiesForHeavyChop(WeaponWt, FMax(SwingSpeed, PeakStrokeSpeed), StrokeHandTravelM, StrokeTipTravelM, bTwoHandedBonus, bDualActiveNow, SwingFatigue);
        UseMode = LightMode;
        if (bHeavySwing && HeavyMode != None) UseMode = HeavyMode;

        StartTipW = R.PC.Pawn.Location + ((PrevLocalTip * R.Tracking.UnitsPerMetre) >> R.Tracking.BodyRotation);
        StartBaseW = R.PC.Pawn.Location + ((PrevLocalBase * R.Tracking.UnitsPerMetre) >> R.Tracking.BodyRotation);
        if (PerformSweep(M, Vis, UseMode, LightMode, bTwoHandedBonus, bDualActiveNow, WeaponWt,
            PerZedCd, StartTipW, StartBaseW, GripPos, RealDt))
        {
            HitCount++;
        }
    }

    PrevLocalTip = LocalTip;
    PrevLocalBase = LocalBase;
    PrevLocalGrip = LocalGrip;
}

function PlayMeleeHitAudio(Pawn Inst, Pawn HitPawn, KFMeleeFire Mode, KFMeleeFire LightMode, float EdgeMul, bool bHeadHit, bool bCleanCut, bool bKillingBlow)
{
    local Sound HitSnd;
    local float VolMul, PitchMul;

    if (Mode != None && Mode.MeleeHitSounds.Length == 0 && Mode.default.MeleeHitSoundRefs.Length > 0)
        Mode.static.PreloadAssets(Mode);
    if (LightMode != None && LightMode.MeleeHitSounds.Length == 0 && LightMode.default.MeleeHitSoundRefs.Length > 0)
        LightMode.static.PreloadAssets(LightMode);

    if (Mode != None && Mode.MeleeHitSounds.Length > 0)
        HitSnd = Mode.MeleeHitSounds[Rand(Mode.MeleeHitSounds.Length)];
    else if (LightMode != None && LightMode.MeleeHitSounds.Length > 0)
        HitSnd = LightMode.MeleeHitSounds[Rand(LightMode.MeleeHitSounds.Length)];
    if (HitSnd == None)
        HitSnd = Sound(DynamicLoadObject("KF_AxeSnd.Axe_HitFlesh", class'Sound', True));

    if (bCleanCut) { VolMul = 1.0; PitchMul = 1.0; }
    else { VolMul = 0.72; PitchMul = 0.78; }
    if (bKillingBlow) VolMul *= 1.15;

    if (HitSnd != None)
    {
        if (HitPawn != None && !HitPawn.bDeleteMe)
            HitPawn.PlaySound(HitSnd, SLOT_Interact, FClamp(Mode.MeleeHitVolume * 1.85 * VolMul, 0.9, 2.2), , 450.0, PitchMul, False);
        if (Inst != None)
            Inst.PlaySound(HitSnd, SLOT_Misc, FClamp(Mode.MeleeHitVolume * 1.35 * VolMul, 0.7, 1.8), , 300.0, PitchMul, False);
    }

    // Distinct KF1 skull-crack sound on clean headshots / decapitations!
    if (bHeadHit && bCleanCut)
    {
        if (HeadShotCrunchSound == None)
            HeadShotCrunchSound = Sound(DynamicLoadObject("KF_EnemyGlobalSndTwo.Impact_Skull", class'Sound', True));
        if (HeadShotCrunchSound != None)
        {
            if (HitPawn != None && !HitPawn.bDeleteMe)
                HitPawn.PlaySound(HeadShotCrunchSound, SLOT_None, 2.0, True, 500.0);
            else if (Inst != None)
                Inst.PlaySound(HeadShotCrunchSound, SLOT_None, 1.8, True, 400.0);
        }
    }
}

function SpawnMeleeBloodSpray(vector ImpactPos, vector SlashDir, bool bHeavyOrHead, bool bKillingBlow)
{
    local class<Actor> FleshClass;
    local rotator SprayRot;
    if (Level.NetMode == NM_DedicatedServer || class'GameInfo'.static.NoBlood() || class'GameInfo'.static.UseLowGore())
        return;
    SprayRot = rotator(-SlashDir);
    FleshClass = class<Actor>(DynamicLoadObject("ROEffects.ROBulletHitFleshEffect", class'Class', True));
    if (FleshClass != None)
        Spawn(FleshClass, , , ImpactPos, SprayRot);
    Spawn(class'KFBloodPuff', , , ImpactPos, SprayRot);
    if (bHeavyOrHead || bKillingBlow)
        Spawn(class'KFBloodPuff', , , ImpactPos + SlashDir * 4.0, rotator(SlashDir));
}

function bool PerformSweep(KFMeleeGun M, KFVRWeaponVisual Vis, KFMeleeFire Mode, KFMeleeFire LightMode,
    bool bTwoHandedBonus, bool bDualActiveNow, float WeaponWt, float PerZedCd,
    vector FromTip, vector FromBase, vector Grip, float Seconds)
{
    local Pawn Inst, HitPawn;
    local KFMonster Zed;
    local Actor Hit, Blocker, BestPawn, BestWorld;
    local vector Pos, HitNorm, OccPos, OccNorm, TraceFrom, TraceTo, Extent, Dir, BoneWorldPos, ToTip, ToBase;
    local vector BestPawnPos, BestPawnNorm, BestPawnDir, BestWorldPos, BestWorldNorm, BestWorldDir;
    local name HitBone;
    local byte HeadFlag, StrikeFlags;
    local int Intervals, Idx, Dmg, CleaveOrder;
    local float Now, LenM, ContactR, MinPtSpeed, StanceMul, EdgeMul, CleaveMul, FatigueMul, TotalMul, HitStopDur;
    local bool Backstab, bHeadHit, bWasAlive, bDirectHeadCol, bBestPawnHeadCol, bCleanCut, bKilledZed, bIsOffhand;

    Now = LastMotionTime;
    ToTip = BladeTip;
    ToBase = BladeBase;
    bIsOffhand = bOffhandInstance;

    Inst = Rig.PC.Pawn;
    if (Inst == None || Mode == None || !(Seconds > 0 && Seconds <= 1.0)) return False;

    // Prevent reaching through solid walls
    Blocker = Inst.Trace(OccPos, OccNorm, Grip, Rig.Tracking.HeadPosition, False);
    if (Blocker != None) return False;

    // Wide axe/scythe heads extend laterally off the handle shaft -> wider physical sweep radius!
    if (M.IsA('Axe') || M.IsA('DwarfAxe') || M.IsA('Scythe'))
        ContactR = 0.085;
    else
        ContactR = 0.072;
    LenM = FMax(VSize(FromTip - FromBase), VSize(ToTip - ToBase)) / Rig.Tracking.UnitsPerMetre;
    Intervals = Clamp(class'KFVRMeleeGeometry'.static.TraceIntervals(LenM, ContactR), 4, 18);
    Extent = vect(1, 1, 1) * (ContactR * Rig.Tracking.UnitsPerMetre);
    MinPtSpeed = 0.35; // Any moving segment of a swinging blade registers reliably!

    BestPawn = None; BestWorld = None; bBestPawnHeadCol = False;

    // Pass 1: Swept blade-ribbon traces — prioritize live unobstructed Pawns/Zeds over wall tip clips!
    for (Idx = Intervals; Idx >= 0; Idx--)
    {
        TraceFrom = class'KFVRMeleeGeometry'.static.BladePoint(FromBase, FromTip, Idx, Intervals);
        TraceTo = class'KFVRMeleeGeometry'.static.BladePoint(ToBase, ToTip, Idx, Intervals);
        if (!class'KFVRMeleeGeometry'.static.MovingContact(TraceFrom, TraceTo, Seconds, Rig.Tracking.UnitsPerMetre, MinPtSpeed)) continue;
        Hit = Inst.Trace(Pos, HitNorm, TraceTo, TraceFrom, True, Extent);
        if (Hit == None || Hit == Inst || Hit == M || Hit.bDeleteMe) continue;
        bDirectHeadCol = False;
        if (Hit.IsA('ExtendedZCollision') && KFMonster(Hit.Base) != None)
        {
            bDirectHeadCol = True;
            Hit = Hit.Base;
        }
        if (Pawn(Hit) != None)
        {
            if (AlreadyHitRecently(Pawn(Hit), Now, PerZedCd)) continue;
            Blocker = Inst.Trace(OccPos, OccNorm, Pos, Grip, False);
            if (Blocker != None && Blocker != Hit && !(Blocker.IsA('ExtendedZCollision') && Blocker.Base == Hit))
            {
                if (BestWorld == None) { BestWorld = Blocker; BestWorldPos = OccPos; BestWorldNorm = OccNorm; BestWorldDir = Normal(TraceTo - TraceFrom); }
                continue;
            }
            BestPawn = Hit; BestPawnPos = Pos; BestPawnNorm = HitNorm;
            BestPawnDir = Normal(TraceTo - TraceFrom);
            bBestPawnHeadCol = bDirectHeadCol;
            if (Pawn(Hit).Health > 0) break; // Live Zed hit wins immediately!
        }
        else if (BestWorld == None)
        {
            BestWorld = Hit; BestWorldPos = Pos; BestWorldNorm = HitNorm;
            BestWorldDir = Normal(TraceTo - TraceFrom);
        }
    }

    // Pass 2: Instantaneous blade-segment backup trace (catches Zeds lunging into your blade or close-range face hits!)
    if (BestPawn == None && VSize(ToTip - Grip) > 2.0)
    {
        Hit = Inst.Trace(Pos, HitNorm, ToTip, Grip, True, Extent);
        if (Hit != None && Hit != Inst && Hit != M && !Hit.bDeleteMe)
        {
            bDirectHeadCol = False;
            if (Hit.IsA('ExtendedZCollision') && KFMonster(Hit.Base) != None)
            {
                bDirectHeadCol = True;
                Hit = Hit.Base;
            }
            if (Pawn(Hit) != None && Pawn(Hit).Health > 0 && !AlreadyHitRecently(Pawn(Hit), Now, PerZedCd))
            {
                Blocker = Inst.Trace(OccPos, OccNorm, Pos, Grip, False);
                if (Blocker == None || Blocker == Hit || (Blocker.IsA('ExtendedZCollision') && Blocker.Base == Hit))
                {
                    BestPawn = Hit; BestPawnPos = Pos; BestPawnNorm = HitNorm;
                    BestPawnDir = Normal(ToTip - FromTip);
                    if (VSize(BestPawnDir) < 0.1) BestPawnDir = LiveSwingDir >> Rig.Tracking.BodyRotation;
                    bBestPawnHeadCol = bDirectHeadCol;
                }
            }
        }
    }

    if (BestPawn != None)
    {
        Hit = BestPawn; Pos = BestPawnPos; HitNorm = BestPawnNorm; Dir = BestPawnDir; bDirectHeadCol = bBestPawnHeadCol;
    }
    else if (BestWorld != None)
    {
        // Throttle world-wall clangs slightly (0.28s) so scraping a wall doesn't spam sparks every frame
        if ((Now - LastWorldHitTime) < 0.28) return False;
        LastWorldHitTime = Now;
        Hit = BestWorld; Pos = BestWorldPos; HitNorm = BestWorldNorm; Dir = BestWorldDir; bDirectHeadCol = False;
    }
    else
    {
        return False;
    }

    HitPawn = Pawn(Hit);
    if (HitPawn != None && AlreadyHitRecently(HitPawn, Now, PerZedCd)) return False;

    Zed = KFMonster(Hit);
    if (VSize(Dir) < 0.1) Dir = Normal(ToTip - FromTip);
    if (VSize(Dir) < 0.1) Dir = vector(Rig.AimRotation);

    // Solid world / wall / door / railing impact: stock KF1 sparks, clang sound, slash decal & tactile recoil!
    if (HitPawn == None)
    {
        if (Level.NetMode != NM_Client)
            Hit.TakeDamage(Max(5, Mode.MeleeDamage / 2), Inst, Pos, Dir * 6000.0, Mode.hitDamageClass);
        if (Mode.HitEffectClass != None)
            Spawn(Mode.HitEffectClass, , , Pos, rotator(Pos - Grip));
        if (Rig.DualMelee != None)
            Rig.DualMelee.TriggerHitStop(bIsOffhand, 0.022);
        if (bTwoHandedBonus) { Rig.PulseLeft(0.38, 20); Rig.PulseRight(0.42, 22); }
        else if (bIsOffhand != Rig.bCfgLeftHanded) Rig.PulseLeft(0.42, 22);
        else Rig.PulseRight(0.42, 22);
        return True;
    }

    RecordHitPawnAt(HitPawn, Now);
    CleaveOrder = StrokeCleaveCount;
    StrokeCleaveCount++;
    LastAnyHitTime = Level.TimeSeconds;
    if (CleaveOrder == 0)
    {
        ActiveStrokePower = LastCadenceScale;
        if (ActiveStrokePower >= 0.45)
        {
            LastSwingCommitTime = Level.TimeSeconds;
            SwingFatigue = FMin(2.0, SwingFatigue + 0.22);
        }
        else
        {
            // Non-stop rapid waggling pushes the commit timer slightly so shaking never sneaks a free proc,
            // while pausing/winding up a real arm swing immediately restores 100% power!
            LastSwingCommitTime = FMax(LastSwingCommitTime, Level.TimeSeconds - PerZedCd * 0.85);
            SwingFatigue = FMin(2.0, SwingFatigue + 0.14);
        }
    }

    // Cohesive physical melee balance:
    //  Swing speed + arm arc * stock-FireRate anti-waggle * 1H/2H/Dual stance * UKX edge * wide cleave * fatigue!
    StanceMul  = ComputeStanceDamageScale(WeaponWt, bTwoHandedBonus, bDualActiveNow);
    EdgeMul    = ComputeEdgeAlignmentScale(Dir, Vis.GetMeleeFlatWorldNormal(), Vis.bMeleeBlunt);
    CleaveMul  = ComputeWideCleaveFalloff(CleaveOrder, M.IsA('Scythe') || M.IsA('ClaymoreSword') || (bTwoHandedBonus && (M.IsA('Axe') || M.IsA('DwarfAxe'))));
    FatigueMul = ComputeSwingFatigueScale(SwingFatigue);
    TotalMul   = FClamp(LastSwingQuality * ActiveStrokePower * StanceMul * EdgeMul * CleaveMul * FatigueMul, 0.10, 1.25);
    bCleanCut  = (ActiveStrokePower >= 0.45 && EdgeMul >= 0.72 && LastSwingQuality >= 0.50);

    Dmg = Max(5, int(float(Mode.MeleeDamage) * TotalMul + 0.5));
    Backstab = Vehicle(Hit) == None && (Normal(Hit.Location - Inst.Location) dot vector(Hit.Rotation)) > 0;
    if (Backstab) Dmg = int(float(Dmg) * 1.75);

    HitBone = '';
    BoneWorldPos = Pos;
    bHeadHit = bDirectHeadCol;
    bWasAlive = False;
    if (Zed != None)
    {
        Zed.bBackstabbed = Backstab;
        bWasAlive = (Zed.Health > 0);
        if (bDirectHeadCol && Zed.HeadBone != '')
        {
            HitBone = Zed.HeadBone;
            BoneWorldPos = Zed.GetBoneCoords(Zed.HeadBone).Origin;
            if (VSize(BoneWorldPos) < 1.0) BoneWorldPos = Pos;
            bHeadHit = True;
        }
        else
        {
            HitBone = FindClosestMeleeHitBone(Zed, ToBase, ToTip, Pos, BoneWorldPos, HeadFlag);
            bHeadHit = (HeadFlag != 0);
        }
        // Clean cutting-edge head strikes earn Berserker headshot impact; flat slaps/wrist flicks do not!
        if (bHeadHit && bCleanCut && !Zed.bDecapitated)
            Dmg = int(float(Dmg) * 1.35);
    }

    bKilledZed = False;
    if (Level.NetMode == NM_Client)
    {
        if (Rig.BodyReplica != None)
        {
            StrikeFlags = 0;
            if (bHeavySwing) StrikeFlags = StrikeFlags | 1;
            if (bHeadHit)    StrikeFlags = StrikeFlags | 2;
            if (bCleanCut)   StrikeFlags = StrikeFlags | 4;
            if (Backstab)    StrikeFlags = StrikeFlags | 8;
            if (bIsOffhand)  StrikeFlags = StrikeFlags | 16;
            Rig.BodyReplica.ServerVRMeleeStrike(M, HitPawn, BoneWorldPos, Dir, HitBone, TotalMul, StrikeFlags);
        }
        else if (bHeavySwing) M.ServerStartFire(1);
        else M.ServerStartFire(0);
    }
    else
    {
        // Pass exact matched bone world position + strong directional swing momentum!
        Hit.TakeDamage(Dmg, Inst, BoneWorldPos, Dir * (10000.0 + 4000.0 * TotalMul), Mode.hitDamageClass);

        // Directional Killing-Blow Gibbing & Decapitation (only on real clean cuts, never flat slaps!)
        if (Zed != None && bWasAlive && (Zed.Health <= 0 || Zed.bDeleteMe))
        {
            bKilledZed = True;
            if (!Zed.bDeleteMe)
            {
                Zed.TearOffMomentum = Dir * 420.0;
                if (bCleanCut && !class'GameInfo'.static.UseLowGore())
                {
                    if (bHeadHit && !Zed.bDecapitated)
                        Zed.RemoveHead();
                    if (HitBone != '')
                        Zed.DoDamageFX(HitBone, 1000, Mode.hitDamageClass, rotator(Dir));
                }
                if (Zed.Physics == PHYS_KarmaRagdoll)
                    Zed.KAddImpulse(Dir * 12000.0, BoneWorldPos);
            }
        }
    }

    // Immediate unmistakable visual blood burst on real cuts (weak waggle taps don't spray gore!)
    if (bCleanCut)
        SpawnMeleeBloodSpray(BoneWorldPos, Dir, (bHeavySwing || bHeadHit), bKilledZed);

    // Physical Hit-Stop ("Blade Bite") on Zed contact: brief visual freeze makes hits feel weighty & kills sawing!
    if (Rig.DualMelee != None)
    {
        if (!bCleanCut) HitStopDur = 0.016;
        else if (bHeadHit || bKilledZed) HitStopDur = FClamp(0.052 + WeaponWt * 0.003, 0.052, 0.070);
        else if (bHeavySwing) HitStopDur = FClamp(0.046 + WeaponWt * 0.003, 0.046, 0.064);
        else HitStopDur = FClamp(0.036 + WeaponWt * 0.0025, 0.036, 0.050);
        Rig.DualMelee.TriggerHitStop(bIsOffhand, HitStopDur);
    }

    // Loud visceral flesh-slice audio + headshot skull-crack + bloody VR blade skin!
    PlayMeleeHitAudio(Inst, HitPawn, Mode, LightMode, EdgeMul, bHeadHit, bCleanCut, bKilledZed);
    if (bCleanCut && M.BloodyMaterial != None && Vis != None && M.BloodSkinSwitchArray >= 0 && M.BloodSkinSwitchArray < Vis.Skins.Length)
        Vis.Skins[M.BloodSkinSwitchArray] = M.BloodyMaterial;

    // Distinct multi-tier VR haptics so real swings punch hard while rapid waggles feel like dull taps!
    if ((bHeadHit || bKilledZed) && bCleanCut)
    {
        if (bTwoHandedBonus) { Rig.PulseLeft(0.92, 64); Rig.PulseRight(0.96, 68); }
        else if (bIsOffhand != Rig.bCfgLeftHanded) Rig.PulseLeft(0.95, 68);
        else Rig.PulseRight(0.95, 68);
    }
    else if (bHeavySwing && bCleanCut)
    {
        if (bTwoHandedBonus) { Rig.PulseLeft(0.80, 54); Rig.PulseRight(0.85, 58); }
        else if (bIsOffhand != Rig.bCfgLeftHanded) Rig.PulseLeft(0.84, 56);
        else Rig.PulseRight(0.84, 56);
    }
    else if (!bCleanCut)
    {
        // Dull light glancing tap so the player immediately feels it was a weak waggle / flat slap!
        if (bIsOffhand != Rig.bCfgLeftHanded) Rig.PulseLeft(0.24, 16);
        else Rig.PulseRight(0.24, 16);
    }
    else
    {
        if (bTwoHandedBonus) { Rig.PulseLeft(0.62, 38); Rig.PulseRight(0.68, 42); }
        else if (bIsOffhand != Rig.bCfgLeftHanded) Rig.PulseLeft(0.68, 42);
        else Rig.PulseRight(0.68, 42);
    }
    return True;
}

defaultproperties
{
    RemoteRole=ROLE_None
}
