// Pure analytical 2-bone arm IK, head clamping, pawn-local pose framing, and
// mesh-agnostic bind-basis math for multiplayer VR character presentation.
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
    // Keep elbows naturally tucked down & slightly behind the ribs (never flaring sideways);
    // only ease outward modestly when raising a hand high overhead.
    Raise = FClamp(ReachDir.Z, 0.0, 1.0);
    return Normal(Right * (Sign * (0.30 + 0.22 * Raise)) - Up * (0.86 - 0.18 * Raise) - Fwd * (0.40 - 0.18 * Raise));
}

// Bit-pack both hands' finger curls (3 bits each, 0..7) + grip roles (2 bits each) + action/cradle flags
// into ONE 26-bit positive int for zero-bloat 20 Hz networked VR finger tracking (30 finger bones!).
// Layout:
//   bits  0..2  : LeftThumb   (0..7)
//   bits  3..5  : LeftIndex   (0..7)
//   bits  6..8  : LeftGrip    (0..7)
//   bits  9..10 : LeftRole    (0..3)
//   bit   11    : bLeftAction
//   bit   12    : bLeftCradle
//   bits 13..15 : RightThumb  (0..7)
//   bits 16..18 : RightIndex  (0..7)
//   bits 19..21 : RightGrip   (0..7)
//   bits 22..23 : RightRole   (0..3)
//   bit   24    : bRightAction
//   bit   25    : bRightCradle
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

    // Subtle natural lean clamped to ~25 deg forward/back and ~21 deg left/right so corner peeks
    // and crouching look alive without ever folding the soldier mesh in half.
    FwdLean  = FClamp((HeadLocal.X - 2.0) / 38.0, -0.34, 0.46);
    SideLean = FClamp(HeadLocal.Y / 38.0, -0.38, 0.38);

    LeanUp = Normal(BUp + BFwd * FwdLean + BRight * SideLean);
    LeanRight = Normal(BRight - LeanUp * (BRight dot LeanUp));
    if (VSize(LeanRight) < 0.05) LeanRight = BRight;
    LeanFwd = Normal(LeanRight cross LeanUp);
    // Match KF_Soldier_Trip upright spine bone convention: +X = Up, +Y = -Fwd, +Z = -Right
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
