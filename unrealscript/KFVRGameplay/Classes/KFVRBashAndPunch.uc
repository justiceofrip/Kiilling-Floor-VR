// Physical VR fist punching and firearm weapon bashing (inspired by KF2-VR):
//  - Fist punching: clench any free hand (Grip > 0.65) and punch > 2.0 m/s to deal
//    22-38 blunt damage + strong stagger knockback (and break Clot grabs!).
//  - Weapon bashing: swing or shove any held firearm > 2.25 m/s (1.95 m/s two-handed)
//    to pistol-whip (28-42 dmg) or rifle-shove (42-64 dmg) Zeds back when dry or swarmed!
class KFVRBashAndPunch extends Info;

var KFVRWeaponRig Rig;
var bool bPrevValid, bPrevLeftValid, bPrevRightValid, bPrevMuzzleValid;
var int LastInputSerial;
var float LastInputSec;
var vector PrevLeftLocal, PrevRightLocal, PrevMuzzleLocal, PrevLFootLocal, PrevRFootLocal;
var vector PrevLeftWorld, PrevRightWorld, PrevMuzzleWorld, PrevLFootWorld, PrevRFootWorld;
var bool bPrevLFootValid, bPrevRFootValid;
var float NextLeftPunchTime, NextRightPunchTime, NextBashTime, NextLeftKickTime, NextRightKickTime;
var float LeftTravelM, RightTravelM, MuzzleTravelM;
var int PunchHits, BashHits, KickHits;
var Sound FleshHitSound, WallHitSound;

static function int ComputeKickDamage(float SpeedMps)
{
    if (SpeedMps < 2.3) return 0;
    return Clamp(int(28.0 + (SpeedMps - 2.3) * 7.5), 30, 48);
}

static function int ComputePunchDamage(float SpeedMps)
{
    if (SpeedMps < 2.0) return 0;
    return Clamp(int(20.0 + (SpeedMps - 2.0) * 6.5), 22, 38);
}

static function int ComputeBashDamage(float SpeedMps, bool bHeavyOrTwoHand)
{
    if (bHeavyOrTwoHand)
    {
        if (SpeedMps < 1.95) return 0;
        return Clamp(int(40.0 + (SpeedMps - 1.95) * 9.0), 42, 64);
    }
    if (SpeedMps < 2.25) return 0;
    return Clamp(int(26.0 + (SpeedMps - 2.25) * 6.5), 28, 42);
}

function ResetMotion()
{
    bPrevValid = False;
    bPrevLeftValid = False;
    bPrevRightValid = False;
    bPrevMuzzleValid = False;
    bPrevLFootValid = False;
    bPrevRFootValid = False;
    LastInputSerial = 0;
    LastInputSec = 0;
    LeftTravelM = 0.0;
    RightTravelM = 0.0;
    MuzzleTravelM = 0.0;
}

function EnsureSounds()
{
    if (FleshHitSound == None)
        FleshHitSound = Sound(DynamicLoadObject("KF_AxeSnd.Axe_HitFlesh", class'Sound', True));
    if (WallHitSound == None)
        WallHitSound = Sound(DynamicLoadObject("KF_AxeSnd.Axe_HitConc", class'Sound', True));
}

