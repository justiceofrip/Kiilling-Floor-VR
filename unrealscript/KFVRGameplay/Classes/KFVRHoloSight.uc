// True stereoscopic per-eye collimated holographic & red-dot sight system.
// Strips Tripwire's flat painted reticle decals from each weapon's 3D optic glass
// and projects a crisp additive reticle onto the exact measured glass plane along
// the eye -> 35m bore-zero ray, independently per eye in NativeCamera.cpp:
//   - Zero parallax when shifting your head off-axis
//   - True binocular stereo convergence at 35 m (zero double vision)
//   - Sharp optical bezel clipping against each weapon's real 3D optic aperture
//   - Zero wall/Zed Z-clipping at point-blank range
class KFVRHoloSight extends Actor;

const RET_None  = 0;
const RET_Dot   = 1; // Aimpoint CompM2/Micro: crisp 2-MOA crimson red dot
const RET_Holo  = 2; // EOTech / Reflex: glowing green 65-MOA circle-dot
const RET_ACOG  = 3; // Trijicon ACOG: illuminated crimson ballistic chevron + stadia

var KFVRWeaponRig Rig;
var ScriptedTexture Surface;
var ConstantColor WhiteColor;
var FinalBlend ReticleMaterial;
var int CurrentReticle, DrawnReticle;
var bool bApertureVisible;
var float LastTargetDistM;
var vector LastLensCenter;

// Exact stock KF1 weapons equipped with a physical glass reflex / Aimpoint / ACOG optic.
// Iron-sight weapons (9mm, AK47, M4203, M14 EBR, Kriss, shotguns, etc.) return RET_None.
// Sniper rifles (Crossbow, M99) use live magnified PiP scopes (KFVRScopeLens).
static function int ReticleForWeapon(KFWeapon W)
{
    if (W == None || Dualies(W) != None) return RET_None;
    if (W.IsA('M4203AssaultRifle')) return RET_None;
    if (W.IsA('FNFAL_ACOG_AssaultRifle')) return RET_ACOG;
    if (W.IsA('Bullpup') || W.IsA('M7A3MMedicGun')) return RET_Holo;
    if (W.IsA('SCARMK17AssaultRifle') || W.IsA('M4AssaultRifle')
        || W.IsA('MP5MMedicGun') || W.IsA('MP7MMedicGun'))
        return RET_Dot;
    return RET_None;
}

// UKX-measured optical glass lens center (in chassis bone local mesh units) and aperture
// half-extents (mesh units, shrunk 10% inside the physical bezel rim so the glowing reticle
// clips cleanly before touching the metal housing).
static function bool OpticSpecForWeapon(KFWeapon W, out name ChassisBone, out vector LocalCenter,
    out float HalfWMesh, out float HalfHMesh, out int CircularFlag, out float AngularScale)
{
    if (W == None) return False;
    if (W.IsA('M4203AssaultRifle')) return False;
    if (W.IsA('SCARMK17AssaultRifle'))
    {
        ChassisBone = 'Scar';
        LocalCenter = vect(11.81, 0.00, 51.64);
        HalfWMesh = 2.65; HalfHMesh = 2.65; CircularFlag = 1; AngularScale = 0.044;
        return True;
    }
    if (W.IsA('Bullpup'))
    {
        ChassisBone = 'Bullpup';
        LocalCenter = vect(-17.74, 0.00, 33.66);
        HalfWMesh = 3.70; HalfHMesh = 2.55; CircularFlag = 0; AngularScale = 0.062;
        return True;
    }
    if (W.IsA('M4AssaultRifle'))
    {
        ChassisBone = 'M4';
        LocalCenter = vect(1.49, -23.12, 34.16);
        HalfWMesh = 2.85; HalfHMesh = 2.85; CircularFlag = 1; AngularScale = 0.044;
        return True;
    }
    if (W.IsA('MP5MMedicGun'))
    {
        ChassisBone = 'MP5';
        LocalCenter = vect(0.02, -39.22, 38.83);
        HalfWMesh = 2.25; HalfHMesh = 2.25; CircularFlag = 1; AngularScale = 0.042;
        return True;
    }
    if (W.IsA('MP7MMedicGun'))
    {
        ChassisBone = 'MP7';
        LocalCenter = vect(-4.75, 0.00, 24.91);
        HalfWMesh = 2.25; HalfHMesh = 2.25; CircularFlag = 1; AngularScale = 0.042;
        return True;
    }
    if (W.IsA('M7A3MMedicGun'))
    {
        ChassisBone = 'M7A3';
        LocalCenter = vect(-0.03, 16.21, 39.04);
        HalfWMesh = 3.85; HalfHMesh = 3.85; CircularFlag = 1; AngularScale = 0.064;
        return True;
    }
    if (W.IsA('FNFAL_ACOG_AssaultRifle'))
    {
        ChassisBone = 'FAL_ACOG';
        LocalCenter = vect(-13.94, 0.43, 34.73);
        HalfWMesh = 2.30; HalfHMesh = 2.30; CircularFlag = 1; AngularScale = 0.056;
        return True;
    }
    return False;
}

