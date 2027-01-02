// Replicated per-player VR body IK presenter & server-authoritative VR combat/reload RPC channel.
// Lives in KFVRNetCrossplay.u (~80 KB, ZERO dependency on KFVRGameplay.u) so unmodified
// vanilla Steam flatscreen clients auto-download ONLY ~80 KB on connect and immediately see
// VR teammates' head tracking, spine lean, 2-bone arm IK, 30 finger bones, and 3P weapon pose!
class KFVRBodyReplica extends ReplicationInfo;

const POSE_LEFT_VALID  = 1;
const POSE_RIGHT_VALID = 2;
const POSE_HEAD_VALID  = 4;
const POSE_LEFT_HANDED = 8;
const POSE_HOLSTERED   = 16;
const POSE_TWO_HANDED  = 32;
const POSE_CROUCHING   = 64;
const MAX_LOCAL_OFFSET = 125.0; // +/- 2.5m clamp around Pawn.Location (50 UU/m)
const STALE_TIMEOUT_S  = 0.90;  // Tolerate real internet jitter without snapping arms back
const KFVR_NET_VERSION = "v0.2.65-preview";
const FBT_WAIST_VALID  = 1;
const FBT_LFOOT_VALID  = 2;
const FBT_RFOOT_VALID  = 4;

var Pawn BoundPawn;
var string ServerModVersion;
var bool bVersionChecked, bFlatWelcomeShown, bTriedRigLoad;
var bool bNetIsVRPlayer;
// Replicated West London Church Hub & Co-op Lobby state + End-of-Match Map Vote state
var bool bNetChurchHub, bNetLobbyReady, bNetLobbyHostActive, bClientHubInit;
var int NetLobbyMapIndex, NetLobbyDiffIndex, NetLobbyLengthIndex, NetLobbyCountdownTenths;
var string NetLobbyMapName;
var string NetVotedMapName;
var int NetMapVoteCountdownTenths;
var bool bNetMapVoteStarted;
var byte NetMatchEndType; // 0 = active match, 1 = Squad Wiped / Defeat, 2 = Victory / Boss Defeated
var KFVRCrossplayMutator ServerMutator;
var int PoseSeq;
var byte PoseFlags;
var int NetBodyYaw, NetFingerPack;
var vector NetHeadLocal, NetLeftLocal, NetRightLocal;
var rotator NetHeadRot, NetLeftRot, NetRightRot;
// Optional replicated Full-Body Tracking (FBT) channel (zero overhead when FbtFlags == 0)
var int FbtSeq;
var byte FbtFlags;
var vector NetWaistLocal, NetLFootLocal, NetRFootLocal;
var rotator NetWaistRot, NetLFootRot, NetRFootRot;

// Server-side authoritative VR combat & rate-limit state (Listen & Dedicated Servers)
var rotator ServerAimRot;
var float ServerEyeZ, ServerAimUntil;
var float NextServerBashTime, NextServerHealTime, NextServerThrowTime, LastServerMagEjectTime;
var Pawn ServerMeleeHitPawns[8];
var float ServerMeleeHitTimes[8];
var int ServerMeleeHitCursor;

// Client-side interpolation & presentation state
var int LastSeenSeq, LastSeenFbtSeq;
var float StaleAge, FbtStaleAge;
var bool bHasInterp, bHasFbtInterp, bIKApplied, bFbtIKApplied;
var int CurBodyYaw;
var vector CurHeadLocal, CurLeftLocal, CurRightLocal;
var rotator CurHeadRot, CurLeftRot, CurRightRot;
var vector CurWaistLocal, CurLFootLocal, CurRFootLocal;
var rotator CurWaistRot, CurLFootRot, CurRFootRot;
var Actor LastRepWeaponAtt;
var name LastRepWeaponBone;
var bool bRepWeaponHidden;

// Owner-side upload throttling & local VR rig reference (dynamically loaded ONLY on VR clients!)
var float SendAccum, FbtSendAccum;
var bool bLocalWasActive, bLocalFbtWasActive, bLocalFullBodyActive;
var KFVRNetRigBase LocalRig;

// Per-mesh runtime bone calibration (auto-measured from BoundPawn's stock skeleton)
var Mesh CalibratedMesh;
var Pawn CalibratedPawn;
var bool bCalibrated, bLegsCalibrated;
var float LeftUpperLen, LeftLowerLen, RightUpperLen, RightLowerLen;
var float LeftThighLen, LeftCalfLen, RightThighLen, RightCalfLen;
var vector HeadBindX, HeadBindY, HeadBindZ;
var vector NeckBindX, NeckBindY, NeckBindZ;
var vector PelvisBindX, PelvisBindY, PelvisBindZ;
var vector LUppBindX, LUppBindY, LUppBindZ;
var vector LForeBindX, LForeBindY, LForeBindZ;
var vector LPalmBindX, LPalmBindY, LPalmBindZ;
var vector RUppBindX, RUppBindY, RUppBindZ;
var vector RForeBindX, RForeBindY, RForeBindZ;
var vector RPalmBindX, RPalmBindY, RPalmBindZ;
var vector LThighBindX, LThighBindY, LThighBindZ;
var vector LCalfBindX, LCalfBindY, LCalfBindZ;
var vector LAnkleBindX, LAnkleBindY, LAnkleBindZ;
var vector RThighBindX, RThighBindY, RThighBindZ;
var vector RCalfBindX, RCalfBindY, RCalfBindZ;
var vector RAnkleBindX, RAnkleBindY, RAnkleBindZ;

replication
{
    reliable if (bNetDirty && Role == ROLE_Authority)
        BoundPawn, ServerModVersion, bNetIsVRPlayer, PoseSeq, PoseFlags, NetBodyYaw, NetFingerPack,
        NetHeadLocal, NetHeadRot, NetLeftLocal, NetLeftRot, NetRightLocal, NetRightRot,
        FbtSeq, FbtFlags, NetWaistLocal, NetWaistRot, NetLFootLocal, NetLFootRot, NetRFootLocal, NetRFootRot,
        bNetChurchHub, bNetLobbyReady, bNetLobbyHostActive,
        NetLobbyMapIndex, NetLobbyMapName, NetLobbyDiffIndex, NetLobbyLengthIndex, NetLobbyCountdownTenths,
        NetVotedMapName, NetMapVoteCountdownTenths, bNetMapVoteStarted, NetMatchEndType;

    unreliable if (Role < ROLE_Authority)
        ServerSendVRPose, ServerSendVRFbtPose, ServerSetVRAim;

    reliable if (Role < ROLE_Authority)
        ServerClearVRPose, ServerClearVRFbtPose, ServerSetLobbyReady, ServerHubFreeTopUp,
        ServerHostLobbySettings, ServerHostForceStart, ServerSpawnPdaWisp, ServerApplyCharacterLive,
        ServerCastMapVote, ServerVRSelectWeapon, ServerVRAimedFire, ServerVRMedicDart, ServerVRStopFire,
        ServerVRDualFire, ServerVRMeleeStrike, ServerVRBashStrike, ServerVROffhandHeal,
        ServerVROffhandThrowGrenade, ServerVRSyncMagAmmo;
}

static function string GetModVersion()
{
    return KFVR_NET_VERSION;
}

// Pure proportional scale matching 3P character hand span to 1P hands-only span.
static function float ComputeHandMatchedScale(float TargetPalmSpanUU, float Raw3PPalmSpanUU)
{
    if (TargetPalmSpanUU <= 0.5 || Raw3PPalmSpanUU <= 0.5) return 0.72;
    return FClamp(TargetPalmSpanUU / Raw3PPalmSpanUU, 0.64, 0.86);
}

// Compute upright standing spine bone rotation (CHR_Spine1..3, CHR_Ribcage) for KF_Soldier_Trip.
static function rotator UprightSpineRotation(int BodyYaw)
{
    local rotator YawRot;
    local vector BFwd, BRight, BUp;
    YawRot.Yaw = BodyYaw; YawRot.Pitch = 0; YawRot.Roll = 0;
    GetAxes(YawRot, BFwd, BRight, BUp);
    return OrthoRotation(BUp, -BFwd, -BRight);
}

simulated function PostBeginPlay()
{
    Super.PostBeginPlay();
    if (Role == ROLE_Authority)
        ServerModVersion = KFVR_NET_VERSION;
}

function ServerSendVRPose(byte Flags, int BodyYaw, vector HeadLocal, rotator HeadRot,
    vector LeftLocal, rotator LeftRot, vector RightLocal, rotator RightRot, int FingerPack)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0)
    {
        ServerClearVRPose();
        return;
    }
    BoundPawn = PC.Pawn;
    PoseFlags = Flags & 127;
    bNetIsVRPlayer = ((PoseFlags & 7) != 0);
    NetBodyYaw = BodyYaw & 65535;
    NetFingerPack = FingerPack;
    NetHeadLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(HeadLocal, MAX_LOCAL_OFFSET);
    NetHeadRot = HeadRot;
    NetLeftLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(LeftLocal, MAX_LOCAL_OFFSET);
    NetLeftRot = LeftRot;
    NetRightLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(RightLocal, MAX_LOCAL_OFFSET);
    NetRightRot = RightRot;
    PoseSeq++;
    NetUpdateTime = Level.TimeSeconds - 1.0;
}

function ServerClearVRPose()
{
    if (PoseFlags == 0 && FbtFlags == 0) return;
    PoseFlags = 0;
    PoseSeq++;
    if (FbtFlags != 0)
    {
        FbtFlags = 0;
        FbtSeq++;
    }
    NetUpdateTime = Level.TimeSeconds - 1.0;
}

function ServerSendVRFbtPose(byte Flags, vector WaistLocal, rotator WaistRot,
    vector LFootLocal, rotator LFootRot, vector RFootLocal, rotator RFootRot)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0 || (Flags & 7) == 0)
    {
        ServerClearVRFbtPose();
        return;
    }
    FbtFlags = Flags & 7;
    NetWaistLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(WaistLocal, MAX_LOCAL_OFFSET);
    NetWaistRot = WaistRot;
    NetLFootLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(LFootLocal, MAX_LOCAL_OFFSET);
    NetLFootRot = LFootRot;
    NetRFootLocal = class'KFVRBodyIKMath'.static.ClampVectorBox(RFootLocal, MAX_LOCAL_OFFSET);
    NetRFootRot = RFootRot;
    FbtSeq++;
    NetUpdateTime = Level.TimeSeconds - 1.0;
}

