#include "NativeEyeBridge.h"
#include <MinHook.h>
#include <d3d11.h>
#include <dxgi1_3.h>
#include <intrin.h>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <algorithm>
#include <string>

namespace kfvr::native {
namespace {
using Microsoft::WRL::ComPtr;
using Reset=HRESULT(WINAPI*)(IDirect3DDevice9*,D3DPRESENT_PARAMETERS*);
enum class Stage {Idle,Prepare,Rendered,Publish,Feedback,Skip};

SRWLOCK gLogLock=SRWLOCK_INIT;
bool gLogInit=false;
std::wstring gLogPath;
std::string gLastDiagMsg;
ULONGLONG gLastDiagTick=0;

void InitBridgeLogPath() noexcept {try{
    if(gLogInit)return;
    gLogInit=true;
    wchar_t dir[MAX_PATH]{};
    DWORD n=GetEnvironmentVariableW(L"KFVR_LOG_DIR",dir,MAX_PATH);
    if(!n||n>=MAX_PATH){
        n=GetEnvironmentVariableW(L"LOCALAPPDATA",dir,MAX_PATH);
        if(n&&n+16<MAX_PATH){
            wcscat_s(dir,L"\\KFVR");
            CreateDirectoryW(dir,nullptr);
            wcscat_s(dir,L"\\logs");
        }else return;
    }
    CreateDirectoryW(dir,nullptr);
    gLogPath=std::wstring(dir)+L"\\kfvr_bridge.log";
    HANDLE f=CreateFileW(gLogPath.c_str(),GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_WRITE,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(f!=INVALID_HANDLE_VALUE)CloseHandle(f);
}catch(...){}}

void WriteBridgeLog(const char* text) noexcept {try{
    if(!text||!*text)return;
    AcquireSRWLockExclusive(&gLogLock);
    InitBridgeLogPath();
    if(!gLogPath.empty()){
        HANDLE f=CreateFileW(gLogPath.c_str(),FILE_APPEND_DATA,FILE_SHARE_READ|FILE_SHARE_WRITE,nullptr,OPEN_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(f!=INVALID_HANDLE_VALUE){
            SYSTEMTIME st{};GetLocalTime(&st);
            char prefix[64]{};
            const int pn=std::snprintf(prefix,sizeof(prefix),"[%02u:%02u:%02u.%03u] ",st.wHour,st.wMinute,st.wSecond,st.wMilliseconds);
            DWORD written=0;
            if(pn>0)WriteFile(f,prefix,DWORD(pn),&written,nullptr);
            WriteFile(f,text,DWORD(std::strlen(text)),&written,nullptr);
            WriteFile(f,"\r\n",2,&written,nullptr);
            CloseHandle(f);
        }
    }
    ReleaseSRWLockExclusive(&gLogLock);
}catch(...){}}

void WriteBridgeDiagThrottled(const std::string& msg) noexcept {try{
    const auto now=GetTickCount64();
    if(msg==gLastDiagMsg&&now-gLastDiagTick<5000)return;
    gLastDiagMsg=msg;gLastDiagTick=now;
    WriteBridgeLog(msg.c_str());
}catch(...){}}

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
    bool resetEnabled=false,resetAttempted=false,loggedFirstPublish=false,loggedFirstMirror=false;
    bool loggedFirstPresent=false,loggedFrame60Diag=false,loggedBaselineVa=false;
    bool suppressDesktop=false,blitDesktopMirror=false,mirrorReady=false,desktopReplacedPending=false,mirrorCanStretchTex=false,ticketOrphaned=false;
    D3DSURFACE_DESC mirrorDescription{},mirrorTextureDescription{};
    D3DTEXTUREFILTERTYPE mirrorFilter=D3DTEXF_NONE;
    DWORD mirrorTextureFilterCaps=0;
    UINT mirrorRenderTargets=0;
    ComPtr<IDirect3DTexture9> mirrorTexture;
    unsigned mirrorStateFailures=0,unsafeRenderFailures=0;
    std::uint64_t frame=0,epoch=0,mirrorFrames=0;
    ULONGLONG lastVaWatchTick=0,lastTrimTick=0,lastFlushTick=0;
    unsigned lastLoggedAvailVa=0;
    const char* lastMirrorPath="none";
    DeviceReleaseHook deviceReleaseHook=nullptr;
    std::atomic<bool> pendingSafeFlush{false};
    const char* pendingFlushReason="none";
} s;

long long Now(){LARGE_INTEGER q;QueryPerformanceCounter(&q);return q.QuadPart;}
bool Read(const void* p,void* out,SIZE_T n){SIZE_T got=0;return ReadProcessMemory(GetCurrentProcess(),p,out,n,&got)&&got==n;}

// Release default-pool D3D9 resources so Device::Reset (Alt+Tab / resize) succeeds
// without permanently closing the OpenXR IPC channel.
void ReleaseDeviceResources() noexcept {
    for(auto& eye:s.eyes)eye.Reset();
    s.mirrorTexture.Reset();
    s.transfer.Reset();
    if(s.deviceReleaseHook)s.deviceReleaseHook();
    s.allocated={};
    s.mirrorReady=false;
    s.desktopReplacedPending=false;
    if(s.stage==Stage::Feedback){
        // Never overwrite Stage::Feedback -> Stage::Skip! FrameSlot::completedId must be reaped
        // via PollOutcome() once KFVRXrHost acknowledges the delivered pair, otherwise Take()
        // blocks permanently on s.completedId != 0 across the next mission load!
        s.ticketOrphaned=true;
        if(s.channel.PollOutcome()!=ipc::Outcome::Pending){s.ticketOrphaned=false;s.stage=Stage::Idle;}
    }else if(s.stage!=Stage::Idle){
        // Any non-Idle pre-publish stage (Prepare/Rendered/Publish/Skip) still owns FrameChannel::active,
        // so it must transition to Stage::Skip to release the active request cleanly.
        s.stage=Stage::Skip;
    }
}

void Close() noexcept {
    if(s.closed.load(std::memory_order_relaxed))return;
    WriteBridgeLog("EyeBridge closing.");
    s.stop=true;
    s.ticketOrphaned=false;
    ReleaseDeviceResources();
    s.d11.Reset();
    s.device.Reset();
    s.channel.Close();
    if(s.resetEnabled){MH_DisableHook(s.resetTarget);s.resetEnabled=false;}
    s.resetAttempted=false;
    s.closed.store(true,std::memory_order_release);
}

HRESULT WINAPI ResetHook(IDirect3DDevice9* device,D3DPRESENT_PARAMETERS* parameters){
    if(device==s.device.Get()){
        if(GetCurrentThreadId()!=s.thread)return D3DERR_INVALIDCALL;
        WriteBridgeLog("IDirect3DDevice9::Reset intercepted; releasing default-pool eye resources.");
        // Release default-pool eye/mirror resources before D3D9 Reset, keep IPC alive.
        ReleaseDeviceResources();
    }
    return s.resetOriginal(device,parameters);
}

bool ProtectReset(){
    if(s.resetEnabled||s.resetAttempted)return true;
    s.resetAttempted=true;
    void** table=nullptr;
    if(!Read(s.device.Get(),&table,sizeof(table))||!Read(table+16,&s.resetTarget,sizeof(void*))){
        WriteBridgeLog("WARN: Could not read IDirect3DDevice9::Reset vtable entry; continuing without Reset hook.");
        return true;
    }
    MEMORY_BASIC_INFORMATION info{};
    constexpr DWORD kExecMask=PAGE_EXECUTE|PAGE_EXECUTE_READ|PAGE_EXECUTE_READWRITE|PAGE_EXECUTE_WRITECOPY;
    if(!VirtualQuery(s.resetTarget,&info,sizeof(info))||!(info.Protect&kExecMask)){
        WriteBridgeLog("WARN: IDirect3DDevice9::Reset vtable target is not executable memory; continuing without Reset hook.");
        return true;
    }
    HMODULE d3d9Mod=GetModuleHandleW(L"d3d9.dll");
    if(info.AllocationBase!=d3d9Mod){
        wchar_t modPath[MAX_PATH]{};
        char modUtf8[MAX_PATH]{};
        if(info.AllocationBase&&GetModuleFileNameW(static_cast<HMODULE>(info.AllocationBase),modPath,MAX_PATH)){
            WideCharToMultiByte(CP_UTF8,0,modPath,-1,modUtf8,sizeof(modUtf8),nullptr,nullptr);
        }
        char buf[384]{};
        std::snprintf(buf,sizeof(buf),"INFO: IDirect3DDevice9::Reset is hooked by another module (%s) — chaining hook.",modUtf8[0]?modUtf8:"unknown");
        WriteBridgeLog(buf);
    }
    const auto cr=MH_CreateHook(s.resetTarget,reinterpret_cast<void*>(&ResetHook),reinterpret_cast<void**>(&s.resetOriginal));
    if(cr!=MH_OK&&cr!=MH_ERROR_ALREADY_CREATED){
        char buf[160]{};
        std::snprintf(buf,sizeof(buf),"WARN: MH_CreateHook on Reset returned %d (likely overlay conflict); continuing without Alt+Tab Reset hook.",int(cr));
        WriteBridgeLog(buf);
        return true;
    }
    const auto en=MH_EnableHook(s.resetTarget);
    if(en!=MH_OK&&en!=MH_ERROR_ENABLED){
        char buf[160]{};
        std::snprintf(buf,sizeof(buf),"WARN: MH_EnableHook on Reset returned %d; continuing without Alt+Tab Reset hook.",int(en));
        WriteBridgeLog(buf);
        return true;
    }
    s.resetEnabled=true;
    return true;
}

unsigned AvailableVirtualMB() noexcept {
    MEMORYSTATUSEX ms{};ms.dwLength=sizeof(ms);
    if(GlobalMemoryStatusEx(&ms))return static_cast<unsigned>(ms.ullAvailVirtual/(1024ULL*1024ULL));
    return 0;
}

void TrimDxgiDevice(ID3D11Device* d11) noexcept {try{
    if(!d11)return;
    ComPtr<IDXGIDevice3> dxgi3;
    if(SUCCEEDED(d11->QueryInterface(IID_PPV_ARGS(&dxgi3)))&&dxgi3)dxgi3->Trim();
}catch(...){}}

void LogVaBreakdown(const char* tag) noexcept {try{
    std::uint64_t freeB=0,largestFreeB=0,privB=0,mapB=0,imgB=0,resB=0;
    struct ReserveEntry { std::uintptr_t base=0; std::uint64_t bytes=0; unsigned regions=0; };
    std::array<ReserveEntry,8> topRes{};
    std::uintptr_t curAllocBase=0;
    std::uint64_t curAllocBytes=0;
    unsigned curAllocRegions=0;
    auto flushAlloc=[&](){
        if(!curAllocBase||curAllocBytes<16ULL*1024*1024)return;
        for(std::size_t i=0;i<topRes.size();++i){
            if(curAllocBytes>topRes[i].bytes){
                for(std::size_t j=topRes.size()-1;j>i;--j)topRes[j]=topRes[j-1];
                topRes[i]={curAllocBase,curAllocBytes,curAllocRegions};
                break;
            }
        }
    };
    std::uintptr_t addr=0;
    constexpr std::uintptr_t limit=0xFFFF0000u;
    MEMORY_BASIC_INFORMATION mbi{};
    while(addr<limit&&VirtualQuery(reinterpret_cast<LPCVOID>(addr),&mbi,sizeof(mbi))!=0){
        if(mbi.State==MEM_FREE){
            freeB+=mbi.RegionSize;
            if(mbi.RegionSize>largestFreeB)largestFreeB=mbi.RegionSize;
        }else if(mbi.State==MEM_RESERVE){
            resB+=mbi.RegionSize;
            const auto ab=reinterpret_cast<std::uintptr_t>(mbi.AllocationBase);
            if(ab!=curAllocBase){
                flushAlloc();
                curAllocBase=ab;curAllocBytes=mbi.RegionSize;curAllocRegions=1;
            }else{
                curAllocBytes+=mbi.RegionSize;
                ++curAllocRegions;
            }
        }else if(mbi.State==MEM_COMMIT){
            if(mbi.Type==MEM_PRIVATE)privB+=mbi.RegionSize;
            else if(mbi.Type==MEM_MAPPED)mapB+=mbi.RegionSize;
            else if(mbi.Type==MEM_IMAGE)imgB+=mbi.RegionSize;
        }
        if(mbi.RegionSize==0||addr+mbi.RegionSize<=addr)break;
        addr+=mbi.RegionSize;
    }
    flushAlloc();
    char buf[288]{};
    std::snprintf(buf,sizeof(buf),
        "VA breakdown [%s]: avail=%uMB largestFree=%uMB priv=%uMB mapped=%uMB image=%uMB reserve=%uMB d3d11=%d",
        tag?tag:"watch",
        unsigned(freeB/(1024ULL*1024ULL)),unsigned(largestFreeB/(1024ULL*1024ULL)),
        unsigned(privB/(1024ULL*1024ULL)),unsigned(mapB/(1024ULL*1024ULL)),
        unsigned(imgB/(1024ULL*1024ULL)),unsigned(resB/(1024ULL*1024ULL)),
        GetModuleHandleW(L"d3d11.dll")?1:0);
    WriteBridgeLog(buf);
    if(topRes[0].bytes>0){
        std::string line="VA top reserves [";line+=tag?tag:"watch";line+="]:";
        for(const auto& e:topRes){
            if(!e.bytes)break;
            char item[64]{};
            std::snprintf(item,sizeof(item)," 0x%08lX=%uMB(n=%u)",
                static_cast<unsigned long>(e.base),unsigned(e.bytes/(1024ULL*1024ULL)),e.regions);
            line+=item;
        }
        WriteBridgeLog(line.c_str());
    }
}catch(...){}}

using VirtualAllocFn=LPVOID(WINAPI*)(LPVOID,SIZE_T,DWORD,DWORD);
VirtualAllocFn gVirtualAllocOrig=nullptr;
std::atomic<unsigned> gBigReserveLogCount{0};
std::atomic<unsigned> gTier0ReserveCount{0};
std::atomic<unsigned> gTier0CappedCount{0};
thread_local bool gInVaLog=false;

static bool IsTier0ModuleName(const char* name) noexcept {
    if(!name||!*name)return false;
    return _stricmp(name,"tier0_s.dll")==0;
}

LPVOID WINAPI VirtualAllocDiagHook(LPVOID lpAddress,SIZE_T dwSize,DWORD flAllocationType,DWORD flProtect){
    // Guard Killing Floor 1's 32-bit 4 GB virtual address space against Steam's tier0_s.dll
    // CSmallBlockHeap leaking 60+ x 32 MB pure MEM_RESERVE arenas (~2.0-2.4 GB of dead VA!).
    // Valve's tier0_s.dll (CSBHPool) checks VirtualAlloc==NULL and cleanly falls back to
    // standard HeapAlloc (committing only the actual 1-2 MB used instead of 32 MB per arena).
    const bool isPureBigReserve=(lpAddress==nullptr)
        &&((flAllocationType&(MEM_RESERVE|MEM_COMMIT))==MEM_RESERVE)
        &&(dwSize>=16u*1024u*1024u);
    if(isPureBigReserve&&!gInVaLog){
        gInVaLog=true;
        void* caller=_ReturnAddress();
        HMODULE mod=nullptr;
        char modName[128]="unknown";
        std::uintptr_t rva=0;
        if(GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                              reinterpret_cast<LPCWSTR>(caller),&mod)&&mod){
            rva=reinterpret_cast<std::uintptr_t>(caller)-reinterpret_cast<std::uintptr_t>(mod);
            wchar_t wpath[MAX_PATH]{};
            if(GetModuleFileNameW(mod,wpath,MAX_PATH)){
                const wchar_t* slash=wcsrchr(wpath,L'\\');
                const wchar_t* baseName=slash?(slash+1):wpath;
                WideCharToMultiByte(CP_UTF8,0,baseName,-1,modName,sizeof(modName),nullptr,nullptr);
            }
        }
        if(IsTier0ModuleName(modName)){
            const unsigned curCount=gTier0ReserveCount.load(std::memory_order_relaxed);
            const unsigned availBefore=AvailableVirtualMB();
            if(curCount>=4u||availBefore<2048u){
                const unsigned capped=gTier0CappedCount.fetch_add(1,std::memory_order_relaxed);
                if(capped<8u){
                    char buf[256]{};
                    std::snprintf(buf,sizeof(buf),
                        "[VA-GUARD #%u] Capped excess %s+0x%lX %uMB MEM_RESERVE (allowed=%u, availVA=%uMB -> heap fallback)",
                        capped+1u,modName,static_cast<unsigned long>(rva),unsigned(dwSize/(1024u*1024u)),curCount,availBefore);
                    WriteBridgeLog(buf);
                }
                gInVaLog=false;
                SetLastError(ERROR_NOT_ENOUGH_MEMORY);
                return nullptr;
            }
            gTier0ReserveCount.fetch_add(1,std::memory_order_relaxed);
        }
        gInVaLog=false;
    }

    LPVOID ret=gVirtualAllocOrig(lpAddress,dwSize,flAllocationType,flProtect);
    if(ret&&(flAllocationType&MEM_RESERVE)&&dwSize>=16u*1024u*1024u&&!gInVaLog){
        const unsigned idx=gBigReserveLogCount.fetch_add(1,std::memory_order_relaxed);
        if(idx<64u){
            gInVaLog=true;
            void* caller=_ReturnAddress();
            HMODULE mod=nullptr;
            char modName[128]="unknown";
            std::uintptr_t rva=0;
            if(GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                  reinterpret_cast<LPCWSTR>(caller),&mod)&&mod){
                rva=reinterpret_cast<std::uintptr_t>(caller)-reinterpret_cast<std::uintptr_t>(mod);
                wchar_t wpath[MAX_PATH]{};
                if(GetModuleFileNameW(mod,wpath,MAX_PATH)){
                    const wchar_t* slash=wcsrchr(wpath,L'\\');
                    const wchar_t* baseName=slash?(slash+1):wpath;
                    WideCharToMultiByte(CP_UTF8,0,baseName,-1,modName,sizeof(modName),nullptr,nullptr);
                }
            }
            char buf[256]{};
            std::snprintf(buf,sizeof(buf),
                "[VA-RESERVE #%u] size=%uMB base=0x%08lX flags=0x%lX caller=%s+0x%lX availVA=%uMB",
                idx+1u,unsigned(dwSize/(1024u*1024u)),static_cast<unsigned long>(reinterpret_cast<std::uintptr_t>(ret)),
                static_cast<unsigned long>(flAllocationType),modName,static_cast<unsigned long>(rva),AvailableVirtualMB());
            WriteBridgeLog(buf);
            gInVaLog=false;
        }
    }
    return ret;
}

void WatchdogCheckVA() noexcept {try{
    if(!s.loggedBaselineVa&&s.frame>=60){
        s.loggedBaselineVa=true;
        LogVaBreakdown("frame60");
    }
    const auto now=GetTickCount64();
    if(now-s.lastVaWatchTick<8000)return;
    s.lastVaWatchTick=now;
    const unsigned avail=AvailableVirtualMB();
    // Periodically evict cold D3D9POOL_MANAGED textures (critical on NVIDIA 32-bit D3D9On12!)
    // and trigger a safe post-Present UD3D9RenderDevice::Flush when 32-bit VA headroom tightens.
    if(avail<560u&&(now-s.lastFlushTick>=20000)){
        s.lastFlushTick=now;
        RequestSafeD3D9Flush("low_va_watchdog");
    }
    if(avail<850u||(now-s.lastTrimTick>=30000)){
        if(s.device&&avail<850u)static_cast<void>(s.device->EvictManagedResources());
        TrimDxgiDevice(s.d11.Get());
        s.lastTrimTick=now;
    }
    if(s.lastLoggedAvailVa==0){
        s.lastLoggedAvailVa=avail;
        return;
    }
    const bool bigDrop=(avail+250u<=s.lastLoggedAvailVa);
    if(bigDrop||avail<700u){
        const unsigned afterTrim=AvailableVirtualMB();
        if(afterTrim<700u){
            LogVaBreakdown("lowVA");
        }else{
            char buf[160]{};
            std::snprintf(buf,sizeof(buf),"VA watch: availVA=%uMB (was %uMB, frames=%llu).",
                afterTrim,s.lastLoggedAvailVa,static_cast<unsigned long long>(s.frame));
            WriteBridgeLog(buf);
        }
        s.lastLoggedAvailVa=afterTrim;
    }
}catch(...){}}

void LogUe2ExceptionState(const char* where) noexcept {try{
    const unsigned availMb=AvailableVirtualMB();
    int crit=0;
    char histUtf8[384]{};
    if(HMODULE core=GetModuleHandleW(L"Core.dll")){
        if(const auto* critPtr=reinterpret_cast<const int*>(GetProcAddress(core,"?GIsCriticalError@@3HA"))){
            Read(critPtr,&crit,sizeof(crit));
        }
        if(const auto* histPtr=reinterpret_cast<const wchar_t*>(GetProcAddress(core,"?GErrorHist@@3PAGA"))){
            wchar_t wbuf[256]{};
            if(Read(histPtr,wbuf,sizeof(wbuf)-sizeof(wchar_t))){
                wbuf[255]=0;
                for(wchar_t& ch:wbuf){if(ch==L'\r'||ch==L'\n')ch=L' ';}
                WideCharToMultiByte(CP_UTF8,0,wbuf,-1,histUtf8,sizeof(histUtf8),nullptr,nullptr);
            }
        }
    }
    char buf[512]{};
    std::snprintf(buf,sizeof(buf),"UE2 C++ exception caught in %s (availVA=%uMB crit=%d hist=%s).",
        where?where:"unknown",availMb,crit,histUtf8[0]?histUtf8:"<empty>");
    WriteBridgeLog(buf);
    LogVaBreakdown("ue2_exception");
}catch(...){}}

bool IsUe2CriticalError() noexcept {
    if(HMODULE core=GetModuleHandleW(L"Core.dll")){
        if(const auto* critPtr=reinterpret_cast<const int*>(GetProcAddress(core,"?GIsCriticalError@@3HA"))){
            int crit=0;
            if(Read(critPtr,&crit,sizeof(crit))&&crit!=0)return true;
        }
    }
    return false;
}

bool Prepare(){
    LUID luid{};
    const HRESULT luidHr=graphics::D3D9CpuPair::AdapterLuid(s.device.Get(),luid);
    if(FAILED(luidHr)){
        char buf[192]{};
        std::snprintf(buf,sizeof(buf),"Prepare FAIL: AdapterLuid failed hr=0x%08lX (xr luid=%lu:%ld)",static_cast<unsigned long>(luidHr),static_cast<unsigned long>(s.requirements.adapterLow),static_cast<long>(s.requirements.adapterHigh));
        WriteBridgeDiagThrottled(buf);
        return false;
    }
    if(luid.LowPart!=s.requirements.adapterLow||luid.HighPart!=s.requirements.adapterHigh){
        char buf[224]{};
        std::snprintf(buf,sizeof(buf),"Prepare FAIL: GPU adapter LUID mismatch (game=%lu:%ld vs openxr=%lu:%ld)",
            static_cast<unsigned long>(luid.LowPart),static_cast<long>(luid.HighPart),
            static_cast<unsigned long>(s.requirements.adapterLow),static_cast<long>(s.requirements.adapterHigh));
        WriteBridgeDiagThrottled(buf);
        return false;
    }
    ProtectReset();
    const bool useDirectGpu=graphics::D3D9GpuPair::Supported(s.device.Get());
    if(!useDirectGpu&&!s.d11){
        // Only load dxgi.dll / d3d11.dll inside 32-bit KillingFloor.exe if falling back to
        // D3D9CpuPair (--cpu). Direct D3D9On12 GPU mode hands off straight via D3D12 NT handles!
        HMODULE dxgiMod=LoadLibraryExW(L"dxgi.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
        if(!dxgiMod)dxgiMod=LoadLibraryW(L"dxgi.dll");
        HMODULE d3d11Mod=LoadLibraryExW(L"d3d11.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
        if(!d3d11Mod)d3d11Mod=LoadLibraryW(L"d3d11.dll");
        using CreateFactory1Fn=HRESULT(WINAPI*)(REFIID,void**);
        const auto createFactory=dxgiMod?reinterpret_cast<CreateFactory1Fn>(GetProcAddress(dxgiMod,"CreateDXGIFactory1")):nullptr;
        const auto createD11=d3d11Mod?reinterpret_cast<PFN_D3D11_CREATE_DEVICE>(GetProcAddress(d3d11Mod,"D3D11CreateDevice")):nullptr;
        if(!createFactory||!createD11){
            WriteBridgeDiagThrottled("Prepare FAIL: could not load dxgi.dll/d3d11.dll for CPU fallback.");
            return false;
        }
        ComPtr<IDXGIFactory1> factory;
        HRESULT hr=createFactory(IID_PPV_ARGS(&factory));
        if(FAILED(hr)){
            char buf[128]{};std::snprintf(buf,sizeof(buf),"Prepare FAIL: CreateDXGIFactory1 hr=0x%08lX",static_cast<unsigned long>(hr));
            WriteBridgeDiagThrottled(buf);return false;
        }
        ComPtr<IDXGIAdapter1> chosen;
        for(UINT i=0;;++i){
            ComPtr<IDXGIAdapter1> adapter;if(factory->EnumAdapters1(i,&adapter)!=S_OK)break;
            DXGI_ADAPTER_DESC1 desc{};
            if(SUCCEEDED(adapter->GetDesc1(&desc))&&desc.AdapterLuid.LowPart==luid.LowPart&&desc.AdapterLuid.HighPart==luid.HighPart){chosen=adapter;break;}
        }
        if(!chosen){
            WriteBridgeDiagThrottled("Prepare FAIL: No DXGI adapter matched game/OpenXR LUID.");
            return false;
        }
        const D3D_FEATURE_LEVEL levels[]={D3D_FEATURE_LEVEL_11_0};D3D_FEATURE_LEVEL level{};
        hr=createD11(chosen.Get(),D3D_DRIVER_TYPE_UNKNOWN,nullptr,D3D11_CREATE_DEVICE_BGRA_SUPPORT,levels,1,D3D11_SDK_VERSION,&s.d11,&level,nullptr);
        if(FAILED(hr)){
            char buf[128]{};std::snprintf(buf,sizeof(buf),"Prepare FAIL: D3D11CreateDevice hr=0x%08lX",static_cast<unsigned long>(hr));
            WriteBridgeDiagThrottled(buf);return false;
        }
    }
    const auto tr=s.transfer.Create(s.device.Get(),s.d11.Get(),s.requirements.width,s.requirements.height,D3DFMT_A8R8G8B8,DXGI_FORMAT(s.requirements.format),++s.epoch);
    if(tr!=graphics::TransferResult::Ok){
        char buf[256]{};
        std::snprintf(buf,sizeof(buf),"Prepare FAIL: transfer.Create(%s) %ux%u fmt=%u returned %d hr=0x%08lX",
            s.transfer.Backend(),s.requirements.width,s.requirements.height,s.requirements.format,int(tr),static_cast<unsigned long>(s.transfer.LastError()));
        WriteBridgeDiagThrottled(buf);
        return false;
    }
    s.allocated=s.requirements;
    char okBuf[288]{};
    std::snprintf(okBuf,sizeof(okBuf),"Prepare OK: backend=%s eye=%ux%u dxgi_fmt=%u luid=%lu:%ld availVA=%uMB d3d11_loaded=%d",
        s.transfer.Backend(),s.requirements.width,s.requirements.height,s.requirements.format,
        static_cast<unsigned long>(luid.LowPart),static_cast<long>(luid.HighPart),AvailableVirtualMB(),
        GetModuleHandleW(L"d3d11.dll")?1:0);
    WriteBridgeLog(okBuf);
    return true;
}

bool SameComMirrorSurface(IDirect3DSurface9* a,IDirect3DSurface9* b) noexcept {
    if(a==b)return true;
    if(!a||!b)return false;
    ComPtr<IUnknown> ua,ub;
    return SUCCEEDED(a->QueryInterface(IID_PPV_ARGS(&ua)))&&SUCCEEDED(b->QueryInterface(IID_PPV_ARGS(&ub)))&&ua.Get()==ub.Get();
}

bool SameMirrorViewport(const D3DVIEWPORT9& a,const D3DVIEWPORT9& b) noexcept {
    return a.X==b.X&&a.Y==b.Y&&a.Width==b.Width&&a.Height==b.Height&&
           std::fabs(a.MinZ-b.MinZ)<=1e-5f&&std::fabs(a.MaxZ-b.MaxZ)<=1e-5f;
}

bool MirrorTarget(ComPtr<IDirect3DSurface9>& back,D3DSURFACE_DESC& desc){
    if(!s.device){WriteBridgeDiagThrottled("Desktop mirror SKIP: no D3D9 device.");return false;}
    HRESULT hr=s.device->GetBackBuffer(0,0,D3DBACKBUFFER_TYPE_MONO,&back);
    if(FAILED(hr)||!back){
        char buf[160]{};std::snprintf(buf,sizeof(buf),"Desktop mirror SKIP: GetBackBuffer failed hr=0x%08lX",static_cast<unsigned long>(hr));
        WriteBridgeDiagThrottled(buf);return false;
    }
    hr=back->GetDesc(&desc);
    if(FAILED(hr)||!desc.Width||!desc.Height||desc.Pool!=D3DPOOL_DEFAULT||!(desc.Usage&D3DUSAGE_RENDERTARGET)){
        char buf[192]{};std::snprintf(buf,sizeof(buf),"Desktop mirror SKIP: unsupported backbuffer %ux%u fmt=%u pool=%u usage=0x%lX hr=0x%08lX",
            unsigned(desc.Width),unsigned(desc.Height),unsigned(desc.Format),unsigned(desc.Pool),
            static_cast<unsigned long>(desc.Usage),static_cast<unsigned long>(hr));
        WriteBridgeDiagThrottled(buf);return false;
    }
    D3DCAPS9 caps{};
    if(FAILED(s.device->GetDeviceCaps(&caps)))return false;
    s.mirrorTextureFilterCaps=caps.TextureFilterCaps;
    s.mirrorRenderTargets=std::max<UINT>(1u,std::min<UINT>(caps.NumSimultaneousRTs,4u));
    s.mirrorCanStretchTex=(caps.DevCaps2&D3DDEVCAPS2_CAN_STRETCHRECT_FROM_TEXTURES)!=0;
    const DWORD linear=D3DPTFILTERCAPS_MINFLINEAR|D3DPTFILTERCAPS_MAGFLINEAR;
    const DWORD point=D3DPTFILTERCAPS_MINFPOINT|D3DPTFILTERCAPS_MAGFPOINT;
    if((caps.StretchRectFilterCaps&linear)==linear)s.mirrorFilter=D3DTEXF_LINEAR;
    else if((caps.StretchRectFilterCaps&point)==point)s.mirrorFilter=D3DTEXF_POINT;
    else s.mirrorFilter=D3DTEXF_NONE;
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
    ComPtr<IDirect3DVertexBuffer9> vb;UINT vbOffset=0,vbStride=0;bool hasVb=false;
    ComPtr<IDirect3DIndexBuffer9> ib;bool hasIb=false;
    D3DVIEWPORT9 viewport{};UINT count=0;
    bool Capture(){
        auto* d=s.device.Get();count=s.mirrorRenderTargets;
        if(count<1||count>colors.size())return false;
        for(UINT i=0;i<count;++i){const auto hr=d->GetRenderTarget(i,&colors[i]);if(!(i?OptionalSurface(hr):SUCCEEDED(hr)))return false;}
        if(!OptionalSurface(d->GetDepthStencilSurface(&depth))||FAILED(d->GetViewport(&viewport)))return false;
        hasVb=SUCCEEDED(d->GetStreamSource(0,&vb,&vbOffset,&vbStride));
        hasIb=SUCCEEDED(d->GetIndices(&ib));
        return SUCCEEDED(d->CreateStateBlock(D3DSBT_ALL,&block))&&SUCCEEDED(block->Capture());
    }
    bool Restore(){
        auto* d=s.device.Get();
        if(block)static_cast<void>(block->Apply());
        // Explicitly preserve VB/IB wiped by DrawPrimitiveUP for D3D9Drv's deferred state cache!
        if(hasVb)static_cast<void>(d->SetStreamSource(0,vb.Get(),vbOffset,vbStride));
        if(hasIb)static_cast<void>(d->SetIndices(ib.Get()));
        static_cast<void>(d->SetRenderTarget(0,colors[0].Get()));
        for(UINT i=1;i<count;++i)if(colors[i])static_cast<void>(d->SetRenderTarget(i,colors[i].Get()));
        static_cast<void>(d->SetDepthStencilSurface(depth.Get()));
        static_cast<void>(d->SetViewport(&viewport));

        ComPtr<IDirect3DSurface9> curRt,curDepth;D3DVIEWPORT9 curVp{};
        const bool rtOk=SUCCEEDED(d->GetRenderTarget(0,&curRt))&&SameComMirrorSurface(curRt.Get(),colors[0].Get());
        const bool depthOk=OptionalSurface(d->GetDepthStencilSurface(&curDepth))&&SameComMirrorSurface(curDepth.Get(),depth.Get());
        const bool vpOk=SUCCEEDED(d->GetViewport(&curVp))&&SameMirrorViewport(curVp,viewport);
        return rtOk&&depthOk&&vpOk;
    }
};

bool MirrorTexture(const D3DSURFACE_DESC& source,ComPtr<IDirect3DTexture9>& texture){
    // Always copy into our persistent s.mirrorTexture so non-XR desktop frames
    // can re-blit the last VR eye without flickering back to the flat desktop view!
    if(!s.mirrorTexture||s.mirrorTextureDescription.Width!=source.Width||s.mirrorTextureDescription.Height!=source.Height||s.mirrorTextureDescription.Format!=source.Format){
        s.mirrorTexture.Reset();
        const HRESULT hr=s.device->CreateTexture(source.Width,source.Height,1,D3DUSAGE_RENDERTARGET,source.Format,D3DPOOL_DEFAULT,&s.mirrorTexture,nullptr);
        if(FAILED(hr)){
            char buf[192]{};std::snprintf(buf,sizeof(buf),"Desktop mirror WARN: CreateTexture(%ux%u fmt=%u) hr=0x%08lX",
                unsigned(source.Width),unsigned(source.Height),unsigned(source.Format),static_cast<unsigned long>(hr));
            WriteBridgeDiagThrottled(buf);return false;
        }
        s.mirrorTextureDescription=source;
    }
    if(s.eyes[0]){
        ComPtr<IDirect3DSurface9> first;
        HRESULT hr=s.mirrorTexture->GetSurfaceLevel(0,&first);
        if(FAILED(hr))return false;
        hr=s.device->StretchRect(s.eyes[0].Get(),nullptr,first.Get(),nullptr,D3DTEXF_NONE);
        if(FAILED(hr)){
            char buf[160]{};std::snprintf(buf,sizeof(buf),"Desktop mirror WARN: eye->mirrorTexture StretchRect hr=0x%08lX",static_cast<unsigned long>(hr));
            WriteBridgeDiagThrottled(buf);return false;
        }
    }
    texture=s.mirrorTexture;return true;
}

bool MirrorQuad(IDirect3DSurface9* back,const D3DSURFACE_DESC& target,const D3DSURFACE_DESC& source,const RECT& crop,bool useCached){
    ComPtr<IDirect3DTexture9> texture;
    if(useCached){if(!s.mirrorTexture)return false;texture=s.mirrorTexture;}
    else if(!MirrorTexture(source,texture))return false;
    MirrorDeviceState saved;if(!saved.Capture())return false;
    const HRESULT beginHr=s.device->BeginScene();
    if(FAILED(beginHr)){
        char buf[160]{};std::snprintf(buf,sizeof(buf),"Desktop mirror WARN: MirrorQuad BeginScene hr=0x%08lX",static_cast<unsigned long>(beginHr));
        WriteBridgeDiagThrottled(buf);return false;
    }
    auto* d=s.device.Get();bool okay=true;
    auto set=[&](HRESULT hr){if(FAILED(hr))okay=false;};
    set(d->SetDepthStencilSurface(nullptr));for(UINT i=1;i<saved.count;++i)if(saved.colors[i])set(d->SetRenderTarget(i,nullptr));
    set(d->SetRenderTarget(0,back));const D3DVIEWPORT9 viewport{0,0,target.Width,target.Height,0,1};set(d->SetViewport(&viewport));
    set(d->SetVertexShader(nullptr));set(d->SetPixelShader(nullptr));set(d->SetFVF(D3DFVF_XYZRHW|D3DFVF_TEX1));
    set(d->SetTexture(0,texture.Get()));set(d->SetTexture(1,nullptr));
    for(const auto& setting:mirrorRenderSettings)set(d->SetRenderState(setting.state,
        setting.state==D3DRS_MULTISAMPLEANTIALIAS?DWORD(target.MultiSampleType!=D3DMULTISAMPLE_NONE?TRUE:FALSE):setting.value));
    for(const auto& setting:mirrorStageSettings)set(d->SetTextureStageState(setting.stage,setting.state,setting.value));
    const DWORD linear=D3DPTFILTERCAPS_MINFLINEAR|D3DPTFILTERCAPS_MAGFLINEAR;
    const D3DTEXTUREFILTERTYPE quadFilter=(s.mirrorTextureFilterCaps&linear)==linear?D3DTEXF_LINEAR:D3DTEXF_POINT;
    for(const auto& setting:mirrorSamplerSettings)set(d->SetSamplerState(0,setting.state,
        setting.state==D3DSAMP_MINFILTER||setting.state==D3DSAMP_MAGFILTER?DWORD(quadFilter):setting.value));
    struct Vertex {float x,y,z,rhw,u,v;};
    const float u0=float(crop.left)/source.Width,u1=float(crop.right)/source.Width,v0=float(crop.top)/source.Height,v1=float(crop.bottom)/source.Height;
    const float right=float(target.Width)-0.5f,bottom=float(target.Height)-0.5f;
    const Vertex vertices[]={{-0.5f,-0.5f,0,1,u0,v0},{right,-0.5f,0,1,u1,v0},{-0.5f,bottom,0,1,u0,v1},{right,bottom,0,1,u1,v1}};
    if(okay)okay=SUCCEEDED(d->DrawPrimitiveUP(D3DPT_TRIANGLESTRIP,2,vertices,sizeof(Vertex)));
    const auto end=d->EndScene();if(FAILED(end))okay=false;
    const bool restored=saved.Restore();
    if(!restored||FAILED(end)){
        ++s.mirrorStateFailures;
        char buf[192]{};std::snprintf(buf,sizeof(buf),"Desktop mirror FAIL: MirrorQuad restore=%d endHr=0x%08lX",int(restored),static_cast<unsigned long>(end));
        WriteBridgeDiagThrottled(buf);
        return false;
    }
    return okay;
}

bool TryStretchBlit(IDirect3DSurface9* src,const RECT& crop,IDirect3DSurface9* dst,HRESULT& outHr){
    outHr=s.device->StretchRect(src,&crop,dst,nullptr,s.mirrorFilter);
    if(SUCCEEDED(outHr))return true;
    if(s.mirrorFilter!=D3DTEXF_POINT){
        outHr=s.device->StretchRect(src,&crop,dst,nullptr,D3DTEXF_POINT);
        if(SUCCEEDED(outHr))return true;
    }
    if(s.mirrorFilter!=D3DTEXF_NONE){
        outHr=s.device->StretchRect(src,&crop,dst,nullptr,D3DTEXF_NONE);
        if(SUCCEEDED(outHr))return true;
    }
    return false;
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

    const char* pathUsed="none";
    bool ok=false;
    HRESULT lastStretchHr=S_OK;

    // 1. Copy freshly rendered eye 0 into persistent mirrorTexture (so intermediate desktop ticks stay mirrored).
    ComPtr<IDirect3DTexture9> tex;
    const bool hasTex=useCached?(s.mirrorTexture!=nullptr):MirrorTexture(source,tex);

    // 2. Primary: Universal bilinear MirrorQuad (real BeginScene/DrawPrimitiveUP/EndScene pass onto backbuffer —
    //    ensures D3D9On12/DWM/drivers always treat the backbuffer as freshly rendered, and handles MSAA/X8R8G8B8/HDR cleanly!).
    if(hasTex){
        if(MirrorQuad(back.Get(),desc,source,crop,true)){
            ok=true;pathUsed="MirrorQuad";
        }
    }

    // 3. Fallback: StretchRect if MirrorQuad failed for any reason on non-MSAA backbuffers.
    if(!ok&&desc.MultiSampleType==D3DMULTISAMPLE_NONE){
        if(hasTex&&s.mirrorCanStretchTex&&s.mirrorTexture){
            ComPtr<IDirect3DSurface9> srcSurf;
            if(SUCCEEDED(s.mirrorTexture->GetSurfaceLevel(0,&srcSurf))&&TryStretchBlit(srcSurf.Get(),crop,back.Get(),lastStretchHr)){
                ok=true;pathUsed="StretchRectTex";
            }
        }
        if(!ok&&!useCached&&s.eyes[0]&&TryStretchBlit(s.eyes[0].Get(),crop,back.Get(),lastStretchHr)){
            ok=true;pathUsed="StretchRectEye";
        }
    }

    s.mirrorReady=ok;
    if(ok){
        s.mirrorDescription=desc;
        s.lastMirrorPath=pathUsed;
        ++s.mirrorFrames;
        if(!s.loggedFirstMirror){
            s.loggedFirstMirror=true;
            char buf[200]{};
            std::snprintf(buf,sizeof(buf),"Desktop mirror active (%ux%u fmt=%u msaa=%u path=%s).",
                unsigned(desc.Width),unsigned(desc.Height),unsigned(desc.Format),unsigned(desc.MultiSampleType),pathUsed);
            WriteBridgeLog(buf);
        }
    }else{
        char buf[256]{};
        std::snprintf(buf,sizeof(buf),"Desktop mirror FAIL: back=%ux%u fmt=%u msaa=%u src=%ux%u hasTex=%d canStretchTex=%d stretchHr=0x%08lX",
            unsigned(desc.Width),unsigned(desc.Height),unsigned(desc.Format),unsigned(desc.MultiSampleType),
            unsigned(source.Width),unsigned(source.Height),int(hasTex),int(s.mirrorCanStretchTex),
            static_cast<unsigned long>(lastStretchHr));
        WriteBridgeDiagThrottled(buf);
    }
}

std::uint32_t SampleSurfaceCenterPixel(IDirect3DSurface9* surf,const D3DSURFACE_DESC& desc) noexcept {
    if(!s.device||!surf||desc.MultiSampleType!=D3DMULTISAMPLE_NONE||!desc.Width||!desc.Height)return 0xDEAD0001u;
    if(desc.Format!=D3DFMT_A8R8G8B8&&desc.Format!=D3DFMT_X8R8G8B8)return 0xDEAD0002u;
    ComPtr<IDirect3DSurface9> sys;
    if(FAILED(s.device->CreateOffscreenPlainSurface(desc.Width,desc.Height,desc.Format,D3DPOOL_SYSTEMMEM,&sys,nullptr)))return 0xDEAD0003u;
    if(FAILED(s.device->GetRenderTargetData(surf,sys.Get())))return 0xDEAD0004u;
    D3DLOCKED_RECT lr{};
    if(FAILED(sys->LockRect(&lr,nullptr,D3DLOCK_READONLY)))return 0xDEAD0005u;
    const auto* row=reinterpret_cast<const std::uint32_t*>(reinterpret_cast<const std::uint8_t*>(lr.pBits)+(desc.Height/2)*lr.Pitch);
    const std::uint32_t px=row[desc.Width/2];
    sys->UnlockRect();
    return px;
}

void Reap(){
    if(s.stage!=Stage::Feedback)return;
    const auto outcome=s.channel.PollOutcome();
    if(outcome==ipc::Outcome::Pending)return;
    const bool consumed=outcome==ipc::Outcome::Consumed;
    const bool orphaned=s.ticketOrphaned;
    s.ticketOrphaned=false;
    s.stage=Stage::Idle;
    if(!orphaned&&!s.transfer.PairConsumed(s.ticket,consumed)){ReleaseDeviceResources();return;}
}

void Skip(){
    const auto result=s.channel.Skip();
    if(result==ipc::ChannelResult::Busy){s.stage=Stage::Skip;return;}
    if(result==ipc::ChannelResult::Closed){Close();return;}
    s.stage=Stage::Idle;
}
}

bool StartEyeBridge(const wchar_t* token,bool suppressDesktop,bool blitDesktopMirror){
    WriteBridgeLog("StartEyeBridge connecting to KFVRXrHost IPC channel...");
    if(!s.channel.ConnectProducer(token)){
        WriteBridgeLog("StartEyeBridge FAIL: ConnectProducer returned false.");
        return false;
    }
    s.suppressDesktop=suppressDesktop;s.blitDesktopMirror=blitDesktopMirror;s.stop=false;s.closed=false;
    char connBuf[160]{};
    std::snprintf(connBuf,sizeof(connBuf),"StartEyeBridge connected (skipDesktop3rdView=%d inGameBlit=%d).",int(suppressDesktop),int(blitDesktopMirror));
    WriteBridgeLog(connBuf);
    return true;
}
void InstallVaReserveDiagHook() noexcept {try{
    if(gVirtualAllocOrig)return;
    HMODULE mod=GetModuleHandleW(L"kernelbase.dll");
    void* target=mod?reinterpret_cast<void*>(GetProcAddress(mod,"VirtualAlloc")):nullptr;
    if(!target){
        mod=GetModuleHandleW(L"kernel32.dll");
        target=mod?reinterpret_cast<void*>(GetProcAddress(mod,"VirtualAlloc")):nullptr;
    }
    if(target&&MH_CreateHook(target,reinterpret_cast<void*>(&VirtualAllocDiagHook),reinterpret_cast<void**>(&gVirtualAllocOrig))==MH_OK){
        MH_EnableHook(target);
    }
}catch(...){}}
void SetEyeBridgeDeviceReleaseHook(DeviceReleaseHook fn) noexcept { s.deviceReleaseHook=fn; }
void RequestSafeD3D9Flush(const char* why) noexcept {
    s.pendingFlushReason=why?why:"requested";
    s.pendingSafeFlush.store(true,std::memory_order_release);
}
bool ConsumePendingSafeD3D9Flush() noexcept {
    if(!s.pendingSafeFlush.exchange(false,std::memory_order_acq_rel))return false;
    char buf[192]{};
    std::snprintf(buf,sizeof(buf),"Executing post-Present safe UD3D9RenderDevice::Flush (%s, availVA=%uMB).",
        s.pendingFlushReason?s.pendingFlushReason:"?",AvailableVirtualMB());
    WriteBridgeLog(buf);
    return true;
}
void BridgeLogLine(const char* line) noexcept { WriteBridgeLog(line); }
bool EyeBridgeStateUnsafe() noexcept {return s.unsafeRenderFailures!=0||s.mirrorStateFailures!=0;}
bool EyeBridgeSkipDesktopRender() noexcept {
    if(!s.suppressDesktop||s.closed.load(std::memory_order_acquire)||s.stop.load(std::memory_order_acquire))return false;
    if(s.blitDesktopMirror)return s.mirrorReady;
    return s.allocated.width>0&&s.allocated.height>0;
}
bool EyeBridgeDesktopReady() noexcept {return s.suppressDesktop&&s.blitDesktopMirror&&s.mirrorReady&&!s.closed.load(std::memory_order_acquire)&&!s.stop.load(std::memory_order_acquire);}

bool EyeBridgeDirectPresent(void* viewportHwnd,int vpW,int vpH) noexcept {try{
    if(!s.device||!s.suppressDesktop||!s.mirrorReady||s.closed.load(std::memory_order_acquire))return false;
    const bool logNow=!s.loggedFirstPresent||(!s.loggedFrame60Diag&&s.mirrorFrames>=60);
    std::uint32_t eyePx=0,backPx=0;
    if(logNow&&s.mirrorFrames>=60){
        ComPtr<IDirect3DSurface9> back,mirSurf;
        D3DSURFACE_DESC bdesc{};
        if(SUCCEEDED(s.device->GetBackBuffer(0,0,D3DBACKBUFFER_TYPE_MONO,&back))&&SUCCEEDED(back->GetDesc(&bdesc)))
            backPx=SampleSurfaceCenterPixel(back.Get(),bdesc);
        if(s.mirrorTexture&&SUCCEEDED(s.mirrorTexture->GetSurfaceLevel(0,&mirSurf)))
            eyePx=SampleSurfaceCenterPixel(mirSurf.Get(),s.mirrorTextureDescription);
    }
    HWND hwnd=static_cast<HWND>(viewportHwnd);
    const HRESULT hr=s.device->Present(nullptr,nullptr,nullptr,nullptr);
    if(SUCCEEDED(hr)&&hwnd&&IsWindow(hwnd))ValidateRect(hwnd,nullptr);
    if(logNow){
        RECT cr{};if(hwnd&&IsWindow(hwnd))GetClientRect(hwnd,&cr);
        const int vis=(hwnd&&IsWindow(hwnd))?int(IsWindowVisible(hwnd)):-1;
        const int ico=(hwnd&&IsWindow(hwnd))?int(IsIconic(hwnd)):-1;
        char buf[320]{};
        if(s.mirrorFrames>=60){
            s.loggedFrame60Diag=true;
            std::snprintf(buf,sizeof(buf),
                "Desktop DirectPresent diag (frame=%llu): hr=0x%08lX hwnd=0x%p vis=%d iconic=%d client=%ldx%ld vp=%dx%d back=%ux%u path=%s eyePx=0x%08X backPx=0x%08X",
                static_cast<unsigned long long>(s.mirrorFrames),static_cast<unsigned long>(hr),viewportHwnd,
                vis,ico,cr.right-cr.left,cr.bottom-cr.top,vpW,vpH,
                unsigned(s.mirrorDescription.Width),unsigned(s.mirrorDescription.Height),
                s.lastMirrorPath,eyePx,backPx);
        }else{
            s.loggedFirstPresent=true;
            std::snprintf(buf,sizeof(buf),
                "Desktop DirectPresent first: hr=0x%08lX hwnd=0x%p vis=%d iconic=%d client=%ldx%ld vp=%dx%d back=%ux%u path=%s",
                static_cast<unsigned long>(hr),viewportHwnd,vis,ico,cr.right-cr.left,cr.bottom-cr.top,
                vpW,vpH,unsigned(s.mirrorDescription.Width),unsigned(s.mirrorDescription.Height),s.lastMirrorPath);
        }
        WriteBridgeLog(buf);
    }
    if(FAILED(hr)){
        char errBuf[160]{};
        std::snprintf(errBuf,sizeof(errBuf),"Desktop DirectPresent FAIL: hr=0x%08lX (falling back to stock Present)",static_cast<unsigned long>(hr));
        WriteBridgeDiagThrottled(errBuf);
        return false;
    }
    return true;
}catch(...){return false;}}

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

bool SendEyeBridgePostProcess(const runtime::PostProcessParams& params) noexcept {
    if(s.closed.load(std::memory_order_acquire)||s.stop.load(std::memory_order_acquire))return false;
    if(s.thread&&s.thread!=GetCurrentThreadId())return false;
    return s.channel.SendPostProcess(params)==ipc::ChannelResult::Ok;
}

void StopEyeBridge() noexcept{s.stop.store(true,std::memory_order_release);}
bool EyeBridgeClosed() noexcept{return s.closed.load(std::memory_order_acquire);}

void EyeBridgeOnLevelTravel() noexcept {try{
    if(s.closed.load(std::memory_order_acquire))return;
    if(s.thread&&s.thread!=GetCurrentThreadId())return;
    s.channel.SendPostProcess({});
    // Release UE2's default-pool stereo FAuxRenderTargets + evict D3D9POOL_MANAGED textures
    // across map travel WITHOUT destroying & recreating D3D9GpuPair's ID3D12CommandQueue
    // (recreating D3D12 command queues leaks +64-128 MB of 32-bit MEM_RESERVE arenas per
    // map load on NVIDIA D3D9On12 drivers!).
    for(auto& eye:s.eyes)eye.Reset();
    s.mirrorTexture.Reset();
    if(s.transfer.GpuSelected()){
        if(!s.transfer.Drain()){
            ReleaseDeviceResources();
        }else{
            if(s.deviceReleaseHook)s.deviceReleaseHook();
            s.mirrorReady=false;
            s.desktopReplacedPending=false;
            if(s.stage==Stage::Feedback){
                s.ticketOrphaned=true;
                if(s.channel.PollOutcome()!=ipc::Outcome::Pending){s.ticketOrphaned=false;s.stage=Stage::Idle;}
            }else if(s.stage!=Stage::Idle){
                s.stage=Stage::Skip;
            }
        }
    }else{
        ReleaseDeviceResources();
    }
    if(s.device)static_cast<void>(s.device->EvictManagedResources());
    TrimDxgiDevice(s.d11.Get());
    RequestSafeD3D9Flush("level_travel");
    const unsigned avail=AvailableVirtualMB();
    s.lastLoggedAvailVa=avail;
    char buf[224]{};
    std::snprintf(buf,sizeof(buf),"Level travel: released FAuxRenderTargets, drained GPU pair, evicted D3D9 managed textures (availVA=%uMB).",avail);
    WriteBridgeLog(buf);
    if(avail<850u)LogVaBreakdown("level_travel");
}catch(...){}}

EyeBridgeResult EyeBridgeLevel(void* scene,void* ri,IDirect3DDevice9* device,EyeRenderer render,bool replaceDesktop) {try{
    if(s.closed.load(std::memory_order_acquire)||s.stop.load(std::memory_order_acquire))return EyeBridgeResult::NoPair;
    if(!s.thread)s.thread=GetCurrentThreadId();
    if(s.thread!=GetCurrentThreadId())return EyeBridgeResult::NoPair;
    if(s.device&&s.device.Get()!=device){
        // Device recreated (e.g. renderer restart): release old resources and bind new device.
        ReleaseDeviceResources();
        if(s.resetEnabled){MH_DisableHook(s.resetTarget);s.resetEnabled=false;}
        s.resetAttempted=false;
        s.device=device;
    }
    Reap();if(s.closed.load())return EyeBridgeResult::NoPair;
    if(s.stage!=Stage::Idle){
        // Reuse last VR eye mirror / skip redundant 3rd desktop render on intermediate ticks!
        if(replaceDesktop&&(s.blitDesktopMirror?(s.mirrorReady&&s.mirrorTexture!=nullptr):(s.allocated.width>0))){
            s.desktopReplacedPending=s.blitDesktopMirror;
            return EyeBridgeResult::DesktopReplaced;
        }
        return EyeBridgeResult::NoPair;
    }
    const auto taken=s.channel.TryTake(s.request);
    if(taken==ipc::ChannelResult::Closed){Close();return EyeBridgeResult::NoPair;}
    if(taken!=ipc::ChannelResult::Ok){
        if(replaceDesktop&&(s.blitDesktopMirror?(s.mirrorReady&&s.mirrorTexture!=nullptr):(s.allocated.width>0))){
            s.desktopReplacedPending=s.blitDesktopMirror;
            return EyeBridgeResult::DesktopReplaced;
        }
        return EyeBridgeResult::NoPair;
    }
    if(!ipc::Decode(s.request,s.requirements,s.tracking)||s.requirements.width>4096||s.requirements.height>4096||
       std::uint64_t(s.requirements.width)*s.requirements.height*40>768ULL*1024*1024){
        char buf[192]{};
        std::snprintf(buf,sizeof(buf),"EyeBridgeLevel SKIP: rejected frame request (%ux%u fmt=%u)",s.request.width,s.request.height,s.request.format);
        WriteBridgeDiagThrottled(buf);
        Skip();return EyeBridgeResult::NoPair;
    }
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
    if(replaceDesktop&&!s.blitDesktopMirror){
        return EyeBridgeResult::DesktopReplaced;
    }
    if(replaceDesktop&&EyeBridgeDesktopReady()&&Now()<s.request.deadlineQpc&&CurrentFocus()){
        ComPtr<IDirect3DSurface9> back;D3DSURFACE_DESC desc{};
        if(MirrorTarget(back,desc)&&SameMirrorTarget(desc)){
            s.desktopReplacedPending=true;return EyeBridgeResult::DesktopReplaced;
        }
        s.mirrorReady=false;
    }
    return EyeBridgeResult::PairReady;
}catch(...){
    // UE2's appErrorf() (e.g. CreateTexture E_OUTOFMEMORY) throws C++ `throw 1;` inside
    // FCameraSceneNode::Render. Log exact VA headroom + GErrorHist, close OpenXR cleanly,
    // and rethrow so UE2's own WinMain/Tick catches it and flushes KillingFloor.log
    // instead of hitting std::terminate() -> 0xC0000409 in KFVRRuntime.dll!
    LogUe2ExceptionState("EyeBridgeLevel");
    ++s.unsafeRenderFailures;
    Close();
    if(IsUe2CriticalError())throw;
    return EyeBridgeResult::FailedUnsafe;
}}

void EyeBridgePresent(bool worldValid,bool beforePresent) noexcept {try{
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
        if(s.stage==Stage::Publish){
            s.transfer.PairConsumed(s.ticket,false);
            Skip();
        }else if(s.stage==Stage::Prepare||s.stage==Stage::Rendered||s.stage==Stage::Skip){
            Skip();
        }else if(s.stage==Stage::Idle){
            ipc::FrameRequest req{};
            if(s.channel.TryTake(req)==ipc::ChannelResult::Ok)Skip();
        }
        return;
    }
    if(beforePresent&&s.suppressDesktop&&s.blitDesktopMirror){
        if(s.stage==Stage::Rendered&&s.eyes[0]){
            MirrorDesktop(false);s.desktopReplacedPending=false;
            if(s.mirrorStateFailures){
                WriteBridgeLog("Desktop mirror disabled after unrecoverable MirrorQuad D3D9 state failure.");
                s.suppressDesktop=false;s.mirrorReady=false;s.mirrorStateFailures=0;
            }
        }else if(s.mirrorTexture&&(s.desktopReplacedPending||s.mirrorReady)){
            MirrorDesktop(true);s.desktopReplacedPending=false;
            if(s.mirrorStateFailures){
                WriteBridgeLog("Desktop mirror disabled after unrecoverable cached MirrorQuad D3D9 state failure.");
                s.suppressDesktop=false;s.mirrorReady=false;s.mirrorStateFailures=0;
            }
        }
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
        if(result!=graphics::TransferResult::Ok){
            char buf[192]{};
            std::snprintf(buf,sizeof(buf),"Publish FAIL: transfer.Publish(%s) returned %d hr=0x%08lX",s.transfer.Backend(),int(result),static_cast<unsigned long>(s.transfer.LastError()));
            WriteBridgeDiagThrottled(buf);
            ReleaseDeviceResources();Skip();return;
        }
        if(!s.loggedFirstPublish){
            s.loggedFirstPublish=true;
            char buf[160]{};
            std::snprintf(buf,sizeof(buf),"First stereo eye pair published to OpenXR (%ux%u via %s).",s.allocated.width,s.allocated.height,s.transfer.Backend());
            WriteBridgeLog(buf);
        }
        s.stage=Stage::Publish;
        WatchdogCheckVA();
    }
    if(s.stage==Stage::Publish){
        const auto result=s.channel.Publish(s.transfer.Descriptor(),s.ticket);
        if(result==ipc::ChannelResult::Busy)return;
        if(result==ipc::ChannelResult::Ok){s.stage=Stage::Feedback;return;}
        {
            const auto d=s.transfer.Descriptor();
            char buf[288]{};
            std::snprintf(buf,sizeof(buf),
                "ChannelPublish FAIL: res=%d validDesc=%d validTkt=%d match=%d d=(%ux%u fmt=%u r0=%u luid=%lu:%ld) req=(%ux%u fmt=%u luid=%lu:%ld)",
                int(result),int(graphics::Valid(d)),int(graphics::Valid(s.ticket,d)),
                int(runtime::PairMatchesFrame(s.requirements,s.tracking,d,s.ticket)),
                d.width,d.height,d.format,d.reserved[0],static_cast<unsigned long>(d.adapterLow),static_cast<long>(d.adapterHigh),
                s.requirements.width,s.requirements.height,s.requirements.format,static_cast<unsigned long>(s.requirements.adapterLow),static_cast<long>(s.requirements.adapterHigh));
            WriteBridgeDiagThrottled(buf);
        }
        s.transfer.PairConsumed(s.ticket,false);
        if(result==ipc::ChannelResult::Closed){Close();return;}
        Skip();
    }
}catch(...){Close();}}

}
