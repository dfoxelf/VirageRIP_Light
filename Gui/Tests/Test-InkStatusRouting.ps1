# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

<#
.SYNOPSIS
Tests how the GUI reads and reports ink status for each output method.

.DESCRIPTION
Uses simulated device responses to check native arguments, deferred automatic
queries and localized errors without opening a physical printer.

.EXAMPLE
./Gui/Tests/Test-InkStatusRouting.ps1
#>

$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Forms.ps1')
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Tools.ps1')
<#
.SYNOPSIS
Returns the original resource key so the test can assert messages without localization.

.DESCRIPTION
Returns an untranslated string for predictable assertions.

.PARAMETER Text
Source phrase returned unchanged.

.INPUTS
None.

.OUTPUTS
System.String. Original resource phrase.
#>
function Get-VirageText([string]$Text){return $Text}
<#
.SYNOPSIS
Returns the selected value from a fake ink-routing control.

.DESCRIPTION
Uses the simple Value property exposed by the test double.

.PARAMETER Control
Fake selector with a Value property.

.INPUTS
None.

.OUTPUTS
System.Object. Value exposed by the fake selector.
#>
function Get-Choice($Control){return $Control.Value}
<#
.SYNOPSIS
Returns the device protocol response needed by the ink-routing fixture.

.DESCRIPTION
Returns the expected protocol marker without launching the native executable.

.PARAMETER Runtime
Runtime location argument received by the simulated query.

.PARAMETER Exe
Executable name received by the simulated query.

.PARAMETER Arguments
Native arguments received by the simulated query.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Fake successful protocol response.
#>
function Invoke-VirageQuery($Runtime,$Exe,$Arguments){return @{Output='escputil-d4/1'}}
<#
.SYNOPSIS
Captures the error reported by the ink-routing code for assertions.

.DESCRIPTION
Saves the diagnostic in script state for the next assertion.

.PARAMETER Message
Diagnostic recorded by the fixture.

.INPUTS
None.
#>
function Show-Problem([string]$Message){$script:problem=$Message}
<#
.SYNOPSIS
Records the executable and arguments requested by the ink query fixture.

.DESCRIPTION
Returns in-memory streams and records the intended invocation.

.PARAMETER Exe
Executable path recorded by the fixture.

.PARAMETER Arguments
Native arguments recorded by the fixture.

.PARAMETER Directory
Working directory supplied by the ink-status code.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Process double with reader objects for its
streams.
#>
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
    Model=[pscustomobject]@{Value='escp2-3880';Enabled=$true}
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
Remove-Item Function:\Get-VirageText
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Localization.psm1') -Force
<#
.SYNOPSIS
Captures the last ink-routing journal message for assertions.

.DESCRIPTION
Updates the saved journal message used by the assertions.

.PARAMETER Text
Message recorded by the test double.

.PARAMETER Role
Severity passed by the code under test.

.INPUTS
None.
#>
function Add-Log([string]$Text,[string]$Role){$script:lastLog=$Text}
$ui.Status=[pscustomobject]@{Text='';ForeColor=$null}
$ui.ConnectionStatus=[pscustomobject]@{Text='';ForeColor=$null}
$ui.FindNetworkPrinter=[pscustomobject]@{Enabled=$false}
$ui.CheckConnection=[pscustomobject]@{Enabled=$false;UseVisualStyleBackColor=$true;BackColor=$null;ForeColor=$null}
$toolTip=[pscustomobject]@{}
$toolTip | Add-Member ScriptMethod SetToolTip {param($Control,$Text)}
<#
.SYNOPSIS
Returns a theme role unchanged for the ink-routing fixture.

.DESCRIPTION
Uses a role string as the fixture colour so tests can inspect it.

.PARAMETER Role
Semantic colour key returned unchanged.

.INPUTS
None.

.OUTPUTS
System.Object. Role passed by the caller.
#>
function Get-VirageThemeColor($Role){return $Role}
<#
.SYNOPSIS
Stubs Windows theme drawing in the ink-routing fixture.

.DESCRIPTION
Provides a no-op stand-in for the WinForms theme refresh.

.INPUTS
None.
#>
function Update-ConnectionResultTheme {}
$fakeProcess=[pscustomobject]@{HasExited=$true;ExitCode=1}
$fakeProcess | Add-Member ScriptMethod Dispose {}
$busy='Wait until the selected Windows print queue is empty before reading Epson ink levels.'
$unavailable='Ink levels could not be read through the Windows queue. Check that the printer is on and connected.'
$unverified='Printer connectivity could not be verified for this Windows port.'
$ui.Transport.Value='RAW'
foreach($language in Get-VirageLanguages){
    Set-VirageLanguage $language.Value
    foreach($case in @(@($busy,$busy),@('The Windows queue could not return ink levels (Epson BiDi 0x80070015).',$unavailable))){
        $state=@{Ready=$false;Busy=$false;DeviceTask=@{
            Process=$fakeProcess;QueueStatus=$true
            Output=(New-Object IO.StringReader('')).ReadToEndAsync()
            Error=(New-Object IO.StringReader($case[0])).ReadToEndAsync()
        }}
        Pump-InkStatus
        $expected=Get-VirageText $case[1]
        if($ui.InkStatus.Text -cne $expected -or $ui.Status.Text -cne $expected -or $script:lastLog -cne $case[0]){
            throw ('Queue ink error was not localized or logged: '+$language.Value)
        }
        if($language.Value -notlike 'en-*' -and $expected -ceq $case[1]){
            throw ('Untranslated queue ink error: '+$language.Value)
        }
    }
    $worker=[pscustomobject]@{}
    $worker | Add-Member ScriptMethod EndInvoke { throw 'RPC server unavailable' }
    $worker | Add-Member ScriptMethod Dispose {}
    $state.ConnectionWork=@{Worker=$worker;Pending=@{IsCompleted=$true};Command='Get-VirageRawQueueConnection';Current=$true}
    Pump-ConnectionWork
    $expected=Get-VirageText $unverified
    if($ui.ConnectionStatus.Text -cne $expected -or $script:lastLog -notmatch 'RPC server unavailable'){
        throw ('Queue check error was not localized or logged: '+$language.Value)
    }
    if($language.Value -notlike 'en-*' -and $expected -ceq $unverified){
        throw ('Untranslated queue check error: '+$language.Value)
    }
}
Set-VirageLanguage 'de-DE'
Update-VirageStatus
if($ui.InkStatus.Text -cne (Get-VirageText $unavailable)){throw 'Queue ink status did not follow language change'}
'Ink status: queue/USB/TCP routing, timeout, deferral, duplicate suppression and queue errors in 27 locales passed.'