function ServerClearVRFbtPose()
{
    if (FbtFlags == 0) return;
    FbtFlags = 0;
    FbtSeq++;
    NetUpdateTime = Level.TimeSeconds - 1.0;
}

// Keep server-side PC.Rotation & Pawn.EyeHeight aligned with the remote VR client's 6DoF barrel
// aim during active shots so ALL ~96 stock KF1 weapons shoot dead-center on Listen & Dedicated servers!
function ServerSetVRAim(rotator AimRot, float EyeZ)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    ServerAimRot = AimRot;
    ServerEyeZ = FClamp(EyeZ, -18.0, 56.0);
    ServerAimUntil = Level.TimeSeconds + 0.16;
    PC.SetRotation(ServerAimRot);
    PC.Pawn.EyeHeight = ServerEyeZ;
}

// Synchronize server-side active weapon immediately when a VR client switches via holsters/wheel.
function ServerVRSelectWeapon(KFWeapon W)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    if (W == None || W.Owner != PC.Pawn || W.bDeleteMe) return;
    if (PC.Pawn.Weapon != W)
        PC.Pawn.ServerChangedWeapon(PC.Pawn.Weapon, W);
    W.ClientState = WS_ReadyToFire;
}

function ServerVRAimedFire(KFWeapon W, byte Mode, rotator AimRot, float EyeZ)
{
    local PlayerController PC;
    local WeaponFire FM, OtherFM;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    if (W == None || W.Owner != PC.Pawn || W.bDeleteMe || Mode > 1) return;
    if (PC.Pawn.Weapon != W)
        PC.Pawn.ServerChangedWeapon(PC.Pawn.Weapon, W);
    if (PC.Pawn.Weapon != W) return;

    ServerAimRot = AimRot;
    ServerEyeZ = FClamp(EyeZ, -18.0, 56.0);
    ServerAimUntil = Level.TimeSeconds + 0.22;
    PC.SetRotation(ServerAimRot);
    PC.Pawn.EyeHeight = ServerEyeZ;

    W.ClientState = WS_ReadyToFire;
    if (Mode == 0 && W.bIsReloading && W.MagAmmoRemaining > 0)
        W.bIsReloading = False;
    OtherFM = W.GetFireMode(1 - Mode);
    if (OtherFM != None && OtherFM.bIsFiring)
        W.StopFire(1 - Mode);
    FM = W.GetFireMode(Mode);
    if (FM != None && FM.bWaitForRelease)
    {
        FM.bIsFiring = False;
        FM.bNowWaiting = False;
    }
    W.ServerStartFire(Mode);
}

// Reliable single-shot Medic Gun healing dart execution on Listen & Dedicated Servers.
// Prevents bWaitForRelease / bModeExclusive lockouts on MP7M, MP5M, M7A3M, and KrissM!
function ServerVRMedicDart(KFMedicGun W, rotator AimRot, float EyeZ)
{
    local PlayerController PC;
    local WeaponFire PrimaryFM, AltFM;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    if (W == None || W.Owner != PC.Pawn || W.bDeleteMe) return;
    if (PC.Pawn.Weapon != W)
        PC.Pawn.ServerChangedWeapon(PC.Pawn.Weapon, W);
    if (PC.Pawn.Weapon != W) return;

    AltFM = W.GetFireMode(1);
    if (AltFM == None || W.bIsReloading || W.HealAmmoCharge < AltFM.AmmoPerFire) return;

    ServerAimRot = AimRot;
    ServerEyeZ = FClamp(EyeZ, -18.0, 56.0);
    ServerAimUntil = Level.TimeSeconds + 0.25;
    PC.SetRotation(ServerAimRot);
    PC.Pawn.EyeHeight = ServerEyeZ;

    PrimaryFM = W.GetFireMode(0);
    if (PrimaryFM != None && PrimaryFM.bIsFiring)
        W.StopFire(0);

    W.ClientState = WS_ReadyToFire;
    AltFM.bIsFiring = False;
    AltFM.bNowWaiting = False;
    AltFM.bServerDelayStartFire = False;
    AltFM.bServerDelayStopFire = False;
    W.ServerStartFire(1);
    W.ServerStopFire(1);
    W.NetUpdateTime = Level.TimeSeconds - 1.0;
}

function ServerVRStopFire(KFWeapon W, byte Mode)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || W == None || W.Owner != PC.Pawn || Mode > 1) return;
    W.ServerStopFire(Mode);
}

// Independent Left/Right Dualies shot execution on Dedicated & Listen Servers
function ServerVRDualFire(Dualies W, byte Side, rotator AimRot, float EyeZ)
{
    local PlayerController PC;
    local WeaponFire FM;
    local int BeforeTotal;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    if (W == None || W.Owner != PC.Pawn || PC.Pawn.Weapon != W) return;
    if (W.MagAmmoRemaining <= 0 || W.AmmoAmount(0) <= 0) return;
    FM = W.GetFireMode(0);
    if (FM == None) return;

    ServerAimRot = AimRot;
    ServerEyeZ = FClamp(EyeZ, -18.0, 56.0);
    ServerAimUntil = Level.TimeSeconds + 0.18;
    PC.SetRotation(ServerAimRot);
    PC.Pawn.EyeHeight = ServerEyeZ;

    W.bIsReloading = False;
    W.ClientState = WS_ReadyToFire;
    BeforeTotal = W.AmmoAmount(0);
    FM.ModeDoFire();
    FM.NextFireTime = Level.TimeSeconds;
    if (W.AmmoAmount(0) >= BeforeTotal && BeforeTotal > 0)
        W.ConsumeAmmo(0, 1);
    W.ClientForceKFAmmoUpdate(W.MagAmmoRemaining, W.AmmoAmount(0));
}

function bool ServerMeleeRecentlyHit(Pawn Target, float MinCd)
{
    local int I;
    for (I = 0; I < 8; I++)
    {
        if (ServerMeleeHitPawns[I] == Target && (Level.TimeSeconds - ServerMeleeHitTimes[I]) < MinCd)
            return True;
    }
    return False;
}

function RecordServerMeleeHit(Pawn Target)
{
    ServerMeleeHitPawns[ServerMeleeHitCursor] = Target;
    ServerMeleeHitTimes[ServerMeleeHitCursor] = Level.TimeSeconds;
    ServerMeleeHitCursor = (ServerMeleeHitCursor + 1) % 8;
}

// Server-authoritative physical VR melee strike (remote VR clients on Listen & Dedicated Servers).
// Flags: bit0=bHeavy, bit1=bHeadHit, bit2=bCleanCut, bit3=bBackstab, bit4=bOffhandDual
function ServerVRMeleeStrike(KFMeleeGun M, Pawn Target, vector HitPos, vector SwingDir, name HitBone, float PowerMul, byte Flags)
{
    local PlayerController PC;
    local KFMeleeFire Mode;
    local KFMonster Zed;
    local KFPawn KFP;
    local float MaxRange, MinCd, SpeedMod, ClampedMul;
    local int Dmg;
    local bool bHeavy, bHeadHit, bCleanCut, bBackstab, bWasAlive;
    local vector Dir, ClampedHitPos;
    local KFPlayerReplicationInfo KFPRI;

    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    if (M == None || M.Owner != PC.Pawn || Target == None || Target == PC.Pawn || Target.bDeleteMe || Target.Health <= 0) return;
    if (PC.Pawn.Weapon != M && (Flags & 16) == 0) return;

    bHeavy    = (Flags & 1) != 0;
    bHeadHit  = (Flags & 2) != 0;
    bCleanCut = (Flags & 4) != 0;
    bBackstab = (Flags & 8) != 0;

    if (bHeavy) Mode = KFMeleeFire(M.GetFireMode(1));
    if (Mode == None) Mode = KFMeleeFire(M.GetFireMode(0));
    if (Mode == None) return;

    MaxRange = FMax(75.0, Mode.weaponRange) + Target.CollisionRadius + 80.0;
    if (VSize(Target.Location - PC.Pawn.Location) > MaxRange) return;

    SpeedMod = 1.0;
    KFPRI = KFPlayerReplicationInfo(PC.PlayerReplicationInfo);
    if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        SpeedMod = FMax(0.5, KFPRI.ClientVeteranSkill.static.GetFireSpeedMod(KFPRI, M));
    MinCd = FClamp((FMax(0.45, Mode.FireRate) / SpeedMod) * 0.32, 0.14, 0.45);
    if (ServerMeleeRecentlyHit(Target, MinCd)) return;
    RecordServerMeleeHit(Target);

    ClampedMul = FClamp(PowerMul, 0.10, 1.25);
    Dmg = Max(5, int(float(Mode.MeleeDamage) * ClampedMul + 0.5));
    if (bBackstab && Vehicle(Target) == None && (Normal(Target.Location - PC.Pawn.Location) dot vector(Target.Rotation)) > 0.0)
        Dmg = int(float(Dmg) * 1.75);
    Zed = KFMonster(Target);
    bWasAlive = (Zed != None && Zed.Health > 0);
    if (Zed != None && bHeadHit && bCleanCut && !Zed.bDecapitated)
        Dmg = int(float(Dmg) * 1.35);

    Dir = Normal(SwingDir);
    if (VSize(Dir) < 0.1) Dir = Normal(Target.Location - PC.Pawn.Location);
    ClampedHitPos = HitPos;
    if (VSize(ClampedHitPos - Target.Location) > Target.CollisionRadius + Target.CollisionHeight + 35.0)
        ClampedHitPos = Target.Location;

    if (Zed != None) Zed.bBackstabbed = bBackstab;
    Target.TakeDamage(Dmg, PC.Pawn, ClampedHitPos, Dir * (10000.0 + 4000.0 * ClampedMul), Mode.hitDamageClass);

    KFP = KFPawn(PC.Pawn);
    if (KFP != None) KFP.StartFiringX(bHeavy, False);

    if (Zed != None && bWasAlive && (Zed.Health <= 0 || Zed.bDeleteMe) && !Zed.bDeleteMe)
    {
        Zed.TearOffMomentum = Dir * 420.0;
        if (bCleanCut && !class'GameInfo'.static.UseLowGore())
        {
            if (bHeadHit && !Zed.bDecapitated)
                Zed.RemoveHead();
            if (HitBone != '')
                Zed.DoDamageFX(HitBone, 1000, Mode.hitDamageClass, rotator(Dir));
        }
        if (Zed.Physics == PHYS_KarmaRagdoll)
            Zed.KAddImpulse(Dir * 12000.0, ClampedHitPos);
    }
}

