// Renders the player's actual Killing Floor 3D weapon pickup meshes directly on
// their VR body holster docks (hips, chest rig, back/shoulders) whenever a weapon is
// not currently held in-hand, with subtle tactile brush haptics on hand hover and a
// live 3D Rig Editor that lets you drag AND resize grab-zone radii for all 8 slots.
class KFVRHolsterProps extends Info;
#exec STATICMESH IMPORT NAME=KFVRZoneSphere FILE=Models\KFVRZoneSphere.lwo

var KFVRWeaponRig Rig;
var KFVRTraderProp Props[16];
var StaticMesh BoundMeshes[16];
var class<KFWeapon> BoundClasses[16];
var float BoundScales[16];
var int LastHoverIndex, LastOffhandHoverIndex;

// Interactive VR Rig / Holster Editor state (drag position AND resize grab-zone radii for all 8 slots!)
var KFVRHoloFrame EditMarkers[8];
var KFVRHoloFrame EditSpheres[8];
var ConstantColor EditNormalColor, EditHoverColor, EditGrabColor;
var ConstantColor EditSphereNormalCol, EditSphereHoverCol, EditSphereGrabCol;
var FinalBlend EditSphereNormalMat, EditSphereHoverMat, EditSphereGrabMat;
var int EditHoverSlot, EditGrabSlot, LastNotifiedCm, LastToastSlot;
var bool bEditGrabLeft, bEditHoverLeft, bEditTrigPrev, bEditTrigArmed;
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
        R.Yaw = (BodyRot.Yaw + 32768) & 65535;
        R.Pitch = 11500;
        R.Roll = int(2048.0 * Mirror);
    }
    else if (Slot == 2 || Slot == 3)
    {
        R.Yaw = (BodyRot.Yaw + int(16384.0 * Mirror)) & 65535;
        R.Pitch = -9200;
        R.Roll = int(4096.0 * Mirror);
    }
    else if (Slot == 4 || Slot == 5)
    {
        R.Yaw = (BodyRot.Yaw + int(16384.0 * Mirror)) & 65535;
        R.Pitch = -11000;
    }
    else
    {
        R.Pitch = 0;
    }
    return R;
}

// Pure testable step helper for Trigger-tap grab-zone resizing (cycles 12..44 cm in 4 cm increments)
static function float StepSlotRadius(float CurRadiusM)
{
    local int Cm;
    Cm = int(CurRadiusM * 100.0 + 0.5);
    Cm = ((Cm / 4) + 1) * 4;
    if (Cm > 44) Cm = 12;
    return float(Cm) / 100.0;
}

function HideAll()
{
    local int I;
    for (I = 0; I < 16; I++)
        if (Props[I] != None) Props[I].bHidden = True;
    for (I = 0; I < 8; I++)
    {
        if (EditMarkers[I] != None) EditMarkers[I].bHidden = True;
        if (EditSpheres[I] != None) EditSpheres[I].bHidden = True;
    }
    LastHoverIndex = -1;
    LastOffhandHoverIndex = -1;
    EditHoverSlot = -1;
    EditGrabSlot = -1;
    LastToastSlot = -1;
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
    if (EditSphereNormalCol == None)
    {
        EditSphereNormalCol = new(None) class'ConstantColor';
        EditSphereNormalCol.Color.R = 5; EditSphereNormalCol.Color.G = 22; EditSphereNormalCol.Color.B = 32; EditSphereNormalCol.Color.A = 255;
        EditSphereNormalMat = new(None) class'FinalBlend';
        EditSphereNormalMat.Material = EditSphereNormalCol;
        EditSphereNormalMat.FrameBufferBlending = FB_Translucent;
        EditSphereNormalMat.ZTest = True;
        EditSphereNormalMat.ZWrite = False;
        EditSphereNormalMat.TwoSided = False;
    }
    if (EditSphereHoverCol == None)
    {
        EditSphereHoverCol = new(None) class'ConstantColor';
        EditSphereHoverCol.Color.R = 42; EditSphereHoverCol.Color.G = 32; EditSphereHoverCol.Color.B = 6; EditSphereHoverCol.Color.A = 255;
        EditSphereHoverMat = new(None) class'FinalBlend';
        EditSphereHoverMat.Material = EditSphereHoverCol;
        EditSphereHoverMat.FrameBufferBlending = FB_Translucent;
        EditSphereHoverMat.ZTest = True;
        EditSphereHoverMat.ZWrite = False;
        EditSphereHoverMat.TwoSided = False;
    }
    if (EditSphereGrabCol == None)
    {
        EditSphereGrabCol = new(None) class'ConstantColor';
        EditSphereGrabCol.Color.R = 10; EditSphereGrabCol.Color.G = 44; EditSphereGrabCol.Color.B = 20; EditSphereGrabCol.Color.A = 255;
        EditSphereGrabMat = new(None) class'FinalBlend';
        EditSphereGrabMat.Material = EditSphereGrabCol;
        EditSphereGrabMat.FrameBufferBlending = FB_Translucent;
        EditSphereGrabMat.ZTest = True;
        EditSphereGrabMat.ZWrite = False;
        EditSphereGrabMat.TwoSided = False;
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
        if (EditSpheres[I] == None || EditSpheres[I].bDeleteMe)
        {
            EditSpheres[I] = Spawn(class'KFVRHoloFrame', self);
            if (EditSpheres[I] != None)
            {
                EditSpheres[I].SetStaticMesh(StaticMesh'KFVRZoneSphere');
                EditSpheres[I].bUnlit = True;
                EditSpheres[I].bHidden = True;
            }
        }
    }
}

