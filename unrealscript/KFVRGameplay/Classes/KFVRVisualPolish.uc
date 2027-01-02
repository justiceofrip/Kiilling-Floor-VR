// Client-side VR Visual & Atmosphere Polish controller (lives in KFVRGameplay.u so
// vanilla flatscreen clients NEVER download or run VR visual overrides).
// Fixes classic UE2-in-VR visual artifacts cleanly and reversibly at runtime:
//  1. Replaces flat razor-thin 2D godray / light-shaft planes (VolumetricStreams in
//     West London Church & 8 maps, SpotLightRays across 13 maps, LightStreamTubeLight,
//     Light_Cone, DT_*Godray*, volumetriclight01, ic_lensflare_1) with genuine 3D
//     drifting volumetric dust motes + subtle dynamic window sheen.
//  2. Strips shiny specularity & bright daytime-photo glare from dated perimeter
//     cardboard buildings (BackDrop1/2/4, Skyliner_01) and jagged flat 2D skyline
//     cutout walls (L_SkyLineBox, M_SkyLineBox), tinting them into atmospheric night
//     silhouettes matched to the map's horizon mist.
//  3. Harmonizes overly washed-out SkyZoneInfo fog (e.g. West London's 2500 UU sky
//     fog & 10000 UU far-perimeter zones) so distant horizon edges dissolve smoothly
//     into moody horror fog without hurting playable combat visibility.
//  4. Disables stereo-broken 2D light coronas & harsh strobe/flicker lights.
class KFVRVisualPolish extends Actor;

const MAX_MOTE_CLUSTERS = 10;
const MOTE_CLUSTER_RADIUS = 215.0;

struct GodrayRecord
{
    var StaticMeshActor MeshActor;
    var bool bOrigHidden;
    var EDrawType OrigDrawType;
    var int OrigSkinsLen;
    var Material OrigSkin0;
};

struct FlatSmokeEmitterRecord
{
    var Emitter SmokeActor;
    var int SubIndex;
    var bool bOrigHidden;
    var bool bOrigSubDisabled;
};

struct BackdropRecord
{
    var StaticMeshActor MeshActor;
    var byte Kind; // 1 = perimeter cardboard building, 2 = 2D alpha skyline wall
    var int OrigSkinsLen;
    var Material OrigSkin0;
    var bool bOrigUnlit;
};

struct SkyZoneRecord
{
    var SkyZoneInfo Zone;
    var bool bOrigFog;
    var color OrigColor;
    var float OrigStart;
    var float OrigEnd;
};

struct WorldFogRecord
{
    var ZoneInfo Zone;
    var float OrigEnd;
};

struct LightRecord
{
    var Light LightActor;
    var bool bOrigCorona;
    var ELightType OrigLightType;
};

var bool bScanned;
var bool bPolishActive;
var color MapHorizonFog;

var array<GodrayRecord> Godrays;
var array<FlatSmokeEmitterRecord> FlatSmokeEmitters;
var array<BackdropRecord> Backdrops;
var array<SkyZoneRecord> SkyZones;
var array<WorldFogRecord> LongFogZones;
var array<LightRecord> HarshLights;

var array<KFVRAtmosphereMotes> SpawnedMotes;
var array<KFVRSoftFillLight> SpawnedLights;

var FinalBlend InvisibleGodrayMat;
var ColorModifier BackdropBuildingMat;
var ColorModifier LondonSkylineMat;
var ColorModifier ManorSkylineMat;
var ColorModifier SkylinerMat;

// Pure classifier: returns True ONLY for flat 2D volumetric light-shaft / godray /
// lens-flare planes that break stereo depth in 6DoF VR. Strictly rejects structural
// beams, windows, roads, trays, cones, and physical glowsticks!
static function bool IsFlatLightCardMeshName(string MeshName)
{
    local string U;
    U = Caps(MeshName);
    if (U == "") return False;

    // Exact stock KF1 2D volumetric / light-ray / lens-flare meshes across all 35 maps
    if (InStr(U, "VOLUMETRICSTREAM") >= 0) return True;
    if (InStr(U, "VOLUMETRICLIGHT") >= 0) return True;
    if (InStr(U, "SPOTLIGHTRAY") >= 0) return True;
    if (InStr(U, "LIGHTSTREAMTUBELIGHT") >= 0) return True;
    if (InStr(U, "LIGHT_CONE") >= 0) return True;
    if (InStr(U, "GODRAY") >= 0) return True;
    if (InStr(U, "IC_LENSFLARE") >= 0 || InStr(U, "LENSFLARE") >= 0) return True;

    // Safe generic fallbacks for custom maps (never matches ChurchBeam / factory_beam / Road_Cone / XraySheet)
    if (InStr(U, "LIGHTRAY") >= 0 || InStr(U, "LIGHT_RAY") >= 0) return True;
    if (InStr(U, "LIGHTSHAFT") >= 0 || InStr(U, "LIGHT_SHAFT") >= 0) return True;
    if (InStr(U, "SUNBEAM") >= 0 || InStr(U, "SUNRAY") >= 0) return True;
    return False;
}

