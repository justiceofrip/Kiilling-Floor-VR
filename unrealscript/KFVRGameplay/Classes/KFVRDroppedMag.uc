// Physical world-space dropped magazine actor with gravity, tumble, ground bounce,
// floor rest, and automatic despawn timer so ejected magazines drop realistically onto
// the ground using each weapon's authentic 3D magazine model without impacting FPS.
class KFVRDroppedMag extends KFVRHeldMagActor;

const MAX_ACTIVE_DROPPED_MAGS = 12;
const DEFAULT_DESPAWN_SEC = 15.0;

var vector DropPos, DropVel;
var rotator DropRot;
var float PitchSpinRate, RollSpinRate, YawSpinRate;
var float DropUnits, DropAge, SpawnTime;
var bool bGrounded, bFallbackStaticMesh;
var int BounceCount;
var Sound ClatterSound;

static function int ActiveCap()
{
    return MAX_ACTIVE_DROPPED_MAGS;
}

static function float DefaultDespawnSeconds()
{
    return DEFAULT_DESPAWN_SEC;
}

static function KFVRDroppedMag SpawnForVisual(
    Actor Spawner, KFVRWeaponVisual SourceVis,
    vector StartPos, rotator StartRot, vector InitVel,
    float Units, optional bool bPreferProfileMag, optional bool bStrongSpin)
{
    local KFVRDroppedMag M, Oldest, Iter;
    local int Count;
    local float OldestTime;
    local StaticMesh FallbackSM;

    if (Spawner == None || Spawner.Level == None || Spawner.Level.NetMode == NM_DedicatedServer || Units < 1.0)
        return None;

    // Enforce bounded active pool so heavy firefights never accumulate dropped mags.
    Count = 0;
    OldestTime = 999999999.0;
    foreach Spawner.DynamicActors(class'KFVRDroppedMag', Iter)
    {
        if (Iter.bDeleteMe) continue;
        Count++;
        if (Iter.SpawnTime < OldestTime)
        {
            OldestTime = Iter.SpawnTime;
            Oldest = Iter;
        }
    }
    if (Count >= MAX_ACTIVE_DROPPED_MAGS && Oldest != None)
        Oldest.Destroy();

    M = Spawner.Spawn(class'KFVRDroppedMag', , , StartPos, StartRot);
    if (M == None) return None;

    M.SpawnTime = Spawner.Level.TimeSeconds;
    M.DropPos = StartPos;
    M.DropRot = StartRot;
    M.DropVel = InitVel;
    M.DropUnits = Units;
    M.LifeSpan = DEFAULT_DESPAWN_SEC;
    M.ClatterSound = Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_000", class'Sound', True));
    if (bStrongSpin)
    {
        M.PitchSpinRate = -76000.0;
        M.RollSpinRate = 28000.0;
        M.YawSpinRate = 18000.0;
    }
    else
    {
        M.PitchSpinRate = -26000.0 + (FRand() - 0.5) * 18000.0;
        M.RollSpinRate = (FRand() - 0.5) * 28000.0;
        M.YawSpinRate = (FRand() - 0.5) * 22000.0;
    }

    if (SourceVis != None && M.InitializeFromVisual(SourceVis, bPreferProfileMag))
    {
        M.bFallbackStaticMesh = False;
        M.PoseAtWorld(StartPos, StartRot, Units);
        return M;
    }

    // Clean static-mesh magazine fallback if a custom/mod weapon lacks an isolatable bone.
    FallbackSM = StaticMesh(DynamicLoadObject(class'KFVRAmmoSupplyProfile'.static.NativeMeshPath(), class'StaticMesh', True));
    if (FallbackSM != None)
    {
        M.bFallbackStaticMesh = True;
        M.SetDrawType(DT_StaticMesh);
        M.SetStaticMesh(FallbackSM);
        M.SetDrawScale(FClamp(Units * 0.0038, 0.14, 0.26));
        M.SetLocation(StartPos);
        M.SetRotation(StartRot);
        M.AmbientGlow = 24;
        M.bHidden = False;
        return M;
    }

    M.Destroy();
    return None;
}

simulated function Tick(float Delta)
{
    local float Dt;
    local vector NextPos, HitLoc, HitNorm;
    local Actor Hit;

    if (bGrounded) return;
    Dt = FClamp(Delta, 0.001, 0.05);
    DropAge += Dt;
    if (DropAge > 4.5)
    {
        bGrounded = True;
        return;
    }

    DropVel.Z -= 9.81 * DropUnits * Dt;
    NextPos = DropPos + DropVel * Dt;
    DropRot.Pitch = (DropRot.Pitch + int(PitchSpinRate * Dt)) & 65535;
    DropRot.Roll = (DropRot.Roll + int(RollSpinRate * Dt)) & 65535;
    DropRot.Yaw = (DropRot.Yaw + int(YawSpinRate * Dt)) & 65535;

    Hit = Trace(HitLoc, HitNorm, NextPos, DropPos, False);
    if (Hit != None)
    {
        NextPos = HitLoc + HitNorm * (0.024 * DropUnits);
        if (BounceCount == 0 && ClatterSound != None)
            PlaySound(ClatterSound, SLOT_Misc, 0.34, , 90.0);

        if (BounceCount < 1 && VSize(DropVel) > 0.70 * DropUnits)
        {
            DropVel = (DropVel - 1.24 * (DropVel dot HitNorm) * HitNorm) * 0.40;
            PitchSpinRate *= 0.42;
            RollSpinRate *= 0.42;
            YawSpinRate *= 0.42;
            BounceCount++;
        }
        else
        {
            // Lay flat cleanly on the floor surface and stop per-tick simulation.
            DropVel = vect(0, 0, 0);
            DropRot.Pitch = 0;
            DropRot.Roll = 16384;
            bGrounded = True;
        }
    }

    DropPos = NextPos;
    if (bFallbackStaticMesh)
    {
        SetLocation(DropPos);
        SetRotation(DropRot);
        bHidden = False;
    }
    else
    {
        PoseAtWorld(DropPos, DropRot, DropUnits);
    }
}

defaultproperties
{
    LifeSpan=15.0
    bAlwaysTick=False
}
