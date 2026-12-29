# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Tests the startup splash screen and its cleanup.

.DESCRIPTION
Checks progress updates while the main thread is blocked, the fallback when
the logo is missing, and cleanup during both normal and failed startup.

.PARAMETER LogoPath
Path to the logo used by the splash screen.

.PARAMETER ScreenshotPath
Optional path for a PNG screenshot of the splash screen.

.EXAMPLE
./Gui/Tests/Test-GuiSplash.ps1 -LogoPath ./Installer/Assets/VirageRIP-logo-v2.png
#>

param([string]$LogoPath,[string]$ScreenshotPath='')
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing,System.Windows.Forms
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Theme.ps1')
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Splash.ps1')
$splash=$null
try{
    $splash=Start-VirageSplash -LogoPath $LogoPath -Hidden
    if(-not $splash -or -not $splash.State.Shown){throw 'Splash was not shown'}
    Set-VirageSplashStatus $splash 'catalog'
    $before=$splash.State.Ticks
    # Deliberately do not pump WinForms messages on the calling thread.
    [Threading.Thread]::Sleep(600)
    if($splash.State.Ticks -le $before+3){throw 'Splash froze while main thread was blocked'}
    if($splash.State.DisplayedText -ne 'Loading printers and paper sizes...'){throw 'Status did not update independently'}
    Stop-VirageSplash $splash
    if(-not $splash.State.Closed -or -not $splash.Disposed -or $splash.State.Error){throw ('Normal splash cleanup failed: '+$splash.State.Error)}
    Stop-VirageSplash $splash
    # Missing artwork uses a text fallback. Error unwinding still closes the worker.
    $splash=Start-VirageSplash -LogoPath ($LogoPath+'.missing') -Language ru -Hidden
    if(-not $splash){throw 'Missing-art fallback did not open'}
    try{throw 'Simulated main GUI initialization failure'}catch{Stop-VirageSplash $splash}
    if(-not $splash.State.Closed -or $splash.State.Error){throw 'Failure cleanup left a splash running'}
    [pscustomobject]@{shown=$true;responsiveWhileMainBlocked=$true;statusUpdated=$true;normalCleanup=$true;errorCleanup=$true;missingImageFallback=$true;physicalPrintJobs=0}|ConvertTo-Json
}finally{Stop-VirageSplash $splash}
