// Lightweight 3D volumetric dust-mote emitter used by KFVRVisualPolish to replace
// flat razor-thin 2D light-shaft / godray planes (e.g. Church windows in KF-WestLondon)
// with genuine stereo-depth atmosphere in VR.
class KFVRAtmosphereMotes extends Emitter;

function PostBeginPlay()
{
    local Texture GlowTex;
    Super.PostBeginPlay();
    GlowTex = Texture(DynamicLoadObject("Effects_Tex.BulletHits.glowfinal", class'Texture', True));
    if (GlowTex == None)
        GlowTex = Texture(DynamicLoadObject("Effects_Tex.Smoke.Sparks", class'Texture', True));
    if (GlowTex != None && Emitters.Length > 0 && Emitters[0] != None)
        Emitters[0].Texture = GlowTex;
}

function ConfigureVolume(vector BoxExtent, color MoteTint)
{
    local SpriteEmitter SE;
    local float ExX, ExY, ExZ;
    if (Emitters.Length <= 0) return;
    SE = SpriteEmitter(Emitters[0]);
    if (SE == None) return;

    ExX = FClamp(BoxExtent.X, 24.0, 110.0);
    ExY = FClamp(BoxExtent.Y, 24.0, 110.0);
    ExZ = FClamp(BoxExtent.Z, 24.0, 95.0);

    SE.StartLocationRange.X.Min = -ExX;
    SE.StartLocationRange.X.Max =  ExX;
    SE.StartLocationRange.Y.Min = -ExY;
    SE.StartLocationRange.Y.Max =  ExY;
    SE.StartLocationRange.Z.Min = -ExZ;
    SE.StartLocationRange.Z.Max =  ExZ;

    if (SE.ColorScale.Length >= 3)
    {
        SE.ColorScale[1].Color = MoteTint;
        SE.ColorScale[2].Color = MoteTint;
    }
}

defaultproperties
{
    Begin Object Class=SpriteEmitter Name=VRDustMotes
        UseColorScale=True
        FadeOut=True
        FadeIn=True
        FadeInEndTime=0.220000
        FadeOutStartTime=0.680000
        UniformSize=True
        RespawnDeadParticles=True
        AutomaticInitialSpawning=True
        SpinParticles=False
        AlphaTest=False
        ZTest=True
        ZWrite=False
        MaxParticles=12
        Name="VRDustMotes"
        StartLocationShape=PTLS_Box
        StartLocationRange=(X=(Min=-68.000000,Max=68.000000),Y=(Min=-68.000000,Max=68.000000),Z=(Min=-52.000000,Max=52.000000))
        StartSizeRange=(X=(Min=1.250000,Max=2.650000),Y=(Min=1.250000,Max=2.650000),Z=(Min=1.250000,Max=2.650000))
        StartVelocityRange=(X=(Min=-3.500000,Max=3.500000),Y=(Min=-3.500000,Max=3.500000),Z=(Min=-2.200000,Max=3.200000))
        LifetimeRange=(Min=5.000000,Max=9.000000)
        DrawStyle=PTDS_Translucent
        Opacity=0.520000
        ColorScale(0)=(RelativeTime=0.000000,Color=(B=0,G=0,R=0,A=0))
        ColorScale(1)=(RelativeTime=0.250000,Color=(B=188,G=166,R=142,A=165))
        ColorScale(2)=(RelativeTime=0.720000,Color=(B=188,G=166,R=142,A=155))
        ColorScale(3)=(RelativeTime=1.000000,Color=(B=0,G=0,R=0,A=0))
        WarmupTicksPerSecond=2.000000
        RelativeWarmupTime=1.000000
        SecondsBeforeInactive=0.000000
    End Object
    Emitters(0)=SpriteEmitter'VRDustMotes'

    RemoteRole=ROLE_None
    bNoDelete=False
    bStatic=False
    AutoDestroy=False
    bUnlit=True
    bNotOnDedServer=True
}
