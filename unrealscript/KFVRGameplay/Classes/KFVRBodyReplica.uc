// Replicated per-player VR body IK presenter for multiplayer.
// Both VR and unmodified flat-screen clients receive this actor automatically
// via bAddToServerPackages=True and see VR players' head turns and waving arms.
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
const KFVR_NET_VERSION = "v0.2.55-preview";

var Pawn BoundPawn;
var string ServerModVersion;
var bool bVersionChecked, bFlatWelcomeShown;
var bool bNetIsVRPlayer;
// Replicated West London Church Hub & Co-op Lobby state + End-of-Match Map Vote state
var bool bNetChurchHub, bNetLobbyReady, bNetLobbyHostActive, bClientHubInit;
var int NetLobbyMapIndex, NetLobbyDiffIndex, NetLobbyLengthIndex, NetLobbyCountdownTenths;
var string NetLobbyMapName;
var string NetVotedMapName;
var int NetMapVoteCountdownTenths;
var bool bNetMapVoteStarted;
var byte NetMatchEndType; // 0 = active match, 1 = Squad Wiped / Defeat, 2 = Victory / Boss Defeated
var KFVRDevMutator ServerMutator;
var int PoseSeq;
var byte PoseFlags;
var int NetBodyYaw, NetFingerPack;
var vector NetHeadLocal, NetLeftLocal, NetRightLocal;
var rotator NetHeadRot, NetLeftRot, NetRightRot;

// Server-side authoritative VR combat & rate-limit state (Listen & Dedicated Servers)
var rotator ServerAimRot;
var float ServerEyeZ, ServerAimUntil;
var float NextServerBashTime, NextServerHealTime, NextServerThrowTime, LastServerMagEjectTime;
var Pawn ServerMeleeHitPawns[8];
var float ServerMeleeHitTimes[8];
var int ServerMeleeHitCursor;

// Client-side interpolation & presentation state
var int LastSeenSeq;
var float StaleAge;
var bool bHasInterp, bIKApplied;
var int CurBodyYaw;
var vector CurHeadLocal, CurLeftLocal, CurRightLocal;
var rotator CurHeadRot, CurLeftRot, CurRightRot;
var Actor LastRepWeaponAtt;
var name LastRepWeaponBone;
var bool bRepWeaponHidden;

// Owner-side upload throttling & local Full-Body IK option
var float SendAccum;
var bool bLocalWasActive, bLocalFullBodyActive, bHeadHiddenLocal;
var KFVRWeaponRig LocalRig;

// Dedicated local-only 1st-person Full-Body IK avatar (bOnlyOwnerSee=True):
// never fights KFHumanPawn's hunched combat anims or mutates pawn hitboxes/replication,
// proportionally scales the entire character so 3P hands match 1P hands-only size, stands
// cleanly upright, articulates all 15 fingers per hand, and anchors the single Wrist PDA!
var KFVRHoloFrame LocalBody;
var Mesh LocalBodyMesh;
var bool bLocalBodyCalibrated, bLocalWristValid;
var float LocalBodyScale, LocalRawHandSpan, LocalRawUpperLen, LocalRawLowerLen;
var float LocalRawNeckX, LocalRawNeckZ;
var vector LocalWristCenter, LocalForeAxis;
var rotator LocalWristHandRot;
var float LocalWristUnits;
var name LocalAnimPlaying;
var vector LocLUppBindX, LocLUppBindY, LocLUppBindZ;
var vector LocLForeBindX, LocLForeBindY, LocLForeBindZ;
var vector LocLPalmBindX, LocLPalmBindY, LocLPalmBindZ;
var vector LocRUppBindX, LocRUppBindY, LocRUppBindZ;
var vector LocRForeBindX, LocRForeBindY, LocRForeBindZ;
var vector LocRPalmBindX, LocRPalmBindY, LocRPalmBindZ;
var vector LocLeftElbowWorld, LocLeftWristWorld, LocRightElbowWorld, LocRightWristWorld;

// Per-mesh runtime bone calibration (auto-measured from BoundPawn's stock skeleton)
var Mesh CalibratedMesh;
var Pawn CalibratedPawn;
var bool bCalibrated;
var float LeftUpperLen, LeftLowerLen, RightUpperLen, RightLowerLen;
var vector HeadBindX, HeadBindY, HeadBindZ;
var vector NeckBindX, NeckBindY, NeckBindZ;
var vector LUppBindX, LUppBindY, LUppBindZ;
var vector LForeBindX, LForeBindY, LForeBindZ;
var vector LPalmBindX, LPalmBindY, LPalmBindZ;
var vector RUppBindX, RUppBindY, RUppBindZ;
var vector RForeBindX, RForeBindY, RForeBindZ;
var vector RPalmBindX, RPalmBindY, RPalmBindZ;

