// Physical 3D VR Trader Gun Rack + Info Board.
// Spawns actual rotating 3D KF1 weapon pickup meshes + Ammo Crate + Kevlar Vest
// + First Aid Kit right in front of you: reach out and grab/squeeze to buy/sell,
// or point + trigger as a backup. Dynamically lists ALL buyable KFLevelRules weapons.
class KFVRTraderPanel extends KFVRStatusDisplay;

var ShopVolume Shop;
var KFLevelRules Rules;
var KFHumanPawn Customer;
var KFWeapon PreviousGun;
var int DualAmmoTransfers, GrenadeFills, TransferredTotal, TransferredLoaded;
var bool bOpen, bSelectArmed, bSelectPrevious, bCloseArmed, bClosePrevious, bWasHolstered;
var int HoverRow, LastHoverRow, OpenCount, CloseCount, ActionCount, BuyCount, SellCount, AmmoCount, ArmorCount, HealCount, RejectedCount;
var float CursorU, CursorV, DisplayedCash, DisplayedWeight, DisplayedMaxWeight;
struct RowState { var bool Enabled; };
var RowState StateRows[9];
var string Rows[9], HeaderLine, HighlightLine;
var array<class<KFWeapon> > Catalog;
var int PageIndex;
var int LastAction;
var float CashBefore, CashAfter, LastPrice;
var int AmmoBefore, AmmoAfter;
var float LastSellValue;

// 3D physical rack props: 0..4 = 5 guns on current page, 5 = Ammo Box, 6 = Vest, 7 = Medkit
var KFVRTraderProp RackProps[8];
var StaticMesh AmmoBoxMesh, VestMesh, MedkitMesh;
var vector RackAnchor;
var rotator RackRot;

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(1024, 1024); SetDrawScale3D(vect(1, 1, 2));
    AmmoBoxMesh = StaticMesh(DynamicLoadObject("kf_generic_sm.pickups.Metal_Ammo_Box", class'StaticMesh', True));
    VestMesh = StaticMesh(DynamicLoadObject("KillingFloorStatics.Vest", class'StaticMesh', True));
    MedkitMesh = StaticMesh(DynamicLoadObject("KillingFloorStatics.FirstAidKit", class'StaticMesh', True));
    HoverRow = -1; LastHoverRow = -1; PageIndex = 0;
    return True;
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

function BuildCatalog()
{
    if (Catalog.Length > 0) return;
    if (Rules == None) foreach DynamicActors(class'KFLevelRules', Rules) break;
    if (Rules != None)
    {
        AddCategory(Rules.ShrpItemForSale);
        AddCategory(Rules.CommItemForSale);
        AddCategory(Rules.SuppItemForSale);
        AddCategory(Rules.MediItemForSale);
        AddCategory(Rules.BersItemForSale);
        AddCategory(Rules.FireItemForSale);
        AddCategory(Rules.DemoItemForSale);
        AddCategory(Rules.NeutItemForSale);
    }
    if (Catalog.Length == 0)
    {
        Catalog[0] = class'Deagle'; Catalog[1] = class'Bullpup'; Catalog[2] = class'Dualies';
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
            RackProps[I].SetupMesh(SM, 0.36);
        }
        else if (I == 5) RackProps[I].SetupMesh(AmmoBoxMesh, 0.32);
        else if (I == 6) RackProps[I].SetupMesh(VestMesh, 0.28);
        else if (I == 7) RackProps[I].SetupMesh(MedkitMesh, 0.34);
    }
}

function HideRackProps()
{
    local int I;
    for (I = 0; I < 8; I++)
        if (RackProps[I] != None && !RackProps[I].bDeleteMe) RackProps[I].bHidden = True;
}

function vector PropSlotPosition(int Slot)
{
    local vector Fwd, Right, Up;
    local float U, XOff, YOff, ZOff;
    if (Rig == None) return RackAnchor;
    U = Rig.Tracking.UnitsPerMetre;
    GetAxes(RackRot, Fwd, Right, Up);
    if (Slot < 5)
    {
        // Top physical weapon shelf: 5 guns laid out left-to-right at chest/eye reach!
        XOff = 0.0;
        YOff = (float(Slot) - 2.0) * 0.24 * U;
        ZOff = 0.06 * U;
    }
    else
    {
        // Bottom utility shelf: Ammo Crate (5), Kevlar Vest (6), First Aid Kit (7)
        XOff = -0.04 * U;
        YOff = (float(Slot - 5) - 1.0) * 0.26 * U;
        ZOff = -0.22 * U;
    }
    return RackAnchor + Fwd * XOff + Right * YOff + Up * ZOff;
}

