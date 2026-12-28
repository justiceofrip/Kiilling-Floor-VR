// Toggleable floating transparent classic Killing Floor 1 Visor HUD.
// Projects classic red-bordered KF1 vitals (Health, Armor, Weight, Dosh,
// Weapon + Ammo, and Wave / Zeds) onto a translucent lower-center plane
// that gently follows your view yaw without obstructing weapon sights.
class KFVRVisorHUD extends KFVRStatusDisplay;

var Texture IconHealth, IconShield, IconWeight, IconDosh, IconBullets;
var int VisorYaw;
var bool bYawInit;
var int VisorWeight, VisorMaxWeight, RenderedVisorSize;
var bool bRenderedSimplified;
var string VisorWaveLine;
var float NextVisorBossScanTime;
var KFMonster CachedVisorBoss;

static function float WidthForSize(int SizeMode)
{
    // Large (3) = 100% (0.72m), Medium (2) = 75% (0.54m), Small (1) = 50% (0.36m)
    if (SizeMode == 1) return 0.36;
    if (SizeMode == 2) return 0.54;
    if (SizeMode >= 3) return 0.72;
    return 0.0;
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(1024, 256);
    PanelMaterial.FrameBufferBlending = FB_Translucent;
    PanelMaterial.ZTest = False;
    PanelMaterial.ZWrite = False;
    PanelMaterial.TwoSided = True;

    IconHealth  = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Medical_Cross", class'Texture', True));
    IconShield  = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Shield", class'Texture', True));
    IconWeight  = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Weight", class'Texture', True));
    IconDosh    = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Pound_Symbol", class'Texture', True));
    IconBullets = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Bullets", class'Texture', True));
    return True;
}

simulated function HideDisplay()
{
    bHidden = True;
}

