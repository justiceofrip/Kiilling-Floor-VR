// Renders the player's actual Killing Floor 3D weapon pickup meshes directly on
// their VR body holster docks (hips, chest rig, shoulders) whenever a weapon is
// not currently held in-hand, with subtle tactile brush haptics on hand hover.
class KFVRHolsterProps extends Info;

var KFVRWeaponRig Rig;
var KFVRTraderProp Props[16];
var StaticMesh BoundMeshes[16];
var class<KFWeapon> BoundClasses[16];
var float BoundScales[16];
var int LastHoverIndex, LastOffhandHoverIndex;

// Interactive VR Rig / Holster Editor state (grab & drag any of the 8 body slots live!)
var KFVRHoloFrame EditMarkers[8];
var ConstantColor EditNormalColor, EditHoverColor, EditGrabColor;
var int EditHoverSlot, EditGrabSlot;
var bool bEditGrabLeft;
var Sound EditClickSound;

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
        SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.explosive.Frag_pickup", class'StaticMesh', True));
        if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.Frag_pickup", class'StaticMesh', True));
        if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_generic_sm.pickups.Frag_Pickup", class'StaticMesh', True));
        OutScale = 0.58;
    }
    if (SM == None && Syringe(W) != None)
    {
        SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.equipment.Syringe_pickup", class'StaticMesh', True));
        if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.Syringe_pickup", class'StaticMesh', True));
        OutScale = 0.64;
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
        // Pistol pickup meshes point muzzle along -X; +Pitch tips -X muzzle downward along the thigh!
        R.Yaw = (BodyRot.Yaw + 32768) & 65535;
        R.Pitch = 11500;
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
    for (I = 0; I < 8; I++)
        if (EditMarkers[I] != None) EditMarkers[I].bHidden = True;
    LastHoverIndex = -1;
    LastOffhandHoverIndex = -1;
    EditHoverSlot = -1;
    EditGrabSlot = -1;
}

function EnsureEditMarkers()
{
    local int I;
    if (EditNormalColor == None)
    {
        EditNormalColor = new(None) class'ConstantColor';
        EditNormalColor.Color.R = 48; EditNormalColor.Color.G = 195; EditNormalColor.Color.B = 240; EditNormalColor.Color.A = 255;
    }
    if (EditHoverColor == None)
    {
        EditHoverColor = new(None) class'ConstantColor';
        EditHoverColor.Color.R = 255; EditHoverColor.Color.G = 215; EditHoverColor.Color.B = 72; EditHoverColor.Color.A = 255;
    }
    if (EditGrabColor == None)
    {
        EditGrabColor = new(None) class'ConstantColor';
        EditGrabColor.Color.R = 64; EditGrabColor.Color.G = 240; EditGrabColor.Color.B = 128; EditGrabColor.Color.A = 255;
    }
    if (EditClickSound == None)
        EditClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    for (I = 0; I < 8; I++)
    {
        if (EditMarkers[I] == None || EditMarkers[I].bDeleteMe)
        {
            EditMarkers[I] = Spawn(class'KFVRHoloFrame', self);
            if (EditMarkers[I] != None)
            {
                EditMarkers[I].bUnlit = True;
                EditMarkers[I].bHidden = True;
            }
        }
    }
}

