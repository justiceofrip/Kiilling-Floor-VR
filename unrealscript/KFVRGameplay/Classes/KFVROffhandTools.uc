// Quick offhand utility QOL: pull the Med Syringe (Slot 4) or Frag Grenade (Slot 6)
// directly with your offhand Grip WITHOUT dropping or holstering your primary firearm!
//  - Offhand Syringe: jab your chest/dominant arm OR pull Offhand Trigger to heal self
//    (or point at an injured teammate + pull Offhand Trigger to heal them).
//  - Offhand Frag: pull Offhand Trigger to pop the pin, release Offhand Grip to throw!
//    Release Grip without popping the pin to stow it safely back on your vest.
class KFVROffhandTools extends Info;

var KFVRWeaponRig Rig;
var int HeldTool; // 0 = None, 1 = Syringe, 2 = Frag
var Syringe HeldSyringe;
var Frag HeldFrag;
var KFVRTraderProp ToolProp;
var KFVRThrowMotion ThrowMotion;
var StaticMesh SyringeMesh, FragMesh;
var Sound PinSound, SelfHealSound, TeamHealSound, SyringeGrabSound;
var bool bGripArmed, bGripPrevious, bTriggerArmed, bPinPulled, bPrevSelfContact;
var int LastThrowSerial, OffhandSelfHeals, OffhandTeamHeals, OffhandThrows;
var float NextHealTime, NextThrowTime;
var vector HistVel[8];
var float HistTime[8];
var int HistHead, HistCount;

static function int ComputeOffhandHealAmount(int BaseBoost, float PerkPotency)
{
    local int Amt;
    Amt = int(float(Max(1, BaseBoost)) * FClamp(PerkPotency, 0.5, 4.0) + 0.5);
    return Max(1, Amt);
}

function bool IsHolding()
{
    return HeldTool != 0;
}

function bool IsHoldingWeapon(KFWeapon W)
{
    if (W == None || HeldTool == 0) return False;
    if (HeldTool == 1 && W == HeldSyringe) return True;
    if (HeldTool == 2 && W == HeldFrag) return True;
    return False;
}

function PulseOffhand(float Amp, int Ms)
{
    if (Rig == None) return;
    if (Rig.bCfgLeftHanded) Rig.PulseRight(Amp, Ms);
    else Rig.PulseLeft(Amp, Ms);
}

function Syringe FindOwnedSyringe()
{
    local int I;
    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return None;
    for (I = 0; I < Rig.InventoryCount; I++)
        if (Syringe(Rig.InventoryWeapons[I]) != None && Rig.InventoryWeapons[I].Owner == Rig.PC.Pawn)
            return Syringe(Rig.InventoryWeapons[I]);
    return None;
}

function Frag FindOwnedFrag()
{
    local int I;
    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return None;
    for (I = 0; I < Rig.InventoryCount; I++)
        if (Rig.InventoryWeapons[I] != None && Rig.InventoryWeapons[I].Class == class'Frag'
            && Rig.InventoryWeapons[I].Owner == Rig.PC.Pawn)
            return Frag(Rig.InventoryWeapons[I]);
    return None;
}

function bool ManualReloadBusy()
{
    if (Rig == None) return False;
    if (Rig.ManualReload != None && Rig.ManualReload.Gun == Rig.Gun)
    {
        if (Rig.ManualReload.HeldMagazine > 0 || Rig.ManualReload.bSlideHeld
            || Rig.ManualReload.bMagazinePullHeld || Rig.ManualReload.bMagazineSeatHeld)
            return True;
    }
    if (Rig.ChamberReload != None && Rig.ChamberReload.Gun == Rig.Gun && Rig.ChamberReload.ReservesOffhand())
        return True;
    if (Rig.DualMelee != None && Rig.DualMelee.ReservesOffhand())
        return True;
    return False;
}

