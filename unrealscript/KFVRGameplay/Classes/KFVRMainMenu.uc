// Immersive 3D Safe-Room Operations Board & In-Game VR Menu.
// Floats within arm's reach with a rotating 3D signature Perk weapon prop beside it.
// Poke buttons physically with either hand's index finger (or point + trigger backup).
class KFVRMainMenu extends KFVRStatusDisplay;

var bool bOpen, bSafeRoomMode, bSettingsTab, bPokeLatchedMenu, bSelectArmed, bSelectPrevious, bCloseArmed, bClosePrevious;
var int HoverRow, LastHoverRow, SettingsPage;
var int MapIndex, DiffIndex, ModeIndex, MenuPerkIndex;
var string Rows[7], TitleLine, HintLine;
var float CursorU, CursorV;
var KFVRTraderProp PerkProp;
var vector BoardAnchor;
var rotator BoardRot;

static function string MapAt(int Idx)
{
    Idx = Idx % 10; if (Idx < 0) Idx += 10;
    if (Idx == 0) return "KF-Offices";
    if (Idx == 1) return "KF-BioticsLab";
    if (Idx == 2) return "KF-WestLondon";
    if (Idx == 3) return "KF-Farm";
    if (Idx == 4) return "KF-Manor";
    if (Idx == 5) return "KF-Foundry";
    if (Idx == 6) return "KF-Bedlam";
    if (Idx == 7) return "KF-Wyre";
    if (Idx == 8) return "KF-Hospitalhorrors";
    return "KF-MountainPass";
}

static function int DifficultyValueAt(int Idx)
{
    Idx = Idx % 5; if (Idx < 0) Idx += 5;
    if (Idx == 0) return 1; // Beginner
    if (Idx == 1) return 2; // Normal
    if (Idx == 2) return 4; // Hard
    if (Idx == 3) return 5; // Suicidal
    return 7;               // Hell on Earth
}

static function string DifficultyNameAt(int Idx)
{
    Idx = Idx % 5; if (Idx < 0) Idx += 5;
    if (Idx == 0) return "BEGINNER";
    if (Idx == 1) return "NORMAL";
    if (Idx == 2) return "HARD";
    if (Idx == 3) return "SUICIDAL";
    return "HELL ON EARTH";
}

static function string ModeNameAt(int Idx)
{
    Idx = Idx % 3; if (Idx < 0) Idx += 3;
    if (Idx == 0) return "SOLO MATCH";
    if (Idx == 1) return "HOST CO-OP (LISTEN)";
    return "SANDBOX (NO ZEDS)";
}

static function string BuildDeployUrl(int MapIdx, int DiffIdx, int ModeIdx, bool bNativeHands, bool bPhysReloads)
{
    local string Url;
    Url = MapAt(MapIdx) $ ".rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=" $ DifficultyValueAt(DiffIdx);
    if (ModeIdx % 3 == 1) Url = Url $ "?Listen";
    if (ModeIdx % 3 == 2) Url = Url $ "?KFVRSandbox=1";
    if (bNativeHands) Url = Url $ "?KFVRNativeHands=1";
    if (bPhysReloads) Url = Url $ "?KFVRPhysicalReloads=1";
    return Url;
}

function StaticMesh PerkPropMeshAt(int Idx)
{
    Idx = Idx % 7; if (Idx < 0) Idx += 7;
    if (Idx == 0) return class'DeaglePickup'.default.StaticMesh;
    if (Idx == 1) return class'BullpupPickup'.default.StaticMesh;
    if (Idx == 2) return class'ShotgunPickup'.default.StaticMesh;
    if (Idx == 3) return class'KatanaPickup'.default.StaticMesh;
    if (Idx == 4) return class'MP7MPickup'.default.StaticMesh;
    if (Idx == 5) return class'FlameThrowerPickup'.default.StaticMesh;
    return class'M79Pickup'.default.StaticMesh;
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(1024, 1024); SetDrawScale3D(vect(1, 1, 2));
    MapIndex = 0; DiffIndex = 1; ModeIndex = 0; MenuPerkIndex = 0;
    HoverRow = -1; LastHoverRow = -1;
    return True;
}

