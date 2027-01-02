#include <iostream>
#include "kfvr/xr/OpenXrHost.h"
#include "kfvr/graphics/D3D11SharedPair.h"
#include <Windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <wrl/client.h>
#define XR_NO_PROTOTYPES
#define XR_USE_GRAPHICS_API_D3D11
#include <openxr/openxr_platform.h>
#include "Actions.h"
#include "LoadingPlate.h"
#include "CasUpscaler.h"
#include "DesktopMirrorWindow.h"
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <stdexcept>
#include <vector>

namespace kfvr::xr {
using Microsoft::WRL::ComPtr;
namespace {
#define XR_FUNCTIONS(F) \
 F(DestroyInstance) F(GetInstanceProperties) F(GetSystem) F(GetSystemProperties) \
 F(GetD3D11GraphicsRequirementsKHR) F(EnumerateViewConfigurationViews) F(EnumerateEnvironmentBlendModes) \
 F(CreateSession) F(DestroySession) F(PollEvent) F(BeginSession) F(EndSession) F(RequestExitSession) \
 F(CreateReferenceSpace) F(DestroySpace) F(LocateSpace) F(LocateViews) \
 F(EnumerateSwapchainFormats) F(CreateSwapchain) F(DestroySwapchain) F(EnumerateSwapchainImages) \
 F(AcquireSwapchainImage) F(WaitSwapchainImage) F(ReleaseSwapchainImage) F(WaitFrame) F(BeginFrame) F(EndFrame)
struct Api {
    PFN_xrGetInstanceProcAddr get=nullptr;
#define FIELD(name) PFN_xr##name name=nullptr;
    XR_FUNCTIONS(FIELD)
#undef FIELD
    template<class T>void Load(XrInstance instance,const char* name,T& function){
        PFN_xrVoidFunction raw=nullptr;const auto result=get(instance,name,&raw);
        if(XR_FAILED(result)||!raw)throw std::runtime_error(std::string("Cannot resolve ")+name);
        function=reinterpret_cast<T>(raw);
    }
    void LoadInstance(XrInstance instance){
#define LOAD(name) Load(instance,"xr" #name,name);
        XR_FUNCTIONS(LOAD)
#undef LOAD
    }
};
void Check(XrResult result,const char* operation){if(XR_FAILED(result))throw std::runtime_error(std::string(operation)+" XrResult="+std::to_string(result));}
void Hr(HRESULT result,const char* operation){if(FAILED(result))throw std::runtime_error(std::string(operation)+" HRESULT="+std::to_string(std::uint32_t(result)));}
void Require(bool okay,const char* message){if(!okay)throw std::runtime_error(message);}
math::Pose Pose(const XrPosef& pose){return {{pose.position.x,pose.position.y,pose.position.z},{pose.orientation.x,pose.orientation.y,pose.orientation.z,pose.orientation.w}};}
struct Host {
    Api api;
    Actions actions;IInputConsumer* inputConsumer=nullptr;
    HMODULE loader=nullptr;
    XrInstance instance=XR_NULL_HANDLE;
    XrSystemId system=XR_NULL_SYSTEM_ID;
    XrSession session=XR_NULL_HANDLE;
    XrSpace local=XR_NULL_HANDLE,headSpace=XR_NULL_HANDLE;
    XrSessionState sessionState=XR_SESSION_STATE_UNKNOWN;
    std::array<XrSwapchain,2> swapchains{};
    std::array<std::vector<XrSwapchainImageD3D11KHR>,2> images;
    std::array<bool,2> acquired{},waited{};
    XrSwapchain loadingSwapchain=XR_NULL_HANDLE;
    XrPosef loadingQuadPose{{0,0,0,1},{0,0,-2.2f}};
    bool loadingQuadAnchored=false;
    unsigned swapWidth=0,swapHeight=0,casSharpness=50;
    CasUpscaler casUpscaler;
    DesktopMirrorWindow desktopMirror;
    bool desktopMirrorPresented=false;
    ComPtr<ID3D11Device> device;
    ComPtr<ID3D11DeviceContext> context;
    graphics::D3D11PairConsumer consumer;
    graphics::TextureDescriptor openedDescriptor{};
    runtime::RetainedProjection retained;
    std::array<XrCompositionLayerProjectionView,2> retainedViews{};
    std::uint64_t emptyRun=0;
    HostReport& report;
    bool running=false,exit=false,frameOpen=false,referenceValid=false,startupRecenterComplete=false,logPoses=true,viveTrackerSupported=false;
    XrSessionState prevSessionState=XR_SESSION_STATE_UNKNOWN;
    XrTime frameTime=0;
    std::vector<XrTime> spaceChanges;
    math::Pose referenceHead{};
    std::uint64_t trackingGeneration=0,spaceGeneration=1;
    unsigned poseLogSamples=0;
    explicit Host(HostReport& r):report(r){}
    ~Host(){
        AbortFrame();desktopMirror.Reset();casUpscaler.Reset();consumer.Reset();
        if(inputConsumer)inputConsumer->Input({});actions.Reset();
        if(loadingSwapchain&&api.DestroySwapchain)api.DestroySwapchain(loadingSwapchain);
        for(auto chain:swapchains)if(chain&&api.DestroySwapchain)api.DestroySwapchain(chain);
        if(headSpace&&api.DestroySpace)api.DestroySpace(headSpace);
        if(local&&api.DestroySpace)api.DestroySpace(local);
        if(session&&api.DestroySession)api.DestroySession(session);
        context.Reset();device.Reset();
        if(instance&&api.DestroyInstance)api.DestroyInstance(instance);
        if(loader)FreeLibrary(loader);
    }
    void AbortFrame()noexcept {
        for(unsigned eye=0;eye<2;++eye)if(waited[eye]&&api.ReleaseSwapchainImage){
            XrSwapchainImageReleaseInfo release{XR_TYPE_SWAPCHAIN_IMAGE_RELEASE_INFO};
            api.ReleaseSwapchainImage(swapchains[eye],&release);waited[eye]=acquired[eye]=false;
        }
        if(frameOpen&&api.EndFrame){
            XrFrameEndInfo end{XR_TYPE_FRAME_END_INFO};end.displayTime=frameTime;end.environmentBlendMode=XR_ENVIRONMENT_BLEND_MODE_OPAQUE;
            api.EndFrame(session,&end);frameOpen=false;
        }
    }
    void Initialize(const HostOptions& options){
        inputConsumer=options.inputConsumer;
        Require(options.loaderPath.is_absolute(),"OpenXR loader requires an absolute path");
        loader=LoadLibraryExW(options.loaderPath.c_str(),nullptr,LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);
        Require(loader!=nullptr,"Cannot load the local x64 OpenXR loader");
        api.get=reinterpret_cast<PFN_xrGetInstanceProcAddr>(GetProcAddress(loader,"xrGetInstanceProcAddr"));
        Require(api.get!=nullptr,"OpenXR loader has no xrGetInstanceProcAddr");
        PFN_xrEnumerateInstanceExtensionProperties enumerate=nullptr;api.Load(XR_NULL_HANDLE,"xrEnumerateInstanceExtensionProperties",enumerate);
        uint32_t count=0;Check(enumerate(nullptr,0,&count,nullptr),"Enumerate extension count");Require(count<=4096,"Invalid OpenXR extension count");
        std::vector<XrExtensionProperties> extensions(count,{XR_TYPE_EXTENSION_PROPERTIES});
        Check(enumerate(nullptr,count,&count,extensions.data()),"Enumerate extensions");
        bool d3d11=false,viveTrackerExt=false;
        for(const auto& extension:extensions){
            d3d11|=std::strcmp(extension.extensionName,XR_KHR_D3D11_ENABLE_EXTENSION_NAME)==0;
            viveTrackerExt|=std::strcmp(extension.extensionName,XR_HTCX_VIVE_TRACKER_INTERACTION_EXTENSION_NAME)==0;
        }
        Require(d3d11,"Active runtime does not expose XR_KHR_D3D11_enable");
        PFN_xrCreateInstance create=nullptr;api.Load(XR_NULL_HANDLE,"xrCreateInstance",create);
        XrInstanceCreateInfo info{XR_TYPE_INSTANCE_CREATE_INFO};
        strcpy_s(info.applicationInfo.applicationName,"KFVR KFVR Host");strcpy_s(info.applicationInfo.engineName,"KFVR Modular");
        info.applicationInfo.applicationVersion=1;info.applicationInfo.engineVersion=1;
        // 2142 compatibility lesson: core 1.0 + advertised extensions, not an
        // unnecessary 1.1 requirement merely because the headers are newer.
        info.applicationInfo.apiVersion=XR_MAKE_VERSION(1,0,0);
        std::vector<const char*> enabled={XR_KHR_D3D11_ENABLE_EXTENSION_NAME};
        if(viveTrackerExt)enabled.push_back(XR_HTCX_VIVE_TRACKER_INTERACTION_EXTENSION_NAME);
        info.enabledExtensionCount=std::uint32_t(enabled.size());info.enabledExtensionNames=enabled.data();
        Check(create(&info,&instance),"Create OpenXR instance");report.instanceCreated=true;api.LoadInstance(instance);
        viveTrackerSupported=viveTrackerExt;
        XrInstanceProperties props{XR_TYPE_INSTANCE_PROPERTIES};Check(api.GetInstanceProperties(instance,&props),"Runtime properties");report.runtimeName=props.runtimeName;
        XrSystemGetInfo systemInfo{XR_TYPE_SYSTEM_GET_INFO};systemInfo.formFactor=XR_FORM_FACTOR_HEAD_MOUNTED_DISPLAY;
        Check(api.GetSystem(instance,&systemInfo,&system),"Find HMD system");report.systemAvailable=true;
        XrSystemProperties systemProps{XR_TYPE_SYSTEM_PROPERTIES};Check(api.GetSystemProperties(instance,system,&systemProps),"System properties");report.systemName=systemProps.systemName;
        XrGraphicsRequirementsD3D11KHR graphics{XR_TYPE_GRAPHICS_REQUIREMENTS_D3D11_KHR};
        Check(api.GetD3D11GraphicsRequirementsKHR(instance,system,&graphics),"D3D11 graphics requirements");
        report.requirements.adapterLow=graphics.adapterLuid.LowPart;report.requirements.adapterHigh=graphics.adapterLuid.HighPart;report.minimumFeatureLevel=graphics.minFeatureLevel;
        std::array<XrViewConfigurationView,2> viewInfo{{{XR_TYPE_VIEW_CONFIGURATION_VIEW},{XR_TYPE_VIEW_CONFIGURATION_VIEW}}};
        Check(api.EnumerateViewConfigurationViews(instance,system,XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO,2,&count,viewInfo.data()),"Stereo view configuration");
        Require(count==2,"Runtime must expose two primary stereo views");
        auto& req=report.requirements;req.width=(std::max)(viewInfo[0].recommendedImageRectWidth,viewInfo[1].recommendedImageRectWidth);
        req.height=(std::max)(viewInfo[0].recommendedImageRectHeight,viewInfo[1].recommendedImageRectHeight);
        for(const auto& view:viewInfo)Require(req.width&&req.height&&req.width<=view.maxImageRectWidth&&req.height<=view.maxImageRectHeight,"Incompatible per-eye image sizes");
        Require(options.renderScalePercent>=25&&options.renderScalePercent<=100,"Eye render scale must be 25..100 percent");
        casSharpness=(std::min)(100u,options.casSharpnessPercent);
        auto nativeW=req.width,nativeH=req.height;
        if(nativeW>4096u||nativeH>4096u){
            const double factor=(std::min)(4096.0/double(nativeW),4096.0/double(nativeH));
            nativeW=(std::max)(64u,static_cast<unsigned>(double(nativeW)*factor)&~3u);
            nativeH=(std::max)(64u,static_cast<unsigned>(double(nativeH)*factor)&~3u);
        }
        if(options.renderScalePercent!=100){req.width=(std::max)(64u,(req.width*options.renderScalePercent/100)&~3u);req.height=(std::max)(64u,(req.height*options.renderScalePercent/100)&~3u);}
        if(options.probeOnly)return;
        const auto unscaledW=req.width,unscaledH=req.height;
        // Clamp extreme runtime supersampling cleanly to a safe 32-bit D3D9On12 eye pixel budget
        // (<= 5.2M pixels per eye, e.g. ~2208x2348 on VD Godlike / ~2196x2364 on SteamVR Oculus),
        // letting 64-bit AMD FidelityFX CAS sharpen cleanly to full native HMD resolution while
        // cutting NVIDIA 32-bit D3D12 MEM_RESERVE pressure by ~48% (~800+ MB VA headroom gained!).
        constexpr double kMax32BitEyePixels=5200000.0;
        if(req.width>4096u||req.height>4096u||double(req.width)*double(req.height)>kMax32BitEyePixels){
            const double dimFactor=(std::min)(4096.0/double(req.width),4096.0/double(req.height));
            const double pxFactor=std::sqrt(kMax32BitEyePixels/(double(req.width)*double(req.height)));
            const double factor=(std::min)(dimFactor,pxFactor);
            req.width=(std::max)(64u,static_cast<unsigned>(double(req.width)*factor)&~3u);
            req.height=(std::max)(64u,static_cast<unsigned>(double(req.height)*factor)&~3u);
        }
        std::cerr<<"xr_runtime="<<report.runtimeName<<" system="<<report.systemName
                 <<" eye="<<req.width<<"x"<<req.height<<" (requested="<<unscaledW<<"x"<<unscaledH
                 <<" native="<<nativeW<<"x"<<nativeH<<" scale="<<options.renderScalePercent
                 <<"% cas="<<casSharpness<<"%) luid="<<req.adapterLow<<":"<<req.adapterHigh<<std::endl;
        Require(req.width<=4096&&req.height<=4096,"Runtime eye dimensions exceed the D3D9 bridge limits");
        std::array<XrEnvironmentBlendMode,16> modes{};
        Check(api.EnumerateEnvironmentBlendModes(instance,system,XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO,UINT(modes.size()),&count,modes.data()),"Environment blend modes");
        Require(count<=modes.size()&&std::find(modes.begin(),modes.begin()+count,XR_ENVIRONMENT_BLEND_MODE_OPAQUE)!=modes.begin()+count,"Opaque HMD presentation required");
        ComPtr<IDXGIFactory1> factory;Hr(CreateDXGIFactory1(IID_PPV_ARGS(&factory)),"DXGI factory");ComPtr<IDXGIAdapter1> selected;
        DXGI_ADAPTER_DESC1 selectedDesc{};
        const bool anyAdapter=(graphics.adapterLuid.LowPart==0&&graphics.adapterLuid.HighPart==0);
        SIZE_T bestVram=0;
        for(UINT index=0;;++index){ComPtr<IDXGIAdapter1> candidate;const auto result=factory->EnumAdapters1(index,&candidate);
            if(result==DXGI_ERROR_NOT_FOUND)break;Hr(result,"Enumerate graphics adapter");DXGI_ADAPTER_DESC1 desc{};Hr(candidate->GetDesc1(&desc),"Graphics adapter properties");
            if(!anyAdapter){
                if(desc.AdapterLuid.LowPart==graphics.adapterLuid.LowPart&&desc.AdapterLuid.HighPart==graphics.adapterLuid.HighPart){selected=candidate;selectedDesc=desc;break;}
            }else if((desc.Flags&DXGI_ADAPTER_FLAG_SOFTWARE)==0){
                if(!selected||desc.DedicatedVideoMemory>bestVram){selected=candidate;selectedDesc=desc;bestVram=desc.DedicatedVideoMemory;}
            }
        }
        if(!selected&&anyAdapter){
            ComPtr<IDXGIAdapter1> fallback;
            if(SUCCEEDED(factory->EnumAdapters1(0,&fallback))&&SUCCEEDED(fallback->GetDesc1(&selectedDesc)))selected=fallback;
        }
        Require(bool(selected),"OpenXR-required graphics adapter not found");
        if(anyAdapter){
            req.adapterLow=selectedDesc.AdapterLuid.LowPart;
            req.adapterHigh=selectedDesc.AdapterLuid.HighPart;
            std::cerr<<"xr_adapter_fallback=luid_0_0 selected_luid="<<req.adapterLow<<":"<<req.adapterHigh
                     <<" vram_mb="<<(selectedDesc.DedicatedVideoMemory/(1024*1024))<<std::endl;
        }
        std::vector<D3D_FEATURE_LEVEL> levels;for(auto level:{D3D_FEATURE_LEVEL_11_1,D3D_FEATURE_LEVEL_11_0})if(level>=graphics.minFeatureLevel)levels.push_back(level);
        Require(!levels.empty(),"Runtime requires an unsupported D3D11 feature level");D3D_FEATURE_LEVEL level{};
        Hr(D3D11CreateDevice(selected.Get(),D3D_DRIVER_TYPE_UNKNOWN,nullptr,D3D11_CREATE_DEVICE_BGRA_SUPPORT,levels.data(),UINT(levels.size()),D3D11_SDK_VERSION,&device,&level,&context),"Create XR graphics device");
        XrGraphicsBindingD3D11KHR binding{XR_TYPE_GRAPHICS_BINDING_D3D11_KHR};binding.device=device.Get();
        XrSessionCreateInfo sessionInfo{XR_TYPE_SESSION_CREATE_INFO};sessionInfo.next=&binding;sessionInfo.systemId=system;
        Check(api.CreateSession(instance,&sessionInfo,&session),"Create OpenXR session");report.sessionCreated=true;
        actions.Start(api.get,instance,session,viveTrackerSupported);report.suggestedControllerProfiles=actions.suggestedProfiles;
        std::cerr<<"xr_fbt_vive_trackers="<<(actions.viveTrackersEnabled?"enabled":(viveTrackerSupported?"ext_advertised_bind_skipped":"unavailable"))<<std::endl;
        XrReferenceSpaceCreateInfo spaceInfo{XR_TYPE_REFERENCE_SPACE_CREATE_INFO};spaceInfo.poseInReferenceSpace.orientation.w=1;spaceInfo.referenceSpaceType=XR_REFERENCE_SPACE_TYPE_LOCAL;
        Check(api.CreateReferenceSpace(session,&spaceInfo,&local),"Create LOCAL reference space");spaceInfo.referenceSpaceType=XR_REFERENCE_SPACE_TYPE_VIEW;
        Check(api.CreateReferenceSpace(session,&spaceInfo,&headSpace),"Create VIEW reference space");
        Check(api.EnumerateSwapchainFormats(session,0,&count,nullptr),"Swapchain format count");Require(count<=4096,"Invalid swapchain format count");
        std::vector<int64_t> formats(count);Check(api.EnumerateSwapchainFormats(session,count,&count,formats.data()),"Swapchain formats");
        Require(count<=formats.size(),"Invalid returned swapchain format count");
        formats.resize(count);report.advertisedSwapchainFormats=formats;report.swapchainFormatsEnumerated=true;
        req.format=graphics::SelectSwapchainFormat(formats);
        // Emit once before swapchain creation so unsupported-format failures
        // retain the actual runtime capability list as well as the final report.
        std::cerr<<"swapchain_formats={\"advertised\":[";
        for(std::size_t i=0;i<formats.size();++i){if(i)std::cerr<<',';std::cerr<<formats[i];}
        std::cerr<<"],\"selected\":"<<req.format<<'}'<<std::endl;
        Require(req.format!=0,"Runtime has no supported RGBA8/BGRA8 swapchain format");
        const bool wantCas=(casSharpness>0)||(req.width!=nativeW)||(req.height!=nativeH);
        // Always initialize the 1-pass VR post-process/CAS pipeline so full-FOV GPU Siren acoustic
        // refraction & blur shaders work at every render scale & CAS setting (pass-through when idle).
        if(!casUpscaler.Initialize(device.Get(),req.width,req.height,DXGI_FORMAT(req.format))){
            std::cerr<<"cas_init=fallback_raw_copy"<<std::endl;
        }
        swapWidth=casUpscaler.Ready()?nativeW:req.width;
        swapHeight=casUpscaler.Ready()?nativeH:req.height;
        report.outputWidth=swapWidth;
        report.outputHeight=swapHeight;
        report.casActive=casUpscaler.Ready()&&wantCas;
        std::cerr<<"cas_active="<<(report.casActive?"true":"false")<<" output="<<swapWidth<<"x"<<swapHeight<<std::endl;
        for(unsigned eye=0;eye<2;++eye){
            XrSwapchainCreateInfo chain{XR_TYPE_SWAPCHAIN_CREATE_INFO};chain.usageFlags=XR_SWAPCHAIN_USAGE_COLOR_ATTACHMENT_BIT|XR_SWAPCHAIN_USAGE_TRANSFER_DST_BIT;
            chain.format=req.format;chain.sampleCount=1;chain.width=swapWidth;chain.height=swapHeight;chain.faceCount=chain.arraySize=chain.mipCount=1;
            Check(api.CreateSwapchain(session,&chain,&swapchains[eye]),"Create eye swapchain");
            Check(api.EnumerateSwapchainImages(swapchains[eye],0,&count,nullptr),"Eye image count");Require(count&&count<=64,"Invalid eye image count");
            images[eye].resize(count,{XR_TYPE_SWAPCHAIN_IMAGE_D3D11_KHR});
            Check(api.EnumerateSwapchainImages(swapchains[eye],count,&count,reinterpret_cast<XrSwapchainImageBaseHeader*>(images[eye].data())),"Eye images");
        }
        if(options.enableLoadingPlate){
            InitLoadingPlate(req.format);
        }
        if(options.enableDesktopMirror){
            if(desktopMirror.Initialize(device.Get())){
                std::cerr<<"desktop_mirror=ready ("<<desktopMirror.ClientWidth()<<"x"<<desktopMirror.ClientHeight()
                         <<" visible="<<(desktopMirror.Visible()?1:0)<<")"<<std::endl;
            }else{
                std::cerr<<"desktop_mirror=failed ("<<desktopMirror.LastError()<<")"<<std::endl;
            }
        }
    }
    void InitLoadingPlate(std::uint32_t format) noexcept {
        try {
            constexpr std::uint32_t plateW=1024u,plateH=512u;
            const bool isBgra=(format==87u||format==91u);
            const auto plate=GenerateLoadingPlate(plateW,plateH,isBgra);
            if(plate.pixels.empty())return;
            XrSwapchainCreateInfo chain{XR_TYPE_SWAPCHAIN_CREATE_INFO};
            chain.createFlags=XR_SWAPCHAIN_CREATE_STATIC_IMAGE_BIT;
            chain.usageFlags=XR_SWAPCHAIN_USAGE_COLOR_ATTACHMENT_BIT|XR_SWAPCHAIN_USAGE_TRANSFER_DST_BIT;
            chain.format=format;chain.sampleCount=1;chain.width=plateW;chain.height=plateH;chain.faceCount=chain.arraySize=chain.mipCount=1;
            XrSwapchain sc=XR_NULL_HANDLE;
            if(XR_FAILED(api.CreateSwapchain(session,&chain,&sc))){
                // Some runtimes dislike STATIC_IMAGE_BIT; retry as ordinary swapchain.
                chain.createFlags=0;
                if(XR_FAILED(api.CreateSwapchain(session,&chain,&sc)))return;
            }
            uint32_t cnt=0;
            if(XR_FAILED(api.EnumerateSwapchainImages(sc,0,&cnt,nullptr))||!cnt||cnt>64){api.DestroySwapchain(sc);return;}
            std::vector<XrSwapchainImageD3D11KHR> scImgs(cnt,{XR_TYPE_SWAPCHAIN_IMAGE_D3D11_KHR});
            if(XR_FAILED(api.EnumerateSwapchainImages(sc,cnt,&cnt,reinterpret_cast<XrSwapchainImageBaseHeader*>(scImgs.data())))){api.DestroySwapchain(sc);return;}
            uint32_t idx=0;XrSwapchainImageAcquireInfo acq{XR_TYPE_SWAPCHAIN_IMAGE_ACQUIRE_INFO};
            XrSwapchainImageWaitInfo wt{XR_TYPE_SWAPCHAIN_IMAGE_WAIT_INFO};wt.timeout=50000000;
            if(XR_FAILED(api.AcquireSwapchainImage(sc,&acq,&idx))||idx>=scImgs.size()){api.DestroySwapchain(sc);return;}
            if(XR_FAILED(api.WaitSwapchainImage(sc,&wt))){
                XrSwapchainImageReleaseInfo rel{XR_TYPE_SWAPCHAIN_IMAGE_RELEASE_INFO};api.ReleaseSwapchainImage(sc,&rel);api.DestroySwapchain(sc);return;
            }
            context->UpdateSubresource(scImgs[idx].texture,0,nullptr,plate.pixels.data(),plateW*4u,0);
            context->Flush();
            XrSwapchainImageReleaseInfo rel{XR_TYPE_SWAPCHAIN_IMAGE_RELEASE_INFO};
            if(XR_FAILED(api.ReleaseSwapchainImage(sc,&rel))){api.DestroySwapchain(sc);return;}
            loadingSwapchain=sc;
            std::cerr<<"loading_plate=ready (1024x512)"<<std::endl;
        }catch(...){}
    }
    void Events(){
        desktopMirror.PumpMessages();
        while(true){XrEventDataBuffer event{XR_TYPE_EVENT_DATA_BUFFER};const auto result=api.PollEvent(instance,&event);
            if(result==XR_EVENT_UNAVAILABLE)break;Check(result,"Poll OpenXR event");
            if(event.type==XR_TYPE_EVENT_DATA_INSTANCE_LOSS_PENDING){exit=true;return;}
            if(event.type==XR_TYPE_EVENT_DATA_REFERENCE_SPACE_CHANGE_PENDING){
                const auto& change=reinterpret_cast<const XrEventDataReferenceSpaceChangePending&>(event);
                if(change.session==session&&change.referenceSpaceType==XR_REFERENCE_SPACE_TYPE_LOCAL)spaceChanges.push_back(change.changeTime);
            }
            if(event.type!=XR_TYPE_EVENT_DATA_SESSION_STATE_CHANGED)continue;
            const auto& change=reinterpret_cast<const XrEventDataSessionStateChanged&>(event);if(change.session!=session)continue;
            prevSessionState=sessionState;
            sessionState=change.state;report.lastSessionState=std::int32_t(sessionState);std::cerr<<"xr_session_state="<<int(sessionState)<<std::endl;
            if(sessionState==XR_SESSION_STATE_READY&&!running){XrSessionBeginInfo begin{XR_TYPE_SESSION_BEGIN_INFO};begin.primaryViewConfigurationType=XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO;
                Check(api.BeginSession(session,&begin),"Begin OpenXR session");running=true;referenceValid=false;startupRecenterComplete=false;++spaceGeneration;}
            // Re-capture head origin when putting headset on during startup boot/loading plate!
            if(sessionState==XR_SESSION_STATE_FOCUSED&&prevSessionState!=XR_SESSION_STATE_FOCUSED&&report.submittedPairs==0){
                referenceValid=false;
            }
            if(sessionState==XR_SESSION_STATE_STOPPING&&running){Check(api.EndSession(session),"End OpenXR session");running=false;}
            if(sessionState==XR_SESSION_STATE_EXITING||sessionState==XR_SESSION_STATE_LOSS_PENDING)exit=true;
        }
    }
    void Frame(IFrameProvider* provider){
        XrFrameWaitInfo wait{XR_TYPE_FRAME_WAIT_INFO};XrFrameState frame{XR_TYPE_FRAME_STATE};
        Check(api.WaitFrame(session,&wait,&frame),"Wait frame");++report.waitedFrames;frameTime=frame.predictedDisplayTime;
        XrFrameBeginInfo begin{XR_TYPE_FRAME_BEGIN_INFO};Check(api.BeginFrame(session,&begin),"Begin frame");frameOpen=true;
        for(auto at=spaceChanges.begin();at!=spaceChanges.end();)if(*at<=frameTime){++spaceGeneration;referenceValid=false;at=spaceChanges.erase(at);}else ++at;
        if(sessionState==XR_SESSION_STATE_FOCUSED)++report.focusedFrames;
        const auto controls=actions.Sample(local,frameTime,spaceGeneration,sessionState==XR_SESSION_STATE_FOCUSED);
        for(const auto& hand:controls.hands)if(hand.gripValid)++report.validControllerSamples;
        actions.Feedback(controls,inputConsumer?inputConsumer->Input(controls):std::array<HapticPulse,2>{});
        std::array<XrCompositionLayerProjectionView,2> projectionViews{{{XR_TYPE_COMPOSITION_LAYER_PROJECTION_VIEW},{XR_TYPE_COMPOSITION_LAYER_PROJECTION_VIEW}}};
        XrCompositionLayerProjection layer{XR_TYPE_COMPOSITION_LAYER_PROJECTION};layer.space=local;layer.viewCount=2;layer.views=projectionViews.data();
        XrCompositionLayerQuad loadingQuad{XR_TYPE_COMPOSITION_LAYER_QUAD};
        bool submit=false,fresh=false,trackingEligible=false,haveHeadPose=false,submitLoadingPlate=false;
        XrPosef latestHeadPose{{0,0,0,1},{0,0,0}};
        if(frame.shouldRender){
            std::array<XrView,2> views{{{XR_TYPE_VIEW},{XR_TYPE_VIEW}}};XrViewState viewState{XR_TYPE_VIEW_STATE};
            XrViewLocateInfo locate{XR_TYPE_VIEW_LOCATE_INFO};locate.viewConfigurationType=XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO;locate.displayTime=frameTime;locate.space=local;uint32_t count=0;
            Check(api.LocateViews(session,&locate,&viewState,2,&count,views.data()),"Locate stereo views");
            XrSpaceLocation head{XR_TYPE_SPACE_LOCATION};Check(api.LocateSpace(headSpace,local,frameTime,&head),"Locate head");
            constexpr auto validViews=XR_VIEW_STATE_POSITION_VALID_BIT|XR_VIEW_STATE_ORIENTATION_VALID_BIT;
            constexpr auto validHead=XR_SPACE_LOCATION_POSITION_VALID_BIT|XR_SPACE_LOCATION_ORIENTATION_VALID_BIT;
            if(count==2&&(viewState.viewStateFlags&validViews)==validViews&&(head.locationFlags&validHead)==validHead){
                haveHeadPose=true;latestHeadPose=head.pose;
                runtime::TrackingFrame tracking{};tracking.generation=++trackingGeneration;tracking.spaceGeneration=spaceGeneration;tracking.predictedNs=frameTime;
                tracking.focused=sessionState==XR_SESSION_STATE_FOCUSED;tracking.headValid=true;tracking.head=Pose(head.pose);
                if(tracking.focused){
                    const auto levelReference=math::MakeYawReferencePose(tracking.head);
                    if(levelReference){
                        if(!referenceValid){
                            referenceHead=*levelReference;
                            referenceValid=true;
                        }else if(!startupRecenterComplete&&report.submittedPairs==0){
                            // While KillingFloor.exe is still booting/loading on the Horzine loading plate,
                            // keep referenceHead following the player as they put on the headset or stand up
                            // from their desk so they spawn dead-center without needing a Quest button recenter!
                            if(const auto rel=math::MakeRelativePose(referenceHead,tracking.head)){
                                const float posDrift=std::sqrt(rel->position.x*rel->position.x+rel->position.y*rel->position.y+rel->position.z*rel->position.z);
                                const auto& q=rel->orientation;
                                const float fx=-(2.f*(q.x*q.z+q.w*q.y));
                                const float fz=-(1.f-2.f*(q.x*q.x+q.y*q.y));
                                const float yawDrift=std::fabs(std::atan2(fx,-fz));
                                if(posDrift>0.04f||yawDrift>0.10f){
                                    referenceHead=*levelReference;
                                }
                            }
                        }
                    }
                }
                tracking.referenceHead=referenceHead;
                bool valid=referenceValid&&bool(math::MakeRelativePose(tracking.referenceHead,tracking.head));
                for(unsigned eye=0;eye<2;++eye){tracking.eyes[eye]=Pose(views[eye].pose);const auto& fov=views[eye].fov;
                    tracking.fov[eye]={std::tan(fov.angleLeft),std::tan(fov.angleRight),std::tan(fov.angleUp),std::tan(fov.angleDown)};
                    valid&=bool(math::MakeRelativePose(tracking.referenceHead,tracking.eyes[eye]))&&bool(math::MakeLhProjectionFromFovTangents(tracking.fov[eye],.05f,100.f));}
                tracking.headValid=valid;trackingEligible=valid&&tracking.focused;if(valid)++report.validTrackingFrames;
                // Bounded incremental evidence survives a game exit before the
                // final report. Same predicted time/reference for head and hands.
                if(logPoses&&trackingEligible&&poseLogSamples<60&&(poseLogSamples==0||tracking.generation%30==0)){
                    auto pose=[](const math::Pose& p){std::cerr<<'['<<p.position.x<<','<<p.position.y<<','<<p.position.z<<','<<p.orientation.x<<','<<p.orientation.y<<','<<p.orientation.z<<','<<p.orientation.w<<']';};
                    std::cerr<<"tracking_pose={\"generation\":"<<tracking.generation<<",\"space\":"<<tracking.spaceGeneration<<",\"reference\":";pose(tracking.referenceHead);
                    std::cerr<<",\"head\":";pose(tracking.head);
                    for(unsigned hand=0;hand<2;++hand){
                        const auto& input=controls.hands[hand];
                        std::cerr<<(hand?",\"right_valid\":":",\"left_valid\":")<<(input.gripValid?"true":"false");
                        std::cerr<<(hand?",\"right_grip\":":",\"left_grip\":");pose(input.gripPose);
                        std::cerr<<(hand?",\"right_aim_valid\":":",\"left_aim_valid\":")<<(input.aimValid?"true":"false");
                        std::cerr<<(hand?",\"right_aim\":":",\"left_aim\":");pose(input.aimPose);
                    }
                    std::cerr<<'}'<<std::endl;++poseLogSamples;
                }
                graphics::TextureDescriptor descriptor{};graphics::PairTicket ticket{};
                if(valid&&tracking.focused&&provider&&provider->TryGetPair(report.requirements,tracking,descriptor,ticket)){
                    struct Feedback {IFrameProvider& provider;const graphics::PairTicket& ticket;bool consumed=false;~Feedback(){provider.PairConsumed(ticket,consumed);}} feedback{*provider,ticket};
                    if(runtime::PairMatchesFrame(report.requirements,tracking,descriptor,ticket)){
                        if(!graphics::Valid(openedDescriptor)||std::memcmp(&descriptor,&openedDescriptor,sizeof(descriptor))!=0){
                            if(consumer.Open(device.Get(),descriptor)==graphics::TransferResult::Ok)openedDescriptor=descriptor;else openedDescriptor={};
                        }
                        if(graphics::Valid(openedDescriptor)){
                            // Any attempted swapchain update invalidates the previous pair.
                            // A failed partial copy must never be reused as complete stereo.
                            retained.Clear();
                            std::array<graphics::TextureSlice,2> destinations{};
                            std::array<ID3D11Texture2D*,2> swapTextures{};
                            for(unsigned eye=0;eye<2;++eye){uint32_t index=0;XrSwapchainImageAcquireInfo acquire{XR_TYPE_SWAPCHAIN_IMAGE_ACQUIRE_INFO};
                                Check(api.AcquireSwapchainImage(swapchains[eye],&acquire,&index),"Acquire eye image");acquired[eye]=true;
                                XrSwapchainImageWaitInfo imageWait{XR_TYPE_SWAPCHAIN_IMAGE_WAIT_INFO};imageWait.timeout=50000000;
                                const auto ready=api.WaitSwapchainImage(swapchains[eye],&imageWait);Check(ready,"Wait eye image");Require(ready!=XR_TIMEOUT_EXPIRED,"OpenXR eye image wait timed out");waited[eye]=true;
                                Require(index<images[eye].size(),"Invalid acquired eye index");
                                swapTextures[eye]=images[eye][index].texture;
                                destinations[eye]=casUpscaler.Ready()?graphics::TextureSlice{casUpscaler.StagingTexture(eye),0}:graphics::TextureSlice{swapTextures[eye],0};
                                auto& projection=projectionViews[eye];projection.pose=views[eye].pose;projection.fov=views[eye].fov;
                                projection.subImage.swapchain=swapchains[eye];projection.subImage.imageRect.extent={std::int32_t(swapWidth),std::int32_t(swapHeight)};
                            }
                            submit=consumer.Copy(ticket,destinations)==graphics::TransferResult::Ok;
                            if(submit&&casUpscaler.Ready()){
                                const auto postFx=provider?provider->CurrentPostProcess():runtime::PostProcessParams{};
                                const float timeSec=static_cast<float>((GetTickCount64()%3600000ULL))*0.001f;
                                bool casOk=true;
                                for(unsigned eye=0;eye<2;++eye)
                                    casOk&=casUpscaler.Apply(device.Get(),context.Get(),eye,swapTextures[eye],DXGI_FORMAT(report.requirements.format),swapWidth,swapHeight,casSharpness,postFx,timeSec);
                                if(casOk)context->Flush();
                                else submit=false;
                            }
                            if(submit&&desktopMirror.Active()){
                                desktopMirror.CaptureTexture(device.Get(),context.Get(),swapTextures[0]);
                            }
                            feedback.consumed=submit;
                            for(unsigned eye=0;eye<2;++eye){XrSwapchainImageReleaseInfo release{XR_TYPE_SWAPCHAIN_IMAGE_RELEASE_INFO};Check(api.ReleaseSwapchainImage(swapchains[eye],&release),"Release eye image");waited[eye]=acquired[eye]=false;}
                        }
                    }
                    if(!submit)++report.rejectedPairs;
                    if(submit){fresh=true;retained.Remember(report.requirements,tracking,descriptor,ticket);retainedViews=projectionViews;}
                }
                // Allow up to 4.0s of smooth headset ATW reprojection across Trader-end
                // ClientForceCollectGarbage() + wave Zed asset loads (~0.8-3.0s UE2 stalls)
                // so players are NOT pulled into the Horzine OpenXR Bridge screen when Trader
                // time ends, while startup & prolonged map loads still show the loading plate!
                if(!submit&&retained.CanPresent(report.requirements,tracking,runtime::kGameplayReprojectionGraceNs)){
                    // xrEndFrame uses each swapchain's most recently released image.
                    // Keep its actual render poses/FOVs, never substitute new poses.
                    projectionViews=retainedViews;submit=true;
                }
            }
        }
        if(!trackingEligible)retained.Clear();
        if(submit){loadingQuadAnchored=false;}
        else if(frame.shouldRender&&loadingSwapchain!=XR_NULL_HANDLE){
            loadingQuad.eyeVisibility=XR_EYE_VISIBILITY_BOTH;
            loadingQuad.subImage.swapchain=loadingSwapchain;
            loadingQuad.subImage.imageArrayIndex=0;
            loadingQuad.subImage.imageRect={{0,0},{1024,512}};
            loadingQuad.size={1.90f,0.95f};
            if(haveHeadPose){
                const auto& q=latestHeadPose.orientation;
                const float fx=-(2.f*(q.x*q.z+q.w*q.y));
                const float fz=-(1.f-2.f*(q.x*q.x+q.y*q.y));
                const float hLen=std::hypot(fx,fz);
                const float dirX=hLen>0.01f?(fx/hLen):0.f;
                const float dirZ=hLen>0.01f?(fz/hLen):-1.f;
                bool recenter=!loadingQuadAnchored;
                if(loadingQuadAnchored){
                    const float dx=loadingQuadPose.position.x-latestHeadPose.position.x;
                    const float dz=loadingQuadPose.position.z-latestHeadPose.position.z;
                    const float qLen=std::hypot(dx,dz);
                    if(qLen<0.5f||qLen>4.0f||((dx*dirX+dz*dirZ)/qLen)<0.55f)recenter=true;
                }
                if(recenter){
                    const float yaw=std::atan2(-dirX,-dirZ);
                    loadingQuadPose.orientation={0.f,std::sin(yaw*0.5f),0.f,std::cos(yaw*0.5f)};
                    loadingQuadPose.position={latestHeadPose.position.x+dirX*2.2f,latestHeadPose.position.y,latestHeadPose.position.z+dirZ*2.2f};
                    loadingQuadAnchored=true;
                }
                loadingQuad.space=local;
                loadingQuad.pose=loadingQuadPose;
            }else{
                loadingQuad.space=headSpace;
                loadingQuad.pose={{0,0,0,1},{0,0,-2.2f}};
            }
            submitLoadingPlate=true;
        }
        const auto* base=submit?reinterpret_cast<const XrCompositionLayerBaseHeader*>(&layer):reinterpret_cast<const XrCompositionLayerBaseHeader*>(&loadingQuad);
        XrFrameEndInfo end{XR_TYPE_FRAME_END_INFO};end.displayTime=frameTime;end.environmentBlendMode=XR_ENVIRONMENT_BLEND_MODE_OPAQUE;
        if(submit||submitLoadingPlate){end.layerCount=1;end.layers=&base;}
        const auto result=api.EndFrame(session,&end);frameOpen=false;Check(result,"End frame");++report.endedFrames;
        // Render and present the 64-bit spectator mirror AFTER xrEndFrame (non-blocking
        // DXGI_PRESENT_DO_NOT_WAIT) so DWM/OBS/Discord capture NEVER delays HMD submission!
        if(desktopMirror.Active()){
            const bool wasPresented=desktopMirrorPresented;
            if(desktopMirror.PresentCaptured(device.Get(),context.Get())&&!wasPresented){
                desktopMirrorPresented=true;
                std::cerr<<"desktop_mirror=first_frame_presented"<<std::endl;
            }
        }
        if(fresh){
            if(!startupRecenterComplete){
                startupRecenterComplete=true;
                if(haveHeadPose&&referenceValid){
                    if(const auto rel=math::MakeRelativePose(referenceHead,Pose(latestHeadPose))){
                        const float posDrift=std::sqrt(rel->position.x*rel->position.x+rel->position.y*rel->position.y+rel->position.z*rel->position.z);
                        const auto& q=rel->orientation;
                        const float fx=-(2.f*(q.x*q.z+q.w*q.y));
                        const float fz=-(1.f-2.f*(q.x*q.x+q.y*q.y));
                        const float yawDrift=std::fabs(std::atan2(fx,-fz));
                        if(posDrift>0.05f||yawDrift>0.10f){
                            if(const auto levelRef=math::MakeYawReferencePose(Pose(latestHeadPose))){
                                referenceHead=*levelRef;
                                ++spaceGeneration;
                                std::cerr<<"xr_startup_recenter=snapped drift_m="<<posDrift<<" drift_rad="<<yawDrift<<std::endl;
                            }
                        }else{
                            std::cerr<<"xr_startup_recenter=centered"<<std::endl;
                        }
                    }
                }
            }
            if(report.submittedPairs)report.maxEmptyBetweenFresh=(std::max)(report.maxEmptyBetweenFresh,emptyRun);++report.submittedPairs;
        }
        else if(submit)++report.reprojectedFrames;
        else {if(submitLoadingPlate)++report.loadingPlateFrames;++report.emptyFrames;}
        if(submit)emptyRun=0;else ++emptyRun;
    }
    void Run(const HostOptions& options){
        static std::atomic<bool> ctrlStop{false};
        ctrlStop.store(false,std::memory_order_relaxed);
        const auto ctrlHandler=[](DWORD) -> BOOL {ctrlStop.store(true,std::memory_order_release);return TRUE;};
        SetConsoleCtrlHandler(ctrlHandler,TRUE);
        HANDLE watched=options.watchPid?OpenProcess(SYNCHRONIZE,FALSE,options.watchPid):nullptr;
        struct Cleanup {
            HANDLE h=nullptr;PHANDLER_ROUTINE fn=nullptr;
            ~Cleanup(){if(h)CloseHandle(h);if(fn)SetConsoleCtrlHandler(fn,FALSE);}
        } cleanup{watched,ctrlHandler};
        const auto start=std::chrono::steady_clock::now();bool requested=false,firstPair=false;auto shutdown=start,visibleStart=start;
        const bool unlimited=options.persistent||options.seconds==0;
        logPoses=!unlimited;
        while(!exit){Events();if(exit)break;const auto now=std::chrono::steady_clock::now();
            if(!firstPair&&report.submittedPairs){firstPair=true;visibleStart=now;}
            const bool watchedExited=watched&&WaitForSingleObject(watched,0)==WAIT_OBJECT_0;
            const bool elapsed=ctrlStop.load(std::memory_order_acquire)||watchedExited||(!unlimited&&(options.waitForFirstPair?
                (firstPair?now-visibleStart>=std::chrono::seconds(options.seconds):now-start>=std::chrono::seconds(45)):
                now-start>=std::chrono::seconds(options.seconds)));
            if(!requested&&elapsed){
                if(!running)break;Check(api.RequestExitSession(session),"Request session exit");requested=true;shutdown=now;
            }
            if(requested&&(!running||now-shutdown>=std::chrono::seconds(2)))break;
            if(running)Frame(options.provider);else Sleep(10);
        }
    }
};
}
HostReport RunOpenXrHost(const HostOptions& options)noexcept {
    HostReport report;
    try {Host host(report);host.Initialize(options);if(!options.probeOnly)host.Run(options);report.okay=true;}
    catch(const std::exception& error){report.error=error.what();std::cerr<<"xr_host_error="<<report.error<<std::endl;}
    catch(...){report.error="Unknown OpenXR host failure";std::cerr<<"xr_host_error="<<report.error<<std::endl;}
    return report;
}
}