// Determine which chest utility (1=Syringe, 2=Frag) the offhand is currently hovering in reach of.
function int CandidateToolInReach()
{
    local Syringe S;
    local Frag F;
    local vector OffPos;
    local float Units, DSyr, DFrag, ReachSyr, ReachFrag;

    if (Rig == None || !Rig.OffhandTracked() || ManualReloadBusy()) return 0;
    if (KFVRTrackedDualies(Rig.Gun) != None && !Rig.bHolstered) return 0;

    Units = Rig.Tracking.UnitsPerMetre;
    OffPos = Rig.OffhandPosition();
    ReachSyr = Rig.GetSlotRadius(4) * Units;
    ReachFrag = Rig.GetSlotRadius(6) * Units;
    DSyr = 99999.0;
    DFrag = 99999.0;

    // When Body Rig is turned OFF (Weapon Wheel Only), keep center-chest Frag Grenades active
    // while disabling chest Syringe holster grab.
    if (!Rig.bCfgRigDisabled)
    {
        S = FindOwnedSyringe();
        if (S != None && (Rig.bHolstered || Rig.Gun != S))
        {
            DSyr = VSize(OffPos - Rig.DockPosition(4));
            // Never accidentally snatch the chest Syringe when reaching for your active weapon's
            // foregrip or 2-handed melee shaft if your offhand is closer to the weapon!
            if (!Rig.bHolstered && Rig.Visual != None && !Rig.Visual.bHidden)
            {
                if (Rig.Visual.bGenericOffhandSupport
                    && VSize(OffPos - (Rig.Visual.Location + ((Rig.Visual.SupportLocal * Rig.Visual.DrawScale) >> Rig.Visual.Rotation))) < DSyr)
                    DSyr = 99999.0;
                else if (Rig.Gun != None && class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(Rig.Gun.Class)
                    && Rig.Visual.bMeleeCalibrated
                    && class'KFVRPhysicalMelee'.static.PointToSegmentDist(OffPos,
                        Rig.Visual.GetMeleeWorldPoint(Rig.Visual.MeleeShaftMin),
                        Rig.Visual.GetMeleeWorldPoint(Rig.Visual.MeleeShaftMax)) < DSyr)
                    DSyr = 99999.0;
            }
        }
    }

    F = FindOwnedFrag();
    if (F != None && F.AmmoAmount(0) > 0 && (Rig.bHolstered || Rig.Gun != F))
        DFrag = VSize(OffPos - Rig.DockPosition(6));

    if (DSyr < ReachSyr && (DFrag >= ReachFrag || DSyr <= DFrag)) return 1;
    if (DFrag < ReachFrag) return 2;
    return 0;
}

function bool ReservesOffhand()
{
    if (HeldTool != 0) return True;
    if (Rig == None || !Rig.bTracking || !Rig.OffhandTracked()) return False;
    if (bGripArmed && Rig.OffhandGrip() > 0.70 && !bGripPrevious && CandidateToolInReach() != 0)
        return True;
    return False;
}

function ResetTool()
{
    HeldTool = 0;
    HeldSyringe = None;
    HeldFrag = None;
    bPinPulled = False;
    bTriggerArmed = False;
    bPrevSelfContact = False;
    LastThrowSerial = 0;
    HistHead = 0; HistCount = 0;
    if (ThrowMotion != None) ThrowMotion.Reset();
    if (ToolProp != None) ToolProp.bHidden = True;
}

function EnsurePropFor(int ToolType)
{
    local StaticMesh SM;
    local Material SkinOv;
    local float Sc;
    local int NadeKind;

    SkinOv = None;
    if (ToolType == 1)
    {
        if (SyringeMesh == None)
            SyringeMesh = class'KFVRHolsterProps'.static.PickupMeshFor(HeldSyringe, Sc);
        if (SyringeMesh == None)
            SyringeMesh = StaticMesh(DynamicLoadObject("KF_pickups_Trip.equipment.Syringe_pickup", class'StaticMesh', True));
        if (SyringeMesh == None)
            SyringeMesh = StaticMesh(DynamicLoadObject("KF_pickups_Trip.Syringe_pickup", class'StaticMesh', True));
        SM = SyringeMesh;
        Sc = 0.68;
    }
    else if (ToolType == 2)
    {
        NadeKind = class'KFVRHolsterProps'.static.PerkGrenadeKindForRig(Rig);
        SM = class'KFVRHolsterProps'.static.GrenadePickupMeshForKind(NadeKind, Sc, SkinOv);
        FragMesh = SM;
    }

    if (SM == None) return;
    if (ToolProp == None) ToolProp = Spawn(class'KFVRTraderProp', self);
    if (ToolProp != None)
    {
        ToolProp.SetupMesh(SM, Sc, True);
        if (SkinOv != None) { ToolProp.Skins.Length = 1; ToolProp.Skins[0] = SkinOv; }
        else ToolProp.Skins.Length = 0;
        ToolProp.AmbientGlow = 42;
        ToolProp.bHidden = False;
    }
}

