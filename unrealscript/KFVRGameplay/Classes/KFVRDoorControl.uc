// Half-Life: Alyx style physical VR door controller for Killing Floor KFDoorMover.
// Reach out with either free hand to feel the door, squeeze Grip to latch onto
// the handle/panel and physically push or pull it open/shut (with welded/locked
// rattle resistance), OR briskly palm-shove an unlocked closed door open!
class KFVRDoorControl extends Info;

const DOOR_ACT_None   = 0;
const DOOR_ACT_Push   = 1; // Push door away from player
const DOOR_ACT_Pull   = 2; // Pull door toward player
const DOOR_ACT_Slide  = 3; // Lateral slide
const DOOR_ACT_Rattle = 4; // Welded / locked resistance rattle

var KFVRWeaponRig Rig;
var KFDoorMover HoverDoor, GrabbedDoor;
var bool bGrabbed, bGrabHandLeft, bActionCommitted, bRattleLatched;
var vector GrabOrigin, GrabNormal, PrevLeftPos, PrevRightPos;
var bool bHasPrevLeft, bHasPrevRight;
var float LastCreakStep, NextShoveTime;
var int GrabOpens, ShoveOpens, RattleCount;

// Pure gesture classifier for unit testing physical door push/pull/rattle.
static function int EvaluateDoorGesture(bool bSealedOrLocked, float PushTravelM, float LateralTravelM)
{
    if (bSealedOrLocked)
    {
        if (Abs(PushTravelM) >= 0.055 || LateralTravelM >= 0.08) return DOOR_ACT_Rattle;
        return DOOR_ACT_None;
    }
    if (PushTravelM >= 0.115) return DOOR_ACT_Push;
    if (PushTravelM <= -0.115) return DOOR_ACT_Pull;
    if (LateralTravelM >= 0.15) return DOOR_ACT_Slide;
    return DOOR_ACT_None;
}

function ResetGrab()
{
    bGrabbed = False;
    GrabbedDoor = None;
    bActionCommitted = False;
    bRattleLatched = False;
    LastCreakStep = 0.0;
}

function PulseHand(bool bLeft, float Amp, int Ms)
{
    if (Rig == None) return;
    if (bLeft) Rig.PulseLeft(Amp, Ms);
    else Rig.PulseRight(Amp, Ms);
}

function KFDoorMover FindDoorAtHand(Pawn P, vector HandPos, rotator HandRot, float ReachUU, out vector OutHit, out vector OutNorm)
{
    local vector Fwd, HitL, HitN, End;
    local Actor A;
    local KFDoorMover D;

    if (P == None) return None;
    Fwd = vector(HandRot);

    // 1. Direct forward reach along palm/controller
    End = HandPos + Fwd * ReachUU;
    A = P.Trace(HitL, HitN, End, HandPos - Fwd * (0.06 * Rig.Tracking.UnitsPerMetre), True, vect(5, 5, 5));
    D = KFDoorMover(A);
    if (D != None && !D.bHidden && !D.bDoorIsDead)
    {
        OutHit = HitL; OutNorm = Normal(HitN);
        return D;
    }

    // 2. Short probe along player body forward (so pushing with vertical palm works naturally)
    Fwd = vector(Rig.Tracking.BodyRotation);
    End = HandPos + Fwd * (ReachUU * 0.85);
    A = P.Trace(HitL, HitN, End, HandPos - Fwd * (0.08 * Rig.Tracking.UnitsPerMetre), True, vect(6, 6, 6));
    D = KFDoorMover(A);
    if (D != None && !D.bHidden && !D.bDoorIsDead)
    {
        OutHit = HitL; OutNorm = Normal(HitN);
        return D;
    }
    return None;
}

function bool IsHandAvailable(bool bLeft)
{
    local bool bIsOffhand;
    if (Rig == None) return False;
    if (bLeft && (Rig.Tracking.Flags & 1) == 0) return False;
    if (!bLeft && (Rig.Tracking.Flags & 2) == 0) return False;

    bIsOffhand = (bLeft != Rig.bCfgLeftHanded);
    if (bIsOffhand)
    {
        if (Rig.bSupportHeld || Rig.bPistolSupportHeld) return False;
        if (Rig.ManualReload != None && (Rig.ManualReload.bSlideHeld || (Rig.ManualReload.Ammo != None && Rig.ManualReload.Ammo.Held > 0)))
            return False;
        if (Rig.ChamberReload != None && Rig.ChamberReload.ReservesOffhand())
            return False;
        if (Dualies(Rig.Gun) != None && !Rig.bHolstered) return False;
        return True;
    }
    // Dominant hand can grab doors when weapon is holstered (or empty-handed).
    return Rig.bHolstered || Rig.Gun == None;
}

