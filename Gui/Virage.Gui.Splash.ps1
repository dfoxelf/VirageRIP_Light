# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
# The splash owns its controls on a separate STA runspace. Only plain state is shared.

<#
.SYNOPSIS
Displays the startup splash screen and its progress text.

.DESCRIPTION
Start-VirageRIP.ps1 dot-sources this file during startup. The splash owns
its controls in a separate STA runspace so it stays responsive while the main
window loads. Startup status passes through shared state.
#>



<#
.SYNOPSIS
Starts the startup window on a dedicated STA runspace.

.DESCRIPTION
Returns the resources and shared state used to update and close the splash.

.PARAMETER LogoPath
Path to the optional startup logo image.

.PARAMETER Language
Culture ID for resolving startup messages.

.PARAMETER Palette
Theme colours passed to the splash window.

.PARAMETER Messages
Localized stage text keyed by startup stage.

.PARAMETER HolidayArtwork
Path to the holiday image used in the banner.

.PARAMETER HolidayEmblem
Path to the original VirageRIP emblem used in the banner.

.PARAMETER HolidayGreeting
Localized holiday greeting. An empty value selects the standard splash.

.PARAMETER Hidden
Starts the splash with zero opacity for automated checks.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Splash handle containing the runspace and shared
state when startup succeeds.
#>
function Start-VirageSplash {
    param([string]$LogoPath,[string]$Language='en-US',[hashtable]$Palette=$null,[hashtable]$Messages=$null,
        [string]$HolidayArtwork,[string]$HolidayEmblem,[string]$HolidayGreeting,[switch]$Hidden)
    Initialize-VirageThemeTypes
    $shared=[hashtable]::Synchronized(@{Close=$false;Closed=$false;Shown=$false;Ticks=0;Text='';DisplayedText='';Error='';Ready=(New-Object Threading.ManualResetEvent($false))})
    $worker={
        param($Shared,$LogoPath,$Hidden,$Palette,$Artwork,$Emblem,$Greeting,$BannerFactory)
        $ErrorActionPreference='Stop'
        $form=$null;$image=$null;$timer=$null;$font=$null;$brush=$null
        try{
            Add-Type -AssemblyName System.Windows.Forms
            Add-Type -AssemblyName System.Drawing
            [Windows.Forms.Application]::EnableVisualStyles()
            $form=New-Object Windows.Forms.Form
            $form.Text='VirageRIP Light';$form.FormBorderStyle='None';$form.StartPosition='CenterScreen'
            $form.ClientSize=New-Object Drawing.Size(560,270)
            $form.AutoScaleMode='Dpi';$form.BackColor=$(if($Palette){$Palette.Background}else{[Drawing.Color]::White})
            $form.ShowInTaskbar=$false
            if($Hidden){$form.Opacity=0}
            $font=New-Object Drawing.Font('Segoe UI',10)
            $form.Font=$font
            if($Greeting){
                $banner=& ([scriptblock]::Create($BannerFactory)) $Artwork $Greeting ([Drawing.Size]::new(560,185)) $Palette $Emblem
                $banner.Dock='Top'
                $form.Controls.Add($banner)
            }else{
                $logo=New-Object Windows.Forms.PictureBox
                $logo.Location=New-Object Drawing.Point(34,31);$logo.Size=New-Object Drawing.Size(492,155)
                $logo.SizeMode='Zoom';$logo.BackColor=[Drawing.Color]::White
                if(Test-Path -LiteralPath $LogoPath -PathType Leaf){
                    # Decode a detached copy, releasing the PNG file immediately.
                    $stream=New-Object IO.MemoryStream(,[IO.File]::ReadAllBytes($LogoPath))
                    $decoded=$null
                    try{$decoded=[Drawing.Image]::FromStream($stream);$image=New-Object Drawing.Bitmap($decoded)}
                    finally{if($decoded){$decoded.Dispose()};$stream.Dispose()}
                    $logo.Image=$image;$form.Controls.Add($logo)
                    $editionColor=$(if($Palette -and $Palette.Mode -eq 'contrast'){[Drawing.SystemColors]::WindowText}else{[Drawing.ColorTranslator]::FromHtml('#276B9B')})
                    $logo.Add_Paint({
                        param($sender,$eventArgs)
                        $scale=[math]::Min($sender.ClientSize.Width/[double]$image.Width,$sender.ClientSize.Height/[double]$image.Height)
                        $width=$image.Width*$scale;$height=$image.Height*$scale
                        $left=($sender.ClientSize.Width-$width)/2;$top=($sender.ClientSize.Height-$height)/2
                        $signatureWidth=$width*0.171
                        $signatureBounds=[Drawing.RectangleF]::new(
                            ($left+$width*0.933-$signatureWidth/2),($top+$height*0.719),
                            $signatureWidth,($signatureWidth/[VirageRIP.LightSignature]::Aspect))
                        [VirageRIP.LightSignature]::Draw($eventArgs.Graphics,$signatureBounds,$editionColor)
                    })
                }else{
                    $logo.Dispose()
                    $title=New-Object Windows.Forms.Label;$title.Text='VirageRIP Light';$title.AutoSize=$true
                    $title.Location=New-Object Drawing.Point(48,78);$form.Controls.Add($title)
                }
            }
            $status=New-Object Windows.Forms.Label;$status.AutoSize=$false
            $status.Text=$Shared.Text;$Shared.DisplayedText=$status.Text
            $status.Location=New-Object Drawing.Point(48,204);$status.Size=New-Object Drawing.Size(464,23)
            $status.ForeColor=$(if($Palette){$Palette.Muted}else{[Drawing.Color]::FromArgb(70,80,95)});$status.AutoEllipsis=$true
            $form.Controls.Add($status)
            $track=New-Object Windows.Forms.Panel;$track.Location=New-Object Drawing.Point(48,238)
            $track.Size=New-Object Drawing.Size(464,3);$track.BackColor=$(if($Palette){$Palette.Track}else{[Drawing.Color]::FromArgb(235,238,243)})
            $form.Controls.Add($track)
            $indicator=if($Palette -and $Palette.Mode -eq 'contrast'){$Palette.Foreground}
                elseif($Greeting){[Drawing.ColorTranslator]::FromHtml('#FFAD5B')}
                else{[Drawing.Color]::FromArgb(255,122,0)}
            $brush=[Drawing.SolidBrush]::new($indicator)
            $animation=@{Phase=-120}
            $track.Add_Paint({param($sender,$eventArgs) $eventArgs.Graphics.FillRectangle($brush,$animation.Phase,0,120,$sender.Height)})
            $timer=New-Object Windows.Forms.Timer;$timer.Interval=40
            $timer.Add_Tick({
                if($Shared.Close){$form.Close();return}
                $status.Text=$Shared.Text;$Shared.DisplayedText=$status.Text
                $Shared.Ticks=[int]$Shared.Ticks+1
                $animation.Phase+=9;if($animation.Phase -gt $track.Width){$animation.Phase=-120};$track.Invalidate()
            })
            $form.Add_Shown({$Shared.Shown=$true;[void]$Shared.Ready.Set()})
            $timer.Start();[void]$form.ShowDialog()
        }catch{$Shared.Error=$_.Exception.Message}
        finally{
            if($timer){$timer.Stop();$timer.Dispose()}
            if($form){$form.Dispose()};if($image){$image.Dispose()}
            if($brush){$brush.Dispose()};if($font){$font.Dispose()}
            $Shared.Closed=$true;[void]$Shared.Ready.Set()
        }
    }
    $runspace=[RunspaceFactory]::CreateRunspace();$runspace.ApartmentState='STA';$runspace.ThreadOptions='ReuseThread'
    $pipeline=[PowerShell]::Create()
    try{
        $runspace.Open();$pipeline.Runspace=$runspace
        [void]$pipeline.AddScript($worker.ToString()).AddArgument($shared).AddArgument($LogoPath).AddArgument([bool]$Hidden).AddArgument($Palette).AddArgument($HolidayArtwork).AddArgument($HolidayEmblem).AddArgument($HolidayGreeting).AddArgument(${function:New-VirageHolidayBanner}.ToString())
        $handle=[pscustomobject]@{State=$shared;Pipeline=$pipeline;Runspace=$runspace;Async=$null;Language=$Language;Messages=$Messages;Disposed=$false}
        Set-VirageSplashStatus $handle 'modules'
        $handle.Async=$pipeline.BeginInvoke()
        # Main initialization starts only after the splash has a painted window.
        if(-not $shared.Ready.WaitOne(5000) -or -not $shared.Shown){throw 'Splash could not open'}
        return $handle
    }catch{
        $shared.Close=$true
        $pipeline.Stop();$pipeline.Dispose();$runspace.Dispose();$shared.Ready.Dispose()
        # Branding must never prevent access to the printing UI.
        return $null
    }
}
<#
.SYNOPSIS
Publishes the current startup stage through the shared splash state.

