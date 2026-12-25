// Native-world tactile Wrist PDA. Tilting your left palm toward your eyes shows
// vitals, Wave/Zeds/Trader/Boss status, ammo, a 3D Trader waypoint beacon, and
// 5 physical right-finger-pokable quick buttons (MENU, PERK, DOSH, LITE, 3RD).
class KFVRStatusDisplay extends Actor;
#exec STATICMESH IMPORT NAME=KFVRStatusPanel FILE=Models\KFVRStatusPanel.lwo

var KFVRWeaponRig Rig;
var ScriptedTexture Surface;
var ConstantColor White;
var FinalBlend PanelMaterial;
var Font TextFont, TitleFont, KFBodyFont, SmallFont, TinyFont;
var KFWeapon DisplayedGun;
var int DisplayedHealth, DisplayedArmor, DisplayedLoaded, DisplayedSpare, DisplayedLeft, DisplayedRight, DisplayedCashAmount;
var int DisplayedWeight, DisplayedMaxWeight;
var int TextureUpdates, RenderCalls;
var Texture KFBorderTex, KFThinBorderTex;
var bool bDual, bMelee, bBossActive, bTraderOpenNow, bHasTraderTarget;
var float HealthFraction, ArmorFraction, BossFraction, AttachmentError;
var vector ExpectedPosition;
var bool bWristRequested;
var float WristRevealTime, PalmFacing, HeadDistanceMetres, HeightFromHeadMetres;
var float DisplayWidthMetres;
var string WeaponLine, VitalLine, WaveLine, AmmoLine, ActionLine, TraderLine, PreviousText;

// Physical 3D tactical PDA casing & wrist cuff mounted onto the forearm
var KFVRHoloFrame PdaChassis, PdaStrap;
var ConstantColor ChassisColor, StrapColor;

// 3D floating Trader direction arrow between waves
var KFVRTraderArrow TraderArrow;

// 5 tactile finger-poke + dominant-laser wrist PDA buttons: 0=MENU, 1=PERK, 2=DOSH, 3=LITE, 4=RIG
var int HoverPad, LastHoverPad;
var bool bPokeLatched, bLaserHoverPad, bLaserTrigArmed, bLaserTrigPrev;
var float WristCursorU, WristCursorV;
var KFVRHoloFrame WristPointerBeam;
var ConstantColor WristBeamColor;
var FinalBlend WristBeamMat;
var int PerkIndex;

simulated function bool Initialize(KFVRWeaponRig R)
{
    Rig = R;
    TitleFont = Font(DynamicLoadObject("ROFontsTwo.ROArial24DS", class'Font', True));
    KFBodyFont = Font(DynamicLoadObject("ROFonts.ROBtsrmVr18", class'Font', True));
    TextFont = Font(DynamicLoadObject("ROFonts.ROBtsrmVr14", class'Font', True));
    SmallFont = Font(DynamicLoadObject("ROFonts.ROBtsrmVr12", class'Font', True));
    TinyFont = Font(DynamicLoadObject("ROFonts.ROBtsrmVr9", class'Font', True));
    if (TextFont == None) TextFont = class'HUDKillingFloor'.static.LoadMenuFontStatic(1);
    if (TextFont == None) TextFont = class'HUDKillingFloor'.static.LoadMenuFontStatic(0);
    if (TextFont == None) TextFont = class'HUDKillingFloor'.static.LoadSmallFontStatic(0);
    if (TextFont == None) return False;
    if (TitleFont == None) TitleFont = TextFont;
    if (KFBodyFont == None) KFBodyFont = TextFont;
    if (SmallFont == None) SmallFont = TextFont;
    if (TinyFont == None) TinyFont = SmallFont;
    Surface = ScriptedTexture(Level.ObjectPool.AllocateObject(class'ScriptedTexture'));
    if (Surface == None) return False;
    White = new(None) class'ConstantColor'; White.Color = MakeColor(255, 255, 255);
    Surface.SetSize(512, 256); Surface.Client = self;
    PanelMaterial = new(None) class'FinalBlend'; PanelMaterial.Material = Surface;
    PanelMaterial.FrameBufferBlending = FB_Overwrite; PanelMaterial.ZTest = True;
    PanelMaterial.ZWrite = True; PanelMaterial.TwoSided = True; Skins[0] = PanelMaterial;
    KFBorderTex = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Thick_border", class'Texture', True));
    KFThinBorderTex = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Thin_border", class'Texture', True));
    // Physical tactical PDA bezel, forearm strap & wrist laser beam (only on the wrist PDA instance).
    if (Class == class'KFVRStatusDisplay')
    {
        ChassisColor = new(None) class'ConstantColor';
        ChassisColor.Color = MakeColor(22, 26, 32);
        StrapColor = new(None) class'ConstantColor';
        StrapColor.Color = MakeColor(14, 16, 20);
        PdaChassis = Spawn(class'KFVRHoloFrame', self);
        if (PdaChassis != None) { PdaChassis.Skins[0] = ChassisColor; PdaChassis.bUnlit = False; PdaChassis.AmbientGlow = 20; PdaChassis.bHidden = True; }
        PdaStrap = Spawn(class'KFVRHoloFrame', self);
        if (PdaStrap != None) { PdaStrap.Skins[0] = StrapColor; PdaStrap.bUnlit = False; PdaStrap.AmbientGlow = 14; PdaStrap.bHidden = True; }
        WristBeamColor = new(None) class'ConstantColor';
        WristBeamColor.Color = MakeColor(235, 48, 52);
        WristBeamMat = new(None) class'FinalBlend';
        WristBeamMat.Material = WristBeamColor;
        WristBeamMat.FrameBufferBlending = FB_Translucent;
        WristBeamMat.ZTest = True;
        WristBeamMat.ZWrite = False;
        WristBeamMat.TwoSided = True;
        WristPointerBeam = Spawn(class'KFVRHoloFrame', self);
        if (WristPointerBeam != None) { WristPointerBeam.bUnlit = True; WristPointerBeam.Skins[0] = WristBeamMat; WristPointerBeam.bHidden = True; }
    }
    HoverPad = -1; LastHoverPad = -1; WristCursorU = -1.0; WristCursorV = -1.0;
    return True;
}

