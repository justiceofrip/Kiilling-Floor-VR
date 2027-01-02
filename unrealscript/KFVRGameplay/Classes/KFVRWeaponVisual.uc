// A world actor is required: the ordinary KF first-person overlay is not part of
// the independent stereo world views. Asset coordinates are measured at runtime.
class KFVRWeaponVisual extends Actor;
#exec STATICMESH IMPORT NAME=KFVRBullpupHandle FILE=Models\KFVRBullpupHandle.lwo
var Weapon SourceWeapon;
var KFVRMagazineGrip MagazineGrip;
var KFVRMagazineSocket MagazineSocket;
var vector InsertionAxis,InsertionX,InsertionY;
var float InsertionSampleTravel,InsertionEndDistance,InsertionRestError;
var bool bInsertionCalibrated,bInsertionFailed;
var coords GripPose[32]; // Left palm + 15 joints, then right palm + 15 joints.
var bool bLeftGripPose,bRightGripPose,bLeftPalmPose,bRightPalmPose,bPistolLeftGripValid;
var float LeftPalmSpan,RightPalmSpan;
var vector BladeAxis,ToolAxis;
var bool bToolAligned;
var vector ToolFrameX,ToolFrameY,ToolFrameZ,MeasuredToolAxis;
var bool bOffhandGun;
var name TipBone;
var vector PalmLocal, TipLocal, MagazineLocal, SlideLocal;
var float ModelUnitsPerMetre, BoneTranslationScale;
var vector MagazineX,MagazineY,MagazineZ,SupportLocal;
var coords MagazineTranslationFrame,ActionTranslationFrame;
var bool bMagazineTranslationFrame,bActionTranslationFrame;
var vector MeasuredActionPosition;
var vector MeasuredMagazinePosition,MeasuredMagazineX,MeasuredMagazineY,MeasuredMagazineZ;
var bool bCalibrated,bTranslationCalibrated,bTranslationProbe,bPhysicalProfile;
var bool bMagazineProfile,bActionProfile,bVirtualActionProfile;
var KFVRHoloFrame VirtualActionProp;
var FinalBlend VirtualActionMat;
var bool bFeedOnSeat,bHiddenTranslationCalibrated;
var bool bGenericTipFallback,bGenericOffhandSupport;
var name MagazineBone,ActionBone;
var float ActionTravelMetres, FireBlowback;
var bool bBlowbackActive, bDualAnimActive, bGenericMagAnimActive;
var vector ActionPalmOffset,ActionPullAxis;
// Runtime auto-discovered reload bones & 3-axis local calibration for ALL non-profiled KF1 weapons!
var name GenMagBone, GenActionBone, GenSecActionBone;
var vector GenMagLocal, GenMagX, GenMagY, GenMagZ, GenActionLocal, GenSecActionLocal;
var vector GenMagBasisX, GenMagBasisY, GenMagBasisZ;
var vector GenActBasisX, GenActBasisY, GenActBasisZ;
var vector GenSecActBasisX, GenSecActBasisY, GenSecActBasisZ;
var bool bGenMagFound, bGenActionFound, bGenSecActionFound, bGenMagCalibrated, bGenActionCalibrated, bGenSecActionCalibrated, bGenReloadOwned;
var int GenCalStep, GenCalRetries;
var bool bBoltRestCaptured, bBowRestCaptured;
var vector BoltRestX, BoltRestY, BoltRestZ;
var vector BowLRestX, BowLRestY, BowLRestZ, BowRRestX, BowRRestY, BowRRestZ;
var KFVRHoloFrame StockCap;
var ConstantColor StockCapColor, HoloGlassColor;
var FinalBlend StockCapMat, BodyTwoSidedMat, HoloGlassMat;
var Material OrigHoloGlassSkin;
var int HoloGlassSlotIdx;
var bool bHoloGlassActive, bUsingLocalRepairedMesh;
var KFVRTraderProp DualRevShells[6];
var vector DualRevLocalRel[6], DualRevBarrelX, DualRevBarrelY, DualRevBarrelZ;
var bool bDualRevCaptured, bDualRevPropsInit;
var float DualRevChamberSep;
// Measured B&S-style melee handle shaft, CoG balance point, blade flat normal, and cutting geometry!
var bool bMeleeCalibrated, bMeleeBlunt;
var name MeleeBoneName;
var vector MeleeShaftOrigin, MeleeShaftAxis, MeleeFlatNormal, MeleeCtrlShaftAxis;
var float MeleeShaftMin, MeleeShaftMax, MeleeCoG, MeleeBladeStart, MeleeBladeEnd, MeleeDefaultGrip, MeleeWeight;

// Measured directly from KF1 stock UKX meshes: rifles sit near real-world scale at 300 UU/m,
// while single & dual pistols were authored ~20% undersized relative to rifles; 250 UU/m brings
// 9mm, Desert Eagle, MK23, and revolvers up to true-to-life handgun scale in VR.
static function float ModelScaleForWeapon(Weapon Source)
{
    if (Source!=None && (Single(Source)!=None || Deagle(Source)!=None || MK23Pistol(Source)!=None
        || Magnum44Pistol(Source)!=None || FlareRevolver(Source)!=None || Dualies(Source)!=None))
        return 250.0;
    return 300.0;
}

// Optional locally-repaired 360-degree solid VR meshes (built via tools/prepare_local_weapons.py
// into KFVRLocalWeapons.u directly from the player's installed Steam KF1 .ukx packages).
static function string LocalRepairedMeshName(Weapon Source)
{
    if (Source==None) return "";
    if (Source.IsA('M14EBRBattleRifle')) return "KFVRLocalWeapons.M14_EBR_VR";
    if (Source.IsA('AK47AssaultRifle')) return "KFVRLocalWeapons.AK47_VR";
    if (Source.IsA('Bullpup')) return "KFVRLocalWeapons.Bullpup_VR";
    if (Source.IsA('SCARMK17AssaultRifle')) return "KFVRLocalWeapons.SCAR_VR";
    if (Source.IsA('FlameThrower')) return "KFVRLocalWeapons.Flamethrower_VR";
    if (Source.IsA('M32GrenadeLauncher')) return "KFVRLocalWeapons.M32_MGL_VR";
    if (Source.IsA('Winchester')) return "KFVRLocalWeapons.Winchester_VR";
    if (Source.IsA('M79GrenadeLauncher')) return "KFVRLocalWeapons.M79_VR";
    if (Source.IsA('FNFAL_ACOG_AssaultRifle')) return "KFVRLocalWeapons.FAL_ACOG_VR";
    return "";
}

