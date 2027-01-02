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
const SCR_CLASS_SELECT = 9;
const SCR_MATCH_END    = 10;
const SCR_MAP_VOTE     = 11;

const OPTIONS_VISIBLE_ROWS = 5;
const GALLERY_VISIBLE_ROWS = 3;
const GALLERY_COLS         = 3;

var int ActiveScreen, OptionsReturnScreen, LobbyReturnScreen, CharReturnScreen;
var int OptionsCategory, OptionsScroll;
var bool bOpen, bSafeRoomMode, bChurchHubFixed, bLaserHoverBoard, bSoloPaused, bNeedsRecenterOnWake;
var bool bLobbyHostMode, bLobbySandboxMode, bLobbyReady;
var string SelectedCharName;
var float LobbyCountdown, SavedTimeDilation, LastUpdateRealTime;
var int GameLengthIndex; // 0=Short (4), 1=Medium (7), 2=Long (10)

var bool bPokeLatchedMenu, bSelectArmed, bSelectPrevious, bCloseArmed, bClosePrevious;
var bool bStickUpPrev, bStickDownPrev;
var array<xUtil.PlayerRecord> CharRecords;
var int CharIndex;
var int HoverRow, LastHoverRow;
var bool bHoverRightHalf, bLastHoverRightHalf;
var int MapIndex, DiffIndex, ModeIndex, MenuPerkIndex;
var int MapGalleryPage, MapScrollRow, CharScrollRow;
var int HoverGalleryTile, HoverGalleryNav;
var array<string> InstalledMaps;
var array<byte> InstalledMapKinds;      // 0=Official Survival, 1=Official Objective (KFO), 2=Custom/Workshop
var array<int> FilteredMapIndices;      // Indices into InstalledMaps matching MapFilterMode
var int MapFilterMode;                  // 0=ALL, 1=CUSTOM ONLY
var array<Material> DynMapThumbnails;
var array<byte> DynMapThumbLoaded;
var string SelectedMapName;
var byte MatchEndType; // 1 = Squad Wiped / Defeat, 2 = Victory / Boss Defeated
var string LocalVotedMap;
var bool bLocalVoteStarted;
var float LocalVoteCountdown;
var bool bWorkshopSyncRequested;
var string LastWorkshopCompletedTitle;
var Material PerkIcons[7];
var Material PerkGoldIcons[7];
var byte PerkIconsLoaded;
var string JoinAddressEdit, JoinStatusNote;
var string TitleLine, HintLine;
var float CursorU, CursorV;
var KFVRHoloFrame PointerBeam, PointerDot, MapPreviewScreen, MapPreviewFrame, MapPreviewHeader;
var ConstantColor BeamColor, DotColor, PreviewFrameColor, PreviewAccentColor, PreviewFallbackColor;
var FinalBlend BeamMaterial, MapPreviewMat;
var int LoadedPreviewMapIndex;
var vector BoardAnchor;

static function vector ChurchAltarMenuLocation()
{
    // Fixed squarely in front of the pulpit/altar on the KF-WestLondon Church stage!
    return vect(-2335.0, 305.0, -3692.0);
}

static function rotator ChurchAltarMenuRotation()
{
    // Facing straight -X down the central red carpet aisle toward spawn (ZERO rotation!)
    return rot(0, 32768, 0);
}

static function string BuildChurchHubUrl(bool bListenHost, bool bNativeHands, bool bPhysReloads)
{
    local string Url;
    Url = "KF-WestLondon.rom?Game=KFMod.KFGameType?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=2?KFVRMenu=1?KFVRSandbox=0";
    if (bListenHost) Url = Url $ "?KFVRHostLobby=1?Listen";
    if (bNativeHands) Url = Url $ "?KFVRNativeHands=1";
    if (bPhysReloads) Url = Url $ "?KFVRPhysicalReloads=1";
    return Url;
}

static function bool CanEditHostMatchSettings(LevelInfo.ENetMode NetMode)
{
    return NetMode != NM_Client;
}

static function bool CanForceStartMatch(LevelInfo.ENetMode NetMode)
{
    return NetMode == NM_ListenServer;
}

// Split stock KFVeterancyTypes.LevelEffects[Level] pipe-delimited string into crisp display lines.
static function int SplitPerkEffects(string RawEffects, out array<string> OutLines)
{
    local string Rest, Seg;
    local int Bar;
    OutLines.Length = 0;
    Rest = RawEffects;
    while (Len(Rest) > 0)
    {
        Bar = InStr(Rest, "|");
        if (Bar >= 0)
        {
            Seg = Left(Rest, Bar);
            Rest = Mid(Rest, Bar + 1);
        }
        else
        {
            Seg = Rest;
            Rest = "";
        }
        while (Len(Seg) > 0 && Left(Seg, 1) == " ") Seg = Mid(Seg, 1);
        while (Len(Seg) > 0 && Right(Seg, 1) == " ") Seg = Left(Seg, Len(Seg) - 1);
        if (Seg != "")
            OutLines[OutLines.Length] = Seg;
    }
    return OutLines.Length;
}

static function int TotalMapCount()
{
    return 27;
}

static function string StripMapExtension(string RawName)
{
    local int DotPos;
    if (Len(RawName) >= 4)
    {
        if (Right(Caps(RawName), 4) == ".ROM" || Right(Caps(RawName), 4) == ".UT2")
            return Left(RawName, Len(RawName) - 4);
    }
    DotPos = InStr(Caps(RawName), ".ROM");
    if (DotPos > 0) return Left(RawName, DotPos);
    return RawName;
}

static function bool IsExcludedSystemMap(string MapName)
{
    local string U;
    U = Caps(StripMapExtension(MapName));
    if (U == "" || InStr(U, ".") >= 0) return True;
    if (U == "ENTRY" || U == "KFINTRO" || U == "KF-INTRO" || U == "KF-MENU" || U == "AUTOPLAY" || U == "NOENTRY")
        return True;
    return False;
}

static function bool IsObjectiveMapName(string MapName)
{
    return Caps(Left(StripMapExtension(MapName), 4)) == "KFO-";
}

static function string GameTypeForMap(string MapName)
{
    if (IsObjectiveMapName(MapName))
        return "KFStoryGame.KFStoryGameInfo";
    return "KFMod.KFGameType";
}

static function int OfficialSurvivalCount()
{
    return 34;
}

static function string OfficialSurvivalMapAt(int Idx)
{
    if (Idx < 27) return MapAt(Idx);
    if (Idx == 27) return "KF-Clandestine";
    if (Idx == 28) return "KF-EvilSantasLair";
    if (Idx == 29) return "KF-Forgotten";
    if (Idx == 30) return "KF-Hell";
    if (Idx == 31) return "KF-IceCave";
    if (Idx == 32) return "KF-SirensBelch";
    return "KF-Deck16";
}

static function int OfficialObjectiveCount()
{
    return 3;
}

static function string OfficialObjectiveMapAt(int Idx)
{
    if (Idx == 0) return "KFO-FrightYard";
    if (Idx == 1) return "KFO-Steamland";
    return "KFO-Transit";
}

