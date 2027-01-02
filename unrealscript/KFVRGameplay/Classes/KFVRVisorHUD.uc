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
var string VisorWaveLine, VisorFireModeLine;
var float NextVisorBossScanTime;
var KFMonster CachedVisorBoss;

static function string FireModeLabelFor(KFWeapon W)
{
    if (W == None) return "";
    if (KFMeleeGun(W) != None || W.Class == class'Frag' || Syringe(W) != None || Welder(W) != None)
        return "";
    if (KSGShotgun(W) != None)
    {
        if (KSGShotgun(W).bWideSpread) return "WIDE CHOKE";
        return "TIGHT CHOKE";
    }
    if (M14EBRBattleRifle(W) != None)
    {
        if (M14EBRBattleRifle(W).bLaserActive) return "SEMI  |  LASER";
        return "SEMI-AUTO";
    }
    if (Dualies(W) != None) return "SEMI-AUTO";
    if (W.GetFireMode(0) != None)
    {
        if (W.GetFireMode(0).bWaitForRelease) return "SEMI-AUTO";
        return "FULL-AUTO";
    }
    return "";
}

static function float WidthForSize(int SizeMode)
{
    // Large (4) = 100% (0.72m), Medium (3) = 75% (0.54m), Small (2) = 50% (0.36m), Smallest (1) = 35% (0.25m)
    if (SizeMode == 1) return 0.25;
    if (SizeMode == 2) return 0.36;
    if (SizeMode == 3) return 0.54;
    if (SizeMode >= 4) return 0.72;
    return 0.0;
}

// Pure testable head-local offset (X=forward, Y=right, Z=up in metres) for Simplified Visor HUD:
// anchored cleanly in the bottom-left quadrant of the player's view (negative Y, negative Z).
static function vector SimplifiedVisorOffsetM(int SizeMode)
{
    local float LeftM;
    LeftM = 0.27;
    if (SizeMode == 1) LeftM = 0.29;
    else if (SizeMode >= 4) LeftM = 0.22;
    return vect(0.92, 0.0, -0.25) - vect(0.0, 1.0, 0.0) * LeftM;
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
    local vector HX, HY, HZ, Pos, OffM, VFront, VRight, VUp;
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
        || Rig.IsModalMenuOpen()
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

    // Classic Full HUD stays lower-center; Simplified HUD anchors cleanly to the bottom-left
    // of the player's view, angled gently inward toward the eyes for effortless peripheral glance!
    WidthM = WidthForSize(SizeMode);
    RenderedVisorSize = SizeMode;
    bRenderedSimplified = Rig.bCfgVisorSimplified;
    if (bRenderedSimplified)
    {
        OffM = SimplifiedVisorOffsetM(SizeMode);
        Pos = Rig.Tracking.HeadPosition + (HX * OffM.X + HY * OffM.Y + HZ * OffM.Z) * Units;
        VFront = Normal(-HX * 0.94 + HY * 0.30 + HZ * 0.22);
        VRight = Normal(-HY - VFront * (-HY dot VFront));
        VUp = Normal(HZ - VFront * (HZ dot VFront));
        VisorRot = OrthoRotation(VFront, VRight, VUp);
    }
    else
    {
        Pos = Rig.Tracking.HeadPosition + (HX * 0.94 - HZ * 0.25) * Units;
        VisorRot = OrthoRotation(-HX, -HY, HZ);
        VisorRot.Pitch += 2200;
    }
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
        VisorFireModeLine = FireModeLabelFor(DisplayedGun);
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
        VisorFireModeLine = "";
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
        $ "|" $ DisplayedCashAmount $ "|" $ WeaponLine $ "|" $ AmmoLine $ "|" $ VisorFireModeLine
        $ "|" $ VisorWaveLine $ "|" $ bRenderedSimplified $ "|" $ RenderedVisorSize;
    if (Combined != PreviousText)
    {
        PreviousText = Combined;
        Surface.Revision++;
        TextureUpdates++;
    }
}

