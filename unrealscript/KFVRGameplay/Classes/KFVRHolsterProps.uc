// Renders the player's actual Killing Floor 3D weapon pickup meshes directly on
// their VR body holster docks (hips, chest rig, back/shoulders) whenever a weapon is
// not currently held in-hand, with subtle tactile brush haptics on hand hover and a
// rotatable life-size 3D Survivor Mannequin Rig Editor so you can spin the character
// 360 degrees to visually drag AND resize grab-zone radii for all 8 slots (including back!).
class KFVRHolsterProps extends Info;
#exec STATICMESH IMPORT NAME=KFVRZoneSphere FILE=Models\KFVRZoneSphere.lwo

var KFVRWeaponRig Rig;
var KFVRTraderProp Props[16];
var StaticMesh BoundMeshes[16];
var class<KFWeapon> BoundClasses[16];
var float BoundScales[16];
var int LastHoverIndex, LastOffhandHoverIndex;

// Interactive 3D Character Mannequin Rig / Holster Editor state
var KFVRHoloFrame RigMannequin;
var KFVRHoloFrame MannequinBase;
var ConstantColor MannequinBaseCol;
var KFVRAmmoSupplyVisual MannequinAmmoProp;
var KFVRTraderProp PreviewProps[7];
var StaticMesh PreviewMeshes[7];
var float PreviewScales[7];
var Mesh MannequinLinkedMesh;
var bool bMannequinArmCalibrated, bMannequinSpineCalibrated;
var vector ManLUppX, ManLUppY, ManLUppZ, ManLForeX, ManLForeY, ManLForeZ, ManLPalmX, ManLPalmY, ManLPalmZ;
var vector ManRUppX, ManRUppY, ManRUppZ, ManRForeX, ManRForeY, ManRForeZ, ManRPalmX, ManRPalmY, ManRPalmZ;
var vector ManSp1X, ManSp1Y, ManSp1Z, ManSp2X, ManSp2Y, ManSp2Z, ManSp3X, ManSp3Y, ManSp3Z;
var vector ManRibX, ManRibY, ManRibZ, ManNeckX, ManNeckY, ManNeckZ, ManHeadX, ManHeadY, ManHeadZ;
var vector MannequinOrigin, MannequinHead;
var int MannequinYaw;
var bool bMannequinInit, bIntroToastShown;
var KFVRHoloFrame EditMarkers[8];
var KFVRHoloFrame EditSpheres[8];
var ConstantColor EditNormalColor, EditFragColor, EditAmmoColor, EditHoverColor, EditGrabColor;
var ConstantColor EditSphereNormalCol, EditSphereFragCol, EditSphereAmmoCol, EditSphereHoverCol, EditSphereGrabCol;
var FinalBlend EditSphereNormalMat, EditSphereFragMat, EditSphereAmmoMat, EditSphereHoverMat, EditSphereGrabMat;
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
    if (W.Class == class'Frag')
    {
        if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.explosive.Frag_pickup", class'StaticMesh', True));
        if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_pickups_Trip.Frag_pickup", class'StaticMesh', True));
        if (SM == None) SM = StaticMesh(DynamicLoadObject("KF_generic_sm.pickups.Frag_Pickup", class'StaticMesh', True));
        OutScale = 1.05;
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
// Spinning MannequinYaw 360 deg rotates all 8 holster anchors cleanly with the character
// while preserving exact 1:1 body-relative offsets in KFVRWeaponRig.CfgSlotPos[0..7]!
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
        OutScale = 1.05;
    }
    return SM;
}

