// Explicit standalone development rig. Native input writes only Tracking on the
// existing game-thread Tick boundary; actors and weapon effects remain script-owned.
// Uses config(User) so UE2 natively reads/writes the isolated -userini=<profile>\KFVRUser.ini!
class KFVRWeaponRig extends KFVRNetRigBase config(User);
struct TrackingPacket
{
    var vector LeftPosition;
    var rotator LeftRotation;
    var vector RightPosition;
    var rotator RightRotation;
    var float LeftTrigger, LeftGrip, RightTrigger, RightGrip;
    var float LeftThumb, LeftIndex, LeftCurl, RightThumb, RightIndex, RightCurl;
    var vector HeadPosition;
    var rotator HeadRotation;
    var rotator BodyRotation;
    var float UnitsPerMetre;
    var int Flags, Serial, InputSerial;
    var float InputSeconds;
};
struct FeedbackPacket
{
    var int Serial;
    var float LeftAmplitude, RightAmplitude;
    var int LeftMs, RightMs;
    var int LeftSerial, RightSerial;
};
struct SettingsPacket
{
    var int Version, Flags;
    var float SnapDegrees, SmoothSpeedDeg, HeightOffsetMetres;
    var int Serial;
};
struct HoloRenderPacket
{
    var int Active;
    var int Circular;
    var vector LensCenter;
    var vector BoreDir;
    var vector SightRight;
    var vector SightUp;
    var vector ZeroPoint;
    var float HalfW;
    var float HalfH;
    var float AngularScale;
};
struct FbtPacket
{
    var vector WaistPos;
    var rotator WaistRot;
    var vector LeftFootPos;
    var rotator LeftFootRot;
    var vector RightFootPos;
    var rotator RightFootRot;
    var int Flags, Serial, Reserved;
};
var TrackingPacket Tracking;
var FeedbackPacket Feedback;
var SettingsPacket LiveSettings;
var HoloRenderPacket HoloData;
var FbtPacket FbtData;
var config bool bCfgSmoothTurn, bCfgHeadMove, bCfgLeftHanded, bCfgSwapSticks, bCfgSeatedMode;
var config bool bCfgFullBodyIK, bCfgShowForearms, bCfgHoloSights, bCfgVisorHUD, bCfgVisorSimplified, bCfgSingleRoundReload, bCfgDualAutoReload, bCfgScopeSmoothing, bCfgWheelSlowMo, bCfgHideBileBlood, bCfgVisualPolish, bCfgSirenComfort, bCfgCustomHolsters, bCfgCustomRadialRig, bCfgWristInside, bCfgRigDisabled;
var config bool bCfgFbtEnabled;
var config int CfgFbtWaistSlot, CfgFbtLFootSlot, CfgFbtRFootSlot;
var config vector CfgFbtWaistMX, CfgFbtWaistMY, CfgFbtWaistMZ;
var config vector CfgFbtLFootMX, CfgFbtLFootMY, CfgFbtLFootMZ;
var config vector CfgFbtRFootMX, CfgFbtRFootMY, CfgFbtRFootMZ;
var config vector CfgFbtWaistOff;
var config float CfgFbtLFootZOff, CfgFbtRFootZOff;
var config int CfgVignetteLevel, CfgVisorSize, CfgRigSlotOpacity;
var config int CfgVoiceMode, CfgMicMode, CfgVoiceRadiusM;
var config float CfgSnapDegrees, CfgSmoothSpeed, CfgHeightOffsetM;
var config vector CfgSlotPos[8];
var config float CfgSlotRadius[8];
var config vector CfgRadialFragPos, CfgRadialAmmoPos;
var config float CfgRadialFragRadius, CfgRadialAmmoRadius;
var config string CfgFavWeapons[24];
var config string CfgJoinAddress;
var int LastTraderTab;
var class<KFVeterancyTypes> LastTraderVet;
var int RigEditProfile, RigEditActiveSlot, RigEditActiveRadiusCm;
var KFWeapon Gun, HandSource, LastDroppableWeapon;
var Pawn BoundPawn;
var KFWeapon InventoryWeapons[16];
var KFVRWeaponVisual InventoryVisuals[16];
var int InventorySlots[16];
var int DoorUseCount;
var byte InventoryVisualFailed[16];
var int InventoryCount, ActiveIndex, SwitchCount, ReloadCount;
var bool bReloadArmed, bReloadPrevious, bCycleArmed, bCyclePrevious, bCycleWheelOpened;
var float CycleHoldTime;
var KFVRWeaponVisual Visual;
var KFVRHandVisual LeftHand, RightHand;
var KFVRStatusDisplay StatusDisplay;
var KFVRWeaponWheel WeaponWheel;
var KFVRVisorHUD VisorHUD;
var KFVRHintTooltip HintTooltip;
var bool bWeaponWheelFailed, bVisorHudFailed, bHintTooltipFailed;
var int DualManualCompletions;
var KFVRAmmoSupplyVisual AmmoSupply;
var bool bAmmoSupplyFailed;
var KFVRTraderPanel Trader;
var KFVRGrenadeControl GrenadeControl;
var KFVRLocalFullBody LocalFullBody;
var KFVRPhysicalMelee PhysicalMelee;
var KFVRDualMeleeControl DualMelee;
var KFVRChamberReload ChamberReload;
var KFVRUniversalReload UniversalReload;
var bool bDryClickLatched;
var KFVRMainMenu VRMenu;
var KFVRFlashlight Flashlight;
var KFVRHoloSight HoloSight;
var KFVRScopeLens ScopeLens;
var KFVRDoorControl DoorControl;
var KFVRHolsterProps HolsterProps;
var KFVRWeaponEffects WeaponEffects;
var KFVROffhandTools OffhandTools;
var KFVRBashAndPunch BashAndPunch;
var KFVRGenericDualControl GenericDual;
var KFVRDamageIndicator DamageIndicator;
var bool bDamageIndicatorFailed;
var KFVRVisualPolish VisualPolish;
var bool bVisualPolishApplied;
var KFWeapon LastAmmoGun, GenericReloadGun;
var int LastMagAmmo, LastTotalAmmo, LastAltTotalAmmo, GenericReloadStage;
var float RecoilPitchDeg, RecoilKickM, RecoilYawDeg, NextFlameHapticTime;
var float GenericReloadElapsed, GenericReloadDur;
var bool bHoldingGenericMag, bGenericMagGripPrev;
var Sound SndGenMagOut, SndGenMagIn, SndGenBolt, SndKsgOut, SndKsgIn, SndRevOpen, SndRevIn, SndRevClose, SndShellLoad;
var bool bSafeRoomMenuShown, bDualHipDipLatched;
var bool bMatchEndPopupShown;
var float MatchEndDetectTime;
var bool bFlashlightOn, bFlashlightArmed, bFlashlightPrevious;
var bool bMenuBtnArmed, bMenuBtnPrev;
var bool bCheatInfAmmo, bCheatInfDosh, bCheatGhost;
var float NextCheatSweepTime;
var bool bTempleHover, bTempleGripArmed, bTempleGripPrev;
var bool bVoiceAudioApplied, bVoiceMicMuted, bVoicePttNearChin, bVoicePttGripArmed, bVoicePttGripPrev, bVoicePttTransmitting;
var float NextVoiceChannelCheckTime;
var bool bRigEditMode, bReturnToMenuAfterRigEdit, bWasHolsteredBeforeRigEdit, bHolsterConfigDirty, bTraderTrigArmed, bTraderTrigPrev;
var float TraderReopenCooldown;
var Sound FlashlightClickSound;
var bool bJumpArmed, bJumpPrevious, bCrouchArmed, bCrouchPrevious, bSeatedCrouch;
var bool bPistolSupportHeld;
var rotator SmoothedPistolAim;
var int LastKnownHealth, LastKnownArmor, LastPublishedSirenBits;
var float NextGrabRumbleTime, SpawnGraceUntil, SirenIntensity, NextSirenHapticTime;
var vector SirenSourceLoc;
var bool bLoggedSpawnEquip, bLoggedNoTrack;
var bool bStatusFailed,bLeftHandFailed,bRightHandFailed;
var KFVRManualReload ManualReload;
var KFVRManualReload InventoryManuals[16];
var bool bManualArmed,bManualPrevious,bUseArmed,bUsePrevious;
var int UseCount;
var bool bMeleeTest,bArmTest;
var bool bGenericAimActive,bGenericWantsFire,bGenericWantsAltFire,bAltFiring,bAltTriggerArmed;
var bool bFireModeArmed,bFireModePrevious;
var bool bStockSyrPrevContact, bStockSyrTrigArmed, bStockWeldFiring;
var int StockWeldMode;
var float NextStockSyrHealTime;
var KFVRMeleeTarget MeleeTarget;
var KFVRSupportGripState SupportGrip;
var bool bSupportHeld,bSupportArmed,bSupportPrevious,bUseGrabbedSupport,bFixedHandguardHold;
var int SupportGrabs,SupportReleases,SupportFrames;
var vector SupportPosition,GrabbedSupportLocal;
var float SupportDirectionDot,GrabbedBarrelSlideM;
var vector MuzzleLocation, LastTraceStart, LastTraceDirection, HolsterLocation;
var rotator AimRotation, TorsoRotation;
var int LastBodyYaw;
var bool bTorsoInit;
var float LastRemoteAimSendTime;
var int LastSerial, AppliedFrames, TraceCount, HolsterCount, DrawCount;
var float LastInputTime, Recoil, SavedHandedness;
var bool bTracking, bTriggerArmed, bFiring, bHolstered, bGripPrevious, bGripArmed, bHandednessOverridden;
// Runtime Full-Body Tracking (FBT) calibration & solved tracker state
var bool bFbtCalibrating, bFbtCalTrigArmed, bFbtCalCancelArmed, bFbtCalCancelPrev, bFbtCalClearArmed, bFbtCalClearPrev;
var float FbtCalStartTime, FbtNextToastTime;
var byte FbtActiveFlags;
var int FbtCandidateMask;
var vector FbtWaistWorld, FbtLFootWorld, FbtRFootWorld;
var rotator FbtWaistRot, FbtLFootRot, FbtRFootRot;

// Immutable shot-time data for the read-only observer. Current hand poses can
// change after a shot; they must never be used to diagnose an older trace.
// Odd/even sequence brackets publication for readers outside the game thread.
var int LastShotSequence, LastShotSerial, LastShotInputSerial, LastShotPresentationSerial;
var int LastShotFireMode;
var float LastShotTime, LastShotStockSpread, LastShotAppliedSpread;
var string LastShotWeapon;
var vector LastShotStart, LastShotAimDirection, LastShotDirection;
var int PresentationSerial;
function RecordShot(Weapon W, int FireMode, vector Start, rotator IntendedAim, rotator FiredAim, float StockSpread, float AppliedSpread)
{
    LastShotSequence++;
    LastShotInputSerial=Tracking.InputSerial;
    LastShotPresentationSerial=PresentationSerial;
    LastShotTime=Level.TimeSeconds;
    LastShotWeapon=string(W.Class);
    LastShotFireMode=FireMode;
    LastShotStart=Start;
    LastShotAimDirection=vector(IntendedAim);
    LastShotDirection=vector(FiredAim);
    LastShotStockSpread=StockSpread;
    LastShotAppliedSpread=AppliedSpread;
    LastShotSerial++;
    LastShotSequence++;
}
function PulseRight(float Strength, int DurationMs)
{
    Feedback.RightAmplitude=FClamp(Strength,0.0,1.0); Feedback.RightMs=Clamp(DurationMs,0,100);
    Feedback.RightSerial++; Feedback.Serial++;
}
function PulseLeft(float Strength, int DurationMs)
{
    Feedback.LeftAmplitude=FClamp(Strength,0.0,1.0); Feedback.LeftMs=Clamp(DurationMs,0,100);
    Feedback.LeftSerial++; Feedback.Serial++;
}
function bool EnableManualReload()
{
    if (ManualReload!=None) return True;
    if (Gun==None || Visual==None || Gun.bIsReloading || bHolstered || !Visual.ManualReloadReady()
        || KFVRTrackedDualies(Gun)!=None) return False;
    ManualReload=Spawn(class'KFVRManualReload',self);
    if (ManualReload==None) return False;
    if (!ManualReload.Initialize(self,Gun)) { ManualReload.Destroy(); ManualReload=None; return False; }
    InventoryManuals[ActiveIndex]=ManualReload;
    Gun.StopFire(0); bFiring=False; bTriggerArmed=False;
    return True;
}
function bool UseClassicDualAutoReload()
{
    return bCfgDualAutoReload || !bPhysicalReloadDefault;
}

function ToggleManualReload()
{
    if (Gun==None || Visual==None || Gun.bIsReloading || bHolstered) return;
    if (KFVRTrackedDualies(Gun)!=None)
    {
        if (Visual.bPhysicalProfile && Visual.bTranslationCalibrated) KFVRTrackedDualies(Gun).ToggleBelt();
        return;
    }
    if (!Visual.ManualReloadReady()) return;
    if (ManualReload!=None)
    {
        if (!ManualReload.CanDisable()) return;
        if (Visual!=None) Visual.ClearMechanicalPose();
        ManualReload.Destroy(); ManualReload=None; InventoryManuals[ActiveIndex]=None;
    }
    else
    {
        if (!EnableManualReload()) return;
    }
    InventoryManuals[ActiveIndex]=ManualReload;
    bTriggerArmed=False; Gun.StopFire(0); bFiring=False; PulseLeft(0.5,40);
}
function PruneInventory()
{
    local int I,J;
    for (I=InventoryCount-1;I>=0;I--)
    {
        if (InventoryWeapons[I]!=None && InventoryWeapons[I].Owner==BoundPawn) continue;
        if (InventoryVisuals[I]!=None) InventoryVisuals[I].Destroy();
        if (InventoryManuals[I]!=None) InventoryManuals[I].Destroy();
        for (J=I;J<InventoryCount-1;J++)
        {
            InventoryWeapons[J]=InventoryWeapons[J+1]; InventoryVisuals[J]=InventoryVisuals[J+1];
            InventorySlots[J]=InventorySlots[J+1]; InventoryVisualFailed[J]=InventoryVisualFailed[J+1]; InventoryManuals[J]=InventoryManuals[J+1];
        }
        InventoryCount--; InventoryWeapons[InventoryCount]=None; InventoryVisuals[InventoryCount]=None; InventoryManuals[InventoryCount]=None;
    }
    if (ManualReload!=None && (ManualReload.Gun==None || ManualReload.Gun.Owner!=BoundPawn))
    { ManualReload.Destroy(); ManualReload=None; }
    if (Gun==None || Gun.Owner!=BoundPawn) { ResetSupport(); if (Gun!=None) Gun.StopFire(0); Gun=None; Visual=None; bFiring=False; bTriggerArmed=False; }
    for (I=0;I<InventoryCount;I++) if (InventoryWeapons[I]==Gun) ActiveIndex=I;
    if (Gun==None && InventoryCount>0) { Gun=InventoryWeapons[0]; ActiveIndex=0; }
    ManualReload=InventoryManuals[ActiveIndex];
}
static function bool IsManualCycleWeapon(KFWeapon W)
{
    if (W == None) return False;
    return Winchester(W) != None || SPSniperRifle(W) != None || M99SniperRifle(W) != None
        || Shotgun(W) != None || TrenchGun(W) != None || W.IsA('KSGShotgun');
}
function SanitizeWeaponAudio(KFWeapon W)
{
    if (W==None) return;
    if (KFMeleeGun(W)!=None) { if (W.TransientSoundVolume>0.55) W.TransientSoundVolume=0.55; }
    else if (W.TransientSoundVolume>1.0) W.TransientSoundVolume=1.0;
    // Silence stock hidden-viewmodel Fire animation sound notifies (lever/bolt/pump foley)
    // on manual-cycle weapons so cycling audio ONLY plays when the player physically cycles!
    if (bPhysicalReloadDefault && IsManualCycleWeapon(W))
        W.EnableChannelNotify(0, 0);
}
function SyncActiveWeapon(KFWeapon Desired, optional bool bUnholster)
{
    local int I;
    if (Desired==None) return;
    PruneInventory();
    for (I=0;I<InventoryCount;I++)
    {
        if (InventoryWeapons[I]!=Desired) continue;
        if (Gun!=Desired)
        {
            if (KFVRTrackedSyringe(Gun)!=None) KFVRTrackedSyringe(Gun).ResetInput();
            if (KFVRTrackedWelder(Gun)!=None) KFVRTrackedWelder(Gun).ResetInput();
            if (KFVRTrackedKnife(Gun)!=None) KFVRTrackedKnife(Gun).ResetMotion();
            if (KFVRTrackedDualies(Gun)!=None) KFVRTrackedDualies(Gun).StoreForSwitch();
            if (GenericDual!=None) GenericDual.HideVisual();
            if (Visual!=None) Visual.ClearGenericMagReloadAnim();
            GenericReloadGun=None; bHoldingGenericMag=False;
            if (ManualReload!=None) ManualReload.StoreForSwitch();
            if (UniversalReload!=None) { UniversalReload.ClearPose(); UniversalReload.Destroy(); UniversalReload=None; }
            if (GrenadeControl!=None) GrenadeControl.ResetInput();
            ResetSupport();
            bFiring=False; bTriggerArmed=False; Recoil=0.0;
            RecoilPitchDeg=0.0; RecoilKickM=0.0; RecoilYawDeg=0.0;
            LastAmmoGun=None;
        }
        Gun=Desired; ActiveIndex=I; Visual=InventoryVisuals[I]; ManualReload=InventoryManuals[I];
        if (bUnholster && (Trader==None || !Trader.bOpen)) bHolstered=False;
        return;
    }
}
static function bool IsUnarmedDummyWeapon(Weapon W)
{
    return W == None || W.IsA('Dummy_JoggingWeapon');
}

function RegisterWeapon(KFWeapon W, int Slot)
{
    local int I;
    if (W==None || IsUnarmedDummyWeapon(W)) return;
    SanitizeWeaponAudio(W);
    if (BoundPawn!=Pawn(W.Owner))
    {
        ReleaseInput();
        for (I=0;I<InventoryCount;I++)
        {
            if (InventoryVisuals[I]!=None) InventoryVisuals[I].Destroy();
            if (InventoryManuals[I]!=None) InventoryManuals[I].Destroy();
            InventoryManuals[I]=None; InventoryVisuals[I]=None; InventoryWeapons[I]=None; InventoryVisualFailed[I]=0;
        }
        if (ManualReload!=None) { ManualReload.Destroy(); ManualReload=None; }
        if (LeftHand!=None) { LeftHand.Destroy(); LeftHand=None; }
        if (RightHand!=None) { RightHand.Destroy(); RightHand=None; }
        bLeftHandFailed=False; bRightHandFailed=False;
        InventoryCount=0; ActiveIndex=0; Gun=None; Visual=None; HandSource=None;
        bHolstered=False; LastKnownHealth=0; LastKnownArmor=0; GenericReloadGun=None; bHoldingGenericMag=False;
        SpawnGraceUntil=Level.TimeSeconds+1.5; bLoggedSpawnEquip=False; bLoggedNoTrack=False;
        BoundPawn=Pawn(W.Owner);
    }
    PruneInventory();
    if (KFVRTrackedSingle(W)!=None || KFVRTrackedDualies(W)!=None || HandSource==None) HandSource=W;
    for (I=0;I<InventoryCount;I++) if (InventoryWeapons[I]==W) return;
    if (InventoryCount>=16) return;
    InventoryWeapons[InventoryCount]=W; InventorySlots[InventoryCount]=Slot; InventoryVisualFailed[InventoryCount]=0;
    InventoryCount++;
    if (PC!=None && PC.Pawn!=None && PC.Pawn.Weapon==W) { Gun=W; ActiveIndex=InventoryCount-1; bHolstered=False; }
    else if (Gun==None) { Gun=W; ActiveIndex=InventoryCount-1; }
}
function bool ActiveFor(Weapon W) { return Active() && Gun==W; }
function bool WantsFireFor(Weapon W) { return Gun==W && WantsFire(); }
function UseTracked()
{
    local vector HitLocation,HitNormal,HandPos,End;
    local KFDoorMover Door;
    local Actor T;
    local ShopVolume S;
    if (!bTracking || PC==None || PC.Pawn==None || PC.Pawn.Health<=0 || !PC.Pawn.bCanUse || !DominantTracked()) return;
    HandPos = DominantHandPosition();
    if (PC.Pawn.Trace(HitLocation,HitNormal,HandPos,Tracking.HeadPosition,True)!=None)
        HandPos = Tracking.HeadPosition;
    End = HandPos + vector(DominantHandRotation()) * (1.4 * Tracking.UnitsPerMetre);
    Door = KFDoorMover(PC.Pawn.Trace(HitLocation,HitNormal,End,HandPos,True));
    if (Door!=None && Door.MyTrigger!=None)
    {
        if (bChurchHubMode && (Door.Tag == 'ChurchFrontDoors' || Door.Tag == 'ChurchSideDoors'))
            return;
        // Retain stock proximity eligibility and the trigger's lock/refire rules.
        foreach PC.Pawn.TouchingActors(class'Actor',T)
            if (T==Door.MyTrigger) { Door.MyTrigger.UsedBy(PC.Pawn); DoorUseCount++; return; }
    }
    foreach PC.Pawn.TouchingActors(class'ShopVolume',S)
        if ((S.bCurrentlyOpen || (bChurchHubMode && S.Event == 'TraderChurch')) && !S.bAlwaysClosed && TraderReopenCooldown <= 0.0)
        {
            if (Trader==None)
            { Trader=Spawn(class'KFVRTraderPanel',self); if (Trader!=None && !Trader.Initialize(self)) { Trader.Destroy(); Trader=None; } }
            if (Trader!=None && Trader.OpenShop(S)) return;
        }
    PC.Use();
}
function int NormalizeYawDelta(int TargetYaw, int BaseYaw)
{
    local int D;
    D = (TargetYaw - BaseYaw) & 65535;
    if (D > 32767) D -= 65536;
    return D;
}
function rotator GetTorsoRotation()
{
    if (!bTorsoInit) return Tracking.BodyRotation;
    return TorsoRotation;
}
function rotator GetViewForwardRotation()
{
    local rotator R;
    if ((Tracking.Flags & 64) != 0)
    {
        R.Yaw = Tracking.HeadRotation.Yaw;
        R.Pitch = 0;
        R.Roll = 0;
        return R;
    }
    return GetTorsoRotation();
}
function UpdateTorsoRotation(float RealDelta)
{
    local int BodyDelta, HeadDelta, Pull, WaistDelta;
    if ((Tracking.Flags & 64) == 0)
    {
        TorsoRotation = Tracking.BodyRotation;
        TorsoRotation.Pitch = 0;
        TorsoRotation.Roll = 0;
        LastBodyYaw = Tracking.BodyRotation.Yaw;
        bTorsoInit = True;
        return;
    }
    if (!bTorsoInit)
    {
        TorsoRotation.Yaw = Tracking.HeadRotation.Yaw;
        TorsoRotation.Pitch = 0;
        TorsoRotation.Roll = 0;
        LastBodyYaw = Tracking.BodyRotation.Yaw;
        bTorsoInit = True;
        return;
    }
    // Apply thumbstick snap/smooth turn deltas immediately 1:1.
    BodyDelta = NormalizeYawDelta(Tracking.BodyRotation.Yaw, LastBodyYaw);
    LastBodyYaw = Tracking.BodyRotation.Yaw;
    TorsoRotation.Yaw = (TorsoRotation.Yaw + BodyDelta) & 65535;
    // When calibrated FBT Waist tracker is live & within human neck range (+/-125 deg of HMD),
    // drive torso/holster yaw directly from real hips so holsters follow your body naturally!
    if (bCfgFbtEnabled && (FbtActiveFlags & 1) != 0)
    {
        WaistDelta = NormalizeYawDelta(FbtWaistRot.Yaw, Tracking.HeadRotation.Yaw);
        if (Abs(WaistDelta) <= 22755)
        {
            TorsoRotation.Yaw = class'KFVRBodyIKMath'.static.LerpAngle(TorsoRotation.Yaw, FbtWaistRot.Yaw, FClamp(RealDelta * 18.0, 0.0, 1.0));
            TorsoRotation.Pitch = 0;
            TorsoRotation.Roll = 0;
            return;
        }
    }
    // Follow physical IRL roomscale head yaw with a +/-28 deg comfort deadzone
    // so glancing at a holster doesn't swing it away while body turns rotate the rig.
    HeadDelta = NormalizeYawDelta(Tracking.HeadRotation.Yaw, TorsoRotation.Yaw);
    if (Abs(HeadDelta) > 9102)
    {
        if (HeadDelta > 0) TorsoRotation.Yaw = (Tracking.HeadRotation.Yaw - 9102) & 65535;
        else TorsoRotation.Yaw = (Tracking.HeadRotation.Yaw + 9102) & 65535;
    }
    else if (Abs(HeadDelta) > 5120)
    {
        if (HeadDelta > 0) Pull = HeadDelta - 5120;
        else Pull = HeadDelta + 5120;
        TorsoRotation.Yaw = (TorsoRotation.Yaw + int(float(Pull) * FClamp(RealDelta * 8.5, 0.0, 1.0))) & 65535;
    }
    else
    {
        TorsoRotation.Yaw = (TorsoRotation.Yaw + int(float(HeadDelta) * FClamp(RealDelta * 1.2, 0.0, 1.0))) & 65535;
    }
    TorsoRotation.Pitch = 0;
    TorsoRotation.Roll = 0;
}

function bool GetRawFbtSlot(int Slot, out vector OutPos, out rotator OutRot)
{
    if (Slot < 0 || Slot > 2 || (FbtData.Flags & (1 << Slot)) == 0) return False;
    if (Slot == 0) { OutPos = FbtData.WaistPos; OutRot = FbtData.WaistRot; return True; }
    if (Slot == 1) { OutPos = FbtData.LeftFootPos; OutRot = FbtData.LeftFootRot; return True; }
    OutPos = FbtData.RightFootPos; OutRot = FbtData.RightFootRot;
    return True;
}

function bool HasAnyCalibratedFbtSlot()
{
    return (CfgFbtWaistSlot >= 0 && CfgFbtWaistSlot <= 2)
        || (CfgFbtLFootSlot >= 0 && CfgFbtLFootSlot <= 2)
        || (CfgFbtRFootSlot >= 0 && CfgFbtRFootSlot <= 2);
}

function string GetFbtStatusText()
{
    local int RawCnt, ActCnt, I;
    if (bFbtCalibrating) return "CALIBRATING (PULL TRIGGERS)";
    for (I = 0; I < 3; I++)
    {
        if ((FbtData.Flags & (1 << I)) != 0) RawCnt++;
        if ((FbtActiveFlags & (1 << I)) != 0) ActCnt++;
    }
    if (bCfgFbtEnabled && HasAnyCalibratedFbtSlot())
    {
        if (ActCnt > 0) return "ACTIVE (" $ ActCnt $ " PT) [RECAL]";
        return "CALIBRATED (WAITING) [RECAL]";
    }
    if (RawCnt > 0) return RawCnt $ " TRACKER(S) READY [CALIBRATE]";
    return "START T-POSE [NO TRACKERS]";
}

function string GetFbtModeText()
{
    if (bCfgFbtEnabled && HasAnyCalibratedFbtSlot()) return "ON (CLICK TO PAUSE)";
    if (HasAnyCalibratedFbtSlot()) return "OFF (SAVED - CLICK TO ENABLE)";
    return "OFF (UNCALIBRATED)";
}

function ToggleFbtEnabled()
{
    if (!HasAnyCalibratedFbtSlot())
    {
        ShowRigToast("FBT NOT CALIBRATED", "Run FBT CALIBRATION (T-POSE) first!", "Never auto-hijacks stray trackers", 2.6);
        return;
    }
    bCfgFbtEnabled = !bCfgFbtEnabled;
    if (!bCfgFbtEnabled)
    {
        FbtActiveFlags = 0;
        if (LocalFullBody != None) LocalFullBody.ClearLocalFbtBones();
        if (BodyReplica != None) BodyReplica.ClearLocalFbtPose();
    }
    SaveConfig();
}

function StartFbtCalibration()
{
    bFbtCalibrating = True;
    FbtCalStartTime = Level.TimeSeconds;
    FbtNextToastTime = 0.0;
    bFbtCalTrigArmed = False;
    bFbtCalCancelArmed = False; bFbtCalCancelPrev = True;
    bFbtCalClearArmed = False; bFbtCalClearPrev = True;
    if (Gun != None) { Gun.StopFire(0); Gun.StopFire(1); }
    bFiring = False; bAltFiring = False; bTriggerArmed = False;
    if (FlashlightClickSound == None)
        FlashlightClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    if (FlashlightClickSound != None && PC != None && PC.Pawn != None)
        PC.Pawn.PlaySound(FlashlightClickSound, SLOT_Interact, 0.85, , 80.0);
    PulseLeft(0.28, 22); PulseRight(0.28, 22);
    ShowRigToast("FBT T-POSE CALIBRATION", "Stand straight, look forward, pull BOTH TRIGGERS!", "Cyan orbs = valid | Red = ignored | B = Cancel | Y = Clear", 3.2);
}

function CancelFbtCalibration(optional bool bSilent)
{
    if (!bFbtCalibrating) return;
    bFbtCalibrating = False;
    bTriggerArmed = False;
    bReloadArmed = False; bReloadPrevious = True;
    if (LocalFullBody != None) LocalFullBody.HideCalibrationOrbs();
    if (!bSilent)
    {
        PulseLeft(0.18, 14); PulseRight(0.18, 14);
        ShowRigToast("FBT CALIBRATION CANCELLED", "Existing calibration unchanged", "", 2.0);
    }
}

function ClearFbtCalibration()
{
    bFbtCalibrating = False;
    bCfgFbtEnabled = False;
    CfgFbtWaistSlot = -1; CfgFbtLFootSlot = -1; CfgFbtRFootSlot = -1;
    CfgFbtWaistOff = vect(0, 0, 0);
    CfgFbtLFootZOff = 0.0; CfgFbtRFootZOff = 0.0;
    FbtActiveFlags = 0;
    bTriggerArmed = False;
    bReloadArmed = False; bReloadPrevious = True;
    if (LocalFullBody != None)
    {
        LocalFullBody.HideCalibrationOrbs();
        LocalFullBody.ClearLocalFbtBones();
    }
    if (BodyReplica != None) BodyReplica.ClearLocalFbtPose();
    SaveConfig();
    if (VRMenu != None && VRMenu.bOpen) VRMenu.Snapshot();
    PulseLeft(0.26, 20); PulseRight(0.26, 20);
    ShowRigToast("FBT CALIBRATION CLEARED", "All trackers unbound - standard IK restored", "", 2.4);
}

