// 6DoF VR weapon-mounted dynamic flashlight.
// Traces from the active VR gun barrel and projects a dynamic light cone onto
// whatever hallway, door, or Zed your controller is pointed at.
class KFVRFlashlight extends Actor;

var bool bEnabled, bSmoothInit;
var float MaxRangeMetres, SmoothedBrightness, SmoothedRadius;
var vector SmoothedAimDir, SmoothedLightPos;

// Pure testable exponential aim-direction filter to remove disorienting VR hand micro-jitter.
static function vector SmoothAimDirection(vector PrevDir, vector TargetDir, float Delta)
{
    local float Alpha;
    local vector Blended;
    if (VSize(TargetDir) < 0.001) return PrevDir;
    TargetDir = Normal(TargetDir);
    if (VSize(PrevDir) < 0.001) return TargetDir;
    PrevDir = Normal(PrevDir);
    if (Delta <= 0.0) Delta = 0.011;
    // Fast enough to follow deliberate sweeps crisply while damping micro-tremor & edge snaps.
    Alpha = FClamp(Delta * 12.0, 0.06, 0.42);
    Blended = PrevDir + (TargetDir - PrevDir) * Alpha;
    if (VSize(Blended) < 0.001) return TargetDir;
    return Normal(Blended);
}

simulated function SetLightActive(bool bOn, optional vector MuzzlePos, optional rotator AimRot, optional float Units, optional Pawn IgnorePawn, optional float RealDelta, optional float RangeOverrideM)
{
    local vector RawAimDir, AimDir, EndPos, HitLoc, HitNorm, TargetLightPos;
    local Actor Hit;
    local float RangeM, RangeUU, DistRatio, TargetBright, TargetRad, PosAlpha, Dt;

    bEnabled = bOn;
    if (!bOn || Units < 1.0)
    {
        LightType = LT_None;
        LightBrightness = 0;
        bDynamicLight = False;
        bSmoothInit = False;
        return;
    }

    Dt = RealDelta;
    if (Dt <= 0.0) Dt = 0.011;
    RawAimDir = Normal(vector(AimRot));
    if (!bSmoothInit)
    {
        SmoothedAimDir = RawAimDir;
    }
    else
    {
        SmoothedAimDir = SmoothAimDirection(SmoothedAimDir, RawAimDir, Dt);
    }
    AimDir = SmoothedAimDir;

    RangeM = MaxRangeMetres;
    if (RangeOverrideM > RangeM) RangeM = RangeOverrideM;
    RangeUU = RangeM * Units;
    EndPos = MuzzlePos + AimDir * RangeUU;
    if (IgnorePawn != None)
        Hit = IgnorePawn.Trace(HitLoc, HitNorm, EndPos, MuzzlePos, True);
    else
        Hit = Trace(HitLoc, HitNorm, EndPos, MuzzlePos, True);

    if (Hit != None)
    {
        // Offset along the surface normal so flat StaticMesh movers (KFDoorMover on KF-Farm etc.)
        // always sit cleanly on the lit side of the dynamic point light even at steep angles.
        if (VSize(HitNorm) > 0.1)
            TargetLightPos = HitLoc + Normal(HitNorm) * (0.28 * Units) - AimDir * (0.14 * Units);
        else
            TargetLightPos = HitLoc - AimDir * (0.45 * Units);
        DistRatio = FClamp(VSize(HitLoc - MuzzlePos) / FMax(1.0, RangeUU), 0.0, 1.0);
    }
    else
    {
        TargetLightPos = MuzzlePos + AimDir * (RangeUU * 0.65);
        DistRatio = 0.85;
    }

    TargetBright = FClamp(235.0 - DistRatio * 75.0, 110.0, 242.0);
    TargetRad = FClamp(14.0 + DistRatio * 14.0, 12.0, 28.0);
    if (RangeOverrideM > MaxRangeMetres)
    {
        // Boost distant scoped flashlight beam so targets downrange stay cleanly illuminated!
        TargetBright = FClamp(TargetBright + 25.0, 150.0, 252.0);
        TargetRad = FClamp(TargetRad + 8.0, 18.0, 38.0);
    }

    if (!bSmoothInit || VSize(TargetLightPos - SmoothedLightPos) > 18.0 * Units)
    {
        SmoothedLightPos = TargetLightPos;
        SmoothedBrightness = TargetBright;
        SmoothedRadius = TargetRad;
        bSmoothInit = True;
    }
    else
    {
        PosAlpha = FClamp(Dt * 16.0, 0.10, 0.50);
        SmoothedLightPos += (TargetLightPos - SmoothedLightPos) * PosAlpha;
        SmoothedBrightness += (TargetBright - SmoothedBrightness) * PosAlpha;
        SmoothedRadius += (TargetRad - SmoothedRadius) * PosAlpha;
    }

    SetLocation(SmoothedLightPos);
    LightType = LT_Steady;
    LightEffect = LE_None;
    bDynamicLight = True;
    LightHue = 32;
    LightSaturation = 215;
    LightBrightness = byte(Clamp(int(SmoothedBrightness), 110, 252));
    LightRadius = byte(Clamp(int(SmoothedRadius), 12, 38));
}

defaultproperties
{
    MaxRangeMetres=16.0
    DrawType=DT_None
    LightType=LT_None
    LightEffect=LE_None
    bDynamicLight=False
    bNoDelete=False
    RemoteRole=ROLE_None
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
}