function HideMannequin()
{
    local int I;
    bMannequinInit = False;
    bIntroToastShown = False;
    if (RigMannequin != None) RigMannequin.bHidden = True;
    if (MannequinBase != None) MannequinBase.bHidden = True;
    if (MannequinAmmoProp != None) MannequinAmmoProp.HideDisplay();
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
    }
    HideMannequin();
    LastHoverIndex = -1;
    LastOffhandHoverIndex = -1;
    EditHoverSlot = -1;
    EditGrabSlot = -1;
    LastToastSlot = -1;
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
        // Sleek translucent cyan holster container volume (clearly visible without washing out mannequin!)
        EditSphereNormalCol = new(None) class'ConstantColor';
        EditSphereNormalCol.Color.R = 5; EditSphereNormalCol.Color.G = 18; EditSphereNormalCol.Color.B = 28; EditSphereNormalCol.Color.A = 255;
        EditSphereNormalMat = new(None) class'FinalBlend';
        EditSphereNormalMat.Material = EditSphereNormalCol;
        EditSphereNormalMat.FrameBufferBlending = FB_Translucent;
        EditSphereNormalMat.ZTest = True;
        EditSphereNormalMat.ZWrite = False;
        EditSphereNormalMat.TwoSided = False;
    }
    if (EditSphereFragCol == None)
    {
        // Distinct tactical green container sphere for Slot 6 (Chest Frag Grenade)
        EditSphereFragCol = new(None) class'ConstantColor';
        EditSphereFragCol.Color.R = 8; EditSphereFragCol.Color.G = 32; EditSphereFragCol.Color.B = 12; EditSphereFragCol.Color.A = 255;
        EditSphereFragMat = new(None) class'FinalBlend';
        EditSphereFragMat.Material = EditSphereFragCol;
        EditSphereFragMat.FrameBufferBlending = FB_Translucent;
        EditSphereFragMat.ZTest = True;
        EditSphereFragMat.ZWrite = False;
        EditSphereFragMat.TwoSided = False;
    }
    if (EditSphereAmmoCol == None)
    {
        // Distinct tactical amber/orange container sphere for Slot 7 (Ammo Pouch)
        EditSphereAmmoCol = new(None) class'ConstantColor';
        EditSphereAmmoCol.Color.R = 34; EditSphereAmmoCol.Color.G = 20; EditSphereAmmoCol.Color.B = 6; EditSphereAmmoCol.Color.A = 255;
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
        EditSphereHoverCol.Color.R = 38; EditSphereHoverCol.Color.G = 28; EditSphereHoverCol.Color.B = 6; EditSphereHoverCol.Color.A = 255;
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
        EditSphereGrabCol.Color.R = 10; EditSphereGrabCol.Color.G = 40; EditSphereGrabCol.Color.B = 18; EditSphereGrabCol.Color.A = 255;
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
    }
}

