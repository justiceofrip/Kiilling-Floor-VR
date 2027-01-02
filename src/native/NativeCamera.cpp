#include "NativeCamera.h"
#include "NativeWeaponRig.h"
#include "kfvr/math/HoloCollimation.h"
#include <Windows.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>

namespace kfvr::native {
namespace {
using Constructor=void(__thiscall*)(void*,void*,void*,void*,math::Vec3,ue2::Rotator,float);
using Destructor=void(__thiscall*)(void*);
using Renderer=void(__thiscall*)(void*,void*);
Constructor construct=nullptr;
Destructor destroy=nullptr;
Renderer render=nullptr;

// Cached last living eye position so VR death cameras stay cleanly elevated above
// the player's fallen ragdoll instead of dropping inside their clipping torso/head!
std::uint32_t gLastLivingLevel=0;
math::Vec3 gLastLivingEyePos{};
std::int32_t gLastLivingYaw=0;
bool gHasLastLivingEye=false;
double gStereoSirenPhaseSec=0.0;

// Verified Engine.dll offsets (KF1 build 1065):
// UViewport::SizeX (+0x94), UViewport::SizeY (+0x98), UViewport::Actor (+0x34)
// APlayerController::FovAngle (+0x36C), LastFogColor (+0x690), FogTransitionTimer (+0x6A0),
// LastZone (+0x6A4), CalcViewLocation (+0x9EC)
constexpr std::uint32_t kViewportActorOffset=0x34u;
constexpr std::uint32_t kViewportSizeXOffset=0x94u;
constexpr std::uint32_t kViewportSizeYOffset=0x98u;
constexpr std::uint32_t kPcFovAngleOffset=0x36cu;
constexpr std::uint32_t kPcLastFogColorOffset=0x690u;
constexpr std::uint32_t kPcFogTimerOffset=0x6a0u;
constexpr std::uint32_t kPcLastZoneOffset=0x6a4u;
constexpr std::uint32_t kPcCalcViewLocOffset=0x9ecu;

bool Read(std::uint32_t at,void* out,std::size_t bytes) noexcept {
    SIZE_T got=0;
    return at>=0x10000u&&ReadProcessMemory(GetCurrentProcess(),reinterpret_cast<const void*>(at),out,bytes,&got)&&got==bytes;
}
std::uint32_t U32(std::uint32_t at) noexcept {std::uint32_t v=0;Read(at,&v,4);return v;}
template<class T>T Field(const void* at,unsigned offset) noexcept {
    T result{};std::memcpy(&result,static_cast<const unsigned char*>(at)+offset,sizeof(result));return result;
}
bool FiniteVec3(const math::Vec3& v) noexcept {
    return std::isfinite(v.x)&&std::isfinite(v.y)&&std::isfinite(v.z);
}
float HorizontalFovDegrees(const math::FovTangents& fov,float fallback) noexcept {
    if(std::isfinite(fov.left)&&std::isfinite(fov.right)&&fov.right>fov.left){
        const double deg=(std::atan(double(fov.right))-std::atan(double(fov.left)))*(180.0/3.14159265358979323846);
        if(std::isfinite(deg)&&deg>=30.0&&deg<=160.0)return static_cast<float>(deg);
    }
    return fallback;
}

// Temporarily synchronizes UE2 Viewport dimensions and PlayerController stereo-shared
// FOV / CalcViewLocation during an eye render, then unconditionally restores them.
// Fixes:
// 1. FLevelSceneNode::Render stencil/portal/skybox quad bounds & FSkySceneNode pixelDx/Dy
//    using desktop 1024x768 instead of VR eye resolution.
// 2. RenderLevel GProjectionLODFactor / PC->LODFactor, FilterProjector cull distance,
//    and UShadowBitmapMaterial::Get shadow fade-out using desktop FOV instead of VR FOV.
// 3. FLevelSceneNode::Render PhysicsVolume distance-fog lookup using desktop Pawn+WalkBob
//    instead of the VR head position.
struct ScopedUe2StereoState {
    std::uint32_t viewport=0;
    std::uint32_t controller=0;
    std::int32_t origSizeX=0,origSizeY=0;
    float origFovAngle=0.f;
    math::Vec3 origCalcViewLoc{};
    bool restoredSize=false;
    bool restoredFov=false;
    bool restoredViewLoc=false;

