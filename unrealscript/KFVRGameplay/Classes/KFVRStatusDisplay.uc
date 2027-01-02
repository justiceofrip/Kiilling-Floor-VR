// Native-world rugged tactile Wrist PDA mounted on the outside of the offhand wrist
// (like a military wristwatch, with an Inside/Outside toggle in PDA Options).
// Features a sculpted 3D rugged housing with 5 raised physical bezel buttons (clicky
// dome-switch audio + strong haptics), a clean main HUD with a literal rotating circular
// Trader compass (tap to preview KF1's red Trader Wisp trail for 4s at any time, beep +
// lighter touch haptic), and a dedicated Options sub-menu for Rig Edit, Perk, Wrist side,
// Visor HUD, and Holographic Sights.
class KFVRStatusDisplay extends Actor;
// KFVRStatusPanel StaticMesh is imported by KFVRNetCrossplay.KFVRHoloFrame (336 bytes) so flat clients don't need KFVRGameplay.u
#exec STATICMESH IMPORT NAME=KFVRWristPDA FILE=Models\KFVRWristPDA.lwo
#exec TEXTURE IMPORT NAME=KFVRWristPDATex FILE=Textures\KFVRWristPDATex.tga GROUP=Textures MIPS=OFF MASKED=0 DXT=1
#exec AUDIO IMPORT FILE=Sounds\KFVRPdaClick.wav NAME=KFVRPdaClick
#exec AUDIO IMPORT FILE=Sounds\KFVRPdaBeep.wav NAME=KFVRPdaBeep

var KFVRWeaponRig Rig;
var ScriptedTexture Surface;
var ConstantColor White;
var FinalBlend PanelMaterial;
var Font KFTitleFont, KFSubFont, TextFont, TitleFont, KFBodyFont, SmallFont, TinyFont;
var KFWeapon DisplayedGun;
var int DisplayedHealth, DisplayedArmor, DisplayedLoaded, DisplayedSpare, DisplayedLeft, DisplayedRight, DisplayedCashAmount;
var int DisplayedWeight, DisplayedMaxWeight;
var int TextureUpdates, RenderCalls;
var Texture KFBorderTex, KFMedBorderTex, KFThinBorderTex, KFInnerBorderTex, KFGrimeTex;
var Texture KFButtonTex, KFButtonHoverTex, KFButtonPressTex, KFButtonDisabledTex;
var Texture KFItemBarTex, KFItemBarHoverTex, KFItemBarDisabledTex;
var Texture KFItemBoxTex, KFItemBoxHoverTex, KFPerkBoxTex, KFPerkBoxUnselTex;
var Texture KFTabTex, KFTabBotTex, KFLogoTex;
var Texture KFHudBoxTex, KFWeapSlotTex, KFWeapSlotSelTex, KFProgressTex, KFBioCircleTex;
var Texture PdaIconHealth, PdaIconShield, PdaIconDosh, PdaIconWeight;
var Material KFLogoMat, KFMenuBgMat;
var bool bDual, bMelee, bBossActive, bTraderOpenNow, bHasTraderTarget;
var float HealthFraction, ArmorFraction, BossFraction, AttachmentError;
var vector ExpectedPosition;
var bool bWristRequested, bDisplayAwake;
var float WristRevealTime, PalmFacing, HeadGaze, HeadDistanceMetres, HeightFromHeadMetres;
var float DisplayWidthMetres;
var string WeaponLine, VitalLine, WaveLine, AmmoLine, ActionLine, TraderLine, PreviousText;

// Physical 3D rugged tactical PDA casing + wrist strap mesh (aligned 1:1 with recessed screen)
var KFVRHoloFrame PdaChassis, PdaStrap;
var FinalBlend PdaBodyMat;
var ConstantColor ChassisColor, StrapColor;

// 3D floating Trader direction arrow (deprecated in favor of literal wrist compass)
var KFVRTraderArrow TraderArrow;

// Physical lower-chin bezel buttons (0=MENU, 1=WISP, 2=DOSH, 3=LITE, 4=OPT/BACK)
// PdaPage: 0=MAIN HUD, 1=OPTIONS (2x3), 2=RIG SUB-MENU (3 tiles), 3=VISOR HUD SUB-MENU (3 tiles)
var int HoverPad, LastHoverPad, HoverTouch, LastHoverTouch, PdaPage;
var bool bOptionsPage, bPokeLatched, bLaserHoverPad, bLaserTrigArmed, bLaserTrigPrev;
var float WristCursorU, WristCursorV;
var KFVRHoloFrame WristPointerBeam;
var ConstantColor WristBeamColor;
var FinalBlend WristBeamMat;
var int PerkIndex;

// Literal rotating circular compass & 4-second on-demand Red Wisp guide preview
var float TraderRelYawDeg, PlayerWorldYawDeg;
var int TraderDistMetres;
var float WispPreviewEndTime, NextWispSpawnTime;
var ShopVolume LastTraderShop;
var Sound SndPhysicalClick, SndTouchBeep;
var float NextBeaconScanTime, NextCompassRedrawTime;
var KFMonster CachedBoss;
var string PreviousCompassKey;

