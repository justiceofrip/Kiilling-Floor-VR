// Interactive 3D Shooting Range Target for the KFVR Firing Range & Testing Cheats.
// Accepts real bullet, shotgun, explosive, and VR melee hits, flashes damage &
// HEADSHOT feedback on a crisp Horzine bullseye plate, tips down when destroyed,
// and pops back up automatically after 2.2 seconds!
class KFVRRangeTarget extends Actor;

var ScriptedTexture Surface;
var ConstantColor White, StandColor;
var FinalBlend PanelMaterial;
var Font TitleFont, BodyFont, SmallFont;
var KFVRHoloFrame StandPost;
var Sound HitSound, HeadshotSound, DownSound, UpSound;

var int MaxHP, CurHP, LastDamage, TotalHits, HeadshotHits, HitSeq, LastSeenHitSeq;
var float RangeMetres, HitFlashUntil, KnockdownUntil, KickAngle, CurrentTilt;
var bool bLastHeadshot, bKnockedDown, bVisualsInit;
var rotator UprightRot;
var string PrevState;

replication
{
    reliable if (bNetDirty && Role == ROLE_Authority)
        MaxHP, CurHP, LastDamage, bLastHeadshot, bKnockedDown, RangeMetres, UprightRot, HitSeq;
}

static function bool IsHeadshotHit(float HitZ, float TargetZ, float TargetHalfHeight)
{
    if (TargetHalfHeight <= 1.0) return False;
    return (HitZ - TargetZ) >= TargetHalfHeight * 0.42;
}

simulated function color MakeColor(byte R, byte G, byte B)
{
    local color C;
    C.R = R; C.G = G; C.B = B; C.A = 255;
    return C;
}

simulated function EnsureTargetVisuals()
{
    local vector FX, FY, FZ;
    if (bVisualsInit || Level.NetMode == NM_DedicatedServer) return;
    if (Level.ObjectPool == None) return;
    bVisualsInit = True;

    TitleFont = Font(DynamicLoadObject("ROFontsTwo.ROArial24DS", class'Font', True));
    BodyFont = Font(DynamicLoadObject("ROFonts.ROBtsrmVr18", class'Font', True));
    SmallFont = Font(DynamicLoadObject("ROFonts.ROBtsrmVr12", class'Font', True));
    if (BodyFont == None) BodyFont = class'HUDKillingFloor'.static.LoadMenuFontStatic(1);
    if (BodyFont == None) BodyFont = class'HUDKillingFloor'.static.LoadMenuFontStatic(0);
    if (TitleFont == None) TitleFont = BodyFont;
    if (SmallFont == None) SmallFont = BodyFont;

    HitSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    HeadshotSound = Sound(DynamicLoadObject("KF_InventorySnd.Cash_Pickup", class'Sound', True));
    DownSound = Sound(DynamicLoadObject("KF_9MMSnd.9mm_Reload_074", class'Sound', True));
    UpSound = Sound(DynamicLoadObject("KF_9MMSnd.9mm_Select", class'Sound', True));

    if (Level.ObjectPool != None && Surface == None)
    {
        Surface = ScriptedTexture(Level.ObjectPool.AllocateObject(class'ScriptedTexture'));
        if (Surface != None)
        {
            White = new(None) class'ConstantColor';
            White.Color = MakeColor(255, 255, 255);
            Surface.SetSize(256, 512);
            Surface.Client = self;
            PanelMaterial = new(None) class'FinalBlend';
            PanelMaterial.Material = Surface;
            PanelMaterial.FrameBufferBlending = FB_Overwrite;
            PanelMaterial.ZTest = True;
            PanelMaterial.ZWrite = True;
            PanelMaterial.TwoSided = True;
            Skins[0] = PanelMaterial;
        }
    }
    if (StandPost == None || StandPost.bDeleteMe)
    {
        StandColor = new(None) class'ConstantColor';
        StandColor.Color = MakeColor(36, 40, 46);
        StandPost = Spawn(class'KFVRHoloFrame', self);
        if (StandPost != None)
        {
            GetAxes(UprightRot, FX, FY, FZ);
            StandPost.Skins[0] = StandColor;
            StandPost.bUnlit = False;
            StandPost.AmbientGlow = 18;
            StandPost.SetLocation(Location - FZ * 42.0 - FX * 3.0);
            StandPost.SetRotation(UprightRot);
            StandPost.SetDrawScale(0.18);
            StandPost.SetDrawScale3D(vect(1.0, 0.35, 1.9));
            StandPost.bHidden = False;
        }
    }
    bHidden = False;
    RefreshTexture();
}

simulated function PostNetBeginPlay()
{
    Super.PostNetBeginPlay();
    if (RangeMetres < 1.0) RangeMetres = 12.0;
    LastSeenHitSeq = HitSeq;
    EnsureTargetVisuals();
}

