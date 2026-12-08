// Log de depuração: desvia a saída de erro do processo pro arquivo (pega o
// que o app, os drivers e as bibliotecas já imprimem), lê CPU/memória do
// processo e do sistema, e manda o arquivo por HTTP (gofile, webhook).
#ifndef _WIN32
#define _GNU_SOURCE // pipe2, F_SETPIPE_SZ, pthread_setname_np
#endif
#include "debugsys.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dxgi.h>
#include <fcntl.h>
#include <io.h>
#include <winhttp.h>
#include <psapi.h>
#include <tlhelp32.h>
#else
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <spawn.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
extern char **environ;
#endif

static int saved_fd = -1; // a saída de erro de antes (devolvida ao desligar)

#ifdef _WIN32
// Programa de janela (sem console): o FILE stderr do C nasce sem arquivo
// (_fileno = -2) e o fprintf não vai pra lugar nenhum mesmo depois do _dup2 no
// 2. Dá um arquivo de verdade pra ele e põe o nosso por cima.
static void win_point_stderr(int fd) {
    fflush(stderr);
    if (_fileno(stderr) < 0) _wfreopen(L"NUL", L"wb", stderr);
    const int sf = _fileno(stderr);
    if (sf >= 0 && sf != 2) _dup2(fd, sf);
    _dup2(fd, 2);
    // o que não passa pelo C (std.debug.print do Zig, Win32) usa o handle do processo
    SetStdHandle(STD_ERROR_HANDLE, (HANDLE)_get_osfhandle(2));
    setvbuf(stderr, NULL, _IONBF, 0);
}
#endif

// ---------------------------------------------------------------------------
// A saída de erro vai prum cano; uma thread só do log grava no arquivo.
//
// Antes cada linha ia direto pro disco, na thread de quem escreveu: com o
// Windows segurando a escrita no arquivo (antivírus, disco ocupado), a
// interface do juan congelou 12 s no meio de uma linha do log e a captura do
// renas parou junto (logs de 08/12 e 21/10). Agora quem escreve só põe no
// cano (1 MB de folga: minutos de log) e segue.
//
// O desvio é feito uma vez só na vida do processo: no Windows o Zig guarda o
// handle da saída de erro na primeira linha que imprime, e trocar depois
// deixava ele escrevendo num handle fechado. Ligar e desligar o log só troca
// pra onde a thread grava (o arquivo, ou a saída de erro de antes).

#define DRAIN_PIPE (1 << 20)

#ifdef _WIN32
static HANDLE pipe_rd;         // a ponta que a thread lê (a saída de erro é a outra)
static HANDLE orig_out;        // a saída de erro de antes (cópia nossa; NULL = não tinha)
static SRWLOCK out_lock = SRWLOCK_INIT;
static HANDLE want_out;        // pra onde gravar daqui pra frente (troca pedida)
static int want_changed;
static volatile LONG draining; // a thread está com um pedaço na mão

static void close_out(HANDLE h) {
    if (h && h != INVALID_HANDLE_VALUE && h != orig_out) CloseHandle(h);
}

// A thread grava em `h` daqui pra frente (e fecha o anterior).
static void set_out(HANDLE h) {
    AcquireSRWLockExclusive(&out_lock);
    HANDLE old = want_changed ? want_out : NULL; // troca pedida e ainda não feita
    want_out = h;
    want_changed = 1;
    ReleaseSRWLockExclusive(&out_lock);
    close_out(old);
}

static DWORD WINAPI drain_thread(void *arg) {
    (void)arg;
    typedef HRESULT(WINAPI * SetThreadDescription_fn)(HANDLE, PCWSTR);
    SetThreadDescription_fn name = (SetThreadDescription_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "SetThreadDescription");
    if (name) name(GetCurrentThread(), L"log");
    static char buf[64 * 1024];
    HANDLE out = NULL;
    for (;;) {
        DWORD n = 0;
        if (!ReadFile(pipe_rd, buf, sizeof buf, &n, NULL)) return 0;
        InterlockedExchange(&draining, 1);
        AcquireSRWLockExclusive(&out_lock);
        HANDLE old = NULL;
        if (want_changed) {
            old = out;
            out = want_out;
            want_changed = 0;
        }
        ReleaseSRWLockExclusive(&out_lock);
        close_out(old);
        for (DWORD off = 0; out && off < n;) {
            DWORD w = 0;
            if (!WriteFile(out, buf + off, n - off, &w, NULL) || w == 0) break;
            off += w;
        }
        InterlockedExchange(&draining, 0);
    }
}