function UpdateRigEditor(KFVRWeaponRig R)
{
    local int S, HoverSlot;
    local float Units, BestD, D, GrabGrip;
    local vector LPos, RPos, ActivePos, DockPos, BodyOff;
    local rotator TorsoRot;
    local bool bLeftTracked, bRightTracked, bHoverLeft;

    EnsureEditMarkers();
    Units = R.Tracking.UnitsPerMetre;
    TorsoRot = R.GetTorsoRotation();
    bLeftTracked = (R.Tracking.Flags & 1) != 0;
    bRightTracked = (R.Tracking.Flags & 2) != 0;
    LPos = R.Tracking.LeftPosition;
    RPos = R.Tracking.RightPosition;

    if (EditGrabSlot >= 0 && EditGrabSlot < 8)
    {
        if (bEditGrabLeft) { ActivePos = LPos; GrabGrip = R.Tracking.LeftGrip; }
        else { ActivePos = RPos; GrabGrip = R.Tracking.RightGrip; }

        if ((bEditGrabLeft && !bLeftTracked) || (!bEditGrabLeft && !bRightTracked) || GrabGrip < 0.30)
        {
            if (EditClickSound != None && R.PC != None && R.PC.Pawn != None)
                R.PC.Pawn.PlaySound(EditClickSound, SLOT_Interact, 0.85, , 80.0);
            if (bEditGrabLeft) R.PulseLeft(0.28, 18);
            else R.PulseRight(0.28, 18);
            EditGrabSlot = -1;
        }
        else
        {
            // Live-drag holster slot in torso-local metres and persist straight into KFVRUser.ini!
            BodyOff = ((ActivePos - R.Tracking.HeadPosition) << TorsoRot) / Units;
            R.SetSlotOffset(EditGrabSlot, BodyOff);
        }
    }

    HoverSlot = -1;
    bHoverLeft = False;
    if (EditGrabSlot < 0)
    {
        BestD = 0.23 * Units;
        for (S = 0; S < 8; S++)
        {
            DockPos = R.DockPosition(S);
            if (bLeftTracked)
            {
                D = VSize(LPos - DockPos);
                if (D < BestD) { BestD = D; HoverSlot = S; bHoverLeft = True; }
            }
            if (bRightTracked)
            {
                D = VSize(RPos - DockPos);
                if (D < BestD) { BestD = D; HoverSlot = S; bHoverLeft = False; }
            }
        }
        if (HoverSlot != EditHoverSlot && HoverSlot >= 0)
        {
            if (bHoverLeft) R.PulseLeft(0.14, 10);
            else R.PulseRight(0.14, 10);
        }
        EditHoverSlot = HoverSlot;

        if (HoverSlot >= 0)
        {
            if (bHoverLeft && R.Tracking.LeftGrip > 0.65)
            {
                EditGrabSlot = HoverSlot;
                bEditGrabLeft = True;
                R.PulseLeft(0.32, 20);
            }
            else if (!bHoverLeft && R.Tracking.RightGrip > 0.65)
            {
                EditGrabSlot = HoverSlot;
                bEditGrabLeft = False;
                R.PulseRight(0.32, 20);
            }
        }
    }

    // Render glowing 3D anchor plates at all 8 slots so empty holsters & mag pouch are easy to grab too
    for (S = 0; S < 8; S++)
    {
        if (EditMarkers[S] == None) continue;
        DockPos = R.DockPosition(S);
        EditMarkers[S].SetLocation(DockPos);
        EditMarkers[S].SetRotation(TorsoRot);
        if (S == EditGrabSlot)
        {
            EditMarkers[S].Skins[0] = EditGrabColor;
            EditMarkers[S].SetDrawScale(Units * 0.085 / 100.0);
        }
        else if (S == EditHoverSlot)
        {
            EditMarkers[S].Skins[0] = EditHoverColor;
            EditMarkers[S].SetDrawScale(Units * 0.080 / 100.0);
        }
        else
        {
            EditMarkers[S].Skins[0] = EditNormalColor;
            EditMarkers[S].SetDrawScale(Units * 0.062 / 100.0);
        }
        EditMarkers[S].SetDrawScale3D(vect(1.0, 1.0, 1.4));
        EditMarkers[S].bHidden = False;
    }
}

