// Backward-compatible local mutator wrapper extending KFVRCrossplayMutator.
// NOTE: bAddToServerPackages=False here intentionally! All multiplayer launches use
// KFVRNetCrossplay.KFVRCrossplayMutator (~80 KB auto-download for vanilla flat clients)
// so flatscreen friends NEVER download the multi-megabyte VR-only KFVRGameplay.u package!
class KFVRDevMutator extends KFVRCrossplayMutator;

defaultproperties
{
    FriendlyName="Killing Floor VR (Legacy Alias)"
    Description="Local alias for KFVRCrossplayMutator; use KFVRNetCrossplay.KFVRCrossplayMutator for fast crossplay."
    GroupName="KFVR"
    bAddToServerPackages=False
}
