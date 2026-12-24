// xcpp_msvc_shim: makes the xeus-cpp (clang-repl) JIT usable with the MSVC runtime.
//  1. Exports runtime symbols that exist only in static import libs (see shim.def).
//  2. The JIT resolves symbols by walking the process's DLL list in load order, so it finds
//     free/_CxxThrowException/... in the legacy msvcrt.dll first, which corrupts the heap.
//     We reorder the list clangCppInterOp.dll sees so the modern runtime is searched first.
// Affects only the kernel process that loads it.
#include <winsock2.h>
#include <windows.h>
#include <psapi.h>
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <iostream>
#include <iterator>
#include <locale>
#include <map>
#include <vector>
#include <new>
#include <stdexcept>
#include <string>
#include <vector>
#include <typeinfo>
#include <type_traits>
#include <io.h>
#include <process.h>
#include <climits>
#include <cstdarg>
#include <string_view>
#include <malloc.h>

static HMODULE g_self;

static BOOL WINAPI ordered_modules(HANDLE proc, HMODULE* mods, DWORD cb, LPDWORD needed, DWORD flags) {
    BOOL ok = K32EnumProcessModulesEx(proc, mods, cb, needed, flags);
    if (!ok || !mods || !needed) return ok;
    HMODULE* end = mods + std::min(cb, *needed) / sizeof(HMODULE);
    // LLVM searches this list from the back, so the highest priority goes last.
    HMODULE first[] = { g_self, GetModuleHandleW(L"vcruntime140.dll"), GetModuleHandleW(L"vcruntime140_1.dll"),
                        GetModuleHandleW(L"msvcp140.dll"), GetModuleHandleW(L"ucrtbase.dll") };
    for (auto it = std::rbegin(first); it != std::rend(first); ++it) {
        HMODULE* p = *it ? std::find(mods, end, *it) : end;
        if (p != end) std::rotate(p, p + 1, end);
    }
    return ok;
}

static bool patch_import(HMODULE mod, const char* name, void* repl, const char* dll = nullptr, WORD ordinal = 0) {
    if (!mod) return false;
    auto base = reinterpret_cast<BYTE*>(mod);
    auto nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + reinterpret_cast<IMAGE_DOS_HEADER*>(base)->e_lfanew);
    auto& dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (!dir.VirtualAddress) return false;
    for (auto d = reinterpret_cast<IMAGE_IMPORT_DESCRIPTOR*>(base + dir.VirtualAddress); d->Name; ++d) {
        if (!d->OriginalFirstThunk) continue;
        auto n = reinterpret_cast<IMAGE_THUNK_DATA*>(base + d->OriginalFirstThunk);
        auto a = reinterpret_cast<IMAGE_THUNK_DATA*>(base + d->FirstThunk);
        for (; n->u1.AddressOfData; ++n, ++a) {
            if (IMAGE_SNAP_BY_ORDINAL(n->u1.Ordinal)) {
                if (!ordinal || IMAGE_ORDINAL64(n->u1.Ordinal) != ordinal || _stricmp((char*)base + d->Name, dll)) continue;
            } else if (std::strcmp(reinterpret_cast<IMAGE_IMPORT_BY_NAME*>(base + n->u1.AddressOfData)->Name, name)) continue;
            DWORD old;
            if (!VirtualProtect(&a->u1.Function, sizeof(void*), PAGE_READWRITE, &old)) return false;
            a->u1.Function = reinterpret_cast<ULONGLONG>(repl);
            VirtualProtect(&a->u1.Function, sizeof(void*), old, &old);
            return true;
        }
    }
    return false;
}

// Forces the linker to pull in everything shim.def exports. Returns 1 if the reorder hook is active.
static int g_hooked, g_eh, g_cells;
extern "C" int xcpp_shim_status(int n) {
    try {
        if (n > 1000000) throw std::runtime_error("x");
        (void)std::use_facet<std::numpunct<char>>(std::locale());
        delete[] new int[n + 1];
    } catch (const std::exception& e) { return (int)typeid(e).hash_code(); }
    return g_hooked | g_eh << 1 | g_cells << 2;
}

