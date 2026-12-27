// Hidden runtime measurement of the installed reload grasp; no gameplay callbacks.
// Only normalized sampling times are authored here, not extracted pose data.
// Supports both profiled weapons (MagazineBone rest-space) AND generic/universal
// rifles & SMGs (Palm-space 16-bone grasp: zero wrist twist, 1:1 sculpted fingers!).
class KFVRMagazineGrip extends KFVRWeaponVisual;

var name SampleSequence;
var float SampleFrame, SampleRate, SourcePalmDistance, SampleMarker;
var coords ReloadMagazine;

// Palm-space magazine grasp (used by UniversalReload weapons so the player's VR wrist
// stays 100% 1:1 with the real controller while all 15 fingers wrap Tripwire's exact
// sculpted pose around that weapon's specific drum/banana/stick/box magazine!).
var bool bPalmSpaceGeneric;
var vector GenMagInPalmOrigin, GenMagInPalmX, GenMagInPalmY, GenMagInPalmZ;
var vector PalmInMagOrigin, PalmInMagX, PalmInMagY, PalmInMagZ;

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

// Captures Tripwire's exact sculpted 16-bone left-hand magazine grasp from W.ReloadAnim
// for ANY UniversalReload rifle or SMG (Neon SCAR, AK47, Gold/Neon AK47, Thompson,
// Thompson Drum, Dr. T's Lead Delivery System, M4, Camo M4, MKb42, FN FAL ACOG, etc.).
// Stores the magazine in Palm space so your real VR wrist stays 100% untwisted while
// all 15 fingers wrap naturally around the weapon's exact magazine/drum geometry!
simulated function bool InitializeGenericMagazine(KFVRWeaponVisual Source)
{
    local KFWeapon W;
    local name MagB, AltBone;
    local float Cands[8], BestFrame, BestScore, Dist, DetachDist, Score, Limit;
    local int NumCands, K, I;
    local coords P, MagC, C, Ident, MagRestFrame;
    local bool bValidFingers, bValidBone;

    if (Source == None || Source.SourceWeapon == None || !Source.bGenMagFound || Source.GenMagBone == '')
        return False;
    W = KFWeapon(Source.SourceWeapon);
    if (W == None || W.Mesh == None || W.ReloadAnim == '') return False;
    if (W.IsA('M99SniperRifle') || W.IsA('Crossbow') || W.IsA('LAW') || W.IsA('SeekerSixRocketLauncher')
        || W.IsA('FlameThrower') || W.IsA('BlowerThrower'))
        return False;

    MagB = Source.GenMagBone;
    SourceWeapon = W;
    ModelUnitsPerMetre = Source.ModelUnitsPerMetre;
    LinkMesh(W.Mesh);
    SetLocation(vect(0, 0, 0)); SetRotation(rot(0, 0, 0));
    SetDrawScale(1.0); SetDrawScale3D(vect(1, 1, 1));
    if (!HasAnim(W.ReloadAnim) || !PlayAnim(W.ReloadAnim, 0, 0, 0)) return False;
    EnableChannelNotify(0, 0);

    // Neon SCAR (and any SCAR subclass) uses SCAR's audited frame 0.58!
    if (W.IsA('SCARMK17AssaultRifle'))
    {
        Cands[0] = 0.58; NumCands = 1;
    }
    else
    {
        Cands[0] = 0.50; Cands[1] = 0.56; Cands[2] = 0.62; Cands[3] = 0.44;
        Cands[4] = 0.68; Cands[5] = 0.38; Cands[6] = 0.32; Cands[7] = 0.74;
        NumCands = 8;
    }

    Limit = 0.28 * Source.ModelUnitsPerMetre;
    BestFrame = -1.0;
    BestScore = 999999.0;

    for (K = 0; K < NumCands; K++)
    {
        SetAnimFrame(Cands[K], 0, 0); StopAnimating(); BoneRefresh();
        MagC = GetBoneCoords(MagB);
        P = GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(True, 0));
        if (VSize(MagC.XAxis) < 0.9 || VSize(P.XAxis) < 0.9) continue;
        Dist = VSize(P.Origin - MagC.Origin);
        if (Dist < 3.0 || Dist > Limit) continue;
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
            if (!bValidBone)
            {
                bValidFingers = False;
                break;
            }
        }
        if (!bValidFingers) continue;
        DetachDist = VSize(MagC.Origin - Source.GenMagLocal);
        // Strongly prefer frames where the magazine is actively held detached in the left hand.
        Score = Dist;
        if (DetachDist < 3.5) Score += 45.0;
        if (Score < BestScore)
        {
            BestScore = Score;
            BestFrame = Cands[K];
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

    Ident.Origin = vect(0, 0, 0);
    Ident.XAxis = vect(1, 0, 0); Ident.YAxis = vect(0, 1, 0); Ident.ZAxis = vect(0, 0, 1);

    // Store all 16 hand bones in Palm space (Palm at origin with identity axes = ZERO wrist twist!).
    for (I = 0; I < 16; I++)
    {
        C = GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(True, I));
        if (I > 0 && (VSize(C.Origin - P.Origin) < 0.1 || VSize(C.Origin - P.Origin) > 250.0
            || Abs(VSize(C.XAxis) - 1.0) > 0.03 || Abs(C.XAxis dot C.YAxis) > 0.03))
        {
            AltBone = class'KFVRHandPoseMath'.static.FallbackSourceBone(True, I);
            if (AltBone != '') C = GetBoneCoords(AltBone);
        }
        C.Origin = class'KFVRHandPoseMath'.static.ChangeBasis(C.Origin - P.Origin, P, Ident);
        C.XAxis = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(C.XAxis, P, Ident));
        C.YAxis = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(C.YAxis, P, Ident));
        C.ZAxis = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(C.ZAxis, P, Ident));
        GripPose[I] = C;
    }
    LeftPalmSpan = VSize(GripPose[7].Origin - GripPose[0].Origin);
    PalmLocal = vect(0, 0, 0);

    // Store magazine root & axes in Palm space for 1:1 held-mag positioning!
    GenMagInPalmOrigin = class'KFVRHandPoseMath'.static.ChangeBasis(ReloadMagazine.Origin - P.Origin, P, Ident);
    GenMagInPalmX = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(ReloadMagazine.XAxis, P, Ident));
    GenMagInPalmY = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(ReloadMagazine.YAxis, P, Ident));
    GenMagInPalmZ = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(ReloadMagazine.ZAxis, P, Ident));

    // Also store inverse (Palm in Rest-Magazine space) so pulling a seated magazine
    // latches the left hand IMMEDIATELY onto the magazine in the magwell!
    MagRestFrame.XAxis = Source.GenMagX;
    MagRestFrame.YAxis = Source.GenMagY;
    MagRestFrame.ZAxis = Source.GenMagZ;
    PalmInMagOrigin = class'KFVRHandPoseMath'.static.ChangeBasis(P.Origin - ReloadMagazine.Origin, ReloadMagazine, MagRestFrame);
    PalmInMagX = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(P.XAxis, ReloadMagazine, MagRestFrame));
    PalmInMagY = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(P.YAxis, ReloadMagazine, MagRestFrame));
    PalmInMagZ = Normal(class'KFVRHandPoseMath'.static.ChangeBasis(P.ZAxis, ReloadMagazine, MagRestFrame));

    bPalmSpaceGeneric = True;
    bLeftPalmPose = True;
    bLeftGripPose = True;
    bCalibrated = True;
    Log("KFVR_GENERIC_MAG_GRIP weapon=" $ W.Class $ " bone=" $ MagB $ " frame=" $ SampleFrame $ " dist=" $ SourcePalmDistance $ " magInPalm=" $ GenMagInPalmOrigin);
    return True;
}

