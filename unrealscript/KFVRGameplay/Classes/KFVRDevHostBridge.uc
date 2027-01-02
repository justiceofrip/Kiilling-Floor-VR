// Local-only VR host bridge (lives in KFVRGameplay.u, RemoteRole=ROLE_None).
// Loaded dynamically by KFVRCrossplayMutator ONLY on VR hosts (Standalone/Listen) so
// KFVRNetCrossplay.u has ZERO static dependency on KFVRGameplay.u!
class KFVRDevHostBridge extends KFVRNetHostBridgeBase;

var KFVRWeaponRig Rig;
var Pawn SandboxPawn, InitializedPawn;
var bool bUnattendedMapAudited;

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
    if (W == None || W.IsA('Dummy_JoggingWeapon')) return True;
    return W.Class == class'Frag'
        || W.Class == class'Knife' || KFVRTrackedKnife(W) != None
        || W.Class == class'Syringe' || KFVRTrackedSyringe(W) != None
        || W.Class == class'Welder' || KFVRTrackedWelder(W) != None;
}

function bool PawnHasStoryInventoryItem(Pawn P)
{
    local Inventory I;
    if (P == None) return False;
    for (I = P.Inventory; I != None; I = I.Inventory)
        if (I.IsA('KF_StoryInventoryItem')) return True;
    return False;
}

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
        if (W == None || W.bDeleteMe || W.IsA('Dummy_JoggingWeapon')) continue;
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

function class<KFWeapon> Replacement(KFWeapon W)
{
    if (Level.NetMode != NM_Standalone || (HostMutator != None && HostMutator.bDesktopCompanion)) return None;
    if (W.Class == class'Welder') return class'KFVRTrackedWelder';
    if (W.Class == class'Syringe') return class'KFVRTrackedSyringe';
    if (W.Class == class'Dualies') return class'KFVRTrackedDualies';
    if (W.Class == class'Knife') return class'KFVRTrackedKnife';
    if (W.Class == class'Single') return class'KFVRTrackedSingle';
    if (W.Class == class'Deagle') return class'KFVRTrackedDeagle';
    if (W.Class == class'MK23Pistol') return class'KFVRTrackedMK23';
    if (W.Class == class'SCARMK17AssaultRifle') return class'KFVRTrackedSCAR';
    if (W.Class == class'Bullpup') return class'KFVRTrackedBullpup';
    return None;
}

function int DefaultSlotFor(KFWeapon W)
{
    return class'KFVRWeaponRig'.static.DefaultSlotFor(W);
}

function bool AttachRig(KFWeapon W)
{
    if (W == None || W.IsA('Dummy_JoggingWeapon')) return True;
    SanitizeWeaponAudio(W);
    if (W.Class == class'Frag') { Rig.RegisterWeapon(W, 6); return True; }
    if (KFVRTrackedWelder(W) != None)
    { KFVRTrackedWelder(W).VRRig = Rig; KFVRTrackedWelder(W).VRTotalAmmo = W.AmmoAmount(0); Rig.RegisterWeapon(W, 5); return True; }
    if (KFVRTrackedSyringe(W) != None)
    { KFVRTrackedSyringe(W).VRRig = Rig; KFVRTrackedSyringe(W).VRTotalAmmo = W.AmmoAmount(0); Rig.RegisterWeapon(W, 4); return True; }
    if (KFVRTrackedDualies(W) != None)
    { KFVRTrackedDualies(W).VRRig = Rig; KFVRTrackedDualies(W).EnsureFeed(); Rig.RegisterWeapon(W, 0); return True; }
    if (KFVRTrackedKnife(W) != None)
    { KFVRTrackedKnife(W).VRRig = Rig; Rig.RegisterWeapon(W, 3); return True; }
    if (KFVRTrackedSingle(W) != None)
    { KFVRTrackedSingle(W).VRRig = Rig; Rig.RegisterWeapon(W, 0); return True; }
    if (KFVRTrackedMK23(W) != None)
    { KFVRTrackedMK23(W).VRRig = Rig; Rig.RegisterWeapon(W, 1); return True; }
    if (KFVRTrackedDeagle(W) != None)
    { KFVRTrackedDeagle(W).VRRig = Rig; Rig.RegisterWeapon(W, 1); return True; }
    if (KFVRTrackedSCAR(W) != None)
    { KFVRTrackedSCAR(W).VRRig = Rig; Rig.RegisterWeapon(W, 2); return True; }
    if (KFVRTrackedBullpup(W) != None)
    { KFVRTrackedBullpup(W).VRRig = Rig; Rig.RegisterWeapon(W, 2); return True; }
    if (Replacement(W) == None)
    { Rig.RegisterWeapon(W, DefaultSlotFor(W)); return True; }
    return False;
}