function bool Eligible()
{
    local ShopVolume S;
    if (Rig == None || Rig.PC == None || Customer == None || Rig.PC.Pawn != Customer || Customer.Health <= 0 || Shop == None
        || !Shop.bCurrentlyOpen || Shop.bAlwaysClosed || Level.NetMode == NM_DedicatedServer || !Customer.CanBuyNow()) return False;
    foreach Customer.TouchingActors(class'ShopVolume', S) if (S == Shop) return True;
    return False;
}

function bool OpenShop(ShopVolume S)
{
    local vector X, Y, Z;
    if (Rig == None || Rig.PC == None || Rig.Tracking.UnitsPerMetre < 1.0) return False;
    Customer = KFHumanPawn(Rig.PC.Pawn); Shop = S;
    if (!Eligible()) return False;
    BuildCatalog();
    PreviousGun = Rig.Gun; bWasHolstered = Rig.bHolstered; Rig.ParkForTrader();
    RackRot = Rig.GetViewForwardRotation();
    GetAxes(RackRot, X, Y, Z);
    // Physical 3D gun rack floats right in arm's reach (0.64m forward); info board sits cleanly behind it (1.05m).
    RackAnchor = Rig.Tracking.HeadPosition + (X * 0.64 - Z * 0.16) * Rig.Tracking.UnitsPerMetre;
    SetLocation(Rig.Tracking.HeadPosition + (X * 1.08 - Z * 0.04) * Rig.Tracking.UnitsPerMetre);
    SetRotation(OrthoRotation(-X, -Y, Z)); SetDrawScale(Rig.Tracking.UnitsPerMetre * 0.92 / 100.0);
    bOpen = True; bHidden = False; bSelectArmed = False; bCloseArmed = False; bSelectPrevious = False; bClosePrevious = False;
    OpenCount++; HoverRow = -1; LastHoverRow = -1; PreviousText = "";
    RefreshRackMeshes();
    if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.18, 18);
    else Rig.PulseRight(0.18, 18);
    return True;
}

