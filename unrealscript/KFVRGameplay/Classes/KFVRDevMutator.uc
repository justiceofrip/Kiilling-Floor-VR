// Persistent KFVR mutator supporting standalone, listen servers, and dedicated servers.
// Spawns replicated KFVRBodyReplica per player so both VR and flat clients see VR IK
// (head turning, waving, aiming). Tracks ALL KFWeapon classes.
class KFVRDevMutator extends Mutator;
var KFVRWeaponRig Rig;
var bool bSandbox, bSafeRoomMenu, bChurchHub, bHostLobbyStart, bDesktopCompanion, bUnattended, bChurchSetupDone, bHubLaunching, bUnattendedMapAudited;
var Pawn SandboxPawn, InitializedPawn;
var ShopVolume ChurchShop;
var KFVRRangeTarget ChurchTarget;
var KFVRHubGameRules HubRules;
var array<Pawn> HubPositionedPawns;
var array<PlayerController> HubMusicPlayers;
var bool bHubAmbientSilenced;
var int HubMapIndex, HubDiffIndex, HubLengthIndex, RequestedPerkIndex;
var string HubMapName;
var bool bRequestedPerkApplied, bSteamPerkSynced;
var class<KFVeterancyTypes> LastSyncedVet;
var float HubCountdown;
var bool bMatchVoteStarted, bMatchVoteTraveling;
var float MatchVoteCountdown;
var byte MatchEndResult; // 0 = running, 1 = Squad Wiped / Defeat, 2 = Victory / Boss Defeated

static function bool IsWestLondonMapName(string MapName)
{
    return InStr(Caps(MapName), "WESTLONDON") >= 0;
}

static function bool IsInsideChurchHubBounds(vector Loc)
{
    return Loc.X >= -3120.0 && Loc.X <= -2120.0
        && Loc.Y >= -320.0 && Loc.Y <= 920.0
        && Loc.Z >= -3920.0 && Loc.Z <= -3400.0;
}

static function vector ChurchHubSpawnPosForSlot(int SlotIdx)
{
    SlotIdx = SlotIdx % 6;
    if (SlotIdx < 0) SlotIdx += 6;
    // Central red carpet nave facing straight +X toward the Altar Stage Main Menu!
    if (SlotIdx == 0) return vect(-2620.0, 305.0, -3784.0);
    if (SlotIdx == 1) return vect(-2675.0, 262.0, -3784.0);
    if (SlotIdx == 2) return vect(-2675.0, 348.0, -3784.0);
    if (SlotIdx == 3) return vect(-2740.0, 262.0, -3784.0);
    if (SlotIdx == 4) return vect(-2740.0, 348.0, -3784.0);
    return vect(-2800.0, 305.0, -3784.0);
}

// Parse the LAST ?Key=Val occurrence so explicit overrides (e.g. ?KFVRMenu=0)
// always win if UE2 carried over older URL flags across map travel.
static function bool UrlFlagEnabled(string Url, string Key)
{
    local string Rest, Token, UpperKey, Val;
    local int Q, Eq;
    local bool Enabled;
    UpperKey = Caps(Key);
    Rest = Caps(Url);
    Q = InStr(Rest, "?");
    if (Q < 0) return False;
    Rest = Mid(Rest, Q + 1);
    while (Len(Rest) > 0)
    {
        Q = InStr(Rest, "?");
        if (Q >= 0) { Token = Left(Rest, Q); Rest = Mid(Rest, Q + 1); }
        else { Token = Rest; Rest = ""; }
        Eq = InStr(Token, "=");
        if (Eq > 0 && Left(Token, Eq) == UpperKey)
        {
            Val = Mid(Token, Eq + 1);
            Enabled = (Val == "1" || Val == "TRUE");
        }
    }
    return Enabled;
}

static function int UrlIntValue(string Url, string Key, int DefaultVal)
{
    local string Rest, Token, UpperKey, Val;
    local int Q, Eq, OutVal;
    OutVal = DefaultVal;
    UpperKey = Caps(Key);
    Rest = Caps(Url);
    Q = InStr(Rest, "?");
    if (Q < 0) return OutVal;
    Rest = Mid(Rest, Q + 1);
    while (Len(Rest) > 0)
    {
        Q = InStr(Rest, "?");
        if (Q >= 0) { Token = Left(Rest, Q); Rest = Mid(Rest, Q + 1); }
        else { Token = Rest; Rest = ""; }
        Eq = InStr(Token, "=");
        if (Eq > 0 && Left(Token, Eq) == UpperKey)
        {
            Val = Mid(Token, Eq + 1);
            if (Val != "") OutVal = int(Val);
        }
    }
    return OutVal;
}

// Deterministically pick the map with the highest number of votes (tie-breaker: first voted map).
static function string PickWinningVotedMap(array<string> Votes)
{
    local int I, J, Count, BestCount;
    local string BestMap;
    BestCount = 0;
    BestMap = "";
    for (I = 0; I < Votes.Length; I++)
    {
        if (Votes[I] == "") continue;
        Count = 0;
        for (J = 0; J < Votes.Length; J++)
            if (Votes[J] ~= Votes[I]) Count++;
        if (Count > BestCount)
        {
            BestCount = Count;
            BestMap = Votes[I];
        }
    }
    return BestMap;
}

static function int DiffIndexFromGameDifficulty(float GameDiff)
{
    if (GameDiff <= 1.5) return 0; // Beginner (1)
    if (GameDiff <= 3.0) return 1; // Normal (2)
    if (GameDiff <= 4.5) return 2; // Hard (4)
    if (GameDiff <= 6.0) return 3; // Suicidal (5)
    return 4;                      // Hell on Earth (7)
}

function ApplyRequestedPerkTo(PlayerController PC)
{
    local KFPlayerController KFPC;
    local KFPlayerReplicationInfo KFPRI;
    local KFSteamStatsAndAchievements Stats;
    local class<KFVeterancyTypes> DesiredVet;
    local int Lv;
    if (PC == None || RequestedPerkIndex < 0 || RequestedPerkIndex >= 7) return;
    KFPC = KFPlayerController(PC);
    if (KFPC == None) return;
    DesiredVet = class'KFVRStatusDisplay'.static.PerkClassAt(RequestedPerkIndex);
    if (DesiredVet == None) return;
    KFPC.SetSelectedVeterancy(DesiredVet);
    KFPC.SelectVeterancy(DesiredVet, True);
    KFPRI = KFPlayerReplicationInfo(KFPC.PlayerReplicationInfo);
    if (KFPRI != None)
    {
        KFPRI.ClientVeteranSkill = DesiredVet;
        Stats = KFSteamStatsAndAchievements(KFPC.SteamStatsAndAchievements);
        if (Stats != None && Stats.bInitialized)
        {
            Lv = Stats.PerkHighestLevelAvailable(DesiredVet.default.PerkIndex);
            if (Lv >= 0) KFPRI.ClientVeteranSkillLevel = Clamp(Lv, 0, 6);
            LastSyncedVet = DesiredVet;
            bSteamPerkSynced = True;
        }
    }
    bRequestedPerkApplied = True;
}

