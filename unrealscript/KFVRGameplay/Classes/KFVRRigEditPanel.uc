// Compact floating 3D Control Board displayed beside the 3D Rig Editor Mannequin.
// Lets players swap live between separately saved FULL RIG (8-slot) and RADIAL (Frag + Ammo Pouch)
// profiles, adjust live gameplay Rig Slot Visibility Opacity (0%..100%), reset the active profile,
// or save & exit via laser pointer + Trigger or direct finger poke.
// Zero per-frame ScriptedTexture churn: redraws ONLY when hover/profile/opacity/active-slot state changes!
class KFVRRigEditPanel extends KFVRStatusDisplay;

var int HoverBtn, LastHoverBtn;
var float HoverU;
var bool bTrigArmed, bTrigPrev, bPokeLatch, bPermanentHubMode, bLaserHoverPanel;
var KFVRHoloFrame PointerBeam, PointerDot;
var ConstantColor BeamCol, DotCol;
var FinalBlend BeamMat;
var Sound ClickSnd;

static function int ButtonAtUV(float U, float V)
{
    local float Py;
    if (U < 0.05 || U > 0.95) return -1;
    Py = V * 512.0;
    if (Py >= 146.0 && Py <= 222.0) return 0; // SWAP PROFILE (FULL RIG <-> RADIAL)
    if (Py >= 232.0 && Py <= 316.0) return 3; // LIVE SLOT VISIBILITY OPACITY SLIDER (0%..100%)
    if (Py >= 326.0 && Py <= 394.0) return 1; // RESET ACTIVE PROFILE
    if (Py >= 404.0 && Py <= 488.0) return 2; // SAVE + EXIT
    return -1;
}

// Compute new opacity percentage (0..100, snapped to 10% increments) from horizontal U on the slider bar.
static function int OpacityFromSliderU(float U, int CurPct)
{
    local float Norm;
    local int Pct;
    if (U < 0.21) return Clamp(CurPct - 10, 0, 100);
    if (U > 0.79) return Clamp(CurPct + 10, 0, 100);
    Norm = FClamp((U - 0.22) / 0.56, 0.0, 1.0);
    Pct = int((Norm * 10.0) + 0.5) * 10;
    return Clamp(Pct, 0, 100);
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
    HoverBtn = -1; LastHoverBtn = -1; HoverU = 0.5;
    bHidden = True;
    return True;
}

function HidePanel()
{
    bHidden = True;
    bLaserHoverPanel = False;
    HoverBtn = -1; LastHoverBtn = -1;
    bPokeLatch = False; bTrigArmed = False;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;
}

function ExecuteButton(int Btn, optional float ClickU)
{
    local int NewOp;
    if (Rig == None) return;
    if (Btn == 0)
    {
        Rig.SwapRigEditProfile();
    }
    else if (Btn == 3)
    {
        NewOp = OpacityFromSliderU(ClickU, Rig.CfgRigSlotOpacity);
        Rig.SetRigSlotOpacity(NewOp);
        if (NewOp <= 0)
            Rig.ShowRigToast("LIVE RIG SLOTS: HIDDEN (0%)", "Holster bubbles hidden during gameplay", "Slide up anytime to make slots visible", 2.0);
        else
            Rig.ShowRigToast("LIVE RIG SLOTS: " $ NewOp $ "% OPACITY", "Holster points visible on your body during gameplay", "Saved to KFVRUser.ini", 2.0);
        if (ClickSnd != None && Rig.PC != None && Rig.PC.Pawn != None)
            Rig.PC.Pawn.PlaySound(ClickSnd, SLOT_Interact, 0.80, , 80.0);
        if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.20, 14);
        else Rig.PulseRight(0.20, 14);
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
        if (bPermanentHubMode)
        {
            Rig.FlushHolsterConfig();
            Rig.SaveConfig();
            Rig.ShowRigToast("LOCAL RIG PROFILE SAVED", "Saved strictly to your own local config", "Other co-op players are unaffected", 2.4);
            if (ClickSnd != None && Rig.PC != None && Rig.PC.Pawn != None)
                Rig.PC.Pawn.PlaySound(ClickSnd, SLOT_Interact, 0.85, , 80.0);
            if (Rig.bCfgLeftHanded) Rig.PulseLeft(0.28, 20);
            else Rig.PulseRight(0.28, 20);
        }
        else
        {
            HidePanel();
            Rig.ToggleRigEditMode();
            return;
        }
    }
    PreviousText = "";
}

