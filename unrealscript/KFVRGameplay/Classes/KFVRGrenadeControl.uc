// Physical throws retain the exact stock Frag inventory item and projectile factory.
// Uses a 140ms peak-velocity window + VR throw acceleration + subtle Zed aim magnetism
// so grenades arc cleanly and never drop dead at your feet on grip release!
class KFVRGrenadeControl extends Info;
var KFVRWeaponRig Rig;
var Frag GrenadeWeapon;
var KFVRThrowMotion Motion;
var Projectile LastProjectile;
var bool bPinRemoved,bTriggerArmed,bGripHeld;
var int LastSerial,ArmedCount,ThrowCount,CancelCount,BlockedCount,SpawnFailures,AmmoCount,AmmoBefore,AmmoAfter,MotionSamples;
var int MotionUpdates,MotionResets;
var float NextThrowTime,ReleaseSpeed,MotionSourceSeconds;
var vector ReleaseOrigin,ReleaseVelocity,MeasuredVelocity;
// Peak-velocity ring buffer (last ~140ms) overcomes Quest 3 grip-release wrist deceleration!
var vector HistVel[8];
var float HistTime[8];
var int HistHead, HistCount;

function Initialize(KFVRWeaponRig R)
{
    Rig=R; Motion=new class'KFVRThrowMotion';
}
function ResetInput()
{
    if (bPinRemoved) CancelCount++;
    if (LastSerial>0 || MotionSamples>0) MotionResets++;
    MotionSamples=0; MotionSourceSeconds=0; MeasuredVelocity=vect(0,0,0);
    HistHead=0; HistCount=0;
    bPinRemoved=False; bTriggerArmed=False; bGripHeld=False; LastSerial=0;
    if (Motion!=None) Motion.Reset();
}

static function vector BoostThrowVelocity(vector LocalVel, rotator AimRot, rotator TorsoRot, float Units, float MaxSpeed)
{
    local vector WorldVel, AimDir;
    local float SpeedMps, BoostedSpeed;
    SpeedMps = VSize(LocalVel);
    if (SpeedMps < 0.75)
    {
        // Short flick / release still gives a crisp forward toss instead of dropping onto your shoes!
        AimDir = Normal(vector(AimRot) + vect(0, 0, 0.22));
        WorldVel = AimDir * (6.2 * Units);
    }
    else
    {
        WorldVel = (LocalVel >> TorsoRot) * Units;
        // 1.78x VR throw acceleration + natural upward release arc lift
        BoostedSpeed = FClamp(SpeedMps * 1.78, 5.2, 16.5);
        WorldVel = Normal(WorldVel) * (BoostedSpeed * Units);
        WorldVel.Z += 1.35 * Units;
    }
    if (MaxSpeed > 0 && VSize(WorldVel) > MaxSpeed)
        WorldVel = Normal(WorldVel) * MaxSpeed;
    return WorldVel;
}

static function vector BlendAimMagnetism(vector LaunchVel, vector Origin, vector TargetPos, float Strength)
{
    local vector ToTarget, FlatLaunch, FlatTarget, BlendedDir;
    local float Speed, Dist, CosAng;
    Speed = VSize(LaunchVel);
    if (Speed < 50.0) return LaunchVel;
    ToTarget = TargetPos - Origin;
    Dist = VSize(ToTarget);
    if (Dist < 100.0 || Dist > 1250.0) return LaunchVel;
    FlatLaunch = LaunchVel; FlatLaunch.Z = 0.0;
    FlatTarget = ToTarget; FlatTarget.Z = 0.0;
    if (VSize(FlatLaunch) < 20.0 || VSize(FlatTarget) < 20.0) return LaunchVel;
    CosAng = Normal(FlatLaunch) dot Normal(FlatTarget);
    // Only engage subtle magnetism inside a ~22 deg throw cone
    if (CosAng < 0.925) return LaunchVel;
    BlendedDir = Normal(Normal(LaunchVel) * (1.0 - Strength) + Normal(ToTarget + vect(0, 0, 1) * (0.14 * Dist)) * Strength);
    return BlendedDir * Speed;
}

function vector ApplyZedMagnetism(vector LaunchVel, vector Origin)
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
    return BlendAimMagnetism(LaunchVel, Origin, BestM.Location, 0.36);
}

function RecordPeakVel(vector V, float Now)
{
    HistVel[HistHead] = V;
    HistTime[HistHead] = Now;
    HistHead = (HistHead + 1) % 8;
    if (HistCount < 8) HistCount++;
}

