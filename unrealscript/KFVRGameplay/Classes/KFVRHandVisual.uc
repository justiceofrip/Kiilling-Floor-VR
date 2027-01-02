// Sleeve-free hand presentation with optional sculpted tactical half-forearms.
class KFVRHandVisual extends KFVRWeaponVisual;
var bool bActionAttached, bBarrelCradlePose, bMKb42LowCradle;
var vector ActionPalmTarget, PalmSlideOffset;
var rotator ActionPalmRotation;
#exec STATICMESH IMPORT NAME=KFVRForearmSleeve FILE=Models\KFVRForearmSleeve.lwo
#exec TEXTURE IMPORT NAME=KFVRForearmTex FILE=Textures\KFVRForearmTex.tga GROUP=Textures MIPS=ON MASKED=0 DXT=1
#exec MESH MODELIMPORT MESH=KFVRGloveRight MODELFILE=Models\KFVRGloveRight.psk
#exec MESH ORIGIN MESH=KFVRGloveRight X=0 Y=0 Z=0 YAW=0 PITCH=0 ROLL=0
#exec MESH SCALE MESH=KFVRGloveRight X=1 Y=1 Z=1
#exec ANIM IMPORT ANIM=KFVRGloveRightAnim ANIMFILE=Models\KFVRGloveRight.psa IMPORTSEQS=1
#exec ANIM DIGEST ANIM=KFVRGloveRightAnim VERBOSE USERAWINFO
#exec MESH DEFAULTANIM MESH=KFVRGloveRight ANIM=KFVRGloveRightAnim
#exec MESH MODELIMPORT MESH=KFVRGloveLeft MODELFILE=Models\KFVRGloveLeft.psk
#exec MESH ORIGIN MESH=KFVRGloveLeft X=0 Y=0 Z=0 YAW=0 PITCH=0 ROLL=0
#exec MESH SCALE MESH=KFVRGloveLeft X=1 Y=1 Z=1
#exec ANIM IMPORT ANIM=KFVRGloveLeftAnim ANIMFILE=Models\KFVRGloveLeft.psa IMPORTSEQS=1
#exec ANIM DIGEST ANIM=KFVRGloveLeftAnim VERBOSE USERAWINFO
#exec MESH DEFAULTANIM MESH=KFVRGloveLeft ANIM=KFVRGloveLeftAnim
var bool bStandaloneGlove,bNativeHandMesh,bUsingNativeArmMesh,bRev0245Hand;
var SkeletalMesh NativeHandOnlyMesh,NativeHandArmMesh;
var Material SavedNativeHandSkin;
var class<SpeciesType> LastHandSpecies;
var float LiveHandUnits;
var float NativeFingerRollCos[15],NativeFingerRollSin[15],NativePalmSpan;
var coords NativeBind[15],FingerWorld[15];
var KFVRWeaponVisual GripVisual;
var bool bGripPose,bPalmSnap,bGripSourceLeft;
var float ThumbPoseBlend,LastPoseTime,ControllerPalmError;
var vector TrackedPalmPosition,GripPalmTarget;
var ConstantColor GloveMaterial,PadMaterial;
var KFVRHoloFrame ForearmProp;
var FinalBlend ForearmMat;
var vector PalmForward,PalmRight,PalmUp,IndexDirection;
var float PalmAxisError,IndexAxisError;
var vector ExpectedIndexDirection;
var vector IndexBaseWorld,ThumbBaseWorld,LittleBaseWorld;
var bool bLeftHand;
var name PalmBone;
var name FingerBones[15];
var vector PalmWorld, IndexTipWorld;
var float ThumbCurl, IndexCurl, GripCurl, PalmError;
var int PoseFrames,GripRole;
var float InputThumbCurl,InputIndexCurl,InputGripCurl;
var name UpperArmBone,ElbowBone,WristHelperBone,SleeveBone;
var vector WristFrameX,WristFrameY,WristFrameZ,SleeveFrameX,SleeveFrameY,SleeveFrameZ;
var vector UpperArmLocal,ElbowLocal,PalmAxisX,PalmAxisY,PalmAxisZ;
var vector UpperFrameX,UpperFrameY,UpperFrameZ,LowerFrameX,LowerFrameY,LowerFrameZ;
var vector ArmTranslationX,ArmTranslationY,ArmTranslationZ;
var vector ArmAnchor,ArmShoulder,ArmElbow,ArmWrist,MeasuredShoulder,MeasuredElbow;
var float UpperArmLength,LowerArmLength,ArmTranslationScale,ArmShoulderError,ArmElbowError,ArmWristError;
var float UpperAxisDot,LowerAxisDot,ArmAnchorShift,ArmBasisDeterminant;
var int ArmFallbacks;
var float UpperPlaneY,UpperPlaneZ,LowerPlaneY,LowerPlaneZ;
var int ArmCalibrationStage,ArmFrames;
var bool bArmValid,bArmSolved;
simulated function bool InitializeHand(Weapon Source, bool LeftHand)
{
    local coords C,U,E;
    local vector Plane;
    bLeftHand=LeftHand;
    if (KFVRWeaponRig(Owner)==None || !KFVRWeaponRig(Owner).bArmTest)
        return InitializeGlove(Source);
    if (!Initialize(Source)) return false;
    SetBoneScale(0,1.0,'Hands_LArmCollarbone');
    SetBoneScale(1,1.0,'Hands_RArmCollarbone');
    SetBoneScale(2,0.0,'9mm_Gun');
    if (KFVRTrackedDualies(Source)!=None) SetBoneScale(3,0.0,'9mm_Gun01');
    if (LeftHand) { PalmBone='Hands_LArmPalm'; SetBoneScale(1,0.0,'Hands_RArmCollarbone'); }
    else { PalmBone='Hands_RArmPalm'; SetBoneScale(0,0.0,'Hands_LArmCollarbone'); }
    // Reset placement before capturing the other palm's authored offset.
    SetLocation(vect(0,0,0)); SetRotation(rot(0,0,0)); SetDrawScale(1.0); BoneRefresh();
    C=GetBoneCoords(PalmBone); PalmLocal=C.Origin;
    if (LeftHand)
    {
        FingerBones[0]='Hands_LArmThumb1';
        FingerBones[1]='Hands_LArmThumb2';
        FingerBones[2]='Hands_LArmThumb3';
        FingerBones[3]='Hands_LArmFinger11';
        FingerBones[4]='Hands_LArmFinger12';
        FingerBones[5]='Hands_LArmFinger13';
        FingerBones[6]='Hands_LArmFinger21';
        FingerBones[7]='Hands_LArmFinger22';
        FingerBones[8]='Hands_LArmFinger23';
        FingerBones[9]='Hands_LArmFinger31';
        FingerBones[10]='Hands_LArmFinger32';
        FingerBones[11]='Hands_LArmFinger33';
        FingerBones[12]='Hands_LArmFinger41';
        FingerBones[13]='Hands_LArmFinger42';
        FingerBones[14]='Hands_LArmFinger43';
    }
    else
    {
        FingerBones[0]='Hands_RArmThumb1';
        FingerBones[1]='Hands_RArmThumb2';
        FingerBones[2]='Hands_RArmThumb3';
        FingerBones[3]='Hands_RArmFinger11';
        FingerBones[4]='Hands_RArmFinger12';
        FingerBones[5]='Hands_RArmFinger13';
        FingerBones[6]='Hands_RArmFinger21';
        FingerBones[7]='Hands_RArmFinger22';
        FingerBones[8]='Hands_RArmFinger23';
        FingerBones[9]='Hands_RArmFinger31';
        FingerBones[10]='Hands_RArmFinger32';
        FingerBones[11]='Hands_RArmFinger33';
        FingerBones[12]='Hands_RArmFinger41';
        FingerBones[13]='Hands_RArmFinger42';
        FingerBones[14]='Hands_RArmFinger43';
    }
    UpperArmBone='Hands_RArm1'; ElbowBone='Hands_RArm2';
    if (LeftHand) { UpperArmBone='Hands_LArm1'; ElbowBone='Hands_LArm2'; }
    U=GetBoneCoords(UpperArmBone); E=GetBoneCoords(ElbowBone); C=GetBoneCoords(PalmBone);
    UpperArmLocal=U.Origin; ElbowLocal=E.Origin;
    UpperFrameX=U.XAxis; UpperFrameY=U.YAxis; UpperFrameZ=U.ZAxis;
    LowerFrameX=E.XAxis; LowerFrameY=E.YAxis; LowerFrameZ=E.ZAxis;
    Plane=Normal((E.Origin-U.Origin) cross (C.Origin-E.Origin));
    UpperPlaneY=Plane dot U.YAxis; UpperPlaneZ=Plane dot U.ZAxis;
    LowerPlaneY=Plane dot E.YAxis; LowerPlaneZ=Plane dot E.ZAxis;
    PalmAxisX=C.XAxis; PalmAxisY=C.YAxis; PalmAxisZ=C.ZAxis;
    UpperArmLength=VSize(E.Origin-U.Origin); LowerArmLength=VSize(C.Origin-E.Origin);
    UpperAxisDot=Normal(E.Origin-U.Origin) dot U.XAxis; LowerAxisDot=Normal(C.Origin-E.Origin) dot E.XAxis;
    bArmValid=UpperArmLength>10 && UpperArmLength<200 && LowerArmLength>10 && LowerArmLength<200 && UpperAxisDot>0.99 && LowerAxisDot>0.99;
    WristHelperBone='Hands_R_wrist'; SleeveBone='Hands_R_Sleeve';
    if (LeftHand) { WristHelperBone='Hands_Lwrist'; SleeveBone='Hands_LSleeve'; }
    C=GetBoneCoords(WristHelperBone); WristFrameX=C.XAxis; WristFrameY=C.YAxis; WristFrameZ=C.ZAxis;
    C=GetBoneCoords(SleeveBone); SleeveFrameX=C.XAxis; SleeveFrameY=C.YAxis; SleeveFrameZ=C.ZAxis;
    C=GetBoneCoords(FingerBones[3]);
    Log("KFVR_HAND_CAL side=" $ LeftHand $ " palm=" $ PalmLocal $ " index=" $ C.Origin $ " X=" $ C.XAxis $ " Y=" $ C.YAxis $ " Z=" $ C.ZAxis);
    return VSize(PalmLocal)>1.0;
}
// Compute anatomical roll of a native finger bone relative to its unrolled
// bend-plane frame (C.XAxis, RefY, RefZ). Works for both extended fingers and
// deeply curled (>90 deg) bind-pose fingers (e.g. Right Hand Middle/Ring/Little
// curled around the 9mm grip, where C.YAxis.Y flips sign in palm space).
static function bool ComputeNativeFingerRoll(coords C, out float OutCos, out float OutSin)
{
    local vector RefY, RefZ;
    local float Len;
    RefZ = vect(0, 0, 1) - C.XAxis * C.XAxis.Z;
    if (VSize(RefZ) < 0.05)
    {
        RefY = vect(0, 1, 0) - C.XAxis * C.XAxis.Y;
        if (VSize(RefY) < 0.05) return False;
        RefY = Normal(RefY);
        RefZ = Normal(C.XAxis cross RefY);
    }
    else
    {
        RefZ = Normal(RefZ);
        RefY = Normal(RefZ cross C.XAxis);
    }
    OutCos = C.YAxis dot RefY;
    OutSin = C.YAxis dot RefZ;
    Len = Sqrt(OutCos * OutCos + OutSin * OutSin);
    if (Len < 0.1) return False;
    OutCos /= Len;
    OutSin /= Len;
    return True;
}
// Mesh origin and controller grip origin are identical; no borrowed FP offset.
simulated function bool InitializeGlove(Weapon Source)
{
    local coords C;
    local SkeletalMesh NativeMesh, ArmMesh;
    local int NativeFinger;
    local string NativeName, ArmName;
    local KFVRWeaponRig R;
    SourceWeapon=Source; bStandaloneGlove=True; ModelUnitsPerMetre=100.0;
    R = KFVRWeaponRig(Owner);
    // Automatically use the authentic in-game Killing Floor gloved hands (and real KF1
    // first-person forearms when KFVRLocalHands.u includes NativeHandArmLeft/Right!)
    // falling back cleanly to the standalone tactical glove only if KFVRLocalHands.u is absent.
    NativeName="KFVRLocalHands.NativeHandRight";
    ArmName="KFVRLocalHands.NativeHandArmRight";
    if (bLeftHand) { NativeName="KFVRLocalHands.NativeHandLeft"; ArmName="KFVRLocalHands.NativeHandArmLeft"; }
    NativeMesh=SkeletalMesh(DynamicLoadObject(NativeName,class'SkeletalMesh',True));
    ArmMesh=SkeletalMesh(DynamicLoadObject(ArmName,class'SkeletalMesh',True));
    NativeHandOnlyMesh = NativeMesh;
    NativeHandArmMesh = ArmMesh;
    bUsingNativeArmMesh = False;
    if (NativeMesh!=None)
    {
        if (ArmMesh!=None && (R == None || (!R.bCfgFullBodyIK && R.bCfgShowForearms)))
        {
            LinkMesh(ArmMesh);
            bUsingNativeArmMesh = True;
        }
        else
        {
            LinkMesh(NativeMesh);
        }
        bNativeHandMesh=True; ModelUnitsPerMetre=60.0;
    }
    else if (KFVRWeaponRig(Owner)!=None && KFVRWeaponRig(Owner).bNativeHandTest)
    {
        Log("KFVR_NATIVE_HAND_ERROR missing local hand package"); return False;
    }
    else if (bLeftHand) LinkMesh(SkeletalMesh'KFVRGloveLeft');
    else LinkMesh(SkeletalMesh'KFVRGloveRight');
    SetLocation(vect(0,0,0)); SetRotation(rot(0,0,0)); SetDrawScale(1.0);
    SetDrawScale3D(vect(1,1,1));
    if (!HasAnim('Idle')) { Log("KFVR_GLOVE_ERROR missing Idle"); return False; }
    PlayAnim('Idle',0.0,0.0); SetAnimFrame(0.0); StopAnimating(); BoneRefresh();
    PalmBone='Palm'; C=GetBoneCoords(PalmBone); PalmLocal=C.Origin;
    FingerBones[0]='Thumb1'; FingerBones[1]='Thumb2'; FingerBones[2]='Thumb3';
    FingerBones[3]='Index1'; FingerBones[4]='Index2'; FingerBones[5]='Index3';
    FingerBones[6]='Middle1'; FingerBones[7]='Middle2'; FingerBones[8]='Middle3';
    FingerBones[9]='Ring1'; FingerBones[10]='Ring2'; FingerBones[11]='Ring3';
    FingerBones[12]='Little1'; FingerBones[13]='Little2'; FingerBones[14]='Little3';
    if (bNativeHandMesh)
    {
        // Native finger bones carry anatomical roll, including near-180-degree
        // right-hand frames even on fingers curled >90 deg in the bind pose.
        for (NativeFinger=0;NativeFinger<15;NativeFinger++)
        {
            C=GetBoneCoords(FingerBones[NativeFinger]); NativeBind[NativeFinger]=C;
            if (!ComputeNativeFingerRoll(C, NativeFingerRollCos[NativeFinger], NativeFingerRollSin[NativeFinger]))
                return False;
        }
        NativePalmSpan=VSize(NativeBind[6].Origin);
        bRev0245Hand = (DynamicLoadObject("KFVRLocalHands.KFVRHandsRev0245", class'Class', True) != None);
        SavedNativeHandSkin = None;
        if (KFWeapon(Source) != None && !Source.IsA('Dummy_JoggingWeapon'))
        {
            KFWeapon(Source).HandleSleeveSwapping();
            if (KFWeapon(Source).SleeveNum >= 0 && KFWeapon(Source).SleeveNum < Source.Skins.Length)
                SavedNativeHandSkin = Source.Skins[KFWeapon(Source).SleeveNum];
        }
        Skins.Length=2; Skins[0]=SavedNativeHandSkin;
        PadMaterial=new(None) class'ConstantColor';
        PadMaterial.Color.R=28; PadMaterial.Color.G=25; PadMaterial.Color.B=23; PadMaterial.Color.A=255; Skins[1]=PadMaterial;
        LastHandSpecies = None;
        SyncCharacterHandSkin();
        // Unarmed Objective/Story map fallback: never fail hand initialization when spawned without
        // a weapon or while carrying Dummy_JoggingWeapon — pull the stock KF1 military hand skin!
        if (Skins[0] == None)
        {
            SavedNativeHandSkin = Material(DynamicLoadObject("KF_Weapons_Trip_T.hands.hands_1stP_military_diff", class'Material', True));
            if (SavedNativeHandSkin == None)
                SavedNativeHandSkin = Material(DynamicLoadObject("KF_Weapons_Trip_T.hands.hands_1stP_military_shdr", class'Material', True));
            if (SavedNativeHandSkin == None)
            {
                GloveMaterial = new(None) class'ConstantColor';
                GloveMaterial.Color.R=48; GloveMaterial.Color.G=46; GloveMaterial.Color.B=44; GloveMaterial.Color.A=255;
                SavedNativeHandSkin = GloveMaterial;
            }
            Skins[0] = SavedNativeHandSkin;
        }
        if (Skins[0]==None) { Log("KFVR_NATIVE_HAND_ERROR missing stock hand material"); return False; }
    }
    else
    {
        GloveMaterial=new(None) class'ConstantColor';
        GloveMaterial.Color.R=36; GloveMaterial.Color.G=39; GloveMaterial.Color.B=43; GloveMaterial.Color.A=255;
        PadMaterial=new(None) class'ConstantColor';
        PadMaterial.Color.R=18; PadMaterial.Color.G=20; PadMaterial.Color.B=22; PadMaterial.Color.A=255;
        Skins[0]=GloveMaterial; Skins[1]=PadMaterial;
    }
    C=GetBoneCoords(PalmBone);
    bUnlit=False;
    if (bNativeHandMesh) AmbientGlow=34;
    else AmbientGlow=14;
    bCalibrated=VSize(PalmLocal)<0.01;
    Log("KFVR_GLOVE_CAL left=" $ bLeftHand $ " palm=" $ PalmLocal $ " X=" $ C.XAxis $ " Y=" $ C.YAxis $ " Z=" $ C.ZAxis);
    return bCalibrated;
}
// Dynamically swap the authentic first-person hand & forearm material whenever the player's
// selected Killing Floor character skin changes (covers all 56 playable skins & DLC characters!).
// Pure O(1) pointer check on XP.Species so zero per-frame overhead during gameplay.
simulated function SyncCharacterHandSkin()
{
    local KFVRWeaponRig R;
    local xPawn XP;
    local class<KFSpeciesType> KFS;
    local Material NewSkin;
    if (!bNativeHandMesh) return;
    R = KFVRWeaponRig(Owner);
    if (R == None || R.PC == None) return;
    XP = xPawn(R.PC.Pawn);
    if (XP == None || XP.Species == None || XP.Species == LastHandSpecies) return;
    LastHandSpecies = XP.Species;
    KFS = class<KFSpeciesType>(XP.Species);
    if (KFS != None) NewSkin = KFS.static.GetSleeveTexture();
    if (NewSkin != None && NewSkin != SavedNativeHandSkin)
    {
        SavedNativeHandSkin = NewSkin;
        Skins.Length = 2;
        Skins[0] = SavedNativeHandSkin;
        Skins[1] = PadMaterial;
    }
}

