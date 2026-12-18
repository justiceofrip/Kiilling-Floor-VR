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
var int DisplayedHealth, DisplayedArmor, DisplayedLoaded, DisplayedSpare, DisplayedLeft, DisplayedRight;
var int TextureUpdates, RenderCalls;
var bool bDual, bMelee, bBossActive, bTraderOpenNow;
var float HealthFraction, BossFraction, AttachmentError;
var vector ExpectedPosition;
var bool bWristRequested;
var float WristRevealTime, PalmFacing, HeadDistanceMetres, HeightFromHeadMetres;
var float DisplayWidthMetres;
var string WeaponLine, VitalLine, WaveLine, AmmoLine, ActionLine, PreviousText;

// 3D floating Trader direction arrow between waves
var KFVRTraderArrow TraderArrow;

// 5 tactile finger-poke wrist PDA buttons: 0=MENU, 1=PERK, 2=DOSH, 3=LITE, 4=3RD
var int HoverPad;
var bool bPokeLatched;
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
    HoverPad = -1;
    return True;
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
    bHidden = True; bWristRequested = False; WristRevealTime = -1.0; HoverPad = -1; bPokeLatched = False;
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
        Rig.PC.bBehindView = !Rig.PC.bBehindView;
    }
    Rig.PulseRight(0.25, 18);
    Rig.PulseLeft(0.18, 14);
}

simulated function UpdateWristPoke(vector RightAxis, vector UpAxis)
{
    local int I, Closest;
    local float U, BestD, D, PadX, PadY;
    local vector PadPos, FingerPos;

    HoverPad = -1;
    if (bHidden || !Rig.DominantTracked()) { bPokeLatched = False; return; }
    U = Rig.Tracking.UnitsPerMetre;
    FingerPos = Rig.DominantHandPosition() + vector(Rig.DominantHandRotation()) * (0.06 * U);
    BestD = 0.060 * U;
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
        if (VSize(FingerPos - Location) > 0.11 * U) bPokeLatched = False;
        return;
    }
    if (!bPokeLatched && BestD < 0.044 * U)
    {
        bPokeLatched = True;
        ActivatePad(Closest);
    }
}

simulated function UpdateWaveAndTraderBeacon(vector UpAxis)
{
    local KFGameReplicationInfo KFGRI;
    local KFMonster M;
    local int BossPct;

    bBossActive = False;
    bTraderOpenNow = False;
    BossFraction = 0.0;
    WaveLine = "";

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
        bTraderOpenNow = !KFGRI.bWaveInProgress && KFGRI.CurrentShop != None;
        WaveLine = FormatWaveStatus(KFGRI.bWaveInProgress, KFGRI.WaveNumber, KFGRI.FinalWave,
            KFGRI.MaxMonsters, KFGRI.TimeToNextWave, bBossActive, BossPct);
    }

    if (bTraderOpenNow && KFGRI != None && KFGRI.CurrentShop != None && Rig != None
        && Rig.OffhandTracked() && Rig.Tracking.UnitsPerMetre >= 1.0)
    {
        if (TraderArrow == None || TraderArrow.bDeleteMe)
        {
            TraderArrow = Spawn(class'KFVRTraderArrow', self);
            if (TraderArrow != None && !TraderArrow.Initialize())
            {
                TraderArrow.Destroy();
                TraderArrow = None;
            }
        }
        if (TraderArrow != None)
            TraderArrow.UpdateBeacon(True, Rig.OffhandPosition() + UpAxis * (0.14 * Rig.Tracking.UnitsPerMetre),
                KFGRI.CurrentShop.Location, Rig.Tracking.UnitsPerMetre);
    }
    else if (TraderArrow != None)
    {
        TraderArrow.bHidden = True;
    }
}