function InitializeTarget(float DistM, rotator FacingRot)
{
    RangeMetres = FMax(1.0, DistM);
    UprightRot = FacingRot;
    UprightRot.Pitch = 0;
    UprightRot.Roll = 0;
    SetRotation(UprightRot);

    CurHP = MaxHP;
    LastDamage = 0;
    bLastHeadshot = False;
    bKnockedDown = False;
    KickAngle = 0.0;
    CurrentTilt = 0.0;
    HitSeq = 0;
    LastSeenHitSeq = 0;
    bHidden = False;
    EnsureTargetVisuals();
    NetUpdateTime = Level.TimeSeconds - 1.0;
    RefreshTexture();
}

simulated function RefreshTexture()
{
    local string S;
    if (Surface == None) return;
    S = CurHP $ "|" $ LastDamage $ "|" $ bLastHeadshot $ "|" $ bKnockedDown $ "|" $ int(RangeMetres) $ "|" $ (Level.TimeSeconds < HitFlashUntil);
    if (S != PrevState)
    {
        PrevState = S;
        Surface.Revision++;
    }
}

event TakeDamage(int Damage, Pawn EventInstigator, vector HitLocation, vector Momentum, class<DamageType> DamageType, optional int HitIndex)
{
    local bool bHead;
    local int Applied;
    if (Role < ROLE_Authority || bKnockedDown || Damage <= 0) return;

    bHead = IsHeadshotHit(HitLocation.Z, Location.Z, CollisionHeight);
    if (bHead)
    {
        Applied = Damage * 2;
        HeadshotHits++;
    }
    else
    {
        Applied = Damage;
    }

    TotalHits++;
    LastDamage = Applied;
    bLastHeadshot = bHead;
    HitFlashUntil = Level.TimeSeconds + 0.45;
    CurHP = Max(0, CurHP - Applied);
    KickAngle = FMin(KickAngle + 3400.0, 6200.0);
    HitSeq++;

    if (CurHP <= 0)
    {
        bKnockedDown = True;
        KnockdownUntil = Level.TimeSeconds + 2.2;
        if (DownSound != None) PlaySound(DownSound, SLOT_Interact, 1.1, , 450.0);
    }
    else if (bHead && HeadshotSound != None)
    {
        PlaySound(HeadshotSound, SLOT_Interact, 1.2, , 450.0);
    }
    else if (HitSound != None)
    {
        PlaySound(HitSound, SLOT_Interact, 1.0, , 450.0);
    }

    NetUpdateTime = Level.TimeSeconds - 1.0;
    RefreshTexture();
}