replication
{
    reliable if (bNetDirty && Role == ROLE_Authority)
        BoundPawn, ServerModVersion, bNetIsVRPlayer, PoseSeq, PoseFlags, NetBodyYaw, NetFingerPack,
        NetHeadLocal, NetHeadRot, NetLeftLocal, NetLeftRot, NetRightLocal, NetRightRot,
        bNetChurchHub, bNetLobbyReady, bNetLobbyHostActive,
        NetLobbyMapIndex, NetLobbyMapName, NetLobbyDiffIndex, NetLobbyLengthIndex, NetLobbyCountdownTenths,
        NetVotedMapName, NetMapVoteCountdownTenths, bNetMapVoteStarted, NetMatchEndType;

    unreliable if (Role < ROLE_Authority)
        ServerSendVRPose, ServerSetVRAim;

    reliable if (Role < ROLE_Authority)
        ServerClearVRPose, ServerSetLobbyReady, ServerHubFreeTopUp,
        ServerHostLobbySettings, ServerHostForceStart, ServerSpawnPdaWisp, ServerApplyCharacterLive,
        ServerCastMapVote, ServerVRAimedFire, ServerVRDualFire, ServerVRMeleeStrike,
        ServerVRBashStrike, ServerVROffhandHeal, ServerVROffhandThrowGrenade, ServerVRSyncMagAmmo;
}

static function string GetModVersion()
{
    return KFVR_NET_VERSION;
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
    if (PoseFlags == 0) return;
    PoseFlags = 0;
    PoseSeq++;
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

function ServerVRAimedFire(KFWeapon W, byte Mode, rotator AimRot, float EyeZ)
{
    local PlayerController PC;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    if (W == None || W.Owner != PC.Pawn || PC.Pawn.Weapon != W || Mode > 1) return;
    ServerAimRot = AimRot;
    ServerEyeZ = FClamp(EyeZ, -18.0, 56.0);
    ServerAimUntil = Level.TimeSeconds + 0.22;
    PC.SetRotation(ServerAimRot);
    PC.Pawn.EyeHeight = ServerEyeZ;
    W.ServerStartFire(Mode);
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
// Strictly validates weapon ownership, range, stock-FireRate anti-waggle floor, damage bounds, and
// drives authentic Zed decapitation, directional gibbing & 3rd-person swing visuals for flat teammates!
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
    // Allow main weapon OR offhand melee weapon in inventory when dual-wielding melee
    if (PC.Pawn.Weapon != M && (Flags & 16) == 0) return;

    bHeavy    = (Flags & 1) != 0;
    bHeadHit  = (Flags & 2) != 0;
    bCleanCut = (Flags & 4) != 0;
    bBackstab = (Flags & 8) != 0;

    if (bHeavy) Mode = KFMeleeFire(M.GetFireMode(1));
    if (Mode == None) Mode = KFMeleeFire(M.GetFireMode(0));
    if (Mode == None) return;

    // Server-authoritative range check (prevents remote hit exploits)
    MaxRange = FMax(75.0, Mode.weaponRange) + Target.CollisionRadius + 80.0;
    if (VSize(Target.Location - PC.Pawn.Location) > MaxRange) return;

    // Server-authoritative per-target cadence check respecting Berserker attack speed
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

    // Trigger 3P swing animation/effects so flatscreen teammates see your melee attack!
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

// Server-authoritative VR fist punch / firearm buttstroke bash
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

// Server-authoritative offhand Med Syringe jab (self OR physically healing any flat/VR teammate!)
function ServerVROffhandHeal(Pawn Target)
{
    local PlayerController PC;
    local Inventory Inv;
    local Syringe Syr;
    local KFPlayerReplicationInfo KFPRI;
    local int Cost, BaseBoost, HealAmt;
    local float Potency;
    local bool bSelf;
    PC = PlayerController(Owner);
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0 || Level.TimeSeconds < NextServerHealTime) return;
    if (Target == None || Target.Health <= 0 || Target.Health >= Target.HealthMax) return;
    bSelf = (Target == PC.Pawn);
    if (!bSelf)
    {
        if (KFHumanPawn(Target) == None) return;
        if (VSize(Target.Location - PC.Pawn.Location) > 135.0) return;
    }
    for (Inv = PC.Pawn.Inventory; Inv != None; Inv = Inv.Inventory)
    {
        if (Syringe(Inv) != None) { Syr = Syringe(Inv); break; }
    }
    if (Syr == None) return;
    if (bSelf) { Cost = 500; BaseBoost = Max(Syr.HealBoostAmount, 50); }
    else { Cost = 250; BaseBoost = Max(Syr.HealBoostAmount, 50); }
    if (Syr.AmmoAmount(0) < Cost) return;

    Potency = 1.0;
    KFPRI = KFPlayerReplicationInfo(PC.PlayerReplicationInfo);
    if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        Potency = KFPRI.ClientVeteranSkill.static.GetHealPotency(KFPRI);
    HealAmt = class'KFVROffhandTools'.static.ComputeOffhandHealAmount(BaseBoost, Potency);
    if (!Syr.ConsumeAmmo(0, Cost)) return;

    Target.GiveHealth(HealAmt, Target.HealthMax);
    if (!bSelf && KFPRI != None) KFPRI.Score += 15;
    NextServerHealTime = Level.TimeSeconds + 0.85;
}

// Server-authoritative physical VR grenade throw (offhand or primary Frag with real hand arc!)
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

// Server-authoritative physical manual reload sync for remote VR clients (ActionType: 0=Eject, 1=Shell/Chamber, 2=MagComplete)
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
        // Eject magazine: only drops mag to 0 or 1 (+1 in chamber)
        NewMag = Clamp(DesiredMag, 0, Min(1, MaxAllowed));
        LastServerMagEjectTime = Level.TimeSeconds;
    }
    else if (ActionType == 1)
    {
        // Single-round shell insertion / break-action / revolver chamber sync
        NewMag = Clamp(DesiredMag, 0, MaxAllowed);
    }
    else
    {
        // Complete magazine insert: enforce sane physical cadence (>= 0.20s since eject if previously full)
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
    Clean = class'KFVRMainMenu'.static.StripMapExtension(MapName);
    if (Clean == "" || class'KFVRMainMenu'.static.IsExcludedSystemMap(Clean)) return;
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
    // Only the Listen Server host (local viewport owner) or admin can change Co-op Lobby settings!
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
    if (bLocalWasActive && SendAccum < 0.05) return; // 20 Hz cap
    SendAccum = 0.0;
    bLocalWasActive = True;

    HLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(HeadWorld, PawnRoot, BodyYaw);
    LLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(LeftWorld, PawnRoot, BodyYaw);
    RLoc = class'KFVRBodyIKMath'.static.WorldToPawnLocal(RightWorld, PawnRoot, BodyYaw);
    ServerSendVRPose(Flags, BodyYaw, HLoc, HeadRot, LLoc, LeftRot, RLoc, RightRot, FingerPack);
}

