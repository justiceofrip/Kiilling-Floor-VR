#include "kfvr/graphics/D3D9GpuPair.h"
#include <d3d12.h>
#include <d3d9on12.h>
#include <objbase.h>
#include <wrl/client.h>
#include <cstring>
#include <string>

namespace kfvr::graphics {
using Microsoft::WRL::ComPtr;
namespace {
struct Handle {
 HANDLE value=nullptr;
 Handle()=default;
 ~Handle(){Reset();}
 Handle(const Handle&)=delete;
 Handle& operator=(const Handle&)=delete;
 void Reset() noexcept {if(value){CloseHandle(value);value=nullptr;}}
};
struct Failure {HRESULT hr;};
void Check(HRESULT hr){if(FAILED(hr))throw Failure{hr};}
D3D12_RESOURCE_BARRIER Barrier(ID3D12Resource* resource,D3D12_RESOURCE_STATES before,D3D12_RESOURCE_STATES after){
 D3D12_RESOURCE_BARRIER b{};b.Type=D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
 b.Transition={resource,D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES,before,after};return b;
}
double Milliseconds(LARGE_INTEGER start){
 LARGE_INTEGER now{},freq{};QueryPerformanceCounter(&now);QueryPerformanceFrequency(&freq);
 return freq.QuadPart>0?(double(now.QuadPart-start.QuadPart)*1000.0/double(freq.QuadPart)):0.0;
}
std::wstring SessionHex(const TextureDescriptor& d){
 std::wstring out;out.reserve(32);
 constexpr wchar_t hex[]=L"0123456789abcdef";
 for(auto b:d.session){out+=hex[b>>4];out+=hex[b&15];}
 return out;
}
std::wstring SharedTextureName(const TextureDescriptor& d,unsigned eye){
 return L"Local\\KFVR.Texture.v1."+SessionHex(d)+L"."+std::to_wstring(d.resourceEpoch)+L"."+std::to_wstring(eye);
}
std::wstring SharedFenceName(const TextureDescriptor& d,const wchar_t* kind){
 return L"Local\\KFVR.D12Fence.v1."+SessionHex(d)+L"."+std::to_wstring(d.resourceEpoch)+L"."+kind;
}
}

// Direct 32-bit D3D9On12 -> 64-bit KFVRXrHost transport:
// Exports native BGRA8 D3D12 shared textures + shared ready/done fences over named
// NT handles with ZERO ID3D11Device / d3d11.dll / d3dcompiler_47.dll inside 32-bit
// KillingFloor.exe! Eliminates dual-API driver VA reservations and an extra GPU copy.
struct D3D9GpuPair::State {
 ComPtr<IDirect3DDevice9> d9;
 ComPtr<IDirect3DDevice9On12> interop;
 ComPtr<ID3D12Device> d12;
 ComPtr<ID3D12CommandQueue> queue;
 ComPtr<ID3D12CommandAllocator> allocator;
 ComPtr<ID3D12GraphicsCommandList> list;
 ComPtr<ID3D12Fence> ready,done;
 Handle readyHandle,doneHandle;
 std::array<ComPtr<ID3D12Resource>,2> shared,source;
 std::array<Handle,2> sharedHandles;
 std::array<ComPtr<IDirect3DSurface9>,2> nativeSource;
 TextureDescriptor descriptor{};
 PairTicket pendingTicket{};
 UINT width=0,height=0;
 DXGI_FORMAT format{};
 std::uint64_t epoch=0,lastFrame=0,serial=0,readyValue=0,doneValue=0;
 bool pending=false,faulted=false,unsafeSubmission=false,needsRecreate=false;
 std::array<bool,2> checkedOut{};

 bool Drain() noexcept {
  if(!d12||FAILED(d12->GetDeviceRemovedReason()))return true;
  if(unsafeSubmission||checkedOut[0]||checkedOut[1])return false;
  const auto deadline=GetTickCount64()+1000;
  for(const auto& entry:{std::pair{ready.Get(),readyValue},std::pair{done.Get(),doneValue}}){
   if(!entry.first||!entry.second||entry.first->GetCompletedValue()>=entry.second)continue;
   Handle event;event.value=CreateEventW(nullptr,FALSE,FALSE,nullptr);
   if(!event.value||FAILED(entry.first->SetEventOnCompletion(entry.second,event.value)))return false;
   const auto now=GetTickCount64();
   if(now>=deadline||WaitForSingleObject(event.value,DWORD(deadline-now))!=WAIT_OBJECT_0)return false;
  }
  return true;
 }

