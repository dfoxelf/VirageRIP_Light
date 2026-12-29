SPDX-FileCopyrightText: 2026 Alexander Eichhorn
SPDX-License-Identifier: GPL-3.0-only

VirageRIP Light GUI — Windows PowerShell 5.1 + WinForms
Updated: 16 November 2026

START AND LANGUAGE
Double-click VirageRIP.exe in the portable dist folder.
The native launcher starts the GUI without allocating a console window. No administrator, Python, Visual Studio or
PowerShell 7 is needed for GUI use. Keep all files in Gui beside the launcher.
Scripts use UTF-8 with BOM; the launcher applies ExecutionPolicy Bypass only
to its own process, without changing the machine policy.
English is the default. Select one of 27 locales in the header; settings are
saved in %LOCALAPPDATA%\VirageRIP\gui.json. Existing settings without a language
entry open in English. Language changes preserve printer/option identifiers.

TABS IN THEIR CURRENT ORDER
1. Layout: Image group at the top (file and raster depth); Layout and printing
   below; page preview and positioning controls on the right.
2. Print: printer model, black ink, medium, resolution, physical feed and size.
3. Curves: up to three profiles, blending, Gamma and Ink Limit.
4. Calibration: single channel or RGB separation chart; calibration limit.
5. Connection: PRN file, TCP, direct USBPRINT or Windows RAW queue.
   Advanced print settings show the selected model's media adjustments.
   Leaving a field at its paper / printer default preserves that setting.
6. Maintenance: head cleaning, nozzle check and A4 tonal test.
7. Log: current-session messages and the generated PowerShell command.

PLACEMENT AND PRINT START
Select TIFF/PGM/PPM in Layout. Portrait/Landscape changes layout orientation
without requiring different physical paper loading. Rotation is an additional
source rotation control. Fit preserves aspect, fits within printable bounds
and centers. Center preserves the current size. Size is a percentage of fitted
size. Dragging changes the actual print position; mouse release keeps the
image in place while the native engine confirms the coordinates.
You can move the image beyond the paper edge. The faded part of the preview
lies outside the printable area. Printing keeps the chosen scale and clips
to the printable area. Flip mirrors left to right in either layout orientation.
Choose Measurement units in Layout: millimeters or inches. The selection
applies to custom paper dimensions, feed X/Y, offsets and patch size.
Physical dimensions stay unchanged when switching units (1 in = 25.4 mm).
The preference is saved; older settings continue to use millimeters.
Left and Top are measured from the top-left corner of the displayed sheet in the selected unit, in both orientations.
Dashed lines show printable bounds. For a normally loaded portrait sheet,
the orange print-start marker is at the top in Portrait and at the right in
Landscape, pointing inward. The thumbnail follows the native image rotation;
Portrait has no additional 180-degree display turn. The input TIFF is unchanged.
The preview is for placement, not an ICC/profile soft proof.
Only a bounded thumbnail is loaded (768-pixel long edge, maximum 1024).
The native engine supplies geometry. A full source-page Bitmap is not loaded.
Older EXEs without preview support show a rebuild notice on the preview page.

RASTER DEPTH
Preserve source depth is the default. 8/16 bits per channel select genuine
row-wise conversion without changing the file: 8->16 multiplies by 257;
16->8 rounds. Expanding an 8-bit file adds no detail. This is input precision,
not the printer's physical dot depth. An older EXE disables manual selection.

PROFILES AND CALIBRATION
Normal printing requires a profile for the printer, ink and paper. Use
.quad/.tcp/.tiragecurves. With Separate highlights/midtones/shadows off,
three linked sliders set one common mixture. With it on, separate H/M/S
groups appear. Each group totals 100%; changes redistribute among active
profiles in 1% steps. Common and split weights are saved independently.
Gamma is -15..15; Ink Limit is -50..50; zero means no adjustment.
Single-channel calibration and RGB charts do not use normal profiles or
those adjustments. Calibration limit 0..100 controls their ink demand.
QUAD/calibration output uses the selected XML resolution's density coefficient
once before dithering; native calibrated Tirage profiles retain device units.
See README_WINDOWS_EN.txt for CLI commands, processing and compatibility limits.

OUTPUT AND STOP
The initial destination is a PRN file. Select another destination in Connection
for real printing. Direct USB uses USBPRINT; a RAW queue must already exist.
TCP uses the entered address and port. Test connection turns green on success:
TCP only connects, USB/queue checks only verify presence. No print data is sent
by these tests. Successful transmission is not mechanical print completion.
Stop RIP requests cooperative cancellation from a supporting engine. Source
reads stop; pending passes, page end and job end are sent through the two
buffers. Remaining copies are skipped. Wait for completion before closing;
the GUI also waits if closed during cancellation. A sheet receives FF under
the driver's feed policy. Already sent dots may print; connection errors do
not guarantee ejection. Stopping PRN generation or an older EXE terminates
the owned process, and a PRN may be incomplete. The log explains that case.


