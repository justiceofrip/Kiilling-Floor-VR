// World-space VR firearm firing visuals for ALL KF1 weapons (specialized & generic):
//  - 3D additive muzzle flash + rising barrel smoke glued to the VR barrel tip
//  - Dynamic warm-orange flash point light illuminating hallways, Zeds, and hands
//  - World-space depth-tested (ZTest=True) spinning brass & 12ga shell ejection
class KFVRWeaponEffects extends Actor;

var Emitter PistolFlash, HeavyFlash, OffhandFlash;
var Emitter ShellEmitters[4];
var class<Emitter> ShellClasses[4];
var int ShellCacheCount, NextShellSlot;

var Emitter ActiveMainFlash, ActiveOffhandFlash;
var float MainFlashKeep, OffhandFlashKeep;
var float LightRemaining, LightDuration;
var byte PeakLightBrightness, PeakLightRadius;

static function bool IsNoFlashWeapon(KFWeapon W)
{
    if (W == None) return True;
    if (KFMeleeGun(W) != None || W.Class == class'Frag'
        || Syringe(W) != None || Welder(W) != None) return True;
    if (W.IsA('Crossbow') || W.IsA('Crossbuzzsaw')) return True;
    return False;
}

static function bool IsHeavyWeapon(KFWeapon W)
{
    if (W == None) return False;
    if (W.IsA('Deagle') || W.IsA('DualDeagle') || W.IsA('Magnum44Pistol') || W.IsA('Dual44Magnum')
        || W.IsA('Shotgun') || W.IsA('BoomStick') || W.IsA('BenelliShotgun') || W.IsA('KSGShotgun')
        || W.IsA('AA12AutoShotgun') || W.IsA('Trenchgun') || W.IsA('SCARMK17AssaultRifle')
        || W.IsA('AK47AssaultRifle') || W.IsA('M14EBRBattleRifle') || W.IsA('M4AssaultRifle')
        || W.IsA('M4203AssaultRifle') || W.IsA('FNFAL_ACOG_AssaultRifle') || W.IsA('MKb42AssaultRifle')
        || W.IsA('M99SniperRifle') || W.IsA('Winchester') || W.IsA('LAW') || W.IsA('M79GrenadeLauncher')
        || W.IsA('M32GrenadeLauncher') || W.IsA('SeekerSixRocketLauncher'))
        return True;
    if (KFShotgunFire(W.GetFireMode(0)) != None) return True;
    return False;
}

static function bool ShouldSkipShells(KFWeapon W)
{
    if (W == None) return True;
    if (IsNoFlashWeapon(W)) return True;
    if (W.IsA('FlameThrower') || W.IsA('HuskGun') || W.IsA('BlowerThrower')
        || W.IsA('BoomStick') || W.IsA('LAW') || W.IsA('M79GrenadeLauncher')
        || W.IsA('M32GrenadeLauncher') || W.IsA('SeekerSixRocketLauncher')
        || W.IsA('SealSquealHarpoonBomber') || W.IsA('PipeBombExplosive')
        || W.IsA('Magnum44Pistol') || W.IsA('Dual44Magnum'))
        return True;
    return False;
}

static function float RecoilScaleFor(KFWeapon W)
{
    if (W == None) return 1.0;
    if (W.IsA('BoomStick') || W.IsA('M99SniperRifle') || W.IsA('LAW')) return 1.75;
    if (W.IsA('Shotgun') || W.IsA('BenelliShotgun') || W.IsA('KSGShotgun') || W.IsA('Trenchgun')
        || W.IsA('AA12AutoShotgun') || W.IsA('M79GrenadeLauncher') || W.IsA('M32GrenadeLauncher')
        || KFShotgunFire(W.GetFireMode(0)) != None)
        return 1.50;
    if (W.IsA('Deagle') || W.IsA('DualDeagle') || W.IsA('Magnum44Pistol') || W.IsA('Dual44Magnum')
        || W.IsA('M14EBRBattleRifle') || W.IsA('Winchester'))
        return 1.35;
    if (W.IsA('SCARMK17AssaultRifle') || W.IsA('AK47AssaultRifle') || W.IsA('FNFAL_ACOG_AssaultRifle')
        || W.IsA('MKb42AssaultRifle') || W.IsA('MK23Pistol') || W.IsA('DualMK23Pistol'))
        return 1.15;
    if (W.IsA('FlameThrower')) return 0.15;
    if (W.IsA('Crossbow') || W.IsA('Crossbuzzsaw')) return 0.65;
    if (W.IsA('Bullpup') || W.IsA('M4AssaultRifle') || W.IsA('M4203AssaultRifle')
        || W.IsA('MP7MMedicGun') || W.IsA('MP5MMedicGun') || W.IsA('MAC10MP') || W.IsA('KrissMMedicGun'))
        return 0.82;
    return 1.0;
}

