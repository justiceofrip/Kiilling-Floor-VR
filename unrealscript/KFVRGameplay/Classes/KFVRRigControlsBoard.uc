// Fixed VR Controls & 3D Rig Editor Instructions board mounted cleanly to the
// LEFT of the permanent armless 3D Rig Editor dummy in the West London Church Hub.
// Zero clipping with both the armless dummy and Bay 3 archway pillar; zero per-frame
// ScriptedTexture churn (renders crisp 1024x1024 texture once on init).
class KFVRRigControlsBoard extends KFVRStatusDisplay;

var bool bRenderedOnce;

static function vector ChurchControlsBoardLocation()
{
    local vector VFwd, VRight, VUp;
    local float RefUnits;
    RefUnits = class'KFVRHolsterProps'.static.ChurchAlcoveMannequinUnits();
    GetAxes(rot(0, 49152, 0), VFwd, VRight, VUp);
    // Cleanly positioned 1.06 m left of the armless dummy (dummy half-width 0.22 m,
    // Bay 3 left pillar at 2.05 m -> >50 cm clear of dummy AND >65 cm clear of pillar!).
    return class'KFVRHolsterProps'.static.ChurchAlcoveMannequinHead()
        - VRight * (1.06 * RefUnits)
        - VFwd * (0.18 * RefUnits)
        - VUp * (0.28 * RefUnits);
}

static function rotator ChurchControlsBoardRotation()
{
    local vector VFwd, VRight, VUp, PFront, PRight, PUp;
    GetAxes(rot(0, 49152, 0), VFwd, VRight, VUp);
    // Angled gently inward (~22 deg) toward the player standing in front of the alcove
    PFront = Normal(-VFwd * 0.92 + VRight * 0.38);
    PRight = Normal(-VRight - PFront * ((-VRight) dot PFront));
    PUp = Normal(PFront cross PRight);
    return OrthoRotation(PFront, PRight, PUp);
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(1024, 1024);
    SetDrawScale3D(vect(1.0, 1.0, 2.0));
    bRenderedOnce = False;
    bHidden = True;
    return True;
}

function HideBoard()
{
    bHidden = True;
}

function UpdateBoard(vector MannequinHead, rotator ViewRot, float Units)
{
    local vector VFwd, VRight, VUp, PPos, PFront, PRight, PUp;
    if (Surface == None || Units < 1.0) { HideBoard(); return; }
    ViewRot.Pitch = 0; ViewRot.Roll = 0;
    GetAxes(ViewRot, VFwd, VRight, VUp);
    PPos = MannequinHead - VRight * (1.06 * Units) - VFwd * (0.18 * Units) - VUp * (0.28 * Units);
    PFront = Normal(-VFwd * 0.92 + VRight * 0.38);
    PRight = Normal(-VRight - PFront * ((-VRight) dot PFront));
    PUp = Normal(PFront cross PRight);
    SetLocation(PPos);
    SetRotation(OrthoRotation(PFront, PRight, PUp));
    SetDrawScale(Units * 0.68 / 100.0);
    SetDrawScale3D(vect(1.0, 1.0, 2.0));
    bHidden = False;
    if (!bRenderedOnce)
    {
        bRenderedOnce = True;
        Surface.Revision++;
        TextureUpdates++;
    }
}

