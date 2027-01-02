// Lean crossplay server mutator in KFVRNetCrossplay.u (~80 KB, ZERO dependency on KFVRGameplay.u!).
// Sets bAddToServerPackages=True so vanilla flatscreen Steam clients auto-download ONLY ~80 KB
// on connect (seconds even over stock KF1 ChannelDownload!) and immediately see full VR IK.
// On VR hosts (Standalone/Listen), dynamically loads KFVRGameplay.KFVRDevHostBridge locally.
class KFVRCrossplayMutator extends Mutator;

var KFVRNetHostBridgeBase HostBridge;
var bool bTriedHostBridge;
var bool bSandbox, bSafeRoomMenu, bChurchHub, bHostLobbyStart, bDesktopCompanion, bUnattended, bChurchSetupDone, bHubLaunching;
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
    if (SlotIdx == 0) return vect(-2620.0, 305.0, -3784.0);
    if (SlotIdx == 1) return vect(-2675.0, 262.0, -3784.0);
    if (SlotIdx == 2) return vect(-2675.0, 348.0, -3784.0);
    if (SlotIdx == 3) return vect(-2740.0, 262.0, -3784.0);
    if (SlotIdx == 4) return vect(-2740.0, 348.0, -3784.0);
    return vect(-2800.0, 305.0, -3784.0);
}

static function bool UrlFlagEnabled(string Url, string Key)
{
    return class'KFVRBodyIKMath'.static.UrlFlagEnabled(Url, Key);
}

static function int UrlIntValue(string Url, string Key, int DefaultVal)
{
    return class'KFVRBodyIKMath'.static.UrlIntValue(Url, Key, DefaultVal);
}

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
    if (GameDiff <= 1.5) return 0;
    if (GameDiff <= 3.0) return 1;
    if (GameDiff <= 4.5) return 2;
    if (GameDiff <= 6.0) return 3;
    return 4;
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
    DesiredVet = class'KFVRBodyIKMath'.static.PerkClassAt(RequestedPerkIndex);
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
        ActiveVet = class'KFVRBodyIKMath'.static.PerkClassAt(RequestedPerkIndex);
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
    if (HostBridge != None && HostBridge.ActiveRig != None)
    {
        bNativeH = HostBridge.ActiveRig.bNativeHandTest;
        bPhysR = HostBridge.ActiveRig.bPhysicalReloadDefault;
        LocalPC = HostBridge.ActiveRig.PC;
        if (LocalPC != None)
        {
            KFPRI = KFPlayerReplicationInfo(LocalPC.PlayerReplicationInfo);
            if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
                CurPerkIdx = class'KFVRBodyIKMath'.static.PerkIndexOf(KFPRI.ClientVeteranSkill) + 1;
        }
        HostBridge.ActiveRig.PrepareForLevelTravel();
    }
    Url = class'KFVRBodyIKMath'.static.BuildCrossplayDeployUrl(WinMap, CurDiffIdx, LaunchMode, bNativeH, bPhysR, CurLenIdx, CurPerkIdx);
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
    HubMapIndex = 0; HubMapName = class'KFVRBodyIKMath'.static.DefaultMapAt(0); HubDiffIndex = 1; HubLengthIndex = 1; HubCountdown = 0.0; bHubLaunching = False;
    if (Level.NetMode != NM_DedicatedServer && !bDesktopCompanion)
        SanitizeStereoLevelActors();
    if (bChurchHub)
    {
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
                A.SoundVolume = Min(A.SoundVolume, 22);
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

    foreach AllActors(class'PlayerStart', PS)
    {
        if (PS.Event == 'ChopperTakeOffTC' || PS.Event == 'Chopper1FlyIn')
            PS.Event = '';
    }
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
        STC.Destroy();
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
    MapName = class'KFVRBodyIKMath'.static.StripMapExtension(MapName);
    if (MapName != "" && !class'KFVRBodyIKMath'.static.IsExcludedSystemMap(MapName))
        HubMapName = MapName;
    else
        HubMapName = class'KFVRBodyIKMath'.static.DefaultMapAt(HubMapIndex);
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
    MapName = class'KFVRBodyIKMath'.static.StripMapExtension(MapName);
    if (MapName != "" && !class'KFVRBodyIKMath'.static.IsExcludedSystemMap(MapName))
        HubMapName = MapName;
    else if (HubMapName == "")
        HubMapName = class'KFVRBodyIKMath'.static.DefaultMapAt(HubMapIndex);
    HubDiffIndex = Clamp(DiffIdx, 0, 4);
    HubLengthIndex = Clamp(LengthIdx, 0, 2);
    if (HostBridge != None && HostBridge.ActiveRig != None)
    {
        bNativeH = HostBridge.ActiveRig.bNativeHandTest;
        bPhysR = HostBridge.ActiveRig.bPhysicalReloadDefault;
    }
    Url = class'KFVRBodyIKMath'.static.BuildCrossplayDeployUrl(HubMapName, HubDiffIndex, 1, bNativeH, bPhysR, HubLengthIndex);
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
    FaceAltar = rot(0, 0, 0);
    if (PC.Pawn.SetLocation(Dest))
    {
        PC.Pawn.Velocity = vect(0, 0, 0);
        PC.Pawn.SetRotation(FaceAltar);
        PC.SetRotation(FaceAltar);
        PC.ClientSetRotation(FaceAltar);
        HubPositionedPawns[HubPositionedPawns.Length] = PC.Pawn;
    }
}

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

