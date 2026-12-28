// Compact floating 3D Control Board displayed beside the 3D Rig Editor Mannequin.
// Lets players swap live between separately saved FULL RIG (8-slot) and RADIAL (Frag + Ammo Pouch)
// profiles, reset the active profile, or save & exit via laser pointer + Trigger or direct finger poke.
// Zero per-frame ScriptedTexture churn: redraws ONLY when hover/profile/active-slot state changes!
class KFVRRigEditPanel extends KFVRStatusDisplay;

var int HoverBtn, LastHoverBtn;
var bool bTrigArmed, bTrigPrev, bPokeLatch;
var KFVRHoloFrame PointerBeam, PointerDot;
var ConstantColor BeamCol, DotCol;
var FinalBlend BeamMat;
var Sound ClickSnd;

static function int ButtonAtUV(float U, float V)
{
    local float Py;
    if (U < 0.05 || U > 0.95) return -1;
    Py = V * 512.0;
    if (Py >= 174.0 && Py <= 264.0) return 0; // SWAP PROFILE (FULL RIG <-> RADIAL)
    if (Py >= 282.0 && Py <= 362.0) return 1; // RESET ACTIVE PROFILE
    if (Py >= 380.0 && Py <= 472.0) return 2; // SAVE + EXIT
    return -1;
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(512, 512);
    SetDrawScale3D(vect(1.0, 1.0, 2.0));
    ClickSnd = Sound(DynamicLoadObject("KF_MenuSnd.msfxMouseClick", class'Sound', True));
    BeamCol = new(None) class'ConstantColor';
    BeamCol.Color = MakeColor(68, 206, 255);
    BeamMat = new(None) class'FinalBlend';
    BeamMat.Material = BeamCol;
    BeamMat.FrameBufferBlending = FB_Translucent;
    BeamMat.ZTest = True;
    BeamMat.ZWrite = False;
    BeamMat.TwoSided = True;
    PointerBeam = Spawn(class'KFVRHoloFrame', self);
    if (PointerBeam != None)
    {
        PointerBeam.bUnlit = True;
        PointerBeam.Skins[0] = BeamMat;
        PointerBeam.bHidden = True;
    }
    DotCol = new(None) class'ConstantColor';
    DotCol.Color = MakeColor(255, 224, 118);
    PointerDot = Spawn(class'KFVRHoloFrame', self);
    if (PointerDot != None)
    {
        PointerDot.SetStaticMesh(StaticMesh'KFVRZoneSphere');
        PointerDot.bUnlit = True;
        PointerDot.Skins[0] = DotCol;
        PointerDot.bHidden = True;
    }
    HoverBtn = -1; LastHoverBtn = -1;
    bHidden = True;
    return True;
}

function HidePanel()
{
    bHidden = True;
    HoverBtn = -1; LastHoverBtn = -1;
    bPokeLatch = False; bTrigArmed = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;
}

function ExecuteButton(int Btn)
{
    if (Rig == None) return;
    if (Btn == 0)
    {
        Rig.SwapRigEditProfile();
    }
    else if (Btn == 1)
    {
        Rig.ResetHolsterPositions(True);
        if (Rig.ActiveRigProfile() == 1)
            Rig.ShowRigToast("RADIAL PROFILE RESET", "Frag + Ammo Pouch restored to defaults", "Full Rig profile untouched", 2.4);
        else
            Rig.ShowRigToast("FULL RIG PROFILE RESET", "All 8 Full Rig holsters restored to defaults", "Radial profile untouched", 2.4);
        if (ClickSnd != None && Rig.PC != None && Rig.PC.Pawn != None)
            Rig.PC.Pawn.PlaySound(ClickSnd, SLOT_Interact, 0.85, , 80.0);
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.28, 20);
        else Rig.PulseRight(0.28, 20);
    }
    else if (Btn == 2)
    {
        HidePanel();
        Rig.ToggleRigEditMode();
        return;
    }
    PreviousText = "";
}

