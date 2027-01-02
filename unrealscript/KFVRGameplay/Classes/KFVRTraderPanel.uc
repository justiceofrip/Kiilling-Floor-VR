// Physical 3D VR Trader Gun Rack + Info Board.
// Spawns actual rotating 3D KF1 weapon pickup meshes + Ammo Crate + Kevlar Vest
// + First Aid Kit right in front of you: reach out and grab/squeeze to buy/sell,
// or point + trigger as a backup. Dynamically lists ALL buyable KFLevelRules weapons.
class KFVRTraderPanel extends KFVRStatusDisplay;

#exec TEXTURE IMPORT NAME=KFVRStarFilled FILE=Textures\KFVRStarFilled.tga GROUP=Icons MIPS=OFF ALPHA=1
#exec TEXTURE IMPORT NAME=KFVRStarOutline FILE=Textures\KFVRStarOutline.tga GROUP=Icons MIPS=OFF ALPHA=1
#exec TEXTURE IMPORT NAME=KFVRNoDlcBadge FILE=Textures\KFVRNoDlcBadge.tga GROUP=Icons MIPS=OFF MASKED=0 DXT=1
#exec TEXTURE IMPORT NAME=KFVRTVStatic0 FILE=Textures\KFVRTVStatic0.tga GROUP=Icons MIPS=OFF MASKED=0 DXT=1
#exec TEXTURE IMPORT NAME=KFVRTVStatic1 FILE=Textures\KFVRTVStatic1.tga GROUP=Icons MIPS=OFF MASKED=0 DXT=1
#exec TEXTURE IMPORT NAME=KFVRTVStatic2 FILE=Textures\KFVRTVStatic2.tga GROUP=Icons MIPS=OFF MASKED=0 DXT=1
#exec TEXTURE IMPORT NAME=KFVRTVStatic3 FILE=Textures\KFVRTVStatic3.tga GROUP=Icons MIPS=OFF MASKED=0 DXT=1

var ShopVolume Shop;
var KFLevelRules Rules;
var KFHumanPawn Customer;
var KFWeapon PreviousGun;
var int DualAmmoTransfers, GrenadeFills, TransferredTotal, TransferredLoaded;
var bool bOpen, bSelectArmed, bSelectPrevious, bCloseArmed, bClosePrevious, bWasHolstered, bCheatAnyShop;
var int HoverRow, LastHoverRow, OpenCount, CloseCount, ActionCount, BuyCount, SellCount, AmmoCount, ArmorCount, HealCount, RejectedCount;
var float CursorU, CursorV, DisplayedCash, DisplayedWeight, DisplayedMaxWeight;
struct RowState { var bool Enabled; };
var RowState StateRows[9];
var string Rows[9], HeaderLine, HighlightLine;
var array<class<KFWeapon> > Catalog;
var int ActiveTab, HoverTab, LastHoverTab, PageIndex;
var int LastAction;
var float CashBefore, CashAfter, LastPrice;
var int AmmoBefore, AmmoAfter;
var float LastSellValue;

// 3D showcase prop inside dedicated Horzine TV-Static Preview Window + laser pointer
var KFVRTraderProp RackProps[8];
var KFVRHoloFrame PreviewScreen;
var FinalBlend PreviewMat;
var Texture TVStaticFrames[4];
var Texture StarFilledTex, StarOutlineTex, NoDlcBadgeTex;
var StaticMesh AmmoBoxMesh, VestMesh, MedkitMesh;
var KFVRHoloFrame PointerBeam, PointerDot;
var ConstantColor BeamColor, DotColor;
var FinalBlend BeamMaterial;
var Sound ClickSound, CashSound, AmmoSound, VestSound, MedSound;
var vector RackAnchor;
var rotator RackRot;
var int TraderYaw, LastShowcaseIdx;
var float LastDisplayUpdateTime;
var int BottomSubButton; // 0 = PREV RACK, 1 = NEXT RACK, 2 = CLOSE
var int HoverSubAction; // 0 = primary row action (BUY / SELL 1), 1 = SELL BOTH on dual weapons, 2 = FAVOURITE STAR
var byte RowHasSellBoth[5];
var byte RowDualMeleeSub[5]; // 0 = none, 1 = BUY 2ND (enabled), 2 = SELL 2ND, 3 = BUY 2ND (disabled)
var byte RowHasWeapon[5];
var byte RowIsFav[5];
var byte RowLocked[5]; // 0 = unlocked, 1 = DLC not owned, 2 = achievement locked
var int RowBothPrice[5];
var int RowDualMeleePrice[5];
var int RowBuyWeight[5];
var Texture PerkIcons[7], TraderDoshIcon, TraderWeightIcon, TraderArmorIcon, TraderHealthIcon;

static function Texture PerkIconForTab(int TabIdx)
{
    if (TabIdx == 0) return class'KFVetSharpshooter'.default.OnHUDIcon;
    if (TabIdx == 1) return class'KFVetCommando'.default.OnHUDIcon;
    if (TabIdx == 2) return class'KFVetSupportSpec'.default.OnHUDIcon;
    if (TabIdx == 3) return class'KFVetFieldMedic'.default.OnHUDIcon;
    if (TabIdx == 4) return class'KFVetBerserker'.default.OnHUDIcon;
    if (TabIdx == 5) return class'KFVetFirebug'.default.OnHUDIcon;
    if (TabIdx == 6) return class'KFVetDemolitions'.default.OnHUDIcon;
    return None;
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    local int I;
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(1024, 1024); SetDrawScale3D(vect(1, 1.18, 2.0));
    for (I = 0; I < 7; I++) PerkIcons[I] = PerkIconForTab(I);
    TraderDoshIcon   = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Pound_Symbol", class'Texture', True));
    TraderWeightIcon = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Weight", class'Texture', True));
    TraderArmorIcon  = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Shield", class'Texture', True));
    TraderHealthIcon = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Medical_Cross", class'Texture', True));
    StarFilledTex  = Texture'KFVRGameplay.Icons.KFVRStarFilled';
    StarOutlineTex = Texture'KFVRGameplay.Icons.KFVRStarOutline';
    NoDlcBadgeTex  = Texture'KFVRGameplay.Icons.KFVRNoDlcBadge';
    TVStaticFrames[0] = Texture'KFVRGameplay.Icons.KFVRTVStatic0';
    TVStaticFrames[1] = Texture'KFVRGameplay.Icons.KFVRTVStatic1';
    TVStaticFrames[2] = Texture'KFVRGameplay.Icons.KFVRTVStatic2';
    TVStaticFrames[3] = Texture'KFVRGameplay.Icons.KFVRTVStatic3';
    PreviewMat = new(None) class'FinalBlend';
    PreviewMat.Material = TVStaticFrames[0];
    PreviewMat.FrameBufferBlending = FB_Overwrite;
    PreviewMat.ZTest = True;
    PreviewMat.ZWrite = True;
    PreviewMat.TwoSided = True;
    PreviewScreen = Spawn(class'KFVRHoloFrame', self);
    if (PreviewScreen != None)
    {
        PreviewScreen.bUnlit = True;
        PreviewScreen.Skins[0] = PreviewMat;
        PreviewScreen.bHidden = True;
    }
    LastShowcaseIdx = -1;
    AmmoBoxMesh = StaticMesh(DynamicLoadObject("kf_generic_sm.pickups.Metal_Ammo_Box", class'StaticMesh', True));
    VestMesh = StaticMesh(DynamicLoadObject("KillingFloorStatics.Vest", class'StaticMesh', True));
    MedkitMesh = StaticMesh(DynamicLoadObject("KillingFloorStatics.FirstAidKit", class'StaticMesh', True));
    ClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    CashSound = Sound(DynamicLoadObject("KF_InventorySnd.Cash_Pickup", class'Sound', True));
    AmmoSound = Sound(DynamicLoadObject("KF_InventorySnd.Ammo_GenericPickup", class'Sound', True));
    VestSound = Sound(DynamicLoadObject("KF_InventorySnd.Vest_Pickup", class'Sound', True));
    MedSound = Sound(DynamicLoadObject("KF_InventorySnd.Medkit_Pickup", class'Sound', True));
    BeamColor = new(None) class'ConstantColor';
    BeamColor.Color = MakeColor(235, 48, 52);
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
    HoverRow = -1; LastHoverRow = -1; HoverTab = -1; LastHoverTab = -1; ActiveTab = 0; PageIndex = 0; BottomSubButton = 1;
    return True;
}

static function string TabLabelAt(int Idx)
{
    Idx = Clamp(Idx, 0, 9);
    if (Idx == 0) return "SHARP";
    if (Idx == 1) return "COMM";
    if (Idx == 2) return "SUPP";
    if (Idx == 3) return "MEDIC";
    if (Idx == 4) return "ZERK";
    if (Idx == 5) return "FIRE";
    if (Idx == 6) return "DEMO";
    if (Idx == 7) return "OFF";
    if (Idx == 8) return "FAVS";
    return "EQUIP";
}

static function string TabTitleAt(int Idx)
{
    Idx = Clamp(Idx, 0, 9);
    if (Idx == 0) return "SHARPSHOOTER";
    if (Idx == 1) return "COMMANDO";
    if (Idx == 2) return "SUPPORT";
    if (Idx == 3) return "FIELD MEDIC";
    if (Idx == 4) return "BERSERKER";
    if (Idx == 5) return "FIREBUG";
    if (Idx == 6) return "DEMOLITIONS";
    if (Idx == 7) return "OFF-PERK";
    if (Idx == 8) return "FAVOURITES";
    return "EQUIPPED";
}

static function string FavoriteKeyForClass(class<KFWeapon> Kind)
{
    if (Kind == None) return "";
    if (Kind.default.PickupClass != None) return string(Kind.default.PickupClass);
    return string(Kind);
}

static function bool CanSellBothDual(KFWeapon W)
{
    if (W == None || Dualies(W) == None || W.bKFNeverThrow) return False;
    // Base Dual 9mm leaves the unsellable free starter 9mm; all bought dual pistols/revolvers can sell BOTH!
    if (W.Class == class'Dualies' || KFVRTrackedDualies(W) != None || W.Class.Name == 'GoldenDualies') return False;
    return True;
}

static function class<KFWeapon> SingleCounterpartForDual(KFWeapon W)
{
    if (W == None || Dualies(W) == None) return None;
    if (KFVRTrackedDualies(W) != None || W.Class == class'Dualies' || W.Class.Name == 'GoldenDualies')
        return class'KFVRTrackedSingle';
    if (W.IsA('DualDeagle')) return class'KFVRTrackedDeagle';
    if (W.IsA('DualMK23Pistol')) return class'KFVRTrackedMK23';
    if (W.IsA('Dual44Magnum')) return class'Magnum44Pistol';
    if (W.IsA('DualFlareRevolver')) return class'FlareRevolver';
    return None;
}

static function class<KFWeapon> SingleBaseClassForDualClass(class<KFWeapon> DualCls)
{
    if (DualCls == None || !ClassIsChildOf(DualCls, class'Dualies')) return None;
    if (ClassIsChildOf(DualCls, class'DualDeagle')) return class'Deagle';
    if (ClassIsChildOf(DualCls, class'DualMK23Pistol')) return class'MK23Pistol';
    if (ClassIsChildOf(DualCls, class'Dual44Magnum')) return class'Magnum44Pistol';
    if (ClassIsChildOf(DualCls, class'DualFlareRevolver')) return class'FlareRevolver';
    return class'Single';
}

function bool OwnsAnySubclassOf(class<KFWeapon> BaseCls)
{
    local Inventory Inv;
    if (Customer == None || BaseCls == None) return False;
    for (Inv = Customer.Inventory; Inv != None; Inv = Inv.Inventory)
        if (KFWeapon(Inv) != None && ClassIsChildOf(Inv.Class, BaseCls))
            return True;
    return False;
}

