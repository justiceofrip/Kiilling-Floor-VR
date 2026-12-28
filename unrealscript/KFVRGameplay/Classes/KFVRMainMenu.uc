// Immersive 3D Safe-Room Operations Board & In-Game VR Menu.
// Clean Horzine Biotech holographic terminal within arm's reach.
// Poke buttons physically with either hand's index finger (or point + trigger).
class KFVRMainMenu extends KFVRStatusDisplay;

var bool bOpen, bSafeRoomMode, bSettingsTab, bCheatsTab, bDeployTab, bMapGalleryTab, bPokeLatchedMenu, bSelectArmed, bSelectPrevious, bCloseArmed, bClosePrevious;
var bool bSoloPaused;
var float SavedTimeDilation;
var array<xUtil.PlayerRecord> CharRecords;
var int CharIndex;
var int HoverRow, LastHoverRow, SettingsPage;
var bool bHoverRigBtn, bLastHoverRigBtn;
var int MapIndex, DiffIndex, ModeIndex, MenuPerkIndex, MapGalleryPage, HoverGalleryTile, HoverGalleryNav;
var Material MapThumbnails[27];
var byte MapThumbLoaded[27];
var string Rows[7], TitleLine, HintLine;
var float CursorU, CursorV;
var KFVRHoloFrame PointerBeam, MapPreviewScreen, MapPreviewFrame, MapPreviewHeader;
var ConstantColor BeamColor, PreviewFrameColor, PreviewAccentColor, PreviewFallbackColor;
var FinalBlend BeamMaterial, MapPreviewMat;
var int LoadedPreviewMapIndex;
var vector BoardAnchor;

static function int TotalMapCount()
{
    return 27;
}

static function string MapAt(int Idx)
{
    Idx = Idx % 27; if (Idx < 0) Idx += 27;
    if (Idx == 0) return "KF-Offices";
    if (Idx == 1) return "KF-BioticsLab";
    if (Idx == 2) return "KF-WestLondon";
    if (Idx == 3) return "KF-Farm";
    if (Idx == 4) return "KF-Manor";
    if (Idx == 5) return "KF-Foundry";
    if (Idx == 6) return "KF-Bedlam";
    if (Idx == 7) return "KF-Wyre";
    if (Idx == 8) return "KF-Hospitalhorrors";
    if (Idx == 9) return "KF-MountainPass";
    if (Idx == 10) return "KF-Suburbia";
    if (Idx == 11) return "KF-Waterworks";
    if (Idx == 12) return "KF-Crash";
    if (Idx == 13) return "KF-FilthsCross";
    if (Idx == 14) return "KF-Departed";
    if (Idx == 15) return "KF-Icebreaker";
    if (Idx == 16) return "KF-Biohazard";
    if (Idx == 17) return "KF-AbusementPark";
    if (Idx == 18) return "KF-Aperture";
    if (Idx == 19) return "KF-Hellride";
    if (Idx == 20) return "KF-HillbillyHorror";
    if (Idx == 21) return "KF-MoonBase";
    if (Idx == 22) return "KF-Stronghold";
    if (Idx == 23) return "KF-Transit";
    if (Idx == 24) return "KF-FrightYard";
    if (Idx == 25) return "KF-Steamland";
    return "KF-ThrillsChills";
}

// Pure 3x3 map thumbnail gallery hit-tester on the 1024x1024 menu board.
// Returns 0..8 for a map thumbnail tile, or -1 if outside the 3x3 grid.
static function int GalleryTileAtUV(float U, float V)
{
    local float Px, Py;
    local int Col, Row;
    Px = U * 1024.0;
    Py = V * 1024.0;
    if (Px < 36.0 || Px >= 988.0 || Py < 162.0 || Py >= 874.0) return -1;
    Col = int((Px - 36.0) / 326.0);
    Row = int((Py - 162.0) / 242.0);
    if (Col < 0 || Col > 2 || Row < 0 || Row > 2) return -1;
    if ((Px - (36.0 + float(Col) * 326.0)) > 300.0) return -1;
    if ((Py - (162.0 + float(Row) * 242.0)) > 228.0) return -1;
    return Row * 3 + Col;
}

static function int GalleryNavAtUV(float U, float V)
{
    local float Px, Py;
    Px = U * 1024.0;
    Py = V * 1024.0;
    if (Py < 894.0 || Py > 982.0 || Px < 36.0 || Px > 988.0) return -1;
    if (Px <= 336.0) return 0; // PREV PAGE
    if (Px >= 362.0 && Px <= 662.0) return 1; // NEXT PAGE
    if (Px >= 688.0) return 2; // BACK
    return -1;
}

function EnsureGalleryThumbsForPage(int Page)
{
    local int I, Idx;
    local LevelSummary LS;
    Page = Clamp(Page, 0, (TotalMapCount() - 1) / 9);
    for (I = 0; I < 9; I++)
    {
        Idx = Page * 9 + I;
        if (Idx >= TotalMapCount() || MapThumbLoaded[Idx] != 0) continue;
        MapThumbLoaded[Idx] = 1;
        LS = LevelSummary(DynamicLoadObject(MapAt(Idx) $ ".LevelSummary", class'LevelSummary', True));
        if (LS != None && LS.Screenshot != None)
            MapThumbnails[Idx] = LS.Screenshot;
    }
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
    return "FIRING RANGE (TRADER + 50K)";
}

static function string BuildDeployUrl(int MapIdx, int DiffIdx, int ModeIdx, bool bNativeHands, bool bPhysReloads)
{
    local string Url;
    ModeIdx = ModeIdx % 3; if (ModeIdx < 0) ModeIdx += 3;
    Url = MapAt(MapIdx) $ ".rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=" $ DifficultyValueAt(DiffIdx) $ "?KFVRMenu=0";
    if (ModeIdx == 1) Url = Url $ "?Listen";
    if (ModeIdx == 2) Url = Url $ "?KFVRSandbox=1";
    else Url = Url $ "?KFVRSandbox=0";
    if (bNativeHands) Url = Url $ "?KFVRNativeHands=1";
    if (bPhysReloads) Url = Url $ "?KFVRPhysicalReloads=1";
    return Url;
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(1024, 1024); SetDrawScale3D(vect(1, 1.18, 2.0));
    BeamColor = new(None) class'ConstantColor';
    BeamColor.Color = MakeColor(225, 42, 46);
    BeamMaterial = new(None) class'FinalBlend';
    BeamMaterial.Material = BeamColor;
    BeamMaterial.FrameBufferBlending = FB_Translucent;
    BeamMaterial.ZTest = True;
    BeamMaterial.ZWrite = False;
    BeamMaterial.TwoSided = True;
    PointerBeam = Spawn(class'KFVRHoloFrame', self);
    if (PointerBeam != None)
    {
        PointerBeam.bUnlit = True;
        PointerBeam.Skins[0] = BeamMaterial;
        PointerBeam.bHidden = True;
    }
    PreviewFrameColor = new(None) class'ConstantColor';
    PreviewFrameColor.Color = MakeColor(16, 18, 22);
    PreviewAccentColor = new(None) class'ConstantColor';
    PreviewAccentColor.Color = MakeColor(188, 26, 30);
    PreviewFallbackColor = new(None) class'ConstantColor';
    PreviewFallbackColor.Color = MakeColor(24, 28, 34);
    MapPreviewMat = new(None) class'FinalBlend';
    MapPreviewMat.Material = PreviewFallbackColor;
    MapPreviewMat.FrameBufferBlending = FB_Overwrite;
    MapPreviewMat.ZTest = True;
    MapPreviewMat.ZWrite = True;
    MapPreviewMat.TwoSided = True;
    MapPreviewFrame = Spawn(class'KFVRHoloFrame', self);
    if (MapPreviewFrame != None) { MapPreviewFrame.bUnlit = True; MapPreviewFrame.Skins[0] = PreviewFrameColor; MapPreviewFrame.bHidden = True; }
    MapPreviewHeader = Spawn(class'KFVRHoloFrame', self);
    if (MapPreviewHeader != None) { MapPreviewHeader.bUnlit = True; MapPreviewHeader.Skins[0] = PreviewAccentColor; MapPreviewHeader.bHidden = True; }
    MapPreviewScreen = Spawn(class'KFVRHoloFrame', self);
    if (MapPreviewScreen != None) { MapPreviewScreen.bUnlit = True; MapPreviewScreen.Skins[0] = MapPreviewMat; MapPreviewScreen.bHidden = True; }
    LoadedPreviewMapIndex = -1;
    MapIndex = 0; DiffIndex = 1; ModeIndex = 0; MenuPerkIndex = 0;
    HoverRow = -1; LastHoverRow = -1;
    return True;
}

