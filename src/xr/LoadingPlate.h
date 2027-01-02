#pragma once
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <Windows.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

namespace kfvr::xr {

// Authentic Killing Floor 1 VR loading quad baked once into a static OpenXR
// swapchain. Dynamically composites the owner's locally installed Killing Floor
// splash artwork (Help\KillingFloorLogo.bmp) when present — never bundling any
// Tripwire assets — paired with crisp anti-aliased Windows TrueType typography
// (zero blocky 5x7 pixel-art fonts or pixel brackets!).
struct LoadingPlateImage {
    std::uint32_t width = 0;
    std::uint32_t height = 0;
    std::vector<std::uint8_t> pixels;
};

namespace loading_plate_detail {

struct RgbImage {
    std::uint32_t w = 0, h = 0;
    std::vector<std::uint8_t> rgb; // RGB interleaved, top-down
};

inline std::uint8_t ToByte(float v) noexcept {
    return static_cast<std::uint8_t>(std::clamp(v, 0.0f, 1.0f) * 255.0f + 0.5f);
}

inline std::uint32_t HashU32(std::uint32_t x) noexcept {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return x;
}

inline bool LoadLocalBmp(const std::wstring& path, RgbImage& out) noexcept {
    try {
        std::ifstream f(path, std::ios::binary | std::ios::ate);
        if (!f) return false;
        const auto sz = f.tellg();
        if (sz < 54 || sz > 16 * 1024 * 1024) return false;
        std::vector<std::uint8_t> data(static_cast<std::size_t>(sz));
        f.seekg(0);
        if (!f.read(reinterpret_cast<char*>(data.data()), sz)) return false;
        if (data[0] != 'B' || data[1] != 'M') return false;

        std::uint32_t pixelOff = 0, dibSize = 0, comp = 0, clrUsed = 0;
        std::int32_t w = 0, h = 0;
        std::uint16_t bpp = 0;
        std::memcpy(&pixelOff, data.data() + 10, 4);
        std::memcpy(&dibSize,  data.data() + 14, 4);
        std::memcpy(&w,        data.data() + 18, 4);
        std::memcpy(&h,        data.data() + 22, 4);
        std::memcpy(&bpp,      data.data() + 28, 2);
        std::memcpy(&comp,     data.data() + 30, 4);
        std::memcpy(&clrUsed,  data.data() + 46, 4);

        const bool topDown = (h < 0);
        const std::uint32_t uw = static_cast<std::uint32_t>(w > 0 ? w : 0);
        const std::uint32_t uh = static_cast<std::uint32_t>(topDown ? -h : h);
        if (uw < 32 || uh < 32 || uw > 4096 || uh > 4096) return false;
        if (comp != 0 || (bpp != 8 && bpp != 24 && bpp != 32)) return false;

        const std::size_t stride = ((static_cast<std::size_t>(uw) * bpp + 31u) / 32u) * 4u;
        if (pixelOff + stride * uh > data.size()) return false;

        std::size_t paletteOff = 14u + dibSize;
        std::uint32_t palEntries = (bpp == 8) ? (clrUsed ? clrUsed : 256u) : 0u;
        if (bpp == 8 && paletteOff + palEntries * 4u > data.size()) return false;

        out.w = uw;
        out.h = uh;
        out.rgb.assign(static_cast<std::size_t>(uw) * uh * 3u, 0);
        for (std::uint32_t y = 0; y < uh; ++y) {
            const std::uint32_t srcY = topDown ? y : (uh - 1u - y);
            const std::uint8_t* row = data.data() + pixelOff + static_cast<std::size_t>(srcY) * stride;
            std::uint8_t* dst = out.rgb.data() + static_cast<std::size_t>(y) * uw * 3u;
            for (std::uint32_t x = 0; x < uw; ++x) {
                if (bpp == 8) {
                    const std::uint32_t idx = (std::min)(static_cast<std::uint32_t>(row[x]), palEntries - 1u);
                    const std::uint8_t* pal = data.data() + paletteOff + idx * 4u;
                    dst[x * 3 + 0] = pal[2];
                    dst[x * 3 + 1] = pal[1];
                    dst[x * 3 + 2] = pal[0];
                } else if (bpp == 24) {
                    dst[x * 3 + 0] = row[x * 3 + 2];
                    dst[x * 3 + 1] = row[x * 3 + 1];
                    dst[x * 3 + 2] = row[x * 3 + 0];
                } else {
                    dst[x * 3 + 0] = row[x * 4 + 2];
                    dst[x * 3 + 1] = row[x * 4 + 1];
                    dst[x * 3 + 2] = row[x * 4 + 0];
                }
            }
        }
        return true;
    } catch (...) {
        return false;
    }
}

inline bool LoadLocalKillingFloorSplash(RgbImage& out) noexcept {
    wchar_t buf[MAX_PATH]{};
    const DWORD n = GetEnvironmentVariableW(L"KFVR_GAME_DIR", buf, MAX_PATH);
    if (n > 0 && n < MAX_PATH) {
        std::wstring base(buf);
        while (!base.empty() && (base.back() == L'\\' || base.back() == L'/')) base.pop_back();
        if (LoadLocalBmp(base + L"\\Help\\KillingFloorLogo.bmp", out)) return true;
        if (LoadLocalBmp(base + L"\\System\\Splash.bmp", out)) return true;
    }
    return false;
}

inline void CompositeSplashArt(std::vector<std::uint8_t>& bgraDib, std::uint32_t width, std::uint32_t height,
                               const RgbImage& splash) noexcept {
    if (splash.w == 0 || splash.h == 0 || splash.rgb.empty()) return;
    // Place the official KF1 splash art centered in the upper-middle band, leaving
    // generous dark weathered margins for the frame and bottom LOADING caption.
    const std::uint32_t maxW = width * 70u / 100u;
    const std::uint32_t maxH = height * 68u / 100u;
    const float scale = (std::min)(static_cast<float>(maxW) / static_cast<float>(splash.w),
                                   static_cast<float>(maxH) / static_cast<float>(splash.h));
    const std::uint32_t dstW = (std::max)(1u, static_cast<std::uint32_t>(splash.w * scale));
    const std::uint32_t dstH = (std::max)(1u, static_cast<std::uint32_t>(splash.h * scale));
    const std::uint32_t dstX0 = (width - dstW) / 2u;
    const std::uint32_t dstY0 = (height * 43u / 100u > dstH / 2u) ? (height * 43u / 100u - dstH / 2u) : 14u;

    for (std::uint32_t dy = 0; dy < dstH; ++dy) {
        const std::uint32_t py = dstY0 + dy;
        if (py >= height) continue;
        const float fy = (static_cast<float>(dy) + 0.5f) / static_cast<float>(dstH) * static_cast<float>(splash.h) - 0.5f;
        const int y0 = std::clamp(static_cast<int>(std::floor(fy)), 0, static_cast<int>(splash.h) - 1);
        const int y1 = (std::min)(y0 + 1, static_cast<int>(splash.h) - 1);
        const float ty = std::clamp(fy - static_cast<float>(y0), 0.0f, 1.0f);

        // Soft vignette feather on the outer 7% edges so splash art merges seamlessly into dark steel
        const float ey = (std::min)(static_cast<float>(dy) / (dstH * 0.07f + 1.0f),
                                    static_cast<float>(dstH - 1u - dy) / (dstH * 0.07f + 1.0f));
        for (std::uint32_t dx = 0; dx < dstW; ++dx) {
            const std::uint32_t px = dstX0 + dx;
            if (px >= width) continue;
            const float fx = (static_cast<float>(dx) + 0.5f) / static_cast<float>(dstW) * static_cast<float>(splash.w) - 0.5f;
            const int x0 = std::clamp(static_cast<int>(std::floor(fx)), 0, static_cast<int>(splash.w) - 1);
            const int x1 = (std::min)(x0 + 1, static_cast<int>(splash.w) - 1);
            const float tx = std::clamp(fx - static_cast<float>(x0), 0.0f, 1.0f);

            const float ex = (std::min)(static_cast<float>(dx) / (dstW * 0.07f + 1.0f),
                                        static_cast<float>(dstW - 1u - dx) / (dstW * 0.07f + 1.0f));
            const float alpha = std::clamp((std::min)(ex, ey), 0.0f, 1.0f);

            const auto* p00 = &splash.rgb[(static_cast<std::size_t>(y0) * splash.w + x0) * 3u];
            const auto* p10 = &splash.rgb[(static_cast<std::size_t>(y0) * splash.w + x1) * 3u];
            const auto* p01 = &splash.rgb[(static_cast<std::size_t>(y1) * splash.w + x0) * 3u];
            const auto* p11 = &splash.rgb[(static_cast<std::size_t>(y1) * splash.w + x1) * 3u];

            float r = (p00[0] * (1.f - tx) + p10[0] * tx) * (1.f - ty) + (p01[0] * (1.f - tx) + p11[0] * tx) * ty;
            float g = (p00[1] * (1.f - tx) + p10[1] * tx) * (1.f - ty) + (p01[1] * (1.f - tx) + p11[1] * tx) * ty;
            float b = (p00[2] * (1.f - tx) + p10[2] * tx) * (1.f - ty) + (p01[2] * (1.f - tx) + p11[2] * tx) * ty;

            auto* dst = &bgraDib[(static_cast<std::size_t>(py) * width + px) * 4u];
            dst[0] = static_cast<std::uint8_t>(std::clamp(dst[0] * (1.f - alpha) + b * alpha, 0.f, 255.f));
            dst[1] = static_cast<std::uint8_t>(std::clamp(dst[1] * (1.f - alpha) + g * alpha, 0.f, 255.f));
            dst[2] = static_cast<std::uint8_t>(std::clamp(dst[2] * (1.f - alpha) + r * alpha, 0.f, 255.f));
            dst[3] = 255;
        }
    }
}

inline void DrawGdiCenteredText(HDC dc, const wchar_t* text, int width, int yCenter,
                                int fontPx, int weight, const wchar_t* faceName,
                                COLORREF textColor, int trackingPx = 0) noexcept {
    HFONT font = CreateFontW(-fontPx, 0, 0, 0, weight, FALSE, FALSE, FALSE,
                             DEFAULT_CHARSET, OUT_TT_PRECIS, CLIP_DEFAULT_PRECIS,
                             ANTIALIASED_QUALITY, DEFAULT_PITCH | FF_SWISS, faceName);
    if (!font) return;
    HGDIOBJ prev = SelectObject(dc, font);
    SetBkMode(dc, TRANSPARENT);
    SetTextCharacterExtra(dc, trackingPx);

    RECT rc{0, yCenter - fontPx, width, yCenter + fontPx};
    // Crisp dark drop shadow matching KF1's *DS drop-shadowed typography
    RECT sh = rc;
    OffsetRect(&sh, (std::max)(2, fontPx / 20), (std::max)(2, fontPx / 20));
    SetTextColor(dc, RGB(8, 6, 6));
    DrawTextW(dc, text, -1, &sh, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);

    SetTextColor(dc, textColor);
    DrawTextW(dc, text, -1, &rc, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);

    SetTextCharacterExtra(dc, 0);
    SelectObject(dc, prev);
    DeleteObject(font);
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

    // Allocate a top-down 32-bit BGRA GDI DIB section so we can paint gritty KF1
    // background, composite local KF1 splash art, and render crisp anti-aliased TrueType fonts!
    BITMAPINFO bmi{};
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = static_cast<LONG>(width);
    bmi.bmiHeader.biHeight = -static_cast<LONG>(height); // top-down
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;

    void* dibBits = nullptr;
    HDC memDc = CreateCompatibleDC(nullptr);
    HBITMAP dib = memDc ? CreateDIBSection(memDc, &bmi, DIB_RGB_COLORS, &dibBits, nullptr, 0) : nullptr;
    HGDIOBJ oldBmp = (memDc && dib) ? SelectObject(memDc, dib) : nullptr;

    std::vector<std::uint8_t> workBuf;
    std::uint8_t* raw = nullptr;
    if (dibBits) {
        raw = static_cast<std::uint8_t*>(dibBits);
    } else {
        workBuf.assign(static_cast<std::size_t>(width) * height * 4u, 0);
        raw = workBuf.data();
    }

    // 1. Dark weathered Killing Floor charcoal-grime background with subtle radial vignette
    const float cx = width * 0.5f;
    const float cy = height * 0.46f;
    const float radius = std::sqrt(cx * cx + cy * cy);
    for (std::uint32_t y = 0; y < height; ++y) {
        for (std::uint32_t x = 0; x < width; ++x) {
            const float dx = (x + 0.5f - cx) / radius;
            const float dy = (y + 0.5f - cy) / radius;
            const float vig = std::clamp(1.0f - std::sqrt(dx * dx + dy * dy) * 1.15f, 0.0f, 1.0f);
            // Subtle organic film grain (matches KF1 menu_grime rather than CRT scanlines!)
            const float grain = (static_cast<float>(HashU32(x * 73856093u ^ y * 19349663u) & 255u) / 255.0f - 0.5f) * 0.024f;
            const float r = std::clamp(0.055f + 0.068f * vig + grain, 0.0f, 1.0f);
            const float g = std::clamp(0.050f + 0.052f * vig + grain, 0.0f, 1.0f);
            const float b = std::clamp(0.048f + 0.048f * vig + grain, 0.0f, 1.0f);
            auto* px = &raw[(static_cast<std::size_t>(y) * width + x) * 4u];
            px[0] = ToByte(b);
            px[1] = ToByte(g);
            px[2] = ToByte(r);
            px[3] = 255;
        }
    }

    // 2. Weathered KF1 blood-red top/bottom edge trim & brushed steel inner frame (matches KF1 Thick_border palette)
    const std::uint32_t border = (std::max)(4u, height / 96u);
    auto fillBgra = [&](std::uint32_t x0, std::uint32_t y0, std::uint32_t w, std::uint32_t h,
                        std::uint8_t r, std::uint8_t g, std::uint8_t b) {
        const std::uint32_t x1 = (std::min)(width, x0 + w);
        const std::uint32_t y1 = (std::min)(height, y0 + h);
        for (std::uint32_t y = y0; y < y1; ++y) {
            for (std::uint32_t x = x0; x < x1; ++x) {
                auto* px = &raw[(static_cast<std::size_t>(y) * width + x) * 4u];
                px[0] = b; px[1] = g; px[2] = r; px[3] = 255;
            }
        }
    };
    fillBgra(0, 0, width, border, 168, 30, 26);
    fillBgra(0, height - border, width, border, 168, 30, 26);
    fillBgra(0, border, border, height - border * 2u, 72, 70, 64);
    fillBgra(width - border, border, border, height - border * 2u, 72, 70, 64);
    // Double weathered inner bevel matching KF_InterfaceArt_tex.Menu.Thin_border
    const std::uint32_t inset = border + 8u;
    fillBgra(inset, inset, width - inset * 2u, 2u, 112, 110, 100);
    fillBgra(inset, height - inset - 2u, width - inset * 2u, 2u, 112, 110, 100);
    fillBgra(inset, inset, 2u, height - inset * 2u, 86, 84, 78);
    fillBgra(width - inset - 2u, inset, 2u, height - inset * 2u, 86, 84, 78);

    // 3. Composite the player's own local Killing Floor 1 splash artwork when available
    RgbImage splash;
    const bool hasSplash = LoadLocalKillingFloorSplash(splash);
    if (hasSplash) {
        std::vector<std::uint8_t> tmp(raw, raw + static_cast<std::size_t>(width) * height * 4u);
        CompositeSplashArt(tmp, width, height, splash);
        std::memcpy(raw, tmp.data(), tmp.size());
    }

    // 4. Crisp anti-aliased Windows TrueType typography styled 1:1 with KF1 olive-parchment & crimson
    if (memDc && dib) {
        GdiFlush();
        if (hasSplash) {
            const std::uint32_t ruleW = width * 54u / 100u;
            fillBgra((width - ruleW) / 2u, height * 79u / 100u, ruleW, 2u, 168, 32, 28);
            DrawGdiCenteredText(memDc, L"LOADING...", static_cast<int>(width), static_cast<int>(height * 87u / 100u),
                                (std::max)(22, static_cast<int>(height / 14u)), FW_BOLD, L"Impact", RGB(232, 228, 214), 5);
            DrawGdiCenteredText(memDc, L"KILLING FLOOR 1  //  NATIVE VR", static_cast<int>(width), static_cast<int>(height * 94u / 100u),
                                (std::max)(13, static_cast<int>(height / 32u)), FW_SEMIBOLD, L"Arial", RGB(175, 176, 158), 3);
        } else {
            DrawGdiCenteredText(memDc, L"KILLING FLOOR", static_cast<int>(width), static_cast<int>(height * 31u / 100u),
                                (std::max)(36, static_cast<int>(height / 7u)), FW_HEAVY, L"Impact", RGB(198, 38, 34), 6);
            DrawGdiCenteredText(memDc, L"LOADING...", static_cast<int>(width), static_cast<int>(height * 54u / 100u),
                                (std::max)(28, static_cast<int>(height / 10u)), FW_BOLD, L"Arial", RGB(236, 234, 220), 4);
            const std::uint32_t ruleW = width * 46u / 100u;
            fillBgra((width - ruleW) / 2u, height * 67u / 100u, ruleW, 2u, 168, 32, 28);
            DrawGdiCenteredText(memDc, L"NATIVE VIRTUAL REALITY", static_cast<int>(width), static_cast<int>(height * 76u / 100u),
                                (std::max)(16, static_cast<int>(height / 22u)), FW_SEMIBOLD, L"Arial", RGB(175, 176, 158), 3);
        }
        GdiFlush();
    }

    // 5. Copy to RGBA or BGRA output with guaranteed A = 255
    img.pixels.resize(static_cast<std::size_t>(width) * height * 4u);
    const std::size_t pxCount = static_cast<std::size_t>(width) * height;
    for (std::size_t i = 0; i < pxCount; ++i) {
        const std::uint8_t b = raw[i * 4 + 0];
        const std::uint8_t g = raw[i * 4 + 1];
        const std::uint8_t r = raw[i * 4 + 2];
        if (bgra) {
            img.pixels[i * 4 + 0] = b;
            img.pixels[i * 4 + 1] = g;
            img.pixels[i * 4 + 2] = r;
            img.pixels[i * 4 + 3] = 255;
        } else {
            img.pixels[i * 4 + 0] = r;
            img.pixels[i * 4 + 1] = g;
            img.pixels[i * 4 + 2] = b;
            img.pixels[i * 4 + 3] = 255;
        }
    }

    if (memDc) {
        if (oldBmp) SelectObject(memDc, oldBmp);
        if (dib) DeleteObject(dib);
        DeleteDC(memDc);
    }
    return img;
}

} // namespace kfvr::xr