// Stock KF1 Dualies.GiveTo() assumes you upgraded from a single pistol and only adds
// ONE pistol's MagCapacity (half the dual mag!) when you buy a fresh dual pair directly.
// Ensure fresh dual purchases start with BOTH magazines full!
function TopUpFreshDualMag(class<KFWeapon> DualCls, bool bHadSingleBefore)
{
    local KFWeapon BoughtW;
    local int FullCap;
    if (bHadSingleBefore || DualCls == None || !ClassIsChildOf(DualCls, class'Dualies')) return;
    BoughtW = Owned(DualCls);
    if (BoughtW == None || Dualies(BoughtW) == None) return;
    FullCap = Max(2, BoughtW.MagCapacity);
    if (BoughtW.AmmoAmount(0) < FullCap)
        BoughtW.AddAmmo(FullCap - BoughtW.AmmoAmount(0), 0);
    if (BoughtW.MagAmmoRemaining < FullCap)
        BoughtW.MagAmmoRemaining = Min(FullCap, BoughtW.AmmoAmount(0));
    if (KFVRTrackedDualies(BoughtW) != None && KFVRTrackedDualies(BoughtW).Feed != None)
    {
        KFVRTrackedDualies(BoughtW).Feed.Initialize(FullCap, BoughtW.MagAmmoRemaining);
        KFVRTrackedDualies(BoughtW).LeftLoaded = KFVRTrackedDualies(BoughtW).Feed.LeftLoaded;
        KFVRTrackedDualies(BoughtW).RightLoaded = KFVRTrackedDualies(BoughtW).Feed.RightLoaded;
    }
}

static function int TabIndexForVeteran(class<KFVeterancyTypes> Vet)
{
    if (Vet == None) return 0;
    if (ClassIsChildOf(Vet, class'KFVetSharpshooter')) return 0;
    if (ClassIsChildOf(Vet, class'KFVetCommando')) return 1;
    if (ClassIsChildOf(Vet, class'KFVetSupportSpec')) return 2;
    if (ClassIsChildOf(Vet, class'KFVetFieldMedic')) return 3;
    if (ClassIsChildOf(Vet, class'KFVetBerserker')) return 4;
    if (ClassIsChildOf(Vet, class'KFVetFirebug')) return 5;
    if (ClassIsChildOf(Vet, class'KFVetDemolitions')) return 6;
    return 0;
}

function AddCategory(array<class<Pickup> > Items)
{
    local int I, J;
    local class<KFWeapon> W;
    local bool Exists;
    for (I = 0; I < Items.Length; I++)
    {
        if (Items[I] == None) continue;
        W = class<KFWeapon>(Items[I].default.InventoryType);
        if (W == None || W == class'Single' || W == class'Frag' || W == class'Knife' || W == class'Syringe' || W == class'Welder') continue;
        Exists = False;
        for (J = 0; J < Catalog.Length; J++) if (Catalog[J] == W) { Exists = True; break; }
        if (!Exists) Catalog[Catalog.Length] = W;
    }
}

function AddFavoriteCategory(array<class<Pickup> > Items)
{
    local int I, J;
    local class<KFWeapon> W;
    local bool Exists;
    if (Rig == None) return;
    for (I = 0; I < Items.Length; I++)
    {
        if (Items[I] == None) continue;
        W = class<KFWeapon>(Items[I].default.InventoryType);
        if (W == None || W == class'Single' || W == class'Frag' || W == class'Knife' || W == class'Syringe' || W == class'Welder') continue;
        if (!Rig.IsFavoriteWeaponKey(FavoriteKeyForClass(W))) continue;
        Exists = False;
        for (J = 0; J < Catalog.Length; J++) if (Catalog[J] == W) { Exists = True; break; }
        if (!Exists) Catalog[Catalog.Length] = W;
    }
}

function BuildCatalogForTab(int TabIdx)
{
    local Inventory Inv;
    local KFWeapon W;
    local int J;
    local bool Exists;
    ActiveTab = Clamp(TabIdx, 0, 9);
    Catalog.Length = 0;
    if (ActiveTab == 9)
    {
        // EQUIPPED tab: list every sellable/equipped weapon currently in the player's inventory!
        if (Customer != None)
        {
            for (Inv = Customer.Inventory; Inv != None; Inv = Inv.Inventory)
            {
                W = KFWeapon(Inv);
                if (W == None || W.bDeleteMe || W.bKFNeverThrow
                    || W.Class == class'Frag' || W.Class == class'Knife' || KFVRTrackedKnife(W) != None
                    || W.Class == class'Syringe' || KFVRTrackedSyringe(W) != None
                    || W.Class == class'Welder' || KFVRTrackedWelder(W) != None)
                    continue;
                Exists = False;
                for (J = 0; J < Catalog.Length; J++) if (Catalog[J] == W.Class) { Exists = True; break; }
                if (!Exists) Catalog[Catalog.Length] = W.Class;
            }
        }
        PageIndex = 0;
        return;
    }
    if (Rules == None) foreach DynamicActors(class'KFLevelRules', Rules) break;
    if (ActiveTab == 8)
    {
        // FAVOURITES tab: every weapon starred by the player across all perks (saved in KFVRUser.ini)!
        if (Rules != None)
        {
            AddFavoriteCategory(Rules.ShrpItemForSale);
            AddFavoriteCategory(Rules.CommItemForSale);
            AddFavoriteCategory(Rules.SuppItemForSale);
            AddFavoriteCategory(Rules.MediItemForSale);
            AddFavoriteCategory(Rules.BersItemForSale);
            AddFavoriteCategory(Rules.FireItemForSale);
            AddFavoriteCategory(Rules.DemoItemForSale);
            AddFavoriteCategory(Rules.NeutItemForSale);
        }
        PageIndex = 0;
        return;
    }
    if (Rules != None)
    {
        if (ActiveTab == 0) AddCategory(Rules.ShrpItemForSale);
        else if (ActiveTab == 1) AddCategory(Rules.CommItemForSale);
        else if (ActiveTab == 2) AddCategory(Rules.SuppItemForSale);
        else if (ActiveTab == 3) AddCategory(Rules.MediItemForSale);
        else if (ActiveTab == 4) AddCategory(Rules.BersItemForSale);
        else if (ActiveTab == 5) AddCategory(Rules.FireItemForSale);
        else if (ActiveTab == 6) AddCategory(Rules.DemoItemForSale);
        else AddCategory(Rules.NeutItemForSale);
    }
    if (Catalog.Length == 0 && Rules == None)
    {
        Catalog[0] = class'Deagle'; Catalog[1] = class'Bullpup'; Catalog[2] = class'Dualies';
    }
    PageIndex = 0;
}

function SelectTab(int TabIdx)
{
    BuildCatalogForTab(TabIdx);
    if (Rig != None) Rig.LastTraderTab = ActiveTab;
    RefreshRackMeshes();
    PreviousText = "";
    if (ClickSound != None && Customer != None) Customer.PlaySound(ClickSound, SLOT_Interact, 0.75, , 80.0);
    if (Rig != None)
    {
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.22, 16);
        else Rig.PulseRight(0.22, 16);
    }
}

function RefreshRackMeshes()
{
    local int I, Idx;
    local StaticMesh SM;
    local class<KFWeaponPickup> P;
    for (I = 0; I < 8; I++)
    {
        if (RackProps[I] == None || RackProps[I].bDeleteMe)
            RackProps[I] = Spawn(class'KFVRTraderProp', self);
        if (RackProps[I] == None) continue;
        SM = None;
        if (I < 5)
        {
            Idx = PageIndex * 5 + I;
            if (Idx < Catalog.Length && Catalog[Idx] != None)
            {
                P = class<KFWeaponPickup>(Catalog[Idx].default.PickupClass);
                if (P != None) SM = P.default.StaticMesh;
            }
            RackProps[I].SetupMesh(SM, 0.44, False);
            if (P != None && P.default.Skins.Length > 0)
                RackProps[I].ApplySkins(P.default.Skins);
        }
        else if (I == 5) RackProps[I].SetupMesh(AmmoBoxMesh, 0.36, True);
        else if (I == 6) RackProps[I].SetupMesh(VestMesh, 0.32, True);
        else if (I == 7) RackProps[I].SetupMesh(MedkitMesh, 0.38, True);
    }
}

function HideRackProps()
{
    local int I;
    if (PreviewScreen != None && !PreviewScreen.bDeleteMe) PreviewScreen.bHidden = True;
    for (I = 0; I < 8; I++)
        if (RackProps[I] != None && !RackProps[I].bDeleteMe) RackProps[I].bHidden = True;
    LastShowcaseIdx = -1;
}

// Compute the world center & orientation of the dedicated Horzine TV-Static Preview Monitor
// cleanly to the right of the Trader board (zero overlap, 12 deg inward cant toward player).
function GetPreviewMonitorPose(out vector ScreenCenter, out vector WeaponCenter, out rotator ScreenRot, out rotator WeaponBaseRot)
{
    local vector Fwd, Right, Up, MonFront, MonRight, MonUp;
    local float U;
    if (Rig == None)
    {
        ScreenCenter = RackAnchor;
        WeaponCenter = RackAnchor;
        ScreenRot = Rotation;
        WeaponBaseRot = RackRot;
        return;
    }
    U = Rig.Tracking.UnitsPerMetre;
    GetAxes(RackRot, Fwd, Right, Up);
    // Board right edge = +0.566m; Monitor width = 0.62m centered at +0.93m -> 5.4cm clean gap!
    ScreenCenter = Location + Right * (0.93 * U) - Up * (0.01 * U) - Fwd * (0.06 * U);
    MonFront = Normal(-Fwd * 0.978 - Right * 0.208); // angled 12 deg inward toward player
    MonRight = Normal(-Right - MonFront * ((-Right) dot MonFront));
    MonUp = Normal(MonFront cross MonRight);
    ScreenRot = OrthoRotation(MonFront, MonRight, MonUp);
    // Float weapon bounding sphere strictly in front of the TV static screen (depth = 0.235m > fit radius 0.210m)
    WeaponCenter = ScreenCenter + MonFront * (0.235 * U);
    WeaponBaseRot = OrthoRotation(-MonFront, -MonRight, MonUp);
}

function vector PropSlotPosition(int Slot)
{
    local vector ScreenC, WeapC;
    local rotator ScreenR, WeapR;
    GetPreviewMonitorPose(ScreenC, WeapC, ScreenR, WeapR);
    return WeapC;
}

function bool IsFreeHubMode()
{
    return Rig != None && Rig.bChurchHubMode;
}

static function bool ShouldUnlockDlcWeapons(LevelInfo.ENetMode NetMode, bool bFreeHub, bool bSandbox)
{
    return NetMode == NM_Standalone && (bFreeHub || bSandbox);
}

function bool IsFreeTestingUnlockMode()
{
    return ShouldUnlockDlcWeapons(Level.NetMode, IsFreeHubMode(), Rig != None && Rig.bSandboxMode);
}

static function string FormatHubPriceTag(int Price, bool bFreeHub)
{
    if (bFreeHub) return "FREE";
    return string(Price);
}

function bool NeedsAnyAmmo()
{
    local Inventory I;
    local KFWeapon W;
    if (Customer == None) return False;
    for (I = Customer.Inventory; I != None; I = I.Inventory)
    {
        W = KFWeapon(I);
        if (W != None && W.AmmoClass[0] != None && W.AmmoAmount(0) < W.MaxAmmo(0))
            return True;
    }
    return False;
}