function bool CompleteFbtCalibration()
{
    local vector RawPos[3], TX, TY, TZ, Delta, Off;
    local rotator RawRot[3], TargetRot;
    local float Units, FloorZ;
    local int I, HeadYaw, CandMask, WSlot, LSlot, RSlot, Assigned;
    local string Summary;

    bFbtCalibrating = False;
    bTriggerArmed = False;
    if (LocalFullBody != None) LocalFullBody.HideCalibrationOrbs();
    if (!bTracking || Tracking.UnitsPerMetre < 1.0 || PC == None || PC.Pawn == None) return False;

    Units = Tracking.UnitsPerMetre;
    FloorZ = PC.Pawn.Location.Z - PC.Pawn.CollisionHeight;
    if ((Tracking.Flags & 64) != 0) HeadYaw = Tracking.HeadRotation.Yaw;
    else HeadYaw = GetTorsoRotation().Yaw;

    CandMask = 0;
    for (I = 0; I < 3; I++)
    {
        if (GetRawFbtSlot(I, RawPos[I], RawRot[I])
            && class'KFVRBodyIKMath'.static.IsFbtCalibrationCandidate(RawPos[I], Tracking.HeadPosition,
                Tracking.LeftPosition, (Tracking.Flags & 1) != 0, Tracking.RightPosition, (Tracking.Flags & 2) != 0, Units))
        {
            CandMask = CandMask | (1 << I);
        }
    }

    Assigned = class'KFVRBodyIKMath'.static.AssignFbtRoles(CandMask, RawPos[0], RawPos[1], RawPos[2],
        Tracking.HeadPosition, HeadYaw, FloorZ, Units, WSlot, LSlot, RSlot);

    if (Assigned <= 0)
    {
        PulseLeft(0.20, 18); PulseRight(0.20, 18);
        ShowRigToast("FBT: NO VALID TRACKERS", "Turn on SteamVR/SlimeVR Waist or Foot trackers", "HMD, desk & gunstock trackers are auto-ignored", 3.5);
        if (VRMenu != None && VRMenu.bOpen) VRMenu.Snapshot();
        return False;
    }

    TargetRot.Pitch = 0; TargetRot.Yaw = HeadYaw & 65535; TargetRot.Roll = 0;
    GetAxes(TargetRot, TX, TY, TZ);

    CfgFbtWaistSlot = WSlot;
    CfgFbtLFootSlot = LSlot;
    CfgFbtRFootSlot = RSlot;
    CfgFbtWaistOff = vect(0, 0, 0);
    CfgFbtLFootZOff = 0.0;
    CfgFbtRFootZOff = 0.0;

    if (WSlot >= 0)
    {
        class'KFVRBodyIKMath'.static.CaptureMountCalibration(RawRot[WSlot], TargetRot, CfgFbtWaistMX, CfgFbtWaistMY, CfgFbtWaistMZ);
        Delta = Tracking.HeadPosition - RawPos[WSlot];
        Delta.Z = 0.0;
        Off.X = FClamp((Delta dot TX) / Units, -0.20, 0.20);
        Off.Y = FClamp((Delta dot TY) / Units, -0.20, 0.20);
        Off.Z = 0.0;
        CfgFbtWaistOff = Off;
    }
    if (LSlot >= 0)
    {
        class'KFVRBodyIKMath'.static.CaptureMountCalibration(RawRot[LSlot], TargetRot, CfgFbtLFootMX, CfgFbtLFootMY, CfgFbtLFootMZ);
        CfgFbtLFootZOff = FClamp(((FloorZ + 0.08 * Units) - RawPos[LSlot].Z) / Units, -0.18, 0.18);
    }
    if (RSlot >= 0)
    {
        class'KFVRBodyIKMath'.static.CaptureMountCalibration(RawRot[RSlot], TargetRot, CfgFbtRFootMX, CfgFbtRFootMY, CfgFbtRFootMZ);
        CfgFbtRFootZOff = FClamp(((FloorZ + 0.08 * Units) - RawPos[RSlot].Z) / Units, -0.18, 0.18);
    }

    bCfgFbtEnabled = True;
    bCfgFullBodyIK = True;
    PublishLiveSettings();
    SaveConfig();

    if (WSlot >= 0) Summary = "WAIST";
    if (LSlot >= 0) { if (Summary != "") Summary = Summary $ "+"; Summary = Summary $ "L-FOOT"; }
    if (RSlot >= 0) { if (Summary != "") Summary = Summary $ "+"; Summary = Summary $ "R-FOOT"; }

    if (FlashlightClickSound == None)
        FlashlightClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    if (FlashlightClickSound != None && PC.Pawn != None)
        PC.Pawn.PlaySound(FlashlightClickSound, SLOT_Interact, 1.0, , 90.0);
    PulseLeft(0.60, 42); PulseRight(0.60, 42);
    ShowRigToast("FBT LOCKED: " $ Summary, "Hips rotate holsters | Legs + Kicks live in Solo & MP!", "Recalibrate or toggle OFF anytime in Options > Body", 3.6);
    if (VRMenu != None && VRMenu.bOpen) VRMenu.Snapshot();
    return True;
}

function UpdateFbtTracking(float RealDelta)
{
    local vector RawPos, WX, WY, WZ;
    local rotator RawRot;
    local float Units;
    local int I, CandCount, RejCount;
    local bool bBothDown, bBothUp, bCancelDown, bClearDown;

    FbtActiveFlags = 0;
    FbtCandidateMask = 0;
    if (!bTracking || Tracking.UnitsPerMetre < 1.0 || PC == None || PC.Pawn == None)
    {
        if (LocalFullBody != None) LocalFullBody.HideCalibrationOrbs();
        return;
    }
    Units = Tracking.UnitsPerMetre;

    if (bFbtCalibrating)
    {
        for (I = 0; I < 3; I++)
        {
            if (GetRawFbtSlot(I, RawPos, RawRot))
            {
                if (class'KFVRBodyIKMath'.static.IsFbtCalibrationCandidate(RawPos, Tracking.HeadPosition,
                    Tracking.LeftPosition, (Tracking.Flags & 1) != 0, Tracking.RightPosition, (Tracking.Flags & 2) != 0, Units))
                {
                    FbtCandidateMask = FbtCandidateMask | (1 << I);
                    CandCount++;
                }
                else
                {
                    RejCount++;
                }
            }
        }
        if (LocalFullBody == None) LocalFullBody = Spawn(class'KFVRLocalFullBody', self);
        if (LocalFullBody != None) LocalFullBody.UpdateCalibrationOrbs(self);

        if (Level.TimeSeconds >= FbtNextToastTime)
        {
            FbtNextToastTime = Level.TimeSeconds + 2.4;
            ShowRigToast("FBT T-POSE (" $ CandCount $ " VALID, " $ RejCount $ " IGNORED)",
                "Stand straight & pull BOTH TRIGGERS to lock!",
                "Cyan = body tracker | Red = ignored | B = Cancel | Y = Clear", 2.6);
        }

        bCancelDown = (Tracking.Flags & 32) != 0;
        bClearDown  = (Tracking.Flags & 16) != 0;
        if (!bCancelDown) bFbtCalCancelArmed = True;
        if (!bClearDown)  bFbtCalClearArmed = True;
        if (bFbtCalCancelArmed && bCancelDown && !bFbtCalCancelPrev) { CancelFbtCalibration(); return; }
        if (bFbtCalClearArmed && bClearDown && !bFbtCalClearPrev)    { ClearFbtCalibration(); return; }
        bFbtCalCancelPrev = bCancelDown;
        bFbtCalClearPrev = bClearDown;

        if ((Tracking.Flags & 3) == 3)
        {
            bBothUp   = (Tracking.LeftTrigger < 0.25 && Tracking.RightTrigger < 0.25);
            bBothDown = (Tracking.LeftTrigger > 0.75 && Tracking.RightTrigger > 0.75);
        }
        else
        {
            bBothUp   = (DominantTrigger() < 0.25);
            bBothDown = (DominantTrigger() > 0.75);
        }
        if (bBothUp) bFbtCalTrigArmed = True;
        if (bFbtCalTrigArmed && bBothDown) { CompleteFbtCalibration(); return; }
        if ((Level.TimeSeconds - FbtCalStartTime) > 45.0) { CancelFbtCalibration(); return; }
        return;
    }

    if (LocalFullBody != None) LocalFullBody.HideCalibrationOrbs();
    if (!bCfgFbtEnabled || !HasAnyCalibratedFbtSlot()) return;

    if (CfgFbtWaistSlot >= 0 && GetRawFbtSlot(CfgFbtWaistSlot, RawPos, RawRot)
        && class'KFVRBodyIKMath'.static.IsFbtTrackerSane(RawPos, Tracking.HeadPosition, Units))
    {
        FbtWaistRot = class'KFVRBodyIKMath'.static.ApplyMountCalibration(RawRot, CfgFbtWaistMX, CfgFbtWaistMY, CfgFbtWaistMZ);
        GetAxes(FbtWaistRot, WX, WY, WZ);
        FbtWaistWorld = RawPos + (WX * CfgFbtWaistOff.X + WY * CfgFbtWaistOff.Y + WZ * CfgFbtWaistOff.Z) * Units;
        FbtActiveFlags = FbtActiveFlags | 1;
    }
    if (CfgFbtLFootSlot >= 0 && GetRawFbtSlot(CfgFbtLFootSlot, RawPos, RawRot)
        && class'KFVRBodyIKMath'.static.IsFbtTrackerSane(RawPos, Tracking.HeadPosition, Units))
    {
        FbtLFootRot = class'KFVRBodyIKMath'.static.ApplyMountCalibration(RawRot, CfgFbtLFootMX, CfgFbtLFootMY, CfgFbtLFootMZ);
        FbtLFootWorld = RawPos + vect(0, 0, 1) * (CfgFbtLFootZOff * Units);
        FbtActiveFlags = FbtActiveFlags | 2;
    }
    if (CfgFbtRFootSlot >= 0 && GetRawFbtSlot(CfgFbtRFootSlot, RawPos, RawRot)
        && class'KFVRBodyIKMath'.static.IsFbtTrackerSane(RawPos, Tracking.HeadPosition, Units))
    {
        FbtRFootRot = class'KFVRBodyIKMath'.static.ApplyMountCalibration(RawRot, CfgFbtRFootMX, CfgFbtRFootMY, CfgFbtRFootMZ);
        FbtRFootWorld = RawPos + vect(0, 0, 1) * (CfgFbtRFootZOff * Units);
        FbtActiveFlags = FbtActiveFlags | 4;
    }
}
static function vector DefaultSlotOffset(int Slot)
{
    // Body-relative metres (X=forward, Y=right, Z=up from HeadPosition):
    // 0: Right hip sidearm | 1: Left hip secondary | 2: Right shoulder primary | 3: Left shoulder melee
    // 4: Upper-left chest Syringe | 5: Upper-right chest Welder | 6: Front-right vest Frag | 7: Lower-left Mag Pouch
    // 4: Upper-left collarbone Syringe (tucked back so left hand never snags it during 2H/reloads!)
    if (Slot == 7) return vect(0.16, -0.15, -0.50);
    if (Slot == 6) return vect(0.13, 0.13, -0.44);
    if (Slot == 5) return vect(0.10, 0.14, -0.36);
    if (Slot == 4) return vect(0.04, -0.17, -0.25);
    if (Slot == 3) return vect(-0.07, -0.21, -0.02);
    if (Slot == 2) return vect(-0.07, 0.21, -0.02);
    if (Slot == 1) return vect(0.03, -0.21, -0.66);
    return vect(0.03, 0.21, -0.66);
}

static function vector ClampSlotOffset(vector Off)
{
    local vector R;
    R.X = FClamp(Off.X, -0.35, 0.38);
    R.Y = FClamp(Off.Y, -0.38, 0.38);
    // Allow shoulder holsters all the way up to +20cm above eye level so over-shoulder rigs are comfortable!
    R.Z = FClamp(Off.Z, -0.88, 0.20);
    return R;
}

static function bool IsNearLeftTemple(vector HandPos, vector HeadPos, rotator HeadRot, float Units)
{
    local vector HX, HY, HZ, Temple;
    if (Units < 1.0) return False;
    GetAxes(HeadRot, HX, HY, HZ);
    // Left temple: 14 cm left of head center, 4 cm forward of ears, eye level
    Temple = HeadPos + (-HY * 0.14 + HX * 0.04 + HZ * 0.01) * Units;
    return VSize(HandPos - Temple) < 0.17 * Units;
}

static function bool IsNearVoiceCollar(vector HandPos, vector HeadPos, rotator HeadRot, float Units)
{
    local vector HX, HY, HZ, Collar;
    if (Units < 1.0) return False;
    GetAxes(HeadRot, HX, HY, HZ);
    // Front chin / collar radio mic zone: 10 cm forward, 17 cm below eyes (cleanly clear of Left Temple!)
    Collar = HeadPos + (HX * 0.10 - HZ * 0.17) * Units;
    return VSize(HandPos - Collar) < 0.17 * Units;
}

static function float VoiceRadiusUU(int RadiusM)
{
    if (RadiusM <= 0) RadiusM = 28;
    return FClamp(float(RadiusM), 10.0, 60.0) * 50.0;
}

// Pure transmit gate: VoiceMode 0=3D Proximity, 1=Global Radio, 2=Off;
// MicMode 0=Open Mic (VAD), 1=Chin PTT (Hold Grip), 2=Muted.
static function bool ComputeVoiceTransmitState(int VoiceMode, int MicMode, bool bQuickMuted, bool bPttHeld)
{
    if (VoiceMode == 2 || MicMode == 2) return False;
    if (MicMode == 1) return bPttHeld;
    return !bQuickMuted;
}

static function string VoiceModeLabel(int VoiceMode)
{
    if (VoiceMode == 1) return "GLOBAL RADIO";
    if (VoiceMode == 2) return "OFF";
    return "3D PROXIMITY";
}

static function string MicModeLabel(int MicMode, bool bQuickMuted)
{
    if (MicMode == 2) return "MUTED";
    if (MicMode == 1) return "CHIN PTT (HOLD GRIP)";
    if (bQuickMuted) return "OPEN MIC (MUTED)";
    return "OPEN MIC (VAD)";
}

function int ActiveRigProfile()
{
    if (bRigEditMode) return Clamp(RigEditProfile, 0, 1);
    if (bCfgRigDisabled) return 1;
    return 0;
}

static function vector DefaultRadialSlotOffset(int Slot)
{
    if (Slot == 6) return vect(0.14, 0.0, -0.40);
    if (Slot == 7) return vect(0.06, -0.22, -0.60);
    return DefaultSlotOffset(Slot);
}

function vector GetSlotOffsetForProfile(int Slot, int Profile)
{
    local vector Off;
    Slot = Clamp(Slot, 0, 7);
    if (Profile == 1)
    {
        if (Slot == 6)
        {
            if (bCfgCustomRadialRig && VSize(CfgRadialFragPos) > 0.05)
                return ClampSlotOffset(CfgRadialFragPos);
            return DefaultRadialSlotOffset(6);
        }
        if (Slot == 7)
        {
            if (bCfgCustomRadialRig && VSize(CfgRadialAmmoPos) > 0.05)
                return ClampSlotOffset(CfgRadialAmmoPos);
            Off = DefaultRadialSlotOffset(7);
            if (bCfgLeftHanded) Off.Y = -Off.Y;
            return Off;
        }
    }
    if (bCfgCustomHolsters && VSize(CfgSlotPos[Slot]) > 0.05)
        return ClampSlotOffset(CfgSlotPos[Slot]);
    Off = DefaultSlotOffset(Slot);
    if (bCfgLeftHanded) Off.Y = -Off.Y;
    return Off;
}

function vector GetSlotOffset(int Slot)
{
    return GetSlotOffsetForProfile(Slot, ActiveRigProfile());
}

function int EffectiveVisorSize()
{
    if (CfgVisorSize >= 1 && CfgVisorSize <= 4) return CfgVisorSize;
    if (bCfgVisorHUD) return 4;
    return 0;
}

function CycleVisorSize()
{
    local int Cur;
    Cur = EffectiveVisorSize();
    CfgVisorSize = (Cur + 1) % 5;
    bCfgVisorHUD = (CfgVisorSize > 0);
    SaveConfig();
}

static function string VisorSizeLabel(int Sz)
{
    if (Sz == 1) return "SMALLEST (35%)";
    if (Sz == 2) return "SMALL (50%)";
    if (Sz == 3) return "MEDIUM (75%)";
    if (Sz >= 4) return "LARGE (100%)";
    return "OFF";
}

// Weapon Wheel stays on the non-movement hand (Right Primary 'A' = bit 8 normally;
// Left Primary 'X' = bit 4 if sticks are swapped) so players can sprint/strafe freely!
static function int WeaponWheelButtonMask(bool bSwapSticks)
{
    if (bSwapSticks) return 4;
    return 8;
}

static function bool CanDropWeapon(KFWeapon W)
{
    if (W == None || W.bDeleteMe || !W.bCanThrow) return False;
    if (W.Class == class'Frag' || Knife(W) != None || Syringe(W) != None || Welder(W) != None)
        return False;
    return True;
}

function bool DropLastHeldWeapon()
{
    local KFWeapon Target;
    local string DroppedName;
    local int I;
    local bool bWasHolstered;
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return False;

    Target = None;
    if (!bHolstered && Gun != None && Gun.Owner == PC.Pawn && CanDropWeapon(Gun))
        Target = Gun;
    else if (LastDroppableWeapon != None && LastDroppableWeapon.Owner == PC.Pawn && CanDropWeapon(LastDroppableWeapon))
        Target = LastDroppableWeapon;
    else
    {
        for (I = 0; I < InventoryCount; I++)
        {
            if (InventoryWeapons[I] != None && InventoryWeapons[I].Owner == PC.Pawn && CanDropWeapon(InventoryWeapons[I]))
            {
                Target = InventoryWeapons[I];
                break;
            }
        }
    }
    if (Target == None)
    {
        ShowRigToast("DROP WEAPON", "NO DROPPABLE WEAPON", "Starter 9mm, Knife, Syringe, Welder & Frags cannot be dropped", 1.8);
        return False;
    }

    DroppedName = Target.ItemName;
    bWasHolstered = bHolstered;
    if (ManualReload != None && ManualReload.Gun == Target) ManualReload.StoreForSwitch();
    if (ChamberReload != None && ChamberReload.Gun == Target) { ChamberReload.ClearPose(); ChamberReload.Destroy(); ChamberReload = None; }
    if (UniversalReload != None && UniversalReload.Gun == Target) { UniversalReload.ClearPose(); UniversalReload.Destroy(); UniversalReload = None; }
    if (KFVRTrackedDualies(Target) != None) KFVRTrackedDualies(Target).StoreForSwitch();
    if (GenericDual != None && GenericDual.Gun == Target) GenericDual.HideVisual();
    if (DualMelee != None)
    {
        if (DualMelee.HasBoughtSecondCopyOf(Target.Class))
        {
            if (KFHumanPawn(PC.Pawn) != None)
                KFHumanPawn(PC.Pawn).CurrentWeight = FMax(0.0, KFHumanPawn(PC.Pawn).CurrentWeight - DualMelee.BoughtSecondWeight);
            DualMelee.ClearBoughtSecondCopy();
        }
        DualMelee.ResetAll();
    }
    Target.StopFire(0); Target.StopFire(1);
    ResetSupport();
    bFiring = False; bAltFiring = False; bTriggerArmed = False;

    if (PC.Pawn.Weapon != Target)
    {
        PC.Pawn.PendingWeapon = Target;
        PC.Pawn.ChangedWeapon();
    }
    if (PC.Pawn.Weapon == Target)
    {
        PC.ThrowWeapon();
    }
    else
    {
        Target.DropFrom(PC.Pawn.Location + vector(GetViewForwardRotation()) * 36.0 + vect(0, 0, 12.0));
    }
    if (LastDroppableWeapon == Target) LastDroppableWeapon = None;
    PruneInventory();
    if (bWasHolstered && Gun != None) bHolstered = True;
    ShowRigToast("DROPPED WEAPON", Caps(DroppedName), "Weight freed - weapon dropped in front of you", 1.8);
    if (bCfgLeftHanded) PulseLeft(0.32, 22);
    else PulseRight(0.32, 22);
    return True;
}

// Loud, crisp, non-overriding reload foley playback across ALL reload systems
// (eliminates 44-UU waist-to-ear attenuation so every mag click, rack & shell insert pops!).
function PlayReloadAudio(Sound S, optional float BaseVol)
{
    local float Gain;
    if (S == None || PC == None || PC.Pawn == None) return;
    if (BaseVol <= 0.0) BaseVol = 0.85;
    Gain = FClamp(BaseVol * 3.10, 2.40, 4.00);
    PC.Pawn.PlaySound(S, SLOT_None, Gain, True, 600.0);
}

function SetRigSlotOpacity(int NewPct)
{
    CfgRigSlotOpacity = Clamp(NewPct, 0, 100);
    SaveConfig();
}

function bool IsFavoriteWeaponKey(string Key)
{
    local int I;
    if (Key == "") return False;
    for (I = 0; I < 24; I++)
        if (CfgFavWeapons[I] ~= Key) return True;
    return False;
}

function bool ToggleFavoriteWeaponKey(string Key)
{
    local int I, EmptyIdx;
    if (Key == "") return False;
    EmptyIdx = -1;
    for (I = 0; I < 24; I++)
    {
        if (CfgFavWeapons[I] ~= Key)
        {
            CfgFavWeapons[I] = "";
            SaveConfig();
            return False;
        }
        if (EmptyIdx < 0 && CfgFavWeapons[I] == "") EmptyIdx = I;
    }
    if (EmptyIdx >= 0)
    {
        CfgFavWeapons[EmptyIdx] = Key;
        SaveConfig();
        return True;
    }
    return False;
}

function SetSlotOffset(int Slot, vector BodyOffsetM, optional bool bDeferSave)
{
    local int I, Prof;
    Slot = Clamp(Slot, 0, 7);
    Prof = ActiveRigProfile();
    if (Prof == 1)
    {
        if (!bCfgCustomRadialRig)
        {
            CfgRadialFragPos = GetSlotOffsetForProfile(6, 1);
            CfgRadialAmmoPos = GetSlotOffsetForProfile(7, 1);
            bCfgCustomRadialRig = True;
        }
        if (Slot == 6) CfgRadialFragPos = ClampSlotOffset(BodyOffsetM);
        else if (Slot == 7) CfgRadialAmmoPos = ClampSlotOffset(BodyOffsetM);
        if (bDeferSave) bHolsterConfigDirty = True;
        else { bHolsterConfigDirty = False; SaveConfig(); }
        return;
    }
    if (!bCfgCustomHolsters)
    {
        for (I = 0; I < 8; I++)
            CfgSlotPos[I] = GetSlotOffsetForProfile(I, 0);
        bCfgCustomHolsters = True;
    }
    CfgSlotPos[Slot] = ClampSlotOffset(BodyOffsetM);
    if (bDeferSave) bHolsterConfigDirty = True;
    else { bHolsterConfigDirty = False; SaveConfig(); }
}

static function float DefaultSlotRadius(int Slot)
{
    if (Slot == 2 || Slot == 3) return 0.27;
    if (Slot == 4) return 0.115; // Deliberate collarbone reach — prevents accidental grabs while aiming/2-handing!
    if (Slot == 6) return 0.17;
    if (Slot == 5) return 0.18;
    return 0.22;
}

static function float ClampSlotRadius(float RadiusM)
{
    return FClamp(RadiusM, 0.10, 0.45);
}

static function string SlotDisplayName(int Slot)
{
    if (Slot == 0) return "R HIP";
    if (Slot == 1) return "L HIP";
    if (Slot == 2) return "BACK PRIMARY";
    if (Slot == 3) return "BACK MELEE";
    if (Slot == 4) return "CHEST SYRINGE";
    if (Slot == 5) return "CHEST WELDER";
    if (Slot == 6) return "CHEST FRAG";
    if (Slot == 7) return "AMMO POUCH";
    return "SLOT";
}

function float GetSlotRadiusForProfile(int Slot, int Profile)
{
    Slot = Clamp(Slot, 0, 7);
    if (Profile == 1)
    {
        if (Slot == 6 && CfgRadialFragRadius >= 0.05) return ClampSlotRadius(CfgRadialFragRadius);
        if (Slot == 7 && CfgRadialAmmoRadius >= 0.05) return ClampSlotRadius(CfgRadialAmmoRadius);
        return DefaultSlotRadius(Slot);
    }
    if (CfgSlotRadius[Slot] >= 0.05)
        return ClampSlotRadius(CfgSlotRadius[Slot]);
    return DefaultSlotRadius(Slot);
}

function float GetSlotRadius(int Slot)
{
    return GetSlotRadiusForProfile(Slot, ActiveRigProfile());
}

function SetSlotRadius(int Slot, float RadiusM, optional bool bDeferSave)
{
    local int Prof;
    Slot = Clamp(Slot, 0, 7);
    Prof = ActiveRigProfile();
    if (Prof == 1)
    {
        if (Slot == 6) CfgRadialFragRadius = ClampSlotRadius(RadiusM);
        else if (Slot == 7) CfgRadialAmmoRadius = ClampSlotRadius(RadiusM);
        if (bDeferSave) bHolsterConfigDirty = True;
        else { bHolsterConfigDirty = False; SaveConfig(); }
        return;
    }
    CfgSlotRadius[Slot] = ClampSlotRadius(RadiusM);
    if (bDeferSave) bHolsterConfigDirty = True;
    else { bHolsterConfigDirty = False; SaveConfig(); }
}

function FlushHolsterConfig()
{
    if (bHolsterConfigDirty)
    {
        bHolsterConfigDirty = False;
        SaveConfig();
    }
}

function ResetHolsterPositions(optional bool bOnlyActiveProfile)
{
    local int I, Prof;
    Prof = ActiveRigProfile();
    if (!bOnlyActiveProfile || Prof == 0)
    {
        bCfgCustomHolsters = False;
        for (I = 0; I < 8; I++)
        {
            CfgSlotPos[I] = vect(0, 0, 0);
            CfgSlotRadius[I] = 0.0;
        }
    }
    if (!bOnlyActiveProfile || Prof == 1)
    {
        bCfgCustomRadialRig = False;
        CfgRadialFragPos = vect(0, 0, 0);
        CfgRadialAmmoPos = vect(0, 0, 0);
        CfgRadialFragRadius = 0.0;
        CfgRadialAmmoRadius = 0.0;
    }
    bHolsterConfigDirty = False;
    SaveConfig();
}

function SwapRigEditProfile()
{
    FlushHolsterConfig();
    if (!bRigEditMode && bChurchHubMode)
    {
        bCfgRigDisabled = !bCfgRigDisabled;
        if (bCfgRigDisabled) RigEditProfile = 1;
        else RigEditProfile = 0;
        PublishLiveSettings();
        SaveConfig();
    }
    else
    {
        if (RigEditProfile == 0) RigEditProfile = 1;
        else RigEditProfile = 0;
    }
    if (HolsterProps != None) HolsterProps.ResetEditorSelection();
    if (FlashlightClickSound == None)
        FlashlightClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    if (FlashlightClickSound != None && PC != None && PC.Pawn != None)
        PC.Pawn.PlaySound(FlashlightClickSound, SLOT_Interact, 0.85, , 80.0);
    PulseLeft(0.24, 18); PulseRight(0.24, 18);
    if (RigEditProfile == 1)
        ShowRigToast("PROFILE: RADIAL (WHEEL-ONLY)", "Editing Frag + Ammo Pouch placement", "Saved separately from Full Rig!", 2.8);
    else
        ShowRigToast("PROFILE: FULL RIG (8 SLOTS)", "Editing all 8 weapon + Frag + Pouch holsters", "Saved separately from Radial mode!", 2.8);
}

function EnsureHintTooltip()
{
    if (HintTooltip == None && !bHintTooltipFailed)
    {
        HintTooltip = Spawn(class'KFVRHintTooltip', self);
        if (HintTooltip == None) bHintTooltipFailed = True;
        else if (!HintTooltip.Initialize(self)) { HintTooltip.Destroy(); HintTooltip = None; bHintTooltipFailed = True; }
    }
}

function ShowRigToast(string InTitle, string InLine1, optional string InLine2, optional float Duration)
{
    EnsureHintTooltip();
    if (HintTooltip != None)
        HintTooltip.ShowToast(InTitle, InLine1, InLine2, Duration);
}

function ShowWeaponFireModeToast(string ModeText, optional float Duration)
{
    EnsureHintTooltip();
    if (HintTooltip != None)
        HintTooltip.ShowWeaponFireMode(ModeText, Duration);
}

function ToggleRigEditMode()
{
    local bool bReopenMenu;
    bRigEditMode = !bRigEditMode;
    if (bRigEditMode)
    {
        if (bCfgRigDisabled) RigEditProfile = 1;
        else RigEditProfile = 0;
        bWasHolsteredBeforeRigEdit = bHolstered;
        bHolstered = True;
        ResetSupport();
        if (OffhandTools != None) OffhandTools.ResetTool();
        if (Gun != None) { Gun.StopFire(0); Gun.StopFire(1); }
        bFiring = False; bAltFiring = False; bTriggerArmed = False;
        bReloadArmed = False; bReloadPrevious = True;
        bUseArmed = False; bUsePrevious = True;
    }
    else
    {
        FlushHolsterConfig();
        bHolstered = bWasHolsteredBeforeRigEdit;
        if (HolsterProps != None) HolsterProps.HideMannequin();
        bReopenMenu = bReturnToMenuAfterRigEdit;
        bReturnToMenuAfterRigEdit = False;
    }
    PublishLiveSettings();
    if (FlashlightClickSound == None)
        FlashlightClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    if (FlashlightClickSound != None && PC != None && PC.Pawn != None)
        PC.Pawn.PlaySound(FlashlightClickSound, SLOT_Interact, 0.8, , 80.0);
    PulseLeft(0.24, 18); PulseRight(0.24, 18);
    if (bReopenMenu && (VRMenu == None || !VRMenu.bOpen))
        ToggleVRMenu();
}

function vector DockPosition(int Slot)
{
    local vector X, Y, Z, Off;
    GetAxes(GetTorsoRotation(), X, Y, Z);
    Off = GetSlotOffset(Slot);
    return Tracking.HeadPosition + (X * Off.X + Y * Off.Y + Z * Off.Z) * Tracking.UnitsPerMetre;
}

// Convert a world-space point into torso-local metres (X=forward, Y=right, Z=up from HeadPos).
static function vector WorldToTorsoLocalM(vector WorldPos, vector HeadPos, rotator TorsoRot, float Units)
{
    local vector X, Y, Z, D, OutV;
    if (Units < 1.0) return vect(0, 0, 0);
    GetAxes(TorsoRot, X, Y, Z);
    D = (WorldPos - HeadPos) / Units;
    OutV.X = D dot X;
    OutV.Y = D dot Y;
    OutV.Z = D dot Z;
    return OutV;
}

// Generous over-shoulder / behind-back bounding box (torso-local metres from HeadPos).
// Eliminates finicky back grabs even when reaching high over either shoulder, deep behind
// the back, or while looking sideways.
static function bool IsInBackHolsterBox(vector LocalM)
{
    return LocalM.X <= 0.08 && LocalM.X >= -0.68
        && Abs(LocalM.Y) <= 0.62
        && LocalM.Z >= -0.62 && LocalM.Z <= 0.45;
}

// Full body rig bounding-box backup (torso-local metres from HeadPos).
// Uses a tighter forward plane when already holding a weapon so close-quarters aiming never
// triggers an accidental swap, while empty hands get generous chest/hip coverage.
static function bool IsInRigBoundingBox(vector LocalM, bool bEmptyHanded)
{
    local float MaxFwd;
    if (bEmptyHanded) MaxFwd = 0.30;
    else MaxFwd = 0.22;
    return LocalM.X >= -0.68 && LocalM.X <= MaxFwd
        && Abs(LocalM.Y) <= 0.56
        && LocalM.Z >= -0.98 && LocalM.Z <= 0.45;
}

// Shared two-stage holster grab selector (used by Grip draw AND KFVRHolsterProps hover haptics):
//   Stage 1: Exact configured slot grab sphere (preserves custom 3D Rig Editor positions/radii).
//   Stage 2 (Backup):
//     - Inside over-shoulder / behind-back box -> grabs closest holstered back weapon (Slot 2/3),
//       falling back to closest holstered weapon/equipment if back slots are empty.
//     - Inside full body rig bounding box -> grabs closest holstered weapon/equipment.
function int FindBestHolsterGrabIndex(vector HandPos)
{
    local int I, Slot, BestIdx;
    local float Units, D, BestD, SlotRad;
    local vector LocalM;
    local KFWeapon W;
    local bool bInBackBox, bInBodyBox;

    if (!bTracking || Tracking.UnitsPerMetre < 1.0) return -1;
    Units = Tracking.UnitsPerMetre;

    // Stage 1: Exact configured slot spheres
    BestIdx = -1;
    BestD = 0.55 * Units;
    for (I = 0; I < InventoryCount; I++)
    {
        W = InventoryWeapons[I];
        if ((I == ActiveIndex && !bHolstered) || W == None || InventoryVisualFailed[I] != 0) continue;
        if (OffhandTools != None && OffhandTools.IsHoldingWeapon(W)) continue;
        if (W.Class == class'Frag' && W.AmmoAmount(0) <= 0) continue;
        Slot = Clamp(InventorySlots[I], 0, 7);
        SlotRad = GetSlotRadius(Slot) * Units;
        D = VSize(HandPos - DockPosition(Slot));
        if (D < SlotRad && D < BestD)
        {
            BestD = D;
            BestIdx = I;
        }
    }
    if (BestIdx >= 0) return BestIdx;

    // Stage 2: Bounding-box closest-weapon backup
    LocalM = WorldToTorsoLocalM(HandPos, Tracking.HeadPosition, GetTorsoRotation(), Units);
    bInBackBox = IsInBackHolsterBox(LocalM);
    bInBodyBox = IsInRigBoundingBox(LocalM, bHolstered);
    if (!bInBackBox && !bInBodyBox) return -1;

    // Stage 2A: Behind-back / over-shoulder zone prioritizes back weapons (Slot 2 primary, Slot 3 melee)
    if (bInBackBox)
    {
        BestIdx = -1;
        BestD = 0.90 * Units;
        for (I = 0; I < InventoryCount; I++)
        {
            W = InventoryWeapons[I];
            if ((I == ActiveIndex && !bHolstered) || W == None || InventoryVisualFailed[I] != 0) continue;
            if (OffhandTools != None && OffhandTools.IsHoldingWeapon(W)) continue;
            Slot = Clamp(InventorySlots[I], 0, 7);
            if (Slot != 2 && Slot != 3) continue;
            D = VSize(HandPos - DockPosition(Slot));
            if (D < BestD)
            {
                BestD = D;
                BestIdx = I;
            }
        }
        if (BestIdx >= 0) return BestIdx;
    }

    // Stage 2B: General body rig bounding box -> closest holstered weapon/equipment
    BestIdx = -1;
    BestD = 0.62 * Units;
    for (I = 0; I < InventoryCount; I++)
    {
        W = InventoryWeapons[I];
        if ((I == ActiveIndex && !bHolstered) || W == None || InventoryVisualFailed[I] != 0) continue;
        if (OffhandTools != None && OffhandTools.IsHoldingWeapon(W)) continue;
        if (W.Class == class'Frag' && W.AmmoAmount(0) <= 0) continue;
        Slot = Clamp(InventorySlots[I], 0, 7);
        D = VSize(HandPos - DockPosition(Slot));
        if (D < BestD)
        {
            BestD = D;
            BestIdx = I;
        }
    }
    return BestIdx;
}

