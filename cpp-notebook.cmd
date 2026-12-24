:<<"::CMDLITERAL"
@echo off
rem  One file for Windows, macOS and Linux.
rem    Windows:      double-click it, or run   cpp-notebook.cmd
rem    macOS/Linux:  sh cpp-notebook.cmd
rem    Remove it:    add the word   uninstall
setlocal
if not defined CPP_NOTEBOOK_DIR set "CPP_NOTEBOOK_DIR=C:\cpp-notebook"
set "D=%CPP_NOTEBOOK_DIR%"
set "MAMBA_ROOT_PREFIX=%D%\mamba"
set "PY=import sys;s=open(sys.argv[1],encoding='utf-8').read().replace(chr(13),'');exec(compile(s.split(chr(10)+'#==INSTALLER=='+chr(10))[1].split(chr(10)+'#==FILE ')[0],'installer','exec'))"
if /i "%~1"=="uninstall" (
  if not exist "%D%\.cpp-notebook" echo Nothing to remove in %D% & exit /b 1
  if exist "%D%\env\python.exe" "%D%\env\python.exe" -c "%PY%" "%~f0" "%D%" uninstall
  rmdir /s /q "%D%"
  echo Removed. & exit /b 0
)
set "VC="
set "VW=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
for /f "usebackq delims=" %%i in (`call "%VW%" -latest -prerelease -products * -find VC\Auxiliary\Build\vcvars64.bat 2^>nul`) do set "VC=%%i"
if not defined VC (
  echo The Microsoft C++ compiler is missing. Install it with this command, then run this file again:
  echo.
  echo   winget install Microsoft.VisualStudio.2022.BuildTools --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
  echo.
  if "%~1"=="" pause
  exit /b 1
)
if exist "%D%" if not exist "%D%\.cpp-notebook" echo The folder %D% already exists and is not from this installer. Set CPP_NOTEBOOK_DIR to another folder. & exit /b 1
if not exist "%D%" mkdir "%D%" || exit /b 1
echo cpp-notebook> "%D%\.cpp-notebook"
echo [1/4] Downloading the package manager...
if not exist "%D%\micromamba.exe" curl.exe -fsSL --connect-timeout 20 --speed-limit 1000 --speed-time 30 --retry 5 -o "%D%\micromamba.part" https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-win-64.exe || (echo The download failed. Check your internet connection and run this file again. & exit /b 1)
if not exist "%D%\micromamba.exe" ren "%D%\micromamba.part" micromamba.exe || exit /b 1
echo [2/4] Installing xeus-cpp and JupyterLab in %D% (a few minutes)...
if not exist "%D%\env-complete" if exist "%D%\env" rmdir /s /q "%D%\env"
if not exist "%D%\env-complete" "%D%\micromamba.exe" create -y -q --no-rc -p "%D%\env" -c conda-forge --override-channels python=3.13 xeus-cpp=0.10.0 cppinterop=1.9.0 xeus=6.0.6 xeus-zmq=4.0.2 jupyterlab nbclient || exit /b 1
echo ok> "%D%\env-complete"
"%D%\env\python.exe" -c "%PY%" "%~f0" "%D%" install
set "RC=%ERRORLEVEL%"
if "%~1"=="" pause
exit /b %RC%
::CMDLITERAL
# ---- macOS and Linux
set -eu
D="${CPP_NOTEBOOK_DIR:-$HOME/.cpp-notebook}"; SELF="$0"
PY='import sys;s=open(sys.argv[1],encoding="utf-8").read().replace(chr(13),"");exec(compile(s.split(chr(10)+"#==INSTALLER=="+chr(10))[1].split(chr(10)+"#==FILE ")[0],"installer","exec"))'
fail() { printf '\n%s\n' "$1" >&2; exit 1; }
if [ "${1:-}" = uninstall ]; then
  [ -f "$D/.cpp-notebook" ] || fail "Nothing to remove in $D"
  [ -x "$D/env/bin/python" ] && "$D/env/bin/python" -c "$PY" "$SELF" "$D" uninstall
  rm -rf "$D"; echo "Removed."; exit 0
fi
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) P=osx-arm64;; Darwin-x86_64) P=osx-64;; Linux-x86_64) P=linux-64;; Linux-aarch64|Linux-arm64) P=linux-aarch64;;
  *) fail "This computer ($(uname -s) $(uname -m)) is not supported.";;
esac
if [ "$(uname -s)" = Darwin ]; then
  xcode-select -p >/dev/null 2>&1 || fail "The C++ compiler is missing. Run:   xcode-select --install   then run this file again."
elif ! printf '#include <iostream>\nint main(){}\n' | c++ -std=c++20 -x c++ -fsyntax-only - 2>/dev/null; then
  fail "A C++20 compiler is missing. Install it, then run this file again:
  Ubuntu/Debian:  sudo apt install g++
  Fedora/RHEL:    sudo dnf install gcc-c++
  Arch:           sudo pacman -S gcc"
fi
[ ! -e "$D" ] || [ -f "$D/.cpp-notebook" ] || fail "The folder $D already exists and is not from this installer. Set CPP_NOTEBOOK_DIR to another folder."
mkdir -p "$D"; echo cpp-notebook > "$D/.cpp-notebook"; export MAMBA_ROOT_PREFIX="$D/mamba"
echo "[1/4] Downloading the package manager..."
if [ ! -x "$D/micromamba" ]; then
  U="https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-$P"
  if command -v curl >/dev/null; then curl -fsSL --connect-timeout 20 --speed-limit 1000 --speed-time 30 --retry 5 -o "$D/micromamba.part" "$U"; else wget -q --timeout=30 --tries=5 -O "$D/micromamba.part" "$U"; fi || fail "The download failed. Check your internet connection and run this file again."
  chmod +x "$D/micromamba.part"; mv "$D/micromamba.part" "$D/micromamba"
fi
echo "[2/4] Installing xeus-cpp and JupyterLab in $D (a few minutes)..."
if [ ! -f "$D/env-complete" ]; then
  rm -rf "$D/env"
  "$D/micromamba" create -y -q --no-rc -p "$D/env" -c conda-forge --override-channels python=3.13 xeus-cpp=0.10.0 cppinterop=1.9.0 xeus=6.0.6 xeus-zmq=4.0.2 jupyterlab nbclient
  echo ok > "$D/env-complete"
fi
rc=0; "$D/env/bin/python" -c "$PY" "$SELF" "$D" install || rc=$?
exit $rc
#==INSTALLER==
# Runs inside the freshly created environment. argv: this file, install folder, action
import json, os, platform, re, shutil, subprocess, sys, sysconfig
SELF, ROOT, ACTION = sys.argv[1], os.path.abspath(sys.argv[2]), (sys.argv[3:] or ['install'])[0]
WIN, MAC = os.name == 'nt', sys.platform == 'darwin'
KERNEL, TITLE = 'cpp-notebook', 'C++20 (cpp-notebook)'
ENV = os.path.join(ROOT, 'env'); SHARE = os.path.join(ROOT, 'helper'); fwd = lambda p: p.replace('\\', '/')
from jupyter_core.paths import jupyter_data_dir
SPEC = os.path.join(jupyter_data_dir(), 'kernels', KERNEL)
def say(t): print(t, flush=True)

def unpack():
    os.makedirs(os.path.join(SHARE, 'include', 'bits'), exist_ok=True)
    text = open(SELF, encoding='utf-8').read().replace('\r\n', '\n')
    for part in text.split('\n#==FILE ')[1:]:
        name, body = part.split('==\n', 1)
        with open(os.path.join(SHARE, *name.split('/')), 'w', encoding='utf-8', newline='\n') as f: f.write(body + '\n')

def find_vcvars():
    vs = os.path.join(os.environ.get('ProgramFiles(x86)', r'C:\Program Files (x86)'), 'Microsoft Visual Studio', 'Installer', 'vswhere.exe')
    out = subprocess.run([vs, '-latest', '-prerelease', '-products', '*', '-find', r'VC\Auxiliary\Build\vcvars64.bat'], capture_output=True, text=True).stdout.split('\n')
    return next(x.strip() for x in out if x.strip())

