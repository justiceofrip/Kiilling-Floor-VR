#include "RuntimeLaunchProtocol.h"
#include <tlhelp32.h>
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

namespace {
namespace fs=std::filesystem;
using namespace kfvr::launch;

void Require(bool okay,const char* message){
    if(!okay)throw std::runtime_error(std::string(message)+" (Win32="+std::to_string(GetLastError())+")");
}

struct Handle {
    HANDLE h=nullptr;
    explicit Handle(HANDLE value=nullptr):h(value){}
    ~Handle(){if(h&&h!=INVALID_HANDLE_VALUE)CloseHandle(h);}
    Handle(const Handle&)=delete;Handle& operator=(const Handle&)=delete;
};

void Write(HANDLE process,DWORD at,const void* value,SIZE_T bytes){
    SIZE_T done=0;Require(WriteProcessMemory(process,reinterpret_cast<void*>(at),value,bytes,&done)&&done==bytes,"Write child startup memory");
}
void Read(HANDLE process,DWORD at,void* value,SIZE_T bytes){
    SIZE_T done=0;Require(ReadProcessMemory(process,reinterpret_cast<void*>(at),value,bytes,&done)&&done==bytes,"Read child startup memory");
}

bool ReadSnapshot(HANDLE process,DWORD at,LaunchRequest& previous,DWORD& error){
    LaunchRequest candidate{};SIZE_T done=0;SetLastError(ERROR_SUCCESS);
    if(!ReadProcessMemory(process,reinterpret_cast<void*>(at),&candidate,sizeof(candidate),&done)||done!=sizeof(candidate)){
        error=GetLastError();if(!error)error=ERROR_PARTIAL_COPY;return false;
    }
    Require(candidate.magic==Magic&&candidate.bytes==sizeof(LaunchRequest)&&candidate.version==Version&&
        candidate.imageBase==previous.imageBase&&candidate.gateAddress==previous.gateAddress&&
        !std::memcmp(candidate.executable,previous.executable,sizeof(candidate.executable))&&
        !std::memcmp(candidate.renderer,previous.renderer,sizeof(candidate.renderer))&&
        !std::memcmp(candidate.runtimeDll,previous.runtimeDll,sizeof(candidate.runtimeDll))&&
        candidate.stage>=Failed&&candidate.stage<=FactoryCreated,"Startup request identity changed");
    previous=candidate;error=ERROR_SUCCESS;return true;
}

struct OwnedChild {
    Handle process,thread,job;
    DWORD pid=0;bool beforeEntry=true;
    ~OwnedChild(){
        if(beforeEntry&&process.h&&WaitForSingleObject(process.h,0)==WAIT_TIMEOUT){
            TerminateProcess(process.h,ERROR_PROCESS_ABORTED);WaitForSingleObject(process.h,2000);
        }
    }
};

struct HostProcess {
    Handle process,stderrRead;
    std::thread stderrDrainer;
    ~HostProcess(){
        if(process.h&&WaitForSingleObject(process.h,0)==WAIT_TIMEOUT){
            TerminateProcess(process.h,0);WaitForSingleObject(process.h,3000);
        }
        if(stderrRead.h){CloseHandle(stderrRead.h);stderrRead.h=nullptr;}
        if(stderrDrainer.joinable())stderrDrainer.join();
    }
};

std::wstring Canonical(const fs::path& path){return fs::canonical(path).wstring();}
bool Below(const fs::path& path,const fs::path& directory){
    const auto p=fs::weakly_canonical(path).wstring(),d=fs::canonical(directory).wstring()+L"\\";
    return p.size()>=d.size()&&!_wcsnicmp(p.c_str(),d.c_str(),d.size());
}

void NoExistingGame(){
    Handle snapshot(CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0));Require(snapshot.h!=INVALID_HANDLE_VALUE,"Enumerate processes");
    PROCESSENTRY32W item{};item.dwSize=sizeof(item);
    if(Process32FirstW(snapshot.h,&item))do{
        Require(_wcsicmp(item.szExeFile,L"KillingFloor.exe")!=0,"Close the existing KillingFloor.exe process before launching KFVR");
    }while(Process32NextW(snapshot.h,&item));
}