static function bool NeedsTwoSidedBodyFallback(Weapon Source)
{
    if (Source==None) return False;
    return Source.IsA('M14EBRBattleRifle') || Source.IsA('AK47AssaultRifle')
        || Source.IsA('Bullpup') || Source.IsA('SCARMK17AssaultRifle')
        || Source.IsA('FNFAL_ACOG_AssaultRifle')
        || Source.IsA('FlameThrower') || Source.IsA('M32GrenadeLauncher');
}
// Returns the exact stock material slot holding the flat painted reticle decal on
// KF1's built-in optical sight weapons, or -1 if the weapon uses open irons / PiP scope.
static function int HoloGlassSkinIndex(Weapon Source)
{
    if (Source==None) return -1;
    // M4203 uses open iron sights (SkinRefs(1)=""); regular/Camo M4 use Aimpoint_sight_shdr in Skins[1].
    if (Source.IsA('M4203AssaultRifle')) return -1;
    if (Source.IsA('M7A3MMedicGun')) return 2; // Keep Skins[1] untouched (live ammo counter)!
    if (Source.IsA('SCARMK17AssaultRifle') || Source.IsA('Bullpup') || Source.IsA('M4AssaultRifle')
        || Source.IsA('MP5MMedicGun') || Source.IsA('MP7MMedicGun') || Source.IsA('FNFAL_ACOG_AssaultRifle'))
        return 1;
    return -1;
}
// Replaces Tripwire's flat painted reticle sticker with faint anti-reflective tinted optical
// glass while 3D collimated holographic sights are enabled, and restores stock decals when off.
simulated function ApplyHoloLensGlass(bool bClearGlass)
{
    local int Idx;
    if (Level.NetMode==NM_DedicatedServer || SourceWeapon==None) return;
    Idx=HoloGlassSkinIndex(SourceWeapon);
    if (Idx<0 || Idx>=Skins.Length) return;
    if (bClearGlass==bHoloGlassActive && HoloGlassSlotIdx==Idx) return;
    if (bClearGlass)
    {
        if (OrigHoloGlassSkin==None) OrigHoloGlassSkin=Skins[Idx];
        if (HoloGlassColor==None)
        {
            HoloGlassColor=new(None) class'ConstantColor';
            HoloGlassColor.Color.R=6; HoloGlassColor.Color.G=16; HoloGlassColor.Color.B=18; HoloGlassColor.Color.A=255;
        }
        if (HoloGlassMat==None)
        {
            HoloGlassMat=new(None) class'FinalBlend';
            HoloGlassMat.Material=HoloGlassColor;
            HoloGlassMat.FrameBufferBlending=FB_Translucent;
            HoloGlassMat.ZTest=True;
            HoloGlassMat.ZWrite=False;
            HoloGlassMat.TwoSided=False;
        }
        Skins[Idx]=HoloGlassMat;
        HoloGlassSlotIdx=Idx;
        bHoloGlassActive=True;
    }
    else if (bHoloGlassActive)
    {
        if (OrigHoloGlassSkin!=None) Skins[Idx]=OrigHoloGlassSkin;
        bHoloGlassActive=False;
    }
}
// Measured centroid offsets (metres) from stock UKX magazine bone origin to the ergonomic
// grip center of each magazine body (used when palm-space Reload grasp is unavailable or
// when left-handed mode mirrors offhand hold). Positive Z lifts the magazine up in hand.
static function vector HeldMagBodyOffsetM(Weapon Source)
{
    if (Source == None) return vect(0.0, 0.0, 0.0);
    if (Source.IsA('AK47AssaultRifle')) return vect(-0.028, 0.0, 0.074);
    if (Source.IsA('ThompsonDrumSMG') || Source.IsA('SPThompsonSMG')) return vect(0.022, 0.0, 0.044);
    if (Source.IsA('ThompsonSMG')) return vect(0.0, 0.0, 0.080);
    if (Source.IsA('MKb42AssaultRifle')) return vect(-0.018, 0.0, 0.056);
    if (Source.IsA('M14EBRBattleRifle')) return vect(0.0, 0.0, 0.045);
    if (Source.IsA('SCARMK17AssaultRifle')) return vect(0.0, 0.0, 0.048);
    if (Source.IsA('FNFAL_ACOG_AssaultRifle')) return vect(0.0, 0.0, 0.018);
    if (Source.IsA('KrissMMedicGun')) return vect(0.014, 0.0, 0.046);
    if (Source.IsA('MAC10MP')) return vect(0.0, 0.0, -0.016);
    return vect(0.0, 0.0, 0.0);
}
static function bool IsDualRevolver(Weapon Source)
{
    return Source!=None && (Source.IsA('Dual44Magnum') || Source.IsA('DualFlareRevolver'));
}
static function name DualHideRootBone(Weapon Source, bool bOffhand)
{
    if (Dualies(Source)==None) return '';
    if (Source.IsA('DualDeagle'))
    {
        if (bOffhand) return 'Gun';
        return 'Gun01';
    }
    if (Source.IsA('DualMK23Pistol'))
    {
        if (bOffhand) return 'MK23';
        return 'MK24';
    }
    if (Source.IsA('Dual44Magnum'))
    {
        if (bOffhand) return 'Revolver';
        return 'Revolver01';
    }
    if (Source.IsA('DualFlareRevolver'))
    {
        if (bOffhand) return 'Revolver';
        return 'Revolver002';
    }
    if (bOffhand) return '9mm_Gun';
    return '9mm_Gun01';
}
static function name DualRootBone(Weapon Source, bool bOffhand)
{
    return DualHideRootBone(Source, !bOffhand);
}
static function name DualMagBone(Weapon Source, bool bOffhand)
{
    if (Dualies(Source)==None || IsDualRevolver(Source)) return '';
    if (Source.IsA('DualDeagle') || Source.IsA('DualMK23Pistol'))
    {
        if (bOffhand) return 'Magazine01';
        return 'Magazine';
    }
    if (bOffhand) return '9mm_Mag01';
    return '9mm_Mag';
}
static function name DualSlideBone(Weapon Source, bool bOffhand)
{
    if (Dualies(Source)==None || IsDualRevolver(Source)) return '';
    if (Source.IsA('DualDeagle') || Source.IsA('DualMK23Pistol'))
    {
        if (bOffhand) return 'Slide01';
        return 'Slide';
    }
    if (bOffhand) return '9mm_slide01';
    return '9mm_slide';
}
static function name DualCylinderBone(Weapon Source, bool bOffhand)
{
    if (Source==None) return '';
    if (Source.IsA('Dual44Magnum'))
    {
        if (bOffhand) return 'Chamber_Fulcrum01';
        return 'Chamber_Fulcrum';
    }
    return '';
}
static function name DualChamberSpinBone(Weapon Source, bool bOffhand)
{
    if (Source==None) return '';
    if (Source.IsA('Dual44Magnum'))
    {
        if (bOffhand) return 'Chamber01';
        return 'Chamber';
    }
    return '';
}
static function name DualRevShellBone(bool bOffhand, int Idx)
{
    if (bOffhand)
    {
        if (Idx==0) return 'Bullet_Shell07';
        if (Idx==1) return 'Bullet_Shell08';
        if (Idx==2) return 'Bullet_Shell09';
        if (Idx==3) return 'Bullet_Shell10';
        if (Idx==4) return 'Bullet_Shell11';
        return 'Bullet_Shell12';
    }
    if (Idx==0) return 'bullet_Shell';
    if (Idx==1) return 'Bullet_Shell01';
    if (Idx==2) return 'Bullet_Shell02';
    if (Idx==3) return 'Bullet_Shell03';
    if (Idx==4) return 'Bullet_Shell04';
    return 'Bullet_Shell05';
}
static function name DualRevBulletBone(bool bOffhand, int Idx)
{
    if (bOffhand)
    {
        if (Idx==0) return 'Bullet07';
        if (Idx==1) return 'Bullet08';
        if (Idx==2) return 'Bullet09';
        if (Idx==3) return 'Bullet10';
        if (Idx==4) return 'Bullet11';
        return 'Bullet12';
    }
    if (Idx==0) return 'Bullet';
    if (Idx==1) return 'Bullet01';
    if (Idx==2) return 'Bullet02';
    if (Idx==3) return 'Bullet03';
    if (Idx==4) return 'Bullet04';
    return 'Bullet05';
}
simulated function bool CaptureGripPose(bool Left)
{
    local int I,GripBase;
    local coords C,P;
    local name AltBone;
    local bool bValidBone,bAllFingers;
    if (!Left) GripBase=16;
    P=GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(Left,0));
    if (VSize(P.Origin)<1 || Abs(VSize(P.XAxis)-1)>0.02 || Abs(P.XAxis dot P.YAxis)>0.02)
        return False;
    GripPose[GripBase]=P;
    if (Left) bLeftPalmPose=True;
    else bRightPalmPose=True;
    bAllFingers=True;
    for (I=1;I<16;I++)
    {
        C=GetBoneCoords(class'KFVRHandPoseMath'.static.SourceBone(Left,I));
        bValidBone=(VSize(C.Origin-P.Origin)>=0.1 && VSize(C.Origin-P.Origin)<=250
            && Abs(VSize(C.XAxis)-1)<=0.02 && Abs(C.XAxis dot C.YAxis)<=0.02);
        if (!bValidBone)
        {
            AltBone=class'KFVRHandPoseMath'.static.FallbackSourceBone(Left,I);
            if (AltBone!='')
            {
                C=GetBoneCoords(AltBone);
                bValidBone=(VSize(C.Origin-P.Origin)>=0.1 && VSize(C.Origin-P.Origin)<=250
                    && Abs(VSize(C.XAxis)-1)<=0.02 && Abs(C.XAxis dot C.YAxis)<=0.02);
            }
        }
        if (!bValidBone) { bAllFingers=False; continue; }
        GripPose[GripBase+I]=C;
    }
    if (bAllFingers)
    {
        // Measure Palm -> Middle1 knuckle span so native hands match any weapon mesh scale 1:1.
        if (Left) LeftPalmSpan=VSize(GripPose[7].Origin-P.Origin);
        else RightPalmSpan=VSize(GripPose[23].Origin-P.Origin);
    }
    return bAllFingers;
}
simulated function coords GripBone(int Index) { return GripPose[Clamp(Index,0,31)]; }
simulated function bool Initialize(Weapon Source)
{
    local coords Palm,Tip,Part;
    local name PoseSequence,ParentBone;
    local string RepairedPath;
    local SkeletalMesh RepairedMesh;
    bHidden=True;
    if (Source==None || Source.Mesh==None) return false;
    SourceWeapon=Source;
    ModelUnitsPerMetre=ModelScaleForWeapon(Source);
    bUsingLocalRepairedMesh=False;
    RepairedPath=LocalRepairedMeshName(Source);
    if (RepairedPath!="")
    {
        RepairedMesh=SkeletalMesh(DynamicLoadObject(RepairedPath,class'SkeletalMesh',True));
        if (RepairedMesh!=None)
        {
            LinkMesh(RepairedMesh);
            bUsingLocalRepairedMesh=True;
        }
    }
    if (!bUsingLocalRepairedMesh) LinkMesh(Source.Mesh);
    Skins=Source.Skins;
    // Render the main opaque body material two-sided as a fallback when KFVRLocalWeapons.u has not
    // been built yet, and also on M14 EBR & AK47 to guarantee zero micro-slits around furniture/rails.
    if ((!bUsingLocalRepairedMesh || Source.IsA('M14EBRBattleRifle') || Source.IsA('AK47AssaultRifle')) && NeedsTwoSidedBodyFallback(Source) && Level.NetMode!=NM_DedicatedServer
        && Skins.Length>0 && Skins[0]!=None && FinalBlend(Skins[0])==None)
    {
        BodyTwoSidedMat=new(None) class'FinalBlend';
        BodyTwoSidedMat.Material=Skins[0];
        BodyTwoSidedMat.FrameBufferBlending=FB_Overwrite;
        BodyTwoSidedMat.ZTest=True;
        BodyTwoSidedMat.ZWrite=True;
        BodyTwoSidedMat.TwoSided=True;
        Skins[0]=BodyTwoSidedMat;
    }
    bUnlit=Source.bUnlit; AmbientGlow=Source.AmbientGlow;
    SetLocation(vect(0,0,0)); SetRotation(rot(0,0,0));
    SetDrawScale(1.0); SetDrawScale3D(vect(1,1,1));
    PoseSequence='Idle';
    if (Source.Class==class'Frag') PoseSequence=Frag(Source).TossAnim;
    if (!HasAnim(PoseSequence))
    {
        if (HasAnim('Select')) PoseSequence='Select';
        else if (HasAnim('Idle_Iron')) PoseSequence='Idle_Iron';
        else return false;
    }
    PlayAnim(PoseSequence,0.0,0.0); SetAnimFrame(0.0); StopAnimating(); BoneRefresh();
    TipBone='tip';
    if (Source.Class==class'Frag') TipBone='Frag';
    if (KFVRTrackedKnife(Source)!=None) TipBone='knife';
    if (KFVRTrackedSyringe(Source)!=None) TipBone='Syringe';
    if (KFVRTrackedWelder(Source)!=None) TipBone='flame_tip';
    if (Dualies(Source)!=None) { if (bOffhandGun) TipBone='Tip_Left'; else TipBone='Tip_Right'; }
    Palm=GetBoneCoords('Hands_RArmPalm'); Tip=GetBoneCoords(TipBone);
    if (VSize(Tip.Origin)<1.0)
    {
        Tip=GetBoneCoords('Muzzle'); if (VSize(Tip.Origin)>=1.0) TipBone='Muzzle';
    }
    if (VSize(Tip.Origin)<1.0)
    {
        Tip=GetBoneCoords('Tip_Right'); if (VSize(Tip.Origin)>=1.0) TipBone='Tip_Right';
    }
    if (VSize(Tip.Origin)<1.0)
    {
        Tip=GetBoneCoords('Barrel'); if (VSize(Tip.Origin)>=1.0) TipBone='Barrel';
    }
    // KF's toss animation begins with the grenade in the authored left palm.
    // The world proxy may attach that measured offset to either VR controller.
    if (bOffhandGun || Source.Class==class'Frag') Palm=GetBoneCoords('Hands_LArmPalm');
    PalmLocal=Palm.Origin; TipLocal=Tip.Origin;
    if (VSize(TipLocal)<1.0 || VSize(TipLocal-PalmLocal)<10.0)
    {
        // Generic fallback for melee / exotic / mod weapons without an authored tip bone.
        bGenericTipFallback=True;
        TipLocal=PalmLocal+vect(60.0,0.0,0.0);
    }
    // Capture the installed idle grasp before hiding the stock arm hierarchy.
    bLeftGripPose=CaptureGripPose(True); bRightGripPose=CaptureGripPose(False);
    // Authored two-handed pistol idle poses cup Hands_LArmPalm tightly beside Hands_RArmPalm.
    bPistolLeftGripValid=(bLeftPalmPose && bRightPalmPose
        && VSize(GripPose[0].Origin-GripPose[16].Origin)>=1.5
        && VSize(GripPose[0].Origin-GripPose[16].Origin)<=62.0);
    // Cancel Frag_Trip's 63-degree TossAnim bone tilt so dominant-hand Frag stands upright,
    // centered inside the curled palm & fingers (+8.2 cm ahead of wrist cut, +2.2 cm into palm).
    if (Source.Class==class'Frag' && VSize(Tip.XAxis)>0.5 && VSize(Tip.YAxis)>0.5 && VSize(Tip.ZAxis)>0.5)
    {
        ToolFrameX=Normal(Tip.XAxis);
        ToolFrameY=Normal(Tip.YAxis);
        ToolFrameZ=Normal(Tip.ZAxis);
        bToolAligned=True;
        PalmLocal=TipLocal-ToolFrameX*24.5+ToolFrameY*6.6;
    }
    else if (Source.Class==class'Frag')
    {
        PalmLocal=TipLocal-vect(24.5,-6.6,0.0);
    }
    if (KFVRTrackedKnife(Source)!=None)
    {
        BladeAxis=Normal(Tip.ZAxis);
        // Authored provisional 20 cm blade contact endpoint from the real knife bone.
        // The shipped knife has no independent tip bone; visual/wearer tuning remains.
        TipLocal+=BladeAxis*60.0;
        Log("KFVR_KNIFE_CAL bone=" $ Tip.Origin $ " x=" $ Tip.XAxis $ " y=" $ Tip.YAxis $ " z=" $ Tip.ZAxis);
    }
    if (KFVRTrackedSyringe(Source)!=None)
    {
        // The installed mesh has no needle-tip bone. This authored endpoint is
        // provisional until measured against the rendered needle and wearer grip.
        ToolAxis=Normal(Tip.XAxis); TipLocal+=ToolAxis*45.0;
        SetBoneScale(3,0.0,'Syringe Capsule');
    }
    if (KFVRTrackedWelder(Source)!=None)
    { Part=GetBoneCoords('flame_base'); ToolAxis=Normal(Tip.Origin-Part.Origin); }
    if (KFVRTrackedSyringe(Source)!=None || KFVRTrackedWelder(Source)!=None)
    {
        // These tools were authored pointing up in the first-person idle pose.
        // Measure their working frame, then attach that frame to controller aim.
        ToolFrameX=Normal(ToolAxis);
        ToolFrameY=Normal(vect(0,1,0)-ToolFrameX*ToolFrameX.Y);
        if (VSize(ToolFrameX)<0.9 || VSize(ToolFrameY)<0.9) return False;
        ToolFrameZ=Normal(ToolFrameX cross ToolFrameY); bToolAligned=True;
    }
    if (KFMeleeGun(Source)!=None && Chainsaw(Source)==None && Syringe(Source)==None && Welder(Source)==None)
        CalibrateMeleeShaft(Source);
    Part=GetBoneCoords('Hands_LArmPalm'); SupportLocal=Part.Origin;
    // Enable two-handed foregrip support for EVERY two-handed firearm (rifles, shotguns, SMGs,
    // snipers, crossbows, launchers, flamethrowers), falling back cleanly to a forward handguard
    // anchor if a weapon's authored Hands_LArmPalm bone falls outside typical handguard bounds.
    if (Dualies(Source)==None && KFMeleeGun(Source)==None && Source.Class!=class'Frag'
        && KFVRTrackedKnife(Source)==None && KFVRTrackedSyringe(Source)==None && KFVRTrackedWelder(Source)==None
        && Single(Source)==None && Deagle(Source)==None && MK23Pistol(Source)==None
        && Magnum44Pistol(Source)==None && FlareRevolver(Source)==None)
    {
        if (VSize(SupportLocal)<=1.0 || VSize(SupportLocal-PalmLocal)<25.0 || VSize(SupportLocal-PalmLocal)>260.0)
            SupportLocal=PalmLocal+vect(85.0,0.0,2.0);
        bGenericOffhandSupport=True;
    }
    MagazineBone=class'KFVRWeaponProfile'.static.MagazineBone(KFWeapon(Source));
    ActionBone=class'KFVRWeaponProfile'.static.ActionBone(KFWeapon(Source));
    ActionTravelMetres=class'KFVRWeaponProfile'.static.ActionTravel(KFWeapon(Source));
    ActionPalmOffset=class'KFVRWeaponProfile'.static.ActionPalmOffset(KFWeapon(Source));
    ActionPullAxis=class'KFVRWeaponProfile'.static.ActionAxis(KFWeapon(Source));
    bFeedOnSeat=class'KFVRWeaponProfile'.static.FeedOnSeat(KFWeapon(Source));
    if (KFVRTrackedDualies(Source)!=None && bOffhandGun) { MagazineBone='9mm_Mag01'; ActionBone='9mm_slide01'; }
    // Magazine measurement does not imply that the installed mesh has a
    // separate native action. Magazine-only reloads use an explicit profile.
    if (MagazineBone!='')
    {
        Part=GetBoneCoords(MagazineBone); MagazineLocal=Part.Origin;
        MagazineX=Normal(Part.XAxis); MagazineY=Normal(Part.YAxis); MagazineZ=Normal(Part.ZAxis);
        bMagazineProfile=VSize(MagazineLocal)>1 && VSize(MagazineLocal-PalmLocal)<300;
        ParentBone=class'KFVRWeaponProfile'.static.MagazineTranslationParent(KFWeapon(Source));
        if (bMagazineProfile && ParentBone!='') { MagazineTranslationFrame=GetBoneCoords(ParentBone); bMagazineTranslationFrame=True; }
    }
    ParentBone=class'KFVRWeaponProfile'.static.ActionTranslationParent(KFWeapon(Source));
    // Never use an empty name, the root, the magazine or its chassis as a
    // substitute slide. A supported action must be an independent part.
    if (ActionBone!='' && ActionBone!='RootBone' && ActionBone!=MagazineBone
        && ActionBone!=ParentBone && ActionBone!=class'KFVRWeaponProfile'.static.InsertionChassis(KFWeapon(Source))
        && ActionTravelMetres>0)
    {
        Part=GetBoneCoords(ActionBone); SlideLocal=Part.Origin;
        bActionProfile=VSize(SlideLocal)>1 && VSize(SlideLocal-PalmLocal)<300;
        if (bActionProfile && ParentBone!='') { ActionTranslationFrame=GetBoneCoords(ParentBone); bActionTranslationFrame=True; }
    }
    if (!bActionProfile && class'KFVRWeaponProfile'.static.HasVirtualAction(KFWeapon(Source)) && ActionTravelMetres>0)
    {
        // Measured L85A2 right-side charging handle rest position in Bullpup_Trip Idle space
        // (front of right-side ejection port X=44.0, Y=+6.4, Z=-21.0; travels 7.8cm rearward to X=20.6).
        SlideLocal=vect(44.0, 6.4, -21.0);
        bVirtualActionProfile=True;
        if (Level.NetMode!=NM_DedicatedServer)
        {
            VirtualActionMat=new(None) class'FinalBlend';
            VirtualActionMat.Material=Texture(DynamicLoadObject("KFVRGameplay.Textures.KFVRDroppedMagTex",class'Texture',True));
            VirtualActionMat.FrameBufferBlending=FB_Overwrite;
            VirtualActionMat.ZTest=True;
            VirtualActionMat.ZWrite=True;
            VirtualActionMat.TwoSided=False;
            VirtualActionProp=Spawn(class'KFVRHoloFrame',self);
            if (VirtualActionProp!=None)
            {
                VirtualActionProp.SetStaticMesh(StaticMesh'KFVRBullpupHandle');
                if (VirtualActionMat.Material!=None) VirtualActionProp.Skins[0]=VirtualActionMat;
                VirtualActionProp.bUnlit=False;
                VirtualActionProp.AmbientGlow=22;
                VirtualActionProp.bHidden=True;
            }
        }
    }
    bPhysicalProfile=bMagazineProfile && (bActionProfile || bVirtualActionProfile);
    if (MagazineBone!='' || ActionBone!='')
        Log("KFVR_MECHANICAL_CAL weapon=" $ Source.Class $ " magazine=" $ MagazineBone $ ":" $ MagazineLocal $ " magazine_valid=" $ bMagazineProfile $ " action=" $ ActionBone $ ":" $ SlideLocal $ " action_valid=" $ bActionProfile $ " valid=" $ bPhysicalProfile);
    if (!bMagazineProfile && KFMeleeGun(Source)==None
        && Source.Class!=class'Frag' && KFVRTrackedKnife(Source)==None
        && KFVRTrackedSyringe(Source)==None && KFVRTrackedWelder(Source)==None)
        DiscoverGenericReloadBones(Source);
    else if (Dualies(Source)!=None && !IsDualRevolver(Source))
        DiscoverGenericReloadBones(Source);
    bCalibrated=VSize(PalmLocal)>1.0 && VSize(TipLocal)>1.0 && VSize(TipLocal-PalmLocal)>20.0 && VSize(TipLocal-PalmLocal)<400.0;
    if (Source.Class==class'Frag') bCalibrated=VSize(PalmLocal)>1 && VSize(TipLocal)>1 && VSize(TipLocal-PalmLocal)<150;
    Log("KFVR_WEAPON_CAL weapon=" $ Source.Class $ " palm=" $ PalmLocal $ " tip=" $ TipLocal $ " valid=" $ bCalibrated);
    if (!bCalibrated) return false;
    // Presentation scale is provisional: the FP mesh is roughly 300 asset units/m.
    // This is independent of the world's explicit metres-to-Unreal conversion.
    SetBoneScale(0,0.0,'Hands_LArmCollarbone');
    SetBoneScale(1,0.0,'Hands_RArmCollarbone');
    if (Dualies(Source)!=None)
    {
        ParentBone=DualHideRootBone(Source,bOffhandGun);
        if (ParentBone!='') SetBoneScale(3,0.0,ParentBone);
    }
    // Hide unattached revolver speedloader bones & parked off-gun spare bullets so they never float in VR!
    if (Source.IsA('Dual44Magnum') || Source.IsA('Magnum44Pistol'))
    {
        SetBoneScale(4,0.0,'SpeedLoader');
        SetBoneScale(5,0.0,'SpeedLoader01');
    }
    if (Source.IsA('M99SniperRifle'))
    {
        SetBoneScale(4,0.0,'Bullet');
        SetBoneScale(5,0.0,'Empty_Shell');
    }
    if (Source.IsA('SPSniperRifle'))
    {
        SetBoneScale(4,0.0,'Shell');
    }
    // Hide parked off-camera spare reload magazines & shells so they NEVER float behind the stock in 6DoF VR!
    if (Source.IsA('M4AssaultRifle'))
    {
        SetBoneScale(4,0.0,'Magazine_2');
        SetBoneScale(5,0.0,'Bullets_2');
        if (Source.IsA('M4203AssaultRifle')) SetBoneScale(6,0.0,'M203_Round');
    }
    if (Source.IsA('MP5MMedicGun'))
    {
        SetBoneScale(4,0.0,'Full_Magazine');
    }
    if (Source.IsA('AA12AutoShotgun'))
    {
        SetBoneScale(4,0.0,'Shell');
    }
    // Fallback M14 rear buttstock cap only when KFVRLocalWeapons.u (M14_EBR_VR) is not installed.
    if (Source.IsA('M14EBRBattleRifle') && !bUsingLocalRepairedMesh && Level.NetMode!=NM_DedicatedServer)
    {
        StockCapColor=new(None) class'ConstantColor';
        StockCapColor.Color.R=30; StockCapColor.Color.G=32; StockCapColor.Color.B=36; StockCapColor.Color.A=255;
        StockCapMat=new(None) class'FinalBlend';
        StockCapMat.Material=StockCapColor;
        StockCapMat.FrameBufferBlending=FB_Overwrite;
        StockCapMat.ZTest=True;
        StockCapMat.ZWrite=True;
        StockCapMat.TwoSided=True;
        StockCap=Spawn(class'KFVRHoloFrame',self);
        if (StockCap!=None)
        {
            StockCap.Skins[0]=StockCapMat;
            StockCap.bUnlit=False;
            StockCap.AmbientGlow=14;
            StockCap.bHidden=True;
        }
    }
    if (bMagazineProfile && class'KFVRWeaponProfile'.static.MagazineGraspFrame(KFWeapon(Source))>=0)
    {
        MagazineGrip=Spawn(class'KFVRMagazineGrip',self);
        if (MagazineGrip!=None && !MagazineGrip.InitializeMagazine(self))
        { Log("KFVR_MAGAZINE_GRIP_ERROR weapon=" $ Source.Class); MagazineGrip.Destroy(); MagazineGrip=None; }
        if (MagazineGrip!=None) MagazineGrip.bHidden=True;
    }
    else if (bGenMagFound && Dualies(Source)==None)
    {
        MagazineGrip=Spawn(class'KFVRMagazineGrip',self);
        if (MagazineGrip!=None && !MagazineGrip.InitializeGenericMagazine(self))
        { MagazineGrip.Destroy(); MagazineGrip=None; }
        if (MagazineGrip!=None) MagazineGrip.bHidden=True;
    }
    if (bMagazineProfile && class'KFVRWeaponProfile'.static.InsertionChassis(KFWeapon(Source))!='')
    {
        MagazineSocket=Spawn(class'KFVRMagazineSocket',self);
        if (MagazineSocket==None) bInsertionFailed=True;
        else if (!MagazineSocket.Initialize(self)) { bInsertionFailed=True; MagazineSocket.Destroy(); }
    }
    return true;
}
// Calibrate exact per-weapon melee handle shaft, center of gravity, and cutting blade zone
// directly from KF1 UKX bone coordinates (pre-5x mesh units * 5.0 = Idle model units at 300 UU/m).
simulated function CalibrateMeleeShaft(Weapon Source)
{
    local coords C;
    local vector LocShaft, LocFlat, PalmFwd, EdgeAxis, FlatAxis, TargetShaft, TargetEdge;
    local KFWeapon KFW;
    if (Source == None) return;
    bMeleeCalibrated = False;
    bMeleeBlunt = False;
    LocShaft = vect(0, 0, 1);
    LocFlat = vect(0, 1, 0);
    MeleeBoneName = '';
    MeleeCtrlShaftAxis = vect(0, 0, 1);
    KFW = KFWeapon(Source);
    if (KFW != None) MeleeWeight = KFW.Weight;
    else MeleeWeight = 2.0;

    // Blade flat-face normals measured directly from UKX min-thickness axis perpendicular to shaft:
    if (Source.IsA('Axe'))
    {
        MeleeBoneName = 'AxeMesh'; LocShaft = vect(0, 0, 1); LocFlat = vect(1, 0, 0);
        MeleeShaftMin = -100.0; MeleeShaftMax = 65.0; MeleeCoG = 30.0;
        MeleeBladeStart = 55.0; MeleeBladeEnd = 105.0; MeleeWeight = 5.0;
    }
    else if (Source.IsA('ClaymoreSword'))
    {
        MeleeBoneName = 'Claymore'; LocShaft = vect(0, 0, 1); LocFlat = vect(0, 1, 0);
        MeleeShaftMin = -42.0; MeleeShaftMax = 30.0; MeleeCoG = 50.0;
        MeleeBladeStart = 32.0; MeleeBladeEnd = 255.0; MeleeWeight = 6.0;
    }
    else if (Source.IsA('Katana'))
    {
        MeleeBoneName = 'Katana'; LocShaft = vect(0, 0, 1); LocFlat = vect(0, 1, 0);
        MeleeShaftMin = -34.0; MeleeShaftMax = 34.0; MeleeCoG = 30.0;
        MeleeBladeStart = 40.0; MeleeBladeEnd = 197.0; MeleeWeight = 3.0;
    }
    else if (Source.IsA('Machete'))
    {
        MeleeBoneName = 'Machete'; LocShaft = vect(0, 0, 1); LocFlat = vect(0, 1, 0);
        MeleeShaftMin = -20.0; MeleeShaftMax = 15.0; MeleeCoG = 15.0;
        MeleeBladeStart = 18.0; MeleeBladeEnd = 126.0; MeleeWeight = 1.0;
    }
    else if (Source.IsA('DwarfAxe'))
    {
        MeleeBoneName = 'Dwarven_Axe'; LocShaft = vect(0.264, 0.181, 0.947); LocFlat = vect(-0.962, 0.118, 0.246);
        MeleeShaftMin = -36.0; MeleeShaftMax = 36.0; MeleeCoG = 38.0;
        MeleeBladeStart = 38.0; MeleeBladeEnd = 115.0; MeleeWeight = 6.0;
    }
    else if (Source.IsA('Scythe'))
    {
        MeleeBoneName = 'Scythe'; LocShaft = vect(0, 0, 1); LocFlat = vect(-0.951, 0.309, 0.0);
        MeleeShaftMin = -225.0; MeleeShaftMax = 100.0; MeleeCoG = 10.0;
        MeleeBladeStart = 95.0; MeleeBladeEnd = 173.0; MeleeWeight = 6.0;
    }
    else if (Source.IsA('Bat'))
    {
        MeleeBoneName = 'Pipe'; LocShaft = vect(-0.288, 0.292, 0.912); bMeleeBlunt = True;
        MeleeShaftMin = -16.0; MeleeShaftMax = 32.0; MeleeCoG = 28.0;
        MeleeBladeStart = 30.0; MeleeBladeEnd = 83.0; MeleeWeight = 3.0;
    }
    else
    {
        MeleeBoneName = 'knife'; LocShaft = vect(0, 0, 1); LocFlat = vect(0, 1, 0);
        MeleeShaftMin = -22.0; MeleeShaftMax = 12.0; MeleeCoG = 6.0;
        MeleeBladeStart = 12.0; MeleeBladeEnd = 72.0; MeleeWeight = 0.0;
    }

    C = GetBoneCoords(MeleeBoneName);
    if (VSize(C.ZAxis) < 0.5)
    {
        MeleeShaftOrigin = PalmLocal;
        MeleeShaftAxis = vect(1, 0, 0);
        MeleeFlatNormal = vect(0, 1, 0);
        MeleeCtrlShaftAxis = MeleeShaftAxis;
        MeleeDefaultGrip = 0.0;
        bMeleeCalibrated = True;
        return;
    }
    MeleeShaftOrigin = C.Origin;
    MeleeShaftAxis = Normal(C.XAxis * LocShaft.X + C.YAxis * LocShaft.Y + C.ZAxis * LocShaft.Z);
    if (VSize(MeleeShaftAxis) < 0.5) MeleeShaftAxis = Normal(C.ZAxis);
    if (!bMeleeBlunt)
    {
        MeleeFlatNormal = C.XAxis * LocFlat.X + C.YAxis * LocFlat.Y + C.ZAxis * LocFlat.Z;
        MeleeFlatNormal = Normal(MeleeFlatNormal - MeleeShaftAxis * (MeleeFlatNormal dot MeleeShaftAxis));
    }
    else
    {
        MeleeFlatNormal = vect(0, 0, 0);
    }
    MeleeDefaultGrip = FClamp((PalmLocal - MeleeShaftOrigin) dot MeleeShaftAxis, MeleeShaftMin, MeleeShaftMax);

    // B&S-style natural VR sword/axe controller grip alignment:
    // Cancels crooked 2009 flatscreen Idle camera angles (especially Katana!) so every melee handle
    // sits naturally straight along your VR controller grip with the cutting edge facing straight ahead!
    if (class'KFVRPhysicalMelee'.static.IsPhysicalSwingWeapon(KFWeapon(Source)))
    {
        if (bRightPalmPose && VSize(GripPose[16].XAxis) > 0.5) PalmFwd = Normal(GripPose[16].XAxis);
        else PalmFwd = vect(1, 0, 0);

        if (!bMeleeBlunt && VSize(MeleeFlatNormal) > 0.5)
        {
            EdgeAxis = Normal(MeleeFlatNormal cross MeleeShaftAxis);
            if ((EdgeAxis dot PalmFwd) < 0.0) EdgeAxis = -EdgeAxis;
        }
        else
        {
            EdgeAxis = PalmFwd - MeleeShaftAxis * (PalmFwd dot MeleeShaftAxis);
            if (VSize(EdgeAxis) < 0.1) EdgeAxis = vect(1, 0, 0) - MeleeShaftAxis * MeleeShaftAxis.X;
            EdgeAxis = Normal(EdgeAxis);
        }
        FlatAxis = Normal(MeleeShaftAxis cross EdgeAxis);

        if (Source.IsA('Katana') || Source.IsA('ClaymoreSword') || Source.IsA('Machete'))
        {
            // Natural B&S sword/katana hold: ~30 deg forward cant from vertical (+Z toward +X), 0 deg sideways roll!
            TargetShaft = Normal(vect(0.500, 0.0, 0.866));
            TargetEdge  = Normal(vect(0.866, 0.0, -0.500));
        }
        else
        {
            // Natural B&S Fire Axe / Dwarf Axe / Scythe / Pipe hold: ~18 deg upright chop cant, 0 deg sideways roll!
            TargetShaft = Normal(vect(0.309, 0.0, 0.951));
            TargetEdge  = Normal(vect(0.951, 0.0, -0.309));
        }

        if (VSize(EdgeAxis) > 0.5 && VSize(FlatAxis) > 0.5)
        {
            ToolFrameX = Normal(EdgeAxis * TargetEdge.X + MeleeShaftAxis * TargetShaft.X);
            ToolFrameY = FlatAxis;
            ToolFrameZ = Normal(EdgeAxis * TargetEdge.Z + MeleeShaftAxis * TargetShaft.Z);
            bToolAligned = True;
            MeleeCtrlShaftAxis = TargetShaft;
        }
        else
        {
            MeleeCtrlShaftAxis = MeleeShaftAxis;
        }
    }
    else
    {
        MeleeCtrlShaftAxis = MeleeShaftAxis;
    }
    bMeleeCalibrated = True;
}

