// Installed-model profiles for the currently supported closed-bolt weapons.
class KFVRWeaponProfile extends Object;
static function name MagazineBone(KFWeapon W)
{
    if (KFVRTrackedSingle(W)!=None || KFVRTrackedDualies(W)!=None) return '9mm_Mag';
    if (KFVRTrackedDeagle(W)!=None || KFVRTrackedMK23(W)!=None || KFVRTrackedBullpup(W)!=None || KFVRTrackedSCAR(W)!=None) return 'Magazine';
    return '';
}
static function name ActionBone(KFWeapon W)
{
    if (KFVRTrackedSingle(W)!=None || KFVRTrackedDualies(W)!=None) return '9mm_slide';
    if (KFVRTrackedDeagle(W)!=None || KFVRTrackedMK23(W)!=None) return 'Slide';
    if (KFVRTrackedSCAR(W)!=None) return 'Charging_Bolt';
    // Bullpup_Trip has no separate action bone; it uses a physical attached L85A2 charging handle (HasVirtualAction).
    return '';
}
static function bool HasVirtualAction(KFWeapon W)
{
    return KFVRTrackedBullpup(W)!=None;
}
// All profiled closed-bolt weapons (pistols, SCAR, and Bullpup L85A2) now use full 2-state
// tactical/empty reload: tactical reload keeps the chambered round ready; empty reload requires
// pulling the slide / charging handle to chamber before firing!
static function bool FeedOnSeat(KFWeapon W) { return False; }
// Grip-and-pull removal is explicitly enabled only for the audited rifles.
static function bool SupportsMagazinePull(KFWeapon W)
{
    return KFVRTrackedBullpup(W)!=None || KFVRTrackedSCAR(W)!=None;
}
static function vector ActionAxis(KFWeapon W) { return vect(-1,0,0); }
// Authored normalized markers, sampled from the owner's installed Reload.
// Geometry/axes are measured at runtime, not copied out of the game assets.
static function name InsertionChassis(KFWeapon W)
{
    if (KFVRTrackedSingle(W)!=None) return '9mm_Gun';
    if (KFVRTrackedDeagle(W)!=None) return 'Gun';
    if (KFVRTrackedMK23(W)!=None) return 'MK23';
    if (KFVRTrackedBullpup(W)!=None) return 'Bullpup';
    if (KFVRTrackedSCAR(W)!=None) return 'Scar';
    return '';
}
// These audited magazine/slide parts are direct children of their chassis.
// Keep separate parent selectors so future assets need not share a hierarchy.
// Other mechanisms retain their existing translation path until audited.
static function name MagazineTranslationParent(KFWeapon W)
{
    return InsertionChassis(W);
}
static function name ActionTranslationParent(KFWeapon W)
{
    if (ActionBone(W)=='') return '';
    return InsertionChassis(W);
}
static function vector InsertionFrames(KFWeapon W)
{
    if (KFVRTrackedSingle(W)!=None) return vect(0.55,0.60,0);
    if (KFVRTrackedDeagle(W)!=None) return vect(0.62,0.66,0);
    if (KFVRTrackedMK23(W)!=None) return vect(0.61,0.63,0);
    if (KFVRTrackedBullpup(W)!=None) return vect(0.62,0.76,0);
    if (KFVRTrackedSCAR(W)!=None) return vect(0.63,0.66,0);
    return vect(0,0,0);
}
// A negative marker means no measured native magazine grasp is available.
static function float MagazineGraspFrame(KFWeapon W)
{
    if (KFVRTrackedSingle(W)!=None) return 0.4;
    if (KFVRTrackedDeagle(W)!=None || KFVRTrackedMK23(W)!=None) return 0.56;
    if (KFVRTrackedBullpup(W)!=None) return 0.62;
    if (KFVRTrackedSCAR(W)!=None) return 0.58;
    return -1;
}
// SCAR's long magazine has a distant origin; native finger contact is audited.
// Keep the stricter default for every other model. Bounds are metres.
static function float MagazineGraspLimit(KFWeapon W)
{
    if (KFVRTrackedSCAR(W)!=None) return 0.19;
    return 0.18;
}
static function bool SupportsOffhand(KFWeapon W)
{
    return KFVRTrackedBullpup(W)!=None || KFVRTrackedSCAR(W)!=None;
}
// Fixed authored overhand frame, not a pose sampled from the stock Reload.
// Converted native left-hand axes: +X fingers, +Y curl/palm side, +Z thumb.
// Put fingers across gun +Y, palm down -Z and thumb toward the rear -X.
static function rotator ActionPalmFrame(KFWeapon W)
{
    local vector PX, PY, PZ;
    if (KFVRTrackedSCAR(W)!=None)
    {
        // Left-side charging handle pinch/hook pose (fingers reach forward-inward onto Charging_Bolt, thumb up).
        PX = Normal(vect(0.55, 0.80, -0.22));
        PZ = Normal(vect(-0.30, 0.0, 0.90));
        PY = Normal(PZ cross PX);
        PZ = Normal(PX cross PY);
        return OrthoRotation(PX, PY, PZ);
    }
    if (KFVRTrackedBullpup(W)!=None)
    {
        // L85A2 right-side charging handle: overhand reach from left across upper receiver
        // clearing the SUSAT/top rail cleanly, palm facing down-rear onto the hooked handle.
        PX = Normal(vect(0.20, 0.84, -0.50));
        PY = Normal(vect(-0.42, -0.40, -0.81));
        PY = Normal(PY - PX * (PY dot PX));
        PZ = Normal(PX cross PY);
        return OrthoRotation(PX, PY, PZ);
    }
    if (ActionBone(W)!='')
        return OrthoRotation(vect(0,1,0),vect(0,0,-1),vect(-1,0,0));
    return rot(0,0,0);
}
// Provisional palm contact, in metres relative to the action bone origin.
static function vector ActionPalmOffset(KFWeapon W)
{
    if (KFVRTrackedSCAR(W)!=None) return vect(-0.045,-0.055,0.008);
    if (KFVRTrackedBullpup(W)!=None) return vect(-0.010,-0.040,0.047);
    if (ActionBone(W)!='') return vect(-0.02,-0.035,0.025);
    return vect(0,0,0);
}
static function float ActionTravel(KFWeapon W)
{
    if (ActionBone(W)=='' && !HasVirtualAction(W)) return 0;
    if (KFVRTrackedSCAR(W)!=None) return 0.075;
    if (KFVRTrackedBullpup(W)!=None) return 0.078;
    if (KFVRTrackedMK23(W)!=None) return 0.046;
    return 0.05;
}
static function KFVRManualReload Manual(KFWeapon W)
{
    if (KFVRTrackedSingle(W)!=None) return KFVRTrackedSingle(W).Manual;
    if (KFVRTrackedDeagle(W)!=None) return KFVRTrackedDeagle(W).Manual;
    if (KFVRTrackedMK23(W)!=None) return KFVRTrackedMK23(W).Manual;
    if (KFVRTrackedBullpup(W)!=None) return KFVRTrackedBullpup(W).Manual;
    if (KFVRTrackedSCAR(W)!=None) return KFVRTrackedSCAR(W).Manual;
    return None;
}
static function BindManual(KFWeapon W,KFVRManualReload M)
{
    if (KFVRTrackedSingle(W)!=None) KFVRTrackedSingle(W).Manual=M;
    if (KFVRTrackedDeagle(W)!=None) KFVRTrackedDeagle(W).Manual=M;
    if (KFVRTrackedMK23(W)!=None) KFVRTrackedMK23(W).Manual=M;
    if (KFVRTrackedBullpup(W)!=None) KFVRTrackedBullpup(W).Manual=M;
    if (KFVRTrackedSCAR(W)!=None) KFVRTrackedSCAR(W).Manual=M;
}