function CalibrateMannequinArms()
{
    local coords CLU, CLF, CLP, CRU, CRF, CRP;
    local coords CS1, CS2, CS3, CRib, CN, CH;
    local vector FX, FY, FZ, Dir, UpRef, FwdRef;
    bMannequinArmCalibrated = False;
    bMannequinSpineCalibrated = False;
    if (RigMannequin == None || RigMannequin.Mesh == None) return;

    RigMannequin.SetBoneDirection('CHR_Spine1', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_Spine2', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_Spine3', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_Ribcage', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_Neck', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_Head', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_LArmUpper', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_LArmForeArm', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_LArmPalm', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_RArmUpper', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_RArmForeArm', rot(0,0,0), , 0.0, 1);
    RigMannequin.SetBoneDirection('CHR_RArmPalm', rot(0,0,0), , 0.0, 1);
    RigMannequin.BoneRefresh();

    // Calibrate spine, ribcage, neck, and head bind bases so we can completely straighten
    // KF1's hunched-over Idle_Rest combat crouch into a tall, upright standing T-pose!
    CS1  = RigMannequin.GetBoneCoords('CHR_Spine1');
    CS2  = RigMannequin.GetBoneCoords('CHR_Spine2');
    CS3  = RigMannequin.GetBoneCoords('CHR_Spine3');
    CRib = RigMannequin.GetBoneCoords('CHR_Ribcage');
    CN   = RigMannequin.GetBoneCoords('CHR_Neck');
    CH   = RigMannequin.GetBoneCoords('CHR_Head');
    FwdRef = vect(1, 0, 0);
    if (VSize(CS2.Origin - CS1.Origin) >= 1.5 && VSize(CS3.Origin - CS2.Origin) >= 1.5
        && VSize(CRib.Origin - CS3.Origin) >= 1.5 && VSize(CN.Origin - CRib.Origin) >= 1.5
        && VSize(CH.Origin - CN.Origin) >= 1.5)
    {
        class'KFVRBodyIKMath'.static.MakeFrame(Normal(CS2.Origin - CS1.Origin), FwdRef, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CS1, FX, FY, FZ, ManSp1X, ManSp1Y, ManSp1Z);

        class'KFVRBodyIKMath'.static.MakeFrame(Normal(CS3.Origin - CS2.Origin), FwdRef, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CS2, FX, FY, FZ, ManSp2X, ManSp2Y, ManSp2Z);

        class'KFVRBodyIKMath'.static.MakeFrame(Normal(CRib.Origin - CS3.Origin), FwdRef, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CS3, FX, FY, FZ, ManSp3X, ManSp3Y, ManSp3Z);

        class'KFVRBodyIKMath'.static.MakeFrame(Normal(CN.Origin - CRib.Origin), FwdRef, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CRib, FX, FY, FZ, ManRibX, ManRibY, ManRibZ);

        class'KFVRBodyIKMath'.static.MakeFrame(Normal(CH.Origin - CN.Origin), FwdRef, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CN, FX, FY, FZ, ManNeckX, ManNeckY, ManNeckZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CH, FX, FY, FZ, ManHeadX, ManHeadY, ManHeadZ);
        bMannequinSpineCalibrated = True;
    }

    CLU = RigMannequin.GetBoneCoords('CHR_LArmUpper');
    CLF = RigMannequin.GetBoneCoords('CHR_LArmForeArm');
    CLP = RigMannequin.GetBoneCoords('CHR_LArmPalm');
    CRU = RigMannequin.GetBoneCoords('CHR_RArmUpper');
    CRF = RigMannequin.GetBoneCoords('CHR_RArmForeArm');
    CRP = RigMannequin.GetBoneCoords('CHR_RArmPalm');
    if (VSize(CLF.Origin - CLU.Origin) < 4.0 || VSize(CLP.Origin - CLF.Origin) < 4.0
        || VSize(CRF.Origin - CRU.Origin) < 4.0 || VSize(CRP.Origin - CRF.Origin) < 4.0)
        return;

    UpRef = vect(0, 0, 1);
    Dir = Normal(CLF.Origin - CLU.Origin);
    class'KFVRBodyIKMath'.static.MakeFrame(Dir, UpRef, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLU, FX, FY, FZ, ManLUppX, ManLUppY, ManLUppZ);

    Dir = Normal(CLP.Origin - CLF.Origin);
    class'KFVRBodyIKMath'.static.MakeFrame(Dir, UpRef, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLF, FX, FY, FZ, ManLForeX, ManLForeY, ManLForeZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLP, FX, FY, FZ, ManLPalmX, ManLPalmY, ManLPalmZ);

    Dir = Normal(CRF.Origin - CRU.Origin);
    class'KFVRBodyIKMath'.static.MakeFrame(Dir, UpRef, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRU, FX, FY, FZ, ManRUppX, ManRUppY, ManRUppZ);

    Dir = Normal(CRP.Origin - CRF.Origin);
    class'KFVRBodyIKMath'.static.MakeFrame(Dir, UpRef, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRF, FX, FY, FZ, ManRForeX, ManRForeY, ManRForeZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRP, FX, FY, FZ, ManRPalmX, ManRPalmY, ManRPalmZ);

    bMannequinArmCalibrated = True;
}