.DESCRIPTION
Resolves the text for the stage and lets the splash timer update the label.

.PARAMETER Splash
Startup handle returned by Start-VirageSplash.

.PARAMETER Stage
Startup stage key used to select the message.

.INPUTS
None.
#>
function Set-VirageSplashStatus($Splash,[string]$Stage){
    if(-not $Splash -or $Splash.Disposed){return}
    $en=@{modules='Loading interface modules...';catalog='Loading printers and paper sizes...';interface='Preparing the workspace...';settings='Loading printer options and preferences...';ready='Ready'}
    $ru=@{modules='Загрузка модулей интерфейса...';catalog='Загрузка принтеров и форматов бумаги...';interface='Подготовка рабочего окна...';settings='Загрузка параметров принтера и настроек...';ready='Готово'}
    $messages=$(if($Splash.Messages){$Splash.Messages}elseif($Splash.Language -like 'ru*'){$ru}else{$en})
    $Splash.State.Text=$messages[$Stage]
}
<#
.SYNOPSIS
Requests splash closure and releases the startup runspace resources.

.DESCRIPTION
Signals the worker to close and disposes resources associated with the startup window.

.PARAMETER Splash
Startup handle returned by Start-VirageSplash.

.INPUTS
None.
#>
function Stop-VirageSplash($Splash){
    if(-not $Splash -or $Splash.Disposed){return}
    $Splash.State.Close=$true
    try{
        if($Splash.Async -and $Splash.Async.AsyncWaitHandle.WaitOne(3000)){
            [void]$Splash.Pipeline.EndInvoke($Splash.Async)
        }else{$Splash.Pipeline.Stop()}
    }finally{
        $Splash.Pipeline.Dispose();$Splash.Runspace.Dispose();$Splash.State.Ready.Dispose();$Splash.Disposed=$true
    }
}
