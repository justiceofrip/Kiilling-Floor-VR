#include "NativeEyeBridge.h"
#include <MinHook.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <atomic>
#include <cstring>
#include <algorithm>

namespace kfvr::native {
namespace {
using Microsoft::WRL::ComPtr;
using Reset=HRESULT(WINAPI*)(IDirect3DDevice9*,D3DPRESENT_PARAMETERS*);
enum class Stage {Idle,Prepare,Rendered,Publish,Feedback,Skip};

struct State {
    ipc::FrameChannel channel;
    graphics::D3D9EyeTransfer transfer;
    ComPtr<IDirect3DDevice9> device;
    ComPtr<ID3D11Device> d11;
    NativeSurfaces eyes;
    runtime::PresentationRequirements requirements{},allocated{};
    runtime::TrackingFrame tracking{};
    ipc::FrameRequest request{};
    graphics::PairTicket ticket{};
    Stage stage=Stage::Idle;
    std::atomic<bool> stop=false,closed=true;
    DWORD thread=0;
    void* resetTarget=nullptr;
    Reset resetOriginal=nullptr;
    bool resetEnabled=false;
    bool suppressDesktop=false,mirrorReady=false,desktopReplacedPending=false;
    D3DSURFACE_DESC mirrorDescription{},mirrorTextureDescription{};
    D3DTEXTUREFILTERTYPE mirrorFilter=D3DTEXF_NONE;
    DWORD mirrorTextureFilterCaps=0;
    UINT mirrorRenderTargets=0;
    ComPtr<IDirect3DTexture9> mirrorTexture;
    unsigned mirrorStateFailures=0,unsafeRenderFailures=0;
    std::uint64_t frame=0,epoch=0;
} s;

long long Now(){LARGE_INTEGER q;QueryPerformanceCounter(&q);return q.QuadPart;}
bool Read(const void* p,void* out,SIZE_T n){SIZE_T got=0;return ReadProcessMemory(GetCurrentProcess(),p,out,n,&got)&&got==n;}

// Release default-pool D3D9 resources so Device::Reset (Alt+Tab / resize) succeeds
// without permanently closing the OpenXR IPC channel.
void ReleaseDeviceResources() noexcept {
    for(auto& eye:s.eyes)eye.Reset();
    s.mirrorTexture.Reset();
    s.transfer.Reset();
    s.allocated={};
    s.mirrorReady=false;
    s.desktopReplacedPending=false;
    if(s.stage==Stage::Rendered||s.stage==Stage::Publish||s.stage==Stage::Feedback)s.stage=Stage::Skip;
    else s.stage=Stage::Idle;
}

void Close() noexcept {
    if(s.closed.load(std::memory_order_relaxed))return;
    s.stop=true;
    ReleaseDeviceResources();
    s.d11.Reset();
    s.device.Reset();
    s.channel.Close();
    if(s.resetEnabled){MH_DisableHook(s.resetTarget);s.resetEnabled=false;}
    s.closed.store(true,std::memory_order_release);
}

HRESULT WINAPI ResetHook(IDirect3DDevice9* device,D3DPRESENT_PARAMETERS* parameters){
    if(device==s.device.Get()){
        if(GetCurrentThreadId()!=s.thread)return D3DERR_INVALIDCALL;
        // Release default-pool eye/mirror resources before D3D9 Reset, keep IPC alive.
        ReleaseDeviceResources();
    }
    return s.resetOriginal(device,parameters);
}

bool ProtectReset(){
    if(s.resetEnabled)return true;
    void** table=nullptr;
    if(!Read(s.device.Get(),&table,sizeof(table))||!Read(table+16,&s.resetTarget,sizeof(void*)))return false;
    MEMORY_BASIC_INFORMATION info{};
    if(!VirtualQuery(s.resetTarget,&info,sizeof(info))||info.AllocationBase!=GetModuleHandleW(L"d3d9.dll")||
       !(info.Protect&(PAGE_EXECUTE|PAGE_EXECUTE_READ|PAGE_EXECUTE_READWRITE)))return false;
    if(MH_CreateHook(s.resetTarget,reinterpret_cast<void*>(&ResetHook),reinterpret_cast<void**>(&s.resetOriginal))!=MH_OK)return false;
    if(MH_EnableHook(s.resetTarget)!=MH_OK)return false;
    s.resetEnabled=true;
    return true;
}

bool Prepare(){
    LUID luid{};
    if(FAILED(graphics::D3D9CpuPair::AdapterLuid(s.device.Get(),luid))||
       luid.LowPart!=s.requirements.adapterLow||luid.HighPart!=s.requirements.adapterHigh)return false;
    if(!ProtectReset())return false;
    if(!s.d11){
        ComPtr<IDXGIFactory1> factory;if(FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory))))return false;
        ComPtr<IDXGIAdapter1> chosen;
        for(UINT i=0;;++i){
            ComPtr<IDXGIAdapter1> adapter;if(factory->EnumAdapters1(i,&adapter)!=S_OK)break;
            DXGI_ADAPTER_DESC1 desc{};
            if(SUCCEEDED(adapter->GetDesc1(&desc))&&desc.AdapterLuid.LowPart==luid.LowPart&&desc.AdapterLuid.HighPart==luid.HighPart){chosen=adapter;break;}
        }
        if(!chosen)return false;
        const D3D_FEATURE_LEVEL levels[]={D3D_FEATURE_LEVEL_11_0};D3D_FEATURE_LEVEL level{};
        if(FAILED(D3D11CreateDevice(chosen.Get(),D3D_DRIVER_TYPE_UNKNOWN,nullptr,D3D11_CREATE_DEVICE_BGRA_SUPPORT,levels,1,D3D11_SDK_VERSION,&s.d11,&level,nullptr)))return false;
    }
    if(s.transfer.Create(s.device.Get(),s.d11.Get(),s.requirements.width,s.requirements.height,D3DFMT_A8R8G8B8,DXGI_FORMAT(s.requirements.format),++s.epoch)!=graphics::TransferResult::Ok)return false;
    s.allocated=s.requirements;
    return true;
}

