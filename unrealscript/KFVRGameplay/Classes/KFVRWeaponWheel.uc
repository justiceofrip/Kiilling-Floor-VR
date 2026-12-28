// Half-Life: Alyx / HL2VR style 3D Radial Weapon Select Wheel.
// Hold Left X (>= 0.16 s) to summon a transparent crimson KF1 radial wheel
// showing all equipped weapons + ammo; point dominant laser (or tilt offhand)
// onto any wedge and release Left X to equip immediately.
class KFVRWeaponWheel extends KFVRStatusDisplay;

var bool bOpen, bWheelSlowMoActive;
var float SavedTimeDilation;
var int SliceCount, HoverSlice, LastHoverSlice, ActiveSlice;
var int SliceInvIndices[10];
var string SliceNames[10], SliceAmmo[10];
var Material SliceIcons[10];
var Material EmptyHandsIcon;
var float CursorU, CursorV;
var vector OffhandOpenAnchor;
var KFVRHoloFrame PointerBeam;
var ConstantColor BeamColor;
var FinalBlend BeamMaterial;
var Sound ClickSound;

// Pure clockwise slice selector from 12 o'clock (RelX right+, RelY up+).
// Returns -1 inside center cancel deadzone.
static function int PickWheelSlice(float RelX, float RelY, int Count, optional float Deadzone)
{
    local float Dist, Step, HalfStep, Shifted;
    local vector Dir;
    local int Yaw;
    if (Count <= 0) return -1;
    if (Deadzone <= 0.0) Deadzone = 0.11;
    Dist = Sqrt(RelX * RelX + RelY * RelY);
    if (Dist < Deadzone) return -1;
    Dir.X = RelY;
    Dir.Y = RelX;
    Dir.Z = 0.0;
    Yaw = rotator(Dir).Yaw & 65535;
    Step = 65536.0 / float(Count);
    HalfStep = Step * 0.5;
    Shifted = float(Yaw) + HalfStep;
    if (Shifted >= 65536.0) Shifted -= 65536.0;
    return Clamp(int(Shifted / Step), 0, Count - 1);
}

static function string FormatSliceAmmo(KFWeapon W, KFVRWeaponRig R)
{
    local int Loaded, Spare;
    local KFVRTrackedDualies D;
    if (W == None) return "--";
    D = KFVRTrackedDualies(W);
    if (D != None)
    {
        Spare = Max(0, W.AmmoAmount(0) - D.LeftLoaded - D.RightLoaded);
        return "L:" $ D.LeftLoaded $ " R:" $ D.RightLoaded $ " / " $ Spare;
    }
    if (Dualies(W) != None && R != None && R.GenericDual != None && R.GenericDual.Gun == W)
        return "L:" $ R.GenericDual.LeftLoaded() $ " R:" $ R.GenericDual.RightLoaded() $ " / " $ R.GenericDual.ReserveAmmo();
    if (KFVRTrackedSyringe(W) != None || KFVRTrackedWelder(W) != None || Syringe(W) != None || Welder(W) != None)
        return "CHG " $ int(100.0 * W.ChargeBar()) $ "%";
    if (W.Class == class'Frag')
        return "x" $ W.AmmoAmount(0);
    if (KFMeleeGun(W) != None)
        return "MELEE";
    Loaded = Max(0, W.MagAmmoRemaining);
    Spare = Max(0, W.AmmoAmount(0) - Loaded);
    return Loaded $ " / " $ Spare;
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(1024, 1024);
    PanelMaterial.FrameBufferBlending = FB_Translucent;
    PanelMaterial.ZTest = False;
    PanelMaterial.ZWrite = False;
    PanelMaterial.TwoSided = True;
    SetDrawScale3D(vect(1.0, 1.0, 2.0));

    ClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    BeamColor = new(None) class'ConstantColor';
    BeamColor.Color = MakeColor(235, 48, 52);
    BeamMaterial = new(None) class'FinalBlend';
    BeamMaterial.Material = BeamColor;
    BeamMaterial.FrameBufferBlending = FB_Translucent;
    BeamMaterial.ZTest = False;
    BeamMaterial.ZWrite = False;
    BeamMaterial.TwoSided = True;
    PointerBeam = Spawn(class'KFVRHoloFrame', self);
    if (PointerBeam != None)
    {
        PointerBeam.bUnlit = True;
        PointerBeam.Skins[0] = BeamMaterial;
        PointerBeam.bHidden = True;
    }
    HoverSlice = -1;
    LastHoverSlice = -1;
    return True;
}

