// High-detail tactical military MOLLE double-mag ammo pouch mounted on the player's rig.
// The rig owns availability/placement and produces the currently held weapon's authentic
// magazine/drum/shell/round when gripped; this actor handles visual presentation only.
class KFVRAmmoSupplyVisual extends Actor;
#exec TEXTURE IMPORT NAME=KFVRAmmoPouchTex FILE=Textures\KFVRAmmoPouchTex.tga GROUP=Pouch MIPS=ON DXT=1
#exec STATICMESH IMPORT NAME=KFVRAmmoPouch FILE=Models\KFVRAmmoPouch.lwo
var string NativeAssetPath;
var Material OpaqueSkin;
var ColorModifier PullColorMod;
var FinalBlend TranslucentSkin;
var bool bPullTranslucent;
var vector LocalCenter,SupplyCenter,MeasuredCenter,ExpectedLocation;
var rotator LocalDisplayRotation,ExpectedRotation;
var float LocalRadius,DisplayDiameterMetres,DisplayRadiusMetres,PositionError;
var int PoseCalls;
var bool bInitialized;

simulated function bool Bounded(float Value,float Limit)
{
    return Value==Value && Value>= -Limit && Value<=Limit;
}
simulated function HideDisplay()
{
    bHidden=True;
}
simulated function bool Initialize(optional float DiameterMetres)
{
    local StaticMesh PouchMesh;
    local Material PouchTex;
    local plane Bounds;
    bHidden=True; bInitialized=False;
    if (DiameterMetres==0) DiameterMetres=class'KFVRAmmoSupplyProfile'.static.DiameterMetres();
    if (!(DiameterMetres>=0.08 && DiameterMetres<=0.32)) return False;

    // Prefer our custom high-detail military MOLLE double-mag ammo pouch mesh + Cordura texture.
    NativeAssetPath=class'KFVRAmmoSupplyProfile'.static.PouchMeshPath();
    PouchMesh=StaticMesh'KFVRGameplay.KFVRAmmoPouch';
    if (PouchMesh!=None)
    {
        SetStaticMesh(PouchMesh);
        PouchTex=Texture'KFVRGameplay.Pouch.KFVRAmmoPouchTex';
        if (PouchTex!=None)
        {
            OpaqueSkin=PouchTex;
            PullColorMod=new(None) class'ColorModifier';
            PullColorMod.Material=PouchTex;
            PullColorMod.Color.R=255; PullColorMod.Color.G=255; PullColorMod.Color.B=255; PullColorMod.Color.A=128;
            PullColorMod.AlphaBlend=True;
            PullColorMod.RenderTwoSided=False;
            TranslucentSkin=new(None) class'FinalBlend';
            TranslucentSkin.Material=PullColorMod;
            TranslucentSkin.FrameBufferBlending=FB_AlphaBlend;
            TranslucentSkin.ZTest=True;
            TranslucentSkin.ZWrite=False;
            TranslucentSkin.TwoSided=False;
            Skins.Length=1;
            Skins[0]=OpaqueSkin;
            bPullTranslucent=False;
        }
    }
    else
    {
        NativeAssetPath=class'KFVRAmmoSupplyProfile'.static.NativeMeshPath();
        PouchMesh=StaticMesh(DynamicLoadObject(NativeAssetPath,class'StaticMesh',True));
        if (PouchMesh==None)
        { Log("KFVR_AMMO_SUPPLY_ERROR missing asset=" $ NativeAssetPath); return False; }
        SetStaticMesh(PouchMesh);
        Skins.Length=0;
    }
    SetLocation(vect(0,0,0)); SetRotation(rot(0,0,0));
    SetDrawScale(1); SetDrawScale3D(vect(1,1,1));
    // Measure bounding sphere at identity so PoseAt aligns exact center & real-world scale.
    Bounds=GetRenderBoundingSphere();
    LocalCenter.X=Bounds.X; LocalCenter.Y=Bounds.Y; LocalCenter.Z=Bounds.Z;
    LocalRadius=Bounds.W;
    if (!Bounded(LocalCenter.X,10000) || !Bounded(LocalCenter.Y,10000)
        || !Bounded(LocalCenter.Z,10000) || !(LocalRadius>0.01 && LocalRadius<10000))
    { Log("KFVR_AMMO_SUPPLY_ERROR invalid bounds=" $ NativeAssetPath); return False; }
    DisplayDiameterMetres=DiameterMetres; DisplayRadiusMetres=DiameterMetres*0.5;
    LocalDisplayRotation=class'KFVRAmmoSupplyProfile'.static.LocalRotation();
    bInitialized=True;
    Log("KFVR_AMMO_SUPPLY_CAL asset=" $ NativeAssetPath $ " center=" $ LocalCenter $ " radius=" $ LocalRadius);
    return True;
}
// Centre is the exact interaction anchor. BodyRotation is the body frame; the
// configurable local tilt keeps this originally flat pickup readable from above.
simulated function PoseAt(vector Center,rotator BodyRotation,float Units)
{
    local vector X,Y,Z;
    local plane Bounds;
    local float Scale;
    if (!bInitialized || StaticMesh==None || !(Units>=1 && Units<=200)
        || !(DisplayDiameterMetres>=0.08 && DisplayDiameterMetres<=0.32)
        || !Bounded(Center.X,1000000) || !Bounded(Center.Y,1000000) || !Bounded(Center.Z,1000000))
    { HideDisplay(); return; }
    DisplayRadiusMetres=DisplayDiameterMetres*0.5;
    Scale=Units*DisplayRadiusMetres/LocalRadius;
    GetAxes(LocalDisplayRotation,X,Y,Z);
    ExpectedRotation=OrthoRotation(X>>BodyRotation,Y>>BodyRotation,Z>>BodyRotation);
    SupplyCenter=Center;
    ExpectedLocation=Center-((LocalCenter*Scale)>>ExpectedRotation);
    SetDrawScale(Scale); SetRotation(ExpectedRotation); SetLocation(ExpectedLocation);
    Bounds=GetRenderBoundingSphere();
    MeasuredCenter.X=Bounds.X; MeasuredCenter.Y=Bounds.Y; MeasuredCenter.Z=Bounds.Z;
    PositionError=VSize(MeasuredCenter-SupplyCenter); PoseCalls++; bHidden=False;
}
// Switch pouch to 50% translucent while actively pulling a magazine out so the
// magazine stays clearly visible without making the pouch abruptly disappear!
simulated function SetPullTranslucent(bool bTranslucent)
{
    if (bPullTranslucent == bTranslucent) return;
    bPullTranslucent = bTranslucent;
    if (bTranslucent && TranslucentSkin != None)
    {
        Skins.Length = 1;
        Skins[0] = TranslucentSkin;
    }
    else if (OpaqueSkin != None)
    {
        Skins.Length = 1;
        Skins[0] = OpaqueSkin;
    }
}
simulated function Destroyed()
{
    bHidden=True; bInitialized=False;
    Skins.Length=0;
    if (TranslucentSkin!=None) { TranslucentSkin.Material=None; TranslucentSkin=None; }
    if (PullColorMod!=None) { PullColorMod.Material=None; PullColorMod=None; }
    OpaqueSkin=None;
    SetStaticMesh(None);
    Super.Destroyed();
}
defaultproperties
{
    DrawType=DT_StaticMesh
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bHidden=True
    bUnlit=False
    bStaticLighting=False
    AmbientGlow=20
    bCollideActors=False
    bCollideWorld=False
    bCollideWhenPlacing=False
    bBlockActors=False
    bBlockPlayers=False
    bUseCollisionStaticMesh=False
}