function ApplyMannequinTPose(rotator MRot)
{
    local vector MX, MY, MZ, FX, FY, FZ;
    local rotator OutRot;
    if (RigMannequin == None || !bMannequinArmCalibrated) return;
    GetAxes(MRot, MX, MY, MZ);

    // 1. Straighten spine, chest/ribcage, neck, and head vertically upright (+MZ, facing +MX)
    // so the mannequin stands tall and chest-forward with ZERO hunched-over combat stoop!
    if (bMannequinSpineCalibrated)
    {
        class'KFVRBodyIKMath'.static.MakeFrame(MZ, MX, FX, FY, FZ);
        OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManSp1X, ManSp1Y, ManSp1Z);
        RigMannequin.SetBoneDirection('CHR_Spine1', OutRot, , 1.0, 1);
        OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManSp2X, ManSp2Y, ManSp2Z);
        RigMannequin.SetBoneDirection('CHR_Spine2', OutRot, , 1.0, 1);
        OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManSp3X, ManSp3Y, ManSp3Z);
        RigMannequin.SetBoneDirection('CHR_Spine3', OutRot, , 1.0, 1);
        OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManRibX, ManRibY, ManRibZ);
        RigMannequin.SetBoneDirection('CHR_Ribcage', OutRot, , 1.0, 1);
        OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManNeckX, ManNeckY, ManNeckZ);
        RigMannequin.SetBoneDirection('CHR_Neck', OutRot, , 1.0, 1);
        OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManHeadX, ManHeadY, ManHeadZ);
        RigMannequin.SetBoneDirection('CHR_Head', OutRot, , 1.0, 1);
    }

    // 2. Crisp static T-pose arms: left straight out along -MY, right straight out along +MY!
    class'KFVRBodyIKMath'.static.MakeFrame(Normal(-MY), MZ, FX, FY, FZ);
    OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManLUppX, ManLUppY, ManLUppZ);
    RigMannequin.SetBoneDirection('CHR_LArmUpper', OutRot, , 1.0, 1);
    OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManLForeX, ManLForeY, ManLForeZ);
    RigMannequin.SetBoneDirection('CHR_LArmForeArm', OutRot, , 1.0, 1);
    OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManLPalmX, ManLPalmY, ManLPalmZ);
    RigMannequin.SetBoneDirection('CHR_LArmPalm', OutRot, , 1.0, 1);

    class'KFVRBodyIKMath'.static.MakeFrame(Normal(MY), MZ, FX, FY, FZ);
    OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManRUppX, ManRUppY, ManRUppZ);
    RigMannequin.SetBoneDirection('CHR_RArmUpper', OutRot, , 1.0, 1);
    OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManRForeX, ManRForeY, ManRForeZ);
    RigMannequin.SetBoneDirection('CHR_RArmForeArm', OutRot, , 1.0, 1);
    OutRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, ManRPalmX, ManRPalmY, ManRPalmZ);
    RigMannequin.SetBoneDirection('CHR_RArmPalm', OutRot, , 1.0, 1);
}

function EnsureMannequin(KFVRWeaponRig R)
{
    local Pawn P;
    local int I;
    if (R == None || R.PC == None || R.PC.Pawn == None) return;
    P = R.PC.Pawn;
    if (RigMannequin == None || RigMannequin.bDeleteMe)
    {
        RigMannequin = Spawn(class'KFVRHoloFrame', self, , P.Location);
        MannequinLinkedMesh = None;
        bMannequinArmCalibrated = False;
    }
    if (RigMannequin != None && P.Mesh != None)
    {
        RigMannequin.Skins.Length = P.Skins.Length;
        for (I = 0; I < P.Skins.Length; I++)
            RigMannequin.Skins[I] = P.Skins[I];
        RigMannequin.SetDrawScale(P.DrawScale);
        RigMannequin.SetDrawScale3D(P.DrawScale3D);
        RigMannequin.PrePivot = P.PrePivot;
        RigMannequin.bUnlit = False;
        RigMannequin.AmbientGlow = 46;

        if (MannequinLinkedMesh != P.Mesh)
        {
            RigMannequin.SetDrawType(DT_Mesh);
            RigMannequin.LinkMesh(P.Mesh);
            MannequinLinkedMesh = P.Mesh;
            bMannequinArmCalibrated = False;
            // Freeze animation completely static at frame 0 (rate 0.0 -> zero idle sway,
            // while keeping UE2.5's skeletal bone evaluator alive for SetBoneDirection T-pose!)
            if (RigMannequin.HasAnim('Idle_Rest')) RigMannequin.PlayAnim('Idle_Rest', 0.0, 0.0);
            else if (RigMannequin.HasAnim('Idle_Knife')) RigMannequin.PlayAnim('Idle_Knife', 0.0, 0.0);
            else if (RigMannequin.HasAnim('Idle_Pistol')) RigMannequin.PlayAnim('Idle_Pistol', 0.0, 0.0);
            else if (RigMannequin.HasAnim('Idle_Rifle')) RigMannequin.PlayAnim('Idle_Rifle', 0.0, 0.0);
            RigMannequin.SetAnimFrame(0.0);
            RigMannequin.bHidden = False;
            RigMannequin.SetLocation(P.Location);
            RigMannequin.SetRotation(rot(0, 0, 0));
            CalibrateMannequinArms();
        }
    }
    if (MannequinBaseCol == None)
    {
        MannequinBaseCol = new(None) class'ConstantColor';
        MannequinBaseCol.Color.R = 72; MannequinBaseCol.Color.G = 22; MannequinBaseCol.Color.B = 26; MannequinBaseCol.Color.A = 255;
    }
    if (MannequinBase == None || MannequinBase.bDeleteMe)
    {
        MannequinBase = Spawn(class'KFVRHoloFrame', self, , P.Location);
        if (MannequinBase != None)
        {
            MannequinBase.SetStaticMesh(StaticMesh'KFVRZoneSphere');
            MannequinBase.Skins[0] = MannequinBaseCol;
            MannequinBase.bUnlit = True;
            MannequinBase.bHidden = True;
        }
    }
    if (MannequinAmmoProp == None || MannequinAmmoProp.bDeleteMe)
    {
        MannequinAmmoProp = Spawn(class'KFVRAmmoSupplyVisual', self, , P.Location);
        if (MannequinAmmoProp != None && !MannequinAmmoProp.Initialize())
        {
            MannequinAmmoProp.Destroy();
            MannequinAmmoProp = None;
        }
    }
}