// Matching stow-zone check on Grip release: exact configured slot sphere OR generous
// over-shoulder / behind-back bounding box for Slot 2/3 back weapons.
function bool IsInHolsterStowZone(vector HandPos, int Slot)
{
    local float Units;
    local vector LocalM;
    if (!bTracking || Tracking.UnitsPerMetre < 1.0) return False;
    Units = Tracking.UnitsPerMetre;
    Slot = Clamp(Slot, 0, 7);
    if (VSize(HandPos - DockPosition(Slot)) < GetSlotRadius(Slot) * Units)
        return True;
    if (Slot == 2 || Slot == 3)
    {
        LocalM = WorldToTorsoLocalM(HandPos, Tracking.HeadPosition, GetTorsoRotation(), Units);
        if (IsInBackHolsterBox(LocalM))
            return True;
    }
    return False;
}
function SelectInventoryWeapon(int Index)
{
    local KFWeapon Previous;
    if (Index<0 || Index>=InventoryCount || InventoryVisualFailed[Index]!=0 || InventoryWeapons[Index]==None || PC.Pawn==None || InventoryWeapons[Index].Owner!=PC.Pawn) return;
    Previous=Gun;
    if (GrenadeControl!=None) GrenadeControl.ResetInput();
    if (KFVRTrackedSyringe(Previous)!=None) KFVRTrackedSyringe(Previous).ResetInput();
    if (KFVRTrackedWelder(Previous)!=None) KFVRTrackedWelder(Previous).ResetInput();
    if (KFVRTrackedDualies(Previous)!=None) KFVRTrackedDualies(Previous).StoreForSwitch();
    if (GenericDual!=None) GenericDual.HideVisual();
    if (DualMelee!=None) DualMelee.ResetAll();
    if (Visual!=None) Visual.ClearGenericMagReloadAnim();
    GenericReloadGun=None; bHoldingGenericMag=False;
    if (KFVRTrackedKnife(Previous)!=None) KFVRTrackedKnife(Previous).ResetMotion();
    if (ManualReload!=None && Previous==ManualReload.Gun) ManualReload.StoreForSwitch();
    if (ChamberReload!=None) { ChamberReload.ClearPose(); ChamberReload.Destroy(); ChamberReload=None; }
    if (UniversalReload!=None) { UniversalReload.ClearPose(); UniversalReload.Destroy(); UniversalReload=None; }
    if (LAW(Previous)!=None) Previous.bAimingRifle=False;
    if (Previous!=None)
    {
        Previous.ClientStopFire(0); Previous.ClientStopFire(1);
        if (Level.NetMode == NM_Client && BodyReplica != None)
        {
            BodyReplica.ServerVRStopFire(Previous, 0);
            BodyReplica.ServerVRStopFire(Previous, 1);
        }
        if (Previous!=InventoryWeapons[Index]) { Previous.SetTimer(0.0,False); Previous.ClientState=WS_Hidden; }
    }
    bFiring=False; bAltFiring=False; bTriggerArmed=False; bAltTriggerArmed=False;
    bStockSyrPrevContact=False; bStockSyrTrigArmed=False; bStockWeldFiring=False;
    Recoil=0.0; ResetSupport();
    RecoilPitchDeg=0.0; RecoilKickM=0.0; RecoilYawDeg=0.0; LastAmmoGun=None;
    Gun=InventoryWeapons[Index]; ActiveIndex=Index; Visual=InventoryVisuals[Index]; ManualReload=InventoryManuals[Index];
    SanitizeWeaponAudio(Gun);
    PC.Pawn.PendingWeapon=Gun; PC.Pawn.ChangedWeapon();
    Gun.SetTimer(0.0,False); Gun.ClientState=WS_ReadyToFire;
    if (Level.NetMode == NM_Client && BodyReplica != None)
        BodyReplica.ServerVRSelectWeapon(Gun);
    bHolstered=False; SwitchCount++; DrawCount++; PulseRight(0.25,18);
}
// Preload hidden owned models/calibration before the first tracking packet, and immediately
// destroy orphaned visuals for weapons sold/dropped so Hub testing never leaks 32-bit VA!
function EnsureInventoryVisuals()
{
    local int I;
    PruneInventory();
    for (I=0;I<InventoryCount;I++)
    {
        if (InventoryWeapons[I]==None || InventoryWeapons[I].Owner!=PC.Pawn) continue;
        if (InventoryVisuals[I]==None && InventoryVisualFailed[I]==0)
        {
            InventoryVisuals[I]=Spawn(class'KFVRWeaponVisual',self);
            if (InventoryVisuals[I]!=None && !InventoryVisuals[I].Initialize(InventoryWeapons[I]))
            { InventoryVisuals[I].Destroy(); InventoryVisuals[I]=None; InventoryVisualFailed[I]=1; }
        }
    }
}

// Release all heavy VR visuals, Trader showcase props, dropped magazines, and menu galleries
// right before ClientTravel/ServerTravel so LoadMap starts with maximum free 32-bit virtual memory!
function PrepareForLevelTravel()
{
    local int I;
    local KFVRDroppedMag Mag;
    ReleaseInput();
    if (Trader != None)
    {
        Trader.CloseShop();
        Trader.ReleasePreviewResources();
    }
    if (VRMenu != None)
    {
        VRMenu.CloseMenu();
        VRMenu.ReleaseGalleryThumbnails();
    }
    foreach DynamicActors(class'KFVRDroppedMag', Mag)
        if (!Mag.bDeleteMe) Mag.Destroy();
    if (ChamberReload != None) { ChamberReload.ClearPose(); ChamberReload.Destroy(); ChamberReload = None; }
    if (UniversalReload != None) { UniversalReload.ClearPose(); UniversalReload.Destroy(); UniversalReload = None; }
    if (DualMelee != None) { DualMelee.ResetAll(); DualMelee.Destroy(); DualMelee = None; }
    if (ScopeLens != None) { ScopeLens.UnbindCurrent(); }
    for (I = 0; I < InventoryCount; I++)
    {
        if (InventoryVisuals[I] != None) { InventoryVisuals[I].Destroy(); InventoryVisuals[I] = None; }
        if (InventoryManuals[I] != None) { InventoryManuals[I].Destroy(); InventoryManuals[I] = None; }
        InventoryWeapons[I] = None;
        InventoryVisualFailed[I] = 0;
    }
    InventoryCount = 0;
    Gun = None; Visual = None; ManualReload = None; LastAmmoGun = None;
    if (PC != None)
        PC.ConsoleCommand("OBJ GARBAGE");
}

function byte DetectMatchEndState()
{
    local KFGameReplicationInfo KFGRI;
    if (bChurchHubMode || bSandboxMode || PC == None) return 0;
    if (BodyReplica != None && BodyReplica.NetMatchEndType != 0)
        return BodyReplica.NetMatchEndType;
    KFGRI = KFGameReplicationInfo(Level.GRI);
    if (KFGRI != None && KFGRI.EndGameType != 0)
    {
        if (KFGRI.EndGameType == 2) return 2;
        return 1;
    }
    if ((Level.Game != None && Level.Game.bGameEnded) || PC.IsInState('GameEnded'))
        return 1;
    return 0;
}
function UpdateInventoryVisuals()
{
    local int I;
    for (I=0;I<InventoryCount;I++)
    {
        if (InventoryVisuals[I]==None) continue;
        if (InventoryWeapons[I]==None || InventoryWeapons[I].Owner!=PC.Pawn || I!=ActiveIndex || bHolstered)
        {
            // KFVRHolsterProps renders clean scaled 3D pickup models on body holster docks;
            // keep non-active / holstered first-person visuals hidden so they never double-overlap.
            InventoryVisuals[I].bHidden=True;
            if (InventoryVisuals[I].MagazineGrip!=None) InventoryVisuals[I].MagazineGrip.bHidden=True;
            if (InventoryVisuals[I].VirtualActionProp!=None) InventoryVisuals[I].VirtualActionProp.bHidden=True;
        }
    }
    Visual=InventoryVisuals[ActiveIndex];
}
// Keep reflected rig telemetry stable while ownership transitions are testable.
function PublishSupport()
{
    if (SupportGrip==None) return;
    bSupportHeld=SupportGrip.bHeld; bSupportArmed=SupportGrip.bArmed; bSupportPrevious=SupportGrip.bPrevious;
    SupportGrabs=SupportGrip.Grabs; SupportReleases=SupportGrip.Releases; SupportFrames=SupportGrip.Frames;
}
static function bool UsesDiscreteMagwellAndHandguard(KFWeapon W)
{
    if (W == None) return False;
    return (W.IsA('M4AssaultRifle') && !W.IsA('M4203AssaultRifle'))
        || W.IsA('MKb42AssaultRifle');
}
static function bool ShouldUseFixedHandguardHold(KFWeapon W, float AlongM)
{
    if (!UsesDiscreteMagwellAndHandguard(W)) return False;
    if (W.IsA('MKb42AssaultRifle')) return AlongM >= 0.240;
    return AlongM >= 0.225;
}
static function float FixedHandguardAlongM(KFWeapon W)
{
    if (W != None && W.IsA('MKb42AssaultRifle')) return 0.324;
    return 0.304;
}
function ResetSupport()
{
    if (SupportGrip!=None) SupportGrip.Reset();
    bSupportHeld=False; bSupportArmed=False; bSupportPrevious=False; bUseGrabbedSupport=False; bFixedHandguardHold=False; GrabbedBarrelSlideM=0.0;
    PublishSupport();
}
function rotator SupportedRotation()
{
    local bool Down,ValidSupport,Reserved,WithinReach,NearSupport,bPumpGun;
    local vector Hands,LocalSupport,BoreDir;
    local float Units,AlongM,PerpM,MaxBarrelM,ClampedX;
    local rotator Result;
    local int PreviousGrabs;
    Result=DominantHandRotation();
    Units=Tracking.UnitsPerMetre;
    bPumpGun = (Gun != None && (class'KFVRChamberReload'.static.IsPumpAction(Gun)
        || class'KFVRUniversalReload'.static.IsPumpActionMagWeapon(Gun)));
    if (bPumpGun && bSupportHeld)
        Down = (OffhandGrip() > 0.14);
    else
        Down = (OffhandGrip() > 0.70) || ((bSupportHeld || bPistolSupportHeld) && OffhandGrip() > 0.28);
    ValidSupport=(class'KFVRWeaponProfile'.static.SupportsOffhand(Gun) || (Visual!=None && Visual.bGenericOffhandSupport)) && !bHolstered && (Tracking.Flags & 3)==3;
    if (ManualReload!=None) Reserved=ManualReload.ReservesOffhand();
    if (ChamberReload!=None && ChamberReload.Gun==Gun && ChamberReload.ReservesOffhand()) Reserved=True;
    if (UniversalReload!=None && UniversalReload.Gun==Gun && UniversalReload.ReservesOffhand()) Reserved=True;
    if (bHoldingGenericMag) Reserved=True;
    if (OffhandTools!=None && OffhandTools.ReservesOffhand()) Reserved=True;
    if (bRigEditMode || bTempleHover || bVoicePttNearChin || bVoicePttTransmitting) Reserved=True;
    if (SupportGrip==None) SupportGrip=new class'KFVRSupportGripState';
    if (ValidSupport && !Reserved)
    {
        LocalSupport=Visual.SupportLocal-Visual.PalmLocal;
        SupportPosition=DominantHandPosition()+((LocalSupport*(Units/Visual.ModelUnitsPerMetre))>>Result);
        Hands=OffhandPosition()-DominantHandPosition();
        BoreDir=vector(Result);
        AlongM=(Hands dot BoreDir)/Units;
        PerpM=VSize(Hands-BoreDir*(Hands dot BoreDir))/Units;
        // On pump-action shotguns, use an aggressive forend grab zone & ultra-sticky retention so
        // fast / violent back-and-forth pumping NEVER disengages or pulls the hand off the pump!
        if (bPumpGun)
        {
            NearSupport = (VSize(OffhandPosition()-SupportPosition) < 0.145 * Units)
                || (AlongM >= 0.12 && AlongM <= 0.56 && PerpM <= 0.130);
            if (bSupportHeld)
                WithinReach = (VSize(Hands) >= 0.015 * Units && VSize(Hands) <= 1.15 * Units);
            else
                WithinReach = (VSize(Hands) >= 0.06 * Units && VSize(Hands) <= 0.92 * Units);
        }
        else
        {
            NearSupport=(VSize(OffhandPosition()-SupportPosition)<0.105*Units)
                || (AlongM>=0.18 && AlongM<=0.52 && PerpM<=0.085);
            if (bSupportHeld)
                WithinReach=(VSize(Hands)>=0.08*Units && VSize(Hands)<=0.92*Units);
            else
                WithinReach=(VSize(Hands)>=0.10*Units && VSize(Hands)<=0.85*Units);
        }
    }
    PreviousGrabs=SupportGrip.Grabs;
    SupportGrip.Update(ValidSupport,Reserved,Down,NearSupport,WithinReach);
    PublishSupport();
    if (!bSupportHeld) { bUseGrabbedSupport=False; bFixedHandguardHold=False; GrabbedBarrelSlideM=0.0; }
    if (SupportGrabs!=PreviousGrabs)
    {
        PulseLeft(0.2,15);
        if (UsesDiscreteMagwellAndHandguard(Gun))
        {
            // M4 / Camo M4 and MKb42 have exactly TWO clean 2H grip points:
            //   1) Magwell (AlongM < threshold) -> Tripwire's sculpted magwell grip (LeftGrasp=Visual)
            //   2) ONE SINGLE FIXED ribbed handguard grip point (AlongM >= threshold) -> zero sliding!
            // (M4203 keeps its authored M203 launcher grip via the normal path.)
            if (ShouldUseFixedHandguardHold(Gun, AlongM))
            {
                ClampedX = FixedHandguardAlongM(Gun);
                GrabbedSupportLocal = LocalSupport;
                GrabbedSupportLocal.X = ClampedX * Visual.ModelUnitsPerMetre;
                GrabbedSupportLocal.Y = Visual.TipLocal.Y - Visual.PalmLocal.Y;
                if (Gun.IsA('MKb42AssaultRifle'))
                    GrabbedSupportLocal.Z = (Visual.TipLocal.Z - Visual.PalmLocal.Z) - 0.046 * Visual.ModelUnitsPerMetre;
                else
                    GrabbedSupportLocal.Z = (Visual.TipLocal.Z - Visual.PalmLocal.Z) - 0.022 * Visual.ModelUnitsPerMetre;
                GrabbedBarrelSlideM = (GrabbedSupportLocal.X - LocalSupport.X) / FMax(1.0, Visual.ModelUnitsPerMetre);
                bUseGrabbedSupport = True;
                bFixedHandguardHold = True;
            }
            else
            {
                bUseGrabbedSupport = False;
                bFixedHandguardHold = False;
                GrabbedBarrelSlideM = 0.0;
            }
        }
        else if (VSize(OffhandPosition()-SupportPosition)<0.12*Units)
        {
            bUseGrabbedSupport=False;
            bFixedHandguardHold=False;
            GrabbedBarrelSlideM=0.0;
        }
        else
        {
            // Project barrel/handguard grabs cleanly onto the rifle's forward centerline
            // so gripping the barrel/forend snaps the hand directly onto the gun (never floating!).
            MaxBarrelM=FMax(0.26,(VSize(Visual.TipLocal-Visual.PalmLocal)/FMax(1.0,Visual.ModelUnitsPerMetre))-0.08);
            ClampedX=FClamp(AlongM,0.16,MaxBarrelM);
            GrabbedSupportLocal=LocalSupport;
            GrabbedSupportLocal.X=ClampedX*Visual.ModelUnitsPerMetre;
            GrabbedBarrelSlideM=(GrabbedSupportLocal.X-LocalSupport.X)/FMax(1.0,Visual.ModelUnitsPerMetre);
            bUseGrabbedSupport=(Abs(GrabbedBarrelSlideM)>0.015);
            bFixedHandguardHold=False;
        }
    }
    if (bSupportHeld)
    {
        bPistolSupportHeld=False;
        if (bUseGrabbedSupport) LocalSupport=GrabbedSupportLocal;
        Result=class'KFVRPoseMath'.static.AlignSupport(Result,LocalSupport,Hands);
        SupportDirectionDot=Normal(LocalSupport>>Result) dot Normal(Hands);
    }
    else if (IsOneHandPistol(Gun) && !bHolstered && !Reserved && (Tracking.Flags & 3)==3 && Down
        && VSize(OffhandPosition()-DominantHandPosition())<(0.20 + float(bPistolSupportHeld)*0.06)*Tracking.UnitsPerMetre)
    {
        // Native VR two-handed pistol grip: cups offhand around pistol handle,
        // damps micro-jitter with snappy response, and cuts recoil kick by 60%.
        if (!bPistolSupportHeld)
        {
            bPistolSupportHeld=True;
            SmoothedPistolAim=Result;
            PulseLeft(0.22,16); PulseRight(0.14,12);
        }
        else
        {
            SmoothedPistolAim=class'KFVRBodyIKMath'.static.LerpRotator(SmoothedPistolAim,Result,0.62);
            Result=SmoothedPistolAim;
        }
    }
    else bPistolSupportHeld=False;
    return Result;
}
function bool Active()
{
    return bTracking && PC!=None && PC.Pawn!=None && PC.Pawn.Health>0
        && PC.Pawn.Weapon==Gun && Level.TimeSeconds-LastInputTime<=0.1;
}
function bool IsModalMenuOpen()
{
    return !bChurchHubMode && VRMenu != None && VRMenu.bOpen;
}
function bool IsUiPointerBlockingFire()
{
    return bFbtCalibrating
        || (StatusDisplay != None && StatusDisplay.bLaserHoverPad)
        || (WeaponWheel != None && WeaponWheel.bOpen)
        || (bChurchHubMode && VRMenu != None && VRMenu.bOpen && VRMenu.bLaserHoverBoard)
        || (HolsterProps != None && HolsterProps.IsHubRigEditorBlockingFire());
}
function bool WantsFire()
{
    return Active() && DominantTracked() && bTriggerArmed && !bHolstered && !IsUiPointerBlockingFire() && DominantTrigger()>0.75;
}
function RestoreTraderWeapon(optional KFWeapon Preferred)
{
    local int I;
    if (PC==None || PC.Pawn==None || PC.Pawn.Health<=0) return;
    PruneInventory();
    for (I=0;I<InventoryCount;I++)
        if (Preferred!=None && InventoryWeapons[I]==Preferred && InventoryVisualFailed[I]==0) { SelectInventoryWeapon(I); return; }
    for (I=0;I<InventoryCount;I++) if (PC.Pawn.Weapon==InventoryWeapons[I] && InventoryWeapons[I].Class!=class'Frag') return;
    // Stock selling may select its hidden quick-grenade item. Prefer a firearm after shopping.
    for (I=0;I<InventoryCount;I++)
        if (InventoryWeapons[I]==Gun && InventoryWeapons[I].Class!=class'Frag' && InventoryVisualFailed[I]==0) { SelectInventoryWeapon(I); return; }
    for (I=0;I<InventoryCount;I++)
        if (InventoryWeapons[I].Class!=class'Frag' && InventoryVisualFailed[I]==0) { SelectInventoryWeapon(I); return; }
}
function ParkForTrader()
{
    local int I;
    if (GrenadeControl!=None) GrenadeControl.ResetInput();
    if (Gun!=None) { Gun.StopFire(0); Gun.StopFire(1); }
    bFiring=False; bTriggerArmed=False; bHolstered=True;
    ResetSupport(); bGripArmed=False; bReloadArmed=False; bCycleArmed=False; bManualArmed=False;
    for (I=0;I<InventoryCount;I++)
    {
        if (InventoryManuals[I]!=None) InventoryManuals[I].StoreForSwitch();
        if (InventoryVisuals[I]!=None) InventoryVisuals[I].bHidden=True;
        if (KFVRTrackedDualies(InventoryWeapons[I])!=None) KFVRTrackedDualies(InventoryWeapons[I]).StoreForSwitch();
        if (KFVRTrackedWelder(InventoryWeapons[I])!=None) KFVRTrackedWelder(InventoryWeapons[I]).ResetInput();
        if (KFVRTrackedSyringe(InventoryWeapons[I])!=None) KFVRTrackedSyringe(InventoryWeapons[I]).ResetInput();
        if (KFVRTrackedKnife(InventoryWeapons[I])!=None) KFVRTrackedKnife(InventoryWeapons[I]).ResetMotion();
    }
    if (StatusDisplay!=None) StatusDisplay.HideDisplay();
    if (WeaponWheel!=None) WeaponWheel.CloseWheel(False);
    if (VisorHUD!=None) VisorHUD.HideDisplay();
    if (HintTooltip!=None) HintTooltip.HideDisplay();
    CycleHoldTime=0.0; bCycleWheelOpened=False;
    if (DamageIndicator!=None) DamageIndicator.HideDisplay();
    if (GenericDual!=None) GenericDual.HideVisual();
    if (DualMelee!=None) DualMelee.ResetAll();
    if (UniversalReload!=None) UniversalReload.ClearPose();
    GenericReloadGun=None; bHoldingGenericMag=False;
    if (AmmoSupply!=None) AmmoSupply.HideDisplay();
    if (HoloSight!=None) HoloSight.HideAll();
    if (ScopeLens!=None) ScopeLens.UnbindCurrent();
    if (HolsterProps!=None) HolsterProps.HideAll();
    if (WeaponEffects!=None) WeaponEffects.ClearLight();
    if (OffhandTools!=None) OffhandTools.ResetTool();
    if (BashAndPunch!=None) BashAndPunch.ResetMotion();
}
function PostBeginPlay()
{
    Super.PostBeginPlay();
    if (CfgSnapDegrees < 15.0 || CfgSnapDegrees > 90.0) CfgSnapDegrees = 30.0;
    if (CfgSmoothSpeed < 45.0 || CfgSmoothSpeed > 360.0) CfgSmoothSpeed = 150.0;
    if (bCfgVisorHUD && CfgVisorSize <= 0) CfgVisorSize = 4;
    else if (CfgVisorSize > 0) bCfgVisorHUD = True;
    PublishLiveSettings();
}
function ApplyVisualPolishSetting()
{
    local vector FocusPos;
    local bool bHasFocus;
    if (Level.NetMode == NM_DedicatedServer) return;
    if (VisualPolish == None || VisualPolish.bDeleteMe)
        VisualPolish = Spawn(class'KFVRVisualPolish', self);
    if (VisualPolish == None) return;
    bHasFocus = False;
    if (bChurchHubMode)
    {
        FocusPos = class'KFVRCrossplayMutator'.static.ChurchHubSpawnPosForSlot(0);
        bHasFocus = True;
    }
    else if (PC != None && PC.Pawn != None)
    {
        FocusPos = PC.Pawn.Location;
        bHasFocus = True;
    }
    VisualPolish.ApplyPolish(bCfgVisualPolish, FocusPos, bHasFocus);
    bVisualPolishApplied = True;
}
function int PackSirenWireBits()
{
    local int SirenBits, ComfortBit, DirBucket;
    local float RelDeg, SinX;
    local rotator HeadRot;
    SirenBits = 0;
    DirBucket = 7; // centered (0.0)
    if (SirenIntensity > 0.02)
    {
        SirenBits = Clamp(int(SirenIntensity * 15.0 + 0.5), 1, 15);
        if (PC != None && PC.Pawn != None && VSize(SirenSourceLoc - PC.Pawn.Location) > 2.0)
        {
            if ((Tracking.Flags & 64) != 0) HeadRot = Tracking.HeadRotation;
            else HeadRot = GetTorsoRotation();
            RelDeg = class'KFVRDamageIndicator'.static.RelativeThreatYawDeg(PC.Pawn.Location, SirenSourceLoc, HeadRot);
            SinX = FClamp(Sin(RelDeg * 0.01745329), -1.0, 1.0);
            DirBucket = Clamp(int((SinX + 1.0) * 7.0 + 0.5), 0, 14);
        }
    }
    if (bCfgSirenComfort) ComfortBit = 1;
    else ComfortBit = 0;
    return (SirenBits & 15) | ((ComfortBit & 1) << 4) | ((DirBucket & 15) << 5);
}

function PublishLiveSettings()
{
    local int F, PackedSiren;
    F = 0;
    if (bCfgSmoothTurn) F = F | 1;
    if (bCfgHeadMove) F = F | 2;
    if (bCfgSwapSticks) F = F | 4;
    if (bCfgSeatedMode) F = F | 8;
    F = F | ((Clamp(CfgVignetteLevel, 0, 2) & 3) << 4);
    if (bRigEditMode) F = F | 64;
    PackedSiren = PackSirenWireBits();
    LastPublishedSirenBits = PackedSiren;
    // Bits 8..11: SirenIntensity (0..15) | Bit 12: bCfgSirenComfort | Bits 13..16: SirenDirX (0..14)
    F = F | ((PackedSiren & 511) << 8);
    LiveSettings.Version = 1;
    LiveSettings.Flags = F;
    LiveSettings.SnapDegrees = FClamp(CfgSnapDegrees, 15.0, 90.0);
    LiveSettings.SmoothSpeedDeg = FClamp(CfgSmoothSpeed, 45.0, 360.0);
    if (bCfgSeatedMode) LiveSettings.HeightOffsetMetres = FClamp(CfgHeightOffsetM + 0.35, -0.5, 0.8);
    else LiveSettings.HeightOffsetMetres = FClamp(CfgHeightOffsetM, -0.5, 0.8);
    LiveSettings.Serial++;
}
// One-poke live height calibration: measures current HMD elevation against
// KF1's standing eye level and stores the exact offset in CfgHeightOffsetM.
function CalibrateHeightNow()
{
    local float Units, DesiredEyeZ, DeltaM;
    if (PC == None || PC.Pawn == None || !bTracking || Tracking.UnitsPerMetre < 1.0) return;
    Units = Tracking.UnitsPerMetre;
    DesiredEyeZ = PC.Pawn.Location.Z + PC.Pawn.BaseEyeHeight;
    DeltaM = (DesiredEyeZ - Tracking.HeadPosition.Z) / Units;
    CfgHeightOffsetM = FClamp(CfgHeightOffsetM + DeltaM, -0.50, 0.80);
    PublishLiveSettings();
    SaveConfig();
}
function vector DominantHandPosition() { if (bCfgLeftHanded) return Tracking.LeftPosition; return Tracking.RightPosition; }
function rotator DominantHandRotation() { if (bCfgLeftHanded) return Tracking.LeftRotation; return Tracking.RightRotation; }
function float DominantTrigger() { if (bCfgLeftHanded) return Tracking.LeftTrigger; return Tracking.RightTrigger; }
function float DominantGrip() { if (bCfgLeftHanded) return Tracking.LeftGrip; return Tracking.RightGrip; }
function bool DominantTracked() { if (bCfgLeftHanded) return (Tracking.Flags & 1) != 0; return (Tracking.Flags & 2) != 0; }
function vector OffhandPosition() { if (bCfgLeftHanded) return Tracking.RightPosition; return Tracking.LeftPosition; }
function rotator OffhandRotation() { if (bCfgLeftHanded) return Tracking.RightRotation; return Tracking.LeftRotation; }
function float OffhandTrigger() { if (bCfgLeftHanded) return Tracking.RightTrigger; return Tracking.LeftTrigger; }
function float OffhandGrip() { if (bCfgLeftHanded) return Tracking.RightGrip; return Tracking.LeftGrip; }
function bool OffhandTracked() { if (bCfgLeftHanded) return (Tracking.Flags & 2) != 0; return (Tracking.Flags & 1) != 0; }
function vector ChestAmmoPosition()
{
    return DockPosition(7);
}
function ToggleFlashlight()
{
    bFlashlightOn = !bFlashlightOn;
    if (Flashlight == None) Flashlight = Spawn(class'KFVRFlashlight', self);
    if (!bFlashlightOn && Flashlight != None) Flashlight.SetLightActive(False);
    if (FlashlightClickSound == None)
        FlashlightClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    if (FlashlightClickSound != None && PC != None && PC.Pawn != None)
        PC.Pawn.PlaySound(FlashlightClickSound, SLOT_Interact, 0.85, , 80.0);
    PulseLeft(0.24, 16);
}
function UpdateTempleFlashlight()
{
    local rotator HeadRot;
    local bool bNear, bGripDown, bLeftBusy;
    if (PC == None || PC.Pawn == None || !bTracking || (Tracking.Flags & 1) == 0 || bRigEditMode)
    {
        bTempleHover = False; bTempleGripPrev = False;
        return;
    }
    bLeftBusy = (OffhandTools != None && OffhandTools.IsHolding())
        || (DoorControl != None && DoorControl.bGrabbed && DoorControl.bGrabHandLeft)
        || (ManualReload != None && ManualReload.Gun == Gun && (ManualReload.HeldMagazine > 0 || ManualReload.bSlideHeld));
    if (bLeftBusy)
    {
        bTempleHover = False; bTempleGripPrev = (Tracking.LeftGrip > 0.65);
        return;
    }
    if ((Tracking.Flags & 64) != 0) HeadRot = Tracking.HeadRotation;
    else HeadRot = GetTorsoRotation();
    bNear = IsNearLeftTemple(Tracking.LeftPosition, Tracking.HeadPosition, HeadRot, Tracking.UnitsPerMetre);
    if (bNear && !bTempleHover) PulseLeft(0.11, 9);
    bTempleHover = bNear;
    bGripDown = (Tracking.LeftGrip > 0.65);
    if (!bGripDown) bTempleGripArmed = True;
    if (bNear && bTempleGripArmed && bGripDown && !bTempleGripPrev)
    {
        bTempleGripArmed = False;
        ToggleFlashlight();
    }
    bTempleGripPrev = bGripDown;
}

function ApplyVoiceAudioSettings(optional bool bAllowSoundReboot)
{
    local bool bWantVoip, bWantSpatial, bWantVad, bNeedReboot;
    local bool bCur3D, bCurVoip, bCurSpatial, bCurVad;
    local float WantRad, CurRad;

    if (PC == None) return;
    bVoiceAudioApplied = True;
    bWantVoip = (CfgVoiceMode != 2);
    bWantSpatial = (CfgVoiceMode == 0);
    bWantVad = (CfgMicMode == 0);
    WantRad = VoiceRadiusUU(CfgVoiceRadiusM);

    bCur3D      = bool(PC.ConsoleCommand("get ini:Engine.Engine.AudioDevice Use3DSound"));
    bCurVoip    = bool(PC.ConsoleCommand("get ini:Engine.Engine.AudioDevice UseVoIP"));
    bCurSpatial = bool(PC.ConsoleCommand("get ini:Engine.Engine.AudioDevice UseSpatializedVoice"));
    bCurVad     = bool(PC.ConsoleCommand("get ini:Engine.Engine.AudioDevice UseVAD"));
    CurRad      = float(PC.ConsoleCommand("get ini:Engine.Engine.AudioDevice SpatializedVoiceRadius"));

    if (!bCur3D) { PC.ConsoleCommand("set ini:Engine.Engine.AudioDevice Use3DSound True"); bNeedReboot = True; }
    if (bCurVoip != bWantVoip) { PC.ConsoleCommand("set ini:Engine.Engine.AudioDevice UseVoIP " $ bWantVoip); bNeedReboot = True; }
    if (bCurSpatial != bWantSpatial) { PC.ConsoleCommand("set ini:Engine.Engine.AudioDevice UseSpatializedVoice " $ bWantSpatial); bNeedReboot = True; }
    if (bCurVad != bWantVad) { PC.ConsoleCommand("set ini:Engine.Engine.AudioDevice UseVAD " $ bWantVad); bNeedReboot = True; }
    if (Abs(CurRad - WantRad) > 25.0) { PC.ConsoleCommand("set ini:Engine.Engine.AudioDevice SpatializedVoiceRadius " $ int(WantRad)); bNeedReboot = True; }
    PC.ConsoleCommand("set ini:Engine.Engine.AudioDevice EnhancedDenoiser True");

    if (Level.NetMode == NM_Client || Level.NetMode == NM_ListenServer)
    {
        if (PC.VoiceReplicationInfo != None && PC.VoiceReplicationInfo.bEnableVoiceChat)
        {
            if (bWantVoip && !PC.bVoiceChatEnabled)
            {
                PC.ChangeVoiceChatMode(True);
                PC.InitializeVoiceChat();
            }
            else if (!bWantVoip && PC.bVoiceChatEnabled)
            {
                PC.bVoiceTalk = 0;
                PC.ChangeVoiceChatMode(False);
            }
        }
    }
    if (bAllowSoundReboot && bNeedReboot)
        PC.ConsoleCommand("SOUND_REBOOT");
}