static function Material ResolveWeaponIcon(KFWeapon W)
{
    local Material M;
    if (W == None) return None;
    if (W.SelectedHudImage != None) return W.SelectedHudImage;
    if (W.SelectedHudImageRef != "")
    {
        M = Material(DynamicLoadObject(W.SelectedHudImageRef, class'Material', True));
        if (M != None) return M;
    }
    if (W.HudImage != None) return W.HudImage;
    if (W.HudImageRef != "")
    {
        M = Material(DynamicLoadObject(W.HudImageRef, class'Material', True));
        if (M != None) return M;
    }
    return W.TraderInfoTexture;
}

static function bool ShouldUseWheelSlowMo(bool bCfgEnabled, byte NetModeByte, float CurrentDilation)
{
    return bCfgEnabled && NetModeByte == 0 && CurrentDilation > 0.26;
}

static function int EmptyHandsSentinel()
{
    return -2;
}

static function Material ResolveEmptyHandsIcon()
{
    local Material M;
    M = Material(DynamicLoadObject("KillingFloorHUD.Perks.Perk_Berserker", class'Material', True));
    if (M == None) M = Material(DynamicLoadObject("KillingFloorHUD.Perks.No_Perk_Icon", class'Material', True));
    return M;
}

function PopulateSlices()
{
    local int I;
    local KFWeapon W;
    SliceCount = 0;
    ActiveSlice = -1;
    for (I = 0; I < 10; I++) SliceIcons[I] = None;
    if (Rig == None) return;
    for (I = 0; I < Rig.InventoryCount && SliceCount < 9; I++)
    {
        W = Rig.InventoryWeapons[I];
        if (W == None || W.bDeleteMe || Rig.InventoryVisualFailed[I] != 0) continue;
        SliceInvIndices[SliceCount] = I;
        SliceNames[SliceCount] = W.ItemName;
        SliceAmmo[SliceCount] = FormatSliceAmmo(W, Rig);
        SliceIcons[SliceCount] = ResolveWeaponIcon(W);
        if (I == Rig.ActiveIndex && !Rig.bHolstered) ActiveSlice = SliceCount;
        SliceCount++;
    }
    // Always include a dedicated EMPTY HANDS / HOLSTER slice (with clenched fist icon) so
    // No-Rig / Weapon-Wheel-Only players (and anyone else!) can empty their hands cleanly
    // for Wrist PDA poking, punching Zeds, doors, and offhand grenades!
    if (SliceCount < 10)
    {
        if (EmptyHandsIcon == None) EmptyHandsIcon = ResolveEmptyHandsIcon();
        SliceInvIndices[SliceCount] = EmptyHandsSentinel();
        SliceNames[SliceCount] = "EMPTY HANDS";
        SliceAmmo[SliceCount] = "HOLSTER / FISTS";
        SliceIcons[SliceCount] = EmptyHandsIcon;
        if (Rig.bHolstered) ActiveSlice = SliceCount;
        SliceCount++;
    }
}