function RefreshPerkProp()
{
    if (PerkProp == None || PerkProp.bDeleteMe)
        PerkProp = Spawn(class'KFVRTraderProp', self);
    if (PerkProp != None)
        PerkProp.SetupMesh(PerkPropMeshAt(MenuPerkIndex), 0.55);
}

function OpenMenu(optional bool SafeRoom)
{
    local vector X, Y, Z;
    if (Rig == None || Rig.PC == None) return;
    bSafeRoomMode = SafeRoom;
    GetAxes(Rig.Tracking.BodyRotation, X, Y, Z);
    BoardAnchor = Rig.Tracking.HeadPosition + (X * 0.72 - Z * 0.06) * Rig.Tracking.UnitsPerMetre;
    BoardRot = Rig.Tracking.BodyRotation;
    SetLocation(BoardAnchor);
    SetRotation(OrthoRotation(-X, -Y, Z));
    SetDrawScale(Rig.Tracking.UnitsPerMetre * 0.84 / 100.0);
    bOpen = True; bHidden = False;
    bPokeLatchedMenu = False; bSelectArmed = False; bSelectPrevious = False; bCloseArmed = False; bClosePrevious = False;
    HoverRow = -1; LastHoverRow = -1; PreviousText = "";
    RefreshPerkProp();
    Rig.PulseRight(0.2, 18);
}

function CloseMenu()
{
    if (!bOpen) return;
    bOpen = False; bHidden = True; HoverRow = -1; LastHoverRow = -1;
    if (PerkProp != None) PerkProp.bHidden = True;
    if (Rig != None) { Rig.bTriggerArmed = False; Rig.bUseArmed = False; }
}

function vector RowWorldCenter(int Row)
{
    local vector Front, Right, Up;
    local float U, VNorm, HeightM;
    U = Rig.Tracking.UnitsPerMetre;
    HeightM = 0.84;
    GetAxes(Rotation, Front, Right, Up);
    VNorm = (210.0 + float(Row) * 108.0 + 44.0) / 1024.0;
    return Location + Up * ((0.5 - VNorm) * HeightM * U);
}