simulated function SyncNativeArmVariant()
{
    local KFVRWeaponRig R;
    local bool bWantArm;
    if (!bNativeHandMesh || NativeHandOnlyMesh == None || NativeHandArmMesh == None) return;
    R = KFVRWeaponRig(Owner);
    bWantArm = (R == None || (!R.bCfgFullBodyIK && R.bCfgShowForearms));
    if (bWantArm == bUsingNativeArmMesh) return;
    bUsingNativeArmMesh = bWantArm;
    if (bWantArm) LinkMesh(NativeHandArmMesh);
    else LinkMesh(NativeHandOnlyMesh);
    if (HasAnim('Idle')) { PlayAnim('Idle', 0.0, 0.0); SetAnimFrame(0.0); StopAnimating(); }
    Skins.Length = 2;
    Skins[0] = SavedNativeHandSkin;
    Skins[1] = PadMaterial;
}

// Natural relaxed resting finger curl cascade for empty hands (eliminates stiff flat "karate chop"):
// progressively curls Index -> Middle -> Ring -> Little while keeping pointer & grip responsive!
static function float RelaxedEmptyFingerCurl(int Finger, float RawCurl)
{
    local float Base;
    RawCurl = FClamp(RawCurl, 0.0, 1.0);
    if (Finger == 0) Base = 0.18;
    else if (Finger == 1) Base = 0.13;
    else if (Finger == 2) Base = 0.18;
    else if (Finger == 3) Base = 0.23;
    else Base = 0.28;
    return Base + (1.0 - Base) * RawCurl;
}

