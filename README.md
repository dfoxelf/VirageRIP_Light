<p align="center">
  <img src="docs/assets/viragerip-light-holiday.png" alt="VirageRIP Light wishes you a Merry Christmas and Happy New Year" width="960">
</p>
<h1 align="center">VirageRIP Light</h1>
<p align="center"><strong>Fine-art black-and-white photographic printing on Epson.</strong></p>
<p align="center">A free, open-source Windows printmaking app for Epson. Shape the tone with measured ink curves and choose how the drops are placed on paper.</p>
<p align="center">
  <a href="https://github.com/dfoxelf/VirageRIP_Light/releases/latest"><img alt="Latest stable release" src="https://img.shields.io/github/v/release/dfoxelf/VirageRIP_Light?label=stable%20release&amp;color=087F67"></a>
  <a href="https://github.com/dfoxelf/VirageRIP_Light/actions/workflows/windows-build.yml"><img alt="Windows build status" src="https://github.com/dfoxelf/VirageRIP_Light/actions/workflows/windows-build.yml/badge.svg?branch=main"></a>
  <a href="#download-and-install"><img alt="Windows AMD64 and ARM64" src="https://img.shields.io/badge/Windows-x64%20%7C%20ARM64-235A92"></a>
  <a href="https://github.com/dfoxelf/VirageRIP_Light/releases"><img alt="Total release asset downloads" src="https://img.shields.io/github/downloads/dfoxelf/VirageRIP_Light/total?label=downloads&amp;color=087F67"></a>
  <a href="LICENSE"><img alt="GPL-3.0-only" src="https://img.shields.io/badge/license-GPL--3.0--only-44546A"></a>
</p>
<p align="center">
  <a href="https://github.com/dfoxelf/VirageRIP_Light/releases/latest"><strong>Download for Windows</strong></a> ·
  <a href="GUI_README_EN.txt">User guide</a> ·
  <a href="GUI_README_RU.txt">Руководство на русском</a>
</p>

![VirageRIP Light 0.1.20 showing the Layout tab, print summary and black-and-white preview](docs/assets/viragerip-light-screenshot.png)

VirageRIP Light is made for photographers and printmakers who want to make black-and-white prints for exhibition, portfolios and editions. It brings page layout, ink curves, calibration and raster inspection together in one Windows application. Use the inks supplied with a supported Epson printer or work with a dedicated set of gray inks.

## Why the dot pattern matters

Look closely at a smooth sky or a long transition into shadow. The tone comes from many small dots, and a repeating arrangement can become visible in an area that should look smooth. The **ink curves** set how much of each ink is requested. **Dithering** determines where the drops go and, in variable-drop modes, which drop sizes are used.

| Dot pattern | When to use it |
| --- | --- |
| **Ordered** | A regular dot screen and a starting point for comparing with a print made using ordered screening. |
| **EvenTone** | Uses the recent dot choices to spread drops more evenly. Try it when the dot texture is visible in smooth areas. |
| **Hybrid EvenTone** | Adds variation to the placement decisions. Try it on smooth gradients and compare the result on your paper. |

With several gray inks in use, the placement also affects how often light and dark dots land on the same spots. When they land in different spots, more of the lighter ink can contribute visibly. On supported print modes, you can select a fixed drop size to compare the texture of different drops.

## What's new in 0.1.20

