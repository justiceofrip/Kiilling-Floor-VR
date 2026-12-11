// True 3D collimated parallax VR holographic sight (NOT a 2D HUD plane).
// Mounts a physical 3D open-aperture gunmetal optic hood on top of the weapon
// rail and projects an additive constant-MOA reticle at true target stereo depth
// along the exact bullet bore axis, clipped optically by the 3D sight window.
class KFVRHoloSight extends Actor;

const RET_None      = 0;
const RET_Dot       = 1; // Pistols / Revolvers: crisp reflex dot
const RET_Holo      = 2; // Rifles / SMGs / Shotguns: EOTech circle-dot
const RET_Crosshair = 3; // Sharpshooter / Scoped: precision mil-dot crosshair
const RET_Launcher  = 4; // Demolitions: ballistic drop chevrons

var KFVRWeaponRig Rig;
var ScriptedTexture Surface;
var ConstantColor WhiteColor, FrameMetal;
var FinalBlend ReticleMaterial, FrameMaterial;
var KFVRHoloFrame HoodWalls[4]; // 0=Top, 1=Bottom rail, 2=Left wall, 3=Right wall
var int CurrentReticle, DrawnReticle;
var bool bApertureVisible;
var float LastTargetDistM;

static function int ReticleForWeapon(KFWeapon W)
{
    if (W == None) return RET_None;
    if (KFMeleeGun(W) != None || Syringe(W) != None || Welder(W) != None || W.Class == class'Frag')
        return RET_None;
    if (LAW(W) != None || M79GrenadeLauncher(W) != None || M32GrenadeLauncher(W) != None
        || SPGrenadeLauncher(W) != None || HuskGun(W) != None || FlameThrower(W) != None)
        return RET_Launcher;
    if (Crossbow(W) != None || M14EBRBattleRifle(W) != None || M99SniperRifle(W) != None
        || Winchester(W) != None || SPSniperRifle(W) != None)
        return RET_Crosshair;
    if (Single(W) != None || Deagle(W) != None || MK23Pistol(W) != None
        || Magnum44Pistol(W) != None || FlareRevolver(W) != None || Dualies(W) != None)
        return RET_Dot;
    return RET_Holo;
}

// Rail mount offset in metres (Forward, Up) relative to dominant grip position.
static function RailOffsetsFor(KFWeapon W, out float FwdM, out float UpM, out float ApertureM)
{
    local int R;
    R = ReticleForWeapon(W);
    if (R == RET_Dot)
    {
        FwdM = 0.09; UpM = 0.058; ApertureM = 0.016;
    }
    else if (R == RET_Crosshair)
    {
        FwdM = 0.13; UpM = 0.072; ApertureM = 0.020;
    }
    else if (R == RET_Launcher)
    {
        FwdM = 0.14; UpM = 0.082; ApertureM = 0.024;
    }
    else
    {
        FwdM = 0.12; UpM = 0.068; ApertureM = 0.019;
    }
}

// Pure optical collimation aperture test: checks whether the ray from EyePos to
// optical infinity along BoreDir passes within ApertureRadius of LensCenter.
static function bool IsEyeInsideAperture(vector EyePos, vector LensCenter, vector BoreDir,
    vector SightRight, vector SightUp, float ApertureRadiusUU, float MaxEyeDistUU,
    out float OutDu, out float OutDv)
{
    local vector ToLens, ToInf, Hit;
    local float EyeDist, Den, T;

    ToLens = LensCenter - EyePos;
    EyeDist = ToLens dot BoreDir;
    // Eye must be behind the optic lens and within comfortable cheek-weld / arm reach.
    if (EyeDist < 3.0 || EyeDist > MaxEyeDistUU)
    {
        OutDu = 0; OutDv = 0;
        return False;
    }

    ToInf = Normal((LensCenter + BoreDir * 4000.0) - EyePos);
    Den = ToInf dot BoreDir;
    if (Den < 0.25)
    {
        OutDu = 0; OutDv = 0;
        return False;
    }

    T = EyeDist / Den;
    Hit = EyePos + ToInf * T;
    OutDu = (Hit - LensCenter) dot SightRight;
    OutDv = (Hit - LensCenter) dot SightUp;
    return (OutDu * OutDu + OutDv * OutDv) <= (ApertureRadiusUU * ApertureRadiusUU);
}

