// Renders a weapon's REAL 3D magazine (e.g. AK-47 curved banana mag, Thompson drum/stick,
// M4 STANAG, M14/FAL/SCAR/MP5/AA12/pistol mag) independently of the firearm by cloning
// the weapon's SkeletalMesh, hiding both stock arms, collapsing the root bone to 0.001,
// and restoring the magazine bone back to 1000.0 (= exact 1:1 scale!).
// Handles both standard RootBone meshes and M4/MP5 'Mag in Tact Vest Position' roots.
class KFVRHeldMagActor extends Actor;

var name IsolatedMagBone;
var float MagModelUnitsPerMetre;
var vector MagLocalOffset;
var bool bMagIsolated;

simulated function bool InitializeFromVisual(KFVRWeaponVisual SourceVis, optional bool bPreferProfileMag)
{
    local name UseBone;
    local vector UseLocal;
    if (SourceVis == None || SourceVis.Mesh == None) return False;
    if (bPreferProfileMag && SourceVis.bMagazineProfile && SourceVis.MagazineBone != '')
    {
        UseBone = SourceVis.MagazineBone;
        UseLocal = SourceVis.MagazineLocal;
    }
    else if (SourceVis.bGenMagFound && SourceVis.GenMagBone != '')
    {
        UseBone = SourceVis.GenMagBone;
        UseLocal = SourceVis.GenMagLocal;
    }
    else if (SourceVis.bMagazineProfile && SourceVis.MagazineBone != '')
    {
        UseBone = SourceVis.MagazineBone;
        UseLocal = SourceVis.MagazineLocal;
    }
    else
    {
        return False;
    }
    return InitializeFromMesh(SourceVis.Mesh, UseBone, SourceVis.ModelUnitsPerMetre, UseLocal, SourceVis.Skins, SourceVis.AmbientGlow);
}

simulated function bool InitializeFromMesh(Mesh SourceMesh, name MagBone, float ModelUPM, vector MagLocal, array<Material> SourceSkins, byte Glow)
{
    local coords MagC, RootC;
    local float AxisLen;
    local name CollapseRoot;
    if (SourceMesh == None || MagBone == '' || ModelUPM < 1.0) return False;
    IsolatedMagBone = MagBone;
    MagModelUnitsPerMetre = ModelUPM;
    MagLocalOffset = MagLocal;
    LinkMesh(SourceMesh);
    Skins = SourceSkins;
    AmbientGlow = Glow;
    SetLocation(vect(0, 0, 0));
    SetRotation(rot(0, 0, 0));
    SetDrawScale(1.0);
    SetDrawScale3D(vect(1, 1, 1));
    if (HasAnim('Idle')) { PlayAnim('Idle', 0.0, 0.0); SetAnimFrame(0.0); StopAnimating(); }
    EnableChannelNotify(0, 0);
    BoneRefresh();

    // Detect actual skeleton root (most Tripwire weapons use 'RootBone', while M4_Trip
    // and MP5_Trip use 'Mag in Tact Vest Position' as bone 0).
    CollapseRoot = 'RootBone';
    RootC = GetBoneCoords('RootBone');
    if (VSize(RootC.XAxis) < 0.1)
    {
        RootC = GetBoneCoords('Mag in Tact Vest Position');
        if (VSize(RootC.XAxis) >= 0.1) CollapseRoot = 'Mag in Tact Vest Position';
    }

    // Hide arms & any parked spare magazines, collapse chassis on CollapseRoot to 0.001,
    // and scale MagBone back up by 1000.0 so ONLY the real 3D magazine renders at 1:1!
    SetBoneScale(0, 0.0, 'Hands_LArmCollarbone');
    SetBoneScale(1, 0.0, 'Hands_RArmCollarbone');
    SetBoneScale(2, 0.001, CollapseRoot);
    SetBoneScale(3, 1000.0, MagBone);
    if (MagBone != 'Magazine_2') SetBoneScale(4, 0.0, 'Magazine_2');
    if (MagBone != 'Full_Magazine') SetBoneScale(5, 0.0, 'Full_Magazine');
    BoneRefresh();

    MagC = GetBoneCoords(MagBone);
    AxisLen = VSize(MagC.XAxis);
    // Verify UE2's skeletal evaluator preserved true 1:1 scale (0.001 * 1000.0 == 1.0) on MagBone!
    if (AxisLen < 0.85 || AxisLen > 1.15)
    {
        bMagIsolated = False;
        bHidden = True;
        return False;
    }
    bMagIsolated = True;
    bHidden = True;
    return True;
}

simulated function PoseAtWorld(vector MagWorldPos, rotator MagWorldRot, float Units)
{
    local float Scale;
    if (!bMagIsolated || Units < 1.0) { bHidden = True; return; }
    Scale = Units / FMax(1.0, MagModelUnitsPerMetre);
    SetDrawScale(Scale);
    SetRotation(MagWorldRot);
    // Compensate for the tiny 0.001*MagLocal residual so the magazine centers accurately!
    SetLocation(MagWorldPos - ((MagLocalOffset * (0.001 * Scale)) >> MagWorldRot));
    bHidden = False;
}

defaultproperties
{
    MagModelUnitsPerMetre=300.0
    DrawType=DT_Mesh
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    bHidden=True
    bUnlit=False
}
