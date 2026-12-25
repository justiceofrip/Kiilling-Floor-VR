// Replicated per-player VR body IK presenter for multiplayer.
// Both VR and unmodified flat-screen clients receive this actor automatically
// via bAddToServerPackages=True and see VR players' head turns and waving arms.
class KFVRBodyReplica extends ReplicationInfo;

const POSE_LEFT_VALID  = 1;
const POSE_RIGHT_VALID = 2;
const POSE_HEAD_VALID  = 4;
const MAX_LOCAL_OFFSET = 125.0; // +/- 2.5m clamp around Pawn.Location (50 UU/m)
const STALE_TIMEOUT_S  = 0.35;
const KFVR_NET_VERSION = "v0.2.23-preview";

var Pawn BoundPawn;
var string ServerModVersion;
var bool bVersionChecked;
var int PoseSeq;
var byte PoseFlags;
var int NetBodyYaw;
var vector NetHeadLocal, NetLeftLocal, NetRightLocal;
var rotator NetHeadRot, NetLeftRot, NetRightRot;

// Client-side interpolation & presentation state
var int LastSeenSeq;
var float StaleAge;
var bool bHasInterp, bIKApplied;
var int CurBodyYaw;
var vector CurHeadLocal, CurLeftLocal, CurRightLocal;
var rotator CurHeadRot, CurLeftRot, CurRightRot;

// Owner-side upload throttling & local Full-Body IK option
var float SendAccum;
var bool bLocalWasActive, bLocalFullBodyActive, bHeadHiddenLocal;
var KFVRWeaponRig LocalRig;

// Per-mesh runtime bone calibration (auto-measured from BoundPawn's stock skeleton)
var Mesh CalibratedMesh;
var Pawn CalibratedPawn;
var bool bCalibrated;
var float LeftUpperLen, LeftLowerLen, RightUpperLen, RightLowerLen;
var vector HeadBindX, HeadBindY, HeadBindZ;
var vector NeckBindX, NeckBindY, NeckBindZ;
var vector LUppBindX, LUppBindY, LUppBindZ;
var vector LForeBindX, LForeBindY, LForeBindZ;
var vector LPalmBindX, LPalmBindY, LPalmBindZ;
var vector RUppBindX, RUppBindY, RUppBindZ;
var vector RForeBindX, RForeBindY, RForeBindZ;
var vector RPalmBindX, RPalmBindY, RPalmBindZ;

replication
{
    reliable if (bNetDirty && Role == ROLE_Authority)
        BoundPawn, ServerModVersion, PoseSeq, PoseFlags, NetBodyYaw,
        NetHeadLocal, NetHeadRot, NetLeftLocal, NetLeftRot, NetRightLocal, NetRightRot;

    unreliable if (Role < ROLE_Authority)
        ServerSendVRPose;

    reliable if (Role < ROLE_Authority)
        ServerClearVRPose;
}

static function string GetModVersion()
{
    return KFVR_NET_VERSION;
}

simulated function PostBeginPlay()
{
    Super.PostBeginPlay();
    if (Role == ROLE_Authority)
        ServerModVersion = KFVR_NET_VERSION;
}

function ServerSendVRPose(byte Flags, int BodyYaw, vector HeadLocal, rotator HeadRot, vector LeftLocal, rotator LeftRot, vector RightLocal, rotator RightRot)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0)
    {
        ServerClearVRPose();
        return;
    }
    BoundPawn = PC.Pawn;
    PoseFlags = Flags & 7;
    NetBodyYaw = BodyYaw & 65535;
    NetHeadLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(HeadLocal, MAX_LOCAL_OFFSET);
    NetHeadRot = HeadRot;
    NetLeftLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(LeftLocal, MAX_LOCAL_OFFSET);
    NetLeftRot = LeftRot;
    NetRightLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(RightLocal, MAX_LOCAL_OFFSET);
    NetRightRot = RightRot;
    PoseSeq++;
    NetUpdateTime = Level.TimeSeconds - 1.0;
}