function ServerVRBashStrike(Pawn Target, vector HitPos, vector HitDir, bool bWeaponBash)
{
    local PlayerController PC;
    local KFMonster Zed;
    local vector Dir, Momentum;
    local int Dmg;
    local float Push;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    if (Level.TimeSeconds < NextServerBashTime) return;
    Zed = KFMonster(Target);
    if (Zed == None || Zed.Health <= 0 || Zed.bDeleteMe) return;
    if (VSize(Zed.Location - PC.Pawn.Location) > Zed.CollisionRadius + 115.0) return;

    NextServerBashTime = Level.TimeSeconds + 0.24;
    Dir = Normal(HitDir);
    if (VSize(Dir) < 0.1) Dir = Normal(Zed.Location - PC.Pawn.Location);
    if (bWeaponBash) { Dmg = 34; Push = 20000.0; }
    else { Dmg = 24; Push = 15000.0; }
    Momentum = Dir * Push + vect(0, 0, 4400.0);
    if (KFPawn(PC.Pawn) != None && KFPawn(PC.Pawn).bMovementDisabled)
        Momentum *= 1.35;

    Zed.TakeDamage(Dmg, PC.Pawn, HitPos, Momentum, class'DamTypeBat');
    if (Zed.Health > 0 && Zed.Physics == PHYS_Walking)
        Zed.Velocity += Dir * FClamp(Push * 0.011, 140.0, 320.0) + vect(0, 0, 95.0);
}

function ServerVROffhandHeal(Pawn Target)
{
    local PlayerController PC;
    local Inventory Inv;
    local Syringe Syr;
    local KFPlayerReplicationInfo KFPRI;
    local KFHumanPawn TargetHuman;
    local int Cost, BaseBoost, HealAmt, EffectiveHeal, MedicReward;
    local float Potency;
    local bool bSelf;
    local string HealeeName;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0 || Level.TimeSeconds < NextServerHealTime) return;
    if (Target == None || Target.Health <= 0 || Target.Health >= Target.HealthMax) return;
    bSelf = (Target == PC.Pawn);
    if (!bSelf)
    {
        TargetHuman = KFHumanPawn(Target);
        if (TargetHuman == None || !TargetHuman.bCanBeHealed) return;
        if (VSize(Target.Location - PC.Pawn.Location) > 155.0) return;
    }
    for (Inv = PC.Pawn.Inventory; Inv != None; Inv = Inv.Inventory)
    {
        if (Syringe(Inv) != None) { Syr = Syringe(Inv); break; }
    }
    if (Syr == None) return;
    if (bSelf)
    {
        Cost = 500;
        BaseBoost = Max(20, Syr.HealBoostAmount);
    }
    else
    {
        Cost = 250;
        BaseBoost = Max(Syr.HealBoostAmount, 50);
    }
    if (Syr.AmmoAmount(0) < Cost) return;

    Potency = 1.0;
    KFPRI = KFPlayerReplicationInfo(PC.PlayerReplicationInfo);
    if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        Potency = KFPRI.ClientVeteranSkill.static.GetHealPotency(KFPRI);
    HealAmt = class'KFVRBodyIKMath'.static.ComputeOffhandHealAmount(BaseBoost, Potency);
    if (!Syr.ConsumeAmmo(0, Cost)) return;

    EffectiveHeal = HealAmt;
    if (TargetHuman != None && (TargetHuman.Health + TargetHuman.healthToGive + EffectiveHeal) > TargetHuman.HealthMax)
        EffectiveHeal = Max(0, int(TargetHuman.HealthMax) - (TargetHuman.Health + int(TargetHuman.healthToGive)));

    Target.GiveHealth(HealAmt, Target.HealthMax);
    if (bSelf)
    {
        if (Level.NetMode != NM_StandAlone && Level.Game != None && Level.Game.NumPlayers > 1
            && KFPlayerController(PC) != None
            && KFSteamStatsAndAchievements(KFPlayerController(PC).SteamStatsAndAchievements) != None)
            KFSteamStatsAndAchievements(KFPlayerController(PC).SteamStatsAndAchievements).AddSelfHeal();
    }
    else
    {
        if (KFPRI != None)
        {
            if (EffectiveHeal > 0 && KFSteamStatsAndAchievements(KFPRI.SteamStatsAndAchievements) != None)
                KFSteamStatsAndAchievements(KFPRI.SteamStatsAndAchievements).AddDamageHealed(EffectiveHeal);
            MedicReward = int((FMin(float(EffectiveHeal), Target.HealthMax) / FMax(1.0, Target.HealthMax)) * 60.0);
            if (TargetHuman != None)
                KFPRI.ReceiveRewardForHealing(MedicReward, TargetHuman);
            else
                KFPRI.Score += Max(15, MedicReward);
        }
        if (Target.PlayerReplicationInfo != None && Target.PlayerReplicationInfo.PlayerName != "")
            HealeeName = Target.PlayerReplicationInfo.PlayerName;
        else
            HealeeName = Target.MenuName;
        Syr.ClientSuccessfulHeal(HealeeName);
    }
    Syr.NetUpdateTime = Level.TimeSeconds - 1.0;
    NextServerHealTime = Level.TimeSeconds + 0.85;
}

function ServerVROffhandThrowGrenade(vector ReleaseLocal, vector ThrowVel)
{
    local PlayerController PC;
    local Inventory Inv;
    local Frag F;
    local FragFire FF;
    local Projectile P;
    local vector ReleaseWorld, EyePos, HitLoc, HitNorm, ClampedVel;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0 || Level.TimeSeconds < NextServerThrowTime) return;
    for (Inv = PC.Pawn.Inventory; Inv != None; Inv = Inv.Inventory)
    {
        if (Inv.Class == class'Frag') { F = Frag(Inv); break; }
    }
    if (F == None || F.AmmoAmount(0) < 1) return;
    FF = FragFire(F.GetFireMode(0));
    if (FF == None || FF.GetDesiredProjectileClass() == None) return;

    EyePos = PC.Pawn.Location + vect(0, 0, 1) * PC.Pawn.BaseEyeHeight;
    ReleaseWorld = PC.Pawn.Location + class'KFVRBodyIKMath'.static.ClampVectorBox(ReleaseLocal, 70.0);
    if (PC.Pawn.Trace(HitLoc, HitNorm, ReleaseWorld, EyePos, True, vect(1, 1, 1)) != None)
        ReleaseWorld = EyePos;

    ClampedVel = ThrowVel;
    if (VSize(ClampedVel) > 1250.0) ClampedVel = Normal(ClampedVel) * 1250.0;
    if (VSize(ClampedVel) < 120.0) ClampedVel = vector(PC.Rotation) * 520.0 + vect(0, 0, 120.0);

    if (!F.ConsumeAmmo(0, 1)) return;
    P = FF.SpawnProjectile(ReleaseWorld, rotator(ClampedVel));
    if (P == None) { F.AddAmmo(1, 0); return; }
    if (P.MaxSpeed > 0 && VSize(ClampedVel) > P.MaxSpeed)
        ClampedVel = Normal(ClampedVel) * P.MaxSpeed;
    P.Velocity = ClampedVel;
    P.Speed = VSize(ClampedVel);
    if (Nade(P) != None) { Nade(P).RotMag = vect(0, 0, 0); Nade(P).OffsetMag = vect(0, 0, 0); }

    NextServerThrowTime = Level.TimeSeconds + FMax(0.45, FF.FireRate);
    PC.Pawn.MakeNoise(1.0);
    if (F.ThrowSound != None) PC.Pawn.PlaySound(F.ThrowSound, SLOT_Interact, 1.8, , 120.0);
    PC.Pawn.DeactivateSpawnProtection();
}

function ServerVRSyncMagAmmo(KFWeapon W, int DesiredMag, byte ActionType)
{
    local PlayerController PC;
    local int MaxAllowed, NewMag;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    if (W == None || W.Owner != PC.Pawn) return;

    MaxAllowed = Min(W.MagCapacity, W.AmmoAmount(0));
    if (ActionType == 0)
    {
        NewMag = Clamp(DesiredMag, 0, Min(1, MaxAllowed));
        LastServerMagEjectTime = Level.TimeSeconds;
    }
    else if (ActionType == 1)
    {
        NewMag = Clamp(DesiredMag, 0, MaxAllowed);
    }
    else
    {
        if (LastServerMagEjectTime > 0.0 && (Level.TimeSeconds - LastServerMagEjectTime) < 0.15 && DesiredMag > W.MagAmmoRemaining)
            return;
        NewMag = Clamp(DesiredMag, 0, MaxAllowed);
    }

    W.MagAmmoRemaining = NewMag;
    W.bIsReloading = False;
    W.ClientState = WS_ReadyToFire;
    if (BoomStick(W) != None)
    {
        BoomStick(W).SingleShotCount = Clamp(NewMag, 0, 2);
        BoomStick(W).bWaitingToLoadShotty = False;
        BoomStick(W).CurrentReloadCountDown = 0.0;
    }
    W.ClientForceKFAmmoUpdate(W.MagAmmoRemaining, W.AmmoAmount(0));
}

function ServerSetLobbyReady(bool bReady)
{
    if (!bNetChurchHub) return;
    bNetLobbyReady = bReady;
    NetUpdateTime = Level.TimeSeconds - 1.0;
}

function ServerCastMapVote(string MapName)
{
    local string Clean;
    if (bNetChurchHub) return;
    Clean = class'KFVRBodyIKMath'.static.StripMapExtension(MapName);
    if (Clean == "" || class'KFVRBodyIKMath'.static.IsExcludedSystemMap(Clean)) return;
    NetVotedMapName = Clean;
    NetUpdateTime = Level.TimeSeconds - 1.0;
    if (ServerMutator != None)
        ServerMutator.NotifyMapVoteCast(Clean);
}

