// Renders the player's actual Killing Floor 3D weapon pickup meshes directly on
// their VR body holster docks (hips, chest rig, back/shoulders) whenever a weapon is
// not currently held in-hand, with subtle tactile brush haptics on hand hover and a
// rotatable life-size 3D Tactical Mannequin Rig Editor with two separately saved
// profiles (FULL RIG 8-slot + RADIAL Frag/Ammo-only) and resizable grab-zone spheres.
class KFVRHolsterProps extends Info;
#exec STATICMESH IMPORT NAME=KFVRZoneSphere FILE=Models\KFVRZoneSphere.lwo
#exec STATICMESH IMPORT NAME=KFVRMannequin FILE=Models\KFVRMannequin.lwo
#exec TEXTURE IMPORT NAME=KFVRMannequinTex FILE=Textures\KFVRMannequinTex.tga GROUP=Textures MIPS=OFF MASKED=0 DXT=1

var KFVRWeaponRig Rig;
var KFVRTraderProp Props[16];
var StaticMesh BoundMeshes[16];
var class<KFWeapon> BoundClasses[16];
var float BoundScales[16];
var int BoundGrenadeKind, PreviewGrenadeKind;
var int LastHoverIndex, LastOffhandHoverIndex;

// Interactive 3D Tactical Mannequin Rig / Holster Editor state
var KFVRHoloFrame RigMannequin;
var FinalBlend MannequinMat;
var KFVRAmmoSupplyVisual MannequinAmmoProp;
var KFVRRigEditPanel EditControlPanel;
var KFVRRigAlcoveSign AlcoveSign;
var KFVRRigControlsBoard ControlsBoard;
var KFVRTraderProp PreviewProps[7];
var StaticMesh PreviewMeshes[7];
var float PreviewScales[7];
var vector MannequinHead;
var int MannequinYaw;
var rotator MannequinBaseViewRot;
var bool bMannequinInit, bIntroToastShown, bPermanentHubActive;
var KFVRHoloFrame EditMarkers[8];
var KFVRHoloFrame EditSpheres[8];
var KFVRHoloFrame LiveSpheres[8];
var ConstantColor EditNormalColor, EditFragColor, EditAmmoColor, EditHoverColor, EditGrabColor;
var ConstantColor EditSphereNormalCol, EditSphereFragCol, EditSphereAmmoCol, EditSphereHoverCol, EditSphereGrabCol;
var FinalBlend EditSphereNormalMat, EditSphereFragMat, EditSphereAmmoMat, EditSphereHoverMat, EditSphereGrabMat;
var ConstantColor LiveSphereNormalCol, LiveSphereFragCol, LiveSphereAmmoCol, LiveSphereHoverCol;
var FinalBlend LiveSphereNormalMat, LiveSphereFragMat, LiveSphereAmmoMat, LiveSphereHoverMat;
var int LastLiveOpacityPct;
var int EditHoverSlot, EditGrabSlot, LastNotifiedCm, LastToastSlot;
var bool bEditGrabLeft, bEditHoverLeft, bEditTrigPrev, bEditTrigArmed;
var Sound EditClickSound;

static function float ChurchAlcoveMannequinUnits()
{
    // Exact normal KF1 player standing scale: 1.62m eyes-to-boots * 58.0 UU/m = 94.0 UU
    // eye height (1:1 with KFHumanPawn CollisionHeight 50 + BaseEyeHeight 44 = 94 UU, total height ~102 UU).
    return 58.0;
}

static function vector ChurchAlcoveMannequinHead()
{
    // West London Church left stained-glass side corridor (Bay 3, centered between
    // pillars X=-2890 and X=-2653, beneath middle stained-glass window, floor Z=-3833.5).
    // Boots at -1.62 * 58.0 = -93.96 UU sit flush on floor Z=-3833.5; eyes sit eye-to-eye at Z=-3739.5!
    return vect(-2772.0, -195.0, -3739.5);
}

static function int ChurchAlcoveMannequinYaw()
{
    // Facing +Y directly across the church toward the opposite wall!
    return 16384;
}

function bool IsHubRigEditorBlockingFire()
{
    if (!bPermanentHubActive) return False;
    if (EditGrabSlot >= 0 || EditHoverSlot >= 0) return True;
    if (EditControlPanel != None && !EditControlPanel.bHidden && EditControlPanel.bLaserHoverPanel) return True;
    return False;
}

function bool IsHubRigEditorCapturingHand(bool bLeft)
{
    if (!bPermanentHubActive) return False;
    if (EditGrabSlot >= 0 && bEditGrabLeft == bLeft) return True;
    if (EditHoverSlot >= 0 && bEditHoverLeft == bLeft) return True;
    return False;
}

static function bool SlotVisibleInProfile(int Slot, int Profile)
{
    if (Profile == 1) return (Slot == 6 || Slot == 7);
    return (Slot >= 0 && Slot < 8);
}

// Classify active perk's signature grenade visual for chest rig & offhand grenade holds:
//   0 = Standard Frag Grenade (Sharpshooter / Commando / Support / Berserker / Demolitions)
//   1 = Field Medic Healing Grenade (MedicNade_Pickup)
//   2 = Firebug Incendiary / Flame Grenade (Frag_pickup with red/orange thermal skin)
static function int PerkGrenadeKindForClass(class<KFVeterancyTypes> VetClass)
{
    if (VetClass == None) return 0;
    if (ClassIsChildOf(VetClass, class'KFVetFieldMedic')) return 1;
    if (ClassIsChildOf(VetClass, class'KFVetFirebug')) return 2;
    return 0;
}

static function int PerkGrenadeKindForRig(KFVRWeaponRig R)
{
    local KFPlayerReplicationInfo KFPRI;
    local class<KFVeterancyTypes> Vet;
    if (R == None) return 0;
    if (R.PC != None)
    {
        KFPRI = KFPlayerReplicationInfo(R.PC.PlayerReplicationInfo);
        if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
            Vet = KFPRI.ClientVeteranSkill;
    }
    if (Vet == None && R.VRMenu != None)
        Vet = class'KFVRMainMenu'.static.PerkClassAt(R.VRMenu.MenuPerkIndex);
    return PerkGrenadeKindForClass(Vet);
}

static function StaticMesh GrenadePickupMeshForKind(int Kind, out float OutScale, out Material OutSkinOverride)
{
    local StaticMesh SM;
    OutSkinOverride = None;
    if (Kind == 1)
    {
        SM = StaticMesh(DynamicLoadObject("KF_pickups5_Trip.nades.MedicNade_Pickup", class'StaticMesh', True));
        if (SM != None)
        {
            OutScale = 0.72;
            return SM;
        }
    }
    SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.explosive.Frag_pickup", class'StaticMesh', True));
    if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.Frag_pickup", class'StaticMesh', True));
    if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_generic_sm.pickups.Frag_Pickup", class'StaticMesh', True));
    OutScale = 0.58;
    if (Kind == 2)
        OutSkinOverride = Texture'KFVRGameplay.MagProps.KFVRFlameNadeTex';
    return SM;
}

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