function ServerClearVRPose()
{
    if (PoseFlags == 0) return;
    PoseFlags = 0;
    PoseSeq++;
    NetUpdateTime = Level.TimeSeconds - 1.0;
}

// Called by local KFVRWeaponRig on the owning VR client (throttled to 20 Hz).
simulated function SubmitLocalPose(float Delta, byte Flags, vector PawnRoot, int BodyYaw,
    vector HeadWorld, rotator HeadRot, vector LeftWorld, rotator LeftRot, vector RightWorld, rotator RightRot)
{
    local float RealDelta;
    local vector HLoc, LLoc, RLoc;
    if ((Flags & 7) == 0) { ClearLocalPose(); return; }
    RealDelta = Delta / FMax(Level.TimeDilation, 0.05);
    SendAccum += RealDelta;
    if (bLocalWasActive && SendAccum < 0.05) return; // 20 Hz cap
    SendAccum = 0.0;
    bLocalWasActive = True;

    HLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(HeadWorld, PawnRoot, BodyYaw);
    LLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(LeftWorld, PawnRoot, BodyYaw);
    RLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(RightWorld, PawnRoot, BodyYaw);
    ServerSendVRPose(Flags, BodyYaw, HLoc, HeadRot, LLoc, LeftRot, RLoc, RightRot);
}

simulated function ClearLocalPose()
{
    if (!bLocalWasActive) return;
    bLocalWasActive = False;
    SendAccum = 0.0;
    ServerClearVRPose();
}

simulated function RestoreLocalFullBody(Pawn P)
{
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
}

// Local first-person Full-Body IK (0ms latency): renders the player's own KF1
// character torso, legs, and 2-bone IK arms while hiding only CHR_Head/CHR_Neck
// and the flat 3rd-person WeaponAttachment so nothing clips into the VR camera.
simulated function ApplyLocalFullBodyPose(bool bEnable, byte Flags, int BodyYaw,
    vector LeftWorld, rotator LeftRot, vector RightWorld, rotator RightRot)
{
    local PlayerController LocalPC;
    local Pawn P;

    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None) return;
    P = LocalPC.Pawn;
    if (P == None || P.bDeleteMe || P.Health <= 0 || P.Mesh == None || !bEnable || LocalPC.bBehindView || (Flags & 3) == 0)
    {
        if (bLocalFullBodyActive || bHeadHiddenLocal)
        {
            RestoreLocalFullBody(P);
            if (CalibratedPawn != None && CalibratedPawn != P) RestoreLocalFullBody(CalibratedPawn);
            if (P != None && !LocalPC.bBehindView) ClearIK(P);
        }
        return;
    }

    if (!CalibratePawn(P)) return;

    P.bOwnerNoSee = False;
    if (xPawn(P) != None && xPawn(P).WeaponAttachment != None)
        xPawn(P).WeaponAttachment.bOwnerNoSee = True;

    // Shrink local head/neck (prevents helmet clipping HMD) and 3rd-person palms (so crisp
    // finger-tracked 1st-person VR hands grip weapons & touch the Wrist PDA with zero obstruction).
    P.SetBoneScale(0, 0.001, 'CHR_Head');
    P.SetBoneScale(1, 0.001, 'CHR_Neck');
    P.SetBoneScale(2, 0.001, 'CHR_LArmPalm');
    P.SetBoneScale(3, 0.001, 'CHR_RArmPalm');
    bHeadHiddenLocal = True;
    bLocalFullBodyActive = True;

    CurBodyYaw = BodyYaw;
    if ((Flags & POSE_LEFT_VALID) != 0)
        ApplyArmIK(P, True, LeftWorld, LeftRot);
    else
    {
        P.SetBoneDirection('CHR_LArmUpper', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LArmForeArm', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LArmPalm', rot(0,0,0), , 0.0, 1);
    }

    if ((Flags & POSE_RIGHT_VALID) != 0)
        ApplyArmIK(P, False, RightWorld, RightRot);
    else
    {
        P.SetBoneDirection('CHR_RArmUpper', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RArmForeArm', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RArmPalm', rot(0,0,0), , 0.0, 1);
    }
    bIKApplied = True;
}