function ServerHubFreeTopUp()
{
    local PlayerController PC;
    if (!bNetChurchHub) return;
    PC = PlayerController(Owner);
    if (PC == None) return;
    PC.bGodMode = True;
    if (PC.PlayerReplicationInfo != None && PC.PlayerReplicationInfo.Score < 99999.0)
        PC.PlayerReplicationInfo.Score = 99999.0;
}

function ServerHostLobbySettings(int MapIdx, int DiffIdx, int LengthIdx, optional string MapName)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (!bNetChurchHub || PC == None) return;
    if (Level.NetMode == NM_ListenServer && Viewport(PC.Player) == None && (PC.PlayerReplicationInfo == None || !PC.PlayerReplicationInfo.bAdmin))
        return;
    if (ServerMutator != None)
        ServerMutator.SetHubLobbySettings(MapIdx, DiffIdx, LengthIdx, MapName);
}

function ServerHostForceStart(int MapIdx, int DiffIdx, int LengthIdx, optional string MapName)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (!bNetChurchHub || PC == None) return;
    if (Level.NetMode == NM_ListenServer && Viewport(PC.Player) == None && (PC.PlayerReplicationInfo == None || !PC.PlayerReplicationInfo.bAdmin))
        return;
    if (ServerMutator != None)
        ServerMutator.ForceStartCoopMatch(MapIdx, DiffIdx, LengthIdx, MapName);
}

function ServerSpawnPdaWisp()
{
    local PlayerController PC;
    local ShopVolume TargetShop, S;
    local Actor PathHit;
    local RedWhisp W;
    local KFGameReplicationInfo KFGRI;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None) return;
    KFGRI = KFGameReplicationInfo(Level.GRI);
    if (KFGRI != None) TargetShop = KFGRI.CurrentShop;
    if (TargetShop == None)
    {
        foreach DynamicActors(class'ShopVolume', S)
        {
            if (S.bCurrentlyOpen && !S.bAlwaysClosed) { TargetShop = S; break; }
        }
    }
    if (TargetShop == None) return;
    TargetShop.InitTeleports();
    if (TargetShop.TelList.Length > 0 && TargetShop.TelList[0] != None)
        PathHit = PC.FindPathToward(TargetShop.TelList[0], False);
    if (PathHit == None)
        PathHit = PC.FindPathToward(TargetShop, False);
    if (PathHit != None)
    {
        W = Spawn(class'RedWhisp', PC, , PC.Pawn.Location + vect(0, 0, 16));
        if (W != None) W.Tag = 'KFVRPdaWisp';
    }
}

function ServerApplyCharacterLive(string CharName)
{
    local PlayerController PC;
    local KFHumanPawn KFP;
    local xUtil.PlayerRecord Rec;
    PC = PlayerController(Owner);
    if (!bNetChurchHub || PC == None || CharName == "") return;
    KFP = KFHumanPawn(PC.Pawn);
    if (KFP == None) return;
    Rec = class'xUtil'.static.FindPlayerRecord(CharName);
    if (Rec.DefaultName == "") return;
    KFP.bAlreadySetup = False;
    KFP.Setup(Rec, True);
    bCalibrated = False;
}

// Called by local KFVRWeaponRig on the owning VR client (throttled to 20 Hz).
simulated function SubmitLocalPose(float Delta, byte Flags, vector PawnRoot, int BodyYaw,
    vector HeadWorld, rotator HeadRot, vector LeftWorld, rotator LeftRot, vector RightWorld, rotator RightRot, optional int FingerPack)
{
    local float RealDelta;
    local vector HLoc, LLoc, RLoc;
    if ((Flags & 7) == 0) { ClearLocalPose(); return; }
    RealDelta = Delta / FMax(Level.TimeDilation, 0.05);
    SendAccum += RealDelta;
    if (bLocalWasActive && SendAccum < 0.05) return;
    SendAccum = 0.0;
    bLocalWasActive = True;

    HLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(HeadWorld, PawnRoot, BodyYaw);
    LLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(LeftWorld, PawnRoot, BodyYaw);
    RLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(RightWorld, PawnRoot, BodyYaw);
    ServerSendVRPose(Flags, BodyYaw, HLoc, HeadRot, LLoc, LeftRot, RLoc, RightRot, FingerPack);
}

simulated function ClearLocalPose()
{
    ClearLocalFbtPose();
    if (!bLocalWasActive) return;
    bLocalWasActive = False;
    SendAccum = 0.0;
    ServerClearVRPose();
}

// Optional 20 Hz FBT uploader (zero RPCs sent when FBT is off or uncalibrated).
simulated function SubmitLocalFbtPose(float Delta, byte Flags, vector PawnRoot, int BodyYaw,
    vector WaistW, rotator WaistR, vector LFootW, rotator LFootR, vector RFootW, rotator RFootR)
{
    local float RealDelta;
    local vector WLoc, LLoc, RLoc;
    if ((Flags & 7) == 0) { ClearLocalFbtPose(); return; }
    RealDelta = Delta / FMax(Level.TimeDilation, 0.05);
    FbtSendAccum += RealDelta;
    if (bLocalFbtWasActive && FbtSendAccum < 0.05) return;
    FbtSendAccum = 0.0;
    bLocalFbtWasActive = True;

    WLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(WaistW, PawnRoot, BodyYaw);
    LLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(LFootW, PawnRoot, BodyYaw);
    RLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(RFootW, PawnRoot, BodyYaw);
    ServerSendVRFbtPose(Flags, WLoc, WaistR, LLoc, LFootR, RLoc, RFootR);
}

simulated function ClearLocalFbtPose()
{
    if (!bLocalFbtWasActive) return;
    bLocalFbtWasActive = False;
    FbtSendAccum = 0.0;
    ServerClearVRFbtPose();
}

simulated function RestoreRemoteWeaponAttachment(Pawn P)
{
    local WeaponAttachment WA;
    if (P != None && !P.bDeleteMe && xPawn(P) != None)
    {
        WA = xPawn(P).WeaponAttachment;
        if (WA != None && !WA.bDeleteMe)
        {
            if (bRepWeaponHidden)
                WA.bHidden = False;
            if (LastRepWeaponBone == 'WeaponL_Bone' && DualiesAttachment(WA) == None)
                P.AttachToBone(WA, 'WeaponR_Bone');
        }
    }
    LastRepWeaponAtt = None;
    LastRepWeaponBone = '';
    bRepWeaponHidden = False;
}

simulated function SyncRemoteWeaponAttachment(Pawn P)
{
    local WeaponAttachment WA;
    local bool bWantHide, bWantLeft;
    local name WantBone;
    if (P == None || P.bDeleteMe || xPawn(P) == None) return;
    WA = xPawn(P).WeaponAttachment;
    if (WA == None || WA.bDeleteMe)
    {
        LastRepWeaponAtt = None;
        LastRepWeaponBone = '';
        bRepWeaponHidden = False;
        return;
    }
    bWantHide = (PoseFlags & POSE_HOLSTERED) != 0;
    bWantLeft = (PoseFlags & POSE_LEFT_HANDED) != 0 && DualiesAttachment(WA) == None;
    if (bWantLeft) WantBone = 'WeaponL_Bone';
    else WantBone = 'WeaponR_Bone';

    if (WA != LastRepWeaponAtt || LastRepWeaponBone != WantBone)
    {
        P.AttachToBone(WA, WantBone);
        LastRepWeaponAtt = WA;
        LastRepWeaponBone = WantBone;
    }
    if (bWantHide)
    {
        if (!WA.bHidden) WA.bHidden = True;
        bRepWeaponHidden = True;
    }
    else if (bRepWeaponHidden)
    {
        WA.bHidden = False;
        bRepWeaponHidden = False;
    }
}

simulated function ClearFingerBones(Pawn P, bool bLeft)
{
    local int Finger, Joint;
    local name BoneN;
    if (P == None || P.bDeleteMe) return;
    for (Finger = 0; Finger < 5; Finger++)
    {
        for (Joint = 0; Joint < 3; Joint++)
        {
            if (bLeft)
            {
                if (Finger == 0) { if (Joint == 0) BoneN = 'CHR_LArmDigit11'; else if (Joint == 1) BoneN = 'CHR_LArmDigit12'; else BoneN = 'CHR_LArmDigit13'; }
                else if (Finger == 1) { if (Joint == 0) BoneN = 'CHR_LArmDigit21'; else if (Joint == 1) BoneN = 'CHR_LArmDigit22'; else BoneN = 'CHR_LArmDigit23'; }
                else if (Finger == 2) { if (Joint == 0) BoneN = 'CHR_LArmDigit31'; else if (Joint == 1) BoneN = 'CHR_LArmDigit32'; else BoneN = 'CHR_LArmDigit33'; }
                else if (Finger == 3) { if (Joint == 0) BoneN = 'CHR_LArmDigit41'; else if (Joint == 1) BoneN = 'CHR_LArmDigit42'; else BoneN = 'CHR_LArmDigit43'; }
                else { if (Joint == 0) BoneN = 'CHR_LArmDigit51'; else if (Joint == 1) BoneN = 'CHR_LArmDigit52'; else BoneN = 'CHR_LArmDigit53'; }
            }
            else
            {
                if (Finger == 0) { if (Joint == 0) BoneN = 'CHR_RArmDigit11'; else if (Joint == 1) BoneN = 'CHR_RArmDigit12'; else BoneN = 'CHR_RArmDigit13'; }
                else if (Finger == 1) { if (Joint == 0) BoneN = 'CHR_RArmDigit21'; else if (Joint == 1) BoneN = 'CHR_RArmDigit22'; else BoneN = 'CHR_RArmDigit23'; }
                else if (Finger == 2) { if (Joint == 0) BoneN = 'CHR_RArmDigit31'; else if (Joint == 1) BoneN = 'CHR_RArmDigit32'; else BoneN = 'CHR_RArmDigit33'; }
                else if (Finger == 3) { if (Joint == 0) BoneN = 'CHR_RArmDigit41'; else if (Joint == 1) BoneN = 'CHR_RArmDigit42'; else BoneN = 'CHR_RArmDigit43'; }
                else { if (Joint == 0) BoneN = 'CHR_RArmDigit51'; else if (Joint == 1) BoneN = 'CHR_RArmDigit52'; else BoneN = 'CHR_RArmDigit53'; }
            }
            P.SetBoneDirection(BoneN, rot(0,0,0), , 0.0, 1);
        }
    }
}