// Pure testable 3D Mannequin slot position & inverse drag offset helpers.
// Spinning MannequinYaw 360 deg rotates all holster anchors cleanly with the mannequin
// while preserving exact 1:1 body-relative offsets in KFVRWeaponRig!
static function vector MannequinSlotWorldPos(vector InHead, int InYaw, vector BodyOffsetM, float Units)
{
    local vector MX, MY, MZ;
    local rotator MRot;
    MRot.Yaw = InYaw & 65535;
    MRot.Pitch = 0;
    MRot.Roll = 0;
    GetAxes(MRot, MX, MY, MZ);
    return InHead + (MX * BodyOffsetM.X + MY * BodyOffsetM.Y + MZ * BodyOffsetM.Z) * Units;
}

static function vector WorldToMannequinOffsetM(vector WorldPos, vector InHead, int InYaw, float Units)
{
    local rotator MRot;
    if (Units < 1.0) return vect(0, 0, 0);
    MRot.Yaw = InYaw & 65535;
    MRot.Pitch = 0;
    MRot.Roll = 0;
    return ((WorldPos - InHead) << MRot) / Units;
}

static function StaticMesh PreviewMeshForSlot(int Slot, out float OutScale)
{
    local StaticMesh SM;
    OutScale = 0.52;
    if (Slot == 0 && class'Single'.default.PickupClass != None)
    {
        SM = class'Single'.default.PickupClass.default.StaticMesh;
        OutScale = FClamp(class'Single'.default.PickupClass.default.DrawScale * 0.56, 0.28, 0.72);
    }
    else if (Slot == 1 && class'Deagle'.default.PickupClass != None)
    {
        SM = class'Deagle'.default.PickupClass.default.StaticMesh;
        OutScale = FClamp(class'Deagle'.default.PickupClass.default.DrawScale * 0.56, 0.28, 0.72);
    }
    else if (Slot == 2 && class'SCARMK17AssaultRifle'.default.PickupClass != None)
    {
        SM = class'SCARMK17AssaultRifle'.default.PickupClass.default.StaticMesh;
        OutScale = FClamp(class'SCARMK17AssaultRifle'.default.PickupClass.default.DrawScale * 0.56, 0.28, 0.72);
    }
    else if (Slot == 3 && class'Knife'.default.PickupClass != None)
    {
        SM = class'Knife'.default.PickupClass.default.StaticMesh;
        OutScale = FClamp(class'Knife'.default.PickupClass.default.DrawScale * 0.56, 0.28, 0.72);
    }
    else if (Slot == 4)
    {
        SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.equipment.Syringe_pickup", class'StaticMesh', True));
        if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.Syringe_pickup", class'StaticMesh', True));
        OutScale = 0.64;
    }
    else if (Slot == 5 && class'Welder'.default.PickupClass != None)
    {
        SM = class'Welder'.default.PickupClass.default.StaticMesh;
        OutScale = FClamp(class'Welder'.default.PickupClass.default.DrawScale * 0.56, 0.28, 0.72);
    }
    else if (Slot == 6)
    {
        SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.explosive.Frag_pickup", class'StaticMesh', True));
        if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.Frag_pickup", class'StaticMesh', True));
        OutScale = 0.58;
    }
    return SM;
}

function ResetEditorSelection()
{
    EditHoverSlot = -1;
    EditGrabSlot = -1;
    LastToastSlot = -1;
}

function HideMannequin()
{
    local int I;
    bMannequinInit = False;
    bIntroToastShown = False;
    bPermanentHubActive = False;
    if (RigMannequin != None) RigMannequin.bHidden = True;
    if (MannequinAmmoProp != None) MannequinAmmoProp.HideDisplay();
    if (EditControlPanel != None) EditControlPanel.HidePanel();
    if (AlcoveSign != None) AlcoveSign.HideSign();
    if (ControlsBoard != None) ControlsBoard.HideBoard();
    for (I = 0; I < 7; I++)
        if (PreviewProps[I] != None) PreviewProps[I].bHidden = True;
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
        if (LiveSpheres[I] != None) LiveSpheres[I].bHidden = True;
    }
    HideMannequin();
    LastHoverIndex = -1;
    LastOffhandHoverIndex = -1;
    ResetEditorSelection();
}

