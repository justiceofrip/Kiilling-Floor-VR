// Universal physical VR melee handler for ALL Killing Floor KFMeleeGun classes
// (Katana, Fire Axe, Claymore, Machete, Dwarf Axe, Scythe, Bat, etc.).
// Uses exact UKX blade-edge swept traces, multi-Zed cleave arcs, two-handed heavy chops,
// independent dual-wield offhand support, and true 3D bone-matched directional limb gibbing
// & decapitation (head, left/right arms, left/right legs launching along your swing vector!).
class KFVRPhysicalMelee extends Info;

var KFVRWeaponRig Rig;
var KFMeleeGun ActiveMelee;
var KFVRMeleeState Motion;
var bool bMotionArmed, bArmSettling, bMotionSampled, bHeavySwing, bOffhandInstance;
var vector ArmPoint, BladeBase, BladeTip, GripOriginLocal, LiveSwingDir;
var float ArmTime, LastMotionTime, WindowUntil, SwingSpeed, LastOriginTimeSynced, SlowHoldTime;
var float SwingFatigue, LastFatigueUpdateTime, LastHandTravelM, LastTipTravelM, LastSwingQuality;
var int LastMotionSerial, SwingCount, HitCount, MaxCleaveTargets;
var Pawn HitPawns[4];
var int HitPawnsCount;
var Sound HeadShotCrunchSound;