function bool OffhandTouchingSelf()
{
    local vector X, Y, Z, UpperChest, LowerChest, OffPos;
    local float Units, D;

    if (Rig == None || !Rig.OffhandTracked()) return False;
    Units = Rig.Tracking.UnitsPerMetre;
    GetAxes(Rig.GetTorsoRotation(), X, Y, Z);
    OffPos = Rig.OffhandPosition();
    UpperChest = Rig.Tracking.HeadPosition + (X * 0.05 - Z * 0.30) * Units;
    LowerChest = Rig.Tracking.HeadPosition + (X * 0.05 - Z * 0.50) * Units;
    D = FMin(VSize(OffPos - UpperChest), VSize(OffPos - LowerChest)) / Units;
    if (D < 0.25) return True;
    if (Rig.DominantTracked() && VSize(OffPos - Rig.DominantHandPosition()) / Units < 0.22)
        return True;
    return False;
}

function KFHumanPawn FindOffhandHealee()
{
    local vector StartPos, EndPos, HitLoc, HitNorm;
    local KFHumanPawn Target;
    local float Units;

    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None || !Rig.OffhandTracked()) return None;
    Units = Rig.Tracking.UnitsPerMetre;
    StartPos = Rig.OffhandPosition();
    EndPos = StartPos + vector(Rig.OffhandRotation()) * (0.75 * Units);
    Target = KFHumanPawn(Rig.PC.Pawn.Trace(HitLoc, HitNorm, EndPos, StartPos, True, vect(6, 6, 6)));
    if (Target == None || Target == Rig.PC.Pawn || Target.Health <= 0
        || Target.Health >= Target.HealthMax || !Target.bCanBeHealed
        || VSize(Target.Location - Rig.PC.Pawn.Location) > 155)
        return None;
    return Target;
}

function PlayHealAudio(bool bSelf)
{
    local Sound S;
    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return;
    if (bSelf)
    {
        if (SelfHealSound == None)
            SelfHealSound = Sound(DynamicLoadObject("KF_InventorySnd.Injector_AltFire", class'Sound', True));
        S = SelfHealSound;
    }
    else
    {
        if (TeamHealSound == None)
            TeamHealSound = Sound(DynamicLoadObject("KF_InventorySnd.Injector_Fire", class'Sound', True));
        S = TeamHealSound;
    }
    if (S == None)
        S = Sound(DynamicLoadObject("KF_InventorySnd.Injector_Select", class'Sound', True));
    if (S != None)
        Rig.PC.Pawn.PlaySound(S, SLOT_Interact, 1.6, , 120.0);
}

static function PoseOffhandFrag(vector OffPos, rotator OffRot, float Units, bool bLeftHanded, out vector OutLoc, out rotator OutRot)
{
    local vector X, Y, Z;
    local float InwardY;
    GetAxes(OffRot, X, Y, Z);
    // NativeHand origin is at the wrist cut (X=0); the curled fist center sits +8.2 cm
    // forward along +X and +2.4 cm inward into the palm (+Y for Left hand, -Y for Right hand).
    // Frag_pickup has Z=[0..7.93] (base at Z=0, fuse top at +7.93, spoon on +Y).
    InwardY = 1.0;
    if (bLeftHanded) InwardY = -1.0;
    OutLoc = OffPos + X * (0.082 * Units) + Y * (InwardY * 0.024 * Units) - Z * (0.044 * Units);
    if (InwardY > 0.0) OutRot = OffRot;
    else OutRot = OrthoRotation(-X, -Y, Z);
}