function bool Eligible()
{
    local ShopVolume S;
    local KFGameReplicationInfo KFGRI;
    if (Rig == None || Rig.PC == None || Customer == None || Rig.PC.Pawn != Customer || Customer.Health <= 0 || Level.NetMode == NM_DedicatedServer)
        return False;
    if (bCheatAnyShop && Level.NetMode == NM_Standalone)
        return True;
    if (Shop == None || Shop.bAlwaysClosed) return False;
    if (!IsFreeHubMode() && !Shop.bCurrentlyOpen) return False;
    if (Level.NetMode == NM_Client)
    {
        KFGRI = KFGameReplicationInfo(Level.GRI);
        if (!IsFreeHubMode() && (KFGRI == None || KFGRI.bWaveInProgress)) return False;
    }
    else if (!Customer.CanBuyNow())
    {
        return False;
    }
    foreach Customer.TouchingActors(class'ShopVolume', S) if (S == Shop) return True;
    return False;
}

function bool OpenShopAnywhere()
{
    bCheatAnyShop = True;
    if (OpenShop(None)) return True;
    bCheatAnyShop = False;
    return False;
}

function bool OpenShop(ShopVolume S)
{
    local vector X, Y, Z;
    local rotator Tilt;
    local class<KFVeterancyTypes> CurVet;
    if (Rig == None || Rig.PC == None || Rig.Tracking.UnitsPerMetre < 1.0) return False;
    Customer = KFHumanPawn(Rig.PC.Pawn); Shop = S;
    if (S != None) bCheatAnyShop = False;
    if (!Eligible()) { bCheatAnyShop = False; return False; }
    // Default to the player's active perk class on the first Trader open in a match
    // (or after changing perks); on subsequent opens remember the last navigated tab!
    CurVet = Veteran();
    if (Rig.LastTraderTab >= 0 && Rig.LastTraderTab <= 9 && (CurVet == None || CurVet == Rig.LastTraderVet))
        BuildCatalogForTab(Rig.LastTraderTab);
    else
    {
        BuildCatalogForTab(TabIndexForVeteran(CurVet));
        Rig.LastTraderTab = ActiveTab;
        Rig.LastTraderVet = CurVet;
    }
    PreviousGun = Rig.Gun; bWasHolstered = Rig.bHolstered; Rig.ParkForTrader();
    RackRot = Rig.GetViewForwardRotation();
    RackRot.Pitch = 0; RackRot.Roll = 0;
    TraderYaw = RackRot.Yaw & 65535;
    LastDisplayUpdateTime = Level.TimeSeconds;
    GetAxes(RackRot, X, Y, Z);
    // Comfortable Horzine Armory terminal distance (1.22m forward, slight upward tilt for crisp laser aiming).
    RackAnchor = Rig.Tracking.HeadPosition + (X * 1.22 - Z * 0.06) * Rig.Tracking.UnitsPerMetre;
    Tilt = OrthoRotation(-X, -Y, Z);
    Tilt.Pitch += 900;
    SetLocation(RackAnchor);
    SetRotation(Tilt); SetDrawScale(Rig.Tracking.UnitsPerMetre * 0.96 / 100.0);
    bOpen = True; bHidden = False; bSelectArmed = False; bCloseArmed = False; bSelectPrevious = True; bClosePrevious = True;
    OpenCount++; HoverRow = -1; LastHoverRow = -1; HoverTab = -1; LastHoverTab = -1; LastShowcaseIdx = -1; BottomSubButton = 1; PreviousText = "";
    RefreshRackMeshes();
    if (ClickSound != None && Customer != None) Customer.PlaySound(ClickSound, SLOT_Interact, 0.7, , 80.0);
    if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.18, 18);
    else Rig.PulseRight(0.18, 18);
    return True;
}

function ReleasePreviewResources()
{
    local int I;
    HideRackProps();
    for (I = 0; I < 5; I++)
    {
        if (RackProps[I] != None)
        {
            RackProps[I].Skins.Length = 0;
            RackProps[I].SetStaticMesh(None);
            RackProps[I].Destroy();
            RackProps[I] = None;
        }
    }
    Catalog.Length = 0;
    LastShowcaseIdx = -1;
}

function CloseShop()
{
    local bool bWasFreeHub;
    if (!bOpen) return;
    bWasFreeHub = IsFreeHubMode();
    bOpen = False; bHidden = True; bCheatAnyShop = False; CloseCount++; HoverRow = -1; LastHoverRow = -1;
    bSelectArmed = False; bCloseArmed = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;
    ReleasePreviewResources();
    if (Rig != None)
    {
        Rig.RestoreTraderWeapon(PreviousGun);
        Rig.bHolstered = bWasHolstered;
        Rig.bTriggerArmed = False;
        Rig.bAltTriggerArmed = False;
        // CRITICAL: Disarm TryOpenTraderOnTrigger AND clear bUsePrevious=False!
        // Because UseTracked() fires on the A-button RELEASE edge (bUsePrevious && !UseDown),
        // setting bUsePrevious=True previously faked an A-button release on the very next frame
        // and immediately reopened the Trader 11ms after clicking CLOSE!
        Rig.bTraderTrigArmed = False;
        Rig.bTraderTrigPrev = True;
        Rig.TraderReopenCooldown = 0.75;
        Rig.bUseArmed = False;
        Rig.bUsePrevious = False;
        Rig.CycleHoldTime = 0.0;
        Rig.bCycleWheelOpened = False;
        Rig.bGripArmed = False;
        Rig.bGripPrevious = True;
        Rig.bReloadArmed = False;
        Rig.bReloadPrevious = True;
        // Free unreferenced weapon pickup meshes/textures from browsed Trader tabs in Church Hub
        // so browsing & buying dozens of weapons (like the Musket) never exhausts 32-bit VA!
        if (bWasFreeHub && Rig.PC != None)
            Rig.PC.ConsoleCommand("OBJ GARBAGE");
    }
}

function KFWeapon Owned(class<KFWeapon> Kind)
{
    local Inventory I;
    if (Customer == None || Kind == None) return None;
    for (I = Customer.Inventory; I != None; I = I.Inventory)
        if (KFWeapon(I) != None && I.PickupClass == Kind.default.PickupClass) return KFWeapon(I);
    return None;
}

function class<KFVeterancyTypes> Veteran()
{
    local class<KFVeterancyTypes> Vet;
    local KFPlayerController KFPC;
    if (Customer != None)
    {
        Vet = Customer.GetVeteran();
        if (Vet != None && Vet != class'KFVeterancyTypes')
            return Vet;
    }
    if (Rig != None && Rig.PC != None)
    {
        KFPC = KFPlayerController(Rig.PC);
        if (KFPC != None && KFPC.SelectedVeterancy != None && KFPC.SelectedVeterancy != class'KFVeterancyTypes')
            return KFPC.SelectedVeterancy;
    }
    return Vet;
}

static function int DualMeleeSecondCopyPrice(float BasePrice)
{
    if (BasePrice <= 0.0) return 0;
    // 30% discount on buying a 2nd melee copy to match the incremental dual-wield damage tradeoff!
    return Max(1, int(BasePrice * 0.70 + 0.5));
}

function float WeaponPrice(class<KFWeapon> Kind)
{
    local class<KFWeaponPickup> P;
    local class<KFVeterancyTypes> Vet;
    local float Scale;
    if (Kind == None) return 0;
    P = class<KFWeaponPickup>(Kind.default.PickupClass);
    if (P == None) return 0;
    Scale = 1.0;
    Vet = Veteran();
    if (Vet != None && Customer != None)
        Scale = Vet.static.GetCostScaling(KFPlayerReplicationInfo(Customer.PlayerReplicationInfo), Kind.default.PickupClass);
    return P.default.Cost * Scale;
}

function float SalePrice(KFWeapon W)
{
    local class<KFWeaponPickup> P;
    local class<KFVeterancyTypes> Vet;
    local float Scale;
    if (W == None) return 0;
    if (W.SellValue != -1) return W.SellValue;
    P = class<KFWeaponPickup>(W.PickupClass);
    if (P == None) return 0;
    Scale = 1.0;
    Vet = Veteran();
    if (Vet != None && Customer != None)
        Scale = Vet.static.GetCostScaling(KFPlayerReplicationInfo(Customer.PlayerReplicationInfo), W.PickupClass);
    return int(P.default.Cost * 0.75) * Scale;
}

function float ArmorPrice()
{
    local class<KFVeterancyTypes> Vet;
    local float Scale;
    if (Customer == None) return 0;
    Scale = 1.0;
    Vet = Veteran();
    if (Vet != None)
        Scale = Vet.static.GetCostScaling(KFPlayerReplicationInfo(Customer.PlayerReplicationInfo), class'Vest');
    return class'Vest'.default.ItemCost * (100 - Customer.ShieldStrength) / 100 * Scale;
}

function float FillPrice(KFWeapon W)
{
    local float Amount, Cost, ExtraAmmo, AmmoScale;
    local class<KFWeaponPickup> P;
    local class<KFVeterancyTypes> Vet;
    if (Customer == None || W == None || W.AmmoClass[0] == None || W.PickupClass == None || W.default.MagCapacity <= 0) return 0;
    P = class<KFWeaponPickup>(W.PickupClass);
    if (P == None) return 0;
    ExtraAmmo = 1.0;
    AmmoScale = 1.0;
    Vet = Veteran();
    if (Vet != None)
    {
        ExtraAmmo = Vet.static.AddExtraAmmoFor(KFPlayerReplicationInfo(Customer.PlayerReplicationInfo), W.AmmoClass[0]);
        AmmoScale = Vet.static.GetAmmoCostScaling(KFPlayerReplicationInfo(Customer.PlayerReplicationInfo), W.PickupClass);
    }
    Amount = float(W.AmmoClass[0].default.MaxAmmo) * ExtraAmmo;
    Cost = P.default.AmmoCost * AmmoScale;
    return int(FMax(0, Amount - W.AmmoAmount(0)) / W.default.MagCapacity * Cost);
}

function float TotalAmmoPrice()
{
    local Inventory I;
    local KFWeapon W;
    local float Sum;
    if (Customer == None) return 0;
    for (I = Customer.Inventory; I != None; I = I.Inventory)
    {
        W = KFWeapon(I);
        if (W != None) Sum += FillPrice(W);
    }
    return Sum;
}

function int TotalPages()
{
    if (Catalog.Length <= 0) return 1;
    return (Catalog.Length + 4) / 5;
}

// Exact stock KF1 KFTab_BuyMenu.IsLocked() DLC & Achievement ownership check.
// Returns 0 = unlocked, 1 = unowned Steam DLC (shows crossed-out DLC badge), 2 = achievement locked.
static function byte CheckWeaponLockStatus(class<KFWeapon> Kind, KFSteamStatsAndAchievements Stats)
{
    local bool bHasAch, bHasApp;
    if (Kind == None) return 0;
    if (Kind.default.AppID <= 0 && Kind.default.UnlockedByAchievement == -1) return 0;
    if (Stats != None)
    {
        if (Kind.default.UnlockedByAchievement != -1
            && Kind.default.UnlockedByAchievement >= 0
            && Kind.default.UnlockedByAchievement < Stats.Achievements.Length)
            bHasAch = (Stats.Achievements[Kind.default.UnlockedByAchievement].bCompleted == 1);
        if (Kind.default.AppID > 0)
            bHasApp = Stats.PlayerOwnsWeaponDLC(Kind.default.AppID);
    }
    if (Kind.default.AppID > 0 && Kind.default.UnlockedByAchievement != -1)
    {
        if (!bHasAch && !bHasApp) return 1;
        return 0;
    }
    if (Kind.default.AppID > 0)
    {
        if (!bHasApp) return 1;
        return 0;
    }
    if (Kind.default.UnlockedByAchievement != -1 && !bHasAch)
        return 2;
    return 0;
}

