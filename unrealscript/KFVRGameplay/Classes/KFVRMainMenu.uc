// Immersive 3D Killing Floor 1 VR Main Menu, Unified Match Lobby (Solo & Co-op),
// Join Multiplayer Terminal, and Categorized Scrollable VR Options Board.
// Classic Horzine crimson-bordered aesthetic within comfortable arm's reach:
// interact with either hand's laser pointer + Trigger, direct finger poke, or thumbstick scroll.
class KFVRMainMenu extends KFVRStatusDisplay;

const SCR_MAIN         = 0;
const SCR_LOBBY        = 1;
const SCR_JOIN         = 2;
const SCR_OPTIONS_HUB  = 3;
const SCR_OPTIONS_LIST = 4;
const SCR_MAP_GALLERY  = 5;
const SCR_PAUSE        = 6;
const SCR_CHEATS       = 7;
const SCR_CHAR_GALLERY = 8;

const OPTIONS_VISIBLE_ROWS = 5;
const GALLERY_VISIBLE_ROWS = 3;
const GALLERY_COLS         = 3;

var int ActiveScreen, OptionsReturnScreen, LobbyReturnScreen, CharReturnScreen;
var int OptionsCategory, OptionsScroll;
var bool bOpen, bSafeRoomMode, bSoloPaused, bNeedsRecenterOnWake;
var bool bLobbyHostMode, bLobbyReady;
var float LobbyCountdown, SavedTimeDilation, LastUpdateRealTime;
var int GameLengthIndex; // 0=Short (4), 1=Medium (7), 2=Long (10)

var bool bPokeLatchedMenu, bSelectArmed, bSelectPrevious, bCloseArmed, bClosePrevious;
var bool bStickUpPrev, bStickDownPrev;
var array<xUtil.PlayerRecord> CharRecords;
var int CharIndex, LoadedLobbyCharIndex;
var int HoverRow, LastHoverRow;
var bool bHoverRightHalf, bLastHoverRightHalf;
var int MapIndex, DiffIndex, ModeIndex, MenuPerkIndex;
var int MapGalleryPage, MapScrollRow, CharScrollRow;
var int HoverGalleryTile, HoverGalleryNav;
var float LobbyCharYawOffset, SpinDragStartRayYaw, SpinDragStartCharYaw;
var bool bSpinDraggingChar, bHoverLobbyChar;
var vector LobbyCharWorldPos;
var Material MapThumbnails[27];
var byte MapThumbLoaded[27];
var Material PerkIcons[7];
var byte PerkIconsLoaded;
var string JoinAddressEdit, JoinStatusNote;
var string TitleLine, HintLine;
var float CursorU, CursorV;
var KFVRHoloFrame PointerBeam, PointerDot, MapPreviewScreen, MapPreviewFrame, MapPreviewHeader;
var KFVRHoloFrame LobbyCharPreview, LobbyCharPedestal;
var Mesh LobbyCharMesh;
var ConstantColor BeamColor, DotColor, PreviewFrameColor, PreviewAccentColor, PreviewFallbackColor, PedestalColor;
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

static function string GameLengthNameAt(int Idx)
{
    Idx = Idx % 3; if (Idx < 0) Idx += 3;
    if (Idx == 0) return "SHORT (4 WAVES)";
    if (Idx == 1) return "MEDIUM (7 WAVES)";
    return "LONG (10 WAVES)";
}

static function string ModeNameAt(int Idx)
{
    Idx = Idx % 3; if (Idx < 0) Idx += 3;
    if (Idx == 0) return "SOLO MATCH";
    if (Idx == 1) return "HOST CO-OP (LISTEN)";
    return "FIRING RANGE (TRADER + 50K)";
}

