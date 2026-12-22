// Persistent KFVR mutator supporting standalone, listen servers, and dedicated servers.
// Spawns replicated KFVRBodyReplica per player so both VR and flat clients see VR IK
// (head turning, waving, aiming). Tracks ALL KFWeapon classes.
class KFVRDevMutator extends Mutator;
var KFVRWeaponRig Rig;
var bool bSandbox, bSafeRoomMenu, bDesktopCompanion, bUnattended;
var Pawn SandboxPawn, InitializedPawn;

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

function PostBeginPlay()
{
    local string Url;
    Super.PostBeginPlay();
    Url = Level.GetLocalURL();
    bDesktopCompanion = UrlFlagEnabled(Url, "KFVRDesktop");
    bUnattended = UrlFlagEnabled(Url, "KFVRUnattended");
    bSafeRoomMenu = !bDesktopCompanion && (Level.NetMode == NM_Standalone) && UrlFlagEnabled(Url, "KFVRMenu");
    bSandbox = (Level.NetMode == NM_Standalone) && (UrlFlagEnabled(Url, "KFVRSandbox") || bUnattended);
    if (Level.NetMode != NM_DedicatedServer && !bDesktopCompanion)
        SanitizeStereoLevelActors();
    SetTimer(0.25, True);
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
    if (W.Class==class'Frag') return 6;
    if (W.InventoryGroup==1) return 3; // melee -> left shoulder
    if (W.InventoryGroup==2) return 1; // sidearms -> left hip
    if (W.InventoryGroup==3 || W.InventoryGroup==4) return 2; // primary/heavy -> right shoulder
    if (W.InventoryGroup==5) return 5; // tools -> right chest
    return 2;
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
    if (Rep!=None) Rep.BoundPawn=PC.Pawn;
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
    local string Url;

    if (bSandbox || bSafeRoomMenu)
    {
        if (KFGameType(Level.Game)!=None) KFGameType(Level.Game).NextMonsterTime=Level.TimeSeconds+30.0;
        foreach DynamicActors(class'KFMonster',Enemy) Enemy.Destroy();
    }
    Url=Level.GetLocalURL();

    foreach DynamicActors(class'PlayerController',PC)
    {
        // Maintain one replicated VR IK channel for every human PlayerController on the server.
        Rep=EnsureReplica(PC);

        // Local player setup (Standalone or ListenServer host)
        if (Viewport(PC.Player)==None) continue;
        // Desktop companion mode: keep flat-screen play completely stock while still
        // hosting/viewing replicated KFVRBodyReplica arms & heads for VR teammates.
        if (bDesktopCompanion) continue;

        if (bSandbox || bSafeRoomMenu)
        {
            PC.bGodMode=True;
            if (KFPlayerController(PC)!=None && KFPlayerController(PC).SteamStatsAndAchievements!=None)
                KFPlayerController(PC).SteamStatsAndAchievements.bUsedCheats=True;
        }
        // Auto-ready the local VR player so Standalone and Listen matches never hang behind
        // KF1's flat 2D desktop LobbyMenu (without enabling godmode/cheats in real matches).
        if ((Level.NetMode==NM_Standalone || Level.NetMode==NM_ListenServer)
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
                Rig.bNativeHandTest=UrlFlagEnabled(Url,"KFVRNativeHands");
                Rig.bPhysicalReloadDefault=(Level.NetMode==NM_Standalone) && UrlFlagEnabled(Url,"KFVRPhysicalReloads");
            }
        }
        if (Rig==None) continue;
        Rig.PC=PC;
        Rig.BodyReplica=Rep;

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
}

function Mutate(string Text, PlayerController Sender)
{
    if (Level.NetMode==NM_Standalone && Caps(Text)=="KFVRTEST" && Sender!=None)
    { Sender.bGodMode=True; Sender.ClientMessage("KFVR sandbox: god mode on"); }
    Super.Mutate(Text,Sender);
}

defaultproperties
{
    FriendlyName="Killing Floor VR"
    Description="Native 6DoF VR gameplay & multiplayer visible body IK mutator."
    GroupName="KFVR"
    bAddToServerPackages=True
}