simulated function PoseGlove(vector Position,rotator HandRotation,float Units)
{
    local int Finger,Joint,GripBase,Index;
    local float Curl,Angle,Sign,Blend,HandScale,WeaponSpan;
    local rotator OpenRotation,ClosedRotation,FinalRotation;
    local vector X,Y,Z,DesiredX,DesiredY,DesiredZ,UnrolledY;
    local coords C,Closed;
    SyncNativeArmVariant();
    SyncCharacterHandSkin();
    TrackedPalmPosition=Position;
    if (bActionAttached) { Position=ActionPalmTarget; HandRotation=ActionPalmRotation; }
    else if (bPalmSnap)
    {
        if (!bGripSourceLeft) GripBase=16;
        C=GripVisual.GripBone(GripBase);
        Position=GripVisual.Location+((C.Origin*GripVisual.DrawScale)>>GripVisual.Rotation);
        X=C.XAxis>>GripVisual.Rotation; Y=C.YAxis>>GripVisual.Rotation; Z=C.ZAxis>>GripVisual.Rotation;
        // The converter rebases the right palm with a 180-degree X turn.
        if (!bLeftHand) { Y=-Y; Z=-Z; }
        HandRotation=OrthoRotation(X,Y,Z);
        // NativeHand origin is at the wrist cut (X=0); fallback KFVRGlove origin is at
        // mid-palm (wrist at X=-5.6 cm), so shift forward ~5.2 cm along palm +X so the
        // fallback glove palm and fingers wrap squarely around the weapon handle & trigger.
        if (!bNativeHandMesh)
            Position += X * (0.052 * Units);
        // Translate the snapped foregrip hand 1:1 along with a moving pump-action shotgun forend!
        Position += PalmSlideOffset;
    }
    GripPalmTarget=Position;
    HandScale=Units/ModelUnitsPerMetre;
    if (bNativeHandMesh)
    {
        if (bRev0245Hand)
        {
            // Rev-0245 local hands bake 1.18x hand/finger scale directly into the mesh while keeping
            // the forearm sleeve at 1.00x unscaled proportions! Tightly clamp weapon-grab matching
            // so hands stay consistent between empty/pistol/rifle holds without scaling forearms.
            if (bGripPose && !bActionAttached && NativePalmSpan>0.5 && GripVisual!=None)
            {
                if (bGripSourceLeft) WeaponSpan=GripVisual.LeftPalmSpan;
                else WeaponSpan=GripVisual.RightPalmSpan;
                if (WeaponSpan>1.0)
                    HandScale=FClamp((WeaponSpan*GripVisual.DrawScale)/NativePalmSpan, HandScale*0.94, HandScale*1.06);
            }
        }
        else
        {
            // Legacy pre-0.2.45 KFVRLocalHands.u fallback before asset refresh
            if (!bUsingNativeArmMesh) HandScale *= 1.18;
            if (bGripPose && !bActionAttached && NativePalmSpan>0.5 && GripVisual!=None)
            {
                if (bGripSourceLeft) WeaponSpan=GripVisual.LeftPalmSpan;
                else WeaponSpan=GripVisual.RightPalmSpan;
                if (WeaponSpan>1.0)
                    HandScale=FClamp((WeaponSpan*GripVisual.DrawScale)/NativePalmSpan, HandScale*0.92, HandScale*1.08);
            }
        }
    }
    else
    {
        // Standalone fallback tactical glove: scale base hand up 1.18x while UpdateForearmSleeve keeps forearm 1.00x!
        HandScale *= 1.18;
    }
    // Do not call the weapon PoseAt/BoneRefresh here: that evaluates the
    // skeleton with last frame's finger overrides. Queue the entire hand pose
    // before its first skeletal evaluation on this Tick.
    SetDrawScale(HandScale); SetRotation(HandRotation);
    LiveHandUnits = HandScale * ModelUnitsPerMetre;
    SetLocation(Position-((PalmLocal*DrawScale)>>HandRotation)); bHidden=False;
    GetAxes(HandRotation,X,Y,Z); Sign=1; if (bLeftHand) Sign=-1;
    for (Finger=0;Finger<5;Finger++)
    {
        if (Finger==0) Curl=ThumbPoseBlend;
        else if (Finger==1) Curl=IndexCurl;
        else Curl=GripCurl;
        if (GripRole==0 && !bActionAttached && !bPalmSnap)
            Curl = RelaxedEmptyFingerCurl(Finger, Curl);
        for (Joint=0;Joint<3;Joint++)
        {
            if (bGripPose && (Finger==0 || (Finger==1 && GripRole==1))) Curl=0;
            if (bGripPose && Finger==1 && GripRole==1)
            {
                // Relaxed trigger-discipline rest along the guard instead of stabbing straight into the receiver.
                if (Joint==0) Angle=0.22;
                else if (Joint==1) Angle=0.48;
                else Angle=0.68;
            }
            else if (bActionAttached && bBarrelCradlePose && bMKb42LowCradle && Finger>0)
            {
                // 3D-verified MKb42-ONLY low under-handguard cradle: tucks fingers snugly beneath
                // the lower handguard so zero fingertips protrude into the iron sight line!
                if (Joint==0) Angle = 0.92 + float(Finger - 1) * 0.04;
                else if (Joint==1) Angle = 2.02 + float(Finger - 1) * 0.04;
                else Angle = 2.86 + float(Finger - 1) * 0.03;
            }
            else if (bActionAttached && bBarrelCradlePose && Finger>0)
            {
                // Exact 3D-verified cylindrical ribbed-handguard wrap (fits 5.5cm M4 / MKb42 handguard
                // snugly around underside & right ribs without fist-clenching inside the barrel).
                if (Finger==1)
                {
                    if (Joint==0) Angle=0.72;
                    else if (Joint==1) Angle=1.82;
                    else Angle=2.68;
                }
                else if (Finger==2)
                {
                    if (Joint==0) Angle=0.76;
                    else if (Joint==1) Angle=1.88;
                    else Angle=2.74;
                }
                else if (Finger==3)
                {
                    if (Joint==0) Angle=0.80;
                    else if (Joint==1) Angle=1.94;
                    else Angle=2.78;
                }
                else
                {
                    if (Joint==0) Angle=0.84;
                    else if (Joint==1) Angle=1.98;
                    else Angle=2.82;
                }
            }
            else if (!bNativeHandMesh && bPalmSnap && GripRole>0)
            {
                // Tailored ergonomic weapon wrap for fallback gloves so middle/ring/little
                // form a clean C-grip around the handle and index rests on / pulls the trigger.
                if (Finger==1 && GripRole==1)
                {
                    if (Joint==0) Angle=0.25+0.70*Curl;
                    else if (Joint==1) Angle=0.55+1.15*Curl;
                    else Angle=0.85+1.35*Curl;
                }
                else
                {
                    if (Joint==0) Angle=0.88*FMax(Curl,0.90);
                    else if (Joint==1) Angle=1.90*FMax(Curl,0.90);
                    else Angle=2.62*FMax(Curl,0.90);
                }
            }
            else
            {
                if (Joint==0) Angle=1.3*Curl;
                else if (Joint==1) Angle=2.8*Curl;
                else Angle=3.7*Curl;
            }
            // Mesh fingers extend along weapon-forward X, thumb side is Z.
            // Bend toward the palm while retaining the controller origin.
            DesiredX=X*Cos(Angle)-Y*(Sign*Sin(Angle));
            DesiredY=Y*Cos(Angle)+X*(Sign*Sin(Angle)); DesiredZ=Z;
            if (Finger==0)
            {
                if (bActionAttached && bBarrelCradlePose && bMKb42LowCradle)
                {
                    // 3D-verified MKb42-ONLY low-profile thumb tucked flat along lower-left handguard (100% clear iron sights!)
                    if (Joint==0) DesiredX=Normal(X*0.92-Y*(Sign*0.25)+Z*0.28);
                    else if (Joint==1) DesiredX=Normal(X*0.94-Y*(Sign*0.24)+Z*0.22);
                    else DesiredX=Normal(X*0.96-Y*(Sign*0.22)+Z*0.15);
                }
                else if (bActionAttached && bBarrelCradlePose)
                {
                    // Exact 3D-verified thumb forward along the upper-left edge of the ribbed handguard!
                    if (Joint==0) DesiredX=Normal(X*0.828-Y*(Sign*0.123)+Z*0.547);
                    else if (Joint==1) DesiredX=Normal(X*0.761+Y*(Sign*0.018)+Z*0.649);
                    else DesiredX=Normal(X*0.678+Y*(Sign*0.133)+Z*0.723);
                }
                else if (GripRole>0 && (bPalmSnap || bGripPose))
                {
                    // Keep thumb naturally tucked beside the tang/grip instead of hitchhiking 54 deg straight up.
                    DesiredX=Normal(X*(0.62-float(Joint)*0.08)-Y*(Sign*(0.55+float(Joint)*0.10))+Z*(0.38-float(Joint)*0.22));
                }
                else
                {
                    // Relaxed natural thumb arch on empty open hands (instead of stiff 54-deg vertical hitchhiker)
                    Angle=0.62-float(Joint)*0.18;
                    DesiredX=Normal(X*Cos(Angle)+Z*Sin(Angle)-Y*Sign*0.24);
                    if (!bNativeHandMesh) DesiredX=Normal(DesiredX*(1-Curl)+(X*0.55-Y*Sign*0.7-Z*(float(Joint)*0.15))*Curl);
                }
                DesiredY=Normal(Y-DesiredX*(Y dot DesiredX));
                DesiredZ=Normal(DesiredX cross DesiredY);
            }
            if (bNativeHandMesh)
            {
                UnrolledY=DesiredY;
                DesiredY=UnrolledY*NativeFingerRollCos[Finger*3+Joint]+DesiredZ*NativeFingerRollSin[Finger*3+Joint];
                DesiredZ=DesiredZ*NativeFingerRollCos[Finger*3+Joint]-UnrolledY*NativeFingerRollSin[Finger*3+Joint];
            }
            Index=Finger*3+Joint;
            OpenRotation=OrthoRotation(DesiredX,DesiredY,DesiredZ);
            FinalRotation=OpenRotation;
            if (bGripPose || (bNativeHandMesh && Finger==0 && !(bActionAttached && bBarrelCradlePose)))
            {
                if (bGripPose)
                {
                    Closed=GripVisual.GripBone(GripBase+1+Index);
                    ClosedRotation=OrthoRotation(Closed.XAxis>>GripVisual.Rotation,Closed.YAxis>>GripVisual.Rotation,Closed.ZAxis>>GripVisual.Rotation);
                }
                else
                {
                    Closed=NativeBind[Index];
                    ClosedRotation=OrthoRotation(Closed.XAxis>>HandRotation,Closed.YAxis>>HandRotation,Closed.ZAxis>>HandRotation);
                }
                Blend=1;
                if (Finger==0)
                {
                    if (bGripPose && GripRole>0) Blend=0.78+0.22*ThumbPoseBlend;
                    else Blend=ThumbPoseBlend;
                }
                if (Finger==1 && GripRole==1) Blend=0.62+0.38*FClamp(IndexCurl/0.55,0,1);
                FinalRotation=class'KFVRHandPoseMath'.static.BlendRotation(OpenRotation,ClosedRotation,Blend);
                GetAxes(FinalRotation,DesiredX,DesiredY,DesiredZ);
            }
            SetBoneDirection(FingerBones[Index],FinalRotation,,1.0,1);
            if (Finger==1 && Joint==2) ExpectedIndexDirection=DesiredX;
        }
    }
    BoneRefresh(); C=GetBoneCoords(PalmBone);
    PalmWorld=C.Origin; PalmError=VSize(PalmWorld-Position);
    ControllerPalmError=VSize(PalmWorld-TrackedPalmPosition);
    for (Index=0;Index<15;Index++) FingerWorld[Index]=GetBoneCoords(FingerBones[Index]);
    PalmForward=C.XAxis; PalmRight=C.YAxis; PalmUp=C.ZAxis;
    PalmAxisError=FMax(VSize(C.XAxis-X),FMax(VSize(C.YAxis-Y),VSize(C.ZAxis-Z)));
    C=GetBoneCoords(FingerBones[3]); IndexBaseWorld=C.Origin;
    C=GetBoneCoords(FingerBones[0]); ThumbBaseWorld=C.Origin;
    C=GetBoneCoords(FingerBones[12]); LittleBaseWorld=C.Origin;
    C=GetBoneCoords(FingerBones[5]); IndexTipWorld=C.Origin; IndexDirection=C.XAxis;
    IndexAxisError=VSize(C.XAxis-ExpectedIndexDirection); PoseFrames++;
    UpdateForearmSleeve(Position, HandRotation, Units, HandScale);
}