simulated function ClearIK(Pawn P)
{
    RestoreLocalFullBody(P);
    if (P != None && !P.bDeleteMe)
    {
        P.SetBoneDirection('CHR_Head', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_Neck', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LArmUpper', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LArmForeArm', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LArmPalm', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RArmUpper', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RArmForeArm', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RArmPalm', rot(0,0,0), , 0.0, 1);
    }
    bIKApplied = False;
}

simulated function bool CalibratePawn(Pawn P)
{
    local coords CH, CN, CLU, CLF, CLP, CRU, CRF, CRP;
    local vector PX, PY, PZ, FX, FY, FZ, Dir;
    local rotator PawnYaw;

    if (P == None || P.Mesh == None || P.Health <= 0) return False;
    if (bCalibrated && CalibratedMesh == P.Mesh && CalibratedPawn == P) return True;

    // Clear any prior overrides before sampling the pure stock skeleton pose.
    ClearIK(P);
    P.BoneRefresh();

    CH = P.GetBoneCoords('CHR_Head');
    CN = P.GetBoneCoords('CHR_Neck');
    CLU = P.GetBoneCoords('CHR_LArmUpper');
    CLF = P.GetBoneCoords('CHR_LArmForeArm');
    CLP = P.GetBoneCoords('CHR_LArmPalm');
    CRU = P.GetBoneCoords('CHR_RArmUpper');
    CRF = P.GetBoneCoords('CHR_RArmForeArm');
    CRP = P.GetBoneCoords('CHR_RArmPalm');

    LeftUpperLen = VSize(CLF.Origin - CLU.Origin);
    LeftLowerLen = VSize(CLP.Origin - CLF.Origin);
    RightUpperLen = VSize(CRF.Origin - CRU.Origin);
    RightLowerLen = VSize(CRP.Origin - CRF.Origin);

    if (LeftUpperLen < 4.0 || LeftLowerLen < 4.0 || RightUpperLen < 4.0 || RightLowerLen < 4.0)
        return False;
    if (LeftUpperLen > 60.0 || LeftLowerLen > 60.0 || RightUpperLen > 60.0 || RightLowerLen > 60.0)
        return False;

    PawnYaw.Yaw = P.Rotation.Yaw;
    GetAxes(PawnYaw, PX, PY, PZ);

    class'KFVRBodyIKMath'.static.CaptureBindBasis(CH, PX, PY, PZ, HeadBindX, HeadBindY, HeadBindZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CN, PX, PY, PZ, NeckBindX, NeckBindY, NeckBindZ);

    // Left arm rest bases
    Dir = Normal(CLF.Origin - CLU.Origin);
    class'KFVRBodyIKMath'.static.MakeFrame(Dir, PZ, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLU, FX, FY, FZ, LUppBindX, LUppBindY, LUppBindZ);

    Dir = Normal(CLP.Origin - CLF.Origin);
    class'KFVRBodyIKMath'.static.MakeFrame(Dir, PZ, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLF, FX, FY, FZ, LForeBindX, LForeBindY, LForeBindZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLP, FX, FY, FZ, LPalmBindX, LPalmBindY, LPalmBindZ);

    // Right arm rest bases
    Dir = Normal(CRF.Origin - CRU.Origin);
    class'KFVRBodyIKMath'.static.MakeFrame(Dir, PZ, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRU, FX, FY, FZ, RUppBindX, RUppBindY, RUppBindZ);

    Dir = Normal(CRP.Origin - CRF.Origin);
    class'KFVRBodyIKMath'.static.MakeFrame(Dir, PZ, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRF, FX, FY, FZ, RForeBindX, RForeBindY, RForeBindZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRP, FX, FY, FZ, RPalmBindX, RPalmBindY, RPalmBindZ);

    CalibratedMesh = P.Mesh;
    CalibratedPawn = P;
    bCalibrated = True;
    return True;
}

simulated function ApplyArmIK(Pawn P, bool bLeft, vector HandTarget, rotator HandRot)
{
    local name UpperBone, ForeBone, PalmBone;
    local float UpperLen, LowerLen;
    local coords CShoulder;
    local vector Shoulder, ClampedHand, Elbow, Pole, BendHint;
    local vector FX, FY, FZ, HX, HY, HZ;
    local rotator UpperRot, ForeRot, PalmRot;

    if (bLeft)
    {
        UpperBone = 'CHR_LArmUpper'; ForeBone = 'CHR_LArmForeArm'; PalmBone = 'CHR_LArmPalm';
        UpperLen = LeftUpperLen; LowerLen = LeftLowerLen;
    }
    else
    {
        UpperBone = 'CHR_RArmUpper'; ForeBone = 'CHR_RArmForeArm'; PalmBone = 'CHR_RArmPalm';
        UpperLen = RightUpperLen; LowerLen = RightLowerLen;
    }

    CShoulder = P.GetBoneCoords(UpperBone);
    Shoulder = CShoulder.Origin;
    Pole = class'KFVRBodyIKMath'.static.ArmPoleHint(CurBodyYaw, bLeft, Shoulder, HandTarget);
    if (!class'KFVRBodyIKMath'.static.SolveArm(Shoulder, HandTarget, Pole, UpperLen, LowerLen, ClampedHand, Elbow))
        return;

    // BendHint points UP (opposite the lowered elbow), matching PZ (+Z) used in CalibratePawn
    // so upper arm & forearm never flip 180 deg upside-down!
    BendHint = Normal(Shoulder + ClampedHand - Elbow * 2.0);
    if (VSize(BendHint) < 0.01) BendHint = vect(0, 0, 1);

    class'KFVRBodyIKMath'.static.MakeFrame(Elbow - Shoulder, BendHint, FX, FY, FZ);
    if (bLeft) UpperRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LUppBindX, LUppBindY, LUppBindZ);
    else UpperRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, RUppBindX, RUppBindY, RUppBindZ);

    class'KFVRBodyIKMath'.static.MakeFrame(ClampedHand - Elbow, BendHint, FX, FY, FZ);
    if (bLeft) ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LForeBindX, LForeBindY, LForeBindZ);
    else ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, RForeBindX, RForeBindY, RForeBindZ);

    // Align T-pose palm frame (thumb=+FY on left / -FY on right, back-of-hand=+FZ) to VR hand axes
    // (fingers=+HX, thumb=+HZ, back-of-hand=-HY on left / +HY on right).
    GetAxes(HandRot, HX, HY, HZ);
    if (bLeft) PalmRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HZ, -HY, LPalmBindX, LPalmBindY, LPalmBindZ);
    else PalmRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, -HZ, HY, RPalmBindX, RPalmBindY, RPalmBindZ);

    P.SetBoneDirection(UpperBone, UpperRot, , 1.0, 1);
    P.SetBoneDirection(ForeBone, ForeRot, , 1.0, 1);
    P.SetBoneDirection(PalmBone, PalmRot, , 1.0, 1);
}