function byte GetWeaponLockStatus(class<KFWeapon> Kind)
{
    local KFSteamStatsAndAchievements Stats;
    if (IsFreeTestingUnlockMode()) return 0;
    if (Rig != None && Rig.PC != None)
        Stats = KFSteamStatsAndAchievements(Rig.PC.SteamStatsAndAchievements);
    return CheckWeaponLockStatus(Kind, Stats);
}

function Snapshot()
{
    local int I, Idx, Pages;
    local KFWeapon W;
    local class<KFWeapon> Kind;
    local class<KFWeaponPickup> P;
    local float Price;
    local bool bFree;
    local string Combined;
    if (Customer == None || Customer.PlayerReplicationInfo == None || Surface == None) return;
    bFree = IsFreeHubMode();
    DisplayedCash = Customer.PlayerReplicationInfo.Score; DisplayedWeight = Customer.CurrentWeight; DisplayedMaxWeight = Customer.MaxCarryWeight;
    Pages = TotalPages();
    PageIndex = Clamp(PageIndex, 0, Pages - 1);
    if (bFree)
        HeaderLine = "FREE TESTING   LOAD " $ int(DisplayedWeight) $ "/" $ int(DisplayedMaxWeight) $ "   " $ TabTitleAt(ActiveTab) $ " (" $ (PageIndex + 1) $ "/" $ Pages $ ")";
    else
        HeaderLine = "CASH " $ int(DisplayedCash) $ "   LOAD " $ int(DisplayedWeight) $ "/" $ int(DisplayedMaxWeight) $ "   " $ TabTitleAt(ActiveTab) $ " (" $ (PageIndex + 1) $ "/" $ Pages $ ")";

    for (I = 0; I < 5; I++)
    {
        RowHasSellBoth[I] = 0;
        RowDualMeleeSub[I] = 0;
        RowHasWeapon[I] = 0;
        RowIsFav[I] = 0;
        RowLocked[I] = 0;
        RowBothPrice[I] = 0;
        RowDualMeleePrice[I] = 0;
        RowBuyWeight[I] = 0;
        Idx = PageIndex * 5 + I;
        if (Idx >= Catalog.Length || Catalog[Idx] == None)
        {
            if (ActiveTab == 9 && I == 0 && Catalog.Length == 0) Rows[I] = "NO SELLABLE WEAPONS EQUIPPED";
            else if (ActiveTab == 8 && I == 0 && Catalog.Length == 0) Rows[I] = "NO FAVOURITES YET  (CLICK STAR ON ANY GUN)";
            else Rows[I] = "";
            StateRows[I].Enabled = False;
            continue;
        }
        Kind = Catalog[Idx];
        RowHasWeapon[I] = 1;
        if (Rig != None && Rig.IsFavoriteWeaponKey(FavoriteKeyForClass(Kind)))
            RowIsFav[I] = 1;
        W = Owned(Kind);
        if (W != None)
        {
            if (CanSellBothDual(W))
            {
                RowHasSellBoth[I] = 1;
                RowBothPrice[I] = int(SalePrice(W)) * 2;
                if (bFree) Rows[I] = "REMOVE 1 " $ W.ItemName $ "   FREE";
                else Rows[I] = "SELL 1 " $ W.ItemName $ "   +" $ int(SalePrice(W));
            }
            else
            {
                if (bFree) Rows[I] = "REMOVE " $ W.ItemName $ "   FREE";
                else Rows[I] = "SELL " $ W.ItemName $ "   +" $ int(SalePrice(W));
                if (Level.NetMode == NM_Standalone && Rig != None && class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(Kind))
                {
                    if (Rig.DualMelee != None && Rig.DualMelee.HasBoughtSecondCopyOf(Kind))
                    {
                        RowDualMeleeSub[I] = 2;
                        RowDualMeleePrice[I] = Rig.DualMelee.BoughtSecondSellValue;
                    }
                    else
                    {
                        P = class<KFWeaponPickup>(Kind.default.PickupClass);
                        Price = float(DualMeleeSecondCopyPrice(WeaponPrice(Kind)));
                        RowDualMeleePrice[I] = int(Price);
                        if (P != None && (bFree || DisplayedCash >= Price) && Customer.CanCarry(P.default.Weight))
                            RowDualMeleeSub[I] = 1;
                        else
                            RowDualMeleeSub[I] = 3;
                    }
                }
            }
            StateRows[I].Enabled = !W.bKFNeverThrow;
        }
        else
        {
            RowLocked[I] = GetWeaponLockStatus(Kind);
            if (RowLocked[I] != 0)
            {
                Rows[I] = Kind.default.ItemName;
                StateRows[I].Enabled = False;
            }
            else
            {
                Price = WeaponPrice(Kind);
                if (bFree) Rows[I] = "EQUIP " $ Kind.default.ItemName $ "   FREE";
                else Rows[I] = "BUY " $ Kind.default.ItemName $ "   " $ int(Price);
                P = class<KFWeaponPickup>(Kind.default.PickupClass);
                if (P != None) RowBuyWeight[I] = Max(0, int(P.default.Weight));
                else RowBuyWeight[I] = 0;
                StateRows[I].Enabled = P != None && (bFree || DisplayedCash >= Price) && Customer.CanCarry(P.default.Weight);
            }
        }
    }
    Price = TotalAmmoPrice();
    if (bFree)
    {
        Rows[5] = "AMMO CRATE (FILL ALL)   FREE";
        StateRows[5].Enabled = NeedsAnyAmmo() || Price > 0;
        Rows[6] = "KEVLAR VEST " $ int(Customer.ShieldStrength) $ "%   FREE";
        StateRows[6].Enabled = Customer.ShieldStrength < 100;
        Rows[7] = "FIRST AID KIT " $ Customer.Health $ "%   FREE";
        StateRows[7].Enabled = Customer.Health + Customer.healthToGive < 100;
    }
    else
    {
        Rows[5] = "AMMO CRATE (FILL ALL)   " $ int(Price);
        StateRows[5].Enabled = Price > 0 && DisplayedCash > 0;
        Price = ArmorPrice();
        Rows[6] = "KEVLAR VEST " $ int(Customer.ShieldStrength) $ "%   " $ int(Price);
        StateRows[6].Enabled = Customer.ShieldStrength < 100 && DisplayedCash > 0;
        Rows[7] = "FIRST AID KIT " $ Customer.Health $ "%   " $ class'FirstAidKit'.default.ItemCost;
        StateRows[7].Enabled = Customer.Health + Customer.healthToGive < 100 && DisplayedCash >= class'FirstAidKit'.default.ItemCost;
    }
    if (Customer.healthToGive > 0) Rows[7] = "HEALING   " $ Customer.Health $ "%";
    Rows[8] = "< PREV  |  PAGE " $ (PageIndex + 1) $ "/" $ Pages $ " >  |  CLOSE";
    StateRows[8].Enabled = True;

    if (HoverTab >= 0) HighlightLine = "TRIGGER: SWITCH TO " $ TabTitleAt(HoverTab) $ " WEAPONS";
    else if (HoverRow >= 0 && HoverRow < 5 && RowHasWeapon[HoverRow] != 0 && HoverSubAction == 2)
    {
        if (RowIsFav[HoverRow] != 0) HighlightLine = "TRIGGER: REMOVE FROM FAVOURITES";
        else HighlightLine = "TRIGGER: ADD TO FAVOURITES (SAVED TO DISK)";
    }
    else if (HoverRow >= 0 && HoverRow < 5 && RowHasSellBoth[HoverRow] != 0 && HoverSubAction == 1)
    {
        HighlightLine = "TRIGGER: SELL BOTH DUAL WEAPONS (+" $ RowBothPrice[HoverRow] $ ")";
    }
    else if (HoverRow >= 0 && HoverRow < 5 && RowDualMeleeSub[HoverRow] == 1 && HoverSubAction == 1)
    {
        if (bFree) HighlightLine = "TRIGGER: EQUIP 2ND COPY FOR DUAL WIELD MELEE (FREE)";
        else HighlightLine = "TRIGGER: BUY 2ND COPY FOR DUAL WIELD (-30%: " $ RowDualMeleePrice[HoverRow] $ ")";
    }
    else if (HoverRow >= 0 && HoverRow < 5 && RowDualMeleeSub[HoverRow] == 2 && HoverSubAction == 1)
    {
        if (bFree) HighlightLine = "TRIGGER: REMOVE 2ND DUAL MELEE COPY";
        else HighlightLine = "TRIGGER: SELL 2ND DUAL MELEE COPY (+" $ RowDualMeleePrice[HoverRow] $ ")";
    }
    else if (HoverRow >= 0 && HoverRow < 5 && RowDualMeleeSub[HoverRow] == 3 && HoverSubAction == 1)
    {
        HighlightLine = "CANNOT BUY 2ND COPY  (NEED MORE CASH OR CARRY WEIGHT)";
    }
    else if (HoverRow >= 0 && HoverRow < 5 && RowLocked[HoverRow] == 1)
    {
        HighlightLine = "DLC WEAPON NOT OWNED ON STEAM  -  CANNOT PURCHASE";
    }
    else if (HoverRow >= 0 && HoverRow < 5 && RowLocked[HoverRow] == 2)
    {
        HighlightLine = "ACHIEVEMENT LOCKED WEAPON  -  CANNOT PURCHASE";
    }
    else if (HoverRow >= 0 && HoverRow < 8)
    {
        if (Rows[HoverRow] != "") HighlightLine = "TRIGGER TO SELECT:  " $ Rows[HoverRow];
        else HighlightLine = "SELECT A PERK TAB ABOVE OR BUY AMMO / VEST";
    }
    else if (HoverRow == 8)
    {
        if (BottomSubButton == 0) HighlightLine = "TRIGGER: PREVIOUS PAGE";
        else if (BottomSubButton == 2) HighlightLine = "TRIGGER: CLOSE TRADER";
        else HighlightLine = "TRIGGER: NEXT PAGE";
    }
    else HighlightLine = "STAR ANY GUN FOR FAVS  |  POINT + TRIGGER  |  B: CLOSE";

    // NOTE: Do NOT bake CursorU/CursorV into Combined! A 3D PointerDot renders the live
    // laser reticle at 90 FPS with ZERO 1024x1024 ScriptedTexture redraw churn on D3D9On12!
    Combined = HeaderLine $ "|" $ HighlightLine $ "|" $ ActiveTab $ "|" $ HoverTab $ "|" $ HoverRow $ "|" $ HoverSubAction $ "|" $ BottomSubButton;
    for (I = 0; I < 9; I++) Combined = Combined $ "|" $ Rows[I] $ StateRows[I].Enabled;
    for (I = 0; I < 5; I++) Combined = Combined $ "|" $ RowIsFav[I] $ RowLocked[I] $ RowDualMeleeSub[I] $ RowDualMeleePrice[I];
    if (Combined != PreviousText) { PreviousText = Combined; Surface.Revision++; TextureUpdates++; }
}