simulated function UpdateVisor(float RealDelta)
{
    local vector HX, HY, HZ, Pos;
    local rotator HeadRot, TargetRot, VisorRot;
    local int TargetYaw, DeltaYaw, SizeMode;
    local float Units, Alpha, WidthM;
    local KFHumanPawn KFP;
    local KFGameReplicationInfo KFGRI;
    local KFMonster M;
    local KFVRTrackedDualies D;
    local int BossPct;
    local string Combined;

    SizeMode = 0;
    if (Rig != None) SizeMode = Rig.EffectiveVisorSize();
    if (Rig == None || SizeMode <= 0 || Rig.PC == None || Rig.PC.Pawn == None || Surface == None
        || !Rig.Active() || Rig.Tracking.UnitsPerMetre < 1.0
        || (Rig.VRMenu != None && Rig.VRMenu.bOpen)
        || (Rig.Trader != None && Rig.Trader.bOpen)
        || (Rig.WeaponWheel != None && Rig.WeaponWheel.bOpen))
    {
        bHidden = True;
        return;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    if ((Rig.Tracking.Flags & 64) != 0) HeadRot = Rig.Tracking.HeadRotation;
    else HeadRot = Rig.GetTorsoRotation();

    // Smoothly track HMD yaw (clamped +/- 28 deg so rapid flicks never lose the HUD)
    TargetYaw = HeadRot.Yaw & 65535;
    if (!bYawInit)
    {
        VisorYaw = TargetYaw;
        bYawInit = True;
    }
    else
    {
        DeltaYaw = class'KFVRBodyIKMath'.static.NormalizeAngle(TargetYaw - VisorYaw);
        if (Abs(DeltaYaw) > 5100)
        {
            if (DeltaYaw > 0) VisorYaw = (TargetYaw - 5100) & 65535;
            else VisorYaw = (TargetYaw + 5100) & 65535;
            DeltaYaw = class'KFVRBodyIKMath'.static.NormalizeAngle(TargetYaw - VisorYaw);
        }
        Alpha = FClamp(RealDelta * 7.5, 0.05, 0.65);
        VisorYaw = (VisorYaw + int(float(DeltaYaw) * Alpha)) & 65535;
    }

    TargetRot = rot(0, 0, 0);
    TargetRot.Yaw = VisorYaw;
    TargetRot.Pitch = Clamp(class'KFVRBodyIKMath'.static.NormalizeAngle(HeadRot.Pitch), -9500, 9500);
    GetAxes(TargetRot, HX, HY, HZ);

    // Lower-center transparent HUD strip scaled to Small (50%), Medium (75%), or Large (100%)
    WidthM = WidthForSize(SizeMode);
    RenderedVisorSize = SizeMode;
    bRenderedSimplified = Rig.bCfgVisorSimplified;
    Pos = Rig.Tracking.HeadPosition + (HX * 0.94 - HZ * 0.25) * Units;
    VisorRot = OrthoRotation(-HX, -HY, HZ);
    VisorRot.Pitch += 2200;
    SetLocation(Pos);
    SetRotation(VisorRot);
    SetDrawScale(Units * WidthM / 100.0);
    SetDrawScale3D(vect(1.0, 1.0, 0.50));
    bHidden = False;

    DisplayedHealth = Max(0, Rig.PC.Pawn.Health);
    DisplayedArmor = Max(0, int(Rig.PC.Pawn.ShieldStrength));
    HealthFraction = FClamp(float(DisplayedHealth) / FMax(1.0, Rig.PC.Pawn.HealthMax), 0.0, 1.0);
    ArmorFraction = FClamp(float(DisplayedArmor) / 100.0, 0.0, 1.0);
    if (Rig.PC.PlayerReplicationInfo != None) DisplayedCashAmount = int(Rig.PC.PlayerReplicationInfo.Score);
    else DisplayedCashAmount = 0;

    KFP = KFHumanPawn(Rig.PC.Pawn);
    if (KFP != None)
    {
        VisorWeight = int(KFP.CurrentWeight);
        VisorMaxWeight = Max(1, int(KFP.MaxCarryWeight));
    }
    else
    {
        VisorWeight = 0;
        VisorMaxWeight = 15;
    }

    DisplayedGun = Rig.Gun;
    if (DisplayedGun != None && !Rig.bHolstered)
    {
        WeaponLine = DisplayedGun.ItemName;
        DisplayedLoaded = Max(0, DisplayedGun.MagAmmoRemaining);
        DisplayedSpare = Max(0, DisplayedGun.AmmoAmount(0) - DisplayedLoaded);
        D = KFVRTrackedDualies(DisplayedGun);
        if (D != None)
            AmmoLine = "L:" $ D.LeftLoaded $ " R:" $ D.RightLoaded $ " / " $ Max(0, DisplayedGun.AmmoAmount(0) - D.LeftLoaded - D.RightLoaded);
        else if (Dualies(DisplayedGun) != None && Rig.GenericDual != None && Rig.GenericDual.Gun == DisplayedGun)
            AmmoLine = "L:" $ Rig.GenericDual.LeftLoaded() $ " R:" $ Rig.GenericDual.RightLoaded() $ " / " $ Rig.GenericDual.ReserveAmmo();
        else if (KFVRTrackedSyringe(DisplayedGun) != None || KFVRTrackedWelder(DisplayedGun) != None)
            AmmoLine = int(100.0 * DisplayedGun.ChargeBar()) $ "%";
        else if (DisplayedGun.Class == class'Frag')
            AmmoLine = "x" $ DisplayedGun.AmmoAmount(0);
        else if (KFMeleeGun(DisplayedGun) != None)
            AmmoLine = "MELEE";
        else
            AmmoLine = DisplayedLoaded $ " / " $ DisplayedSpare;
    }
    else
    {
        WeaponLine = "HOLSTERED";
        AmmoLine = "--";
    }

    bBossActive = False;
    VisorWaveLine = "";
    if (CachedVisorBoss != None && (CachedVisorBoss.bDeleteMe || CachedVisorBoss.Health <= 0))
        CachedVisorBoss = None;
    KFGRI = KFGameReplicationInfo(Level.GRI);
    if (KFGRI != None)
    {
        if (CachedVisorBoss == None && (NextVisorBossScanTime <= 0.0 || Level.TimeSeconds >= NextVisorBossScanTime))
        {
            NextVisorBossScanTime = Level.TimeSeconds + 0.25;
            foreach DynamicActors(class'KFMonster', M)
            {
                if (M.Health > 0 && M.IsA('ZombieBoss'))
                {
                    CachedVisorBoss = M;
                    break;
                }
            }
        }
        if (CachedVisorBoss != None && !CachedVisorBoss.bDeleteMe && CachedVisorBoss.Health > 0)
        {
            bBossActive = True;
            BossPct = int(FClamp(float(CachedVisorBoss.Health) / FMax(1.0, CachedVisorBoss.HealthMax), 0.0, 1.0) * 100.0);
        }
        VisorWaveLine = FormatWaveStatus(KFGRI.bWaveInProgress, KFGRI.WaveNumber, KFGRI.FinalWave,
            KFGRI.MaxMonsters, KFGRI.TimeToNextWave, bBossActive, BossPct);
    }

    Combined = DisplayedHealth $ "|" $ DisplayedArmor $ "|" $ VisorWeight $ "/" $ VisorMaxWeight
        $ "|" $ DisplayedCashAmount $ "|" $ WeaponLine $ "|" $ AmmoLine $ "|" $ VisorWaveLine
        $ "|" $ bRenderedSimplified $ "|" $ RenderedVisorSize;
    if (Combined != PreviousText)
    {
        PreviousText = Combined;
        Surface.Revision++;
        TextureUpdates++;
    }
}

simulated function DrawHudBox(ScriptedTexture Tex, int X, int Y, int W, int H, color EdgeCol, color FillCol)
{
    Tex.DrawTile(X, Y, W, H, 0, 0, 1, 1, White, FillCol);
    Tex.DrawTile(X, Y, W, 4, 0, 0, 1, 1, White, EdgeCol);
    Tex.DrawTile(X, Y + H - 4, W, 4, 0, 0, 1, 1, White, EdgeCol);
    Tex.DrawTile(X, Y, 4, H, 0, 0, 1, 1, White, EdgeCol);
    Tex.DrawTile(X + W - 4, Y, 4, H, 0, 0, 1, 1, White, EdgeCol);
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Crimson, DarkGlass, HpCol, ArmorCol, GoldCol, WeightCol, Ink;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    // Pure black is 100% transparent under FB_Translucent!
    Tex.DrawTile(0, 0, 1024, 256, 0, 0, 1, 1, White, MakeColor(0, 0, 0));

    Crimson   = MakeColor(198, 28, 32);
    DarkGlass = MakeColor(24, 8, 10);
    Ink       = MakeColor(244, 246, 250);
    GoldCol   = MakeColor(255, 214, 96);
    ArmorCol  = MakeColor(84, 182, 250);
    WeightCol = MakeColor(232, 186, 110);
    HpCol     = MakeColor(232, 54, 52);
    if (DisplayedHealth > 55) HpCol = MakeColor(66, 224, 144);
    else if (DisplayedHealth > 30) HpCol = MakeColor(246, 188, 56);

    // Simplified Visor HUD Style: compact Health, Armor, and Ammo ONLY with crisp small icons!
    if (bRenderedSimplified)
    {
        // Health pill (left)
        DrawHudBox(Tex, 152, 96, 210, 118, Crimson, DarkGlass);
        if (IconHealth != None)
            Tex.DrawTile(168, 127, 44, 44, 0, 0, IconHealth.USize, IconHealth.VSize, IconHealth, HpCol);
        else
            DrawFittedText(Tex, 168, 127, 44, 44, "+", TitleFont, HpCol, True);
        DrawFittedText(Tex, 218, 114, 132, 70, string(DisplayedHealth), TitleFont, HpCol, True);
        Tex.DrawTile(168, 190, 178, 10, 0, 0, 1, 1, White, MakeColor(40, 16, 18));
        Tex.DrawTile(168, 190, 178.0 * HealthFraction, 10, 0, 0, 1, 1, White, HpCol);

        // Armor pill (middle)
        DrawHudBox(Tex, 378, 96, 210, 118, Crimson, DarkGlass);
        if (IconShield != None)
            Tex.DrawTile(394, 127, 44, 44, 0, 0, IconShield.USize, IconShield.VSize, IconShield, ArmorCol);
        else
            DrawFittedText(Tex, 394, 127, 44, 44, "AR", KFBodyFont, ArmorCol, True);
        DrawFittedText(Tex, 444, 114, 132, 70, string(DisplayedArmor), TitleFont, ArmorCol, True);
        Tex.DrawTile(394, 190, 178, 10, 0, 0, 1, 1, White, MakeColor(18, 30, 44));
        Tex.DrawTile(394, 190, 178.0 * ArmorFraction, 10, 0, 0, 1, 1, White, ArmorCol);

        // Ammo pill (right) with crisp 3-cartridge geometric ammo icon
        DrawHudBox(Tex, 604, 96, 268, 118, Crimson, DarkGlass);
        Tex.DrawTile(620, 140, 8, 28, 0, 0, 1, 1, White, GoldCol);
        Tex.DrawTile(621, 132, 6, 8,  0, 0, 1, 1, White, MakeColor(228, 134, 62));
        Tex.DrawTile(622, 128, 4, 4,  0, 0, 1, 1, White, MakeColor(246, 174, 96));
        Tex.DrawTile(632, 140, 8, 28, 0, 0, 1, 1, White, GoldCol);
        Tex.DrawTile(633, 132, 6, 8,  0, 0, 1, 1, White, MakeColor(228, 134, 62));
        Tex.DrawTile(634, 128, 4, 4,  0, 0, 1, 1, White, MakeColor(246, 174, 96));
        Tex.DrawTile(644, 140, 8, 28, 0, 0, 1, 1, White, GoldCol);
        Tex.DrawTile(645, 132, 6, 8,  0, 0, 1, 1, White, MakeColor(228, 134, 62));
        Tex.DrawTile(646, 128, 4, 4,  0, 0, 1, 1, White, MakeColor(246, 174, 96));
        Tex.DrawTile(618, 170, 36, 4, 0, 0, 1, 1, White, Crimson);
        DrawFittedText(Tex, 666, 118, 194, 72, AmmoLine, TitleFont, MakeColor(255, 240, 188), True);
        return;
    }

    // Top thin Wave / Zeds / Trader bar (center)
    if (VisorWaveLine != "")
    {
        DrawHudBox(Tex, 262, 12, 500, 56, Crimson, DarkGlass);
        DrawFittedText(Tex, 276, 16, 472, 48, VisorWaveLine, KFBodyFont, Ink, True);
    }

    // Bottom classic KF1 stat boxes: [HP] [ARMOR] [WEIGHT]   [DOSH] [WEAPON / AMMO]
    // 1. Health
    DrawHudBox(Tex, 12, 84, 178, 152, Crimson, DarkGlass);
    if (IconHealth != None)
        Tex.DrawTile(24, 102, 48, 48, 0, 0, IconHealth.USize, IconHealth.VSize, IconHealth, HpCol);
    else
        DrawFittedText(Tex, 24, 102, 48, 48, "+", TitleFont, HpCol, True);
    DrawFittedText(Tex, 76, 94, 104, 68, string(DisplayedHealth), TitleFont, HpCol, True);
    Tex.DrawTile(24, 182, 154, 16, 0, 0, 1, 1, White, MakeColor(40, 16, 18));
    Tex.DrawTile(24, 182, 154.0 * HealthFraction, 16, 0, 0, 1, 1, White, HpCol);
    DrawFittedText(Tex, 24, 202, 154, 26, "HEALTH", SmallFont, MakeColor(200, 160, 160), True);

    // 2. Armor
    DrawHudBox(Tex, 202, 84, 178, 152, Crimson, DarkGlass);
    if (IconShield != None)
        Tex.DrawTile(214, 102, 48, 48, 0, 0, IconShield.USize, IconShield.VSize, IconShield, ArmorCol);
    else
        DrawFittedText(Tex, 214, 102, 48, 48, "AR", KFBodyFont, ArmorCol, True);
    DrawFittedText(Tex, 266, 94, 104, 68, string(DisplayedArmor), TitleFont, ArmorCol, True);
    Tex.DrawTile(214, 182, 154, 16, 0, 0, 1, 1, White, MakeColor(18, 30, 44));
    Tex.DrawTile(214, 182, 154.0 * ArmorFraction, 16, 0, 0, 1, 1, White, ArmorCol);
    DrawFittedText(Tex, 214, 202, 154, 26, "ARMOR", SmallFont, MakeColor(160, 194, 224), True);

    // 3. Weight
    DrawHudBox(Tex, 392, 84, 148, 152, Crimson, DarkGlass);
    if (IconWeight != None)
        Tex.DrawTile(442, 96, 48, 48, 0, 0, IconWeight.USize, IconWeight.VSize, IconWeight, WeightCol);
    DrawFittedText(Tex, 400, 150, 132, 48, VisorWeight $ "/" $ VisorMaxWeight, KFBodyFont, WeightCol, True);
    DrawFittedText(Tex, 400, 202, 132, 26, "WEIGHT", SmallFont, MakeColor(210, 182, 140), True);

    // 4. Dosh
    DrawHudBox(Tex, 552, 84, 166, 152, Crimson, DarkGlass);
    if (IconDosh != None)
        Tex.DrawTile(611, 96, 48, 48, 0, 0, IconDosh.USize, IconDosh.VSize, IconDosh, GoldCol);
    DrawFittedText(Tex, 560, 150, 150, 48, string(DisplayedCashAmount), KFBodyFont, GoldCol, True);
    DrawFittedText(Tex, 560, 202, 150, 26, "DOSH", SmallFont, GoldCol, True);

    // 5. Weapon & Ammo
    DrawHudBox(Tex, 730, 84, 282, 152, Crimson, DarkGlass);
    if (IconBullets != None)
        Tex.DrawTile(744, 102, 44, 44, 0, 0, IconBullets.USize, IconBullets.VSize, IconBullets, Crimson);
    DrawFittedText(Tex, 792, 98, 208, 52, WeaponLine, TextFont, Ink, False);
    DrawFittedText(Tex, 744, 152, 256, 56, AmmoLine, TitleFont, MakeColor(255, 240, 188), True);
    DrawFittedText(Tex, 744, 208, 256, 22, "AMMO", SmallFont, MakeColor(214, 150, 150), True);
}

simulated function Destroyed()
{
    IconHealth = None;
    IconShield = None;
    IconWeight = None;
    IconDosh = None;
    IconBullets = None;
    CachedVisorBoss = None;
    Super.Destroyed();
}

defaultproperties
{
    Style=STY_Translucent
}