function ToggleVoiceQuickMute()
{
    if (CfgVoiceMode == 2)
    {
        ShowRigToast("VOICE CHAT OFF", "Enable 3D Proximity Voice in Options > Audio", "", 2.4);
        return;
    }
    if (CfgMicMode == 2)
    {
        CfgMicMode = 0;
        bVoiceMicMuted = False;
        ApplyVoiceAudioSettings(True);
        SaveConfig();
    }
    else
    {
        bVoiceMicMuted = !bVoiceMicMuted;
    }
    if (FlashlightClickSound == None)
        FlashlightClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    if (FlashlightClickSound != None && PC != None && PC.Pawn != None)
        PC.Pawn.PlaySound(FlashlightClickSound, SLOT_Interact, 0.85, , 80.0);
    if (bCfgLeftHanded) PulseRight(0.22, 16); else PulseLeft(0.22, 16);
    if (bVoiceMicMuted)
        ShowRigToast("VR MIC MUTED", "Tap Chin/Collar Grip or Wrist PDA to unmute", "", 2.0);
    else
        ShowRigToast("VR MIC LIVE (" $ VoiceModeLabel(CfgVoiceMode) $ ")", "Hands-free 3D proximity voice active", "", 2.2);
}

function UpdateVoiceChat(float RealDelta)
{
    local rotator HeadRot;
    local bool bOffTracked, bOffBusy, bNear, bGripDown, bWantTx;

    if (PC == None || PC.Pawn == None || !bTracking)
    {
        bVoicePttNearChin = False;
        bVoicePttTransmitting = False;
        if (PC != None) PC.bVoiceTalk = 0;
        return;
    }

    if (!bVoiceAudioApplied)
        ApplyVoiceAudioSettings(False);

    bOffTracked = OffhandTracked();
    bOffBusy = bRigEditMode || bFbtCalibrating || bSupportHeld || bPistolSupportHeld
        || (OffhandTools != None && OffhandTools.IsHolding())
        || (DoorControl != None && DoorControl.bGrabbed && DoorControl.bGrabHandLeft != bCfgLeftHanded)
        || (ManualReload != None && ManualReload.Gun == Gun && (ManualReload.HeldMagazine > 0 || ManualReload.bSlideHeld))
        || (ChamberReload != None && ChamberReload.Gun == Gun && ChamberReload.ReservesOffhand())
        || (UniversalReload != None && UniversalReload.Gun == Gun && UniversalReload.ReservesOffhand())
        || (DualMelee != None && (DualMelee.bTwoHandedMelee || DualMelee.bDualActive));

    if (bOffTracked && !bOffBusy && CfgVoiceMode != 2)
    {
        if ((Tracking.Flags & 64) != 0) HeadRot = Tracking.HeadRotation;
        else HeadRot = GetTorsoRotation();
        bNear = IsNearVoiceCollar(OffhandPosition(), Tracking.HeadPosition, HeadRot, Tracking.UnitsPerMetre);
        if (bNear && !bVoicePttNearChin)
        {
            if (bCfgLeftHanded) PulseRight(0.09, 8); else PulseLeft(0.09, 8);
        }
        bVoicePttNearChin = bNear;
        bGripDown = (OffhandGrip() > 0.65);
        if (!bGripDown)
        {
            bVoicePttGripArmed = True;
            bVoicePttTransmitting = False;
        }
        if (CfgMicMode == 1)
        {
            // Chin / Collar tactical radio PTT: press Grip at chin, stays keyed until Grip released!
            if (bNear && bVoicePttGripArmed && bGripDown && !bVoicePttGripPrev)
            {
                bVoicePttTransmitting = True;
                if (bCfgLeftHanded) PulseRight(0.24, 16); else PulseLeft(0.24, 16);
            }
            if (!bGripDown) bVoicePttTransmitting = False;
        }
        else if (CfgMicMode == 0)
        {
            // Open-Mic quick mute toggle: tap Grip at chin/collar!
            if (bNear && bVoicePttGripArmed && bGripDown && !bVoicePttGripPrev)
            {
                bVoicePttGripArmed = False;
                ToggleVoiceQuickMute();
            }
            bVoicePttTransmitting = False;
        }
        bVoicePttGripPrev = bGripDown;
    }
    else
    {
        bVoicePttNearChin = False;
        if (!bOffTracked || OffhandGrip() <= 0.45) bVoicePttTransmitting = False;
        bVoicePttGripPrev = (bOffTracked && OffhandGrip() > 0.65);
    }

    if (CfgVoiceMode != 2 && (Level.NetMode == NM_Client || Level.NetMode == NM_ListenServer))
    {
        if (PC.bVoiceChatEnabled && PC.VoiceReplicationInfo != None && PC.VoiceReplicationInfo.bEnableVoiceChat
            && PC.ActiveRoom == None && Level.TimeSeconds >= NextVoiceChannelCheckTime)
        {
            NextVoiceChannelCheckTime = Level.TimeSeconds + 3.0;
            PC.Speak("Team");
            if (PC.ActiveRoom == None) PC.Speak("Public");
        }
        bWantTx = ComputeVoiceTransmitState(CfgVoiceMode, CfgMicMode, bVoiceMicMuted, bVoicePttTransmitting);
        if (bWantTx) PC.bVoiceTalk = 1;
        else PC.bVoiceTalk = 0;
    }
    else
    {
        PC.bVoiceTalk = 0;
    }
}
function bool TryOpenTraderOnTrigger()
{
    local ShopVolume S, OpenShopVol;
    local KFGameReplicationInfo KFGRI;
    local bool bWaveActive, bDomTrig, bOffTrig, bWantOpen;
    if (PC == None || PC.Pawn == None || bRigEditMode || (Trader != None && Trader.bOpen))
    { bTraderTrigPrev = False; return False; }
    if (TraderReopenCooldown > 0.0)
    {
        bTraderTrigArmed = False;
        bTraderTrigPrev = True;
        return False;
    }
    foreach PC.Pawn.TouchingActors(class'ShopVolume', S)
        if ((S.bCurrentlyOpen || (bChurchHubMode && S.Event == 'TraderChurch')) && !S.bAlwaysClosed) { OpenShopVol = S; break; }
    if (OpenShopVol == None)
    {
        bTraderTrigArmed = (DominantTrigger() < 0.2 && OffhandTrigger() < 0.2);
        bTraderTrigPrev = False;
        return False;
    }
    bDomTrig = DominantTracked() && DominantTrigger() > 0.72;
    bOffTrig = OffhandTracked() && OffhandTrigger() > 0.72 && (OffhandTools == None || !OffhandTools.IsHolding());
    if (DominantTrigger() < 0.15 && OffhandTrigger() < 0.15) bTraderTrigArmed = True;
    KFGRI = KFGameReplicationInfo(Level.GRI);
    bWaveActive = (KFGRI != None && KFGRI.bWaveInProgress);
    // Only allow Trigger-open inside the Trader pod when empty-handed (holstered) or via offhand Trigger
    // so firing/testing a weapon or clicking CLOSE never slams the Trader back in your face!
    // Right A (Use) always opens the Trader reliably whether holding a weapon or empty-handed.
    bWantOpen = (bOffTrig && !bSupportHeld && !bPistolSupportHeld) || (bDomTrig && bHolstered);
    if (bTraderTrigArmed && bWantOpen && !bTraderTrigPrev)
    {
        bTraderTrigArmed = False;
        bTraderTrigPrev = True;
        if (Trader == None)
        {
            Trader = Spawn(class'KFVRTraderPanel', self);
            if (Trader != None && !Trader.Initialize(self)) { Trader.Destroy(); Trader = None; }
        }
        if (Trader != None && Trader.OpenShop(OpenShopVol)) return True;
    }
    bTraderTrigPrev = bDomTrig || bOffTrig;
    return False;
}
function ThrowDosh()
{
    local KFPawn KFP;
    if (PC == None || PC.Pawn == None || PC.Pawn.Health <= 0) return;
    KFP = KFPawn(PC.Pawn);
    if (KFP != None && PC.PlayerReplicationInfo != None && PC.PlayerReplicationInfo.Score >= 50)
    {
        KFP.TossCash(50);
        PulseRight(0.22, 18);
    }
}
function MarkStandaloneCheatsUsed()
{
    if (KFPlayerController(PC) != None && KFPlayerController(PC).SteamStatsAndAchievements != None)
        KFPlayerController(PC).SteamStatsAndAchievements.bUsedCheats = True;
}

function ToggleCheatGodMode()
{
    if (Level.NetMode != NM_Standalone || PC == None) return;
    PC.bGodMode = !PC.bGodMode;
    if (PC.bGodMode) MarkStandaloneCheatsUsed();
}

function ToggleCheatInfAmmo()
{
    if (Level.NetMode != NM_Standalone || PC == None) return;
    bCheatInfAmmo = !bCheatInfAmmo;
    if (bCheatInfAmmo) MarkStandaloneCheatsUsed();
}

function ToggleCheatInfDosh()
{
    if (Level.NetMode != NM_Standalone || PC == None) return;
    bCheatInfDosh = !bCheatInfDosh;
    if (bCheatInfDosh)
    {
        MarkStandaloneCheatsUsed();
        if (PC.PlayerReplicationInfo != None && PC.PlayerReplicationInfo.Score < 50000)
            PC.PlayerReplicationInfo.Score = 50000;
    }
}

function ToggleCheatGhost()
{
    if (Level.NetMode != NM_Standalone || PC == None) return;
    bCheatGhost = !bCheatGhost;
    if (bCheatGhost)
    {
        MarkStandaloneCheatsUsed();
        if (PC.Pawn != None) PC.Pawn.Visibility = 0;
    }
    else if (PC.Pawn != None)
    {
        PC.Pawn.Visibility = PC.Pawn.default.Visibility;
    }
}

function OpenTraderAnywhere()
{
    if (Level.NetMode != NM_Standalone || PC == None || PC.Pawn == None) return;
    MarkStandaloneCheatsUsed();
    if (VRMenu != None && VRMenu.bOpen) VRMenu.CloseMenu();
    if (Trader == None)
    {
        Trader = Spawn(class'KFVRTraderPanel', self);
        if (Trader != None && !Trader.Initialize(self)) { Trader.Destroy(); Trader = None; }
    }
    if (Trader != None) Trader.OpenShopAnywhere();
}

function SpawnRangeTargetsNow()
{
    local KFVRRangeTarget OldT, T;
    local vector Origin, Fwd, Right, Up, ProbeEnd, HitLoc, HitNorm, FloorLoc, PlaceLoc;
    local rotator BaseRot, FaceRot;
    local float Dists[4], Laterals[4], Units, WallDist, UseDist;
    local int I;
    if (Level.NetMode != NM_Standalone || PC == None || PC.Pawn == None) return;
    foreach DynamicActors(class'KFVRRangeTarget', OldT) OldT.Destroy();

    Units = 50.0;
    if (Tracking.UnitsPerMetre >= 1.0) Units = Tracking.UnitsPerMetre;
    BaseRot = GetViewForwardRotation();
    BaseRot.Pitch = 0; BaseRot.Roll = 0;
    GetAxes(BaseRot, Fwd, Right, Up);
    Origin = PC.Pawn.Location + vect(0, 0, 28);

    Dists[0] = 4.5;  Laterals[0] = -0.85;
    Dists[1] = 8.0;  Laterals[1] =  0.85;
    Dists[2] = 12.5; Laterals[2] = -1.15;
    Dists[3] = 17.5; Laterals[3] =  1.15;

    for (I = 0; I < 4; I++)
    {
        UseDist = Dists[I] * Units;
        ProbeEnd = Origin + Fwd * UseDist + Right * (Laterals[I] * Units);
        if (PC.Pawn.Trace(HitLoc, HitNorm, ProbeEnd, Origin, False) != None)
        {
            WallDist = VSize(HitLoc - Origin);
            if (WallDist < 115.0) continue;
            PlaceLoc = Origin + Normal(ProbeEnd - Origin) * (WallDist - 48.0);
        }
        else
        {
            PlaceLoc = ProbeEnd;
        }
        if (PC.Pawn.Trace(FloorLoc, HitNorm, PlaceLoc - vect(0, 0, 320), PlaceLoc, False) != None)
            PlaceLoc.Z = FloorLoc.Z + 48.0;
        else
            PlaceLoc.Z = PC.Pawn.Location.Z + 4.0;

        FaceRot = rotator(PC.Pawn.Location - PlaceLoc);
        FaceRot.Pitch = 0; FaceRot.Roll = 0;
        T = Spawn(class'KFVRRangeTarget', , , PlaceLoc, FaceRot);
        if (T != None) T.InitializeTarget(VSize(PlaceLoc - PC.Pawn.Location) / Units, FaceRot);
    }
    PulseLeft(0.28, 22);
    PulseRight(0.28, 22);
}

function TeleportToFiringRange()
{
    local ShopVolume S, BestShop;
    local NavigationPoint Nav, BestNav;
    local KFGameReplicationInfo KFGRI;
    local KFGameType KFG;
    local KFMonster Enemy;
    local vector Dest, TestEnd, HitLoc, HitNorm, BestDir;
    local rotator FaceRot;
    local float BestShopDist, BestNavDist, D, BestClearDist, ClearDist;
    local int DirIdx;
    if (Level.NetMode != NM_Standalone || PC == None || PC.Pawn == None) return;

    MarkStandaloneCheatsUsed();
    bSafeRoomAutoMenu = False;
    PC.bGodMode = True;
    bCheatInfAmmo = True;
    bCheatInfDosh = True;
    if (PC.PlayerReplicationInfo != None && PC.PlayerReplicationInfo.Score < 50000)
        PC.PlayerReplicationInfo.Score = 50000;

    // Clear active Zeds & keep waves paused so you can test every weapon in peace!
    KFG = KFGameType(Level.Game);
    if (KFG != None)
    {
        KFG.bWaveInProgress = False;
        KFG.bTradingDoorsOpen = True;
        KFG.NextMonsterTime = Level.TimeSeconds + 3600.0;
    }
    foreach DynamicActors(class'KFMonster', Enemy) Enemy.Destroy();

    // Locate and open a valid map ShopVolume right beside the player
    KFGRI = KFGameReplicationInfo(Level.GRI);
    if (KFGRI != None && KFGRI.CurrentShop != None && !KFGRI.CurrentShop.bAlwaysClosed)
        BestShop = KFGRI.CurrentShop;
    if (BestShop == None)
    {
        BestShopDist = 999999.0;
        foreach DynamicActors(class'ShopVolume', S)
        {
            if (S.bAlwaysClosed) continue;
            D = VSize(S.Location - PC.Pawn.Location);
            if (D < BestShopDist) { BestShopDist = D; BestShop = S; }
        }
    }

    if (BestShop != None)
    {
        BestShop.bCurrentlyOpen = True;
        BestShop.OpenShop();
        if (KFGRI != None)
        {
            KFGRI.CurrentShop = BestShop;
            KFGRI.bWaveInProgress = False;
        }
        // Pick the closest baked walkable NavigationPoint right beside the open Trader pod
        BestNavDist = 999999.0;
        foreach AllActors(class'NavigationPoint', Nav)
        {
            if (Nav.bDeleteMe) continue;
            D = VSize(Nav.Location - BestShop.Location);
            if (D >= 24.0 && D < BestNavDist) { BestNavDist = D; BestNav = Nav; }
        }
        if (BestNav != None) Dest = BestNav.Location + vect(0, 0, 14);
        else Dest = BestShop.Location + vect(0, 0, 14);

        if (PC.Pawn.SetLocation(Dest))
        {
            PC.Pawn.Velocity = vect(0, 0, 0);
            // Face the clearest open sightline from the Trader so shooting targets line up cleanly downrange!
            BestClearDist = 0.0;
            BestDir = vect(1, 0, 0);
            for (DirIdx = 0; DirIdx < 8; DirIdx++)
            {
                FaceRot.Yaw = DirIdx * 8192; FaceRot.Pitch = 0; FaceRot.Roll = 0;
                TestEnd = PC.Pawn.Location + vect(0, 0, 28) + vector(FaceRot) * 1000.0;
                if (PC.Pawn.Trace(HitLoc, HitNorm, TestEnd, PC.Pawn.Location + vect(0, 0, 28), False) != None)
                    ClearDist = VSize(HitLoc - (PC.Pawn.Location + vect(0, 0, 28)));
                else
                    ClearDist = 1000.0;
                if (ClearDist > BestClearDist) { BestClearDist = ClearDist; BestDir = vector(FaceRot); }
            }
            FaceRot = rotator(BestDir);
            FaceRot.Pitch = 0; FaceRot.Roll = 0;
            PC.SetRotation(FaceRot);
            PC.Pawn.SetRotation(FaceRot);
            TorsoRotation = FaceRot;
        }
    }

    SpawnRangeTargetsNow();
}

function UpdateTestingCheats()
{
    local Inventory Inv;
    local KFWeapon W;
    local KFMonster M;
    local int MaxA, CurA;
    if (Level.NetMode != NM_Standalone || PC == None || PC.Pawn == None) return;

    if (bCheatInfDosh && PC.PlayerReplicationInfo != None && PC.PlayerReplicationInfo.Score < 50000)
        PC.PlayerReplicationInfo.Score = 50000;

    if (bCheatGhost)
    {
        if (PC.Pawn.Visibility != 0) PC.Pawn.Visibility = 0;
        if (KFPawn(PC.Pawn) != None && KFPawn(PC.Pawn).bMovementDisabled)
            KFPawn(PC.Pawn).bMovementDisabled = False;
    }

    if (Level.TimeSeconds < NextCheatSweepTime) return;
    NextCheatSweepTime = Level.TimeSeconds + 0.15;

    // Infinite Ammo tops up RESERVE ammo without touching MagAmmoRemaining so physical reloads still work!
    if (bCheatInfAmmo)
    {
        for (Inv = PC.Pawn.Inventory; Inv != None; Inv = Inv.Inventory)
        {
            W = KFWeapon(Inv);
            if (W == None || W.bDeleteMe || W.AmmoClass[0] == None) continue;
            if (Syringe(W) != None || Welder(W) != None || KFMeleeGun(W) != None) continue;
            MaxA = W.MaxAmmo(0);
            CurA = W.AmmoAmount(0);
            if (MaxA > 0 && CurA < MaxA)
                W.AddAmmo(MaxA - CurA, 0);
        }
    }

    if (bCheatGhost)
    {
        foreach DynamicActors(class'KFMonster', M)
        {
            if (M.Health <= 0 || M.bDeleteMe || M.Controller == None) continue;
            if (M.Controller.Enemy == PC.Pawn) M.Controller.Enemy = None;
            if (M.Controller.Target == PC.Pawn) M.Controller.Target = None;
            if (M.Controller.Focus == PC.Pawn) M.Controller.Focus = None;
            if (M.Controller.IsInState('ZombieHunt')) M.Controller.GotoState('Roaming');
        }
    }
}

function bool PollLeftMenuButton()
{
    local bool MenuBtn;
    MenuBtn = (Tracking.Flags & 128) != 0;
    if (!MenuBtn) bMenuBtnArmed = True;
    if (bMenuBtnArmed && MenuBtn && !bMenuBtnPrev)
    {
        bMenuBtnArmed = False;
        bMenuBtnPrev = True;
        ToggleVRMenu();
        return True;
    }
    bMenuBtnPrev = MenuBtn;
    return False;
}

function UpdateJumpCrouchAndFlashlight()
{
    local bool JumpBtn, CrouchBtn, PhysCrouch;
    if (PC == None || PC.Pawn == None) return;

    // While Rig Edit Mode is active, Turn-Stick UP/DOWN resizes the hovered/grabbed grab-zone radius!
    if (bRigEditMode)
    {
        bJumpPrevious = (Tracking.Flags & 256) != 0;
        bCrouchPrevious = (Tracking.Flags & 512) != 0;
        return;
    }

    // Bit 8 (256): Right stick up -> Jump
    JumpBtn = (Tracking.Flags & 256) != 0;
    if (!JumpBtn) bJumpArmed = True;
    if (bJumpArmed && JumpBtn && !bJumpPrevious)
    {
        PC.bPressedJump = True;
        bSeatedCrouch = False;
    }
    bJumpPrevious = JumpBtn;

    // Bit 9 (512): Right stick down -> seated crouch toggle; Bit 10 (1024): physical HMD crouch
    CrouchBtn = (Tracking.Flags & 512) != 0;
    if (!CrouchBtn) bCrouchArmed = True;
    if (bCrouchArmed && CrouchBtn && !bCrouchPrevious) bSeatedCrouch = !bSeatedCrouch;
    bCrouchPrevious = CrouchBtn;

    PhysCrouch = (Tracking.Flags & 1024) != 0;
    if (PhysCrouch || bSeatedCrouch) PC.bDuck = 1;
    else PC.bDuck = 0;
}
// Pure testable Siren scream proximity scale matching stock ZombieSiren.DoShakeEffect().
static function float ComputeSirenProximityScale(float DistUU, float ScreamRadiusUU, bool bLineOfSight)
{
    local float S;
    if (ScreamRadiusUU <= 1.0 || DistUU >= ScreamRadiusUU) return 0.0;
    S = FClamp((ScreamRadiusUU - DistUU) / ScreamRadiusUU, 0.0, 1.0);
    if (!bLineOfSight) return S * 0.25;
    return FClamp(0.35 + S * 0.65, 0.0, 1.0);
}

function UpdateSirenEffect(float RealDelta)
{
    local ZombieSirenBase Siren;
    local vector PawnLoc, BestLoc;
    local float Dist, Scale, BestScale;
    local int NewSirenBits;
    local bool bLOS;

    BestScale = 0.0;
    if (PC != None && PC.Pawn != None && PC.Pawn.Health > 0 && !bChurchHubMode && !bSandboxMode)
    {
        PawnLoc = PC.Pawn.Location;
        foreach DynamicActors(class'ZombieSirenBase', Siren)
        {
            if (Siren.Health <= 0 || Siren.bDeleteMe || Siren.bDecapitated || Siren.bZapped) continue;
            if (!Siren.bShotAnim) continue;
            Dist = VSize(Siren.Location - PawnLoc);
            if (Dist >= Siren.ScreamRadius) continue;
            bLOS = PC.Pawn.FastTrace(Siren.Location, PawnLoc + vect(0, 0, 32));
            Scale = ComputeSirenProximityScale(Dist, Siren.ScreamRadius, bLOS);
            if (Scale > BestScale)
            {
                BestScale = Scale;
                BestLoc = Siren.Location;
            }
        }
    }

    if (BestScale > 0.01)
    {
        SirenIntensity = FMin(1.0, SirenIntensity + (BestScale - SirenIntensity) * FClamp(RealDelta * 18.0, 0.0, 1.0));
        if (SirenIntensity < BestScale * 0.78) SirenIntensity = BestScale * 0.78;
        SirenSourceLoc = BestLoc;
        if (Level.TimeSeconds >= NextSirenHapticTime)
        {
            NextSirenHapticTime = Level.TimeSeconds + 0.055;
            PulseLeft(FClamp(0.55 + SirenIntensity * 0.45, 0.55, 1.0), 50);
            PulseRight(FClamp(0.55 + SirenIntensity * 0.45, 0.55, 1.0), 50);
        }
    }
    else
    {
        SirenIntensity = FMax(0.0, SirenIntensity - RealDelta * 2.2);
    }

    // Push live Siren intensity + comfort mode + directional angle to KFVRRuntime -> KFVRXrHost's
    // full-FOV GPU HLSL acoustic distortion/blur shader (zero flat 2D planes!).
    NewSirenBits = PackSirenWireBits();
    if (NewSirenBits != LastPublishedSirenBits)
        PublishLiveSettings();
}

function UpdateVitalHaptics()
{
    local int CurHP, CurArmor, LostHP, LostArm, TotalLost;
    local KFPawn KFP;
    local KFMonster M;
    local Projectile P;
    local vector ThreatLoc, PawnLoc;
    local float BestScore, Score, Dist;
    local bool bFoundThreat;
    if (PC == None || PC.Pawn == None) return;
    CurHP = PC.Pawn.Health;
    CurArmor = Max(0, int(PC.Pawn.ShieldStrength));
    LostHP = 0; LostArm = 0;
    if (LastKnownHealth > 0 && CurHP < LastKnownHealth) LostHP = LastKnownHealth - CurHP;
    if (LastKnownArmor > 0 && CurArmor < LastKnownArmor) LostArm = LastKnownArmor - CurArmor;
    TotalLost = LostHP + LostArm;
    if (TotalLost > 0)
    {
        if (TotalLost >= 25) { PulseLeft(1.0, 95); PulseRight(1.0, 95); }
        else if (TotalLost >= 10) { PulseLeft(0.85, 75); PulseRight(0.85, 75); }
        else { PulseLeft(0.65, 55); PulseRight(0.65, 55); }

        // Locate attacking projectile or nearest live Zed for the 3D directional damage indicator!
        if (DamageIndicator == None && !bDamageIndicatorFailed)
        {
            DamageIndicator = Spawn(class'KFVRDamageIndicator', self);
            if (DamageIndicator == None) bDamageIndicatorFailed = True;
            else if (!DamageIndicator.Initialize(self)) { DamageIndicator.Destroy(); DamageIndicator = None; bDamageIndicatorFailed = True; }
        }
        if (DamageIndicator != None)
        {
            PawnLoc = PC.Pawn.Location;
            BestScore = 999999.0;
            bFoundThreat = False;
            if (SirenIntensity > 0.15)
            {
                ThreatLoc = SirenSourceLoc;
                bFoundThreat = True;
            }
            if (!bFoundThreat)
            foreach DynamicActors(class'Projectile', P)
            {
                if (P.Instigator == PC.Pawn || P.bDeleteMe) continue;
                Dist = VSize(P.Location - PawnLoc);
                if (Dist < 320.0 && Dist < BestScore)
                {
                    BestScore = Dist;
                    ThreatLoc = P.Location;
                    if (P.Instigator != None) ThreatLoc = P.Instigator.Location;
                    bFoundThreat = True;
                }
            }
            if (!bFoundThreat)
            {
                foreach DynamicActors(class'KFMonster', M)
                {
                    if (M.Health <= 0 || M.bDeleteMe) continue;
                    Dist = VSize(M.Location - PawnLoc);
                    if (Dist > 1600.0) continue;
                    Score = Dist;
                    if (M.Controller != None && M.Controller.Enemy == PC.Pawn) Score *= 0.65;
                    if (Score < BestScore)
                    {
                        BestScore = Score;
                        ThreatLoc = M.Location;
                        bFoundThreat = True;
                    }
                }
            }
            DamageIndicator.NotifyDamage(ThreatLoc, TotalLost, bFoundThreat);
        }
    }
    LastKnownHealth = CurHP;
    LastKnownArmor = CurArmor;

    // Clot grab haptic warning so you feel immediately when a Clot holds you!
    KFP = KFPawn(PC.Pawn);
    if (KFP != None && KFP.bMovementDisabled && Level.TimeSeconds >= NextGrabRumbleTime)
    {
        NextGrabRumbleTime = Level.TimeSeconds + 0.35;
        PulseLeft(0.55, 60); PulseRight(0.55, 60);
    }
}
function bool IsOneHandPistol(KFWeapon W)
{
    if (W == None) return False;
    if (KFMeleeGun(W) != None || Dualies(W) != None || W.Class == class'Frag'
        || KFVRTrackedSyringe(W) != None || KFVRTrackedWelder(W) != None) return False;
    if (Visual != None && Visual.bGenericOffhandSupport) return False;
    if (class'KFVRWeaponProfile'.static.SupportsOffhand(W)) return False;
    return True;
}
function ToggleVRMenu()
{
    if (VRMenu == None)
    {
        VRMenu = Spawn(class'KFVRMainMenu', self);
        if (VRMenu != None && !VRMenu.Initialize(self)) { VRMenu.Destroy(); VRMenu = None; }
    }
    if (VRMenu == None) return;
    if (bChurchHubMode)
    {
        if (Trader != None && Trader.bOpen) { Trader.CloseShop(); return; }
        if (!VRMenu.bOpen)
        {
            VRMenu.OpenMenu(True);
        }
        else
        {
            // Keep the fixed Altar Main Menu permanently anchored on the stage!
            // Tapping Left Menu while in Church Hub toggles quick access to Options on the Altar board.
            if (VRMenu.ActiveScreen == 3 || VRMenu.ActiveScreen == 4)
                VRMenu.ActiveScreen = VRMenu.OptionsReturnScreen;
            else
            {
                VRMenu.OptionsReturnScreen = VRMenu.ActiveScreen;
                VRMenu.ActiveScreen = 3;
            }
            VRMenu.Snapshot();
            ShowRigToast("ALTAR MAIN MENU", "Menu is permanently mounted on the altar stage", "Walk up or point from nave to interact", 2.2);
        }
        return;
    }
    if (VRMenu.bOpen)
    {
        // In Safe Room main menu, never allow Left Menu to strand the player with no UI;
        // instead cleanly recenter the board right in front of the player's current gaze!
        if (bSafeRoomAutoMenu)
        {
            VRMenu.RecenterToHead();
            VRMenu.Snapshot();
        }
        else
        {
            VRMenu.CloseMenu();
        }
    }
    else
    {
        if (bRigEditMode)
        {
            bRigEditMode = False;
            bReturnToMenuAfterRigEdit = False;
            bHolstered = bWasHolsteredBeforeRigEdit;
            if (HolsterProps != None) HolsterProps.HideMannequin();
            PublishLiveSettings();
        }
        if (Trader != None && Trader.bOpen) Trader.CloseShop();
        VRMenu.OpenMenu(bSafeRoomAutoMenu);
    }
}
function EnsureGenericReloadSounds()
{
    if (SndGenMagOut == None) SndGenMagOut = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Mag_Eject", class'Sound', True));
    if (SndGenMagIn == None) SndGenMagIn = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Mag_Insert", class'Sound', True));
    if (SndGenBolt == None) SndGenBolt = Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Bolt_Forward", class'Sound', True));
    if (SndKsgOut == None) SndKsgOut = Sound(DynamicLoadObject("KF_KSGSnd.KSG_Magout", class'Sound', True));
    if (SndKsgIn == None) SndKsgIn = Sound(DynamicLoadObject("KF_KSGSnd.KSG_Magin", class'Sound', True));
    if (SndRevOpen == None) SndRevOpen = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Open", class'Sound', True));
    if (SndRevIn == None) SndRevIn = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Insert", class'Sound', True));
    if (SndRevClose == None) SndRevClose = Sound(DynamicLoadObject("KF_RevolverSnd.WEP_Revolver_Foley_Close", class'Sound', True));
    if (SndShellLoad == None) SndShellLoad = Sound(DynamicLoadObject("KF_PumpSGSnd.SG_Reload_033", class'Sound', True));
}

function PlayGenericReloadSound(Sound S, optional float Vol)
{
    if (S == None) return;
    if (Vol <= 0.0) Vol = 0.85;
    PlayReloadAudio(S, Vol);
}

