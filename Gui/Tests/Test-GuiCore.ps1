# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Tests the printer capabilities and native commands used by the GUI.

.DESCRIPTION
Checks the installed XML catalog, command arguments, PRN generation and print
geometry against an existing build.

.PARAMETER RuntimeDirectory
Directory containing the built RIP and its XML data.

.PARAMETER ReportPath
Optional path for the JSON report.

.EXAMPLE
./Gui/Tests/Test-GuiCore.ps1 -RuntimeDirectory ./dist
#>

param([string]$RuntimeDirectory,[string]$ReportPath='')
$ErrorActionPreference='Stop'
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Core.psm1') -Force
$work=Join-Path ([IO.Path]::GetTempPath()) ('VirageGuiCore-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$results=New-Object 'Collections.Generic.List[object]'
<#
.SYNOPSIS
Fails the test when the named GUI core assertion is false.

.DESCRIPTION
Records successful checks and reports failures with their case name.

.PARAMETER Condition
Assertion result.

.PARAMETER Name
Test label used in the report.

.INPUTS
None.
#>
function Check([bool]$Condition,[string]$Name){
    if(-not $Condition){throw ('FAIL: '+$Name)}
    $results.Add([pscustomobject]@{test=$Name;passed=$true})
}
<#
.SYNOPSIS
Verifies that invalid settings are rejected by the supplied action.

.DESCRIPTION
Runs the test action and checks that it fails as expected.

.PARAMETER Action
Script block that should throw.

.PARAMETER Name
Test case label.

.INPUTS
None.
#>
function Reject([scriptblock]$Action,[string]$Name){
    $rejected=$false;try{& $Action}catch{$rejected=$true}
    Check $rejected $Name
}
foreach($case in @(
    @{input=@(30,20,0);active=3;expected='30,20,50'},
    @{input=@(100,100,100);active=3;expected='100,0,0'},
    @{input=@(0,0,0);active=3;expected='100,0,0'},
    @{input=@(0,60,40);active=1;expected='100,0,0'}
)){
    $actual=Get-VirageNormalizedBlend $case.input $case.active
    Check (($actual -join ',') -eq $case.expected) ('Normalize blend: '+$case.expected)
}
foreach($case in @(
    @{input=@(40,30,30);index=1;value=90;active=3;expected='10,90,0'},
    @{input=@(40,30,30);index=1;value=0;active=3;expected='40,0,60'},
    @{input=@(100,0,0);index=2;value=20;active=3;expected='80,0,20'},
    @{input=@(30,70,0);index=0;value=55;active=2;expected='55,45,0'},
    @{input=@(30,70,0);index=0;value=0;active=2;expected='0,100,0'}
)){
    $actual=Set-VirageBlendWeight $case.input $case.index $case.value $case.active
    Check (($actual -join ',') -eq $case.expected) ('Cyclic blend: '+$case.expected)
}
$caps=Get-VirageCapabilities $RuntimeDirectory 'escp2-p600'
Check (($caps.BlackPositions -join ',') -eq 'Installed,Photo,Matte') 'P600 offers black ink positions'
$models=@(Get-VirageCatalog $RuntimeDirectory)
Check ($models.Count -ge 40) 'XML catalog loaded'
$photo1430=@($models | Where-Object Value -eq 'escp2-artisan1430')
Check ($photo1430.Count -eq 1 -and $photo1430[0].Label -eq 'Epson Stylus Photo 1500W / Artisan 1430') 'One profile for both regional names'
foreach($name in 'EPSON Stylus Photo 1500W','Stylus Photo 1500 Series','EPSON Artisan 1430 Series'){
    Check ((Resolve-ViragePrinterModel @($name) $models) -eq 'escp2-artisan1430') ('Regional printer name: '+$name)
}
Check (-not (Resolve-ViragePrinterModel @('Epson Stylus Color 1500') $models)) 'Stylus Color 1500 is not a 1500W alias'
Check (-not (Resolve-ViragePrinterModel @('Epson XP-15000 Series','EPSON Artisan 1430') $models)) 'Conflicting device names are not auto-selected'
foreach($model in $models){
    $c=Get-VirageCapabilities $RuntimeDirectory $model.Value
    if($model.Value -match '^escp2-(?:xp[0-9]+|p50)$'){
        Check (($c.BlackPositions -join ',') -eq 'Installed') ('Installed black only: '+$model.Value)
        $unsupported=@($c.Advanced.Keys | Where-Object { $_ -notin @('Weave','BandEnhancement') })
        Check ($unsupported.Count -eq 0) ('No unsupported mechanical controls: '+$model.Value)
    }
    foreach($id in $c.Options.InputSlot){Check ($c.FeedLabels.ContainsKey($id) -and [bool]$c.FeedLabels[$id]) ('XML input-slot label: '+$model.Value+' '+$id)}
    Check ($c.Options.InputSlot.Count -gt 0 -and @($c.Options.InputSlot|Where-Object{-not(Test-ViragePhysicalSource $_)}).Count -eq 0) ('Physical feeds: '+$model.Value)
}
foreach($name in @('Auto','Automatic','Auto Select','Auto Cont.','auto_cont','None')){
    Check (-not(Test-ViragePhysicalSource $name)) ('Hidden feed: '+$name)
}
$source=Join-Path $work 'Изображение & $FILE.pgm'
$header=[Text.Encoding]::ASCII.GetBytes(('P5'+[char]10+'64 32'+[char]10+'255'+[char]10))
$pixels=New-Object byte[] (64*32);for($i=0;$i -lt $pixels.Length;$i++){$pixels[$i]=$i%256}
$file=[IO.File]::Create($source);try{$file.Write($header,0,$header.Length);$file.Write($pixels,0,$pixels.Length)}finally{$file.Dispose()}
$curve=Join-Path $work "Профиль &'x.quad"
$lines=New-Object 'Collections.Generic.List[string]';$lines.Add('## QuadToneRIP K,C,M,Y')
foreach($ink in @('K','C','M','Y')){$lines.Add('# '+$ink+' Curve');for($i=0;$i -lt 256;$i++){$lines.Add([string]$(if($ink -eq 'K'){$i*257}else{0}))}}
[IO.File]::WriteAllLines($curve,$lines.ToArray(),(New-Object Text.UTF8Encoding($false)))
<#
.SYNOPSIS
Returns baseline GUI settings for testing native argument construction.

.DESCRIPTION
Builds an independent settings snapshot for each command-line scenario.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Baseline settings for one argument construction test.
#>
function New-TestSettings{
    @{
        Driver='escp2-p600';Black='Installed';Resolution='720sw';Media='Plain';Slot='Standard';Page='A6';Dither='Ordered';Direction='Unidirectional'
        RasterDepth='auto';Input=$source;Output=(Join-Path $work 'Результат & data.prn');WidthMm=105;HeightMm=148;Dpi=360;Copies=1;Fit=$true;Rotation='auto';Position=$false;LeftMm=3.2;TopMm=3.2
        Mode='Profile';CalSlot='K';CalLimit=100;Curves=@($curve,'','');Weights=@(@(100,100,100),@(0,0,0),@(0,0,0));Gamma=0;Limit=0
        Transport='File';Host='';Port=9100;Usb='';Queue=''
    }
}
$s=New-TestSettings;$arguments=New-VirageJobArguments $s $caps
Check ($arguments -contains $source -and $arguments -contains $curve -and $arguments -contains '--ripBlend3S') 'Paths remain individual native arguments'
$process=New-VirageProcess (Join-Path $RuntimeDirectory 'virage-print.exe') ($arguments+@('--title','A "quoted" title & $DATA\')) $RuntimeDirectory
try{
    $outTask=$process.StandardOutput.ReadToEndAsync();$errTask=$process.StandardError.ReadToEndAsync()
    Check ($process.WaitForExit(30000)) 'Native process finishes'
    $outTask.GetAwaiter().GetResult()|Out-Null;$log=$errTask.GetAwaiter().GetResult()
    Check ($process.ExitCode -eq 0 -and (Test-Path -LiteralPath $s.Output) -and (Get-Item -LiteralPath $s.Output).Length -gt 128) 'Unicode, spaces, quotes and metacharacters: file-only rendering'
    Check ($log -match 'error=0') 'Native output stream succeeds'
}finally{if(-not $process.HasExited){$process.Kill()};$process.Dispose()}
foreach($pair in @(@('Gamma',-16),@('Gamma',16),@('Limit',-51),@('Limit',51),@('Copies',0),@('Page','Missing'),@('Slot','Auto'),@('Resolution','Missing'))){
    $s=New-TestSettings;$s[$pair[0]]=$pair[1]
    Reject {New-VirageJobArguments $s $caps|Out-Null} ('Reject invalid '+$pair[0]+' '+$pair[1])
}
$s=New-TestSettings;$s.RasterDepth='15'
Reject {New-VirageJobArguments $s $caps|Out-Null} 'Reject unsupported raster depth'
$future=$caps.PSObject.Copy();$future.RasterDepthSupported=$true
foreach($depth in @('8','16')){
    $s=New-TestSettings;$s.RasterDepth=$depth;$arguments=New-VirageJobArguments $s $future
    $index=[array]::IndexOf($arguments,'--raster-depth')
    Check ($index -ge 0 -and $arguments[$index+1] -eq $depth) ('Manual raster depth argument: '+$depth)
}
if(-not $caps.RasterDepthSupported){
    $s=New-TestSettings;$s.RasterDepth='16'
    Reject {New-VirageJobArguments $s $caps|Out-Null} 'Reject fake raster selection with an older EXE'
}
foreach($kind in @('Thumbnail','Layout')){
    $s=New-TestSettings;$s.Transport='TCP';$s.Host='127.0.0.1'
    $arguments=New-ViragePreviewArguments $s $caps $kind (Join-Path $work 'thumb.bmp')
    Check (@($arguments|Where-Object{$_ -in @('--output','--host','--usb','--printer','--export-profile','--ripCurve1','--cal-slot','--cal-image')}).Count -eq 0) ('Preview uses only image and layout options: '+$kind)
}
$s=New-TestSettings
$s.Curves[0]=Join-Path $work 'unavailable.quad'
Reject {New-VirageJobArguments $s $caps|Out-Null} 'Print still requires a valid profile'
$arguments=New-ViragePreviewArguments $s $caps 'Layout'
$pose=(Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' $arguments).Output|ConvertFrom-Json
Check ($pose.width_pt -gt 0 -and $pose.height_pt -gt 0) 'Unavailable curves do not block image placement'
$s=New-TestSettings;$s.Crop=@(2,3,20,30)
$arguments=New-VirageJobArguments $s $caps
Check ($arguments -contains '--crop-pixels' -and $arguments -contains '2,3,20,30') 'Print forwards source crop in pixels'
$preview=New-ViragePreviewArguments $s $caps 'Layout'
Check ($preview -contains '--crop-pixels') 'Native layout uses the print crop'
$preview=New-ViragePreviewArguments $s $caps 'Thumbnail' (Join-Path $work 'uncropped.bmp')
Check ($preview -notcontains '--crop-pixels' -and ($s.Crop -join ',') -eq '2,3,20,30') 'Thumbnail retains full source without changing job crop'
foreach($crop in @(@(1,2,0,4),@(-1,2,3,4),@(1,2,3),@(0,0,3.5,4))){
    $s.Crop=$crop;Reject {New-VirageJobArguments $s $caps|Out-Null} 'Reject malformed source crop'
}
$s=New-TestSettings;$s.Flip=$true
$arguments=New-VirageJobArguments $s $caps
$mirrorFlag=if($caps.MirrorAxisSupported){'--mirror-axis'}else{'--flip'}
Check ($arguments -contains $mirrorFlag) 'Mirror enabled for printing'
if($caps.MirrorAxisSupported){
    Check ($arguments[[array]::IndexOf($arguments,'--mirror-axis')+1] -eq 'horizontal') 'Portrait mirror changes left and right'
    $s.ViewTurned=$true
    $turnedArguments=New-VirageJobArguments $s $caps
    Check ($turnedArguments[[array]::IndexOf($turnedArguments,'--mirror-axis')+1] -eq 'vertical') 'Landscape mirror follows displayed page'
    $s.ViewTurned=$false
}
$arguments=New-ViragePreviewArguments $s $caps 'Thumbnail' (Join-Path $work 'mirror-source.bmp')
Check ($arguments -notcontains $mirrorFlag -and $s.Flip) 'Thumbnail cache remains original when mirror is enabled'
$s.Flip=$false;$arguments=New-VirageJobArguments $s $caps
Check ($arguments -notcontains $mirrorFlag) 'Mirror can be disabled'
$feeds=Get-VirageFeedCatalog $RuntimeDirectory 'escp2-p900'
Check ($feeds.Velvet -eq 'Manual Sheet Guide' -and $feeds.Matte -eq 'Manual Feed (Front)') 'P900 feed IDs resolve to XML captions'
$feeds=Get-VirageFeedCatalog $RuntimeDirectory 'escp2-r2880'
Check ($feeds.Velvet -eq 'Manual Sheet Guide') 'R2880 feed IDs resolve to XML captions'
# Old preferences could carry Fit=true and manual coordinates simultaneously.
$s=New-TestSettings;$s.Position=$true;$s.LeftMm=20;$s.TopMm=30
$arguments=New-VirageJobArguments $s $caps
Check ($arguments -contains '--fit-page' -and $arguments -notcontains '--left' -and $arguments -notcontains '--top') 'Fit ignores stale manual origins'
$preview=New-ViragePreviewArguments $s $caps 'Layout'
$pose=(Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' $preview).Output|ConvertFrom-Json
Check ([math]::Abs(2*$pose.left_pt+$pose.width_pt-$pose.bounds[0]-$pose.bounds[2]) -lt 0.00001 -and [math]::Abs(2*$pose.top_pt+$pose.height_pt-$pose.bounds[1]-$pose.bounds[3]) -lt 0.00001) 'Native fit centers horizontally and vertically despite old origins'
$s.Fit=$false;$s.Rotation='0'
$preview=New-ViragePreviewArguments $s $caps 'Layout'
$pose=(Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' $preview).Output|ConvertFrom-Json
Check ([math]::Abs($pose.left_pt-20*72/25.4) -lt 0.00001 -and [math]::Abs($pose.top_pt-30*72/25.4) -lt 0.00001) 'Manual coordinates retained when fit is off'
if($caps.ViewCoordinatesSupported){
    $s.ViewCoordinates=$true;$s.ViewTurned=$true;$s.Rotation='90'
    $preview=New-ViragePreviewArguments $s $caps 'Layout'
    Check ($preview -contains '--view-coordinates') 'Landscape routes left/top in the displayed frame'
    $pose=(Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' $preview).Output|ConvertFrom-Json
    Check ([math]::Abs($pose.left_pt-30*72/25.4) -lt 0.00001 -and
        [math]::Abs($pose.page_height_pt-$pose.top_pt-$pose.height_pt-20*72/25.4) -lt 0.00001) 'Landscape left/top preserve the visible axes'
    $s.Position=$false
    $capWithViewOrigin=$caps.PSObject.Copy()
    $capWithViewOrigin.ViewOriginSupported=$true
    $argsWithViewOrigin=New-VirageJobArguments $s $capWithViewOrigin
    Check ($argsWithViewOrigin -contains '--view-coordinates' -and $argsWithViewOrigin -notcontains '--left' -and $argsWithViewOrigin -notcontains '--top') 'Landscape automatic placement uses the displayed printable corner'
    $preview=New-ViragePreviewArguments $s $capWithViewOrigin 'Layout'
    Check ($preview -contains '--view-coordinates') 'Landscape preview uses the same automatic placement as print'
    $thumbnail=New-ViragePreviewArguments $s $capWithViewOrigin 'Thumbnail' (Join-Path $work 'thumb.bmp')
    Check ($thumbnail -notcontains '--view-coordinates') 'Source thumbnail does not use layout coordinates'
    $capWithViewOrigin.ViewOriginSupported=$false
    Check ((New-VirageJobArguments $s $capWithViewOrigin) -notcontains '--view-coordinates') 'Do not pass automatic view coordinates to older runtimes'
}
if($caps.Advanced.ContainsKey('ScanDryTime')){
    $s=New-TestSettings
    $s.Advanced=@{ScanDryTime='0.5'}
    $advanced=New-VirageJobArguments $s $caps
    Check ($advanced -contains 'ScanDryTime=0.5') 'Selected dry time reaches the job'
    $s.Advanced.ScanDryTime='255'
    Reject {New-VirageJobArguments $s $caps|Out-Null} 'Reject an advanced setting outside the model choices'
}
$s=New-TestSettings;$s.Weights[0][1]=99
Reject {New-VirageJobArguments $s $caps|Out-Null} 'Reject non-normalized weights'
$s=New-TestSettings;$s.Weights[1][1]=1;$s.Weights[0][1]=99
Reject {New-VirageJobArguments $s $caps|Out-Null} 'Reject missing weighted curve'
$s=New-TestSettings;$s.Output=$source
Reject {New-VirageJobArguments $s $caps|Out-Null} 'Reject same input/output path'
foreach($mode in @('Single','Chart')){
    $s=New-TestSettings;$s.Mode=$mode;$s.Curves=@('','','');$s.Gamma=15;$s.Limit=50
    $arguments=New-VirageJobArguments $s $caps
    Check ($arguments -contains '--ripCalLimit' -and $arguments -notcontains '--ripCurve1' -and $arguments -notcontains '--ripGamma' -and $arguments -notcontains '--ripLimit') ('Existing calibration without profile adjustments: '+$mode)
}
foreach($transport in @('TCP','USB','RAW')){
    $s=New-TestSettings;$s.Transport=$transport;$s.Host='127.0.0.1';$s.Usb='USB selector';$s.Queue='Queue name'
    $arguments=New-VirageJobArguments $s $caps
    $switch=@{TCP='--host';USB='--usb';RAW='--printer'}[$transport]
    Check ($arguments -contains $switch -and $arguments -notcontains '--output') ('Only selected transport: '+$transport)
}
$s=New-TestSettings;$s.Transport='TCP';$s.Host='http://192.0.2.1'
Reject {New-VirageJobArguments $s $caps|Out-Null} 'Reject URL as printer host'
$s=New-TestSettings;$s.Page='Custom';$arguments=New-VirageJobArguments $s $caps
Check ($arguments -contains '297.63779528x419.52755906') 'Custom millimeters converted to points'
$previousCulture=[Threading.Thread]::CurrentThread.CurrentCulture
try{
    [Threading.Thread]::CurrentThread.CurrentCulture=New-Object Globalization.CultureInfo('ru-RU')
    Check ((ConvertTo-VirageNumber 25.4) -eq '25.4') 'Invariant CLI decimals'
}finally{[Threading.Thread]::CurrentThread.CurrentCulture=$previousCulture}
$command=Format-ViragePowerShellCommand 'C:\Program Files\Virage\virage-print.exe' @($curve,'$DATA & text')
Check ($command.Contains("''x.quad'") -and $command.Contains("'"+'$DATA & text'+"'")) 'Copied command uses literal PowerShell arguments'
if($ReportPath){[IO.File]::WriteAllText($ReportPath,($results.ToArray()|ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding($false)))}
'GUI core checks passed: '+$results.Count
