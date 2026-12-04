# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

param(
    [string]$Version = '',
    [ValidateSet('x64','arm64')][string]$Architecture = 'x64',
    [string]$CMakeGenerator = 'Visual Studio 17 2022',
    [switch]$SkipPackage,
    [switch]$SkipInstaller,
    [string]$ISCCPath=''
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Packaging/Version.ps1')
$lockDirectory=Join-Path $PSScriptRoot 'build'
[void][IO.Directory]::CreateDirectory($lockDirectory)
try{
    $buildLock=[IO.File]::Open((Join-Path $lockDirectory 'windows-build.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::Write,[IO.FileShare]::None)
}catch [IO.IOException]{
    throw ('Could not lock this checkout for a Windows build. '+$_.Exception.Message)
}
try{
    $sourceRoot = Join-Path $PSScriptRoot 'Core'
    $buildName = if($Architecture -eq 'arm64'){'VirageRIP-build-arm64'}else{'VirageRIP-build'}
    $buildRoot = Join-Path $env:TEMP $buildName
    $distRoot = Join-Path $PSScriptRoot 'dist'
    # Reuse this checkout's cache, without overwriting another checkout's build.
    $existingCache=Join-Path $buildRoot 'CMakeCache.txt'
    if(Test-Path -LiteralPath $existingCache -PathType Leaf){
        $homeEntry=Get-Content -LiteralPath $existingCache -Encoding UTF8 | Where-Object {$_ -match '^CMAKE_HOME_DIRECTORY:[^=]*='} | Select-Object -First 1
        if($homeEntry){
            $cachedSource=[IO.Path]::GetFullPath(($homeEntry -split '=',2)[1]).TrimEnd('\','/')
            $currentSource=[IO.Path]::GetFullPath($sourceRoot).TrimEnd('\','/')
            if(-not $cachedSource.Equals($currentSource,[StringComparison]::OrdinalIgnoreCase)){
                $hasher=[Security.Cryptography.SHA256]::Create()
                try{$keyHash=[BitConverter]::ToString($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($currentSource.ToLowerInvariant()))).Replace('-','').Substring(0,12).ToLowerInvariant()}finally{$hasher.Dispose()}
                $buildRoot=Join-Path $env:TEMP ($buildName+'-'+$keyHash)
            }
        }
    }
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
    foreach($relativePath in 'virage-genppd.exe','xml/escp2/model/model_601.xml'){
        $retiredFile=Join-Path $distRoot $relativePath
        if(Test-Path -LiteralPath $retiredFile -PathType Leaf){Remove-Item -LiteralPath $retiredFile}
    }
    & (Join-Path $PSScriptRoot 'Install-Gui.ps1') -Destination $distRoot
    Copy-Item -LiteralPath (Join-Path $distRoot 'VirageRIP.exe') -Destination (Join-Path $PSScriptRoot 'VirageRIP.exe') -Force
    Write-Host "Windows executables and XML data: $distRoot"

    if(-not $SkipPackage){
        & (Join-Path $PSScriptRoot 'Package-Windows.ps1') -Distribution $distRoot -Version $Version
    }

    if(-not $SkipInstaller){
        & (Join-Path $PSScriptRoot 'Build-InnoSetup.ps1') -Distribution $distRoot -Version $Version -ISCCPath $ISCCPath -SkipRuntimeUpdate -SkipPackage
    }
}finally{$buildLock.Dispose()}