// Continuously synchronize the player's authentic Steam base-game perk level (0..6) once
// SteamStatsAndAchievements finishes async initialization, AND whenever switching classes!
function SyncSteamPerkLevel(PlayerController PC)
{
    local KFPlayerController KFPC;
    local KFPlayerReplicationInfo KFPRI;
    local KFSteamStatsAndAchievements Stats;
    local class<KFVeterancyTypes> ActiveVet;
    local KFHumanPawn KFP;
    local int Lv;
    if (PC == None) return;
    KFPC = KFPlayerController(PC);
    if (KFPC == None) return;
    Stats = KFSteamStatsAndAchievements(KFPC.SteamStatsAndAchievements);
    if (Stats == None || !Stats.bInitialized) return;
    KFPRI = KFPlayerReplicationInfo(KFPC.PlayerReplicationInfo);
    if (KFPRI == None) return;

    ActiveVet = KFPRI.ClientVeteranSkill;
    if (ActiveVet == None) ActiveVet = KFPC.SelectedVeterancy;
    if (ActiveVet == None && RequestedPerkIndex >= 0 && RequestedPerkIndex < 7)
        ActiveVet = class'KFVRStatusDisplay'.static.PerkClassAt(RequestedPerkIndex);
    if (ActiveVet == None) return;

    if (!bSteamPerkSynced || LastSyncedVet != ActiveVet)
    {
        Lv = Stats.PerkHighestLevelAvailable(ActiveVet.default.PerkIndex);
        if (Lv >= 0)
        {
            KFPRI.ClientVeteranSkill = ActiveVet;
            KFPRI.ClientVeteranSkillLevel = Clamp(Lv, 0, 6);
            LastSyncedVet = ActiveVet;
            bSteamPerkSynced = True;
            KFP = KFHumanPawn(PC.Pawn);
            if (KFP != None) KFP.VeterancyChanged();
        }
    }
}

function NotifyMapVoteCast(string MapName)
{
    local KFVRBodyReplica Rep;
    if (bChurchHub || bMatchVoteTraveling || MapName == "") return;
    if (!bMatchVoteStarted)
    {
        bMatchVoteStarted = True;
        MatchVoteCountdown = 30.0;
    }
    foreach DynamicActors(class'KFVRBodyReplica', Rep)
    {
        Rep.bNetMapVoteStarted = True;
        Rep.NetMapVoteCountdownTenths = int(MatchVoteCountdown * 10.0 + 0.5);
        Rep.NetUpdateTime = Level.TimeSeconds - 1.0;
    }
}

function TravelToVotedMap(string WinMap)
{
    local string Url;
    local int CurDiffIdx, CurLenIdx, LaunchMode, CurPerkIdx;
    local bool bNativeH, bPhysR;
    local KFGameType KFG;
    local PlayerController LocalPC;
    local KFPlayerReplicationInfo KFPRI;
    if (bMatchVoteTraveling || WinMap == "") return;
    bMatchVoteTraveling = True;

    KFG = KFGameType(Level.Game);
    if (KFG != None)
    {
        CurDiffIdx = DiffIndexFromGameDifficulty(KFG.GameDifficulty);
        CurLenIdx = Clamp(KFG.KFGameLength, 0, 2);
    }
    else
    {
        CurDiffIdx = 1;
        CurLenIdx = 1;
    }
    if (Level.NetMode == NM_ListenServer || Level.NetMode == NM_DedicatedServer) LaunchMode = 1;
    else LaunchMode = 0;

    CurPerkIdx = 0;
    if (Rig != None)
    {
        bNativeH = Rig.bNativeHandTest;
        bPhysR = Rig.bPhysicalReloadDefault;
        LocalPC = Rig.PC;
        if (LocalPC != None)
        {
            KFPRI = KFPlayerReplicationInfo(LocalPC.PlayerReplicationInfo);
            if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
                CurPerkIdx = class'KFVRMainMenu'.static.PerkIndexOf(KFPRI.ClientVeteranSkill) + 1;
        }
        Rig.PrepareForLevelTravel();
    }
    Url = class'KFVRMainMenu'.static.BuildDeployUrlForMap(WinMap, CurDiffIdx, LaunchMode, bNativeH, bPhysR, CurLenIdx, CurPerkIdx);
    if (Level.NetMode == NM_Standalone && LocalPC != None)
        LocalPC.ClientTravel(Url, TRAVEL_Absolute, False);
    else
        Level.ServerTravel(Url, False);
}

function PostBeginPlay()
{
    local string Url;
    Super.PostBeginPlay();
    Url = Level.GetLocalURL();
    bDesktopCompanion = UrlFlagEnabled(Url, "KFVRDesktop");
    bUnattended = UrlFlagEnabled(Url, "KFVRUnattended");
    bSafeRoomMenu = !bDesktopCompanion && UrlFlagEnabled(Url, "KFVRMenu");
    bChurchHub = UrlFlagEnabled(Url, "KFVRMenu") && (IsWestLondonMapName(string(Level.Outer.Name)) || IsWestLondonMapName(Url));
    bHostLobbyStart = UrlFlagEnabled(Url, "KFVRHostLobby") || (bChurchHub && Level.NetMode == NM_ListenServer);
    bSandbox = (Level.NetMode == NM_Standalone) && (UrlFlagEnabled(Url, "KFVRSandbox") || bUnattended);
    RequestedPerkIndex = UrlIntValue(Url, "KFVRPerk", -1);
    bRequestedPerkApplied = False;
    bSteamPerkSynced = False;
    LastSyncedVet = None;
    bMatchVoteStarted = False;
    bMatchVoteTraveling = False;
    MatchVoteCountdown = 0.0;
    MatchEndResult = 0;
    HubMapIndex = 0; HubMapName = class'KFVRMainMenu'.static.MapAt(0); HubDiffIndex = 1; HubLengthIndex = 1; HubCountdown = 0.0; bHubLaunching = False;
    if (Level.NetMode != NM_DedicatedServer && !bDesktopCompanion)
        SanitizeStereoLevelActors();
    if (bChurchHub)
    {
        // Neutralize West London's exterior helicopter intro (ChopperProp1, ScriptedTriggers,
        // Movers, street PlayerStart events) AND silence annoying fly/insect/engine ambient
        // sound loops BEFORE any map actor initializes or player logs in!
        SilenceChurchHubChopper();
        SilenceChurchHubAmbientNoise();
        if (Level.Game != None)
        {
            HubRules = Spawn(class'KFVRHubGameRules', self);
            if (HubRules != None)
            {
                HubRules.InitChurchStarts(self);
                if (Level.Game.GameRulesModifiers == None)
                    Level.Game.GameRulesModifiers = HubRules;
                else
                    Level.Game.GameRulesModifiers.AddGameRules(HubRules);
            }
        }
    }
    // Defer SetupChurchHub() to Timer() so all map KFDoorMovers, KFUseTriggers, KFTraderDoors,
    // and ShopVolumes have completed their own PostBeginPlay() and InitialState setup first!
    SetTimer(0.25, True);
}

function bool CheckReplacement(Actor Other, out byte bSuperRelevant)
{
    if (bChurchHub && ScriptedTriggerController(Other) != None)
        return False;
    return Super.CheckReplacement(Other, bSuperRelevant);
}