struct Pe {
    std::vector<BYTE> data;IMAGE_NT_HEADERS32 nt{};std::vector<IMAGE_SECTION_HEADER> sections;
    explicit Pe(const fs::path& path){
        std::ifstream f(path,std::ios::binary|std::ios::ate);Require(bool(f),"Read image");
        const auto bytes=f.tellg();Require(bytes>0&&bytes<64*1024*1024,"Unsupported image size");
        data.resize(static_cast<std::size_t>(bytes));f.seekg(0);f.read(reinterpret_cast<char*>(data.data()),bytes);Require(bool(f),"Read complete image");
        const auto dos=At<IMAGE_DOS_HEADER>(0);Require(dos.e_magic==IMAGE_DOS_SIGNATURE&&dos.e_lfanew>0,"Invalid DOS header");
        nt=At<IMAGE_NT_HEADERS32>(static_cast<std::size_t>(dos.e_lfanew));
        Require(nt.Signature==IMAGE_NT_SIGNATURE&&nt.FileHeader.Machine==IMAGE_FILE_MACHINE_I386&&
            nt.OptionalHeader.Magic==IMAGE_NT_OPTIONAL_HDR32_MAGIC&&nt.FileHeader.NumberOfSections>0&&nt.FileHeader.NumberOfSections<64,"Expected x86 PE image");
        const auto start=static_cast<std::size_t>(dos.e_lfanew)+4+sizeof(IMAGE_FILE_HEADER)+nt.FileHeader.SizeOfOptionalHeader;
        for(unsigned i=0;i<nt.FileHeader.NumberOfSections;++i)sections.push_back(At<IMAGE_SECTION_HEADER>(start+i*sizeof(IMAGE_SECTION_HEADER)));
    }
    template<class T>T At(std::size_t offset)const{Require(offset<=data.size()&&sizeof(T)<=data.size()-offset,"PE field out of bounds");T value{};std::memcpy(&value,data.data()+offset,sizeof(value));return value;}
    std::size_t Offset(DWORD rva,std::size_t bytes=1)const{
        for(const auto& s:sections)if(rva>=s.VirtualAddress&&rva-s.VirtualAddress<s.SizeOfRawData){
            const auto d=rva-s.VirtualAddress;Require(bytes<=s.SizeOfRawData-d,"PE RVA unbacked");
            const auto at=std::size_t(s.PointerToRawData)+d;Require(at<=data.size()&&bytes<=data.size()-at,"PE RVA outside file");return at;
        }
        throw std::runtime_error("PE RVA has no file backing");
    }
    std::string Text(DWORD rva)const{const auto at=Offset(rva);std::string r;for(std::size_t i=0;i<256&&at+i<data.size();++i){const char c=char(data[at+i]);if(!c)return r;r+=c;}throw std::runtime_error("Unterminated PE name");}
    DWORD Import(const char* module,const char* name)const{
        const auto dir=nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
        for(DWORD idx=0;idx<dir.Size/sizeof(IMAGE_IMPORT_DESCRIPTOR);++idx){
            const auto d=At<IMAGE_IMPORT_DESCRIPTOR>(Offset(dir.VirtualAddress+idx*sizeof(IMAGE_IMPORT_DESCRIPTOR),sizeof(IMAGE_IMPORT_DESCRIPTOR)));
            if(!d.Name)break;if(_stricmp(Text(d.Name).c_str(),module))continue;
            Require(d.OriginalFirstThunk!=0,"Import lacks original thunk");
            for(DWORD i=0;i<4096;++i){const auto t=At<DWORD>(Offset(d.OriginalFirstThunk+i*4,4));if(!t)break;if(!(t&IMAGE_ORDINAL_FLAG32)&&Text(t+2)==name)return d.FirstThunk+i*4;}
        }
        return 0;
    }
    DWORD Export(const char* name)const{
        const auto dir=nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];if(!dir.Size)return 0;
        const auto d=At<IMAGE_EXPORT_DIRECTORY>(Offset(dir.VirtualAddress,sizeof(IMAGE_EXPORT_DIRECTORY)));Require(d.NumberOfNames<65536,"Too many exports");
        for(DWORD i=0;i<d.NumberOfNames;++i)if(Text(At<DWORD>(Offset(d.AddressOfNames+i*4,4)))==name){
            const auto ord=At<WORD>(Offset(d.AddressOfNameOrdinals+i*2,2));Require(ord<d.NumberOfFunctions,"Invalid export ordinal");
            const auto rva=At<DWORD>(Offset(d.AddressOfFunctions+ord*4,4));Require(!(rva>=dir.VirtualAddress&&rva-dir.VirtualAddress<dir.Size),"Forwarded export");Offset(rva);return rva;
        }
        return 0;
    }
};