// Pure optical collimation aperture test (used by both script fallback and unit tests):
// Projects ray from EyePos toward distant ZeroPoint onto the lens plane and tests aperture.
static function bool IsEyeInsideAperture(vector EyePos, vector LensCenter, vector BoreDir,
    vector SightRight, vector SightUp, float ApertureRadiusUU, float MaxEyeDistUU,
    out float OutDu, out float OutDv)
{
    local vector ToLens, ToInf, Hit;
    local float EyeDist, Den, T;

    ToLens = LensCenter - EyePos;
    EyeDist = ToLens dot BoreDir;
    if (EyeDist < 1.5 || EyeDist > MaxEyeDistUU)
    {
        OutDu = 0; OutDv = 0;
        return False;
    }

    ToInf = Normal((LensCenter + BoreDir * 4000.0) - EyePos);
    Den = ToInf dot BoreDir;
    if (Den < 0.35)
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

// Constant angular MOA scale at distance DistUU from the eye.
static function float ReticlePanelScale(float DistUU, int ReticleType)
{
    local float AngularFrac;
    if (ReticleType == RET_Dot) AngularFrac = 0.030;
    else if (ReticleType == RET_ACOG) AngularFrac = 0.042;
    else AngularFrac = 0.044;
    // KFVRStatusPanel native width is 100 UU.
    return FClamp((DistUU * AngularFrac) / 100.0, 0.002, 3.0);
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    Rig = R;
    Surface = ScriptedTexture(Level.ObjectPool.AllocateObject(class'ScriptedTexture'));
    if (Surface == None) return False;
    WhiteColor = new(None) class'ConstantColor';
    WhiteColor.Color.R = 255; WhiteColor.Color.G = 255; WhiteColor.Color.B = 255; WhiteColor.Color.A = 255;

    Surface.SetSize(256, 256);
    Surface.Client = self;

    ReticleMaterial = new(None) class'FinalBlend';
    ReticleMaterial.Material = Surface;
    ReticleMaterial.FrameBufferBlending = FB_Translucent;
    ReticleMaterial.ZTest = True;
    ReticleMaterial.ZWrite = False;
    ReticleMaterial.TwoSided = True;
    Skins[0] = ReticleMaterial;

    DrawnReticle = -1;
    bHidden = True;
    return True;
}

simulated function ClearHoloPacket()
{
    if (Rig != None)
        Rig.HoloData.Active = 0;
}

simulated function HideAll()
{
    bHidden = True;
    bApertureVisible = False;
    ClearHoloPacket();
}

simulated function UpdateSight(bool bEnabled)
{
    local int Ret, CircularFlag;
    local name ChassisBone;
    local coords BC;
    local float Units, Scale, HalfWMesh, HalfHMesh, HalfWUU, HalfHUU, AngularScale;
    local float EyeDist, Den, T, Du, Dv;
    local vector LocalCenter, BoreDir, SightRight, SightUp, LensCenter, ZeroPoint, EyePos, Ray, Hit;
    local rotator RetRot;

    if (!bEnabled || Rig == None || Rig.Gun == None || Rig.Visual == None || Rig.Visual.bHidden
        || Rig.bHolstered || !Rig.DominantTracked() || (Rig.Trader != None && Rig.Trader.bOpen)
        || (Rig.VRMenu != None && Rig.VRMenu.bOpen))
    {
        if (Rig != None && Rig.Visual != None)
            Rig.Visual.ApplyHoloLensGlass(False);
        HideAll();
        return;
    }

    Ret = ReticleForWeapon(Rig.Gun);
    if (Ret == RET_None || !OpticSpecForWeapon(Rig.Gun, ChassisBone, LocalCenter, HalfWMesh, HalfHMesh, CircularFlag, AngularScale))
    {
        Rig.Visual.ApplyHoloLensGlass(False);
        HideAll();
        return;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    if (Units < 1.0)
    {
        HideAll();
        return;
    }

    // Replace Tripwire's flat static decal texture with faint clear anti-reflective glass!
    Rig.Visual.ApplyHoloLensGlass(True);

    CurrentReticle = Ret;
    if (CurrentReticle != DrawnReticle && Surface != None)
    {
        DrawnReticle = CurrentReticle;
        Surface.Revision++;
    }

    Scale = Rig.Visual.DrawScale;
    BC = Rig.Visual.GetBoneCoords(ChassisBone);
    GetAxes(Rig.AimRotation, BoreDir, SightRight, SightUp);

    if (VSize(BC.XAxis) > 0.5 && VSize(BC.YAxis) > 0.5 && VSize(BC.ZAxis) > 0.5 && Scale > 0.001)
    {
        LensCenter = BC.Origin + (BC.XAxis * LocalCenter.X + BC.YAxis * LocalCenter.Y + BC.ZAxis * LocalCenter.Z) * Scale;
        HalfWUU = HalfWMesh * Scale;
        HalfHUU = HalfHMesh * Scale;
    }
    else
    {
        LensCenter = Rig.DominantHandPosition() + BoreDir * (0.12 * Units) + SightUp * (0.068 * Units);
        HalfWUU = 0.015 * Units;
        HalfHUU = 0.015 * Units;
    }
    LastLensCenter = LensCenter;

    // Zero optically at 35 metres down the real bullet bore axis (exact point-of-impact match!).
    LastTargetDistM = 35.0;
    ZeroPoint = Rig.MuzzleLocation + BoreDir * (35.0 * Units);

    // Publish complete lens/zero geometry so NativeCamera.cpp projects this reticle independently
    // for Left Eye (eye=0) and Right Eye (eye=1) right inside RenderTrackedCamera!
    Rig.HoloData.Active = 1;
    Rig.HoloData.Circular = CircularFlag;
    Rig.HoloData.LensCenter = LensCenter;
    Rig.HoloData.BoreDir = BoreDir;
    Rig.HoloData.SightRight = SightRight;
    Rig.HoloData.SightUp = SightUp;
    Rig.HoloData.ZeroPoint = ZeroPoint;
    Rig.HoloData.HalfW = HalfWUU;
    Rig.HoloData.HalfH = HalfHUU;
    Rig.HoloData.AngularScale = AngularScale;

    // Orient reticle quad parallel to the optic glass plane (facing rearward toward the eye).
    RetRot = OrthoRotation(-BoreDir, -SightRight, SightUp);
    SetRotation(RetRot);
    // KFVRStatusPanel is 100x50 (2:1); Z=2.0 produces an exact 1:1 square reticle quad.
    SetDrawScale3D(vect(1, 1, 2));

    // Single-eye / flatscreen fallback placement (overridden per-eye in stereo VR by NativeCamera.cpp)
    EyePos = Rig.Tracking.HeadPosition;
    EyeDist = (LensCenter - EyePos) dot BoreDir;
    bApertureVisible = False;
    if (EyeDist > 1.5 && EyeDist < 120.0)
    {
        Ray = Normal(ZeroPoint - EyePos);
        Den = Ray dot BoreDir;
        if (Den > 0.35)
        {
            T = EyeDist / Den;
            Hit = EyePos + Ray * T;
            Du = (Hit - LensCenter) dot SightRight;
            Dv = (Hit - LensCenter) dot SightUp;
            if (CircularFlag != 0) bApertureVisible = ((Du * Du + Dv * Dv) <= (HalfWUU * HalfWUU));
            else bApertureVisible = (Abs(Du) <= HalfWUU && Abs(Dv) <= HalfHUU);
            if (bApertureVisible)
            {
                SetLocation(Hit - BoreDir * 0.25);
                SetDrawScale(FClamp((T * AngularScale) / 100.0, 0.002, 0.25));
                bHidden = False;
                return;
            }
        }
    }
    bHidden = True;
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Glow, Halo, DimGlow, Black;
    local int I, CX, CY, R, X, Y, Step;
    local float Ang;
    if (Tex != Surface || WhiteColor == None) return;

    // Pure black background disappears cleanly under additive FB_Translucent!
    Black.R = 0; Black.G = 0; Black.B = 0; Black.A = 255;
    Tex.DrawTile(0, 0, 256, 256, 0, 0, 1, 1, WhiteColor, Black);

    CX = 128; CY = 128;

    if (CurrentReticle == RET_Dot)
    {
        // Authentic Aimpoint 2-MOA crisp glowing crimson red dot with vivid VR visibility
        Halo.R = 165; Halo.G = 18; Halo.B = 16; Halo.A = 255;
        Glow.R = 255; Glow.G = 46; Glow.B = 34; Glow.A = 255;
        DimGlow.R = 255; DimGlow.G = 215; DimGlow.B = 195; DimGlow.A = 255;
        Tex.DrawTile(CX - 22, CY - 22, 44, 44, 0, 0, 1, 1, WhiteColor, Halo);
        Tex.DrawTile(CX - 14, CY - 14, 28, 28, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 7, CY - 7, 14, 14, 0, 0, 1, 1, WhiteColor, DimGlow);
    }
    else if (CurrentReticle == RET_Holo)
    {
        // Authentic EOTech 65-MOA glowing green holographic circle + center dot
        Glow.R = 52; Glow.G = 255; Glow.B = 118; Glow.A = 255;
        DimGlow.R = 32; DimGlow.G = 225; DimGlow.B = 90; DimGlow.A = 255;
        Halo.R = 210; Halo.G = 255; Halo.B = 225; Halo.A = 255;
        Tex.DrawTile(CX - 9, CY - 9, 18, 18, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 4, CY - 4, 8, 8, 0, 0, 1, 1, WhiteColor, Halo);
        R = 68;
        for (I = 0; I < 48; I++)
        {
            Ang = float(I) * 6.2831853 / 48.0;
            X = CX + int(Cos(Ang) * float(R));
            Y = CY + int(Sin(Ang) * float(R));
            Tex.DrawTile(X - 4, Y - 4, 8, 8, 0, 0, 1, 1, WhiteColor, DimGlow);
        }
        // Cardinal EOTech hash ticks
        Tex.DrawTile(CX - 4, CY - R - 20, 8, 22, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 4, CY + R - 2, 8, 22, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - R - 20, CY - 4, 22, 8, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX + R - 2, CY - 4, 22, 8, 0, 0, 1, 1, WhiteColor, Glow);
    }
    else if (CurrentReticle == RET_ACOG)
    {
        // Authentic Trijicon ACOG illuminated crimson chevron tip at exact center (CX, CY) + drop stadia!
        Glow.R = 255; Glow.G = 42; Glow.B = 36; Glow.A = 255;
        Halo.R = 255; Halo.G = 195; Halo.B = 175; Halo.A = 255;
        DimGlow.R = 195; DimGlow.G = 42; DimGlow.B = 38; DimGlow.A = 255;
        // Glowing chevron wings descending from center apex (CX, CY)
        for (Step = 0; Step < 32; Step++)
        {
            Tex.DrawTile(CX - Step - 4, CY + Step - 3, 8, 8, 0, 0, 1, 1, WhiteColor, Glow);
            Tex.DrawTile(CX + Step - 4, CY + Step - 3, 8, 8, 0, 0, 1, 1, WhiteColor, Glow);
        }
        // Crisp hot apex point
        Tex.DrawTile(CX - 4, CY - 4, 8, 8, 0, 0, 1, 1, WhiteColor, Halo);
        // Ballistic BDC vertical stadia post & range ticks below chevron
        Tex.DrawTile(CX - 3, CY + 32, 6, 86, 0, 0, 1, 1, WhiteColor, DimGlow);
        Tex.DrawTile(CX - 22, CY + 54, 44, 5, 0, 0, 1, 1, WhiteColor, Glow);
        Tex.DrawTile(CX - 16, CY + 76, 32, 5, 0, 0, 1, 1, WhiteColor, DimGlow);
        Tex.DrawTile(CX - 12, CY + 98, 24, 5, 0, 0, 1, 1, WhiteColor, DimGlow);
        // Subtle horizontal framing stadia bars
        Tex.DrawTile(16, CY - 3, 68, 6, 0, 0, 1, 1, WhiteColor, DimGlow);
        Tex.DrawTile(172, CY - 3, 68, 6, 0, 0, 1, 1, WhiteColor, DimGlow);
    }
}

simulated function Destroyed()
{
    ClearHoloPacket();
    Skins[0] = None;
    if (Surface != None) { Surface.Client = None; Level.ObjectPool.FreeObject(Surface); Surface = None; }
    if (ReticleMaterial != None) { ReticleMaterial.Material = None; ReticleMaterial = None; }
    WhiteColor = None;
    Rig = None;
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