function PulseDominant(float Strength, int DurationMs)
{
    if (Rig == None) return;
    if (Rig.bCfgLeftHanded) Rig.PulseLeft(Strength, DurationMs);
    else Rig.PulseRight(Strength, DurationMs);
}

function HideMapPreview()
{
    if (MapPreviewScreen != None) MapPreviewScreen.bHidden = True;
    if (MapPreviewFrame != None) MapPreviewFrame.bHidden = True;
    if (MapPreviewHeader != None) MapPreviewHeader.bHidden = True;
}

function RefreshMapPreview()
{
    local LevelSummary LS;
    local vector Front, Right, Up, PreviewPos, PFront, PRight, PUp;
    local rotator PreviewRot;
    local float Units;
    local int PreviewIdx;
    if (MapPreviewScreen == None || MapPreviewMat == None || Rig == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    if (!bOpen || bHidden || bSettingsTab || bCheatsTab || (!bSafeRoomMode && !bDeployTab && !bMapGalleryTab))
    {
        HideMapPreview();
        return;
    }
    PreviewIdx = MapIndex;
    if (bMapGalleryTab && HoverGalleryTile >= 0)
    {
        PreviewIdx = MapGalleryPage * 9 + HoverGalleryTile;
        if (PreviewIdx >= TotalMapCount()) PreviewIdx = MapIndex;
    }
    if (LoadedPreviewMapIndex != PreviewIdx)
    {
        LoadedPreviewMapIndex = PreviewIdx;
        if (PreviewIdx >= 0 && PreviewIdx < 27 && MapThumbnails[PreviewIdx] != None)
        {
            MapPreviewMat.Material = MapThumbnails[PreviewIdx];
        }
        else
        {
            LS = LevelSummary(DynamicLoadObject(MapAt(PreviewIdx) $ ".LevelSummary", class'LevelSummary', True));
            if (LS != None && LS.Screenshot != None)
            {
                MapPreviewMat.Material = LS.Screenshot;
                if (PreviewIdx >= 0 && PreviewIdx < 27) { MapThumbnails[PreviewIdx] = LS.Screenshot; MapThumbLoaded[PreviewIdx] = 1; }
            }
            else
                MapPreviewMat.Material = PreviewFallbackColor;
        }
        MapPreviewScreen.Skins[0] = MapPreviewMat;
    }
    Units = Rig.Tracking.UnitsPerMetre;
    GetAxes(Rotation, Front, Right, Up);
    // Position sleek 16:10 map preview monitor to the viewer's RIGHT (-Right), slightly angled inward!
    PreviewPos = Location - Right * (0.93 * Units) + Front * (0.09 * Units) + Up * (0.16 * Units);
    PFront = Normal(Front * 0.96 + Right * 0.28);
    PRight = Normal(Right - PFront * (Right dot PFront));
    PUp = Normal(PFront cross PRight);
    PreviewRot = OrthoRotation(PFront, PRight, PUp);

    MapPreviewScreen.SetLocation(PreviewPos);
    MapPreviewScreen.SetRotation(PreviewRot);
    MapPreviewScreen.SetDrawScale(Units * 0.64 / 100.0);
    MapPreviewScreen.SetDrawScale3D(vect(1.0, 1.0, 1.25));
    MapPreviewScreen.bHidden = False;

    if (MapPreviewFrame != None)
    {
        MapPreviewFrame.SetLocation(PreviewPos - PFront * (0.008 * Units));
        MapPreviewFrame.SetRotation(PreviewRot);
        MapPreviewFrame.SetDrawScale(Units * 0.68 / 100.0);
        MapPreviewFrame.SetDrawScale3D(vect(1.0, 1.0, 1.32));
        MapPreviewFrame.bHidden = False;
    }
    if (MapPreviewHeader != None)
    {
        MapPreviewHeader.SetLocation(PreviewPos + PUp * (0.215 * Units) - PFront * (0.004 * Units));
        MapPreviewHeader.SetRotation(PreviewRot);
        MapPreviewHeader.SetDrawScale(Units * 0.68 / 100.0);
        MapPreviewHeader.SetDrawScale3D(vect(1.0, 1.0, 0.05));
        MapPreviewHeader.bHidden = False;
    }
}

static function bool ShouldAutoCloseWalkAway(float DistMetres, bool bSafeRoom)
{
    return !bSafeRoom && DistMetres > 2.4;
}

static function string FormatCharacterName(string RawName)
{
    local string OutStr;
    if (RawName == "") return "DEFAULT";
    OutStr = Repl(RawName, "_", " ");
    return Caps(OutStr);
}

function LoadCharacterList()
{
    local array<xUtil.PlayerRecord> AllRecs;
    local KFPlayerController KFPC;
    local string CurChar;
    local int I;

    CharRecords.Length = 0;
    CharIndex = 0;
    class'xUtil'.static.GetPlayerList(AllRecs);
    if (Rig != None && Rig.PC != None)
    {
        KFPC = KFPlayerController(Rig.PC);
        CurChar = Rig.PC.GetDefaultURL("Character");
    }

    for (I = 0; I < AllRecs.Length; I++)
    {
        if (AllRecs[I].DefaultName == "") continue;
        if (AllRecs[I].Menu != "" && InStr(";" $ AllRecs[I].Menu $ ";", ";DUP;") != -1) continue;
        if (Class<SPECIES_KFMaleHuman>(AllRecs[I].Species) == None) continue;
        if (KFPC != None && !KFPC.CharacterAvailable(AllRecs[I].DefaultName)) continue;
        CharRecords[CharRecords.Length] = AllRecs[I];
        if (CurChar != "" && AllRecs[I].DefaultName ~= CurChar)
            CharIndex = CharRecords.Length - 1;
    }
}

function string CurrentCharacterLabel()
{
    if (CharRecords.Length <= 0) return "DEFAULT";
    CharIndex = Clamp(CharIndex, 0, CharRecords.Length - 1);
    return FormatCharacterName(CharRecords[CharIndex].DefaultName);
}

function CycleCharacter()
{
    local KFHumanPawn KFP;
    if (CharRecords.Length <= 0) LoadCharacterList();
    if (CharRecords.Length <= 0 || Rig == None || Rig.PC == None) return;
    CharIndex = (CharIndex + 1) % CharRecords.Length;
    Rig.PC.ConsoleCommand("ChangeCharacter " $ CharRecords[CharIndex].DefaultName);
    // In Solo/Standalone, also apply the chosen playermodel immediately on the live pawn
    // and recalibrate Full-Body IK so DJ Scully / Mr. Foster swaps right in front of you!
    if (Level.NetMode == NM_Standalone)
    {
        KFP = KFHumanPawn(Rig.PC.Pawn);
        if (KFP != None)
        {
            KFP.Setup(CharRecords[CharIndex], True);
            if (Rig.BodyReplica != None) Rig.BodyReplica.bCalibrated = False;
        }
    }
}

function OpenMenu(optional bool SafeRoom)
{
    local vector X, Y, Z;
    local rotator Tilt;
    local KFPlayerReplicationInfo KFPRI;
    if (Rig == None || Rig.PC == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    bSafeRoomMode = SafeRoom;
    bSettingsTab = False;
    bCheatsTab = False;
    bDeployTab = SafeRoom;
    bMapGalleryTab = False;
    HoverGalleryTile = -1;
    HoverGalleryNav = -1;
    if (CharRecords.Length == 0) LoadCharacterList();
    KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
    if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        MenuPerkIndex = PerkIndexOf(KFPRI.ClientVeteranSkill);
    GetAxes(Rig.GetViewForwardRotation(), X, Y, Z);
    // Comfortable Horzine holoconsole distance (1.38m forward, slight ergonomic tilt).
    BoardAnchor = Rig.Tracking.HeadPosition + (X * 1.38 - Z * 0.08) * Rig.Tracking.UnitsPerMetre;
    Tilt = OrthoRotation(-X, -Y, Z);
    Tilt.Pitch += 1100;
    SetLocation(BoardAnchor);
    SetRotation(Tilt);
    SetDrawScale(Rig.Tracking.UnitsPerMetre * 0.94 / 100.0);
    // Single-Player / Standalone freeze-pause: slow game simulation 1000x while keeping 6DoF VR tracking & menu crisp!
    if (!SafeRoom && Level.NetMode == NM_Standalone && !bSoloPaused)
    {
        SavedTimeDilation = FClamp(Level.TimeDilation, 0.1, 2.0);
        bSoloPaused = True;
        Level.TimeDilation = 0.001;
    }
    bOpen = True; bHidden = False;
    bPokeLatchedMenu = False; bSelectArmed = False; bSelectPrevious = False; bCloseArmed = False; bClosePrevious = False;
    HoverRow = -1; LastHoverRow = -1; PreviousText = "";
    RefreshMapPreview();
    PulseDominant(0.2, 18);
}

function SuspendVisuals()
{
    bHidden = True;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    HideMapPreview();
}

function ReleaseGalleryThumbnails()
{
    local int I;
    for (I = 0; I < 27; I++)
    {
        MapThumbnails[I] = None;
        MapThumbLoaded[I] = 0;
    }
    LoadedPreviewMapIndex = -1;
    if (MapPreviewMat != None && PreviewFallbackColor != None)
        MapPreviewMat.Material = PreviewFallbackColor;
}

function CloseMenu()
{
    if (bSoloPaused)
    {
        Level.TimeDilation = FClamp(SavedTimeDilation, 0.1, 2.0);
        bSoloPaused = False;
    }
    if (!bOpen) return;
    bOpen = False; bHidden = True; HoverRow = -1; LastHoverRow = -1;
    bHoverRigBtn = False; bLastHoverRigBtn = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    HideMapPreview();
    ReleaseGalleryThumbnails();
    if (Rig != None)
    {
        Rig.bTriggerArmed = False;
        Rig.bUseArmed = False;
        Rig.bGripArmed = False;
        Rig.bGripPrevious = True;
        Rig.bReloadArmed = False;
        Rig.bReloadPrevious = True;
    }
}

function vector RowWorldCenter(int Row)
{
    local vector Front, Right, Up;
    local float U, VNorm, HeightM;
    if (Rig == None) return Location;
    U = Rig.Tracking.UnitsPerMetre;
    HeightM = 0.94;
    GetAxes(Rotation, Front, Right, Up);
    VNorm = (210.0 + float(Row) * 108.0 + 44.0) / 1024.0;
    return Location + Up * ((0.5 - VNorm) * HeightM * U);
}

function int HitTestFingerRow(vector FingerPos, vector Front, vector Right, vector Up, float Units, out float OutAbsDist, out float OutU)
{
    local float PlaneDist, U, V;
    OutU = 0.5;
    PlaneDist = (FingerPos - Location) dot Front;
    OutAbsDist = Abs(PlaneDist);
    if (OutAbsDist >= 0.095 * Units) return -1;
    U = 0.5 - ((FingerPos - Location) dot Right) / (1.109 * Units);
    V = 0.5 - ((FingerPos - Location) dot Up) / (0.94 * Units);
    OutU = U;
    if (U >= 0.04 && U <= 0.96 && V * 1024 >= 210 && V * 1024 < 966 && int(V * 1024 - 210) % 108 < 88)
        return int((V * 1024 - 210) / 108);
    return -1;
}

function Snapshot()
{
    local string Combined;
    local int I;
    if (Surface == None) return;
    if (bCheatsTab)
    {
        TitleLine = "TESTING CHEATS & RANGE";
        if (Level.NetMode != NM_Standalone)
        {
            HintLine = "CHEATS ARE AVAILABLE IN SOLO / STANDALONE ONLY";
            Rows[0] = "GOD MODE:  SOLO ONLY";
            Rows[1] = "INFINITE AMMO:  SOLO ONLY";
            Rows[2] = "INFINITE DOSH (50,000):  SOLO ONLY";
            Rows[3] = "ENEMIES IGNORE YOU:  SOLO ONLY";
            Rows[4] = "OPEN TRADER HERE:  SOLO ONLY";
            Rows[5] = "SPAWN SHOOTING TARGETS:  SOLO ONLY";
            Rows[6] = "<  BACK TO PAUSE MENU";
        }
        else
        {
            HintLine = "STANDALONE WEAPON TESTING & SANDBOX CHEATS";
            if (Rig != None && Rig.PC != None && Rig.PC.bGodMode) Rows[0] = "GOD MODE:  ON";
            else Rows[0] = "GOD MODE:  OFF";
            if (Rig != None && Rig.bCheatInfAmmo) Rows[1] = "INFINITE AMMO:  ON";
            else Rows[1] = "INFINITE AMMO:  OFF";
            if (Rig != None && Rig.bCheatInfDosh) Rows[2] = "INFINITE DOSH (50K):  ON";
            else Rows[2] = "INFINITE DOSH (50K):  OFF";
            if (Rig != None && Rig.bCheatGhost) Rows[3] = "ENEMIES IGNORE YOU:  ON";
            else Rows[3] = "ENEMIES IGNORE YOU:  OFF";
            Rows[4] = "OPEN TRADER HERE (ANYWHERE)";
            Rows[5] = "SPAWN SHOOTING RANGE TARGETS";
            Rows[6] = "<  BACK TO PAUSE MENU";
        }
    }
    else if (bSettingsTab)
    {
        if (SettingsPage == 0)
        {
            TitleLine = "VR SETTINGS  (1/4 CONTROLS)";
            HintLine = "CHANGES SAVE LIVE TO KFVRUser.ini";
            if (Rig != None && Rig.bCfgLeftHanded) Rows[0] = "DOMINANT HAND:  LEFT";
            else Rows[0] = "DOMINANT HAND:  RIGHT";
            if (Rig != None && Rig.bCfgSmoothTurn) Rows[1] = "TURN MODE:  SMOOTH";
            else Rows[1] = "TURN MODE:  SNAP";
            if (Rig != None && Rig.bCfgSmoothTurn) Rows[2] = "SMOOTH SPEED:  " $ int(Rig.CfgSmoothSpeed) $ " DEG/S";
            else if (Rig != None) Rows[2] = "SNAP ANGLE:  " $ int(Rig.CfgSnapDegrees) $ " DEG";
            else Rows[2] = "SNAP ANGLE:  30 DEG";
            if (Rig != None && !Rig.bCfgHeadMove) Rows[3] = "MOVE DIRECTION:  BODY";
            else Rows[3] = "MOVE DIRECTION:  HEAD (HMD)";
            if (Rig != None && Rig.bCfgSwapSticks) Rows[4] = "SWAP STICKS:  ON";
            else Rows[4] = "SWAP STICKS:  OFF";
            Rows[5] = "OPTICS & HUD (2/4)  >";
            Rows[6] = "<  BACK TO MENU";
        }
        else if (SettingsPage == 1)
        {
            TitleLine = "OPTICS & HUD  (2/4)";
            HintLine = "SCOPE SMOOTHING, FLOATING HUD & WHEEL SLOW-MO";
            if (Rig != None && !Rig.bCfgHoloSights) Rows[0] = "HOLO SIGHTS:  OFF (STOCK DECAL)";
            else Rows[0] = "HOLO SIGHTS:  ON (COLLIMATED 3D)";
            if (Rig != None && Rig.bCfgScopeSmoothing) Rows[1] = "SCOPE VIEW SMOOTHING:  ON";
            else Rows[1] = "SCOPE VIEW SMOOTHING:  OFF";
            if (Rig != None && Rig.EffectiveVisorSize() > 0)
            {
                if (Rig.bCfgVisorSimplified) Rows[2] = "VISOR HUD:  " $ class'KFVRWeaponRig'.static.VisorSizeLabel(Rig.EffectiveVisorSize()) $ " SIMP";
                else Rows[2] = "VISOR HUD:  " $ class'KFVRWeaponRig'.static.VisorSizeLabel(Rig.EffectiveVisorSize());
            }
            else Rows[2] = "VISOR HUD:  OFF (WRIST PDA)";
            if (Rig != None && Rig.bCfgWheelSlowMo) Rows[3] = "WHEEL ZED-TIME (SOLO):  ON";
            else Rows[3] = "WHEEL ZED-TIME (SOLO):  OFF";
            if (Rig != None && Rig.bCfgHideBileBlood) Rows[4] = "BILE & BLOOD FX:  HIDDEN";
            else Rows[4] = "BILE & BLOOD FX:  STOCK";
            Rows[5] = "BODY & CHARACTER (3/4)  >";
            Rows[6] = "<  CONTROLS (1/4)";
        }
        else if (SettingsPage == 2)
        {
            TitleLine = "BODY & CHARACTER  (3/4)";
            HintLine = "FULL BODY, HALF-FOREARMS, SURVIVOR & HEIGHT";
            if (Rig != None && Rig.bCfgFullBodyIK) Rows[0] = "BODY MODE:  FULL BODY IK";
            else if (Rig != None && Rig.bCfgShowForearms) Rows[0] = "BODY MODE:  HANDS + FOREARMS";
            else Rows[0] = "BODY MODE:  HANDS ONLY";
            Rows[1] = "CHARACTER:  " $ CurrentCharacterLabel();
            if (Rig != None && Rig.bCfgSeatedMode) Rows[2] = "POSTURE:  SEATED (+35cm)";
            else Rows[2] = "POSTURE:  STANDING";
            if (Rig != None) Rows[3] = "CALIBRATE HEIGHT:  " $ int(Rig.CfgHeightOffsetM * 100.0) $ " cm";
            else Rows[3] = "CALIBRATE HEIGHT";
            if (Rig != None && Rig.CfgVignetteLevel == 1) Rows[4] = "COMFORT VIGNETTE:  LOW";
            else if (Rig != None && Rig.CfgVignetteLevel >= 2) Rows[4] = "COMFORT VIGNETTE:  HIGH";
            else Rows[4] = "COMFORT VIGNETTE:  OFF";
            Rows[5] = "RELOADS & HOLSTERS (4/4)  >";
            Rows[6] = "<  OPTICS & HUD (2/4)";
        }
        else
        {
            TitleLine = "RELOADS & HOLSTERS  (4/4)";
            HintLine = "KFVR " $ class'KFVRBodyReplica'.static.GetModVersion() $ "  |  GRAB & DRAG HOLSTERS IN VR";
            if (Rig != None && Rig.bPhysicalReloadDefault && Rig.bCfgSingleRoundReload)
                Rows[0] = "RELOAD MODE:  REALISTIC (1-BY-1 CHAIN)";
            else if (Rig != None && Rig.bPhysicalReloadDefault)
                Rows[0] = "RELOAD MODE:  PHYSICAL (STANDARD)";
            else
                Rows[0] = "RELOAD MODE:  BUTTON ONLY";
            if (Rig != None && Rig.bRigEditMode) Rows[1] = "3D RIG MANNEQUIN:  ACTIVE";
            else Rows[1] = "CUSTOMIZE RIG (3D MANNEQUIN)";
            Rows[2] = "RESET HOLSTERS & HEIGHT";
            if (Rig != None && Rig.bCfgDualAutoReload) Rows[3] = "DUAL PISTOL RELOAD:  CLASSIC (AUTO)";
            else Rows[3] = "DUAL PISTOL RELOAD:  MANUAL (POUCH+RACK)";
            if (Rig != None && Rig.bCfgRigDisabled) Rows[4] = "BODY RIG:  OFF (WHEEL + FRAG/MAG)";
            else Rows[4] = "BODY RIG:  ON (FULL HOLSTERS)";
            Rows[5] = "<  BODY & CHARACTER (3/4)";
            Rows[6] = "<  BACK TO MENU";
        }
    }
    else if (bMapGalleryTab)
    {
        EnsureGalleryThumbsForPage(MapGalleryPage);
        TitleLine = "MAP GALLERY  (PAGE " $ (MapGalleryPage + 1) $ "/" $ ((TotalMapCount() + 8) / 9) $ ")";
        if (HoverGalleryTile >= 0 && (MapGalleryPage * 9 + HoverGalleryTile) < TotalMapCount())
            HintLine = "CLICK TO SELECT:  " $ MapAt(MapGalleryPage * 9 + HoverGalleryTile);
        else
            HintLine = "CURRENT: " $ MapAt(MapIndex) $ "  |  POINT & TRIGGER ON ANY MAP";
    }
    else if (bSafeRoomMode || bDeployTab)
    {
        if (bSafeRoomMode) TitleLine = "SAFE ROOM";
        else TitleLine = "DEPLOY NEW MATCH";
        HintLine = "CLICK MAP FOR THUMBNAIL GALLERY  |  POINT + TRIGGER";

        Rows[0] = "MAP:  " $ MapAt(MapIndex) $ "  [GALLERY >]";
        Rows[1] = "DIFFICULTY:  " $ DifficultyNameAt(DiffIndex);
        Rows[2] = "MODE:  " $ ModeNameAt(ModeIndex);
        Rows[3] = "PERK:  " $ PerkNameAt(MenuPerkIndex);
        if (bSafeRoomMode)
        {
            if (Rig != None && Rig.bCfgFullBodyIK) Rows[4] = "VR SETTINGS:  FULL BODY";
            else Rows[4] = "VR SETTINGS:  HANDS";
            Rows[5] = "DEPLOY MATCH";
            Rows[6] = "FIRING RANGE (TRADER + 50K)";
        }
        else
        {
            Rows[4] = "TESTING CHEATS & RANGE  >";
            Rows[5] = "DEPLOY MATCH";
            Rows[6] = "<  BACK TO PAUSE MENU";
        }
    }
    else
    {
        if (bSoloPaused) TitleLine = "PAUSE MENU  [PAUSED]";
        else TitleLine = "PAUSE MENU";
        HintLine = "LEFT MENU / B TO CLOSE  |  WALK AWAY TO AUTO-CLOSE";
        Rows[0] = "RESUME MATCH";
        Rows[1] = "TESTING CHEATS & RANGE  >";
        if (Level.NetMode == NM_Standalone) Rows[2] = "OPEN TRADER HERE";
        else Rows[2] = "OPEN TRADER (SOLO ONLY)";
        if (Rig != None && Rig.bCfgFullBodyIK) Rows[3] = "VR SETTINGS:  FULL BODY";
        else if (Rig != None && Rig.bCfgShowForearms) Rows[3] = "VR SETTINGS:  FOREARMS";
        else Rows[3] = "VR SETTINGS:  HANDS";
        Rows[4] = "PERK:  " $ PerkNameAt(MenuPerkIndex);
        if (Level.NetMode == NM_Standalone) Rows[5] = "FIRING RANGE (TRADER + 50K)";
        else Rows[5] = "FIRING RANGE (SOLO ONLY)";
        Rows[6] = "CHANGE MAP / NEW MATCH  >";
    }

    Combined = TitleLine $ "|" $ HintLine $ "|" $ bSettingsTab $ "|" $ bCheatsTab $ "|" $ bDeployTab $ "|" $ bMapGalleryTab $ "|" $ MapGalleryPage $ "|" $ HoverGalleryTile $ "|" $ HoverGalleryNav $ "|" $ MapIndex $ "|" $ SettingsPage $ "|" $ HoverRow $ "|" $ bHoverRigBtn $ "|" $ int(CursorU * 1024) $ "|" $ int(CursorV * 1024);
    for (I = 0; I < 7; I++) Combined = Combined $ "|" $ Rows[I];
    if (Combined != PreviousText) { PreviousText = Combined; Surface.Revision++; TextureUpdates++; }
}

function ExecuteRow(int Row)
{
    local KFPlayerController KFPC;
    local string Url;
    if (Rig == None || Rig.PC == None || Row < 0 || Row > 6) return;

    if (bCheatsTab)
    {
        if (Row == 6)
        {
            bCheatsTab = False;
            PulseDominant(0.24, 18);
            Snapshot();
            return;
        }
        if (Level.NetMode != NM_Standalone)
        {
            PulseDominant(0.12, 12);
            return;
        }
        if (Row == 0) Rig.ToggleCheatGodMode();
        else if (Row == 1) Rig.ToggleCheatInfAmmo();
        else if (Row == 2) Rig.ToggleCheatInfDosh();
        else if (Row == 3) Rig.ToggleCheatGhost();
        else if (Row == 4)
        {
            CloseMenu();
            Rig.OpenTraderAnywhere();
            return;
        }
        else if (Row == 5)
        {
            CloseMenu();
            Rig.SpawnRangeTargetsNow();
            return;
        }
        PulseDominant(0.28, 22);
        Snapshot();
        return;
    }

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
            else if (Row == 4) Rig.bCfgSwapSticks = !Rig.bCfgSwapSticks;
            else if (Row == 5) SettingsPage = 1;
            else if (Row == 6) { bSettingsTab = False; SettingsPage = 0; }
        }
        else if (SettingsPage == 1)
        {
            if (Row == 0) Rig.bCfgHoloSights = !Rig.bCfgHoloSights;
            else if (Row == 1) Rig.bCfgScopeSmoothing = !Rig.bCfgScopeSmoothing;
            else if (Row == 2) Rig.CycleVisorSize();
            else if (Row == 3) Rig.bCfgWheelSlowMo = !Rig.bCfgWheelSlowMo;
            else if (Row == 4) Rig.bCfgHideBileBlood = !Rig.bCfgHideBileBlood;
            else if (Row == 5) SettingsPage = 2;
            else if (Row == 6) SettingsPage = 0;
        }
        else if (SettingsPage == 2)
        {
            if (Row == 0)
            {
                // Cycle: Hands + Forearms -> Full Body IK -> Hands Only -> Hands + Forearms
                if (Rig.bCfgFullBodyIK)
                {
                    Rig.bCfgFullBodyIK = False;
                    Rig.bCfgShowForearms = False;
                }
                else if (Rig.bCfgShowForearms)
                {
                    Rig.bCfgFullBodyIK = True;
                }
                else
                {
                    Rig.bCfgFullBodyIK = False;
                    Rig.bCfgShowForearms = True;
                }
            }
            else if (Row == 1) CycleCharacter();
            else if (Row == 2) Rig.bCfgSeatedMode = !Rig.bCfgSeatedMode;
            else if (Row == 3) { Rig.CalibrateHeightNow(); Rig.PulseLeft(0.32, 24); }
            else if (Row == 4) Rig.CfgVignetteLevel = (Rig.CfgVignetteLevel + 1) % 3;
            else if (Row == 5) SettingsPage = 3;
            else if (Row == 6) SettingsPage = 1;
        }
        else
        {
            if (Row == 0)
            {
                // Cycle: Standard Physical -> Realistic 1-by-1 Chain -> Button Only
                if (Rig.bPhysicalReloadDefault && !Rig.bCfgSingleRoundReload)
                {
                    Rig.bCfgSingleRoundReload = True;
                }
                else if (Rig.bPhysicalReloadDefault && Rig.bCfgSingleRoundReload)
                {
                    Rig.bPhysicalReloadDefault = False;
                    Rig.bCfgSingleRoundReload = False;
                }
                else
                {
                    Rig.bPhysicalReloadDefault = True;
                    Rig.bCfgSingleRoundReload = False;
                }
            }
            else if (Row == 1)
            {
                if (bSafeRoomMode) Rig.bReturnToMenuAfterRigEdit = True;
                CloseMenu();
                Rig.ToggleRigEditMode();
                return;
            }
            else if (Row == 2)
            {
                Rig.CfgHeightOffsetM = 0.0;
                Rig.ResetHolsterPositions();
                Rig.PulseLeft(0.28, 20);
            }
            else if (Row == 3)
            {
                Rig.bCfgDualAutoReload = !Rig.bCfgDualAutoReload;
            }
            else if (Row == 4)
            {
                Rig.bCfgRigDisabled = !Rig.bCfgRigDisabled;
            }
            else if (Row == 5) SettingsPage = 2;
            else if (Row == 6) { bSettingsTab = False; SettingsPage = 0; }
        }
        Rig.PublishLiveSettings();
        Rig.SaveConfig();
        PulseDominant(0.26, 20);
        Snapshot();
        return;
    }

    if (bSafeRoomMode || bDeployTab)
    {
        if (Row == 0)
        {
            bMapGalleryTab = True;
            MapGalleryPage = Clamp(MapIndex / 9, 0, (TotalMapCount() - 1) / 9);
            HoverGalleryTile = -1;
            HoverGalleryNav = -1;
            EnsureGalleryThumbsForPage(MapGalleryPage);
        }
        else if (Row == 1) DiffIndex = (DiffIndex + 1) % 5;
        else if (Row == 2) ModeIndex = (ModeIndex + 1) % 3;
        else if (Row == 3)
        {
            MenuPerkIndex = (MenuPerkIndex + 1) % 7;
            KFPC = KFPlayerController(Rig.PC);
            if (KFPC != None) KFPC.SelectVeterancy(PerkClassAt(MenuPerkIndex));
        }
        else if (Row == 4)
        {
            if (bSafeRoomMode)
            {
                if (bHoverRigBtn)
                {
                    Rig.bReturnToMenuAfterRigEdit = True;
                    CloseMenu();
                    if (!Rig.bRigEditMode) Rig.ToggleRigEditMode();
                    return;
                }
                bSettingsTab = True;
            }
            else { bDeployTab = False; bCheatsTab = True; }
        }
        else if (Row == 5)
        {
            Url = BuildDeployUrl(MapIndex, DiffIndex, ModeIndex, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault);
            CloseMenu();
            // Evict cached Safe Room D3D9 textures/lightmaps before loading a large match map
            // to maximize 32-bit virtual address headroom on big maps like KF-Departed & KF-Farm!
            Rig.PC.ConsoleCommand("FLUSH");
            // TRAVEL_Absolute clears any leftover safe-room/sandbox URL flags and defers travel safely out of Tick.
            Rig.PC.ClientTravel(Url, TRAVEL_Absolute, False);
            return;
        }
        else if (Row == 6)
        {
            if (bSafeRoomMode)
            {
                CloseMenu();
                Rig.TeleportToFiringRange();
                return;
            }
            bDeployTab = False;
        }
        PulseDominant(0.28, 22);
        Snapshot();
        return;
    }

    // In-Game Pause Menu actions
    if (Row == 0)
    {
        CloseMenu();
        return;
    }
    else if (Row == 1)
    {
        bCheatsTab = True;
    }
    else if (Row == 2)
    {
        if (Level.NetMode == NM_Standalone)
        {
            CloseMenu();
            Rig.OpenTraderAnywhere();
            return;
        }
    }
    else if (Row == 3)
    {
        bSettingsTab = True;
    }
    else if (Row == 4)
    {
        MenuPerkIndex = (MenuPerkIndex + 1) % 7;
        KFPC = KFPlayerController(Rig.PC);
        if (KFPC != None) KFPC.SelectVeterancy(PerkClassAt(MenuPerkIndex));
    }
    else if (Row == 5)
    {
        if (Level.NetMode == NM_Standalone)
        {
            CloseMenu();
            Rig.TeleportToFiringRange();
            return;
        }
    }
    else if (Row == 6)
    {
        bDeployTab = True;
    }
    PulseDominant(0.28, 22);
    Snapshot();
}