// Guaranteed reload for ALL non-specialized generic firearms (HSG-1 KSGShotgun, AK47,
// M4, M14, AA12, SMGs, Crossbow, LAW, FlameThrower, etc.) so NO weapon ever gets stuck!
function bool TriggerGenericReload(KFWeapon W)
{
    local float Dur, PerkMod;
    local KFPlayerReplicationInfo KFPRI;
    if (W == None || KFMeleeGun(W) != None || W.Class == class'Frag'
        || Syringe(W) != None || Welder(W) != None || Dualies(W) != None) return False;
    if (W.MagCapacity <= 0 || W.MagAmmoRemaining >= W.MagCapacity || W.AmmoAmount(0) <= W.MagAmmoRemaining)
        return False;
    if (GenericReloadGun == W) return True;

    W.StopFire(0); W.StopFire(1);
    bFiring = False; bAltFiring = False; bTriggerArmed = False;
    W.ClientState = WS_ReadyToFire;
    W.bIsReloading = False;

    if (Level.NetMode == NM_Client)
    {
        W.ReloadMeNow();
    }

    EnsureGenericReloadSounds();
    Dur = W.ReloadRate;
    if (Dur < 0.75 || Dur > 3.6) Dur = 1.65;
    if (PC != None)
    {
        KFPRI = KFPlayerReplicationInfo(PC.PlayerReplicationInfo);
        if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
        {
            PerkMod = KFPRI.ClientVeteranSkill.static.GetReloadSpeedModifier(KFPRI, W);
            if (PerkMod > 0.2) Dur = FClamp(Dur / PerkMod, 0.65, 3.20);
        }
    }
    GenericReloadGun = W;
    GenericReloadElapsed = 0.0;
    GenericReloadDur = Dur;
    GenericReloadStage = 0;

    if (W.IsA('KSGShotgun')) PlayGenericReloadSound(SndKsgOut, 0.84);
    else if (W.IsA('Magnum44Pistol') || W.IsA('FlareRevolver') || W.IsA('M32GrenadeLauncher')) PlayGenericReloadSound(SndRevOpen, 0.82);
    else if (W.IsA('Shotgun') || W.IsA('BenelliShotgun') || W.IsA('TrenchGun') || W.IsA('Winchester')) PlayGenericReloadSound(SndShellLoad, 0.80);
    else PlayGenericReloadSound(SndGenMagOut, 0.80);

    PulseRight(0.28, 20);
    PulseLeft(0.22, 16);
    ReloadCount++;
    return True;
}

function UpdateGenericReload(float RealDelta)
{
    local float Phase, Units;
    local bool bOffGrip;
    local vector OffPos, ChestPos, GunPos;

    // 1. Physical Chest-Pouch Grab & Tap Quick-Reload for generic firearms (only when UniversalReload is off)!
    if (!bHolstered && !bRigEditMode && Gun != None && !IsSpecializedWeapon(Gun)
        && Dualies(Gun) == None && ManualReload == None && ChamberReload == None && UniversalReload == None
        && GenericReloadGun == None && OffhandTracked() && DominantTracked()
        && KFMeleeGun(Gun) == None && Gun.Class != class'Frag' && Syringe(Gun) == None && Welder(Gun) == None
        && Gun.MagCapacity > 0 && Gun.MagAmmoRemaining < Gun.MagCapacity && Gun.AmmoAmount(0) > Gun.MagAmmoRemaining
        && (OffhandTools == None || !OffhandTools.IsHolding()))
    {
        Units = Tracking.UnitsPerMetre;
        OffPos = OffhandPosition();
        ChestPos = ChestAmmoPosition();
        GunPos = DominantHandPosition();
        bOffGrip = OffhandGrip() > 0.68;
        if (!bHoldingGenericMag && bOffGrip && !bGenericMagGripPrev && VSize(OffPos - ChestPos) < GetSlotRadius(7) * Units)
        {
            bHoldingGenericMag = True;
            if (bCfgLeftHanded) PulseRight(0.18, 14); else PulseLeft(0.18, 14);
        }
        if (bHoldingGenericMag)
        {
            if (!bOffGrip) bHoldingGenericMag = False;
            else if (VSize(OffPos - GunPos) < 0.24 * Units)
            {
                bHoldingGenericMag = False;
                TriggerGenericReload(Gun);
            }
        }
        bGenericMagGripPrev = bOffGrip;
    }
    else
    {
        bHoldingGenericMag = False;
        bGenericMagGripPrev = OffhandGrip() > 0.68;
    }

    // 2. Advance active generic firearm reload timer, audio, haptics & magazine animation
    if (GenericReloadGun == None) return;
    if (Gun != GenericReloadGun || bHolstered)
    {
        if (Visual != None) Visual.ClearGenericMagReloadAnim();
        GenericReloadGun = None;
        return;
    }

    GenericReloadElapsed += RealDelta;
    Phase = FClamp(GenericReloadElapsed / FMax(0.35, GenericReloadDur), 0.0, 1.0);
    if (Visual != None) { Visual.ApplyGenericMagReloadAnim(Phase); Visual.BoneRefresh(); }

    if (GenericReloadStage < 1 && Phase >= 0.68)
    {
        GenericReloadStage = 1;
        if (Gun.IsA('KSGShotgun')) PlayGenericReloadSound(SndKsgIn, 0.86);
        else if (Gun.IsA('Magnum44Pistol') || Gun.IsA('FlareRevolver') || Gun.IsA('M32GrenadeLauncher')) PlayGenericReloadSound(SndRevIn, 0.80);
        else if (Gun.IsA('Shotgun') || Gun.IsA('BenelliShotgun') || Gun.IsA('TrenchGun') || Gun.IsA('Winchester')) PlayGenericReloadSound(SndShellLoad, 0.82);
        else PlayGenericReloadSound(SndGenMagIn, 0.82);
        PulseRight(0.35, 22); PulseLeft(0.30, 18);
    }
    else if (GenericReloadStage < 2 && Phase >= 0.90)
    {
        GenericReloadStage = 2;
        if (Gun.IsA('Magnum44Pistol') || Gun.IsA('FlareRevolver') || Gun.IsA('M32GrenadeLauncher')) PlayGenericReloadSound(SndRevClose, 0.84);
        else PlayGenericReloadSound(SndGenBolt, 0.78);
        PulseRight(0.42, 26);
    }

    if (Phase >= 1.0)
    {
        if (Visual != None) { Visual.ClearGenericMagReloadAnim(); Visual.BoneRefresh(); }
        if (Level.NetMode != NM_Client)
        {
            Gun.MagAmmoRemaining = Min(Gun.MagCapacity, Gun.AmmoAmount(0));
            if (BoomStick(Gun) != None) BoomStick(Gun).SingleShotCount = Min(2, Gun.MagAmmoRemaining);
        }
        Gun.bIsReloading = False;
        Gun.ClientState = WS_ReadyToFire;
        GenericReloadGun = None;
        LastMagAmmo = Gun.MagAmmoRemaining;
        LastTotalAmmo = Gun.AmmoAmount(0);
    }
}
function ApplyVrHandednessSuppression()
{
    if (PC == None) return;
    if (!bHandednessOverridden)
    {
        SavedHandedness = PC.Handedness;
        bHandednessOverridden = True;
    }
    // Handedness > 1.0 causes stock Engine/KFMod Weapon.RenderOverlays() (including
    // M14EBRBattleRifle's heavy combined-material RenderOverlays) to return on line 1,
    // preventing phantom 2D overlays and D3D9 CreateTexture OOM spikes on big maps!
    if (PC.Handedness <= 1.0 && PC.Handedness >= -1.0)
        PC.Handedness = 2.0;
}
function RestoreVrHandedness()
{
    if (bHandednessOverridden && PC != None)
        PC.Handedness = SavedHandedness;
    bHandednessOverridden = False;
}
function bool IsVrTrackingLive()
{
    return Tracking.Serial > 0;
}
function ReleaseInput()
{
    local int I;
    RestoreVrHandedness();
    bFbtCalibrating = False;
    FbtActiveFlags = 0;
    if (LocalFullBody!=None)
        LocalFullBody.ApplyLocalFullBodyPose(False, 0, 0, vect(0,0,0), rot(0,0,0), vect(0,0,0), rot(0,0,0));
    if (BodyReplica!=None)
    {
        BodyReplica.bLocalFullBodyActive = False;
        BodyReplica.ClearLocalPose();
    }
    if (PhysicalMelee!=None) PhysicalMelee.ResetMotion();
    if (DualMelee!=None) DualMelee.ResetAll();
    if (BashAndPunch!=None) BashAndPunch.ResetMotion();
    if (OffhandTools!=None) OffhandTools.ResetTool();
    if (GenericDual!=None) GenericDual.HideVisual();
    if (DamageIndicator!=None) DamageIndicator.HideDisplay();
    if (Visual!=None) Visual.ClearGenericMagReloadAnim();
    GenericReloadGun=None; bHoldingGenericMag=False;
    if (ChamberReload!=None) ChamberReload.ClearPose();
    if (UniversalReload!=None) UniversalReload.ClearPose();
    if (HoloSight!=None) HoloSight.HideAll();
    if (ScopeLens!=None) ScopeLens.UnbindCurrent();
    if (DoorControl!=None) DoorControl.ResetGrab();
    if (HolsterProps!=None) HolsterProps.HideAll();
    if (LAW(Gun)!=None) Gun.bAimingRifle=False;
    // Keep VRMenu open across temporary headset-off tracking pauses (just hide visuals).
    if (VRMenu!=None && VRMenu.bOpen) VRMenu.SuspendVisuals();
    if (Flashlight!=None) Flashlight.SetLightActive(False);
    if (WeaponEffects!=None) WeaponEffects.ClearLight();
    RecoilPitchDeg=0.0; RecoilKickM=0.0; RecoilYawDeg=0.0; LastAmmoGun=None;
    bPistolSupportHeld=False; bSeatedCrouch=False;
    if (bRigEditMode) { bRigEditMode=False; bReturnToMenuAfterRigEdit=False; PublishLiveSettings(); }
    bTempleHover=False;
    bVoicePttNearChin=False;
    bVoicePttTransmitting=False;
    if (PC!=None) { PC.bDuck=0; PC.bVoiceTalk=0; }
    if (Trader!=None) Trader.CloseShop();
    if (GrenadeControl!=None) GrenadeControl.ResetInput();
    ResetSupport();
    bManualArmed=False; bManualPrevious=False; bUseArmed=False; bUsePrevious=False;
    if (ManualReload!=None) ManualReload.Suspend();
    for (I=0;I<InventoryCount;I++) if (KFVRTrackedWelder(InventoryWeapons[I])!=None) KFVRTrackedWelder(InventoryWeapons[I]).ResetInput();
    for (I=0;I<InventoryCount;I++) if (KFVRTrackedSyringe(InventoryWeapons[I])!=None) KFVRTrackedSyringe(InventoryWeapons[I]).ResetInput();
    for (I=0;I<InventoryCount;I++) if (KFVRTrackedDualies(InventoryWeapons[I])!=None) KFVRTrackedDualies(InventoryWeapons[I]).ResetInput();
    if (KFVRTrackedKnife(Gun)!=None) KFVRTrackedKnife(Gun).ResetMotion();
    bReloadArmed=False; bReloadPrevious=False; bCycleArmed=False; bCyclePrevious=False;
    bFireModeArmed=False; bFireModePrevious=False;
    for (I=0;I<InventoryCount;I++) if (InventoryVisuals[I]!=None)
    {
        InventoryVisuals[I].bHidden=True;
        if (InventoryVisuals[I].MagazineGrip!=None) InventoryVisuals[I].MagazineGrip.bHidden=True;
    }
    bTracking=False; bTriggerArmed=False; bAltTriggerArmed=False; bGripArmed=False; bGripPrevious=False;
    bGenericAimActive=False; bGenericWantsFire=False; bGenericWantsAltFire=False;
    if (bFiring && Gun!=None) Gun.StopFire(0);
    if (bAltFiring && Gun!=None) Gun.StopFire(1);
    bFiring=False; bAltFiring=False;
    if (Visual!=None) Visual.bHidden=True;
    if (LeftHand!=None) { LeftHand.bHidden=True; LeftHand.HideForearm(); }
    if (RightHand!=None) { RightHand.bHidden=True; RightHand.HideForearm(); }
    if (StatusDisplay!=None) StatusDisplay.HideDisplay();
    if (WeaponWheel!=None) WeaponWheel.CloseWheel(False);
    if (VisorHUD!=None) VisorHUD.HideDisplay();
    if (HintTooltip!=None) HintTooltip.HideDisplay();
    CycleHoldTime=0.0; bCycleWheelOpened=False;
    if (DamageIndicator!=None) DamageIndicator.HideDisplay();
    if (GenericDual!=None) GenericDual.HideVisual();
    if (DualMelee!=None) DualMelee.ResetAll();
    if (UniversalReload!=None) UniversalReload.ClearPose();
    GenericReloadGun=None; bHoldingGenericMag=False;
    if (AmmoSupply!=None) AmmoSupply.HideDisplay();
    if (HoloSight!=None) HoloSight.HideAll();
    if (ScopeLens!=None) ScopeLens.UnbindCurrent();
    if (HolsterProps!=None) HolsterProps.HideAll();
}
// A guided seat may remain gripped until release even after Held becomes zero.
// Require a real held/inserted identity; guide flags alone cannot create a grasp.
function bool MagazineHandActive()
{
    return ManualReload!=None && ManualReload.Gun==Gun
        && (ManualReload.HeldMagazine>0 || (ManualReload.InsertedMagazine>0
            && (ManualReload.bMagazinePullHeld || ManualReload.bMagazineGuided)));
}
function int HandGripRole(bool Left)
{
    local bool bIsOffhand;
    bIsOffhand=(Left!=bCfgLeftHanded);
    if (bIsOffhand && OffhandTools!=None && OffhandTools.IsHolding())
    {
        if (OffhandTools.HeldTool == 1) return 1; // Pistol-grip trigger hold for offhand Med Syringe!
        return 2;
    }
    if (bHolstered || Gun==None) return 0;
    if (!bIsOffhand)
    {
        if (KFMeleeGun(Gun)!=None || Gun.Class==class'Frag') return 2;
        return 1;
    }
    if (Dualies(Gun)!=None) return 1;
    if (DualMelee!=None && (DualMelee.bTwoHandedMelee || DualMelee.bDualActive)) return 2;
    if (bSupportHeld || bPistolSupportHeld) return 3;
    if (bHoldingGenericMag) return 3;
    if (ChamberReload!=None && ChamberReload.Gun==Gun && ChamberReload.ReservesOffhand()) return 3;
    if (UniversalReload!=None && UniversalReload.Gun==Gun && (UniversalReload.bHoldingMag || UniversalReload.bPullingSeatedMag || UniversalReload.bActionHeld)) return 3;
    if (MagazineHandActive() || (ManualReload!=None && ManualReload.Gun==Gun && ManualReload.bSlideHeld)) return 3;
    return 0;
}
// Load the presentation while the private match starts, before XR requests its
// first pair. The actors stay hidden until fresh controller input is delivered.
function EnsureHandVisuals()
{
    if (PC == None || PC.Pawn == None) return;
    if (LeftHand==None && !bLeftHandFailed)
    {
        LeftHand=Spawn(class'KFVRHandVisual',self);
        if (LeftHand!=None && !LeftHand.InitializeHand(HandSource,True)) { LeftHand.Destroy(); LeftHand=None; bLeftHandFailed=True; }
    }
    if (RightHand==None && !bRightHandFailed)
    {
        RightHand=Spawn(class'KFVRHandVisual',self);
        if (RightHand!=None && !RightHand.InitializeHand(HandSource,False)) { RightHand.Destroy(); RightHand=None; bRightHandFailed=True; }
    }
    if (!bTracking)
    {
        if (LeftHand!=None) LeftHand.bHidden=True;
        if (RightHand!=None) RightHand.bHidden=True;
    }
}
// Pose hands after weapon support/recoil, switching and mechanical controls.
// This avoids displaying the previous weapon frame or a stale grasp role.
function Tick(float Delta)
{
    if (!bVisualPolishApplied && (bChurchHubMode || (PC != None && PC.Pawn != None)))
        ApplyVisualPolishSetting();
    UpdateRig(Delta);
    UpdateAmmoSupply();
    // Also synchronize hides after tracking loss, switching or rig release.
    if (LeftHand!=None) { LeftHand.bActionAttached=False; LeftHand.bBarrelCradlePose=False; LeftHand.bMKb42LowCradle=False; LeftHand.PalmSlideOffset=vect(0,0,0); }
    if (RightHand!=None) { RightHand.bActionAttached=False; RightHand.bBarrelCradlePose=False; RightHand.bMKb42LowCradle=False; RightHand.PalmSlideOffset=vect(0,0,0); }
    if (bTracking)
    {
        if (PC != None && PC.Pawn != None && PC.Pawn.Health > 0 && (Tracking.Flags & 0x40000) == 0)
        {
            UpdateHands();
            // Run Local Full-Body IK BEFORE StatusDisplay so:
            //  1) Duplicate 1P hands + forearms are hidden cleanly on the very same frame!
            //  2) StatusDisplay locks the SINGLE Wrist PDA 0-frame 1:1 onto the 3P character's actual wrist!
            PublishMultiplayerBodyPose(Delta);
            if (bCfgFullBodyIK && LocalFullBody != None && LocalFullBody.bLocalFullBodyActive)
            {
                if (LeftHand != None) { LeftHand.bHidden = True; LeftHand.HideForearm(); }
                if (RightHand != None) { RightHand.bHidden = True; RightHand.HideForearm(); }
            }
            if (StatusDisplay!=None && (Trader==None || !Trader.bOpen))
                StatusDisplay.UpdateDisplay();
        }
        else if (VRMenu != None && VRMenu.bOpen && DetectMatchEndState() != 0)
        {
            // End-of-Match popup / Next Map Vote while dead or on Boss Victory cam:
            // pose empty VR hands so the player sees their laser hand cleanly!
            EnsureHandVisuals();
            if (LeftHand != None)
            {
                LeftHand.bHidden = (Tracking.Flags & 1) == 0;
                if (LeftHand.bHidden) LeftHand.HideForearm();
                else LeftHand.PoseHand(Tracking.LeftPosition, Tracking.LeftRotation, Tracking.UnitsPerMetre, Tracking.LeftThumb, Tracking.LeftIndex, Tracking.LeftCurl, 0, None, True);
            }
            if (RightHand != None)
            {
                RightHand.bHidden = (Tracking.Flags & 2) == 0;
                if (RightHand.bHidden) RightHand.HideForearm();
                else RightHand.PoseHand(Tracking.RightPosition, Tracking.RightRotation, Tracking.UnitsPerMetre, Tracking.RightThumb, Tracking.RightIndex, Tracking.RightCurl, 0, None, False);
            }
        }
    }
    PresentationSerial=Tracking.Serial;
}
function PublishMultiplayerBodyPose(float Delta)
{
    local byte PoseFlags;
    local vector LeftPos, RightPos;
    local rotator LeftRot, RightRot, HeadRot;
    local float LT, LI, LG, RT, RI, RG;
    local int LRole, RRole, FingerPack;
    local bool bLAct, bLCradle, bRAct, bRCradle;
    if (BodyReplica==None || PC==None || PC.Pawn==None || PC.Pawn.Health<=0) return;
    if ((Tracking.Flags & 1)!=0) PoseFlags = PoseFlags | 1;
    if ((Tracking.Flags & 2)!=0) PoseFlags = PoseFlags | 2;
    if ((Tracking.Flags & 64)!=0) PoseFlags = PoseFlags | 4;
    if (bCfgLeftHanded) PoseFlags = PoseFlags | 8;
    if (bHolstered) PoseFlags = PoseFlags | 16;
    if (bSupportHeld || bPistolSupportHeld || (DualMelee != None && DualMelee.bTwoHandedMelee))
        PoseFlags = PoseFlags | 32;
    if (PC.Pawn.bIsCrouched || bSeatedCrouch || (Tracking.Flags & 1024) != 0)
        PoseFlags = PoseFlags | 64;

    LeftPos=Tracking.LeftPosition; LeftRot=Tracking.LeftRotation;
    RightPos=Tracking.RightPosition; RightRot=Tracking.RightRotation;
    LT=Tracking.LeftThumb; LI=Tracking.LeftIndex; LG=Tracking.LeftCurl;
    RT=Tracking.RightThumb; RI=Tracking.RightIndex; RG=Tracking.RightCurl;
    if (LeftHand!=None)
    {
        if (!LeftHand.bHidden && VSize(LeftHand.PalmWorld)>1.0)
        { LeftPos=LeftHand.PalmWorld; LeftRot=LeftHand.Rotation; }
        LT=LeftHand.ThumbCurl; LI=LeftHand.IndexCurl; LG=LeftHand.GripCurl;
        LRole=LeftHand.GripRole; bLAct=LeftHand.bActionAttached; bLCradle=LeftHand.bBarrelCradlePose;
    }
    if (RightHand!=None)
    {
        if (!RightHand.bHidden && VSize(RightHand.PalmWorld)>1.0)
        { RightPos=RightHand.PalmWorld; RightRot=RightHand.Rotation; }
        RT=RightHand.ThumbCurl; RI=RightHand.IndexCurl; RG=RightHand.GripCurl;
        RRole=RightHand.GripRole; bRAct=RightHand.bActionAttached; bRCradle=RightHand.bBarrelCradlePose;
    }
    FingerPack = class'KFVRBodyIKMath'.static.PackHandFingers(LT, LI, LG, LRole, bLAct, bLCradle, RT, RI, RG, RRole, bRAct, bRCradle);
    HeadRot=Tracking.HeadRotation;
    if (LocalFullBody == None && bCfgFullBodyIK)
        LocalFullBody = Spawn(class'KFVRLocalFullBody', self);
    if (LocalFullBody != None)
    {
        LocalFullBody.ApplyLocalFullBodyPose(bCfgFullBodyIK, PoseFlags, GetTorsoRotation().Yaw, LeftPos, LeftRot, RightPos, RightRot, self);
        BodyReplica.bLocalFullBodyActive = LocalFullBody.bLocalFullBodyActive;
    }
    else
    {
        BodyReplica.bLocalFullBodyActive = False;
    }
    BodyReplica.SubmitLocalPose(Delta, PoseFlags, PC.Pawn.Location, GetTorsoRotation().Yaw,
        Tracking.HeadPosition, HeadRot, LeftPos, LeftRot, RightPos, RightRot, FingerPack);
    if ((FbtActiveFlags & 7) != 0)
        BodyReplica.SubmitLocalFbtPose(Delta, FbtActiveFlags, PC.Pawn.Location, GetTorsoRotation().Yaw,
            FbtWaistWorld, FbtWaistRot, FbtLFootWorld, FbtLFootRot, FbtRFootWorld, FbtRFootRot);
    else
        BodyReplica.ClearLocalFbtPose();
}