void ValidateImages(const fs::path& game,const fs::path& dll){
    const auto system=game/L"System",exe=system/L"KillingFloor.exe",core=system/L"Core.dll",renderer=system/L"D3D9Drv.dll";
    Require(FileHash(exe.c_str(),ExeHash)&&FileHash(core.c_str(),CoreHash)&&FileHash(renderer.c_str(),RendererHash),"Installed game binaries do not match audited KF 1065 hashes");
    const Pe e(exe),c(core),r(renderer),b(dll);
    Require(e.nt.OptionalHeader.ImageBase==ImageBase&&e.nt.OptionalHeader.AddressOfEntryPoint==EntryRva&&
        !(e.nt.OptionalHeader.DllCharacteristics&IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE)&&!e.nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_TLS].Size,"Executable startup layout changed");
    Require(!std::memcmp(e.data.data()+e.Offset(EntryRva,EntryBytes.size()),EntryBytes.data(),EntryBytes.size()),"Executable entry bytes changed");
    Require(e.Import("kernel32.dll","LoadLibraryW")==LoadLibraryWIat&&e.Import("kernel32.dll","GetProcAddress")==GetProcAddressIat&&e.Import("kernel32.dll","Sleep")==SleepIat,"Executable startup imports changed");
    Require(c.Import("kernel32.dll","LoadLibraryA")==CoreLoadA&&c.Import("kernel32.dll","LoadLibraryW")==CoreLoadW&&c.Import("kernel32.dll","LoadLibraryExW")==CoreLoadExW,"Core loader imports changed");
    Require(r.Import("d3d9.dll","Direct3DCreate9")==RendererCreateIat,"Renderer factory import changed");
    Require((b.nt.FileHeader.Characteristics&IMAGE_FILE_DLL)&&b.Export("KfvrInitializeRuntime")!=0,"Runtime DLL lacks KfvrInitializeRuntime export");
}

std::wstring Quote(const std::wstring& value){
    std::wstring result=L"\"";unsigned slashes=0;
    for(const auto c:value){if(c==L'\\'){++slashes;continue;}result.append(slashes*(c==L'"'?2:1),L'\\');slashes=0;if(c==L'"')result+=L'\\';result+=c;}
    result.append(slashes*2,L'\\');return result+L"\"";
}

