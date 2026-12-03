# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
param([string]$Bison='bison',[string]$Flex='flex',[switch]$Check)
$ErrorActionPreference='Stop'
$bisonExe=(Get-Command $Bison -CommandType Application).Source
$flexExe=(Get-Command $Flex -CommandType Application).Source
$source=Join-Path $PSScriptRoot '../src/testpattern'
$work=Join-Path ([IO.Path]::GetTempPath()) ('Virage-pattern-parser-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$inputs=@('testpatterny.y','testpatternl.l')
$outputs=@('testpatterny.c','testpatterny.h','testpatternl.c')
$different=@()
Push-Location -LiteralPath $work
try {
    foreach($name in $inputs){Copy-Item -LiteralPath (Join-Path $source $name) -Destination $work}
    & $bisonExe --defines=testpatterny.h --output=testpatterny.c testpatterny.y
    if($LASTEXITCODE){throw 'Bison failed'}
    $argsList=@('--outfile=testpatternl.c','testpatternl.l')
    if([IO.Path]::GetFileName($flexExe) -like 'win_flex*'){$argsList=@('--wincompat')+$argsList}
    & $flexExe @argsList
    if($LASTEXITCODE){throw 'Flex failed'}
    foreach($name in $outputs){
        $original=Join-Path $source $name
        $generated=Join-Path $work $name
        if((Get-FileHash -LiteralPath $original).Hash -ne (Get-FileHash -LiteralPath $generated).Hash){
            $different+=$name
            if(!$Check){Copy-Item -LiteralPath $generated -Destination $original -Force}
        }
    }
}finally{
    Pop-Location
    foreach($name in $inputs+$outputs){
        $path=Join-Path $work $name
        if(Test-Path -LiteralPath $path -PathType Leaf){Remove-Item -LiteralPath $path}
    }
    if(!(Get-ChildItem -LiteralPath $work -Force | Select-Object -First 1)){[IO.Directory]::Delete($work)}
}
[pscustomobject]@{Checked=[bool]$Check;Different=$different}|ConvertTo-Json
if($Check -and $different.Count){exit 1}
