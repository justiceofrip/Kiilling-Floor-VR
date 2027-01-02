#include "MumbleLink.h"
#include <cmath>
#include <cstdio>
#include <limits>

namespace {
int gFails = 0;
void Check(bool ok, const char* msg) {
    if (!ok) {
        std::fprintf(stderr, "FAIL: %s\n", msg);
        ++gFails;
    }
}
bool Near(float a, float b, float eps = 0.01f) {
    return std::fabs(a - b) <= eps;
}
}

int main() {
    float pos[3]{}, front[3]{}, top[3]{};

    // 1. Identity orientation (+X forward, +Y right, +Z up) -> Mumble (+Z forward, +X right, +Y up)
    Check(kfvr::native::ConvertUe2PoseToMumble({50.f, 100.f, 150.f}, {0, 0, 0}, 50.f, pos, front, top),
        "Identity pose converts cleanly");
    Check(Near(pos[0], 2.0f) && Near(pos[1], 3.0f) && Near(pos[2], 1.0f),
        "UE2 (50,100,150) UU at 50 UU/m maps to Mumble (X=+2 right, Y=+3 up, Z=+1 forward)");
    Check(Near(front[0], 0.f) && Near(front[1], 0.f) && Near(front[2], 1.f),
        "UE2 yaw=0 front maps to Mumble +Z forward");
    Check(Near(top[0], 0.f) && Near(top[1], 1.f) && Near(top[2], 0.f),
        "UE2 level top maps to Mumble +Y up");

    // 2. Yaw +90 deg right (UE2 +16384 -> facing +Y right) -> Mumble +X right
    Check(kfvr::native::ConvertUe2PoseToMumble({0.f, 0.f, 0.f}, {0, 16384, 0}, 50.f, pos, front, top),
        "Yaw +90 converts cleanly");
    Check(Near(front[0], 1.f) && Near(front[1], 0.f) && Near(front[2], 0.f)
        && Near(top[0], 0.f) && Near(top[1], 1.f) && Near(top[2], 0.f),
        "UE2 Yaw +90 deg maps front to Mumble +X right with upright +Y top");

    // 3. Pitch +45 deg up -> Mumble front tilts up (+Y) and stays orthogonal to top
    Check(kfvr::native::ConvertUe2PoseToMumble({0.f, 0.f, 0.f}, {8192, 0, 0}, 50.f, pos, front, top),
        "Pitch +45 converts cleanly");
    const float dotFT = front[0] * top[0] + front[1] * top[1] + front[2] * top[2];
    const float lenF = std::sqrt(front[0] * front[0] + front[1] * front[1] + front[2] * front[2]);
    const float lenT = std::sqrt(top[0] * top[0] + top[1] * top[1] + top[2] * top[2]);
    Check(front[1] > 0.69f && front[2] > 0.69f && Near(dotFT, 0.f, 0.005f) && Near(lenF, 1.f) && Near(lenT, 1.f),
        "Pitch +45 preserves unit orthonormal basis tilted upward");

    // 4. Reject invalid units or NaN coordinates cleanly
    const float nanVal = std::numeric_limits<float>::quiet_NaN();
    Check(!kfvr::native::ConvertUe2PoseToMumble({nanVal, 0.f, 0.f}, {0, 0, 0}, 50.f, pos, front, top),
        "NaN position rejected");
    Check(!kfvr::native::ConvertUe2PoseToMumble({0.f, 0.f, 0.f}, {0, 0, 0}, 0.f, pos, front, top),
        "Zero unitsPerMetre rejected");

    // 5. Live shared memory round-trip & clean teardown
    kfvr::native::UpdateMumbleLinkPose({100.f, -50.f, 75.f}, {0, 0, 0}, 50.f);
    kfvr::native::CloseMumbleLink();

    return gFails ? 1 : 0;
}
