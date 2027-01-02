// Pure analytical 2-bone arm IK, head clamping, spine lean, 26-bit finger packing,
// remote VR aim convergence, and crossplay URL/map/perk helpers.
// Lives in KFVRNetCrossplay.u (zero dependency on KFVRGameplay.u).
class KFVRBodyIKMath extends Object;

static function int NormalizeAngle(int A)
{
    A = A & 65535;
    if (A > 32767) A -= 65536;
    return A;
}

static function int LerpAngle(int A, int B, float Alpha)
{
    return (A + int(float(NormalizeAngle(B - A)) * FClamp(Alpha, 0.0, 1.0))) & 65535;
}

static function rotator LerpRotator(rotator A, rotator B, float Alpha)
{
    local rotator R;
    R.Pitch = LerpAngle(A.Pitch, B.Pitch, Alpha);
    R.Yaw = LerpAngle(A.Yaw, B.Yaw, Alpha);
    R.Roll = LerpAngle(A.Roll, B.Roll, Alpha);
    return R;
}

static function vector ClampVectorBox(vector V, float MaxAbs)
{
    V.X = FClamp(V.X, -MaxAbs, MaxAbs);
    V.Y = FClamp(V.Y, -MaxAbs, MaxAbs);
    V.Z = FClamp(V.Z, -MaxAbs, MaxAbs);
    return V;
}

static function vector WorldToPawnLocal(vector WorldPos, vector PawnRoot, int BodyYaw)
{
    local rotator YawRot;
    YawRot.Yaw = BodyYaw;
    return (WorldPos - PawnRoot) << YawRot;
}

static function vector PawnLocalToWorld(vector LocalPos, vector PawnRoot, int BodyYaw)
{
    local rotator YawRot;
    YawRot.Yaw = BodyYaw;
    return PawnRoot + (LocalPos >> YawRot);
}

// Clamp head rotation relative to body yaw so remote heads turn/nod/tilt naturally
// without ever twisting backwards.
static function rotator ClampHeadRotation(rotator HeadRot, int BodyYaw)
{
    local rotator OutRot;
    local int RelPitch, RelYaw, RelRoll;
    RelPitch = Clamp(NormalizeAngle(HeadRot.Pitch), -13653, 13653); // +/- 75 deg
    RelYaw = Clamp(NormalizeAngle(HeadRot.Yaw - BodyYaw), -15474, 15474); // +/- 85 deg
    RelRoll = Clamp(NormalizeAngle(HeadRot.Roll), -8192, 8192); // +/- 45 deg
    OutRot.Pitch = RelPitch & 65535;
    OutRot.Yaw = (BodyYaw + RelYaw) & 65535;
    OutRot.Roll = RelRoll & 65535;
    return OutRot;
}

// Build a stable orthonormal frame from a primary direction and an up/bend hint.
static function MakeFrame(vector Dir, vector Hint, out vector FX, out vector FY, out vector FZ)
{
    local vector Proj;
    FX = Normal(Dir);
    if (VSize(FX) < 0.001) FX = vect(1, 0, 0);
    Proj = Hint - FX * (Hint dot FX);
    if (VSize(Proj) < 0.001) Proj = vect(0, 0, 1) - FX * FX.Z;
    if (VSize(Proj) < 0.001) Proj = vect(0, 1, 0) - FX * FX.Y;
    FZ = Normal(Proj);
    FY = Normal(FZ cross FX);
    FZ = Normal(FX cross FY);
}

// Capture a bone's current rest axes in a canonical reference frame (RX, RY, RZ).
static function CaptureBindBasis(coords BoneCoords, vector RX, vector RY, vector RZ, out vector BindX, out vector BindY, out vector BindZ)
{
    local vector BX, BY, BZ;
    BX = Normal(BoneCoords.XAxis);
    BY = Normal(BoneCoords.YAxis);
    BZ = Normal(BoneCoords.ZAxis);
    BindX.X = BX dot RX; BindX.Y = BX dot RY; BindX.Z = BX dot RZ;
    BindY.X = BY dot RX; BindY.Y = BY dot RY; BindY.Z = BY dot RZ;
    BindZ.X = BZ dot RX; BindZ.Y = BZ dot RY; BindZ.Z = BZ dot RZ;
}

