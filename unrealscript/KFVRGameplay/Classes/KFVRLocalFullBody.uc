// Dedicated local-only 1st-person Full-Body IK avatar (lives in KFVRGameplay.u, RemoteRole=ROLE_None):
// never fights KFHumanPawn's hunched combat anims or mutates pawn hitboxes/replication,
// proportionally scales the entire character so 3P hands match 1P hands-only size, stands
// cleanly upright, articulates all 15 fingers per hand, and anchors the single Wrist PDA!
class KFVRLocalFullBody extends Info;

var KFVRHoloFrame LocalBody;
var Mesh LocalBodyMesh;
var Pawn CalibratedPawn;
var bool bLocalFullBodyActive, bHeadHiddenLocal, bLocalBodyCalibrated, bLocalWristValid;
var float LocalBodyScale, LocalRawHandSpan, LocalRawUpperLen, LocalRawLowerLen;
var float LocalRawNeckX, LocalRawNeckZ;
var vector LocalWristCenter, LocalForeAxis;
var rotator LocalWristHandRot;
var float LocalWristUnits;
var int CurBodyYaw;
var name LocalAnimPlaying;
var vector LocLUppBindX, LocLUppBindY, LocLUppBindZ;
var vector LocLForeBindX, LocLForeBindY, LocLForeBindZ;
var vector LocLPalmBindX, LocLPalmBindY, LocLPalmBindZ;
var vector LocRUppBindX, LocRUppBindY, LocRUppBindZ;
var vector LocRForeBindX, LocRForeBindY, LocRForeBindZ;
var vector LocRPalmBindX, LocRPalmBindY, LocRPalmBindZ;
var vector LocLeftElbowWorld, LocLeftWristWorld, LocRightElbowWorld, LocRightWristWorld;

simulated function RestoreLocalFullBody(Pawn P)
{
    if (LocalBody != None && !LocalBody.bDeleteMe)
        LocalBody.bHidden = True;
    if (P != None && !P.bDeleteMe)
    {
        if (bHeadHiddenLocal)
        {
            P.SetBoneScale(0, 1.0, 'CHR_Head');
            P.SetBoneScale(1, 1.0, 'CHR_Neck');
            P.SetBoneScale(2, 1.0, 'CHR_LArmPalm');
            P.SetBoneScale(3, 1.0, 'CHR_RArmPalm');
        }
        if (bLocalFullBodyActive)
        {
            P.bOwnerNoSee = True;
            if (xPawn(P) != None && xPawn(P).WeaponAttachment != None)
                xPawn(P).WeaponAttachment.bOwnerNoSee = False;
        }
    }
    bHeadHiddenLocal = False;
    bLocalFullBodyActive = False;
    bLocalWristValid = False;
}