// Pure classifier for dated background skyline / cardboard perimeter building meshes:
//  1 = Perimeter low-poly cardboard building blocks (BackDrop1/2/4, Skyliner_01)
//  2 = Giant flat 2D alpha-cutout skyline walls (L_SkyLineBox, M_SkyLineBox)
//  3 = Skybox cloud dome (London_Skybox — kept moving, fog-harmonized via SkyZoneInfo)
//  0 = Normal playable world geometry (strictly untouched!)
static function byte BackdropKindForMeshName(string MeshName)
{
    local string U;
    U = Caps(MeshName);
    if (U == "") return 0;

    if (InStr(U, "BACKDROP1") >= 0 || InStr(U, "BACKDROP2") >= 0 || InStr(U, "BACKDROP4") >= 0
        || InStr(U, "SKYLINER_01") >= 0)
        return 1;
    if (InStr(U, "L_SKYLINEBOX") >= 0 || InStr(U, "M_SKYLINEBOX") >= 0)
        return 2;
    if (InStr(U, "LONDON_SKYBOX") >= 0)
        return 3;
    return 0;
}

// Pure atmospheric silhouette tint derived from the map's horizon fog color so
// dated daytime-photo cardboard facades & cutout skylines recede naturally into night mist.
static function color ComputeSilhouetteTint(color HorizonFog, bool bAlphaCutout)
{
    local color OutCol;
    local float Scale;
    local int R, G, B;
    if (bAlphaCutout) Scale = 0.68;
    else Scale = 0.82;

    R = int(float(HorizonFog.R) * Scale);
    G = int(float(HorizonFog.G) * Scale);
    B = int(float(HorizonFog.B) * Scale);

    // Keep within atmospheric night-silhouette luminance bounds (never pitch black, never washed bright)
    OutCol.R = byte(Clamp(R, 24, 68));
    OutCol.G = byte(Clamp(G, 30, 76));
    OutCol.B = byte(Clamp(B, 36, 86));
    if (bAlphaCutout) OutCol.A = 185;
    else OutCol.A = 255;
    return OutCol;
}

// Pure SkyZone fog color deepening: preserves the map's original mood hue while
// removing washed-out bright 2005 grey-cyan haze on skyboxes (e.g. West London).
static function color ComputeTunedSkyFogColor(color OrigFog)
{
    local color C;
    local int Lum;
    Lum = (int(OrigFog.R) + int(OrigFog.G) + int(OrigFog.B)) / 3;
    if (Lum <= 44) return OrigFog;
    C.R = byte(Clamp(int(float(OrigFog.R) * 0.72), 18, 84));
    C.G = byte(Clamp(int(float(OrigFog.G) * 0.72), 22, 92));
    C.B = byte(Clamp(int(float(OrigFog.B) * 0.74), 26, 100));
    C.A = OrigFog.A;
    return C;
}

// Pure SkyZone distance fog tightening: pulls overly loose miniature skybox fog
// (such as West London's 2500 UU) in to ~1150 UU so sky rings blend seamlessly,
// while leaving already-tight skyboxes (Offices 200 UU, Manor 300 UU) untouched.
static function float ComputeTunedSkyFogEnd(float OrigEnd)
{
    if (OrigEnd > 1400.0 && OrigEnd <= 6000.0)
        return 1150.0;
    return OrigEnd;
}

// Pure far-perimeter outdoor fog cap: tames extreme 10,000 UU edge zones on maps
// like West London down to 4600 UU (matching playable street fog 4500 UU) so
// distant cardboard cutouts dissolve cleanly into fog with zero combat visibility loss.
static function float ComputeTunedWorldFogEnd(float OrigEnd)
{
    if (OrigEnd > 5500.0)
        return 4600.0;
    return OrigEnd;
}