// Transform a captured bind basis into a new world reference frame (RX, RY, RZ).
static function rotator ApplyBindBasis(vector RX, vector RY, vector RZ, vector BindX, vector BindY, vector BindZ)
{
    local vector OX, OY, OZ;
    OX = Normal(RX * BindX.X + RY * BindX.Y + RZ * BindX.Z);
    OY = Normal(RX * BindY.X + RY * BindY.Y + RZ * BindY.Z);
    OZ = Normal(RX * BindZ.X + RY * BindZ.Y + RZ * BindZ.Z);
    return OrthoRotation(OX, OY, OZ);
}

// Analytic 2-bone arm IK solver pinned to the pawn's live animated shoulder.
// Clamps hand reach cleanly within [minReach, maxReach] so remote arms never detach or NaN.
static function bool SolveArm(vector Shoulder, vector HandTarget, vector Pole, float UpperLen, float LowerLen, out vector ClampedHand, out vector Elbow)
{
    local vector Dir, Bend;
    local float Dist, MinReach, MaxReach, Along, Height;
    if (UpperLen <= 0.1 || LowerLen <= 0.1) return False;
    Dir = HandTarget - Shoulder;
    Dist = VSize(Dir);
    if (Dist < 0.01) return False;
    Dir /= Dist;
    MinReach = Abs(UpperLen - LowerLen) + 0.5;
    MaxReach = (UpperLen + LowerLen) * 0.995;
    if (MaxReach <= MinReach) return False;
    Dist = FClamp(Dist, MinReach, MaxReach);
    ClampedHand = Shoulder + Dir * Dist;
    Bend = Pole - Dir * (Pole dot Dir);
    if (VSize(Bend) < 0.001) Bend = vect(0, 0, -1) - Dir * (-Dir.Z);
    if (VSize(Bend) < 0.001) Bend = vect(0, 1, 0) - Dir * Dir.Y;
    Bend = Normal(Bend);
    Along = (UpperLen * UpperLen - LowerLen * LowerLen + Dist * Dist) / (2.0 * Dist);
    Height = Sqrt(FMax(0.0, UpperLen * UpperLen - Along * Along));
    Elbow = Shoulder + Dir * Along + Bend * Height;
    return True;
}

// Compute an ergonomic elbow pole hint in world space for left/right arm waving & aiming.
static function vector ArmPoleHint(int BodyYaw, bool bLeft, vector Shoulder, vector HandTarget)
{
    local vector Fwd, Right, Up, ReachDir;
    local rotator YawRot;
    local float Sign, Raise;
    YawRot.Yaw = BodyYaw;
    GetAxes(YawRot, Fwd, Right, Up);
    Sign = 1.0; if (bLeft) Sign = -1.0;
    ReachDir = Normal(HandTarget - Shoulder);
    Raise = FClamp(ReachDir.Z, 0.0, 1.0);
    return Normal(Right * (Sign * (0.30 + 0.22 * Raise)) - Up * (0.86 - 0.18 * Raise) - Fwd * (0.40 - 0.18 * Raise));
}

// Natural resting finger curl on open empty VR hands (shared by 1P hands and networked 3P IK).
static function float RelaxedEmptyFingerCurl(int Finger, float RawCurl)
{
    local float Base;
    RawCurl = FClamp(RawCurl, 0.0, 1.0);
    if (Finger == 0) Base = 0.18;
    else if (Finger == 1) Base = 0.13;
    else if (Finger == 2) Base = 0.18;
    else if (Finger == 3) Base = 0.23;
    else Base = 0.28;
    return Base + (1.0 - Base) * RawCurl;
}

// Bit-pack both hands' finger curls (3 bits each, 0..7) + grip roles (2 bits each) + action/cradle flags
// into ONE 26-bit positive int for zero-bloat 20 Hz networked VR finger tracking (30 finger bones!).
static function int QuantizeCurl3(float V)
{
    return Clamp(int(FClamp(V, 0.0, 1.0) * 7.0 + 0.5), 0, 7);
}

