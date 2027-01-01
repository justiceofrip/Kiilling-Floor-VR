// Hidden runtime measurement of the installed reload grasp; no gameplay callbacks.
// Only normalized sampling times are authored here, not extracted pose data.
// Uses Magazine-Rest space (identical to original SCAR) for BOTH profiled weapons
// AND generic/universal rifles & SMGs so the magazine stays 100% upright with your
// VR controller while all 15 fingers wrap Tripwire's exact sculpted grasp around it!
class KFVRMagazineGrip extends KFVRWeaponVisual;

var name SampleSequence;
var float SampleFrame, SampleRate, SourcePalmDistance, SampleMarker;
var coords ReloadMagazine;

// True when initialized via InitializeGenericMagazine (UniversalReload rifles & SMGs).
// Like InitializeMagazine, GripPose[0..15] is stored in Magazine-Rest space so:
//   - Held magazines align 1:1 upright with controller rotation (NEVER sideways/twisted!)
//   - LeftHand snaps all 15 sculpted fingers around the exact drum/banana/stick/box mag
//   - Pulling a seated magazine latches cleanly at (Visual.GenMagRest(), Visual.Rotation)
var bool bGenericMagazine;

simulated function bool InitializeMagazine(KFVRWeaponVisual Source)
{
    local coords C, P, Rest;
    local int I;
    local KFWeapon W;
    if (Source == None || Source.SourceWeapon == None || Source.MagazineBone == '') return False;
    W = KFWeapon(Source.SourceWeapon);
    if (W == None) return False;
    SampleMarker = class'KFVRWeaponProfile'.static.MagazineGraspFrame(W);
    if (SampleMarker < 0 || SampleMarker > 1) return False;
    SourceWeapon = W; LinkMesh(W.Mesh);
    SetLocation(vect(0, 0, 0)); SetRotation(rot(0, 0, 0));
    SetDrawScale(1); SetDrawScale3D(vect(1, 1, 1));
    // Each profile selects a measured stable replacement-magazine grasp.
    if (!HasAnim(W.ReloadAnim) || !PlayAnim(W.ReloadAnim, 0, 0, 0)) return False;
    EnableChannelNotify(0, 0); SetAnimFrame(SampleMarker, 0, 0); StopAnimating();
    GetAnimParams(0, SampleSequence, SampleFrame, SampleRate);
    BoneRefresh(); ReloadMagazine = GetBoneCoords(Source.MagazineBone);
    P = GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(True, 0));
    SourcePalmDistance = VSize(P.Origin - ReloadMagazine.Origin);
    if (SampleSequence != W.ReloadAnim || Abs(SampleFrame - SampleMarker) > 0.01
        || SourcePalmDistance < 5
        || SourcePalmDistance > class'KFVRWeaponProfile'.static.MagazineGraspLimit(W) * Source.ModelUnitsPerMetre)
        return False;
    Rest.XAxis = Source.MagazineX; Rest.YAxis = Source.MagazineY; Rest.ZAxis = Source.MagazineZ;
    for (I = 0; I < 16; I++)
    {
        C = GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(True, I));
        if (I > 0 && (VSize(C.Origin - P.Origin) < 0.1 || VSize(C.Origin - P.Origin) > 100)) return False;
        if (Abs(VSize(C.XAxis) - 1) > 0.01 || Abs(C.XAxis dot C.YAxis) > 0.01) return False;
        C.Origin = class'KFVRHandPoseMath'.static.ChangeBasis(C.Origin - ReloadMagazine.Origin, ReloadMagazine, Rest);
        C.XAxis = class'KFVRHandPoseMath'.static.ChangeBasis(C.XAxis, ReloadMagazine, Rest);
        C.YAxis = class'KFVRHandPoseMath'.static.ChangeBasis(C.YAxis, ReloadMagazine, Rest);
        C.ZAxis = class'KFVRHandPoseMath'.static.ChangeBasis(C.ZAxis, ReloadMagazine, Rest);
        GripPose[I] = C;
    }
    C = GripBone(0); PalmLocal = C.Origin;
    // Deagle & MK23 Reload animations cant the wrist/gun sideways during magazine fetch;
    // keep their held magazine centered in the ergonomic left-palm pocket (matching 9mm)
    // and avoid snapping/twisting the visual left hand away from the real VR controller!
    if (KFVRTrackedDeagle(W) != None || KFVRTrackedMK23(W) != None)
    {
        PalmLocal.X = FClamp(PalmLocal.X, -24.0, -14.0);
        PalmLocal.Y = FClamp(PalmLocal.Y, -13.0, -7.0);
        PalmLocal.Z = FClamp(PalmLocal.Z, -12.0, -3.0);
        bLeftPalmPose = False;
        bLeftGripPose = False;
    }
    else
    {
        bLeftPalmPose = True;
        bLeftGripPose = True;
    }
    bCalibrated = True;
    Log("KFVR_MAGAZINE_GRIP weapon=" $ W.Class $ " sequence=" $ SampleSequence $ " frame=" $ SampleFrame $ " palm=" $ PalmLocal);
    return True;
}