function Snapshot()
{
    local string Combined;
    local int I;
    if (bSettingsTab)
    {
        if (SettingsPage == 0)
        {
            TitleLine = "VR SETTINGS (1/2) - CONTROLS & COMFORT";
            HintLine = "POKE TO CHANGE LIVE  -  AUTO-SAVED TO KFVRUser.ini";
            if (Rig != None && Rig.bCfgLeftHanded) Rows[0] = "DOMINANT HAND:  LEFT-HANDED";
            else Rows[0] = "DOMINANT HAND:  RIGHT-HANDED";
            if (Rig != None && Rig.bCfgSmoothTurn) Rows[1] = "TURN MODE:  SMOOTH TURN";
            else Rows[1] = "TURN MODE:  SNAP TURN";
            if (Rig != None && Rig.bCfgSmoothTurn) Rows[2] = "SMOOTH SPEED:  " $ int(Rig.CfgSmoothSpeed) $ " DEG/SEC";
            else if (Rig != None) Rows[2] = "SNAP ANGLE:  " $ int(Rig.CfgSnapDegrees) $ " DEGREES";
            else Rows[2] = "SNAP ANGLE:  30 DEGREES";
            if (Rig != None && !Rig.bCfgHeadMove) Rows[3] = "MOVE DIRECTION:  BODY-ORIENTED";
            else Rows[3] = "MOVE DIRECTION:  HEAD-ORIENTED (HMD)";
            if (Rig != None && Rig.CfgVignetteLevel == 1) Rows[4] = "COMFORT VIGNETTE:  LOW";
            else if (Rig != None && Rig.CfgVignetteLevel >= 2) Rows[4] = "COMFORT VIGNETTE:  HIGH";
            else Rows[4] = "COMFORT VIGNETTE:  OFF";
            Rows[5] = "NEXT:  BODY IK / VR SIGHTS / HEIGHT  >>>";
            Rows[6] = "<<<  BACK TO MATCH OPS";
        }
        else
        {
            TitleLine = "VR SETTINGS (2/2) - BODY, OPTICS & HEIGHT";
            HintLine = "STAND OR SIT NORMALLY, THEN POKE CALIBRATE HEIGHT";
            if (Rig != None && Rig.bCfgFullBodyIK) Rows[0] = "BODY MODE:  FULL BODY IK (FIRST PERSON)";
            else Rows[0] = "BODY MODE:  HANDS ONLY";
            if (Rig != None && !Rig.bCfgHoloSights) Rows[1] = "3D VR HOLO SIGHTS:  OFF (IRON SIGHTS)";
            else Rows[1] = "3D VR HOLO SIGHTS:  ON (COLLIMATED 3D)";
            if (Rig != None && Rig.bCfgSeatedMode) Rows[2] = "POSTURE:  SEATED (+35cm)";
            else Rows[2] = "POSTURE:  STANDING (PHYSICAL CROUCH)";
            if (Rig != None) Rows[3] = "CALIBRATE MY HEIGHT NOW  (" $ int(Rig.CfgHeightOffsetM * 100.0) $ " cm)";
            else Rows[3] = "CALIBRATE MY HEIGHT NOW";
            if (Rig != None && Rig.bCfgSwapSticks) Rows[4] = "SWAP THUMBSTICKS:  ON";
            else Rows[4] = "SWAP THUMBSTICKS:  OFF";
            if (Rig != None && Rig.bPhysicalReloadDefault) Rows[5] = "PHYSICAL RELOADS:  ON";
            else Rows[5] = "PHYSICAL RELOADS:  OFF";
            Rows[6] = "<<<  BACK TO CONTROLS & COMFORT";
        }
    }
    else
    {
        if (bSafeRoomMode) TitleLine = "KILLING FLOOR VR  -  SAFE ROOM OPS";
        else TitleLine = "KILLING FLOOR VR  -  TACTICAL MENU";
        HintLine = "POKE BUTTONS WITH FINGER  (OR POINT + TRIGGER)";

        Rows[0] = "MAP:  " $ MapAt(MapIndex);
        Rows[1] = "DIFFICULTY:  " $ DifficultyNameAt(DiffIndex);
        Rows[2] = "MODE:  " $ ModeNameAt(ModeIndex);
        Rows[3] = "PERK:  " $ PerkNameAt(MenuPerkIndex);
        if (Rig != None && Rig.bCfgFullBodyIK) Rows[4] = "VR SETTINGS & ACCESSIBILITY  (FULL BODY)";
        else Rows[4] = "VR SETTINGS & ACCESSIBILITY  (HANDS)";
        Rows[5] = ">>>  DEPLOY MATCH  <<<";
        if (bSafeRoomMode) Rows[6] = "TEST WEAPONS IN SAFE ROOM";
        else Rows[6] = "RESUME MATCH";
    }

    Combined = TitleLine $ "|" $ bSettingsTab $ "|" $ SettingsPage $ "|" $ HoverRow $ "|" $ int(CursorU * 1024) $ "|" $ int(CursorV * 1024);
    for (I = 0; I < 7; I++) Combined = Combined $ "|" $ Rows[I];
    if (Combined != PreviousText) { PreviousText = Combined; Surface.Revision++; TextureUpdates++; }
}

