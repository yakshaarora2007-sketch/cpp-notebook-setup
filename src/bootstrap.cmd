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
