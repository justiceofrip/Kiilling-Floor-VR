// Universal physical VR melee handler for ALL Killing Floor KFMeleeGun classes
// (Katana, Fire Axe, Claymore, Machete, Dwarf Axe, Scythe, Bat, etc.).
// Uses physical swing velocity + swept blade-segment traces; fast or two-handed
// swings trigger heavy alt-fire (FireMode[1]) decapitation damage.
class KFVRPhysicalMelee extends Info;

var KFVRWeaponRig Rig;
var KFMeleeGun ActiveMelee;
var KFVRMeleeState Motion;
var bool bMotionArmed, bArmSettling, bMotionSampled, bHeavySwing;
var vector ArmPoint, BladeBase, BladeTip;
var float ArmTime, LastMotionTime, WindowUntil, SwingSpeed;
var int LastMotionSerial, SwingCount, LastHitSwing, HitCount;

function ResetMotion()
{
    if (Motion != None) Motion.ResetTracking();
    WindowUntil = 0; SwingSpeed = 0; bMotionArmed = False; bArmSettling = False;
    bMotionSampled = False; bHeavySwing = False;
    LastMotionSerial = 0; LastMotionTime = 0;
}

static function float BladeLengthFor(KFMeleeGun M)
{
    local KFMeleeFire MF;
    local float RangeM;
    if (M == None) return 0.55;
    MF = KFMeleeFire(M.GetFireMode(0));
    if (MF != None && MF.weaponRange > 10.0)
    {
        // Map stock UE2 weaponRange (typically 55..95 UU) into ergonomic VR blade length (0.45..0.95 m).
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

function Update(KFVRWeaponRig R, KFMeleeGun M)
{
    local vector GripPos, TipPos, BasePos, LocalTip, LocalBase, StartTip, StartBase;
    local KFMeleeFire LightMode, HeavyMode, UseMode;
    local float Now, BladeLenM, FireRateInterval, SweepSeconds;
    local bool Strike;

    Rig = R;
    if (R == None || M == None || R.PC == None || R.PC.Pawn == None || R.bHolstered || !R.DominantTracked())
    {
        ActiveMelee = None; ResetMotion(); return;
    }
    if (ActiveMelee != M)
    {
        ActiveMelee = M; ResetMotion();
    }
    if (R.Visual == None || !R.Visual.bCalibrated) { ResetMotion(); return; }

    BladeLenM = BladeLengthFor(M);
    GripPos = R.DominantHandPosition();
    BasePos = GripPos;
    // Project blade forward along the controller / weapon aim axis.
    TipPos = GripPos + vector(R.AimRotation) * (BladeLenM * R.Tracking.UnitsPerMetre);
    BladeBase = BasePos; BladeTip = TipPos;

    Now = R.Tracking.InputSeconds;
    if (R.Tracking.InputSerial <= 0 || !(Now >= 0 && Now <= 1000000000)) { ResetMotion(); return; }
    if (bMotionSampled && (R.Tracking.InputSerial <= LastMotionSerial || Now <= LastMotionTime)) return;
    bMotionSampled = True; LastMotionSerial = R.Tracking.InputSerial; LastMotionTime = Now;

    if (VSize(GripPos - R.DockPosition(3)) < 0.20 * R.Tracking.UnitsPerMetre) { ResetMotion(); return; }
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
    FireRateInterval = FMax(0.18, LightMode.default.FireRate / FMax(0.2, LightMode.GetFireSpeed())) * FClamp(Level.TimeDilation, 0.2, 1.0);
    Strike = Motion.Sample(LocalTip, Now, Level.TimeSeconds, FireRateInterval, LocalBase);
    SwingSpeed = Motion.Speed;

    if (Strike)
    {
        SwingCount++;
        WindowUntil = Now + 0.18;
        // Two-handed grip OR high-speed chop triggers heavy alt-fire decapitation strike!
        bHeavySwing = (HeavyMode != None) && (R.bSupportHeld || SwingSpeed >= 3.6);
        UseMode = LightMode;
        if (bHeavySwing) UseMode = HeavyMode;
        if (UseMode.FireSound != None)
            M.PlayOwnedSound(UseMode.FireSound, SLOT_Interact, UseMode.TransientSoundVolume, , UseMode.TransientSoundRadius, , False);
        StartTip = Motion.SweepFrom; StartBase = Motion.SweepBase; SweepSeconds = Motion.SweepSeconds;
    }
    else
    {
        StartTip = Motion.Previous; StartBase = Motion.PreviousBase; SweepSeconds = Motion.StepSeconds;
        if (Now < WindowUntil && !Motion.ContactEligible()) WindowUntil = 0;
    }

    if ((Strike || Motion.ContactEligible()) && Now < WindowUntil && LastHitSwing != SwingCount)
    {
        UseMode = LightMode;
        if (bHeavySwing && HeavyMode != None) UseMode = HeavyMode;
        if (PerformSweep(M, UseMode,
            R.PC.Pawn.Location + ((StartTip * R.Tracking.UnitsPerMetre) >> R.Tracking.BodyRotation), TipPos,
            R.PC.Pawn.Location + ((StartBase * R.Tracking.UnitsPerMetre) >> R.Tracking.BodyRotation), BasePos,
            GripPos, SweepSeconds))
        {
            WindowUntil = 0;
            LastHitSwing = SwingCount;
            HitCount++;
        }
    }
}

function bool PerformSweep(KFMeleeGun M, KFMeleeFire Mode, vector FromTip, vector ToTip, vector FromBase, vector ToBase, vector Grip, float Seconds)
{
    local Pawn Inst;
    local Actor Hit, Blocker;
    local vector Pos, HitNorm, OccPos, OccNorm, TraceFrom, TraceTo, Extent, Dir;
    local int Intervals, Idx, Dmg;
    local float LenM, ContactR;
    local bool Backstab;

    Inst = Rig.PC.Pawn;
    if (Inst == None || Mode == None || !(Seconds > 0 && Seconds <= 1.0)) return False;

    // Prevent reaching through solid walls
    Blocker = Inst.Trace(OccPos, OccNorm, Grip, Rig.Tracking.HeadPosition, False);
    if (Blocker != None) return False;

    ContactR = 0.055; // 5.5cm generous blade thickness
    LenM = FMax(VSize(FromTip - FromBase), VSize(ToTip - ToBase)) / Rig.Tracking.UnitsPerMetre;
    Intervals = Clamp(class'KFVRMeleeGeometry'.static.TraceIntervals(LenM, ContactR), 2, 16);
    Extent = vect(1, 1, 1) * (ContactR * Rig.Tracking.UnitsPerMetre);

    for (Idx = Intervals; Idx >= 0; Idx--)
    {
        TraceFrom = class'KFVRMeleeGeometry'.static.BladePoint(FromBase, FromTip, Idx, Intervals);
        TraceTo = class'KFVRMeleeGeometry'.static.BladePoint(ToBase, ToTip, Idx, Intervals);
        if (!class'KFVRMeleeGeometry'.static.MovingContact(TraceFrom, TraceTo, Seconds, Rig.Tracking.UnitsPerMetre, 1.1)) continue;
        Hit = Inst.Trace(Pos, HitNorm, TraceTo, TraceFrom, True, Extent);
        if (Hit == None || Hit == Inst || Hit == M) continue;
        Blocker = Inst.Trace(OccPos, OccNorm, Pos, Grip, False);
        if (Blocker != None && Blocker != Hit) { Hit = Blocker; Pos = OccPos; HitNorm = OccNorm; }
        Dir = Normal(TraceTo - TraceFrom);
        break;
    }
    if (Hit == None || Hit == Inst || Hit == M || Hit.bDeleteMe) return False;

    if (Hit.IsA('ExtendedZCollision') && KFMonster(Hit.Base) != None) Hit = Hit.Base;
    Dmg = Mode.MeleeDamage;
    if (KFPlayerReplicationInfo(Inst.PlayerReplicationInfo) != None
        && KFPlayerReplicationInfo(Inst.PlayerReplicationInfo).ClientVeteranSkill != None)
    {
        Dmg = int(float(Dmg) * KFPlayerReplicationInfo(Inst.PlayerReplicationInfo).ClientVeteranSkill.static.GetMeleeMovementSpeedModifier(KFPlayerReplicationInfo(Inst.PlayerReplicationInfo)));
        if (Dmg < Mode.MeleeDamage) Dmg = Mode.MeleeDamage;
    }

    Backstab = Pawn(Hit) != None && Vehicle(Hit) == None && (Normal(Hit.Location - Inst.Location) dot vector(Hit.Rotation)) > 0;
    if (Backstab) Dmg *= 2;
    if (KFMonster(Hit) != None) KFMonster(Hit).bBackstabbed = Backstab;

    // On dedicated/remote multiplayer clients, invoke stock server fire for authoritative server damage.
    if (Level.NetMode == NM_Client)
    {
        if (bHeavySwing) M.ServerStartFire(1);
        else M.ServerStartFire(0);
    }
    else
    {
        Hit.TakeDamage(Dmg, Inst, Pos, Dir * 8000.0, Mode.hitDamageClass);
    }

    // Play fleshy hit sound & turn the VR blade bloody on Zed hit!
    if (Pawn(Hit) != None)
    {
        if (Mode.MeleeHitSounds.Length > 0)
            M.PlayOwnedSound(Mode.MeleeHitSounds[Rand(Mode.MeleeHitSounds.Length)], SLOT_None, Mode.MeleeHitVolume, , 120.0);
        if (M.BloodyMaterial != None && Rig.Visual != None && M.BloodSkinSwitchArray >= 0 && M.BloodSkinSwitchArray < Rig.Visual.Skins.Length)
            Rig.Visual.Skins[M.BloodSkinSwitchArray] = M.BloodyMaterial;
    }

    if (bHeavySwing)
    {
        Rig.PulseRight(0.75, 55);
        if (Rig.bSupportHeld) Rig.PulseLeft(0.65, 45);
    }
    else
    {
        Rig.PulseRight(0.45, 32);
        if (Rig.bSupportHeld) Rig.PulseLeft(0.35, 25);
    }
    return True;
}

defaultproperties
{
    RemoteRole=ROLE_None
}
