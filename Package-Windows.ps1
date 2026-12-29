# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Creates the Windows runtime ZIP and the source ZIP for VirageRIP Light.

.DESCRIPTION
Packages an existing Windows build and writes both archives to packages.
The script also writes SHA-256 checksums. Build-Windows.ps1 normally calls
this script after the build.

.PARAMETER Distribution
Directory containing the built Windows runtime. Defaults to dist in the
project directory.

.PARAMETER Version
Expected version of the built runtime. Omit to use the version reported by
virage-print.exe.

.PARAMETER Package
Packages the default distribution.

.PARAMETER Help
Displays this help and exits. You can also use -h, -?, /?, /help or --help.

.EXAMPLE
.\Package-Windows.ps1 -Package
Packages the existing dist directory.

.EXAMPLE
.\Package-Windows.ps1 -Distribution C:\Builds\VirageRIP\dist
Packages an existing runtime from the specified directory.
#>
param(
    [string]$Distribution = '',
    [string]$Version = '',
    [switch]$Package,
    [Alias("h", "?")][switch]$Help
)
if ($Help -or ($PSBoundParameters.Count -eq 1 -and $Distribution -in "/help", "--help", "/?", "-Help", "-h", "-?")) {
    Get-Help -Name $PSCommandPath -Detailed
    return
}
if ($PSBoundParameters.Count -eq 0 -and $args.Count -eq 0) {
    Write-Output "Help: .\Package-Windows.ps1 -Help (also -h, -?, /?, /help, --help)"
    Write-Output "Package the default distribution: .\Package-Windows.ps1 -Package"
    return
}
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'WindowsPayload.psm1') -Force
if(!$Distribution){$Distribution=Join-Path $PSScriptRoot 'dist'}
$Distribution=(Resolve-Path -LiteralPath $Distribution).ProviderPath
$info=Get-ViragePackageInfo $Distribution $Version
$runtimePaths=Get-VirageRuntimeFiles $Distribution $info
$sources=Get-VirageSourceFiles $PSScriptRoot
$runtimeHashes=Get-VirageChecksums $Distribution $runtimePaths
$sourceHashes=Get-VirageChecksums $PSScriptRoot $sources
$out=Join-Path $PSScriptRoot 'packages'
[void][IO.Directory]::CreateDirectory($out)
$runtimeZip=Join-Path $out "VirageRIP-Light-Windows-$($info.Architecture)-$($info.Version).zip"
$sourceZip=Join-Path $out "VirageRIP-Light-source-$($info.Version).zip"
$runtimeHash=New-VirageZip $Distribution 'VirageRIP-Light' $runtimeZip $runtimeHashes $info 'runtime'
$sourceHash=New-VirageZip $PSScriptRoot 'VirageRIP-Light-source' $sourceZip $sourceHashes $info 'source'
[IO.File]::WriteAllText((Join-Path $Distribution 'SHA256SUMS.txt'),(Format-VirageChecksums $runtimeHashes),[Text.UTF8Encoding]::new($false))
[pscustomobject]@{
    Zip=$runtimeZip;SHA256=$runtimeHash;RuntimeFiles=$runtimeHashes.Count
    SourceZip=$sourceZip;SourceSHA256=$sourceHash;SourceFiles=$sourceHashes.Count
}
