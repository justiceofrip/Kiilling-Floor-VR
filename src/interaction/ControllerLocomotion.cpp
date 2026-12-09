#include "kfvr/interaction/ControllerLocomotion.h"
#include <algorithm>
#include <cmath>
namespace kfvr::interaction {
LocomotionOutput ControllerLocomotion::Update(const xr::ControllerFrame* frame,std::uint64_t sequence,std::uint64_t owner,bool playing,float snapDegrees,float headYawRad,bool smoothTurn,float dt,float smoothSpeedDeg,bool swapSticks) noexcept {
 ActionSample sample{},turn{};bool valid=false,turnValid=false;
 if(frame){
  if(space_!=frame->spaceGeneration){space_=frame->spaceGeneration;policy_={};turnPolicy_={};}
  const auto& moveHand=frame->hands[swapSticks?1:0];
  const auto& turnHand=frame->hands[swapSticks?0:1];
  turnValid=owner&&sequence&&frame->spaceGeneration&&frame->predictedNs>0&&playing&&frame->focused&&turnHand.gripValid&&std::isfinite(turnHand.stickX)&&std::isfinite(turnHand.stickY)&&std::abs(turnHand.stickX)<=1&&std::abs(turnHand.stickY)<=1;
  if(turnValid){turn.owner=owner;turn.generation=sequence;turn.timeNs=turn.frameNs=frame->predictedNs;turn.focused=turn.tracked=turn.playing=turn.bindingsVerified=true;turn.turn=turnHand.stickX;turn.neutralAllowed=std::hypot(turnHand.stickX,turnHand.stickY)<=.2f;}
  valid=owner&&sequence&&frame->spaceGeneration&&frame->predictedNs>0&&playing&&frame->focused&&moveHand.gripValid&&std::isfinite(moveHand.stickX)&&std::isfinite(moveHand.stickY)&&std::abs(moveHand.stickX)<=1&&std::abs(moveHand.stickY)<=1;
  if(valid){
   sample.owner=owner;sample.generation=sequence;sample.timeNs=sample.frameNs=frame->predictedNs;
   sample.focused=sample.tracked=sample.playing=sample.bindingsVerified=true;
   const float length=std::hypot(moveHand.stickX,moveHand.stickY);sample.neutralAllowed=length<=.2f;
   if(length>.2f){const float amount=std::min(1.f,(length-.2f)/.8f);sample.forward=moveHand.stickY*amount/length;sample.strafe=moveHand.stickX*amount/length;}
  }
 }
 const auto output=policy_.Update(sample);
 float forward=output.forward,strafe=output.strafe;
 if(std::isfinite(headYawRad)&&headYawRad!=0.f&&(forward!=0.f||strafe!=0.f)){
  const float c=std::cos(headYawRad),s=std::sin(headYawRad);
  const float rf=forward*c-strafe*s;
  const float rs=forward*s+strafe*c;
  forward=rf;strafe=rs;
 }
 float turnDeg=0.f;
 if(smoothTurn){
  const float speed=std::clamp(smoothSpeedDeg,45.f,360.f);
  if(turnValid&&std::isfinite(dt)&&dt>0.f&&dt<=0.25f&&std::abs(turn.turn)>0.22f){
   const float sign=turn.turn>0.f?1.f:-1.f;
   const float mag=std::min(1.f,(std::abs(turn.turn)-0.22f)/0.78f);
   turnDeg=sign*mag*speed*dt;
  }
 }else{
  turnDeg=turnPolicy_.Update(turn,snapDegrees).turnDegrees;
 }
 return {valid,forward,strafe,turnValid,turnDeg};
}
}
