#pragma once
#include <array>
#include <cstdint>

namespace kfvr::native {

struct BoolField {
    std::uint32_t offset=0;
    std::uint32_t mask=0;
    explicit operator bool() const noexcept { return offset!=0 && mask!=0; }
};

struct ReflectedOffsets {
    bool coreReady=false;
    bool rigReady=false;
    // Actor / LevelInfo / Controller / PlayerController / Pawn / Weapon
    std::uint32_t actorLevel=0,actorOwner=0,actorLocation=0,actorRotation=0,actorDrawScale=0;
    BoolField actorHidden{},actorDeleteMe{};
    std::uint32_t levelNetMode=0,levelPauser=0;
    std::uint32_t controllerPawn=0;
    std::uint32_t pcPlayer=0,pcViewTarget=0;
    std::uint32_t kfPcRecoilRotator=0,kfPcRecoilSpeed=0;
    std::uint32_t roPcRecoilRotator=0,roPcAppliedRecoil=0,roPcRecoilRate=0,roPcRecoilSpeed=0;
    std::array<std::uint32_t,10> pcInput{}; // aBaseX,aBaseY,aBaseZ,aMouseX,aMouseY,aForward,aTurn,aStrafe,aUp,aLookUp
    std::uint32_t pawnHealth=0,pawnController=0,pawnEyeHeight=0,pawnWeapon=0;
    std::uint32_t weaponFireMode=0;
    // KFVRWeaponRig fields (resolved lazily once KFVRGameplay.u is loaded)
    std::uint32_t rigTracking=0,rigFeedback=0,rigSettings=0,rigHoloData=0,rigFbtData=0,rigHoloSight=0,rigMuzzle=0,rigAim=0,rigGun=0;
    BoolField rigGenericAim{},rigGenericWantsFire{},rigGenericWantsAltFire{};
    // FName IDs for hot-path event/function checks
    std::uint32_t fnPlayerTick=0,fnUpdateRotation=0,fnRigTick=0,fnPlayerCalcView=0;
    std::uint32_t fnDestroyed=0,fnClientTravel=0,fnServerTravel=0;
    std::uint32_t fnRenderOverlays=0,fnClientStopFire=0;
    std::uint32_t fnSetRecoil=0,fnRecoilHandler=0,fnHandleRecoil=0,fnShakeView=0,fnWeaponShakeView=0;
    std::uint32_t fnModeDoFire=0,fnDoFireEffect=0,fnAdjustAim=0,fnGetFireStart=0,fnGetEffectStart=0,fnEyePosition=0;
    // Cached class FName IDs for fast world discovery
    std::uint32_t clsKFPlayerController=0,clsKFVRWeaponRig=0;
};

struct ActiveWorld {
    std::uint32_t controller=0,controllerIndex=0;
    std::uint32_t viewport=0;
    std::uint32_t level=0,levelIndex=0;
    std::uint32_t rig=0,rigIndex=0,rigClass=0;
    bool valid=false;
};

class Ue2Reflection {
public:
    bool Initialize() noexcept;
    bool Ready() const noexcept { return offsets_.coreReady; }
    const ReflectedOffsets& Offsets() const noexcept { return offsets_; }

    // Validate cached pointers cheaply; re-scan GObjObjects automatically on map/pawn change.
    void OnLevelTravel() noexcept { namesDirty_=true; }
    void RefreshDynamicNames() noexcept;
    bool RefreshWorld(ActiveWorld& world,bool allowScan=true) noexcept;
    bool TryBindRig(ActiveWorld& world,std::uint32_t candidateRig,bool allowNameRescan=false) noexcept;
    bool IsWorldAlive(const ActiveWorld& world) const noexcept;
    bool IsClientOrStandalone(const ActiveWorld& world) const noexcept;
    std::uint32_t CurrentPawn(const ActiveWorld& world) const noexcept;
    bool IsLivingLocalPawn(const ActiveWorld& world,std::uint32_t& outPawn) const noexcept;
    std::uint32_t FindNameId(const wchar_t* text) const noexcept;

private:
    bool ResolveCoreOffsets() noexcept;
    bool ResolveRigOffsets() noexcept;
    bool ReadName(std::uint32_t index,wchar_t* out,std::size_t capacity) const noexcept;
    bool NameEquals(std::uint32_t index,const wchar_t* expected) const noexcept;
    bool IsActorDeleting(std::uint32_t addr) const noexcept;
    bool IsObjectA(std::uint32_t obj,std::uint32_t targetClassNameId) const noexcept;
    std::uint32_t ObjectNameId(std::uint32_t obj) const noexcept;
    std::uint32_t ObjectClassNameId(std::uint32_t obj) const noexcept;
    std::uint32_t ObjectOuterNameId(std::uint32_t obj) const noexcept;

    std::uint32_t gObjectsAddr_=0;
    std::uint32_t gNamesAddr_=0;
    std::uint64_t lastScanTick_=0;
    bool namesDirty_=false;
    ReflectedOffsets offsets_{};
};

}