// Audited normalized ReloadAnim markers where each rifle/SMG's magazine is cleanly detached
// from the receiver and gripped ergonomically by Tripwire's sculpted left hand.
// Returns:
//   >= 0.0 : exact audited frame for stock KF1 weapon
//   -1.0   : auto-discover cleanly in gun-chassis space (for custom/mod weapons)
//   -2.0   : explicitly skip ReloadAnim sampling (e.g. MP5/MP7 dual-bone or inverted mag toss -> use ergonomic upright hold)
static function float AuditedGenericGraspFrame(KFWeapon W)
{
    if (W == None) return -2.0;
    // Neon SCAR (and any SCAR subclass): exact audited frame 0.58 matching original SCAR 1:1!
    if (W.IsA('SCARMK17AssaultRifle')) return 0.58;
    // AK-47, Golden AK-47, Neon AK-47: detached curved banana-mag middle/lower body grip
    if (W.IsA('AK47AssaultRifle')) return 0.32;
    // M4, Camo M4, M4203: tight upright STANAG mag grip at pull start (before mag toss at 0.20)
    if (W.IsA('M4AssaultRifle')) return 0.16;
    // MKb42: mid-body upright StG-44 curved mag grip (clear feed lips for clean magwell insertion!)
    if (W.IsA('MKb42AssaultRifle')) return 0.36;
    // FN FAL ACOG: SCAR-style cradle grasp on detached 7.62 box mag
    if (W.IsA('FNFAL_ACOG_AssaultRifle')) return 0.44;
    // Thompson Drum & Dr. T's Lead Delivery System (SPThompson): upright left-rim drum grip
    if (W.IsA('ThompsonDrumSMG') || W.IsA('SPThompsonSMG')) return 0.28;
    // Rising Storm Thompson SMG: upright vertical stick-mag grip
    if (W.IsA('ThompsonSMG')) return 0.36;
    // M14 EBR: detached box-mag grip
    if (W.IsA('M14EBRBattleRifle')) return 0.40;
    // M7A3 Medic rifle: detached mag grip
    if (W.IsA('M7A3MMedicGun')) return 0.28;
    // Kriss Medic SMG: detached long stick-mag grip
    if (W.IsA('KrissMMedicGun')) return 0.36;
    // MAC-10: upright stick-mag grip
    if (W.IsA('MAC10MP')) return 0.24;
    // HSG-1 KSG: under-cupped rotary drum grip
    if (W.IsA('KSGShotgun')) return 0.44;
    // AA-12: upright drum grip
    if (W.IsA('AA12AutoShotgun')) return 0.44;
    // MP5 (dual Empty_Magazine/Full_Magazine toss) & MP7 (palm ahead of mag): use clean ergonomic hold
    if (W.IsA('MP5MMedicGun') || W.IsA('MP7MMedicGun')) return -2.0;
    return -1.0;
}

// Validates that a candidate ReloadAnim palm pose in Magazine-Rest space is anatomically
// ergonomic (fingers point forward, hand is upright beer-can OR SCAR under-cradle, and palm
// never sits ahead of the magazine putting the mag behind the player's wrist).
static function bool IsErgonomicRestGrasp(vector PalmInMag, vector PalmXInMag, vector PalmZInMag, float MaxDist)
{
    local float Dist;
    Dist = VSize(PalmInMag);
    if (Dist < 8.0 || Dist > MaxDist) return False;
    if (PalmInMag.X > 22.0) return False;
    if (PalmXInMag.X < 0.45) return False;
    if (PalmZInMag.Z < 0.35 && PalmZInMag.Y > -0.75) return False;
    return True;
}

static function vector ProjectToCoords(vector V, coords F)
{
    local vector R;
    R.X = V dot F.XAxis;
    R.Y = V dot F.YAxis;
    R.Z = V dot F.ZAxis;
    return R;
}