def build_windows():
    # Some runtime functions exist only in static libraries; export every such function this compiler version has.
    bat = os.path.join(SHARE, 'build.bat')
    def script(*lines):
        with open(bat, 'w', encoding='mbcs') as f: f.write('\r\n'.join(['@echo off', '@cd /d "%~dp0"', '@set "PATH=%PATH%;%ProgramFiles(x86)%\\Microsoft Visual Studio\\Installer"', '@call "%s" >nul 2>nul' % find_vcvars(), *lines]) + '\r\n')
        return subprocess.run(['cmd', '/d', '/c', bat], cwd=SHARE, capture_output=True, text=True, errors='replace')
    script(r'dumpbin /nologo /symbols "%VCToolsInstallDir%lib\x64\msvcprt.lib" > msvcprt.sym', r'dumpbin /nologo /symbols "%VCToolsInstallDir%lib\x64\msvcrt.lib" > msvcrt.sym')
    def symbols(lib):
        d = {}
        for x in open(os.path.join(SHARE, lib + '.sym'), errors='replace'):
            m = re.match(r'\w+ \w+ (SECT\w+)\s+(\S+)\s+(\(\))?\s*(External|WeakExternal)\s+\| (\S+)', x)
            if m: d[m[5]] = bool(m[3])
        return d
    lines = open(os.path.join(SHARE, 'shim_windows.def')).read().split('\n'); have = {x.strip().split('=')[0] for x in lines}
    for k, f in symbols('msvcprt').items():
        if k not in have and (re.match(r'__std_|_Smtx_|_Cnd_timedwait|_Stl_GetTemp', k) or (k[0] == '?' and '@std@@' in k and not k.startswith('??_C'))): lines.append('  ' + k + ('' if f else ' DATA')); have.add(k)
    for k, f in symbols('msvcrt').items():
        if k not in have and (re.match(r'\?\?(2|3|_U|_V|_L|_M|_N|__C|__D)@', k) or k in ('??_7type_info@@6B@', '?nothrow@std@@3Unothrow_t@1@B', '?__type_info_root_node@@3U__type_info_node@@A') or k.startswith('_Init_thread_')): lines.append('  ' + k + ('' if f else ' DATA')); have.add(k)
    with open(os.path.join(SHARE, 'all.def'), 'w', newline='\n') as f: f.write('\n'.join(x for x in lines if x.strip()) + '\n')
    n = 1
    while True:     # a running kernel locks its copy
        dll = 'helper%d.dll' % n
        try:
            if os.path.exists(os.path.join(SHARE, dll)): os.remove(os.path.join(SHARE, dll))
            break
        except OSError: n += 1
    r = script('cl /nologo /LD /MD /EHsc /O2 /std:c++20 /wd4297 /D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH /DNOMINMAX /D_CRT_SECURE_NO_WARNINGS shim_windows.cpp /Fe:%s /link /DEF:all.def' % dll)
    for f in os.listdir(SHARE):
        if f.endswith(('.obj', '.lib', '.exp', '.sym')): os.remove(os.path.join(SHARE, f))
    p = os.path.join(SHARE, dll)
    if not os.path.exists(p): raise RuntimeError('compiling the helper failed:\n' + r.stdout[-3000:] + r.stderr[-1000:])
    return p

def build_unix():
    lib = os.path.join(ENV, 'lib'); out = os.path.join(SHARE, 'helper.dylib' if MAC else 'helper.so'); src = os.path.join(SHARE, 'shim_unix.cpp')
    if MAC: cmd = ['/usr/bin/c++', '-std=c++20', '-O2', '-dynamiclib', '-fvisibility=hidden', '-D_LIBCPP_DISABLE_AVAILABILITY', '-w', src, '-o', out, '-nostdlib++', os.path.join(lib, 'libc++.1.dylib'), os.path.join(lib, 'libclangCppInterOp.dylib'), '-Wl,-rpath,' + lib]
    else: cmd = ['c++', '-std=c++20', '-O2', '-shared', '-fPIC', '-fvisibility=hidden', '-U_FORTIFY_SOURCE', '-w', src, '-o', out, os.path.join(lib, 'libclangCppInterOp.so'), '-Wl,-rpath,' + lib, '-Wl,--disable-new-dtags', '-ldl', '-lpthread']
    env = {k: v for k, v in os.environ.items() if not k.startswith(('CONDA', 'DYLD_', 'LD_'))}
    r = subprocess.run(cmd, capture_output=True, text=True, env=env)
    if r.returncode: raise RuntimeError('compiling the helper failed:\n' + (r.stdout + r.stderr)[-4000:])
    return out

def write_kernel(helper):
    pre = os.path.join(ENV, 'Library') if WIN else ENV
    argv = [fwd(os.path.join(pre, 'bin', 'xcpp')), '-f', '{connection_file}', '-resource-dir', fwd(os.path.join(pre, 'lib', 'clang', '21')), '-I', fwd(os.path.join(pre, 'include')), '-std=c++20', '-D_LIBCPP_DISABLE_AVAILABILITY']
    if WIN: argv.append('-D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH')      # a newer Visual Studio than this clang expects
    if platform.machine() == 'aarch64': argv.append('-mno-outline-atomics')
    spec = {'display_name': TITLE, 'language': 'cpp', 'metadata': {'debugger': False}}
    if helper:
        text = open(os.path.join(SHARE, 'prelude.hpp')).read()
        if WIN:
            libs = ', '.join('LoadLibraryA("%s")' % x for x in (fwd(helper), 'msvcp140_1.dll', 'msvcp140_2.dll', 'msvcp140_atomic_wait.dll'))
            text = text.replace('//@LOAD@', 'extern "C" __declspec(dllimport) void* __stdcall LoadLibraryA(const char*);\nnamespace __xcpp { inline void* libs[] = { %s }; }' % libs)
            argv.append('-fno-threadsafe-statics'); spec['interrupt_mode'] = 'message'
        else: spec['env'] = {'DYLD_INSERT_LIBRARIES' if MAC else 'LD_PRELOAD': helper}
        with open(os.path.join(SHARE, 'start.hpp'), 'w', newline='\n') as f: f.write(text)
        if WIN or MAC: argv += ['-I', fwd(os.path.join(SHARE, 'include'))]
        argv += ['-include', fwd(os.path.join(SHARE, 'start.hpp'))]
    spec['argv'] = argv; os.makedirs(SPEC, exist_ok=True)
    with open(os.path.join(SPEC, 'kernel.json'), 'w') as f: json.dump(spec, f, indent=2)