struct Gate {
    std::vector<BYTE> code;std::vector<std::size_t> failures;
    void Bytes(std::initializer_list<BYTE> bytes){code.insert(code.end(),bytes.begin(),bytes.end());}
    void Word(DWORD value){for(unsigned i=0;i<4;++i)code.push_back(BYTE(value>>(i*8)));}
    void Push(DWORD value){Bytes({0x68});Word(value);}
    void CallIat(DWORD address){Bytes({0xff,0x15});Word(address);}
    void FailureIfZero(){Bytes({0x85,0xc0,0x0f,0x84});failures.push_back(code.size());Word(0);}
    void Store(DWORD address,DWORD value){Bytes({0xc7,0x05});Word(address);Word(value);}
    Gate(DWORD address,DWORD argument){
        Bytes({0x9c,0x60,0x89,0xe5,0x81,0xec});Word(0x210);Bytes({0x83,0xe4,0xf0,0x0f,0xae,0x04,0x24});
        Push(argument+offsetof(LaunchRequest,runtimeDll));CallIat(ImageBase+LoadLibraryWIat);FailureIfZero();
        Push(argument+offsetof(LaunchRequest,exportName));Bytes({0x50});CallIat(ImageBase+GetProcAddressIat);FailureIfZero();
        Push(argument);Bytes({0xff,0xd0});FailureIfZero();
        Bytes({0x0f,0xae,0x0c,0x24,0x89,0xec,0x61,0x9d,0xe9});Word((ImageBase+EntryRva)-(address+DWORD(code.size())+4));
        const auto failure=code.size();for(const auto at:failures){const auto delta=DWORD(failure-at-4);std::memcpy(code.data()+at,&delta,4);}
        Bytes({0x83,0x3d});Word(argument+offsetof(LaunchRequest,error));Bytes({0x00,0x75,0x0a});Store(argument+offsetof(LaunchRequest,error),GateFailure);
        Store(argument+offsetof(LaunchRequest,stage),DWORD(Failed));const auto park=code.size();Push(25);CallIat(ImageBase+SleepIat);Bytes({0xe9});Word(DWORD(park-code.size()-4));
    }
};

