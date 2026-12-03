# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

param(
    [string]$PythonExecutable = '',
    [string]$Version = '',
    [ValidateSet('x64','arm64')][string]$Architecture = 'x64',
    [string]$CMakeGenerator = 'Visual Studio 17 2022',
    [switch]$VerifyStreams,
    [switch]$VerifyTiff,
    [switch]$VerifyLayout,
    [switch]$VerifyAliases,
    [switch]$VerifyProfiles,
    [switch]$SkipPackage,
    [switch]$SkipInstaller,
    [switch]$VerifyInstaller,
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

    # Select one interpreter for CMake generation and optional verification.
    # A project-local venv takes priority over an old CMake cache.
    if(-not $PythonExecutable){
        $localPython=Join-Path $PSScriptRoot '.venv/Scripts/python.exe'
        $cachePath=Join-Path $buildRoot 'CMakeCache.txt'
        if(Test-Path -LiteralPath $localPython -PathType Leaf){$PythonExecutable=$localPython}
        elseif(Test-Path -LiteralPath $cachePath -PathType Leaf){
            $entry=Get-Content -LiteralPath $cachePath -Encoding UTF8 | Where-Object {$_ -match '^_?Python3_EXECUTABLE:[^=]*='} | Select-Object -First 1
            if($entry){$candidate=($entry -split '=',2)[1];if(Test-Path -LiteralPath $candidate -PathType Leaf){$PythonExecutable=$candidate}}
        }
        if(-not $PythonExecutable){$PythonExecutable=(Get-Command python.exe -ErrorAction Stop).Source}
    }
    $PythonExecutable=(Get-Command $PythonExecutable -ErrorAction Stop).Source
    Write-Host ('Build Python: '+$PythonExecutable)
    & (Join-Path $sourceRoot 'tests/windows/Test-VerificationEnvironment.ps1') -PythonExecutable $PythonExecutable -TiffDependencies:($VerifyTiff -or $VerifyLayout)
    if(-not $SkipInstaller){& (Join-Path $PSScriptRoot 'Build-InnoSetup.ps1') -ISCCPath $ISCCPath -CheckCompilerOnly}
    $cmake = (Get-Command cmake.exe -ErrorAction Stop).Source
    $Version=if($Version){Get-VirageBuildVersion -ProjectDirectory $PSScriptRoot -Version $Version}else{New-VirageBuildVersion -ProjectDirectory $PSScriptRoot}
    Write-Host ('Build version: '+$Version)
    $platform = if($Architecture -eq 'arm64'){'ARM64'}else{'x64'}
    $configure = @(('-DVIRAGERIP_VERSION='+$Version),'-S', $sourceRoot, '-B', $buildRoot, '-G', $CMakeGenerator, '-A', $platform)
    if ($PythonExecutable) { $configure += "-DPython3_EXECUTABLE=$PythonExecutable" }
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
    if ($VerifyStreams -or $VerifyTiff -or $VerifyLayout -or $VerifyAliases -or $VerifyProfiles) {
        if ($VerifyStreams) {
        & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/golden_check.py') --build $buildRoot
        if ($LASTEXITCODE) { throw 'Original golden streams differ' }
        & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/streaming_check.py') --build $buildRoot
        if ($LASTEXITCODE) { throw 'Streaming checks failed' }
        & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/tcp_errors_check.py') --build $buildRoot
        if ($LASTEXITCODE) { throw 'TCP error checks failed' }
        & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/cancel_check.py') --build $buildRoot
        if ($LASTEXITCODE) { throw 'Cooperative cancel checks failed' }
        }
        if ($VerifyProfiles) {
            & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/profile_blend_check.py') --build $buildRoot
            if ($LASTEXITCODE) { throw 'Profile and job checks failed' }
        }
        if ($VerifyAliases) {
            & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/aliases_check.py') --build $buildRoot
            if ($LASTEXITCODE) { throw 'Argument alias checks failed' }
        }
        if ($VerifyLayout) {
            & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/page_layout_check.py') --build $buildRoot
            if ($LASTEXITCODE) { throw 'Page layout checks failed' }
        }
        if ($VerifyTiff) {
            & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/tiff_check.py') --build $buildRoot
            if ($LASTEXITCODE) { throw 'TIFF checks failed' }
        & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/pattern_check.py') --exe (Join-Path $buildRoot 'windows/Release/testpattern.exe') --work $buildRoot
        if ($LASTEXITCODE) { throw 'Pattern TIFF checks failed' }
            & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/raster_precision_check.py') --build $buildRoot
            if ($LASTEXITCODE) { throw 'Raster precision checks failed' }
            & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/mode_density_check.py') --build $buildRoot
            if ($LASTEXITCODE) { throw 'Mode density checks failed' }
            & $PythonExecutable -X utf8 (Join-Path $sourceRoot 'tests/windows/preview_check.py') --build $buildRoot
            if ($LASTEXITCODE) { throw 'Native preview checks failed' }
        }
    }
    & $cmake --install $buildRoot --config Release --prefix $distRoot
    if ($LASTEXITCODE) { throw 'Installation into dist failed' }
    & (Join-Path $PSScriptRoot 'Install-Gui.ps1') -Destination $distRoot
    Copy-Item -LiteralPath (Join-Path $distRoot 'VirageRIP.exe') -Destination (Join-Path $PSScriptRoot 'VirageRIP.exe') -Force
    Write-Host "Windows executables and XML data: $distRoot"

    if(-not $SkipPackage){
        & (Join-Path $PSScriptRoot 'Package-Windows.ps1') -PythonExecutable $PythonExecutable -Distribution $distRoot -Version $Version
    }

    if(-not $SkipInstaller){
        & (Join-Path $PSScriptRoot 'Build-InnoSetup.ps1') -PythonExecutable $PythonExecutable -Distribution $distRoot -Version $Version -ISCCPath $ISCCPath -SkipRuntimeUpdate -SkipPackage -VerifyInstaller:$VerifyInstaller
    }
}finally{$buildLock.Dispose()}