function ModifyPlayer(Pawn Other)
{
    local PlayerController PC;
    local KFHumanPawn KFP;
    local rotator FaceAltar;
    local int Slot;
    Super.ModifyPlayer(Other);
    if (Other == None) return;
    PC = PlayerController(Other.Controller);
    if (PC == None) return;
    if (!bRequestedPerkApplied && Viewport(PC.Player) != None && RequestedPerkIndex >= 0 && RequestedPerkIndex < 7)
    {
        ApplyRequestedPerkTo(PC);
        KFP = KFHumanPawn(Other);
        if (KFP != None) KFP.VeterancyChanged();
    }
    if (!bChurchHub) return;
    FaceAltar = rot(0, 0, 0);
    if (!IsInsideChurchHubBounds(Other.Location))
    {
        Slot = HubPositionedPawns.Length;
        Other.SetLocation(ChurchHubSpawnPosForSlot(Slot));
    }
    Other.Velocity = vect(0, 0, 0);
    Other.SetRotation(FaceAltar);
    PC.SetRotation(FaceAltar);
    PC.ClientSetRotation(FaceAltar);
    if (!HasPositionedHubPawn(Other))
        HubPositionedPawns[HubPositionedPawns.Length] = Other;
}

static function bool ShouldMuteChurchAmbientSound(string SoundName)
{
    local string U;
    U = Caps(SoundName);
    if (U == "") return False;
    return InStr(U, "BEE") >= 0
        || InStr(U, "INSECT") >= 0
        || InStr(U, "BUZZ") >= 0
        || InStr(U, "FLY") >= 0
        || InStr(U, "FLIES") >= 0
        || InStr(U, "ZOMBIEHOARD") >= 0
        || InStr(U, "SQUEAK") >= 0
        || InStr(U, "FLICKER") >= 0
        || InStr(U, "ENGINE") >= 0
        || InStr(U, "CHOPPER") >= 0
        || InStr(U, "MERLIN") >= 0
        || InStr(U, "FIRE") >= 0
        || InStr(U, "RATTLE") >= 0;
}

static function string ChurchHubMusicTrack()
{
    return "KFMenu";
}

function SilenceChurchHubAmbientNoise()
{
    local Actor A;
    local KFMusicTrigger MT;
    if (!bChurchHub) return;
    foreach AllActors(class'Actor', A)
    {
        if (A.AmbientSound == None) continue;
        if (ShouldMuteChurchAmbientSound(string(A.AmbientSound)) || AmbientSound(A) != None)
        {
            if (InStr(Caps(string(A.AmbientSound)), "STORM") >= 0)
            {
                // Keep soft distant rain/wind barely audible for mood, never overpowering
                A.SoundVolume = Min(A.SoundVolume, 22);
            }
            else
            {
                A.AmbientSound = None;
                A.SoundVolume = 0;
                A.SoundRadius = 0.0;
            }
        }
    }
    foreach AllActors(class'KFMusicTrigger', MT)
    {
        MT.Song = ChurchHubMusicTrack();
        MT.CombatSong = ChurchHubMusicTrack();
        MT.WaveBasedSongs.Length = 0;
        MT.FadeInTime = 1.5;
        MT.FadeOutTime = 1.0;
    }
    bHubAmbientSilenced = True;
}

function bool HasStartedHubMusic(PlayerController PC)
{
    local int I;
    for (I = 0; I < HubMusicPlayers.Length; I++)
        if (HubMusicPlayers[I] == PC) return True;
    return False;
}

function EnsureChurchHubMusicFor(PlayerController PC)
{
    local KFPlayerController KFPC;
    if (!bChurchHub || PC == None || HasStartedHubMusic(PC)) return;
    HubMusicPlayers[HubMusicPlayers.Length] = PC;
    KFPC = KFPlayerController(PC);
    if (KFPC != None)
        KFPC.NetPlayMusic(ChurchHubMusicTrack(), 1.5, 1.0);
    else
        PC.ClientSetInitialMusic(ChurchHubMusicTrack(), MTRAN_Segue);
}

function SilenceChurchHubChopper()
{
    local PlayerStart PS;
    local ScriptedTrigger ST;
    local ScriptedTriggerController STC;
    local ChopperProp CP;
    local Mover M;
    if (!bChurchHub) return;

    // Strip ChopperTakeOffTC/Chopper1FlyIn events from exterior street PlayerStarts
    foreach AllActors(class'PlayerStart', PS)
    {
        if (PS.Event == 'ChopperTakeOffTC' || PS.Event == 'Chopper1FlyIn')
            PS.Event = '';
    }
    // Neutralize ScriptedTrigger1 (Chopper1FlyIn) & ScriptedTrigger2 (ChopperTakeOffTC)
    // before they can play helicopter intro sounds or animations
    foreach AllActors(class'ScriptedTrigger', ST)
    {
        ST.Actions.Length = 0;
        if (ST.TriggerController != None)
        {
            ST.TriggerController.Destroy();
            ST.TriggerController = None;
        }
    }
    foreach DynamicActors(class'ScriptedTriggerController', STC)
    {
        STC.Destroy();
    }
    // Hide, unlink mesh & silence ChopperProp1 (bNoDelete=True) so zero rotor/engine
    // AnimNotify sounds or helicopter fly-in/takeoff animations can ever play
    foreach AllActors(class'ChopperProp', CP)
    {
        CP.SetPropertyText("ChopperAnim", "Do_Nothing");
        CP.SetPropertyText("ChopperTriggeredAnim", "Do_Nothing");
        CP.bTriggered = False;
        CP.bClientTriggered = False;
        CP.bHidden = True;
        CP.AmbientSound = None;
        CP.SoundVolume = 0;
        CP.StopAnimating(True);
        CP.LinkMesh(None);
        CP.SetCollision(False, False, False);
        CP.Disable('Trigger');
        if (CP.PlayerShadow != None) { CP.PlayerShadow.Destroy(); CP.PlayerShadow = None; }
        if (CP.RealtimeShadow != None) { CP.RealtimeShadow.Destroy(); CP.RealtimeShadow = None; }
    }
    // Silence & hide chopper movers (Mover1, Mover2)
    foreach AllActors(class'Mover', M)
    {
        if (M.Tag == 'ChopperTakeOffTC' || M.Tag == 'Chopper1FlyIn')
        {
            M.AmbientSound = None;
            M.SoundVolume = 0;
            M.OpeningSound = None;
            M.OpenedSound = None;
            M.ClosingSound = None;
            M.ClosedSound = None;
            M.MoveAmbientSound = None;
            M.LoopSound = None;
            M.bHidden = True;
            M.Disable('Trigger');
        }
    }
}

function SetHubLobbySettings(int MapIdx, int DiffIdx, int LengthIdx, optional string MapName)
{
    local KFVRBodyReplica Rep;
    HubMapIndex = Max(0, MapIdx);
    MapName = class'KFVRMainMenu'.static.StripMapExtension(MapName);
    if (MapName != "" && !class'KFVRMainMenu'.static.IsExcludedSystemMap(MapName))
        HubMapName = MapName;
    else
        HubMapName = class'KFVRMainMenu'.static.MapAt(HubMapIndex);
    HubDiffIndex = Clamp(DiffIdx, 0, 4);
    HubLengthIndex = Clamp(LengthIdx, 0, 2);
    HubCountdown = 0.0;
    foreach DynamicActors(class'KFVRBodyReplica', Rep)
    {
        Rep.NetLobbyMapIndex = HubMapIndex;
        Rep.NetLobbyMapName = HubMapName;
        Rep.NetLobbyDiffIndex = HubDiffIndex;
        Rep.NetLobbyLengthIndex = HubLengthIndex;
        Rep.NetLobbyCountdownTenths = 0;
        Rep.NetUpdateTime = Level.TimeSeconds - 1.0;
    }
}