function KFVRBodyReplica EnsureReplica(PlayerController PC)
{
    local KFVRBodyReplica Rep;
    foreach DynamicActors(class'KFVRBodyReplica', Rep)
    {
        if (Rep.Owner == PC) return Rep;
    }
    Rep = Spawn(class'KFVRBodyReplica', PC);
    if (Rep != None)
    {
        Rep.BoundPawn = PC.Pawn;
        Rep.ServerMutator = self;
        Rep.bNetChurchHub = bChurchHub;
        Rep.bNetLobbyHostActive = (bChurchHub && (Level.NetMode == NM_ListenServer || Level.NetMode == NM_DedicatedServer));
        Rep.NetLobbyMapIndex = HubMapIndex;
        Rep.NetLobbyMapName = HubMapName;
        Rep.NetLobbyDiffIndex = HubDiffIndex;
        Rep.NetLobbyLengthIndex = HubLengthIndex;
    }
    return Rep;
}

function EnsureLocalHostBridge()
{
    local class<KFVRNetHostBridgeBase> BridgeCls;
    if (HostBridge != None && !HostBridge.bDeleteMe) return;
    if (bTriedHostBridge || Level.NetMode == NM_DedicatedServer || bDesktopCompanion) return;
    bTriedHostBridge = True;
    BridgeCls = class<KFVRNetHostBridgeBase>(DynamicLoadObject("KFVRGameplay.KFVRDevHostBridge", class'Class', True));
    if (BridgeCls != None)
    {
        HostBridge = Spawn(BridgeCls, self);
        if (HostBridge != None)
            HostBridge.HostMutator = self;
    }
}

function Timer()
{
    local PlayerController PC;
    local KFVRBodyReplica Rep;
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
        foreach DynamicActors(class'RedWhisp', Wisp)
        {
            if (Wisp.Tag != 'KFVRPdaWisp')
                Wisp.Destroy();
        }
    }
    Url = Level.GetLocalURL();

    PlayerSlot = 0;
    HumanCount = 0;
    ReadyCount = 0;
    foreach DynamicActors(class'PlayerController', PC)
    {
        Rep = EnsureReplica(PC);
        if (Rep != None)
        {
            Rep.ServerMutator = self;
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
            if (KFPlayerController(PC) != None && KFPlayerController(PC).bShowTraderPath)
                KFPlayerController(PC).SetShowPathToTrader(False);
            PC.bGodMode = True;
            if (PC.PlayerReplicationInfo != None && PC.PlayerReplicationInfo.Score < 99999.0)
                PC.PlayerReplicationInfo.Score = 99999.0;
            if (PC.Pawn == None && Level.Game != None && Level.Game.bWaitingToStartMatch)
                PC.ServerRestartPlayer();
            if (PC.Pawn != None && PC.Pawn.Health > 0)
            {
                PositionHubPawn(PC, PlayerSlot);
                if (PC.PlayerReplicationInfo != None && !PC.PlayerReplicationInfo.bReadyToPlay)
                    PC.PlayerReplicationInfo.bReadyToPlay = True;
            }
            PlayerSlot++;
        }

        if (Viewport(PC.Player) == None) continue;
        if (bDesktopCompanion) continue;

        if (bSandbox || bSafeRoomMenu || bChurchHub)
        {
            PC.bGodMode = True;
            if (KFPlayerController(PC) != None && KFPlayerController(PC).SteamStatsAndAchievements != None)
                KFPlayerController(PC).SteamStatsAndAchievements.bUsedCheats = True;
        }
        if (!bRequestedPerkApplied && RequestedPerkIndex >= 0 && RequestedPerkIndex < 7)
            ApplyRequestedPerkTo(PC);
        SyncSteamPerkLevel(PC);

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
        if (!bWaitSteamInit && (Level.NetMode == NM_Standalone || Level.NetMode == NM_ListenServer)
            && PC.Pawn == None && Level.Game != None && Level.Game.bWaitingToStartMatch
            && PC.PlayerReplicationInfo != None && !PC.PlayerReplicationInfo.bReadyToPlay)
        {
            PC.ServerRestartPlayer();
        }
        if (PC.Pawn == None || PC.Pawn.Health <= 0) continue;

        EnsureLocalHostBridge();
        if (HostBridge != None)
            HostBridge.TickLocalHostPlayer(PC, Rep, Url);
    }

    if (bUnattended && bChurchHub && HostBridge != None)
        HostBridge.RunUnattendedAuditIfNeeded();

    if (!bChurchHub && !bSandbox && Level.Game != None)
    {
        KFGRI = KFGameReplicationInfo(Level.Game.GameReplicationInfo);
        bMatchEndedNow = Level.Game.bGameEnded || (KFGRI != None && KFGRI.EndGameType != 0);
        if (bMatchEndedNow)
        {
            if (KFGRI != None && KFGRI.EndGameType == 2) MatchEndResult = 2;
            else MatchEndResult = 1;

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
                    if (WinMap == "") WinMap = class'KFVRBodyIKMath'.static.DefaultMapAt(0);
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
    if (Level.NetMode == NM_Standalone && Cmd == "KFVRTEST" && Sender != None)
    { Sender.bGodMode = True; Sender.ClientMessage("KFVR sandbox: god mode on"); }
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
    Super.Mutate(Text, Sender);
}

defaultproperties
{
    FriendlyName="Killing Floor VR Crossplay"
    Description="Zero-install VR + Flatscreen Crossplay mutator (~80 KB auto-download with full 3P VR IK)."
    GroupName="KFVR"
    bAddToServerPackages=True
}
