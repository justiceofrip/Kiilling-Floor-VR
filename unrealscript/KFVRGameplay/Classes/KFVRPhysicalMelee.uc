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
var vector ArmPoint, BladeBase, BladeTip;
var float ArmTime, LastMotionTime, WindowUntil, SwingSpeed;
var int LastMotionSerial, SwingCount, HitCount;
var Pawn HitPawns[4];
var int HitPawnsCount;

function ResetMotion()
{
    if (Motion != None) Motion.ResetTracking();
    WindowUntil = 0; SwingSpeed = 0; bMotionArmed = False; bArmSettling = False;
    bMotionSampled = False; bHeavySwing = False;
    LastMotionSerial = 0; LastMotionTime = 0;
    HitPawnsCount = 0;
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
    local vector GripPos, TipPos, BasePos, LocalTip, LocalBase, StartTip, StartBase;
    local KFMeleeFire LightMode, HeavyMode, UseMode;
    local float Now, BladeLenM, FireRateInterval, SweepSeconds;
    local bool Strike, bTracked;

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
    bMotionSampled = True; LastMotionSerial = R.Tracking.InputSerial; LastMotionTime = Now;

    if (!bIsOffhand && VSize(GripPos - R.DockPosition(3)) < R.GetSlotRadius(3) * R.Tracking.UnitsPerMetre)
    { ResetMotion(); return; }
    if (Motion == None) Motion = new(None) class'KFVRMeleeState';

    LightMode = KFMeleeFire(M.GetFireMode(0));
    HeavyMode = KFMeleeFire(M.GetFireMode(1));
    if (LightMode == None) return;

    LocalTip = ((TipPos - R.PC.Pawn.Location) << R.Tracking.BodyRotation) / R.Tracking.UnitsPerMetre;
    LocalBase = ((BasePos - R.PC.Pawn.Location) << R.Tracking.BodyRotation) / R.Tracking.UnitsPerMetre;

    if (!bMotionArmed)
    {
        if (!bArmSettling || VSize(LocalTip - ArmPoint) > 0.035)
        { bArmSettling = True; ArmPoint = LocalTip; ArmTime = Now; return; }
        if (Now - ArmTime < 0.12) return;
        bMotionArmed = True; Motion.ResetTracking();
    }

    // Compensate for Zed-Time (Level.TimeDilation ~ 0.2) so VR swings stay responsive in real time!
    FireRateInterval = FMax(0.16, LightMode.default.FireRate / FMax(0.2, LightMode.GetFireSpeed())) * FClamp(Level.TimeDilation, 0.2, 1.0);
    Strike = Motion.Sample(LocalTip, Now, Level.TimeSeconds, FireRateInterval, LocalBase);
    SwingSpeed = Motion.Speed * FMax(0.4, SpeedMul);

    if (Strike)
    {
        SwingCount++;
        HitPawnsCount = 0;
        WindowUntil = Now + 0.20;
        // Two-handed grip OR high-speed chop triggers heavy alt-fire decapitation strike!
        bHeavySwing = (HeavyMode != None) && (bTwoHandedBonus || SwingSpeed >= 3.4);
        UseMode = LightMode;
        if (bHeavySwing) UseMode = HeavyMode;
        if (UseMode.FireSound != None)
            M.PlayOwnedSound(UseMode.FireSound, SLOT_Interact, FClamp(UseMode.TransientSoundVolume, 0.3, 1.2), , UseMode.TransientSoundRadius, , False);
        StartTip = Motion.SweepFrom; StartBase = Motion.SweepBase; SweepSeconds = Motion.SweepSeconds;
    }
    else
    {
        StartTip = Motion.Previous; StartBase = Motion.PreviousBase; SweepSeconds = Motion.StepSeconds;
        if (Now < WindowUntil && !Motion.ContactEligible()) WindowUntil = 0;
    }

    // Multi-Zed cleave arc: allow up to 3 distinct Zeds to be struck cleanly across one swing window!
    if ((Strike || Motion.ContactEligible()) && Now < WindowUntil && HitPawnsCount < 3)
    {
        UseMode = LightMode;
        if (bHeavySwing && HeavyMode != None) UseMode = HeavyMode;
        if (PerformSweep(M, Vis, UseMode, bIsOffhand, bTwoHandedBonus,
            R.PC.Pawn.Location + ((StartTip * R.Tracking.UnitsPerMetre) >> R.Tracking.BodyRotation), TipPos,
            R.PC.Pawn.Location + ((StartBase * R.Tracking.UnitsPerMetre) >> R.Tracking.BodyRotation), BasePos,
            GripPos, SweepSeconds))
        {
            HitCount++;
        }
    }
}