// Captures Tripwire's exact sculpted 16-bone left-hand magazine grasp from W.ReloadAnim
// in Magazine-Rest space (identical to original SCAR's InitializeMagazine!) for ALL
// UniversalReload rifles & SMGs so the magazine stays 100% upright with the VR controller
// while all 15 fingers wrap naturally around the weapon's exact magazine/drum geometry!
simulated function bool InitializeGenericMagazine(KFVRWeaponVisual Source)
{
    local KFWeapon W;
    local name MagB, AltBone;
    local float AuditedF, BestFrame, BestScore, Dist, DetachDist, Score, Limit, CandF;
    local int K, I;
    local coords P, MagC, C, Rest, RPalm0, Mag0, RPalm;
    local vector IdleRel, CurRel, CandPalmInMag, CandPX, CandPZ;
    local bool bValidFingers, bValidBone;

    if (Source == None || Source.SourceWeapon == None || !Source.bGenMagFound || Source.GenMagBone == '')
        return False;
    W = KFWeapon(Source.SourceWeapon);
    if (W == None || W.Mesh == None || W.ReloadAnim == '') return False;
    if (W.IsA('M99SniperRifle') || W.IsA('Crossbow') || W.IsA('LAW') || W.IsA('SeekerSixRocketLauncher')
        || W.IsA('FlameThrower') || W.IsA('BlowerThrower'))
        return False;

    AuditedF = AuditedGenericGraspFrame(W);
    if (AuditedF <= -1.5) return False;

    MagB = Source.GenMagBone;
    SourceWeapon = W;
    ModelUnitsPerMetre = Source.ModelUnitsPerMetre;
    LinkMesh(W.Mesh);
    SetLocation(vect(0, 0, 0)); SetRotation(rot(0, 0, 0));
    SetDrawScale(1.0); SetDrawScale3D(vect(1, 1, 1));

    Rest.XAxis = Source.GenMagX;
    Rest.YAxis = Source.GenMagY;
    Rest.ZAxis = Source.GenMagZ;

    // Measure gun-chassis-relative Idle magazine offset so gun tilt during Reload NEVER fakes detachment!
    if (HasAnim('Idle') && PlayAnim('Idle', 0, 0, 0))
    {
        EnableChannelNotify(0, 0); SetAnimFrame(0.0, 0, 0); StopAnimating(); BoneRefresh();
        RPalm0 = GetBoneCoords('Hands_RArmPalm');
        Mag0 = GetBoneCoords(MagB);
        IdleRel = ProjectToCoords(Mag0.Origin - RPalm0.Origin, RPalm0);
    }

    if (!HasAnim(W.ReloadAnim) || !PlayAnim(W.ReloadAnim, 0, 0, 0)) return False;
    EnableChannelNotify(0, 0);

    Limit = 0.22 * Source.ModelUnitsPerMetre;
    BestFrame = -1.0;
    BestScore = 999999.0;

    if (AuditedF >= 0.0)
    {
        BestFrame = AuditedF;
    }
    else
    {
        // Gun-chassis-relative auto-discovery for custom / workshop weapons.
        for (K = 3; K <= 16; K++)
        {
            CandF = float(K) * 0.04;
            SetAnimFrame(CandF, 0, 0); StopAnimating(); BoneRefresh();
            RPalm = GetBoneCoords('Hands_RArmPalm');
            MagC = GetBoneCoords(MagB);
            P = GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(True, 0));
            if (VSize(MagC.XAxis) < 0.9 || VSize(P.XAxis) < 0.9 || VSize(RPalm.XAxis) < 0.9) continue;
            CurRel = ProjectToCoords(MagC.Origin - RPalm.Origin, RPalm);
            DetachDist = VSize(CurRel - IdleRel);
            if (DetachDist < 12.0) continue;

            CandPalmInMag = class'KFVRHandPoseMath'.static.ChangeBasis(P.Origin - MagC.Origin, MagC, Rest);
            CandPX = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(P.XAxis, MagC, Rest));
            CandPZ = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(P.ZAxis, MagC, Rest));
            if (!IsErgonomicRestGrasp(CandPalmInMag, CandPX, CandPZ, Limit)) continue;

            bValidFingers = True;
            for (I = 1; I < 16; I++)
            {
                C = GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(True, I));
                bValidBone = (VSize(C.Origin - P.Origin) >= 0.1 && VSize(C.Origin - P.Origin) <= 250.0
                    && Abs(VSize(C.XAxis) - 1.0) <= 0.03 && Abs(C.XAxis dot C.YAxis) <= 0.03);
                if (!bValidBone)
                {
                    AltBone = class'KFVRHandPoseMath'.static.FallbackSourceBone(True, I);
                    if (AltBone != '')
                    {
                        C = GetBoneCoords(AltBone);
                        bValidBone = (VSize(C.Origin - P.Origin) >= 0.1 && VSize(C.Origin - P.Origin) <= 250.0
                            && Abs(VSize(C.XAxis) - 1.0) <= 0.03 && Abs(C.XAxis dot C.YAxis) <= 0.03);
                    }
                }
                if (!bValidBone) { bValidFingers = False; break; }
            }
            if (!bValidFingers) continue;

            Dist = VSize(CandPalmInMag);
            Score = Dist - FMin(DetachDist, 80.0) * 0.15;
            if (Score < BestScore)
            {
                BestScore = Score;
                BestFrame = CandF;
            }
        }
    }

    if (BestFrame < 0.0) return False;

    SampleMarker = BestFrame;
    SetAnimFrame(BestFrame, 0, 0); StopAnimating();
    GetAnimParams(0, SampleSequence, SampleFrame, SampleRate);
    BoneRefresh();
    ReloadMagazine = GetBoneCoords(MagB);
    P = GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(True, 0));
    SourcePalmDistance = VSize(P.Origin - ReloadMagazine.Origin);
    if (VSize(ReloadMagazine.XAxis) < 0.9 || VSize(P.XAxis) < 0.9
        || SourcePalmDistance < 5.0 || SourcePalmDistance > Limit)
        return False;

    // Store all 16 hand bones in Magazine-Rest space (identical to InitializeMagazine!).
    for (I = 0; I < 16; I++)
    {
        C = GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(True, I));
        if (I > 0 && (VSize(C.Origin - P.Origin) < 0.1 || VSize(C.Origin - P.Origin) > 250.0
            || Abs(VSize(C.XAxis) - 1.0) > 0.03 || Abs(C.XAxis dot C.YAxis) > 0.03))
        {
            AltBone = class'KFVRHandPoseMath'.static.FallbackSourceBone(True, I);
            if (AltBone != '') C = GetBoneCoords(AltBone);
        }
        if (I > 0 && (VSize(C.Origin - P.Origin) < 0.1 || VSize(C.Origin - P.Origin) > 250.0
            || Abs(VSize(C.XAxis) - 1.0) > 0.03 || Abs(C.XAxis dot C.YAxis) > 0.03))
            return False;
        C.Origin = class'KFVRHandPoseMath'.static.ChangeBasis(C.Origin - ReloadMagazine.Origin, ReloadMagazine, Rest);
        C.XAxis = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(C.XAxis, ReloadMagazine, Rest));
        C.YAxis = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(C.YAxis, ReloadMagazine, Rest));
        C.ZAxis = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(C.ZAxis, ReloadMagazine, Rest));
        GripPose[I] = C;
    }
    PalmLocal = GripPose[0].Origin;
    LeftPalmSpan = VSize(GripPose[7].Origin - GripPose[0].Origin);

    bGenericMagazine = True;
    bLeftPalmPose = True;
    bLeftGripPose = True;
    bCalibrated = True;
    Log("KFVR_GENERIC_MAG_GRIP weapon=" $ W.Class $ " bone=" $ MagB $ " frame=" $ SampleFrame $ " dist=" $ SourcePalmDistance $ " palmInMag=" $ PalmLocal);
    return True;
}

// World position of the upright generic magazine root when held at controller (HandPos, HandRot).
simulated function vector HeldMagWorldPos(vector HandPos, rotator HandRot, float Units)
{
    local float Scale;
    Scale = Units / FMax(1.0, ModelUnitsPerMetre);
    return HandPos - ((PalmLocal * Scale) >> HandRot);
}

// Places this invisible grip-pose guide directly on a seated magazine inside the rifle
// so LeftHand latches 1:1 onto the magazine in the magwell BEFORE pulling it out!
simulated function PoseAtSeatedMag(vector MagRestWorld, rotator GunVisualRot, float Units)
{
    SetDrawScale(Units / FMax(1.0, ModelUnitsPerMetre));
    SetRotation(GunVisualRot);
    SetLocation(MagRestWorld);
    bHidden = False;
}

simulated function PoseAt(vector GripPosition, rotator GripRotation, float Units, optional bool bSkipCal)
{
    SetDrawScale(Units / FMax(1.0, ModelUnitsPerMetre));
    SetRotation(GripRotation);
    SetLocation(GripPosition - ((PalmLocal * DrawScale) >> GripRotation));
    bHidden = False;
}

defaultproperties
{
    DrawType=DT_None
    bHidden=True
}
