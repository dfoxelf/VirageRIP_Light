<p align="center">
  <img src="docs/assets/viragerip-light-holiday.png" alt="VirageRIP Light wishes you a Merry Christmas and Happy New Year" width="960">
</p>
<h1 align="center">VirageRIP Light</h1>
<p align="center"><strong>Fine-art black-and-white photographic printing on Epson.</strong></p>
<p align="center">Free, open-source Windows software for making exhibition-quality black-and-white prints with Epson photo printers.</p>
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

## What's new in 0.1.20

- **Smoother gradients at 1440 × 1440 dpi.** EvenTone and Hybrid EvenTone could form fine repeating lines in dark areas. VirageRIP now breaks up that pattern when choosing drop sizes, with the same number of print passes.
- **Open TIFF or PDF.** Work with 8- or 16-bit TIFF, or select a PDF page and print it at up to 720 ppi. Zoom the sheet to inspect thin lines before printing.
- **Inspect the dots in a print job.** Open a [generated PRN in the raster viewer](#inspect-the-prn-raster) to see how each ink is used.

[Full release notes](https://github.com/dfoxelf/VirageRIP_Light/releases/tag/v0.1.20)

## Black-and-white printing with control of every ink

VirageRIP Light is for photographers who want to shape how a black-and-white photograph looks on paper. Use an Epson ink set or a dedicated set of gray inks. A set of ink curves controls which inks contribute to each tone, from the brightest highlights to the deepest shadows.

Start with a QuadToneRIP `.quad` file made for your printer, inks and paper. You can blend up to three curve sets and adjust highlights, midtones and shadows separately. For example, give the highlights a warmer tone while keeping the shadows neutral.

## From calibration to the finished print

### Preview the print layout

Open a TIFF or choose a page from a PDF. The layout preview shows where the image sits on the sheet and how close it is to the printable edges. Crop, rotate, scale or move the image, and use the orange marker to see which edge goes into the printer first. TIFF printing supports 8-bit and 16-bit images.

### Calibrate for your paper and inks

In **Calibration**, print a strip for one ink or generate a chart with separate patches for up to ten inks. The patches show how each ink looks on your paper at different amounts. You can turn those measurements into `.quad` curves with [Hendrik Kuhlmann’s MakeQuad](https://www.kuhlmann.at/makequad/description). Then print a grayscale step chart to check how the inks work together.

For repeatable results, keep the paper, resolution, dot pattern and drop-size setting consistent between calibration and the finished print.

### Choose how the ink dots are placed

A printer makes shades of gray with tiny dots. **Ordered** arranges them in a regular screen. **EvenTone** and **Hybrid EvenTone** use the surrounding dots to guide their choices, which can make the dot pattern less noticeable in a smooth sky or a gradual transition into shadow. On supported print modes, you can also fix the drop size to see how that changes the dot pattern.

### Inspect the PRN raster

Choose **File** as the output and enable **Raster preview**. After the job is saved as a PRN, the viewer opens the dot pattern in a separate window. Zoom in to individual dots, show one ink channel at a time and see which drop size is called for at each pixel. This helps you compare dot patterns and spot repeating lines in the print data. Judge the final tone and texture on paper.

## Three ways to print

| Connection | How it works |
| --- | --- |
| **Direct USB** | Send ESC/P2 to an attached Epson printer using Windows USBPRINT. |
| **Direct TCP** | Send ESC/P2 to the printer's IP address using its RAW print port, typically 9100. |
| **Windows RAW queue** | Send the rendered job to an existing Windows printer queue and use the Windows spooler. |

Use the **File** destination to write a PRN for offline checks or later submission. The application can read ink levels and run nozzle checks, head cleaning and cancellation on supported printer and connection combinations.

## Epson printer coverage

The curated catalog contains **53 Epson driver entries**, including ink-set variants, from desktop photo printers to large-format SureColor and Stylus Pro models. It extends the range of printers available for a QuadToneRIP-style workflow with models such as the **Stylus Photo P50** and **Expression Photo XP-750, XP-760, XP-950, XP-960, XP-970, XP-980 and XP-15000**.

It also covers models such as the **SureColor P400, P600, P700, P800 and P900**, the **Stylus Photo R1900, R2400, R2880 and R3000**, and the **Stylus Pro 3880, 4880, 7880 and 9880**. The application shows the catalog available in your build. A compatible profile is specific to the printer's ink layout, media and print mode.

## Download and install

Choose the installer in the [Releases](https://github.com/dfoxelf/VirageRIP_Light/releases) page for your Windows system type.

| Windows PC | Installer |
| --- | --- |
| 64-bit Intel or AMD (**AMD64 / x64**) | `VirageRIP-Light-Setup-x64-<version>.exe` |
| Windows on Arm (**ARM64**) | `VirageRIP-Light-Setup-arm64-<version>.exe` |

Use a supported Windows version for your architecture. Find **System type** under **Settings → System → About**. The installer runs for the current user, adds a Start menu entry and offers a desktop shortcut. It includes the languages bundled with Inno Setup. Choose the application's language separately in its header.

Version 0.1.20 is the first stable release. Hardware validation varies by printer model. The release page lists SHA-256 hashes for both installers.

## First print

1. In **Connection**, choose your exact Epson model and select USB, TCP or an existing Windows RAW queue. Use **Check connection** for a read-only check.
2. In **Layout**, open a TIFF or choose a page from a PDF. Set the scale, position and orientation. Check the preview and the orange paper-feed marker.
3. In **Print**, choose the paper size, media, physical feed and resolution. In **Curves**, load the profile for your printer, ink and paper.
4. Check the placement in **Layout** and print. If you want to examine the dot pattern first, save the job as a PRN and open it in **Raster preview**.

## Build from source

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

## License and credits

VirageRIP Light is maintained by **Alexander Eichhorn** and distributed under GPL-3.0-only. It builds on TirageRIP and Gutenprint and retains upstream copyright and license notices. [License](LICENSE) · [Upstream changes](MODIFICATIONS.txt)