simulated function ConfigureFlashEmitter(Emitter Em, bool bHeavy)
{
    local int I;
    local float FlashMin, FlashMax;
    if (Em == None) return;
    Em.bHardAttach = False;
    Em.bHidden = False;
    Em.Style = STY_Additive;
    FlashMin = 4.2; FlashMax = 6.2;
    if (bHeavy) { FlashMin = 7.2; FlashMax = 10.5; }
    for (I = 0; I < Em.Emitters.Length; I++)
    {
        if (Em.Emitters[I] == None) continue;
        Em.Emitters[I].ZTest = True;
        // Sharpen the primary muzzle flame sprites so they pop crisply at 90Hz VR
        // without lingering as a slow blob on the barrel tip.
        if (I == 0 || I == 4)
        {
            Em.Emitters[I].LifetimeRange.Min = 0.055;
            Em.Emitters[I].LifetimeRange.Max = 0.085;
            Em.Emitters[I].StartSizeRange.X.Min = FlashMin;
            Em.Emitters[I].StartSizeRange.X.Max = FlashMax;
        }
        else if (I == 1 || I == 2 || I == 3)
        {
            Em.Emitters[I].LifetimeRange.Min = 0.09;
            Em.Emitters[I].LifetimeRange.Max = 0.14;
        }
    }
}

simulated function Emitter EnsureFlashEmitter(bool bHeavy, bool bOffhand)
{
    local class<Emitter> Cls;
    local Emitter Em;
    if (Level.NetMode == NM_DedicatedServer) return None;
    if (bOffhand)
    {
        if (OffhandFlash != None && !OffhandFlash.bDeleteMe) return OffhandFlash;
        Cls = class<Emitter>(DynamicLoadObject("ROEffects.MuzzleFlash3rdPistol", class'Class', True));
        if (Cls == None) return None;
        Em = Spawn(Cls, self);
        ConfigureFlashEmitter(Em, False);
        OffhandFlash = Em;
        return OffhandFlash;
    }
    if (bHeavy)
    {
        if (HeavyFlash != None && !HeavyFlash.bDeleteMe) return HeavyFlash;
        Cls = class<Emitter>(DynamicLoadObject("ROEffects.MuzzleFlash3rdKar", class'Class', True));
        if (Cls == None) Cls = class<Emitter>(DynamicLoadObject("ROEffects.MuzzleFlash3rdPistol", class'Class', True));
        if (Cls == None) return None;
        Em = Spawn(Cls, self);
        ConfigureFlashEmitter(Em, True);
        HeavyFlash = Em;
        return HeavyFlash;
    }
    if (PistolFlash != None && !PistolFlash.bDeleteMe) return PistolFlash;
    Cls = class<Emitter>(DynamicLoadObject("ROEffects.MuzzleFlash3rdPistol", class'Class', True));
    if (Cls == None) return None;
    Em = Spawn(Cls, self);
    ConfigureFlashEmitter(Em, False);
    PistolFlash = Em;
    return PistolFlash;
}