function bool PerformSweep(KFMeleeGun M, KFVRWeaponVisual Vis, KFMeleeFire Mode, bool bIsOffhand, bool bTwoHandedBonus,
    vector FromTip, vector ToTip, vector FromBase, vector ToBase, vector Grip, float Seconds)
{
    local Pawn Inst, HitPawn;
    local KFMonster Zed;
    local Actor Hit, Blocker;
    local vector Pos, HitNorm, OccPos, OccNorm, TraceFrom, TraceTo, Extent, Dir, BoneWorldPos;
    local name HitBone;
    local byte HeadFlag;
    local int Intervals, Idx, Dmg;
    local float LenM, ContactR;
    local bool Backstab, bHeadHit, bWasAlive, bDirectHeadCol;

    Inst = Rig.PC.Pawn;
    if (Inst == None || Mode == None || !(Seconds > 0 && Seconds <= 1.0)) return False;

    // Prevent reaching through solid walls
    Blocker = Inst.Trace(OccPos, OccNorm, Grip, Rig.Tracking.HeadPosition, False);
    if (Blocker != None) return False;

    ContactR = 0.060; // 6.0cm generous physical blade thickness
    LenM = FMax(VSize(FromTip - FromBase), VSize(ToTip - ToBase)) / Rig.Tracking.UnitsPerMetre;
    Intervals = Clamp(class'KFVRMeleeGeometry'.static.TraceIntervals(LenM, ContactR), 3, 18);
    Extent = vect(1, 1, 1) * (ContactR * Rig.Tracking.UnitsPerMetre);
    bDirectHeadCol = False;

    for (Idx = Intervals; Idx >= 0; Idx--)
    {
        TraceFrom = class'KFVRMeleeGeometry'.static.BladePoint(FromBase, FromTip, Idx, Intervals);
        TraceTo = class'KFVRMeleeGeometry'.static.BladePoint(ToBase, ToTip, Idx, Intervals);
        if (!class'KFVRMeleeGeometry'.static.MovingContact(TraceFrom, TraceTo, Seconds, Rig.Tracking.UnitsPerMetre, 1.0)) continue;
        Hit = Inst.Trace(Pos, HitNorm, TraceTo, TraceFrom, True, Extent);
        if (Hit == None || Hit == Inst || Hit == M) continue;
        if (Hit.IsA('ExtendedZCollision') && KFMonster(Hit.Base) != None)
        {
            bDirectHeadCol = True;
            Hit = Hit.Base;
        }
        if (Pawn(Hit) != None && AlreadyHitThisSwing(Pawn(Hit))) { Hit = None; continue; }
        Blocker = Inst.Trace(OccPos, OccNorm, Pos, Grip, False);
        if (Blocker != None && Blocker != Hit && !(Blocker.IsA('ExtendedZCollision') && Blocker.Base == Hit))
        {
            Hit = Blocker; Pos = OccPos; HitNorm = OccNorm; bDirectHeadCol = False;
        }
        Dir = Normal(TraceTo - TraceFrom);
        break;
    }
    if (Hit == None || Hit == Inst || Hit == M || Hit.bDeleteMe) return False;

    HitPawn = Pawn(Hit);
    if (HitPawn != None && AlreadyHitThisSwing(HitPawn)) return False;
    if (HitPawn != None) RecordHitPawn(HitPawn);
    else WindowUntil = 0; // Solid wall hit ends the swing arc

    Zed = KFMonster(Hit);
    Dmg = Mode.MeleeDamage;
    if (VSize(Dir) < 0.1) Dir = Normal(ToTip - FromTip);
    if (VSize(Dir) < 0.1) Dir = vector(Rig.AimRotation);

    Backstab = HitPawn != None && Vehicle(Hit) == None && (Normal(Hit.Location - Inst.Location) dot vector(Hit.Rotation)) > 0;
    if (Backstab) Dmg *= 2;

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
        // Accurate physical VR head cleave receives authentic Berserker headshot impact!
        if (bHeadHit && !Zed.bDecapitated)
            Dmg = int(float(Dmg) * 1.45);
    }

    if (Level.NetMode == NM_Client)
    {
        if (bHeavySwing) M.ServerStartFire(1);
        else M.ServerStartFire(0);
    }
    else
    {
        // Pass exact matched bone world position + strong directional swing momentum!
        Hit.TakeDamage(Dmg, Inst, BoneWorldPos, Dir * 14000.0, Mode.hitDamageClass);

        // Directional Killing-Blow Gibbing & Decapitation (head, arms, legs fly in YOUR swing direction!)
        if (Zed != None && bWasAlive && Zed.Health <= 0 && !Zed.bDeleteMe)
        {
            Zed.TearOffMomentum = Dir * 420.0;
            if (!class'GameInfo'.static.UseLowGore())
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

    // Play fleshy hit sound & turn the VR blade bloody on Zed hit!
    if (HitPawn != None)
    {
        if (Mode.MeleeHitSounds.Length > 0)
            M.PlayOwnedSound(Mode.MeleeHitSounds[Rand(Mode.MeleeHitSounds.Length)], SLOT_None, Mode.MeleeHitVolume, , 120.0);
        if (M.BloodyMaterial != None && Vis != None && M.BloodSkinSwitchArray >= 0 && M.BloodSkinSwitchArray < Vis.Skins.Length)
            Vis.Skins[M.BloodSkinSwitchArray] = M.BloodyMaterial;
    }

    // Directional per-hand haptics (offhand strike pulses offhand, dominant pulses dominant, 2H pulses both!)
    if (bHeavySwing)
    {
        if (bTwoHandedBonus) { Rig.PulseLeft(0.75, 52); Rig.PulseRight(0.78, 56); }
        else if (bIsOffhand != Rig.bCfgLeftHanded) Rig.PulseLeft(0.78, 55);
        else Rig.PulseRight(0.78, 55);
    }
    else
    {
        if (bTwoHandedBonus) { Rig.PulseLeft(0.45, 32); Rig.PulseRight(0.50, 36); }
        else if (bIsOffhand != Rig.bCfgLeftHanded) Rig.PulseLeft(0.50, 34);
        else Rig.PulseRight(0.50, 34);
    }
    return True;
}

defaultproperties
{
    RemoteRole=ROLE_None
}