static function string BuildDeployUrl(int MapIdx, int DiffIdx, int ModeIdx, bool bNativeHands, bool bPhysReloads, optional int LengthIdx)
{
    local string Url;
    ModeIdx = ModeIdx % 3; if (ModeIdx < 0) ModeIdx += 3;
    Url = MapAt(MapIdx) $ ".rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=" $ DifficultyValueAt(DiffIdx) $ "?KFVRMenu=0";
    if (LengthIdx >= 0 && LengthIdx <= 2) Url = Url $ "?GameLength=" $ LengthIdx;
    if (ModeIdx == 1) Url = Url $ "?Listen";
    if (ModeIdx == 2) Url = Url $ "?KFVRSandbox=1";
    else Url = Url $ "?KFVRSandbox=0";
    if (bNativeHands) Url = Url $ "?KFVRNativeHands=1";
    if (bPhysReloads) Url = Url $ "?KFVRPhysicalReloads=1";
    return Url;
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

static function string CategoryTitleAt(int Cat)
{
    if (Cat == 0) return "CONTROLS / LOCOMOTION";
    if (Cat == 1) return "WEAPONS / RELOADS / RIG";
    if (Cat == 2) return "HUD / OPTICS / DISPLAY";
    return "BODY / COMFORT / CHARACTER";
}

static function string CategorySubtitleAt(int Cat)
{
    if (Cat == 0) return "HANDEDNESS, SNAP/SMOOTH TURN, STICK MODE";
    if (Cat == 1) return "PHYSICAL RELOADS, DUAL PISTOLS, 3D RIG EDITOR";
    if (Cat == 2) return "VISOR HUD SIZE/STYLE, HOLO SIGHTS, SCOPES, PDA";
    return "FOREARMS / FULL BODY IK, HEIGHT, SEATED, VIGNETTE";
}

static function int CategoryItemCount(int Cat)
{
    if (Cat == 0) return 5;
    if (Cat == 1) return 6;
    if (Cat == 2) return 7;
    return 5;
}

static function int ClampScrollOffset(int Offset, int TotalItems, int VisibleRows)
{
    local int MaxOff;
    MaxOff = Max(0, TotalItems - VisibleRows);
    return Clamp(Offset, 0, MaxOff);
}

// Pure 3x3 scrollable gallery (Map Gallery & Character Portrait Gallery) hit-tester on the 1024x1024 board.
// Left grid occupies X=36..876 (3 columns x 266px, pitch 282px), Y=162..874 (3 rows x 226px, pitch 240px).
static function int GalleryTileAtUV(float U, float V)
{
    local float Px, Py;
    local int Col, Row;
    Px = U * 1024.0;
    Py = V * 1024.0;
    if (Px < 36.0 || Px >= 876.0 || Py < 162.0 || Py >= 874.0) return -1;
    Col = int((Px - 36.0) / 282.0);
    Row = int((Py - 162.0) / 240.0);
    if (Col < 0 || Col > 2 || Row < 0 || Row > 2) return -1;
    if ((Px - (36.0 + float(Col) * 282.0)) > 266.0) return -1;
    if ((Py - (162.0 + float(Row) * 240.0)) > 226.0) return -1;
    return Row * 3 + Col;
}

// Pure scrollable gallery navigation & right-edge scroll rail hit-tester:
//  0 = SCROLL UP (^), 1 = SCROLL DOWN (v), 2 = BACK/DONE, 3 = SCROLL TRACK JUMP
static function int GalleryNavAtUV(float U, float V)
{
    local float Px, Py;
    Px = U * 1024.0;
    Py = V * 1024.0;
    // Right-edge scroll rail (X=892..986, Y=162..868)
    if (Px >= 892.0 && Px <= 986.0)
    {
        if (Py >= 162.0 && Py <= 258.0) return 0; // UP ^
        if (Py >= 272.0 && Py <= 758.0) return 3; // TRACK JUMP
        if (Py >= 772.0 && Py <= 868.0) return 1; // DOWN v
        return -1;
    }
    // Bottom navigation bar (Y=894..982)
    if (Py < 894.0 || Py > 982.0 || Px < 36.0 || Px > 988.0) return -1;
    if (Px <= 336.0) return 0;                // SCROLL UP / PREV
    if (Px >= 362.0 && Px <= 662.0) return 1; // SCROLL DOWN / NEXT
    if (Px >= 688.0) return 2;                // BACK / DONE
    return -1;
}

static function int TotalGridRows(int TotalItems)
{
    if (TotalItems <= 0) return 0;
    return (TotalItems + GALLERY_COLS - 1) / GALLERY_COLS;
}

static function int ScrollRowFromTrackV(float V, int TotalItems)
{
    local float Py, Frac;
    local int MaxRow;
    MaxRow = Max(0, TotalGridRows(TotalItems) - GALLERY_VISIBLE_ROWS);
    if (MaxRow <= 0) return 0;
    Py = V * 1024.0;
    Frac = FClamp((Py - 272.0) / 486.0, 0.0, 1.0);
    return Clamp(int(Frac * float(MaxRow) + 0.5), 0, MaxRow);
}

static function float ShortestYawDeltaRad(float NewYawRad, float StartYawRad)
{
    local float D;
    D = NewYawRad - StartYawRad;
    while (D > 3.14159265) D -= 6.2831853;
    while (D < -3.14159265) D += 6.2831853;
    return D;
}

// Pure Unified Match Lobby hit-tester (single Map Select via Map Card on right, 4 clean rows on left):
//  0=DIFFICULTY (< / >), 1=MATCH LENGTH, 2=CHARACTER GALLERY (>), 3=CLASS/PERK (< / >),
//  5=MAP SELECT CARD (opens Map Gallery), 6=READY UP, 7=BACK, 8=OPTIONS, 9=3D RIG EDITOR,
//  10=SURVIVOR PORTRAIT CARD (also opens Character Gallery)
static function int LobbyWidgetAtUV(float U, float V, out byte RightSide)
{
    local float Px, Py;
    local int Row;
    RightSide = 0;
    Px = U * 1024.0;
    Py = V * 1024.0;
    // Bottom 3 navigation buttons (Y=858..958)
    if (Py >= 858.0 && Py <= 958.0)
    {
        if (Px >= 36.0 && Px <= 336.0) return 7;
        if (Px >= 362.0 && Px <= 662.0) return 8;
        if (Px >= 688.0 && Px <= 988.0) return 9;
        return -1;
    }
    // Left column: 4 clean setup rows (X=36..514, Y=374..838, pitch 116px, height 100px)
    if (Px >= 36.0 && Px <= 514.0 && Py >= 374.0 && Py < 838.0)
    {
        Row = int((Py - 374.0) / 116.0);
        if (Row >= 0 && Row <= 3 && (Py - (374.0 + float(Row) * 116.0)) <= 100.0)
        {
            if (Px >= 340.0) RightSide = 1;
            return Row;
        }
        return -1;
    }
    // Right column: Single Map Select card (Y=128..426), Survivor Portrait card (Y=444..682), Ready Up (Y=698..832)
    if (Px >= 534.0 && Px <= 988.0)
    {
        if (Py >= 128.0 && Py <= 426.0) return 5;
        if (Py >= 444.0 && Py <= 682.0) return 10;
        if (Py >= 698.0 && Py <= 832.0) return 6;
    }
    return -1;
}

// Pure Scrollable Options List hit-tester:
//  0..4 = visible option row, 10 = scroll UP (^), 11 = scroll DOWN (v),
//  20 = < CATEGORIES, 21 = < BACK TO MENU
static function int OptionsListHitAtUV(float U, float V)
{
    local float Px, Py;
    local int Row;
    Px = U * 1024.0;
    Py = V * 1024.0;
    // Bottom bar (Y=846..952)
    if (Py >= 846.0 && Py <= 952.0)
    {
        if (Px >= 38.0 && Px <= 496.0) return 20;
        if (Px >= 528.0 && Px <= 986.0) return 21;
        return -1;
    }
    // Right-edge scrollbar buttons (X=892..986)
    if (Px >= 892.0 && Px <= 986.0)
    {
        if (Py >= 204.0 && Py <= 300.0) return 10;
        if (Py >= 696.0 && Py <= 792.0) return 11;
        return -1;
    }
    // 5 visible scrollable rows (X=38..874, Y=204..794, pitch 120, height 104)
    if (Px >= 38.0 && Px <= 874.0 && Py >= 204.0 && Py < 804.0)
    {
        Row = int((Py - 204.0) / 120.0);
        if (Row >= 0 && Row < OPTIONS_VISIBLE_ROWS && (Py - (204.0 + float(Row) * 120.0)) <= 104.0)
            return Row;
    }
    return -1;
}

// Pure Join Multiplayer VR keypad hit-tester:
//  0..15 = 4x4 keypad keys, 20 = CONNECT NOW, 21 = < MAIN MENU
static function int JoinKeyAtUV(float U, float V)
{
    local float Px, Py;
    local int Col, Row;
    Px = U * 1024.0;
    Py = V * 1024.0;
    if (Py >= 780.0 && Py <= 882.0)
    {
        if (Px >= 44.0 && Px <= 586.0) return 20; // CONNECT
        if (Px >= 614.0 && Px <= 980.0) return 21; // BACK
        return -1;
    }
    if (Px >= 44.0 && Px < 980.0 && Py >= 306.0 && Py < 754.0)
    {
        Col = int((Px - 44.0) / 238.0);
        Row = int((Py - 306.0) / 114.0);
        if (Col >= 0 && Col <= 3 && Row >= 0 && Row <= 3
            && (Px - (44.0 + float(Col) * 238.0)) <= 220.0
            && (Py - (306.0 + float(Row) * 114.0)) <= 98.0)
            return Row * 4 + Col;
    }
    return -1;
}

static function string JoinKeyLabel(int KeyIdx)
{
    if (KeyIdx == 0) return "1";
    if (KeyIdx == 1) return "2";
    if (KeyIdx == 2) return "3";
    if (KeyIdx == 3) return "BKSP";
    if (KeyIdx == 4) return "4";
    if (KeyIdx == 5) return "5";
    if (KeyIdx == 6) return "6";
    if (KeyIdx == 7) return "CLEAR";
    if (KeyIdx == 8) return "7";
    if (KeyIdx == 9) return "8";
    if (KeyIdx == 10) return "9";
    if (KeyIdx == 11) return ":";
    if (KeyIdx == 12) return ".";
    if (KeyIdx == 13) return "0";
    if (KeyIdx == 14) return ":7777";
    return "LOCALHOST";
}

// Unwrap MaterialSequence / Modifier / Shader map preview materials down to their concrete
// Texture so ScriptedTexture.DrawTile gets valid USize/VSize on every KF1 map (e.g. KF-Offices)!
static function Material ResolveDrawableThumb(Material M)
{
    local int Depth;
    for (Depth = 0; Depth < 4 && M != None; Depth++)
    {
        if (M.MaterialUSize() > 0 && M.MaterialVSize() > 0) return M;
        if (MaterialSequence(M) != None && MaterialSequence(M).SequenceItems.Length > 0 && MaterialSequence(M).SequenceItems[0].Material != None)
            M = MaterialSequence(M).SequenceItems[0].Material;
        else if (Modifier(M) != None && Modifier(M).Material != None)
            M = Modifier(M).Material;
        else if (Shader(M) != None && Shader(M).Diffuse != None)
            M = Shader(M).Diffuse;
        else break;
    }
    return M;
}

function EnsureGalleryThumbsForScroll(int ScrollRow)
{
    local int I, Idx, StartIdx, EndIdx, MaxRow;
    local LevelSummary LS;
    MaxRow = Max(0, TotalGridRows(TotalMapCount()) - GALLERY_VISIBLE_ROWS);
    ScrollRow = Clamp(ScrollRow, 0, MaxRow);
    StartIdx = ScrollRow * GALLERY_COLS;
    EndIdx = StartIdx + 8;
    // Release off-screen thumbnails immediately to minimize 32-bit VA & UObject pressure
    for (I = 0; I < 27; I++)
    {
        if (I != MapIndex && (I < StartIdx || I > EndIdx))
        {
            MapThumbnails[I] = None;
            MapThumbLoaded[I] = 0;
        }
    }
    for (I = 0; I < 9; I++)
    {
        Idx = StartIdx + I;
        if (Idx >= TotalMapCount() || MapThumbLoaded[Idx] != 0) continue;
        MapThumbLoaded[Idx] = 1;
        LS = LevelSummary(DynamicLoadObject(MapAt(Idx) $ ".LevelSummary", class'LevelSummary', True));
        if (LS != None && LS.Screenshot != None)
            MapThumbnails[Idx] = ResolveDrawableThumb(LS.Screenshot);
    }
}

function EnsureGalleryThumbsForPage(int Page)
{
    EnsureGalleryThumbsForScroll(Page * GALLERY_VISIBLE_ROWS);
}

function EnsureSingleMapThumb(int Idx)
{
    local int I;
    local LevelSummary LS;
    if (Idx < 0 || Idx >= 27) return;
    // On Lobby screen, only keep the single active map's preview referenced
    for (I = 0; I < 27; I++)
    {
        if (I != Idx)
        {
            MapThumbnails[I] = None;
            MapThumbLoaded[I] = 0;
        }
    }
    if (MapThumbLoaded[Idx] != 0) return;
    MapThumbLoaded[Idx] = 1;
    LS = LevelSummary(DynamicLoadObject(MapAt(Idx) $ ".LevelSummary", class'LevelSummary', True));
    if (LS != None && LS.Screenshot != None)
        MapThumbnails[Idx] = ResolveDrawableThumb(LS.Screenshot);
}

function EnsurePerkIcons()
{
    if (PerkIconsLoaded != 0) return;
    PerkIconsLoaded = 1;
    PerkIcons[0] = Material(DynamicLoadObject("KillingFloorHUD.Perks.Perk_FieldMedic", class'Material', True));
    PerkIcons[1] = Material(DynamicLoadObject("KillingFloorHUD.Perks.Perk_Support", class'Material', True));
    PerkIcons[2] = Material(DynamicLoadObject("KillingFloorHUD.Perks.Perk_Sharpshooter", class'Material', True));
    PerkIcons[3] = Material(DynamicLoadObject("KillingFloorHUD.Perks.Perk_Commando", class'Material', True));
    PerkIcons[4] = Material(DynamicLoadObject("KillingFloorHUD.Perks.Perk_Berserker", class'Material', True));
    PerkIcons[5] = Material(DynamicLoadObject("KillingFloorHUD.Perks.Perk_Firebug", class'Material', True));
    PerkIcons[6] = Material(DynamicLoadObject("KillingFloorHUD.Perks.Perk_Demolition", class'Material', True));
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
    DotColor = new(None) class'ConstantColor';
    DotColor.Color = MakeColor(255, 224, 118);
    PointerDot = Spawn(class'KFVRHoloFrame', self);
    if (PointerDot != None)
    {
        PointerDot.SetStaticMesh(StaticMesh'KFVRZoneSphere');
        PointerDot.bUnlit = True;
        PointerDot.Skins[0] = DotColor;
        PointerDot.bHidden = True;
    }
    PedestalColor = new(None) class'ConstantColor';
    PedestalColor.Color = MakeColor(78, 22, 26);
    LobbyCharPedestal = Spawn(class'KFVRHoloFrame', self);
    if (LobbyCharPedestal != None)
    {
        LobbyCharPedestal.SetStaticMesh(StaticMesh'KFVRZoneSphere');
        LobbyCharPedestal.Skins[0] = PedestalColor;
        LobbyCharPedestal.bUnlit = True;
        LobbyCharPedestal.bHidden = True;
    }
    LobbyCharPreview = Spawn(class'KFVRHoloFrame', self);
    if (LobbyCharPreview != None)
    {
        LobbyCharPreview.bUnlit = False;
        LobbyCharPreview.AmbientGlow = 56;
        LobbyCharPreview.bHidden = True;
    }
    LobbyCharMesh = None;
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
    LoadedLobbyCharIndex = -1;
    LobbyCharYawOffset = 0.0;
    MapIndex = 0; DiffIndex = 1; ModeIndex = 0; GameLengthIndex = 1; MenuPerkIndex = 0;
    MapScrollRow = 0; CharScrollRow = 0;
    HoverRow = -1; LastHoverRow = -1;
    JoinAddressEdit = "127.0.0.1:7777";
    if (R != None && R.CfgJoinAddress != "") JoinAddressEdit = R.CfgJoinAddress;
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

function HideLobbyCharPreview()
{
    if (LobbyCharPreview != None) LobbyCharPreview.bHidden = True;
    if (LobbyCharPedestal != None) LobbyCharPedestal.bHidden = True;
}

function RefreshLobbyCharPreview()
{
    local vector Front, Right, Up, CharPos, BasePos, FaceDir;
    local rotator CharRot;
    local float Units, PreviewScale;
    local Pawn P;
    local Mesh NewMesh;
    local Material BodyMat, FaceMat;
    local xUtil.PlayerRecord Rec;
    local int I;

    if (LobbyCharPreview == None || Rig == None || Rig.PC == None || Rig.Tracking.UnitsPerMetre < 1.0)
    {
        HideLobbyCharPreview();
        return;
    }
    if (!bOpen || bHidden || (ActiveScreen != SCR_LOBBY && ActiveScreen != SCR_CHAR_GALLERY))
    {
        HideLobbyCharPreview();
        return;
    }

    P = Rig.PC.Pawn;
    // Directly load the chosen character record's exact Mesh + BodySkin + FaceSkin so the 3D preview
    // ALWAYS matches the selected survivor (SPECIES_KFMaleHuman.Setup early-outs if Pawn.bAlreadySetup!).
    if (CharRecords.Length > 0)
    {
        CharIndex = Clamp(CharIndex, 0, CharRecords.Length - 1);
        if (LoadedLobbyCharIndex != CharIndex || LobbyCharMesh == None)
        {
            Rec = CharRecords[CharIndex];
            NewMesh = Mesh(DynamicLoadObject(Rec.MeshName, class'Mesh', True));
            if (NewMesh == None && P != None) NewMesh = P.Mesh;
            if (NewMesh != None)
            {
                LobbyCharPreview.SetDrawType(DT_Mesh);
                LobbyCharPreview.LinkMesh(NewMesh);
                LobbyCharMesh = NewMesh;
                if (LobbyCharPreview.HasAnim('Idle_Rest')) LobbyCharPreview.LoopAnim('Idle_Rest', 0.35, 0.0);
                else if (LobbyCharPreview.HasAnim('Idle_Knife')) LobbyCharPreview.LoopAnim('Idle_Knife', 0.35, 0.0);
                BodyMat = Material(DynamicLoadObject(Rec.BodySkinName, class'Material', True));
                FaceMat = Material(DynamicLoadObject(Rec.FaceSkinName, class'Material', True));
                LobbyCharPreview.Skins.Length = 2;
                LobbyCharPreview.Skins[0] = BodyMat;
                LobbyCharPreview.Skins[1] = FaceMat;
                LoadedLobbyCharIndex = CharIndex;
            }
        }
    }
    else if (P != None && P.Mesh != None)
    {
        if (LobbyCharMesh != P.Mesh)
        {
            LobbyCharPreview.SetDrawType(DT_Mesh);
            LobbyCharPreview.LinkMesh(P.Mesh);
            LobbyCharMesh = P.Mesh;
            if (LobbyCharPreview.HasAnim('Idle_Rest')) LobbyCharPreview.LoopAnim('Idle_Rest', 0.35, 0.0);
        }
        LobbyCharPreview.Skins.Length = P.Skins.Length;
        for (I = 0; I < P.Skins.Length; I++) LobbyCharPreview.Skins[I] = P.Skins[I];
    }

    if (LobbyCharMesh == None) { HideLobbyCharPreview(); return; }

    // Compact proportional scale (~0.56 vs previous 0.78) shifted ~1 foot (+0.32m) further right of the board,
    // standing cleanly upright on its turntable pedestal and spinnable 360 deg via the menu laser!
    PreviewScale = 0.56;
    if (P != None)
    {
        LobbyCharPreview.PrePivot = P.PrePivot;
        LobbyCharPreview.SetDrawScale(P.DrawScale * PreviewScale);
        LobbyCharPreview.SetDrawScale3D(P.DrawScale3D);
    }
    else
    {
        LobbyCharPreview.SetDrawScale(PreviewScale);
        LobbyCharPreview.SetDrawScale3D(vect(1, 1, 1));
    }

    Units = Rig.Tracking.UnitsPerMetre;
    GetAxes(Rotation, Front, Right, Up);
    CharPos = Location - Right * (1.26 * Units) + Front * (0.12 * Units) - Up * (0.04 * Units);
    LobbyCharWorldPos = CharPos;

    FaceDir = Normal(Front * 0.94 + Right * 0.34);
    FaceDir.Z = 0.0;
    if (VSize(FaceDir) < 0.1) FaceDir = vect(1, 0, 0);
    CharRot = rotator(Normal(FaceDir));
    CharRot.Yaw += int(LobbyCharYawOffset * 10430.378);
    CharRot.Pitch = 0; CharRot.Roll = 0;

    LobbyCharPreview.SetLocation(CharPos);
    LobbyCharPreview.SetRotation(CharRot);
    // Keep Lobby 3D survivor standing tall and upright (never hunched in Idle_Rest)!
    LobbyCharPreview.SetBoneDirection('CHR_Spine1', class'KFVRBodyReplica'.static.UprightSpineRotation(CharRot.Yaw), , 1.0, 1);
    LobbyCharPreview.SetBoneDirection('CHR_Spine2', class'KFVRBodyReplica'.static.UprightSpineRotation(CharRot.Yaw), , 1.0, 1);
    LobbyCharPreview.SetBoneDirection('CHR_Spine3', class'KFVRBodyReplica'.static.UprightSpineRotation(CharRot.Yaw), , 1.0, 1);
    LobbyCharPreview.SetBoneDirection('CHR_Ribcage', class'KFVRBodyReplica'.static.UprightSpineRotation(CharRot.Yaw), , 1.0, 1);
    LobbyCharPreview.bHidden = False;

    if (LobbyCharPedestal != None)
    {
        BasePos = CharPos;
        BasePos.Z -= PreviewScale * 51.0;
        LobbyCharPedestal.SetLocation(BasePos);
        LobbyCharPedestal.SetRotation(CharRot);
        LobbyCharPedestal.SetDrawScale(Units * 0.28 / 100.0);
        LobbyCharPedestal.SetDrawScale3D(vect(1.0, 1.0, 0.04));
        LobbyCharPedestal.bHidden = False;
    }
}

function RefreshMapPreview()
{
    local vector Front, Right, Up, PreviewPos, PFront, PRight, PUp;
    local rotator PreviewRot;
    local float Units;
    local int PreviewIdx;
    RefreshLobbyCharPreview();
    if (MapPreviewScreen == None || MapPreviewMat == None || Rig == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    // Show side 3D Map Preview monitor ONLY in Map Gallery (Lobby already embeds the Map Select card + 3D Character beside it!)
    if (!bOpen || bHidden || ActiveScreen != SCR_MAP_GALLERY)
    {
        HideMapPreview();
        return;
    }
    PreviewIdx = MapIndex;
    if (ActiveScreen == SCR_MAP_GALLERY && HoverGalleryTile >= 0)
    {
        PreviewIdx = MapScrollRow * GALLERY_COLS + HoverGalleryTile;
        if (PreviewIdx >= TotalMapCount()) PreviewIdx = MapIndex;
    }
    EnsureSingleMapThumb(PreviewIdx);
    if (LoadedPreviewMapIndex != PreviewIdx)
    {
        LoadedPreviewMapIndex = PreviewIdx;
        if (PreviewIdx >= 0 && PreviewIdx < 27 && MapThumbnails[PreviewIdx] != None)
            MapPreviewMat.Material = MapThumbnails[PreviewIdx];
        else
            MapPreviewMat.Material = PreviewFallbackColor;
        MapPreviewScreen.Skins[0] = MapPreviewMat;
    }
    Units = Rig.Tracking.UnitsPerMetre;
    GetAxes(Rotation, Front, Right, Up);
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

function SelectCharacter(int NewIndex)
{
    local KFHumanPawn KFP;
    if (CharRecords.Length <= 0) LoadCharacterList();
    if (CharRecords.Length <= 0 || Rig == None || Rig.PC == None) return;
    CharIndex = Clamp(NewIndex, 0, CharRecords.Length - 1);
    LoadedLobbyCharIndex = -1;
    Rig.PC.ConsoleCommand("ChangeCharacter " $ CharRecords[CharIndex].DefaultName);
    if (Level.NetMode == NM_Standalone)
    {
        KFP = KFHumanPawn(Rig.PC.Pawn);
        if (KFP != None)
        {
            // Clear bAlreadySetup so SPECIES_KFMaleHuman.Setup actually swaps the pawn's Mesh & Skins live!
            KFP.bAlreadySetup = False;
            KFP.Setup(CharRecords[CharIndex], True);
            if (Rig.BodyReplica != None) Rig.BodyReplica.bCalibrated = False;
        }
    }
    RefreshLobbyCharPreview();
}

function StepCharacter(int Delta)
{
    local int NextIdx;
    if (CharRecords.Length <= 0) LoadCharacterList();
    if (CharRecords.Length <= 0) return;
    NextIdx = (CharIndex + Delta) % CharRecords.Length;
    if (NextIdx < 0) NextIdx += CharRecords.Length;
    SelectCharacter(NextIdx);
}

function SanitizeScreenState()
{
    if (ActiveScreen < SCR_MAIN || ActiveScreen > SCR_CHAR_GALLERY)
    {
        if (bSafeRoomMode) ActiveScreen = SCR_MAIN;
        else ActiveScreen = SCR_PAUSE;
    }
    if (OptionsReturnScreen != SCR_MAIN && OptionsReturnScreen != SCR_PAUSE && OptionsReturnScreen != SCR_LOBBY)
    {
        if (bSafeRoomMode) OptionsReturnScreen = SCR_MAIN;
        else OptionsReturnScreen = SCR_PAUSE;
    }
    if (LobbyReturnScreen != SCR_MAIN && LobbyReturnScreen != SCR_PAUSE)
    {
        if (bSafeRoomMode) LobbyReturnScreen = SCR_MAIN;
        else LobbyReturnScreen = SCR_PAUSE;
    }
    if (CharReturnScreen != SCR_LOBBY && CharReturnScreen != SCR_OPTIONS_LIST)
        CharReturnScreen = SCR_LOBBY;
}

function RecenterToHead()
{
    local vector X, Y, Z;
    local rotator BaseRot, Tilt;
    local float Units;
    if (Rig == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    Units = Rig.Tracking.UnitsPerMetre;
    BaseRot = Rig.GetViewForwardRotation();
    GetAxes(BaseRot, X, Y, Z);
    BoardAnchor = Rig.Tracking.HeadPosition + (X * 1.38 - Z * 0.08) * Units;
    Tilt = OrthoRotation(-X, -Y, Z);
    Tilt.Pitch += 1100;
    SetLocation(BoardAnchor);
    SetRotation(Tilt);
    SetDrawScale(Units * 0.94 / 100.0);
    bNeedsRecenterOnWake = False;
    bPokeLatchedMenu = False;
    bSelectArmed = False;
    bCloseArmed = False;
    bSpinDraggingChar = False;
    SanitizeScreenState();
    RefreshMapPreview();
}

function StepPerk(int Delta)
{
    local KFPlayerController KFPC;
    MenuPerkIndex = (MenuPerkIndex + Delta) % 7;
    if (MenuPerkIndex < 0) MenuPerkIndex += 7;
    if (Rig != None && Rig.PC != None)
    {
        KFPC = KFPlayerController(Rig.PC);
        if (KFPC != None) KFPC.SelectVeterancy(PerkClassAt(MenuPerkIndex));
    }
}

function OpenMenu(optional bool SafeRoom)
{
    local KFPlayerReplicationInfo KFPRI;
    if (Rig == None || Rig.PC == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    bSafeRoomMode = SafeRoom;
    if (SafeRoom) ActiveScreen = SCR_MAIN;
    else ActiveScreen = SCR_PAUSE;
    OptionsReturnScreen = ActiveScreen;
    LobbyReturnScreen = ActiveScreen;
    CharReturnScreen = SCR_LOBBY;
    OptionsCategory = 0;
    OptionsScroll = 0;
    MapScrollRow = Clamp(MapIndex / GALLERY_COLS, 0, Max(0, TotalGridRows(TotalMapCount()) - GALLERY_VISIBLE_ROWS));
    CharScrollRow = 0;
    bLobbyReady = False;
    LobbyCountdown = 0.0;
    bSpinDraggingChar = False;
    bHoverLobbyChar = False;
    LoadedLobbyCharIndex = -1;
    JoinStatusNote = "";
    if (Rig.CfgJoinAddress != "") JoinAddressEdit = Rig.CfgJoinAddress;
    HoverGalleryTile = -1;
    HoverGalleryNav = -1;
    if (CharRecords.Length == 0) LoadCharacterList();
    if (CharRecords.Length > 0)
        CharScrollRow = Clamp(CharIndex / GALLERY_COLS, 0, Max(0, TotalGridRows(CharRecords.Length) - GALLERY_VISIBLE_ROWS));
    EnsurePerkIcons();
    KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
    if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        MenuPerkIndex = PerkIndexOf(KFPRI.ClientVeteranSkill);
    RecenterToHead();
    if (!SafeRoom && Level.NetMode == NM_Standalone && !bSoloPaused)
    {
        SavedTimeDilation = FClamp(Level.TimeDilation, 0.1, 2.0);
        bSoloPaused = True;
        Level.TimeDilation = 0.001;
    }
    bOpen = True; bHidden = False; bNeedsRecenterOnWake = False;
    bPokeLatchedMenu = False; bSelectArmed = False; bSelectPrevious = False; bCloseArmed = False; bClosePrevious = False;
    bStickUpPrev = False; bStickDownPrev = False;
    LastUpdateRealTime = Level.TimeSeconds;
    HoverRow = -1; LastHoverRow = -1; bHoverRightHalf = False; bLastHoverRightHalf = False; PreviousText = "";
    RefreshMapPreview();
    PulseDominant(0.2, 18);
}

function Material CharacterPortraitAt(int Idx)
{
    if (Idx < 0 || Idx >= CharRecords.Length) return None;
    return ResolveDrawableThumb(CharRecords[Idx].Portrait);
}

function Material CurrentCharacterPortrait()
{
    if (CharRecords.Length <= 0) return None;
    CharIndex = Clamp(CharIndex, 0, CharRecords.Length - 1);
    return ResolveDrawableThumb(CharRecords[CharIndex].Portrait);
}

function SuspendVisuals()
{
    bHidden = True;
    bNeedsRecenterOnWake = True;
    bSpinDraggingChar = False;
    bHoverLobbyChar = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;
    HideMapPreview();
    HideLobbyCharPreview();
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
    bLobbyReady = False;
    LobbyCountdown = 0.0;
    if (!bOpen) return;
    bOpen = False; bHidden = True; HoverRow = -1; LastHoverRow = -1;
    bHoverRightHalf = False; bLastHoverRightHalf = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;
    HideMapPreview();
    HideLobbyCharPreview();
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

function LaunchLobbyMatch()
{
    local string Url;
    local int LaunchMode;
    if (Rig == None || Rig.PC == None) return;
    if (bLobbyHostMode) LaunchMode = 1;
    else LaunchMode = 0;
    Url = BuildDeployUrl(MapIndex, DiffIndex, LaunchMode, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault, GameLengthIndex);
    CloseMenu();
    Rig.PC.ConsoleCommand("FLUSH");
    Rig.PC.ConsoleCommand("OBJ GARBAGE");
    Rig.PC.ClientTravel(Url, TRAVEL_Absolute, False);
}

function string OptionItemLabel(int Cat, int Idx)
{
    if (Cat == 0)
    {
        if (Idx == 0) return "DOMINANT HAND";
        if (Idx == 1) return "TURN MODE";
        if (Idx == 2) { if (Rig != None && Rig.bCfgSmoothTurn) return "SMOOTH SPEED"; return "SNAP ANGLE"; }
        if (Idx == 3) return "MOVE DIRECTION";
        return "SWAP STICKS";
    }
    if (Cat == 1)
    {
        if (Idx == 0) return "RELOAD MODE";
        if (Idx == 1) return "DUAL PISTOL RELOAD";
        if (Idx == 2) return "BODY RIG";
        if (Idx == 3) return "3D RIG MANNEQUIN";
        if (Idx == 4) return "RESET HOLSTERS + HEIGHT";
        return "WEAPON WHEEL BIND";
    }
    if (Cat == 2)
    {
        if (Idx == 0) return "VISOR HUD SIZE";
        if (Idx == 1) return "VISOR HUD STYLE";
        if (Idx == 2) return "HOLO SIGHTS";
        if (Idx == 3) return "SCOPE SMOOTHING";
        if (Idx == 4) return "WHEEL ZED-TIME (SOLO)";
        if (Idx == 5) return "WRIST PDA MOUNT";
        if (Idx == 6) return "BILE + BLOOD FX";
    }
    if (Idx == 0) return "BODY MODE";
    if (Idx == 1) return "CHARACTER";
    if (Idx == 2) return "POSTURE";
    if (Idx == 3) return "CALIBRATE HEIGHT";
    return "COMFORT VIGNETTE";
}

function string OptionItemValue(int Cat, int Idx)
{
    if (Rig == None) return "--";
    if (Cat == 0)
    {
        if (Idx == 0) { if (Rig.bCfgLeftHanded) return "LEFT"; return "RIGHT"; }
        if (Idx == 1) { if (Rig.bCfgSmoothTurn) return "SMOOTH"; return "SNAP"; }
        if (Idx == 2) { if (Rig.bCfgSmoothTurn) return int(Rig.CfgSmoothSpeed) $ " DEG/S"; return int(Rig.CfgSnapDegrees) $ " DEG"; }
        if (Idx == 3) { if (!Rig.bCfgHeadMove) return "BODY"; return "HEAD (HMD)"; }
        if (Rig.bCfgSwapSticks) return "ON (SWAPPED)";
        return "OFF (STANDARD)";
    }
    if (Cat == 1)
    {
        if (Idx == 0)
        {
            if (Rig.bPhysicalReloadDefault && Rig.bCfgSingleRoundReload) return "REALISTIC (1-BY-1)";
            if (Rig.bPhysicalReloadDefault) return "PHYSICAL (STANDARD)";
            return "BUTTON ONLY";
        }
        if (Idx == 1) { if (Rig.bCfgDualAutoReload) return "CLASSIC (AUTO)"; return "MANUAL (POUCH+RACK)"; }
        if (Idx == 2) { if (Rig.bCfgRigDisabled) return "OFF (WHEEL + FRAG/MAG)"; return "ON (FULL HOLSTERS)"; }
        if (Idx == 3) { if (Rig.bRigEditMode) return "ACTIVE"; return "OPEN EDITOR >"; }
        if (Idx == 4) return "RESET DEFAULTS";
        if (Rig.bCfgSwapSticks) return "LEFT X (HOLD)";
        return "RIGHT A (HOLD)";
    }
    if (Cat == 2)
    {
        if (Idx == 0) return class'KFVRWeaponRig'.static.VisorSizeLabel(Rig.EffectiveVisorSize());
        if (Idx == 1) { if (Rig.bCfgVisorSimplified) return "SIMPLIFIED (BOT-LEFT)"; return "CLASSIC (CENTER)"; }
        if (Idx == 2) { if (Rig.bCfgHoloSights) return "ON (3D COLLIMATED)"; return "OFF (STOCK DECAL)"; }
        if (Idx == 3) { if (Rig.bCfgScopeSmoothing) return "ON"; return "OFF"; }
        if (Idx == 4) { if (Rig.bCfgWheelSlowMo) return "ON"; return "OFF"; }
        if (Idx == 5) { if (Rig.bCfgWristInside) return "INSIDE WRIST"; return "OUTSIDE WRIST"; }
        if (Rig.bCfgHideBileBlood) return "HIDDEN";
        return "STOCK";
    }
    if (Idx == 0)
    {
        if (Rig.bCfgFullBodyIK) return "FULL BODY IK";
        if (Rig.bCfgShowForearms) return "HANDS + FOREARMS";
        return "HANDS ONLY";
    }
    if (Idx == 1) return CurrentCharacterLabel();
    if (Idx == 2) { if (Rig.bCfgSeatedMode) return "SEATED (+35cm)"; return "STANDING"; }
    if (Idx == 3) return int(Rig.CfgHeightOffsetM * 100.0) $ " cm  [CALIBRATE]";
    if (Rig.CfgVignetteLevel == 1) return "LOW";
    if (Rig.CfgVignetteLevel >= 2) return "HIGH";
    return "OFF";
}

function ExecuteOptionItem(int Cat, int Idx)
{
    if (Rig == None) return;
    if (Cat == 0)
    {
        if (Idx == 0) Rig.bCfgLeftHanded = !Rig.bCfgLeftHanded;
        else if (Idx == 1) Rig.bCfgSmoothTurn = !Rig.bCfgSmoothTurn;
        else if (Idx == 2)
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
        else if (Idx == 3) Rig.bCfgHeadMove = !Rig.bCfgHeadMove;
        else if (Idx == 4) Rig.bCfgSwapSticks = !Rig.bCfgSwapSticks;
    }
    else if (Cat == 1)
    {
        if (Idx == 0)
        {
            if (Rig.bPhysicalReloadDefault && !Rig.bCfgSingleRoundReload) Rig.bCfgSingleRoundReload = True;
            else if (Rig.bPhysicalReloadDefault && Rig.bCfgSingleRoundReload) { Rig.bPhysicalReloadDefault = False; Rig.bCfgSingleRoundReload = False; }
            else { Rig.bPhysicalReloadDefault = True; Rig.bCfgSingleRoundReload = False; }
        }
        else if (Idx == 1) Rig.bCfgDualAutoReload = !Rig.bCfgDualAutoReload;
        else if (Idx == 2) Rig.bCfgRigDisabled = !Rig.bCfgRigDisabled;
        else if (Idx == 3)
        {
            if (bSafeRoomMode) Rig.bReturnToMenuAfterRigEdit = True;
            CloseMenu();
            if (!Rig.bRigEditMode) Rig.ToggleRigEditMode();
            return;
        }
        else if (Idx == 4)
        {
            Rig.CfgHeightOffsetM = 0.0;
            Rig.ResetHolsterPositions();
            Rig.PulseLeft(0.28, 20);
        }
        else if (Idx == 5) Rig.bCfgSwapSticks = !Rig.bCfgSwapSticks;
    }
    else if (Cat == 2)
    {
        if (Idx == 0) Rig.CycleVisorSize();
        else if (Idx == 1) Rig.bCfgVisorSimplified = !Rig.bCfgVisorSimplified;
        else if (Idx == 2) Rig.bCfgHoloSights = !Rig.bCfgHoloSights;
        else if (Idx == 3) Rig.bCfgScopeSmoothing = !Rig.bCfgScopeSmoothing;
        else if (Idx == 4) Rig.bCfgWheelSlowMo = !Rig.bCfgWheelSlowMo;
        else if (Idx == 5) Rig.bCfgWristInside = !Rig.bCfgWristInside;
        else if (Idx == 6) Rig.bCfgHideBileBlood = !Rig.bCfgHideBileBlood;
    }
    else
    {
        if (Idx == 0)
        {
            if (Rig.bCfgFullBodyIK) { Rig.bCfgFullBodyIK = False; Rig.bCfgShowForearms = False; }
            else if (Rig.bCfgShowForearms) Rig.bCfgFullBodyIK = True;
            else { Rig.bCfgFullBodyIK = False; Rig.bCfgShowForearms = True; }
        }
        else if (Idx == 1)
        {
            if (CharRecords.Length == 0) LoadCharacterList();
            CharReturnScreen = SCR_OPTIONS_LIST;
            CharScrollRow = Clamp(CharIndex / GALLERY_COLS, 0, Max(0, TotalGridRows(CharRecords.Length) - GALLERY_VISIBLE_ROWS));
            HoverGalleryTile = -1; HoverGalleryNav = -1;
            ActiveScreen = SCR_CHAR_GALLERY;
            RefreshLobbyCharPreview();
            PulseDominant(0.24, 18);
            Snapshot();
            return;
        }
        else if (Idx == 2) Rig.bCfgSeatedMode = !Rig.bCfgSeatedMode;
        else if (Idx == 3) { Rig.CalibrateHeightNow(); Rig.PulseLeft(0.32, 24); }
        else if (Idx == 4) Rig.CfgVignetteLevel = (Rig.CfgVignetteLevel + 1) % 3;
    }
    Rig.PublishLiveSettings();
    Rig.SaveConfig();
    PulseDominant(0.26, 20);
    Snapshot();
}

function ExecuteSimpleRow(int Row)
{
    local string Url;
    if (Rig == None || Rig.PC == None || Row < 0) return;

    if (ActiveScreen == SCR_MAIN)
    {
        if (Row == 0)
        {
            bLobbyHostMode = False;
            bLobbyReady = False; LobbyCountdown = 0.0;
            LobbyReturnScreen = SCR_MAIN;
            ActiveScreen = SCR_LOBBY;
            EnsureSingleMapThumb(MapIndex);
        }
        else if (Row == 1)
        {
            bLobbyHostMode = True;
            bLobbyReady = False; LobbyCountdown = 0.0;
            LobbyReturnScreen = SCR_MAIN;
            ActiveScreen = SCR_LOBBY;
            EnsureSingleMapThumb(MapIndex);
        }
        else if (Row == 2)
        {
            ActiveScreen = SCR_JOIN;
            JoinStatusNote = "";
            if (JoinAddressEdit == "") JoinAddressEdit = "127.0.0.1:7777";
        }
        else if (Row == 3)
        {
            OptionsReturnScreen = SCR_MAIN;
            ActiveScreen = SCR_OPTIONS_HUB;
        }
        else if (Row == 4)
        {
            CloseMenu();
            Rig.TeleportToFiringRange();
            return;
        }
        PulseDominant(0.28, 20);
        Snapshot();
        return;
    }

    if (ActiveScreen == SCR_PAUSE)
    {
        if (Row == 0) { CloseMenu(); return; }
        else if (Row == 1)
        {
            bLobbyHostMode = (Level.NetMode == NM_ListenServer);
            bLobbyReady = False; LobbyCountdown = 0.0;
            LobbyReturnScreen = SCR_PAUSE;
            ActiveScreen = SCR_LOBBY;
            EnsureSingleMapThumb(MapIndex);
        }
        else if (Row == 2)
        {
            OptionsReturnScreen = SCR_PAUSE;
            ActiveScreen = SCR_OPTIONS_HUB;
        }
        else if (Row == 3)
        {
            ActiveScreen = SCR_CHEATS;
        }
        else if (Row == 4)
        {
            Url = "KF-Biohazard.rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=2?KFVRMenu=1?KFVRSandbox=0";
            if (Rig.bPhysicalReloadDefault) Url = Url $ "?KFVRPhysicalReloads=1";
            CloseMenu();
            Rig.PC.ConsoleCommand("FLUSH");
            Rig.PC.ConsoleCommand("OBJ GARBAGE");
            Rig.PC.ClientTravel(Url, TRAVEL_Absolute, False);
            return;
        }
        PulseDominant(0.28, 20);
        Snapshot();
        return;
    }

    if (ActiveScreen == SCR_OPTIONS_HUB)
    {
        if (Row >= 0 && Row <= 3)
        {
            OptionsCategory = Row;
            OptionsScroll = 0;
            ActiveScreen = SCR_OPTIONS_LIST;
        }
        else if (Row == 4)
        {
            ActiveScreen = OptionsReturnScreen;
        }
        PulseDominant(0.26, 18);
        Snapshot();
        return;
    }

    if (ActiveScreen == SCR_CHEATS)
    {
        if (Row == 6) { ActiveScreen = SCR_PAUSE; PulseDominant(0.24, 18); Snapshot(); return; }
        if (Level.NetMode != NM_Standalone) { PulseDominant(0.12, 12); return; }
        if (Row == 0) Rig.ToggleCheatGodMode();
        else if (Row == 1) Rig.ToggleCheatInfAmmo();
        else if (Row == 2) Rig.ToggleCheatInfDosh();
        else if (Row == 3) Rig.ToggleCheatGhost();
        else if (Row == 4) { CloseMenu(); Rig.OpenTraderAnywhere(); return; }
        else if (Row == 5) { CloseMenu(); Rig.SpawnRangeTargetsNow(); return; }
        PulseDominant(0.28, 22);
        Snapshot();
    }
}

function ExecuteLobbyWidget(int Widget, bool bRightHalf)
{
    if (Rig == None || Rig.PC == None) return;
    if (Widget == 5)
    {
        bLobbyReady = False; LobbyCountdown = 0.0;
        ActiveScreen = SCR_MAP_GALLERY;
        MapScrollRow = Clamp(MapIndex / GALLERY_COLS, 0, Max(0, TotalGridRows(TotalMapCount()) - GALLERY_VISIBLE_ROWS));
        MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
        HoverGalleryTile = -1; HoverGalleryNav = -1;
        EnsureGalleryThumbsForScroll(MapScrollRow);
    }
    else if (Widget == 0)
    {
        bLobbyReady = False; LobbyCountdown = 0.0;
        if (bRightHalf) DiffIndex = (DiffIndex + 1) % 5;
        else DiffIndex = (DiffIndex + 4) % 5;
    }
    else if (Widget == 1)
    {
        bLobbyReady = False; LobbyCountdown = 0.0;
        GameLengthIndex = (GameLengthIndex + 1) % 3;
    }
    else if (Widget == 2 || Widget == 10)
    {
        bLobbyReady = False; LobbyCountdown = 0.0;
        if (CharRecords.Length == 0) LoadCharacterList();
        CharReturnScreen = SCR_LOBBY;
        CharScrollRow = Clamp(CharIndex / GALLERY_COLS, 0, Max(0, TotalGridRows(CharRecords.Length) - GALLERY_VISIBLE_ROWS));
        HoverGalleryTile = -1; HoverGalleryNav = -1;
        ActiveScreen = SCR_CHAR_GALLERY;
        RefreshLobbyCharPreview();
    }
    else if (Widget == 3)
    {
        if (bRightHalf) StepPerk(1);
        else StepPerk(-1);
    }
    else if (Widget == 6)
    {
        bLobbyReady = !bLobbyReady;
        if (bLobbyReady) LobbyCountdown = 2.4;
        else LobbyCountdown = 0.0;
    }
    else if (Widget == 7)
    {
        bLobbyReady = False; LobbyCountdown = 0.0;
        ActiveScreen = LobbyReturnScreen;
    }
    else if (Widget == 8)
    {
        bLobbyReady = False; LobbyCountdown = 0.0;
        OptionsReturnScreen = SCR_LOBBY;
        ActiveScreen = SCR_OPTIONS_HUB;
    }
    else if (Widget == 9)
    {
        bLobbyReady = False; LobbyCountdown = 0.0;
        if (bSafeRoomMode) Rig.bReturnToMenuAfterRigEdit = True;
        CloseMenu();
        if (!Rig.bRigEditMode) Rig.ToggleRigEditMode();
        return;
    }
    PulseDominant(0.28, 20);
    Snapshot();
}

function ExecuteJoinKey(int Key)
{
    local string Tok;
    if (Rig == None || Rig.PC == None) return;
    if (Key == 21)
    {
        ActiveScreen = SCR_MAIN;
        PulseDominant(0.24, 16);
        Snapshot();
        return;
    }
    if (Key == 20)
    {
        if (Len(JoinAddressEdit) < 3)
        {
            JoinStatusNote = "ENTER A VALID IP:PORT FIRST";
            PulseDominant(0.14, 12);
            Snapshot();
            return;
        }
        Rig.CfgJoinAddress = JoinAddressEdit;
        Rig.SaveConfig();
        CloseMenu();
        Rig.PC.ConsoleCommand("FLUSH");
        Rig.PC.ConsoleCommand("OBJ GARBAGE");
        Rig.PC.ClientTravel(JoinAddressEdit, TRAVEL_Absolute, False);
        return;
    }
    if (Key == 3)
    {
        if (Len(JoinAddressEdit) > 0) JoinAddressEdit = Left(JoinAddressEdit, Len(JoinAddressEdit) - 1);
    }
    else if (Key == 7) JoinAddressEdit = "";
    else if (Key == 15) JoinAddressEdit = "127.0.0.1:7777";
    else if (Key >= 0 && Key <= 14)
    {
        Tok = JoinKeyLabel(Key);
        if (Len(JoinAddressEdit) + Len(Tok) <= 28) JoinAddressEdit = JoinAddressEdit $ Tok;
    }
    JoinStatusNote = "";
    Rig.CfgJoinAddress = JoinAddressEdit;
    Rig.SaveConfig();
    PulseDominant(0.18, 12);
    Snapshot();
}

function int SimpleRowCount()
{
    if (ActiveScreen == SCR_CHEATS) return 7;
    return 5;
}

function int HitTestSimpleRow(float U, float V)
{
    local float Py, StartY, Pitch, Height;
    local int Count, Row;
    if (U < 0.04 || U > 0.96) return -1;
    Py = V * 1024.0;
    Count = SimpleRowCount();
    if (Count == 7) { StartY = 210.0; Pitch = 108.0; Height = 88.0; }
    else { StartY = 216.0; Pitch = 148.0; Height = 122.0; }
    if (Py < StartY || Py >= StartY + float(Count) * Pitch) return -1;
    Row = int((Py - StartY) / Pitch);
    if (Row >= 0 && Row < Count && (Py - (StartY + float(Row) * Pitch)) <= Height)
        return Row;
    return -1;
}

function Snapshot()
{
    local string Combined;
    if (Surface == None) return;
    SanitizeScreenState();
    if (ActiveScreen == SCR_MAP_GALLERY) EnsureGalleryThumbsForScroll(MapScrollRow);
    else if (ActiveScreen == SCR_LOBBY) EnsureSingleMapThumb(MapIndex);

    // NOTE: Do NOT bake CursorU/CursorV into Combined! A 3D PointerDot renders the live
    // laser reticle at 90 FPS with ZERO 1024x1024 ScriptedTexture redraw churn on D3D9On12!
    Combined = ActiveScreen $ "|" $ bLobbyHostMode $ "|" $ bLobbyReady $ "|" $ int(LobbyCountdown * 5.0)
        $ "|" $ MapIndex $ "|" $ DiffIndex $ "|" $ GameLengthIndex $ "|" $ CharIndex $ "|" $ MenuPerkIndex
        $ "|" $ OptionsCategory $ "|" $ OptionsScroll $ "|" $ MapScrollRow $ "|" $ CharScrollRow
        $ "|" $ HoverGalleryTile $ "|" $ HoverGalleryNav $ "|" $ bHoverLobbyChar $ "|" $ bSpinDraggingChar
        $ "|" $ HoverRow $ "|" $ bHoverRightHalf $ "|" $ JoinAddressEdit $ "|" $ JoinStatusNote;
    if (Rig != None)
        Combined = Combined $ "|" $ Rig.bCfgLeftHanded $ "|" $ Rig.bCfgSmoothTurn $ "|" $ int(Rig.CfgSnapDegrees) $ "|" $ int(Rig.CfgSmoothSpeed)
            $ "|" $ Rig.bCfgHeadMove $ "|" $ Rig.bCfgSwapSticks $ "|" $ Rig.bPhysicalReloadDefault $ "|" $ Rig.bCfgSingleRoundReload
            $ "|" $ Rig.bCfgDualAutoReload $ "|" $ Rig.bCfgRigDisabled $ "|" $ Rig.EffectiveVisorSize() $ "|" $ Rig.bCfgVisorSimplified
            $ "|" $ Rig.bCfgHoloSights $ "|" $ Rig.bCfgScopeSmoothing $ "|" $ Rig.bCfgWheelSlowMo $ "|" $ Rig.bCfgWristInside
            $ "|" $ Rig.bCfgHideBileBlood $ "|" $ Rig.bCfgFullBodyIK $ "|" $ Rig.bCfgShowForearms $ "|" $ Rig.bCfgSeatedMode
            $ "|" $ int(Rig.CfgHeightOffsetM * 100.0) $ "|" $ Rig.CfgVignetteLevel $ "|" $ Rig.bCheatInfAmmo $ "|" $ Rig.bCheatInfDosh $ "|" $ Rig.bCheatGhost;
    if (Combined != PreviousText) { PreviousText = Combined; Surface.Revision++; TextureUpdates++; }
}

simulated function UpdateDisplay()
{
    local vector Front, Right, Up, Ray, Hit, Origin, FingerPos, BeamFwd, BeamUp, BeamNormal, BeamScale, ToEye, ToChar, ClosestPt;
    local float Den, T, U, V, BestD, D, Units, RealDelta, RayProj, RayDistXY, RayYawRad, DeltaYawRad;
    local bool Down, CloseDown, Poked, bStickUp, bStickDown, bCharHit;
    local byte CandRight;
    local int PokeHit, CandHit, MaxScr, PickIdx;

    if (!bOpen) { bHidden = True; bSpinDraggingChar = False; bHoverLobbyChar = False; if (PointerBeam != None) PointerBeam.bHidden = True; if (PointerDot != None) PointerDot.bHidden = True; HideMapPreview(); HideLobbyCharPreview(); return; }
    if (Rig == None || Rig.PC == None || Surface == None || (!Rig.bTracking && (Rig.Tracking.Flags & 64) == 0) || Level.TimeSeconds - Rig.LastInputTime > 0.1)
    { SuspendVisuals(); return; }

    Units = Rig.Tracking.UnitsPerMetre;
    if (Units < 1.0) return;

    // Anti-softlock wake recenter: whenever returning from headset sleep / tracking pause,
    // immediately bring the menu squarely in front of the player's current gaze!
    if (bHidden || bNeedsRecenterOnWake)
    {
        bHidden = False;
        RecenterToHead();
        PreviousText = "";
    }
    SanitizeScreenState();

    RealDelta = FClamp((Level.TimeSeconds - LastUpdateRealTime) / FMax(Level.TimeDilation, 0.0005), 0.001, 0.1);
    LastUpdateRealTime = Level.TimeSeconds;

    if (bSafeRoomMode && VSize(Rig.Tracking.HeadPosition - Location) > 3.2 * Units)
    {
        RecenterToHead();
    }
    else if (ShouldAutoCloseWalkAway(VSize(Rig.Tracking.HeadPosition - Location) / Units, bSafeRoomMode))
    {
        CloseMenu();
        return;
    }

    if (bSoloPaused && Level.NetMode == NM_Standalone && !bSafeRoomMode)
        Level.TimeDilation = 0.001;

    // Advance Match Lobby Ready-Up countdown smoothly!
    if (ActiveScreen == SCR_LOBBY && bLobbyReady)
    {
        LobbyCountdown -= RealDelta;
        if (LobbyCountdown <= 0.0)
        {
            LaunchLobbyMatch();
            return;
        }
    }

    // Thumbstick scrolling across ALL scrollable lists & galleries (Options, Map Select, Character Select)!
    bStickUp = (Rig.Tracking.Flags & 256) != 0;
    bStickDown = (Rig.Tracking.Flags & 512) != 0;
    if (ActiveScreen == SCR_OPTIONS_LIST)
    {
        MaxScr = Max(0, CategoryItemCount(OptionsCategory) - OPTIONS_VISIBLE_ROWS);
        if (bStickUp && !bStickUpPrev && OptionsScroll > 0)
        {
            OptionsScroll = ClampScrollOffset(OptionsScroll - 1, CategoryItemCount(OptionsCategory), OPTIONS_VISIBLE_ROWS);
            PulseDominant(0.14, 10);
        }
        else if (bStickDown && !bStickDownPrev && OptionsScroll < MaxScr)
        {
            OptionsScroll = ClampScrollOffset(OptionsScroll + 1, CategoryItemCount(OptionsCategory), OPTIONS_VISIBLE_ROWS);
            PulseDominant(0.14, 10);
        }
    }
    else if (ActiveScreen == SCR_MAP_GALLERY)
    {
        MaxScr = Max(0, TotalGridRows(TotalMapCount()) - GALLERY_VISIBLE_ROWS);
        if (bStickUp && !bStickUpPrev && MapScrollRow > 0)
        {
            MapScrollRow = Clamp(MapScrollRow - 1, 0, MaxScr);
            MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
            EnsureGalleryThumbsForScroll(MapScrollRow);
            PulseDominant(0.14, 10);
        }
        else if (bStickDown && !bStickDownPrev && MapScrollRow < MaxScr)
        {
            MapScrollRow = Clamp(MapScrollRow + 1, 0, MaxScr);
            MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
            EnsureGalleryThumbsForScroll(MapScrollRow);
            PulseDominant(0.14, 10);
        }
    }
    else if (ActiveScreen == SCR_CHAR_GALLERY)
    {
        MaxScr = Max(0, TotalGridRows(CharRecords.Length) - GALLERY_VISIBLE_ROWS);
        if (bStickUp && !bStickUpPrev && CharScrollRow > 0)
        {
            CharScrollRow = Clamp(CharScrollRow - 1, 0, MaxScr);
            PulseDominant(0.14, 10);
        }
        else if (bStickDown && !bStickDownPrev && CharScrollRow < MaxScr)
        {
            CharScrollRow = Clamp(CharScrollRow + 1, 0, MaxScr);
            PulseDominant(0.14, 10);
        }
    }
    bStickUpPrev = bStickUp; bStickDownPrev = bStickDown;

    GetAxes(Rotation, Front, Right, Up);
    HoverRow = -1; bHoverRightHalf = False; HoverGalleryTile = -1; HoverGalleryNav = -1; CursorU = -1; CursorV = -1;
    bHoverLobbyChar = False;
    PokeHit = -1; Poked = False; BestD = 0.095 * Units;

    if (Rig.StatusDisplay != None && Rig.StatusDisplay.bLaserHoverPad)
    {
        bSpinDraggingChar = False;
        if (PointerBeam != None) PointerBeam.bHidden = True;
        if (PointerDot != None) PointerDot.bHidden = True;
        RefreshMapPreview();
        Snapshot();
        return;
    }

    // 1. Direct tactile finger poke for simple screens (Main, Pause, Options Hub, Cheats)
    if (ActiveScreen == SCR_MAIN || ActiveScreen == SCR_PAUSE || ActiveScreen == SCR_OPTIONS_HUB || ActiveScreen == SCR_CHEATS)
    {
        if ((Rig.Tracking.Flags & 2) != 0)
        {
            FingerPos = Rig.Tracking.RightPosition + vector(Rig.Tracking.RightRotation) * (0.06 * Units);
            D = Abs((FingerPos - Location) dot Front);
            if (D < BestD)
            {
                U = 0.5 - ((FingerPos - Location) dot Right) / (1.109 * Units);
                V = 0.5 - ((FingerPos - Location) dot Up) / (0.94 * Units);
                CandHit = HitTestSimpleRow(U, V);
                if (CandHit >= 0) { BestD = D; PokeHit = CandHit; }
            }
        }
        if ((Rig.Tracking.Flags & 1) != 0)
        {
            FingerPos = Rig.Tracking.LeftPosition + vector(Rig.Tracking.LeftRotation) * (0.06 * Units);
            D = Abs((FingerPos - Location) dot Front);
            if (D < BestD)
            {
                U = 0.5 - ((FingerPos - Location) dot Right) / (1.109 * Units);
                V = 0.5 - ((FingerPos - Location) dot Up) / (0.94 * Units);
                CandHit = HitTestSimpleRow(U, V);
                if (CandHit >= 0) { BestD = D; PokeHit = CandHit; }
            }
        }
        if (PokeHit >= 0)
        {
            HoverRow = PokeHit;
            if (BestD < 0.055 * Units) Poked = True;
        }
        else bPokeLatchedMenu = False;
    }
    else bPokeLatchedMenu = False;

    // 2. Dominant-hand Horzine laser pointer (boards + 3D Lobby Character 360-degree spin!)
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;
    Down = Rig.DominantTrigger() > 0.75 || Rig.DominantGrip() > 0.75;
    if (!Down) bSpinDraggingChar = False;

    if (HoverRow < 0 && Rig.DominantTracked())
    {
        Origin = Rig.DominantHandPosition();
        Ray = vector(Rig.DominantHandRotation());

        // Active 3D character spin drag takes priority while Trigger/Grip stays held!
        if (bSpinDraggingChar && (ActiveScreen == SCR_LOBBY || ActiveScreen == SCR_CHAR_GALLERY) && LobbyCharPreview != None && !LobbyCharPreview.bHidden)
        {
            RayYawRad = float(Rig.DominantHandRotation().Yaw & 65535) * (6.2831853 / 65536.0);
            DeltaYawRad = ShortestYawDeltaRad(RayYawRad, SpinDragStartRayYaw);
            LobbyCharYawOffset = SpinDragStartCharYaw + DeltaYawRad * 3.2;
            bHoverLobbyChar = True;
            Hit = LobbyCharWorldPos;
            T = VSize(Hit - Origin);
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
            if (PointerDot != None && !PointerDot.bDeleteMe)
            {
                PointerDot.SetLocation(Hit);
                PointerDot.SetRotation(Rotation);
                PointerDot.SetDrawScale(Units * 0.015 / 100.0);
                PointerDot.SetDrawScale3D(vect(1.0, 1.0, 1.0));
                PointerDot.bHidden = False;
            }
        }
        else
        {
            bSpinDraggingChar = False;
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
                        if (ActiveScreen == SCR_MAP_GALLERY || ActiveScreen == SCR_CHAR_GALLERY)
                        {
                            HoverGalleryTile = GalleryTileAtUV(U, V);
                            HoverGalleryNav = GalleryNavAtUV(U, V);
                            if (HoverGalleryTile >= 0) HoverRow = 100 + HoverGalleryTile;
                            else if (HoverGalleryNav >= 0) HoverRow = 200 + HoverGalleryNav;
                        }
                        else if (ActiveScreen == SCR_LOBBY)
                        {
                            HoverRow = LobbyWidgetAtUV(U, V, CandRight);
                            bHoverRightHalf = (CandRight != 0);
                        }
                        else if (ActiveScreen == SCR_OPTIONS_LIST)
                        {
                            HoverRow = OptionsListHitAtUV(U, V);
                        }
                        else if (ActiveScreen == SCR_JOIN)
                        {
                            HoverRow = JoinKeyAtUV(U, V);
                        }
                        else
                        {
                            HoverRow = HitTestSimpleRow(U, V);
                        }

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
                        if (PointerDot != None && !PointerDot.bDeleteMe)
                        {
                            PointerDot.SetLocation(Hit + Front * (0.006 * Units));
                            PointerDot.SetRotation(Rotation);
                            PointerDot.SetDrawScale(Units * 0.011 / 100.0);
                            PointerDot.SetDrawScale3D(vect(0.35, 1.0, 1.0));
                            PointerDot.bHidden = False;
                        }
                    }
                }
            }

            // If laser is off the board, raycast against the 3D Lobby Character cylinder to allow 360-deg spin!
            if (CursorU < 0.0 && (ActiveScreen == SCR_LOBBY || ActiveScreen == SCR_CHAR_GALLERY) && LobbyCharPreview != None && !LobbyCharPreview.bHidden)
            {
                ToChar = LobbyCharWorldPos - Origin;
                RayProj = ToChar dot Ray;
                bCharHit = False;
                if (RayProj > 0.25 * Units && RayProj < 3.8 * Units)
                {
                    ClosestPt = Origin + Ray * RayProj;
                    RayDistXY = Sqrt(Square(ClosestPt.X - LobbyCharWorldPos.X) + Square(ClosestPt.Y - LobbyCharWorldPos.Y));
                    if (RayDistXY <= 0.30 * Units && Abs(ClosestPt.Z - LobbyCharWorldPos.Z) <= 0.62 * Units)
                    {
                        bCharHit = True;
                        bHoverLobbyChar = True;
                        Hit = ClosestPt;
                        T = RayProj;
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
                        if (PointerDot != None && !PointerDot.bDeleteMe)
                        {
                            PointerDot.SetLocation(Hit);
                            PointerDot.SetRotation(Rotation);
                            PointerDot.SetDrawScale(Units * 0.014 / 100.0);
                            PointerDot.SetDrawScale3D(vect(1.0, 1.0, 1.0));
                            PointerDot.bHidden = False;
                        }
                    }
                }
            }
        }
    }

    if ((HoverRow != LastHoverRow || bHoverRightHalf != bLastHoverRightHalf) && HoverRow >= 0) PulseDominant(0.12, 10);
    LastHoverRow = HoverRow;
    bLastHoverRightHalf = bHoverRightHalf;

    RefreshMapPreview();
    Snapshot();

    if (Poked && !bPokeLatchedMenu)
    {
        bPokeLatchedMenu = True;
        ExecuteSimpleRow(PokeHit);
        return;
    }

    CloseDown = (Rig.Tracking.Flags & 32) != 0;
    if (!Down) bSelectArmed = True;
    if (!CloseDown) bCloseArmed = True;

    if (bCloseArmed && CloseDown && !bClosePrevious)
    {
        bCloseArmed = False;
        bSpinDraggingChar = False;
        if (ActiveScreen == SCR_MAP_GALLERY) { ActiveScreen = SCR_LOBBY; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_CHAR_GALLERY) { ActiveScreen = CharReturnScreen; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_OPTIONS_LIST) { ActiveScreen = SCR_OPTIONS_HUB; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_OPTIONS_HUB) { ActiveScreen = OptionsReturnScreen; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_LOBBY) { bLobbyReady = False; LobbyCountdown = 0.0; ActiveScreen = LobbyReturnScreen; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_JOIN) { ActiveScreen = SCR_MAIN; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_CHEATS) { ActiveScreen = SCR_PAUSE; PulseDominant(0.20, 14); Snapshot(); }
        else if (bSafeRoomMode)
        {
            // NEVER allow B to close/remove the Safe Room main menu (prevents menu softlock!);
            // pressing B at root cleanly recenters the board in front of your current view.
            RecenterToHead();
            PulseDominant(0.16, 12);
            Snapshot();
        }
        else CloseMenu();
    }
    else if (bSelectArmed && Down && !bSelectPrevious)
    {
        if (bHoverLobbyChar && (ActiveScreen == SCR_LOBBY || ActiveScreen == SCR_CHAR_GALLERY))
        {
            bSpinDraggingChar = True;
            SpinDragStartRayYaw = float(Rig.DominantHandRotation().Yaw & 65535) * (6.2831853 / 65536.0);
            SpinDragStartCharYaw = LobbyCharYawOffset;
            bSelectArmed = False;
            PulseDominant(0.16, 12);
        }
        else if (ActiveScreen == SCR_MAP_GALLERY)
        {
            MaxScr = Max(0, TotalGridRows(TotalMapCount()) - GALLERY_VISIBLE_ROWS);
            PickIdx = MapScrollRow * GALLERY_COLS + HoverGalleryTile;
            if (HoverGalleryTile >= 0 && PickIdx < TotalMapCount())
            {
                MapIndex = PickIdx;
                ActiveScreen = SCR_LOBBY;
                bSelectArmed = False;
                PulseDominant(0.28, 22);
                RefreshMapPreview();
                Snapshot();
            }
            else if (HoverGalleryNav == 0)
            {
                MapScrollRow = Clamp(MapScrollRow - 1, 0, MaxScr);
                MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
                EnsureGalleryThumbsForScroll(MapScrollRow);
                bSelectArmed = False; PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverGalleryNav == 1)
            {
                MapScrollRow = Clamp(MapScrollRow + 1, 0, MaxScr);
                MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
                EnsureGalleryThumbsForScroll(MapScrollRow);
                bSelectArmed = False; PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverGalleryNav == 3)
            {
                MapScrollRow = ScrollRowFromTrackV(CursorV, TotalMapCount());
                MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
                EnsureGalleryThumbsForScroll(MapScrollRow);
                bSelectArmed = False; PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverGalleryNav == 2)
            {
                ActiveScreen = SCR_LOBBY;
                bSelectArmed = False; PulseDominant(0.20, 14); Snapshot();
            }
        }
        else if (ActiveScreen == SCR_CHAR_GALLERY)
        {
            MaxScr = Max(0, TotalGridRows(CharRecords.Length) - GALLERY_VISIBLE_ROWS);
            PickIdx = CharScrollRow * GALLERY_COLS + HoverGalleryTile;
            if (HoverGalleryTile >= 0 && PickIdx >= 0 && PickIdx < CharRecords.Length)
            {
                if (PickIdx == CharIndex)
                {
                    // Clicking the already-selected survivor confirms & returns cleanly
                    ActiveScreen = CharReturnScreen;
                }
                else
                {
                    SelectCharacter(PickIdx);
                }
                bSelectArmed = False;
                PulseDominant(0.28, 22);
                RefreshLobbyCharPreview();
                Snapshot();
            }
            else if (HoverGalleryNav == 0)
            {
                CharScrollRow = Clamp(CharScrollRow - 1, 0, MaxScr);
                bSelectArmed = False; PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverGalleryNav == 1)
            {
                CharScrollRow = Clamp(CharScrollRow + 1, 0, MaxScr);
                bSelectArmed = False; PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverGalleryNav == 3)
            {
                CharScrollRow = ScrollRowFromTrackV(CursorV, CharRecords.Length);
                bSelectArmed = False; PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverGalleryNav == 2)
            {
                ActiveScreen = CharReturnScreen;
                bSelectArmed = False; PulseDominant(0.20, 14); Snapshot();
            }
        }
        else if (ActiveScreen == SCR_LOBBY && HoverRow >= 0)
        {
            ExecuteLobbyWidget(HoverRow, bHoverRightHalf);
            bSelectArmed = False;
        }
        else if (ActiveScreen == SCR_OPTIONS_LIST && HoverRow >= 0)
        {
            if (HoverRow == 10)
            {
                OptionsScroll = ClampScrollOffset(OptionsScroll - 1, CategoryItemCount(OptionsCategory), OPTIONS_VISIBLE_ROWS);
                PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverRow == 11)
            {
                OptionsScroll = ClampScrollOffset(OptionsScroll + 1, CategoryItemCount(OptionsCategory), OPTIONS_VISIBLE_ROWS);
                PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverRow == 20)
            {
                ActiveScreen = SCR_OPTIONS_HUB; PulseDominant(0.22, 16); Snapshot();
            }
            else if (HoverRow == 21)
            {
                ActiveScreen = OptionsReturnScreen; PulseDominant(0.22, 16); Snapshot();
            }
            else if (HoverRow >= 0 && HoverRow < OPTIONS_VISIBLE_ROWS && (OptionsScroll + HoverRow) < CategoryItemCount(OptionsCategory))
            {
                ExecuteOptionItem(OptionsCategory, OptionsScroll + HoverRow);
            }
            bSelectArmed = False;
        }
        else if (ActiveScreen == SCR_JOIN && HoverRow >= 0)
        {
            ExecuteJoinKey(HoverRow);
            bSelectArmed = False;
        }
        else if (HoverRow >= 0)
        {
            ExecuteSimpleRow(HoverRow);
            bSelectArmed = False;
        }
    }
    bSelectPrevious = Down; bClosePrevious = CloseDown;
}

simulated function DrawCrosshair(ScriptedTexture Tex, color GoldCol)
{
    // Reticle rendered via 3D PointerDot with zero 1024x1024 ScriptedTexture redraw overhead.
}

simulated function DrawLobbyScreen(ScriptedTexture Tex, color GoldCol)
{
    local int I, YPos, SecsLeft, RosterCount;
    local color BorderRed, BrightRed, GreenEdge, GreenFill, Fill, Edge, Accent, Ink, ValInk;
    local string Labels[4], Vals[4], PlayerName, ReadyLabel, ModeTag;
    local Material Thumb, PIcon, Portrait;
    local PlayerReplicationInfo PRI;

    BorderRed = MakeColor(148, 24, 28);
    BrightRed = MakeColor(244, 54, 54);
    GreenEdge = MakeColor(62, 218, 132);
    GreenFill = MakeColor(18, 62, 36);

    DrawClassicKFPanel(Tex, 1024, 1024, 114);
    DrawFittedText(Tex, 38, 14, 580, 26, "KILLING FLOOR 1  //  MATCH LOBBY", SmallFont, MakeColor(196, 152, 152));
    if (bLobbyHostMode)
        DrawFittedText(Tex, 38, 44, 620, 56, "HOST MULTIPLAYER LOBBY", TitleFont, BrightRed);
    else
        DrawFittedText(Tex, 38, 44, 620, 56, "SOLO MATCH LOBBY", TitleFont, BrightRed);

    // Top-right Ready Status Badge
    if (bLobbyReady)
    {
        SecsLeft = Max(1, int(LobbyCountdown + 0.99));
        Tex.DrawTile(680, 26, 308, 64, 0, 0, 1, 1, White, GreenEdge);
        Tex.DrawTile(684, 30, 300, 56, 0, 0, 1, 1, White, GreenFill);
        DrawFittedText(Tex, 692, 32, 284, 52, "READY  (" $ SecsLeft $ "s)", KFBodyFont, MakeColor(235, 255, 240), True);
    }
    else
    {
        Tex.DrawTile(680, 26, 308, 64, 0, 0, 1, 1, White, BorderRed);
        Tex.DrawTile(684, 30, 300, 56, 0, 0, 1, 1, White, MakeColor(34, 14, 16));
        DrawFittedText(Tex, 692, 32, 284, 52, "WAITING TO READY", KFBodyFont, GoldCol, True);
    }

    // LEFT TOP: Squad Roster Box (X=36..514, Y=128..356)
    Tex.DrawTile(36, 128, 478, 228, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(39, 131, 472, 222, 0, 0, 1, 1, White, MakeColor(16, 12, 14));
    Tex.DrawTile(39, 131, 472, 36, 0, 0, 1, 1, White, MakeColor(48, 16, 18));

    RosterCount = 1;
    PlayerName = "SURVIVOR";
    if (Rig != None && Rig.PC != None && Rig.PC.PlayerReplicationInfo != None && Rig.PC.PlayerReplicationInfo.PlayerName != "")
        PlayerName = Caps(Rig.PC.PlayerReplicationInfo.PlayerName);
    if (bLobbyHostMode) ModeTag = "SQUAD ROSTER  (HOST CO-OP)";
    else ModeTag = "SQUAD ROSTER  (SOLO 1/1)";
    DrawFittedText(Tex, 50, 133, 450, 32, ModeTag, SmallFont, GoldCol);

    // Row 0: Local VR Player
    Tex.DrawTile(46, 174, 458, 48, 0, 0, 1, 1, White, MakeColor(28, 20, 22));
    DrawFittedText(Tex, 56, 178, 200, 40, PlayerName, SmallFont, MakeColor(246, 246, 250));
    DrawFittedText(Tex, 258, 178, 132, 40, ShortPerkNameAt(MenuPerkIndex), SmallFont, GoldCol, True);
    if (bLobbyReady) { ReadyLabel = "READY"; Ink = GreenEdge; }
    else { ReadyLabel = "NOT READY"; Ink = MakeColor(225, 92, 86); }
    DrawFittedText(Tex, 392, 178, 106, 40, ReadyLabel, TinyFont, Ink, False, True);

    // Additional connected players (when hosting MP)
    if (Level.GRI != None)
    {
        for (I = 0; I < Level.GRI.PRIArray.Length && RosterCount < 4; I++)
        {
            PRI = Level.GRI.PRIArray[I];
            if (PRI == None || (Rig != None && Rig.PC != None && PRI == Rig.PC.PlayerReplicationInfo)) continue;
            YPos = 174 + RosterCount * 48;
            Tex.DrawTile(46, YPos, 458, 42, 0, 0, 1, 1, White, MakeColor(22, 18, 20));
            DrawFittedText(Tex, 56, YPos + 4, 290, 34, Caps(PRI.PlayerName), SmallFont, MakeColor(218, 222, 230));
            if (PRI.bReadyToPlay) DrawFittedText(Tex, 360, YPos + 4, 138, 34, "READY", TinyFont, GreenEdge, False, True);
            else DrawFittedText(Tex, 360, YPos + 4, 138, 34, "JOINED", TinyFont, MakeColor(175, 180, 190), False, True);
            RosterCount++;
        }
    }
    if (RosterCount == 1)
    {
        if (bLobbyHostMode)
            DrawFittedText(Tex, 56, 244, 440, 88, "FRIENDS CAN JOIN VIA IP OR LAUNCHER CODE ONCE MATCH STARTS", TinyFont, MakeColor(166, 172, 184), True);
        else
            DrawFittedText(Tex, 56, 244, 440, 88, "CLICK MAP CARD TO CHANGE MAP  |  ADJUST SETTINGS BELOW + READY UP", TinyFont, MakeColor(166, 172, 184), True);
    }

    // LEFT BOTTOM: 4 Clean Match Setup Rows (single Map Select lives on the right Map Card!)
    Labels[0] = "DIFFICULTY"; Vals[0] = "< " $ DifficultyNameAt(DiffIndex) $ " >";
    Labels[1] = "LENGTH";     Vals[1] = GameLengthNameAt(GameLengthIndex);
    Labels[2] = "CHARACTER";  Vals[2] = CurrentCharacterLabel() $ "  >";
    Labels[3] = "CLASS";      Vals[3] = "< " $ PerkNameAt(MenuPerkIndex) $ " >";

    for (I = 0; I < 4; I++)
    {
        YPos = 374 + I * 116;
        Fill = MakeColor(22, 16, 18); Edge = MakeColor(118, 22, 26); Accent = MakeColor(176, 28, 32);
        Ink = MakeColor(216, 214, 218); ValInk = MakeColor(255, 242, 224);
        if (HoverRow == I)
        {
            Fill = MakeColor(148, 24, 28); Edge = GoldCol; Accent = GoldCol;
            Ink = MakeColor(255, 255, 255); ValInk = MakeColor(255, 240, 168);
        }
        Tex.DrawTile(36, YPos, 478, 100, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(39, YPos + 3, 472, 94, 0, 0, 1, 1, White, Fill);
        Tex.DrawTile(39, YPos + 3, 12, 94, 0, 0, 1, 1, White, Accent);
        DrawFittedText(Tex, 60, YPos + 6, 152, 88, Labels[I], KFBodyFont, Ink);
        DrawFittedText(Tex, 214, YPos + 6, 288, 88, Vals[I], TextFont, ValInk, False, True);
    }

    // RIGHT TOP: Single Unified Clickable Map Select Card (X=534..988, Y=128..426)
    Edge = BorderRed; Fill = MakeColor(20, 14, 16);
    if (HoverRow == 5) { Edge = GoldCol; Fill = MakeColor(116, 20, 24); }
    Tex.DrawTile(534, 128, 454, 298, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(538, 132, 446, 290, 0, 0, 1, 1, White, Fill);
    Thumb = MapThumbnails[MapIndex];
    if (Thumb == None) { EnsureSingleMapThumb(MapIndex); Thumb = MapThumbnails[MapIndex]; }
    if (Thumb != None)
    {
        if (Thumb.MaterialUSize() > 0 && Thumb.MaterialVSize() > 0)
            Tex.DrawTile(542, 136, 438, 232, 0, 0, Thumb.MaterialUSize(), Thumb.MaterialVSize(), Thumb, MakeColor(255, 255, 255));
        else
            Tex.DrawTile(542, 136, 438, 232, 0, 0, 512, 256, Thumb, MakeColor(255, 255, 255));
    }
    else
    {
        Tex.DrawTile(542, 136, 438, 232, 0, 0, 1, 1, White, MakeColor(16, 12, 14));
        DrawFittedText(Tex, 558, 214, 406, 68, MapAt(MapIndex), TitleFont, MakeColor(180, 128, 128), True);
    }
    DrawFittedText(Tex, 548, 374, 236, 42, MapAt(MapIndex), SmallFont, MakeColor(255, 255, 255));
    DrawFittedText(Tex, 788, 374, 190, 42, "SELECT MAP >", TinyFont, GoldCol, False, True);

    // RIGHT MIDDLE: Clickable Official KF1 Character Portrait + Selected Class Summary (X=534..988, Y=444..682)
    Edge = BorderRed; Fill = MakeColor(18, 14, 16);
    if (HoverRow == 10) { Edge = GoldCol; Fill = MakeColor(66, 18, 22); }
    Tex.DrawTile(534, 444, 454, 238, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(538, 448, 446, 230, 0, 0, 1, 1, White, Fill);
    Tex.DrawTile(538, 448, 446, 36, 0, 0, 1, 1, White, MakeColor(44, 16, 18));
    DrawFittedText(Tex, 550, 450, 260, 32, "SURVIVOR + CLASS", SmallFont, GoldCol);
    DrawFittedText(Tex, 810, 450, 166, 32, "GALLERY >", TinyFont, GoldCol, False, True);

    // Framed Official KF1 Character Portrait (KFPortraits.utx)
    Tex.DrawTile(548, 494, 132, 174, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(551, 497, 126, 168, 0, 0, 1, 1, White, MakeColor(14, 12, 14));
    Portrait = CurrentCharacterPortrait();
    if (Portrait != None && Portrait.MaterialUSize() > 0 && Portrait.MaterialVSize() > 0)
        Tex.DrawTile(551, 497, 126, 168, 0, 0, Portrait.MaterialUSize(), Portrait.MaterialVSize(), Portrait, MakeColor(255, 255, 255));
    else
        DrawFittedText(Tex, 555, 552, 118, 56, CurrentCharacterLabel(), TinyFont, MakeColor(180, 140, 140), True);

    // Survivor name, Perk icon + name, Difficulty/Length, 3D Spin hint
    DrawFittedText(Tex, 692, 494, 284, 38, CurrentCharacterLabel(), KFBodyFont, GoldCol);
    PIcon = PerkIcons[Clamp(MenuPerkIndex, 0, 6)];
    if (PIcon != None && PIcon.MaterialUSize() > 0 && PIcon.MaterialVSize() > 0)
        Tex.DrawTile(692, 540, 52, 52, 0, 0, PIcon.MaterialUSize(), PIcon.MaterialVSize(), PIcon, MakeColor(255, 238, 238));
    DrawFittedText(Tex, 754, 544, 222, 44, PerkNameAt(MenuPerkIndex), KFBodyFont, MakeColor(255, 255, 255));
    DrawFittedText(Tex, 692, 600, 284, 30, DifficultyNameAt(DiffIndex) $ "  /  " $ GameLengthNameAt(GameLengthIndex), TinyFont, MakeColor(204, 210, 220));
    if (bSpinDraggingChar)
        DrawFittedText(Tex, 692, 636, 284, 30, "SPINNING 3D SURVIVOR...", TinyFont, GoldCol);
    else if (bHoverLobbyChar)
        DrawFittedText(Tex, 692, 636, 284, 30, "HOLD TRIGGER + DRAG TO SPIN 360", TinyFont, GoldCol);
    else
        DrawFittedText(Tex, 692, 636, 284, 30, "POINT + DRAG 3D MODEL RIGHT TO SPIN", TinyFont, MakeColor(148, 222, 186));

    // RIGHT BOTTOM: BIG READY UP BUTTON (X=534..988, Y=698..832)
    if (bLobbyReady)
    {
        SecsLeft = Max(1, int(LobbyCountdown + 0.99));
        Fill = MakeColor(24, 112, 66); Edge = GoldCol; Ink = MakeColor(255, 255, 255);
        if (HoverRow == 6) { Fill = MakeColor(156, 36, 36); }
        Tex.DrawTile(534, 698, 454, 134, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(538, 702, 446, 126, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 548, 712, 426, 62, "STARTING IN " $ SecsLeft $ "...", TitleFont, Ink, True);
        DrawFittedText(Tex, 548, 778, 426, 38, "CLICK AGAIN TO UNREADY", SmallFont, GoldCol, True);
    }
    else
    {
        Fill = GreenFill; Edge = GreenEdge; Ink = MakeColor(240, 255, 244);
        if (HoverRow == 6) { Fill = MakeColor(32, 142, 84); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(534, 698, 454, 134, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(538, 702, 446, 126, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 548, 712, 426, 64, "READY UP", TitleFont, Ink, True);
        DrawFittedText(Tex, 548, 778, 426, 38, "LOCK IN LOADOUT + DEPLOY", SmallFont, MakeColor(192, 245, 212), True);
    }

    // BOTTOM 3 NAVIGATION BUTTONS (Y=858..958)
    Fill = MakeColor(38, 16, 18); Edge = BorderRed; Ink = MakeColor(238, 224, 224);
    if (HoverRow == 7) { Fill = MakeColor(156, 26, 30); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(36, 858, 300, 100, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(39, 861, 294, 94, 0, 0, 1, 1, White, Fill);
    if (LobbyReturnScreen == SCR_PAUSE) DrawFittedText(Tex, 48, 864, 276, 88, "< PAUSE MENU", KFBodyFont, Ink, True);
    else DrawFittedText(Tex, 48, 864, 276, 88, "< MAIN MENU", KFBodyFont, Ink, True);

    Fill = MakeColor(22, 16, 18); Edge = BorderRed; Ink = MakeColor(232, 236, 242);
    if (HoverRow == 8) { Fill = MakeColor(148, 24, 28); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(362, 858, 300, 100, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(365, 861, 294, 94, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 374, 864, 276, 88, "OPTIONS  >", KFBodyFont, Ink, True);

    Fill = MakeColor(14, 36, 48); Edge = MakeColor(48, 184, 232); Ink = MakeColor(222, 248, 255);
    if (HoverRow == 9) { Fill = MakeColor(22, 78, 106); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(688, 858, 300, 100, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(691, 861, 294, 94, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 700, 864, 276, 88, "3D RIG EDITOR", KFBodyFont, Ink, True);

    DrawCrosshair(Tex, GoldCol);
}

simulated function DrawOptionsListScreen(ScriptedTexture Tex, color GoldCol)
{
    local int I, ItemIdx, Total, MaxScr, YPos, ThumbY, ThumbH, TrackH;
    local color BorderRed, Fill, Edge, Accent, Ink, ValInk;
    local float Frac;

    BorderRed = MakeColor(138, 24, 28);
    Total = CategoryItemCount(OptionsCategory);
    OptionsScroll = ClampScrollOffset(OptionsScroll, Total, OPTIONS_VISIBLE_ROWS);
    MaxScr = Max(0, Total - OPTIONS_VISIBLE_ROWS);

    DrawClassicKFPanel(Tex, 1024, 1024, 178);
    DrawFittedText(Tex, 44, 20, 936, 28, "OPTIONS  //  SHOWING " $ (OptionsScroll + 1) $ "-" $ Min(Total, OptionsScroll + OPTIONS_VISIBLE_ROWS) $ " OF " $ Total, SmallFont, MakeColor(196, 152, 152));
    DrawFittedText(Tex, 44, 52, 936, 56, CategoryTitleAt(OptionsCategory), TitleFont, MakeColor(244, 52, 54));
    DrawFittedText(Tex, 44, 118, 936, 38, "USE ^ / v OR RIGHT THUMBSTICK TO SCROLL  |  CHANGES SAVE LIVE", TextFont, GoldCol);

    for (I = 0; I < OPTIONS_VISIBLE_ROWS; I++)
    {
        ItemIdx = OptionsScroll + I;
        YPos = 204 + I * 120;
        if (ItemIdx >= Total) continue;

        Fill = MakeColor(22, 16, 18); Edge = MakeColor(118, 22, 26); Accent = MakeColor(172, 28, 32);
        Ink = MakeColor(220, 218, 222); ValInk = MakeColor(255, 242, 222);
        if (HoverRow == I)
        {
            Fill = MakeColor(148, 24, 28); Edge = GoldCol; Accent = GoldCol;
            Ink = MakeColor(255, 255, 255); ValInk = MakeColor(255, 240, 168);
        }
        Tex.DrawTile(38, YPos, 836, 104, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(41, YPos + 3, 830, 98, 0, 0, 1, 1, White, Fill);
        Tex.DrawTile(41, YPos + 3, 14, 98, 0, 0, 1, 1, White, Accent);
        DrawFittedText(Tex, 70, YPos + 6, 386, 92, OptionItemLabel(OptionsCategory, ItemIdx), KFBodyFont, Ink);
        DrawFittedText(Tex, 464, YPos + 6, 392, 92, OptionItemValue(OptionsCategory, ItemIdx), KFBodyFont, ValInk, False, True);
    }

    // Right-edge Scroll Rail (X=892..986, Y=204..792)
    Fill = MakeColor(22, 16, 18); Edge = BorderRed; Ink = MakeColor(238, 240, 244);
    if (OptionsScroll <= 0) { Fill = MakeColor(16, 14, 16); Edge = MakeColor(62, 24, 26); Ink = MakeColor(96, 98, 106); }
    else if (HoverRow == 10) { Fill = MakeColor(156, 26, 30); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(892, 204, 94, 96, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(895, 207, 88, 90, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 898, 210, 82, 84, "^", TitleFont, Ink, True);

    // Track & proportional scroll thumb (Y=314..682)
    TrackH = 368;
    Tex.DrawTile(922, 314, 34, TrackH, 0, 0, 1, 1, White, MakeColor(28, 16, 18));
    if (MaxScr > 0)
    {
        ThumbH = Max(76, int(float(TrackH) * (float(OPTIONS_VISIBLE_ROWS) / float(Total))));
        Frac = float(OptionsScroll) / float(MaxScr);
        ThumbY = 314 + int(Frac * float(TrackH - ThumbH));
        Tex.DrawTile(924, ThumbY, 30, ThumbH, 0, 0, 1, 1, White, MakeColor(204, 38, 42));
        Tex.DrawTile(928, ThumbY + 4, 22, ThumbH - 8, 0, 0, 1, 1, White, GoldCol);
    }
    else
    {
        Tex.DrawTile(924, 318, 30, TrackH - 8, 0, 0, 1, 1, White, MakeColor(78, 26, 30));
    }

    Fill = MakeColor(22, 16, 18); Edge = BorderRed; Ink = MakeColor(238, 240, 244);
    if (OptionsScroll >= MaxScr) { Fill = MakeColor(16, 14, 16); Edge = MakeColor(62, 24, 26); Ink = MakeColor(96, 98, 106); }
    else if (HoverRow == 11) { Fill = MakeColor(156, 26, 30); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(892, 696, 94, 96, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(895, 699, 88, 90, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 898, 702, 82, 84, "v", TitleFont, Ink, True);

    // Bottom Navigation Bar (Y=846..952)
    Fill = MakeColor(28, 16, 18); Edge = BorderRed; Ink = MakeColor(236, 232, 236);
    if (HoverRow == 20) { Fill = MakeColor(148, 24, 28); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(38, 846, 458, 106, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(41, 849, 452, 100, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 56, 854, 422, 90, "< OPTIONS CATEGORIES", KFBodyFont, Ink, True);

    Fill = MakeColor(44, 16, 18); Edge = BorderRed; Ink = MakeColor(246, 224, 224);
    if (HoverRow == 21) { Fill = MakeColor(172, 28, 32); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(528, 846, 458, 106, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(531, 849, 452, 100, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 546, 854, 422, 90, "< BACK TO MENU", KFBodyFont, Ink, True);

    DrawCrosshair(Tex, GoldCol);
}

simulated function DrawJoinScreen(ScriptedTexture Tex, color GoldCol)
{
    local int I, Col, Row, KX, KY;
    local color BorderRed, Fill, Edge, Ink;
    local string DispAddr;

    BorderRed = MakeColor(138, 24, 28);
    DrawClassicKFPanel(Tex, 1024, 1024, 162);
    DrawFittedText(Tex, 44, 18, 936, 28, "KILLING FLOOR 1  //  CO-OP MULTIPLAYER", SmallFont, MakeColor(196, 152, 152));
    DrawFittedText(Tex, 44, 48, 936, 56, "JOIN MULTIPLAYER", TitleFont, MakeColor(244, 52, 54));
    if (JoinStatusNote != "")
        DrawFittedText(Tex, 44, 110, 936, 36, JoinStatusNote, TextFont, MakeColor(255, 112, 96));
    else
        DrawFittedText(Tex, 44, 110, 936, 36, "ENTER HOST IP:PORT BELOW  |  OR USE LAUNCHER JOIN CODE", TextFont, GoldCol);

    // Address display bar (Y=182..282)
    Tex.DrawTile(44, 182, 936, 100, 0, 0, 1, 1, White, GoldCol);
    Tex.DrawTile(48, 186, 928, 92, 0, 0, 1, 1, White, MakeColor(14, 12, 15));
    DispAddr = JoinAddressEdit;
    if (DispAddr == "") DispAddr = "(ENTER IP:PORT)";
    DrawFittedText(Tex, 68, 194, 888, 76, DispAddr, TitleFont, MakeColor(255, 250, 232), True);

    // 4x4 VR Numeric/IP Keypad (Y=306..746)
    for (I = 0; I < 16; I++)
    {
        Col = I % 4; Row = I / 4;
        KX = 44 + Col * 238;
        KY = 306 + Row * 114;
        Fill = MakeColor(24, 18, 20); Edge = BorderRed; Ink = MakeColor(238, 240, 244);
        if (Col == 3 || I == 14 || I == 15) { Fill = MakeColor(36, 22, 24); Ink = GoldCol; }
        if (HoverRow == I) { Fill = MakeColor(156, 26, 30); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(KX, KY, 220, 98, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(KX + 3, KY + 3, 214, 92, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, KX + 8, KY + 8, 204, 82, JoinKeyLabel(I), KFBodyFont, Ink, True);
    }

    // Bottom Connect & Back buttons (Y=780..882)
    Fill = MakeColor(18, 62, 36); Edge = MakeColor(62, 218, 132); Ink = MakeColor(240, 255, 244);
    if (HoverRow == 20) { Fill = MakeColor(32, 144, 84); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(44, 780, 542, 102, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(48, 784, 534, 94, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 62, 790, 506, 82, "CONNECT TO SERVER", TitleFont, Ink, True);

    Fill = MakeColor(44, 16, 18); Edge = BorderRed; Ink = MakeColor(246, 224, 224);
    if (HoverRow == 21) { Fill = MakeColor(172, 28, 32); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(614, 780, 366, 102, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(618, 784, 358, 94, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 628, 790, 338, 82, "< MAIN MENU", KFBodyFont, Ink, True);

    DrawFittedText(Tex, 44, 904, 936, 48, "TIP: FRIEND INVITE CODES (KFVR1:...) ALSO WORK DIRECTLY IN THE LAUNCHER JOIN TAB", SmallFont, MakeColor(176, 182, 192), True);
    DrawCrosshair(Tex, GoldCol);
}

simulated function DrawGalleryScrollRail(ScriptedTexture Tex, int CurRow, int TotalItems, color GoldCol)
{
    local int MaxRow, TrackH, ThumbH, ThumbY;
    local float Frac;
    local color BorderRed, Fill, Edge, Ink;

    BorderRed = MakeColor(138, 24, 28);
    MaxRow = Max(0, TotalGridRows(TotalItems) - GALLERY_VISIBLE_ROWS);

    // Scroll UP button (X=892..986, Y=162..258)
    Fill = MakeColor(22, 16, 18); Edge = BorderRed; Ink = MakeColor(238, 240, 244);
    if (CurRow <= 0) { Fill = MakeColor(16, 14, 16); Edge = MakeColor(62, 24, 26); Ink = MakeColor(96, 98, 106); }
    else if (HoverGalleryNav == 0) { Fill = MakeColor(156, 26, 30); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(892, 162, 94, 96, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(895, 165, 88, 90, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 898, 168, 82, 84, "^", TitleFont, Ink, True);

    // Scroll Track & Proportional Thumb (X=922..956, Y=272..758, height 486)
    TrackH = 486;
    Tex.DrawTile(922, 272, 34, TrackH, 0, 0, 1, 1, White, MakeColor(28, 16, 18));
    if (MaxRow > 0)
    {
        ThumbH = Max(72, int(float(TrackH) * (float(GALLERY_VISIBLE_ROWS) / float(TotalGridRows(TotalItems)))));
        Frac = float(CurRow) / float(MaxRow);
        ThumbY = 272 + int(Frac * float(TrackH - ThumbH));
        Edge = MakeColor(204, 38, 42);
        if (HoverGalleryNav == 3) Edge = GoldCol;
        Tex.DrawTile(924, ThumbY, 30, ThumbH, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(928, ThumbY + 4, 22, ThumbH - 8, 0, 0, 1, 1, White, GoldCol);
    }
    else
    {
        Tex.DrawTile(924, 276, 30, TrackH - 8, 0, 0, 1, 1, White, MakeColor(78, 26, 30));
    }

    // Scroll DOWN button (X=892..986, Y=772..868)
    Fill = MakeColor(22, 16, 18); Edge = BorderRed; Ink = MakeColor(238, 240, 244);
    if (CurRow >= MaxRow) { Fill = MakeColor(16, 14, 16); Edge = MakeColor(62, 24, 26); Ink = MakeColor(96, 98, 106); }
    else if (HoverGalleryNav == 1) { Fill = MakeColor(156, 26, 30); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(892, 772, 94, 96, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(895, 775, 88, 90, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 898, 778, 82, 84, "v", TitleFont, Ink, True);
}

simulated function DrawCharGalleryScreen(ScriptedTexture Tex, color GoldCol)
{
    local int I, Col, Row, TileX, TileY, Idx, MaxRow, TotalChars, FirstShown, LastShown;
    local color Ink, Fill, RowBorder;
    local Material Portrait;
    local string HoverName, BackLabel;

    TotalChars = CharRecords.Length;
    MaxRow = Max(0, TotalGridRows(TotalChars) - GALLERY_VISIBLE_ROWS);
    CharScrollRow = Clamp(CharScrollRow, 0, MaxRow);
    FirstShown = Min(TotalChars, CharScrollRow * GALLERY_COLS + 1);
    LastShown = Min(TotalChars, CharScrollRow * GALLERY_COLS + 9);

    DrawClassicKFPanel(Tex, 1024, 1024, 146);
    DrawFittedText(Tex, 44, 20, 936, 26, "KILLING FLOOR 1  //  SURVIVOR GALLERY (" $ FirstShown $ "-" $ LastShown $ " OF " $ TotalChars $ ")", SmallFont, MakeColor(196, 152, 152));
    DrawFittedText(Tex, 44, 50, 936, 48, "CHARACTER SELECT", TitleFont, MakeColor(244, 52, 54));
    if (HoverGalleryTile >= 0 && (CharScrollRow * GALLERY_COLS + HoverGalleryTile) < TotalChars)
    {
        HoverName = FormatCharacterName(CharRecords[CharScrollRow * GALLERY_COLS + HoverGalleryTile].DefaultName);
        DrawFittedText(Tex, 44, 102, 936, 34, "CLICK TO EQUIP:  " $ HoverName $ "  |  DRAG 3D MODEL RIGHT TO SPIN", TextFont, GoldCol);
    }
    else
    {
        DrawFittedText(Tex, 44, 102, 936, 34, "CURRENT: " $ CurrentCharacterLabel() $ "  |  SCROLL WITH ^ / v OR THUMBSTICK", TextFont, GoldCol);
    }

    for (I = 0; I < 9; I++)
    {
        Idx = CharScrollRow * GALLERY_COLS + I;
        if (Idx >= TotalChars) continue;
        Col = I % GALLERY_COLS; Row = I / GALLERY_COLS;
        TileX = 36 + Col * 282; TileY = 162 + Row * 240;
        RowBorder = MakeColor(118, 22, 26); Fill = MakeColor(24, 16, 18); Ink = MakeColor(232, 232, 236);
        if (Idx == CharIndex) { RowBorder = MakeColor(62, 218, 132); Fill = MakeColor(18, 56, 34); Ink = MakeColor(242, 255, 246); }
        if (HoverGalleryTile == I) { RowBorder = GoldCol; Fill = MakeColor(148, 24, 28); Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(TileX, TileY, 266, 226, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(TileX + 4, TileY + 4, 258, 218, 0, 0, 1, 1, White, Fill);
        // Dark matte behind portrait so native 256x512 portraits frame cleanly with zero stretching!
        Tex.DrawTile(TileX + 8, TileY + 8, 250, 168, 0, 0, 1, 1, White, MakeColor(14, 11, 13));
        Portrait = CharacterPortraitAt(Idx);
        if (Portrait != None && Portrait.MaterialUSize() > 0 && Portrait.MaterialVSize() > 0)
            Tex.DrawTile(TileX + 70, TileY + 10, 126, 164, 0, 0, Portrait.MaterialUSize(), Portrait.MaterialVSize(), Portrait, MakeColor(255, 255, 255));
        else
            DrawFittedText(Tex, TileX + 16, TileY + 62, 234, 56, FormatCharacterName(CharRecords[Idx].DefaultName), SmallFont, MakeColor(170, 130, 130), True);

        if (Idx == CharIndex)
        {
            Tex.DrawTile(TileX + 8, TileY + 8, 118, 26, 0, 0, 1, 1, White, MakeColor(20, 108, 58));
            DrawFittedText(Tex, TileX + 12, TileY + 8, 110, 26, "SELECTED", TinyFont, MakeColor(255, 255, 255), True);
        }
        DrawFittedText(Tex, TileX + 10, TileY + 180, 246, 40, FormatCharacterName(CharRecords[Idx].DefaultName), SmallFont, Ink, True);
    }

    DrawGalleryScrollRail(Tex, CharScrollRow, TotalChars, GoldCol);

    Fill = MakeColor(22, 16, 17); RowBorder = MakeColor(118, 22, 26); Ink = MakeColor(232, 236, 240);
    if (CharScrollRow <= 0) { Fill = MakeColor(16, 14, 16); RowBorder = MakeColor(62, 24, 26); Ink = MakeColor(96, 98, 106); }
    else if (HoverGalleryNav == 0) { Fill = MakeColor(148, 24, 28); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(36, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
    Tex.DrawTile(39, 897, 294, 82, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 48, 897, 276, 82, "^ SCROLL UP", KFBodyFont, Ink, True);

    Fill = MakeColor(22, 16, 17); RowBorder = MakeColor(118, 22, 26); Ink = MakeColor(232, 236, 240);
    if (CharScrollRow >= MaxRow) { Fill = MakeColor(16, 14, 16); RowBorder = MakeColor(62, 24, 26); Ink = MakeColor(96, 98, 106); }
    else if (HoverGalleryNav == 1) { Fill = MakeColor(148, 24, 28); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(362, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
    Tex.DrawTile(365, 897, 294, 82, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 374, 897, 276, 82, "v SCROLL DOWN", KFBodyFont, Ink, True);

    if (CharReturnScreen == SCR_OPTIONS_LIST) BackLabel = "< OPTIONS";
    else BackLabel = "< DONE / LOBBY";
    Fill = MakeColor(20, 68, 40); RowBorder = MakeColor(62, 218, 132); Ink = MakeColor(240, 255, 244);
    if (HoverGalleryNav == 2) { Fill = MakeColor(32, 142, 84); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(688, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
    Tex.DrawTile(691, 897, 294, 82, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 700, 897, 276, 82, BackLabel, KFBodyFont, Ink, True);
    DrawCrosshair(Tex, GoldCol);
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local int I, YPos, SplitPos, Col, Row, TileX, TileY, Idx, MaxRow, Count, StartY, Pitch, Height, FirstShown, LastShown;
    local color Ink, ValInk, Fill, Accent, RowBorder, GoldCol;
    local Material Thumb;
    local string SimpleLabels[7], SimpleSubs[7];
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;
    GoldCol = MakeColor(255, 214, 110);

    if (ActiveScreen == SCR_LOBBY) { DrawLobbyScreen(Tex, GoldCol); return; }
    if (ActiveScreen == SCR_OPTIONS_LIST) { DrawOptionsListScreen(Tex, GoldCol); return; }
    if (ActiveScreen == SCR_JOIN) { DrawJoinScreen(Tex, GoldCol); return; }
    if (ActiveScreen == SCR_CHAR_GALLERY) { DrawCharGalleryScreen(Tex, GoldCol); return; }

    if (ActiveScreen == SCR_MAP_GALLERY)
    {
        MaxRow = Max(0, TotalGridRows(TotalMapCount()) - GALLERY_VISIBLE_ROWS);
        MapScrollRow = Clamp(MapScrollRow, 0, MaxRow);
        FirstShown = Min(TotalMapCount(), MapScrollRow * GALLERY_COLS + 1);
        LastShown = Min(TotalMapCount(), MapScrollRow * GALLERY_COLS + 9);

        DrawClassicKFPanel(Tex, 1024, 1024, 146);
        DrawFittedText(Tex, 44, 20, 936, 26, "KILLING FLOOR 1  //  MAP GALLERY (" $ FirstShown $ "-" $ LastShown $ " OF " $ TotalMapCount() $ ")", SmallFont, MakeColor(196, 152, 152));
        DrawFittedText(Tex, 44, 50, 936, 48, "MAP SELECT", TitleFont, MakeColor(244, 52, 54));
        if (HoverGalleryTile >= 0 && (MapScrollRow * GALLERY_COLS + HoverGalleryTile) < TotalMapCount())
            DrawFittedText(Tex, 44, 102, 936, 34, "CLICK TO SELECT:  " $ MapAt(MapScrollRow * GALLERY_COLS + HoverGalleryTile), TextFont, GoldCol);
        else
            DrawFittedText(Tex, 44, 102, 936, 34, "CURRENT: " $ MapAt(MapIndex) $ "  |  SCROLL WITH ^ / v OR THUMBSTICK", TextFont, GoldCol);

        for (I = 0; I < 9; I++)
        {
            Idx = MapScrollRow * GALLERY_COLS + I;
            if (Idx >= TotalMapCount()) continue;
            Col = I % GALLERY_COLS; Row = I / GALLERY_COLS;
            TileX = 36 + Col * 282; TileY = 162 + Row * 240;
            RowBorder = MakeColor(118, 22, 26); Fill = MakeColor(24, 16, 18); Ink = MakeColor(232, 232, 236);
            if (Idx == MapIndex) { RowBorder = MakeColor(62, 218, 132); Fill = MakeColor(18, 56, 34); Ink = MakeColor(242, 255, 246); }
            if (HoverGalleryTile == I) { RowBorder = GoldCol; Fill = MakeColor(148, 24, 28); Ink = MakeColor(255, 255, 255); }
            Tex.DrawTile(TileX, TileY, 266, 226, 0, 0, 1, 1, White, RowBorder);
            Tex.DrawTile(TileX + 4, TileY + 4, 258, 218, 0, 0, 1, 1, White, Fill);
            Thumb = MapThumbnails[Idx];
            if (Thumb != None && Thumb.MaterialUSize() > 0 && Thumb.MaterialVSize() > 0)
                Tex.DrawTile(TileX + 6, TileY + 6, 254, 168, 0, 0, Thumb.MaterialUSize(), Thumb.MaterialVSize(), Thumb, MakeColor(255, 255, 255));
            else
            {
                Tex.DrawTile(TileX + 6, TileY + 6, 254, 168, 0, 0, 1, 1, White, MakeColor(18, 14, 16));
                DrawFittedText(Tex, TileX + 16, TileY + 62, 234, 56, MapAt(Idx), KFBodyFont, MakeColor(170, 130, 130), True);
            }
            if (Idx == MapIndex)
            {
                Tex.DrawTile(TileX + 6, TileY + 6, 118, 26, 0, 0, 1, 1, White, MakeColor(20, 108, 58));
                DrawFittedText(Tex, TileX + 10, TileY + 6, 110, 26, "SELECTED", TinyFont, MakeColor(255, 255, 255), True);
            }
            DrawFittedText(Tex, TileX + 10, TileY + 178, 246, 42, MapAt(Idx), SmallFont, Ink, True);
        }

        DrawGalleryScrollRail(Tex, MapScrollRow, TotalMapCount(), GoldCol);

        Fill = MakeColor(22, 16, 17); RowBorder = MakeColor(118, 22, 26); Ink = MakeColor(232, 236, 240);
        if (MapScrollRow <= 0) { Fill = MakeColor(16, 14, 16); RowBorder = MakeColor(62, 24, 26); Ink = MakeColor(96, 98, 106); }
        else if (HoverGalleryNav == 0) { Fill = MakeColor(148, 24, 28); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(36, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(39, 897, 294, 82, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 48, 897, 276, 82, "^ SCROLL UP", KFBodyFont, Ink, True);

        Fill = MakeColor(22, 16, 17); RowBorder = MakeColor(118, 22, 26); Ink = MakeColor(232, 236, 240);
        if (MapScrollRow >= MaxRow) { Fill = MakeColor(16, 14, 16); RowBorder = MakeColor(62, 24, 26); Ink = MakeColor(96, 98, 106); }
        else if (HoverGalleryNav == 1) { Fill = MakeColor(148, 24, 28); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(362, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(365, 897, 294, 82, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 374, 897, 276, 82, "v SCROLL DOWN", KFBodyFont, Ink, True);

        Fill = MakeColor(52, 18, 20); RowBorder = MakeColor(178, 36, 40); Ink = MakeColor(255, 228, 228);
        if (HoverGalleryNav == 2) { Fill = MakeColor(178, 32, 36); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(688, 894, 300, 88, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(691, 897, 294, 82, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 700, 897, 276, 82, "< LOBBY", KFBodyFont, Ink, True);
        DrawCrosshair(Tex, GoldCol);
        return;
    }

    // Simple 5-row (Main / Pause / Options Hub) or 7-row (Cheats) classic KF1 panel
    Count = SimpleRowCount();
    if (Count == 7) { StartY = 210; Pitch = 108; Height = 88; }
    else { StartY = 216; Pitch = 148; Height = 122; }

    if (ActiveScreen == SCR_MAIN)
    {
        TitleLine = "MAIN MENU";
        HintLine = "KFVR " $ class'KFVRBodyReplica'.static.GetModVersion() $ "  |  POINT + TRIGGER OR POKE ANY BUTTON";
        SimpleLabels[0] = "SOLO";                    SimpleSubs[0] = "CONFIGURE MAP, CHARACTER + CLASS IN MATCH LOBBY";
        SimpleLabels[1] = "HOST MULTIPLAYER";        SimpleSubs[1] = "OPEN CO-OP LISTEN LOBBY FOR FRIENDS";
        SimpleLabels[2] = "JOIN MULTIPLAYER";        SimpleSubs[2] = "CONNECT TO A SERVER IP:PORT";
        SimpleLabels[3] = "OPTIONS  >";              SimpleSubs[3] = "CONTROLS, RELOADS, RIG, HUD, OPTICS + BODY";
        SimpleLabels[4] = "FIRING RANGE (SANDBOX)";  SimpleSubs[4] = "INSTANT TRADER + 50,000 DOSH + RANGE TARGETS";
    }
    else if (ActiveScreen == SCR_PAUSE)
    {
        if (bSoloPaused) TitleLine = "PAUSE MENU  [PAUSED]";
        else TitleLine = "PAUSE MENU";
        HintLine = "LEFT MENU / B TO RESUME  |  WALK AWAY TO AUTO-CLOSE";
        SimpleLabels[0] = "RESUME MATCH";               SimpleSubs[0] = "RETURN TO COMBAT";
        SimpleLabels[1] = "MATCH LOBBY / NEW MATCH  >"; SimpleSubs[1] = "CHANGE MAP, DIFFICULTY, CHARACTER OR CLASS";
        SimpleLabels[2] = "OPTIONS  >";                 SimpleSubs[2] = "CONTROLS, RELOADS, RIG, HUD, OPTICS + BODY";
        SimpleLabels[3] = "TESTING CHEATS / RANGE  >";  SimpleSubs[3] = "SOLO GOD MODE, INF AMMO, TRADER + TARGETS";
        SimpleLabels[4] = "RETURN TO MAIN MENU";        SimpleSubs[4] = "LEAVE MATCH + OPEN SAFE ROOM MAIN MENU";
    }
    else if (ActiveScreen == SCR_OPTIONS_HUB)
    {
        TitleLine = "VR OPTIONS";
        HintLine = "CHOOSE A CATEGORY  |  EVERY SUB-MENU IS A SCROLLABLE LIST";
        for (I = 0; I < 4; I++)
        {
            SimpleLabels[I] = CategoryTitleAt(I) $ "  >";
            SimpleSubs[I] = CategorySubtitleAt(I);
        }
        SimpleLabels[4] = "<  BACK";
        SimpleSubs[4] = "RETURN TO PREVIOUS SCREEN";
    }
    else
    {
        TitleLine = "TESTING CHEATS / RANGE";
        if (Level.NetMode != NM_Standalone)
        {
            HintLine = "CHEATS ARE AVAILABLE IN SOLO / STANDALONE ONLY";
            SimpleLabels[0] = "GOD MODE:  SOLO ONLY";
            SimpleLabels[1] = "INFINITE AMMO:  SOLO ONLY";
            SimpleLabels[2] = "INFINITE DOSH (50K):  SOLO ONLY";
            SimpleLabels[3] = "ENEMIES IGNORE YOU:  SOLO ONLY";
            SimpleLabels[4] = "OPEN TRADER HERE:  SOLO ONLY";
            SimpleLabels[5] = "SPAWN SHOOTING TARGETS:  SOLO ONLY";
            SimpleLabels[6] = "<  BACK TO PAUSE MENU";
        }
        else
        {
            HintLine = "STANDALONE WEAPON TESTING & SANDBOX CHEATS";
            if (Rig != None && Rig.PC != None && Rig.PC.bGodMode) SimpleLabels[0] = "GOD MODE:  ON"; else SimpleLabels[0] = "GOD MODE:  OFF";
            if (Rig != None && Rig.bCheatInfAmmo) SimpleLabels[1] = "INFINITE AMMO:  ON"; else SimpleLabels[1] = "INFINITE AMMO:  OFF";
            if (Rig != None && Rig.bCheatInfDosh) SimpleLabels[2] = "INFINITE DOSH (50K):  ON"; else SimpleLabels[2] = "INFINITE DOSH (50K):  OFF";
            if (Rig != None && Rig.bCheatGhost) SimpleLabels[3] = "ENEMIES IGNORE YOU:  ON"; else SimpleLabels[3] = "ENEMIES IGNORE YOU:  OFF";
            SimpleLabels[4] = "OPEN TRADER HERE (ANYWHERE)";
            SimpleLabels[5] = "SPAWN SHOOTING RANGE TARGETS";
            SimpleLabels[6] = "<  BACK TO PAUSE MENU";
        }
    }

    DrawClassicKFPanel(Tex, 1024, 1024, 178);
    DrawFittedText(Tex, 48, 22, 928, 28, "KILLING FLOOR 1  //  NATIVE VR", SmallFont, MakeColor(196, 152, 152));
    DrawFittedText(Tex, 48, 54, 928, 60, TitleLine, TitleFont, MakeColor(244, 52, 54));
    DrawFittedText(Tex, 48, 122, 928, 38, HintLine, TextFont, MakeColor(208, 198, 198));

    for (I = 0; I < Count; I++)
    {
        YPos = StartY + I * Pitch;
        Fill = MakeColor(22, 16, 17);
        RowBorder = MakeColor(118, 22, 26);
        Accent = MakeColor(168, 26, 30);
        Ink = MakeColor(232, 228, 232);
        ValInk = MakeColor(255, 244, 232);

        if ((ActiveScreen == SCR_MAIN && I == 0) || (ActiveScreen == SCR_PAUSE && I == 0))
        {
            Fill = MakeColor(18, 58, 36); RowBorder = MakeColor(62, 186, 114);
            Accent = MakeColor(62, 218, 132); Ink = MakeColor(242, 255, 246);
        }
        else if (ActiveScreen == SCR_MAIN && I == 4)
        {
            Fill = MakeColor(52, 34, 14); RowBorder = MakeColor(196, 146, 48);
            Accent = MakeColor(245, 192, 62); Ink = MakeColor(255, 244, 214);
        }
        if (HoverRow == I)
        {
            Fill = MakeColor(148, 24, 28); RowBorder = GoldCol; Accent = GoldCol;
            Ink = MakeColor(255, 255, 255); ValInk = MakeColor(255, 238, 164);
            if ((ActiveScreen == SCR_MAIN && I == 0) || (ActiveScreen == SCR_PAUSE && I == 0))
                Fill = MakeColor(32, 138, 84);
        }

        Tex.DrawTile(38, YPos - 2, 948, Height + 4, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(41, YPos + 1, 942, Height - 2, 0, 0, 1, 1, White, Fill);
        Tex.DrawTile(41, YPos + 1, 14, Height - 2, 0, 0, 1, 1, White, Accent);

        if (Count == 5 && SimpleSubs[I] != "")
        {
            DrawFittedText(Tex, 76, YPos + 10, 884, 58, SimpleLabels[I], TitleFont, Ink, True);
            DrawFittedText(Tex, 76, YPos + 70, 884, 38, SimpleSubs[I], TextFont, MakeColor(204, 208, 218), True);
        }
        else
        {
            SplitPos = InStr(SimpleLabels[I], ":  ");
            if (SplitPos > 0)
            {
                DrawFittedText(Tex, 76, YPos, 430, Height, Left(SimpleLabels[I], SplitPos), KFBodyFont, Ink);
                DrawFittedText(Tex, 514, YPos, 446, Height, Mid(SimpleLabels[I], SplitPos + 3), KFBodyFont, ValInk, False, True);
            }
            else
            {
                DrawFittedText(Tex, 76, YPos, 884, Height, SimpleLabels[I], TitleFont, Ink, True);
            }
        }
    }

    DrawCrosshair(Tex, GoldCol);
}

simulated function Destroyed()
{
    local int I;
    CloseMenu();
    for (I = 0; I < 27; I++) MapThumbnails[I] = None;
    for (I = 0; I < 7; I++) PerkIcons[I] = None;
    if (PointerBeam != None) { PointerBeam.Skins[0] = None; PointerBeam.Destroy(); PointerBeam = None; }
    if (PointerDot != None) { PointerDot.Skins[0] = None; PointerDot.Destroy(); PointerDot = None; }
    if (LobbyCharPreview != None) { LobbyCharPreview.Destroy(); LobbyCharPreview = None; }
    if (LobbyCharPedestal != None) { LobbyCharPedestal.Skins[0] = None; LobbyCharPedestal.Destroy(); LobbyCharPedestal = None; }
    LobbyCharMesh = None;
    if (MapPreviewScreen != None) { MapPreviewScreen.Skins[0] = None; MapPreviewScreen.Destroy(); MapPreviewScreen = None; }
    if (MapPreviewFrame != None) { MapPreviewFrame.Skins[0] = None; MapPreviewFrame.Destroy(); MapPreviewFrame = None; }
    if (MapPreviewHeader != None) { MapPreviewHeader.Skins[0] = None; MapPreviewHeader.Destroy(); MapPreviewHeader = None; }
    if (BeamMaterial != None) { BeamMaterial.Material = None; BeamMaterial = None; }
    if (MapPreviewMat != None) { MapPreviewMat.Material = None; MapPreviewMat = None; }
    BeamColor = None; DotColor = None; PedestalColor = None; PreviewFrameColor = None; PreviewAccentColor = None; PreviewFallbackColor = None;
    Super.Destroyed();
}
