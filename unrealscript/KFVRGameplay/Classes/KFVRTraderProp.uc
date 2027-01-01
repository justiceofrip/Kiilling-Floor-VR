// Interactive 3D static-mesh prop displayed in the VR Trader TV-Static Showcase
// Window or on body holster docks (actual KF1 weapon pickup meshes, ammo crate, vest, medkit).
// Automatically centers every mesh via GetRenderBoundingSphere(), levels every weapon
// pickup in horizontal side-profile orientation, and fits strictly inside the preview window!
class KFVRTraderProp extends Actor;

var float BaseScale, SpinYaw, LastUpdateTime, LocalRadius, LevelAngleDeg;
var vector LocalCenter;
var bool bHighlighted, bEnabledItem, bStandUpright, bZUpShowcase, bHasBounds;

// Pickups already authored standing upright with +Z as UP in their .usx (rolling them -90 deg
// would lay them flat top-down!). Keep +Z upright while aligning their XY barrel broadside.
static function bool PickupIsZUp(name MeshName)
{
    if (MeshName == 'Chainsaw_Pickup' || MeshName == 'ChainsawGold_Pickup') return True;
    if (MeshName == 'crossbow_pickup' || MeshName == 'cheetah_pickup') return True;
    if (MeshName == 'ZED_Pickup') return True;
    return False;
}

// Arsenal-wide audited XY barrel angle (degrees) for every buyable KF1 pickup StaticMesh.
// Brings every weapon pickup (horizontal, vertical-Y, 45-deg diagonal, or flipped) into a
// crisp, level, right-side-up broadside profile inside the Trader TV-Static Preview Window!
static function float PickupLevelAngleDeg(name MeshName)
{
    // Exact +180-flipped vertical/angled pickups (orient barrel horizontal, sights/optics UP, mag/grip DOWN)
    if (MeshName == 'Mp5_Pickup' || MeshName == 'MP5_CAMO_Pickup') return 107.9;
    if (MeshName == 'MKB42_Pickup') return 114.2;
    if (MeshName == 'MP7_Pickup') return 96.7;
    if (MeshName == 'KSG_Pickup') return 109.8;
    if (MeshName == 'Steampunk_Thompson') return 144.8;
    if (MeshName == 'Fal_Acog_Pickup') return -118.4;
    if (MeshName == 'Flamethrower_pickup' || MeshName == 'FlamethrowerGold_Pickup') return -132.8;
    if (MeshName == 'M79_Pickup') return -94.9;

    // Vertical-Y pickups (~+/-80..90 deg)
    if (MeshName == 'AA12_Pickup' || MeshName == 'AA12Gold_Pickup') return 85.5;
    if (MeshName == 'SCAR_Pickup') return 86.9;
    if (MeshName == 'M32_MGL_Pickup' || MeshName == 'M32_MGL_CAMO_Pickup') return 88.3;
    if (MeshName == 'MAC10_Pickup') return 87.5;
    if (MeshName == 'Kriss_Pickup') return 85.9;
    if (MeshName == 'scythe_pickup') return 86.7;
    if (MeshName == 'Potato') return 90.0;

    // Steep diagonal pickups (~60..72 deg)
    if (MeshName == 'M4M203_Pickup') return 116.8;
    if (MeshName == 'M99_Sniper_Pickup') return -62.7;
    if (MeshName == 'flaregun_pickup') return -62.4;

    // 45-deg diagonal pickups (~32..50 deg)
    if (MeshName == 'TrenchGun_Pickup') return 48.6;
    if (MeshName == 'Benelli_Pickup') return 48.5;
    if (MeshName == 'M4_Pickup' || MeshName == 'M4_CAMO_Pickup') return 47.7;
    if (MeshName == 'Jackhammer') return 47.1;
    if (MeshName == 'deagle_pickup') return 44.5;
    if (MeshName == 'Vlad9000_Pickup') return 42.8;
    if (MeshName == 'M7A3_Pickup') return 40.1;
    if (MeshName == 'Grenade') return 40.0;
    if (MeshName == 'Knife_pickup') return 39.2;
    if (MeshName == 'boomstick_pickup') return 38.9;
    if (MeshName == 'double9mm_pickup') return 30.5;
    if (MeshName == 'crossbow_pickup') return 33.5;
    if (MeshName == 'Pipebomb_Pickup') return 32.3;
    if (MeshName == 'Thompson_Drum') return -45.7;
    if (MeshName == 'BlowerThrower_pickup') return -43.1;
    if (MeshName == 'Dwarven_Axe_Pickup') return -41.0;

    // Mildly angled pickups (~2..30 deg) — pistols leveled directly along their top slide/barrel!
    if (MeshName == 'SniperRifle') return 22.8;
    if (MeshName == 'HandcannonGold_Pickup') return 21.5;
    if (MeshName == 'LeverAction_pickup') return 16.3;
    if (MeshName == 'LAW_Pickup') return 15.7;
    if (MeshName == 'revolver_Pickup') return -16.6;
    if (MeshName == 'HuskGun_Pickup') return -22.0;
    if (MeshName == 'machette_pickup') return -21.5;
    if (MeshName == 'AK47_pickup') return -20.9;
    if (MeshName == 'Katana_Pickup') return -20.5;
    if (MeshName == '9mm_Pickup') return -17.9;
    if (MeshName == 'Axe_Pickup') return -17.5;
    if (MeshName == 'thompson_pickup') return -17.2;
    if (MeshName == 'SealSqueal_Pickup') return -16.8;
    if (MeshName == 'Claymore_Pickup') return -15.9;
    if (MeshName == 'SeekerSix_Pickup') return -14.7;
    if (MeshName == 'ZEDV2_Pickup') return -14.4;
    if (MeshName == 'Bullpup_Pickup') return -14.2;
    if (MeshName == 'cheetah_pickup') return -13.0;
    if (MeshName == 'Chainsaw_Pickup' || MeshName == 'ChainsawGold_Pickup') return -9.6;
    if (MeshName == 'shotgun_pickup' || MeshName == 'shotgun_CAMO_Pickup') return 6.7;
    if (MeshName == 'ZED_Pickup') return 6.6;
    if (MeshName == 'M14_EBR_Pickup') return -2.5;
    if (MeshName == 'MK23_Pickup') return -15.5;

    // Near-zero horizontal pickups
    return 0.0;
}