// Compute the isolated-magazine actor rotation so its local magazine bone axes
// (MagX, MagY, MagZ) align 1:1 with the target world bone orientation MagBoneRot.
static function rotator ComputeActorRotForMagBone(rotator MagBoneRot, vector MagX, vector MagY, vector MagZ)
{
    local vector MX, MY, MZ, AX, AY, AZ;
    GetAxes(MagBoneRot, MX, MY, MZ);
    AX = Normal(MX * MagX.X + MY * MagY.X + MZ * MagZ.X);
    AY = Normal(MX * MagX.Y + MY * MagY.Y + MZ * MagZ.Y);
    AZ = Normal(AX cross AY);
    AY = Normal(AZ cross AX);
    return OrthoRotation(AX, AY, AZ);
}

// World position & orientation of the generic magazine bone when held at (HandPos, HandRot).
simulated function ComputeHeldGenMagWorld(vector HandPos, rotator HandRot, float Units, out vector OutMagPos, out rotator OutMagBoneRot)
{
    local float Scale;
    Scale = Units / FMax(1.0, ModelUnitsPerMetre);
    OutMagPos = HandPos + ((GenMagInPalmOrigin * Scale) >> HandRot);
    OutMagBoneRot = OrthoRotation(GenMagInPalmX >> HandRot, GenMagInPalmY >> HandRot, GenMagInPalmZ >> HandRot);
}

// World palm position & orientation when latching directly onto a seated magazine in the gun!
simulated function ComputeSeatedMagPalmWorld(vector MagRestWorld, rotator GunVisualRot, float Units, out vector OutPalmPos, out rotator OutPalmRot)
{
    local float Scale;
    Scale = Units / FMax(1.0, ModelUnitsPerMetre);
    OutPalmPos = MagRestWorld + ((PalmInMagOrigin * Scale) >> GunVisualRot);
    OutPalmRot = OrthoRotation(PalmInMagX >> GunVisualRot, PalmInMagY >> GunVisualRot, PalmInMagZ >> GunVisualRot);
}

simulated function PoseAt(vector GripPosition, rotator GripRotation, float Units)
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