 void CreateSharedSet(std::uint64_t newEpoch){
  for(auto& h:sharedHandles)h.Reset();
  for(auto& r:shared)r.Reset();
  readyHandle.Reset();doneHandle.Reset();
  ready.Reset();done.Reset();
  serial=readyValue=doneValue=0;

  TextureDescriptor desc{};
  desc.width=width;desc.height=height;desc.format=std::uint32_t(format);desc.resourceEpoch=newEpoch;
  const auto luid=d12->GetAdapterLuid();
  desc.adapterLow=luid.LowPart;desc.adapterHigh=luid.HighPart;
  GUID id{};Check(CoCreateGuid(&id));
  std::memcpy(desc.session.data(),&id,sizeof(id));
  desc.reserved[0]=TextureTransportD3D12Fence;
  desc.reserved[1]=0;
  if(!Valid(desc))throw Failure{E_INVALIDARG};

  Check(d12->CreateFence(0,D3D12_FENCE_FLAG_SHARED,IID_PPV_ARGS(&ready)));
  Check(d12->CreateSharedHandle(ready.Get(),nullptr,GENERIC_ALL,SharedFenceName(desc,L"ready").c_str(),&readyHandle.value));
  Check(d12->CreateFence(0,D3D12_FENCE_FLAG_SHARED,IID_PPV_ARGS(&done)));
  Check(d12->CreateSharedHandle(done.Get(),nullptr,GENERIC_ALL,SharedFenceName(desc,L"done").c_str(),&doneHandle.value));

  D3D12_HEAP_PROPERTIES heap{};heap.Type=D3D12_HEAP_TYPE_DEFAULT;heap.CreationNodeMask=heap.VisibleNodeMask=1;
  D3D12_RESOURCE_DESC resource{};
  resource.Dimension=D3D12_RESOURCE_DIMENSION_TEXTURE2D;
  resource.Width=width;resource.Height=height;resource.DepthOrArraySize=resource.MipLevels=1;
  resource.Format=DXGI_FORMAT_B8G8R8A8_UNORM;resource.SampleDesc.Count=1;
  resource.Layout=D3D12_TEXTURE_LAYOUT_UNKNOWN;
  resource.Flags=D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET|D3D12_RESOURCE_FLAG_ALLOW_SIMULTANEOUS_ACCESS;
  for(unsigned eye=0;eye<2;++eye){
   Check(d12->CreateCommittedResource(&heap,D3D12_HEAP_FLAG_SHARED,&resource,D3D12_RESOURCE_STATE_COMMON,nullptr,IID_PPV_ARGS(&shared[eye])));
   Check(d12->CreateSharedHandle(shared[eye].Get(),nullptr,GENERIC_ALL,SharedTextureName(desc,eye).c_str(),&sharedHandles[eye].value));
  }
  epoch=newEpoch;
  descriptor=desc;
  needsRecreate=false;
 }
};

D3D9GpuPair::D3D9GpuPair()=default;
D3D9GpuPair::~D3D9GpuPair(){Reset();}
bool D3D9GpuPair::Drain() noexcept {
 if(!state_)return true;
 const bool ok=state_->Drain();
 if(ok){
  for(auto& source:state_->source)source.Reset();
  for(auto& source:state_->nativeSource)source.Reset();
  state_->pending=false;
 }
 return ok;
}
bool D3D9GpuPair::Reset() noexcept {
 const bool drained=!state_||state_->Drain();
 // D3D12 does not retain submitted resources for us. On a timeout, preserve
 // their COM ownership in the resident module rather than free in-flight data.
 if(!drained)static_cast<void>(state_.release());else state_.reset();
 error_=drained?S_OK:HRESULT_FROM_WIN32(WAIT_TIMEOUT);lastMs_=0;timing_={};return drained;
}
bool D3D9GpuPair::Supported(IDirect3DDevice9* device) noexcept {
 ComPtr<IDirect3DDevice9On12> interop;
 return device&&SUCCEEDED(device->QueryInterface(IID_PPV_ARGS(&interop)));
}
TextureDescriptor D3D9GpuPair::Descriptor() const noexcept {
 return state_?state_->descriptor:TextureDescriptor{};
}
TransferResult D3D9GpuPair::Create(IDirect3DDevice9* d9,ID3D11Device*,UINT width,UINT height,D3DFORMAT source,DXGI_FORMAT destination,std::uint64_t epoch) noexcept {
 if(!Reset())return TransferResult::Faulted;
 const bool rgba=destination==DXGI_FORMAT_R8G8B8A8_UNORM||destination==DXGI_FORMAT_R8G8B8A8_UNORM_SRGB;
 const bool bgra=destination==DXGI_FORMAT_B8G8R8A8_UNORM||destination==DXGI_FORMAT_B8G8R8A8_UNORM_SRGB;
 if(!d9||!width||!height||width>4096||height>4096||std::uint64_t(width)*height*40>768ULL*1024*1024||!epoch||(!rgba&&!bgra)||source!=D3DFMT_A8R8G8B8){
  error_=E_INVALIDARG;return TransferResult::Invalid;
 }
 try{
  auto next=std::make_unique<State>();auto& s=*next;
  s.d9=d9;s.width=width;s.height=height;s.format=destination;s.epoch=epoch;
  Check(d9->QueryInterface(IID_PPV_ARGS(&s.interop)));
  Check(s.interop->GetD3D12Device(IID_PPV_ARGS(&s.d12)));
  D3D12_COMMAND_QUEUE_DESC queue{};queue.Type=D3D12_COMMAND_LIST_TYPE_DIRECT;
  Check(s.d12->CreateCommandQueue(&queue,IID_PPV_ARGS(&s.queue)));
  Check(s.d12->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT,IID_PPV_ARGS(&s.allocator)));
  Check(s.d12->CreateCommandList(0,D3D12_COMMAND_LIST_TYPE_DIRECT,s.allocator.Get(),nullptr,IID_PPV_ARGS(&s.list)));
  Check(s.list->Close());
  s.CreateSharedSet(epoch);
  state_=std::move(next);
  error_=S_OK;
  return TransferResult::Ok;
 }catch(const Failure& e){error_=e.hr;return TransferResult::Unavailable;}
 catch(...){error_=E_OUTOFMEMORY;return TransferResult::Unavailable;}
}
TransferResult D3D9GpuPair::Publish(const std::array<IDirect3DSurface9*,2>& surfaces,const FrameMetadata& frame,PairTicket& ticket) noexcept {
 ticket={};lastMs_=0;timing_={};
 if(!state_){error_=E_UNEXPECTED;return TransferResult::Unavailable;}
 auto& s=*state_;
 if(s.faulted)return TransferResult::Faulted;
 if(s.pending)return TransferResult::Busy;
 if(!surfaces[0]||!surfaces[1]||surfaces[0]==surfaces[1]||!frame.frameId||frame.frameId<=s.lastFrame||
    !frame.spaceGeneration||!frame.trackingGeneration||frame.predictedNs<=0){
  error_=E_INVALIDARG;return TransferResult::Invalid;
 }
 for(auto* surface:surfaces){
  ComPtr<IDirect3DDevice9> owner;D3DSURFACE_DESC d{};
  error_=surface->GetDevice(&owner);if(FAILED(error_))return TransferResult::Invalid;
  error_=surface->GetDesc(&d);
  if(FAILED(error_)||owner.Get()!=s.d9.Get()||d.Width!=s.width||d.Height!=s.height||d.Format!=D3DFMT_A8R8G8B8||
     d.MultiSampleType!=D3DMULTISAMPLE_NONE||d.Pool!=D3DPOOL_DEFAULT||!(d.Usage&D3DUSAGE_RENDERTARGET)){
   error_=E_INVALIDARG;return TransferResult::Invalid;
  }
 }
 if(FAILED(s.d12->GetDeviceRemovedReason())){error_=DXGI_ERROR_DEVICE_REMOVED;s.faulted=true;return TransferResult::Faulted;}
 // Never reset an allocator still in use. Drop this pair rather than stall the game thread.
 if(s.ready&&s.ready->GetCompletedValue()<s.readyValue)return TransferResult::Busy;

 LARGE_INTEGER start{},stage{};QueryPerformanceCounter(&start);stage=start;
 unsigned checkedOut=0;bool executed=false;
 try{
  if(s.needsRecreate||!Valid(s.descriptor)){
   if(!s.Drain())throw Failure{HRESULT_FROM_WIN32(WAIT_TIMEOUT)};
   if(s.epoch==UINT64_MAX)throw Failure{E_UNEXPECTED};
   s.CreateSharedSet(s.epoch+1);
  }
  Check(s.allocator->Reset());
  Check(s.list->Reset(s.allocator.Get(),nullptr));
  for(auto& source:s.source)source.Reset();
  for(auto& source:s.nativeSource)source.Reset();
  // Wait on GPU for the 64-bit host to finish reading the previous frame's shared eyes.
  if(s.doneValue)Check(s.queue->Wait(s.done.Get(),s.doneValue));
  for(unsigned eye=0;eye<2;++eye){
   s.nativeSource[eye]=surfaces[eye];
   Check(s.interop->UnwrapUnderlyingResource(surfaces[eye],s.queue.Get(),IID_PPV_ARGS(&s.source[eye])));
   ++checkedOut;s.checkedOut[eye]=true;
   const auto d=s.source[eye]->GetDesc();
   if(d.Dimension!=D3D12_RESOURCE_DIMENSION_TEXTURE2D||d.Width!=s.width||d.Height!=s.height||
      d.DepthOrArraySize!=1||d.MipLevels!=1||d.SampleDesc.Count!=1||
      (d.Format!=DXGI_FORMAT_B8G8R8A8_UNORM&&d.Format!=DXGI_FORMAT_B8G8R8A8_TYPELESS))
    throw Failure{E_INVALIDARG};
  }
  for(unsigned eye=0;eye<2;++eye){
   auto src=Barrier(s.source[eye].Get(),D3D12_RESOURCE_STATE_COMMON,D3D12_RESOURCE_STATE_COPY_SOURCE);
   auto dst=Barrier(s.shared[eye].Get(),D3D12_RESOURCE_STATE_COMMON,D3D12_RESOURCE_STATE_COPY_DEST);
   const D3D12_RESOURCE_BARRIER begin[]={src,dst};
   s.list->ResourceBarrier(2,begin);
   s.list->CopyResource(s.shared[eye].Get(),s.source[eye].Get());
   std::swap(src.Transition.StateBefore,src.Transition.StateAfter);
   std::swap(dst.Transition.StateBefore,dst.Transition.StateAfter);
   const D3D12_RESOURCE_BARRIER end[]={src,dst};
   s.list->ResourceBarrier(2,end);
  }
  Check(s.list->Close());
  if(s.serial>=0x7fffffffffffffffULL)throw Failure{E_UNEXPECTED};
  const auto serial=++s.serial;
  ID3D12CommandList* commands=s.list.Get();
  s.queue->ExecuteCommandLists(1,&commands);
  executed=true;s.unsafeSubmission=true;
  Check(s.queue->Signal(s.ready.Get(),serial));
  s.readyValue=serial;s.unsafeSubmission=false;
  UINT64 signal=serial;ID3D12Fence* fence=s.ready.Get();HRESULT returnError=S_OK;
  for(unsigned eye=0;eye<checkedOut;++eye){
   const auto hr=s.interop->ReturnUnderlyingResource(surfaces[eye],1,&signal,&fence);
   if(FAILED(hr))returnError=hr;else s.checkedOut[eye]=false;
  }
  checkedOut=0;Check(returnError);
  timing_.resolveMs=Milliseconds(stage);QueryPerformanceCounter(&stage);
  timing_.publishMs=Milliseconds(stage);
  lastMs_=Milliseconds(start);

  ticket.resourceEpoch=s.descriptor.resourceEpoch;
  ticket.sequence=serial;
  ticket.frameId=frame.frameId;
  ticket.spaceGeneration=frame.spaceGeneration;
  ticket.trackingGeneration=frame.trackingGeneration;
  ticket.predictedNs=frame.predictedNs;
  ticket.session=s.descriptor.session;
  s.pending=true;s.pendingTicket=ticket;s.lastFrame=frame.frameId;
  error_=S_OK;
  return TransferResult::Ok;
 }catch(const Failure& e){error_=e.hr;}
 catch(...){error_=E_OUTOFMEMORY;}
 for(unsigned eye=0;eye<checkedOut;++eye){
  UINT64 value=s.readyValue;ID3D12Fence* fence=s.ready.Get();
  HRESULT returned=E_FAIL;
  if(!executed)returned=s.interop->ReturnUnderlyingResource(surfaces[eye],0,nullptr,nullptr);
  else if(!s.unsafeSubmission)returned=s.interop->ReturnUnderlyingResource(surfaces[eye],1,&value,&fence);
  if(SUCCEEDED(returned))s.checkedOut[eye]=false;
 }
 s.faulted=true;lastMs_=Milliseconds(start);return TransferResult::Faulted;
}
bool D3D9GpuPair::PairConsumed(const PairTicket& ticket,bool consumed) noexcept {
 if(!state_||!state_->pending||std::memcmp(&ticket,&state_->pendingTicket,sizeof(ticket)))return false;
 state_->pending=false;
 if(consumed){
  // The 64-bit host has queued context->Signal(done11, ticket.sequence) + Flush().
  state_->doneValue=ticket.sequence;
 }else{
  // Host rejected or failed before signaling done11; rotate to a clean shared epoch next frame.
  state_->needsRecreate=true;
 }
 return true;
}
}
