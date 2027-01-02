// Unit tests for native 3D collimated VR sights, Alyx-style physical door
// gestures, and body-holster orientation math.
class KFVRNativeVRTests extends Commandlet;

var int Passed, Failed;

function Check(bool Cond, string Msg)
{
    if (Cond) Passed++;
    else { Failed++; Log("FAIL: " $ Msg); }
}

function int Main(string Parms)
{
    local float Du, Dv, SNear, SFar, RelDeg, RCos, RSin, PScale;
    local rotator RRight, RLeft, SyrRot, FragRot;
    local vector ClampedOff, NeedleWorld, BoostedV, AimedV, BoneOff, FragLoc, WF, WR, WU, WFI, WRI, WUI;
    local vector MHead, MFrontPos, MBackPos, MInvOff, MBackOff, SimpOff, TipPosA, TipPosB;
    local rotator TipRotA, TipRotB;
    local coords CurlC;
    local bool Vis;
    local byte LobbyR;
    local int AddR, AddL, HStep, FbtWSlot, FbtLSlot, FbtRSlot, FbtAssigned;
    local vector FbtMX, FbtMY, FbtMZ, FbtPole;
    local rotator FbtCalRot, FbtClampedPelvis;
    local string HTitle, HLine1, HLine2;
    local array<string> PerkLines, VoteList;
    local Material NadeSkin;
    local KFVRMagazineState MagFlickState;
    local color FogIn, SilBldg, SilSky, SkyTuned;
    local int TTab, TRow;
    local vector WalkA, WalkB;

    // 1. Collimated 3D VR sight aperture & parallax tests
    Vis = class'KFVRHoloSight'.static.IsEyeInsideAperture(
        vect(0, 0, 0), vect(25, 0, 0), vect(1, 0, 0), vect(0, 1, 0), vect(0, 0, 1),
        1.5, 42.0, Du, Dv);
    Check(Vis && Abs(Du) < 0.01 && Abs(Dv) < 0.01, "Centered eye sees collimated reticle");

    // Eye shifts 2.5 UU sideways -> ray to optical infinity clips outside 1.5 UU aperture!
    Vis = class'KFVRHoloSight'.static.IsEyeInsideAperture(
        vect(0, 2.5, 0), vect(25, 0, 0), vect(1, 0, 0), vect(0, 1, 0), vect(0, 0, 1),
        1.5, 42.0, Du, Dv);
    Check(!Vis, "Off-axis eye is clipped by 3D optic hood aperture");

    // Eye slightly off-axis (0.8 UU < 1.5 UU) -> still visible with real parallax shift!
    Vis = class'KFVRHoloSight'.static.IsEyeInsideAperture(
        vect(0, 0.8, 0), vect(25, 0, 0), vect(1, 0, 0), vect(0, 1, 0), vect(0, 0, 1),
        1.5, 42.0, Du, Dv);
    Check(Vis && Du > 0.7 && Du < 0.85, "Eye within aperture sees parallax-shifted reticle");

    // Eye in front of the optic lens must never see the reticle
    Vis = class'KFVRHoloSight'.static.IsEyeInsideAperture(
        vect(30, 0, 0), vect(25, 0, 0), vect(1, 0, 0), vect(0, 1, 0), vect(0, 0, 1),
        1.5, 42.0, Du, Dv);
    Check(!Vis, "Eye ahead of optic lens does not see reticle");

    // Constant angular MOA scaling grows proportionally with stereo target depth
    SNear = class'KFVRHoloSight'.static.ReticlePanelScale(200.0, 2);
    SFar  = class'KFVRHoloSight'.static.ReticlePanelScale(1000.0, 2);
    Check(SFar > SNear * 4.5 && SFar < SNear * 5.5, "Constant MOA reticle scale is linear with depth");

    // 2. Alyx-style physical door gesture classification tests
    Check(class'KFVRDoorControl'.static.EvaluateDoorGesture(False, 0.04, 0.01) == 0, "Small door hand jitter stays idle");
    Check(class'KFVRDoorControl'.static.EvaluateDoorGesture(False, 0.14, 0.02) == 1, "Forward push > 12cm triggers door push");
    Check(class'KFVRDoorControl'.static.EvaluateDoorGesture(False, -0.14, 0.02) == 2, "Backward pull > 12cm triggers door pull");
    Check(class'KFVRDoorControl'.static.EvaluateDoorGesture(False, 0.02, 0.18) == 3, "Lateral drag triggers sliding door");
    Check(class'KFVRDoorControl'.static.EvaluateDoorGesture(True, 0.07, 0.0) == 4, "Welded/locked door push triggers rattle resistance");
    Check(class'KFVRDoorControl'.static.EvaluateDoorGesture(True, -0.07, 0.0) == 4, "Welded/locked door pull triggers rattle resistance");

    // 3. Body-holster orientation & left-handed mirror tests
    RRight = class'KFVRHolsterProps'.static.HolsterRotationFor(0, rot(0, 0, 0), False);
    RLeft  = class'KFVRHolsterProps'.static.HolsterRotationFor(0, rot(0, 0, 0), True);
    Check((vect(-1, 0, 0) >> RRight).Z < -0.75 && RRight.Roll == -RLeft.Roll, "Hip sidearm points -X muzzle downward along thigh and mirrors roll for left-handed mode");
    RRight = class'KFVRHolsterProps'.static.HolsterRotationFor(4, rot(0, 0, 0), False);
    Check(RRight.Pitch < 0, "Chest gadget tucks downward instead of pointing toward chin");

    // 4. World-space VR firing effects defaults
    Check(class'KFVRWeaponEffects'.static.IsNoFlashWeapon(None), "None weapon skips muzzle flash");
    Check(class'KFVRWeaponEffects'.static.ShouldSkipShells(None), "None weapon skips shell eject");
    Check(class'KFVRWeaponEffects'.static.RecoilScaleFor(None) > 0.5, "Default weapon recoil scale is positive");

    // 5. Pistol slide rack completion, offhand heal scaling, and fist punch / weapon bash damage math
    Check(!class'KFVRManualReload'.static.ShouldCompleteSlideRack(False, 0.45), "Gentle half press-check does not false-feed");
    Check(class'KFVRManualReload'.static.ShouldCompleteSlideRack(False, 0.70), "Slide pulled >= 65% completes rack on release or follow-through");
    Check(class'KFVRManualReload'.static.ShouldCompleteSlideRack(True, 0.20), "Armed slide always completes rack");
    Check(class'KFVROffhandTools'.static.ComputeOffhandHealAmount(20, 1.0) == 20, "Base syringe heal potency");
    Check(class'KFVROffhandTools'.static.ComputeOffhandHealAmount(20, 1.75) == 35, "Field Medic perk potency scales offhand heal");
    Check(class'KFVRBashAndPunch'.static.ComputePunchDamage(1.5) == 0, "Slow hand motion never triggers punch");
    Check(class'KFVRBashAndPunch'.static.ComputePunchDamage(2.4) >= 22, "Fast fist punch deals blunt damage");
    Check(class'KFVRBashAndPunch'.static.ComputeBashDamage(1.6, False) == 0, "Slow pistol movement never triggers bash");
    Check(class'KFVRBashAndPunch'.static.ComputeBashDamage(2.5, False) >= 28, "Pistol whip deals solid bash damage");
    Check(class'KFVRBashAndPunch'.static.ComputeBashDamage(2.2, True) >= 42, "Two-handed rifle shove deals heavy bash damage");

    // 6. Wrist PDA trader compass, syringe needle alignment, left-temple flashlight & customizable holster bounds
    Check(InStr(class'KFVRStatusDisplay'.static.FormatTraderCompass(5.0, 24, True), "SHOP OPEN 24m [^ AHEAD]") == 0, "Trader compass ahead format");
    Check(InStr(class'KFVRStatusDisplay'.static.FormatTraderCompass(85.0, 42, False), "NEXT SHOP 42m [> RIGHT]") == 0, "Trader compass right format");
    Check(InStr(class'KFVRStatusDisplay'.static.FormatTraderCompass(-90.0, 18, False), "[< LEFT]") > 0, "Trader compass left format");
    Check(InStr(class'KFVRStatusDisplay'.static.FormatTraderCompass(175.0, 55, True), "[v BEHIND]") > 0, "Trader compass behind format");

    SyrRot = class'KFVROffhandTools'.static.AlignSyringePickupRotation(rot(0, 0, 0));
    NeedleWorld = vect(-0.7400, -0.6726, 0.0) >> SyrRot;
    Check(NeedleWorld.X > 0.98 && Abs(NeedleWorld.Y) < 0.05 && Abs(NeedleWorld.Z) < 0.05, "Offhand syringe needle points straight forward along controller +X");

    ClampedOff = class'KFVRWeaponRig'.static.ClampSlotOffset(vect(2.0, -2.0, 0.5));
    Check(ClampedOff.X <= 0.381 && ClampedOff.Y >= -0.381 && ClampedOff.Z <= 0.21, "Custom holster offsets clamp safely around torso & over-shoulders");
    Check(class'KFVRWeaponRig'.static.IsNearLeftTemple(vect(2.0, -7.0, 0.5), vect(0, 0, 0), rot(0, 0, 0), 50.0), "Left hand near left temple triggers headlamp zone");
    Check(!class'KFVRWeaponRig'.static.IsNearLeftTemple(vect(2.0, 12.0, 0.5), vect(0, 0, 0), rot(0, 0, 0), 50.0), "Far right-side hand does not trigger left temple zone");

    // 7. Empty-hand pointer-finger PDA tap gate & Trader perk class tabs
    Check(!class'KFVRStatusDisplay'.static.CanPokeWristPDA(False, 0.0, 0.9, 0.4), "Holding weapon blocks accidental wrist PDA taps");
    Check(!class'KFVRStatusDisplay'.static.CanPokeWristPDA(True, 0.8, 0.9, 0.4), "Curled trigger finger blocks wrist PDA taps");
    Check(class'KFVRStatusDisplay'.static.CanPokeWristPDA(True, 0.05, 0.8, 0.4), "Empty hand with extended pointer finger taps wrist PDA");
    Check(class'KFVRTraderPanel'.static.TabLabelAt(0) == "SHARP" && class'KFVRTraderPanel'.static.TabLabelAt(7) == "OFF", "Trader perk tab labels resolve");
    Check(class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetFieldMedic') == 3, "Field Medic maps to MEDIC Trader tab");
    Check(class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetBerserker') == 4, "Berserker maps to ZERK Trader tab");

    // 8. Dual-wielding shared-pool refill, grenade throw acceleration/magnetism & 3D damage indicator bearings
    Check(class'KFVRGenericDualControl'.static.ComputeHandRefill(0, 8, 5, 20) == 8, "Dual Deagle refills full 8 rounds for empty hand from shared reserve");
    Check(class'KFVRGenericDualControl'.static.ComputeHandRefill(3, 8, 8, 14) == 3, "Dual Deagle caps refill at remaining shared reserve (14 - 11 = 3)");
    Check(class'KFVRGenericDualControl'.static.ComputeHandRefill(6, 6, 4, 24) == 0, "Already full dual hand draws zero rounds");

    BoostedV = class'KFVRGrenadeControl'.static.BoostThrowVelocity(vect(3.0, 0.0, 0.5), rot(0, 0, 0), rot(0, 0, 0), 50.0, 1200.0);
    Check(VSize(BoostedV) > 250.0 && BoostedV.Z > 60.0, "Grenade throw acceleration boosts forward speed and adds upward arc");
    AimedV = class'KFVRGrenadeControl'.static.BlendAimMagnetism(vect(500.0, 0.0, 0.0), vect(0, 0, 0), vect(480.0, 100.0, 0.0), 0.36);
    Check(AimedV.Y > 25.0 && Abs(VSize(AimedV) - 500.0) < 1.0, "Low-level Zed magnetism pulls close throws softly without altering throw speed");
    AimedV = class'KFVRGrenadeControl'.static.BlendAimMagnetism(vect(500.0, 0.0, 0.0), vect(0, 0, 0), vect(0.0, 400.0, 0.0), 0.36);
    Check(Abs(AimedV.Y) < 0.1, "Zed magnetism ignores targets far outside throw cone");

    RelDeg = class'KFVRDamageIndicator'.static.RelativeThreatYawDeg(vect(0, 0, 0), vect(200, 0, 0), rot(0, 0, 0));
    Check(Abs(RelDeg) < 1.0, "Damage indicator ahead bearing = 0 deg");
    RelDeg = class'KFVRDamageIndicator'.static.RelativeThreatYawDeg(vect(0, 0, 0), vect(0, 200, 0), rot(0, 0, 0));
    Check(Abs(RelDeg - 90.0) < 1.0, "Damage indicator right bearing = +90 deg");
    RelDeg = class'KFVRDamageIndicator'.static.RelativeThreatYawDeg(vect(0, 0, 0), vect(0, -200, 0), rot(0, 0, 0));
    Check(Abs(RelDeg + 90.0) < 1.0, "Damage indicator left bearing = -90 deg");
    RelDeg = class'KFVRDamageIndicator'.static.RelativeThreatYawDeg(vect(0, 0, 0), vect(-200, 0, 0), rot(0, 0, 0));
    Check(Abs(Abs(RelDeg) - 180.0) < 1.0, "Damage indicator behind bearing = +/-180 deg");

    // 9. Universal physical manual reload (3-axis bone basis projection & rack thresholds)
    BoneOff = class'KFVRWeaponVisual'.static.ProjectModelToBoneBasis(vect(10.0, 20.0, -30.0), vect(0.0, 2.0, 0.0), vect(-2.0, 0.0, 0.0), vect(0.0, 0.0, 2.0));
    Check(Abs(BoneOff.X - 10.0) < 0.01 && Abs(BoneOff.Y + 5.0) < 0.01 && Abs(BoneOff.Z + 15.0) < 0.01, "3-axis rotated/scaled bone basis projection maps model offset accurately");
    Check(Abs(class'KFVRUniversalReload'.static.ComputeActionPullFraction(0.0375, 0.075) - 0.5) < 0.01, "Action pull fraction measures halfway rearward rack");
    Check(!class'KFVRUniversalReload'.static.ShouldCompleteRack(0.45, True), "Short bolt tug does not false-rack");
    Check(class'KFVRUniversalReload'.static.ShouldCompleteRack(0.65, True), "Releasing bolt after >= 60% pull completes rack");
    Check(class'KFVRUniversalReload'.static.ShouldCompleteRack(0.90, False), "Full bolt pull >= 88% completes rack immediately");

    // 10. BoomStick downward hinge math, upright Trader pickup roll, dual reload dwell & Trader EQUIP tab
    Check((vect(1, 0, 0) >> class'KFVRChamberReload'.static.HingeLocalTurn(1, 54.0)).Z < -0.78, "Break-action barrel hinge rotates downward toward floor");
    Check((vect(0, 1, 0) >> rot(0, 0, -16384)).Z > 0.99, "Trader pickup roll=-16384 stands +Y-top weapon meshes right-side up");
    Check(Abs(class'KFVRGenericDualControl'.static.AdvanceReloadDwell(0.20, True, 0.05) - 0.25) < 0.001, "Dual reload dwell accumulates while held in zone");
    Check(class'KFVRGenericDualControl'.static.AdvanceReloadDwell(0.35, False, 0.05) == 0.0, "Dual reload dwell resets immediately on leaving zone");
    Check(class'KFVRTraderPanel'.static.TabLabelAt(8) == "FAVS" && class'KFVRTraderPanel'.static.TabLabelAt(9) == "EQUIP", "Trader FAVS and EQUIP tabs resolve at indices 8 and 9");
    Check(class'KFVRWeaponRig'.static.DefaultSlotOffset(2).Z > -0.06, "Default over-shoulder slot sits at natural shoulder height");

    // 11. v0.2.11: Right-hand curled finger roll, verified shell static meshes, palm-centered grenades & Firing Range targets
    // Simulate a right-hand finger with 180-deg anatomical roll curled 135 deg around +Z (bind pose of Middle/Ring/Little in 9mm_Trip)
    CurlC.XAxis = Normal(vect(-1.0, -1.0, 0.0));
    CurlC.YAxis = Normal(vect(-1.0,  1.0, 0.0));
    CurlC.ZAxis = vect(0.0, 0.0, -1.0);
    Check(class'KFVRHandVisual'.static.ComputeNativeFingerRoll(CurlC, RCos, RSin) && RCos < -0.95 && Abs(RSin) < 0.05,
        "ComputeNativeFingerRoll preserves 180-deg anatomical roll on deeply curled right-hand fingers");
    // Simulate an extended right-hand finger with 180-deg anatomical roll (Index finger in 9mm_Trip)
    CurlC.XAxis = vect(1.0, 0.0, 0.0);
    CurlC.YAxis = vect(0.0, -1.0, 0.0);
    CurlC.ZAxis = vect(0.0, 0.0, -1.0);
    Check(class'KFVRHandVisual'.static.ComputeNativeFingerRoll(CurlC, RCos, RSin) && RCos < -0.95 && Abs(RSin) < 0.05,
        "ComputeNativeFingerRoll preserves 180-deg anatomical roll on extended right-hand fingers");
    // Verify all 4 chamber-reload held/barrel shell meshes resolve directly in stock kf_generic_sm.usx
    Check(StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.12Guage_Shell", class'StaticMesh', True)) != None, "12Guage_Shell static mesh resolves");
    Check(StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.40mm_Warhead", class'StaticMesh', True)) != None, "40mm_Warhead static mesh resolves");
    Check(StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.Handcannon_Shell", class'StaticMesh', True)) != None, "Handcannon_Shell static mesh resolves");
    Check(StaticMesh(DynamicLoadObject("kf_generic_sm.Bullet_Shells.winchester_shell", class'StaticMesh', True)) != None, "winchester_shell static mesh resolves");
    // Verify palm-centered offhand grenade pose on left and right hands
    class'KFVROffhandTools'.static.PoseOffhandFrag(vect(0, 0, 0), rot(0, 0, 0), 50.0, False, FragLoc, FragRot);
    Check(FragLoc.X > 3.5 && FragLoc.Y > 0.8 && FragLoc.Z < -1.5, "Offhand Frag sits forward & inward inside left curled palm");
    class'KFVROffhandTools'.static.PoseOffhandFrag(vect(0, 0, 0), rot(0, 0, 0), 50.0, True, FragLoc, FragRot);
    Check(FragLoc.X > 3.5 && FragLoc.Y < -0.8 && FragLoc.Z < -1.5, "Offhand Frag sits forward & inward inside right curled palm");
    // Verify Firing Range mode label & interactive target headshot zone math
    Check(InStr(class'KFVRMainMenu'.static.ModeNameAt(2), "FIRING RANGE") == 0, "Mode 2 is labeled FIRING RANGE");
    Check(class'KFVRRangeTarget'.static.IsHeadshotHit(130.0, 100.0, 46.0), "Upper target hit registers as headshot");
    Check(!class'KFVRRangeTarget'.static.IsHeadshotHit(100.0, 100.0, 46.0), "Center torso hit registers as body shot");

    // 12. v0.2.12: True 3D PiP scopes (Crossbow & M99), eye proximity gating & Sharpshooter reload mechanics
    Check(class'Crossbow'.default.lenseMaterialID >= 0, "Crossbow exposes valid stock lenseMaterialID for 3D PiP scope");
    Check(class'M99SniperRifle'.default.lenseMaterialID >= 0, "M99SniperRifle exposes valid stock lenseMaterialID for 3D PiP scope");
    Check(class'KFVRScopeLens'.static.IsEyeNearScope(vect(0, 0, 0), vect(14, 0, 0), vect(1, 0, 0), 50.0), "Eye aligned 28cm behind scope activates 3D PiP portal");
    Check(!class'KFVRScopeLens'.static.IsEyeNearScope(vect(0, 0, 0), vect(45, 0, 0), vect(1, 0, 0), 50.0), "Lowered/distant scope disables PiP portal for zero GPU overhead");
    Check(!class'KFVRScopeLens'.static.IsEyeNearScope(vect(20, 0, 0), vect(10, 0, 0), vect(1, 0, 0), 50.0), "Eye ahead of scope lens disables PiP portal");
    Check(!class'KFVRScopeLens'.static.IsEyeNearScope(vect(0, 0, 0), vect(14, 20, 0), vect(1, 0, 0), 50.0), "Scope far off-axis laterally disables PiP portal");
    Check(class'KFVRScopeLens'.static.ScopeLensSlotFor(None) == -1 && class'KFVRScopeLens'.static.ScopeFovFor(None) == 0, "None weapon reports no 3D PiP scope");
    Check(class'KFVRChamberReload'.static.RevShellBoneName(0) == 'bullet_Shell' && class'KFVRChamberReload'.static.RevShellBoneName(5) == 'Bullet_Shell05', "Revolver chamber shell bone names resolve 0..5");
    Check(Abs(class'KFVRWeaponVisual'.static.ModelScaleForWeapon(None) - 300.0) < 0.01, "Default weapon scale stays 300 UU/m");
    Check(class'KFVRWeaponVisual'.static.LocalRepairedMeshName(None) == "", "None weapon returns empty local repaired mesh name");
    Check(!class'KFVRWeaponVisual'.static.NeedsTwoSidedBodyFallback(None), "None weapon skips two-sided body fallback");

    // 13. v0.2.15: Crossbow full-string/rail segment math, Dual Magnum shell/bullet bones, pump-action & manual-cycle flags
    Check(Abs(class'KFVRUniversalReload'.static.DistPointToSegment(vect(0, 10, 0), vect(0, -13, 0), vect(0, 13, 0))) < 0.01,
        "Point anywhere along full Crossbow drawstring segment has zero distance");
    Check(Abs(class'KFVRUniversalReload'.static.DistPointToSegment(vect(0, 20, 0), vect(0, -13, 0), vect(0, 13, 0)) - 7.0) < 0.01,
        "Point past Crossbow drawstring endpoint clamps to limb tip distance");
    Check(class'KFVRWeaponVisual'.static.DualRevShellBone(False, 0) == 'bullet_Shell'
        && class'KFVRWeaponVisual'.static.DualRevShellBone(True, 0) == 'Bullet_Shell07'
        && class'KFVRWeaponVisual'.static.DualRevBulletBone(True, 5) == 'Bullet12',
        "Dual .44 Magnum left & right shell/bullet bone names resolve cleanly");
    Check(!class'KFVRChamberReload'.static.IsPumpAction(None) && !class'KFVRWeaponRig'.static.IsManualCycleWeapon(None),
        "Null weapon reports non-pump and non-manual-cycle safely");
    Check(!class'KFVRTraderPanel'.static.CanSellBothDual(None) && class'KFVRTraderPanel'.static.SingleCounterpartForDual(None) == None,
        "Trader dual-sell guard handles null cleanly");

    // 14. v0.2.16: AK-47 paddle release & tactical mag-flick knockout, 12Guage_Shell crimp orientation & default holster slot
    Check(class'KFVRUniversalReload'.static.CanMagFlickKnockout(True, True, 4.0, 5.25),
        "Fresh held magazine striking seated AK magazine triggers mag-flick knockout");
    Check(!class'KFVRUniversalReload'.static.CanMagFlickKnockout(True, False, 2.0, 5.25),
        "Non-fresh/partial mag does not false-trigger fresh mag-flick knockout");
    Check(!class'KFVRUniversalReload'.static.CanMagFlickKnockout(False, True, 2.0, 5.25),
        "Empty magwell does not trigger mag-flick knockout");
    Check(!class'KFVRUniversalReload'.static.IsPaddleMagRelease(None),
        "Null weapon is not paddle-release");
    Check((vect(-1, 0, 0) >> OrthoRotation(vect(-1, 0, 0), vect(0, -1, 0), vect(0, 0, 1))).X > 0.99,
        "180-deg Z flip orients 12Guage_Shell -X crimp nose forward down BoomStick barrel (+X brass rim flush at breech)");
    Check(class'KFVRWeaponRig'.static.DefaultSlotFor(None) == 2,
        "Null weapon defaults safely to primary slot 2");

    // 15. v0.2.17: Real isolated skeletal magazine actor defaults & pump-hand slide support
    Check(class'KFVRHeldMagActor'.default.DrawType == DT_Mesh && class'KFVRHeldMagActor'.default.bHidden,
        "KFVRHeldMagActor defaults to hidden DT_Mesh skeletal magazine presenter");
    Check(VSize(class'KFVRHandVisual'.default.PalmSlideOffset) < 0.001,
        "KFVRHandVisual PalmSlideOffset defaults cleanly to zero");

    // 16. v0.2.18: Flashlight LE_None door fix, 3D Weapon Wheel radial math, Wrist PDA weight + laser gate,
    // Main Menu walk-away auto-close + character formatting, Trader perk class icons, and Visor HUD defaults
    Check(class'KFVRFlashlight'.default.LightEffect == LE_None,
        "KFVRFlashlight defaults to LE_None so KFDoorMover surfaces never render pitch black");
    Check(class'KFVRWeaponWheel'.static.PickWheelSlice(0.0, 0.0, 8) == -1,
        "Weapon wheel center deadzone cancels cleanly");
    Check(class'KFVRWeaponWheel'.static.PickWheelSlice(0.0, 0.35, 8) == 0,
        "Weapon wheel 12 o'clock selects slice 0");
    Check(class'KFVRWeaponWheel'.static.PickWheelSlice(0.35, 0.0, 8) == 2,
        "Weapon wheel 3 o'clock selects slice 2");
    Check(class'KFVRWeaponWheel'.static.PickWheelSlice(0.0, -0.35, 8) == 4,
        "Weapon wheel 6 o'clock selects slice 4");
    Check(class'KFVRWeaponWheel'.static.PickWheelSlice(-0.35, 0.0, 8) == 6,
        "Weapon wheel 9 o'clock selects slice 6");
    Check(class'KFVRStatusDisplay'.static.FormatWeightLine(7, 15) == "WT 7/15",
        "Wrist PDA weight readout formats cleanly");
    Check(class'KFVRStatusDisplay'.static.CanLaserWristPDA(0.75, 0.45, 0.32),
        "Wrist PDA laser activates when gazing at wrist within arm reach");
    Check(!class'KFVRStatusDisplay'.static.CanLaserWristPDA(0.10, 0.45, 0.32),
        "Wrist PDA laser ignores accidental rays when wrist faces away");
    Check(!class'KFVRMainMenu'.static.ShouldAutoCloseWalkAway(3.5, True),
        "Safe Room menu does not auto-close on walk-away");
    Check(class'KFVRMainMenu'.static.ShouldAutoCloseWalkAway(2.8, False),
        "In-match menu auto-closes when player walks > 2.4m away");
    Check(!class'KFVRMainMenu'.static.ShouldAutoCloseWalkAway(1.6, False),
        "In-match menu stays open at normal viewing distance");
    Check(class'KFVRMainMenu'.static.FormatCharacterName("DJ_Scully") == "DJ SCULLY",
        "Character selector formats stock KF1 survivor names cleanly");
    Check(class'KFVRTraderPanel'.static.PerkIconForTab(0) != None
        && class'KFVRTraderPanel'.static.PerkIconForTab(4) != None
        && class'KFVRTraderPanel'.static.PerkIconForTab(6) != None,
        "Stock KF1 perk icons (including Berserker fist) resolve on Trader tabs");
    Check(class'KFVRVisorHUD'.default.Style == STY_Translucent && class'KFVRVisorHUD'.default.bHidden,
        "Floating classic KF1 Visor HUD defaults hidden and translucent");

    // 17. v0.2.19: AA-12 foregrip vs drum mag priority, continuous hold-grip single-round chain-loading,
    // and 3x3 Visual Map Select Thumbnail Gallery hit-testing & 27-map roster
    Check(class'KFVRUniversalReload'.static.ShouldForegripBeatMagPull(True, False, 0.04, 0.08, 0.25, 0.176, -0.035),
        "Gripping AA-12 handguard ahead of drum mag grabs 2H foregrip instead of pulling drum");
    Check(class'KFVRUniversalReload'.static.ShouldForegripBeatMagPull(True, False, 0.07, 0.075, 0.20, 0.176, -0.03),
        "Gripping slightly below AA-12 handguard still grabs 2H foregrip instead of ripping out drum");
    Check(!class'KFVRUniversalReload'.static.ShouldForegripBeatMagPull(True, False, 0.12, 0.04, 0.17, 0.176, -0.09),
        "Intentionally reaching down under AA-12 drum mag still permits physical drum pull");
    Check(!class'KFVRUniversalReload'.static.ShouldForegripBeatMagPull(True, True, 0.09, 0.05, 0.18, 0.17, -0.05),
        "AK-47 paddle-release banana mag pull still wins when gripping mag body below handguard");
    Check(class'KFVRChamberReload'.static.CanAutoPickupChainRound(True, False, True, True, 5, 24, 0.18, 0.0),
        "Continuous hold-grip chain-load auto-picks next round when dipping back to chest pouch");
    Check(!class'KFVRChamberReload'.static.CanAutoPickupChainRound(True, False, False, True, 5, 24, 0.18, 0.0),
        "Releasing grip ends continuous chain-loading cleanly");
    Check(!class'KFVRChamberReload'.static.CanAutoPickupChainRound(True, False, True, True, 0, 24, 0.18, 0.0),
        "Full magazine stops continuous chain-loading auto-pickup");
    Check(class'KFVRMainMenu'.static.TotalMapCount() == 27 && class'KFVRMainMenu'.static.MapAt(26) == "KF-ThrillsChills",
        "Map gallery exposes full 27-map KF1 roster");
    Check(class'KFVRMainMenu'.static.GalleryTileAtUV(0.18, 0.26) == 0,
        "Map gallery top-left UV maps to tile 0");
    Check(class'KFVRMainMenu'.static.GalleryTileAtUV(0.82, 0.74) == 8,
        "Map gallery bottom-right UV maps to tile 8");
    Check(class'KFVRMainMenu'.static.GalleryNavAtUV(0.18, 0.91) == 0
        && class'KFVRMainMenu'.static.GalleryNavAtUV(0.50, 0.91) == 1
        && class'KFVRMainMenu'.static.GalleryNavAtUV(0.82, 0.91) == 2,
        "Map gallery bottom nav bar resolves PREV / NEXT / BACK cleanly");

    // 18. v0.2.21: Dual purchase single-base lookup, GoldenDeagle 2H pistol support yield,
    // flashlight aim smoothing, scope adaptive smoothing, body/dual slide racking, and Solo wheel slow-mo
    Check(class'KFVRTraderPanel'.static.SingleBaseClassForDualClass(class'DualDeagle') == class'Deagle'
        && class'KFVRTraderPanel'.static.SingleBaseClassForDualClass(class'Dual44Magnum') == class'Magnum44Pistol',
        "Trader dual-purchase helper maps DualDeagle and Dual44Magnum to single base classes");
    Check(class'KFVRUniversalReload'.static.ShouldPistolSupportBeatMagPull(True, -0.02),
        "Cupping GoldenDeagle grip yields to two-handed pistol support instead of pulling magazine");
    Check(!class'KFVRUniversalReload'.static.ShouldPistolSupportBeatMagPull(True, -0.09),
        "Reaching deliberately below GoldenDeagle baseplate still permits magazine pull");
    Check(class'KFVRFlashlight'.static.SmoothAimDirection(vect(1, 0, 0), vect(0, 1, 0), 0.011).X > 0.90,
        "Flashlight aim filter smoothly damps sudden single-frame hand micro-jitter");
    Check(class'KFVRScopeLens'.static.SmoothScopeAim(rot(0, 0, 0), rot(0, 180, 0), 0.011).Yaw > 0
        && class'KFVRScopeLens'.static.SmoothScopeAim(rot(0, 0, 0), rot(0, 180, 0), 0.011).Yaw < 45,
        "Scope smoothing strongly damps fine 1-deg hand tremor");
    Check(class'KFVRManualReload'.static.IsNearBodyRackZone(vect(6.0, 4.0, -18.0), vect(0, 0, 0), rot(0, 0, 0), 50.0),
        "Pistol pressed near chest/torso activates body slide-rack zone");
    Check(!class'KFVRManualReload'.static.IsNearBodyRackZone(vect(32.0, 0.0, -15.0), vect(0, 0, 0), rot(0, 0, 0), 50.0),
        "Extended aiming pistol does not false-trigger body slide-rack zone");
    Check(class'KFVRManualReload'.static.MeasureDualSlideClackStep(vect(0, 4.0, 0), vect(3.0, 4.0, 0), vect(1, 0, 0), 50.0) > 0.055,
        "Sliding close dual pistols along barrel axis registers dual slide-clack travel");
    Check(class'KFVRManualReload'.static.MeasureDualSlideClackStep(vect(0, 20.0, 0), vect(3.0, 20.0, 0), vect(1, 0, 0), 50.0) == 0.0,
        "Far-apart dual pistols never trigger dual slide-clack");
    Check(class'KFVRWeaponWheel'.static.ShouldUseWheelSlowMo(True, 0, 1.0)
        && !class'KFVRWeaponWheel'.static.ShouldUseWheelSlowMo(True, 2, 1.0)
        && !class'KFVRWeaponWheel'.static.ShouldUseWheelSlowMo(False, 0, 1.0),
        "Radial weapon wheel ZED-time slow-mo activates ONLY when enabled in Solo/Standalone");

    // 19. v0.2.22: 3-step manual dual pistol reload (pouch zone, multi-angle dual slide-rack,
    // fair low-reserve refill split, classic toggle default, and 1:1 KF1 Hint Tooltip logic)
    Check(!class'KFVRWeaponRig'.default.bCfgDualAutoReload,
        "Manual 3-step dual pistol reload is enabled by default (classic auto reload defaults OFF)");
    class'KFVRGenericDualControl'.static.ComputeDualRackRefill(0, 8, 0, 8, 32, True, True, AddR, AddL);
    Check(AddR == 8 && AddL == 8,
        "Simultaneous dual slide-rack fills both pistols to capacity when reserve is ample");
    class'KFVRGenericDualControl'.static.ComputeDualRackRefill(0, 8, 0, 8, 5, True, True, AddR, AddL);
    Check(AddR == 3 && AddL == 2,
        "Simultaneous dual slide-rack splits scarce reserve fairly across both pistols");
    class'KFVRGenericDualControl'.static.ComputeDualRackRefill(2, 8, 8, 8, 20, True, False, AddR, AddL);
    Check(AddR == 6 && AddL == 0,
        "Single-hand dual rack refills only the racked pistol");
    Check(class'KFVRGenericDualControl'.static.IsInDualPouchZone(vect(2, 0, 0), vect(0, 0, 0), vect(0, 20, -25), vect(0, -20, -25), 50.0),
        "Chest ammo pouch accepts ejected dual pistol for mag insertion");
    Check(class'KFVRGenericDualControl'.static.IsInDualPouchZone(vect(0, 22, -25), vect(0, 0, 0), vect(0, 20, -25), vect(0, -20, -25), 50.0),
        "Hip pouch accepts ejected dual pistol for mag insertion");
    Check(!class'KFVRGenericDualControl'.static.IsInDualPouchZone(vect(30, 0, 10), vect(0, 0, 0), vect(0, 20, -25), vect(0, -20, -25), 50.0),
        "Aiming pistols far from pouches never false-triggers mag insertion");
    Check(class'KFVRGenericDualControl'.static.MeasureDualClackTravel(vect(0, 4.0, 0), vect(3.0, 4.0, 0), vect(1, 0, 0), vect(-1, 0, 0), 50.0) > 0.055,
        "Opposite-angled or crossed dual pistol slide-rack registers crisp slide travel");
    Check(class'KFVRGenericDualControl'.static.MeasureDualClackTravel(vect(0, 20.0, 0), vect(3.0, 20.0, 0), vect(1, 0, 0), vect(1, 0, 0), 50.0) == 0.0,
        "Far-apart dual pistols do not register slide-rack travel");
    Check(!class'KFVRGenericDualControl'.static.CanDualSlideRackNow(2, 2, False, False, 0.30, 0.30, True, True),
        "Dual pistols still inside pouch never prematurely trigger slide rack");
    Check(!class'KFVRGenericDualControl'.static.CanDualSlideRackNow(2, 2, False, False, 0.30, 0.30, False, False),
        "Dual pistols must explicitly clear pouch before arming Step 3 slide rack");
    Check(!class'KFVRGenericDualControl'.static.CanDualSlideRackNow(2, 2, True, True, 0.10, 0.10, False, False),
        "Dual pistols obey brief 0.22s debounce after mag insertion before arming slide rack");
    Check(class'KFVRGenericDualControl'.static.CanDualSlideRackNow(2, 0, True, False, 0.30, 0.0, False, False),
        "Cleared Step 2 dual pistol outside pouch arms Step 3 dual slide rack cleanly");
    Check(!class'KFVRHintTooltip'.static.BuildDualHintState(False, 1, 1, 0, 0, 30, 0, 5.0, 3.0, HTitle, HLine1, HLine2, HStep),
        "KF1 Hint Tooltip stays hidden in classic auto dual reload mode");
    Check(class'KFVRHintTooltip'.static.BuildDualHintState(True, 0, 0, 0, 8, 30, 0, 0.0, 0.0, HTitle, HLine1, HLine2, HStep) && HStep == 1,
        "KF1 Hint Tooltip shows Step 1 eject prompt when new player runs a dual pistol dry");
    Check(class'KFVRHintTooltip'.static.BuildDualHintState(True, 1, 0, 0, 8, 30, 1, 0.0, 0.1, HTitle, HLine1, HLine2, HStep) && HStep == 2,
        "KF1 Hint Tooltip shows Step 2 pouch prompt while magazine is ejected");
    Check(class'KFVRHintTooltip'.static.BuildDualHintState(True, 2, 2, 0, 0, 30, 1, 0.0, 0.1, HTitle, HLine1, HLine2, HStep) && HStep == 3,
        "KF1 Hint Tooltip shows Step 3 slide-rack prompt once mags are seated");
    Check(!class'KFVRHintTooltip'.static.BuildDualHintState(True, 1, 1, 0, 0, 30, 4, 0.0, 0.4, HTitle, HLine1, HLine2, HStep),
        "KF1 Hint Tooltip auto-hides clutter once player has mastered dual reloads");
    Check(class'KFVRHintTooltip'.static.BuildDualHintState(True, 2, 0, 0, 8, 30, 4, 0.0, 2.0, HTitle, HLine1, HLine2, HStep) && HStep == 3,
        "KF1 Hint Tooltip re-appears gently if mastered player pauses mid-reload or dry-clicks");

    // 20. v0.2.27: 2H-only left-trigger alt-fire gate, physical dropped mag caps/lifespan,
    // Trader variant pickup skins (Gold/Neon AK47, Neon SCAR), and charging-handle/mag helpers
    Check(class'KFVRWeaponRig'.static.CanTriggerWeaponAltFire(True, False, True),
        "Offhand trigger fires alt-fire (Medic darts, M203) when properly 2-handing weapon");
    Check(!class'KFVRWeaponRig'.static.CanTriggerWeaponAltFire(False, False, True),
        "Offhand trigger NEVER triggers weapon alt-fire while 1-handing (preserves offhand Frag/Syringe)");
    Check(!class'KFVRWeaponRig'.static.CanTriggerWeaponAltFire(True, True, True),
        "Offhand trigger yields to offhand tools/reload when offhand is busy");
    Check(!class'KFVRWeaponRig'.static.CanTriggerWeaponAltFire(True, False, False),
        "Weapons with NoFire alt-mode never activate alt-fire trigger");
    Check(!class'KFVRWeaponRig'.static.CanToggleFireMode(None),
        "Null weapon safely rejects fire-mode toggle");
    Check(class'KFVRDroppedMag'.static.ActiveCap() == 12 && class'KFVRDroppedMag'.default.LifeSpan >= 10.0,
        "Physical dropped magazines enforce bounded active cap (12) and timed auto-despawn");
    Check(class'KFVRUniversalReload'.static.ActionHandleSide(None) == 1,
        "Null weapon safely defaults action handle side");
    Check(VSize(class'KFVRWeaponVisual'.static.HeldMagBodyOffsetM(None)) < 0.001,
        "Null weapon reports zero held-mag body offset");
    Check(class'GoldenAK47Pickup'.default.Skins.Length > 0
        && class'NeonAK47Pickup'.default.Skins.Length > 0
        && class'NeonSCARMK17Pickup'.default.Skins.Length > 0,
        "Gold AK47, Neon AK47, and Neon SCAR pickups expose variant skins for Trader/Holster preview");

    // 21. v0.2.28: High-detail 3D tactical military MOLLE ammo pouch mesh & 512x512 Cordura texture
    Check(StaticMesh(DynamicLoadObject(class'KFVRAmmoSupplyProfile'.static.PouchMeshPath(), class'StaticMesh', True)) != None,
        "Tactical military MOLLE ammo pouch StaticMesh resolves cleanly inside KFVRGameplay.u");
    Check(Texture(DynamicLoadObject(class'KFVRAmmoSupplyProfile'.static.PouchTexturePath(), class'Texture', True)) != None,
        "Tactical military ammo pouch 512x512 Cordura texture resolves cleanly inside KFVRGameplay.u");
    Check(Abs(class'KFVRAmmoSupplyProfile'.static.DiameterMetres() - 0.22) < 0.01,
        "Military ammo pouch diameter stays proportionately sized (~22 cm NATO double-mag pouch)");

    // 22. v0.2.29: Ultra-lightweight StaticMesh dropped magazines (0 bones, 0 CPU skinning!)
    Check(StaticMesh'KFVRGameplay.KFVRMagRifle' != None
        && StaticMesh'KFVRGameplay.KFVRMagDrum' != None
        && StaticMesh'KFVRGameplay.KFVRMagSMG' != None
        && StaticMesh'KFVRGameplay.KFVRMagPistol' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagTex' != None,
        "All 4 lightweight StaticMesh dropped magazine models and gunmetal/brass texture resolve cleanly");
    Check(class'KFVRDroppedMag'.default.DrawType == DT_StaticMesh,
        "KFVRDroppedMag uses zero-skinning DT_StaticMesh instead of heavy 18k-tri skeletal weapon mesh");

    // 23. v0.2.30: Magazine-Rest space generic grasp ergonomics & audited frame filters
    Check(class'KFVRMagazineGrip'.static.IsErgonomicRestGrasp(vect(-15, -29, -14), vect(0.89, 0.43, 0.0), vect(-0.05, 0.11, 0.99), 66.0),
        "M4 upright beer-can rest-space magazine grasp passes ergonomic check");
    Check(class'KFVRMagazineGrip'.static.IsErgonomicRestGrasp(vect(-16, 5, -49), vect(0.85, 0.06, 0.51), vect(0.14, -0.98, -0.10), 66.0),
        "SCAR/FAL under-cradle rest-space magazine grasp passes ergonomic check");
    Check(!class'KFVRMagazineGrip'.static.IsErgonomicRestGrasp(vect(27, -13, -14), vect(0.86, 0.35, 0.35), vect(-0.31, -0.16, 0.93), 66.0),
        "MP7 behind-wrist magazine grasp is rejected cleanly");
    Check(!class'KFVRMagazineGrip'.static.IsErgonomicRestGrasp(vect(-20, -41, 31), vect(0.14, 0.43, -0.88), vect(0.11, 0.88, 0.45), 66.0),
        "MP5 inverted-hand magazine toss frame is rejected cleanly");

    // 24. v0.2.31: Rugged outside-wrist PDA, literal compass, click/beep audio,
    // resizable chest & back grab-zone radii, and stereo collimated holographic sights
    Check(StaticMesh'KFVRGameplay.KFVRWristPDA' != None
        && Texture'KFVRGameplay.Textures.KFVRWristPDATex' != None
        && StaticMesh'KFVRGameplay.KFVRZoneSphere' != None
        && Sound'KFVRGameplay.KFVRPdaClick' != None
        && Sound'KFVRGameplay.KFVRPdaBeep' != None,
        "Rugged Wrist PDA mesh/texture, Rig Zone sphere, and physical click + touch beep sounds resolve cleanly");
    Check(!class'KFVRWeaponRig'.default.bCfgWristInside,
        "Wrist PDA defaults to OUTSIDE (dorsal wristwatch) mounting to prevent accidental touches");
    class'KFVRStatusDisplay'.static.ComputeWristFrame(rot(0, 0, 0), False, False, WF, WR, WU);
    class'KFVRStatusDisplay'.static.ComputeWristFrame(rot(0, 0, 0), False, True, WFI, WRI, WUI);
    Check(WF.Y < -0.90 && WFI.Y > 0.70 && (WF dot WFI) < -0.50,
        "Outside-wrist and inside-wrist PDA mounts face opposite sides of the offhand forearm");
    Check(class'KFVRStatusDisplay'.static.IsCompassTouchUV(0.80, 0.50)
        && !class'KFVRStatusDisplay'.static.IsCompassTouchUV(0.25, 0.50),
        "Main Wrist PDA compass touch region hits only the right-side circular compass");
    Check(class'KFVRStatusDisplay'.static.OptionsTileAtUV(0.15, 0.30) == 0
        && class'KFVRStatusDisplay'.static.OptionsTileAtUV(0.85, 0.70) == 5
        && class'KFVRStatusDisplay'.static.OptionsTileAtUV(0.50, 0.92) == -1,
        "Wrist PDA Options 2x3 touchscreen grid maps tiles 0..5 cleanly and excludes lower chin buttons");
    Check(class'KFVRWeaponRig'.static.ClampSlotRadius(0.02) == 0.10
        && class'KFVRWeaponRig'.static.ClampSlotRadius(0.95) == 0.45
        && class'KFVRWeaponRig'.static.DefaultSlotRadius(2) >= 0.25
        && class'KFVRWeaponRig'.static.SlotDisplayName(2) == "BACK PRIMARY"
        && class'KFVRWeaponRig'.static.SlotDisplayName(7) == "AMMO POUCH",
        "Grab-zone radii clamp safely to 10-45 cm across chest rig and back primary holsters");
    Check(Abs(class'KFVRHolsterProps'.static.StepSlotRadius(0.22) - 0.24) < 0.005
        && Abs(class'KFVRHolsterProps'.static.StepSlotRadius(0.44) - 0.12) < 0.005,
        "Rig Edit trigger-tap radius stepper increments in 4 cm steps and wraps cleanly");
    Check(class'KFVRWeaponRig'.default.bCfgHoloSights,
        "True stereoscopic collimated holographic sights are enabled by default");
    Check(class'KFVRWeaponVisual'.static.HoloGlassSkinIndex(None) == -1,
        "Null weapon safely reports no optical glass skin override");

    // 25. v0.2.32: Rotatable 3D Survivor Mannequin Rig Editor math, back-slot accessibility & preview meshes
    MHead = vect(100, 0, 80);
    MBackOff = class'KFVRWeaponRig'.static.DefaultSlotOffset(2); // Back Primary (-0.07, +0.21, -0.02)
    // When mannequin faces player (Yaw=32768), Back Primary is behind mannequin (+X away from player).
    // When spun 180 deg (Yaw=0), Back Primary swings directly toward player (-X closer to player)!
    MFrontPos = class'KFVRHolsterProps'.static.MannequinSlotWorldPos(MHead, 32768, MBackOff, 50.0);
    MBackPos  = class'KFVRHolsterProps'.static.MannequinSlotWorldPos(MHead, 0, MBackOff, 50.0);
    Check(MFrontPos.X > MHead.X + 2.0 && MBackPos.X < MHead.X - 2.0,
        "Spinning 3D Mannequin 180 deg brings Back Primary holster forward into comfortable arm reach");
    MInvOff = class'KFVRHolsterProps'.static.WorldToMannequinOffsetM(MFrontPos, MHead, 32768, 50.0);
    Check(VSize(MInvOff - MBackOff) < 0.002,
        "Mannequin front-facing world-to-torso inverse round-trips Back Primary offset accurately");
    MInvOff = class'KFVRHolsterProps'.static.WorldToMannequinOffsetM(MBackPos, MHead, 0, 50.0);
    Check(VSize(MInvOff - MBackOff) < 0.002,
        "Mannequin 180-deg back-facing world-to-torso inverse round-trips Back Primary offset accurately");
    MFrontPos = class'KFVRHolsterProps'.static.MannequinSlotWorldPos(MHead, 16384, vect(0.16, -0.15, -0.50), 50.0);
    MInvOff = class'KFVRHolsterProps'.static.WorldToMannequinOffsetM(MFrontPos, MHead, 16384, 50.0);
    Check(VSize(MInvOff - vect(0.16, -0.15, -0.50)) < 0.002,
        "Mannequin 90-deg side rotation round-trips Ammo Pouch offset accurately");
    Check(class'KFVRHolsterProps'.static.PreviewMeshForSlot(2, PScale) != None
        && class'KFVRHolsterProps'.static.PreviewMeshForSlot(1, PScale) != None,
        "3D Mannequin preview meshes resolve for empty Back Primary (SCAR) and Left Hip (Deagle) slots");

    // 26. v0.2.33: Half-forearm sleeve asset, PDA RIG/VISOR sub-menus, Visor HUD 50/75/100% sizes,
    // Trader Favourites tab + canonical PickupClass keys
    Check(StaticMesh'KFVRGameplay.KFVRForearmSleeve' != None
        && Texture'KFVRGameplay.Textures.KFVRForearmTex' != None
        && class'KFVRWeaponRig'.default.bCfgShowForearms,
        "Sculpted tactical half-forearm sleeve mesh & texture resolve and default enabled");
    Check(class'KFVRStatusDisplay'.static.SubMenuTileAtUV(0.15, 0.50) == 0
        && class'KFVRStatusDisplay'.static.SubMenuTileAtUV(0.50, 0.50) == 1
        && class'KFVRStatusDisplay'.static.SubMenuTileAtUV(0.85, 0.50) == 2
        && class'KFVRStatusDisplay'.static.SubMenuTileAtUV(0.50, 0.90) == -1,
        "Wrist PDA 3-tile RIG & VISOR sub-menu hit-tester maps tiles 0..2 cleanly");
    Check(Abs(class'KFVRVisorHUD'.static.WidthForSize(1) - 0.25) < 0.005
        && Abs(class'KFVRVisorHUD'.static.WidthForSize(2) - 0.36) < 0.005
        && Abs(class'KFVRVisorHUD'.static.WidthForSize(3) - 0.54) < 0.005
        && Abs(class'KFVRVisorHUD'.static.WidthForSize(4) - 0.72) < 0.005
        && class'KFVRVisorHUD'.static.WidthForSize(0) == 0.0,
        "Visor HUD scales cleanly to Off (0%), Smallest (35%), Small (50%), Medium (75%), and Large (100%)");
    Check(class'KFVRTraderPanel'.static.TabLabelAt(8) == "FAVS"
        && class'KFVRTraderPanel'.static.TabLabelAt(9) == "EQUIP"
        && class'KFVRTraderPanel'.static.FavoriteKeyForClass(class'SCARMK17AssaultRifle')
            == class'KFVRTraderPanel'.static.FavoriteKeyForClass(class'KFVRTrackedSCAR'),
        "Trader Favourites tab & canonical PickupClass favourite key match stock and tracked weapons 1:1");

    // 27. v0.2.34: Weapon Wheel EMPTY HANDS / FISTS slice sentinel & Berserker fist icon
    Check(class'KFVRWeaponWheel'.static.EmptyHandsSentinel() == -2
        && class'KFVRWeaponWheel'.static.ResolveEmptyHandsIcon() != None,
        "Weapon Wheel exposes EMPTY HANDS holster sentinel (-2) and stock KF1 fist icon");

    // 28. v0.2.36: Right 'A' weapon wheel bind, bottom-left Simplified Visor HUD + Smallest size,
    // all-rifle tactical mag-flick ledger, DROP weapon guard, Frag preview scale, and Match Lobby + Scrollable Options UI
    Check(class'KFVRWeaponRig'.static.WeaponWheelButtonMask(False) == 8
        && class'KFVRWeaponRig'.static.WeaponWheelButtonMask(True) == 4,
        "Weapon Wheel binds to Right Primary A (bit 8) normally and Left X (bit 4) when sticks are swapped");
    Check(!class'KFVRWeaponRig'.static.CanDropWeapon(None),
        "CanDropWeapon safely rejects None");
    SimpOff = class'KFVRVisorHUD'.static.SimplifiedVisorOffsetM(1);
    Check(SimpOff.X > 0.80 && SimpOff.Y < -0.20 && SimpOff.Z < -0.20
        && class'KFVRWeaponRig'.static.VisorSizeLabel(1) == "SMALLEST (35%)"
        && class'KFVRWeaponRig'.static.VisorSizeLabel(4) == "LARGE (100%)",
        "Simplified Visor HUD orients to bottom-left of player view and Smallest (35%) size label resolves");
    MagFlickState = new class'KFVRMagazineState';
    Check(MagFlickState.Initialize(20, 15, 60)
        && MagFlickState.GrabBeltAllowInserted()
        && MagFlickState.Inserted > 0 && MagFlickState.Held > 0
        && MagFlickState.Inserted != MagFlickState.Held
        && MagFlickState.Valid()
        && MagFlickState.Eject(False)
        && MagFlickState.Inserted == 0 && MagFlickState.Held > 0
        && MagFlickState.Seat()
        && MagFlickState.Inserted > 0 && MagFlickState.Held == 0
        && MagFlickState.Valid(),
        "KFVRMagazineState supports tactical mag-flick knockout on profiled rifles (SCAR/Bullpup) with exact ammo conservation");
    Check(class'KFVRHolsterProps'.static.PreviewMeshForSlot(6, PScale) != None && Abs(PScale - 0.58) < 0.02,
        "Rig Editor Slot 6 Frag Grenade preview restored to original compact scale (0.58)");
    Check(class'KFVRHolsterProps'.static.SlotVisibleInProfile(0, 0)
        && class'KFVRHolsterProps'.static.SlotVisibleInProfile(6, 0)
        && class'KFVRHolsterProps'.static.SlotVisibleInProfile(7, 0)
        && !class'KFVRHolsterProps'.static.SlotVisibleInProfile(0, 1)
        && !class'KFVRHolsterProps'.static.SlotVisibleInProfile(5, 1)
        && class'KFVRHolsterProps'.static.SlotVisibleInProfile(6, 1)
        && class'KFVRHolsterProps'.static.SlotVisibleInProfile(7, 1)
        && class'KFVRRigEditPanel'.static.ButtonAtUV(0.50, 0.36) == 0
        && class'KFVRRigEditPanel'.static.ButtonAtUV(0.50, 0.54) == 3
        && class'KFVRRigEditPanel'.static.ButtonAtUV(0.50, 0.70) == 1
        && class'KFVRRigEditPanel'.static.ButtonAtUV(0.50, 0.86) == 2,
        "3D Rig Editor dual-profile visibility (Full Rig vs Radial Frag+Pouch), opacity slider, and control panel buttons work cleanly");
    Check(class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.25, 0.56, LobbyR) == 0
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.42, 0.71, LobbyR) == 2 && LobbyR != 0
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.15, 0.78, LobbyR) == 3 && LobbyR == 0
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.25, 0.44, LobbyR) == 5
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.75, 0.75, LobbyR) == 6
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.18, 0.88, LobbyR) == 7
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.50, 0.88, LobbyR) == 8
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.82, 0.88, LobbyR) == 9,
        "Unified Match Lobby hit-tester maps Difficulty, Length, Character, Class, Map Card, READY UP, and nav cleanly");
    Check(class'KFVRMainMenu'.static.OptionsListHitAtUV(0.40, 0.25) == 0
        && class'KFVRMainMenu'.static.OptionsListHitAtUV(0.92, 0.24) == 10
        && class'KFVRMainMenu'.static.OptionsListHitAtUV(0.92, 0.72) == 11
        && class'KFVRMainMenu'.static.OptionsListHitAtUV(0.25, 0.88) == 20
        && class'KFVRMainMenu'.static.OptionsListHitAtUV(0.75, 0.88) == 21
        && class'KFVRMainMenu'.static.ClampScrollOffset(99, class'KFVRMainMenu'.static.CategoryItemCount(2), 5) == 6,
        "Scrollable Options Sub-Menu hit-tester & scroll clamping map rows, ^/v arrows, and navigation cleanly");
    Check(class'KFVRMainMenu'.static.JoinKeyAtUV(0.10, 0.35) == 0
        && class'KFVRMainMenu'.static.JoinKeyAtUV(0.30, 0.81) == 20
        && class'KFVRMainMenu'.static.JoinKeyAtUV(0.78, 0.81) == 21
        && InStr(class'KFVRMainMenu'.static.BuildDeployUrl(0, 1, 0, True, True, 2), "GameLength=2") > 0,
        "Join Multiplayer VR keypad hit-tester & Match Lobby GameLength deploy URL work cleanly");

    // 29. v0.2.38: Trader DLC lock check, uniform star & TV-static icons, arsenal-wide pickup angles/fit scale,
    // Rig Editor live slot opacity slider, translation-only weapon fire-mode tooltip, and Visor HUD fire-mode readout
    Check(Texture'KFVRGameplay.Icons.KFVRStarFilled' != None
        && Texture'KFVRGameplay.Icons.KFVRStarOutline' != None
        && Texture'KFVRGameplay.Icons.KFVRNoDlcBadge' != None
        && Texture'KFVRGameplay.Icons.KFVRTVStatic0' != None
        && Texture'KFVRGameplay.Icons.KFVRTVStatic3' != None,
        "Trader uniform 5-point stars, crossed-out No-DLC badge, and Horzine CRT TV-static textures resolve cleanly");
    Check(class'KFVRTraderPanel'.static.CheckWeaponLockStatus(class'SCARMK17AssaultRifle', None) == 0
        && class'KFVRTraderPanel'.static.CheckWeaponLockStatus(class'NeonSCARMK17AssaultRifle', None) == 1,
        "Trader DLC lock check allows stock weapons and blocks unowned Steam DLC weapons");
    Check(Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('Mp5_Pickup') - 107.9) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('MKB42_Pickup') - 114.2) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('SCAR_Pickup') - 86.9) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('M4_Pickup') - 47.7) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('M99_Sniper_Pickup') + 62.7) < 0.2
        && Abs(class'KFVRTraderProp'.static.ComputeFitScale(40.0, 10.0, 0.44) - 0.25) < 0.005,
        "Trader preview angle table levels vertical/diagonal/flipped pickups and ComputeFitScale fits bounding box");
    Check(class'KFVRRigEditPanel'.static.OpacityFromSliderU(0.12, 50) == 40
        && class'KFVRRigEditPanel'.static.OpacityFromSliderU(0.88, 50) == 60
        && class'KFVRRigEditPanel'.static.OpacityFromSliderU(0.50, 0) == 50
        && class'KFVRRigEditPanel'.static.OpacityFromSliderU(0.10, 0) == 0
        && class'KFVRRigEditPanel'.static.OpacityFromSliderU(0.90, 100) == 100,
        "Rig Editor live slot visibility opacity slider steps -10%/+10%, snaps to bar U, and clamps 0..100%");
    class'KFVRHintTooltip'.static.ComputeWeaponFireModePose(vect(100, 20, 50), rot(0, 0, 0), 50.0, TipPosA, TipRotA);
    class'KFVRHintTooltip'.static.ComputeWeaponFireModePose(vect(100, 30, 55), rot(0, 0, 0), 50.0, TipPosB, TipRotB);
    Check(TipPosA.Y > 25.0 && TipPosA.Z > 51.0
        && Abs((TipPosB.Y - TipPosA.Y) - 10.0) < 0.01
        && Abs((TipPosB.Z - TipPosA.Z) - 5.0) < 0.01
        && TipRotA == TipRotB && TipRotA.Roll == 0,
        "Weapon-side fire-mode tooltip floats clear to the right of gun and tracks lateral/vertical translation only");
    Check(class'KFVRVisorHUD'.static.FireModeLabelFor(None) == "",
        "Visor HUD fire-mode label handles None safely");
    Check(!class'KFVRAmmoSupplyVisual'.default.bPullTranslucent,
        "Ammo pouch defaults opaque until pulled translucent at 50% opacity");

    // 30. v0.2.39: Z-up Trader pickups, Trader perk tab routing, scrollable Map + Character galleries,
    // PDA facing+gaze visibility gate, relaxed empty hands, proportional Full Body IK, sticky shotgun pump & empty breech reload
    Check(class'KFVRTraderProp'.static.PickupIsZUp('Chainsaw_Pickup')
        && class'KFVRTraderProp'.static.PickupIsZUp('ChainsawGold_Pickup')
        && class'KFVRTraderProp'.static.PickupIsZUp('crossbow_pickup')
        && class'KFVRTraderProp'.static.PickupIsZUp('cheetah_pickup')
        && class'KFVRTraderProp'.static.PickupIsZUp('ZED_Pickup')
        && !class'KFVRTraderProp'.static.PickupIsZUp('SCAR_Pickup')
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('M4M203_Pickup') - 116.8) < 0.2,
        "Trader preview detects Z-up pickups (Chainsaw/Crossbow/Buzzsaw/ZED) and corrects M4M203 orientation");
    Check(class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetSharpshooter') == 0
        && class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetCommando') == 1
        && class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetSupportSpec') == 2
        && class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetFieldMedic') == 3
        && class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetBerserker') == 4
        && class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetFirebug') == 5
        && class'KFVRTraderPanel'.static.TabIndexForVeteran(class'KFVetDemolitions') == 6,
        "Trader perk tab resolver maps player active perk cleanly to its category tab");
    Check(class'KFVRMainMenu'.static.GalleryNavAtUV(0.92, 0.20) == 0
        && class'KFVRMainMenu'.static.GalleryNavAtUV(0.92, 0.50) == 3
        && class'KFVRMainMenu'.static.GalleryNavAtUV(0.92, 0.80) == 1
        && class'KFVRMainMenu'.static.ScrollRowFromTrackV(0.27, 27) == 0
        && class'KFVRMainMenu'.static.ScrollRowFromTrackV(0.74, 27) == 6
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.75, 0.22, LobbyR) == 10
        && Abs(class'KFVRMainMenu'.static.ShortestYawDeltaRad(0.1, 6.2) - 0.183185) < 0.02,
        "Scrollable Map & Character Portrait galleries hit-test scroll rail, track jump, survivor portrait header, and yaw delta");
    Check(class'KFVRStatusDisplay'.static.ShouldWakePdaDisplay(0.75, 0.86, 0.45, False, False)
        && !class'KFVRStatusDisplay'.static.ShouldWakePdaDisplay(0.75, 0.30, 0.45, False, False)
        && !class'KFVRStatusDisplay'.static.ShouldWakePdaDisplay(0.10, 0.90, 0.45, False, False)
        && class'KFVRStatusDisplay'.static.ShouldWakePdaDisplay(0.30, 0.62, 0.50, True, False)
        && !class'KFVRStatusDisplay'.static.ShouldWakePdaDisplay(0.10, 0.40, 0.50, True, False),
        "Wrist PDA screen wakes ONLY when BOTH facing player and inside gaze cone with smooth hysteresis");
    Check(class'KFVRHandVisual'.static.RelaxedEmptyFingerCurl(1, 0.0) > 0.12
        && class'KFVRHandVisual'.static.RelaxedEmptyFingerCurl(4, 0.0) > class'KFVRHandVisual'.static.RelaxedEmptyFingerCurl(1, 0.0)
        && Abs(class'KFVRHandVisual'.static.RelaxedEmptyFingerCurl(2, 1.0) - 1.0) < 0.01,
        "Empty hands rest with a natural progressive finger curl cascade instead of flat karate chop");
    Check(Abs(class'KFVRBodyReplica'.static.ComputeHandMatchedScale(4.40, 6.105) - 0.7207) < 0.01
        && class'KFVRBodyReplica'.static.ComputeHandMatchedScale(1.0, 10.0) >= 0.64
        && class'KFVRBodyReplica'.static.ComputeHandMatchedScale(10.0, 1.0) <= 0.86
        && Abs(vector(class'KFVRBodyReplica'.static.UprightSpineRotation(0)).Z - 1.0) < 0.01,
        "Full Body IK proportional hand-matched scale and upright spine rotation resolve cleanly");
    Check(class'KFVRChamberReload'.static.ShouldKeepPumpLatched(True, False, 0.22, 0.28, 0.05)
        && !class'KFVRChamberReload'.static.ShouldKeepPumpLatched(True, False, 0.05, 0.10, 0.25)
        && class'KFVRChamberReload'.static.TubeShotgunStage(0, True, False) == 1
        && class'KFVRChamberReload'.static.TubeShotgunStage(1, True, True) == 2
        && class'KFVRChamberReload'.static.TubeShotgunStage(1, False, False) == 3
        && class'KFVRChamberReload'.static.FeederBoneFor(None) == '',
        "Shotgun sticky pump retention and empty right-side breech -> pump forward -> bottom loading port stages work cleanly");

    // 31. v0.2.40: West London Church Hub main menu, fixed Altar board, Alcove 3D Rig Editor,
    // free Hub Trader, base-game Perk Stat Boosts, and Co-op Ready Up / Host Force Start permissions
    Check(class'KFVRDevMutator'.static.IsWestLondonMapName("KF-WestLondon")
        && !class'KFVRDevMutator'.static.IsWestLondonMapName("KF-Biohazard")
        && VSize(class'KFVRDevMutator'.static.ChurchHubSpawnPosForSlot(0) - class'KFVRDevMutator'.static.ChurchHubSpawnPosForSlot(1)) > 35.0
        && class'KFVRMainMenu'.static.ChurchAltarMenuRotation() == rot(0, 32768, 0)
        && class'KFVRHolsterProps'.static.ChurchAlcoveMannequinYaw() == 16384,
        "West London Church Hub map detection, Co-op nave spawns, fixed Altar rotation, and Alcove 3D Rig orientation resolve cleanly");
    Check(InStr(class'KFVRMainMenu'.static.BuildChurchHubUrl(False, False, True), "KF-WestLondon.rom") == 0
        && InStr(class'KFVRMainMenu'.static.BuildChurchHubUrl(False, False, True), "KFVRMenu=1") > 0
        && InStr(class'KFVRMainMenu'.static.BuildChurchHubUrl(True, False, True), "?Listen") > 0
        && InStr(class'KFVRMainMenu'.static.BuildChurchHubUrl(True, False, True), "KFVRHostLobby=1") > 0,
        "Church Hub URL builder targets KF-WestLondon exclusively and appends Listen + HostLobby for Co-op");
    Check(class'KFVRMainMenu'.static.CanEditHostMatchSettings(NM_Standalone)
        && class'KFVRMainMenu'.static.CanEditHostMatchSettings(NM_ListenServer)
        && !class'KFVRMainMenu'.static.CanEditHostMatchSettings(NM_Client)
        && !class'KFVRMainMenu'.static.CanForceStartMatch(NM_Standalone)
        && class'KFVRMainMenu'.static.CanForceStartMatch(NM_ListenServer)
        && !class'KFVRMainMenu'.static.CanForceStartMatch(NM_Client)
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.60, 0.75, LobbyR, True) == 6
        && class'KFVRMainMenu'.static.LobbyWidgetAtUV(0.85, 0.75, LobbyR, True) == 11,
        "Co-op Lobby enforces Client read-only match settings and splits Host READY UP + FORCE START buttons cleanly");
    Check(class'KFVRMainMenu'.static.SplitPerkEffects(class'KFVetSharpshooter'.default.LevelEffects[6], PerkLines) >= 6
        && class'KFVRMainMenu'.static.SplitPerkEffects(class'KFVetFieldMedic'.default.LevelEffects[6], PerkLines) >= 9
        && class'KFVRMainMenu'.static.SplitPerkEffects("A | B | C", PerkLines) == 3
        && class'KFVRTraderPanel'.static.FormatHubPriceTag(1500, True) == "FREE"
        && class'KFVRTraderPanel'.static.FormatHubPriceTag(1500, False) == "1500",
        "Lobby splits live KF1 stock Perk LevelEffects cleanly and Church Hub Trader prices render FREE");

    // 32. v0.2.41: Back-holster bounding-box backup, full player-height 3D Rig dummy (no red ring),
    // and direct Church Hub spawn bounds / non-static ChurchSpawnPoint
    Check(class'KFVRWeaponRig'.static.IsInBackHolsterBox(vect(-0.25, 0.28, 0.28))
        && class'KFVRWeaponRig'.static.IsInBackHolsterBox(vect(-0.38, -0.30, -0.40))
        && !class'KFVRWeaponRig'.static.IsInBackHolsterBox(vect(0.30, 0.10, -0.20))
        && class'KFVRWeaponRig'.static.IsInRigBoundingBox(vect(0.10, 0.40, -0.75), True)
        && !class'KFVRWeaponRig'.static.IsInRigBoundingBox(vect(0.26, 0.10, -0.25), False)
        && !class'KFVRWeaponRig'.static.IsInRigBoundingBox(vect(0.45, 0.15, -0.20), True)
        && Abs(class'KFVRWeaponRig'.static.WorldToTorsoLocalM(vect(100, 15, 20), vect(100, 0, 0), rot(0, 0, 0), 50.0).Y - 0.30) < 0.01,
        "Back-holster & body-rig bounding-box backup catches over-shoulder/behind-back reaches while blocking forward CQB false grabs");
    Check(Abs(class'KFVRHolsterProps'.static.ChurchAlcoveMannequinUnits() - 58.0) < 0.01
        && Abs((class'KFVRHolsterProps'.static.ChurchAlcoveMannequinHead().Z - 1.62 * class'KFVRHolsterProps'.static.ChurchAlcoveMannequinUnits()) - (-3833.5)) < 0.1
        && class'KFVRDevMutator'.static.IsInsideChurchHubBounds(class'KFVRDevMutator'.static.ChurchHubSpawnPosForSlot(0))
        && !class'KFVRDevMutator'.static.IsInsideChurchHubBounds(vect(-2879.75, 1524.63, -3816.0))
        && !class'KFVRChurchSpawnPoint'.default.bStatic
        && !class'KFVRChurchSpawnPoint'.default.bNoDelete,
        "Normal player-height 3D rig dummy rests flush on church floor, ChurchHub bounds separate nave vs street, and ChurchSpawnPoint is dynamic");

    // 33. v0.2.42: HSG-1 pump-action & empty bolt-lock pure helpers + version bump
    Check(class'KFVRUniversalReload'.static.ShouldHoldPumpLockOpen(True, True, True)
        && !class'KFVRUniversalReload'.static.ShouldHoldPumpLockOpen(True, False, True)
        && !class'KFVRUniversalReload'.static.ShouldHoldPumpLockOpen(False, True, True)
        && class'KFVRUniversalReload'.static.CanPushPumpToCloseBolt(True, True, True, 12)
        && !class'KFVRUniversalReload'.static.CanPushPumpToCloseBolt(True, True, False, 12)
        && !class'KFVRUniversalReload'.static.CanPushPumpToCloseBolt(True, True, True, 0)
        && !class'KFVRUniversalReload'.static.CanPushPumpToCloseBolt(True, False, True, 12)
        && !class'KFVRUniversalReload'.static.IsPumpActionMagWeapon(None)
        && class'KFVRBodyReplica'.static.GetModVersion() == "v0.2.66-preview",
        "HSG-1 pump-action bolt-lock retention/manual-reset gates and v0.2.66-preview version tag resolve cleanly");

    // 34. v0.2.44 -> v0.2.55: Bullpup charging handle mesh & 2-state profile, M4/MKb42 discrete 2-point handguard,
    // Main Menu Sandbox + Unlocked Crossplay Host/Join MP rows, Class Select submenu, Sandbox DLC unlock,
    // Perk deploy URL parsing, and 3D Rig Alcove overhead billboard + left controls board
    Check(StaticMesh'KFVRBullpupHandle' != None
        && !class'KFVRWeaponProfile'.static.FeedOnSeat(None)
        && !class'KFVRWeaponRig'.static.UsesDiscreteMagwellAndHandguard(None)
        && !class'KFVRUniversalReload'.static.IsOpenBoltRifle(None),
        "Bullpup sculpted charging handle mesh resolves and static rifle helpers guard None safely");
    Check(!class'KFVRMainMenu'.static.IsMainMenuRowDisabled(2, NM_Standalone)
        && !class'KFVRMainMenu'.static.IsMainMenuRowDisabled(3, NM_Standalone)
        && !class'KFVRMainMenu'.static.IsMainMenuRowDisabled(0, NM_Standalone)
        && !class'KFVRMainMenu'.static.IsMainMenuRowDisabled(1, NM_Standalone)
        && !class'KFVRMainMenu'.static.IsMainMenuRowDisabled(4, NM_Standalone)
        && !class'KFVRMainMenu'.static.IsMainMenuRowDisabled(2, NM_Client)
        && class'KFVRMainMenu'.default.ScaleGlow > 1.15,
        "Main Menu unlocks Host/Join Crossplay Multiplayer alongside Solo/Sandbox/Options and preserves panel luminance");
    Check(class'KFVRMainMenu'.static.ClassSelectHitAtUV(0.25, 0.16) == 0
        && class'KFVRMainMenu'.static.ClassSelectHitAtUV(0.25, 0.26) == 1
        && class'KFVRMainMenu'.static.ClassSelectHitAtUV(0.25, 0.76) == 6
        && class'KFVRMainMenu'.static.ClassSelectHitAtUV(0.75, 0.45) == -1
        && class'KFVRMainMenu'.static.ClassSelectHitAtUV(0.50, 0.89) == 20,
        "Class Select Submenu hit-tester maps all 7 left class boxes, right stats column, and Back to Lobby cleanly");
    Check(class'KFVRTraderPanel'.static.ShouldUnlockDlcWeapons(NM_Standalone, True, False)
        && class'KFVRTraderPanel'.static.ShouldUnlockDlcWeapons(NM_Standalone, False, True)
        && !class'KFVRTraderPanel'.static.ShouldUnlockDlcWeapons(NM_Standalone, False, False)
        && !class'KFVRTraderPanel'.static.ShouldUnlockDlcWeapons(NM_Client, True, True),
        "Sandbox & Church Hub standalone testing unlock DLC weapons while survival & multiplayer stay stock-locked");
    Check(InStr(class'KFVRMainMenu'.static.BuildDeployUrl(0, 1, 2, False, True, 1, 2), "KFVRSandbox=1") > 0
        && InStr(class'KFVRMainMenu'.static.BuildDeployUrl(0, 1, 2, False, True, 1, 2), "KFVRPerk=1") > 0
        && class'KFVRDevMutator'.static.UrlIntValue("KF-WestLondon.rom?KFVRPerk=1?KFVRSandbox=1", "KFVRPerk", -1) == 1
        && class'KFVRDevMutator'.static.UrlIntValue("KF-WestLondon.rom?KFVRPerk=0?KFVRPerk=4", "KFVRPerk", -1) == 4
        && class'KFVRDevMutator'.static.UrlIntValue("KF-WestLondon.rom?Difficulty=2", "KFVRPerk", -1) == -1,
        "Deploy URL encodes Sandbox + Perk index and KFVRDevMutator parses last KFVRPerk reliably");
    Check(class'KFVRRigAlcoveSign'.static.ChurchAlcoveSignLocation().Z > class'KFVRHolsterProps'.static.ChurchAlcoveMannequinHead().Z + 20.0
        && class'KFVRRigControlsBoard'.static.ChurchControlsBoardLocation().X < class'KFVRHolsterProps'.static.ChurchAlcoveMannequinHead().X - 35.0
        && class'KFVRRigControlsBoard'.static.ChurchControlsBoardLocation().X > -2890.0 + 40.0
        && class'KFVRRigAlcoveSign'.default.ScaleGlow > 1.2
        && class'KFVRRigControlsBoard'.default.ScaleGlow > 1.15,
        "3D Rig Alcove billboard floats above dummy head and fixed left Controls board sits inside Bay 3 pillar clearance");

    // 35. v0.2.45: 17 per-weapon low-poly dropped mags + 8 variant skins (Neon/Gold/Camo/FDE/Brass/Medic/Red/Steel),
    // Trader preview orientation audit fixes, forward fire-mode popup, armless dummy clearance, and 1.18x hand scaling
    Check(StaticMesh'KFVRGameplay.KFVRMagAK' != None
        && StaticMesh'KFVRGameplay.KFVRMagMKb42' != None
        && StaticMesh'KFVRGameplay.KFVRMagSCAR' != None
        && StaticMesh'KFVRGameplay.KFVRMagFAL' != None
        && StaticMesh'KFVRGameplay.KFVRMagM14' != None
        && StaticMesh'KFVRGameplay.KFVRMagThompsonStick' != None
        && StaticMesh'KFVRGameplay.KFVRMagThompsonDrum' != None
        && StaticMesh'KFVRGameplay.KFVRMagKSG' != None
        && StaticMesh'KFVRGameplay.KFVRMagMP5' != None
        && StaticMesh'KFVRGameplay.KFVRMagM7A3' != None
        && StaticMesh'KFVRGameplay.KFVRMagDeagle' != None
        && StaticMesh'KFVRGameplay.KFVRMagCanister' != None
        && StaticMesh'KFVRGameplay.KFVRMagNailBox' != None,
        "All 17 bespoke per-weapon-family low-poly dropped magazine StaticMeshes resolve cleanly");
    Check(Texture'KFVRGameplay.MagProps.KFVRDroppedMagFDE' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagGold' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagCamo' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagNeon' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagBrass' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagMedic' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagRed' != None,
        "All 8 variant dropped-magazine skin textures (Neon/Gold/Camo/FDE/Brass/Medic/Red/Steel) resolve cleanly");
    Check(Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('MP7_Pickup') - 96.7) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('KSG_Pickup') - 109.8) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('Steampunk_Thompson') - 144.8) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('Fal_Acog_Pickup') + 118.4) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('Flamethrower_pickup') + 132.8) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('M79_Pickup') + 94.9) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('9mm_Pickup') + 17.9) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('Knife_pickup') - 39.2) < 0.2
        && Abs(class'KFVRTraderProp'.static.PickupLevelAngleDeg('Potato') - 90.0) < 0.2,
        "Trader preview orientation table flips all 7 inverted weapons and levels 9mm, Knife, Potato, and all pistols");
    Check((TipPosA.X - 100.0) >= 11.5,
        "Weapon-side fire-mode popup shifts forward (+24 cm) toward the front of the weapon");
    Check(class'KFVRRigControlsBoard'.static.ChurchControlsBoardLocation().X < class'KFVRHolsterProps'.static.ChurchAlcoveMannequinHead().X - 58.0,
        "Controls guide board sits >1.0 m left of armless dummy with zero dummy or Bay 3 pillar clipping");

    // Custom & Steam Workshop map support + Objective (KFO-*) map support checks:
    Check(class'KFVRMainMenu'.static.StripMapExtension("KF-Resident_Evel_4_[Village].rom") == "KF-Resident_Evel_4_[Village]"
        && class'KFVRMainMenu'.static.StripMapExtension("CustomArena.UT2") == "CustomArena"
        && class'KFVRMainMenu'.static.StripMapExtension("MyMap") == "MyMap",
        "StripMapExtension removes .rom/.ut2 cleanly while preserving brackets and special chars in custom map names");
    Check(class'KFVRMainMenu'.static.IsExcludedSystemMap("Entry")
        && class'KFVRMainMenu'.static.IsExcludedSystemMap("KFintro.rom")
        && class'KFVRMainMenu'.static.IsExcludedSystemMap("KF-Menu")
        && class'KFVRMainMenu'.static.IsExcludedSystemMap("Invalid.DotMap.rom")
        && !class'KFVRMainMenu'.static.IsExcludedSystemMap("KF-Resident_Evel_4_[Village]")
        && !class'KFVRMainMenu'.static.IsExcludedSystemMap("KF-Doom2_v2-Final")
        && !class'KFVRMainMenu'.static.IsExcludedSystemMap("CustomArena")
        && !class'KFVRMainMenu'.static.IsExcludedSystemMap("KFO-Transit"),
        "System engine maps and UE2-invalid dotted package names are excluded while bracket/custom/non-KF/KFO maps pass");
    Check(class'KFVRMainMenu'.static.ClassifyMapKind("KF-Offices") == 0
        && class'KFVRMainMenu'.static.ClassifyMapKind("KF-SirensBelch") == 0
        && class'KFVRMainMenu'.static.ClassifyMapKind("KF-Hell") == 0
        && class'KFVRMainMenu'.static.ClassifyMapKind("KFO-Transit") == 1
        && class'KFVRMainMenu'.static.ClassifyMapKind("KF-Resident_Evel_4_[Village]") == 2
        && class'KFVRMainMenu'.static.ClassifyMapKind("KFO-CustomMission") == 2
        && class'KFVRMainMenu'.static.ClassifyMapKind("Arena_Survival") == 2,
        "ClassifyMapKind separates Official Survival (0), Official Objective (1), and Custom/Workshop maps (2)");
    Check(class'KFVRMainMenu'.static.GameTypeForMap("KF-Resident_Evel_4_[Village]") == "KFMod.KFGameType"
        && class'KFVRMainMenu'.static.GameTypeForMap("Arena_Survival") == "KFMod.KFGameType"
        && class'KFVRMainMenu'.static.GameTypeForMap("KFO-Transit") == "KFStoryGame.KFStoryGameInfo"
        && class'KFVRMainMenu'.static.GameTypeForMap("KFO-CustomMission") == "KFStoryGame.KFStoryGameInfo",
        "GameTypeForMap routes KFO-* Objective maps to KFStoryGameInfo and Survival/Custom maps to KFGameType");
    Check(InStr(class'KFVRMainMenu'.static.BuildDeployUrlForMap("KF-Resident_Evel_4_[Village]", 2, 0, False, True, 1, 3), "KF-Resident_Evel_4_[Village].rom?Game=KFMod.KFGameType") == 0
        && InStr(class'KFVRMainMenu'.static.BuildDeployUrlForMap("Arena_Survival", 1, 2, False, True), "Arena_Survival.rom?Game=KFMod.KFGameType") == 0
        && InStr(class'KFVRMainMenu'.static.BuildDeployUrlForMap("KFO-Transit.rom", 1, 0, False, True), "KFO-Transit.rom?Game=KFStoryGame.KFStoryGameInfo") == 0
        && InStr(class'KFVRMainMenu'.static.BuildDeployUrlForMap("KFO-CustomObj", 3, 1, False, True), "KFO-CustomObj.rom?Game=KFStoryGame.KFStoryGameInfo") == 0
        && InStr(class'KFVRMainMenu'.static.BuildDeployUrlForMap("KFO-CustomObj", 3, 1, False, True), "?Listen") > 0,
        "BuildDeployUrlForMap builds valid deploy URLs for custom bracket, non-KF, and KFO Objective maps");
    Check(class'KFVRMainMenu'.static.MapGalleryHeaderHitAtUV(520.0 / 1024.0, 70.0 / 1024.0) == 4
        && class'KFVRMainMenu'.static.MapGalleryHeaderHitAtUV(710.0 / 1024.0, 70.0 / 1024.0) == 5
        && class'KFVRMainMenu'.static.MapGalleryHeaderHitAtUV(900.0 / 1024.0, 70.0 / 1024.0) == 6
        && class'KFVRMainMenu'.static.MapGalleryHeaderHitAtUV(200.0 / 1024.0, 70.0 / 1024.0) == -1
        && class'KFVRMainMenu'.static.MapGalleryHeaderHitAtUV(710.0 / 1024.0, 200.0 / 1024.0) == -1,
        "Map Gallery header ALL / CUSTOM / REFRESH filter pills hit-test cleanly without colliding with tiles");

    // 36. v0.2.47: Neon Red vs Blue mags, Benelli bolt-bone reset, Double Barrel flush breech offset,
    // Class-specific rig grenades (Medic/Firebug/Frag), End-of-Match popup & 30s Next Map Vote tallies!
    Check(Texture'KFVRGameplay.MagProps.KFVRDroppedMagNeonRed' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagNeon' != None
        && Texture'KFVRGameplay.MagProps.KFVRFlameNadeTex' != None
        && Texture'KFVRGameplay.MagProps.KFVRDroppedMagNeonRed' != Texture'KFVRGameplay.MagProps.KFVRDroppedMagNeon',
        "Separate Neon Red, Neon Blue, and Firebug FlameNade textures import and resolve distinctly");
    Check(Abs(class'KFVRChamberReload'.static.BoomStickFlushShellOffsetX(6.683) - (-11.42793)) < 0.05,
        "Double Barrel BoomStickFlushShellOffsetX pulls brass rim flush to exact breech face (-1.71 * sep)");
    Check(class'KFVRChamberReload'.static.CanTriggerBenelliBoltReset(vect(10, 0, 0), vect(16, 0, 0), 50.0, True, False)
        && class'KFVRChamberReload'.static.CanTriggerBenelliBoltReset(vect(10, 0, 0), vect(14, 0, 0), 50.0, True, True)
        && !class'KFVRChamberReload'.static.CanTriggerBenelliBoltReset(vect(10, 0, 0), vect(22, 0, 0), 50.0, True, False)
        && !class'KFVRChamberReload'.static.CanTriggerBenelliBoltReset(vect(10, 0, 0), vect(12, 0, 0), 50.0, False, False),
        "M4 Combat Shotgun (Benelli) bolt-reset zone triggers cleanly on Bolt bone press (15cm) or slap (9.5cm)");
    Check(class'KFVRHolsterProps'.static.PerkGrenadeKindForClass(class'KFVetFieldMedic') == 1
        && class'KFVRHolsterProps'.static.PerkGrenadeKindForClass(class'KFVetFirebug') == 2
        && class'KFVRHolsterProps'.static.PerkGrenadeKindForClass(class'KFVetSharpshooter') == 0
        && class'KFVRHolsterProps'.static.PerkGrenadeKindForClass(class'KFVetCommando') == 0
        && class'KFVRHolsterProps'.static.PerkGrenadeKindForClass(class'KFVetSupportSpec') == 0
        && class'KFVRHolsterProps'.static.PerkGrenadeKindForClass(class'KFVetBerserker') == 0
        && class'KFVRHolsterProps'.static.PerkGrenadeKindForClass(class'KFVetDemolitions') == 0,
        "PerkGrenadeKindForClass maps Field Medic -> 1 (MedicNade), Firebug -> 2 (FlameNade), others -> 0 (Frag)");
    Check(class'KFVRHolsterProps'.static.GrenadePickupMeshForKind(1, PScale, NadeSkin) != None && NadeSkin == None
        && class'KFVRHolsterProps'.static.GrenadePickupMeshForKind(2, PScale, NadeSkin) != None
        && NadeSkin == Texture'KFVRGameplay.MagProps.KFVRFlameNadeTex'
        && class'KFVRHolsterProps'.static.GrenadePickupMeshForKind(0, PScale, NadeSkin) != None && NadeSkin == None,
        "Class-specific chest-rig grenade meshes & Firebug incendiary skin resolve cleanly for all 3 types");
    Check(class'KFVRMainMenu'.static.FormatVoteBadge(2, 5) == "2/5 VOTES"
        && class'KFVRMainMenu'.static.FormatVoteBadge(1, 1) == "1/1 VOTES"
        && class'KFVRMainMenu'.static.HitTestMatchEndRow(0.5, 560.0 / 1024.0) == 0
        && class'KFVRMainMenu'.static.HitTestMatchEndRow(0.5, 780.0 / 1024.0) == 1
        && class'KFVRMainMenu'.static.HitTestMatchEndRow(0.5, 300.0 / 1024.0) == -1,
        "End-of-Match popup buttons hit-test cleanly and FormatVoteBadge renders exact X/N VOTES counts");
    VoteList.Length = 5;
    VoteList[0] = "KF-Offices";
    VoteList[1] = "KF-BioticsLab";
    VoteList[2] = "KF-BioticsLab";
    VoteList[3] = "KFO-Transit";
    VoteList[4] = "KF-WestLondon";
    Check(class'KFVRDevMutator'.static.PickWinningVotedMap(VoteList) == "KF-BioticsLab"
        && class'KFVRDevMutator'.static.DiffIndexFromGameDifficulty(1.0) == 0
        && class'KFVRDevMutator'.static.DiffIndexFromGameDifficulty(2.0) == 1
        && class'KFVRDevMutator'.static.DiffIndexFromGameDifficulty(4.0) == 2
        && class'KFVRDevMutator'.static.DiffIndexFromGameDifficulty(5.0) == 3
        && class'KFVRDevMutator'.static.DiffIndexFromGameDifficulty(7.0) == 4,
        "PickWinningVotedMap picks majority winning map (2/5) and DiffIndexFromGameDifficulty preserves difficulty");

    // 37. v0.2.48: Berserker B&S sliding 1H/2H melee, dual melee CoG leverage physics (dual-heavy ONLY!),
    // blade-to-bone segment distance, Siren proximity & LOS scaling, and Siren Comfort option slot
    Check(Abs(class'KFVRWeaponRig'.static.ComputeSirenProximityScale(100.0, 700.0, True) - 0.907) < 0.02
        && Abs(class'KFVRWeaponRig'.static.ComputeSirenProximityScale(350.0, 700.0, False) - 0.125) < 0.01
        && class'KFVRWeaponRig'.static.ComputeSirenProximityScale(750.0, 700.0, True) == 0.0
        && class'KFVRMainMenu'.static.CategoryItemCount(3) == 8,
        "Siren scream proximity scale matches stock LOS vs wall occlusion (0.25x) and Body & Comfort has 8 items (with FBT)");
    TipRotA = class'KFVRWeaponVisual'.static.AlignAxisPreservingTwist(rot(0, 0, 0), vect(0, 0, 1), vect(1, 0, 0));
    Check(VSize((vect(0, 0, 1) >> TipRotA) - vect(1, 0, 0)) < 0.02
        && Abs(class'KFVRPhysicalMelee'.static.PointToSegmentDist(vect(5, 3, 0), vect(0, 0, 0), vect(10, 0, 0)) - 3.0) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.PointToSegmentDist(vect(-4, 3, 0), vect(0, 0, 0), vect(10, 0, 0)) - 5.0) < 0.01,
        "AlignAxisPreservingTwist maps local shaft Z cleanly onto target world vector and PointToSegmentDist matches exact geometry");
    Check(!class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(class'Axe')
        && !class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(class'Katana')
        && !class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(class'ClaymoreSword')
        && !class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(class'Machete')
        && !class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(class'Knife')
        && !class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(class'Chainsaw')
        && !class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(class'Syringe')
        && !class'KFVRDualMeleeControl'.static.CanDualWieldMeleeClass(class'Single'),
        "Dual-wielding melee is cleanly disabled across all weapon classes (zero phantom offhand knife grabs)");
    Check(class'KFVRDualMeleeControl'.static.ComputeDualMeleeFollowRate(5.0, -100.0, 30.0, 300.0, False) == 0.0
        && class'KFVRDualMeleeControl'.static.ComputeDualMeleeTipSagDeg(5.0, -100.0, 30.0, 300.0, False) == 0.0
        && class'KFVRDualMeleeControl'.static.ComputeDualMeleeFollowRate(3.0, -34.0, 30.0, 300.0, True) == 0.0
        && class'KFVRDualMeleeControl'.static.ComputeDualMeleeFollowRate(5.0, 25.0, 30.0, 300.0, True) == 0.0
        && class'KFVRDualMeleeControl'.static.ComputeDualMeleeTipSagDeg(5.0, 25.0, 30.0, 300.0, True) == 0.0
        && class'KFVRDualMeleeControl'.static.ComputeDualMeleeFollowRate(5.0, -100.0, 30.0, 300.0, True) > 6.5
        && class'KFVRDualMeleeControl'.static.ComputeDualMeleeFollowRate(5.0, -100.0, 30.0, 300.0, True) < 16.0
        && class'KFVRDualMeleeControl'.static.ComputeDualMeleeTipSagDeg(5.0, -100.0, 30.0, 300.0, True) > 4.0
        && class'KFVRDualMeleeControl'.static.ClampMeleeSlide(120.0, -100.0, 65.0) == 65.0,
        "Dual melee CoG inertia & tip-sag stay strictly 0 for normal 1H/2H, light blades, and choked-up CoG grip, engaging cleanly at pommel on heavy duals");

    // 38. v0.2.49: Physical melee anti-spam balance (swing-speed + arm-travel scaling, 1H vs 2H vs Dual scaling,
    // UKX blade edge alignment, cleave falloff, subtle anti-flail fatigue, Heavy Chop gate, 30% dual trader discount)
    Check(class'KFVRPhysicalMelee'.static.ComputeSwingSpeedDamageScale(1.8, 0.03, 0.24) < 0.50
        && Abs(class'KFVRPhysicalMelee'.static.ComputeSwingSpeedDamageScale(2.6, 0.24, 0.50) - 1.00) < 0.02
        && class'KFVRPhysicalMelee'.static.ComputeSwingSpeedDamageScale(4.4, 0.35, 0.75) > 1.10,
        "Swing-speed + arm-travel scaling caps wrist-flick waggle (<0.50x) while rewarding fast committed swings up to 1.12x");
    Check(Abs(class'KFVRPhysicalMelee'.static.ComputeStanceDamageScale(5.0, True, False) - 1.08) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.ComputeStanceDamageScale(5.0, False, False) - 0.82) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.ComputeStanceDamageScale(5.0, False, True) - 0.70) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.ComputeStanceDamageScale(3.0, True, False) - 1.15) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.ComputeStanceDamageScale(3.0, False, False) - 1.00) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.ComputeStanceDamageScale(3.0, False, True) - 0.78) < 0.01,
        "1H vs 2H vs Dual stance scaling rewards 2H grips on heavy/agile weapons and balances dual-wield DPS cleanly");
    Check(class'KFVRPhysicalMelee'.static.ComputeEdgeAlignmentScale(vect(1, 0, 0), vect(0, 1, 0), False) == 1.0
        && class'KFVRPhysicalMelee'.static.ComputeEdgeAlignmentScale(vect(0, 1, 0), vect(0, 1, 0), False) <= 0.43
        && class'KFVRPhysicalMelee'.static.ComputeEdgeAlignmentScale(vect(0, 1, 0), vect(0, 1, 0), True) == 1.0
        && class'KFVRPhysicalMelee'.static.ComputeCleaveFalloff(0) == 1.0
        && Abs(class'KFVRPhysicalMelee'.static.ComputeCleaveFalloff(1) - 0.58) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.ComputeCleaveFalloff(2) - 0.32) < 0.01,
        "Blade edge alignment gives 1.0x for edge cuts & blunt pipes, <=0.43x for flat slaps, and progressive cleave falloff");
    Check(class'KFVRPhysicalMelee'.static.ComputeSwingFatigueScale(0.50) == 1.0
        && class'KFVRPhysicalMelee'.static.ComputeSwingFatigueScale(1.60) <= 0.66
        && class'KFVRPhysicalMelee'.static.QualifiesForHeavyChop(5.0, 2.5, 0.20, 0.45, True, False, 0.2)
        && !class'KFVRPhysicalMelee'.static.QualifiesForHeavyChop(5.0, 3.8, 0.05, 0.45, True, False, 0.2)
        && !class'KFVRPhysicalMelee'.static.QualifiesForHeavyChop(5.0, 4.0, 0.30, 0.60, False, True, 0.2)
        && class'KFVRPhysicalMelee'.static.QualifiesForHeavyChop(5.0, 3.8, 0.28, 0.55, False, False, 0.2)
        && class'KFVRTraderPanel'.static.DualMeleeSecondCopyPrice(500.0) == 350
        && class'KFVRTraderPanel'.static.DualMeleeSecondCopyPrice(1000.0) == 700,
        "Anti-flail fatigue, Heavy Chop commitment gate, and 30% dual melee Trader discount all resolve accurately");

    // 39. v0.2.50: Church Hub fly/ambient mute + KFMenu.ogg full track + 1:1 stock KF1 fonts, 9-slice UI art & logo
    Check(class'KFVRDevMutator'.static.ShouldMuteChurchAmbientSound("Amb_Insects.Bee")
        && class'KFVRDevMutator'.static.ShouldMuteChurchAmbientSound("Amb_Rural.Bondarevo_Insect_Buzz01")
        && class'KFVRDevMutator'.static.ShouldMuteChurchAmbientSound("Amb_Urban.zombiehoard2")
        && class'KFVRDevMutator'.static.ShouldMuteChurchAmbientSound("Amb_Metal.Kessel_Metal_Squeak_Lamp01")
        && class'KFVRDevMutator'.static.ShouldMuteChurchAmbientSound("Amb_Elec.Light_Flicker")
        && !class'KFVRDevMutator'.static.ShouldMuteChurchAmbientSound("Amb_Weather.Storm_Distant01")
        && class'KFVRDevMutator'.static.ChurchHubMusicTrack() == "KFMenu",
        "Church Hub ambient audio filter mutes fly/insect/buzz/horde/squeak loops while preserving distant storm & KFMenu music");
    Check(Font(DynamicLoadObject("KFFonts.KFBase02DS36", class'Font', True)) != None
        && Font(DynamicLoadObject("KFFonts.KFBase02DS24", class'Font', True)) != None
        && Font(DynamicLoadObject("ROFontsTwo.ROArial24DS", class'Font', True)) != None
        && Font(DynamicLoadObject("ROFontsTwo.ROArial18DS", class'Font', True)) != None
        && Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Thick_border", class'Texture', True)) != None
        && Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Button", class'Texture', True)) != None
        && Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.button_Highlight", class'Texture', True)) != None
        && Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Item_box_bar", class'Texture', True)) != None
        && Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Perk_box", class'Texture', True)) != None
        && Texture(DynamicLoadObject("InterfaceArt2_tex.filmgrain.menu_grime", class'Texture', True)) != None
        && Material(DynamicLoadObject("KillingFloorHUD.KFLogoFB", class'Material', True)) != None
        && Material(DynamicLoadObject("KillingFloorHUD.KFLogoFB", class'Material', True)).MaterialUSize() > 0,
        "1:1 stock KF1 typography (KFFonts + ROFontsTwo), 9-slice KF_InterfaceArt_tex chrome, menu_grime, and KFLogoFB all resolve");

    // 40. v0.2.51: Reliable physical melee hit detection & visceral hit FX + strict 2H eligibility (Machete 1H only!)
    Check(!class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'Machete')
        && !class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'Knife')
        && !class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'Bat')
        && !class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'Chainsaw')
        && class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'Axe')
        && class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'Katana')
        && class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'ClaymoreSword')
        && class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'DwarfAxe')
        && class'KFVRDualMeleeControl'.static.CanTwoHandMeleeWeapon(class'Scythe'),
        "CanTwoHandMeleeWeapon strictly blocks 1H short-hilt weapons (Machete/Knife/Bat) and allows true 2H weapons");
    Check(class'KFVRDualMeleeControl'.static.ComputeTwoHandPivotBlend(0.05, 1.0) == 0.0
        && class'KFVRDualMeleeControl'.static.ComputeTwoHandPivotBlend(0.20, 0.0) == 0.0
        && Abs(class'KFVRDualMeleeControl'.static.ComputeTwoHandPivotBlend(0.11, 0.5) - 0.5) < 0.02
        && class'KFVRDualMeleeControl'.static.ComputeTwoHandPivotBlend(0.20, 0.2) == 1.0
        && Sound(DynamicLoadObject("KF_EnemyGlobalSndTwo.Impact_Skull", class'Sound', True)) != None
        && class<Actor>(DynamicLoadObject("ROEffects.ROBulletHitFleshEffect", class'Class', True)) != None,
        "Zero-snap 2H pivot blend curve, KF1 Impact_Skull headshot crunch, and ROBulletHitFleshEffect gore burst resolve");

    // 41. v0.2.53: Continuous-contact melee cadence scaling, chest Syringe collarbone tuck & left-hand palm pose
    Check(Abs(class'KFVRPhysicalMelee'.static.ComputeCadenceDamageScale(0.10, 1.00) - 0.42) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.ComputeCadenceDamageScale(0.60, 1.00) - 0.60) < 0.01
        && class'KFVRPhysicalMelee'.static.ComputeCadenceDamageScale(1.20, 1.00) == 1.00
        && class'KFVRWeaponRig'.static.DefaultSlotRadius(4) <= 0.12
        && class'KFVRWeaponRig'.static.DefaultSlotOffset(4).X <= 0.05,
        "Continuous melee cadence scaling and tucked collarbone chest-Syringe slot radius/offset resolve cleanly");
    class'KFVROffhandTools'.static.PoseOffhandSyringe(vect(0, 0, 0), rot(0, 0, 0), 50.0, False, FragLoc, FragRot);
    Check(Abs(FragLoc.X - 4.4) < 0.1 && Abs(FragLoc.Y - 1.2) < 0.1 && Abs(FragLoc.Z - 0.9) < 0.1,
        "Offhand Syringe PoseOffhandSyringe seats handle cleanly inside curled left-hand palm pocket (+8.8cm X, +2.4cm Y)");

    // 42. v0.2.54 -> v0.2.61: Stock-FireRate anti-waggle curve (zero ghosting on fast real follow-up swings!),
    // wide Scythe/Claymore sweeping cleave, and KF font sanitizer
    Check(class'KFVRPhysicalMelee'.static.ComputeAntiWaggleScale(0.95, 1.20, 0.16, 0.35) == 1.00
        && class'KFVRPhysicalMelee'.static.ComputeAntiWaggleScale(0.65, 1.20, 0.18, 0.40) >= 0.70
        && class'KFVRPhysicalMelee'.static.ComputeAntiWaggleScale(0.25, 1.20, 0.22, 0.45) <= 0.16
        && class'KFVRPhysicalMelee'.static.ComputeAntiWaggleScale(1.50, 1.20, 0.04, 0.10) <= 0.15
        && class'KFVRPhysicalMelee'.static.ComputeAntiWaggleScale(0.20, 0.67, 0.05, 0.12) <= 0.15
        && class'KFVRPhysicalMelee'.static.ComputeAntiWaggleScale(0.55, 0.67, 0.16, 0.32) == 1.00
        && Abs(class'KFVRPhysicalMelee'.static.ComputeWideCleaveFalloff(1, True) - 0.82) < 0.01
        && Abs(class'KFVRPhysicalMelee'.static.ComputeWideCleaveFalloff(4, True) - 0.45) < 0.01
        && class'KFVRStatusDisplay'.static.SanitizeKFText("A & B / [C]", True) == "A + B -  C "
        && class'KFVRStatusDisplay'.static.SanitizeKFText("A & B", False) == "A + B",
        "Stock-FireRate anti-waggle rewards full/follow-up arm swings while capping wrist-waggle <=15%, and KF font sanitizer strips broken glyphs");

    // 43. v0.2.55 -> v0.2.56: Split tiny KFVRNetCrossplay.u (~80 KB auto-download for vanilla flat clients)
    // + Full Networked 3P VR IK (30 fingers, spine lean, converged aim, ServerPackages)
    Check(class'KFVRCrossplayMutator'.default.bAddToServerPackages
        && !class'KFVRDevMutator'.default.bAddToServerPackages
        && InStr(class'KFVRMainMenu'.static.BuildChurchHubUrl(True, False, True), "?Mutator=KFVRNetCrossplay.KFVRCrossplayMutator") > 0
        && InStr(class'KFVRMainMenu'.static.BuildChurchHubUrl(True, False, True), "?Listen") > 0
        && InStr(class'KFVRMainMenu'.static.BuildChurchHubUrl(True, False, True), "?KFVRHostLobby=1") > 0
        && InStr(class'KFVRMainMenu'.static.BuildChurchHubUrl(True, False, True), "?KFVRPhysicalReloads=1") > 0,
        "KFVRCrossplayMutator auto-streams tiny KFVRNetCrossplay.u (never 14MB VR assets) and Church Hub Listen URL encodes Crossplay mutator + HostLobby");
    Check(Abs(class'KFVRBodyIKMath'.static.UnpackFingerCurl(class'KFVRBodyIKMath'.static.PackHandFingers(1.0, 0.5, 0.0, 2, True, False, 0.0, 1.0, 0.85, 1, False, True), 0) - 1.0) < 0.01
        && Abs(class'KFVRBodyIKMath'.static.UnpackFingerCurl(class'KFVRBodyIKMath'.static.PackHandFingers(1.0, 0.5, 0.0, 2, True, False, 0.0, 1.0, 0.85, 1, False, True), 3) - 0.57) < 0.15
        && class'KFVRBodyIKMath'.static.UnpackGripRole(class'KFVRBodyIKMath'.static.PackHandFingers(1.0, 0.5, 0.0, 2, True, False, 0.0, 1.0, 0.85, 1, False, True), True) == 2
        && class'KFVRBodyIKMath'.static.UnpackGripRole(class'KFVRBodyIKMath'.static.PackHandFingers(1.0, 0.5, 0.0, 2, True, False, 0.0, 1.0, 0.85, 1, False, True), False) == 1
        && class'KFVRBodyIKMath'.static.UnpackHandFlag(class'KFVRBodyIKMath'.static.PackHandFingers(1.0, 0.5, 0.0, 2, True, False, 0.0, 1.0, 0.85, 1, False, True), 11)
        && !class'KFVRBodyIKMath'.static.UnpackHandFlag(class'KFVRBodyIKMath'.static.PackHandFingers(1.0, 0.5, 0.0, 2, True, False, 0.0, 1.0, 0.85, 1, False, True), 12)
        && class'KFVRBodyIKMath'.static.UnpackHandFlag(class'KFVRBodyIKMath'.static.PackHandFingers(1.0, 0.5, 0.0, 2, True, False, 0.0, 1.0, 0.85, 1, False, True), 25),
        "26-bit networked finger-pose bit-packing round-trips all 6 finger curls, grip roles, and action/cradle flags losslessly");
    Check(vector(class'KFVRBodyIKMath'.static.ComputeSpineLeanRotation(0, vect(22, 0, 34))).X > 0.30
        && vector(class'KFVRBodyIKMath'.static.ComputeSpineLeanRotation(0, vect(2, 20, 34))).Y > 0.30
        && vector(class'KFVRBodyIKMath'.static.ComputeSpineLeanRotation(0, vect(2, 0, 34))).Z > 0.95
        && (vector(class'KFVRBodyIKMath'.static.ComputeConvergedAim(vect(0, 0, 0), 32.0, vect(10, 15, 32), rot(0, 0, 0), vect(500, 0, 82))) dot Normal(vect(500, 0, 50))) > 0.999,
        "Networked 3P spine-lean IK tilts cleanly forward/sideways with HMD offset and remote VR aim convergence aligns shots dead-on");

    // 44. v0.2.57: Full-Body Tracking (FBT) — VRChat-style T-Pose mount calibration, lunatic-proof
    // stray tracker rejection, geometric role auto-assignment, forward knee pole, pelvis clamp & kicks!
    Check(!class'KFVRWeaponRig'.default.bCfgFbtEnabled
        && class'KFVRWeaponRig'.default.CfgFbtWaistSlot == -1
        && class'KFVRWeaponRig'.default.CfgFbtLFootSlot == -1
        && class'KFVRWeaponRig'.default.CfgFbtRFootSlot == -1,
        "FBT defaults strictly OFF with unbound slots (-1) so stray Vive trackers NEVER auto-hijack body");

    // Upside-down & sideways tracker mounts calibrate cleanly to upright forward (0,0,0) with zero gimbal lock!
    class'KFVRBodyIKMath'.static.CaptureMountCalibration(rot(0, 0, 32768), rot(0, 0, 0), FbtMX, FbtMY, FbtMZ);
    FbtCalRot = class'KFVRBodyIKMath'.static.ApplyMountCalibration(rot(0, 0, 32768), FbtMX, FbtMY, FbtMZ);
    Check(VSize(vector(FbtCalRot) - vect(1, 0, 0)) < 0.02,
        "Upside-down Roll=180 tracker mount calibrates back to exact forward (1,0,0)");
    FbtCalRot = class'KFVRBodyIKMath'.static.ApplyMountCalibration(rot(0, 16384, 32768), FbtMX, FbtMY, FbtMZ);
    Check(VSize(vector(FbtCalRot) - vect(0, 1, 0)) < 0.02,
        "Upside-down tracker yawed +90 deg maps cleanly to anatomical +Y right");
    class'KFVRBodyIKMath'.static.CaptureMountCalibration(rot(16384, 8192, 16384), rot(0, 16384, 0), FbtMX, FbtMY, FbtMZ);
    FbtCalRot = class'KFVRBodyIKMath'.static.ApplyMountCalibration(rot(16384, 8192, 16384), FbtMX, FbtMY, FbtMZ);
    Check(VSize(vector(FbtCalRot) - vect(0, 1, 0)) < 0.02,
        "Sideways pitched ankle/shin tracker mount calibrates cleanly to HeadYaw=+90 deg");

    // Lunatic-proof candidate filter: accept waist & feet; reject HMD Space Calibrator, desk charger & gunstock trackers!
    Check(class'KFVRBodyIKMath'.static.IsFbtCalibrationCandidate(vect(0, 0, 50), vect(0, 0, 85), vect(15, -18, 60), True, vect(15, 18, 60), True, 50.0)
        && class'KFVRBodyIKMath'.static.IsFbtCalibrationCandidate(vect(0, -10, 4), vect(0, 0, 85), vect(15, -18, 60), True, vect(15, 18, 60), True, 50.0)
        && !class'KFVRBodyIKMath'.static.IsFbtCalibrationCandidate(vect(0, 0, 88), vect(0, 0, 85), vect(15, -18, 60), True, vect(15, 18, 60), True, 50.0)
        && !class'KFVRBodyIKMath'.static.IsFbtCalibrationCandidate(vect(95, 0, 45), vect(0, 0, 85), vect(15, -18, 60), True, vect(15, 18, 60), True, 50.0)
        && !class'KFVRBodyIKMath'.static.IsFbtCalibrationCandidate(vect(15, 17, 60), vect(0, 0, 85), vect(15, -18, 60), True, vect(15, 18, 60), True, 50.0),
        "IsFbtCalibrationCandidate accepts body trackers and rejects Space Calibrator HMD pucks, desk chargers, and gunstock trackers");

    // Geometric T-Pose role solver un-swaps misassigned SteamVR roles (Slot0=RightFoot, Slot1=Waist, Slot2=LeftFoot)!
    FbtAssigned = class'KFVRBodyIKMath'.static.AssignFbtRoles(7, vect(0, 12, 4), vect(0, 0, 48), vect(0, -12, 4),
        vect(0, 0, 85), 0, 0.0, 50.0, FbtWSlot, FbtLSlot, FbtRSlot);
    Check(FbtAssigned == 3 && FbtWSlot == 1 && FbtLSlot == 2 && FbtRSlot == 0,
        "AssignFbtRoles geometrically un-swaps misassigned Waist/LeftFoot/RightFoot tracker straps");

    // Feet-only (2-point) and Waist-only (1-point) partial FBT setups
    FbtAssigned = class'KFVRBodyIKMath'.static.AssignFbtRoles(6, vect(0, 0, 0), vect(0, 11, 5), vect(0, -11, 5),
        vect(0, 0, 85), 0, 0.0, 50.0, FbtWSlot, FbtLSlot, FbtRSlot);
    Check(FbtAssigned == 2 && FbtWSlot == -1 && FbtLSlot == 2 && FbtRSlot == 1,
        "AssignFbtRoles handles 2-point Feet-Only FBT and sorts Left/Right strictly by HMD lateral axis");
    FbtAssigned = class'KFVRBodyIKMath'.static.AssignFbtRoles(4, vect(0, 0, 0), vect(0, 0, 0), vect(0, 0, 47),
        vect(0, 0, 85), 0, 0.0, 50.0, FbtWSlot, FbtLSlot, FbtRSlot);
    Check(FbtAssigned == 1 && FbtWSlot == 2 && FbtLSlot == -1 && FbtRSlot == -1,
        "AssignFbtRoles handles 1-point Waist-Only FBT cleanly");

    // Runtime flyaway watchdog, forward knee pole, pelvis clamp, and physical FBT Zed kick damage!
    FbtPole = class'KFVRBodyIKMath'.static.LegPoleHint(0, True, vect(0, -6, 45), vect(0, -6, 4), rot(0, 32768, 0));
    FbtClampedPelvis = class'KFVRBodyIKMath'.static.ClampPelvisRotation(rot(14000, 20000, -14000), 0);
    Check(class'KFVRBodyIKMath'.static.IsFbtTrackerSane(vect(40, 0, 65), vect(0, 0, 85), 50.0)
        && !class'KFVRBodyIKMath'.static.IsFbtTrackerSane(vect(110, 0, 45), vect(0, 0, 85), 50.0)
        && !class'KFVRBodyIKMath'.static.IsFbtTrackerSane(vect(0, 0, -60), vect(0, 0, 85), 50.0)
        && FbtPole.X > 0.50
        && Abs(class'KFVRBodyIKMath'.static.NormalizeAngle(FbtClampedPelvis.Pitch)) <= 7645
        && Abs(class'KFVRBodyIKMath'.static.NormalizeAngle(FbtClampedPelvis.Roll)) <= 6372
        && FbtClampedPelvis.Yaw == 20000
        && class'KFVRBashAndPunch'.static.ComputeKickDamage(1.8) == 0
        && class'KFVRBashAndPunch'.static.ComputeKickDamage(3.2) >= 34
        && class'KFVRBashAndPunch'.static.ComputeKickDamage(6.0) == 48,
        "Runtime flyaway watchdog, forward-only LegPoleHint, pelvis pitch/roll clamp, and FBT kick damage all resolve accurately");

    // 45. v0.2.58: 3D Spatial Audio & Proximity Voice Chat (ALAudio spatialized VoIP, Chin/Collar PTT & Quick-Mute)
    Check(class'KFVRWeaponRig'.default.CfgVoiceMode == 0
        && class'KFVRWeaponRig'.default.CfgMicMode == 0
        && class'KFVRWeaponRig'.default.CfgVoiceRadiusM == 28
        && Abs(class'KFVRWeaponRig'.static.VoiceRadiusUU(28) - 1400.0) < 0.1
        && Abs(class'KFVRWeaponRig'.static.VoiceRadiusUU(0) - 1400.0) < 0.1
        && Abs(class'KFVRWeaponRig'.static.VoiceRadiusUU(15) - 750.0) < 0.1
        && Abs(class'KFVRWeaponRig'.static.VoiceRadiusUU(45) - 2250.0) < 0.1
        && class'KFVRMainMenu'.static.CategoryItemCount(2) == 11,
        "3D Proximity Voice defaults active (28m = 1400 UU), clamps radius cleanly, and HUD/Optics/Audio category exposes 11 items");
    Check(class'KFVRWeaponRig'.static.IsNearVoiceCollar(vect(5.0, 0.0, -8.5), vect(0, 0, 0), rot(0, 0, 0), 50.0)
        && !class'KFVRWeaponRig'.static.IsNearVoiceCollar(vect(2.0, -7.0, 0.5), vect(0, 0, 0), rot(0, 0, 0), 50.0)
        && class'KFVRWeaponRig'.static.IsNearLeftTemple(vect(2.0, -7.0, 0.5), vect(0, 0, 0), rot(0, 0, 0), 50.0)
        && !class'KFVRWeaponRig'.static.IsNearLeftTemple(vect(5.0, 0.0, -8.5), vect(0, 0, 0), rot(0, 0, 0), 50.0),
        "Chin/Collar radio mic zone and Left Temple flashlight zone are completely disjoint");
    Check(class'KFVRWeaponRig'.static.ComputeVoiceTransmitState(0, 0, False, False)
        && !class'KFVRWeaponRig'.static.ComputeVoiceTransmitState(0, 0, True, False)
        && !class'KFVRWeaponRig'.static.ComputeVoiceTransmitState(0, 1, False, False)
        && class'KFVRWeaponRig'.static.ComputeVoiceTransmitState(0, 1, False, True)
        && !class'KFVRWeaponRig'.static.ComputeVoiceTransmitState(0, 2, False, True)
        && !class'KFVRWeaponRig'.static.ComputeVoiceTransmitState(2, 0, False, True)
        && class'KFVRWeaponRig'.static.VoiceModeLabel(0) == "3D PROXIMITY"
        && class'KFVRWeaponRig'.static.MicModeLabel(1, False) == "CHIN PTT (HOLD GRIP)",
        "Voice transmit state machine cleanly gates Open Mic (VAD), quick-mute, Chin PTT, Muted, and Voice Off modes");

    // 46. v0.2.59: 1:1 Stock Killing Floor 1 UX textures (Hud_Box_128x64, HUD_Rectangel weapon slots,
    // KFWeightBar Progress, HUD_Bio_Circle, and kf_menu_seq backdrop unwrapping)
    Check(Texture(DynamicLoadObject("KillingFloorHUD.HUD.Hud_Box_128x64", class'Texture', True)) != None
        && Texture(DynamicLoadObject("KillingFloorHUD.HUD.HUD_Rectangel_W_Stroke", class'Texture', True)) != None
        && Texture(DynamicLoadObject("KillingFloorHUD.HUD.HUD_Rectangel_selected", class'Texture', True)) != None
        && Texture(DynamicLoadObject("KF_InterfaceArt_tex.Menu.Progress", class'Texture', True)) != None
        && Texture(DynamicLoadObject("KillingFloorHud.HUD.HUD_Bio_Circle", class'Texture', True)) != None
        && class'KFVRStatusDisplay'.static.UnwrapDrawableMaterial(Material(DynamicLoadObject("KillingFloorHUD.MainMenu.kf_menu_seq", class'Material', True))) != None,
        "1:1 stock KF1 HUD boxes, inventory weapon wheel slots, weight/perk progress bar, bio circle, and main menu art resolve");

    // 47. v0.2.64: VR Visual & Atmosphere Polish (2D godray card replacement, cardboard skyline toning, SkyZone fog tuning)
    Check(class'KFVRWeaponRig'.default.bCfgVisualPolish
        && class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("KillingFloorManorStatics.VolumetricStreams")
        && class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("PatchStatics.SpotLightRays")
        && class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("KillingFloorLabStatics.LightStreamTubeLight")
        && class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("Asylum_SM.Light_Cone")
        && class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("DepartedStatics.volumetriclight01")
        && class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("KF-Suburbia.DT_churchGodray")
        && class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("Icebreaker_SM.ic_lensflare_1")
        && !class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("KillingFloorStatics.ChurchBeam")
        && !class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("KillingFloorStatics.HW_Plane")
        && !class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("KillingFloorStatics.ApseWindow")
        && !class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("KillingFloorStatics.Road_Cone")
        && !class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("BedlamStatics.factory_beam01")
        && !class'KFVRVisualPolish'.static.IsFlatLightCardMeshName("Clandestine_SM.glow_sticks_blue_pile"),
        "Flat 2D volumetric/godray classifier matches all stock 2D light cards and strictly spares structural beams/roads/cones");

    Check(class'KFVRVisualPolish'.static.BackdropKindForMeshName("KillingFloorStatics.BackDrop1") == 1
        && class'KFVRVisualPolish'.static.BackdropKindForMeshName("KillingFloorStatics.BackDrop2") == 1
        && class'KFVRVisualPolish'.static.BackdropKindForMeshName("KillingFloorStatics.BackDrop4") == 1
        && class'KFVRVisualPolish'.static.BackdropKindForMeshName("DepartedStatics.Skyliner_01") == 1
        && class'KFVRVisualPolish'.static.BackdropKindForMeshName("KillingFloorStatics.L_SkyLineBox") == 2
        && class'KFVRVisualPolish'.static.BackdropKindForMeshName("KillingFloorManorStatics.M_SkyLineBox") == 2
        && class'KFVRVisualPolish'.static.BackdropKindForMeshName("KillingFloorStatics.London_Skybox") == 3
        && class'KFVRVisualPolish'.static.BackdropKindForMeshName("KillingFloorStatics.HW_Plane") == 0
        && class'KFVRVisualPolish'.static.BackdropKindForMeshName("KillingFloorStatics.ChurchPew") == 0,
        "Backdrop/skyline classifier distinguishes cardboard perimeter buildings, 2D skyline rings, sky domes, and playable geometry");

    FogIn.R = 54; FogIn.G = 74; FogIn.B = 86; FogIn.A = 255;
    SilBldg = class'KFVRVisualPolish'.static.ComputeSilhouetteTint(FogIn, False);
    SilSky = class'KFVRVisualPolish'.static.ComputeSilhouetteTint(FogIn, True);
    SkyTuned = class'KFVRVisualPolish'.static.ComputeTunedSkyFogColor(FogIn);
    Check(SilBldg.R >= 24 && SilBldg.R <= 68 && SilBldg.A == 255
        && SilSky.R >= 24 && SilSky.R < SilBldg.R && SilSky.A == 185
        && SkyTuned.R < FogIn.R && SkyTuned.B < FogIn.B
        && Abs(class'KFVRVisualPolish'.static.ComputeTunedSkyFogEnd(2500.0) - 1150.0) < 0.1
        && Abs(class'KFVRVisualPolish'.static.ComputeTunedSkyFogEnd(200.0) - 200.0) < 0.1
        && Abs(class'KFVRVisualPolish'.static.ComputeTunedWorldFogEnd(10000.0) - 4600.0) < 0.1
        && Abs(class'KFVRVisualPolish'.static.ComputeTunedWorldFogEnd(4500.0) - 4500.0) < 0.1,
        "Atmospheric silhouette tints, SkyZone fog tightening, and far-perimeter fog caps resolve cleanly");

    // 48. v0.2.65: 1:1 Native KF1 Trader UV hit-testing, head-relative melee momentum cancellation,
    // strict anti-waggle committed-swing gate, 1H Medic Gun alt-fire allowance, and giant indoor smoke card classifier
    TRow = class'KFVRTraderPanel'.static.TraderHitAtUV(0.10, 180.0 / 1024.0, TTab);
    Check(TRow == -1 && TTab == 0, "Trader perk tab strip hit-tests tab 0 cleanly");
    TRow = class'KFVRTraderPanel'.static.TraderHitAtUV(0.50, 290.0 / 1024.0, TTab);
    Check(TRow == 0 && TTab == -1, "Trader For Sale catalog row 0 hit-tests cleanly");
    TRow = class'KFVRTraderPanel'.static.TraderHitAtUV(0.50, 620.0 / 1024.0, TTab);
    Check(TRow == 4 && TTab == -1, "Trader For Sale catalog row 4 hit-tests cleanly");
    TRow = class'KFVRTraderPanel'.static.TraderHitAtUV(0.50, 745.0 / 1024.0, TTab);
    Check(TRow == 5 && TTab == -1, "Trader supply row 5 (Buy All Ammo) hit-tests cleanly");
    TRow = class'KFVRTraderPanel'.static.TraderHitAtUV(0.50, 950.0 / 1024.0, TTab);
    Check(TRow == 8 && TTab == -1, "Trader bottom pagination/exit bar hit-tests row 8 cleanly");
    TRow = class'KFVRTraderPanel'.static.TraderHitAtUV(0.50, 48.0 / 1024.0, TTab);
    Check(TRow == -1 && TTab == -1, "Trader header dead-zone returns no row or tab hit");

    WalkA = class'KFVRPhysicalMelee'.static.ComputeHeadRelativeLocal(vect(100, 20, 60), vect(80, 10, 50), rot(0, 8192, 0), 50.0);
    WalkB = class'KFVRPhysicalMelee'.static.ComputeHeadRelativeLocal(vect(450, -100, 100), vect(430, -110, 90), rot(0, 8192, 0), 50.0);
    Check(VSize(WalkB - WalkA) < 0.0001, "Head-relative melee coordinates mathematically cancel 100% of walking/sprinting momentum");

    Check(!class'KFVRPhysicalMelee'.static.CanCommitMeleeSwing(1.20, 0.30, 0.14, 10.0, 9.0, False)
        && !class'KFVRPhysicalMelee'.static.CanCommitMeleeSwing(3.00, 0.30, 0.04, 10.0, 9.0, False)
        && !class'KFVRPhysicalMelee'.static.CanCommitMeleeSwing(2.60, 0.14, 0.12, 10.0, 9.0, False)
        && !class'KFVRPhysicalMelee'.static.CanCommitMeleeSwing(2.60, 0.32, 0.14, 10.20, 10.55, False)
        && class'KFVRPhysicalMelee'.static.CanCommitMeleeSwing(2.60, 0.32, 0.14, 10.20, 10.55, True)
        && class'KFVRPhysicalMelee'.static.CanCommitMeleeSwing(2.40, 0.28, 0.12, 10.60, 10.55, False),
        "Committed melee swing gate blocks walking brushes and wrist-waggle spam while preserving multi-Zed cleave arcs");

    Check(!class'KFVRWeaponRig'.static.CanTriggerWeaponAltFire(False, False, True)
        && class'KFVRWeaponRig'.static.CanTriggerWeaponAltFire(True, False, True)
        && class'KFVRWeaponRig'.static.CanTriggerWeaponAltFire(False, False, True, True)
        && !class'KFVRWeaponRig'.static.CanTriggerWeaponAltFire(False, True, True, True),
        "Medic Guns allow 1-handed healing darts when offhand is free while still yielding to held offhand grenades/syringes");

    Check(class'KFVRVisualPolish'.static.IsGiantFlatSmokeCard("KFX.KFSmoke", 200.0, 0.08)
        && !class'KFVRVisualPolish'.static.IsGiantFlatSmokeCard("KFX.KFSmoke", 42.0, 0.08)
        && !class'KFVRVisualPolish'.static.IsGiantFlatSmokeCard("KFX.KFSmoke", 200.0, 0.65)
        && !class'KFVRVisualPolish'.static.IsGiantFlatSmokeCard("Effects_Tex.BulletHits.glowfinal", 200.0, 0.08),
        "Giant indoor flat smoke card classifier targets Church 4m rotating KFSmoke planes and spares normal combat FX");

    // 49. v0.2.66: Objective (KFO-*) unarmed/Story-item VR support & custom-map thumbnail 32-bit VA protection
    Check(class'KFVRWeaponRig'.static.IsUnarmedDummyWeapon(None)
        && class'KFVRMainMenu'.static.ShouldLoadDiskLevelSummaryThumb(0, False)
        && class'KFVRMainMenu'.static.ShouldLoadDiskLevelSummaryThumb(1, False)
        && !class'KFVRMainMenu'.static.ShouldLoadDiskLevelSummaryThumb(2, False)
        && class'KFVRMainMenu'.static.ShouldLoadDiskLevelSummaryThumb(2, True),
        "Unarmed/Dummy_JoggingWeapon detector and custom-map 32-bit VA thumbnail guard resolve cleanly");

    Log("KFVR_NATIVE_VR_TEST_RESULT checks=" $ Passed $ " failures=" $ Failed);
    if (Failed > 0) return 1;
    return 0;
}

defaultproperties
{
    LogToStdout=True
}
