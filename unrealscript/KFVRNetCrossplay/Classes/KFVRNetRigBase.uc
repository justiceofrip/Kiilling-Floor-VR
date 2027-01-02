// Minimal local-only base interface for KFVRWeaponRig (implemented in KFVRGameplay.u).
// Lives in KFVRNetCrossplay.u so KFVRBodyReplica and KFVRCrossplayMutator have ZERO static
// dependency on KFVRGameplay.u -> vanilla flatscreen clients auto-download ONLY ~80 KB!
class KFVRNetRigBase extends Info abstract;

var PlayerController PC;
var KFVRBodyReplica BodyReplica;
var bool bSafeRoomAutoMenu, bChurchHubMode, bHostLobbyStart, bSandboxMode;
var bool bNativeHandTest, bPhysicalReloadDefault;

function bool IsVrTrackingLive()
{
    return False;
}

function PrepareForLevelTravel()
{
}

defaultproperties
{
    RemoteRole=ROLE_None
    bHidden=True
}