function UpdateControlPanel(vector MannequinHead, rotator ViewRot, float Units, bool bSlotGrabbed, optional bool bPermanentHub, optional bool bAllowInput)
{
    local vector VFwd, VRight, VUp, PPos, PFront, PRight, PUp, Origin, Ray, Hit, FingerPos;
    local vector BeamFwd, BeamUp, BeamNormal, BeamScale, ToEye;
    local float Den, T, U, V, PanelW, PanelH, D, BestD, PokeU;
    local bool bDown, bPoked, bCanInteract;
    local int PokeHit, Cand;
    local string Key;

    if (Rig == None || Surface == None || Units < 1.0) { HidePanel(); return; }
    bPermanentHubMode = bPermanentHub;
    bCanInteract = (!bPermanentHub || bAllowInput);

    ViewRot.Pitch = 0; ViewRot.Roll = 0;
    GetAxes(ViewRot, VFwd, VRight, VUp);
    // Position cleanly to the right of the mannequin's outstretched T-pose hand (zero overlap!)
    PPos = MannequinHead + VRight * (0.98 * Units) - VFwd * (0.14 * Units) - VUp * (0.24 * Units);
    PFront = Normal(-VFwd * 0.88 - VRight * 0.46);
    PRight = Normal(-VRight - PFront * ((-VRight) dot PFront));
    PUp = Normal(PFront cross PRight);

    SetLocation(PPos);
    SetRotation(OrthoRotation(PFront, PRight, PUp));
    SetDrawScale(Units * 0.46 / 100.0);
    SetDrawScale3D(vect(1.0, 1.0, 2.0));
    bHidden = False;

    PanelW = 0.46 * Units;
    PanelH = 0.46 * Units;
    HoverBtn = -1;
    bLaserHoverPanel = False;
    PokeHit = -1;
    PokeU = 0.5;
    bPoked = False;
    BestD = 0.08 * Units;
    if (PointerBeam != None) PointerBeam.bHidden = True;
    if (PointerDot != None) PointerDot.bHidden = True;

    // Skip panel hits while actively dragging a holster node on the mannequin or out of alcove range!
    if (bCanInteract && !bSlotGrabbed)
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
                if (Cand >= 0) { BestD = D; PokeHit = Cand; PokeU = U; }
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
                if (Cand >= 0) { BestD = D; PokeHit = Cand; PokeU = U; }
            }
        }
        if (PokeHit >= 0)
        {
            HoverBtn = PokeHit;
            HoverU = PokeU;
            bLaserHoverPanel = True;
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
                        bLaserHoverPanel = True;
                        HoverBtn = ButtonAtUV(U, V);
                        HoverU = U;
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

    Key = bPermanentHubMode $ "|" $ Rig.ActiveRigProfile() $ "|" $ Rig.bCfgRigDisabled $ "|" $ Rig.CfgRigSlotOpacity $ "|" $ Rig.RigEditActiveSlot $ "|" $ Rig.RigEditActiveRadiusCm $ "|" $ HoverBtn;
    if (Key != PreviousText) { PreviousText = Key; Surface.Revision++; TextureUpdates++; }

    if (!bCanInteract) { bTrigArmed = False; bTrigPrev = False; return; }

    if (bPoked && !bPokeLatch)
    {
        bPokeLatch = True;
        ExecuteButton(PokeHit, PokeU);
        return;
    }

    bDown = Rig.DominantTrigger() > 0.75;
    if (!bDown) bTrigArmed = True;
    if (bTrigArmed && bDown && !bTrigPrev && HoverBtn >= 0)
    {
        bTrigArmed = False;
        ExecuteButton(HoverBtn, HoverU);
    }
    bTrigPrev = bDown;
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Crimson, AmberInk, Parchment, MutedInk, ReadyInk, Ink, SubInk, BarFill;
    local int Prof, OpPct, TrackX, TrackW, FillW, ThumbX;
    local string ProfName, ProfDesc, SlotLine, OpLabel;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    Crimson   = MakeColor(208, 46, 40);
    AmberInk  = MakeColor(232, 198, 128);
    Parchment = MakeColor(208, 208, 190);
    MutedInk  = MakeColor(148, 146, 138);
    ReadyInk  = MakeColor(168, 218, 154);
    Prof = 0; OpPct = 0;
    if (Rig != None)
    {
        Prof = Rig.ActiveRigProfile();
        OpPct = Clamp(Rig.CfgRigSlotOpacity, 0, 100);
    }

    DrawClassicKFPanel(Tex, 512, 512, 134);
    DrawFittedText(Tex, 22, 10, 468, 22, "KILLING FLOOR  //  3D RIG EDITOR", SmallFont, MutedInk);
    if (Prof == 1)
    {
        ProfName = "RADIAL PROFILE";
        ProfDesc = "WHEEL-ONLY MODE (FRAG + POUCH)";
        DrawFittedText(Tex, 22, 34, 468, 44, "RADIAL RIG PROFILE", KFSubFont, AmberInk);
    }
    else
    {
        ProfName = "FULL RIG PROFILE";
        ProfDesc = "ALL 8 BODY HOLSTER SLOTS";
        DrawFittedText(Tex, 22, 34, 468, 44, "FULL RIG PROFILE", KFSubFont, Crimson);
    }

    if (Rig != None && Rig.RigEditActiveSlot >= 0)
        SlotLine = "SLOT: " $ Rig.SlotDisplayName(Rig.RigEditActiveSlot) $ "  (" $ Rig.RigEditActiveRadiusCm $ " cm)";
    else
        SlotLine = "GRIP: MOVE  |  STICK L/R: SPIN  |  U/D: SIZE";
    DrawFittedText(Tex, 22, 82, 468, 24, SlotLine, SmallFont, AmberInk);
    if (Rig != None && ((Prof == 1) == Rig.bCfgRigDisabled))
        DrawFittedText(Tex, 22, 108, 468, 22, "ACTIVE IN GAMEPLAY  (SEPARATELY SAVED)", TinyFont, ReadyInk);
    else
        DrawFittedText(Tex, 22, 108, 468, 22, "SEPARATELY SAVED  (SWAPS WITH RIG MODE)", TinyFont, MutedInk);

    // Button 0: Swap Profile (Full Rig <-> Radial)
    Ink = Parchment; SubInk = AmberInk;
    if (HoverBtn == 0) { Ink = MakeColor(255, 255, 255); SubInk = AmberInk; }
    DrawKFButton(Tex, 24, 146, 464, 76, HoverBtn == 0, False, False, byte(Prof == 1) * 2);
    DrawFittedText(Tex, 34, 152, 444, 36, "PROFILE: " $ ProfName $ "  <>", KFBodyFont, Ink, True);
    DrawFittedText(Tex, 34, 190, 444, 24, ProfDesc $ "  (OR TAP A)", SmallFont, SubInk, True);

    // Button 3: Interactive Live Holster Slot Opacity Slider (0%..100%)
    Ink = Parchment;
    BarFill = AmberInk;
    if (OpPct == 0) BarFill = MutedInk;
    if (HoverBtn == 3) { Ink = MakeColor(255, 255, 255); BarFill = Crimson; }
    DrawKFSectionBox(Tex, 24, 232, 464, 84, 0, HoverBtn == 3);
    if (OpPct <= 0) OpLabel = "RIG SLOT OPACITY: OFF (0%)";
    else OpLabel = "RIG SLOT OPACITY: " $ OpPct $ "%";
    DrawFittedText(Tex, 34, 239, 444, 30, OpLabel, SmallFont, Ink, True);

    // [-] cap | horizontal progress slider bar | [+] cap
    DrawKFButton(Tex, 38, 274, 58, 30, HoverBtn == 3);
    DrawFittedText(Tex, 40, 274, 54, 28, "-", KFBodyFont, Ink, True);

    DrawKFButton(Tex, 416, 274, 58, 30, HoverBtn == 3);
    DrawFittedText(Tex, 418, 274, 54, 28, "+", KFBodyFont, Ink, True);

    TrackX = 112; TrackW = 288;
    FillW = (TrackW * OpPct) / 100;
    ThumbX = TrackX + FillW - 6;
    Tex.DrawTile(TrackX, 282, TrackW, 14, 0, 0, 1, 1, White, MakeColor(36, 34, 34));
    if (FillW > 0) Tex.DrawTile(TrackX, 282, FillW, 14, 0, 0, 1, 1, White, BarFill);
    Tex.DrawTile(Clamp(ThumbX, TrackX, TrackX + TrackW - 12), 275, 12, 28, 0, 0, 1, 1, White, Parchment);

    // Button 1: Reset Active Profile
    Ink = Parchment;
    if (HoverBtn == 1) Ink = MakeColor(255, 255, 255);
    DrawKFButton(Tex, 24, 326, 464, 68, HoverBtn == 1, False, False, 3);
    DrawFittedText(Tex, 36, 333, 440, 54, "RESET THIS PROFILE", KFBodyFont, Ink, True);

    // Button 2: Done (Save + Exit) or Save Local Profile (permanent Church Hub alcove)
    Ink = ReadyInk;
    if (HoverBtn == 2) Ink = MakeColor(255, 255, 255);
    DrawKFButton(Tex, 24, 404, 464, 84, HoverBtn == 2, False, False, 1);
    if (bPermanentHubMode)
    {
        DrawFittedText(Tex, 36, 412, 440, 42, "SAVE LOCAL PROFILE", KFSubFont, Ink, True);
        DrawFittedText(Tex, 36, 456, 440, 24, "SAVES ONLY YOUR OWN RIG FILE", SmallFont, Parchment, True);
    }
    else
    {
        DrawFittedText(Tex, 36, 412, 440, 42, "DONE  (SAVE + EXIT)", KFSubFont, Ink, True);
        DrawFittedText(Tex, 36, 456, 440, 24, "OR PRESS B TO FINISH", SmallFont, Parchment, True);
    }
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
