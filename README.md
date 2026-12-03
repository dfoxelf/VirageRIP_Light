<p align="center">
  <img src="Installer/Assets/VirageRIP-logo-v2.png" alt="VirageRIP logo" width="460">
</p>
<h1 align="center">VirageRIP Light</h1>
<p align="center">A Windows RIP for profile-driven printing and calibration on Epson ESC/P2 printers.</p>
<p align="center">
  <a href="https://github.com/dfoxelf/VirageRIP_Light/releases"><img alt="Release version" src="https://img.shields.io/github/v/release/dfoxelf/VirageRIP_Light?include_prereleases=true&amp;label=release&amp;color=E56F00"></a>
  <a href="https://github.com/dfoxelf/VirageRIP_Light/actions/workflows/windows-build.yml"><img alt="Windows build status" src="https://github.com/dfoxelf/VirageRIP_Light/actions/workflows/windows-build.yml/badge.svg?branch=main"></a>
  <a href="#download-and-install"><img alt="Windows AMD64 and ARM64" src="https://img.shields.io/badge/Windows-AMD64%20%7C%20ARM64-235A92"></a>
  <a href="https://github.com/dfoxelf/VirageRIP_Light/releases"><img alt="Total release asset downloads" src="https://img.shields.io/github/downloads/dfoxelf/VirageRIP_Light/total?label=downloads&amp;color=087F67"></a>
  <a href="LICENSE"><img alt="GPL-3.0-only" src="https://img.shields.io/badge/license-GPL--3.0--only-44546A"></a>
</p>
<p align="center">
  <a href="https://github.com/dfoxelf/VirageRIP_Light/releases"><strong>Download for Windows</strong></a> ·
  <a href="GUI_README_EN.txt">User guide</a> ·
  <a href="GUI_README_RU.txt">Руководство на русском</a>
</p>

## What VirageRIP Light does

- **Print from profiles.** Open 8- or 16-bit grayscale or RGB TIFF, or binary PGM/PPM. Load `.quad`, `.tcp` or `.tiragecurves` profiles. Blend up to three profiles independently in highlights, midtones and shadows, and adjust ink limits and gamma.
- **Place images for print.** Preview the printable area, fit or position the image manually, crop it and set portrait or landscape orientation. The orange marker shows the leading edge for paper feed.
- **Calibrate ink channels.** Print single-channel ramps or RGB channel targets and generate calibration and linearization TIFFs.
- **Connect directly or use a Windows queue.** Send ESC/P2 over USB, TCP or a Windows RAW queue, or write a PRN file. Ink status, nozzle checks, cleaning and cancellation depend on the printer model and connection.
- **Integrate through the CLI.** Use the same engine for automated jobs. Query model capabilities, export PPDs where needed and generate a PRN without opening a printer connection.

## Download and install

Choose the installer in the [Releases](https://github.com/dfoxelf/VirageRIP_Light/releases) page for your Windows system type.

| Windows PC | Installer |
| --- | --- |
| 64-bit Intel or AMD (**AMD64 / x64**) | `VirageRIP-Light-Setup-x64-<version>.exe` |
| Windows on Arm (**ARM64**) | `VirageRIP-Light-Setup-arm64-<version>.exe` |

Use a supported Windows version for your architecture. Find **System type** under **Settings → System → About**. The installer runs for the current user, adds a Start menu entry and offers a desktop shortcut. It includes the languages bundled with Inno Setup. Choose the application's language separately in its header.

**Prerelease:** check the model, paper feed and ink setup before relying on the application for production work. Catalog inclusion does not imply a hardware test on every printer. The release page lists SHA-256 hashes for both installers.

## First print

1. In **Connection**, choose your exact Epson model and select USB, TCP or an existing Windows RAW queue. Use **Check connection** for a read-only check.
2. In **Layout**, open a TIFF and set the scale, position and orientation. Check the preview and the orange paper-feed marker.
3. In **Print**, choose the paper size, media, physical feed and resolution. In **Curves**, load the profile for your printer, ink and paper.
4. To check the setup offline, select **File** as the destination and generate a PRN. For a print, restore the printer destination and use **Log** to inspect the command and transfer progress.

### CLI example

From the installed directory, query the printer catalog and write a P600 calibration PRN to disk.

```powershell
.\virage-models.exe
.\virage-options.exe escp2-p600
.\virage-print.exe --driver escp2-p600 --resolution 720sw --page A6 --slot Standard --fit-page --cal-slot K --input "input.tif" --output "test.prn"
```

For regular profile-driven printing, replace `--cal-slot K` with `--ripCurve1 "paper.quad"`. See the Windows guides for command options, supported input formats and device setup. [English](README_WINDOWS_EN.txt) · [Русский](README_WINDOWS_RU.txt)

## Build from source

Use Windows PowerShell 5.1, CMake 3.24+, Visual Studio with Desktop development with C++ and Windows SDK, and Inno Setup 6.3+. Run the tests on the architecture you build for. For ARM64, install the corresponding MSVC tools.

```powershell
$version = (Get-Content VERSION -Raw).Trim()
.\Build-Windows.ps1 -Version $version -Architecture x64 -SkipPackage
```

Use `-Architecture arm64` for ARM64 and `-CMakeGenerator 'Visual Studio 18 2026'` with Visual Studio 2026. The script runs the native tests, places the runtime in `dist` and creates the installer in `packages`. GitHub Actions runs separate native AMD64 and ARM64 jobs.

## License and credits

VirageRIP Light is maintained by **Alexander Eichhorn** and distributed under GPL-3.0-only. It builds on TirageRIP and Gutenprint and retains upstream copyright and license notices. [License](LICENSE) · [Upstream changes](MODIFICATIONS.txt)