function ForceStartCoopMatch(int MapIdx, int DiffIdx, int LengthIdx, optional string MapName)
{
    local string Url;
    local bool bNativeH, bPhysR;
    if (bHubLaunching) return;
    bHubLaunching = True;
    HubMapIndex = Max(0, MapIdx);
    MapName = class'KFVRMainMenu'.static.StripMapExtension(MapName);
    if (MapName != "" && !class'KFVRMainMenu'.static.IsExcludedSystemMap(MapName))
        HubMapName = MapName;
    else if (HubMapName == "")
        HubMapName = class'KFVRMainMenu'.static.MapAt(HubMapIndex);
    HubDiffIndex = Clamp(DiffIdx, 0, 4);
    HubLengthIndex = Clamp(LengthIdx, 0, 2);
    if (Rig != None) { bNativeH = Rig.bNativeHandTest; bPhysR = Rig.bPhysicalReloadDefault; }
    Url = class'KFVRMainMenu'.static.BuildDeployUrlForMap(HubMapName, HubDiffIndex, 1, bNativeH, bPhysR, HubLengthIndex);
    Level.ServerTravel(Url, False);
}

function EnforceChurchHubDoorsAndTrader()
{
    local KFDoorMover DM;
    local KFUseTrigger Trig;
    local KFTraderDoor TD;
    local ShopVolume S;
    local KFGameType KFG;
    local KFGameReplicationInfo KFGRI;
    if (!bChurchHub) return;

    SilenceChurchHubChopper();
    if (!bHubAmbientSilenced) SilenceChurchHubAmbientNoise();

    // 1. Permanently lock & seal Church exit doors (DOOR 1 = ChurchFrontDoors, DOOR 2 = ChurchSideDoors)
    foreach AllActors(class'KFDoorMover', DM)
    {
        if (DM.Tag == 'ChurchFrontDoors' || DM.Tag == 'ChurchSideDoors')
        {
            if (DM.KeyNum != 0 || !DM.bClosed)
            {
                DM.bSealed = False;
                DM.InterpolateTo(0, 0.001);
                DM.bClosed = True;
            }
            DM.bSealed = True;
            DM.bKeyLocked = True;
            DM.bDisallowWeld = True;
            DM.bBlockDamagingOfWeld = True;
            DM.bDamageTriggered = False;
            DM.bSmallArmsDamage = False;
            DM.Health = 999999.0;
            DM.MaxWeld = 999999.0;
            DM.WeldStrength = 0.0;
            DM.DamageThreshold = 999999;
            DM.MyTrigger = None;
            DM.Disable('Trigger');
            if (DM.GetStateName() != '') DM.GotoState('');
        }
    }
    foreach AllActors(class'KFUseTrigger', Trig)
    {
        if (Trig.Event == 'ChurchFrontDoors' || Trig.Event == 'ChurchSideDoors')
        {
            Trig.DoorOwners.Length = 0;
            Trig.bAlwaysShowMessage = False;
            Trig.SetCollision(False, False, False);
            Trig.Disable('Touch');
        }
    }

    // 2. Permanently open the West London Church Trader (ShopVolume1 + KFTraderDoor1)
    if (ChurchShop == None)
    {
        foreach AllActors(class'ShopVolume', S)
        {
            if (S.Event == 'TraderChurch') { ChurchShop = S; break; }
        }
    }
    foreach AllActors(class'ShopVolume', S)
    {
        if (S != ChurchShop && S.bCurrentlyOpen)
            S.CloseShop();
    }
    if (ChurchShop != None)
    {
        ChurchShop.bAlwaysEnabled = True;
        if (!ChurchShop.bCurrentlyOpen)
            ChurchShop.OpenShop();
        if (ChurchShop.MyTrader != None)
            ChurchShop.MyTrader.SetOpen(True);
    }
    foreach AllActors(class'KFTraderDoor', TD)
    {
        if (TD.Tag == 'TraderChurch')
        {
            if (TD.KeyNum == 0 && !TD.bOpening)
                TD.Trigger(ChurchShop, None);
        }
    }

    KFG = KFGameType(Level.Game);
    if (KFG != None)
    {
        KFG.bWaveInProgress = False;
        KFG.bTradingDoorsOpen = True;
        KFG.WaveCountDown = 60;
        KFG.NextMonsterTime = Level.TimeSeconds + 3600.0;
        // Prevent KFGameType from swapping or re-triggering short trader loops while KFMenu plays!
        KFG.CalmMusicPlaying = True;
        KFG.MusicPlaying = False;
        KFGRI = KFGameReplicationInfo(KFG.GameReplicationInfo);
        if (KFGRI != None)
        {
            KFGRI.bWaveInProgress = False;
            KFGRI.TimeToNextWave = 60;
            if (ChurchShop != None) KFGRI.CurrentShop = ChurchShop;
        }
    }
}

function SetupChurchHub()
{
    local rotator TargetRot;
    if (!bChurchHub) return;

    EnforceChurchHubDoorsAndTrader();

    // 3. Spawn permanent replicated Training Target at altar-end of opposite (right) church corridor
    //    (clear in front of the far wall cabinet at X=-2310, facing straight -X down the hallway!)
    if (ChurchTarget == None || ChurchTarget.bDeleteMe)
    {
        TargetRot = rot(0, 32768, 0);
        ChurchTarget = Spawn(class'KFVRRangeTarget', , , vect(-2310.0, 790.0, -3779.5), TargetRot);
        if (ChurchTarget != None)
            ChurchTarget.InitializeTarget(12.0, TargetRot);
    }

    bChurchSetupDone = True;
}

function bool HasPositionedHubPawn(Pawn P)
{
    local int I;
    for (I = 0; I < HubPositionedPawns.Length; I++)
        if (HubPositionedPawns[I] == P) return True;
    return False;
}

function PositionHubPawn(PlayerController PC, int SlotIdx)
{
    local vector Dest;
    local rotator FaceAltar;
    if (PC == None || PC.Pawn == None || HasPositionedHubPawn(PC.Pawn)) return;
    Dest = ChurchHubSpawnPosForSlot(SlotIdx);
    FaceAltar = rot(0, 0, 0); // +X straight down the red carpet toward the Altar stage!
    if (PC.Pawn.SetLocation(Dest))
    {
        PC.Pawn.Velocity = vect(0, 0, 0);
        PC.Pawn.SetRotation(FaceAltar);
        PC.SetRotation(FaceAltar);
        PC.ClientSetRotation(FaceAltar);
        HubPositionedPawns[HubPositionedPawns.Length] = PC.Pawn;
    }
}

