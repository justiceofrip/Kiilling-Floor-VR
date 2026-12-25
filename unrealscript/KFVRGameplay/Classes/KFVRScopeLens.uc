// True 3D Magnified Picture-in-Picture (PiP) VR Scope Renderer for scoped KF1 rifles
// (Crossbow, M99 AMR). Binds a live 256x256 ScriptedTexture using UE2's native
// DrawPortal directly onto the weapon mesh's real 3D ocular lens material slot
// (lenseMaterialID), rendering magnified 3D optics + crisp crosshair only while the
// player brings the scope near their eye (zero GPU overhead when lowered).
class KFVRScopeLens extends Info;

var KFVRWeaponRig Rig;
var KFVRWeaponVisual BoundVisual;
var KFWeapon BoundGun;
var ScriptedTexture ScopeTex;
var FinalBlend ScopeMat, ScopeBrightMat;
var Combiner ScopeBrightCombiner;
var ConstantColor InkWhite;
var Material SavedLensMat;
var int BoundSlot;
var int PortalFOV;
var bool bPortalActive, bIsCrossbow, bSmoothRotInit, bUsingBrightMat;
var vector PortalLoc;
var rotator PortalRot, SmoothedScopeRot;

static function int ScopeLensSlotFor(KFWeapon W)
{
    if (Crossbow(W) != None) return Crossbow(W).lenseMaterialID;
    if (M99SniperRifle(W) != None) return M99SniperRifle(W).lenseMaterialID;
    return -1;
}

static function int ScopeFovFor(KFWeapon W)
{
    // A ~3.5cm physical 3D ocular lens held ~15cm from the eye spans ~12-13 deg of VR FOV;
    // magnification = lens_angular_width / PortalFOV (3 deg -> ~4x Crossbow, 2 deg -> ~6x M99).
    if (Crossbow(W) != None) return 3;
    if (M99SniperRifle(W) != None) return 2;
    return 0;
}

static function bool IsEyeNearScope(vector HeadPos, vector ScopePos, vector BoreDir, float Units)
{
    local vector ToScope;
    local float DistM, AheadM, LatM;
    if (Units < 1.0) return False;
    ToScope = ScopePos - HeadPos;
    DistM = VSize(ToScope) / Units;
    if (DistM < 0.04 || DistM > 0.68) return False;
    AheadM = (ToScope dot BoreDir) / Units;
    if (AheadM < 0.02 || AheadM > 0.62) return False;
    LatM = VSize(ToScope - BoreDir * (ToScope dot BoreDir)) / Units;
    return LatM < 0.24;
}

// Adaptive angular low-pass filter for scoped VR aiming: strongly damps fine hand tremor (< 2 deg)
// while tracking deliberate large target sweeps (> 6 deg) with minimal lag.
static function rotator SmoothScopeAim(rotator PrevRot, rotator TargetRot, float Delta)
{
    local int dP, dY, dR;
    local float DegDiff, Alpha, T;
    if (Delta <= 0.0) Delta = 0.011;
    dP = class'KFVRBodyIKMath'.static.NormalizeAngle(TargetRot.Pitch - PrevRot.Pitch);
    dY = class'KFVRBodyIKMath'.static.NormalizeAngle(TargetRot.Yaw - PrevRot.Yaw);
    dR = class'KFVRBodyIKMath'.static.NormalizeAngle(TargetRot.Roll - PrevRot.Roll);
    DegDiff = Sqrt(float(dP) * float(dP) + float(dY) * float(dY)) * (360.0 / 65536.0);
    T = FClamp((DegDiff - 1.2) / 5.5, 0.0, 1.0);
    Alpha = FClamp(Delta * (4.2 + T * 13.8), 0.04, 0.72);
    return class'KFVRBodyIKMath'.static.LerpRotator(PrevRot, TargetRot, Alpha);
}

function color MakeColor(byte R, byte G, byte B, optional byte A)
{
    local color C;
    C.R = R; C.G = G; C.B = B;
    if (A == 0) C.A = 255; else C.A = A;
    return C;
}