static function float ComputeFitScale(float InLocalRadius, float TargetRadiusUU, float FallbackScale)
{
    if (InLocalRadius > 0.5 && InLocalRadius < 5000.0 && TargetRadiusUU > 0.5)
        return FClamp(TargetRadiusUU / InLocalRadius, 0.04, 2.20);
    return FClamp(FallbackScale, 0.05, 2.20);
}

simulated function SetupMesh(StaticMesh SM, float DesiredScale, optional bool bKeepFlat)
{
    local plane Bounds;
    if (SM == None)
    {
        SetStaticMesh(None);
        bHasBounds = False;
        bHidden = True;
        return;
    }
    SetDrawType(DT_StaticMesh);
    SetStaticMesh(SM);
    Skins.Length = 0;
    BaseScale = FClamp(DesiredScale, 0.05, 2.5);
    bStandUpright = !bKeepFlat;
    bZUpShowcase = PickupIsZUp(SM.Name);
    LevelAngleDeg = PickupLevelAngleDeg(SM.Name);

    // Measure exact mesh center & bounding radius at identity so showcase weapons spin dead-center
    // and never clip outside the Trader TV-static preview bounding box!
    SetLocation(vect(0, 0, 0));
    SetRotation(rot(0, 0, 0));
    SetDrawScale(1.0);
    SetDrawScale3D(vect(1.0, 1.0, 1.0));
    Bounds = GetRenderBoundingSphere();
    LocalCenter.X = Bounds.X;
    LocalCenter.Y = Bounds.Y;
    LocalCenter.Z = Bounds.Z;
    LocalRadius = Bounds.W;
    bHasBounds = (LocalRadius > 0.5 && LocalRadius < 5000.0);

    SetDrawScale(BaseScale);
    bUnlit = False;
    AmbientGlow = 85;
    bHidden = False;
}

simulated function ApplySkins(array<Material> InSkins)
{
    Skins = InSkins;
}

simulated function ResetSpin()
{
    SpinYaw = 0.0;
    LastUpdateTime = Level.TimeSeconds;
}

