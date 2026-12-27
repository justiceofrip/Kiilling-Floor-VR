#pragma once
#include <Windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <d3dcompiler.h>
#include <wrl/client.h>
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <string>

namespace kfvr::xr {

struct MirrorCropUv {
    float u0 = 0.0f;
    float v0 = 0.0f;
    float uScale = 1.0f;
    float vScale = 1.0f;
};

// Computes an aspect-preserving center crop mapping a VR eye texture onto an
// arbitrary desktop window aspect ratio without stretching or black bars.
inline MirrorCropUv ComputeMirrorCropUv(UINT srcW, UINT srcH, UINT dstW, UINT dstH) noexcept {
    MirrorCropUv crop{};
    if (!srcW || !srcH || !dstW || !dstH) return crop;
    const double srcAspect = double(srcW) / double(srcH);
    const double dstAspect = double(dstW) / double(dstH);
    if (dstAspect > srcAspect) {
        crop.vScale = static_cast<float>(srcAspect / dstAspect);
        crop.v0 = 0.5f * (1.0f - crop.vScale);
    } else if (dstAspect < srcAspect) {
        crop.uScale = static_cast<float>(dstAspect / srcAspect);
        crop.u0 = 0.5f * (1.0f - crop.uScale);
    }
    return crop;
}

// Maps RGBA8/BGRA8 concrete or sRGB OpenXR swapchain formats to their matching
// TYPELESS family format so CopySubresourceRegion succeeds regardless of
// whether the OpenXR runtime allocates UNORM, UNORM_SRGB, or TYPELESS images.
inline DXGI_FORMAT TypelessFormatForMirror(DXGI_FORMAT fmt) noexcept {
    switch (fmt) {
    case DXGI_FORMAT_R8G8B8A8_TYPELESS:
    case DXGI_FORMAT_R8G8B8A8_UNORM:
    case DXGI_FORMAT_R8G8B8A8_UNORM_SRGB:
        return DXGI_FORMAT_R8G8B8A8_TYPELESS;
    case DXGI_FORMAT_B8G8R8A8_TYPELESS:
    case DXGI_FORMAT_B8G8R8A8_UNORM:
    case DXGI_FORMAT_B8G8R8A8_UNORM_SRGB:
        return DXGI_FORMAT_B8G8R8A8_TYPELESS;
    case DXGI_FORMAT_B8G8R8X8_TYPELESS:
    case DXGI_FORMAT_B8G8R8X8_UNORM:
    case DXGI_FORMAT_B8G8R8X8_UNORM_SRGB:
        return DXGI_FORMAT_B8G8R8X8_TYPELESS;
    default:
        return fmt;
    }
}

// Eye textures produced by KF1 (and post-CAS swapchain images) already hold
// gamma-encoded sRGB values. Reading via a UNORM SRV and writing to a UNORM
// desktop swapchain preserves 1:1 sRGB gamma without double-gamma washout.
inline DXGI_FORMAT UnormSrvFormatForMirror(DXGI_FORMAT fmt) noexcept {
    switch (fmt) {
    case DXGI_FORMAT_R8G8B8A8_TYPELESS:
    case DXGI_FORMAT_R8G8B8A8_UNORM:
    case DXGI_FORMAT_R8G8B8A8_UNORM_SRGB:
        return DXGI_FORMAT_R8G8B8A8_UNORM;
    case DXGI_FORMAT_B8G8R8A8_TYPELESS:
    case DXGI_FORMAT_B8G8R8A8_UNORM:
    case DXGI_FORMAT_B8G8R8A8_UNORM_SRGB:
        return DXGI_FORMAT_B8G8R8A8_UNORM;
    case DXGI_FORMAT_B8G8R8X8_TYPELESS:
    case DXGI_FORMAT_B8G8R8X8_UNORM:
    case DXGI_FORMAT_B8G8R8X8_UNORM_SRGB:
        return DXGI_FORMAT_B8G8R8X8_UNORM;
    default:
        return fmt;
    }
}

// Native 64-bit Direct3D 11 Desktop Mirror Window hosted inside KFVRXrHost.exe.
// Mirrors the live OpenXR left-eye texture directly onto a standard D3D11/DXGI
// window — completely independent of D3D9On12's windowed presentation quirks —
// so monitors, Discord screen share, and OBS capture work reliably everywhere.
class DesktopMirrorWindow {
public:
    ~DesktopMirrorWindow() { Reset(); }