static function PoseOffhandSyringe(vector OffPos, rotator OffRot, float Units, bool bLeftHanded, out vector OutLoc, out rotator OutRot)
{
    local vector X, Y, Z;
    local float InwardY;
    GetAxes(OffRot, X, Y, Z);
    // NativeHand origin sits at the wrist cut (X=0); the curled grip center sits +8.8 cm ahead along +X
    // and +2.4 cm inward into the palm (+Y for Left hand, -Y for Right hand). Placing the Syringe
    // handle directly at this palm-grip pocket clears the back of the hand & thumb with zero clipping!
    InwardY = 1.0;
    if (bLeftHanded) InwardY = -1.0;
    OutLoc = OffPos + X * (0.088 * Units) + Y * (InwardY * 0.024 * Units) + Z * (0.018 * Units);
    OutRot = AlignSyringePickupRotation(OffRot);
}

static function rotator AlignSyringePickupRotation(rotator HandRot)
{
    local vector X, Y, Z, MF, MR, MU;
    // Measured exact KF_pickups_Trip.equipment.Syringe_pickup mesh basis:
    // Needle tip points along (-0.7400, -0.6726, 0), top rail along (-0.6726, +0.7400, 0), flat side +Z.
    // Invert that mesh basis into controller (X=forward, Y=right, Z=up) so needle points straight ahead!
    GetAxes(HandRot, X, Y, Z);
    MF = vect(-0.7400, -0.6726, 0.0);
    MR = vect(0.0, 0.0, 1.0);
    MU = vect(-0.6726, 0.7400, 0.0);
    return OrthoRotation(
        X * MF.X + Y * MR.X + Z * MU.X,
        X * MF.Y + Y * MR.Y + Z * MU.Y,
        X * MF.Z + Y * MR.Z + Z * MU.Z);
}

function bool ExecuteOffhandHeal(bool bSelf, optional KFHumanPawn TeamTarget)
{
    local KFHumanPawn TargetPawn;
    local KFPlayerReplicationInfo KFPRI;
    local float Potency;
    local int Cost, BaseBoost, HealAmt;

    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None || HeldSyringe == None) return False;
    if (Level.TimeSeconds < NextHealTime) return False;

    if (bSelf)
    {
        TargetPawn = KFHumanPawn(Rig.PC.Pawn);
        Cost = 500;
        BaseBoost = HeldSyringe.HealBoostAmount;
        if (BaseBoost <= 0) BaseBoost = 20;
    }
    else
    {
        TargetPawn = TeamTarget;
        Cost = 250;
        BaseBoost = Max(HeldSyringe.HealBoostAmount, 50);
    }

    if (TargetPawn == None || TargetPawn.Health <= 0 || TargetPawn.Health >= TargetPawn.HealthMax)
    {
        PulseOffhand(0.10, 10);
        return False;
    }

    if (HeldSyringe.AmmoAmount(0) < Cost)
    {
        PulseOffhand(0.14, 14);
        return False;
    }

    // Remote multiplayer client: send server-authoritative VR syringe heal RPC (supports BOTH
    // self-heal AND physically jabbing any flatscreen or VR teammate!)
    if (Level.NetMode == NM_Client)
    {
        if (Rig.BodyReplica != None)
            Rig.BodyReplica.ServerVROffhandHeal(TargetPawn);
        else if (bSelf)
            Rig.PC.ConsoleCommand("QuickHeal");
        else
            return False;
        PlayHealAudio(bSelf);
        NextHealTime = Level.TimeSeconds + 0.9;
        if (bSelf) OffhandSelfHeals++;
        else OffhandTeamHeals++;
        PulseOffhand(0.55, 48);
        return True;
    }

    Potency = 1.0;
    KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
    if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        Potency = KFPRI.ClientVeteranSkill.static.GetHealPotency(KFPRI);

    HealAmt = ComputeOffhandHealAmount(BaseBoost, Potency);
    if (!HeldSyringe.ConsumeAmmo(0, Cost)) return False;

    TargetPawn.GiveHealth(HealAmt, TargetPawn.HealthMax);
    PlayHealAudio(bSelf);

    if (bSelf) OffhandSelfHeals++;
    else
    {
        OffhandTeamHeals++;
        if (KFPRI != None) KFPRI.Score += 15;
    }
    NextHealTime = Level.TimeSeconds + 0.9;
    PulseOffhand(0.55, 48);
    return True;
}