// Pure classifier for oversized indoor spinning flat smoke billboard cards (such as
// West London Church's Emitter24: eight 3-4 m wide rotating KFX.KFSmoke planes right in the nave!).
static function bool IsGiantFlatSmokeCard(string TexName, float MaxCardSizeUU, float OpacityVal)
{
    local string U;
    if (MaxCardSizeUU < 110.0) return False;
    U = Caps(TexName);
    if (InStr(U, "KFSMOKE") >= 0 && OpacityVal <= 0.25)
        return True;
    return False;
}

function ScanLevelOnce()
{
    local StaticMeshActor SMA;
    local SkyZoneInfo SZI;
    local ZoneInfo ZI;
    local Light L;
    local Emitter Em;
    local SpriteEmitter SE;
    local int EIdx;
    local string MeshStr;
    local byte Kind;
    local GodrayRecord GR;
    local FlatSmokeEmitterRecord FR;
    local BackdropRecord BR;
    local SkyZoneRecord SR;
    local WorldFogRecord WR;
    local LightRecord LR;
    local bool bFoundHorizonFog;

    if (bScanned) return;
    bScanned = True;

    MapHorizonFog.R = 54;
    MapHorizonFog.G = 72;
    MapHorizonFog.B = 84;
    MapHorizonFog.A = 255;
    bFoundHorizonFog = False;

    foreach AllActors(class'SkyZoneInfo', SZI)
    {
        SR.Zone = SZI;
        SR.bOrigFog = SZI.bDistanceFog;
        SR.OrigColor = SZI.DistanceFogColor;
        SR.OrigStart = SZI.DistanceFogStart;
        SR.OrigEnd = SZI.DistanceFogEnd;
        SkyZones[SkyZones.Length] = SR;
        if (SZI.bDistanceFog && !bFoundHorizonFog)
        {
            MapHorizonFog = SZI.DistanceFogColor;
            bFoundHorizonFog = True;
        }
    }

    foreach AllActors(class'ZoneInfo', ZI)
    {
        if (SkyZoneInfo(ZI) != None) continue;
        if (ZI.bDistanceFog)
        {
            if (!bFoundHorizonFog)
            {
                MapHorizonFog = ZI.DistanceFogColor;
                bFoundHorizonFog = True;
            }
            if (ZI.DistanceFogEnd > 5500.0)
            {
                WR.Zone = ZI;
                WR.OrigEnd = ZI.DistanceFogEnd;
                LongFogZones[LongFogZones.Length] = WR;
            }
        }
    }

    foreach AllActors(class'StaticMeshActor', SMA)
    {
        if (SMA.StaticMesh == None) continue;
        MeshStr = string(SMA.StaticMesh);
        if (IsFlatLightCardMeshName(MeshStr))
        {
            GR.MeshActor = SMA;
            GR.bOrigHidden = SMA.bHidden;
            GR.OrigDrawType = SMA.DrawType;
            GR.OrigSkinsLen = SMA.Skins.Length;
            if (SMA.Skins.Length > 0) GR.OrigSkin0 = SMA.Skins[0];
            else GR.OrigSkin0 = None;
            Godrays[Godrays.Length] = GR;
            continue;
        }
        Kind = BackdropKindForMeshName(MeshStr);
        if (Kind == 1 || Kind == 2)
        {
            BR.MeshActor = SMA;
            BR.Kind = Kind;
            BR.OrigSkinsLen = SMA.Skins.Length;
            if (SMA.Skins.Length > 0) BR.OrigSkin0 = SMA.Skins[0];
            else BR.OrigSkin0 = None;
            BR.bOrigUnlit = SMA.bUnlit;
            Backdrops[Backdrops.Length] = BR;
        }
    }

    foreach AllActors(class'Emitter', Em)
    {
        if (KFVRAtmosphereMotes(Em) != None) continue;
        for (EIdx = 0; EIdx < Em.Emitters.Length; EIdx++)
        {
            SE = SpriteEmitter(Em.Emitters[EIdx]);
            if (SE == None || SE.Texture == None) continue;
            if (IsGiantFlatSmokeCard(string(SE.Texture), SE.StartSizeRange.X.Max, SE.Opacity))
            {
                FR.SmokeActor = Em;
                FR.SubIndex = EIdx;
                FR.bOrigHidden = Em.bHidden;
                FR.bOrigSubDisabled = SE.Disabled;
                FlatSmokeEmitters[FlatSmokeEmitters.Length] = FR;
            }
        }
    }

    foreach AllActors(class'Light', L)
    {
        if (L.bCorona || L.LightType == LT_Flicker || L.LightType == LT_Strobe || L.LightType == LT_Blink)
        {
            LR.LightActor = L;
            LR.bOrigCorona = L.bCorona;
            LR.OrigLightType = L.LightType;
            HarshLights[HarshLights.Length] = LR;
        }
    }
}