// Constant angular MOA scale at target distance DistUU so the reticle keeps
// true optical angular size whether aimed at 2m or 60m.
static function float ReticlePanelScale(float DistUU, int ReticleType)
{
    local float AngularFrac;
    if (ReticleType == RET_Dot) AngularFrac = 0.028;
    else if (ReticleType == RET_Crosshair) AngularFrac = 0.060;
    else if (ReticleType == RET_Launcher) AngularFrac = 0.068;
    else AngularFrac = 0.048;
    // KFVRStatusPanel native width is 100 UU.
    return FClamp((DistUU * AngularFrac) / 100.0, 0.008, 3.0);
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    local int I;
    Rig = R;
    Surface = ScriptedTexture(Level.ObjectPool.AllocateObject(class'ScriptedTexture'));
    if (Surface == None) return False;
    WhiteColor = new(None) class'ConstantColor';
    WhiteColor.Color.R = 255; WhiteColor.Color.G = 255; WhiteColor.Color.B = 255; WhiteColor.Color.A = 255;
    FrameMetal = new(None) class'ConstantColor';
    FrameMetal.Color.R = 26; FrameMetal.Color.G = 30; FrameMetal.Color.B = 34; FrameMetal.Color.A = 255;

    Surface.SetSize(256, 256);
    Surface.Client = self;

    ReticleMaterial = new(None) class'FinalBlend';
    ReticleMaterial.Material = Surface;
    ReticleMaterial.FrameBufferBlending = FB_Translucent;
    ReticleMaterial.ZTest = True;
    ReticleMaterial.ZWrite = False;
    ReticleMaterial.TwoSided = True;
    Skins[0] = ReticleMaterial;

    FrameMaterial = new(None) class'FinalBlend';
    FrameMaterial.Material = FrameMetal;
    FrameMaterial.FrameBufferBlending = FB_Overwrite;
    FrameMaterial.ZTest = True;
    FrameMaterial.ZWrite = True;
    FrameMaterial.TwoSided = True;

    for (I = 0; I < 4; I++)
    {
        HoodWalls[I] = Spawn(class'KFVRHoloFrame', self);
        if (HoodWalls[I] != None) HoodWalls[I].Skins[0] = FrameMaterial;
    }

    DrawnReticle = -1;
    bHidden = True;
    return True;
}

simulated function HideAll()
{
    local int I;
    bHidden = True;
    bApertureVisible = False;
    for (I = 0; I < 4; I++)
        if (HoodWalls[I] != None) HoodWalls[I].bHidden = True;
}