// 0 = Official Survival, 1 = Official Objective (KFO), 2 = Custom / Steam Workshop
static function byte ClassifyMapKind(string MapName)
{
    local int I;
    local string Clean;
    Clean = StripMapExtension(MapName);
    for (I = 0; I < OfficialSurvivalCount(); I++)
        if (Clean ~= OfficialSurvivalMapAt(I)) return 0;
    for (I = 0; I < OfficialObjectiveCount(); I++)
        if (Clean ~= OfficialObjectiveMapAt(I)) return 1;
    return 2;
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

static function bool IsMainMenuRowDisabled(int Row, LevelInfo.ENetMode NetMode)
{
    return NetMode != NM_Client && (Row == 2 || Row == 3);
}

static function string BuildDeployUrlForMap(string MapName, int DiffIdx, int ModeIdx, bool bNativeHands, bool bPhysReloads, optional int LengthIdx, optional int PerkIdxPlusOne)
{
    local string Url, CleanMap;
    ModeIdx = ModeIdx % 3; if (ModeIdx < 0) ModeIdx += 3;
    CleanMap = StripMapExtension(MapName);
    if (CleanMap == "") CleanMap = MapAt(0);
    Url = CleanMap $ ".rom?Game=" $ GameTypeForMap(CleanMap) $ "?Mutator=KFVRGameplay.KFVRDevMutator?Difficulty=" $ DifficultyValueAt(DiffIdx) $ "?KFVRMenu=0";
    if (LengthIdx >= 0 && LengthIdx <= 2) Url = Url $ "?GameLength=" $ LengthIdx;
    if (ModeIdx == 1) Url = Url $ "?Listen";
    if (ModeIdx == 2) Url = Url $ "?KFVRSandbox=1";
    else Url = Url $ "?KFVRSandbox=0";
    if (PerkIdxPlusOne >= 1 && PerkIdxPlusOne <= 7) Url = Url $ "?KFVRPerk=" $ (PerkIdxPlusOne - 1);
    if (bNativeHands) Url = Url $ "?KFVRNativeHands=1";
    if (bPhysReloads) Url = Url $ "?KFVRPhysicalReloads=1";
    return Url;
}

static function string BuildDeployUrl(int MapIdx, int DiffIdx, int ModeIdx, bool bNativeHands, bool bPhysReloads, optional int LengthIdx, optional int PerkIdxPlusOne)
{
    return BuildDeployUrlForMap(MapAt(MapIdx), DiffIdx, ModeIdx, bNativeHands, bPhysReloads, LengthIdx, PerkIdxPlusOne);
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
    return 6;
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

// Pure Map Gallery header filter/refresh pill hit-tester:
//  4 = ALL MAPS, 5 = CUSTOM ONLY, 6 = REFRESH / SYNC WORKSHOP
static function int MapGalleryHeaderHitAtUV(float U, float V)
{
    local float Px, Py;
    Px = U * 1024.0;
    Py = V * 1024.0;
    if (Py < 46.0 || Py > 96.0) return -1;
    if (Px >= 452.0 && Px <= 616.0) return 4;
    if (Px >= 626.0 && Px <= 804.0) return 5;
    if (Px >= 814.0 && Px <= 988.0) return 6;
    return -1;
}

static function string FormatVoteBadge(int Votes, int TotalPlayers)
{
    if (TotalPlayers < 1) TotalPlayers = 1;
    if (Votes < 0) Votes = 0;
    return Votes $ "/" $ TotalPlayers $ " VOTES";
}

// Pure hit-tester for the 2 big End-of-Match Popup buttons on the 1024x1024 board:
//   0 = NEXT MAP VOTE >,  1 = RETURN TO LOBBY
static function int HitTestMatchEndRow(float U, float V)
{
    local float Px, Py;
    Px = U * 1024.0;
    Py = V * 1024.0;
    if (Px < 64.0 || Px > 960.0) return -1;
    if (Py >= 476.0 && Py <= 656.0) return 0;
    if (Py >= 690.0 && Py <= 870.0) return 1;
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

// Pure Unified Match Lobby hit-tester (expanded Portrait + Class Stat Boosts on right, Squad/Map/Setup on left):
//  0=DIFFICULTY (< / >), 1=MATCH LENGTH, 2=CHARACTER GALLERY (>), 3=CLASS/PERK (< / >),
//  5=MAP SELECT CARD (opens Map Gallery), 6=READY UP, 7=BACK, 8=OPTIONS, 9=3D RIG EDITOR/ALCOVE,
//  10=SURVIVOR PORTRAIT CARD (also opens Character Gallery), 11=HOST FORCE START (Listen Server only)
static function int LobbyWidgetAtUV(float U, float V, out byte RightSide, optional bool bHasForceStart)
{
    local float Px, Py;
    local int Row;
    RightSide = 0;
    Px = U * 1024.0;
    Py = V * 1024.0;
    // Bottom 3 navigation buttons (Y=860..958)
    if (Py >= 860.0 && Py <= 958.0)
    {
        if (Px >= 36.0 && Px <= 336.0) return 7;
        if (Px >= 362.0 && Px <= 662.0) return 8;
        if (Px >= 688.0 && Px <= 988.0) return 9;
        return -1;
    }
    // Left column (X=36..492): Map Select Card (Y=354..538), 4 setup rows (Y=552..846, pitch 74, height 64)
    if (Px >= 36.0 && Px <= 492.0)
    {
        if (Py >= 354.0 && Py <= 538.0) return 5;
        if (Py >= 552.0 && Py < 848.0)
        {
            Row = int((Py - 552.0) / 74.0);
            if (Row >= 0 && Row <= 3 && (Py - (552.0 + float(Row) * 74.0)) <= 64.0)
            {
                if (Px >= 325.0) RightSide = 1;
                return Row;
            }
        }
        return -1;
    }
    // Right column (X=508..988): Expanded Survivor Portrait & Perk Boosts (Y=124..686), Ready / Force Start (Y=700..842)
    if (Px >= 508.0 && Px <= 988.0)
    {
        if (Py >= 124.0 && Py <= 340.0) return 10; // Click top header or Portrait to open Character Gallery
        if (Py >= 700.0 && Py <= 842.0)
        {
            if (bHasForceStart)
            {
                if (Px <= 740.0) return 6;  // READY UP
                if (Px >= 752.0) return 11; // FORCE START
                return -1;
            }
            return 6;
        }
    }
    return -1;
}

// Pure Class Select Submenu hit-tester on the 1024x1024 board:
//  0..6 = 7 class list rows on left (X=36..492, Y=132..846, pitch 102, height 90)
//  20   = bottom Back to Lobby button (X=36..988, Y=860..958)
static function int ClassSelectHitAtUV(float U, float V)
{
    local float Px, Py;
    local int Row;
    Px = U * 1024.0;
    Py = V * 1024.0;
    if (Py >= 860.0 && Py <= 958.0 && Px >= 36.0 && Px <= 988.0)
        return 20;
    if (Px >= 36.0 && Px <= 492.0 && Py >= 132.0 && Py < 846.0)
    {
        Row = int((Py - 132.0) / 102.0);
        if (Row >= 0 && Row < 7 && (Py - (132.0 + float(Row) * 102.0)) <= 90.0)
            return Row;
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

function int FindInstalledMapIndex(string MapName)
{
    local int I;
    local string Clean;
    Clean = StripMapExtension(MapName);
    if (Clean == "") return -1;
    for (I = 0; I < InstalledMaps.Length; I++)
        if (InstalledMaps[I] ~= Clean) return I;
    return -1;
}

function string CurrentMapName()
{
    if (SelectedMapName != "") return SelectedMapName;
    if (InstalledMaps.Length > 0)
        return InstalledMaps[Clamp(MapIndex, 0, InstalledMaps.Length - 1)];
    return MapAt(MapIndex);
}

function byte CurrentMapKind()
{
    local int Idx;
    Idx = FindInstalledMapIndex(CurrentMapName());
    if (Idx >= 0 && Idx < InstalledMapKinds.Length)
        return InstalledMapKinds[Idx];
    return ClassifyMapKind(CurrentMapName());
}

function int CustomMapCount()
{
    local int I, Cnt;
    for (I = 0; I < InstalledMapKinds.Length; I++)
        if (InstalledMapKinds[I] == 2) Cnt++;
    return Cnt;
}

function int GalleryListIndexForMaster(int MasterIdx)
{
    local int I;
    for (I = 0; I < FilteredMapIndices.Length; I++)
        if (FilteredMapIndices[I] == MasterIdx) return I;
    return -1;
}

function RebuildFilteredMapList()
{
    local int I, MaxRow;
    FilteredMapIndices.Length = 0;
    for (I = 0; I < InstalledMaps.Length; I++)
    {
        if (MapFilterMode == 1 && InstalledMapKinds[I] != 2) continue;
        FilteredMapIndices[FilteredMapIndices.Length] = I;
    }
    MaxRow = Max(0, TotalGridRows(FilteredMapIndices.Length) - GALLERY_VISIBLE_ROWS);
    MapScrollRow = Clamp(MapScrollRow, 0, MaxRow);
    MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
}

// Discover EVERY installed .rom map on disk (stock survival, official KFO objective,
// manually installed custom maps, and Steam Workshop maps — with or without .ucl entries!).
// Uses native Level.GetMapName directly (avoiding CacheManager.GetMapList which triggers
// synchronous ExportCache stalls and hangs on custom .rom filenames containing version dots!).
function LoadMapList(optional bool bForceRefresh)
{
    local array<string> Discovered, CustomNames;
    local string FirstRaw, CurRaw, NextRaw, Clean, PrevSel, Cand, SwapS;
    local int I, J, Safety, FoundIdx;
    local bool bDup;

    if (InstalledMaps.Length > 0 && !bForceRefresh) return;
    PrevSel = SelectedMapName;
    if (PrevSel == "" && InstalledMaps.Length > 0 && MapIndex >= 0 && MapIndex < InstalledMaps.Length)
        PrevSel = InstalledMaps[MapIndex];

    ReleaseGalleryThumbnails();
    InstalledMaps.Length = 0;
    InstalledMapKinds.Length = 0;

    // 1. Native UE2 filesystem scan across all Paths=*.rom (Maps\, TestMaps\, custom INI Paths)
    FirstRaw = Level.GetMapName("", "", 0);
    CurRaw = FirstRaw;
    Safety = 0;
    while (CurRaw != "" && Safety < 2048)
    {
        Clean = StripMapExtension(CurRaw);
        if (Clean != "" && !IsExcludedSystemMap(Clean))
        {
            bDup = False;
            for (I = 0; I < Discovered.Length; I++)
                if (Discovered[I] ~= Clean) { bDup = True; break; }
            if (!bDup)
                Discovered[Discovered.Length] = Clean;
        }
        NextRaw = Level.GetMapName("", CurRaw, 1);
        if (NextRaw == "" || NextRaw ~= FirstRaw || NextRaw ~= CurRaw) break;
        CurRaw = NextRaw;
        Safety++;
    }

    // Fallback to stock 27 list only if filesystem scan returned zero maps (e.g. unit test environment)
    if (Discovered.Length == 0)
    {
        for (I = 0; I < TotalMapCount(); I++)
            Discovered[Discovered.Length] = MapAt(I);
    }

    // 2. Official Survival maps first (in familiar canonical order)
    for (I = 0; I < OfficialSurvivalCount(); I++)
    {
        Cand = OfficialSurvivalMapAt(I);
        for (J = 0; J < Discovered.Length; J++)
        {
            if (Discovered[J] ~= Cand)
            {
                InstalledMaps[InstalledMaps.Length] = Discovered[J];
                InstalledMapKinds[InstalledMapKinds.Length] = 0;
                break;
            }
        }
    }

    // 3. Official Objective (KFO-*) maps next
    for (I = 0; I < OfficialObjectiveCount(); I++)
    {
        Cand = OfficialObjectiveMapAt(I);
        for (J = 0; J < Discovered.Length; J++)
        {
            if (Discovered[J] ~= Cand)
            {
                InstalledMaps[InstalledMaps.Length] = Discovered[J];
                InstalledMapKinds[InstalledMapKinds.Length] = 1;
                break;
            }
        }
    }

    // 4. All remaining Custom & Steam Workshop maps, sorted alphabetically A-Z
    for (I = 0; I < Discovered.Length; I++)
    {
        if (ClassifyMapKind(Discovered[I]) == 2)
            CustomNames[CustomNames.Length] = Discovered[I];
    }
    for (I = 1; I < CustomNames.Length; I++)
    {
        SwapS = CustomNames[I];
        J = I - 1;
        while (J >= 0 && Caps(CustomNames[J]) > Caps(SwapS))
        {
            CustomNames[J + 1] = CustomNames[J];
            J--;
        }
        CustomNames[J + 1] = SwapS;
    }
    for (I = 0; I < CustomNames.Length; I++)
    {
        InstalledMaps[InstalledMaps.Length] = CustomNames[I];
        InstalledMapKinds[InstalledMapKinds.Length] = 2;
    }

    DynMapThumbnails.Length = InstalledMaps.Length;
    DynMapThumbLoaded.Length = InstalledMaps.Length;
    for (I = 0; I < InstalledMaps.Length; I++)
    {
        DynMapThumbnails[I] = None;
        DynMapThumbLoaded[I] = 0;
    }

    FoundIdx = -1;
    if (PrevSel != "") FoundIdx = FindInstalledMapIndex(PrevSel);
    if (FoundIdx < 0) FoundIdx = FindInstalledMapIndex("KF-Offices");
    if (FoundIdx < 0) FoundIdx = 0;
    MapIndex = Clamp(FoundIdx, 0, Max(0, InstalledMaps.Length - 1));
    if (InstalledMaps.Length > 0 && (PrevSel == "" || FoundIdx >= 0))
        SelectedMapName = InstalledMaps[MapIndex];
    else if (SelectedMapName == "")
        SelectedMapName = MapAt(0);

    RebuildFilteredMapList();
    Log("KFVRMainMenu: discovered " $ InstalledMaps.Length $ " maps (" $ CustomMapCount() $ " custom, selected=" $ SelectedMapName $ ")");
}

function LoadThumbForMasterIndex(int MasterIdx)
{
    local LevelSummary LS;
    local Material M;
    local string MName;
    if (MasterIdx < 0 || MasterIdx >= InstalledMaps.Length) return;
    if (MasterIdx >= DynMapThumbnails.Length || MasterIdx >= DynMapThumbLoaded.Length) return;
    if (DynMapThumbLoaded[MasterIdx] != 0) return;
    DynMapThumbLoaded[MasterIdx] = 1;
    MName = InstalledMaps[MasterIdx];
    // Guard against dots inside custom map filenames (e.g. KF-Doom2_v2.5) confusing UE2 Package.Object lookup!
    if (InStr(MName, ".") < 0)
    {
        LS = LevelSummary(DynamicLoadObject(MName $ ".LevelSummary", class'LevelSummary', True));
        if (LS != None) M = LS.Screenshot;
    }
    if (M != None)
        DynMapThumbnails[MasterIdx] = ResolveDrawableThumb(M);
}

function EnsureGalleryThumbsForScroll(int ScrollRow)
{
    local int I, J, MasterIdx, StartIdx, MaxRow;
    local bool bKeep;
    if (InstalledMaps.Length == 0) LoadMapList();
    MaxRow = Max(0, TotalGridRows(FilteredMapIndices.Length) - GALLERY_VISIBLE_ROWS);
    ScrollRow = Clamp(ScrollRow, 0, MaxRow);
    StartIdx = ScrollRow * GALLERY_COLS;
    // Release off-screen thumbnails immediately to minimize 32-bit VA & UObject pressure (safe for 200+ custom maps!)
    for (I = 0; I < DynMapThumbnails.Length; I++)
    {
        bKeep = (I == MapIndex);
        if (!bKeep)
        {
            for (J = 0; J < 9 && (StartIdx + J) < FilteredMapIndices.Length; J++)
            {
                if (FilteredMapIndices[StartIdx + J] == I) { bKeep = True; break; }
            }
        }
        if (!bKeep)
        {
            DynMapThumbnails[I] = None;
            DynMapThumbLoaded[I] = 0;
        }
    }
    for (J = 0; J < 9 && (StartIdx + J) < FilteredMapIndices.Length; J++)
    {
        MasterIdx = FilteredMapIndices[StartIdx + J];
        LoadThumbForMasterIndex(MasterIdx);
    }
}

function EnsureGalleryThumbsForPage(int Page)
{
    EnsureGalleryThumbsForScroll(Page * GALLERY_VISIBLE_ROWS);
}

function EnsureSingleMapThumb(int MasterIdx)
{
    local int I;
    if (InstalledMaps.Length == 0) LoadMapList();
    if (MasterIdx < 0 || MasterIdx >= DynMapThumbnails.Length) return;
    // On Lobby screen, only keep the single active map's preview referenced
    for (I = 0; I < DynMapThumbnails.Length; I++)
    {
        if (I != MasterIdx)
        {
            DynMapThumbnails[I] = None;
            DynMapThumbLoaded[I] = 0;
        }
    }
    LoadThumbForMasterIndex(MasterIdx);
}

function EnsurePerkIcons()
{
    local int I;
    local class<KFVeterancyTypes> Vet;
    if (PerkIconsLoaded != 0) return;
    PerkIconsLoaded = 1;
    for (I = 0; I < 7; I++)
    {
        Vet = PerkClassAt(I);
        if (Vet != None)
        {
            PerkIcons[I] = Vet.default.OnHUDIcon;
            PerkGoldIcons[I] = Vet.default.OnHUDGoldIcon;
        }
    }
}

function int CurrentPerkLevelFor(int PerkIdx)
{
    local class<KFVeterancyTypes> Vet;
    local KFPlayerController KFPC;
    local KFSteamStatsAndAchievements Stats;
    local KFPlayerReplicationInfo KFPRI;
    local int Lv;
    Vet = PerkClassAt(PerkIdx);
    if (Vet == None) return 0;
    if (Rig != None && Rig.PC != None)
    {
        KFPC = KFPlayerController(Rig.PC);
        if (KFPC != None)
            Stats = KFSteamStatsAndAchievements(KFPC.SteamStatsAndAchievements);
        if (Stats != None && Stats.bInitialized)
        {
            Lv = Stats.PerkHighestLevelAvailable(Vet.default.PerkIndex);
            if (Lv >= 0) return Clamp(Lv, 0, 6);
        }
        KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
        if (KFPRI != None && KFPRI.ClientVeteranSkill == Vet)
            return Clamp(KFPRI.ClientVeteranSkillLevel, 0, 6);
    }
    return 0;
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
    MapIndex = 0; DiffIndex = 1; ModeIndex = 0; GameLengthIndex = 1; MenuPerkIndex = 0;
    MapFilterMode = 0; MapScrollRow = 0; CharScrollRow = 0;
    HoverRow = -1; LastHoverRow = -1;
    SelectedMapName = "";
    bWorkshopSyncRequested = False;
    LastWorkshopCompletedTitle = "";
    LoadMapList(True);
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

function RefreshMapPreview()
{
    local vector Front, Right, Up, PreviewPos, PFront, PRight, PUp;
    local rotator PreviewRot;
    local float BoardH;
    local int PreviewIdx, FiltIdx;
    if (MapPreviewScreen == None || MapPreviewMat == None || Rig == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    // Show side 3D Map Preview monitor ONLY in Map Gallery or Next Map Vote
    if (!bOpen || bHidden || (ActiveScreen != SCR_MAP_GALLERY && ActiveScreen != SCR_MAP_VOTE))
    {
        HideMapPreview();
        return;
    }
    PreviewIdx = MapIndex;
    if ((ActiveScreen == SCR_MAP_GALLERY || ActiveScreen == SCR_MAP_VOTE) && HoverGalleryTile >= 0)
    {
        FiltIdx = MapScrollRow * GALLERY_COLS + HoverGalleryTile;
        if (FiltIdx >= 0 && FiltIdx < FilteredMapIndices.Length)
            PreviewIdx = FilteredMapIndices[FiltIdx];
    }
    LoadThumbForMasterIndex(PreviewIdx);
    if (LoadedPreviewMapIndex != PreviewIdx)
    {
        LoadedPreviewMapIndex = PreviewIdx;
        if (PreviewIdx >= 0 && PreviewIdx < DynMapThumbnails.Length && DynMapThumbnails[PreviewIdx] != None)
            MapPreviewMat.Material = DynMapThumbnails[PreviewIdx];
        else
            MapPreviewMat.Material = PreviewFallbackColor;
        MapPreviewScreen.Skins[0] = MapPreviewMat;
    }
    BoardH = FMax(32.0, DrawScale * 100.0);
    GetAxes(Rotation, Front, Right, Up);
    PreviewPos = Location - Right * (BoardH * 0.99) + Front * (BoardH * 0.09) + Up * (BoardH * 0.16);
    PFront = Normal(Front * 0.96 + Right * 0.28);
    PRight = Normal(Right - PFront * (Right dot PFront));
    PUp = Normal(PFront cross PRight);
    PreviewRot = OrthoRotation(PFront, PRight, PUp);

    MapPreviewScreen.SetLocation(PreviewPos);
    MapPreviewScreen.SetRotation(PreviewRot);
    MapPreviewScreen.SetDrawScale(BoardH * 0.68 / 100.0);
    MapPreviewScreen.SetDrawScale3D(vect(1.0, 1.0, 1.25));
    MapPreviewScreen.bHidden = False;

    if (MapPreviewFrame != None)
    {
        MapPreviewFrame.SetLocation(PreviewPos - PFront * (BoardH * 0.009));
        MapPreviewFrame.SetRotation(PreviewRot);
        MapPreviewFrame.SetDrawScale(BoardH * 0.72 / 100.0);
        MapPreviewFrame.SetDrawScale3D(vect(1.0, 1.0, 1.32));
        MapPreviewFrame.bHidden = False;
    }
    if (MapPreviewHeader != None)
    {
        MapPreviewHeader.SetLocation(PreviewPos + PUp * (BoardH * 0.23) - PFront * (BoardH * 0.004));
        MapPreviewHeader.SetRotation(PreviewRot);
        MapPreviewHeader.SetDrawScale(BoardH * 0.72 / 100.0);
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
    if (CharRecords.Length > 0)
        SelectedCharName = CharRecords[Clamp(CharIndex, 0, CharRecords.Length - 1)].DefaultName;
}

function string CurrentCharacterLabel()
{
    if (CharRecords.Length > 0)
    {
        CharIndex = Clamp(CharIndex, 0, CharRecords.Length - 1);
        return FormatCharacterName(CharRecords[CharIndex].DefaultName);
    }
    if (SelectedCharName != "") return FormatCharacterName(SelectedCharName);
    return "DEFAULT";
}

function SelectCharacter(int NewIndex)
{
    local KFHumanPawn KFP;
    local KFPlayerController KFPC;
    local string PickName;
    if (CharRecords.Length <= 0) LoadCharacterList();
    if (CharRecords.Length <= 0 || Rig == None || Rig.PC == None) return;
    CharIndex = Clamp(NewIndex, 0, CharRecords.Length - 1);
    PickName = CharRecords[CharIndex].DefaultName;
    SelectedCharName = PickName;
    // Call KFPlayerController.ChangeCharacter() directly (NOT ConsoleCommand) so multi-word
    // survivor names with spaces ("DJ Scully", "Mr Foster", "Corporal Lewis") persist cleanly!
    KFPC = KFPlayerController(Rig.PC);
    if (KFPC != None) KFPC.ChangeCharacter(PickName);
    Rig.PC.UpdateURL("Character", PickName, True);
    Rig.PC.SaveConfig();
    if (Level.NetMode == NM_Standalone || Level.NetMode == NM_ListenServer)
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
    else if (Rig.BodyReplica != None)
    {
        Rig.BodyReplica.ServerApplyCharacterLive(PickName);
    }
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
    if (ActiveScreen < SCR_MAIN || ActiveScreen > SCR_MAP_VOTE)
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

function AnchorToChurchAltar()
{
    BoardAnchor = ChurchAltarMenuLocation();
    SetLocation(BoardAnchor);
    SetRotation(ChurchAltarMenuRotation());
    // Large fixed stage terminal (~2.36m tall x ~2.78m wide) facing straight down the nave!
    SetDrawScale(1.18);
    SetDrawScale3D(vect(1.0, 1.18, 2.0));
    bNeedsRecenterOnWake = False;
    bPokeLatchedMenu = False;
    bSelectArmed = False;
    bCloseArmed = False;
    SanitizeScreenState();
    RefreshMapPreview();
}

function RecenterToHead()
{
    local vector X, Y, Z;
    local rotator BaseRot, Tilt;
    local float Units;
    if (bChurchHubFixed)
    {
        AnchorToChurchAltar();
        return;
    }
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
    SanitizeScreenState();
    RefreshMapPreview();
}

function SelectPerk(int NewIdx)
{
    local KFPlayerController KFPC;
    local KFPlayerReplicationInfo KFPRI;
    local KFHumanPawn KFP;
    local class<KFVeterancyTypes> Vet;
    MenuPerkIndex = NewIdx % 7;
    if (MenuPerkIndex < 0) MenuPerkIndex += 7;
    Vet = PerkClassAt(MenuPerkIndex);
    if (Vet != None && Rig != None && Rig.PC != None)
    {
        KFPC = KFPlayerController(Rig.PC);
        if (KFPC != None)
        {
            KFPC.SetSelectedVeterancy(Vet);
            KFPC.SelectVeterancy(Vet, True);
            KFPC.SaveConfig();
        }
        KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
        if (KFPRI != None)
        {
            KFPRI.ClientVeteranSkill = Vet;
            KFPRI.ClientVeteranSkillLevel = CurrentPerkLevelFor(MenuPerkIndex);
        }
        KFP = KFHumanPawn(Rig.PC.Pawn);
        if (KFP != None) KFP.VeterancyChanged();
    }
}

function int ConnectedPlayerCount()
{
    local int I, Count;
    local PlayerReplicationInfo PRI;
    if (Level != None && Level.GRI != None)
    {
        for (I = 0; I < Level.GRI.PRIArray.Length; I++)
        {
            PRI = Level.GRI.PRIArray[I];
            if (PRI != None && !PRI.bOnlySpectator && !PRI.bBot)
                Count++;
        }
    }
    if (Count < 1) Count = 1;
    return Count;
}

function int VoteCountForMap(string MapName)
{
    local KFVRBodyReplica Rep;
    local int Count;
    local bool bFoundReplica;
    if (MapName == "") return 0;
    foreach DynamicActors(class'KFVRBodyReplica', Rep)
    {
        bFoundReplica = True;
        if (Rep.NetVotedMapName ~= MapName)
            Count++;
    }
    if (!bFoundReplica && LocalVotedMap ~= MapName)
        Count = 1;
    return Count;
}

function string LeadingVotedMap(out int OutVotes, out int OutTotal)
{
    local KFVRBodyReplica Rep;
    local array<string> Votes;
    local string WinMap;
    local int I;
    OutTotal = ConnectedPlayerCount();
    OutVotes = 0;
    foreach DynamicActors(class'KFVRBodyReplica', Rep)
    {
        if (Rep.NetVotedMapName != "")
            Votes[Votes.Length] = Rep.NetVotedMapName;
    }
    if (Votes.Length == 0 && LocalVotedMap != "")
        Votes[0] = LocalVotedMap;
    WinMap = class'KFVRDevMutator'.static.PickWinningVotedMap(Votes);
    if (WinMap != "")
    {
        for (I = 0; I < Votes.Length; I++)
            if (Votes[I] ~= WinMap) OutVotes++;
    }
    return WinMap;
}

function int ActiveVoteCountdownSec()
{
    if (Rig != None && Rig.BodyReplica != None && Rig.BodyReplica.bNetMapVoteStarted)
        return Clamp((Rig.BodyReplica.NetMapVoteCountdownTenths + 9) / 10, 0, 30);
    if (bLocalVoteStarted)
        return Clamp(int(LocalVoteCountdown + 0.99), 0, 30);
    return -1;
}

function string VoteSignature()
{
    local KFVRBodyReplica Rep;
    local string Sig;
    Sig = MatchEndType $ "|" $ LocalVotedMap $ "|" $ ActiveVoteCountdownSec() $ "|" $ ConnectedPlayerCount();
    foreach DynamicActors(class'KFVRBodyReplica', Rep)
        if (Rep.NetVotedMapName != "") Sig = Sig $ ";" $ Rep.NetVotedMapName;
    return Sig;
}

function OpenMatchEndPopup(byte EndType)
{
    if (Rig == None || Rig.PC == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    if (bSoloPaused)
    {
        Level.TimeDilation = FClamp(SavedTimeDilation, 0.1, 2.0);
        bSoloPaused = False;
    }
    bSafeRoomMode = True; // Prevents walk-away auto-close during end-of-match vote!
    bChurchHubFixed = False;
    if (EndType == 2) MatchEndType = 2;
    else MatchEndType = 1;
    ActiveScreen = SCR_MATCH_END;
    LobbyReturnScreen = SCR_MATCH_END;
    OptionsReturnScreen = SCR_MATCH_END;
    bLobbyReady = False;
    LobbyCountdown = 0.0;
    bLaserHoverBoard = False;
    HoverRow = -1; LastHoverRow = -1; HoverGalleryTile = -1; HoverGalleryNav = -1;
    LoadMapList();
    MapScrollRow = 0;
    RecenterToHead();
    bOpen = True; bHidden = False; bNeedsRecenterOnWake = False;
    bPokeLatchedMenu = False; bSelectArmed = False; bSelectPrevious = False; bCloseArmed = False; bClosePrevious = False;
    bStickUpPrev = False; bStickDownPrev = False;
    LastUpdateRealTime = Level.TimeSeconds;
    PreviousText = "";
    RefreshMapPreview();
    PulseDominant(0.28, 22);
}

function CastMapVote(string MapName)
{
    local string Clean;
    Clean = StripMapExtension(MapName);
    if (Clean == "" || IsExcludedSystemMap(Clean)) return;
    LocalVotedMap = Clean;
    if (!bLocalVoteStarted)
    {
        bLocalVoteStarted = True;
        LocalVoteCountdown = 30.0;
    }
    if (Rig != None && Rig.BodyReplica != None)
        Rig.BodyReplica.ServerCastMapVote(Clean);
    PulseDominant(0.32, 24);
    Snapshot();
}

function ReturnToLobbyFromMatch()
{
    local string Url;
    if (Rig == None || Rig.PC == None) return;
    Url = BuildChurchHubUrl(False, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault);
    Rig.PrepareForLevelTravel();
    Rig.PC.ClientTravel(Url, TRAVEL_Absolute, False);
}

function StepPerk(int Delta)
{
    SelectPerk(MenuPerkIndex + Delta);
}

function OpenMenu(optional bool SafeRoom)
{
    local KFPlayerReplicationInfo KFPRI;
    local KFPlayerController KFPC;
    if (Rig == None || Rig.PC == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    bSafeRoomMode = SafeRoom;
    bChurchHubFixed = SafeRoom && Rig.bChurchHubMode;
    bLobbyHostMode = (Level.NetMode == NM_ListenServer);
    bLobbySandboxMode = False;
    if (bChurchHubFixed && (Rig.bHostLobbyStart || Level.NetMode == NM_ListenServer || Level.NetMode == NM_Client))
    {
        ActiveScreen = SCR_LOBBY;
        LobbyReturnScreen = SCR_MAIN;
    }
    else if (SafeRoom)
    {
        ActiveScreen = SCR_MAIN;
        LobbyReturnScreen = SCR_MAIN;
    }
    else
    {
        ActiveScreen = SCR_PAUSE;
        LobbyReturnScreen = SCR_PAUSE;
    }
    OptionsReturnScreen = ActiveScreen;
    CharReturnScreen = SCR_LOBBY;
    OptionsCategory = 0;
    OptionsScroll = 0;
    LoadMapList();
    // Kick off KF1's native Steam Workshop sync once in the Church Hub (normally triggered by flat KFMainMenu)
    if (SafeRoom && !bWorkshopSyncRequested && Level.NetMode != NM_Client && Rig.PC != None)
    {
        bWorkshopSyncRequested = True;
        Rig.PC.SyncSteamWorkshop();
    }
    MapScrollRow = Clamp(Max(0, GalleryListIndexForMaster(MapIndex)) / GALLERY_COLS, 0, Max(0, TotalGridRows(FilteredMapIndices.Length) - GALLERY_VISIBLE_ROWS));
    CharScrollRow = 0;
    bLobbyReady = False;
    LobbyCountdown = 0.0;
    bLaserHoverBoard = False;
    JoinStatusNote = "";
    if (Rig.CfgJoinAddress != "") JoinAddressEdit = Rig.CfgJoinAddress;
    HoverGalleryTile = -1;
    HoverGalleryNav = -1;
    SelectedCharName = Rig.PC.GetDefaultURL("Character");
    if (ActiveScreen == SCR_LOBBY)
    {
        if (CharRecords.Length == 0) LoadCharacterList();
        if (CharRecords.Length > 0)
            CharScrollRow = Clamp(CharIndex / GALLERY_COLS, 0, Max(0, TotalGridRows(CharRecords.Length) - GALLERY_VISIBLE_ROWS));
        EnsurePerkIcons();
        EnsureSingleMapThumb(MapIndex);
    }
    KFPC = KFPlayerController(Rig.PC);
    KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
    if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        MenuPerkIndex = PerkIndexOf(KFPRI.ClientVeteranSkill);
    else if (KFPC != None && KFPC.SelectedVeterancy != None)
        MenuPerkIndex = PerkIndexOf(KFPC.SelectedVeterancy);
    if (bChurchHubFixed) AnchorToChurchAltar();
    else RecenterToHead();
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
    bLaserHoverBoard = False;
    if (bChurchHubFixed)
    {
        if (PointerBeam != None) PointerBeam.bHidden = True;
        if (PointerDot != None) PointerDot.bHidden = True;
        return;
    }
    bHidden = True;
    bNeedsRecenterOnWake = True;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;
    HideMapPreview();
}

function ReleaseGalleryThumbnails()
{
    local int I;
    for (I = 0; I < DynMapThumbnails.Length; I++)
    {
        DynMapThumbnails[I] = None;
        if (I < DynMapThumbLoaded.Length) DynMapThumbLoaded[I] = 0;
    }
    LoadedPreviewMapIndex = -1;
    if (MapPreviewMat != None && PreviewFallbackColor != None)
        MapPreviewMat.Material = PreviewFallbackColor;
}

function CloseMenu()
{
    local int I;
    if (bSoloPaused)
    {
        Level.TimeDilation = FClamp(SavedTimeDilation, 0.1, 2.0);
        bSoloPaused = False;
    }
    bLobbyReady = False;
    LobbyCountdown = 0.0;
    bLaserHoverBoard = False;
    if (!bOpen) return;
    bOpen = False; bHidden = True; HoverRow = -1; LastHoverRow = -1;
    bHoverRightHalf = False; bLastHoverRightHalf = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;
    HideMapPreview();
    ReleaseGalleryThumbnails();
    CharRecords.Length = 0;
    for (I = 0; I < 7; I++) { PerkIcons[I] = None; PerkGoldIcons[I] = None; }
    PerkIconsLoaded = 0;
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
    if (bLobbySandboxMode) LaunchMode = 2;
    else if (bLobbyHostMode) LaunchMode = 1;
    else LaunchMode = 0;
    // Persist both Character (including multi-word names) and Perk into KFVRUser.ini + URL before travel!
    if (SelectedCharName != "")
        Rig.PC.UpdateURL("Character", SelectedCharName, True);
    SelectPerk(MenuPerkIndex);
    Rig.PC.SaveConfig();
    Url = BuildDeployUrlForMap(CurrentMapName(), DiffIndex, LaunchMode, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault, GameLengthIndex, MenuPerkIndex + 1);
    Rig.PrepareForLevelTravel();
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
    if (Idx == 4) return "COMFORT VIGNETTE";
    return "SIREN SCREAM FX";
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
    if (Idx == 4)
    {
        if (Rig.CfgVignetteLevel == 1) return "LOW";
        if (Rig.CfgVignetteLevel >= 2) return "HIGH";
        return "OFF";
    }
    if (Rig.bCfgSirenComfort) return "COMFORT (BLIND / NO SHAKE)";
    return "STANDARD (SHAKE + HAZE)";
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
            if (bChurchHubFixed)
            {
                Rig.ShowRigToast("3D RIG EDITOR ALCOVE", "Walk to the left stained-glass corridor", "Permanently open between the two pillars!", 3.2);
                PulseDominant(0.22, 16);
                return;
            }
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
            PulseDominant(0.24, 18);
            Snapshot();
            return;
        }
        else if (Idx == 2) Rig.bCfgSeatedMode = !Rig.bCfgSeatedMode;
        else if (Idx == 3) { Rig.CalibrateHeightNow(); Rig.PulseLeft(0.32, 24); }
        else if (Idx == 4) Rig.CfgVignetteLevel = (Rig.CfgVignetteLevel + 1) % 3;
        else if (Idx == 5) Rig.bCfgSirenComfort = !Rig.bCfgSirenComfort;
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
        if (Level.NetMode == NM_Client)
        {
            if (Row == 0)
            {
                bLobbyHostMode = False;
                LobbyReturnScreen = SCR_MAIN;
                ActiveScreen = SCR_LOBBY;
                EnsureSingleMapThumb(MapIndex);
            }
            else if (Row == 1)
            {
                OptionsReturnScreen = SCR_MAIN;
                ActiveScreen = SCR_OPTIONS_HUB;
            }
            else if (Row == 2)
            {
                Url = BuildChurchHubUrl(False, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault);
                Rig.PrepareForLevelTravel();
                Rig.PC.ClientTravel(Url, TRAVEL_Absolute, False);
                return;
            }
            PulseDominant(0.28, 20);
            Snapshot();
            return;
        }
        if (Row == 0)
        {
            if (Level.NetMode == NM_ListenServer)
            {
                // Return to solo Church Hub before solo lobby
                Url = BuildChurchHubUrl(False, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault);
                Rig.PrepareForLevelTravel();
                Rig.PC.ClientTravel(Url, TRAVEL_Absolute, False);
                return;
            }
            bLobbyHostMode = False;
            bLobbySandboxMode = False;
            bLobbyReady = False; LobbyCountdown = 0.0;
            LobbyReturnScreen = SCR_MAIN;
            ActiveScreen = SCR_LOBBY;
            if (CharRecords.Length == 0) LoadCharacterList();
            EnsurePerkIcons();
            EnsureSingleMapThumb(MapIndex);
        }
        else if (Row == 1)
        {
            // Sandbox / Firing Range Lobby: pick any map, character & class; deploys with 50K DOSH + all DLC weapons unlocked!
            bLobbyHostMode = False;
            bLobbySandboxMode = True;
            bLobbyReady = False; LobbyCountdown = 0.0;
            LobbyReturnScreen = SCR_MAIN;
            ActiveScreen = SCR_LOBBY;
            if (CharRecords.Length == 0) LoadCharacterList();
            EnsurePerkIcons();
            EnsureSingleMapThumb(MapIndex);
        }
        else if (Row == 2)
        {
            Rig.ShowRigToast("HOST MULTIPLAYER", "Coming Soon!", "Temporarily disabled during solo VR testing", 2.4);
            PulseDominant(0.10, 10);
            return;
        }
        else if (Row == 3)
        {
            Rig.ShowRigToast("JOIN MULTIPLAYER", "Coming Soon!", "Temporarily disabled during solo VR testing", 2.4);
            PulseDominant(0.10, 10);
            return;
        }
        else if (Row == 4)
        {
            OptionsReturnScreen = SCR_MAIN;
            ActiveScreen = SCR_OPTIONS_HUB;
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
            bLobbySandboxMode = False;
            bLobbyReady = False; LobbyCountdown = 0.0;
            LobbyReturnScreen = SCR_PAUSE;
            ActiveScreen = SCR_LOBBY;
            if (CharRecords.Length == 0) LoadCharacterList();
            EnsurePerkIcons();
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
            Url = BuildChurchHubUrl(False, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault);
            Rig.PrepareForLevelTravel();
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

function PublishHostLobbySettings()
{
    if (Level.NetMode == NM_ListenServer && Rig != None && Rig.BodyReplica != None)
        Rig.BodyReplica.ServerHostLobbySettings(MapIndex, DiffIndex, GameLengthIndex, CurrentMapName());
}

function SetCoopReadyState(bool bNewReady)
{
    bLobbyReady = bNewReady;
    if (Level.NetMode == NM_Standalone)
    {
        if (bLobbyReady) LobbyCountdown = 2.4;
        else LobbyCountdown = 0.0;
    }
    else if (Rig != None && Rig.BodyReplica != None)
    {
        Rig.BodyReplica.ServerSetLobbyReady(bLobbyReady);
    }
}

function ExecuteLobbyWidget(int Widget, bool bRightHalf)
{
    if (Rig == None || Rig.PC == None) return;
    if (Widget == 5)
    {
        if (!CanEditHostMatchSettings(Level.NetMode))
        {
            Rig.ShowRigToast("HOST CONTROLS MAP", "Only the Host can change map, difficulty & length", "Select your Character, Class & click READY UP!", 2.4);
            PulseDominant(0.12, 12);
            return;
        }
        if (Level.NetMode == NM_Standalone) SetCoopReadyState(False);
        LoadMapList();
        RebuildFilteredMapList();
        ActiveScreen = SCR_MAP_GALLERY;
        MapScrollRow = Clamp(Max(0, GalleryListIndexForMaster(MapIndex)) / GALLERY_COLS, 0, Max(0, TotalGridRows(FilteredMapIndices.Length) - GALLERY_VISIBLE_ROWS));
        MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
        HoverGalleryTile = -1; HoverGalleryNav = -1;
        EnsureGalleryThumbsForScroll(MapScrollRow);
    }
    else if (Widget == 0)
    {
        if (!CanEditHostMatchSettings(Level.NetMode))
        {
            Rig.ShowRigToast("HOST CONTROLS DIFFICULTY", "Only the Host can change match difficulty", "Click READY UP when your loadout is ready", 2.2);
            PulseDominant(0.12, 12);
            return;
        }
        if (Level.NetMode == NM_Standalone) SetCoopReadyState(False);
        if (bRightHalf) DiffIndex = (DiffIndex + 1) % 5;
        else DiffIndex = (DiffIndex + 4) % 5;
        PublishHostLobbySettings();
    }
    else if (Widget == 1)
    {
        if (!CanEditHostMatchSettings(Level.NetMode))
        {
            Rig.ShowRigToast("HOST CONTROLS LENGTH", "Only the Host can change match length", "Click READY UP when your loadout is ready", 2.2);
            PulseDominant(0.12, 12);
            return;
        }
        if (Level.NetMode == NM_Standalone) SetCoopReadyState(False);
        GameLengthIndex = (GameLengthIndex + 1) % 3;
        PublishHostLobbySettings();
    }
    else if (Widget == 2 || Widget == 10)
    {
        if (Level.NetMode == NM_Standalone) SetCoopReadyState(False);
        if (CharRecords.Length == 0) LoadCharacterList();
        CharReturnScreen = SCR_LOBBY;
        CharScrollRow = Clamp(CharIndex / GALLERY_COLS, 0, Max(0, TotalGridRows(CharRecords.Length) - GALLERY_VISIBLE_ROWS));
        HoverGalleryTile = -1; HoverGalleryNav = -1;
        ActiveScreen = SCR_CHAR_GALLERY;
    }
    else if (Widget == 3)
    {
        if (Level.NetMode == NM_Standalone) SetCoopReadyState(False);
        EnsurePerkIcons();
        HoverRow = -1;
        ActiveScreen = SCR_CLASS_SELECT;
    }
    else if (Widget == 6)
    {
        SetCoopReadyState(!bLobbyReady);
    }
    else if (Widget == 11)
    {
        if (CanForceStartMatch(Level.NetMode) && Rig.BodyReplica != None)
        {
            PulseDominant(0.36, 26);
            Rig.BodyReplica.ServerHostForceStart(MapIndex, DiffIndex, GameLengthIndex, CurrentMapName());
            return;
        }
    }
    else if (Widget == 7)
    {
        if (Level.NetMode == NM_Standalone) SetCoopReadyState(False);
        ActiveScreen = LobbyReturnScreen;
    }
    else if (Widget == 8)
    {
        if (Level.NetMode == NM_Standalone) SetCoopReadyState(False);
        OptionsReturnScreen = SCR_LOBBY;
        ActiveScreen = SCR_OPTIONS_HUB;
    }
    else if (Widget == 9)
    {
        if (bChurchHubFixed)
        {
            Rig.ShowRigToast("3D RIG EDITOR ALCOVE", "Walk over to the left stained-glass corridor!", "Permanently open between the two pillars", 3.0);
            PulseDominant(0.22, 16);
            return;
        }
        SetCoopReadyState(False);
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
        Rig.PrepareForLevelTravel();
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
    if (ActiveScreen == SCR_MAIN)
    {
        if (Level.NetMode == NM_Client) return 3;
        return 5;
    }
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
    else if (Count == 4) { StartY = 224.0; Pitch = 180.0; Height = 152.0; }
    else if (Count == 3) { StartY = 260.0; Pitch = 200.0; Height = 166.0; }
    else { StartY = 216.0; Pitch = 148.0; Height = 122.0; }
    if (Py < StartY || Py >= StartY + float(Count) * Pitch) return -1;
    Row = int((Py - StartY) / Pitch);
    if (Row >= 0 && Row < Count && (Py - (StartY + float(Row) * Pitch)) <= Height)
        return Row;
    return -1;
}

function string RosterSignature()
{
    local KFVRBodyReplica Rep;
    local PlayerController RepPC;
    local string Sig;
    if (Level.NetMode == NM_Standalone) return "";
    foreach DynamicActors(class'KFVRBodyReplica', Rep)
    {
        RepPC = PlayerController(Rep.Owner);
        if (RepPC != None && RepPC.PlayerReplicationInfo != None)
            Sig = Sig $ RepPC.PlayerReplicationInfo.PlayerName $ Rep.bNetLobbyReady $ ";";
        else
            Sig = Sig $ Rep.bNetLobbyReady $ ";";
    }
    return Sig;
}

function Snapshot()
{
    local string Combined;
    local int NetCd;
    if (Surface == None) return;
    SanitizeScreenState();
    if (ActiveScreen == SCR_MAP_GALLERY || ActiveScreen == SCR_MAP_VOTE) EnsureGalleryThumbsForScroll(MapScrollRow);
    else if (ActiveScreen == SCR_LOBBY) EnsureSingleMapThumb(MapIndex);

    NetCd = 0;
    if (Rig != None && Rig.BodyReplica != None) NetCd = Rig.BodyReplica.NetLobbyCountdownTenths;

    // NOTE: Do NOT bake CursorU/CursorV into Combined! A 3D PointerDot renders the live
    // laser reticle at 90 FPS with ZERO 1024x1024 ScriptedTexture redraw churn on D3D9On12!
    Combined = ActiveScreen $ "|" $ Level.NetMode $ "|" $ bLobbyHostMode $ "|" $ bLobbySandboxMode $ "|" $ bLobbyReady
        $ "|" $ int(LobbyCountdown * 5.0) $ "|" $ NetCd $ "|" $ RosterSignature()
        $ "|" $ MapIndex $ "|" $ CurrentMapName() $ "|" $ MapFilterMode $ "|" $ InstalledMaps.Length
        $ "|" $ DiffIndex $ "|" $ GameLengthIndex $ "|" $ CharIndex $ "|" $ MenuPerkIndex $ "|" $ CurrentPerkLevelFor(MenuPerkIndex)
        $ "|" $ OptionsCategory $ "|" $ OptionsScroll $ "|" $ MapScrollRow $ "|" $ CharScrollRow
        $ "|" $ HoverGalleryTile $ "|" $ HoverGalleryNav
        $ "|" $ HoverRow $ "|" $ bHoverRightHalf $ "|" $ JoinAddressEdit $ "|" $ JoinStatusNote;
    if (ActiveScreen == SCR_MATCH_END || ActiveScreen == SCR_MAP_VOTE)
        Combined = Combined $ "|V:" $ VoteSignature();
    if (Rig != None && Rig.PC != None && Rig.PC.SubscribedFileDownloadTitle != "")
        Combined = Combined $ "|WS:" $ Rig.PC.SubscribedFileDownloadTitle $ ":" $ Rig.PC.SubscribedFileDownloadIndex $ ":" $ int(Rig.PC.DownloadFileProgress * 20.0);
    if (Rig != None)
        Combined = Combined $ "|" $ Rig.bCfgLeftHanded $ "|" $ Rig.bCfgSmoothTurn $ "|" $ int(Rig.CfgSnapDegrees) $ "|" $ int(Rig.CfgSmoothSpeed)
            $ "|" $ Rig.bCfgHeadMove $ "|" $ Rig.bCfgSwapSticks $ "|" $ Rig.bPhysicalReloadDefault $ "|" $ Rig.bCfgSingleRoundReload
            $ "|" $ Rig.bCfgDualAutoReload $ "|" $ Rig.bCfgRigDisabled $ "|" $ Rig.EffectiveVisorSize() $ "|" $ Rig.bCfgVisorSimplified
            $ "|" $ Rig.bCfgHoloSights $ "|" $ Rig.bCfgScopeSmoothing $ "|" $ Rig.bCfgWheelSlowMo $ "|" $ Rig.bCfgWristInside
            $ "|" $ Rig.bCfgHideBileBlood $ "|" $ Rig.bCfgSirenComfort $ "|" $ Rig.bCfgFullBodyIK $ "|" $ Rig.bCfgShowForearms $ "|" $ Rig.bCfgSeatedMode
            $ "|" $ int(Rig.CfgHeightOffsetM * 100.0) $ "|" $ Rig.CfgVignetteLevel $ "|" $ Rig.bCheatInfAmmo $ "|" $ Rig.bCheatInfDosh $ "|" $ Rig.bCheatGhost;
    if (Combined != PreviousText) { PreviousText = Combined; Surface.Revision++; TextureUpdates++; }
}

simulated function UpdateDisplay()
{
    local vector Front, Right, Up, Ray, Hit, Origin, FingerPos, BeamFwd, BeamUp, BeamNormal, BeamScale, ToEye;
    local float Den, T, U, V, BestD, D, Units, RealDelta, PanelW, PanelH, MaxReach;
    local bool Down, CloseDown, Poked, bStickUp, bStickDown, bHasForceStart, bCanInput;
    local byte CandRight;
    local int PokeHit, CandHit, MaxScr, PickIdx;

    if (!bOpen) { bHidden = True; bLaserHoverBoard = False; if (PointerBeam != None) PointerBeam.bHidden = True; if (PointerDot != None) PointerDot.bHidden = True; HideMapPreview(); return; }
    if (Rig == None || Rig.PC == None || Surface == None || (!Rig.bTracking && (Rig.Tracking.Flags & 64) == 0) || Level.TimeSeconds - Rig.LastInputTime > 0.1)
    { SuspendVisuals(); return; }

    Units = Rig.Tracking.UnitsPerMetre;
    if (Units < 1.0) return;

    // Anti-softlock wake recenter (or keep firmly bolted to Altar stage in Church Hub!)
    if (bHidden || bNeedsRecenterOnWake)
    {
        bHidden = False;
        if (bChurchHubFixed) AnchorToChurchAltar();
        else RecenterToHead();
        PreviousText = "";
    }
    if (bChurchHubFixed)
    {
        // Permanently lock world position, zero rotation, and stage scale every frame!
        if (VSize(Location - ChurchAltarMenuLocation()) > 1.0 || Rotation != ChurchAltarMenuRotation())
            AnchorToChurchAltar();
    }
    SanitizeScreenState();

    // Auto-refresh installed maps when a Steam Workshop download completes in the background!
    if (Rig.PC.SubscribedFileDownloadTitle != "" && Rig.PC.SubscribedFileDownloadIndex == -1
        && Rig.PC.SubscribedFileDownloadTitle != LastWorkshopCompletedTitle)
    {
        LastWorkshopCompletedTitle = Rig.PC.SubscribedFileDownloadTitle;
        LoadMapList(True);
        if (ActiveScreen == SCR_MAP_GALLERY) EnsureGalleryThumbsForScroll(MapScrollRow);
        else if (ActiveScreen == SCR_LOBBY) EnsureSingleMapThumb(MapIndex);
    }

    // Sync Co-op Client lobby settings & ready state live from server replica (supports host custom maps!)
    if (Level.NetMode == NM_Client && Rig.BodyReplica != None)
    {
        if (Rig.BodyReplica.NetLobbyMapName != "")
        {
            SelectedMapName = Rig.BodyReplica.NetLobbyMapName;
            PickIdx = FindInstalledMapIndex(SelectedMapName);
            if (PickIdx >= 0) MapIndex = PickIdx;
        }
        else if (InstalledMaps.Length > 0)
        {
            MapIndex = Clamp(Rig.BodyReplica.NetLobbyMapIndex, 0, InstalledMaps.Length - 1);
            SelectedMapName = InstalledMaps[MapIndex];
        }
        DiffIndex = Clamp(Rig.BodyReplica.NetLobbyDiffIndex, 0, 4);
        GameLengthIndex = Clamp(Rig.BodyReplica.NetLobbyLengthIndex, 0, 2);
        bLobbyReady = Rig.BodyReplica.bNetLobbyReady;
        LobbyCountdown = float(Rig.BodyReplica.NetLobbyCountdownTenths) / 10.0;
    }
    else if (Level.NetMode == NM_ListenServer && Rig.BodyReplica != None)
    {
        bLobbyHostMode = True;
        bLobbyReady = Rig.BodyReplica.bNetLobbyReady;
        LobbyCountdown = float(Rig.BodyReplica.NetLobbyCountdownTenths) / 10.0;
    }

    RealDelta = FClamp((Level.TimeSeconds - LastUpdateRealTime) / FMax(Level.TimeDilation, 0.0005), 0.001, 0.1);
    LastUpdateRealTime = Level.TimeSeconds;

    if (!bChurchHubFixed)
    {
        if (bSafeRoomMode && VSize(Rig.Tracking.HeadPosition - Location) > 3.2 * Units)
        {
            RecenterToHead();
        }
        else if (ShouldAutoCloseWalkAway(VSize(Rig.Tracking.HeadPosition - Location) / Units, bSafeRoomMode))
        {
            CloseMenu();
            return;
        }
    }

    if (bSoloPaused && Level.NetMode == NM_Standalone && !bSafeRoomMode)
        Level.TimeDilation = 0.001;

    // Standalone fallback countdown when BodyReplica is unavailable during Map Vote
    if ((ActiveScreen == SCR_MATCH_END || ActiveScreen == SCR_MAP_VOTE) && bLocalVoteStarted && (Rig.BodyReplica == None || !Rig.BodyReplica.bNetMapVoteStarted))
    {
        LocalVoteCountdown = FMax(0.0, LocalVoteCountdown - RealDelta);
        if (LocalVoteCountdown <= 0.0 && LocalVotedMap != "")
        {
            Rig.PrepareForLevelTravel();
            Rig.PC.ClientTravel(BuildDeployUrlForMap(LocalVotedMap, DiffIndex, 0, Rig.bNativeHandTest, Rig.bPhysicalReloadDefault, GameLengthIndex, MenuPerkIndex + 1), TRAVEL_Absolute, False);
            return;
        }
    }

    // Advance Solo Match Lobby Ready-Up countdown smoothly!
    // (In Co-op Listen Server, KFVRDevMutator advances the authoritative all-ready countdown & ServerTravels everyone!)
    if (Level.NetMode == NM_Standalone && ActiveScreen == SCR_LOBBY && bLobbyReady)
    {
        LobbyCountdown -= RealDelta;
        if (LobbyCountdown <= 0.0)
        {
            LaunchLobbyMatch();
            return;
        }
    }

    GetAxes(Rotation, Front, Right, Up);
    PanelH = FMax(32.0, DrawScale * 100.0);
    PanelW = PanelH * 1.18;
    MaxReach = 3.5 * Units;
    if (bChurchHubFixed) MaxReach = 14.0 * Units;
    bHasForceStart = CanForceStartMatch(Level.NetMode);

    HoverRow = -1; bHoverRightHalf = False; HoverGalleryTile = -1; HoverGalleryNav = -1; CursorU = -1; CursorV = -1;
    bLaserHoverBoard = False;
    PokeHit = -1; Poked = False; BestD = 0.095 * Units;

    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;

    bCanInput = (Rig.Trader == None || !Rig.Trader.bOpen)
        && (Rig.StatusDisplay == None || !Rig.StatusDisplay.bLaserHoverPad)
        && (Rig.WeaponWheel == None || !Rig.WeaponWheel.bOpen)
        && (Rig.HolsterProps == None || !Rig.HolsterProps.IsHubRigEditorBlockingFire());

    if (!bCanInput)
    {
        RefreshMapPreview();
        Snapshot();
        return;
    }

    // 1. Direct tactile finger poke for simple screens (Main, Pause, Options Hub, Cheats, Match End Popup)
    if (ActiveScreen == SCR_MAIN || ActiveScreen == SCR_PAUSE || ActiveScreen == SCR_OPTIONS_HUB || ActiveScreen == SCR_CHEATS || ActiveScreen == SCR_MATCH_END)
    {
        if ((Rig.Tracking.Flags & 2) != 0)
        {
            FingerPos = Rig.Tracking.RightPosition + vector(Rig.Tracking.RightRotation) * (0.06 * Units);
            D = Abs((FingerPos - Location) dot Front);
            if (D < BestD)
            {
                U = 0.5 - ((FingerPos - Location) dot Right) / PanelW;
                V = 0.5 - ((FingerPos - Location) dot Up) / PanelH;
                if (ActiveScreen == SCR_MATCH_END) CandHit = HitTestMatchEndRow(U, V);
                else CandHit = HitTestSimpleRow(U, V);
                if (CandHit >= 0) { BestD = D; PokeHit = CandHit; }
            }
        }
        if ((Rig.Tracking.Flags & 1) != 0)
        {
            FingerPos = Rig.Tracking.LeftPosition + vector(Rig.Tracking.LeftRotation) * (0.06 * Units);
            D = Abs((FingerPos - Location) dot Front);
            if (D < BestD)
            {
                U = 0.5 - ((FingerPos - Location) dot Right) / PanelW;
                V = 0.5 - ((FingerPos - Location) dot Up) / PanelH;
                if (ActiveScreen == SCR_MATCH_END) CandHit = HitTestMatchEndRow(U, V);
                else CandHit = HitTestSimpleRow(U, V);
                if (CandHit >= 0) { BestD = D; PokeHit = CandHit; }
            }
        }
        if (PokeHit >= 0)
        {
            HoverRow = PokeHit;
            bLaserHoverBoard = True;
            if (BestD < 0.055 * Units) Poked = True;
        }
        else bPokeLatchedMenu = False;
    }
    else bPokeLatchedMenu = False;

    // 2. Dominant-hand Horzine laser pointer (in Church Hub, ONLY Trigger clicks so Grip never conflicts with weapons!)
    if (bChurchHubFixed) Down = (Rig.DominantTrigger() > 0.75);
    else Down = (Rig.DominantTrigger() > 0.75 || Rig.DominantGrip() > 0.75);

    if (HoverRow < 0 && Rig.DominantTracked())
    {
        Origin = Rig.DominantHandPosition();
        Ray = vector(Rig.DominantHandRotation());
        Den = Ray dot Front;
        if (Den < -0.01)
        {
            T = ((Location - Origin) dot Front) / Den;
            if (T > 0.0 && T < MaxReach)
            {
                Hit = Origin + Ray * T;
                U = 0.5 - ((Hit - Location) dot Right) / PanelW;
                V = 0.5 - ((Hit - Location) dot Up) / PanelH;
                if (U >= 0.0 && U <= 1.0 && V >= 0.0 && V <= 1.0)
                {
                    CursorU = U; CursorV = V;
                    bLaserHoverBoard = True;
                    if (ActiveScreen == SCR_MAP_GALLERY || ActiveScreen == SCR_MAP_VOTE || ActiveScreen == SCR_CHAR_GALLERY)
                    {
                        HoverGalleryTile = GalleryTileAtUV(U, V);
                        HoverGalleryNav = GalleryNavAtUV(U, V);
                        if ((ActiveScreen == SCR_MAP_GALLERY || ActiveScreen == SCR_MAP_VOTE) && HoverGalleryNav < 0)
                            HoverGalleryNav = MapGalleryHeaderHitAtUV(U, V);
                        if (HoverGalleryTile >= 0) HoverRow = 100 + HoverGalleryTile;
                        else if (HoverGalleryNav >= 0) HoverRow = 200 + HoverGalleryNav;
                    }
                    else if (ActiveScreen == SCR_MATCH_END)
                    {
                        HoverRow = HitTestMatchEndRow(U, V);
                    }
                    else if (ActiveScreen == SCR_CLASS_SELECT)
                    {
                        HoverRow = ClassSelectHitAtUV(U, V);
                    }
                    else if (ActiveScreen == SCR_LOBBY)
                    {
                        HoverRow = LobbyWidgetAtUV(U, V, CandRight, bHasForceStart);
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
                        PointerDot.SetLocation(Hit + Front * (0.008 * Units));
                        PointerDot.SetRotation(Rotation);
                        PointerDot.SetDrawScale(PanelH * 0.012 / 100.0);
                        PointerDot.SetDrawScale3D(vect(0.35, 1.0, 1.0));
                        PointerDot.bHidden = False;
                    }
                }
            }
        }
    }

    // Thumbstick scrolling (in Church Hub, only scroll when actively aiming at the Altar board!)
    bStickUp = (Rig.Tracking.Flags & 256) != 0;
    bStickDown = (Rig.Tracking.Flags & 512) != 0;
    if (!bChurchHubFixed || bLaserHoverBoard)
    {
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
        else if (ActiveScreen == SCR_MAP_GALLERY || ActiveScreen == SCR_MAP_VOTE)
        {
            MaxScr = Max(0, TotalGridRows(FilteredMapIndices.Length) - GALLERY_VISIBLE_ROWS);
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
    }
    bStickUpPrev = bStickUp; bStickDownPrev = bStickDown;

    if ((HoverRow != LastHoverRow || bHoverRightHalf != bLastHoverRightHalf) && HoverRow >= 0) PulseDominant(0.12, 10);
    LastHoverRow = HoverRow;
    bLastHoverRightHalf = bHoverRightHalf;

    RefreshMapPreview();
    Snapshot();

    if (Poked && !bPokeLatchedMenu)
    {
        bPokeLatchedMenu = True;
        if (ActiveScreen == SCR_MATCH_END)
        {
            if (PokeHit == 0)
            {
                LoadMapList();
                RebuildFilteredMapList();
                MapScrollRow = 0; HoverGalleryTile = -1; HoverGalleryNav = -1;
                ActiveScreen = SCR_MAP_VOTE;
                EnsureGalleryThumbsForScroll(MapScrollRow);
                PulseDominant(0.28, 20);
                Snapshot();
            }
            else if (PokeHit == 1) ReturnToLobbyFromMatch();
        }
        else ExecuteSimpleRow(PokeHit);
        return;
    }

    CloseDown = (Rig.Tracking.Flags & 32) != 0;
    if (!Down) bSelectArmed = True;
    if (!CloseDown) bCloseArmed = True;

    if ((!bChurchHubFixed || bLaserHoverBoard) && bCloseArmed && CloseDown && !bClosePrevious)
    {
        bCloseArmed = False;
        if (ActiveScreen == SCR_MAP_VOTE) { ActiveScreen = SCR_MATCH_END; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_MATCH_END) { RecenterToHead(); PulseDominant(0.16, 12); Snapshot(); }
        else if (ActiveScreen == SCR_MAP_GALLERY) { ActiveScreen = SCR_LOBBY; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_CHAR_GALLERY) { ActiveScreen = CharReturnScreen; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_CLASS_SELECT) { ActiveScreen = SCR_LOBBY; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_OPTIONS_LIST) { ActiveScreen = SCR_OPTIONS_HUB; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_OPTIONS_HUB) { ActiveScreen = OptionsReturnScreen; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_LOBBY) { if (Level.NetMode == NM_Standalone) SetCoopReadyState(False); ActiveScreen = LobbyReturnScreen; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_JOIN) { ActiveScreen = SCR_MAIN; PulseDominant(0.20, 14); Snapshot(); }
        else if (ActiveScreen == SCR_CHEATS) { ActiveScreen = SCR_PAUSE; PulseDominant(0.20, 14); Snapshot(); }
        else if (bSafeRoomMode)
        {
            if (!bChurchHubFixed) RecenterToHead();
            PulseDominant(0.16, 12);
            Snapshot();
        }
        else CloseMenu();
    }
    else if (bLaserHoverBoard && bSelectArmed && Down && !bSelectPrevious)
    {
        if (ActiveScreen == SCR_MATCH_END && HoverRow >= 0)
        {
            if (HoverRow == 0)
            {
                LoadMapList();
                RebuildFilteredMapList();
                MapScrollRow = 0; HoverGalleryTile = -1; HoverGalleryNav = -1;
                ActiveScreen = SCR_MAP_VOTE;
                EnsureGalleryThumbsForScroll(MapScrollRow);
                PulseDominant(0.28, 20);
                Snapshot();
            }
            else if (HoverRow == 1)
            {
                ReturnToLobbyFromMatch();
                return;
            }
            bSelectArmed = False;
        }
        else if (ActiveScreen == SCR_MAP_GALLERY || ActiveScreen == SCR_MAP_VOTE)
        {
            MaxScr = Max(0, TotalGridRows(FilteredMapIndices.Length) - GALLERY_VISIBLE_ROWS);
            PickIdx = MapScrollRow * GALLERY_COLS + HoverGalleryTile;
            if (HoverGalleryTile >= 0 && PickIdx >= 0 && PickIdx < FilteredMapIndices.Length)
            {
                if (ActiveScreen == SCR_MAP_VOTE)
                {
                    MapIndex = FilteredMapIndices[PickIdx];
                    CastMapVote(InstalledMaps[MapIndex]);
                    bSelectArmed = False;
                    RefreshMapPreview();
                }
                else
                {
                    MapIndex = FilteredMapIndices[PickIdx];
                    SelectedMapName = InstalledMaps[MapIndex];
                    PublishHostLobbySettings();
                    ActiveScreen = SCR_LOBBY;
                    bSelectArmed = False;
                    PulseDominant(0.28, 22);
                    RefreshMapPreview();
                    Snapshot();
                }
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
                MapScrollRow = ScrollRowFromTrackV(CursorV, FilteredMapIndices.Length);
                MapGalleryPage = MapScrollRow / GALLERY_VISIBLE_ROWS;
                EnsureGalleryThumbsForScroll(MapScrollRow);
                bSelectArmed = False; PulseDominant(0.18, 12); Snapshot();
            }
            else if (HoverGalleryNav == 4)
            {
                MapFilterMode = 0;
                RebuildFilteredMapList();
                MapScrollRow = Clamp(Max(0, GalleryListIndexForMaster(MapIndex)) / GALLERY_COLS, 0, Max(0, TotalGridRows(FilteredMapIndices.Length) - GALLERY_VISIBLE_ROWS));
                EnsureGalleryThumbsForScroll(MapScrollRow);
                bSelectArmed = False; PulseDominant(0.22, 14); Snapshot();
            }
            else if (HoverGalleryNav == 5)
            {
                MapFilterMode = 1;
                RebuildFilteredMapList();
                MapScrollRow = 0;
                EnsureGalleryThumbsForScroll(MapScrollRow);
                bSelectArmed = False; PulseDominant(0.22, 14); Snapshot();
            }
            else if (HoverGalleryNav == 6)
            {
                if (Rig != None && Rig.PC != None) Rig.PC.SyncSteamWorkshop();
                LoadMapList(True);
                EnsureGalleryThumbsForScroll(MapScrollRow);
                if (Rig != None) Rig.ShowRigToast("MAPS REFRESHED", InstalledMaps.Length $ " total maps (" $ CustomMapCount() $ " custom)", "Steam Workshop sync also requested", 2.4);
                bSelectArmed = False; PulseDominant(0.26, 18); Snapshot();
            }
            else if (HoverGalleryNav == 2)
            {
                if (ActiveScreen == SCR_MAP_VOTE) ActiveScreen = SCR_MATCH_END;
                else ActiveScreen = SCR_LOBBY;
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
                    ActiveScreen = CharReturnScreen;
                else
                    SelectCharacter(PickIdx);
                bSelectArmed = False;
                PulseDominant(0.28, 22);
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
        else if (ActiveScreen == SCR_CLASS_SELECT && HoverRow >= 0)
        {
            if (HoverRow == 20)
            {
                ActiveScreen = SCR_LOBBY;
                PulseDominant(0.22, 16);
                Snapshot();
            }
            else if (HoverRow >= 0 && HoverRow < 7)
            {
                if (HoverRow == MenuPerkIndex)
                    ActiveScreen = SCR_LOBBY;
                else
                    SelectPerk(HoverRow);
                PulseDominant(0.28, 22);
                Snapshot();
            }
            bSelectArmed = False;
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

// Brighter Horzine crimson/slate panel chrome so the fixed Altar Main Menu stands out cleanly in the dark church!
simulated function DrawClassicKFPanel(ScriptedTexture Tex, int W, int H, int HeaderH)
{
    local color PanelBg, OuterRed, InnerRed, DarkSteel;
    if (Tex == None || White == None) return;
    PanelBg   = MakeColor(24, 20, 22);
    OuterRed  = MakeColor(218, 36, 40);
    InnerRed  = MakeColor(156, 30, 34);
    DarkSteel = MakeColor(44, 22, 24);

    Tex.DrawTile(0, 0, W, H, 0, 0, 1, 1, White, PanelBg);
    if (KFBorderTex != None)
        Tex.DrawTile(0, 0, W, H, 0, 0, KFBorderTex.USize, KFBorderTex.VSize, KFBorderTex, MakeColor(186, 98, 98));
    Tex.DrawTile(16, 16, W - 32, H - 32, 0, 0, 1, 1, White, PanelBg);
    Tex.DrawTile(16, 16, W - 32, HeaderH - 16, 0, 0, 1, 1, White, DarkSteel);

    Tex.DrawTile(0, 0, W, 8, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(0, H - 8, W, 8, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(0, 0, 8, H, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 8, 0, 8, H, 0, 0, 1, 1, White, OuterRed);

    Tex.DrawTile(14, 14, W - 28, 3, 0, 0, 1, 1, White, InnerRed);
    Tex.DrawTile(14, H - 17, W - 28, 3, 0, 0, 1, 1, White, InnerRed);
    Tex.DrawTile(14, 14, 3, H - 28, 0, 0, 1, 1, White, InnerRed);
    Tex.DrawTile(W - 17, 14, 3, H - 28, 0, 0, 1, 1, White, InnerRed);

    Tex.DrawTile(14, HeaderH, W - 28, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(18, 18, 52, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(18, 18, 4, 40, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 70, 18, 52, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 22, 18, 4, 40, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(18, H - 22, 52, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(18, H - 58, 4, 40, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 70, H - 22, 52, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 22, H - 58, 4, 40, 0, 0, 1, 1, White, OuterRed);
}

simulated function DrawCrosshair(ScriptedTexture Tex, color GoldCol)
{
    // Reticle rendered via 3D PointerDot with zero 1024x1024 ScriptedTexture redraw overhead.
}

simulated function DrawLobbyScreen(ScriptedTexture Tex, color GoldCol)
{
    local int I, YPos, SecsLeft, RosterCount, PerkLv, LineH, MaxLines;
    local color BorderRed, BrightRed, GreenEdge, GreenFill, AmberEdge, AmberFill, Fill, Edge, Accent, Ink, ValInk;
    local string Labels[4], Vals[4], PlayerName, ReadyLabel, ModeTag, EffectsRaw, OtherPerk;
    local array<string> EffectLines;
    local Material Thumb, PIcon, Portrait;
    local PlayerReplicationInfo PRI;
    local KFPlayerReplicationInfo OtherKFPRI;
    local KFVRBodyReplica Rep;
    local class<KFVeterancyTypes> SelVet;
    local bool bCanHostEdit, bHasForceStart, bOtherReady;

    BorderRed = MakeColor(148, 24, 28);
    BrightRed = MakeColor(244, 54, 54);
    GreenEdge = MakeColor(62, 218, 132);
    GreenFill = MakeColor(18, 62, 36);
    AmberEdge = MakeColor(246, 178, 56);
    AmberFill = MakeColor(86, 44, 14);
    bCanHostEdit = CanEditHostMatchSettings(Level.NetMode);
    bHasForceStart = CanForceStartMatch(Level.NetMode);

    DrawClassicKFPanel(Tex, 1024, 1024, 112);
    DrawFittedText(Tex, 38, 12, 600, 26, "KILLING FLOOR 1  //  WEST LONDON CHURCH HUB", SmallFont, MakeColor(196, 152, 152));
    if (Level.NetMode == NM_ListenServer)
        DrawFittedText(Tex, 38, 42, 620, 56, "CO-OP HOST LOBBY", TitleFont, BrightRed);
    else if (Level.NetMode == NM_Client)
        DrawFittedText(Tex, 38, 42, 620, 56, "CO-OP MATCH LOBBY", TitleFont, BrightRed);
    else if (bLobbySandboxMode)
        DrawFittedText(Tex, 38, 42, 620, 56, "SANDBOX / FIRING RANGE", TitleFont, GoldCol);
    else
        DrawFittedText(Tex, 38, 42, 620, 56, "SOLO MATCH LOBBY", TitleFont, BrightRed);

    // Top-right Ready / Countdown Status Badge
    if (LobbyCountdown > 0.05)
    {
        SecsLeft = Max(1, int(LobbyCountdown + 0.99));
        Tex.DrawTile(680, 24, 308, 64, 0, 0, 1, 1, White, GreenEdge);
        Tex.DrawTile(684, 28, 300, 56, 0, 0, 1, 1, White, GreenFill);
        DrawFittedText(Tex, 692, 30, 284, 52, "DEPLOYING (" $ SecsLeft $ "s)", KFBodyFont, MakeColor(235, 255, 240), True);
    }
    else if (bLobbyReady)
    {
        Tex.DrawTile(680, 24, 308, 64, 0, 0, 1, 1, White, GreenEdge);
        Tex.DrawTile(684, 28, 300, 56, 0, 0, 1, 1, White, GreenFill);
        DrawFittedText(Tex, 692, 30, 284, 52, "READY  (WAITING)", KFBodyFont, MakeColor(235, 255, 240), True);
    }
    else
    {
        Tex.DrawTile(680, 24, 308, 64, 0, 0, 1, 1, White, BorderRed);
        Tex.DrawTile(684, 28, 300, 56, 0, 0, 1, 1, White, MakeColor(34, 14, 16));
        DrawFittedText(Tex, 692, 30, 284, 52, "WAITING TO READY", KFBodyFont, GoldCol, True);
    }

    // LEFT TOP: Squad Roster Box (X=36..492, Y=124..340)
    Tex.DrawTile(36, 124, 456, 216, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(39, 127, 450, 210, 0, 0, 1, 1, White, MakeColor(16, 12, 14));
    Tex.DrawTile(39, 127, 450, 34, 0, 0, 1, 1, White, MakeColor(48, 16, 18));

    RosterCount = 1;
    PlayerName = "SURVIVOR";
    if (Rig != None && Rig.PC != None && Rig.PC.PlayerReplicationInfo != None && Rig.PC.PlayerReplicationInfo.PlayerName != "")
        PlayerName = Caps(Rig.PC.PlayerReplicationInfo.PlayerName);
    if (Level.NetMode == NM_ListenServer) ModeTag = "SQUAD ROSTER  (HOSTING CO-OP)";
    else if (Level.NetMode == NM_Client) ModeTag = "SQUAD ROSTER  (CO-OP CLIENT)";
    else ModeTag = "SQUAD ROSTER  (SOLO 1/1)";
    DrawFittedText(Tex, 50, 128, 430, 32, ModeTag, SmallFont, GoldCol);

    // Row 0: Local VR Player
    Tex.DrawTile(46, 168, 436, 38, 0, 0, 1, 1, White, MakeColor(28, 20, 22));
    DrawFittedText(Tex, 54, 170, 192, 34, PlayerName, SmallFont, MakeColor(246, 246, 250));
    DrawFittedText(Tex, 248, 170, 124, 34, ShortPerkNameAt(MenuPerkIndex), TinyFont, GoldCol, True);
    if (bLobbyReady) { ReadyLabel = "READY"; Ink = GreenEdge; }
    else { ReadyLabel = "NOT READY"; Ink = MakeColor(225, 92, 86); }
    DrawFittedText(Tex, 374, 170, 102, 34, ReadyLabel, TinyFont, Ink, False, True);

    // Connected Co-op Teammates (live Ready status from replicated KFVRBodyReplica / PRI!)
    if (Level.GRI != None)
    {
        for (I = 0; I < Level.GRI.PRIArray.Length && RosterCount < 4; I++)
        {
            PRI = Level.GRI.PRIArray[I];
            if (PRI == None || (Rig != None && Rig.PC != None && PRI == Rig.PC.PlayerReplicationInfo)) continue;
            bOtherReady = PRI.bReadyToPlay;
            foreach DynamicActors(class'KFVRBodyReplica', Rep)
            {
                if (Rep.BoundPawn != None && Rep.BoundPawn.PlayerReplicationInfo == PRI)
                {
                    bOtherReady = Rep.bNetLobbyReady;
                    break;
                }
            }
            OtherPerk = "";
            OtherKFPRI = KFPlayerReplicationInfo(PRI);
            if (OtherKFPRI != None && OtherKFPRI.ClientVeteranSkill != None)
                OtherPerk = ShortPerkNameAt(PerkIndexOf(OtherKFPRI.ClientVeteranSkill));
            YPos = 168 + RosterCount * 40;
            Tex.DrawTile(46, YPos, 436, 36, 0, 0, 1, 1, White, MakeColor(22, 18, 20));
            DrawFittedText(Tex, 54, YPos + 2, 192, 32, Caps(PRI.PlayerName), SmallFont, MakeColor(218, 222, 230));
            if (OtherPerk != "") DrawFittedText(Tex, 248, YPos + 2, 124, 32, OtherPerk, TinyFont, MakeColor(200, 186, 140), True);
            if (bOtherReady) DrawFittedText(Tex, 374, YPos + 2, 102, 32, "READY", TinyFont, GreenEdge, False, True);
            else DrawFittedText(Tex, 374, YPos + 2, 102, 32, "NOT READY", TinyFont, MakeColor(210, 118, 112), False, True);
            RosterCount++;
        }
    }
    if (RosterCount == 1)
    {
        if (Level.NetMode == NM_ListenServer)
            DrawFittedText(Tex, 54, 232, 420, 88, "CO-OP LOBBY LIVE! FRIENDS CAN JOIN THIS CHURCH HUB NOW VIA IP OR LAUNCHER", TinyFont, MakeColor(148, 226, 182), True);
        else
            DrawFittedText(Tex, 54, 232, 420, 88, "FREE TRADER BEHIND YOU  |  3D RIG ALCOVE LEFT  |  FIRING RANGE RIGHT", TinyFont, MakeColor(178, 184, 196), True);
    }

    // LEFT MIDDLE: Compact Clickable Map Select Card (X=36..492, Y=354..538)
    Edge = BorderRed; Fill = MakeColor(20, 14, 16);
    if (HoverRow == 5 && bCanHostEdit) { Edge = GoldCol; Fill = MakeColor(116, 20, 24); }
    Tex.DrawTile(36, 354, 456, 184, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(39, 357, 450, 178, 0, 0, 1, 1, White, Fill);
    if (InstalledMaps.Length == 0) LoadMapList();
    Thumb = None;
    if (MapIndex >= 0 && MapIndex < DynMapThumbnails.Length && InstalledMaps[MapIndex] ~= CurrentMapName())
    {
        Thumb = DynMapThumbnails[MapIndex];
        if (Thumb == None && DynMapThumbLoaded[MapIndex] == 0) { EnsureSingleMapThumb(MapIndex); Thumb = DynMapThumbnails[MapIndex]; }
    }
    if (Thumb != None)
    {
        if (Thumb.MaterialUSize() > 0 && Thumb.MaterialVSize() > 0)
            Tex.DrawTile(46, 366, 248, 160, 0, 0, Thumb.MaterialUSize(), Thumb.MaterialVSize(), Thumb, MakeColor(255, 255, 255));
        else
            Tex.DrawTile(46, 366, 248, 160, 0, 0, 512, 256, Thumb, MakeColor(255, 255, 255));
    }
    else
    {
        Tex.DrawTile(46, 366, 248, 160, 0, 0, 1, 1, White, MakeColor(16, 12, 14));
        DrawFittedText(Tex, 54, 420, 232, 48, CurrentMapName(), SmallFont, MakeColor(180, 128, 128), True);
    }
    if (CurrentMapKind() == 2)
        DrawFittedText(Tex, 304, 372, 176, 26, "CUSTOM MAP", TinyFont, AmberEdge);
    else if (CurrentMapKind() == 1 || IsObjectiveMapName(CurrentMapName()))
        DrawFittedText(Tex, 304, 372, 176, 26, "OBJECTIVE MAP", TinyFont, MakeColor(88, 212, 248));
    else
        DrawFittedText(Tex, 304, 372, 176, 26, "SELECTED MAP", TinyFont, MakeColor(196, 152, 152));
    DrawFittedText(Tex, 304, 404, 176, 56, CurrentMapName(), KFBodyFont, MakeColor(255, 255, 255));
    if (bCanHostEdit)
        DrawFittedText(Tex, 304, 482, 176, 38, "CHANGE MAP >", SmallFont, GoldCol);
    else
        DrawFittedText(Tex, 304, 482, 176, 38, "[HOST SELECTS]", TinyFont, MakeColor(148, 142, 146));

    // LEFT BOTTOM: 4 Crisp Setup Rows (X=36..492, Y=552..846, pitch 74, height 64)
    Labels[0] = "DIFFICULTY";
    Labels[1] = "LENGTH";
    Labels[2] = "CHARACTER";
    Labels[3] = "CHANGE CLASS";
    if (bCanHostEdit)
    {
        Vals[0] = "< " $ DifficultyNameAt(DiffIndex) $ " >";
        Vals[1] = GameLengthNameAt(GameLengthIndex);
    }
    else
    {
        Vals[0] = DifficultyNameAt(DiffIndex);
        Vals[1] = GameLengthNameAt(GameLengthIndex);
    }
    Vals[2] = CurrentCharacterLabel() $ "  >";
    Vals[3] = PerkNameAt(MenuPerkIndex) $ "  >";

    for (I = 0; I < 4; I++)
    {
        YPos = 552 + I * 74;
        Fill = MakeColor(22, 16, 18); Edge = MakeColor(118, 22, 26); Accent = MakeColor(176, 28, 32);
        Ink = MakeColor(216, 214, 218); ValInk = MakeColor(255, 242, 224);
        if (!bCanHostEdit && I < 2)
        {
            Fill = MakeColor(16, 14, 16); Edge = MakeColor(66, 28, 30); Accent = MakeColor(74, 34, 36);
            Ink = MakeColor(146, 142, 148); ValInk = MakeColor(168, 164, 170);
        }
        else if (HoverRow == I)
        {
            Fill = MakeColor(148, 24, 28); Edge = GoldCol; Accent = GoldCol;
            Ink = MakeColor(255, 255, 255); ValInk = MakeColor(255, 240, 168);
        }
        Tex.DrawTile(36, YPos, 456, 64, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(39, YPos + 3, 450, 58, 0, 0, 1, 1, White, Fill);
        Tex.DrawTile(39, YPos + 3, 10, 58, 0, 0, 1, 1, White, Accent);
        DrawFittedText(Tex, 56, YPos + 4, 142, 56, Labels[I], SmallFont, Ink);
        DrawFittedText(Tex, 200, YPos + 4, 278, 56, Vals[I], SmallFont, ValInk, False, True);
    }

    // RIGHT TOP + MIDDLE: EXPANDED SURVIVOR PORTRAIT + BASE-GAME CLASS STAT BOOSTS PANEL (X=508..988, Y=124..686)
    Edge = BorderRed; Fill = MakeColor(18, 14, 16);
    if (HoverRow == 10) { Edge = GoldCol; }
    Tex.DrawTile(508, 124, 480, 562, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(511, 127, 474, 556, 0, 0, 1, 1, White, Fill);

    // Portrait & Survivor Header Bar (clickable -> Character Gallery)
    if (HoverRow == 10) Tex.DrawTile(511, 127, 474, 36, 0, 0, 1, 1, White, MakeColor(136, 22, 26));
    else Tex.DrawTile(511, 127, 474, 36, 0, 0, 1, 1, White, MakeColor(48, 16, 18));
    DrawFittedText(Tex, 524, 129, 286, 32, "SURVIVOR & PERK BONUSES", SmallFont, GoldCol);
    DrawFittedText(Tex, 814, 129, 160, 32, "GALLERY >", TinyFont, GoldCol, False, True);

    // Framed Official KF1 Character Portrait (native 256x512 aspect -> 126x162)
    Tex.DrawTile(522, 172, 132, 166, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(525, 175, 126, 160, 0, 0, 1, 1, White, MakeColor(14, 12, 14));
    Portrait = CurrentCharacterPortrait();
    if (Portrait != None && Portrait.MaterialUSize() > 0 && Portrait.MaterialVSize() > 0)
        Tex.DrawTile(525, 175, 126, 160, 0, 0, Portrait.MaterialUSize(), Portrait.MaterialVSize(), Portrait, MakeColor(255, 255, 255));
    else
        DrawFittedText(Tex, 529, 228, 118, 52, CurrentCharacterLabel(), TinyFont, MakeColor(180, 140, 140), True);

    // Survivor Name + Perk Icon + Class Name + Level Badge
    PerkLv = CurrentPerkLevelFor(MenuPerkIndex);
    SelVet = PerkClassAt(MenuPerkIndex);
    DrawFittedText(Tex, 666, 172, 306, 38, CurrentCharacterLabel(), KFBodyFont, GoldCol);

    PIcon = PerkIcons[Clamp(MenuPerkIndex, 0, 6)];
    if (PerkLv >= 6 && PerkGoldIcons[Clamp(MenuPerkIndex, 0, 6)] != None)
        PIcon = PerkGoldIcons[Clamp(MenuPerkIndex, 0, 6)];
    if (PIcon != None && PIcon.MaterialUSize() > 0 && PIcon.MaterialVSize() > 0)
        Tex.DrawTile(666, 218, 56, 56, 0, 0, PIcon.MaterialUSize(), PIcon.MaterialVSize(), PIcon, MakeColor(255, 242, 242));
    DrawFittedText(Tex, 730, 216, 242, 34, PerkNameAt(MenuPerkIndex), KFBodyFont, MakeColor(255, 255, 255));
    DrawFittedText(Tex, 730, 252, 242, 26, "PERK LEVEL " $ PerkLv, SmallFont, GoldCol);

    Tex.DrawTile(666, 286, 306, 46, 0, 0, 1, 1, White, MakeColor(32, 16, 18));
    DrawFittedText(Tex, 676, 290, 286, 38, "CLICK PORTRAIT TO CHANGE SKIN", TinyFont, MakeColor(208, 198, 200), True);

    // Base-Game Class Stat Boosts Box (X=520..976, Y=348..674)
    Tex.DrawTile(520, 346, 456, 2, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(520, 354, 456, 30, 0, 0, 1, 1, White, MakeColor(36, 14, 16));
    DrawFittedText(Tex, 530, 355, 436, 28, "CLASS STAT BOOSTS  (LV " $ PerkLv $ ")", TinyFont, GoldCol);

    EffectsRaw = "";
    if (SelVet != None) EffectsRaw = SelVet.default.LevelEffects[Clamp(PerkLv, 0, 6)];
    SplitPerkEffects(EffectsRaw, EffectLines);
    MaxLines = Min(EffectLines.Length, 10);
    if (MaxLines > 0)
    {
        LineH = Clamp(286 / MaxLines, 26, 36);
        for (I = 0; I < MaxLines; I++)
        {
            YPos = 390 + I * LineH;
            Tex.DrawTile(526, YPos + (LineH / 2) - 4, 8, 8, 0, 0, 1, 1, White, BrightRed);
            if (MaxLines <= 7) DrawFittedText(Tex, 542, YPos, 430, LineH - 2, EffectLines[I], SmallFont, MakeColor(242, 244, 248));
            else DrawFittedText(Tex, 542, YPos, 430, LineH - 2, EffectLines[I], TinyFont, MakeColor(242, 244, 248));
        }
    }
    else
    {
        DrawFittedText(Tex, 532, 420, 432, 40, "SELECT A CLASS TO VIEW PERK BONUSES", SmallFont, MakeColor(178, 178, 184), True);
    }

    // RIGHT BOTTOM: READY UP (+ HOST FORCE START ON LISTEN SERVER!) (X=508..988, Y=700..842)
    if (bHasForceStart)
    {
        // Left half: Host READY UP / UNREADY (X=508..740, width 232)
        if (bLobbyReady)
        {
            Fill = MakeColor(24, 112, 66); Edge = GoldCol; Ink = MakeColor(255, 255, 255);
            if (HoverRow == 6) Fill = MakeColor(156, 36, 36);
            Tex.DrawTile(508, 700, 232, 142, 0, 0, 1, 1, White, Edge);
            Tex.DrawTile(512, 704, 224, 134, 0, 0, 1, 1, White, Fill);
            if (LobbyCountdown > 0.05)
                DrawFittedText(Tex, 518, 718, 212, 54, "START IN " $ Max(1, int(LobbyCountdown + 0.99)) $ "s", KFBodyFont, Ink, True);
            else
                DrawFittedText(Tex, 518, 718, 212, 54, "READY!", TitleFont, Ink, True);
            DrawFittedText(Tex, 518, 780, 212, 40, "CLICK TO UNREADY", TinyFont, GoldCol, True);
        }
        else
        {
            Fill = GreenFill; Edge = GreenEdge; Ink = MakeColor(240, 255, 244);
            if (HoverRow == 6) { Fill = MakeColor(32, 142, 84); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
            Tex.DrawTile(508, 700, 232, 142, 0, 0, 1, 1, White, Edge);
            Tex.DrawTile(512, 704, 224, 134, 0, 0, 1, 1, White, Fill);
            DrawFittedText(Tex, 518, 718, 212, 56, "READY UP", TitleFont, Ink, True);
            DrawFittedText(Tex, 518, 780, 212, 40, "WAIT FOR SQUAD", TinyFont, MakeColor(192, 245, 212), True);
        }

        // Right half: Host FORCE START (X=752..988, width 236)
        Fill = AmberFill; Edge = AmberEdge; Ink = MakeColor(255, 244, 216);
        if (HoverRow == 11) { Fill = MakeColor(178, 34, 34); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(752, 700, 236, 142, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(756, 704, 228, 134, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 762, 718, 216, 56, "FORCE START", KFBodyFont, Ink, True);
        DrawFittedText(Tex, 762, 780, 216, 40, "START IMMEDIATELY", TinyFont, GoldCol, True);
    }
    else
    {
        // Full-width READY UP / UNREADY (Solo or Co-op Client)
        if (bLobbyReady)
        {
            Fill = MakeColor(24, 112, 66); Edge = GoldCol; Ink = MakeColor(255, 255, 255);
            if (HoverRow == 6) Fill = MakeColor(156, 36, 36);
            Tex.DrawTile(508, 700, 480, 142, 0, 0, 1, 1, White, Edge);
            Tex.DrawTile(512, 704, 472, 134, 0, 0, 1, 1, White, Fill);
            if (LobbyCountdown > 0.05)
                DrawFittedText(Tex, 522, 716, 452, 62, "STARTING IN " $ Max(1, int(LobbyCountdown + 0.99)) $ "...", TitleFont, Ink, True);
            else
                DrawFittedText(Tex, 522, 716, 452, 62, "READY  (WAITING)", TitleFont, Ink, True);
            DrawFittedText(Tex, 522, 784, 452, 38, "CLICK AGAIN TO UNREADY", SmallFont, GoldCol, True);
        }
        else
        {
            Fill = GreenFill; Edge = GreenEdge; Ink = MakeColor(240, 255, 244);
            if (HoverRow == 6) { Fill = MakeColor(32, 142, 84); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
            Tex.DrawTile(508, 700, 480, 142, 0, 0, 1, 1, White, Edge);
            Tex.DrawTile(512, 704, 472, 134, 0, 0, 1, 1, White, Fill);
            DrawFittedText(Tex, 522, 716, 452, 62, "READY UP", TitleFont, Ink, True);
            if (Level.NetMode == NM_Client)
                DrawFittedText(Tex, 522, 784, 452, 38, "MARK READY FOR HOST TO LAUNCH", SmallFont, MakeColor(192, 245, 212), True);
            else
                DrawFittedText(Tex, 522, 784, 452, 38, "LOCK IN LOADOUT + DEPLOY", SmallFont, MakeColor(192, 245, 212), True);
        }
    }

    // BOTTOM 3 NAVIGATION BUTTONS (Y=860..958)
    Fill = MakeColor(38, 16, 18); Edge = BorderRed; Ink = MakeColor(238, 224, 224);
    if (HoverRow == 7) { Fill = MakeColor(156, 26, 30); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(36, 860, 300, 98, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(39, 863, 294, 92, 0, 0, 1, 1, White, Fill);
    if (LobbyReturnScreen == SCR_PAUSE) DrawFittedText(Tex, 48, 866, 276, 86, "< PAUSE MENU", KFBodyFont, Ink, True);
    else DrawFittedText(Tex, 48, 866, 276, 86, "< MAIN MENU", KFBodyFont, Ink, True);

    Fill = MakeColor(22, 16, 18); Edge = BorderRed; Ink = MakeColor(232, 236, 242);
    if (HoverRow == 8) { Fill = MakeColor(148, 24, 28); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(362, 860, 300, 98, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(365, 863, 294, 92, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 374, 866, 276, 86, "OPTIONS  >", KFBodyFont, Ink, True);

    Fill = MakeColor(14, 36, 48); Edge = MakeColor(48, 184, 232); Ink = MakeColor(222, 248, 255);
    if (HoverRow == 9) { Fill = MakeColor(22, 78, 106); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(688, 860, 300, 98, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(691, 863, 294, 92, 0, 0, 1, 1, White, Fill);
    if (bChurchHubFixed) DrawFittedText(Tex, 700, 866, 276, 86, "3D RIG ALCOVE", KFBodyFont, Ink, True);
    else DrawFittedText(Tex, 700, 866, 276, 86, "3D RIG EDITOR", KFBodyFont, Ink, True);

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
        DrawFittedText(Tex, 44, 102, 936, 34, "CLICK TO EQUIP:  " $ HoverName, TextFont, GoldCol);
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

simulated function DrawClassSelectScreen(ScriptedTexture Tex, color GoldCol)
{
    local int I, YPos, PreviewIdx, Lv, PreviewLv, LineH, MaxLines;
    local color BorderRed, BrightRed, GreenEdge, GreenFill, Fill, Edge, Accent, Ink, SubInk;
    local Material PIcon;
    local class<KFVeterancyTypes> PreviewVet;
    local string EffectsRaw;
    local array<string> EffectLines;

    EnsurePerkIcons();
    BorderRed = MakeColor(162, 32, 36);
    BrightRed = MakeColor(248, 58, 58);
    GreenEdge = MakeColor(66, 224, 138);
    GreenFill = MakeColor(22, 68, 42);

    PreviewIdx = MenuPerkIndex;
    if (HoverRow >= 0 && HoverRow < 7) PreviewIdx = HoverRow;
    PreviewIdx = Clamp(PreviewIdx, 0, 6);
    PreviewLv = CurrentPerkLevelFor(PreviewIdx);
    PreviewVet = PerkClassAt(PreviewIdx);

    DrawClassicKFPanel(Tex, 1024, 1024, 118);
    DrawFittedText(Tex, 38, 14, 948, 24, "KILLING FLOOR 1  //  PERK & CLASS LOADOUT", SmallFont, MakeColor(214, 174, 174));
    DrawFittedText(Tex, 38, 40, 620, 48, "CHANGE CLASS", TitleFont, BrightRed);
    DrawFittedText(Tex, 38, 88, 948, 24, "CLICK ANY CLASS ON LEFT TO EQUIP  |  PERK STATS DISPLAYED ON RIGHT", TinyFont, GoldCol);

    // LEFT COLUMN: All 7 classes listed with their KF1 Perk Logos inside each box (X=36..492, Y=132..844)
    for (I = 0; I < 7; I++)
    {
        YPos = 132 + I * 102;
        Lv = CurrentPerkLevelFor(I);
        Fill = MakeColor(32, 24, 26); Edge = BorderRed; Accent = MakeColor(196, 36, 40);
        Ink = MakeColor(242, 242, 246); SubInk = MakeColor(196, 188, 172);
        if (I == MenuPerkIndex)
        {
            Fill = GreenFill; Edge = GreenEdge; Accent = GreenEdge;
            Ink = MakeColor(246, 255, 248); SubInk = MakeColor(178, 246, 204);
        }
        if (HoverRow == I)
        {
            Fill = MakeColor(156, 28, 32); Edge = GoldCol; Accent = GoldCol;
            Ink = MakeColor(255, 255, 255); SubInk = MakeColor(255, 240, 168);
        }

        Tex.DrawTile(36, YPos, 456, 90, 0, 0, 1, 1, White, Edge);
        Tex.DrawTile(39, YPos + 3, 450, 84, 0, 0, 1, 1, White, Fill);
        Tex.DrawTile(39, YPos + 3, 12, 84, 0, 0, 1, 1, White, Accent);

        // Class Logo next to class name inside the same box
        PIcon = PerkIcons[I];
        if (Lv >= 6 && PerkGoldIcons[I] != None) PIcon = PerkGoldIcons[I];
        Tex.DrawTile(58, YPos + 11, 68, 68, 0, 0, 1, 1, White, MakeColor(18, 14, 16));
        if (PIcon != None && PIcon.MaterialUSize() > 0 && PIcon.MaterialVSize() > 0)
            Tex.DrawTile(60, YPos + 13, 64, 64, 0, 0, PIcon.MaterialUSize(), PIcon.MaterialVSize(), PIcon, MakeColor(255, 246, 246));

        DrawFittedText(Tex, 138, YPos + 10, 238, 42, PerkNameAt(I), KFBodyFont, Ink);
        DrawFittedText(Tex, 138, YPos + 52, 238, 28, "PERK LEVEL " $ Lv, SmallFont, SubInk);

        if (I == MenuPerkIndex)
        {
            Tex.DrawTile(382, YPos + 27, 96, 36, 0, 0, 1, 1, White, MakeColor(26, 138, 76));
            DrawFittedText(Tex, 384, YPos + 28, 92, 34, "ACTIVE", SmallFont, MakeColor(255, 255, 255), True);
        }
    }

    // RIGHT COLUMN: Dedicated PERK STATS box (X=508..988, Y=132..844)
    Tex.DrawTile(508, 132, 480, 712, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(511, 135, 474, 706, 0, 0, 1, 1, White, MakeColor(28, 20, 22));
    Tex.DrawTile(511, 135, 474, 42, 0, 0, 1, 1, White, MakeColor(58, 20, 22));
    DrawFittedText(Tex, 524, 138, 448, 36, "PERK STATS", KFBodyFont, GoldCol);

    PIcon = PerkIcons[PreviewIdx];
    if (PreviewLv >= 6 && PerkGoldIcons[PreviewIdx] != None) PIcon = PerkGoldIcons[PreviewIdx];
    Tex.DrawTile(526, 190, 92, 92, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(529, 193, 86, 86, 0, 0, 1, 1, White, MakeColor(16, 12, 14));
    if (PIcon != None && PIcon.MaterialUSize() > 0 && PIcon.MaterialVSize() > 0)
        Tex.DrawTile(533, 197, 78, 78, 0, 0, PIcon.MaterialUSize(), PIcon.MaterialVSize(), PIcon, MakeColor(255, 246, 246));

    DrawFittedText(Tex, 632, 190, 340, 44, PerkNameAt(PreviewIdx), TitleFont, MakeColor(255, 255, 255));
    DrawFittedText(Tex, 632, 236, 340, 28, "PERK LEVEL " $ PreviewLv, SmallFont, GoldCol);
    if (PreviewIdx == MenuPerkIndex)
        DrawFittedText(Tex, 632, 266, 340, 24, "CURRENTLY EQUIPPED", TinyFont, GreenEdge);
    else
        DrawFittedText(Tex, 632, 266, 340, 24, "CLICK LEFT ROW TO EQUIP", TinyFont, MakeColor(214, 204, 196));

    Tex.DrawTile(522, 298, 452, 3, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(522, 308, 452, 34, 0, 0, 1, 1, White, MakeColor(46, 18, 20));
    DrawFittedText(Tex, 532, 310, 432, 30, "STAT BONUSES  (LEVEL " $ PreviewLv $ ")", SmallFont, GoldCol);

    EffectsRaw = "";
    if (PreviewVet != None) EffectsRaw = PreviewVet.default.LevelEffects[Clamp(PreviewLv, 0, 6)];
    SplitPerkEffects(EffectsRaw, EffectLines);
    MaxLines = Min(EffectLines.Length, 11);
    if (MaxLines > 0)
    {
        LineH = Clamp(472 / MaxLines, 34, 48);
        for (I = 0; I < MaxLines; I++)
        {
            YPos = 354 + I * LineH;
            Tex.DrawTile(528, YPos + (LineH / 2) - 5, 10, 10, 0, 0, 1, 1, White, BrightRed);
            if (MaxLines <= 8) DrawFittedText(Tex, 548, YPos, 424, LineH - 2, EffectLines[I], TextFont, MakeColor(246, 248, 252));
            else DrawFittedText(Tex, 548, YPos, 424, LineH - 2, EffectLines[I], SmallFont, MakeColor(246, 248, 252));
        }
    }
    else
    {
        DrawFittedText(Tex, 532, 420, 432, 44, "NO PERK BONUSES REPORTED", SmallFont, MakeColor(190, 190, 196), True);
    }

    // BOTTOM BUTTON: < DONE / BACK TO LOBBY (X=36..988, Y=860..958)
    Fill = GreenFill; Edge = GreenEdge; Ink = MakeColor(244, 255, 246);
    if (HoverRow == 20) { Fill = MakeColor(34, 148, 88); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(36, 860, 952, 98, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(40, 864, 944, 90, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 56, 868, 912, 82, "< DONE  /  BACK TO LOBBY", TitleFont, Ink, True);

    DrawCrosshair(Tex, GoldCol);
}

simulated function DrawMatchEndScreen(ScriptedTexture Tex, color GoldCol)
{
    local color BorderRed, BrightRed, GreenEdge, GreenFill, Fill, Edge, Accent, Ink, SubInk;
    local KFGameReplicationInfo KFGRI;
    local KFPlayerReplicationInfo KFPRI;
    local string MapDisp, StatLine, LeadMap, VoteBanner;
    local int LeadVotes, TotalPlayers, CdSec, CurWave, FinalWave, Kills;

    BorderRed = MakeColor(162, 32, 36);
    BrightRed = MakeColor(248, 58, 58);
    GreenEdge = MakeColor(66, 224, 138);
    GreenFill = MakeColor(22, 68, 42);

    DrawClassicKFPanel(Tex, 1024, 1024, 210);
    if (MatchEndType == 2)
    {
        DrawFittedText(Tex, 48, 22, 928, 30, "KILLING FLOOR 1 VR  //  MISSION ACCOMPLISHED", SmallFont, GreenEdge, True);
        DrawFittedText(Tex, 48, 58, 928, 76, "VICTORY  —  PATRIARCH DEFEATED!", TitleFont, GoldCol, True);
    }
    else
    {
        DrawFittedText(Tex, 48, 22, 928, 30, "KILLING FLOOR 1 VR  //  END OF MATCH", SmallFont, MakeColor(220, 168, 168), True);
        DrawFittedText(Tex, 48, 58, 928, 76, "SQUAD WIPED  —  GAME OVER", TitleFont, BrightRed, True);
    }

    MapDisp = StripMapExtension(string(Level.Outer.Name));
    CurWave = 1; FinalWave = 4; Kills = 0;
    KFGRI = KFGameReplicationInfo(Level.GRI);
    if (KFGRI != None) { CurWave = KFGRI.WaveNumber + 1; FinalWave = Max(1, KFGRI.FinalWave); }
    if (Rig != None && Rig.PC != None)
    {
        KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
        if (KFPRI != None) Kills = KFPRI.Kills;
    }
    StatLine = "MAP: " $ MapDisp $ "   |   WAVE " $ CurWave $ "/" $ FinalWave $ "   |   KILLS: " $ Kills;
    DrawFittedText(Tex, 48, 150, 928, 42, StatLine, KFBodyFont, MakeColor(236, 236, 240), True);

    // Live Map Vote status banner box (Y=252..424)
    LeadMap = LeadingVotedMap(LeadVotes, TotalPlayers);
    CdSec = ActiveVoteCountdownSec();
    Tex.DrawTile(64, 252, 896, 172, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(68, 256, 888, 164, 0, 0, 1, 1, White, MakeColor(24, 16, 18));
    if (CdSec >= 0 && LeadMap != "")
    {
        VoteBanner = "NEXT MAP VOTE ACTIVE:  " $ LeadMap $ "  (" $ FormatVoteBadge(LeadVotes, TotalPlayers) $ ")";
        DrawFittedText(Tex, 88, 276, 848, 54, VoteBanner, KFBodyFont, GoldCol, True);
        DrawFittedText(Tex, 88, 342, 848, 56, "TRAVELING IN " $ CdSec $ " SECONDS  —  OPEN MAP VOTE TO VOTE!", TitleFont, GreenEdge, True);
    }
    else
    {
        DrawFittedText(Tex, 88, 276, 848, 52, "CHOOSE YOUR NEXT ACTION", KFBodyFont, GoldCol, True);
        DrawFittedText(Tex, 88, 338, 848, 56, "VOTE FOR THE NEXT MAP (30s TIMER ON 1ST VOTE) OR RETURN TO LOBBY", SmallFont, MakeColor(218, 222, 230), True);
    }

    // Button 0: NEXT MAP VOTE > (X=64..960, Y=476..656)
    Fill = GreenFill; Edge = GreenEdge; Accent = GreenEdge; Ink = MakeColor(244, 255, 248); SubInk = MakeColor(186, 244, 208);
    if (HoverRow == 0) { Fill = MakeColor(34, 148, 88); Edge = GoldCol; Accent = GoldCol; Ink = MakeColor(255, 255, 255); SubInk = MakeColor(255, 244, 206); }
    Tex.DrawTile(64, 476, 896, 180, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(68, 480, 888, 172, 0, 0, 1, 1, White, Fill);
    Tex.DrawTile(68, 480, 18, 172, 0, 0, 1, 1, White, Accent);
    DrawFittedText(Tex, 108, 496, 824, 80, "NEXT MAP VOTE  >", TitleFont, Ink, True);
    DrawFittedText(Tex, 108, 584, 824, 48, "OPEN MAP SELECTION  |  30s COUNTDOWN STARTS ON FIRST VOTE", TextFont, SubInk, True);

    // Button 1: RETURN TO LOBBY (X=64..960, Y=690..870)
    Fill = MakeColor(48, 20, 22); Edge = BorderRed; Accent = BrightRed; Ink = MakeColor(250, 236, 236); SubInk = MakeColor(218, 198, 198);
    if (HoverRow == 1) { Fill = MakeColor(168, 28, 32); Edge = GoldCol; Accent = GoldCol; Ink = MakeColor(255, 255, 255); SubInk = MakeColor(255, 244, 206); }
    Tex.DrawTile(64, 690, 896, 180, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(68, 694, 888, 172, 0, 0, 1, 1, White, Fill);
    Tex.DrawTile(68, 694, 18, 172, 0, 0, 1, 1, White, Accent);
    DrawFittedText(Tex, 108, 710, 824, 80, "RETURN TO LOBBY", TitleFont, Ink, True);
    DrawFittedText(Tex, 108, 798, 824, 48, "RETURN TO WEST LONDON CHURCH HUB (TRADER, RIG EDITOR & CLASS SELECT)", TextFont, SubInk, True);

    DrawFittedText(Tex, 48, 922, 928, 42, "AIM WITH CONTROLLER LASER + PULL TRIGGER (OR POKE BUTTONS DIRECTLY)", SmallFont, MakeColor(186, 190, 198), True);
    DrawCrosshair(Tex, GoldCol);
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local int I, YPos, SplitPos, Col, Row, TileX, TileY, Idx, MaxRow, Count, StartY, Pitch, Height, FirstShown, LastShown;
    local int MapVotes, TotalPlayers, LeadVotes, CdSec;
    local color Ink, ValInk, Fill, Accent, RowBorder, GoldCol, SubInk;
    local Material Thumb;
    local string SimpleLabels[7], SimpleSubs[7], LeadMap, VoteHeaderLine;
    local bool bDisabledRow, bIsVoteScreen, bMyVoteTile;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;
    GoldCol = MakeColor(255, 214, 110);

    if (ActiveScreen == SCR_MATCH_END) { DrawMatchEndScreen(Tex, GoldCol); return; }
    if (ActiveScreen == SCR_LOBBY) { DrawLobbyScreen(Tex, GoldCol); return; }
    if (ActiveScreen == SCR_CLASS_SELECT) { DrawClassSelectScreen(Tex, GoldCol); return; }
    if (ActiveScreen == SCR_OPTIONS_LIST) { DrawOptionsListScreen(Tex, GoldCol); return; }
    if (ActiveScreen == SCR_JOIN) { DrawJoinScreen(Tex, GoldCol); return; }
    if (ActiveScreen == SCR_CHAR_GALLERY) { DrawCharGalleryScreen(Tex, GoldCol); return; }

    if (ActiveScreen == SCR_MAP_GALLERY || ActiveScreen == SCR_MAP_VOTE)
    {
        bIsVoteScreen = (ActiveScreen == SCR_MAP_VOTE);
        if (InstalledMaps.Length == 0) LoadMapList();
        Count = FilteredMapIndices.Length;
        MaxRow = Max(0, TotalGridRows(Count) - GALLERY_VISIBLE_ROWS);
        MapScrollRow = Clamp(MapScrollRow, 0, MaxRow);
        FirstShown = Min(Count, MapScrollRow * GALLERY_COLS + 1);
        LastShown = Min(Count, MapScrollRow * GALLERY_COLS + 9);
        TotalPlayers = ConnectedPlayerCount();
        LeadMap = LeadingVotedMap(LeadVotes, TotalPlayers);
        CdSec = ActiveVoteCountdownSec();

        DrawClassicKFPanel(Tex, 1024, 1024, 146);
        if (bIsVoteScreen)
        {
            if (CdSec >= 0)
                VoteHeaderLine = "NEXT MAP VOTE  //  COUNTDOWN: " $ CdSec $ "s REMAINING  (" $ TotalPlayers $ " CONNECTED)";
            else
                VoteHeaderLine = "NEXT MAP VOTE  //  30s COUNTDOWN STARTS ON FIRST VOTE  (" $ TotalPlayers $ " CONNECTED)";
            DrawFittedText(Tex, 44, 18, 936, 26, VoteHeaderLine, SmallFont, GoldCol);
            if (CdSec >= 0)
                DrawFittedText(Tex, 44, 48, 396, 48, "VOTE (" $ CdSec $ "s)", TitleFont, MakeColor(74, 238, 146));
            else
                DrawFittedText(Tex, 44, 48, 396, 48, "MAP VOTE", TitleFont, MakeColor(244, 52, 54));
        }
        else
        {
            if (Count > 0)
                DrawFittedText(Tex, 44, 18, 936, 26, "KILLING FLOOR 1  //  MAP GALLERY (" $ FirstShown $ "-" $ LastShown $ " OF " $ Count $ "  |  " $ CustomMapCount() $ " CUSTOM)", SmallFont, MakeColor(196, 152, 152));
            else
                DrawFittedText(Tex, 44, 18, 936, 26, "KILLING FLOOR 1  //  CUSTOM MAPS (0 INSTALLED)", SmallFont, MakeColor(196, 152, 152));
            DrawFittedText(Tex, 44, 48, 396, 48, "MAP SELECT", TitleFont, MakeColor(244, 52, 54));
        }

        // Header Filter & Workshop Refresh Pills (Y=48..94): ALL | CUSTOM | REFRESH
        Fill = MakeColor(24, 16, 18); RowBorder = MakeColor(118, 22, 26); Ink = MakeColor(220, 224, 232);
        if (MapFilterMode == 0) { Fill = MakeColor(22, 68, 42); RowBorder = MakeColor(66, 224, 138); Ink = MakeColor(244, 255, 248); }
        if (HoverGalleryNav == 4) { Fill = MakeColor(156, 26, 30); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(452, 48, 164, 46, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(455, 51, 158, 40, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 458, 52, 152, 38, "ALL (" $ InstalledMaps.Length $ ")", SmallFont, Ink, True);

        Fill = MakeColor(24, 16, 18); RowBorder = MakeColor(118, 22, 26); Ink = MakeColor(232, 212, 166);
        if (MapFilterMode == 1) { Fill = MakeColor(96, 54, 14); RowBorder = GoldCol; Ink = MakeColor(255, 248, 220); }
        if (HoverGalleryNav == 5) { Fill = MakeColor(156, 26, 30); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(626, 48, 178, 46, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(629, 51, 172, 40, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 632, 52, 166, 38, "CUSTOM (" $ CustomMapCount() $ ")", SmallFont, Ink, True);

        Fill = MakeColor(16, 36, 48); RowBorder = MakeColor(52, 178, 224); Ink = MakeColor(218, 246, 255);
        if (HoverGalleryNav == 6) { Fill = MakeColor(24, 84, 114); RowBorder = GoldCol; Ink = MakeColor(255, 255, 255); }
        Tex.DrawTile(814, 48, 174, 46, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(817, 51, 168, 40, 0, 0, 1, 1, White, Fill);
        DrawFittedText(Tex, 820, 52, 162, 38, "REFRESH", SmallFont, Ink, True);

        if (bIsVoteScreen)
        {
            if (LeadMap != "")
                DrawFittedText(Tex, 44, 102, 936, 34, "LEADING: " $ LeadMap $ " (" $ FormatVoteBadge(LeadVotes, TotalPlayers) $ ")  |  YOUR VOTE: " $ LocalVotedMap, TextFont, GoldCol);
            else if (HoverGalleryTile >= 0 && (MapScrollRow * GALLERY_COLS + HoverGalleryTile) < Count)
                DrawFittedText(Tex, 44, 102, 936, 34, "CLICK TO VOTE FOR:  " $ InstalledMaps[FilteredMapIndices[MapScrollRow * GALLERY_COLS + HoverGalleryTile]], TextFont, GoldCol);
            else
                DrawFittedText(Tex, 44, 102, 936, 34, "CLICK ANY MAP TO PLACE YOUR VOTE  |  FIRST VOTE STARTS 30s TIMER", TextFont, GoldCol);
        }
        else if (Rig != None && Rig.PC != None && Rig.PC.SubscribedFileDownloadTitle != "" && Rig.PC.SubscribedFileDownloadIndex >= 0)
            DrawFittedText(Tex, 44, 102, 936, 34, "WORKSHOP SYNC: " $ Rig.PC.SubscribedFileDownloadTitle $ " (" $ int(Rig.PC.DownloadFileProgress * 100.0) $ "%)", TextFont, MakeColor(120, 232, 255));
        else if (HoverGalleryTile >= 0 && (MapScrollRow * GALLERY_COLS + HoverGalleryTile) < Count)
            DrawFittedText(Tex, 44, 102, 936, 34, "CLICK TO SELECT:  " $ InstalledMaps[FilteredMapIndices[MapScrollRow * GALLERY_COLS + HoverGalleryTile]], TextFont, GoldCol);
        else
            DrawFittedText(Tex, 44, 102, 936, 34, "CURRENT: " $ CurrentMapName() $ "  |  SUPPORTS STOCK, KFO & CUSTOM/WORKSHOP MAPS", TextFont, GoldCol);

        if (Count == 0)
        {
            Tex.DrawTile(72, 310, 768, 340, 0, 0, 1, 1, White, MakeColor(138, 24, 28));
            Tex.DrawTile(76, 314, 760, 332, 0, 0, 1, 1, White, MakeColor(20, 14, 16));
            DrawFittedText(Tex, 100, 356, 712, 56, "NO CUSTOM MAPS FOUND YET", TitleFont, GoldCol, True);
            DrawFittedText(Tex, 100, 434, 712, 46, "DROP .ROM FILES INTO KILLINGFLOOR\\MAPS", KFBodyFont, MakeColor(238, 238, 242), True);
            DrawFittedText(Tex, 100, 492, 712, 44, "OR SUBSCRIBE ON STEAM WORKSHOP + CLICK REFRESH ABOVE", SmallFont, MakeColor(186, 198, 210), True);
            DrawFittedText(Tex, 100, 562, 712, 44, "CLICK 'ALL' ABOVE TO VIEW ALL INSTALLED STOCK & KFO MAPS", SmallFont, MakeColor(148, 224, 182), True);
        }

        for (I = 0; I < 9; I++)
        {
            SplitPos = MapScrollRow * GALLERY_COLS + I;
            if (SplitPos >= Count) continue;
            Idx = FilteredMapIndices[SplitPos];
            Col = I % GALLERY_COLS; Row = I / GALLERY_COLS;
            TileX = 36 + Col * 282; TileY = 162 + Row * 240;
            MapVotes = 0;
            bMyVoteTile = False;
            if (bIsVoteScreen)
            {
                MapVotes = VoteCountForMap(InstalledMaps[Idx]);
                bMyVoteTile = (LocalVotedMap != "" && InstalledMaps[Idx] ~= LocalVotedMap);
            }
            RowBorder = MakeColor(118, 22, 26); Fill = MakeColor(24, 16, 18); Ink = MakeColor(232, 232, 236);
            if ((!bIsVoteScreen && Idx == MapIndex) || bMyVoteTile)
            { RowBorder = MakeColor(62, 218, 132); Fill = MakeColor(18, 56, 34); Ink = MakeColor(242, 255, 246); }
            else if (bIsVoteScreen && MapVotes > 0)
            { RowBorder = GoldCol; Fill = MakeColor(48, 36, 16); Ink = MakeColor(255, 246, 216); }
            if (HoverGalleryTile == I) { RowBorder = GoldCol; Fill = MakeColor(148, 24, 28); Ink = MakeColor(255, 255, 255); }
            Tex.DrawTile(TileX, TileY, 266, 226, 0, 0, 1, 1, White, RowBorder);
            Tex.DrawTile(TileX + 4, TileY + 4, 258, 218, 0, 0, 1, 1, White, Fill);
            Thumb = None;
            if (Idx >= 0 && Idx < DynMapThumbnails.Length) Thumb = DynMapThumbnails[Idx];
            if (Thumb != None && Thumb.MaterialUSize() > 0 && Thumb.MaterialVSize() > 0)
                Tex.DrawTile(TileX + 6, TileY + 6, 254, 168, 0, 0, Thumb.MaterialUSize(), Thumb.MaterialVSize(), Thumb, MakeColor(255, 255, 255));
            else
            {
                Tex.DrawTile(TileX + 6, TileY + 6, 254, 168, 0, 0, 1, 1, White, MakeColor(18, 14, 16));
                DrawFittedText(Tex, TileX + 16, TileY + 62, 234, 56, InstalledMaps[Idx], KFBodyFont, MakeColor(170, 130, 130), True);
            }
            if (bIsVoteScreen)
            {
                if (MapVotes > 0)
                {
                    if (bMyVoteTile) Tex.DrawTile(TileX + 6, TileY + 6, 136, 30, 0, 0, 1, 1, White, MakeColor(20, 128, 66));
                    else Tex.DrawTile(TileX + 6, TileY + 6, 136, 30, 0, 0, 1, 1, White, MakeColor(168, 108, 16));
                    DrawFittedText(Tex, TileX + 10, TileY + 6, 128, 30, FormatVoteBadge(MapVotes, TotalPlayers), TinyFont, MakeColor(255, 255, 255), True);
                }
            }
            else if (Idx == MapIndex)
            {
                Tex.DrawTile(TileX + 6, TileY + 6, 114, 26, 0, 0, 1, 1, White, MakeColor(20, 108, 58));
                DrawFittedText(Tex, TileX + 10, TileY + 6, 106, 26, "SELECTED", TinyFont, MakeColor(255, 255, 255), True);
            }
            if (InstalledMapKinds[Idx] == 2)
            {
                Tex.DrawTile(TileX + 150, TileY + 6, 110, 26, 0, 0, 1, 1, White, MakeColor(138, 76, 14));
                if (IsObjectiveMapName(InstalledMaps[Idx]))
                    DrawFittedText(Tex, TileX + 152, TileY + 6, 106, 26, "CUSTOM OBJ", TinyFont, MakeColor(255, 246, 212), True);
                else
                    DrawFittedText(Tex, TileX + 152, TileY + 6, 106, 26, "CUSTOM", TinyFont, MakeColor(255, 246, 212), True);
            }
            else if (InstalledMapKinds[Idx] == 1)
            {
                Tex.DrawTile(TileX + 146, TileY + 6, 114, 26, 0, 0, 1, 1, White, MakeColor(18, 86, 118));
                DrawFittedText(Tex, TileX + 148, TileY + 6, 110, 26, "OBJECTIVE", TinyFont, MakeColor(224, 250, 255), True);
            }
            DrawFittedText(Tex, TileX + 10, TileY + 178, 246, 42, InstalledMaps[Idx], SmallFont, Ink, True);
        }

        DrawGalleryScrollRail(Tex, MapScrollRow, Count, GoldCol);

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
        if (bIsVoteScreen) DrawFittedText(Tex, 700, 897, 276, 82, "< MATCH END", KFBodyFont, Ink, True);
        else DrawFittedText(Tex, 700, 897, 276, 82, "< LOBBY", KFBodyFont, Ink, True);
        DrawCrosshair(Tex, GoldCol);
        return;
    }

    // Simple 3/4/5-row (Main / Pause / Options Hub) or 7-row (Cheats) classic KF1 panel
    Count = SimpleRowCount();
    if (Count == 7) { StartY = 210; Pitch = 108; Height = 88; }
    else if (Count == 4) { StartY = 224; Pitch = 180; Height = 152; }
    else if (Count == 3) { StartY = 260; Pitch = 200; Height = 166; }
    else { StartY = 216; Pitch = 148; Height = 122; }

    if (ActiveScreen == SCR_MAIN)
    {
        TitleLine = "MAIN MENU";
        if (Level.NetMode == NM_Client)
        {
            HintLine = "CO-OP CHURCH HUB  |  READY UP IN MATCH LOBBY  |  FREE TRADER + RANGE ACTIVE";
            SimpleLabels[0] = "CO-OP MATCH LOBBY  >";    SimpleSubs[0] = "CHOOSE CHARACTER, CLASS + READY UP FOR HOST";
            SimpleLabels[1] = "OPTIONS  >";              SimpleSubs[1] = "CONTROLS, RELOADS, RIG, HUD, OPTICS + BODY";
            SimpleLabels[2] = "DISCONNECT TO SOLO HUB";  SimpleSubs[2] = "LEAVE CO-OP SESSION + RETURN TO SOLO CHURCH HUB";
        }
        else
        {
            if (Rig != None && Rig.PC != None && Rig.PC.SubscribedFileDownloadTitle != "" && Rig.PC.SubscribedFileDownloadIndex >= 0)
                HintLine = "STEAM WORKSHOP SYNC: " $ Rig.PC.SubscribedFileDownloadTitle $ " (" $ int(Rig.PC.DownloadFileProgress * 100.0) $ "%)";
            else
                HintLine = "KFVR " $ class'KFVRBodyReplica'.static.GetModVersion() $ "  |  CHURCH HUB: FREE TRADER, 3D RIG ALCOVE & FIRING RANGE";
            SimpleLabels[0] = "SOLO";                             SimpleSubs[0] = "CONFIGURE MAP, CHARACTER + CLASS IN MATCH LOBBY";
            SimpleLabels[1] = "SANDBOX / FIRING RANGE";           SimpleSubs[1] = "50K DOSH + FREE TRADER + ALL DLC WEAPONS UNLOCKED FOR VR TESTING";
            SimpleLabels[2] = "HOST MULTIPLAYER  [COMING SOON!]"; SimpleSubs[2] = "CO-OP HOSTING TEMPORARILY DISABLED DURING SOLO TESTING";
            SimpleLabels[3] = "JOIN MULTIPLAYER  [COMING SOON!]"; SimpleSubs[3] = "CO-OP SERVER JOIN TEMPORARILY DISABLED DURING SOLO TESTING";
            SimpleLabels[4] = "OPTIONS  >";                       SimpleSubs[4] = "CONTROLS, RELOADS, RIG, HUD, OPTICS + BODY";
        }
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
        SimpleLabels[4] = "RETURN TO MAIN MENU";        SimpleSubs[4] = "LEAVE MATCH + RETURN TO WEST LONDON CHURCH HUB";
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
        bDisabledRow = (ActiveScreen == SCR_MAIN && IsMainMenuRowDisabled(I, Level.NetMode));
        Fill = MakeColor(34, 24, 26);
        RowBorder = MakeColor(148, 30, 34);
        Accent = MakeColor(196, 36, 40);
        Ink = MakeColor(244, 242, 246);
        ValInk = MakeColor(255, 246, 234);
        SubInk = MakeColor(216, 220, 228);

        if (bDisabledRow)
        {
            Fill = MakeColor(24, 22, 24); RowBorder = MakeColor(74, 62, 66);
            Accent = MakeColor(86, 78, 82); Ink = MakeColor(138, 136, 144);
            SubInk = MakeColor(118, 114, 120);
        }
        else if ((ActiveScreen == SCR_MAIN && I == 0) || (ActiveScreen == SCR_PAUSE && I == 0))
        {
            Fill = MakeColor(24, 72, 46); RowBorder = MakeColor(72, 210, 132);
            Accent = MakeColor(74, 234, 148); Ink = MakeColor(246, 255, 248);
        }
        else if (ActiveScreen == SCR_MAIN && I == 1)
        {
            Fill = MakeColor(66, 44, 18); RowBorder = MakeColor(224, 168, 56);
            Accent = MakeColor(255, 204, 72); Ink = MakeColor(255, 248, 222);
            SubInk = MakeColor(238, 216, 164);
        }
        if (!bDisabledRow && HoverRow == I)
        {
            Fill = MakeColor(162, 28, 32); RowBorder = GoldCol; Accent = GoldCol;
            Ink = MakeColor(255, 255, 255); ValInk = MakeColor(255, 240, 168);
            SubInk = MakeColor(255, 244, 206);
            if ((ActiveScreen == SCR_MAIN && I == 0) || (ActiveScreen == SCR_PAUSE && I == 0))
                Fill = MakeColor(36, 152, 92);
            else if (ActiveScreen == SCR_MAIN && I == 1)
                Fill = MakeColor(148, 92, 22);
        }

        Tex.DrawTile(38, YPos - 2, 948, Height + 4, 0, 0, 1, 1, White, RowBorder);
        Tex.DrawTile(41, YPos + 1, 942, Height - 2, 0, 0, 1, 1, White, Fill);
        Tex.DrawTile(41, YPos + 1, 14, Height - 2, 0, 0, 1, 1, White, Accent);

        if (Count <= 5 && SimpleSubs[I] != "")
        {
            DrawFittedText(Tex, 76, YPos + 14, 884, 62, SimpleLabels[I], TitleFont, Ink, True);
            DrawFittedText(Tex, 76, YPos + 82, 884, 40, SimpleSubs[I], TextFont, SubInk, True);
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

    if (ActiveScreen == SCR_MAIN)
        DrawFittedText(Tex, 48, 944, 928, 36, "SPECIAL THANKS & VR PLAYTESTING / DESIGN FEEDBACK:  EUPHORIA", SmallFont, MakeColor(186, 168, 168), True);

    DrawCrosshair(Tex, GoldCol);
}

simulated function Destroyed()
{
    local int I;
    CloseMenu();
    CharRecords.Length = 0;
    for (I = 0; I < DynMapThumbnails.Length; I++) DynMapThumbnails[I] = None;
    DynMapThumbnails.Length = 0;
    DynMapThumbLoaded.Length = 0;
    InstalledMaps.Length = 0;
    InstalledMapKinds.Length = 0;
    FilteredMapIndices.Length = 0;
    for (I = 0; I < 7; I++) { PerkIcons[I] = None; PerkGoldIcons[I] = None; }
    if (PointerBeam != None) { PointerBeam.Skins[0] = None; PointerBeam.Destroy(); PointerBeam = None; }
    if (PointerDot != None) { PointerDot.Skins[0] = None; PointerDot.Destroy(); PointerDot = None; }
    if (MapPreviewScreen != None) { MapPreviewScreen.Skins[0] = None; MapPreviewScreen.Destroy(); MapPreviewScreen = None; }
    if (MapPreviewFrame != None) { MapPreviewFrame.Skins[0] = None; MapPreviewFrame.Destroy(); MapPreviewFrame = None; }
    if (MapPreviewHeader != None) { MapPreviewHeader.Skins[0] = None; MapPreviewHeader.Destroy(); MapPreviewHeader = None; }
    if (BeamMaterial != None) { BeamMaterial.Material = None; BeamMaterial = None; }
    if (MapPreviewMat != None) { MapPreviewMat.Material = None; MapPreviewMat = None; }
    BeamColor = None; DotColor = None; PreviewFrameColor = None; PreviewAccentColor = None; PreviewFallbackColor = None;
    Super.Destroyed();
}

defaultproperties
{
    ScaleGlow=1.25
}