// Compute converged server-side aim & eye height from a 6DoF VR barrel on remote NM_Client
// so stock server traces/projectiles hit the exact point your VR iron sights aim at!
function ComputeRemoteServerAim(vector ShotMuzzle, rotator ShotRot, out rotator OutAim, out float OutEyeZ)
{
    local vector TraceEnd, HitLoc, HitNorm, TargetPt;
    local Actor HitAct;
    if (PC == None || PC.Pawn == None)
    {
        OutAim = ShotRot;
        OutEyeZ = 32.0;
        return;
    }
    OutEyeZ = FClamp(ShotMuzzle.Z - PC.Pawn.Location.Z, -18.0, 56.0);
    TraceEnd = ShotMuzzle + vector(ShotRot) * 4000.0;
    HitAct = PC.Pawn.Trace(HitLoc, HitNorm, TraceEnd, ShotMuzzle, True);
    if (HitAct != None && VSize(HitLoc - ShotMuzzle) > 28.0)
        TargetPt = HitLoc;
    else
        TargetPt = TraceEnd;
    OutAim = class'KFVRBodyIKMath'.static.ComputeConvergedAim(PC.Pawn.Location, OutEyeZ, ShotMuzzle, ShotRot, TargetPt);
}
static function int DefaultSlotFor(KFWeapon W)
{
    if (W==None) return 2;
    if (W.Class==class'Frag') return 6;
    // Starter 9mm & Dual 9mm ALWAYS sit on the dominant/right hip holster (Slot 0) so
    // bought secondary pistols (Deagle, MK23, .44 Magnum -> Slot 1 left hip) never overlap!
    if (W.Class==class'Single' || KFVRTrackedSingle(W)!=None || W.Class==class'Dualies' || KFVRTrackedDualies(W)!=None) return 0;
    if (W.InventoryGroup==1) return 3;
    if (W.InventoryGroup==2) return 1;
    if (W.InventoryGroup==3 || W.InventoryGroup==4) return 2;
    if (W.InventoryGroup==5) return 5;
    return 2;
}
function SyncClientInventory()
{
    local Inventory Inv;
    local KFWeapon W;
    if (Level.NetMode!=NM_Client || PC==None || PC.Pawn==None) return;
    for (Inv=PC.Pawn.Inventory; Inv!=None; Inv=Inv.Inventory)
    {
        W=KFWeapon(Inv);
        if (W!=None && !IsUnarmedDummyWeapon(W)) RegisterWeapon(W, DefaultSlotFor(W));
    }
}
// Always show a visible 3D ammo pouch on the chest rig (Slot 7) whenever holding any
// reloadable firearm with spare ammo (shotguns, lever action, rifles, pistols, duals)
// or in Rig Edit Mode so players always know exactly where to reach for ammo!
function UpdateAmmoSupply()
{
    local vector SupplyLoc;
    local bool bShowPouch, bPullingMag;
    if (!bTracking || (Tracking.Flags & 3)!=3 || (Trader!=None && Trader.bOpen) || IsModalMenuOpen())
    { if (AmmoSupply!=None) AmmoSupply.HideDisplay(); return; }

    bShowPouch=False;
    bPullingMag=False;
    SupplyLoc=ChestAmmoPosition();

    if (bRigEditMode)
    {
        // During 3D Mannequin Rig Edit Mode, KFVRHolsterProps renders the ammo pouch directly on the mannequin!
        bShowPouch=False;
    }
    else if (!bHolstered && Gun!=None && Visual!=None && !Visual.bHidden)
    {
        if (ManualReload!=None && ManualReload.Gun==Gun && ManualReload.Ammo!=None)
        {
            if (!ManualReload.bSlideHeld && (ManualReload.Ammo.SupplyRounds()>0 || ManualReload.Ammo.Held>0))
            {
                bShowPouch=True;
                bPullingMag=(ManualReload.Ammo.Held>0);
                SupplyLoc=ManualReload.CurrentSupplyLocation();
            }
        }
        else if (ChamberReload!=None && ChamberReload.Gun==Gun)
        {
            if (ChamberReload.ReserveRounds()>0 || ChamberReload.bHoldingRound)
            {
                bShowPouch=True;
                bPullingMag=ChamberReload.bHoldingRound;
            }
        }
        else if (UniversalReload!=None && UniversalReload.Gun==Gun)
        {
            if (!UniversalReload.bActionHeld && (UniversalReload.ReserveRounds()>0 || UniversalReload.bHoldingMag))
            {
                bShowPouch=True;
                bPullingMag=UniversalReload.bHoldingMag;
            }
        }
        else if (KFMeleeGun(Gun)==None && Gun.Class!=class'Frag' && Syringe(Gun)==None && Welder(Gun)==None
            && Gun.MagCapacity>0 && (Gun.AmmoAmount(0)>Gun.MagAmmoRemaining || bHoldingGenericMag))
        {
            bShowPouch=True;
            bPullingMag=bHoldingGenericMag;
        }
    }

    if (!bShowPouch)
    { if (AmmoSupply!=None) AmmoSupply.HideDisplay(); return; }

    if (AmmoSupply==None && !bAmmoSupplyFailed)
    {
        AmmoSupply=Spawn(class'KFVRAmmoSupplyVisual',self);
        if (AmmoSupply==None) bAmmoSupplyFailed=True;
        else if (!AmmoSupply.Initialize()) { AmmoSupply.Destroy(); AmmoSupply=None; bAmmoSupplyFailed=True; }
    }
    if (AmmoSupply!=None)
    {
        AmmoSupply.SetPullTranslucent(bPullingMag);
        AmmoSupply.PoseAt(SupplyLoc,GetTorsoRotation(),Tracking.UnitsPerMetre);
    }
}
function UpdateHands()
{
    local KFVRWeaponVisual LeftGrasp,RightGrasp;
    local int LeftRole,RightRole;
    local vector LeftPosition,RightPosition,GX,GY,GZ,SX,SY,SZ;
    local rotator LeftRotation,RightRotation;
    local bool GuidedMagazine,bOffhandHoldingTool;
    local coords PalmC;
    LeftPosition=Tracking.LeftPosition; LeftRotation=Tracking.LeftRotation;
    RightPosition=Tracking.RightPosition; RightRotation=Tracking.RightRotation;
    bOffhandHoldingTool=(OffhandTools!=None && OffhandTools.IsHolding());
    if (Gun!=None && Visual!=None && !Visual.bHidden && !bHolstered && (PC==None || PC.Pawn==None || !IsUnarmedDummyWeapon(PC.Pawn.Weapon))
        && (Trader==None || !Trader.bOpen) && !IsModalMenuOpen())
    {
        if (!bCfgLeftHanded || Dualies(Gun)!=None)
        {
            RightGrasp=Visual;
            // The grenade toss is authored in the opposite hand; retain its
            // provisional right-hand grasp until a matching profile is available.
            if (Gun.Class==class'Frag') RightGrasp=None;
            // When dominant melee shaft is slid away from default grip, translate the sculpted
            // Tripwire axe/sword fist back onto the player's actual dominant hand position!
            if (!bCfgLeftHanded && RightHand!=None && DualMelee!=None && Visual!=None && Visual.bMeleeCalibrated
                && class'KFVRPhysicalMelee'.static.IsPhysicalSwingWeapon(Gun)
                && Abs(DualMelee.DomGripAlong - Visual.MeleeDefaultGrip) > 0.5)
            {
                RightHand.PalmSlideOffset = (Visual.MeleeShaftAxis >> Visual.Rotation)
                    * ((DualMelee.DomGripAlong - Visual.MeleeDefaultGrip) * Visual.DrawScale);
            }
        }
        if (KFVRTrackedDualies(Gun)!=None) LeftGrasp=KFVRTrackedDualies(Gun).LeftVisual;
        else if (Dualies(Gun)!=None && GenericDual!=None && GenericDual.Gun==Gun) LeftGrasp=GenericDual.LeftVisual;
        else if (!bOffhandHoldingTool && DualMelee!=None && DualMelee.bTwoHandedMelee && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            if (!bCfgLeftHanded && LeftHand!=None)
            {
                LeftHand.bActionAttached = True;
                LeftHand.ActionPalmTarget = DualMelee.TwoHandOffhandWorldPos;
                if (LeftHand.bNativeHandMesh)
                    LeftHand.ActionPalmTarget -= vector(DualMelee.TwoHandOffhandWorldRot) * (0.045 * Tracking.UnitsPerMetre);
                LeftHand.ActionPalmRotation = DualMelee.TwoHandOffhandWorldRot;
            }
            else if (bCfgLeftHanded && RightHand!=None)
            {
                RightHand.bActionAttached = True;
                RightHand.ActionPalmTarget = DualMelee.TwoHandOffhandWorldPos;
                if (RightHand.bNativeHandMesh)
                    RightHand.ActionPalmTarget -= vector(DualMelee.TwoHandOffhandWorldRot) * (0.045 * Tracking.UnitsPerMetre);
                RightHand.ActionPalmRotation = DualMelee.TwoHandOffhandWorldRot;
            }
        }
        else if (!bOffhandHoldingTool && DualMelee!=None && DualMelee.bDualActive && (Tracking.Flags & 3)==3)
        {
            // Keep offhand glove cleanly aligned with the dual-wielded melee weapon handle!
            if (!bCfgLeftHanded) LeftRotation = DualMelee.LastOffhandAimRot;
            else RightRotation = DualMelee.LastOffhandAimRot;
        }
        else if (!bOffhandHoldingTool && MagazineHandActive() && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            LeftGrasp=Visual.MagazineGrip;
            GuidedMagazine=ManualReload.bMagazineGuided;
            if (GuidedMagazine)
            { LeftPosition=ManualReload.MagazinePalmWorld; LeftRotation=ManualReload.MagazinePalmRotation; }
        }
        else if (!bOffhandHoldingTool && !bCfgLeftHanded && UniversalReload!=None && UniversalReload.Gun==Gun
            && UniversalReload.bHoldingMag && !UniversalReload.bBoltActionSingle
            && Visual!=None && !Visual.bHidden && Visual.MagazineGrip!=None
            && Visual.MagazineGrip.bCalibrated && Visual.MagazineGrip.bGenericMagazine && (Tracking.Flags & 3)==3)
        {
            // Tripwire's sculpted 16-bone magazine grasp in Magazine-Rest space (1:1 with SCAR:
            // magazine stays upright with controller while fingers wrap drum/banana/stick/box mag!).
            LeftGrasp=Visual.MagazineGrip;
        }
        else if (!bOffhandHoldingTool && !bCfgLeftHanded && UniversalReload!=None && UniversalReload.Gun==Gun
            && UniversalReload.bPullingSeatedMag && UniversalReload.bMagPullPalmValid
            && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            // Immediately latch the offhand onto the seated magazine (MKb42, AK47, etc.) BEFORE pulling out!
            if (Visual.MagazineGrip!=None && Visual.MagazineGrip.bCalibrated && Visual.MagazineGrip.bGenericMagazine)
            {
                Visual.MagazineGrip.PoseAtSeatedMag(Visual.GenMagRest(),Visual.Rotation,Tracking.UnitsPerMetre);
                LeftGrasp=Visual.MagazineGrip;
            }
            else if (LeftHand!=None)
            {
                LeftHand.bActionAttached=True;
                LeftHand.ActionPalmTarget=UniversalReload.MagPullPalmWorld;
                LeftHand.ActionPalmRotation=UniversalReload.MagPullPalmRotation;
            }
        }
        else if (!bOffhandHoldingTool && !bCfgLeftHanded && bSupportHeld && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            if (LeftHand!=None && bFixedHandguardHold && UsesDiscreteMagwellAndHandguard(Gun))
            {
                // Single fixed carbine ribbed-handguard wrap (verified against M4_Trip & MKB42 UKX meshes):
                // Palm sits flush along bottom-left of the cylindrical ribbed handguard, fingers wrap cleanly
                // around the underside & right ribs, thumb runs forward along the upper-left rail, and wrist/forearm
                // clear the magazine with zero clipping or AK under-cradle droop.
                LeftHand.bActionAttached = True;
                LeftHand.bBarrelCradlePose = True;
                GetAxes(Visual.Rotation, GX, GY, GZ);
                if (Gun.IsA('MKb42AssaultRifle'))
                {
                    // 3D-verified MKb42-ONLY low under-handguard cradle: keeps thumb & fingers
                    // completely below the barrel/heat-shield so iron sights stay 100% unobstructed!
                    LeftHand.bMKb42LowCradle = True;
                    SX = Normal(GX * 0.68 + GY * 0.72 + GZ * 0.10);
                    SY = Normal(-GX * 0.10 - GY * 0.06 + GZ * 0.99);
                    SY = Normal(SY - SX * (SY dot SX));
                    SZ = Normal(SX cross SY);
                    LeftHand.ActionPalmTarget = Visual.Location
                        + GX * ((Visual.PalmLocal.X + FixedHandguardAlongM(Gun) * Visual.ModelUnitsPerMetre) * Visual.DrawScale)
                        + GY * (Visual.TipLocal.Y * Visual.DrawScale - 0.014 * Tracking.UnitsPerMetre)
                        + GZ * (Visual.TipLocal.Z * Visual.DrawScale - 0.060 * Tracking.UnitsPerMetre);
                }
                else
                {
                    SX = Normal(GX * 0.56 + GY * 0.81 + GZ * 0.18);
                    SY = Normal(-GX * 0.18 - GY * 0.09 + GZ * 0.98);
                    SY = Normal(SY - SX * (SY dot SX));
                    SZ = Normal(SX cross SY);
                    LeftHand.ActionPalmTarget = Visual.Location
                        + GX * ((Visual.PalmLocal.X + FixedHandguardAlongM(Gun) * Visual.ModelUnitsPerMetre) * Visual.DrawScale)
                        + GY * (Visual.TipLocal.Y * Visual.DrawScale - 0.0167 * Tracking.UnitsPerMetre)
                        + GZ * (Visual.TipLocal.Z * Visual.DrawScale - 0.0222 * Tracking.UnitsPerMetre);
                }
                // Native KF1 hands have wrist origin ~4.5cm behind mid-palm; standalone gloves sit at mid-palm.
                if (LeftHand.bNativeHandMesh)
                    LeftHand.ActionPalmTarget -= SX * (0.045 * Tracking.UnitsPerMetre);
                LeftHand.ActionPalmRotation = OrthoRotation(SX, SY, SZ);
            }
            else
            {
                LeftGrasp=Visual;
                if (ChamberReload!=None && ChamberReload.Gun==Gun && class'KFVRChamberReload'.static.IsPumpAction(Gun) && ChamberReload.PumpSlide01>0.005 && LeftHand!=None)
                    LeftHand.PalmSlideOffset=-(vect(1,0,0)>>Visual.Rotation)*(ChamberReload.PumpSlide01*0.095*Tracking.UnitsPerMetre);
                else if (UniversalReload!=None && UniversalReload.Gun==Gun && UniversalReload.bPumpActionMag && UniversalReload.ActionTravel>0.005 && LeftHand!=None)
                    LeftHand.PalmSlideOffset=-(vect(1,0,0)>>Visual.Rotation)*(UniversalReload.ActionTravel*0.095*Tracking.UnitsPerMetre);
                else if (bUseGrabbedSupport && Abs(GrabbedBarrelSlideM)>0.005 && LeftHand!=None)
                    LeftHand.PalmSlideOffset=(vect(1,0,0)>>Visual.Rotation)*(GrabbedBarrelSlideM*Tracking.UnitsPerMetre);
            }
        }
        else if (!bOffhandHoldingTool && bCfgLeftHanded && bSupportHeld && RightHand!=None
            && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3
            && bFixedHandguardHold && UsesDiscreteMagwellAndHandguard(Gun))
        {
            // Left-handed mirrored single fixed carbine handguard wrap on RightHand
            RightHand.bActionAttached = True;
            RightHand.bBarrelCradlePose = True;
            GetAxes(Visual.Rotation, GX, GY, GZ);
            if (Gun.IsA('MKb42AssaultRifle'))
            {
                RightHand.bMKb42LowCradle = True;
                SX = Normal(GX * 0.68 - GY * 0.72 + GZ * 0.10);
                SY = Normal(GX * 0.10 - GY * 0.06 - GZ * 0.99);
                SY = Normal(SY - SX * (SY dot SX));
                SZ = Normal(SX cross SY);
                RightHand.ActionPalmTarget = Visual.Location
                    + GX * ((Visual.PalmLocal.X + FixedHandguardAlongM(Gun) * Visual.ModelUnitsPerMetre) * Visual.DrawScale)
                    + GY * (Visual.TipLocal.Y * Visual.DrawScale + 0.014 * Tracking.UnitsPerMetre)
                    + GZ * (Visual.TipLocal.Z * Visual.DrawScale - 0.060 * Tracking.UnitsPerMetre);
            }
            else
            {
                SX = Normal(GX * 0.56 - GY * 0.81 + GZ * 0.18);
                SY = Normal(GX * 0.18 - GY * 0.09 - GZ * 0.98);
                SY = Normal(SY - SX * (SY dot SX));
                SZ = Normal(SX cross SY);
                RightHand.ActionPalmTarget = Visual.Location
                    + GX * ((Visual.PalmLocal.X + FixedHandguardAlongM(Gun) * Visual.ModelUnitsPerMetre) * Visual.DrawScale)
                    + GY * (Visual.TipLocal.Y * Visual.DrawScale + 0.0167 * Tracking.UnitsPerMetre)
                    + GZ * (Visual.TipLocal.Z * Visual.DrawScale - 0.0222 * Tracking.UnitsPerMetre);
            }
            if (RightHand.bNativeHandMesh)
                RightHand.ActionPalmTarget -= SX * (0.045 * Tracking.UnitsPerMetre);
            RightHand.ActionPalmRotation = OrthoRotation(SX, SY, SZ);
        }
        else if (!bOffhandHoldingTool && bPistolSupportHeld && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            if (!bCfgLeftHanded && Visual.bPistolLeftGripValid)
            {
                // Snap directly to Tripwire's authored two-handed Weaver pistol support pose!
                LeftGrasp=Visual;
            }
            else
            {
                // Clean cup-and-saucer fallback aligned to the dominant palm frame (never flat AimRotation).
                if (!bCfgLeftHanded && Visual.bRightPalmPose)
                {
                    PalmC=Visual.GripBone(16);
                    GX=PalmC.XAxis>>Visual.Rotation;
                    GY=-(PalmC.YAxis>>Visual.Rotation);
                    GZ=-(PalmC.ZAxis>>Visual.Rotation);
                    LeftPosition=Visual.Location+((PalmC.Origin*Visual.DrawScale)>>Visual.Rotation)
                        +(GX*0.012-GY*0.022-GZ*0.018)*Tracking.UnitsPerMetre;
                    SX=Normal(GX*0.92-GY*0.32-GZ*0.22);
                    SY=Normal(GY-SX*(GY dot SX));
                    SZ=Normal(SX cross SY);
                    LeftRotation=OrthoRotation(SX,SY,SZ);
                }
                else
                {
                    GetAxes(AimRotation,GX,GY,GZ);
                    if (bCfgLeftHanded)
                    {
                        RightPosition=LeftPosition+(GX*0.010+GY*0.022-GZ*0.020)*Tracking.UnitsPerMetre;
                        SX=Normal(GX*0.92+GY*0.32-GZ*0.22);
                        SY=Normal(GY-SX*(GY dot SX));
                        SZ=Normal(SX cross SY);
                        RightRotation=OrthoRotation(SX,SY,SZ);
                    }
                    else
                    {
                        LeftPosition=RightPosition+(GX*0.010-GY*0.022-GZ*0.020)*Tracking.UnitsPerMetre;
                        SX=Normal(GX*0.92-GY*0.32-GZ*0.22);
                        SY=Normal(GY-SX*(GY dot SX));
                        SZ=Normal(SX cross SY);
                        LeftRotation=OrthoRotation(SX,SY,SZ);
                    }
                }
            }
        }
        LeftRole=HandGripRole(True); RightRole=HandGripRole(False);
    }
    else if (bOffhandHoldingTool)
    {
        LeftRole=HandGripRole(True); RightRole=HandGripRole(False);
    }
    if (LeftHand!=None)
    {
        if (ManualReload!=None && ManualReload.bSlideHeld && !bHolstered && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            LeftHand.bActionAttached=True; LeftHand.ActionPalmTarget=ManualReload.ActionPalmWorld;
            LeftHand.ActionPalmRotation=ManualReload.ActionPalmRotation;
        }
        else if (!bCfgLeftHanded && UniversalReload!=None && UniversalReload.Gun==Gun && UniversalReload.bActionHeld && UniversalReload.bActionPalmValid
            && !bHolstered && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            LeftHand.bActionAttached=True; LeftHand.ActionPalmTarget=UniversalReload.ActionPalmWorld;
            LeftHand.ActionPalmRotation=UniversalReload.ActionPalmRotation;
        }
        LeftHand.bHidden=(Tracking.Flags & 1)==0;
        if (LeftHand.bHidden) LeftHand.HideForearm();
        if ((Tracking.Flags & 1)!=0)
        {
            LeftHand.PoseHand(LeftPosition,LeftRotation,Tracking.UnitsPerMetre,Tracking.LeftThumb,Tracking.LeftIndex,Tracking.LeftCurl,LeftRole,LeftGrasp,True);
            // The supplied pose may be on the magazine rail. Preserve actual
            // controller telemetry independently of its guided presentation.
            if (GuidedMagazine)
            {
                LeftHand.TrackedPalmPosition=Tracking.LeftPosition;
                LeftHand.ControllerPalmError=VSize(LeftHand.PalmWorld-Tracking.LeftPosition);
            }
        }
    }
    if (RightHand!=None)
    {
        if (bCfgLeftHanded && UniversalReload!=None && UniversalReload.Gun==Gun && UniversalReload.bActionHeld && UniversalReload.bActionPalmValid
            && !bHolstered && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            RightHand.bActionAttached=True; RightHand.ActionPalmTarget=UniversalReload.ActionPalmWorld;
            RightHand.ActionPalmRotation=UniversalReload.ActionPalmRotation;
        }
        else if (bCfgLeftHanded && UniversalReload!=None && UniversalReload.Gun==Gun && UniversalReload.bPullingSeatedMag && UniversalReload.bMagPullPalmValid
            && !bHolstered && Visual!=None && !Visual.bHidden && (Tracking.Flags & 3)==3)
        {
            RightHand.bActionAttached=True; RightHand.ActionPalmTarget=UniversalReload.MagPullPalmWorld;
            RightHand.ActionPalmRotation=UniversalReload.MagPullPalmRotation;
        }
        RightHand.bHidden=(Tracking.Flags & 2)==0;
        if (RightHand.bHidden) RightHand.HideForearm();
        if ((Tracking.Flags & 2)!=0) RightHand.PoseHand(RightPosition,RightRotation,Tracking.UnitsPerMetre,Tracking.RightThumb,Tracking.RightIndex,Tracking.RightCurl,RightRole,RightGrasp,False);
    }
}
function bool IsSpecializedWeapon(KFWeapon W)
{
    if (W==None) return False;
    return W.Class==class'Frag'
        || KFVRTrackedSingle(W)!=None || KFVRTrackedDeagle(W)!=None || KFVRTrackedMK23(W)!=None
        || KFVRTrackedBullpup(W)!=None || KFVRTrackedSCAR(W)!=None || KFVRTrackedDualies(W)!=None
        || KFVRTrackedKnife(W)!=None || KFVRTrackedSyringe(W)!=None || KFVRTrackedWelder(W)!=None;
}
function NotifyShotFired(KFWeapon W, vector MuzzlePos, rotator ShotRot, optional float KickScale, optional bool bOffhand)
{
    local KFVRWeaponVisual Vis;
    local float Scale, Damp, HapticAmp;
    local int HapticMs;
    if (W==None || PC==None) return;
    if (WeaponEffects==None && Level.NetMode!=NM_DedicatedServer)
        WeaponEffects=Spawn(class'KFVRWeaponEffects',self);
    Vis=Visual;
    if (bOffhand && KFVRTrackedDualies(W)!=None) Vis=KFVRTrackedDualies(W).LeftVisual;
    else if (bOffhand && Dualies(W)!=None && GenericDual!=None && GenericDual.Gun==W) Vis=GenericDual.LeftVisual;
    if (WeaponEffects!=None)
        WeaponEffects.FireShot(W, Vis, MuzzlePos, ShotRot, Tracking.UnitsPerMetre, PC.Pawn, bOffhand);
    if (Vis!=None) Vis.TriggerFireBlowback();
    Scale=KickScale;
    if (Scale<=0.0) Scale=class'KFVRWeaponEffects'.static.RecoilScaleFor(W);
    if (bOffhand && KFVRTrackedDualies(W)!=None)
    {
        KFVRTrackedDualies(W).AddOffhandKick(Scale);
        return;
    }
    if (bOffhand && Dualies(W)!=None && GenericDual!=None && GenericDual.Gun==W)
    {
        GenericDual.AddOffhandKick(Scale);
        return;
    }
    Damp=1.0;
    if (bSupportHeld || bPistolSupportHeld) Damp=0.48;
    RecoilPitchDeg=FMin(RecoilPitchDeg+7.5*Scale*Damp, 24.0);
    RecoilKickM=FMin(RecoilKickM+0.026*Scale*Damp, 0.085);
    RecoilYawDeg=FClamp(RecoilYawDeg+(FRand()-0.5)*2.2*Scale*Damp, -5.0, 5.0);
    Recoil=FMax(Recoil, FMin(RecoilKickM, 0.05));
    // Specialized fire modes pulse directly in DoFireEffect; deliver per-shot haptics for all generic weapons here.
    if (!IsSpecializedWeapon(W))
    {
        if (W.IsA('FlameThrower'))
        {
            if (Level.TimeSeconds>=NextFlameHapticTime)
            {
                NextFlameHapticTime=Level.TimeSeconds+0.09;
                if (bCfgLeftHanded) PulseLeft(0.24, 24);
                else PulseRight(0.24, 24);
            }
        }
        else
        {
            HapticAmp=FClamp(0.42*Scale, 0.35, 0.92);
            HapticMs=Clamp(int(34.0*Scale), 26, 68);
            if (bCfgLeftHanded)
            {
                PulseLeft(HapticAmp, HapticMs);
                if (bSupportHeld || bPistolSupportHeld) PulseRight(HapticAmp*0.55, HapticMs-6);
            }
            else
            {
                PulseRight(HapticAmp, HapticMs);
                if (bSupportHeld || bPistolSupportHeld) PulseLeft(HapticAmp*0.55, HapticMs-6);
            }
        }
    }
}
function UpdateGenericShotWatcher()
{
    local int CurMag, CurTotal, CurAlt;
    local bool bPrimaryFired, bAltFired;
    if (Gun==None || bHolstered || IsSpecializedWeapon(Gun) || KFMeleeGun(Gun)!=None || Dualies(Gun)!=None || GenericReloadGun!=None)
    {
        LastAmmoGun=None;
        return;
    }
    CurMag=Gun.MagAmmoRemaining;
    CurTotal=Gun.AmmoAmount(0);
    CurAlt=Gun.AmmoAmount(1);
    if (Gun!=LastAmmoGun)
    {
        LastAmmoGun=Gun;
        LastMagAmmo=CurMag;
        LastTotalAmmo=CurTotal;
        LastAltTotalAmmo=CurAlt;
        return;
    }
    // Require REAL reserve/total ammo consumption (CurTotal < LastTotalAmmo) so physically ejecting
    // a magazine (which drops MagAmmoRemaining without consuming total ammo) NEVER fakes a gunshot!
    bPrimaryFired=!Gun.bIsReloading && (CurTotal<LastTotalAmmo) && ((CurMag<LastMagAmmo) || (Gun.MagCapacity<=1));
    bAltFired=!Gun.bIsReloading && (CurAlt<LastAltTotalAmmo);
    if (bPrimaryFired)
        NotifyShotFired(Gun, MuzzleLocation, AimRotation, 0.0, False);
    else if (bAltFired)
        NotifyShotFired(Gun, MuzzleLocation, AimRotation, 0.85, False);
    LastMagAmmo=CurMag;
    LastTotalAmmo=CurTotal;
    LastAltTotalAmmo=CurAlt;
}
// Weapons that support fire-rate / choke / laser toggle on Dominant Stick Click (Right Stick Click).
static function bool CanToggleFireMode(KFWeapon W)
{
    if (W == None) return False;
    if (W.IsA('M4203AssaultRifle') || W.IsA('SPAutoShotgun')) return False;
    return W.IsA('SCARMK17AssaultRifle') || W.IsA('Bullpup') || W.IsA('AK47AssaultRifle')
        || W.IsA('M4AssaultRifle') || W.IsA('MKb42AssaultRifle') || W.IsA('FNFAL_ACOG_AssaultRifle')
        || W.IsA('ThompsonSMG') || W.IsA('MAC10MP') || W.IsA('AA12AutoShotgun')
        || W.IsA('KSGShotgun') || W.IsA('M14EBRBattleRifle');
}

// Left/Offhand trigger drives weapon alt-fire (M203 grenade, BoomStick both barrels,
// SeekerSix salvo, etc.) while 2-handing the weapon so offhand trigger stays 100% free
// for offhand grenades and med syringes. Medic Guns (bAllowOneHanded=True) also allow
// 1-handed healing darts whenever the offhand is not holding a utility/mag/door!
static function bool CanTriggerWeaponAltFire(bool bTwoHanded, bool bOffhandBusy, bool bHasRealAltFire, optional bool bAllowOneHanded)
{
    return (bTwoHanded || bAllowOneHanded) && !bOffhandBusy && bHasRealAltFire;
}

// Reliable Medic Gun healing dart trigger (works Solo, Listen Server, Crossplay NM_Client,
// AND vanilla MP servers without bWaitForRelease / bModeExclusive lockouts!).
function bool FireMedicGunDart(KFMedicGun MedGun)
{
    local WeaponFire AltFM, PrimaryFM;
    local rotator RemoteAim;
    local float RemoteEyeZ;
    if (MedGun == None || PC == None || PC.Pawn == None || MedGun.bIsReloading) return False;
    AltFM = MedGun.GetFireMode(1);
    if (AltFM == None) return False;
    if (MedGun.HealAmmoCharge < AltFM.AmmoPerFire)
    {
        if (bCfgLeftHanded) PulseLeft(0.14, 14); else PulseRight(0.14, 14);
        return False;
    }

    PrimaryFM = MedGun.GetFireMode(0);
    if (PrimaryFM != None && PrimaryFM.bIsFiring)
    {
        MedGun.ClientStopFire(0);
        if (Level.NetMode == NM_Client && BodyReplica != None)
            BodyReplica.ServerVRStopFire(MedGun, 0);
        bFiring = False;
    }

    MedGun.ClientState = WS_ReadyToFire;
    AltFM.bIsFiring = False;
    AltFM.bNowWaiting = False;
    if (Level.NetMode == NM_Client)
    {
        if (BodyReplica != None)
        {
            ComputeRemoteServerAim(MuzzleLocation, AimRotation, RemoteAim, RemoteEyeZ);
            BodyReplica.ServerVRMedicDart(MedGun, RemoteAim, RemoteEyeZ);
            LastRemoteAimSendTime = Level.TimeSeconds;
            MedGun.StartFire(1);
            MedGun.StopFire(1);
        }
        else
        {
            MedGun.ClientStartFire(1);
            MedGun.ClientStopFire(1);
        }
    }
    else
    {
        MedGun.StartFire(1);
        MedGun.StopFire(1);
    }
    PulseRight(0.42, 32);
    if (bSupportHeld || bPistolSupportHeld) PulseLeft(0.28, 20);
    return True;
}

// Held stock Syringe VR controller for Multiplayer (Listen Server & NM_Client where stock
// KFMod.Syringe is preserved for flatscreen crossplay compatibility).
// Supports both physical chest/arm jab self-heal AND Dominant Trigger team/self heal!
function UpdateStockSyringe(Syringe Syr)
{
    local vector X, Y, Z, UpperChest, LowerChest, HandPos, OffPos, StartPos, EndPos, HitLoc, HitNorm;
    local float Units, BestD, DOff, Potency;
    local bool bSelfNow, bWantSelf;
    local KFHumanPawn Mate, TargetHuman;
    local Pawn TargetPawn;
    local KFPlayerReplicationInfo KFPRI;
    local int Cost, BaseBoost, HealAmt, EffectiveHeal, MedicReward;
    local string HealeeName;
    local Sound Snd;

    if (Syr == None || PC == None || PC.Pawn == None || !DominantTracked() || bHolstered)
    {
        bStockSyrPrevContact = False;
        bStockSyrTrigArmed = False;
        bFiring = False;
        return;
    }

    Units = Tracking.UnitsPerMetre;
    GetAxes(GetTorsoRotation(), X, Y, Z);
    UpperChest = Tracking.HeadPosition + (X * 0.05 - Z * 0.30) * Units;
    LowerChest = Tracking.HeadPosition + (X * 0.05 - Z * 0.50) * Units;
    HandPos = DominantHandPosition();
    BestD = FMin(FMin(VSize(MuzzleLocation - UpperChest), VSize(HandPos - UpperChest)),
                 FMin(VSize(MuzzleLocation - LowerChest), VSize(HandPos - LowerChest))) / Units;
    if (OffhandTracked())
    {
        OffPos = OffhandPosition();
        DOff = FMin(VSize(MuzzleLocation - OffPos), VSize(HandPos - OffPos)) / Units;
        if (DOff < 0.22 && DOff < BestD) BestD = DOff;
    }
    bSelfNow = (BestD < 0.28);

    if (DominantTrigger() < 0.15) bStockSyrTrigArmed = True;

    TargetPawn = None;
    bWantSelf = False;

    // 1. Physical jab to own chest or forearm auto-heals when injured & charged
    if (bSelfNow && !bStockSyrPrevContact)
    {
        if (bCfgLeftHanded) PulseLeft(0.15, 12); else PulseRight(0.15, 12);
        if (Level.TimeSeconds >= NextStockSyrHealTime && PC.Pawn.Health > 0 && PC.Pawn.Health < PC.Pawn.HealthMax && Syr.AmmoAmount(0) >= 500)
        {
            TargetPawn = PC.Pawn;
            bWantSelf = True;
        }
    }
    bStockSyrPrevContact = bSelfNow;

    // 2. Dominant Trigger heals aimed injured teammate (<1.45 m) OR self-heals when hurt
    if (TargetPawn == None && bStockSyrTrigArmed && !IsUiPointerBlockingFire() && DominantTrigger() > 0.75)
    {
        bStockSyrTrigArmed = False;
        if (Level.TimeSeconds >= NextStockSyrHealTime)
        {
            StartPos = HandPos;
            EndPos = StartPos + vector(AimRotation) * (0.85 * Units);
            Mate = KFHumanPawn(PC.Pawn.Trace(HitLoc, HitNorm, EndPos, StartPos, True, vect(8, 8, 8)));
            if (Mate != None && Mate != PC.Pawn && Mate.Health > 0 && Mate.Health < Mate.HealthMax
                && Mate.bCanBeHealed && VSize(Mate.Location - PC.Pawn.Location) <= 155.0 && !bSelfNow)
            {
                if (Syr.AmmoAmount(0) >= 250) { TargetPawn = Mate; bWantSelf = False; }
                else { if (bCfgLeftHanded) PulseLeft(0.14, 14); else PulseRight(0.14, 14); }
            }
            else if (PC.Pawn.Health > 0 && PC.Pawn.Health < PC.Pawn.HealthMax)
            {
                if (Syr.AmmoAmount(0) >= 500) { TargetPawn = PC.Pawn; bWantSelf = True; }
                else { if (bCfgLeftHanded) PulseLeft(0.14, 14); else PulseRight(0.14, 14); }
            }
            else
            {
                if (bCfgLeftHanded) PulseLeft(0.10, 10); else PulseRight(0.10, 10);
            }
        }
    }

    if (TargetPawn == None) { bFiring = False; return; }

    if (bWantSelf) { Cost = 500; BaseBoost = Max(20, Syr.HealBoostAmount); }
    else { Cost = 250; BaseBoost = Max(Syr.HealBoostAmount, 50); }

    if (Level.NetMode == NM_Client)
    {
        if (BodyReplica != None)
        {
            BodyReplica.ServerVROffhandHeal(TargetPawn);
        }
        else if (bWantSelf)
        {
            Syr.ClientState = WS_ReadyToFire;
            Syr.ClientStartFire(1);
            Syr.ClientStopFire(1);
        }
        else
        {
            Syr.ServerAttemptHeal();
        }
    }
    else
    {
        if (!Syr.ConsumeAmmo(0, Cost)) { bFiring = False; return; }
        Potency = 1.0;
        KFPRI = KFPlayerReplicationInfo(PC.PlayerReplicationInfo);
        if (KFPRI != None && KFPRI.ClientVeteranSkill != None)
            Potency = KFPRI.ClientVeteranSkill.static.GetHealPotency(KFPRI);
        HealAmt = class'KFVROffhandTools'.static.ComputeOffhandHealAmount(BaseBoost, Potency);
        TargetHuman = KFHumanPawn(TargetPawn);
        EffectiveHeal = HealAmt;
        if (TargetHuman != None && (TargetHuman.Health + TargetHuman.healthToGive + EffectiveHeal) > TargetHuman.HealthMax)
            EffectiveHeal = Max(0, int(TargetHuman.HealthMax) - (TargetHuman.Health + int(TargetHuman.healthToGive)));
        TargetPawn.GiveHealth(HealAmt, TargetPawn.HealthMax);
        if (bWantSelf)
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
                MedicReward = int((FMin(float(EffectiveHeal), TargetPawn.HealthMax) / FMax(1.0, TargetPawn.HealthMax)) * 60.0);
                if (TargetHuman != None) KFPRI.ReceiveRewardForHealing(MedicReward, TargetHuman);
                else KFPRI.Score += Max(15, MedicReward);
            }
            if (TargetPawn.PlayerReplicationInfo != None && TargetPawn.PlayerReplicationInfo.PlayerName != "")
                HealeeName = TargetPawn.PlayerReplicationInfo.PlayerName;
            else
                HealeeName = TargetPawn.MenuName;
            Syr.ClientSuccessfulHeal(HealeeName);
        }
        Syr.NetUpdateTime = Level.TimeSeconds - 1.0;
    }

    if (bWantSelf) Snd = Sound(DynamicLoadObject("KF_InventorySnd.Injector_AltFire", class'Sound', True));
    else Snd = Sound(DynamicLoadObject("KF_InventorySnd.Injector_Fire", class'Sound', True));
    if (Snd != None) PC.Pawn.PlaySound(Snd, SLOT_Interact, 1.6, , 120.0);
    if (bCfgLeftHanded) PulseLeft(0.55, 48); else PulseRight(0.55, 48);
    NextStockSyrHealTime = Level.TimeSeconds + 0.90;
    bFiring = False;
}

// Held stock Welder VR controller for Multiplayer (Listen Server & NM_Client).
function UpdateStockWelder(Welder Weld)
{
    local int DesiredMode;
    local rotator RemoteAim;
    local float RemoteEyeZ;
    if (Weld == None || PC == None || PC.Pawn == None || !DominantTracked() || bHolstered)
    {
        if (bStockWeldFiring && Weld != None)
        {
            Weld.ClientStopFire(StockWeldMode);
            if (Level.NetMode == NM_Client && BodyReplica != None)
                BodyReplica.ServerVRStopFire(Weld, StockWeldMode);
        }
        bStockWeldFiring = False;
        bFiring = False;
        return;
    }
    if (DominantTrigger() < 0.15) bTriggerArmed = True;
    if (bTriggerArmed && !IsUiPointerBlockingFire() && DominantTrigger() > 0.75)
    {
        DesiredMode = 0;
        if (OffhandTracked() && OffhandTrigger() > 0.75) DesiredMode = 1;
        if (bStockWeldFiring && DesiredMode != StockWeldMode)
        {
            Weld.ClientStopFire(StockWeldMode);
            if (Level.NetMode == NM_Client && BodyReplica != None)
                BodyReplica.ServerVRStopFire(Weld, StockWeldMode);
            bStockWeldFiring = False;
        }
        if (!bStockWeldFiring)
        {
            StockWeldMode = DesiredMode;
            Weld.ClientState = WS_ReadyToFire;
            if (Level.NetMode == NM_Client)
            {
                if (BodyReplica != None)
                {
                    ComputeRemoteServerAim(MuzzleLocation, AimRotation, RemoteAim, RemoteEyeZ);
                    BodyReplica.ServerVRAimedFire(Weld, StockWeldMode, RemoteAim, RemoteEyeZ);
                    LastRemoteAimSendTime = Level.TimeSeconds;
                    bStockWeldFiring = Weld.StartFire(StockWeldMode);
                }
                else
                {
                    Weld.ClientStartFire(StockWeldMode);
                    bStockWeldFiring = (Weld.GetFireMode(StockWeldMode) != None && Weld.GetFireMode(StockWeldMode).bIsFiring);
                }
            }
            else
            {
                bStockWeldFiring = Weld.StartFire(StockWeldMode);
            }
        }
        else if (Level.NetMode == NM_Client && BodyReplica != None && (Level.TimeSeconds - LastRemoteAimSendTime) >= 0.045)
        {
            ComputeRemoteServerAim(MuzzleLocation, AimRotation, RemoteAim, RemoteEyeZ);
            BodyReplica.ServerSetVRAim(RemoteAim, RemoteEyeZ);
            LastRemoteAimSendTime = Level.TimeSeconds;
        }
        if (bStockWeldFiring) PulseRight(0.16, 15);
    }
    else if (bStockWeldFiring)
    {
        Weld.ClientStopFire(StockWeldMode);
        if (Level.NetMode == NM_Client && BodyReplica != None)
            BodyReplica.ServerVRStopFire(Weld, StockWeldMode);
        bStockWeldFiring = False;
    }
    bFiring = bStockWeldFiring;
}