function EnsureBackdropMaterials()
{
    local Material BaseMat;
    local color BldgTint, SkyTint;

    BldgTint = ComputeSilhouetteTint(MapHorizonFog, False);
    SkyTint = ComputeSilhouetteTint(MapHorizonFog, True);

    if (InvisibleGodrayMat == None)
    {
        InvisibleGodrayMat = new class'FinalBlend';
        InvisibleGodrayMat.FrameBufferBlending = FB_Invisible;
        InvisibleGodrayMat.ZWrite = False;
        InvisibleGodrayMat.ZTest = False;
        InvisibleGodrayMat.AlphaTest = False;
        InvisibleGodrayMat.TwoSided = False;
    }
    if (BackdropBuildingMat == None)
    {
        BaseMat = Material(DynamicLoadObject("KillingFloorTextures.Statics.BackDropBuildingsSkin", class'Material', True));
        if (BaseMat != None)
        {
            BackdropBuildingMat = new class'ColorModifier';
            BackdropBuildingMat.Material = BaseMat;
            BackdropBuildingMat.Color = BldgTint;
            BackdropBuildingMat.RenderTwoSided = False;
            BackdropBuildingMat.AlphaBlend = False;
        }
    }
    if (LondonSkylineMat == None)
    {
        BaseMat = Material(DynamicLoadObject("KillingFloorTextures.LondonCommon.SkyLine", class'Material', True));
        if (BaseMat != None)
        {
            LondonSkylineMat = new class'ColorModifier';
            LondonSkylineMat.Material = BaseMat;
            LondonSkylineMat.Color = SkyTint;
            LondonSkylineMat.RenderTwoSided = True;
            LondonSkylineMat.AlphaBlend = True;
        }
    }
    if (ManorSkylineMat == None)
    {
        BaseMat = Material(DynamicLoadObject("KillingFloorManorTextures.Statics.MSkyLine", class'Material', True));
        if (BaseMat != None)
        {
            ManorSkylineMat = new class'ColorModifier';
            ManorSkylineMat.Material = BaseMat;
            ManorSkylineMat.Color = SkyTint;
            ManorSkylineMat.RenderTwoSided = True;
            ManorSkylineMat.AlphaBlend = True;
        }
    }
    if (SkylinerMat == None)
    {
        BaseMat = Material(DynamicLoadObject("DepartedTextures.Statics.Skyline_01_SDR", class'Material', True));
        if (BaseMat != None)
        {
            SkylinerMat = new class'ColorModifier';
            SkylinerMat.Material = BaseMat;
            SkylinerMat.Color = BldgTint;
            SkylinerMat.RenderTwoSided = False;
            SkylinerMat.AlphaBlend = False;
        }
    }
}

function ClearSpawnedAtmosphere()
{
    local int I;
    for (I = 0; I < SpawnedMotes.Length; I++)
        if (SpawnedMotes[I] != None && !SpawnedMotes[I].bDeleteMe)
            SpawnedMotes[I].Destroy();
    SpawnedMotes.Length = 0;

    for (I = 0; I < SpawnedLights.Length; I++)
        if (SpawnedLights[I] != None && !SpawnedLights[I].bDeleteMe)
            SpawnedLights[I].Destroy();
    SpawnedLights.Length = 0;
}