function RecordThrowVel(vector V, float Now)
{
    HistVel[HistHead] = V;
    HistTime[HistHead] = Now;
    HistHead = (HistHead + 1) % 8;
    if (HistCount < 8) HistCount++;
}

function vector PeakThrowVelocity(float Now)
{
    local int I;
    local vector BestV;
    local float BestSpd, Spd;
    if (ThrowMotion != None) BestV = ThrowMotion.Velocity;
    BestSpd = VSize(BestV);
    for (I = 0; I < HistCount; I++)
    {
        if (Now - HistTime[I] <= 0.145)
        {
            Spd = VSize(HistVel[I]);
            if (Spd > BestSpd) { BestSpd = Spd; BestV = HistVel[I]; }
        }
    }
    return BestV;
}

function vector ApplyOffhandZedMagnetism(vector LaunchVel, vector Origin)
{
    local KFMonster M, BestM;
    local vector FlatLaunch, ToM;
    local float BestScore, CosAng, Dist, Score;
    if (VSize(LaunchVel) < 120.0) return LaunchVel;
    FlatLaunch = LaunchVel; FlatLaunch.Z = 0.0;
    if (VSize(FlatLaunch) < 20.0) return LaunchVel;
    FlatLaunch = Normal(FlatLaunch);
    BestScore = 0.0;
    foreach DynamicActors(class'KFMonster', M)
    {
        if (M.Health <= 0 || M.bDeleteMe) continue;
        ToM = M.Location - Origin;
        Dist = VSize(ToM);
        if (Dist < 110.0 || Dist > 1200.0) continue;
        ToM.Z = 0.0;
        if (VSize(ToM) < 10.0) continue;
        CosAng = FlatLaunch dot Normal(ToM);
        if (CosAng < 0.925) continue;
        Score = CosAng * (1.0 - Dist / 1600.0);
        if (Score > BestScore) { BestScore = Score; BestM = M; }
    }
    if (BestM == None) return LaunchVel;
    return class'KFVRGrenadeControl'.static.BlendAimMagnetism(LaunchVel, Origin, BestM.Location, 0.36);
}

function bool ExecuteOffhandThrow()
{
    local vector ReleaseOrigin, HitLoc, HitNorm, WantedVel, PeakVel;
    local FragFire FF;
    local Projectile P;
    local float Units;

    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None || HeldFrag == None) return False;
    if (HeldFrag.AmmoAmount(0) < 1 || Level.TimeSeconds < NextThrowTime) return False;

    Units = Rig.Tracking.UnitsPerMetre;
    ReleaseOrigin = Rig.OffhandPosition() + vector(Rig.OffhandRotation()) * (0.05 * Units);

    // Prevent throwing through solid walls
    if (VSize(ReleaseOrigin - Rig.Tracking.HeadPosition) > 1.3 * Units
        || Rig.PC.Pawn.Trace(HitLoc, HitNorm, ReleaseOrigin, Rig.Tracking.HeadPosition, True, vect(1, 1, 1)) != None)
    {
        ReleaseOrigin = Rig.Tracking.HeadPosition + vector(Rig.OffhandRotation()) * (0.22 * Units);
        if (Rig.PC.Pawn.Trace(HitLoc, HitNorm, ReleaseOrigin, Rig.Tracking.HeadPosition, True, vect(1, 1, 1)) != None)
            return False;
    }

    PeakVel = PeakThrowVelocity(Rig.Tracking.InputSeconds);
    WantedVel = class'KFVRGrenadeControl'.static.BoostThrowVelocity(PeakVel, Rig.OffhandRotation(), Rig.GetTorsoRotation(), Units, 1150.0);
    WantedVel = ApplyOffhandZedMagnetism(WantedVel, ReleaseOrigin) + Rig.PC.Pawn.Velocity;

    // Remote multiplayer client: send server-authoritative physical VR grenade throw RPC!
    if (Level.NetMode == NM_Client)
    {
        if (Rig.BodyReplica != None)
            Rig.BodyReplica.ServerVROffhandThrowGrenade(ReleaseOrigin - Rig.PC.Pawn.Location, WantedVel);
        else if (KFPawn(Rig.PC.Pawn) != None)
            KFPawn(Rig.PC.Pawn).ThrowGrenade();
        NextThrowTime = Level.TimeSeconds + 0.65;
        OffhandThrows++;
        PulseOffhand(0.68, 40);
        return True;
    }

    FF = FragFire(HeldFrag.GetFireMode(0));
    if (FF == None || FF.GetDesiredProjectileClass() == None) return False;

    if (!HeldFrag.ConsumeAmmo(0, 1)) return False;
    P = FF.SpawnProjectile(ReleaseOrigin, Rig.OffhandRotation());
    if (P == None)
    {
        HeldFrag.AddAmmo(1, 0);
        return False;
    }
    if (P.MaxSpeed > 0 && VSize(WantedVel) > P.MaxSpeed)
        WantedVel = Normal(WantedVel) * P.MaxSpeed;
    P.Velocity = WantedVel;
    P.Speed = VSize(WantedVel);
    if (Nade(P) != None) { Nade(P).RotMag = vect(0, 0, 0); Nade(P).OffsetMag = vect(0, 0, 0); }

    OffhandThrows++;
    NextThrowTime = Level.TimeSeconds + FMax(0.45, FF.FireRate);
    Rig.PC.Pawn.MakeNoise(1.0);
    if (HeldFrag.ThrowSound != None)
        Rig.PC.Pawn.PlaySound(HeldFrag.ThrowSound, SLOT_Interact, 1.8, , 120.0);
    Rig.PC.Pawn.DeactivateSpawnProtection();
    PulseOffhand(0.68, 40);
    return True;
}

