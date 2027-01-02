// Diegetic 3D directional VR damage indicator ring floating cleanly in lower-front
// HMD space (0.68 m ahead, 0.16 m below eyes) with additive transparent crimson
// chevrons pointing live toward each attacker's world direction as you turn your head.
class KFVRDamageIndicator extends Actor;

var KFVRWeaponRig Rig;
var ScriptedTexture Surface;
var ConstantColor White;
var FinalBlend AdditiveMat;

// Up to 4 simultaneous directional threat indicators + live Siren sonic scream FX
var vector ThreatLocations[4];
var float ThreatRemaining[4];
var float ThreatDuration[4];
var float ThreatIntensity[4];
var byte ThreatDirectional[4];
var int NextSlot;
var float LastRedrawTime;
var float SirenIntensity, SirenPulsePhase;
var vector SirenSourceLoc;
var bool bSirenComfortMode;

// Pure testable world-space threat angle relative to HMD look yaw:
//   0 deg = straight ahead, +90 deg = right, -90 deg = left, +/-180 deg = behind.
static function float RelativeThreatYawDeg(vector PawnLoc, vector ThreatLoc, rotator HeadRot)
{
    local vector ToThreat;
    local rotator ThreatRot;
    local int DeltaYaw;
    ToThreat = ThreatLoc - PawnLoc;
    ToThreat.Z = 0.0;
    if (VSize(ToThreat) < 1.0) return 180.0;
    ThreatRot = rotator(ToThreat);
    DeltaYaw = class'KFVRBodyIKMath'.static.NormalizeAngle(ThreatRot.Yaw - HeadRot.Yaw);
    return float(DeltaYaw) * (360.0 / 65536.0);
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    Rig = R;
    Surface = ScriptedTexture(Level.ObjectPool.AllocateObject(class'ScriptedTexture'));
    if (Surface == None) return False;
    White = new(None) class'ConstantColor';
    White.Color = MakeColor(255, 255, 255);
    Surface.SetSize(256, 256);
    Surface.Client = self;
    AdditiveMat = new(None) class'FinalBlend';
    AdditiveMat.Material = Surface;
    AdditiveMat.FrameBufferBlending = FB_Translucent;
    AdditiveMat.ZTest = False;
    AdditiveMat.ZWrite = False;
    AdditiveMat.TwoSided = True;
    Skins[0] = AdditiveMat;
    bHidden = True;
    return True;
}

simulated function color MakeColor(byte R, byte G, byte B)
{
    local color C;
    C.R = R; C.G = G; C.B = B; C.A = 255;
    return C;
}

simulated function HideDisplay()
{
    local int I;
    bHidden = True;
    SirenIntensity = 0.0;
    for (I = 0; I < 4; I++) ThreatRemaining[I] = 0.0;
}

simulated function SetSirenState(float Intensity, vector SourceLoc, bool bComfort)
{
    SirenIntensity = FClamp(Intensity, 0.0, 1.0);
    SirenSourceLoc = SourceLoc;
    bSirenComfortMode = bComfort;
}

simulated function NotifyDamage(vector AttackerWorldPos, int DamageAmount, bool bHasDirection)
{
    local int Slot;
    Slot = NextSlot;
    NextSlot = (NextSlot + 1) % 4;
    ThreatLocations[Slot] = AttackerWorldPos;
    if (bHasDirection) ThreatDirectional[Slot] = 1;
    else ThreatDirectional[Slot] = 0;
    ThreatDuration[Slot] = FClamp(1.05 + float(DamageAmount) * 0.014, 1.10, 1.85);
    ThreatRemaining[Slot] = ThreatDuration[Slot];
    ThreatIntensity[Slot] = FClamp(0.55 + float(DamageAmount) * 0.018, 0.55, 1.0);
    if (Surface != None) Surface.Revision++;
}