// ---------------------------------------------------------------------------------------------
// C++ exceptions. LLVM's MSVC build does not register unwind tables for JIT'd code, so Windows
// cannot unwind through it. We patch SectionMemoryManager's vtable (located through RTTI) to learn
// each object's image base and .pdata, and hand those to RtlAddFunctionTable.
// ---------------------------------------------------------------------------------------------
struct StrRef { const char* p; size_t n; };
static SRWLOCK g_lock = SRWLOCK_INIT;
struct Obj { uintptr_t lo = ~0ull, hi = 0; std::vector<PRUNTIME_FUNCTION> tables; std::vector<std::pair<uint8_t*, size_t>> spare; };
static std::map<void*, Obj> g_objs;                 // memory manager -> address range of its sections
static std::map<uintptr_t, uintptr_t> g_ranges;     // image base -> end, for registered objects
using AllocCode = uint8_t* (*)(void*, uintptr_t, unsigned, unsigned, StrRef);
using AllocData = uint8_t* (*)(void*, uintptr_t, unsigned, unsigned, StrRef, bool);
using RegEH = void (*)(void*, uint8_t*, uint64_t, size_t);
static AllocCode o_code; static AllocData o_data; static RegEH o_reg; static void (*o_dereg)(void*);
static void note(void* mm, uint8_t* p, uintptr_t n) {
    if (!p) return;
    AcquireSRWLockExclusive(&g_lock);
    auto& o = g_objs[mm]; o.lo = std::min(o.lo, (uintptr_t)p); o.hi = std::max(o.hi, (uintptr_t)p + n);
    ReleaseSRWLockExclusive(&g_lock);
}
static uint8_t* h_code(void* mm, uintptr_t n, unsigned a, unsigned id, StrRef s) { auto p = o_code(mm, n, a, id, s); note(mm, p, n); return p; }
static uint8_t* h_data(void* mm, uintptr_t n, unsigned a, unsigned id, StrRef s, bool ro) {
    // RuntimeDyld appends the jump stub for the personality routine (__CxxFrameHandler3) to .xdata,
    // so that section has to be executable.
    bool xdata = s.n >= 6 && !memcmp(s.p, ".xdata", 6);
    if (xdata) {    // plus some room for repaired type descriptors, see fix_handlers
        n = (n + 15) & ~uintptr_t(15); uintptr_t extra = 1024 + 2 * n;
        auto p = o_code(mm, n + extra, a, id, s); note(mm, p, n + extra);
        if (p) { AcquireSRWLockExclusive(&g_lock); g_objs[mm].spare.push_back({ p + n, extra }); ReleaseSRWLockExclusive(&g_lock); }
        return p;
    }
    auto p = o_data(mm, n, a, id, s, ro); note(mm, p, n); return p; }
// RuntimeDyld resolves an image-relative reference to a symbol of ANOTHER object (= another cell) to a
// jump stub "jmp [rip+0]; .quad target". Fine for functions, wrong for data such as type descriptors,
// catchable types and RTTI. follow() sees through the stub.
static const uint8_t k_jmp[6] = { 0xff, 0x25, 0, 0, 0, 0 };
static bool is_stub(const uint8_t* p) { return !memcmp(p, k_jmp, 6); }
static uint8_t* follow(uintptr_t base, uint32_t rva) {
    auto p = (uint8_t*)(base + rva); return is_stub(p) ? *(uint8_t**)(p + 6) : p;
}
static size_t td_size(const uint8_t* td) { return (16 + strlen((const char*)td + 16) + 1 + 7) & ~size_t(7); }
static uintptr_t jit_base_locked(const void* p) {
    auto it = g_ranges.upper_bound((uintptr_t)p);
    return it != g_ranges.begin() && (uintptr_t)p < (--it)->second ? it->first : 0;
}
static uintptr_t jit_base(const void* p) { AcquireSRWLockShared(&g_lock); auto b = jit_base_locked(p); ReleaseSRWLockShared(&g_lock); return b; }
static uintptr_t image_base(const void* p) { if (auto b = jit_base(p)) return b; void* b = nullptr; RtlPcToFileHeader((void*)p, &b); return (uintptr_t)b; }