function UpdateRigEditor(KFVRWeaponRig R, float RealDelta)
{
    local int S, HoverSlot, ActiveSlot, CurCm;
    local float Units, BestD, D, GrabGrip, PickRad, CurRad, NewRad, TrigVal, EyeHeightUU;
    local vector LPos, RPos, ActivePos, DockPos, BodyOff, Fwd, Right, Up, BasePos;
    local rotator MannequinRot, ViewRot;
    local bool bLeftTracked, bRightTracked, bHoverLeft, bGrow, bShrink, bSpinLeft, bSpinRight, bTrigDown, bActiveLeft, bResized;

    EnsureEditMarkers(R.PC.Pawn.Location);
    EnsureMannequin(R);
    Units = R.Tracking.UnitsPerMetre;
    EyeHeightUU = 33.0;
    if (R.PC != None && R.PC.Pawn != None)
        EyeHeightUU = FClamp(R.PC.Pawn.BaseEyeHeight, 26.0, 42.0);

    // Anchor the life-size 3D Survivor Mannequin right in front of the player at effortless arm's reach
    // (0.82 m ahead, facing the player initially; re-anchors if player walks > 3.5 m away).
    if (!bMannequinInit || VSize(R.Tracking.HeadPosition - MannequinHead) > 3.5 * Units)
    {
        ViewRot = R.GetViewForwardRotation();
        ViewRot.Pitch = 0; ViewRot.Roll = 0;
        GetAxes(ViewRot, Fwd, Right, Up);
        Fwd.Z = 0.0;
        if (VSize(Fwd) < 0.1) Fwd = vect(1, 0, 0);
        else Fwd = Normal(Fwd);
        MannequinHead = R.Tracking.HeadPosition + Fwd * (0.82 * Units);
        MannequinOrigin = MannequinHead;
        MannequinOrigin.Z -= EyeHeightUU;
        MannequinYaw = (ViewRot.Yaw + 32768) & 65535;
        bMannequinInit = True;
    }

    if (!bIntroToastShown)
    {
        bIntroToastShown = True;
        R.ShowRigToast("3D CHARACTER RIG EDITOR",
            "TURN STICK L/R: SPIN 360 DEG   |   GRIP: MOVE SLOT",
            "STICK UP/DN or TRIG: RESIZE ZONE   |   B: DONE", 5.5);
    }

    // Smoothly spin the 3D character mannequin 360 degrees with Turn-Stick LEFT/RIGHT
    // so you can spin it around to easily edit BACK PRIMARY & BACK MELEE holsters!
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
        RigMannequin.SetLocation(MannequinOrigin);
        RigMannequin.SetRotation(MannequinRot);
        RigMannequin.SetAnimFrame(0.0);
        if (!bMannequinArmCalibrated)
            CalibrateMannequinArms();
        ApplyMannequinTPose(MannequinRot);
    }
    if (MannequinBase != None)
    {
        BasePos = MannequinOrigin;
        if (R.PC != None && R.PC.Pawn != None && R.PC.Pawn.CollisionHeight > 10.0)
            BasePos.Z -= R.PC.Pawn.CollisionHeight;
        else
            BasePos.Z -= 44.0;
        MannequinBase.SetLocation(BasePos);
        MannequinBase.SetRotation(MannequinRot);
        MannequinBase.SetDrawScale(Units * 0.42 / 100.0);
        MannequinBase.SetDrawScale3D(vect(1.0, 1.0, 0.04));
        MannequinBase.bHidden = False;
    }
    if (MannequinAmmoProp != None)
    {
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(7), Units);
        MannequinAmmoProp.AmbientGlow = 72;
        MannequinAmmoProp.PoseAt(DockPos, MannequinRot, Units);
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
            BodyOff = WorldToMannequinOffsetM(ActivePos, MannequinHead, MannequinYaw, Units);
            R.SetSlotOffset(EditGrabSlot, BodyOff, True);
        }
    }

    HoverSlot = -1;
    bHoverLeft = False;
    if (EditGrabSlot < 0)
    {
        BestD = 0.48 * Units;
        for (S = 0; S < 8; S++)
        {
            DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(S), Units);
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

    // Live grab-zone radius adjustment for whichever mannequin slot is hovered OR grabbed!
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

    // Render translucent 1:1 grab-zone spheres AND solid center anchors at ALL 8 slots
    // directly on the 3D Character Mannequin so chest, hips, AND back zones are crystal clear!
    for (S = 0; S < 8; S++)
    {
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(S), Units);
        if (EditMarkers[S] != None)
        {
            EditMarkers[S].SetLocation(DockPos);
            EditMarkers[S].SetRotation(MannequinRot);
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
                if (S == 6) EditMarkers[S].Skins[0] = EditFragColor;
                else if (S == 7) EditMarkers[S].Skins[0] = EditAmmoColor;
                else EditMarkers[S].Skins[0] = EditNormalColor;
                EditMarkers[S].SetDrawScale(Units * 0.046 / 100.0);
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
    local rotator DockRot, RefBodyRot;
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
    RefBodyRot = R.GetTorsoRotation();
    HandPos = R.DominantHandPosition();
    OffPos = R.OffhandPosition();
    HoverIdx = -1;
    OffHoverIdx = -1;

    if (R.bRigEditMode)
    {
        UpdateRigEditor(R, RealDelta);
        RefBodyRot.Yaw = MannequinYaw;
        RefBodyRot.Pitch = 0;
        RefBodyRot.Roll = 0;
    }
    else
    {
        HideMannequin();
        EditHoverSlot = -1; EditGrabSlot = -1; LastToastSlot = -1;
        R.RigEditActiveSlot = -1; R.RigEditActiveRadiusCm = 0;
        for (I = 0; I < 8; I++)
        {
            if (EditMarkers[I] != None) EditMarkers[I].bHidden = True;
            if (EditSpheres[I] != None) EditSpheres[I].bHidden = True;
        }
    }
    GetAxes(RefBodyRot, BX, BY, BZ);

    // Identify which holstered weapon the dominant hand is hovering closest to using per-slot grab radius
    // (disabled when Body Rig is turned OFF for Weapon-Wheel-Only play!)
    if (!R.bRigEditMode && !R.bCfgRigDisabled && R.DominantTracked())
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
        // When Body Rig is OFF (Weapon Wheel Only mode), hide weapon holsters (Slots 0..5)
        // while still keeping center-chest Frag Grenades (Slot 6) visible and grabbable!
        if (!R.bRigEditMode && R.bCfgRigDisabled && Slot != 6)
        {
            if (Props[I] != None) Props[I].bHidden = True;
            continue;
        }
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
            Props[I] = Spawn(class'KFVRTraderProp', self, , R.PC.Pawn.Location);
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

        if (R.bRigEditMode)
            DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(Slot), Units);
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

    // In 3D Mannequin Rig Edit Mode, populate any empty weapon slot (e.g. Back Primary SCAR-H or
    // Left Hip Deagle in the Safe Room) with a crisp preview model so you can position ALL holsters!
    for (Slot = 0; Slot < 7; Slot++)
    {
        if (!R.bRigEditMode || SlotUsed[Slot] > 0)
        {
            if (PreviewProps[Slot] != None) PreviewProps[Slot].bHidden = True;
            continue;
        }
        if (PreviewMeshes[Slot] == None)
            PreviewMeshes[Slot] = PreviewMeshForSlot(Slot, PreviewScales[Slot]);
        if (PreviewMeshes[Slot] == None) continue;
        if (PreviewProps[Slot] == None)
        {
            PreviewProps[Slot] = Spawn(class'KFVRTraderProp', self, , R.PC.Pawn.Location);
            if (PreviewProps[Slot] != None)
                PreviewProps[Slot].SetupMesh(PreviewMeshes[Slot], PreviewScales[Slot]);
        }
        if (PreviewProps[Slot] == None) continue;
        DockPos = MannequinSlotWorldPos(MannequinHead, MannequinYaw, R.GetSlotOffset(Slot), Units);
        DockRot = HolsterRotationFor(Slot, RefBodyRot, R.bCfgLeftHanded);
        PreviewProps[Slot].SetLocation(DockPos);
        PreviewProps[Slot].SetRotation(DockRot);
        if (Slot == EditHoverSlot || Slot == EditGrabSlot)
        {
            PreviewProps[Slot].SetDrawScale(PreviewScales[Slot] * 1.15);
            PreviewProps[Slot].AmbientGlow = 110;
        }
        else
        {
            PreviewProps[Slot].SetDrawScale(PreviewScales[Slot]);
            PreviewProps[Slot].AmbientGlow = 36;
        }
        PreviewProps[Slot].bHidden = False;
    }
}