function bool IsFreeForPunch(bool bLeft)
{
    local bool bIsOffhand;
    if (Rig == None) return False;
    bIsOffhand = (bLeft != Rig.bCfgLeftHanded);

    if (!bIsOffhand)
    {
        // Dominant hand can punch whenever weapon is holstered (unarmed).
        return Rig.bHolstered;
    }

    // Offhand can punch anytime it isn't holding a gun/mag/slide/support/tool/door.
    if (!Rig.bHolstered && KFVRTrackedDualies(Rig.Gun) != None) return False;
    if (Rig.bSupportHeld || Rig.bPistolSupportHeld) return False;
    if (Rig.OffhandTools != None && Rig.OffhandTools.IsHolding()) return False;
    if (Rig.DoorControl != None && Rig.DoorControl.bGrabbed && Rig.DoorControl.bGrabHandLeft == bLeft) return False;
    if (Rig.ManualReload != None && Rig.ManualReload.Gun == Rig.Gun
        && (Rig.ManualReload.HeldMagazine > 0 || Rig.ManualReload.bSlideHeld
            || Rig.ManualReload.bMagazinePullHeld || Rig.ManualReload.bMagazineSeatHeld))
        return False;
    if (Rig.ChamberReload != None && Rig.ChamberReload.Gun == Rig.Gun && Rig.ChamberReload.ReservesOffhand())
        return False;
    if (Rig.UniversalReload != None && Rig.UniversalReload.Gun == Rig.Gun && Rig.UniversalReload.ReservesOffhand())
        return False;
    return True;
}

function bool IsBashableFirearm(KFWeapon W)
{
    if (W == None) return False;
    if (KFMeleeGun(W) != None || W.Class == class'Frag'
        || Syringe(W) != None || Welder(W) != None)
        return False;
    return True;
}

function bool ApplyImpact(Actor Hit, vector Pos, vector Dir, int Damage, float PushForce, bool bIsBash, bool bLeftHand, bool bTwoHand)
{
    local Pawn Inst;
    local KFMonster Zed;
    local vector Momentum;

    Inst = Rig.PC.Pawn;
    if (Inst == None || Hit == None || Hit == Inst || Hit.bDeleteMe) return False;
    if (Hit.IsA('ExtendedZCollision') && KFMonster(Hit.Base) != None) Hit = Hit.Base;

    // Never friendly-fire teammates with melee bash/punch; hit Zeds or sandbox target only.
    Zed = KFMonster(Hit);
    if (Zed == None && KFVRMeleeTarget(Hit) == None) return False;
    if (Zed != None && Zed.Health <= 0) return False;

    EnsureSounds();
    Momentum = Normal(Dir) * PushForce + vect(0, 0, 4400.0);

    // Extra stagger shove when breaking free of a Clot grab!
    if (KFPawn(Inst) != None && KFPawn(Inst).bMovementDisabled)
        Momentum *= 1.35;

    if (Level.NetMode != NM_Client)
    {
        Hit.TakeDamage(Damage, Inst, Pos, Momentum, class'DamTypeBat');
        if (Zed != None && Zed.Health > 0 && Zed.Physics == PHYS_Walking)
            Zed.Velocity += Normal(Dir) * FClamp(PushForce * 0.011, 140.0, 320.0) + vect(0, 0, 95.0);
    }
    else if (Rig != None && Rig.BodyReplica != None && Zed != None)
    {
        Rig.BodyReplica.ServerVRBashStrike(Zed, Pos, Normal(Dir), bIsBash);
    }

    if (FleshHitSound != None)
        Inst.PlaySound(FleshHitSound, SLOT_Interact, 1.0, , 120.0);

    if (bIsBash)
    {
        BashHits++;
        if (Rig.bCfgLeftHanded)
        {
            Rig.PulseLeft(0.82, 52);
            if (bTwoHand) Rig.PulseRight(0.60, 38);
        }
        else
        {
            Rig.PulseRight(0.82, 52);
            if (bTwoHand) Rig.PulseLeft(0.60, 38);
        }
    }
    else
    {
        PunchHits++;
        if (bLeftHand) Rig.PulseLeft(0.70, 42);
        else Rig.PulseRight(0.70, 42);
    }
    return True;
}