simulated function bool Initialize(KFVRWeaponRig R)
{
    Rig = R;
    // Authentic 1:1 Killing Floor 1 typography (straight from stock KFMod.int & HUDKillingFloor):
    //   - KFFonts.KFBase02DS36 / KFBase02DS24: official KF1 distressed horror header font
    //   - ROFontsTwo.ROArial*DS: crisp drop-shadowed menu/body font (zero low-res 9px pixel font!)
    KFTitleFont = Font(DynamicLoadObject("KFFonts.KFBase02DS36", class'Font', True));
    KFSubFont   = Font(DynamicLoadObject("KFFonts.KFBase02DS24", class'Font', True));
    TitleFont   = Font(DynamicLoadObject("ROFontsTwo.ROArial24DS", class'Font', True));
    KFBodyFont  = Font(DynamicLoadObject("ROFontsTwo.ROArial22DS", class'Font', True));
    TextFont    = Font(DynamicLoadObject("ROFontsTwo.ROArial18DS", class'Font', True));
    SmallFont   = Font(DynamicLoadObject("ROFontsTwo.ROArial14DS", class'Font', True));
    TinyFont    = Font(DynamicLoadObject("ROFontsTwo.ROArial12DS", class'Font', True));
    if (TextFont == None) TextFont = Font(DynamicLoadObject("ROFonts.ROBtsrmVr18", class'Font', True));
    if (TextFont == None) TextFont = class'HUDKillingFloor'.static.LoadMenuFontStatic(0);
    if (TextFont == None) TextFont = class'HUDKillingFloor'.static.LoadSmallFontStatic(0);
    if (TextFont == None) return False;
    if (TitleFont == None) TitleFont = TextFont;
    if (KFBodyFont == None) KFBodyFont = TitleFont;
    if (SmallFont == None) SmallFont = TextFont;
    if (TinyFont == None) TinyFont = SmallFont;
    if (KFSubFont == None) KFSubFont = TitleFont;
    if (KFTitleFont == None) KFTitleFont = KFSubFont;

    Surface = ScriptedTexture(Level.ObjectPool.AllocateObject(class'ScriptedTexture'));
    if (Surface == None) return False;
    White = new(None) class'ConstantColor'; White.Color = MakeColor(255, 255, 255);
    Surface.SetSize(512, 256); Surface.Client = self;
    PanelMaterial = new(None) class'FinalBlend'; PanelMaterial.Material = Surface;
    PanelMaterial.FrameBufferBlending = FB_Overwrite; PanelMaterial.ZTest = True;
    PanelMaterial.ZWrite = True; PanelMaterial.TwoSided = True; Skins[0] = PanelMaterial;

    // Authentic 1:1 stock Killing Floor 1 textured menu chrome (KF_InterfaceArt_tex + InterfaceArt2_tex + KillingFloorHUD)
    KFBorderTex         = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Thick_border", class'Texture', True));
    KFMedBorderTex      = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Med_border", class'Texture', True));
    KFThinBorderTex     = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Thin_border", class'Texture', True));
    KFInnerBorderTex    = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Innerborder", class'Texture', True));
    KFGrimeTex          = Texture(DynamicLoadObject("InterfaceArt2_tex.filmgrain.menu_grime", class'Texture', True));
    KFButtonTex         = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Button", class'Texture', True));
    KFButtonHoverTex    = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.button_Highlight", class'Texture', True));
    KFButtonPressTex    = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.button_pressed", class'Texture', True));
    KFButtonDisabledTex = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.button_Disabled", class'Texture', True));
    KFItemBarTex        = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Item_box_bar", class'Texture', True));
    KFItemBarHoverTex   = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Item_box_bar_Highlighted", class'Texture', True));
    KFItemBarDisabledTex= Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Item_box_bar_Disabled", class'Texture', True));
    KFItemBoxTex        = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Item_box_box", class'Texture', True));
    KFItemBoxHoverTex   = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Item_box_box_Highlighted", class'Texture', True));
    KFPerkBoxTex        = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Perk_box", class'Texture', True));
    KFPerkBoxUnselTex   = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Perk_box_unselected", class'Texture', True));
    KFTabTex            = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Tabdark", class'Texture', True));
    KFTabBotTex         = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Tabdark_Bottom", class'Texture', True));
    KFLogoMat           = Material(DynamicLoadObject("KillingFloorHUD.KFLogoFB", class'Material', True));
    KFLogoTex           = Texture(DynamicLoadObject("KillingFloorHUD.KFStart", class'Texture', True));
    KFHudBoxTex         = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Box_128x64", class'Texture', True));
    KFWeapSlotTex       = Texture(DynamicLoadObject("KillingFloorHUD.HUD.HUD_Rectangel_W_Stroke", class'Texture', True));
    KFWeapSlotSelTex    = Texture(DynamicLoadObject("KillingFloorHUD.HUD.HUD_Rectangel_selected", class'Texture', True));
    KFProgressTex       = Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Progress", class'Texture', True));
    KFBioCircleTex      = Texture(DynamicLoadObject("KillingFloorHud.HUD.HUD_Bio_Circle", class'Texture', True));
    KFMenuBgMat         = UnwrapDrawableMaterial(Material(DynamicLoadObject("KillingFloorHUD.MainMenu.kf_menu_seq", class'Material', True)));
    if (Class == class'KFVRStatusDisplay')
    {
        PdaIconHealth = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Medical_Cross", class'Texture', True));
        PdaIconShield = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Shield", class'Texture', True));
        PdaIconDosh   = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Pound_Symbol", class'Texture', True));
        PdaIconWeight = Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Weight", class'Texture', True));
    }

    // Rugged 3D Wrist PDA casing + 5 raised physical bezel buttons + wrist strap (wrist PDA only)
    if (Class == class'KFVRStatusDisplay')
    {
        SndPhysicalClick = Sound'KFVRPdaClick';
        SndTouchBeep = Sound'KFVRPdaBeep';
        PdaBodyMat = new(None) class'FinalBlend';
        PdaBodyMat.Material = Texture'KFVRWristPDATex';
        PdaBodyMat.FrameBufferBlending = FB_Overwrite;
        PdaBodyMat.ZTest = True;
        PdaBodyMat.ZWrite = True;
        PdaBodyMat.TwoSided = False;

        PdaChassis = Spawn(class'KFVRHoloFrame', self);
        if (PdaChassis != None)
        {
            PdaChassis.SetStaticMesh(StaticMesh'KFVRWristPDA');
            PdaChassis.Skins[0] = PdaBodyMat;
            PdaChassis.bUnlit = False;
            PdaChassis.AmbientGlow = 26;
            PdaChassis.bHidden = True;
        }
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
    HoverPad = -1; LastHoverPad = -1; HoverTouch = -1; LastHoverTouch = -1;
    PdaPage = 0; bOptionsPage = False;
    WristCursorU = -1.0; WristCursorV = -1.0;
    WispPreviewEndTime = -1.0; NextWispSpawnTime = -1.0;
    NextBeaconScanTime = -1.0; NextCompassRedrawTime = -1.0;
    PreviousCompassKey = "";
    return True;
}

// Asymmetric 9-slice renderer matching stock UE2 GUIStyles: preserves Thick_border's
// built-in 48px brushed-steel title bar and Med_border's 32px riveted header band so
// metallic bevel ridges NEVER stretch across panel titles!
simulated function Draw9SliceAsym(ScriptedTexture Tex, Texture Src, int X, int Y, int W, int H,
    int SrcL, int SrcT, int SrcR, int SrcB, int DstL, int DstT, int DstR, int DstB, color Tint)
{
    local int SU, SV, SL, ST, SR, SB, DL, DT, DR, DB, MidW, MidH, SMidU, SMidV;
    if (Tex == None || Src == None || W <= 0 || H <= 0) return;
    SU = Src.USize; SV = Src.VSize;
    if (SU <= 0 || SV <= 0) return;
    SL = Clamp(SrcL, 1, SU / 2 - 1);
    SR = Clamp(SrcR, 1, SU / 2 - 1);
    ST = Clamp(SrcT, 1, SV - 2);
    SB = Clamp(SrcB, 1, SV - ST - 1);
    DL = Clamp(DstL, 1, W / 2 - 1);
    DR = Clamp(DstR, 1, W / 2 - 1);
    DT = Clamp(DstT, 1, H - 2);
    DB = Clamp(DstB, 1, H - DT - 1);
    MidW = W - DL - DR;
    MidH = H - DT - DB;
    SMidU = SU - SL - SR;
    SMidV = SV - ST - SB;

    // 4 sharp corners (top corners preserve Thick_border / Med_border rivets & header bevel!)
    Tex.DrawTile(X,          Y,          DL, DT, 0,       0,       SL, ST, Src, Tint);
    Tex.DrawTile(X + W - DR, Y,          DR, DT, SU - SR, 0,       SR, ST, Src, Tint);
    Tex.DrawTile(X,          Y + H - DB, DL, DB, 0,       SV - SB, SL, SB, Src, Tint);
    Tex.DrawTile(X + W - DR, Y + H - DB, DR, DB, SU - SR, SV - SB, SR, SB, Src, Tint);
    // Top header band & bottom edge
    if (MidW > 0 && SMidU > 0)
    {
        Tex.DrawTile(X + DL, Y,          MidW, DT, SL, 0,       SMidU, ST, Src, Tint);
        Tex.DrawTile(X + DL, Y + H - DB, MidW, DB, SL, SV - SB, SMidU, SB, Src, Tint);
    }
    // Left & right vertical borders
    if (MidH > 0 && SMidV > 0)
    {
        Tex.DrawTile(X,          Y + DT, DL, MidH, 0,       ST, SL, SMidV, Src, Tint);
        Tex.DrawTile(X + W - DR, Y + DT, DR, MidH, SU - SR, ST, SR, SMidV, Src, Tint);
    }
    // Center body fill
    if (MidW > 0 && MidH > 0 && SMidU > 0 && SMidV > 0)
        Tex.DrawTile(X + DL, Y + DT, MidW, MidH, SL, ST, SMidU, SMidV, Src, Tint);
}

// Symmetric 9-slice convenience wrapper for uniform-edge textures (Thin_border, Button, Item_box_bar, Perk_box)
simulated function Draw9Slice(ScriptedTexture Tex, Texture Src, int X, int Y, int W, int H, int SrcEdge, int DstEdge, color Tint)
{
    Draw9SliceAsym(Tex, Src, X, Y, W, H, SrcEdge, SrcEdge, SrcEdge, SrcEdge, DstEdge, DstEdge, DstEdge, DstEdge, Tint);
}

static function Material UnwrapDrawableMaterial(Material M)
{
    local int Depth;
    for (Depth = 0; Depth < 4 && M != None; Depth++)
    {
        if (M.MaterialUSize() > 0 && M.MaterialVSize() > 0) return M;
        if (MaterialSequence(M) != None && MaterialSequence(M).SequenceItems.Length > 0 && MaterialSequence(M).SequenceItems[0].Material != None)
            M = MaterialSequence(M).SequenceItems[0].Material;
        else if (Modifier(M) != None && Modifier(M).Material != None)
            M = Modifier(M).Material;
        else if (Shader(M) != None && Shader(M).Diffuse != None)
            M = Shader(M).Diffuse;
        else break;
    }
    return M;
}

// 1:1 Stock Killing Floor 1 dark brushed-steel window panel using native Thick_border
// with exact asymmetric top header slicing (SrcT=48 -> DstT=HeaderH) so the metallic header
// bar cleanly frames the panel title and NEVER cuts across text!
simulated function DrawClassicKFPanel(ScriptedTexture Tex, int W, int H, int HeaderH)
{
    local color FrameTint;
    if (Tex == None || White == None) return;
    FrameTint = MakeColor(232, 228, 220);

    Tex.DrawTile(0, 0, W, H, 0, 0, 1, 1, White, MakeColor(14, 14, 13));
    if (HeaderH >= 52 && KFBorderTex != None)
    {
        // Thick_border (256x256): top 48px is Tripwire's brushed-steel title header band + ridge!
        Draw9SliceAsym(Tex, KFBorderTex, 0, 0, W, H, 16, 48, 16, 16, 18, HeaderH, 18, 18, FrameTint);
        // Subtle dried-blood hairline resting cleanly right below the metallic header ridge
        Tex.DrawTile(18, HeaderH, W - 36, 2, 0, 0, 1, 1, White, MakeColor(142, 32, 28));
    }
    else if (KFThinBorderTex != None)
    {
        Draw9Slice(Tex, KFThinBorderTex, 0, 0, W, H, 12, 14, MakeColor(210, 206, 198));
        if (HeaderH > 20)
            Tex.DrawTile(18, HeaderH, W - 36, 2, 0, 0, 1, 1, White, MakeColor(142, 32, 28));
    }
    else
    {
        Tex.DrawTile(0, 0, W, 6, 0, 0, 1, 1, White, MakeColor(164, 34, 30));
    }
}

// 1:1 Stock KFMainMenu frameless text-menu row: moody dark glass with subtle horizontal hairline
// separator and Tripwire's signature blood-red highlight sweep (150, 25, 25) ONLY on hover!
simulated function DrawKFMainMenuRow(ScriptedTexture Tex, int X, int Y, int W, int H, bool bHover, optional bool bDisabled)
{
    if (Tex == None || White == None) return;
    if (bHover && !bDisabled)
    {
        // Iconic Killing Floor 1 crimson hover wash (exact KFMainMenu.uc MyOnDraw RGB 150,25,25 feel!)
        Tex.DrawTile(X, Y + 4, W, H - 8, 0, 0, 1, 1, White, MakeColor(92, 20, 19));
        Tex.DrawTile(X, Y + 4, W * 62 / 100, H - 8, 0, 0, 1, 1, White, MakeColor(138, 26, 24));
        if (KFGrimeTex != None)
            Tex.DrawTile(X, Y + 4, W, H - 8, 0, 0, KFGrimeTex.USize, KFGrimeTex.VSize / 4, KFGrimeTex, MakeColor(156, 38, 34));
        Tex.DrawTile(X, Y + 4, 8, H - 8, 0, 0, 1, 1, White, MakeColor(224, 48, 42));
        Tex.DrawTile(X, Y + 4, W, 1, 0, 0, 1, 1, White, MakeColor(186, 48, 44));
        Tex.DrawTile(X, Y + H - 5, W, 1, 0, 0, 1, 1, White, MakeColor(186, 48, 44));
    }
    else
    {
        Tex.DrawTile(X + 6, Y + H - 2, W - 12, 1, 0, 0, 1, 1, White, MakeColor(54, 52, 48));
    }
}

// 1:1 Stock Killing Floor 1 weathered perk XP / progress bar (Innerborder + KF_InterfaceArt_tex.Menu.Progress)
simulated function DrawKFProgressBar(ScriptedTexture Tex, int X, int Y, int W, int H, float Frac, color FillCol)
{
    local int FillW;
    if (Tex == None || White == None || W <= 6 || H <= 4) return;
    Tex.DrawTile(X, Y, W, H, 0, 0, 1, 1, White, MakeColor(14, 14, 13));
    if (KFInnerBorderTex != None)
        Draw9Slice(Tex, KFInnerBorderTex, X, Y, W, H, 4, 4, MakeColor(156, 154, 144));
    else
        Tex.DrawTile(X, Y, W, 1, 0, 0, 1, 1, White, MakeColor(96, 94, 86));
    FillW = int(float(W - 6) * FClamp(Frac, 0.0, 1.0));
    if (FillW > 0)
    {
        if (KFProgressTex != None && KFProgressTex.USize > 0 && KFProgressTex.VSize > 0)
            Tex.DrawTile(X + 3, Y + 3, FillW, H - 6, 0, 0, KFProgressTex.USize, KFProgressTex.VSize, KFProgressTex, FillCol);
        else
            Tex.DrawTile(X + 3, Y + 3, FillW, H - 6, 0, 0, 1, 1, White, FillCol);
    }
}

// 1:1 Stock Killing Floor 1 textured button using native KF_InterfaceArt_tex.Menu.Button /
// button_Highlight / Item_box_bar_Highlighted (zero flat vector stripes, authentic weathered metal!)
// AccentKind: 0=standard weathered steel, 1=primary blood-crimson CTA, 2=weathered brass-gold, 3=dark steel cancel/back
simulated function DrawKFButton(ScriptedTexture Tex, int X, int Y, int W, int H, bool bHover, optional bool bSelected, optional bool bDisabled, optional byte AccentKind)
{
    local Texture UseTex;
    local color Tint;
    if (Tex == None || White == None) return;
    UseTex = KFButtonTex;
    Tint = MakeColor(102, 98, 90);
    if (bDisabled)
    {
        UseTex = KFButtonDisabledTex;
        Tint = MakeColor(96, 94, 88);
    }
    else if (bHover)
    {
        if (KFItemBarHoverTex != None) { UseTex = KFItemBarHoverTex; Tint = MakeColor(232, 206, 204); }
        else { UseTex = KFButtonHoverTex; Tint = MakeColor(214, 152, 118); }
    }
    else if (bSelected)
    {
        if (KFItemBarHoverTex != None) { UseTex = KFItemBarHoverTex; Tint = MakeColor(172, 134, 132); }
        else { UseTex = KFButtonPressTex; Tint = MakeColor(176, 128, 108); }
    }
    else if (AccentKind == 1)
    {
        if (KFItemBarHoverTex != None) { UseTex = KFItemBarHoverTex; Tint = MakeColor(152, 114, 112); }
        else { UseTex = KFButtonTex; Tint = MakeColor(148, 86, 76); }
    }
    else if (AccentKind == 2)
    {
        UseTex = KFButtonHoverTex;
        if (UseTex == None) UseTex = KFButtonTex;
        Tint = MakeColor(176, 148, 102);
    }
    else if (AccentKind == 3)
    {
        UseTex = KFButtonTex;
        Tint = MakeColor(78, 75, 70);
    }

    if (UseTex != None)
    {
        Draw9Slice(Tex, UseTex, X, Y, W, H, 6, 10, Tint);
    }
    else
    {
        Tex.DrawTile(X, Y, W, H, 0, 0, 1, 1, White, MakeColor(74, 70, 66));
        Tex.DrawTile(X + 2, Y + 2, W - 4, H - 4, 0, 0, 1, 1, White, MakeColor(28, 27, 26));
    }
}

// 1:1 Stock Killing Floor 1 chamfered list/trader row using native Item_box_bar / Item_box_bar_Highlighted!
simulated function DrawKFItemBar(ScriptedTexture Tex, int X, int Y, int W, int H, bool bHover, optional bool bSelected, optional bool bDisabled)
{
    local Texture UseTex;
    local color Tint;
    if (Tex == None || White == None) return;
    UseTex = KFItemBarTex;
    Tint = MakeColor(118, 114, 108);
    if (bDisabled)
    {
        UseTex = KFItemBarDisabledTex;
        Tint = MakeColor(86, 84, 80);
    }
    else if (bHover)
    {
        UseTex = KFItemBarHoverTex;
        Tint = MakeColor(228, 198, 196);
    }
    else if (bSelected)
    {
        UseTex = KFItemBarHoverTex;
        Tint = MakeColor(156, 120, 118);
    }
    if (UseTex != None)
        Draw9Slice(Tex, UseTex, X, Y, W, H, 6, 10, Tint);
    else
        DrawKFButton(Tex, X, Y, W, H, bHover, bSelected, bDisabled);
}

// 1:1 Stock Killing Floor 1 framed section box:
//  - With HeaderH >= 24: uses native Med_border (256x256 with real metallic corner rivets, SrcT=32 -> DstT=HeaderH!)
//  - Without header: uses native Thin_border (128x128) or Item_box_box_Highlighted on hover/selected!
simulated function DrawKFSectionBox(ScriptedTexture Tex, int X, int Y, int W, int H, optional int HeaderH, optional bool bHover, optional bool bSelected)
{
    local color Tint;
    if (Tex == None || White == None) return;
    if (HeaderH >= 24 && KFMedBorderTex != None)
    {
        Tint = MakeColor(232, 228, 220);
        if (bHover) Tint = MakeColor(252, 206, 198);
        else if (bSelected) Tint = MakeColor(242, 214, 208);
        Draw9SliceAsym(Tex, KFMedBorderTex, X, Y, W, H, 14, 32, 14, 14, 12, HeaderH, 12, 12, Tint);
        return;
    }
    if (bHover && KFItemBoxHoverTex != None)
    {
        Draw9Slice(Tex, KFItemBoxHoverTex, X, Y, W, H, 6, 10, MakeColor(224, 184, 180));
        return;
    }
    if (bSelected && KFItemBoxHoverTex != None)
    {
        Draw9Slice(Tex, KFItemBoxHoverTex, X, Y, W, H, 6, 10, MakeColor(178, 138, 134));
        return;
    }
    if (KFThinBorderTex != None)
    {
        Draw9Slice(Tex, KFThinBorderTex, X, Y, W, H, 12, 12, MakeColor(214, 210, 202));
        return;
    }
    if (KFInnerBorderTex != None)
    {
        Draw9Slice(Tex, KFInnerBorderTex, X, Y, W, H, 10, 10, MakeColor(200, 196, 188));
        return;
    }
    Tex.DrawTile(X, Y, W, H, 0, 0, 1, 1, White, MakeColor(24, 23, 22));
}

simulated function DrawKFTab(ScriptedTexture Tex, int X, int Y, int W, int H, bool bActive, bool bHover)
{
    local Texture UseTex;
    local color Tint;
    if (Tex == None) return;
    if (bActive || bHover) UseTex = KFPerkBoxTex;
    else UseTex = KFPerkBoxUnselTex;
    Tint = MakeColor(176, 172, 166);
    if (bActive) Tint = MakeColor(222, 186, 182);
    if (bHover) Tint = MakeColor(255, 222, 216);
    if (UseTex != None)
        Draw9Slice(Tex, UseTex, X, Y, W, H, 5, 7, Tint);
    else
        DrawKFButton(Tex, X, Y, W, H, bHover, bActive);
    if (bActive)
        Tex.DrawTile(X + 4, Y + H - 4, W - 8, 3, 0, 0, 1, 1, White, MakeColor(224, 48, 42));
}

simulated function color MakeColor(byte R, byte G, byte B)
{
    local color C;
    C.R = R; C.G = G; C.B = B; C.A = 255; return C;
}

// Clean up glyphs absent from stock KF1 KFFonts/ROFontsTwo bitmap fonts (e.g. '&' renders as '_'
// and '/', '[', ']', '|' render as wide blank holes in KFFonts.KFBase02DS36/24!).
static function string SanitizeKFText(string S, bool bDistressedFont)
{
    local string OutStr, Ch;
    local int I, N;
    OutStr = "";
    N = Len(S);
    for (I = 0; I < N; I++)
    {
        Ch = Mid(S, I, 1);
        if (Ch == "&") OutStr $= "+";
        else if (bDistressedFont && (Ch == "/" || Ch == "|")) OutStr $= "-";
        else if (bDistressedFont && (Ch == "[" || Ch == "]" || Ch == "<" || Ch == ">")) OutStr $= " ";
        else OutStr $= Ch;
    }
    return OutStr;
}

simulated function float FontWidthSafety(Font F)
{
    // UE2.5 ScriptedTexture.TextSize under-reports drop-shadow/kerning advance width on
    // KFFonts.KFBase02DS* (~22%) and ROFontsTwo.ROArial*DS (~12%)!
    if (F != None && (F == KFTitleFont || F == KFSubFont)) return 1.24;
    return 1.14;
}

simulated function Font PickFittingFont(ScriptedTexture Tex, string Text, int MaxW, Font Preferred, out int OutW, out int OutH)
{
    local Font Candidates[7];
    local int I, StartIdx, SafeW;
    local string TestStr;
    Candidates[0] = KFTitleFont;
    Candidates[1] = KFSubFont;
    Candidates[2] = TitleFont;
    Candidates[3] = KFBodyFont;
    Candidates[4] = TextFont;
    Candidates[5] = SmallFont;
    Candidates[6] = TinyFont;
    StartIdx = 4;
    if (Preferred == KFTitleFont) StartIdx = 0;
    else if (Preferred == KFSubFont) StartIdx = 1;
    else if (Preferred == TitleFont) StartIdx = 2;
    else if (Preferred == KFBodyFont) StartIdx = 3;
    else if (Preferred == TextFont) StartIdx = 4;
    else if (Preferred == SmallFont) StartIdx = 5;
    else if (Preferred == TinyFont) StartIdx = 6;
    for (I = StartIdx; I < 7; I++)
    {
        if (Candidates[I] == None) continue;
        TestStr = SanitizeKFText(Text, (Candidates[I] == KFTitleFont || Candidates[I] == KFSubFont));
        Tex.TextSize(TestStr, Candidates[I], OutW, OutH);
        SafeW = int(float(OutW) * FontWidthSafety(Candidates[I]) + 0.5);
        if (SafeW <= MaxW) return Candidates[I];
    }
    for (I = 6; I >= 0; I--)
    {
        if (Candidates[I] != None)
        {
            TestStr = SanitizeKFText(Text, (Candidates[I] == KFTitleFont || Candidates[I] == KFSubFont));
            Tex.TextSize(TestStr, Candidates[I], OutW, OutH);
            return Candidates[I];
        }
    }
    OutW = 0; OutH = 16;
    return TextFont;
}

simulated function DrawFittedText(ScriptedTexture Tex, int X, int Y, int MaxW, int BoxH, string Text, Font Preferred, color Ink, optional bool bCenter, optional bool bRight)
{
    local Font F;
    local int W, H, EffW, DrawX, DrawY;
    local float Safety;
    local string OutText;
    if (Tex == None || Text == "") return;
    F = PickFittingFont(Tex, Text, MaxW, Preferred, W, H);
    if (F == None) return;
    OutText = SanitizeKFText(Text, (F == KFTitleFont || F == KFSubFont));
    Safety = FontWidthSafety(F);
    Tex.TextSize(OutText, F, W, H);
    EffW = int(float(W) * Safety + 0.5);
    while (EffW > MaxW && Len(OutText) > 4)
    {
        OutText = Left(OutText, Len(OutText) - 2);
        Tex.TextSize(OutText $ "...", F, W, H);
        EffW = int(float(W) * Safety + 0.5);
        if (EffW <= MaxW) { OutText = OutText $ "..."; break; }
    }
    if (bCenter) DrawX = X + Max(0, (MaxW - EffW) / 2);
    else if (bRight) DrawX = X + Max(0, MaxW - EffW);
    else DrawX = X;
    DrawY = Y + Max(0, (BoxH - H) / 2);
    Tex.DrawText(DrawX, DrawY, OutText, F, Ink);
}

simulated function HideDisplay()
{
    bHidden = True; bWristRequested = False; bDisplayAwake = False; WristRevealTime = -1.0;
    PalmFacing = 0.0; HeadGaze = 0.0;
    HoverPad = -1; LastHoverPad = -1; HoverTouch = -1; LastHoverTouch = -1;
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

static function string ShortPerkNameAt(int Idx)
{
    Idx = Idx % 7;
    if (Idx < 0) Idx += 7;
    if (Idx == 0) return "SHARP";
    if (Idx == 1) return "COMM";
    if (Idx == 2) return "SUPP";
    if (Idx == 3) return "ZERK";
    if (Idx == 4) return "MEDIC";
    if (Idx == 5) return "FIRE";
    return "DEMO";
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

static function string FormatWeightLine(int CurWeight, int MaxWeight)
{
    return "WT " $ Max(0, CurWeight) $ "/" $ Max(1, MaxWeight);
}

// Compute outside-of-wrist (dorsal wristwatch) or inside-of-wrist PDA orientation basis.
// Screen +U runs left-to-right along -Right; screen +V runs top-to-bottom along -Up.
static function ComputeWristFrame(rotator OffhandRot, bool bLeftHanded, bool bInsideWrist,
    out vector OutFront, out vector OutRight, out vector OutUp)
{
    local vector PX, PY, PZ;
    GetAxes(OffhandRot, PX, PY, PZ);
    if (bInsideWrist)
    {
        if (bLeftHanded)
        {
            OutFront = Normal(-PY * 0.78 + PZ * 0.62);
            OutRight = Normal(PX);
        }
        else
        {
            OutFront = Normal(PY * 0.78 + PZ * 0.62);
            OutRight = Normal(-PX);
        }
    }
    else
    {
        // Outside (dorsal / wristwatch) mount: screen sits on back of wrist, pinky edge = top,
        // thumb edge = bottom chin with 5 raised physical hardware buttons!
        if (bLeftHanded)
        {
            OutFront = Normal(PY * 0.96 - PZ * 0.28);
            OutRight = Normal(PX);
        }
        else
        {
            OutFront = Normal(-PY * 0.96 - PZ * 0.28);
            OutRight = Normal(-PX);
        }
    }
    OutUp = Normal(OutFront cross OutRight);
}

// Pure UV hit-tester for the 2x3 Options sub-menu grid on the 512x256 wrist screen.
static function int OptionsTileAtUV(float U, float V)
{
    local int Col, Row;
    if (U < 0.03 || U > 0.97 || V < 0.18 || V > 0.84) return -1;
    Col = Clamp(int((U - 0.03) / 0.3133), 0, 2);
    Row = Clamp(int((V - 0.18) / 0.33), 0, 1);
    return Row * 3 + Col;
}

// Pure UV hit-tester for the 3-column RIG and VISOR HUD sub-menu pages (tiles 0..2).
static function int SubMenuTileAtUV(float U, float V)
{
    if (U < 0.03 || U > 0.97 || V < 0.22 || V > 0.84) return -1;
    return Clamp(int((U - 0.03) / 0.3133), 0, 2);
}

static function bool IsCompassTouchUV(float U, float V)
{
    return U >= 0.60 && U <= 0.98 && V >= 0.17 && V <= 0.85;
}

simulated function PlayPdaFeedback(bool bPhysicalButton)
{
    local Sound Snd;
    if (Rig == None) return;
    if (bPhysicalButton) Snd = SndPhysicalClick;
    else Snd = SndTouchBeep;
    if (Snd != None && Rig.PC != None && Rig.PC.Pawn != None)
    {
        if (bPhysicalButton) Rig.PC.Pawn.PlaySound(Snd, SLOT_Interact, 0.95, , 80.0);
        else Rig.PC.Pawn.PlaySound(Snd, SLOT_Interact, 0.72, , 80.0);
    }
    // Physical bezel buttons feel crisper & heavier; touchscreen taps feel lighter & snappy.
    if (bPhysicalButton)
    {
        if (Rig.bCfgLeftHanded) { Rig.PulseLeft(0.42, 22); Rig.PulseRight(0.24, 14); }
        else { Rig.PulseRight(0.42, 22); Rig.PulseLeft(0.24, 14); }
    }
    else
    {
        if (Rig.bCfgLeftHanded) { Rig.PulseLeft(0.22, 14); Rig.PulseRight(0.14, 10); }
        else { Rig.PulseRight(0.22, 14); Rig.PulseLeft(0.14, 10); }
    }
}

simulated function SpawnWispTrailPulse()
{
    local ShopVolume TargetShop;
    local Actor PathHit;
    local RedWhisp W;
    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return;
    if (Level.NetMode == NM_Client && Rig.BodyReplica != None)
    {
        Rig.BodyReplica.ServerSpawnPdaWisp();
        return;
    }
    TargetShop = LastTraderShop;
    if (TargetShop == None) return;
    TargetShop.InitTeleports();
    PathHit = None;
    if (TargetShop.TelList.Length > 0 && TargetShop.TelList[0] != None)
        PathHit = Rig.PC.FindPathToward(TargetShop.TelList[0], False);
    if (PathHit == None)
        PathHit = Rig.PC.FindPathToward(TargetShop, False);
    if (PathHit != None)
    {
        W = Spawn(class'RedWhisp', Rig.PC, , Rig.PC.Pawn.Location + vect(0, 0, 16));
        if (W != None) W.Tag = 'KFVRPdaWisp';
    }
}

simulated function TriggerTraderWispPreview(bool bFromPhysicalButton)
{
    WispPreviewEndTime = Level.TimeSeconds + 4.2;
    NextWispSpawnTime = Level.TimeSeconds + 2.0;
    SpawnWispTrailPulse();
    PlayPdaFeedback(bFromPhysicalButton);
}

simulated function UpdateWispPreview()
{
    if (WispPreviewEndTime <= Level.TimeSeconds) return;
    if (NextWispSpawnTime > 0.0 && Level.TimeSeconds >= NextWispSpawnTime)
    {
        SpawnWispTrailPulse();
        NextWispSpawnTime = Level.TimeSeconds + 2.1;
    }
}

// 5 raised physical bezel hardware buttons along the bottom chin of the PDA:
// 0=MENU, 1=DROP (drop current/last held weapon), 2=DOSH, 3=LITE, 4=OPT/BACK
// (Tapping the circular Compass still triggers the 4s Red Trader Wisp trail!)
simulated function ActivatePad(int Pad)
{
    if (Rig == None || Rig.PC == None) return;
    if (Pad == 0)
    {
        PlayPdaFeedback(True);
        Rig.ToggleVRMenu();
    }
    else if (Pad == 1)
    {
        PlayPdaFeedback(True);
        Rig.DropLastHeldWeapon();
    }
    else if (Pad == 2)
    {
        PlayPdaFeedback(True);
        Rig.ThrowDosh();
    }
    else if (Pad == 3)
    {
        PlayPdaFeedback(True);
        Rig.ToggleFlashlight();
    }
    else if (Pad == 4)
    {
        if (PdaPage == 0) PdaPage = 1;
        else if (PdaPage >= 2) PdaPage = 1;
        else PdaPage = 0;
        bOptionsPage = (PdaPage != 0);
        PlayPdaFeedback(True);
    }
}

// Touchscreen tiles inside PDA Options (PdaPage==1), RIG Sub-Menu (PdaPage==2), and VISOR Sub-Menu (PdaPage==3)
simulated function ActivateOptionTile(int Tile)
{
    local KFPlayerController KFPC;
    local KFPlayerReplicationInfo KFPRI;
    if (Rig == None || Rig.PC == None) return;

    if (PdaPage == 2)
    {
        // RIG Sub-Menu: 0=3D RIG EDITOR, 1=BODY RIG ON/OFF, 2=BACK
        if (Tile == 0) Rig.ToggleRigEditMode();
        else if (Tile == 1)
        {
            Rig.bCfgRigDisabled = !Rig.bCfgRigDisabled;
            Rig.SaveConfig();
        }
        else if (Tile == 2) PdaPage = 1;
        bOptionsPage = (PdaPage != 0);
        PlayPdaFeedback(False);
        return;
    }

    if (PdaPage == 3)
    {
        // VISOR HUD Sub-Menu: 0=STYLE (FULL / SIMPLIFIED), 1=SIZE (OFF/SMALL/MED/LARGE), 2=BACK
        if (Tile == 0)
        {
            Rig.bCfgVisorSimplified = !Rig.bCfgVisorSimplified;
            Rig.SaveConfig();
        }
        else if (Tile == 1)
        {
            Rig.CycleVisorSize();
        }
        else if (Tile == 2) PdaPage = 1;
        bOptionsPage = (PdaPage != 0);
        PlayPdaFeedback(False);
        return;
    }

    // Main Options Page (PdaPage == 1)
    if (Tile == 0)
    {
        PdaPage = 2;
    }
    else if (Tile == 1)
    {
        KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
        if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
            PerkIndex = PerkIndexOf(KFPRI.ClientVeteranSkill);
        PerkIndex = (PerkIndex + 1) % 7;
        KFPC = KFPlayerController(Rig.PC);
        if (KFPC != None)
        {
            KFPC.SetSelectedVeterancy(PerkClassAt(PerkIndex));
            KFPC.SelectVeterancy(PerkClassAt(PerkIndex), True);
            KFPC.SaveConfig();
        }
    }
    else if (Tile == 2)
    {
        Rig.bCfgWristInside = !Rig.bCfgWristInside;
        Rig.SaveConfig();
    }
    else if (Tile == 3)
    {
        PdaPage = 3;
    }
    else if (Tile == 4)
    {
        Rig.bCfgHoloSights = !Rig.bCfgHoloSights;
        Rig.SaveConfig();
    }
    else if (Tile == 5)
    {
        Rig.ToggleVoiceQuickMute();
    }
    bOptionsPage = (PdaPage != 0);
    PlayPdaFeedback(False);
}

// Display wakes ONLY when BOTH facing the player's eyes AND inside the player's gaze cone
// (with smooth hysteresis so it never flickers at the edge of your glance).
static function bool ShouldWakePdaDisplay(float FacingDot, float GazeDot, float HeadDistM, bool bWasAwake, bool bInteracting)
{
    if (bInteracting && FacingDot > 0.16 && HeadDistM < 1.05)
        return True;
    if (bWasAwake)
        return FacingDot > 0.22 && GazeDot > 0.56 && HeadDistM < 0.95;
    return FacingDot > 0.42 && GazeDot > 0.72 && HeadDistM < 0.85;
}

static function bool CanPokeWristPDA(bool bDominantEmpty, float DominantIndexCurl, float FacingDot, float HeadDistM)
{
    return bDominantEmpty && DominantIndexCurl < 0.28 && FacingDot > 0.42 && HeadDistM < 0.72;
}

static function bool CanLaserWristPDA(float FacingDot, float HeadDistM, float RayDistM)
{
    return FacingDot > 0.28 && HeadDistM < 0.90 && RayDistM > 0.03 && RayDistM < 0.95;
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

    if (bHidden || Rig == None || !Rig.DominantTracked() || HoverPad >= 0 || HoverTouch >= 0)
    {
        bLaserTrigPrev = False;
        return;
    }

    Units = Rig.Tracking.UnitsPerMetre;
    if (Units < 1.0 || PalmFacing <= 0.28 || HeadDistanceMetres >= 0.90)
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
    // Allow laser to reach smoothly down onto the 5 sculpted lower-chin hardware buttons (V in 1.00..1.38)!
    if (U < 0.0 || U > 1.0 || V < 0.0 || V > 1.38)
    {
        bLaserTrigPrev = False;
        return;
    }

    bLaserHoverPad = True;
    WristCursorU = U;
    WristCursorV = FClamp(V, 0.0, 1.0);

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

    if (V >= 0.85)
    {
        HoverPad = Clamp(int(U * 5.0), 0, 4);
    }
    else if (PdaPage == 1)
    {
        HoverTouch = OptionsTileAtUV(U, V);
    }
    else if (PdaPage >= 2)
    {
        HoverTouch = SubMenuTileAtUV(U, V);
    }
    else if (IsCompassTouchUV(U, V))
    {
        HoverTouch = 10;
    }

    if ((HoverPad != LastHoverPad && HoverPad >= 0) || (HoverTouch != LastHoverTouch && HoverTouch >= 0))
    {
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.10, 8);
        else Rig.PulseRight(0.10, 8);
    }

    Down = Rig.DominantTrigger() > 0.70;
    if (Rig.DominantTrigger() < 0.25) bLaserTrigArmed = True;
    if (bLaserTrigArmed && Down && !bLaserTrigPrev)
    {
        if (HoverPad >= 0)
        {
            bLaserTrigArmed = False;
            Rig.bTriggerArmed = False;
            ActivatePad(HoverPad);
        }
        else if (HoverTouch == 10)
        {
            bLaserTrigArmed = False;
            Rig.bTriggerArmed = False;
            TriggerTraderWispPreview(False);
        }
        else if (HoverTouch >= 0 && HoverTouch <= 5)
        {
            bLaserTrigArmed = False;
            Rig.bTriggerArmed = False;
            ActivateOptionTile(HoverTouch);
        }
    }
    bLaserTrigPrev = Down;
}

simulated function UpdateWristPoke(vector FrontAxis, vector RightAxis, vector UpAxis)
{
    local int I, ClosestPad, TouchHit;
    local float U, W, H, BestD, D, PadX, PadY, PlaneDist, DomIndex, FingerU, FingerV;
    local vector PadPos, FingerPos;
    local bool bAllowed;

    HoverPad = -1;
    HoverTouch = -1;
    if (bHidden || Rig == None || !Rig.DominantTracked()) { bPokeLatched = False; return; }
    if (Rig.bCfgLeftHanded) DomIndex = Rig.Tracking.LeftIndex;
    else DomIndex = Rig.Tracking.RightIndex;

    // Outside-of-wrist mounting prevents accidental bumps during combat; allow deliberate index poke
    // when holstered, OR when holding a gun with index extended & grip/trigger relaxed while looking at watch!
    if (Rig.bHolstered)
        bAllowed = CanPokeWristPDA(True, DomIndex, PalmFacing, HeadDistanceMetres);
    else
        bAllowed = (!Rig.bCfgWristInside && !Rig.bFiring && Rig.DominantTrigger() < 0.22 && Rig.DominantGrip() < 0.35
            && DomIndex < 0.22 && PalmFacing > 0.48 && HeadDistanceMetres < 0.68);
    if (!bAllowed)
    {
        bPokeLatched = False;
        return;
    }

    U = Rig.Tracking.UnitsPerMetre;
    W = DisplayWidthMetres * U;
    H = W * 0.5;
    if (!Rig.bCfgLeftHanded && Rig.RightHand != None && !Rig.RightHand.bHidden && VSize(Rig.RightHand.IndexTipWorld) > 1.0)
        FingerPos = Rig.RightHand.IndexTipWorld;
    else if (Rig.bCfgLeftHanded && Rig.LeftHand != None && !Rig.LeftHand.bHidden && VSize(Rig.LeftHand.IndexTipWorld) > 1.0)
        FingerPos = Rig.LeftHand.IndexTipWorld;
    else
        FingerPos = Rig.DominantHandPosition() + vector(Rig.DominantHandRotation()) * (0.095 * U);

    PlaneDist = (FingerPos - Location) dot FrontAxis;
    if (PlaneDist < -0.020 * U || PlaneDist > 0.058 * U)
    {
        if (Abs(PlaneDist) > 0.048 * U || VSize(FingerPos - Location) > 0.12 * U) bPokeLatched = False;
        return;
    }

    // 1. Test the 5 raised sculpted physical hardware buttons along lower chin (Z = -34.5, X = +4.7)
    BestD = 0.036 * U;
    ClosestPad = -1;
    for (I = 0; I < 5; I++)
    {
        PadX = (0.40 - float(I) * 0.20) * W;
        PadY = -0.345 * W;
        PadPos = Location + RightAxis * PadX + UpAxis * PadY + FrontAxis * (0.047 * W);
        D = VSize(FingerPos - PadPos);
        if (D < BestD) { BestD = D; ClosestPad = I; }
    }
    if (ClosestPad >= 0)
    {
        HoverPad = ClosestPad;
        if (HoverPad != LastHoverPad)
        {
            if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.10, 8);
            else Rig.PulseRight(0.10, 8);
        }
        if (!bPokeLatched && PlaneDist < 0.026 * U && BestD < 0.026 * U)
        {
            bPokeLatched = True;
            ActivatePad(ClosestPad);
        }
        return;
    }

    // 2. Test recessed touchscreen targets (Main Compass Wisp tap, Options 2x3, or Sub-Menu 3 tiles)
    FingerU = 0.5 - ((FingerPos - Location) dot RightAxis) / W;
    FingerV = 0.5 - ((FingerPos - Location) dot UpAxis) / H;
    TouchHit = -1;
    if (PdaPage == 1) TouchHit = OptionsTileAtUV(FingerU, FingerV);
    else if (PdaPage >= 2) TouchHit = SubMenuTileAtUV(FingerU, FingerV);
    else if (IsCompassTouchUV(FingerU, FingerV)) TouchHit = 10;

    if (TouchHit >= 0)
    {
        HoverTouch = TouchHit;
        if (HoverTouch != LastHoverTouch)
        {
            if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.09, 7);
            else Rig.PulseRight(0.09, 7);
        }
        if (!bPokeLatched && PlaneDist < 0.020 * U)
        {
            bPokeLatched = True;
            if (TouchHit == 10) TriggerTraderWispPreview(False);
            else ActivateOptionTile(TouchHit);
        }
        return;
    }

    if (VSize(FingerPos - Location) > 0.095 * U) bPokeLatched = False;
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
    local bool bScanNow;

    bBossActive = False;
    bTraderOpenNow = False;
    bHasTraderTarget = False;
    BossFraction = 0.0;
    WaveLine = "";
    TraderLine = "";
    TraderDistMetres = 0;

    Units = 50.0;
    if (Rig != None && Rig.Tracking.UnitsPerMetre >= 1.0) Units = Rig.Tracking.UnitsPerMetre;

    bScanNow = (NextBeaconScanTime <= 0.0 || Level.TimeSeconds >= NextBeaconScanTime);
    if (bScanNow)
        NextBeaconScanTime = Level.TimeSeconds + 0.25;

    if (CachedBoss != None && (CachedBoss.bDeleteMe || CachedBoss.Health <= 0))
        CachedBoss = None;

    KFGRI = KFGameReplicationInfo(Level.GRI);
    if (KFGRI != None)
    {
        if (CachedBoss == None && bScanNow)
        {
            foreach DynamicActors(class'KFMonster', M)
            {
                if (M.Health > 0 && M.IsA('ZombieBoss'))
                {
                    CachedBoss = M;
                    break;
                }
            }
        }
        if (CachedBoss != None && !CachedBoss.bDeleteMe && CachedBoss.Health > 0)
        {
            bBossActive = True;
            BossFraction = FClamp(float(CachedBoss.Health) / FMax(1.0, CachedBoss.HealthMax), 0.0, 1.0);
            BossPct = int(BossFraction * 100.0);
        }
        TargetShop = KFGRI.CurrentShop;
        bTraderOpenNow = !KFGRI.bWaveInProgress && TargetShop != None;
        WaveLine = FormatWaveStatus(KFGRI.bWaveInProgress, KFGRI.WaveNumber, KFGRI.FinalWave,
            KFGRI.MaxMonsters, KFGRI.TimeToNextWave, bBossActive, BossPct);
    }

    if (TargetShop == None)
    {
        if (LastTraderShop != None && !LastTraderShop.bDeleteMe && !LastTraderShop.bAlwaysClosed && !bScanNow)
            TargetShop = LastTraderShop;
        else if (Rig != None && Rig.PC != None && Rig.PC.Pawn != None && (bScanNow || LastTraderShop == None))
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
    }

    LastTraderShop = TargetShop;
    if (Rig != None)
    {
        RefRot = Rig.GetViewForwardRotation();
        PlayerWorldYawDeg = float(RefRot.Yaw & 65535) * (360.0 / 65536.0);
    }

    if (TargetShop != None && Rig != None && Rig.PC != None && Rig.PC.Pawn != None)
    {
        bHasTraderTarget = True;
        ToShop = TargetShop.Location - Rig.PC.Pawn.Location;
        DistM = int(VSize(ToShop) / Units + 0.5);
        TraderDistMetres = DistM;
        ToShop.Z = 0.0;
        if (VSize(ToShop) > 1.0)
        {
            ShopRot = rotator(ToShop);
            DeltaYaw = Rig.NormalizeYawDelta(ShopRot.Yaw, RefRot.Yaw);
            RelYawDeg = float(DeltaYaw) * (360.0 / 65536.0);
        }
        else RelYawDeg = 0.0;
        TraderRelYawDeg = RelYawDeg;
        TraderLine = FormatTraderCompass(RelYawDeg, DistM, bTraderOpenNow || TargetShop.bCurrentlyOpen);
    }

    if (TraderArrow != None)
        TraderArrow.bHidden = True;
}

