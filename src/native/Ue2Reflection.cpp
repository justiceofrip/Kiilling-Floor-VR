#include "Ue2Reflection.h"
#include "RuntimeLaunchProtocol.h"
#include <Windows.h>
#include <cwchar>
#include <cstring>

namespace kfvr::native {
namespace {
struct TArrayRaw { std::uint32_t data; std::uint32_t count; std::uint32_t max; };

bool SafeRead(std::uint32_t addr,void* out,std::size_t bytes) noexcept {
    if(addr<0x10000u||bytes>65536u)return false;
    SIZE_T got=0;
    return ReadProcessMemory(GetCurrentProcess(),reinterpret_cast<const void*>(addr),out,bytes,&got)&&got==bytes;
}
std::uint32_t SafeU32(std::uint32_t addr) noexcept {
    std::uint32_t v=0;SafeRead(addr,&v,4);return v;
}
bool CheckExportSig(HMODULE core,const char* name,const unsigned char* sig,std::size_t len) noexcept {
    const auto fn=reinterpret_cast<std::uint32_t>(GetProcAddress(core,name));
    if(!fn)return false;
    unsigned char buf[16]{};
    return len<=sizeof(buf)&&SafeRead(fn,buf,len)&&std::memcmp(buf,sig,len)==0;
}
}

bool Ue2Reflection::Initialize() noexcept {
    if(gNamesAddr_&&gObjectsAddr_)return true;
    const auto core=GetModuleHandleW(L"Core.dll");
    if(!core)return false;
    // Verify the exact UE2 Core.dll UObject/FName accessor ABI before reading any fields.
    const unsigned char sigIndex[]={0x8b,0x41,0x04,0xc3};
    const unsigned char sigClass[]={0x8b,0x41,0x28,0xc3};
    const unsigned char sigOuter[]={0x8b,0x41,0x1c,0xc3};
    const unsigned char sigSuper[]={0x8b,0x41,0x2c,0xc3};
    const unsigned char sigPropSize[]={0x8b,0x41,0x44,0xc3};
    if(!CheckExportSig(core,"?GetIndex@UObject@@QBEKXZ",sigIndex,sizeof(sigIndex))||
       !CheckExportSig(core,"?GetClass@UObject@@QBEPAVUClass@@XZ",sigClass,sizeof(sigClass))||
       !CheckExportSig(core,"?GetOuter@UObject@@QBEPAV1@XZ",sigOuter,sizeof(sigOuter))||
       !CheckExportSig(core,"?GetSuperClass@UClass@@QBEPAV1@XZ",sigSuper,sizeof(sigSuper))||
       !CheckExportSig(core,"?GetPropertiesSize@UStruct@@UBEHXZ",sigPropSize,sizeof(sigPropSize)))
        return false;

    const auto getNameFn=reinterpret_cast<std::uint32_t>(GetProcAddress(core,"?GetName@UObject@@QBEPBGXZ"));
    const auto namesSym=reinterpret_cast<std::uint32_t>(GetProcAddress(core,"?Names@FName@@0V?$TArray@PAUFNameEntry@@@@A"));
    const auto objsSym=reinterpret_cast<std::uint32_t>(GetProcAddress(core,"?GObjObjects@UObject@@0V?$TArray@PAVUObject@@@@A"));
    if(!getNameFn||!namesSym||!objsSym)return false;

    unsigned char nameBody[16]{};
    const unsigned char nameHead[]={0x8b,0x41,0x24,0x8b,0x0d};
    const unsigned char nameTail[]={0x8b,0x04,0x81,0x83,0xc0,0x0c,0xc3};
    std::uint32_t embeddedNames=0;
    if(!SafeRead(getNameFn,nameBody,16)||std::memcmp(nameBody,nameHead,5)!=0||std::memcmp(nameBody+9,nameTail,7)!=0)return false;
    std::memcpy(&embeddedNames,nameBody+5,4);
    if(embeddedNames!=namesSym)return false;

    gNamesAddr_=namesSym;
    gObjectsAddr_=objsSym;
    // KFMod.u / Engine.u classes may not be loaded yet when D3D9Drv.dll first initializes.
    // Attempt resolution opportunistically now; RefreshWorld() completes it lazily on first Draw.
    ResolveCoreOffsets();
    return true;
}

bool Ue2Reflection::ReadName(std::uint32_t index,wchar_t* out,std::size_t capacity) const noexcept {
    if(!gNamesAddr_||!out||capacity<2)return false;
    TArrayRaw arr{};
    if(!SafeRead(gNamesAddr_,&arr,sizeof(arr))||!arr.data||index>=arr.count||arr.count>200000u)return false;
    const std::uint32_t entry=SafeU32(arr.data+index*4u);
    if(!entry)return false;
    if(SafeU32(entry)!=index)return false;
    const std::size_t chars=(capacity-1<128)?(capacity-1):128;
    if(!SafeRead(entry+12u,out,chars*sizeof(wchar_t)))return false;
    out[chars]=L'\0';
    return true;
}

bool Ue2Reflection::NameEquals(std::uint32_t index,const wchar_t* expected) const noexcept {
    wchar_t buf[128]{};
    return ReadName(index,buf,128)&&_wcsicmp(buf,expected)==0;
}

std::uint32_t Ue2Reflection::FindNameId(const wchar_t* text) const noexcept {
    if(!gNamesAddr_||!text||!*text)return 0;
    TArrayRaw arr{};
    if(!SafeRead(gNamesAddr_,&arr,sizeof(arr))||!arr.data||arr.count==0||arr.count>200000u)return 0;
    const auto* entries=reinterpret_cast<const std::uint32_t*>(arr.data);
    for(std::uint32_t i=0;i<arr.count;++i){
        const std::uint32_t entry=entries[i];
        if(!entry)continue;
        if(*reinterpret_cast<const std::uint32_t*>(entry)!=i)continue;
        const auto* name=reinterpret_cast<const wchar_t*>(entry+12u);
        if(_wcsicmp(name,text)==0)return i;
    }
    return 0;
}

std::uint32_t Ue2Reflection::ObjectNameId(std::uint32_t obj) const noexcept {
    return obj>=0x10000u?*reinterpret_cast<const std::uint32_t*>(obj+0x24u):0u;
}
std::uint32_t Ue2Reflection::ObjectClassNameId(std::uint32_t obj) const noexcept {
    if(obj<0x10000u)return 0;
    const std::uint32_t cls=*reinterpret_cast<const std::uint32_t*>(obj+0x28u);
    return cls>=0x10000u?*reinterpret_cast<const std::uint32_t*>(cls+0x24u):0u;
}
bool Ue2Reflection::IsObjectA(std::uint32_t obj,std::uint32_t targetClassNameId) const noexcept {
    if(obj<0x10000u||!targetClassNameId)return false;
    std::uint32_t cls=SafeU32(obj+0x28u);
    for(unsigned depth=0;depth<16&&cls>=0x10000u;++depth){
        if(SafeU32(cls+0x24u)==targetClassNameId)return true;
        const std::uint32_t superCls=SafeU32(cls+0x2cu);
        if(superCls==cls)break;
        cls=superCls;
    }
    return false;
}
std::uint32_t Ue2Reflection::ObjectOuterNameId(std::uint32_t obj) const noexcept {
    if(obj<0x10000u)return 0;
    const std::uint32_t outer=*reinterpret_cast<const std::uint32_t*>(obj+0x1cu);
    return outer>=0x10000u?*reinterpret_cast<const std::uint32_t*>(outer+0x24u):0u;
}

bool Ue2Reflection::ResolveCoreOffsets() noexcept {
    TArrayRaw arr{};
    if(!SafeRead(gObjectsAddr_,&arr,sizeof(arr))||!arr.data||arr.count==0||arr.count>500000u)return false;

    const wchar_t* inputNames[10]={L"aBaseX",L"aBaseY",L"aBaseZ",L"aMouseX",L"aMouseY",L"aForward",L"aTurn",L"aStrafe",L"aUp",L"aLookUp"};
    const auto* objs=reinterpret_cast<const std::uint32_t*>(arr.data);

    for(std::uint32_t i=0;i<arr.count;++i){
        const std::uint32_t obj=objs[i];
        if(obj<0x10000u)continue;
        if(*reinterpret_cast<const std::uint32_t*>(obj+4u)!=i)continue;
        const std::uint32_t clsName=ObjectClassNameId(obj);
        const std::uint32_t nameId=ObjectNameId(obj);
        const std::uint32_t outerId=ObjectOuterNameId(obj);

        wchar_t clsBuf[64]{},nameBuf[96]{},outerBuf[96]{};
        if(!ReadName(clsName,clsBuf,64))continue;

        if(_wcsicmp(clsBuf,L"Function")==0){
            if(!ReadName(nameId,nameBuf,96)||!ReadName(outerId,outerBuf,96))continue;
            if(_wcsicmp(nameBuf,L"PlayerTick")==0&&_wcsicmp(outerBuf,L"KFPlayerController")==0)offsets_.fnPlayerTick=nameId;
            else if(_wcsicmp(nameBuf,L"UpdateRotation")==0&&_wcsicmp(outerBuf,L"KFPlayerController")==0)offsets_.fnUpdateRotation=nameId;
            else if(_wcsicmp(nameBuf,L"PlayerCalcView")==0)offsets_.fnPlayerCalcView=nameId;
            else if(_wcsicmp(nameBuf,L"RenderOverlays")==0)offsets_.fnRenderOverlays=nameId;
            else if(_wcsicmp(nameBuf,L"ClientStopFire")==0)offsets_.fnClientStopFire=nameId;
            else if(_wcsicmp(nameBuf,L"SetRecoil")==0)offsets_.fnSetRecoil=nameId;
            else if(_wcsicmp(nameBuf,L"RecoilHandler")==0)offsets_.fnRecoilHandler=nameId;
            else if(_wcsicmp(nameBuf,L"HandleRecoil")==0)offsets_.fnHandleRecoil=nameId;
            else if(_wcsicmp(nameBuf,L"ShakeView")==0)offsets_.fnShakeView=nameId;
            else if(_wcsicmp(nameBuf,L"WeaponShakeView")==0)offsets_.fnWeaponShakeView=nameId;
            else if(_wcsicmp(nameBuf,L"ModeDoFire")==0)offsets_.fnModeDoFire=nameId;
            else if(_wcsicmp(nameBuf,L"DoFireEffect")==0)offsets_.fnDoFireEffect=nameId;
            else if(_wcsicmp(nameBuf,L"AdjustAim")==0)offsets_.fnAdjustAim=nameId;
            else if(_wcsicmp(nameBuf,L"GetFireStart")==0)offsets_.fnGetFireStart=nameId;
            else if(_wcsicmp(nameBuf,L"GetEffectStart")==0)offsets_.fnGetEffectStart=nameId;
            else if(_wcsicmp(nameBuf,L"EyePosition")==0)offsets_.fnEyePosition=nameId;
            else if(_wcsicmp(nameBuf,L"Destroyed")==0)offsets_.fnDestroyed=nameId;
            else if(_wcsicmp(nameBuf,L"ClientTravel")==0)offsets_.fnClientTravel=nameId;
            else if(_wcsicmp(nameBuf,L"ServerTravel")==0)offsets_.fnServerTravel=nameId;
            continue;
        }

        const std::size_t clsLen=std::wcslen(clsBuf);
        if(clsLen<8||_wcsicmp(clsBuf+clsLen-8,L"Property")!=0)continue;
        if(!ReadName(nameId,nameBuf,96)||!ReadName(outerId,outerBuf,96))continue;

        const std::uint32_t off=*reinterpret_cast<const std::uint32_t*>(obj+76u);
        const std::uint32_t dim=*reinterpret_cast<const std::uint32_t*>(obj+56u);
        const std::uint32_t size=*reinterpret_cast<const std::uint32_t*>(obj+60u);
        if(off<44u||off>8192u)continue;

        if(_wcsicmp(outerBuf,L"Actor")==0&&dim==1){
            if(_wcsicmp(nameBuf,L"Level")==0&&size==4)offsets_.actorLevel=off;
            else if(_wcsicmp(nameBuf,L"Owner")==0&&size==4)offsets_.actorOwner=off;
            else if(_wcsicmp(nameBuf,L"Location")==0&&size==12)offsets_.actorLocation=off;
            else if(_wcsicmp(nameBuf,L"Rotation")==0&&size==12)offsets_.actorRotation=off;
            else if(_wcsicmp(nameBuf,L"DrawScale")==0&&size==4)offsets_.actorDrawScale=off;
            else if(_wcsicmp(clsBuf,L"BoolProperty")==0){
                const std::uint32_t mask=*reinterpret_cast<const std::uint32_t*>(obj+112u);
                if(_wcsicmp(nameBuf,L"bHidden")==0)offsets_.actorHidden={off,mask};
                else if(_wcsicmp(nameBuf,L"bDeleteMe")==0)offsets_.actorDeleteMe={off,mask};
            }
        }else if(_wcsicmp(outerBuf,L"LevelInfo")==0&&dim==1){
            if(_wcsicmp(nameBuf,L"NetMode")==0&&size==1)offsets_.levelNetMode=off;
            else if(_wcsicmp(nameBuf,L"Pauser")==0&&size==4)offsets_.levelPauser=off;
        }else if(_wcsicmp(outerBuf,L"Controller")==0&&dim==1){
            if(_wcsicmp(nameBuf,L"Pawn")==0&&size==4)offsets_.controllerPawn=off;
        }else if(_wcsicmp(outerBuf,L"PlayerController")==0&&dim==1){
            if(_wcsicmp(nameBuf,L"Player")==0&&size==4)offsets_.pcPlayer=off;
            else if(_wcsicmp(nameBuf,L"ViewTarget")==0&&size==4)offsets_.pcViewTarget=off;
            else if(size==4){
                for(unsigned k=0;k<10;++k)if(_wcsicmp(nameBuf,inputNames[k])==0)offsets_.pcInput[k]=off;
            }
        }else if(_wcsicmp(outerBuf,L"KFPlayerController")==0&&dim==1){
            if(_wcsicmp(nameBuf,L"RecoilRotator")==0&&size==12)offsets_.kfPcRecoilRotator=off;
            else if(_wcsicmp(nameBuf,L"RecoilSpeed")==0&&size==4)offsets_.kfPcRecoilSpeed=off;
        }else if(_wcsicmp(outerBuf,L"ROPlayer")==0&&dim==1){
            if(_wcsicmp(nameBuf,L"RecoilRotator")==0&&size==12)offsets_.roPcRecoilRotator=off;
            else if(_wcsicmp(nameBuf,L"AppliedRecoil")==0&&size==12)offsets_.roPcAppliedRecoil=off;
            else if(_wcsicmp(nameBuf,L"RecoilRate")==0&&size==4)offsets_.roPcRecoilRate=off;
            else if(_wcsicmp(nameBuf,L"RecoilSpeed")==0&&size==4)offsets_.roPcRecoilSpeed=off;
        }else if(_wcsicmp(outerBuf,L"Pawn")==0&&dim==1){
            if(_wcsicmp(nameBuf,L"Health")==0&&size==4)offsets_.pawnHealth=off;
            else if(_wcsicmp(nameBuf,L"Controller")==0&&size==4)offsets_.pawnController=off;
            else if(_wcsicmp(nameBuf,L"EyeHeight")==0&&size==4)offsets_.pawnEyeHeight=off;
            else if(_wcsicmp(nameBuf,L"Weapon")==0&&size==4)offsets_.pawnWeapon=off;
        }else if(_wcsicmp(outerBuf,L"Weapon")==0){
            if(_wcsicmp(nameBuf,L"FireMode")==0&&size==4&&dim>=2)offsets_.weaponFireMode=off;
        }
    }

    offsets_.clsKFPlayerController=FindNameId(L"KFPlayerController");
    if(!offsets_.fnPlayerTick)offsets_.fnPlayerTick=FindNameId(L"PlayerTick");
    if(!offsets_.fnUpdateRotation)offsets_.fnUpdateRotation=FindNameId(L"UpdateRotation");
    if(!offsets_.fnPlayerCalcView)offsets_.fnPlayerCalcView=FindNameId(L"PlayerCalcView");
    if(!offsets_.fnRenderOverlays)offsets_.fnRenderOverlays=FindNameId(L"RenderOverlays");
    if(!offsets_.fnClientStopFire)offsets_.fnClientStopFire=FindNameId(L"ClientStopFire");
    if(!offsets_.fnSetRecoil)offsets_.fnSetRecoil=FindNameId(L"SetRecoil");
    if(!offsets_.fnRecoilHandler)offsets_.fnRecoilHandler=FindNameId(L"RecoilHandler");
    if(!offsets_.fnHandleRecoil)offsets_.fnHandleRecoil=FindNameId(L"HandleRecoil");
    if(!offsets_.fnShakeView)offsets_.fnShakeView=FindNameId(L"ShakeView");
    if(!offsets_.fnWeaponShakeView)offsets_.fnWeaponShakeView=FindNameId(L"WeaponShakeView");
    if(!offsets_.fnModeDoFire)offsets_.fnModeDoFire=FindNameId(L"ModeDoFire");
    if(!offsets_.fnDoFireEffect)offsets_.fnDoFireEffect=FindNameId(L"DoFireEffect");
    if(!offsets_.fnAdjustAim)offsets_.fnAdjustAim=FindNameId(L"AdjustAim");
    if(!offsets_.fnGetFireStart)offsets_.fnGetFireStart=FindNameId(L"GetFireStart");
    if(!offsets_.fnGetEffectStart)offsets_.fnGetEffectStart=FindNameId(L"GetEffectStart");
    if(!offsets_.fnEyePosition)offsets_.fnEyePosition=FindNameId(L"EyePosition");
    if(!offsets_.fnDestroyed)offsets_.fnDestroyed=FindNameId(L"Destroyed");
    if(!offsets_.fnClientTravel)offsets_.fnClientTravel=FindNameId(L"ClientTravel");
    if(!offsets_.fnServerTravel)offsets_.fnServerTravel=FindNameId(L"ServerTravel");

    bool inputsOk=true;
    for(auto o:offsets_.pcInput)inputsOk&=(o>=44u&&o<=8192u);

    offsets_.coreReady=offsets_.actorLevel&&offsets_.actorOwner&&offsets_.actorLocation&&offsets_.actorRotation&&
        offsets_.levelNetMode&&offsets_.levelPauser&&offsets_.controllerPawn&&offsets_.pcPlayer&&offsets_.pcViewTarget&&
        offsets_.pawnHealth&&offsets_.pawnController&&offsets_.pawnEyeHeight&&offsets_.pawnWeapon&&inputsOk&&
        offsets_.fnPlayerTick&&offsets_.fnUpdateRotation&&offsets_.clsKFPlayerController;
    return offsets_.coreReady;
}

bool Ue2Reflection::ResolveRigOffsets() noexcept {
    if(offsets_.rigReady)return true;
    const std::uint32_t rigCls=FindNameId(L"KFVRWeaponRig");
    if(!rigCls)return false;
    offsets_.clsKFVRWeaponRig=rigCls;

    TArrayRaw arr{};
    if(!SafeRead(gObjectsAddr_,&arr,sizeof(arr))||!arr.data||arr.count==0||arr.count>500000u)return false;
    const auto* objs=reinterpret_cast<const std::uint32_t*>(arr.data);
    for(std::uint32_t i=0;i<arr.count;++i){
        const std::uint32_t obj=objs[i];
        if(obj<0x10000u)continue;
        if(*reinterpret_cast<const std::uint32_t*>(obj+4u)!=i)continue;
        if(ObjectOuterNameId(obj)!=rigCls)continue;
        const std::uint32_t clsName=ObjectClassNameId(obj);
        const std::uint32_t nameId=ObjectNameId(obj);
        wchar_t clsBuf[64]{},nameBuf[96]{};
        if(!ReadName(clsName,clsBuf,64)||!ReadName(nameId,nameBuf,96))continue;

        if(_wcsicmp(clsBuf,L"Function")==0){
            if(_wcsicmp(nameBuf,L"Tick")==0)offsets_.fnRigTick=nameId;
            continue;
        }
        const std::uint32_t off=*reinterpret_cast<const std::uint32_t*>(obj+76u);
        const std::uint32_t dim=*reinterpret_cast<const std::uint32_t*>(obj+56u);
        const std::uint32_t size=*reinterpret_cast<const std::uint32_t*>(obj+60u);
        if(dim!=1||off<44u||off>8192u)continue;

        if(_wcsicmp(clsBuf,L"StructProperty")==0){
            if(_wcsicmp(nameBuf,L"Tracking")==0&&size==144u)offsets_.rigTracking=off;
            else if(_wcsicmp(nameBuf,L"Feedback")==0&&size==28u)offsets_.rigFeedback=off;
            else if(_wcsicmp(nameBuf,L"LiveSettings")==0&&size==24u)offsets_.rigSettings=off;
            else if(_wcsicmp(nameBuf,L"HoloData")==0&&size==80u)offsets_.rigHoloData=off;
            else if(_wcsicmp(nameBuf,L"FbtData")==0&&size==84u)offsets_.rigFbtData=off;
            else if(_wcsicmp(nameBuf,L"MuzzleLocation")==0&&size==12u)offsets_.rigMuzzle=off;
            else if(_wcsicmp(nameBuf,L"AimRotation")==0&&size==12u)offsets_.rigAim=off;
        }else if(_wcsicmp(clsBuf,L"ObjectProperty")==0){
            if(_wcsicmp(nameBuf,L"Gun")==0&&size==4u)offsets_.rigGun=off;
            else if(_wcsicmp(nameBuf,L"HoloSight")==0&&size==4u)offsets_.rigHoloSight=off;
        }else if(_wcsicmp(clsBuf,L"BoolProperty")==0){
            const std::uint32_t mask=*reinterpret_cast<const std::uint32_t*>(obj+112u);
            if(_wcsicmp(nameBuf,L"bGenericAimActive")==0)offsets_.rigGenericAim={off,mask};
            else if(_wcsicmp(nameBuf,L"bGenericWantsFire")==0)offsets_.rigGenericWantsFire={off,mask};
            else if(_wcsicmp(nameBuf,L"bGenericWantsAltFire")==0)offsets_.rigGenericWantsAltFire={off,mask};
        }
    }
    offsets_.rigReady=offsets_.rigTracking&&offsets_.rigFeedback&&offsets_.fnRigTick;
    return offsets_.rigReady;
}

bool Ue2Reflection::IsActorDeleting(std::uint32_t addr) const noexcept {
    if(!offsets_.actorDeleteMe||addr<0x10000u)return false;
    std::uint32_t bits=0;
    return SafeRead(addr+offsets_.actorDeleteMe.offset,&bits,4)&&(bits&offsets_.actorDeleteMe.mask)!=0;
}

bool Ue2Reflection::IsWorldAlive(const ActiveWorld& w) const noexcept {
    if(!w.valid||!offsets_.coreReady||w.controller<0x10000u||w.level<0x10000u||w.viewport<0x10000u)return false;
    if(SafeU32(w.controller+4u)!=w.controllerIndex)return false;
    if(SafeU32(w.level+4u)!=w.levelIndex)return false;
    if(SafeU32(w.controller+offsets_.actorLevel)!=w.level)return false;
    if(SafeU32(w.controller+offsets_.pcPlayer)!=w.viewport)return false;
    if(IsActorDeleting(w.controller)||IsActorDeleting(w.level))return false;
    if(w.rig){
        if(SafeU32(w.rig+4u)!=w.rigIndex||SafeU32(w.rig+0x28u)!=w.rigClass||
           SafeU32(w.rig+offsets_.actorOwner)!=w.controller||SafeU32(w.rig+offsets_.actorLevel)!=w.level||
           IsActorDeleting(w.rig))
            return false;
    }
    return true;
}

bool Ue2Reflection::IsClientOrStandalone(const ActiveWorld& w) const noexcept {
    if(!IsWorldAlive(w))return false;
    unsigned char mode=255;
    // Allow NM_Standalone (0), NM_ListenServer (2), and NM_Client (3); exclude NM_DedicatedServer (1).
    return SafeRead(w.level+offsets_.levelNetMode,&mode,1)&&(mode==0||mode==2||mode==3);
}

std::uint32_t Ue2Reflection::CurrentPawn(const ActiveWorld& w) const noexcept {
    if(!IsWorldAlive(w))return 0;
    const std::uint32_t pawn=SafeU32(w.controller+offsets_.controllerPawn);
    if(pawn<0x10000u)return 0;
    if(SafeU32(pawn+offsets_.pawnController)!=w.controller||SafeU32(pawn+offsets_.actorLevel)!=w.level)return 0;
    return pawn;
}

bool Ue2Reflection::IsLivingLocalPawn(const ActiveWorld& w,std::uint32_t& outPawn) const noexcept {
    outPawn=0;
    if(!IsClientOrStandalone(w))return false;
    if(SafeU32(w.level+offsets_.levelPauser)!=0)return false;
    const std::uint32_t pawn=CurrentPawn(w);
    if(!pawn)return false;
    int health=0;
    if(!SafeRead(pawn+offsets_.pawnHealth,&health,4)||health<=0)return false;
    outPawn=pawn;
    return true;
}

void Ue2Reflection::RefreshDynamicNames() noexcept {
    if(!gNamesAddr_)return;
    // UE2 PurgeGarbage() frees unreferenced FName entries (especially dynamic mutator packages
    // like KFVRGameplay.u) during LoadMap; reloading the package assigns NEW FName indices!
    // Re-resolve every reflected class & function FName ID directly from live FName::Names.
    if(const auto id=FindNameId(L"KFPlayerController"))offsets_.clsKFPlayerController=id;
    offsets_.clsKFVRWeaponRig=FindNameId(L"KFVRWeaponRig");
    if(const auto id=FindNameId(L"Tick"))offsets_.fnRigTick=id;
    if(const auto id=FindNameId(L"PlayerTick"))offsets_.fnPlayerTick=id;
    if(const auto id=FindNameId(L"UpdateRotation"))offsets_.fnUpdateRotation=id;
    if(const auto id=FindNameId(L"PlayerCalcView"))offsets_.fnPlayerCalcView=id;
    if(const auto id=FindNameId(L"RenderOverlays"))offsets_.fnRenderOverlays=id;
    if(const auto id=FindNameId(L"ClientStopFire"))offsets_.fnClientStopFire=id;
    if(const auto id=FindNameId(L"SetRecoil"))offsets_.fnSetRecoil=id;
    if(const auto id=FindNameId(L"RecoilHandler"))offsets_.fnRecoilHandler=id;
    if(const auto id=FindNameId(L"HandleRecoil"))offsets_.fnHandleRecoil=id;
    if(const auto id=FindNameId(L"ShakeView"))offsets_.fnShakeView=id;
    if(const auto id=FindNameId(L"WeaponShakeView"))offsets_.fnWeaponShakeView=id;
    if(const auto id=FindNameId(L"ModeDoFire"))offsets_.fnModeDoFire=id;
    if(const auto id=FindNameId(L"DoFireEffect"))offsets_.fnDoFireEffect=id;
    if(const auto id=FindNameId(L"AdjustAim"))offsets_.fnAdjustAim=id;
    if(const auto id=FindNameId(L"GetFireStart"))offsets_.fnGetFireStart=id;
    if(const auto id=FindNameId(L"GetEffectStart"))offsets_.fnGetEffectStart=id;
    if(const auto id=FindNameId(L"EyePosition"))offsets_.fnEyePosition=id;
    if(const auto id=FindNameId(L"Destroyed"))offsets_.fnDestroyed=id;
    if(const auto id=FindNameId(L"ClientTravel"))offsets_.fnClientTravel=id;
    if(const auto id=FindNameId(L"ServerTravel"))offsets_.fnServerTravel=id;
    if(offsets_.clsKFVRWeaponRig)namesDirty_=false;
}

bool Ue2Reflection::TryBindRig(ActiveWorld& world,std::uint32_t candidateRig,bool allowNameRescan) noexcept {
    if(!offsets_.coreReady||candidateRig<0x10000u)return false;
    if(!offsets_.rigReady&&!ResolveRigOffsets())return false;
    const std::uint32_t clsName=ObjectClassNameId(candidateRig);
    if(!offsets_.clsKFVRWeaponRig||clsName!=offsets_.clsKFVRWeaponRig){
        if(!allowNameRescan&&!namesDirty_&&offsets_.clsKFVRWeaponRig)return false;
        if(!NameEquals(clsName,L"KFVRWeaponRig"))return false;
        RefreshDynamicNames();
        if(!offsets_.clsKFVRWeaponRig||clsName!=offsets_.clsKFVRWeaponRig)return false;
    }
    if(IsActorDeleting(candidateRig))return false;
    const std::uint32_t ownerPc=SafeU32(candidateRig+offsets_.actorOwner);
    const std::uint32_t lvl=SafeU32(candidateRig+offsets_.actorLevel);
    if(ownerPc<0x10000u||lvl<0x10000u)return false;
    // Walk UClass::SuperField (+0x2C) so subclasses like KFStoryGame.KFPlayerController_Story
    // (used by all KFO-* Objective maps!) and custom mod PlayerControllers bind identically!
    if(!IsObjectA(ownerPc,offsets_.clsKFPlayerController))return false;
    if(IsActorDeleting(ownerPc)||IsActorDeleting(lvl))return false;
    const std::uint32_t vp=SafeU32(ownerPc+offsets_.pcPlayer);
    if(vp<0x10000u)return false;
    if(SafeU32(ownerPc+offsets_.actorLevel)!=lvl)return false;
    unsigned char mode=255;
    if(!SafeRead(lvl+offsets_.levelNetMode,&mode,1)||(mode!=0&&mode!=2&&mode!=3))return false;
    // Re-anchor ActiveWorld directly from the live ticking KFVRWeaponRig so same-map
    // ClientTravel (e.g. KF-Offices -> KF-Offices) never stays stuck on an old PC/Level!
    world.controller=ownerPc;
    world.controllerIndex=SafeU32(ownerPc+4u);
    world.viewport=vp;
    world.level=lvl;
    world.levelIndex=SafeU32(lvl+4u);
    world.rig=candidateRig;
    world.rigIndex=SafeU32(candidateRig+4u);
    world.rigClass=SafeU32(candidateRig+0x28u);
    world.valid=true;
    return true;
}

bool Ue2Reflection::RefreshWorld(ActiveWorld& world,bool allowScan) noexcept {
    if(!gNamesAddr_&&!Initialize())return false;
    if(!offsets_.coreReady){
        if(!allowScan)return false;
        const auto now=GetTickCount64();
        if(now-lastScanTick_<200)return false;
        lastScanTick_=now;
        if(!ResolveCoreOffsets())return false;
    }
    if(IsWorldAlive(world)){
        // If the world is alive but we haven't seen a KFVRWeaponRig yet, periodically check for it.
        if(world.rig||!allowScan)return true;
        const auto now=GetTickCount64();
        if(now-lastScanTick_<250)return true;
        lastScanTick_=now;
        if(namesDirty_||!offsets_.clsKFVRWeaponRig)RefreshDynamicNames();
        ResolveRigOffsets();
        if(!offsets_.clsKFVRWeaponRig)return true;
        TArrayRaw arr{};
        if(!SafeRead(gObjectsAddr_,&arr,sizeof(arr))||!arr.data||arr.count>500000u)return true;
        const auto* objs=reinterpret_cast<const std::uint32_t*>(arr.data);
        for(std::uint32_t i=0;i<arr.count;++i){
            const std::uint32_t obj=objs[i];
            if(obj<0x10000u)continue;
            if(*reinterpret_cast<const std::uint32_t*>(obj+4u)!=i)continue;
            if(ObjectClassNameId(obj)!=offsets_.clsKFVRWeaponRig)continue;
            if(IsActorDeleting(obj))continue;
            if(SafeU32(obj+offsets_.actorOwner)==world.controller&&SafeU32(obj+offsets_.actorLevel)==world.level){
                world.rig=obj;world.rigIndex=i;world.rigClass=SafeU32(obj+0x28u);
                break;
            }
        }
        return true;
    }

    world={};
    if(!allowScan)return false;
    const auto now=GetTickCount64();
    if(now-lastScanTick_<200)return false;
    lastScanTick_=now;
    RefreshDynamicNames();

    TArrayRaw arr{};
    if(!SafeRead(gObjectsAddr_,&arr,sizeof(arr))||!arr.data||arr.count==0||arr.count>500000u)return false;
    const auto* objs=reinterpret_cast<const std::uint32_t*>(arr.data);

    std::uint32_t foundPc=0,foundPcIdx=0,foundVp=0,foundLvl=0,foundLvlIdx=0;
    std::uint32_t fallbackPc=0,fallbackPcIdx=0,fallbackVp=0,fallbackLvl=0,fallbackLvlIdx=0;
    // Scan newest objects first and prefer a KFPlayerController with an active Pawn so
    // same-map travel never rebinds a pre-GC PlayerController from the previous match.
    for(std::uint32_t i=arr.count;i-->0;){
        const std::uint32_t obj=objs[i];
        if(obj<0x10000u)continue;
        if(*reinterpret_cast<const std::uint32_t*>(obj+4u)!=i)continue;
        if(!IsObjectA(obj,offsets_.clsKFPlayerController))continue;
        if(IsActorDeleting(obj))continue;
        const std::uint32_t vp=SafeU32(obj+offsets_.pcPlayer);
        const std::uint32_t lvl=SafeU32(obj+offsets_.actorLevel);
        if(vp<0x10000u||lvl<0x10000u||IsActorDeleting(lvl))continue;
        unsigned char mode=255;
        if(!SafeRead(lvl+offsets_.levelNetMode,&mode,1)||(mode!=0&&mode!=2&&mode!=3))continue;
        if(!fallbackPc){
            fallbackPc=obj;fallbackPcIdx=i;fallbackVp=vp;fallbackLvl=lvl;fallbackLvlIdx=SafeU32(lvl+4u);
        }
        const std::uint32_t pwn=SafeU32(obj+offsets_.controllerPawn);
        if(pwn>=0x10000u&&SafeU32(pwn+offsets_.pawnController)==obj&&SafeU32(pwn+offsets_.actorLevel)==lvl){
            foundPc=obj;foundPcIdx=i;foundVp=vp;foundLvl=lvl;foundLvlIdx=SafeU32(lvl+4u);
            break;
        }
    }
    if(!foundPc){
        foundPc=fallbackPc;foundPcIdx=fallbackPcIdx;foundVp=fallbackVp;foundLvl=fallbackLvl;foundLvlIdx=fallbackLvlIdx;
    }
    if(!foundPc)return false;

    world.controller=foundPc;world.controllerIndex=foundPcIdx;
    world.viewport=foundVp;world.level=foundLvl;world.levelIndex=foundLvlIdx;
    world.valid=true;

    ResolveRigOffsets();
    if(offsets_.clsKFVRWeaponRig){
        for(std::uint32_t i=arr.count;i-->0;){
            const std::uint32_t obj=objs[i];
            if(obj<0x10000u)continue;
            if(*reinterpret_cast<const std::uint32_t*>(obj+4u)!=i)continue;
            if(ObjectClassNameId(obj)!=offsets_.clsKFVRWeaponRig)continue;
            if(IsActorDeleting(obj))continue;
            if(SafeU32(obj+offsets_.actorOwner)==world.controller&&SafeU32(obj+offsets_.actorLevel)==world.level){
                world.rig=obj;world.rigIndex=i;world.rigClass=SafeU32(obj+0x28u);
                break;
            }
        }
    }
    return true;
}

}