def self_test(helper):
    import nbclient, nbformat; v = nbformat.v4
    main = '#include <iostream>\n#include <stdexcept>\nusing namespace std;\nint main() { cout << "hello" << endl; return 0; }'
    cells = [(main, 'hello\n'), (main, 'hello\n'), ('try { throw runtime_error("boom"); } catch (const exception& e) { cout << e.what(); }', 'boom'), ('6*7', '42\n')] if helper else [('#include <iostream>', ''), ('std::cout << 42;', '42')]
    nb = v.new_notebook(cells=[v.new_code_cell(c) for c, _ in cells]); log = os.path.join(ROOT, 'log.txt'); os.environ['CPP_NOTEBOOK_LOG'] = log
    if os.path.exists(log): os.remove(log)
    details = lambda: '\n' + open(log, errors='replace').read()[-3000:] if os.path.exists(log) else ''
    try: nbclient.NotebookClient(nb, timeout=60, startup_timeout=90, kernel_name=KERNEL).execute(stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception as e: return '%s: %s' % (type(e).__name__, str(e)[-1500:]) + details()
    for c, (_, want) in zip(nb.cells, cells):
        got = ''.join(o.get('text', '') for o in c.outputs)
        if got != want: return 'expected %r but got %r' % (want, got) + details()
    return None

def main():
    if ACTION == 'uninstall': shutil.rmtree(SPEC, ignore_errors=True); return 0
    # Keep a later "conda update" from replacing the versions the helper was made for.
    with open(os.path.join(ENV, 'conda-meta', 'pinned'), 'w') as f: f.write('xeus-cpp ==0.10.0\ncppinterop ==1.9.0\nxeus ==6.0.6\nxeus-zmq ==4.0.2\n')
    say('[3/4] Building the notebook helper...'); unpack(); problem = None
    try: write_kernel(build_windows() if WIN else build_unix())
    except Exception as e: problem = str(e)
    say('[4/4] Testing the kernel...'); problem = problem or self_test(True)
    if problem:
        say('\nThe notebook helper does not work on this computer:\n' + problem); write_kernel(None); basic = self_test(False)
        if basic: say('\nThe basic C++ kernel does not work either:\n' + basic); return 1
        say('\nInstalled the basic C++ kernel instead. Code runs, but you must call main() yourself, and re-running a cell or a crash needs a kernel restart.\nPlease report the message above.'); return 2
    say('\nDone. "%s" is installed and passed its test.\n\n  VS Code:    open or create a file ending in .ipynb, then Select Kernel > Jupyter Kernel > %s' % (TITLE, TITLE))
    say('  JupyterLab: ' + ('"%s" -m jupyterlab' % os.path.join(ENV, 'python.exe') if WIN else '"%s" lab' % os.path.join(ENV, 'bin', 'jupyter'))); return 0
sys.exit(main())
#==FILE cells.hpp==
// Notebook semantics on top of clang-repl. Rewrites each cell before it is compiled:
//  * a cell that defines main() also runs it;
//  * re-running a cell works: unchanged functions/types are kept, variables are re-initialised in
//    place, changed definitions go into a new nested namespace that shadows the old ones;
//  * a trailing expression without ';' is displayed.
// If the text cannot be understood it is passed to the compiler untouched.
#pragma once
#include <algorithm>
#include <cstring>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <vector>
namespace cells {
using std::string; using std::vector;
struct Tok { char k; string s; size_t b, e; };       // k: i ident, n number, s string/char, p punctuation
enum Kind { Directive, Var, Const, Func, Type, Other, Std, Stmt, Raw, Cond };
struct Chunk { Kind kind = Raw; string text; int line = 1, col = 0; vector<Tok> t; vector<string> names, extra; std::set<string> locals; int name_tok = -1; bool semi = false, bind = false, control = false; };

inline bool idc(char c) { return isalnum((unsigned char)c) || c == '_' || (c & 0x80); }
inline string g_why;      // why split() rejected a cell
inline bool fail(const string& c, size_t at, const string& m) { size_t ln = 1 + std::count(c.begin(), c.begin() + std::min(at, c.size()), '\n'), b = at ? c.rfind('\n', at - 1) : string::npos; b = b == string::npos ? 0 : b + 1; g_why = "cell:" + std::to_string(ln) + ":" + std::to_string(at - b + 1) + ": error: " + m + "\n    " + c.substr(b, c.find('\n', at) - b) + "\n    " + string(at - b, ' ') + "^\n"; return false; }
inline bool lex(const string& c, vector<Tok>& out, vector<std::pair<size_t, size_t>>& dirs) {
    size_t i = 0, n = c.size(); bool bol = true;
    while (i < n) {
        char ch = c[i];
        if (ch == '\n') { bol = true; ++i; continue; }
        if (isspace((unsigned char)ch)) { ++i; continue; }
        if (c.compare(i, 2, "//") == 0) { while (i < n && c[i] != '\n') ++i; continue; }
        if (c.compare(i, 2, "/*") == 0) { auto e = c.find("*/", i + 2); if (e == string::npos) return fail(c, i, "this /* comment is never closed"); i = e + 2; continue; }
        if (ch == '#' && bol) { size_t b = i; while (i < n && c[i] != '\n') { if (c[i] == '\\' && i + 1 < n) ++i; if (c[i] == '\r' && i + 1 < n && c[i + 1] == '\n' && c[i - 1] == '\\') ++i; ++i; } dirs.push_back({ b, i }); out.push_back({ '#', c.substr(b, i - b), b, i }); continue; }
        bol = false; size_t b = i;
        if (idc(ch) && !isdigit((unsigned char)ch)) {
            while (i < n && idc(c[i])) ++i; string w = c.substr(b, i - b);
            if (i < n && c[i] == '"' && (w == "R" || w == "LR" || w == "uR" || w == "UR" || w == "u8R")) {
                auto p = c.find('(', i); if (p == string::npos) return false; string end = ")" + c.substr(i + 1, p - i - 1) + "\"";
                auto e = c.find(end, p); if (e == string::npos) return false; i = e + end.size(); out.push_back({ 's', c.substr(b, i - b), b, i }); continue;
            }
            if (i < n && (c[i] == '"' || c[i] == '\'') && (w == "L" || w == "u" || w == "U" || w == "u8")) ch = c[i]; else { out.push_back({ 'i', w, b, i }); continue; }
        }
        if (ch == '"' || ch == '\'') { ++i; while (i < n && c[i] != ch) { if (c[i] == '\n') return fail(c, b, "missing closing quote"); i += c[i] == '\\' ? 2 : 1; } if (i >= n) return fail(c, b, "missing closing quote"); ++i; out.push_back({ 's', c.substr(b, i - b), b, i }); continue; }
        if (isdigit((unsigned char)ch) || (ch == '.' && i + 1 < n && isdigit((unsigned char)c[i + 1]))) {
            while (i < n && (idc(c[i]) || c[i] == '.' || (c[i] == '\'' && i + 1 < n && idc(c[i + 1])) || ((c[i] == '+' || c[i] == '-') && strchr("eEpP", c[i - 1]) && !(c[b] == '0' && b + 1 < n && (c[b + 1] | 32) == 'x' && (c[i - 1] | 32) == 'e')))) ++i;
            out.push_back({ 'n', c.substr(b, i - b), b, i }); continue;
        }
        static const char* ops[] = { "<<=", ">>=", "<=>", "...", "->*", "::", "->", "++", "--", "<<", "<=", ">=", "==", "!=", "&&", "||", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=" };
        size_t l = 1; for (auto o : ops) if (c.compare(i, strlen(o), o) == 0) { l = strlen(o); break; }
        i += l; out.push_back({ 'p', c.substr(b, l), b, i });      // ">>" is left as two tokens for templates
    }
    return true;
}
inline bool in(const string& s, std::initializer_list<const char*> l) { for (auto x : l) if (s == x) return true; return false; }
inline bool is_control(const string& s) { return in(s, { "if", "else", "for", "while", "do", "switch", "try", "catch", "return", "goto", "break", "continue", "throw", "delete", "new", "case", "default", "co_await", "co_return", "this", "sizeof", "true", "false", "nullptr", "static_cast", "dynamic_cast", "const_cast", "reinterpret_cast", "typeid" }); }
inline bool is_spec(const string& s) { return in(s, { "static", "const", "constexpr", "constinit", "consteval", "inline", "unsigned", "signed", "long", "short", "int", "char", "bool", "float", "double", "void", "auto", "volatile", "typename", "thread_local", "wchar_t", "char8_t", "char16_t", "char32_t", "decltype", "explicit", "virtual", "friend", "alignas", "extern", "register" }); }
inline bool is_keyword(const string& s) { return is_control(s) || is_spec(s) || in(s, { "struct", "class", "union", "enum", "template", "using", "namespace", "typedef", "operator", "public", "private", "protected", "and", "or", "not", "concept", "requires", "noexcept", "override", "final", "static_assert", "asm", "__asm__" }); }
inline size_t match(const vector<Tok>& t, size_t i) {      // index of the bracket closing t[i]
    int d = 0; for (; i < t.size(); ++i) { if (t[i].k != 'p') continue; auto& s = t[i].s; if (s == "(" || s == "[" || s == "{") ++d; else if ((s == ")" || s == "]" || s == "}") && --d == 0) return i; } return t.size();
}
inline size_t match_angle(const vector<Tok>& t, size_t i) {
    int d = 0; for (; i < t.size(); ++i) { if (t[i].k != 'p') continue; auto& s = t[i].s; if (s == "<") ++d; else if (s == ">") { if (--d == 0) return i; } else if (s == "(" || s == "[" || s == "{") i = match(t, i); else if (s == ";" || s == "<<" || s == "&&" || s == "||") return t.size(); } return t.size();
}
inline size_t skip_template(const vector<Tok>& t, size_t i) {
    while (i < t.size() && t[i].s == "template" && i + 1 < t.size() && t[i + 1].s == "<") { auto e = match_angle(t, i + 1); if (e >= t.size()) break; i = e + 1; } return i;
}
inline size_t find0(const vector<Tok>& t, size_t i, std::initializer_list<const char*> l) {
    for (; i < t.size(); ++i) { if (t[i].k == 'p' && in(t[i].s, l)) return i; if (t[i].k == 'p' && in(t[i].s, { "(", "[", "{" })) { i = match(t, i); } } return t.size();
}
// End of the type at t[i] (exclusive), or npos if t[i..] does not start with "type declarator".
inline size_t declarator_start(const vector<Tok>& t, size_t i) {
    size_t n = t.size(); bool have = false;
    while (i < n) {
        auto& s = t[i].s;
        if (s == "[" && i + 1 < n && t[i + 1].s == "[") { i = match(t, i) + 1; continue; }
        if (in(s, { "struct", "class", "enum", "union" })) { ++i; continue; }
        if (s == "decltype" || s == "alignas") { i = match(t, i + 1) + 1; have = have || s == "decltype"; continue; }
        if (is_spec(s)) { if (in(s, { "unsigned", "signed", "long", "short", "int", "char", "bool", "float", "double", "void", "auto", "wchar_t", "char8_t", "char16_t", "char32_t" })) have = true; ++i; continue; }
        if (t[i].k == 'i' && !have && !is_keyword(s)) {
            for (;;) { ++i; if (i < n && t[i].s == "<") { auto e = match_angle(t, i); if (e >= n) return string::npos; i = e + 1; } if (i + 1 < n && t[i].s == "::" && t[i + 1].k == 'i') { ++i; continue; } break; }
            have = true; continue;
        }
        if (s == "::" && !have) { ++i; continue; }
        break;
    }
    if (!have) return string::npos;
    while (i < n && (in(t[i].s, { "*", "&", "&&", "const" }))) ++i;
    return i < n ? i : string::npos;
}
inline void classify(Chunk& c) {
    auto& t = c.t; size_t n = t.size();
    if (t[0].k == '#') { c.kind = Directive; return; }
    c.semi = t.back().s == ";"; bool block = t.back().s == "}";
    size_t i = skip_template(t, 0); if (i >= n) { c.kind = Other; return; }
    const string& f = t[i].s;
    if (f == "namespace") { c.kind = i + 1 < n && t[i + 1].s == "std" ? Std : Other; if (find0(t, i, { "=" }) < n) c.kind = Other; if (c.kind == Other && i + 1 < n && t[i + 1].k == 'i') c.extra = { t[i + 1].s }; return; }
    if (f == "using") { c.kind = Other; if (i + 2 < n && t[i + 2].s == "=") { c.kind = Type; c.names = { t[i + 1].s }; } return; }
    if (f == "concept") { c.kind = Type; c.names = { t[i + 1].s }; return; }
    if (f == "typedef") { c.kind = Type; if (n > 2 && t[n - 2].k == 'i') c.names = { t[n - 2].s }; else c.kind = Other; return; }
    if (in(f, { "extern", "static_assert", "asm", "__asm__", "friend" }) || (f == "inline" && t[i + 1].s == "namespace")) { c.kind = Other; return; }
    if (f == "{") { c.kind = Stmt; c.control = true; return; }
    if (is_control(f)) { c.kind = Stmt; c.control = !in(f, { "this", "sizeof", "true", "false", "nullptr", "static_cast", "dynamic_cast", "const_cast", "reinterpret_cast", "typeid", "new" }); return; }
    if (in(f, { "struct", "class", "union", "enum" })) {
        size_t br = find0(t, i, { "{", "(", "=", ";" });
        if (br < n && t[br].s == "{") {
            size_t j = i + 1; if (t[j].s == "class" || t[j].s == "struct") ++j; while (j < br && t[j].s == "[") j = match(t, j) + 1; if (t[j].s == "alignas") j = match(t, j + 1) + 1;
            if (t[j].k != 'i') { c.kind = Other; return; }
            c.kind = Type; c.names = { t[j].s }; size_t e = match(t, br);
            if (f == "enum" && t[i + 1].s != "class" && t[i + 1].s != "struct") for (size_t q = br + 1; q < e; q = find0(t, q, { "," }) + 1) if (t[q].k == 'i') c.extra.push_back(t[q].s); for (size_t q = e + 1; q < n; ++q) if (t[q].k == 'i') { c.kind = Var; c.bind = true; c.names.push_back(t[q].s); break; }
            return;
        }
        if (br == i + 2 && t[br].s == ";") { c.kind = Other; return; }      // forward declaration
    }
    size_t par = find0(t, i, { "(", "=", "{", ";" });
    size_t opx = n; for (size_t q = i; q < n && q < par + 1; ++q) if (t[q].s == "operator") { opx = q; break; }
    if (opx < n) { par = opx + 1; if (t[par].s == "(") par += 2; while (par < n && t[par].s != "(") ++par; }
    if (block && par < n && t[par].s == "(" && par > i && t[0].s != "[" && (opx < n || t[par - 1].k == 'i' || t[par - 1].s == ">")) {
        size_t body = find0(t, match(t, par) + 1, { "{", "=" });
        if (body < n && t[body].s == "{") {
            c.kind = Func; string nm; size_t b = opx < n ? opx : par - 1; if (opx == n) c.name_tok = (int)b; for (size_t q = b; q < par; ++q) nm += t[q].s;
            while (b >= i + 2 && t[b - 1].s == "::") { nm = t[b - 2].s + "::" + nm; b -= 2; c.name_tok = -1; }
            size_t pe = match(t, par); string sig = nm + "("; for (size_t q = par + 1; q < pe;) {      // parameter types only: renaming a parameter keeps the signature
                size_t z = q; int ang = 0; for (; z < pe; ++z) { auto& y = t[z].s; if (t[z].k != 'p') continue; if (y == "<") ++ang; else if (y == ">") --ang; else if (in(y, { "(", "[", "{" })) z = match(t, z); else if (y == "," && ang <= 0) break; }
                size_t v = q; while (v < z && t[v].s != "=") ++v; size_t nm2 = v; if (v > q + 1) { size_t l = v - 1; while (l > q && t[l].s == "]") { while (l > q && t[l].s != "[") --l; if (l > q) --l; } if (l > q && t[l].k == 'i' && !is_keyword(t[l].s) && !in(t[l - 1].s, { "::", "const", "volatile", "struct", "class", "enum", "typename" })) { nm2 = l; c.locals.insert(t[l].s); } }
                for (size_t r = q; r < v; ++r) if (r != nm2) sig += t[r].s + " "; if (z < pe) sig += ", "; q = z + 1;
            } for (size_t q = pe + 1; q < body; ++q) if (t[q].s == "const") sig += "const";
            for (size_t q = body + 1; q + 1 < n; ++q) if (t[q].k == 'i' && !is_keyword(t[q].s) && t[q - 1].k == 'i' && (!is_keyword(t[q - 1].s) || (is_spec(t[q - 1].s) && t[q - 1].s != "const")) && in(t[q + 1].s, { "=", ";", ",", "(", "{", "[", ":", ")" })) c.locals.insert(t[q].s);
            c.locals.erase(nm); c.names = { nm, sig }; return;
        }
    }
    if (f == "[" && n > i + 1 && t[i + 1].s != "[") { c.kind = Stmt; return; }
    size_t d = declarator_start(t, i);
    if (d != string::npos && c.semi) {
        bool cst = false; for (size_t q = i; q < d; ++q) if (t[q].s == "constexpr" || (t[q].s == "const" && !(d > 0 && t[d - 1].s == "*"))) cst = true;
        bool is_auto = false; for (size_t q = i; q < d; ++q) is_auto |= t[q].s == "auto";
        if (t[d].s == "[" && is_auto) { c.kind = Var; c.bind = true; for (size_t q = d + 1; q < match(t, d); ++q) if (t[q].k == 'i') c.names.push_back(t[q].s); return; }
        if (t[d].k == 'i' && !is_keyword(t[d].s) && d + 1 < n && in(t[d + 1].s, { "=", ";", ",", "(", "{", "[" })) {
            c.kind = cst ? Const : Var; c.names.push_back(t[d].s);
            for (size_t q = find0(t, d + 1, { "," }); q < n; q = find0(t, q + 1, { "," })) { size_t r = q + 1; while (r < n && in(t[r].s, { "*", "&" })) ++r; if (r + 1 < n && t[r].k == 'i' && !is_keyword(t[r].s) && in(t[r + 1].s, { "=", ";", ",", "(", "{", "[" })) c.names.push_back(t[r].s); }
            return;
        }
        if (d < n && (t[d].s == "(" || t[d].s == "operator" || (t[d].k == 'i' && d + 1 < n && t[d + 1].s == "::")) && is_spec(f) && !(t[d].s == "(" && d == i + 1 && f != "auto")) { c.kind = Other; return; }
        if (t[d].k == 'i' && d + 1 < n && t[d + 1].s == "::") { c.kind = Func; string nm = t[d].s + "::" + (d + 2 < n ? t[d + 2].s : ""); c.names = { nm, nm + "()" }; return; }   // static member definition
    }
    if (d != string::npos && is_spec(f) && !(d == i + 1 && t[d].s == "(") && !(d == i + 1 && t[d].s == "{")) { c.kind = Other; return; }
    c.kind = Stmt;
}
inline bool split(const string& code, vector<Chunk>& out) {
    g_why.clear(); vector<Tok> t; vector<std::pair<size_t, size_t>> dirs; if (!lex(code, t, dirs)) return false;
    size_t i = 0, n = t.size();
    { vector<size_t> st; for (size_t q = 0; q < n; ++q) { auto& x = t[q]; if (x.k != 'p') continue; if (in(x.s, { "(", "[", "{" })) st.push_back(q); else if (in(x.s, { ")", "]", "}" })) {
        if (st.empty()) return fail(code, x.b, "extra '" + x.s + "'"); char o = t[st.back()].s[0], want = o == '(' ? ')' : o == '[' ? ']' : '}'; if (x.s[0] != want) return fail(code, x.b, string("expected '") + want + "' before '" + x.s + "' (to match the '" + o + "' on line " + std::to_string(1 + std::count(code.begin(), code.begin() + t[st.back()].b, '\n')) + ")"); st.pop_back(); } }
      if (!st.empty()) return fail(code, t[st.back()].b, "this '" + t[st.back()].s + "' is never closed"); }
    while (i < n) {
        size_t s = i, e = i;
        auto dir = [](const Tok& x) { size_t p = x.s.find_first_not_of("# \t"); return x.k != '#' || p == string::npos ? 0 : x.s.compare(p, 2, "if") == 0 ? 1 : x.s.compare(p, 5, "endif") == 0 ? -1 : 0; };
        if (dir(t[i]) == 1) {       // #if ... #endif is kept together
            int d = 0; for (; e < n; ++e) if ((d += dir(t[e])) == 0) break; if (e >= n) return fail(code, t[s].b, "this #if has no #endif"); ++e;
            Chunk c; c.kind = Cond; c.semi = true; for (size_t q = s; q < e; ++q) c.t.push_back(t[q]);
            c.text = code.substr(t[s].b, t[e - 1].e - t[s].b); c.line = 1 + (int)std::count(code.begin(), code.begin() + t[s].b, '\n');
            size_t p1 = c.text.find('\n'), p2 = c.text.rfind('\n'); vector<Chunk> in_; string mid = p1 < p2 ? c.text.substr(p1, p2 - p1) : "";
            for (size_t q = 0; (q = mid.find('#', q)) != string::npos; ++q) { size_t e2 = mid.find('\n', q); for (size_t z = q; z < e2 && z < mid.size(); ++z) if (mid.compare(q, 8, "#include")) mid[z] = ' '; }
            if (split(mid, in_)) for (auto& x : in_) { if (x.kind == Stmt) c.control = true; if (x.kind == Directive) c.bind = true; if (x.kind == Func && x.names[0] == "main") c.names = { "main" }; }
            out.push_back(std::move(c)); i = e; continue;
        }
        if (t[i].k == '#') e = i + 1;
        else {
            size_t h = skip_template(t, i); bool ctl = is_control(t[h < n ? h : i].s), rec = h < n && in(t[h].s, { "struct", "class", "union", "enum", "typedef" }), eq = false, paren = false;
            for (; e < n; ++e) {
                auto& x = t[e]; if (x.k == '#') { if (e > s) break; }
                if (x.k != 'p') { if (x.s == "operator" && e + 1 < n) ++e; continue; }
                if (x.s == ";") { ++e; break; }
                if (x.s == "=") eq = true;
                if (x.s == "(" || x.s == "[") { if (x.s == "(") paren = true; e = match(t, e); if (e >= n) return false; continue; }
                if (x.s == "{") {
                    e = match(t, e); if (e >= n) return false;
                    bool more = e + 1 < n && t[e + 1].k == 'p' && in(t[e + 1].s, { ";", ",", ".", "->", "(", "[", "=", "<<" });
                    if (ctl || (!eq && !(rec && !paren) && (paren || !more))) { ++e; break; }
                }
            }
        }
        Chunk c; for (size_t q = s; q < e; ++q) c.t.push_back(t[q]);
        size_t b = t[s].b, en = t[e - 1].e; c.text = code.substr(b, en - b);
        for (size_t q = 0; q < b; ++q) if (code[q] == '\n') { ++c.line; c.col = 0; } else ++c.col;
        classify(c); if (e == s) return false; i = e;
        if (!out.empty() && c.kind == Stmt && out.back().kind == Stmt && (c.t[0].s == "else" || c.t[0].s == "catch" || (out.back().t[0].s == "do" && c.t[0].s == "while" && out.back().t.back().s == "}"))) {
            auto& p = out.back(); p.text += string(1, '\n') + "#line " + std::to_string(c.line) + "\n" + string(c.col, ' ') + c.text; for (auto& x : c.t) p.t.push_back(x); p.semi = c.semi; continue;
        }
        out.push_back(std::move(c));
    }
    return true;
}
struct State {
    int mains = 0; string main_call; inline static int next_id = 0; std::map<string, int> ver; std::map<string, Kind> kinds;
    std::map<string, std::map<string, int>> defs;    // normalised text -> versions of the names it used
    std::map<string, string> where;                  // name -> namespace holding its current definition ("" = global)
    std::set<string> spaces;                         // which of those names are themselves namespaces
    vector<Chunk> live;                              // definitions in effect, in order
    std::set<string> shadowed;                       // functions with an older definition elsewhere
};
// One cell becomes one or more steps, each compiled separately. clang-repl forgets a namespace when a step that
// reopens it fails to compile, so includes get steps of their own and no namespace is ever opened twice.
struct Step { string code; bool runs = false; State after; };
struct Plan { vector<Step> steps; bool reinit = false, show = false; vector<string> updated; };
inline string norm(const Chunk& c) { string s; for (auto& x : c.t) s += x.s + " "; return s; }
inline string spaces(int n) { return string(n > 0 ? n : 0, ' '); }
// Text of a chunk with calls adapted: main -> current main, shadowed functions called without ADL.
inline string adapt(const Chunk& c, const State& st, const string& main_name) {
    string r; size_t base = c.t.empty() ? 0 : c.t[0].b, pos = 0; if (c.text.find("\n#line ") != string::npos && c.control) base = 0;
    if (base == 0 && c.control && c.text.find("\n#line ") != string::npos) return c.text;   // merged if/else etc.
    for (size_t q = 0; q < c.t.size(); ++q) {
        auto& x = c.t[q]; if (x.k != 'i' || (int)q == c.name_tok || q + 1 >= c.t.size() || c.t[q + 1].s != "(") continue;
        if (q && (in(c.t[q - 1].s, { ".", "->", "::" }) || (c.t[q - 1].k == 'i' && !is_keyword(c.t[q - 1].s)) || is_spec(c.t[q - 1].s))) continue;
        string rep; if (x.s == "main" && !main_name.empty()) rep = main_name; else if (st.shadowed.count(x.s)) rep = "(" + x.s + ")"; else continue;
        r += c.text.substr(pos, x.b - base - pos) + rep; pos = x.e - base;
    }
    return r + c.text.substr(pos);
}
inline string qualify(const Chunk& c, const State& st) {      // for code emitted outside the cell namespaces
    string r; size_t base = c.t[0].b, pos = 0;
    for (size_t q = 0; q < c.t.size(); ++q) { auto& x = c.t[q]; auto w = st.where.find(x.s); if (x.k != 'i' || w == st.where.end() || w->second.empty() || (q && in(c.t[q - 1].s, { ".", "->", "::" }))) continue;
        r += c.text.substr(pos, x.b - base - pos) + "::" + w->second + "::" + x.s; pos = x.e - base; }
    return r + c.text.substr(pos);
}
inline bool is_op(const string& n) { return n.rfind("operator", 0) == 0 && n.size() > 8 && !idc(n[8]); }
inline string owner(const Chunk& c) { if (c.kind != Func) return ""; auto p = c.names[0].find("::"); return p == string::npos ? "" : c.names[0].substr(0, p); }   // class of a member defined outside it
struct Planner {
    const vector<Chunk>& cs; const State& in_st; const bool force, deps; Plan& p; State& st; bool ns = false, need_ns = false;
    string body, stmts, path; std::set<string> used, fresh, defined, changed; std::map<string, string> where0;
    static string at(const Chunk& c, bool old = false) { return "\n#line " + std::to_string(old ? 1 : c.line) + (old ? " \"earlier cell\"\n" : " \"cell\"\n") + spaces(old ? 0 : c.col); }
    bool uses(const Chunk& c, const std::set<string>& n) const { for (auto& x : c.t) if (x.k == 'i' && n.count(x.s) && !c.locals.count(x.s)) return true; return false; }
    bool same(const Chunk& c) const { auto it = st.defs.find(norm(c)); if (it == st.defs.end()) return false; for (auto& [k, v] : it->second) { auto j = st.ver.find(k); if ((j == st.ver.end() ? 0 : j->second) != v) return false; } return true; }
    bool in_cell(const Chunk& l) const { for (auto& c : cs) { if (norm(c) == norm(l)) return true; if (c.kind == Func) { if (l.kind == Func && c.names == l.names) return true; } else for (auto& a : c.names) for (auto& b : l.names) if (a == b) return true; } return false; }
    void record(const Chunk& c) {
        auto put = [&](const string& n) { ++st.ver[n]; st.where[n] = path; defined.insert(n); fresh.insert(n); };
        for (auto& n : c.names) { put(n); st.kinds[n] = c.kind; st.spaces.erase(n); } for (auto& n : c.extra) { put(n); if (c.kind == Other) st.spaces.insert(n); else st.spaces.erase(n); }
        auto& m = st.defs[norm(c)]; m.clear(); for (auto& x : c.t) if (x.k == 'i' && !c.locals.count(x.s)) if (auto j = st.ver.find(x.s); j != st.ver.end()) m[x.s] = j->second;     // unknown names were local
        if (c.kind == Func || c.kind == Type || c.kind == Const || c.kind == Std || (c.kind == Other && !c.extra.empty())) {
            st.live.erase(std::remove_if(st.live.begin(), st.live.end(), [&](const Chunk& o) { return norm(o) == norm(c) || (!c.names.empty() && (o.names == c.names || (o.kind != Func && !o.names.empty() && o.names[0] == c.names[0]))); }), st.live.end()); st.live.push_back(c);
        }
    }
    void use(const Chunk& c) { for (size_t q = 0; q < c.t.size(); ++q) if (c.t[q].k == 'i' && !(q && in(c.t[q - 1].s, { ".", "->" }))) used.insert(c.t[q].s); }
    void begin() { body.clear(); stmts.clear(); used.clear(); defined.clear(); path = ns ? "__xcpp_" + std::to_string(++State::next_id) : ""; where0 = st.where; }
    void flush() { if (stmts.empty()) return; // A named function, not a lambda: clang crashes on some expressions in lambdas outside a function.
        string id = std::to_string(++State::next_id); body += "\nstatic void __xcpp_f" + id + "() {" + stmts + "\n}\nstatic int __xcpp_s" + id + " = (__xcpp_f" + id + "(), 0);\n"; stmts.clear(); }
    void end() {
        flush(); if (body.empty()) return; string code;
        if (ns) {
            string imp; std::map<string, bool> ops; for (auto& [n, w] : where0) if (is_op(n) && n.find('(') == string::npos) { bool clash = false; for (auto& d : defined) clash |= d == n; if (!w.empty() && !clash) imp += "using ::" + w + "::" + n + ";\n"; if (!clash) ops[n] = true; }
            for (auto& n : used) { auto w = where0.find(n); if (w == where0.end() || w->second.empty() || defined.count(n) || n == "main" || is_op(n)) continue; imp += st.spaces.count(n) ? "namespace " + n + " = ::" + w->second + "::" + n + ";\n" : "using ::" + w->second + "::" + n + ";\n"; }
            code = "namespace " + path + " {\n" + imp + body + "\n}\n";
        } else code = body;
        p.steps.push_back({ code, true, st }); begin();
    }
    void outside(const string& code, bool runs = false) { end(); p.steps.push_back({ code, runs, st }); }
    string call_name() const { return st.main_call; }
    void emit(const Chunk& c, bool old = false) {
        flush(); use(c);
        if (c.kind == Func && ns && !is_op(c.names[0]) && owner(c).empty()) {      // keep the overload set together
            auto live = st.live; for (auto& l : live) if (l.kind == Func && l.names[0] == c.names[0] && l.names != c.names && !fresh.count(l.names[1]) && !in_cell(l)) { use(l); body += at(l, true) + adapt(l, st, "") + "\n"; record(l); st.shadowed.insert(l.names[0]); }
        }
        body += at(c, old) + adapt(c, st, call_name()) + "\n"; record(c);
    }
    void emit_std(const Chunk& c, bool old = false) { string tx = qualify(c, st); auto keep = path; path = ""; record(c); path = keep; outside(at(c, old) + tx + "\n"); }
    // Definitions from other cells that use something redefined here are compiled again against the new version.
    void refresh() {
        if (!deps) changed.clear(); if (changed.empty()) return; auto live = st.live;
        for (auto& l : live) {
            if (!uses(l, changed) || in_cell(l) || (l.kind == Func && fresh.count(l.names[1]))) continue;
            if (l.kind == Std) { emit_std(l, true); continue; }
            if (l.kind == Func) st.shadowed.insert(l.names[0]);
            emit(l, true); p.updated.push_back(l.names.empty() ? "namespace" : l.names[0]); for (auto& n : l.names) changed.insert(n); for (auto& n : l.extra) changed.insert(n);
        }
        changed.clear();
    }
    void walk() {
        st = in_st; p.steps.clear(); p.updated.clear(); p.reinit = p.show = false; fresh.clear(); changed.clear(); bool call = false; string args; begin();
        std::set<string> moved; for (auto& [n, w] : in_st.where) if (!w.empty()) moved.insert(n);
        for (size_t i = 0; i < cs.size(); ++i) {
            auto& c = cs[i]; const bool last = i + 1 == cs.size();
            if (c.kind == Directive) { outside(at(c) + c.text + "\n"); continue; }
            if (uses(c, moved)) need_ns = true;
            for (auto& m : moved) if (is_op(m)) need_ns = true;
            if (c.kind == Cond) {
                bool m = !c.names.empty(); string tx = c.text; use(c);
                if (m) { string nm = "__xcpp_main_" + std::to_string(st.mains = ++State::next_id); tx = "\n#define main " + nm + at(c) + tx + "\n#undef main\n"; call = true; args = "()"; st.main_call = (ns ? "::" + path : "") + "::" + nm; } else tx = at(c) + tx + "\n";
                if (c.bind) outside(tx); else if (c.control) stmts += tx; else { flush(); body += tx; } continue;
            }
            if (c.kind == Func && c.names[0] == "main") {
                refresh(); flush(); use(c); string nm = "__xcpp_main_" + std::to_string(st.mains = ++State::next_id), tx = adapt(c, st, ""); size_t off = tx.find("main", c.t[c.name_tok].b - c.t[0].b); tx.replace(off, 4, nm);
                bool isvoid = false; for (int q = 0; q < c.name_tok; ++q) isvoid |= c.t[q].s == "void"; if (!isvoid) tx.insert(tx.rfind('}'), " return 0; ");
                st.main_call = (ns ? "::" + path : "") + "::" + nm; body += at(c) + tx + "\n"; call = true; string a = c.names[1].substr(5); args = a.empty() || a == "void " ? "()" : "(1, ::__xcpp::argv)"; continue;
            }
            if (c.kind == Stmt) {
                refresh(); use(c); for (size_t q = 0; q + 1 < c.t.size(); ++q) if (c.t[q].s == "main" && c.t[q + 1].s == "(") call = false;
                string tx = adapt(c, st, call_name()); if (last && !c.semi && !c.control) { p.show = true; tx = "::__xcpp::show(((\n#line " + std::to_string(c.line) + " \"cell\"\n" + spaces(c.col) + tx + "\n), ::__xcpp::tag{}));"; }
                stmts += at(c) + tx; continue;
            }
            if (c.kind == Std) { if (!same(c)) emit_std(c); continue; }
            if (c.kind == Other && c.t[0].s == "using") { if (!same(c)) { outside(at(c) + qualify(c, st) + "\n"); record(c); } continue; }
            const string own = owner(c); bool known = false;
            for (auto& n : c.names) if (!fresh.count(n) && in_st.ver.count(n) && !(c.kind == Func && n == c.names[0])) known = true;
            if (c.kind == Func && in_st.ver.count(c.names[0]) && in_st.kinds.at(c.names[0]) != Func) known = true;
            if (c.kind == Other && force) for (auto& n : c.extra) if (in_st.ver.count(n)) known = true;
            if (c.kind != Var && !(force && !c.names.empty()) && same(c)) continue;                    // unchanged: keep the existing one
            if (c.kind == Var && known && !c.bind && !force) {
                refresh(); bool fn = in_st.kinds.count(c.names[0]) && in_st.kinds.at(c.names[0]) == Func, all = true; if (fn) continue;     // prototype of a function we already have
                for (auto& n : c.names) all &= in_st.ver.count(n) && !fresh.count(n) && in_st.kinds.at(n) == Var;
                if (auto it = st.defs.find(norm(c)); it != st.defs.end()) for (auto& [k, v] : it->second) { auto j = st.ver.find(k); if (j != st.ver.end() && j->second != v) all = false; }
                if (all) {
                    p.reinit = true; use(c); string x = "\n{", y; int k = 0; for (auto& n : c.names) { string o = "__xcpp_o" + std::to_string(k++); x += " auto& " + o + " = " + n + ";"; y += " ::__xcpp::reinit(" + o + ", " + n + ");"; }
                    stmts += x + " {" + at(c) + adapt(c, st, call_name()) + y + " } }"; continue;
                }
            }
            if (!own.empty() && in_st.ver.count(own) && !fresh.count(own) && known) {    // a member was edited: rebuild its class around it
                need_ns = true; auto live = st.live; for (auto& l : live) if (!in_cell(l) && ((l.kind == Type && l.names[0] == own) || owner(l) == own)) { emit(l, true); for (auto& n : l.names) changed.insert(n); }
            }
            if (c.kind == Other && !force) for (auto& n : c.extra) if (in_st.where.count(n) && (ns || !in_st.where.at(n).empty())) {    // extending a namespace: bring its earlier parts along
                need_ns = true; auto live = st.live; for (auto& l : live) if (l.kind == Other && l.extra == c.extra && !in_cell(l)) emit(l, true);
            }
            if (known) { need_ns = true; if (c.kind == Func) st.shadowed.insert(c.names[0]); for (auto& n : c.names) changed.insert(n); for (auto& n : c.extra) changed.insert(n); }
            emit(c);
        }
        refresh(); if (call) { auto n = st.main_call; stmts += "\n" + n + args + ";"; } end();
    }
};
inline void plan(const vector<Chunk>& cs, const State& in_st, bool force, Plan& p, bool deps = true) {
    State st; Planner w{ cs, in_st, force, deps, p, st }; w.need_ns = force; w.walk(); if (w.need_ns) { w.ns = true; w.walk(); }
}
}  // namespace cells
#==FILE common.hpp==
// Shared by every platform: turns a notebook cell into compiler steps, cleans up messages, and completes code.
// The including file provides run(code, messages) and pretty(symbol), and fills in `api`.
#pragma once
#include "cells.hpp"
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <stdexcept>
struct Api {        // the functions of CppInterOp that we call
    void* (*GetNamed)(const std::string&, void*); void* (*GetRet)(void*); void* (*GetPointee)(void*); void* (*GetScope)(void*);
    void (*GetMethods)(void*, std::vector<void*>&); std::string (*GetName)(void*); bool (*IsPublic)(void*); size_t (*NumBases)(void*);
    void* (*Base)(void*, size_t); void (*GetFields)(void*, std::vector<void*>&); bool (*IsPublicVar)(void*);
    void (*Complete)(std::vector<std::string>&, const char*, unsigned, unsigned);
};
static Api api;
static std::string& helper_dir() { static std::string d; return d; }     // a function: set before other globals are initialised
static void debug(const std::string& s) { static const char* p = getenv("CPP_NOTEBOOK_LOG"); if (p) if (FILE* f = fopen(p, "a")) { fprintf(f, "%s\n", s.c_str()); fclose(f); } }     // for bug reports
static int run(const std::string& code, std::string& err);
static std::string pretty(const std::string& symbol);
// After some errors clang-repl rejects the next input as well, without saying why. Nothing has run then, so try again.
static int run_again(const std::string& code, std::string& err) {
    int rc = 0; for (int i = 0; i < 4; ++i) { err.clear(); rc = run(code, err); if (!rc || err.find("error") != err.npos || err.find("Failed to execute") != err.npos) break; debug("silent failure, retrying"); } return rc;
}
static std::string tidy(const std::string& e) {       // drop clang-repl noise the user cannot act on
    std::string r; size_t p = 0; while (p < e.size()) { auto q = e.find('\n', p); if (q == std::string::npos) q = e.size(); auto l = e.substr(p, q - p); p = q + 1;
        if (auto k = l.find("Symbols not found: ["); k != std::string::npos) {
            if (e.find(": error:") != std::string::npos) continue;
            std::string w; for (size_t i = k + 20; i <= l.size(); ++i) { char ch = i < l.size() ? l[i] : ']'; if (ch == ' ' || ch == ',' || ch == ']') { if (!w.empty()) r += "error: undefined reference to '" + pretty(w) + "'\n"; w.clear(); if (ch == ']') break; } else w += ch; }
            continue;
        }
        if (l.rfind("Failed to execute via", 0) == 0) { if (e.find("error:") != std::string::npos) continue; r += "error: this cell depends on code that failed earlier; run the earlier cell again\n"; continue; }
        if (l.find("Failed to materialize symbols") != std::string::npos) continue;
        if (l.find("<<< inputs >>>") != std::string::npos || l.find("::process:Parsing failed") != std::string::npos || (l.rfind("In file included from cell:", 0) == 0)) continue; r += l + "\n"; } return r;
}
static cells::State g_state; static bool g_show;
static int process_cell(const char* code) {
    auto emit = [](const std::string& e) { auto t = tidy(e); if (!t.empty()) { fwrite(t.data(), 1, t.size(), stderr); fflush(stderr); } };
    std::vector<cells::Chunk> cs; std::string err;
    if (!cells::split(code, cs)) { emit(cells::g_why.empty() ? "error: this cell could not be understood\n" : cells::g_why); return 1; }
    if (cs.empty()) return 0;
    if (!g_show && !cs.back().semi && cs.back().kind == cells::Stmt && !cs.back().control) { std::string e; g_show = !run_again("#include \"" + helper_dir() + "show.hpp\"", e); if (!g_show) debug("show.hpp: " + e); }
    std::string first; int rc = 1; bool redef = false, reinit = false, updated = false;
    // Try: normal; new level for everything; and the same without recompiling dependent code from other cells.
    for (int attempt = 0; attempt < 4; ++attempt) {
        const bool force = attempt & 1, deps = attempt < 2;
        if (attempt == 1 && !redef && !reinit) continue; if (attempt >= 2 && !updated) break; if (attempt == 3 && !redef && !reinit) break;
        cells::Plan p; cells::plan(cs, g_state, force, p, deps); updated |= !p.updated.empty(); bool ran = false; rc = 0; err.clear(); std::string all;
        for (auto& step : p.steps) {
            err.clear();
            try { rc = run_again(step.code, err); } catch (...) { g_state = step.after; emit(all + err); throw; }     // it compiled, so its definitions exist
            if (rc) break; all += err; if (step.runs) { ran = true; g_state = step.after; }
        }
        if (rc == 0) { if (!p.steps.empty()) g_state = p.steps.back().after; if (updated && !deps) std::cerr << "note: code in earlier cells no longer compiles with this change and still uses the old version; update those cells\n" << std::flush; return rc; }
        bool rd = err.find("redefinition") != std::string::npos || err.find("only in their return type") != std::string::npos || err.find("uplicate definition") != std::string::npos;
        if (attempt == 0 || !rd) if (first.empty() || err.find("earlier cell") == std::string::npos) first = err;
        redef |= rd; reinit |= p.reinit; if (ran || (!rd && err.find("Failed to execute") != std::string::npos)) break;     // never run statements twice
    }
    // An error inside a template instantiation surfaces after the cell's statements were accepted, and clang-repl
    // would run them together with the next cell. Drain them now, silently.
    if (first.find("in instantiation of") != std::string::npos) {
        std::string e; auto* buf = std::cout.rdbuf(nullptr); try { run("static_assert(true);", e); } catch (...) {} std::cout.rdbuf(buf); std::cout.clear();
    }
    emit(first); return rc;
}
// Completion: clang-repl completes members ("v.pu") only inside a function body, and does not see names in our namespaces.
// Members of standard library types: compile (but never run) a function returning the object, then reflect on its type.
static void members(std::vector<std::string>& out, const std::string& before, const std::string& open, const std::string& object, const std::string& prefix) {
    using P = void*; if (!api.GetNamed || !api.GetRet || !api.GetPointee || !api.GetScope || !api.GetMethods || !api.GetName || !api.IsPublic || !api.NumBases || !api.Base || !api.GetFields || !api.IsPublicVar) return;
    std::string id = "__xcpp_probe" + std::to_string(++cells::State::next_id), err, tail; for (auto it = open.rbegin(); it != open.rend(); ++it) if (*it == '}') { tail += '}'; } if (!tail.empty()) tail.pop_back();
    // Unclosed inner blocks are fine: return from inside them.
    try { if (run_again("inline auto " + id + "() { " + before + " return ::__xcpp::ptr(" + object + "); " + tail + "}", err)) { debug("probe failed: " + err); return; } } catch (const std::exception& e) { debug(std::string("probe threw: ") + e.what()); return; }
    P f = api.GetNamed(id, nullptr); P ty = f ? api.GetRet(f) : nullptr; P pt = ty ? api.GetPointee(ty) : nullptr; std::vector<P> todo; if (P s = pt ? api.GetScope(pt) : nullptr) todo.push_back(s);
    debug("probe type " + std::to_string(!!f) + std::to_string(!!ty) + std::to_string(!!pt) + std::to_string(todo.size()));
    for (size_t i = 0; i < todo.size() && i < 32; ++i) {
        std::vector<P> ms; api.GetMethods(todo[i], ms); for (P m : ms) { auto n = api.GetName(m); if (api.IsPublic(m) && !n.empty() && n[0] != '_' && n[0] != '~' && n.rfind("operator", 0) && n.rfind(prefix, 0) == 0 && std::find(out.begin(), out.end(), n) == out.end() && n != api.GetName(todo[i])) out.push_back(n); }
        ms.clear(); api.GetFields(todo[i], ms); for (P m : ms) { auto n = api.GetName(m); if (api.IsPublicVar(m) && !n.empty() && n[0] != '_' && n.rfind(prefix, 0) == 0) out.push_back(n); }
        for (size_t k = 0, nb = api.NumBases(todo[i]); k < nb; ++k) if (P bs = api.Base(todo[i], k)) todo.push_back(bs);
    }
}
static void complete_cell(std::vector<std::string>& out, const char* code, unsigned line, unsigned col) {
    std::string c = code; size_t pos = 0;        // xeus-cpp passes line 1 and an offset into the whole cell
    size_t cur = std::min(c.size(), pos + (col ? col - 1 : 0)), b = cur; while (b && cells::idc(c[b - 1])) --b; bool member = b && (c[b - 1] == '.' || (b > 1 && c[b - 1] == '>' && c[b - 2] == '-') || (b > 1 && c[b - 1] == ':' && c[b - 2] == ':'));
    std::vector<cells::Tok> t; std::vector<std::pair<size_t, size_t>> d; std::string pre = c.substr(0, cur), use;
    if (!member) {
        api.Complete(out, code, line, col); auto pf = c.substr(b, cur - b);
        for (auto& [n, w] : g_state.where) if (n.find_first_of("(:") == n.npos && n.rfind(pf, 0) == 0 && !cells::is_op(n) && std::find(out.begin(), out.end(), n) == out.end()) out.push_back(n);
        std::erase_if(out, [](const std::string& s) { return s.rfind("__xcpp", 0) == 0; }); return;
    }
    // Keep the current statement only, plus any declarations typed before it in the same cell.
    std::string imp; if (cells::lex(pre, t, d)) for (auto& x : t) { auto w = g_state.where.find(x.s); if (x.k == 'i' && w != g_state.where.end() && !w->second.empty() && !g_state.spaces.count(x.s) && imp.find("::" + x.s + ";") == imp.npos) imp += "using ::" + w->second + "::" + x.s + "; "; }
    // clang-repl completes "p->x" but not "v.x": rewrite the object expression before the final dot.
    std::string object, before; size_t di = t.size(); if (!t.empty()) { if (t.back().s == ".") di = t.size() - 1; else if (t.size() > 1 && t[t.size() - 2].s == ".") di = t.size() - 2; }
    bool arrow = false; if (di == t.size() && !t.empty()) { if (t.back().s == "->") { di = t.size() - 1; arrow = true; } else if (t.size() > 1 && t[t.size() - 2].s == "->") { di = t.size() - 2; arrow = true; } }
    if (di < t.size() && di) {
        size_t e = di; while (e) {      // walk back over one postfix expression
            auto& x = t[e - 1]; if (x.k == 'p' && (x.s == ")" || x.s == "]" || x.s == "}")) { int n = 0; size_t q = e; while (q) { auto& y = t[--q].s; if (t[q].k != 'p') continue; if (y == ")" || y == "]" || y == "}") ++n; else if ((y == "(" || y == "[" || y == "{") && !--n) break; } e = q; if (e && (t[e - 1].k == 'i' || t[e - 1].s == ")" || t[e - 1].s == "]")) continue; }
            else if (x.k == 'i' || x.k == 's') --e; else break;
            if (e && cells::in(t[e - 1].s, { ".", "->", "::" })) { --e; continue; } break;
        }
        if (e < di) { for (size_t q = e; q < di; ++q) { object += t[q].s; if (q + 1 < di && t[q].k == 'i' && t[q + 1].k == 'i') object += " "; }
            for (size_t q = 0; q < e; ++q) if (t[q].k != '#') { before += t[q].s; before += " "; } if (arrow) object = "*(" + object + ")"; else { t[di].s = "); __xcpp_q->"; t[e].s = "auto* __xcpp_q = &(" + t[e].s; } }
    }
    // One line without comments and directives: completion positions are only reliable on line 1.
    std::string body; if (!t.empty()) for (auto& x : t) if (x.k != '#') { body += x.s; if (x.e != cur) body += x.e < pre.size() && isspace((unsigned char)pre[x.e]) ? " " : ""; }
    if (t.empty()) return;
    std::string open; for (auto& x : t) if (x.k == 'p') { if (x.s == "{") open += '}'; else if (x.s == "(") open += ')'; else if (x.s == "[") open += ']'; else if ((x.s == ")" || x.s == "]" || x.s == "}") && !open.empty()) open.pop_back(); }
    auto attempt = [&](const std::string& tx) { auto full = "void __xcpp_complete() { " + imp + tx; api.Complete(out, full.c_str(), 1, (unsigned)full.size() + 1);
    };
    // Inside a function body, complete against that body only (functions cannot be nested).
    size_t start = 0, bal = 0; for (size_t q = 0; q < body.size(); ++q) { if (body[q] == '{') { if (!bal++ && open.size()) start = q + 1; } else if (body[q] == '}' && bal) { if (!--bal) start = q + 1; } }
    if (object.empty() || imp.empty()) attempt(body.substr(start));      // for redefined types it can find the old one
    if (out.empty() && !object.empty()) {
        size_t st = 0, bl = 0; for (size_t q = 0; q < before.size(); ++q) { if (before[q] == '{') { if (!bl++ && open.size()) st = q + 1; } else if (before[q] == '}' && bl) { if (!--bl) st = q + 1; } }
        members(out, imp + before.substr(st), open, object, c.substr(b, cur - b));
    }
    std::erase_if(out, [](const std::string& s) { return s.find("__xcpp") != s.npos; });
}
#==FILE prelude.hpp==
#pragma once
// Included before the first cell of every C++ notebook.
//@LOAD@
namespace __xcpp {
inline char arg0[] = "cell"; inline char* argv[] = { arg0, nullptr };
struct tag {}; struct at { void* p; };
template <class T> __remove_reference_t(T)* ptr(T&&);     // completion only
template <class T, class U> inline constexpr bool same = false; template <class T> inline constexpr bool same<T, T> = true;
}
inline void* operator new(decltype(sizeof 0), __xcpp::at a) noexcept { return a.p; }
inline void operator delete(void*, __xcpp::at) noexcept {}
namespace __xcpp {
// Constraints, not static_assert: a mismatch must be a parse error so the caller can fall back.
template <class T, class U> requires (same<T, U> && __is_constructible(T, T&&)) void reinit(T& o, U& n) { o.~T(); ::new (at{ (void*)&o }) T(static_cast<T&&>(n)); }
template <class T, decltype(sizeof 0) N> requires (__is_constructible(__remove_all_extents(T), __remove_all_extents(T)&&) && !__is_const(__remove_all_extents(T))) void reinit(T (&o)[N], T (&n)[N]) { for (decltype(N) i = 0; i < N; ++i) reinit(o[i], n[i]); }
}
#==FILE show.hpp==
#pragma once
// Displays the value of a cell's trailing expression.
#include <iostream>
#include <string>
#include <type_traits>
#include <typeinfo>
#include <utility>
namespace __xcpp {
template <class T> struct held { T&& v; };
template <class T> held<T> operator,(T&& v, tag) { return { static_cast<T&&>(v) }; }
template <class T> concept streams = requires(std::ostream& o, const T& v) { o << v; };
template <class T> concept ranged = requires(T& v) { v.begin() != v.end(); };
template <class T> concept pairish = requires(T& v) { v.first; v.second; };
template <class T> void print(T& v, bool top) {
    using D = std::remove_cvref_t<T>;
    if constexpr (std::is_same_v<D, bool>) std::cout << (v ? "true" : "false");
    else if constexpr (std::is_array_v<D> && !std::is_same_v<std::remove_cv_t<std::remove_extent_t<D>>, char>) { std::cout << "{ "; bool f = true; for (auto& x : v) { if (!f) std::cout << ", "; f = false; print(x, false); } std::cout << " }"; }
    else if constexpr (std::is_same_v<D, std::string> || std::is_same_v<D, char>) { const char* q = std::is_same_v<D, char> ? "'" : "\""; std::cout << q << v << q; }
    else if constexpr (streams<T>) std::cout << v;
    else if constexpr (ranged<T>) { std::cout << "{ "; bool f = true; for (auto&& x : v) { if (!f) std::cout << ", "; f = false; print(x, false); } std::cout << " }"; }
    else if constexpr (pairish<T>) { std::cout << "("; print(v.first, false); std::cout << ", "; print(v.second, false); std::cout << ")"; }
    else std::cout << "<" << typeid(D).name() << " object>";
}
template <class T> void show(held<T> h) { if constexpr (!std::is_base_of_v<std::ios_base, std::remove_cvref_t<T>>) { print(h.v, true); std::cout << std::endl; } }
inline void show(tag) {}
}
#==FILE include/bits/stdc++.h==
// GCC's convenience header, for code written for g++.
#pragma once
#if __has_include(<algorithm>)
#include <algorithm>
#endif
#if __has_include(<any>)
#include <any>
#endif
#if __has_include(<array>)
#include <array>
#endif
#if __has_include(<atomic>)
#include <atomic>
#endif
#if __has_include(<barrier>)
#include <barrier>
#endif
#if __has_include(<bit>)
#include <bit>
#endif
#if __has_include(<bitset>)
#include <bitset>
#endif
#if __has_include(<cctype>)
#include <cctype>
#endif
#if __has_include(<cerrno>)
#include <cerrno>
#endif
#if __has_include(<cfloat>)
#include <cfloat>
#endif
#if __has_include(<charconv>)
#include <charconv>
#endif
#if __has_include(<chrono>)
#include <chrono>
#endif
#if __has_include(<cinttypes>)
#include <cinttypes>
#endif
#if __has_include(<climits>)
#include <climits>
#endif
#if __has_include(<cmath>)
#include <cmath>
#endif
#if __has_include(<compare>)
#include <compare>
#endif
#if __has_include(<complex>)
#include <complex>
#endif
#if __has_include(<concepts>)
#include <concepts>
#endif
#if __has_include(<condition_variable>)
#include <condition_variable>
#endif
#if __has_include(<coroutine>)
#include <coroutine>
#endif
#if __has_include(<csetjmp>)
#include <csetjmp>
#endif
#if __has_include(<csignal>)
#include <csignal>
#endif
#if __has_include(<cstdarg>)
#include <cstdarg>
#endif
#if __has_include(<cstddef>)
#include <cstddef>
#endif
#if __has_include(<cstdint>)
#include <cstdint>
#endif
#if __has_include(<cstdio>)
#include <cstdio>
#endif
#if __has_include(<cstdlib>)
#include <cstdlib>
#endif
#if __has_include(<cstring>)
#include <cstring>
#endif
#if __has_include(<ctime>)
#include <ctime>
#endif
#if __has_include(<cwchar>)
#include <cwchar>
#endif
#if __has_include(<cwctype>)
#include <cwctype>
#endif
#if __has_include(<deque>)
#include <deque>
#endif
#if __has_include(<exception>)
#include <exception>
#endif
#if __has_include(<execution>)
#include <execution>
#endif
#if __has_include(<filesystem>)
#include <filesystem>
#endif
#if __has_include(<format>)
#include <format>
#endif
#if __has_include(<forward_list>)
#include <forward_list>
#endif
#if __has_include(<fstream>)
#include <fstream>
#endif
#if __has_include(<functional>)
#include <functional>
#endif
#if __has_include(<future>)
#include <future>
#endif
#if __has_include(<initializer_list>)
#include <initializer_list>
#endif
#if __has_include(<iomanip>)
#include <iomanip>
#endif
#if __has_include(<ios>)
#include <ios>
#endif
#if __has_include(<iosfwd>)
#include <iosfwd>
#endif
#if __has_include(<iostream>)
#include <iostream>
#endif
#if __has_include(<istream>)
#include <istream>
#endif
#if __has_include(<iterator>)
#include <iterator>
#endif
#if __has_include(<latch>)
#include <latch>
#endif
#if __has_include(<limits>)
#include <limits>
#endif
#if __has_include(<list>)
#include <list>
#endif
#if __has_include(<locale>)
#include <locale>
#endif
#if __has_include(<map>)
#include <map>
#endif
#if __has_include(<memory>)
#include <memory>
#endif
#if __has_include(<memory_resource>)
#include <memory_resource>
#endif
#if __has_include(<mutex>)
#include <mutex>
#endif
#if __has_include(<new>)
#include <new>
#endif
#if __has_include(<numbers>)
#include <numbers>
#endif
#if __has_include(<numeric>)
#include <numeric>
#endif
#if __has_include(<optional>)
#include <optional>
#endif
#if __has_include(<ostream>)
#include <ostream>
#endif
#if __has_include(<queue>)
#include <queue>
#endif
#if __has_include(<random>)
#include <random>
#endif
#if __has_include(<ranges>)
#include <ranges>
#endif
#if __has_include(<ratio>)
#include <ratio>
#endif
#if __has_include(<regex>)
#include <regex>
#endif
#if __has_include(<scoped_allocator>)
#include <scoped_allocator>
#endif
#if __has_include(<semaphore>)
#include <semaphore>
#endif
#if __has_include(<set>)
#include <set>
#endif
#if __has_include(<shared_mutex>)
#include <shared_mutex>
#endif
#if __has_include(<source_location>)
#include <source_location>
#endif
#if __has_include(<span>)
#include <span>
#endif
#if __has_include(<sstream>)
#include <sstream>
#endif
#if __has_include(<stack>)
#include <stack>
#endif
#if __has_include(<stdexcept>)
#include <stdexcept>
#endif
#if __has_include(<stop_token>)
#include <stop_token>
#endif
#if __has_include(<streambuf>)
#include <streambuf>
#endif
#if __has_include(<string>)
#include <string>
#endif
#if __has_include(<string_view>)
#include <string_view>
#endif
#if __has_include(<system_error>)
#include <system_error>
#endif
#if __has_include(<thread>)
#include <thread>
#endif
#if __has_include(<tuple>)
#include <tuple>
#endif
#if __has_include(<type_traits>)
#include <type_traits>
#endif
#if __has_include(<typeindex>)
#include <typeindex>
#endif
#if __has_include(<typeinfo>)
#include <typeinfo>
#endif
#if __has_include(<unordered_map>)
#include <unordered_map>
#endif
#if __has_include(<unordered_set>)
#include <unordered_set>
#endif
#if __has_include(<utility>)
#include <utility>
#endif
#if __has_include(<valarray>)
#include <valarray>
#endif
#if __has_include(<variant>)
#include <variant>
#endif
#if __has_include(<vector>)
#include <vector>
#endif
#if __has_include(<version>)
#include <version>
#endif
#if __has_include(<cassert>)
#include <cassert>
#endif
#==FILE shim_unix.cpp==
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
#==FILE shim_windows.cpp==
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
#==FILE shim_windows.def==
EXPORTS
  xcpp_shim_status
  _CxxThrowException=xcpp_throw
  __RTDynamicCast=xcpp_dyncast
  __RTtypeid=xcpp_typeid
  __RTCastToVoid=xcpp_casttovoid
  exit=xcpp_exit
  _exit=xcpp_exit
  _Exit=xcpp_exit
  quick_exit=xcpp_exit
  abort=xcpp_abort
  _wassert=xcpp_wassert
  ??3@YAXPEAX@Z=xcpp_free
  ??3@YAXPEAX_K@Z=xcpp_free_sized
  ??_V@YAXPEAX@Z=xcpp_free
  ??_V@YAXPEAX_K@Z=xcpp_free_sized
  __emutls_get_address=xcpp_emutls
  _Thrd_sleep_for=xcpp_sleep_for
  terminate=xcpp_terminate
  __std_terminate=xcpp_terminate
  ?terminate@@YAXXZ=xcpp_terminate
  free=xcpp_free
  _beginthreadex=xcpp_beginthreadex
  __stdio_common_vfprintf=xcpp_vfprintf
  __stdio_common_vfscanf=xcpp_vfscanf
  fputs=xcpp_fputs
  puts=xcpp_puts
  fputc=xcpp_fputc
  putc=xcpp_fputc
  putchar=xcpp_putchar
  fwrite=xcpp_fwrite
  fflush=xcpp_fflush
  perror=xcpp_perror
  fgetc=xcpp_fgetc
  getc=xcpp_fgetc
  getchar=xcpp_getchar
  ungetc=xcpp_ungetc
  fgets=xcpp_fgets
