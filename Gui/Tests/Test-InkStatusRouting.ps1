# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Forms.ps1')
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Tools.ps1')
function Get-VirageText([string]$Text){return $Text}
function Get-Choice($Control){return $Control.Value}
function Invoke-VirageQuery($Runtime,$Exe,$Arguments){return @{Output='escputil-d4/1'}}
function Show-Problem([string]$Message){$script:problem=$Message}
function New-VirageProcess($Exe,$Arguments,$Directory){
    $script:started=@{Exe=$Exe;Arguments=$Arguments}
    return [pscustomobject]@{StandardOutput=(New-Object IO.StringReader(''));StandardError=(New-Object IO.StringReader(''))}
}
$runtime='C:\test-runtime';$editors=@()
$ui=@{
    Transport=[pscustomobject]@{Value='RAW'}
    Queue=[pscustomobject]@{Value='Очередь Epson 3880 with spaces'}
    Usb=[pscustomobject]@{Value='explicit USB device'}
    HostBox=[pscustomobject]@{Text='192.0.2.1'}
    Model=[pscustomobject]@{Value='escp2-3880'}
    InkBars=[pscustomobject]@{Controls=(New-Object Collections.ArrayList)}
    InkStatus=[pscustomobject]@{Text=''}
    Start=[pscustomobject]@{Enabled=$true}
    Stop=[pscustomobject]@{Enabled=$false}
    Progress=[pscustomobject]@{Style='Blocks'}
}
foreach($case in @(@('RAW','--status-queue',$ui.Queue.Value,30),@('USB','--status-usb',$ui.Usb.Value,15),@('TCP','--status-tcp',$ui.HostBox.Text,15))){
    $state=@{Busy=$false;DeviceTask=$null;Capabilities=@{}}
    $ui.Transport.Value=$case[0];$script:started=$null;$script:problem=$null
    Start-InkStatus
    if($script:problem){throw $script:problem}
    $expected=@($case[1],$case[2]);if($case[0] -eq 'RAW'){$expected+='--json'};$expected+=@('--model','escp2-3880')
    if(($script:started.Arguments -join '|') -cne ($expected -join '|')){throw ('Wrong status route: '+$case[0])}
    if($state.DeviceTask.TimeoutSeconds -ne $case[3]){throw 'Wrong status timeout'}
}
$ui.Transport.Value='RAW';$ui.Queue.Value='';$state.DeviceTask=$null;$script:started=$null;$script:problem=$null
Start-InkStatus
if($script:started -or $script:problem -ne 'Select a Windows print queue.'){throw 'Empty queue accepted'}
$ui.Transport.Value='File';$script:problem=$null
Start-InkStatus
if(-not $script:problem -or $script:started){throw 'File destination queried as a printer'}
foreach($case in @(@('RAW','--status-queue'),@('USB','--status-usb'),@('TCP','--status-tcp'))){
    $ui.Transport.Value=$case[0];$ui.Queue.Value='Test queue'
    $state=@{Ready=$true;Busy=$true;DeviceTask=$null;Capabilities=@{}}
    $script:started=$null;$script:problem=$null
    Request-InkStatus;Pump-RequestedInkStatus
    if($script:started -or -not $state.InkStatusRequested){throw 'Automatic status was not deferred while busy'}
    $state.Busy=$false;Pump-RequestedInkStatus
    if($script:started.Arguments[0] -ne $case[1] -or $state.InkStatusRequested){throw ('Automatic status route: '+$case[0])}
    $state.DeviceTask=$null;$script:started=$null
    Request-InkStatus;Pump-RequestedInkStatus
    if($script:started -or $script:problem){throw 'Duplicate automatic status query'}
}
$ui.Transport.Value='File'
Request-InkStatus;Pump-RequestedInkStatus
if($script:started -or $script:problem){throw 'Automatic status ran for a file destination'}
'Ink status: manual and automatic queue/USB/TCP routing, timeout, deferral and duplicate suppression passed.'