// Showcase update inside the framed Trader TV-Static Preview Window:
// Centers the bounding sphere strictly at WindowCenter and scales to FitRadiusUU so NO
// part of any weapon can ever clip into the menu or escape the inner bezel at any spin angle!
simulated function UpdateShowcase(vector WindowCenter, rotator MonitorRot, float FitRadiusUU, float Delta, bool bAvailable)
{
    local vector TF, TR, TU, AX, AY, AZ, CenteredPos;
    local rotator SpinRot, FinalRot;
    local float RealDt, Rad, C, S, Sc;
    if (StaticMesh == None) { bHidden = True; return; }
    bHidden = False;
    bHighlighted = True;
    bEnabledItem = bAvailable;
    if (LastUpdateTime > 0.0 && Level.TimeSeconds >= LastUpdateTime)
        RealDt = FClamp((Level.TimeSeconds - LastUpdateTime) / FMax(Level.TimeDilation, 0.1), 0.001, 0.05);
    else
        RealDt = FClamp(Delta, 0.001, 0.03);
    LastUpdateTime = Level.TimeSeconds;

    // Smooth calm showroom turntable (~30 deg/sec starting in broadside profile!)
    SpinYaw += RealDt * 5460.0;
    if (SpinYaw >= 65536.0) SpinYaw -= 65536.0;

    SpinRot.Yaw = (MonitorRot.Yaw + int(SpinYaw)) & 65535;
    SpinRot.Pitch = 0;
    SpinRot.Roll = 0;
    GetAxes(SpinRot, TF, TR, TU);

    if (bStandUpright && bZUpShowcase)
    {
        // Already Z-up in .usx (Chainsaw, Crossbow, Buzzsaw, ZED Gun): keep local +Z straight UP (TU)
        // while aligning local horizontal barrel (cos A, sin A, 0) broadside along TR!
        Rad = LevelAngleDeg * (3.14159265 / 180.0);
        C = Cos(Rad);
        S = Sin(Rad);
        AX = Normal(TR * C + TF * S);
        AY = Normal(TR * S - TF * C);
        AZ = Normal(AX cross AY);
        FinalRot = OrthoRotation(AX, AY, AZ);
    }
    else if (bStandUpright)
    {
        // Flat in XY in .usx: map local barrel (cos A, sin A, 0) -> TR (broadside across TV screen!)
        // and local top/sights vector (-sin A, cos A, 0) -> TU (+Z upright!).
        Rad = LevelAngleDeg * (3.14159265 / 180.0);
        C = Cos(Rad);
        S = Sin(Rad);
        AX = Normal(TR * C - TU * S);
        AY = Normal(TR * S + TU * C);
        AZ = Normal(AX cross AY);
        FinalRot = OrthoRotation(AX, AY, AZ);
    }
    else
    {
        FinalRot = OrthoRotation(TF, TR, TU);
    }

    if (bHasBounds)
        Sc = ComputeFitScale(LocalRadius, FitRadiusUU, BaseScale);
    else
        Sc = BaseScale;

    if (bHasBounds)
        CenteredPos = WindowCenter - ((LocalCenter * Sc) >> FinalRot);
    else
        CenteredPos = WindowCenter;

    SetDrawScale(Sc);
    SetDrawScale3D(vect(1.0, 1.0, 1.0));
    SetRotation(FinalRot);
    SetLocation(CenteredPos);
    if (bAvailable) AmbientGlow = 108;
    else AmbientGlow = 42;
}

simulated function UpdateProp(vector WorldPos, rotator BaseRot, float Delta, bool bHover, bool bAvailable)
{
    local float TargetR;
    TargetR = 10.0;
    if (bHover) TargetR = 10.2;
    UpdateShowcase(WorldPos, BaseRot, TargetR, Delta, bAvailable);
}

defaultproperties
{
    bStandUpright=True
    DrawType=DT_StaticMesh
    Physics=PHYS_None
    RemoteRole=ROLE_None
    bCollideActors=False
    bCollideWhenPlacing=False
    bBlockActors=False
    bBlockPlayers=False
    bCollideWorld=False
    bAcceptsProjectors=False
    bHidden=True
}
