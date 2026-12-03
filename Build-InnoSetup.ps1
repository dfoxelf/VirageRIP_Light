# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$PythonExecutable='',
    [string]$Version='',
    [string]$Distribution='',
    [string]$ISCCPath='',
    [string]$OutputDirectory='',
    [switch]$CheckCompilerOnly,
    [switch]$SkipRuntimeUpdate,
    [switch]$SkipPackage,
    [switch]$VerifyInstaller
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Packaging/Version.ps1')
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
if(-not $Version -and -not $Distribution -and -not $OutputDirectory -and -not $SkipRuntimeUpdate){
    & (Join-Path $PSScriptRoot 'Build-Windows.ps1') -PythonExecutable $PythonExecutable -ISCCPath $ISCCPath -SkipPackage:$SkipPackage -VerifyInstaller:$VerifyInstaller
    return
}
if(-not $Distribution){$Distribution=Join-Path $PSScriptRoot 'dist'}
$Distribution=[IO.Path]::GetFullPath($Distribution)
if(-not $OutputDirectory){$OutputDirectory=Join-Path $PSScriptRoot 'packages'}
$OutputDirectory=[IO.Path]::GetFullPath($OutputDirectory)
if(-not $PythonExecutable){
    $candidate=Join-Path $PSScriptRoot '.venv/Scripts/python.exe'
    if(Test-Path -LiteralPath $candidate -PathType Leaf){$PythonExecutable=$candidate}
    else{$PythonExecutable=(Get-Command python.exe -ErrorAction Stop).Source}
}
if(-not $SkipRuntimeUpdate){& (Join-Path $PSScriptRoot 'Install-Gui.ps1') -Destination $Distribution}
$work=Join-Path ([IO.Path]::GetTempPath()) ('VirageRIP-installer-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$stage=Join-Path $work 'runtime'
$stageArguments=@('--dist',$Distribution,'--stage',$stage)
if($Version){$stageArguments+=@('--version',$Version)}
$json=& $PythonExecutable -X utf8 (Join-Path $PSScriptRoot 'Core/packaging/windows/stage_installer.py') @stageArguments
if($LASTEXITCODE){throw 'Installer payload staging failed'}
$info=($json -join [Environment]::NewLine)|ConvertFrom-Json
[void][IO.Directory]::CreateDirectory($OutputDirectory)
$name='VirageRIP-Light-Setup-'+$info.architecture+'-'+$info.version
$arguments=@('/Q',('/O'+$OutputDirectory),('/F'+$name),('/DRuntimeDir='+$stage),('/DProjectDir='+$PSScriptRoot),('/DPackageVersion='+$info.version),('/DNumericVersion='+$info.numeric_version),('/DPackageArchitecture='+$info.architecture),(Join-Path $PSScriptRoot 'Installer/VirageRIP.iss'))
& $ISCCPath @arguments | Tee-Object -FilePath (Join-Path $work 'compiler.log') | ForEach-Object {Write-Host $_}
if($LASTEXITCODE){throw ('Inno Setup compilation failed; see '+(Join-Path $work 'compiler.log'))}
$installer=Join-Path $OutputDirectory ($name+'.exe')
if(-not(Test-Path -LiteralPath $installer -PathType Leaf)){throw 'Inno Setup did not create the installer'}
$hash=(Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText(($installer+'.sha256'),($hash+'  '+[IO.Path]::GetFileName($installer)+[char]10),[Text.Encoding]::ASCII)
if($VerifyInstaller){
    & $PythonExecutable -X utf8 (Join-Path $PSScriptRoot 'Core/tests/windows/installer_check.py') --compiler $ISCCPath --iss (Join-Path $PSScriptRoot 'Installer/VirageRIP.iss') --project $PSScriptRoot --runtime $stage --version $info.version --numeric $info.numeric_version --architecture $info.architecture | ForEach-Object {Write-Host $_}
    if($LASTEXITCODE){throw 'Installer install/upgrade/uninstall checks failed'}
}
if(-not $SkipPackage){
    & (Join-Path $PSScriptRoot 'Package-Windows.ps1') -PythonExecutable $PythonExecutable -Distribution $Distribution -Version $info.version | ForEach-Object {Write-Host $_}
}
[pscustomobject]@{InstallerPath=$installer;Version=$info.version;NumericVersion=$info.numeric_version;Architecture=$info.architecture;SHA256=$hash;Bytes=(Get-Item -LiteralPath $installer).Length;StageDirectory=$stage;Compiler=$ISCCPath}