simulated function ApplyHeadIK(Pawn P, rotator HeadRot)
{
    local rotator ClampedHead, NeckRot, BodyRot, TargetHead, TargetNeck;
    local vector HX, HY, HZ;
    BodyRot.Yaw = CurBodyYaw;
    ClampedHead = class'KFVRBodyIKMath'.static.ClampHeadRotation(HeadRot, CurBodyYaw);
    NeckRot = class'KFVRBodyIKMath'.static.LerpRotator(BodyRot, ClampedHead, 0.4);

    GetAxes(NeckRot, HX, HY, HZ);
    TargetNeck = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, NeckBindX, NeckBindY, NeckBindZ);
    P.SetBoneDirection('CHR_Neck', TargetNeck, , 1.0, 1);

    GetAxes(ClampedHead, HX, HY, HZ);
    TargetHead = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, HeadBindX, HeadBindY, HeadBindZ);
    P.SetBoneDirection('CHR_Head', TargetHead, , 1.0, 1);
}

simulated function bool ShouldSkipFirstPersonSelf(Pawn P)
{
    local PlayerController LocalPC;
    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None) return False;
    return LocalPC.Pawn == P && !LocalPC.bBehindView;
}

simulated function CheckServerVersionMatch()
{
    local PlayerController LocalPC;
    if (bVersionChecked || Role == ROLE_Authority || ServerModVersion == "") return;
    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None || LocalPC != PlayerController(Owner)) return;
    bVersionChecked = True;
    if (ServerModVersion != KFVR_NET_VERSION)
    {
        Log("KFVR_VERSION_MISMATCH server=" $ ServerModVersion $ " local=" $ KFVR_NET_VERSION);
        LocalPC.ClientMessage("[KFVR] VERSION MISMATCH: Host is " $ ServerModVersion $ ", your mod is " $ KFVR_NET_VERSION $ ". Update so everyone matches.");
    }
    else
    {
        Log("KFVR_VERSION_OK version=" $ ServerModVersion);
    }
}

