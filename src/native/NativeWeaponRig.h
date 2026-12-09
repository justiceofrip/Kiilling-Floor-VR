#pragma once
#include "Ue2Reflection.h"
#include "kfvr/engine/Ue2Camera.h"
#include "kfvr/runtime/FrameProvider.h"
#include <cstdint>

namespace kfvr::native {

struct GenericAimState {
    bool active=false;
    bool wantsFire=false;
    std::uint32_t weapon=0;
    std::uint32_t fireModes[2]{};
    std::uint32_t pawn=0;
    math::Vec3 pawnLocation{};
    math::Vec3 muzzleLocation{};
    ue2::Rotator aimRotation{};
};

void CaptureWeaponAnchor(const runtime::TrackingFrame& frame) noexcept;
float CurrentHeadYawOffsetRadians() noexcept;
void ResetWeaponRigState() noexcept;
void UpdateWeaponRig(const Ue2Reflection& refl,const ActiveWorld& world,float unitsPerMetre,bool active) noexcept;
void RefreshGenericAim(const Ue2Reflection& refl,const ActiveWorld& world) noexcept;
const GenericAimState& CurrentGenericAim() noexcept;
}
