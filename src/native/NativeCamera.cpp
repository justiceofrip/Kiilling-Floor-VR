#include "NativeCamera.h"
#include <Windows.h>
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

bool Read(std::uint32_t at,void* out,std::size_t bytes) noexcept {
    SIZE_T got=0;
    return at>=0x10000u&&ReadProcessMemory(GetCurrentProcess(),reinterpret_cast<const void*>(at),out,bytes,&got)&&got==bytes;
}
std::uint32_t U32(std::uint32_t at) noexcept {std::uint32_t v=0;Read(at,&v,4);return v;}
template<class T>T Field(const void* at,unsigned offset) noexcept {
    T result{};std::memcpy(&result,static_cast<const unsigned char*>(at)+offset,sizeof(result));return result;
}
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
    if(U32(world.controller+o.pcViewTarget)!=pawn)return {};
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
    return result;
}

bool RenderTrackedCamera(const Ue2Reflection& refl,const ActiveWorld& world,void* original,void* target,void* ri,
    const runtime::TrackingFrame& tracking,unsigned eye,unsigned width,unsigned height,float units,float extraEyeHeightUU) noexcept {
    if(eye>1||!tracking.headValid||!tracking.focused||!construct||!destroy||!render)return false;
    std::array<unsigned char,0x1e4> before{},after{};
    const auto address=reinterpret_cast<std::uint32_t>(original);
    if(!Read(address,before.data(),before.size()))return false;
    const auto viewport=Field<std::uint32_t>(before.data(),4);
    const auto actor=Field<std::uint32_t>(before.data(),0x1c4);
    const auto level=Field<std::uint32_t>(before.data(),0x1bc);
    const auto model=Field<std::uint32_t>(before.data(),0x1c0);
    if(!viewport||!actor||!level||!model||!U32(model+0xe0)||!U32(level+0x1154)||U32(U32(viewport+0x34)+0x9c)!=level)return false;

    const auto nativeProjection=Field<math::Matrix4>(before.data(),0x94);
    const float nearZ=-nativeProjection.values[3][2]/nativeProjection.values[2][2];
    const float farZ=-nativeProjection.values[3][2]/(nativeProjection.values[2][2]-1.f);
    const auto body=ReadTrackedBody(refl,world,extraEyeHeightUU);
    if(!body)return false;

    auto eyeMatrices=ue2::BuildEye(body->camera,tracking.referenceHead,tracking.eyes[eye],tracking.fov[eye],units,nearZ,farZ);
    if(!eyeMatrices)return false;
    auto rotation=ue2::CameraRotation(eyeMatrices->camera);
    auto complete=ue2::MakeSceneView(eyeMatrices->camera,eyeMatrices->projection,width,height);
    if(!rotation||!complete)return false;

    alignas(16) std::array<unsigned char,0x240> storage;storage.fill(0xcd);
    auto* scene=storage.data()+16;
    construct(scene,reinterpret_cast<void*>(viewport),target,reinterpret_cast<void*>(actor),complete->origin,*rotation,Field<float>(before.data(),0x1e0));
    std::memcpy(scene+0x14,&*complete,sizeof(*complete));
    render(scene,ri);
    destroy(scene);

    bool intact=Read(address,after.data(),after.size())&&before==after;
    for(unsigned i=0;i<16;++i)intact&=storage[i]==0xcd;
    for(unsigned i=16+0x1e4;i<storage.size();++i)intact&=storage[i]==0xcd;
    return intact;
}
}
