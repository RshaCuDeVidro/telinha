// DLL do sistema só da pasta do sistema (ver dllpath_win.c).
#pragma once

#ifdef __cplusplus
extern "C" {
#endif

// DLL pedida pelo nome daqui pra frente: só da pasta do sistema. Chamar no
// começo do main, antes de qualquer LoadLibrary (GLFW, Media Foundation...).
void dll_search_system32(void);

#ifdef __cplusplus
}
#endif
