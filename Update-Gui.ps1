# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Refreshes the VirageRIP Light GUI in an existing Windows build.

.DESCRIPTION
Copies the GUI scripts, translations, images and guides to the built runtime.
Build-Windows.ps1 runs this step automatically after compiling the engine.

.PARAMETER Destination
Directory containing virage-print.exe. Defaults to dist in the project directory.

.PARAMETER Update
Refreshes the GUI files in the default dist directory.

.PARAMETER Help
Displays this help and exits. You can also use -h, -?, /?, /help or --help.

.EXAMPLE
.\Update-Gui.ps1 -Update
Refreshes the GUI files in the existing dist directory.

.EXAMPLE
.\Update-Gui.ps1 -Destination C:\Builds\VirageRIP\dist
Refreshes the GUI files in the specified runtime directory.
#>
param(
    [string]$Destination = '',
    [switch]$Update,
    [Alias("h", "?")][switch]$Help
)
if ($Help -or ($PSBoundParameters.Count -eq 1 -and $Destination -in "/help", "--help", "/?", "-Help", "-h", "-?")) {
    Get-Help -Name $PSCommandPath -Detailed
    return
}
if ($PSBoundParameters.Count -eq 0 -and $args.Count -eq 0) {
    Write-Output "Help: .\Update-Gui.ps1 -Help (also -h, -?, /?, /help, --help)"
    Write-Output "Refresh the GUI in dist: .\Update-Gui.ps1 -Update"
    return
}
$ErrorActionPreference='Stop'
if(-not $Destination){$Destination=Join-Path $PSScriptRoot 'dist'}
$Destination=[IO.Path]::GetFullPath($Destination)
if(-not(Test-Path -LiteralPath (Join-Path $Destination 'virage-print.exe') -PathType Leaf)){
    throw 'Сначала соберите RIP: в целевом каталоге должен находиться virage-print.exe.'
}
$target=Join-Path $Destination 'Gui'
[void][IO.Directory]::CreateDirectory($target)
foreach($name in @('Start-VirageRIP.ps1','Virage.Gui.Core.psm1','Virage.Gui.PrnPreview.psm1','Virage.Gui.Pdf.psm1','Virage.Gui.Forms.ps1','Virage.Gui.Preview.ps1','Virage.Gui.Localization.psm1','Virage.Gui.Splash.ps1','Virage.Gui.Theme.ps1','english.json','Virage.Gui.Tools.ps1')){
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot ('Gui/'+$name)) -Destination (Join-Path $target $name) -Force
}
# The native utility now uses its standard escputil name.
$obsoleteHelper=Join-Path $Destination 'virage-device.exe'
if(Test-Path -LiteralPath $obsoleteHelper -PathType Leaf){Remove-Item -LiteralPath $obsoleteHelper}
# Remove only the replaced application-owned generator after its successor exists.
if(Test-Path -LiteralPath (Join-Path $Destination 'testpattern.exe') -PathType Leaf){
    $obsoletePattern=Join-Path $Destination 'virage-pattern.exe'
    if(Test-Path -LiteralPath $obsoletePattern -PathType Leaf){Remove-Item -LiteralPath $obsoletePattern}
}
$localeTarget=Join-Path $target 'Locales'
[void][IO.Directory]::CreateDirectory($localeTarget)
$localeCatalog=Get-Content (Join-Path $PSScriptRoot 'Gui/Locales/catalog.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$localeFiles=@('catalog.json','messages.json')+@($localeCatalog.languages|ForEach-Object{$_.code+'.json'})
foreach($name in $localeFiles){Copy-Item -LiteralPath (Join-Path $PSScriptRoot ('Gui/Locales/'+$name)) -Destination (Join-Path $localeTarget $name) -Force}
foreach($name in @('GUI_README_RU.txt','GUI_README_EN.txt','README_WINDOWS_RU.txt','README_WINDOWS_EN.txt')){
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination (Join-Path $Destination $name) -Force
}
# Remove the retired command launcher when installing the native GUI.
$obsoleteCmd=Join-Path $Destination 'VirageRIP.cmd'
if(Test-Path -LiteralPath (Join-Path $Destination 'VirageRIP.exe') -PathType Leaf){
    if(Test-Path -LiteralPath $obsoleteCmd -PathType Leaf){Remove-Item -LiteralPath $obsoleteCmd}
}
# The GUI and installer use the icon embedded in the native launcher.
$obsoleteIcon=Join-Path $Destination 'VirageRIP.ico'
if(Test-Path -LiteralPath (Join-Path $Destination 'VirageRIP.exe') -PathType Leaf){
    if(Test-Path -LiteralPath $obsoleteIcon -PathType Leaf){Remove-Item -LiteralPath $obsoleteIcon}
}
$assetTarget=Join-Path $target 'Assets'
[void][IO.Directory]::CreateDirectory($assetTarget)
foreach($name in @('VirageRIP-logo-v2.png','VirageRIP-logo-v2.png.license','VirageRIP-icon-v2.png','VirageRIP-icon-v2.png.license','VirageRIP-winter.jpg','VirageRIP-winter.jpg.license')){
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot ('Installer/Assets/'+$name)) -Destination (Join-Path $assetTarget $name) -Force
}
Write-Host ('GUI обновлён: '+(Join-Path $Destination 'VirageRIP.exe'))