simulated function DrawControlRow(ScriptedTexture Tex, int Y, string KeyCol, string DescCol, color KeyInk, color DescInk, bool bAlt)
{
    DrawKFItemBar(Tex, 32, Y, 960, 42, False, bAlt);
    DrawFittedText(Tex, 46, Y + 3, 296, 36, KeyCol, SmallFont, KeyInk);
    DrawFittedText(Tex, 354, Y + 3, 624, 36, DescCol, SmallFont, DescInk);
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color GoldCol, Crimson, Parchment, MutedInk;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    GoldCol   = MakeColor(220, 214, 198);
    Crimson   = MakeColor(196, 38, 34);
    Parchment = MakeColor(212, 210, 196);
    MutedInk  = MakeColor(148, 145, 138);

    DrawClassicKFPanel(Tex, 1024, 1024, 112);
    DrawFittedText(Tex, 36, 16, 952, 28, "KILLING FLOOR VR  -  QUICK REFERENCE", SmallFont, MutedInk);
    DrawFittedText(Tex, 36, 46, 952, 56, "VR CONTROLS AND 3D RIG GUIDE", KFTitleFont, Crimson);

    DrawKFSectionBox(Tex, 32, 126, 960, 42, 36);
    DrawFittedText(Tex, 46, 130, 932, 34, "3D RIG EDITOR  (CUSTOMIZE YOUR HOLSTERS)", KFSubFont, GoldCol);

    DrawControlRow(Tex, 174, "MOVE HOLSTER", "Grab any glowing orb with Grip and drag it", GoldCol, Parchment, False);
    DrawControlRow(Tex, 220, "RESIZE ZONE", "While holding orb: Right Stick Up/Down (or Trigger)", GoldCol, Parchment, True);
    DrawControlRow(Tex, 266, "SPIN DUMMY", "Push Right Stick Left / Right to reach back slots", GoldCol, Parchment, False);
    DrawControlRow(Tex, 312, "RIGHT PANEL", "Switch Full / Radial rig, Opacity, Reset, Save", GoldCol, Parchment, True);

    DrawKFSectionBox(Tex, 32, 370, 960, 42, 36);
    DrawFittedText(Tex, 46, 374, 932, 34, "FULL VR CONTROLS  (RIGHT-HANDED DEFAULT)", KFSubFont, GoldCol);

    DrawControlRow(Tex, 418, "LEFT STICK", "Walk and Strafe", GoldCol, Parchment, False);
    DrawControlRow(Tex, 464, "RIGHT STICK", "L/R: Turn  -  Up: Jump  -  Down: Crouch", GoldCol, Parchment, True);
    DrawControlRow(Tex, 510, "RIGHT STICK CLICK", "Fire Mode / Choke / Laser  -  Medic Gun Dart", GoldCol, Parchment, False);
    DrawControlRow(Tex, 556, "RIGHT TRIGGER", "Fire Weapon  -  Click Menu and Trader Buttons", GoldCol, Parchment, True);
    DrawControlRow(Tex, 602, "LEFT TRIGGER", "Alt-Fire (2H)  -  Medic Gun Dart (1H or 2H)", GoldCol, Parchment, False);
    DrawControlRow(Tex, 648, "MELEE 2H / SLIDE", "Off Grip: 2H Hold  -  Grip+Trigger: Slide Shaft", GoldCol, Parchment, True);
    DrawControlRow(Tex, 694, "LEFT / RIGHT GRIP", "Holsters, 2H Foregrip, Mags, Bolts and Doors", GoldCol, Parchment, False);
    DrawControlRow(Tex, 740, "RIGHT A BUTTON", "Tap: Use / Doors / Trader  -  Hold: Weapon Wheel", GoldCol, Parchment, True);
    DrawControlRow(Tex, 786, "RIGHT B BUTTON", "Eject Mag  -  Bolt Release  -  Open Breech", GoldCol, Parchment, False);
    DrawControlRow(Tex, 832, "LEFT X / MENU", "X: Cycle Weapon  -  Left Menu: Pause Menu", GoldCol, Parchment, True);
    DrawControlRow(Tex, 878, "FLASHLIGHT + PDA", "Left Grip at Temple: Light  -  Look at Wrist: PDA", GoldCol, Parchment, False);
    DrawControlRow(Tex, 924, "CHEST RIG POUCHES", "Grab Chest: Spare Mags, Class Grenade, Med Syringe", GoldCol, Parchment, True);

    DrawFittedText(Tex, 36, 972, 952, 28, "LEFT-HANDED AND SWAP-STICKS OPTIONS AVAILABLE IN VR SETTINGS", SmallFont, MutedInk, True);
}

defaultproperties
{
    ScaleGlow=1.28
}
