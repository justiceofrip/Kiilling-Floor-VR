// Floating 3D Trader waypoint beacon hovering above the player's offhand wrist
// whenever the Trader shop is open between waves, pointing directly at the shop.
class KFVRTraderArrow extends Actor;

var ConstantColor GlowColor;
var FinalBlend GlowMaterial;

simulated function bool Initialize()
{
    GlowColor = new(None) class'ConstantColor';
    GlowColor.Color.R = 58; GlowColor.Color.G = 235; GlowColor.Color.B = 160; GlowColor.Color.A = 255;
    GlowMaterial = new(None) class'FinalBlend';
    GlowMaterial.Material = GlowColor;
    GlowMaterial.FrameBufferBlending = FB_Overwrite;
    GlowMaterial.ZTest = True;
    GlowMaterial.ZWrite = True;
    GlowMaterial.TwoSided = True;
    Skins[0] = GlowMaterial;
    bHidden = True;
    return True;
}

simulated function UpdateBeacon(bool bVisible, vector Origin, vector ShopLocation, float Units)
{
    local vector Dir, UpRef, SideX, UpZ;
    if (!bVisible || Units < 1.0 || VSize(ShopLocation - Origin) < 1.0)
    {
        bHidden = True;
        return;
    }
    Dir = Normal(ShopLocation - Origin);
    UpRef = vect(0, 0, 1);
    if (Abs(Dir.Z) > 0.95) UpRef = vect(1, 0, 0);
    // KFVRStatusPanel lies in Y-Z (100 along Y, 50 along Z); orient Y directly toward the Trader.
    SideX = Normal(Dir cross UpRef);
    UpZ = Normal(SideX cross Dir);
    SetLocation(Origin + Dir * (0.08 * Units));
    SetRotation(OrthoRotation(SideX, Dir, UpZ));
    SetDrawScale(Units * 0.10 / 100.0);
    SetDrawScale3D(vect(0.25, 1.4, 0.25));
    bHidden = False;
}

simulated function Destroyed()
{
    Skins[0] = None;
    if (GlowMaterial != None) { GlowMaterial.Material = None; GlowMaterial = None; }
    GlowColor = None;
    Super.Destroyed();
}

defaultproperties
{
    DrawType=DT_StaticMesh
    StaticMesh=StaticMesh'KFVRStatusPanel'
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bUnlit=True
    bHidden=True
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    bAcceptsProjectors=False
}