function bool IsHubLockedExitDoor(KFDoorMover Door)
{
    if (Door == None) return False;
    if (Rig != None && Rig.bChurchHubMode && (Door.Tag == 'ChurchFrontDoors' || Door.Tag == 'ChurchSideDoors'))
        return True;
    return Door.bSealed || Door.bKeyLocked;
}

function ExecuteDoorToggle(KFDoorMover Door, int Gesture, float HandSpeedM)
{
    local Pawn P;
    local KFUseTrigger Trig;
    local int I;
    local byte KeyTarget;
    local float DirSign;
    local bool bClose;

    if (Door == None || Rig == None || Rig.PC == None || Rig.PC.Pawn == None) return;
    P = Rig.PC.Pawn;
    Trig = Door.MyTrigger;

    if (IsHubLockedExitDoor(Door))
    {
        RattleCount++;
        if (Door.ZombieHitSound != None)
            Door.PlaySound(Door.ZombieHitSound, SLOT_Interact, 0.9, False, 160.0);
        if (Trig != None && Door.bKeyLocked && Trig.LockedSound != None)
            Door.PlaySound(Trig.LockedSound, SLOT_Interact, 1.0, False, 160.0);
        return;
    }

    // Multiplayer client falls back cleanly to authoritative UseTrigger RPC.
    if (Level.NetMode == NM_Client)
    {
        if (Trig != None) Trig.UsedBy(P);
        else Rig.PC.Use();
        Rig.DoorUseCount++;
        return;
    }

    bClose = (Door.KeyNum != 0);

    // Determine directional swing key matching the player's actual push vs pull gesture!
    KeyTarget = 0;
    if (Trig != None && Trig.bDirectionalOpen && !bClose)
    {
        DirSign = Normal(P.Location - Trig.Location) dot Trig.InitRotation;
        if (Gesture == DOOR_ACT_Pull) DirSign = -DirSign; // Pulling swings toward the player!
        if (DirSign > 0.0) KeyTarget = 1;
        else KeyTarget = 2;
    }

    if (Trig != None && Trig.DoorOwners.Length > 0)
    {
        for (I = 0; I < Trig.DoorOwners.Length; I++)
        {
            if (Trig.DoorOwners[I] == None || Trig.DoorOwners[I].bSealed || Trig.DoorOwners[I].bHidden || Trig.DoorOwners[I].bKeyLocked)
                continue;
            if (KeyTarget != 0) Trig.DoorOwners[I].OpenDoorToKey(P, KeyTarget);
            else Trig.DoorOwners[I].Trigger(Trig, P);
        }
        Trig.LastAttempt = int(Level.TimeSeconds);
    }
    else
    {
        if (KeyTarget != 0) Door.OpenDoorToKey(P, KeyTarget);
        else Door.Trigger(Self, P);
    }

    Rig.DoorUseCount++;
    if (HandSpeedM >= 1.4)
        PulseHand(bGrabHandLeft, 0.55, 38);
    else
        PulseHand(bGrabHandLeft, 0.34, 24);
}