function EnsureEditMarkers(optional vector SpawnLoc)
{
    local int I;
    if (VSize(SpawnLoc) < 1.0 && Rig != None && Rig.PC != None && Rig.PC.Pawn != None)
        SpawnLoc = Rig.PC.Pawn.Location;
    if (EditNormalColor == None)
    {
        EditNormalColor = new(None) class'ConstantColor';
        EditNormalColor.Color.R = 48; EditNormalColor.Color.G = 195; EditNormalColor.Color.B = 240; EditNormalColor.Color.A = 255;
    }
    if (EditFragColor == None)
    {
        EditFragColor = new(None) class'ConstantColor';
        EditFragColor.Color.R = 86; EditFragColor.Color.G = 232; EditFragColor.Color.B = 112; EditFragColor.Color.A = 255;
    }
    if (EditAmmoColor == None)
    {
        EditAmmoColor = new(None) class'ConstantColor';
        EditAmmoColor.Color.R = 255; EditAmmoColor.Color.G = 166; EditAmmoColor.Color.B = 52; EditAmmoColor.Color.A = 255;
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
        EditSphereNormalCol.Color.R = 6; EditSphereNormalCol.Color.G = 22; EditSphereNormalCol.Color.B = 34; EditSphereNormalCol.Color.A = 255;
        EditSphereNormalMat = new(None) class'FinalBlend';
        EditSphereNormalMat.Material = EditSphereNormalCol;
        EditSphereNormalMat.FrameBufferBlending = FB_Translucent;
        EditSphereNormalMat.ZTest = True;
        EditSphereNormalMat.ZWrite = False;
        EditSphereNormalMat.TwoSided = False;
    }
    if (EditSphereFragCol == None)
    {
        EditSphereFragCol = new(None) class'ConstantColor';
        EditSphereFragCol.Color.R = 8; EditSphereFragCol.Color.G = 36; EditSphereFragCol.Color.B = 14; EditSphereFragCol.Color.A = 255;
        EditSphereFragMat = new(None) class'FinalBlend';
        EditSphereFragMat.Material = EditSphereFragCol;
        EditSphereFragMat.FrameBufferBlending = FB_Translucent;
        EditSphereFragMat.ZTest = True;
        EditSphereFragMat.ZWrite = False;
        EditSphereFragMat.TwoSided = False;
    }
    if (EditSphereAmmoCol == None)
    {
        EditSphereAmmoCol = new(None) class'ConstantColor';
        EditSphereAmmoCol.Color.R = 38; EditSphereAmmoCol.Color.G = 22; EditSphereAmmoCol.Color.B = 6; EditSphereAmmoCol.Color.A = 255;
        EditSphereAmmoMat = new(None) class'FinalBlend';
        EditSphereAmmoMat.Material = EditSphereAmmoCol;
        EditSphereAmmoMat.FrameBufferBlending = FB_Translucent;
        EditSphereAmmoMat.ZTest = True;
        EditSphereAmmoMat.ZWrite = False;
        EditSphereAmmoMat.TwoSided = False;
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
        EditSphereGrabCol.Color.R = 12; EditSphereGrabCol.Color.G = 44; EditSphereGrabCol.Color.B = 20; EditSphereGrabCol.Color.A = 255;
        EditSphereGrabMat = new(None) class'FinalBlend';
        EditSphereGrabMat.Material = EditSphereGrabCol;
        EditSphereGrabMat.FrameBufferBlending = FB_Translucent;
        EditSphereGrabMat.ZTest = True;
        EditSphereGrabMat.ZWrite = False;
        EditSphereGrabMat.TwoSided = False;
    }
    if (LiveSphereNormalCol == None)
    {
        LiveSphereNormalCol = new(None) class'ConstantColor';
        LiveSphereNormalMat = new(None) class'FinalBlend';
        LiveSphereNormalMat.Material = LiveSphereNormalCol;
        LiveSphereNormalMat.FrameBufferBlending = FB_Translucent;
        LiveSphereNormalMat.ZTest = True;
        LiveSphereNormalMat.ZWrite = False;
        LiveSphereNormalMat.TwoSided = False;
    }
    if (LiveSphereFragCol == None)
    {
        LiveSphereFragCol = new(None) class'ConstantColor';
        LiveSphereFragMat = new(None) class'FinalBlend';
        LiveSphereFragMat.Material = LiveSphereFragCol;
        LiveSphereFragMat.FrameBufferBlending = FB_Translucent;
        LiveSphereFragMat.ZTest = True;
        LiveSphereFragMat.ZWrite = False;
        LiveSphereFragMat.TwoSided = False;
    }
    if (LiveSphereAmmoCol == None)
    {
        LiveSphereAmmoCol = new(None) class'ConstantColor';
        LiveSphereAmmoMat = new(None) class'FinalBlend';
        LiveSphereAmmoMat.Material = LiveSphereAmmoCol;
        LiveSphereAmmoMat.FrameBufferBlending = FB_Translucent;
        LiveSphereAmmoMat.ZTest = True;
        LiveSphereAmmoMat.ZWrite = False;
        LiveSphereAmmoMat.TwoSided = False;
    }
    if (LiveSphereHoverCol == None)
    {
        LiveSphereHoverCol = new(None) class'ConstantColor';
        LiveSphereHoverMat = new(None) class'FinalBlend';
        LiveSphereHoverMat.Material = LiveSphereHoverCol;
        LiveSphereHoverMat.FrameBufferBlending = FB_Translucent;
        LiveSphereHoverMat.ZTest = True;
        LiveSphereHoverMat.ZWrite = False;
        LiveSphereHoverMat.TwoSided = False;
    }
    if (EditClickSound == None)
        EditClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    for (I = 0; I < 8; I++)
    {
        if (EditMarkers[I] == None || EditMarkers[I].bDeleteMe)
        {
            EditMarkers[I] = Spawn(class'KFVRHoloFrame', self, , SpawnLoc);
            if (EditMarkers[I] != None)
            {
                EditMarkers[I].bUnlit = True;
                EditMarkers[I].bHidden = True;
            }
        }
        if (EditSpheres[I] == None || EditSpheres[I].bDeleteMe)
        {
            EditSpheres[I] = Spawn(class'KFVRHoloFrame', self, , SpawnLoc);
            if (EditSpheres[I] != None)
            {
                EditSpheres[I].SetStaticMesh(StaticMesh'KFVRZoneSphere');
                EditSpheres[I].bUnlit = True;
                EditSpheres[I].bHidden = True;
            }
        }
        if (LiveSpheres[I] == None || LiveSpheres[I].bDeleteMe)
        {
            LiveSpheres[I] = Spawn(class'KFVRHoloFrame', self, , SpawnLoc);
            if (LiveSpheres[I] != None)
            {
                LiveSpheres[I].SetStaticMesh(StaticMesh'KFVRZoneSphere');
                LiveSpheres[I].bUnlit = True;
                LiveSpheres[I].bHidden = True;
            }
        }
    }
}

function EnsureMannequin(KFVRWeaponRig R)
{
    local vector SpawnLoc;
    if (R == None || R.PC == None || R.PC.Pawn == None) return;
    SpawnLoc = R.PC.Pawn.Location;
    if (MannequinMat == None)
    {
        MannequinMat = new(None) class'FinalBlend';
        MannequinMat.Material = Texture'KFVRMannequinTex';
        MannequinMat.FrameBufferBlending = FB_Overwrite;
        MannequinMat.ZTest = True;
        MannequinMat.ZWrite = True;
        MannequinMat.TwoSided = False;
    }
    if (RigMannequin == None || RigMannequin.bDeleteMe)
    {
        RigMannequin = Spawn(class'KFVRHoloFrame', self, , SpawnLoc);
        if (RigMannequin != None)
        {
            RigMannequin.SetDrawType(DT_StaticMesh);
            RigMannequin.SetStaticMesh(StaticMesh'KFVRMannequin');
            RigMannequin.Skins[0] = MannequinMat;
            RigMannequin.bUnlit = False;
            RigMannequin.AmbientGlow = 48;
            RigMannequin.bHidden = True;
        }
    }
    if (MannequinAmmoProp == None || MannequinAmmoProp.bDeleteMe)
    {
        MannequinAmmoProp = Spawn(class'KFVRAmmoSupplyVisual', self, , SpawnLoc);
        if (MannequinAmmoProp != None && !MannequinAmmoProp.Initialize())
        {
            MannequinAmmoProp.Destroy();
            MannequinAmmoProp = None;
        }
    }
    if (EditControlPanel == None || EditControlPanel.bDeleteMe)
    {
        EditControlPanel = Spawn(class'KFVRRigEditPanel', self, , SpawnLoc);
        if (EditControlPanel != None && !EditControlPanel.Initialize(R))
        {
            EditControlPanel.Destroy();
            EditControlPanel = None;
        }
    }
}