function bool EnsureResources()
{
    if (Level.NetMode == NM_DedicatedServer || Level.ObjectPool == None) return False;
    if (ScopeTex == None)
    {
        ScopeTex = ScriptedTexture(Level.ObjectPool.AllocateObject(class'ScriptedTexture'));
        if (ScopeTex == None) return False;
        ScopeTex.SetSize(512, 512);
        ScopeTex.Client = self;
    }
    if (InkWhite == None)
    {
        InkWhite = new(None) class'ConstantColor';
        InkWhite.Color = MakeColor(255, 255, 255, 255);
    }
    if (ScopeMat == None)
    {
        ScopeMat = new(None) class'FinalBlend';
        ScopeMat.Material = ScopeTex;
        ScopeMat.FrameBufferBlending = FB_Overwrite;
        ScopeMat.ZTest = True;
        ScopeMat.ZWrite = True;
        ScopeMat.TwoSided = False;
    }
    if (ScopeBrightCombiner == None)
    {
        // Hardware 2x brightness Combiner (ScopeTex + ScopeTex) for clear dark-map visibility
        // when flashlight is active through PiP scopes!
        ScopeBrightCombiner = new(None) class'Combiner';
        ScopeBrightCombiner.CombineOperation = CO_Add;
        ScopeBrightCombiner.AlphaOperation = AO_Use_Alpha_From_Material1;
        ScopeBrightCombiner.Material1 = ScopeTex;
        ScopeBrightCombiner.Material2 = ScopeTex;
    }
    if (ScopeBrightMat == None)
    {
        ScopeBrightMat = new(None) class'FinalBlend';
        ScopeBrightMat.Material = ScopeBrightCombiner;
        ScopeBrightMat.FrameBufferBlending = FB_Overwrite;
        ScopeBrightMat.ZTest = True;
        ScopeBrightMat.ZWrite = True;
        ScopeBrightMat.TwoSided = False;
    }
    return True;
}

function UnbindCurrent()
{
    if (BoundVisual != None && !BoundVisual.bDeleteMe && BoundSlot >= 0 && BoundSlot < BoundVisual.Skins.Length && SavedLensMat != None)
        BoundVisual.Skins[BoundSlot] = SavedLensMat;
    BoundVisual = None;
    BoundGun = None;
    SavedLensMat = None;
    BoundSlot = -1;
    bPortalActive = False;
    bSmoothRotInit = False;
    bUsingBrightMat = False;
}