function CloseShop()
{
    if (!bOpen) return;
    bOpen = False; bHidden = True; CloseCount++; HoverRow = -1; LastHoverRow = -1;
    bSelectArmed = False; bCloseArmed = False;
    HideRackProps();
    if (Rig != None)
    {
        Rig.RestoreTraderWeapon(PreviousGun);
        Rig.bHolstered = bWasHolstered;
        Rig.bTriggerArmed = False;
        Rig.bUseArmed = False;
        Rig.bUsePrevious = True;
        Rig.bGripArmed = False;
        Rig.bGripPrevious = True;
        Rig.bReloadArmed = False;
        Rig.bReloadPrevious = True;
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
    if (Customer == None) return None;
    return Customer.GetVeteran();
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

function Snapshot()
{
    local int I, Idx, Pages;
    local KFWeapon W;
    local class<KFWeapon> Kind;
    local class<KFWeaponPickup> P;
    local float Price;
    local string Combined;
    if (Customer == None || Customer.PlayerReplicationInfo == None || Surface == None) return;
    DisplayedCash = Customer.PlayerReplicationInfo.Score; DisplayedWeight = Customer.CurrentWeight; DisplayedMaxWeight = Customer.MaxCarryWeight;
    Pages = TotalPages();
    PageIndex = Clamp(PageIndex, 0, Pages - 1);
    HeaderLine = "CASH " $ int(DisplayedCash) $ "  LOAD " $ int(DisplayedWeight) $ "/" $ int(DisplayedMaxWeight) $ "  RACK " $ (PageIndex + 1) $ "/" $ Pages;

    for (I = 0; I < 5; I++)
    {
        Idx = PageIndex * 5 + I;
        if (Idx >= Catalog.Length || Catalog[Idx] == None) { Rows[I] = ""; StateRows[I].Enabled = False; continue; }
        Kind = Catalog[Idx];
        W = Owned(Kind);
        if (W != None)
        { Rows[I] = "SELL " $ W.ItemName $ "   +" $ int(SalePrice(W)); StateRows[I].Enabled = !W.bKFNeverThrow; }
        else
        {
            Price = WeaponPrice(Kind); Rows[I] = "BUY " $ Kind.default.ItemName $ "   " $ int(Price);
            P = class<KFWeaponPickup>(Kind.default.PickupClass);
            StateRows[I].Enabled = P != None && DisplayedCash >= Price && Customer.CanCarry(P.default.Weight);
        }
    }
    Price = TotalAmmoPrice();
    Rows[5] = "AMMO CRATE (FILL ALL)   " $ int(Price);
    StateRows[5].Enabled = Price > 0 && DisplayedCash > 0;
    Price = ArmorPrice();
    Rows[6] = "KEVLAR VEST " $ int(Customer.ShieldStrength) $ "%   " $ int(Price);
    StateRows[6].Enabled = Customer.ShieldStrength < 100 && DisplayedCash > 0;
    Rows[7] = "FIRST AID KIT " $ Customer.Health $ "%   " $ class'FirstAidKit'.default.ItemCost;
    StateRows[7].Enabled = Customer.Health + Customer.healthToGive < 100 && DisplayedCash >= class'FirstAidKit'.default.ItemCost;
    if (Customer.healthToGive > 0) Rows[7] = "HEALING   " $ Customer.Health $ "%";
    Rows[8] = "NEXT GUN RACK (" $ ((PageIndex + 1) % Pages + 1) $ "/" $ Pages $ ")";
    StateRows[8].Enabled = Pages > 1;

    if (HoverRow >= 0 && HoverRow < 9) HighlightLine = ">> " $ Rows[HoverRow] $ " <<";
    else HighlightLine = "REACH & GRAB 3D GUNS / AMMO / VEST  |  X: NEXT RACK";

    Combined = HeaderLine $ "|" $ HighlightLine $ "|" $ HoverRow $ "|" $ int(CursorU * 1024) $ "|" $ int(CursorV * 1024);
    for (I = 0; I < 9; I++) Combined = Combined $ "|" $ Rows[I] $ StateRows[I].Enabled;
    if (Combined != PreviousText) { PreviousText = Combined; Surface.Revision++; TextureUpdates++; }
}

function SellTracked(KFWeapon W)
{
    local KFVRTrackedDualies D;
    local KFWeapon Remaining;
    local int Total, Loaded;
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
    if (Customer == None || Rig == None) return;
    for (I = Customer.Inventory; I != None; I = I.Inventory)
    {
        W = KFWeapon(I);
        if (W == None || W.AmmoClass[0] == None || FillPrice(W) <= 0) continue;
        Customer.ServerBuyAmmo(W.AmmoClass[0], False);
        AmmoCount++;
        if (KFVRTrackedDualies(W) != None) KFVRTrackedDualies(W).EnsureFeed();
    }
    for (K = 0; K < Rig.InventoryCount; K++) if (Rig.InventoryManuals[K] != None) Rig.InventoryManuals[K].Reconcile();
}

function ExecuteRow(int Row)
{
    local KFWeapon W;
    local class<KFWeapon> Kind;
    local class<KFWeaponPickup> P;
    local int Idx;
    if (!Eligible() || Customer.PlayerReplicationInfo == None || Row < 0 || Row > 8) { RejectedCount++; return; }
    Snapshot();
    if (!StateRows[Row].Enabled) { RejectedCount++; return; }
    LastAction = Row; CashBefore = Customer.PlayerReplicationInfo.Score;
    if (Row < 5)
    {
        Idx = PageIndex * 5 + Row;
        if (Idx >= Catalog.Length || Catalog[Idx] == None) return;
        Kind = Catalog[Idx];
        W = Owned(Kind);
        if (W != None) { LastSellValue = W.SellValue; LastPrice = SalePrice(W); SellTracked(W); SellCount++; }
        else
        {
            P = class<KFWeaponPickup>(Kind.default.PickupClass);
            if (P == None) return;
            LastPrice = WeaponPrice(Kind);
            Customer.ServerBuyWeapon(Kind, P.default.Weight);
            BuyCount++;
        }
    }
    else if (Row == 5) { LastPrice = TotalAmmoPrice(); FillAllAmmo(); }
    else if (Row == 6) { LastPrice = ArmorPrice(); Customer.ServerBuyKevlar(); ArmorCount++; }
    else if (Row == 7) { LastPrice = class'FirstAidKit'.default.ItemCost; Customer.ServerBuyFirstAid(); HealCount++; }
    else if (Row == 8) { PageIndex = (PageIndex + 1) % TotalPages(); RefreshRackMeshes(); }
    CashAfter = Customer.PlayerReplicationInfo.Score; ActionCount++;
    if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.28, 22);
    else Rig.PulseRight(0.28, 22);
}

simulated function UpdateDisplay()
{
    local vector Front, Right, Up, Ray, Hit, NormalHit, Origin, SlotPos;
    local float Den, T, U, V, BestDist, D, GrabRadius;
    local bool Down, CloseDown, PageDown;
    local int I, HandHover;

    if (!bOpen) { bHidden = True; HideRackProps(); return; }
    if (Rig == None || Surface == None || !Eligible() || !Rig.bTracking
        || Rig.Tracking.UnitsPerMetre < 1.0 || Level.TimeSeconds - Rig.LastInputTime > 0.1)
    { CloseShop(); return; }

    HoverRow = -1; CursorU = -1; CursorV = -1;
    GrabRadius = 0.17 * Rig.Tracking.UnitsPerMetre;
    BestDist = GrabRadius;
    HandHover = -1;

    // 1. Primary VR interaction: physically reach out and touch/grab any 3D weapon or utility prop!
    for (I = 0; I < 8; I++)
    {
        SlotPos = PropSlotPosition(I);
        if ((Rig.Tracking.Flags & 2) != 0)
        {
            D = VSize(Rig.Tracking.RightPosition - SlotPos);
            if (D < BestDist) { BestDist = D; HandHover = I; }
        }
        if ((Rig.Tracking.Flags & 1) != 0)
        {
            D = VSize(Rig.Tracking.LeftPosition - SlotPos);
            if (D < BestDist) { BestDist = D; HandHover = I; }
        }
    }
    if (HandHover >= 0) HoverRow = HandHover;

    // 2. Fallback pointer interaction from dominant hand if standing back from the rack
    if (HoverRow < 0 && Rig.DominantTracked())
    {
        GetAxes(Rotation, Front, Right, Up);
        Origin = Rig.DominantHandPosition();
        Ray = vector(Rig.DominantHandRotation());
        Den = Ray dot Front;
        if (Den < -0.01 && Customer.Trace(Hit, NormalHit, Origin, Rig.Tracking.HeadPosition, True) == None)
        {
            T = ((Location - Origin) dot Front) / Den;
            if (T > 0 && T < 2.5 * Rig.Tracking.UnitsPerMetre)
            {
                Hit = Origin + Ray * T;
                U = 0.5 - ((Hit - Location) dot Right) / (0.92 * Rig.Tracking.UnitsPerMetre);
                V = 0.5 - ((Hit - Location) dot Up) / (0.92 * Rig.Tracking.UnitsPerMetre);
                if (U >= 0 && U <= 1 && V >= 0 && V <= 1 && Customer.Trace(Origin, NormalHit, Hit, Rig.DominantHandPosition(), True) == None)
                {
                    CursorU = U; CursorV = V;
                    if (U >= 0.04 && U <= 0.96 && V * 1024 >= 210 && V * 1024 < 930 && int(V * 1024 - 210) % 80 < 68)
                        HoverRow = int((V * 1024 - 210) / 80);
                }
            }
        }
    }

    if (HoverRow != LastHoverRow && HoverRow >= 0)
    {
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.12, 10);
        else Rig.PulseRight(0.12, 10);
    }
    LastHoverRow = HoverRow;

    Snapshot();
    for (I = 0; I < 8; I++)
        if (RackProps[I] != None && !RackProps[I].bDeleteMe)
            RackProps[I].UpdateProp(PropSlotPosition(I), RackRot, 0.016, HoverRow == I, StateRows[I].Enabled);

    // Grab (Grip or Trigger) buys/sells/uses the highlighted 3D prop; Left X flips to next gun rack; A/B closes.
    Down = (Rig.DominantTrigger() > 0.75 || Rig.DominantGrip() > 0.75 || (HandHover >= 0 && (Rig.OffhandGrip() > 0.75 || Rig.OffhandTrigger() > 0.75)));
    CloseDown = (Rig.Tracking.Flags & 8) != 0 || (Rig.Tracking.Flags & 32) != 0;
    PageDown = (Rig.Tracking.Flags & 4) != 0;
    if (!Down) bSelectArmed = True;
    if (!CloseDown) bCloseArmed = True;

    if (bCloseArmed && CloseDown && !bClosePrevious) CloseShop();
    else if (PageDown && !bSelectPrevious && bSelectArmed) { ExecuteRow(8); bSelectArmed = False; }
    else if (bSelectArmed && Down && !bSelectPrevious && HoverRow >= 0) { ExecuteRow(HoverRow); bSelectArmed = False; }
    bSelectPrevious = Down || PageDown; bClosePrevious = CloseDown;
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local int I, YPos, SplitPos;
    local color Ink, PriceInk, Fill, Accent, BorderRed;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;
    BorderRed = MakeColor(188, 26, 30);

    // Horzine Biotech Armory Console styling
    Tex.DrawTile(0, 0, 1024, 1024, 0, 0, 1, 1, White, MakeColor(10, 11, 14));
    Tex.DrawTile(0, 0, 1024, 188, 0, 0, 1, 1, White, MakeColor(18, 12, 14));
    Tex.DrawTile(0, 0, 1024, 8, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(0, 184, 1024, 4, 0, 0, 1, 1, White, MakeColor(125, 22, 26));
    Tex.DrawTile(0, 1016, 1024, 8, 0, 0, 1, 1, White, BorderRed);

    // Tactical corner L-brackets
    Tex.DrawTile(16, 18, 54, 4, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(16, 18, 4, 42, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(954, 18, 54, 4, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(1004, 18, 4, 42, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(16, 1002, 54, 4, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(16, 964, 4, 42, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(954, 1002, 54, 4, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(1004, 964, 4, 42, 0, 0, 1, 1, White, BorderRed);

    DrawFittedText(Tex, 44, 22, 936, 56, "TRADER ARMORY  (A/B: CLOSE)", TitleFont, MakeColor(238, 56, 58));
    DrawFittedText(Tex, 44, 86, 936, 40, HeaderLine, KFBodyFont, MakeColor(232, 236, 240));
    DrawFittedText(Tex, 44, 134, 936, 40, HighlightLine, TextFont, MakeColor(255, 224, 118));

    for (I = 0; I < 9; I++)
    {
        YPos = 210 + I * 80;
        Fill = MakeColor(22, 24, 29);
        Accent = MakeColor(118, 26, 30);
        Ink = MakeColor(232, 236, 240);
        PriceInk = MakeColor(255, 214, 118);
        if (!StateRows[I].Enabled)
        {
            Ink = MakeColor(106, 114, 124);
            PriceInk = MakeColor(106, 114, 124);
            Accent = MakeColor(58, 60, 68);
        }
        if (HoverRow == I)
        {
            Fill = MakeColor(146, 26, 30);
            Accent = MakeColor(255, 210, 110);
            Ink = MakeColor(255, 255, 255);
            PriceInk = MakeColor(255, 242, 168);
        }
        Tex.DrawTile(38, YPos - 2, 948, 72, 0, 0, 1, 1, White, MakeColor(52, 54, 62));
        Tex.DrawTile(40, YPos, 944, 68, 0, 0, 1, 1, White, Fill);
        Tex.DrawTile(40, YPos, 12, 68, 0, 0, 1, 1, White, Accent);
        SplitPos = InStr(Rows[I], "   ");
        if (SplitPos > 0)
        {
            DrawFittedText(Tex, 68, YPos, 692, 68, Left(Rows[I], SplitPos), KFBodyFont, Ink);
            DrawFittedText(Tex, 768, YPos, 194, 68, Mid(Rows[I], SplitPos + 3), KFBodyFont, PriceInk, False, True);
        }
        else
        {
            DrawFittedText(Tex, 68, YPos, 894, 68, Rows[I], KFBodyFont, Ink, I == 8);
        }
    }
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
    CloseShop();
    for (I = 0; I < 8; I++)
        if (RackProps[I] != None) { RackProps[I].Destroy(); RackProps[I] = None; }
    AmmoBoxMesh = None; VestMesh = None; MedkitMesh = None;
    Shop = None; Rules = None; Customer = None; PreviousGun = None;
    Super.Destroyed();
}
