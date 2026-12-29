# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
# Opt-in desktop test: briefly opens the real GUI, using isolated preferences.

<#
.SYNOPSIS
Checks that the main window appears after the startup splash.

.DESCRIPTION
Starts the GUI on the Windows desktop with isolated preferences and verifies
that the window remains visible and usable after the splash closes.

.PARAMETER RuntimeDirectory
Directory containing the built RIP and its XML data.

.PARAMETER GuiScript
Path to the launcher. Defaults to Start-VirageRIP.ps1 in the source GUI directory.

.PARAMETER ReportPath
Optional output path for the JSON report. Defaults to the test work directory.

.EXAMPLE
./Gui/Tests/Test-GuiStartup.ps1 -RuntimeDirectory ./dist
#>

param([Parameter(Mandatory=$true)][string]$RuntimeDirectory,[string]$GuiScript='', [string]$ReportPath='')
$ErrorActionPreference='Stop'
if(-not $GuiScript){$GuiScript=Join-Path (Split-Path $PSScriptRoot -Parent) 'Start-VirageRIP.ps1'}
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
namespace VirageRIP {
 /// <summary>Provides window inspection for the GUI startup test.</summary>
 public static class StartupNative {
  /// <summary>Defines the callback used to enumerate top-level windows.</summary>
  private delegate bool EnumProc(IntPtr hwnd,IntPtr data);
  /// <summary>Visits top-level windows for the test process lookup.</summary>
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc proc,IntPtr data);
  /// <summary>Retrieves the process ID that owns a window.</summary>
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
  /// <summary>Reads the registered class name used to recognize WinForms windows.</summary>
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd,StringBuilder text,int count);
  /// <summary>Reads standard or extended window style bits.</summary>
  [DllImport("user32.dll",EntryPoint="GetWindowLongPtrW")] private static extern IntPtr GetWindowLongPtr(IntPtr hwnd,int index);
  /// <summary>Checks whether Windows marks the window as visible.</summary>
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
  /// <summary>Checks whether the window is minimized.</summary>
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
  /// <summary>Tests the extended window style for always-on-top behaviour.</summary>
  public static bool IsTopMost(IntPtr hwnd) {return (GetWindowLongPtr(hwnd,-20).ToInt64() & 8)!=0;}
  /// <summary>Returns the current foreground window handle.</summary>
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  /// <summary>Posts a window message without waiting for the recipient.</summary>
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd,uint msg,IntPtr wParam,IntPtr lParam);
  /// <summary>Locates the process's visible captioned WinForms window.</summary>
  public static IntPtr FindMainWindow(int pid) {
   IntPtr found=IntPtr.Zero;
   EnumWindows(delegate(IntPtr hwnd,IntPtr data) {
    uint owner; GetWindowThreadProcessId(hwnd,out owner);
    if(owner!=(uint)pid) return true;
    var type=new StringBuilder(256); GetClassName(hwnd,type,type.Capacity);
    long style=GetWindowLongPtr(hwnd,-16).ToInt64();
    if(type.ToString().StartsWith("WindowsForms10.") && (style & 0x00C00000)!=0 && IsWindowVisible(hwnd)) {found=hwnd;return false;}
    return true;
   },IntPtr.Zero);
   return found;
  }
 }
}
'@
$work=Join-Path ([IO.Path]::GetTempPath()) ('VirageRIP-startup-test-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$preferences=Join-Path $env:LOCALAPPDATA 'VirageRIP/gui.json'
$preferencesBefore=$(if(Test-Path -LiteralPath $preferences){(Get-FileHash -LiteralPath $preferences).Hash}else{$null})
$start=New-Object Diagnostics.ProcessStartInfo
$start.FileName=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
$start.Arguments='-NoLogo -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "'+[IO.Path]::GetFullPath($GuiScript)+'" -RuntimeDirectory "'+[IO.Path]::GetFullPath($RuntimeDirectory)+'"'
$start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.WindowStyle='Hidden'
$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
$start.EnvironmentVariables['LOCALAPPDATA']=$work
$process=New-Object Diagnostics.Process;$process.StartInfo=$start
$main=[IntPtr]::Zero
try{
    [void]$process.Start();$stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
    $deadline=[datetime]::UtcNow.AddSeconds(45)
    while([datetime]::UtcNow -lt $deadline -and -not $process.HasExited){
        $main=[VirageRIP.StartupNative]::FindMainWindow($process.Id)
        if($main -ne [IntPtr]::Zero){break}
        [Threading.Thread]::Sleep(100)
    }
    if($main -eq [IntPtr]::Zero){throw 'Real main window did not appear after startup'}
    [Threading.Thread]::Sleep(750)
    if(-not [VirageRIP.StartupNative]::IsWindowVisible($main) -or [VirageRIP.StartupNative]::IsIconic($main)){throw 'Main window became hidden or minimized after splash close'}
    if([VirageRIP.StartupNative]::IsTopMost($main)){throw 'Startup left the main window permanently on top'}
    $report=[ordered]@{mainVisible=$true;mainMinimized=$false;topMostReleased=$true;foregroundObserved=([VirageRIP.StartupNative]::GetForegroundWindow() -eq $main);isolatedPreferences=$true;physicalPrintJobs=0}
}finally{
    if($process.Id -and -not $process.HasExited){
        if($main -ne [IntPtr]::Zero){[void][VirageRIP.StartupNative]::PostMessage($main,0x0010,[IntPtr]::Zero,[IntPtr]::Zero)}
        else{[void]$process.CloseMainWindow()}
        if(-not $process.WaitForExit(5000)){$process.Kill();$process.WaitForExit()}
    }
    if($stdout){[IO.File]::WriteAllText((Join-Path $work 'stdout.txt'),$stdout.Result)}
    if($stderr){[IO.File]::WriteAllText((Join-Path $work 'stderr.txt'),$stderr.Result)}
    $process.Dispose()
    $preferencesAfter=$(if(Test-Path -LiteralPath $preferences){(Get-FileHash -LiteralPath $preferences).Hash}else{$null})
    if($preferencesAfter -ne $preferencesBefore){throw 'User preferences changed during startup test'}
}
$json=$report|ConvertTo-Json
if(-not $ReportPath){$ReportPath=Join-Path $work 'results.json'}
[IO.File]::WriteAllText($ReportPath,$json,[Text.UTF8Encoding]::new($false));$json