bool MirrorTarget(ComPtr<IDirect3DSurface9>& back,D3DSURFACE_DESC& desc){
    if(!s.device||FAILED(s.device->GetBackBuffer(0,0,D3DBACKBUFFER_TYPE_MONO,&back))||FAILED(back->GetDesc(&desc)))return false;
    if(!desc.Width||!desc.Height||desc.Width>4096||desc.Height>4096||desc.Pool!=D3DPOOL_DEFAULT||!(desc.Usage&D3DUSAGE_RENDERTARGET)||
       (desc.Format!=D3DFMT_A8R8G8B8&&desc.Format!=D3DFMT_X8R8G8B8))return false;
    D3DCAPS9 caps{};if(FAILED(s.device->GetDeviceCaps(&caps)))return false;
    s.mirrorTextureFilterCaps=caps.TextureFilterCaps;
    s.mirrorRenderTargets=caps.NumSimultaneousRTs;
    if(!(caps.DevCaps2&D3DDEVCAPS2_CAN_STRETCHRECT_FROM_TEXTURES))return false;
    const DWORD point=D3DPTFILTERCAPS_MINFPOINT|D3DPTFILTERCAPS_MAGFPOINT;
    s.mirrorFilter=(caps.StretchRectFilterCaps&point)==point?D3DTEXF_POINT:D3DTEXF_NONE;
    return true;
}
bool SameMirrorTarget(const D3DSURFACE_DESC& desc){
    return desc.Width==s.mirrorDescription.Width&&desc.Height==s.mirrorDescription.Height&&desc.Format==s.mirrorDescription.Format&&
           desc.MultiSampleType==s.mirrorDescription.MultiSampleType&&desc.MultiSampleQuality==s.mirrorDescription.MultiSampleQuality&&desc.Pool==s.mirrorDescription.Pool;
}
bool CurrentFocus(){
    xr::ControllerFrame controls{};std::uint64_t sequence=0;
    return s.channel.ReadInput(controls,sequence)==ipc::ChannelResult::Ok&&controls.focused&&controls.spaceGeneration==s.tracking.spaceGeneration;
}

