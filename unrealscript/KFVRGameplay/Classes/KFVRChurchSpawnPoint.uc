// Dynamic non-static PlayerStart placed directly inside the West London Church nave
// so players spawn in the Church Hub on frame 0 without touching street PlayerStarts
// or firing the street ChopperTakeOffTC trigger.
class KFVRChurchSpawnPoint extends PlayerStart;

defaultproperties
{
    bStatic=False
    bNoDelete=False
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockKarma=False
    bCollideWhenPlacing=False
    bHidden=True
    Event=None
}
