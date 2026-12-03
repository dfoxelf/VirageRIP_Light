# VirageRIP Light

VirageRIP Light is a Windows raster image processor for Epson ESC/P2 printers.

## Windows builds

GitHub Actions builds and tests AMD64 and ARM64 on Windows. The workflow retains an Inno Setup installer, a portable ZIP and their SHA-256 files as build artifacts.

For a local build, install CMake, Python 3.13, Visual Studio with Desktop development with C++, and Inno Setup 6.3 or later. Include the MSVC ARM64 tools for an ARM64 build. Run the following in Windows PowerShell, choosing the architecture of the machine running the native tests.

```powershell
./Build-Windows.ps1 -Version (Get-Content VERSION -Raw).Trim() -Architecture x64
```

The script uses the Visual Studio 2022 CMake generator by default. For Visual Studio 2026, pass `-CMakeGenerator 'Visual Studio 18 2026'`. Find the build outputs in `dist` and the installer and portable ZIP in `packages`.

See [the Windows guide](README_WINDOWS_EN.txt) and [the Russian Windows guide](README_WINDOWS_RU.txt) for printer setup.