simulated function DrawHudBox(ScriptedTexture Tex, int X, int Y, int W, int H, color EdgeCol, color FillCol)
{
    if (KFHudBoxTex != None && KFHudBoxTex.USize > 0 && KFHudBoxTex.VSize > 0)
    {
        // Authentic 1:1 stock Killing Floor 1 Hud_Box_128x64 weathered slate panel!
        Tex.DrawTile(X, Y, W, H, 0, 0, KFHudBoxTex.USize, KFHudBoxTex.VSize, KFHudBoxTex, MakeColor(210, 206, 198));
        Tex.DrawTile(X + 4, Y + 3, W - 8, 2, 0, 0, 1, 1, White, EdgeCol);
    }
    else
    {
        Tex.DrawTile(X, Y, W, H, 0, 0, 1, 1, White, FillCol);
        Tex.DrawTile(X, Y, W, 3, 0, 0, 1, 1, White, EdgeCol);
        Tex.DrawTile(X, Y + H - 3, W, 3, 0, 0, 1, 1, White, EdgeCol);
        Tex.DrawTile(X, Y, 3, H, 0, 0, 1, 1, White, EdgeCol);
        Tex.DrawTile(X + W - 3, Y, 3, H, 0, 0, 1, 1, White, EdgeCol);
    }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Crimson, DarkGlass, DigitRed, OliveGrey, BrassCol, BoneInk, HpCol;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    // Pure black is 100% transparent under FB_Translucent!
    Tex.DrawTile(0, 0, 1024, 256, 0, 0, 1, 1, White, MakeColor(0, 0, 0));

    // Exact 1:1 stock HUDKillingFloor.uc colors: blood-crimson digits (255,64,64), bone icons, olive-grey labels!
    Crimson   = MakeColor(186, 36, 32);
    DarkGlass = MakeColor(22, 18, 17);
    DigitRed  = MakeColor(246, 68, 64);
    BoneInk   = MakeColor(238, 236, 224);
    OliveGrey = MakeColor(175, 176, 158);
    BrassCol  = MakeColor(214, 182, 114);
    HpCol     = DigitRed;
    if (DisplayedHealth <= 30) HpCol = MakeColor(255, 42, 38);

    // Simplified Visor HUD Style: full-width authentic KF1 Health, Armor & Ammo Hud_Box_128x64 cards ONLY!
    if (bRenderedSimplified)
    {
        // Health box (left)
        DrawHudBox(Tex, 14, 52, 304, 168, Crimson, DarkGlass);
        if (IconHealth != None)
            Tex.DrawTile(32, 86, 56, 56, 0, 0, IconHealth.USize, IconHealth.VSize, IconHealth, BoneInk);
        else
            DrawFittedText(Tex, 32, 86, 56, 56, "+", KFTitleFont, BoneInk, True);
        DrawFittedText(Tex, 96, 68, 206, 98, string(DisplayedHealth), KFTitleFont, HpCol, True);
        DrawKFProgressBar(Tex, 32, 182, 268, 18, HealthFraction, HpCol);

        // Armor box (middle)
        DrawHudBox(Tex, 336, 52, 304, 168, Crimson, DarkGlass);
        if (IconShield != None)
            Tex.DrawTile(354, 86, 56, 56, 0, 0, IconShield.USize, IconShield.VSize, IconShield, BoneInk);
        else
            DrawFittedText(Tex, 354, 86, 56, 56, "AR", KFSubFont, BoneInk, True);
        DrawFittedText(Tex, 418, 68, 206, 98, string(DisplayedArmor), KFTitleFont, DigitRed, True);
        DrawKFProgressBar(Tex, 354, 182, 268, 18, ArmorFraction, OliveGrey);

        // Ammo box (right) using stock KillingFloorHUD.HUD.Hud_Bullets icon!
        DrawHudBox(Tex, 658, 52, 352, 168, Crimson, DarkGlass);
        if (IconBullets != None)
            Tex.DrawTile(674, 86, 56, 56, 0, 0, IconBullets.USize, IconBullets.VSize, IconBullets, BoneInk);
        if (VisorFireModeLine != "")
        {
            DrawFittedText(Tex, 736, 62, 262, 92, AmmoLine, KFTitleFont, DigitRed, True);
            DrawFittedText(Tex, 736, 158, 262, 46, VisorFireModeLine, KFBodyFont, BrassCol, True);
        }
        else
        {
            DrawFittedText(Tex, 736, 76, 262, 112, AmmoLine, KFTitleFont, DigitRed, True);
        }
        return;
    }

    // Top thin Wave / Zeds / Trader bar (center) with stock HUD_Bio_Circle emblem!
    if (VisorWaveLine != "")
    {
        DrawHudBox(Tex, 248, 10, 528, 58, Crimson, DarkGlass);
        if (KFBioCircleTex != None)
            Tex.DrawTile(262, 17, 44, 44, 0, 0, KFBioCircleTex.USize, KFBioCircleTex.VSize, KFBioCircleTex, DigitRed);
        DrawFittedText(Tex, 312, 14, 448, 50, VisorWaveLine, KFBodyFont, BoneInk, True);
    }

    // Bottom 1:1 classic KF1 Hud_Box_128x64 stat row: [HP] [ARMOR] [WEIGHT]  [£ DOSH] [WEAPON / AMMO]
    // 1. Health
    DrawHudBox(Tex, 12, 84, 178, 152, Crimson, DarkGlass);
    if (IconHealth != None)
        Tex.DrawTile(24, 102, 48, 48, 0, 0, IconHealth.USize, IconHealth.VSize, IconHealth, BoneInk);
    else
        DrawFittedText(Tex, 24, 102, 48, 48, "+", KFTitleFont, BoneInk, True);
    DrawFittedText(Tex, 76, 94, 104, 68, string(DisplayedHealth), KFTitleFont, HpCol, True);
    DrawKFProgressBar(Tex, 24, 180, 154, 16, HealthFraction, HpCol);
    DrawFittedText(Tex, 24, 202, 154, 26, "HEALTH", SmallFont, OliveGrey, True);

    // 2. Armor
    DrawHudBox(Tex, 202, 84, 178, 152, Crimson, DarkGlass);
    if (IconShield != None)
        Tex.DrawTile(214, 102, 48, 48, 0, 0, IconShield.USize, IconShield.VSize, IconShield, BoneInk);
    else
        DrawFittedText(Tex, 214, 102, 48, 48, "AR", KFSubFont, BoneInk, True);
    DrawFittedText(Tex, 266, 94, 104, 68, string(DisplayedArmor), KFTitleFont, DigitRed, True);
    DrawKFProgressBar(Tex, 214, 180, 154, 16, ArmorFraction, OliveGrey);
    DrawFittedText(Tex, 214, 202, 154, 26, "ARMOR", SmallFont, OliveGrey, True);

    // 3. Weight
    DrawHudBox(Tex, 392, 84, 148, 152, Crimson, DarkGlass);
    if (IconWeight != None)
        Tex.DrawTile(442, 96, 48, 48, 0, 0, IconWeight.USize, IconWeight.VSize, IconWeight, BoneInk);
    DrawFittedText(Tex, 400, 150, 132, 48, VisorWeight $ "/" $ VisorMaxWeight, KFSubFont, DigitRed, True);
    DrawFittedText(Tex, 400, 202, 132, 26, "WEIGHT", SmallFont, OliveGrey, True);

    // 4. Dosh (£)
    DrawHudBox(Tex, 552, 84, 166, 152, Crimson, DarkGlass);
    if (IconDosh != None)
        Tex.DrawTile(611, 96, 48, 48, 0, 0, IconDosh.USize, IconDosh.VSize, IconDosh, BoneInk);
    DrawFittedText(Tex, 560, 150, 150, 48, string(DisplayedCashAmount), KFSubFont, DigitRed, True);
    DrawFittedText(Tex, 560, 202, 150, 26, "DOSH", SmallFont, OliveGrey, True);

    // 5. Weapon & Ammo
    DrawHudBox(Tex, 730, 84, 282, 152, Crimson, DarkGlass);
    if (IconBullets != None)
        Tex.DrawTile(744, 102, 44, 44, 0, 0, IconBullets.USize, IconBullets.VSize, IconBullets, BoneInk);
    DrawFittedText(Tex, 792, 98, 208, 50, WeaponLine, TextFont, BoneInk, False);
    DrawFittedText(Tex, 744, 146, 256, 52, AmmoLine, KFTitleFont, DigitRed, True);
    if (VisorFireModeLine != "")
        DrawFittedText(Tex, 744, 200, 256, 30, VisorFireModeLine, TextFont, BrassCol, True);
    else
        DrawFittedText(Tex, 744, 206, 256, 24, "AMMO", SmallFont, OliveGrey, True);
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
