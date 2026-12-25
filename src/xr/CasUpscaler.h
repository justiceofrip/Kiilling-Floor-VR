#pragma once
#include <Windows.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <wrl/client.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <string>

namespace kfvr::xr {

// Single-pass D3D11 AMD FidelityFX Contrast Adaptive Sharpening (CAS) pass
// with clean spatial resampling from renderScalePercent -> native swapchain
// resolution. Compiles HLSL via Windows' system d3dcompiler_47.dll so no extra
// redistributables are required; fails gracefully to raw copy if unavailable.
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

        // AMD FidelityFX CAS (MIT-licensed algorithm): contrast-adaptive 3x3
        // sharpening kernel with bilinear base sample for smooth scaling from
        // renderScalePercent <= 100% up to native headset resolution.
        static constexpr char kPsSrc[] = R"HLSL(
Texture2D<float4> SrcTex : register(t0);
SamplerState LinearClamp : register(s0);
cbuffer CasParams : register(b0) {
    float2 InvSrcSize;
    float Peak;
    float Strength;
};
float4 main(float4 pos : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
    float4 center = SrcTex.SampleLevel(LinearClamp, uv, 0);
    if (Strength <= 0.001) return center;
    float3 b = SrcTex.SampleLevel(LinearClamp, uv + float2(0.0, -InvSrcSize.y), 0).rgb;
    float3 d = SrcTex.SampleLevel(LinearClamp, uv + float2(-InvSrcSize.x, 0.0), 0).rgb;
    float3 e = center.rgb;
    float3 f = SrcTex.SampleLevel(LinearClamp, uv + float2(InvSrcSize.x, 0.0), 0).rgb;
    float3 h = SrcTex.SampleLevel(LinearClamp, uv + float2(0.0, InvSrcSize.y), 0).rgb;

    float3 a = SrcTex.SampleLevel(LinearClamp, uv + float2(-InvSrcSize.x, -InvSrcSize.y), 0).rgb;
    float3 c = SrcTex.SampleLevel(LinearClamp, uv + float2(InvSrcSize.x, -InvSrcSize.y), 0).rgb;
    float3 g = SrcTex.SampleLevel(LinearClamp, uv + float2(-InvSrcSize.x, InvSrcSize.y), 0).rgb;
    float3 i = SrcTex.SampleLevel(LinearClamp, uv + float2(InvSrcSize.x, InvSrcSize.y), 0).rgb;

    // Soft min and max over cross + 3x3 neighborhood (FidelityFX CAS)
    float3 mnRGB  = min(min(min(d, e), min(f, b)), h);
    float3 mnRGB2 = min(mnRGB, min(min(a, c), min(g, i)));
    mnRGB += mnRGB2;

    float3 mxRGB  = max(max(max(d, e), max(f, b)), h);
    float3 mxRGB2 = max(mxRGB, max(max(a, c), max(g, i)));
    mxRGB += mxRGB2;

    float3 rcpMRGB = rcp(max(mxRGB, 1e-5));
    float3 ampRGB  = saturate(min(mnRGB, 2.0 - mxRGB) * rcpMRGB);
    ampRGB = sqrt(ampRGB);

    float3 wRGB = ampRGB * Peak;
    float3 rcpWeightRGB = rcp(1.0 + 4.0 * wRGB);
    float3 outRGB = saturate(((b + d + f + h) * wRGB + e) * rcpWeightRGB);
    return float4(lerp(e, outRGB, Strength), center.a);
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
        cbDesc.ByteWidth = 16;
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
               UINT dstW, UINT dstH, unsigned sharpnessPercent) noexcept {
        if (!ready_ || !device || !ctx || eye > 1 || !dstTexture || !dstW || !dstH) return false;

        D3D11_RENDER_TARGET_VIEW_DESC rtvDesc{};
        rtvDesc.Format = rtvFormat;
        rtvDesc.ViewDimension = D3D11_RTV_DIMENSION_TEXTURE2D;
        rtvDesc.Texture2D.MipSlice = 0;
        Microsoft::WRL::ComPtr<ID3D11RenderTargetView> rtv;
        if (FAILED(device->CreateRenderTargetView(dstTexture, &rtvDesc, &rtv))) return false;

        const float sharp = std::clamp(float(sharpnessPercent) / 100.0f, 0.0f, 1.0f);
        const float peak = -1.0f / (8.0f - 3.0f * sharp);
        struct Params { float invX, invY, peak, strength; };
        D3D11_MAPPED_SUBRESOURCE mapped{};
        if (FAILED(ctx->Map(cb_.Get(), 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped))) return false;
        const Params params{1.0f / float(renderWidth_), 1.0f / float(renderHeight_), peak, sharp > 0.001f ? 1.0f : 0.0f};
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