function UpdateRigEditor(KFVRWeaponRig R, float RealDelta)
{
    local int S, HoverSlot, ActiveSlot, CurCm;
    local float Units, BestD, D, GrabGrip, PickRad, CurRad, NewRad, TrigVal;
    local vector LPos, RPos, ActivePos, DockPos, BodyOff;
    local rotator TorsoRot;
    local bool bLeftTracked, bRightTracked, bHoverLeft, bGrow, bShrink, bTrigDown, bActiveLeft, bResized;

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
            BodyOff = ((ActivePos - R.Tracking.HeadPosition) << TorsoRot) / Units;
            R.SetSlotOffset(EditGrabSlot, BodyOff);
        }
    }

    HoverSlot = -1;
    bHoverLeft = False;
    if (EditGrabSlot < 0)
    {
        BestD = 0.48 * Units;
        for (S = 0; S < 8; S++)
        {
            DockPos = R.DockPosition(S);
            PickRad = FClamp(R.GetSlotRadius(S), 0.16, 0.45) * Units;
            if (bLeftTracked)
            {
                D = VSize(LPos - DockPos);
                if (D < PickRad && D < BestD) { BestD = D; HoverSlot = S; bHoverLeft = True; }
            }
            if (bRightTracked)
            {
                D = VSize(RPos - DockPos);
                if (D < PickRad && D < BestD) { BestD = D; HoverSlot = S; bHoverLeft = False; }
            }
        }
        if (HoverSlot != EditHoverSlot && HoverSlot >= 0)
        {
            if (bHoverLeft) R.PulseLeft(0.14, 10);
            else R.PulseRight(0.14, 10);
        }
        EditHoverSlot = HoverSlot;
        bEditHoverLeft = bHoverLeft;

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

    // Live grab-zone radius adjustment for whichever chest/hip/back slot is hovered OR grabbed!
    // Turn-Stick UP/DOWN smoothly grows/shrinks 10..45 cm; Trigger tap quick-steps in 4 cm increments.
    ActiveSlot = EditGrabSlot;
    bActiveLeft = bEditGrabLeft;
    if (ActiveSlot < 0) { ActiveSlot = EditHoverSlot; bActiveLeft = bEditHoverLeft; }

    R.RigEditActiveSlot = ActiveSlot;
    if (ActiveSlot >= 0 && ActiveSlot < 8)
    {
        CurRad = R.GetSlotRadius(ActiveSlot);
        NewRad = CurRad;
        bResized = False;
        bGrow = (R.Tracking.Flags & 256) != 0;
        bShrink = (R.Tracking.Flags & 512) != 0;
        if (bGrow && !bShrink)
        {
            NewRad = FClamp(CurRad + RealDelta * 0.24, 0.10, 0.45);
            bResized = (Abs(NewRad - CurRad) > 0.0005);
        }
        else if (bShrink && !bGrow)
        {
            NewRad = FClamp(CurRad - RealDelta * 0.24, 0.10, 0.45);
            bResized = (Abs(NewRad - CurRad) > 0.0005);
        }

        if (bActiveLeft) TrigVal = R.Tracking.LeftTrigger;
        else TrigVal = R.Tracking.RightTrigger;
        bTrigDown = TrigVal > 0.72;
        if (TrigVal < 0.25) bEditTrigArmed = True;
        if (bEditTrigArmed && bTrigDown && !bEditTrigPrev)
        {
            bEditTrigArmed = False;
            NewRad = StepSlotRadius(CurRad);
            bResized = True;
        }
        bEditTrigPrev = bTrigDown;

        if (bResized)
        {
            R.SetSlotRadius(ActiveSlot, NewRad);
            CurCm = int(R.GetSlotRadius(ActiveSlot) * 100.0 + 0.5);
            if (Abs(CurCm - LastNotifiedCm) >= 2 || LastToastSlot != ActiveSlot)
            {
                LastNotifiedCm = CurCm;
                if (EditClickSound != None && R.PC != None && R.PC.Pawn != None)
                    R.PC.Pawn.PlaySound(EditClickSound, SLOT_Interact, 0.55, , 80.0);
                if (bActiveLeft) R.PulseLeft(0.14, 10);
                else R.PulseRight(0.14, 10);
            }
        }
        CurCm = int(R.GetSlotRadius(ActiveSlot) * 100.0 + 0.5);
        R.RigEditActiveRadiusCm = CurCm;
        if (R.HintTooltip != None && (LastToastSlot != ActiveSlot || bResized))
        {
            LastToastSlot = ActiveSlot;
            R.HintTooltip.ShowToast("RIG ZONE: " $ R.SlotDisplayName(ActiveSlot),
                "GRAB RADIUS: " $ CurCm $ " cm  (10-45 cm)",
                "GRIP: MOVE  |  STICK UP/DN or TRIG: RESIZE", 2.2);
        }
    }
    else
    {
        R.RigEditActiveRadiusCm = 0;
        bEditTrigPrev = False;
        LastToastSlot = -1;
    }

    // Render translucent 1:1 grab-zone spheres AND solid center anchors at ALL 8 slots
    // (hips, back primary, back melee, chest tools, ammo pouch) so grab radii are crystal clear!
    for (S = 0; S < 8; S++)
    {
        DockPos = R.DockPosition(S);
        if (EditMarkers[S] != None)
        {
            EditMarkers[S].SetLocation(DockPos);
            EditMarkers[S].SetRotation(TorsoRot);
            if (S == EditGrabSlot)
            {
                EditMarkers[S].Skins[0] = EditGrabColor;
                EditMarkers[S].SetDrawScale(Units * 0.055 / 100.0);
            }
            else if (S == EditHoverSlot)
            {
                EditMarkers[S].Skins[0] = EditHoverColor;
                EditMarkers[S].SetDrawScale(Units * 0.052 / 100.0);
            }
            else
            {
                EditMarkers[S].Skins[0] = EditNormalColor;
                EditMarkers[S].SetDrawScale(Units * 0.042 / 100.0);
            }
            EditMarkers[S].SetDrawScale3D(vect(1.0, 1.0, 1.4));
            EditMarkers[S].bHidden = False;
        }
        if (EditSpheres[S] != None)
        {
            EditSpheres[S].SetLocation(DockPos);
            EditSpheres[S].SetRotation(TorsoRot);
            if (S == EditGrabSlot) EditSpheres[S].Skins[0] = EditSphereGrabMat;
            else if (S == EditHoverSlot) EditSpheres[S].Skins[0] = EditSphereHoverMat;
            else EditSpheres[S].Skins[0] = EditSphereNormalMat;
            // KFVRZoneSphere native radius is 100 UU -> exact 1:1 live grab-zone radius visual!
            EditSpheres[S].SetDrawScale(R.GetSlotRadius(S) * Units / 100.0);
            EditSpheres[S].SetDrawScale3D(vect(1.0, 1.0, 1.0));
            EditSpheres[S].bHidden = False;
        }
    }
}