function SpawnClusteredAtmosphere(vector FocusOrigin, bool bHasFocus)
{
    local array<vector> Centers;
    local array<int> Counts;
    local array<float> Dists;
    local int I, J, BestIdx, BestSlot, Picked;
    local vector Loc, Avg;
    local float BestDist, Dist;
    local color MoteCol;
    local KFVRAtmosphereMotes Mote;
    local KFVRSoftFillLight Fill;

    ClearSpawnedAtmosphere();
    if (Godrays.Length <= 0) return;

    // Group nearby 2D godray cards into spatial light-shaft volumes
    for (I = 0; I < Godrays.Length; I++)
    {
        if (Godrays[I].MeshActor == None || Godrays[I].bOrigHidden) continue;
        Loc = Godrays[I].MeshActor.Location;
        BestIdx = -1;
        for (J = 0; J < Centers.Length; J++)
        {
            if (VSize(Loc - (Centers[J] / float(Counts[J]))) <= MOTE_CLUSTER_RADIUS)
            {
                BestIdx = J;
                break;
            }
        }
        if (BestIdx >= 0)
        {
            Centers[BestIdx] += Loc;
            Counts[BestIdx] += 1;
        }
        else if (Centers.Length < 48)
        {
            Centers[Centers.Length] = Loc;
            Counts[Counts.Length] = 1;
        }
    }

    if (Centers.Length <= 0) return;

    Dists.Length = Centers.Length;
    for (I = 0; I < Centers.Length; I++)
    {
        Avg = Centers[I] / float(Counts[I]);
        if (bHasFocus) Dists[I] = VSize(Avg - FocusOrigin);
        else Dists[I] = float(I) * 100.0;
    }

    // Subtle moonlight / window-dust tint harmonized with the map's atmosphere
    MoteCol.R = byte(Clamp(int(MapHorizonFog.R) + 92, 128, 210));
    MoteCol.G = byte(Clamp(int(MapHorizonFog.G) + 96, 136, 218));
    MoteCol.B = byte(Clamp(int(MapHorizonFog.B) + 104, 148, 232));
    MoteCol.A = 165;

    // Prioritize the nearest clusters (so Church Hub windows and local rooms ALWAYS get 3D motes!)
    Picked = 0;
    while (Picked < MAX_MOTE_CLUSTERS && Picked < Centers.Length)
    {
        BestSlot = -1;
        BestDist = 9999999.0;
        for (I = 0; I < Centers.Length; I++)
        {
            if (Dists[I] < BestDist)
            {
                BestDist = Dists[I];
                BestSlot = I;
            }
        }
        if (BestSlot < 0) break;
        Dists[BestSlot] = 99999999.0;

        Avg = Centers[BestSlot] / float(Counts[BestSlot]);
        Mote = Spawn(class'KFVRAtmosphereMotes', self, , Avg);
        if (Mote != None)
        {
            Dist = FClamp(58.0 + float(Counts[BestSlot]) * 14.0, 58.0, 102.0);
            Mote.ConfigureVolume(vect(1, 1, 0.78) * Dist, MoteCol);
            SpawnedMotes[SpawnedMotes.Length] = Mote;
        }
        // Only place gentle dynamic fill lights on dense multi-card window shafts (<= 6 lights total)
        if (Counts[BestSlot] >= 2 && SpawnedLights.Length < 6)
        {
            Fill = Spawn(class'KFVRSoftFillLight', self, , Avg);
            if (Fill != None)
            {
                Fill.ConfigureLight(148, 196, 20, 9);
                SpawnedLights[SpawnedLights.Length] = Fill;
            }
        }
        Picked++;
    }
}

