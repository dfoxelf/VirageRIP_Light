# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
param([string]$PythonExecutable='',[string]$Distribution='',[string]$Version='')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Packaging/Version.ps1')
if($Version){$Version=Get-VirageBuildVersion -ProjectDirectory $PSScriptRoot -Version $Version}
if(-not $Distribution){$Distribution=Join-Path $PSScriptRoot 'dist'}
if(-not $PythonExecutable){
    $candidate=Join-Path $PSScriptRoot '.venv/Scripts/python.exe'
    if(Test-Path -LiteralPath $candidate -PathType Leaf){$PythonExecutable=$candidate}
    else{$PythonExecutable=(Get-Command python.exe -ErrorAction Stop).Source}
}
$arguments=@('--project',$PSScriptRoot,'--dist',$Distribution,'--out',(Join-Path $PSScriptRoot 'packages'))
if($Version){$arguments+=@('--version',$Version)}
& $PythonExecutable -X utf8 (Join-Path $PSScriptRoot 'Core/packaging/windows/package_windows.py') @arguments
if($LASTEXITCODE){throw 'Windows ZIP packaging failed'}