function UpdateScope(KFVRWeaponRig R, optional float RealDelta)
{
    local int Slot;
    local float Units;
    local vector BoreDir, ScopeRight, ScopeUp, ScopePos;
    local bool bNear, bWantBright;

    Rig = R;
    if (R == None || R.PC == None || R.PC.Pawn == None || R.Gun == None || R.Visual == None
        || R.Visual.bHidden || R.bHolstered || !R.bTracking || !R.DominantTracked()
        || (R.Trader != None && R.Trader.bOpen) || (R.VRMenu != None && R.VRMenu.bOpen))
    {
        bPortalActive = False;
        bSmoothRotInit = False;
        return;
    }

    Slot = ScopeLensSlotFor(R.Gun);
    if (Slot < 0)
    {
        if (BoundVisual != None) UnbindCurrent();
        return;
    }

    if (!EnsureResources()) return;

    if (BoundVisual != R.Visual || BoundGun != R.Gun || BoundSlot != Slot)
    {
        UnbindCurrent();
        BoundVisual = R.Visual;
        BoundGun = R.Gun;
        BoundSlot = Slot;
        bIsCrossbow = (Crossbow(R.Gun) != None);
        PortalFOV = ScopeFovFor(R.Gun);
        if (BoundVisual.Skins.Length <= Slot) BoundVisual.Skins.Length = Slot + 1;
        SavedLensMat = BoundVisual.Skins[Slot];
        BoundVisual.Skins[Slot] = ScopeMat;
        bUsingBrightMat = False;
        ScopeTex.Revision++;
    }

    Units = R.Tracking.UnitsPerMetre;
    GetAxes(R.AimRotation, BoreDir, ScopeRight, ScopeUp);
    ScopePos = R.DominantHandPosition() + BoreDir * (0.12 * Units) + ScopeUp * (0.075 * Units);
    bNear = IsEyeNearScope(R.Tracking.HeadPosition, ScopePos, BoreDir, Units);

    if (bNear)
    {
        // Optional adaptive scope view smoothing: removes fine VR hand tremor while keeping big swings crisp!
        if (R.bCfgScopeSmoothing)
        {
            if (!bSmoothRotInit) { SmoothedScopeRot = R.AimRotation; bSmoothRotInit = True; }
            else SmoothedScopeRot = SmoothScopeAim(SmoothedScopeRot, R.AimRotation, RealDelta);
            PortalRot = SmoothedScopeRot;
            // Sync AimRotation with the smoothed crosshair so bullets land exactly where the reticle points!
            R.AimRotation = SmoothedScopeRot;
            GetAxes(SmoothedScopeRot, BoreDir, ScopeRight, ScopeUp);
        }
        else
        {
            PortalRot = R.AimRotation;
            bSmoothRotInit = False;
        }
        // Place portal camera cleanly past the muzzle tip along exact VR AimRotation so the rifle never occludes its own lens!
        PortalLoc = R.MuzzleLocation + BoreDir * (0.08 * Units);
        bPortalActive = True;

        // When flashlight is active while scoping, switch to the 2x brightened low-light scope combiner
        // (alongside extending KFVRFlashlight range to 55m) so dark maps stay clearly legible through PiP scopes!
        bWantBright = R.bFlashlightOn && ScopeBrightMat != None;
        if (bWantBright != bUsingBrightMat)
        {
            bUsingBrightMat = bWantBright;
            if (bUsingBrightMat) BoundVisual.Skins[BoundSlot] = ScopeBrightMat;
            else BoundVisual.Skins[BoundSlot] = ScopeMat;
        }
        ScopeTex.Revision++;
    }
    else
    {
        bSmoothRotInit = False;
        if (bUsingBrightMat)
        {
            bUsingBrightMat = False;
            BoundVisual.Skins[BoundSlot] = ScopeMat;
        }
        if (bPortalActive)
        {
            bPortalActive = False;
            ScopeTex.Revision++;
        }
    }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Black, CrossCol, RedDot, GlassBg;
    local int I, CX, CY, EdgeW;
    if (Tex != ScopeTex || InkWhite == None) return;

    Black = MakeColor(6, 7, 9, 255);
    CrossCol = MakeColor(14, 16, 18, 255);
    RedDot = MakeColor(255, 42, 36, 255);
    GlassBg = MakeColor(16, 24, 28, 255);

    if (bPortalActive && Rig != None && Rig.PC != None && Rig.PC.Pawn != None && PortalFOV > 0)
    {
        Tex.DrawPortal(0, 0, 512, 512, Rig.PC.Pawn, PortalLoc, PortalRot, PortalFOV, True);
    }
    else
    {
        Tex.DrawTile(0, 0, 512, 512, 0, 0, 1, 1, InkWhite, GlassBg);
    }

    CX = 256; CY = 256;

    // Thick outer sniper duplex bars + fine center crosshair
    Tex.DrawTile(0, CY - 5, 112, 10, 0, 0, 1, 1, InkWhite, Black);
    Tex.DrawTile(400, CY - 5, 112, 10, 0, 0, 1, 1, InkWhite, Black);
    Tex.DrawTile(CX - 5, 0, 10, 112, 0, 0, 1, 1, InkWhite, Black);
    Tex.DrawTile(CX - 5, 400, 10, 112, 0, 0, 1, 1, InkWhite, Black);

    Tex.DrawTile(112, CY - 1, 288, 2, 0, 0, 1, 1, InkWhite, CrossCol);
    Tex.DrawTile(CX - 1, 112, 2, 288, 0, 0, 1, 1, InkWhite, CrossCol);

    if (bIsCrossbow)
    {
        // Crossbow ballistic drop stadia ladder below center
        Tex.DrawTile(CX - 32, CY + 44, 64, 3, 0, 0, 1, 1, InkWhite, Black);
        Tex.DrawTile(CX - 24, CY + 88, 48, 3, 0, 0, 1, 1, InkWhite, Black);
        Tex.DrawTile(CX - 16, CY + 132, 32, 3, 0, 0, 1, 1, InkWhite, Black);
    }
    else
    {
        // M99 AMR precision mil-dot ticks along all 4 axes
        for (I = 1; I <= 3; I++)
        {
            Tex.DrawTile(CX - 10, CY + I * 40 - 1, 20, 3, 0, 0, 1, 1, InkWhite, Black);
            Tex.DrawTile(CX - 10, CY - I * 40 - 1, 20, 3, 0, 0, 1, 1, InkWhite, Black);
            Tex.DrawTile(CX + I * 40 - 1, CY - 10, 3, 20, 0, 0, 1, 1, InkWhite, Black);
            Tex.DrawTile(CX - I * 40 - 1, CY - 10, 3, 20, 0, 0, 1, 1, InkWhite, Black);
        }
    }

    // Crisp glowing crimson center aim dot (visible even in dark KF1 maps!)
    Tex.DrawTile(CX - 3, CY - 3, 7, 7, 0, 0, 1, 1, InkWhite, RedDot);

    // Subtle circular ocular shadow bezel around corners
    for (I = 0; I < 40; I++)
    {
        EdgeW = 56 - I;
        if (EdgeW > 0)
        {
            Tex.DrawTile(0, I * 2, EdgeW, 2, 0, 0, 1, 1, InkWhite, Black);
            Tex.DrawTile(512 - EdgeW, I * 2, EdgeW, 2, 0, 0, 1, 1, InkWhite, Black);
            Tex.DrawTile(0, 510 - I * 2, EdgeW, 2, 0, 0, 1, 1, InkWhite, Black);
            Tex.DrawTile(512 - EdgeW, 510 - I * 2, EdgeW, 2, 0, 0, 1, 1, InkWhite, Black);
        }
    }
}

simulated function Destroyed()
{
    UnbindCurrent();
    if (ScopeTex != None) { ScopeTex.Client = None; Level.ObjectPool.FreeObject(ScopeTex); ScopeTex = None; }
    if (ScopeMat != None) { ScopeMat.Material = None; ScopeMat = None; }
    if (ScopeBrightMat != None) { ScopeBrightMat.Material = None; ScopeBrightMat = None; }
    if (ScopeBrightCombiner != None) { ScopeBrightCombiner.Material1 = None; ScopeBrightCombiner.Material2 = None; ScopeBrightCombiner = None; }
    InkWhite = None;
    Super.Destroyed();
}

defaultproperties
{
    BoundSlot=-1
    RemoteRole=ROLE_None
}