function ExecuteRow(int Row)
{
    local KFPlayerController KFPC;
    local string Url;
    if (Rig == None || Rig.PC == None || Row < 0 || Row > 6) return;

    if (bSettingsTab)
    {
        if (SettingsPage == 0)
        {
            if (Row == 0) Rig.bCfgLeftHanded = !Rig.bCfgLeftHanded;
            else if (Row == 1) Rig.bCfgSmoothTurn = !Rig.bCfgSmoothTurn;
            else if (Row == 2)
            {
                if (Rig.bCfgSmoothTurn)
                {
                    if (Rig.CfgSmoothSpeed < 120.0) Rig.CfgSmoothSpeed = 135.0;
                    else if (Rig.CfgSmoothSpeed < 165.0) Rig.CfgSmoothSpeed = 180.0;
                    else if (Rig.CfgSmoothSpeed < 210.0) Rig.CfgSmoothSpeed = 225.0;
                    else Rig.CfgSmoothSpeed = 90.0;
                }
                else
                {
                    if (Rig.CfgSnapDegrees < 25.0) Rig.CfgSnapDegrees = 30.0;
                    else if (Rig.CfgSnapDegrees < 40.0) Rig.CfgSnapDegrees = 45.0;
                    else if (Rig.CfgSnapDegrees < 55.0) Rig.CfgSnapDegrees = 60.0;
                    else Rig.CfgSnapDegrees = 15.0;
                }
            }
            else if (Row == 3) Rig.bCfgHeadMove = !Rig.bCfgHeadMove;
            else if (Row == 4) Rig.CfgVignetteLevel = (Rig.CfgVignetteLevel + 1) % 3;
            else if (Row == 5) SettingsPage = 1;
            else if (Row == 6) { bSettingsTab = False; SettingsPage = 0; }
        }
        else
        {
            if (Row == 0) Rig.bCfgFullBodyIK = !Rig.bCfgFullBodyIK;
            else if (Row == 1) Rig.bCfgHoloSights = !Rig.bCfgHoloSights;
            else if (Row == 2) Rig.bCfgSeatedMode = !Rig.bCfgSeatedMode;
            else if (Row == 3) { Rig.CalibrateHeightNow(); Rig.PulseLeft(0.32, 24); }
            else if (Row == 4) Rig.bCfgSwapSticks = !Rig.bCfgSwapSticks;
            else if (Row == 5) Rig.bPhysicalReloadDefault = !Rig.bPhysicalReloadDefault;
            else if (Row == 6) SettingsPage = 0;
        }
        Rig.PublishLiveSettings();
        Rig.SaveConfig();
        Rig.PulseRight(0.26, 20);
        Snapshot();
        return;
    }

    if (Row == 0) MapIndex = (MapIndex + 1) % 10;
    else if (Row == 1) DiffIndex = (DiffIndex + 1) % 5;
    else if (Row == 2) ModeIndex = (ModeIndex + 1) % 3;
    else if (Row == 3)
    {
        MenuPerkIndex = (MenuPerkIndex + 1) % 7;
        KFPC = KFPlayerController(Rig.PC);
        if (KFPC != None) KFPC.SelectVeterancy(PerkClassAt(MenuPerkIndex));
        RefreshPerkProp();
    }
    else if (Row == 4)
    {
        bSettingsTab = True;
    }
    else if (Row == 5)
    {
        Url = BuildDeployUrl(MapIndex, DiffIndex, ModeIndex, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault);
        CloseMenu();
        Rig.PC.ConsoleCommand("open " $ Url);
        return;
    }
    else if (Row == 6)
    {
        CloseMenu();
        return;
    }
    Rig.PulseRight(0.28, 22);
    Snapshot();
}