function SellTracked(KFWeapon W)
{
    local KFVRTrackedDualies D;
    local KFWeapon Remaining, Downgrade;
    local class<KFWeapon> SingleCls;
    local int Total, Loaded;
    local float Refund;
    if (bCheatAnyShop && Level.NetMode == NM_Standalone && !Customer.CanBuyNow())
    {
        Refund = SalePrice(W);
        SingleCls = SingleCounterpartForDual(W);
        W.StopFire(0); W.StopFire(1);
        Customer.DeleteInventory(W);
        W.Destroy();
        if (SingleCls != None && Owned(SingleCls) == None)
        {
            Downgrade = Spawn(SingleCls, Customer);
            if (Downgrade != None)
            {
                Downgrade.GiveTo(Customer);
                if (Rig != None)
                {
                    if (KFVRTrackedSingle(Downgrade) != None) KFVRTrackedSingle(Downgrade).VRRig = Rig;
                    else if (KFVRTrackedDeagle(Downgrade) != None) KFVRTrackedDeagle(Downgrade).VRRig = Rig;
                    else if (KFVRTrackedMK23(Downgrade) != None) KFVRTrackedMK23(Downgrade).VRRig = Rig;
                    Rig.RegisterWeapon(Downgrade, class'KFVRWeaponRig'.static.DefaultSlotFor(Downgrade));
                }
            }
        }
        if (Customer.PlayerReplicationInfo != None)
            Customer.PlayerReplicationInfo.Score += Refund;
        return;
    }
    D = KFVRTrackedDualies(W); Total = -1;
    if (D != None) { D.EnsureFeed(); Total = D.AmmoAmount(0); Loaded = D.RightLoaded; }
    Customer.ServerSellWeapon(W.Class);
    if (Total < 0 || Owned(class'Dualies') != None) return;
    Remaining = Owned(class'Single');
    if (Remaining == None || Remaining.Owner != Customer) return;
    Remaining.GiveAmmo(0, None, False);
    Remaining.ClientForceAmmoUpdate(0, Min(Total, Remaining.MaxAmmo(0)));
    Remaining.MagAmmoRemaining = Min(Loaded, Min(Remaining.MagCapacity, Remaining.AmmoAmount(0)));
    TransferredTotal = Remaining.AmmoAmount(0); TransferredLoaded = Remaining.MagAmmoRemaining; DualAmmoTransfers++;
}

function FillAllAmmo()
{
    local Inventory I;
    local KFWeapon W;
    local int K;
    local float Cost;
    if (Customer == None || Rig == None) return;
    for (I = Customer.Inventory; I != None; I = I.Inventory)
    {
        W = KFWeapon(I);
        if (W == None || W.AmmoClass[0] == None) continue;
        Cost = FillPrice(W);
        if (!IsFreeHubMode() && Cost <= 0) continue;
        if (IsFreeHubMode() && W.AmmoAmount(0) >= W.MaxAmmo(0)) continue;
        if (bCheatAnyShop && Level.NetMode == NM_Standalone && !Customer.CanBuyNow())
        {
            if (Customer.PlayerReplicationInfo != None && Customer.PlayerReplicationInfo.Score >= Cost)
            {
                Customer.PlayerReplicationInfo.Score -= Cost;
                W.AddAmmo(W.MaxAmmo(0), 0);
                AmmoCount++;
            }
        }
        else
        {
            Customer.ServerBuyAmmo(W.AmmoClass[0], False);
            AmmoCount++;
        }
        if (KFVRTrackedDualies(W) != None) KFVRTrackedDualies(W).EnsureFeed();
    }
    for (K = 0; K < Rig.InventoryCount; K++) if (Rig.InventoryManuals[K] != None) Rig.InventoryManuals[K].Reconcile();
}

function SellBothDual(KFWeapon W)
{
    local class<Ammunition> SavedAmmo;
    local Inventory Inv;
    local KFWeapon Rem;
    local float Refund;
    if (W == None || Customer == None) return;
    if (!CanSellBothDual(W))
    {
        SellTracked(W);
        return;
    }
    if (bCheatAnyShop && Level.NetMode == NM_Standalone && !Customer.CanBuyNow())
    {
        Refund = SalePrice(W) * 2.0;
        W.StopFire(0); W.StopFire(1);
        Customer.DeleteInventory(W);
        W.Destroy();
        if (Customer.PlayerReplicationInfo != None)
            Customer.PlayerReplicationInfo.Score += Refund;
        return;
    }
    SavedAmmo = W.AmmoClass[0];
    // 1. Sell the dual pair (stock KF1 downgrades DualX -> Single X and refunds 1 pistol)
    Customer.ServerSellWeapon(W.Class);
    // 2. Immediately sell the newly downgraded single pistol sharing the same ammo class!
    if (SavedAmmo != None)
    {
        for (Inv = Customer.Inventory; Inv != None; Inv = Inv.Inventory)
        {
            Rem = KFWeapon(Inv);
            if (Rem != None && !Rem.bDeleteMe && !Rem.bKFNeverThrow
                && Dualies(Rem) == None && Rem.AmmoClass[0] == SavedAmmo)
            {
                Customer.ServerSellWeapon(Rem.Class);
                break;
            }
        }
    }
}

function ExecuteRow(int Row)
{
    local KFWeapon W, NewW, OldSingle;
    local class<KFWeapon> Kind, SingleBase;
    local class<KFWeaponPickup> P;
    local KFSteamStatsAndAchievements Stats;
    local Inventory Inv, NextInv;
    local int Idx, Pages;
    local bool bHadSingle, bDirectSpawn;
    if (!Eligible() || Customer.PlayerReplicationInfo == None || Row < 0 || Row > 8) { RejectedCount++; return; }
    Snapshot();
    // Clicking the Favourite Star works on ANY weapon row regardless of cash/weight affordability!
    if (Row < 5 && HoverSubAction == 2 && RowHasWeapon[Row] != 0)
    {
        Idx = PageIndex * 5 + Row;
        if (Idx < Catalog.Length && Catalog[Idx] != None && Rig != None)
        {
            Rig.ToggleFavoriteWeaponKey(FavoriteKeyForClass(Catalog[Idx]));
            if (ActiveTab == 8) { BuildCatalogForTab(8); RefreshRackMeshes(); }
            PreviousText = "";
            if (ClickSound != None) Customer.PlaySound(ClickSound, SLOT_Interact, 0.85, , 85.0);
            if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.24, 18);
            else Rig.PulseRight(0.24, 18);
        }
        return;
    }
    if (!StateRows[Row].Enabled)
    {
        RejectedCount++;
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.12, 12);
        else Rig.PulseRight(0.12, 12);
        return;
    }
    LastAction = Row; CashBefore = Customer.PlayerReplicationInfo.Score;
    if (Row < 5)
    {
        Idx = PageIndex * 5 + Row;
        if (Idx >= Catalog.Length || Catalog[Idx] == None) return;
        Kind = Catalog[Idx];
        W = Owned(Kind);
        if (W != None)
        {
            LastSellValue = W.SellValue;
            if (RowDualMeleeSub[Row] == 1 && HoverSubAction == 1 && Rig != None)
            {
                P = class<KFWeaponPickup>(Kind.default.PickupClass);
                LastPrice = float(DualMeleeSecondCopyPrice(WeaponPrice(Kind)));
                if (P == None || (!IsFreeHubMode() && Customer.PlayerReplicationInfo.Score < LastPrice) || !Customer.CanCarry(P.default.Weight))
                {
                    RejectedCount++;
                    if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.12, 12);
                    else Rig.PulseRight(0.12, 12);
                    return;
                }
                if (Rig.DualMelee == None) Rig.DualMelee = Spawn(class'KFVRDualMeleeControl', Rig);
                if (Rig.DualMelee != None)
                {
                    // If player already owned a 2nd copy of another melee weapon, refund/free its weight first
                    if (Rig.DualMelee.BoughtSecondMeleeClass != None)
                    {
                        if (!IsFreeHubMode()) Customer.PlayerReplicationInfo.Score += Rig.DualMelee.BoughtSecondSellValue;
                        Customer.CurrentWeight = FMax(0.0, Customer.CurrentWeight - Rig.DualMelee.BoughtSecondWeight);
                        Rig.DualMelee.ClearBoughtSecondCopy();
                    }
                    if (!IsFreeHubMode())
                        Customer.PlayerReplicationInfo.Score = FMax(0.0, Customer.PlayerReplicationInfo.Score - LastPrice);
                    Customer.CurrentWeight += P.default.Weight;
                    Rig.DualMelee.BoughtSecondMeleeClass = class<KFMeleeGun>(Kind);
                    Rig.DualMelee.BoughtSecondSellValue = int(LastPrice * 0.75);
                    Rig.DualMelee.BoughtSecondWeight = P.default.Weight;
                    Rig.DualMelee.LastDomGun = None;
                    BuyCount++;
                }
            }
            else if (RowDualMeleeSub[Row] == 2 && HoverSubAction == 1 && Rig != None && Rig.DualMelee != None)
            {
                LastPrice = Rig.DualMelee.BoughtSecondSellValue;
                if (!IsFreeHubMode()) Customer.PlayerReplicationInfo.Score += LastPrice;
                Customer.CurrentWeight = FMax(0.0, Customer.CurrentWeight - Rig.DualMelee.BoughtSecondWeight);
                Rig.DualMelee.ClearBoughtSecondCopy();
                SellCount++;
            }
            else if (RowDualMeleeSub[Row] == 3 && HoverSubAction == 1)
            {
                RejectedCount++;
                if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.12, 12);
                else Rig.PulseRight(0.12, 12);
                return;
            }
            else if (RowHasSellBoth[Row] != 0 && HoverSubAction == 1)
            {
                LastPrice = SalePrice(W) * 2.0;
                SellBothDual(W);
                SellCount += 2;
            }
            else
            {
                // If selling a melee weapon that has a Trader-bought 2nd copy, sell the 2nd copy first (2 -> 1)!
                if (Rig != None && Rig.DualMelee != None && Rig.DualMelee.HasBoughtSecondCopyOf(Kind))
                {
                    LastPrice = Rig.DualMelee.BoughtSecondSellValue;
                    if (!IsFreeHubMode()) Customer.PlayerReplicationInfo.Score += LastPrice;
                    Customer.CurrentWeight = FMax(0.0, Customer.CurrentWeight - Rig.DualMelee.BoughtSecondWeight);
                    Rig.DualMelee.ClearBoughtSecondCopy();
                    SellCount++;
                }
                else
                {
                    LastPrice = SalePrice(W);
                    SellTracked(W);
                    SellCount++;
                }
            }
            if (ActiveTab == 9) { BuildCatalogForTab(9); RefreshRackMeshes(); }
        }
        else
        {
            // Hard block unowned DLC / achievement-locked purchases so KF1 NEVER crashes!
            if (GetWeaponLockStatus(Kind) != 0)
            {
                RejectedCount++;
                if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.12, 12);
                else Rig.PulseRight(0.12, 12);
                return;
            }
            P = class<KFWeaponPickup>(Kind.default.PickupClass);
            if (P == None) return;
            SingleBase = SingleBaseClassForDualClass(Kind);
            bHadSingle = OwnsAnySubclassOf(SingleBase);
            LastPrice = WeaponPrice(Kind);
            bDirectSpawn = (bCheatAnyShop && Level.NetMode == NM_Standalone && !Customer.CanBuyNow());
            if (!bDirectSpawn && IsFreeTestingUnlockMode())
            {
                if (Rig != None && Rig.PC != None)
                    Stats = KFSteamStatsAndAchievements(Rig.PC.SteamStatsAndAchievements);
                if (CheckWeaponLockStatus(Kind, Stats) != 0)
                    bDirectSpawn = True;
            }
            if (bDirectSpawn)
            {
                if (bHadSingle && SingleBase != None)
                {
                    for (Inv = Customer.Inventory; Inv != None; Inv = NextInv)
                    {
                        NextInv = Inv.Inventory;
                        OldSingle = KFWeapon(Inv);
                        if (OldSingle != None && ClassIsChildOf(OldSingle.Class, SingleBase))
                        {
                            OldSingle.StopFire(0); OldSingle.StopFire(1);
                            Customer.DeleteInventory(OldSingle);
                            OldSingle.Destroy();
                        }
                    }
                }
                NewW = Spawn(Kind, Customer);
                if (NewW != None)
                {
                    if (!IsFreeHubMode())
                        Customer.PlayerReplicationInfo.Score = FMax(0.0, Customer.PlayerReplicationInfo.Score - LastPrice);
                    NewW.SellValue = int(LastPrice * 0.75);
                    NewW.GiveTo(Customer);
                    BuyCount++;
                }
            }
            else
            {
                Customer.ServerBuyWeapon(Kind, P.default.Weight);
                BuyCount++;
            }
            TopUpFreshDualMag(Kind, bHadSingle);
        }
        if (CashSound != None) Customer.PlaySound(CashSound, SLOT_Interact, 0.9, , 90.0);
    }
    else if (Row == 5)
    {
        LastPrice = TotalAmmoPrice(); FillAllAmmo();
        if (AmmoSound != None) Customer.PlaySound(AmmoSound, SLOT_Interact, 0.9, , 90.0);
    }
    else if (Row == 6)
    {
        LastPrice = ArmorPrice();
        if (bCheatAnyShop && Level.NetMode == NM_Standalone && !Customer.CanBuyNow())
        {
            Customer.PlayerReplicationInfo.Score = FMax(0.0, Customer.PlayerReplicationInfo.Score - LastPrice);
            Customer.ShieldStrength = 100;
        }
        else
        {
            Customer.ServerBuyKevlar();
        }
        ArmorCount++;
        if (VestSound != None) Customer.PlaySound(VestSound, SLOT_Interact, 0.9, , 90.0);
    }
    else if (Row == 7)
    {
        LastPrice = class'FirstAidKit'.default.ItemCost;
        if (bCheatAnyShop && Level.NetMode == NM_Standalone && !Customer.CanBuyNow())
        {
            Customer.PlayerReplicationInfo.Score = FMax(0.0, Customer.PlayerReplicationInfo.Score - LastPrice);
            Customer.Health = int(Customer.HealthMax);
        }
        else
        {
            Customer.ServerBuyFirstAid();
        }
        HealCount++;
        if (MedSound != None) Customer.PlaySound(MedSound, SLOT_Interact, 0.9, , 90.0);
    }
    else if (Row == 8)
    {
        if (BottomSubButton == 2)
        {
            if (ClickSound != None) Customer.PlaySound(ClickSound, SLOT_Interact, 0.7, , 80.0);
            CloseShop();
            return;
        }
        Pages = TotalPages();
        if (BottomSubButton == 0) PageIndex = (PageIndex + Pages - 1) % Pages;
        else PageIndex = (PageIndex + 1) % Pages;
        RefreshRackMeshes();
        if (ClickSound != None) Customer.PlaySound(ClickSound, SLOT_Interact, 0.7, , 80.0);
    }
    if (IsFreeHubMode())
    {
        if (Level.NetMode != NM_Client && Customer.PlayerReplicationInfo != None)
            Customer.PlayerReplicationInfo.Score = 99999.0;
        if (Rig != None && Rig.BodyReplica != None)
            Rig.BodyReplica.ServerHubFreeTopUp();
    }
    CashAfter = Customer.PlayerReplicationInfo.Score; ActionCount++;
    if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.28, 22);
    else Rig.PulseRight(0.28, 22);
}

