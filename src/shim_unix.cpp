// xcpp helper for macOS and Linux. Loaded into the xeus-cpp kernel with DYLD_INSERT_LIBRARIES / LD_PRELOAD.
// It wraps the call that compiles a cell (see common.hpp and cells.hpp), keeps the kernel alive when a cell
// crashes, lets the Stop button interrupt a cell, and routes C stdio through the notebook's streams.
#include <algorithm>
#include <atomic>
#include <cerrno>
#include <climits>
#include <csetjmp>
#include <csignal>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <cxxabi.h>
#include <exception>
#include <dlfcn.h>
#include <iostream>
#include <map>
#include <mutex>
#include <pthread.h>
#include <string>
#include <sys/time.h>
#include <typeinfo>
#include <unistd.h>
#include <utility>
#include <vector>
#include "common.hpp"
#ifdef __GLIBC__
#define NOEXC noexcept      // glibc declares these functions so
#else
#define NOEXC
#endif
#define EXPORT __attribute__((visibility("default")))

namespace CppImpl {     // from CppInterOp
enum CaptureStreamKind : char { kStdOut = 1, kStdErr };
int Process(const char* code);
void CodeComplete(std::vector<std::string>& results, const char* code, unsigned line, unsigned col);
void BeginStdStreamCapture(CaptureStreamKind kind);
std::string EndStdStreamCapture();
void* GetNamed(const std::string& name, void* parent);
void* GetFunctionReturnType(void*); void* GetPointeeType(void*); void* GetScopeFromType(void*);
void GetClassMethods(void*, std::vector<void*>&); std::string GetName(void*); bool IsPublicMethod(void*);
size_t GetNumBases(void*); void* GetBaseClass(void*, size_t); void GetDatamembers(void*, std::vector<void*>&); bool IsPublicVariable(void*);
}
// macOS: the dynamic linker redirects other images' calls to the replacement; our own calls reach the original.
// Linux: we define the symbol itself, and since we are loaded first everyone finds ours; NEXT() finds the original.
#ifdef __APPLE__
#define HOOK(name) xcpp_##name
#define REAL(name) name
#define INTERPOSE(name) __attribute__((used, section("__DATA,__interpose"))) static struct { const void* r; const void* o; } ip_##name = { (const void*)(unsigned long)&xcpp_##name, (const void*)(unsigned long)&name };
#else
#define HOOK(name) name
#define REAL(name) (*[] { static auto f = (decltype(&name))dlsym(RTLD_NEXT, #name); return f; }())
#define INTERPOSE(name)
#endif

// ---- Guarded execution. Each thread that runs user code has a jump target for signals and exit().
struct Guard { sigjmp_buf env; char msg[400]; volatile sig_atomic_t active; };
#ifdef __linux__
__attribute__((tls_model("initial-exec")))
#endif
static thread_local Guard* g_guard;
static volatile sig_atomic_t g_running; static pthread_t g_main; static volatile sig_atomic_t g_int_tries;
[[noreturn]] static void stop(const char* msg) { Guard* g = g_guard; if (msg != g->msg) { strncpy(g->msg, msg, sizeof g->msg - 1); g->msg[sizeof g->msg - 1] = 0; } siglongjmp(g->env, 1); }

