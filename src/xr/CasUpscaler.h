#pragma once
#include "kfvr/runtime/FrameProvider.h"
#include <Windows.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <wrl/client.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>

namespace kfvr::xr {

// Single-pass D3D11 VR Post-Processing & AMD FidelityFX CAS pass running per-eye
// across the full headset FOV right before OpenXR swapchain submission:
//  - AMD FidelityFX Contrast Adaptive Sharpening + spatial resampling
//  - True full-FOV GPU Siren Acoustic Distortion shader (zero flat quads / zero square borders!):
//      * Standard Mode: concentric refracting sound-wave ripples bending the real 3D world,
//        6-tap radial acoustic motion blur + chromatic RGB aberration split (matching KF1's
//        ScreamBlurScale), organic circular blood-pressure vignette & directional flare.
//      * Comfort Mode: zero UV warp & zero camera motion; smooth 9-tap circular optical defocus
//        blur + organic circular acoustic tunnel darkening & cold desaturation.
// Compiles HLSL via Windows' system d3dcompiler_47.dll so no extra redistributables are required.
class CasUpscaler {
public:
    bool Initialize(ID3D11Device* device, UINT renderW, UINT renderH, DXGI_FORMAT format) noexcept {
        Reset();
        if (!device || !renderW || !renderH) return false;
        HMODULE compiler = LoadLibraryExW(L"d3dcompiler_47.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!compiler) compiler = LoadLibraryW(L"d3dcompiler_47.dll");
        if (!compiler) return false;
        struct ModuleGuard {
            HMODULE h = nullptr;
            ~ModuleGuard() { if (h) FreeLibrary(h); }
        } compilerGuard{compiler};
        using CompileFn = HRESULT(WINAPI*)(LPCVOID, SIZE_T, LPCSTR, const D3D_SHADER_MACRO*,
                                           ID3DInclude*, LPCSTR, LPCSTR, UINT, UINT,
                                           ID3DBlob**, ID3DBlob**);
        auto compile = reinterpret_cast<CompileFn>(GetProcAddress(compiler, "D3DCompile"));
        if (!compile) return false;

        static constexpr char kVsSrc[] = R"HLSL(
struct VSOut { float4 pos : SV_Position; float2 uv : TEXCOORD0; };
VSOut main(uint id : SV_VertexID) {
    VSOut o;
    o.uv = float2((id << 1) & 2, id & 2);
    o.pos = float4(o.uv * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
    return o;
}
)HLSL";

        static constexpr char kPsSrc[] = R"HLSL(
Texture2D<float4> SrcTex : register(t0);
SamplerState LinearClamp : register(s0);
cbuffer CasParams : register(b0) {
    float2 InvSrcSize;
    float Peak;
    float Strength;
    float SirenIntensity;
    float SirenComfort;
    float SirenDirX;
    float TimeSec;
};

float3 SampleCas(float2 uv) {
    float3 e = SrcTex.SampleLevel(LinearClamp, uv, 0).rgb;
    if (Strength <= 0.001) return e;
    float3 b = SrcTex.SampleLevel(LinearClamp, uv + float2(0.0, -InvSrcSize.y), 0).rgb;
    float3 d = SrcTex.SampleLevel(LinearClamp, uv + float2(-InvSrcSize.x, 0.0), 0).rgb;
    float3 f = SrcTex.SampleLevel(LinearClamp, uv + float2(InvSrcSize.x, 0.0), 0).rgb;
    float3 h = SrcTex.SampleLevel(LinearClamp, uv + float2(0.0, InvSrcSize.y), 0).rgb;

    float3 a = SrcTex.SampleLevel(LinearClamp, uv + float2(-InvSrcSize.x, -InvSrcSize.y), 0).rgb;
    float3 c = SrcTex.SampleLevel(LinearClamp, uv + float2(InvSrcSize.x, -InvSrcSize.y), 0).rgb;
    float3 g = SrcTex.SampleLevel(LinearClamp, uv + float2(-InvSrcSize.x, InvSrcSize.y), 0).rgb;
    float3 i = SrcTex.SampleLevel(LinearClamp, uv + float2(InvSrcSize.x, InvSrcSize.y), 0).rgb;

    float3 mnRGB  = min(min(min(d, e), min(f, b)), h);
    float3 mnRGB2 = min(mnRGB, min(min(a, c), min(g, i)));
    mnRGB += mnRGB2;

    float3 mxRGB  = max(max(max(d, e), max(f, b)), h);
    float3 mxRGB2 = max(mxRGB, max(max(a, c), max(g, i)));
    mxRGB += mxRGB2;

    float3 rcpMRGB = rcp(max(mxRGB, 1e-5));
    float3 ampRGB  = sqrt(saturate(min(mnRGB, 2.0 - mxRGB) * rcpMRGB));

    float3 wRGB = ampRGB * Peak;
    float3 rcpWeightRGB = rcp(1.0 + 4.0 * wRGB);
    float3 outRGB = saturate(((b + d + f + h) * wRGB + e) * rcpWeightRGB);
    return lerp(e, outRGB, Strength);
}

float4 main(float4 pos : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
    float s = saturate(SirenIntensity);
    if (s <= 0.005) {
        return float4(SampleCas(uv), 1.0);
    }

    // Circular eye-space polar coordinates (100% curved full-FOV — zero square borders or flat quads!)
    float2 p = uv * 2.0 - 1.0;
    float r = length(p);
    float2 dir = (r > 1e-4) ? (p / r) : float2(0.0, 0.0);
    float ang = atan2(p.y, p.x);

    // Directional acoustic pressure bias toward the screaming Siren (-1 left .. +1 right)
    float sideAlign = saturate(p.x * SirenDirX * 0.65 + 0.35);
    float pulse = 0.84 + 0.16 * sin(TimeSec * 19.0);

    float3 col;
    if (SirenComfort >= 0.5) {
        // COMFORT MODE (zero UV refraction / zero camera motion sickness):
        // Smooth 9-tap circular optical defocus blur + organic circular acoustic tunnel blackout!
        float blurR = (0.0045 + 0.0115 * r) * s;
        float3 sum = SampleCas(uv) * 0.24;
        sum += SrcTex.SampleLevel(LinearClamp, clamp(uv + float2( blurR,  0.0), 0.001, 0.999), 0).rgb * 0.11;
        sum += SrcTex.SampleLevel(LinearClamp, clamp(uv + float2(-blurR,  0.0), 0.001, 0.999), 0).rgb * 0.11;
        sum += SrcTex.SampleLevel(LinearClamp, clamp(uv + float2( 0.0,  blurR), 0.001, 0.999), 0).rgb * 0.11;
        sum += SrcTex.SampleLevel(LinearClamp, clamp(uv + float2( 0.0, -blurR), 0.001, 0.999), 0).rgb * 0.11;
        float diag = blurR * 0.7071;
        sum += SrcTex.SampleLevel(LinearClamp, clamp(uv + float2( diag,  diag), 0.001, 0.999), 0).rgb * 0.08;
        sum += SrcTex.SampleLevel(LinearClamp, clamp(uv + float2(-diag,  diag), 0.001, 0.999), 0).rgb * 0.08;
        sum += SrcTex.SampleLevel(LinearClamp, clamp(uv + float2( diag, -diag), 0.001, 0.999), 0).rgb * 0.08;
        sum += SrcTex.SampleLevel(LinearClamp, clamp(uv + float2(-diag, -diag), 0.001, 0.999), 0).rgb * 0.08;

        // Cold ear-ringing desaturation + smooth circular tunnel closing in as Siren nears
        float lum = dot(sum, float3(0.299, 0.587, 0.114));
        col = lerp(sum, float3(lum, lum * 0.96, lum * 1.02), s * 0.48);

        float tunnelInner = lerp(0.92, 0.34, s);
        float tunnelOuter = lerp(1.38, 0.96, s);
        float tunnel = smoothstep(tunnelInner, tunnelOuter, r);
        // Subtle arterial crimson rim glow + darkened circular tunnel
        float rimBand = smoothstep(tunnelInner - 0.12, tunnelInner + 0.18, r) * (1.0 - tunnel * 0.65);
        col *= (1.0 - tunnel * (0.86 * s));
        col += float3(0.24, 0.025, 0.035) * rimBand * s * pulse * (0.70 + 0.60 * sideAlign);
    } else {
        // STANDARD MODE (1:1 KF1 ZombieSiren acoustic blast in true full-FOV VR):
        // 1. Concentric sonic shockwaves physically refracting & rippling the real 3D scene!
        float w1 = sin(r * 25.0 - TimeSec * 24.0);
        float w2 = sin(r * 43.0 - TimeSec * 36.0 + sin(ang * 3.0 + TimeSec * 4.5) * 1.25);
        float w3 = sin(p.y * 56.0 + TimeSec * 31.0) * 0.28;
        float waveEnv = smoothstep(0.02, 0.36, r);
        float wave = (w1 * 0.56 + w2 * 0.34 + w3) * waveEnv;

        float2 tang = float2(-dir.y, dir.x);
        float2 refractOff = dir * (wave * 0.0155 * s) + tang * (w2 * 0.0045 * s * waveEnv);
        float2 wuv = clamp(uv + refractOff, float2(0.002, 0.002), float2(0.998, 0.998));

        // 2. 5-tap radial acoustic motion blur + prismatic RGB chromatic aberration split
        float blurAmt = (0.011 + 0.025 * r) * s;
        float chroma  = (0.006 + 0.016 * r) * s;
        float3 split;
        split.r = SrcTex.SampleLevel(LinearClamp, clamp(wuv + dir * (chroma + blurAmt * 0.30), 0.001, 0.999), 0).r;
        split.g = SampleCas(wuv).g;
        split.b = SrcTex.SampleLevel(LinearClamp, clamp(wuv - dir * (chroma + blurAmt * 0.30), 0.001, 0.999), 0).b;

        float3 smear = split * 0.36;
        smear += SrcTex.SampleLevel(LinearClamp, clamp(wuv + dir * (blurAmt * 0.48), 0.001, 0.999), 0).rgb * 0.20;
        smear += SrcTex.SampleLevel(LinearClamp, clamp(wuv - dir * (blurAmt * 0.48), 0.001, 0.999), 0).rgb * 0.20;
        smear += SrcTex.SampleLevel(LinearClamp, clamp(wuv + dir * (blurAmt * 0.95), 0.001, 0.999), 0).rgb * 0.12;
        smear += SrcTex.SampleLevel(LinearClamp, clamp(wuv - dir * (blurAmt * 0.95), 0.001, 0.999), 0).rgb * 0.12;

        // 3. Acoustic shockwave caustic shimmer right on the refracting pressure crests
        float crest = pow(saturate(w1 * 0.5 + 0.5), 5.0) * waveEnv;
        smear *= (1.0 + crest * 0.16 * s);

        // 4. Cold horror desaturation + circular vascular blood-pressure darkening + Siren-side glow
        float lum = dot(smear, float3(0.299, 0.587, 0.114));
        col = lerp(smear, float3(lum * 1.04, lum * 0.92, lum * 0.98), s * 0.42);

        float periph = smoothstep(0.46, 1.24, r);
        col *= (1.0 - periph * 0.54 * s);
        col += float3(0.28, 0.02, 0.04) * periph * s * pulse * (0.65 + 0.70 * sideAlign);
    }

    return float4(saturate(col), 1.0);
}
)HLSL";

        Microsoft::WRL::ComPtr<ID3DBlob> vsBlob, psBlob, errBlob;
        HRESULT hr = compile(kVsSrc, sizeof(kVsSrc) - 1, "CasVS", nullptr, nullptr,
                             "main", "vs_5_0", D3DCOMPILE_OPTIMIZATION_LEVEL3, 0, &vsBlob, &errBlob);
        if (FAILED(hr)) return false;
        hr = compile(kPsSrc, sizeof(kPsSrc) - 1, "CasPS", nullptr, nullptr,
                     "main", "ps_5_0", D3DCOMPILE_OPTIMIZATION_LEVEL3, 0, &psBlob, &errBlob);
        if (FAILED(hr)) return false;

        if (FAILED(device->CreateVertexShader(vsBlob->GetBufferPointer(), vsBlob->GetBufferSize(), nullptr, &vs_))) return false;
        if (FAILED(device->CreatePixelShader(psBlob->GetBufferPointer(), psBlob->GetBufferSize(), nullptr, &ps_))) return false;

        D3D11_SAMPLER_DESC samp{};
        samp.Filter = D3D11_FILTER_MIN_MAG_LINEAR_MIP_POINT;
        samp.AddressU = samp.AddressV = samp.AddressW = D3D11_TEXTURE_ADDRESS_CLAMP;
        samp.MaxLOD = D3D11_FLOAT32_MAX;
        if (FAILED(device->CreateSamplerState(&samp, &sampler_))) return false;

        D3D11_BUFFER_DESC cbDesc{};
        cbDesc.ByteWidth = 32;
        cbDesc.Usage = D3D11_USAGE_DYNAMIC;
        cbDesc.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
        cbDesc.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
        if (FAILED(device->CreateBuffer(&cbDesc, nullptr, &cb_))) return false;

        D3D11_RASTERIZER_DESC rs{};
        rs.FillMode = D3D11_FILL_SOLID;
        rs.CullMode = D3D11_CULL_NONE;
        rs.DepthClipEnable = FALSE;
        if (FAILED(device->CreateRasterizerState(&rs, &raster_))) return false;

        D3D11_BLEND_DESC bd{};
        bd.RenderTarget[0].RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_ALL;
        if (FAILED(device->CreateBlendState(&bd, &blend_))) return false;

        D3D11_TEXTURE2D_DESC td{};
        td.Width = renderW;
        td.Height = renderH;
        td.MipLevels = 1;
        td.ArraySize = 1;
        td.Format = format;
        td.SampleDesc.Count = 1;
        td.Usage = D3D11_USAGE_DEFAULT;
        td.BindFlags = D3D11_BIND_SHADER_RESOURCE;
        for (unsigned eye = 0; eye < 2; ++eye) {
            if (FAILED(device->CreateTexture2D(&td, nullptr, &staging_[eye]))) {
                Reset();
                return false;
            }
            if (FAILED(device->CreateShaderResourceView(staging_[eye].Get(), nullptr, &srvs_[eye]))) {
                Reset();
                return false;
            }
        }
        renderWidth_ = renderW;
        renderHeight_ = renderH;
        ready_ = true;
        return true;
    }

