#include "DesktopMirrorWindow.h"
#include <cmath>
#include <cstdlib>
#include <iostream>
#include <vector>

namespace {
void Require(bool ok, const char* msg) {
    if (!ok) {
        std::cerr << "FAIL: " << msg << "\n";
        std::exit(1);
    }
}

bool Near(float a, float b, float eps = 1e-4f) {
    return std::fabs(a - b) <= eps;
}

void TestCropMath() {
    // 16:9 desktop window viewing a near-square VR eye (3072x3264):
    // must keep full width (uScale=1) and center-crop vertically.
    const auto c1 = kfvr::xr::ComputeMirrorCropUv(3072, 3264, 1280, 720);
    const float expectedVScale = (3072.0f / 3264.0f) / (1280.0f / 720.0f);
    Require(Near(c1.u0, 0.0f) && Near(c1.uScale, 1.0f), "wide window keeps full eye width");
    Require(Near(c1.vScale, expectedVScale) && Near(c1.v0, 0.5f * (1.0f - expectedVScale)), "wide window center-crops vertically");

    // Tall portrait window viewing a wider eye: keeps full height, center-crops horizontally.
    const auto c2 = kfvr::xr::ComputeMirrorCropUv(2000, 1000, 600, 800);
    const float expectedUScale = (600.0f / 800.0f) / (2000.0f / 1000.0f);
    Require(Near(c2.v0, 0.0f) && Near(c2.vScale, 1.0f), "tall window keeps full eye height");
    Require(Near(c2.uScale, expectedUScale) && Near(c2.u0, 0.5f * (1.0f - expectedUScale)), "tall window center-crops horizontally");

    // Matching aspect ratio: no crop.
    const auto c3 = kfvr::xr::ComputeMirrorCropUv(1280, 720, 1920, 1080);
    Require(Near(c3.u0, 0.0f) && Near(c3.v0, 0.0f) && Near(c3.uScale, 1.0f) && Near(c3.vScale, 1.0f), "matching aspect has identity UV");
}

void TestFormatHelpers() {
    using namespace kfvr::xr;
    Require(TypelessFormatForMirror(DXGI_FORMAT_R8G8B8A8_UNORM_SRGB) == DXGI_FORMAT_R8G8B8A8_TYPELESS, "RGBA8 sRGB -> typeless");
    Require(TypelessFormatForMirror(DXGI_FORMAT_R8G8B8A8_UNORM) == DXGI_FORMAT_R8G8B8A8_TYPELESS, "RGBA8 unorm -> typeless");
    Require(TypelessFormatForMirror(DXGI_FORMAT_R8G8B8A8_TYPELESS) == DXGI_FORMAT_R8G8B8A8_TYPELESS, "RGBA8 typeless -> typeless");
    Require(UnormSrvFormatForMirror(DXGI_FORMAT_R8G8B8A8_UNORM_SRGB) == DXGI_FORMAT_R8G8B8A8_UNORM, "RGBA8 sRGB -> UNORM SRV");
    Require(TypelessFormatForMirror(DXGI_FORMAT_B8G8R8A8_UNORM_SRGB) == DXGI_FORMAT_B8G8R8A8_TYPELESS, "BGRA8 sRGB -> typeless");
    Require(UnormSrvFormatForMirror(DXGI_FORMAT_B8G8R8A8_UNORM_SRGB) == DXGI_FORMAT_B8G8R8A8_UNORM, "BGRA8 sRGB -> UNORM SRV");
}

void TestLiveD3D11Mirror() {
    Microsoft::WRL::ComPtr<ID3D11Device> device;
    Microsoft::WRL::ComPtr<ID3D11DeviceContext> ctx;
    const D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0};
    HRESULT hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                                   levels, 2, D3D11_SDK_VERSION, &device, nullptr, &ctx);
    if (FAILED(hr)) {
        hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                               levels, 2, D3D11_SDK_VERSION, &device, nullptr, &ctx);
    }
    Require(SUCCEEDED(hr) && device && ctx, "create D3D11 device for mirror test");

    kfvr::xr::DesktopMirrorWindow mirror;
    Require(mirror.Initialize(device.Get(), L"KFVR Mirror Unit Test", 320, 180, false, 0), "initialize DesktopMirrorWindow");
    Require(mirror.Active() && mirror.Handle() != nullptr, "mirror active after init");
    Require(mirror.ClientWidth() == 320 && mirror.ClientHeight() == 180, "mirror initial client dimensions");

    // Create a simulated OpenXR R8G8B8A8_UNORM_SRGB swapchain eye texture (NO SRV bind flag, alpha=0!)
    // Top & bottom 25% bands are red; center 50% band is known sRGB color (R=200, G=100, B=50, A=0).
    constexpr UINT eyeW = 256, eyeH = 256;
    std::vector<std::uint32_t> rgba(eyeW * eyeH);
    for (UINT y = 0; y < eyeH; ++y) {
        const bool centerBand = (y >= eyeH / 4 && y < (eyeH * 3) / 4);
        const std::uint32_t px = centerBand
            ? (std::uint32_t(200) | (std::uint32_t(100) << 8) | (std::uint32_t(50) << 16) | (std::uint32_t(0) << 24))
            : (std::uint32_t(255) | (std::uint32_t(0) << 8) | (std::uint32_t(0) << 16) | (std::uint32_t(0) << 24));
        for (UINT x = 0; x < eyeW; ++x) rgba[y * eyeW + x] = px;
    }

    D3D11_TEXTURE2D_DESC eyeDesc{};
    eyeDesc.Width = eyeW;
    eyeDesc.Height = eyeH;
    eyeDesc.MipLevels = 1;
    eyeDesc.ArraySize = 1;
    eyeDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM_SRGB;
    eyeDesc.SampleDesc.Count = 1;
    eyeDesc.Usage = D3D11_USAGE_DEFAULT;
    eyeDesc.BindFlags = D3D11_BIND_RENDER_TARGET; // Deliberately NO D3D11_BIND_SHADER_RESOURCE!
    D3D11_SUBRESOURCE_DATA initData{rgba.data(), eyeW * 4u, 0};
    Microsoft::WRL::ComPtr<ID3D11Texture2D> eyeTex;
    Require(SUCCEEDED(device->CreateTexture2D(&eyeDesc, &initData, &eyeTex)), "create simulated OpenXR SRGB eye texture");

    Require(mirror.RenderTexture(device.Get(), ctx.Get(), eyeTex.Get()), "render SRGB eye texture onto desktop mirror backbuffer");
    Require(mirror.BackBuffer() != nullptr, "mirror backbuffer valid");

    // Read back the center pixel of the BGRA8 swapchain backbuffer before Present().
    D3D11_TEXTURE2D_DESC bbDesc{};
    mirror.BackBuffer()->GetDesc(&bbDesc);
    D3D11_TEXTURE2D_DESC stgDesc = bbDesc;
    stgDesc.BindFlags = 0;
    stgDesc.Usage = D3D11_USAGE_STAGING;
    stgDesc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    Microsoft::WRL::ComPtr<ID3D11Texture2D> staging;
    Require(SUCCEEDED(device->CreateTexture2D(&stgDesc, nullptr, &staging)), "create staging readback texture");
    ctx->CopyResource(staging.Get(), mirror.BackBuffer());
    D3D11_MAPPED_SUBRESOURCE mapped{};
    Require(SUCCEEDED(ctx->Map(staging.Get(), 0, D3D11_MAP_READ, 0, &mapped)), "map staging texture");

    const auto* row = static_cast<const std::uint8_t*>(mapped.pData) + (bbDesc.Height / 2) * mapped.RowPitch;
    const auto* px = row + (bbDesc.Width / 2) * 4;
    // Backbuffer format is DXGI_FORMAT_B8G8R8A8_UNORM: byte order is B, G, R, A.
    const int b = px[0], g = px[1], r = px[2], a = px[3];
    ctx->Unmap(staging.Get(), 0);

    Require(std::abs(r - 200) <= 2 && std::abs(g - 100) <= 2 && std::abs(b - 50) <= 2,
            "1:1 sRGB channel preservation without double-gamma or R/B swap");
    Require(a == 255, "mirror output forces opaque alpha=255 even when eye alpha=0");
    Require(mirror.Present(), "present mirror swapchain");

    // Verify WM_SIZE triggers clean ResizeBuffers without losing valid rendering.
    SendMessageW(mirror.Handle(), WM_SIZE, SIZE_RESTORED, MAKELPARAM(400, 225));
    Require(mirror.RenderTexture(device.Get(), ctx.Get(), eyeTex.Get()), "render after resize");
    Require(mirror.ClientWidth() == 400 && mirror.ClientHeight() == 225, "updated dimensions after resize");
    Require(mirror.Present(), "present after resize");

    // Verify WM_CLOSE closes ONLY the mirror window cleanly without killing the process.
    SendMessageW(mirror.Handle(), WM_CLOSE, 0, 0);
    mirror.PumpMessages();
    Require(mirror.UserClosed() && !mirror.Active() && mirror.Handle() == nullptr, "WM_CLOSE closes mirror cleanly");
    Require(!mirror.PresentTexture(device.Get(), ctx.Get(), eyeTex.Get()), "PresentTexture is safe no-op after user close");
}