simulated function ClearLocalPose()
{
    if (!bLocalWasActive) return;
    bLocalWasActive = False;
    SendAccum = 0.0;
    ServerClearVRPose();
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

simulated function RestoreLocalFullBody(Pawn P)
{
    if (LocalBody != None && !LocalBody.bDeleteMe)
        LocalBody.bHidden = True;
    if (P != None && !P.bDeleteMe)
    {
        if (bHeadHiddenLocal)
        {
            P.SetBoneScale(0, 1.0, 'CHR_Head');
            P.SetBoneScale(1, 1.0, 'CHR_Neck');
            P.SetBoneScale(2, 1.0, 'CHR_LArmPalm');
            P.SetBoneScale(3, 1.0, 'CHR_RArmPalm');
        }
        if (bLocalFullBodyActive)
        {
            P.bOwnerNoSee = True;
            if (xPawn(P) != None && xPawn(P).WeaponAttachment != None)
                xPawn(P).WeaponAttachment.bOwnerNoSee = False;
        }
    }
    bHeadHiddenLocal = False;
    bLocalFullBodyActive = False;
    bLocalWristValid = False;
}

simulated function bool EnsureLocalBodyCalibrated(Pawn P)
{
    local coords CU, CF, CP, CM, CI, CL, CN;
    local vector FX, FY, FZ, BendHint, AnatFwd, AnatThumb, AnatSide;
    local int I;
    if (P == None || P.Mesh == None) return False;
    if (LocalBody == None || LocalBody.bDeleteMe)
    {
        LocalBody = Spawn(class'KFVRHoloFrame', P);
        if (LocalBody == None) LocalBody = Spawn(class'KFVRHoloFrame', self);
        if (LocalBody == None) return False;
        // KFVRHoloFrame has RemoteRole=ROLE_None (100% local-only, never replicates in MP);
        // keep bOnlyOwnerSee=False so local VR cameras & mirrors always render it reliably!
        LocalBody.bOnlyOwnerSee = False;
        LocalBody.bUnlit = False;
        LocalBody.AmbientGlow = 26;
        LocalBody.bHidden = True;
        LocalBodyMesh = None;
        bLocalBodyCalibrated = False;
        LocalAnimPlaying = '';
    }
    if (LocalBody.Owner != P)
        LocalBody.SetOwner(P);

    if (LocalBodyMesh != P.Mesh || !bLocalBodyCalibrated)
    {
        LocalBody.SetDrawType(DT_Mesh);
        LocalBody.LinkMesh(P.Mesh);
        LocalBodyMesh = P.Mesh;
        LocalBody.SetDrawScale(1.0);
        LocalBody.SetDrawScale3D(vect(1, 1, 1));
        LocalBody.PrePivot = P.PrePivot;
        LocalBody.SetLocation(vect(0, 0, 0));
        LocalBody.SetRotation(rot(0, 0, 0));
        if (LocalBody.HasAnim('Idle_Rest')) { LocalBody.PlayAnim('Idle_Rest', 0.0, 0.0); LocalAnimPlaying = 'Idle_Rest'; }
        else if (LocalBody.HasAnim('Idle_Knife')) { LocalBody.PlayAnim('Idle_Knife', 0.0, 0.0); LocalAnimPlaying = 'Idle_Knife'; }
        LocalBody.SetAnimFrame(0.0);
        LocalBody.StopAnimating();
        // Clear any prior overrides before sampling pure stock bone bases
        LocalBody.SetBoneDirection('CHR_LArmUpper', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_LArmForeArm', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_LArmPalm', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmUpper', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmForeArm', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmPalm', rot(0,0,0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_Spine1', UprightSpineRotation(0), , 1.0, 1);
        LocalBody.SetBoneDirection('CHR_Spine2', UprightSpineRotation(0), , 1.0, 1);
        LocalBody.SetBoneDirection('CHR_Spine3', UprightSpineRotation(0), , 1.0, 1);
        LocalBody.SetBoneDirection('CHR_Ribcage', UprightSpineRotation(0), , 1.0, 1);
        LocalBody.SetBoneScale(0, 1.0, 'CHR_Head');
        LocalBody.SetBoneScale(1, 1.0, 'CHR_Neck');
        LocalBody.BoneRefresh();

        // Calibrate LEFT arm & hand directly from live knuckle/joint bone positions (100% mesh-agnostic!)
        CU = LocalBody.GetBoneCoords('CHR_LArmUpper');
        CF = LocalBody.GetBoneCoords('CHR_LArmForeArm');
        CP = LocalBody.GetBoneCoords('CHR_LArmPalm');
        CM = LocalBody.GetBoneCoords('CHR_LArmDigit31');
        CI = LocalBody.GetBoneCoords('CHR_LArmDigit21');
        CL = LocalBody.GetBoneCoords('CHR_LArmDigit51');
        CN = LocalBody.GetBoneCoords('CHR_Neck');

        LocalRawUpperLen = VSize(CF.Origin - CU.Origin);
        LocalRawLowerLen = VSize(CP.Origin - CF.Origin);
        LocalRawHandSpan = VSize(CM.Origin - CP.Origin);
        LocalRawNeckX = CN.Origin.X;
        LocalRawNeckZ = CN.Origin.Z;

        BendHint = Normal(CU.Origin + CP.Origin - CF.Origin * 2.0);
        if (VSize(BendHint) < 0.05) BendHint = vect(1, 0, 0);
        class'KFVRBodyIKMath'.static.MakeFrame(CF.Origin - CU.Origin, BendHint, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CU, FX, FY, FZ, LocLUppBindX, LocLUppBindY, LocLUppBindZ);

        AnatThumb = Normal(CI.Origin - CL.Origin);
        if (VSize(AnatThumb) < 0.05) AnatThumb = BendHint;
        class'KFVRBodyIKMath'.static.MakeFrame(CP.Origin - CF.Origin, AnatThumb, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CF, FX, FY, FZ, LocLForeBindX, LocLForeBindY, LocLForeBindZ);

        AnatFwd = Normal(CM.Origin - CP.Origin);
        if (VSize(AnatFwd) < 0.05) AnatFwd = Normal(CP.Origin - CF.Origin);
        AnatThumb = Normal(AnatThumb - AnatFwd * (AnatThumb dot AnatFwd));
        if (VSize(AnatThumb) < 0.05) AnatThumb = vect(0, 0, 1);
        AnatSide = Normal(AnatThumb cross AnatFwd);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CP, AnatFwd, AnatSide, AnatThumb, LocLPalmBindX, LocLPalmBindY, LocLPalmBindZ);

        // Calibrate RIGHT arm & hand directly from live knuckle/joint bone positions!
        CU = LocalBody.GetBoneCoords('CHR_RArmUpper');
        CF = LocalBody.GetBoneCoords('CHR_RArmForeArm');
        CP = LocalBody.GetBoneCoords('CHR_RArmPalm');
        CM = LocalBody.GetBoneCoords('CHR_RArmDigit31');
        CI = LocalBody.GetBoneCoords('CHR_RArmDigit21');
        CL = LocalBody.GetBoneCoords('CHR_RArmDigit51');

        BendHint = Normal(CU.Origin + CP.Origin - CF.Origin * 2.0);
        if (VSize(BendHint) < 0.05) BendHint = vect(1, 0, 0);
        class'KFVRBodyIKMath'.static.MakeFrame(CF.Origin - CU.Origin, BendHint, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CU, FX, FY, FZ, LocRUppBindX, LocRUppBindY, LocRUppBindZ);

        AnatThumb = Normal(CI.Origin - CL.Origin);
        if (VSize(AnatThumb) < 0.05) AnatThumb = BendHint;
        class'KFVRBodyIKMath'.static.MakeFrame(CP.Origin - CF.Origin, AnatThumb, FX, FY, FZ);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CF, FX, FY, FZ, LocRForeBindX, LocRForeBindY, LocRForeBindZ);

        AnatFwd = Normal(CM.Origin - CP.Origin);
        if (VSize(AnatFwd) < 0.05) AnatFwd = Normal(CP.Origin - CF.Origin);
        AnatThumb = Normal(AnatThumb - AnatFwd * (AnatThumb dot AnatFwd));
        if (VSize(AnatThumb) < 0.05) AnatThumb = vect(0, 0, 1);
        AnatSide = Normal(AnatThumb cross AnatFwd);
        class'KFVRBodyIKMath'.static.CaptureBindBasis(CP, AnatFwd, AnatSide, AnatThumb, LocRPalmBindX, LocRPalmBindY, LocRPalmBindZ);

        if (LocalRawUpperLen < 4.0 || LocalRawUpperLen > 60.0) LocalRawUpperLen = 20.64;
        if (LocalRawLowerLen < 4.0 || LocalRawLowerLen > 60.0) LocalRawLowerLen = 15.09;
        if (LocalRawHandSpan < 2.0 || LocalRawHandSpan > 16.0) LocalRawHandSpan = 6.105;
        bLocalBodyCalibrated = True;
    }

    // Keep skins 100% synced with the player's current character choice (zero extra texture RAM!)
    if (LocalBody.Skins.Length != P.Skins.Length)
        LocalBody.Skins.Length = P.Skins.Length;
    for (I = 0; I < P.Skins.Length; I++)
        LocalBody.Skins[I] = P.Skins[I];
    return True;
}

