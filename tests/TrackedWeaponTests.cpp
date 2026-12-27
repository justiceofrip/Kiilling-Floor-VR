#include "kfvr/interaction/TrackedWeapon.h"
#include "kfvr/engine/Ue2Camera.h"
#include "kfvr/math/HoloCollimation.h"
#include <cmath>
#include <iostream>
#include <limits>
#include <stdexcept>
using namespace kfvr;
#define CHECK(x) do{if(!(x))throw std::runtime_error(#x);}while(false)
bool Near(float a,float b){return std::abs(a-b)<.001f;}
int main(){try{
    const auto body=ue2::CameraWorld({100,200,300},{0,0,0});CHECK(body);math::Pose reference{},grip{};grip.position={.2f,-.3f,-.4f};
    interaction::TrackedWeaponProfile profile;profile.weaponToMuzzle.position.z=-.2f;
    const auto gun=interaction::SolveTrackedWeapon(*body,reference,grip,profile,50);CHECK(gun);CHECK(Near(gun->fireOrigin.x,130)&&Near(gun->fireOrigin.y,210)&&Near(gun->fireOrigin.z,285));CHECK(Near(gun->fireDirection.x,1)&&Near(gun->fireDirection.y,0));
    // A changed head pose moves the view, never the fixed controller weapon.
    math::Pose looking;looking.orientation={0,.70710678f,0,.70710678f};const auto eye=ue2::BuildEye(*body,reference,looking,{-1,1,1,-1},50,5,65536);CHECK(eye);const auto still=interaction::SolveTrackedWeapon(*body,reference,grip,profile,50);CHECK(still&&still->weaponWorld.values==gun->weaponWorld.values);
    auto turnedBody=ue2::CameraWorld({100,200,300},{0,16384,0});const auto turned=interaction::SolveTrackedWeapon(*turnedBody,reference,grip,profile,50);CHECK(turned);CHECK(Near(turned->fireOrigin.x,90)&&Near(turned->fireOrigin.y,230)&&Near(turned->fireDirection.y,1));
    profile.gripToWeapon.orientation={0,.70710678f,0,.70710678f};const auto sideways=interaction::SolveTrackedWeapon(*body,reference,grip,profile,50);CHECK(sideways&&Near(sideways->fireDirection.y,-1));
    profile.gripToWeapon.orientation.w=std::numeric_limits<float>::quiet_NaN();CHECK(!interaction::SolveTrackedWeapon(*body,reference,grip,profile,50));CHECK(!interaction::SolveTrackedWeapon(*body,reference,grip,{},-1));
    // Measured controller profile: grip points 60 degrees above aim and has
    // a different origin. The new frame follows aim without translating hands.
    math::Pose physicalGrip{{.2f,-.3f,-.4f},{.5f,0,0,.8660254f}};
    math::Pose pointing{{.27f,-.34f,-.46f},{0,0,0,1}};
    auto presentation=interaction::ControllerPresentationPose(physicalGrip,pointing);CHECK(presentation);
    auto presented=interaction::SolveTrackedWeapon(*body,{},*presentation,{},50);CHECK(presented);
    CHECK(Near(presented->fireOrigin.x,120)&&Near(presented->fireOrigin.y,210)&&Near(presented->fireOrigin.z,285));
    CHECK(Near(presented->fireDirection.x,1)&&Near(presented->fireDirection.z,0));
    const auto rawGrip=interaction::SolveTrackedWeapon(*body,{},physicalGrip,{},50);CHECK(rawGrip&&rawGrip->fireDirection.z>.86f);
    // Pointer translation and quaternion sign cannot change presentation.
    pointing.position={2,3,4};pointing.orientation={0,0,0,-2};
    auto same=interaction::ControllerPresentationPose(physicalGrip,pointing);CHECK(same);
    auto sameWorld=interaction::SolveTrackedWeapon(*body,{},*same,{},50);CHECK(sameWorld&&sameWorld->weaponWorld.values==presented->weaponWorld.values);
    // Wrist turns follow the runtime pointer, with the physical grip anchored.
    pointing.orientation={0,.70710678f,0,.70710678f};
    auto rotated=interaction::ControllerPresentationPose(physicalGrip,pointing);CHECK(rotated);
    auto rotatedWorld=interaction::SolveTrackedWeapon(*body,{},*rotated,{},50);CHECK(rotatedWorld);
    CHECK(Near(rotatedWorld->fireDirection.y,-1)&&Near(rotatedWorld->fireOrigin.x,120));
    auto bad=physicalGrip;bad.orientation={0,0,0,0};CHECK(!interaction::ControllerPresentationPose(bad,pointing));
    bad=pointing;bad.position.x=std::numeric_limits<float>::infinity();CHECK(!interaction::ControllerPresentationPose(physicalGrip,bad));
    bad=pointing;bad.orientation.w=std::numeric_limits<float>::quiet_NaN();CHECK(!interaction::ControllerPresentationPose(physicalGrip,bad));
    math::Pose head;head.position={0,1.7f,0};const auto belt=interaction::BeltMagazinePoses(head,0);CHECK(belt);head.orientation={.70710678f,0,0,.70710678f};const auto down=interaction::BeltMagazinePoses(head,0);CHECK(down);for(unsigned i=0;i<2;++i){CHECK(Near((*belt)[i].position.y,1.05f));CHECK((*belt)[i].position.x==(*down)[i].position.x&&(*belt)[i].position.z==(*down)[i].position.z&&(*down)[i].orientation.w==1);}
    // True stereoscopic per-eye collimated holographic sight math
    math::HoloPacket holo{};
    holo.active=1;holo.circular=1;
    holo.lensCenter={25.f,0.f,0.f};holo.boreDir={1.f,0.f,0.f};
    holo.sightRight={0.f,1.f,0.f};holo.sightUp={0.f,0.f,1.f};
    holo.zeroPoint={1775.f,0.f,0.f}; // 35m ahead along +X at 50 UU/m
    holo.halfW=1.2f;holo.halfH=1.2f;holo.angularScale=0.030f;
    const auto hCenter=math::SolveHoloCollimation({0.f,0.f,0.f},holo);
    CHECK(hCenter.visible&&Near(hCenter.du,0.f)&&Near(hCenter.dv,0.f)&&Near(hCenter.position.x,24.75f));
    // Shifting eye sideways by +0.8 UU keeps ray aimed directly at 35m ZeroPoint (dot shifts ~+0.789 UU across lens!)
    const auto hOff=math::SolveHoloCollimation({0.f,0.8f,0.f},holo);
    CHECK(hOff.visible&&hOff.du>0.75f&&hOff.du<0.82f&&Near(hOff.dv,0.f));
    // Verify ray from off-axis eye through glass reticle hits exact 35m ZeroPoint (zero parallax error!)
    const float rayDx=hOff.position.x+0.25f-0.f,rayDy=hOff.position.y-0.8f;
    const float projYAtZero=0.8f+(rayDy/rayDx)*1775.f;
    CHECK(std::abs(projYAtZero)<0.02f);
    // Stereo pair: left eye (-1.6 UU) clips out of narrow 1.2 UU tube while right eye (+0.4 UU) sees crisp dot
    CHECK(!math::SolveHoloCollimation({0.f,-1.6f,0.f},holo).visible);
    CHECK(math::SolveHoloCollimation({0.f,0.4f,0.f},holo).visible);
    // Rectangular EOTech window clips corners cleanly outside halfW/halfH while accepting wide horizontal shift
    holo.circular=0;holo.halfW=2.0f;holo.halfH=1.0f;
    CHECK(math::SolveHoloCollimation({0.f,1.6f,0.5f},holo).visible);
    CHECK(!math::SolveHoloCollimation({0.f,1.6f,1.3f},holo).visible);
    // Eye ahead of glass or invalid packet stays hidden
    CHECK(!math::SolveHoloCollimation({30.f,0.f,0.f},holo).visible);
    holo.active=0;CHECK(!math::SolveHoloCollimation({0.f,0.f,0.f},holo).visible);
    std::cout<<"Controller-owned KF weapon/muzzle mapping, body turns, model calibration, head independence, upright belt poses and stereo holo collimation passed\n";return 0;
}catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}}
