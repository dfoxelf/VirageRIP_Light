# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
param([string]$FormsPath=(Join-Path (Split-Path $PSScriptRoot -Parent) 'Virage.Gui.Forms.ps1'))
$ErrorActionPreference='Stop'
. $FormsPath
Initialize-VirageQueueControl
function Assert($Value,[string]$Message){if(-not $Value){throw $Message}}
foreach($pair in @(@(0,'Active'),@(0x210,'Active'),@(0x1000,'Active'),@(0x80,'Finished'),@(0x100,'Finished'),@(4,'Deleting'))){
    Assert ([Virage.QueueControl]::Classify(17,'owned title',$pair[0],17,'owned title').State -eq $pair[1]) ('Wrong job classification: '+$pair[0])
}
Assert ([Virage.QueueControl]::Classify(17,'another document',0,17,'owned title').State -eq 'Foreign') 'Reused job ID was accepted'
Assert ([Virage.QueueControl]::Classify(18,'owned title',0,17,'owned title').State -eq 'Foreign') 'Wrong job ID was accepted'
function Add-Log($Text,$Role){if($Text){$script:log+=$Text;$script:logRoles+=$Role}}
function Get-VirageText($Text){return $Text}
function Set-VirageStatus($Text,$Role){$script:statusRole=$Role;if($ui.Status){$ui.Status.Text=$Text}}
$script:log=@()
$script:logRoles=@()
$ui=@{Stop=[pscustomobject]@{Enabled=$false}}
$ui.OpenQueue=[pscustomobject]@{Visible=$true;Enabled=$false}
$ui.Transport=[pscustomobject]@{Text='File';SelectedItem=$null}
$ui.Queue=[pscustomobject]@{Text='A Windows queue';SelectedItem=$null}
foreach($transport in 'File','TCP','USB','RAW'){
    $ui.Transport.Text=$transport
    Update-QueueShortcut
    Assert ($ui.OpenQueue.Visible -and ($ui.OpenQueue.Enabled -eq ($transport -eq 'RAW'))) ('Unexpected print queue button state for '+$transport)
}
$ui.Queue.Text=' '
Update-QueueShortcut
Assert ($ui.OpenQueue.Visible -and -not $ui.OpenQueue.Enabled) 'The print queue button requires a queue name'
function New-State {
    $script:state=@{Busy=$false;Cancelled=$false;DeviceTask=$null;QueueJobs=(New-Object Collections.ArrayList);QueueSubmission=$null;QueueCancelPending=$false;Process=$null}
}
function Start-VirageQueueTask($Job,[bool]$Cancel){
    $script:calls+=@{Queue=$Job.Queue;Id=$Job.Id;Title=$Job.Title;Cancel=$Cancel}
    return [pscustomobject]@{IsCompleted=$false}
}
New-State
$state.QueueSubmission=@{Queue='Exact Windows queue';Title='owned GUID';Id=0}
Register-VirageQueueJob 'VIRAGE_SPOOL_JOB 17'
Assert ($state.QueueJobs.Count -eq 1 -and $ui.Stop.Enabled) 'Cancel unavailable after RIP exits'
Register-VirageQueueJob 'VIRAGE_SPOOL_JOB 17'
Assert ($state.QueueJobs.Count -eq 1) 'Duplicate report registered'
$script:calls=@()
Pump-VirageQueueJobs
Assert ($calls.Count -eq 1 -and -not $calls[0].Cancel) 'Initial status read failed'
Request-VirageQueueCancellation
Assert (-not $ui.Stop.Enabled) 'Duplicate cancellation remains enabled'
$job=$state.QueueJobs[0]
$job.Task=[Threading.Tasks.Task]::FromResult([Virage.QueueResult]::new('Active'))
Pump-VirageQueueJobs
Assert ($calls.Count -eq 2 -and $calls[1].Cancel -and $calls[1].Id -eq 17 -and $calls[1].Queue -ceq 'Exact Windows queue') 'Cancel during an in-flight status query was lost'
$job.Task=[Threading.Tasks.Task]::FromResult([Virage.QueueResult]::new('Error','Access denied'))
Pump-VirageQueueJobs
Assert ($ui.Stop.Enabled -and -not $job.CancelRequested) 'Access-denied cancellation cannot be retried'
$job.Task=[Threading.Tasks.Task]::FromResult([Virage.QueueResult]::new('Foreign'))
Pump-VirageQueueJobs
Assert ($state.QueueJobs.Count -eq 0 -and -not $ui.Stop.Enabled) 'Reused ID retained for cancellation'
New-State
$state.QueueSubmission=@{Queue='Exact Windows queue';Title='late GUID';Id=0}
$state.QueueCancelPending=$true
Register-VirageQueueJob 'VIRAGE_SPOOL_JOB 18'
Assert ($state.QueueJobs[0].CancelRequested) 'Cancel before the native ID report was lost'
foreach($transport in @('TCP','USB','RAW')){
    New-State
    $state.Busy=$true;$state.LastSettings=@{Transport=$transport}
    $state.Process=[pscustomobject]@{HasExited=$false}
    $state.CancelEvent=New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::ManualReset)
    try{
        Update-CancelAvailability
        Assert $ui.Stop.Enabled ('Cancel unavailable during '+$transport+' transfer')
        Stop-GuiJob
        Assert ($state.Cancelled -and $state.CancelEvent.WaitOne(0)) ('Cancellation did not reach '+$transport+' RIP')
    }finally{$state.CancelEvent.Dispose()}
}
'Queue cancellation: exact identity, retained/complete jobs, ID reuse, asynchronous races, errors, late report and TCP/USB/RAW active transfer passed.'


