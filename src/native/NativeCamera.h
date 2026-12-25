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

struct CameraRenderDiag {
    const char* reason="ok";
    bool stackCorrupted=false;
    unsigned diffOffset=0;
    std::uint32_t diffBefore=0,diffAfter=0;
    double m22=0.0,m32=0.0;
};

void SetCameraMethods(void* constructor,void* destructor,void* renderer) noexcept;
std::optional<TrackedBody> ReadTrackedBody(const Ue2Reflection& refl,const ActiveWorld& world,float extraEyeHeightUU=0.f) noexcept;
std::optional<TrackedBody> ReadLeveledFallbackCamera(const Ue2Reflection& refl,const ActiveWorld& world,const void* originalScene) noexcept;
bool RenderTrackedCamera(const Ue2Reflection& refl,const ActiveWorld& world,void* original,void* target,void* ri,
    const runtime::TrackingFrame& tracking,unsigned eye,unsigned width,unsigned height,float units,float extraEyeHeightUU=0.f,
    CameraRenderDiag* diag=nullptr) noexcept;

// Preserves PlayerController zone-fog transition state between Eye 0 and Eye 1
// so eyes straddling a zone portal never thrash LastZone / FogTransitionTimer.
class StereoEyePairScope {
public:
    explicit StereoEyePairScope(const ActiveWorld& world) noexcept;
    void PrepareSecondEye() noexcept;
private:
    std::uint32_t controller_=0;
    std::uint32_t fogColor_=0;
    float fogTimer_=0.f;
    std::int32_t lastZone_=0;
    bool captured_=false;
};
}