function ApplyPolish(bool bEnable, optional vector FocusOrigin, optional bool bHasFocus)
{
    local int I;
    local string MeshU;
    local Material OverrideMat;
    local color TunedSkyCol;
    local float TunedEnd;

    ScanLevelOnce();
    bPolishActive = bEnable;

    if (bEnable)
    {
        EnsureBackdropMaterials();

        // 1. Hide flat 2D godray / light-shaft cards completely (ResetStaticFilterState() is REQUIRED
        //    in UE2 for bStatic=True StaticMeshActors so the octree immediately drops cached visibility!)
        //    and spawn subtle 3D drifting dust motes + soft window sheen.
        for (I = 0; I < Godrays.Length; I++)
        {
            if (Godrays[I].MeshActor != None)
            {
                Godrays[I].MeshActor.bHidden = True;
                Godrays[I].MeshActor.SetDrawType(DT_None);
                if (InvisibleGodrayMat != None)
                {
                    if (Godrays[I].MeshActor.Skins.Length < 1)
                        Godrays[I].MeshActor.Skins.Length = 1;
                    Godrays[I].MeshActor.Skins[0] = InvisibleGodrayMat;
                }
                Godrays[I].MeshActor.ResetStaticFilterState();
            }
        }
        // Also suppress giant 3-4 m spinning flat indoor smoke billboard cards (e.g. Church Emitter24)
        for (I = 0; I < FlatSmokeEmitters.Length; I++)
        {
            if (FlatSmokeEmitters[I].SmokeActor == None) continue;
            if (FlatSmokeEmitters[I].SubIndex >= 0 && FlatSmokeEmitters[I].SubIndex < FlatSmokeEmitters[I].SmokeActor.Emitters.Length
                && FlatSmokeEmitters[I].SmokeActor.Emitters[FlatSmokeEmitters[I].SubIndex] != None)
                FlatSmokeEmitters[I].SmokeActor.Emitters[FlatSmokeEmitters[I].SubIndex].Disabled = True;
            FlatSmokeEmitters[I].SmokeActor.bHidden = True;
            FlatSmokeEmitters[I].SmokeActor.ResetStaticFilterState();
        }
        SpawnClusteredAtmosphere(FocusOrigin, bHasFocus);

        // 2. Darken & strip plastic specularity from dated cardboard backdrops and jagged 2D skyline rings
        for (I = 0; I < Backdrops.Length; I++)
        {
            if (Backdrops[I].MeshActor == None || Backdrops[I].MeshActor.StaticMesh == None) continue;
            if (Backdrops[I].OrigSkin0 != None) continue;
            MeshU = Caps(string(Backdrops[I].MeshActor.StaticMesh));
            OverrideMat = None;
            if (Backdrops[I].Kind == 1)
            {
                if (InStr(MeshU, "SKYLINER_01") >= 0) OverrideMat = SkylinerMat;
                else OverrideMat = BackdropBuildingMat;
            }
            else if (Backdrops[I].Kind == 2)
            {
                if (InStr(MeshU, "M_SKYLINEBOX") >= 0) OverrideMat = ManorSkylineMat;
                else OverrideMat = LondonSkylineMat;
            }
            if (OverrideMat != None)
            {
                if (Backdrops[I].MeshActor.Skins.Length < 1)
                    Backdrops[I].MeshActor.Skins.Length = 1;
                Backdrops[I].MeshActor.Skins[0] = OverrideMat;
                Backdrops[I].MeshActor.bUnlit = False;
                Backdrops[I].MeshActor.ResetStaticFilterState();
            }
        }

        // 3. Harmonize washed-out SkyZone fog & extreme outer-perimeter horizon fog
        for (I = 0; I < SkyZones.Length; I++)
        {
            if (SkyZones[I].Zone == None || !SkyZones[I].bOrigFog) continue;
            TunedSkyCol = ComputeTunedSkyFogColor(SkyZones[I].OrigColor);
            TunedEnd = ComputeTunedSkyFogEnd(SkyZones[I].OrigEnd);
            SkyZones[I].Zone.DistanceFogColor = TunedSkyCol;
            SkyZones[I].Zone.DistanceFogEnd = TunedEnd;
            if (SkyZones[I].OrigStart < -450.0 && TunedEnd < SkyZones[I].OrigEnd)
                SkyZones[I].Zone.DistanceFogStart = -450.0;
        }
        for (I = 0; I < LongFogZones.Length; I++)
        {
            if (LongFogZones[I].Zone != None)
                LongFogZones[I].Zone.DistanceFogEnd = ComputeTunedWorldFogEnd(LongFogZones[I].OrigEnd);
        }

        // 4. Disable stereo-broken 2D light coronas & jarring strobe lights client-side
        for (I = 0; I < HarshLights.Length; I++)
        {
            if (HarshLights[I].LightActor == None) continue;
            if (HarshLights[I].bOrigCorona) HarshLights[I].LightActor.bCorona = False;
            if (HarshLights[I].OrigLightType == LT_Flicker
                || HarshLights[I].OrigLightType == LT_Strobe
                || HarshLights[I].OrigLightType == LT_Blink)
                HarshLights[I].LightActor.LightType = LT_SubtlePulse;
        }
    }
    else
    {
        // Full 1:1 restoration to vanilla stock KF1 state!
        ClearSpawnedAtmosphere();

        for (I = 0; I < Godrays.Length; I++)
        {
            if (Godrays[I].MeshActor != None)
            {
                Godrays[I].MeshActor.Skins.Length = Godrays[I].OrigSkinsLen;
                if (Godrays[I].OrigSkinsLen > 0)
                    Godrays[I].MeshActor.Skins[0] = Godrays[I].OrigSkin0;
                Godrays[I].MeshActor.SetDrawType(Godrays[I].OrigDrawType);
                Godrays[I].MeshActor.bHidden = Godrays[I].bOrigHidden;
                Godrays[I].MeshActor.ResetStaticFilterState();
            }
        }
        for (I = 0; I < FlatSmokeEmitters.Length; I++)
        {
            if (FlatSmokeEmitters[I].SmokeActor == None) continue;
            if (FlatSmokeEmitters[I].SubIndex >= 0 && FlatSmokeEmitters[I].SubIndex < FlatSmokeEmitters[I].SmokeActor.Emitters.Length
                && FlatSmokeEmitters[I].SmokeActor.Emitters[FlatSmokeEmitters[I].SubIndex] != None)
                FlatSmokeEmitters[I].SmokeActor.Emitters[FlatSmokeEmitters[I].SubIndex].Disabled = FlatSmokeEmitters[I].bOrigSubDisabled;
            FlatSmokeEmitters[I].SmokeActor.bHidden = FlatSmokeEmitters[I].bOrigHidden;
            FlatSmokeEmitters[I].SmokeActor.ResetStaticFilterState();
        }
        for (I = 0; I < Backdrops.Length; I++)
        {
            if (Backdrops[I].MeshActor == None) continue;
            Backdrops[I].MeshActor.Skins.Length = Backdrops[I].OrigSkinsLen;
            if (Backdrops[I].OrigSkinsLen > 0)
                Backdrops[I].MeshActor.Skins[0] = Backdrops[I].OrigSkin0;
            Backdrops[I].MeshActor.bUnlit = Backdrops[I].bOrigUnlit;
            Backdrops[I].MeshActor.ResetStaticFilterState();
        }
        for (I = 0; I < SkyZones.Length; I++)
        {
            if (SkyZones[I].Zone == None) continue;
            SkyZones[I].Zone.bDistanceFog = SkyZones[I].bOrigFog;
            SkyZones[I].Zone.DistanceFogColor = SkyZones[I].OrigColor;
            SkyZones[I].Zone.DistanceFogStart = SkyZones[I].OrigStart;
            SkyZones[I].Zone.DistanceFogEnd = SkyZones[I].OrigEnd;
        }
        for (I = 0; I < LongFogZones.Length; I++)
        {
            if (LongFogZones[I].Zone != None)
                LongFogZones[I].Zone.DistanceFogEnd = LongFogZones[I].OrigEnd;
        }
        for (I = 0; I < HarshLights.Length; I++)
        {
            if (HarshLights[I].LightActor == None) continue;
            HarshLights[I].LightActor.bCorona = HarshLights[I].bOrigCorona;
            HarshLights[I].LightActor.LightType = HarshLights[I].OrigLightType;
        }
    }
}

