# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
param([string]$Distribution='',[string]$Version='')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Packaging/WindowsPayload.ps1')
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