function UpdateRigEditor(KFVRWeaponRig R, float RealDelta)
{
    local int S, HoverSlot, ActiveSlot, CurCm, Profile;
    local float Units, RefUnits, BestD, D, GrabGrip, PickRad, CurRad, NewRad, TrigVal;
    local vector LPos, RPos, ActivePos, DockPos, BodyOff, Fwd, Right, Up;
    local rotator MannequinRot, ViewRot;
    local bool bLeftTracked, bRightTracked, bHoverLeft, bGrow, bShrink, bSpinLeft, bSpinRight, bTrigDown, bActiveLeft, bResized;

    EnsureEditMarkers(R.PC.Pawn.Location);
    EnsureMannequin(R);
    Units = R.Tracking.UnitsPerMetre;
    RefUnits = FMax(Units, ChurchAlcoveMannequinUnits());
    Profile = R.ActiveRigProfile();

    // Anchor the clean life-size 3D Tactical Mannequin directly at eye-level MannequinHead
    // (0.84 m ahead, facing the player initially; re-anchors if player walks > 3.5 m away).
    if (!bMannequinInit || VSize(R.Tracking.HeadPosition - MannequinHead) > 3.5 * Units)
    {
        ViewRot = R.GetViewForwardRotation();
        ViewRot.Pitch = 0; ViewRot.Roll = 0;
        GetAxes(ViewRot, Fwd, Right, Up);
        Fwd.Z = 0.0;
        if (VSize(Fwd) < 0.1) Fwd = vect(1, 0, 0);
        else Fwd = Normal(Fwd);
        MannequinHead = R.Tracking.HeadPosition + Fwd * (0.84 * Units);
        MannequinYaw = (ViewRot.Yaw + 32768) & 65535;
        MannequinBaseViewRot = ViewRot;
        bMannequinInit = True;
    }

    if (!bIntroToastShown)
    {
        bIntroToastShown = True;
        if (Profile == 1)
            R.ShowRigToast("3D RIG EDITOR  [RADIAL PROFILE]",
                "EDITING FRAG + AMMO POUCH   |   TAP A OR PANEL TO SWAP PROFILE",
                "GRIP: MOVE  |  STICK U/D: RESIZE  |  STICK L/R: SPIN  |  B: DONE", 5.5);
        else
            R.ShowRigToast("3D RIG EDITOR  [FULL RIG PROFILE]",
                "EDITING ALL 8 HOLSTERS   |   TAP A OR PANEL TO SWAP PROFILE",
                "GRIP: MOVE  |  STICK U/D: RESIZE  |  STICK L/R: SPIN  |  B: DONE", 5.5);
    }

    // Smoothly spin the 3D mannequin 360 degrees with Turn-Stick LEFT/RIGHT
    bSpinLeft = (R.Tracking.Flags & 8192) != 0;
    bSpinRight = (R.Tracking.Flags & 16384) != 0;
    if (bSpinLeft && !bSpinRight)
        MannequinYaw = (MannequinYaw - int(RealDelta * 25486.0)) & 65535;
    else if (bSpinRight && !bSpinLeft)
        MannequinYaw = (MannequinYaw + int(RealDelta * 25486.0)) & 65535;

    MannequinRot.Yaw = MannequinYaw;
    MannequinRot.Pitch = 0;
    MannequinRot.Roll = 0;

    if (RigMannequin != None)
    {
        RigMannequin.bHidden = False;
        RigMannequin.SetLocation(MannequinHead);
        RigMannequin.SetRotation(MannequinRot);
        RigMannequin.SetDrawScale(RefUnits / 50.0);
        RigMannequin.SetDrawScale3D(vect(1.0, 1.0, 1.0));
    }
    if (MannequinAmmoProp != None)
    {
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(7), RefUnits);
        MannequinAmmoProp.AmbientGlow = 72;
        MannequinAmmoProp.PoseAt(DockPos, MannequinRot, RefUnits);
        if (EditHoverSlot == 7 || EditGrabSlot == 7)
        {
            MannequinAmmoProp.SetDrawScale(MannequinAmmoProp.DrawScale * 1.15);
            MannequinAmmoProp.AmbientGlow = 128;
        }
    }

    bLeftTracked = (R.Tracking.Flags & 1) != 0;
    bRightTracked = (R.Tracking.Flags & 2) != 0;
    LPos = R.Tracking.LeftPosition;
    RPos = R.Tracking.RightPosition;

    if (EditGrabSlot >= 0 && (!SlotVisibleInProfile(EditGrabSlot, Profile) || EditGrabSlot >= 8))
    {
        R.FlushHolsterConfig();
        EditGrabSlot = -1;
    }

    if (EditGrabSlot >= 0 && EditGrabSlot < 8)
    {
        if (bEditGrabLeft) { ActivePos = LPos; GrabGrip = R.Tracking.LeftGrip; }
        else { ActivePos = RPos; GrabGrip = R.Tracking.RightGrip; }

        if ((bEditGrabLeft && !bLeftTracked) || (!bEditGrabLeft && !bRightTracked) || GrabGrip < 0.30)
        {
            R.FlushHolsterConfig();
            if (EditClickSound != None && R.PC != None && R.PC.Pawn != None)
                R.PC.Pawn.PlaySound(EditClickSound, SLOT_Interact, 0.85, , 80.0);
            if (bEditGrabLeft) R.PulseLeft(0.28, 18);
            else R.PulseRight(0.28, 18);
            EditGrabSlot = -1;
        }
        else
        {
            BodyOff = WorldToMannequinOffsetM(ActivePos, MannequinHead, MannequinYaw, RefUnits);
            R.SetSlotOffset(EditGrabSlot, BodyOff, True);
        }
    }

    HoverSlot = -1;
    bHoverLeft = False;
    if (EditGrabSlot < 0)
    {
        BestD = 0.48 * RefUnits;
        for (S = 0; S < 8; S++)
        {
            if (!SlotVisibleInProfile(S, Profile)) continue;
            DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(S), RefUnits);
            PickRad = FClamp(R.GetSlotRadius(S), 0.16, 0.45) * RefUnits;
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
            R.SetSlotRadius(ActiveSlot, NewRad, True);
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
        if (LastToastSlot != ActiveSlot || bResized)
        {
            LastToastSlot = ActiveSlot;
            R.ShowRigToast("RIG ZONE: " $ R.SlotDisplayName(ActiveSlot),
                "GRAB RADIUS: " $ CurCm $ " cm  (10-45 cm)",
                "GRIP: MOVE  |  STICK U/D or TRIG: RESIZE  |  L/R: SPIN", 2.4);
        }
        if (!bGrow && !bShrink && !bResized && EditGrabSlot < 0)
            R.FlushHolsterConfig();
    }
    else
    {
        R.FlushHolsterConfig();
        R.RigEditActiveRadiusCm = 0;
        bEditTrigPrev = False;
        LastToastSlot = -1;
    }

    // Update the floating 3D Profile-Swap / Reset / Done control panel right beside the mannequin!
    if (EditControlPanel != None)
    {
        EditControlPanel.UpdateControlPanel(MannequinHead, MannequinBaseViewRot, RefUnits, EditGrabSlot >= 0);
        if (!R.bRigEditMode) return;
        Profile = R.ActiveRigProfile();
    }

    // Render translucent 1:1 grab-zone spheres AND solid center anchors ONLY for slots in the active profile!
    for (S = 0; S < 8; S++)
    {
        if (!SlotVisibleInProfile(S, Profile))
        {
            if (EditMarkers[S] != None) EditMarkers[S].bHidden = True;
            if (EditSpheres[S] != None) EditSpheres[S].bHidden = True;
            continue;
        }
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(S), RefUnits);
        if (EditMarkers[S] != None)
        {
            EditMarkers[S].SetLocation(DockPos);
            EditMarkers[S].SetRotation(MannequinRot);
            if (S == EditGrabSlot)
            {
                EditMarkers[S].Skins[0] = EditGrabColor;
                EditMarkers[S].SetDrawScale(RefUnits * 0.055 / 100.0);
            }
            else if (S == EditHoverSlot)
            {
                EditMarkers[S].Skins[0] = EditHoverColor;
                EditMarkers[S].SetDrawScale(RefUnits * 0.052 / 100.0);
            }
            else
            {
                if (S == 6) EditMarkers[S].Skins[0] = EditFragColor;
                else if (S == 7) EditMarkers[S].Skins[0] = EditAmmoColor;
                else EditMarkers[S].Skins[0] = EditNormalColor;
                EditMarkers[S].SetDrawScale(RefUnits * 0.046 / 100.0);
            }
            EditMarkers[S].SetDrawScale3D(vect(1.0, 1.0, 1.4));
            EditMarkers[S].bHidden = False;
        }
        if (EditSpheres[S] != None)
        {
            EditSpheres[S].SetLocation(DockPos);
            EditSpheres[S].SetRotation(MannequinRot);
            if (S == EditGrabSlot) EditSpheres[S].Skins[0] = EditSphereGrabMat;
            else if (S == EditHoverSlot) EditSpheres[S].Skins[0] = EditSphereHoverMat;
            else if (S == 6) EditSpheres[S].Skins[0] = EditSphereFragMat;
            else if (S == 7) EditSpheres[S].Skins[0] = EditSphereAmmoMat;
            else EditSpheres[S].Skins[0] = EditSphereNormalMat;
            EditSpheres[S].SetDrawScale(R.GetSlotRadius(S) * RefUnits / 100.0);
            EditSpheres[S].SetDrawScale3D(vect(1.0, 1.0, 1.0));
            EditSpheres[S].bHidden = False;
        }
    }
}