// Point catch clauses at copies of foreign type descriptors that are reachable with a 32-bit offset.
static void fix_handlers(Obj& o, PRUNTIME_FUNCTION f, size_t count) {
    const uintptr_t base = o.lo, len = o.hi - o.lo; std::map<uint8_t*, uint32_t> done;
    for (size_t i = 0; i < count; ++i) {
        if (f[i].UnwindData + 16 > len) continue;
        auto u = (uint8_t*)(base + f[i].UnwindData); int flags = u[0] >> 3;
        if (!(flags & 3) || (flags & 4)) continue;
        auto hd = (uint32_t*)(u + 4 + 2 * ((u[2] + 1) & ~1)); uint32_t fi = hd[1];
        if (fi + 40 > len || (fi & 3)) continue;
        auto info = (uint32_t*)(base + fi); if ((info[0] & 0x1fffffff) - 0x19930520u > 2) continue;
        for (uint32_t t = 0; t < info[3]; ++t) {
            auto tb = (uint32_t*)(base + info[4]) + 5 * t;
            for (uint32_t h = 0; h < tb[3]; ++h) {
                auto ht = (uint32_t*)(base + tb[4]) + 5 * h;
                // A descriptor at offset 0 of the object looks like "catch (...)", which has flag 0x40 instead.
                if (ht[0] & 0x40 || (ht[1] && !is_stub((uint8_t*)(base + ht[1])))) continue;
                auto td = follow(base, ht[1]); auto& r = done[td];
                if (!r) for (auto& sp : o.spare) { size_t n = td_size(td); if (sp.second < n) continue;
                    memcpy(sp.first, td, 16); strcpy((char*)sp.first + 16, (char*)td + 16);
                    r = (uint32_t)((uintptr_t)sp.first - base); sp.first += n; sp.second -= n; break; }
                if (r) ht[1] = r;
            }
        }
    }
}
// Self-contained copies of ThrowInfo / RTTI graphs with every offset relative to the copy itself.
struct Arena {
    uint8_t *b, *p, *e;
    explicit Arena(size_t n) { b = p = (uint8_t*)VirtualAlloc(nullptr, n, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE); e = b + n; if (!b) throw std::bad_alloc(); }
    uint8_t* get(size_t n) { n = (n + 7) & ~size_t(7); if (n > size_t(e - p)) throw std::bad_alloc(); auto r = p; p += n; return r; }
    uint32_t rva(void* q) { return (uint32_t)((uint8_t*)q - b); }
    uint32_t type(const uint8_t* td) { auto r = get(td_size(td)); memcpy(r, td, 16); strcpy((char*)r + 16, (const char*)td + 16); return rva(r); }
    uint32_t func(uintptr_t base, uint32_t f) { if (!f) return 0; auto t = follow(base, f); auto r = get(14); memcpy(r, k_jmp, 6); memcpy(r + 6, &t, 8); return rva(r); }
    void seal() { DWORD o; VirtualProtect(b, e - b, PAGE_EXECUTE_READ, &o); FlushInstructionCache(GetCurrentProcess(), b, e - b); }
};
static std::map<void*, std::pair<void*, uintptr_t>> g_throws;
static void normalize_throw(void*& info, uintptr_t& base) {
    AcquireSRWLockShared(&g_lock); auto it = g_throws.find(info); bool hit = it != g_throws.end(); std::pair<void*, uintptr_t> v; if (hit) v = it->second; ReleaseSRWLockShared(&g_lock);
    if (!hit) {
        Arena a(65536); a.get(16);
        auto ti = (uint32_t*)info; auto n = (uint32_t*)a.get(16); n[0] = ti[0]; n[1] = a.func(base, ti[1]); n[2] = a.func(base, ti[2]);
        auto cta = (uint32_t*)follow(base, ti[3]); auto cb = image_base(cta);
        auto nc = (uint32_t*)a.get(4 + 4 * cta[0]); nc[0] = cta[0]; n[3] = a.rva(nc);
        for (uint32_t i = 0; i < cta[0]; ++i) {
            auto ct = (uint32_t*)follow(cb, cta[1 + i]); auto tb = image_base(ct); auto t = (uint32_t*)a.get(28); memcpy(t, ct, 28);
            t[1] = a.type(follow(tb, ct[1])); t[6] = a.func(tb, ct[6]); nc[1 + i] = a.rva(t);
        }
        a.seal(); v = { n, (uintptr_t)a.b };
        AcquireSRWLockExclusive(&g_lock); g_throws[info] = v; ReleaseSRWLockExclusive(&g_lock);
    }
    info = v.first; base = v.second;
}
static uint32_t copy_hier(Arena& a, uint32_t* chd, std::map<uint32_t*, uint32_t>& seen) {
    if (auto it = seen.find(chd); it != seen.end()) return it->second;
    auto n = (uint32_t*)a.get(16); memcpy(n, chd, 16); seen[chd] = a.rva(n);
    auto cb = image_base(chd); auto bca = (uint32_t*)follow(cb, chd[3]); auto bb = image_base(bca);
    auto nb = (uint32_t*)a.get(4 * chd[2] + 4); n[3] = a.rva(nb);
    for (uint32_t i = 0; i < chd[2]; ++i) {
        auto bcd = (uint32_t*)follow(bb, bca[i]); auto db = image_base(bcd); auto d = (uint32_t*)a.get(28); memcpy(d, bcd, 28); nb[i] = a.rva(d);
        d[0] = a.type(follow(db, bcd[0])); if (bcd[5] & 0x40) d[6] = copy_hier(a, (uint32_t*)follow(db, bcd[6]), seen);
    }
    return a.rva(n);
}
static std::map<void*, void*> g_cols;
// Repairs the RTTI locator of a JIT'd polymorphic object in place (once per vtable).
static void fix_rtti(void* obj) {
    if (!obj) return; auto slot = *(uint32_t***)obj - 1; auto base = jit_base(slot); if (!base) return;
    auto col = *slot; auto cb = jit_base(col); if (!cb) return;     // already repaired: lives in an arena
    AcquireSRWLockShared(&g_lock); auto it = g_cols.find(col); void* v = it != g_cols.end() ? it->second : nullptr; ReleaseSRWLockShared(&g_lock);
    if (!v) {
        Arena a(65536); a.get(16); std::map<uint32_t*, uint32_t> seen;
        auto n = (uint32_t*)a.get(24); memcpy(n, col, 24); n[3] = a.type(follow(cb, col[3])); n[4] = copy_hier(a, (uint32_t*)follow(cb, col[4]), seen); n[5] = a.rva(n);
        a.seal(); DWORD o; VirtualProtect(a.b, 65536, PAGE_READWRITE, &o); v = n;    // type_info caches its name, keep writable
        AcquireSRWLockExclusive(&g_lock); g_cols[col] = v; ReleaseSRWLockExclusive(&g_lock);
    }
    DWORD o; if (VirtualProtect(slot, 8, PAGE_READWRITE, &o)) { *slot = (uint32_t*)v; VirtualProtect(slot, 8, o, &o); }
}
extern "C" void* __RTDynamicCast(void*, long, void*, void*, int) noexcept(false);
extern "C" void* __RTtypeid(void*) noexcept(false);
extern "C" void* __RTCastToVoid(void*) noexcept(false);
extern "C" void* xcpp_dyncast(void* p, long d, void* s, void* t, int r) { fix_rtti(p); return __RTDynamicCast(p, d, s, t, r); }
extern "C" void* xcpp_typeid(void* p) { fix_rtti(p); return __RTtypeid(p); }
extern "C" void* xcpp_casttovoid(void* p) { fix_rtti(p); return __RTCastToVoid(p); }