static void* program_counter(void* uc) {
    auto u = (ucontext_t*)uc;
#if defined(__APPLE__) && defined(__arm64__)
    return (void*)__darwin_arm_thread_state64_get_pc(u->uc_mcontext->__ss);
#elif defined(__APPLE__)
    return (void*)u->uc_mcontext->__ss.__rip;
#elif defined(__aarch64__)
    return (void*)u->uc_mcontext.pc;
#elif defined(__x86_64__)
    return (void*)u->uc_mcontext.gregs[REG_RIP];
#else
    return nullptr;
#endif
}
static bool in_compiler(void* pc) { Dl_info i; return dladdr(pc, &i) && i.dli_fname && strstr(i.dli_fname, "CppInterOp"); }
static void on_crash(int sig, siginfo_t* si, void* uc) {
    if (!g_guard || !g_guard->active) { signal(sig, SIG_DFL); raise(sig); return; }
    if (sig != SIGABRT && in_compiler(program_counter(uc))) stop("The C++ compiler itself crashed on this cell (a clang bug). Try writing it differently, for example inside a function");
    if (sig == SIGSEGV || sig == SIGBUS) {
        char here; (void)here; auto a = (char*)si->si_addr; pthread_t self = pthread_self(); char* lo; size_t n;     // near the end of this thread's stack?
#ifdef __APPLE__
        n = pthread_get_stacksize_np(self); lo = (char*)pthread_get_stackaddr_np(self) - n;
#else
        pthread_attr_t at; void* p = nullptr; n = 0; if (!pthread_getattr_np(self, &at)) { pthread_attr_getstack(&at, &p, &n); pthread_attr_destroy(&at); } lo = (char*)p;
#endif
        if (n && a && a > lo - (1 << 20) && a < lo + (1 << 18)) stop("Stack overflow: probably infinite recursion");
        stop("Segmentation fault: the program accessed invalid memory (null or dangling pointer, or index out of range)");
    }
    if (sig == SIGFPE) stop("Integer division by zero");
    if (sig == SIGABRT) stop(g_guard->msg[0] ? g_guard->msg : "The program aborted: abort() was called, or memory was freed twice");
    stop("The program crashed (illegal operation; for example a function that never returns a value)");
}
// Stop button. Jumping out of the middle of malloc or a library lock would be unsafe, so wait (up to 2 s) until the
// thread is in the cell's own code, which belongs to no loaded library.
static timespec g_int_start;        // real time, not timer ticks: their length differs between systems
static bool waited_too_long() {
    timespec n; clock_gettime(CLOCK_MONOTONIC, &n); if (!g_int_tries) { g_int_tries = 1; g_int_start = n; }
    return (n.tv_sec - g_int_start.tv_sec) * 1000 + (n.tv_nsec - g_int_start.tv_nsec) / 1000000 > 2000;
}
static void on_interrupt(int, siginfo_t*, void* uc) {
    if (!g_running) return;
    if (!pthread_equal(pthread_self(), g_main)) { pthread_kill(g_main, SIGINT); return; }
    if (!g_guard || !g_guard->active) return;
    Dl_info i; if (!dladdr(program_counter(uc), &i) || waited_too_long()) stop("Interrupted");
    itimerval t{}; t.it_value.tv_usec = 250; setitimer(ITIMER_REAL, &t, nullptr);
}
static std::string describe_current();
static void on_terminate() {
    if (!g_guard || !g_guard->active) abort();
    std::string m = "std::terminate() was called: an exception left a noexcept function, or a joinable std::thread was destroyed";
    if (std::current_exception()) m = "Uncaught exception of type " + describe_current();
    strncpy(g_guard->msg, m.c_str(), sizeof g_guard->msg - 1); stop(g_guard->msg);
}
static std::string pretty(const std::string& s) {
    int st = 1; const char* n = s.c_str(); char* d = abi::__cxa_demangle(n, nullptr, nullptr, &st); if (st && *n == '_') d = abi::__cxa_demangle(n + 1, nullptr, nullptr, &st);
    std::string r = !st && d ? d : s; free(d);
    for (const char* x : { "std::__1::", "std::__cxx11::" }) for (size_t p; (p = r.find(x)) != r.npos;) r.replace(p, strlen(x), "std::"); return r;
}
static std::string describe_current() {
    try { throw; } catch (const std::exception& e) { return pretty(typeid(e).name()) + ": " + e.what(); }
    catch (const std::string& e) { return "std::string: " + e; } catch (const char* e) { return std::string("const char*: ") + e; }
    catch (int e) { return "int: " + std::to_string(e); } catch (...) { auto t = abi::__cxa_current_exception_type(); return t ? pretty(t->name()) : "unknown type"; }
}
static const int k_crash[] = { SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGABRT, SIGTRAP };
struct AltStack { stack_t old; char* mem; AltStack() { const size_t n = 1 << 17; mem = (char*)malloc(n); stack_t s{}; s.ss_sp = mem; s.ss_size = n; sigaltstack(&s, &old); } ~AltStack() { if (old.ss_flags & SS_DISABLE) { stack_t s{}; s.ss_flags = SS_DISABLE; s.ss_size = 1 << 17; sigaltstack(&s, nullptr); } else sigaltstack(&old, nullptr); free(mem); } };

