// Ultra-lightweight physical world-space dropped magazine actor (112-344 GPU static
// triangles, ZERO skeletal bones / ZERO CPU skinning!) with per-weapon-family low-poly
// silhouettes, skin-matched variant materials (Neon / Gold / Camo / FDE / Steampunk Brass /
// Horzine Medic / Fuel Red / Blued Steel), gravity, tumble, floor bounce, clatter audio,
// floor rest (disables Tick once landed!), 15s auto-despawn, and hard cap of 12 active mags.
class KFVRDroppedMag extends Actor;

#exec TEXTURE IMPORT NAME=KFVRDroppedMagTex   FILE=Textures\KFVRDroppedMagTex.tga   GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRDroppedMagFDE   FILE=Textures\KFVRDroppedMagFDE.tga   GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRDroppedMagGold  FILE=Textures\KFVRDroppedMagGold.tga  GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRDroppedMagCamo  FILE=Textures\KFVRDroppedMagCamo.tga  GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRDroppedMagNeon    FILE=Textures\KFVRDroppedMagNeon.tga    GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRDroppedMagNeonRed FILE=Textures\KFVRDroppedMagNeonRed.tga GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRFlameNadeTex      FILE=Textures\KFVRFlameNadeTex.tga      GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRDroppedMagBrass FILE=Textures\KFVRDroppedMagBrass.tga GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRDroppedMagMedic FILE=Textures\KFVRDroppedMagMedic.tga GROUP=MagProps MIPS=ON DXT=1
#exec TEXTURE IMPORT NAME=KFVRDroppedMagRed   FILE=Textures\KFVRDroppedMagRed.tga   GROUP=MagProps MIPS=ON DXT=1

#exec STATICMESH IMPORT NAME=KFVRMagRifle         FILE=Models\KFVRMagRifle.lwo
#exec STATICMESH IMPORT NAME=KFVRMagAK            FILE=Models\KFVRMagAK.lwo
#exec STATICMESH IMPORT NAME=KFVRMagMKb42         FILE=Models\KFVRMagMKb42.lwo
#exec STATICMESH IMPORT NAME=KFVRMagSCAR          FILE=Models\KFVRMagSCAR.lwo
#exec STATICMESH IMPORT NAME=KFVRMagFAL           FILE=Models\KFVRMagFAL.lwo
#exec STATICMESH IMPORT NAME=KFVRMagM14           FILE=Models\KFVRMagM14.lwo
#exec STATICMESH IMPORT NAME=KFVRMagThompsonStick FILE=Models\KFVRMagThompsonStick.lwo
#exec STATICMESH IMPORT NAME=KFVRMagThompsonDrum  FILE=Models\KFVRMagThompsonDrum.lwo
#exec STATICMESH IMPORT NAME=KFVRMagDrum          FILE=Models\KFVRMagDrum.lwo
#exec STATICMESH IMPORT NAME=KFVRMagKSG           FILE=Models\KFVRMagKSG.lwo
#exec STATICMESH IMPORT NAME=KFVRMagMP5           FILE=Models\KFVRMagMP5.lwo
#exec STATICMESH IMPORT NAME=KFVRMagSMG           FILE=Models\KFVRMagSMG.lwo
#exec STATICMESH IMPORT NAME=KFVRMagM7A3          FILE=Models\KFVRMagM7A3.lwo
#exec STATICMESH IMPORT NAME=KFVRMagPistol        FILE=Models\KFVRMagPistol.lwo
#exec STATICMESH IMPORT NAME=KFVRMagDeagle        FILE=Models\KFVRMagDeagle.lwo
#exec STATICMESH IMPORT NAME=KFVRMagCanister      FILE=Models\KFVRMagCanister.lwo
#exec STATICMESH IMPORT NAME=KFVRMagNailBox       FILE=Models\KFVRMagNailBox.lwo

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

// Classify coarse weapon magazine shape (kept for backward compatibility):
//   0 = Pistol mag | 1 = Slim SMG stick mag | 2 = Rifle box mag | 3 = Drum mag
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