simulated function DrawClassicKFPanel(ScriptedTexture Tex, int W, int H, int HeaderH)
{
    local color PanelBg, OuterRed, InnerRed, DarkSteel;
    if (Tex == None || White == None) return;
    PanelBg   = MakeColor(12, 10, 11);
    OuterRed  = MakeColor(178, 22, 26);
    InnerRed  = MakeColor(118, 18, 22);
    DarkSteel = MakeColor(26, 14, 15);

    Tex.DrawTile(0, 0, W, H, 0, 0, 1, 1, White, PanelBg);
    if (KFBorderTex != None)
        Tex.DrawTile(0, 0, W, H, 0, 0, KFBorderTex.USize, KFBorderTex.VSize, KFBorderTex, MakeColor(145, 72, 72));
    // Re-darken the inner reading area while keeping authentic weathered KF1 menu edges
    Tex.DrawTile(16, 16, W - 32, H - 32, 0, 0, 1, 1, White, PanelBg);
    Tex.DrawTile(16, 16, W - 32, HeaderH - 16, 0, 0, 1, 1, White, DarkSteel);

    // Classic Killing Floor 1 double crimson flatscreen frame borders
    Tex.DrawTile(0, 0, W, 8, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(0, H - 8, W, 8, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(0, 0, 8, H, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 8, 0, 8, H, 0, 0, 1, 1, White, OuterRed);

    Tex.DrawTile(14, 14, W - 28, 3, 0, 0, 1, 1, White, InnerRed);
    Tex.DrawTile(14, H - 17, W - 28, 3, 0, 0, 1, 1, White, InnerRed);
    Tex.DrawTile(14, 14, 3, H - 28, 0, 0, 1, 1, White, InnerRed);
    Tex.DrawTile(W - 17, 14, 3, H - 28, 0, 0, 1, 1, White, InnerRed);

    // Header divider bar & corner steel accents
    Tex.DrawTile(14, HeaderH, W - 28, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(18, 18, 52, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(18, 18, 4, 40, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 70, 18, 52, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 22, 18, 4, 40, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(18, H - 22, 52, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(18, H - 58, 4, 40, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 70, H - 22, 52, 4, 0, 0, 1, 1, White, OuterRed);
    Tex.DrawTile(W - 22, H - 58, 4, 40, 0, 0, 1, 1, White, OuterRed);
}

simulated function color MakeColor(byte R, byte G, byte B)
{
    local color C;
    C.R = R; C.G = G; C.B = B; C.A = 255; return C;
}

simulated function Font PickFittingFont(ScriptedTexture Tex, string Text, int MaxW, Font Preferred, out int OutW, out int OutH)
{
    local Font Candidates[5];
    local int I, StartIdx;
    Candidates[0] = TitleFont;
    Candidates[1] = KFBodyFont;
    Candidates[2] = TextFont;
    Candidates[3] = SmallFont;
    Candidates[4] = TinyFont;
    StartIdx = 2;
    if (Preferred == TitleFont) StartIdx = 0;
    else if (Preferred == KFBodyFont) StartIdx = 1;
    else if (Preferred == TextFont) StartIdx = 2;
    else if (Preferred == SmallFont) StartIdx = 3;
    else if (Preferred == TinyFont) StartIdx = 4;
    for (I = StartIdx; I < 5; I++)
    {
        if (Candidates[I] == None) continue;
        Tex.TextSize(Text, Candidates[I], OutW, OutH);
        if (OutW <= MaxW) return Candidates[I];
    }
    for (I = 4; I >= 0; I--)
    {
        if (Candidates[I] != None)
        {
            Tex.TextSize(Text, Candidates[I], OutW, OutH);
            return Candidates[I];
        }
    }
    OutW = 0; OutH = 16;
    return TextFont;
}

simulated function DrawFittedText(ScriptedTexture Tex, int X, int Y, int MaxW, int BoxH, string Text, Font Preferred, color Ink, optional bool bCenter, optional bool bRight)
{
    local Font F;
    local int W, H, DrawX, DrawY;
    local string OutText;
    if (Tex == None || Text == "") return;
    OutText = Text;
    F = PickFittingFont(Tex, OutText, MaxW, Preferred, W, H);
    if (F == None) return;
    while (W > MaxW && Len(OutText) > 4)
    {
        OutText = Left(OutText, Len(OutText) - 2);
        Tex.TextSize(OutText $ "...", F, W, H);
        if (W <= MaxW) { OutText = OutText $ "..."; break; }
    }
    if (bCenter) DrawX = X + Max(0, (MaxW - W) / 2);
    else if (bRight) DrawX = X + Max(0, MaxW - W);
    else DrawX = X;
    DrawY = Y + Max(0, (BoxH - H) / 2);
    Tex.DrawText(DrawX, DrawY, OutText, F, Ink);
}

simulated function HideDisplay()
{
    bHidden = True; bWristRequested = False; WristRevealTime = -1.0; HoverPad = -1; LastHoverPad = -1;
    bPokeLatched = False; bLaserHoverPad = False; WristCursorU = -1.0; WristCursorV = -1.0;
    if (PdaChassis != None) PdaChassis.bHidden = True;
    if (PdaStrap != None) PdaStrap.bHidden = True;
    if (WristPointerBeam != None) WristPointerBeam.bHidden = True;
    if (TraderArrow != None) TraderArrow.bHidden = True;
}

static function class<KFVeterancyTypes> PerkClassAt(int Idx)
{
    Idx = Idx % 7;
    if (Idx < 0) Idx += 7;
    if (Idx == 0) return class'KFVetSharpshooter';
    if (Idx == 1) return class'KFVetCommando';
    if (Idx == 2) return class'KFVetSupportSpec';
    if (Idx == 3) return class'KFVetBerserker';
    if (Idx == 4) return class'KFVetFieldMedic';
    if (Idx == 5) return class'KFVetFirebug';
    return class'KFVetDemolitions';
}

static function string PerkNameAt(int Idx)
{
    Idx = Idx % 7;
    if (Idx < 0) Idx += 7;
    if (Idx == 0) return "SHARPSHOOTER";
    if (Idx == 1) return "COMMANDO";
    if (Idx == 2) return "SUPPORT";
    if (Idx == 3) return "BERSERKER";
    if (Idx == 4) return "FIELD MEDIC";
    if (Idx == 5) return "FIREBUG";
    return "DEMOLITIONS";
}

static function int PerkIndexOf(class<KFVeterancyTypes> Vet)
{
    local int I;
    if (Vet == None) return 0;
    for (I = 0; I < 7; I++)
        if (PerkClassAt(I) == Vet) return I;
    return 0;
}

static function string FormatWaveStatus(bool bInWave, int WaveNum, int FinalWave, int ZedsLeft, int TraderSecs, bool bBoss, int BossPct)
{
    if (bBoss) return "BOSS WAVE   PATRIARCH " $ Clamp(BossPct, 0, 100) $ "%";
    if (!bInWave && TraderSecs > 0) return "TRADER OPEN   " $ TraderSecs $ "s";
    return "WAVE " $ (WaveNum + 1) $ "/" $ Max(1, FinalWave) $ "   ZEDS: " $ Max(0, ZedsLeft);
}

static function string FormatTraderCompass(float RelYawDeg, int DistMetres, bool bOpenNow)
{
    local string Arrow, Prefix;
    while (RelYawDeg > 180.0) RelYawDeg -= 360.0;
    while (RelYawDeg < -180.0) RelYawDeg += 360.0;
    if (Abs(RelYawDeg) <= 30.0) Arrow = "^ AHEAD";
    else if (RelYawDeg > 30.0 && RelYawDeg < 145.0) Arrow = "> RIGHT";
    else if (RelYawDeg < -30.0 && RelYawDeg > -145.0) Arrow = "< LEFT";
    else Arrow = "v BEHIND";
    if (bOpenNow) Prefix = "SHOP OPEN ";
    else Prefix = "NEXT SHOP ";
    return Prefix $ Max(0, DistMetres) $ "m [" $ Arrow $ "]";
}

simulated function ActivatePad(int Pad)
{
    local KFPlayerController KFPC;
    local KFPlayerReplicationInfo KFPRI;
    if (Rig == None || Rig.PC == None) return;
    if (Pad == 0)
    {
        Rig.ToggleVRMenu();
    }
    else if (Pad == 1)
    {
        KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
        if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
            PerkIndex = PerkIndexOf(KFPRI.ClientVeteranSkill);
        PerkIndex = (PerkIndex + 1) % 7;
        KFPC = KFPlayerController(Rig.PC);
        if (KFPC != None) KFPC.SelectVeterancy(PerkClassAt(PerkIndex));
    }
    else if (Pad == 2)
    {
        Rig.ThrowDosh();
    }
    else if (Pad == 3)
    {
        Rig.ToggleFlashlight();
    }
    else if (Pad == 4)
    {
        Rig.ToggleRigEditMode();
    }
    Rig.PulseRight(0.25, 18);
    Rig.PulseLeft(0.18, 14);
}

static function string FormatWeightLine(int CurWeight, int MaxWeight)
{
    return "WT " $ Max(0, CurWeight) $ "/" $ Max(1, MaxWeight);
}

static function bool CanPokeWristPDA(bool bDominantEmpty, float DominantIndexCurl, float FacingDot, float HeadDistM)
{
    return bDominantEmpty && DominantIndexCurl < 0.25 && FacingDot > 0.45 && HeadDistM < 0.72;
}

static function bool CanLaserWristPDA(float FacingDot, float HeadDistM, float RayDistM)
{
    return FacingDot > 0.28 && HeadDistM < 0.88 && RayDistM > 0.03 && RayDistM < 0.92;
}

simulated function UpdateWristLaser(vector FrontAxis, vector RightAxis, vector UpAxis)
{
    local vector Origin, Ray, Hit, BeamFwd, BeamUp, BeamNormal, BeamScale, ToEye;
    local float Units, Den, T, U, V;
    local bool Down;

    bLaserHoverPad = False;
    WristCursorU = -1.0;
    WristCursorV = -1.0;
    if (WristPointerBeam != None) WristPointerBeam.bHidden = True;

    if (bHidden || Rig == None || !Rig.DominantTracked() || HoverPad >= 0)
    {
        bLaserTrigPrev = False;
        return;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    if (Units < 1.0 || PalmFacing <= 0.28 || HeadDistanceMetres >= 0.88)
    {
        bLaserTrigPrev = False;
        return;
    }

    Origin = Rig.DominantHandPosition();
    Ray = vector(Rig.DominantHandRotation());
    Den = Ray dot FrontAxis;
    if (Den >= -0.04) { bLaserTrigPrev = False; return; }
    T = ((Location - Origin) dot FrontAxis) / Den;
    if (!CanLaserWristPDA(PalmFacing, HeadDistanceMetres, T / Units)) { bLaserTrigPrev = False; return; }

    Hit = Origin + Ray * T;
    U = 0.5 - ((Hit - Location) dot RightAxis) / (DisplayWidthMetres * Units);
    V = 0.5 - ((Hit - Location) dot UpAxis) / (DisplayWidthMetres * 0.5 * Units);
    if (U < 0.0 || U > 1.0 || V < 0.0 || V > 1.0)
    {
        bLaserTrigPrev = False;
        return;
    }

    bLaserHoverPad = True;
    WristCursorU = U;
    WristCursorV = V;

    // Render crisp crimson 3D laser from dominant hand straight onto the Wrist PDA!
    if (WristPointerBeam != None && !WristPointerBeam.bDeleteMe && T > 1.0)
    {
        BeamFwd = Normal(Hit - Origin);
        ToEye = Normal(Rig.Tracking.HeadPosition - (Origin + Hit) * 0.5);
        BeamUp = Normal(ToEye cross BeamFwd);
        if (VSize(BeamUp) < 0.1) BeamUp = UpAxis;
        BeamNormal = Normal(BeamFwd cross BeamUp);
        WristPointerBeam.SetLocation((Origin + Hit) * 0.5);
        WristPointerBeam.SetRotation(OrthoRotation(BeamNormal, BeamFwd, BeamUp));
        WristPointerBeam.SetDrawScale(1.0);
        BeamScale.X = 0.0018;
        BeamScale.Y = T / 100.0;
        BeamScale.Z = (0.003 * Units) / 50.0;
        WristPointerBeam.SetDrawScale3D(BeamScale);
        WristPointerBeam.bHidden = False;
    }

    if (V * 256.0 >= 162.0)
        HoverPad = Clamp(int((U * 512.0 - 14.0) / 98.0), 0, 4);

    if (HoverPad != LastHoverPad && HoverPad >= 0)
    {
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.11, 9);
        else Rig.PulseRight(0.11, 9);
    }

    Down = Rig.DominantTrigger() > 0.70;
    if (Rig.DominantTrigger() < 0.25) bLaserTrigArmed = True;
    if (bLaserTrigArmed && Down && !bLaserTrigPrev && HoverPad >= 0)
    {
        bLaserTrigArmed = False;
        Rig.bTriggerArmed = False;
        ActivatePad(HoverPad);
    }
    bLaserTrigPrev = Down;
}

simulated function UpdateWristPoke(vector FrontAxis, vector RightAxis, vector UpAxis)
{
    local int I, Closest;
    local float U, BestD, D, PadX, PadY, PlaneDist, DomIndex;
    local vector PadPos, FingerPos;
    local bool bAllowed;

    HoverPad = -1;
    if (bHidden || Rig == None || !Rig.DominantTracked()) { bPokeLatched = False; return; }
    if (Rig.bCfgLeftHanded) DomIndex = Rig.Tracking.LeftIndex;
    else DomIndex = Rig.Tracking.RightIndex;

    // Require an EMPTY dominant hand with extended pointer finger (prevents any accidental taps during combat/reloads!)
    bAllowed = CanPokeWristPDA(Rig.bHolstered, DomIndex, PalmFacing, HeadDistanceMetres);
    if (!bAllowed)
    {
        bPokeLatched = False;
        return;
    }

    U = Rig.Tracking.UnitsPerMetre;
    // Use the exact dominant index fingertip world bone when available!
    if (!Rig.bCfgLeftHanded && Rig.RightHand != None && !Rig.RightHand.bHidden && VSize(Rig.RightHand.IndexTipWorld) > 1.0)
        FingerPos = Rig.RightHand.IndexTipWorld;
    else if (Rig.bCfgLeftHanded && Rig.LeftHand != None && !Rig.LeftHand.bHidden && VSize(Rig.LeftHand.IndexTipWorld) > 1.0)
        FingerPos = Rig.LeftHand.IndexTipWorld;
    else
        FingerPos = Rig.DominantHandPosition() + vector(Rig.DominantHandRotation()) * (0.095 * U);

    PlaneDist = (FingerPos - Location) dot FrontAxis;
    if (PlaneDist < -0.018 * U || PlaneDist > 0.055 * U)
    {
        if (Abs(PlaneDist) > 0.045 * U || VSize(FingerPos - Location) > 0.11 * U) bPokeLatched = False;
        return;
    }

    BestD = 0.040 * U;
    Closest = -1;

    for (I = 0; I < 5; I++)
    {
        PadX = (0.40 - float(I) * 0.20) * DisplayWidthMetres * U;
        PadY = -0.35 * (DisplayWidthMetres * 0.5) * U;
        PadPos = Location + RightAxis * PadX + UpAxis * PadY;
        D = VSize(FingerPos - PadPos);
        if (D < BestD) { BestD = D; Closest = I; }
    }
    HoverPad = Closest;
    if (Closest < 0)
    {
        if (VSize(FingerPos - Location) > 0.095 * U) bPokeLatched = False;
        return;
    }
    if (!bPokeLatched && PlaneDist < 0.024 * U && BestD < 0.028 * U)
    {
        bPokeLatched = True;
        ActivatePad(Closest);
    }
}

simulated function UpdateWaveAndTraderBeacon(vector UpAxis)
{
    local KFGameReplicationInfo KFGRI;
    local KFMonster M;
    local ShopVolume TargetShop, S;
    local vector ToShop;
    local rotator ShopRot, RefRot;
    local int BossPct, DistM, DeltaYaw;
    local float Units, RelYawDeg, BestDist, D;

    bBossActive = False;
    bTraderOpenNow = False;
    bHasTraderTarget = False;
    BossFraction = 0.0;
    WaveLine = "";
    TraderLine = "";

    Units = 50.0;
    if (Rig != None && Rig.Tracking.UnitsPerMetre >= 1.0) Units = Rig.Tracking.UnitsPerMetre;

    KFGRI = KFGameReplicationInfo(Level.GRI);
    if (KFGRI != None)
    {
        foreach DynamicActors(class'KFMonster', M)
        {
            if (M.Health > 0 && M.IsA('ZombieBoss'))
            {
                bBossActive = True;
                BossFraction = FClamp(float(M.Health) / FMax(1.0, M.HealthMax), 0.0, 1.0);
                BossPct = int(BossFraction * 100.0);
                break;
            }
        }
        TargetShop = KFGRI.CurrentShop;
        bTraderOpenNow = !KFGRI.bWaveInProgress && TargetShop != None;
        WaveLine = FormatWaveStatus(KFGRI.bWaveInProgress, KFGRI.WaveNumber, KFGRI.FinalWave,
            KFGRI.MaxMonsters, KFGRI.TimeToNextWave, bBossActive, BossPct);
    }

    if (TargetShop == None && Rig != None && Rig.PC != None && Rig.PC.Pawn != None)
    {
        BestDist = 999999.0;
        foreach DynamicActors(class'ShopVolume', S)
        {
            if (S.bAlwaysClosed) continue;
            D = VSize(S.Location - Rig.PC.Pawn.Location);
            if (S.bCurrentlyOpen) { TargetShop = S; break; }
            if (D < BestDist) { BestDist = D; TargetShop = S; }
        }
    }

    if (TargetShop != None && Rig != None && Rig.PC != None && Rig.PC.Pawn != None)
    {
        bHasTraderTarget = True;
        ToShop = TargetShop.Location - Rig.PC.Pawn.Location;
        DistM = int(VSize(ToShop) / Units + 0.5);
        ToShop.Z = 0.0;
        if (VSize(ToShop) > 1.0)
        {
            ShopRot = rotator(ToShop);
            RefRot = Rig.GetViewForwardRotation();
            DeltaYaw = Rig.NormalizeYawDelta(ShopRot.Yaw, RefRot.Yaw);
            RelYawDeg = float(DeltaYaw) * (360.0 / 65536.0);
        }
        else RelYawDeg = 0.0;
        TraderLine = FormatTraderCompass(RelYawDeg, DistM, bTraderOpenNow || TargetShop.bCurrentlyOpen);
    }

    // Trader direction & exact distance now live cleanly on the physical Wrist PDA itself;
    // keep the old floating green bar above the left hand permanently hidden.
    if (TraderArrow != None)
    {
        TraderArrow.bHidden = True;
    }
}

simulated function UpdateDisplay()
{
    local vector PX, PY, PZ, Front, Right, Up, ToHead;
    local float Units, Scale;
    local rotator PdaRot;
    local KFVRTrackedDualies D;
    local KFHumanPawn KFP;
    local string Combined;

    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None || Rig.PC.Pawn.Health <= 0 || Surface == None
        || !Rig.bTracking || !Rig.OffhandTracked() || Rig.Tracking.UnitsPerMetre < 1.0
        || Level.TimeSeconds - Rig.LastInputTime > 0.1)
    { HideDisplay(); return; }

    Units = Rig.Tracking.UnitsPerMetre;
    GetAxes(Rig.OffhandRotation(), PX, PY, PZ);

    // Physical wrist-mounted PDA strapped to the inner-top offhand forearm!
    // Text reads cleanly left-to-right when you raise your wrist like a watch.
    if (Rig.bCfgLeftHanded)
    {
        Front = Normal(-PY * 0.78 + PZ * 0.62);
        Right = Normal(PX);
    }
    else
    {
        Front = Normal(PY * 0.78 + PZ * 0.62);
        Right = Normal(-PX);
    }
    Up = Normal(Front cross Right);
    PdaRot = OrthoRotation(Front, Right, Up);

    ExpectedPosition = Rig.OffhandPosition() - PX * (0.095 * Units) + Front * (0.040 * Units);
    Scale = Units * DisplayWidthMetres / 100.0;
    SetLocation(ExpectedPosition);
    SetRotation(PdaRot);
    SetDrawScale(Scale);
    AttachmentError = VSize(Location - ExpectedPosition);

    ToHead = Rig.Tracking.HeadPosition - ExpectedPosition;
    HeadDistanceMetres = VSize(ToHead) / Units;
    HeightFromHeadMetres = (-ToHead.Z) / Units;
    if (VSize(ToHead) > 0.01) PalmFacing = Front dot Normal(ToHead);
    else PalmFacing = 0.0;

    // Physical device stays strapped to your wrist at all times in-game; hides only in menus/trader/death.
    bWristRequested = True;
    bHidden = False;
    if (PdaChassis != None)
    {
        PdaChassis.SetLocation(ExpectedPosition - Front * (0.004 * Units));
        PdaChassis.SetRotation(PdaRot);
        PdaChassis.SetDrawScale(Scale * 1.09);
        PdaChassis.SetDrawScale3D(vect(1.0, 1.0, 1.0));
        PdaChassis.bHidden = False;
    }
    if (PdaStrap != None)
    {
        PdaStrap.SetLocation(ExpectedPosition - Front * (0.022 * Units));
        PdaStrap.SetRotation(PdaRot);
        PdaStrap.SetDrawScale(Scale * 0.52);
        PdaStrap.SetDrawScale3D(vect(1.0, 0.75, 1.65));
        PdaStrap.bHidden = False;
    }

    UpdateWaveAndTraderBeacon(vect(0, 0, 1));

    // Support both physical empty-hand finger pokes AND dominant-hand 3D laser pointer clicking!
    UpdateWristPoke(Front, Right, Up);
    UpdateWristLaser(Front, Right, Up);
    LastHoverPad = HoverPad;

    DisplayedGun = Rig.Gun;
    DisplayedHealth = Max(0, Rig.PC.Pawn.Health);
    DisplayedArmor = Max(0, int(Rig.PC.Pawn.ShieldStrength));
    HealthFraction = FClamp(float(DisplayedHealth) / FMax(1.0, Rig.PC.Pawn.HealthMax), 0.0, 1.0);
    ArmorFraction = FClamp(float(DisplayedArmor) / 100.0, 0.0, 1.0);
    KFP = KFHumanPawn(Rig.PC.Pawn);
    if (KFP != None)
    {
        DisplayedWeight = int(KFP.CurrentWeight);
        DisplayedMaxWeight = Max(1, int(KFP.MaxCarryWeight));
    }
    else
    {
        DisplayedWeight = 0;
        DisplayedMaxWeight = 15;
    }
    if (Rig.PC.PlayerReplicationInfo != None) DisplayedCashAmount = int(Rig.PC.PlayerReplicationInfo.Score);
    else DisplayedCashAmount = 0;
    VitalLine = "HP " $ DisplayedHealth $ "  AR " $ DisplayedArmor $ "  " $ FormatWeightLine(DisplayedWeight, DisplayedMaxWeight) $ "  DOSH " $ DisplayedCashAmount;

    if (DisplayedGun != None)
    {
        DisplayedLoaded = Max(0, DisplayedGun.MagAmmoRemaining);
        DisplayedSpare = Max(0, DisplayedGun.AmmoAmount(0) - DisplayedLoaded);
        WeaponLine = DisplayedGun.ItemName;
        D = KFVRTrackedDualies(DisplayedGun); bDual = Dualies(DisplayedGun) != None; bMelee = KFMeleeGun(DisplayedGun) != None;
        DisplayedLeft = 0; DisplayedRight = DisplayedLoaded;
        if (D != None)
        {
            DisplayedLeft = D.LeftLoaded; DisplayedRight = D.RightLoaded;
            AmmoLine = "L:" $ DisplayedLeft $ " R:" $ DisplayedRight $ " / " $ DisplayedSpare;
        }
        else if (Dualies(DisplayedGun) != None && Rig.GenericDual != None && Rig.GenericDual.Gun == DisplayedGun)
        {
            DisplayedLeft = Rig.GenericDual.LeftLoaded(); DisplayedRight = Rig.GenericDual.RightLoaded();
            DisplayedSpare = Rig.GenericDual.ReserveAmmo();
            AmmoLine = "L:" $ DisplayedLeft $ " R:" $ DisplayedRight $ " / " $ DisplayedSpare;
        }
        else if (KFVRTrackedSyringe(DisplayedGun) != None || KFVRTrackedWelder(DisplayedGun) != None)
            AmmoLine = "CHG " $ int(100 * DisplayedGun.ChargeBar()) $ "%";
        else if (DisplayedGun.Class == class'Frag')
            AmmoLine = "NADES: " $ DisplayedGun.AmmoAmount(0);
        else if (bMelee)
            AmmoLine = "MELEE";
        else
            AmmoLine = DisplayedLoaded $ " / " $ DisplayedSpare;
    }
    else
    {
        DisplayedLoaded = 0; DisplayedSpare = 0; DisplayedLeft = 0; DisplayedRight = 0;
        bDual = False; bMelee = False;
        WeaponLine = "UNARMED";
        AmmoLine = "--";
    }

    if (Rig.bRigEditMode)
        ActionLine = "RIG EDIT: GRAB & DRAG HOLSTERS";
    else if (TraderLine != "")
        ActionLine = TraderLine;
    else if (WaveLine != "")
        ActionLine = WaveLine;
    else if (Rig.bHolstered)
        ActionLine = "HOLSTERED";
    else
        ActionLine = "READY";

    Combined = WeaponLine $ "|" $ VitalLine $ "|" $ AmmoLine $ "|" $ WaveLine $ "|" $ ActionLine $ "|" $ HoverPad $ "|" $ bLaserHoverPad $ "|" $ int(WristCursorU * 128) $ "|" $ int(WristCursorV * 128) $ "|" $ Rig.bHolstered $ "|" $ Rig.bFlashlightOn $ "|" $ Rig.bRigEditMode $ "|" $ bBossActive;
    if (Combined != PreviousText)
    { PreviousText = Combined; Surface.Revision++; TextureUpdates++; }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Ink, HpCol, ArmorCol, GoldCol, WeightCol, BorderRed, PadFill, PadEdge, ShopCol;
    local int I;
    local string Labels[5];
    local bool bButtonsLive;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;
    Ink = MakeColor(238, 242, 246);
    BorderRed = MakeColor(190, 28, 32);
    GoldCol = MakeColor(255, 214, 98);
    WeightCol = MakeColor(236, 186, 110);
    ArmorCol = MakeColor(78, 174, 245);
    HpCol = MakeColor(54, 224, 138);
    if (DisplayedHealth <= 55) HpCol = MakeColor(246, 186, 56);
    if (DisplayedHealth <= 30 || bBossActive) HpCol = MakeColor(242, 58, 54);
    ShopCol = MakeColor(90, 232, 170);
    if (Rig != None && Rig.bRigEditMode) ShopCol = GoldCol;
    bButtonsLive = bLaserHoverPad || (Rig != None && Rig.bHolstered);

    // Classic KF1 crimson-framed wrist PDA screen
    Tex.DrawTile(0, 0, 512, 256, 0, 0, 1, 1, White, MakeColor(12, 10, 12));
    Tex.DrawTile(0, 0, 512, 42, 0, 0, 1, 1, White, MakeColor(24, 12, 14));
    Tex.DrawTile(0, 0, 512, 4, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(0, 0, 6, 256, 0, 0, 1, 1, White, HpCol);
    Tex.DrawTile(508, 0, 4, 256, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(0, 252, 512, 4, 0, 0, 1, 1, White, BorderRed);

    // Header: Equipped weapon + ammo (left), Weight (middle-right), DOSH (right)
    DrawFittedText(Tex, 14, 4, 244, 36, WeaponLine $ "  " $ AmmoLine, SmallFont, Ink);
    DrawFittedText(Tex, 264, 4, 96, 36, FormatWeightLine(DisplayedWeight, DisplayedMaxWeight), SmallFont, WeightCol, True);
    DrawFittedText(Tex, 364, 4, 136, 36, "DOSH " $ DisplayedCashAmount, SmallFont, GoldCol, False, True);

    // Dual Vitals Row: Health bar (left) + Armor bar (right)
    DrawFittedText(Tex, 16, 46, 224, 26, "HP  " $ DisplayedHealth, TextFont, HpCol);
    Tex.DrawTile(16, 74, 228, 10, 0, 0, 1, 1, White, MakeColor(32, 36, 44));
    Tex.DrawTile(16, 74, 228 * HealthFraction, 10, 0, 0, 1, 1, White, HpCol);

    DrawFittedText(Tex, 262, 46, 236, 26, "ARMOR  " $ DisplayedArmor, TextFont, ArmorCol);
    Tex.DrawTile(262, 74, 236, 10, 0, 0, 1, 1, White, MakeColor(32, 36, 44));
    Tex.DrawTile(262, 74, 236 * ArmorFraction, 10, 0, 0, 1, 1, White, ArmorCol);

    // Wave / Zed count + Live Next Trader Compass & Distance
    if (WaveLine != "")
        DrawFittedText(Tex, 16, 92, 482, 32, WaveLine, SmallFont, MakeColor(214, 220, 228));
    DrawFittedText(Tex, 16, 128, 482, 36, ActionLine, TextFont, ShopCol);
    Tex.DrawTile(14, 172, 484, 2, 0, 0, 1, 1, White, MakeColor(110, 24, 28));

    // 5 tactile finger-poke + laser-clickable buttons along bottom edge
    Labels[0] = "MENU";
    Labels[1] = "PERK";
    Labels[2] = "DOSH";
    if (Rig != None && Rig.bFlashlightOn) Labels[3] = "LIT*";
    else Labels[3] = "LITE";
    if (Rig != None && Rig.bRigEditMode) Labels[4] = "RIG*";
    else Labels[4] = "RIG";

    for (I = 0; I < 5; I++)
    {
        PadFill = MakeColor(18, 16, 18);
        PadEdge = MakeColor(98, 24, 28);
        if (bButtonsLive)
        {
            PadFill = MakeColor(28, 20, 22);
            PadEdge = BorderRed;
        }
        if (I == 4 && Rig != None && Rig.bRigEditMode)
        {
            PadFill = MakeColor(34, 92, 54);
            PadEdge = GoldCol;
        }
        if (HoverPad == I)
        {
            PadFill = MakeColor(152, 24, 28);
            PadEdge = MakeColor(255, 210, 110);
        }
        Tex.DrawTile(14 + I * 98, 184, 92, 58, 0, 0, 1, 1, White, PadEdge);
        Tex.DrawTile(16 + I * 98, 186, 88, 54, 0, 0, 1, 1, White, PadFill);
        Tex.DrawTile(16 + I * 98, 186, 6, 54, 0, 0, 1, 1, White, PadEdge);
        if (!bButtonsLive && !(I == 4 && Rig != None && Rig.bRigEditMode))
            DrawFittedText(Tex, 24 + I * 98, 186, 78, 54, Labels[I], SmallFont, MakeColor(156, 160, 168), True);
        else
            DrawFittedText(Tex, 24 + I * 98, 186, 78, 54, Labels[I], SmallFont, Ink, True);
    }

    // Crisp laser cursor dot when aiming dominant hand at the Wrist PDA
    if (bLaserHoverPad && WristCursorU >= 0.0)
    {
        Tex.DrawTile(WristCursorU * 512.0 - 8.0, WristCursorV * 256.0 - 2.0, 16.0, 4.0, 0, 0, 1, 1, White, MakeColor(255, 65, 65));
        Tex.DrawTile(WristCursorU * 512.0 - 2.0, WristCursorV * 256.0 - 8.0, 4.0, 16.0, 0, 0, 1, 1, White, MakeColor(255, 65, 65));
        Tex.DrawTile(WristCursorU * 512.0 - 3.0, WristCursorV * 256.0 - 3.0, 6.0, 6.0, 0, 0, 1, 1, White, GoldCol);
    }
}

simulated function Destroyed()
{
    if (PdaChassis != None) { PdaChassis.Skins[0] = None; PdaChassis.Destroy(); PdaChassis = None; }
    if (PdaStrap != None) { PdaStrap.Skins[0] = None; PdaStrap.Destroy(); PdaStrap = None; }
    if (WristPointerBeam != None) { WristPointerBeam.Skins[0] = None; WristPointerBeam.Destroy(); WristPointerBeam = None; }
    if (WristBeamMat != None) { WristBeamMat.Material = None; WristBeamMat = None; }
    WristBeamColor = None;
    ChassisColor = None; StrapColor = None;
    KFBorderTex = None; KFThinBorderTex = None;
    if (TraderArrow != None) { TraderArrow.Destroy(); TraderArrow = None; }
    Skins[0] = None;
    if (Surface != None) { Surface.Client = None; Level.ObjectPool.FreeObject(Surface); Surface = None; }
    if (PanelMaterial != None) PanelMaterial.Material = None;
    PanelMaterial = None; White = None; DisplayedGun = None; Rig = None;
    Super.Destroyed();
}

defaultproperties
{
    DisplayWidthMetres=0.135
    WristRevealTime=-1.0
    DrawType=DT_StaticMesh
    StaticMesh=StaticMesh'KFVRStatusPanel'
    Style=STY_Normal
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
