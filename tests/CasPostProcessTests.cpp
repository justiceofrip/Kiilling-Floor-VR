#include "CasUpscaler.h"
#include "kfvr/ipc/FrameChannel.h"
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <vector>

#define REQUIRE(cond) do { if (!(cond)) { std::cerr << "FAIL at line " << __LINE__ << ": " #cond "\n"; return 1; } } while (0)

namespace {
bool ReadTexturePixels(ID3D11Device* dev, ID3D11DeviceContext* ctx, ID3D11Texture2D* tex, UINT w, UINT h, std::vector<std::uint8_t>& out) {
    D3D11_TEXTURE2D_DESC td{};
    tex->GetDesc(&td);
    td.Usage = D3D11_USAGE_STAGING;
    td.BindFlags = 0;
    td.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    Microsoft::WRL::ComPtr<ID3D11Texture2D> cpu;
    if (FAILED(dev->CreateTexture2D(&td, nullptr, &cpu))) return false;
    ctx->CopyResource(cpu.Get(), tex);
    D3D11_MAPPED_SUBRESOURCE map{};
    if (FAILED(ctx->Map(cpu.Get(), 0, D3D11_MAP_READ, 0, &map))) return false;
    out.resize(std::size_t(w) * h * 4u);
    for (UINT y = 0; y < h; ++y) {
        std::memcpy(&out[std::size_t(y) * w * 4u],
                    static_cast<const std::uint8_t*>(map.pData) + std::size_t(y) * map.RowPitch,
                    std::size_t(w) * 4u);
    }
    ctx->Unmap(cpu.Get(), 0);
    return true;
}
} // namespace