// Neutralize UE2 level effects that break stereoscopic VR comfort across eyes:
// 1. 2D screen-space light coronas share one occlusion/fade cache across both eyes and strobe.
// 2. LT_Flicker / LT_Strobe / LT_Blink evaluate random/phase jumps per Render call -> Left/Right eye rivalry.
// 3. Negative ZoneInfo.DistanceFogStart (e.g. -1000 UU on KF-Offices 1F Reception & spawn) pastes
//    planar D3D9 Z-table fog across walls right in front of the player's face.
function SanitizeStereoLevelActors()
{
    local Light L;
    local ZoneInfo Z;
    foreach AllActors(class'Light', L)
    {
        if (L.bCorona) L.bCorona = False;
        if (L.LightType == LT_Flicker || L.LightType == LT_Strobe || L.LightType == LT_Blink)
            L.LightType = LT_SubtlePulse;
    }
    foreach AllActors(class'ZoneInfo', Z)
    {
        if (SkyZoneInfo(Z) != None) continue;
        if (Z.bDistanceFog && Z.DistanceFogStart < 64.0)
            Z.DistanceFogStart = 64.0;
    }
}

// Stock KFWeapon leaves TransientSoundVolume=100.0; melee weapons (Knife, Katana,
// Machete, Axe, Claymore, Scythe) and Single never override it, causing BringUp()
// SelectSound to play at ear-splitting 100x volume in VR headphones.
function SanitizeWeaponAudio(KFWeapon W)
{
    if (W == None) return;
    if (KFMeleeGun(W) != None)
    {
        if (W.TransientSoundVolume > 0.55) W.TransientSoundVolume = 0.55;
    }
    else if (W.TransientSoundVolume > 1.0)
    {
        W.TransientSoundVolume = 1.0;
    }
}

function bool IsUtilityOrDefaultKnife(KFWeapon W)
{
    if (W == None) return True;
    return W.Class == class'Frag'
        || W.Class == class'Knife' || KFVRTrackedKnife(W) != None
        || W.Class == class'Syringe' || KFVRTrackedSyringe(W) != None
        || W.Class == class'Welder' || KFVRTrackedWelder(W) != None;
}

// Pick the authentic KF1 starter firearm/perk weapon when spawning into a round.
function KFWeapon PickStarterWeapon(Pawn P, KFWeapon Preferred)
{
    local Inventory I;
    local KFWeapon W, BestPrimary, FallbackSingle, AnyWeapon;
    if (P == None) return None;
    if (Preferred != None && Preferred.Owner == P && !Preferred.bDeleteMe && !IsUtilityOrDefaultKnife(Preferred))
        return Preferred;
    for (I = P.Inventory; I != None; I = I.Inventory)
    {
        W = KFWeapon(I);
        if (W == None || W.bDeleteMe) continue;
        if (AnyWeapon == None && W.Class != class'Frag') AnyWeapon = W;
        if (KFVRTrackedSingle(W) != None || W.Class == class'Single') FallbackSingle = W;
        if (IsUtilityOrDefaultKnife(W)) continue;
        if (BestPrimary == None || W.Priority > BestPrimary.Priority) BestPrimary = W;
    }
    if (BestPrimary != None) return BestPrimary;
    if (FallbackSingle != None) return FallbackSingle;
    return AnyWeapon;
}

function GiveWeaponSilently(Pawn P, KFWeapon W, optional bool bRestoreAmmo, optional int TotalAmmo, optional int LoadedAmmo)
{
    local Sound SavedSelect;
    if (P == None || W == None) return;
    SanitizeWeaponAudio(W);
    SavedSelect = W.SelectSound;
    W.SelectSound = None;
    W.GiveTo(P);
    W.SelectSound = SavedSelect;
    if (bRestoreAmmo)
    {
        W.ClientForceAmmoUpdate(0, TotalAmmo);
        W.MagAmmoRemaining = LoadedAmmo;
    }
}

// Upgrade audited weapons to specialized adapters in standalone mode.
// On multiplayer servers, keep vanilla weapon classes intact so flat clients
// retain 100% stock behavior while VR players get generic 6DoF + visible IK.
function class<KFWeapon> Replacement(KFWeapon W)
{
    if (Level.NetMode!=NM_Standalone || bDesktopCompanion) return None;
    if (W.Class==class'Welder') return class'KFVRTrackedWelder';
    if (W.Class==class'Syringe') return class'KFVRTrackedSyringe';
    if (W.Class==class'Dualies') return class'KFVRTrackedDualies';
    if (W.Class==class'Knife') return class'KFVRTrackedKnife';
    if (W.Class==class'Single') return class'KFVRTrackedSingle';
    if (W.Class==class'Deagle') return class'KFVRTrackedDeagle';
    if (W.Class==class'MK23Pistol') return class'KFVRTrackedMK23';
    if (W.Class==class'SCARMK17AssaultRifle') return class'KFVRTrackedSCAR';
    if (W.Class==class'Bullpup') return class'KFVRTrackedBullpup';
    return None;
}

function int DefaultSlotFor(KFWeapon W)
{
    return class'KFVRWeaponRig'.static.DefaultSlotFor(W);
}

function bool AttachRig(KFWeapon W)
{
    SanitizeWeaponAudio(W);
    if (W.Class==class'Frag') { Rig.RegisterWeapon(W,6); return True; }
    if (KFVRTrackedWelder(W)!=None)
    { KFVRTrackedWelder(W).VRRig=Rig; KFVRTrackedWelder(W).VRTotalAmmo=W.AmmoAmount(0); Rig.RegisterWeapon(W,5); return True; }
    if (KFVRTrackedSyringe(W)!=None)
    { KFVRTrackedSyringe(W).VRRig=Rig; KFVRTrackedSyringe(W).VRTotalAmmo=W.AmmoAmount(0); Rig.RegisterWeapon(W,4); return True; }
    if (KFVRTrackedDualies(W)!=None)
    { KFVRTrackedDualies(W).VRRig=Rig; KFVRTrackedDualies(W).EnsureFeed(); Rig.RegisterWeapon(W,0); return True; }
    if (KFVRTrackedKnife(W)!=None)
    { KFVRTrackedKnife(W).VRRig=Rig; Rig.RegisterWeapon(W,3); return True; }
    if (KFVRTrackedSingle(W)!=None)
    { KFVRTrackedSingle(W).VRRig=Rig; Rig.RegisterWeapon(W,0); return True; }
    if (KFVRTrackedMK23(W)!=None)
    { KFVRTrackedMK23(W).VRRig=Rig; Rig.RegisterWeapon(W,1); return True; }
    if (KFVRTrackedDeagle(W)!=None)
    { KFVRTrackedDeagle(W).VRRig=Rig; Rig.RegisterWeapon(W,1); return True; }
    if (KFVRTrackedSCAR(W)!=None)
    { KFVRTrackedSCAR(W).VRRig=Rig; Rig.RegisterWeapon(W,2); return True; }
    if (KFVRTrackedBullpup(W)!=None)
    { KFVRTrackedBullpup(W).VRRig=Rig; Rig.RegisterWeapon(W,2); return True; }
    // Any other stock/mod KFWeapon: register directly for generic 6DoF VR aiming & firing!
    if (Replacement(W)==None)
    { Rig.RegisterWeapon(W,DefaultSlotFor(W)); return True; }
    return False;
}