simulated function UpdateDisplay()
{
    local vector PX, PY, PZ, Front, Right, Up, ToHead, WristCenter, AnchorPos;
    local float Units, Scale, WispLeft, WristBackM, WristOutM, ArmUnits;
    local rotator PdaRot, AnchorRot;
    local KFVRTrackedDualies D;
    local KFHumanPawn KFP;
    local KFPlayerReplicationInfo KFPRI;
    local KFVRHandVisual OffHand;
    local string Combined, CompassKey;
    local bool bNeedRedraw;

    if (Rig == None || Rig.PC == None || Rig.PC.Pawn == None || Rig.PC.Pawn.Health <= 0 || Surface == None
        || !Rig.bTracking || !Rig.OffhandTracked() || Rig.Tracking.UnitsPerMetre < 1.0
        || Level.TimeSeconds - Rig.LastInputTime > 0.1)
    { HideDisplay(); return; }

    Units = Rig.Tracking.UnitsPerMetre;
    ArmUnits = Units;
    // When Full Body IK is active, wrap the SINGLE Wrist PDA concentrically around the
    // 3P character model's actual live forearm/wrist bone (zero floating, zero mesh clipping)!
    if (Rig.bCfgFullBodyIK && Rig.LocalFullBody != None && Rig.LocalFullBody.bLocalFullBodyActive && Rig.LocalFullBody.bLocalWristValid)
    {
        ArmUnits = FClamp(Rig.LocalFullBody.LocalWristUnits, Units * 0.80, Units * 1.25);
        ComputeWristFrame(Rig.LocalFullBody.LocalWristHandRot, Rig.bCfgLeftHanded, Rig.bCfgWristInside, Front, Right, Up);
        // Project PDA screen normal strictly orthogonal to the actual 3P forearm cylinder axis
        // so the curved watch strap ring is 100% concentric with every character's wrist!
        PX = Rig.LocalFullBody.LocalForeAxis;
        Front = Front - PX * (Front dot PX);
        if (VSize(Front) < 0.05) Front = vect(0, 0, 1) - PX * PX.Z;
        Front = Normal(Front);
        if (Rig.bCfgLeftHanded) Right = PX;
        else Right = -PX;
        Up = Normal(Front cross Right);
        PdaRot = OrthoRotation(Front, Right, Up);
        WristCenter = Rig.LocalFullBody.LocalWristCenter;
        WristOutM = 0.045;
        ExpectedPosition = WristCenter + Front * (WristOutM * ArmUnits);
    }
    else
    {
        // Lock Wrist PDA directly to the posed offhand glove (0-frame lag even while gripping rifles
        // or pumping shotguns!), sized & seated snugly onto the real KF1 NativeHandArm sleeve!
        OffHand = Rig.LeftHand;
        if (Rig.bCfgLeftHanded) OffHand = Rig.RightHand;
        WristOutM = 0.036;
        if (OffHand != None && !OffHand.bHidden && VSize(OffHand.PalmWorld) > 1.0)
        {
            AnchorPos = OffHand.PalmWorld;
            AnchorRot = OffHand.Rotation;
            if (OffHand.bUsingNativeArmMesh)
            {
                // Forearm sleeve stays at true 1.00x unscaled anatomical proportions even with
                // 1.18x scaled hands, so keep Wrist PDA & curved strap locked cleanly to Units!
                ArmUnits = Units;
                WristBackM = 0.064;
                WristOutM = 0.047;
            }
            else if (OffHand.bNativeHandMesh)
            {
                ArmUnits = Units;
                WristBackM = 0.046;
                WristOutM = 0.038;
            }
            else
            {
                // Standalone fallback glove is scaled 1.18x while its ForearmProp cuff stays 1.00x!
                ArmUnits = Units;
                WristBackM = 0.098;
                WristOutM = 0.038;
            }
        }
        else
        {
            AnchorPos = Rig.OffhandPosition();
            AnchorRot = Rig.OffhandRotation();
            WristBackM = 0.068;
        }

        GetAxes(AnchorRot, PX, PY, PZ);
        ComputeWristFrame(AnchorRot, Rig.bCfgLeftHanded, Rig.bCfgWristInside, Front, Right, Up);
        PdaRot = OrthoRotation(Front, Right, Up);

        // Center curved wrist strap seamlessly around the real KF1 forearm sleeve!
        WristCenter = AnchorPos - PX * (WristBackM * ArmUnits);
        ExpectedPosition = WristCenter + Front * (WristOutM * ArmUnits);
    }
    Scale = ArmUnits * DisplayWidthMetres / 100.0;
    SetLocation(ExpectedPosition);
    SetRotation(PdaRot);
    SetDrawScale(Scale);
    AttachmentError = VSize(Location - ExpectedPosition);

    ToHead = Rig.Tracking.HeadPosition - ExpectedPosition;
    HeadDistanceMetres = VSize(ToHead) / Units;
    HeightFromHeadMetres = (-ToHead.Z) / Units;
    if (VSize(ToHead) > 0.01)
    {
        PalmFacing = Front dot Normal(ToHead);
        if ((Rig.Tracking.Flags & 64) != 0)
            HeadGaze = vector(Rig.Tracking.HeadRotation) dot Normal(-ToHead);
        else
            HeadGaze = vector(Rig.GetViewForwardRotation()) dot Normal(-ToHead);
    }
    else
    {
        PalmFacing = 0.0;
        HeadGaze = 0.0;
    }

    if (PdaChassis != None)
    {
        // Sculpted 3D rugged PDA housing + 5 chin buttons + curved strap always stay physically mounted on wrist!
        PdaChassis.SetLocation(ExpectedPosition);
        PdaChassis.SetRotation(PdaRot);
        PdaChassis.SetDrawScale(Scale);
        PdaChassis.SetDrawScale3D(vect(1.0, 1.0, 1.0));
        PdaChassis.bHidden = False;
    }

    bDisplayAwake = ShouldWakePdaDisplay(PalmFacing, HeadGaze, HeadDistanceMetres, bDisplayAwake,
        bLaserHoverPad || HoverPad >= 0 || HoverTouch >= 0);
    if (!bDisplayAwake)
    {
        // Powered-off OLED sleep: keep rugged watch chassis on wrist with dark glass bezel,
        // hide glowing display & skip all redraws/pokes until facing player + gazed at!
        bWristRequested = False;
        bHidden = True;
        HoverPad = -1; LastHoverPad = -1; HoverTouch = -1; LastHoverTouch = -1;
        bPokeLatched = False; bLaserHoverPad = False; WristCursorU = -1.0; WristCursorV = -1.0;
        if (WristPointerBeam != None) WristPointerBeam.bHidden = True;
        UpdateWispPreview();
        return;
    }

    bWristRequested = True;
    bHidden = False;

    UpdateWaveAndTraderBeacon(vect(0, 0, 1));
    UpdateWispPreview();

    UpdateWristPoke(Front, Right, Up);
    UpdateWristLaser(Front, Right, Up);
    LastHoverPad = HoverPad;
    LastHoverTouch = HoverTouch;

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
    KFPRI = KFPlayerReplicationInfo(Rig.PC.PlayerReplicationInfo);
    if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        PerkIndex = PerkIndexOf(KFPRI.ClientVeteranSkill);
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

    WispLeft = FMax(0.0, WispPreviewEndTime - Level.TimeSeconds);
    if (Rig.bRigEditMode)
    {
        if (Rig.RigEditActiveSlot >= 0)
            ActionLine = "RIG: " $ Rig.SlotDisplayName(Rig.RigEditActiveSlot) $ " R=" $ Rig.RigEditActiveRadiusCm $ "cm";
        else
            ActionLine = "RIG EDIT: STICK L/R SPIN";
    }
    else if (WispLeft > 0.05)
        ActionLine = "TRADER WISP GUIDE  " $ int(WispLeft + 0.9) $ "s";
    else if (Rig.bHolstered)
        ActionLine = "PERK: " $ PerkNameAt(PerkIndex) $ "  [HOLSTERED]";
    else
        ActionLine = "PERK: " $ PerkNameAt(PerkIndex);

    bOptionsPage = (PdaPage != 0);
    Combined = WeaponLine $ "|" $ VitalLine $ "|" $ AmmoLine $ "|" $ WaveLine $ "|" $ ActionLine
        $ "|" $ PdaPage $ "|" $ HoverPad $ "|" $ HoverTouch $ "|" $ bLaserHoverPad
        $ "|" $ int(WristCursorU * 128) $ "|" $ int(WristCursorV * 128)
        $ "|" $ TraderDistMetres $ "|" $ int(WispLeft * 4.0) $ "|" $ PerkIndex
        $ "|" $ Rig.bFlashlightOn $ "|" $ Rig.bRigEditMode $ "|" $ Rig.bCfgWristInside
        $ "|" $ Rig.EffectiveVisorSize() $ "|" $ Rig.bCfgVisorSimplified
        $ "|" $ Rig.bCfgRigDisabled $ "|" $ Rig.bCfgHoloSights $ "|" $ bBossActive
        $ "|" $ Rig.CfgVoiceMode $ "|" $ Rig.CfgMicMode $ "|" $ Rig.bVoiceMicMuted $ "|" $ Rig.bVoicePttTransmitting;
    CompassKey = int(TraderRelYawDeg / 4.0) $ "|" $ int(PlayerWorldYawDeg / 8.0);
    bNeedRedraw = False;
    // Skip ALL ScriptedTexture redraws when the wrist watch isn't facing the player's eyes
    // (eliminates mid-frame D3D9On12 render-target switches during full-auto gunfights!),
    // then redraw immediately on the very first frame the player raises/tilts their watch!
    if (TextureUpdates == 0 || PalmFacing > 0.05 || bLaserHoverPad || HoverPad >= 0 || HoverTouch >= 0)
    {
        bNeedRedraw = (Combined != PreviousText) || (TextureUpdates == 0);
        if (!bNeedRedraw && PdaPage == 0 && PalmFacing > 0.15
            && CompassKey != PreviousCompassKey && Level.TimeSeconds >= NextCompassRedrawTime)
        {
            bNeedRedraw = True;
        }
    }
    if (bNeedRedraw)
    {
        PreviousText = Combined;
        PreviousCompassKey = CompassKey;
        NextCompassRedrawTime = Level.TimeSeconds + 0.08;
        Surface.Revision++;
        TextureUpdates++;
    }
}