simulated function HideForearm()
{
    if (ForearmProp != None) ForearmProp.bHidden = True;
}

simulated function UpdateForearmSleeve(vector WristPos, rotator HandRot, float Units, float LiveHandScale)
{
    local KFVRWeaponRig R;
    local vector FX, FY, FZ, SleevePos;
    local float SleeveUnits, RimY, RimZ;
    R = KFVRWeaponRig(Owner);
    // When using the authentic native KF1 hand+forearm mesh (NativeHandArmLeft/Right),
    // the real continuous KF1 sleeve is already part of the hand mesh -> hide synthetic cuff!
    if (bHidden || bUsingNativeArmMesh || R == None || R.bCfgFullBodyIK || !R.bCfgShowForearms || Units < 1.0)
    {
        HideForearm();
        return;
    }
    if (ForearmMat == None)
    {
        ForearmMat = new(None) class'FinalBlend';
        ForearmMat.Material = Texture'KFVRGameplay.Textures.KFVRForearmTex';
        ForearmMat.FrameBufferBlending = FB_Overwrite;
        ForearmMat.ZTest = True;
        ForearmMat.ZWrite = True;
        ForearmMat.TwoSided = False;
    }
    if (ForearmProp == None || ForearmProp.bDeleteMe)
    {
        ForearmProp = Spawn(class'KFVRHoloFrame', self);
        if (ForearmProp != None)
        {
            ForearmProp.SetStaticMesh(StaticMesh'KFVRGameplay.KFVRForearmSleeve');
            ForearmProp.Skins[0] = ForearmMat;
            ForearmProp.bUnlit = False;
            ForearmProp.AmbientGlow = 26;
            ForearmProp.bHidden = True;
        }
    }
    if (ForearmProp == None) return;
    GetAxes(HandRot, FX, FY, FZ);
    // Keep forearms strictly at 1.00x unscaled anatomical scale even when hands are scaled up 1.18x,
    // seated cleanly flush at the glove wrist rim!
    SleeveUnits = Units;
    if (bNativeHandMesh)
    {
        if (bLeftHand) RimY = 0.0020;
        else RimY = -0.0025;
        RimZ = 0.0016;
        SleevePos = WristPos + FY * (RimY * SleeveUnits) + FZ * (RimZ * SleeveUnits);
    }
    else
    {
        SleevePos = WristPos - FX * (0.064 * SleeveUnits);
    }
    ForearmProp.SetLocation(SleevePos);
    ForearmProp.SetRotation(HandRot);
    ForearmProp.SetDrawScale(SleeveUnits / 100.0);
    ForearmProp.SetDrawScale3D(vect(1.0, 1.0, 1.0));
    ForearmProp.bHidden = False;
}

