// Body-relative interaction location; presentation and gestures share one point.
class KFVRAmmoSupplyState extends Object;
static function vector ChestPosition(vector Head,rotator Body,float Units)
{
    local vector X,Y,Z;
    GetAxes(Body,X,Y,Z);
    // Lower-left tactical belt/vest magazine pouch (out of sightline & clear of upper-left Syringe).
    return Head+(X*0.16-Y*0.15-Z*0.50)*Units;
}
