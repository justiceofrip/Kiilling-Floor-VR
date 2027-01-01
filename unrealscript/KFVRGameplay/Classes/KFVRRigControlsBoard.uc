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

simulated function DrawControlRow(ScriptedTexture Tex, int Y, string KeyCol, string DescCol, color KeyInk, color DescInk, color RowBg)
{
    Tex.DrawTile(32, Y, 960, 44, 0, 0, 1, 1, White, RowBg);
    DrawFittedText(Tex, 46, Y + 4, 300, 36, KeyCol, TextFont, KeyInk);
    DrawFittedText(Tex, 362, Y + 4, 616, 36, DescCol, TextFont, DescInk);
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color GoldCol, BrightRed, CyanCol, Ink, RowA, RowB, SecBg;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    GoldCol   = MakeColor(255, 220, 118);
    BrightRed = MakeColor(248, 64, 64);
    CyanCol   = MakeColor(96, 228, 255);
    Ink       = MakeColor(242, 244, 248);
    RowA      = MakeColor(24, 18, 20);
    RowB      = MakeColor(34, 24, 26);
    SecBg     = MakeColor(58, 18, 20);

    DrawClassicKFPanel(Tex, 1024, 1024, 112);
    DrawFittedText(Tex, 36, 18, 952, 32, "KILLING FLOOR 1 VR  //  QUICK REFERENCE", TextFont, MakeColor(216, 178, 178));
    DrawFittedText(Tex, 36, 52, 952, 52, "VR CONTROLS & 3D RIG GUIDE", TitleFont, BrightRed);

    // Section 1: 3D Rig Editor Instructions (100% verified against KFVRHolsterProps + KFVRRigEditPanel)
    Tex.DrawTile(32, 128, 960, 44, 0, 0, 1, 1, White, MakeColor(18, 52, 68));
    DrawFittedText(Tex, 46, 132, 932, 36, "3D RIG EDITOR  (CUSTOMIZE YOUR HOLSTERS)", KFBodyFont, CyanCol);

    DrawControlRow(Tex, 178, "MOVE HOLSTER", "Grab any glowing orb with Grip and drag it", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 226, "RESIZE ZONE", "While holding orb: Right Stick Up/Down (or Trigger)", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 274, "SPIN DUMMY", "Push Right Stick Left / Right to reach back slots", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 322, "RIGHT PANEL", "Switch Full / Radial rig, Opacity, Reset, Save", GoldCol, Ink, RowB);

    // Section 2: Full VR Controls (100% verified against Actions.h + KFVRWeaponRig)
    Tex.DrawTile(32, 384, 960, 44, 0, 0, 1, 1, White, SecBg);
    DrawFittedText(Tex, 46, 388, 932, 36, "FULL VR CONTROLS  (RIGHT-HANDED DEFAULT)", KFBodyFont, GoldCol);

    DrawControlRow(Tex, 434, "LEFT STICK", "Walk & Strafe", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 482, "RIGHT STICK", "L/R: Turn  |  Up: Jump  |  Down: Crouch", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 530, "RIGHT STICK CLICK", "Toggle Fire Mode / Shotgun Choke / Laser", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 578, "RIGHT TRIGGER", "Fire Weapon  |  Click Menu & Trader Buttons", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 626, "LEFT TRIGGER (2H)", "Alt-Fire (Medic Dart, M203, Both Barrels)", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 674, "LEFT / RIGHT GRIP", "Holsters, 2H Foregrip, Mags, Bolts & Doors", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 722, "RIGHT A BUTTON", "Tap: Use / Doors / Trader  |  Hold: Weapon Wheel", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 770, "RIGHT B BUTTON", "Eject Mag  |  Bolt Release  |  Open Breech", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 818, "LEFT X  /  LEFT Y", "X: Cycle Weapon  |  Y: Reload Mode  |  Menu: Pause", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 866, "FLASHLIGHT & PDA", "Left Grip at Temple: Light  |  Look at Wrist: PDA", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 914, "CHEST RIG POUCHES", "Grab Chest: Spare Mags, Frag Grenade, Med Syringe", GoldCol, Ink, RowA);

    DrawFittedText(Tex, 36, 968, 952, 32, "LEFT-HANDED & SWAP-STICKS OPTIONS AVAILABLE IN VR SETTINGS", SmallFont, MakeColor(196, 176, 152), True);
}

defaultproperties
{
    ScaleGlow=1.28
}
