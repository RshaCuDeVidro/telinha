// Windows: DLL do sistema só da pasta do sistema.
//
// Sem isso o Windows procura uma DLL pedida pelo nome primeiro na pasta do
// telinha.exe: qualquer dwmapi.dll, d3d11.dll ou xinput1_3.dll largada ali
// (mod de jogo, pasta Downloads) rodava dentro do telinha. Na log do
// cachinhos (08/12) era o UE4SS, um carregador de mods de jogo Unreal que se
// instala como dwmapi.dll: 8 núcleos ocupados por 30 s dentro do telinha.
//
// Duas partes: as DLLs que o executável importa (resolvidas antes do main)
// seguem o DependentLoadFlags da configuração de carga abaixo (Windows 10
// 1607+); as carregadas depois pelo nome (GLFW, Media Foundation, NVENC...)
// seguem o SetDefaultDllDirectories, chamado no começo do main. Caminho
// completo (os drivers da placa) não muda nada.
#include <windows.h>

#include "dllpath_win.h"

// IMAGE_LOAD_CONFIG_DIRECTORY64 até o GuardFlags (o tamanho conta até onde o
// Windows lê); só o DependentLoadFlags vale alguma coisa aqui. O linker põe o
// diretório da configuração de carga apontando pra este símbolo pelo nome.
typedef struct {
    DWORD Size;
    DWORD TimeDateStamp;
    WORD MajorVersion;
    WORD MinorVersion;
    DWORD GlobalFlagsClear;
    DWORD GlobalFlagsSet;
    DWORD CriticalSectionDefaultTimeout;
    ULONGLONG DeCommitFreeBlockThreshold;
    ULONGLONG DeCommitTotalFreeThreshold;
    ULONGLONG LockPrefixTable;
    ULONGLONG MaximumAllocationSize;
    ULONGLONG VirtualMemoryThreshold;
    ULONGLONG ProcessAffinityMask;
    DWORD ProcessHeapFlags;
    WORD CSDVersion;
    WORD DependentLoadFlags;
    ULONGLONG EditList;
    ULONGLONG SecurityCookie;
    ULONGLONG SEHandlerTable;
    ULONGLONG SEHandlerCount;
    ULONGLONG GuardCFCheckFunctionPointer;
    ULONGLONG GuardCFDispatchFunctionPointer;
    ULONGLONG GuardCFFunctionTable;
    ULONGLONG GuardCFFunctionCount;
    DWORD GuardFlags;
} load_config64;

_Static_assert(__builtin_offsetof(load_config64, DependentLoadFlags) == 0x4E, "DependentLoadFlags fora do lugar");
_Static_assert(__builtin_offsetof(load_config64, GuardFlags) == 0x90, "GuardFlags fora do lugar");

__attribute__((used)) const load_config64 _load_config_used = {
    .Size = 0x94,
    .DependentLoadFlags = LOAD_LIBRARY_SEARCH_SYSTEM32,
};

void dll_search_system32(void) {
    // Windows 8+ (e o 7 com a KB2533623): sem ela, fica como sempre foi
    typedef BOOL(WINAPI * SetDefaultDllDirectories_fn)(DWORD);
    SetDefaultDllDirectories_fn f = (SetDefaultDllDirectories_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "SetDefaultDllDirectories");
    if (f) f(LOAD_LIBRARY_SEARCH_SYSTEM32);
}