struct MirrorRenderSetting {D3DRENDERSTATETYPE state;DWORD value;};
constexpr MirrorRenderSetting mirrorRenderSettings[]={
    {D3DRS_ZENABLE,FALSE},{D3DRS_ZWRITEENABLE,FALSE},{D3DRS_ALPHATESTENABLE,FALSE},
    {D3DRS_ALPHABLENDENABLE,FALSE},{D3DRS_SEPARATEALPHABLENDENABLE,FALSE},
    {D3DRS_CULLMODE,D3DCULL_NONE},{D3DRS_FILLMODE,D3DFILL_SOLID},{D3DRS_LIGHTING,FALSE},
    {D3DRS_FOGENABLE,FALSE},{D3DRS_SPECULARENABLE,FALSE},{D3DRS_STENCILENABLE,FALSE},{D3DRS_SCISSORTESTENABLE,FALSE},
    {D3DRS_CLIPPLANEENABLE,0},{D3DRS_SRGBWRITEENABLE,FALSE},{D3DRS_DITHERENABLE,FALSE},
    {D3DRS_COLORWRITEENABLE,15},{D3DRS_MULTISAMPLEANTIALIAS,TRUE},{D3DRS_MULTISAMPLEMASK,0xffffffff},
    {D3DRS_VERTEXBLEND,D3DVBF_DISABLE},{D3DRS_INDEXEDVERTEXBLENDENABLE,FALSE},{D3DRS_WRAP0,0}
};
struct MirrorStageSetting {DWORD stage;D3DTEXTURESTAGESTATETYPE state;DWORD value;};
constexpr MirrorStageSetting mirrorStageSettings[]={
    {0,D3DTSS_COLOROP,D3DTOP_SELECTARG1},{0,D3DTSS_COLORARG1,D3DTA_TEXTURE},
    {0,D3DTSS_RESULTARG,D3DTA_CURRENT},{0,D3DTSS_ALPHAOP,D3DTOP_SELECTARG1},{0,D3DTSS_ALPHAARG1,D3DTA_TEXTURE},
    {0,D3DTSS_TEXCOORDINDEX,0},{0,D3DTSS_TEXTURETRANSFORMFLAGS,D3DTTFF_DISABLE},
    {1,D3DTSS_COLOROP,D3DTOP_DISABLE},{1,D3DTSS_ALPHAOP,D3DTOP_DISABLE}
};
struct MirrorSamplerSetting {D3DSAMPLERSTATETYPE state;DWORD value;};
constexpr MirrorSamplerSetting mirrorSamplerSettings[]={
    {D3DSAMP_ADDRESSU,D3DTADDRESS_CLAMP},{D3DSAMP_ADDRESSV,D3DTADDRESS_CLAMP},
    {D3DSAMP_MINFILTER,D3DTEXF_POINT},{D3DSAMP_MAGFILTER,D3DTEXF_POINT},
    {D3DSAMP_MIPFILTER,D3DTEXF_NONE},{D3DSAMP_MAXMIPLEVEL,0},{D3DSAMP_MIPMAPLODBIAS,0},{D3DSAMP_SRGBTEXTURE,FALSE}
};
bool OptionalSurface(HRESULT result){return SUCCEEDED(result)||result==D3DERR_NOTFOUND;}

