#include "RuntimeLaunchProtocol.h"
#include "Ue2Reflection.h"
#include "NativeCamera.h"
#include "NativeEyeBridge.h"
#include "NativeWeaponRig.h"
#include "MumbleLink.h"
#include "kfvr/interaction/ControllerLocomotion.h"
#include <MinHook.h>
#include <d3d9.h>
#include <d3d9on12.h>
#include <wrl/client.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>

namespace {
using namespace kfvr::launch;
using namespace kfvr::native;
using Microsoft::WRL::ComPtr;

// Loader / D3D9On12 bootstrap state
using LoadA=HMODULE(WINAPI*)(LPCSTR);
using LoadW=HMODULE(WINAPI*)(LPCWSTR);
using LoadExW=HMODULE(WINAPI*)(LPCWSTR,HANDLE,DWORD);
LaunchRequest* gRequest=nullptr;
HMODULE gD3d9Runtime=nullptr;
PFN_Direct3DCreate9On12 gCreateOn12=nullptr;
FARPROC gCreateOriginal=nullptr;
LoadA gLoadA=nullptr;LoadW gLoadW=nullptr;LoadExW gLoadExW=nullptr;
struct IatPatch {void** slot=nullptr;void* original=nullptr;void* replacement=nullptr;bool active=false;};
std::array<IatPatch,3> gLoaderPatches{};
SRWLOCK gPatchLock=SRWLOCK_INIT;
LONG gHooksAttempted=0;

// Runtime hooks & UE2 engine handles
using DrawFn=void(__thiscall*)(void*,void*,int,unsigned char*,int*);
using RenderFn=void(__thiscall*)(void*,void*);
using PresentFn=void(__thiscall*)(void*,void*);
using ReadInputFn=void(__thiscall*)(void*,float);
using ProcessEventFn=void(__thiscall*)(void*,void*,void*,void*);
using CallFunctionFn=void(__thiscall*)(void*,void*,void*,void*);
using AuxCtorFn=void(__thiscall*)(void*,int,int,int);
using SimpleCallFn=void(__thiscall*)(void*);

DrawFn gDrawOrig=nullptr;
RenderFn gPlayerRenderOrig=nullptr,gLevelRenderOrig=nullptr;
PresentFn gPresentOrig=nullptr,gD3D9Flush=nullptr;
ReadInputFn gReadInputOrig=nullptr;
ProcessEventFn gProcessEventOrig=nullptr;
CallFunctionFn gCallFunctionOrig=nullptr;
AuxCtorFn gAuxCtor=nullptr;
SimpleCallFn gAuxDtor=nullptr;
std::array<void*,5> gTargetMethods{};

Ue2Reflection gRefl;
ActiveWorld gWorld{};
kfvr::interaction::ControllerLocomotion gLocomotion;
std::atomic<bool> gRenderUnsafe{false};

thread_local unsigned gPlayerDepth=0,gLevelDepth=0;
thread_local bool gPrivateEye=false,gNativeDrawValid=false;
thread_local bool gTickReady=false,gTickOwned=false,gMoveApplied=false,gTurning=false;
thread_local float gSavedAxes[2]{};
thread_local float gTickDelta=0,gQueuedTurn=0;
thread_local int gGenericFireDepth=0;
thread_local std::uint32_t gDepartingLevel=0,gDepartingLevelIdx=0,gDepartingPc=0,gDepartingRig=0;
thread_local ULONGLONG gDepartingUntilTick=0;

bool IsDepartingWorld(std::uint32_t lvl,std::uint32_t lvlIdx,std::uint32_t pc,std::uint32_t rig) noexcept {
    if(!gDepartingLevel)return false;
    if(GetTickCount64()>=gDepartingUntilTick){gDepartingLevel=0;gDepartingLevelIdx=0;gDepartingPc=0;gDepartingRig=0;return false;}
    if(lvl!=gDepartingLevel||lvlIdx!=gDepartingLevelIdx)return false;
    // Allow immediate binding if UE2 recycled the same ULevel address on a same-map reload
    // (e.g. KF-Offices -> KF-Offices) with a brand-new PlayerController / KFVRWeaponRig!
    if(gDepartingPc&&pc&&pc!=gDepartingPc)return false;
    if(gDepartingRig&&rig&&rig!=gDepartingRig)return false;
    return true;
}

void BeginLevelTravelCleanup(const char* why) noexcept {
    char buf[160]{};
    std::snprintf(buf,sizeof(buf),"BeginLevelTravelCleanup(%s): valid=%d pc=0x%X lvl=0x%X(%u) rig=0x%X(%u)",
        why?why:"?",int(gWorld.valid),gWorld.controller,gWorld.level,gWorld.levelIndex,gWorld.rig,gWorld.rigIndex);
    BridgeLogLine(buf);
    if(gWorld.valid&&gWorld.level){
        gDepartingLevel=gWorld.level;
        gDepartingLevelIdx=gWorld.levelIndex;
        gDepartingPc=gWorld.controller;
        gDepartingRig=gWorld.rig;
        gDepartingUntilTick=GetTickCount64()+250;
    }
    gWorld={};
    gRefl.OnLevelTravel();
    EyeBridgeOnLevelTravel();
    ResetWeaponRigState();
    gTickReady=false;gMoveApplied=false;gQueuedTurn=0.f;gGenericFireDepth=0;
}

bool SafeRead(std::uint32_t at,void* data,std::size_t bytes) noexcept {
    SIZE_T got=0;return at>=0x10000u&&bytes<=4096u&&ReadProcessMemory(GetCurrentProcess(),reinterpret_cast<const void*>(at),data,bytes,&got)&&got==bytes;
}
std::uint32_t SafeU32(std::uint32_t at) noexcept {std::uint32_t v=0;SafeRead(at,&v,4);return v;}

// Prevents stock KF1/ROPlayer horizontal & vertical recoil kick (SetRecoil / RecoilHandler /
// RecoilRotator / HandleRecoil / ShakeView) from rotating PC.Rotation and yanking the VR view.
void ClearControllerRecoil(const ReflectedOffsets& o,std::uint32_t controller) noexcept {
    if(controller<0x10000u)return;
    constexpr kfvr::ue2::Rotator kZeroRot{0,0,0};
    constexpr float kZeroF=0.f;
    if(o.kfPcRecoilRotator)*reinterpret_cast<kfvr::ue2::Rotator*>(controller+o.kfPcRecoilRotator)=kZeroRot;
    if(o.kfPcRecoilSpeed)*reinterpret_cast<float*>(controller+o.kfPcRecoilSpeed)=kZeroF;
    if(o.roPcRecoilRotator)*reinterpret_cast<kfvr::ue2::Rotator*>(controller+o.roPcRecoilRotator)=kZeroRot;
    if(o.roPcAppliedRecoil)*reinterpret_cast<kfvr::ue2::Rotator*>(controller+o.roPcAppliedRecoil)=kZeroRot;
    if(o.roPcRecoilRate)*reinterpret_cast<float*>(controller+o.roPcRecoilRate)=kZeroF;
    if(o.roPcRecoilSpeed)*reinterpret_cast<float*>(controller+o.roPcRecoilSpeed)=kZeroF;
}

struct ScopedVrCameraLock {
    const ReflectedOffsets& o;
    std::uint32_t controller=0;
    kfvr::ue2::Rotator savedRot{};
    float savedTurn=0.f,savedLookUp=0.f;
    bool active=false;

