// Subtle dynamic atmospheric fill light placed at clustered window/shaft volumes
// so VR hands, weapons, and nearby props pick up genuine 3D moonlight/lamp sheen
// after flat 2D volumetric cards are hidden.
class KFVRSoftFillLight extends Actor;

function ConfigureLight(byte Hue, byte Sat, byte Bright, byte Rad)
{
    LightHue = Hue;
    LightSaturation = Sat;
    LightBrightness = Bright;
    LightRadius = Rad;
    LightType = LT_Steady;
    bDynamicLight = True;
}

defaultproperties
{
    RemoteRole=ROLE_None
    DrawType=DT_None
    bHidden=False
    bNoDelete=False
    bStatic=False
    bCollideActors=False
    bBlockActors=False
    bBlockKarma=False
    bWorldGeometry=False
    bDynamicLight=True
    LightType=LT_Steady
    LightEffect=LE_None
    LightHue=148
    LightSaturation=192
    LightBrightness=22
    LightRadius=10
}