simulated function ConfigureShellEmitter(Emitter Em, float SizeScale, bool bLeftEject)
{
    local int I;
    local float SideSign;
    if (Em == None) return;
    SideSign = 1.0;
    if (bLeftEject) SideSign = -1.0;
    Em.bHardAttach = False;
    Em.bHidden = False;
    for (I = 0; I < Em.Emitters.Length; I++)
    {
        if (Em.Emitters[I] == None) continue;
        // Stock 1st-person KFShellEject has ZTest=False and huge StartSizeRange=3.25.
        // Force real world-space depth testing and realistic VR brass scale.
        Em.Emitters[I].ZTest = True;
    }
    if (Em.Emitters.Length > 0 && Em.Emitters[0] != None)
    {
        Em.Emitters[0].CoordinateSystem = PTCS_Independent;
        Em.Emitters[0].UseRotationFrom = PTRS_Actor;
        Em.Emitters[0].StartSizeRange.X.Min = SizeScale;
        Em.Emitters[0].StartSizeRange.X.Max = SizeScale;
        Em.Emitters[0].StartSizeRange.Y.Min = SizeScale;
        Em.Emitters[0].StartSizeRange.Y.Max = SizeScale;
        Em.Emitters[0].StartSizeRange.Z.Min = SizeScale;
        Em.Emitters[0].StartSizeRange.Z.Max = SizeScale;
        Em.Emitters[0].StartVelocityRange.X.Min = -18.0;
        Em.Emitters[0].StartVelocityRange.X.Max = 18.0;
        if (SideSign > 0.0)
        {
            Em.Emitters[0].StartVelocityRange.Y.Min = 72.0;
            Em.Emitters[0].StartVelocityRange.Y.Max = 112.0;
        }
        else
        {
            Em.Emitters[0].StartVelocityRange.Y.Min = -112.0;
            Em.Emitters[0].StartVelocityRange.Y.Max = -72.0;
        }
        Em.Emitters[0].StartVelocityRange.Z.Min = 55.0;
        Em.Emitters[0].StartVelocityRange.Z.Max = 95.0;
        Em.Emitters[0].Acceleration = vect(0, 0, -480);
        Em.Emitters[0].LifetimeRange.Min = 1.4;
        Em.Emitters[0].LifetimeRange.Max = 1.8;
    }
}

simulated function Emitter EnsureShellEmitter(class<Emitter> Cls, float SizeScale, bool bLeftEject)
{
    local int I, Slot;
    if (Cls == None || Level.NetMode == NM_DedicatedServer) return None;
    for (I = 0; I < ShellCacheCount; I++)
    {
        if (ShellClasses[I] == Cls && ShellEmitters[I] != None && !ShellEmitters[I].bDeleteMe)
        {
            ConfigureShellEmitter(ShellEmitters[I], SizeScale, bLeftEject);
            return ShellEmitters[I];
        }
    }
    if (ShellCacheCount < 4)
    {
        Slot = ShellCacheCount;
        ShellCacheCount++;
    }
    else
    {
        Slot = NextShellSlot;
        NextShellSlot = (NextShellSlot + 1) % 4;
        if (ShellEmitters[Slot] != None) { ShellEmitters[Slot].Destroy(); ShellEmitters[Slot] = None; }
    }
    ShellClasses[Slot] = Cls;
    ShellEmitters[Slot] = Spawn(Cls, self);
    ConfigureShellEmitter(ShellEmitters[Slot], SizeScale, bLeftEject);
    return ShellEmitters[Slot];
}

simulated function class<Emitter> ShellClassFor(KFWeapon W, out name OutBone, out float OutScale)
{
    local KFFire KF;
    local class<Emitter> Cls;
    OutBone = 'Shell_eject';
    OutScale = 0.68;
    if (ShouldSkipShells(W)) return None;
    KF = KFFire(W.GetFireMode(0));
    if (KF != None && KF.ShellEjectClass != None)
    {
        if (KF.ShellEjectBoneName != '') OutBone = KF.ShellEjectBoneName;
        if (IsHeavyWeapon(W)) OutScale = 0.76;
        return KF.ShellEjectClass;
    }
    if (KFShotgunFire(W.GetFireMode(0)) != None || W.IsA('Shotgun') || W.IsA('BenelliShotgun')
        || W.IsA('KSGShotgun') || W.IsA('AA12AutoShotgun') || W.IsA('Trenchgun'))
    {
        OutScale = 0.84;
        Cls = class<Emitter>(DynamicLoadObject("ROEffects.KFShellEjectShotty", class'Class', True));
        return Cls;
    }
    return None;
}

