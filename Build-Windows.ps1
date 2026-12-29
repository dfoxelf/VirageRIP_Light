# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

<#
.SYNOPSIS
Builds VirageRIP Light for Windows.

.DESCRIPTION
Compiles the Release build under build/windows-x64 or build/windows-arm64,
runs native tests and updates dist.
By default it also creates the ZIP package and Inno Setup installer.

.PARAMETER Version
Build version, for example 0.1.17 or 0.1.17-rc.1. Omit to generate the next version.

.PARAMETER Architecture
Target architecture: x64 (default) or arm64.

.PARAMETER CMakeGenerator
CMake generator. Defaults to Visual Studio 17 2022.

.PARAMETER SkipPackage
Skips the ZIP package.

.PARAMETER SkipInstaller
Skips the installer and the Inno Setup compiler check.

.PARAMETER ISCCPath
Path to ISCC.exe. Omit to let the script locate Inno Setup.

.PARAMETER Build
Starts the build. Use this switch to build with all default settings.

.PARAMETER Help
Displays this help and exits. You can also use -h, -?, /?, /help or --help.

.EXAMPLE
.\Build-Windows.ps1 -Build
Builds x64 and creates both the ZIP package and installer.

.EXAMPLE
.\Build-Windows.ps1 -Architecture arm64 -SkipPackage -SkipInstaller
Builds ARM64 and updates dist without packaging.
#>
param(
    [string]$Version = '',
    [ValidateSet('x64','arm64')][string]$Architecture = 'x64',
    [string]$CMakeGenerator = 'Visual Studio 17 2022',
    [switch]$SkipPackage,
    [switch]$SkipInstaller,
    [string]$ISCCPath='',
    [switch]$Build,
    [Alias("h", "?")][switch]$Help
)
if ($Help -or ($PSBoundParameters.Count -eq 1 -and $Version -in "/help", "--help", "/?", "-Help", "-h", "-?")) {
    Get-Help -Name $PSCommandPath -Detailed
    return
}
if ($PSBoundParameters.Count -eq 0 -and $args.Count -eq 0) {
    Write-Output "Help: .\Build-Windows.ps1 -Help (also -h, -?, /?, /help, --help)"
    Write-Output "Build with default settings: .\Build-Windows.ps1 -Build"
    return
}

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Version.ps1')
$buildDirectory=Join-Path $PSScriptRoot 'build'
[void][IO.Directory]::CreateDirectory($buildDirectory)
try{
    $buildLock=[IO.File]::Open((Join-Path $buildDirectory 'windows-build.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::Write,[IO.FileShare]::None)
}catch [IO.IOException]{
    throw ('Could not lock this checkout for a Windows build. '+$_.Exception.Message)
}
try{
    $sourceRoot = Join-Path $PSScriptRoot 'Core'
    $buildRoot = Join-Path $buildDirectory ('windows-' + $Architecture.ToLowerInvariant())
    $distRoot = Join-Path $PSScriptRoot 'dist'
    Write-Host ('Build directory: '+$buildRoot)

    if(-not $SkipInstaller){& (Join-Path $PSScriptRoot 'Build-InnoSetup.ps1') -ISCCPath $ISCCPath -CheckCompilerOnly}
    $cmake = (Get-Command cmake.exe -ErrorAction Stop).Source
    $Version=if($Version){Get-VirageBuildVersion -ProjectDirectory $PSScriptRoot -Version $Version}else{New-VirageBuildVersion -ProjectDirectory $PSScriptRoot}
    Write-Host ('Build version: '+$Version)
    $platform = if($Architecture -eq 'arm64'){'ARM64'}else{'x64'}
    $configure = @(('-DVIRAGERIP_VERSION='+$Version),'-S', $sourceRoot, '-B', $buildRoot, '-G', $CMakeGenerator, '-A', $platform)
    & $cmake @configure
    if ($LASTEXITCODE) { throw 'CMake configuration failed' }
    & $cmake --build $buildRoot --config Release --parallel 4
    if ($LASTEXITCODE) { throw 'Compilation failed' }
    $builtVersion=& (Join-Path $buildRoot 'windows/Release/virage-print.exe') --version
    if($LASTEXITCODE -or $builtVersion -cnotmatch ('^VirageRIP Light '+[regex]::Escape($Version)+';')){
        throw ('Built executable version does not match '+$Version+': '+$builtVersion)
    }
    $ctest = Join-Path (Split-Path $cmake) 'ctest.exe'
    & $ctest --test-dir $buildRoot -C Release --output-on-failure
    if ($LASTEXITCODE) { throw 'Native tests failed' }
    & $cmake --install $buildRoot --config Release --prefix $distRoot
    if ($LASTEXITCODE) { throw 'Installation into dist failed' }
    foreach($relativePath in 'virage-genppd.exe','virage-models.exe','heads.json','xml/escp2/model/model_601.xml'){
        $retiredFile=Join-Path $distRoot $relativePath
        if(Test-Path -LiteralPath $retiredFile -PathType Leaf){Remove-Item -LiteralPath $retiredFile}
    }
    & (Join-Path $PSScriptRoot 'Update-Gui.ps1') -Destination $distRoot
    Copy-Item -LiteralPath (Join-Path $distRoot 'VirageRIP.exe') -Destination (Join-Path $PSScriptRoot 'VirageRIP.exe') -Force
    Write-Host "Windows executables and XML data: $distRoot"

    if(-not $SkipPackage){
        & (Join-Path $PSScriptRoot 'Package-Windows.ps1') -Distribution $distRoot -Version $Version
    }

    if(-not $SkipInstaller){
        & (Join-Path $PSScriptRoot 'Build-InnoSetup.ps1') -Distribution $distRoot -Version $Version -ISCCPath $ISCCPath -SkipGuiUpdate -SkipPackage
    }
}finally{$buildLock.Dispose()}
