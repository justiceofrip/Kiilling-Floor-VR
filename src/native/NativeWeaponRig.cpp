#include "NativeWeaponRig.h"
#include "NativeCamera.h"
#include "NativeEyeBridge.h"
#include "kfvr/interaction/TrackedWeapon.h"
#include "kfvr/interaction/FingerPose.h"
#include "kfvr/interaction/TrackingMath.h"
#include "kfvr/interaction/ControllerSampleClock.h"
#include <Windows.h>
#include <cmath>
#include <cstring>
#include <numbers>

namespace kfvr::native {
namespace {
struct Packet {
    math::Vec3 leftPosition{};ue2::Rotator leftRotation{};
    math::Vec3 rightPosition{};ue2::Rotator rightRotation{};
    float leftTrigger=0,leftGrip=0,rightTrigger=0,rightGrip=0;
    float leftThumb=0,leftIndex=0,leftCurl=0,rightThumb=0,rightIndex=0,rightCurl=0;
    math::Vec3 headPosition{};ue2::Rotator headRotation{};ue2::Rotator bodyRotation{};float units=0;
    int flags=0,serial=0,inputSerial=0;float inputSeconds=0;
};
static_assert(sizeof(Packet)==144&&offsetof(Packet,headPosition)==88&&offsetof(Packet,headRotation)==100&&offsetof(Packet,bodyRotation)==112&&offsetof(Packet,serial)==132&&offsetof(Packet,inputSerial)==136&&offsetof(Packet,inputSeconds)==140);

struct Feedback {
    unsigned serial;float left,right;int leftMs,rightMs;unsigned leftSerial,rightSerial;
};
static_assert(sizeof(Feedback)==28);

struct FbtWire {
    math::Vec3 waistPos{};ue2::Rotator waistRot{};
    math::Vec3 leftFootPos{};ue2::Rotator leftFootRot{};
    math::Vec3 rightFootPos{};ue2::Rotator rightFootRot{};
    int flags=0,serial=0,reserved=0;
};
static_assert(sizeof(FbtWire)==84);

runtime::TrackingFrame gTracking{};
DWORD gThread=0;
bool gAnchor=false;
std::uint32_t gBoundRig=0;
unsigned gFeedbackSerial=0,gLeftFeedbackSerial=0,gRightFeedbackSerial=0;
std::uint64_t gControlSpace=0;
int gSerial=0,gInputSerial=0;
interaction::ControllerSampleClock gInputClock{};
struct SettingsWire {
    int version;
    int flags;
    float snapDegrees;
    float smoothSpeedDeg;
    float heightOffsetMetres;
    int serial;
};
static_assert(sizeof(SettingsWire)==24);
LiveVrSettings gLiveSettings{};

GenericAimState gGenericAim{};

bool Read(std::uint32_t at,void* p,std::size_t bytes) noexcept {
    SIZE_T n=0;return at>=0x10000u&&ReadProcessMemory(GetCurrentProcess(),reinterpret_cast<const void*>(at),p,bytes,&n)&&n==bytes;
}
std::uint32_t U32(std::uint32_t at) noexcept {std::uint32_t v=0;Read(at,&v,4);return v;}

std::optional<ue2::Rotator> Rotation(const math::Matrix4& m) noexcept {
    if(!interaction::InverseRigid(m))return {};
    const auto& f=m.values[2];
    const double horizontal=std::hypot(f[0],f[1]);
    const double pitch=std::atan2(f[2],horizontal);
    const double yaw=horizontal<.0001?std::atan2(-m.values[0][0],m.values[0][1]):std::atan2(f[1],f[0]);
    const double roll=horizontal<.0001?0:std::atan2(-m.values[0][2],m.values[1][2]);
    auto units=[](double x){return int(std::lround(x*65536/(2*std::numbers::pi)));};
    return ue2::Rotator{units(pitch),units(yaw),units(roll)};
}
}

float gHeadYawOffsetRad=0.f;

void CaptureWeaponAnchor(const runtime::TrackingFrame& frame) noexcept {
    gTracking=frame;gThread=GetCurrentThreadId();gAnchor=frame.headValid&&frame.focused;
    if(gAnchor){
        if(const auto rel=math::MakeRelativePose(frame.referenceHead,frame.head)){
            // OpenXR right-handed Y-up: forward is (0,0,-1); yaw right is positive around -Y.
            const auto& q=rel->orientation;
            const float fx=-(2.f*(q.x*q.z+q.w*q.y));
            const float fz=-(1.f-2.f*(q.x*q.x+q.y*q.y));
            gHeadYawOffsetRad=std::atan2(fx,-fz);
        }
    }else gHeadYawOffsetRad=0.f;
}
float CurrentHeadYawOffsetRadians() noexcept { return gHeadYawOffsetRad; }

bool SolveCurrentHeadWorldPose(const Ue2Reflection& refl,const ActiveWorld& world,float unitsPerMetre,math::Vec3& outPos,ue2::Rotator& outRot) noexcept {
    if(!gAnchor||gThread!=GetCurrentThreadId())return false;
    const float extraHeightUU=gLiveSettings.valid?(gLiveSettings.heightOffsetMetres*unitsPerMetre):0.f;
    const auto currentBody=ReadTrackedBody(refl,world,extraHeightUU);
    if(!currentBody)return false;
    const auto head=interaction::SolveTrackedWeapon(currentBody->camera,gTracking.referenceHead,gTracking.head,{},unitsPerMetre);
    if(!head)return false;
    if(!std::isfinite(head->fireOrigin.x)||!std::isfinite(head->fireOrigin.y)||!std::isfinite(head->fireOrigin.z))return false;
    const auto headRot=Rotation(head->weaponWorld);
    if(!headRot)return false;
    outPos=head->fireOrigin;
    outRot=*headRot;
    return true;
}

void ResetWeaponRigState() noexcept {
    gBoundRig=0;gAnchor=false;gControlSpace=0;gGenericAim={};
    gLiveSettings.sirenTremorIntensity=0.f;
    gLiveSettings.sirenComfortMode=false;
    gLiveSettings.sirenDirX=0.f;
    SendEyeBridgePostProcess({});
}

void UpdateWeaponRig(const Ue2Reflection& refl,const ActiveWorld& world,float unitsPerMetre,bool active) noexcept {
    const auto& o=refl.Offsets();
    if(!o.rigReady||!world.rig)return;
    if(gBoundRig!=world.rig){
        gBoundRig=world.rig;
        gFeedbackSerial=U32(world.rig+o.rigFeedback);
        gLeftFeedbackSerial=U32(world.rig+o.rigFeedback+20u);
        gRightFeedbackSerial=U32(world.rig+o.rigFeedback+24u);
        gGenericAim={};
        // Reset input clock & control space cleanly on map travel / new rig spawn so
        // pre-travel timestamps or space generations can never stall tracking on the new map.
        gInputClock.Reset();
        gControlSpace=0;
    }

    Packet packet{};
    packet.units=unitsPerMetre;
    packet.serial=++gSerial;
    FbtWire fbt{};
    fbt.serial=packet.serial;

    std::uint32_t pawn=0;
    xr::ControllerFrame controls{};std::uint64_t sequence=0;
    const bool vrReady=active&&gAnchor&&gThread==GetCurrentThreadId();
    const bool haveControls=vrReady&&ReadEyeBridgeControls(controls,sequence)&&controls.focused&&controls.spaceGeneration==gTracking.spaceGeneration;
    const bool playing=vrReady&&refl.IsLivingLocalPawn(world,pawn);

    if(vrReady&&haveControls){
        const auto sample=gInputClock.Update(sequence,controls.predictedNs);
        packet.inputSeconds=sample.seconds;
        if(sample.valid&&sample.fresh)++gInputSerial;
        const bool changedSpace=gControlSpace&&gControlSpace!=controls.spaceGeneration;
        gControlSpace=controls.spaceGeneration;
        const float extraHeightUU=gLiveSettings.valid?(gLiveSettings.heightOffsetMetres*unitsPerMetre):0.f;
        // When alive on the local pawn, solve against the full tracked body. When dead,
        // spectating, or on MatchOver/Boss victory cameras, fall back to the exact same
        // horizon-leveled stereo camera used by RenderTrackedCamera so 3D VR menus
        // (End-of-Match popup, Next Map Vote, Pause menu) keep live HMD + hand laser tracking!
        std::optional<TrackedBody> currentBody=playing?ReadTrackedBody(refl,world,extraHeightUU):std::nullopt;
        bool usingFallbackCam=false;
        if(!currentBody){
            currentBody=ReadLeveledFallbackCamera(refl,world,nullptr);
            usingFallbackCam=true;
            packet.flags|=0x40000; // bit 18: pawn dead or non-pawn ViewTarget (menu/laser only, no live guns)
        }
        if(currentBody&&!changedSpace&&sample.valid&&!sample.neutralReset){
            packet.bodyRotation=currentBody->heading;
            const auto* body=&currentBody->camera;
            const auto head=interaction::SolveTrackedWeapon(*body,gTracking.referenceHead,gTracking.head,{},unitsPerMetre);
            if(head){
                packet.headPosition=head->fireOrigin;
                if(const auto headRot=Rotation(head->weaponWorld)){
                    packet.headRotation=*headRot;
                    packet.flags|=64; // bit 6: valid tracked HMD head orientation
                }
            }
            // Bit 10 (1024): physical HMD crouch when headset drops >28 cm below standing reference (disabled in seated mode).
            if(!usingFallbackCam&&!gLiveSettings.seatedMode){
                if(const auto headRel=math::MakeRelativePose(gTracking.referenceHead,gTracking.head)){
                    if(headRel->position.y<-0.28f)packet.flags|=1024;
                }
            }
            // Bit 7 (128): left menu button -> 3D VR Pause Menu toggle.
            if(controls.hands[0].gripValid&&controls.hands[0].menu)packet.flags|=128;
            // Bit 11 (2048): left stick click; Bit 12 (4096): right stick click -> weapon fire-mode toggle!
            if(controls.hands[0].gripValid&&controls.hands[0].stickClick)packet.flags|=2048;
            if(controls.hands[1].gripValid&&controls.hands[1].stickClick)packet.flags|=4096;
            // Bit 8 (256): turn-stick up -> jump / grow rig zone; Bit 9 (512): turn-stick down -> crouch / shrink rig zone;
            // Bit 13 (8192): turn-stick left -> rotate rig mannequin left; Bit 14 (16384): turn-stick right -> rotate right.
            const auto& turnStickHand=controls.hands[gLiveSettings.swapSticks?0:1];
            if(turnStickHand.gripValid){
                if(turnStickHand.stickY>0.72f)packet.flags|=256;
                if(turnStickHand.stickY<-0.72f)packet.flags|=512;
                if(turnStickHand.stickX<-0.55f)packet.flags|=8192;
                if(turnStickHand.stickX>0.55f)packet.flags|=16384;
            }
            for(unsigned i=0;i<2;++i){
                const auto& hand=controls.hands[i];
                if(!hand.gripValid||!hand.aimValid)continue;
                const auto presentation=interaction::ControllerPresentationPose(hand.gripPose,hand.aimPose);
                if(!presentation)continue;
                const auto pose=interaction::SolveTrackedWeapon(*body,gTracking.referenceHead,*presentation,{},unitsPerMetre);
                if(!pose)continue;
                const auto rotation=Rotation(pose->weaponWorld);
                if(!rotation)continue;
                const auto relative=math::MakeRelativePose(gTracking.referenceHead,hand.gripPose);
                if(!relative||std::hypot(relative->position.x,relative->position.y,relative->position.z)>3.f)continue;
                const auto curl=interaction::ControllerFingerCurls(hand);
                packet.flags|=1<<i;
                if(hand.primary)packet.flags|=4<<i;
                if(hand.secondary)packet.flags|=16<<i;
                if(i){
                    packet.rightPosition=pose->fireOrigin;packet.rightRotation=*rotation;
                    packet.rightTrigger=hand.trigger;packet.rightGrip=hand.squeeze;
                    packet.rightThumb=curl[0];packet.rightIndex=curl[1];packet.rightCurl=curl[2];
                }else{
                    packet.leftPosition=pose->fireOrigin;packet.leftRotation=*rotation;
                    packet.leftTrigger=hand.trigger;packet.leftGrip=hand.squeeze;
                    packet.leftThumb=curl[0];packet.leftIndex=curl[1];packet.leftCurl=curl[2];
                }
            }
            if((packet.flags&3)==0)packet.flags|=0x200000;
            // Solve optional OpenXR FBT trackers (0=waist, 1=left_foot, 2=right_foot) in the exact same
            // body-relative world coordinate space as hands & HMD, with a 3.0m safety box clamp!
            if(!usingFallbackCam&&o.rigFbtData){
                for(unsigned t=0;t<3;++t){
                    const auto& tr=controls.trackers[t];
                    if(!tr.valid)continue;
                    const auto relative=math::MakeRelativePose(gTracking.referenceHead,tr.pose);
                    if(!relative||std::hypot(relative->position.x,relative->position.y,relative->position.z)>3.0f)continue;
                    const auto solved=interaction::SolveTrackedWeapon(*body,gTracking.referenceHead,tr.pose,{},unitsPerMetre);
                    if(!solved)continue;
                    const auto rot=Rotation(solved->weaponWorld);
                    if(!rot)continue;
                    if(!std::isfinite(solved->fireOrigin.x)||!std::isfinite(solved->fireOrigin.y)||!std::isfinite(solved->fireOrigin.z))continue;
                    fbt.flags|=(1<<t);
                    if(t==0){fbt.waistPos=solved->fireOrigin;fbt.waistRot=*rot;}
                    else if(t==1){fbt.leftFootPos=solved->fireOrigin;fbt.leftFootRot=*rot;}
                    else{fbt.rightFootPos=solved->fireOrigin;fbt.rightFootRot=*rot;}
                }
            }
        }else{
            if(!currentBody)packet.flags|=0x80000;
            if(changedSpace||!sample.valid||sample.neutralReset)packet.flags|=0x100000;
        }
    }else{
        if(!vrReady)packet.flags|=0x10000;
        if(!haveControls)packet.flags|=0x20000;
        if(!playing)packet.flags|=0x40000;
    }
    packet.inputSerial=gInputSerial;

    Feedback feedback{};
    if(Read(world.rig+o.rigFeedback,&feedback,sizeof(feedback))&&feedback.serial!=gFeedbackSerial){
        const bool leftChanged=feedback.leftSerial!=gLeftFeedbackSerial;
        const bool rightChanged=feedback.rightSerial!=gRightFeedbackSerial;
        gFeedbackSerial=feedback.serial;gLeftFeedbackSerial=feedback.leftSerial;gRightFeedbackSerial=feedback.rightSerial;
        // Allow queued feedback (including lethal damage death pulses!) to reach OpenXR
        // even on the exact frame the local pawn's Health drops to <= 0.
        if(haveControls&&sequence&&
           std::isfinite(feedback.left)&&std::isfinite(feedback.right)&&
           feedback.left>=0&&feedback.left<=1&&feedback.right>=0&&feedback.right<=1&&
           feedback.leftMs>=0&&feedback.leftMs<=100&&feedback.rightMs>=0&&feedback.rightMs<=100){
            SendEyeBridgeHaptics(sequence,{
                leftChanged?xr::HapticPulse{feedback.left,unsigned(feedback.leftMs)}:xr::HapticPulse{},
                rightChanged?xr::HapticPulse{feedback.right,unsigned(feedback.rightMs)}:xr::HapticPulse{}});
        }
    }

    if(o.rigSettings){
        SettingsWire sw{};
        if(Read(world.rig+o.rigSettings,&sw,sizeof(sw))&&sw.version==1&&sw.serial>0){
            gLiveSettings.valid=true;
            gLiveSettings.smoothTurn=(sw.flags&1)!=0;
            gLiveSettings.headOrientedMove=(sw.flags&2)!=0;
            gLiveSettings.swapSticks=(sw.flags&4)!=0;
            gLiveSettings.seatedMode=(sw.flags&8)!=0;
            gLiveSettings.vignetteLevel=(sw.flags>>4)&3;
            gLiveSettings.suppressTurn=(sw.flags&64)!=0;
            const float sirenInt=static_cast<float>((sw.flags>>8)&15)/15.f;
            const bool sirenComf=(sw.flags&0x1000)!=0;
            const int dirBucket=static_cast<int>((sw.flags>>13)&15);
            const float sirenDir=std::clamp((static_cast<float>(dirBucket)-7.0f)/7.0f,-1.0f,1.0f);
            gLiveSettings.sirenTremorIntensity=sirenComf?0.f:sirenInt;
            gLiveSettings.sirenComfortMode=sirenComf;
            gLiveSettings.sirenDirX=sirenDir;
            runtime::PostProcessParams pfx{};
            pfx.sirenIntensity=sirenInt;
            pfx.sirenComfort=sirenComf?1.f:0.f;
            pfx.sirenDirX=sirenDir;
            SendEyeBridgePostProcess(pfx);
            if(std::isfinite(sw.snapDegrees)&&sw.snapDegrees>=15.f&&sw.snapDegrees<=90.f)gLiveSettings.snapDegrees=sw.snapDegrees;
            if(std::isfinite(sw.smoothSpeedDeg)&&sw.smoothSpeedDeg>=45.f&&sw.smoothSpeedDeg<=360.f)gLiveSettings.smoothSpeedDeg=sw.smoothSpeedDeg;
            if(std::isfinite(sw.heightOffsetMetres)&&std::abs(sw.heightOffsetMetres)<=0.8f)gLiveSettings.heightOffsetMetres=sw.heightOffsetMetres;
        }
    }

    std::memcpy(reinterpret_cast<void*>(world.rig+o.rigTracking),&packet,sizeof(packet));
    if(o.rigFbtData)std::memcpy(reinterpret_cast<void*>(world.rig+o.rigFbtData),&fbt,sizeof(fbt));
}

void RefreshGenericAim(const Ue2Reflection& refl,const ActiveWorld& world) noexcept {
    gGenericAim={};
    const auto& o=refl.Offsets();
    if(!o.rigReady||!world.rig||!o.rigGun||!o.rigMuzzle||!o.rigAim||!o.rigGenericAim||!o.weaponFireMode)return;
    std::uint32_t pawn=0;
    if(!refl.IsLivingLocalPawn(world,pawn))return;

    const std::uint32_t aimBits=U32(world.rig+o.rigGenericAim.offset);
    if((aimBits&o.rigGenericAim.mask)==0)return;

    const std::uint32_t weapon=U32(world.rig+o.rigGun);
    if(weapon<0x10000u||U32(pawn+o.pawnWeapon)!=weapon)return;

    math::Vec3 pawnLoc{},muzzle{};ue2::Rotator aim{};
    if(!Read(pawn+o.actorLocation,&pawnLoc,12)||!Read(world.rig+o.rigMuzzle,&muzzle,12)||!Read(world.rig+o.rigAim,&aim,12))return;
    if(!std::isfinite(muzzle.x)||!std::isfinite(muzzle.y)||!std::isfinite(muzzle.z))return;

    gGenericAim.active=true;
    gGenericAim.weapon=weapon;
    gGenericAim.fireModes[0]=U32(weapon+o.weaponFireMode);
    gGenericAim.fireModes[1]=U32(weapon+o.weaponFireMode+4u);
    gGenericAim.pawn=pawn;
    gGenericAim.pawnLocation=pawnLoc;
    gGenericAim.muzzleLocation=muzzle;
    gGenericAim.aimRotation=aim;
    if(o.rigGenericWantsFire){
        gGenericAim.wantsFire=(U32(world.rig+o.rigGenericWantsFire.offset)&o.rigGenericWantsFire.mask)!=0;
    }
    if(o.rigGenericWantsAltFire){
        gGenericAim.wantsAltFire=(U32(world.rig+o.rigGenericWantsAltFire.offset)&o.rigGenericWantsAltFire.mask)!=0;
    }
}

const GenericAimState& CurrentGenericAim() noexcept { return gGenericAim; }
const LiveVrSettings& CurrentLiveSettings() noexcept { return gLiveSettings; }
}
