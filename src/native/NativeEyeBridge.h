#pragma once
#include "kfvr/ipc/FrameChannel.h"
#include "kfvr/graphics/D3D9EyeTransfer.h"
#include <wrl/client.h>

namespace kfvr::native {
using NativeSurfaces=std::array<Microsoft::WRL::ComPtr<IDirect3DSurface9>,2>;
enum class EyeRenderResult {Complete,FailedRestored,FailedUnsafe};
enum class EyeBridgeResult {NoPair,PairReady,DesktopReplaced,FailedRestored,FailedUnsafe};
using EyeRenderer=EyeRenderResult(*)(void*,void*,const runtime::PresentationRequirements&,const runtime::TrackingFrame&,NativeSurfaces&);
using DeviceReleaseHook=void(*)() noexcept;

bool StartEyeBridge(const wchar_t* token,bool suppressDesktop=true,bool blitDesktopMirror=false);
void InstallVaReserveDiagHook() noexcept;
void SetEyeBridgeDeviceReleaseHook(DeviceReleaseHook fn) noexcept;
bool ConsumePendingSafeD3D9Flush() noexcept;
void RequestSafeD3D9Flush(const char* why) noexcept;
bool EyeBridgeSkipDesktopRender() noexcept;
bool EyeBridgeDesktopReady() noexcept;
bool EyeBridgeStateUnsafe() noexcept;
EyeBridgeResult EyeBridgeLevel(void* scene,void* ri,IDirect3DDevice9*,EyeRenderer,bool replaceDesktop=false);
void EyeBridgeOnLevelTravel() noexcept;
void EyeBridgePresent(bool worldValid,bool beforePresent=true) noexcept;
bool EyeBridgeDirectPresent(void* viewportHwnd,int vpW,int vpH) noexcept;
bool ReadEyeBridgeControls(xr::ControllerFrame&,std::uint64_t&) noexcept;
bool SendEyeBridgeHaptics(std::uint64_t,const std::array<xr::HapticPulse,2>&) noexcept;
bool SendEyeBridgePostProcess(const runtime::PostProcessParams&) noexcept;
void StopEyeBridge() noexcept;
bool EyeBridgeClosed() noexcept;
void BridgeLogLine(const char* line) noexcept;
}