simulated function bool EnsureLocalBodyCalibrated(Pawn P)
{
    local coords CU, CF, CP, CM, CI, CL, CN;
    local vector FX, FY, FZ, BendHint, AnatFwd, AnatThumb, AnatSide;
    local int I;
    if (P == None || P.Mesh == None) return False;
    if (LocalBody == None || LocalBody.bDeleteMe)
    {
        LocalBody = Spawn(class'KFVRHoloFrame', P);
        if (LocalBody == None) LocalBody = Spawn(class'KFVRHoloFrame', self);
        if (LocalBody == None) return False;
        LocalBody.bOnlyOwnerSee = False;
        LocalBody.bUnlit = False;
        LocalBody.AmbientGlow = 26;
        LocalBody.bHidden = True;
        LocalBodyMesh = None;
        bLocalBodyCalibrated = False;
        LocalAnimPlaying = '';
    }
    if (LocalBody.Owner != P)
        LocalBody.SetOwner(P);

    if (LocalBodyMesh != P.Mesh || !bLocalBodyCalibrated)
    {
        LocalBody.SetDrawType(DT_Mesh);
        LocalBody.LinkMesh(P.Mesh);
        LocalBodyMesh = P.Mesh;
        CalibratedPawn = P;
        LocalBody.SetDrawScale(1.0);
        LocalBody.SetDrawScale3D(vect(1, 1, 1));
        LocalBody.PrePivot = P.PrePivot;
        LocalBody.SetLocation(vect(0, 0, 0));
        LocalBody.SetRotation(rot(0, 0, 0));
        if (LocalBody.HasAnim('Idle_Rest')) { LocalBody.PlayAnim('Idle_Rest', 0.0, 0.0); LocalAnimPlaying = 'Idle_Rest'; }
        else if (LocalBody.HasAnim('Idle_Knife')) { LocalBody.PlayAnim('Idle_Knife', 0.0, 0.0); LocalAnimPlaying = 'Idle_Knife'; }
        LocalBody.SetAnimFrame(0.0);
        LocalBody.StopAnimating();
        LocalBody.SetBoneDirection('CHR_LArmUpper', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_LArmForeArm', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_LArmPalm', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmUpper', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmForeArm', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmPalm', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_Spine1', class'KFVRBodyReplica'.static.UprightSpineRotation(0), , 1.0, 1);
        LocalBody.SetBoneDirection('CHR_Spine2', class'KFVRBodyReplica'.static.UprightSpineRotation(0), , 1.0, 1);
        LocalBody.SetBoneDirection('CHR_Spine3', class'KFVRBodyReplica'.static.UprightSpineRotation(0), , 1.0, 1);
        LocalBody.SetBoneDirection('CHR_Ribcage', class'KFVRBodyReplica'.static.UprightSpineRotation(0), , 1.0, 1);
        LocalBody.SetBoneScale(0, 1.0, 'CHR_Head');
        LocalBody.SetBoneScale(1, 1.0, 'CHR_Neck');
        LocalBody.BoneRefresh();

        CU = LocalBody.GetBoneCoords('CHR_LArmUpper');
        CF = LocalBody.GetBoneCoords('CHR_LArmForeArm');
        CP = LocalBody.GetBoneCoords('CHR_LArmPalm');
        CM = LocalBody.GetBoneCoords('CHR_LArmDigit31');
        CI = LocalBody.GetBoneCoords('CHR_LArmDigit21');
        CL = LocalBody.GetBoneCoords('CHR_LArmDigit51');
        CN = LocalBody.GetBoneCoords('CHR_Neck');

        LocalRawUpperLen = VSize(CF.Origin - CU.Origin);
        LocalRawLowerLen = VSize(CP.Origin - CF.Origin);
        LocalRawHandSpan = VSize(CM.Origin - CP.Origin);
        LocalRawNeckX = CN.Origin.X;
        LocalRawNeckZ = CN.Origin.Z;

        BendHint = Normal(CU.Origin + CP.Origin - CF.Origin * 2.0);
        if (VSize(BendHint) < 0.05) BendHint = vect(1, 0, 0);
        class'KFVRBodyIKMath'.static.MakeFrame(CF.Origin - CU.Origin, BendHint, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CU, FX, FY, FZ, LocLUppBindX, LocLUppBindY, LocLUppBindZ);

        AnatThumb = Normal(CI.Origin - CL.Origin);
        if (VSize(AnatThumb) < 0.05) AnatThumb = BendHint;
        class'KFVRBodyIKMath'.static.MakeFrame(CP.Origin - CF.Origin, AnatThumb, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CF, FX, FY, FZ, LocLForeBindX, LocLForeBindY, LocLForeBindZ);

        AnatFwd = Normal(CM.Origin - CP.Origin);
        if (VSize(AnatFwd) < 0.05) AnatFwd = Normal(CP.Origin - CF.Origin);
        AnatThumb = Normal(AnatThumb - AnatFwd * (AnatThumb dot AnatFwd));
        if (VSize(AnatThumb) < 0.05) AnatThumb = vect(0, 0, 1);
        AnatSide = Normal(AnatThumb cross AnatFwd);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CP, AnatFwd, AnatSide, AnatThumb, LocLPalmBindX, LocLPalmBindY, LocLPalmBindZ);

        CU = LocalBody.GetBoneCoords('CHR_RArmUpper');
        CF = LocalBody.GetBoneCoords('CHR_RArmForeArm');
        CP = LocalBody.GetBoneCoords('CHR_RArmPalm');
        CM = LocalBody.GetBoneCoords('CHR_RArmDigit31');
        CI = LocalBody.GetBoneCoords('CHR_RArmDigit21');
        CL = LocalBody.GetBoneCoords('CHR_RArmDigit51');

        BendHint = Normal(CU.Origin + CP.Origin - CF.Origin * 2.0);
        if (VSize(BendHint) < 0.05) BendHint = vect(1, 0, 0);
        class'KFVRBodyIKMath'.static.MakeFrame(CF.Origin - CU.Origin, BendHint, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CU, FX, FY, FZ, LocRUppBindX, LocRUppBindY, LocRUppBindZ);

        AnatThumb = Normal(CI.Origin - CL.Origin);
        if (VSize(AnatThumb) < 0.05) AnatThumb = BendHint;
        class'KFVRBodyIKMath'.static.MakeFrame(CP.Origin - CF.Origin, AnatThumb, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CF, FX, FY, FZ, LocRForeBindX, LocRForeBindY, LocRForeBindZ);

        AnatFwd = Normal(CM.Origin - CP.Origin);
        if (VSize(AnatFwd) < 0.05) AnatFwd = Normal(CP.Origin - CF.Origin);
        AnatThumb = Normal(AnatThumb - AnatFwd * (AnatThumb dot AnatFwd));
        if (VSize(AnatThumb) < 0.05) AnatThumb = vect(0, 0, 1);
        AnatSide = Normal(AnatThumb cross AnatFwd);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CP, AnatFwd, AnatSide, AnatThumb, LocRPalmBindX, LocRPalmBindY, LocRPalmBindZ);

        if (LocalRawUpperLen < 4.0 || LocalRawUpperLen > 60.0) LocalRawUpperLen = 20.64;
        if (LocalRawLowerLen < 4.0 || LocalRawLowerLen > 60.0) LocalRawLowerLen = 15.09;
        if (LocalRawHandSpan < 2.0 || LocalRawHandSpan > 16.0) LocalRawHandSpan = 6.105;
        bLocalBodyCalibrated = True;
    }

    if (LocalBody.Skins.Length != P.Skins.Length)
        LocalBody.Skins.Length = P.Skins.Length;
    for (I = 0; I < P.Skins.Length; I++)
        LocalBody.Skins[I] = P.Skins[I];
    return True;
}