static std::mutex g_te_lock; static std::vector<std::string> g_thread_errors;
static void thread_error(const std::string& s) { std::lock_guard<std::mutex> l(g_te_lock); g_thread_errors.push_back("In a thread: " + s); }

#ifdef __APPLE__
static int real_process(const char* c) { return CppImpl::Process(c); }
#else
static int real_process(const char* c) { static auto f = (int (*)(const char*))dlsym(RTLD_NEXT, "_ZN7CppImpl7ProcessEPKc"); return f(c); }
#endif
static int run(const std::string& code, std::string& err) {
    static AltStack alt; struct sigaction sa{}, old[6], si{}; sa.sa_sigaction = on_crash; sa.sa_flags = SA_SIGINFO | SA_ONSTACK; sigemptyset(&sa.sa_mask);
    si.sa_sigaction = on_interrupt; si.sa_flags = SA_SIGINFO | SA_ONSTACK; sigemptyset(&si.sa_mask);
    for (int i = 0; i < 6; ++i) sigaction(k_crash[i], &sa, &old[i]);
    sigaction(SIGINT, &si, nullptr); sigaction(SIGALRM, &si, nullptr);
    auto old_term = std::set_terminate(on_terminate); g_main = pthread_self(); g_int_tries = 0; std::clog.rdbuf(std::cerr.rdbuf());
    fflush(stderr); CppImpl::BeginStdStreamCapture(CppImpl::kStdErr);
    static Guard g; g.msg[0] = 0; volatile bool crashed = false, threw = false; static int rc; static std::string what; rc = 0; what.clear();
    if (sigsetjmp(g.env, 1) == 0) {
        g_guard = &g; g.active = 1; g_running = 1;
        try { rc = real_process(code.c_str()); } catch (...) { threw = true; what = describe_current(); }
    } else crashed = true;
    g_running = 0; g.active = 0; g_guard = nullptr;
    itimerval t{}; setitimer(ITIMER_REAL, &t, nullptr); std::set_terminate(old_term); for (int i = 0; i < 6; ++i) sigaction(k_crash[i], &old[i], nullptr);
    fflush(stderr); err = CppImpl::EndStdStreamCapture(); std::cout.clear(); std::cout.flush(); std::cerr.flush(); fflush(stdout);
    std::vector<std::string> te; { std::lock_guard<std::mutex> l(g_te_lock); te.swap(g_thread_errors); }
    if (threw) throw std::runtime_error("Uncaught exception of type " + what);
    if (crashed && g.msg[0]) throw std::runtime_error(g.msg);
    if (!te.empty()) throw std::runtime_error(te[0]);
    return rc;
}

