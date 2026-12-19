#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

namespace kfvr::xr {

// Procedural Horzine-styled loading quad image baked once into a static OpenXR
// swapchain. Shown automatically during boot, map travel, and reconnects so
// the headset never freezes on a black void or runtime grid.
struct LoadingPlateImage {
    std::uint32_t width = 0;
    std::uint32_t height = 0;
    std::vector<std::uint8_t> pixels;
};

namespace loading_plate_detail {

struct Glyph {
    char c;
    std::uint8_t rows[7];
};

inline constexpr Glyph kGlyphs[] = {
    {'A', {0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11}},
    {'B', {0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E}},
    {'C', {0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E}},
    {'D', {0x1E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x1E}},
    {'E', {0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F}},
    {'F', {0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10}},
    {'G', {0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F}},
    {'H', {0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11}},
    {'I', {0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x1F}},
    {'K', {0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11}},
    {'L', {0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F}},
    {'M', {0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11}},
    {'N', {0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11}},
    {'O', {0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E}},
    {'P', {0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10}},
    {'R', {0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11}},
    {'S', {0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E}},
    {'T', {0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04}},
    {'U', {0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E}},
    {'V', {0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04}},
    {'W', {0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11}},
    {'X', {0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11}},
    {'Y', {0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04}},
    {'Z', {0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F}},
    {'/', {0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10}},
    {'-', {0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00}},
    {'.', {0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C}},
    {' ', {0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00}},
};

inline const Glyph* FindGlyph(char ch) noexcept {
    for (const auto& g : kGlyphs) {
        if (g.c == ch) return &g;
    }
    return nullptr;
}

inline std::uint8_t ToByte(float v) noexcept {
    return static_cast<std::uint8_t>(std::clamp(v, 0.0f, 1.0f) * 255.0f + 0.5f);
}

inline void Plot(LoadingPlateImage& img, bool bgra, std::uint32_t x, std::uint32_t y,
                 float r, float g, float b) noexcept {
    if (x >= img.width || y >= img.height) return;
    auto* px = &img.pixels[(static_cast<std::size_t>(y) * img.width + x) * 4];
    const auto rb = ToByte(r), gb = ToByte(g), bb = ToByte(b);
    if (bgra) {
        px[0] = bb; px[1] = gb; px[2] = rb; px[3] = 255;
    } else {
        px[0] = rb; px[1] = gb; px[2] = bb; px[3] = 255;
    }
}

inline void FillRect(LoadingPlateImage& img, bool bgra, std::uint32_t x0, std::uint32_t y0,
                     std::uint32_t w, std::uint32_t h, float r, float g, float b) noexcept {
    const std::uint32_t x1 = (std::min)(img.width, x0 + w);
    const std::uint32_t y1 = (std::min)(img.height, y0 + h);
    for (std::uint32_t y = y0; y < y1; ++y) {
        for (std::uint32_t x = x0; x < x1; ++x) Plot(img, bgra, x, y, r, g, b);
    }
}

inline void DrawCenteredText(LoadingPlateImage& img, bool bgra, const char* text,
                             std::uint32_t yCenter, std::uint32_t scale,
                             float r, float g, float b) noexcept {
    if (!text || !*text || !scale) return;
    const std::uint32_t len = static_cast<std::uint32_t>(std::strlen(text));
    const std::uint32_t adv = 6u * scale;
    const std::uint32_t totalW = len * adv - scale;
    const std::uint32_t totalH = 7u * scale;
    if (totalW >= img.width || totalH >= img.height) return;
    const std::uint32_t ox = (img.width - totalW) / 2u;
    const std::uint32_t oy = yCenter > totalH / 2u ? (yCenter - totalH / 2u) : 0u;

    const std::uint32_t sh = (std::max)(1u, scale / 4u);
    for (std::uint32_t i = 0; i < len; ++i) {
        const auto* glyph = FindGlyph(text[i]);
        if (!glyph) continue;
        for (std::uint32_t row = 0; row < 7; ++row) {
            for (std::uint32_t col = 0; col < 5; ++col) {
                if (!(glyph->rows[row] & (0x10u >> col))) continue;
                for (std::uint32_t sy = 0; sy < scale; ++sy) {
                    for (std::uint32_t sx = 0; sx < scale; ++sx) {
                        Plot(img, bgra, ox + i * adv + col * scale + sx + sh,
                             oy + row * scale + sy + sh, 0.02f, 0.01f, 0.012f);
                    }
                }
            }
        }
    }
    for (std::uint32_t i = 0; i < len; ++i) {
        const auto* glyph = FindGlyph(text[i]);
        if (!glyph) continue;
        for (std::uint32_t row = 0; row < 7; ++row) {
            for (std::uint32_t col = 0; col < 5; ++col) {
                if (!(glyph->rows[row] & (0x10u >> col))) continue;
                for (std::uint32_t sy = 0; sy < scale; ++sy) {
                    for (std::uint32_t sx = 0; sx < scale; ++sx) {
                        Plot(img, bgra, ox + i * adv + col * scale + sx,
                             oy + row * scale + sy, r, g, b);
                    }
                }
            }
        }
    }
}

} // namespace loading_plate_detail

inline LoadingPlateImage GenerateLoadingPlate(std::uint32_t width = 1024,
                                              std::uint32_t height = 512,
                                              bool bgra = false) {
    using namespace loading_plate_detail;
    LoadingPlateImage img;
    if (width < 128 || height < 64) return img;
    img.width = width;
    img.height = height;
    img.pixels.assign(static_cast<std::size_t>(width) * height * 4u, 0);

    const float cx = width * 0.5f;
    const float cy = height * 0.5f;
    const float radius = std::sqrt(cx * cx + cy * cy);

    for (std::uint32_t y = 0; y < height; ++y) {
        for (std::uint32_t x = 0; x < width; ++x) {
            const float dx = (x + 0.5f - cx) / radius;
            const float dy = (y + 0.5f - cy) / radius;
            const float vig = std::clamp(1.0f - std::sqrt(dx * dx + dy * dy) * 1.12f, 0.0f, 1.0f);
            float r = 0.032f + 0.088f * vig;
            float g = 0.012f + 0.022f * vig;
            float b = 0.016f + 0.028f * vig;
            const float horizon = (y + 0.5f) / height - 0.60f;
            const float glow = std::exp(-horizon * horizon * 120.0f) * 0.24f * (0.45f + 0.55f * vig);
            r += glow;
            g += glow * 0.14f;
            b += glow * 0.16f;
            if ((y % 3u) == 0u) {
                r *= 0.87f; g *= 0.87f; b *= 0.87f;
            }
            Plot(img, bgra, x, y, r, g, b);
        }
    }

    // Horzine crimson top/bottom bands & corner L-brackets
    const std::uint32_t border = (std::max)(3u, height / 96u);
    FillRect(img, bgra, 0, 0, width, border, 0.78f, 0.14f, 0.16f);
    FillRect(img, bgra, 0, height - border, width, border, 0.78f, 0.14f, 0.16f);

    const std::uint32_t m = (std::max)(12u, width / 40u);
    const std::uint32_t arm = (std::max)(24u, width / 18u);
    const std::uint32_t th = (std::max)(2u, height / 140u);
    FillRect(img, bgra, m, m, arm, th, 0.84f, 0.16f, 0.18f);
    FillRect(img, bgra, m, m, th, arm / 2u, 0.84f, 0.16f, 0.18f);
    FillRect(img, bgra, width - m - arm, m, arm, th, 0.84f, 0.16f, 0.18f);
    FillRect(img, bgra, width - m - th, m, th, arm / 2u, 0.84f, 0.16f, 0.18f);
    FillRect(img, bgra, m, height - m - th, arm, th, 0.84f, 0.16f, 0.18f);
    FillRect(img, bgra, m, height - m - arm / 2u, th, arm / 2u, 0.84f, 0.16f, 0.18f);
    FillRect(img, bgra, width - m - arm, height - m - th, arm, th, 0.84f, 0.16f, 0.18f);
    FillRect(img, bgra, width - m - th, height - m - arm / 2u, th, arm / 2u, 0.84f, 0.16f, 0.18f);

    // Header, main LOADING banner, crimson divider, and status line
    const std::uint32_t headScale = (std::max)(2u, width / 220u);
    const std::uint32_t mainScale = (std::max)(4u, width / 96u);
    const std::uint32_t subScale  = (std::max)(2u, width / 300u);

    DrawCenteredText(img, bgra, "KILLING FLOOR VR", height * 28u / 100u, headScale, 0.90f, 0.24f, 0.26f);
    DrawCenteredText(img, bgra, "LOADING", height * 50u / 100u, mainScale, 0.94f, 0.92f, 0.90f);

    const std::uint32_t ruleW = width * 44u / 100u;
    FillRect(img, bgra, (width - ruleW) / 2u, height * 65u / 100u, ruleW, (std::max)(3u, height / 140u), 0.78f, 0.14f, 0.16f);
    DrawCenteredText(img, bgra, "HORZINE OPENXR BRIDGE", height * 76u / 100u, subScale, 0.62f, 0.66f, 0.70f);

    return img;
}

} // namespace kfvr::xr