function PollFireModeToggle()
{
    local bool StickClick;
    local Sound ClickSnd;
    local string ModeLabel;
    if (bCfgLeftHanded) StickClick = (Tracking.Flags & 2048) != 0;
    else StickClick = (Tracking.Flags & 4096) != 0;

    if (!StickClick) bFireModeArmed = True;
    if (bFireModeArmed && StickClick && !bFireModePrevious && !bHolstered && !bRigEditMode && Gun != None)
    {
        if (KFMedicGun(Gun) != None)
        {
            bFireModeArmed = False;
            FireMedicGunDart(KFMedicGun(Gun));
            bFireModePrevious = StickClick;
            return;
        }
        if (!CanToggleFireMode(Gun)) { bFireModePrevious = StickClick; return; }
        bFireModeArmed = False;
        if (M14EBRBattleRifle(Gun) != None)
        {
            M14EBRBattleRifle(Gun).ToggleLaser();
            if (M14EBRBattleRifle(Gun).bLaserActive) ModeLabel = "LASER: ON";
            else ModeLabel = "LASER: OFF";
            ShowWeaponFireModeToast(ModeLabel, 1.0);
        }
        else if (!Gun.IsFiring())
        {
            Gun.DoToggle();
            if (KSGShotgun(Gun) != None)
            {
                if (KSGShotgun(Gun).bWideSpread) ModeLabel = "WIDE CHOKE";
                else ModeLabel = "TIGHT CHOKE";
                ShowWeaponFireModeToast(ModeLabel, 1.0);
            }
            else if (Gun.GetFireMode(0) != None)
            {
                if (Gun.GetFireMode(0).bWaitForRelease) ModeLabel = "SEMI-AUTO";
                else ModeLabel = "FULL-AUTO";
                ShowWeaponFireModeToast(ModeLabel, 1.0);
            }
        }
        ClickSnd = Gun.ToggleSound;
        if (ClickSnd == None)
        {
            if (FlashlightClickSound == None)
                FlashlightClickSound = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
            ClickSnd = FlashlightClickSound;
        }
        if (ClickSnd != None && PC != None && PC.Pawn != None)
            PC.Pawn.PlaySound(ClickSnd, SLOT_Interact, 0.85, , 90.0);
        if (bCfgLeftHanded) PulseLeft(0.28, 18);
        else PulseRight(0.28, 18);
    }
    bFireModePrevious = StickClick;
}

// Full interactive VR rig loop when unarmed, carrying a Story objective item (Dummy_JoggingWeapon),
// or holding a custom weapon without a 1P skeletal mesh: keeps visible hands/forearms, Wrist PDA,
// Visor HUD, body holsters, Use/Objective interaction, Doors, Weapon Wheel, Offhand Tools, and Fist Punch live!
function UpdateUnarmedRig(float RealDelta)
{
    local int I, BestHolsterIdx;
    local bool GripDown, UseDown, CycleDown;

    ResetSupport();
    if (ManualReload != None) ManualReload.Suspend();
    if (ChamberReload != None) ChamberReload.ClearPose();
    if (UniversalReload != None) UniversalReload.ClearPose();
    if (DualMelee != None) DualMelee.ResetAll();
    if (GenericDual != None) GenericDual.HideVisual();
    if (WeaponEffects != None) WeaponEffects.ClearLight();
    if (HoloSight != None) HoloSight.HideAll();
    if (ScopeLens != None) ScopeLens.UnbindCurrent();
    RecoilPitchDeg = 0.0; RecoilKickM = 0.0; RecoilYawDeg = 0.0; LastAmmoGun = None;
    for (I = 0; I < InventoryCount; I++)
    {
        if (InventoryVisuals[I] != None)
        {
            InventoryVisuals[I].bHidden = True;
            if (InventoryVisuals[I].MagazineGrip != None) InventoryVisuals[I].MagazineGrip.bHidden = True;
            if (InventoryVisuals[I].VirtualActionProp != None) InventoryVisuals[I].VirtualActionProp.bHidden = True;
        }
    }
    if (bFiring && Gun != None) Gun.ClientStopFire(0);
    if (bAltFiring && Gun != None) Gun.ClientStopFire(1);
    bFiring = False; bAltFiring = False;

    if (StatusDisplay == None && !bStatusFailed)
    {
        StatusDisplay = Spawn(class'KFVRStatusDisplay', self);
        if (StatusDisplay == None) bStatusFailed = True;
        else if (!StatusDisplay.Initialize(self)) { StatusDisplay.Destroy(); StatusDisplay = None; bStatusFailed = True; }
    }
    if (EffectiveVisorSize() > 0)
    {
        if (VisorHUD == None && !bVisorHudFailed)
        {
            VisorHUD = Spawn(class'KFVRVisorHUD', self);
            if (VisorHUD == None) bVisorHudFailed = True;
            else if (!VisorHUD.Initialize(self)) { VisorHUD.Destroy(); VisorHUD = None; bVisorHudFailed = True; }
        }
        if (VisorHUD != None) VisorHUD.UpdateVisor(RealDelta);
    }
    else if (VisorHUD != None) VisorHUD.HideDisplay();

    UpdateSirenEffect(RealDelta);
    if (DamageIndicator != None) DamageIndicator.UpdateDisplay(RealDelta);

    if (DominantTracked())
    {
        GripDown = DominantGrip() > 0.7;
        if (!GripDown) bGripArmed = True;
        if (!bRigEditMode && !bCfgRigDisabled && InventoryCount > 0 && bGripArmed && GripDown && !bGripPrevious
            && (HolsterProps == None || !HolsterProps.IsHubRigEditorCapturingHand(bCfgLeftHanded)))
        {
            BestHolsterIdx = FindBestHolsterGrabIndex(DominantHandPosition());
            if (BestHolsterIdx >= 0) SelectInventoryWeapon(BestHolsterIdx);
        }
        bGripPrevious = GripDown;

        UseDown = (Tracking.Flags & WeaponWheelButtonMask(bCfgSwapSticks)) != 0;
        if (!UseDown) bUseArmed = True;
        if (Trader != None && Trader.bOpen) { bUsePrevious = UseDown; return; }
        if (UseDown)
        {
            if (bUseArmed && !bUsePrevious) { CycleHoldTime = 0.0; bCycleWheelOpened = False; }
            if (bUseArmed && InventoryCount >= 1 && !bRigEditMode)
            {
                CycleHoldTime += RealDelta;
                if (!bCycleWheelOpened && CycleHoldTime >= 0.16)
                {
                    if (WeaponWheel == None && !bWeaponWheelFailed)
                    {
                        WeaponWheel = Spawn(class'KFVRWeaponWheel', self);
                        if (WeaponWheel == None) bWeaponWheelFailed = True;
                        else if (!WeaponWheel.Initialize(self)) { WeaponWheel.Destroy(); WeaponWheel = None; bWeaponWheelFailed = True; }
                    }
                    if (WeaponWheel != None) { WeaponWheel.OpenWheel(); bCycleWheelOpened = WeaponWheel.bOpen; }
                }
                if (WeaponWheel != None && WeaponWheel.bOpen) WeaponWheel.UpdateDisplay();
            }
        }
        else
        {
            if (bUsePrevious && bUseArmed)
            {
                if (bRigEditMode) SwapRigEditProfile();
                else if (WeaponWheel != None && WeaponWheel.bOpen) WeaponWheel.CloseWheel(True);
                else if (!bCycleWheelOpened) { UseTracked(); UseCount++; }
            }
            else if (WeaponWheel != None && WeaponWheel.bOpen) WeaponWheel.CloseWheel(False);
            CycleHoldTime = 0.0;
            bCycleWheelOpened = False;
        }
        bUsePrevious = UseDown;

        if (bCfgSwapSticks) CycleDown = (Tracking.Flags & 8) != 0;
        else CycleDown = (Tracking.Flags & 4) != 0;
        if (!CycleDown) bCycleArmed = True;
        if (bCycleArmed && CycleDown && !bCyclePrevious && !bRigEditMode && InventoryCount > 0)
            SelectInventoryWeapon((ActiveIndex + 1) % InventoryCount);
        bCyclePrevious = CycleDown;
    }

    if (OffhandTools == None) OffhandTools = Spawn(class'KFVROffhandTools', self);
    if (OffhandTools != None) OffhandTools.Update(self, RealDelta);
    if (HolsterProps == None) HolsterProps = Spawn(class'KFVRHolsterProps', self);
    if (HolsterProps != None) HolsterProps.UpdateHolsters(self, RealDelta);
    if (DoorControl == None) DoorControl = Spawn(class'KFVRDoorControl', self);
    if (DoorControl != None) DoorControl.Update(self, RealDelta);
    if (BashAndPunch == None) BashAndPunch = Spawn(class'KFVRBashAndPunch', self);
    if (BashAndPunch != None) BashAndPunch.Update(self, RealDelta);
    if (Flashlight != None)
    {
        if (bFlashlightOn)
        {
            if ((Tracking.Flags & 64) != 0)
                Flashlight.SetLightActive(True, Tracking.HeadPosition, Tracking.HeadRotation, Tracking.UnitsPerMetre, PC.Pawn, RealDelta, 16.0);
            else
                Flashlight.SetLightActive(True, Tracking.HeadPosition, GetTorsoRotation(), Tracking.UnitsPerMetre, PC.Pawn, RealDelta, 16.0);
        }
        else Flashlight.SetLightActive(False);
    }
    AppliedFrames++;
}

