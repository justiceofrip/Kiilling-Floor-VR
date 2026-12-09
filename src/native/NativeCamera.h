#pragma once
#include "Ue2Reflection.h"
#include "kfvr/engine/Ue2Camera.h"
#include "kfvr/runtime/FrameProvider.h"
#include <optional>

namespace kfvr::native {
struct TrackedBody {
    math::Vec3 pawnLocation{};
    float eyeHeight=0;
    ue2::Rotator heading{};
    math::Matrix4 camera{};
};

void SetCameraMethods(void* constructor,void* destructor,void* renderer) noexcept;
std::optional<TrackedBody> ReadTrackedBody(const Ue2Reflection& refl,const ActiveWorld& world,float extraEyeHeightUU=0.f) noexcept;
bool RenderTrackedCamera(const Ue2Reflection& refl,const ActiveWorld& world,void* original,void* target,void* ri,
    const runtime::TrackingFrame& tracking,unsigned eye,unsigned width,unsigned height,float units,float extraEyeHeightUU=0.f) noexcept;
}