// Permanent world-anchored 3D Rig Editor standing in the West London Church left side corridor
// between the two pillars facing across the church toward the opposite wall (+Y).
// Every Co-op player sees & edits ONLY their own personal local KFVRWeaponRig config!
function UpdatePermanentChurchRigEditor(KFVRWeaponRig R, float RealDelta)
{
    local int S, HoverSlot, ActiveSlot, CurCm, Profile, Slot;
    local Material SkinOv;
    local float Units, RefUnits, BestD, D, GrabGrip, PickRad, CurRad, NewRad, TrigVal, PropScaleMul;
    local vector LPos, RPos, ActivePos, DockPos, BodyOff;
    local rotator MannequinRot, DockRot;
    local bool bLeftTracked, bRightTracked, bHoverLeft, bGrow, bShrink, bSpinLeft, bSpinRight, bTrigDown, bActiveLeft, bResized, bNear;

    EnsureEditMarkers(ChurchAlcoveMannequinHead());
    EnsureMannequin(R);
    Units = FMax(1.0, R.Tracking.UnitsPerMetre);
    RefUnits = ChurchAlcoveMannequinUnits();
    PropScaleMul = RefUnits / 50.0;
    Profile = R.ActiveRigProfile();
    bPermanentHubActive = True;

    if (!bMannequinInit)
    {
        MannequinHead = ChurchAlcoveMannequinHead();
        MannequinYaw = ChurchAlcoveMannequinYaw();
        MannequinBaseViewRot = rot(0, 49152, 0); // Looking into the alcove (-Y) -> control board cleanly beside mannequin!
        bMannequinInit = True;
    }

    bNear = (VSize(R.Tracking.HeadPosition - MannequinHead) <= 2.5 * Units) && (R.Trader == None || !R.Trader.bOpen);

    // Only allow thumbstick spin when actively hovering/grabbing a slot on the alcove mannequin
    if (bNear && (EditGrabSlot >= 0 || EditHoverSlot >= 0))
    {
        bSpinLeft = (R.Tracking.Flags & 8192) != 0;
        bSpinRight = (R.Tracking.Flags & 16384) != 0;
        if (bSpinLeft && !bSpinRight)
            MannequinYaw = (MannequinYaw - int(RealDelta * 25486.0)) & 65535;
        else if (bSpinRight && !bSpinLeft)
            MannequinYaw = (MannequinYaw + int(RealDelta * 25486.0)) & 65535;
    }

    MannequinRot.Yaw = MannequinYaw;
    MannequinRot.Pitch = 0;
    MannequinRot.Roll = 0;

    if (RigMannequin != None)
    {
        RigMannequin.bHidden = False;
        RigMannequin.AmbientGlow = 84;
        RigMannequin.SetLocation(MannequinHead);
        RigMannequin.SetRotation(MannequinRot);
        RigMannequin.SetDrawScale(RefUnits / 50.0);
        RigMannequin.SetDrawScale3D(vect(1.0, 1.0, 1.0));
    }
    if (MannequinAmmoProp != None)
    {
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(7), RefUnits);
        MannequinAmmoProp.AmbientGlow = 72;
        MannequinAmmoProp.PoseAt(DockPos, MannequinRot, RefUnits);
        if (EditHoverSlot == 7 || EditGrabSlot == 7)
        {
            MannequinAmmoProp.SetDrawScale(MannequinAmmoProp.DrawScale * 1.15);
            MannequinAmmoProp.AmbientGlow = 128;
        }
    }

    if (bNear)
    {
        bLeftTracked = (R.Tracking.Flags & 1) != 0;
        bRightTracked = (R.Tracking.Flags & 2) != 0;
        LPos = R.Tracking.LeftPosition;
        RPos = R.Tracking.RightPosition;

        if (EditGrabSlot >= 0 && (!SlotVisibleInProfile(EditGrabSlot, Profile) || EditGrabSlot >= 8))
        {
            R.FlushHolsterConfig();
            EditGrabSlot = -1;
        }

        if (EditGrabSlot >= 0 && EditGrabSlot < 8)
        {
            if (bEditGrabLeft) { ActivePos = LPos; GrabGrip = R.Tracking.LeftGrip; }
            else { ActivePos = RPos; GrabGrip = R.Tracking.RightGrip; }

            if ((bEditGrabLeft && !bLeftTracked) || (!bEditGrabLeft && !bRightTracked) || GrabGrip < 0.30)
            {
                R.FlushHolsterConfig();
                if (EditClickSound != None && R.PC != None && R.PC.Pawn != None)
                    R.PC.Pawn.PlaySound(EditClickSound, SLOT_Interact, 0.85, , 80.0);
                if (bEditGrabLeft) R.PulseLeft(0.28, 18);
                else R.PulseRight(0.28, 18);
                EditGrabSlot = -1;
            }
            else
            {
                BodyOff = WorldToMannequinOffsetM(ActivePos, MannequinHead, MannequinYaw, RefUnits);
                R.SetSlotOffset(EditGrabSlot, BodyOff, True);
            }
        }

        HoverSlot = -1;
        bHoverLeft = False;
        if (EditGrabSlot < 0)
        {
            BestD = 0.48 * RefUnits;
            for (S = 0; S < 8; S++)
            {
                if (!SlotVisibleInProfile(S, Profile)) continue;
                DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(S), RefUnits);
                PickRad = FClamp(R.GetSlotRadius(S), 0.16, 0.45) * RefUnits;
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
                R.SetSlotRadius(ActiveSlot, NewRad, True);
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
            if (LastToastSlot != ActiveSlot || bResized)
            {
                LastToastSlot = ActiveSlot;
                R.ShowRigToast("3D RIG ALCOVE: " $ R.SlotDisplayName(ActiveSlot),
                    "GRAB RADIUS: " $ CurCm $ " cm  (10-45 cm)",
                    "GRIP: MOVE  |  STICK U/D or TRIG: RESIZE  |  L/R: SPIN", 2.4);
            }
            if (!bGrow && !bShrink && !bResized && EditGrabSlot < 0)
                R.FlushHolsterConfig();
        }
        else
        {
            R.FlushHolsterConfig();
            R.RigEditActiveRadiusCm = 0;
            bEditTrigPrev = False;
            LastToastSlot = -1;
        }
    }
    else
    {
        if (EditGrabSlot >= 0) R.FlushHolsterConfig();
        ResetEditorSelection();
        R.RigEditActiveSlot = -1;
        R.RigEditActiveRadiusCm = 0;
        bEditTrigPrev = False;
    }

    if (EditControlPanel != None)
    {
        EditControlPanel.UpdateControlPanel(MannequinHead, MannequinBaseViewRot, RefUnits, EditGrabSlot >= 0, True, bNear);
        Profile = R.ActiveRigProfile();
    }
    // Spawn & pose Church-Hub-only overhead billboard label + fixed left VR controls/instructions board
    if (AlcoveSign == None || AlcoveSign.bDeleteMe)
    {
        AlcoveSign = Spawn(class'KFVRRigAlcoveSign', self, , MannequinHead);
        if (AlcoveSign != None && !AlcoveSign.Initialize(R)) { AlcoveSign.Destroy(); AlcoveSign = None; }
    }
    if (AlcoveSign != None)
        AlcoveSign.UpdateBillboard(MannequinHead, R.Tracking.HeadPosition, RefUnits);
    if (ControlsBoard == None || ControlsBoard.bDeleteMe)
    {
        ControlsBoard = Spawn(class'KFVRRigControlsBoard', self, , MannequinHead);
        if (ControlsBoard != None && !ControlsBoard.Initialize(R)) { ControlsBoard.Destroy(); ControlsBoard = None; }
    }
    if (ControlsBoard != None)
        ControlsBoard.UpdateBoard(MannequinHead, MannequinBaseViewRot, RefUnits);

    // Render translucent 1:1 grab-zone spheres & anchors on the permanent alcove mannequin
    for (S = 0; S < 8; S++)
    {
        if (!SlotVisibleInProfile(S, Profile))
        {
            if (EditMarkers[S] != None) EditMarkers[S].bHidden = True;
            if (EditSpheres[S] != None) EditSpheres[S].bHidden = True;
            continue;
        }
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(S), RefUnits);
        if (EditMarkers[S] != None)
        {
            EditMarkers[S].SetLocation(DockPos);
            EditMarkers[S].SetRotation(MannequinRot);
            if (S == EditGrabSlot) { EditMarkers[S].Skins[0] = EditGrabColor; EditMarkers[S].SetDrawScale(RefUnits * 0.055 / 100.0); }
            else if (S == EditHoverSlot) { EditMarkers[S].Skins[0] = EditHoverColor; EditMarkers[S].SetDrawScale(RefUnits * 0.052 / 100.0); }
            else
            {
                if (S == 6) EditMarkers[S].Skins[0] = EditFragColor;
                else if (S == 7) EditMarkers[S].Skins[0] = EditAmmoColor;
                else EditMarkers[S].Skins[0] = EditNormalColor;
                EditMarkers[S].SetDrawScale(RefUnits * 0.046 / 100.0);
            }
            EditMarkers[S].SetDrawScale3D(vect(1.0, 1.0, 1.4));
            EditMarkers[S].bHidden = False;
        }
        if (EditSpheres[S] != None)
        {
            EditSpheres[S].SetLocation(DockPos);
            EditSpheres[S].SetRotation(MannequinRot);
            if (S == EditGrabSlot) EditSpheres[S].Skins[0] = EditSphereGrabMat;
            else if (S == EditHoverSlot) EditSpheres[S].Skins[0] = EditSphereHoverMat;
            else if (S == 6) EditSpheres[S].Skins[0] = EditSphereFragMat;
            else if (S == 7) EditSpheres[S].Skins[0] = EditSphereAmmoMat;
            else EditSpheres[S].Skins[0] = EditSphereNormalMat;
            EditSpheres[S].SetDrawScale(R.GetSlotRadius(S) * RefUnits / 100.0);
            EditSpheres[S].SetDrawScale3D(vect(1.0, 1.0, 1.0));
            EditSpheres[S].bHidden = False;
        }
    }

    // Show clean preview weapon models on every visible slot of the permanent alcove mannequin
    // Refresh Slot 6 grenade preview immediately whenever player switches perk class!
    if (PreviewGrenadeKind != PerkGrenadeKindForRig(R))
    {
        PreviewGrenadeKind = PerkGrenadeKindForRig(R);
        PreviewMeshes[6] = None;
        if (PreviewProps[6] != None) { PreviewProps[6].Destroy(); PreviewProps[6] = None; }
    }
    for (Slot = 0; Slot < 7; Slot++)
    {
        if (!SlotVisibleInProfile(Slot, Profile))
        {
            if (PreviewProps[Slot] != None) PreviewProps[Slot].bHidden = True;
            continue;
        }
        if (PreviewMeshes[Slot] == None)
        {
            if (Slot == 6)
                PreviewMeshes[6] = GrenadePickupMeshForKind(PreviewGrenadeKind, PreviewScales[6], SkinOv);
            else
                PreviewMeshes[Slot] = PreviewMeshForSlot(Slot, PreviewScales[Slot]);
        }
        if (PreviewMeshes[Slot] == None) continue;
        if (PreviewProps[Slot] == None)
        {
            PreviewProps[Slot] = Spawn(class'KFVRTraderProp', self, , MannequinHead);
            if (PreviewProps[Slot] != None)
            {
                PreviewProps[Slot].SetupMesh(PreviewMeshes[Slot], PreviewScales[Slot]);
                if (Slot == 6)
                {
                    GrenadePickupMeshForKind(PreviewGrenadeKind, PreviewScales[6], SkinOv);
                    if (SkinOv != None) { PreviewProps[Slot].Skins.Length = 1; PreviewProps[Slot].Skins[0] = SkinOv; }
                    else PreviewProps[Slot].Skins.Length = 0;
                }
            }
        }
        if (PreviewProps[Slot] == None) continue;
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(Slot), RefUnits);
        DockRot = HolsterRotationFor(Slot, MannequinRot, R.bCfgLeftHanded);
        PreviewProps[Slot].SetLocation(DockPos);
        PreviewProps[Slot].SetRotation(DockRot);
        if (Slot == EditHoverSlot || Slot == EditGrabSlot)
        {
            PreviewProps[Slot].SetDrawScale(PreviewScales[Slot] * PropScaleMul * 1.15);
            PreviewProps[Slot].AmbientGlow = 110;
        }
        else
        {
            PreviewProps[Slot].SetDrawScale(PreviewScales[Slot] * PropScaleMul);
            PreviewProps[Slot].AmbientGlow = 36;
        }
        PreviewProps[Slot].bHidden = False;
    }
}

