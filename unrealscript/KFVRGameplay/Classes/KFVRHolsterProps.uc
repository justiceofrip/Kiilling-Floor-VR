// Renders the player's actual Killing Floor 3D weapon pickup meshes directly on
// their VR body holster docks (hips, chest rig, shoulders) whenever a weapon is
// not currently held in-hand, with subtle tactile brush haptics on hand hover.
class KFVRHolsterProps extends Info;

var KFVRWeaponRig Rig;
var KFVRTraderProp Props[16];
var StaticMesh BoundMeshes[16];
var float BoundScales[16];
var int LastHoverIndex;

static function StaticMesh PickupMeshFor(KFWeapon W, out float OutScale)
{
    local StaticMesh SM;
    OutScale = 0.56;
    if (W == None) return None;
    if (W.PickupClass != None)
    {
        SM = W.PickupClass.default.StaticMesh;
        if (W.PickupClass.default.DrawScale > 0.05)
            OutScale = FClamp(W.PickupClass.default.DrawScale * 0.56, 0.22, 0.78);
    }
    if (SM == None && W.Class == class'Frag')
    {
        SM = StaticMesh(DynamicLoadObject("KF_generic_sm.pickups.Frag_Pickup", class'StaticMesh', True));
        OutScale = 0.58;
    }
    return SM;
}

static function rotator HolsterRotationFor(int Slot, rotator BodyRot, bool bLeftHanded)
{
    local rotator R;
    local float Mirror;
    Mirror = 1.0;
    if (bLeftHanded) Mirror = -1.0;
    R.Yaw = BodyRot.Yaw;
    R.Pitch = 0;
    R.Roll = 0;

    if (Slot == 0 || Slot == 1)
    {
        // Hip sidearms angled muzzle-down along the thigh
        R.Pitch = -11500;
        R.Roll = int(2048.0 * Mirror);
    }
    else if (Slot == 2 || Slot == 3)
    {
        // Primary rifle/shotgun & melee slung diagonally across shoulder/chest
        R.Yaw = (BodyRot.Yaw + int(16384.0 * Mirror)) & 65535;
        R.Pitch = -9200;
        R.Roll = int(4096.0 * Mirror);
    }
    else if (Slot == 4 || Slot == 5)
    {
        // Chest gadgets (Syringe / Welder) tucked flat & angled down on chest vest
        R.Yaw = (BodyRot.Yaw + int(16384.0 * Mirror)) & 65535;
        R.Pitch = -11000;
    }
    else
    {
        // Slot 6: Frag grenade hanging upright on waist/chest rig
        R.Pitch = 0;
    }
    return R;
}

function HideAll()
{
    local int I;
    for (I = 0; I < 16; I++)
        if (Props[I] != None) Props[I].bHidden = True;
    LastHoverIndex = -1;
}

function UpdateHolsters(KFVRWeaponRig R)
{
    local int I, Slot, HoverIdx;
    local int SlotUsed[8];
    local StaticMesh SM;
    local float Sc, Units, D, BestD;
    local vector DockPos, HandPos, BX, BY, BZ;
    local rotator DockRot;
    local KFWeapon W;
    local bool bHeld;

    Rig = R;
    if (R == None || !R.bTracking || R.PC == None || R.PC.Pawn == None || R.PC.Pawn.Health <= 0
        || (R.Trader != None && R.Trader.bOpen) || (R.VRMenu != None && R.VRMenu.bOpen))
    {
        HideAll();
        return;
    }

    Units = R.Tracking.UnitsPerMetre;
    DockRot = R.GetTorsoRotation();
    GetAxes(DockRot, BX, BY, BZ);
    HandPos = R.DominantHandPosition();
    HoverIdx = -1;
    BestD = 0.22 * Units;

    // Identify which holstered weapon the dominant hand is hovering closest to
    if (R.DominantTracked())
    {
        for (I = 0; I < R.InventoryCount; I++)
        {
            bHeld = (I == R.ActiveIndex && !R.bHolstered);
            if (bHeld || R.InventoryWeapons[I] == None || R.InventoryVisualFailed[I] != 0) continue;
            D = VSize(HandPos - R.DockPosition(R.InventorySlots[I]));
            if (D < BestD) { BestD = D; HoverIdx = I; }
        }
    }

    if (HoverIdx != LastHoverIndex && HoverIdx >= 0)
    {
        if (R.bCfgLeftHanded) R.PulseLeft(0.11, 10);
        else R.PulseRight(0.11, 10);
    }
    LastHoverIndex = HoverIdx;

    for (I = 0; I < 16; I++)
    {
        if (I >= R.InventoryCount || R.InventoryWeapons[I] == None || R.InventoryWeapons[I].Owner != R.PC.Pawn)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }

        W = R.InventoryWeapons[I];
        bHeld = (I == R.ActiveIndex && !R.bHolstered);
        if (bHeld)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }

        // Only render up to 2 visibly fanned items per slot to prevent clutter/Z-fighting
        Slot = Clamp(R.InventorySlots[I], 0, 7);
        if (SlotUsed[Slot] >= 2)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }

        SM = PickupMeshFor(W, Sc);
        if (SM == None)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }

        if (Props[I] == None)
            Props[I] = Spawn(class'KFVRTraderProp', self);
        if (Props[I] == None) continue;

        if (BoundMeshes[I] != SM)
        {
            Props[I].SetupMesh(SM, Sc);
            BoundMeshes[I] = SM;
            BoundScales[I] = Sc;
        }

        DockPos = R.DockPosition(Slot);
        if (SlotUsed[Slot] > 0)
            DockPos += BZ * (0.045 * Units * float(SlotUsed[Slot]));
        SlotUsed[Slot]++;

        DockRot = HolsterRotationFor(Slot, R.GetTorsoRotation(), R.bCfgLeftHanded);
        Props[I].SetLocation(DockPos);
        Props[I].SetRotation(DockRot);
        if (I == HoverIdx)
        {
            Props[I].SetDrawScale(BoundScales[I] * 1.15);
            Props[I].AmbientGlow = 110;
        }
        else
        {
            Props[I].SetDrawScale(BoundScales[I]);
            Props[I].AmbientGlow = 28;
        }
        Props[I].bHidden = False;
    }
}

function Destroyed()
{
    local int I;
    for (I = 0; I < 16; I++)
        if (Props[I] != None) { Props[I].Destroy(); Props[I] = None; }
    Super.Destroyed();
}

defaultproperties
{
    LastHoverIndex=-1
    RemoteRole=ROLE_None
}