static function int PackHandFingers(float LT, float LI, float LG, int LRole, bool bLAct, bool bLCradle,
    float RT, float RI, float RG, int RRole, bool bRAct, bool bRCradle)
{
    local int P;
    P = QuantizeCurl3(LT)
      | (QuantizeCurl3(LI) << 3)
      | (QuantizeCurl3(LG) << 6)
      | ((Clamp(LRole, 0, 3) & 3) << 9)
      | (QuantizeCurl3(RT) << 13)
      | (QuantizeCurl3(RI) << 16)
      | (QuantizeCurl3(RG) << 19)
      | ((Clamp(RRole, 0, 3) & 3) << 22);
    if (bLAct)    P = P | (1 << 11);
    if (bLCradle) P = P | (1 << 12);
    if (bRAct)    P = P | (1 << 24);
    if (bRCradle) P = P | (1 << 25);
    return P;
}

static function float UnpackFingerCurl(int Pack, int Shift)
{
    return float((Pack >>> Shift) & 7) / 7.0;
}

static function int UnpackGripRole(int Pack, bool bLeft)
{
    if (bLeft) return (Pack >>> 9) & 3;
    return (Pack >>> 22) & 3;
}

static function bool UnpackHandFlag(int Pack, int BitIndex)
{
    return ((Pack >>> BitIndex) & 1) != 0;
}

// Compute upright standing spine orientation with natural forward/side lean from VR HMD offset
// (HeadLocal in pawn-local UU: +X forward, +Y right, +Z up) for 3rd-person networked VR IK.
static function rotator ComputeSpineLeanRotation(int BodyYaw, vector HeadLocal)
{
    local rotator YawRot;
    local vector BFwd, BRight, BUp, LeanUp, LeanFwd, LeanRight;
    local float FwdLean, SideLean;

    YawRot.Yaw = BodyYaw; YawRot.Pitch = 0; YawRot.Roll = 0;
    GetAxes(YawRot, BFwd, BRight, BUp);

    FwdLean  = FClamp((HeadLocal.X - 2.0) / 38.0, -0.34, 0.46);
    SideLean = FClamp(HeadLocal.Y / 38.0, -0.38, 0.38);

    LeanUp = Normal(BUp + BFwd * FwdLean + BRight * SideLean);
    LeanRight = Normal(BRight - LeanUp * (BRight dot LeanUp));
    if (VSize(LeanRight) < 0.05) LeanRight = BRight;
    LeanFwd = Normal(LeanRight cross LeanUp);
    return OrthoRotation(LeanUp, -LeanFwd, -LeanRight);
}

// Converge a remote VR client's 6DoF barrel aim onto the exact 3D target point seen along the
// barrel, originating from the server's authoritative Pawn eye height so stock KFFire/KFShotgunFire
// traces & projectiles hit dead-center where VR iron sights aim (with zero C++ needed on server!).
static function rotator ComputeConvergedAim(vector PawnLoc, float ClampedEyeZ, vector MuzzleWorld, rotator BarrelRot, vector TargetWorld)
{
    local vector ServerEye, Delta;
    ServerEye = PawnLoc;
    ServerEye.Z += ClampedEyeZ;
    Delta = TargetWorld - ServerEye;
    if (VSize(Delta) < 24.0) return BarrelRot;
    return rotator(Normal(Delta));
}

// ============================================================================
// Full-Body Tracking (FBT) Mount Calibration, Lunatic-Proof Sanity Guards & Leg IK
// ============================================================================

// Gimbal-lock-free 3x3 orthonormal mount calibration: captures the rigid rotation between
// any arbitrarily strapped tracker (upside-down, sideways, angled on ankle/shoelace/belt)
// and the desired upright T-Pose world frame (TargetRot).
static function CaptureMountCalibration(rotator RawRot, rotator TargetRot, out vector MountX, out vector MountY, out vector MountZ)
{
    local vector TX, TY, TZ, WX, WY, WZ;
    GetAxes(RawRot, TX, TY, TZ);
    GetAxes(TargetRot, WX, WY, WZ);
    MountX.X = WX dot TX; MountX.Y = WX dot TY; MountX.Z = WX dot TZ;
    MountY.X = WY dot TX; MountY.Y = WY dot TY; MountY.Z = WY dot TZ;
    MountZ.X = WZ dot TX; MountZ.Y = WZ dot TY; MountZ.Z = WZ dot TZ;
}