simulated function FireShot(KFWeapon W, KFVRWeaponVisual Vis, vector MuzzlePos, rotator ShotRot, float Units, Pawn InstigatorPawn, optional bool bOffhand)
{
    local Emitter FlashEm, ShellEm;
    local class<Emitter> ShellCls;
    local name ShellBone;
    local float ShellScale;
    local vector Fwd, ShellPos;
    local bool bHeavy, bFlame;

    if (W == None || Units < 1.0 || Level.NetMode == NM_DedicatedServer || IsNoFlashWeapon(W))
        return;

    Fwd = vector(ShotRot);
    bHeavy = IsHeavyWeapon(W);
    bFlame = W.IsA('FlameThrower') || W.IsA('HuskGun');

    // 1. World-space 3D muzzle flash + rising smoke
    if (!bFlame)
    {
        FlashEm = EnsureFlashEmitter(bHeavy, bOffhand);
        if (FlashEm != None)
        {
            FlashEm.SetLocation(MuzzlePos + Fwd * (0.03 * Units));
            FlashEm.SetRotation(ShotRot);
            FlashEm.Trigger(W, InstigatorPawn);
            if (bOffhand) { ActiveOffhandFlash = FlashEm; OffhandFlashKeep = 0.12; }
            else { ActiveMainFlash = FlashEm; MainFlashKeep = 0.12; }
        }
    }

    // 2. Dynamic muzzle flash point light (warm orange burst lighting walls/Zeds/hands)
    SetLocation(MuzzlePos + Fwd * (0.12 * Units));
    LightType = LT_Steady;
    LightEffect = LE_NonIncidence;
    bDynamicLight = True;
    LightHue = 26;
    LightSaturation = 108;
    if (bHeavy) { PeakLightBrightness = 255; PeakLightRadius = 15; LightDuration = 0.075; }
    else if (bFlame) { PeakLightBrightness = 190; PeakLightRadius = 10; LightDuration = 0.060; }
    else { PeakLightBrightness = 232; PeakLightRadius = 11; LightDuration = 0.062; }
    LightBrightness = PeakLightBrightness;
    LightRadius = PeakLightRadius;
    LightRemaining = LightDuration;

    // 3. World-space spinning brass / shotgun shell ejection
    ShellCls = ShellClassFor(W, ShellBone, ShellScale);
    if (ShellCls != None)
    {
        ShellEm = EnsureShellEmitter(ShellCls, ShellScale, bOffhand);
        if (ShellEm != None)
        {
            if (Vis != None) ShellPos = Vis.ShellEjectWorld(MuzzlePos, ShotRot, Units, ShellBone);
            else ShellPos = MuzzlePos - Fwd * (0.14 * Units);
            ShellEm.SetLocation(ShellPos);
            ShellEm.SetRotation(ShotRot);
            ShellEm.Trigger(W, InstigatorPawn);
        }
    }
}

simulated function UpdateEffects(float RealDelta, vector MainMuzzle, rotator MainRot, float Units, optional bool bHasOffhand, optional vector OffhandMuzzle, optional rotator OffhandRot)
{
    local float Frac;
    if (MainFlashKeep > 0.0)
    {
        MainFlashKeep = FMax(0.0, MainFlashKeep - RealDelta);
        if (ActiveMainFlash != None && !ActiveMainFlash.bDeleteMe)
        {
            ActiveMainFlash.SetLocation(MainMuzzle + vector(MainRot) * (0.03 * Units));
            ActiveMainFlash.SetRotation(MainRot);
        }
    }
    if (OffhandFlashKeep > 0.0)
    {
        OffhandFlashKeep = FMax(0.0, OffhandFlashKeep - RealDelta);
        if (bHasOffhand && ActiveOffhandFlash != None && !ActiveOffhandFlash.bDeleteMe)
        {
            ActiveOffhandFlash.SetLocation(OffhandMuzzle + vector(OffhandRot) * (0.03 * Units));
            ActiveOffhandFlash.SetRotation(OffhandRot);
        }
    }
    if (LightRemaining > 0.0)
    {
        LightRemaining = FMax(0.0, LightRemaining - RealDelta);
        if (LightRemaining <= 0.0)
        {
            LightType = LT_None;
            LightBrightness = 0;
            bDynamicLight = False;
        }
        else
        {
            Frac = FClamp(LightRemaining / FMax(0.001, LightDuration), 0.0, 1.0);
            LightBrightness = byte(Clamp(int(float(PeakLightBrightness) * Frac), 0, 255));
        }
    }
}

simulated function ClearLight()
{
    LightRemaining = 0.0;
    LightType = LT_None;
    LightBrightness = 0;
    bDynamicLight = False;
}

simulated function Destroyed()
{
    local int I;
    ClearLight();
    if (PistolFlash != None) { PistolFlash.Destroy(); PistolFlash = None; }
    if (HeavyFlash != None) { HeavyFlash.Destroy(); HeavyFlash = None; }
    if (OffhandFlash != None) { OffhandFlash.Destroy(); OffhandFlash = None; }
    for (I = 0; I < 4; I++)
        if (ShellEmitters[I] != None) { ShellEmitters[I].Destroy(); ShellEmitters[I] = None; }
    Super.Destroyed();
}

defaultproperties
{
    DrawType=DT_None
    LightType=LT_None
    bDynamicLight=False
    bNoDelete=False
    RemoteRole=ROLE_None
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
}