function bool TryKickSweep(bool bLeftFoot, vector PrevWorld, vector CurWorld, vector VelWorld, float SpeedMps)
{
    local Pawn Inst;
    local Actor Hit, Blocker;
    local vector HitLoc, HitNorm, OccLoc, OccNorm, EndPos, Extent, PelvisPos;
    local float Units;
    local int Dmg;

    Inst = Rig.PC.Pawn;
    if (Inst == None) return False;
    Dmg = ComputeKickDamage(SpeedMps);
    if (Dmg <= 0) return False;

    Units = Rig.Tracking.UnitsPerMetre;
    PelvisPos = Inst.Location + vect(0, 0, 10.0);
    Blocker = Inst.Trace(OccLoc, OccNorm, CurWorld, PelvisPos, False);
    if (Blocker != None) return False;

    Extent = vect(1, 1, 1) * (0.12 * Units);
    EndPos = CurWorld + Normal(VelWorld) * (0.10 * Units);
    Hit = Inst.Trace(HitLoc, HitNorm, EndPos, PrevWorld, True, Extent);
    if (Hit == None || Hit == Inst) return False;

    Blocker = Inst.Trace(OccLoc, OccNorm, HitLoc, PelvisPos, False);
    if (Blocker != None && Blocker != Hit && Blocker != Hit.Base) return False;

    if (ApplyImpact(Hit, HitLoc, VelWorld, Dmg, 26000.0, True, bLeftFoot, True))
    {
        KickHits++;
        return True;
    }
    return False;
}

function bool TryPunchSweep(bool bLeft, vector PrevWorld, vector CurWorld, vector VelWorld, float SpeedMps)
{
    local Pawn Inst;
    local Actor Hit, Blocker;
    local vector HitLoc, HitNorm, OccLoc, OccNorm, EndPos, Extent;
    local float Units;
    local int Dmg;

    Inst = Rig.PC.Pawn;
    if (Inst == None) return False;
    Dmg = ComputePunchDamage(SpeedMps);
    if (Dmg <= 0) return False;

    Units = Rig.Tracking.UnitsPerMetre;
    // Wall occlusion guard
    Blocker = Inst.Trace(OccLoc, OccNorm, CurWorld, Rig.Tracking.HeadPosition, False);
    if (Blocker != None) return False;

    Extent = vect(1, 1, 1) * (0.10 * Units);
    EndPos = CurWorld + Normal(VelWorld) * (0.08 * Units);
    Hit = Inst.Trace(HitLoc, HitNorm, EndPos, PrevWorld, True, Extent);
    if (Hit == None || Hit == Inst) return False;

    Blocker = Inst.Trace(OccLoc, OccNorm, HitLoc, Rig.Tracking.HeadPosition, False);
    if (Blocker != None && Blocker != Hit && Blocker != Hit.Base) return False;

    return ApplyImpact(Hit, HitLoc, VelWorld, Dmg, 18500.0, False, bLeft, False);
}

function bool TryWeaponBashSweep(vector PrevGrip, vector CurGrip, vector PrevMuzzle, vector CurMuzzle, vector VelWorld, float SpeedMps, bool bHeavyOrTwoHand)
{
    local Pawn Inst;
    local Actor Hit, Blocker;
    local vector HitLoc, HitNorm, OccLoc, OccNorm, PFrom, PTo, Extent;
    local float Units, Alpha, PushForce;
    local int Idx, Dmg;

    Inst = Rig.PC.Pawn;
    if (Inst == None) return False;
    Dmg = ComputeBashDamage(SpeedMps, bHeavyOrTwoHand);
    if (Dmg <= 0) return False;

    Units = Rig.Tracking.UnitsPerMetre;
    Blocker = Inst.Trace(OccLoc, OccNorm, CurGrip, Rig.Tracking.HeadPosition, False);
    if (Blocker != None) return False;

    Extent = vect(1, 1, 1) * (0.095 * Units);
    // Sweep 4 segments along the weapon body from muzzle back to grip
    for (Idx = 3; Idx >= 0; Idx--)
    {
        Alpha = float(Idx) / 3.0;
        PFrom = PrevGrip + (PrevMuzzle - PrevGrip) * Alpha;
        PTo = CurGrip + (CurMuzzle - CurGrip) * Alpha + Normal(VelWorld) * (0.06 * Units);
        Hit = Inst.Trace(HitLoc, HitNorm, PTo, PFrom, True, Extent);
        if (Hit == None || Hit == Inst) continue;
        Blocker = Inst.Trace(OccLoc, OccNorm, HitLoc, CurGrip, False);
        if (Blocker != None && Blocker != Hit && Blocker != Hit.Base) continue;
        if (Hit.IsA('ExtendedZCollision') && KFMonster(Hit.Base) != None) Hit = Hit.Base;
        if (KFMonster(Hit) == None && KFVRMeleeTarget(Hit) == None) continue;

        PushForce = 24000.0;
        if (bHeavyOrTwoHand) PushForce = 30000.0;
        return ApplyImpact(Hit, HitLoc, VelWorld, Dmg, PushForce, True, Rig.bCfgLeftHanded, Rig.bSupportHeld || Rig.bPistolSupportHeld);
    }
    return False;
}