// Minimal-angle parallel-transport rotation that aligns LocalAxis (e.g. MeleeShaftAxis) onto
// TargetWorldAxis while faithfully preserving dominant wrist twist (blade-edge roll around shaft)!
static function rotator AlignAxisPreservingTwist(rotator BaseRot, vector LocalAxis, vector TargetWorldAxis)
{
    local vector BX, BY, BZ, CurAxis, Target, CrossV, RotAxis, NX, NY, NZ;
    local float DotA, SinA, CosA, OneMinusCos;
    if (VSize(LocalAxis) < 0.01 || VSize(TargetWorldAxis) < 0.01) return BaseRot;
    GetAxes(BaseRot, BX, BY, BZ);
    CurAxis = Normal(BX * LocalAxis.X + BY * LocalAxis.Y + BZ * LocalAxis.Z);
    Target = Normal(TargetWorldAxis);
    DotA = FClamp(CurAxis dot Target, -1.0, 1.0);
    if (DotA > 0.9995) return BaseRot;
    if (DotA < -0.9995)
    {
        // 180-degree flip cleanly around an orthogonal axis
        RotAxis = CurAxis cross vect(0, 0, 1);
        if (VSize(RotAxis) < 0.1) RotAxis = CurAxis cross vect(1, 0, 0);
        RotAxis = Normal(RotAxis);
        NX = 2.0 * (BX dot RotAxis) * RotAxis - BX;
        NY = 2.0 * (BY dot RotAxis) * RotAxis - BY;
        NZ = Normal(NX cross NY);
        return OrthoRotation(Normal(NX), Normal(NZ cross NX), NZ);
    }
    CrossV = CurAxis cross Target;
    SinA = VSize(CrossV);
    RotAxis = CrossV / SinA;
    CosA = DotA;
    OneMinusCos = 1.0 - CosA;
    // Rodrigues rotation formula on BX and BY, reconstruct orthogonal NZ = NX x NY
    NX = BX * CosA + (RotAxis cross BX) * SinA + RotAxis * ((RotAxis dot BX) * OneMinusCos);
    NY = BY * CosA + (RotAxis cross BY) * SinA + RotAxis * ((RotAxis dot BY) * OneMinusCos);
    NX = Normal(NX);
    NY = Normal(NY - NX * (NY dot NX));
    NZ = Normal(NX cross NY);
    return OrthoRotation(NX, NY, NZ);
}