simulated function UpdateDisplay()
{
    local vector X, Y, Z, Front, Right, Up, PalmX, PalmY, PalmZ, ToHead, HeadFwd;
    local float HeadGazeDot;
    local bool Allowed, BusyOffhand;
    local KFVRTrackedDualies D;
    local string Combined;
    local int CashAmount;
    if (Rig == None || Rig.PC == None || Surface == None || !Rig.Active() || !Rig.OffhandTracked() || Rig.Tracking.UnitsPerMetre < 1.0)
    { HideDisplay(); return; }
    GetAxes(Rig.GetTorsoRotation(), X, Y, Z);
    // Tuck compact wristwatch display flush near the inner wrist rather than floating high above the palm.
    ExpectedPosition = Rig.OffhandPosition() + (Z * 0.055 - X * 0.025) * Rig.Tracking.UnitsPerMetre;
    SetLocation(ExpectedPosition); SetDrawScale(Rig.Tracking.UnitsPerMetre * DisplayWidthMetres / 100.0);
    Front = Normal(Rig.Tracking.HeadPosition - ExpectedPosition);
    Right = Normal(Z cross Front); Up = Normal(Front cross Right);
    if (VSize(Right) > 0.1) SetRotation(OrthoRotation(Front, Right, Up));
    AttachmentError = VSize(Location - ExpectedPosition);

    UpdateWaveAndTraderBeacon(Z);

    GetAxes(Rig.OffhandRotation(), PalmX, PalmY, PalmZ);
    ToHead = Rig.Tracking.HeadPosition - Rig.OffhandPosition();
    HeadDistanceMetres = VSize(ToHead) / Rig.Tracking.UnitsPerMetre;
    HeightFromHeadMetres = (-ToHead dot Z) / Rig.Tracking.UnitsPerMetre;
    if (Rig.bCfgLeftHanded) PalmFacing = -PalmY dot Normal(ToHead);
    else PalmFacing = PalmY dot Normal(ToHead);

    // True VR wristwatch gaze gate: require actually looking at your wrist with the HMD
    // (within ~32 deg) so the watch NEVER pops up accidentally when aiming or looking away.
    HeadGazeDot = 1.0;
    if ((Rig.Tracking.Flags & 64) != 0)
    {
        HeadFwd = vector(Rig.Tracking.HeadRotation);
        HeadGazeDot = HeadFwd dot Normal(-ToHead);
    }
    BusyOffhand = Rig.bSupportHeld || Rig.bPistolSupportHeld || Rig.MagazineHandActive();

    Allowed = !BusyOffhand
        && Rig.OffhandGrip() <= 0.18 && Rig.OffhandTrigger() <= 0.18
        && HeadDistanceMetres >= 0.22 && HeadDistanceMetres <= 0.52
        && HeightFromHeadMetres >= -0.30 && HeightFromHeadMetres <= 0.16
        && (-ToHead dot X) > 0.12 * Rig.Tracking.UnitsPerMetre;

    if (!Allowed || PalmFacing < 0.58 || HeadGazeDot < 0.72) HideDisplay();
    else if (!bWristRequested)
    {
        if (PalmFacing >= 0.76 && HeadGazeDot >= 0.84)
        {
            if (WristRevealTime < 0) WristRevealTime = Level.TimeSeconds;
            if (Level.TimeSeconds - WristRevealTime >= 0.22) bWristRequested = True;
        }
        else WristRevealTime = -1.0;
    }
    bHidden = !bWristRequested;
    UpdateWristPoke(Right, Up);

    DisplayedGun = Rig.Gun;
    if (Rig.PC.Pawn == None) { HideDisplay(); return; }
    DisplayedHealth = Max(0, Rig.PC.Pawn.Health); DisplayedArmor = Max(0, int(Rig.PC.Pawn.ShieldStrength));
    HealthFraction = FClamp(float(DisplayedHealth) / FMax(1.0, Rig.PC.Pawn.HealthMax), 0.0, 1.0);
    if (Rig.PC.PlayerReplicationInfo != None) CashAmount = int(Rig.PC.PlayerReplicationInfo.Score);
    else CashAmount = 0;
    VitalLine = "HP " $ DisplayedHealth $ "   AR " $ DisplayedArmor $ "   DOSH " $ CashAmount;

    if (DisplayedGun != None)
    {
        DisplayedLoaded = Max(0, DisplayedGun.MagAmmoRemaining);
        DisplayedSpare = Max(0, DisplayedGun.AmmoAmount(0) - DisplayedLoaded);
        WeaponLine = DisplayedGun.ItemName;
        D = KFVRTrackedDualies(DisplayedGun); bDual = D != None; bMelee = KFMeleeGun(DisplayedGun) != None;
        DisplayedLeft = 0; DisplayedRight = DisplayedLoaded;
        if (D != None)
        {
            DisplayedLeft = D.LeftLoaded; DisplayedRight = D.RightLoaded;
            AmmoLine = "L " $ DisplayedLeft $ "  R " $ DisplayedRight $ "   SPARE " $ DisplayedSpare;
        }
        else if (KFVRTrackedSyringe(DisplayedGun) != None || KFVRTrackedWelder(DisplayedGun) != None) AmmoLine = "CHARGE " $ int(100 * DisplayedGun.ChargeBar()) $ "%";
        else if (DisplayedGun.Class == class'Frag') AmmoLine = "GRENADES " $ DisplayedGun.AmmoAmount(0);
        else if (bMelee) AmmoLine = "MELEE  (SWING TO SLASH)";
        else AmmoLine = "MAG " $ DisplayedLoaded $ "   SPARE " $ DisplayedSpare;
    }
    else
    {
        DisplayedLoaded = 0; DisplayedSpare = 0; DisplayedLeft = 0; DisplayedRight = 0;
        bDual = False; bMelee = False;
        WeaponLine = "UNARMED";
        AmmoLine = "NO ACTIVE WEAPON";
    }

    ActionLine = WaveLine;
    if (ActionLine == "")
    {
        if (Rig.bHolstered) ActionLine = "HOLSTERED";
        else if (DisplayedGun != None && DisplayedGun.bIsReloading) ActionLine = "RELOADING";
        else ActionLine = "READY";
    }

    Combined = WeaponLine $ "|" $ VitalLine $ "|" $ AmmoLine $ "|" $ ActionLine $ "|" $ HoverPad $ "|" $ Rig.bFlashlightOn $ "|" $ Rig.PC.bBehindView $ "|" $ bBossActive;
    if (Combined != PreviousText)
    { PreviousText = Combined; Surface.Revision++; TextureUpdates++; }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Ink, Accent, BorderRed, PadFill, PadEdge;
    local int I;
    local string Labels[5];
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;
    Ink = MakeColor(236, 240, 244);
    BorderRed = MakeColor(188, 26, 30);
    Accent = MakeColor(58, 212, 152);
    if (DisplayedHealth <= 30 || bBossActive) Accent = MakeColor(238, 62, 58);

    // Horzine Biotech tactical Wrist PDA surface
    Tex.DrawTile(0, 0, 512, 256, 0, 0, 1, 1, White, MakeColor(10, 12, 16));
    Tex.DrawTile(0, 0, 512, 44, 0, 0, 1, 1, White, MakeColor(18, 12, 14));
    Tex.DrawTile(0, 0, 512, 4, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(0, 0, 7, 256, 0, 0, 1, 1, White, Accent);
    Tex.DrawTile(0, 252, 512, 4, 0, 0, 1, 1, White, BorderRed);

    DrawFittedText(Tex, 18, 4, 476, 38, WeaponLine, KFBodyFont, Ink);

    DrawFittedText(Tex, 18, 46, 476, 28, VitalLine, TextFont, Ink);
    Tex.DrawTile(18, 78, 476, 8, 0, 0, 1, 1, White, MakeColor(36, 40, 48));
    Tex.DrawTile(18, 78, 476 * HealthFraction, 8, 0, 0, 1, 1, White, Accent);
    DrawFittedText(Tex, 18, 92, 476, 34, AmmoLine, TextFont, MakeColor(210, 218, 226));
    DrawFittedText(Tex, 18, 130, 476, 36, ActionLine, TextFont, Accent);
    Tex.DrawTile(14, 174, 484, 2, 0, 0, 1, 1, White, MakeColor(62, 26, 30));

    // 5 physical poke buttons along bottom of Wrist PDA
    Labels[0] = "MENU";
    Labels[1] = "PERK";
    Labels[2] = "DOSH";
    if (Rig != None && Rig.bFlashlightOn) Labels[3] = "LIT*";
    else Labels[3] = "LITE";
    if (Rig != None && Rig.PC != None && Rig.PC.bBehindView) Labels[4] = "3RD*";
    else Labels[4] = "3RD";

    for (I = 0; I < 5; I++)
    {
        PadFill = MakeColor(22, 26, 32);
        PadEdge = BorderRed;
        if (HoverPad == I)
        {
            PadFill = MakeColor(146, 26, 30);
            PadEdge = MakeColor(255, 210, 110);
        }
        Tex.DrawTile(14 + I * 98, 186, 92, 56, 0, 0, 1, 1, White, MakeColor(52, 56, 64));
        Tex.DrawTile(16 + I * 98, 188, 88, 52, 0, 0, 1, 1, White, PadFill);
        Tex.DrawTile(16 + I * 98, 188, 6, 52, 0, 0, 1, 1, White, PadEdge);
        DrawFittedText(Tex, 24 + I * 98, 188, 78, 52, Labels[I], SmallFont, Ink, True);
    }
}

simulated function Destroyed()
{
    if (TraderArrow != None) { TraderArrow.Destroy(); TraderArrow = None; }
    Skins[0] = None;
    if (Surface != None) { Surface.Client = None; Level.ObjectPool.FreeObject(Surface); Surface = None; }
    if (PanelMaterial != None) PanelMaterial.Material = None;
    PanelMaterial = None; White = None; DisplayedGun = None; Rig = None;
    Super.Destroyed();
}

defaultproperties
{
    DisplayWidthMetres=0.15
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