function Update(KFVRWeaponRig R, float RealDelta)
{
    local float Now, Dt, Units, LSpeed, RSpeed, MSpeed, BashSpeed, LFSpeed, RFSpeed;
    local bool bLeftTracked, bRightTracked, bMuzzleOk, bHeavyBash, bLFootTracked, bRFootTracked;
    local vector LWorld, RWorld, MWorld, LLocal, RLocal, MLocal;
    local vector LFWorld, RFWorld, LFLocal, RFLocal, LFVelLocal, RFVelLocal;
    local vector LVelLocal, RVelLocal, MVelLocal, LVelWorld, RVelWorld, BashVelWorld;
    local rotator TorsoRot;

    Rig = R;
    if (R == None || !R.bTracking || R.PC == None || R.PC.Pawn == None || R.PC.Pawn.Health <= 0
        || R.bRigEditMode || R.bFbtCalibrating || (R.Trader != None && R.Trader.bOpen) || R.IsModalMenuOpen())
    {
        ResetMotion();
        return;
    }

    Now = R.Tracking.InputSeconds;
    if (R.Tracking.InputSerial <= 0 || !(Now >= 0 && Now <= 1000000000))
    {
        ResetMotion();
        return;
    }
    if (bPrevValid && (R.Tracking.InputSerial <= LastInputSerial || Now <= LastInputSec))
        return;

    Units = R.Tracking.UnitsPerMetre;
    TorsoRot = R.GetTorsoRotation();
    bLeftTracked = (R.Tracking.Flags & 1) != 0;
    bRightTracked = (R.Tracking.Flags & 2) != 0;
    bLFootTracked = (R.FbtActiveFlags & 2) != 0;
    bRFootTracked = (R.FbtActiveFlags & 4) != 0;
    bMuzzleOk = !R.bHolstered && R.DominantTracked() && IsBashableFirearm(R.Gun) && VSize(R.MuzzleLocation - R.DominantHandPosition()) < 1.3 * Units;

    LWorld = R.Tracking.LeftPosition;
    RWorld = R.Tracking.RightPosition;
    MWorld = R.MuzzleLocation;
    LFWorld = R.FbtLFootWorld;
    RFWorld = R.FbtRFootWorld;
    // Head-relative local coordinates cancel 100% of thumbstick walking/sprinting/slopes!
    LLocal = ((LWorld - R.Tracking.HeadPosition) << TorsoRot) / Units;
    RLocal = ((RWorld - R.Tracking.HeadPosition) << TorsoRot) / Units;
    MLocal = ((MWorld - R.Tracking.HeadPosition) << TorsoRot) / Units;
    LFLocal = ((LFWorld - R.Tracking.HeadPosition) << TorsoRot) / Units;
    RFLocal = ((RFWorld - R.Tracking.HeadPosition) << TorsoRot) / Units;

    if (!bPrevValid)
    {
        bPrevValid = True;
        LastInputSerial = R.Tracking.InputSerial;
        LastInputSec = Now;
        bPrevLeftValid = bLeftTracked; PrevLeftLocal = LLocal; PrevLeftWorld = LWorld;
        bPrevRightValid = bRightTracked; PrevRightLocal = RLocal; PrevRightWorld = RWorld;
        bPrevMuzzleValid = bMuzzleOk; PrevMuzzleLocal = MLocal; PrevMuzzleWorld = MWorld;
        bPrevLFootValid = bLFootTracked; PrevLFootLocal = LFLocal; PrevLFootWorld = LFWorld;
        bPrevRFootValid = bRFootTracked; PrevRFootLocal = RFLocal; PrevRFootWorld = RFWorld;
        return;
    }

    Dt = Now - LastInputSec;
    LastInputSerial = R.Tracking.InputSerial;
    LastInputSec = Now;

    if (Dt >= 0.004 && Dt <= 0.15)
    {
        // Accumulate head-relative physical strike travel (requires >= 10 cm intentional punch/shove!)
        if (bLeftTracked && bPrevLeftValid)
        {
            LSpeed = VSize(LLocal - PrevLeftLocal) / Dt;
            if (LSpeed >= 0.55) LeftTravelM = FMin(1.0, LeftTravelM + VSize(LLocal - PrevLeftLocal));
            else LeftTravelM = 0.0;
        }
        else LeftTravelM = 0.0;

        if (bRightTracked && bPrevRightValid)
        {
            RSpeed = VSize(RLocal - PrevRightLocal) / Dt;
            if (RSpeed >= 0.55) RightTravelM = FMin(1.0, RightTravelM + VSize(RLocal - PrevRightLocal));
            else RightTravelM = 0.0;
        }
        else RightTravelM = 0.0;

        if (bMuzzleOk && bPrevMuzzleValid)
        {
            MSpeed = VSize(MLocal - PrevMuzzleLocal) / Dt;
            if (MSpeed >= 0.55) MuzzleTravelM = FMin(1.0, MuzzleTravelM + VSize(MLocal - PrevMuzzleLocal));
            else MuzzleTravelM = 0.0;
        }
        else MuzzleTravelM = 0.0;

        // 1. Left-hand fist punch
        if (bLeftTracked && bPrevLeftValid && Now >= NextLeftPunchTime
            && R.Tracking.LeftGrip > 0.65 && IsFreeForPunch(True))
        {
            LVelLocal = (LLocal - PrevLeftLocal) / Dt;
            LSpeed = VSize(LVelLocal);
            if (LSpeed >= 2.0 && LSpeed <= 16.0 && LeftTravelM >= 0.10)
            {
                LVelWorld = LVelLocal >> TorsoRot;
                if (TryPunchSweep(True, PrevLeftWorld, LWorld, LVelWorld, LSpeed))
                {
                    NextLeftPunchTime = Now + 0.38;
                    LeftTravelM = 0.0;
                }
            }
        }

        // 2. Right-hand fist punch
        if (bRightTracked && bPrevRightValid && Now >= NextRightPunchTime
            && R.Tracking.RightGrip > 0.65 && IsFreeForPunch(False))
        {
            RVelLocal = (RLocal - PrevRightLocal) / Dt;
            RSpeed = VSize(RVelLocal);
            if (RSpeed >= 2.0 && RSpeed <= 16.0 && RightTravelM >= 0.10)
            {
                RVelWorld = RVelLocal >> TorsoRot;
                if (TryPunchSweep(False, PrevRightWorld, RWorld, RVelWorld, RSpeed))
                {
                    NextRightPunchTime = Now + 0.38;
                    RightTravelM = 0.0;
                }
            }
        }

        // 3. Firearm weapon bash (pistol whip / rifle buttstock / shotgun shove)
        if (bMuzzleOk && bPrevMuzzleValid && Now >= NextBashTime)
        {
            if (R.bCfgLeftHanded && bLeftTracked && bPrevLeftValid)
            {
                RVelLocal = (LLocal - PrevLeftLocal) / Dt;
                RSpeed = VSize(RVelLocal);
                MVelLocal = (MLocal - PrevMuzzleLocal) / Dt;
                MSpeed = VSize(MVelLocal);
                BashSpeed = FMax(RSpeed, MSpeed);
                if (MSpeed >= RSpeed) BashVelWorld = MVelLocal >> TorsoRot;
                else BashVelWorld = RVelLocal >> TorsoRot;
                bHeavyBash = R.bSupportHeld || class'KFVRWeaponEffects'.static.IsHeavyWeapon(R.Gun);
                if (BashSpeed <= 18.0 && FMax(LeftTravelM, MuzzleTravelM) >= 0.12
                    && TryWeaponBashSweep(PrevLeftWorld, LWorld, PrevMuzzleWorld, MWorld, BashVelWorld, BashSpeed, bHeavyBash))
                {
                    NextBashTime = Now + 0.46;
                    LeftTravelM = 0.0; MuzzleTravelM = 0.0;
                }
            }
            else if (!R.bCfgLeftHanded && bRightTracked && bPrevRightValid)
            {
                RVelLocal = (RLocal - PrevRightLocal) / Dt;
                RSpeed = VSize(RVelLocal);
                MVelLocal = (MLocal - PrevMuzzleLocal) / Dt;
                MSpeed = VSize(MVelLocal);
                BashSpeed = FMax(RSpeed, MSpeed);
                if (MSpeed >= RSpeed) BashVelWorld = MVelLocal >> TorsoRot;
                else BashVelWorld = RVelLocal >> TorsoRot;
                bHeavyBash = R.bSupportHeld || class'KFVRWeaponEffects'.static.IsHeavyWeapon(R.Gun);
                if (BashSpeed <= 18.0 && FMax(RightTravelM, MuzzleTravelM) >= 0.12
                    && TryWeaponBashSweep(PrevRightWorld, RWorld, PrevMuzzleWorld, MWorld, BashVelWorld, BashSpeed, bHeavyBash))
                {
                    NextBashTime = Now + 0.46;
                    RightTravelM = 0.0; MuzzleTravelM = 0.0;
                }
            }
        }
        // 4. Physical FBT Zed Kicks (Left & Right Foot Trackers!)
        if (bLFootTracked && bPrevLFootValid && Now >= NextLeftKickTime)
        {
            LFVelLocal = (LFLocal - PrevLFootLocal) / Dt;
            LFSpeed = VSize(LFVelLocal);
            if (LFSpeed >= 2.3 && LFSpeed <= 16.0)
            {
                if (TryKickSweep(True, PrevLFootWorld, LFWorld, LFVelLocal >> TorsoRot, LFSpeed))
                    NextLeftKickTime = Now + 0.48;
            }
        }
        if (bRFootTracked && bPrevRFootValid && Now >= NextRightKickTime)
        {
            RFVelLocal = (RFLocal - PrevRFootLocal) / Dt;
            RFSpeed = VSize(RFVelLocal);
            if (RFSpeed >= 2.3 && RFSpeed <= 16.0)
            {
                if (TryKickSweep(False, PrevRFootWorld, RFWorld, RFVelLocal >> TorsoRot, RFSpeed))
                    NextRightKickTime = Now + 0.48;
            }
        }
    }

    bPrevLeftValid = bLeftTracked; PrevLeftLocal = LLocal; PrevLeftWorld = LWorld;
    bPrevRightValid = bRightTracked; PrevRightLocal = RLocal; PrevRightWorld = RWorld;
    bPrevMuzzleValid = bMuzzleOk; PrevMuzzleLocal = MLocal; PrevMuzzleWorld = MWorld;
    bPrevLFootValid = bLFootTracked; PrevLFootLocal = LFLocal; PrevLFootWorld = LFWorld;
    bPrevRFootValid = bRFootTracked; PrevRFootLocal = RFLocal; PrevRFootWorld = RFWorld;
}

defaultproperties
{
    RemoteRole=ROLE_None
}
