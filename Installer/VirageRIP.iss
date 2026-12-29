; SPDX-FileCopyrightText: 2026 Alexander Eichhorn
; SPDX-License-Identifier: GPL-3.0-only
#if VER < EncodeVer(6,3,0)
  #error Inno Setup 6.3 or newer is required
#endif
#ifndef RuntimeDir
  #error Build with Build-InnoSetup.ps1
#endif
#ifndef ProjectDir
  #error ProjectDir is required
#endif
#ifndef PackageVersion
  #error PackageVersion is required
#endif
#ifndef NumericVersion
  #error NumericVersion is required
#endif
#ifndef PackageArchitecture
  #error PackageArchitecture is required
#endif
#ifndef LanguagesFile
  #error Build with Build-InnoSetup.ps1 to use the compiler's bundled languages
#endif
#if PackageArchitecture == "arm64"
  #define InstallArchitecture "arm64"
#elif PackageArchitecture == "x64"
  #define InstallArchitecture "x64compatible"
#else
  #error Unsupported payload architecture
#endif
#ifndef AppIdOverride
  #define AppIdOverride "{{D304C328-9E38-4367-9557-A2BC7ABBE251}"
#endif
#ifndef ShortcutName
  #define ShortcutName "VirageRIP Light"
#endif

[Setup]
AppId={#AppIdOverride}
AppName=VirageRIP Light
AppVersion={#PackageVersion}
AppPublisher=Alexander Eichhorn
AppCopyright=Copyright (C) 2026 Alexander Eichhorn; upstream notices retained
VersionInfoVersion={#NumericVersion}
VersionInfoProductVersion={#NumericVersion}
DefaultDirName={localappdata}\Programs\VirageRIP
DefaultGroupName=VirageRIP Light
VersionInfoProductName=VirageRIP Light
DisableProgramGroupPage=no
AllowNoIcons=yes
PrivilegesRequired=lowest
ArchitecturesAllowed={#InstallArchitecture}
ArchitecturesInstallIn64BitMode={#InstallArchitecture}
MinVersion=10.0
WizardStyle=modern
WizardImageFile={#ProjectDir}\Installer\Assets\WizardImage-v2.bmp
WizardSmallImageFile={#ProjectDir}\Installer\Assets\WizardSmallImage-v2.bmp
WizardImageStretch=yes
DisableWelcomePage=no
LanguageDetectionMethod=uilanguage
ShowLanguageDialog=yes
Compression=lzma2
SolidCompression=yes
OutputBaseFilename=VirageRIP-Light-Setup-{#PackageArchitecture}-{#PackageVersion}
SetupIconFile={#ProjectDir}\Installer\VirageRIP-v2.ico
UninstallDisplayIcon={app}\VirageRIP.exe
LicenseFile={#ProjectDir}\LICENSE
CloseApplications=no
RestartApplications=no
UsePreviousTasks=yes
UninstallDisplayName=VirageRIP Light {#PackageVersion}

[Languages]
#include LanguagesFile

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
Type: files; Name: "{app}\VirageRIP.cmd"
Type: files; Name: "{app}\VirageRIP.ico"
Type: files; Name: "{app}\virage-pattern.exe"
Type: files; Name: "{app}\virage-genppd.exe"
Type: files; Name: "{app}\virage-models.exe"
Type: files; Name: "{app}\virage-device.exe"
Type: files; Name: "{app}\Gui\Virage.Device.Client.cs"
Type: files; Name: "{app}\Gui\Virage.Device.Snmp.cs"
Type: files; Name: "{app}\Gui\Virage.Device.Bdc.cs"

[Files]
; RuntimeDir is a verified allowlisted snapshot, never the whole project.
Source: "{#RuntimeDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#ShortcutName}"; Filename: "{app}\VirageRIP.exe"; WorkingDir: "{app}"; IconFilename: "{app}\VirageRIP.exe"
Name: "{group}\{cm:UninstallProgram,VirageRIP Light}"; Filename: "{uninstallexe}"; IconFilename: "{app}\VirageRIP.exe"
Name: "{autodesktop}\{#ShortcutName}"; Filename: "{app}\VirageRIP.exe"; WorkingDir: "{app}"; IconFilename: "{app}\VirageRIP.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\VirageRIP.exe"; WorkingDir: "{app}"; Description: "{cm:LaunchProgram,VirageRIP Light}"; Flags: postinstall nowait skipifsilent

; No driver, queue, service, certificate or file-association changes.
; Inno removes its registered files/shortcuts. User settings at
; %LOCALAPPDATA%\VirageRIP and external profiles remain untouched.
