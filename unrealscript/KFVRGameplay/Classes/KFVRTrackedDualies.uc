class KFVRTrackedDualies extends Dualies;
var KFVRWeaponRig VRRig;
var KFVRDualFeedState Feed;
var KFVRDualBeltReload Belt;
var KFVRWeaponVisual LeftVisual;
var bool bLeftArmed,bRightArmed,bLeftFiring,bRightFiring,bLeftVisualFailed;
var int LeftLoaded,RightLoaded,LeftShots,RightShots,VRTotalAmmo,ReloadCompletions;
var float LeftRecoil,RightRecoil,LeftPitchDeg,LeftKickM,LeftYawDeg;
var bool bLeftHandReloading,bRightHandReloading,bLeftReloadEmpty,bRightReloadEmpty,bLeftHipDip,bRightHipDip;
var float LeftReloadElapsed,RightReloadElapsed,LeftReloadDur,RightReloadDur,LeftHipDwell,RightHipDwell,LastDwellTime;
var bool bLeftDwellTicked,bRightDwellTicked,bHasPrevDualDelta;
var int LeftManualStep,RightManualStep;
var float LeftStepTimer,RightStepTimer,LeftSlideSnap,RightSlideSnap,ManualStepIdleSec;
var bool bLeftBodyRackLatched,bRightBodyRackLatched;
var vector LeftBodyRackAnchor,RightBodyRackAnchor;
var vector PrevDualDelta;
var float DualClackTravel,DualClackCooldown;
var int LeftReloadStage,RightReloadStage;
var Sound SndMagOut,SndMagIn,SndSlide,SndDryClick;
var vector LeftMuzzle,LeftTraceStart,RightTraceStart,LeftTraceDirection,RightTraceDirection;
var rotator LeftAim;
function EnsureFeed()
{
    if (Belt!=None) { Belt.Reconcile(); return; }
    if (Feed==None) { Feed=new(None) class'KFVRDualFeedState'; Feed.Initialize(MagCapacity,MagAmmoRemaining); }
    LeftLoaded=Feed.LeftLoaded; RightLoaded=Feed.RightLoaded; VRTotalAmmo=AmmoAmount(0);
}
simulated function WeaponTick(float Delta)
{
    Super.WeaponTick(Delta); EnsureFeed();
    if (Belt!=None) return;
    Feed.Reconcile(MagAmmoRemaining);
    LeftLoaded=Feed.LeftLoaded; RightLoaded=Feed.RightLoaded; VRTotalAmmo=AmmoAmount(0);
}
function AddReloadedAmmo()
{
    if (Belt!=None) return;
    Super.AddReloadedAmmo(); EnsureFeed(); Feed.Reconcile(MagAmmoRemaining);
    LeftLoaded=Feed.LeftLoaded; RightLoaded=Feed.RightLoaded; ReloadCompletions++;
}
simulated function bool ConsumeAmmo(int Mode,float Load,optional bool bAmountNeededIsMax)
{
    local bool Result;
    EnsureFeed();
    if (Load>0 && ((Belt!=None && !Belt.Ammo.CanFire(Mode)) || (Belt==None && Feed.Loaded(Mode)<1))) return False;
    // Both modes deliberately use the same normal KF ammunition object.
    Result=Super.ConsumeAmmo(Mode,Load,bAmountNeededIsMax);
    if (Belt!=None)
    { if (Result && Load>0) Belt.Ammo.Consume(Mode); Belt.Publish(); return Result; }
    if (Result && Load>0) Feed.Consume(Mode);
    LeftLoaded=Feed.LeftLoaded; RightLoaded=Feed.RightLoaded;
    return Result;
}
exec function ReloadMeNow()
{
    if (Belt!=None) return;
    Super.ReloadMeNow();
}
simulated function bool AllowReload()
{
    if (Belt!=None) return False;
    return Super.AllowReload();
}
function StoreForSwitch()
{
    if (Belt!=None) Belt.StoreForSwitch(); ResetInput();
}
function ToggleBelt()
{
    local KFVRDualBeltReload NewBelt;
    if (VRRig==None || VRRig.Visual==None || LeftVisual==None || !VRRig.Visual.bTranslationCalibrated || !LeftVisual.bTranslationCalibrated || bIsReloading || VRRig.bHolstered) return;
    EnsureFeed();
    if (Belt!=None)
    {
        if (!Belt.CanDisable()) return;
        VRRig.Visual.PoseMagazine(True,False,vect(0,0,0),0);
        LeftVisual.PoseMagazine(True,False,vect(0,0,0),0); Belt.Destroy(); Belt=None;
    }
    else
    {
        NewBelt=Spawn(class'KFVRDualBeltReload',self);
        if (NewBelt==None) return;
        if (!NewBelt.Initialize(self)) { NewBelt.Destroy(); return; }
    }
    ResetInput(True); VRRig.PulseLeft(0.5,40);
}
function bool WantsFire(int Mode)
{
    if (VRRig==None || !VRRig.ActiveFor(self) || VRRig.bHolstered || VRRig.IsUiPointerBlockingFire()) return False;
    if (Mode==1) return !bLeftHandReloading && LeftManualStep==0 && bLeftArmed && (VRRig.Tracking.Flags & 1)!=0 && VRRig.Tracking.LeftTrigger>0.75;
    return !bRightHandReloading && RightManualStep==0 && bRightArmed && (VRRig.Tracking.Flags & 2)!=0 && VRRig.Tracking.RightTrigger>0.75;
}
function EnsureDualSounds()
{
    if (SndMagOut==None) SndMagOut=Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_000",class'Sound',True));
    if (SndMagIn==None) SndMagIn=Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_036",class'Sound',True));
    if (SndSlide==None) SndSlide=Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_049",class'Sound',True));
    if (SndDryClick==None) SndDryClick=Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick",class'Sound',True));
}
function bool IsManualDualMode()
{
    return Belt==None && VRRig!=None && !VRRig.UseClassicDualAutoReload();
}
function PressMagEject()
{
    local int Reserve;
    local bool bEjected;
    if (Belt!=None || VRRig==None) return;
    if (!IsManualDualMode()) { StartBothNeededReloads(); return; }
    EnsureFeed(); EnsureDualSounds();
    Reserve=Max(0,AmmoAmount(0)-Feed.Total());
    bEjected=False;
    if (RightManualStep==0 && Feed.RightLoaded<Feed.RightCapacity && Reserve>0)
    {
        RightManualStep=1; RightStepTimer=0.0; RightSlideSnap=0.0; bRightBodyRackLatched=False;
        StopFire(0); bRightFiring=False; bEjected=True; VRRig.PulseRight(0.34,22);
    }
    if (LeftManualStep==0 && Feed.LeftLoaded<Feed.LeftCapacity && Reserve>0)
    {
        LeftManualStep=1; LeftStepTimer=0.0; LeftSlideSnap=0.0; bLeftBodyRackLatched=False;
        StopFire(1); bLeftFiring=False; bEjected=True; VRRig.PulseLeft(0.34,22);
    }
    if (bEjected) { ManualStepIdleSec=0.0; PlayDualSound(SndMagOut,0.80); }
    else if (RightManualStep>0 || LeftManualStep>0) ManualStepIdleSec=FMax(ManualStepIdleSec,2.0);
}
function CompleteManualRack(bool bRackR, bool bRackL)
{
    local int AddR, AddL;
    if (VRRig==None || (!bRackR && !bRackL)) return;
    EnsureFeed(); EnsureDualSounds();
    class'KFVRGenericDualControl'.static.ComputeDualRackRefill(Feed.RightLoaded,Feed.RightCapacity,
        Feed.LeftLoaded,Feed.LeftCapacity,AmmoAmount(0),bRackR,bRackL,AddR,AddL);
    if (bRackR)
    {
        Feed.RightLoaded+=AddR; RightManualStep=0; RightStepTimer=0.0; RightSlideSnap=1.0; bRightBodyRackLatched=False;
        VRRig.PulseRight(0.46,28);
    }
    if (bRackL)
    {
        Feed.LeftLoaded+=AddL; LeftManualStep=0; LeftStepTimer=0.0; LeftSlideSnap=1.0; bLeftBodyRackLatched=False;
        VRRig.PulseLeft(0.46,28);
    }
    MagAmmoRemaining=Feed.Total();
    LeftLoaded=Feed.LeftLoaded; RightLoaded=Feed.RightLoaded;
    ManualStepIdleSec=0.0;
    PlayDualSound(SndSlide,0.90);
    ReloadCompletions++;
    VRRig.ReloadCount++;
    VRRig.DualManualCompletions++;
}
function PlayDualSound(Sound S, optional float Vol)
{
    if (S==None || VRRig==None || VRRig.PC==None || VRRig.PC.Pawn==None) return;
    if (Vol<=0.0) Vol=0.78;
    VRRig.PC.Pawn.PlaySound(S,SLOT_Misc,Vol,,120.0);
}
function StartHandReload(int Hand)
{
    local int Reserve;
    local float Dur, PerkMod;
    local KFPlayerReplicationInfo KFPRI;
    if (Belt!=None || VRRig==None) return;
    EnsureFeed();
    Reserve=Max(0,AmmoAmount(0)-Feed.Total());
    if (Reserve<=0) return;
    if (Hand==1)
    {
        if (bLeftHandReloading || Feed.LeftLoaded>=Feed.LeftCapacity) return;
    }
    else
    {
        if (bRightHandReloading || Feed.RightLoaded>=Feed.RightCapacity) return;
    }
    EnsureDualSounds();
    Dur=1.10;
    if (VRRig.PC!=None)
    {
        KFPRI=KFPlayerReplicationInfo(VRRig.PC.PlayerReplicationInfo);
        if (KFPRI!=None && KFPRI.ClientVeteranSkill!=None)
        {
            PerkMod=KFPRI.ClientVeteranSkill.static.GetReloadSpeedModifier(KFPRI,self);
            if (PerkMod>0.2) Dur=FClamp(Dur/PerkMod,0.55,1.80);
        }
    }
    if (Hand==1)
    {
        bLeftHandReloading=True; bLeftReloadEmpty=(Feed.LeftLoaded<=0);
        LeftReloadElapsed=0.0; LeftReloadDur=Dur; LeftReloadStage=0;
        StopFire(1); bLeftFiring=False;
        VRRig.PulseLeft(0.30,20);
    }
    else
    {
        bRightHandReloading=True; bRightReloadEmpty=(Feed.RightLoaded<=0);
        RightReloadElapsed=0.0; RightReloadDur=Dur; RightReloadStage=0;
        StopFire(0); bRightFiring=False;
        VRRig.PulseRight(0.30,20);
    }
    PlayDualSound(SndMagOut,0.75);
}
function StartBothNeededReloads()
{
    if (Belt!=None) return;
    EnsureFeed();
    if (Feed.RightLoaded<Feed.RightCapacity) StartHandReload(0);
    if (Feed.LeftLoaded<Feed.LeftCapacity) StartHandReload(1);
}
function UpdateOneHandReload(int Hand, float RealDelta)
{
    local float Phase;
    local int Stage, Add;
    local bool bEmpty;
    local KFVRWeaponVisual Vis;
    if (Hand==1)
    {
        if (!bLeftHandReloading)
        {
            if (LeftVisual!=None && LeftVisual.bDualAnimActive) LeftVisual.ClearDualReloadAnim();
            return;
        }
        Vis=LeftVisual; bEmpty=bLeftReloadEmpty;
        LeftReloadElapsed+=RealDelta;
        Phase=FClamp(LeftReloadElapsed/FMax(0.25,LeftReloadDur),0.0,1.0);
        Stage=LeftReloadStage;
    }
    else
    {
        if (!bRightHandReloading)
        {
            if (VRRig!=None && VRRig.Visual!=None && VRRig.Visual.bDualAnimActive) VRRig.Visual.ClearDualReloadAnim();
            return;
        }
        if (VRRig!=None) Vis=VRRig.Visual;
        bEmpty=bRightReloadEmpty;
        RightReloadElapsed+=RealDelta;
        Phase=FClamp(RightReloadElapsed/FMax(0.25,RightReloadDur),0.0,1.0);
        Stage=RightReloadStage;
    }
    if (Vis!=None) { Vis.ApplyDualReloadAnim(Phase,bEmpty); Vis.BoneRefresh(); }
    if (Stage<1 && Phase>=0.72)
    {
        Stage=1; PlayDualSound(SndMagIn,0.80);
        if (Hand==1) VRRig.PulseLeft(0.34,22); else VRRig.PulseRight(0.34,22);
    }
    else if (Stage<2 && Phase>=0.88)
    {
        Stage=2; PlayDualSound(SndSlide,0.82);
        if (Hand==1) VRRig.PulseLeft(0.40,26); else VRRig.PulseRight(0.40,26);
    }
    if (Hand==1) LeftReloadStage=Stage; else RightReloadStage=Stage;
    if (Phase>=1.0)
    {
        if (Vis!=None) { Vis.ClearDualReloadAnim(); Vis.BoneRefresh(); }
        if (Hand==1)
        {
            bLeftHandReloading=False;
            Add=class'KFVRGenericDualControl'.static.ComputeHandRefill(Feed.LeftLoaded,Feed.LeftCapacity,Feed.RightLoaded,AmmoAmount(0));
            Feed.LeftLoaded+=Add;
        }
        else
        {
            bRightHandReloading=False;
            Add=class'KFVRGenericDualControl'.static.ComputeHandRefill(Feed.RightLoaded,Feed.RightCapacity,Feed.LeftLoaded,AmmoAmount(0));
            Feed.RightLoaded+=Add;
        }
        MagAmmoRemaining=Feed.Total();
        LeftLoaded=Feed.LeftLoaded; RightLoaded=Feed.RightLoaded;
        ReloadCompletions++;
        if (VRRig!=None) VRRig.ReloadCount++;
    }
}
simulated function bool StartFire(int Mode)
{
    if (VRRig!=None && VRRig.ActiveFor(self) && !WantsFire(Mode)) return False;
    return Super.StartFire(Mode);
}
simulated event ClientStopFire(int Mode)
{
    if (WantsFire(Mode)) return;
    Super.ClientStopFire(Mode);
}
function AddOffhandKick(float Scale)
{
    LeftPitchDeg=FMin(LeftPitchDeg+7.5*Scale,24.0);
    LeftKickM=FMin(LeftKickM+0.026*Scale,0.085);
    LeftYawDeg=FClamp(LeftYawDeg+(FRand()-0.5)*2.2*Scale,-5.0,5.0);
    LeftRecoil=FMax(LeftRecoil,FMin(LeftKickM,0.05));
}
function ResetInput(optional bool KeepVisual)
{
    if (Belt!=None) Belt.Suspend();
    bLeftArmed=False; bRightArmed=False; bLeftFiring=False; bRightFiring=False;
    bLeftHandReloading=False; bRightHandReloading=False; bLeftHipDip=False; bRightHipDip=False;
    LeftManualStep=0; RightManualStep=0; LeftStepTimer=0.0; RightStepTimer=0.0;
    LeftSlideSnap=0.0; RightSlideSnap=0.0; ManualStepIdleSec=0.0;
    bLeftBodyRackLatched=False; bRightBodyRackLatched=False;
    LeftHipDwell=0.0; RightHipDwell=0.0; bLeftDwellTicked=False; bRightDwellTicked=False;
    bHasPrevDualDelta=False; DualClackTravel=0.0; DualClackCooldown=0.0;
    if (LeftVisual!=None) LeftVisual.ClearDualReloadAnim();
    if (VRRig!=None && VRRig.Visual!=None) VRRig.Visual.ClearDualReloadAnim();
    StopFire(0); StopFire(1); LeftRecoil=0; RightRecoil=0;
    LeftPitchDeg=0; LeftKickM=0; LeftYawDeg=0;
    if (!KeepVisual && LeftVisual!=None) LeftVisual.bHidden=True;
}
function PoseLeft(bool Equipped,float Delta)
{
    local vector Position,X,Y,Z;
    local rotator R;
    local float RealDelta, Decay;
    if (VRRig==None) return;
    RealDelta=FClamp(Delta/FMax(Level.TimeDilation,0.05),0.001,0.1);
    if (LeftVisual==None && !bLeftVisualFailed)
    {
        LeftVisual=Spawn(class'KFVRWeaponVisual',self);
        if (LeftVisual!=None)
        {
            LeftVisual.bOffhandGun=True;
            if (!LeftVisual.Initialize(self)) { LeftVisual.Destroy(); LeftVisual=None; bLeftVisualFailed=True; }
        }
    }
    if (LeftVisual==None) return;
    GetAxes(VRRig.GetTorsoRotation(),X,Y,Z);
    if (Equipped && !VRRig.bHolstered)
    {
        R=VRRig.Tracking.LeftRotation;
        if (LeftPitchDeg>0.01 || LeftKickM>0.0005)
        {
            R.Pitch+=int(LeftPitchDeg*182.044);
            R.Yaw+=int(LeftYawDeg*182.044);
            Position=VRRig.Tracking.LeftPosition-vector(R)*(LeftKickM*VRRig.Tracking.UnitsPerMetre);
        }
        else
        {
            R.Pitch+=int(LeftRecoil*20000);
            Position=VRRig.Tracking.LeftPosition-vector(R)*LeftRecoil*VRRig.Tracking.UnitsPerMetre;
        }
    }
    else
    { R=VRRig.GetTorsoRotation(); R.Pitch=-16384; Position=VRRig.DockPosition(1); }
    LeftVisual.PoseAt(Position,R,VRRig.Tracking.UnitsPerMetre);
    LeftVisual.UpdateFireBlowback(RealDelta, Belt!=None || bLeftHandReloading);
    if (Equipped && !VRRig.bHolstered && Belt==None)
    {
        if (!IsManualDualMode())
        {
            UpdateOneHandReload(0,RealDelta);
            UpdateOneHandReload(1,RealDelta);
        }
        LeftVisual.BoneRefresh();
    }
    LeftVisual.bHidden=!Equipped || VRRig.bHolstered || (VRRig.Tracking.Flags & 1)==0;
    LeftMuzzle=LeftVisual.Location+((LeftVisual.TipLocal*LeftVisual.DrawScale)>>R); LeftAim=R;
    Decay=FClamp(RealDelta*9.5,0.0,0.85);
    LeftPitchDeg=FMax(0.0,LeftPitchDeg*(1.0-Decay)-RealDelta*14.0);
    LeftKickM=FMax(0.0,LeftKickM*(1.0-Decay)-RealDelta*0.05);
    LeftYawDeg*=(1.0-Decay); if (Abs(LeftYawDeg)<0.05) LeftYawDeg=0.0;
    LeftRecoil=FMax(0,LeftRecoil-Delta*0.25); RightRecoil=FMax(0,RightRecoil-Delta*0.25);
}
function UpdateControls()
{
    local vector HipR, HipL, ChestPos, DirR, DirL, CurDelta, RightFwd, LeftFwd;
    local float Units, DistR, DistL, Dt, ClackStep, AnimR, AnimL;
    local bool bLeftTracked, bRightTracked;
    if (VRRig==None || !VRRig.ActiveFor(self) || VRRig.bHolstered || LeftVisual==None) { ResetInput(VRRig!=None && VRRig.bTracking && VRRig.bHolstered); return; }
    EnsureFeed();
    if (LastDwellTime>0.0 && Level.TimeSeconds>=LastDwellTime)
        Dt=FClamp((Level.TimeSeconds-LastDwellTime)/FMax(Level.TimeDilation,0.1),0.001,0.08);
    else Dt=0.016;
    LastDwellTime=Level.TimeSeconds;
    Units=VRRig.Tracking.UnitsPerMetre;
    bLeftTracked=(VRRig.Tracking.Flags & 1)!=0;
    bRightTracked=(VRRig.Tracking.Flags & 2)!=0;
    HipR=VRRig.DockPosition(0); HipL=VRRig.DockPosition(1); ChestPos=VRRig.ChestAmmoPosition();
    if (DualClackCooldown>0.0) DualClackCooldown=FMax(0.0,DualClackCooldown-Dt);

    if (IsManualDualMode())
    {
        bLeftHandReloading=False; bRightHandReloading=False;
        RightStepTimer+=Dt; LeftStepTimer+=Dt;
        RightSlideSnap=FMax(0.0,RightSlideSnap-Dt*8.5);
        LeftSlideSnap=FMax(0.0,LeftSlideSnap-Dt*8.5);
        if (RightManualStep>0 || LeftManualStep>0) ManualStepIdleSec+=Dt;
        else ManualStepIdleSec=0.0;

        // Step 2: Dip ejected pistol(s) to chest or hip pouch to insert fresh mags!
        if (RightManualStep==1 && RightStepTimer>=0.20 && bRightTracked)
        {
            if (class'KFVRGenericDualControl'.static.IsInDualPouchZone(VRRig.Tracking.RightPosition,ChestPos,HipR,HipL,Units))
            {
                RightManualStep=2; RightStepTimer=0.0; ManualStepIdleSec=0.0; bRightBodyRackLatched=False;
                EnsureDualSounds(); PlayDualSound(SndMagIn,0.84); VRRig.PulseRight(0.38,24);
            }
        }
        if (LeftManualStep==1 && LeftStepTimer>=0.20 && bLeftTracked)
        {
            if (class'KFVRGenericDualControl'.static.IsInDualPouchZone(VRRig.Tracking.LeftPosition,ChestPos,HipR,HipL,Units))
            {
                LeftManualStep=2; LeftStepTimer=0.0; ManualStepIdleSec=0.0; bLeftBodyRackLatched=False;
                EnsureDualSounds(); PlayDualSound(SndMagIn,0.84); VRRig.PulseLeft(0.38,24);
            }
        }

        // Step 3A: Slide the two 9mms along each other to rack slides!
        if ((RightManualStep==2 || LeftManualStep==2) && bLeftTracked && bRightTracked && DualClackCooldown<=0.0)
        {
            CurDelta=VRRig.Tracking.LeftPosition-VRRig.Tracking.RightPosition;
            if (bHasPrevDualDelta)
            {
                RightFwd=vector(VRRig.Tracking.RightRotation);
                LeftFwd=vector(VRRig.Tracking.LeftRotation);
                ClackStep=class'KFVRGenericDualControl'.static.MeasureDualClackTravel(PrevDualDelta,CurDelta,RightFwd,LeftFwd,Units);
                if (ClackStep>0.002) DualClackTravel+=ClackStep;
                else DualClackTravel=FMax(0.0,DualClackTravel-Dt*0.22);
                if (DualClackTravel>=0.045)
                {
                    DualClackTravel=0.0; DualClackCooldown=0.35;
                    CompleteManualRack(RightManualStep==2,LeftManualStep==2);
                }
            }
            PrevDualDelta=CurDelta; bHasPrevDualDelta=True;
        }
        else { bHasPrevDualDelta=False; DualClackTravel=0.0; }

        // Step 3B: Single-pistol body slide-rack fallback
        if (RightManualStep==2 && RightStepTimer>=0.16 && bRightTracked)
        {
            if (class'KFVRManualReload'.static.IsNearBodyRackZone(VRRig.Tracking.RightPosition,VRRig.Tracking.HeadPosition,VRRig.GetTorsoRotation(),Units))
            {
                if (!bRightBodyRackLatched) { bRightBodyRackLatched=True; RightBodyRackAnchor=VRRig.Tracking.RightPosition; }
                else if (Abs(((VRRig.Tracking.RightPosition-RightBodyRackAnchor) dot vector(VRRig.Tracking.RightRotation))/Units)>=0.060)
                    CompleteManualRack(True,False);
            }
            else bRightBodyRackLatched=False;
        }
        else bRightBodyRackLatched=False;

        if (LeftManualStep==2 && LeftStepTimer>=0.16 && bLeftTracked)
        {
            if (class'KFVRManualReload'.static.IsNearBodyRackZone(VRRig.Tracking.LeftPosition,VRRig.Tracking.HeadPosition,VRRig.GetTorsoRotation(),Units))
            {
                if (!bLeftBodyRackLatched) { bLeftBodyRackLatched=True; LeftBodyRackAnchor=VRRig.Tracking.LeftPosition; }
                else if (Abs(((VRRig.Tracking.LeftPosition-LeftBodyRackAnchor) dot vector(VRRig.Tracking.LeftRotation))/Units)>=0.060)
                    CompleteManualRack(False,True);
            }
            else bLeftBodyRackLatched=False;
        }
        else bLeftBodyRackLatched=False;

        AnimR=0.0;
        if (RightManualStep==1) AnimR=FClamp(RightStepTimer/0.20,0.0,1.0);
        else if (RightManualStep==2) AnimR=FClamp(RightStepTimer/0.16,0.0,1.0);
        if (VRRig.Visual!=None)
        {
            VRRig.Visual.ApplyDualManualPose(RightManualStep,AnimR,Feed.RightLoaded<=0,RightSlideSnap);
            VRRig.Visual.BoneRefresh();
        }
        AnimL=0.0;
        if (LeftManualStep==1) AnimL=FClamp(LeftStepTimer/0.20,0.0,1.0);
        else if (LeftManualStep==2) AnimL=FClamp(LeftStepTimer/0.16,0.0,1.0);
        if (LeftVisual!=None)
        {
            LeftVisual.ApplyDualManualPose(LeftManualStep,AnimL,Feed.LeftLoaded<=0,LeftSlideSnap);
            LeftVisual.BoneRefresh();
        }
    }
    else
    {
        LeftManualStep=0; RightManualStep=0; LeftSlideSnap=0.0; RightSlideSnap=0.0; ManualStepIdleSec=0.0;
        // Classic Auto mode: deliberate per-hand hip-dip or chest-pouch hold reload
        if (Belt==None && Max(0,AmmoAmount(0)-Feed.Total())>0)
        {
            if (bRightTracked && !bRightHandReloading && Feed.RightLoaded<Feed.RightCapacity)
            {
                DirR=vector(VRRig.Tracking.RightRotation);
                DistR=VSize(VRRig.Tracking.RightPosition-HipR);
                if ((DistR<0.18*Units && DirR.Z<-0.68) || (VSize(VRRig.Tracking.RightPosition-ChestPos)<0.15*Units && VRRig.Tracking.RightGrip>0.70))
                {
                    if (!bRightHipDip)
                    {
                        RightHipDwell=class'KFVRGenericDualControl'.static.AdvanceReloadDwell(RightHipDwell,True,Dt);
                        if (RightHipDwell>=0.15 && !bRightDwellTicked) { bRightDwellTicked=True; VRRig.PulseRight(0.14,10); }
                        if (RightHipDwell>=0.45) { bRightHipDip=True; RightHipDwell=0.0; bRightDwellTicked=False; StartHandReload(0); }
                    }
                }
                else
                {
                    RightHipDwell=0.0; bRightDwellTicked=False;
                    if (DistR>0.24*Units) bRightHipDip=False;
                }
            }
            else if (!bRightHandReloading) { RightHipDwell=0.0; bRightDwellTicked=False; bRightHipDip=False; }
            if (bLeftTracked && !bLeftHandReloading && Feed.LeftLoaded<Feed.LeftCapacity)
            {
                DirL=vector(VRRig.Tracking.LeftRotation);
                DistL=VSize(VRRig.Tracking.LeftPosition-HipL);
                if ((DistL<0.18*Units && DirL.Z<-0.68) || (VSize(VRRig.Tracking.LeftPosition-ChestPos)<0.15*Units && VRRig.Tracking.LeftGrip>0.70))
                {
                    if (!bLeftHipDip)
                    {
                        LeftHipDwell=class'KFVRGenericDualControl'.static.AdvanceReloadDwell(LeftHipDwell,True,Dt);
                        if (LeftHipDwell>=0.15 && !bLeftDwellTicked) { bLeftDwellTicked=True; VRRig.PulseLeft(0.14,10); }
                        if (LeftHipDwell>=0.45) { bLeftHipDip=True; LeftHipDwell=0.0; bLeftDwellTicked=False; StartHandReload(1); }
                    }
                }
                else
                {
                    LeftHipDwell=0.0; bLeftDwellTicked=False;
                    if (DistL>0.24*Units) bLeftHipDip=False;
                }
            }
            else if (!bLeftHandReloading) { LeftHipDwell=0.0; bLeftDwellTicked=False; bLeftHipDip=False; }
        }
        // Classic Auto mode slide-clack bonus
        if (Belt==None && bLeftTracked && bRightTracked && DualClackCooldown<=0.0)
        {
            CurDelta=VRRig.Tracking.LeftPosition-VRRig.Tracking.RightPosition;
            if (bHasPrevDualDelta)
            {
                RightFwd=vector(VRRig.Tracking.RightRotation);
                LeftFwd=vector(VRRig.Tracking.LeftRotation);
                ClackStep=class'KFVRGenericDualControl'.static.MeasureDualClackTravel(PrevDualDelta,CurDelta,RightFwd,LeftFwd,Units);
                if (ClackStep>0.002) DualClackTravel+=ClackStep;
                else DualClackTravel=FMax(0.0,DualClackTravel-Dt*0.25);
                if (DualClackTravel>=0.050)
                {
                    DualClackTravel=0.0; DualClackCooldown=0.45;
                    if (bRightHandReloading || bLeftHandReloading)
                    {
                        if (bRightHandReloading) { RightReloadElapsed=RightReloadDur; UpdateOneHandReload(0,0.01); }
                        if (bLeftHandReloading)  { LeftReloadElapsed=LeftReloadDur; UpdateOneHandReload(1,0.01); }
                        EnsureDualSounds(); PlayDualSound(SndSlide,0.90);
                        VRRig.PulseLeft(0.44,28); VRRig.PulseRight(0.44,28);
                    }
                    else if (Max(0,AmmoAmount(0)-Feed.Total())>0 && (Feed.RightLoaded<Feed.RightCapacity || Feed.LeftLoaded<Feed.LeftCapacity))
                    {
                        StartBothNeededReloads();
                        EnsureDualSounds(); PlayDualSound(SndSlide,0.85);
                        VRRig.PulseLeft(0.40,26); VRRig.PulseRight(0.40,26);
                    }
                }
            }
            PrevDualDelta=CurDelta; bHasPrevDualDelta=True;
        }
        else { bHasPrevDualDelta=False; DualClackTravel=0.0; }
    }

    if ((VRRig.Tracking.Flags & 1)==0) { bLeftArmed=False; StopFire(1); bLeftFiring=False; }
    else if (VRRig.Tracking.LeftTrigger<0.15) bLeftArmed=True;
    else if (bLeftArmed && LeftManualStep!=0 && VRRig.Tracking.LeftTrigger>0.75)
    {
        bLeftArmed=False; ManualStepIdleSec=FMax(ManualStepIdleSec,2.0);
        EnsureDualSounds(); PlayDualSound(SndDryClick,0.55); VRRig.PulseLeft(0.14,12);
    }
    if ((VRRig.Tracking.Flags & 2)==0) { bRightArmed=False; StopFire(0); bRightFiring=False; }
    else if (VRRig.Tracking.RightTrigger<0.15) bRightArmed=True;
    else if (bRightArmed && RightManualStep!=0 && VRRig.Tracking.RightTrigger>0.75)
    {
        bRightArmed=False; ManualStepIdleSec=FMax(ManualStepIdleSec,2.0);
        EnsureDualSounds(); PlayDualSound(SndDryClick,0.55); VRRig.PulseRight(0.14,12);
    }
    if (WantsFire(0)) { if (!bRightFiring) bRightFiring=StartFire(0); }
    else if (bRightFiring) { StopFire(0); bRightFiring=False; }
    if (WantsFire(1)) { if (!bLeftFiring) bLeftFiring=StartFire(1); }
    else if (bLeftFiring) { StopFire(1); bLeftFiring=False; }
}
simulated function vector GetEffectStart()
{
    if (VRRig!=None && VRRig.ActiveFor(self))
    {
        if (VSize(VRRig.LastTraceStart)>1.0) return VRRig.LastTraceStart;
        return VRRig.MuzzleLocation;
    }
    return Super.GetEffectStart();
}
simulated event RenderOverlays(Canvas Canvas)
{
    if (VRRig==None || !VRRig.ActiveFor(self)) Super.RenderOverlays(Canvas);
}
simulated function Destroyed()
{
    ResetInput(); if (Belt!=None) Belt.Destroy(); if (LeftVisual!=None) LeftVisual.Destroy(); Super.Destroyed();
}
defaultproperties
{
    FireModeClass(0)=class'KFVRDualFire'
    FireModeClass(1)=class'KFVRDualFire'
    bReduceMagAmmoOnSecondaryFire=True
}
