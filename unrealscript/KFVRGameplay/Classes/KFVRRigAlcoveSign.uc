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
    local color BorderRed, GoldCol, FillBg;
    if (Tex != Surface || White == None || TextFont == None) return;
    RenderCalls++;

    BorderRed = MakeColor(224, 38, 42);
    GoldCol = MakeColor(255, 218, 108);
    FillBg = MakeColor(22, 14, 16);

    Tex.DrawTile(0, 0, 512, 128, 0, 0, 1, 1, White, BorderRed);
    Tex.DrawTile(5, 5, 502, 118, 0, 0, 1, 1, White, FillBg);
    Tex.DrawTile(10, 10, 492, 3, 0, 0, 1, 1, White, GoldCol);
    Tex.DrawTile(10, 115, 492, 3, 0, 0, 1, 1, White, GoldCol);
    // Corner brackets
    Tex.DrawTile(10, 10, 26, 4, 0, 0, 1, 1, White, GoldCol);
    Tex.DrawTile(10, 10, 4, 24, 0, 0, 1, 1, White, GoldCol);
    Tex.DrawTile(476, 10, 26, 4, 0, 0, 1, 1, White, GoldCol);
    Tex.DrawTile(498, 10, 4, 24, 0, 0, 1, 1, White, GoldCol);

    DrawFittedText(Tex, 18, 16, 476, 56, "3D RIG EDITOR", TitleFont, GoldCol, True);
    DrawFittedText(Tex, 18, 72, 476, 38, "CUSTOMIZE BODY HOLSTERS  &  GRAB ZONES", SmallFont, MakeColor(246, 242, 244), True);
}

defaultproperties
{
    ScaleGlow=1.35
}