function TickLocalHostPlayer(PlayerController PC, KFVRBodyReplica Rep, string Url)
{
    local Inventory I;
    local KFWeapon Old, NewGun, TargetWeapon, InvW;
    local KFWeapon ToReplace[16];
    local class<KFWeapon> NewType;
    local int ReplaceCount, K, Total, Loaded;
    local float SaleValue;
    local bool bNewPawn, bReplacedAny, bWasTarget;
    local Sound SavedSelect;

    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0 || HostMutator == None) return;

    if (Rig == None || Rig.bDeleteMe || Rig.Owner != PC)
    {
        if (Rig != None && !Rig.bDeleteMe) Rig.Destroy();
        Rig = Spawn(class'KFVRWeaponRig', PC);
        if (Rig != None)
        {
            Rig.bSafeRoomAutoMenu = HostMutator.bSafeRoomMenu;
            Rig.bChurchHubMode = HostMutator.bChurchHub;
            Rig.bHostLobbyStart = HostMutator.bHostLobbyStart;
            Rig.bSandboxMode = HostMutator.bSandbox;
            Rig.bNativeHandTest = class'KFVRBodyIKMath'.static.UrlFlagEnabled(Url, "KFVRNativeHands");
            Rig.bPhysicalReloadDefault = class'KFVRBodyIKMath'.static.UrlFlagEnabled(Url, "KFVRPhysicalReloads");
        }
    }
    ActiveRig = Rig;
    if (Rig == None) return;

    Rig.PC = PC;
    Rig.BodyReplica = Rep;
    Rig.bChurchHubMode = HostMutator.bChurchHub;
    Rig.bSandboxMode = HostMutator.bSandbox;
    if (!Rig.bVisualPolishApplied) Rig.ApplyVisualPolishSetting();

    bNewPawn = (InitializedPawn != PC.Pawn);

    if (HostMutator.bSandbox && SandboxPawn != PC.Pawn)
    {
        SandboxPawn = PC.Pawn;
        NewGun = Spawn(class'Deagle', PC.Pawn); if (NewGun != None) GiveWeaponSilently(PC.Pawn, NewGun);
        NewGun = Spawn(class'Bullpup', PC.Pawn); if (NewGun != None) GiveWeaponSilently(PC.Pawn, NewGun);
        NewGun = Spawn(class'Katana', PC.Pawn); if (NewGun != None) GiveWeaponSilently(PC.Pawn, NewGun);
        if (!HostMutator.bUnattended && !HostMutator.bSafeRoomMenu)
            Rig.TeleportToFiringRange();
    }

    TargetWeapon = KFWeapon(PC.Pawn.PendingWeapon);
    if (TargetWeapon == None || TargetWeapon.Owner != PC.Pawn || TargetWeapon.bDeleteMe)
        TargetWeapon = KFWeapon(PC.Pawn.Weapon);

    ReplaceCount = 0;
    for (I = PC.Pawn.Inventory; I != None; I = I.Inventory)
    {
        Old = KFWeapon(I);
        if (Old == None || Old.bDeleteMe) continue;
        if (AttachRig(Old)) continue;
        if (Replacement(Old) != None && ReplaceCount < 16)
        {
            ToReplace[ReplaceCount] = Old;
            ReplaceCount++;
        }
    }

    bReplacedAny = False;
    for (K = 0; K < ReplaceCount; K++)
    {
        Old = ToReplace[K];
        if (Old == None || Old.bDeleteMe || Old.Owner != PC.Pawn) continue;
        NewType = Replacement(Old);
        if (NewType == None) continue;
        Total = Old.AmmoAmount(0); Loaded = Old.MagAmmoRemaining; SaleValue = Old.SellValue;
        bWasTarget = (Old == TargetWeapon);
        NewGun = Spawn(NewType, PC.Pawn);
        if (NewGun == None) continue;
        Old.StopFire(0); Old.StopFire(1); Old.SetTimer(0.0, False);
        PC.Pawn.DeleteInventory(Old); Old.Destroy();
        NewGun.SellValue = SaleValue;
        GiveWeaponSilently(PC.Pawn, NewGun, True, Total, Loaded);
        AttachRig(NewGun);
        if (bWasTarget) TargetWeapon = NewGun;
        bReplacedAny = True;
    }

    // Objective / Story maps may force Dummy_JoggingWeapon while carrying a 2-handed Story item;
    // never fight KFHumanPawn_Story.AllowHoldWeapon() when a Story item is actively equipped!
    if (PC.Pawn.Weapon != None && PC.Pawn.Weapon.IsA('Dummy_JoggingWeapon') && PawnHasStoryInventoryItem(PC.Pawn))
    {
        Rig.EnsureInventoryVisuals();
        if (bNewPawn) InitializedPawn = PC.Pawn;
        return;
    }

    if (bNewPawn || bReplacedAny || PC.Pawn.Weapon == None || (Rig.Gun != None && PC.Pawn.Weapon != Rig.Gun && !Rig.bHolstered && PC.Pawn.PendingWeapon == None))
    {
        if (bNewPawn || TargetWeapon == None || TargetWeapon.Owner != PC.Pawn || TargetWeapon.bDeleteMe)
            TargetWeapon = PickStarterWeapon(PC.Pawn, TargetWeapon);

        for (I = PC.Pawn.Inventory; I != None; I = I.Inventory)
        {
            InvW = KFWeapon(I);
            if (InvW == None || InvW.bDeleteMe) continue;
            SanitizeWeaponAudio(InvW);
            if (InvW != TargetWeapon)
            {
                InvW.SetTimer(0.0, False);
                InvW.ClientState = WS_Hidden;
            }
        }

        if (TargetWeapon != None && TargetWeapon.Owner == PC.Pawn && !TargetWeapon.bDeleteMe)
        {
            if (PC.Pawn.Weapon != TargetWeapon)
            {
                SavedSelect = TargetWeapon.SelectSound;
                if (bNewPawn || bReplacedAny) TargetWeapon.SelectSound = None;
                TargetWeapon.SetTimer(0.0, False);
                TargetWeapon.ClientState = WS_Hidden;
                PC.Pawn.PendingWeapon = TargetWeapon;
                PC.Pawn.ChangedWeapon();
                TargetWeapon.SelectSound = SavedSelect;
                if (PC.Pawn.Weapon == TargetWeapon && (bNewPawn || bReplacedAny))
                {
                    TargetWeapon.SetTimer(0.0, False);
                    TargetWeapon.ClientState = WS_ReadyToFire;
                }
            }
            else
            {
                PC.Pawn.PendingWeapon = None;
                if (TargetWeapon.ClientState == WS_PutDown || TargetWeapon.ClientState == WS_Hidden)
                {
                    TargetWeapon.SetTimer(0.0, False);
                    TargetWeapon.ClientState = WS_ReadyToFire;
                }
            }
            Rig.EnsureInventoryVisuals();
            Rig.SyncActiveWeapon(TargetWeapon, bNewPawn || bReplacedAny);
        }
    }

    if (bNewPawn && Rig.InventoryCount > 0) InitializedPawn = PC.Pawn;
}

function RunUnattendedAuditIfNeeded()
{
    local KFVRMainMenu AuditMenu;
    local string AuditCustomNames;
    local int AuditIdx;
    if (bUnattendedMapAudited || Rig == None || Rig.PC == None) return;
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
        if (Rig.VisualPolish != None)
            Log("KFVR_LIVE_VISUAL_POLISH " $ Rig.VisualPolish.GetAuditSummary());
        AuditMenu.Destroy();
    }
}