static void h_reg(void* mm, uint8_t* addr, uint64_t load, size_t size) {
    o_reg(mm, addr, load, size);
    AcquireSRWLockExclusive(&g_lock);
    auto& o = g_objs[mm];
    if (o.hi && RtlAddFunctionTable((PRUNTIME_FUNCTION)load, (DWORD)(size / sizeof(RUNTIME_FUNCTION)), o.lo)) {
        fix_handlers(o, (PRUNTIME_FUNCTION)load, size / sizeof(RUNTIME_FUNCTION));
        g_ranges[o.lo] = o.hi; o.tables.push_back((PRUNTIME_FUNCTION)load);
    }
    ReleaseSRWLockExclusive(&g_lock);
}
static void h_dereg(void* mm) {
    AcquireSRWLockExclusive(&g_lock);
    if (auto it = g_objs.find(mm); it != g_objs.end()) {
        for (auto t : it->second.tables) RtlDeleteFunctionTable(t);
        auto lo = (void*)it->second.lo, hi = (void*)it->second.hi;
        g_throws.erase(g_throws.lower_bound(lo), g_throws.lower_bound(hi)); g_cols.erase(g_cols.lower_bound(lo), g_cols.lower_bound(hi));
        g_ranges.erase(it->second.lo); g_objs.erase(it);
    }
    ReleaseSRWLockExclusive(&g_lock);
    o_dereg(mm);
}
static void** find_vtable(HMODULE m, const char* type) {
    auto b = (BYTE*)m; auto nt = (IMAGE_NT_HEADERS*)(b + ((IMAGE_DOS_HEADER*)b)->e_lfanew);
    auto s = IMAGE_FIRST_SECTION(nt); int n = nt->FileHeader.NumberOfSections; size_t len = strlen(type) + 1;
    auto scan = [&](auto f) -> BYTE* { for (int i = 0; i < n; ++i) { if (s[i].Characteristics & (IMAGE_SCN_MEM_EXECUTE|IMAGE_SCN_MEM_DISCARDABLE)) continue;
        BYTE* p = b + s[i].VirtualAddress; BYTE* e = p + s[i].Misc.VirtualSize - 64; for (; p < e; p += 8) if (f(p)) return p; } return nullptr; };
    BYTE* td = scan([&](BYTE* p) { return p[16] == '.' && !memcmp(p + 16, type, len); }); if (!td) return nullptr;
    DWORD tdr = (DWORD)(td - b); BYTE* col = nullptr;
    for (int i = 0; i < n && !col; ++i) { if (s[i].Characteristics & (IMAGE_SCN_MEM_EXECUTE|IMAGE_SCN_MEM_DISCARDABLE)) continue;
        for (BYTE* p = b + s[i].VirtualAddress, *e = p + s[i].Misc.VirtualSize - 64; p < e; p += 4) { auto d = (DWORD*)p;
            if (d[0] == 1 && d[1] == 0 && d[3] == tdr && d[5] == (DWORD)(p - b)) { col = p; break; } } }
    if (!col) return nullptr;
    BYTE* v = scan([&](BYTE* p) { return *(BYTE**)p == col; }); return v ? (void**)(v + 8) : nullptr;
}
static bool swap_slot(void** slot, void* repl, void** old) {
    DWORD o; if (!VirtualProtect(slot, 8, PAGE_READWRITE, &o)) return false;
    *old = *slot; *slot = repl; VirtualProtect(slot, 8, o, &o); return true;
}

static void install_eh(HMODULE m) {
    void** v = m ? find_vtable(m, ".?AVSectionMemoryManager@llvm@@") : nullptr; if (!v) return;
    g_eh = swap_slot(v + 1, (void*)&h_code, (void**)&o_code) && swap_slot(v + 2, (void*)&h_data, (void**)&o_data) && swap_slot(v + 7, (void*)&h_reg, (void**)&o_reg)
        && swap_slot(v + 8, (void*)&h_dereg, (void**)&o_dereg);
}
// JIT'd throw sites: vcruntime derives the image base from the module containing the ThrowInfo, and
// JIT memory is not a module, so supply the base ourselves.
extern "C" __declspec(noreturn) void xcpp_throw(void* obj, void* info) {
    uintptr_t base = 0;
    if (info) { base = image_base(info); if (jit_base(info)) normalize_throw(info, base); }
    ULONG_PTR a[4] = { 0x19930520, (ULONG_PTR)obj, (ULONG_PTR)info, base };
    RaiseException(0xE06D7363, EXCEPTION_NONCONTINUABLE, 4, a);
    __assume(0);
}