simulated function PoseLocalBodyFingers(bool bLeft, rotator VRHandRot, float Thumb, float Index, float Grip, int Role, bool bCradle, bool bAction)
{
    local vector HX, HY, HZ, DX, DY, DZ;
    local rotator DigitRot;
    local int Finger, Joint;
    local float Curl, Angle, InSign;
    local name BoneN;
    if (LocalBody == None) return;

    GetAxes(VRHandRot, HX, HY, HZ);
    InSign = 1.0;
    if (!bLeft) InSign = -1.0;

    for (Finger = 0; Finger < 5; Finger++)
    {
        if (Finger == 0) Curl = Thumb;
        else if (Finger == 1) Curl = Index;
        else Curl = Grip;

        if (Role == 0 && !bAction)
            Curl = class'KFVRBodyIKMath'.static.RelaxedEmptyFingerCurl(Finger, Curl);
        else
        {
            if (Role > 0 && Finger >= 2) Curl = FMax(Curl, 0.80);
            if (Role == 2 && Finger == 1) Curl = FMax(Curl, 0.80);
            if (Role == 3 && Finger == 1) Curl = FMax(Curl, 0.55);
            if (bAction && bCradle)
            {
                if (Finger == 0) Curl = 0.22;
                else if (Finger == 1) Curl = 0.72;
                else Curl = 0.78;
            }
            else if (bAction)
            {
                if (Finger >= 1) Curl = FMax(Curl, 0.88);
            }
        }

        for (Joint = 0; Joint < 3; Joint++)
        {
            if (bLeft)
            {
                if (Finger == 0) { if (Joint == 0) BoneN = 'CHR_LArmDigit11'; else if (Joint == 1) BoneN = 'CHR_LArmDigit12'; else BoneN = 'CHR_LArmDigit13'; }
                else if (Finger == 1) { if (Joint == 0) BoneN = 'CHR_LArmDigit21'; else if (Joint == 1) BoneN = 'CHR_LArmDigit22'; else BoneN = 'CHR_LArmDigit23'; }
                else if (Finger == 2) { if (Joint == 0) BoneN = 'CHR_LArmDigit31'; else if (Joint == 1) BoneN = 'CHR_LArmDigit32'; else BoneN = 'CHR_LArmDigit33'; }
                else if (Finger == 3) { if (Joint == 0) BoneN = 'CHR_LArmDigit41'; else if (Joint == 1) BoneN = 'CHR_LArmDigit42'; else BoneN = 'CHR_LArmDigit43'; }
                else { if (Joint == 0) BoneN = 'CHR_LArmDigit51'; else if (Joint == 1) BoneN = 'CHR_LArmDigit52'; else BoneN = 'CHR_LArmDigit53'; }
            }
            else
            {
                if (Finger == 0) { if (Joint == 0) BoneN = 'CHR_RArmDigit11'; else if (Joint == 1) BoneN = 'CHR_RArmDigit12'; else BoneN = 'CHR_RArmDigit13'; }
                else if (Finger == 1) { if (Joint == 0) BoneN = 'CHR_RArmDigit21'; else if (Joint == 1) BoneN = 'CHR_RArmDigit22'; else BoneN = 'CHR_RArmDigit23'; }
                else if (Finger == 2) { if (Joint == 0) BoneN = 'CHR_RArmDigit31'; else if (Joint == 1) BoneN = 'CHR_RArmDigit32'; else BoneN = 'CHR_RArmDigit33'; }
                else if (Finger == 3) { if (Joint == 0) BoneN = 'CHR_RArmDigit41'; else if (Joint == 1) BoneN = 'CHR_RArmDigit42'; else BoneN = 'CHR_RArmDigit43'; }
                else { if (Joint == 0) BoneN = 'CHR_RArmDigit51'; else if (Joint == 1) BoneN = 'CHR_RArmDigit52'; else BoneN = 'CHR_RArmDigit53'; }
            }

            if (Finger == 0)
            {
                if (bAction && bCradle)
                    DX = Normal(HX * (0.78 - float(Joint) * 0.05) + HY * (InSign * (0.14 + float(Joint) * 0.06)) + HZ * (0.58 - float(Joint) * 0.12));
                else if (Role > 0)
                    DX = Normal(HX * (0.62 - float(Joint) * 0.08) + HY * (InSign * (0.56 + float(Joint) * 0.10)) + HZ * (0.38 - float(Joint) * 0.22));
                else
                    DX = Normal(HX * (0.68 - float(Joint) * 0.06) + HY * (InSign * (0.24 + 0.42 * Curl)) + HZ * (0.52 - float(Joint) * 0.14 - 0.22 * Curl));
                DY = Normal(HY - DX * (HY dot DX));
                DZ = Normal(DX cross DY);
            }
            else
            {
                if (Role == 1 && Finger == 1)
                {
                    if (Joint == 0) Angle = 0.24 + 0.65 * Curl;
                    else if (Joint == 1) Angle = 0.56 + 1.15 * Curl;
                    else Angle = 0.84 + 1.35 * Curl;
                }
                else
                {
                    if (Joint == 0) Angle = 1.15 * Curl;
                    else if (Joint == 1) Angle = 2.45 * Curl;
                    else Angle = 3.25 * Curl;
                }
                DX = HX * Cos(Angle) + HY * (InSign * Sin(Angle));
                DY = HY * Cos(Angle) - HX * (InSign * Sin(Angle));
                DZ = HZ;
            }
            if (bLeft) DigitRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(DX, DY, DZ, LocLPalmBindX, LocLPalmBindY, LocLPalmBindZ);
            else DigitRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(DX, DY, DZ, LocRPalmBindX, LocRPalmBindY, LocRPalmBindZ);
            LocalBody.SetBoneDirection(BoneN, DigitRot, , 1.0, 1);
        }
    }
}

