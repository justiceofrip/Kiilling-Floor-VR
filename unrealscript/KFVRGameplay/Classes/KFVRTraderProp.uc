// Interactive 3D static-mesh prop displayed on the physical VR Trader gun rack
// or body holster docks (actual KF1 weapon pickup meshes, ammo crate, vest, medkit).
class KFVRTraderProp extends Actor;

var float BaseScale, SpinYaw, LastUpdateTime;
var bool bHighlighted, bEnabledItem, bStandUpright;

simulated function SetupMesh(StaticMesh SM, float DesiredScale, optional bool bKeepFlat)
{
    if (SM == None)
    {
        SetStaticMesh(None);
        bHidden = True;
        return;
    }
    SetDrawType(DT_StaticMesh);
    SetStaticMesh(SM);
    Skins.Length = 0;
    BaseScale = FClamp(DesiredScale, 0.05, 2.5);
    bStandUpright = !bKeepFlat;
    SetDrawScale(BaseScale);
    bUnlit = False;
    AmbientGlow = 40;
    bHidden = False;
}

simulated function ApplySkins(array<Material> InSkins)
{
    Skins = InSkins;
}

simulated function UpdateProp(vector WorldPos, rotator BaseRot, float Delta, bool bHover, bool bAvailable)
{
    local rotator R;
    local float RealDt;
    if (StaticMesh == None) { bHidden = True; return; }
    bHidden = False;
    bHighlighted = bHover;
    bEnabledItem = bAvailable;
    if (LastUpdateTime > 0.0 && Level.TimeSeconds >= LastUpdateTime)
        RealDt = FClamp((Level.TimeSeconds - LastUpdateTime) / FMax(Level.TimeDilation, 0.1), 0.001, 0.05);
    else
        RealDt = FClamp(Delta, 0.001, 0.03);
    LastUpdateTime = Level.TimeSeconds;
    // Calm showroom turntable rotation (~32 deg/sec instead of a high-speed blender!)
    SpinYaw += RealDt * 5800.0;
    if (SpinYaw >= 65536.0) SpinYaw -= 65536.0;
    R = BaseRot;
    R.Yaw = (BaseRot.Yaw + int(SpinYaw)) & 65535;
    R.Pitch = 0;
    // KF1 weapon pickup meshes lie flat with barrel/sights on +Y; Roll=-16384 rotates +Y -> +Z (upright!).
    if (bStandUpright) R.Roll = -16384;
    else R.Roll = 0;
    SetLocation(WorldPos);
    SetRotation(R);
    if (bHover)
    {
        SetDrawScale(BaseScale * 1.45);
        AmbientGlow = 120;
    }
    else if (bAvailable)
    {
        SetDrawScale(BaseScale);
        AmbientGlow = 48;
    }
    else
    {
        SetDrawScale(BaseScale * 0.88);
        AmbientGlow = 18;
    }
}

defaultproperties
{
    bStandUpright=True
    DrawType=DT_StaticMesh
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bCollideActors=False
    bCollideWhenPlacing=False
    bBlockActors=False
    bBlockPlayers=False
    bCollideWorld=False
    bAcceptsProjectors=False
    bHidden=True
}