// ---- Replacements for C library functions, active only while a guarded thread runs a cell.
#define GUARDED (g_guard && g_guard->active)
extern "C" {
EXPORT void xcpp_do_exit(int code) { if (code) snprintf(g_guard->msg, sizeof g_guard->msg, "Program exited with code %d", code); else g_guard->msg[0] = 0; siglongjmp(g_guard->env, 1); }
EXPORT __attribute__((noreturn)) void HOOK(exit)(int code) NOEXC { if (GUARDED) xcpp_do_exit(code); REAL(exit)(code); __builtin_unreachable(); }
EXPORT __attribute__((noreturn)) void HOOK(_Exit)(int code) NOEXC { if (GUARDED) xcpp_do_exit(code); REAL(_Exit)(code); __builtin_unreachable(); }
#ifdef __APPLE__
void __assert_rtn(const char*, const char*, int, const char*) __attribute__((noreturn));
EXPORT __attribute__((noreturn)) void xcpp___assert_rtn(const char* f, const char* file, int line, const char* e) { if (GUARDED) { snprintf(g_guard->msg, sizeof g_guard->msg, "Assertion failed: %s (line %d)", e, line); siglongjmp(g_guard->env, 1); } __assert_rtn(f, file, line, e); }
#else
EXPORT __attribute__((noreturn)) void __assert_fail(const char* e, const char* file, unsigned line, const char* f) noexcept { if (GUARDED) { snprintf(g_guard->msg, sizeof g_guard->msg, "Assertion failed: %s (line %u)", e, line); siglongjmp(g_guard->env, 1); } fprintf(stderr, "%s:%u: %s: Assertion `%s' failed.\n", file, line, f, e); abort(); }
#endif
// Threads: an error ends the thread, not the kernel.
struct ThreadArg { void* (*f)(void*); void* a; };
static void* thread_main(void* p) {
    ThreadArg t = *(ThreadArg*)p; delete (ThreadArg*)p; AltStack alt; Guard g; g.msg[0] = 0; void* volatile r = nullptr;
    if (sigsetjmp(g.env, 1) == 0) { g_guard = &g; g.active = 1; r = t.f(t.a); g.active = 0; } else { g.active = 0; thread_error(g.msg[0] ? g.msg : "exit() was called"); }
    g_guard = nullptr; return r;
}
EXPORT int HOOK(pthread_create)(pthread_t* id, const pthread_attr_t* at, void* (*f)(void*), void* a) NOEXC {
    if (!GUARDED) return REAL(pthread_create)(id, at, f, a);
    auto t = new ThreadArg{ f, a }; int e = REAL(pthread_create)(id, at, thread_main, t); if (e) delete t; return e;
}
}
// stdio through std::cout / std::cerr / std::cin, so it interleaves with them and input boxes work.
static thread_local bool g_in_stdio; struct Io { bool on; explicit Io(bool c) : on(c && !g_in_stdio) { if (on) g_in_stdio = true; } ~Io() { if (on) g_in_stdio = false; } explicit operator bool() const { return on; } };
static bool is_console(FILE* f) { return GUARDED && (f == stdout || f == stderr); }
static std::ostream& con(FILE* f) { return f == stdout ? std::cout : std::cerr; }
static int print(FILE* f, const char* fmt, va_list a) { va_list b; va_copy(b, a); int n = vsnprintf(nullptr, 0, fmt, b); va_end(b); if (n < 0) return n; std::string s(n + 1, 0); vsnprintf(&s[0], s.size(), fmt, a); con(f).write(s.data(), n); return n; }
static int scan(const char* fmt, va_list a);
#define VA(call) va_list a; va_start(a, fmt); int r = call; va_end(a); return r
extern "C" {
EXPORT int HOOK(vfprintf)(FILE* f, const char* fmt, va_list a) { if (Io io{ is_console(f) }) return print(f, fmt, a); return REAL(vfprintf)(f, fmt, a); }
EXPORT int HOOK(vprintf)(const char* fmt, va_list a) { return HOOK(vfprintf)(stdout, fmt, a); }
EXPORT int HOOK(printf)(const char* fmt, ...) { VA(HOOK(vfprintf)(stdout, fmt, a)); }
EXPORT int HOOK(fprintf)(FILE* f, const char* fmt, ...) { VA(HOOK(vfprintf)(f, fmt, a)); }
EXPORT int HOOK(fputs)(const char* s, FILE* f) { if (Io io{ is_console(f) }) { con(f) << s; return 0; } return REAL(fputs)(s, f); }
EXPORT int HOOK(puts)(const char* s) { if (Io io{ is_console(stdout) }) { std::cout << s << '\n'; return 0; } return REAL(puts)(s); }
EXPORT int HOOK(fputc)(int c, FILE* f) { if (Io io{ is_console(f) }) { con(f).put((char)c); return (unsigned char)c; } return REAL(fputc)(c, f); }
EXPORT int HOOK(putc)(int c, FILE* f) { return HOOK(fputc)(c, f); }
EXPORT int HOOK(putchar)(int c) { return HOOK(fputc)(c, stdout); }
EXPORT size_t HOOK(fwrite)(const void* p, size_t z, size_t n, FILE* f) { if (Io io{ is_console(f) }) { con(f).write((const char*)p, z * n); return n; } return REAL(fwrite)(p, z, n, f); }
EXPORT int HOOK(fflush)(FILE* f) { if (Io io{ is_console(f) }) { con(f).flush(); return 0; } return REAL(fflush)(f); }
EXPORT int HOOK(fgetc)(FILE* f) { if (Io io{ GUARDED && f == stdin }) return std::cin.rdbuf()->sbumpc(); return REAL(fgetc)(f); }
EXPORT int HOOK(getc)(FILE* f) { return HOOK(fgetc)(f); }
EXPORT int HOOK(getchar)() { return HOOK(fgetc)(stdin); }
EXPORT char* HOOK(fgets)(char* s, int n, FILE* f) {
    if (Io io{ GUARDED && f == stdin }) { int i = 0; while (i < n - 1) { int c = std::cin.rdbuf()->sbumpc(); if (c == EOF) break; s[i++] = (char)c; if (c == '\n') break; } if (!i) return nullptr; s[i] = 0; return s; }
    return REAL(fgets)(s, n, f);
}
#ifdef __APPLE__
EXPORT int HOOK(vfscanf)(FILE* f, const char* fmt, va_list a) { if (Io io{ GUARDED && f == stdin }) return scan(fmt, a); return REAL(vfscanf)(f, fmt, a); }
EXPORT int HOOK(vscanf)(const char* fmt, va_list a) { return HOOK(vfscanf)(stdin, fmt, a); }
EXPORT int HOOK(scanf)(const char* fmt, ...) { VA(HOOK(vfscanf)(stdin, fmt, a)); }
EXPORT int HOOK(fscanf)(FILE* f, const char* fmt, ...) { VA(HOOK(vfscanf)(f, fmt, a)); }
#else       // glibc's headers rename these functions depending on the language version, so export every name explicitly
static int any_vfscanf(FILE* f, const char* fmt, va_list a) {
    if (Io io{ GUARDED && f == stdin }) return scan(fmt, a);
    static auto real = (int (*)(FILE*, const char*, va_list))dlsym(RTLD_NEXT, "__isoc99_vfscanf"); return real(f, fmt, a);
}
#define SCANF_NAMES(id, prefix) \
    EXPORT int id##_vf(FILE* f, const char* fmt, va_list a) __asm__(prefix "vfscanf"); int id##_vf(FILE* f, const char* fmt, va_list a) { return any_vfscanf(f, fmt, a); } \
    EXPORT int id##_v(const char* fmt, va_list a) __asm__(prefix "vscanf"); int id##_v(const char* fmt, va_list a) { return any_vfscanf(stdin, fmt, a); } \
    EXPORT int id##_s(const char* fmt, ...) __asm__(prefix "scanf"); int id##_s(const char* fmt, ...) { VA(any_vfscanf(stdin, fmt, a)); } \
    EXPORT int id##_f(FILE* f, const char* fmt, ...) __asm__(prefix "fscanf"); int id##_f(FILE* f, const char* fmt, ...) { VA(any_vfscanf(f, fmt, a)); }
SCANF_NAMES(xs_plain, "") SCANF_NAMES(xs_99, "__isoc99_") SCANF_NAMES(xs_23, "__isoc23_")
EXPORT int __printf_chk(int, const char* fmt, ...) { VA(vfprintf(stdout, fmt, a)); }
EXPORT int __fprintf_chk(FILE* f, int, const char* fmt, ...) { VA(vfprintf(f, fmt, a)); }
#endif
// Thread-local variables: the JIT uses emulated TLS.
struct EmuTls { size_t size, align; void* index; void* init; };
// A thread-local variable of a real library (libstdc++ has some): `init` names it, and dlsym gives this thread's copy.
static const size_t k_native_tls = ~size_t(0);
static void* native_tls(const char* name) {
    static std::map<std::string, EmuTls>* made; if (!made) made = new std::map<std::string, EmuTls>;
    if (!dlsym(RTLD_DEFAULT, name)) return nullptr; auto it = made->emplace(name, EmuTls{}).first; it->second = { k_native_tls, 0, nullptr, (void*)it->first.c_str() }; return &it->second;
}
EXPORT void* __emutls_get_address(EmuTls* c) {
    if (c->size == k_native_tls) return dlsym(RTLD_DEFAULT, (const char*)c->init);
    static thread_local std::map<EmuTls*, void*>* vars; if (!vars) vars = new std::map<EmuTls*, void*>; void*& p = (*vars)[c];
    if (!p) { if (posix_memalign(&p, std::max<size_t>(c->align, 16), c->size ? c->size : 1)) throw std::bad_alloc(); if (c->init) memcpy(p, c->init, c->size); else memset(p, 0, c->size); } return p;
}
}
static int scan(const char* fmt, va_list a) {
    auto b = std::cin.rdbuf(); int done = 0, read = 0; const bool secure = false;
    auto peek = [&] { return b->sgetc(); }; auto next = [&] { ++read; return b->sbumpc(); }; auto ws = [&] { while (peek() != EOF && isspace(peek())) next(); };
    for (const char* p = fmt; *p; ++p) {
        if (isspace((unsigned char)*p)) { if (p[1]) ws(); continue; }      // trailing whitespace would wait for more input
        if (*p != '%') { if (peek() != (unsigned char)*p) return peek() == EOF && !done ? EOF : done; next(); continue; }
        ++p; if (*p == '%') { ws(); if (peek() != '%') return done; next(); continue; }
        bool skip = false; if (*p == '*') { skip = true; ++p; } int w = 0; while (isdigit((unsigned char)*p)) w = w * 10 + *p++ - '0'; if (!w) w = INT_MAX;
        int len = 0; for (;; ++p) { if (*p == 'h') --len; else if (*p == 'l' || *p == 'L') ++len; else if (*p == 'z' || *p == 'j' || *p == 't') len = 2; else if (p[0] == 'I' && p[1] == '6') { len = 2; p += 2; } else break; }
        char c = *p; if (c == 'n') { if (!skip) *va_arg(a, int*) = read; continue; }
        if (c != 'c' && c != '[') ws(); if (peek() == EOF) return done ? done : EOF;
        if (c == 'c' || c == 's' || c == '[') {
            bool set[256] = {}, neg = false; if (c == '[') { ++p; if (*p == '^') { neg = true; ++p; } const char* st = p; for (; *p && (*p != ']' || p == st); ++p) { if (*p == '-' && p != st && p[1] && p[1] != ']') { for (int q = (unsigned char)p[-1]; q <= (unsigned char)p[1]; ++q) set[q] = true; ++p; } else set[(unsigned char)*p] = true; } }
            char* d = skip ? nullptr : va_arg(a, char*); size_t cap = !skip && secure ? va_arg(a, unsigned) : SIZE_MAX, n = 0; if (c == 'c' && w == INT_MAX) w = 1;
            while (w-- > 0) { int ch = peek(); if (ch == EOF || (c == 's' && isspace(ch)) || (c == '[' && set[ch] == neg)) break; next(); if (d) { if (n + (c != 'c') >= cap) { *d = 0; return done; } d[n] = (char)ch; } ++n; }
            if (!n) return done; if (d && c != 'c') d[n] = 0; if (!skip) ++done; continue;
        }
        std::string t; bool fl = strchr("fFeEgGaA", c), hex = c == 'x' || c == 'X' || c == 'p'; auto take = [&](const char* cs) { int ch = peek(); if (ch == EOF || !ch || !strchr(cs, ch) || (int)t.size() >= w) return false; t += (char)next(); return true; };
        take("+-"); if (fl) { while (take("0123456789")); if (take(".")) while (take("0123456789")); if (!t.empty() && take("eE")) { take("+-"); while (take("0123456789")); } }
        else { if ((hex || c == 'i') && take("0") && take("xX")) hex = true; while (take(hex ? "0123456789abcdefABCDEF" : c == 'o' ? "01234567" : "0123456789")); }
        if (t.find_first_of("0123456789abcdefABCDEF") == t.npos) return done; if (skip) continue;
        if (fl) { double v = strtod(t.c_str(), nullptr); auto d = va_arg(a, void*); if (len) *(double*)d = v; else *(float*)d = (float)v; }
        else { int base = hex ? 16 : c == 'o' ? 8 : c == 'i' ? 0 : 10; auto v = c == 'd' || c == 'i' ? (unsigned long long)strtoll(t.c_str(), nullptr, base) : strtoull(t.c_str(), nullptr, base); auto d = va_arg(a, void*);
            if (c == 'p' || len >= 2) *(long long*)d = v; else if (len <= -2) *(char*)d = (char)v; else if (len == -1) *(short*)d = (short)v; else *(int*)d = (int)v; }
        ++done;
    }
    return done;
}

