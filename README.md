# C++ in Jupyter and VS Code notebooks

One file that sets up a C++20 notebook kernel on **macOS, Linux and Windows**. It installs [xeus-cpp](https://github.com/compiler-research/xeus-cpp) and adds what notebooks need:

- A cell with `main()` runs by itself, so you can paste a normal C++ program and press Run.
- You can run or edit any cell again without restarting. Code in other cells that uses a changed function or struct is updated.
- Null pointers, endless recursion, uncaught exceptions, `exit()` and failed `assert`s stop the cell, not the kernel.
- The Stop button ends an infinite loop and keeps your variables.
- `cin` and `scanf` ask for input. End a cell with `x` (no semicolon) to see its value.

You need an internet connection and about 2 GB of free disk space. You do not need Python or admin rights, except to install the C++ compiler in step 1.

## macOS

**1. Install Apple's C++ compiler.** Open Terminal and run this. If it says the tools are already installed, go on.

```sh
xcode-select --install
```

**2. Download the file and run it.**

```sh
curl -fLO https://raw.githubusercontent.com/yakshaarora2007-sketch/cpp-notebook-setup/main/cpp-notebook.cmd
sh cpp-notebook.cmd
```

Run it with `sh`, as shown. Double-clicking does not work on a Mac.

## Linux

**1. Install a C++ compiler** (g++ 11 or newer).

| System | Command |
|---|---|
| Ubuntu, Debian | `sudo apt install g++ curl` |
| Fedora | `sudo dnf install gcc-c++ curl` |
| Arch | `sudo pacman -S gcc curl` |

**2. Download the file and run it.**

```sh
curl -fLO https://raw.githubusercontent.com/yakshaarora2007-sketch/cpp-notebook-setup/main/cpp-notebook.cmd
sh cpp-notebook.cmd
```

## Windows

**1. Install Microsoft's C++ compiler.** Skip this if you have Visual Studio with "Desktop development with C++". Otherwise open PowerShell and run:

```powershell
winget install Microsoft.VisualStudio.2022.BuildTools --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
```

**2. Download the file and run it.** In PowerShell:

```powershell
curl.exe -fLO https://raw.githubusercontent.com/yakshaarora2007-sketch/cpp-notebook-setup/main/cpp-notebook.cmd
.\cpp-notebook.cmd
```

## Check that it worked

The last lines should say:

```
Done. "C++20 (cpp-notebook)" is installed and passed its test.
```

The installer runs a real notebook before it says this. If the extra features cannot work on your computer, it installs the plain xeus-cpp kernel instead and tells you why.

## Use it in VS Code

1. Install the **Jupyter** extension (by Microsoft).
2. Close and reopen VS Code.
3. Create a file ending in **`.ipynb`**.
4. Click **Select Kernel → Jupyter Kernel → C++20 (cpp-notebook)**.
5. Paste this into a cell and run it:

```cpp
#include <iostream>
using namespace std;

int main() {
    cout << "hello" << endl;
    return 0;
}
```

## Use it in the browser

JupyterLab is included.

| System | Command |
|---|---|
| macOS, Linux | `~/.cpp-notebook/env/bin/jupyter lab` |
| Windows | `C:\cpp-notebook\env\python.exe -m jupyterlab` |

## If something goes wrong

| Problem | What to do |
|---|---|
| "The C++ compiler is missing" | Do step 1 for your system, then run the file again. |
| The download stopped halfway | Run the file again. It continues where it can. |
| The kernel is not in VS Code's list | Close and reopen VS Code, then look under **Select Kernel → Jupyter Kernel**. |
| "The folder already exists and is not from this installer" | Choose another folder; see below. |
| The kernel stops working after a compiler or macOS update | Run the file again. It rebuilds its helper. |
| Anything else | Uninstall, then install again. |

To install in another folder, set `CPP_NOTEBOOK_DIR` first. Avoid spaces in the path.

```sh
CPP_NOTEBOOK_DIR="$HOME/tools/cpp-notebook" sh cpp-notebook.cmd
```

```powershell
$env:CPP_NOTEBOOK_DIR = "D:\cpp-notebook"; .\cpp-notebook.cmd
```

## Uninstall

This removes the install folder and the kernel, and nothing else. If you chose another folder, set `CPP_NOTEBOOK_DIR` again first.

```sh
sh cpp-notebook.cmd uninstall
```

```powershell
.\cpp-notebook.cmd uninstall
```

## Known limits

- Code that badly corrupts memory, such as writing far past the end of an array, can still crash the kernel. Restart it.
- Variables keep their old type after you edit a struct. Run the cell that creates them again.
- `std::format` needs g++ 13 or newer on Linux (Ubuntu 24.04 or later). On Windows it does not compile with Visual Studio's newest compiler (14.52 and later); the Build Tools 2022 command above installs a version where it works.
- Libraries that need linking, such as SDL or Boost.Filesystem, are not set up. Header-only libraries work.

## Tested on

macOS (Apple Silicon and Intel), Ubuntu 22.04 and 24.04 or later (x64 and ARM64), and Windows with Visual Studio 2022 and 2026, with the [automatic tests](https://github.com/yakshaarora2007-sketch/cpp-notebook-setup/actions) in this repository. Other Linux systems should work but are not tested.

`cpp-notebook.cmd` is generated from `src/` by `python build.py`.