simulated function PoseLocalBodyFingers(bool bLeft, rotator VRHandRot, float Thumb, float Index, float Grip, int Role, bool bCradle, bool bAction)
{
    local vector HX, HY, HZ, DX, DY, DZ;
    local rotator DigitRot;
    local int Finger, Joint;
    local float Curl, Angle, InSign;
    local name BoneN;
    if (LocalBody == None) return;

    // Bend fingers in canonical VR hand frame (HX=fingers fwd, HZ=thumb up, HY=palm-in on Left / back-out on Right),
    // then map through the character's live-calibrated palm bind basis!
    GetAxes(VRHandRot, HX, HY, HZ);
    InSign = 1.0;
    if (!bLeft) InSign = -1.0;

    for (Finger = 0; Finger < 5; Finger++)
    {
        if (Finger == 0) Curl = Thumb;
        else if (Finger == 1) Curl = Index;
        else Curl = Grip;

        if (Role == 0 && !bAction)
            Curl = class'KFVRHandVisual'.static.RelaxedEmptyFingerCurl(Finger, Curl);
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
            if (bLeft) DigitRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(DX, DY, DZ, LocLPalmBindX, LocLPalmBindY, LocLPalmBindZ);
            else DigitRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(DX, DY, DZ, LocRPalmBindX, LocRPalmBindY, LocRPalmBindZ);
            LocalBody.SetBoneDirection(BoneN, DigitRot, , 1.0, 1);
        }
    }
}