simulated function ClearFbtBones(Pawn P)
{
    if (P != None && !P.bDeleteMe)
    {
        P.SetBoneDirection('CHR_Pelvis', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LThigh', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LCalf', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LAnkle', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RThigh', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RCalf', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RAnkle', rot(0,0,0), , 0.0, 1);
    }
    bFbtIKApplied = False;
}

simulated function ClearIK(Pawn P)
{
    RestoreRemoteWeaponAttachment(P);
    ClearFbtBones(P);
    if (P != None && !P.bDeleteMe)
    {
        P.SetBoneDirection('CHR_Spine1', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_Spine2', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_Spine3', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_Ribcage', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_Head', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_Neck', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LArmUpper', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LArmForeArm', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_LArmPalm', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RArmUpper', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RArmForeArm', rot(0,0,0), , 0.0, 1);
        P.SetBoneDirection('CHR_RArmPalm', rot(0,0,0), , 0.0, 1);
        ClearFingerBones(P, True);
        ClearFingerBones(P, False);
    }
    bIKApplied = False;
}

simulated function bool CalibratePawn(Pawn P)
{
    local coords CH, CN, CLU, CLF, CLP, CLM, CLI, CLL, CRU, CRF, CRP, CRM, CRI, CRL;
    local vector PX, PY, PZ, FX, FY, FZ, BendHint, AnatFwd, AnatThumb, AnatSide;
    local rotator PawnYaw;

    if (P == None || P.Mesh == None || P.Health <= 0) return False;
    if (bCalibrated && CalibratedMesh == P.Mesh && CalibratedPawn == P) return True;

    ClearIK(P);
    P.BoneRefresh();

    CH  = P.GetBoneCoords('CHR_Head');
    CN  = P.GetBoneCoords('CHR_Neck');
    CLU = P.GetBoneCoords('CHR_LArmUpper');
    CLF = P.GetBoneCoords('CHR_LArmForeArm');
    CLP = P.GetBoneCoords('CHR_LArmPalm');
    CLM = P.GetBoneCoords('CHR_LArmDigit31');
    CLI = P.GetBoneCoords('CHR_LArmDigit21');
    CLL = P.GetBoneCoords('CHR_LArmDigit51');

    CRU = P.GetBoneCoords('CHR_RArmUpper');
    CRF = P.GetBoneCoords('CHR_RArmForeArm');
    CRP = P.GetBoneCoords('CHR_RArmPalm');
    CRM = P.GetBoneCoords('CHR_RArmDigit31');
    CRI = P.GetBoneCoords('CHR_RArmDigit21');
    CRL = P.GetBoneCoords('CHR_RArmDigit51');

    LeftUpperLen  = VSize(CLF.Origin - CLU.Origin);
    LeftLowerLen  = VSize(CLP.Origin - CLF.Origin);
    RightUpperLen = VSize(CRF.Origin - CRU.Origin);
    RightLowerLen = VSize(CRP.Origin - CRF.Origin);

    if (LeftUpperLen < 4.0 || LeftLowerLen < 4.0 || RightUpperLen < 4.0 || RightLowerLen < 4.0)
        return False;
    if (LeftUpperLen > 60.0 || LeftLowerLen > 60.0 || RightUpperLen > 60.0 || RightLowerLen > 60.0)
        return False;

    PawnYaw.Yaw = P.Rotation.Yaw;
    GetAxes(PawnYaw, PX, PY, PZ);

    class'KFVRBodyIKMath'.static.CaptureBindBasis(CH, PX, PY, PZ, HeadBindX, HeadBindY, HeadBindZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CN, PX, PY, PZ, NeckBindX, NeckBindY, NeckBindZ);

    BendHint = Normal(CLU.Origin + CLP.Origin - CLF.Origin * 2.0);
    if (VSize(BendHint) < 0.05) BendHint = PZ;
    class'KFVRBodyIKMath'.static.MakeFrame(CLF.Origin - CLU.Origin, BendHint, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLU, FX, FY, FZ, LUppBindX, LUppBindY, LUppBindZ);

    AnatThumb = Normal(CLI.Origin - CLL.Origin);
    if (VSize(AnatThumb) < 0.05) AnatThumb = BendHint;
    class'KFVRBodyIKMath'.static.MakeFrame(CLP.Origin - CLF.Origin, AnatThumb, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLF, FX, FY, FZ, LForeBindX, LForeBindY, LForeBindZ);

    AnatFwd = Normal(CLM.Origin - CLP.Origin);
    if (VSize(AnatFwd) < 0.05) AnatFwd = Normal(CLP.Origin - CLF.Origin);
    AnatThumb = Normal(AnatThumb - AnatFwd * (AnatThumb dot AnatFwd));
    if (VSize(AnatThumb) < 0.05) AnatThumb = PZ;
    AnatSide = Normal(AnatThumb cross AnatFwd);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLP, AnatFwd, AnatSide, AnatThumb, LPalmBindX, LPalmBindY, LPalmBindZ);

    BendHint = Normal(CRU.Origin + CRP.Origin - CRF.Origin * 2.0);
    if (VSize(BendHint) < 0.05) BendHint = PZ;
    class'KFVRBodyIKMath'.static.MakeFrame(CRF.Origin - CRU.Origin, BendHint, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRU, FX, FY, FZ, RUppBindX, RUppBindY, RUppBindZ);

    AnatThumb = Normal(CRI.Origin - CRL.Origin);
    if (VSize(AnatThumb) < 0.05) AnatThumb = BendHint;
    class'KFVRBodyIKMath'.static.MakeFrame(CRP.Origin - CRF.Origin, AnatThumb, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRF, FX, FY, FZ, RForeBindX, RForeBindY, RForeBindZ);

    AnatFwd = Normal(CRM.Origin - CRP.Origin);
    if (VSize(AnatFwd) < 0.05) AnatFwd = Normal(CRP.Origin - CRF.Origin);
    AnatThumb = Normal(AnatThumb - AnatFwd * (AnatThumb dot AnatFwd));
    if (VSize(AnatThumb) < 0.05) AnatThumb = PZ;
    AnatSide = Normal(AnatThumb cross AnatFwd);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRP, AnatFwd, AnatSide, AnatThumb, RPalmBindX, RPalmBindY, RPalmBindZ);

    CalibratedMesh = P.Mesh;
    CalibratedPawn = P;
    CalibrateLegBones(P, PX, PY, PZ);
    bCalibrated = True;
    return True;
}

simulated function CalibrateLegBones(Pawn P, vector PX, vector PY, vector PZ)
{
    local coords CPel, CLT, CLC, CLA, CLToe, CRT, CRC, CRA, CRToe;
    local vector FX, FY, FZ, FootFwd, FootRight;

    bLegsCalibrated = False;
    if (P == None || P.Mesh == None) return;

    CPel  = P.GetBoneCoords('CHR_Pelvis');
    CLT   = P.GetBoneCoords('CHR_LThigh');
    CLC   = P.GetBoneCoords('CHR_LCalf');
    CLA   = P.GetBoneCoords('CHR_LAnkle');
    CLToe = P.GetBoneCoords('CHR_LToe1');
    CRT   = P.GetBoneCoords('CHR_RThigh');
    CRC   = P.GetBoneCoords('CHR_RCalf');
    CRA   = P.GetBoneCoords('CHR_RAnkle');
    CRToe = P.GetBoneCoords('CHR_RToe1');

    LeftThighLen  = VSize(CLC.Origin - CLT.Origin);
    LeftCalfLen   = VSize(CLA.Origin - CLC.Origin);
    RightThighLen = VSize(CRC.Origin - CRT.Origin);
    RightCalfLen  = VSize(CRA.Origin - CRC.Origin);
    if (LeftThighLen < 5.0 || LeftCalfLen < 5.0 || RightThighLen < 5.0 || RightCalfLen < 5.0) return;
    if (LeftThighLen > 75.0 || LeftCalfLen > 75.0 || RightThighLen > 75.0 || RightCalfLen > 75.0) return;

    class'KFVRBodyIKMath'.static.CaptureBindBasis(CPel, PX, PY, PZ, PelvisBindX, PelvisBindY, PelvisBindZ);

    class'KFVRBodyIKMath'.static.MakeFrame(CLC.Origin - CLT.Origin, PX, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLT, FX, FY, FZ, LThighBindX, LThighBindY, LThighBindZ);
    class'KFVRBodyIKMath'.static.MakeFrame(CLA.Origin - CLC.Origin, PX, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLC, FX, FY, FZ, LCalfBindX, LCalfBindY, LCalfBindZ);
    FootFwd = CLToe.Origin - CLA.Origin;
    FootFwd.Z = 0.0;
    if (VSize(FootFwd) < 0.25) FootFwd = PX; else FootFwd = Normal(FootFwd);
    FootRight = Normal(PZ cross FootFwd);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CLA, FootFwd, FootRight, PZ, LAnkleBindX, LAnkleBindY, LAnkleBindZ);

    class'KFVRBodyIKMath'.static.MakeFrame(CRC.Origin - CRT.Origin, PX, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRT, FX, FY, FZ, RThighBindX, RThighBindY, RThighBindZ);
    class'KFVRBodyIKMath'.static.MakeFrame(CRA.Origin - CRC.Origin, PX, FX, FY, FZ);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRC, FX, FY, FZ, RCalfBindX, RCalfBindY, RCalfBindZ);
    FootFwd = CRToe.Origin - CRA.Origin;
    FootFwd.Z = 0.0;
    if (VSize(FootFwd) < 0.25) FootFwd = PX; else FootFwd = Normal(FootFwd);
    FootRight = Normal(PZ cross FootFwd);
    class'KFVRBodyIKMath'.static.CaptureBindBasis(CRA, FootFwd, FootRight, PZ, RAnkleBindX, RAnkleBindY, RAnkleBindZ);

    bLegsCalibrated = True;
}