// ---------------------------------------------------------------------------------------------
// Cell execution: hook between xeus-cpp and Cpp::Process.
// ---------------------------------------------------------------------------------------------
using ProcessFn = int (*)(const char*); using BeginCap = void (*)(char); using EndCap = std::string (*)();
static ProcessFn o_process; static BeginCap o_begin; static EndCap o_end;
static const DWORD EXIT_CODE = 0xE0584350;      // raised by exit()/abort()/assert in user code
static thread_local char g_stop_msg[512];
static volatile bool g_running; static volatile unsigned g_run_no; static thread_local int g_guard;     // g_guard: this thread can be unwound by stop_cell
static DWORD g_main_tid; static HANDLE g_main_thread, g_int_event; static volatile bool g_interrupting;
[[noreturn]] static void stop_cell(int code) { ULONG_PTR a = (ULONG_PTR)code; RaiseException(EXIT_CODE, EXCEPTION_NONCONTINUABLE, 1, &a); __assume(0); }
extern "C" __declspec(noreturn) void xcpp_exit(int code) {
    if (!g_guard) ExitProcess(code);
    g_stop_msg[0] = 0; if (code) snprintf(g_stop_msg, sizeof g_stop_msg, "Program exited with code %d", code); stop_cell(code);
}
extern "C" __declspec(noreturn) void xcpp_abort() { if (!g_guard) ExitProcess(3); strcpy(g_stop_msg, "abort() was called"); stop_cell(3); }
extern "C" void xcpp_wassert(const wchar_t* m, const wchar_t*, unsigned line) { if (!g_guard) ExitProcess(3); snprintf(g_stop_msg, sizeof g_stop_msg, "Assertion failed: %ls (line %u)", m, line); stop_cell(3); }
extern "C" __declspec(noreturn) void xcpp_terminate() { if (!g_guard) ExitProcess(3); strcpy(g_stop_msg, "std::terminate() was called: an exception left a noexcept function, or a joinable std::thread was destroyed"); stop_cell(3); }
// delete/free check the block first: a double delete would otherwise corrupt the heap and kill the kernel.
static void checked_free(void* p) {
    if (!p) return; if (g_guard && !HeapValidate(GetProcessHeap(), 0, p)) { strcpy(g_stop_msg, "Invalid delete/free: this memory was already freed, or was not allocated with new/malloc"); stop_cell(3); } free(p);
}
extern "C" void xcpp_free(void* p) { checked_free(p); }
extern "C" void xcpp_free_sized(void* p, size_t) { checked_free(p); }
static thread_local bool g_in_compiler;
static int seh_filter(DWORD c, EXCEPTION_POINTERS* e, DWORD* code, int* ex) {
    HMODULE at = nullptr; GetModuleHandleExW(6, (LPCWSTR)e->ExceptionRecord->ExceptionAddress, &at); g_in_compiler = c != EXIT_CODE && at && at == GetModuleHandleW(L"clangCppInterOp.dll");
    *code = c; if (c == EXIT_CODE) { *ex = (int)e->ExceptionRecord->ExceptionInformation[0]; return 1; }
    if (c == EXCEPTION_SINGLE_STEP && g_interrupting && GetCurrentThreadId() == g_main_tid) return 1;
    switch (c) { case EXCEPTION_ACCESS_VIOLATION: case EXCEPTION_INT_DIVIDE_BY_ZERO: case EXCEPTION_STACK_OVERFLOW: case EXCEPTION_ILLEGAL_INSTRUCTION: case EXCEPTION_IN_PAGE_ERROR: case EXCEPTION_INT_OVERFLOW: return 1; }
    return 0;
}
static int guarded(const char* code, DWORD* seh, int* ex) {
    __try { return o_process(code); }
    __except (seh_filter(GetExceptionCode(), GetExceptionInformation(), seh, ex)) { if (*seh == EXCEPTION_STACK_OVERFLOW) _resetstkoflw(); return 0; }
}
static const char* seh_text(DWORD c) {
    if (g_in_compiler) return "The C++ compiler itself crashed on this cell (a clang bug). Try writing it differently, for example inside a function";
    return c == EXIT_CODE ? g_stop_msg : c == EXCEPTION_SINGLE_STEP ? "Interrupted" : c == EXCEPTION_ACCESS_VIOLATION ? "Segmentation fault: the program accessed invalid memory (null or dangling pointer, or index out of range)"
        : c == EXCEPTION_STACK_OVERFLOW ? "Stack overflow: probably infinite recursion" : c == EXCEPTION_INT_DIVIDE_BY_ZERO ? "Integer division by zero" : "The program crashed (illegal operation)";
}
static std::string describe_current() {
    try { throw; }
    catch (const std::exception& e) { std::string w = typeid(e).name(); if (w.rfind("class ", 0) == 0) w.erase(0, 6); else if (w.rfind("struct ", 0) == 0) w.erase(0, 7); return w + ": " + e.what(); }
    catch (const std::string& e) { return "std::string: " + e; } catch (const char* e) { return std::string("const char*: ") + e; }
    catch (int e) { return "int: " + std::to_string(e); } catch (...) { return "unknown type"; }
}
// Threads started by user code: an error ends the thread, not the kernel, and is reported with the cell.
static std::vector<std::string> g_thread_errors; static SRWLOCK g_te_lock = SRWLOCK_INIT;
static void thread_error(std::string s) { AcquireSRWLockExclusive(&g_te_lock); g_thread_errors.push_back("In a thread: " + s); ReleaseSRWLockExclusive(&g_te_lock); }
using ThreadFn = unsigned(__stdcall*)(void*);
struct ThreadArg { ThreadFn f; void* a; };
static unsigned thread_guarded(ThreadFn f, void* a, DWORD* seh, int* ex) { __try { return f(a); } __except (seh_filter(GetExceptionCode(), GetExceptionInformation(), seh, ex)) { if (*seh == EXCEPTION_STACK_OVERFLOW) _resetstkoflw(); return 0; } }
static unsigned __stdcall thread_main(void* p) {
    ThreadArg t = *(ThreadArg*)p; delete (ThreadArg*)p; DWORD seh = 0; int ex = 0; unsigned r = 0; ++g_guard;
    try { r = thread_guarded(t.f, t.a, &seh, &ex); if (seh) thread_error(seh_text(seh)); } catch (...) { thread_error("Uncaught exception of type " + describe_current()); }
    --g_guard; return r;
}
extern "C" uintptr_t xcpp_beginthreadex(void* sec, unsigned stack, ThreadFn f, void* a, unsigned flags, unsigned* id) {
    auto t = new ThreadArg{ f, a }; auto h = _beginthreadex(sec, stack, thread_main, t, flags, id); if (!h) delete t; return h;
}
// ---- Interrupt. Jupyter's interrupt_request reaches libzmq's I/O thread even while a cell is running;
// we notice it there and single-step the main thread once it is inside JIT'd code, which raises a
// structured exception at a well-defined instruction that unwinds the cell.
static DWORD WINAPI interrupt_thread(void*) {
    for (;;) {
        WaitForSingleObject(g_int_event, INFINITE);
        const unsigned no = g_run_no;       // never interrupt the cell after this one
        for (int i = 0; g_running && g_run_no == no && i < 20000; ++i) {
            bool hit = false; CONTEXT c{}; c.ContextFlags = CONTEXT_CONTROL;
            AcquireSRWLockShared(&g_lock);          // so the suspended thread cannot be holding it exclusively
            if (SuspendThread(g_main_thread) != (DWORD)-1) {
                if (GetThreadContext(g_main_thread, &c) && jit_base_locked((void*)c.Rip)) { g_interrupting = true; c.EFlags |= 0x100; hit = SetThreadContext(g_main_thread, &c); }
                ResumeThread(g_main_thread);
            }
            ReleaseSRWLockShared(&g_lock);
            if (hit) { for (int k = 0; k < 100 && g_running && g_run_no == no; ++k) Sleep(5); continue; }     // still running: try again
            if (i > 200) Sleep(1); else SwitchToThread();
        }
        g_interrupting = false; ResetEvent(g_int_event);
    }
}
static int(WSAAPI* o_recv)(SOCKET, char*, int, int);
static int WSAAPI h_recv(SOCKET s, char* b, int n, int f) {
    int r = o_recv(s, b, n, f);
    if (r > 0 && g_running) { std::string_view v(b, r); for (size_t p = 0; (p = v.find("\"msg_type\"", p)) != v.npos; ++p) { auto q = v.find_first_not_of(" :", p + 10); if (q != v.npos && v.substr(q, 19) == "\"interrupt_request\"") { SetEvent(g_int_event); break; } } }
    return r;
}
extern "C" void xcpp_sleep_for(unsigned long ms) { // std::this_thread::sleep_for
    if (GetCurrentThreadId() != g_main_tid || !g_guard) { Sleep(ms); return; }
    if (WaitForSingleObject(g_int_event, ms) == WAIT_OBJECT_0) { strcpy(g_stop_msg, "Interrupted"); stop_cell(1); }
}
// ---- C stdio goes through the notebook's streams, so it interleaves correctly with cout and works with input boxes.
extern "C" int __stdio_common_vsprintf(unsigned __int64, char*, size_t, const char*, _locale_t, va_list);
extern "C" int __stdio_common_vfprintf(unsigned __int64, FILE*, const char*, _locale_t, va_list);
static std::ostream* console(FILE* f) { return !g_guard ? nullptr : f == stdout ? &std::cout : f == stderr ? &std::cerr : nullptr; }
extern "C" int xcpp_vfprintf(unsigned __int64 o, FILE* f, const char* fmt, _locale_t l, va_list a) {
    auto os = console(f); if (!os) return __stdio_common_vfprintf(o, f, fmt, l, a);
    va_list b; va_copy(b, a); int n = __stdio_common_vsprintf(o | 2, nullptr, 0, fmt, l, b); va_end(b); if (n < 0) return n;    // 2: C99 snprintf semantics
    std::string s(n + 1, 0); __stdio_common_vsprintf(o | 2, s.data(), s.size(), fmt, l, a); os->write(s.data(), n); return n;
}
extern "C" int xcpp_fputs(const char* s, FILE* f) { if (auto o = console(f)) { *o << s; return 0; } return fputs(s, f); }
extern "C" int xcpp_puts(const char* s) { if (auto o = console(stdout)) { *o << s << '\n'; return 0; } return puts(s); }
extern "C" int xcpp_fputc(int c, FILE* f) { if (auto o = console(f)) { o->put((char)c); return (unsigned char)c; } return fputc(c, f); }
extern "C" int xcpp_putchar(int c) { return xcpp_fputc(c, stdout); }
extern "C" size_t xcpp_fwrite(const void* p, size_t z, size_t n, FILE* f) { if (auto o = console(f)) { o->write((const char*)p, z * n); return n; } return fwrite(p, z, n, f); }
extern "C" int xcpp_fflush(FILE* f) { if (auto o = console(f)) { o->flush(); return 0; } return fflush(f); }
extern "C" void xcpp_perror(const char* m) { char b[256]; strerror_s(b, errno); if (m && *m) std::cerr << m << ": "; std::cerr << b << '\n'; }
static bool from_cin(FILE* f) { return g_guard && f == stdin; }
extern "C" int xcpp_fgetc(FILE* f) { return from_cin(f) ? std::cin.rdbuf()->sbumpc() : fgetc(f); }
extern "C" int xcpp_getchar() { return xcpp_fgetc(stdin); }
extern "C" int xcpp_ungetc(int c, FILE* f) { return from_cin(f) ? std::cin.rdbuf()->sputbackc((char)c) : ungetc(c, f); }
extern "C" char* xcpp_fgets(char* s, int n, FILE* f) {
    if (!from_cin(f)) return fgets(s, n, f); int i = 0; while (i < n - 1) { int c = std::cin.rdbuf()->sbumpc(); if (c == EOF) break; s[i++] = (char)c; if (c == '\n') break; } if (!i) return nullptr; s[i] = 0; return s;
}
extern "C" int __stdio_common_vfscanf(unsigned __int64, FILE*, const char*, _locale_t, va_list);
extern "C" int xcpp_vfscanf(unsigned __int64 o, FILE* f, const char* fmt, _locale_t l, va_list a) {
    if (!from_cin(f)) return __stdio_common_vfscanf(o, f, fmt, l, a);
    auto b = std::cin.rdbuf(); int done = 0, read = 0; const bool secure = o & 1;       // scanf_s passes buffer sizes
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
// Compiles and runs one piece of code; returns Process's result, compiler messages in `err`.
static int run(const std::string& code, std::string& err) {
    struct Cap { std::string& e; Cap(std::string& x) : e(x) { fflush(stderr); o_begin(2); } ~Cap() { fflush(stderr); e = o_end(); } };
    struct Run { Run() { ResetEvent(g_int_event); ++g_guard; ++g_run_no; g_running = true; } ~Run() { g_running = false; --g_guard; } };
    DWORD seh = 0; int ex = 0, rc = 0; std::string what; bool threw = true; std::clog.rdbuf(std::cerr.rdbuf());
    { Cap c(err); Run r; g_stop_msg[0] = 0;
      try { rc = guarded(code.c_str(), &seh, &ex); threw = false; } catch (...) { what = describe_current(); } }
    std::cout.flush(); std::cerr.flush(); fflush(stdout);
    std::vector<std::string> te; AcquireSRWLockExclusive(&g_te_lock); te.swap(g_thread_errors); ReleaseSRWLockExclusive(&g_te_lock);
    if (threw) throw std::runtime_error("Uncaught exception of type " + what);
    if (seh && (seh != EXIT_CODE || g_stop_msg[0])) throw std::runtime_error(seh_text(seh));
    if (!te.empty()) throw std::runtime_error(te[0]);
    if (seh) return 0;
    return rc;
}
extern "C" char* __unDName(char*, const char*, int, void* (*)(size_t), void (*)(void*), unsigned short);
static std::string pretty(const std::string& m) { char b[1024]; return __unDName(b, m.c_str(), sizeof b, malloc, free, 0x0880 | 0x0002 | 0x0004 | 0x0080 | 0x0100) ? b : m; }
#include "common.hpp"
static void install_cells(HMODULE self) {
    HMODULE ci = GetModuleHandleW(L"clangCppInterOp.dll"); char path[MAX_PATH]; GetModuleFileNameA(self, path, MAX_PATH); helper_dir() = path; helper_dir().erase(helper_dir().find_last_of("\\/") + 1); for (auto& c : helper_dir()) if (c == '\\') c = '/';
    o_process = (ProcessFn)GetProcAddress(ci, "?Process@CppImpl@@YAHPEBD@Z"); o_begin = (BeginCap)GetProcAddress(ci, "?BeginStdStreamCapture@CppImpl@@YAXW4CaptureStreamKind@1@@Z");
    o_end = (EndCap)GetProcAddress(ci, "?EndStdStreamCapture@CppImpl@@YA?AV?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@XZ");
    g_main_tid = GetCurrentThreadId(); DuplicateHandle(GetCurrentProcess(), GetCurrentThread(), GetCurrentProcess(), &g_main_thread, 0, FALSE, DUPLICATE_SAME_ACCESS);
    g_int_event = CreateEventW(nullptr, TRUE, FALSE, nullptr); CloseHandle(CreateThread(nullptr, 0, interrupt_thread, nullptr, 0, nullptr));
    o_recv = (decltype(o_recv))GetProcAddress(GetModuleHandleW(L"ws2_32.dll"), "recv"); HMODULE zmods[1024]; DWORD need = 0; K32EnumProcessModulesEx(GetCurrentProcess(), zmods, sizeof zmods, &need, LIST_MODULES_ALL);
    if (o_recv) for (DWORD i = 0; i < std::min<DWORD>(need / sizeof(HMODULE), 1024); ++i) { char nm[MAX_PATH]; if (GetModuleFileNameA(zmods[i], nm, MAX_PATH) && strstr(strrchr(nm, '\\'), "zmq") && !strstr(nm, "xeus")) patch_import(zmods[i], "recv", (void*)&h_recv, "ws2_32.dll", 16); }
    auto get = [&](auto& f, const char* sym) { f = (std::remove_reference_t<decltype(f)>)GetProcAddress(ci, sym); };
    get(api.GetNamed, "?GetNamed@CppImpl@@YAPEAXAEBV?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@PEAX@Z"); get(api.GetRet, "?GetFunctionReturnType@CppImpl@@YAPEAXPEAX@Z");
    get(api.GetPointee, "?GetPointeeType@CppImpl@@YAPEAXPEAX@Z"); get(api.GetScope, "?GetScopeFromType@CppImpl@@YAPEAXPEAX@Z"); get(api.GetMethods, "?GetClassMethods@CppImpl@@YAXPEAXAEAV?$vector@PEAXV?$allocator@PEAX@std@@@std@@@Z");
    get(api.GetName, "?GetName@CppImpl@@YA?AV?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@PEAX@Z"); get(api.IsPublic, "?IsPublicMethod@CppImpl@@YA_NPEAX@Z"); get(api.NumBases, "?GetNumBases@CppImpl@@YA_KPEAX@Z");
    get(api.Base, "?GetBaseClass@CppImpl@@YAPEAXPEAX_K@Z"); get(api.GetFields, "?GetDatamembers@CppImpl@@YAXPEAXAEAV?$vector@PEAXV?$allocator@PEAX@std@@@std@@@Z"); get(api.IsPublicVar, "?IsPublicVariable@CppImpl@@YA_NPEAX@Z");
    static const char* cc = "?CodeComplete@CppImpl@@YAXAEAV?$vector@V?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@V?$allocator@V?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@@2@@std@@PEBDII@Z";
    if ((api.Complete = (decltype(api.Complete))GetProcAddress(ci, cc))) patch_import(GetModuleHandleW(L"libxeus-cpp.dll"), cc, (void*)&complete_cell);
    if (o_process && o_begin && o_end) g_cells = patch_import(GetModuleHandleW(L"libxeus-cpp.dll"), "?Process@CppImpl@@YAHPEBD@Z", (void*)&process_cell);
}
// std::format's compile-time parser is a consteval function that clang-repl references at run time but
// never emits. It only validates; std::vformat checks the format again. Return the position of the '}'.
template <class C> static const C** skip_spec(const C** ret, const C** ctx) {
    auto p = ctx[0]; int d = 0; for (; p != ctx[1]; ++p) { if (*p == '{') ++d; else if (*p == '}' && d-- == 0) break; } *ret = p; return ret;
}
// A call to a declared but undefined function must not fail to link: that would also invalidate every
// library template first used in that cell. Link it to a thunk that reports the problem when called.
static void undefined_called(const char* name) { throw std::logic_error("undefined function called: " + pretty(name)); }
static FARPROC undefined_thunk(const char* name) {
    static std::map<std::string, uint8_t*> made; static uint8_t *p, *e; auto& t = made[name]; if (t) return (FARPROC)t;
    if (e - p < 32) { p = (uint8_t*)VirtualAlloc(nullptr, 65536, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE); e = p + 65536; }
    if (!p) return nullptr; DWORD o; VirtualProtect(p, 32, PAGE_READWRITE, &o);
    t = p; auto n = made.find(name)->first.c_str(); auto h = (void*)&undefined_called;
    p[0] = 0x48; p[1] = 0xb9; memcpy(p + 2, &n, 8); memcpy(p + 10, k_jmp, 6); memcpy(p + 16, &h, 8); p += 32;      // mov rcx, name; jmp handler
    VirtualProtect(t, 32, PAGE_EXECUTE_READ, &o); return (FARPROC)t;
}
static FARPROC WINAPI h_getproc(HMODULE m, LPCSTR name) {
    if ((uintptr_t)name <= 0xffff) return GetProcAddress(m, name);
    if (!strncmp(name, "??$_Compile_time_parse_format_specs@", 35)) return strstr(name, "char_traits@_W@") ? (FARPROC)&skip_spec<wchar_t> : (FARPROC)&skip_spec<char>;
    auto r = GetProcAddress(m, name);
    if (!r && g_running && name[0] == '?' && (name[1] != '?' || name[2] == '$') && m == GetModuleHandleW(nullptr) && pretty(name).find('(') != std::string::npos) {
        HMODULE mods[1024]; DWORD need = 0; K32EnumProcessModulesEx(GetCurrentProcess(), mods, sizeof mods, &need, LIST_MODULES_ALL);
        for (DWORD i = 0; i < std::min<DWORD>(need / sizeof(HMODULE), 1024); ++i) if (GetProcAddress(mods[i], name)) return nullptr;     // found later in the search
        r = undefined_thunk(name);
    }
    return r;
}
// Thread-local variables: the JIT uses emulated TLS, which MSVC's runtime does not provide.
struct EmuTls { size_t size, align; void* index; void* init; };
extern "C" void* xcpp_emutls(EmuTls* c) {
    thread_local std::map<EmuTls*, void*> vars; auto& p = vars[c];
    if (!p) { p = _aligned_malloc(c->size, std::max<size_t>(c->align, 16)); if (!p) throw std::bad_alloc(); if (c->init) memcpy(p, c->init, c->size); else memset(p, 0, c->size); } return p;
}

BOOL WINAPI DllMain(HINSTANCE self, DWORD why, LPVOID) {
    if (why == DLL_PROCESS_ATTACH) {
        g_self = self;
        g_hooked = patch_import(GetModuleHandleW(L"clangCppInterOp.dll"), "K32EnumProcessModulesEx", (void*)&ordered_modules);
        install_eh(GetModuleHandleW(L"clangCppInterOp.dll"));
        patch_import(GetModuleHandleW(L"clangCppInterOp.dll"), "GetProcAddress", (void*)&h_getproc);
        install_cells(self);
    }
    return TRUE;
}