    ScopedVrCameraLock(const ReflectedOffsets& offsets,const ActiveWorld& world) noexcept : o(offsets) {
        if(!world.valid||world.controller<0x10000u||!o.actorRotation)return;
        controller=world.controller;
        if(SafeRead(controller+o.actorRotation,&savedRot,sizeof(savedRot))){
            savedTurn=*reinterpret_cast<const float*>(controller+o.pcInput[6]);
            savedLookUp=*reinterpret_cast<const float*>(controller+o.pcInput[9]);
            active=true;
        }
    }
    ~ScopedVrCameraLock() noexcept {
        if(!active||!gRefl.IsWorldAlive(gWorld)||gWorld.controller!=controller)return;
        *reinterpret_cast<kfvr::ue2::Rotator*>(controller+o.actorRotation)=savedRot;
        if(std::isfinite(savedTurn))*reinterpret_cast<float*>(controller+o.pcInput[6])=savedTurn;
        if(std::isfinite(savedLookUp))*reinterpret_cast<float*>(controller+o.pcInput[9])=savedLookUp;
        ClearControllerRecoil(o,controller);
    }
};

void Fail(Error error) noexcept {
    if(gRequest){InterlockedCompareExchange(&gRequest->error,error,None);InterlockedExchange(&gRequest->stage,Failed);}
}

bool ExchangeIat(IatPatch& patch,void** slot,void* expected,void* replacement) noexcept {
    DWORD protection=0;if(!VirtualProtect(slot,sizeof(void*),PAGE_READWRITE,&protection))return false;
    const bool exchanged=InterlockedCompareExchangePointer(slot,replacement,expected)==expected;
    DWORD discarded=0;const bool restored=VirtualProtect(slot,sizeof(void*),protection,&discarded)!=0;
    if(exchanged)patch={slot,expected,replacement,true};
    return exchanged&&restored;
}

void UndoLoaders() noexcept {
    for(auto& patch:gLoaderPatches)if(patch.active){
        DWORD protection=0;if(VirtualProtect(patch.slot,sizeof(void*),PAGE_READWRITE,&protection)){
            InterlockedCompareExchangePointer(patch.slot,patch.original,patch.replacement);
            DWORD discarded=0;VirtualProtect(patch.slot,sizeof(void*),protection,&discarded);patch.active=false;
        }
    }
}

bool RelocatedCode(HMODULE module,DWORD rva,const BYTE* expected,SIZE_T size,unsigned relocation,DWORD preferred) noexcept {
    std::array<BYTE,16> wanted{},actual{};if(size>wanted.size())return false;
    std::memcpy(wanted.data(),expected,size);DWORD value=0;std::memcpy(&value,wanted.data()+relocation,4);
    value+=DWORD(reinterpret_cast<std::uintptr_t>(module))-preferred;std::memcpy(wanted.data()+relocation,&value,4);
    return ReadLocal(reinterpret_cast<BYTE*>(module)+rva,actual.data(),size)&&!std::memcmp(actual.data(),wanted.data(),size);
}

// ---------- Stereo Eye Rendering ----------
float gVignetteMotion=0.f;
float gVignetteAlpha=0.f;

void DrawComfortVignette(IDirect3DDevice9* device,unsigned width,unsigned height,float alpha) noexcept {
    if(!device||!width||!height||alpha<=0.01f)return;
    ComPtr<IDirect3DStateBlock9> saved;
    if(FAILED(device->CreateStateBlock(D3DSBT_ALL,&saved))||!saved||FAILED(saved->Capture()))return;
    // DrawPrimitiveUP nulls stream 0 and indices; explicitly preserve them for D3D9Drv's deferred state cache on D3D9On12.
    ComPtr<IDirect3DVertexBuffer9> savedVb;UINT savedOffset=0,savedStride=0;
    const bool hasVb=SUCCEEDED(device->GetStreamSource(0,&savedVb,&savedOffset,&savedStride));
    ComPtr<IDirect3DIndexBuffer9> savedIb;
    const bool hasIb=SUCCEEDED(device->GetIndices(&savedIb));

    struct VignetteVert { float x,y,z,rhw; DWORD color; };
    constexpr int kSegs=32;
    VignetteVert ring[(kSegs+1)*2]{};
    const float cx=width*0.5f,cy=height*0.5f;
    const float outerR=std::hypot(cx,cy)*1.05f;
    const float innerFrac=std::clamp(0.76f-alpha*0.36f,0.34f,0.78f);
    const float innerRx=cx*innerFrac,innerRy=cy*innerFrac;
    const DWORD edgeAlpha=DWORD(std::clamp(alpha*235.f,0.f,240.f))<<24;

    for(int i=0;i<=kSegs;++i){
        const float a=(float(i)/float(kSegs))*6.283185307f;
        const float ca=std::cos(a),sa=std::sin(a);
        ring[i*2+0]={cx+ca*innerRx,cy+sa*innerRy,0.f,1.f,0x00000000u};
        ring[i*2+1]={cx+ca*outerR,cy+sa*outerR,0.f,1.f,edgeAlpha};
    }

    device->SetVertexShader(nullptr);
    device->SetPixelShader(nullptr);
    device->SetTexture(0,nullptr);
    device->SetFVF(D3DFVF_XYZRHW|D3DFVF_DIFFUSE);
    device->SetRenderState(D3DRS_ZENABLE,D3DZB_FALSE);
    device->SetRenderState(D3DRS_ZWRITEENABLE,FALSE);
    device->SetRenderState(D3DRS_CULLMODE,D3DCULL_NONE);
    device->SetRenderState(D3DRS_FILLMODE,D3DFILL_SOLID);
    device->SetRenderState(D3DRS_LIGHTING,FALSE);
    device->SetRenderState(D3DRS_SPECULARENABLE,FALSE);
    device->SetRenderState(D3DRS_FOGENABLE,FALSE);
    device->SetRenderState(D3DRS_STENCILENABLE,FALSE);
    device->SetRenderState(D3DRS_SCISSORTESTENABLE,FALSE);
    device->SetRenderState(D3DRS_CLIPPLANEENABLE,0);
    device->SetRenderState(D3DRS_COLORWRITEENABLE,0x0000000Fu);
    device->SetRenderState(D3DRS_DEPTHBIAS,0);
    device->SetRenderState(D3DRS_SLOPESCALEDEPTHBIAS,0);
    device->SetRenderState(D3DRS_ALPHATESTENABLE,FALSE);
    device->SetRenderState(D3DRS_ALPHABLENDENABLE,TRUE);
    device->SetRenderState(D3DRS_SEPARATEALPHABLENDENABLE,FALSE);
    device->SetRenderState(D3DRS_SRCBLEND,D3DBLEND_SRCALPHA);
    device->SetRenderState(D3DRS_DESTBLEND,D3DBLEND_INVSRCALPHA);
    device->SetTextureStageState(0,D3DTSS_COLOROP,D3DTOP_SELECTARG1);
    device->SetTextureStageState(0,D3DTSS_COLORARG1,D3DTA_DIFFUSE);
    device->SetTextureStageState(0,D3DTSS_ALPHAOP,D3DTOP_SELECTARG1);
    device->SetTextureStageState(0,D3DTSS_ALPHAARG1,D3DTA_DIFFUSE);
    device->SetTextureStageState(0,D3DTSS_RESULTARG,D3DTA_CURRENT);
    device->SetTextureStageState(0,D3DTSS_TEXCOORDINDEX,0);
    device->SetTextureStageState(0,D3DTSS_TEXTURETRANSFORMFLAGS,D3DTTFF_DISABLE);
    device->SetTextureStageState(1,D3DTSS_COLOROP,D3DTOP_DISABLE);
    device->SetTextureStageState(1,D3DTSS_ALPHAOP,D3DTOP_DISABLE);
    device->DrawPrimitiveUP(D3DPT_TRIANGLESTRIP,kSegs*2,ring,sizeof(VignetteVert));
    saved->Apply();
    if(hasVb)device->SetStreamSource(0,savedVb.Get(),savedOffset,savedStride);
    if(hasIb)device->SetIndices(savedIb.Get());
}

bool SameComSurface(IDirect3DSurface9* a,IDirect3DSurface9* b) noexcept {
    if(a==b)return true;
    if(!a||!b)return false;
    ComPtr<IUnknown> ua,ub;
    return SUCCEEDED(a->QueryInterface(IID_PPV_ARGS(&ua)))&&SUCCEEDED(b->QueryInterface(IID_PPV_ARGS(&ub)))&&ua.Get()==ub.Get();
}

bool SameViewport(const D3DVIEWPORT9& a,const D3DVIEWPORT9& b) noexcept {
    return a.X==b.X&&a.Y==b.Y&&a.Width==b.Width&&a.Height==b.Height&&
           std::fabs(a.MinZ-b.MinZ)<=1e-5f&&std::fabs(a.MaxZ-b.MaxZ)<=1e-5f;
}

// Persistent stereo FAuxRenderTarget cache: constructing/destroying FAuxRenderTarget on the
// stack every eye every frame allocates a new GNextCacheID and calls GRenDev->FlushResource()
// 180 times/sec (~14.4 GB/sec of CreateTexture/CreateDepthStencilSurface churn on D3D9On12 at
// Quest 3 res!), tanking FPS and fragmenting/exhausting 32-bit VA (CreateTexture 8007000E OOM).
struct PersistentAuxTargets {
    alignas(16) std::array<unsigned char,64> storage[2]{};
    bool constructed[2]{false,false};
    unsigned width=0,height=0;
    IDirect3DDevice9* device=nullptr;
    DWORD ownerThread=0;

    void Reset() noexcept {
        const DWORD tid=GetCurrentThreadId();
        for(unsigned i=0;i<2;++i){
            if(constructed[i]&&gAuxDtor&&tid==ownerThread)gAuxDtor(storage[i].data());
            constructed[i]=false;
            storage[i].fill(0xcd);
        }
        width=0;height=0;device=nullptr;ownerThread=0;
    }

    bool Ensure(IDirect3DDevice9* dev,unsigned w,unsigned h) {
        if(!dev||!w||!h||!gAuxCtor||!gAuxDtor)return false;
        const DWORD tid=GetCurrentThreadId();
        if(device!=dev||width!=w||height!=h||!constructed[0]||!constructed[1]||ownerThread!=tid){
            Reset();
            device=dev;width=w;height=h;ownerThread=tid;
            for(unsigned i=0;i<2;++i){
                storage[i].fill(0xcd);
                gAuxCtor(storage[i].data(),int(w),int(h),5);
                constructed[i]=true;
            }
            char buf[160]{};
            std::snprintf(buf,sizeof(buf),"PersistentAuxTargets OK: cached 2 reusable stereo FAuxRenderTarget surfaces (%ux%u).",w,h);
            BridgeLogLine(buf);
        }
        return constructed[0]&&constructed[1];
    }