function UpdateHolsters(KFVRWeaponRig R)
{
    local int I, Slot, HoverIdx, OffHoverIdx;
    local int SlotUsed[8];
    local StaticMesh SM;
    local float Sc, Units, D, BestD, BestOffD;
    local vector DockPos, HandPos, OffPos, BX, BY, BZ;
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
    OffPos = R.OffhandPosition();
    HoverIdx = -1;
    OffHoverIdx = -1;
    BestD = 0.22 * Units;
    BestOffD = 0.19 * Units;

    if (R.bRigEditMode)
    {
        UpdateRigEditor(R);
    }
    else
    {
        EditHoverSlot = -1; EditGrabSlot = -1;
        for (I = 0; I < 8; I++)
            if (EditMarkers[I] != None) EditMarkers[I].bHidden = True;
    }

    // Identify which holstered weapon the dominant hand is hovering closest to
    if (R.DominantTracked())
    {
        BestD = 0.28 * Units;
        for (I = 0; I < R.InventoryCount; I++)
        {
            bHeld = (I == R.ActiveIndex && !R.bHolstered);
            if (bHeld || R.InventoryWeapons[I] == None || R.InventoryVisualFailed[I] != 0) continue;
            if (R.OffhandTools != None && R.OffhandTools.IsHoldingWeapon(R.InventoryWeapons[I])) continue;
            D = VSize(HandPos - R.DockPosition(R.InventorySlots[I]));
            if (R.InventorySlots[I] == 2 || R.InventorySlots[I] == 3)
            {
                if (D < 0.27 * Units && D < BestD) { BestD = D; HoverIdx = I; }
            }
            else if (D < 0.22 * Units && D < BestD) { BestD = D; HoverIdx = I; }
        }
    }

    // Identify offhand hover over quick-grab chest Syringe (Slot 4) or Frag Grenade (Slot 6)
    if (R.OffhandTracked() && (R.OffhandTools == None || !R.OffhandTools.IsHolding()))
    {
        for (I = 0; I < R.InventoryCount; I++)
        {
            W = R.InventoryWeapons[I];
            bHeld = (I == R.ActiveIndex && !R.bHolstered);
            if (bHeld || W == None) continue;
            if (Syringe(W) == None && !(W.Class == class'Frag' && W.AmmoAmount(0) > 0)) continue;
            D = VSize(OffPos - R.DockPosition(R.InventorySlots[I]));
            if (D < BestOffD) { BestOffD = D; OffHoverIdx = I; }
        }
    }

    if (HoverIdx != LastHoverIndex && HoverIdx >= 0)
    {
        if (R.bCfgLeftHanded) R.PulseLeft(0.11, 10);
        else R.PulseRight(0.11, 10);
    }
    LastHoverIndex = HoverIdx;

    if (OffHoverIdx != LastOffhandHoverIndex && OffHoverIdx >= 0)
    {
        if (R.bCfgLeftHanded) R.PulseRight(0.12, 10);
        else R.PulseLeft(0.12, 10);
    }
    LastOffhandHoverIndex = OffHoverIdx;

    for (I = 0; I < 16; I++)
    {
        if (I >= R.InventoryCount || R.InventoryWeapons[I] == None || R.InventoryWeapons[I].Owner != R.PC.Pawn)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }

        W = R.InventoryWeapons[I];
        bHeld = (!R.bRigEditMode && I == R.ActiveIndex && !R.bHolstered)
            || (R.OffhandTools != None && R.OffhandTools.IsHoldingWeapon(W))
            || (!R.bRigEditMode && W.Class == class'Frag' && W.AmmoAmount(0) <= 0);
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

        if (BoundMeshes[I] != SM || BoundClasses[I] != W.Class)
        {
            Props[I].SetupMesh(SM, Sc);
            if (W.PickupClass != None && W.PickupClass.default.Skins.Length > 0)
                Props[I].ApplySkins(W.PickupClass.default.Skins);
            BoundMeshes[I] = SM;
            BoundClasses[I] = W.Class;
            BoundScales[I] = Sc;
        }

        DockPos = R.DockPosition(Slot);
        if (SlotUsed[Slot] > 0)
            DockPos += BZ * (0.045 * Units * float(SlotUsed[Slot]));
        SlotUsed[Slot]++;

        DockRot = HolsterRotationFor(Slot, R.GetTorsoRotation(), R.bCfgLeftHanded);
        Props[I].SetLocation(DockPos);
        Props[I].SetRotation(DockRot);
        if (I == HoverIdx || I == OffHoverIdx)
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
    for (I = 0; I < 8; I++)
        if (EditMarkers[I] != None) { EditMarkers[I].Skins[0] = None; EditMarkers[I].Destroy(); EditMarkers[I] = None; }
    EditNormalColor = None; EditHoverColor = None; EditGrabColor = None;
    Super.Destroyed();
}

defaultproperties
{
    LastHoverIndex=-1
    LastOffhandHoverIndex=-1
    EditHoverSlot=-1
    EditGrabSlot=-1
    RemoteRole=ROLE_None
}