function UpdateLiveSlotVisibility(KFVRWeaponRig R, rotator BodyRot, float Units, int Profile, int HoverIdx, int OffHoverIdx)
{
    local int S, OpPct, HoverSlotA, HoverSlotB;
    local float ScaleOp;
    local vector DockPos;
    OpPct = Clamp(R.CfgRigSlotOpacity, 0, 100);
    if (OpPct <= 0)
    {
        for (S = 0; S < 8; S++)
        {
            if (LiveSpheres[S] != None) LiveSpheres[S].bHidden = True;
        }
        return;
    }
    EnsureEditMarkers(R.PC.Pawn.Location);
    if (LastLiveOpacityPct != OpPct)
    {
        LastLiveOpacityPct = OpPct;
        ScaleOp = float(OpPct) / 100.0;
        LiveSphereNormalCol.Color.R = Clamp(int(8.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereNormalCol.Color.G = Clamp(int(28.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereNormalCol.Color.B = Clamp(int(44.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereNormalCol.Color.A = 255;
        LiveSphereFragCol.Color.R = Clamp(int(10.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereFragCol.Color.G = Clamp(int(44.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereFragCol.Color.B = Clamp(int(16.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereFragCol.Color.A = 255;
        LiveSphereAmmoCol.Color.R = Clamp(int(46.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereAmmoCol.Color.G = Clamp(int(26.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereAmmoCol.Color.B = Clamp(int(8.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereAmmoCol.Color.A = 255;
        LiveSphereHoverCol.Color.R = Clamp(int(56.0 * ScaleOp + 0.5), 2, 255);
        LiveSphereHoverCol.Color.G = Clamp(int(44.0 * ScaleOp + 0.5), 2, 255);
        LiveSphereHoverCol.Color.B = Clamp(int(10.0 * ScaleOp + 0.5), 1, 255);
        LiveSphereHoverCol.Color.A = 255;
    }
    HoverSlotA = -1; HoverSlotB = -1;
    if (HoverIdx >= 0 && HoverIdx < R.InventoryCount) HoverSlotA = R.InventorySlots[HoverIdx];
    if (OffHoverIdx >= 0 && OffHoverIdx < R.InventoryCount) HoverSlotB = R.InventorySlots[OffHoverIdx];

    for (S = 0; S < 8; S++)
    {
        if (LiveSpheres[S] == None) continue;
        if (!SlotVisibleInProfile(S, Profile))
        {
            LiveSpheres[S].bHidden = True;
            continue;
        }
        DockPos = R.DockPosition(S);
        LiveSpheres[S].SetLocation(DockPos);
        LiveSpheres[S].SetRotation(BodyRot);
        if (S == HoverSlotA || S == HoverSlotB) LiveSpheres[S].Skins[0] = LiveSphereHoverMat;
        else if (S == 6) LiveSpheres[S].Skins[0] = LiveSphereFragMat;
        else if (S == 7) LiveSpheres[S].Skins[0] = LiveSphereAmmoMat;
        else LiveSpheres[S].Skins[0] = LiveSphereNormalMat;
        LiveSpheres[S].SetDrawScale(R.GetSlotRadius(S) * Units / 100.0);
        LiveSpheres[S].SetDrawScale3D(vect(1.0, 1.0, 1.0));
        LiveSpheres[S].bHidden = False;
    }
}

function UpdateHolsters(KFVRWeaponRig R, optional float RealDelta)
{
    local int I, Slot, HoverIdx, OffHoverIdx, Profile, NadeKind;
    local int SlotUsed[8];
    local StaticMesh SM;
    local Material NadeSkin;
    local float Sc, Units, EditUnits, D, BestOffD, SlotRad;
    local vector DockPos, HandPos, OffPos, BX, BY, BZ;
    local rotator DockRot, RefBodyRot;
    local KFWeapon W;
    local bool bHeld;

    Rig = R;
    if (RealDelta <= 0.0) RealDelta = 0.016;
    if (R == None || !R.bTracking || R.PC == None || R.PC.Pawn == None || R.PC.Pawn.Health <= 0
        || (R.Trader != None && R.Trader.bOpen) || R.IsModalMenuOpen())
    {
        HideAll();
        return;
    }

    Units = R.Tracking.UnitsPerMetre;
    EditUnits = FMax(Units, ChurchAlcoveMannequinUnits());
    RefBodyRot = R.GetTorsoRotation();
    HandPos = R.DominantHandPosition();
    OffPos = R.OffhandPosition();
    HoverIdx = -1;
    OffHoverIdx = -1;

    if (R.bRigEditMode)
    {
        bPermanentHubActive = False;
        for (I = 0; I < 8; I++)
            if (LiveSpheres[I] != None) LiveSpheres[I].bHidden = True;
        UpdateRigEditor(R, RealDelta);
        if (!R.bRigEditMode) { HideAll(); return; }
        RefBodyRot.Yaw = MannequinYaw;
        RefBodyRot.Pitch = 0;
        RefBodyRot.Roll = 0;
    }
    else if (R.bChurchHubMode)
    {
        UpdatePermanentChurchRigEditor(R, RealDelta);
    }
    else
    {
        HideMannequin();
        ResetEditorSelection();
        R.RigEditActiveSlot = -1; R.RigEditActiveRadiusCm = 0;
        for (I = 0; I < 8; I++)
        {
            if (EditMarkers[I] != None) EditMarkers[I].bHidden = True;
            if (EditSpheres[I] != None) EditSpheres[I].bHidden = True;
        }
    }
    Profile = R.ActiveRigProfile();
    GetAxes(RefBodyRot, BX, BY, BZ);

    if (!R.bRigEditMode && !R.bCfgRigDisabled && R.DominantTracked())
        HoverIdx = R.FindBestHolsterGrabIndex(HandPos);

    if (!R.bRigEditMode && R.OffhandTracked() && (R.OffhandTools == None || !R.OffhandTools.IsHolding()))
    {
        BestOffD = 0.50 * Units;
        for (I = 0; I < R.InventoryCount; I++)
        {
            W = R.InventoryWeapons[I];
            bHeld = (I == R.ActiveIndex && !R.bHolstered);
            if (bHeld || W == None) continue;
            if (R.bCfgRigDisabled)
            {
                if (!(W.Class == class'Frag' && W.AmmoAmount(0) > 0)) continue;
            }
            else if (Syringe(W) == None && !(W.Class == class'Frag' && W.AmmoAmount(0) > 0)) continue;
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

    // Optional live holster slot bubble visibility (controlled by Rig Editor Profiles opacity slider 0%..100%)
    if (!R.bRigEditMode)
        UpdateLiveSlotVisibility(R, RefBodyRot, Units, Profile, HoverIdx, OffHoverIdx);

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
            || (R.DualMelee != None && R.DualMelee.IsHoldingOffhandWeapon(W))
            || (!R.bRigEditMode && W.Class == class'Frag' && W.AmmoAmount(0) <= 0);
        if (bHeld)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }

        Slot = Clamp(R.InventorySlots[I], 0, 7);
        if (!SlotVisibleInProfile(Slot, Profile))
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }
        if (SlotUsed[Slot] >= 2)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }

        NadeKind = PerkGrenadeKindForRig(R);
        NadeSkin = None;
        if (W.Class == class'Frag')
            SM = GrenadePickupMeshForKind(NadeKind, Sc, NadeSkin);
        else
            SM = PickupMeshFor(W, Sc);
        if (SM == None)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }

        if (Props[I] == None)
            Props[I] = Spawn(class'KFVRTraderProp', self, , R.PC.Pawn.Location);
        if (Props[I] == None) continue;

        if (BoundMeshes[I] != SM || BoundClasses[I] != W.Class || (W.Class == class'Frag' && BoundGrenadeKind != NadeKind))
        {
            Props[I].SetupMesh(SM, Sc);
            if (W.Class == class'Frag')
            {
                if (NadeSkin != None) { Props[I].Skins.Length = 1; Props[I].Skins[0] = NadeSkin; }
                else Props[I].Skins.Length = 0;
                BoundGrenadeKind = NadeKind;
            }
            else if (W.PickupClass != None && W.PickupClass.default.Skins.Length > 0)
            {
                Props[I].ApplySkins(W.PickupClass.default.Skins);
            }
            else
            {
                Props[I].Skins.Length = 0;
            }
            BoundMeshes[I] = SM;
            BoundClasses[I] = W.Class;
            BoundScales[I] = Sc;
        }

        if (R.bRigEditMode)
            DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(Slot), EditUnits);
        else
            DockPos = R.DockPosition(Slot);
        if (SlotUsed[Slot] > 0)
            DockPos += BZ * (0.045 * Units * float(SlotUsed[Slot]));
        SlotUsed[Slot]++;

        DockRot = HolsterRotationFor(Slot, RefBodyRot, R.bCfgLeftHanded);
        Props[I].SetLocation(DockPos);
        Props[I].SetRotation(DockRot);
        if (I == HoverIdx || I == OffHoverIdx || (R.bRigEditMode && (Slot == EditHoverSlot || Slot == EditGrabSlot)))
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

    // In modal 3D Rig Edit Mode, show preview weapon/frag models ONLY for empty slots visible in the active profile!
    // (In permanent Church Hub mode, UpdatePermanentChurchRigEditor manages PreviewProps[0..6] independently.)
    if (!bPermanentHubActive)
    {
    NadeKind = PerkGrenadeKindForRig(R);
    if (PreviewGrenadeKind != NadeKind)
    {
        PreviewGrenadeKind = NadeKind;
        PreviewMeshes[6] = None;
        if (PreviewProps[6] != None) { PreviewProps[6].Destroy(); PreviewProps[6] = None; }
    }
    for (Slot = 0; Slot < 7; Slot++)
    {
        if (!R.bRigEditMode || SlotUsed[Slot] > 0 || !SlotVisibleInProfile(Slot, Profile))
        {
            if (PreviewProps[Slot] != None) PreviewProps[Slot].bHidden = True;
            continue;
        }
        if (PreviewMeshes[Slot] == None)
        {
            if (Slot == 6)
                PreviewMeshes[6] = GrenadePickupMeshForKind(PreviewGrenadeKind, PreviewScales[6], NadeSkin);
            else
                PreviewMeshes[Slot] = PreviewMeshForSlot(Slot, PreviewScales[Slot]);
        }
        if (PreviewMeshes[Slot] == None) continue;
        if (PreviewProps[Slot] == None)
        {
            PreviewProps[Slot] = Spawn(class'KFVRTraderProp', self, , R.PC.Pawn.Location);
            if (PreviewProps[Slot] != None)
            {
                PreviewProps[Slot].SetupMesh(PreviewMeshes[Slot], PreviewScales[Slot]);
                if (Slot == 6)
                {
                    GrenadePickupMeshForKind(PreviewGrenadeKind, PreviewScales[6], NadeSkin);
                    if (NadeSkin != None) { PreviewProps[Slot].Skins.Length = 1; PreviewProps[Slot].Skins[0] = NadeSkin; }
                    else PreviewProps[Slot].Skins.Length = 0;
                }
            }
        }
        if (PreviewProps[Slot] == None) continue;
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(Slot), EditUnits);
        DockRot = HolsterRotationFor(Slot, RefBodyRot, R.bCfgLeftHanded);
        PreviewProps[Slot].SetLocation(DockPos);
        PreviewProps[Slot].SetRotation(DockRot);
        if (Slot == EditHoverSlot || Slot == EditGrabSlot)
        {
            PreviewProps[Slot].SetDrawScale(PreviewScales[Slot] * (EditUnits / 50.0) * 1.15);
            PreviewProps[Slot].AmbientGlow = 110;
        }
        else
        {
            PreviewProps[Slot].SetDrawScale(PreviewScales[Slot] * (EditUnits / 50.0));
            PreviewProps[Slot].AmbientGlow = 36;
        }
        PreviewProps[Slot].bHidden = False;
    }
    }
}

function Destroyed()
{
    local int I;
    for (I = 0; I < 16; I++)
        if (Props[I] != None) { Props[I].Destroy(); Props[I] = None; }
    for (I = 0; I < 7; I++)
        if (PreviewProps[I] != None) { PreviewProps[I].Destroy(); PreviewProps[I] = None; }
    if (RigMannequin != None) { RigMannequin.Skins[0] = None; RigMannequin.Destroy(); RigMannequin = None; }
    if (MannequinAmmoProp != None) { MannequinAmmoProp.Destroy(); MannequinAmmoProp = None; }
    if (EditControlPanel != None) { EditControlPanel.Destroy(); EditControlPanel = None; }
    if (AlcoveSign != None) { AlcoveSign.Destroy(); AlcoveSign = None; }
    if (ControlsBoard != None) { ControlsBoard.Destroy(); ControlsBoard = None; }
    if (MannequinMat != None) { MannequinMat.Material = None; MannequinMat = None; }
    for (I = 0; I < 8; I++)
    {
        if (EditMarkers[I] != None) { EditMarkers[I].Skins[0] = None; EditMarkers[I].Destroy(); EditMarkers[I] = None; }
        if (EditSpheres[I] != None) { EditSpheres[I].Skins[0] = None; EditSpheres[I].Destroy(); EditSpheres[I] = None; }
        if (LiveSpheres[I] != None) { LiveSpheres[I].Skins[0] = None; LiveSpheres[I].Destroy(); LiveSpheres[I] = None; }
    }
    if (EditSphereNormalMat != None) { EditSphereNormalMat.Material = None; EditSphereNormalMat = None; }
    if (EditSphereFragMat != None) { EditSphereFragMat.Material = None; EditSphereFragMat = None; }
    if (EditSphereAmmoMat != None) { EditSphereAmmoMat.Material = None; EditSphereAmmoMat = None; }
    if (EditSphereHoverMat != None) { EditSphereHoverMat.Material = None; EditSphereHoverMat = None; }
    if (EditSphereGrabMat != None) { EditSphereGrabMat.Material = None; EditSphereGrabMat = None; }
    if (LiveSphereNormalMat != None) { LiveSphereNormalMat.Material = None; LiveSphereNormalMat = None; }
    if (LiveSphereFragMat != None) { LiveSphereFragMat.Material = None; LiveSphereFragMat = None; }
    if (LiveSphereAmmoMat != None) { LiveSphereAmmoMat.Material = None; LiveSphereAmmoMat = None; }
    if (LiveSphereHoverMat != None) { LiveSphereHoverMat.Material = None; LiveSphereHoverMat = None; }
    EditNormalColor = None; EditFragColor = None; EditAmmoColor = None; EditHoverColor = None; EditGrabColor = None;
    EditSphereNormalCol = None; EditSphereFragCol = None; EditSphereAmmoCol = None; EditSphereHoverCol = None; EditSphereGrabCol = None;
    LiveSphereNormalCol = None; LiveSphereFragCol = None; LiveSphereAmmoCol = None; LiveSphereHoverCol = None;
    Super.Destroyed();
}

defaultproperties
{
    BoundGrenadeKind=-1
    PreviewGrenadeKind=-1
    LastHoverIndex=-1
    LastOffhandHoverIndex=-1
    EditHoverSlot=-1
    EditGrabSlot=-1
    LastToastSlot=-1
    RemoteRole=ROLE_None
}
