// Single structural wall of the 3D rail-mounted VR holographic optic hood.
class KFVRHoloFrame extends Actor;

defaultproperties
{
    DrawType=DT_StaticMesh
    StaticMesh=StaticMesh'KFVRStatusPanel'
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bUnlit=False
    bHidden=True
    bCollideActors=False
    bCollideWorld=False
    bCollideWhenPlacing=False
    bBlockActors=False
    bBlockPlayers=False
    bAcceptsProjectors=False
}