function vector PeakRecentVelocity(float Now)
{
    local int I;
    local vector BestV;
    local float BestSpd, Spd;
    BestV = Motion.Velocity;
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

function bool Throw()
{
    local vector Hit,NormalHit,WantedVelocity,PeakVel;
    local FragFire F;
    local Projectile P;
    if (GrenadeWeapon==None || GrenadeWeapon.Class!=class'Frag' || GrenadeWeapon.Owner!=Rig.PC.Pawn
        || !Rig.ActiveFor(GrenadeWeapon) || Rig.bHolstered || GrenadeWeapon.AmmoAmount(0)<1 || Level.TimeSeconds<NextThrowTime
        || GrenadeWeapon.bTossActive || KFPawn(Rig.PC.Pawn).bThrowingNade) return False;
    ReleaseOrigin=Rig.DominantHandPosition()+vector(Rig.DominantHandRotation())*(0.06*Rig.Tracking.UnitsPerMetre);
    if (VSize(ReleaseOrigin-Rig.Tracking.HeadPosition)>1.3*Rig.Tracking.UnitsPerMetre
        || Rig.PC.Pawn.Trace(Hit,NormalHit,ReleaseOrigin,Rig.Tracking.HeadPosition,True,vect(1,1,1))!=None)
    { BlockedCount++; return False; }
    F=FragFire(GrenadeWeapon.GetFireMode(0));
    if (F==None || F.GetDesiredProjectileClass()==None) return False;
    PeakVel=PeakRecentVelocity(Rig.Tracking.InputSeconds);
    WantedVelocity=BoostThrowVelocity(PeakVel, Rig.DominantHandRotation(), Rig.GetTorsoRotation(), Rig.Tracking.UnitsPerMetre, 1150.0);
    WantedVelocity=ApplyZedMagnetism(WantedVelocity, ReleaseOrigin) + Rig.PC.Pawn.Velocity;
    AmmoBefore=GrenadeWeapon.AmmoAmount(0);
    if (!GrenadeWeapon.ConsumeAmmo(0,1)) return False;
    P=F.SpawnProjectile(ReleaseOrigin,Rig.DominantHandRotation());
    if (P==None)
    {
        // Stock spawn failure has created no live grenade; return the one debit.
        GrenadeWeapon.AddAmmo(1,0); SpawnFailures++; AmmoAfter=GrenadeWeapon.AmmoAmount(0); return False;
    }
    // The stock factory selected the perk grenade and applied its damage setup.
    // Replace only the launch motion, before its first ordinary physics update.
    if (P.MaxSpeed>0 && VSize(WantedVelocity)>P.MaxSpeed) WantedVelocity=Normal(WantedVelocity)*P.MaxSpeed;
    P.Velocity=WantedVelocity; P.Speed=VSize(WantedVelocity);
    if (Nade(P)!=None) { Nade(P).RotMag=vect(0,0,0); Nade(P).OffsetMag=vect(0,0,0); }
    LastProjectile=P; ReleaseOrigin=P.Location; ReleaseVelocity=P.Velocity; ReleaseSpeed=P.Speed;
    AmmoAfter=GrenadeWeapon.AmmoAmount(0); AmmoCount=AmmoAfter;
    ThrowCount++; NextThrowTime=Level.TimeSeconds+F.FireRate;
    Rig.PC.Pawn.MakeNoise(1.0); GrenadeWeapon.PlaySound(GrenadeWeapon.ThrowSound,SLOT_Interact,2.0);
    Rig.PC.Pawn.DeactivateSpawnProtection(); Rig.PulseRight(0.65,35);
    bPinRemoved=False; bTriggerArmed=False; bGripHeld=False; HistHead=0; HistCount=0; Motion.Reset();
    Rig.bHolstered=True; Rig.bTriggerArmed=False;
    if (Rig.Visual!=None) Rig.Visual.bHidden=True;
    return True;
}
function UpdateControls()
{
    local vector Relative;
    if (Rig==None || Rig.PC==None || Rig.PC.Pawn==None || Motion==None) { ResetInput(); return; }
    GrenadeWeapon=Frag(Rig.Gun);
    if (GrenadeWeapon==None || GrenadeWeapon.Class!=class'Frag' || !Rig.ActiveFor(GrenadeWeapon)
        || Rig.bHolstered || !Rig.DominantTracked())
    { ResetInput(); return; }
    AmmoCount=GrenadeWeapon.AmmoAmount(0);
    // Read the physical trajectory once per source pose, independently of
    // presentation Tick cadence and game dilation.
    Relative=((Rig.DominantHandPosition()-Rig.PC.Pawn.Location)<<Rig.GetTorsoRotation())/Rig.Tracking.UnitsPerMetre;
    if (!Motion.AddSource(Relative,Rig.Tracking.InputSeconds,Rig.Tracking.InputSerial,LastSerial)) return;
    MotionUpdates++; MotionSourceSeconds=Rig.Tracking.InputSeconds;
    MotionSamples=Motion.Samples; MeasuredVelocity=Motion.Velocity;
    if (Motion.bDiscontinuity)
    {
        ResetInput();
        LastSerial=Rig.Tracking.InputSerial;
        return;
    }
    if (Motion.Samples >= 2) RecordPeakVel(Motion.Velocity, Rig.Tracking.InputSeconds);
    if (Rig.DominantGrip()>0.7) bGripHeld=True;
    if (Rig.DominantTrigger()<0.15) bTriggerArmed=True;
    // Trigger arms the held grenade. Fuse starts on release through the stock spawn.
    if (bTriggerArmed && !bPinRemoved && bGripHeld && Rig.DominantGrip()>0.7 && Rig.DominantTrigger()>0.75
        && AmmoCount>0 && Level.TimeSeconds>=NextThrowTime)
    { bPinRemoved=True; bTriggerArmed=False; ArmedCount++; Rig.PulseRight(0.25,18); }
    if (bGripHeld && Rig.DominantGrip()<0.28)
    {
        if (bPinRemoved && !Throw()) ResetInput();
        bGripHeld=False;
    }
}
defaultproperties
{
    RemoteRole=ROLE_None
}