simulated function ApplyLegIK(Pawn P, bool bLeft, vector FootTarget, rotator FootRot)
{
    local name ThighBone, CalfBone, AnkleBone;
    local float ThighLen, CalfLen;
    local coords CHip;
    local vector Hip, ClampedAnkle, Knee, Pole, KneeFwd, FX, FY, FZ, AX, AY, AZ;
    local rotator ThighRot, CalfRot, AnkleRot;

    if (!bLegsCalibrated || P == None || P.bDeleteMe) return;
    if (bLeft)
    {
        ThighBone = 'CHR_LThigh'; CalfBone = 'CHR_LCalf'; AnkleBone = 'CHR_LAnkle';
        ThighLen = LeftThighLen; CalfLen = LeftCalfLen;
    }
    else
    {
        ThighBone = 'CHR_RThigh'; CalfBone = 'CHR_RCalf'; AnkleBone = 'CHR_RAnkle';
        ThighLen = RightThighLen; CalfLen = RightCalfLen;
    }

    CHip = P.GetBoneCoords(ThighBone);
    Hip = CHip.Origin;
    Pole = class'KFVRBodyIKMath'.static.LegPoleHint(CurBodyYaw, bLeft, Hip, FootTarget, FootRot);
    if (!class'KFVRBodyIKMath'.static.SolveArm(Hip, FootTarget, Pole, ThighLen, CalfLen, ClampedAnkle, Knee))
        return;

    KneeFwd = Knee - (Hip + ClampedAnkle) * 0.5;
    if (VSize(KneeFwd) < 1.0) KneeFwd = Pole;
    else KneeFwd = Normal(KneeFwd);

    class'KFVRBodyIKMath'.static.MakeFrame(Knee - Hip, KneeFwd, FX, FY, FZ);
    if (bLeft) ThighRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LThighBindX, LThighBindY, LThighBindZ);
    else ThighRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, RThighBindX, RThighBindY, RThighBindZ);

    class'KFVRBodyIKMath'.static.MakeFrame(ClampedAnkle - Knee, KneeFwd, FX, FY, FZ);
    if (bLeft) CalfRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LCalfBindX, LCalfBindY, LCalfBindZ);
    else CalfRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, RCalfBindX, RCalfBindY, RCalfBindZ);

    GetAxes(FootRot, AX, AY, AZ);
    if (bLeft) AnkleRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(AX, AY, AZ, LAnkleBindX, LAnkleBindY, LAnkleBindZ);
    else AnkleRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(AX, AY, AZ, RAnkleBindX, RAnkleBindY, RAnkleBindZ);

    P.SetBoneDirection(ThighBone, ThighRot, , 1.0, 1);
    P.SetBoneDirection(CalfBone, CalfRot, , 1.0, 1);
    P.SetBoneDirection(AnkleBone, AnkleRot, , 1.0, 1);
}

simulated function PoseRemoteFingers(Pawn P, bool bLeft, rotator VRHandRot, int FingerPack)
{
    local vector HX, HY, HZ, DX, DY, DZ;
    local rotator DigitRot;
    local int Finger, Joint, Role;
    local float Thumb, Index, Grip, Curl, Angle, InSign;
    local bool bAction, bCradle;
    local name BoneN;
    if (P == None || P.bDeleteMe) return;

    if (bLeft)
    {
        Thumb   = class'KFVRBodyIKMath'.static.UnpackFingerCurl(FingerPack, 0);
        Index   = class'KFVRBodyIKMath'.static.UnpackFingerCurl(FingerPack, 3);
        Grip    = class'KFVRBodyIKMath'.static.UnpackFingerCurl(FingerPack, 6);
        Role    = class'KFVRBodyIKMath'.static.UnpackGripRole(FingerPack, True);
        bAction = class'KFVRBodyIKMath'.static.UnpackHandFlag(FingerPack, 11);
        bCradle = class'KFVRBodyIKMath'.static.UnpackHandFlag(FingerPack, 12);
        InSign  = 1.0;
    }
    else
    {
        Thumb   = class'KFVRBodyIKMath'.static.UnpackFingerCurl(FingerPack, 13);
        Index   = class'KFVRBodyIKMath'.static.UnpackFingerCurl(FingerPack, 16);
        Grip    = class'KFVRBodyIKMath'.static.UnpackFingerCurl(FingerPack, 19);
        Role    = class'KFVRBodyIKMath'.static.UnpackGripRole(FingerPack, False);
        bAction = class'KFVRBodyIKMath'.static.UnpackHandFlag(FingerPack, 24);
        bCradle = class'KFVRBodyIKMath'.static.UnpackHandFlag(FingerPack, 25);
        InSign  = -1.0;
    }

    GetAxes(VRHandRot, HX, HY, HZ);

    for (Finger = 0; Finger < 5; Finger++)
    {
        if (Finger == 0) Curl = Thumb;
        else if (Finger == 1) Curl = Index;
        else Curl = Grip;

        if (Role == 0 && !bAction)
            Curl = class'KFVRBodyIKMath'.static.RelaxedEmptyFingerCurl(Finger, Curl);
        else
        {
            if (Role > 0 && Finger >= 2) Curl = FMax(Curl, 0.80);
            if (Role == 2 && Finger == 1) Curl = FMax(Curl, 0.80);
            if (Role == 3 && Finger == 1) Curl = FMax(Curl, 0.55);
            if (bAction && bCradle)
            {
                if (Finger == 0) Curl = 0.22;
                else if (Finger == 1) Curl = 0.72;
                else Curl = 0.78;
            }
            else if (bAction)
            {
                if (Finger >= 1) Curl = FMax(Curl, 0.88);
            }
        }

        for (Joint = 0; Joint < 3; Joint++)
        {
            if (bLeft)
            {
                if (Finger == 0) { if (Joint == 0) BoneN = 'CHR_LArmDigit11'; else if (Joint == 1) BoneN = 'CHR_LArmDigit12'; else BoneN = 'CHR_LArmDigit13'; }
                else if (Finger == 1) { if (Joint == 0) BoneN = 'CHR_LArmDigit21'; else if (Joint == 1) BoneN = 'CHR_LArmDigit22'; else BoneN = 'CHR_LArmDigit23'; }
                else if (Finger == 2) { if (Joint == 0) BoneN = 'CHR_LArmDigit31'; else if (Joint == 1) BoneN = 'CHR_LArmDigit32'; else BoneN = 'CHR_LArmDigit33'; }
                else if (Finger == 3) { if (Joint == 0) BoneN = 'CHR_LArmDigit41'; else if (Joint == 1) BoneN = 'CHR_LArmDigit42'; else BoneN = 'CHR_LArmDigit43'; }
                else { if (Joint == 0) BoneN = 'CHR_LArmDigit51'; else if (Joint == 1) BoneN = 'CHR_LArmDigit52'; else BoneN = 'CHR_LArmDigit53'; }
            }
            else
            {
                if (Finger == 0) { if (Joint == 0) BoneN = 'CHR_RArmDigit11'; else if (Joint == 1) BoneN = 'CHR_RArmDigit12'; else BoneN = 'CHR_RArmDigit13'; }
                else if (Finger == 1) { if (Joint == 0) BoneN = 'CHR_RArmDigit21'; else if (Joint == 1) BoneN = 'CHR_RArmDigit22'; else BoneN = 'CHR_RArmDigit23'; }
                else if (Finger == 2) { if (Joint == 0) BoneN = 'CHR_RArmDigit31'; else if (Joint == 1) BoneN = 'CHR_RArmDigit32'; else BoneN = 'CHR_RArmDigit33'; }
                else if (Finger == 3) { if (Joint == 0) BoneN = 'CHR_RArmDigit41'; else if (Joint == 1) BoneN = 'CHR_RArmDigit42'; else BoneN = 'CHR_RArmDigit43'; }
                else { if (Joint == 0) BoneN = 'CHR_RArmDigit51'; else if (Joint == 1) BoneN = 'CHR_RArmDigit52'; else BoneN = 'CHR_RArmDigit53'; }
            }

            if (Finger == 0)
            {
                if (bAction && bCradle)
                    DX = Normal(HX * (0.78 - float(Joint) * 0.05) + HY * (InSign * (0.14 + float(Joint) * 0.06)) + HZ * (0.58 - float(Joint) * 0.12));
                else if (Role > 0)
                    DX = Normal(HX * (0.62 - float(Joint) * 0.08) + HY * (InSign * (0.56 + float(Joint) * 0.10)) + HZ * (0.38 - float(Joint) * 0.22));
                else
                    DX = Normal(HX * (0.68 - float(Joint) * 0.06) + HY * (InSign * (0.24 + 0.42 * Curl)) + HZ * (0.52 - float(Joint) * 0.14 - 0.22 * Curl));
                DY = Normal(HY - DX * (HY dot DX));
                DZ = Normal(DX cross DY);
            }
            else
            {
                if (Role == 1 && Finger == 1)
                {
                    if (Joint == 0) Angle = 0.24 + 0.65 * Curl;
                    else if (Joint == 1) Angle = 0.56 + 1.15 * Curl;
                    else Angle = 0.84 + 1.35 * Curl;
                }
                else
                {
                    if (Joint == 0) Angle = 1.15 * Curl;
                    else if (Joint == 1) Angle = 2.45 * Curl;
                    else Angle = 3.25 * Curl;
                }
                DX = HX * Cos(Angle) + HY * (InSign * Sin(Angle));
                DY = HY * Cos(Angle) - HX * (InSign * Sin(Angle));
                DZ = HZ;
            }
            if (bLeft) DigitRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(DX, DY, DZ, LPalmBindX, LPalmBindY, LPalmBindZ);
            else DigitRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(DX, DY, DZ, RPalmBindX, RPalmBindY, RPalmBindZ);
            P.SetBoneDirection(BoneN, DigitRot, , 1.0, 1);
        }
    }
}