// Apply a captured 3x3 mount basis to any live raw tracker rotation -> exact anatomical world rotator.
static function rotator ApplyMountCalibration(rotator RawRot, vector MountX, vector MountY, vector MountZ)
{
    local vector TX, TY, TZ, OX, OY, OZ;
    if (VSize(MountX) < 0.25 || VSize(MountY) < 0.25) return RawRot;
    GetAxes(RawRot, TX, TY, TZ);
    OX = Normal(TX * MountX.X + TY * MountX.Y + TZ * MountX.Z);
    OY = Normal(TX * MountY.X + TY * MountY.Y + TZ * MountY.Z);
    if (VSize(OX) < 0.05 || VSize(OY) < 0.05) return RawRot;
    OZ = Normal(OX cross OY);
    if (VSize(OZ) < 0.05) return RawRot;
    OY = Normal(OZ cross OX);
    return OrthoRotation(OX, OY, OZ);
}

// Runtime optical-flyaway & garbage-pose watchdog: allows full kicks, crouching & prone leans
// while rejecting lighthouse reflections, NaNs, zeroed trackers, and across-the-room stray pucks.
static function bool IsFbtTrackerSane(vector TrackerWorld, vector HeadWorld, float Units)
{
    local vector Delta;
    local float Horiz, Dz;
    if (Units < 1.0) return False;
    // NaN-safe finite checks (NaN fails <= comparisons in IEEE-754)
    if (!(TrackerWorld.X >= -500000.0 && TrackerWorld.X <= 500000.0)
        || !(TrackerWorld.Y >= -500000.0 && TrackerWorld.Y <= 500000.0)
        || !(TrackerWorld.Z >= -500000.0 && TrackerWorld.Z <= 500000.0))
        return False;
    if (VSize(TrackerWorld) < 0.001 && VSize(HeadWorld) > 10.0)
        return False;
    Delta = TrackerWorld - HeadWorld;
    Dz = Delta.Z;
    Delta.Z = 0.0;
    Horiz = VSize(Delta);
    if (Horiz > 1.45 * Units) return False;
    if (Dz > 0.20 * Units || Dz < -2.35 * Units) return False;
    return True;
}

// Strict T-Pose calibration candidate gate: filters out OpenVR Space Calibrator HMD pucks (<22cm from head),
// ceiling/headset trackers (> HeadZ - 12cm), desk/bed charger pucks (>1.25m horizontal),
// and gunstock/wrist trackers (<16cm from either tracked hand controller).
static function bool IsFbtCalibrationCandidate(vector TrackerWorld, vector HeadWorld,
    vector LeftHand, bool bHasLeft, vector RightHand, bool bHasRight, float Units)
{
    local vector Delta;
    local float Horiz, Dz;
    if (!IsFbtTrackerSane(TrackerWorld, HeadWorld, Units)) return False;
    if (VSize(TrackerWorld - HeadWorld) < 0.22 * Units) return False;
    Delta = TrackerWorld - HeadWorld;
    Dz = Delta.Z;
    Delta.Z = 0.0;
    Horiz = VSize(Delta);
    if (Horiz > 1.25 * Units) return False;
    if (Dz > -0.12 * Units || Dz < -2.25 * Units) return False;
    if (bHasLeft && VSize(TrackerWorld - LeftHand) < 0.16 * Units) return False;
    if (bHasRight && VSize(TrackerWorld - RightHand) < 0.16 * Units) return False;
    return True;
}