struct MirrorDeviceState {
    ComPtr<IDirect3DStateBlock9> block;std::array<ComPtr<IDirect3DSurface9>,4> colors;ComPtr<IDirect3DSurface9> depth;
    D3DVIEWPORT9 viewport{};UINT count=0;
    bool Capture(){
        auto* d=s.device.Get();count=s.mirrorRenderTargets;
        if(count<1||count>colors.size())return false;
        for(UINT i=0;i<count;++i){const auto hr=d->GetRenderTarget(i,&colors[i]);if(!(i?OptionalSurface(hr):SUCCEEDED(hr)))return false;}
        if(!OptionalSurface(d->GetDepthStencilSurface(&depth))||FAILED(d->GetViewport(&viewport)))return false;
        return SUCCEEDED(d->CreateStateBlock(D3DSBT_ALL,&block))&&SUCCEEDED(block->Capture());
    }
    bool Restore(){
        auto* d=s.device.Get();bool okay=SUCCEEDED(block->Apply());
        auto ok=[&](HRESULT hr){if(FAILED(hr))okay=false;};
        ok(d->SetDepthStencilSurface(nullptr));
        for(UINT i=1;i<count;++i)ok(d->SetRenderTarget(i,nullptr));
        ok(d->SetRenderTarget(0,colors[0].Get()));
        for(UINT i=1;i<count;++i)ok(d->SetRenderTarget(i,colors[i].Get()));
        ok(d->SetDepthStencilSurface(depth.Get()));ok(d->SetViewport(&viewport));
        return okay;
    }
};

bool MirrorTexture(const D3DSURFACE_DESC& source,ComPtr<IDirect3DTexture9>& texture){
    // Always copy into our persistent s.mirrorTexture so non-XR desktop frames
    // can re-blit the last VR eye without flickering back to the flat desktop view!
    if(!s.mirrorTexture||s.mirrorTextureDescription.Width!=source.Width||s.mirrorTextureDescription.Height!=source.Height||s.mirrorTextureDescription.Format!=source.Format){
        s.mirrorTexture.Reset();
        if(FAILED(s.device->CreateTexture(source.Width,source.Height,1,D3DUSAGE_RENDERTARGET,source.Format,D3DPOOL_DEFAULT,&s.mirrorTexture,nullptr)))return false;
        s.mirrorTextureDescription=source;
    }
    if(s.eyes[0]){
        ComPtr<IDirect3DSurface9> first;
        if(FAILED(s.mirrorTexture->GetSurfaceLevel(0,&first)))return false;
        if(FAILED(s.device->StretchRect(s.eyes[0].Get(),nullptr,first.Get(),nullptr,D3DTEXF_NONE)))return false;
    }
    texture=s.mirrorTexture;return true;
}

bool MirrorQuad(IDirect3DSurface9* back,const D3DSURFACE_DESC& target,const D3DSURFACE_DESC& source,const RECT& crop,bool useCached){
    ComPtr<IDirect3DTexture9> texture;
    if(useCached){if(!s.mirrorTexture)return false;texture=s.mirrorTexture;}
    else if(!MirrorTexture(source,texture))return false;
    MirrorDeviceState saved;if(!saved.Capture())return false;
    if(FAILED(s.device->BeginScene()))return false;
    auto* d=s.device.Get();bool okay=true;
    auto set=[&](HRESULT hr){if(FAILED(hr))okay=false;};
    set(d->SetDepthStencilSurface(nullptr));for(UINT i=1;i<saved.count;++i)set(d->SetRenderTarget(i,nullptr));
    set(d->SetRenderTarget(0,back));const D3DVIEWPORT9 viewport{0,0,target.Width,target.Height,0,1};set(d->SetViewport(&viewport));
    set(d->SetVertexShader(nullptr));set(d->SetPixelShader(nullptr));set(d->SetFVF(D3DFVF_XYZRHW|D3DFVF_TEX1));
    set(d->SetTexture(0,texture.Get()));
    for(const auto& setting:mirrorRenderSettings)set(d->SetRenderState(setting.state,setting.value));
    for(const auto& setting:mirrorStageSettings)set(d->SetTextureStageState(setting.stage,setting.state,setting.value));
    const DWORD linear=D3DPTFILTERCAPS_MINFLINEAR|D3DPTFILTERCAPS_MAGFLINEAR;
    s.mirrorFilter=(s.mirrorTextureFilterCaps&linear)==linear?D3DTEXF_LINEAR:D3DTEXF_POINT;
    for(const auto& setting:mirrorSamplerSettings)set(d->SetSamplerState(0,setting.state,
        setting.state==D3DSAMP_MINFILTER||setting.state==D3DSAMP_MAGFILTER?DWORD(s.mirrorFilter):setting.value));
    struct Vertex {float x,y,z,rhw,u,v;};
    const float u0=float(crop.left)/source.Width,u1=float(crop.right)/source.Width,v0=float(crop.top)/source.Height,v1=float(crop.bottom)/source.Height;
    const float right=float(target.Width)-0.5f,bottom=float(target.Height)-0.5f;
    const Vertex vertices[]={{-0.5f,-0.5f,0,1,u0,v0},{right,-0.5f,0,1,u1,v0},{-0.5f,bottom,0,1,u0,v1},{right,bottom,0,1,u1,v1}};
    if(okay)okay=SUCCEEDED(d->DrawPrimitiveUP(D3DPT_TRIANGLESTRIP,2,vertices,sizeof(Vertex)));
    const auto end=d->EndScene();if(FAILED(end))okay=false;
    const bool restored=saved.Restore();
    if(!restored||FAILED(end)){++s.mirrorStateFailures;return false;}
    return okay;
}