function Destroyed()
{
    local int I;
    for (I = 0; I < 16; I++)
        if (Props[I] != None) { Props[I].Destroy(); Props[I] = None; }
    for (I = 0; I < 7; I++)
        if (PreviewProps[I] != None) { PreviewProps[I].Destroy(); PreviewProps[I] = None; }
    if (RigMannequin != None) { RigMannequin.Destroy(); RigMannequin = None; }
    if (MannequinBase != None) { MannequinBase.Skins[0] = None; MannequinBase.Destroy(); MannequinBase = None; }
    if (MannequinAmmoProp != None) { MannequinAmmoProp.Destroy(); MannequinAmmoProp = None; }
    MannequinBaseCol = None;
    MannequinLinkedMesh = None;
    for (I = 0; I < 8; I++)
    {
        if (EditMarkers[I] != None) { EditMarkers[I].Skins[0] = None; EditMarkers[I].Destroy(); EditMarkers[I] = None; }
        if (EditSpheres[I] != None) { EditSpheres[I].Skins[0] = None; EditSpheres[I].Destroy(); EditSpheres[I] = None; }
    }
    if (EditSphereNormalMat != None) { EditSphereNormalMat.Material = None; EditSphereNormalMat = None; }
    if (EditSphereFragMat != None) { EditSphereFragMat.Material = None; EditSphereFragMat = None; }
    if (EditSphereAmmoMat != None) { EditSphereAmmoMat.Material = None; EditSphereAmmoMat = None; }
    if (EditSphereHoverMat != None) { EditSphereHoverMat.Material = None; EditSphereHoverMat = None; }
    if (EditSphereGrabMat != None) { EditSphereGrabMat.Material = None; EditSphereGrabMat = None; }
    EditNormalColor = None; EditFragColor = None; EditAmmoColor = None; EditHoverColor = None; EditGrabColor = None;
    EditSphereNormalCol = None; EditSphereFragCol = None; EditSphereAmmoCol = None; EditSphereHoverCol = None; EditSphereGrabCol = None;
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