    bool Ready() const noexcept { return ready_; }
    ID3D11Texture2D* StagingTexture(unsigned eye) const noexcept { return eye < 2 ? staging_[eye].Get() : nullptr; }

    bool Apply(ID3D11Device* device, ID3D11DeviceContext* ctx, unsigned eye,
               ID3D11Texture2D* dstTexture, DXGI_FORMAT rtvFormat,
               UINT dstW, UINT dstH, unsigned sharpnessPercent,
               const runtime::PostProcessParams& postFx = {}, float timeSec = 0.0f) noexcept {
        if (!ready_ || !device || !ctx || eye > 1 || !dstTexture || !dstW || !dstH) return false;

        D3D11_RENDER_TARGET_VIEW_DESC rtvDesc{};
        rtvDesc.Format = rtvFormat;
        rtvDesc.ViewDimension = D3D11_RTV_DIMENSION_TEXTURE2D;
        rtvDesc.Texture2D.MipSlice = 0;
        Microsoft::WRL::ComPtr<ID3D11RenderTargetView> rtv;
        if (FAILED(device->CreateRenderTargetView(dstTexture, &rtvDesc, &rtv))) return false;

        const float sharp = std::clamp(float(sharpnessPercent) / 100.0f, 0.0f, 1.0f);
        const float peak = -1.0f / (8.0f - 3.0f * sharp);
        const float sirenI = std::isfinite(postFx.sirenIntensity) ? std::clamp(postFx.sirenIntensity, 0.0f, 1.0f) : 0.0f;
        const float sirenC = std::isfinite(postFx.sirenComfort) ? std::clamp(postFx.sirenComfort, 0.0f, 1.0f) : 0.0f;
        const float sirenX = std::isfinite(postFx.sirenDirX) ? std::clamp(postFx.sirenDirX, -1.0f, 1.0f) : 0.0f;
        const float tSec = std::isfinite(timeSec) ? timeSec : 0.0f;

        struct Params {
            float invX, invY, peak, strength;
            float sirenIntensity, sirenComfort, sirenDirX, timeSec;
        };
        static_assert(sizeof(Params) == 32);

        D3D11_MAPPED_SUBRESOURCE mapped{};
        if (FAILED(ctx->Map(cb_.Get(), 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped))) return false;
        const Params params{
            1.0f / float(renderWidth_), 1.0f / float(renderHeight_), peak, sharp > 0.001f ? 1.0f : 0.0f,
            sirenI, sirenC, sirenX, tSec
        };
        std::memcpy(mapped.pData, &params, sizeof(params));
        ctx->Unmap(cb_.Get(), 0);

        ID3D11RenderTargetView* rtvs[] = {rtv.Get()};
        ID3D11ShaderResourceView* srvs[] = {srvs_[eye].Get()};
        ID3D11SamplerState* samps[] = {sampler_.Get()};
        ID3D11Buffer* cbs[] = {cb_.Get()};
        D3D11_VIEWPORT vp{0.0f, 0.0f, float(dstW), float(dstH), 0.0f, 1.0f};

        ctx->OMSetRenderTargets(1, rtvs, nullptr);
        ctx->OMSetBlendState(blend_.Get(), nullptr, 0xFFFFFFFFu);
        ctx->RSSetState(raster_.Get());
        ctx->RSSetViewports(1, &vp);
        ctx->IASetInputLayout(nullptr);
        ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        ctx->VSSetShader(vs_.Get(), nullptr, 0);
        ctx->PSSetShader(ps_.Get(), nullptr, 0);
        ctx->PSSetShaderResources(0, 1, srvs);
        ctx->PSSetSamplers(0, 1, samps);
        ctx->PSSetConstantBuffers(0, 1, cbs);
        ctx->Draw(3, 0);

        ID3D11ShaderResourceView* nullSrv[] = {nullptr};
        ID3D11RenderTargetView* nullRtv[] = {nullptr};
        ctx->PSSetShaderResources(0, 1, nullSrv);
        ctx->OMSetRenderTargets(1, nullRtv, nullptr);
        return true;
    }

    void Reset() noexcept {
        ready_ = false;
        renderWidth_ = renderHeight_ = 0;
        for (auto& s : srvs_) s.Reset();
        for (auto& t : staging_) t.Reset();
        blend_.Reset();
        raster_.Reset();
        cb_.Reset();
        sampler_.Reset();
        ps_.Reset();
        vs_.Reset();
    }

private:
    bool ready_ = false;
    UINT renderWidth_ = 0, renderHeight_ = 0;
    Microsoft::WRL::ComPtr<ID3D11VertexShader> vs_;
    Microsoft::WRL::ComPtr<ID3D11PixelShader> ps_;
    Microsoft::WRL::ComPtr<ID3D11SamplerState> sampler_;
    Microsoft::WRL::ComPtr<ID3D11Buffer> cb_;
    Microsoft::WRL::ComPtr<ID3D11RasterizerState> raster_;
    Microsoft::WRL::ComPtr<ID3D11BlendState> blend_;
    std::array<Microsoft::WRL::ComPtr<ID3D11Texture2D>, 2> staging_;
    std::array<Microsoft::WRL::ComPtr<ID3D11ShaderResourceView>, 2> srvs_;
};

} // namespace kfvr::xr