simulated function PoseAtMelee(vector GripPosition, rotator GripRotation, float Units, float GripAlongModel)
{
    local vector SlideOffsetModel, X, Y, Z;
    local rotator ModelRotation;
    if (!bMeleeCalibrated)
    {
        PoseAt(GripPosition, GripRotation, Units, True);
        return;
    }
    ModelRotation = GripRotation;
    if (bToolAligned)
    {
        GetAxes(GripRotation, X, Y, Z);
        ModelRotation = OrthoRotation(X*ToolFrameX.X+Y*ToolFrameY.X+Z*ToolFrameZ.X,
            X*ToolFrameX.Y+Y*ToolFrameY.Y+Z*ToolFrameZ.Y,
            X*ToolFrameX.Z+Y*ToolFrameY.Z+Z*ToolFrameZ.Z);
    }
    SlideOffsetModel = MeleeShaftAxis * (FClamp(GripAlongModel, MeleeShaftMin, MeleeShaftMax) - MeleeDefaultGrip);
    SetDrawScale(Units / ModelUnitsPerMetre);
    SetRotation(ModelRotation);
    SetLocation(GripPosition - (((PalmLocal + SlideOffsetModel) * DrawScale) >> ModelRotation));
    bHidden = False;
}

simulated function vector GetMeleeWorldPoint(float AlongModel)
{
    if (!bMeleeCalibrated) return Location;
    return Location + (((MeleeShaftOrigin + MeleeShaftAxis * AlongModel) * DrawScale) >> Rotation);
}

simulated function vector GetMeleeShaftWorldAxis()
{
    if (!bMeleeCalibrated) return vector(Rotation);
    return Normal(MeleeShaftAxis >> Rotation);
}

simulated function vector GetMeleeFlatWorldNormal()
{
    if (!bMeleeCalibrated || bMeleeBlunt || VSize(MeleeFlatNormal) < 0.1) return vect(0, 0, 0);
    return Normal(MeleeFlatNormal >> Rotation);
}

simulated function GetMeleeBladeWorldSegment(out vector OutBase, out vector OutTip)
{
    local float StartAlong;
    if (bMeleeCalibrated)
    {
        // Include a small guard/neck margin so close-quarters swings never miss right above the hilt!
        StartAlong = FMax(MeleeShaftMax - 4.0, MeleeBladeStart - 16.0);
        OutBase = GetMeleeWorldPoint(StartAlong);
        OutTip = GetMeleeWorldPoint(MeleeBladeEnd + 10.0);
        return;
    }
    OutBase = Location;
    OutTip = Location + vector(Rotation) * 32.0;
}

// Compute the exact live physical blade segment directly from an unfrozen hand pose
// so visual Hit-Stop ("Blade Bite") NEVER freezes swing velocity or causes post-freeze teleport spikes!
simulated function GetMeleeBladeWorldSegmentAt(vector GripPosition, rotator GripRotation, float Units, float GripAlongModel, out vector OutBase, out vector OutTip)
{
    local vector SlideOffsetModel, X, Y, Z, SimLoc;
    local rotator ModelRotation;
    local float ScaleNow, StartAlong;
    if (!bMeleeCalibrated || ModelUnitsPerMetre < 1.0)
    {
        GetMeleeBladeWorldSegment(OutBase, OutTip);
        return;
    }
    ModelRotation = GripRotation;
    if (bToolAligned)
    {
        GetAxes(GripRotation, X, Y, Z);
        ModelRotation = OrthoRotation(X*ToolFrameX.X+Y*ToolFrameY.X+Z*ToolFrameZ.X,
            X*ToolFrameX.Y+Y*ToolFrameY.Y+Z*ToolFrameZ.Y,
            X*ToolFrameX.Z+Y*ToolFrameY.Z+Z*ToolFrameZ.Z);
    }
    ScaleNow = Units / ModelUnitsPerMetre;
    SlideOffsetModel = MeleeShaftAxis * (FClamp(GripAlongModel, MeleeShaftMin, MeleeShaftMax) - MeleeDefaultGrip);
    SimLoc = GripPosition - (((PalmLocal + SlideOffsetModel) * ScaleNow) >> ModelRotation);
    StartAlong = FMax(MeleeShaftMax - 4.0, MeleeBladeStart - 16.0);
    OutBase = SimLoc + (((MeleeShaftOrigin + MeleeShaftAxis * StartAlong) * ScaleNow) >> ModelRotation);
    OutTip = SimLoc + (((MeleeShaftOrigin + MeleeShaftAxis * (MeleeBladeEnd + 10.0)) * ScaleNow) >> ModelRotation);
}