    bool SentinelIntact(unsigned eye) const noexcept {
        if(eye>=2)return false;
        for(unsigned i=28;i<storage[eye].size();++i)if(storage[eye][i]!=0xcd)return false;
        return true;
    }
};
PersistentAuxTargets gAuxTargets;
void ResetPersistentAuxTargets() noexcept { gAuxTargets.Reset(); }

EyeRenderResult RenderBridgePair(void* scene,void* ri,const kfvr::runtime::PresentationRequirements& requirements,
    const kfvr::runtime::TrackingFrame& tracking,NativeSurfaces& surfaces){
    const float units=gRequest?gRequest->unitsPerMetre:50.f;
    const auto& liveCfg=CurrentLiveSettings();
    const float extraEyeHeightUU=liveCfg.valid?(liveCfg.heightOffsetMetres*units):0.f;
    const float vigTarget=(liveCfg.valid&&liveCfg.vignetteLevel>0)?(gVignetteMotion*(liveCfg.vignetteLevel==1?0.58f:0.92f)):0.f;
    gVignetteAlpha+=(vigTarget-gVignetteAlpha)*0.18f;
    if(!tracking.headValid||!tracking.focused||(!ReadTrackedBody(gRefl,gWorld,extraEyeHeightUU)&&!ReadLeveledFallbackCamera(gRefl,gWorld,scene)))return EyeRenderResult::FailedRestored;
    CaptureWeaponAnchor(tracking);

    const auto address=reinterpret_cast<std::uint32_t>(ri);
    const auto renderer=SafeU32(address+4u);
    auto* device=reinterpret_cast<IDirect3DDevice9*>(SafeU32(renderer+0x495cu));
    const auto stack=SafeU32(address+0x59870u);
    ComPtr<IDirect3DSurface9> original,depth;D3DVIEWPORT9 viewport{};
    if(!device||stack>240u||
       FAILED(device->GetRenderTarget(0,&original))||FAILED(device->GetDepthStencilSurface(&depth))||
       FAILED(device->GetViewport(&viewport))||!viewport.Width||!viewport.Height)
        return EyeRenderResult::FailedRestored;

    if(!gAuxTargets.Ensure(device,requirements.width,requirements.height))
        return EyeRenderResult::FailedRestored;

    const auto push=reinterpret_cast<SimpleCallFn>(gTargetMethods[0]);
    const auto pop=reinterpret_cast<SimpleCallFn>(gTargetMethods[1]);
    const auto bind=reinterpret_cast<int(__thiscall*)(void*,void*)>(gTargetMethods[2]);
    const auto setViewport=reinterpret_cast<void(__thiscall*)(void*,int,int,int,int)>(gTargetMethods[3]);
    const auto clear=reinterpret_cast<void(__thiscall*)(void*,int,unsigned,int,float,int,unsigned)>(gTargetMethods[4]);

    static bool sLoggedAutoHeal=false;
    static ULONGLONG sLastSkipLogTick=0;
    bool okay=true,stackSafe=true,d3dRestored=true,auxResetNeeded=false;
    unsigned failEye=0;
    bool lastBindOk=true,lastCamOk=true,lastSurfOk=true;
    bool lastAuxOk=true,lastStackOk=true,lastRtOk=true,lastDepthOk=true,lastVpOk=true;
    std::uint32_t lastStackAfter=stack;
    D3DVIEWPORT9 lastRestoredViewport{};
    D3DSURFACE_DESC lastSurfDesc{};
    CameraRenderDiag lastCamDiag{};

    StereoEyePairScope eyePairScope(gWorld);
    for(unsigned eye=0;eye<2&&okay&&stackSafe&&d3dRestored;++eye){
        failEye=eye;
        if(eye==1)eyePairScope.PrepareSecondEye();
        void* auxPtr=gAuxTargets.storage[eye].data();
        push(ri);
        lastBindOk=bind(ri,auxPtr)!=0;
        lastCamOk=false;lastSurfOk=false;lastCamDiag={};lastSurfDesc={};
        if(!lastBindOk){
            okay=false;
            auxResetNeeded=true;
        }else{
            setViewport(ri,0,0,int(requirements.width),int(requirements.height));
            clear(ri,1,0xff000000,1,1.f,1,0);
            const bool prevEye=gPrivateEye;gPrivateEye=true;
            try{
                lastCamOk=RenderTrackedCamera(gRefl,gWorld,scene,auxPtr,ri,tracking,eye,requirements.width,requirements.height,units,extraEyeHeightUU,&lastCamDiag);
            }catch(...){
                gPrivateEye=prevEye;
                pop(ri);
                device->SetRenderTarget(0,original.Get());
                device->SetDepthStencilSurface(depth.Get());
                device->SetViewport(&viewport);
                gAuxTargets.Reset();
                throw;
            }
            gPrivateEye=prevEye;
            if(lastCamDiag.stackCorrupted)stackSafe=false;
            okay=lastCamOk;
            if(okay&&gVignetteAlpha>0.015f)DrawComfortVignette(device,requirements.width,requirements.height,gVignetteAlpha);
            if(okay)okay=SUCCEEDED(device->GetRenderTarget(0,&surfaces[eye]));
            if(okay){
                okay=SUCCEEDED(surfaces[eye]->GetDesc(&lastSurfDesc))&&lastSurfDesc.Width==requirements.width&&lastSurfDesc.Height==requirements.height&&
                     lastSurfDesc.MultiSampleType==D3DMULTISAMPLE_NONE&&lastSurfDesc.Format==D3DFMT_A8R8G8B8&&!SameComSurface(surfaces[eye].Get(),original.Get());
            }
            lastSurfOk=okay;
            if(!lastSurfOk)auxResetNeeded=true;
        }
        pop(ri);

        lastAuxOk=gAuxTargets.SentinelIntact(eye);
        lastStackAfter=SafeU32(address+0x59870u);
        lastStackOk=(lastStackAfter==stack);
        if(!lastAuxOk||!lastStackOk)stackSafe=false;

        ComPtr<IDirect3DSurface9> restored,restoredDepth;
        D3DVIEWPORT9 restoredViewport{};
        lastRtOk=SUCCEEDED(device->GetRenderTarget(0,&restored))&&SameComSurface(restored.Get(),original.Get());
        lastDepthOk=SUCCEEDED(device->GetDepthStencilSurface(&restoredDepth))&&SameComSurface(restoredDepth.Get(),depth.Get());
        lastVpOk=SUCCEEDED(device->GetViewport(&restoredViewport))&&SameViewport(viewport,restoredViewport);
        lastRestoredViewport=restoredViewport;

        // Self-heal D3D9 RT/depth/viewport if D3D9Drv::PopState left MinZ/MaxZ or an overlay/PostFX
        // state slightly out of sync with the pre-pair D3D9 device state!
        if(!lastRtOk||!lastDepthOk||!lastVpOk){
            if(!sLoggedAutoHeal){
                sLoggedAutoHeal=true;
                char warnBuf[384]{};
                std::snprintf(warnBuf,sizeof(warnBuf),
                    "RenderBridgePair WARN: pop(ri) D3D9 mismatch eye=%u rtOk=%d depthOk=%d vpOk=%d "
                    "origVP=(%lu,%lu,%lu,%lu %.3f..%.3f) restVP=(%lu,%lu,%lu,%lu %.3f..%.3f) — explicitly restoring.",
                    eye,int(lastRtOk),int(lastDepthOk),int(lastVpOk),
                    static_cast<unsigned long>(viewport.X),static_cast<unsigned long>(viewport.Y),
                    static_cast<unsigned long>(viewport.Width),static_cast<unsigned long>(viewport.Height),
                    viewport.MinZ,viewport.MaxZ,
                    static_cast<unsigned long>(restoredViewport.X),static_cast<unsigned long>(restoredViewport.Y),
                    static_cast<unsigned long>(restoredViewport.Width),static_cast<unsigned long>(restoredViewport.Height),
                    restoredViewport.MinZ,restoredViewport.MaxZ);
                BridgeLogLine(warnBuf);
            }
            if(!lastRtOk)device->SetRenderTarget(0,original.Get());
            if(!lastDepthOk)device->SetDepthStencilSurface(depth.Get());
            if(!lastVpOk)device->SetViewport(&viewport);

            restored.Reset();restoredDepth.Reset();restoredViewport={};
            lastRtOk=SUCCEEDED(device->GetRenderTarget(0,&restored))&&SameComSurface(restored.Get(),original.Get());
            lastDepthOk=SUCCEEDED(device->GetDepthStencilSurface(&restoredDepth))&&SameComSurface(restoredDepth.Get(),depth.Get());
            lastVpOk=SUCCEEDED(device->GetViewport(&restoredViewport))&&SameViewport(viewport,restoredViewport);
            lastRestoredViewport=restoredViewport;
            if(!lastRtOk||!lastDepthOk||!lastVpOk)d3dRestored=false;
        }
    }
    if(auxResetNeeded)gAuxTargets.Reset();
    if(!stackSafe||!d3dRestored){
        char errBuf[512]{};
        std::snprintf(errBuf,sizeof(errBuf),
            "RenderBridgePair FAIL: eye=%u stackSafe=%d(aux=%d riStack=%u->%u camStack=%d) d3dRestored=%d(rt=%d depth=%d vp=%d) "
            "bind=%d cam=%d(%s) origVP=(%lu,%lu,%lu,%lu %.3f..%.3f) restVP=(%lu,%lu,%lu,%lu %.3f..%.3f); disabling stereo bridge.",
            failEye,int(stackSafe),int(lastAuxOk),stack,lastStackAfter,int(!lastCamDiag.stackCorrupted),
            int(d3dRestored),int(lastRtOk),int(lastDepthOk),int(lastVpOk),
            int(lastBindOk),int(lastCamOk),lastCamDiag.reason,
            static_cast<unsigned long>(viewport.X),static_cast<unsigned long>(viewport.Y),
            static_cast<unsigned long>(viewport.Width),static_cast<unsigned long>(viewport.Height),
            viewport.MinZ,viewport.MaxZ,
            static_cast<unsigned long>(lastRestoredViewport.X),static_cast<unsigned long>(lastRestoredViewport.Y),
            static_cast<unsigned long>(lastRestoredViewport.Width),static_cast<unsigned long>(lastRestoredViewport.Height),
            lastRestoredViewport.MinZ,lastRestoredViewport.MaxZ);
        BridgeLogLine(errBuf);
        return EyeRenderResult::FailedUnsafe;
    }
    if(!okay){
        const auto now=GetTickCount64();
        if(now-sLastSkipLogTick>=4000){
            sLastSkipLogTick=now;
            char skipBuf[512]{};
            std::snprintf(skipBuf,sizeof(skipBuf),
                "RenderBridgePair SKIP: eye=%u bind=%d cam=%d(%s m22=%.4f m32=%.4f diff=0x%X:%08X->%08X) "
                "surf=%d(%ux%u fmt=%u msaa=%u req=%ux%u) — D3D9 restored cleanly, retrying next frame.",
                failEye,int(lastBindOk),int(lastCamOk),lastCamDiag.reason,lastCamDiag.m22,lastCamDiag.m32,
                lastCamDiag.diffOffset,lastCamDiag.diffBefore,lastCamDiag.diffAfter,
                int(lastSurfOk),unsigned(lastSurfDesc.Width),unsigned(lastSurfDesc.Height),
                unsigned(lastSurfDesc.Format),unsigned(lastSurfDesc.MultiSampleType),
                requirements.width,requirements.height);
            BridgeLogLine(skipBuf);
        }
        return EyeRenderResult::FailedRestored;
    }
    return surfaces[0]&&surfaces[1]&&!SameComSurface(surfaces[0].Get(),surfaces[1].Get())?EyeRenderResult::Complete:EyeRenderResult::FailedRestored;
}

EyeBridgeResult BridgeLevel(void* scene,void* ri,bool replaceDesktop) {
    const auto address=reinterpret_cast<std::uint32_t>(ri);
    const auto table=SafeU32(address);
    for(unsigned slot=0;slot<5;++slot)if(SafeU32(table+slot*4u)!=reinterpret_cast<std::uint32_t>(gTargetMethods[slot]))return EyeBridgeResult::NoPair;
    auto* device=reinterpret_cast<IDirect3DDevice9*>(SafeU32(SafeU32(address+4u)+0x495cu));
    if(!device)return EyeBridgeResult::NoPair;
    return EyeBridgeLevel(scene,ri,device,RenderBridgePair,replaceDesktop);
}

// ---------- Engine Hooks (Zero per-call ReadProcessMemory telemetry bloat) ----------
void __fastcall DrawHook(void* self,void*,void* viewport,int blit,unsigned char* hit,int* size){
    const bool prevValid=gNativeDrawValid;
    const std::uint32_t prevLvl=gWorld.valid?gWorld.level:0;
    const std::uint32_t prevLvlIdx=gWorld.valid?gWorld.levelIndex:0;
    const std::uint32_t prevPc=gWorld.valid?gWorld.controller:0;
    const std::uint32_t prevPcIdx=gWorld.valid?gWorld.controllerIndex:0;
    gNativeDrawValid=false;
    if(gRefl.RefreshWorld(gWorld,true)&&gWorld.valid){
        if(IsDepartingWorld(gWorld.level,gWorld.levelIndex,gWorld.controller,gWorld.rig)){
            gWorld={};
            ResetWeaponRigState();
        }else{
            if(gDepartingLevel){
                gDepartingLevel=0;gDepartingLevelIdx=0;gDepartingPc=0;gDepartingRig=0;
            }
            if((prevLvl&&(gWorld.level!=prevLvl||gWorld.levelIndex!=prevLvlIdx))||
               (prevPc&&(gWorld.controller!=prevPc||gWorld.controllerIndex!=prevPcIdx))){
                EyeBridgeOnLevelTravel();
                ResetWeaponRigState();
            }
            if(reinterpret_cast<std::uint32_t>(viewport)==gWorld.viewport&&gRefl.IsClientOrStandalone(gWorld)){
                gNativeDrawValid=true;
            }
        }
    }else if(!gWorld.valid){
        ResetWeaponRigState();
    }
    gDrawOrig(self,viewport,blit,hit,size);
    gNativeDrawValid=prevValid;
}

void __fastcall PlayerRenderHook(void* self,void*,void* ri){
    ++gPlayerDepth;
    gPlayerRenderOrig(self,ri);
    --gPlayerDepth;
}

void __fastcall LevelRenderHook(void* self,void*,void* ri){
    const bool root=gNativeDrawValid&&gPlayerDepth&&!gLevelDepth&&!gPrivateEye;
    if(gRenderUnsafe.load(std::memory_order_relaxed)){
        ++gLevelDepth;gLevelRenderOrig(self,ri);--gLevelDepth;return;
    }

    const bool skipDesktop=(gRequest&&gRequest->mirrorDesktop!=0);
    bool attempted=false;
    if(root&&skipDesktop&&EyeBridgeSkipDesktopRender()){
        attempted=true;
        const auto outcome=BridgeLevel(self,ri,true);
        if(outcome==EyeBridgeResult::FailedUnsafe){gRenderUnsafe=true;return;}
        if(outcome==EyeBridgeResult::DesktopReplaced)return;
    }
    ++gLevelDepth;
    gLevelRenderOrig(self,ri);
    --gLevelDepth;
    if(root&&!attempted){
        if(BridgeLevel(self,ri,false)==EyeBridgeResult::FailedUnsafe)gRenderUnsafe=true;
    }
}

void __fastcall PresentHook(void* self,void*,void* viewport){
    const bool worldValid=gWorld.valid&&reinterpret_cast<std::uint32_t>(viewport)==gWorld.viewport&&gRefl.IsClientOrStandalone(gWorld);
    EyeBridgePresent(worldValid,true);
    if(EyeBridgeStateUnsafe())gRenderUnsafe=true;

    bool presentedDirect=false;
    if(worldValid&&viewport&&EyeBridgeDesktopReady()){
        using GetWindowFn=void*(__thiscall*)(void*);
        const auto vtable=SafeU32(reinterpret_cast<std::uint32_t>(viewport));
        const auto getWinAddr=vtable?SafeU32(vtable+0xb8u):0u;
        void* hwnd=getWinAddr?reinterpret_cast<GetWindowFn>(getWinAddr)(viewport):nullptr;
        const int vpW=static_cast<int>(SafeU32(reinterpret_cast<std::uint32_t>(viewport)+0x94u));
        const int vpH=static_cast<int>(SafeU32(reinterpret_cast<std::uint32_t>(viewport)+0x98u));
        presentedDirect=EyeBridgeDirectPresent(hwnd,vpW,vpH);
    }
    if(!presentedDirect)gPresentOrig(self,viewport);

    EyeBridgePresent(worldValid,false);
    if(EyeBridgeStateUnsafe())gRenderUnsafe=true;

    // Safe post-Present UD3D9RenderDevice::Flush: runs strictly OUTSIDE BeginScene/EndScene and
    // RenderLevel so cached old-level & Hub Trader D3D9 textures/VBs are freed cleanly without
    // invalidating any in-flight vertex buffer lock, reclaiming hundreds of MB of 32-bit VA!
    if(gD3D9Flush&&self&&viewport&&!gPrivateEye&&!gLevelDepth&&ConsumePendingSafeD3D9Flush()){
        gAuxTargets.Reset();
        gD3D9Flush(self,viewport);
    }
}

void __fastcall ReadInputHook(void* self,void*,float dt){
    const bool local=gWorld.valid&&reinterpret_cast<std::uint32_t>(self)==gWorld.viewport;
    if(local)gTickReady=false;
    gReadInputOrig(self,dt);
    if(local&&gRefl.IsClientOrStandalone(gWorld))gTickReady=std::isfinite(dt)&&dt>0.f&&dt<=0.25f;
}

void __fastcall ProcessEventHook(void* self,void*,void* function,void* params,void* result){
    const auto& o=gRefl.Offsets();
    if(!o.coreReady){gProcessEventOrig(self,function,params,result);return;}
    const auto selfAddr=reinterpret_cast<std::uint32_t>(self);
    const auto fnName=*reinterpret_cast<const std::uint32_t*>(reinterpret_cast<std::uint32_t>(function)+0x24u);

    // 0. Level-transition / actor-destruction guard: immediately clear cached world & weapon
    // pointers during ClientTravel / LoadMap / CollectGarbage so no hook ever touches freed
    // or recycled UE2 UObjects during map transitions (e.g. Safe Room -> KF-WestLondon).
    if(gWorld.valid&&o.fnDestroyed&&fnName==o.fnDestroyed&&
       (selfAddr==gWorld.rig||selfAddr==gWorld.controller||selfAddr==gWorld.level)){
        if(selfAddr==gWorld.rig){
            gWorld.rig=0;gWorld.rigIndex=0;gWorld.rigClass=0;
        }else{
            gWorld={};
            EyeBridgeOnLevelTravel();
        }
        ResetWeaponRigState();
        gTickReady=false;gTickOwned=false;gMoveApplied=false;gQueuedTurn=0.f;gGenericFireDepth=0;
        gProcessEventOrig(self,function,params,result);
        return;
    }
    if(gWorld.valid&&
       ((o.fnClientTravel&&fnName==o.fnClientTravel&&selfAddr==gWorld.controller)||
        (o.fnServerTravel&&fnName==o.fnServerTravel&&selfAddr==gWorld.level))){
        BeginLevelTravelCleanup("PE_travel");
        gProcessEventOrig(self,function,params,result);
        return;
    }

    // 1. KFVRWeaponRig.Tick: auto-bind new rig (and re-anchor PC/Level across same-map ClientTravel),
    // push controller tracking + read haptics, then cache generic 6DoF aim.
    if(o.fnRigTick&&fnName==o.fnRigTick){
        const bool needBind=!gWorld.valid||!gWorld.rig||!gRefl.IsWorldAlive(gWorld);
        if(needBind||gWorld.rig!=selfAddr){
            const std::uint32_t prevLvl=gWorld.valid?gWorld.level:0;
            const std::uint32_t prevLvlIdx=gWorld.valid?gWorld.levelIndex:0;
            ActiveWorld nextWorld{};
            const bool bound=gRefl.TryBindRig(nextWorld,selfAddr,needBind);
            if(bound&&!IsDepartingWorld(nextWorld.level,nextWorld.levelIndex,nextWorld.controller,nextWorld.rig)){
                if(gDepartingLevel){
                    gDepartingLevel=0;gDepartingLevelIdx=0;gDepartingPc=0;gDepartingRig=0;
                }
                if(prevLvl&&(nextWorld.level!=prevLvl||nextWorld.levelIndex!=prevLvlIdx)){
                    EyeBridgeOnLevelTravel();
                    ResetWeaponRigState();
                }
                gWorld=nextWorld;
                char buf[192]{};
                std::snprintf(buf,sizeof(buf),"RigTick BOUND: rig=0x%X(%u) pc=0x%X(%u) lvl=0x%X(%u) vp=0x%X clsId=%u",
                    gWorld.rig,gWorld.rigIndex,gWorld.controller,gWorld.controllerIndex,gWorld.level,gWorld.levelIndex,gWorld.viewport,gRefl.Offsets().clsKFVRWeaponRig);
                BridgeLogLine(buf);
            }
        }
        if(gWorld.valid&&gWorld.rig&&selfAddr==gWorld.rig){
            const bool weaponsOn=!gRequest||gRequest->enableWeapons!=0;
            if(weaponsOn&&gRefl.IsWorldAlive(gWorld)){
                UpdateWeaponRig(gRefl,gWorld,gRequest?gRequest->unitsPerMetre:50.f,gRefl.IsClientOrStandalone(gWorld));
            }
            gProcessEventOrig(self,function,params,result);
            if(weaponsOn&&gRefl.IsWorldAlive(gWorld))RefreshGenericAim(gRefl,gWorld);
            return;
        }
    }

    // 2. Live 6DoF VR HMD pose for PlayerCalcView -> feeds ALAudio (UALAudioSubsystem::Update)
    // with the player's true headset position and full 360-degree head rotation so 3D spatial
    // audio left/right ear panning always matches where your head is actually facing!
    if(gNativeDrawValid&&gWorld.valid&&selfAddr==gWorld.controller&&o.fnPlayerCalcView&&fnName==o.fnPlayerCalcView&&params){
        gProcessEventOrig(self,function,params,result);
        std::uint32_t pawn=0;
        kfvr::math::Vec3 headPos{};
        kfvr::ue2::Rotator headRot{};
        if(gRefl.IsLivingLocalPawn(gWorld,pawn)&&
           *reinterpret_cast<const std::uint32_t*>(params)==pawn&&
           SolveCurrentHeadWorldPose(gRefl,gWorld,gRequest?gRequest->unitsPerMetre:50.f,headPos,headRot)){
            auto* outBytes=reinterpret_cast<unsigned char*>(params);
            *reinterpret_cast<kfvr::math::Vec3*>(outBytes+4u)=headPos;
            *reinterpret_cast<kfvr::ue2::Rotator*>(outBytes+16u)=headRot;
            UpdateMumbleLinkPose(headPos,headRot,gRequest?gRequest->unitsPerMetre:50.f);
        }
        return;
    }

    // 3. Stock-weapon RenderOverlays suppression & ClientStopFire hold (works on ALL ~96 KF1 weapons!).
    // Always filter by cheap integer/pointer comparisons FIRST before calling IsWorldAlive (which uses ReadProcessMemory).
    const auto& aim=CurrentGenericAim();
    if(gWorld.valid&&gWorld.rig&&fnName==o.fnRenderOverlays){
        if(aim.active&&selfAddr==aim.weapon){
            if(gRefl.IsWorldAlive(gWorld))return;
            ResetWeaponRigState();
        }else if(o.pawnWeapon){
            std::uint32_t pawn=0;
            if(gRefl.IsLivingLocalPawn(gWorld,pawn)&&selfAddr==SafeU32(pawn+o.pawnWeapon))return;
        }
    }
    if(aim.active&&gWorld.valid&&selfAddr==aim.weapon&&fnName==o.fnClientStopFire&&params){
        if(gRefl.IsWorldAlive(gWorld)){
            const int mode=*reinterpret_cast<const int*>(params);
            if((mode==0&&aim.wantsFire)||(mode==1&&aim.wantsAltFire))return;
        }else{
            ResetWeaponRigState();
        }
    }

    // 3b. Suppress stock controller recoil/shake view knock on ALL weapons in VR.
    if(gWorld.valid&&gWorld.rig&&
       ((selfAddr==gWorld.controller&&((o.fnSetRecoil&&fnName==o.fnSetRecoil)||(o.fnRecoilHandler&&fnName==o.fnRecoilHandler)||(o.fnWeaponShakeView&&fnName==o.fnWeaponShakeView)))||
        (aim.active&&(selfAddr==aim.fireModes[0]||selfAddr==aim.fireModes[1])&&((o.fnHandleRecoil&&fnName==o.fnHandleRecoil)||(o.fnShakeView&&fnName==o.fnShakeView))))){
        if(gRefl.IsWorldAlive(gWorld)&&gRefl.IsClientOrStandalone(gWorld)){
            ScopedVrCameraLock lock(o,gWorld);
            gProcessEventOrig(self,function,params,result);
            return;
        }
    }

    // 4. Track ModeDoFire / DoFireEffect scope so Pawn.EyePosition returns the VR muzzle offset during stock traces.
    // Refresh live rig muzzle/aim on entry so generic Dualies can fire independently from Left or Right barrels!
    // Also lock PC.Rotation + RecoilRotator around stock fire modes so high-calibre/shotgun recoil never knocks VR view left/right.
    if(aim.active&&gWorld.valid&&(selfAddr==aim.fireModes[0]||selfAddr==aim.fireModes[1])&&(fnName==o.fnModeDoFire||fnName==o.fnDoFireEffect)){
        if(gRefl.IsWorldAlive(gWorld)){
            RefreshGenericAim(gRefl,gWorld);
            ScopedVrCameraLock lock(o,gWorld);
            ++gGenericFireDepth;
            gProcessEventOrig(self,function,params,result);
            --gGenericFireDepth;
            return;
        }
        ResetWeaponRigState();
    }

    // 5. Local PlayerController.PlayerTick: apply left-stick VR locomotion cleanly & restore raw axes afterward.
    if(gWorld.valid&&selfAddr==gWorld.controller&&fnName==o.fnPlayerTick&&!gTickOwned&&gRefl.IsClientOrStandalone(gWorld)){
        gTickOwned=true;
        gTickDelta=params?*reinterpret_cast<const float*>(params):0.f;
        gQueuedTurn=0.f;
        gMoveApplied=false;
        std::uint32_t pawn=0;
        if(gTickReady&&gRefl.IsLivingLocalPawn(gWorld,pawn)){
            kfvr::xr::ControllerFrame controls{};std::uint64_t sequence=0;
            const bool got=ReadEyeBridgeControls(controls,sequence);
            const auto& liveCfg=CurrentLiveSettings();
            const float snap=liveCfg.valid?liveCfg.snapDegrees:(gRequest?gRequest->snapDegrees:30.f);
            const bool smooth=liveCfg.valid?liveCfg.smoothTurn:(gRequest&&gRequest->smoothTurn!=0);
            const float smoothSpd=liveCfg.valid?liveCfg.smoothSpeedDeg:150.f;
            const bool swapSticks=liveCfg.valid?liveCfg.swapSticks:false;
            const bool suppressTurn=liveCfg.valid&&liveCfg.suppressTurn;
            const float headYaw=(!liveCfg.valid||liveCfg.headOrientedMove)?CurrentHeadYawOffsetRadians():0.f;
            const auto out=gLocomotion.Update(got?&controls:nullptr,sequence,(std::uint64_t(pawn)<<32)|SafeU32(pawn+4u),true,snap,headYaw,smooth,gTickDelta,smoothSpd,swapSticks);
            // Compute live continuous movement directly from the stick when focused & tracked so a
            // brief Wi-Fi/frame stutter (>150ms) or 1-frame controller occlusion NEVER locks ActionPolicy
            // into armed_=false and freezes the player in place until they let go of the thumbstick!
            float liveFwd=0.f,liveStrafe=0.f;
            bool liveMoveValid=false;
            if(got&&controls.focused){
                const auto& moveHand=controls.hands[swapSticks?1:0];
                if(moveHand.gripValid&&std::isfinite(moveHand.stickX)&&std::isfinite(moveHand.stickY)&&
                   std::abs(moveHand.stickX)<=1.01f&&std::abs(moveHand.stickY)<=1.01f){
                    liveMoveValid=true;
                    const float len=std::hypot(moveHand.stickX,moveHand.stickY);
                    if(len>0.18f){
                        const float amt=std::min(1.f,(len-0.18f)/0.82f);
                        float f=moveHand.stickY*amt/len;
                        float s=moveHand.stickX*amt/len;
                        if(std::isfinite(headYaw)&&headYaw!=0.f){
                            const float c=std::cos(headYaw),sn=std::sin(headYaw);
                            liveFwd=f*c-s*sn;
                            liveStrafe=f*sn+s*c;
                        }else{
                            liveFwd=f;liveStrafe=s;
                        }
                    }
                }
            }
            float motionMag=0.f;
            if(liveMoveValid&&std::isfinite(liveFwd)&&std::isfinite(liveStrafe))motionMag=std::max(motionMag,std::clamp(std::hypot(liveFwd,liveStrafe),0.f,1.f));
            if(!suppressTurn&&out.turnValid&&smooth&&std::isfinite(out.turnDegrees)&&std::abs(out.turnDegrees)>0.05f)motionMag=1.f;
            gVignetteMotion=motionMag;
            if(!suppressTurn&&out.turnValid&&std::isfinite(out.turnDegrees)&&std::abs(out.turnDegrees)<=90.f)gQueuedTurn=out.turnDegrees;
            if(liveMoveValid&&std::isfinite(liveFwd)&&std::isfinite(liveStrafe)&&std::abs(liveFwd)<=1.001f&&std::abs(liveStrafe)<=1.001f){
                auto* baseY=reinterpret_cast<float*>(gWorld.controller+o.pcInput[1]);
                auto* strafe=reinterpret_cast<float*>(gWorld.controller+o.pcInput[7]);
                if(std::isfinite(*baseY)&&std::isfinite(*strafe)){
                    gSavedAxes[0]=*baseY;gSavedAxes[1]=*strafe;
                    *baseY=6000.f*liveFwd;*strafe=6000.f*liveStrafe;
                    gMoveApplied=true;
                }
            }
        }
        gProcessEventOrig(self,function,params,result);
        if(gMoveApplied&&gRefl.IsWorldAlive(gWorld)){
            *reinterpret_cast<float*>(gWorld.controller+o.pcInput[1])=gSavedAxes[0];
            *reinterpret_cast<float*>(gWorld.controller+o.pcInput[7])=gSavedAxes[1];
        }
        gMoveApplied=false;gQueuedTurn=0.f;gTickDelta=0.f;gTickReady=false;gTickOwned=false;
        return;
    }

    gProcessEventOrig(self,function,params,result);
}

void __fastcall CallFunctionHook(void* self,void*,void* frame,void* result,void* function){
    const auto& o=gRefl.Offsets();
    if(!o.coreReady){gCallFunctionOrig(self,frame,result,function);return;}
    const auto selfAddr=reinterpret_cast<std::uint32_t>(self);
    const auto fnName=*reinterpret_cast<const std::uint32_t*>(reinterpret_cast<std::uint32_t>(function)+0x24u);

    // 0. Level-transition / actor-destruction guard: immediately clear cached world & weapon
    // pointers during ClientTravel / LoadMap / CollectGarbage so no hook ever touches freed
    // or recycled UE2 UObjects during map transitions (e.g. Safe Room -> KF-WestLondon).
    if(gWorld.valid&&o.fnDestroyed&&fnName==o.fnDestroyed&&
       (selfAddr==gWorld.rig||selfAddr==gWorld.controller||selfAddr==gWorld.level)){
        if(selfAddr==gWorld.rig){
            gWorld.rig=0;gWorld.rigIndex=0;gWorld.rigClass=0;
        }else{
            gWorld={};
            EyeBridgeOnLevelTravel();
        }
        ResetWeaponRigState();
        gTickReady=false;gTickOwned=false;gMoveApplied=false;gQueuedTurn=0.f;gGenericFireDepth=0;
        gCallFunctionOrig(self,frame,result,function);
        return;
    }
    if(gWorld.valid&&
       ((o.fnClientTravel&&fnName==o.fnClientTravel&&selfAddr==gWorld.controller)||
        (o.fnServerTravel&&fnName==o.fnServerTravel&&selfAddr==gWorld.level))){
        BeginLevelTravelCleanup("CF_travel");
        gCallFunctionOrig(self,frame,result,function);
        return;
    }

    // 1. Right-stick snap/smooth turning & recoil suppression during KFPlayerController.UpdateRotation
    if(gTickOwned&&!gTurning&&selfAddr==gWorld.controller&&fnName==o.fnUpdateRotation){
        if(gRefl.IsClientOrStandalone(gWorld)){
            // Always zero ROPlayer/KFPlayerController recoil accumulators before UpdateRotation
            // so high-calibre rifles & shotguns never yank the VR body yaw left/right.
            ClearControllerRecoil(o,gWorld.controller);
            if(gQueuedTurn!=0.f){
                const float degrees=gQueuedTurn;gQueuedTurn=0.f;
                if(std::isfinite(gTickDelta)&&gTickDelta>=0.001f&&gTickDelta<=0.25f){
                    auto* turnAxis=reinterpret_cast<float*>(gWorld.controller+o.pcInput[6]);
                    const float oldAxis=*turnAxis;
                    if(std::isfinite(oldAxis)){
                        *turnAxis=oldAxis+(degrees*(65536.f/360.f))/(32.f*gTickDelta);
                        gTurning=true;
                        gCallFunctionOrig(self,frame,result,function);
                        gTurning=false;
                        if(gRefl.IsWorldAlive(gWorld))*turnAxis=oldAxis;
                        return;
                    }
                }
            }
        }
    }

    // 1b. Stack-safe VR recoil/shake lock: ALWAYS invoke gCallFunctionOrig to consume UE2 FFrame params,
    // then restore PC.Rotation & clear BOTH KFPlayerController and ROPlayer RecoilRotator/RecoilSpeed.
    if(gWorld.valid&&gWorld.rig&&selfAddr==gWorld.controller&&
       ((o.fnSetRecoil&&fnName==o.fnSetRecoil)||(o.fnRecoilHandler&&fnName==o.fnRecoilHandler)||(o.fnWeaponShakeView&&fnName==o.fnWeaponShakeView))&&
       gRefl.IsWorldAlive(gWorld)&&gRefl.IsClientOrStandalone(gWorld)){
        ScopedVrCameraLock lock(o,gWorld);
        gCallFunctionOrig(self,frame,result,function);
        return;
    }

    // 2. Generic 6DoF weapon aiming/muzzle overrides (stack-safe: always calls original first, overwrites *result).
    // Filter strictly by cheap pointer & FName matches BEFORE calling IsWorldAlive so 99.99% of script calls do 0 syscalls!
    const auto& aim=CurrentGenericAim();
    if(aim.active&&gWorld.valid){
        if(selfAddr==aim.fireModes[0]||selfAddr==aim.fireModes[1]){
            if((o.fnHandleRecoil&&fnName==o.fnHandleRecoil)||(o.fnShakeView&&fnName==o.fnShakeView)){
                if(gRefl.IsWorldAlive(gWorld)){
                    ScopedVrCameraLock lock(o,gWorld);
                    gCallFunctionOrig(self,frame,result,function);
                    return;
                }
                ResetWeaponRigState();
            }else if(fnName==o.fnModeDoFire||fnName==o.fnDoFireEffect){
                if(gRefl.IsWorldAlive(gWorld)){
                    RefreshGenericAim(gRefl,gWorld);
                    ScopedVrCameraLock lock(o,gWorld);
                    ++gGenericFireDepth;
                    gCallFunctionOrig(self,frame,result,function);
                    --gGenericFireDepth;
                    return;
                }
                ResetWeaponRigState();
            }else if(fnName==o.fnAdjustAim&&result){
                if(gRefl.IsWorldAlive(gWorld)){
                    gCallFunctionOrig(self,frame,result,function);
                    *reinterpret_cast<kfvr::ue2::Rotator*>(result)=aim.aimRotation;
                    return;
                }
                ResetWeaponRigState();
            }else if(fnName==o.fnGetFireStart&&result){
                if(gRefl.IsWorldAlive(gWorld)){
                    gCallFunctionOrig(self,frame,result,function);
                    *reinterpret_cast<kfvr::math::Vec3*>(result)=aim.muzzleLocation;
                    return;
                }
                ResetWeaponRigState();
            }
        }else if(selfAddr==aim.weapon&&fnName==o.fnGetEffectStart&&result){
            if(gRefl.IsWorldAlive(gWorld)){
                gCallFunctionOrig(self,frame,result,function);
                *reinterpret_cast<kfvr::math::Vec3*>(result)=aim.muzzleLocation;
                return;
            }
            ResetWeaponRigState();
        }else if(gGenericFireDepth>0&&selfAddr==aim.pawn&&fnName==o.fnEyePosition&&result){
            if(gRefl.IsWorldAlive(gWorld)){
                gCallFunctionOrig(self,frame,result,function);
                *reinterpret_cast<kfvr::math::Vec3*>(result)={
                    aim.muzzleLocation.x-aim.pawnLocation.x,
                    aim.muzzleLocation.y-aim.pawnLocation.y,
                    aim.muzzleLocation.z-aim.pawnLocation.z};
                return;
            }
            ResetWeaponRigState();
        }
    }

    gCallFunctionOrig(self,frame,result,function);
}

// ---------- Hook Installation (runs once when D3D9Drv.dll loads) ----------
bool InstallRuntimeHooks(HMODULE renderer) noexcept {
    if(InterlockedCompareExchange(&gHooksAttempted,1,0))return true;
    const auto engine=GetModuleHandleW(L"Engine.dll");
    const auto core=GetModuleHandleW(L"Core.dll");
    if(!engine||!core||!renderer)return false;
    if(!gRefl.Initialize())return false;

    // Resolve verified D3D9Drv internal render-interface vtable methods + FAuxRenderTarget + FCameraSceneNode.
    constexpr unsigned rvas[]={0x18860,0x1b240,0x189d0,0x17150,0x19100};
    for(unsigned i=0;i<5;++i)gTargetMethods[i]=reinterpret_cast<unsigned char*>(renderer)+rvas[i];
    gAuxCtor=reinterpret_cast<AuxCtorFn>(GetProcAddress(engine,"??0FAuxRenderTarget@@QAE@HHW4ETextureFormat@@@Z"));
    gAuxDtor=reinterpret_cast<SimpleCallFn>(GetProcAddress(engine,"??1FAuxRenderTarget@@QAE@XZ"));
    auto* camCtor=reinterpret_cast<void*>(GetProcAddress(engine,"??0FCameraSceneNode@@QAE@PAVUViewport@@PAVFRenderTarget@@PAVAActor@@VFVector@@VFRotator@@M@Z"));
    auto* camDtor=reinterpret_cast<void*>(GetProcAddress(engine,"??1FCameraSceneNode@@UAE@XZ"));
    auto* camRender=reinterpret_cast<void*>(GetProcAddress(engine,"?Render@FCameraSceneNode@@UAEXPAVFRenderInterface@@@Z"));
    if(!gAuxCtor||!gAuxDtor||!camCtor||!camDtor||!camRender)return false;
    SetCameraMethods(camCtor,camDtor,camRender);

    void* tDraw=reinterpret_cast<void*>(GetProcAddress(engine,"?Draw@UGameEngine@@UAEXPAVUViewport@@HPAEPAH@Z"));
    void* tPlayer=reinterpret_cast<void*>(GetProcAddress(engine,"?Render@FPlayerSceneNode@@UAEXPAVFRenderInterface@@@Z"));
    void* tLevel=reinterpret_cast<void*>(GetProcAddress(engine,"?Render@FLevelSceneNode@@UAEXPAVFRenderInterface@@@Z"));
    void* tPresent=reinterpret_cast<void*>(GetProcAddress(renderer,"?Present@UD3D9RenderDevice@@UAEXPAVUViewport@@@Z"));
    gD3D9Flush=reinterpret_cast<PresentFn>(GetProcAddress(renderer,"?Flush@UD3D9RenderDevice@@UAEXPAVUViewport@@@Z"));
    void* tReadInput=reinterpret_cast<void*>(GetProcAddress(engine,"?ReadInput@UViewport@@UAEXM@Z"));
    void* tProcessEvent=reinterpret_cast<void*>(GetProcAddress(core,"?ProcessEvent@UObject@@UAEXPAVUFunction@@PAX1@Z"));
    void* tCallFunction=reinterpret_cast<void*>(GetProcAddress(core,"?CallFunction@UObject@@UAEXAAUFFrame@@QAXPAVUFunction@@@Z"));
    if(!tDraw||!tPlayer||!tLevel||!tPresent||!tReadInput||!tProcessEvent||!tCallFunction)return false;

    if(gRequest&&gRequest->channelToken[0]){
        // mirrorDesktop==2: 64-bit KFVRXrHost owns the DesktopMirrorWindow, so skip UE2's 3rd
        // desktop scene render WITHOUT allocating a 40MB D3D9 mirror texture or calling
        // CreateStateBlock(D3DSBT_ALL) / MirrorQuad / DirectPresent inside 32-bit KillingFloor.exe!
        const bool skipDesktop=(gRequest->mirrorDesktop!=0);
        const bool inGameBlit=(gRequest->mirrorDesktop==1);
        SetEyeBridgeDeviceReleaseHook(&ResetPersistentAuxTargets);
        if(!StartEyeBridge(gRequest->channelToken,skipDesktop,inGameBlit))return false;
    }

    if(MH_Initialize()!=MH_OK)return false;
    InstallVaReserveDiagHook();
    if(MH_CreateHook(tDraw,reinterpret_cast<void*>(&DrawHook),reinterpret_cast<void**>(&gDrawOrig))!=MH_OK||
       MH_CreateHook(tPlayer,reinterpret_cast<void*>(&PlayerRenderHook),reinterpret_cast<void**>(&gPlayerRenderOrig))!=MH_OK||
       MH_CreateHook(tLevel,reinterpret_cast<void*>(&LevelRenderHook),reinterpret_cast<void**>(&gLevelRenderOrig))!=MH_OK||
       MH_CreateHook(tPresent,reinterpret_cast<void*>(&PresentHook),reinterpret_cast<void**>(&gPresentOrig))!=MH_OK||
       MH_CreateHook(tReadInput,reinterpret_cast<void*>(&ReadInputHook),reinterpret_cast<void**>(&gReadInputOrig))!=MH_OK||
       MH_CreateHook(tProcessEvent,reinterpret_cast<void*>(&ProcessEventHook),reinterpret_cast<void**>(&gProcessEventOrig))!=MH_OK||
       MH_CreateHook(tCallFunction,reinterpret_cast<void*>(&CallFunctionHook),reinterpret_cast<void**>(&gCallFunctionOrig))!=MH_OK)
        return false;
    if(MH_EnableHook(MH_ALL_HOOKS)!=MH_OK)return false;

    BridgeLogLine("InstallRuntimeHooks OK: all 7 UE2/D3D9Drv hooks active.");
    if(gRequest){
        InterlockedExchange(&gRequest->hooksReady,1);
        if(gRequest->stage==Running)InterlockedExchange(&gRequest->stage,HooksInstalled);
    }
    return true;
}

// ---------- D3D9On12 Factory Interception ----------
IDirect3D9* WINAPI Create9On12(UINT sdk){
    if(!gRequest||gRequest->stage<Running||gRequest->stage==Failed||sdk!=D3D_SDK_VERSION){
        BridgeLogLine("Create9On12 FAIL: invalid runtime stage or D3D SDK version.");
        Fail(FactoryFailed);return nullptr;
    }
    InterlockedIncrement(&gRequest->factoryCalls);
    D3D9ON12_ARGS args{};args.Enable9On12=TRUE;
    auto* result=gCreateOn12(sdk,&args,1);
    if(result){
        BridgeLogLine("Create9On12 OK: Direct3DCreate9On12 succeeded.");
    }else if(gCreateOriginal){
        BridgeLogLine("Create9On12 WARN: Direct3DCreate9On12 returned null; falling back to stock Direct3DCreate9 (CPU bridge).");
        // Graceful fallback to stock D3D9 (CPU bridge) if D3D9On12 rejects this adapter.
        result=reinterpret_cast<IDirect3D9*(WINAPI*)(UINT)>(gCreateOriginal)(sdk);
    }
    if(!result){
        BridgeLogLine("Create9On12 FAIL: both Direct3DCreate9On12 and stock Direct3DCreate9 returned null.");
        Fail(FactoryFailed);return nullptr;
    }
    InterlockedExchange(&gRequest->stage,FactoryCreated);
    return result;
}

bool InspectRenderer(HMODULE module) noexcept {try {
    if(!module)return true;
    const auto path=ModulePath(module);
    const auto filename=std::filesystem::path(path).filename().wstring();
    if(_wcsicmp(filename.c_str(),L"D3D9Drv.dll"))return true;
    if(!SamePath(path,gRequest->renderer)||!FileHash(path.c_str(),RendererHash)){Fail(WrongRenderer);return false;}
    const BYTE prologue[]={0x55,0x8b,0xec,0x6a,0xff,0x68,0x11,0x3a,0x02,0x10,0x64,0xa1,0,0,0,0};
    if(!RelocatedCode(module,0x14520,prologue,sizeof(prologue),6,0x10000000)){Fail(WrongRenderer);return false;}

    if(gRequest->enableOn12){
        const auto base=reinterpret_cast<BYTE*>(module);std::array<BYTE,6> thunk{};
        if(!ReadLocal(base+RendererThunk,thunk.data(),thunk.size())||thunk[0]!=0xff||thunk[1]!=0x25){Fail(ImportMismatch);return false;}
        DWORD target=0;std::memcpy(&target,thunk.data()+2,4);
        if(target!=DWORD(reinterpret_cast<std::uintptr_t>(base+RendererCreateIat))){Fail(ImportMismatch);return false;}
        AcquireSRWLockExclusive(&gPatchLock);
        auto** slot=reinterpret_cast<void**>(base+RendererCreateIat);void* current=nullptr;
        bool okay=ReadLocal(slot,&current,sizeof(current));
        if(okay&&current!=reinterpret_cast<void*>(&Create9On12)){
            IatPatch patch;
            okay=current==reinterpret_cast<void*>(gCreateOriginal)&&ExchangeIat(patch,slot,current,reinterpret_cast<void*>(&Create9On12));
            if(okay)InterlockedIncrement(&gRequest->rendererPatches);
        }
        ReleaseSRWLockExclusive(&gPatchLock);
        if(!okay){Fail(ImportMismatch);return false;}
    }

    if(!InstallRuntimeHooks(module)){Fail(HooksFailed);return false;}
    return true;
}catch(...){Fail(WrongRenderer);return false;}}

HMODULE WINAPI LoadLibraryAIntercept(LPCSTR name){const auto m=gLoadA(name);const auto e=GetLastError();if(m&&!InspectRenderer(m)){SetLastError(ERROR_BAD_EXE_FORMAT);return nullptr;}SetLastError(e);return m;}
HMODULE WINAPI LoadLibraryWIntercept(LPCWSTR name){const auto m=gLoadW(name);const auto e=GetLastError();if(m&&!InspectRenderer(m)){SetLastError(ERROR_BAD_EXE_FORMAT);return nullptr;}SetLastError(e);return m;}
HMODULE WINAPI LoadLibraryExWIntercept(LPCWSTR name,HANDLE file,DWORD flags){
    const auto m=gLoadExW(name,file,flags);const auto e=GetLastError();
    if(m&&!(flags&(DONT_RESOLVE_DLL_REFERENCES|LOAD_LIBRARY_AS_DATAFILE|LOAD_LIBRARY_AS_IMAGE_RESOURCE|LOAD_LIBRARY_AS_DATAFILE_EXCLUSIVE))&&!InspectRenderer(m)){SetLastError(ERROR_BAD_EXE_FORMAT);return nullptr;}
    SetLastError(e);return m;
}

bool RestoreEntry() noexcept {
    auto* entry=reinterpret_cast<BYTE*>(gRequest->imageBase+EntryRva);
    auto expected=EntryBytes;expected[0]=0xe9;
    const DWORD displacement=gRequest->gateAddress-(gRequest->imageBase+EntryRva+5);
    std::memcpy(expected.data()+1,&displacement,4);
    std::array<BYTE,16> actual{};
    if(!ReadLocal(entry,actual.data(),actual.size())||actual!=expected)return false;
    DWORD protection=0;if(!VirtualProtect(entry,5,PAGE_EXECUTE_READWRITE,&protection))return false;
    std::memcpy(entry,EntryBytes.data(),5);FlushInstructionCache(GetCurrentProcess(),entry,5);
    DWORD discarded=0;return VirtualProtect(entry,5,protection,&discarded)!=0;
}
}

