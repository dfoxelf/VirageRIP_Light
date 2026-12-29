# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Regenerates or compares the C parser for VirageRIP test pattern scripts.

.DESCRIPTION
Bison and Flex process the grammar and scanner under Core\src\testpattern.
The regular Windows build compiles the checked-in C files. Run this tool
after editing the grammar or scanner. It compares generated output first
and updates only files whose contents changed.

.PARAMETER Bison
Name or path of the GNU Bison executable. Defaults to bison on PATH.

.PARAMETER Flex
Name or path of the Flex executable. Defaults to flex on PATH.
When the executable is named win_flex, the script adds its compatibility flag.

.PARAMETER Check
Compares generated output with the checked-in files without modifying them.
Returns exit code 1 when the files differ.

.PARAMETER Generate
Regenerates the files using the default or specified tools.

.EXAMPLE
PS C:\Dev\VirageRIP> .\Core\tools\Regenerate-Testpattern.ps1 -Check

Checks whether the committed parser files match the grammar and scanner.

.EXAMPLE
PS C:\Dev\VirageRIP> .\Core\tools\Regenerate-Testpattern.ps1 -Generate

Regenerates the parser with Bison and Flex from PATH.

.PARAMETER Help
Displays usage, parameters and examples.

.PARAMETER HelpOption
Accepts /help, --help and /? as standalone arguments.
#>
[CmdletBinding(DefaultParameterSetName='Help',PositionalBinding=$false)]
param(
    [Parameter(ParameterSetName='Run')][string]$Bison='bison',
    [Parameter(ParameterSetName='Run')][string]$Flex='flex',
    [Parameter(ParameterSetName='Run')][switch]$Check,
    [Parameter(ParameterSetName='Run')][switch]$Generate,
    [Parameter(ParameterSetName='Help')][Alias('h','?')][switch]$Help,
    [Parameter(ParameterSetName='Help',Position=0)][ValidateSet('/help','--help','/?')][string]$HelpOption
)
if($PSCmdlet.ParameterSetName -eq 'Help'){
    if($Help -or $HelpOption){
        Get-Help -Name $PSCommandPath -Detailed
    }else{
        Write-Output 'Run .\Regenerate-Testpattern.ps1 -Help for parameters and examples. Also accepts -h, -?, /help, --help and /?.'
    }
    return
}
if($Check -and $Generate){throw 'Use either -Check or -Generate.'}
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