// Cria o cano e a thread e aponta a saída de erro pro cano (uma vez). 0 = de pé.
static int drain_start(void) {
    static int state = 0; // 0 = não tentou, 1 = de pé, -1 = não deu
    if (state) return state > 0 ? 0 : -1;
    state = -1;
    HANDLE rd, wr;
    if (!CreatePipe(&rd, &wr, NULL, DRAIN_PIPE)) return -1;
    int fd = _open_osfhandle((intptr_t)wr, _O_WRONLY | _O_BINARY);
    if (fd < 0) {
        CloseHandle(rd);
        CloseHandle(wr);
        return -1;
    }
    pipe_rd = rd;
    HANDLE th = CreateThread(NULL, 64 * 1024, drain_thread, NULL, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
    if (!th) {
        _close(fd);
        CloseHandle(rd);
        pipe_rd = NULL;
        return -1;
    }
    CloseHandle(th);
    HANDLE cur = GetStdHandle(STD_ERROR_HANDLE);
    if (cur && cur != INVALID_HANDLE_VALUE)
        DuplicateHandle(GetCurrentProcess(), cur, GetCurrentProcess(), &orig_out, 0, FALSE, DUPLICATE_SAME_ACCESS);
    win_point_stderr(fd);
    _close(fd);
    state = 1;
    return 0;
}

void dbg_log_flush(int timeout_ms) {
    if (!pipe_rd) return;
    const ULONGLONG end = GetTickCount64() + (ULONGLONG)timeout_ms;
    int idle = 0;
    while (GetTickCount64() < end) {
        DWORD avail = 0;
        if (!PeekNamedPipe(pipe_rd, NULL, 0, NULL, &avail, NULL)) return;
        // vazio duas vezes seguidas: a thread pode ter acabado de tirar um pedaço
        idle = avail == 0 && !InterlockedCompareExchange(&draining, 0, 0) ? idle + 1 : 0;
        if (idle == 2) return;
        Sleep(2);
    }
}

int dbg_orig_stderr(void) {
    return -1;
}
#else
static int pipe_rd = -1;
static int orig_out = -1; // a saída de erro de antes (cópia nossa)
static pthread_mutex_t out_lock = PTHREAD_MUTEX_INITIALIZER;
static int want_out = -1;
static int want_changed;
static int draining;

static void close_out(int fd) {
    if (fd >= 0 && fd != orig_out) close(fd);
}

static void set_out(int fd) {
    pthread_mutex_lock(&out_lock);
    const int old = want_changed ? want_out : -1;
    want_out = fd;
    want_changed = 1;
    pthread_mutex_unlock(&out_lock);
    close_out(old);
}

static void *drain_thread(void *arg) {
    (void)arg;
    pthread_setname_np(pthread_self(), "log");
    static char buf[64 * 1024];
    int out = -1;
    for (;;) {
        const ssize_t n = read(pipe_rd, buf, sizeof buf);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NULL;
        __atomic_store_n(&draining, 1, __ATOMIC_SEQ_CST);
        pthread_mutex_lock(&out_lock);
        int old = -1;
        if (want_changed) {
            old = out;
            out = want_out;
            want_changed = 0;
        }
        pthread_mutex_unlock(&out_lock);
        close_out(old);
        for (ssize_t off = 0; out >= 0 && off < n;) {
            const ssize_t w = write(out, buf + off, (size_t)(n - off));
            if (w < 0 && errno == EINTR) continue;
            if (w <= 0) break;
            off += w;
        }
        __atomic_store_n(&draining, 0, __ATOMIC_SEQ_CST);
    }
}

static int drain_start(void) {
    static int state = 0;
    if (state) return state > 0 ? 0 : -1;
    state = -1;
    int p[2];
    if (pipe2(p, O_CLOEXEC) != 0) return -1;
    fcntl(p[1], F_SETPIPE_SZ, DRAIN_PIPE); // se não deixar, fica o padrão (64 KB)
    pipe_rd = p[0];
    pthread_t th;
    if (pthread_create(&th, NULL, drain_thread, NULL) != 0) {
        close(p[0]);
        close(p[1]);
        pipe_rd = -1;
        return -1;
    }
    pthread_detach(th);
    orig_out = fcntl(2, F_DUPFD_CLOEXEC, 3);
    fflush(stderr);
    dup2(p[1], 2); // o 2 sem CLOEXEC: quem o app abrir herda (ver dbg_orig_stderr)
    close(p[1]);
    state = 1;
    return 0;
}

void dbg_log_flush(int timeout_ms) {
    if (pipe_rd < 0) return;
    int idle = 0;
    for (int waited = 0; waited < timeout_ms; waited += 2) {
        int avail = 0;
        if (ioctl(pipe_rd, FIONREAD, &avail) != 0) return;
        idle = avail == 0 && !__atomic_load_n(&draining, __ATOMIC_SEQ_CST) ? idle + 1 : 0;
        if (idle == 2) return;
        const struct timespec ts = {0, 2000000};
        nanosleep(&ts, NULL);
    }
}

int dbg_orig_stderr(void) {
    return orig_out;
}
#endif

int dbg_restore_stderr(void) {
    fflush(stderr);
#ifdef _WIN32
    if (pipe_rd) {
        dbg_log_flush(200); // a última linha ("desligado") ainda vai pro arquivo
        set_out(orig_out);  // o que vier depois volta pra saída de erro de antes
        return 0;
    }
    // não tinha saída de erro (programa de janela): solta o arquivo no NUL
    int fd = saved_fd >= 0 ? saved_fd : _wopen(L"NUL", _O_WRONLY | _O_BINARY);
    if (fd >= 0) win_point_stderr(fd);
    if (fd >= 0 && fd != saved_fd) _close(fd);
#else
    if (pipe_rd >= 0) {
        dbg_log_flush(200);
        set_out(orig_out);
        return 0;
    }
    if (saved_fd < 0) return 0;
    dup2(saved_fd, 2);
#endif
    return 0;
}

int dbg_redirect_stderr(const char *path) {
#ifdef _WIN32
    WCHAR w[1024];
    if (!MultiByteToWideChar(CP_UTF8, 0, path ? path : "NUL", -1, w, 1024)) return -1;
    // só acrescentar (FILE_APPEND_DATA): aberto do jeito normal ele começava
    // do byte 0, por cima do log das execuções anteriores
    HANDLE h = CreateFileW(w, FILE_APPEND_DATA | SYNCHRONIZE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return -1;
    if (drain_start() == 0) {
        set_out(h);
        return 0;
    }
    // sem o cano (não deveria acontecer): direto no arquivo, como antes
    if (saved_fd < 0) saved_fd = _dup(2);
    int fd = _open_osfhandle((intptr_t)h, _O_WRONLY | _O_APPEND | _O_BINARY);
    if (fd < 0) {
        CloseHandle(h);
        return -1;
    }
    win_point_stderr(fd);
    _close(fd);
    return 0;
#else
    int fd = open(path ? path : "/dev/null", O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
    if (fd < 0) return -1;
    if (drain_start() == 0) {
        set_out(fd);
        return 0;
    }
    if (saved_fd < 0) saved_fd = fcntl(2, F_DUPFD_CLOEXEC, 3);
    fflush(stderr);
    int r = dup2(fd, 2);
    close(fd);
    return r < 0 ? -1 : 0;
#endif
}

// Mexer no ambiente com outras threads lendo (getenv no encoder, no
// PipeWire...) não é seguro: liga uma vez só na vida do processo e nunca
// desliga (desligado o log, o que o C imprime volta pra saída de erro de
// antes, sem fazer mal).
void dbg_set_env(int on) {
    static int done = 0;
    if (!on || done || getenv("TELINHA_DEBUG")) return;
    done = 1;
#ifdef _WIN32
    _putenv_s("TELINHA_DEBUG", "1");
#else
    setenv("TELINHA_DEBUG", "1", 1);
#endif
}

#ifdef _WIN32
static unsigned long long ft(FILETIME f) {
    return ((unsigned long long)f.dwHighDateTime << 32) | f.dwLowDateTime;
}

int dbg_proc_stats(dbg_stats *s) {
    memset(s, 0, sizeof *s);
    FILETIME c, e, k, u, idle, sk, su;
    if (GetProcessTimes(GetCurrentProcess(), &c, &e, &k, &u)) {
        s->proc_cpu_ms = (ft(k) + ft(u)) / 10000;
    }
    if (GetSystemTimes(&idle, &sk, &su)) {
        // tempo do sistema todo (kernel inclui o ocioso)
        s->sys_total_ms = (ft(sk) + ft(su)) / 10000;
        s->sys_idle_ms = ft(idle) / 10000;
    }
    PROCESS_MEMORY_COUNTERS pmc;
    if (K32GetProcessMemoryInfo(GetCurrentProcess(), &pmc, sizeof pmc)) s->rss_kb = pmc.WorkingSetSize / 1024;
    MEMORYSTATUSEX ms;
    ms.dwLength = sizeof ms;
    if (GlobalMemoryStatusEx(&ms)) {
        s->ram_total_kb = ms.ullTotalPhys / 1024;
        s->ram_free_kb = ms.ullAvailPhys / 1024;
    }
    return 0;
}

typedef HRESULT(WINAPI *GetThreadDescription_fn)(HANDLE, PWSTR *);
typedef LONG(WINAPI *NtQueryInformationThread_fn)(HANDLE, int, PVOID, ULONG, PULONG);

// Nome (sem pasta e sem extensão) da DLL/exe onde a thread começou.
static void thread_module(DWORD tid, char *out, int cap) {
    static NtQueryInformationThread_fn q;
    static int looked;
    if (!looked) {
        looked = 1;
        q = (NtQueryInformationThread_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryInformationThread");
    }
    if (!q) return;
    HANDLE th = OpenThread(THREAD_QUERY_INFORMATION, FALSE, tid);
    if (!th) return;
    void *start = NULL;
    const LONG st = q(th, 9 /* ThreadQuerySetWin32StartAddress */, &start, sizeof start, NULL);
    CloseHandle(th);
    HMODULE m = NULL;
    if (st != 0 || !start ||
        !GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCWSTR)start, &m))
        return;
    WCHAR path[MAX_PATH];
    if (!GetModuleFileNameW(m, path, MAX_PATH)) return;
    WCHAR *base = path;
    for (WCHAR *p = path; *p; p++)
        if (*p == L'\\' || *p == L'/') base = p + 1;
    for (WCHAR *p = base; *p; p++)
        if (*p == L'.') *p = 0;
    WideCharToMultiByte(CP_UTF8, 0, base, -1, out, cap, NULL, NULL);
    out[cap - 1] = 0;
}

int dbg_threads(dbg_thread *out, int max) {
    static GetThreadDescription_fn get_desc;
    static int looked;
    if (!looked) {
        looked = 1;
        get_desc = (GetThreadDescription_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "GetThreadDescription");
    }
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (snap == INVALID_HANDLE_VALUE) return -1;
    const DWORD self = GetCurrentProcessId();
    THREADENTRY32 te;
    te.dwSize = sizeof te;
    int n = 0;
    for (BOOL ok = Thread32First(snap, &te); ok && n < max; ok = Thread32Next(snap, &te)) {
        if (te.th32OwnerProcessID != self) continue;
        HANDLE th = OpenThread(THREAD_QUERY_LIMITED_INFORMATION, FALSE, te.th32ThreadID);
        if (!th) continue;
        FILETIME c, e, k, u;
        dbg_thread *o = &out[n];
        o->tid = te.th32ThreadID;
        o->cpu_ms = GetThreadTimes(th, &c, &e, &k, &u) ? (ft(k) + ft(u)) / 10000 : 0;
        o->name[0] = 0;
        PWSTR d = NULL;
        if (get_desc && SUCCEEDED(get_desc(th, &d)) && d) {
            if (d[0]) WideCharToMultiByte(CP_UTF8, 0, d, -1, o->name, sizeof o->name, NULL, NULL);
            LocalFree(d);
        }
        o->name[sizeof o->name - 1] = 0;
        if (!o->name[0]) {
            // sem nome (driver de vídeo, Media Foundation, WASAPI...): a DLL
            // onde a thread começou diz de quem ela é
            char mod[20] = "";
            thread_module(te.th32ThreadID, mod, sizeof mod);
            snprintf(o->name, sizeof o->name, mod[0] ? "t%u@%s" : "t%u", (unsigned)te.th32ThreadID, mod);
        }
        CloseHandle(th);
        n++;
    }
    CloseHandle(snap);
    return n;
}

// Windows: versão, processador, memória e as placas (DXGI).
int dbg_sysinfo(char *out, int cap) {
    int n = 0;
    typedef LONG(WINAPI * RtlGetVersionFn)(OSVERSIONINFOW *);
    OSVERSIONINFOW v;
    memset(&v, 0, sizeof v);
    v.dwOSVersionInfoSize = sizeof v;
    RtlGetVersionFn rgv = (RtlGetVersionFn)(void *)GetProcAddress(GetModuleHandleA("ntdll.dll"), "RtlGetVersion");
    if (rgv) rgv(&v);
    const char *wine = GetProcAddress(GetModuleHandleA("ntdll.dll"), "wine_get_version") ? " (wine)" : "";
    n += snprintf(out + n, cap - n, "sistema: Windows %lu.%lu build %lu%s\n", v.dwMajorVersion, v.dwMinorVersion, v.dwBuildNumber, wine);
    char cpu[128] = "";
    DWORD sz = sizeof cpu;
    RegGetValueA(HKEY_LOCAL_MACHINE, "HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0", "ProcessorNameString", RRF_RT_REG_SZ, NULL, cpu, &sz);
    SYSTEM_INFO si;
    GetSystemInfo(&si);
    const char *cpu_name = cpu;
    while (*cpu_name == ' ') cpu_name++; // o registro às vezes vem com espaços na frente
    n += snprintf(out + n, cap - n, "processador: %s (%lu núcleos lógicos)\n", cpu_name, si.dwNumberOfProcessors);
    MEMORYSTATUSEX ms;
    ms.dwLength = sizeof ms;
    if (GlobalMemoryStatusEx(&ms)) n += snprintf(out + n, cap - n, "memória: %llu MB (%llu MB livres)\n", ms.ullTotalPhys >> 20, ms.ullAvailPhys >> 20);
    // placas de vídeo
    HMODULE dxgi = LoadLibraryA("dxgi.dll");
    typedef HRESULT(WINAPI * CreateFactory)(REFIID, void **);
    CreateFactory cf = dxgi ? (CreateFactory)(void *)GetProcAddress(dxgi, "CreateDXGIFactory1") : NULL;
    static const GUID iid_factory1 = {0x770aae78, 0xf26f, 0x4dba, {0xa8, 0x29, 0x25, 0x3c, 0x83, 0xd1, 0xb3, 0x87}};
    IDXGIFactory1 *f = NULL;
    if (cf && SUCCEEDED(cf(&iid_factory1, (void **)&f)) && f) {
        IDXGIAdapter1 *a = NULL;
        for (UINT i = 0; f->lpVtbl->EnumAdapters1(f, i, &a) == S_OK; i++) {
            DXGI_ADAPTER_DESC1 d;
            if (SUCCEEDED(a->lpVtbl->GetDesc1(a, &d))) {
                char name[128];
                WideCharToMultiByte(CP_UTF8, 0, d.Description, -1, name, sizeof name, NULL, NULL);
                n += snprintf(out + n, cap - n, "placa %u: %s (vendor %04x, %llu MB de vídeo)%s\n", i, name, d.VendorId,
                              (unsigned long long)d.DedicatedVideoMemory >> 20, (d.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) ? " [software]" : "");
            }
            a->lpVtbl->Release(a);
            if (n >= cap - 1) break;
        }
        f->lpVtbl->Release(f);
    }
    return n;
}

// Proxy do sistema (o das configurações do Windows, com PAC/WPAD) no 8.1+;
// o DEFAULT_PROXY só vê o do netsh, e atrás de proxy corporativo nada saía.
static HINTERNET open_winhttp(void) {
    HINTERNET s = WinHttpOpen(L"telinha", 4 /* WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY */, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!s) s = WinHttpOpen(L"telinha", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    return s;
}

// Manda `path` num POST multipart (campo `field`; `content` vai junto como
// texto, pro Discord). Resposta em `out`. Retorna o código HTTP, ou -1.
int dbg_http_post_file(const char *url, const char *path, const char *field, const char *filename, const char *content, char *out, int cap) {
    if (cap > 0) out[0] = 0;
    // arquivo inteiro na memória (o log é limitado por quem chama)
    WCHAR wpath[1024];
    if (!MultiByteToWideChar(CP_UTF8, 0, path, -1, wpath, 1024)) return -1;
    HANDLE fh = CreateFileW(wpath, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
    if (fh == INVALID_HANDLE_VALUE) return -1;
    LARGE_INTEGER fsz;
    GetFileSizeEx(fh, &fsz);
    if (fsz.QuadPart > 200ll * 1024 * 1024) {
        CloseHandle(fh);
        return -1;
    }
    const char *boundary = "----telinhaDebugBoundary7MA4YWxk";
    char head[1024], mid[512];
    int hl = 0;
    if (content && content[0])
        hl += snprintf(head + hl, sizeof head - hl, "--%s\r\nContent-Disposition: form-data; name=\"content\"\r\n\r\n%s\r\n", boundary, content);
    hl += snprintf(head + hl, sizeof head - hl, "--%s\r\nContent-Disposition: form-data; name=\"%s\"; filename=\"%s\"\r\nContent-Type: text/plain\r\n\r\n", boundary, field, filename);
    int ml = snprintf(mid, sizeof mid, "\r\n--%s--\r\n", boundary);
    size_t total = (size_t)hl + (size_t)fsz.QuadPart + (size_t)ml;
    char *body = malloc(total);
    if (!body) {
        CloseHandle(fh);
        return -1;
    }
    memcpy(body, head, hl);
    DWORD got = 0;
    ReadFile(fh, body + hl, (DWORD)fsz.QuadPart, &got, NULL);
    CloseHandle(fh);
    memcpy(body + hl + got, mid, ml);
    total = (size_t)hl + got + ml;

    WCHAR wurl[1024];
    MultiByteToWideChar(CP_UTF8, 0, url, -1, wurl, 1024);
    URL_COMPONENTS uc;
    WCHAR host[256], upath[1024];
    memset(&uc, 0, sizeof uc);
    uc.dwStructSize = sizeof uc;
    uc.lpszHostName = host;
    uc.dwHostNameLength = 256;
    uc.lpszUrlPath = upath;
    uc.dwUrlPathLength = 1024;
    int code = -1;
    HINTERNET s = NULL, c = NULL, r = NULL;
    if (!WinHttpCrackUrl(wurl, 0, 0, &uc)) goto done;
    s = open_winhttp();
    if (!s) goto done;
    WinHttpSetTimeouts(s, 15000, 15000, 300000, 300000);
    c = WinHttpConnect(s, host, uc.nPort, 0);
    if (!c) goto done;
    r = WinHttpOpenRequest(c, L"POST", upath, NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, uc.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    if (!r) goto done;
    WCHAR hdr[160];
    swprintf(hdr, 160, L"Content-Type: multipart/form-data; boundary=%hs\r\n", boundary);
    if (!WinHttpSendRequest(r, hdr, (DWORD)-1L, body, (DWORD)total, (DWORD)total, 0)) goto done;
    if (!WinHttpReceiveResponse(r, NULL)) goto done;
    DWORD st = 0, sz = sizeof st;
    WinHttpQueryHeaders(r, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX, &st, &sz, WINHTTP_NO_HEADER_INDEX);
    code = (int)st;
    int len = 0;
    for (;;) {
        DWORD rd = 0;
        if (len >= cap - 1 || !WinHttpReadData(r, out + len, (DWORD)(cap - 1 - len), &rd) || rd == 0) break;
        len += (int)rd;
    }
    if (cap > 0) out[len] = 0;
done:
    free(body);
    if (r) WinHttpCloseHandle(r);
    if (c) WinHttpCloseHandle(c);
    if (s) WinHttpCloseHandle(s);
    return code;
}
#else
int dbg_proc_stats(dbg_stats *s) {
    memset(s, 0, sizeof *s);
    return 0; // Linux: lido em Zig (/proc)
}

int dbg_threads(dbg_thread *out, int max) {
    (void)out;
    (void)max;
    return -1; // Linux: /proc/self/task, em Zig
}

int dbg_sysinfo(char *out, int cap) {
    if (cap > 0) out[0] = 0;
    return 0; // Linux: lido em Zig (/proc, /etc/os-release)
}

// Linux: o curl do sistema (sem shell: os argumentos vão direto).
int dbg_http_post_file(const char *url, const char *path, const char *field, const char *filename, const char *content, char *out, int cap) {
    if (cap > 0) out[0] = 0;
    char form[1400], cont[1200];
    snprintf(form, sizeof form, "%s=@%s;filename=%s;type=text/plain", field, path, filename);
    snprintf(cont, sizeof cont, "content=%s", content ? content : "");
    const char *argv[16];
    int a = 0;
    argv[a++] = "curl";
    argv[a++] = "-sS";
    argv[a++] = "--max-time";
    argv[a++] = "300";
    argv[a++] = "-w";
    argv[a++] = "\n%{http_code}";
    argv[a++] = "-F";
    argv[a++] = form;
    if (content && content[0]) {
        argv[a++] = "--form-string"; // texto puro (sem @arquivo nem ;type=)
        argv[a++] = cont;
    }
    argv[a++] = url;
    argv[a] = NULL;
    int pfd[2];
    // fecha no exec: um processo que outra thread abrir agora não herda a
    // ponta de escrita (senão a leitura daqui nunca veria o fim)
    if (pipe(pfd) != 0) return -1;
    fcntl(pfd[0], F_SETFD, FD_CLOEXEC);
    fcntl(pfd[1], F_SETFD, FD_CLOEXEC); // o adddup2 do spawn tira isso no stdout do curl
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, pfd[1], 1);
    posix_spawn_file_actions_addclose(&fa, pfd[0]);
    pid_t pid;
    int rc = posix_spawnp(&pid, "curl", &fa, NULL, (char *const *)argv, environ);
    posix_spawn_file_actions_destroy(&fa);
    close(pfd[1]);
    if (rc != 0) {
        close(pfd[0]);
        return -1;
    }
    // lê tudo (o curl trava se ninguém ler); o que não cabe em `out` só
    // guarda o fim, que é onde vem o código HTTP
    int len = 0, over = 0;
    char tail[64];
    int tl = 0;
    for (;;) {
        char tmp[4096];
        char *dst = len < cap - 1 ? out + len : tmp;
        int room = len < cap - 1 ? cap - 1 - len : (int)sizeof tmp;
        ssize_t rd = read(pfd[0], dst, room);
        if (rd < 0 && errno == EINTR) continue;
        if (rd <= 0) break;
        if (dst == tmp) {
            over = 1;
            int k = rd > (ssize_t)sizeof tail - 1 ? (int)sizeof tail - 1 : (int)rd;
            if (tl + k > (int)sizeof tail - 1) {
                int drop = tl + k - ((int)sizeof tail - 1);
                memmove(tail, tail + drop, tl - drop);
                tl -= drop;
            }
            memcpy(tail + tl, tmp + rd - k, k);
            tl += k;
        } else
            len += (int)rd;
    }
    close(pfd[0]);
    int status = 0;
    waitpid(pid, &status, 0);
    if (cap > 0) out[len] = 0;
    tail[tl] = 0;
    // última linha = código HTTP (-w)
    char *nl = strrchr(over ? tail : out, '\n');
    if (!nl) return -1;
    int code = atoi(nl + 1);
    if (!over) *nl = 0;
    return code > 0 ? code : -1;
}
#endif