function UpdateControlPanel(vector MannequinHead, rotator ViewRot, float Units, bool bSlotGrabbed)
{
    local vector VFwd, VRight, VUp, PPos, PFront, PRight, PUp, Origin, Ray, Hit, FingerPos;
    local vector BeamFwd, BeamUp, BeamNormal, BeamScale, ToEye;
    local float Den, T, U, V, PanelW, PanelH, D, BestD;
    local bool bDown, bPoked;
    local int PokeHit, Cand;
    local string Key;

    if (Rig == None || Surface == None || Units < 1.0) { HidePanel(); return; }

    ViewRot.Pitch = 0; ViewRot.Roll = 0;
    GetAxes(ViewRot, VFwd, VRight, VUp);
    // Position cleanly to the right of the mannequin's outstretched T-pose hand (zero overlap!)
    PPos = MannequinHead + VRight * (0.98 * Units) - VFwd * (0.14 * Units) - VUp * (0.24 * Units);
    PFront = Normal(-VFwd * 0.88 - VRight * 0.46);
    PRight = Normal(-VRight - PFront * ((-VRight) dot PFront));
    PUp = Normal(PFront cross PRight);

    SetLocation(PPos);
    SetRotation(OrthoRotation(PFront, PRight, PUp));
    SetDrawScale(Units * 0.44 / 100.0);
    SetDrawScale3D(vect(1.0, 1.0, 2.0));
    bHidden = False;

    PanelW = 0.44 * Units;
    PanelH = 0.44 * Units;
    HoverBtn = -1;
    PokeHit = -1;
    bPoked = False;
    BestD = 0.08 * Units;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;

    // Skip panel hits while actively dragging a holster node on the mannequin!
    if (!bSlotGrabbed)
    {
        if ((Rig.Tracking.Flags & 2) != 0)
        {
            FingerPos = Rig.Tracking.RightPosition + vector(Rig.Tracking.RightRotation) * (0.06 * Units);
            D = Abs((FingerPos - PPos) dot PFront);
            if (D < BestD)
            {
                U = 0.5 - ((FingerPos - PPos) dot PRight) / PanelW;
                V = 0.5 - ((FingerPos - PPos) dot PUp) / PanelH;
                Cand = ButtonAtUV(U, V);
                if (Cand >= 0) { BestD = D; PokeHit = Cand; }
            }
        }
        if ((Rig.Tracking.Flags & 1) != 0)
        {
            FingerPos = Rig.Tracking.LeftPosition + vector(Rig.Tracking.LeftRotation) * (0.06 * Units);
            D = Abs((FingerPos - PPos) dot PFront);
            if (D < BestD)
            {
                U = 0.5 - ((FingerPos - PPos) dot PRight) / PanelW;
                V = 0.5 - ((FingerPos - PPos) dot PUp) / PanelH;
                Cand = ButtonAtUV(U, V);
                if (Cand >= 0) { BestD = D; PokeHit = Cand; }
            }
        }
        if (PokeHit >= 0)
        {
            HoverBtn = PokeHit;
            if (BestD < 0.045 * Units) bPoked = True;
        }
        else bPokeLatch = False;

        if (HoverBtn < 0 && Rig.DominantTracked())
        {
            Origin = Rig.DominantHandPosition();
            Ray = vector(Rig.DominantHandRotation());
            Den = Ray dot PFront;
            if (Den < -0.02)
            {
                T = ((PPos - Origin) dot PFront) / Den;
                if (T > 0.0 && T < 3.2 * Units)
                {
                    Hit = Origin + Ray * T;
                    U = 0.5 - ((Hit - PPos) dot PRight) / PanelW;
                    V = 0.5 - ((Hit - PPos) dot PUp) / PanelH;
                    if (U >= 0.0 && U <= 1.0 && V >= 0.0 && V <= 1.0)
                    {
                        HoverBtn = ButtonAtUV(U, V);
                        if (PointerBeam != None && !PointerBeam.bDeleteMe && T > 1.0)
                        {
                            BeamFwd = Normal(Hit - Origin);
                            ToEye = Normal(Rig.Tracking.HeadPosition - (Origin + Hit) * 0.5);
                            BeamUp = Normal(ToEye cross BeamFwd);
                            if (VSize(BeamUp) < 0.1) BeamUp = PUp;
                            BeamNormal = Normal(BeamFwd cross BeamUp);
                            PointerBeam.SetLocation((Origin + Hit) * 0.5);
                            PointerBeam.SetRotation(OrthoRotation(BeamNormal, BeamFwd, BeamUp));
                            PointerBeam.SetDrawScale(1.0);
                            BeamScale.X = 0.0025; BeamScale.Y = T / 100.0; BeamScale.Z = (0.004 * Units) / 50.0;
                            PointerBeam.SetDrawScale3D(BeamScale);
                            PointerBeam.bHidden = False;
                        }
                        if (PointerDot != None && !PointerDot.bDeleteMe)
                        {
                            PointerDot.SetLocation(Hit + PFront * (0.005 * Units));
                            PointerDot.SetRotation(Rotation);
                            PointerDot.SetDrawScale(Units * 0.009 / 100.0);
                            PointerDot.SetDrawScale3D(vect(0.35, 1.0, 1.0));
                            PointerDot.bHidden = False;
                        }
                    }
                }
            }
        }
    }
    else bPokeLatch = False;

    if (HoverBtn != LastHoverBtn && HoverBtn >= 0)
    {
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.11, 9);
        else Rig.PulseRight(0.11, 9);
    }
    LastHoverBtn = HoverBtn;

    Key = Rig.ActiveRigProfile() $ "|" $ Rig.bCfgRigDisabled $ "|" $ Rig.RigEditActiveSlot $ "|" $ Rig.RigEditActiveRadiusCm $ "|" $ HoverBtn;
    if (Key != PreviousText) { PreviousText = Key; Surface.Revision++; TextureUpdates++; }

    if (bPoked && !bPokeLatch)
    {
        bPokeLatch = True;
        ExecuteButton(PokeHit);
        return;
    }

    bDown = Rig.DominantTrigger() > 0.75;
    if (!bDown) bTrigArmed = True;
    if (bTrigArmed && bDown && !bTrigPrev && HoverBtn >= 0)
    {
        bTrigArmed = False;
        ExecuteButton(HoverBtn);
    }
    bTrigPrev = bDown;
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color BorderRed, GoldCol, Fill, Edge, Ink, SubInk;
    local int Prof;
    local string ProfName, ProfDesc, SlotLine;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    BorderRed = MakeColor(148, 24, 28);
    GoldCol = MakeColor(255, 214, 110);
    Prof = 0;
    if (Rig != None) Prof = Rig.ActiveRigProfile();

    DrawClassicKFPanel(Tex, 512, 512, 154);
    DrawFittedText(Tex, 22, 14, 468, 24, "KILLING FLOOR 1  //  3D RIG EDITOR", TinyFont, MakeColor(196, 152, 152));
    if (Prof == 1)
    {
        ProfName = "RADIAL PROFILE";
        ProfDesc = "WHEEL-ONLY MODE (FRAG + POUCH)";
        DrawFittedText(Tex, 22, 42, 468, 44, "RADIAL RIG PROFILE", TitleFont, MakeColor(255, 192, 68));
    }
    else
    {
        ProfName = "FULL RIG PROFILE";
        ProfDesc = "ALL 8 BODY HOLSTER SLOTS";
        DrawFittedText(Tex, 22, 42, 468, 44, "FULL RIG PROFILE", TitleFont, MakeColor(82, 224, 255));
    }

    if (Rig != None && Rig.RigEditActiveSlot >= 0)
        SlotLine = "SLOT: " $ Rig.SlotDisplayName(Rig.RigEditActiveSlot) $ "  (" $ Rig.RigEditActiveRadiusCm $ " cm)";
    else
        SlotLine = "GRIP: MOVE  |  STICK L/R: SPIN  |  U/D: SIZE";
    DrawFittedText(Tex, 22, 94, 468, 28, SlotLine, SmallFont, GoldCol);
    if (Rig != None && ((Prof == 1) == Rig.bCfgRigDisabled))
        DrawFittedText(Tex, 22, 124, 468, 24, "ACTIVE IN GAMEPLAY  (SEPARATELY SAVED)", TinyFont, MakeColor(112, 232, 156));
    else
        DrawFittedText(Tex, 22, 124, 468, 24, "SEPARATELY SAVED  (SWAPS WITH RIG MODE)", TinyFont, MakeColor(186, 192, 204));

    // Button 0: Swap Profile (Full Rig <-> Radial)
    Fill = MakeColor(18, 42, 54); Edge = MakeColor(62, 198, 244); Ink = MakeColor(235, 250, 255); SubInk = GoldCol;
    if (Prof == 1) { Fill = MakeColor(54, 34, 14); Edge = MakeColor(246, 174, 58); Ink = MakeColor(255, 244, 220); }
    if (HoverBtn == 0) { Fill = MakeColor(148, 24, 28); Edge = GoldCol; Ink = MakeColor(255, 255, 255); SubInk = MakeColor(255, 242, 176); }
    Tex.DrawTile(24, 174, 464, 90, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(27, 177, 458, 84, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 36, 182, 440, 42, "PROFILE: " $ ProfName $ "  <>", KFBodyFont, Ink, True);
    DrawFittedText(Tex, 36, 226, 440, 28, ProfDesc $ "  (OR TAP A)", TinyFont, SubInk, True);

    // Button 1: Reset Active Profile
    Fill = MakeColor(24, 16, 18); Edge = BorderRed; Ink = MakeColor(236, 226, 226);
    if (HoverBtn == 1) { Fill = MakeColor(156, 26, 30); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(24, 282, 464, 80, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(27, 285, 458, 74, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 36, 290, 440, 64, "RESET THIS PROFILE", KFBodyFont, Ink, True);

    // Button 2: Done (Save + Exit)
    Fill = MakeColor(18, 62, 36); Edge = MakeColor(62, 218, 132); Ink = MakeColor(240, 255, 244);
    if (HoverBtn == 2) { Fill = MakeColor(32, 144, 84); Edge = GoldCol; Ink = MakeColor(255, 255, 255); }
    Tex.DrawTile(24, 380, 464, 92, 0, 0, 1, 1, White, Edge);
    Tex.DrawTile(27, 383, 458, 86, 0, 0, 1, 1, White, Fill);
    DrawFittedText(Tex, 36, 390, 440, 44, "DONE  (SAVE + EXIT)", TitleFont, Ink, True);
    DrawFittedText(Tex, 36, 436, 440, 26, "OR PRESS B TO FINISH", TinyFont, MakeColor(192, 245, 212), True);
}

simulated function Destroyed()
{
    HidePanel();
    if (PointerBeam != None) { PointerBeam.Skins[0] = None; PointerBeam.Destroy(); PointerBeam = None; }
    if (PointerDot != None) { PointerDot.Skins[0] = None; PointerDot.Destroy(); PointerDot = None; }
    if (BeamMat != None) { BeamMat.Material = None; BeamMat = None; }
    BeamCol = None; DotCol = None;
    Super.Destroyed();
}
