// Fixed VR Controls & 3D Rig Editor Instructions board mounted symmetrically
// to the LEFT of the permanent 3D Rig Editor dummy in the West London Church Hub.
// Zero per-frame ScriptedTexture churn: draws once when initialized.
class KFVRRigControlsBoard extends KFVRStatusDisplay;

var bool bRenderedOnce;

static function vector ChurchControlsBoardLocation()
{
    local vector VFwd, VRight, VUp;
    local float RefUnits;
    RefUnits = class'KFVRHolsterProps'.static.ChurchAlcoveMannequinUnits();
    GetAxes(rot(0, 49152, 0), VFwd, VRight, VUp);
    // Symmetrically mirrors KFVRRigEditPanel (+VRight) onto the LEFT (-VRight = +X) of the dummy
    // while keeping generous clearance inside Bay 3's left archway pillar (X=-2653).
    return class'KFVRHolsterProps'.static.ChurchAlcoveMannequinHead()
        - VRight * (0.94 * RefUnits)
        - VFwd * (0.12 * RefUnits)
        - VUp * (0.20 * RefUnits);
}

static function rotator ChurchControlsBoardRotation()
{
    local vector VFwd, VRight, VUp, PFront, PRight, PUp;
    GetAxes(rot(0, 49152, 0), VFwd, VRight, VUp);
    // Angled gently inward toward the viewer standing in front of the alcove
    PFront = Normal(-VFwd * 0.88 + VRight * 0.46);
    PRight = Normal(-VRight - PFront * ((-VRight) dot PFront));
    PUp = Normal(PFront cross PRight);
    return OrthoRotation(PFront, PRight, PUp);
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(512, 512);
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
    PPos = MannequinHead - VRight * (0.94 * Units) - VFwd * (0.12 * Units) - VUp * (0.20 * Units);
    PFront = Normal(-VFwd * 0.88 + VRight * 0.46);
    PRight = Normal(-VRight - PFront * ((-VRight) dot PFront));
    PUp = Normal(PFront cross PRight);
    SetLocation(PPos);
    SetRotation(OrthoRotation(PFront, PRight, PUp));
    SetDrawScale(Units * 0.62 / 100.0);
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
    Tex.DrawTile(20, Y, 472, 24, 0, 0, 1, 1, White, RowBg);
    DrawFittedText(Tex, 26, Y + 1, 166, 22, KeyCol, TinyFont, KeyInk);
    DrawFittedText(Tex, 196, Y + 1, 290, 22, DescCol, TinyFont, DescInk);
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color GoldCol, BrightRed, CyanCol, Ink, RowA, RowB, SecBg;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    GoldCol   = MakeColor(255, 218, 112);
    BrightRed = MakeColor(246, 58, 58);
    CyanCol   = MakeColor(92, 224, 255);
    Ink       = MakeColor(240, 242, 246);
    RowA      = MakeColor(24, 18, 20);
    RowB      = MakeColor(32, 22, 24);
    SecBg     = MakeColor(54, 18, 20);

    DrawClassicKFPanel(Tex, 512, 512, 68);
    DrawFittedText(Tex, 22, 10, 468, 20, "KILLING FLOOR 1 VR  //  FIELD MANUAL", TinyFont, MakeColor(214, 174, 174));
    DrawFittedText(Tex, 22, 30, 468, 34, "VR CONTROLS & RIG GUIDE", KFBodyFont, BrightRed);

    // Section 1: 3D Rig Editor Instructions
    Tex.DrawTile(20, 76, 472, 24, 0, 0, 1, 1, White, MakeColor(18, 46, 60));
    DrawFittedText(Tex, 28, 77, 456, 22, "3D RIG EDITOR  (HOW TO CUSTOMIZE)", SmallFont, CyanCol);

    DrawControlRow(Tex, 104, "GRIP HOLSTER NODE", "Drag any holster anywhere on dummy", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 130, "TURN STICK U/D / TRIG", "Resize grab zone radius (10 - 45 cm)", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 156, "TURN STICK L / R", "Spin dummy 360 deg (reach back slots)", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 182, "RIGHT PANEL", "Swap Full/Radial, Opacity, Reset, Save", GoldCol, Ink, RowB);

    // Section 2: Full VR Controls
    Tex.DrawTile(20, 214, 472, 24, 0, 0, 1, 1, White, SecBg);
    DrawFittedText(Tex, 28, 215, 456, 22, "FULL VR CONTROLS", SmallFont, GoldCol);

    DrawControlRow(Tex, 242, "LEFT STICK", "Move / Strafe  (Click: Sprint/Crouch)", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 268, "RIGHT STICK", "Snap/Smooth Turn  |  Click: Fire Mode", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 294, "RIGHT TRIGGER", "Fire Weapon  |  Laser Click Menus", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 320, "LEFT TRIGGER (2H)", "Alt-Fire / Medic Dart / M203 / Laser", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 346, "LEFT / RIGHT GRIP", "Draw, Holster, 2H Foregrip, Reload", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 372, "HOLD A  /  TAP A", "Weapon Wheel  /  Use, Doors & Trader", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 398, "B BUTTON", "Eject Mag  /  Bolt Release  /  Back", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 424, "LEFT X  /  LEFT Y", "Cycle Weapon  /  Jump  (Menu: Pause)", GoldCol, Ink, RowB);
    DrawControlRow(Tex, 450, "WRIST PDA / TEMPLE", "Look at Wrist: PDA+Wisp | Temple+Grip: Light", GoldCol, Ink, RowA);
    DrawControlRow(Tex, 476, "CHEST RIG POUCHES", "Grab Chest: Frag, Syringe, Spare Mags", GoldCol, Ink, RowB);
}

defaultproperties
{
    ScaleGlow=1.25
}
