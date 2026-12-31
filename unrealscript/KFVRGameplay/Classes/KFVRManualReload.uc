// All gestures execute once on the ordinary rig Tick. Rendering only poses bones.
class KFVRManualReload extends Info;
var KFVRWeaponRig Rig;
var KFWeapon Gun;
var KFVRMagazineState Ammo;
var KFVRMagazineInsertion Insertion;
var KFVRMagazineGuide Guide;
var KFVRMagazinePull MagazinePull;
var bool bMagazineGuided,bMagazinePullHeld,bMagazineSeatHeld,bGuideRearmPending;
var vector MagazinePalmWorld,SocketPalm,FreeMagazineRoot,PullClearancePalm;
var rotator MagazinePalmRotation;
var float GuideRailDepth,PullProgress,PullDistance,PullDeepestPalm;
var int GuideCaptureCount,GuideCancelCount,PullGrabCount,PullRemoveCount;
var KFVRActionRail ActionRail;
var vector ActionPalmWorld,ActionPalmX,ActionPalmY,ActionPalmZ;
var rotator ActionPalmRotation;
var bool bEjectedVisible,bEjectedGrounded;
var vector EjectedPosition,EjectedVelocity;
var rotator EjectedRotation;
var float EjectedAge;
var int EjectedVisualCount;
var vector InsertionPosition;
var float InsertionProgress,InsertionLastDelta,InsertionLastDistance;
var int InsertionSpeedRejects,InsertionGapRejects;
var bool bInsertionApproached;
var bool bLeftArmed,bLeftPrevious,bSlideHeld,bRecoveryPending,bFeedArmedNotified,bBodyRackLatched;
var float PeakSlideProgress;
var vector BodyRackAnchor;
var Sound SlideRackSound, SlideBackSound, MagOutSound, MagInSound;
var KFVRHeldMagActor FlickMagActor;
var bool bFlickMagInit;
var float MagFlickCooldown;
var int HeldInterruptions,RecoveryStowCount;
var vector MagWell,SlideLocation,BeltLocation,SupplyLocation,MagazineWorld,MagazineTarget;
var int ChestGrabCount,ChestStowCount;
var float MagazineError,SlideTravel,MagazineDirectionDot,MagazineAlignment;
var int EjectCount,GrabCount,SeatCount,StowCount,DropCount,RackCount;
var int LoadedRounds,OwnedRounds,SpentRounds,DiscardedRounds,HeldMagazine,InsertedMagazine,Revision;
var bool bChambered,bValid;
var int CurrentCapacity,InsertedCapacity,HeldCapacity,CapacityChanges;
function bool Initialize(KFVRWeaponRig R,KFWeapon W)
{
    if (W==None || class'KFVRWeaponProfile'.static.Manual(W)!=None || W.bIsReloading) return False;
    if (R==None || R.Visual==None || !R.Visual.ManualReloadReady()) return False;
    Rig=R; Gun=W; Ammo=new class'KFVRMagazineState';
    Insertion=new class'KFVRMagazineInsertion';
    Guide=new class'KFVRMagazineGuide'; MagazinePull=new class'KFVRMagazinePull';
    if (R.Visual.ManualActionReady()) ActionRail=new class'KFVRActionRail';
    if (!Ammo.Initialize(W.MagCapacity,W.MagAmmoRemaining,W.AmmoAmount(0))) return False;
    class'KFVRWeaponProfile'.static.BindManual(Gun,self); Publish(); return True;
}
function Publish()
{
    if (Gun==None || Ammo==None) return;
    Gun.ClientForceAmmoUpdate(0,Ammo.Total()); Gun.MagAmmoRemaining=Ammo.Loaded();
    LoadedRounds=Ammo.Loaded(); OwnedRounds=Ammo.Total(); SpentRounds=Ammo.Spent;
    DiscardedRounds=Ammo.Discarded; HeldMagazine=Ammo.Held; InsertedMagazine=Ammo.Inserted;
    Revision=Ammo.Revision; bChambered=Ammo.bChamber; bValid=Ammo.Valid(); SlideTravel=Ammo.Travel;
    CurrentCapacity=Ammo.Capacity; InsertedCapacity=0; HeldCapacity=0;
    if (Ammo.Inserted>0) InsertedCapacity=Ammo.GetMagazineCapacity(Ammo.Inserted);
    if (Ammo.Held>0) HeldCapacity=Ammo.GetMagazineCapacity(Ammo.Held);
}
function Reconcile()
{
    local int PreviousCapacity;
    if (Gun==None || Ammo==None) return;
    // Stock WeaponTick updates perk capacity. Existing magazine identities keep
    // their rounds/limits; only subsequently supplied magazines use this value.
    PreviousCapacity=Ammo.Capacity;
    if (Ammo.SetCapacity(Gun.MagCapacity) && PreviousCapacity!=Ammo.Capacity) CapacityChanges++;
    Ammo.ReconcileTotal(Gun.AmmoAmount(0)); Publish();
}
function Suspend()
{
    local bool ResetPose;
    ResetPose=bEjectedVisible || bSlideHeld || bMagazineGuided || bMagazinePullHeld || (Ammo!=None && Ammo.Held>0);
    bLeftArmed=False; bLeftPrevious=False; bEjectedVisible=False;
    if (Insertion!=None) Insertion.Reset();
    if (Guide!=None)
    { Guide.Reset(); GuideCaptureCount=Guide.CaptureCount; GuideCancelCount=Guide.CancelCount; }
    if (MagazinePull!=None) MagazinePull.Cancel();
    bMagazineGuided=False; bMagazinePullHeld=False; bMagazineSeatHeld=False; bGuideRearmPending=False;
    GuideRailDepth=0; PullProgress=0; PullDistance=0;
    if (ActionRail!=None) ActionRail.Cancel();
    InsertionProgress=0; bInsertionApproached=False;
    if (Ammo!=None && Ammo.Held>0)
    {
        if (!bRecoveryPending) HeldInterruptions++;
        bRecoveryPending=True;
    }
    // Tracking loss cancels the grab without completing a feed transition.
    if (bSlideHeld)
    { Ammo.bFeedArmed=False; Ammo.bExtracted=False; Ammo.Travel=0; bSlideHeld=False; PeakSlideProgress=0; bFeedArmedNotified=False; Publish(); }
    if (FlickMagActor!=None) FlickMagActor.bHidden=True;
    MagFlickCooldown=0.0;
    // The gun stays visible through offhand-only loss. Clear the actual bone
    // overrides as well as state: no frozen dropped magazine or pulled slide.
    if (ResetPose && Ammo!=None && Rig!=None && Rig.Gun==Gun && Rig.Visual!=None)
        Rig.Visual.PoseMagazine(Ammo.Inserted>0,False,vect(0,0,0),Ammo.Travel);
}
function StoreForSwitch()
{
    Reconcile(); Suspend();
    if (Ammo.Held>0 && Ammo.Stow()) StowCount++;
    if (Rig.Visual!=None) Rig.Visual.PoseMagazine(Ammo.Inserted>0,False,vect(0,0,0),Ammo.Travel);
    Publish();
}
function bool CanDisable() { return Ammo!=None && Ammo.Held==0 && Ammo.Inserted>0 && !bSlideHeld && !bMagazinePullHeld && !bMagazineSeatHeld && Ammo.Travel<=0.1; }
function EjectMagazine()
{
    local bool Catch;
    if (Gun!=Rig.Gun || Rig.bHolstered) return;
    // The release button must remain usable while the other hand is on the
    // action. Cancel that grasp without completing a feed, then evaluate catch.
    if (bSlideHeld) Suspend();
    MagWell=Rig.Visual.MagazineRest();
    Catch=(Rig.Tracking.Flags & 1)!=0 && Rig.Tracking.LeftGrip>0.55
        && (bMagazinePullHeld || VSize(Rig.Visual.HeldMagazinePosition(Rig.Tracking.LeftPosition,Rig.Tracking.LeftRotation)-MagWell)<0.16*Rig.Tracking.UnitsPerMetre);
    if (Ammo.Eject(Catch))
    {
        EjectCount++; Insertion.Reset(); Guide.Reset(); MagazinePull.Cancel();
        bMagazinePullHeld=False; bMagazineGuided=False; bMagazineSeatHeld=False; bGuideRearmPending=False;
        PlayMagOutAudio();
        Rig.PulseRight(0.3,20);
        if (!Catch) BeginEjectedVisual(MagWell,Rig.Visual.Rotation);
        Publish();
    }
}
// The native magazine bone presents a discarded part briefly in world space.
// It carries no ammunition or pickup authority; a new held/seated part replaces
// this transient presentation. Floor contact prevents it falling through BSP.
function BeginEjectedVisual(vector Position,rotator Orientation)
{
    local vector DropVel;
    DropVel = (-(Rig.Visual.InsertionAxis >> Orientation) * 0.65 - vect(0, 0, 0.25)) * Rig.Tracking.UnitsPerMetre;
    if (class'KFVRDroppedMag'.static.SpawnForVisual(self, Rig.Visual, Position, Orientation, DropVel, Rig.Tracking.UnitsPerMetre, True, False) != None)
    {
        // Independent physical dropped mag stays on the ground for 15s even while loading a fresh mag!
        bEjectedVisible = False;
        bEjectedGrounded = False;
        EjectedVisualCount++;
        return;
    }
    EjectedPosition=Position; EjectedRotation=Orientation;
    EjectedVelocity=(-(Rig.Visual.InsertionAxis>>Orientation)*0.6)*Rig.Tracking.UnitsPerMetre;
    EjectedAge=0; bEjectedVisible=True; bEjectedGrounded=False; EjectedVisualCount++;
}
function UpdateEjectedVisual(float Delta)
{
    local vector Next,HitLocation,HitNormal;
    local Actor Hit;
    if (!bEjectedVisible) return;
    EjectedAge+=Delta;
    if (Ammo.Held>0 || Ammo.Inserted>0 || EjectedAge>2.5) { bEjectedVisible=False; return; }
    if (bEjectedGrounded) return;
    Delta=FClamp(Delta,0,0.1);
    Next=EjectedPosition+EjectedVelocity*Delta;
    EjectedVelocity.Z-=9.81*Rig.Tracking.UnitsPerMetre*Delta;
    Hit=Trace(HitLocation,HitNormal,Next,EjectedPosition,False);
    if (Hit!=None) { Next=HitLocation+HitNormal*0.008*Rig.Tracking.UnitsPerMetre; bEjectedGrounded=True; }
    EjectedPosition=Next;
}
function bool ActionInReach()
{
    return Rig!=None && Ammo!=None && Ammo.Held==0
        && (Rig.Tracking.Flags & 3)==3 && (Rig.Tracking.Flags & 32)==0
        && Rig.Visual!=None && Rig.Visual.ManualActionReady()
        && VSize(Rig.Tracking.LeftPosition-Rig.Visual.ManualActionPoint(Ammo.Travel))<0.135*Rig.Tracking.UnitsPerMetre;
}
function bool MagazinePullInReach()
{
    local vector Root,Palm;
    if (Rig==None || Ammo==None || Ammo.Held>0 || Ammo.Inserted<=0 || bSlideHeld
        || (Rig.Tracking.Flags & 3)!=3 || (Rig.Tracking.Flags & 32)!=0
        || Rig.Visual==None || Rig.Visual.MagazineGrip==None
        || !class'KFVRWeaponProfile'.static.SupportsMagazinePull(Gun)) return False;
    Root=Rig.Visual.MagazineRestAt(Rig.Tracking.RightPosition,Rig.Tracking.RightRotation,Rig.Tracking.UnitsPerMetre);
    Palm=Rig.Visual.MagazinePalmPosition(Root,Rig.Tracking.RightRotation,Rig.Tracking.UnitsPerMetre);
    return VSize(Rig.Tracking.LeftPosition-Palm)<0.10*Rig.Tracking.UnitsPerMetre;
}
// The same installed socket basis is used for every profile. Mechanics use raw
// controller aim before recoil; only this final presentation follows the gun.
function GuideMagazinePose(float Depth)
{
    local vector P;
    P.Z=Depth; GuideRailDepth=Depth;
    MagazineTarget=Rig.Visual.MagazineSocketWorld(P,Rig.Tracking.UnitsPerMetre);
    MagazinePalmRotation=Rig.Visual.Rotation;
    MagazinePalmWorld=Rig.Visual.MagazinePalmPosition(MagazineTarget,MagazinePalmRotation);
    bMagazineGuided=True;
}
function CaptureActionPalm()
{
    // A single conventional overhand pose replaces arbitrary approach angles.
    // This authored profile frame uses the native hand's measured conventions.
    GetAxes(class'KFVRWeaponProfile'.static.ActionPalmFrame(Gun),ActionPalmX,ActionPalmY,ActionPalmZ);
}
function UpdateActionPalm()
{
    if (!bSlideHeld) return;
    ActionPalmWorld=Rig.Visual.ManualActionPoint(Ammo.Travel);
    ActionPalmRotation=OrthoRotation(ActionPalmX>>Rig.Visual.Rotation,ActionPalmY>>Rig.Visual.Rotation,ActionPalmZ>>Rig.Visual.Rotation);
}
// Chest is the visible primary supply. Keep the old belt reach as a secondary
// stow/supply zone for existing users and isolated legacy diagnostics.
function vector CurrentSupplyLocation()
{
    if (Rig!=None) return Rig.ChestAmmoPosition();
    return class'KFVRAmmoSupplyState'.static.ChestPosition(Rig.Tracking.HeadPosition,
        Rig.GetTorsoRotation(),Rig.Tracking.UnitsPerMetre);
}
function bool NearSupply(vector Point)
{
    local float RadM;
    RadM = 0.22;
    if (Rig != None) RadM = Rig.GetSlotRadius(7);
    return VSize(Point-CurrentSupplyLocation())<RadM*Rig.Tracking.UnitsPerMetre;
}
// Current body-space belt position is shared by intent reservation and acquisition.
function vector CurrentBeltLocation()
{
    local vector X,Y,Z;
    GetAxes(Rig.GetTorsoRotation(),X,Y,Z);
    return Rig.Tracking.HeadPosition+(-Y*0.2-Z*0.60+X*0.12)*Rig.Tracking.UnitsPerMetre;
}
function bool SupportsMagFlick()
{
    return Gun!=None && class'KFVRWeaponProfile'.static.SupportsOffhand(Gun);
}
// Read-only: support must yield before it can rotate the weapon or choose a hand
// grasp. Reserve a fresh belt attempt even if supply is empty; never mutate the
// magazine ledger speculatively while deciding which interaction owns the hand.
function bool ReservesOffhand()
{
    if (Rig==None || Ammo==None || Gun!=Rig.Gun || Rig.bRigEditMode) return False;
    if (Rig.OffhandTools!=None && Rig.OffhandTools.IsHolding()) return False;
    if (Ammo.Held>0 || bSlideHeld || bMagazinePullHeld || bMagazineSeatHeld || (Rig.Tracking.Flags & 32)!=0) return True;
    if (bLeftArmed && Rig.Tracking.LeftGrip>0.7 && !bLeftPrevious && ActionInReach()) return True;
    if (bLeftArmed && Rig.Tracking.LeftGrip>0.7 && !bLeftPrevious && MagazinePullInReach()) return True;
    return bLeftArmed && Rig.Tracking.LeftGrip>0.7 && !bLeftPrevious && (Ammo.Inserted==0 || SupportsMagFlick())
        && (NearSupply(Rig.Tracking.LeftPosition) || VSize(Rig.Tracking.LeftPosition-CurrentBeltLocation())<0.18*Rig.Tracking.UnitsPerMetre);
}
static function bool ShouldCompleteSlideRack(bool bArmed, float PeakProgress)
{
    return bArmed || PeakProgress >= 0.65;
}
// Action-hero 1-handed pistol slide rack against body/chest/hip/shoulder zone!
static function bool IsNearBodyRackZone(vector GunPos, vector HeadPos, rotator TorsoRot, float Units)
{
    local vector RelM;
    if (Units < 1.0) return False;
    RelM = ((GunPos - HeadPos) << TorsoRot) / Units;
    return RelM.X >= -0.08 && RelM.X <= 0.28 && Abs(RelM.Y) <= 0.28 && RelM.Z >= -0.74 && RelM.Z <= -0.12;
}
// Action-hero dual-pistol slide-against-each-other racking gesture:
// Returns incremental slide travel (metres) when two pistols are touching (< 15cm) and sliding along SlideAxis!
static function float MeasureDualSlideClackStep(vector PrevDelta, vector CurDelta, vector SlideAxis, float Units)
{
    local float DistNow, DistPrev;
    if (Units < 1.0 || VSize(SlideAxis) < 0.1) return 0.0;
    DistNow = VSize(CurDelta) / Units;
    DistPrev = VSize(PrevDelta) / Units;
    if (DistNow > 0.155 || DistPrev > 0.175) return 0.0;
    return Abs(((CurDelta - PrevDelta) dot Normal(SlideAxis)) / Units);
}
function EnsureReloadSounds()
{
    if (Gun==None) return;
    if (MagOutSound==None)
    {
        if (KFVRTrackedSCAR(Gun)!=None)
            MagOutSound=Sound(DynamicLoadObject("KF_SCARSnd.SCAR_Reload_014",class'Sound',True));
        else if (KFVRTrackedBullpup(Gun)!=None)
            MagOutSound=Sound(DynamicLoadObject("KF_BullpupSnd.Bullpup_Reload_013",class'Sound',True));
        else if (KFVRTrackedMK23(Gun)!=None)
            MagOutSound=Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ClipRelease",class'Sound',True));
        else if (KFVRTrackedDeagle(Gun)!=None)
            MagOutSound=Sound(DynamicLoadObject("KF_HandcannonSnd.50AE_Reload_011",class'Sound',True));
        if (MagOutSound==None)
            MagOutSound=Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_026",class'Sound',True));
        if (MagOutSound==None)
            MagOutSound=Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Mag_Eject",class'Sound',True));
    }
    if (MagInSound==None)
    {
        if (KFVRTrackedSCAR(Gun)!=None)
            MagInSound=Sound(DynamicLoadObject("KF_SCARSnd.SCAR_Reload_059",class'Sound',True));
        else if (KFVRTrackedBullpup(Gun)!=None)
            MagInSound=Sound(DynamicLoadObject("KF_BullpupSnd.Bullpup_Reload_042",class'Sound',True));
        else if (KFVRTrackedMK23(Gun)!=None)
            MagInSound=Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ClipInsert",class'Sound',True));
        else if (KFVRTrackedDeagle(Gun)!=None)
            MagInSound=Sound(DynamicLoadObject("KF_HandcannonSnd.50AE_Reload_043",class'Sound',True));
        if (MagInSound==None)
            MagInSound=Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_036",class'Sound',True));
        if (MagInSound==None)
            MagInSound=Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Mag_Insert",class'Sound',True));
    }
    if (SlideBackSound==None)
    {
        if (KFVRTrackedMK23(Gun)!=None || KFVRTrackedSingle(Gun)!=None)
            SlideBackSound=Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ChamberBack",class'Sound',True));
        if (SlideBackSound==None)
            SlideBackSound=Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Bolt_Back",class'Sound',True));
    }
    if (SlideRackSound==None)
    {
        if (KFVRTrackedSCAR(Gun)!=None)
            SlideRackSound=Sound(DynamicLoadObject("KF_SCARSnd.SCAR_Reload_074",class'Sound',True));
        if (SlideRackSound==None && KFVRTrackedSCAR(Gun)!=None)
            SlideRackSound=Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Bolt_Forward",class'Sound',True));
        if (SlideRackSound==None && KFVRTrackedBullpup(Gun)!=None)
            SlideRackSound=Sound(DynamicLoadObject("KF_BullpupSnd.Bullpup_Select",class'Sound',True));
        if (SlideRackSound==None && KFVRTrackedBullpup(Gun)!=None)
            SlideRackSound=Sound(DynamicLoadObject("KF_M4RifleSnd.WEP_M4_Foley_Bolt_Forward",class'Sound',True));
        if (SlideRackSound==None && KFVRTrackedDeagle(Gun)!=None)
            SlideRackSound=Sound(DynamicLoadObject("KF_HandcannonSnd.50AE_Reload_055",class'Sound',True));
        if (SlideRackSound==None && KFVRTrackedMK23(Gun)!=None)
            SlideRackSound=Sound(DynamicLoadObject("KF_MK23Snd.Mk23_ChamberForward",class'Sound',True));
        if (SlideRackSound==None)
            SlideRackSound=Sound(DynamicLoadObject("KF_9MMSnd.9mm_Single_Reload_049",class'Sound',True));
    }
}
function PlayMagOutAudio()
{
    EnsureReloadSounds();
    if (Rig!=None && MagOutSound!=None) Rig.PlayReloadAudio(MagOutSound,0.92);
}
function PlayMagInAudio()
{
    EnsureReloadSounds();
    if (Rig!=None && MagInSound!=None) Rig.PlayReloadAudio(MagInSound,0.95);
}
function PlaySlideRackAudio()
{
    if (Gun==None) return;
    EnsureReloadSounds();
    if (Rig!=None && SlideRackSound!=None)
        Rig.PlayReloadAudio(SlideRackSound,1.15);
    else if (SlideRackSound!=None)
        Gun.PlayOwnedSound(SlideRackSound,SLOT_None,3.2,,600.0,,False);
    else if (Rig!=None && Gun.SelectSound!=None)
        Rig.PlayReloadAudio(Gun.SelectSound,1.0);
}
function PlayBodyRackAudio()
{
    if (Gun==None) return;
    EnsureReloadSounds();
    if (Rig!=None && SlideBackSound!=None)
        Rig.PlayReloadAudio(SlideBackSound,1.10);
    PlaySlideRackAudio();
}
// Real-gun thumb slide-release: pressing Reload (B) while slide is locked back
// on a freshly seated magazine drops the slide and chambers immediately instead
// of accidentally ejecting the fresh magazine.
function bool ReleaseSlideStop()
{
    if (Rig==None || Gun!=Rig.Gun || Rig.bHolstered || Ammo==None || bSlideHeld) return False;
    if (!Ammo.bSlideLocked || Ammo.Inserted<=0 || Ammo.bChamber || Ammo.GetMagazineRounds(Ammo.Inserted)<=0) return False;
    MoveAction(1.0);
    MoveAction(0.0);
    if (Rig.Visual!=None)
        Rig.Visual.PoseMagazine(Ammo.Inserted>0,False,vect(0,0,0),Ammo.Travel);
    Publish();
    return True;
}
// Count a complete installed action return whether the player releases the knob
// or guides it forward while still gripping it. Cancellation never calls here.
function MoveAction(float Travel)
{
    local bool WasArmed;
    WasArmed=Ammo.bFeedArmed; Ammo.MoveSlide(Travel);
    if (!WasArmed && Ammo.bFeedArmed && !bFeedArmedNotified)
    {
        bFeedArmedNotified=True;
        Rig.PulseLeft(0.30,16);
        Rig.PulseRight(0.20,12);
    }
    if (WasArmed && !Ammo.bFeedArmed && Ammo.Travel<=0.1)
    {
        RackCount++;
        PlaySlideRackAudio();
        Rig.PulseLeft(0.38,22);
        Rig.PulseRight(0.30,18);
    }
}
function Update(float Delta)
{
    local vector Relative,RelM,SlideDelta,ClampedRel;
    local bool Down,NearBelt,AtSupply,PulledNow,bAnyManualHeld,bInEnvelope;
    local float AlongM,SideM,UpM,EffProg;
    local int PreviousCaptures;
    local coords Part;
    if (Rig.Gun!=Gun || !Rig.Active() || Rig.bHolstered || (Rig.Tracking.Flags & 3)!=3)
    { Suspend(); return; }
    if (Rig.bRigEditMode || (Rig.OffhandTools!=None && Rig.OffhandTools.IsHolding()))
    {
        bLeftArmed=False; bLeftPrevious=False;
        UpdateEjectedVisual(Delta);
        Rig.Visual.PoseMagazine(Ammo.Inserted>0,False,vect(0,0,0),Ammo.Travel,rot(0,0,0),
            bEjectedVisible,EjectedPosition,EjectedRotation);
        Publish();
        return;
    }
    Reconcile();
    if (MagFlickCooldown>0.0) MagFlickCooldown=FMax(0.0,MagFlickCooldown-FClamp(Delta,0.0,0.1));
    BeltLocation=CurrentBeltLocation(); SupplyLocation=CurrentSupplyLocation();
    MagWell=Rig.Visual.MagazineRest(); SlideLocation=vect(0,0,0);
    if (Rig.Visual.ManualActionReady()) SlideLocation=Rig.Visual.ManualActionPoint(Ammo.Travel);
    // Analog grip hysteresis (0.70 grab -> 0.26 release) prevents Quest 3 grip pressure
    // dips from dropping the slide or magazine mid-stroke during hard racking.
    bAnyManualHeld=bSlideHeld || bMagazinePullHeld || bMagazineSeatHeld || (Ammo.Held>0);
    Down=(Rig.Tracking.LeftGrip>0.70) || (bAnyManualHeld && Rig.Tracking.LeftGrip>0.26);
    NearBelt=VSize(Rig.Tracking.LeftPosition-BeltLocation)<0.18*Rig.Tracking.UnitsPerMetre;
    AtSupply=NearSupply(Rig.Tracking.LeftPosition);
    MagazineTarget=Rig.Visual.HeldMagazinePosition(Rig.Tracking.LeftPosition,Rig.Tracking.LeftRotation);
    MagazineAlignment=Rig.Visual.MagazineAlignmentAt(Rig.Tracking.LeftRotation,Rig.Tracking.RightRotation);
    FreeMagazineRoot=Rig.Visual.HeldMagazinePositionAt(Rig.Tracking.LeftPosition,Rig.Tracking.LeftRotation,Rig.Tracking.UnitsPerMetre);
    InsertionPosition=Rig.Visual.MagazineSocketPositionAt(FreeMagazineRoot,Rig.Tracking.RightPosition,Rig.Tracking.RightRotation,Rig.Tracking.UnitsPerMetre);
    SocketPalm=Rig.Visual.MagazineSocketPositionAt(Rig.Tracking.LeftPosition,Rig.Tracking.RightPosition,Rig.Tracking.RightRotation,Rig.Tracking.UnitsPerMetre);
    bMagazineGuided=False;
    MagazinePalmWorld=Rig.Tracking.LeftPosition; MagazinePalmRotation=Rig.Tracking.LeftRotation;
    // Current supported firearm model axes coincide with controller aim.
    // Presentation recoil must never become physical action travel.
    Relative=(Rig.Tracking.LeftPosition-Rig.Tracking.RightPosition)<<Rig.Tracking.RightRotation;
    if (bRecoveryPending)
    {
        bRecoveryPending=False;
        // A release that happened while tracking was absent has no reliable
        // insertion/drop location. Preserve the exact magazine in storage;
        // never invent a seating or chambering gesture on reacquisition.
        if (!Down && Ammo.Held>0 && Ammo.Stow())
        { StowCount++; RecoveryStowCount++; Rig.PulseLeft(0.2,15); }
    }
    if (!Down) bLeftArmed=True;
    if (bLeftArmed && Down && !bLeftPrevious && Ammo.Held==0)
    {
        if (ActionInReach())
        {
            if (ActionRail!=None)
                bSlideHeld=ActionRail.Begin(Relative/Rig.Tracking.UnitsPerMetre,
                    Rig.Visual.ActionPullAxis,Rig.Visual.ManualActionTravel(),Ammo.Travel);
            if (bSlideHeld)
            {
                PeakSlideProgress=Ammo.Travel;
                bFeedArmedNotified=Ammo.bFeedArmed;
                CaptureActionPalm();
                EnsureReloadSounds();
                if (SlideBackSound!=None) Rig.PlayReloadAudio(SlideBackSound,0.72);
                Rig.PulseLeft(0.22,14);
            }
        }
        else if (MagazinePullInReach())
        {
            bMagazinePullHeld=MagazinePull.Begin(SocketPalm,Rig.Tracking.InputSerial,Rig.Tracking.InputSeconds,Ammo.Inserted);
            if (bMagazinePullHeld) { PullGrabCount++; Guide.Reset(); Rig.PulseLeft(0.2,15); }
        }
        else if ((AtSupply || NearBelt) && ((Ammo.Inserted==0 && Ammo.GrabBelt()) || (Ammo.Inserted>0 && SupportsMagFlick() && Ammo.GrabBeltAllowInserted())))
        { GrabCount++; if (AtSupply) ChestGrabCount++; Rig.PulseLeft(0.25,18); }
    }
    if (bMagazinePullHeld)
    {
        if (MagazinePull.Update(SocketPalm,Rig.Tracking.InputSerial,Rig.Tracking.InputSeconds,Ammo.Inserted,Down))
        {
            if (Ammo.Eject(True))
            {
                PullRemoveCount++; EjectCount++; PulledNow=True; bEjectedVisible=False;
                Guide.Reset(); bGuideRearmPending=True; PullClearancePalm=SocketPalm; PullDeepestPalm=SocketPalm.Z;
                PlayMagOutAudio();
                Rig.PulseLeft(0.3,20);
            }
        }
        bMagazinePullHeld=MagazinePull.bActive;
        PullProgress=MagazinePull.Progress; PullDistance=MagazinePull.Distance;
        if (bMagazinePullHeld || PulledNow) GuideMagazinePose(-MagazinePull.Travel*PullProgress);
        else if (Down) bLeftArmed=False;
    }
    // A seated hand stays attached until release; the held squeeze must not
    // become another pull or a rifle support grasp on the next ordinary Tick.
    if (bMagazineSeatHeld)
    {
        if (!Down || Ammo.Inserted<=0) { bMagazineSeatHeld=False; Guide.Reset(); }
        else GuideMagazinePose(0);
    }
    if (bGuideRearmPending && !PulledNow)
    {
        PullDeepestPalm=FMin(PullDeepestPalm,SocketPalm.Z);
        if (!Down || Ammo.Held<=0 || VSize(SocketPalm-PullClearancePalm)>0.10 || SocketPalm.Z>PullDeepestPalm+0.025)
            bGuideRearmPending=False;
    }
    // Tactical mag-flick knockout on profiled rifles (SCAR-H, Bullpup L85):
    // bumping the seated magazine with a fresh magazine drawn from the chest pouch knocks
    // the old magazine tumbling out, then lets the fresh magazine snap straight into the well!
    if (SupportsMagFlick() && Ammo.Held>0 && Ammo.Inserted>0 && Down && !bMagazinePullHeld && !bMagazineSeatHeld)
    {
        if (VSize(MagazineTarget - MagWell) < 0.115 * Rig.Tracking.UnitsPerMetre)
        {
            if (Ammo.Eject(False))
            {
                EjectCount++; Insertion.Reset(); Guide.Reset(); MagazinePull.Cancel();
                PlayMagOutAudio();
                BeginEjectedVisual(MagWell, Rig.Visual.Rotation);
                MagFlickCooldown = 0.22;
                Rig.PulseLeft(0.35, 22);
                Rig.PulseRight(0.38, 24);
            }
        }
    }
    // Capture is forgiving; the guide then uses palm translation only. The
    // visible native hand and magazine share one locked rail/orientation.
    PreviousCaptures=Guide.CaptureCount;
    if (!bMagazinePullHeld && !bMagazineSeatHeld && !PulledNow && !bGuideRearmPending && Ammo.Inserted==0 && MagFlickCooldown<=0.0)
    {
        if (Guide.Update(SocketPalm,InsertionPosition,MagazineAlignment,Rig.Tracking.InputSerial,
            Rig.Tracking.InputSeconds,Ammo.Held,Down && bLeftArmed) && Ammo.Seat())
        {
            SeatCount++; bMagazineSeatHeld=Down;
            PlayMagInAudio();
            if (Rig.Visual.bFeedOnSeat) Ammo.FeedSeatedMagazine();
            GuideMagazinePose(0); Rig.PulseLeft(0.4,25);
        }
        else if (Guide.bCaptured && Ammo.Held>0) GuideMagazinePose(Guide.RailDepth);
    }
    if (Guide.CaptureCount>PreviousCaptures) Rig.PulseLeft(0.15,12);
    GuideCaptureCount=Guide.CaptureCount; GuideCancelCount=Guide.CancelCount;
    InsertionProgress=Guide.Progress; bInsertionApproached=Guide.bCaptured || bMagazineSeatHeld;
    InsertionLastDelta=Guide.LastDelta; InsertionLastDistance=Guide.LastDistance;
    InsertionSpeedRejects=Guide.SpeedRejects; InsertionGapRejects=Guide.GapRejects;
    if (bSlideHeld && !Rig.Visual.ManualActionReady()) Suspend();
    if (bSlideHeld)
    {
        if (ActionRail==None || !ActionRail.bActive)
        {
            Suspend();
        }
        else
        {
            RelM=Relative/Rig.Tracking.UnitsPerMetre;
            SlideDelta=RelM-ActionRail.StartPoint;
            AlongM=SlideDelta dot ActionRail.PullAxis;
            SideM=SlideDelta dot ActionRail.SideAxis;
            UpM=SlideDelta dot ActionRail.UpAxis;
            // Generous 30 cm off-axis follow-through envelope so vigorous racking
            // never cancels mid-pull; clamp lateral jitter before advancing KFVRActionRail.
            bInEnvelope=(Abs(SideM)<=0.30 && Abs(UpM)<=0.30 && AlongM>=-0.15 && AlongM<=0.45);
            if (bInEnvelope)
            {
                ClampedRel=ActionRail.StartPoint
                    +ActionRail.PullAxis*AlongM
                    +ActionRail.SideAxis*FClamp(SideM,-0.11,0.11)
                    +ActionRail.UpAxis*FClamp(UpM,-0.11,0.11);
                bInEnvelope=ActionRail.Move(ClampedRel);
            }
            if (bInEnvelope && Down)
            {
                if (ActionRail.Progress>PeakSlideProgress) PeakSlideProgress=ActionRail.Progress;
                EffProg=ActionRail.Progress;
                // Latch cleanly to rear stop once pulled >= 72% so racking always feeds reliably.
                if (EffProg>=0.72) EffProg=1.0;
                MoveAction(EffProg);
            }
            else
            {
                // Release OR natural follow-through past the rear stop: if the player
                // pulled >= 65% of the slide stroke, complete the chambering cycle cleanly!
                if (ShouldCompleteSlideRack(Ammo.bFeedArmed, PeakSlideProgress))
                {
                    MoveAction(1.0);
                    MoveAction(0.0);
                }
                else
                {
                    MoveAction(0.0);
                }
                bSlideHeld=False;
                PeakSlideProgress=0;
                bFeedArmedNotified=False;
                ActionRail.Cancel();
            }
        }
    }
    else if (bLeftArmed && !Down && bLeftPrevious && Ammo.Held>0)
    {
        if ((AtSupply || NearBelt) && Ammo.Stow())
        { StowCount++; if (AtSupply) ChestStowCount++; Rig.PulseLeft(0.2,15); }
        else if (Ammo.Drop()) { DropCount++; BeginEjectedVisual(MagazineTarget,Rig.Tracking.LeftRotation); }
    }
    bLeftPrevious=Down;
    // Action-hero 1-handed pistol slide rack against body/chest/hip: swipe a locked/unchambered pistol
    // along its slide axis while pressed close to your torso to rack the slide single-handed!
    if (!bSlideHeld && Ammo.Inserted>0 && !Ammo.bChamber && Ammo.GetMagazineRounds(Ammo.Inserted)>0
        && Rig.Visual.ManualActionReady() && Rig.IsOneHandPistol(Gun))
    {
        if (IsNearBodyRackZone(Rig.DominantHandPosition(), Rig.Tracking.HeadPosition, Rig.GetTorsoRotation(), Rig.Tracking.UnitsPerMetre))
        {
            if (!bBodyRackLatched) { bBodyRackLatched=True; BodyRackAnchor=Rig.DominantHandPosition(); }
            else if (Abs(((Rig.DominantHandPosition()-BodyRackAnchor) dot vector(Rig.DominantHandRotation())) / Rig.Tracking.UnitsPerMetre) >= 0.065)
            {
                bBodyRackLatched=False;
                if (Rig!=None && SlideBackSound==None) EnsureReloadSounds();
                if (Rig!=None && SlideBackSound!=None) Rig.PlayReloadAudio(SlideBackSound,1.10);
                MoveAction(1.0);
                MoveAction(0.0);
                Rig.PulseRight(0.45,28);
            }
        }
        else bBodyRackLatched=False;
    }
    else bBodyRackLatched=False;

    UpdateEjectedVisual(Delta); UpdateActionPalm();
    if (Ammo.Held>0 && Ammo.Inserted>0 && !bMagazineGuided)
    {
        // Keep the old magazine visibly seated on the rifle while rendering a separate
        // real 3D magazine in the offhand ready to flick-knockout the old mag!
        Rig.Visual.PoseMagazine(True,False,vect(0,0,0),Ammo.Travel,rot(0,0,0),
            bEjectedVisible,EjectedPosition,EjectedRotation);
        if (Rig.Visual.MagazineGrip!=None)
        {
            Rig.Visual.MagazineGrip.bHidden=False;
            Rig.Visual.MagazineGrip.PoseAt(MagazinePalmWorld,MagazinePalmRotation,Rig.Tracking.UnitsPerMetre);
        }
        if (FlickMagActor==None && !bFlickMagInit)
        {
            bFlickMagInit=True;
            FlickMagActor=Spawn(class'KFVRHeldMagActor',self);
            if (FlickMagActor!=None && !FlickMagActor.InitializeFromVisual(Rig.Visual, True))
            { FlickMagActor.Destroy(); FlickMagActor=None; }
        }
        if (FlickMagActor!=None)
            FlickMagActor.PoseAtWorld(MagazineTarget,MagazinePalmRotation,Rig.Tracking.UnitsPerMetre);
    }
    else
    {
        if (FlickMagActor!=None) FlickMagActor.bHidden=True;
        Rig.Visual.PoseMagazine(Ammo.Inserted>0,Ammo.Held>0 || bMagazineGuided,MagazinePalmWorld,Ammo.Travel,MagazinePalmRotation,
            bEjectedVisible,EjectedPosition,EjectedRotation);
    }
    Part=Rig.Visual.GetBoneCoords(Rig.Visual.MagazineBone); MagazineWorld=Part.Origin;
    MagazineError=0;
    MagazineDirectionDot=Normal(Part.XAxis) dot (Rig.Visual.MagazineX>>MagazinePalmRotation);
    if (Ammo.Held>0) MagazineError=VSize(MagazineWorld-MagazineTarget);
    Publish();
}
function Destroyed()
{
    if (FlickMagActor!=None) { FlickMagActor.Destroy(); FlickMagActor=None; }
    if (Gun!=None && class'KFVRWeaponProfile'.static.Manual(Gun)==self)
    {
        class'KFVRWeaponProfile'.static.BindManual(Gun,None);
        if (Ammo!=None) { Ammo.ReconcileTotal(Gun.AmmoAmount(0)); Gun.ClientForceAmmoUpdate(0,Ammo.Total()); Gun.MagAmmoRemaining=Min(Gun.MagCapacity,Ammo.Loaded()); }
    }
    Super.Destroyed();
}
defaultproperties
{
    RemoteRole=ROLE_None
}
