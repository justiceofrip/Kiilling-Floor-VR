// Interactive 3D static-mesh prop displayed on the physical VR Trader gun rack
// or body holster docks (actual KF1 weapon pickup meshes, ammo crate, vest, medkit).
class KFVRTraderProp extends Actor;

var float BaseScale, SpinYaw;
var bool bHighlighted, bEnabledItem;

simulated function SetupMesh(StaticMesh SM, float DesiredScale)
{
    if (SM == None)
    {
        SetStaticMesh(None);
        bHidden = True;
        return;
    }
    SetDrawType(DT_StaticMesh);
    SetStaticMesh(SM);
    BaseScale = FClamp(DesiredScale, 0.05, 2.5);
    SetDrawScale(BaseScale);
    bUnlit = False;
    AmbientGlow = 40;
    bHidden = False;
}

simulated function UpdateProp(vector WorldPos, rotator BaseRot, float Delta, bool bHover, bool bAvailable)
{
    local rotator R;
    if (StaticMesh == None) { bHidden = True; return; }
    bHidden = False;
    bHighlighted = bHover;
    bEnabledItem = bAvailable;
    SpinYaw += Delta * 14000.0;
    if (bHover) SpinYaw += Delta * 12000.0;
    if (SpinYaw >= 65536.0) SpinYaw -= 65536.0;
    R = BaseRot;
    R.Yaw = (BaseRot.Yaw + int(SpinYaw)) & 65535;
    SetLocation(WorldPos);
    SetRotation(R);
    if (bHover)
    {
        SetDrawScale(BaseScale * 1.32);
        AmbientGlow = 128;
    }
    else if (bAvailable)
    {
        SetDrawScale(BaseScale);
        AmbientGlow = 48;
    }
    else
    {
        SetDrawScale(BaseScale * 0.82);
        AmbientGlow = 12;
    }
}

defaultproperties
{
    DrawType=DT_StaticMesh
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bCollideActors=False
    bBlockActors=False
    bBlockPlayers=False
    bCollideWorld=False
    bAcceptsProjectors=False
    bHidden=True
}