int main() {
    // 1. Verify FrameChannel PostProcessParams IPC round-trip (Host <-> Producer)
    {
        kfvr::ipc::FrameChannel host, prod;
        REQUIRE(host.CreateHost());
        REQUIRE(prod.ConnectProducer(host.Token()));
        kfvr::runtime::PostProcessParams sent{};
        sent.sirenIntensity = 0.85f;
        sent.sirenComfort = 1.0f;
        sent.sirenDirX = -0.6f;
        REQUIRE(prod.SendPostProcess(sent) == kfvr::ipc::ChannelResult::Ok);
        const auto got = host.ReadPostProcess();
        REQUIRE(std::fabs(got.sirenIntensity - 0.85f) < 1e-4f);
        REQUIRE(std::fabs(got.sirenComfort - 1.0f) < 1e-4f);
        REQUIRE(std::fabs(got.sirenDirX + 0.6f) < 1e-4f);
        prod.Close();
        host.Close();
    }

    // 2. Compile & execute real CasUpscaler D3D11 HLSL shaders on WARP for idle, Standard Siren & Comfort Siren!
    Microsoft::WRL::ComPtr<ID3D11Device> dev;
    Microsoft::WRL::ComPtr<ID3D11DeviceContext> ctx;
    const D3D_FEATURE_LEVEL flReq = D3D_FEATURE_LEVEL_11_0;
    const HRESULT hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, 0,
                                         &flReq, 1, D3D11_SDK_VERSION, &dev, nullptr, &ctx);
    REQUIRE(SUCCEEDED(hr) && dev && ctx);

    constexpr UINT W = 128, H = 128;
    kfvr::xr::CasUpscaler up;
    REQUIRE(up.Initialize(dev.Get(), W, H, DXGI_FORMAT_B8G8R8A8_UNORM));
    REQUIRE(up.Ready());

    // Upload a high-contrast checkerboard test pattern into eye 0 staging texture
    std::vector<std::uint8_t> src(W * H * 4u, 255);
    for (UINT y = 0; y < H; ++y) {
        for (UINT x = 0; x < W; ++x) {
            const bool hi = ((x / 8) + (y / 8)) % 2 == 0;
            auto* p = &src[(y * W + x) * 4u];
            p[0] = hi ? 220 : 30;
            p[1] = hi ? 200 : 30;
            p[2] = hi ? 180 : 30;
            p[3] = 255;
        }
    }
    ctx->UpdateSubresource(up.StagingTexture(0), 0, nullptr, src.data(), W * 4u, 0);

    D3D11_TEXTURE2D_DESC dstDesc{};
    dstDesc.Width = W; dstDesc.Height = H; dstDesc.MipLevels = 1; dstDesc.ArraySize = 1;
    dstDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM; dstDesc.SampleDesc.Count = 1;
    dstDesc.Usage = D3D11_USAGE_DEFAULT;
    dstDesc.BindFlags = D3D11_BIND_RENDER_TARGET;
    Microsoft::WRL::ComPtr<ID3D11Texture2D> dst;
    REQUIRE(SUCCEEDED(dev->CreateTexture2D(&dstDesc, nullptr, &dst)));

    // Idle pass-through (0% CAS, 0 Siren)
    std::vector<std::uint8_t> idlePx, stdPx, comfPx;
    REQUIRE(up.Apply(dev.Get(), ctx.Get(), 0, dst.Get(), DXGI_FORMAT_B8G8R8A8_UNORM, W, H, 0, {}, 1.0f));
    REQUIRE(ReadTexturePixels(dev.Get(), ctx.Get(), dst.Get(), W, H, idlePx));

    // Standard Siren Mode: acoustic wave refraction + radial blur + chromatic RGB split
    kfvr::runtime::PostProcessParams stdFx{0.9f, 0.0f, 0.5f, 0};
    REQUIRE(up.Apply(dev.Get(), ctx.Get(), 0, dst.Get(), DXGI_FORMAT_B8G8R8A8_UNORM, W, H, 50, stdFx, 2.5f));
    REQUIRE(ReadTexturePixels(dev.Get(), ctx.Get(), dst.Get(), W, H, stdPx));

    // Comfort Siren Mode: zero-warp circular optical blur + peripheral tunnel
    kfvr::runtime::PostProcessParams comfFx{0.9f, 1.0f, -0.5f, 0};
    REQUIRE(up.Apply(dev.Get(), ctx.Get(), 0, dst.Get(), DXGI_FORMAT_B8G8R8A8_UNORM, W, H, 50, comfFx, 2.5f));
    REQUIRE(ReadTexturePixels(dev.Get(), ctx.Get(), dst.Get(), W, H, comfPx));

    // Confirm Standard & Comfort modes both transform the frame cleanly and differ from idle + each other!
    std::size_t diffStd = 0, diffComf = 0, diffModes = 0;
    for (std::size_t i = 0; i < idlePx.size(); i += 4) {
        if (std::abs(int(stdPx[i]) - int(idlePx[i])) > 8 || std::abs(int(stdPx[i + 2]) - int(idlePx[i + 2])) > 8) ++diffStd;
        if (std::abs(int(comfPx[i]) - int(idlePx[i])) > 8 || std::abs(int(comfPx[i + 2]) - int(idlePx[i + 2])) > 8) ++diffComf;
        if (std::abs(int(stdPx[i + 2]) - int(comfPx[i + 2])) > 8) ++diffModes;
    }
    REQUIRE(diffStd > (W * H) / 4);
    REQUIRE(diffComf > (W * H) / 4);
    REQUIRE(diffModes > (W * H) / 8);

    // Outer circular corner in Comfort mode must be significantly darker than center (circular tunnel vignette!)
    const auto* corner = &comfPx[(2 * W + 2) * 4u];
    const auto* center = &comfPx[(64 * W + 64) * 4u];
    REQUIRE(int(corner[0]) + int(corner[1]) + int(corner[2]) < int(center[0]) + int(center[1]) + int(center[2]));

    std::cout << "CasPostProcessTests passed (diffStd=" << diffStd << ", diffComf=" << diffComf << ")\n";
    return 0;
}
