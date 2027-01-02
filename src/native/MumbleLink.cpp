#include "MumbleLink.h"
#include <Windows.h>
#include <cmath>
#include <cstring>

namespace kfvr::native {
namespace {
HANDLE gMumbleMapping = nullptr;
MumbleLinkedMem* gMumbleMem = nullptr;
bool gMumbleInitAttempted = false;
std::uint32_t gMumbleTick = 0;

void EnsureMumbleMapping() noexcept {
    if (gMumbleMem || gMumbleInitAttempted) return;
    gMumbleInitAttempted = true;
    HANDLE h = OpenFileMappingW(FILE_MAP_ALL_ACCESS, FALSE, L"MumbleLink");
    if (!h) {
        h = CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0, sizeof(MumbleLinkedMem), L"MumbleLink");
    }
    if (!h) return;
    auto* mem = static_cast<MumbleLinkedMem*>(MapViewOfFile(h, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(MumbleLinkedMem)));
    if (!mem) {
        CloseHandle(h);
        return;
    }
    gMumbleMapping = h;
    gMumbleMem = mem;
    std::memset(gMumbleMem, 0, sizeof(MumbleLinkedMem));
    gMumbleMem->uiVersion = 2u;
    wcsncpy_s(gMumbleMem->name, L"Killing Floor VR", _TRUNCATE);
    wcsncpy_s(gMumbleMem->description, L"Killing Floor 1 VR 6DoF Positional Audio (Mumble Link)", _TRUNCATE);
    wcsncpy_s(gMumbleMem->identity, L"KFVRPlayer", _TRUNCATE);
    const char ctx[] = "KFVR_Crossplay_v1";
    gMumbleMem->context_len = static_cast<std::uint32_t>(sizeof(ctx) - 1);
    std::memcpy(gMumbleMem->context, ctx, gMumbleMem->context_len);
}
} // namespace

bool ConvertUe2PoseToMumble(const math::Vec3& uePos, const ue2::Rotator& ueRot, float unitsPerMetre,
    float outPos[3], float outFront[3], float outTop[3]) noexcept {
    if (!outPos || !outFront || !outTop) return false;
    if (!std::isfinite(unitsPerMetre) || unitsPerMetre < 1.0f || unitsPerMetre > 1000.0f) return false;
    const auto mat = ue2::CameraWorld(uePos, ueRot);
    if (!mat) return false;
    const auto& up = mat->values[1];
    const auto& fwd = mat->values[2];
    const float invU = 1.0f / unitsPerMetre;
    // UE2 (+X fwd, +Y right, +Z up) -> Mumble (+X right, +Y up, +Z fwd)
    outPos[0] = uePos.y * invU;
    outPos[1] = uePos.z * invU;
    outPos[2] = uePos.x * invU;

    outFront[0] = fwd[1];
    outFront[1] = fwd[2];
    outFront[2] = fwd[0];

    outTop[0] = up[1];
    outTop[1] = up[2];
    outTop[2] = up[0];

    for (int i = 0; i < 3; ++i) {
        if (!std::isfinite(outPos[i]) || !std::isfinite(outFront[i]) || !std::isfinite(outTop[i]))
            return false;
    }
    return true;
}

void UpdateMumbleLinkPose(const math::Vec3& headPos, const ue2::Rotator& headRot, float unitsPerMetre) noexcept {
    float pos[3]{}, front[3]{}, top[3]{};
    if (!ConvertUe2PoseToMumble(headPos, headRot, unitsPerMetre, pos, front, top)) return;
    EnsureMumbleMapping();
    if (!gMumbleMem) return;
    if (gMumbleMem->uiVersion != 2u) {
        gMumbleMem->uiVersion = 2u;
        wcsncpy_s(gMumbleMem->name, L"Killing Floor VR", _TRUNCATE);
        wcsncpy_s(gMumbleMem->description, L"Killing Floor 1 VR 6DoF Positional Audio (Mumble Link)", _TRUNCATE);
    }
    std::memcpy(gMumbleMem->fAvatarPosition, pos, sizeof(pos));
    std::memcpy(gMumbleMem->fAvatarFront, front, sizeof(front));
    std::memcpy(gMumbleMem->fAvatarTop, top, sizeof(top));
    std::memcpy(gMumbleMem->fCameraPosition, pos, sizeof(pos));
    std::memcpy(gMumbleMem->fCameraFront, front, sizeof(front));
    std::memcpy(gMumbleMem->fCameraTop, top, sizeof(top));
    gMumbleMem->uiTick = ++gMumbleTick;
}

void CloseMumbleLink() noexcept {
    if (gMumbleMem) {
        UnmapViewOfFile(gMumbleMem);
        gMumbleMem = nullptr;
    }
    if (gMumbleMapping) {
        CloseHandle(gMumbleMapping);
        gMumbleMapping = nullptr;
    }
    gMumbleInitAttempted = false;
    gMumbleTick = 0;
}

} // namespace kfvr::native