# Completion of the producer must leave direct cancellation available, routed
# to its saved destination even when the user changes the connection controls.
function Start-ToolProcess($Exe,$Arguments,$Completed){
    $script:directCall=@{Exe=$Exe;Arguments=$Arguments;Completed=$Completed}
    $state.Busy=$true
}
foreach($transport in @('USB','TCP')){
    New-State
    $state.DirectJob=@{Transport=$transport;Driver='escp2-p600';Usb='saved USB identity';Host='192.0.2.5';Port=9100}
    Update-CancelAvailability
    Assert $ui.Stop.Enabled ('Direct cancellation unavailable after '+$transport+' transfer')
    Stop-GuiJob
    $expected=@('-q','--cancel-print','--model','escp2-p600')
    if($transport -eq 'USB'){$expected+=@('--usb','saved USB identity')}else{$expected+=@('--host','192.0.2.5')}
    Assert (($directCall.Arguments -join '|') -ceq ($expected -join '|')) ('Wrong saved direct destination: '+$transport)
    Assert ($null -ne $state.DirectJob) 'Lost retry target before native acknowledgement'
    $state.Busy=$false
    & $directCall.Completed
    Assert ($null -eq $state.DirectJob -and -not $ui.Stop.Enabled) 'Acknowledged direct cancellation remained pending'
}
New-State
$state.DirectJob=@{Transport='USB';Driver='escp2-p600';Usb='retry identity'}
Stop-GuiJob
# On failure the completion callback is not called; the target survives.
$state.Busy=$false;Update-CancelAvailability
Assert ($ui.Stop.Enabled -and $state.DirectJob.Usb -ceq 'retry identity') 'Failed direct cancellation cannot be retried'
$state.DeviceTask=@{Active=$true};Update-CancelAvailability
Assert (-not $ui.Stop.Enabled) 'Device status task allowed overlapping cancellation'
function Update-Summary {}
foreach($transport in @('USB','TCP')){
    New-State
    $state.Busy=$true
    $state.LastSettings=@{Transport=$transport;Driver='escp2-p600';Usb='saved USB identity';Host='192.0.2.5'}
    $state.Process=[pscustomobject]@{HasExited=$true;ExitCode=1}
    $state.Process | Add-Member ScriptMethod Dispose {}
    $state.Streams=@()
    $state.DirectBytes=4096
    $state.Started=[datetime]::Now
    $ui.Start=[pscustomobject]@{Enabled=$false}
    $ui.Status=[pscustomobject]@{Text=''}
    $ui.Progress=[pscustomobject]@{Style='Marquee';Value=0}
    $script:directCall=$null
    Stop-GuiJob
    Assert ($state.Cancelled -and -not $ui.Stop.Enabled) ('Cancellation lost after '+$transport+' process exit')
    Pump-GuiJob
    Assert ($directCall.Arguments -contains '--cancel-print') ('No cancellation sent after '+$transport+' output was collected')
    Assert ($statusRole -eq 'Warning') ('Sender exit was reported as printer cancellation failure for '+$transport)
    $state.Busy=$false
    & $directCall.Completed
    Assert ($statusRole -eq 'Success') ('Printer acknowledgement did not update the status for '+$transport)
}
'Direct cancellation after transfer: saved USB/TCP destination, acknowledgement, failure retry and concurrency passed.'

. (Join-Path (Split-Path $FormsPath -Parent) 'Virage.Gui.Tools.ps1')
function Set-ToolsBusy([bool]$Busy){Update-CancelAvailability}
function Show-Problem($Text){$script:problem=$Text}

foreach($case in @(@{Code=3;Direct=$true;Warning=$true},@{Code=1;Direct=$true;Warning=$false},@{Code=3;Direct=$false;Warning=$false})){
    New-State
    $script:problem=$null;$script:log=@();$script:logRoles=@()
    $state.Busy=$true
    if($case.Direct){
        $state.DirectCancelStarted=[datetime]::UtcNow
        $state.DirectJob=@{Transport='TCP';Host='192.0.2.5'}
    }
    $detail='Network cancellation test diagnostic'
    $state.AuxProcess=[pscustomobject]@{HasExited=$true;ExitCode=$case.Code}
    $state.AuxProcess | Add-Member ScriptMethod Dispose {}
    $state.AuxOut=[Threading.Tasks.Task]::FromResult('')
    $state.AuxErr=[Threading.Tasks.Task]::FromResult($detail)
    $state.AuxCompleted={throw 'Cancellation without acknowledgement must not run the success callback'}
    Pump-ToolProcess
    Assert (-not $state.Busy -and !$state.AuxProcess) 'Finished tool remained busy'
    if($case.Warning){
        Assert (!$problem -and $statusRole -eq 'Warning' -and $ui.Status.Text -eq $detail) 'Missing acknowledgement was reported as an error'
        Assert ($log.Count -eq 1 -and $log[0] -eq $detail -and $logRoles[0] -eq 'Warning') 'Missing acknowledgement was not logged once as a warning'
    }else{
        Assert ($problem -like "*exit code: $($case.Code)*") 'A tool failure was suppressed'
    }
    if($case.Direct){Assert $ui.Stop.Enabled 'An unsuccessful or unconfirmed direct request must be available to retry'}
}
'Network cancellation diagnostics: warning without acknowledgement, real errors and manual retry passed.'
