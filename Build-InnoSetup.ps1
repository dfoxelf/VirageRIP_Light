# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Creates the VirageRIP Light Windows installer with Inno Setup.

.DESCRIPTION
Use -Build to run the full Windows build. Use -Distribution to select an
existing build directory or -SkipGuiUpdate to package the existing GUI.

.PARAMETER Version
Expected version of the distribution, for example 0.1.17.
Omit to use the version from the distribution.

.PARAMETER Distribution
Directory containing the Windows build. Defaults to dist in the project directory.

.PARAMETER ISCCPath
Path to ISCC.exe. Omit to let the script locate Inno Setup.

.PARAMETER OutputDirectory
Destination for the installer. Defaults to packages in the project directory.

.PARAMETER CheckCompilerOnly
Finds ISCC.exe, prints its path and exits.

.PARAMETER SkipGuiUpdate
Skips Update-Gui.ps1. The installer uses the GUI files, translations and
assets already in the distribution directory (dist by default).

.PARAMETER SkipPackage
Skips the ZIP package.

.PARAMETER Build
Starts the build. Use this switch to build with all default settings.

.PARAMETER Help
Displays this help and exits. You can also use -h, -?, /?, /help or --help.

.EXAMPLE
.\Build-InnoSetup.ps1 -Build
Runs the full Windows build and creates the installer.

.EXAMPLE
.\Build-InnoSetup.ps1 -Distribution .\dist -SkipGuiUpdate -SkipPackage
Creates only the installer using the existing GUI files in dist.

.EXAMPLE
.\Build-InnoSetup.ps1 -CheckCompilerOnly
Prints the path of the Inno Setup compiler.
#>
[CmdletBinding()]
param(
    [string]$Version='',
    [string]$Distribution='',
    [string]$ISCCPath='',
    [string]$OutputDirectory='',
    [switch]$CheckCompilerOnly,
    [switch]$SkipGuiUpdate,
    [switch]$SkipPackage,
    [switch]$Build,
    [Alias("h", "?")][switch]$Help
)
if ($Help -or ($PSBoundParameters.Count -eq 1 -and $Version -in "/help", "--help", "/?", "-Help", "-h", "-?")) {
    Get-Help -Name $PSCommandPath -Detailed
    return
}
if ($PSBoundParameters.Count -eq 0 -and $args.Count -eq 0) {
    Write-Output "Help: .\Build-InnoSetup.ps1 -Help (also -h, -?, /?, /help, --help)"
    Write-Output "Build with default settings: .\Build-InnoSetup.ps1 -Build"
    return
}

$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'WindowsPayload.psm1') -Force
if($Version){$Version=Get-VirageBuildVersion -ProjectDirectory $PSScriptRoot -Version $Version}
if(-not $ISCCPath){
    $candidate=Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6/ISCC.exe'
    if(Test-Path -LiteralPath $candidate -PathType Leaf){$ISCCPath=$candidate}
    else{$command=Get-Command ISCC.exe -ErrorAction SilentlyContinue;if($command){$ISCCPath=$command.Source}}
}
if(-not $ISCCPath -or -not(Test-Path -LiteralPath $ISCCPath -PathType Leaf)){
    throw 'Inno Setup 6.3+ is required. Install it, specify -ISCCPath, or use -SkipInstaller on Build-Windows.ps1.'
}
$ISCCPath=(Resolve-Path -LiteralPath $ISCCPath).ProviderPath
if($CheckCompilerOnly){Write-Host ('Inno Setup compiler: '+$ISCCPath);return}
if(-not $Version -and -not $Distribution -and -not $OutputDirectory -and -not $SkipGuiUpdate){
    & (Join-Path $PSScriptRoot 'Build-Windows.ps1') -ISCCPath $ISCCPath -SkipPackage:$SkipPackage
    return
}
if(-not $Distribution){$Distribution=Join-Path $PSScriptRoot 'dist'}
$Distribution=(Resolve-Path -LiteralPath $Distribution).ProviderPath
if(-not $OutputDirectory){$OutputDirectory=Join-Path $PSScriptRoot 'packages'}
$OutputDirectory=[IO.Path]::GetFullPath($OutputDirectory)
if(-not $SkipGuiUpdate){& (Join-Path $PSScriptRoot 'Update-Gui.ps1') -Destination $Distribution}
$work=Join-Path ([IO.Path]::GetTempPath()) ('VirageRIP-installer-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$stage=Join-Path $work 'runtime'
$compilerDirectory=Split-Path -Parent $ISCCPath
$languageDirectory=Join-Path $compilerDirectory 'Languages'
$translations=@(Get-ChildItem -LiteralPath $languageDirectory -Filter '*.isl' -File | Sort-Object Name)
$languages=@('Name: "english"; MessagesFile: "compiler:Default.isl"')
foreach($translation in $translations){
    if($translation.BaseName -cnotmatch '^[A-Za-z][A-Za-z0-9_]*$'){
        throw ('Unsupported Inno Setup language file name: '+$translation.Name)
    }
    $languages+='Name: "'+$translation.BaseName.ToLowerInvariant()+'"; MessagesFile: "compiler:Languages\'+$translation.Name+'"'
}
$languagesFile=Join-Path $work 'languages.iss'
[IO.File]::WriteAllLines($languagesFile,[string[]]$languages,[Text.Encoding]::ASCII)
Write-Host ('Inno Setup languages ('+$languages.Count+'): '+((@('English')+@($translations.BaseName)) -join ', '))
$info=Get-ViragePackageInfo $Distribution $Version
$paths=Get-VirageRuntimeFiles $Distribution $info
$checksums=Get-VirageChecksums $Distribution $paths
Copy-ViragePackageFiles $Distribution $stage $checksums
Write-ViragePackageMetadata $stage $info $checksums 'installer payload'
[void][IO.Directory]::CreateDirectory($OutputDirectory)
$name='VirageRIP-Light-Setup-'+$info.Architecture+'-'+$info.Version
$arguments=@(('/O'+$OutputDirectory),('/F'+$name),('/DRuntimeDir='+$stage),('/DProjectDir='+$PSScriptRoot),('/DPackageVersion='+$info.Version),('/DNumericVersion='+$info.NumericVersion),('/DPackageArchitecture='+$info.Architecture),('/DLanguagesFile='+$languagesFile),(Join-Path $PSScriptRoot 'Installer/VirageRIP.iss'))
& $ISCCPath @arguments | Tee-Object -FilePath (Join-Path $work 'compiler.log') | Where-Object {$_ -match 'Inno Setup|Success|[Ww]arning|[Ee]rror'} | ForEach-Object {Write-Host $_}
if($LASTEXITCODE){throw ('Inno Setup compilation failed; see '+(Join-Path $work 'compiler.log'))}
$installer=Join-Path $OutputDirectory ($name+'.exe')
if(-not(Test-Path -LiteralPath $installer -PathType Leaf)){throw 'Inno Setup did not create the installer'}
$hash=Write-VirageFileHash $installer
if(-not $SkipPackage){
    & (Join-Path $PSScriptRoot 'Package-Windows.ps1') -Distribution $Distribution -Version $info.Version | ForEach-Object {Write-Host $_}
}
[pscustomobject]@{InstallerPath=$installer;Version=$info.Version;NumericVersion=$info.NumericVersion;Architecture=$info.Architecture;SHA256=$hash;Bytes=(Get-Item -LiteralPath $installer).Length;StageDirectory=$stage;Compiler=$ISCCPath;LanguageCount=$languages.Count}
