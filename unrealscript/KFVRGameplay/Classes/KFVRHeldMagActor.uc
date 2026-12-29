// Renders a weapon's REAL 3D magazine (e.g. AK-47 curved banana mag, Thompson drum/stick,
// M4 STANAG, M14/FAL/SCAR/MP5/AA12/pistol mag) independently of the firearm by cloning
// the weapon's SkeletalMesh, hiding both stock arms, collapsing the root bone to 0.001,
// and restoring the magazine bone back to 1000.0 (= exact 1:1 scale!).
// Handles both standard RootBone meshes and M4/MP5 'Mag in Tact Vest Position' roots.
class KFVRHeldMagActor extends Actor;

var name IsolatedMagBone;
var float MagModelUnitsPerMetre;
var vector MagLocalOffset, MagCollapsedOrigin;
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

    // Determine exact skeleton root bone across the entire KF1 weapon arsenal:
    // Every retail Tripwire weapon uses 'RootBone' EXCEPT M4_Trip and MP5_Trip, which use
    // 'Mag in Tact Vest Position' -> 'M4'/'MP5' -> Magazine! Since GetBoneCoords('M4'/'MP5').Origin
    // is non-zero ONLY on those two skeletons (and (0,0,0) on all others), this identifies the
    // exact root bone synchronously on frame 0 without relying on same-frame SetBoneScale readback!
    if (VSize(GetBoneCoords('M4').Origin) > 0.1 || VSize(GetBoneCoords('MP5').Origin) > 0.1)
        CollapseRoot = 'Mag in Tact Vest Position';
    else
        CollapseRoot = 'RootBone';

    RootC = GetBoneCoords(CollapseRoot);
    MagC = GetBoneCoords(MagBone);
    AxisLen = VSize(MagC.XAxis);
    if (AxisLen < 0.85 || AxisLen > 1.15)
    {
        bMagIsolated = False;
        bHidden = True;
        return False;
    }

    // Hide arms & any parked spare magazines, collapse entire firearm on CollapseRoot to 0.001,
    // and restore ONLY MagBone back to 1:1 (0.001 * 1000.0 == 1.0)!
    SetBoneScale(0, 0.0, 'Hands_LArmCollarbone');
    SetBoneScale(1, 0.0, 'Hands_RArmCollarbone');
    SetBoneScale(2, 0.001, CollapseRoot);
    SetBoneScale(3, 1000.0, MagBone);
    if (MagBone != 'Magazine_2') SetBoneScale(4, 0.0, 'Magazine_2');
    if (MagBone != 'Full_Magazine') SetBoneScale(5, 0.0, 'Full_Magazine');
    if (MagBone != 'Bullets_2') SetBoneScale(6, 0.0, 'Bullets_2');
    if (MagBone != 'M203_Round') SetBoneScale(7, 0.0, 'M203_Round');
    BoneRefresh();

    // Compute exact post-collapse bone origin analytically on frame 0 (UE2 defers SetBoneScale
    // readback until the next render tick!). Scaling CollapseRoot by 0.001 pulls every child
    // bone 99.9% toward RootC.Origin:
    //   - RootBone weapons (RootC.Origin == 0,0,0): collapses to MagC.Origin * 0.001
    //   - M4_Trip / MP5_Trip ('Mag in Tact Vest Position'): collapses to RootC.Origin!
    MagCollapsedOrigin = RootC.Origin + (MagC.Origin - RootC.Origin) * 0.001;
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
    SetLocation(MagWorldPos - ((MagCollapsedOrigin * Scale) >> MagWorldRot));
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