// A call to a declared but undefined function must not fail to link: that would also invalidate every library template
// first used in the same cell. Give the JIT a stub that throws when called.
static std::string g_undefined[128]; static int g_undefined_n;
template <int N> static void undefined_stub() { throw std::logic_error("undefined function called: " + g_undefined[N]); }
template <int... N> static void* stub_address(int n, std::integer_sequence<int, N...>) { static void* t[] = { (void*)&undefined_stub<N>... }; return t[n]; }
static void* undefined_function(const char* name) {
    if (strncmp(name, "_Z", 2) || name[2] == 'T' || name[2] == 'G') return nullptr;
    std::string p = pretty(name); if (p.find('(') == p.npos) return nullptr;        // a variable
    for (int i = 0; i < g_undefined_n; ++i) if (g_undefined[i] == p) return stub_address(i, std::make_integer_sequence<int, 128>());
    if (g_undefined_n == 128) return nullptr; g_undefined[g_undefined_n] = p; return stub_address(g_undefined_n++, std::make_integer_sequence<int, 128>());
}
#ifndef __APPLE__
static void* real_dlsym(void* h, const char* n) {
    static void* (*f)(void*, const char*); if (!f) for (const char* v : { "GLIBC_2.34", "GLIBC_2.17", "GLIBC_2.2.5" }) if ((f = (decltype(f))dlvsym(RTLD_NEXT, "dlsym", v))) break; return f(h, n);
}
#endif
extern "C" EXPORT void* HOOK(dlsym)(void* h, const char* n) NOEXC {
#ifdef __APPLE__
    void* r = dlsym(h, n);
#else
    void* r = real_dlsym(h, n);
#endif
    if (!r && n && g_running && GUARDED && in_compiler(__builtin_return_address(0))) r = !strncmp(n, "__emutls_v.", 11) ? native_tls(n + 11) : undefined_function(n);
    return r;
}

