# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

<#
.SYNOPSIS
Tests the installed escputil protocol, ink decoding and maintenance data.

.DESCRIPTION
Uses local BDC response fixtures and checks the generated maintenance commands
for supported models without sending them to a printer.

.PARAMETER RuntimeDirectory
Directory containing escputil.exe. Defaults to dist in the project directory.

.EXAMPLE
./Gui/Tests/Test-DeviceStatus.ps1 -RuntimeDirectory ./dist
#>

param([string]$RuntimeDirectory=(Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'dist'))
$ErrorActionPreference='Stop'
$exe=Join-Path $RuntimeDirectory 'escputil.exe'
<#
.SYNOPSIS
Invokes the device status executable with the arguments for one test case.

.DESCRIPTION
Uses the test runtime to run the selected command and collect its response.

.PARAMETER Arguments
Native argument values for the test case.

.INPUTS
None.

.OUTPUTS
System.String. Native command response captured by the test.
#>
function Query-Native([string[]]$Arguments){
 $result=& $exe @Arguments
 if($LASTEXITCODE){throw ('Native status fixture failed: '+($Arguments -join ' '))}
 return ($result -join "`n")
}
if((Query-Native @('--protocol-version')).Trim() -cne 'escputil-d4/1'){throw 'Wrong native protocol helper'}
$bdc='40424443205354320D0A09000F070301002A03006E'
$status=Query-Native @('--decode-bdc-hex',$bdc)|ConvertFrom-Json
if($status.inks.Count -ne 2 -or $status.inks[0].name -ne 'K' -or $status.inks[0].percent -ne 42 -or $status.inks[1].percent -ne -1){throw 'Native BDC fixture differs'}
for($cut=0;$cut -lt $bdc.Length;$cut+=2){
 $oldPreference=$ErrorActionPreference
 try{$ErrorActionPreference='SilentlyContinue';$null=& $exe --decode-bdc-hex $bdc.Substring(0,$cut) 2>$null;$exitCode=$LASTEXITCODE}
 finally{$ErrorActionPreference=$oldPreference}
 if(-not $exitCode){throw 'Truncated native BDC accepted'}
}
$nozzle=(Query-Native @('--emit-maintenance','nozzle','--model','escp2-p600')).Trim()
$clean=(Query-Native @('--emit-maintenance','clean','--model','escp2-p600')).Trim()
if($nozzle.Length -ne 170 -or $clean.Length -ne 168){throw 'P600 maintenance session size differs'}
if($nozzle -notmatch '4A530400000000004E43020000001B0000000C' -or $nozzle -match '43480200|56490200'){throw 'P600 nozzle records differ'}
if(-not $nozzle.EndsWith('1B285208000052454D4F5445314C4400004A450100001B000000')){throw 'P600 session termination differs'}
$xp760Nozzle=(Query-Native @('--emit-maintenance','nozzle','--model','escp2-xp760')).Trim()
if($xp760Nozzle -cne '0000001B0140454A4C20313238342E340A40454A4C20202020200A1B401B285208000052454D4F5445315649020000004E43020000104E43020000001B0000001B000C1B001B00'){throw 'XP-760 nozzle session differs'}
$xp760Clean=(Query-Native @('--emit-maintenance','clean','--model','escp2-xp760')).Trim()
if($xp760Clean -cne '0000001B0140454A4C20313238342E340A40454A4C20202020200A1B401B285208000052454D4F5445314348020000001B0000001B000C1B001B00'){throw 'XP-760 cleaning session differs'}
[pscustomobject]@{xp760NozzleBytes=($xp760Nozzle.Length/2);xp760CleaningBytes=($xp760Clean.Length/2);nativeC=$true;bdc=$true;unknownLevels=$true;truncatedBdc=$true;p600NozzleBytes=85;p600CleaningBytes=84;physicalPrintJobs=0}|ConvertTo-Json
