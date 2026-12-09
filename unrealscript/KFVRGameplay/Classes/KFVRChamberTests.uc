class KFVRChamberTests extends Commandlet;

var int Checks, Failures;

function Expect(bool Cond, string Msg)
{
    Checks++;
    if (!Cond) { Failures++; Log("KFVR_CHAMBER_FAIL: " $ Msg); }
}

event int Main(string Parms)
{
    // 1. Break-action wrist pitch-up flick closure (BoomStick / M79)
    Expect(class'KFVRChamberReload'.static.DetectClosureFlick(1, rot(-4000, 0, 0), rot(-1000, 0, 0), 0.05), "Break-action upward pitch flick closes");
    Expect(!class'KFVRChamberReload'.static.DetectClosureFlick(1, rot(0, 0, 0), rot(-3000, 0, 0), 0.05), "Downward pitch does NOT close break-action");
    Expect(!class'KFVRChamberReload'.static.DetectClosureFlick(1, rot(0, 0, 0), rot(400, 0, 0), 0.05), "Slow tiny pitch does NOT close break-action");

    // 2. Cylinder sideways roll/yaw flick closure (M32 / .44 Magnum / Flare Revolver)
    Expect(class'KFVRChamberReload'.static.DetectClosureFlick(2, rot(0, 0, 0), rot(0, 0, 3200), 0.05), "Cylinder sideways roll flick closes");
    Expect(class'KFVRChamberReload'.static.DetectClosureFlick(2, rot(0, 0, 0), rot(0, -3200, 0), 0.05), "Cylinder sideways yaw flick closes");
    Expect(!class'KFVRChamberReload'.static.DetectClosureFlick(2, rot(0, 0, 0), rot(0, 0, 300), 0.05), "Slow roll does NOT close cylinder");

    // 3. Invalid dt rejection
    Expect(!class'KFVRChamberReload'.static.DetectClosureFlick(1, rot(0, 0, 0), rot(4000, 0, 0), 0.0), "Zero dt rejected");
    Expect(!class'KFVRChamberReload'.static.DetectClosureFlick(2, rot(0, 0, 0), rot(0, 0, 4000), 0.5), "Stale dt rejected");

    Log("KFVR_CHAMBER_TEST_RESULT checks=" $ Checks $ " failures=" $ Failures);
    if (Failures > 0) return 1;
    return 0;
}