simulated function UpdateSight(bool bEnabled)
{
    local int Ret;
    local float Units, FwdM, UpM, ApM, ApUU, Du, Dv, TargetDistUU, HoodLenUU;
    local vector BoreDir, SightRight, SightUp, LensCenter, HitLoc, HitNorm, TraceEnd, ReticlePos, WallScale;
    local rotator WallRot, RetRot;
    local Actor HitAct;

    if (!bEnabled || Rig == None || Rig.Gun == None || Rig.Visual == None || Rig.Visual.bHidden
        || Rig.bHolstered || !Rig.DominantTracked() || (Rig.Trader != None && Rig.Trader.bOpen)
        || (Rig.VRMenu != None && Rig.VRMenu.bOpen))
    {
        HideAll();
        return;
    }

    Ret = ReticleForWeapon(Rig.Gun);
    if (Ret == RET_None || Dualies(Rig.Gun) != None)
    {
        HideAll();
        return;
    }

    CurrentReticle = Ret;
    if (CurrentReticle != DrawnReticle && Surface != None)
    {
        DrawnReticle = CurrentReticle;
        Surface.Revision++;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    if (Units < 1.0)
    {
        HideAll();
        return;
    }
    GetAxes(Rig.AimRotation, BoreDir, SightRight, SightUp);
    RailOffsetsFor(Rig.Gun, FwdM, UpM, ApM);
    ApUU = ApM * Units;
    HoodLenUU = 0.032 * Units;

    if (CurrentReticle == RET_Dot)
    {
        // Pistols use their own physical iron sights — never mount a floating black box
        // next to a handgun! Seat the subtle collimated dot cleanly right above the bore/slide.
        LensCenter = Rig.MuzzleLocation - BoreDir * (0.04 * Units) + SightUp * (0.016 * Units);
        if (VSize(LensCenter - Rig.DominantHandPosition()) > 0.35 * Units)
            LensCenter = Rig.DominantHandPosition() + BoreDir * (FwdM * Units) + SightUp * (UpM * Units);
        if (HoodWalls[0] != None) HoodWalls[0].bHidden = True;
        if (HoodWalls[1] != None) HoodWalls[1].bHidden = True;
        if (HoodWalls[2] != None) HoodWalls[2].bHidden = True;
        if (HoodWalls[3] != None) HoodWalls[3].bHidden = True;
    }
    else
    {
        LensCenter = Rig.DominantHandPosition() + BoreDir * (FwdM * Units) + SightUp * (UpM * Units);

        // Pose slim 3D gunmetal optic hood walls around the open rifle/shotgun/scope aperture.
        // KFVRStatusPanel native extents are 100 UU along local Y and 50 UU along local Z.
        if (HoodWalls[0] != None && !HoodWalls[0].bDeleteMe)
        {
            WallRot = OrthoRotation(SightUp, SightRight, -BoreDir);
            HoodWalls[0].SetLocation(LensCenter + SightUp * ApUU);
            HoodWalls[0].SetRotation(WallRot);
            HoodWalls[0].SetDrawScale(1.0);
            WallScale.X = 0.002; WallScale.Y = (ApUU * 2.08) / 100.0; WallScale.Z = HoodLenUU / 50.0;
            HoodWalls[0].SetDrawScale3D(WallScale);
            HoodWalls[0].bHidden = False;
        }
        if (HoodWalls[1] != None && !HoodWalls[1].bDeleteMe)
        {
            WallRot = OrthoRotation(SightUp, SightRight, -BoreDir);
            HoodWalls[1].SetLocation(LensCenter - SightUp * ApUU);
            HoodWalls[1].SetRotation(WallRot);
            HoodWalls[1].SetDrawScale(1.0);
            WallScale.X = 0.003; WallScale.Y = (ApUU * 2.14) / 100.0; WallScale.Z = (HoodLenUU * 1.10) / 50.0;
            HoodWalls[1].SetDrawScale3D(WallScale);
            HoodWalls[1].bHidden = False;
        }
        if (HoodWalls[2] != None && !HoodWalls[2].bDeleteMe)
        {
            WallRot = OrthoRotation(-SightRight, BoreDir, SightUp);
            HoodWalls[2].SetLocation(LensCenter - SightRight * ApUU);
            HoodWalls[2].SetRotation(WallRot);
            HoodWalls[2].SetDrawScale(1.0);
            WallScale.X = 0.002; WallScale.Y = HoodLenUU / 100.0; WallScale.Z = (ApUU * 2.02) / 50.0;
            HoodWalls[2].SetDrawScale3D(WallScale);
            HoodWalls[2].bHidden = False;
        }
        if (HoodWalls[3] != None && !HoodWalls[3].bDeleteMe)
        {
            WallRot = OrthoRotation(-SightRight, BoreDir, SightUp);
            HoodWalls[3].SetLocation(LensCenter + SightRight * ApUU);
            HoodWalls[3].SetRotation(WallRot);
            HoodWalls[3].SetDrawScale(1.0);
            WallScale.X = 0.002; WallScale.Y = HoodLenUU / 100.0; WallScale.Z = (ApUU * 2.02) / 50.0;
            HoodWalls[3].SetDrawScale3D(WallScale);
            HoodWalls[3].bHidden = False;
        }
    }

    // True optical aperture test: hide the reticle whenever the eye is off-axis!
    bApertureVisible = IsEyeInsideAperture(Rig.Tracking.HeadPosition, LensCenter, BoreDir,
        SightRight, SightUp, ApUU * 0.92, 0.85 * Units, Du, Dv);

    if (!bApertureVisible)
    {
        bHidden = True;
        return;
    }

    // Raycast along true bore axis so the stereo collimated reticle floats at the
    // exact target convergence depth (zero double vision, zero wall Z-clipping!).
    TargetDistUU = 45.0 * Units;
    if (Rig.PC != None && Rig.PC.Pawn != None)
    {
        TraceEnd = LensCenter + BoreDir * TargetDistUU;
        HitAct = Rig.PC.Pawn.Trace(HitLoc, HitNorm, TraceEnd, LensCenter, True);
        if (HitAct != None)
            TargetDistUU = FClamp(VSize(HitLoc - LensCenter) - 4.0, 0.35 * Units, 45.0 * Units);
    }
    LastTargetDistM = TargetDistUU / Units;

    ReticlePos = LensCenter + BoreDir * TargetDistUU;
    RetRot = OrthoRotation(-BoreDir, -SightRight, SightUp);
    SetLocation(ReticlePos);
    SetRotation(RetRot);
    SetDrawScale(ReticlePanelScale(TargetDistUU, CurrentReticle));
    // KFVRStatusPanel is 100x50 (2:1); Z=2.0 gives an exact 1:1 square reticle quad for the 256x256 texture.
    SetDrawScale3D(vect(1, 1, 2));
    bHidden = False;
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Glow, DimGlow, Black;
    local int I, CX, CY, R, X, Y;
    local float Ang;
    if (Tex != Surface || WhiteColor == None) return;

    Black.R = 0; Black.G = 0; Black.B = 0; Black.A = 255;
    Tex.DrawTile(0, 0, 256, 256, 0, 0, 1, 1, WhiteColor, Black);

    CX = 128; CY = 128;

    if (CurrentReticle == RET_Dot)
    {
        // Crisp red reflex dot
        Glow.R = 255; Glow.G = 35; Glow.B = 28; Glow.A = 255;
        DimGlow.R = 160; DimGlow.G = 20; DimGlow.B = 18; DimGlow.A = 255;
        Tex.DrawTile(CX - 8, CY - 8, 16, 16, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 42, CY - 2, 18, 4, 0, 0, 1, 1, WhiteColor, DimGlow);
        Tex.DrawTile(CX + 24, CY - 2, 18, 4, 0, 0, 1, 1, WhiteColor, DimGlow);
    }
    else if (CurrentReticle == RET_Holo)
    {
        // EOTech 65 MOA glowing green holographic circle-dot
        Glow.R = 45; Glow.G = 255; Glow.B = 110; Glow.A = 255;
        DimGlow.R = 24; DimGlow.G = 190; DimGlow.B = 72; DimGlow.A = 255;
        Tex.DrawTile(CX - 5, CY - 5, 10, 10, 0, 0, 1, 1, WhiteColor, Glow);
        R = 72;
        for (I = 0; I < 36; I++)
        {
            Ang = float(I) * 6.2831853 / 36.0;
            X = CX + int(Cos(Ang) * float(R));
            Y = CY + int(Sin(Ang) * float(R));
            Tex.DrawTile(X - 4, Y - 4, 8, 8, 0, 0, 1, 1, WhiteColor, DimGlow);
        }
        // Cardinal EOTech hash ticks
        Tex.DrawTile(CX - 3, CY - R - 18, 6, 20, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 3, CY + R - 2, 6, 20, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - R - 18, CY - 3, 20, 6, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX + R - 2, CY - 3, 20, 6, 0, 0, 1, 1, WhiteColor, Glow);
    }
    else if (CurrentReticle == RET_Crosshair)
    {
        // Precision Sharpshooter mil-dot crosshair
        Glow.R = 255; Glow.G = 60; Glow.B = 45; Glow.A = 255;
        DimGlow.R = 220; DimGlow.G = 240; DimGlow.B = 255; DimGlow.A = 255;
        Tex.DrawTile(CX - 4, CY - 4, 8, 8, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(16, CY - 2, 92, 4, 0, 0, 1, 1, WhiteColor, DimGlow);
        Tex.DrawTile(148, CY - 2, 92, 4, 0, 0, 1, 1, WhiteColor, DimGlow);
        Tex.DrawTile(CX - 2, 16, 4, 92, 0, 0, 1, 1, WhiteColor, DimGlow);
        Tex.DrawTile(CX - 2, 148, 4, 92, 0, 0, 1, 1, WhiteColor, DimGlow);
        // Mil-dot stadia ticks
        for (I = 1; I <= 3; I++)
        {
            Tex.DrawTile(CX - 10, CY + I * 26 - 2, 20, 4, 0, 0, 1, 1, WhiteColor, Glow);
            Tex.DrawTile(CX - 2 + I * 26, CY - 8, 4, 16, 0, 0, 1, 1, WhiteColor, DimGlow);
            Tex.DrawTile(CX - 2 - I * 26, CY - 8, 4, 16, 0, 0, 1, 1, WhiteColor, DimGlow);
        }
    }
    else if (CurrentReticle == RET_Launcher)
    {
        // Demolitions ballistic drop ladder chevrons (amber/orange)
        Glow.R = 255; Glow.G = 165; Glow.B = 30; Glow.A = 255;
        DimGlow.R = 210; DimGlow.G = 110; DimGlow.B = 20; DimGlow.A = 255;
        Tex.DrawTile(CX - 36, CY - 3, 72, 6, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 3, CY - 18, 6, 110, 0, 0, 1, 1, WhiteColor, DimGlow);
        Tex.DrawTile(CX - 26, CY + 28, 52, 5, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 18, CY + 56, 36, 5, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 10, CY + 82, 20, 5, 0, 0, 1, 1, WhiteColor, Glow);
    }
}

simulated function Destroyed()
{
    local int I;
    for (I = 0; I < 4; I++)
        if (HoodWalls[I] != None) { HoodWalls[I].Skins[0] = None; HoodWalls[I].Destroy(); HoodWalls[I] = None; }
    Skins[0] = None;
    if (Surface != None) { Surface.Client = None; Level.ObjectPool.FreeObject(Surface); Surface = None; }
    if (ReticleMaterial != None) { ReticleMaterial.Material = None; ReticleMaterial = None; }
    if (FrameMaterial != None) { FrameMaterial.Material = None; FrameMaterial = None; }
    WhiteColor = None;
    FrameMetal = None;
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
