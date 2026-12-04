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
function Start-TestTool([string]$Tool,[string[]]$Arguments) {
    $start=[Diagnostics.ProcessStartInfo]::new((Join-Path $Runtime $Tool))
    $start.Arguments=($Arguments | ForEach-Object {ConvertTo-VirageNativeArgument $_}) -join ' '
    $start.WorkingDirectory=$Runtime
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    return [Diagnostics.Process]::Start($start)
}
function Run-Tool([string]$Tool,[string[]]$Arguments,[bool]$Succeeds=$true) {
    $process=Start-TestTool $Tool $Arguments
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
$catalog=[xml](Get-Content -LiteralPath (Join-Path $Data 'printers/escp2.xml') -Raw -Encoding UTF8)
foreach($driver in 'escp2-p900','escp2-r2880','escp2-xp760'){
    Assert ($null -ne $catalog.SelectSingleNode("//*[local-name()='printer' and @driver='$driver']")) "Missing XML printer $driver"
    $options=(Run-Tool 'virage-print.exe' @('--driver',$driver,'--list-options')).Output
    foreach($name in 'Resolution','MediaType','InputSlot'){
        Assert ($options -match "(?m)^${name}:\s+\S") "Missing $name for $driver"
    }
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

# Fixed-drop Ordered New must emit the same one-level raster as Ordered.
$fixedDropArgs=@('--driver','escp2-p600','--resolution','1440x720sw','--media','Plain','--slot','Standard',
    '--page','A6','--cal-slot','K','--input',$landscape)
$fixedDropHashes=@()
foreach($code in '1','2','3'){
    $baseline=Join-Path $work ('fixed-ordered-'+$code+'.prn')
    $candidate=Join-Path $work ('fixed-ordered-new-'+$code+'.prn')
    [void](Run-Tool 'virage-print.exe' ($fixedDropArgs+@('--dither','Ordered','--fixed-drop',$code,'--output',$baseline)))
    [void](Run-Tool 'virage-print.exe' ($fixedDropArgs+@('--dither','OrderedNew','--fixed-drop',$code,'--output',$candidate)))
    $hash=(Get-FileHash -LiteralPath $candidate).Hash
    Assert ($hash -eq (Get-FileHash -LiteralPath $baseline).Hash) "Ordered New changed the fixed-drop raster for code $code"
    $fixedDropHashes+=$hash
}
Assert (@($fixedDropHashes | Sort-Object -Unique).Count -eq 3) 'Ordered New produced identical output for different fixed drop codes'

# Fill Page must use all four printable margins and retain every source pixel.
foreach($rotation in '0','90'){
    $argsStretch=$fixedDropArgs+@('--rotate',$rotation,'--stretch-to-printable')
    $layout=(Run-Tool 'virage-print.exe' ($argsStretch+@('--layout-info'))).Output | ConvertFrom-Json
    $left=[math]::Max(0.0,$layout.bounds[0]);$top=[math]::Max(0.0,$layout.bounds[1])
    $right=[math]::Min($layout.page_width_pt,$layout.bounds[2]);$bottom=[math]::Min($layout.page_height_pt,$layout.bounds[3])
    Assert ([math]::Abs($layout.left_pt-$left) -lt 0.001 -and [math]::Abs($layout.top_pt-$top) -lt 0.001 -and
        [math]::Abs($layout.width_pt-($right-$left)) -lt 0.001 -and
        [math]::Abs($layout.height_pt-($bottom-$top)) -lt 0.001 -and
        $layout.crop_x -eq 0 -and $layout.crop_y -eq 0 -and
        $layout.source_width*$layout.source_height -eq $width*$height) "Fill Page lost pixels or missed a margin ($rotation)"
}

# The shared XP-750/XP-760 model has a normal top margin and supports 4x6 full bleed.
foreach($driver in 'escp2-xp750','escp2-xp760'){
    $photoArgs=@('--driver',$driver,'--resolution','2880x2880sw','--media','GlossyPhoto',
        '--slot','UpperFront','--page','w288h432','--input',$landscape,'--fit-page','--layout-info')
    $photo=(Run-Tool 'virage-print.exe' $photoArgs).Output | ConvertFrom-Json
    Assert (($photo.bounds -join ',') -eq '9,9,279,423') "Incorrect 4x6 sheet margins for ${driver}"
    $fullBleed=(Run-Tool 'virage-print.exe' ($photoArgs+@('--set','FullBleed=true'))).Output | ConvertFrom-Json
    Assert ($fullBleed.bounds[1] -le 0 -and $fullBleed.bounds[3] -ge $fullBleed.page_height_pt) "4x6 full bleed lost for ${driver}"
}
# Verify the physical front tray selectors in the generated XP-760 4x6 stream.
foreach($feed in @(@('LowerFront',2),@('UpperFront',1))){
    $file=Join-Path $work ("xp760-"+$feed[0]+".prn")
    $args=@('--driver','escp2-xp760','--resolution','2880x2880sw','--media','GlossyPhoto',
        '--slot',$feed[0],'--page','w288h432','--input',$landscape,'--cal-slot','K','--output',$file)
    [void](Run-Tool 'virage-print.exe' $args)
    $stream=[Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($file))
    $selector='PP'+[Text.Encoding]::ASCII.GetString([byte[]]@(3,0,0,1,$feed[1]))
    Assert ($stream.Contains($selector)) ("XP-760 sent the wrong tray selector for "+$feed[0])
}
# A receiver that stops reading must not hold up cancellation of direct TCP.
$cancelSource=Join-Path $work 'cancel-stream.pgm'
$inputFile=[IO.File]::Create($cancelSource)
try {
    $header=[Text.Encoding]::ASCII.GetBytes("P5`n4096 4096`n255`n")
    $inputFile.Write($header,0,$header.Length)
    $block=[byte[]]::new(65536)
    ([Random]::new(42)).NextBytes($block)
    for($i=0;$i -lt 256;$i++){$inputFile.Write($block,0,$block.Length)}
}finally{$inputFile.Dispose()}
$signalName='Local\VirageRIP-Cancel-'+[guid]::NewGuid().ToString('N')
$signal=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::ManualReset,$signalName)
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$sender=$null;$peer=$null
try {
    $listener.Server.ReceiveBufferSize=4096
    $listener.Start()
    $incoming=$listener.AcceptSocketAsync()
    $port=[string]$listener.LocalEndpoint.Port
    $sender=Start-TestTool 'virage-print.exe' ($printArgs+@('--input',$cancelSource,'--host','127.0.0.1','--port',$port,'--buffer-kib','4','--cancel-event',$signalName))
    $err=$sender.StandardError.ReadToEndAsync()
    Assert ($incoming.Wait(20000)) 'Direct print did not connect to the test receiver'
    $peer=$incoming.Result
    $peer.ReceiveTimeout=3000
    $block=[byte[]]::new(4096)
    Assert ($peer.Receive($block) -gt 0) 'Direct print did not send any data before cancellation'
    Start-Sleep -Milliseconds 250
    Assert (!$sender.HasExited) 'Direct print completed before cancellation could be tested'
    $elapsed=[Diagnostics.Stopwatch]::StartNew()
    [void]$signal.Set()
    Assert ($sender.WaitForExit(3000)) 'Cancellation waited for the blocked TCP receiver'
    $elapsed.Stop()
    Assert ($sender.ExitCode -eq 130 -and $err.Result -match 'CANCEL requested=1 direct_stream_closed=1') ('Direct cancellation returned an unexpected result: '+$err.Result)
    Assert ($err.Result -match '(?m)^STREAM .*\bsent=[1-9][0-9]*\b.*\berror=0 cancelled=1') 'Direct cancellation lost the sent-byte count or reported a transport error'
    $reset=$false
    try {while($peer.Receive($block) -gt 0){}}catch [Net.Sockets.SocketException]{
        if($_.Exception.GetBaseException().SocketErrorCode -ne [Net.Sockets.SocketError]::ConnectionReset){throw}
        $reset=$true
    }
    Assert $reset 'Direct cancellation drained the connection instead of resetting it'
    "Direct TCP stream cancelled in $($elapsed.ElapsedMilliseconds) ms with receiver paused."
}finally{
    if($sender){if(!$sender.HasExited){$sender.Kill();$sender.WaitForExit()};$sender.Dispose()}
    if($peer){$peer.Dispose()}
    $listener.Stop()
    $signal.Dispose()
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
'Version, maintenance dispatch, calibration TIFF, landscape rendering, direct TCP cancellation and GUI launcher passed.'