simulated function DrawCompassSegment(ScriptedTexture Tex, float X0, float Y0, float X1, float Y1, int Thick, color Col)
{
    local int Steps, S;
    local float T, PX, PY;
    Steps = Clamp(int(Sqrt((X1 - X0) * (X1 - X0) + (Y1 - Y0) * (Y1 - Y0)) / 4.0), 2, 18);
    for (S = 0; S <= Steps; S++)
    {
        T = float(S) / float(Steps);
        PX = X0 + (X1 - X0) * T;
        PY = Y0 + (Y1 - Y0) * T;
        Tex.DrawTile(PX - float(Thick) * 0.5, PY - float(Thick) * 0.5, Thick, Thick, 0, 0, 1, 1, White, Col);
    }
}

simulated function DrawLiteralCompass(ScriptedTexture Tex, color BorderRed, color GoldCol, color Ink)
{
    local int I, CX, CY, R, HalfW;
    local float Ang, CA, SA, TipX, TipY, BaseX, BaseY, PerpX, PerpY, WispLeft;
    local float NorthAng, EAng, SAng, WAng, D;
    local color BoxEdge, BoxFill, RingCol, ArrowCol, TickCol, SubCol;
    local string SubLabel;

    WispLeft = FMax(0.0, WispPreviewEndTime - Level.TimeSeconds);
    BoxEdge = MakeColor(84, 24, 28);
    BoxFill = MakeColor(14, 15, 19);
    if (bTraderOpenNow) BoxEdge = GoldCol;
    if (WispLeft > 0.05) { BoxEdge = MakeColor(255, 58, 54); BoxFill = MakeColor(28, 12, 14); }
    if (HoverTouch == 10) { BoxEdge = GoldCol; BoxFill = MakeColor(36, 18, 20); }

    // Compass card frame on right half of main Wrist PDA display (stock KF1 weathered section box)
    DrawKFSectionBox(Tex, 316, 46, 182, 166, 0, HoverTouch == 10, WispLeft > 0.05 || bTraderOpenNow);

    CX = 407; CY = 114; R = 52;
    RingCol = MakeColor(118, 118, 106);
    if (WispLeft > 0.05) RingCol = MakeColor(214, 52, 46);
    else if (bTraderOpenNow) RingCol = GoldCol;

    // Outer circular compass bezel & inner tactical range ring (24 outer + 12 inner dots for low draw cost)
    for (I = 0; I < 24; I++)
    {
        Ang = float(I) * 6.2831853 / 24.0;
        Tex.DrawTile(float(CX) + Sin(Ang) * float(R) - 2.0, float(CY) - Cos(Ang) * float(R) - 2.0, 4, 4, 0, 0, 1, 1, White, RingCol);
        if ((I % 2) == 0)
            Tex.DrawTile(float(CX) + Sin(Ang) * 26.0 - 1.0, float(CY) - Cos(Ang) * 26.0 - 1.0, 2, 2, 0, 0, 1, 1, White, MakeColor(44, 48, 56));
    }

    // 12 o'clock player forward lubber mark at top of compass
    Tex.DrawTile(CX - 3, CY - R - 7, 6, 7, 0, 0, 1, 1, White, Ink);

    // Rotating cardinal markers (N in bright gold, E/S/W ticks) driven by live world yaw
    NorthAng = -PlayerWorldYawDeg * (3.14159265 / 180.0);
    EAng = NorthAng + 1.5707963;
    SAng = NorthAng + 3.14159265;
    WAng = NorthAng - 1.5707963;
    TickCol = MakeColor(145, 152, 165);
    DrawFittedText(Tex, int(float(CX) + Sin(NorthAng) * float(R - 11)) - 8, int(float(CY) - Cos(NorthAng) * float(R - 11)) - 8, 16, 16, "N", TinyFont, GoldCol, True);
    Tex.DrawTile(float(CX) + Sin(EAng) * float(R - 6) - 2, float(CY) - Cos(EAng) * float(R - 6) - 2, 4, 4, 0, 0, 1, 1, White, TickCol);
    Tex.DrawTile(float(CX) + Sin(SAng) * float(R - 6) - 2, float(CY) - Cos(SAng) * float(R - 6) - 2, 4, 4, 0, 0, 1, 1, White, TickCol);
    Tex.DrawTile(float(CX) + Sin(WAng) * float(R - 6) - 2, float(CY) - Cos(WAng) * float(R - 6) - 2, 4, 4, 0, 0, 1, 1, White, TickCol);

    // Bold glowing Trader pointer arrow rotating cleanly to live TraderRelYawDeg (0 = straight ahead up!)
    if (bHasTraderTarget)
    {
        Ang = TraderRelYawDeg * (3.14159265 / 180.0);
        SA = Sin(Ang);
        CA = Cos(Ang);
        PerpX = CA;
        PerpY = SA;
        ArrowCol = MakeColor(246, 44, 48);
        if (bTraderOpenNow || WispLeft > 0.05) ArrowCol = MakeColor(255, 76, 62);

        // Tail + main directional shaft
        DrawCompassSegment(Tex, float(CX) - SA * 14.0, float(CY) + CA * 14.0,
            float(CX) + SA * float(R - 18), float(CY) - CA * float(R - 18), 5, ArrowCol);
        // Solid triangular pointer head (4 crisp tiers)
        TipX = float(CX) + SA * float(R - 7);
        TipY = float(CY) - CA * float(R - 7);
        for (I = 0; I < 4; I++)
        {
            D = float(I) * 3.6;
            HalfW = I * 3 + 2;
            BaseX = TipX - SA * D;
            BaseY = TipY + CA * D;
            DrawCompassSegment(Tex, BaseX - PerpX * float(HalfW), BaseY - PerpY * float(HalfW),
                BaseX + PerpX * float(HalfW), BaseY + PerpY * float(HalfW), 4, ArrowCol);
        }
        // Center pivot cap
        Tex.DrawTile(CX - 4, CY - 4, 8, 8, 0, 0, 1, 1, White, GoldCol);
    }

    // Distance & Tap-for-Wisp prompt cleanly under circular dial
    if (WispLeft > 0.05)
    {
        SubLabel = "WISP ON  " $ int(WispLeft + 0.9) $ "s";
        SubCol = MakeColor(255, 92, 86);
    }
    else if (bHasTraderTarget)
    {
        if (bTraderOpenNow) SubLabel = TraderDistMetres $ "m  TAP:WISP";
        else SubLabel = TraderDistMetres $ "m  TAP:WISP";
        if (HoverTouch == 10 || bTraderOpenNow) SubCol = GoldCol;
        else SubCol = MakeColor(196, 212, 224);
    }
    else
    {
        SubLabel = "NO TRADER";
        SubCol = MakeColor(130, 136, 146);
    }
    DrawFittedText(Tex, 322, 174, 170, 32, SubLabel, SmallFont, SubCol, True);
}