simulated function UpdateDisplay()
{
    local vector Front, Right, Up, Ray, Hit, NormalHit, Origin, FingerR, FingerL, PropPos, BX, BY, BZ;
    local float Den, T, U, V, BestD, D, Units;
    local bool Down, CloseDown, Poked;
    local int I, PokeRow;

    if (!bOpen) { bHidden = True; if (PerkProp != None) PerkProp.bHidden = True; return; }
    if (Rig == None || !Rig.bTracking || Level.TimeSeconds - Rig.LastInputTime > 0.1) { return; }

    Units = Rig.Tracking.UnitsPerMetre;
    HoverRow = -1; CursorU = -1; CursorV = -1;
    PokeRow = -1; Poked = False;
    BestD = 0.095 * Units;

    // 1. Direct tactile finger poke with either hand
    if ((Rig.Tracking.Flags & 2) != 0) FingerR = Rig.Tracking.RightPosition + vector(Rig.Tracking.RightRotation) * (0.06 * Units);
    if ((Rig.Tracking.Flags & 1) != 0) FingerL = Rig.Tracking.LeftPosition + vector(Rig.Tracking.LeftRotation) * (0.06 * Units);

    for (I = 0; I < 7; I++)
    {
        Origin = RowWorldCenter(I);
        if ((Rig.Tracking.Flags & 2) != 0)
        {
            D = VSize(FingerR - Origin);
            if (D < BestD) { BestD = D; PokeRow = I; }
        }
        if ((Rig.Tracking.Flags & 1) != 0)
        {
            D = VSize(FingerL - Origin);
            if (D < BestD) { BestD = D; PokeRow = I; }
        }
    }
    if (PokeRow >= 0)
    {
        HoverRow = PokeRow;
        if (BestD < 0.068 * Units) Poked = True;
    }
    else
    {
        bPokeLatchedMenu = False;
    }

    // 2. Fallback pointer if standing back from the board
    if (HoverRow < 0 && (Rig.Tracking.Flags & 2) != 0)
    {
        GetAxes(Rotation, Front, Right, Up); Origin = Rig.Tracking.RightPosition; Ray = vector(Rig.Tracking.RightRotation);
        Den = Ray dot Front;
        if (Den < -0.01)
        {
            T = ((Location - Origin) dot Front) / Den;
            if (T > 0 && T < 2.5 * Units)
            {
                Hit = Origin + Ray * T;
                U = 0.5 - ((Hit - Location) dot Right) / (0.84 * Units);
                V = 0.5 - ((Hit - Location) dot Up) / (0.84 * Units);
                if (U >= 0 && U <= 1 && V >= 0 && V <= 1)
                {
                    CursorU = U; CursorV = V;
                    if (U >= 0.04 && U <= 0.96 && V * 1024 >= 210 && V * 1024 < 966 && int(V * 1024 - 210) % 108 < 88)
                        HoverRow = int((V * 1024 - 210) / 108);
                }
            }
        }
    }

    if (HoverRow != LastHoverRow && HoverRow >= 0) Rig.PulseRight(0.12, 10);
    LastHoverRow = HoverRow;

    // Spin the 3D signature Perk weapon prop beside the right edge of the Operations Board!
    if (PerkProp != None)
    {
        GetAxes(BoardRot, BX, BY, BZ);
        PropPos = BoardAnchor + BY * (0.58 * Units) + BZ * (0.04 * Units);
        PerkProp.UpdateProp(PropPos, BoardRot, 0.016, HoverRow == 3, True);
    }

    Snapshot();

    if (Poked && !bPokeLatchedMenu)
    {
        bPokeLatchedMenu = True;
        ExecuteRow(PokeRow);
        return;
    }

    Down = Rig.Tracking.RightTrigger > 0.75 || Rig.Tracking.RightGrip > 0.75;
    CloseDown = (Rig.Tracking.Flags & 32) != 0;
    if (!Down) bSelectArmed = True;
    if (!CloseDown) bCloseArmed = True;

    if (bCloseArmed && CloseDown && !bClosePrevious) CloseMenu();
    else if (bSelectArmed && Down && !bSelectPrevious && HoverRow >= 0) { ExecuteRow(HoverRow); bSelectArmed = False; }
    bSelectPrevious = Down; bClosePrevious = CloseDown;
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local int I;
    local color Ink, Fill;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++; Ink = MakeColor(235, 241, 246);
    Tex.DrawTile(0, 0, 1024, 1024, 0, 0, 1, 1, White, MakeColor(14, 10, 12));
    Tex.DrawTile(0, 0, 1024, 12, 0, 0, 1, 1, White, MakeColor(196, 38, 42));
    Tex.DrawText(40, 34, TitleLine, TextFont, MakeColor(238, 72, 68));
    Tex.DrawText(40, 96, HintLine, TextFont, MakeColor(200, 212, 220));
    for (I = 0; I < 7; I++)
    {
        Fill = MakeColor(32, 34, 40); Ink = MakeColor(235, 241, 246);
        if (I == 5) Fill = MakeColor(24, 92, 62);
        if (HoverRow == I) Fill = MakeColor(186, 48, 52);
        if (HoverRow == 5 && I == 5) Fill = MakeColor(44, 168, 108);
        Tex.DrawTile(40, 210 + I * 108, 944, 88, 0, 0, 1, 1, White, Fill);
        Tex.DrawText(64, 236 + I * 108, Rows[I], TextFont, Ink);
    }
    if (CursorU >= 0) Tex.DrawTile(CursorU * 1024 - 5, CursorV * 1024 - 5, 10, 10, 0, 0, 1, 1, White, MakeColor(255, 235, 120));
}

function Destroyed()
{
    CloseMenu();
    if (PerkProp != None) PerkProp.Destroy();
    Super.Destroyed();
}
