// Ultra-lightweight physical world-space dropped magazine actor (144-248 GPU static
// triangles, ZERO skeletal bones / ZERO CPU skinning!) with gravity, tumble, floor
// bounce, clatter audio, floor rest (disables Tick once landed!), 15s auto-despawn,
// and hard cap of 12 active magazines.
class KFVRDroppedMag extends Actor;

#exec TEXTURE IMPORT NAME=KFVRDroppedMagTex FILE=Textures\KFVRDroppedMagTex.tga GROUP=MagProps MIPS=ON
#exec STATICMESH IMPORT NAME=KFVRMagRifle FILE=Models\KFVRMagRifle.lwo
#exec STATICMESH IMPORT NAME=KFVRMagDrum FILE=Models\KFVRMagDrum.lwo
#exec STATICMESH IMPORT NAME=KFVRMagSMG FILE=Models\KFVRMagSMG.lwo
#exec STATICMESH IMPORT NAME=KFVRMagPistol FILE=Models\KFVRMagPistol.lwo

const MAX_ACTIVE_DROPPED_MAGS = 12;
const DEFAULT_DESPAWN_SEC = 15.0;

var vector DropPos, DropVel;
var rotator DropRot;
var float PitchSpinRate, RollSpinRate, YawSpinRate;
var float DropUnits, DropAge, SpawnTime;
var bool bGrounded;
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

// Classify weapon magazine shape:
//   0 = Pistol mag | 1 = Slim SMG stick mag | 2 = Curved Rifle box mag | 3 = Drum mag
static function int MagArchetypeFor(Weapon W)
{
    if (W == None) return 2;
    if (W.IsA('ThompsonDrumSMG') || W.IsA('SPThompsonSMG') || W.IsA('AA12AutoShotgun'))
        return 3;
    if (W.IsA('ThompsonSMG') || W.IsA('MP5MMedicGun') || W.IsA('MP7MMedicGun')
        || W.IsA('KrissMMedicGun') || W.IsA('MAC10MP'))
        return 1;
    if (Single(W) != None || Dualies(W) != None || Deagle(W) != None || MK23Pistol(W) != None
        || W.IsA('KFVRTrackedSingle') || W.IsA('KFVRTrackedDualies')
        || W.IsA('KFVRTrackedDeagle') || W.IsA('KFVRTrackedMK23'))
        return 0;
    return 2;
}

static function StaticMesh StaticMeshForArchetype(int Arch)
{
    if (Arch == 3) return StaticMesh'KFVRGameplay.KFVRMagDrum';
    if (Arch == 1) return StaticMesh'KFVRGameplay.KFVRMagSMG';
    if (Arch == 0) return StaticMesh'KFVRGameplay.KFVRMagPistol';
    return StaticMesh'KFVRGameplay.KFVRMagRifle';
}

static function KFVRDroppedMag SpawnForVisual(
    Actor Spawner, KFVRWeaponVisual SourceVis,
    vector StartPos, rotator StartRot, vector InitVel,
    float Units, optional bool bPreferProfileMag, optional bool bStrongSpin)
{
    local KFVRDroppedMag M, Oldest, Iter;
    local int Count, Arch;
    local float OldestTime, Scale;
    local StaticMesh MagSM;
    local Weapon SrcWep;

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

    if (SourceVis != None) SrcWep = SourceVis.SourceWeapon;
    Arch = MagArchetypeFor(SrcWep);
    MagSM = StaticMeshForArchetype(Arch);
    if (MagSM == None)
    {
        M.Destroy();
        return None;
    }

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

    // Meshes are authored in exact real-world centimetres (100 model units = 1 metre).
    Scale = Units / 100.0;
    if (SrcWep != None && SrcWep.IsA('AA12AutoShotgun')) Scale *= 1.15;
    else if (SrcWep != None && (SrcWep.IsA('Deagle') || SrcWep.IsA('DualDeagle'))) Scale *= 1.08;

    M.SetDrawType(DT_StaticMesh);
    M.SetStaticMesh(MagSM);
    M.Skins.Length = 1;
    M.Skins[0] = Texture'KFVRGameplay.MagProps.KFVRDroppedMagTex';
    M.SetDrawScale(Scale);
    M.SetLocation(StartPos);
    M.SetRotation(StartRot);
    M.AmbientGlow = 20;
    M.bHidden = False;
    return M;
}

simulated function Tick(float Delta)
{
    local float Dt;
    local vector NextPos, HitLoc, HitNorm;
    local Actor Hit;

    if (bGrounded) { Disable('Tick'); return; }
    Dt = FClamp(Delta, 0.001, 0.05);
    DropAge += Dt;
    if (DropAge > 4.0)
    {
        bGrounded = True;
        Disable('Tick');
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
        NextPos = HitLoc + HitNorm * (0.018 * DropUnits);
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
            // Lay flat cleanly on the floor and disable Tick for 0.00ms rest cost!
            DropVel = vect(0, 0, 0);
            DropRot.Pitch = 0;
            DropRot.Roll = 16384;
            bGrounded = True;
            Disable('Tick');
        }
    }

    DropPos = NextPos;
    SetLocation(DropPos);
    SetRotation(DropRot);
    bHidden = False;
}

defaultproperties
{
    DrawType=DT_StaticMesh
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    bAcceptsProjectors=False
    bUseCollisionStaticMesh=False
    bUnlit=False
    bHidden=True
    LifeSpan=15.0
    bAlwaysTick=False
}