function UpdateRig(float Delta)
{
    local vector X,Y,Z,Position;
    local rotator GunRotation, RemoteAim;
    local bool GripDown,ReloadDown,CycleDown,ManualDown,UseDown,bHasAltMode,bTwoHandedNow;
    local int I, BestHolsterIdx;
    local byte MatchEndType;
    local float RealDelta, RecoilDecay, RemoteEyeZ;
    local coords Muzzle;
    local KFVRManualReload PendingEject;
    PC=PlayerController(Owner);
    bGenericAimActive=False; bGenericWantsFire=False; bGenericWantsAltFire=False;
    RealDelta=FClamp(Delta/FMax(Level.TimeDilation,0.0005),0.001,0.1);
    // Deliver full-strength lethal impact haptics & collapse corpse head bones BEFORE ReleaseInput() exits on death!
    if (Level.NetMode!=NM_DedicatedServer && PC!=None && Level.Pauser==None
        && LastKnownHealth>0 && (PC.Pawn==None || PC.Pawn.Health<=0))
    {
        PulseLeft(1.0,100);
        PulseRight(1.0,100);
        LastKnownHealth=0;
        SirenIntensity=0.0;
        if (LastPublishedSirenBits!=0) PublishLiveSettings();
        if (BoundPawn!=None && !BoundPawn.bDeleteMe)
        {
            BoundPawn.SetBoneScale(0, 0.0, 'CHR_Head');
            BoundPawn.SetBoneScale(1, 0.0, 'CHR_Neck');
        }
    }
    if (Level.NetMode==NM_DedicatedServer || PC==None || Level.Pauser!=None)
    { ReleaseInput(); return; }

    // CRITICAL CROSSPLAY GUARD: On vanilla flatscreen clients (no OpenXR runtime writing
    // Tracking.Serial), stay 100% inert before touching recoil, FOV zoom, blur, shadows,
    // or spawning hidden VR hand/weapon actors!
    if (Tracking.Serial <= 0)
    {
        if (bTracking || bHandednessOverridden) ReleaseInput();
        return;
    }

    // End-of-Match (Squad Wiped OR Patriarch Defeated): keep HMD + controller tracking live
    // even when Pawn is dead or camera switched to Boss death cam, and auto-open the 3D
    // End-of-Match Popup (Return to Lobby / Next Map Vote with 30s countdown)!
    MatchEndType = DetectMatchEndState();
    if (MatchEndType != 0)
    {
        if (Tracking.Serial != LastSerial)
        {
            LastSerial = Tracking.Serial;
            LastInputTime = Level.TimeSeconds;
            bTracking = (Tracking.Flags & 3) != 0;
        }
        if (Level.TimeSeconds - LastInputTime <= 0.1 && Tracking.UnitsPerMetre >= 1 && Tracking.UnitsPerMetre <= 200)
            UpdateTorsoRotation(RealDelta);

        if (MatchEndDetectTime <= 0.0) MatchEndDetectTime = Level.TimeSeconds;
        if (!bMatchEndPopupShown && (Level.TimeSeconds - MatchEndDetectTime) >= 1.8
            && Level.TimeSeconds - LastInputTime <= 0.1
            && Tracking.UnitsPerMetre >= 1 && Tracking.UnitsPerMetre <= 200
            && (Tracking.Flags & 67) != 0)
        {
            bMatchEndPopupShown = True;
            if (VRMenu == None)
            {
                VRMenu = Spawn(class'KFVRMainMenu', self);
                if (VRMenu != None && !VRMenu.Initialize(self)) { VRMenu.Destroy(); VRMenu = None; }
            }
            if (VRMenu != None)
                VRMenu.OpenMatchEndPopup(MatchEndType);
        }
        if (VRMenu != None && VRMenu.bOpen)
        {
            if (Flashlight != None) Flashlight.SetLightActive(False);
            if (WeaponEffects != None) WeaponEffects.ClearLight();
            if (HoloSight != None) HoloSight.HideAll();
            if (ScopeLens != None) ScopeLens.UnbindCurrent();
            if (HolsterProps != None) HolsterProps.HideAll();
            if (WeaponWheel != None) WeaponWheel.CloseWheel(False);
            if (VisorHUD != None) VisorHUD.HideDisplay();
            if (HintTooltip != None) HintTooltip.HideDisplay();
            if (StatusDisplay != None) StatusDisplay.HideDisplay();
            if (DamageIndicator != None) DamageIndicator.HideDisplay();
            if (GenericDual != None) GenericDual.HideVisual();
            if (AmmoSupply != None) AmmoSupply.HideDisplay();
            if (Trader != None && Trader.bOpen) Trader.CloseShop();
            if (ChamberReload != None) ChamberReload.ClearPose();
            if (UniversalReload != None) UniversalReload.ClearPose();
            for (I = 0; I < InventoryCount; I++) if (InventoryVisuals[I] != None) InventoryVisuals[I].bHidden = True;
            ResetSupport();
            if (bFiring && Gun != None) Gun.StopFire(0);
            if (bAltFiring && Gun != None) Gun.StopFire(1);
            bFiring = False; bAltFiring = False;
            VRMenu.UpdateDisplay();
            return;
        }
        if (PC.Pawn == None || PC.Pawn.Health <= 0 || (Tracking.Flags & 0x40000) != 0)
        {
            ReleaseInput();
            return;
        }
    }
    // KFStoryGame Objective maps (ACTION_ChangeViewTarget / KF_StoryCheckPointVolume) can leave
    // PC.ViewTarget pointed at PC (self) in first-person; re-anchor it cleanly onto PC.Pawn.
    if (PC.Pawn != None && PC.Pawn.Health > 0 && !PC.bBehindView && (PC.ViewTarget == None || PC.ViewTarget == PC))
        PC.SetViewTarget(PC.Pawn);
    if (PC.Pawn==None || PC.Pawn.Health<=0 || (Tracking.Flags & 0x40000)!=0)
    { ReleaseInput(); return; }
    if (BoundPawn != PC.Pawn)
    {
        BoundPawn = PC.Pawn;
        if (LeftHand != None) { LeftHand.Destroy(); LeftHand = None; }
        if (RightHand != None) { RightHand.Destroy(); RightHand = None; }
        bLeftHandFailed = False; bRightHandFailed = False;
        bLoggedSpawnEquip = False; bLoggedNoTrack = False;
        SpawnGraceUntil = Level.TimeSeconds + 1.5;
    }
    if (Level.NetMode==NM_Client) SyncClientInventory();
    // Prevent flat desktop view-shake, recoil aimpunch, and nauseating FOV iron-sight zoom in VR.
    PC.ShakeOffset=vect(0,0,0); PC.ShakeRot=rot(0,0,0);
    if (ROPlayer(PC)!=None)
    {
        ROPlayer(PC).RecoilRotator=rot(0,0,0);
        ROPlayer(PC).RecoilSpeed=0.0;
    }
    if (KFPlayerController(PC)!=None)
    {
        KFPlayerController(PC).RecoilRotator=rot(0,0,0);
        KFPlayerController(PC).RecoilSpeed=0.0;
    }
    if (PC.DesiredFOV!=PC.DefaultFOV) PC.DesiredFOV=PC.DefaultFOV;
    // Personal VR comfort option: suppress full-screen Bloat bile blur & blinding
    // blood/damage FlashFog overlays without altering damage, DoT, or achievements.
    if (bCfgHideBileBlood)
    {
        PC.FlashFog=vect(0,0,0);
        if (KFPlayerController(PC)!=None) KFPlayerController(PC).SetBlur(0.0);
        if (KFHumanPawn(PC.Pawn)!=None)
        {
            KFHumanPawn(PC.Pawn).bUseBlurEffect=False;
            KFHumanPawn(PC.Pawn).BlurFadeOutTime=0.0;
            KFHumanPawn(PC.Pawn).CurrentBlurIntensity=0.0;
        }
        if (HUDKillingFloor(PC.myHUD)!=None)
        {
            HUDKillingFloor(PC.myHUD).VomitHudTimer=0.0;
            HUDKillingFloor(PC.myHUD).WhiteFlashTime=0.0;
        }
    }
    // Disable local player's own third-person ShadowProjector under feet (eliminates subtle stereo ground Z-plane shadow shift while walking; Zed shadows remain intact).
    if (xPawn(PC.Pawn)!=None && xPawn(PC.Pawn).PlayerShadow!=None && xPawn(PC.Pawn).PlayerShadow.bShadowActive)
        xPawn(PC.Pawn).PlayerShadow.bShadowActive=False;
    EnsureHandVisuals(); EnsureInventoryVisuals();
    if (Tracking.Serial!=LastSerial)
    {
        LastSerial=Tracking.Serial; LastInputTime=Level.TimeSeconds;
        bTracking=(Tracking.Flags & 3)!=0;
    }
    if (Level.TimeSeconds-LastInputTime<=0.1 && Tracking.UnitsPerMetre>=1 && Tracking.UnitsPerMetre<=200)
    {
        UpdateFbtTracking(RealDelta);
        UpdateTorsoRotation(RealDelta);
    }
    if (!bTracking || Level.TimeSeconds-LastInputTime>0.1 || Tracking.UnitsPerMetre<1 || Tracking.UnitsPerMetre>200)
    {
        // Show the 3D Safe-Room Menu as soon as HMD head tracking (bit 64) is live,
        // even if the user hasn't woken up or picked up their motion controllers yet —
        // and guarantee it ALWAYS reopens if closed/cleared by headset sleep!
        if (bSafeRoomAutoMenu && !bRigEditMode && (Tracking.Flags & 64)!=0 && Level.TimeSeconds-LastInputTime<=0.1
            && Tracking.UnitsPerMetre>=1 && Tracking.UnitsPerMetre<=200)
        {
            ApplyVrHandednessSuppression();
            if (!bSafeRoomMenuShown || VRMenu==None || !VRMenu.bOpen) { bSafeRoomMenuShown=True; ToggleVRMenu(); }
            if (VRMenu!=None && VRMenu.bOpen)
            {
                if (!bChurchHubMode)
                {
                    if (Flashlight!=None) Flashlight.SetLightActive(False);
                    if (WeaponEffects!=None) WeaponEffects.ClearLight();
                    RecoilPitchDeg=0.0; RecoilKickM=0.0; RecoilYawDeg=0.0; LastAmmoGun=None;
                    if (HoloSight!=None) HoloSight.HideAll();
                    if (ScopeLens!=None) ScopeLens.UnbindCurrent();
                    if (HolsterProps!=None) HolsterProps.HideAll();
                    if (WeaponWheel!=None) WeaponWheel.CloseWheel(False);
                    if (VisorHUD!=None) VisorHUD.HideDisplay();
                    if (HintTooltip!=None) HintTooltip.HideDisplay();
                    if (StatusDisplay!=None) StatusDisplay.HideDisplay();
                    if (DamageIndicator!=None) DamageIndicator.HideDisplay();
                    if (GenericDual!=None) GenericDual.HideVisual();
                    for (I=0;I<InventoryCount;I++) if (InventoryVisuals[I]!=None) InventoryVisuals[I].bHidden=True;
                    ResetSupport();
                }
                else
                {
                    if (HolsterProps==None) HolsterProps=Spawn(class'KFVRHolsterProps',self);
                    if (HolsterProps!=None) HolsterProps.UpdatePermanentChurchRigEditor(self, RealDelta);
                }
                VRMenu.UpdateDisplay();
                return;
            }
        }
        if (!bLoggedNoTrack && Level.TimeSeconds>=SpawnGraceUntil)
        {
            bLoggedNoTrack=True;
            Log("KFVR_RIG_NO_TRACKING serial=" $ Tracking.Serial $ " flags=" $ Tracking.Flags $ " units=" $ Tracking.UnitsPerMetre $ " age=" $ (Level.TimeSeconds-LastInputTime) $ " gun=" $ Gun $ " pawnW=" $ PC.Pawn.Weapon);
        }
        ReleaseInput(); return;
    }
    ApplyVrHandednessSuppression();
    // Left Menu button (bit 128) toggles the 3D Pause / Cheats Menu cleanly from anywhere (open or close)!
    PollLeftMenuButton();
    UpdateTestingCheats();

    if (Trader!=None && Trader.bOpen)
    {
        if (Flashlight!=None) Flashlight.SetLightActive(False);
        if (WeaponEffects!=None) WeaponEffects.ClearLight();
        RecoilPitchDeg=0.0; RecoilKickM=0.0; RecoilYawDeg=0.0; LastAmmoGun=None;
        if (HoloSight!=None) HoloSight.HideAll();
    if (ScopeLens!=None) ScopeLens.UnbindCurrent();
        if (HolsterProps!=None) HolsterProps.HideAll();
        if (WeaponWheel!=None) WeaponWheel.CloseWheel(False);
        if (VisorHUD!=None) VisorHUD.HideDisplay();
        if (HintTooltip!=None) HintTooltip.HideDisplay();
        if (DamageIndicator!=None) DamageIndicator.HideDisplay();
        if (GenericDual!=None) GenericDual.HideVisual();
        if (DualMelee!=None) DualMelee.ResetAll();
        if (ChamberReload!=None) ChamberReload.ClearPose();
        if (UniversalReload!=None) UniversalReload.ClearPose();
        for (I=0;I<InventoryCount;I++) if (InventoryVisuals[I]!=None) InventoryVisuals[I].bHidden=True;
        ResetSupport(); Trader.UpdateDisplay();
        return;
    }
    if (bSafeRoomAutoMenu && !bRigEditMode && (Tracking.Flags & 67)!=0 && (!bSafeRoomMenuShown || VRMenu==None || !VRMenu.bOpen))
    {
        bSafeRoomMenuShown=True;
        ToggleVRMenu();
    }
    if (bChurchHubMode && VRMenu!=None && VRMenu.bOpen)
    {
        // West London Church Hub: keep the fixed Altar Main Menu open & interactive on stage
        // while ALL weapons, holsters, Wrist PDA, Visor HUD, free Trader, Range Target, and
        // permanent Alcove 3D Rig Editor stay 100% live!
        VRMenu.UpdateDisplay();
        if (VRMenu == None || !VRMenu.bOpen) return;
    }
    else if (VRMenu!=None && VRMenu.bOpen)
    {
        if (Flashlight!=None) Flashlight.SetLightActive(False);
        if (WeaponEffects!=None) WeaponEffects.ClearLight();
        RecoilPitchDeg=0.0; RecoilKickM=0.0; RecoilYawDeg=0.0; LastAmmoGun=None;
        if (HoloSight!=None) HoloSight.HideAll();
    if (ScopeLens!=None) ScopeLens.UnbindCurrent();
        if (HolsterProps!=None) HolsterProps.HideAll();
        if (WeaponWheel!=None) WeaponWheel.CloseWheel(False);
        if (VisorHUD!=None) VisorHUD.HideDisplay();
        if (HintTooltip!=None) HintTooltip.HideDisplay();
        if (DamageIndicator!=None) DamageIndicator.HideDisplay();
        if (GenericDual!=None) GenericDual.HideVisual();
        if (DualMelee!=None) DualMelee.ResetAll();
        if (ChamberReload!=None) ChamberReload.ClearPose();
        if (UniversalReload!=None) UniversalReload.ClearPose();
        for (I=0;I<InventoryCount;I++) if (InventoryVisuals[I]!=None) InventoryVisuals[I].bHidden=True;
        ResetSupport();
        // Keep Wrist PDA spawned & laser-clickable while the Main/Pause Menu is open
        // (actual pose & redraw runs in Tick() right after UpdateHands() so it locks 1:1 to the glove!).
        if (StatusDisplay==None && !bStatusFailed)
        {
            StatusDisplay=Spawn(class'KFVRStatusDisplay',self);
            if (StatusDisplay==None) bStatusFailed=True;
            else if (!StatusDisplay.Initialize(self)) { StatusDisplay.Destroy(); StatusDisplay=None; bStatusFailed=True; }
        }
        VRMenu.UpdateDisplay();
        return;
    }
    UpdateJumpCrouchAndFlashlight();
    UpdateTempleFlashlight();
    UpdateVoiceChat(RealDelta);
    UpdateVitalHaptics();
    if (TraderReopenCooldown > 0.0) TraderReopenCooldown = FMax(0.0, TraderReopenCooldown - RealDelta);
    if (TryOpenTraderOnTrigger()) return;
    PruneInventory();
    if (Gun == None || IsUnarmedDummyWeapon(PC.Pawn.Weapon))
    {
        UpdateUnarmedRig(RealDelta);
        return;
    }
    // Never default to Frag if a real firearm/weapon is registered on a fresh spawn.
    if (Gun.Class==class'Frag' && PC.Pawn.Weapon!=Gun && InventoryCount>1)
    {
        for (I=0;I<InventoryCount;I++)
            if (InventoryWeapons[I]!=None && InventoryWeapons[I].Class!=class'Frag' && KFVRTrackedKnife(InventoryWeapons[I])==None
                && KFVRTrackedSyringe(InventoryWeapons[I])==None && KFVRTrackedWelder(InventoryWeapons[I])==None && InventoryVisualFailed[I]==0)
            { Gun=InventoryWeapons[I]; ActiveIndex=I; Visual=InventoryVisuals[I]; ManualReload=InventoryManuals[I]; break; }
    }
    for (I=0;I<InventoryCount;I++)
        if (PC.Pawn.Weapon==InventoryWeapons[I] && Gun!=InventoryWeapons[I])
        {
            if (KFVRTrackedSyringe(Gun)!=None) KFVRTrackedSyringe(Gun).ResetInput();
            if (KFVRTrackedWelder(Gun)!=None) KFVRTrackedWelder(Gun).ResetInput();
            if (KFVRTrackedKnife(Gun)!=None) KFVRTrackedKnife(Gun).ResetMotion();
            if (KFVRTrackedDualies(Gun)!=None) KFVRTrackedDualies(Gun).StoreForSwitch();
            if (GenericDual!=None) GenericDual.HideVisual();
            if (Visual!=None) Visual.ClearGenericMagReloadAnim();
            GenericReloadGun=None; bHoldingGenericMag=False;
            if (ManualReload!=None) ManualReload.StoreForSwitch();
            if (UniversalReload!=None) { UniversalReload.ClearPose(); UniversalReload.Destroy(); UniversalReload=None; }
            if (GrenadeControl!=None) GrenadeControl.ResetInput();
            ResetSupport();
            Gun=InventoryWeapons[I]; ActiveIndex=I; Visual=InventoryVisuals[I]; ManualReload=InventoryManuals[I]; bFiring=False; bTriggerArmed=False; bHolstered=False;
        }
    // Reconcile immediately if Pawn.Weapon is missing, stale, or desynced from Gun so the player
    // never spawns into a mission with empty hands while weapons sit hidden in inventory.
    if (PC.Pawn.Weapon!=Gun)
    {
        if (KFWeapon(PC.Pawn.Weapon)!=None && !IsUnarmedDummyWeapon(PC.Pawn.Weapon) && PC.Pawn.Weapon.Owner==PC.Pawn && !PC.Pawn.Weapon.bDeleteMe
            && Level.NetMode!=NM_Standalone)
        {
            RegisterWeapon(KFWeapon(PC.Pawn.Weapon), DefaultSlotFor(KFWeapon(PC.Pawn.Weapon)));
            EnsureInventoryVisuals();
            SyncActiveWeapon(KFWeapon(PC.Pawn.Weapon), True);
        }
        else if (Gun!=None && Gun.Owner==PC.Pawn && !Gun.bDeleteMe && InventoryVisualFailed[ActiveIndex]==0)
        {
            SanitizeWeaponAudio(Gun);
            Gun.SetTimer(0.0,False); Gun.ClientState=WS_Hidden;
            PC.Pawn.PendingWeapon=Gun; PC.Pawn.ChangedWeapon();
            if (PC.Pawn.Weapon==Gun) { Gun.SetTimer(0.0,False); Gun.ClientState=WS_ReadyToFire; }
            bHolstered=False;
        }
    }
    if (PC.Pawn.Weapon!=Gun)
    {
        // Objective/Story item or unattached weapon class: stay live in interactive unarmed VR mode!
        UpdateUnarmedRig(RealDelta);
        return;
    }
    if (!bLoggedSpawnEquip)
    {
        bLoggedSpawnEquip=True;
        Log("KFVR_SPAWN_EQUIP pawn=" $ PC.Pawn $ " weapon=" $ PC.Pawn.Weapon $ " gun=" $ Gun $ " holstered=" $ bHolstered $ " inv=" $ InventoryCount);
    }
    UpdateInventoryVisuals();
    if (Visual==None)
    {
        for (I=0;I<InventoryCount;I++)
            if (InventoryVisuals[I]!=None && InventoryWeapons[I]!=None && InventoryWeapons[I].Class!=class'Frag' && KFVRTrackedKnife(InventoryWeapons[I])==None)
            { SelectInventoryWeapon(I); break; }
        if (Visual==None)
            for (I=0;I<InventoryCount;I++) if (InventoryVisuals[I]!=None) { SelectInventoryWeapon(I); break; }
        if (Visual==None) { UpdateUnarmedRig(RealDelta); return; }
    }
    if (StatusDisplay==None && !bStatusFailed)
    {
        StatusDisplay=Spawn(class'KFVRStatusDisplay',self);
        if (StatusDisplay==None) bStatusFailed=True;
        else if (!StatusDisplay.Initialize(self)) { StatusDisplay.Destroy(); StatusDisplay=None; bStatusFailed=True; }
    }
    if (EffectiveVisorSize() > 0)
    {
        if (VisorHUD==None && !bVisorHudFailed)
        {
            VisorHUD=Spawn(class'KFVRVisorHUD',self);
            if (VisorHUD==None) bVisorHudFailed=True;
            else if (!VisorHUD.Initialize(self)) { VisorHUD.Destroy(); VisorHUD=None; bVisorHudFailed=True; }
        }
        if (VisorHUD!=None) VisorHUD.UpdateVisor(RealDelta);
    }
    else if (VisorHUD!=None) VisorHUD.HideDisplay();
    if ((Dualies(Gun)!=None || bRigEditMode) && HintTooltip==None && !bHintTooltipFailed)
        EnsureHintTooltip();
    if (HintTooltip!=None) HintTooltip.UpdateHint(RealDelta);
    UpdateSirenEffect(RealDelta);
    if (DamageIndicator!=None) DamageIndicator.UpdateDisplay(RealDelta);
    if (!DominantTracked())
    {
        ResetSupport();
        if (ManualReload!=None) ManualReload.Suspend();
        if (ChamberReload!=None) ChamberReload.ClearPose();
        if (UniversalReload!=None) UniversalReload.ClearPose();
        if (Flashlight!=None) Flashlight.SetLightActive(False);
        if (WeaponEffects!=None) WeaponEffects.ClearLight();
        RecoilPitchDeg=0.0; RecoilKickM=0.0; RecoilYawDeg=0.0; LastAmmoGun=None;
        if (HoloSight!=None) HoloSight.HideAll();
    if (ScopeLens!=None) ScopeLens.UnbindCurrent();
        Visual.bHidden=True;
        if (Visual.MagazineGrip!=None) Visual.MagazineGrip.bHidden=True;
        bTriggerArmed=False; bGripArmed=False; bGripPrevious=False;
        if (bFiring) Gun.StopFire(0); bFiring=False;
        if (KFVRTrackedSyringe(Gun)!=None) KFVRTrackedSyringe(Gun).ResetInput();
        if (KFVRTrackedWelder(Gun)!=None) KFVRTrackedWelder(Gun).ResetInput();
        if (KFVRTrackedKnife(Gun)!=None) KFVRTrackedKnife(Gun).ResetMotion();
        if (GrenadeControl!=None) GrenadeControl.ResetInput();
        if (KFVRTrackedDualies(Gun)!=None) KFVRTrackedDualies(Gun).ResetInput();
        if (GenericDual!=None) GenericDual.HideVisual();
        return;
    }
    GetAxes(GetTorsoRotation(),X,Y,Z);
    HolsterLocation=DockPosition(InventorySlots[ActiveIndex]);
    GripDown=DominantGrip()>0.7;
    if (!GripDown) bGripArmed=True;
    if (!bRigEditMode && !bCfgRigDisabled && bGripArmed && GripDown && !bGripPrevious
        && (HolsterProps == None || !HolsterProps.IsHubRigEditorCapturingHand(bCfgLeftHanded)))
    {
        BestHolsterIdx = FindBestHolsterGrabIndex(DominantHandPosition());
        if (BestHolsterIdx >= 0) SelectInventoryWeapon(BestHolsterIdx);
    }
    else if (!bRigEditMode && !bCfgRigDisabled && bGripArmed && !bHolstered && !GripDown && bGripPrevious && Level.TimeSeconds>=SpawnGraceUntil
        && (HolsterProps == None || !HolsterProps.IsHubRigEditorCapturingHand(bCfgLeftHanded))
        && IsInHolsterStowZone(DominantHandPosition(), InventorySlots[ActiveIndex]))
    { if (ManualReload!=None && ManualReload.Gun==Gun) ManualReload.StoreForSwitch(); if (ChamberReload!=None) ChamberReload.ClearPose(); if (UniversalReload!=None) UniversalReload.ClearPose(); if (KFVRTrackedDualies(Gun)!=None) KFVRTrackedDualies(Gun).StoreForSwitch(); bHolstered=True; ResetSupport(); HolsterCount++; PulseRight(0.2,15); }
    bGripPrevious=GripDown;
    if (!bHolstered && Gun!=None && CanDropWeapon(Gun))
        LastDroppableWeapon = Gun;
    // Right Primary 'A' (or Left 'X' when sticks swapped) handles BOTH quick-tap Use/Trader/Door
    // (< 0.16s) AND hold (>= 0.16s) 3D Radial Weapon Wheel so movement stick never has to stop!
    UseDown = (Tracking.Flags & WeaponWheelButtonMask(bCfgSwapSticks)) != 0;
    if (!UseDown) bUseArmed = True;
    if (Trader!=None && Trader.bOpen) { bUsePrevious=UseDown; return; }
    if (UseDown)
    {
        if (bUseArmed && !bUsePrevious)
        {
            CycleHoldTime = 0.0;
            bCycleWheelOpened = False;
        }
        if (bUseArmed && InventoryCount >= 1 && !bRigEditMode)
        {
            CycleHoldTime += RealDelta;
            if (!bCycleWheelOpened && CycleHoldTime >= 0.16)
            {
                if (WeaponWheel == None && !bWeaponWheelFailed)
                {
                    WeaponWheel = Spawn(class'KFVRWeaponWheel', self);
                    if (WeaponWheel == None) bWeaponWheelFailed = True;
                    else if (!WeaponWheel.Initialize(self)) { WeaponWheel.Destroy(); WeaponWheel = None; bWeaponWheelFailed = True; }
                }
                if (WeaponWheel != None)
                {
                    WeaponWheel.OpenWheel();
                    bCycleWheelOpened = WeaponWheel.bOpen;
                }
            }
            if (WeaponWheel != None && WeaponWheel.bOpen)
                WeaponWheel.UpdateDisplay();
        }
    }
    else
    {
        if (bUsePrevious && bUseArmed)
        {
            if (bRigEditMode)
            {
                SwapRigEditProfile();
            }
            else if (WeaponWheel != None && WeaponWheel.bOpen)
                WeaponWheel.CloseWheel(True);
            else if (!bCycleWheelOpened)
            {
                UseTracked();
                UseCount++;
                if (Trader!=None && Trader.bOpen) { bUsePrevious=UseDown; CycleHoldTime=0.0; bCycleWheelOpened=False; return; }
            }
        }
        else if (WeaponWheel != None && WeaponWheel.bOpen)
        {
            WeaponWheel.CloseWheel(False);
        }
        CycleHoldTime = 0.0;
        bCycleWheelOpened = False;
    }
    bUsePrevious = UseDown;
    PollFireModeToggle();
    ReloadDown=(Tracking.Flags & 32)!=0;
    if (bCfgSwapSticks) CycleDown=(Tracking.Flags & 8)!=0;
    else CycleDown=(Tracking.Flags & 4)!=0;
    if (bPhysicalReloadDefault && !bHolstered) EnableManualReload();
    ManualDown=(Tracking.Flags & 16)!=0;
    if (!ManualDown) bManualArmed=True;
    if (bManualArmed && ManualDown && !bManualPrevious)
    {
        if (bMeleeTest && KFVRTrackedKnife(Gun)!=None && !bHolstered)
        {
            if (MeleeTarget!=None) MeleeTarget.Destroy();
            MeleeTarget=Spawn(class'KFVRMeleeTarget',self,,MuzzleLocation+X*0.3*Tracking.UnitsPerMetre);
        }
        else if (!bPhysicalReloadDefault || KFVRTrackedDualies(Gun)!=None) ToggleManualReload();
    }
    bManualPrevious=ManualDown;
    if (!ReloadDown) bReloadArmed=True;
    if (!CycleDown) bCycleArmed=True;
    if (bReloadArmed && ReloadDown && !bReloadPrevious && bRigEditMode)
    {
        ToggleRigEditMode();
    }
    else if (bReloadArmed && ReloadDown && !bReloadPrevious && !bHolstered && !bFbtCalibrating)
    {
        Gun.StopFire(0); bFiring=False; bTriggerArmed=False;
        if (KFVRTrackedDualies(Gun)!=None)
        {
            if (KFVRTrackedDualies(Gun).Belt!=None) { KFVRTrackedDualies(Gun).ResetInput(True); KFVRTrackedDualies(Gun).Belt.EjectDownward(); }
            else KFVRTrackedDualies(Gun).PressMagEject();
        }
        else if (Dualies(Gun)!=None && GenericDual!=None && GenericDual.Gun==Gun)
        {
            GenericDual.PressMagEject();
        }
        else if (ManualReload!=None && ManualReload.Gun==Gun)
        {
            // If slide is locked back on a freshly seated mag, B drops the slide-stop to chamber immediately!
            if (!ManualReload.ReleaseSlideStop()) PendingEject=ManualReload;
        }
        else if (ChamberReload!=None && ChamberReload.Gun==Gun)
        {
            if (ChamberReload.MechType==3 || ChamberReload.MechType==4) ChamberReload.StartButtonReload();
            else if (!class'KFVRChamberReload'.static.UsesSpeedLoader(Gun)) ChamberReload.ToggleOpen();
        }
        else if (UniversalReload!=None && UniversalReload.Gun==Gun)
        {
            UniversalReload.EjectOrReleaseAction();
        }
        else if (!IsSpecializedWeapon(Gun))
        {
            TriggerGenericReload(Gun);
        }
        else if ((!bPhysicalReloadDefault || (!Visual.ManualActionReady() && !Visual.bFeedOnSeat)) && Gun.AllowReload())
        { Gun.ReloadMeNow(); ReloadCount++; }
    }
    // Left X (or Right A if sticks swapped): quick tap cycles to next equipped weapon.
    if (bCycleArmed && CycleDown && !bCyclePrevious && !bRigEditMode && InventoryCount > 1)
    {
        SelectInventoryWeapon((ActiveIndex + 1) % InventoryCount);
    }
    bReloadPrevious=ReloadDown; bCyclePrevious=CycleDown;
    if (bHolstered)
    {
        if (DualMelee!=None) DualMelee.ResetAll();
        ResetSupport();
        Position=HolsterLocation; GunRotation=GetTorsoRotation(); GunRotation.Pitch=-16384;
        bTriggerArmed=False;
        Visual.PoseAt(Position,GunRotation,Tracking.UnitsPerMetre,True);
        Visual.bHidden=True;
        if (Visual.MagazineGrip!=None) Visual.MagazineGrip.bHidden=True;
    }
    else if (class'KFVRPhysicalMelee'.static.IsPhysicalSwingWeapon(Gun) && Visual.bMeleeCalibrated)
    {
        ResetSupport();
        Position = DominantHandPosition();
        GunRotation = DominantHandRotation();
        if (DualMelee == None) DualMelee = Spawn(class'KFVRDualMeleeControl', self);
        if (DualMelee == None || !DualMelee.UpdateAndPoseMelee(self, RealDelta, GunRotation))
            Visual.PoseAt(Position, GunRotation, Tracking.UnitsPerMetre);
    }
    else
    {
        if (DualMelee != None) DualMelee.ResetAll();
        if (Dualies(Gun)!=None) GunRotation=Tracking.RightRotation;
        else GunRotation=SupportedRotation();
        if (KFVRTrackedDualies(Gun)!=None && RecoilPitchDeg<=0.01 && KFVRTrackedDualies(Gun).RightRecoil>0.0)
        {
            GunRotation.Pitch+=int(KFVRTrackedDualies(Gun).RightRecoil*20000.0);
            Position=Tracking.RightPosition-vector(GunRotation)*KFVRTrackedDualies(Gun).RightRecoil*Tracking.UnitsPerMetre;
        }
        else if (RecoilPitchDeg>0.01 || RecoilKickM>0.0005)
        {
            GunRotation.Pitch+=int(RecoilPitchDeg*182.044);
            GunRotation.Yaw+=int(RecoilYawDeg*182.044);
            if (Dualies(Gun)!=None) Position=Tracking.RightPosition-vector(GunRotation)*(RecoilKickM*Tracking.UnitsPerMetre);
            else Position=DominantHandPosition()-vector(GunRotation)*(RecoilKickM*Tracking.UnitsPerMetre);
        }
        else
        {
            if (bPistolSupportHeld) Recoil*=0.40;
            GunRotation.Pitch+=int(Recoil*20000.0);
            if (Dualies(Gun)!=None) Position=Tracking.RightPosition-vector(GunRotation)*Recoil*Tracking.UnitsPerMetre;
            else Position=DominantHandPosition()-vector(GunRotation)*Recoil*Tracking.UnitsPerMetre;
        }
        Visual.PoseAt(Position,GunRotation,Tracking.UnitsPerMetre);
    }
    if (PendingEject!=None && PendingEject==ManualReload && PendingEject.Gun==Gun && !bHolstered) PendingEject.EjectMagazine();
    if (ManualReload!=None) ManualReload.Update(RealDelta);
    // Attach physical outlier reload (BoomStick / M79 / M32 / Revolvers / Tube Shotguns) when physical reloads are active (Solo, Listen & Remote VR Clients!).
    if (bPhysicalReloadDefault && !bHolstered && class'KFVRChamberReload'.static.MechanismFor(Gun)!=0)
    {
        if (ChamberReload==None || ChamberReload.Gun!=Gun)
        {
            if (ChamberReload!=None) { ChamberReload.ClearPose(); ChamberReload.Destroy(); }
            ChamberReload=Spawn(class'KFVRChamberReload',self);
            if (ChamberReload!=None && !ChamberReload.InitializeFor(self,Gun)) { ChamberReload.Destroy(); ChamberReload=None; }
        }
        if (ChamberReload!=None) ChamberReload.Update(RealDelta);
    }
    else if (ChamberReload!=None) { ChamberReload.ClearPose(); ChamberReload.Destroy(); ChamberReload=None; }
    // Attach universal physical manual reload to ALL remaining ~30+ KF1 firearms (HSG-1, AK47, M4, AA12, M14, Kriss, MP5, MP7, FAL, MKb42, M99, Crossbow, LAW, FlameThrower, etc.)!
    if (bPhysicalReloadDefault && !bHolstered && ManualReload==None && ChamberReload==None
        && class'KFVRUniversalReload'.static.SupportsWeapon(Gun))
    {
        if (UniversalReload==None || UniversalReload.Gun!=Gun)
        {
            if (UniversalReload!=None) { UniversalReload.ClearPose(); UniversalReload.Destroy(); }
            UniversalReload=Spawn(class'KFVRUniversalReload',self);
            if (UniversalReload!=None && !UniversalReload.InitializeFor(self,Gun)) { UniversalReload.Destroy(); UniversalReload=None; }
        }
        if (UniversalReload!=None) UniversalReload.Update(RealDelta);
    }
    else if (UniversalReload!=None) { UniversalReload.ClearPose(); UniversalReload.Destroy(); UniversalReload=None; }
    // Quick offhand utility tools (pull Syringe / Frag from chest without dropping primary gun!)
    if (OffhandTools==None) OffhandTools=Spawn(class'KFVROffhandTools',self);
    if (OffhandTools!=None) OffhandTools.Update(self,RealDelta);
    // Visible 3D holstered weapons on hips/chest/shoulders + Alyx-style physical doors!
    if (HolsterProps==None) HolsterProps=Spawn(class'KFVRHolsterProps',self);
    if (HolsterProps!=None) HolsterProps.UpdateHolsters(self,RealDelta);
    if (DoorControl==None) DoorControl=Spawn(class'KFVRDoorControl',self);
    if (DoorControl!=None) DoorControl.Update(self,RealDelta);
    if (bPhysicalReloadDefault && IsManualCycleWeapon(Gun))
        Gun.EnableChannelNotify(0, 0);
    Visual.UpdateFireBlowback(RealDelta,
        (ManualReload!=None && ManualReload.Gun==Gun && (ManualReload.bSlideHeld || (ManualReload.Ammo!=None && ManualReload.Ammo.Travel>0.01)))
        || (ChamberReload!=None && ChamberReload.Gun==Gun && (ChamberReload.MechType==4 || ChamberReload.MechType==3))
        || (UniversalReload!=None && UniversalReload.Gun==Gun && (UniversalReload.bActionHeld || UniversalReload.ActionTravel>0.01 || UniversalReload.bBoltActionSingle || UniversalReload.bBoltActionRepeater || UniversalReload.bCrossbowDraw || UniversalReload.bPumpActionMag)));
    Visual.BoneRefresh(); Visual.SampleMagazinePose();
    if (Visual.bGenericTipFallback) MuzzleLocation=Visual.Location+((Visual.TipLocal*Visual.DrawScale)>>Visual.Rotation);
    else
    {
        Muzzle=Visual.GetBoneCoords(Visual.TipBone); MuzzleLocation=Muzzle.Origin;
        if (VSize(MuzzleLocation-Position)>1.4*Tracking.UnitsPerMetre)
            MuzzleLocation=Visual.Location+((Visual.TipLocal*Visual.DrawScale)>>Visual.Rotation);
    }
    AimRotation=GunRotation;
    if (KFVRTrackedKnife(Gun)!=None || Syringe(Gun)!=None || Welder(Gun)!=None) MuzzleLocation=Visual.Location+((Visual.TipLocal*Visual.DrawScale)>>Visual.Rotation);
    if (Syringe(Gun)!=None || Welder(Gun)!=None) AimRotation=rotator(Visual.ToolAxis>>Visual.Rotation);
    // A missing tip must not silently turn an invalid origin into a shot.
    if (VSize(MuzzleLocation-Position)>1.4*Tracking.UnitsPerMetre) { ReleaseInput(); return; }
    // Physical VR fist punching & firearm weapon bashing (uses fresh same-frame MuzzleLocation)!
    if (BashAndPunch==None) BashAndPunch=Spawn(class'KFVRBashAndPunch',self);
    if (BashAndPunch!=None) BashAndPunch.Update(self,RealDelta);
    if (HoloSight==None)
    {
        HoloSight=Spawn(class'KFVRHoloSight',self);
        if (HoloSight!=None && !HoloSight.Initialize(self)) { HoloSight.Destroy(); HoloSight=None; }
    }
    if (HoloSight!=None) HoloSight.UpdateSight(bCfgHoloSights);
    if (ScopeLens==None) ScopeLens=Spawn(class'KFVRScopeLens',self);
    if (ScopeLens!=None) ScopeLens.UpdateScope(self, RealDelta);
    if (Flashlight!=None)
    {
        if (bFlashlightOn && (bHolstered || KFMeleeGun(Gun)!=None || Gun.Class==class'Frag' || Syringe(Gun)!=None || Welder(Gun)!=None))
        {
            if ((Tracking.Flags & 64)!=0)
                Flashlight.SetLightActive(True, Tracking.HeadPosition, Tracking.HeadRotation, Tracking.UnitsPerMetre, PC.Pawn, RealDelta, 16.0);
            else
                Flashlight.SetLightActive(True, Tracking.HeadPosition, GetTorsoRotation(), Tracking.UnitsPerMetre, PC.Pawn, RealDelta, 16.0);
        }
        else if (ScopeLens!=None && ScopeLens.bPortalActive)
        {
            Flashlight.SetLightActive(bFlashlightOn && !bHolstered, MuzzleLocation, AimRotation, Tracking.UnitsPerMetre, PC.Pawn, RealDelta, 55.0);
        }
        else
        {
            Flashlight.SetLightActive(bFlashlightOn && !bHolstered, MuzzleLocation, AimRotation, Tracking.UnitsPerMetre, PC.Pawn, RealDelta, 16.0);
        }
    }
    if (WeaponEffects!=None)
    {
        if (KFVRTrackedDualies(Gun)!=None && KFVRTrackedDualies(Gun).LeftVisual!=None)
            WeaponEffects.UpdateEffects(RealDelta, MuzzleLocation, AimRotation, Tracking.UnitsPerMetre, True, KFVRTrackedDualies(Gun).LeftMuzzle, KFVRTrackedDualies(Gun).LeftAim);
        else if (Dualies(Gun)!=None && GenericDual!=None && GenericDual.Gun==Gun && GenericDual.LeftVisual!=None)
            WeaponEffects.UpdateEffects(RealDelta, MuzzleLocation, AimRotation, Tracking.UnitsPerMetre, True, GenericDual.LeftMuzzle, GenericDual.LeftAim);
        else
            WeaponEffects.UpdateEffects(RealDelta, MuzzleLocation, AimRotation, Tracking.UnitsPerMetre, False);
    }
    AppliedFrames++;
    RecoilDecay=FClamp(RealDelta*9.5,0.0,0.85);
    RecoilPitchDeg=FMax(0.0,RecoilPitchDeg*(1.0-RecoilDecay)-RealDelta*14.0);
    RecoilKickM=FMax(0.0,RecoilKickM*(1.0-RecoilDecay)-RealDelta*0.05);
    RecoilYawDeg*=(1.0-RecoilDecay); if (Abs(RecoilYawDeg)<0.05) RecoilYawDeg=0.0;
    Recoil=FMax(0.0,Recoil-RealDelta*0.25);
    if (!bHolstered && !IsSpecializedWeapon(Gun))
    {
        bGenericAimActive=True;
        bGenericWantsFire=bTriggerArmed && !IsUiPointerBlockingFire() && DominantTrigger()>0.75
            && (ChamberReload==None || ChamberReload.Gun!=Gun || ChamberReload.CanFireNow())
            && (UniversalReload==None || UniversalReload.Gun!=Gun || UniversalReload.CanFireNow());
        // LAW requires stock bAimingRifle to unlock LAWFire.AllowFire().
        if (LAW(Gun)!=None) { Gun.bAimingRifle=True; Gun.bZoomingIn=False; }
    }
    for (I=0;I<InventoryCount;I++)
        if (KFVRTrackedDualies(InventoryWeapons[I])!=None) KFVRTrackedDualies(InventoryWeapons[I]).PoseLeft(InventoryWeapons[I]==Gun,Delta);
    if (KFVRTrackedDualies(Gun)!=None)
    {
        if (GenericDual!=None) GenericDual.HideVisual();
        if (KFVRTrackedDualies(Gun).Belt!=None) KFVRTrackedDualies(Gun).Belt.Update(Delta);
        KFVRTrackedDualies(Gun).UpdateControls();
        bFiring=KFVRTrackedDualies(Gun).bLeftFiring || KFVRTrackedDualies(Gun).bRightFiring;
        return;
    }
    // Universal independent Dual Wielding for ALL other KF1 Dualies (DualDeagle, DualMK23, Dual44Magnum, DualFlareRevolver, MP Dualies)!
    if (Dualies(Gun)!=None)
    {
        if (GenericDual==None) GenericDual=Spawn(class'KFVRGenericDualControl',self);
        if (GenericDual!=None)
        {
            GenericDual.Update(self, Dualies(Gun), RealDelta);
            bFiring=False;
            return;
        }
    }
    else if (GenericDual!=None) GenericDual.HideVisual();
    if (Gun.Class==class'Frag')
    {
        if (GrenadeControl==None) { GrenadeControl=Spawn(class'KFVRGrenadeControl',self); if (GrenadeControl!=None) GrenadeControl.Initialize(self); }
        if (GrenadeControl!=None) GrenadeControl.UpdateControls();
        Gun.StopFire(0); Gun.StopFire(1); bFiring=False; return;
    }
    if (KFVRTrackedWelder(Gun)!=None)
    { KFVRTrackedWelder(Gun).UpdateControls(); bFiring=KFVRTrackedWelder(Gun).bWeldFiring; return; }
    if (Welder(Gun)!=None)
    { UpdateStockWelder(Welder(Gun)); return; }
    if (KFVRTrackedSyringe(Gun)!=None)
    { KFVRTrackedSyringe(Gun).UpdateControls(); bFiring=KFVRTrackedSyringe(Gun).bHealFiring; return; }
    if (Syringe(Gun)!=None)
    { UpdateStockSyringe(Syringe(Gun)); return; }
    if (KFVRTrackedKnife(Gun)!=None)
    {
        MuzzleLocation=Visual.Location+((Visual.TipLocal*Visual.DrawScale)>>GunRotation);
        KFVRTrackedKnife(Gun).UpdatePhysical(MuzzleLocation);
        if (bFiring) Gun.StopFire(0); bFiring=False; return;
    }
    if (class'KFVRPhysicalMelee'.static.IsPhysicalSwingWeapon(Gun))
    {
        if (PhysicalMelee==None) PhysicalMelee=Spawn(class'KFVRPhysicalMelee',self);
        if (PhysicalMelee!=None)
        {
            if (DualMelee!=None)
                PhysicalMelee.UpdateMelee(self, KFMeleeGun(Gun), Visual, False, DualMelee.bTwoHandedMelee, FMax(0.4, DualMelee.LastDomSpeedMul));
            else
                PhysicalMelee.Update(self, KFMeleeGun(Gun));
        }
        // Physical melee weapons swing strictly in 3D VR (never fire invisible flatscreen
        // eye-ray melee traces when squeezing Trigger or Trigger+Grip shaft-sliding!).
        if (bFiring) Gun.StopFire(0);
        bFiring=False;
        return;
    }
    else if (PhysicalMelee!=None) PhysicalMelee.ResetMotion();
    UpdateGenericReload(RealDelta);
    if (Level.NetMode == NM_Client && Gun != None && PC.Pawn.Weapon == Gun && Gun.ClientState != WS_ReadyToFire && !Gun.bIsReloading)
        Gun.ClientState = WS_ReadyToFire;
    if (DominantTrigger()<0.15) { bTriggerArmed=True; bDryClickLatched=False; }
    if (bTriggerArmed && !bHolstered && !IsUiPointerBlockingFire() && GenericReloadGun==None && DominantTrigger()>0.75)
    {
        if ((ChamberReload!=None && ChamberReload.Gun==Gun && !ChamberReload.CanFireNow())
            || (UniversalReload!=None && UniversalReload.Gun==Gun && !UniversalReload.CanFireNow()))
        {
            if (bFiring)
            {
                Gun.ClientStopFire(0);
                if (Level.NetMode == NM_Client && BodyReplica != None)
                    BodyReplica.ServerVRStopFire(Gun, 0);
                bFiring=False;
            }
            if (!bDryClickLatched)
            {
                bDryClickLatched=True;
                if (UniversalReload!=None && UniversalReload.Gun==Gun) UniversalReload.PlayFoley(UniversalReload.SndDryClick, 0.55);
                if (bCfgLeftHanded) PulseLeft(0.14, 12); else PulseRight(0.14, 12);
            }
        }
        else if (!bFiring)
        {
            if (Level.NetMode == NM_Client)
            {
                if (BodyReplica != None)
                {
                    ComputeRemoteServerAim(MuzzleLocation, AimRotation, RemoteAim, RemoteEyeZ);
                    BodyReplica.ServerVRAimedFire(Gun, 0, RemoteAim, RemoteEyeZ);
                    LastRemoteAimSendTime = Level.TimeSeconds;
                    bFiring = Gun.StartFire(0);
                }
                else
                {
                    Gun.ClientStartFire(0);
                    bFiring = (Gun.GetFireMode(0) != None && Gun.GetFireMode(0).bIsFiring);
                }
            }
            else
            {
                bFiring = Gun.StartFire(0);
            }
            if (bFiring && bGenericAimActive) PulseRight(0.35,28);
        }
        else if (Level.NetMode == NM_Client && BodyReplica != None && (Level.TimeSeconds - LastRemoteAimSendTime) >= 0.045)
        {
            ComputeRemoteServerAim(MuzzleLocation, AimRotation, RemoteAim, RemoteEyeZ);
            BodyReplica.ServerSetVRAim(RemoteAim, RemoteEyeZ);
            LastRemoteAimSendTime = Level.TimeSeconds;
        }
        // HuskGun charges while holding trigger -> rumble increases with charge!
        if (bFiring && HuskGun(Gun)!=None && Gun.GetFireMode(0)!=None && Gun.GetFireMode(0).HoldTime>0.1)
            PulseRight(FClamp(0.15+Gun.GetFireMode(0).HoldTime*0.35,0.15,0.85),20);
    }
    else if (bFiring)
    {
        // Always call ClientStopFire(0) (not client-only StopFire) so NM_Client sends ServerStopFire(0)
        // and never leaves FireMode[0].bIsFiring / bModeExclusive stuck on the server!
        Gun.ClientStopFire(0);
        if (HuskGun(Gun)!=None) PulseRight(0.65,45);
        else if (Level.NetMode == NM_Client && BodyReplica != None)
            BodyReplica.ServerVRStopFire(Gun, 0);
        bFiring=False;
    }
    // Offhand trigger drives stock alt-fire (M4203 underbarrel grenade, BoomStick both barrels,
    // SeekerSix salvo, NailGun/ZEDGun alt) while 2-handing, AND drives Medic Gun healing darts
    // BOTH 1-handed & 2-handed whenever offhand is not holding a grenade/syringe/mag/door!
    // (Medic Guns can ALSO fire darts 1-handed via Dominant Stick Click!)
    bTwoHandedNow = bSupportHeld || bPistolSupportHeld;
    bHasAltMode = (Gun != None && Gun.GetFireMode(1) != None && NoFire(Gun.GetFireMode(1)) == None);
    if (bGenericAimActive && OffhandTracked() && ManualReload==None
        && CanTriggerWeaponAltFire(bTwoHandedNow,
            (ChamberReload!=None && ChamberReload.bOpen)
            || (UniversalReload!=None && UniversalReload.ReservesOffhand())
            || (OffhandTools!=None && OffhandTools.IsHolding()),
            bHasAltMode,
            KFMedicGun(Gun) != None))
    {
        if (OffhandTrigger()<0.15) bAltTriggerArmed=True;
        if (bAltTriggerArmed && OffhandTrigger()>0.75)
        {
            if (ShotGunLightFire(Gun.GetFireMode(1))!=None)
            {
                if (!bAltFiring) { bAltFiring=True; ToggleFlashlight(); }
            }
            else if (KFMedicGun(Gun)!=None)
            {
                bGenericWantsAltFire=True;
                bAltTriggerArmed=False;
                bAltFiring=True;
                FireMedicGunDart(KFMedicGun(Gun));
            }
            else
            {
                bGenericWantsAltFire=True;
                if (!bAltFiring)
                {
                    if (Level.NetMode == NM_Client)
                    {
                        if (BodyReplica != None)
                        {
                            ComputeRemoteServerAim(MuzzleLocation, AimRotation, RemoteAim, RemoteEyeZ);
                            BodyReplica.ServerVRAimedFire(Gun, 1, RemoteAim, RemoteEyeZ);
                            LastRemoteAimSendTime = Level.TimeSeconds;
                            bAltFiring=Gun.StartFire(1);
                        }
                        else
                        {
                            Gun.ClientStartFire(1);
                            bAltFiring = (Gun.GetFireMode(1) != None && Gun.GetFireMode(1).bIsFiring);
                        }
                    }
                    else
                    {
                        bAltFiring=Gun.StartFire(1);
                    }
                    if (bAltFiring) { PulseRight(0.4,30); PulseLeft(0.3,22); }
                }
                else if (Level.NetMode == NM_Client && BodyReplica != None && (Level.TimeSeconds - LastRemoteAimSendTime) >= 0.045)
                {
                    ComputeRemoteServerAim(MuzzleLocation, AimRotation, RemoteAim, RemoteEyeZ);
                    BodyReplica.ServerSetVRAim(RemoteAim, RemoteEyeZ);
                    LastRemoteAimSendTime = Level.TimeSeconds;
                }
            }
        }
        else if (bAltFiring)
        {
            if (ShotGunLightFire(Gun.GetFireMode(1))==None && KFMedicGun(Gun)==None)
            {
                Gun.ClientStopFire(1);
                if (Level.NetMode == NM_Client && BodyReplica != None)
                    BodyReplica.ServerVRStopFire(Gun, 1);
            }
            bAltFiring=False;
        }
    }
    else if (bAltFiring)
    {
        if (Gun != None && ShotGunLightFire(Gun.GetFireMode(1))==None && KFMedicGun(Gun)==None)
        {
            Gun.ClientStopFire(1);
            if (Level.NetMode == NM_Client && BodyReplica != None)
                BodyReplica.ServerVRStopFire(Gun, 1);
        }
        bAltFiring=False;
    }
    UpdateGenericShotWatcher();
}
function Destroyed()
{
    local int I;
    ReleaseInput();
    if (MeleeTarget!=None) MeleeTarget.Destroy();
    if (StatusDisplay!=None) StatusDisplay.Destroy();
    if (WeaponWheel!=None) WeaponWheel.Destroy();
    if (VisorHUD!=None) VisorHUD.Destroy();
    if (HintTooltip!=None) HintTooltip.Destroy();
    if (AmmoSupply!=None) AmmoSupply.Destroy();
    if (Trader!=None) Trader.Destroy();
    if (VRMenu!=None) VRMenu.Destroy();
    if (Flashlight!=None) Flashlight.Destroy();
    if (HoloSight!=None) HoloSight.Destroy();
    if (ScopeLens!=None) ScopeLens.Destroy();
    if (DoorControl!=None) DoorControl.Destroy();
    if (HolsterProps!=None) HolsterProps.Destroy();
    if (WeaponEffects!=None) WeaponEffects.Destroy();
    if (OffhandTools!=None) OffhandTools.Destroy();
    if (LocalFullBody!=None) LocalFullBody.Destroy();
    if (BashAndPunch!=None) BashAndPunch.Destroy();
    if (GenericDual!=None) GenericDual.Destroy();
    if (DamageIndicator!=None) DamageIndicator.Destroy();
    if (VisualPolish!=None) VisualPolish.Destroy();
    if (ChamberReload!=None) ChamberReload.Destroy();
    if (UniversalReload!=None) UniversalReload.Destroy();
    if (PhysicalMelee!=None) PhysicalMelee.Destroy();
    if (DualMelee!=None) DualMelee.Destroy();
    if (GrenadeControl!=None) GrenadeControl.Destroy();
    for (I=0;I<InventoryCount;I++)
    { if (InventoryVisuals[I]!=None) InventoryVisuals[I].Destroy(); if (InventoryManuals[I]!=None) InventoryManuals[I].Destroy(); }
    if (LeftHand!=None) LeftHand.Destroy();
    if (RightHand!=None) RightHand.Destroy();
    Super.Destroyed();
}
defaultproperties
{
    bCfgHeadMove=True
    bCfgShowForearms=True
    bCfgHoloSights=True
    bCfgWristInside=False
    bCfgScopeSmoothing=True
    bCfgWheelSlowMo=False
    bCfgDualAutoReload=False
    bCfgHideBileBlood=True
    bCfgVisualPolish=True
    bCfgFbtEnabled=False
    CfgFbtWaistSlot=-1
    CfgFbtLFootSlot=-1
    CfgFbtRFootSlot=-1
    CfgVoiceMode=0
    CfgMicMode=0
    CfgVoiceRadiusM=28
    CfgSnapDegrees=30.0
    CfgSmoothSpeed=150.0
    CfgJoinAddress="127.0.0.1:7777"
    LastTraderTab=-1
    RigEditActiveSlot=-1
    RemoteRole=ROLE_None
    bAlwaysTick=True
}