**Cleaner shadows with EvenTone and Hybrid EvenTone at 1440 × 1440 dpi.** In earlier builds, the choice between two drop sizes could repeat across neighbouring rows, leaving a faint line or checkerboard in a dark gradient. VirageRIP now varies that choice by position to break up the pattern. It uses the same number of print passes. [Full release notes and Windows installers](https://github.com/dfoxelf/VirageRIP_Light/releases/tag/v0.1.20)

## Black-and-white printing with control of every ink

If you have a QuadToneRIP `.quad` file for your printer, ink set and paper, load it in **Curves**. You can blend up to three curve sets, with separate mixtures for the highlights, midtones and shadows. For example, give the highlights a warmer tone while keeping the shadows neutral.

### Calibrate for your paper and inks

In **Calibration**, print a strip for one ink or generate a chart with separate patches for up to ten inks. The patches show how each ink looks on your paper at different amounts. After measuring the chart, create a `.quad` file in a tool such as Hendrik Kuhlmann’s MakeQuad. Print a grayscale step chart with the resulting curves to check how the inks work together from paper white to black. [MakeQuad](https://www.kuhlmann.at/makequad/description)

**Keep the conditions used for calibration.** A change in the paper, resolution, dot pattern or drop-size setting can change the printed tone. If you reuse a curve with different settings, check a small step chart before printing an edition.

## From calibration to the finished print

### Preview the print layout

Open an 8- or 16-bit TIFF or choose a page from a PDF. Crop, rotate, mirror or scale the image on the sheet. The preview shows the printable area, and the orange marker shows which edge feeds first. You can zoom in to check fine lines and the position of the image. PDF pages can be rasterized at up to 720 ppi for printing.

Choose the physical feed and media type for your paper. Depending on the printer, you can also adjust the print-head direction, paper thickness and the gap between the print head and paper.

### Inspect the PRN raster

Choose **File** as the destination and enable **Raster preview**. When the PRN is ready, the dot pattern opens in a separate window. Zoom in to individual dots, show one ink channel at a time and read the drop code under the pointer. To compare two dither settings, look at the same shadow area in each raster and see where the smaller and larger drops land. Judge the final tone and texture on paper.

### Print a digital negative

Use **Negative** to invert a positive image, and mirror it when your contact-printing process calls for it. Use a curve measured for your ink, film and photographic process.

## Three ways to print

| Connection | Choose this when |
| --- | --- |
| **Direct USB** | The printer is connected to this PC by USB. |
| **Direct TCP** | The printer is on your local network and you want to send the job directly to its IP address. |
| **Windows RAW queue** | You want to send the job through an existing Windows printer queue. |

On supported printers and connections, you can check ink levels, run a nozzle check and start head cleaning from VirageRIP.

## Epson printer coverage

The curated catalog contains **53 Epson driver entries**, including ink-set variants, from desktop photo printers to large-format SureColor and Stylus Pro models. It extends the range of printers available for a QuadToneRIP-style workflow with models such as the **Stylus Photo P50** and **Expression Photo XP-750, XP-760, XP-950, XP-960, XP-970, XP-980 and XP-15000**.

It also covers models such as the **SureColor P400, P600, P700, P800 and P900**, the **Stylus Photo R1900, R2400, R2880 and R3000**, and the **Stylus Pro 3880, 4880, 7880, 7890, 9880 and 9890**. The application shows the catalog available in your build. A compatible profile is specific to the printer's ink layout, media and print mode.

## Download and install

Choose the installer in the [Releases](https://github.com/dfoxelf/VirageRIP_Light/releases) page for your Windows system type.

| Windows PC | Installer |
| --- | --- |
| 64-bit Intel or AMD (**AMD64 / x64**) | `VirageRIP-Light-Setup-x64-<version>.exe` |
| Windows on Arm (**ARM64**) | `VirageRIP-Light-Setup-arm64-<version>.exe` |

Use a supported Windows version for your architecture. Find **System type** under **Settings → System → About**. The installer runs for the current user, adds a Start menu entry and offers a desktop shortcut. It includes the languages bundled with Inno Setup. Choose the application's language separately in its header.

Version 0.1.20 is the first stable release. Hardware validation varies by printer model. The release page lists SHA-256 hashes for both installers.

## First print

1. In **Connection**, choose your exact Epson model and how it is connected.
2. In **Layout**, open a TIFF or PDF and set its position and size on the sheet.
3. In **Print**, choose the paper type, feed and resolution. In **Curves**, load the curve made for that setup.
4. Send the job to the printer. For a closer look at the dots, save the job as a PRN and open it in **Raster preview**.

[English user guide](GUI_README_EN.txt) · [Руководство на русском](GUI_README_RU.txt)

## Build from source

<details>
<summary>Build instructions for developers</summary>

| Script | When to use it |
|---|---|
| [Build-Windows.ps1](Build-Windows.ps1) | Compile and test the Windows engine, then stage the application in dist. Creates ZIPs and the installer by default. |
| [Package-Windows.ps1](Package-Windows.ps1) | Create the portable and source ZIPs and SHA-256 checksums from an existing build. Run with `-Package` to recreate the ZIPs from `dist`. |
| [Build-InnoSetup.ps1](Build-InnoSetup.ps1) | Create the Windows Setup.exe installer. Use `-SkipGuiUpdate` to keep the GUI files already in `dist`. |
| [Update-Gui.ps1](Update-Gui.ps1) | Refresh the GUI files in an existing dist directory with `-Update`. |

The build and packaging scripts share version functions in `Version.ps1` and package-file functions in `WindowsPayload.psm1`.

Use Windows PowerShell 5.1, CMake 3.24+, Visual Studio with Desktop development with C++ and Windows SDK, and Inno Setup 6.3+. Run the tests on the architecture you build for. For ARM64, install the corresponding MSVC tools.

```powershell
$version = (Get-Content VERSION -Raw).Trim()
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-Windows.ps1 -Version $version -Architecture x64 -SkipPackage
```

Use `-Architecture arm64` for ARM64 and `-CMakeGenerator 'Visual Studio 18 2026'` with Visual Studio 2026. CMake writes build files to `build/windows-x64` or `build/windows-arm64`. The script runs the native tests, places the runtime in `dist` and creates the installer in `packages`. GitHub Actions runs separate native AMD64 and ARM64 jobs.

Run the commands from the root of the source tree. The execution policy override applies only to the Windows PowerShell process started by each command.

Build an installer using the GUI files already in `dist`:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-InnoSetup.ps1 -SkipGuiUpdate
```

Show the available options and examples:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-Windows.ps1 -Help
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-InnoSetup.ps1 -Help
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Package-Windows.ps1 -Help
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Update-Gui.ps1 -Help
```

</details>

## License and credits

VirageRIP Light is maintained by **Alexander Eichhorn** and distributed under GPL-3.0-only. It builds on TirageRIP and Gutenprint and retains upstream copyright and license notices. [License](LICENSE) · [Upstream changes](MODIFICATIONS.txt)
