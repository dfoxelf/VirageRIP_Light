# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$PythonExecutable,[switch]$TiffDependencies)
$ErrorActionPreference='Stop'
$modules=@()
if($TiffDependencies){$modules=@('numpy','tifffile','imagecodecs')}
$probe=@'
import importlib,sys
failures=[]
for name in sys.argv[1:]:
    try:
        importlib.import_module(name)
    except Exception as exc:
        failures.append(name+': '+str(exc))
print('\n'.join(failures) if failures else 'Python verification dependencies OK')
sys.exit(1 if failures else 0)
'@
$details=@(& $PythonExecutable -X utf8 -c $probe @modules)
if($LASTEXITCODE -ne 0){
    $requirements=Join-Path $PSScriptRoot 'requirements-tests.txt'
    $install="& '"+$PythonExecutable.Replace("'","''")+"' -m pip install -r '"+$requirements.Replace("'","''")+"'"
    throw ("Python dependencies are missing or unusable: "+$PythonExecutable+[Environment]::NewLine+($details -join [Environment]::NewLine)+[Environment]::NewLine+"Install test-only dependencies with:"+[Environment]::NewLine+$install)
}
Write-Host ($details -join [Environment]::NewLine)