void MirrorDesktop(bool useCached=false){
    ComPtr<IDirect3DSurface9> back;D3DSURFACE_DESC desc{},source{};
    if(!MirrorTarget(back,desc)){s.mirrorReady=false;return;}
    if(useCached){
        if(!s.mirrorTexture){s.mirrorReady=false;return;}
        source=s.mirrorTextureDescription;
    }else{
        if(!s.eyes[0]||FAILED(s.eyes[0]->GetDesc(&source))){s.mirrorReady=false;return;}
    }
    if(source.Pool!=D3DPOOL_DEFAULT||source.Format!=D3DFMT_A8R8G8B8||source.MultiSampleType!=D3DMULTISAMPLE_NONE||
       source.Width!=s.requirements.width||source.Height!=s.requirements.height){s.mirrorReady=false;return;}
    RECT crop{0,0,LONG(source.Width),LONG(source.Height)};
    if(std::uint64_t(source.Width)*desc.Height>std::uint64_t(source.Height)*desc.Width){
        const LONG width=LONG(std::uint64_t(source.Height)*desc.Width/desc.Height);crop.left=(LONG(source.Width)-width)/2;crop.right=crop.left+width;
    }else{
        const LONG height=LONG(std::uint64_t(source.Width)*desc.Height/desc.Width);crop.top=(LONG(source.Height)-height)/2;crop.bottom=crop.top+height;
    }
    if(crop.right<=crop.left||crop.bottom<=crop.top){s.mirrorReady=false;return;}
    if(desc.MultiSampleType!=D3DMULTISAMPLE_NONE){s.mirrorReady=MirrorQuad(back.Get(),desc,source,crop,useCached);}
    else {
        ComPtr<IDirect3DTexture9> tex;
        if(!useCached&&!MirrorTexture(source,tex)){s.mirrorReady=false;return;}
        ComPtr<IDirect3DSurface9> srcSurf;
        if(!s.mirrorTexture||FAILED(s.mirrorTexture->GetSurfaceLevel(0,&srcSurf))){s.mirrorReady=false;return;}
        s.mirrorReady=SUCCEEDED(s.device->StretchRect(srcSurf.Get(),&crop,back.Get(),nullptr,s.mirrorFilter));
    }
    if(s.mirrorReady)s.mirrorDescription=desc;
}

void Reap(){
    if(s.stage!=Stage::Feedback)return;
    const auto outcome=s.channel.PollOutcome();
    if(outcome==ipc::Outcome::Pending)return;
    const bool consumed=outcome==ipc::Outcome::Consumed;
    if(!s.transfer.PairConsumed(s.ticket,consumed)){ReleaseDeviceResources();return;}
    s.stage=Stage::Idle;
}

void Skip(){
    const auto result=s.channel.Skip();
    if(result==ipc::ChannelResult::Busy){s.stage=Stage::Skip;return;}
    if(result==ipc::ChannelResult::Closed){Close();return;}
    s.stage=Stage::Idle;
}
}

