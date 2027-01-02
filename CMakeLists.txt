cmake_minimum_required(VERSION 3.24)
project(KFVR VERSION 0.2.0 LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(MSVC)
  add_compile_options(/W4 /permissive-)
  set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
endif()
include(CTest)

add_library(KFVRCore STATIC
  src/math/StereoMath.cpp
  src/math/StereoCulling.cpp
  src/math/WeaponPoseMath.cpp
  src/interaction/TrackingMath.cpp
  src/interaction/ComfortControls.cpp
  src/interaction/TrackedWeapon.cpp
  src/interaction/ActionPolicy.cpp
  src/interaction/ControllerLocomotion.cpp
  src/runtime/FrameCoordinator.cpp
  src/ipc/FrameProtocol.cpp
  src/ipc/InputProtocol.cpp
  src/engine/Ue2Camera.cpp)
target_include_directories(KFVRCore PUBLIC include include/kfvr/interaction include/kfvr/math)

if(BUILD_TESTING)
  foreach(name StereoCulling FrameProtocol PresentationPolicy SharedTextureProtocol CoreMath FrameCoordinator ActionPolicy ControllerLocomotion TrackedWeapon Ue2Camera InputProtocol FingerPose TrackingReference ControllerSampleClock)
    add_executable(${name}Tests tests/${name}Tests.cpp)
    target_link_libraries(${name}Tests PRIVATE KFVRCore)
    add_test(NAME ${name} COMMAND ${name}Tests)
  endforeach()
endif()

if(WIN32)
  add_library(KFVRD3D11 STATIC src/graphics/d3d11/D3D11SharedPair.cpp)
  target_include_directories(KFVRD3D11 PUBLIC include)
  target_compile_definitions(KFVRD3D11 PUBLIC WIN32_LEAN_AND_MEAN NOMINMAX)
  target_link_libraries(KFVRD3D11 PUBLIC ole32)

  add_library(KFVRD3D9Cpu STATIC src/graphics/d3d9/D3D9CpuPair.cpp)
  target_link_libraries(KFVRD3D9Cpu PUBLIC KFVRD3D11 d3d9)

  add_library(KFVRD3D9Gpu STATIC src/graphics/d3d9/D3D9GpuPair.cpp)
  target_link_libraries(KFVRD3D9Gpu PUBLIC KFVRD3D11 d3d9 ole32 dxguid)

  add_library(KFVRFrameChannel STATIC src/platform/windows/FrameChannel.cpp src/ipc/RemoteFrameProvider.cpp)
  target_link_libraries(KFVRFrameChannel PUBLIC KFVRCore ole32)
  target_compile_definitions(KFVRFrameChannel PUBLIC WIN32_LEAN_AND_MEAN NOMINMAX)

  add_library(KFVRDiagnosticScene STATIC src/xr/DiagnosticScene.cpp)
  target_link_libraries(KFVRDiagnosticScene PUBLIC KFVRCore KFVRD3D11 d3d11 dxgi d3dcompiler)

  if(CMAKE_SIZEOF_VOID_P EQUAL 8)
    add_library(KFVROpenXR STATIC src/xr/OpenXrHost.cpp)
    target_include_directories(KFVROpenXR PRIVATE third_party/openxr-1.1.61/include)
    target_link_libraries(KFVROpenXR PUBLIC KFVRCore KFVRD3D11 d3d11 dxgi user32 gdi32)

    add_executable(KFVRXrHost src/platform/windows/OpenXrHostMain.cpp)
    target_link_libraries(KFVRXrHost PRIVATE KFVROpenXR KFVRDiagnosticScene KFVRFrameChannel)

    if(EXISTS "${CMAKE_SOURCE_DIR}/runtime/openxr/win64/openxr_loader.dll")
      add_custom_command(TARGET KFVRXrHost POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:KFVRXrHost>/runtime/openxr/win64"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different "${CMAKE_SOURCE_DIR}/runtime/openxr/win64/openxr_loader.dll" "$<TARGET_FILE_DIR:KFVRXrHost>/runtime/openxr/win64/openxr_loader.dll")
    endif()
  endif()

  if(CMAKE_SIZEOF_VOID_P EQUAL 4)
    add_library(KFVRMinHook STATIC
      third_party/minhook-1.3.4/src/buffer.c
      third_party/minhook-1.3.4/src/hook.c
      third_party/minhook-1.3.4/src/trampoline.c
      third_party/minhook-1.3.4/src/hde/hde32.c)
    target_include_directories(KFVRMinHook PUBLIC third_party/minhook-1.3.4/include)

    add_library(KFVRRuntime SHARED
      src/native/KFVRRuntime.cpp
      src/native/Ue2Reflection.cpp
      src/native/NativeCamera.cpp
      src/native/NativeEyeBridge.cpp
      src/native/NativeWeaponRig.cpp
      src/native/MumbleLink.cpp
      src/native/KFVRRuntime.def)
    target_link_libraries(KFVRRuntime PRIVATE KFVRCore KFVRMinHook KFVRD3D9Cpu KFVRD3D9Gpu KFVRFrameChannel bcrypt user32)
    target_compile_definitions(KFVRRuntime PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)

    add_executable(KFVRLaunch src/platform/windows/KFVRLaunch.cpp)
    target_include_directories(KFVRLaunch PRIVATE src/native)
    target_compile_definitions(KFVRLaunch PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)
    target_link_libraries(KFVRLaunch PRIVATE bcrypt user32)

    if(BUILD_TESTING)
      add_test(NAME LaunchGate COMMAND KFVRLaunch --self-test)
      add_executable(NativeAbiTests tests/NativeAbiTests.cpp)
      target_link_libraries(NativeAbiTests PRIVATE KFVRMinHook)
      add_test(NAME NativeAbi COMMAND NativeAbiTests)
    endif()
  endif()

  if(BUILD_TESTING)
    add_executable(XrActionsTests tests/XrActionsTests.cpp)
    target_include_directories(XrActionsTests PRIVATE src/xr third_party/openxr-1.1.61/include)
    target_link_libraries(XrActionsTests PRIVATE KFVRCore)
    add_test(NAME XrActions COMMAND XrActionsTests)

    add_executable(LoadingPlateTests tests/LoadingPlateTests.cpp)
    target_include_directories(LoadingPlateTests PRIVATE src/xr)
    target_link_libraries(LoadingPlateTests PRIVATE gdi32)
    add_test(NAME LoadingPlate COMMAND LoadingPlateTests)

    add_executable(DesktopMirrorTests tests/DesktopMirrorTests.cpp)
    target_include_directories(DesktopMirrorTests PRIVATE src/xr)
    target_link_libraries(DesktopMirrorTests PRIVATE KFVRD3D11 d3d11 dxgi user32 gdi32)
    add_test(NAME DesktopMirror COMMAND DesktopMirrorTests)

    add_executable(MumbleLinkTests tests/MumbleLinkTests.cpp src/native/MumbleLink.cpp)
    target_include_directories(MumbleLinkTests PRIVATE src/native)
    target_link_libraries(MumbleLinkTests PRIVATE KFVRCore)
    target_compile_definitions(MumbleLinkTests PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)
    add_test(NAME MumbleLink COMMAND MumbleLinkTests)

    add_executable(CasPostProcessTests tests/CasPostProcessTests.cpp)
    target_include_directories(CasPostProcessTests PRIVATE src/xr)
    target_link_libraries(CasPostProcessTests PRIVATE KFVRCore KFVRFrameChannel d3d11 dxgi)
    target_compile_definitions(CasPostProcessTests PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)
    add_test(NAME CasPostProcess COMMAND CasPostProcessTests)
  endif()
endif()
