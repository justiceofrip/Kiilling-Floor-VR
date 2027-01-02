// Minimal local-only host bridge interface (implemented by KFVRGameplay.KFVRDevHostBridge).
// Dynamically loaded ONLY on VR hosts (Standalone/Listen); silently skipped on Dedicated Servers
// and vanilla flatscreen clients so KFVRNetCrossplay.u stays <100 KB with zero VR asset imports!
class KFVRNetHostBridgeBase extends Info abstract;

var KFVRCrossplayMutator HostMutator;
var KFVRNetRigBase ActiveRig;

function TickLocalHostPlayer(PlayerController PC, KFVRBodyReplica Rep, string Url)
{
}

function RunUnattendedAuditIfNeeded()
{
}

defaultproperties
{
    RemoteRole=ROLE_None
    bHidden=True
}