bool StartEyeBridge(const wchar_t* token,bool suppressDesktop){
    if(!s.channel.ConnectProducer(token))return false;
    s.suppressDesktop=suppressDesktop;s.stop=false;s.closed=false;return true;
}
bool EyeBridgeStateUnsafe() noexcept {return s.unsafeRenderFailures!=0||s.mirrorStateFailures!=0;}
bool EyeBridgeDesktopReady() noexcept {return s.suppressDesktop&&s.mirrorReady&&!s.closed.load(std::memory_order_acquire)&&!s.stop.load(std::memory_order_acquire);}

bool ReadEyeBridgeControls(xr::ControllerFrame& controls,std::uint64_t& sequence) noexcept{
    controls={};sequence=0;
    if(s.closed.load(std::memory_order_acquire)||s.stop.load(std::memory_order_acquire))return false;
    if(s.thread&&s.thread!=GetCurrentThreadId())return false;
    return s.channel.ReadInput(controls,sequence)==ipc::ChannelResult::Ok;
}

bool SendEyeBridgeHaptics(std::uint64_t sequence,const std::array<xr::HapticPulse,2>& pulses) noexcept {
    if(s.closed.load(std::memory_order_acquire)||s.stop.load(std::memory_order_acquire))return false;
    if(s.thread&&s.thread!=GetCurrentThreadId())return false;
    return s.channel.SendHaptics(sequence,pulses)==ipc::ChannelResult::Ok;
}

void StopEyeBridge() noexcept{s.stop.store(true,std::memory_order_release);}
bool EyeBridgeClosed() noexcept{return s.closed.load(std::memory_order_acquire);}

EyeBridgeResult EyeBridgeLevel(void* scene,void* ri,IDirect3DDevice9* device,EyeRenderer render,bool replaceDesktop) noexcept {try{
    if(s.closed.load(std::memory_order_acquire)||s.stop.load(std::memory_order_acquire))return EyeBridgeResult::NoPair;
    if(!s.thread)s.thread=GetCurrentThreadId();
    if(s.thread!=GetCurrentThreadId())return EyeBridgeResult::NoPair;
    if(s.device&&s.device.Get()!=device){
        // Device recreated (e.g. renderer restart): release old resources and bind new device.
        ReleaseDeviceResources();
        if(s.resetEnabled){MH_DisableHook(s.resetTarget);s.resetEnabled=false;}
        s.device=device;
    }
    Reap();if(s.closed.load())return EyeBridgeResult::NoPair;
    if(s.stage!=Stage::Idle){
        // Reuse last VR eye mirror on intermediate desktop ticks to prevent spectator flicker!
        if(replaceDesktop&&s.mirrorReady&&s.mirrorTexture){s.desktopReplacedPending=true;return EyeBridgeResult::DesktopReplaced;}
        return EyeBridgeResult::NoPair;
    }
    const auto taken=s.channel.TryTake(s.request);
    if(taken==ipc::ChannelResult::Closed){Close();return EyeBridgeResult::NoPair;}
    if(taken!=ipc::ChannelResult::Ok){
        if(replaceDesktop&&s.mirrorReady&&s.mirrorTexture){s.desktopReplacedPending=true;return EyeBridgeResult::DesktopReplaced;}
        return EyeBridgeResult::NoPair;
    }
    if(!ipc::Decode(s.request,s.requirements,s.tracking)||s.requirements.width>4096||s.requirements.height>4096||
       std::uint64_t(s.requirements.width)*s.requirements.height*40>512ULL*1024*1024){Skip();return EyeBridgeResult::NoPair;}
    if(!s.device)s.device=device;
    if(std::memcmp(&s.requirements,&s.allocated,sizeof(s.allocated))){s.mirrorReady=false;s.stage=Stage::Prepare;return EyeBridgeResult::NoPair;}
    if(Now()>=s.request.deadlineQpc){Skip();return EyeBridgeResult::NoPair;}
    if(replaceDesktop&&!CurrentFocus()){Skip();return EyeBridgeResult::NoPair;}
    const auto outcome=render(scene,ri,s.requirements,s.tracking,s.eyes);
    if(outcome==EyeRenderResult::FailedUnsafe){++s.unsafeRenderFailures;Close();return EyeBridgeResult::FailedUnsafe;}
    if(outcome==EyeRenderResult::FailedRestored){
        // Transient failure (e.g. menu, pause, death, map load) — drop pair, keep bridge alive!
        for(auto& eye:s.eyes)eye.Reset();
        Skip();
        return EyeBridgeResult::FailedRestored;
    }
    s.stage=Stage::Rendered;
    if(replaceDesktop&&EyeBridgeDesktopReady()&&Now()<s.request.deadlineQpc&&CurrentFocus()){
        ComPtr<IDirect3DSurface9> back;D3DSURFACE_DESC desc{};
        if(MirrorTarget(back,desc)&&SameMirrorTarget(desc)){
            s.desktopReplacedPending=true;return EyeBridgeResult::DesktopReplaced;
        }
        s.mirrorReady=false;
    }
    return EyeBridgeResult::PairReady;
}catch(...){++s.unsafeRenderFailures;Close();return EyeBridgeResult::FailedUnsafe;}}

