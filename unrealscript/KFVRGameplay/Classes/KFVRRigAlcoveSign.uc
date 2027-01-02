// Overhead yaw-billboard label floating above the permanent 3D Rig Editor alcove
// in the West London Church Hub so players can spot it immediately from anywhere in the lobby.
// Zero per-frame ScriptedTexture churn: draws once when initialized.
class KFVRRigAlcoveSign extends KFVRStatusDisplay;

var bool bRenderedOnce;

static function vector ChurchAlcoveSignLocation()
{
    // Floats cleanly above the 1:1 player-height dummy head (Z=-3739.5 + 30.2 = -3709.3),
    // well below the stained-glass Bay 3 archway!
    return class'KFVRHolsterProps'.static.ChurchAlcoveMannequinHead() + vect(0.0, 0.0, 30.2);
}

simulated function bool Initialize(KFVRWeaponRig R)
{
    if (!Super.Initialize(R)) return False;
    Surface.SetSize(512, 128);
    SetDrawScale3D(vect(1.0, 1.0, 0.56));
    bRenderedOnce = False;
    bHidden = True;
    return True;
}

function HideSign()
{
    bHidden = True;
}

function UpdateBillboard(vector MannequinHead, vector ViewerHead, float Units)
{
    local vector SignPos, ToEye, Front, Right, Up;
    if (Surface == None || Units < 1.0) { HideSign(); return; }
    SignPos = MannequinHead + vect(0.0, 0.0, 1.0) * (0.52 * Units);
    ToEye = ViewerHead - SignPos;
    ToEye.Z = 0.0;
    if (VSize(ToEye) < 1.0) Front = vect(0.0, 1.0, 0.0);
    else Front = Normal(ToEye);
    Up = vect(0.0, 0.0, 1.0);
    Right = Normal(Up cross Front);
    SetLocation(SignPos);
    SetRotation(OrthoRotation(Front, Right, Up));
    SetDrawScale(Units * 0.96 / 100.0);
    SetDrawScale3D(vect(1.0, 1.0, 0.56));
    bHidden = False;
    if (!bRenderedOnce)
    {
        bRenderedOnce = True;
        Surface.Revision++;
        TextureUpdates++;
    }
}

simulated event RenderTexture(ScriptedTexture Tex)
{
    local color Crimson, Parchment;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    Crimson   = MakeColor(208, 46, 40);
    Parchment = MakeColor(208, 208, 190);

    DrawClassicKFPanel(Tex, 512, 128, 0);
    DrawFittedText(Tex, 18, 16, 476, 56, "3D RIG EDITOR", KFTitleFont, Crimson, True);
    DrawFittedText(Tex, 18, 72, 476, 36, "CUSTOMIZE BODY HOLSTERS  &  GRAB ZONES", SmallFont, Parchment, True);
}

defaultproperties
{
    ScaleGlow=1.35
}