// VRChat-style geometric T-Pose auto-role solver (supports 3-point Waist+Feet, 2-point Feet-Only,
// 1-point Waist-Only, and automatically un-swaps left/right shoe trackers or misassigned SteamVR roles!).
static function int AssignFbtRoles(int ValidMask, vector P0, vector P1, vector P2,
    vector HeadWorld, int HeadYaw, float FloorZ, float Units,
    out int WaistSlot, out int LeftFootSlot, out int RightFootSlot)
{
    local vector Pos[3], HFwd, HRight, HUp;
    local float HFrac[3], LatY[3], StandH, BestWaistErr, Err;
    local int I, ValidCount, Idx[3], F0, F1, Assigned;
    local rotator HeadYawRot;

    WaistSlot = -1;
    LeftFootSlot = -1;
    RightFootSlot = -1;
    if (Units < 1.0 || (ValidMask & 7) == 0) return 0;

    Pos[0] = P0; Pos[1] = P1; Pos[2] = P2;
    HeadYawRot.Yaw = HeadYaw;
    GetAxes(HeadYawRot, HFwd, HRight, HUp);
    StandH = FMax(0.85 * Units, HeadWorld.Z - FloorZ);

    ValidCount = 0;
    for (I = 0; I < 3; I++)
    {
        if ((ValidMask & (1 << I)) == 0) continue;
        HFrac[I] = (Pos[I].Z - FloorZ) / StandH;
        LatY[I] = (Pos[I] - HeadWorld) dot HRight;
        Idx[ValidCount] = I;
        ValidCount++;
    }

    if (ValidCount == 3)
    {
        // Highest / closest to anatomical waist height (~56% of HMD standing height) wins WaistSlot.
        BestWaistErr = 999.0;
        for (I = 0; I < 3; I++)
        {
            if (HFrac[Idx[I]] >= 0.28)
            {
                Err = Abs(HFrac[Idx[I]] - 0.56);
                if (Err < BestWaistErr) { BestWaistErr = Err; WaistSlot = Idx[I]; }
            }
        }
        if (WaistSlot < 0)
        {
            // Fallback: pick highest tracker as Waist if all 3 are low
            WaistSlot = Idx[0];
            if (HFrac[Idx[1]] > HFrac[WaistSlot]) WaistSlot = Idx[1];
            if (HFrac[Idx[2]] > HFrac[WaistSlot]) WaistSlot = Idx[2];
        }
        F0 = -1; F1 = -1;
        for (I = 0; I < 3; I++)
        {
            if (Idx[I] == WaistSlot) continue;
            if (F0 < 0) F0 = Idx[I];
            else F1 = Idx[I];
        }
        if (LatY[F0] <= LatY[F1]) { LeftFootSlot = F0; RightFootSlot = F1; }
        else { LeftFootSlot = F1; RightFootSlot = F0; }
    }
    else if (ValidCount == 2)
    {
        F0 = Idx[0]; F1 = Idx[1];
        if (HFrac[F0] < 0.34 && HFrac[F1] < 0.34)
        {
            // Feet-only FBT! Sort strictly left vs right in HMD frame.
            if (LatY[F0] <= LatY[F1]) { LeftFootSlot = F0; RightFootSlot = F1; }
            else { LeftFootSlot = F1; RightFootSlot = F0; }
        }
        else if (HFrac[F0] >= 0.34 && HFrac[F1] < 0.34)
        {
            WaistSlot = F0;
            if (LatY[F1] < 0.0) LeftFootSlot = F1; else RightFootSlot = F1;
        }
        else if (HFrac[F1] >= 0.34 && HFrac[F0] < 0.34)
        {
            WaistSlot = F1;
            if (LatY[F0] < 0.0) LeftFootSlot = F0; else RightFootSlot = F0;
        }
        else
        {
            // Both high: pick closer to 56% waist height, ignore stray second high tracker
            if (Abs(HFrac[F0] - 0.56) <= Abs(HFrac[F1] - 0.56)) WaistSlot = F0;
            else WaistSlot = F1;
        }
    }
    else if (ValidCount == 1)
    {
        F0 = Idx[0];
        if (HFrac[F0] >= 0.34) WaistSlot = F0;
        else if (LatY[F0] < 0.0) LeftFootSlot = F0;
        else RightFootSlot = F0;
    }

    Assigned = 0;
    if (WaistSlot >= 0) Assigned++;
    if (LeftFootSlot >= 0) Assigned++;
    if (RightFootSlot >= 0) Assigned++;
    return Assigned;
}

// Anatomical forward knee-bend pole hint: blends foot forward with body forward & subtle
// natural outward knee splay so knees NEVER bend backward like a flamingo!
static function vector LegPoleHint(int BodyYaw, bool bLeft, vector Hip, vector Ankle, rotator FootRot)
{
    local vector BFwd, BRight, BUp, FFwd, FRight, FUp, Hint;
    local rotator YawRot;
    local float Sign;
    YawRot.Yaw = BodyYaw;
    GetAxes(YawRot, BFwd, BRight, BUp);
    GetAxes(FootRot, FFwd, FRight, FUp);
    FFwd.Z = 0.0;
    if (VSize(FFwd) < 0.15 || (FFwd dot BFwd) < -0.15) FFwd = BFwd;
    else FFwd = Normal(FFwd);
    Sign = 1.0; if (bLeft) Sign = -1.0;
    Hint = BFwd * 0.58 + FFwd * 0.42 + BRight * (Sign * 0.14);
    if ((Hint dot BFwd) < 0.25) Hint = BFwd + BRight * (Sign * 0.14);
    return Normal(Hint);
}

