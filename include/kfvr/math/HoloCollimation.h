#pragma once
#include "kfvr/math/StereoMath.h"
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>

namespace kfvr::math {

// Exact 80-byte ABI match with KFVRWeaponRig.HoloRenderPacket in UnrealScript.
struct HoloPacket {
    std::int32_t active = 0;
    std::int32_t circular = 1;
    Vec3 lensCenter{};
    Vec3 boreDir{};
    Vec3 sightRight{};
    Vec3 sightUp{};
    Vec3 zeroPoint{};
    float halfW = 0.f;
    float halfH = 0.f;
    float angularScale = 0.030f;
};
static_assert(sizeof(HoloPacket) == 80
    && offsetof(HoloPacket, lensCenter) == 8
    && offsetof(HoloPacket, boreDir) == 20
    && offsetof(HoloPacket, sightRight) == 32
    && offsetof(HoloPacket, sightUp) == 44
    && offsetof(HoloPacket, zeroPoint) == 56
    && offsetof(HoloPacket, halfW) == 68
    && offsetof(HoloPacket, halfH) == 72
    && offsetof(HoloPacket, angularScale) == 76);

struct HoloSolution {
    bool visible = false;
    Vec3 position{};
    float drawScale = 0.01f;
    float du = 0.f;
    float dv = 0.f;
    float distance = 0.f;
};

inline bool IsFiniteVec3(const Vec3& v) noexcept {
    return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}

// Per-eye optical collimation projection:
// Casts the ray from this exact eye origin to the 35 m bore zero point, intersects
// the physical optic glass plane, clips strictly against the circular or rectangular
// sight aperture, and places a constant-MOA reticle right on the glass face.
inline HoloSolution SolveHoloCollimation(const Vec3& eyePos, const HoloPacket& pkt) noexcept {
    HoloSolution out{};
    if (!pkt.active) return out;
    if (!IsFiniteVec3(eyePos) || !IsFiniteVec3(pkt.lensCenter) || !IsFiniteVec3(pkt.boreDir)
        || !IsFiniteVec3(pkt.sightRight) || !IsFiniteVec3(pkt.sightUp) || !IsFiniteVec3(pkt.zeroPoint))
        return out;
    if (!std::isfinite(pkt.halfW) || !std::isfinite(pkt.halfH) || !std::isfinite(pkt.angularScale)
        || pkt.halfW <= 0.01f || pkt.halfH <= 0.01f || pkt.angularScale <= 0.001f)
        return out;

    const auto dot = [](const Vec3& a, const Vec3& b) noexcept {
        return a.x * b.x + a.y * b.y + a.z * b.z;
    };
    const Vec3 toLens{pkt.lensCenter.x - eyePos.x, pkt.lensCenter.y - eyePos.y, pkt.lensCenter.z - eyePos.z};
    const float eyeDist = dot(toLens, pkt.boreDir);
    if (!std::isfinite(eyeDist) || eyeDist < 1.5f || eyeDist > 120.f) return out;

    const Vec3 toZero{pkt.zeroPoint.x - eyePos.x, pkt.zeroPoint.y - eyePos.y, pkt.zeroPoint.z - eyePos.z};
    const float zeroLen = std::sqrt(dot(toZero, toZero));
    if (!std::isfinite(zeroLen) || zeroLen < 1.0f) return out;
    const Vec3 ray{toZero.x / zeroLen, toZero.y / zeroLen, toZero.z / zeroLen};

    const float denom = dot(ray, pkt.boreDir);
    if (!std::isfinite(denom) || denom < 0.35f) return out;

    const float t = eyeDist / denom;
    if (!std::isfinite(t) || t < 1.5f || t > 180.f) return out;

    const Vec3 hit{eyePos.x + ray.x * t, eyePos.y + ray.y * t, eyePos.z + ray.z * t};
    const Vec3 rel{hit.x - pkt.lensCenter.x, hit.y - pkt.lensCenter.y, hit.z - pkt.lensCenter.z};
    const float du = dot(rel, pkt.sightRight);
    const float dv = dot(rel, pkt.sightUp);
    if (!std::isfinite(du) || !std::isfinite(dv)) return out;

    const bool inside = pkt.circular
        ? ((du * du + dv * dv) <= (pkt.halfW * pkt.halfW))
        : (std::fabs(du) <= pkt.halfW && std::fabs(dv) <= pkt.halfH);
    if (!inside) return out;

    out.visible = true;
    // Offset 0.25 UU (5 mm) toward the eye off the glass surface so the glowing reticle never competes with the lens glass tint.
    out.position = {hit.x - pkt.boreDir.x * 0.25f, hit.y - pkt.boreDir.y * 0.25f, hit.z - pkt.boreDir.z * 0.25f};
    out.drawScale = std::clamp((t * pkt.angularScale) / 100.f, 0.002f, 0.25f);
    out.du = du;
    out.dv = dv;
    out.distance = t;
    return out;
}

}