simulated function ApplyLocalArmIK(bool bLeft, vector HandTarget, rotator HandRot, float Units,
    float Thumb, float Index, float Grip, int Role, bool bCradle, bool bAction)
{
    local name UpperBone, ForeBone, PalmBone;
    local float UpperLen, LowerLen;
    local coords CShoulder;
    local vector Shoulder, ClampedHand, Elbow, Pole, BendHint, ForeHint;
    local vector FX, FY, FZ, HX, HY, HZ;
    local rotator UpperRot, ForeRot, PalmRot;

    if (LocalBody == None) return;
    if (bLeft)
    {
        UpperBone = 'CHR_LArmUpper'; ForeBone = 'CHR_LArmForeArm'; PalmBone = 'CHR_LArmPalm';
    }
    else
    {
        UpperBone = 'CHR_RArmUpper'; ForeBone = 'CHR_RArmForeArm'; PalmBone = 'CHR_RArmPalm';
    }

    UpperLen = LocalRawUpperLen * LocalBodyScale;
    LowerLen = LocalRawLowerLen * LocalBodyScale;

    CShoulder = LocalBody.GetBoneCoords(UpperBone);
    Shoulder = CShoulder.Origin;

    Pole = class'KFVRBodyIKMath'.static.ArmPoleHint(CurBodyYaw, bLeft, Shoulder, HandTarget);
    if (!class'KFVRBodyIKMath'.static.SolveArm(Shoulder, HandTarget, Pole, UpperLen, LowerLen, ClampedHand, Elbow))
        return;

    // Store exact analytical 0-frame IK Elbow & Wrist positions (never stale GetBoneCoords readback!)
    if (bLeft) { LocLeftElbowWorld = Elbow; LocLeftWristWorld = ClampedHand; }
    else { LocRightElbowWorld = Elbow; LocRightWristWorld = ClampedHand; }

    // Match the exact canonical frames captured live in EnsureLocalBodyCalibrated!
    BendHint = Normal(Shoulder + ClampedHand - Elbow * 2.0);
    if (VSize(BendHint) < 0.05) BendHint = vect(0, 0, 1);

    class'KFVRBodyIKMath'.static.MakeFrame(Elbow - Shoulder, BendHint, FX, FY, FZ);
    if (bLeft) UpperRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LocLUppBindX, LocLUppBindY, LocLUppBindZ);
    else UpperRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LocRUppBindX, LocRUppBindY, LocRUppBindZ);

    // Smoothly blend forearm thumb-side hint toward VR hand's thumb edge (+HZ) for natural pronation/supination!
    GetAxes(HandRot, HX, HY, HZ);
    ForeHint = Normal(HZ * 0.72 + BendHint * 0.28);
    if (VSize(ForeHint) < 0.05) ForeHint = HZ;
    class'KFVRBodyIKMath'.static.MakeFrame(ClampedHand - Elbow, ForeHint, FX, FY, FZ);
    if (bLeft) ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LocLForeBindX, LocLForeBindY, LocLForeBindZ);
    else ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LocRForeBindX, LocRForeBindY, LocRForeBindZ);

    // Exact live-calibrated anatomical palm frame (HX=fingers fwd, HY=Thumb x Fwd, HZ=thumb up)
    if (bLeft) PalmRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, LocLPalmBindX, LocLPalmBindY, LocLPalmBindZ);
    else PalmRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(HX, HY, HZ, LocRPalmBindX, LocRPalmBindY, LocRPalmBindZ);

    LocalBody.SetBoneDirection(UpperBone, UpperRot, , 1.0, 1);
    LocalBody.SetBoneDirection(ForeBone, ForeRot, , 1.0, 1);
    LocalBody.SetBoneDirection(PalmBone, PalmRot, , 1.0, 1);

    PoseLocalBodyFingers(bLeft, HandRot, Thumb, Index, Grip, Role, bCradle, bAction);
}