// Clamp pelvis pitch (+/-42 deg) & roll (+/-35 deg) so extreme tracker flips never pretzel the torso.
static function rotator ClampPelvisRotation(rotator WaistRot, int BodyYaw)
{
    local rotator OutRot;
    OutRot.Pitch = Clamp(NormalizeAngle(WaistRot.Pitch), -7645, 7645) & 65535;
    OutRot.Yaw = WaistRot.Yaw & 65535;
    OutRot.Roll = Clamp(NormalizeAngle(WaistRot.Roll), -6372, 6372) & 65535;
    return OutRot;
}

// Shared pure crossplay helpers (keep KFVRNetCrossplay.u 100% self-contained with zero KFVRGameplay import!)
static function int ComputeOffhandHealAmount(int BaseBoost, float PerkPotency)
{
    return Max(10, int(float(BaseBoost) * FMax(0.5, PerkPotency) + 0.5));
}

static function bool UrlFlagEnabled(string Url, string Key)
{
    local string Rest, Token, UpperKey, Val;
    local int Q, Eq;
    local bool Enabled;
    UpperKey = Caps(Key);
    Rest = Caps(Url);
    Q = InStr(Rest, "?");
    if (Q < 0) return False;
    Rest = Mid(Rest, Q + 1);
    while (Len(Rest) > 0)
    {
        Q = InStr(Rest, "?");
        if (Q >= 0) { Token = Left(Rest, Q); Rest = Mid(Rest, Q + 1); }
        else { Token = Rest; Rest = ""; }
        Eq = InStr(Token, "=");
        if (Eq > 0 && Left(Token, Eq) == UpperKey)
        {
            Val = Mid(Token, Eq + 1);
            Enabled = (Val == "1" || Val == "TRUE");
        }
    }
    return Enabled;
}

static function int UrlIntValue(string Url, string Key, int DefaultVal)
{
    local string Rest, Token, UpperKey, Val;
    local int Q, Eq, OutVal;
    OutVal = DefaultVal;
    UpperKey = Caps(Key);
    Rest = Caps(Url);
    Q = InStr(Rest, "?");
    if (Q < 0) return OutVal;
    Rest = Mid(Rest, Q + 1);
    while (Len(Rest) > 0)
    {
        Q = InStr(Rest, "?");
        if (Q >= 0) { Token = Left(Rest, Q); Rest = Mid(Rest, Q + 1); }
        else { Token = Rest; Rest = ""; }
        Eq = InStr(Token, "=");
        if (Eq > 0 && Left(Token, Eq) == UpperKey)
        {
            Val = Mid(Token, Eq + 1);
            if (Val != "") OutVal = int(Val);
        }
    }
    return OutVal;
}

static function string StripMapExtension(string RawName)
{
    local int DotPos;
    if (Len(RawName) >= 4)
    {
        if (Right(Caps(RawName), 4) == ".ROM" || Right(Caps(RawName), 4) == ".UT2")
            return Left(RawName, Len(RawName) - 4);
    }
    DotPos = InStr(Caps(RawName), ".ROM");
    if (DotPos > 0) return Left(RawName, DotPos);
    return RawName;
}

static function bool IsExcludedSystemMap(string MapName)
{
    local string U;
    U = Caps(StripMapExtension(MapName));
    if (U == "" || InStr(U, ".") >= 0) return True;
    if (U == "ENTRY" || U == "KFINTRO" || U == "KF-INTRO" || U == "KF-MENU" || U == "AUTOPLAY" || U == "NOENTRY")
        return True;
    return False;
}

static function bool IsObjectiveMapName(string MapName)
{
    return Caps(Left(StripMapExtension(MapName), 4)) == "KFO-";
}