    ScopedUe2StereoState(std::uint32_t vp,std::uint32_t expectedPc,unsigned width,unsigned height,
        float sharedStereoFovDeg,const math::Vec3& headWorldOrigin) noexcept : viewport(vp) {
        if(viewport>=0x10000u&&width>=1u&&width<=16384u&&height>=1u&&height<=16384u){
            if(Read(viewport+kViewportSizeXOffset,&origSizeX,4)&&Read(viewport+kViewportSizeYOffset,&origSizeY,4)&&
               origSizeX>=1&&origSizeX<=16384&&origSizeY>=1&&origSizeY<=16384){
                *reinterpret_cast<std::int32_t*>(viewport+kViewportSizeXOffset)=static_cast<std::int32_t>(width);
                *reinterpret_cast<std::int32_t*>(viewport+kViewportSizeYOffset)=static_cast<std::int32_t>(height);
                restoredSize=true;
            }
            const auto vpActor=U32(viewport+kViewportActorOffset);
            if(vpActor>=0x10000u&&vpActor==expectedPc){
                controller=vpActor;
                if(std::isfinite(sharedStereoFovDeg)&&sharedStereoFovDeg>=30.f&&sharedStereoFovDeg<=160.f&&
                   Read(controller+kPcFovAngleOffset,&origFovAngle,4)&&std::isfinite(origFovAngle)&&
                   origFovAngle>=10.f&&origFovAngle<=170.f){
                    *reinterpret_cast<float*>(controller+kPcFovAngleOffset)=sharedStereoFovDeg;
                    restoredFov=true;
                }
                if(FiniteVec3(headWorldOrigin)&&Read(controller+kPcCalcViewLocOffset,&origCalcViewLoc,12)&&
                   FiniteVec3(origCalcViewLoc)){
                    *reinterpret_cast<math::Vec3*>(controller+kPcCalcViewLocOffset)=headWorldOrigin;
                    restoredViewLoc=true;
                }
            }
        }
    }
    ~ScopedUe2StereoState() noexcept {
        if(restoredViewLoc)*reinterpret_cast<math::Vec3*>(controller+kPcCalcViewLocOffset)=origCalcViewLoc;
        if(restoredFov)*reinterpret_cast<float*>(controller+kPcFovAngleOffset)=origFovAngle;
        if(restoredSize){
            *reinterpret_cast<std::int32_t*>(viewport+kViewportSizeXOffset)=origSizeX;
            *reinterpret_cast<std::int32_t*>(viewport+kViewportSizeYOffset)=origSizeY;
        }
    }
};

// Projects the KFVRHoloSight reticle onto the weapon's physical optic glass plane
// independently for this specific eye (eye=0 left, eye=1 right), then restores
// the actor's Location/DrawScale/bHidden immediately after the eye render finishes.
struct ScopedHoloCollimation {
    std::uint32_t actor=0;
    std::uint32_t locOff=0,scaleOff=0,hiddenOff=0;
    math::Vec3 origLoc{};
    float origScale=1.f;
    std::uint32_t origHiddenWord=0;
    bool active=false;

