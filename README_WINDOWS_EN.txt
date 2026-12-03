SPDX-FileCopyrightText: 2026 Alexander Eichhorn
SPDX-License-Identifier: GPL-3.0-only

VirageRIP Light — Windows x64
Updated: 15 November 2026

PACKAGES AND STARTUP
VirageRIP-Light-Setup-x64-VERSION.exe is the Inno Setup installer. It installs for
the current user in %LOCALAPPDATA%\Programs\VirageRIP, adds a Start menu
entry, and offers an optional desktop shortcut. Administrator rights are
not required. English/Russian installer languages are available; GUI language
is selected separately in the application. Windows 10+ x64-compatible OS
is required. Uninstall removes registered application files and shortcuts,
preserving user settings and external profiles.

VirageRIP-Light-Windows-x64-VERSION.zip is the portable program. Extract the VirageRIP-Light folder
and start VirageRIP.exe. Keep Gui, xml and licenses beside the EXEs. No Python,
CUPS or Visual Studio is needed to run them. The GUI uses Windows PowerShell
5.1 and WinForms, not PowerShell 7. English is the default; the header's
language selector supports 27 locales and saves your choice. See GUI_README_EN.txt.

VirageRIP-Light-source-VERSION.zip contains Core, Gui, LICENSES, Packaging and root
build scripts in VirageRIP-Light-source. Core includes original XML, tests and
vendored libtiff/zlib sources. No .venv, dist, packages or compiled EXEs are
included. Build the sources to create dist. Each ZIP has a .zip.sha256 sidecar
and SHA256SUMS.txt inside. SOURCE_PACKAGE_INFO.json identifies source selection.
The actual installed version is reported by .\virage-print.exe --version.

TOOLS
virage-print.exe renders TIFF/PGM/PPM and streams to one destination.
virage-submit.exe sends existing PRN or binary stdin without rendering.
virage-curves.exe imports, dumps and validates .quad/.tcp/.tiragecurves.
virage-models.exe lists XML models; virage-options.exe DRIVER lists options.
virage-genppd.exe optionally exports PPD; neither GUI nor printing needs PPD.
virage-unprint.exe is a diagnostic ESC/P2 decoder with incomplete dialect
coverage. Its help is -h, not --help.

READ-ONLY CATALOG COMMANDS (run from the portable folder or source-tree dist)
  $env:STP_DATA_PATH = Join-Path $PWD.Path 'xml'
  .\virage-models.exe
  .\virage-options.exe escp2-p600
  .\virage-print.exe --driver escp2-p600 --list-options
  .\virage-print.exe --driver escp2-p600 --resolution 2880x1440sw --mode-info
  .\virage-submit.exe --list-usb
  .\virage-submit.exe --list-printers
XML supplies capabilities. Use available physical feeds and exact resolution
IDs. The curated catalog has 42 driver IDs / 108 head variants; this does not
mean every listed printer has been hardware-tested.

P600 FILE TEST — NO PHYSICAL PRINTING
Substitute your input path:
  .\virage-print.exe --driver escp2-p600 --resolution 2880x1440sw --page A6 --slot Standard --black Installed --fit-page --cal-slot K --input "input.tif" --output "test.prn"
--cal-slot K is single-channel calibration. For a normal multi-ink print,
replace it with --ripCurve1 "paper.quad" for the printer, ink and medium.

DESTINATIONS AND PRINTING
Select exactly one: --output FILE, --usb SELECTOR, --printer QUEUE, or
--host ADDRESS [--port 9100]. Example of a real profiled USB print:
  .\virage-print.exe --driver escp2-p600 --resolution 2880x1440sw --page A6 --slot Standard --black Installed --fit-page --ripCurve1 "paper.quad" --input "input.tif" --usb "SC-P600 Series"
Direct USB uses Windows USBPRINT/usbprint.sys; no Epson rendering driver or
queue is needed. Use the exact listed path if a device name is ambiguous.
--printer "EPSON SC-P600 Series" uses an existing Windows RAW queue, usually
created by the vendor driver. Its own spooling policy can delay printing.
For TCP, replace ADDRESS with your printer's address. --black Installed
preserves installed black; Photo/Matte explicitly select a supported ink set.
Send a previously generated PRN:
  .\virage-submit.exe --input "test.prn" --usb "SC-P600 Series"
