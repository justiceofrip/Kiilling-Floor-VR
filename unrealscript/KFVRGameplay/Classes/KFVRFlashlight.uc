// 6DoF VR weapon-mounted dynamic flashlight.
// Traces from the active VR gun barrel and projects a dynamic light cone onto
// whatever hallway, door, or Zed your controller is pointed at.
class KFVRFlashlight extends Actor;

var bool bEnabled;
var float MaxRangeMetres;

simulated function SetLightActive(bool bOn, optional vector MuzzlePos, optional rotator AimRot, optional float Units, optional Pawn IgnorePawn)
{
    local vector AimDir, EndPos, HitLoc, HitNorm, LightPos;
    local Actor Hit;
    local float RangeUU, DistRatio;

    bEnabled = bOn;
    if (!bOn || Units < 1.0)
    {
        LightType = LT_None;
        LightBrightness = 0;
        bDynamicLight = False;
        return;
    }

    AimDir = vector(AimRot);
    RangeUU = MaxRangeMetres * Units;
    EndPos = MuzzlePos + AimDir * RangeUU;
    if (IgnorePawn != None)
        Hit = IgnorePawn.Trace(HitLoc, HitNorm, EndPos, MuzzlePos, True);
    else
        Hit = Trace(HitLoc, HitNorm, EndPos, MuzzlePos, True);

    if (Hit != None)
    {
        LightPos = HitLoc - AimDir * (0.45 * Units);
        DistRatio = FClamp(VSize(HitLoc - MuzzlePos) / FMax(1.0, RangeUU), 0.0, 1.0);
    }
    else
    {
        LightPos = MuzzlePos + AimDir * (RangeUU * 0.65);
        DistRatio = 0.85;
    }

    SetLocation(LightPos);
    LightType = LT_Steady;
    LightEffect = LE_NonIncidence;
    bDynamicLight = True;
    LightHue = 32;
    LightSaturation = 215;
    LightBrightness = byte(Clamp(int(235.0 - DistRatio * 75.0), 110, 240));
    LightRadius = byte(Clamp(int(14.0 + DistRatio * 14.0), 12, 28));
}

defaultproperties
{
    MaxRangeMetres=16.0
    DrawType=DT_None
    LightType=LT_None
    bDynamicLight=False
    bNoDelete=False
    RemoteRole=ROLE_None
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
}