simulated function ApplySpineIK(Pawn P)
{
    local rotator SpineRot;
    if (P == None || P.bDeleteMe) return;
    SpineRot = class'KFVRBodyIKMath'.static.ComputeSpineLeanRotation(CurBodyYaw, CurHeadLocal);
    P.SetBoneDirection('CHR_Spine1', SpineRot, , 0.65, 1);
    P.SetBoneDirection('CHR_Spine2', SpineRot, , 0.85, 1);
    P.SetBoneDirection('CHR_Spine3', SpineRot, , 1.0, 1);
    P.SetBoneDirection('CHR_Ribcage', SpineRot, , 1.0, 1);
}

simulated function ApplyArmIK(Pawn P, bool bLeft, vector HandTarget, rotator HandRot)
{
    local name UpperBone, ForeBone, PalmBone;
    local float UpperLen, LowerLen;
    local coords CShoulder;
    local vector Shoulder, ClampedHand, Elbow, Pole, BendHint, ForeHint;
    local vector FX, FY, FZ, HX, HY, HZ;
    local rotator UpperRot, ForeRot, PalmRot;

    if (bLeft)
    {
        UpperBone = 'CHR_LArmUpper'; ForeBone = 'CHR_LArmForeArm'; PalmBone = 'CHR_LArmPalm';
        UpperLen = LeftUpperLen; LowerLen = LeftLowerLen;
    }
    else
    {
        UpperBone = 'CHR_RArmUpper'; ForeBone = 'CHR_RArmForeArm'; PalmBone = 'CHR_RArmPalm';
        UpperLen = RightUpperLen; LowerLen = RightLowerLen;
    }

    CShoulder = P.GetBoneCoords(UpperBone);
    Shoulder = CShoulder.Origin;
    Pole = class'KFVRBodyIKMath'.static.ArmPoleHint(CurBodyYaw, bLeft, Shoulder, HandTarget);
    if (!class'KFVRBodyIKMath'.static.SolveArm(Shoulder, HandTarget, Pole, UpperLen, LowerLen, ClampedHand, Elbow))
        return;

    BendHint = Normal(Shoulder + ClampedHand - Elbow * 2.0);
    if (VSize(BendHint) < 0.05) BendHint = vect(0, 0, 1);

    class'KFVRBodyIKMath'.static.MakeFrame(Elbow - Shoulder, BendHint, FX, FY, FZ);
    if (bLeft) UpperRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LUppBindX, LUppBindY, LUppBindZ);
    else UpperRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, RUppBindX, RUppBindY, RUppBindZ);

    GetAxes(HandRot, HX, HY, HZ);
    ForeHint = Normal(HZ * 0.72 + BendHint * 0.28);
    if (VSize(ForeHint) < 0.05) ForeHint = HZ;
    class'KFVRBodyIKMath'.static.MakeFrame(ClampedHand - Elbow, ForeHint, FX, FY, FZ);
    if (bLeft) ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LForeBindX, LForeBindY, LForeBindZ);
    else ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, RForeBindX, RForeBindY, RForeBindZ);

    if (bLeft) PalmRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, LPalmBindX, LPalmBindY, LPalmBindZ);
    else PalmRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, RPalmBindX, RPalmBindY, RPalmBindZ);

    P.SetBoneDirection(UpperBone, UpperRot, , 1.0, 1);
    P.SetBoneDirection(ForeBone, ForeRot, , 1.0, 1);
    P.SetBoneDirection(PalmBone, PalmRot, , 1.0, 1);
    PoseRemoteFingers(P, bLeft, HandRot, NetFingerPack);
}

simulated function ApplyHeadIK(Pawn P, rotator HeadRot)
{
    local rotator ClampedHead, NeckRot, BodyRot, TargetHead, TargetNeck;
    local vector HX, HY, HZ;
    BodyRot.Yaw = CurBodyYaw;
    ClampedHead = class'KFVRBodyIKMath'.static.ClampHeadRotation(HeadRot, CurBodyYaw);
    NeckRot = class'KFVRBodyIKMath'.static.LerpRotator(BodyRot, ClampedHead, 0.4);

    GetAxes(NeckRot, HX, HY, HZ);
    TargetNeck = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, NeckBindX, NeckBindY, NeckBindZ);
    P.SetBoneDirection('CHR_Neck', TargetNeck, , 1.0, 1);

    GetAxes(ClampedHead, HX, HY, HZ);
    TargetHead = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, HeadBindX, HeadBindY, HeadBindZ);
    P.SetBoneDirection('CHR_Head', TargetHead, , 1.0, 1);
}

simulated function bool ShouldSkipFirstPersonSelf(Pawn P)
{
    local PlayerController LocalPC;
    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None) return False;
    return LocalPC.Pawn == P && !LocalPC.bBehindView;
}

simulated function CheckServerVersionMatch()
{
    local PlayerController LocalPC;
    if (bVersionChecked || Role == ROLE_Authority || ServerModVersion == "") return;
    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None || LocalPC != PlayerController(Owner)) return;
    bVersionChecked = True;
    if (ServerModVersion != KFVR_NET_VERSION)
    {
        Log("KFVR_VERSION_MISMATCH server=" $ ServerModVersion $ " local=" $ KFVR_NET_VERSION);
        LocalPC.ClientMessage("[KFVR] VERSION MISMATCH: Host is " $ ServerModVersion $ ", your mod is " $ KFVR_NET_VERSION $ ". Update so everyone matches.");
    }
    else
    {
        Log("KFVR_VERSION_OK version=" $ ServerModVersion);
    }
}

simulated function ApplyClientChurchHubScene()
{
    local KFDoorMover DM;
    local KFUseTrigger Trig;
    local ShopVolume S;
    local ChopperProp CP;
    local Mover M;
    if (bClientHubInit || !bNetChurchHub) return;
    bClientHubInit = True;
    foreach AllActors(class'ChopperProp', CP)
    {
        CP.SetPropertyText("ChopperAnim", "Do_Nothing");
        CP.SetPropertyText("ChopperTriggeredAnim", "Do_Nothing");
        CP.bHidden = True;
        CP.AmbientSound = None;
        CP.SoundVolume = 0;
        CP.StopAnimating(True);
        CP.LinkMesh(None);
        CP.SetCollision(False, False, False);
        if (CP.PlayerShadow != None) { CP.PlayerShadow.Destroy(); CP.PlayerShadow = None; }
        if (CP.RealtimeShadow != None) { CP.RealtimeShadow.Destroy(); CP.RealtimeShadow = None; }
    }
    foreach AllActors(class'Mover', M)
    {
        if (M.Tag == 'ChopperTakeOffTC' || M.Tag == 'Chopper1FlyIn')
        {
            M.AmbientSound = None;
            M.SoundVolume = 0;
            M.OpeningSound = None;
            M.OpenedSound = None;
            M.ClosingSound = None;
            M.ClosedSound = None;
            M.MoveAmbientSound = None;
            M.LoopSound = None;
            M.bHidden = True;
        }
    }
    foreach AllActors(class'KFDoorMover', DM)
    {
        if (DM.Tag == 'ChurchFrontDoors' || DM.Tag == 'ChurchSideDoors')
        {
            DM.bSealed = True;
            DM.bKeyLocked = True;
            DM.bDisallowWeld = True;
            DM.bBlockDamagingOfWeld = True;
            DM.WeldStrength = 0.0;
            DM.MyTrigger = None;
        }
    }
    foreach AllActors(class'KFUseTrigger', Trig)
    {
        if (Trig.Event == 'ChurchFrontDoors' || Trig.Event == 'ChurchSideDoors')
        {
            Trig.DoorOwners.Length = 0;
            Trig.bAlwaysShowMessage = False;
            Trig.SetCollision(False, False, False);
        }
    }
    foreach AllActors(class'ShopVolume', S)
    {
        if (S.Event == 'TraderChurch')
            S.bCurrentlyOpen = True;
    }
}

simulated function ShowFlatCrossplayWelcomeOnce(PlayerController LocalPC)
{
    if (bFlatWelcomeShown || LocalPC == None) return;
    bFlatWelcomeShown = True;
    if (bNetChurchHub)
        LocalPC.ClientMessage("[KFVR Crossplay] Welcome to the Church Hub! Open the Trader (B/E), see VR teammates' full-body IK, and type 'mutate ready' in console to Ready Up.");
    else
        LocalPC.ClientMessage("[KFVR Crossplay] Connected to a VR+Flat Crossplay server! VR teammates' full-body IK & hand gestures are live automatically.");
}

// On remote multiplayer clients, dynamically load KFVRGameplay.KFVRWeaponRig ONLY if the client
// has KFVRGameplay.u installed locally (VR players!). Vanilla flatscreen clients have no
// KFVRGameplay.u, so DynamicLoadObject returns None silently -> ZERO 14MB download, 100% stock flat!
simulated function EnsureClientLocalRig()
{
    local PlayerController LocalPC;
    local class<KFVRNetRigBase> RigCls;
    if (Level.NetMode != NM_Client) return;
    CheckServerVersionMatch();
    if (bNetChurchHub) ApplyClientChurchHubScene();
    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None || LocalPC != PlayerController(Owner)) return;
    if (class'KFVRBodyIKMath'.static.UrlFlagEnabled(Level.GetLocalURL(), "KFVRDesktop"))
    {
        ShowFlatCrossplayWelcomeOnce(LocalPC);
        return;
    }
    if (LocalPC.Pawn == None || LocalPC.Pawn.Health <= 0) return;

    if ((LocalRig == None || LocalRig.bDeleteMe || LocalRig.Owner != LocalPC) && !bTriedRigLoad)
    {
        bTriedRigLoad = True;
        RigCls = class<KFVRNetRigBase>(DynamicLoadObject("KFVRGameplay.KFVRWeaponRig", class'Class', True));
        if (RigCls != None)
        {
            LocalRig = Spawn(RigCls, LocalPC);
            if (LocalRig != None)
                LocalRig.bPhysicalReloadDefault = True;
        }
    }
    if (LocalRig != None && !LocalRig.bDeleteMe)
    {
        LocalRig.PC = LocalPC;
        LocalRig.BodyReplica = self;
        if (bNetChurchHub)
        {
            LocalRig.bChurchHubMode = True;
            LocalRig.bSafeRoomAutoMenu = True;
        }
        if (!bFlatWelcomeShown && !LocalRig.IsVrTrackingLive() && Level.TimeSeconds > 2.5)
            ShowFlatCrossplayWelcomeOnce(LocalPC);
    }
    else if (!bFlatWelcomeShown && Level.TimeSeconds > 2.0)
    {
        ShowFlatCrossplayWelcomeOnce(LocalPC);
    }
}