function KFVRBodyReplica EnsureReplica(PlayerController PC)
{
    local KFVRBodyReplica Rep;
    foreach DynamicActors(class'KFVRBodyReplica',Rep)
    {
        if (Rep.Owner==PC) return Rep;
    }
    Rep=Spawn(class'KFVRBodyReplica',PC);
    if (Rep!=None)
    {
        Rep.BoundPawn=PC.Pawn;
        Rep.ServerMutator=self;
        Rep.bNetChurchHub=bChurchHub;
        Rep.bNetLobbyHostActive=(bChurchHub && (Level.NetMode==NM_ListenServer || Level.NetMode==NM_DedicatedServer));
        Rep.NetLobbyMapIndex=HubMapIndex;
        Rep.NetLobbyMapName=HubMapName;
        Rep.NetLobbyDiffIndex=HubDiffIndex;
        Rep.NetLobbyLengthIndex=HubLengthIndex;
    }
    return Rep;
}

function Timer()
{
    local PlayerController PC;
    local KFVRBodyReplica Rep;
    local Inventory I;
    local KFWeapon Old, NewGun, TargetWeapon, InvW;
    local KFWeapon ToReplace[16];
    local class<KFWeapon> NewType;
    local int ReplaceCount, K, Total, Loaded;
    local float SaleValue;
    local bool bNewPawn, bReplacedAny, bWasTarget;
    local Sound SavedSelect;
    local KFMonster Enemy;
    local RedWhisp Wisp;
    local KFGameType KFG;
    local KFGameReplicationInfo KFGRI;
    local KFPlayerController LocalKFPC;
    local KFSteamStatsAndAchievements LocalStats;
    local int PlayerSlot, HumanCount, ReadyCount;
    local string Url, WinMap;
    local array<string> VotedMaps;
    local bool bMatchEndedNow, bWaitSteamInit;

    local KFVRMainMenu AuditMenu;
    local string AuditCustomNames;
    local int AuditIdx;

    if (bSandbox || bSafeRoomMenu || bChurchHub)
    {
        KFG = KFGameType(Level.Game);
        if (KFG != None)
        {
            KFG.NextMonsterTime = Level.TimeSeconds + 3600.0;
            if (bChurchHub)
            {
                KFG.bWaveInProgress = False;
                KFG.bTradingDoorsOpen = True;
                KFG.WaveCountDown = 60;
                KFGRI = KFGameReplicationInfo(KFG.GameReplicationInfo);
                if (KFGRI != None)
                {
                    KFGRI.bWaveInProgress = False;
                    KFGRI.TimeToNextWave = 60;
                    if (ChurchShop != None) KFGRI.CurrentShop = ChurchShop;
                }
            }
        }
        foreach DynamicActors(class'KFMonster', Enemy) Enemy.Destroy();
    }
    if (bChurchHub)
    {
        if (!bChurchSetupDone || ChurchTarget == None || ChurchTarget.bDeleteMe)
            SetupChurchHub();
        else
            EnforceChurchHubDoorsAndTrader();
        // Suppress automatic RedWhisps in Church Hub; ONLY allow wisps explicitly triggered by the Wrist PDA!
        foreach DynamicActors(class'RedWhisp', Wisp)
        {
            if (Wisp.Tag != 'KFVRPdaWisp')
                Wisp.Destroy();
        }
    }
    Url=Level.GetLocalURL();

    PlayerSlot = 0;
    HumanCount = 0;
    ReadyCount = 0;
    foreach DynamicActors(class'PlayerController',PC)
    {
        // Maintain one replicated VR IK channel for every human PlayerController on the server.
        Rep=EnsureReplica(PC);
        if (Rep!=None)
        {
            Rep.ServerMutator=self;
            if (Rep.bNetChurchHub != bChurchHub) { Rep.bNetChurchHub = bChurchHub; Rep.NetUpdateTime = Level.TimeSeconds - 1.0; }
            if (Rep.bNetLobbyHostActive != (bChurchHub && (Level.NetMode == NM_ListenServer || Level.NetMode == NM_DedicatedServer)))
            {
                Rep.bNetLobbyHostActive = (bChurchHub && (Level.NetMode == NM_ListenServer || Level.NetMode == NM_DedicatedServer));
                Rep.NetUpdateTime = Level.TimeSeconds - 1.0;
            }
            if (Rep.NetLobbyMapIndex != HubMapIndex || Rep.NetLobbyMapName != HubMapName || Rep.NetLobbyDiffIndex != HubDiffIndex || Rep.NetLobbyLengthIndex != HubLengthIndex)
            {
                Rep.NetLobbyMapIndex = HubMapIndex;
                Rep.NetLobbyMapName = HubMapName;
                Rep.NetLobbyDiffIndex = HubDiffIndex;
                Rep.NetLobbyLengthIndex = HubLengthIndex;
                Rep.NetUpdateTime = Level.TimeSeconds - 1.0;
            }
        }

        if (bChurchHub)
        {
            HumanCount++;
            if (Rep != None && Rep.bNetLobbyReady) ReadyCount++;
            EnsureChurchHubMusicFor(PC);
            // Suppress automatic KF1 Trader path wisp timer on EVERY player in Church Hub!
            if (KFPlayerController(PC) != None && KFPlayerController(PC).bShowTraderPath)
                KFPlayerController(PC).SetShowPathToTrader(False);
            // Zero-stakes free testing for ALL players (Host & Co-op Clients) in Church Hub!
            PC.bGodMode = True;
            if (PC.PlayerReplicationInfo != None && PC.PlayerReplicationInfo.Score < 99999.0)
                PC.PlayerReplicationInfo.Score = 99999.0;
            // Spawn joining Co-op clients immediately into the Church (bypassing stock flat 2D LobbyMenu)
            if (PC.Pawn == None && Level.Game != None && Level.Game.bWaitingToStartMatch)
                PC.ServerRestartPlayer();
            if (PC.Pawn != None && PC.Pawn.Health > 0)
            {
                PositionHubPawn(PC, PlayerSlot);
                // Keep PRI.bReadyToPlay=True so KF1 never stalls in PendingMatch ("Click Ready to start!");
                // Hub Lobby ready status is replicated cleanly via Rep.bNetLobbyReady!
                if (PC.PlayerReplicationInfo != None && !PC.PlayerReplicationInfo.bReadyToPlay)
                    PC.PlayerReplicationInfo.bReadyToPlay = True;
            }
            PlayerSlot++;
        }

        // Local player setup (Standalone or ListenServer host)
        if (Viewport(PC.Player)==None) continue;
        // Desktop companion mode: keep flat-screen play completely stock while still
        // hosting/viewing replicated KFVRBodyReplica arms & heads for VR teammates.
        if (bDesktopCompanion) continue;

        if (bSandbox || bSafeRoomMenu || bChurchHub)
        {
            PC.bGodMode=True;
            if (KFPlayerController(PC)!=None && KFPlayerController(PC).SteamStatsAndAchievements!=None)
                KFPlayerController(PC).SteamStatsAndAchievements.bUsedCheats=True;
        }
        if (!bRequestedPerkApplied && RequestedPerkIndex >= 0 && RequestedPerkIndex < 7)
            ApplyRequestedPerkTo(PC);
        SyncSteamPerkLevel(PC);
        // On real matches, wait up to 2.0s for SteamStatsAndAchievements.bInitialized before
        // auto-spawning Wave 1 so your base Steam perk level (0..6) and Level 5/6 starting gear
        // transfer cleanly into KFVR on Frame 0!
        bWaitSteamInit = False;
        if (!bChurchHub && !bSandbox && !bUnattended && Level.TimeSeconds < 2.0)
        {
            LocalKFPC = KFPlayerController(PC);
            if (LocalKFPC != None)
            {
                LocalStats = KFSteamStatsAndAchievements(LocalKFPC.SteamStatsAndAchievements);
                if (LocalStats != None && !LocalStats.bInitialized)
                    bWaitSteamInit = True;
            }
        }
        // Auto-ready the local VR player so Standalone and Listen matches never hang behind
        // KF1's flat 2D desktop LobbyMenu (without enabling godmode/cheats in real matches).
        if (!bWaitSteamInit && (Level.NetMode==NM_Standalone || Level.NetMode==NM_ListenServer)
            && PC.Pawn==None && Level.Game!=None && Level.Game.bWaitingToStartMatch
            && PC.PlayerReplicationInfo!=None && !PC.PlayerReplicationInfo.bReadyToPlay)
        {
            PC.ServerRestartPlayer();
        }
        if (PC.Pawn==None || PC.Pawn.Health<=0) continue;
        if (Rig==None || Rig.Owner!=PC)
        {
            if (Rig!=None) Rig.Destroy();
            Rig=Spawn(class'KFVRWeaponRig',PC);
            if (Rig!=None)
            {
                Rig.bSafeRoomAutoMenu=bSafeRoomMenu;
                Rig.bChurchHubMode=bChurchHub;
                Rig.bHostLobbyStart=bHostLobbyStart;
                Rig.bSandboxMode=bSandbox;
                Rig.bNativeHandTest=UrlFlagEnabled(Url,"KFVRNativeHands");
                Rig.bPhysicalReloadDefault=UrlFlagEnabled(Url,"KFVRPhysicalReloads");
            }
        }
        if (Rig==None) continue;
        Rig.PC=PC;
        Rig.BodyReplica=Rep;
        Rig.bChurchHubMode=bChurchHub;
        Rig.bSandboxMode=bSandbox;

        bNewPawn=(InitializedPawn!=PC.Pawn);

        // Give sandbox / firing range starter kit & warp right beside the open Trader with 50,000 DOSH + targets!
        if (bSandbox && SandboxPawn!=PC.Pawn)
        {
            SandboxPawn=PC.Pawn;
            NewGun=Spawn(class'Deagle',PC.Pawn); if (NewGun!=None) GiveWeaponSilently(PC.Pawn,NewGun);
            NewGun=Spawn(class'Bullpup',PC.Pawn); if (NewGun!=None) GiveWeaponSilently(PC.Pawn,NewGun);
            NewGun=Spawn(class'Katana',PC.Pawn); if (NewGun!=None) GiveWeaponSilently(PC.Pawn,NewGun);
            if (!bUnattended && !bSafeRoomMenu)
                Rig.TeleportToFiringRange();
        }

        // Preserve PendingWeapon first: right after KFHumanPawn.AddDefaultInventory(),
        // Knife may still be PC.Pawn.Weapon in WS_PutDown while Single/perk gun is PendingWeapon.
        TargetWeapon=KFWeapon(PC.Pawn.PendingWeapon);
        if (TargetWeapon==None || TargetWeapon.Owner!=PC.Pawn || TargetWeapon.bDeleteMe)
            TargetWeapon=KFWeapon(PC.Pawn.Weapon);

        // Snapshot all replaceable weapons first so we convert the entire loadout atomically
        // in one tick without mutating the Inventory chain mid-iteration.
        ReplaceCount=0;
        for (I=PC.Pawn.Inventory; I!=None; I=I.Inventory)
        {
            Old=KFWeapon(I);
            if (Old==None || Old.bDeleteMe) continue;
            if (AttachRig(Old)) continue;
            if (Replacement(Old)!=None && ReplaceCount<16)
            {
                ToReplace[ReplaceCount]=Old;
                ReplaceCount++;
            }
        }

        bReplacedAny=False;
        for (K=0; K<ReplaceCount; K++)
        {
            Old=ToReplace[K];
            if (Old==None || Old.bDeleteMe || Old.Owner!=PC.Pawn) continue;
            NewType=Replacement(Old);
            if (NewType==None) continue;
            Total=Old.AmmoAmount(0); Loaded=Old.MagAmmoRemaining; SaleValue=Old.SellValue;
            bWasTarget=(Old==TargetWeapon);
            NewGun=Spawn(NewType,PC.Pawn);
            if (NewGun==None) continue;
            Old.StopFire(0); Old.StopFire(1); Old.SetTimer(0.0,False);
            PC.Pawn.DeleteInventory(Old); Old.Destroy();
            NewGun.SellValue=SaleValue;
            GiveWeaponSilently(PC.Pawn,NewGun,True,Total,Loaded);
            AttachRig(NewGun);
            if (bWasTarget) TargetWeapon=NewGun;
            bReplacedAny=True;
        }

        if (bNewPawn || bReplacedAny || PC.Pawn.Weapon==None || (Rig.Gun!=None && PC.Pawn.Weapon!=Rig.Gun && !Rig.bHolstered && PC.Pawn.PendingWeapon==None))
        {
            if (bNewPawn || TargetWeapon==None || TargetWeapon.Owner!=PC.Pawn || TargetWeapon.bDeleteMe)
                TargetWeapon=PickStarterWeapon(PC.Pawn,TargetWeapon);

            // Clear any stray WS_PutDown timers from Weapon.GiveTo/ClientWeaponSet so a
            // holstered weapon can never fire PutDown.Timer() 0.33s later and hijack Pawn.Weapon.
            for (I=PC.Pawn.Inventory; I!=None; I=I.Inventory)
            {
                InvW=KFWeapon(I);
                if (InvW==None || InvW.bDeleteMe) continue;
                SanitizeWeaponAudio(InvW);
                if (InvW!=TargetWeapon)
                {
                    InvW.SetTimer(0.0,False);
                    InvW.ClientState=WS_Hidden;
                }
            }

            if (TargetWeapon!=None && TargetWeapon.Owner==PC.Pawn && !TargetWeapon.bDeleteMe)
            {
                if (PC.Pawn.Weapon!=TargetWeapon)
                {
                    SavedSelect=TargetWeapon.SelectSound;
                    if (bNewPawn || bReplacedAny) TargetWeapon.SelectSound=None;
                    TargetWeapon.SetTimer(0.0,False);
                    TargetWeapon.ClientState=WS_Hidden;
                    PC.Pawn.PendingWeapon=TargetWeapon;
                    PC.Pawn.ChangedWeapon();
                    TargetWeapon.SelectSound=SavedSelect;
                    if (PC.Pawn.Weapon==TargetWeapon && (bNewPawn || bReplacedAny))
                    {
                        TargetWeapon.SetTimer(0.0,False);
                        TargetWeapon.ClientState=WS_ReadyToFire;
                    }
                }
                else
                {
                    PC.Pawn.PendingWeapon=None;
                    if (TargetWeapon.ClientState==WS_PutDown || TargetWeapon.ClientState==WS_Hidden)
                    {
                        TargetWeapon.SetTimer(0.0,False);
                        TargetWeapon.ClientState=WS_ReadyToFire;
                    }
                }
                Rig.EnsureInventoryVisuals();
                Rig.SyncActiveWeapon(TargetWeapon, bNewPawn || bReplacedAny);
            }
        }

        if (bNewPawn && Rig.InventoryCount>0) InitializedPawn=PC.Pawn;
    }

    // Unattended automated live-engine map catalog & Workshop sync audit (never runs for normal players)
    if (bUnattended && bChurchHub && !bUnattendedMapAudited && Rig != None && Rig.PC != None)
    {
        bUnattendedMapAudited = True;
        AuditMenu = Spawn(class'KFVRMainMenu', self);
        if (AuditMenu != None)
        {
            AuditMenu.LoadMapList(True);
            AuditCustomNames = "";
            for (AuditIdx = 0; AuditIdx < AuditMenu.InstalledMaps.Length; AuditIdx++)
            {
                if (AuditMenu.InstalledMapKinds[AuditIdx] == 2)
                {
                    AuditMenu.LoadThumbForMasterIndex(AuditIdx);
                    if (AuditCustomNames != "") AuditCustomNames = AuditCustomNames $ ",";
                    AuditCustomNames = AuditCustomNames $ AuditMenu.InstalledMaps[AuditIdx];
                }
            }
            AuditMenu.EnsureSingleMapThumb(0);
            Rig.PC.SyncSteamWorkshop();
            Log("KFVR_LIVE_MAP_AUDIT total=" $ AuditMenu.InstalledMaps.Length
                $ " custom=" $ AuditMenu.CustomMapCount()
                $ " thumb0=" $ (AuditMenu.DynMapThumbnails.Length > 0 && AuditMenu.DynMapThumbnails[0] != None)
                $ " customNames=" $ AuditCustomNames);
            AuditMenu.Destroy();
        }
    }

    // End-of-Match hold & authoritative 30-second Next Map Vote (triggers on Death OR Boss Victory!)
    if (!bChurchHub && !bSandbox && Level.Game != None)
    {
        KFGRI = KFGameReplicationInfo(Level.Game.GameReplicationInfo);
        bMatchEndedNow = Level.Game.bGameEnded || (KFGRI != None && KFGRI.EndGameType != 0);
        if (bMatchEndedNow)
        {
            if (KFGRI != None && KFGRI.EndGameType == 2) MatchEndResult = 2;
            else MatchEndResult = 1;

            // Keep DeathMatch.state MatchOver from auto-restarting at 10s while players choose
            // Return to Lobby or complete the 30-second Next Map Vote!
            if (!bMatchVoteTraveling && DeathMatch(Level.Game) != None)
                DeathMatch(Level.Game).EndTime = Level.TimeSeconds + 120.0;

            VotedMaps.Length = 0;
            foreach DynamicActors(class'KFVRBodyReplica', Rep)
            {
                if (Rep.NetVotedMapName != "")
                    VotedMaps[VotedMaps.Length] = Rep.NetVotedMapName;
            }
            if (!bMatchVoteStarted && VotedMaps.Length > 0)
            {
                bMatchVoteStarted = True;
                MatchVoteCountdown = 30.0;
            }
            if (bMatchVoteStarted && !bMatchVoteTraveling)
            {
                MatchVoteCountdown = FMax(0.0, MatchVoteCountdown - 0.25);
                if (MatchVoteCountdown <= 0.0)
                {
                    WinMap = PickWinningVotedMap(VotedMaps);
                    if (WinMap == "") WinMap = class'KFVRMainMenu'.static.MapAt(0);
                    TravelToVotedMap(WinMap);
                }
            }
            foreach DynamicActors(class'KFVRBodyReplica', Rep)
            {
                if (Rep.NetMatchEndType != MatchEndResult
                    || Rep.bNetMapVoteStarted != bMatchVoteStarted
                    || Rep.NetMapVoteCountdownTenths != int(MatchVoteCountdown * 10.0 + 0.5))
                {
                    Rep.NetMatchEndType = MatchEndResult;
                    Rep.bNetMapVoteStarted = bMatchVoteStarted;
                    Rep.NetMapVoteCountdownTenths = int(MatchVoteCountdown * 10.0 + 0.5);
                    Rep.NetUpdateTime = Level.TimeSeconds - 1.0;
                }
            }
        }
    }

    // Co-op Listen / Dedicated Server Church Hub: when ALL connected players are Ready, run a 3s countdown then ServerTravel!
    if (bChurchHub && (Level.NetMode == NM_ListenServer || Level.NetMode == NM_DedicatedServer) && !bHubLaunching)
    {
        if (HumanCount > 0 && ReadyCount == HumanCount)
        {
            if (HubCountdown <= 0.0) HubCountdown = 3.0;
            else HubCountdown = FMax(0.0, HubCountdown - 0.25);
            foreach DynamicActors(class'KFVRBodyReplica', Rep)
            {
                Rep.NetLobbyCountdownTenths = int(HubCountdown * 10.0 + 0.5);
                Rep.NetUpdateTime = Level.TimeSeconds - 1.0;
            }
            if (HubCountdown <= 0.0)
                ForceStartCoopMatch(HubMapIndex, HubDiffIndex, HubLengthIndex, HubMapName);
        }
        else if (HubCountdown > 0.0)
        {
            HubCountdown = 0.0;
            foreach DynamicActors(class'KFVRBodyReplica', Rep)
            {
                Rep.NetLobbyCountdownTenths = 0;
                Rep.NetUpdateTime = Level.TimeSeconds - 1.0;
            }
        }
    }
}