std::wstring StartXrHost(const fs::path& hostExe,unsigned scale,unsigned casSharpness,bool mirrorWindow,const fs::path& logDir,HostProcess& outHost){
    SECURITY_ATTRIBUTES sa{};sa.nLength=sizeof(sa);sa.bInheritHandle=TRUE;
    HANDLE rPipe=nullptr,wPipe=nullptr;
    Require(CreatePipe(&rPipe,&wPipe,&sa,0)!=0,"Create XR host pipe");
    Handle writeEnd(wPipe);outHost.stderrRead.h=rPipe;
    Require(SetHandleInformation(rPipe,HANDLE_FLAG_INHERIT,0)!=0,"Configure XR host pipe");

    std::wstring cmd=Quote(hostExe.wstring())+L" --ipc --persistent --frame-budget 50 --render-scale "+std::to_wstring(scale)+L" --cas-sharpness "+std::to_wstring(casSharpness);
    if(mirrorWindow)cmd+=L" --mirror";
    // Use CREATE_NO_WINDOW without STARTF_USESHOWWINDOW/SW_HIDE: passing SW_HIDE
    // causes Windows to override the child process's first ShowWindow() call and
    // silently hide the desktop mirror window.
    STARTUPINFOW si{};si.cb=sizeof(si);si.dwFlags=STARTF_USESTDHANDLES;
    si.hStdError=wPipe;si.hStdOutput=GetStdHandle(STD_OUTPUT_HANDLE);si.hStdInput=GetStdHandle(STD_INPUT_HANDLE);
    PROCESS_INFORMATION pi{};
    Require(CreateProcessW(hostExe.c_str(),cmd.data(),nullptr,nullptr,TRUE,CREATE_NO_WINDOW,nullptr,hostExe.parent_path().c_str(),&si,&pi)!=0,"Launch KFVRXrHost.exe");
    CloseHandle(pi.hThread);outHost.process.h=pi.hProcess;
    CloseHandle(writeEnd.h);writeEnd.h=nullptr;

    const fs::path xrLogPath=logDir.empty()?fs::path{}:(logDir/L"kfvr_xrhost.log");
    std::string buffer;
    const auto deadline=GetTickCount64()+15000;
    while(GetTickCount64()<deadline){
        DWORD avail=0;
        if(PeekNamedPipe(outHost.stderrRead.h,nullptr,0,nullptr,&avail,nullptr)&&avail>0){
            char chunk[512]{};DWORD got=0;
            if(ReadFile(outHost.stderrRead.h,chunk,std::min<DWORD>(avail,sizeof(chunk)-1),&got,nullptr)&&got){
                buffer.append(chunk,got);
                const auto pos=buffer.find("frame_channel=");
                if(pos!=std::string::npos){
                    const auto end=buffer.find_first_of("\r\n",pos);
                    if(end!=std::string::npos){
                        const auto tok=buffer.substr(pos+14,end-(pos+14));
                        Require(tok.size()==32,"Invalid OpenXR frame channel token");
                        // Continuously drain KFVRXrHost stderr so the 4 KB Windows pipe never fills & deadlocks,
                        // and persist diagnostics to kfvr_xrhost.log for troubleshooting.
                        HANDLE drainHandle=outHost.stderrRead.h;
                        std::string initialBuf=buffer;
                        outHost.stderrDrainer=std::thread([drainHandle,xrLogPath,initialBuf](){
                            std::ofstream logFile;
                            if(!xrLogPath.empty()){
                                std::error_code ec;
                                fs::create_directories(xrLogPath.parent_path(),ec);
                                logFile.open(xrLogPath,std::ios::binary|std::ios::trunc);
                                if(logFile&&!initialBuf.empty()){logFile.write(initialBuf.data(),std::streamsize(initialBuf.size()));logFile.flush();}
                            }
                            char sink[1024];DWORD n=0;
                            while(drainHandle&&ReadFile(drainHandle,sink,sizeof(sink),&n,nullptr)&&n>0){
                                if(logFile){logFile.write(sink,std::streamsize(n));logFile.flush();}
                            }
                        });
                        return std::wstring(tok.begin(),tok.end());
                    }
                }
            }
        }else if(WaitForSingleObject(outHost.process.h,0)==WAIT_OBJECT_0){
            if(!xrLogPath.empty()){
                std::error_code ec;fs::create_directories(xrLogPath.parent_path(),ec);
                std::ofstream logFile(xrLogPath,std::ios::binary|std::ios::trunc);
                if(logFile)logFile.write(buffer.data(),std::streamsize(buffer.size()));
            }
            throw std::runtime_error("KFVRXrHost exited before opening OpenXR channel (is your VR runtime running and headset connected?):\n"+buffer);
        }else Sleep(20);
    }
    throw std::runtime_error("Timed out waiting for KFVRXrHost OpenXR channel");
}

void SelfTest(){
    Require(Quote(L"hello")==L"\"hello\""&&Quote(L"a\\")==L"\"a\\\\\""&&Quote(L"a\"b")==L"\"a\\\"b\"","Command quoting regression");
    const DWORD address=0x30000000,argument=0x31000000;const Gate g(address,argument);
    Require(g.code.size()<4096&&g.failures.size()==3,"Gate layout regression");
    DWORD target=0;for(const auto at:g.failures){DWORD d=0;std::memcpy(&d,g.code.data()+at,4);if(!target)target=DWORD(at)+4+d;Require(DWORD(at)+4+d==target&&target<g.code.size(),"Gate failure park mismatch");}
    Require(g.code[0]==0x9c&&g.code[1]==0x60&&g.code[target]==0x83,"Gate save/park layout regression");
    const FileIdentity id{7,11,13};Require(SameFileIdentity(id,id)&&!SameFileIdentity(id,{8,11,13})&&!SameFileIdentity({},{}),"File identity regression");
    BOOL wow64=FALSE;Require(IsWow64Process(GetCurrentProcess(),&wow64)!=0,"WOW64 query");
    wchar_t expDir[MAX_PATH]{},sysDir[MAX_PATH]{};
    Require((wow64?GetSystemWow64DirectoryW(expDir,MAX_PATH):GetSystemDirectoryW(expDir,MAX_PATH))>0&&GetSystemDirectoryW(sysDir,MAX_PATH)>0,"System directories");
    FileIdentity a{},b{},c{};DWORD err=0;
    Require(ReadFileIdentity((fs::path(expDir)/L"d3d9.dll").c_str(),a,err)&&ReadFileIdentity((fs::path(sysDir)/L"d3d9.dll").c_str(),b,err)&&SameFileIdentity(a,b),"d3d9 identity");
    Require(ReadFileIdentity((fs::path(expDir)/L"kernel32.dll").c_str(),c,err)&&!SameFileIdentity(a,c),"distinct dll identity");
    std::cout<<"{\"gate_layout\":true,\"quoting\":true,\"runtime_file_identity\":true}\n";
}
}

