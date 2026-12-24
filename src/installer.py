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
