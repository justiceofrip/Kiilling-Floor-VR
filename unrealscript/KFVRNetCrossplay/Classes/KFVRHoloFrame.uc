// Single structural quad used by 3D range targets, local full-body avatar, and VR holographic hoods.
// Lives in KFVRNetCrossplay.u (336-byte LWO mesh) so vanilla flatscreen clients never need KFVRGameplay.u.
class KFVRHoloFrame extends Actor;

#exec STATICMESH IMPORT NAME=KFVRStatusPanel FILE=Models\KFVRStatusPanel.lwo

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
