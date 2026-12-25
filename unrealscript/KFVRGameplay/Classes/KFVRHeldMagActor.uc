// Renders a weapon's REAL 3D magazine (e.g. AK-47 curved banana mag, M14/FAL/MP5/AA12 mag)
// independently of the rifle by cloning the weapon's SkeletalMesh, hiding both stock arms,
// collapsing RootBone to 0.001, and restoring the magazine bone back to 1000.0 (= exact 1:1 scale!).
// Used for holding a 2nd fresh magazine while the old mag is still seated (AK tactical mag-flick!)
// AND for rendering the real knocked-out magazine tumbling away!
class KFVRHeldMagActor extends Actor;

var name IsolatedMagBone;
var float MagModelUnitsPerMetre;
var vector MagLocalOffset;
var bool bMagIsolated;

simulated function bool InitializeFromVisual(KFVRWeaponVisual SourceVis)
{
    if (SourceVis == None || SourceVis.Mesh == None || !SourceVis.bGenMagFound || SourceVis.GenMagBone == '')
        return False;
    return InitializeFromMesh(SourceVis.Mesh, SourceVis.GenMagBone, SourceVis.ModelUnitsPerMetre, SourceVis.GenMagLocal, SourceVis.Skins, SourceVis.AmbientGlow);
}

simulated function bool InitializeFromMesh(Mesh SourceMesh, name MagBone, float ModelUPM, vector MagLocal, array<Material> SourceSkins, byte Glow)
{
    local coords MagC;
    local float AxisLen;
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
    // Hide arms cleanly, collapse the weapon chassis on RootBone to 0.001, and scale the
    // magazine bone back up by 1000.0 so ONLY the real 3D magazine renders at exact 1:1 scale!
    SetBoneScale(0, 0.0, 'Hands_LArmCollarbone');
    SetBoneScale(1, 0.0, 'Hands_RArmCollarbone');
    SetBoneScale(2, 0.001, 'RootBone');
    SetBoneScale(3, 1000.0, MagBone);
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
    // Compensate for the tiny 0.001*MagLocal residual so the magazine centers identically to PoseGenericReload!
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