simulated function Tick(float Delta)
{
    local float RealDelta, Alpha;
    local vector LeftWorld, RightWorld, LFootWorld, RFootWorld, PX, PY, PZ;
    local rotator ClampedPelvis, PelvisTarget;
    local PlayerController PC;
    local bool bFbtLive;

    if (Role == ROLE_Authority)
    {
        PC = PlayerController(Owner);
        if (PC == None || PC.bDeleteMe) { Destroy(); return; }
        if (PC.Pawn != BoundPawn)
        {
            if (CalibratedPawn != None) ClearIK(CalibratedPawn);
            BoundPawn = PC.Pawn;
            bCalibrated = False;
            if (BoundPawn == None || BoundPawn.Health <= 0) ServerClearVRPose();
            NetUpdateTime = Level.TimeSeconds - 1.0;
        }
        if (BoundPawn != None)
        {
            SetLocation(BoundPawn.Location);
            if (Level.TimeSeconds <= ServerAimUntil && BoundPawn.Health > 0 && Viewport(PC.Player) == None)
            {
                PC.SetRotation(ServerAimRot);
                BoundPawn.EyeHeight = ServerEyeZ;
            }
        }
    }

    if (Level.NetMode == NM_DedicatedServer) return;

    EnsureClientLocalRig();

    if (CalibratedPawn != None && CalibratedPawn != BoundPawn)
    {
        ClearIK(CalibratedPawn);
        CalibratedPawn = None; CalibratedMesh = None; bCalibrated = False;
    }

    if (BoundPawn == None || BoundPawn.bDeleteMe || BoundPawn.Health <= 0 || BoundPawn.Mesh == None)
    {
        if (bIKApplied && CalibratedPawn != None) ClearIK(CalibratedPawn);
        bHasInterp = False;
        return;
    }

    if (ShouldSkipFirstPersonSelf(BoundPawn))
    {
        if (bLocalFullBodyActive) return;
        if (bIKApplied) ClearIK(BoundPawn);
        return;
    }

    RealDelta = Delta / FMax(Level.TimeDilation, 0.05);
    if (PoseSeq != LastSeenSeq)
    {
        LastSeenSeq = PoseSeq;
        StaleAge = 0.0;
        if ((PoseFlags & 7) == 0) bHasInterp = False;
        else if (!bHasInterp)
        {
            CurBodyYaw = NetBodyYaw;
            CurHeadLocal = NetHeadLocal; CurHeadRot = NetHeadRot;
            CurLeftLocal = NetLeftLocal; CurLeftRot = NetLeftRot;
            CurRightLocal = NetRightLocal; CurRightRot = NetRightRot;
            bHasInterp = True;
        }
    }
    else
    {
        StaleAge += RealDelta;
    }

    if ((PoseFlags & 7) == 0 || !bHasInterp || StaleAge > STALE_TIMEOUT_S)
    {
        if (bIKApplied) ClearIK(BoundPawn);
        bHasFbtInterp = False;
        return;
    }

    if (!CalibratePawn(BoundPawn)) return;

    Alpha = FClamp(RealDelta * 20.0, 0.0, 1.0);
    CurBodyYaw = class'KFVRBodyIKMath'.static.LerpAngle(CurBodyYaw, NetBodyYaw, Alpha);
    CurHeadLocal = CurHeadLocal + (NetHeadLocal - CurHeadLocal) * Alpha;
    CurHeadRot = class'KFVRBodyIKMath'.static.LerpRotator(CurHeadRot, NetHeadRot, Alpha);
    CurLeftLocal = CurLeftLocal + (NetLeftLocal - CurLeftLocal) * Alpha;
    CurLeftRot = class'KFVRBodyIKMath'.static.LerpRotator(CurLeftRot, NetLeftRot, Alpha);
    CurRightLocal = CurRightLocal + (NetRightLocal - CurRightLocal) * Alpha;
    CurRightRot = class'KFVRBodyIKMath'.static.LerpRotator(CurRightRot, NetRightRot, Alpha);

    if (FbtSeq != LastSeenFbtSeq)
    {
        LastSeenFbtSeq = FbtSeq;
        FbtStaleAge = 0.0;
        if ((FbtFlags & 7) == 0) bHasFbtInterp = False;
        else if (!bHasFbtInterp)
        {
            CurWaistLocal = NetWaistLocal; CurWaistRot = NetWaistRot;
            CurLFootLocal = NetLFootLocal; CurLFootRot = NetLFootRot;
            CurRFootLocal = NetRFootLocal; CurRFootRot = NetRFootRot;
            bHasFbtInterp = True;
        }
    }
    else
    {
        FbtStaleAge += RealDelta;
    }
    bFbtLive = bLegsCalibrated && (FbtFlags & 7) != 0 && bHasFbtInterp && FbtStaleAge <= STALE_TIMEOUT_S;

    if (bFbtLive)
    {
        CurWaistLocal = CurWaistLocal + (NetWaistLocal - CurWaistLocal) * Alpha;
        CurWaistRot = class'KFVRBodyIKMath'.static.LerpRotator(CurWaistRot, NetWaistRot, Alpha);
        CurLFootLocal = CurLFootLocal + (NetLFootLocal - CurLFootLocal) * Alpha;
        CurLFootRot = class'KFVRBodyIKMath'.static.LerpRotator(CurLFootRot, NetLFootRot, Alpha);
        CurRFootLocal = CurRFootLocal + (NetRFootLocal - CurRFootLocal) * Alpha;
        CurRFootRot = class'KFVRBodyIKMath'.static.LerpRotator(CurRFootRot, NetRFootRot, Alpha);
        if ((FbtFlags & FBT_WAIST_VALID) != 0)
        {
            ClampedPelvis = class'KFVRBodyIKMath'.static.ClampPelvisRotation(CurWaistRot, CurBodyYaw);
            GetAxes(ClampedPelvis, PX, PY, PZ);
            PelvisTarget = class'KFVRBodyIKMath'.static.ApplyBindBasis(PX, PY, PZ, PelvisBindX, PelvisBindY, PelvisBindZ);
            BoundPawn.SetBoneDirection('CHR_Pelvis', PelvisTarget, , 1.0, 1);
        }
        else
        {
            BoundPawn.SetBoneDirection('CHR_Pelvis', rot(0,0,0), , 0.0, 1);
        }
    }
    else if (bFbtIKApplied)
    {
        ClearFbtBones(BoundPawn);
    }

    ApplySpineIK(BoundPawn);
    BoundPawn.BoneRefresh();

    if (bFbtLive)
    {
        if ((FbtFlags & FBT_LFOOT_VALID) != 0)
        {
            LFootWorld = class'KFVRBodyIKMath'.static.PawnLocalToWorld(CurLFootLocal, BoundPawn.Location, CurBodyYaw);
            ApplyLegIK(BoundPawn, True, LFootWorld, CurLFootRot);
        }
        else
        {
            BoundPawn.SetBoneDirection('CHR_LThigh', rot(0,0,0), , 0.0, 1);
            BoundPawn.SetBoneDirection('CHR_LCalf', rot(0,0,0), , 0.0, 1);
            BoundPawn.SetBoneDirection('CHR_LAnkle', rot(0,0,0), , 0.0, 1);
        }
        if ((FbtFlags & FBT_RFOOT_VALID) != 0)
        {
            RFootWorld = class'KFVRBodyIKMath'.static.PawnLocalToWorld(CurRFootLocal, BoundPawn.Location, CurBodyYaw);
            ApplyLegIK(BoundPawn, False, RFootWorld, CurRFootRot);
        }
        else
        {
            BoundPawn.SetBoneDirection('CHR_RThigh', rot(0,0,0), , 0.0, 1);
            BoundPawn.SetBoneDirection('CHR_RCalf', rot(0,0,0), , 0.0, 1);
            BoundPawn.SetBoneDirection('CHR_RAnkle', rot(0,0,0), , 0.0, 1);
        }
        bFbtIKApplied = True;
    }

    if ((PoseFlags & POSE_HEAD_VALID) != 0)
        ApplyHeadIK(BoundPawn, CurHeadRot);
    else
    {
        BoundPawn.SetBoneDirection('CHR_Head', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_Neck', rot(0,0,0), , 0.0, 1);
    }

    if ((PoseFlags & POSE_LEFT_VALID) != 0)
    {
        LeftWorld = class'KFVRBodyIKMath'.static.PawnLocalToWorld(CurLeftLocal, BoundPawn.Location, CurBodyYaw);
        ApplyArmIK(BoundPawn, True, LeftWorld, CurLeftRot);
    }
    else
    {
        BoundPawn.SetBoneDirection('CHR_LArmUpper', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_LArmForeArm', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_LArmPalm', rot(0,0,0), , 0.0, 1);
        ClearFingerBones(BoundPawn, True);
    }

    if ((PoseFlags & POSE_RIGHT_VALID) != 0)
    {
        RightWorld = class'KFVRBodyIKMath'.static.PawnLocalToWorld(CurRightLocal, BoundPawn.Location, CurBodyYaw);
        ApplyArmIK(BoundPawn, False, RightWorld, CurRightRot);
    }
    else
    {
        BoundPawn.SetBoneDirection('CHR_RArmUpper', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_RArmForeArm', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_RArmPalm', rot(0,0,0), , 0.0, 1);
        ClearFingerBones(BoundPawn, False);
    }

    SyncRemoteWeaponAttachment(BoundPawn);
    bIKApplied = True;
}

simulated function Destroyed()
{
    if (CalibratedPawn != None) ClearIK(CalibratedPawn);
    if (BoundPawn != None && BoundPawn != CalibratedPawn) ClearIK(BoundPawn);
    if (LocalRig != None && !LocalRig.bDeleteMe) LocalRig.Destroy();
    Super.Destroyed();
}

defaultproperties
{
    RemoteRole=ROLE_SimulatedProxy
    bAlwaysRelevant=True
    bNetNotify=False
    NetUpdateFrequency=20.0
    NetPriority=2.0
    bAlwaysTick=True
}
