#include "kfvr/graphics/D3D11SharedPair.h"
#include <d3d11_4.h>
#include <d3d12.h>
#include <d3dcompiler.h>
#include <dxgi1_2.h>
#include <wrl/client.h>
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <new>
#include <string>

namespace kfvr::graphics {
using Microsoft::WRL::ComPtr;
namespace {
struct ScopedHandle {
    HANDLE value=nullptr;
    ~ScopedHandle(){if(value)CloseHandle(value);}
};
struct ScopedModule {
    HMODULE value=nullptr;
    ~ScopedModule(){if(value)FreeLibrary(value);}
};
struct SharedEye {
    ComPtr<ID3D11Texture2D> texture;
    ComPtr<IDXGIKeyedMutex> mutex;
    ComPtr<ID3D11ShaderResourceView> srv;
    ComPtr<ID3D11Texture2D> swizzleOut;
    ComPtr<ID3D11RenderTargetView> swizzleRtv;
    HANDLE handle=nullptr;
    ~SharedEye(){if(handle)CloseHandle(handle);}
};
struct PairState {
    ComPtr<ID3D11Device> device;
    ComPtr<ID3D11DeviceContext> context;
    ComPtr<ID3D11DeviceContext4> context4;
    ComPtr<ID3D11Fence> ready11,done11;
    ComPtr<ID3D11VertexShader> swizzleVs;
    ComPtr<ID3D11PixelShader> swizzlePs;
    ComPtr<ID3D11RasterizerState> swizzleRaster;
    ComPtr<ID3D11DepthStencilState> swizzleDepth;
    TextureDescriptor descriptor{};
    std::array<SharedEye,2> eyes{};
    std::uint64_t sequence=0,frameId=0;
    bool d3d12FenceMode=false;
    bool faulted=false;
};
constexpr char kSwizzleShader[]=R"(
struct Vertex {float4 position:SV_POSITION;};
Vertex VS(uint id:SV_VertexID){Vertex o;o.position=float4(id==1?3:-1,id==2?-3:1,0,1);return o;}
Texture2D<float4> image:register(t0);
float4 PS(Vertex i):SV_TARGET{return image.Load(int3(int2(i.position.xy),0));}
)";
std::wstring SessionHex(const TextureDescriptor& d) {
    std::wstring out;out.reserve(32);
    constexpr wchar_t hex[]=L"0123456789abcdef";
    for(auto b:d.session){out+=hex[b>>4];out+=hex[b&15];}
    return out;
}
std::wstring ResourceName(const TextureDescriptor& d,unsigned eye) {
    return L"Local\\KFVR.Texture.v1."+SessionHex(d)+L"."+std::to_wstring(d.resourceEpoch)+L"."+std::to_wstring(eye);
}
std::wstring FenceName(const TextureDescriptor& d,const wchar_t* kind) {
    return L"Local\\KFVR.D12Fence.v1."+SessionHex(d)+L"."+std::to_wstring(d.resourceEpoch)+L"."+kind;
}
HRESULT AdapterIdentity(ID3D11Device* device,TextureDescriptor& descriptor,ComPtr<IDXGIAdapter>* outAdapter=nullptr) noexcept {
    ComPtr<IDXGIDevice> dxgi;HRESULT hr=device->QueryInterface(IID_PPV_ARGS(&dxgi));if(FAILED(hr))return hr;
    ComPtr<IDXGIAdapter> adapter;hr=dxgi->GetAdapter(&adapter);if(FAILED(hr))return hr;
    DXGI_ADAPTER_DESC desc{};hr=adapter->GetDesc(&desc);if(FAILED(hr))return hr;
    descriptor.adapterLow=desc.AdapterLuid.LowPart;descriptor.adapterHigh=desc.AdapterLuid.HighPart;
    if(outAdapter)*outAdapter=adapter;
    return S_OK;
}
bool SlicesValid(const PairState& s,const std::array<TextureSlice,2>& slices) noexcept {
    if(!slices[0].texture||!slices[1].texture)return false;
    ComPtr<IUnknown> identities[2];
    for(unsigned eye=0;eye<2;++eye){
        const auto& slice=slices[eye];D3D11_TEXTURE2D_DESC d{};slice.texture->GetDesc(&d);
        if(!CopyCompatibleFormats(std::uint32_t(d.Format),s.descriptor.format) || d.SampleDesc.Count!=1 || d.SampleDesc.Quality ||
            !d.MipLevels || d.MipLevels>15 || !d.ArraySize ||
            slice.subresource>=std::uint64_t(d.MipLevels)*d.ArraySize || d.Usage!=D3D11_USAGE_DEFAULT)return false;
        const auto mip=slice.subresource%d.MipLevels;
        if((std::max)(1u,d.Width>>mip)!=s.descriptor.width ||
           (std::max)(1u,d.Height>>mip)!=s.descriptor.height)return false;
        ComPtr<ID3D11Device> owner;slice.texture->GetDevice(&owner);if(owner.Get()!=s.device.Get())return false;
        if(FAILED(slice.texture->QueryInterface(IID_PPV_ARGS(&identities[eye]))))return false;
        for(const auto& shared:s.eyes){
            ComPtr<IUnknown> identity;if(FAILED(shared.texture.As(&identity)) || identity==identities[eye])return false;
        }
    }
    return identities[0]!=identities[1] || slices[0].subresource!=slices[1].subresource;
}
TransferResult LockPair(PairState& s,std::uint64_t key,HRESULT& error) noexcept {
    unsigned held=0;
    for(;held<2;++held){
        error=s.eyes[held].mutex->AcquireSync(key,0);
        // WAIT_TIMEOUT/WAIT_ABANDONED are positive HRESULTs. SUCCEEDED is wrong.
        if(error!=S_OK){
            const auto failure=error;
            for(unsigned i=0;i<held;++i){const auto release=s.eyes[i].mutex->ReleaseSync(key);if(release!=S_OK)s.faulted=true;}
            if(failure!=HRESULT(WAIT_TIMEOUT))s.faulted=true;
            return s.faulted?TransferResult::Faulted:TransferResult::Busy;
        }
    }
    error=S_OK;return TransferResult::Ok;
}
TransferResult UnlockPair(PairState& s,std::uint64_t key,HRESULT& error) noexcept {
    HRESULT first=S_OK;
    for(auto& eye:s.eyes){const auto hr=eye.mutex->ReleaseSync(key);if(first==S_OK && hr!=S_OK)first=hr;}
    if(first!=S_OK){s.faulted=true;error=first;return TransferResult::Faulted;}
    return TransferResult::Ok;
}
TransferResult DeviceStatus(PairState& s,HRESULT& error) noexcept {
    error=s.device->GetDeviceRemovedReason();
    if(error!=S_OK){s.faulted=true;return TransferResult::Faulted;}
    return TransferResult::Ok;
}
HRESULT InitRgbaSwizzle(PairState& s) noexcept {
    ScopedModule compiler{LoadLibraryExW(L"d3dcompiler_47.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32)};
    if(!compiler.value)compiler.value=LoadLibraryW(L"d3dcompiler_47.dll");
    if(!compiler.value)return HRESULT_FROM_WIN32(GetLastError());
    using CompileFn=HRESULT(WINAPI*)(LPCVOID,SIZE_T,LPCSTR,const D3D_SHADER_MACRO*,ID3DInclude*,LPCSTR,LPCSTR,UINT,UINT,ID3DBlob**,ID3DBlob**);
    const auto compile=reinterpret_cast<CompileFn>(GetProcAddress(compiler.value,"D3DCompile"));
    if(!compile)return E_NOINTERFACE;
    ComPtr<ID3DBlob> vsBlob,psBlob,errBlob;
    HRESULT hr=compile(kSwizzleShader,sizeof(kSwizzleShader)-1,nullptr,nullptr,nullptr,"VS","vs_5_0",D3DCOMPILE_ENABLE_STRICTNESS,0,&vsBlob,&errBlob);
    if(FAILED(hr))return hr;
    hr=compile(kSwizzleShader,sizeof(kSwizzleShader)-1,nullptr,nullptr,nullptr,"PS","ps_5_0",D3DCOMPILE_ENABLE_STRICTNESS,0,&psBlob,&errBlob);
    if(FAILED(hr))return hr;
    hr=s.device->CreateVertexShader(vsBlob->GetBufferPointer(),vsBlob->GetBufferSize(),nullptr,&s.swizzleVs);
    if(FAILED(hr))return hr;
    hr=s.device->CreatePixelShader(psBlob->GetBufferPointer(),psBlob->GetBufferSize(),nullptr,&s.swizzlePs);
    if(FAILED(hr))return hr;
    D3D11_RASTERIZER_DESC raster{};raster.FillMode=D3D11_FILL_SOLID;raster.CullMode=D3D11_CULL_NONE;raster.DepthClipEnable=TRUE;
    hr=s.device->CreateRasterizerState(&raster,&s.swizzleRaster);if(FAILED(hr))return hr;
    D3D11_DEPTH_STENCIL_DESC depth{};depth.DepthEnable=FALSE;
    hr=s.device->CreateDepthStencilState(&depth,&s.swizzleDepth);if(FAILED(hr))return hr;
    // Linear UNORM views perform only BGRA->RGBA channel swizzle without double-encoding sRGB.
    D3D11_TEXTURE2D_DESC outDesc{};
    outDesc.Width=s.descriptor.width;outDesc.Height=s.descriptor.height;outDesc.MipLevels=outDesc.ArraySize=1;
    outDesc.Format=DXGI_FORMAT_R8G8B8A8_UNORM;outDesc.SampleDesc.Count=1;outDesc.Usage=D3D11_USAGE_DEFAULT;
    outDesc.BindFlags=D3D11_BIND_RENDER_TARGET|D3D11_BIND_SHADER_RESOURCE;
    for(unsigned eye=0;eye<2;++eye){
        hr=s.device->CreateTexture2D(&outDesc,nullptr,&s.eyes[eye].swizzleOut);if(FAILED(hr))return hr;
        hr=s.device->CreateShaderResourceView(s.eyes[eye].texture.Get(),nullptr,&s.eyes[eye].srv);if(FAILED(hr))return hr;
        hr=s.device->CreateRenderTargetView(s.eyes[eye].swizzleOut.Get(),nullptr,&s.eyes[eye].swizzleRtv);if(FAILED(hr))return hr;
    }
    return S_OK;
}
}
struct D3D11PairProducer::State:PairState{};
struct D3D11PairConsumer::State:PairState{};
D3D11PairProducer::D3D11PairProducer()=default;
D3D11PairProducer::~D3D11PairProducer()=default;
void D3D11PairProducer::Reset() noexcept{state_.reset();error_=S_OK;}
HRESULT D3D11PairProducer::LastError()const noexcept{return error_;}
TextureDescriptor D3D11PairProducer::Descriptor()const noexcept{return state_?state_->descriptor:TextureDescriptor{};}
TransferResult D3D11PairProducer::Create(ID3D11Device* device,UINT width,UINT height,DXGI_FORMAT format,std::uint64_t epoch) noexcept {
    Reset();if(!device){error_=E_INVALIDARG;return TransferResult::Invalid;}
    try {
        auto next=std::make_unique<State>();auto& d=next->descriptor;
        d.width=width;d.height=height;d.format=format;d.resourceEpoch=epoch;
        d.reserved[0]=TextureTransportKeyedMutex;d.reserved[1]=0;
        GUID id{};error_=CoCreateGuid(&id);if(FAILED(error_))return TransferResult::Unavailable;
        std::memcpy(d.session.data(),&id,sizeof(id));
        if(!Valid(d)){error_=E_INVALIDARG;return TransferResult::Invalid;}
        next->device=device;device->GetImmediateContext(&next->context);
        error_=AdapterIdentity(device,d);if(FAILED(error_))return TransferResult::Unavailable;
        D3D11_TEXTURE2D_DESC desc{};desc.Width=width;desc.Height=height;desc.MipLevels=desc.ArraySize=1;
        desc.Format=format;desc.SampleDesc.Count=1;desc.Usage=D3D11_USAGE_DEFAULT;
        desc.BindFlags=D3D11_BIND_RENDER_TARGET|D3D11_BIND_SHADER_RESOURCE;
        desc.MiscFlags=D3D11_RESOURCE_MISC_SHARED_NTHANDLE|D3D11_RESOURCE_MISC_SHARED_KEYEDMUTEX;
        for(unsigned eye=0;eye<2;++eye){
            auto& target=next->eyes[eye];error_=device->CreateTexture2D(&desc,nullptr,&target.texture);
            if(FAILED(error_))return TransferResult::Unavailable;
            error_=target.texture.As(&target.mutex);if(FAILED(error_))return TransferResult::Unavailable;
            ComPtr<IDXGIResource1> resource;error_=target.texture.As(&resource);if(FAILED(error_))return TransferResult::Unavailable;
            const auto name=ResourceName(d,eye);
            error_=resource->CreateSharedHandle(nullptr,DXGI_SHARED_RESOURCE_READ|DXGI_SHARED_RESOURCE_WRITE,name.c_str(),&target.handle);
            if(FAILED(error_))return TransferResult::Unavailable;
        }
        state_=std::move(next);return TransferResult::Ok;
    }catch(...){error_=E_OUTOFMEMORY;return TransferResult::Unavailable;}
}
TransferResult D3D11PairProducer::Publish(const std::array<TextureSlice,2>& sources,const FrameMetadata& frame,PairTicket& ticket) noexcept {
    ticket={};
    if(!state_){error_=E_UNEXPECTED;return TransferResult::Unavailable;}
    auto& s=*state_;if(s.faulted)return TransferResult::Faulted;
    if(!frame.frameId||frame.frameId<=s.frameId||!frame.spaceGeneration||!frame.trackingGeneration||
        frame.predictedNs<=0||s.sequence>=0x7fffffffffffffffULL||!SlicesValid(s,sources)){
        error_=E_INVALIDARG;return TransferResult::Invalid;
    }
    if(DeviceStatus(s,error_)!=TransferResult::Ok)return TransferResult::Faulted;
    const auto locked=LockPair(s,s.sequence*2,error_);if(locked!=TransferResult::Ok)return locked;
    for(unsigned eye=0;eye<2;++eye)s.context->CopySubresourceRegion(s.eyes[eye].texture.Get(),0,0,0,0,sources[eye].texture,sources[eye].subresource,nullptr);
    s.context->Flush();
    const auto deviceResult=DeviceStatus(s,error_);
    const auto next=s.sequence+1;
    const auto unlocked=UnlockPair(s,deviceResult==TransferResult::Ok?next*2-1:s.sequence*2,error_);
    if(deviceResult!=TransferResult::Ok||unlocked!=TransferResult::Ok)return TransferResult::Faulted;
    s.sequence=next;s.frameId=frame.frameId;
    ticket.resourceEpoch=s.descriptor.resourceEpoch;ticket.sequence=next;ticket.frameId=frame.frameId;
    ticket.spaceGeneration=frame.spaceGeneration;ticket.trackingGeneration=frame.trackingGeneration;
    ticket.predictedNs=frame.predictedNs;ticket.session=s.descriptor.session;
    return TransferResult::Ok;
}
D3D11PairConsumer::D3D11PairConsumer()=default;
D3D11PairConsumer::~D3D11PairConsumer()=default;
void D3D11PairConsumer::Reset()noexcept{state_.reset();error_=S_OK;}
HRESULT D3D11PairConsumer::LastError()const noexcept{return error_;}
TransferResult D3D11PairConsumer::Open(ID3D11Device* device,const TextureDescriptor& descriptor) noexcept {
    Reset();if(!device||!Valid(descriptor)){error_=E_INVALIDARG;return TransferResult::Invalid;}
    try {
        auto next=std::make_unique<State>();next->device=device;next->descriptor=descriptor;device->GetImmediateContext(&next->context);
        TextureDescriptor actual{};ComPtr<IDXGIAdapter> adapter;
        error_=AdapterIdentity(device,actual,&adapter);if(FAILED(error_))return TransferResult::Unavailable;
        if(actual.adapterLow!=descriptor.adapterLow||actual.adapterHigh!=descriptor.adapterHigh){error_=E_INVALIDARG;return TransferResult::Invalid;}

        if(descriptor.reserved[0]==TextureTransportD3D12Fence){
            next->d3d12FenceMode=true;
            ComPtr<ID3D11Device5> device5;error_=device->QueryInterface(IID_PPV_ARGS(&device5));if(FAILED(error_))return TransferResult::Unavailable;
            error_=next->context.As(&next->context4);if(FAILED(error_))return TransferResult::Unavailable;

            // Open the producer's named D3D12 shared textures & fences using a short-lived D3D12 device
            // in the 64-bit host (128 TB VA), then release D3D12 immediately after opening handles.
            ScopedModule d3d12Mod{LoadLibraryExW(L"d3d12.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32)};
            if(!d3d12Mod.value)d3d12Mod.value=LoadLibraryW(L"d3d12.dll");
            if(!d3d12Mod.value){error_=HRESULT_FROM_WIN32(GetLastError());return TransferResult::Unavailable;}
            const auto createD12=reinterpret_cast<PFN_D3D12_CREATE_DEVICE>(GetProcAddress(d3d12Mod.value,"D3D12CreateDevice"));
            if(!createD12){error_=E_NOINTERFACE;return TransferResult::Unavailable;}
            ComPtr<ID3D12Device> d12;
            error_=createD12(adapter.Get(),D3D_FEATURE_LEVEL_11_0,IID_PPV_ARGS(&d12));
            if(FAILED(error_))return TransferResult::Unavailable;

            for(unsigned eye=0;eye<2;++eye){
                auto& target=next->eyes[eye];
                ScopedHandle hTex;
                error_=d12->OpenSharedHandleByName(ResourceName(descriptor,eye).c_str(),GENERIC_ALL,&hTex.value);
                if(FAILED(error_))return TransferResult::Unavailable;
                error_=device5->OpenSharedResource1(hTex.value,IID_PPV_ARGS(&target.texture));
                if(FAILED(error_))return TransferResult::Unavailable;
                D3D11_TEXTURE2D_DESC d{};target.texture->GetDesc(&d);
                if(d.Width!=descriptor.width||d.Height!=descriptor.height||d.Format!=DXGI_FORMAT_B8G8R8A8_UNORM||
                   d.MipLevels!=1||d.ArraySize!=1||d.SampleDesc.Count!=1||d.SampleDesc.Quality||d.Usage!=D3D11_USAGE_DEFAULT){
                    error_=E_INVALIDARG;return TransferResult::Invalid;
                }
            }
            {
                ScopedHandle hReady,hDone;
                error_=d12->OpenSharedHandleByName(FenceName(descriptor,L"ready").c_str(),GENERIC_ALL,&hReady.value);
                if(FAILED(error_))return TransferResult::Unavailable;
                error_=device5->OpenSharedFence(hReady.value,IID_PPV_ARGS(&next->ready11));
                if(FAILED(error_))return TransferResult::Unavailable;
                error_=d12->OpenSharedHandleByName(FenceName(descriptor,L"done").c_str(),GENERIC_ALL,&hDone.value);
                if(FAILED(error_))return TransferResult::Unavailable;
                error_=device5->OpenSharedFence(hDone.value,IID_PPV_ARGS(&next->done11));
                if(FAILED(error_))return TransferResult::Unavailable;
            }
            const bool needRgba=(descriptor.format==DXGI_FORMAT_R8G8B8A8_UNORM||descriptor.format==DXGI_FORMAT_R8G8B8A8_UNORM_SRGB);
            if(needRgba){
                error_=InitRgbaSwizzle(*next);
                if(FAILED(error_))return TransferResult::Unavailable;
            }
            state_=std::move(next);return TransferResult::Ok;
        }

        ComPtr<ID3D11Device1> device1;error_=device->QueryInterface(IID_PPV_ARGS(&device1));if(FAILED(error_))return TransferResult::Unavailable;
        for(unsigned eye=0;eye<2;++eye){
            auto& target=next->eyes[eye];const auto name=ResourceName(descriptor,eye);
            error_=device1->OpenSharedResourceByName(name.c_str(),DXGI_SHARED_RESOURCE_READ|DXGI_SHARED_RESOURCE_WRITE,IID_PPV_ARGS(&target.texture));
            if(FAILED(error_))return TransferResult::Unavailable;
            D3D11_TEXTURE2D_DESC d{};target.texture->GetDesc(&d);
            if(d.Width!=descriptor.width||d.Height!=descriptor.height||d.Format!=DXGI_FORMAT(descriptor.format)||d.MipLevels!=1||
                d.ArraySize!=1||d.SampleDesc.Count!=1||d.SampleDesc.Quality||d.Usage!=D3D11_USAGE_DEFAULT||
                !(d.MiscFlags&D3D11_RESOURCE_MISC_SHARED_KEYEDMUTEX)||!(d.MiscFlags&D3D11_RESOURCE_MISC_SHARED_NTHANDLE)){
                error_=E_INVALIDARG;return TransferResult::Invalid;
            }
            error_=target.texture.As(&target.mutex);if(FAILED(error_))return TransferResult::Unavailable;
        }
        state_=std::move(next);return TransferResult::Ok;
    }catch(...){error_=E_OUTOFMEMORY;return TransferResult::Unavailable;}
}
TransferResult D3D11PairConsumer::Copy(const PairTicket& ticket,const std::array<TextureSlice,2>& destinations) noexcept {
    if(!state_){error_=E_UNEXPECTED;return TransferResult::Unavailable;}
    auto& s=*state_;if(s.faulted)return TransferResult::Faulted;
    if(!Valid(ticket,s.descriptor)||ticket.sequence<=s.sequence||ticket.frameId<=s.frameId||!SlicesValid(s,destinations)){
        error_=E_INVALIDARG;return TransferResult::Invalid;
    }
    if(DeviceStatus(s,error_)!=TransferResult::Ok)return TransferResult::Faulted;
    if(s.d3d12FenceMode){
        error_=s.context4->Wait(s.ready11.Get(),ticket.sequence);
        if(FAILED(error_)){s.faulted=true;return TransferResult::Faulted;}
        if(s.swizzleVs){
            s.context->ClearState();
            s.context->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
            s.context->VSSetShader(s.swizzleVs.Get(),nullptr,0);
            s.context->PSSetShader(s.swizzlePs.Get(),nullptr,0);
            s.context->RSSetState(s.swizzleRaster.Get());
            s.context->OMSetDepthStencilState(s.swizzleDepth.Get(),0);
            const D3D11_VIEWPORT vp{0.f,0.f,float(s.descriptor.width),float(s.descriptor.height),0.f,1.f};
            s.context->RSSetViewports(1,&vp);
            for(unsigned eye=0;eye<2;++eye){
                auto* srv=s.eyes[eye].srv.Get();auto* rtv=s.eyes[eye].swizzleRtv.Get();
                s.context->PSSetShaderResources(0,1,&srv);
                s.context->OMSetRenderTargets(1,&rtv,nullptr);
                s.context->Draw(3,0);
            }
            s.context->ClearState();
            for(unsigned eye=0;eye<2;++eye)
                s.context->CopySubresourceRegion(destinations[eye].texture,destinations[eye].subresource,0,0,0,s.eyes[eye].swizzleOut.Get(),0,nullptr);
        }else{
            for(unsigned eye=0;eye<2;++eye)
                s.context->CopySubresourceRegion(destinations[eye].texture,destinations[eye].subresource,0,0,0,s.eyes[eye].texture.Get(),0,nullptr);
        }
        error_=s.context4->Signal(s.done11.Get(),ticket.sequence);
        s.context->Flush();
        const auto deviceResult=DeviceStatus(s,error_);
        if(FAILED(error_)||deviceResult!=TransferResult::Ok){s.faulted=true;return TransferResult::Faulted;}
        s.sequence=ticket.sequence;s.frameId=ticket.frameId;return TransferResult::Ok;
    }
    const auto locked=LockPair(s,ticket.sequence*2-1,error_);if(locked!=TransferResult::Ok)return locked;
    for(unsigned eye=0;eye<2;++eye)s.context->CopySubresourceRegion(destinations[eye].texture,destinations[eye].subresource,0,0,0,s.eyes[eye].texture.Get(),0,nullptr);
    s.context->Flush();const auto deviceResult=DeviceStatus(s,error_);
    const auto unlocked=UnlockPair(s,ticket.sequence*2,error_);
    if(deviceResult!=TransferResult::Ok||unlocked!=TransferResult::Ok)return TransferResult::Faulted;
    s.sequence=ticket.sequence;s.frameId=ticket.frameId;return TransferResult::Ok;
}
}
