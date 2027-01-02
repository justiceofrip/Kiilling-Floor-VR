// GameRules hook active exclusively in West London Church Hub mode (KFVRMenu=1).
// Routes GameInfo.Login() and RestartPlayer() directly to Church nave spawn points
// so the initial camera and player pawn start inside the church on frame 0 with zero
// exterior street flash and zero helicopter intro trigger.
class KFVRHubGameRules extends GameRules;

var KFVRCrossplayMutator Mut;
var NavigationPoint ChurchStarts[6];
var int NextSlot;

function InitChurchStarts(KFVRCrossplayMutator InMut)
{
    local int I;
    local vector Pos;
    local rotator Rot;
    Mut = InMut;
    NextSlot = 0;
    Rot = rot(0, 0, 0);
    for (I = 0; I < 6; I++)
    {
        Pos = class'KFVRCrossplayMutator'.static.ChurchHubSpawnPosForSlot(I);
        ChurchStarts[I] = Spawn(class'KFVRChurchSpawnPoint', self, , Pos, Rot);
        if (ChurchStarts[I] != None)
        {
            ChurchStarts[I].Event = '';
            ChurchStarts[I].SetRotation(Rot);
        }
    }
}

function NavigationPoint FindPlayerStart(Controller Player, optional byte InTeam, optional string incomingName)
{
    local int Slot;
    local NavigationPoint N;
    if (Mut != None && Mut.bChurchHub)
    {
        // InTeam==1 is used by KFGameType.AddMonster(); human Login/RestartPlayer uses 0 or 255.
        if (InTeam != 1 && (Player == None || Player.bIsPlayer || PlayerController(Player) != None))
        {
            Slot = NextSlot % 6;
            NextSlot++;
            N = ChurchStarts[Slot];
            if (N != None && !N.bDeleteMe)
                return N;
        }
    }
    return Super.FindPlayerStart(Player, InTeam, incomingName);
}
