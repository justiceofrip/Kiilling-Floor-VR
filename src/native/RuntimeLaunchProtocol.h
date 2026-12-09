#pragma once
#include <Windows.h>
#include <bcrypt.h>
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>

namespace kfvr::launch {
constexpr DWORD Magic=0x5256464bu,Version=4;
constexpr DWORD ImageBase=0x10900000,EntryRva=0x18a20;
constexpr DWORD LoadLibraryWIat=0x1b3c8,GetProcAddressIat=0x1b3c4,SleepIat=0x1b41c;
constexpr DWORD CoreLoadA=0x72044,CoreLoadW=0x72048,CoreLoadExW=0x72058;
constexpr DWORD RendererCreateIat=0x25544,RendererThunk=0x221f0;
constexpr char ExeHash[]="e4110d7c2b4971a764fc2ff0af457fff362aaf38d38f16f58e1cac5cbfb9876e";
constexpr char CoreHash[]="570c6edc97a61d3f8ae8096e30b1ec8860d1239d05f4f532e65965cd1660953c";
constexpr char RendererHash[]="13e554b730f246d5361742348eb1c1409cf5068d027374121ee4d3d61cb79690";
constexpr std::array<BYTE,16> EntryBytes={0x6a,0x74,0x68,0x98,0x2f,0x92,0x10,0xe8,0xd8,0x03,0,0,0x33,0xdb,0x89,0x5d};

enum Stage:LONG {Allocated=0,Entered=1,Ready=2,Running=3,HooksInstalled=4,FactoryCreated=5,Failed=-1};
enum Command:LONG {Wait=0,Continue=1,Abort=2};
enum Error:LONG {None=0,BadRequest=1,WrongImage=2,WrongCore=3,MissingRuntime=4,
    ImportMismatch=5,PatchFailed=6,HandshakeTimeout=7,WrongRenderer=8,FactoryFailed=9,
    EntryMismatch=10,GateFailure=11,HooksFailed=12};

struct FileIdentity {DWORD volume=0,indexHigh=0,indexLow=0;};

#pragma pack(push,4)
struct LaunchRequest {
    DWORD magic=Magic,bytes=sizeof(LaunchRequest),version=Version;
    volatile LONG stage=Allocated,command=Wait,error=None;
    DWORD imageBase=ImageBase,gateAddress=0,startupMs=15000;
    volatile LONG factoryCalls=0,rendererPatches=0,hooksReady=0;
    wchar_t executable[MAX_PATH]{},renderer[MAX_PATH]{},runtimeDll[MAX_PATH]{};
    char exportName[32]="KfvrInitializeRuntime";
    // Persistent VR runtime options (no session duration cap).
    wchar_t channelToken[36]{};
    float unitsPerMetre=50.0f;
    float snapDegrees=30.0f;
    DWORD enableOn12=1;
    DWORD mirrorDesktop=1;
    DWORD enableWeapons=1;
    DWORD smoothTurn=0;
};
#pragma pack(pop)
static_assert(sizeof(LaunchRequest)<4096 && offsetof(LaunchRequest,stage)==12);

inline bool FileHash(const wchar_t* path,const char* expected) noexcept {
    HANDLE file=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(file==INVALID_HANDLE_VALUE)return false;
    BCRYPT_ALG_HANDLE algorithm=nullptr;BCRYPT_HASH_HANDLE hash=nullptr;
    bool okay=BCryptOpenAlgorithmProvider(&algorithm,BCRYPT_SHA256_ALGORITHM,nullptr,0)>=0;
    if(okay)okay=BCryptCreateHash(algorithm,&hash,nullptr,0,nullptr,0,0)>=0;
    std::array<BYTE,65536> buffer{};DWORD got=0;
    while(okay){if(!ReadFile(file,buffer.data(),DWORD(buffer.size()),&got,nullptr)){okay=false;break;}if(!got)break;okay=BCryptHashData(hash,buffer.data(),got,0)>=0;}
    std::array<BYTE,32> digest{};if(okay)okay=BCryptFinishHash(hash,digest.data(),DWORD(digest.size()),0)>=0;
    if(hash)BCryptDestroyHash(hash);if(algorithm)BCryptCloseAlgorithmProvider(algorithm,0);CloseHandle(file);
    constexpr char hex[]="0123456789abcdef";
    if(okay)for(unsigned i=0;i<digest.size();++i)if(hex[digest[i]>>4]!=expected[i*2]||hex[digest[i]&15]!=expected[i*2+1])return false;
    return okay;
}
inline bool ReadLocal(const void* source,void* destination,SIZE_T size) noexcept {
    SIZE_T read=0;return ReadProcessMemory(GetCurrentProcess(),source,destination,size,&read)&&read==size;
}
inline bool ReadFileIdentity(const wchar_t* path,FileIdentity& identity,DWORD& error) noexcept {
    error=ERROR_SUCCESS;
    HANDLE file=CreateFileW(path,FILE_READ_ATTRIBUTES,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(file==INVALID_HANDLE_VALUE){error=GetLastError();return false;}
    BY_HANDLE_FILE_INFORMATION info{};const bool okay=GetFileInformationByHandle(file,&info)!=0;
    if(!okay)error=GetLastError();CloseHandle(file);
    if(!okay)return false;
    if(info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY){error=ERROR_DIRECTORY;return false;}
    identity={info.dwVolumeSerialNumber,info.nFileIndexHigh,info.nFileIndexLow};return true;
}
inline bool SameFileIdentity(const FileIdentity& a,const FileIdentity& b) noexcept {
    return (a.indexHigh||a.indexLow)&&a.volume==b.volume&&a.indexHigh==b.indexHigh&&a.indexLow==b.indexLow;
}
inline std::wstring ModulePath(HMODULE module){
    wchar_t path[MAX_PATH]{};const auto n=GetModuleFileNameW(module,path,MAX_PATH);
    return n&&n<MAX_PATH?std::wstring(path,n):std::wstring{};
}
inline bool SamePath(const std::wstring& a,const wchar_t* b) noexcept {return !a.empty()&&!_wcsicmp(a.c_str(),b);}
}
