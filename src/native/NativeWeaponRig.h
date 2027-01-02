#pragma once
#include "Ue2Reflection.h"
#include "kfvr/engine/Ue2Camera.h"
#include "kfvr/runtime/FrameProvider.h"
#include <cstdint>

namespace kfvr::native {

struct GenericAimState {
    bool active=false;
    bool wantsFire=false;
    bool wantsAltFire=false;
    std::uint32_t weapon=0;
    std::uint32_t fireModes[2]{};
    std::uint32_t pawn=0;
    math::Vec3 pawnLocation{};
    math::Vec3 muzzleLocation{};
    ue2::Rotator aimRotation{};
};

struct LiveVrSettings {
    bool valid=false;
    bool smoothTurn=false;
    bool headOrientedMove=true;
    bool swapSticks=false;
    bool seatedMode=false;
    bool suppressTurn=false;
    int vignetteLevel=0;
    float snapDegrees=30.f;
    float smoothSpeedDeg=150.f;
    float heightOffsetMetres=0.f;
    float sirenTremorIntensity=0.f;
    bool sirenComfortMode=false;
    float sirenDirX=0.f;
};

void CaptureWeaponAnchor(const runtime::TrackingFrame& frame) noexcept;
float CurrentHeadYawOffsetRadians() noexcept;
bool SolveCurrentHeadWorldPose(const Ue2Reflection& refl,const ActiveWorld& world,float unitsPerMetre,math::Vec3& outPos,ue2::Rotator& outRot) noexcept;
void ResetWeaponRigState() noexcept;
void UpdateWeaponRig(const Ue2Reflection& refl,const ActiveWorld& world,float unitsPerMetre,bool active) noexcept;
void RefreshGenericAim(const Ue2Reflection& refl,const ActiveWorld& world) noexcept;
const GenericAimState& CurrentGenericAim() noexcept;
const LiveVrSettings& CurrentLiveSettings() noexcept;
}
