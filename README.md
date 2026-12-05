<p align="center">
  <img src="Installer/Assets/VirageRIP-logo-v2.png" alt="VirageRIP logo" width="460">
</p>
<h1 align="center">VirageRIP Light</h1>
<p align="center"><strong>Fine-art black-and-white photographic printing on Epson.</strong></p>
<p align="center">A Windows RIP for museum-quality monochrome prints, measured ink curves and custom gray ink sets.</p>
<p align="center">
  <a href="https://github.com/dfoxelf/VirageRIP_Light/releases"><img alt="Release version" src="https://img.shields.io/github/v/release/dfoxelf/VirageRIP_Light?include_prereleases&amp;label=prerelease&amp;color=087F67"></a>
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

![VirageRIP Light showing the Layout tab and a black-and-white print preview](docs/assets/viragerip-light-screenshot.png)

## Black-and-white printing with control of every ink

VirageRIP Light is designed for photographers and printmakers producing exhibition and archival black-and-white photographs. From the lightest printable highlight to the deepest shadow, a measured profile defines the contribution of each ink for the chosen printer, ink set and paper. You can work with an Epson ink set or a dedicated multi-gray set and build a repeatable workflow around the materials you print on.

Use QuadToneRIP `.quad` profiles for your printer, ink set and paper. Blend up to three profiles across highlights, midtones and shadows to control print toning. For example, use a warmer highlight profile, a neutral midtone profile and a cooler shadow profile in one print. Gamma and ink-limit controls are available for deliberate adjustments.

## From calibration to the finished print

- **Measure each ink.** Generate calibration and linearization TIFFs, print single-channel ramps, or print an RGB-encoded separation target that specifies the ink channel and coverage. Use the measurements to build and refine your curves.
- **Choose the dot pattern.** Ordered, EvenTone and Hybrid EvenTone are available, along with other patterns exposed by the selected model. Keep the pattern, resolution and media settings consistent between your calibration target and the final print.
- **Keep the detail in 16-bit grayscale.** The engine reads 8- or 16-bit TIFF and streams raster rows during printing. The application's preview lets you position, crop, mirror and scale the image within the printer's actual printable area.
- **Set up the sheet and feed.** Select an actual paper path, paper size, media and resolution for the printer. Use the orange marker in the preview to see which edge feeds first in portrait or landscape.

## Three ways to print

| Connection | How it works |
| --- | --- |
| **Direct USB** | Send ESC/P2 to an attached Epson printer using Windows USBPRINT. |
| **Direct TCP** | Send ESC/P2 to the printer's IP address using its RAW print port, typically 9100. |
| **Windows RAW queue** | Send the rendered job to an existing Windows printer queue and use the Windows spooler. |

Use the **File** destination to write a PRN for offline checks or later submission. The application can read ink levels and run nozzle checks, head cleaning and cancellation on supported printer and connection combinations.

## Epson printer coverage

The curated catalog contains **53 Epson driver entries**, including ink-set variants, from desktop photo printers to large-format SureColor and Stylus Pro models. It extends the range of printers available for a QuadToneRIP-style workflow with models such as the **Stylus Photo P50** and **Expression Photo XP-750, XP-760, XP-950, XP-960, XP-970, XP-980 and XP-15000**.

It also covers models such as the **SureColor P400, P600, P700, P800 and P900**, the **Stylus Photo R1900, R2400, R2880 and R3000**, and the **Stylus Pro 3880, 4880, 7880 and 9880**. The application and `virage-models.exe` show the catalog available in your build. A compatible profile is specific to the printer's ink layout, media and print mode.

## Download and install

Choose the installer in the [Releases](https://github.com/dfoxelf/VirageRIP_Light/releases) page for your Windows system type.

| Windows PC | Installer |
| --- | --- |
| 64-bit Intel or AMD (**AMD64 / x64**) | `VirageRIP-Light-Setup-x64-<version>.exe` |
| Windows on Arm (**ARM64**) | `VirageRIP-Light-Setup-arm64-<version>.exe` |

Use a supported Windows version for your architecture. Find **System type** under **Settings → System → About**. The installer runs for the current user, adds a Start menu entry and offers a desktop shortcut. It includes the languages bundled with Inno Setup. Choose the application's language separately in its header.

The first release is a prerelease. Check your printer, paper path and ink set before a production print. Hardware validation varies by model. The release page lists SHA-256 hashes for both installers.

## First print

1. In **Connection**, choose your exact Epson model and select USB, TCP or an existing Windows RAW queue. Use **Check connection** for a read-only check.
2. In **Layout**, open a TIFF and set the scale, position and orientation. Check the preview and the orange paper-feed marker.
3. In **Print**, choose the paper size, media, physical feed and resolution. In **Curves**, load the profile for your printer, ink and paper.
4. To check the setup offline, select **File** as the destination and generate a PRN. For a print, restore the printer destination and use **Log** to inspect the command and transfer progress.

### CLI and integration

The Windows app and the CLI use the same print engine and XML catalog. MQPrint reads model IDs from `xml/printers/escp2.xml` and uses the accompanying XML data for paper, media and feed. Use `--list-options` to query the print engine's choices for a model, or write a job to disk before connecting a printer.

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
