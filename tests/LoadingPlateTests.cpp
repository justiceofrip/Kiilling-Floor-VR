#include "LoadingPlate.h"
#include <cassert>
#include <iostream>

int main() {
    const auto rgba = kfvr::xr::GenerateLoadingPlate(1024, 512, false);
    assert(rgba.width == 1024 && rgba.height == 512);
    assert(rgba.pixels.size() == 1024u * 512u * 4u);

    const auto bgra = kfvr::xr::GenerateLoadingPlate(1024, 512, true);
    assert(bgra.width == 1024 && bgra.height == 512);
    assert(bgra.pixels.size() == rgba.pixels.size());

    // Top red Horzine band must have R > G and swap cleanly in BGRA mode.
    assert(rgba.pixels[0] > rgba.pixels[1] && rgba.pixels[3] == 255);
    assert(bgra.pixels[2] == rgba.pixels[0] && bgra.pixels[0] == rgba.pixels[2] && bgra.pixels[1] == rgba.pixels[1]);

    // Ensure main LOADING text produced bright pixels in the middle band.
    bool sawBright = false;
    for (std::uint32_t y = 200; y < 312; ++y) {
        for (std::uint32_t x = 256; x < 768; ++x) {
            const auto* p = &rgba.pixels[(std::size_t(y) * 1024u + x) * 4u];
            if (p[0] > 210 && p[1] > 200 && p[2] > 200) {
                sawBright = true;
                break;
            }
        }
        if (sawBright) break;
    }
    assert(sawBright);

    // Invalid tiny dimensions fail safely without allocating.
    const auto empty = kfvr::xr::GenerateLoadingPlate(32, 16, false);
    assert(empty.width == 0 && empty.pixels.empty());

    std::cout << "LoadingPlateTests passed\n";
    return 0;
}