TCP/IP, direct USB and Windows RAW support cooperative cancellation while
the RIP is running. For RAW, the GUI also tracks the exact Windows job ID
and a unique document title. Cancel remains available after transmission
while that job is pending. Windows queue calls run in the background;
only jobs submitted by this GUI session are eligible for deletion.
Deleting a Windows job does not confirm that printer-buffered data stopped.
For a direct USB/TCP job, Cancel remains available after full transmission
and uses the saved destination, even if the connection controls are changed.
USB sends the Epson abort and then USBPRINT Soft Reset. Network cancellation
uses EPSON-CTRL rs/initialize through SNMP v1 on UDP 161 (community public),
and requires the printer's explicit rs:01:OK acknowledgement. No print data,
END4 header, EEPROM write or factory reset is sent by network cancellation.
The direct command affects the printer interface's current buffered work;
it cannot identify one job by a Windows spooler ID. Both direct methods were
physically tested on P600; other models may reject the control request.
The GUI retains the destination after a failed request so Cancel can retry.

UPDATE AND VERIFY WITHOUT RECOMPILING
Run VirageRIP.exe from the source root to see GUI edits without rebuilding.
It loads the interface from Gui and uses the existing runtime in dist.
Edit Gui files in the source project, then install and repackage:
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Update-Gui.ps1 -Update
  .\Package-Windows.ps1 -Package
This refreshes GUI/docs in dist and creates runtime AND source ZIPs in packages.
Full native builds also install GUI/docs and create both ZIPs automatically.
Source-tree checks, no physical printer:
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Gui\Tests\Test-GuiCore.ps1 -RuntimeDirectory "$PWD\dist"
  powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File .\Gui\Start-VirageRIP.ps1 -PreviewSelfTest
  powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File .\Gui\Start-VirageRIP.ps1 -SelfTest
PreviewSelfTest checks native queries, both orientations, marker placement,
asymmetric thumbnail rotation, dragging and language switching. SelfTest adds
file-only profile/channel jobs, sliders and owned-process stop. Tests do not
save user settings. Optional -ReportPath FILE and -ScreenshotPath FILE save
results; -RuntimeDirectory PATH selects a different existing native runtime.
In the portable folder the test launcher can be used without RuntimeDirectory;
the separate Tests directory is supplied in the source archive.

INSTALLER AND SHORTCUTS
Run VirageRIP-Light-Setup-x64-VERSION.exe from packages for a normal per-user
installation. Start menu and optional desktop links launch PowerShell hidden
with the installed GUI and working directory. The installer supplies a
VirageRIP Light icon. Existing GUI preferences and external profiles are preserved.
To build Setup from the current dist without rebuilding native code:
  .\Build-InnoSetup.ps1 -Build
This also refreshes runtime/source ZIPs. Package-Windows.ps1 creates only ZIPs.

STARTUP SPLASH
The ribbon-logo splash opens before modules, XML catalogs and printer options
load. Its animation runs on a separate STA UI thread while the main workspace
initializes. Startup stages follow the saved GUI language. The
splash closes when the main window appears, or on an initialization error.
There is no artificial minimum display time or printer connection at startup.

LOG COMMAND FIELD
The command field wraps long lines and initially uses half of the Log tab.
Drag the horizontal divider to give the command or session log more height.

SYSTEM COLOR THEME
The GUI follows the Windows app theme (light/dark) and high-contrast colors.
Theme detection uses Windows UISettings. A running GUI checks for changes every
two seconds and on activation. Print settings and identifiers are unaffected.
Paper/image preview and the connection-success green retain their meaning.
On Windows 11 the title bar follows the same mode. Common file dialogs and
some native control details are drawn by Windows. No new runtime is required.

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
not as an empty cartridge. RAW queues do not expose this USB interface: select
direct USB for ink readings. No background polling or interleaving with jobs.
Device access, SNMP policy and model support can prevent a reading; lack of
levels does not establish that a cartridge is empty. USB status has been
verified on P600 with all nine cartridges. Physical maintenance needs a
separate print check.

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

MODE INDICATOR
The footer mode indicator is blue for profile printing and amber for calibration.
Colors adapt to Windows light/dark mode; high contrast uses system colors.
The Print frame follows its content height without extra space below the controls.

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

Preview: orange corner handles resize proportionally; white side handles crop. Drag white handles inward to crop or outward to restore. Reset crop restores the trimmed parts at the current image scale; fitting and centering are separate actions. Cropping also applies to printing without rewriting the source TIFF; 8/16-bit files and both orientations are supported.

Flip (mirror) mirrors the cropped image horizontally before rotation. The toggle is saved and applies to printing, preserving tonal values. Reset crop restores the full image and frame together at the current scale, before native layout confirmation.
Input-feed captions come from the model XML text attribute, resolving model inheritance, and are translated into the GUI language. Saved settings and print arguments retain the original name identifier.
Segmented and Segmented New now distinguish tonal profile output from encoded drop fields. After curves, Ink Limit and resolution density, tonal demand selects the smallest capable drop from the model table and computes its coverage. Highlights retain the corresponding original Ordered/Ordered New branch within Segmented; higher demands use explicit drop selection. The whole algorithm is not substituted with Ordered. Low-level encoded RAW16 retains the original drop-field interpretation.