simulated function DrawSubMenuScreen(ScriptedTexture Tex, color BorderRed, color GoldCol, color Ink)
{
    local int I, TX, VisSz;
    local string Titles[3], Vals[3], Subs[3];
    local byte OnFlag[3];
    local color FillCol, EdgeCol, ValCol;

    if (PdaPage == 2)
    {
        Titles[0] = "3D RIG EDITOR";
        if (Rig != None && Rig.bRigEditMode) { Vals[0] = "ACTIVE"; Subs[0] = "TAP TO FINISH"; OnFlag[0] = 2; }
        else { Vals[0] = "LAUNCH"; Subs[0] = "T-POSE MODEL"; OnFlag[0] = 1; }

        Titles[1] = "BODY RIG";
        if (Rig != None && Rig.bCfgRigDisabled) { Vals[1] = "OFF"; Subs[1] = "WHEEL + FRAG/MAG"; OnFlag[1] = 0; }
        else { Vals[1] = "FULL ON"; Subs[1] = "ALL HOLSTERS"; OnFlag[1] = 1; }

        Titles[2] = "BACK";
        Vals[2] = "< OPTIONS";
        Subs[2] = "RETURN";
        OnFlag[2] = 0;
    }
    else
    {
        Titles[0] = "HUD STYLE";
        if (Rig != None && Rig.bCfgVisorSimplified) { Vals[0] = "SIMPLIFIED"; Subs[0] = "BOTTOM-LEFT"; OnFlag[0] = 1; }
        else { Vals[0] = "CLASSIC"; Subs[0] = "FULL KF1 HUD"; OnFlag[0] = 1; }

        VisSz = 0;
        if (Rig != None) VisSz = Rig.EffectiveVisorSize();
        Titles[1] = "HUD SIZE";
        if (VisSz == 0) { Vals[1] = "OFF"; Subs[1] = "TAP TO ENABLE"; OnFlag[1] = 0; }
        else if (VisSz == 1) { Vals[1] = "SMALLEST"; Subs[1] = "35% SCALE"; OnFlag[1] = 1; }
        else if (VisSz == 2) { Vals[1] = "SMALL"; Subs[1] = "50% SCALE"; OnFlag[1] = 1; }
        else if (VisSz == 3) { Vals[1] = "MEDIUM"; Subs[1] = "75% SCALE"; OnFlag[1] = 1; }
        else { Vals[1] = "LARGE"; Subs[1] = "100% SCALE"; OnFlag[1] = 2; }

        Titles[2] = "BACK";
        Vals[2] = "< OPTIONS";
        Subs[2] = "RETURN";
        OnFlag[2] = 0;
    }

    for (I = 0; I < 3; I++)
    {
        TX = 16 + I * 162;
        ValCol = MakeColor(175, 176, 158);
        if (OnFlag[I] == 1) ValCol = MakeColor(236, 234, 220);
        else if (OnFlag[I] == 2) ValCol = GoldCol;
        if (HoverTouch == I) ValCol = MakeColor(255, 255, 255);
        DrawKFButton(Tex, TX, 56, 154, 146, HoverTouch == I, OnFlag[I] != 0, False, OnFlag[I]);
        DrawFittedText(Tex, TX + 8, 66, 138, 30, Titles[I], SmallFont, MakeColor(175, 176, 158), True);
        DrawFittedText(Tex, TX + 8, 104, 138, 42, Vals[I], KFBodyFont, ValCol, True);
        DrawFittedText(Tex, TX + 8, 156, 138, 28, Subs[I], SmallFont, MakeColor(208, 206, 194), True);
    }
}