simulated function PoseAt(vector GripPosition, rotator GripRotation, float Units, optional bool bSkipCal)
{
    local coords Part,Base;
    local float Measured;
    local vector X,Y,Z;
    local rotator ModelRotation;
    ModelRotation=GripRotation;
    if (bToolAligned)
    {
        GetAxes(GripRotation,X,Y,Z);
        // Inverse authored working frame followed by the current controller
        // frame. Rotate around the measured model grip, not the actor origin.
        ModelRotation=OrthoRotation(X*ToolFrameX.X+Y*ToolFrameY.X+Z*ToolFrameZ.X,
            X*ToolFrameX.Y+Y*ToolFrameY.Y+Z*ToolFrameZ.Y,
            X*ToolFrameX.Z+Y*ToolFrameY.Z+Z*ToolFrameZ.Z);
    }
    SetDrawScale(Units/ModelUnitsPerMetre);
    SetRotation(ModelRotation);
    SetLocation(GripPosition-((PalmLocal*DrawScale)>>ModelRotation));
    bHidden=False;
    if (StockCap!=None && !StockCap.bDeleteMe)
    {
        GetAxes(ModelRotation,X,Y,Z);
        // Seal the hollow rear buttstock face of M14_EBR_Trip cleanly in VR (4.6cm wide x 10.6cm tall)!
        StockCap.SetLocation(GripPosition-X*(0.248*Units)-Z*(0.022*Units));
        StockCap.SetRotation(OrthoRotation(-X,-Y,Z));
        StockCap.SetDrawScale(Units*0.046/100.0);
        StockCap.SetDrawScale3D(vect(1.0,1.0,4.6));
        StockCap.bHidden=False;
    }
    if (bVirtualActionProfile)
        PoseVirtualAction(FClamp(FireBlowback*1.35,0.0,1.0));
    // Physical reload queues magazine/action overrides next. Evaluating now
    // would cache last Tick's detached magazine through a sharp hand movement.
    // Keep the initial translation calibration on its established two-Tick path.
    if (bTranslationCalibrated && class'KFVRWeaponProfile'.static.Manual(KFWeapon(SourceWeapon))!=None) return;
    if (bGenReloadOwned && (!bGenMagFound || bGenMagCalibrated) && (!bGenActionFound || bGenActionCalibrated) && (!bGenSecActionFound || bGenSecActionCalibrated)) return;
    BoneRefresh();
    if (bToolAligned)
    {
        Part=GetBoneCoords(TipBone);
        if (KFVRTrackedWelder(SourceWeapon)!=None)
        { Base=GetBoneCoords('flame_base'); MeasuredToolAxis=Normal(Part.Origin-Base.Origin); }
        else MeasuredToolAxis=Normal(Part.XAxis);
    }
    if (!bSkipCal && !bHidden && (!bPhysicalProfile || bTranslationCalibrated) && ((bGenMagFound && !bGenMagCalibrated) || (bGenActionFound && !bGenActionCalibrated) || (bGenSecActionFound && !bGenSecActionCalibrated)))
        StepGenericBoneCalibration();
    // BoneRefresh does not invalidate the same-frame animation cache. Measure
    // a unit translation on the following ordinary Tick, after it has rendered.
    // Magazine-only profiles stay at rest until a complete interaction needs
    // translation calibration; avoid a visible probe on a timed-reload rifle.
    if (bPhysicalProfile && KFVRHandVisual(self)==None && !bTranslationCalibrated)
    {
        if (bTranslationProbe)
        {
            Part=GetBoneCoords(MagazineBone); Measured=VSize(Part.Origin-MagazineRest())/DrawScale;
            if (Measured>0.01 && Measured<100)
            {
                BoneTranslationScale=Measured; bTranslationCalibrated=True;
                SetBoneLocation(MagazineBone,vect(0,0,0),1.0);
            }
        }
        else
        { SetBoneLocation(MagazineBone,vect(1,0,0),1.0); bTranslationProbe=True; }
    }
}
// Observe the completed mechanical pose, including inserted/rest states.
simulated function SampleMagazinePose()
{
    local coords Part;
    if (bMagazineProfile)
    {
        Part=GetBoneCoords(MagazineBone);
        MeasuredMagazinePosition=Part.Origin;
        MeasuredMagazineX=Part.XAxis; MeasuredMagazineY=Part.YAxis; MeasuredMagazineZ=Part.ZAxis;
    }
    if (bActionProfile) { Part=GetBoneCoords(ActionBone); MeasuredActionPosition=Part.Origin; }
    else MeasuredActionPosition=vect(0,0,0);
}
simulated function PoseVirtualAction(float SlideTravel)
{
    local float T;
    if (!bVirtualActionProfile || VirtualActionProp==None || VirtualActionProp.bDeleteMe) return;
    T=FClamp(SlideTravel,0.0,1.0);
    VirtualActionProp.SetLocation(SlideRest()+((ActionPullAxis*ModelUnitsPerMetre*ActionTravelMetres*T*DrawScale)>>Rotation));
    VirtualActionProp.SetRotation(Rotation);
    VirtualActionProp.SetDrawScale(DrawScale*(ModelUnitsPerMetre/100.0));
    VirtualActionProp.SetDrawScale3D(vect(1.0,1.0,1.0));
    VirtualActionProp.bHidden=bHidden;
}
simulated function vector MagazineRest() { return Location+((MagazineLocal*DrawScale)>>Rotation); }
simulated function vector SlideRest()
{
    if (!bActionProfile && !bVirtualActionProfile) return vect(0,0,0);
    return Location+((SlideLocal*DrawScale)>>Rotation);
}
// Mechanism geometry is independent of magazine insertion. Only a measured
// installed or virtual action can be grabbed; an explicit magazine-only profile can seat.
simulated function bool ManualActionReady()
{
    return (bActionProfile || bVirtualActionProfile) && ActionTravelMetres>0;
}
simulated function bool ManualReloadReady()
{
    return bMagazineProfile && bTranslationCalibrated && bInsertionCalibrated && !bInsertionFailed
        && (ManualActionReady() || bFeedOnSeat);
}
simulated function float ManualActionTravel() { return ActionTravelMetres; }
simulated function vector ManualActionPoint(float Travel)
{
    if (!ManualActionReady()) return vect(0,0,0);
    return SlideRest()+(((ActionPalmOffset+ActionPullAxis*ActionTravelMetres*FClamp(Travel,0,1))*ModelUnitsPerMetre*DrawScale)>>Rotation);
}
simulated function vector HeldMagazinePosition(vector HandPosition,rotator HandRotation)
{
    if (MagazineGrip!=None && MagazineGrip.bCalibrated)
        return HandPosition-((MagazineGrip.PalmLocal*DrawScale)>>HandRotation);
    return HandPosition;
}
// Same native grasp offset, with explicit scale for mechanics evaluated before
// PoseAt. The caller supplies the current validated tracking scale/frame.
simulated function vector HeldMagazinePositionAt(vector HandPosition,rotator HandRotation,float Units)
{
    if (MagazineGrip!=None && MagazineGrip.bCalibrated)
        return HandPosition-((MagazineGrip.PalmLocal*(Units/ModelUnitsPerMetre))>>HandRotation);
    return HandPosition;
}
// Inverse native-grasp mapping: a magazine root becomes its measured palm.
// Omitted Units uses the actual displayed scale; mechanics pass tracking Units.
simulated function vector MagazinePalmPosition(vector MagazineRoot,rotator MagazineRotation,optional float Units)
{
    local float Scale;
    Scale=DrawScale;
    if (Units>0) Scale=Units/ModelUnitsPerMetre;
    if (MagazineGrip!=None && MagazineGrip.bCalibrated)
        return MagazineRoot+((MagazineGrip.PalmLocal*Scale)>>MagazineRotation);
    return MagazineRoot;
}
// Current firearm model axes follow controller aim. Compute the rest/socket
// from that raw frame, without support/recoil or changing the rendered actor.
simulated function vector MagazineRestAt(vector GripPosition,rotator GripRotation,float Units)
{
    return GripPosition+(((MagazineLocal-PalmLocal)*(Units/ModelUnitsPerMetre))>>GripRotation);
}
simulated function vector MagazineSocketPositionAt(vector WorldRoot,vector GripPosition,rotator GripRotation,float Units)
{
    local vector D,P;
    D=((WorldRoot-MagazineRestAt(GripPosition,GripRotation,Units))<<GripRotation)/Units;
    P.X=D dot InsertionX; P.Y=D dot InsertionY; P.Z=D dot InsertionAxis;
    return P;
}
// Inverse of the displayed socket projection. Only presentation uses the final
// visual frame; raw controller geometry remains the authority for rail travel.
simulated function vector MagazineSocketWorld(vector SocketPosition,float Units)
{
    return MagazineRest()+(((InsertionX*SocketPosition.X+InsertionY*SocketPosition.Y
        +InsertionAxis*SocketPosition.Z)*Units)>>Rotation);
}
simulated function float MagazineAlignmentAt(rotator HandRotation,rotator GripRotation)
{
    local float Trace;
    Trace=((MagazineX>>HandRotation) dot (MagazineX>>GripRotation))
        +((MagazineY>>HandRotation) dot (MagazineY>>GripRotation))
        +((MagazineZ>>HandRotation) dot (MagazineZ>>GripRotation));
    return FClamp((Trace-1.0)*0.5,-1.0,1.0);
}
// The seat is the installed magazine root. Socket +Z follows measured travel.
simulated function vector MagazineSocketPosition(vector WorldRoot,float Units)
{
    local vector D,P;
    D=((WorldRoot-MagazineRest())<<Rotation)/Units;
    P.X=D dot InsertionX; P.Y=D dot InsertionY; P.Z=D dot InsertionAxis;
    return P;
}
// Full relative rotation of the held magazine versus its installed socket.
// The trace of the measured orthonormal frames gives cos(angle), including
// roll: matching forward directions alone also accepts an upside-down mag.
simulated function float MagazineAlignmentCos(rotator HandRotation)
{
    local float Trace;
    Trace=((MagazineX>>HandRotation) dot (MagazineX>>Rotation))
        +((MagazineY>>HandRotation) dot (MagazineY>>Rotation))
        +((MagazineZ>>HandRotation) dot (MagazineZ>>Rotation));
    return FClamp((Trace-1.0)*0.5,-1.0,1.0);
}
simulated function Tick(float Delta)
{
    if (StockCap!=None && !StockCap.bDeleteMe && StockCap.bHidden!=bHidden)
        StockCap.bHidden=bHidden;
    if (VirtualActionProp!=None && !VirtualActionProp.bDeleteMe && VirtualActionProp.bHidden!=bHidden)
        VirtualActionProp.bHidden=bHidden;
}
simulated function Destroyed()
{
    local int I;
    if (StockCap!=None) { StockCap.Skins[0]=None; StockCap.Destroy(); StockCap=None; }
    if (VirtualActionProp!=None) { VirtualActionProp.Skins[0]=None; VirtualActionProp.Destroy(); VirtualActionProp=None; }
    if (VirtualActionMat!=None) { VirtualActionMat.Material=None; VirtualActionMat=None; }
    if (StockCapMat!=None) { StockCapMat.Material=None; StockCapMat=None; }
    if (BodyTwoSidedMat!=None) { BodyTwoSidedMat.Material=None; BodyTwoSidedMat=None; }
    if (HoloGlassMat!=None) { HoloGlassMat.Material=None; HoloGlassMat=None; }
    StockCapColor=None; HoloGlassColor=None; OrigHoloGlassSkin=None;
    for (I=0;I<6;I++) if (DualRevShells[I]!=None) { DualRevShells[I].Destroy(); DualRevShells[I]=None; }
    if (MagazineGrip!=None) MagazineGrip.Destroy();
    if (MagazineSocket!=None) MagazineSocket.Destroy();
    Super.Destroyed();
}
simulated function TriggerFireBlowback()
{
    FireBlowback=1.0;
    bBlowbackActive=True;
}
simulated function HideDualRevShellProps()
{
    local int I;
    for (I=0;I<6;I++)
        if (DualRevShells[I]!=None) DualRevShells[I].bHidden=True;
}
simulated function EnsureDualRevShellProps()
{
    local StaticMesh SM;
    local int I;
    if (bDualRevPropsInit || Level.NetMode==NM_DedicatedServer) return;
    bDualRevPropsInit=True;
    SM=StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.Handcannon_Shell",class'StaticMesh',True));
    if (SM==None) return;
    for (I=0;I<6;I++)
    {
        DualRevShells[I]=Spawn(class'KFVRTraderProp',self);
        if (DualRevShells[I]!=None)
        {
            DualRevShells[I].SetupMesh(SM,1.0,True);
            DualRevShells[I].SetDrawScale(1.0);
            DualRevShells[I].bHidden=True;
        }
    }
}
simulated function ClearDualReloadAnim()
{
    local name MagB, SlideB, CylB, SpinB, RootB;
    local int I;
    HideDualRevShellProps();
    if (!bDualAnimActive || SourceWeapon==None) return;
    MagB=DualMagBone(SourceWeapon,bOffhandGun);
    SlideB=DualSlideBone(SourceWeapon,bOffhandGun);
    CylB=DualCylinderBone(SourceWeapon,bOffhandGun);
    SpinB=DualChamberSpinBone(SourceWeapon,bOffhandGun);
    RootB=DualRootBone(SourceWeapon,bOffhandGun);
    if (MagB!='') { SetBoneScale(2,1.0,MagB); SetBoneLocation(MagB,vect(0,0,0),1.0); }
    if (SlideB!='') SetBoneLocation(SlideB,vect(0,0,0),1.0);
    if (CylB!='') SetBoneRotation(CylB,rot(0,0,0),0,0.0);
    if (SpinB!='') SetBoneRotation(SpinB,rot(0,0,0),0,0.0);
    if (RootB!='') SetBoneRotation(RootB,rot(0,0,0),0,0.0);
    if (SourceWeapon.IsA('Dual44Magnum'))
    {
        for (I=0;I<6;I++)
        {
            SetBoneScale(6+I,1.0,DualRevShellBone(bOffhandGun,I));
            SetBoneScale(12+I,1.0,DualRevBulletBone(bOffhandGun,I));
        }
    }
    bDualAnimActive=False;
}
// Weapon-type-specific reload animation on an individual dual-wielded hand:
//  - Pistols (9mm, Deagle, MK23): magazine drop out of grip -> fetch -> insert -> slide rack.
//  - Revolvers (.44 Magnum, Flare Revolver): swing cylinder out & tilt up to dump brass -> load -> flick shut.
simulated function ApplyDualReloadAnim(float Phase, bool bFromEmpty)
{
    local name MagB, SlideB, CylB, SpinB, RootB;
    local float T, DropUnits, SlidePull, OpenDeg, SpinDeg, TiltDeg, SideSign, Scale;
    local rotator R, ShellRot;
    local coords SpinC, ShellC;
    local vector D, GX, GY, GZ, SX, SY, SZ, SPos;
    local int I;
    local bool bShowShells;
    if (SourceWeapon==None || Dualies(SourceWeapon)==None) return;
    if (Phase<=0.001 || Phase>=0.999) { ClearDualReloadAnim(); return; }
    bDualAnimActive=True;
    SideSign=1.0; if (bOffhandGun) SideSign=-1.0;
    RootB=DualRootBone(SourceWeapon,bOffhandGun);

    if (IsDualRevolver(SourceWeapon))
    {
        CylB=DualCylinderBone(SourceWeapon,bOffhandGun);
        SpinB=DualChamberSpinBone(SourceWeapon,bOffhandGun);
        // Capture exact rest-pose chamber offsets in SpinB's local frame BEFORE swinging the cylinder out!
        if (SourceWeapon.IsA('Dual44Magnum') && !bDualRevCaptured && SpinB!='' && DrawScale>0.0001)
        {
            SetBoneRotation(CylB,rot(0,0,0),0,0.0);
            SetBoneRotation(SpinB,rot(0,0,0),0,0.0);
            BoneRefresh();
            SpinC=GetBoneCoords(SpinB);
            if (VSize(SpinC.XAxis)>0.5 && VSize(SpinC.YAxis)>0.5 && VSize(SpinC.ZAxis)>0.5)
            {
                GetAxes(Rotation,GX,GY,GZ);
                DualRevBarrelX.X=GX dot SpinC.XAxis; DualRevBarrelX.Y=GX dot SpinC.YAxis; DualRevBarrelX.Z=GX dot SpinC.ZAxis;
                DualRevBarrelY.X=GY dot SpinC.XAxis; DualRevBarrelY.Y=GY dot SpinC.YAxis; DualRevBarrelY.Z=GY dot SpinC.ZAxis;
                DualRevBarrelZ.X=GZ dot SpinC.XAxis; DualRevBarrelZ.Y=GZ dot SpinC.YAxis; DualRevBarrelZ.Z=GZ dot SpinC.ZAxis;
                bDualRevCaptured=True;
                for (I=0;I<6;I++)
                {
                    ShellC=GetBoneCoords(DualRevShellBone(bOffhandGun,I));
                    D=(ShellC.Origin-SpinC.Origin)/DrawScale;
                    if (VSize(D)<0.05 || VSize(D)>20.0) { bDualRevCaptured=False; break; }
                    DualRevLocalRel[I].X=D dot SpinC.XAxis;
                    DualRevLocalRel[I].Y=D dot SpinC.YAxis;
                    DualRevLocalRel[I].Z=D dot SpinC.ZAxis;
                }
                if (bDualRevCaptured)
                    DualRevChamberSep=VSize(DualRevLocalRel[1]-DualRevLocalRel[0]);
            }
        }
        if (Phase<0.22)
        {
            T=Phase/0.22;
            OpenDeg=62.0*T;
            TiltDeg=34.0*T;
            SpinDeg=0.0;
        }
        else if (Phase<0.80)
        {
            T=(Phase-0.22)/0.58;
            OpenDeg=62.0;
            if (T<0.28) TiltDeg=34.0-52.0*(T/0.28);
            else TiltDeg=-18.0+Sin(T*18.8495)*4.0;
            SpinDeg=T*360.0;
        }
        else
        {
            T=(Phase-0.80)/0.20;
            OpenDeg=62.0*(1.0-T);
            TiltDeg=-18.0*(1.0-T);
            SpinDeg=360.0;
        }
        if (CylB!='')
        {
            R=rot(0,0,0);
            R.Roll=int(SideSign*OpenDeg*(65536.0/360.0));
            SetBoneRotation(CylB,R,0,1.0);
        }
        if (SpinB!='')
        {
            R=rot(0,0,0);
            R.Roll=int(SpinDeg*(65536.0/360.0));
            SetBoneRotation(SpinB,R,0,1.0);
        }
        // Dual44Magnum's stock shell/bullet bones are children of the Revolver frame (NOT Chamber_Fulcrum),
        // so hide them while swung open and render 6 real Handcannon_Shells seated INSIDE the swung-out cylinder!
        if (SourceWeapon.IsA('Dual44Magnum'))
        {
            if (OpenDeg>3.0)
            {
                for (I=0;I<6;I++)
                {
                    SetBoneScale(6+I,0.0,DualRevShellBone(bOffhandGun,I));
                    SetBoneScale(12+I,0.0,DualRevBulletBone(bOffhandGun,I));
                }
                bShowShells=(Phase<0.34 || Phase>=0.56);
                if (bShowShells && bDualRevCaptured && SpinB!='')
                {
                    EnsureDualRevShellProps();
                    BoneRefresh();
                    SpinC=GetBoneCoords(SpinB);
                    SX=Normal(SpinC.XAxis*DualRevBarrelX.X+SpinC.YAxis*DualRevBarrelX.Y+SpinC.ZAxis*DualRevBarrelX.Z);
                    SY=Normal(SpinC.XAxis*DualRevBarrelY.X+SpinC.YAxis*DualRevBarrelY.Y+SpinC.ZAxis*DualRevBarrelY.Z);
                    SZ=Normal(SpinC.XAxis*DualRevBarrelZ.X+SpinC.YAxis*DualRevBarrelZ.Y+SpinC.ZAxis*DualRevBarrelZ.Z);
                    ShellRot=OrthoRotation(SX,SY,SZ);
                    if (DualRevChamberSep>0.1) Scale=FClamp((DualRevChamberSep*DrawScale*0.72)/0.737,0.12,3.0);
                    else Scale=FClamp((0.011*DrawScale*ModelUnitsPerMetre)/0.737,0.12,3.0);
                    for (I=0;I<6;I++)
                    {
                        if (DualRevShells[I]==None) continue;
                        SPos=SpinC.Origin+(SpinC.XAxis*DualRevLocalRel[I].X+SpinC.YAxis*DualRevLocalRel[I].Y+SpinC.ZAxis*DualRevLocalRel[I].Z)*DrawScale;
                        DualRevShells[I].SetLocation(SPos);
                        DualRevShells[I].SetRotation(ShellRot);
                        DualRevShells[I].SetDrawScale(Scale);
                        DualRevShells[I].AmbientGlow=56;
                        DualRevShells[I].bHidden=False;
                    }
                }
                else
                {
                    HideDualRevShellProps();
                }
            }
            else
            {
                HideDualRevShellProps();
                for (I=0;I<6;I++)
                {
                    SetBoneScale(6+I,1.0,DualRevShellBone(bOffhandGun,I));
                    SetBoneScale(12+I,1.0,DualRevBulletBone(bOffhandGun,I));
                }
            }
        }
        return;
    }

    // Semi-auto dual pistol reload (Dual 9mm, Dual Deagle, Dual MK23):
    // Use empirically calibrated 3-axis bone bases and realistic physical travel (14cm mag drop,
    // 4.8cm rearward slide rack) — NEVER call SetBoneRotation on RootB or unscaled offsets
    // (which exploded the frame on Dual9mm/Deagle/MK23 and blasted MK23's slide sideways!).
    MagB=DualMagBone(SourceWeapon,bOffhandGun);
    SlideB=DualSlideBone(SourceWeapon,bOffhandGun);
    DropUnits=0.0;
    SlidePull=0.0;
    if (Phase<0.26)
    {
        T=Phase/0.26;
        DropUnits=T*0.14*ModelUnitsPerMetre;
        if (bFromEmpty) SlidePull=1.0;
        if (MagB!='')
        {
            SetBoneScale(2,1.0,MagB);
            if (bGenMagCalibrated) SetBoneLocation(MagB,GenModelToBoneOffset(vect(0,0,-1)*DropUnits,False),1.0);
            else if (bTranslationCalibrated) SetBoneLocation(MagB,MechanicalOffset(vect(0,0,-1)*DropUnits,False),1.0);
        }
    }
    else if (Phase<0.44)
    {
        if (bFromEmpty) SlidePull=1.0;
        if (MagB!='') { SetBoneScale(2,0.0,MagB); SetBoneLocation(MagB,vect(0,0,0),1.0); }
    }
    else if (Phase<0.78)
    {
        T=(Phase-0.44)/0.34;
        DropUnits=(1.0-T)*0.14*ModelUnitsPerMetre;
        if (bFromEmpty) SlidePull=1.0;
        if (MagB!='')
        {
            SetBoneScale(2,1.0,MagB);
            if (bGenMagCalibrated) SetBoneLocation(MagB,GenModelToBoneOffset(vect(0,0,-1)*DropUnits,False),1.0);
            else if (bTranslationCalibrated) SetBoneLocation(MagB,MechanicalOffset(vect(0,0,-1)*DropUnits,False),1.0);
        }
    }
    else
    {
        T=(Phase-0.78)/0.22;
        if (MagB!='') { SetBoneScale(2,1.0,MagB); SetBoneLocation(MagB,vect(0,0,0),1.0); }
        SlidePull=Sin(T*3.14159);
    }
    if (SlideB!='')
    {
        if (bGenActionCalibrated)
            SetBoneLocation(SlideB,GenModelToBoneOffset(vect(-1,0,0)*(SlidePull*0.048*ModelUnitsPerMetre),True),1.0);
        else if (bTranslationCalibrated)
            SetBoneLocation(SlideB,MechanicalOffset(vect(-1,0,0)*(SlidePull*0.048*ModelUnitsPerMetre),True),1.0);
    }
}
// Poses an individual non-revolver dual pistol during the 3-step physical reload:
//   Step 0 (Ready):     mag seated; slide locked back on empty or snapping forward from SlideSnap.
//   Step 1 (MagOut):    AnimT 0..1 drops old mag 14cm out of grip then hides it; slide locked back.
//   Step 2 (NeedsRack): AnimT 0..1 slides fresh mag 14cm up into grip; slide held back until racked.
simulated function ApplyDualManualPose(int Step, float AnimT, bool bEmptyLock, optional float SlideSnap)
{
    local name MagB, SlideB;
    local float T, DropUnits, SlidePull;
    if (SourceWeapon==None || Dualies(SourceWeapon)==None || IsDualRevolver(SourceWeapon)) return;
    if (Step==0 && !bEmptyLock && SlideSnap<=0.001)
    {
        ClearDualReloadAnim();
        return;
    }
    bDualAnimActive=True;
    MagB=DualMagBone(SourceWeapon,bOffhandGun);
    SlideB=DualSlideBone(SourceWeapon,bOffhandGun);
    DropUnits=0.0;
    SlidePull=0.0;
    T=FClamp(AnimT,0.0,1.0);

    if (Step==1)
    {
        SlidePull=1.0;
        if (MagB!='')
        {
            if (T<1.0)
            {
                DropUnits=T*0.14*ModelUnitsPerMetre;
                SetBoneScale(2,1.0,MagB);
                if (bGenMagCalibrated) SetBoneLocation(MagB,GenModelToBoneOffset(vect(0,0,-1)*DropUnits,False),1.0);
                else if (bTranslationCalibrated) SetBoneLocation(MagB,MechanicalOffset(vect(0,0,-1)*DropUnits,False),1.0);
            }
            else
            {
                SetBoneScale(2,0.0,MagB);
                SetBoneLocation(MagB,vect(0,0,0),1.0);
            }
        }
    }
    else if (Step==2)
    {
        SlidePull=1.0;
        DropUnits=(1.0-T)*0.14*ModelUnitsPerMetre;
        if (MagB!='')
        {
            SetBoneScale(2,1.0,MagB);
            if (bGenMagCalibrated) SetBoneLocation(MagB,GenModelToBoneOffset(vect(0,0,-1)*DropUnits,False),1.0);
            else if (bTranslationCalibrated) SetBoneLocation(MagB,MechanicalOffset(vect(0,0,-1)*DropUnits,False),1.0);
        }
    }
    else
    {
        if (MagB!='') { SetBoneScale(2,1.0,MagB); SetBoneLocation(MagB,vect(0,0,0),1.0); }
        if (bEmptyLock) SlidePull=1.0;
        else SlidePull=FClamp(SlideSnap,0.0,1.0);
    }

    if (SlideB!='')
    {
        if (bGenActionCalibrated)
            SetBoneLocation(SlideB,GenModelToBoneOffset(vect(-1,0,0)*(SlidePull*0.048*ModelUnitsPerMetre),True),1.0);
        else if (bTranslationCalibrated)
            SetBoneLocation(SlideB,MechanicalOffset(vect(-1,0,0)*(SlidePull*0.048*ModelUnitsPerMetre),True),1.0);
    }
}
simulated function ClearGenericMagReloadAnim()
{
    local name MagB;
    if (!bGenericMagAnimActive) return;
    MagB=GenMagBone;
    if (MagB=='') MagB='Magazine';
    SetBoneScale(2,1.0,MagB);
    SetBoneDirection(MagB,rot(0,0,0),,0.0,1);
    SetBoneLocation(MagB,vect(0,0,0),1.0);
    bGenericMagAnimActive=False;
}
simulated function ApplyGenericMagReloadAnim(float Phase)
{
    local float T;
    local name MagB;
    if (SourceWeapon==None || bMagazineProfile) return;
    MagB=GenMagBone;
    if (MagB=='') MagB='Magazine';
    if (Phase<=0.001 || Phase>=0.999) { ClearGenericMagReloadAnim(); return; }
    bGenericMagAnimActive=True;
    if (Phase<0.28)
    {
        T=Phase/0.28;
        SetBoneScale(2,1.0,MagB);
        if (bGenMagCalibrated) SetBoneLocation(MagB,GenModelToBoneOffset(vect(0,0,-1)*(T*36.0),False),1.0);
        else SetBoneLocation(MagB,vect(0,0,-1)*(T*36.0),1.0);
    }
    else if (Phase<0.48)
    {
        SetBoneScale(2,0.0,MagB);
        SetBoneLocation(MagB,vect(0,0,0),1.0);
    }
    else if (Phase<0.82)
    {
        T=(Phase-0.48)/0.34;
        SetBoneScale(2,1.0,MagB);
        if (bGenMagCalibrated) SetBoneLocation(MagB,GenModelToBoneOffset(vect(0,0,-1)*((1.0-T)*36.0),False),1.0);
        else SetBoneLocation(MagB,vect(0,0,-1)*((1.0-T)*36.0),1.0);
    }
    else
    {
        SetBoneScale(2,1.0,MagB);
        SetBoneLocation(MagB,vect(0,0,0),1.0);
    }
}
simulated function bool TryPickGenericBone(name Cand, out coords OutC)
{
    if (Cand=='' || Cand=='RootBone' || Cand==TipBone) return False;
    OutC=GetBoneCoords(Cand);
    if (VSize(OutC.Origin)<1.0) return False;
    if (VSize(OutC.Origin-PalmLocal)<1.5 || VSize(OutC.Origin-PalmLocal)>350.0) return False;
    if (Abs(VSize(OutC.XAxis)-1.0)>0.05 || Abs(OutC.XAxis dot OutC.YAxis)>0.05) return False;
    return True;
}
simulated function DiscoverGenericReloadBones(Weapon Source)
{
    local name MagCands[16], ActCands[14];
    local int I;
    local coords C;
    if (Dualies(Source)!=None && !IsDualRevolver(Source))
    {
        if (TryPickGenericBone(DualMagBone(Source,bOffhandGun),C))
        {
            GenMagBone=DualMagBone(Source,bOffhandGun);
            GenMagLocal=C.Origin;
            GenMagX=Normal(C.XAxis); GenMagY=Normal(C.YAxis); GenMagZ=Normal(C.ZAxis);
            bGenMagFound=True;
        }
        if (TryPickGenericBone(DualSlideBone(Source,bOffhandGun),C))
        {
            GenActionBone=DualSlideBone(Source,bOffhandGun);
            GenActionLocal=C.Origin;
            bGenActionFound=True;
        }
        GenCalStep=0;
        return;
    }
    // MP5_Trip parks 'Full_Magazine' behind the stock at Mag in Tact Vest Position;
    // its seated in-gun magazine bone is 'Empty_Magazine'!
    if (Source!=None && Source.IsA('MP5MMedicGun') && TryPickGenericBone('Empty_Magazine',C))
    {
        GenMagBone='Empty_Magazine';
        GenMagLocal=C.Origin;
        GenMagX=Normal(C.XAxis); GenMagY=Normal(C.YAxis); GenMagZ=Normal(C.ZAxis);
        bGenMagFound=True;
    }
    MagCands[0]='Magazine'; MagCands[1]='MagazineAK'; MagCands[2]='Mac11_Mag';
    MagCands[3]='Magazine_Drum'; MagCands[4]='ThompsonDrum'; MagCands[5]='Thompson_Drum';
    MagCands[6]='Mag'; MagCands[7]='Empty_Magazine'; MagCands[8]='Full_Magazine';
    MagCands[9]='Canister'; MagCands[10]='Rocket'; MagCands[11]='Arrow';
    MagCands[12]='MagazineBone'; MagCands[13]='TankBone'; MagCands[14]='RocketBone'; MagCands[15]='ArrowBone';

    // Only prioritize 'Pump Handle' / 'Pump' ahead of 'Charging Handle' / 'Bolt' on genuine
    // pump-action shotguns (Shotgun, CamoShotgun, TrenchGun, KSG); rifles like M4AssaultRifle
    // carry a leftover 'Pump Handle' bone in their skeleton and MUST bind 'Charging Handle'!
    if (class'KFVRChamberReload'.static.IsPumpAction(KFWeapon(Source))
        || class'KFVRUniversalReload'.static.IsPumpActionMagWeapon(KFWeapon(Source)))
    {
        ActCands[0]='Pump Handle'; ActCands[1]='Pump'; ActCands[2]='Charging_Handle';
        ActCands[3]='ChargingHandle'; ActCands[4]='Charging Handle'; ActCands[5]='Charging_Bolt';
        ActCands[6]='Mac11_Bolt'; ActCands[7]='Launcher'; ActCands[8]='Bolt';
        ActCands[9]='Slide'; ActCands[10]='PumpBone'; ActCands[11]='SlideBone';
        ActCands[12]='LeverBone'; ActCands[13]='BoltBone';
    }
    else
    {
        ActCands[0]='Charging_Handle'; ActCands[1]='ChargingHandle'; ActCands[2]='Charging Handle';
        ActCands[3]='Charging_Bolt'; ActCands[4]='Mac11_Bolt'; ActCands[5]='Launcher';
        ActCands[6]='Bolt'; ActCands[7]='Slide'; ActCands[8]='Pump';
        ActCands[9]='Pump Handle'; ActCands[10]='PumpBone'; ActCands[11]='SlideBone';
        ActCands[12]='LeverBone'; ActCands[13]='BoltBone';
    }

    if (!bGenMagFound)
    {
        for (I=0;I<16;I++)
        {
            if (TryPickGenericBone(MagCands[I],C))
            {
                GenMagBone=MagCands[I];
                GenMagLocal=C.Origin;
                GenMagX=Normal(C.XAxis); GenMagY=Normal(C.YAxis); GenMagZ=Normal(C.ZAxis);
                bGenMagFound=True;
                break;
            }
        }
    }
    for (I=0;I<14;I++)
    {
        if (ActCands[I]==GenMagBone) continue;
        if (TryPickGenericBone(ActCands[I],C))
        {
            GenActionBone=ActCands[I];
            GenActionLocal=C.Origin;
            bGenActionFound=True;
            break;
        }
    }
    // On pump shotguns (Shotgun_Trip: 'Pump Handle' + 'Charging Handle'; TrenchGun: 'Pump' + 'Bolt')
    // and rifles with a separate Charging_Handle + Bolt (M4, Camo M4, M4203, M7A3, Kriss),
    // animate BOTH the primary pump/handle AND the secondary ejection-port bolt together!
    if (bGenActionFound && GenActionBone=='Pump Handle' && TryPickGenericBone('Charging Handle',C))
    {
        GenSecActionBone='Charging Handle';
        GenSecActionLocal=C.Origin;
        bGenSecActionFound=True;
    }
    else if (bGenActionFound && GenActionBone!='Bolt' && TryPickGenericBone('Bolt',C))
    {
        GenSecActionBone='Bolt';
        GenSecActionLocal=C.Origin;
        bGenSecActionFound=True;
    }
    GenCalStep=0;
    if (bGenMagFound || bGenActionFound)
        Log("KFVR_UNIVERSAL_CAL weapon=" $ Source.Class $ " mag=" $ GenMagBone $ ":" $ GenMagLocal $ " action=" $ GenActionBone $ ":" $ GenActionLocal $ " sec=" $ GenSecActionBone);
}
simulated function vector GenMagRest()
{
    if (bGenMagFound) return Location+((GenMagLocal*DrawScale)>>Rotation);
    return Location+(((PalmLocal+vect(45.0,0.0,-18.0))*DrawScale)>>Rotation);
}
simulated function vector GenActionRest()
{
    if (bGenActionFound) return Location+((GenActionLocal*DrawScale)>>Rotation);
    return Location+(((PalmLocal+vect(32.0,0.0,14.0))*DrawScale)>>Rotation);
}
simulated function vector GenSecActionRest()
{
    if (bGenSecActionFound) return Location+((GenSecActionLocal*DrawScale)>>Rotation);
    return GenActionRest();
}
simulated function StepGenericBoneCalibration()
{
    local coords Part;
    local vector D;
    if (bHidden || DrawScale<=0.0001 || KFVRHandVisual(self)!=None) return;
    if (bGenMagFound && !bGenMagCalibrated)
    {
        if (GenCalStep==0) { SetBoneLocation(GenMagBone,vect(1,0,0),1.0); GenCalStep=1; return; }
        if (GenCalStep==1)
        {
            Part=GetBoneCoords(GenMagBone);
            GenMagBasisX=((Part.Origin-GenMagRest())<<Rotation)/DrawScale;
            SetBoneLocation(GenMagBone,vect(0,1,0),1.0); GenCalStep=2; return;
        }
        if (GenCalStep==2)
        {
            Part=GetBoneCoords(GenMagBone);
            GenMagBasisY=((Part.Origin-GenMagRest())<<Rotation)/DrawScale;
            SetBoneLocation(GenMagBone,vect(0,0,1),1.0); GenCalStep=3; return;
        }
        if (GenCalStep==3)
        {
            Part=GetBoneCoords(GenMagBone);
            GenMagBasisZ=((Part.Origin-GenMagRest())<<Rotation)/DrawScale;
            SetBoneLocation(GenMagBone,vect(0,0,0),1.0);
            if ((GenMagBasisX dot GenMagBasisX)>0.0001 && (GenMagBasisY dot GenMagBasisY)>0.0001 && (GenMagBasisZ dot GenMagBasisZ)>0.0001)
            {
                bGenMagCalibrated=True;
                GenCalRetries=0;
                GenCalStep=4;
            }
            else if (GenCalRetries<8)
            {
                GenCalRetries++;
                GenCalStep=0;
            }
            else
            {
                bGenMagFound=False;
                GenCalRetries=0;
                GenCalStep=4;
            }
            return;
        }
    }
    else if (GenCalStep<4) GenCalStep=4;

    if (bGenActionFound && !bGenActionCalibrated)
    {
        if (GenCalStep==4) { SetBoneLocation(GenActionBone,vect(1,0,0),1.0); GenCalStep=5; return; }
        if (GenCalStep==5)
        {
            Part=GetBoneCoords(GenActionBone);
            D=((Part.Origin-GenActionRest())<<Rotation)/DrawScale;
            GenActBasisX=D;
            SetBoneLocation(GenActionBone,vect(0,1,0),1.0); GenCalStep=6; return;
        }
        if (GenCalStep==6)
        {
            Part=GetBoneCoords(GenActionBone);
            GenActBasisY=((Part.Origin-GenActionRest())<<Rotation)/DrawScale;
            SetBoneLocation(GenActionBone,vect(0,0,1),1.0); GenCalStep=7; return;
        }
        if (GenCalStep==7)
        {
            Part=GetBoneCoords(GenActionBone);
            GenActBasisZ=((Part.Origin-GenActionRest())<<Rotation)/DrawScale;
            SetBoneLocation(GenActionBone,vect(0,0,0),1.0);
            if ((GenActBasisX dot GenActBasisX)>0.0001 && (GenActBasisY dot GenActBasisY)>0.0001 && (GenActBasisZ dot GenActBasisZ)>0.0001)
            {
                bGenActionCalibrated=True;
                GenCalRetries=0;
                GenCalStep=8;
            }
            else if (GenCalRetries<8)
            {
                GenCalRetries++;
                GenCalStep=4;
            }
            else
            {
                bGenActionFound=False;
                GenCalRetries=0;
                GenCalStep=8;
            }
            return;
        }
    }
    else if (GenCalStep<8) GenCalStep=8;

    if (bGenSecActionFound && !bGenSecActionCalibrated)
    {
        if (GenCalStep==8) { SetBoneLocation(GenSecActionBone,vect(1,0,0),1.0); GenCalStep=9; return; }
        if (GenCalStep==9)
        {
            Part=GetBoneCoords(GenSecActionBone);
            GenSecActBasisX=((Part.Origin-GenSecActionRest())<<Rotation)/DrawScale;
            SetBoneLocation(GenSecActionBone,vect(0,1,0),1.0); GenCalStep=10; return;
        }
        if (GenCalStep==10)
        {
            Part=GetBoneCoords(GenSecActionBone);
            GenSecActBasisY=((Part.Origin-GenSecActionRest())<<Rotation)/DrawScale;
            SetBoneLocation(GenSecActionBone,vect(0,0,1),1.0); GenCalStep=11; return;
        }
        if (GenCalStep==11)
        {
            Part=GetBoneCoords(GenSecActionBone);
            GenSecActBasisZ=((Part.Origin-GenSecActionRest())<<Rotation)/DrawScale;
            SetBoneLocation(GenSecActionBone,vect(0,0,0),1.0);
            if ((GenSecActBasisX dot GenSecActBasisX)>0.0001 && (GenSecActBasisY dot GenSecActBasisY)>0.0001 && (GenSecActBasisZ dot GenSecActBasisZ)>0.0001)
            {
                bGenSecActionCalibrated=True;
                GenCalRetries=0;
                GenCalStep=12;
            }
            else if (GenCalRetries<8)
            {
                GenCalRetries++;
                GenCalStep=8;
            }
            else
            {
                bGenSecActionFound=False;
                GenCalRetries=0;
                GenCalStep=12;
            }
            return;
        }
    }
}
static function vector ProjectModelToBoneBasis(vector ModelOff, vector BX, vector BY, vector BZ)
{
    local vector OutV;
    local float Lx, Ly, Lz;
    Lx=BX dot BX; Ly=BY dot BY; Lz=BZ dot BZ;
    if (Lx<0.0001 || Ly<0.0001 || Lz<0.0001) return vect(0,0,0);
    OutV.X=(ModelOff dot BX)/Lx;
    OutV.Y=(ModelOff dot BY)/Ly;
    OutV.Z=(ModelOff dot BZ)/Lz;
    return OutV;
}
simulated function vector GenModelToBoneOffset(vector ModelOff, bool bAction)
{
    if (bAction) return ProjectModelToBoneBasis(ModelOff,GenActBasisX,GenActBasisY,GenActBasisZ);
    return ProjectModelToBoneBasis(ModelOff,GenMagBasisX,GenMagBasisY,GenMagBasisZ);
}
simulated function vector GenSecModelToBoneOffset(vector ModelOff)
{
    return ProjectModelToBoneBasis(ModelOff,GenSecActBasisX,GenSecActBasisY,GenSecActBasisZ);
}
simulated function ClearGenericPhysicalPose()
{
    bGenReloadOwned=False;
    if (MagazineGrip!=None && MagazineGrip.bGenericMagazine) MagazineGrip.bHidden=True;
    if (bGenMagFound)
    {
        SetBoneScale(2,1.0,GenMagBone);
        SetBoneDirection(GenMagBone,rot(0,0,0),,0.0,1);
        SetBoneLocation(GenMagBone,vect(0,0,0),1.0);
        if (!bGenMagCalibrated && GenCalStep<4) GenCalStep=0;
    }
    if (bGenActionFound)
    {
        SetBoneLocation(GenActionBone,vect(0,0,0),1.0);
        SetBoneDirection(GenActionBone,rot(0,0,0),,0.0,1);
        if (!bGenActionCalibrated && GenCalStep>=4 && GenCalStep<8) GenCalStep=4;
    }
    if (bGenSecActionFound)
    {
        SetBoneLocation(GenSecActionBone,vect(0,0,0),1.0);
        SetBoneDirection(GenSecActionBone,rot(0,0,0),,0.0,1);
        if (!bGenSecActionCalibrated && GenCalStep>=8 && GenCalStep<12) GenCalStep=8;
    }
    if (SourceWeapon!=None && SourceWeapon.IsA('Crossbow'))
    {
        SetBoneDirection('Bow_1_L',rot(0,0,0),,0.0,1);
        SetBoneDirection('Bow_1_R',rot(0,0,0),,0.0,1);
    }
}
simulated function PoseGenericReload(bool bMagInserted, bool bMagHeld, vector HandPos, rotator HandRot, float ActionTravel01, optional float BoltLift01, optional bool bLeftHanded, optional float MagGuideAlpha, optional bool bOpenBoltEmpty)
{
    local vector ModelOff, HX, HY, HZ, PalmCenter, BodyOffM, BX, BY, BZ;
    local rotator Desired, LiftTurn, FlexTurn;
    local float T, InwardY, Units, TravelM;
    local coords C;
    bGenReloadOwned=True;
    Units=DrawScale*ModelUnitsPerMetre;
    if (MagazineGrip!=None && MagazineGrip.bGenericMagazine)
    {
        if (bMagHeld && !bLeftHanded) MagazineGrip.PoseAt(HandPos,HandRot,Units);
        else MagazineGrip.bHidden=True;
    }
    if (bGenMagFound && bGenMagCalibrated)
    {
        if (bMagHeld)
        {
            SetBoneScale(2,1.0,GenMagBone);
            if (MagazineGrip!=None && MagazineGrip.bCalibrated && MagazineGrip.bGenericMagazine && !bLeftHanded)
            {
                // Magazine-Rest space (1:1 with SCAR PoseMagazine): magazine stays upright
                // aligned to controller HandRot while LeftHand wraps all 15 sculpted fingers around it!
                PalmCenter=MagazineGrip.HeldMagWorldPos(HandPos,HandRot,Units);
            }
            else
            {
                GetAxes(HandRot,HX,HY,HZ);
                InwardY=1.0; if (bLeftHanded) InwardY=-1.0;
                BodyOffM=HeldMagBodyOffsetM(SourceWeapon);
                PalmCenter=HandPos+HX*((0.076+BodyOffM.X)*Units)+HY*(InwardY*(0.024+BodyOffM.Y)*Units)+HZ*((0.012+BodyOffM.Z)*Units);
            }
            Desired=OrthoRotation(GenMagX>>HandRot,GenMagY>>HandRot,GenMagZ>>HandRot);
            ModelOff=((PalmCenter-Location)<<Rotation)/DrawScale-GenMagLocal;
            SetBoneDirection(GenMagBone,Desired,vect(0,0,0),1.0,1);
            SetBoneLocation(GenMagBone,GenModelToBoneOffset(ModelOff,False),1.0);
        }
        else if (bMagInserted)
        {
            SetBoneScale(2,1.0,GenMagBone);
            SetBoneDirection(GenMagBone,rot(0,0,0),,0.0,1);
            SetBoneLocation(GenMagBone,vect(0,0,0),1.0);
        }
        else
        {
            SetBoneScale(2,0.0,GenMagBone);
            SetBoneDirection(GenMagBone,rot(0,0,0),,0.0,1);
            SetBoneLocation(GenMagBone,vect(0,0,0),1.0);
        }
    }
    if (bGenActionFound && bGenActionCalibrated)
    {
        T=FClamp(ActionTravel01,0.0,1.0);
        if (T<=0.001 && FireBlowback>0.001 && SourceWeapon!=None
            && !SourceWeapon.IsA('Crossbow') && !SourceWeapon.IsA('M99SniperRifle') && !SourceWeapon.IsA('SPSniperRifle')
            && !SourceWeapon.IsA('KSGShotgun'))
            T=FClamp(FireBlowback*1.15,0.0,1.0);
        if (SourceWeapon!=None && SourceWeapon.IsA('Crossbow'))
        {
            // Crossbow_Trip Idle has Launcher ALREADY cocked at the rear latch (+4.03 vs Bow_base +21.02).
            // When uncocked (T=0), slide Launcher forward (+14.5 cm) toward the bow and relax limbs forward;
            // pulling the drawstring back (T -> 1) pulls Launcher back to rest (0) and flexes limbs into tension!
            SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(1,0,0)*((1.0-T)*0.145*ModelUnitsPerMetre),True),1.0);
        }
        else if (SourceWeapon!=None && SourceWeapon.IsA('MKb42AssaultRifle'))
        {
            // Open-bolt MKb42(H): Idle Bolt sits at rear sear (X=52.4), slot runs FORWARD +9.5cm to X=81.0!
            // Empty/needs-rack rests FORWARD (+9.5cm) and pulls rearward to 0.0; firing cycles FORWARD (+7.5cm) inside slot!
            if (bOpenBoltEmpty)
                SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(1,0,0)*((1.0-T)*0.095*ModelUnitsPerMetre),True),1.0);
            else
                SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(1,0,0)*(T*0.075*ModelUnitsPerMetre),True),1.0);
        }
        else if (SourceWeapon!=None && (SourceWeapon.IsA('ThompsonDrumSMG') || SourceWeapon.IsA('SPThompsonSMG')))
        {
            // Open-bolt M1928 Thompson Drum & Dr. T's Lead Delivery System: Idle Bolt sits at rear sear (X=61.7,
            // just ahead of rear iron sight), closed position runs +9.2cm FORWARD inside receiver slot!
            if (bOpenBoltEmpty)
                SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(1,0,0)*((1.0-T)*0.092*ModelUnitsPerMetre),True),1.0);
            else
                SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(1,0,0)*(T*0.068*ModelUnitsPerMetre),True),1.0);
        }
        else
        {
            TravelM=0.082;
            if (SourceWeapon!=None && SourceWeapon.IsA('M99SniperRifle')) TravelM=0.115;
            else if (SourceWeapon!=None && SourceWeapon.IsA('KSGShotgun')) TravelM=0.095;
            else if (SourceWeapon!=None && SourceWeapon.IsA('ThompsonSMG')) TravelM=0.052;
            SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(-1,0,0)*(T*TravelM*ModelUnitsPerMetre),True),1.0);
            if (bGenSecActionFound && bGenSecActionCalibrated)
                SetBoneLocation(GenSecActionBone,ProjectModelToBoneBasis(vect(-1,0,0)*(T*TravelM*ModelUnitsPerMetre),GenSecActBasisX,GenSecActBasisY,GenSecActBasisZ),1.0);
        }

        // Rotate bolt-action handle upward (55 deg) when unlocked / pulled back on M99 & Single Piston Longmusket!
        if (BoltLift01>0.02)
        {
            if (!bBoltRestCaptured)
            {
                SetBoneDirection(GenActionBone,rot(0,0,0),,0.0,1);
                BoneRefresh();
                C=GetBoneCoords(GenActionBone);
                if (VSize(C.XAxis)>0.5 && VSize(C.YAxis)>0.5)
                {
                    BoltRestX=Normal(C.XAxis<<Rotation);
                    BoltRestY=Normal(C.YAxis<<Rotation);
                    BoltRestZ=Normal(C.ZAxis<<Rotation);
                    bBoltRestCaptured=True;
                }
            }
            if (bBoltRestCaptured)
            {
                LiftTurn=rot(0,0,0);
                LiftTurn.Roll=-int(FClamp(BoltLift01,0.0,1.0)*55.0*(65536.0/360.0));
                BX=(BoltRestX>>LiftTurn)>>Rotation;
                BY=(BoltRestY>>LiftTurn)>>Rotation;
                BZ=(BoltRestZ>>LiftTurn)>>Rotation;
                SetBoneDirection(GenActionBone,OrthoRotation(BX,BY,BZ),vect(0,0,0),1.0,1);
            }
        }
        else if (bBoltRestCaptured)
        {
            SetBoneDirection(GenActionBone,rot(0,0,0),,0.0,1);
        }

        // Relax Crossbow limbs forward when uncocked (1-T) and flex back into authentic cocked pose as drawn!
        if (SourceWeapon!=None && SourceWeapon.IsA('Crossbow'))
        {
            if (!bBowRestCaptured)
            {
                SetBoneDirection('Bow_1_L',rot(0,0,0),,0.0,1);
                SetBoneDirection('Bow_1_R',rot(0,0,0),,0.0,1);
                BoneRefresh();
                C=GetBoneCoords('Bow_1_L');
                if (VSize(C.XAxis)>0.5)
                {
                    BowLRestX=Normal(C.XAxis<<Rotation); BowLRestY=Normal(C.YAxis<<Rotation); BowLRestZ=Normal(C.ZAxis<<Rotation);
                    C=GetBoneCoords('Bow_1_R');
                    if (VSize(C.XAxis)>0.5)
                    {
                        BowRRestX=Normal(C.XAxis<<Rotation); BowRRestY=Normal(C.YAxis<<Rotation); BowRRestZ=Normal(C.ZAxis<<Rotation);
                        bBowRestCaptured=True;
                    }
                }
            }
            if (bBowRestCaptured && (1.0-T)>0.02)
            {
                FlexTurn=rot(0,0,0);
                FlexTurn.Yaw=int((1.0-T)*15.0*(65536.0/360.0));
                SetBoneDirection('Bow_1_L',OrthoRotation((BowLRestX>>FlexTurn)>>Rotation,(BowLRestY>>FlexTurn)>>Rotation,(BowLRestZ>>FlexTurn)>>Rotation),vect(0,0,0),1.0,1);
                FlexTurn.Yaw=-int((1.0-T)*15.0*(65536.0/360.0));
                SetBoneDirection('Bow_1_R',OrthoRotation((BowRRestX>>FlexTurn)>>Rotation,(BowRRestY>>FlexTurn)>>Rotation,(BowRRestZ>>FlexTurn)>>Rotation),vect(0,0,0),1.0,1);
            }
            else if (bBowRestCaptured)
            {
                SetBoneDirection('Bow_1_L',rot(0,0,0),,0.0,1);
                SetBoneDirection('Bow_1_R',rot(0,0,0),,0.0,1);
            }
        }
    }
    BoneRefresh();
}
simulated function UpdateFireBlowback(float RealDelta, bool bManualActionOwned)
{
    local float Travel;
    local name SlideB;
    if (bDualAnimActive) { FireBlowback=0.0; bBlowbackActive=False; return; }
    if ((!bActionProfile && !bVirtualActionProfile) || !bTranslationCalibrated)
    {
        // Generic dual pistols (DualDeagle, DualMK23, MP Dualies): strictly use empirically
        // calibrated 3-axis slide basis so DualMK23's 90-deg skeleton kicks straight rearward, NEVER sideways!
        if (bBlowbackActive && Dualies(SourceWeapon)!=None && !IsDualRevolver(SourceWeapon))
        {
            SlideB=DualSlideBone(SourceWeapon,bOffhandGun);
            if (SlideB!='' && bGenActionCalibrated)
            {
                Travel=FClamp(FireBlowback*1.35,0.0,1.0);
                SetBoneLocation(SlideB,GenModelToBoneOffset(vect(-1,0,0)*(Travel*0.046*ModelUnitsPerMetre),True),1.0);
                FireBlowback=FMax(0.0,FireBlowback-RealDelta*12.0);
                if (FireBlowback<=0.0) { SetBoneLocation(SlideB,vect(0,0,0),1.0); bBlowbackActive=False; }
                return;
            }
            FireBlowback=0.0; bBlowbackActive=False;
            return;
        }
        // Generic auto-discovered rifle/SMG/shotgun bolt blowback on every shot!
        if (bBlowbackActive && bGenActionFound && bGenActionCalibrated
            && (SourceWeapon==None || !SourceWeapon.IsA('KSGShotgun')))
        {
            if (bManualActionOwned) { FireBlowback=0.0; bBlowbackActive=False; return; }
            Travel=FClamp(FireBlowback*1.15,0.0,1.0);
            if (SourceWeapon!=None && SourceWeapon.IsA('MKb42AssaultRifle'))
                SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(1,0,0)*(Travel*0.075*ModelUnitsPerMetre),True),1.0);
            else if (SourceWeapon!=None && (SourceWeapon.IsA('ThompsonDrumSMG') || SourceWeapon.IsA('SPThompsonSMG')))
                SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(1,0,0)*(Travel*0.068*ModelUnitsPerMetre),True),1.0);
            else if (SourceWeapon!=None && SourceWeapon.IsA('ThompsonSMG'))
                SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(-1,0,0)*(Travel*0.048*ModelUnitsPerMetre),True),1.0);
            else
            {
                SetBoneLocation(GenActionBone,GenModelToBoneOffset(vect(-1,0,0)*(Travel*0.060*ModelUnitsPerMetre),True),1.0);
                if (bGenSecActionFound && bGenSecActionCalibrated)
                    SetBoneLocation(GenSecActionBone,ProjectModelToBoneBasis(vect(-1,0,0)*(Travel*0.060*ModelUnitsPerMetre),GenSecActBasisX,GenSecActBasisY,GenSecActBasisZ),1.0);
            }
            FireBlowback=FMax(0.0,FireBlowback-RealDelta*13.0);
            if (FireBlowback<=0.0)
            {
                SetBoneLocation(GenActionBone,vect(0,0,0),1.0);
                if (bGenSecActionFound && bGenSecActionCalibrated) SetBoneLocation(GenSecActionBone,vect(0,0,0),1.0);
                bBlowbackActive=False;
            }
        }
        return;
    }
    if (bManualActionOwned) { FireBlowback=0.0; bBlowbackActive=False; return; }
    if (!bBlowbackActive) return;
    Travel=FClamp(FireBlowback*1.35,0.0,1.0);
    if (bActionProfile)
        SetBoneLocation(ActionBone,MechanicalOffset(ActionPullAxis*ModelUnitsPerMetre*ActionTravelMetres*Travel,True),1.0);
    if (bVirtualActionProfile)
        PoseVirtualAction(Travel);
    FireBlowback=FMax(0.0,FireBlowback-RealDelta*12.0);
    if (FireBlowback<=0.0)
    {
        if (bActionProfile) SetBoneLocation(ActionBone,vect(0,0,0),1.0);
        if (bVirtualActionProfile) PoseVirtualAction(0.0);
        bBlowbackActive=False;
    }
}
simulated function vector ShellEjectWorld(vector MuzzlePos, rotator ShotRot, float Units, optional name ShellBone)
{
    local coords C;
    local vector X,Y,Z;
    local float Dist, SideSign;
    if (ShellBone=='') ShellBone='Shell_eject';
    C=GetBoneCoords(ShellBone);
    Dist=VSize(C.Origin-MuzzlePos);
    if (VSize(C.Origin-Location)>0.5 && Dist>0.02*Units && Dist<0.85*Units)
        return C.Origin;
    GetAxes(ShotRot,X,Y,Z);
    SideSign=1.0; if (bOffhandGun) SideSign=-1.0;
    return MuzzlePos-X*(0.14*Units)+Y*(SideSign*0.025*Units)+Z*(0.015*Units);
}
// Queue removal of every mechanical override before the next evaluation.
// Leaving an absolute magazine direction active would lock it to world space
// after physical mode exits, even as the gun follows subsequent wrist turns.
simulated function ClearMechanicalPose()
{
    if (MagazineGrip!=None) MagazineGrip.bHidden=True;
    if (bMagazineProfile)
    {
        SetBoneScale(2,1.0,MagazineBone);
        SetBoneDirection(MagazineBone,rot(0,0,0),,0.0,1);
        SetBoneLocation(MagazineBone,vect(0,0,0),1.0);
    }
    if (bActionProfile) SetBoneLocation(ActionBone,vect(0,0,0),1.0);
    if (bVirtualActionProfile) PoseVirtualAction(0.0);
}
// SetBoneLocation consumes an offset in the installed parent frame. World
// overrides for a held part's rotation do not rotate this translation frame.
simulated function vector MechanicalOffset(vector ModelOffset,optional bool Action)
{
    local coords Frame;
    local vector Result;
    if ((Action && !bActionProfile) || (!Action && !bMagazineProfile)) return vect(0,0,0);
    if ((Action && !bActionTranslationFrame) || (!Action && !bMagazineTranslationFrame))
        return ModelOffset/BoneTranslationScale;
    if (Action) Frame=ActionTranslationFrame; else Frame=MagazineTranslationFrame;
    Result.X=ModelOffset dot Frame.XAxis;
    Result.Y=ModelOffset dot Frame.YAxis;
    Result.Z=ModelOffset dot Frame.ZAxis;
    return Result/BoneTranslationScale;
}
simulated function PoseMagazine(bool Inserted, bool Held, vector HandPosition, float SlideTravel, optional rotator HandRotation, optional bool Detached, optional vector DetachedPosition, optional rotator DetachedRotation)
{
    local vector Offset;
    local rotator Desired;
    if (!bMagazineProfile)
    {
        if (MagazineGrip!=None) MagazineGrip.bHidden=True;
        return;
    }
    Detached=Detached && !Inserted && !Held;
    SetBoneScale(2,float(Inserted || Held || Detached),MagazineBone);
    if (MagazineGrip!=None)
    {
        MagazineGrip.bHidden=!Held;
        if (Held) MagazineGrip.PoseAt(HandPosition,HandRotation,DrawScale*ModelUnitsPerMetre);
    }
    if (Held) HandPosition=HeldMagazinePosition(HandPosition,HandRotation);
    if (Held) Offset=((HandPosition-Location)<<Rotation)/DrawScale-MagazineLocal;
    if (Detached) { Offset=((DetachedPosition-Location)<<Rotation)/DrawScale-MagazineLocal; HandRotation=DetachedRotation; }
    // Held is presentation ownership: a guided partial pull may still retain
    // its inserted ledger identity. An ungripped seated magazine inherits the
    // installed skeleton frame; guided/held/dropped parts use a world frame.
    if (Held || Detached)
    {
        Desired=OrthoRotation(MagazineX>>HandRotation,MagazineY>>HandRotation,MagazineZ>>HandRotation);
        SetBoneDirection(MagazineBone,Desired,vect(0,0,0),1.0,1);
    }
    else SetBoneDirection(MagazineBone,rot(0,0,0),,0.0,1);
    SetBoneLocation(MagazineBone,MechanicalOffset(Offset),1.0);
    if (bActionProfile || bVirtualActionProfile)
    {
        if (SlideTravel<=0.001 && FireBlowback>0.001 && bTranslationCalibrated)
            SlideTravel=FClamp(FireBlowback*1.35,0.0,1.0);
        if (bActionProfile)
            SetBoneLocation(ActionBone,MechanicalOffset(ActionPullAxis*ModelUnitsPerMetre*ActionTravelMetres*SlideTravel,True),1.0);
        if (bVirtualActionProfile)
            PoseVirtualAction(SlideTravel);
    }
    BoneRefresh();
}
defaultproperties
{
    ModelUnitsPerMetre=300.0
    BoneTranslationScale=1.0
    DrawType=DT_Mesh
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    bHidden=True
}
