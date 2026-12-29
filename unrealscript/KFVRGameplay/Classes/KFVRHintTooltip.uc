// Authentic 1:1 Killing Floor 1 style floating VR HUD Hint Tooltip.
// Matches original KF1 HUDKillingFloor / KFHintManager typography & styling:
//   - Title font: ROFontsTwo.ROArial18DS (crimson header + subtle divider)
//   - Body font:  ROFonts.ROBtsrmVr14 / ROBtsrmVr12 (off-white + amber-gold keybind highlight)
//   - Frame art:  KF_InterfaceArt_tex.Menu.thin_border_SlightTransparent
// Floats unobtrusively in upper-center peripheral HMD view so weapon sights and
// lower Visor HUD stay 100% clear, auto-hiding once the player masters the steps.
class KFVRHintTooltip extends KFVRStatusDisplay;

var Font HintTitleFont;
var Texture KFHintFrameTex;
var int HintYaw;
var bool bHintYawInit, bDualEquipHintShown;
var float EquipHintTimer;
var string HintHeadLine, HintLine1, HintLine2;
var int HintActiveStep;
var string ToastTitle, ToastLine1, ToastLine2;
var float ToastTimer;
var string FireModeText;
var float FireModeTimer;

function ShowToast(string InTitle, string InLine1, optional string InLine2, optional float Duration)
{
    if (Duration <= 0.0) Duration = 1.65;
    ToastTitle = InTitle;
    ToastLine1 = InLine1;
    ToastLine2 = InLine2;
    ToastTimer = Duration;
}

// Compact weapon-side fire-mode pill (follows weapon lateral/vertical translation ONLY,
// NEVER weapon rotation, positioned cleanly to the right of the held gun for 1.0 second!).
function ShowWeaponFireMode(string ModeText, optional float Duration)
{
    if (Duration <= 0.0) Duration = 1.0;
    FireModeText = ModeText;
    FireModeTimer = Duration;
}

// Pure testable position/rotation solver for the weapon-side fire-mode tooltip:
// Anchored to WeaponPos translation only (ignoring weapon rotation completely),
// shifted cleanly to the right of the held gun in level viewer coordinates.
static function ComputeWeaponFireModePose(
    vector WeaponPos, rotator HeadRot, float Units,
    out vector OutPos, out rotator OutRot)
{
    local vector HX, HY, HZ;
    local rotator LevelHead;
    LevelHead.Yaw = HeadRot.Yaw & 65535;
    LevelHead.Pitch = Clamp(class'KFVRBodyIKMath'.static.NormalizeAngle(HeadRot.Pitch), -9000, 9000);
    LevelHead.Roll = 0;
    GetAxes(LevelHead, HX, HY, HZ);
    // 12.5 cm right of weapon grip/receiver (+5.2cm half-pill-width -> ~4.5cm clean gap outside gun mesh),
    // +8.0 cm forward along view & +3.5 cm up so it hugs the side of the receiver cleanly without touching it!
    OutPos = WeaponPos + (HX * 0.080 + HY * 0.125 + HZ * 0.035) * Units;
    OutRot = OrthoRotation(-HX, -HY, HZ);
}

