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

    // 3. .44 Magnum Hold-Reload wrist flick open & Winchester lever-action flip-cock
    Expect(class'KFVRChamberReload'.static.DetectCylinderOpenFlick(rot(0, 0, 0), rot(0, 0, -2800), 0.05), "Cylinder wrist roll flick opens .44 Magnum cylinder");
    Expect(!class'KFVRChamberReload'.static.DetectCylinderOpenFlick(rot(0, 0, 0), rot(0, 0, 200), 0.05), "Slow roll does NOT open .44 Magnum cylinder");
    Expect(class'KFVRChamberReload'.static.DetectLeverFlick(rot(0, 0, 0), rot(-2800, 0, 0), 0.05), "Wrist pitch flick cycles Winchester lever action");
    Expect(!class'KFVRChamberReload'.static.DetectLeverFlick(rot(0, 0, 0), rot(-200, 0, 0), 0.05), "Slow pitch does NOT cycle Winchester lever action");
    Expect(class'KFVRChamberReload'.static.HingeLocalTurn(2, 72.0).Roll < -10000, "Cylinder hinge swings out cleanly to the left (-Roll)");
    Expect(class'KFVRChamberReload'.static.HingeLocalTurn(4, 58.0).Pitch < -8000, "Lever-action hinge swings cleanly downward (-Pitch)");

    // 4. Invalid dt rejection
    Expect(!class'KFVRChamberReload'.static.DetectClosureFlick(1, rot(0, 0, 0), rot(4000, 0, 0), 0.0), "Zero dt rejected");
    Expect(!class'KFVRChamberReload'.static.DetectClosureFlick(2, rot(0, 0, 0), rot(0, 0, 4000), 0.5), "Stale dt rejected");

    Log("KFVR_CHAMBER_TEST_RESULT checks=" $ Checks $ " failures=" $ Failures);
    if (Failures > 0) return 1;
    return 0;
}