function OpenWheel()
{
    local vector X, Y, Z;
    local rotator FaceRot;
    local float Units;
    if (Rig == None || Rig.PC == None || Rig.Tracking.UnitsPerMetre < 1.0) return;
    PopulateSlices();
    if (SliceCount <= 1) return;

    Units = Rig.Tracking.UnitsPerMetre;
    GetAxes(Rig.GetViewForwardRotation(), X, Y, Z);
    SetLocation(Rig.Tracking.HeadPosition + (X * 1.04 - Z * 0.05) * Units);
    FaceRot = OrthoRotation(-X, -Y, Z);
    FaceRot.Pitch += 700;
    SetRotation(FaceRot);
    SetDrawScale(Units * 0.88 / 100.0);
    SetDrawScale3D(vect(1.0, 1.0, 2.0));

    // Optional Solo-only ZED Time tactical slow-mo while choosing weapons on the radial wheel!
    if (ShouldUseWheelSlowMo(Rig.bCfgWheelSlowMo, Level.NetMode, Level.TimeDilation))
    {
        SavedTimeDilation = FClamp(Level.TimeDilation, 0.25, 2.0);
        bWheelSlowMoActive = True;
        Level.TimeDilation = 0.25;
    }

    OffhandOpenAnchor = Rig.OffhandPosition();
    bOpen = True;
    bHidden = False;
    HoverSlice = -1;
    LastHoverSlice = -1;
    CursorU = -1.0;
    CursorV = -1.0;
    PreviousText = "";
    if (ClickSound != None && Rig.PC.Pawn != None)
        Rig.PC.Pawn.PlaySound(ClickSound, SLOT_Interact, 0.55, , 80.0);
    if (Rig.bCfgSwapSticks) Rig.PulseLeft(0.18, 14);
    else Rig.PulseRight(0.18, 14);
}

function CloseWheel(optional bool bCommitSelection)
{
    local int TargetInv;
    if (bWheelSlowMoActive)
    {
        Level.TimeDilation = FClamp(SavedTimeDilation, 0.25, 2.0);
        bWheelSlowMoActive = False;
    }
    if (!bOpen) return;
    TargetInv = -1;
    if (bCommitSelection && HoverSlice >= 0 && HoverSlice < SliceCount)
        TargetInv = SliceInvIndices[HoverSlice];

    bOpen = False;
    bHidden = True;
    HoverSlice = -1;
    LastHoverSlice = -1;
    if (PointerBeam != None) PointerBeam.bHidden = True;

    if (Rig != None)
    {
        Rig.bTriggerArmed = False;
        if (TargetInv == EmptyHandsSentinel())
        {
            if (!Rig.bHolstered)
            {
                if (Rig.ManualReload != None && Rig.ManualReload.Gun == Rig.Gun) Rig.ManualReload.StoreForSwitch();
                if (Rig.ChamberReload != None) Rig.ChamberReload.ClearPose();
                if (Rig.UniversalReload != None) Rig.UniversalReload.ClearPose();
                if (KFVRTrackedDualies(Rig.Gun) != None) KFVRTrackedDualies(Rig.Gun).StoreForSwitch();
                Rig.bHolstered = True;
                Rig.ResetSupport();
                Rig.HolsterCount++;
                if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.24, 16);
                else Rig.PulseRight(0.24, 16);
            }
        }
        else if (TargetInv >= 0 && TargetInv < Rig.InventoryCount && Rig.InventoryWeapons[TargetInv] != None)
        {
            if (TargetInv != Rig.ActiveIndex || Rig.bHolstered)
            {
                Rig.SelectInventoryWeapon(TargetInv);
                if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.28, 20);
                else Rig.PulseRight(0.28, 20);
            }
            else if (Rig.bHolstered)
            {
                Rig.bHolstered = False;
            }
        }
    }
}