function Update(KFVRWeaponRig R, float RealDelta)
{
    local Pawn P;
    local float Units, GripVal, PushM, LatM, SpeedM, StepIdx;
    local vector HandPos, DeltaV, TanV, HitL, HitN, Vel;
    local rotator HandRot;
    local KFDoorMover Found;
    local int Gesture, Pass;
    local bool bTestLeft;

    Rig = R;
    if (R == None || R.PC == None || R.PC.Pawn == None || R.PC.Pawn.Health <= 0
        || !R.bTracking || (R.Trader != None && R.Trader.bOpen) || (!R.bChurchHubMode && R.VRMenu != None && R.VRMenu.bOpen))
    {
        ResetGrab();
        HoverDoor = None;
        bHasPrevLeft = False; bHasPrevRight = False;
        return;
    }

    P = R.PC.Pawn;
    Units = R.Tracking.UnitsPerMetre;
    if (Units < 1.0) return;

    // 1. Active door grab tracking
    if (bGrabbed)
    {
        if (GrabbedDoor == None || GrabbedDoor.bHidden || GrabbedDoor.bDoorIsDead)
        {
            ResetGrab();
            return;
        }
        if (bGrabHandLeft)
        {
            GripVal = R.Tracking.LeftGrip;
            HandPos = R.Tracking.LeftPosition;
        }
        else
        {
            GripVal = R.Tracking.RightGrip;
            HandPos = R.Tracking.RightPosition;
        }

        if (GripVal < 0.30 || VSize(HandPos - GrabOrigin) > 0.70 * Units)
        {
            ResetGrab();
            return;
        }

        DeltaV = HandPos - GrabOrigin;
        // Positive PushM = pushing into the door surface; negative = pulling toward you.
        PushM = (DeltaV dot (-GrabNormal)) / Units;
        TanV = DeltaV - GrabNormal * (DeltaV dot GrabNormal);
        LatM = VSize(TanV) / Units;

        // Continuous tactile creak ticks as you push/pull the handle before threshold
        if (!bActionCommitted && !IsHubLockedExitDoor(GrabbedDoor))
        {
            StepIdx = float(int(Abs(PushM) / 0.032));
            if (StepIdx > LastCreakStep && StepIdx <= 3.0)
            {
                LastCreakStep = StepIdx;
                PulseHand(bGrabHandLeft, 0.16, 12);
            }
        }

        Gesture = EvaluateDoorGesture(IsHubLockedExitDoor(GrabbedDoor), PushM, LatM);
        if (Gesture == DOOR_ACT_Rattle)
        {
            if (!bRattleLatched)
            {
                bRattleLatched = True;
                PulseHand(bGrabHandLeft, 0.62, 42);
                ExecuteDoorToggle(GrabbedDoor, DOOR_ACT_Rattle, 0.0);
            }
        }
        else if (Gesture != DOOR_ACT_None && !bActionCommitted)
        {
            bActionCommitted = True;
            GrabOpens++;
            SpeedM = 0.0;
            if (RealDelta > 0.001)
            {
                if (bGrabHandLeft && bHasPrevLeft) SpeedM = VSize(HandPos - PrevLeftPos) / (Units * RealDelta);
                else if (!bGrabHandLeft && bHasPrevRight) SpeedM = VSize(HandPos - PrevRightPos) / (Units * RealDelta);
            }
            ExecuteDoorToggle(GrabbedDoor, Gesture, SpeedM);
        }

        if ((R.Tracking.Flags & 1) != 0) { PrevLeftPos = R.Tracking.LeftPosition; bHasPrevLeft = True; }
        if ((R.Tracking.Flags & 2) != 0) { PrevRightPos = R.Tracking.RightPosition; bHasPrevRight = True; }
        return;
    }

    // 2. Idle scan: check offhand first (pass 0), then dominant hand if free (pass 1)
    Found = None;
    for (Pass = 0; Pass < 2; Pass++)
    {
        if (Pass == 0) bTestLeft = !R.bCfgLeftHanded;
        else bTestLeft = R.bCfgLeftHanded;

        if (!IsHandAvailable(bTestLeft)) continue;

        if (bTestLeft)
        {
            HandPos = R.Tracking.LeftPosition;
            HandRot = R.Tracking.LeftRotation;
            GripVal = R.Tracking.LeftGrip;
        }
        else
        {
            HandPos = R.Tracking.RightPosition;
            HandRot = R.Tracking.RightRotation;
            GripVal = R.Tracking.RightGrip;
        }

        Found = FindDoorAtHand(P, HandPos, HandRot, 0.42 * Units, HitL, HitN);
        if (Found == None) continue;

        // Tactile hover tick on first hand contact near door
        if (HoverDoor != Found)
        {
            HoverDoor = Found;
            PulseHand(bTestLeft, 0.13, 10);
        }

        // Grip latch onto door handle/panel!
        if (GripVal > 0.65)
        {
            bGrabbed = True;
            bGrabHandLeft = bTestLeft;
            GrabbedDoor = Found;
            GrabOrigin = HandPos;
            GrabNormal = HitN;
            bActionCommitted = False;
            bRattleLatched = False;
            LastCreakStep = 0.0;
            PulseHand(bTestLeft, 0.30, 18);
            break;
        }

        // Brisk palm-shove open on unlocked closed doors (no grip needed!)
        if (!Found.bSealed && !Found.bKeyLocked && Found.KeyNum == 0
            && Level.TimeSeconds >= NextShoveTime && RealDelta > 0.001
            && VSize(HitL - HandPos) < 0.22 * Units)
        {
            if (bTestLeft && bHasPrevLeft) Vel = (HandPos - PrevLeftPos) / (Units * RealDelta);
            else if (!bTestLeft && bHasPrevRight) Vel = (HandPos - PrevRightPos) / (Units * RealDelta);
            else Vel = vect(0, 0, 0);

            SpeedM = Vel dot (-HitN);
            if (SpeedM >= 1.25)
            {
                NextShoveTime = Level.TimeSeconds + 0.65;
                bGrabHandLeft = bTestLeft;
                ShoveOpens++;
                ExecuteDoorToggle(Found, DOOR_ACT_Push, SpeedM);
                break;
            }
        }
        break;
    }

    if (Found == None) HoverDoor = None;
    if ((R.Tracking.Flags & 1) != 0) { PrevLeftPos = R.Tracking.LeftPosition; bHasPrevLeft = True; }
    else bHasPrevLeft = False;
    if ((R.Tracking.Flags & 2) != 0) { PrevRightPos = R.Tracking.RightPosition; bHasPrevRight = True; }
    else bHasPrevRight = False;
}

defaultproperties
{
    RemoteRole=ROLE_None
}