// Pure testable contextual hint state selector for 3-step manual dual pistol reloads.
// Returns True when the 1:1 KF1 tooltip should be displayed.
static function bool BuildDualHintState(
    bool bManualDualActive, int RightStep, int LeftStep,
    int RightLoaded, int LeftLoaded, int Reserve,
    int CompletedCount, float EquipTimer, float StepIdleSec,
    out string OutTitle, out string OutLine1, out string OutLine2, out int OutActiveStep)
{
    OutTitle = "";
    OutLine1 = "";
    OutLine2 = "";
    OutActiveStep = 0;

    if (!bManualDualActive) return False;

    if (RightStep == 1 || LeftStep == 1)
    {
        if (CompletedCount >= 3 && StepIdleSec < 1.8) return False;
        OutTitle = "Dual Pistol Reload";
        OutLine1 = "Lower ejected pistol(s) to your CHEST or HIP POUCH";
        OutLine2 = "to insert fresh magazines.";
        OutActiveStep = 2;
        return True;
    }

    if (RightStep == 2 || LeftStep == 2)
    {
        if (CompletedCount >= 3 && StepIdleSec < 1.8) return False;
        OutTitle = "Dual Pistol Reload";
        OutLine1 = "SLIDE BOTH PISTOLS AGAINST EACH OTHER";
        OutLine2 = "to rack the slides and finish the reload!";
        OutActiveStep = 3;
        return True;
    }

    if ((RightLoaded <= 0 || LeftLoaded <= 0) && Reserve > 0 && CompletedCount < 2)
    {
        OutTitle = "Dual Pistol Reload";
        OutLine1 = "Press [MAG EJECT] (Right B) to drop empty magazines,";
        OutLine2 = "dip to pouch to insert, then slide pistols together.";
        OutActiveStep = 1;
        return True;
    }

    if (EquipTimer > 0.0 && CompletedCount == 0)
    {
        OutTitle = "Dual Pistol Reload";
        OutLine1 = "Press [MAG EJECT] (Right B) -> dip to pouch -> slide";
        OutLine2 = "pistols together to rack. (Classic mode in VR Settings)";
        OutActiveStep = 1;
        return True;
    }

    return False;
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(1024, 256);
    PanelMaterial.FrameBufferBlending = FB_Translucent;
    PanelMaterial.ZTest = False;
    PanelMaterial.ZWrite = False;
    PanelMaterial.TwoSided = True;

    HintTitleFont = Font(DynamicLoadObject("ROFontsTwo.ROArial18DS", class'Font', True));
    if (HintTitleFont == None) HintTitleFont = KFBodyFont;
    KFHintFrameTex = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.thin_border_SlightTransparent", class'Texture', True));
    if (KFHintFrameTex == None) KFHintFrameTex = KFThinBorderTex;
    bHidden = True;
    return True;
}

simulated function HideDisplay()
{
    bHidden = True;
}