// ---- The hooks into xeus-cpp.
#ifdef __APPLE__
static int xcpp_process(const char* code) { return process_cell(code); }
static void xcpp_complete(std::vector<std::string>& o, const char* c, unsigned l, unsigned n) { complete_cell(o, c, l, n); }
#define PAIR(id, r, o) __attribute__((used, section("__DATA,__interpose"))) static struct { const void* a; const void* b; } id = { (const void*)(unsigned long)&r, (const void*)(unsigned long)&o };
PAIR(ip_process, xcpp_process, CppImpl::Process)
PAIR(ip_complete, xcpp_complete, CppImpl::CodeComplete)
INTERPOSE(dlsym) INTERPOSE(exit) INTERPOSE(_Exit) INTERPOSE(__assert_rtn) INTERPOSE(pthread_create) INTERPOSE(vfprintf) INTERPOSE(vprintf) INTERPOSE(printf) INTERPOSE(fprintf)
INTERPOSE(fputs) INTERPOSE(puts) INTERPOSE(fputc) INTERPOSE(putc) INTERPOSE(putchar) INTERPOSE(fwrite) INTERPOSE(fflush) INTERPOSE(fgetc) INTERPOSE(getc) INTERPOSE(getchar) INTERPOSE(fgets)
INTERPOSE(vfscanf) INTERPOSE(vscanf) INTERPOSE(scanf) INTERPOSE(fscanf)
#else
namespace CppImpl { EXPORT int Process(const char* code) { return process_cell(code); } EXPORT void CodeComplete(std::vector<std::string>& o, const char* c, unsigned l, unsigned n) { complete_cell(o, c, l, n); } }
#endif
__attribute__((constructor)) static void start() {
    unsetenv("LD_PRELOAD"); unsetenv("DYLD_INSERT_LIBRARIES");      // not for the programs a cell starts
    Dl_info i; if (dladdr((void*)&start, &i) && i.dli_fname) { helper_dir() = i.dli_fname; helper_dir().erase(helper_dir().find_last_of('/') + 1); }
#define FN(name) &CppImpl::name
    api.GetNamed = FN(GetNamed); api.GetRet = FN(GetFunctionReturnType); api.GetPointee = FN(GetPointeeType); api.GetScope = FN(GetScopeFromType);
    api.GetMethods = FN(GetClassMethods); api.GetName = FN(GetName); api.IsPublic = FN(IsPublicMethod); api.NumBases = FN(GetNumBases); api.Base = FN(GetBaseClass);
    api.GetFields = FN(GetDatamembers); api.IsPublicVar = FN(IsPublicVariable);
#ifdef __APPLE__
    api.Complete = &CppImpl::CodeComplete;
#else
    api.Complete = (decltype(api.Complete))dlsym(RTLD_NEXT, "_ZN7CppImpl12CodeCompleteERSt6vectorINSt7__cxx1112basic_stringIcSt11char_traitsIcESaIcEEESaIS6_EEPKcjj");
#endif
}