extern "C" __declspec(dllexport) DWORD WINAPI KfvrInitializeRuntime(void* argument){
    static_assert(sizeof(void*)==4);
    if(gRequest)return 0;
    auto* r=static_cast<LaunchRequest*>(argument);LaunchRequest header{};
    if(!ReadLocal(r,&header,sizeof(header))||header.magic!=Magic||header.bytes!=sizeof(LaunchRequest)||header.version!=Version||
       header.imageBase!=ImageBase||header.startupMs<1000||header.startupMs>30000||!header.gateAddress||
       header.executable[MAX_PATH-1]||header.renderer[MAX_PATH-1]||header.runtimeDll[MAX_PATH-1]||header.channelToken[35])return 0;
    gRequest=r;InterlockedExchange(&r->stage,Entered);
    try {
        const auto image=GetModuleHandleW(nullptr);
        if(reinterpret_cast<std::uintptr_t>(image)!=r->imageBase||!SamePath(ModulePath(image),r->executable)||!FileHash(r->executable,ExeHash)){Fail(WrongImage);return 0;}
        const auto core=GetModuleHandleW(L"Core.dll");
        const auto corePath=std::filesystem::path(r->executable).parent_path()/L"Core.dll";
        const BYTE corePrologue[]={0x55,0x8b,0xec,0x6a,0xff,0x68,0x1b,0x90,0x16,0x10,0x64,0xa1,0,0,0,0};
        if(!core||!SamePath(ModulePath(core),corePath.c_str())||!FileHash(corePath.c_str(),CoreHash)||
           !RelocatedCode(core,0x62790,corePrologue,sizeof(corePrologue),6,0x10100000)){Fail(WrongCore);return 0;}

        if(r->enableOn12){
            BOOL wow64=FALSE;if(!IsWow64Process(GetCurrentProcess(),&wow64)){Fail(MissingRuntime);return 0;}
            wchar_t system[MAX_PATH]{};
            const auto systemLen=wow64?GetSystemWow64DirectoryW(system,MAX_PATH):GetSystemDirectoryW(system,MAX_PATH);
            if(!systemLen||systemLen>=MAX_PATH){Fail(MissingRuntime);return 0;}
            const auto systemD3D=std::filesystem::path(system)/L"d3d9.dll";
            gD3d9Runtime=LoadLibraryExW(systemD3D.c_str(),nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
            if(!gD3d9Runtime){Fail(MissingRuntime);return 0;}
            FileIdentity expId{},actId{};DWORD idErr=0;
            const auto actualPath=ModulePath(gD3d9Runtime);
            if(!ReadFileIdentity(systemD3D.c_str(),expId,idErr)||!ReadFileIdentity(actualPath.c_str(),actId,idErr)||!SameFileIdentity(expId,actId)){Fail(MissingRuntime);return 0;}
            gCreateOn12=reinterpret_cast<PFN_Direct3DCreate9On12>(GetProcAddress(gD3d9Runtime,"Direct3DCreate9On12"));
            gCreateOriginal=GetProcAddress(gD3d9Runtime,"Direct3DCreate9");
            if(!gCreateOn12||!gCreateOriginal){Fail(MissingRuntime);return 0;}
        }

        const auto kernel=GetModuleHandleW(L"kernel32.dll");
        gLoadA=reinterpret_cast<LoadA>(GetProcAddress(kernel,"LoadLibraryA"));
        gLoadW=reinterpret_cast<LoadW>(GetProcAddress(kernel,"LoadLibraryW"));
        gLoadExW=reinterpret_cast<LoadExW>(GetProcAddress(kernel,"LoadLibraryExW"));
        auto* base=reinterpret_cast<BYTE*>(core);
        bool okay=gLoadA&&gLoadW&&gLoadExW;
        if(okay)okay=ExchangeIat(gLoaderPatches[0],reinterpret_cast<void**>(base+CoreLoadA),reinterpret_cast<void*>(gLoadA),reinterpret_cast<void*>(&LoadLibraryAIntercept));
        if(okay)okay=ExchangeIat(gLoaderPatches[1],reinterpret_cast<void**>(base+CoreLoadW),reinterpret_cast<void*>(gLoadW),reinterpret_cast<void*>(&LoadLibraryWIntercept));
        if(okay)okay=ExchangeIat(gLoaderPatches[2],reinterpret_cast<void**>(base+CoreLoadExW),reinterpret_cast<void*>(gLoadExW),reinterpret_cast<void*>(&LoadLibraryExWIntercept));
        if(okay&&GetModuleHandleW(L"D3D9Drv.dll")){UndoLoaders();Fail(WrongRenderer);return 0;}
        if(!okay){UndoLoaders();Fail(ImportMismatch);return 0;}
        if(!RestoreEntry()){UndoLoaders();Fail(EntryMismatch);return 0;}

        InterlockedExchange(&r->stage,Ready);
        const auto start=GetTickCount64();
        while(InterlockedCompareExchange(&r->command,Wait,Wait)==Wait&&GetTickCount64()-start<r->startupMs)Sleep(1);
        if(r->command!=Continue){UndoLoaders();Fail(HandshakeTimeout);return 0;}
        InterlockedExchange(&r->stage,Running);
        return 1;
    }catch(...){UndoLoaders();Fail(BadRequest);return 0;}
}

BOOL WINAPI DllMain(HINSTANCE instance,DWORD reason,void*){
    if(reason==DLL_PROCESS_ATTACH)DisableThreadLibraryCalls(instance);
    else if(reason==DLL_PROCESS_DETACH)kfvr::native::CloseMumbleLink();
    return TRUE;
}