--dry-run with a named input checks it without opening the device. --input -
reads binary stdin; --output - writes binary stdout. PowerShell 5 text
pipelines can corrupt binary data; use a binary-capable caller.

INPUT, PRECISION AND STREAMING
TIFF/TIF: unsigned Gray/RGB 8/16-bit, strips/tiles, separate planes, BigTIFF,
little/big endian; uncompressed, LZW, Deflate and PackBits. Declared alpha is
composited onto white at source precision. Orientations 1..4 are accepted;
rotate 5..8 before use. CMYK/Lab/palette/float and multi-page TIFF are rejected.
PNG/JPEG/PDF input is not implemented. PGM (P5) is binary gray; PPM (P6) is
binary RGB. These are useful for tests; TIFF requires no conversion to them.
--raster-depth auto|8|16 controls input samples. Auto preserves source depth;
8->16 multiplies by 257; 16->8 rounds. This does not add detail to an 8-bit
source or change hardware dot depth. ColorModel QTRIP selects 8-bit input;
QTRIP16 selects 16-bit. Embedded ICC is not automatically applied; existing
RGB-to-gray demand uses G, not an ICC conversion.
Reading is row/tile based, without a full-page bitmap or page spool. There
are two 256 KiB output buffers by default. --buffer-kib 4..16384 changes each
buffer, --prefill-buffers 1|2 changes initial fill. Bounded TIFF/rotation caches
and Gutenprint pass buffers add memory beyond the 512 KiB output capacity.

LAYOUT
--page A6 selects a named size; --page WIDTHxHEIGHT uses points (72 per inch).
--fit-page preserves aspect, centers within actual printable bounds and
chooses 0/90 degrees. --rotate 0 or 90 overrides it; auto requires fitting.
--left/--top use points from the physical sheet's top-left. Explicit anchors
disable centering on that axis and constrain the remaining fit area.
By default, --dpi sets source pixel pitch (360 ppi when omitted).
Use --scaling 100 to print at the TIFF's original physical size, or
--scaling 75 to print at 75% of that width and height. --scale-percent
is the QTR-compatible alias. Scaling reads both TIFF resolution tags
and supports inches and centimeters. Use it without --dpi, --fit-page
or --resample. Use --layout-info to query the resulting dimensions.
Legacy --resample is ignored with --fit-page. Rotation uses at most 256 rows /
8 MiB plus one source row; compressed files can be slower due to rereading.
GUI Portrait/Landscape are not a CLI --portrait alias. --preview FILE.bmp and
--layout-info are queries without a print destination; they are not soft proofs.

PROFILES, BLENDING AND CALIBRATION
--ripCurve1/2/3 accept .quad/.tcp/.tiragecurves; - means unused. --profile-dir
DIR resolves names. H/M/S mean highlights/midtones/shadows; each region's
three weights total 100. Defaults: profile 1 at 100/100/100, others at zero.
For warm highlights, neutral midtones and cool shadows, use:
  --ripCurve1 "warm.quad" --ripCurve2 "neutral.quad" --ripCurve3 "cool.quad" --ripBlend1H 100 --ripBlend1M 0 --ripBlend1S 0 --ripBlend2H 0 --ripBlend2M 100 --ripBlend2S 0 --ripBlend3H 0 --ripBlend3M 0 --ripBlend3S 100
Append those arguments to a normal print command instead of --cal-slot.
--ripGamma -15..15 and --ripLimit -50..50 are integers, default 0. Limit -20
means multiplication by 0.8. Order: blend, ink limit, gamma. Tables are prepared
before printing. --export-profile FILE saves the result; omit --input for
export only. Incompatible profile/head metadata is rejected. --strict checks
profile mode. --copies 1..999 rereads the source; --title sets the job title.
--cal-slot NAME prints one channel; --cal-image / ColorModel QTCAL reads an
RGB channel chart. --ripCalLimit 0..100 is separate calibration ink demand.
--k changes gray polarity, not cartridge selection. --dump-luts FILE saves LUTs.
QUAD/calibration output is multiplied once by the selected XML escp2_density
after LUT/limit processing, before dithering. P600 2880x1440sw uses 0.1848:
20000 becomes 3696. Native calibrated Tirage profiles / RAW16 retain device
units; exported QUAD retains sourceFormat=quad. Log: INK mode_density=... .