void RunHiddenLaunchChild() {
    Microsoft::WRL::ComPtr<ID3D11Device> device;
    Microsoft::WRL::ComPtr<ID3D11DeviceContext> ctx;
    const D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0};
    HRESULT hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                                   levels, 2, D3D11_SDK_VERSION, &device, nullptr, &ctx);
    if (FAILED(hr)) {
        hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                               levels, 2, D3D11_SDK_VERSION, &device, nullptr, &ctx);
    }
    Require(SUCCEEDED(hr) && device && ctx, "child D3D11 device");
    kfvr::xr::DesktopMirrorWindow mirror;
    Require(mirror.Initialize(device.Get(), L"KFVR Hidden-Launch Visibility Test", 320, 180, true, 0), "child mirror init");
    // Even though parent launched us with STARTF_USESHOWWINDOW + SW_HIDE,
    // the mirror window MUST be genuinely visible.
    Require(mirror.Visible(), "mirror window must be visible even when parent passed STARTF_USESHOWWINDOW|SW_HIDE");
    mirror.Reset();
}

void TestVisibilityUnderSwHideLaunch() {
    wchar_t exePath[MAX_PATH]{};
    const DWORD len = GetModuleFileNameW(nullptr, exePath, MAX_PATH);
    Require(len > 0 && len < MAX_PATH, "locate DesktopMirrorTests.exe");
    std::wstring cmd = L"\"";
    cmd += exePath;
    cmd += L"\" --child-hidden-launch";
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    PROCESS_INFORMATION pi{};
    Require(CreateProcessW(exePath, cmd.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi) != 0,
            "spawn hidden-launch child process");
    const DWORD wait = WaitForSingleObject(pi.hProcess, 15000);
    DWORD exitCode = 1;
    GetExitCodeProcess(pi.hProcess, &exitCode);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    Require(wait == WAIT_OBJECT_0 && exitCode == 0, "hidden-launch child verified mirror window is visible");
}
} // namespace

int main(int argc, char** argv) {
    if (argc == 2 && std::string(argv[1]) == "--child-hidden-launch") {
        RunHiddenLaunchChild();
        return 0;
    }
    TestCropMath();
    TestFormatHelpers();
    TestLiveD3D11Mirror();
    TestVisibilityUnderSwHideLaunch();
    std::cout << "{\"desktop_mirror_crop\":true,\"desktop_mirror_formats\":true,\"desktop_mirror_d3d11_render\":true,\"desktop_mirror_sw_hide_visible\":true}\n";
    return 0;
}