simulated function UpdateDisplay(float RealDelta)
{
    local int I;
    local bool bAnyActive;
    local vector HX, HY, HZ, Pos;
    local rotator HeadRot, RingRot;
    local float Units;

    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None || Surface == None
        || !Rig.bTracking || Rig.Tracking.UnitsPerMetre < 1.0
        || (Rig.Trader != None && Rig.Trader.bOpen) || Rig.IsModalMenuOpen())
    {
        bHidden = True;
        return;
    }

    bAnyActive = False;
    for (I = 0; I < 4; I++)
    {
        if (ThreatRemaining[I] > 0.0)
        {
            ThreatRemaining[I] = FMax(0.0, ThreatRemaining[I] - RealDelta);
            if (ThreatRemaining[I] > 0.0) bAnyActive = True;
        }
    }

    if (!bAnyActive && SirenIntensity <= 0.03)
    {
        bHidden = True;
        return;
    }

    SirenPulsePhase += RealDelta * 14.0;
    if (SirenPulsePhase > 628.3185) SirenPulsePhase -= 628.3185;

    Units = Rig.Tracking.UnitsPerMetre;
    if ((Rig.Tracking.Flags & 64) != 0) HeadRot = Rig.Tracking.HeadRotation;
    else HeadRot = Rig.GetTorsoRotation();
    GetAxes(HeadRot, HX, HY, HZ);

    if (SirenIntensity > 0.03)
    {
        // Expand cleanly into full forward sightline during a Siren scream so Standard sonic waves
        // and Comfort tunnel-blindness genuinely warn & impair vision without clipping weapons!
        if (bSirenComfortMode)
        {
            Pos = Rig.Tracking.HeadPosition + HX * (0.40 * Units);
            RingRot = OrthoRotation(-HX, -HY, HZ);
            SetDrawScale(Units * 0.80 / 100.0);
        }
        else
        {
            Pos = Rig.Tracking.HeadPosition + HX * (0.42 * Units);
            RingRot = OrthoRotation(-HX, -HY, HZ);
            SetDrawScale(Units * 0.78 / 100.0);
        }
        SetLocation(Pos);
        SetRotation(RingRot);
        SetDrawScale3D(vect(1.0, 1.0, 2.0));
        bHidden = False;
    }
    else
    {
        // Float cleanly 0.68m ahead, 0.14m below HMD center, tilted slightly toward eyes
        Pos = Rig.Tracking.HeadPosition + (HX * 0.68 - HZ * 0.14) * Units;
        RingRot = OrthoRotation(-HX, -HY, HZ);
        RingRot.Pitch += 2400;
        SetLocation(Pos);
        SetRotation(RingRot);
        // KFVRStatusPanel is 2:1 (100x50 UU); DrawScale3D.Z=2.0 makes it a clean 0.28m x 0.28m square ring!
        SetDrawScale(Units * 0.28 / 100.0);
        SetDrawScale3D(vect(1.0, 1.0, 2.0));
        bHidden = False;
    }

    // Redraw at ~45Hz while active so arcs track live head rotation smoothly without wasting GPU
    if (Level.TimeSeconds - LastRedrawTime >= 0.022 || LastRedrawTime > Level.TimeSeconds)
    {
        LastRedrawTime = Level.TimeSeconds;
        Surface.Revision++;
    }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local int I, Step, RingIdx;
    local float Alpha, RelDeg, Rad, AngleRad, ROuter, RInner, Px, Py, WSize, Weight, WaveRad, Pulse;
    local byte RedVal, GrnVal, BluVal;
    local rotator HeadRot;
    local vector PawnLoc;

    if (Tex != Surface || White == None || Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return;

    // Pure black is 100% transparent under FB_Translucent
    Tex.DrawTile(0, 0, 256, 256, 0, 0, 1, 1, White, MakeColor(0, 0, 0));

    PawnLoc = Rig.PC.Pawn.Location;
    if ((Rig.Tracking.Flags & 64) != 0) HeadRot = Rig.Tracking.HeadRotation;
    else HeadRot = Rig.GetTorsoRotation();

    // Live Siren Sonic Scream FX:
    //  - Standard Mode: expanding translucent sonic shockwaves + jagged crimson/violet acoustic rings + Siren arrow
    //  - Comfort Mode (no camera motion): progressive white-crimson sonic flash-haze & tunnel blindness impairing sights
    if (SirenIntensity > 0.03)
    {
        Pulse = 0.78 + 0.22 * Sin(SirenPulsePhase);
        Alpha = FClamp(SirenIntensity * Pulse, 0.0, 1.0);

        if (bSirenComfortMode)
        {
            // Full-view acoustic flash-haze veil (genuinely blurs/blinds iron sights while inside scream!)
            RedVal = byte(Clamp(int(178.0 * Alpha), 0, 225));
            GrnVal = byte(Clamp(int(112.0 * Alpha), 0, 165));
            BluVal = byte(Clamp(int(128.0 * Alpha), 0, 185));
            Tex.DrawTile(0, 0, 256, 256, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));

            // Dense closing acoustic blind-rings tightening toward center as you get closer to the Siren
            for (RingIdx = 0; RingIdx < 3; RingIdx++)
            {
                WaveRad = FClamp(116.0 - float(RingIdx) * 26.0 - SirenIntensity * 22.0 + Sin(SirenPulsePhase + float(RingIdx) * 2.1) * 7.0, 24.0, 122.0);
                RedVal = byte(Clamp(int(235.0 * Alpha), 0, 255));
                GrnVal = byte(Clamp(int(165.0 * Alpha), 0, 220));
                BluVal = byte(Clamp(int(185.0 * Alpha), 0, 235));
                for (Step = 0; Step < 28; Step++)
                {
                    AngleRad = float(Step) * (6.2831853 / 28.0);
                    Px = 128.0 + Sin(AngleRad) * WaveRad;
                    Py = 128.0 - Cos(AngleRad) * WaveRad;
                    Tex.DrawTile(Px - 14.0, Py - 14.0, 28.0, 28.0, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
                }
            }
        }
        else
        {
            // Standard Mode: intense pulsing crimson-violet sonic haze + 5 thick jagged concentric shockwave rings
            // + pulsing perimeter distortion so Siren screams unmistakably warn & disrupt your aim!
            RedVal = byte(Clamp(int(162.0 * Alpha), 0, 215));
            GrnVal = byte(Clamp(int(30.0 * Alpha), 0, 72));
            BluVal = byte(Clamp(int(78.0 * Alpha), 0, 128));
            Tex.DrawTile(0, 0, 256, 256, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));

            // Pulsing bright perimeter distortion band
            RedVal = byte(Clamp(int(245.0 * Alpha), 0, 255));
            GrnVal = byte(Clamp(int(58.0 * Alpha), 0, 120));
            BluVal = byte(Clamp(int(110.0 * Alpha), 0, 165));
            Tex.DrawTile(0, 0, 256, 18, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
            Tex.DrawTile(0, 238, 256, 18, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
            Tex.DrawTile(0, 18, 18, 220, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
            Tex.DrawTile(238, 18, 18, 220, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));

            for (RingIdx = 0; RingIdx < 5; RingIdx++)
            {
                WaveRad = 22.0 + ((((SirenPulsePhase * 18.0) + float(RingIdx) * 22.0) % 104.0));
                Weight = 1.0 - (WaveRad / 132.0);
                RedVal = byte(Clamp(int(255.0 * Alpha * (0.55 + 0.45 * Weight)), 0, 255));
                GrnVal = byte(Clamp(int(115.0 * Alpha * (0.45 + 0.55 * Weight)), 0, 210));
                BluVal = byte(Clamp(int(175.0 * Alpha * (0.50 + 0.50 * Weight)), 0, 240));
                for (Step = 0; Step < 32; Step++)
                {
                    AngleRad = float(Step) * (6.2831853 / 32.0);
                    ROuter = WaveRad + Sin(AngleRad * 7.0 + SirenPulsePhase * 1.6) * (6.5 * SirenIntensity);
                    Px = 128.0 + Sin(AngleRad) * ROuter;
                    Py = 128.0 - Cos(AngleRad) * ROuter;
                    Tex.DrawTile(Px - 9.0, Py - 9.0, 18.0, 18.0, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
                }
            }
        }

        // Unmistakable directional Siren threat chevron pointing straight toward the screaming Siren!
        RelDeg = RelativeThreatYawDeg(PawnLoc, SirenSourceLoc, HeadRot);
        Rad = RelDeg * (3.14159265 / 180.0);
        for (Step = -5; Step <= 5; Step++)
        {
            Weight = 1.0 - (Abs(float(Step)) / 6.0);
            AngleRad = Rad + float(Step) * 0.085;
            Px = 128.0 + Sin(AngleRad) * 98.0;
            Py = 128.0 - Cos(AngleRad) * 98.0;
            WSize = 10.0 + Weight * 12.0;
            RedVal = byte(Clamp(int(255.0 * Alpha), 0, 255));
            GrnVal = byte(Clamp(int(48.0 * Alpha * Weight), 0, 140));
            BluVal = byte(Clamp(int(195.0 * Alpha), 0, 255));
            Tex.DrawTile(Px - WSize * 0.5, Py - WSize * 0.5, WSize, WSize, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
        }
    }

    for (I = 0; I < 4; I++)
    {
        if (ThreatRemaining[I] <= 0.0) continue;
        Alpha = FClamp(ThreatRemaining[I] / FMax(0.1, ThreatDuration[I]), 0.0, 1.0);
        // Smooth ease-out fade
        Alpha = Alpha * Alpha * ThreatIntensity[I];

        if (ThreatDirectional[I] == 0)
        {
            // Non-directional (fall/fire): subtle 360-degree outer crimson ring flash
            RedVal = byte(Clamp(int(175.0 * Alpha), 0, 255));
            GrnVal = byte(Clamp(int(24.0 * Alpha), 0, 255));
            BluVal = byte(Clamp(int(18.0 * Alpha), 0, 255));
            for (Step = 0; Step < 24; Step++)
            {
                AngleRad = float(Step) * (6.2831853 / 24.0);
                Px = 128.0 + Sin(AngleRad) * 102.0;
                Py = 128.0 - Cos(AngleRad) * 102.0;
                Tex.DrawTile(Px - 8.0, Py - 8.0, 16.0, 16.0, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
            }
            continue;
        }

        RelDeg = RelativeThreatYawDeg(PawnLoc, ThreatLocations[I], HeadRot);
        Rad = RelDeg * (3.14159265 / 180.0);

        // 1. Crisp curved directional crimson arc centered at RelDeg (+/- 26 deg spread)
        for (Step = -6; Step <= 6; Step++)
        {
            Weight = 1.0 - (Abs(float(Step)) / 7.2);
            Weight = Weight * Weight;
            AngleRad = Rad + float(Step) * 0.075;
            ROuter = 96.0 + Weight * 6.0;
            WSize = 9.0 + Weight * 11.0;
            Px = 128.0 + Sin(AngleRad) * ROuter;
            Py = 128.0 - Cos(AngleRad) * ROuter;
            RedVal = byte(Clamp(int(255.0 * Alpha * Weight), 0, 255));
            GrnVal = byte(Clamp(int(36.0 * Alpha * Weight), 0, 255));
            BluVal = byte(Clamp(int(20.0 * Alpha * Weight), 0, 255));
            Tex.DrawTile(Px - WSize * 0.5, Py - WSize * 0.5, WSize, WSize, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
        }

        // 2. Bright outward-pointing arrowhead tip at the exact attacker bearing!
        for (Step = 0; Step < 3; Step++)
        {
            RInner = 104.0 + float(Step) * 6.5;
            WSize = 15.0 - float(Step) * 4.2;
            Px = 128.0 + Sin(Rad) * RInner;
            Py = 128.0 - Cos(Rad) * RInner;
            RedVal = byte(Clamp(int(255.0 * Alpha), 0, 255));
            GrnVal = byte(Clamp(int((90.0 + float(Step) * 35.0) * Alpha), 0, 255));
            BluVal = byte(Clamp(int(30.0 * Alpha), 0, 255));
            Tex.DrawTile(Px - WSize * 0.5, Py - WSize * 0.5, WSize, WSize, 0, 0, 1, 1, White, MakeColor(RedVal, GrnVal, BluVal));
        }
    }
}

simulated function Destroyed()
{
    Skins[0] = None;
    if (Surface != None) { Surface.Client = None; Level.ObjectPool.FreeObject(Surface); Surface = None; }
    if (AdditiveMat != None) { AdditiveMat.Material = None; AdditiveMat = None; }
    White = None;
    Rig = None;
    Super.Destroyed();
}

defaultproperties
{
    DrawType=DT_StaticMesh
    StaticMesh=StaticMesh'KFVRStatusPanel'
    Style=STY_Translucent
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