void EyeBridgePresent(bool worldValid) noexcept {try{
    if(s.closed.load(std::memory_order_acquire))return;
    if(!s.thread)s.thread=GetCurrentThreadId();
    if(s.thread!=GetCurrentThreadId())return;
    if(s.stop.load(std::memory_order_acquire)){Close();return;}
    // If we are in a menu, dead, or traveling between maps, keep the bridge alive
    // and simply skip any pending XR frame request cleanly.
    if(!worldValid){
        for(auto& eye:s.eyes)eye.Reset();
        s.desktopReplacedPending=false;
        Reap();
        if(s.stage==Stage::Rendered||s.stage==Stage::Skip)Skip();
        else if(s.stage==Stage::Idle){
            ipc::FrameRequest req{};
            if(s.channel.TryTake(req)==ipc::ChannelResult::Ok)Skip();
        }
        return;
    }
    if(s.suppressDesktop&&s.stage==Stage::Rendered&&(s.desktopReplacedPending||(Now()<s.request.deadlineQpc&&CurrentFocus()))){
        MirrorDesktop(false);s.desktopReplacedPending=false;
        if(s.mirrorStateFailures){s.suppressDesktop=false;s.mirrorReady=false;s.mirrorStateFailures=0;}
    }else if(s.suppressDesktop&&s.desktopReplacedPending&&s.mirrorTexture){
        MirrorDesktop(true);s.desktopReplacedPending=false;
        if(s.mirrorStateFailures){s.suppressDesktop=false;s.mirrorReady=false;s.mirrorStateFailures=0;}
    }
    Reap();if(s.closed.load())return;
    if(s.stage==Stage::Prepare){if(!Prepare()){ReleaseDeviceResources();Skip();return;}Skip();return;}
    if(s.stage==Stage::Skip){Skip();return;}
    if(s.stage==Stage::Rendered){
        if(Now()>=s.request.deadlineQpc){for(auto& eye:s.eyes)eye.Reset();Skip();return;}
        const graphics::FrameMetadata metadata{++s.frame,s.tracking.spaceGeneration,s.tracking.generation,s.tracking.predictedNs};
        const auto result=s.transfer.Publish({s.eyes[0].Get(),s.eyes[1].Get()},metadata,s.ticket);
        for(auto& eye:s.eyes)eye.Reset();
        if(result==graphics::TransferResult::Busy){Skip();return;}
        if(result!=graphics::TransferResult::Ok){ReleaseDeviceResources();Skip();return;}
        s.stage=Stage::Publish;
    }
    if(s.stage==Stage::Publish){
        const auto result=s.channel.Publish(s.transfer.Descriptor(),s.ticket);
        if(result==ipc::ChannelResult::Busy)return;
        if(result==ipc::ChannelResult::Ok){s.stage=Stage::Feedback;return;}
        s.transfer.PairConsumed(s.ticket,false);
        if(result==ipc::ChannelResult::Closed){Close();return;}
        Skip();
    }
}catch(...){Close();}}

}
