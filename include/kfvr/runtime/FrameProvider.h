#pragma once
#include "kfvr/runtime/PresentationPolicy.h"
namespace kfvr::runtime {
struct PostProcessParams {
    float sirenIntensity=0.0f; // 0..1 continuous Siren acoustic scream intensity
    float sirenComfort=0.0f;   // 0 = Standard (sonic ripple + radial blur + RGB split), 1 = Comfort (zero-warp circular blur tunnel)
    float sirenDirX=0.0f;      // -1 (left) .. +1 (right) relative direction toward screaming Siren
    std::uint32_t flags=0;
};
// Local C++ contract shared by native producers, IPC and XR presentation.
// Not an exported ABI: serialize explicitly at process/module boundaries.
class IFrameProvider {
public:
    virtual ~IFrameProvider()=default;
    // Called on the frame thread. Use a bounded wait; false supplies no fresh pair. The host may
    // briefly reproject an already-complete pair with its original render poses.
    virtual bool TryGetPair(const PresentationRequirements&,const TrackingFrame&,
        graphics::TextureDescriptor&,graphics::PairTicket&) noexcept=0;
    // False means the pair was not consumed; reset/reclaim that texture stream.
    // True reports GPU consumption, not that xrEndFrame succeeded or was seen.
    virtual void PairConsumed(const graphics::PairTicket&,bool consumed) noexcept=0;
    // Lightweight full-FOV GPU post-process telemetry (e.g. Siren acoustic distortion/blur).
    virtual PostProcessParams CurrentPostProcess() noexcept { return {}; }
};
}