function string GetAuditSummary()
{
    local int I, HiddenOk, SkinnedOk;
    local float FirstSkyEnd;
    for (I = 0; I < Godrays.Length; I++)
        if (Godrays[I].MeshActor != None && Godrays[I].MeshActor.bHidden) HiddenOk++;
    for (I = 0; I < Backdrops.Length; I++)
        if (Backdrops[I].MeshActor != None && Backdrops[I].MeshActor.Skins.Length > 0 && Backdrops[I].MeshActor.Skins[0] != None) SkinnedOk++;
    if (SkyZones.Length > 0 && SkyZones[0].Zone != None) FirstSkyEnd = SkyZones[0].Zone.DistanceFogEnd;
    return "active=" $ bPolishActive
        $ " godrays=" $ Godrays.Length $ "(hidden=" $ HiddenOk $ ")"
        $ " flatSmoke=" $ FlatSmokeEmitters.Length
        $ " motes=" $ SpawnedMotes.Length
        $ " fillLights=" $ SpawnedLights.Length
        $ " backdrops=" $ Backdrops.Length $ "(skinned=" $ SkinnedOk $ ")"
        $ " skyZones=" $ SkyZones.Length $ "(end=" $ int(FirstSkyEnd) $ ")"
        $ " longFogZones=" $ LongFogZones.Length
        $ " harshLights=" $ HarshLights.Length;
}

function Destroyed()
{
    ClearSpawnedAtmosphere();
    InvisibleGodrayMat = None;
    BackdropBuildingMat = None;
    LondonSkylineMat = None;
    ManorSkylineMat = None;
    SkylinerMat = None;
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_None
    bHidden=True
    bNoDelete=False
    bStatic=False
}