simulated function UpdateHint(float RealDelta)
{
    local bool bManualDual, bShow;
    local int RStep, LStep, RLoaded, LLoaded, Res, NewStep;
    local float IdleSec, Units, Alpha;
    local string NewTitle, NewLine1, NewLine2, Combined;
    local KFVRTrackedDualies TD;
    local vector HX, HY, HZ, Pos, GunAnchor;
    local rotator HeadRot, TargetRot, PanelRot;
    local int TargetYaw, DeltaYaw;
    local bool bWeaponPill;

    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None || Surface == None
        || !Rig.bTracking || Level.TimeSeconds - Rig.LastInputTime > 0.1
        || (!Rig.bRigEditMode && (!Rig.Active() || Rig.bHolstered || Rig.Gun == None))
        || Rig.Tracking.UnitsPerMetre < 1.0
        || (Rig.VRMenu != None && Rig.VRMenu.bOpen)
        || (Rig.Trader != None && Rig.Trader.bOpen)
        || (Rig.WeaponWheel != None && Rig.WeaponWheel.bOpen))
    {
        bHidden = True;
        return;
    }

    bManualDual = False;
    RStep = 0; LStep = 0; RLoaded = 1; LLoaded = 1; Res = 0; IdleSec = 0.0;

    TD = KFVRTrackedDualies(Rig.Gun);
    if (TD != None && TD.IsManualDualMode())
    {
        bManualDual = True;
        TD.EnsureFeed();
        RStep = TD.RightManualStep;
        LStep = TD.LeftManualStep;
        RLoaded = TD.RightLoaded;
        LLoaded = TD.LeftLoaded;
        if (TD.Feed != None) Res = Max(0, TD.AmmoAmount(0) - TD.Feed.Total());
        IdleSec = TD.ManualStepIdleSec;
    }
    else if (Dualies(Rig.Gun) != None && Rig.GenericDual != None && Rig.GenericDual.Gun == Rig.Gun
        && Rig.GenericDual.IsManualDualMode())
    {
        bManualDual = True;
        RStep = Rig.GenericDual.RightManualStep;
        LStep = Rig.GenericDual.LeftManualStep;
        RLoaded = Rig.GenericDual.RightLoaded();
        LLoaded = Rig.GenericDual.LeftLoaded();
        Res = Rig.GenericDual.ReserveAmmo();
        IdleSec = Rig.GenericDual.ManualStepIdleSec;
    }

    if (bManualDual)
    {
        if (!bDualEquipHintShown && Rig.DualManualCompletions == 0)
        {
            bDualEquipHintShown = True;
            EquipHintTimer = 7.5;
        }
        if (EquipHintTimer > 0.0) EquipHintTimer = FMax(0.0, EquipHintTimer - RealDelta);
    }

    bWeaponPill = False;
    if (FireModeTimer > 0.0 && !Rig.bRigEditMode && Rig.Gun != None && !Rig.bHolstered)
    {
        FireModeTimer = FMax(0.0, FireModeTimer - RealDelta);
        bShow = True;
        bWeaponPill = True;
        NewTitle = FireModeText;
        NewLine1 = "";
        NewLine2 = "";
        NewStep = -2;
    }
    else if (ToastTimer > 0.0)
    {
        ToastTimer = FMax(0.0, ToastTimer - RealDelta);
        bShow = True;
        NewTitle = ToastTitle;
        NewLine1 = ToastLine1;
        NewLine2 = ToastLine2;
        NewStep = -1;
    }
    else
    {
        bShow = BuildDualHintState(bManualDual, RStep, LStep, RLoaded, LLoaded, Res,
            Rig.DualManualCompletions, EquipHintTimer, IdleSec,
            NewTitle, NewLine1, NewLine2, NewStep);
    }

    if (!bShow)
    {
        bHidden = True;
        return;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    if ((Rig.Tracking.Flags & 64) != 0) HeadRot = Rig.Tracking.HeadRotation;
    else HeadRot = Rig.GetTorsoRotation();

    if (bWeaponPill)
    {
        // Compact ~10.5cm x 3.1cm weapon-side pill: follows weapon lateral/vertical translation ONLY (NO rotation!)
        // Anchored to true weapon grip/hand center (not raw skeletal mesh origin which sits ~14cm higher).
        if (Rig.DominantTracked()) GunAnchor = Rig.DominantHandPosition();
        else if (Rig.Visual != None && !Rig.Visual.bHidden) GunAnchor = Rig.Visual.Location;
        else GunAnchor = Rig.Tracking.HeadPosition;
        ComputeWeaponFireModePose(GunAnchor, HeadRot, Units, Pos, PanelRot);
        SetLocation(Pos);
        SetRotation(PanelRot);
        SetDrawScale(Units * 0.30 / 100.0);
        SetDrawScale3D(vect(1.0, 1.0, 0.66));
        bHidden = False;
    }
    else
    {
        // Smoothly track HMD yaw with +/- 24 deg deadband so quick glances never jerk the tooltip
        TargetYaw = HeadRot.Yaw & 65535;
        if (!bHintYawInit)
        {
            HintYaw = TargetYaw;
            bHintYawInit = True;
        }
        else
        {
            DeltaYaw = class'KFVRBodyIKMath'.static.NormalizeAngle(TargetYaw - HintYaw);
            if (Abs(DeltaYaw) > 4400)
            {
                if (DeltaYaw > 0) HintYaw = (TargetYaw - 4400) & 65535;
                else HintYaw = (TargetYaw + 4400) & 65535;
                DeltaYaw = class'KFVRBodyIKMath'.static.NormalizeAngle(TargetYaw - HintYaw);
            }
            Alpha = FClamp(RealDelta * 7.0, 0.05, 0.60);
            HintYaw = (HintYaw + int(float(DeltaYaw) * Alpha)) & 65535;
        }

        TargetRot = rot(0, 0, 0);
        TargetRot.Yaw = HintYaw;
        TargetRot.Pitch = Clamp(class'KFVRBodyIKMath'.static.NormalizeAngle(HeadRot.Pitch), -9000, 9000);
        GetAxes(TargetRot, HX, HY, HZ);

        // Upper-center original KF1 hint placement (0.96 m forward, +0.20 m above eye line)
        Pos = Rig.Tracking.HeadPosition + (HX * 0.96 + HZ * 0.20) * Units;
        PanelRot = OrthoRotation(-HX, -HY, HZ);
        PanelRot.Pitch -= 1800;
        SetLocation(Pos);
        SetRotation(PanelRot);
        SetDrawScale(Units * 0.62 / 100.0);
        SetDrawScale3D(vect(1.0, 1.0, 0.50));
        bHidden = False;
    }

    HintHeadLine = NewTitle;
    HintLine1 = NewLine1;
    HintLine2 = NewLine2;
    HintActiveStep = NewStep;

    Combined = HintHeadLine $ "|" $ HintLine1 $ "|" $ HintLine2 $ "|" $ HintActiveStep;
    if (Combined != PreviousText)
    {
        PreviousText = Combined;
        Surface.Revision++;
        TextureUpdates++;
    }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color BgFill, HeaderFill, BorderRed, TitleRed, GoldCol, BodyInk, DoneGrn, DimInk;
    local color Step1Col, Step2Col, Step3Col;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    // Pure black is 100% transparent under FB_Translucent
    Tex.DrawTile(0, 0, 1024, 256, 0, 0, 1, 1, White, MakeColor(0, 0, 0));

    BgFill     = MakeColor(24, 11, 12);
    HeaderFill = MakeColor(40, 14, 15);
    BorderRed  = MakeColor(186, 30, 34);
    TitleRed   = MakeColor(238, 52, 48);
    GoldCol    = MakeColor(255, 208, 70);
    BodyInk    = MakeColor(234, 236, 240);
    DoneGrn    = MakeColor(74, 224, 138);
    DimInk     = MakeColor(148, 142, 142);

    // Compact weapon-side fire-rate selector pill (HintActiveStep == -2):
    // Tight 360x80 centered box inside transparent 1024x256 canvas -> crisp ~10.5cm x 3.1cm pill
    // where 24px TitleFont fills the pill boldly instead of looking tiny!
    if (HintActiveStep == -2)
    {
        Tex.DrawTile(332, 88, 360, 80, 0, 0, 1, 1, White, MakeColor(28, 10, 12));
        Tex.DrawTile(332, 88, 360, 4, 0, 0, 1, 1, White, BorderRed);
        Tex.DrawTile(332, 164, 360, 4, 0, 0, 1, 1, White, BorderRed);
        Tex.DrawTile(332, 88, 4, 80, 0, 0, 1, 1, White, BorderRed);
        Tex.DrawTile(688, 88, 4, 80, 0, 0, 1, 1, White, BorderRed);
        Tex.DrawTile(342, 98, 8, 60, 0, 0, 1, 1, White, GoldCol);
        DrawFittedText(Tex, 358, 96, 322, 64, HintHeadLine, TitleFont, MakeColor(255, 224, 118), True);
        return;
    }

    // Classic Killing Floor 1 HUD Hint box with weathered thin border
    Tex.DrawTile(16, 10, 992, 236, 0, 0, 1, 1, White, BgFill);
    if (KFHintFrameTex != None)
        Tex.DrawTile(16, 10, 992, 236, 0, 0, KFHintFrameTex.USize, KFHintFrameTex.VSize, KFHintFrameTex, MakeColor(142, 74, 74));
    Tex.DrawTile(24, 18, 976, 220, 0, 0, 1, 1, White, BgFill);
    Tex.DrawTile(24, 18, 976, 52, 0, 0, 1, 1, White, HeaderFill);

    // Crisp 1:1 KF1 crimson border frame & header underline
    Tex.DrawTile(16, 10, 992, 4, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(16, 242, 992, 4, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(16, 10, 4, 236, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(1004, 10, 4, 236, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(24, 70, 976, 3, 0, 0, 1, 1, White, BorderRed);

    // Title in authentic KF1 ROArial18DS drop-shadowed font
    DrawFittedText(Tex, 36, 20, 952, 46, HintHeadLine, HintTitleFont, TitleRed, True);

    // Body hint lines in authentic KF1 ROBtsrmVr14 font (active action in KF1 hint amber-gold)
    DrawFittedText(Tex, 36, 82, 952, 44, HintLine1, TextFont, GoldCol, True);
    DrawFittedText(Tex, 36, 128, 952, 40, HintLine2, TextFont, BodyInk, True);

    // Subtle divider + live 3-step tracker bar along bottom (only for dual reload hints)
    if (HintActiveStep >= 0)
    {
        Tex.DrawTile(40, 178, 944, 2, 0, 0, 1, 1, White, MakeColor(92, 24, 26));

        Step1Col = DimInk; Step2Col = DimInk; Step3Col = DimInk;
        if (HintActiveStep == 1) { Step1Col = GoldCol; }
        else if (HintActiveStep == 2) { Step1Col = DoneGrn; Step2Col = GoldCol; }
        else if (HintActiveStep >= 3) { Step1Col = DoneGrn; Step2Col = DoneGrn; Step3Col = GoldCol; }

        DrawFittedText(Tex, 36, 186, 300, 44, "1. EJECT MAG (B)", SmallFont, Step1Col, True);
        DrawFittedText(Tex, 340, 186, 32, 44, ">", SmallFont, BorderRed, True);
        DrawFittedText(Tex, 376, 186, 272, 44, "2. DIP TO POUCH", SmallFont, Step2Col, True);
        DrawFittedText(Tex, 652, 186, 32, 44, ">", SmallFont, BorderRed, True);
        DrawFittedText(Tex, 688, 186, 300, 44, "3. SLIDE RACK", SmallFont, Step3Col, True);
    }
}

simulated function Destroyed()
{
    HintTitleFont = None;
    KFHintFrameTex = None;
    Super.Destroyed();
}

defaultproperties
{
    Style=STY_Translucent
}