// Local first-person Full-Body IK (0ms latency): renders a dedicated local-only
// upright, proportionally hand-matched character body (matching 1P hands-only size)
// with full 15-bone finger tracking, zero hunched posture, zero duplicate 1P hands,
// and an exact concentric wrist anchor for the single Wrist PDA!
simulated function ApplyLocalFullBodyPose(bool bEnable, byte Flags, int BodyYaw,
    vector LeftWorld, rotator LeftRot, vector RightWorld, rotator RightRot, optional KFVRWeaponRig RigRef)
{
    local PlayerController LocalPC;
    local Pawn P;
    local vector HeadPos, BFwd, BRight, BUp, DesiredNeck, BodyPos, VelXY;
    local rotator BodyYawRot, UprightRot;
    local float Units, TargetPalmSpan, SpeedXY;
    local name WantAnim;
    local float LT, LI, LG, RT, RI, RG;
    local int LRole, RRole;
    local bool bLCradle, bLAct, bRCradle, bRAct, bOffLeft;

    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None) return;
    P = LocalPC.Pawn;
    if (P == None || P.bDeleteMe || P.Health <= 0 || P.Mesh == None || !bEnable || LocalPC.bBehindView || (Flags & 3) == 0)
    {
        if (bLocalFullBodyActive || bHeadHiddenLocal || (LocalBody != None && !LocalBody.bHidden))
        {
            RestoreLocalFullBody(P);
            if (CalibratedPawn != None && CalibratedPawn != P) RestoreLocalFullBody(CalibratedPawn);
            if (P != None && !LocalPC.bBehindView) ClearIK(P);
        }
        return;
    }

    if (!EnsureLocalBodyCalibrated(P)) return;

    // Keep actual Pawn hidden locally (zero hitbox/replication mutation & zero hunched combat overlay!)
    P.bOwnerNoSee = True;
    bHeadHiddenLocal = False;

    Units = 50.0;
    HeadPos = P.Location + vect(0, 0, 1) * P.BaseEyeHeight;
    TargetPalmSpan = 4.28;
    bOffLeft = True;
    if (RigRef != None)
    {
        if (RigRef.Tracking.UnitsPerMetre >= 1.0) Units = RigRef.Tracking.UnitsPerMetre;
        HeadPos = RigRef.Tracking.HeadPosition;
        bOffLeft = !RigRef.bCfgLeftHanded;
        if (RigRef.LeftHand != None && RigRef.LeftHand.bNativeHandMesh && RigRef.LeftHand.NativePalmSpan > 0.5 && RigRef.LeftHand.ModelUnitsPerMetre > 1.0)
            TargetPalmSpan = RigRef.LeftHand.NativePalmSpan * (Units / RigRef.LeftHand.ModelUnitsPerMetre) * 1.12;
        else
            TargetPalmSpan = 0.086 * Units;

        if (RigRef.LeftHand != None)
        {
            LT = RigRef.LeftHand.ThumbCurl; LI = RigRef.LeftHand.IndexCurl; LG = RigRef.LeftHand.GripCurl;
            LRole = RigRef.LeftHand.GripRole; bLCradle = RigRef.LeftHand.bBarrelCradlePose; bLAct = RigRef.LeftHand.bActionAttached;
        }
        if (RigRef.RightHand != None)
        {
            RT = RigRef.RightHand.ThumbCurl; RI = RigRef.RightHand.IndexCurl; RG = RigRef.RightHand.GripCurl;
            RRole = RigRef.RightHand.GripRole; bRCradle = RigRef.RightHand.bBarrelCradlePose; bRAct = RigRef.RightHand.bActionAttached;
        }
    }

    LocalBodyScale = ComputeHandMatchedScale(TargetPalmSpan, LocalRawHandSpan);
    CurBodyYaw = BodyYaw;
    BodyYawRot.Yaw = BodyYaw; BodyYawRot.Pitch = 0; BodyYawRot.Roll = 0;
    GetAxes(BodyYawRot, BFwd, BRight, BUp);

    // Choose clean upright standing or walking legs animation (NEVER hunched combat Idle_Rifle!)
    VelXY = P.Velocity; VelXY.Z = 0.0;
    SpeedXY = VSize(VelXY);
    if (SpeedXY > 30.0 && LocalBody.HasAnim('WalkF_Knife')) WantAnim = 'WalkF_Knife';
    else if (LocalBody.HasAnim('Idle_Rest')) WantAnim = 'Idle_Rest';
    else WantAnim = 'Idle_Knife';
    if (LocalAnimPlaying != WantAnim && LocalBody.HasAnim(WantAnim))
    {
        LocalAnimPlaying = WantAnim;
        if (SpeedXY > 30.0) LocalBody.LoopAnim(WantAnim, FClamp(SpeedXY / 145.0, 0.55, 1.45), 0.12);
        else LocalBody.LoopAnim(WantAnim, 0.35, 0.15);
    }

    // Place scaled upright body cleanly underneath the player's HMD neck (never in your face!)
    DesiredNeck = HeadPos - BFwd * (0.068 * Units) - vect(0, 0, 1) * (0.135 * Units);
    BodyPos = DesiredNeck - vect(0, 0, 1) * (LocalRawNeckZ * LocalBodyScale) - BFwd * (LocalRawNeckX * LocalBodyScale);

    LocalBody.PrePivot = P.PrePivot;
    LocalBody.SetDrawScale(LocalBodyScale);
    LocalBody.SetDrawScale3D(vect(1, 1, 1));
    LocalBody.SetLocation(BodyPos);
    LocalBody.SetRotation(BodyYawRot);

    // Straighten entire upper spine upright (zero hunched back!) and hide ONLY Head/Neck!
    UprightRot = UprightSpineRotation(BodyYaw);
    LocalBody.SetBoneDirection('CHR_Spine1', UprightRot, , 1.0, 1);
    LocalBody.SetBoneDirection('CHR_Spine2', UprightRot, , 1.0, 1);
    LocalBody.SetBoneDirection('CHR_Spine3', UprightRot, , 1.0, 1);
    LocalBody.SetBoneDirection('CHR_Ribcage', UprightRot, , 1.0, 1);
    LocalBody.SetBoneDirection('CHR_LArmCollar', rot(0, 0, 0), , 0.0, 1);
    LocalBody.SetBoneDirection('CHR_RArmCollar', rot(0, 0, 0), , 0.0, 1);
    LocalBody.SetBoneScale(0, 0.001, 'CHR_Head');
    LocalBody.SetBoneScale(1, 0.001, 'CHR_Neck');
    LocalBody.SetBoneScale(2, 1.0, 'CHR_LArmPalm');
    LocalBody.SetBoneScale(3, 1.0, 'CHR_RArmPalm');
    LocalBody.BoneRefresh();

    if ((Flags & POSE_LEFT_VALID) != 0)
        ApplyLocalArmIK(True, LeftWorld, LeftRot, Units, LT, LI, LG, LRole, bLCradle, bLAct);
    else
    {
        LocalBody.SetBoneDirection('CHR_LArmUpper', rot(0, 0, 0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_LArmForeArm', rot(0, 0, 0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_LArmPalm', rot(0, 0, 0), , 0.0, 1);
    }

    if ((Flags & POSE_RIGHT_VALID) != 0)
        ApplyLocalArmIK(False, RightWorld, RightRot, Units, RT, RI, RG, RRole, bRCradle, bRAct);
    else
    {
        LocalBody.SetBoneDirection('CHR_RArmUpper', rot(0, 0, 0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmForeArm', rot(0, 0, 0), , 0.0, 1);
        LocalBody.SetBoneDirection('CHR_RArmPalm', rot(0, 0, 0), , 0.0, 1);
    }

    LocalBody.BoneRefresh();
    LocalBody.bHidden = False;
    bLocalFullBodyActive = True;

    // Expose exact 0-frame analytical IK wrist position + forearm axis (never stale GetBoneCoords readback!)
    // so KFVRStatusDisplay wraps the SINGLE Wrist PDA concentrically around the character's actual wrist!
    if (bOffLeft && (Flags & POSE_LEFT_VALID) != 0)
    {
        LocalForeAxis = Normal(LocLeftWristWorld - LocLeftElbowWorld);
        LocalWristHandRot = LeftRot;
        if (VSize(LocalForeAxis) > 0.1)
            LocalWristCenter = LocLeftWristWorld - LocalForeAxis * (0.044 * Units);
    }
    else if (!bOffLeft && (Flags & POSE_RIGHT_VALID) != 0)
    {
        LocalForeAxis = Normal(LocRightWristWorld - LocRightElbowWorld);
        LocalWristHandRot = RightRot;
        if (VSize(LocalForeAxis) > 0.1)
            LocalWristCenter = LocRightWristWorld - LocalForeAxis * (0.044 * Units);
    }
    else
    {
        LocalForeAxis = vect(0, 0, 0);
    }
    if (VSize(LocalForeAxis) > 0.1)
    {
        LocalWristUnits = Units * FClamp(LocalBodyScale / 0.72, 0.88, 1.12);
        bLocalWristValid = True;
    }
    else
    {
        bLocalWristValid = False;
    }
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

simulated function ClearIK(Pawn P)
{
    RestoreLocalFullBody(P);
    RestoreRemoteWeaponAttachment(P);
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

    // Clear any prior overrides before sampling the pure stock skeleton pose.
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

    // Exact live knuckle-calibrated anatomical basis for LEFT arm & hand (works on ALL 56+ KF1 skins!)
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

    // Exact live knuckle-calibrated anatomical basis for RIGHT arm & hand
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
    bCalibrated = True;
    return True;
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
            Curl = class'KFVRHandVisual'.static.RelaxedEmptyFingerCurl(Finger, Curl);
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

    // Forearm pronation/supination twist following the VR hand's thumb axis!
    GetAxes(HandRot, HX, HY, HZ);
    ForeHint = Normal(HZ * 0.72 + BendHint * 0.28);
    if (VSize(ForeHint) < 0.05) ForeHint = HZ;
    class'KFVRBodyIKMath'.static.MakeFrame(ClampedHand - Elbow, ForeHint, FX, FY, FZ);
    if (bLeft) ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, LForeBindX, LForeBindY, LForeBindZ);
    else ForeRot = class'KFVRBodyIKMath'.static.ApplyBindBasis(FX, FY, FZ, RForeBindX, RForeBindY, RForeBindZ);

    // Exact live knuckle-calibrated anatomical palm frame (HX=fingers fwd, HY=Thumb x Fwd, HZ=thumb up)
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

// On remote multiplayer clients, ensure the owning local PlayerController has a
// local KFVRWeaponRig wired to this replica (100% inert on vanilla flatscreen clients
// where KFVRRuntime.dll is absent -> Tracking.Serial == 0; full VR on VR clients!).
simulated function EnsureClientLocalRig()
{
    local PlayerController LocalPC;
    if (Level.NetMode != NM_Client) return;
    CheckServerVersionMatch();
    if (bNetChurchHub) ApplyClientChurchHubScene();
    LocalPC = Level.GetLocalPlayerController();
    if (LocalPC == None || LocalPC != PlayerController(Owner)) return;
    if (class'KFVRDevMutator'.static.UrlFlagEnabled(Level.GetLocalURL(), "KFVRDesktop"))
    {
        ShowFlatCrossplayWelcomeOnce(LocalPC);
        return;
    }
    if (LocalPC.Pawn == None || LocalPC.Pawn.Health <= 0) return;
    if (LocalRig == None || LocalRig.bDeleteMe || LocalRig.Owner != LocalPC)
    {
        LocalRig = Spawn(class'KFVRWeaponRig', LocalPC);
        if (LocalRig != None)
        {
            LocalRig.bPhysicalReloadDefault = True;
        }
    }
    if (LocalRig != None)
    {
        LocalRig.PC = LocalPC;
        LocalRig.BodyReplica = self;
        if (bNetChurchHub)
        {
            LocalRig.bChurchHubMode = True;
            LocalRig.bSafeRoomAutoMenu = True;
        }
        // If this is a vanilla flatscreen client (no OpenXR DLL writing Tracking.Serial),
        // greet them once with crossplay Church Hub ready-up controls!
        if (!bFlatWelcomeShown && LocalRig.Tracking.Serial <= 0 && Level.TimeSeconds > 2.5)
            ShowFlatCrossplayWelcomeOnce(LocalPC);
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

simulated function Tick(float Delta)
{
    local float RealDelta, Alpha;
    local vector LeftWorld, RightWorld;
    local PlayerController PC;

    // Server-side lifetime tracking & authoritative VR aim window for remote VR clients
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
            // Keep server-side PC.Rotation & Pawn.EyeHeight locked to the VR barrel across a shot
            // (never calls ClientSetRotation, so the remote VR client's headset camera stays 100% untouched!)
            if (Level.TimeSeconds <= ServerAimUntil && BoundPawn.Health > 0 && Viewport(PC.Player) == None)
            {
                PC.SetRotation(ServerAimRot);
                BoundPawn.EyeHeight = ServerEyeZ;
            }
        }
    }

    // Dedicated server never runs visual character IK.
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
        // If local Full-Body IK mode is active, ApplyLocalFullBodyPose drives this pawn directly at 0ms latency.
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
        return;
    }

    if (!CalibratePawn(BoundPawn)) return;

    // Smooth remote pose interpolation at display cadence
    Alpha = FClamp(RealDelta * 20.0, 0.0, 1.0);
    CurBodyYaw = class'KFVRBodyIKMath'.static.LerpAngle(CurBodyYaw, NetBodyYaw, Alpha);
    CurHeadLocal = CurHeadLocal + (NetHeadLocal - CurHeadLocal) * Alpha;
    CurHeadRot = class'KFVRBodyIKMath'.static.LerpRotator(CurHeadRot, NetHeadRot, Alpha);
    CurLeftLocal = CurLeftLocal + (NetLeftLocal - CurLeftLocal) * Alpha;
    CurLeftRot = class'KFVRBodyIKMath'.static.LerpRotator(CurLeftRot, NetLeftRot, Alpha);
    CurRightLocal = CurRightLocal + (NetRightLocal - CurRightLocal) * Alpha;
    CurRightRot = class'KFVRBodyIKMath'.static.LerpRotator(CurRightRot, NetRightRot, Alpha);

    // 1. Torso upright stance + natural corner-peek / crouch spine lean (refresh before reading shoulders!)
    ApplySpineIK(BoundPawn);
    BoundPawn.BoneRefresh();

    // 2. Full 3DoF VR head & neck tracking
    if ((PoseFlags & POSE_HEAD_VALID) != 0)
        ApplyHeadIK(BoundPawn, CurHeadRot);
    else
    {
        BoundPawn.SetBoneDirection('CHR_Head', rot(0,0,0), , 0.0, 1);
        BoundPawn.SetBoneDirection('CHR_Neck', rot(0,0,0), , 0.0, 1);
    }

    // 3. Left & Right analytical 2-bone arm IK + forearm pronation + 30-bone live finger gestures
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

    // 4. Sync 3P weapon attachment hand (left/right handed) & empty-hand holster visibility
    SyncRemoteWeaponAttachment(BoundPawn);
    bIKApplied = True;
}

simulated function Destroyed()
{
    if (LocalBody != None) { LocalBody.Destroy(); LocalBody = None; }
    LocalBodyMesh = None;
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