// On remote multiplayer clients, ensure the owning local PlayerController has a
// local KFVRWeaponRig wired to this replica (dormant on flat clients, active on VR clients).
simulated function EnsureClientLocalRig()
{
    local PlayerController LocalPC;
    if (Level.NetMode != NM_Client) return;
    CheckServerVersionMatch();
    if (class'KFVRDevMutator'.static.UrlFlagEnabled(Level.GetLocalURL(), "KFVRDesktop")) return;
    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None || LocalPC != PlayerController(Owner) || LocalPC.Pawn == None || LocalPC.Pawn.Health <= 0)
        return;
    if (LocalRig == None || LocalRig.bDeleteMe || LocalRig.Owner != LocalPC)
    {
        LocalRig = Spawn(class'KFVRWeaponRig', LocalPC);
    }
    if (LocalRig != None)
    {
        LocalRig.PC = LocalPC;
        LocalRig.BodyReplica = self;
    }
}

simulated function Tick(float Delta)
{
    local float RealDelta, Alpha;
    local vector LeftWorld, RightWorld;
    local PlayerController PC;

    // Server-side lifetime tracking
    if (Role == ROLE_Authority)
    {
        PC = PlayerController(Owner);
        if (PC == None || PC.bDeleteMe) { Destroy(); return; }
        if (PC.Pawn != BoundPawn)
        {
            if (CalibratedPawn != None) ClearIK(CalibratedPawn);
            BoundPawn = PC.Pawn;
            bCalibrated = False;
            if (BoundPawn == None || BoundPawn.Health <= 0) ServerClearVRPose();
            NetUpdateTime = Level.TimeSeconds - 1.0;
        }
        if (BoundPawn != None) SetLocation(BoundPawn.Location);
    }

    // Dedicated server never runs visual character IK.
    if (Level.NetMode == NM_DedicatedServer) return;

    EnsureClientLocalRig();

    if (CalibratedPawn != None && CalibratedPawn != BoundPawn)
    {
        ClearIK(CalibratedPawn);
        CalibratedPawn = None; CalibratedMesh = None; bCalibrated = False;
    }

    if (BoundPawn == None || BoundPawn.bDeleteMe || BoundPawn.Health <= 0 || BoundPawn.Mesh == None)
    {
        if (bIKApplied && CalibratedPawn != None) ClearIK(CalibratedPawn);
        bHasInterp = False;
        return;
    }

    if (ShouldSkipFirstPersonSelf(BoundPawn))
    {
        // If local Full-Body IK mode is active, ApplyLocalFullBodyPose drives this pawn directly at 0ms latency.
        if (bLocalFullBodyActive) return;
        if (bIKApplied) ClearIK(BoundPawn);
        return;
    }

    RealDelta = Delta / FMax(Level.TimeDilation, 0.05);
    if (PoseSeq != LastSeenSeq)
    {
        LastSeenSeq = PoseSeq;
        StaleAge = 0.0;
        if (PoseFlags == 0) bHasInterp = False;
        else if (!bHasInterp)
        {
            CurBodyYaw = NetBodyYaw;
            CurHeadLocal = NetHeadLocal; CurHeadRot = NetHeadRot;
            CurLeftLocal = NetLeftLocal; CurLeftRot = NetLeftRot;
            CurRightLocal = NetRightLocal; CurRightRot = NetRightRot;
            bHasInterp = True;
        }
    }
    else
    {
        StaleAge += RealDelta;
    }

    if (PoseFlags == 0 || !bHasInterp || StaleAge > STALE_TIMEOUT_S)
    {
        if (bIKApplied) ClearIK(BoundPawn);
        return;
    }

    if (!CalibratePawn(BoundPawn)) return;

    // Smooth remote pose interpolation at display cadence
    Alpha = FClamp(RealDelta * 18.0, 0.0, 1.0);
    CurBodyYaw = class'KFVRBodyIKMath'.static.LerpAngle(CurBodyYaw, NetBodyYaw, Alpha);
    CurHeadLocal = CurHeadLocal + (NetHeadLocal - CurHeadLocal) * Alpha;
    CurHeadRot = class'KFVRBodyIKMath'.static.LerpRotator(CurHeadRot, NetHeadRot, Alpha);
    CurLeftLocal = CurLeftLocal + (NetLeftLocal - CurLeftLocal) * Alpha;
    CurLeftRot = class'KFVRBodyIKMath'.static.LerpRotator(CurLeftRot, NetLeftRot, Alpha);
    CurRightLocal = CurRightLocal + (NetRightLocal - CurRightLocal) * Alpha;
    CurRightRot = class'KFVRBodyIKMath'.static.LerpRotator(CurRightRot, NetRightRot, Alpha);

    if ((PoseFlags & POSE_HEAD_VALID) != 0)
        ApplyHeadIK(BoundPawn, CurHeadRot);
    else
    {
        BoundPawn.SetBoneDirection('CHR_Head', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_Neck', rot(0,0,0), , 0.0, 1);
    }

    if ((PoseFlags & POSE_LEFT_VALID) != 0)
    {
        LeftWorld = class'KFVRBodyIKMath'.static.PawnLocalToWorld(CurLeftLocal, BoundPawn.Location, CurBodyYaw);
        ApplyArmIK(BoundPawn, True, LeftWorld, CurLeftRot);
    }
    else
    {
        BoundPawn.SetBoneDirection('CHR_LArmUpper', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_LArmForeArm', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_LArmPalm', rot(0,0,0), , 0.0, 1);
    }

    if ((PoseFlags & POSE_RIGHT_VALID) != 0)
    {
        RightWorld = class'KFVRBodyIKMath'.static.PawnLocalToWorld(CurRightLocal, BoundPawn.Location, CurBodyYaw);
        ApplyArmIK(BoundPawn, False, RightWorld, CurRightRot);
    }
    else
    {
        BoundPawn.SetBoneDirection('CHR_RArmUpper', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_RArmForeArm', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_RArmPalm', rot(0,0,0), , 0.0, 1);
    }

    bIKApplied = True;
}

simulated function Destroyed()
{
    if (CalibratedPawn != None) ClearIK(CalibratedPawn);
    if (BoundPawn != None && BoundPawn != CalibratedPawn) ClearIK(BoundPawn);
    if (LocalRig != None && !LocalRig.bDeleteMe) LocalRig.Destroy();
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_SimulatedProxy
    bAlwaysRelevant=True
    bNetNotify=False
    NetUpdateFrequency=20.0
    NetPriority=2.0
    bAlwaysTick=True
}