simulated function Tick(float Delta)
{
    local float TargetTilt;
    local rotator R;

    if (Level.NetMode != NM_DedicatedServer && !bVisualsInit)
        EnsureTargetVisuals();

    if (Role == ROLE_Authority)
    {
        if (bKnockedDown && Level.TimeSeconds >= KnockdownUntil)
        {
            bKnockedDown = False;
            CurHP = MaxHP;
            LastDamage = 0;
            bLastHeadshot = False;
            KickAngle = 0.0;
            HitSeq++;
            if (UpSound != None) PlaySound(UpSound, SLOT_Interact, 0.9, , 400.0);
            NetUpdateTime = Level.TimeSeconds - 1.0;
            RefreshTexture();
        }
    }
    else if (HitSeq != LastSeenHitSeq)
    {
        LastSeenHitSeq = HitSeq;
        if (bKnockedDown)
        {
            HitFlashUntil = Level.TimeSeconds + 0.45;
            if (DownSound != None) PlaySound(DownSound, SLOT_Interact, 1.1, , 450.0);
        }
        else if (LastDamage > 0)
        {
            HitFlashUntil = Level.TimeSeconds + 0.45;
            KickAngle = FMin(KickAngle + 3400.0, 6200.0);
            if (bLastHeadshot && HeadshotSound != None) PlaySound(HeadshotSound, SLOT_Interact, 1.2, , 450.0);
            else if (HitSound != None) PlaySound(HitSound, SLOT_Interact, 1.0, , 450.0);
        }
        else
        {
            KickAngle = 0.0;
            if (UpSound != None) PlaySound(UpSound, SLOT_Interact, 0.9, , 400.0);
        }
        RefreshTexture();
    }

    if (HitFlashUntil > 0.0 && Level.TimeSeconds >= HitFlashUntil)
    {
        HitFlashUntil = 0.0;
        RefreshTexture();
    }

    KickAngle = FMax(0.0, KickAngle - Delta * 14000.0);
    if (bKnockedDown) TargetTilt = 14800.0;
    else TargetTilt = KickAngle;

    CurrentTilt += (TargetTilt - CurrentTilt) * FClamp(Delta * 14.0, 0.0, 1.0);
    R = UprightRot;
    R.Pitch = int(CurrentTilt);
    SetRotation(R);
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Bg, Accent, Ink, HeadCol, RingCol, HpCol;
    local float HpFrac;
    local string StatusTag;
    if (Tex != Surface || White == None || BodyFont == None) return;

    Bg = MakeColor(18, 21, 26);
    if (Level.TimeSeconds < HitFlashUntil)
    {
        if (bLastHeadshot) Bg = MakeColor(102, 20, 22);
        else Bg = MakeColor(34, 48, 62);
    }
    Accent = MakeColor(196, 32, 36);
    Ink = MakeColor(240, 244, 248);
    HeadCol = MakeColor(218, 42, 42);
    RingCol = MakeColor(225, 228, 232);
    HpFrac = FClamp(float(CurHP) / FMax(1.0, float(MaxHP)), 0.0, 1.0);
    HpCol = MakeColor(56, 224, 136);
    if (HpFrac < 0.5) HpCol = MakeColor(248, 190, 56);
    if (HpFrac < 0.25) HpCol = MakeColor(238, 56, 52);

    // Outer Horzine steel border & backing
    Tex.DrawTile(0, 0, 256, 512, 0, 0, 1, 1, White, Accent);
    Tex.DrawTile(6, 6, 244, 500, 0, 0, 1, 1, White, Bg);

    // Top distance & HP bar header
    Tex.DrawTile(12, 12, 232, 54, 0, 0, 1, 1, White, MakeColor(12, 14, 18));
    Tex.DrawText(22, 16, int(RangeMetres) $ "M  HP " $ CurHP, SmallFont, Ink);
    Tex.DrawTile(20, 44, 216, 12, 0, 0, 1, 1, White, MakeColor(36, 40, 48));
    Tex.DrawTile(20, 44, 216 * HpFrac, 12, 0, 0, 1, 1, White, HpCol);

    // HEADSHOT target box (top silhouette zone)
    Tex.DrawTile(72, 82, 112, 92, 0, 0, 1, 1, White, RingCol);
    Tex.DrawTile(80, 90, 96, 76, 0, 0, 1, 1, White, MakeColor(24, 26, 32));
    Tex.DrawTile(98, 106, 60, 44, 0, 0, 1, 1, White, HeadCol);
    Tex.DrawText(92, 118, "HEAD", SmallFont, Ink);

    // Torso silhouette & concentric bullseye rings
    Tex.DrawTile(32, 188, 192, 228, 0, 0, 1, 1, White, RingCol);
    Tex.DrawTile(42, 198, 172, 208, 0, 0, 1, 1, White, MakeColor(26, 28, 34));
    Tex.DrawTile(64, 224, 128, 148, 0, 0, 1, 1, White, RingCol);
    Tex.DrawTile(82, 244, 92, 108, 0, 0, 1, 1, White, MakeColor(26, 28, 34));
    Tex.DrawTile(104, 270, 48, 56, 0, 0, 1, 1, White, HeadCol);

    // Live damage readout footer
    Tex.DrawTile(12, 430, 232, 68, 0, 0, 1, 1, White, MakeColor(12, 14, 18));
    if (bKnockedDown) StatusTag = "DOWN! RESETTING";
    else if (LastDamage > 0 && bLastHeadshot) StatusTag = "HEAD -" $ LastDamage $ "!";
    else if (LastDamage > 0) StatusTag = "HIT -" $ LastDamage;
    else StatusTag = "SHOOT TARGET";
    Tex.DrawText(22, 452, StatusTag, BodyFont, Ink);
}

simulated function Destroyed()
{
    if (StandPost != None) { StandPost.Skins[0] = None; StandPost.Destroy(); StandPost = None; }
    StandColor = None;
    Skins[0] = None;
    if (Surface != None) { Surface.Client = None; Level.ObjectPool.FreeObject(Surface); Surface = None; }
    if (PanelMaterial != None) PanelMaterial.Material = None;
    PanelMaterial = None;
    White = None;
    Super.Destroyed();
}

defaultproperties
{
    MaxHP=200
    CurHP=200
    DrawType=DT_StaticMesh
    StaticMesh=StaticMesh'KFVRStatusPanel'
    DrawScale=0.72
    DrawScale3D=(X=1.0,Y=0.76,Z=1.55)
    Style=STY_Normal
    Physics=PHYS_None
    RemoteRole=ROLE_SimulatedProxy
    bAlwaysRelevant=True
    bReplicateMovement=False
    NetUpdateFrequency=15.0
    bUnlit=True
    bCollideActors=True
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    bProjTarget=True
    bUseCylinderCollision=True
    CollisionRadius=24.0
    CollisionHeight=46.0
    bAcceptsProjectors=False
}