// Pure UV hit-tester locked 1:1 to our native Killing Floor 1 Trader layout:
//  - Perk Tabs:      Y = 152..210 -> sets OutTab = 0..9, returns -1
//  - Weapons (0..4): Y = 258..668 (pitch 82px, height 74px) inside riveted Med_border FOR SALE panel
//  - Supplies (5..7):Y = 720..892 (pitch 57px, height 51px) inside riveted Med_border SUPPLIES panel
//  - Nav Bar (8):    Y = 910..992 (< PREV PAGE | PAGE X/Y > | EXIT TRADER)
static function int TraderHitAtUV(float U, float V, out int OutTab)
{
    local float Px, Py;
    local int Row;
    OutTab = -1;
    Px = U * 1024.0;
    Py = V * 1024.0;
    if (Px < 28.0 || Px > 996.0) return -1;
    if (Py >= 150.0 && Py <= 212.0)
    {
        OutTab = Clamp(int((Px - 34.0) / 95.6), 0, 9);
        return -1;
    }
    if (Py >= 256.0 && Py < 668.0)
    {
        Row = int((Py - 256.0) / 82.0);
        if (Row >= 0 && Row <= 4 && (Py - (256.0 + float(Row) * 82.0)) <= 76.0)
            return Row;
        return -1;
    }
    if (Py >= 718.0 && Py < 892.0)
    {
        Row = int((Py - 718.0) / 57.0);
        if (Row >= 0 && Row <= 2 && (Py - (718.0 + float(Row) * 57.0)) <= 53.0)
            return 5 + Row;
        return -1;
    }
    if (Py >= 908.0 && Py <= 996.0)
        return 8;
    return -1;
}

simulated function bool CastLaserPointer(vector Origin, vector Ray, vector Front, vector Right, vector Up, float Units, out float OutU, out float OutV, out vector OutHit, out float OutT)
{
    local float Den, T, U, V, PanelWidthM, PanelHeightM;
    local vector Hit;
    Den = Ray dot Front;
    if (Den >= -0.02) return False;
    T = ((Location - Origin) dot Front) / Den;
    if (T <= 0.0 || T >= 3.6 * Units) return False;
    Hit = Origin + Ray * T;
    PanelWidthM = 0.96 * 1.18;
    PanelHeightM = 0.96;
    U = 0.5 - ((Hit - Location) dot Right) / (PanelWidthM * Units);
    V = 0.5 - ((Hit - Location) dot Up) / (PanelHeightM * Units);
    if (U < 0.0 || U > 1.0 || V < 0.0 || V > 1.0) return False;
    OutU = U; OutV = V; OutHit = Hit; OutT = T;
    return True;
}

simulated function UpdateDisplay()
{
    local vector Front, Right, Up, Ray, Hit, Origin, BeamFwd, BeamUp, BeamNormal, BeamScale, ToEye;
    local vector HeadFwd, HeadRight, HeadUp, TargetAnchor, ScreenCenter, WeapCenter;
    local rotator HeadRot, Tilt, ScreenRot, WeapRot;
    local float T, U, V, Units, RealDt, Alpha, FitRad;
    local bool Down, CloseDown, PageDown, bLaserHit, bPointerFromOffhand;
    local int I, ShowcaseIdx, TargetYaw, DeltaYaw, StaticIdx;

    if (!bOpen) { bHidden = True; if (PointerBeam != None) PointerBeam.bHidden = True; if (PointerDot != None) PointerDot.bHidden = True; HideRackProps(); return; }
    if (Rig == None || Surface == None || !Eligible() || !Rig.bTracking
        || Rig.Tracking.UnitsPerMetre < 1.0 || Level.TimeSeconds - Rig.LastInputTime > 0.1)
    { CloseShop(); return; }

    Units = Rig.Tracking.UnitsPerMetre;
    if (LastDisplayUpdateTime > 0.0 && Level.TimeSeconds >= LastDisplayUpdateTime)
        RealDt = FClamp((Level.TimeSeconds - LastDisplayUpdateTime) / FMax(Level.TimeDilation, 0.1), 0.001, 0.05);
    else
        RealDt = 0.016;
    LastDisplayUpdateTime = Level.TimeSeconds;

    // Smoothly float the Trader console in front of the player even while walking around!
    // Uses a +/- 42 deg yaw deadband so looking left/right between menu & TV preview stays rock-steady,
    // while walking or turning around smoothly brings the entire console + TV monitor with you!
    HeadRot = Rig.GetViewForwardRotation();
    TargetYaw = HeadRot.Yaw & 65535;
    DeltaYaw = class'KFVRBodyIKMath'.static.NormalizeAngle(TargetYaw - TraderYaw);
    if (Abs(DeltaYaw) > 7600)
    {
        if (DeltaYaw > 0) TraderYaw = (TargetYaw - 7600) & 65535;
        else TraderYaw = (TargetYaw + 7600) & 65535;
    }
    RackRot.Yaw = TraderYaw;
    RackRot.Pitch = 0;
    RackRot.Roll = 0;
    GetAxes(RackRot, HeadFwd, HeadRight, HeadUp);
    TargetAnchor = Rig.Tracking.HeadPosition + (HeadFwd * 1.22 - HeadUp * 0.06) * Units;
    Alpha = FClamp(RealDt * 8.5, 0.06, 0.55);
    RackAnchor = RackAnchor + (TargetAnchor - RackAnchor) * Alpha;
    Tilt = OrthoRotation(-HeadFwd, -HeadRight, HeadUp);
    Tilt.Pitch += 900;
    SetLocation(RackAnchor);
    SetRotation(Tilt);
    SetDrawScale(Units * 0.96 / 100.0);

    GetAxes(Rotation, Front, Right, Up);
    HoverRow = -1; HoverTab = -1; CursorU = -1; CursorV = -1;
    bLaserHit = False; bPointerFromOffhand = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;

    // 1. Primary interaction: crisp visible 3D laser pointer from dominant hand (automatic fallback to offhand!)
    if (Rig.DominantTracked())
    {
        Origin = Rig.DominantHandPosition();
        Ray = vector(Rig.DominantHandRotation());
        bLaserHit = CastLaserPointer(Origin, Ray, Front, Right, Up, Units, U, V, Hit, T);
    }
    if (!bLaserHit && Rig.OffhandTracked())
    {
        Origin = Rig.OffhandPosition();
        Ray = vector(Rig.OffhandRotation());
        bLaserHit = CastLaserPointer(Origin, Ray, Front, Right, Up, Units, U, V, Hit, T);
        if (bLaserHit) bPointerFromOffhand = True;
    }

    if (bLaserHit)
    {
        CursorU = U; CursorV = V;
        HoverSubAction = 0;
        HoverRow = TraderHitAtUV(U, V, HoverTab);
        if (HoverRow >= 0)
        {
            if (HoverRow < 5 && RowHasWeapon[HoverRow] != 0 && U >= 0.882)
                HoverSubAction = 2;
            else if (HoverRow < 5 && (RowHasSellBoth[HoverRow] != 0 || RowDualMeleeSub[HoverRow] != 0) && U >= 0.612)
                HoverSubAction = 1;
            if (HoverRow == 8)
            {
                if (U < 0.342) BottomSubButton = 0;
                else if (U >= 0.670) BottomSubButton = 2;
                else BottomSubButton = 1;
            }
        }
        // Render bright 3D Horzine crimson laser beam straight from controller to cursor dot!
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
            BeamScale.X = 0.0025; BeamScale.Y = T / 100.0; BeamScale.Z = (0.0045 * Units) / 50.0;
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

    if ((HoverRow != LastHoverRow && HoverRow >= 0) || (HoverTab != LastHoverTab && HoverTab >= 0))
    {
        if (ClickSound != None && Customer != None) Customer.PlaySound(ClickSound, SLOT_Interact, 0.30, , 60.0);
        if (bPointerFromOffhand)
        {
            if (Rig.bCfgLeftHanded) Rig.PulseRight(0.11, 9);
            else Rig.PulseLeft(0.11, 9);
        }
        else
        {
            if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.11, 9);
            else Rig.PulseRight(0.11, 9);
        }
    }
    LastHoverRow = HoverRow;
    LastHoverTab = HoverTab;

    Snapshot();

    // Update dedicated Horzine CRT TV-Static Preview Monitor to the right of the Trader board!
    // Inner window opening is 0.56m x 0.56m; every weapon bounding sphere is strictly fit to 0.210m
    // radius (0.42m diameter) dead-center in front of the screen so NO weapon ever leaves the box!
    GetPreviewMonitorPose(ScreenCenter, WeapCenter, ScreenRot, WeapRot);
    if (PreviewScreen != None && !PreviewScreen.bDeleteMe)
    {
        StaticIdx = int(Level.TimeSeconds * 14.0) & 3;
        if (PreviewMat != None && TVStaticFrames[StaticIdx] != None)
            PreviewMat.Material = TVStaticFrames[StaticIdx];
        PreviewScreen.SetLocation(ScreenCenter);
        PreviewScreen.SetRotation(ScreenRot);
        PreviewScreen.SetDrawScale(Units * 0.62 / 100.0);
        PreviewScreen.SetDrawScale3D(vect(1.0, 1.0, 2.0));
        PreviewScreen.bHidden = False;
    }

    ShowcaseIdx = HoverRow;
    if (ShowcaseIdx < 0 || ShowcaseIdx > 7 || (ShowcaseIdx < 5 && RowHasWeapon[ShowcaseIdx] == 0))
    {
        if (LastShowcaseIdx >= 0 && LastShowcaseIdx <= 7 && (LastShowcaseIdx >= 5 || RowHasWeapon[LastShowcaseIdx] != 0))
            ShowcaseIdx = LastShowcaseIdx;
        else if (RowHasWeapon[0] != 0)
            ShowcaseIdx = 0;
        else
            ShowcaseIdx = 5;
    }
    if (ShowcaseIdx != LastShowcaseIdx)
    {
        LastShowcaseIdx = ShowcaseIdx;
        if (ShowcaseIdx >= 0 && ShowcaseIdx < 8 && RackProps[ShowcaseIdx] != None)
            RackProps[ShowcaseIdx].ResetSpin();
    }
    for (I = 0; I < 8; I++)
    {
        if (RackProps[I] == None || RackProps[I].bDeleteMe) continue;
        if (I == ShowcaseIdx)
        {
            if (I < 5) FitRad = 0.210 * Units;
            else FitRad = 0.175 * Units;
            RackProps[I].UpdateShowcase(WeapCenter, WeapRot, FitRad, RealDt, StateRows[I].Enabled);
        }
        else
            RackProps[I].bHidden = True;
    }

    // Trigger clicks the laser-hovered tab or item (clean debounce: release < 0.25 before next click); X cycles perk tab; B closes.
    if (bPointerFromOffhand) Down = (Rig.OffhandTrigger() > 0.72);
    else Down = (Rig.DominantTrigger() > 0.72);
    CloseDown = (Rig.Tracking.Flags & 32) != 0;
    PageDown = (Rig.Tracking.Flags & 4) != 0;
    if ((bPointerFromOffhand && Rig.OffhandTrigger() < 0.25) || (!bPointerFromOffhand && Rig.DominantTrigger() < 0.25))
        bSelectArmed = True;
    if (!CloseDown) bCloseArmed = True;

    if (bCloseArmed && CloseDown && !bClosePrevious) { CloseShop(); return; }
    else if (PageDown && !bSelectPrevious && bSelectArmed) { SelectTab((ActiveTab + 1) % 10); bSelectArmed = False; }
    else if (bSelectArmed && Down && !bSelectPrevious && HoverTab >= 0) { SelectTab(HoverTab); bSelectArmed = False; }
    else if (bSelectArmed && Down && !bSelectPrevious && HoverRow >= 0) { ExecuteRow(HoverRow); bSelectArmed = False; if (!bOpen) return; }
    bSelectPrevious = Down || PageDown; bClosePrevious = CloseDown;
}