simulated function UpdateDisplay()
{
    local vector Front, Right, Up, Ray, Hit, Origin, FingerR, FingerL, BeamFwd, BeamUp, BeamNormal, BeamScale, ToEye;
    local float Den, T, U, V, BestD, D, Units, CandU, BestPokeU;
    local bool Down, CloseDown, Poked;
    local int PokeRow, RowCand;

    if (!bOpen) { bHidden = True; if (PointerBeam != None) PointerBeam.bHidden = True; return; }
    if (Rig == None || Rig.PC == None || Surface == None || (!Rig.bTracking && (Rig.Tracking.Flags & 64) == 0) || Level.TimeSeconds - Rig.LastInputTime > 0.1)
    { SuspendVisuals(); return; }
    // Re-show console cleanly after taking headset off and putting it back on!
    if (bHidden)
    {
        bHidden = False;
        bPokeLatchedMenu = False; bSelectArmed = False;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    if (Units < 1.0) return;

    // Auto-close the in-game menu if the player walks away (> 2.4 m) so it never gets stranded behind you!
    if (ShouldAutoCloseWalkAway(VSize(Rig.Tracking.HeadPosition - Location) / Units, bSafeRoomMode))
    {
        CloseMenu();
        return;
    }

    // Re-assert Solo freeze-pause so ZED-time end or wave ticks never unfreeze mid-pause.
    if (bSoloPaused && Level.NetMode == NM_Standalone && !bSafeRoomMode)
        Level.TimeDilation = 0.001;

    GetAxes(Rotation, Front, Right, Up);
    HoverRow = -1; bHoverRigBtn = False; HoverGalleryTile = -1; HoverGalleryNav = -1; CursorU = -1; CursorV = -1;
    PokeRow = -1; Poked = False; BestPokeU = 0.25;
    BestD = 0.095 * Units;

    // If the dominant hand laser is currently clicking the Wrist PDA, yield laser input to the wrist!
    if (Rig.StatusDisplay != None && Rig.StatusDisplay.bLaserHoverPad)
    {
        if (PointerBeam != None) PointerBeam.bHidden = True;
        RefreshMapPreview();
        Snapshot();
        return;
    }

    // 1. Direct tactile finger poke with either hand anywhere across a button bar (non-gallery views)
    if (!bMapGalleryTab)
    {
        if ((Rig.Tracking.Flags & 2) != 0)
        {
            FingerR = Rig.Tracking.RightPosition + vector(Rig.Tracking.RightRotation) * (0.06 * Units);
            RowCand = HitTestFingerRow(FingerR, Front, Right, Up, Units, D, CandU);
            if (RowCand >= 0 && D < BestD) { BestD = D; PokeRow = RowCand; BestPokeU = CandU; }
        }
        if ((Rig.Tracking.Flags & 1) != 0)
        {
            FingerL = Rig.Tracking.LeftPosition + vector(Rig.Tracking.LeftRotation) * (0.06 * Units);
            RowCand = HitTestFingerRow(FingerL, Front, Right, Up, Units, D, CandU);
            if (RowCand >= 0 && D < BestD) { BestD = D; PokeRow = RowCand; BestPokeU = CandU; }
        }
        if (PokeRow >= 0)
        {
            HoverRow = PokeRow;
            if (bSafeRoomMode && !bSettingsTab && !bCheatsTab && PokeRow == 4 && BestPokeU >= 0.50)
                bHoverRigBtn = True;
            if (BestD < 0.055 * Units) Poked = True;
        }
        else
        {
            bPokeLatchedMenu = False;
        }
    }
    else
    {
        bPokeLatchedMenu = False;
    }

    // 2. Horzine laser pointer aiming from dominant hand (comfortable at 1.38m!)
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (HoverRow < 0 && Rig.DominantTracked())
    {
        Origin = Rig.DominantHandPosition();
        Ray = vector(Rig.DominantHandRotation());
        Den = Ray dot Front;
        if (Den < -0.01)
        {
            T = ((Location - Origin) dot Front) / Den;
            if (T > 0 && T < 3.5 * Units)
            {
                Hit = Origin + Ray * T;
                U = 0.5 - ((Hit - Location) dot Right) / (1.109 * Units);
                V = 0.5 - ((Hit - Location) dot Up) / (0.94 * Units);
                if (U >= 0 && U <= 1 && V >= 0 && V <= 1)
                {
                    CursorU = U; CursorV = V;
                    if (bMapGalleryTab)
                    {
                        HoverGalleryTile = GalleryTileAtUV(U, V);
                        HoverGalleryNav = GalleryNavAtUV(U, V);
                        if (HoverGalleryTile >= 0) HoverRow = 100 + HoverGalleryTile;
                        else if (HoverGalleryNav >= 0) HoverRow = 200 + HoverGalleryNav;
                    }
                    else if (U >= 0.04 && U <= 0.96 && V * 1024 >= 210 && V * 1024 < 966 && int(V * 1024 - 210) % 108 < 88)
                    {
                        HoverRow = int((V * 1024 - 210) / 108);
                        if (bSafeRoomMode && !bSettingsTab && !bCheatsTab && HoverRow == 4 && U >= 0.50)
                            bHoverRigBtn = True;
                    }

                    // Render crisp 3D Horzine crimson pointer ray billboarded around Ray toward HMD
                    if (PointerBeam != None && !PointerBeam.bDeleteMe && T > 1.0)
                    {
                        BeamFwd = Normal(Hit - Origin);
                        ToEye = Normal(Rig.Tracking.HeadPosition - (Origin + Hit) * 0.5);
                        BeamUp = Normal(ToEye cross BeamFwd);
                        if (VSize(BeamUp) < 0.1) BeamUp = Up;
                        BeamNormal = Normal(BeamFwd cross BeamUp);
                        PointerBeam.SetLocation((Origin + Hit) * 0.5);
                        PointerBeam.SetRotation(OrthoRotation(BeamNormal, BeamFwd, BeamUp));
                        PointerBeam.SetDrawScale(1.0);
                        BeamScale.X = 0.0025; BeamScale.Y = T / 100.0; BeamScale.Z = (0.004 * Units) / 50.0;
                        PointerBeam.SetDrawScale3D(BeamScale);
                        PointerBeam.bHidden = False;
                    }
                }
            }
        }
    }

    if ((HoverRow != LastHoverRow || bHoverRigBtn != bLastHoverRigBtn) && HoverRow >= 0) PulseDominant(0.12, 10);
    LastHoverRow = HoverRow;
    bLastHoverRigBtn = bHoverRigBtn;

    RefreshMapPreview();
    Snapshot();

    if (!bMapGalleryTab && Poked && !bPokeLatchedMenu)
    {
        bPokeLatchedMenu = True;
        ExecuteRow(PokeRow);
        return;
    }

    Down = Rig.DominantTrigger() > 0.75 || Rig.DominantGrip() > 0.75;
    CloseDown = (Rig.Tracking.Flags & 32) != 0;
    if (!Down) bSelectArmed = True;
    if (!CloseDown) bCloseArmed = True;

    if (bCloseArmed && CloseDown && !bClosePrevious)
    {
        if (bMapGalleryTab) { bMapGalleryTab = False; bCloseArmed = False; PulseDominant(0.20, 14); Snapshot(); }
        else CloseMenu();
    }
    else if (bSelectArmed && Down && !bSelectPrevious)
    {
        if (bMapGalleryTab)
        {
            if (HoverGalleryTile >= 0 && (MapGalleryPage * 9 + HoverGalleryTile) < TotalMapCount())
            {
                MapIndex = MapGalleryPage * 9 + HoverGalleryTile;
                bMapGalleryTab = False;
                bSelectArmed = False;
                PulseDominant(0.28, 22);
                RefreshMapPreview();
                Snapshot();
            }
            else if (HoverGalleryNav == 0)
            {
                MapGalleryPage = (MapGalleryPage + ((TotalMapCount() + 8) / 9) - 1) % ((TotalMapCount() + 8) / 9);
                EnsureGalleryThumbsForPage(MapGalleryPage);
                bSelectArmed = False;
                PulseDominant(0.20, 14);
                Snapshot();
            }
            else if (HoverGalleryNav == 1)
            {
                MapGalleryPage = (MapGalleryPage + 1) % ((TotalMapCount() + 8) / 9);
                EnsureGalleryThumbsForPage(MapGalleryPage);
                bSelectArmed = False;
                PulseDominant(0.20, 14);
                Snapshot();
            }
            else if (HoverGalleryNav == 2)
            {
                bMapGalleryTab = False;
                bSelectArmed = False;
                PulseDominant(0.20, 14);
                Snapshot();
            }
        }
        else if (HoverRow >= 0)
        {
            ExecuteRow(HoverRow);
            bSelectArmed = False;
        }
    }
    bSelectPrevious = Down; bClosePrevious = CloseDown;
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local int I, YPos, SplitPos, Col, Row, TileX, TileY, Idx, Pages;
    local color Ink, ValInk, Fill, Accent, RowBorder, GoldCol;
    local Material Thumb;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;
    GoldCol = MakeColor(255, 214, 110);

    if (bMapGalleryTab)
    {
        DrawClassicKFPanel(Tex, 1024, 1024, 146);
        DrawFittedText(Tex, 44, 20, 936, 26, "KILLING FLOOR 1  //  VISUAL MAP SELECT", SmallFont, MakeColor(196, 152, 152));
        DrawFittedText(Tex, 44, 50, 936, 48, TitleLine, TitleFont, MakeColor(244, 52, 54));
        DrawFittedText(Tex, 44, 102, 936, 34, HintLine, TextFont, GoldCol);

        for (I = 0; I < 9; I++)
        {
            Idx = MapGalleryPage * 9 + I;
            if (Idx >= TotalMapCount()) continue;
            Col = I % 3;
            Row = I / 3;
            TileX = 36 + Col * 326;
            TileY = 162 + Row * 242;

            RowBorder = MakeColor(118, 22, 26);
            Fill = MakeColor(24, 16, 18);
            Ink = MakeColor(232, 232, 236);
            if (Idx == MapIndex)
            {
                RowBorder = MakeColor(62, 218, 132);
                Fill = MakeColor(18, 56, 34);
                Ink = MakeColor(242, 255, 246);
            }
            if (HoverGalleryTile == I)
            {
                RowBorder = GoldCol;
                Fill = MakeColor(148, 24, 28);
                Ink = MakeColor(255, 255, 255);
            }

            Tex.DrawTile(TileX, TileY, 300, 228, 0, 0, 1, 1, White, RowBorder);
            Tex.DrawTile(TileX + 4, TileY + 4, 292, 220, 0, 0, 1, 1, White, Fill);

            Thumb = MapThumbnails[Idx];
            if (Thumb != None && Thumb.MaterialUSize() > 0 && Thumb.MaterialVSize() > 0)
                Tex.DrawTile(TileX + 6, TileY + 6, 288, 170, 0, 0, Thumb.MaterialUSize(), Thumb.MaterialVSize(), Thumb, MakeColor(255, 255, 255));
            else
            {
                Tex.DrawTile(TileX + 6, TileY + 6, 288, 170, 0, 0, 1, 1, White, MakeColor(18, 14, 16));
                DrawFittedText(Tex, TileX + 16, TileY + 62, 268, 56, MapAt(Idx), KFBodyFont, MakeColor(170, 130, 130), True);
            }
            if (Idx == MapIndex)
            {
                Tex.DrawTile(TileX + 6, TileY + 6, 126, 26, 0, 0, 1, 1, White, MakeColor(20, 108, 58));
                DrawFittedText(Tex, TileX + 10, TileY + 6, 118, 26, "SELECTED", TinyFont, MakeColor(255, 255, 255), True);
            }
            DrawFittedText(Tex, TileX + 10, TileY + 180, 280, 42, MapAt(Idx), SmallFont, Ink, True);
        }

        // Bottom 3 navigation buttons: < PREV PAGE | PAGE X/3 > | < BACK
        Pages = (TotalMapCount() + 8) / 9;
        Fill = MakeColor(22, 16, 17); RowBorder = MakeColor(118, 22, 26); Ink = MakeColor(232, 236, 240);
        if (HoverGalleryNav == 0) { Fill = MakeColor(148, 24, 28); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(36, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(39, 897, 294, 82, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 48, 897, 276, 82, "< PREV PAGE", KFBodyFont, Ink, True);

        Fill = MakeColor(22, 16, 17); RowBorder = MakeColor(118, 22, 26); Ink = MakeColor(232, 236, 240);
        if (HoverGalleryNav == 1) { Fill = MakeColor(148, 24, 28); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(362, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(365, 897, 294, 82, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 374, 897, 276, 82, "PAGE " $ (MapGalleryPage + 1) $ "/" $ Pages $ " >", KFBodyFont, Ink, True);

        Fill = MakeColor(52, 18, 20); RowBorder = MakeColor(178, 36, 40); Ink = MakeColor(255, 228, 228);
        if (HoverGalleryNav == 2) { Fill = MakeColor(178, 32, 36); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(688, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(691, 897, 294, 82, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 700, 897, 276, 82, "< BACK", KFBodyFont, Ink, True);

        if (CursorU >= 0)
        {
            Tex.DrawTile(CursorU * 1024 - 14, CursorV * 1024 - 2, 28, 4, 0, 0, 1, 1, White, MakeColor(255, 65, 65));
            Tex.DrawTile(CursorU * 1024 - 2, CursorV * 1024 - 14, 4, 28, 0, 0, 1, 1, White, MakeColor(255, 65, 65));
            Tex.DrawTile(CursorU * 1024 - 4, CursorV * 1024 - 4, 8, 8, 0, 0, 1, 1, White, MakeColor(255, 240, 160));
        }
        return;
    }

    // Classic Killing Floor 1 flatscreen red-bordered menu aesthetic
    DrawClassicKFPanel(Tex, 1024, 1024, 178);

    // Crisp auto-fitted classic KF1 header
    DrawFittedText(Tex, 48, 24, 928, 28, "KILLING FLOOR 1  //  NATIVE VR", SmallFont, MakeColor(196, 152, 152));
    DrawFittedText(Tex, 48, 56, 928, 60, TitleLine, TitleFont, MakeColor(244, 52, 54));
    DrawFittedText(Tex, 48, 124, 928, 38, HintLine, TextFont, MakeColor(208, 198, 198));

    for (I = 0; I < 7; I++)
    {
        YPos = 210 + I * 108;
        Fill = MakeColor(22, 16, 17);
        RowBorder = MakeColor(118, 22, 26);
        Accent = MakeColor(168, 26, 30);
        Ink = MakeColor(218, 214, 216);
        ValInk = MakeColor(255, 244, 232);

        if ((!bSettingsTab && !bCheatsTab && (bSafeRoomMode || bDeployTab) && I == 5)
            || (!bSettingsTab && !bCheatsTab && !bSafeRoomMode && !bDeployTab && I == 0))
        {
            Fill = MakeColor(18, 58, 36);
            RowBorder = MakeColor(62, 186, 114);
            Accent = MakeColor(62, 218, 132);
            Ink = MakeColor(242, 255, 246);
        }
        else if ((!bSettingsTab && !bCheatsTab && bSafeRoomMode && I == 6)
            || (!bSettingsTab && !bCheatsTab && !bSafeRoomMode && !bDeployTab && (I == 1 || I == 5)))
        {
            Fill = MakeColor(54, 34, 14);
            RowBorder = MakeColor(196, 146, 48);
            Accent = MakeColor(245, 192, 62);
            Ink = MakeColor(255, 244, 214);
        }
        if (HoverRow == I)
        {
            Fill = MakeColor(148, 24, 28);
            RowBorder = MakeColor(255, 210, 110);
            Accent = MakeColor(255, 210, 110);
            Ink = MakeColor(255, 255, 255);
            ValInk = MakeColor(255, 238, 164);
            if ((!bSettingsTab && !bCheatsTab && (bSafeRoomMode || bDeployTab) && I == 5)
                || (!bSettingsTab && !bCheatsTab && !bSafeRoomMode && !bDeployTab && I == 0))
                Fill = MakeColor(32, 138, 84);
        }

        // Safe Room Row 4 split: [ VR SETTINGS > ]  |  [ 3D RIG EDITOR ] (1-click 3D Character Mannequin!)
        if (!bSettingsTab && !bCheatsTab && bSafeRoomMode && I == 4)
        {
            // Left half: VR SETTINGS >
            Fill = MakeColor(22, 16, 17); RowBorder = MakeColor(118, 22, 26); Accent = MakeColor(168, 26, 30); Ink = MakeColor(228, 224, 226);
            if (HoverRow == 4 && !bHoverRigBtn)
            {
                Fill = MakeColor(148, 24, 28); RowBorder = GoldCol; Accent = GoldCol; Ink = MakeColor(255, 255, 255);
            }
            Tex.DrawTile(38, YPos - 2, 460, 92, 0, 0, 1, 1, White, RowBorder);
            Tex.DrawTile(41, YPos + 1, 454, 86, 0, 0, 1, 1, White, Fill);
            Tex.DrawTile(41, YPos + 1, 12, 86, 0, 0, 1, 1, White, Accent);
            DrawFittedText(Tex, 62, YPos, 424, 88, "VR SETTINGS  >", KFBodyFont, Ink, True);

            // Right half: 3D RIG EDITOR (spawns rotatable life-size 3D character mannequin!)
            Fill = MakeColor(14, 34, 44); RowBorder = MakeColor(48, 178, 224); Accent = MakeColor(68, 214, 255); Ink = MakeColor(226, 248, 255);
            if (HoverRow == 4 && bHoverRigBtn)
            {
                Fill = MakeColor(18, 72, 98); RowBorder = GoldCol; Accent = GoldCol; Ink = MakeColor(255, 255, 255);
            }
            Tex.DrawTile(526, YPos - 2, 460, 92, 0, 0, 1, 1, White, RowBorder);
            Tex.DrawTile(529, YPos + 1, 454, 86, 0, 0, 1, 1, White, Fill);
            Tex.DrawTile(529, YPos + 1, 12, 86, 0, 0, 1, 1, White, Accent);
            DrawFittedText(Tex, 550, YPos, 424, 88, "3D RIG EDITOR", KFBodyFont, Ink, True);
            continue;
        }

        // Classic KF1 crimson-framed button bar
        Tex.DrawTile(38, YPos - 2, 948, 92, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(41, YPos + 1, 942, 86, 0, 0, 1, 1, White, Fill);
        Tex.DrawTile(41, YPos + 1, 14, 86, 0, 0, 1, 1, White, Accent);

        SplitPos = InStr(Rows[I], ":  ");
        if (SplitPos > 0)
        {
            DrawFittedText(Tex, 76, YPos, 400, 88, Left(Rows[I], SplitPos), KFBodyFont, Ink);
            DrawFittedText(Tex, 488, YPos, 472, 88, Mid(Rows[I], SplitPos + 3), KFBodyFont, ValInk, False, True);
        }
        else
        {
            DrawFittedText(Tex, 76, YPos, 884, 88, Rows[I], TitleFont, Ink, True);
        }
    }

    // Crisp Horzine crosshair reticle at pointer hit
    if (CursorU >= 0)
    {
        Tex.DrawTile(CursorU * 1024 - 14, CursorV * 1024 - 2, 28, 4, 0, 0, 1, 1, White, MakeColor(255, 65, 65));
        Tex.DrawTile(CursorU * 1024 - 2, CursorV * 1024 - 14, 4, 28, 0, 0, 1, 1, White, MakeColor(255, 65, 65));
        Tex.DrawTile(CursorU * 1024 - 4, CursorV * 1024 - 4, 8, 8, 0, 0, 1, 1, White, MakeColor(255, 240, 160));
    }
}

simulated function Destroyed()
{
    local int I;
    CloseMenu();
    for (I = 0; I < 27; I++) MapThumbnails[I] = None;
    if (PointerBeam != None) { PointerBeam.Skins[0] = None; PointerBeam.Destroy(); PointerBeam = None; }
    if (MapPreviewScreen != None) { MapPreviewScreen.Skins[0] = None; MapPreviewScreen.Destroy(); MapPreviewScreen = None; }
    if (MapPreviewFrame != None) { MapPreviewFrame.Skins[0] = None; MapPreviewFrame.Destroy(); MapPreviewFrame = None; }
    if (MapPreviewHeader != None) { MapPreviewHeader.Skins[0] = None; MapPreviewHeader.Destroy(); MapPreviewHeader = None; }
    if (BeamMaterial != None) { BeamMaterial.Material = None; BeamMaterial = None; }
    if (MapPreviewMat != None) { MapPreviewMat.Material = None; MapPreviewMat = None; }
    BeamColor = None; PreviewFrameColor = None; PreviewAccentColor = None; PreviewFallbackColor = None;
    Super.Destroyed();
}
