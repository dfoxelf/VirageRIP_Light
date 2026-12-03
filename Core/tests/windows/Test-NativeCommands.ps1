# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
param(
    [Parameter(Mandatory=$true)][string]$Runtime,
    [Parameter(Mandatory=$true)][string]$Data,
    [Parameter(Mandatory=$true)][string]$WorkDirectory
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/../../../Packaging/Version.ps1"
Import-Module "$PSScriptRoot/../../../Gui/Virage.Gui.Core.psm1" -Force
$env:STP_DATA_PATH=$Data
$utf8=[Text.UTF8Encoding]::new($false)
$work=Join-Path $WorkDirectory ('native-cli-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)

function Assert($Condition,[string]$Message) {
    if(!$Condition){throw $Message}
}
function Run-Tool([string]$Tool,[string[]]$Arguments,[bool]$Succeeds=$true) {
    $start=[Diagnostics.ProcessStartInfo]::new((Join-Path $Runtime $Tool))
    $start.Arguments=($Arguments | ForEach-Object {ConvertTo-VirageNativeArgument $_}) -join ' '
    $start.WorkingDirectory=$Runtime
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $process=[Diagnostics.Process]::Start($start)
    try {
        $out=$process.StandardOutput.ReadToEndAsync()
        $err=$process.StandardError.ReadToEndAsync()
        if(!$process.WaitForExit(30000)){$process.Kill();throw "$Tool timed out"}
        Assert (($process.ExitCode -eq 0) -eq $Succeeds) ("$Tool exited with $($process.ExitCode): "+$err.Result)
        return [pscustomobject]@{Output=$out.Result;Error=$err.Result}
    } finally { $process.Dispose() }
}

Assert ((Get-VirageNumericVersion '1.2.3-rc.7+build') -eq '1.2.3.7') 'Prerelease resource version'
foreach($invalid in '1.2','01.2.3','1.2.3-01','1.2.3-dev65536'){
    $rejected=$false
    try { [void](Get-VirageNumericVersion $invalid) } catch { $rejected=$true }
    Assert $rejected "Accepted invalid version $invalid"
}
& "$PSScriptRoot/../../../Gui/Tests/Test-DeviceStatus.ps1" -RuntimeDirectory $Runtime | Out-Host
$help=(Run-Tool 'escputil.exe' @('--help')).Output
foreach($option in '--clean-head','--nozzle-check','--align-head','--json','--status-queue'){
    Assert ($help.Contains($option)) "Missing maintenance option $option"
}
$nozzle=(Run-Tool 'escputil.exe' @('--emit-maintenance','nozzle','--model','escp2-p600')).Output.Trim()
foreach($alias in 'p600','SC-P600 Series'){
    Assert ((Run-Tool 'escputil.exe' @('--emit-maintenance','nozzle','--model',$alias)).Output.Trim() -ceq $nozzle) 'Printer alias changed the nozzle session'
}
$nozzlePath=Join-Path $work 'nozzle.prn'
[void](Run-Tool 'escputil.exe' @('-q','-n','--model','escp2-p600','--output',$nozzlePath))
Assert (([BitConverter]::ToString([IO.File]::ReadAllBytes($nozzlePath))).Replace('-','') -ceq $nozzle) 'File delivery changed the nozzle session'
$invalidResult=Run-Tool 'escputil.exe' @('--emit-maintenance','nozzle','--model','escp2-p600','--usb','DO-NOT-OPEN') $false
Assert ($invalidResult.Output.Trim() -notmatch '(?m)^[0-9A-Fa-f]{20,}$') 'An invalid maintenance request produced a command'
$cancelPath=Join-Path $work 'cancel.prn'
[void](Run-Tool 'escputil.exe' @('-q','--cancel-print','--model','escp2-p600','--output',$cancelPath))
$cancelBytes=[BitConverter]::ToString([IO.File]::ReadAllBytes($cancelPath))
Assert ($cancelBytes -ceq '00-00-00-1B-01-40-45-4A-4C-20-31-32-38-34-2E-34-0A-40-45-4A-4C-20-20-20-20-20-0A-1B-40-1B-40') 'Printer cancellation bytes changed'

$chart=Join-Path $work 'calibration.tif'
$scriptedChart=Join-Path $work 'calibration-scripted.tif'
$pattern=Join-Path $work 'calibration.tp'
$pathInScript=$scriptedChart.Replace('\','/')
[IO.File]::WriteAllText($pattern,('output "'+$pathInScript+'"; target calibration; target_option channels 8; target_info date "2026-11-16"; end;'),$utf8)
[void](Run-Tool 'testpattern.exe' @('--type','calibration','--channels','8','--date','2026-11-16','--output',$chart))
[void](Run-Tool 'testpattern.exe' @('--script',$pattern))
Assert ((Get-FileHash -LiteralPath $chart).Hash -eq (Get-FileHash -LiteralPath $scriptedChart).Hash) 'Calibration options differ between CLI and script'
$pixels=Join-Path $work 'chart.samples'
[void](Run-Tool 'test-tiff-reader.exe' @($chart,$pixels))
$bytes=[IO.File]::ReadAllBytes($pixels)
$line=[Array]::IndexOf($bytes,[byte]10)
$header=[Text.Encoding]::ASCII.GetString($bytes,0,$line).Split()
Assert ($header[2] -eq '3' -and $header[3] -eq '65535') 'Calibration TIFF must use 16-bit RGB selectors'
$validBackground=([BitConverter]::ToUInt16($bytes,$line+1) -eq 32639 -and
    [BitConverter]::ToUInt16($bytes,$line+3) -eq 65535 -and [BitConverter]::ToUInt16($bytes,$line+5) -eq 65535)
Assert $validBackground 'Calibration TIFF background changed'

$landscape=Join-Path $work 'landscape.pgm'
$turned=Join-Path $work 'landscape-turned.pgm'
$width=96
$height=36
$pixels=[byte[]]::new($width*$height)
$rotated=[byte[]]::new($pixels.Length)
for($y=0;$y -lt $height;$y++){
    for($x=0;$x -lt $width;$x++){
        $value=[byte](($x*3+$y*5)%256)
        $pixels[$y*$width+$x]=$value
        $rotated[($width-1-$x)*$height+$y]=$value
    }
}
[IO.File]::WriteAllBytes($landscape,([Text.Encoding]::ASCII.GetBytes("P5`n$width $height`n255`n")+$pixels))
[IO.File]::WriteAllBytes($turned,([Text.Encoding]::ASCII.GetBytes("P5`n$height $width`n255`n")+$rotated))
$printArgs=@('--driver','escp2-p600','--resolution','720sw','--media','Plain','--slot','Standard','--page','A6','--fit-page','--cal-slot','K')
$reference=Join-Path $work 'landscape-reference.prn'
[void](Run-Tool 'virage-print.exe' ($printArgs+@('--rotate','0','--input',$turned,'--output',$reference)))
$referenceHash=(Get-FileHash -LiteralPath $reference).Hash
foreach($rotation in '90','auto'){
    $job=Join-Path $work "landscape-$rotation.prn"
    [void](Run-Tool 'virage-print.exe' ($printArgs+@('--rotate',$rotation,'--input',$landscape,'--output',$job)))
    Assert ((Get-FileHash -LiteralPath $job).Hash -eq $referenceHash) "Landscape rotation $rotation feeds the wrong source edge"
}

$launcherDir=Join-Path $work ('GUI '+[char]0x0442+[char]0x0435+[char]0x0441+[char]0x0442+' with spaces')
[void][IO.Directory]::CreateDirectory((Join-Path $launcherDir 'Gui'))
Copy-Item -LiteralPath (Join-Path $Runtime 'VirageRIP.exe') -Destination $launcherDir
$marker=[guid]::NewGuid().ToString('N')
$name='launch-marker.txt'
[IO.File]::WriteAllText((Join-Path $launcherDir $name),$marker,$utf8)
$script=@'
param([string]$RuntimeDirectory,[string]$Report,[string]$Sample,[int]$ExitCode)
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class ConsoleProbe { [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); }'
$info=@{Console=[ConsoleProbe]::GetConsoleWindow().ToInt64();Runtime=$RuntimeDirectory;Working=[Environment]::CurrentDirectory;Text=$Sample;Apartment=[Threading.Thread]::CurrentThread.ApartmentState.ToString()}
[IO.File]::WriteAllText($Report,($info|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
exit $ExitCode
'@
[IO.File]::WriteAllText((Join-Path $launcherDir 'Gui/Start-VirageRIP.ps1'),$script,[Text.UTF8Encoding]::new($true))
$sample='Latin / '+[char]0x0442+' "quoted" \ tail\'
$report=Join-Path $launcherDir 'report.json'
$start=[Diagnostics.ProcessStartInfo]::new((Join-Path $launcherDir 'VirageRIP.exe'))
$start.Arguments='--wait '+((@('-Report',$report,'-Sample',$sample,'-ExitCode','7') | ForEach-Object {ConvertTo-VirageNativeArgument $_}) -join ' ')
$start.WorkingDirectory=$Runtime
$start.UseShellExecute=$false
$launcher=[Diagnostics.Process]::Start($start)
try {
    if(!$launcher.WaitForExit(30000)){$launcher.Kill();throw 'GUI launcher timed out'}
    Assert ($launcher.ExitCode -eq 7) 'GUI launcher lost child exit status'
} finally { $launcher.Dispose() }
$launch=Get-Content -LiteralPath $report -Raw -Encoding UTF8 | ConvertFrom-Json
Assert ($launch.Console -eq 0 -and $launch.Apartment -eq 'STA' -and $launch.Text -ceq $sample) 'GUI launcher changed console, apartment or argument'
foreach($path in $launch.Runtime,$launch.Working){
    Assert ([IO.File]::ReadAllText((Join-Path $path $name)) -ceq $marker) 'GUI launcher used the wrong runtime directory'
}
'Version, maintenance dispatch, calibration TIFF, landscape rendering and GUI launcher passed.'