    bool Initialize(ID3D11Device* device,
                    const wchar_t* title = L"Killing Floor 1 VR - Desktop Mirror",
                    UINT initW = 1280,
                    UINT initH = 720,
                    bool showWindow = true,
                    unsigned minPresentIntervalMs = 25) noexcept {
        Reset();
        lastError_.clear();
        if (!device || !initW || !initH) { lastError_ = "invalid_args"; return false; }

        showWindow_ = showWindow;
        minIntervalMs_ = minPresentIntervalMs;

        if (!CompilePipeline(device)) {
            if (lastError_.empty()) lastError_ = "compile_pipeline_failed";
            Reset();
            return false;
        }
        if (!CreateMirrorWindow(title ? title : L"Killing Floor 1 VR - Desktop Mirror", initW, initH)) {
            if (lastError_.empty()) lastError_ = "create_window_failed";
            Reset();
            return false;
        }
        if (!CreateSwapChain(device, clientWidth_, clientHeight_)) {
            if (lastError_.empty()) lastError_ = "create_swapchain_failed";
            Reset();
            return false;
        }

        Microsoft::WRL::ComPtr<ID3D11DeviceContext> ctx;
        device->GetImmediateContext(&ctx);
        if (ctx) {
            ClearBackBuffer(ctx.Get());
            swapChain_->Present(0, 0);
        }

        if (showWindow_ && hwnd_) {
            // Windows ignores nCmdShow on a process's very first ShowWindow()
            // call if the parent passed STARTF_USESHOWWINDOW (e.g. SW_HIDE).
            // Calling ShowWindow twice + SWP_SHOWWINDOW guarantees visibility
            // regardless of how KFVRXrHost.exe was spawned.
            ShowWindow(hwnd_, SW_SHOWNORMAL);
            ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
            SetWindowPos(hwnd_, HWND_TOP, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
            UpdateWindow(hwnd_);
            PumpMessages();
        }
        ready_ = true;
        return true;
    }

    bool Active() const noexcept { return ready_ && !userClosed_ && hwnd_ != nullptr; }
    bool Visible() const noexcept { return hwnd_ != nullptr && IsWindowVisible(hwnd_) != FALSE; }
    bool UserClosed() const noexcept { return userClosed_; }
    HWND Handle() const noexcept { return hwnd_; }
    UINT ClientWidth() const noexcept { return clientWidth_; }
    UINT ClientHeight() const noexcept { return clientHeight_; }
    ID3D11Texture2D* BackBuffer() const noexcept { return backBuffer_.Get(); }
    const std::string& LastError() const noexcept { return lastError_; }

    void PumpMessages() noexcept {
        if (!hwnd_) {
            if (userClosed_ && ready_) ReleaseGraphics();
            return;
        }
        MSG msg{};
        while (PeekMessageW(&msg, hwnd_, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
            if (!hwnd_) break;
        }
        if (userClosed_ && ready_) {
            ReleaseGraphics();
        }
    }

    bool ApplyPendingResize(ID3D11Device* device, ID3D11DeviceContext* ctx) noexcept {
        if (!Active() || !device || !ctx || !swapChain_) return false;
        if (!resizePending_) return true;
        resizePending_ = false;
        if (pendingWidth_ == 0 || pendingHeight_ == 0) return false;
        if (pendingWidth_ == clientWidth_ && pendingHeight_ == clientHeight_ && rtv_) return true;

        rtv_.Reset();
        backBuffer_.Reset();
        ID3D11RenderTargetView* nullRtv[] = {nullptr};
        ctx->OMSetRenderTargets(1, nullRtv, nullptr);
        ctx->Flush();

        if (FAILED(swapChain_->ResizeBuffers(0, pendingWidth_, pendingHeight_, DXGI_FORMAT_UNKNOWN, 0))) {
            return false;
        }
        if (!CreateBackBufferRtv(device)) return false;
        clientWidth_ = pendingWidth_;
        clientHeight_ = pendingHeight_;
        if (!hasPresentedFrame_) {
            ClearBackBuffer(ctx);
            swapChain_->Present(0, 0);
        }
        return true;
    }

    // Copies srcTex into an internal SRV-capable typeless texture and renders
    // an aspect-cropped fullscreen pass with alpha=1.0 onto the swapchain backbuffer.
    bool RenderTexture(ID3D11Device* device, ID3D11DeviceContext* ctx, ID3D11Texture2D* srcTex) noexcept {
        if (!Active() || !device || !ctx || !srcTex || !swapChain_) return false;
        if (IsIconic(hwnd_)) return false;
        if (!ApplyPendingResize(device, ctx)) return false;
        if (!rtv_ || !clientWidth_ || !clientHeight_) return false;

        D3D11_TEXTURE2D_DESC srcDesc{};
        srcTex->GetDesc(&srcDesc);
        if (!srcDesc.Width || !srcDesc.Height || srcDesc.SampleDesc.Count != 1) return false;

        const DXGI_FORMAT typelessFmt = TypelessFormatForMirror(srcDesc.Format);
        const DXGI_FORMAT srvFmt = UnormSrvFormatForMirror(srcDesc.Format);
        if (!EnsureMirrorSource(device, srcDesc.Width, srcDesc.Height, typelessFmt, srvFmt)) {
            return false;
        }

        ctx->CopySubresourceRegion(mirrorSrc_.Get(), 0, 0, 0, 0, srcTex, 0, nullptr);

        const MirrorCropUv crop = ComputeMirrorCropUv(srcDesc.Width, srcDesc.Height, clientWidth_, clientHeight_);
        D3D11_MAPPED_SUBRESOURCE mapped{};
        if (FAILED(ctx->Map(cb_.Get(), 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped))) return false;
        std::memcpy(mapped.pData, &crop, sizeof(crop));
        ctx->Unmap(cb_.Get(), 0);

        ID3D11RenderTargetView* rtvs[] = {rtv_.Get()};
        ID3D11ShaderResourceView* srvs[] = {mirrorSrv_.Get()};
        ID3D11SamplerState* samps[] = {sampler_.Get()};
        ID3D11Buffer* cbs[] = {cb_.Get()};
        D3D11_VIEWPORT vp{0.0f, 0.0f, static_cast<float>(clientWidth_), static_cast<float>(clientHeight_), 0.0f, 1.0f};

        ctx->OMSetRenderTargets(1, rtvs, nullptr);
        ctx->OMSetBlendState(blend_.Get(), nullptr, 0xFFFFFFFFu);
        ctx->OMSetDepthStencilState(nullptr, 0);
        ctx->RSSetState(raster_.Get());
        ctx->RSSetViewports(1, &vp);
        ctx->IASetInputLayout(nullptr);
        ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        ctx->VSSetShader(vs_.Get(), nullptr, 0);
        ctx->GSSetShader(nullptr, nullptr, 0);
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

    // Fast GPU copy while OpenXR swapchain image is acquired (throttled to ~40 FPS
    // spectator rate so desktop mirroring never wastes GPU bandwidth or delays xrEndFrame).
    bool CaptureTexture(ID3D11Device* device, ID3D11DeviceContext* ctx, ID3D11Texture2D* srcTex) noexcept {
        if (!Active() || !device || !ctx || !srcTex || !swapChain_) return false;
        if (IsIconic(hwnd_)) return false;
        const auto now = std::chrono::steady_clock::now();
        if (hasPresentedFrame_ && minIntervalMs_ > 0) {
            const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(now - lastPresentAt_).count();
            if (elapsed < static_cast<long long>(minIntervalMs_)) return false;
        }
        D3D11_TEXTURE2D_DESC srcDesc{};
        srcTex->GetDesc(&srcDesc);
        if (!srcDesc.Width || !srcDesc.Height || srcDesc.SampleDesc.Count != 1) return false;
        const DXGI_FORMAT typelessFmt = TypelessFormatForMirror(srcDesc.Format);
        const DXGI_FORMAT srvFmt = UnormSrvFormatForMirror(srcDesc.Format);
        if (!EnsureMirrorSource(device, srcDesc.Width, srcDesc.Height, typelessFmt, srvFmt)) return false;
        ctx->CopySubresourceRegion(mirrorSrc_.Get(), 0, 0, 0, 0, srcTex, 0, nullptr);
        capturedPending_ = true;
        return true;
    }

    // Renders the previously captured eye texture and presents non-blocking AFTER xrEndFrame
    // using DXGI_PRESENT_DO_NOT_WAIT so DWM/OBS/Discord capture NEVER stalls the VR thread!
    bool PresentCaptured(ID3D11Device* device, ID3D11DeviceContext* ctx) noexcept {
        if (!capturedPending_ || !Active() || !device || !ctx || !swapChain_ || !mirrorSrc_ || !mirrorSrv_) return false;
        capturedPending_ = false;
        if (IsIconic(hwnd_)) return false;
        if (!ApplyPendingResize(device, ctx)) return false;
        if (!rtv_ || !clientWidth_ || !clientHeight_) return false;

        const MirrorCropUv crop = ComputeMirrorCropUv(srcWidth_, srcHeight_, clientWidth_, clientHeight_);
        D3D11_MAPPED_SUBRESOURCE mapped{};
        if (FAILED(ctx->Map(cb_.Get(), 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped))) return false;
        std::memcpy(mapped.pData, &crop, sizeof(crop));
        ctx->Unmap(cb_.Get(), 0);

        ID3D11RenderTargetView* rtvs[] = {rtv_.Get()};
        ID3D11ShaderResourceView* srvs[] = {mirrorSrv_.Get()};
        ID3D11SamplerState* samps[] = {sampler_.Get()};
        ID3D11Buffer* cbs[] = {cb_.Get()};
        D3D11_VIEWPORT vp{0.0f, 0.0f, static_cast<float>(clientWidth_), static_cast<float>(clientHeight_), 0.0f, 1.0f};

        ctx->OMSetRenderTargets(1, rtvs, nullptr);
        ctx->OMSetBlendState(blend_.Get(), nullptr, 0xFFFFFFFFu);
        ctx->OMSetDepthStencilState(nullptr, 0);
        ctx->RSSetState(raster_.Get());
        ctx->RSSetViewports(1, &vp);
        ctx->IASetInputLayout(nullptr);
        ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        ctx->VSSetShader(vs_.Get(), nullptr, 0);
        ctx->GSSetShader(nullptr, nullptr, 0);
        ctx->PSSetShader(ps_.Get(), nullptr, 0);
        ctx->PSSetShaderResources(0, 1, srvs);
        ctx->PSSetSamplers(0, 1, samps);
        ctx->PSSetConstantBuffers(0, 1, cbs);
        ctx->Draw(3, 0);

        ID3D11ShaderResourceView* nullSrv[] = {nullptr};
        ID3D11RenderTargetView* nullRtv[] = {nullptr};
        ctx->PSSetShaderResources(0, 1, nullSrv);
        ctx->OMSetRenderTargets(1, nullRtv, nullptr);

        const HRESULT hr = swapChain_->Present(0, DXGI_PRESENT_DO_NOT_WAIT);
        if (hr == DXGI_ERROR_WAS_STILL_DRAWING) return false;
        if (FAILED(hr)) return false;

        lastPresentAt_ = std::chrono::steady_clock::now();
        hasPresentedFrame_ = true;

        if (!raisedOnFirstFrame_ && showWindow_ && hwnd_ && !IsIconic(hwnd_)) {
            raisedOnFirstFrame_ = true;
            if (!IsWindowVisible(hwnd_)) {
                ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
            }
            SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
            SetWindowPos(hwnd_, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
        }
        return true;
    }

    bool PresentTexture(ID3D11Device* device, ID3D11DeviceContext* ctx, ID3D11Texture2D* srcTex) noexcept {
        if (!CaptureTexture(device, ctx, srcTex)) return false;
        return PresentCaptured(device, ctx);
    }

    bool Present() noexcept {
        if (!Active() || !swapChain_) return false;
        return SUCCEEDED(swapChain_->Present(0, 0));
    }

    void ToggleFullscreen() noexcept {
        if (!hwnd_) return;
        if (!fullscreen_) {
            savedStyle_ = GetWindowLongW(hwnd_, GWL_STYLE);
            savedExStyle_ = GetWindowLongW(hwnd_, GWL_EXSTYLE);
            savedPlacement_.length = sizeof(savedPlacement_);
            GetWindowPlacement(hwnd_, &savedPlacement_);
            HMONITOR mon = MonitorFromWindow(hwnd_, MONITOR_DEFAULTTONEAREST);
            MONITORINFO mi{};
            mi.cbSize = sizeof(mi);
            if (!GetMonitorInfoW(mon, &mi)) return;
            SetWindowLongW(hwnd_, GWL_STYLE, static_cast<LONG>((savedStyle_ & ~WS_OVERLAPPEDWINDOW) | WS_POPUP | WS_VISIBLE));
            SetWindowPos(hwnd_, HWND_TOP,
                         mi.rcMonitor.left, mi.rcMonitor.top,
                         mi.rcMonitor.right - mi.rcMonitor.left,
                         mi.rcMonitor.bottom - mi.rcMonitor.top,
                         SWP_FRAMECHANGED | SWP_SHOWWINDOW);
            fullscreen_ = true;
        } else {
            SetWindowLongW(hwnd_, GWL_STYLE, savedStyle_);
            SetWindowLongW(hwnd_, GWL_EXSTYLE, savedExStyle_);
            SetWindowPlacement(hwnd_, &savedPlacement_);
            SetWindowPos(hwnd_, nullptr, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED | SWP_SHOWWINDOW);
            fullscreen_ = false;
        }
    }

    void Reset() noexcept {
        ReleaseGraphics();
        if (hwnd_) {
            HWND h = hwnd_;
            hwnd_ = nullptr;
            SetWindowLongPtrW(h, GWLP_USERDATA, 0);
            DestroyWindow(h);
        }
        userClosed_ = false;
        fullscreen_ = false;
        resizePending_ = false;
        hasPresentedFrame_ = false;
        raisedOnFirstFrame_ = false;
        clientWidth_ = clientHeight_ = pendingWidth_ = pendingHeight_ = 0;
    }

private:
    static constexpr wchar_t kClassName[] = L"KFVRDesktopMirrorWindowClass";

    void ReleaseGraphics() noexcept {
        ready_ = false;
        mirrorSrv_.Reset();
        mirrorSrc_.Reset();
        srcWidth_ = srcHeight_ = 0;
        srcTypelessFmt_ = DXGI_FORMAT_UNKNOWN;
        rtv_.Reset();
        backBuffer_.Reset();
        swapChain_.Reset();
        blend_.Reset();
        raster_.Reset();
        cb_.Reset();
        sampler_.Reset();
        ps_.Reset();
        vs_.Reset();
    }

    void ClearBackBuffer(ID3D11DeviceContext* ctx) noexcept {
        if (!ctx || !rtv_) return;
        const float horzineDark[4] = {0.055f, 0.055f, 0.070f, 1.0f};
        ctx->ClearRenderTargetView(rtv_.Get(), horzineDark);
    }

    bool CompilePipeline(ID3D11Device* device) noexcept {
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
cbuffer MirrorParams : register(b0) {
    float2 UvOffset;
    float2 UvScale;
};
float4 main(float4 pos : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
    float2 sampleUv = UvOffset + uv * UvScale;
    float3 rgb = SrcTex.SampleLevel(LinearClamp, sampleUv, 0).rgb;
    return float4(rgb, 1.0);
}
)HLSL";

        Microsoft::WRL::ComPtr<ID3DBlob> vsBlob, psBlob, errBlob;
        HRESULT hr = compile(kVsSrc, sizeof(kVsSrc) - 1, "MirrorVS", nullptr, nullptr,
                             "main", "vs_5_0", D3DCOMPILE_OPTIMIZATION_LEVEL3, 0, &vsBlob, &errBlob);
        if (FAILED(hr)) return false;
        hr = compile(kPsSrc, sizeof(kPsSrc) - 1, "MirrorPS", nullptr, nullptr,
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
        return true;
    }

    bool CreateMirrorWindow(const wchar_t* title, UINT initW, UINT initH) noexcept {
        HINSTANCE hInst = GetModuleHandleW(nullptr);
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
        wc.lpfnWndProc = &DesktopMirrorWindow::WndProc;
        wc.hInstance = hInst;
        wc.hCursor = LoadCursorW(nullptr, MAKEINTRESOURCEW(32512));
        wc.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
        wc.lpszClassName = kClassName;
        if (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
            return false;
        }

        RECT workArea{0, 0, 1920, 1080};
        SystemParametersInfoW(SPI_GETWORKAREA, 0, &workArea, 0);
        const int maxW = (std::max)(320, int(workArea.right - workArea.left) - 80);
        const int maxH = (std::max)(180, int(workArea.bottom - workArea.top) - 80);
        int cw = (std::min)(int(initW), maxW);
        int ch = (std::min)(int(initH), maxH);
        if (cw < 160) cw = 160;
        if (ch < 90) ch = 90;

        const DWORD style = WS_OVERLAPPEDWINDOW;
        RECT rc{0, 0, cw, ch};
        AdjustWindowRectEx(&rc, style, FALSE, 0);
        const int winW = rc.right - rc.left;
        const int winH = rc.bottom - rc.top;
        const int posX = int(workArea.left + (std::max)(0L, ((workArea.right - workArea.left) - LONG(winW)) / 2));
        const int posY = int(workArea.top + (std::max)(0L, ((workArea.bottom - workArea.top) - LONG(winH)) / 2));

        hwnd_ = CreateWindowExW(
            0,
            kClassName,
            title,
            style,
            posX,
            posY,
            winW,
            winH,
            nullptr,
            nullptr,
            hInst,
            this);
        if (!hwnd_) return false;

        RECT actual{};
        GetClientRect(hwnd_, &actual);
        clientWidth_ = static_cast<UINT>((std::max)(1L, actual.right - actual.left));
        clientHeight_ = static_cast<UINT>((std::max)(1L, actual.bottom - actual.top));
        resizePending_ = false;
        return true;
    }

    bool CreateSwapChain(ID3D11Device* device, UINT width, UINT height) noexcept {
        Microsoft::WRL::ComPtr<IDXGIDevice> dxgiDevice;
        if (FAILED(device->QueryInterface(IID_PPV_ARGS(&dxgiDevice))) || !dxgiDevice) return false;
        Microsoft::WRL::ComPtr<IDXGIAdapter> dxgiAdapter;
        if (FAILED(dxgiDevice->GetAdapter(&dxgiAdapter)) || !dxgiAdapter) return false;

        Microsoft::WRL::ComPtr<IDXGIFactory2> factory2;
        if (SUCCEEDED(dxgiAdapter->GetParent(IID_PPV_ARGS(&factory2))) && factory2) {
            DXGI_SWAP_CHAIN_DESC1 scDesc{};
            scDesc.Width = width;
            scDesc.Height = height;
            scDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
            scDesc.SampleDesc.Count = 1;
            scDesc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
            scDesc.BufferCount = 2;
            scDesc.Scaling = DXGI_SCALING_STRETCH;
            scDesc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
            scDesc.AlphaMode = DXGI_ALPHA_MODE_IGNORE;

            Microsoft::WRL::ComPtr<IDXGISwapChain1> sc1;
            HRESULT hr = factory2->CreateSwapChainForHwnd(device, hwnd_, &scDesc, nullptr, nullptr, &sc1);
            if (FAILED(hr)) {
                scDesc.BufferCount = 1;
                scDesc.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;
                hr = factory2->CreateSwapChainForHwnd(device, hwnd_, &scDesc, nullptr, nullptr, &sc1);
            }
            if (SUCCEEDED(hr) && sc1) {
                factory2->MakeWindowAssociation(hwnd_, DXGI_MWA_NO_ALT_ENTER);
                swapChain_ = sc1;
                return CreateBackBufferRtv(device);
            }
        }

        Microsoft::WRL::ComPtr<IDXGIFactory> factory;
        if (FAILED(dxgiAdapter->GetParent(IID_PPV_ARGS(&factory))) || !factory) return false;
        DXGI_SWAP_CHAIN_DESC legacyDesc{};
        legacyDesc.BufferCount = 1;
        legacyDesc.BufferDesc.Width = width;
        legacyDesc.BufferDesc.Height = height;
        legacyDesc.BufferDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        legacyDesc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
        legacyDesc.OutputWindow = hwnd_;
        legacyDesc.SampleDesc.Count = 1;
        legacyDesc.Windowed = TRUE;
        legacyDesc.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;
        if (FAILED(factory->CreateSwapChain(device, &legacyDesc, &swapChain_))) return false;
        factory->MakeWindowAssociation(hwnd_, DXGI_MWA_NO_ALT_ENTER);
        return CreateBackBufferRtv(device);
    }

    bool CreateBackBufferRtv(ID3D11Device* device) noexcept {
        rtv_.Reset();
        backBuffer_.Reset();
        if (!swapChain_ || !device) return false;
        if (FAILED(swapChain_->GetBuffer(0, IID_PPV_ARGS(&backBuffer_))) || !backBuffer_) return false;
        D3D11_RENDER_TARGET_VIEW_DESC rtvDesc{};
        rtvDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        rtvDesc.ViewDimension = D3D11_RTV_DIMENSION_TEXTURE2D;
        rtvDesc.Texture2D.MipSlice = 0;
        return SUCCEEDED(device->CreateRenderTargetView(backBuffer_.Get(), &rtvDesc, &rtv_));
    }

    bool EnsureMirrorSource(ID3D11Device* device, UINT width, UINT height,
                            DXGI_FORMAT typelessFmt, DXGI_FORMAT srvFmt) noexcept {
        if (mirrorSrc_ && mirrorSrv_ && srcWidth_ == width && srcHeight_ == height && srcTypelessFmt_ == typelessFmt) {
            return true;
        }
        mirrorSrv_.Reset();
        mirrorSrc_.Reset();
        srcWidth_ = srcHeight_ = 0;
        srcTypelessFmt_ = DXGI_FORMAT_UNKNOWN;

        D3D11_TEXTURE2D_DESC td{};
        td.Width = width;
        td.Height = height;
        td.MipLevels = 1;
        td.ArraySize = 1;
        td.Format = typelessFmt;
        td.SampleDesc.Count = 1;
        td.Usage = D3D11_USAGE_DEFAULT;
        td.BindFlags = D3D11_BIND_SHADER_RESOURCE;
        if (FAILED(device->CreateTexture2D(&td, nullptr, &mirrorSrc_))) return false;

        D3D11_SHADER_RESOURCE_VIEW_DESC srvDesc{};
        srvDesc.Format = srvFmt;
        srvDesc.ViewDimension = D3D11_SRV_DIMENSION_TEXTURE2D;
        srvDesc.Texture2D.MipLevels = 1;
        if (FAILED(device->CreateShaderResourceView(mirrorSrc_.Get(), &srvDesc, &mirrorSrv_))) {
            mirrorSrc_.Reset();
            return false;
        }
        srcWidth_ = width;
        srcHeight_ = height;
        srcTypelessFmt_ = typelessFmt;
        return true;
    }

    static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) noexcept {
        if (msg == WM_NCCREATE) {
            const auto* cs = reinterpret_cast<const CREATESTRUCTW*>(lParam);
            if (cs && cs->lpCreateParams) {
                SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
            }
            return DefWindowProcW(hwnd, msg, wParam, lParam);
        }
        auto* self = reinterpret_cast<DesktopMirrorWindow*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (!self) return DefWindowProcW(hwnd, msg, wParam, lParam);

        switch (msg) {
        case WM_SIZE:
            if (wParam != SIZE_MINIMIZED) {
                const UINT w = LOWORD(lParam);
                const UINT h = HIWORD(lParam);
                if (w > 0 && h > 0) {
                    self->pendingWidth_ = w;
                    self->pendingHeight_ = h;
                    self->resizePending_ = true;
                }
            }
            return 0;
        case WM_LBUTTONDBLCLK:
            self->ToggleFullscreen();
            return 0;
        case WM_KEYDOWN:
            if (wParam == VK_F11 && (lParam & (1 << 30)) == 0) {
                self->ToggleFullscreen();
                return 0;
            }
            break;
        case WM_SYSKEYDOWN:
            if (wParam == VK_RETURN && (lParam & (1 << 29)) != 0 && (lParam & (1 << 30)) == 0) {
                self->ToggleFullscreen();
                return 0;
            }
            break;
        case WM_SYSCHAR:
            if (wParam == VK_RETURN) return 0;
            break;
        case WM_ERASEBKGND:
            return 1;
        case WM_CLOSE:
            // Closing the mirror window hides desktop mirroring cleanly while
            // letting the VR session in KFVRXrHost.exe continue uninterrupted.
            self->userClosed_ = true;
            DestroyWindow(hwnd);
            return 0;
        case WM_NCDESTROY:
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
            if (self->hwnd_ == hwnd) self->hwnd_ = nullptr;
            return DefWindowProcW(hwnd, msg, wParam, lParam);
        default:
            break;
        }
        return DefWindowProcW(hwnd, msg, wParam, lParam);
    }

    HWND hwnd_ = nullptr;
    bool ready_ = false;
    bool showWindow_ = true;
    bool userClosed_ = false;
    bool fullscreen_ = false;
    bool resizePending_ = false;
    bool hasPresentedFrame_ = false;
    bool capturedPending_ = false;
    bool raisedOnFirstFrame_ = false;
    unsigned minIntervalMs_ = 15;
    UINT clientWidth_ = 0, clientHeight_ = 0;
    UINT pendingWidth_ = 0, pendingHeight_ = 0;
    UINT srcWidth_ = 0, srcHeight_ = 0;
    DXGI_FORMAT srcTypelessFmt_ = DXGI_FORMAT_UNKNOWN;
    LONG savedStyle_ = 0, savedExStyle_ = 0;
    WINDOWPLACEMENT savedPlacement_{};
    std::chrono::steady_clock::time_point lastPresentAt_{};
    std::string lastError_;

    Microsoft::WRL::ComPtr<IDXGISwapChain> swapChain_;
    Microsoft::WRL::ComPtr<ID3D11Texture2D> backBuffer_;
    Microsoft::WRL::ComPtr<ID3D11RenderTargetView> rtv_;
    Microsoft::WRL::ComPtr<ID3D11Texture2D> mirrorSrc_;
    Microsoft::WRL::ComPtr<ID3D11ShaderResourceView> mirrorSrv_;
    Microsoft::WRL::ComPtr<ID3D11VertexShader> vs_;
    Microsoft::WRL::ComPtr<ID3D11PixelShader> ps_;
    Microsoft::WRL::ComPtr<ID3D11SamplerState> sampler_;
    Microsoft::WRL::ComPtr<ID3D11Buffer> cb_;
    Microsoft::WRL::ComPtr<ID3D11RasterizerState> raster_;
    Microsoft::WRL::ComPtr<ID3D11BlendState> blend_;
};

} // namespace kfvr::xr
