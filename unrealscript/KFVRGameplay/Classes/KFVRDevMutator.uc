// Persistent KFVR mutator supporting standalone, listen servers, and dedicated servers.
// Spawns replicated KFVRBodyReplica per player so both VR and flat clients see VR IK
// (head turning, waving, aiming). Tracks ALL KFWeapon classes.
class KFVRDevMutator extends Mutator;
var KFVRWeaponRig Rig;
var bool bSandbox, bSafeRoomMenu;
var Pawn SandboxPawn;

function PostBeginPlay()
{
    local string Url;
    Super.PostBeginPlay();
    Url=Caps(Level.GetLocalURL());
    bSafeRoomMenu=(Level.NetMode==NM_Standalone) && InStr(Url,"KFVRMENU=1")>=0;
    bSandbox=(Level.NetMode==NM_Standalone) && (InStr(Url,"KFVRSANDBOX=1")>=0 || InStr(Url,"KFVRUNATTENDED=1")>=0);
    SetTimer(0.25,True);
}

// Upgrade audited weapons to specialized adapters in standalone mode.
// On multiplayer servers, keep vanilla weapon classes intact so flat clients
// retain 100% stock behavior while VR players get generic 6DoF + visible IK.
function class<KFWeapon> Replacement(KFWeapon W)
{
    if (Level.NetMode!=NM_Standalone) return None;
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
    local KFWeapon Old,NewGun;
    local Weapon Previous;
    local class<KFWeapon> NewType;
    local int Total,Loaded;
    local float SaleValue;
    local bool WasSelected;
    local KFMonster Enemy;
    local string Url;

    if (bSandbox || bSafeRoomMenu)
    {
        if (KFGameType(Level.Game)!=None) KFGameType(Level.Game).NextMonsterTime=Level.TimeSeconds+30.0;
        foreach DynamicActors(class'KFMonster',Enemy) Enemy.Destroy();
    }
    Url=Caps(Level.GetLocalURL());

    foreach DynamicActors(class'PlayerController',PC)
    {
        // Maintain one replicated VR IK channel for every human PlayerController on the server.
        Rep=EnsureReplica(PC);

        // Local player setup (Standalone or ListenServer host)
        if (Viewport(PC.Player)==None) continue;

        if (bSandbox || bSafeRoomMenu)
        {
            PC.bGodMode=True;
            if (KFPlayerController(PC)!=None && KFPlayerController(PC).SteamStatsAndAchievements!=None)
                KFPlayerController(PC).SteamStatsAndAchievements.bUsedCheats=True;
            if (PC.Pawn==None && Level.Game.bWaitingToStartMatch && PC.PlayerReplicationInfo!=None) PC.ServerRestartPlayer();
        }
        if (PC.Pawn==None || PC.Pawn.Health<=0) continue;
        if (Rig==None || Rig.Owner!=PC)
        {
            if (Rig!=None) Rig.Destroy();
            Rig=Spawn(class'KFVRWeaponRig',PC);
        }
        if (Rig==None) continue;
        Rig.PC=PC;
        Rig.BodyReplica=Rep;
        Rig.bSafeRoomAutoMenu=bSafeRoomMenu;
        Rig.bNativeHandTest=InStr(Url,"KFVRNATIVEHANDS=1")>=0;
        Rig.bPhysicalReloadDefault=(Level.NetMode==NM_Standalone) && InStr(Url,"KFVRPHYSICALRELOADS=1")>=0;

        for (I=PC.Pawn.Inventory; I!=None; I=I.Inventory)
        {
            Old=KFWeapon(I);
            if (Old==None) continue;
            if (AttachRig(Old)) continue;
            NewType=Replacement(Old);
            if (NewType==None) continue;
            Total=Old.AmmoAmount(0); Loaded=Old.MagAmmoRemaining; SaleValue=Old.SellValue;
            Previous=PC.Pawn.Weapon; WasSelected=Previous==Old;
            NewGun=Spawn(NewType,PC.Pawn);
            if (NewGun==None) return;
            Old.StopFire(0); Old.StopFire(1); PC.Pawn.DeleteInventory(Old); Old.Destroy();
            NewGun.SellValue=SaleValue; NewGun.GiveTo(PC.Pawn); NewGun.ClientForceAmmoUpdate(0,Total); NewGun.MagAmmoRemaining=Loaded;
            AttachRig(NewGun);
            if (WasSelected || PC.Pawn.Weapon==None || (Rig.InventoryCount==1 && KFVRTrackedSingle(NewGun)!=None))
            { PC.Pawn.PendingWeapon=NewGun; PC.Pawn.ChangedWeapon(); }
            else if (Previous!=None) { PC.Pawn.PendingWeapon=Previous; PC.Pawn.ChangedWeapon(); }
            return;
        }
        if (bSandbox && SandboxPawn!=PC.Pawn)
        {
            SandboxPawn=PC.Pawn; Previous=PC.Pawn.Weapon;
            NewGun=Spawn(class'Deagle',PC.Pawn); if (NewGun!=None) NewGun.GiveTo(PC.Pawn);
            NewGun=Spawn(class'Bullpup',PC.Pawn); if (NewGun!=None) NewGun.GiveTo(PC.Pawn);
            NewGun=Spawn(class'Katana',PC.Pawn); if (NewGun!=None) NewGun.GiveTo(PC.Pawn);
            if (Previous!=None) { PC.Pawn.PendingWeapon=Previous; PC.Pawn.ChangedWeapon(); }
        }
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