function Update(KFVRWeaponRig R, float RealDelta)
{
    local bool GripDown, TrigDown, bSelfNow;
    local int Cand;
    local vector OffPos, RelPos, X, Y, Z;
    local rotator OffRot, PropRot;
    local KFHumanPawn Mate;

    Rig = R;
    if (R == None || !R.bTracking || R.PC == None || R.PC.Pawn == None || R.PC.Pawn.Health <= 0
        || !R.OffhandTracked() || R.bRigEditMode
        || (R.Trader != None && R.Trader.bOpen) || R.IsModalMenuOpen())
    {
        ResetTool();
        bGripArmed = False; bGripPrevious = False;
        return;
    }

    if (ThrowMotion == None) ThrowMotion = new class'KFVRThrowMotion';

    // Hysteresis: squeeze > 0.70 to grab, hold > 0.26 while carrying
    GripDown = (R.OffhandGrip() > 0.70) || (HeldTool != 0 && R.OffhandGrip() > 0.26);
    TrigDown = R.OffhandTrigger() > 0.75;
    if (!GripDown) bGripArmed = True;
    if (R.OffhandTrigger() < 0.15) bTriggerArmed = True;

    // Fresh grab off chest vest
    if (HeldTool == 0)
    {
        if (bGripArmed && GripDown && !bGripPrevious)
        {
            Cand = CandidateToolInReach();
            if (Cand == 1)
            {
                HeldSyringe = FindOwnedSyringe();
                if (HeldSyringe != None)
                {
                    HeldTool = 1;
                    bTriggerArmed = (R.OffhandTrigger() < 0.15);
                    bPrevSelfContact = True; // Require intentional jab after pulling off chest
                    EnsurePropFor(1);
                    if (SyringeGrabSound == None)
                        SyringeGrabSound = Sound(DynamicLoadObject("KF_InventorySnd.Injector_Select", class'Sound', True));
                    if (SyringeGrabSound != None)
                        R.PC.Pawn.PlaySound(SyringeGrabSound, SLOT_Interact, 0.85, , 80.0);
                    PulseOffhand(0.24, 16);
                }
            }
            else if (Cand == 2)
            {
                HeldFrag = FindOwnedFrag();
                if (HeldFrag != None && HeldFrag.AmmoAmount(0) > 0)
                {
                    HeldTool = 2;
                    bPinPulled = False;
                    bTriggerArmed = (R.OffhandTrigger() < 0.15);
                    ThrowMotion.Reset();
                    LastThrowSerial = 0;
                    EnsurePropFor(2);
                    PulseOffhand(0.26, 18);
                }
            }
        }
        bGripPrevious = GripDown;
        return;
    }

    // Validate held inventory item still owned & not equipped as active dominant weapon
    if ((HeldTool == 1 && (HeldSyringe == None || HeldSyringe.Owner != R.PC.Pawn || (!R.bHolstered && R.Gun == HeldSyringe)))
        || (HeldTool == 2 && (HeldFrag == None || HeldFrag.Owner != R.PC.Pawn || HeldFrag.AmmoAmount(0) <= 0 || (!R.bHolstered && R.Gun == HeldFrag))))
    {
        ResetTool();
        bGripPrevious = GripDown;
        return;
    }

    OffPos = R.OffhandPosition();
    OffRot = R.OffhandRotation();
    GetAxes(OffRot, X, Y, Z);

    // Pose 3D tool prop cleanly inside the offhand palm
    if (ToolProp != None)
    {
        if (HeldTool == 1)
        {
            PoseOffhandSyringe(OffPos, OffRot, R.Tracking.UnitsPerMetre, R.bCfgLeftHanded, RelPos, PropRot);
            ToolProp.SetRotation(PropRot);
            ToolProp.SetLocation(RelPos);
        }
        else
        {
            // Center Frag_pickup upright inside the curled palm & fingers (spoon against palm, fuse at thumb top)!
            PoseOffhandFrag(OffPos, OffRot, R.Tracking.UnitsPerMetre, R.bCfgLeftHanded, RelPos, PropRot);
            ToolProp.SetRotation(PropRot);
            ToolProp.SetLocation(RelPos);
            if (bPinPulled) ToolProp.AmbientGlow = 120;
            else ToolProp.AmbientGlow = 42;
        }
        ToolProp.bHidden = False;
    }

    if (HeldTool == 1)
    {
        // Offhand Med Syringe: jab chest/dominant arm OR pull Offhand Trigger
        bSelfNow = OffhandTouchingSelf();
        if (bSelfNow && !bPrevSelfContact)
        {
            PulseOffhand(0.14, 10);
            if (R.PC.Pawn.Health < R.PC.Pawn.HealthMax)
                ExecuteOffhandHeal(True);
        }
        bPrevSelfContact = bSelfNow;

        if (bTriggerArmed && TrigDown)
        {
            bTriggerArmed = False;
            Mate = FindOffhandHealee();
            if (Mate != None && !bSelfNow)
                ExecuteOffhandHeal(False, Mate);
            else
                ExecuteOffhandHeal(True);
        }

        if (!GripDown)
        {
            ResetTool();
            PulseOffhand(0.15, 12);
        }
    }
    else if (HeldTool == 2)
    {
        // Offhand Frag Grenade: track peak throw velocity, pull trigger for pin, release grip to throw!
        RelPos = ((OffPos - R.PC.Pawn.Location) << R.GetTorsoRotation()) / R.Tracking.UnitsPerMetre;
        if (ThrowMotion.AddSource(RelPos, R.Tracking.InputSeconds, R.Tracking.InputSerial, LastThrowSerial))
        {
            if (ThrowMotion.bDiscontinuity)
            {
                ThrowMotion.Reset();
                HistHead = 0; HistCount = 0;
                LastThrowSerial = R.Tracking.InputSerial;
            }
            else if (ThrowMotion.Samples >= 2)
            {
                RecordThrowVel(ThrowMotion.Velocity, R.Tracking.InputSeconds);
            }
        }

        if (bTriggerArmed && !bPinPulled && TrigDown && Level.TimeSeconds >= NextThrowTime)
        {
            bPinPulled = True;
            bTriggerArmed = False;
            if (PinSound == None)
                PinSound = Sound(DynamicLoadObject("KF_9MMSnd.9mm_Select", class'Sound', True));
            if (PinSound != None)
                R.PC.Pawn.PlaySound(PinSound, SLOT_Interact, 0.9, , 90.0);
            PulseOffhand(0.36, 24);
        }

        if (!GripDown)
        {
            if (bPinPulled) ExecuteOffhandThrow();
            else PulseOffhand(0.15, 12);
            ResetTool();
        }
    }

    bGripPrevious = GripDown;
}

function Destroyed()
{
    if (ToolProp != None) { ToolProp.Destroy(); ToolProp = None; }
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
}