// Crisp anti-aliased uniform 5-point star texture icon (filled when active, clean outline when unstarred).
simulated function DrawStarIcon(ScriptedTexture Tex, int CX, int CY, int Rad, color Col, optional bool bOutlineOnly)
{
    local Texture StarTex;
    local int Sz;
    Sz = Max(12, Rad * 2);
    if (bOutlineOnly && StarOutlineTex != None) StarTex = StarOutlineTex;
    else StarTex = StarFilledTex;
    if (StarTex != None)
    {
        Tex.DrawTile(CX - (Sz / 2), CY - (Sz / 2), Sz, Sz, 0, 0, StarTex.USize, StarTex.VSize, StarTex, Col);
        return;
    }
    Tex.DrawTile(CX - Rad, CY - Rad, Sz, Sz, 0, 0, 1, 1, White, Col);
}

// 1:1 Stock KFWeightBar.uc segmented 15-block encumbrance bar with live orange/red hover preview!
simulated function DrawTraderWeightBar(ScriptedTexture Tex, int X, int Y, int CurW, int MaxW, int PreviewW)
{
    local int I, ClampedMax, BX, BoxW, BoxH;
    local color BlockCol;
    local bool bTooHeavy;
    ClampedMax = Clamp(MaxW, 1, 24);
    BoxW = Clamp(330 / ClampedMax, 12, 22);
    BoxH = 22;
    bTooHeavy = (PreviewW > 0 && (CurW + PreviewW) > ClampedMax);
    for (I = 0; I < ClampedMax; I++)
    {
        BX = X + I * (BoxW + 2);
        if (KFPerkBoxUnselTex != None)
            Draw9Slice(Tex, KFPerkBoxUnselTex, BX, Y, BoxW, BoxH, 3, 3, MakeColor(118, 116, 108));
        else
            Tex.DrawTile(BX, Y, BoxW, BoxH, 0, 0, 1, 1, White, MakeColor(36, 35, 33));

        if (I < CurW)
        {
            BlockCol = MakeColor(175, 176, 158);
            if (KFProgressTex != None)
                Tex.DrawTile(BX + 2, Y + 2, BoxW - 4, BoxH - 4, 0, 0, KFProgressTex.USize, KFProgressTex.VSize, KFProgressTex, BlockCol);
            else
                Tex.DrawTile(BX + 2, Y + 2, BoxW - 4, BoxH - 4, 0, 0, 1, 1, White, BlockCol);
        }
        else if (PreviewW > 0 && I < CurW + PreviewW)
        {
            if (bTooHeavy) BlockCol = MakeColor(232, 42, 36);
            else BlockCol = MakeColor(246, 132, 28);
            if (KFProgressTex != None)
                Tex.DrawTile(BX + 2, Y + 2, BoxW - 4, BoxH - 4, 0, 0, KFProgressTex.USize, KFProgressTex.VSize, KFProgressTex, BlockCol);
            else
                Tex.DrawTile(BX + 2, Y + 2, BoxW - 4, BoxH - 4, 0, 0, 1, 1, White, BlockCol);
        }
    }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local int I, YPos, TabX, SplitPos, TitleX, HoverWt, CurWt, MaxWt, SupplyIconX;
    local color Crimson, Parchment, MutedInk, ReadyInk, Ink, PriceInk, GoldCol, IconTint, StarCol;
    local Texture TabIcon, SupplyTex;
    local string CatalogTitle;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;
    Crimson   = MakeColor(220, 48, 42);
    Parchment = MakeColor(206, 204, 188);
    MutedInk  = MakeColor(148, 146, 136);
    ReadyInk  = MakeColor(246, 244, 232);
    GoldCol   = MakeColor(224, 192, 118);

    // 1:1 Stock Killing Floor 1 brushed-steel Trader console (asymmetric Thick_border HeaderH=104, zero ridge overlap!)
    DrawClassicKFPanel(Tex, 1024, 1024, 104);

    // Left Header: Active Perk Emblem + bold distressed TRADER title cleanly inside top brushed-steel band
    TitleX = 34;
    if (ActiveTab >= 0 && ActiveTab < 7 && PerkIcons[ActiveTab] != None)
    {
        Tex.DrawTile(32, 24, 52, 52, 0, 0, PerkIcons[ActiveTab].USize, PerkIcons[ActiveTab].VSize, PerkIcons[ActiveTab], ReadyInk);
        TitleX = 94;
    }
    else if (ActiveTab == 8)
    {
        DrawStarIcon(Tex, 56, 50, 20, GoldCol);
        TitleX = 94;
    }
    DrawFittedText(Tex, TitleX, 14, 412 - TitleX, 46, "TRADER", KFTitleFont, Crimson);
    DrawFittedText(Tex, TitleX, 58, 412 - TitleX, 32, TabTitleAt(ActiveTab), KFSubFont, ReadyInk);

    // Right Header: Recessed KF1 Dosh (£) + Weight + 15-block KFWeightBar cleanly framed with ZERO overlap!
    CurWt = int(DisplayedWeight);
    MaxWt = Max(1, int(DisplayedMaxWeight));
    HoverWt = 0;
    if (HoverRow >= 0 && HoverRow < 5 && RowHasWeapon[HoverRow] != 0 && HoverSubAction == 0)
        HoverWt = RowBuyWeight[HoverRow];

    DrawKFSectionBox(Tex, 424, 14, 570, 78);
    if (TraderDoshIcon != None)
        Tex.DrawTile(438, 30, 42, 42, 0, 0, TraderDoshIcon.USize, TraderDoshIcon.VSize, TraderDoshIcon, GoldCol);
    if (IsFreeHubMode())
        DrawFittedText(Tex, 486, 26, 134, 50, "FREE HUB", KFSubFont, GoldCol);
    else
        DrawFittedText(Tex, 486, 26, 134, 50, string(int(DisplayedCash)), KFSubFont, MakeColor(246, 78, 70));

    Tex.DrawTile(628, 22, 1, 62, 0, 0, 1, 1, White, MakeColor(92, 88, 82));
    if (TraderWeightIcon != None)
        Tex.DrawTile(642, 21, 24, 24, 0, 0, TraderWeightIcon.USize, TraderWeightIcon.VSize, TraderWeightIcon, ReadyInk);
    DrawFittedText(Tex, 672, 20, 306, 26, "CARRY WEIGHT:  " $ CurWt $ " / " $ MaxWt $ " BLOCKS", SmallFont, Parchment);
    DrawTraderWeightBar(Tex, 642, 54, CurWt, MaxWt, HoverWt);

    // Selected Item & Wave Status Strip (Y=110..146, Thin_border)
    DrawKFSectionBox(Tex, 32, 110, 960, 36);
    DrawFittedText(Tex, 48, 114, 460, 28, HeaderLine, SmallFont, ReadyInk);
    DrawFittedText(Tex, 514, 114, 462, 28, HighlightLine, SmallFont, GoldCol, False, True);

    // 10 Clickable Stock KF1 Perk Tabs (Y=152..210)
    for (I = 0; I < 10; I++)
    {
        TabX = 34 + I * 95;
        DrawKFTab(Tex, TabX, 152, 92, 58, ActiveTab == I, HoverTab == I);
        Ink = Parchment;
        IconTint = MakeColor(224, 220, 212);
        if (I == 8) Ink = GoldCol;
        else if (I == 9) Ink = ReadyInk;
        if (ActiveTab == I || HoverTab == I)
        {
            Ink = MakeColor(255, 255, 255);
            IconTint = MakeColor(255, 255, 255);
        }
        TabIcon = None;
        if (I < 7) TabIcon = PerkIcons[I];
        if (TabIcon != None)
        {
            Tex.DrawTile(TabX + 31, 155, 30, 30, 0, 0, TabIcon.USize, TabIcon.VSize, TabIcon, IconTint);
            DrawFittedText(Tex, TabX + 3, 185, 86, 18, TabLabelAt(I), TinyFont, Ink, True);
        }
        else if (I == 8)
        {
            DrawStarIcon(Tex, TabX + 46, 170, 14, GoldCol, False);
            DrawFittedText(Tex, TabX + 3, 185, 86, 18, "FAVS", TinyFont, Ink, True);
        }
        else
        {
            DrawFittedText(Tex, TabX + 3, 156, 86, 48, TabLabelAt(I), SmallFont, Ink, True);
        }
    }

    // Riveted Med_border Weapons Catalog Container (Y=216..676, HeaderH=36)
    DrawKFSectionBox(Tex, 32, 216, 960, 460, 36);
    if (ActiveTab == 9) CatalogTitle = "YOUR EQUIPPED ARSENAL  (CLICK TO SELL)";
    else if (ActiveTab == 8) CatalogTitle = "FAVOURITE WEAPONS";
    else CatalogTitle = "FOR SALE  -  " $ TabTitleAt(ActiveTab);
    DrawFittedText(Tex, 58, 220, 620, 28, CatalogTitle, SmallFont, GoldCol);
    DrawFittedText(Tex, 688, 220, 276, 28, "PRICE / WEIGHT   |   FAV", SmallFont, MutedInk, False, True);

    // 5 Chamfered KF1 Weapon Rows (Y=258..668, pitch 82px, height 74px)
    for (I = 0; I < 5; I++)
    {
        YPos = 258 + I * 82;
        Ink = ReadyInk;
        PriceInk = GoldCol;
        if (!StateRows[I].Enabled)
        {
            Ink = MutedInk;
            PriceInk = MutedInk;
        }
        if (RowHasWeapon[I] != 0)
        {
            if (RowHasSellBoth[I] != 0 || RowDualMeleeSub[I] != 0)
            {
                DrawKFItemBar(Tex, 48, YPos, 568, 74, HoverRow == I && HoverSubAction == 0, False, !StateRows[I].Enabled);
                if (HoverRow == I && HoverSubAction == 0) { Ink = MakeColor(255, 255, 255); PriceInk = MakeColor(255, 232, 168); }
                SplitPos = InStr(Rows[I], "   ");
                if (SplitPos > 0)
                {
                    DrawFittedText(Tex, 66, YPos + 2, 396, 70, Left(Rows[I], SplitPos), KFBodyFont, Ink);
                    DrawFittedText(Tex, 468, YPos + 2, 134, 70, Mid(Rows[I], SplitPos + 3), KFBodyFont, PriceInk, False, True);
                }
                else DrawFittedText(Tex, 66, YPos + 2, 536, 70, Rows[I], KFBodyFont, Ink);

                if (RowHasSellBoth[I] != 0)
                {
                    DrawKFButton(Tex, 624, YPos, 272, 74, HoverRow == I && HoverSubAction == 1, False, False, 1);
                    Ink = ReadyInk; if (HoverRow == I && HoverSubAction == 1) Ink = MakeColor(255, 255, 255);
                    if (IsFreeHubMode()) DrawFittedText(Tex, 636, YPos + 2, 248, 70, "REMOVE BOTH", TextFont, Ink, True);
                    else DrawFittedText(Tex, 636, YPos + 2, 248, 70, "SELL BOTH +" $ RowBothPrice[I], TextFont, Ink, True);
                }
                else if (RowDualMeleeSub[I] == 1)
                {
                    DrawKFButton(Tex, 624, YPos, 272, 74, HoverRow == I && HoverSubAction == 1, False, False, 1);
                    Ink = ReadyInk; if (HoverRow == I && HoverSubAction == 1) Ink = MakeColor(255, 255, 255);
                    if (IsFreeHubMode()) DrawFittedText(Tex, 636, YPos + 2, 248, 70, "+ DUAL FREE", TextFont, Ink, True);
                    else DrawFittedText(Tex, 636, YPos + 2, 248, 70, "+ BUY 2ND " $ RowDualMeleePrice[I], TextFont, Ink, True);
                }
                else if (RowDualMeleeSub[I] == 2)
                {
                    DrawKFButton(Tex, 624, YPos, 272, 74, HoverRow == I && HoverSubAction == 1, False, False, 3);
                    Ink = ReadyInk; if (HoverRow == I && HoverSubAction == 1) Ink = MakeColor(255, 255, 255);
                    if (IsFreeHubMode()) DrawFittedText(Tex, 636, YPos + 2, 248, 70, "REMOVE 2ND", TextFont, Ink, True);
                    else DrawFittedText(Tex, 636, YPos + 2, 248, 70, "SELL 2ND +" $ RowDualMeleePrice[I], TextFont, Ink, True);
                }
                else
                {
                    DrawKFButton(Tex, 624, YPos, 272, 74, False, False, True);
                    DrawFittedText(Tex, 636, YPos + 2, 248, 70, "+2ND (" $ RowDualMeleePrice[I] $ ")", SmallFont, MutedInk, True);
                }
            }
            else if (RowLocked[I] != 0)
            {
                DrawKFItemBar(Tex, 48, YPos, 848, 74, False, False, True);
                DrawFittedText(Tex, 66, YPos + 2, 668, 70, Rows[I], KFBodyFont, MutedInk);
                if (RowLocked[I] == 1 && NoDlcBadgeTex != None)
                {
                    Tex.DrawTile(746, YPos + 7, 132, 60, 0, 0, NoDlcBadgeTex.USize, NoDlcBadgeTex.VSize, NoDlcBadgeTex, MakeColor(255, 255, 255));
                }
                else
                {
                    DrawKFButton(Tex, 746, YPos + 12, 132, 50, False, False, True);
                    DrawFittedText(Tex, 752, YPos + 15, 120, 44, "LOCKED", SmallFont, MakeColor(196, 86, 82), True);
                }
            }
            else
            {
                DrawKFItemBar(Tex, 48, YPos, 848, 74, HoverRow == I && HoverSubAction == 0, False, !StateRows[I].Enabled);
                if (HoverRow == I && HoverSubAction == 0) { Ink = MakeColor(255, 255, 255); PriceInk = MakeColor(255, 232, 168); }
                SplitPos = InStr(Rows[I], "   ");
                if (SplitPos > 0)
                {
                    DrawFittedText(Tex, 66, YPos + 2, 616, 70, Left(Rows[I], SplitPos), KFBodyFont, Ink);
                    DrawFittedText(Tex, 688, YPos + 2, 192, 70, Mid(Rows[I], SplitPos + 3), KFBodyFont, PriceInk, False, True);
                }
                else DrawFittedText(Tex, 66, YPos + 2, 812, 70, Rows[I], KFBodyFont, Ink);
            }

            // Clickable Favourite Star tile
            DrawKFTab(Tex, 904, YPos, 72, 74, RowIsFav[I] != 0, HoverRow == I && HoverSubAction == 2);
            StarCol = MutedInk;
            if (RowIsFav[I] != 0) StarCol = GoldCol;
            if (HoverRow == I && HoverSubAction == 2) StarCol = MakeColor(255, 255, 255);
            DrawStarIcon(Tex, 940, YPos + 37, 21, StarCol, RowIsFav[I] == 0);
        }
        else
        {
            DrawKFItemBar(Tex, 48, YPos, 928, 74, False, False, True);
            DrawFittedText(Tex, 66, YPos + 2, 892, 70, Rows[I], SmallFont, MutedInk, True);
        }
    }

    // Riveted Med_border Supplies & Gear Container (Y=684..898, HeaderH=32)
    DrawKFSectionBox(Tex, 32, 684, 960, 214, 32);
    DrawFittedText(Tex, 58, 686, 908, 26, "AMMO, BODY ARMOR & MEDICAL SUPPLIES", SmallFont, GoldCol);

    // 3 Stock-Icon Supply Rows (Rows 5..7: Y=720..892, pitch 57px, height 51px)
    for (I = 5; I < 8; I++)
    {
        YPos = 720 + (I - 5) * 57;
        Ink = ReadyInk;
        PriceInk = GoldCol;
        if (!StateRows[I].Enabled)
        {
            Ink = MutedInk;
            PriceInk = MutedInk;
        }
        DrawKFItemBar(Tex, 48, YPos, 928, 51, HoverRow == I, False, !StateRows[I].Enabled);
        if (HoverRow == I) { Ink = MakeColor(255, 255, 255); PriceInk = MakeColor(255, 232, 168); }

        SupplyTex = None;
        if (I == 5) SupplyTex = TraderDoshIcon;
        else if (I == 6) SupplyTex = TraderArmorIcon;
        else if (I == 7) SupplyTex = TraderHealthIcon;
        SupplyIconX = 64;
        if (SupplyTex != None)
        {
            Tex.DrawTile(62, YPos + 10, 30, 30, 0, 0, SupplyTex.USize, SupplyTex.VSize, SupplyTex, Ink);
            SupplyIconX = 104;
        }

        SplitPos = InStr(Rows[I], "   ");
        if (SplitPos > 0)
        {
            DrawFittedText(Tex, SupplyIconX, YPos + 2, 646 - (SupplyIconX - 64), 47, Left(Rows[I], SplitPos), TextFont, Ink);
            DrawFittedText(Tex, 756, YPos + 2, 202, 47, Mid(Rows[I], SplitPos + 3), TextFont, PriceInk, False, True);
        }
        else
        {
            DrawFittedText(Tex, SupplyIconX, YPos + 2, 856 - (SupplyIconX - 64), 47, Rows[I], TextFont, Ink);
        }
    }

    // Bottom Action Bar (Y=910..990): 3 native KF1 buttons (< PREV PAGE | PAGE X/Y > | EXIT TRADER)
    YPos = 910;
    DrawKFButton(Tex, 32, YPos, 308, 80, HoverRow == 8 && BottomSubButton == 0);
    Ink = ReadyInk; if (HoverRow == 8 && BottomSubButton == 0) Ink = MakeColor(255, 255, 255);
    DrawFittedText(Tex, 46, YPos + 4, 280, 72, "< PREV PAGE", KFSubFont, Ink, True);

    DrawKFButton(Tex, 354, YPos, 316, 80, HoverRow == 8 && BottomSubButton == 1);
    Ink = ReadyInk; if (HoverRow == 8 && BottomSubButton == 1) Ink = MakeColor(255, 255, 255);
    DrawFittedText(Tex, 368, YPos + 4, 288, 72, "PAGE " $ (PageIndex + 1) $ "/" $ TotalPages() $ " >", KFSubFont, Ink, True);

    DrawKFButton(Tex, 684, YPos, 308, 80, HoverRow == 8 && BottomSubButton == 2, False, False, 1);
    Ink = ReadyInk; if (HoverRow == 8 && BottomSubButton == 2) Ink = MakeColor(255, 255, 255);
    DrawFittedText(Tex, 698, YPos + 4, 280, 72, "EXIT TRADER", KFSubFont, Ink, True);
}