simulated function Destroyed()
{
    if (ForearmProp != None) { ForearmProp.Skins[0] = None; ForearmProp.Destroy(); ForearmProp = None; }
    if (ForearmMat != None) { ForearmMat.Material = None; ForearmMat = None; }
    NativeHandOnlyMesh = None;
    NativeHandArmMesh = None;
    SavedNativeHandSkin = None;
    LastHandSpecies = None;
    Super.Destroyed();
}
simulated function ClearArmPose()
{
    SetBoneDirection(UpperArmBone,rot(0,0,0),,0.0,1);
    SetBoneLocation(UpperArmBone,vect(0,0,0),0.0);
    SetBoneDirection(ElbowBone,rot(0,0,0),,0.0,1);
    SetBoneDirection(PalmBone,rot(0,0,0),,0.0,1);
    SetBoneDirection(WristHelperBone,rot(0,0,0),,0.0,1);
    SetBoneDirection(SleeveBone,rot(0,0,0),,0.0,1);
}
simulated function PoseArm(vector Position,rotator HandRotation,float Units)
{
    local KFVRWeaponRig R;
    local coords C;
    local vector X,Y,Z,Pole,Upper,Lower,Offset,Probe,Plane;
    local rotator UpperTurn,LowerTurn;
    local float Sign;
    R=KFVRWeaponRig(Owner);
    if (R==None || !R.bArmTest || !bArmValid) return;
    if (ArmCalibrationStage==0)
    { SetBoneLocation(UpperArmBone,vect(1,0,0),1.0); ArmCalibrationStage=1; return; }
    if (ArmCalibrationStage<4)
    {
        C=GetBoneCoords(UpperArmBone); Probe=((C.Origin-Location)<<Rotation)/DrawScale-UpperArmLocal;
        ArmTranslationScale=VSize(Probe);
        if (ArmTranslationScale<0.01 || ArmTranslationScale>100) { bArmValid=False; return; }
        if (ArmCalibrationStage==1) { ArmTranslationX=Probe; SetBoneLocation(UpperArmBone,vect(0,1,0),1.0); }
        if (ArmCalibrationStage==2) { ArmTranslationY=Probe; SetBoneLocation(UpperArmBone,vect(0,0,1),1.0); }
        if (ArmCalibrationStage==3) { ArmTranslationZ=Probe; SetBoneLocation(UpperArmBone,vect(0,0,0),1.0); }
        ArmCalibrationStage++;
        if (ArmCalibrationStage==4)
        {
            ArmBasisDeterminant=ArmTranslationX dot (ArmTranslationY cross ArmTranslationZ);
            bArmValid=Abs(ArmBasisDeterminant)>0.01;
            if (!bArmValid) ClearArmPose();
        }
        return;
    }
    GetAxes(R.Tracking.BodyRotation,X,Y,Z); Sign=1; if (bLeftHand) Sign=-1;
    ArmAnchor=R.Tracking.HeadPosition+(Y*Sign*0.18-Z*0.22-X*0.03)*Units;
    // Keep the authored collar/sleeve root beside the body. Placing the whole
    // mesh at the controller stretches vertices weighted above the shoulder.
    SetRotation(R.Tracking.BodyRotation);
    SetLocation(ArmAnchor-((UpperArmLocal*DrawScale)>>Rotation));
    Pole=Y*Sign*0.55-Z*0.75-X*0.35; ArmWrist=Position;
    bArmSolved=class'KFVRArmMath'.static.Solve(ArmAnchor/Units,Position/Units,Pole,UpperArmLength/ModelUnitsPerMetre,LowerArmLength/ModelUnitsPerMetre,ArmShoulder,ArmElbow);
    ArmShoulder*=Units; ArmElbow*=Units;
    ArmAnchorShift=VSize(ArmShoulder-ArmAnchor)/Units;
    if (!bArmSolved)
    {
        // Extreme/unreachable tracking must never detach the interactive palm.
        ClearArmPose(); PoseAt(Position,HandRotation,Units); ArmFallbacks++; return;
    }
    Upper=Normal(ArmElbow-ArmShoulder); Lower=Normal(Position-ArmElbow);
    Plane=Normal(Upper cross Lower);
    UpperTurn=class'KFVRArmMath'.static.PlaneFrame(Upper,Plane,UpperPlaneY,UpperPlaneZ);
    LowerTurn=class'KFVRArmMath'.static.PlaneFrame(Lower,Plane,LowerPlaneY,LowerPlaneZ);
    SetBoneDirection(UpperArmBone,UpperTurn,,1.0,1);
    Offset=((ArmShoulder-Location)<<Rotation)/DrawScale-UpperArmLocal;
    // SetBoneLocation uses the parent bone frame. Its measured response basis
    // includes the mesh import scale; root-weapon translation axes do not apply.
    Probe.X=(Offset dot (ArmTranslationY cross ArmTranslationZ))/ArmBasisDeterminant;
    Probe.Y=(Offset dot (ArmTranslationZ cross ArmTranslationX))/ArmBasisDeterminant;
    Probe.Z=(Offset dot (ArmTranslationX cross ArmTranslationY))/ArmBasisDeterminant;
    SetBoneLocation(UpperArmBone,Probe,1.0);
    SetBoneDirection(ElbowBone,LowerTurn,,1.0,1);
    SetBoneDirection(PalmBone,OrthoRotation(PalmAxisX>>HandRotation,PalmAxisY>>HandRotation,PalmAxisZ>>HandRotation),,1.0,1);
    // Cuff and wrist helpers are siblings of the palm, not its children.
    // Give them the same authored controller twist to avoid a corkscrewed cuff.
    SetBoneDirection(WristHelperBone,OrthoRotation(WristFrameX>>HandRotation,WristFrameY>>HandRotation,WristFrameZ>>HandRotation),,1.0,1);
    SetBoneDirection(SleeveBone,OrthoRotation(SleeveFrameX>>HandRotation,SleeveFrameY>>HandRotation,SleeveFrameZ>>HandRotation),,1.0,1);
    C=GetBoneCoords(UpperArmBone); MeasuredShoulder=C.Origin; ArmShoulderError=VSize(C.Origin-ArmShoulder);
    C=GetBoneCoords(ElbowBone); MeasuredElbow=C.Origin; ArmElbowError=VSize(C.Origin-ArmElbow);
    C=GetBoneCoords(PalmBone); ArmWristError=VSize(C.Origin-Position); ArmFrames++;
}
simulated function PoseHand(vector Position, rotator HandRotation, float Units, float Thumb, float Index, float Grip, optional int GripKind, optional KFVRWeaponVisual Grasp, optional bool SourceLeft)
{
    local rotator Bend;
    local int Finger,Joint;
    local float Curl,Angle,Spread;
    local vector Forward,Side,Up;
    local coords C,Palm;
    local float PoseDelta;
    local KFVRWeaponRig R;
    ThumbCurl=FClamp(Thumb,0.0,1.0); IndexCurl=FClamp(Index,0.0,1.0); GripCurl=FClamp(Grip,0.0,1.0);
    InputThumbCurl=ThumbCurl; InputIndexCurl=IndexCurl; InputGripCurl=GripCurl;
    GripRole=Clamp(GripKind,0,3);
    GripVisual=Grasp; bGripSourceLeft=SourceLeft;
    bPalmSnap=Grasp!=None && !Grasp.bHidden && ((SourceLeft && Grasp.bLeftPalmPose) || (!SourceLeft && Grasp.bRightPalmPose));
    bGripPose=bNativeHandMesh && bPalmSnap && ((SourceLeft && Grasp.bLeftGripPose) || (!SourceLeft && Grasp.bRightGripPose));
    PoseDelta=Level.TimeSeconds-LastPoseTime;
    if (PoseFrames==0 || PoseDelta>0.1) ThumbPoseBlend=ThumbCurl;
    else ThumbPoseBlend+=(ThumbCurl-ThumbPoseBlend)*FClamp(PoseDelta*24,0,1);
    LastPoseTime=Level.TimeSeconds;
    // A latched weapon remains held when the physical grip button is released.
    // Thumb/index capacitance still layers onto its resting grasp.
    if (GripRole>0) GripCurl=FMax(GripCurl,0.72);
    if (GripRole==2) IndexCurl=FMax(IndexCurl,0.75);
    if (GripRole==3) IndexCurl=FMax(IndexCurl,0.45);
    if (bActionAttached && bBarrelCradlePose)
    {
        // Carbine handguard C-cradle wrap: fingers curl snugly up & around the ribbed
        // handguard with thumb riding cleanly along the upper-left side!
        ThumbCurl = 0.18;
        IndexCurl = 0.72;
        GripCurl = 0.78;
    }
    else if (bActionAttached) { IndexCurl=FMax(IndexCurl,0.9); GripCurl=FMax(GripCurl,0.9); }
    if (bStandaloneGlove) { PoseGlove(Position,HandRotation,Units); return; }
    R=KFVRWeaponRig(Owner);
    if (R!=None && R.bArmTest && bArmValid && ArmCalibrationStage>=4)
    { SetDrawScale(Units/ModelUnitsPerMetre); bHidden=False; }
    else PoseAt(Position,HandRotation,Units);
    PoseArm(Position,HandRotation,Units);
    Palm=GetBoneCoords(PalmBone);
    for (Finger=0;Finger<5;Finger++)
    {
        if (Finger==0) Curl=ThumbCurl;
        else if (Finger==1) Curl=IndexCurl;
        else Curl=GripCurl;
        for (Joint=0;Joint<3;Joint++)
        {
            if (Joint==0) Angle=0.35*Curl;
            else if (Joint==1) Angle=1.2*Curl;
            else Angle=1.9*Curl;
            Spread=(2.0-Finger)*0.08;
            Forward=Normal(Palm.XAxis*Cos(Angle)+Palm.ZAxis*Sin(Angle)+Palm.YAxis*Spread);
            if (Finger==0) Forward=Normal(Palm.XAxis*(0.45+0.35*Curl)+Palm.YAxis*(0.8-0.4*Curl)+Palm.ZAxis*(0.2+0.35*Curl));
            Side=Normal(Palm.YAxis-Forward*(Palm.YAxis Dot Forward)); Up=Normal(Forward Cross Side);
            Bend=OrthoRotation(Forward,Side,Up);
            SetBoneDirection(FingerBones[Finger*3+Joint],Bend,,1.0,1);
        }
    }
    BoneRefresh();
    C=GetBoneCoords(PalmBone); PalmWorld=C.Origin; PalmError=VSize(PalmWorld-Position);
    C=GetBoneCoords(FingerBones[5]); IndexTipWorld=C.Origin; PoseFrames++;

}