ALIASES AND COMPATIBILITY
--PRINTER QuadP600 = --driver escp2-p600; --Pagesize/--PageSize = --page;
--Resolution 2880 resolves 2880x1440 through XML; --MediaType = --media;
--ripFeed Sheet = --slot Standard; --RipSpeed lospeed/hispeed selects
Unidirectional/Bidirectional; --RipBlack = --black; --stpDither = --dither;
--scale-to-fit yes = --fit-page. --PRINTER is a model, --printer is a queue.
QTR-style names do not establish full QTR equivalence. Its five positional
filter arguments, portrait/scale-percent/topmargin/leftmargin syntax,
special super modes and complete ICC/profile-generation workflow are not
reproduced. Printer capabilities and mechanics remain XML based.

CANCELLATION
GUI Stop RIP signals its own job. Source reads stop; pending passes, page
termination and job end drain through the existing buffers. Remaining copies
are skipped. Sheet feeds receive FF; roll/cutter rules follow the selected
feed. Already transmitted dots may still print. A transport failure cannot
guarantee mechanical ejection. PRN-file stop and older EXEs terminate the
process; the file may be incomplete. Ctrl+C does not guarantee sheet ejection.

BUILD, VERIFY AND PACKAGE (from the source archive's root)
Requires Visual Studio 2022 C++ tools, Windows SDK, CMake >=3.24, Python
and Inno Setup >=6.3 for the default installer build.
Pinned TIFF test packages require Python >=3.12; verified here with 3.14.7.
  python -m venv .venv
  .\.venv\Scripts\python.exe -m pip install -r .\Core\tests\windows\requirements-tests.txt
  .\Build-Windows.ps1 -VerifyStreams -VerifyTiff -VerifyLayout -VerifyAliases -VerifyProfiles
The local .venv is preferred; -PythonExecutable PATH overrides it. Required
test imports are checked before compilation. The generator is Visual Studio,
not Ninja. CMake source is Core; installation is dist. The build directory is
normally %TEMP%\VirageRIP-build; another checkout gets a path-specific folder
instead of overwriting its cache. The chosen directory is printed.
Reports are in its Testing and *-results directories, not in the portable ZIP.
Verification uses files/loopback receivers, not physical printers.
Successful builds create runtime/source ZIPs AND the Inno Setup EXE, each
with a SHA-256 sidecar, in packages. Package an existing dist without compiling:
  .\Package-Windows.ps1
-SkipPackage on Build-Windows.ps1 disables ZIPs; -SkipInstaller disables Setup. The source allowlist
is Core/packaging/windows/source-package-files.json. Archived bytes are SHA-256 checked;
environments, previous ZIPs and build outputs are excluded. Standalone
packaging requires an existing dist. Update GUI/docs without compilation:
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Gui.ps1
Then run Package-Windows.ps1 again. See GUI_README_EN.txt for GUI-only tests.

LICENSES
Our contributions: Copyright 2026 Alexander Eichhorn, GPL-3.0-only.
Upstream and third-party authorship/licenses are retained. See LICENSE,
LICENSE_WINDOWS.txt, Core/AUTHORS, LICENSES and runtime licenses.
This is a derived Windows development port, not an official upstream release.

REPACKAGING AN EXISTING BUILD WITH INNO SETUP
  .\Build-InnoSetup.ps1 -SkipRuntimeUpdate
This snapshots and SHA-256 checks an existing dist, compiles
Installer/VirageRIP.iss, and refreshes both ZIPs at the existing version.
With no version or paths specified, Build-InnoSetup.ps1 starts a full build
and assigns a new version. ISCC.exe is found in
Inno Setup 6 or PATH; override it with -ISCCPath "C:\path\ISCC.exe".
-Distribution PATH selects an existing runtime, -OutputDirectory PATH selects
Setup output, -SkipPackage leaves ZIPs untouched, -SkipRuntimeUpdate packages
the supplied runtime as-is. -CheckCompilerOnly checks compiler availability.
Optional -VerifyInstaller tests isolated per-user install/upgrade/uninstall,
Start/desktop links and the installed GUI. It temporarily creates/removes
uniquely named test shortcuts and registration; it does not print or install
a production copy. Test reports/payload snapshots remain in system TEMP.
The same -VerifyInstaller switch is available on Build-Windows.ps1.
Run the finished Setup EXE to perform the normal installation. No driver,
print queue, certificate, service, PATH or file-association changes are made.
The icon's source is Installer/Generate-Icon.ps1; Installer is in source ZIP.

GUI LOCALIZATION AND STARTUP
The GUI offers the same 27 locales as PyToneRIP: English (US and UK), Bulgarian,
Croatian, Czech, Danish, Dutch, Estonian, Finnish, German, Greek, Hungarian,
Irish, French, Italian, Latvian, Lithuanian, Maltese, Polish, Portuguese
(Portugal), Romanian, Slovak, Slovenian, Spanish, Swedish, Russian, Ukrainian.
English (US) remains the default. Existing en/ru preferences are migrated to
en-US/ru-RU. Language names remain in their native form. Resource identities,
printer/CLI identifiers and numeric print settings are independent of UI text.
All translations are stored locally: there is no translation service at runtime.
Print terminology and photographic tone ranges have explicit editorial overrides;
see Gui/Locales/terminology-review.json in the source package for review scope.
The main-window VirageRIP Light wordmark uses one full-word layout in brand colors.
The main window uses the standard application message loop; activation is handed
over before closing the splash and completed on the main UI thread afterward.
Windows foreground-activation rules still apply if the user changes applications.
The installer wizard remains English/Russian; its language is independent of GUI.

INK STATUS, MAINTENANCE AND TARGETS
Connection: Test connection is beside the output-method selector. Read ink
levels is a separate, read-only operation. TCP uses SNMP public (v1/v2c,
UDP 161), first Epson BDC, then Printer-MIB supplies. Direct USB uses a bounded
IEEE 1284.4 EPSON-CTRL query and parses BDC ink records. Unknown is shown as --,
not as an empty cartridge. Windows RAW queues have a separate status route through Windows BiDi:
  escputil.exe --status-queue "EPSON SC-P600 Series" --model escp2-p600
This new option prints readable text by default; --json requests JSON.
The traditional form also works: --ink-level --printer-name "QUEUE" [--json].
The GUI passes the selected queue, model and --json automatically.
Standard consumables are queried first. Official Epson drivers can supply
their own status monitor and installed status profile. This route never opens
direct USB or SNMP and never creates a print job. Wait for Windows to finish
discovering a printer after power-on. A system class driver without a status
schema cannot provide ink levels through this route merely because the device
commands are known. Cartridge counts and commands are not tied to P600.
ST2 and legacy IQ replies are supported; IQ channels are labeled from the
selected model only when the reported count matches the catalog.
P600 queue status was verified after a printer restart without a new print job,
returning all nine levels. The installed 3880 profile was checked statically;
3880 and other models have not been verified on hardware. Epson queue status
is blocked while jobs are queued. Unknown levels remain --; unavailable data
does not mean an empty cartridge. Physical maintenance needs a separate check.

Maintenance provides one standard head-cleaning cycle, the firmware nozzle
check and an A4 tonal test page. Physical maintenance requires confirmation.
Load blank A4 paper for the nozzle/test page. Cleaning uses ink and cannot be
cancelled after the printer accepts it. Use an idle printer. The audited P600
CH/NC commands and session framing follow ReferenceDriver. Maintenance on
other models remains unavailable until their command profiles are verified. File output saves the command
without opening a printer. Physical submission uses existing virage-submit
and the selected TCP, USB or RAW destination. A tonal test uses one A4 sheet,
the current paper/feed/resolution and selected curve profiles; a curve is
required. Its bottom 21-step, continuous and 51-step strips all run dark-to-light.
The test is an original generated target, not a copy of a third-party image.

Calibration starts with Generate calibration target and ends with Generate
linearization patches. RGB targets offer 1..10 channels, 360/720 DPI,
separators, numbers and channel names. R/B contain exact ink-selector codes;
G contains 16-bit ink coverage. No ICC conversion should be applied. Names
K,C,M,Y,LC,LM,LK,LLK follow logical selector order, not cartridge positions;
INK9/INK10 are deliberately generic and depend on the selected head mapping.
The chart prints in RGB calibration mode, independently of profile curves.
Ink Limit is a 0..100% slider; Curves has its separate -50..+50% slider.

Linearization creates 21/51/101/128/256 grayscale patches with exact 8..15 mm
patch size, optional identifiers and reverse order. TIFF dimensions follow
the content. The 21-patch default is one strip; choose rotation, paper or
columns to fit it without changing patch sizes. The initial marker preserves
the zero-ink patch's full measurement area. RGB targets use the cyan selector
background, compact rows and a leading separator.
Generated targets load into Layout at 16 bits and actual size, one copy.
The selected paper is preserved; the GUI tries 0/90-degree rotation through
read-only native layout queries. No automatic fit is applied. Header, title
and note are optional; printed text is ASCII, using an embedded vector font.
testpattern.exe handles both scenario files (.tp) and preset TIFF targets.
It renders scanlines with existing static libtiff and a bounded glyph cache;
no full-page bitmap, font download, system font dependency or runtime Python.
See TESTPATTERN_RU.txt and patterns/*.tp for the language and examples.

CLI examples (no physical printing):
.\testpattern.exe --type calibration --channels 8 --dpi 360 --separators 1 --numbers 1 --names 1 --output C:\Targets\ink-chart.tif
.\testpattern.exe --type linearization --steps 51 --patch-mm 10 --dpi 720 --numbers 1 --output C:\Targets\linear-51.tif
.\testpattern.exe --type test --dpi 360 --output C:\Targets\tonal-A4.tif
Read-only device query (select an idle printer):
.\escputil.exe --status-usb "SC-P600 Series"
This returns decoded ink levels as JSON through the native protocol helper.

CHOOSING THE BUILD VERSION
A default run of Build-Windows.ps1 or Build-InnoSetup.ps1 increments the
patch number in VERSION, for example 0.1.5 → 0.1.6 → 0.1.7. The number is
reserved before compilation, so a failed attempt may leave a gap.
The EXE, ZIP archives and installer share this version.

To build an exact version:
  .\Build-Windows.ps1 -Version "1.0.0-rc.1"
The -Version parameter leaves the VERSION counter alone. To change the
version series, edit VERSION and keep it in numeric major.minor.patch form.

To repackage an existing dist at its current version:
  .\Build-InnoSetup.ps1 -SkipRuntimeUpdate
  .\Package-Windows.ps1
Both commands accept -Version to check the existing EXE. Build-InnoSetup.ps1
also uses the existing EXE when given an explicit version, distribution path
or output directory.

NATIVE ESCPUTIL / D4 STATUS AND MAINTENANCE
The GUI no longer loads Virage.Device.*.cs. All status protocol work is in
native C, using the existing escputil/d4lib module and Windows I/O callbacks.
Windows now compiles the original src/escputil/escputil.c, including its
command dispatch, model lookup, maintenance and extended-information functions.
The native utility is escputil.exe. The GUI calls this same executable.
src/escputil/escputil-win32.c supplies OS I/O only. JSON is returned to
PowerShell. The duplicate Windows command frontend has been removed.
Legacy -i/-s/-d/-e/-n/-c/-a/-M options remain in the original utility.
Only read-only status/identification and the P600 nozzle sequence have been
verified on hardware. Alignment and cleaning were not run on hardware. Ink-level reset is
not supported by this printer catalog and is excluded from the utility.
The P600 nozzle sequence printed its pattern and ejected the sheet over USB.
USB status opens the IEEE 1284.4 EPSON-CTRL channel, exchanges credit, sends
the status request inside a data packet and closes the channel/session.
The Windows receive adapter buffers a complete USB transfer before d4lib
reads its header and payload. This avoids short-buffer USBPRINT errors.
Never write the ASCII st request directly to a USB print stream: it can print
literal characters and leave a page pending. No unframed fallback is used.
SNMP is native C as well (Epson BDC, then Printer-MIB). Unknown levels stay --.
Common builders/decoders are reusable through src/escputil/escputil-core.h;
the d4lib session itself is serialized per helper process.

P600 maintenance follows the ReferenceDriver command/session format: JS,
one model-specific NC record, remote exit, form feed, then LD/JE termination.
VI and NC(00 10) are not added to this model's reference sequence. Cleaning
has its own CH command and does not add a form feed. Nozzle payload: 85 bytes;
cleaning payload: 84 bytes. GUI maintenance rejects other models until
their command profiles are audited; ordinary printing is unaffected. The
original CLI retains legacy commands, which have not been audited on Windows
for other models.
Validate the physical result before treating a successful send as a completed
nozzle check. Transport/protocol tests use local emulators, not print jobs.
Maintenance errors include the native tool output. Per-operation diagnostics
are private files in %LOCALAPPDATA%\VirageRIP\Logs.

Read-only / file-only examples:
  .\escputil.exe --status-usb "SC-P600 Series"
  .\escputil.exe --status-tcp 192.168.1.100
  .\escputil.exe --emit-maintenance nozzle --model escp2-p600
The last command only emits hexadecimal command bytes. It opens no printer.

Original escputil command examples under Windows:
  .\escputil.exe --list-models
  .\escputil.exe -q -s --usb "SC-P600 Series" --json
  .\escputil.exe -q -d -S --usb "SC-P600 Series"
  .\escputil.exe -q -n -m escp2-p600 --output nozzle.prn
The last command writes a file only. To send one nozzle check, replace
--output nozzle.prn with --usb "SC-P600 Series" after loading A4 paper.
Do not use maintenance options to request read-only status.


WINDOWS DEVICE STATUS UPDATE
escputil --help is platform-specific. --raw-device/-r selects USBPRINT on
Windows, --list-usb lists available selectors, and a destination is explicit.
Ink-level reset is unsupported for this catalog. Its historical request code
is removed; legacy reset options fail before printer access.
Ink meters are static colored panels, including V/Violet, with percentages
and -- for unknown levels. Their fill does not use a Windows progress control.
Network reads prefer a complete known Epson BDC reply. Unknown ink kinds or
short lists trigger Printer-MIB supplies and colorant-name queries. A less
complete table does not replace the existing BDC levels. Model XML raw layouts
provide a channel-count lower bound when ChannelNames is absent.
This fallback follows the companion frontend's working network strategy and
is covered by local SNMP fixtures, including Violet and incomplete tables.
P700/P900 USB status has not been physically verified. No raw USB ink-kind code
for Violet is guessed from its printing channel code.

Pattern generator: testpattern.exe; see TESTPATTERN_RU.txt and patterns/*.tp.
TIFF targets are cropped to content. Embedded Latin/digit/ASCII font; no font files.
GUI generation preserves actual patch size and the selected paper. Header/note are optional.

CONSOLE-FREE GUI START
VirageRIP.exe is the native GUI launcher with the product icon. It locates
the adjacent Gui directory and starts Windows PowerShell in STA using
CreateProcessW and CREATE_NO_WINDOW. No additional runtime is required.
Desktop/Start menu shortcuts use this EXE; virage-print.exe remains the CLI
print engine. Start the GUI with VirageRIP.exe or its desktop/Start menu shortcut.
Diagnostics: VirageRIP.exe --wait -PreviewSelfTest -ReportPath PATH waits for
the GUI and returns its exit status. Normal startup returns immediately.

Compatibility PPD export for an existing GUI:
  virage-genppd.exe --driver escp2-p600 --format qtr --output QuadP600.ppd
This is GUI option metadata, not a replacement CUPS/QTR driver. Normalize
Resolution via TirageResolutionMap and super passes via VirageBandEnhancementMap;
use VirageFeedMap for ripFeed. Default --format native remains unchanged.

DIRECT PRINT CANCELLATION
  escputil.exe -q --cancel-print --usb "SC-P600 Series" --model escp2-p600
  escputil.exe -q --cancel-print --host PRINTER_IP --model escp2-p600
USB uses USBPRINT Soft Reset; network uses the printer's acknowledged
EPSON-CTRL initialize request over SNMP v1/public/UDP 161. The model is
optional. No official Epson driver is required for these two direct methods.
The GUI keeps Cancel available after transmission and remembers that job's
destination. RAW cancellation uses the exact tracked Windows queue job ID.
USB and network cancellation after full delivery were physically verified on
P600. Other models are not hardware-verified. A successful request does not
undo ink already printed. Direct cancellation is interface-wide.