    ScopedHoloCollimation(const Ue2Reflection& refl,const ActiveWorld& world,const math::Vec3& eyeOrigin) noexcept {
        if(!refl.IsWorldAlive(world)||!world.rig)return;
        const auto& o=refl.Offsets();
        if(!o.rigReady||!o.rigHoloSight||!o.rigHoloData||!o.actorLocation||!o.actorDrawScale||!o.actorHidden)return;
        const std::uint32_t holo=U32(world.rig+o.rigHoloSight);
        if(holo<0x10000u||U32(holo+o.actorLevel)!=world.level)return;
        if(o.actorDeleteMe&&(U32(holo+o.actorDeleteMe.offset)&o.actorDeleteMe.mask)!=0)return;

        math::HoloPacket pkt{};
        if(!Read(world.rig+o.rigHoloData,&pkt,sizeof(pkt))||!pkt.active)return;
        if(!Read(holo+o.actorLocation,&origLoc,12)||!Read(holo+o.actorDrawScale,&origScale,4)||
           !Read(holo+o.actorHidden.offset,&origHiddenWord,4))return;

        actor=holo;
        locOff=o.actorLocation;
        scaleOff=o.actorDrawScale;
        hiddenOff=o.actorHidden.offset;
        active=true;

        const auto sol=math::SolveHoloCollimation(eyeOrigin,pkt);
        if(sol.visible){
            *reinterpret_cast<math::Vec3*>(actor+locOff)=sol.position;
            *reinterpret_cast<float*>(actor+scaleOff)=sol.drawScale;
            *reinterpret_cast<std::uint32_t*>(actor+hiddenOff)=(origHiddenWord&~o.actorHidden.mask);
        }else{
            *reinterpret_cast<std::uint32_t*>(actor+hiddenOff)=(origHiddenWord|o.actorHidden.mask);
        }
    }
    ~ScopedHoloCollimation() noexcept {
        if(!active)return;
        *reinterpret_cast<math::Vec3*>(actor+locOff)=origLoc;
        *reinterpret_cast<float*>(actor+scaleOff)=origScale;
        *reinterpret_cast<std::uint32_t*>(actor+hiddenOff)=origHiddenWord;
    }
};
}

StereoEyePairScope::StereoEyePairScope(const ActiveWorld& world) noexcept {
    if(!world.valid||world.controller<0x10000u)return;
    if(Read(world.controller+kPcLastFogColorOffset,&fogColor_,4)&&
       Read(world.controller+kPcFogTimerOffset,&fogTimer_,4)&&std::isfinite(fogTimer_)&&
       Read(world.controller+kPcLastZoneOffset,&lastZone_,4)&&lastZone_>=0&&lastZone_<64){
        controller_=world.controller;
        captured_=true;
    }
}

void StereoEyePairScope::PrepareSecondEye() noexcept {
    if(!captured_||controller_<0x10000u)return;
    *reinterpret_cast<std::uint32_t*>(controller_+kPcLastFogColorOffset)=fogColor_;
    *reinterpret_cast<float*>(controller_+kPcFogTimerOffset)=fogTimer_;
    *reinterpret_cast<std::int32_t*>(controller_+kPcLastZoneOffset)=lastZone_;
}

void SetCameraMethods(void* constructor,void* destructor,void* renderer) noexcept {
    construct=reinterpret_cast<Constructor>(constructor);
    destroy=reinterpret_cast<Destructor>(destructor);
    render=reinterpret_cast<Renderer>(renderer);
}

std::optional<TrackedBody> ReadTrackedBody(const Ue2Reflection& refl,const ActiveWorld& world,float extraEyeHeightUU) noexcept {
    std::uint32_t pawn=0;
    if(!refl.IsLivingLocalPawn(world,pawn))return {};
    const auto& o=refl.Offsets();
    // In UE2, ViewTarget == None (0) or ViewTarget == PlayerController (self) means first-person
    // on the local Pawn (used by KFStoryGame ACTION_ChangeViewTarget, KF_StoryCheckPointVolume,
    // and KFPlayerController_Story respawns on Objective KFO-* maps!).
    const std::uint32_t vt=U32(world.controller+o.pcViewTarget);
    if(vt!=pawn&&vt!=world.controller&&vt!=0u)return {};
    TrackedBody result{};ue2::Rotator rotation{};
    if(!Read(pawn+o.actorLocation,&result.pawnLocation,12)||
       !Read(pawn+o.pawnEyeHeight,&result.eyeHeight,4)||
       !std::isfinite(result.eyeHeight)||std::abs(result.eyeHeight)>200.f||
       !Read(world.controller+o.actorRotation,&rotation,12))return {};
    if(std::isfinite(extraEyeHeightUU)&&std::abs(extraEyeHeightUU)<=50.f)result.eyeHeight+=extraEyeHeightUU;
    // EyeHeight retains stair/crouch smoothing; WalkBob, desktop shake/pitch/roll stay excluded.
    result.heading={0,rotation.yaw,0};
    auto camera=ue2::TrackedBodyWorld(result.pawnLocation,result.eyeHeight,rotation);
    if(!camera)return {};
    result.camera=*camera;
    gLastLivingLevel=world.level;
    gLastLivingEyePos={result.pawnLocation.x,result.pawnLocation.y,result.pawnLocation.z+result.eyeHeight};
    gLastLivingYaw=rotation.yaw;
    gHasLastLivingEye=true;
    return result;
}

// Horizon-leveled stereo viewpoint for death, spectating, and Patriarch boss intros
// (when Pawn is dead or ViewTarget is another actor). Keeps Pitch=0, Roll=0 so forced
// camera rolls/tilts never induce VR motion sickness while allowing full HMD head-look.
// On local death, anchors cleanly at an elevated vantage above the last living eye height
// instead of falling into the player's own collapsing ragdoll corpse!
std::optional<TrackedBody> ReadLeveledFallbackCamera(const Ue2Reflection& refl,const ActiveWorld& world,const void* originalScene) noexcept {
    if(!world.valid||world.controller<0x10000u)return {};
    const auto& o=refl.Offsets();
    if(!o.actorLocation||!o.actorRotation)return {};

    std::uint32_t livePawn=0;
    const bool aliveLocal=refl.IsLivingLocalPawn(world,livePawn);

    math::Vec3 camOrigin{};
    bool haveOrigin=false;
    if(originalScene){
        // FLevelSceneNode embeds SceneViewData at +0x14; origin sits after 6 Matrix4s (+0x180 -> +0x194).
        math::Vec3 sceneOrigin{};
        if(Read(reinterpret_cast<std::uint32_t>(originalScene)+0x194u,&sceneOrigin,12)&&FiniteVec3(sceneOrigin)&&
           (std::abs(sceneOrigin.x)>0.01f||std::abs(sceneOrigin.y)>0.01f||std::abs(sceneOrigin.z)>0.01f)){
            camOrigin=sceneOrigin;
            haveOrigin=true;
        }
    }
    if(!haveOrigin){
        math::Vec3 calcLoc{};
        if(Read(world.controller+kPcCalcViewLocOffset,&calcLoc,12)&&FiniteVec3(calcLoc)&&
           (std::abs(calcLoc.x)>0.01f||std::abs(calcLoc.y)>0.01f||std::abs(calcLoc.z)>0.01f)){
            camOrigin=calcLoc;
            haveOrigin=true;
        }
    }
    if(!haveOrigin){
        const std::uint32_t target=o.pcViewTarget?U32(world.controller+o.pcViewTarget):0u;
        const std::uint32_t anchor=(target>=0x10000u)?target:world.controller;
        if(!Read(anchor+o.actorLocation,&camOrigin,12)||!FiniteVec3(camOrigin))return {};
        camOrigin.z+=44.f;
    }

    // Anti-clipping VR death camera: when dead on the same level, if UE2's death/ragdoll camera
    // is still near our body (< 75 UU horizontally, i.e. NOT spectating a distant living teammate),
    // hold the camera cleanly elevated above our last living eye position so we NEVER drop into
    // or clip through our own fallen body!
    bool lockedOwnDeathVantage=false;
    if(!aliveLocal&&gHasLastLivingEye&&world.level==gLastLivingLevel&&FiniteVec3(gLastLivingEyePos)){
        const double dx=double(camOrigin.x)-double(gLastLivingEyePos.x);
        const double dy=double(camOrigin.y)-double(gLastLivingEyePos.y);
        if(dx*dx+dy*dy<75.0*75.0){
            camOrigin=gLastLivingEyePos;
            camOrigin.z+=16.f; // +32 cm gentle lift clear of collapsing shoulders/head
            lockedOwnDeathVantage=true;
        }
    }

    ue2::Rotator rotation{};
    if(lockedOwnDeathVantage){
        rotation={0,gLastLivingYaw,0};
    }else{
        if(!Read(world.controller+o.actorRotation,&rotation,12))rotation={0,0,0};
        // If watching another ViewTarget (e.g. Patriarch boss intro or spectator target),
        // orient the horizon-leveled anchor toward that target horizontally.
        if(o.pcViewTarget){
            const std::uint32_t target=U32(world.controller+o.pcViewTarget);
            if(target>=0x10000u&&target!=world.controller){
                math::Vec3 targetLoc{};
                if(Read(target+o.actorLocation,&targetLoc,12)&&FiniteVec3(targetLoc)){
                    const double dx=double(targetLoc.x)-double(camOrigin.x);
                    const double dy=double(targetLoc.y)-double(camOrigin.y);
                    if(dx*dx+dy*dy>16.0){
                        const double yawRad=std::atan2(dy,dx);
                        rotation.yaw=static_cast<std::int32_t>(std::lround(yawRad*65536.0/(2.0*3.14159265358979323846)));
                    }
                }
            }
        }
    }
    const ue2::Rotator levelRot{0,rotation.yaw,0};
    auto camera=ue2::CameraWorld(camOrigin,levelRot);
    if(!camera)return {};
    TrackedBody result{};
    result.pawnLocation=camOrigin;
    result.eyeHeight=0.f;
    result.heading=levelRot;
    result.camera=*camera;
    return result;
}

bool RenderTrackedCamera(const Ue2Reflection& refl,const ActiveWorld& world,void* original,void* target,void* ri,
    const runtime::TrackingFrame& tracking,unsigned eye,unsigned width,unsigned height,float units,float extraEyeHeightUU,
    CameraRenderDiag* diag) {
    auto fail=[&](const char* r,bool stackBad=false){
        if(diag){diag->reason=r;diag->stackCorrupted=stackBad;}
        return false;
    };
    if(diag)*diag={};
    if(eye>1||!tracking.headValid||!tracking.focused||!construct||!destroy||!render)return fail("head_or_fn_invalid");
    std::array<unsigned char,0x1e4> before{},after{};
    const auto address=reinterpret_cast<std::uint32_t>(original);
    if(!Read(address,before.data(),before.size()))return fail("read_scene_failed");
    const auto viewport=Field<std::uint32_t>(before.data(),4);
    const auto actor=Field<std::uint32_t>(before.data(),0x1c4);
    const auto level=Field<std::uint32_t>(before.data(),0x1bc);
    const auto model=Field<std::uint32_t>(before.data(),0x1c0);
    if(!viewport||!actor||!level||!model||!U32(model+0xe0)||!U32(level+0x1154)||U32(U32(viewport+kViewportActorOffset)+0x9c)!=level)
        return fail("scene_ptrs_invalid");

    // Extract nearZ/farZ in double precision to avoid float32 catastrophic cancellation in (m22 - 1).
    // Raise nearZ floor from UE2's 1.0 UU (2 cm) to 2.5 UU (5 cm) for 2.5x better 24-bit Z-buffer
    // precision on outdoor ground shadows/projectors/decals without clipping held VR weapons.
    const auto nativeProjection=Field<math::Matrix4>(before.data(),0x94);
    const double m22=nativeProjection.values[2][2],m32=nativeProjection.values[3][2];
    if(diag){diag->m22=m22;diag->m32=m32;}
    if(!std::isfinite(m22)||!std::isfinite(m32)||m22<=1.0||m32>=0.0)return fail("proj_matrix_invalid");
    const float nearZ=static_cast<float>(std::clamp(-m32/m22,2.5,500.0));
    const float farZ=static_cast<float>(std::clamp(-m32/(m22-1.0),double(nearZ)+100.0,131072.0));
    auto body=ReadTrackedBody(refl,world,extraEyeHeightUU);
    const bool livingBody=body.has_value();
    if(!body)body=ReadLeveledFallbackCamera(refl,world,before.data());
    if(!body)return fail("no_camera_body");

    // Standard-mode Siren sonic micro-tremor (pure translation, zero horizon roll/pitch nausea,
    // locked to the same timestamp across both eyes so stereo depth stays 100% crisp!).
    // Comfort Mode sends sirenTremorIntensity == 0 (visual tunnel-blindness + haptics only).
    if(livingBody){
        const auto& live=CurrentLiveSettings();
        if(live.valid&&live.sirenTremorIntensity>0.01f){
            if(eye==0)gStereoSirenPhaseSec=static_cast<double>(GetTickCount64())*0.001;
            const double t=gStereoSirenPhaseSec;
            const float s=std::clamp(live.sirenTremorIntensity,0.f,1.f);
            // Intense stereo-locked translational sonic rattle (zero horizon roll/pitch nausea!)
            // scaled to genuinely shake your sight picture like flatscreen Siren screams.
            const float sideAmp=0.042f*units*s;
            const float vertAmp=0.022f*units*s;
            const float dx=static_cast<float>(std::sin(t*135.0)*0.55+std::sin(t*211.0)*0.30+std::sin(t*47.0)*0.15)*sideAmp;
            const float dz=static_cast<float>(std::cos(t*163.0)*0.60+std::sin(t*119.0)*0.25+std::cos(t*39.0)*0.15)*vertAmp;
            const auto& rightAxis=body->camera.values[0];
            const auto& upAxis=body->camera.values[2];
            body->camera.values[3][0]+=rightAxis[0]*dx+upAxis[0]*dz;
            body->camera.values[3][1]+=rightAxis[1]*dx+upAxis[1]*dz;
            body->camera.values[3][2]+=rightAxis[2]*dx+upAxis[2]*dz;
        }
    }

    auto eyeMatrices=ue2::BuildEye(body->camera,tracking.referenceHead,tracking.eyes[eye],tracking.fov[eye],units,nearZ,farZ);
    if(!eyeMatrices)return fail("build_eye_failed");
    auto rotation=ue2::CameraRotation(eyeMatrices->camera);
    auto complete=ue2::MakeSceneView(eyeMatrices->camera,eyeMatrices->projection,width,height);
    if(!rotation||!complete)return fail("scene_view_failed");

    const float desktopFov=Field<float>(before.data(),0x1e0);
    const float eyeFovDeg=HorizontalFovDegrees(tracking.fov[eye],desktopFov);
    const float leftFovDeg=HorizontalFovDegrees(tracking.fov[0],eyeFovDeg);
    const float rightFovDeg=HorizontalFovDegrees(tracking.fov[1],eyeFovDeg);
    // Match Engine.dll RenderLevel's [10, 85] deg clamp so UShadowBitmapMaterial::Get
    // and FilterProjector compute identical tan(fov/2) LOD factors without premature shadow fade.
    const float sharedStereoFovDeg=std::clamp(0.5f*(leftFovDeg+rightFovDeg),30.f,85.f);

    // Cyclopean head origin for stereo-shared PhysicsVolume fog lookup.
    math::Vec3 headWorldOrigin=complete->origin;
    if(const auto headCam=math::ComposeRuntimeHeadWithLhCamera(body->camera,tracking.referenceHead,tracking.head,units)){
        headWorldOrigin={headCam->values[3][0],headCam->values[3][1],headCam->values[3][2]};
    }

    alignas(16) std::array<unsigned char,0x240> storage;storage.fill(0xcd);
    auto* scene=storage.data()+16;
    {
        ScopedUe2StereoState stereoGuard(viewport,world.controller,width,height,sharedStereoFovDeg,headWorldOrigin);
        ScopedHoloCollimation holoGuard(refl,world,complete->origin);
        construct(scene,reinterpret_cast<void*>(viewport),target,reinterpret_cast<void*>(actor),complete->origin,*rotation,eyeFovDeg);
        std::memcpy(scene+0x14,&*complete,sizeof(*complete));
        render(scene,ri);
        destroy(scene);
    }

    bool guardOk=true;
    for(unsigned i=0;i<16;++i)guardOk&=storage[i]==0xcd;
    for(unsigned i=16+0x1e4;i<storage.size();++i)guardOk&=storage[i]==0xcd;
    if(!guardOk)return fail("stack_guard_corrupt",true);

    if(!Read(address,after.data(),after.size()))return fail("reread_scene_failed");
    if(before!=after){
        if(diag){
            for(unsigned i=0;i+4<=before.size();i+=4){
                std::uint32_t b=0,a=0;
                std::memcpy(&b,before.data()+i,4);
                std::memcpy(&a,after.data()+i,4);
                if(b!=a){diag->diffOffset=i;diag->diffBefore=b;diag->diffAfter=a;break;}
            }
        }
        return fail("scene_mutated");
    }
    return true;
}
}