simulated function DrawOptionsScreen(ScriptedTexture Tex, color BorderRed, color GoldCol, color Ink)
{
    local int I, Col, Row, TX, TY, VisSz;
    local string OptTitles[6], OptVals[6];
    local byte OptOn[6];
    local color FillCol, EdgeCol, ValCol;

    OptTitles[0] = "RIG  >";
    if (Rig != None && Rig.bRigEditMode) { OptVals[0] = "EDITING"; OptOn[0] = 1; }
    else if (Rig != None && Rig.bCfgRigDisabled) { OptVals[0] = "WHEEL ONLY"; OptOn[0] = 0; }
    else { OptVals[0] = "FULL RIG"; OptOn[0] = 1; }

    OptTitles[1] = "PERK";
    OptVals[1] = ShortPerkNameAt(PerkIndex);
    OptOn[1] = 1;

    OptTitles[2] = "WRIST SIDE";
    if (Rig != None && Rig.bCfgWristInside) { OptVals[2] = "INSIDE"; OptOn[2] = 0; }
    else { OptVals[2] = "OUTSIDE"; OptOn[2] = 1; }

    OptTitles[3] = "VISOR HUD  >";
    VisSz = 0;
    if (Rig != None) VisSz = Rig.EffectiveVisorSize();
    if (VisSz == 0) { OptVals[3] = "OFF"; OptOn[3] = 0; }
    else
    {
        if (VisSz == 1) OptVals[3] = "XS ";
        else if (VisSz == 2) OptVals[3] = "SM ";
        else if (VisSz == 3) OptVals[3] = "MD ";
        else OptVals[3] = "LG ";
        if (Rig != None && Rig.bCfgVisorSimplified) OptVals[3] = OptVals[3] $ "SIMP";
        else OptVals[3] = OptVals[3] $ "FULL";
        OptOn[3] = 1;
    }

    OptTitles[4] = "HOLO SIGHT";
    if (Rig != None && Rig.bCfgHoloSights) { OptVals[4] = "3D ON"; OptOn[4] = 1; }
    else { OptVals[4] = "IRONS"; OptOn[4] = 0; }

    OptTitles[5] = "PROX VOICE";
    if (Rig != None && Rig.CfgVoiceMode == 2) { OptVals[5] = "OFF"; OptOn[5] = 0; }
    else if (Rig != None && (Rig.CfgMicMode == 2 || Rig.bVoiceMicMuted)) { OptVals[5] = "MIC MUTED"; OptOn[5] = 0; }
    else if (Rig != None && Rig.CfgMicMode == 1)
    {
        if (Rig.bVoicePttTransmitting) { OptVals[5] = "PTT LIVE"; OptOn[5] = 1; }
        else { OptVals[5] = "CHIN PTT"; OptOn[5] = 0; }
    }
    else if (Rig != None && Rig.CfgVoiceMode == 1) { OptVals[5] = "RADIO LIVE"; OptOn[5] = 1; }
    else { OptVals[5] = "3D LIVE"; OptOn[5] = 1; }

    for (I = 0; I < 6; I++)
    {
        Col = I % 3;
        Row = I / 3;
        TX = 16 + Col * 162;
        TY = 48 + Row * 82;

        ValCol = MakeColor(175, 176, 158);
        if (OptOn[I] != 0) ValCol = GoldCol;
        if (HoverTouch == I) ValCol = MakeColor(255, 255, 255);

        DrawKFButton(Tex, TX, TY, 154, 74, HoverTouch == I, OptOn[I] != 0, False, OptOn[I]);
        DrawFittedText(Tex, TX + 8, TY + 8, 138, 26, OptTitles[I], SmallFont, Ink, True);
        DrawFittedText(Tex, TX + 8, TY + 36, 138, 30, OptVals[I], TextFont, ValCol, True);
    }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Ink, OliveGrey, HpCol, ArmorCol, GoldCol, WeightCol, BorderRed, ShopCol;
    local int I;
    local string Labels[5];
    local bool bPillSelected;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;
    Ink       = MakeColor(236, 234, 220);
    OliveGrey = MakeColor(175, 176, 158);
    BorderRed = MakeColor(196, 40, 36);
    GoldCol   = MakeColor(214, 182, 114);
    WeightCol = MakeColor(198, 186, 152);
    ArmorCol  = MakeColor(175, 176, 158);
    HpCol     = MakeColor(236, 70, 64);
    if (DisplayedHealth <= 30 || bBossActive) HpCol = MakeColor(255, 56, 52);
    ShopCol   = OliveGrey;
    if (Rig != None && Rig.bRigEditMode) ShopCol = GoldCol;
    else if (WispPreviewEndTime > Level.TimeSeconds) ShopCol = MakeColor(240, 78, 72);

    // 1:1 Killing Floor 1 dark weathered steel & film-grain Wrist PDA screen
    Tex.DrawTile(0, 0, 512, 256, 0, 0, 1, 1, White, MakeColor(14, 14, 13));
    if (KFGrimeTex != None)
        Tex.DrawTile(4, 4, 504, 248, 0, 0, KFGrimeTex.USize, KFGrimeTex.VSize, KFGrimeTex, MakeColor(44, 42, 38));
    Tex.DrawTile(4, 4, 504, 36, 0, 0, 1, 1, White, MakeColor(26, 18, 17));
    if (KFThinBorderTex != None)
        Draw9Slice(Tex, KFThinBorderTex, 0, 0, 512, 256, 8, 8, MakeColor(196, 192, 182));
    Tex.DrawTile(6, 40, 500, 2, 0, 0, 1, 1, White, BorderRed);

    if (PdaPage == 1)
    {
        DrawFittedText(Tex, 14, 4, 300, 34, "WRIST PDA OPTIONS", KFSubFont, BorderRed);
        DrawFittedText(Tex, 320, 4, 178, 34, "TAP TILE TO TOGGLE", TinyFont, OliveGrey, False, True);
        DrawOptionsScreen(Tex, BorderRed, GoldCol, Ink);
    }
    else if (PdaPage == 2)
    {
        DrawFittedText(Tex, 14, 4, 260, 34, "RIG SUB-MENU", KFSubFont, BorderRed);
        DrawFittedText(Tex, 276, 4, 222, 34, "OFF KEEPS FRAG + POUCH", TinyFont, OliveGrey, False, True);
        DrawSubMenuScreen(Tex, BorderRed, GoldCol, Ink);
    }
    else if (PdaPage == 3)
    {
        DrawFittedText(Tex, 14, 4, 260, 34, "VISOR HUD MENU", KFSubFont, BorderRed);
        DrawFittedText(Tex, 276, 4, 222, 34, "35 / 50 / 75 / 100%", TinyFont, OliveGrey, False, True);
        DrawSubMenuScreen(Tex, BorderRed, GoldCol, Ink);
    }
    else
    {
        // Header: Weapon + Ammo (left), Weight (middle), £ Dosh (right)
        DrawFittedText(Tex, 12, 4, 244, 34, WeaponLine $ "  " $ AmmoLine, SmallFont, Ink);
        if (PdaIconWeight != None)
            Tex.DrawTile(260, 10, 22, 22, 0, 0, PdaIconWeight.USize, PdaIconWeight.VSize, PdaIconWeight, WeightCol);
        DrawFittedText(Tex, 284, 4, 78, 34, DisplayedWeight $ "/" $ DisplayedMaxWeight, SmallFont, WeightCol);
        if (PdaIconDosh != None)
            Tex.DrawTile(368, 10, 22, 22, 0, 0, PdaIconDosh.USize, PdaIconDosh.VSize, PdaIconDosh, GoldCol);
        DrawFittedText(Tex, 392, 4, 108, 34, string(DisplayedCashAmount), SmallFont, GoldCol, False, True);

        // Left Vitals & Wave Telemetry using authentic KF1 HUD icons & Progress bars!
        if (PdaIconHealth != None)
            Tex.DrawTile(16, 48, 22, 22, 0, 0, PdaIconHealth.USize, PdaIconHealth.VSize, PdaIconHealth, Ink);
        DrawFittedText(Tex, 44, 46, 258, 24, "HEALTH   " $ DisplayedHealth, TextFont, HpCol);
        DrawKFProgressBar(Tex, 16, 73, 286, 15, HealthFraction, HpCol);

        if (PdaIconShield != None)
            Tex.DrawTile(16, 94, 22, 22, 0, 0, PdaIconShield.USize, PdaIconShield.VSize, PdaIconShield, Ink);
        DrawFittedText(Tex, 44, 92, 258, 24, "ARMOR    " $ DisplayedArmor, TextFont, Ink);
        DrawKFProgressBar(Tex, 16, 119, 286, 15, ArmorFraction, ArmorCol);

        if (WaveLine != "")
            DrawFittedText(Tex, 16, 142, 288, 28, WaveLine, SmallFont, Ink);
        DrawFittedText(Tex, 16, 174, 288, 32, ActionLine, SmallFont, ShopCol);

        // Right Column: Literal Rotating Circular Compass (tap to trigger 4s Red Wisp guide!)
        DrawLiteralCompass(Tex, BorderRed, GoldCol, Ink);
    }

    // Bottom hardware-key legend strip using stock 9-slice KF1 dark steel buttons!
    Tex.DrawTile(10, 217, 492, 1, 0, 0, 1, 1, White, MakeColor(148, 34, 30));
    Labels[0] = "MENU";
    Labels[1] = "DROP";
    Labels[2] = "DOSH";
    if (Rig != None && Rig.bFlashlightOn) Labels[3] = "LIT*";
    else Labels[3] = "LITE";
    if (bOptionsPage) Labels[4] = "BACK";
    else Labels[4] = "OPT";

    for (I = 0; I < 5; I++)
    {
        bPillSelected = (I == 3 && Rig != None && Rig.bFlashlightOn) || (I == 4 && bOptionsPage);
        DrawKFButton(Tex, 12 + I * 98, 221, 94, 29, HoverPad == I, bPillSelected);
        DrawFittedText(Tex, 14 + I * 98, 223, 90, 25, Labels[I], SmallFont, Ink, True);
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
    if (PdaBodyMat != None) { PdaBodyMat.Material = None; PdaBodyMat = None; }
    if (WristPointerBeam != None) { WristPointerBeam.Skins[0] = None; WristPointerBeam.Destroy(); WristPointerBeam = None; }
    if (WristBeamMat != None) { WristBeamMat.Material = None; WristBeamMat = None; }
    WristBeamColor = None;
    ChassisColor = None; StrapColor = None;
    KFBorderTex = None; KFMedBorderTex = None; KFThinBorderTex = None; KFInnerBorderTex = None; KFGrimeTex = None;
    KFButtonTex = None; KFButtonHoverTex = None; KFButtonPressTex = None; KFButtonDisabledTex = None;
    KFItemBarTex = None; KFItemBarHoverTex = None; KFItemBarDisabledTex = None;
    KFItemBoxTex = None; KFItemBoxHoverTex = None; KFPerkBoxTex = None; KFPerkBoxUnselTex = None;
    KFTabTex = None; KFTabBotTex = None; KFLogoTex = None; KFLogoMat = None; KFMenuBgMat = None;
    KFHudBoxTex = None; KFWeapSlotTex = None; KFWeapSlotSelTex = None; KFProgressTex = None; KFBioCircleTex = None;
    PdaIconHealth = None; PdaIconShield = None; PdaIconDosh = None; PdaIconWeight = None;
    LastTraderShop = None;
    CachedBoss = None;
    if (TraderArrow != None) { TraderArrow.Destroy(); TraderArrow = None; }
    Skins[0] = None;
    if (Surface != None) { Surface.Client = None; Level.ObjectPool.FreeObject(Surface); Surface = None; }
    if (PanelMaterial != None) PanelMaterial.Material = None;
    PanelMaterial = None; White = None; DisplayedGun = None; Rig = None;
    Super.Destroyed();
}

defaultproperties
{
    DisplayWidthMetres=0.112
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
