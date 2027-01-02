#pragma once
#include "kfvr/engine/Ue2Camera.h"
#include <cstdint>

namespace kfvr::native {

// Official Mumble Link v2 positional audio shared-memory layout (exact 5,460-byte ABI).
// Left-handed coordinate system in metres: +X right, +Y up, +Z forward.
struct MumbleLinkedMem {
    std::uint32_t uiVersion;
    std::uint32_t uiTick;
    float fAvatarPosition[3];
    float fAvatarFront[3];
    float fAvatarTop[3];
    wchar_t name[256];
    float fCameraPosition[3];
    float fCameraFront[3];
    float fCameraTop[3];
    wchar_t identity[256];
    std::uint32_t context_len;
    unsigned char context[256];
    wchar_t description[2048];
};
static_assert(sizeof(MumbleLinkedMem) == 5460u, "MumbleLinkedMem must match official Mumble Link v2 ABI");

// Convert a UE2 world pose (UU, Z-up, +X forward, +Y right) to Mumble Link v2 space
// (metres, Y-up, +X right, +Z forward). Returns false if pose or units are non-finite/invalid.
bool ConvertUe2PoseToMumble(const math::Vec3& uePos, const ue2::Rotator& ueRot, float unitsPerMetre,
    float outPos[3], float outFront[3], float outTop[3]) noexcept;

// Publish live 6DoF VR HMD pose to the Windows "MumbleLink" shared-memory mapping.
// Safe no-op if Mumble is not running; automatically attaches/creates the standard mapping.
void UpdateMumbleLinkPose(const math::Vec3& headPos, const ue2::Rotator& headRot, float unitsPerMetre) noexcept;

// Release the shared-memory handle cleanly on runtime detach/shutdown.
void CloseMumbleLink() noexcept;

} // namespace kfvr::native