static function string GameTypeForMap(string MapName)
{
    if (IsObjectiveMapName(MapName))
        return "KFStoryGame.KFStoryGameInfo";
    return "KFMod.KFGameType";
}

static function string DefaultMapAt(int Idx)
{
    Idx = Idx % 27; if (Idx < 0) Idx += 27;
    if (Idx == 0) return "KF-Offices";
    if (Idx == 1) return "KF-BioticsLab";
    if (Idx == 2) return "KF-WestLondon";
    if (Idx == 3) return "KF-Farm";
    if (Idx == 4) return "KF-Manor";
    if (Idx == 5) return "KF-Foundry";
    if (Idx == 6) return "KF-Bedlam";
    if (Idx == 7) return "KF-Wyre";
    if (Idx == 8) return "KF-Hospitalhorrors";
    if (Idx == 9) return "KF-MountainPass";
    if (Idx == 10) return "KF-Suburbia";
    if (Idx == 11) return "KF-Waterworks";
    if (Idx == 12) return "KF-Crash";
    if (Idx == 13) return "KF-FilthsCross";
    if (Idx == 14) return "KF-Departed";
    if (Idx == 15) return "KF-Icebreaker";
    if (Idx == 16) return "KF-Biohazard";
    if (Idx == 17) return "KF-AbusementPark";
    if (Idx == 18) return "KF-Aperture";
    if (Idx == 19) return "KF-Hellride";
    if (Idx == 20) return "KF-HillbillyHorror";
    if (Idx == 21) return "KF-MoonBase";
    if (Idx == 22) return "KF-Stronghold";
    if (Idx == 23) return "KF-Transit";
    if (Idx == 24) return "KF-FrightYard";
    if (Idx == 25) return "KF-Steamland";
    return "KF-ThrillsChills";
}

static function int DifficultyValueAt(int Idx)
{
    Idx = Idx % 5; if (Idx < 0) Idx += 5;
    if (Idx == 0) return 1;
    if (Idx == 1) return 2;
    if (Idx == 2) return 4;
    if (Idx == 3) return 5;
    return 7;
}

static function class<KFVeterancyTypes> PerkClassAt(int Idx)
{
    Idx = Idx % 7;
    if (Idx < 0) Idx += 7;
    if (Idx == 0) return class'KFVetSharpshooter';
    if (Idx == 1) return class'KFVetCommando';
    if (Idx == 2) return class'KFVetSupportSpec';
    if (Idx == 3) return class'KFVetBerserker';
    if (Idx == 4) return class'KFVetFieldMedic';
    if (Idx == 5) return class'KFVetFirebug';
    return class'KFVetDemolitions';
}

static function int PerkIndexOf(class<KFVeterancyTypes> Vet)
{
    local int I;
    for (I = 0; I < 7; I++)
        if (PerkClassAt(I) == Vet) return I;
    return 0;
}

static function string BuildCrossplayDeployUrl(string MapName, int DiffIdx, int ModeIdx, bool bNativeHands, bool bPhysReloads, optional int LengthIdx, optional int PerkIdxPlusOne)
{
    local string Url, CleanMap;
    ModeIdx = ModeIdx % 3; if (ModeIdx < 0) ModeIdx += 3;
    CleanMap = StripMapExtension(MapName);
    if (CleanMap == "") CleanMap = DefaultMapAt(0);
    Url = CleanMap $ ".rom?Game=" $ GameTypeForMap(CleanMap) $ "?Mutator=KFVRNetCrossplay.KFVRCrossplayMutator?Difficulty=" $ DifficultyValueAt(DiffIdx) $ "?KFVRMenu=0";
    if (LengthIdx >= 0 && LengthIdx <= 2) Url = Url $ "?GameLength=" $ LengthIdx;
    if (ModeIdx == 1) Url = Url $ "?Listen";
    if (ModeIdx == 2) Url = Url $ "?KFVRSandbox=1";
    else Url = Url $ "?KFVRSandbox=0";
    if (PerkIdxPlusOne >= 1 && PerkIdxPlusOne <= 7) Url = Url $ "?KFVRPerk=" $ (PerkIdxPlusOne - 1);
    if (bNativeHands) Url = Url $ "?KFVRNativeHands=1";
    if (bPhysReloads) Url = Url $ "?KFVRPhysicalReloads=1";
    return Url;
}
