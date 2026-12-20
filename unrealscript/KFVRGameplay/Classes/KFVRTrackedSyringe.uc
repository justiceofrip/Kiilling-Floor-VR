class KFVRTrackedSyringe extends Syringe;
var KFVRWeaponRig VRRig;
var bool bVRControlled,bHealArmed,bHealPressed,bHealApproved,bHealFiring,bPendingHeal,bSelfContact,bPrevSelfContact;
var int SelectedHealMode,PendingHealMode,HealBegins,SelfHeals,OtherHeals,CancelledHeals,ChargeSpent,VRTotalAmmo;
var vector ChestPoint,NeedlePoint;
var float ContactDistance,NextAutoJabTime,FireLatchUntil;
var Sound SelfHealSound,TeamHealSound;
function bool ContactClear()
{
    local vector HitLocation,HitNormal;
    if (VRRig==None || !VRRig.ActiveFor(self) || VRRig.bHolstered || !VRRig.DominantTracked()) return False;
    if (VSize(VRRig.MuzzleLocation-VRRig.Tracking.HeadPosition)>1.15*VRRig.Tracking.UnitsPerMetre) return False;
    return Instigator.Trace(HitLocation,HitNormal,VRRig.MuzzleLocation,VRRig.Tracking.HeadPosition,False)==None;
}
function bool TouchingSelf()
{
    local vector X,Y,Z,LowerChest,HandPos,OffPos;
    local float Units,DUpper,DLower,DOff,BestD;
    if (!ContactClear()) return False;
    Units=VRRig.Tracking.UnitsPerMetre;
    GetAxes(VRRig.GetTorsoRotation(),X,Y,Z);
    ChestPoint=VRRig.Tracking.HeadPosition+(X*0.05-Z*0.30)*Units;
    LowerChest=VRRig.Tracking.HeadPosition+(X*0.05-Z*0.50)*Units;
    NeedlePoint=VRRig.MuzzleLocation;
    HandPos=VRRig.DominantHandPosition();
    DUpper=FMin(VSize(NeedlePoint-ChestPoint),VSize(HandPos-ChestPoint))/Units;
    DLower=FMin(VSize(NeedlePoint-LowerChest),VSize(HandPos-LowerChest))/Units;
    BestD=FMin(DUpper,DLower);
    if (VRRig.OffhandTracked())
    {
        OffPos=VRRig.OffhandPosition();
        DOff=FMin(VSize(NeedlePoint-OffPos),VSize(HandPos-OffPos))/Units;
        if (DOff<0.22 && DOff<BestD) BestD=DOff;
    }
    ContactDistance=BestD;
    return BestD<0.28;
}
function KFHumanPawn ContactHealee()
{
    local vector HitLocation,HitNormal,StartPos,EndPos,Dir;
    local KFHumanPawn Target;
    local float Units;
    if (!ContactClear()) return None;
    Units=VRRig.Tracking.UnitsPerMetre;
    StartPos=VRRig.DominantHandPosition();
    Dir=vector(VRRig.AimRotation);
    EndPos=StartPos+Dir*(0.75*Units);
    Target=KFHumanPawn(Instigator.Trace(HitLocation,HitNormal,EndPos,StartPos,True,vect(6,6,6)));
    if (Target==None || Target==Instigator || Target.Health<=0 || Target.Health>=Target.HealthMax || !Target.bCanBeHealed || VSize(Target.Location-Instigator.Location)>145)
        return None;
    return Target;
}
function bool WantsHeal(int Mode)
{
    if (VRRig==None || !VRRig.ActiveFor(self) || VRRig.bHolstered || !VRRig.DominantTracked()) return False;
    if (bPendingHeal && PendingHealMode==Mode) return True;
    return bHealApproved && SelectedHealMode==Mode;
}
function BeginHeal(int Mode)
{
    bPendingHeal=True; PendingHealMode=Mode; HealBegins++;
}
function bool CanComplete(int Mode,optional KFHumanPawn Target)
{
    if (!bPendingHeal || PendingHealMode!=Mode || Instigator==None || Instigator.Health<=0) return False;
    if (FireMode[Mode]==None || AmmoAmount(Mode)<FireMode[Mode].AmmoPerFire) return False;
    // Once a 0.1s self-injection begins, never cancel it due to hand jitter or early trigger release.
    if (Mode==1) return Instigator.Health<Instigator.HealthMax;
    return Target!=None && !Target.bDeleteMe && Target.Health>0 && Target.Health<Target.HealthMax
        && VSize(Target.Location-Instigator.Location)<165;
}
function CompleteHeal(int Mode)
{
    local Sound S;
    bPendingHeal=False;
    bHealApproved=False;
    bHealFiring=False;
    if (Mode==1)
    {
        SelfHeals++;
        if (SelfHealSound==None)
            SelfHealSound=Sound(DynamicLoadObject("KF_InventorySnd.Injector_AltFire",class'Sound',True));
        S=SelfHealSound;
    }
    else
    {
        OtherHeals++;
        if (TeamHealSound==None)
            TeamHealSound=Sound(DynamicLoadObject("KF_InventorySnd.Injector_Fire",class'Sound',True));
        S=TeamHealSound;
    }
    if (S!=None && Instigator!=None)
        Instigator.PlaySound(S,SLOT_Interact,1.6,,120.0);
    if (VRRig!=None)
    {
        if (VRRig.bCfgLeftHanded) VRRig.PulseLeft(0.55,48);
        else VRRig.PulseRight(0.55,48);
    }
}
function CancelHeal()
{
    if (bPendingHeal) CancelledHeals++;
    bPendingHeal=False;
    if (KFVRHealFire(FireMode[0])!=None) KFVRHealFire(FireMode[0]).CancelPending();
    if (FireMode[1]!=None) FireMode[1].SetTimer(0,False);
}
function ResetInput()
{
    if (!bVRControlled && !bPendingHeal) return;
    bVRControlled=False; CancelHeal(); bHealArmed=False; bHealPressed=False; bHealApproved=False; bHealFiring=False; bPrevSelfContact=False; FireLatchUntil=0;
    StopFire(0); StopFire(1);
}
function bool TryStartHeal(int Mode)
{
    if (FireMode[Mode]==None) return False;
    if (AmmoAmount(Mode)<FireMode[Mode].AmmoPerFire)
    {
        // Tactile feedback when syringe is still recharging instead of silent failure.
        if (VRRig.bCfgLeftHanded) VRRig.PulseLeft(0.14,14);
        else VRRig.PulseRight(0.14,14);
        return False;
    }
    if (Mode==1 && (Instigator==None || Instigator.Health>=Instigator.HealthMax))
    {
        if (VRRig.bCfgLeftHanded) VRRig.PulseLeft(0.10,10);
        else VRRig.PulseRight(0.10,10);
        return False;
    }
    SelectedHealMode=Mode;
    bHealApproved=True;
    bHealFiring=StartFire(Mode);
    if (bHealFiring)
        FireLatchUntil=Level.TimeSeconds+0.30;
    else
        bHealApproved=False;
    return bHealFiring;
}
function UpdateControls()
{
    local KFHumanPawn Mate;
    VRTotalAmmo=AmmoAmount(0); bSelfContact=TouchingSelf();
    if (VRRig==None || !VRRig.ActiveFor(self) || VRRig.bHolstered || !VRRig.DominantTracked()) { ResetInput(); return; }
    bVRControlled=True;
    if (VRRig.DominantTrigger()<0.15)
    {
        if (!bPendingHeal && Level.TimeSeconds>=FireLatchUntil)
        { StopFire(0); StopFire(1); bHealApproved=False; bHealFiring=False; }
        bHealArmed=True; bHealPressed=False;
    }
    // Subtle skin-contact haptic tick when touching chest or offhand forearm.
    if (bSelfContact && !bPrevSelfContact)
    {
        if (VRRig.bCfgLeftHanded) VRRig.PulseLeft(0.15,12);
        else VRRig.PulseRight(0.15,12);
        // Physical jab auto-inject when injured and charged (0.85s anti-spam cooldown).
        if (!bPendingHeal && Level.TimeSeconds>=NextAutoJabTime && Instigator!=None
            && Instigator.Health>0 && Instigator.Health<Instigator.HealthMax
            && FireMode[1]!=None && AmmoAmount(1)>=FireMode[1].AmmoPerFire)
        {
            if (TryStartHeal(1)) NextAutoJabTime=Level.TimeSeconds+0.85;
        }
    }
    bPrevSelfContact=bSelfContact;
    if (!bPendingHeal && VRRig.DominantTrigger()>0.75 && bHealArmed && !bHealPressed)
    {
        bHealPressed=True; bHealArmed=False;
        Mate=ContactHealee();
        if (Mate!=None && !bSelfContact)
        {
            TryStartHeal(0);
        }
        else if (Instigator!=None && Instigator.Health>0 && Instigator.Health<Instigator.HealthMax)
        {
            // Trigger self-heal works reliably both on chest/arm contact AND anywhere while hurt!
            if (TryStartHeal(1)) NextAutoJabTime=Level.TimeSeconds+0.85;
        }
        else
        {
            if (VRRig.bCfgLeftHanded) VRRig.PulseLeft(0.10,10);
            else VRRig.PulseRight(0.10,10);
        }
    }
    if (bPendingHeal && !CanComplete(PendingHealMode,KFVRHealFire(FireMode[0]).CachedHealee)) CancelHeal();
}
simulated function bool HackClientStartFire()
{
    if (VRRig!=None && VRRig.ActiveFor(self)) return False;
    return Super.HackClientStartFire();
}
simulated function bool StartFire(int Mode)
{
    if (VRRig!=None && VRRig.ActiveFor(self) && !WantsHeal(Mode)) return False;
    return Super.StartFire(Mode);
}
simulated event ClientStopFire(int Mode)
{
    if (WantsHeal(Mode)) return;
    Super.ClientStopFire(Mode);
}
simulated function bool ConsumeAmmo(int Mode,float Load,optional bool bAmountNeededIsMax)
{
    local bool Result;
    Result=Super.ConsumeAmmo(Mode,Load,bAmountNeededIsMax);
    if (Result && Load>0) ChargeSpent+=int(Load);
    VRTotalAmmo=AmmoAmount(0); return Result;
}
simulated event RenderOverlays(Canvas Canvas)
{
    if (VRRig==None || !VRRig.ActiveFor(self)) Super.RenderOverlays(Canvas);
}
simulated function Destroyed() { ResetInput(); Super.Destroyed(); }
defaultproperties
{
    FireModeClass(0)=class'KFVRHealFire'
    FireModeClass(1)=class'KFVRHealSelfFire'
}