simulated function ApplyLocalArmIK(bool bLeft, vector HandTarget, rotator HandRot, float Units,
    float Thumb, float Index, float Grip, int Role, bool bCradle, bool bAction)
{
    local name UpperBone, ForeBone, PalmBone;
    local float UpperLen, LowerLen;
    local coords CShoulder;
    local vector Shoulder, ClampedHand, Elbow, Pole, BendHint, ForeHint;
    local vector FX, FY, FZ, HX, HY, HZ;
    local rotator UpperRot, ForeRot, PalmRot;

    if (LocalBody == None) return;
    if (bLeft)
    {
        UpperBone = 'CHR_LArmUpper'; ForeBone = 'CHR_LArmForeArm'; PalmBone = 'CHR_LArmPalm';
    }
    else
    {
        UpperBone = 'CHR_RArmUpper'; ForeBone = 'CHR_RArmForeArm'; PalmBone = 'CHR_RArmPalm';
    }

    UpperLen = LocalRawUpperLen * LocalBodyScale;
    LowerLen = LocalRawLowerLen * LocalBodyScale;

    CShoulder = LocalBody.GetBoneCoords(UpperBone);
    Shoulder = CShoulder.Origin;

    Pole = class'KFVRBodyIKMath'.static.ArmPoleHint(CurBodyYaw, bLeft, Shoulder, HandTarget);
    if (!class'KFVRBodyIKMath'.static.SolveArm(Shoulder, HandTarget, Pole, UpperLen, LowerLen, ClampedHand, Elbow))
        return;

    if (bLeft) { LocLeftElbowWorld = Elbow; LocLeftWristWorld = ClampedHand; }
    else { LocRightElbowWorld = Elbow; LocRightWristWorld = ClampedHand; }

    BendHint = Normal(Shoulder + ClampedHand - Elbow * 2.0);
    if (VSize(BendHint) < 0.05) BendHint = vect(0, 0, 1);

    class'KFVRBodyIKMath'.static.MakeFrame(Elbow - Shoulder, BendHint, FX, FY, FZ);
    if (bLeft) UpperRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LocLUppBindX, LocLUppBindY, LocLUppBindZ);
    else UpperRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LocRUppBindX, LocRUppBindY, LocRUppBindZ);

    GetAxes(HandRot, HX, HY, HZ);
    ForeHint = Normal(HZ * 0.72 + BendHint * 0.28);
    if (VSize(ForeHint) < 0.05) ForeHint = HZ;
    class'KFVRBodyIKMath'.static.MakeFrame(ClampedHand - Elbow, ForeHint, FX, FY, FZ);
    if (bLeft) ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LocLForeBindX, LocLForeBindY, LocLForeBindZ);
    else ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LocRForeBindX, LocRForeBindY, LocRForeBindZ);

    if (bLeft) PalmRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, LocLPalmBindX, LocLPalmBindY, LocLPalmBindZ);
    else PalmRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, LocRPalmBindX, LocRPalmBindY, LocRPalmBindZ);

    LocalBody.SetBoneDirection(UpperBone, UpperRot, , 1.0, 1);
    LocalBody.SetBoneDirection(ForeBone, ForeRot, , 1.0, 1);
    LocalBody.SetBoneDirection(PalmBone, PalmRot, , 1.0, 1);

    PoseLocalBodyFingers(bLeft, HandRot, Thumb, Index, Grip, Role, bCradle, bAction);
}