function ResetMotion()
{
    if (Motion != None) Motion.ResetTracking();
    WindowUntil = 0; SwingSpeed = 0; SlowHoldTime = 0; LiveSwingDir = vect(0, 0, 0);
    bMotionArmed = False; bArmSettling = False;
    bMotionSampled = False; bHeavySwing = False;
    LastMotionSerial = 0; LastMotionTime = 0; LastOriginTimeSynced = -1.0;
    LastHandTravelM = 0; LastTipTravelM = 0; LastSwingQuality = 1.0; MaxCleaveTargets = 2;
    HitPawnsCount = 0;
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

function bool AlreadyHitThisSwing(Pawn P)
{
    local int I;
    for (I = 0; I < HitPawnsCount; I++)
        if (HitPawns[I] == P) return True;
    return False;
}

function RecordHitPawn(Pawn P)
{
    if (P == None || HitPawnsCount >= 4) return;
    HitPawns[HitPawnsCount] = P;
    HitPawnsCount++;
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
    local vector GripPos, TipPos, BasePos, LocalTip, LocalBase, LocalGrip, StartTip, StartBase;
    local KFMeleeFire LightMode, HeavyMode, UseMode;
    local float Now, BladeLenM, FireRateInterval, HeavyFireInterval, SweepSeconds, RealDt, WeaponWt;
    local bool Strike, bTracked, bDualActiveNow;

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

    // Use the EXACT calibrated UKX cutting blade segment (Base -> Tip) instead of blind AimRotation!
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

    // Smooth real-time decay of subtle anti-flail fatigue (~0.5s pause resets combo cleanly!)
    if (LastFatigueUpdateTime > 0.0 && Now > LastFatigueUpdateTime)
        RealDt = FClamp(Now - LastFatigueUpdateTime, 0.0, 0.25);
    else
        RealDt = 0.016;
    LastFatigueUpdateTime = Now;
    SwingFatigue = FMax(0.0, SwingFatigue - RealDt * 0.38);

    bMotionSampled = True; LastMotionSerial = R.Tracking.InputSerial; LastMotionTime = Now;

    if (!bIsOffhand && VSize(GripPos - R.DockPosition(3)) < R.GetSlotRadius(3) * R.Tracking.UnitsPerMetre)
    { ResetMotion(); return; }
    if (Motion == None) Motion = new(None) class'KFVRMeleeState';

    LightMode = KFMeleeFire(M.GetFireMode(0));
    HeavyMode = KFMeleeFire(M.GetFireMode(1));
    if (LightMode == None) return;

    LocalTip = ((TipPos - R.PC.Pawn.Location) << R.Tracking.BodyRotation) / R.Tracking.UnitsPerMetre;
    LocalBase = ((BasePos - R.PC.Pawn.Location) << R.Tracking.BodyRotation) / R.Tracking.UnitsPerMetre;
    LocalGrip = ((GripPos - R.PC.Pawn.Location) << R.Tracking.BodyRotation) / R.Tracking.UnitsPerMetre;

    if (!bMotionArmed)
    {
        if (!bArmSettling || VSize(LocalTip - ArmPoint) > 0.035)
        { bArmSettling = True; ArmPoint = LocalTip; ArmTime = Now; return; }
        if (Now - ArmTime < 0.12) return;
        bMotionArmed = True; Motion.ResetTracking();
        GripOriginLocal = LocalGrip; LastOriginTimeSynced = -1.0;
    }

    // Track exact arm/hand origin synchronized to Motion.OriginTime so wrist flicks can't spoof arm swings!
    if (!Motion.bValid || Abs(Motion.OriginTime - LastOriginTimeSynced) > 0.0001)
    {
        GripOriginLocal = LocalGrip;
        LastOriginTimeSynced = Motion.OriginTime;
    }

    // Re-arm smoothly between combos once the previous contact window & stock cooldown end:
    // prevents the old linear retraction lock from eating vertical/diagonal/follow-up swings!
    if (Motion.bValid && Motion.bLocked && Now >= WindowUntil && Level.TimeSeconds >= Motion.NextStrike)
    {
        if (Motion.Speed < 0.75) SlowHoldTime += RealDt;
        else SlowHoldTime = 0.0;
        if (SlowHoldTime >= 0.045
            || (VSize(LocalTip - Motion.Last) > 0.004 && (Normal(LocalTip - Motion.Last) dot Motion.Direction) < 0.30)
            || Now >= WindowUntil + 0.08)
        {
            Motion.ForceUnlockAndRebase(Motion.Last, Motion.LastBase, Motion.LastTime);
            GripOriginLocal = LocalGrip;
            LastOriginTimeSynced = Motion.OriginTime;
            SlowHoldTime = 0.0;
        }
    }

    // Compensate for Zed-Time (Level.TimeDilation ~ 0.2) so VR swings stay responsive in real time!
    FireRateInterval = FMax(0.16, LightMode.default.FireRate / FMax(0.2, LightMode.GetFireSpeed())) * FClamp(Level.TimeDilation, 0.2, 1.0);
    Strike = Motion.Sample(LocalTip, Now, Level.TimeSeconds, FireRateInterval, LocalBase);
    if (Abs(Motion.OriginTime - LastOriginTimeSynced) > 0.0001 && !Strike)
    {
        GripOriginLocal = LocalGrip;
        LastOriginTimeSynced = Motion.OriginTime;
    }
    SwingSpeed = Motion.Speed * FMax(0.4, SpeedMul);

    bDualActiveNow = bIsOffhand || (R.DualMelee != None && R.DualMelee.bDualActive);
    WeaponWt = Vis.MeleeWeight;
    if (!Vis.bMeleeCalibrated) WeaponWt = M.Weight;

    if (Strike)
    {
        SwingCount++;
        HitPawnsCount = 0;
        WindowUntil = Now + 0.26;
        SlowHoldTime = 0.0;
        LiveSwingDir = Motion.Direction;
        LastHandTravelM = VSize(LocalGrip - GripOriginLocal);
        LastTipTravelM = Motion.LastStrikeTipDist;
        LastSwingQuality = ComputeSwingSpeedDamageScale(SwingSpeed, LastHandTravelM, LastTipTravelM);

        // True Heavy Chop requires real arm commitment (no wrist-flick or heavy dual-wield stun spam!)
        bHeavySwing = (HeavyMode != None)
            && QualifiesForHeavyChop(WeaponWt, SwingSpeed, LastHandTravelM, LastTipTravelM, bTwoHandedBonus, bDualActiveNow, SwingFatigue);

        if (bHeavySwing)
        {
            // Enforce stock KF1 HeavyMode.FireRate cooldown on heavy decap/stun chops!
            HeavyFireInterval = FMax(FireRateInterval, HeavyMode.default.FireRate / FMax(0.2, HeavyMode.GetFireSpeed())) * FClamp(Level.TimeDilation, 0.2, 1.0);
            Motion.ExtendCooldown(Level.TimeSeconds, HeavyFireInterval);
            SwingFatigue = FMin(2.0, SwingFatigue + 0.30);
            MaxCleaveTargets = 3;
            UseMode = HeavyMode;
        }
        else
        {
            SwingFatigue = FMin(2.0, SwingFatigue + 0.24);
            if (bTwoHandedBonus) MaxCleaveTargets = 3;
            else MaxCleaveTargets = 2;
            UseMode = LightMode;
        }

        if (UseMode.FireSound == None && UseMode.default.FireSoundRef != "")
            UseMode.static.PreloadAssets(UseMode);
        if (UseMode.FireSound != None)
            M.PlayOwnedSound(UseMode.FireSound, SLOT_Interact, FClamp(UseMode.TransientSoundVolume, 0.4, 1.25), , UseMode.TransientSoundRadius, , False);
        StartTip = Motion.SweepFrom; StartBase = Motion.SweepBase; SweepSeconds = Motion.SweepSeconds;
    }
    else
    {
        StartTip = Motion.Previous; StartBase = Motion.PreviousBase; SweepSeconds = Motion.StepSeconds;
        // Follow natural curved VR swing arcs (90-140 deg shoulder/elbow arcs!) instead of killing
        // WindowUntil on the initial frozen windup direction; only stop on true reversal or full stop.
        if (Now < WindowUntil)
        {
            if (Motion.Speed < 0.45)
            {
                SlowHoldTime += RealDt;
                if (SlowHoldTime >= 0.05) WindowUntil = 0;
            }
            else
            {
                SlowHoldTime = 0.0;
                if (VSize(LocalTip - Motion.Previous) > 0.002)
                {
                    if (VSize(LiveSwingDir) > 0.1 && (Normal(LocalTip - Motion.Previous) dot LiveSwingDir) < -0.35)
                        WindowUntil = 0;
                    else
                        LiveSwingDir = Normal(LiveSwingDir * 0.55 + Normal(LocalTip - Motion.Previous) * 0.45);
                }
            }
        }
    }

    // Multi-Zed cleave arc (2 Zeds 1H / 3 Zeds 2H or heavy, with progressive cleave damage falloff!)
    if ((Strike || (Motion.bMoved && Motion.Speed >= 0.75)) && Now < WindowUntil && HitPawnsCount < MaxCleaveTargets)
    {
        UseMode = LightMode;
        if (bHeavySwing && HeavyMode != None) UseMode = HeavyMode;
        if (PerformSweep(M, Vis, UseMode, LightMode, bIsOffhand, bTwoHandedBonus, bDualActiveNow, WeaponWt,
            R.PC.Pawn.Location + ((StartTip * R.Tracking.UnitsPerMetre) >> R.Tracking.BodyRotation), TipPos,
            R.PC.Pawn.Location + ((StartBase * R.Tracking.UnitsPerMetre) >> R.Tracking.BodyRotation), BasePos,
            GripPos, SweepSeconds))
        {
            HitCount++;
        }
    }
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

function bool PerformSweep(KFMeleeGun M, KFVRWeaponVisual Vis, KFMeleeFire Mode, KFMeleeFire LightMode, bool bIsOffhand, bool bTwoHandedBonus, bool bDualActiveNow, float WeaponWt,
    vector FromTip, vector ToTip, vector FromBase, vector ToBase, vector Grip, float Seconds)
{
    local Pawn Inst, HitPawn;
    local KFMonster Zed;
    local Actor Hit, Blocker, BestPawn, BestWorld;
    local vector Pos, HitNorm, OccPos, OccNorm, TraceFrom, TraceTo, Extent, Dir, BoneWorldPos;
    local vector BestPawnPos, BestPawnNorm, BestPawnDir, BestWorldPos, BestWorldNorm, BestWorldDir;
    local name HitBone;
    local byte HeadFlag;
    local int Intervals, Idx, Dmg, CleaveOrder;
    local float LenM, ContactR, MinPtSpeed, StanceMul, EdgeMul, CleaveMul, FatigueMul, TotalMul, HitStopDur;
    local bool Backstab, bHeadHit, bWasAlive, bDirectHeadCol, bBestPawnHeadCol, bCleanCut, bKilledZed;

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
    MinPtSpeed = 1.0;
    if (SwingSpeed >= 1.2) MinPtSpeed = 0.45; // Inner blade points stay live during fast swings for point-blank Zeds!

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
            if (AlreadyHitThisSwing(Pawn(Hit))) continue;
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
    if (BestPawn == None && SwingSpeed >= 1.15 && VSize(ToTip - Grip) > 2.0)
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
            if (Pawn(Hit) != None && Pawn(Hit).Health > 0 && !AlreadyHitThisSwing(Pawn(Hit)))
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
        Hit = BestWorld; Pos = BestWorldPos; HitNorm = BestWorldNorm; Dir = BestWorldDir; bDirectHeadCol = False;
    }
    else
    {
        return False;
    }

    HitPawn = Pawn(Hit);
    if (HitPawn != None && AlreadyHitThisSwing(HitPawn)) return False;
    CleaveOrder = HitPawnsCount;
    if (HitPawn != None) RecordHitPawn(HitPawn);
    else WindowUntil = 0; // Solid wall hit ends the swing arc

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

    // Cohesive physical melee balance:
    //  Swing speed + arm arc * 1H/2H/Dual stance * UKX blade edge alignment * cleave falloff * anti-flail fatigue!
    StanceMul  = ComputeStanceDamageScale(WeaponWt, bTwoHandedBonus, bDualActiveNow);
    EdgeMul    = ComputeEdgeAlignmentScale(Dir, Vis.GetMeleeFlatWorldNormal(), Vis.bMeleeBlunt);
    CleaveMul  = ComputeCleaveFalloff(CleaveOrder);
    FatigueMul = ComputeSwingFatigueScale(SwingFatigue);
    TotalMul   = FClamp(LastSwingQuality * StanceMul * EdgeMul * CleaveMul * FatigueMul, 0.25, 1.25);
    bCleanCut  = (EdgeMul >= 0.72 && LastSwingQuality >= 0.55);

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
        if (bHeavySwing) M.ServerStartFire(1);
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

    // Immediate unmistakable visual blood burst right where the blade sliced the Zed!
    SpawnMeleeBloodSpray(BoneWorldPos, Dir, (bHeavySwing || bHeadHit) && bCleanCut, bKilledZed);

    // Physical Hit-Stop ("Blade Bite") on Zed contact: brief visual freeze makes hits feel weighty & kills sawing!
    if (Rig.DualMelee != None)
    {
        if (!bCleanCut) HitStopDur = 0.022;
        else if (bHeadHit || bKilledZed) HitStopDur = FClamp(0.052 + WeaponWt * 0.003, 0.052, 0.070);
        else if (bHeavySwing) HitStopDur = FClamp(0.046 + WeaponWt * 0.003, 0.046, 0.064);
        else HitStopDur = FClamp(0.036 + WeaponWt * 0.0025, 0.036, 0.050);
        Rig.DualMelee.TriggerHitStop(bIsOffhand, HitStopDur);
    }

    // Loud visceral flesh-slice audio + headshot skull-crack + bloody VR blade skin!
    PlayMeleeHitAudio(Inst, HitPawn, Mode, LightMode, EdgeMul, bHeadHit, bCleanCut, bKilledZed);
    if (bCleanCut && M.BloodyMaterial != None && Vis != None && M.BloodSkinSwitchArray >= 0 && M.BloodSkinSwitchArray < Vis.Skins.Length)
        Vis.Skins[M.BloodSkinSwitchArray] = M.BloodyMaterial;

    // Distinct multi-tier VR haptics so every real contact feels unmistakable!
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
        // Distinct dull blunt thud so the player still feels contact immediately!
        if (bIsOffhand != Rig.bCfgLeftHanded) Rig.PulseLeft(0.38, 26);
        else Rig.PulseRight(0.38, 26);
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