int wmain(int argc,wchar_t** argv){
    static_assert(sizeof(void*)==4);
    OwnedChild child;HostProcess host;
    try{
        if(argc==2&&std::wstring(argv[1])==L"--self-test"){SelfTest();return 0;}
        std::map<std::wstring,std::wstring> opts;
        bool cpuFallback=false,noMirror=false,noWeapons=false,noHost=false,smoothTurn=false;
        for(int i=1;i<argc;++i){
            std::wstring arg=argv[i];
            if(arg==L"--cpu")cpuFallback=true;
            else if(arg==L"--no-mirror")noMirror=true;
            else if(arg==L"--no-weapons")noWeapons=true;
            else if(arg==L"--no-host")noHost=true;
            else if(arg==L"--smooth-turn")smoothTurn=true;
            else if(i+1<argc){opts[arg]=argv[++i];}
            else throw std::runtime_error("Missing value for argument");
        }
        for(const auto* req:{L"--game",L"--dll",L"--url"}){
            Require(opts.count(req)==1,"Usage: KFVRLaunch --game dir --dll KFVRRuntime.dll --host KFVRXrHost.exe --url map-url [--engine-ini ini --user-ini ini] [--scale 100] [--snap-degrees 30] [--cpu] [--no-mirror]");
        }
        const unsigned scale=opts.count(L"--scale")?std::stoul(opts[L"--scale"]):100u;
        const unsigned casSharpness=opts.count(L"--cas-sharpness")?std::stoul(opts[L"--cas-sharpness"]):50u;
        const float snap=opts.count(L"--snap-degrees")?std::stof(opts[L"--snap-degrees"]):30.f;
        Require(scale>=25&&scale<=100,"Render scale must be 25..100");
        Require(casSharpness<=100,"CAS sharpness must be 0..100");
        Require(snap>=15.f&&snap<=90.f,"Snap degrees must be 15..90");

        const fs::path game=Canonical(opts[L"--game"]),dll=Canonical(opts[L"--dll"]);
        Require(fs::is_regular_file(dll)&&!Below(dll,game/L"System"),"Runtime DLL must not be placed inside KillingFloor\\System");
        const auto exe=Canonical(game/L"System"/L"KillingFloor.exe"),renderer=Canonical(game/L"System"/L"D3D9Drv.dll");
        ValidateImages(game,dll);
        NoExistingGame();

        LaunchRequest snapshot{};
        wcscpy_s(snapshot.executable,exe.c_str());
        wcscpy_s(snapshot.renderer,renderer.c_str());
        wcscpy_s(snapshot.runtimeDll,dll.c_str());
        snapshot.enableOn12=cpuFallback?0u:1u;
        // When KFVRXrHost is active, 64-bit KFVRXrHost owns the desktop mirror window;
        // mirrorDesktop=2 skips UE2's 3rd flat-screen scene render while completely disabling
        // the heavy 32-bit D3D9On12 MirrorQuad / CreateStateBlock / DirectPresent path!
        snapshot.mirrorDesktop=noHost?(noMirror?0u:1u):2u;
        snapshot.enableWeapons=noWeapons?0u:1u;
        snapshot.smoothTurn=smoothTurn?1u:0u;
        snapshot.snapDegrees=snap;

        fs::path logDir;
        if(opts.count(L"--log-dir"))logDir=fs::weakly_canonical(opts[L"--log-dir"]);
        else {
            wchar_t localApp[MAX_PATH]{};
            const DWORD n=GetEnvironmentVariableW(L"LOCALAPPDATA",localApp,MAX_PATH);
            if(n&&n<MAX_PATH)logDir=fs::path(localApp)/L"KFVR"/L"logs";
        }
        SetEnvironmentVariableW(L"KFVR_GAME_DIR",game.c_str());
        if(!logDir.empty()){
            std::error_code ec;fs::create_directories(logDir,ec);
            SetEnvironmentVariableW(L"KFVR_LOG_DIR",logDir.c_str());
        }

        if(!noHost){
            Require(opts.count(L"--host")==1,"Missing --host path to KFVRXrHost.exe");
            const auto hostExe=Canonical(opts[L"--host"]);
            const auto token=StartXrHost(hostExe,scale,casSharpness,!noMirror,logDir,host);
            wcscpy_s(snapshot.channelToken,token.c_str());
        }

        std::wstring command=Quote(exe)+L" "+opts[L"--url"]+L" -windowed";
        if(opts.count(L"--engine-ini")&&opts.count(L"--user-ini")){
            const fs::path engine=Canonical(opts[L"--engine-ini"]),user=Canonical(opts[L"--user-ini"]);
            Require(engine.wstring().find_first_of(L" \t\r\n\"")==std::wstring::npos&&user.wstring().find_first_of(L" \t\r\n\"")==std::wstring::npos,"INI paths cannot contain spaces or quotes");
            command+=L" ini="+engine.wstring()+L" userini="+user.wstring();
        }

        STARTUPINFOW startup{};startup.cb=sizeof(startup);PROCESS_INFORMATION process{};
        Require(CreateProcessW(exe.c_str(),command.data(),nullptr,nullptr,FALSE,CREATE_SUSPENDED,nullptr,(game/L"System").c_str(),&startup,&process)!=0,"Create suspended KillingFloor.exe");
        child.process.h=process.hProcess;child.thread.h=process.hThread;child.pid=process.dwProcessId;
        child.job.h=CreateJobObjectW(nullptr,nullptr);Require(child.job.h!=nullptr,"Create startup job");
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};limits.BasicLimitInformation.LimitFlags=JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE|JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK;
        Require(SetInformationJobObject(child.job.h,JobObjectExtendedLimitInformation,&limits,sizeof(limits))&&AssignProcessToJobObject(child.job.h,child.process.h),"Assign startup job");

        std::array<BYTE,16> entry{};Read(child.process.h,ImageBase+EntryRva,entry.data(),entry.size());
        Require(entry==EntryBytes,"Suspended entry bytes mismatch");
        const DWORD requestAddress=DWORD(reinterpret_cast<std::uintptr_t>(VirtualAllocEx(child.process.h,nullptr,4096,MEM_COMMIT|MEM_RESERVE,PAGE_READWRITE)));
        snapshot.gateAddress=DWORD(reinterpret_cast<std::uintptr_t>(VirtualAllocEx(child.process.h,nullptr,4096,MEM_COMMIT|MEM_RESERVE,PAGE_READWRITE)));
        Require(requestAddress&&snapshot.gateAddress,"Allocate entry gate");
        const Gate gate(snapshot.gateAddress,requestAddress);
        Write(child.process.h,requestAddress,&snapshot,sizeof(snapshot));
        Write(child.process.h,snapshot.gateAddress,gate.code.data(),gate.code.size());
        DWORD old=0;
        Require(VirtualProtectEx(child.process.h,reinterpret_cast<void*>(snapshot.gateAddress),4096,PAGE_EXECUTE_READ,&old)&&FlushInstructionCache(child.process.h,reinterpret_cast<void*>(snapshot.gateAddress),gate.code.size()),"Protect entry gate");
        BYTE patch[5]={0xe9};const DWORD delta=snapshot.gateAddress-(ImageBase+EntryRva+5);std::memcpy(patch+1,&delta,4);
        Require(VirtualProtectEx(child.process.h,reinterpret_cast<void*>(ImageBase+EntryRva),sizeof(patch),PAGE_EXECUTE_READWRITE,&old),"Open entry patch");
        Write(child.process.h,ImageBase+EntryRva,patch,sizeof(patch));
        DWORD discarded=0;Require(VirtualProtectEx(child.process.h,reinterpret_cast<void*>(ImageBase+EntryRva),sizeof(patch),old,&discarded)&&FlushInstructionCache(child.process.h,reinterpret_cast<void*>(ImageBase+EntryRva),sizeof(patch)),"Restore entry protect");

        Require(ResumeThread(child.thread.h)==1,"Resume KillingFloor.exe");
        const auto startupAt=GetTickCount64();
        while(true){
            Require(WaitForSingleObject(child.process.h,0)==WAIT_TIMEOUT,"KillingFloor exited during runtime bootstrap");
            DWORD readError=0;Require(ReadSnapshot(child.process.h,requestAddress,snapshot,readError),"Read bootstrap status");
            Require(snapshot.stage!=Failed,"KFVRRuntime rejected startup (check KF 1065 hashes / D3D9On12)");
            if(snapshot.stage==Ready)break;
            Require(GetTickCount64()-startupAt<snapshot.startupMs,"Bootstrap timed out");
            Sleep(10);
        }
        Read(child.process.h,ImageBase+EntryRva,entry.data(),entry.size());
        Require(entry==EntryBytes&&snapshot.error==None,"Original entry bytes not restored");

        // Release pre-entry kill guard and hand off cleanly — NO session duration limit!
        limits.BasicLimitInformation.LimitFlags=JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK;
        Require(SetInformationJobObject(child.job.h,JobObjectExtendedLimitInformation,&limits,sizeof(limits)),"Release startup kill guard");
        const LONG proceed=Continue;Write(child.process.h,requestAddress+offsetof(LaunchRequest,command),&proceed,sizeof(proceed));
        child.beforeEntry=false;

        std::cout<<"KFVR active (PID="<<child.pid<<", backend="<<(cpuFallback?"D3D9-CPU":"D3D9On12-GPU")
                 <<", mirror="<<(noMirror?"off":"on")<<"). Play as long as you like; close Killing Floor to exit.\n"<<std::flush;

        if(host.process.h){
            HANDLE waits[2]={child.process.h,host.process.h};
            const DWORD w=WaitForMultipleObjects(2,waits,FALSE,INFINITE);
            if(w==WAIT_OBJECT_0+1){
                DWORD hostCode=0;GetExitCodeProcess(host.process.h,&hostCode);
                std::cerr<<"WARNING: KFVRXrHost exited while Killing Floor is still running (exit code="<<hostCode<<").";
                if(!logDir.empty())std::cerr<<" See "<<(logDir/L"kfvr_xrhost.log").string()<<" and "<<(logDir/L"kfvr_bridge.log").string()<<".";
                std::cerr<<'\n'<<std::flush;
                WaitForSingleObject(child.process.h,INFINITE);
            }
        }else{
            WaitForSingleObject(child.process.h,INFINITE);
        }
        DWORD exitCode=0;GetExitCodeProcess(child.process.h,&exitCode);
        if(host.process.h){
            WaitForSingleObject(host.process.h,2000);
            if(WaitForSingleObject(host.process.h,0)==WAIT_TIMEOUT)TerminateProcess(host.process.h,0);
        }
        return int(exitCode);
    }catch(const std::exception& error){
        std::cerr<<"KFVRLaunch error: "<<error.what()<<'\n';
        return 1;
    }
}