// Exact per-weapon-family bespoke low-poly magazine mesh (17 distinct silhouettes:
// no M4 mags dropping out of FAL/SCAR/AK/MKb42/KSG/M14/MP5/Thompson/Deagle/etc.!).
static function StaticMesh StaticMeshForWeapon(Weapon W)
{
    if (W == None) return StaticMesh'KFVRGameplay.KFVRMagRifle';

    // Rifles & Marksman
    if (W.IsA('AK47AssaultRifle'))       return StaticMesh'KFVRGameplay.KFVRMagAK';
    if (W.IsA('MKb42AssaultRifle'))      return StaticMesh'KFVRGameplay.KFVRMagMKb42';
    if (W.IsA('SCARMK17AssaultRifle'))   return StaticMesh'KFVRGameplay.KFVRMagSCAR';
    if (W.IsA('FNFAL_ACOG_AssaultRifle'))return StaticMesh'KFVRGameplay.KFVRMagFAL';
    if (W.IsA('M14EBRBattleRifle') || W.IsA('SPSniperRifle'))
        return StaticMesh'KFVRGameplay.KFVRMagM14';
    if (W.IsA('M7A3MMedicGun'))          return StaticMesh'KFVRGameplay.KFVRMagM7A3';
    if (W.IsA('M4AssaultRifle') || W.IsA('Bullpup'))
        return StaticMesh'KFVRGameplay.KFVRMagRifle';

    // Shotguns & Drums (check ThompsonDrum / SPThompson BEFORE base ThompsonSMG!)
    if (W.IsA('ThompsonDrumSMG') || W.IsA('SPThompsonSMG'))
        return StaticMesh'KFVRGameplay.KFVRMagThompsonDrum';
    if (W.IsA('ThompsonSMG'))
        return StaticMesh'KFVRGameplay.KFVRMagThompsonStick';
    if (W.IsA('AA12AutoShotgun'))        return StaticMesh'KFVRGameplay.KFVRMagDrum';
    if (W.IsA('KSGShotgun'))             return StaticMesh'KFVRGameplay.KFVRMagKSG';

    // SMGs & Medic PDWs
    if (W.IsA('MP5MMedicGun'))           return StaticMesh'KFVRGameplay.KFVRMagMP5';
    if (W.IsA('KrissMMedicGun') || W.IsA('MP7MMedicGun') || W.IsA('MAC10MP'))
        return StaticMesh'KFVRGameplay.KFVRMagSMG';

    // Handguns (.50 AE Deagle gets its own larger, wider heavy magazine!)
    if (W.IsA('Deagle') || W.IsA('DualDeagle') || W.IsA('KFVRTrackedDeagle'))
        return StaticMesh'KFVRGameplay.KFVRMagDeagle';
    if (Single(W) != None || Dualies(W) != None || MK23Pistol(W) != None
        || W.IsA('KFVRTrackedSingle') || W.IsA('KFVRTrackedDualies') || W.IsA('KFVRTrackedMK23'))
        return StaticMesh'KFVRGameplay.KFVRMagPistol';

    // Specialty pressurized canisters & industrial nail-packs
    if (W.IsA('FlameThrower') || W.IsA('BlowerThrower'))
        return StaticMesh'KFVRGameplay.KFVRMagCanister';
    if (W.IsA('NailGun'))
        return StaticMesh'KFVRGameplay.KFVRMagNailBox';

    return StaticMeshForArchetype(MagArchetypeFor(W));
}

static function bool IsRedNeonWeapon(Weapon W)
{
    if (W == None) return False;
    return W.IsA('NeonAK47AssaultRifle') || W.IsA('NeonKSGShotgun');
}

static function bool IsBlueNeonWeapon(Weapon W)
{
    if (W == None) return False;
    return W.IsA('NeonSCARMK17AssaultRifle') || W.IsA('NeonKrissMMedicGun');
}

static function bool IsNeonWeapon(Weapon W)
{
    return IsRedNeonWeapon(W) || IsBlueNeonWeapon(W);
}

static function bool IsGoldWeapon(Weapon W)
{
    if (W == None) return False;
    return W.IsA('GoldenAK47AssaultRifle') || W.IsA('GoldenAA12AutoShotgun')
        || W.IsA('GoldenDeagle') || W.IsA('GoldenDualDeagle')
        || W.IsA('GoldenFlamethrower');
}

// Variant-matched low-poly magazine skin texture for every Neon (Red vs Blue) / Gold / Camo /
// Steampunk / SCAR FDE / Horzine Medic / Fuel Tank weapon in Killing Floor 1!
static function Texture SkinForWeapon(Weapon W)
{
    if (W == None) return Texture'KFVRGameplay.MagProps.KFVRDroppedMagTex';

    if (IsRedNeonWeapon(W))
        return Texture'KFVRGameplay.MagProps.KFVRDroppedMagNeonRed';
    if (IsBlueNeonWeapon(W))
        return Texture'KFVRGameplay.MagProps.KFVRDroppedMagNeon';
    if (IsGoldWeapon(W))
        return Texture'KFVRGameplay.MagProps.KFVRDroppedMagGold';
    if (W.IsA('CamoM4AssaultRifle') || W.IsA('CamoMP5MMedicGun') || W.IsA('BlowerThrower'))
        return Texture'KFVRGameplay.MagProps.KFVRDroppedMagCamo';
    if (W.IsA('SCARMK17AssaultRifle'))
        return Texture'KFVRGameplay.MagProps.KFVRDroppedMagFDE';
    if (W.IsA('SPThompsonSMG') || W.IsA('SPSniperRifle'))
        return Texture'KFVRGameplay.MagProps.KFVRDroppedMagBrass';
    if (W.IsA('M7A3MMedicGun') || W.IsA('MP7MMedicGun') || W.IsA('KrissMMedicGun'))
        return Texture'KFVRGameplay.MagProps.KFVRDroppedMagMedic';
    if (W.IsA('FlameThrower'))
        return Texture'KFVRGameplay.MagProps.KFVRDroppedMagRed';

    return Texture'KFVRGameplay.MagProps.KFVRDroppedMagTex';
}

static function KFVRDroppedMag SpawnForVisual(
    Actor Spawner, KFVRWeaponVisual SourceVis,
    vector StartPos, rotator StartRot, vector InitVel,
    float Units, optional bool bPreferProfileMag, optional bool bStrongSpin)
{
    local KFVRDroppedMag M, Oldest, Iter;
    local int Count;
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
    MagSM = StaticMeshForWeapon(SrcWep);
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

    M.SetDrawType(DT_StaticMesh);
    M.SetStaticMesh(MagSM);
    M.Skins.Length = 1;
    M.Skins[0] = SkinForWeapon(SrcWep);
    M.SetDrawScale(Scale);
    M.SetLocation(StartPos);
    M.SetRotation(StartRot);
    if (IsNeonWeapon(SrcWep)) M.AmbientGlow = 128;
    else if (IsGoldWeapon(SrcWep)) M.AmbientGlow = 52;
    else M.AmbientGlow = 24;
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