simulated function ApplyLocalFullBodyPose(bool bEnable, byte Flags, int BodyYaw,
    vector LeftWorld, rotator LeftRot, vector RightWorld, rotator RightRot, optional KFVRWeaponRig RigRef)
{
    local PlayerController LocalPC;
    local Pawn P;
    local vector HeadPos, BFwd, BRight, BUp, DesiredNeck, BodyPos, VelXY;
    local rotator BodyYawRot, UprightRot;
    local float Units, TargetPalmSpan, SpeedXY;
    local name WantAnim;
    local float LT, LI, LG, RT, RI, RG;
    local int LRole, RRole;
    local bool bLCradle, bLAct, bRCradle, bRAct, bOffLeft;

    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None) return;
    P = LocalPC.Pawn;
    if (P == None || P.bDeleteMe || P.Health <= 0 || P.Mesh == None || !bEnable || LocalPC.bBehindView || (Flags & 3) == 0)
    {
        if (bLocalFullBodyActive || bHeadHiddenLocal || (LocalBody != None && !LocalBody.bHidden))
        {
            RestoreLocalFullBody(P);
            if (CalibratedPawn != None && CalibratedPawn != P) RestoreLocalFullBody(CalibratedPawn);
        }
        return;
    }

    if (!EnsureLocalBodyCalibrated(P)) return;

    P.bOwnerNoSee = True;
    bHeadHiddenLocal = False;

    Units = 50.0;
    HeadPos = P.Location + vect(0, 0, 1) * P.BaseEyeHeight;
    TargetPalmSpan = 4.28;
    bOffLeft = True;
    if (RigRef != None)
    {
        if (RigRef.Tracking.UnitsPerMetre >= 1.0) Units = RigRef.Tracking.UnitsPerMetre;
        HeadPos = RigRef.Tracking.HeadPosition;
        bOffLeft = !RigRef.bCfgLeftHanded;
        if (RigRef.LeftHand != None && RigRef.LeftHand.bNativeHandMesh && RigRef.LeftHand.NativePalmSpan > 0.5 && RigRef.LeftHand.ModelUnitsPerMetre > 1.0)
            TargetPalmSpan = RigRef.LeftHand.NativePalmSpan * (Units / RigRef.LeftHand.ModelUnitsPerMetre) * 1.12;
        else
            TargetPalmSpan = 0.086 * Units;

        if (RigRef.LeftHand != None)
        {
            LT = RigRef.LeftHand.ThumbCurl; LI = RigRef.LeftHand.IndexCurl; LG = RigRef.LeftHand.GripCurl;
            LRole = RigRef.LeftHand.GripRole; bLCradle = RigRef.LeftHand.bBarrelCradlePose; bLAct = RigRef.LeftHand.bActionAttached;
        }
        if (RigRef.RightHand != None)
        {
            RT = RigRef.RightHand.ThumbCurl; RI = RigRef.RightHand.IndexCurl; RG = RigRef.RightHand.GripCurl;
            RRole = RigRef.RightHand.GripRole; bRCradle = RigRef.RightHand.bBarrelCradlePose; bRAct = RigRef.RightHand.bActionAttached;
        }
    }

    LocalBodyScale = class'KFVRBodyReplica'.static.ComputeHandMatchedScale(TargetPalmSpan, LocalRawHandSpan);
    CurBodyYaw = BodyYaw;
    BodyYawRot.Yaw = BodyYaw; BodyYawRot.Pitch = 0; BodyYawRot.Roll = 0;
    GetAxes(BodyYawRot, BFwd, BRight, BUp);

    VelXY = P.Velocity; VelXY.Z = 0.0;
    SpeedXY = VSize(VelXY);
    if (SpeedXY > 30.0 && LocalBody.HasAnim('WalkF_Knife')) WantAnim = 'WalkF_Knife';
    else if (LocalBody.HasAnim('Idle_Rest')) WantAnim = 'Idle_Rest';
    else WantAnim = 'Idle_Knife';
    if (LocalAnimPlaying != WantAnim && LocalBody.HasAnim(WantAnim))
    {
        LocalAnimPlaying = WantAnim;
        if (SpeedXY > 30.0) LocalBody.LoopAnim(WantAnim, FClamp(SpeedXY / 145.0, 0.55, 1.45), 0.12);
        else LocalBody.LoopAnim(WantAnim, 0.35, 0.15);
    }

    DesiredNeck = HeadPos - BFwd * (0.068 * Units) - vect(0, 0, 1) * (0.135 * Units);
    BodyPos = DesiredNeck - vect(0, 0, 1) * (LocalRawNeckZ * LocalBodyScale) - BFwd * (LocalRawNeckX * LocalBodyScale);

    LocalBody.PrePivot = P.PrePivot;
    LocalBody.SetDrawScale(LocalBodyScale);
    LocalBody.SetDrawScale3D(vect(1, 1, 1));
    LocalBody.SetLocation(BodyPos);
    LocalBody.SetRotation(BodyYawRot);

    UprightRot = class'KFVRBodyReplica'.static.UprightSpineRotation(BodyYaw);
    LocalBody.SetBoneDirection('CHR_Spine1', UprightRot, , 1.0, 1);
    LocalBody.SetBoneDirection('CHR_Spine2', UprightRot, , 1.0, 1);
    LocalBody.SetBoneDirection('CHR_Spine3', UprightRot, , 1.0, 1);
    LocalBody.SetBoneDirection('CHR_Ribcage', UprightRot, , 1.0, 1);
    LocalBody.SetBoneDirection('CHR_LArmCollar', rot(0, 0, 0), , 0.0, 1);
    LocalBody.SetBoneDirection('CHR_RArmCollar', rot(0, 0, 0), , 0.0, 1);
    LocalBody.SetBoneScale(0, 0.001, 'CHR_Head');
    LocalBody.SetBoneScale(1, 0.001, 'CHR_Neck');
    LocalBody.SetBoneScale(2, 1.0, 'CHR_LArmPalm');
    LocalBody.SetBoneScale(3, 1.0, 'CHR_RArmPalm');
    LocalBody.BoneRefresh();

    if ((Flags & 1) != 0)
        ApplyLocalArmIK(True, LeftWorld, LeftRot, Units, LT, LI, LG, LRole, bLCradle, bLAct);
    else
    {
        LocalBody.SetBoneDirection('CHR_LArmUpper', rot(0, 0, 0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_LArmForeArm', rot(0, 0, 0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_LArmPalm', rot(0, 0, 0), , 0.0, 1);
    }

    if ((Flags & 2) != 0)
        ApplyLocalArmIK(False, RightWorld, RightRot, Units, RT, RI, RG, RRole, bRCradle, bRAct);
    else
    {
        LocalBody.SetBoneDirection('CHR_RArmUpper', rot(0, 0, 0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmForeArm', rot(0, 0, 0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmPalm', rot(0, 0, 0), , 0.0, 1);
    }

    LocalBody.BoneRefresh();
    LocalBody.bHidden = False;
    bLocalFullBodyActive = True;

    if (bOffLeft && (Flags & 1) != 0)
    {
        LocalForeAxis = Normal(LocLeftWristWorld - LocLeftElbowWorld);
        LocalWristHandRot = LeftRot;
        if (VSize(LocalForeAxis) > 0.1)
            LocalWristCenter = LocLeftWristWorld - LocalForeAxis * (0.044 * Units);
    }
    else if (!bOffLeft && (Flags & 2) != 0)
    {
        LocalForeAxis = Normal(LocRightWristWorld - LocRightElbowWorld);
        LocalWristHandRot = RightRot;
        if (VSize(LocalForeAxis) > 0.1)
            LocalWristCenter = LocRightWristWorld - LocalForeAxis * (0.044 * Units);
    }
    else
    {
        LocalForeAxis = vect(0, 0, 0);
    }
    if (VSize(LocalForeAxis) > 0.1)
    {
        LocalWristUnits = Units * FClamp(LocalBodyScale / 0.72, 0.88, 1.12);
        bLocalWristValid = True;
    }
    else
    {
        bLocalWristValid = False;
    }
}

simulated function Destroyed()
{
    if (LocalBody != None) { LocalBody.Destroy(); LocalBody = None; }
    LocalBodyMesh = None;
    if (CalibratedPawn != None) RestoreLocalFullBody(CalibratedPawn);
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
    bHidden=True
}
