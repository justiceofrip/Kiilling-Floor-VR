class KFVRFeaturesTests extends Commandlet;

var int Checks, Failures;

function Expect(bool Cond, string Msg)
{
    Checks++;
    if (!Cond) { Failures++; Log("KFVR_FEATURES_FAIL: " $ Msg); }
}

event int Main(string Parms)
{
    local string Url;
    local int I;

    // 1. Safe-Room VR Main Menu URL builder (Solo, Listen Co-op, Sandbox)
    Url = class'KFVRMainMenu'.static.BuildDeployUrl(1, 1, 0, False, True);
    Expect(InStr(Url, "KF-BioticsLab.rom") == 0, "Map selection");
    Expect(InStr(Url, "Difficulty=2") > 0, "Normal difficulty");
    Expect(InStr(Url, "KFVRPhysicalReloads=1") > 0, "Physical reloads flag");
    Expect(InStr(Url, "?Listen") < 0, "Solo excludes Listen");

    Url = class'KFVRMainMenu'.static.BuildDeployUrl(2, 4, 1, True, False);
    Expect(InStr(Url, "KF-WestLondon.rom") == 0, "WestLondon map");
    Expect(InStr(Url, "Difficulty=7") > 0, "Hell on Earth difficulty");
    Expect(InStr(Url, "?Listen") > 0, "Host Co-op includes Listen");
    Expect(InStr(Url, "KFVRNativeHands=1") > 0, "NativeHands flag");

    Url = class'KFVRMainMenu'.static.BuildDeployUrl(0, 0, 2, False, False);
    Expect(InStr(Url, "KFVRSandbox=1") > 0, "Sandbox flag");

    // 2. All 7 KF1 Perks resolve cleanly
    for (I = 0; I < 7; I++)
    {
        Expect(class'KFVRStatusDisplay'.static.PerkClassAt(I) != None, "Perk class idx=" $ I);
        Expect(Len(class'KFVRStatusDisplay'.static.PerkNameAt(I)) > 3, "Perk name idx=" $ I);
    }

    // 3. Physical melee defaults & Wave/Trader/Boss HUD formatting
    Expect(class'KFVRPhysicalMelee'.static.BladeLengthFor(None) > 0.4, "Default blade length");
    Expect(InStr(class'KFVRStatusDisplay'.static.FormatWaveStatus(True, 2, 7, 34, 0, False, 0), "WAVE 3/7") == 0, "Wave status format");
    Expect(InStr(class'KFVRStatusDisplay'.static.FormatWaveStatus(False, 2, 7, 0, 45, False, 0), "TRADER OPEN") == 0, "Trader countdown format");
    Expect(InStr(class'KFVRStatusDisplay'.static.FormatWaveStatus(True, 7, 7, 1, 0, True, 64), "PATRIARCH 64%") > 0, "Boss HP format");

    Log("KFVR_FEATURES_TEST_RESULT checks=" $ Checks $ " failures=" $ Failures);
    if (Failures > 0) return 1;
    return 0;
}