simulated function Destroyed()
{
    local int I;
    CloseShop();
    Catalog.Length = 0;
    if (PointerBeam != None) { PointerBeam.Skins[0] = None; PointerBeam.Destroy(); PointerBeam = None; }
    if (PointerDot != None) { PointerDot.Skins[0] = None; PointerDot.Destroy(); PointerDot = None; }
    if (PreviewScreen != None) { PreviewScreen.Skins[0] = None; PreviewScreen.Destroy(); PreviewScreen = None; }
    if (PreviewMat != None) { PreviewMat.Material = None; PreviewMat = None; }
    if (BeamMaterial != None) { BeamMaterial.Material = None; BeamMaterial = None; }
    BeamColor = None; DotColor = None;
    StarFilledTex = None; StarOutlineTex = None; NoDlcBadgeTex = None;
    for (I = 0; I < 4; I++) TVStaticFrames[I] = None;
    for (I = 0; I < 8; I++)
        if (RackProps[I] != None) { RackProps[I].Destroy(); RackProps[I] = None; }
    for (I = 0; I < 7; I++) PerkIcons[I] = None;
    TraderDoshIcon = None; TraderWeightIcon = None; TraderArmorIcon = None; TraderHealthIcon = None;
    AmmoBoxMesh = None; VestMesh = None; MedkitMesh = None;
    Shop = None; Rules = None; Customer = None; PreviousGun = None;
    Super.Destroyed();
}
