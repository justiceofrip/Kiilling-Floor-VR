class KFVRBodyIKTests extends Commandlet;

var int Checks, Failures;

function Expect(bool Cond, string Msg)
{
    Checks++;
    if (!Cond)
    {
        Failures++;
        Log("KFVR_BODY_IK_FAIL: " $ Msg);
    }
}

event int Main(string Parms)
{
    local vector Root, WorldP, LocalP, BackP, Shoulder, Hand, Pole, ClampedHand, Elbow;
    local vector FX, FY, FZ, BX, BY, BZ, OX, OY, OZ;
    local coords RestC;
    local rotator RestRot, AppliedRot, HeadIn, HeadOut, RA, RB, RL;
    local int Yaw, I;
    local float UpperLen, LowerLen;

    // 1. Pawn-local coordinate round-trip across arbitrary body yaws & roots
    Root = vect(120.5, -430.25, 64.0);
    for (I = 0; I < 16; I++)
    {
        Yaw = I * 4096;
        WorldP = Root + vect(25.0, -18.0, 42.0);
        LocalP = class'KFVRBodyIKMath'.static.WorldToPawnLocal(WorldP, Root, Yaw);
        BackP = class'KFVRBodyIKMath'.static.PawnLocalToWorld(LocalP, Root, Yaw);
        Expect(VSize(BackP - WorldP) < 0.05, "World/Local round-trip yaw=" $ Yaw);
    }

    // 2. ClampVectorBox bounds malicious/extreme offsets
    LocalP = class'KFVRBodyIKMath'.static.ClampVectorBox(vect(999.0, -500.0, 40.0), 125.0);
    Expect(Abs(LocalP.X - 125.0) < 0.01 && Abs(LocalP.Y + 125.0) < 0.01 && Abs(LocalP.Z - 40.0) < 0.01, "ClampVectorBox");

    // 3. 2-bone arm IK: waving high overhead, reaching forward, cross-chest, and over-extended reach
    Shoulder = vect(0, 10, 45);
    UpperLen = 16.5; LowerLen = 13.5;
    for (I = 0; I < 8; I++)
    {
        if (I == 0) Hand = Shoulder + vect(12, 8, 22);       // waving overhead
        else if (I == 1) Hand = Shoulder + vect(24, 0, 2);  // aiming straight forward
        else if (I == 2) Hand = Shoulder + vect(8, -14, 4); // reaching across chest
        else if (I == 3) Hand = Shoulder + vect(60, 0, 30); // over-extended (must clamp cleanly)
        else if (I == 4) Hand = Shoulder + vect(0, 0, 29);  // straight up
        else if (I == 5) Hand = Shoulder + vect(0, 0, -25); // straight down
        else if (I == 6) Hand = Shoulder + vect(2, 1, 1);   // very close (min reach clamp)
        else Hand = Shoulder + vect(-10, 15, 10);           // waving out to the side

        Pole = class'KFVRBodyIKMath'.static.ArmPoleHint(0, False, Shoulder, Hand);
        Expect(class'KFVRBodyIKMath'.static.SolveArm(Shoulder, Hand, Pole, UpperLen, LowerLen, ClampedHand, Elbow), "SolveArm case=" $ I);
        Expect(Abs(VSize(Elbow - Shoulder) - UpperLen) < 0.05, "UpperLen preserved case=" $ I);
        Expect(Abs(VSize(ClampedHand - Elbow) - LowerLen) < 0.05, "LowerLen preserved case=" $ I);
        Expect(VSize(ClampedHand - Shoulder) <= UpperLen + LowerLen + 0.01, "No arm stretching case=" $ I);
    }

    // 4. Bind-basis capture & exact rest-pose identity recovery
    RestRot = rot(4096, 12288, -2048);
    GetAxes(RestRot, RestC.XAxis, RestC.YAxis, RestC.ZAxis);
    class'KFVRBodyIKMath'.static.MakeFrame(vect(1, 0.3, 0.2), vect(0, 0, 1), FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(RestC, FX, FY, FZ, BX, BY, BZ);
    AppliedRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, BX, BY, BZ);
    GetAxes(AppliedRot, OX, OY, OZ);
    Expect(VSize(OX - RestC.XAxis) < 0.02 && VSize(OY - RestC.YAxis) < 0.02 && VSize(OZ - RestC.ZAxis) < 0.02, "BindBasis identity round-trip");

    // 5. Head rotation clamping prevents 180-degree neck snap
    HeadIn = rot(25000, 32768, 20000);
    HeadOut = class'KFVRBodyIKMath'.static.ClampHeadRotation(HeadIn, 0);
    Expect(Abs(class'KFVRBodyIKMath'.static.NormalizeAngle(HeadOut.Pitch)) <= 13653, "Head pitch clamped");
    Expect(Abs(class'KFVRBodyIKMath'.static.NormalizeAngle(HeadOut.Yaw)) <= 15474, "Head yaw clamped");
    Expect(Abs(class'KFVRBodyIKMath'.static.NormalizeAngle(HeadOut.Roll)) <= 8192, "Head roll clamped");

    // 6. Rotator shortest-arc wraparound interpolation
    RA = rot(0, 65000, 0);
    RB = rot(0, 536, 0);
    RL = class'KFVRBodyIKMath'.static.LerpRotator(RA, RB, 0.5);
    Expect(Abs(class'KFVRBodyIKMath'.static.NormalizeAngle(RL.Yaw)) < 100, "LerpRotator shortest arc across 0/65536");

    Log("KFVR_BODY_IK_TEST_RESULT checks=" $ Checks $ " failures=" $ Failures);
    if (Failures > 0) return 1;
    return 0;
}
