// Floating 3D Trader waypoint beacon hovering above the player's left wrist
// whenever the Trader shop is open between waves, pointing directly at the shop.
class KFVRTraderArrow extends Actor;

var ConstantColor GlowColor;

simulated function bool Initialize()
{
    GlowColor = new(None) class'ConstantColor';
    GlowColor.Color.R = 58; GlowColor.Color.G = 235; GlowColor.Color.B = 160; GlowColor.Color.A = 255;
    Skins[0] = GlowColor;
    bHidden = True;
    return True;
}

simulated function UpdateBeacon(bool bVisible, vector Origin, vector ShopLocation, float Units)
{
    local vector Dir;
    local rotator Look;
    if (!bVisible || Units < 1.0 || VSize(ShopLocation - Origin) < 1.0)
    {
        bHidden = True;
        return;
    }
    Dir = Normal(ShopLocation - Origin);
    Look = rotator(Dir);
    SetLocation(Origin + Dir * (0.08 * Units));
    SetRotation(Look);
    // Elongated slim glowing pointer bar aimed straight toward the open Trader!
    SetDrawScale(Units * 0.10 / 100.0);
    SetDrawScale3D(vect(0.25, 1.4, 0.25));
    bHidden = False;
}

defaultproperties
{
    DrawType=DT_StaticMesh
    StaticMesh=StaticMesh'KFVRStatusPanel'
    RemoteRole=ROLE_None
    bUnlit=True
    bHidden=True
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
}