simulated function UpdateDisplay()
{
    local vector Front, Right, Up, Origin, Ray, Hit, DeltaOff, BeamFwd, BeamUp, BeamNormal, BeamScale, ToEye;
    local float Den, T, U, V, Units, RelX, RelY;
    local bool bLaserHit;
    local int I;
    local string Combined;

    if (!bOpen)
    {
        bHidden = True;
        if (PointerBeam != None) PointerBeam.bHidden = True;
        return;
    }
    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None || Surface == None
        || !Rig.bTracking || Rig.Tracking.UnitsPerMetre < 1.0)
    {
        CloseWheel(False);
        return;
    }

    PopulateSlices();
    if (SliceCount <= 0)
    {
        CloseWheel(False);
        return;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    if (bWheelSlowMoActive && Level.NetMode == NM_Standalone)
        Level.TimeDilation = FMin(Level.TimeDilation, 0.25);
    GetAxes(Rotation, Front, Right, Up);
    HoverSlice = -1;
    CursorU = -1.0;
    CursorV = -1.0;
    bLaserHit = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;

    // 1. Primary aim: dominant hand laser pointer directly onto the radial wheel
    if (Rig.DominantTracked())
    {
        Origin = Rig.DominantHandPosition();
        Ray = vector(Rig.DominantHandRotation());
        Den = Ray dot Front;
        if (Den < -0.02)
        {
            T = ((Location - Origin) dot Front) / Den;
            if (T > 0.0 && T < 3.0 * Units)
            {
                Hit = Origin + Ray * T;
                U = 0.5 - ((Hit - Location) dot Right) / (0.88 * Units);
                V = 0.5 - ((Hit - Location) dot Up) / (0.88 * Units);
                if (U >= -0.08 && U <= 1.08 && V >= -0.08 && V <= 1.08)
                {
                    bLaserHit = True;
                    CursorU = FClamp(U, 0.0, 1.0);
                    CursorV = FClamp(V, 0.0, 1.0);
                    HoverSlice = PickWheelSlice(U - 0.5, 0.5 - V, SliceCount, 0.115);

                    if (PointerBeam != None && !PointerBeam.bDeleteMe && T > 1.0)
                    {
                        BeamFwd = Normal(Hit - Origin);
                        ToEye = Normal(Rig.Tracking.HeadPosition - (Origin + Hit) * 0.5);
                        BeamUp = Normal(ToEye cross BeamFwd);
                        if (VSize(BeamUp) < 0.1) BeamUp = Up;
                        BeamNormal = Normal(BeamFwd cross BeamUp);
                        PointerBeam.SetLocation((Origin + Hit) * 0.5);
                        PointerBeam.SetRotation(OrthoRotation(BeamNormal, BeamFwd, BeamUp));
                        PointerBeam.SetDrawScale(1.0);
                        BeamScale.X = 0.0022;
                        BeamScale.Y = T / 100.0;
                        BeamScale.Z = (0.004 * Units) / 50.0;
                        PointerBeam.SetDrawScale3D(BeamScale);
                        PointerBeam.bHidden = False;
                    }
                }
            }
        }
    }

    // 2. Offhand radial flick fallback (HL:A flick-to-pick when dominant hand isn't aimed at the wheel!)
    if (!bLaserHit && Rig.OffhandTracked())
    {
        DeltaOff = Rig.OffhandPosition() - OffhandOpenAnchor;
        RelX = -(DeltaOff dot Right) / (0.14 * Units);
        RelY = (DeltaOff dot Up) / (0.14 * Units);
        HoverSlice = PickWheelSlice(RelX, RelY, SliceCount, 0.34);
        if (HoverSlice >= 0)
        {
            CursorU = FClamp(0.5 + RelX * 0.35, 0.05, 0.95);
            CursorV = FClamp(0.5 - RelY * 0.35, 0.05, 0.95);
        }
    }

    if (HoverSlice != LastHoverSlice && HoverSlice >= 0)
    {
        if (ClickSound != None && Rig.PC.Pawn != None)
            Rig.PC.Pawn.PlaySound(ClickSound, SLOT_Interact, 0.35, , 60.0);
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.14, 10);
        else Rig.PulseRight(0.14, 10);
    }
    LastHoverSlice = HoverSlice;

    Combined = SliceCount $ "|" $ HoverSlice $ "|" $ ActiveSlice $ "|" $ int(CursorU * 512.0) $ "|" $ int(CursorV * 512.0);
    for (I = 0; I < SliceCount; I++)
        Combined = Combined $ "|" $ SliceNames[I] $ ":" $ SliceAmmo[I];
    if (Combined != PreviousText)
    {
        PreviousText = Combined;
        Surface.Revision++;
        TextureUpdates++;
    }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local int I, Step, IconW, IconH, DrawW, DrawH;
    local float AngleRad, RingR, CardR, Cx, Cy, CardW, CardH, Px, Py, Aspect;
    local color BorderRed, BrightRed, GoldCol, ActiveGrn, CardFill, CardEdge, NameInk, AmmoInk, IconTint;
    local Material IconMat;

    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    // Pure black is 100% transparent under FB_Translucent!
    Tex.DrawTile(0, 0, 1024, 1024, 0, 0, 1, 1, White, MakeColor(0, 0, 0));

    BorderRed = MakeColor(192, 28, 32);
    BrightRed = MakeColor(246, 56, 56);
    GoldCol = MakeColor(255, 214, 102);
    ActiveGrn = MakeColor(62, 224, 140);

    // Subtle classic KF1 crimson outer wheel ring
    RingR = 354.0;
    for (Step = 0; Step < 48; Step++)
    {
        AngleRad = float(Step) * (6.2831853 / 48.0);
        Px = 512.0 + Sin(AngleRad) * RingR;
        Py = 512.0 - Cos(AngleRad) * RingR;
        Tex.DrawTile(Px - 4.0, Py - 4.0, 8.0, 8.0, 0, 0, 1, 1, White, MakeColor(96, 18, 22));
    }

    // Draw each equipped weapon as a radial KF1 crimson-framed card with name, stock weapon silhouette icon, and ammo!
    CardW = 248.0;
    CardH = 148.0;
    CardR = 354.0;
    if (SliceCount <= 4) { CardW = 282.0; CardH = 158.0; CardR = 334.0; }
    else if (SliceCount >= 8) { CardW = 222.0; CardH = 136.0; CardR = 374.0; }

    for (I = 0; I < SliceCount; I++)
    {
        AngleRad = float(I) * (6.2831853 / float(SliceCount));
        Cx = 512.0 + Sin(AngleRad) * CardR;
        Cy = 512.0 - Cos(AngleRad) * CardR;

        CardFill = MakeColor(32, 12, 14);
        CardEdge = BorderRed;
        NameInk = MakeColor(238, 240, 244);
        AmmoInk = GoldCol;
        IconTint = MakeColor(216, 222, 228);

        if (ActiveSlice == I)
        {
            CardFill = MakeColor(14, 48, 28);
            CardEdge = ActiveGrn;
            IconTint = MakeColor(232, 255, 240);
        }
        if (HoverSlice == I)
        {
            CardFill = MakeColor(156, 24, 28);
            CardEdge = GoldCol;
            NameInk = MakeColor(255, 255, 255);
            AmmoInk = MakeColor(255, 238, 168);
            IconTint = MakeColor(255, 255, 255);
        }

        // Classic KF1 double-border card frame
        Tex.DrawTile(Cx - CardW * 0.5 - 3.0, Cy - CardH * 0.5 - 3.0, CardW + 6.0, CardH + 6.0, 0, 0, 1, 1, White, CardEdge);
        Tex.DrawTile(Cx - CardW * 0.5, Cy - CardH * 0.5, CardW, CardH, 0, 0, 1, 1, White, CardFill);
        Tex.DrawTile(Cx - CardW * 0.5, Cy - CardH * 0.5, CardW, 6.0, 0, 0, 1, 1, White, CardEdge);

        // Top: Weapon Name
        DrawFittedText(Tex, int(Cx - CardW * 0.5 + 8.0), int(Cy - CardH * 0.5 + 8.0), int(CardW - 16.0), 34,
            SliceNames[I], TextFont, NameInk, True);

        // Middle: Stock KF1 weapon icon below the name for instant mid-combat recognition!
        IconMat = SliceIcons[I];
        if (IconMat != None && IconMat.MaterialUSize() > 0 && IconMat.MaterialVSize() > 0)
        {
            IconW = IconMat.MaterialUSize();
            IconH = IconMat.MaterialVSize();
            Aspect = FClamp(float(IconW) / FMax(1.0, float(IconH)), 0.5, 3.0);
            DrawH = 64;
            DrawW = int(float(DrawH) * Aspect);
            if (DrawW > int(CardW - 24.0))
            {
                DrawW = int(CardW - 24.0);
                DrawH = Max(24, int(float(DrawW) / Aspect));
            }
            Tex.DrawTile(Cx - float(DrawW) * 0.5, Cy - 28.0 + (64.0 - float(DrawH)) * 0.5, DrawW, DrawH, 0, 0, IconW, IconH, IconMat, IconTint);
        }

        // Bottom: Live Ammo Count
        DrawFittedText(Tex, int(Cx - CardW * 0.5 + 8.0), int(Cy + CardH * 0.5 - 38.0), int(CardW - 16.0), 32,
            SliceAmmo[I], SmallFont, AmmoInk, True);
    }

    // Center hub: hovered weapon summary or CANCEL
    Tex.DrawTile(370, 412, 284, 200, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(374, 416, 276, 192, 0, 0, 1, 1, White, MakeColor(24, 10, 12));
    Tex.DrawTile(374, 416, 276, 8, 0, 0, 1, 1, White, BrightRed);

    if (HoverSlice >= 0 && HoverSlice < SliceCount)
    {
        if (Rig != None && Rig.bCfgSwapSticks)
        {
            if (SliceInvIndices[HoverSlice] == EmptyHandsSentinel())
                DrawFittedText(Tex, 384, 434, 256, 32, "RELEASE X TO HOLSTER", SmallFont, GoldCol, True);
            else
                DrawFittedText(Tex, 384, 434, 256, 32, "RELEASE X TO EQUIP", SmallFont, GoldCol, True);
        }
        else
        {
            if (SliceInvIndices[HoverSlice] == EmptyHandsSentinel())
                DrawFittedText(Tex, 384, 434, 256, 32, "RELEASE A TO HOLSTER", SmallFont, GoldCol, True);
            else
                DrawFittedText(Tex, 384, 434, 256, 32, "RELEASE A TO EQUIP", SmallFont, GoldCol, True);
        }
        DrawFittedText(Tex, 384, 470, 256, 62, SliceNames[HoverSlice], TitleFont, MakeColor(255, 255, 255), True);
        DrawFittedText(Tex, 384, 540, 256, 48, SliceAmmo[HoverSlice], KFBodyFont, BrightRed, True);
    }
    else
    {
        DrawFittedText(Tex, 384, 444, 256, 40, "WEAPON WHEEL", KFBodyFont, BrightRed, True);
        if (Rig != None && Rig.bCfgSwapSticks)
            DrawFittedText(Tex, 384, 492, 256, 44, "AIM & RELEASE X", TextFont, MakeColor(224, 228, 234), True);
        else
            DrawFittedText(Tex, 384, 492, 256, 44, "AIM & RELEASE A", TextFont, MakeColor(224, 228, 234), True);
        DrawFittedText(Tex, 384, 542, 256, 40, "(CENTER = CANCEL)", SmallFont, MakeColor(168, 174, 184), True);
    }

    // Crisp laser reticle dot
    if (CursorU >= 0.0)
    {
        Tex.DrawTile(CursorU * 1024.0 - 14.0, CursorV * 1024.0 - 2.0, 28.0, 4.0, 0, 0, 1, 1, White, BrightRed);
        Tex.DrawTile(CursorU * 1024.0 - 2.0, CursorV * 1024.0 - 14.0, 4.0, 28.0, 0, 0, 1, 1, White, BrightRed);
        Tex.DrawTile(CursorU * 1024.0 - 4.0, CursorV * 1024.0 - 4.0, 8.0, 8.0, 0, 0, 1, 1, White, GoldCol);
    }
}

simulated function Destroyed()
{
    local int I;
    CloseWheel(False);
    for (I = 0; I < 10; I++) SliceIcons[I] = None;
    EmptyHandsIcon = None;
    if (PointerBeam != None) { PointerBeam.Skins[0] = None; PointerBeam.Destroy(); PointerBeam = None; }
    if (BeamMaterial != None) { BeamMaterial.Material = None; BeamMaterial = None; }
    BeamColor = None;
    Super.Destroyed();
}

defaultproperties
{
    Style=STY_Translucent
}