function Mutate(string Text, PlayerController Sender)
{
    local string Cmd, Arg;
    local KFVRBodyReplica Rep;
    Cmd = Caps(Text);
    if (Level.NetMode==NM_Standalone && Cmd=="KFVRTEST" && Sender!=None)
    { Sender.bGodMode=True; Sender.ClientMessage("KFVR sandbox: god mode on"); }
    else if (Sender != None && (Cmd == "READY" || Cmd == "UNREADY" || Cmd == "KFVRREADY"))
    {
        Rep = EnsureReplica(Sender);
        if (Rep != None && bChurchHub)
        {
            if (Cmd == "UNREADY") Rep.ServerSetLobbyReady(False);
            else if (Cmd == "READY") Rep.ServerSetLobbyReady(!Rep.bNetLobbyReady);
            else Rep.ServerSetLobbyReady(True);
            if (Rep.bNetLobbyReady) Sender.ClientMessage("[KFVR Crossplay] You are READY! Waiting for squad / Host launch.");
            else Sender.ClientMessage("[KFVR Crossplay] Marked NOT READY.");
        }
    }
    else if (Sender != None && Left(Cmd, 5) == "VOTE ")
    {
        Arg = Mid(Text, 5);
        Rep = EnsureReplica(Sender);
        if (Rep != None && !bChurchHub && Arg != "")
        {
            Rep.ServerCastMapVote(Arg);
            Sender.ClientMessage("[KFVR Crossplay] Voted for next map: " $ Arg);
        }
    }
    Super.Mutate(Text,Sender);
}

defaultproperties
{
    FriendlyName="Killing Floor VR"
    Description="Native 6DoF VR gameplay & multiplayer visible body IK mutator."
    GroupName="KFVR"
    bAddToServerPackages=True
}