function UpdateHolsters(KFVRWeaponRig R, optional float RealDelta)
{
    local int I, Slot, HoverIdx, OffHoverIdx;
    local int SlotUsed[8];
    local StaticMesh SM;
    local float Sc, Units, D, BestD, BestOffD, SlotRad;
    local vector DockPos, HandPos, OffPos, BX, BY, BZ;
    local rotator DockRot;
    local KFWeapon W;
    local bool bHeld;

    Rig = R;
    if (RealDelta <= 0.0) RealDelta = 0.016;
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

    if (R.bRigEditMode)
    {
        UpdateRigEditor(R, RealDelta);
    }
    else
    {
        EditHoverSlot = -1; EditGrabSlot = -1; LastToastSlot = -1;
        R.RigEditActiveSlot = -1; R.RigEditActiveRadiusCm = 0;
        for (I = 0; I < 8; I++)
        {
            if (EditMarkers[I] != None) EditMarkers[I].bHidden = True;
            if (EditSpheres[I] != None) EditSpheres[I].bHidden = True;
        }
    }

    // Identify which holstered weapon the dominant hand is hovering closest to using per-slot grab radius
    if (R.DominantTracked())
    {
        BestD = 0.50 * Units;
        for (I = 0; I < R.InventoryCount; I++)
        {
            bHeld = (I == R.ActiveIndex && !R.bHolstered);
            if (bHeld || R.InventoryWeapons[I] == None || R.InventoryVisualFailed[I] != 0) continue;
            if (R.OffhandTools != None && R.OffhandTools.IsHoldingWeapon(R.InventoryWeapons[I])) continue;
            SlotRad = R.GetSlotRadius(R.InventorySlots[I]) * Units;
            D = VSize(HandPos - R.DockPosition(R.InventorySlots[I]));
            if (D < SlotRad && D < BestD) { BestD = D; HoverIdx = I; }
        }
    }

    // Identify offhand hover over quick-grab chest Syringe (Slot 4) or Frag Grenade (Slot 6)
    if (R.OffhandTracked() && (R.OffhandTools == None || !R.OffhandTools.IsHolding()))
    {
        BestOffD = 0.50 * Units;
        for (I = 0; I < R.InventoryCount; I++)
        {
            W = R.InventoryWeapons[I];
            bHeld = (I == R.ActiveIndex && !R.bHolstered);
            if (bHeld || W == None) continue;
            if (Syringe(W) == None && !(W.Class == class'Frag' && W.AmmoAmount(0) > 0)) continue;
            SlotRad = R.GetSlotRadius(R.InventorySlots[I]) * Units;
            D = VSize(OffPos - R.DockPosition(R.InventorySlots[I]));
            if (D < SlotRad && D < BestOffD) { BestOffD = D; OffHoverIdx = I; }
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
    {
        if (EditMarkers[I] != None) { EditMarkers[I].Skins[0] = None; EditMarkers[I].Destroy(); EditMarkers[I] = None; }
        if (EditSpheres[I] != None) { EditSpheres[I].Skins[0] = None; EditSpheres[I].Destroy(); EditSpheres[I] = None; }
    }
    if (EditSphereNormalMat != None) { EditSphereNormalMat.Material = None; EditSphereNormalMat = None; }
    if (EditSphereHoverMat != None) { EditSphereHoverMat.Material = None; EditSphereHoverMat = None; }
    if (EditSphereGrabMat != None) { EditSphereGrabMat.Material = None; EditSphereGrabMat = None; }
    EditNormalColor = None; EditHoverColor = None; EditGrabColor = None;
    EditSphereNormalCol = None; EditSphereHoverCol = None; EditSphereGrabCol = None;
    Super.Destroyed();
}

defaultproperties
{
    LastHoverIndex=-1
    LastOffhandHoverIndex=-1
    EditHoverSlot=-1
    EditGrabSlot=-1
    LastToastSlot=-1
    RemoteRole=ROLE_None
}
