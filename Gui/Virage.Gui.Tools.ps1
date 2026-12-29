# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

<#
.SYNOPSIS
Implements printer maintenance, ink status and calibration tools.

.DESCRIPTION
Start-VirageRIP.ps1 dot-sources this file to request ink levels, run printer
maintenance and generate calibration targets. It also opens profile curve previews.
#>



<#
.SYNOPSIS
Adds a labelled calibration slider with bounds and a live value readout.

.DESCRIPTION
Registers the TrackBar by name so target generation can read it. Its ValueChanged handler
updates the readout and job summary.

.PARAMETER Section
Parent layout returned by Add-Section.

.PARAMETER Name
Internal key used to store and find the TrackBar.

.PARAMETER Minimum
Smallest slider value.

.PARAMETER Maximum
Largest slider value.

.PARAMETER Value
Initial slider value.

.PARAMETER Caption
Source label displayed beside the slider.

.PARAMETER Suffix
Optional text appended to the value readout.

.INPUTS
None.
#>
function Add-ValueSlider($Section,[string]$Name,[int]$Minimum,[int]$Maximum,[int]$Value,[string]$Caption,[string]$Suffix=''){
    $flow=New-Flow
    $slider=New-Object Windows.Forms.TrackBar
    $slider.Minimum=$Minimum;$slider.Maximum=$Maximum;$slider.Value=$Value
    $slider.TickStyle='None';$slider.AutoSize=$false;$slider.Size=New-Object Drawing.Size(310,26)
    $slider.SmallChange=1;$slider.LargeChange=5
    $label=New-Label ($Value.ToString()+$Suffix)
    $slider.Tag=[pscustomobject]@{Label=$label;Suffix=$Suffix}
    $slider.Add_ValueChanged({
        param($sender,$eventArgs)
        $sender.Tag.Label.Text=([string]$sender.Value)+$sender.Tag.Suffix
        Update-Summary
    })
    $ui[$Name]=$slider;$flow.Controls.Add($slider);$flow.Controls.Add($label)
    Add-Row $Section $Caption $flow
}
<#
.SYNOPSIS
Builds the controls for generating the selected calibration target.

.DESCRIPTION
Offers channel count for a calibration target and patch count for a linearization target.

.PARAMETER Tab
Parent tab layout for the target controls.

.PARAMETER Type
Target kind. Use calibration for the multi-channel chart or the linearization target ID for
patches.

.INPUTS
None.
#>
function Add-TargetControls($Tab,[string]$Type){
    $cal=$Type -eq 'calibration'
    $section=Add-Section $Tab (Get-VirageText $(if($cal){'Generate calibration target'}else{'Generate linearization patches'}))
    if($cal){
        $ui.TargetChannels=New-Combo
        Set-Choices $ui.TargetChannels @(1..10|ForEach-Object{[pscustomobject]@{Value=[string]$_;Label=[string]$_}}) '8'
        Add-Row $section (Get-VirageText 'Ink channels') $ui.TargetChannels
    }else{
        $ui.TargetSteps=New-Combo
        Set-Choices $ui.TargetSteps @(21,51,101,128,256|ForEach-Object{[pscustomobject]@{Value=[string]$_;Label=[string]$_}}) '51'
        Add-Row $section (Get-VirageText 'Number of patches') $ui.TargetSteps
        $ui.TargetPatch=New-Number 8 15 10 1;Add-Row $section (Get-LengthMessage 'Patch size, mm') $ui.TargetPatch
        $patchLabel=$section.Table.GetControlFromPosition(0,$section.Table.RowCount-1)
        $state.LengthLabels.Add([pscustomobject]@{Control=$patchLabel;Source='Patch size, mm'})
    }
    $dpi=New-Combo;Set-Choices $dpi @([pscustomobject]@{Value='360';Label='360 DPI'},[pscustomobject]@{Value='720';Label='720 DPI'}) '360'
    $ui[$Type+'Dpi']=$dpi;Add-Row $section (Get-VirageText 'Target resolution') $dpi
    $flow=New-Flow
    $keys=$(if($cal){@('Separators','Numbers','Channel names')}else{@('Numbers','Reverse patch order')})
    foreach($key in $keys){
        $check=New-Object Windows.Forms.CheckBox;$check.Text=Get-VirageText $key;$check.AutoSize=$true;$check.Checked=$key -ne 'Reverse patch order'
        $ui[$Type+$key]=$check;$flow.Controls.Add($check)
    }
    Add-WideControl $section $flow
    $header=New-Object Windows.Forms.CheckBox;$header.Text=Get-VirageText 'Include header';$header.AutoSize=$true;$header.Checked=$true
    $ui[$Type+'Header']=$header;Add-WideControl $section $header
    $title=New-Object Windows.Forms.TextBox;$title.Text=$(if($cal){'Ink Separation'}else{'Linearization'});$title.MaxLength=127
    $ui[$Type+'Title']=$title;Add-Row $section (Get-VirageText 'Title (Latin)') $title
    $note=New-Object Windows.Forms.TextBox;$note.MaxLength=255
    $ui[$Type+'Note']=$note;Add-Row $section (Get-VirageText 'Note (Latin)') $note
    $header.Tag=$Type;$header.Add_CheckedChanged({param($sender,$eventArgs)
        $ui[$sender.Tag+'Title'].Enabled=$sender.Checked;$ui[$sender.Tag+'Note'].Enabled=$sender.Checked
    })
    $button=New-Button (Get-VirageText 'Generate TIFF...');$button.Tag=$Type
    $button.Add_Click({param($sender,$eventArgs) Generate-Target $sender.Tag});Add-WideControl $section $button
    [void](Add-Note $section (Get-VirageText $(if($cal){'16-bit RGB ink selectors. R and B select the ink; G controls coverage. No color management.'}else{'16-bit grayscale patches cropped to content. Print at actual size through the profile you are linearizing.'})))
}
<#
.SYNOPSIS
Checks that the bundled escputil supports the device command protocol the GUI needs.

.DESCRIPTION
Queries the bundled device utility and rejects an incompatible version before starting
maintenance or ink status work.

.INPUTS
None.
#>
function Assert-NativeDeviceProtocol {
    $proof=Invoke-VirageQuery $runtime 'escputil.exe' @('--protocol-version')
    if($proof.Output.Trim() -cne 'escputil-d4/1'){throw 'Update escputil.exe: the escputil/d4lib protocol helper is required.'}
}
<#
.SYNOPSIS
Updates controls and cancellation availability during a background operation.

.DESCRIPTION
Updates the shared busy state and reevaluates active print controls while a tool is running.

.PARAMETER Busy
Whether a tool operation currently owns the relevant GUI controls.

.INPUTS
None.
#>
function Set-ToolsBusy([bool]$Busy){
    Set-VirageEditorsEnabled (-not $Busy)
    $ui.Start.Enabled=(-not $Busy -and $null -ne $state.Capabilities)
    Update-CancelAvailability;$ui.Progress.Style=$(if($Busy){'Marquee'}else{'Blocks'})
}
<#
.SYNOPSIS
Queues an automatic ink-level refresh for the next eligible GUI timer tick.

.DESCRIPTION
Sets a pending flag consumed by the GUI timer rather than starting device I/O inside a control
event.

.INPUTS
None.
#>
function Request-InkStatus {
    if($state.Ready -and -not $SelfTest){$state.InkStatusRequested=$true}
}
<#
.SYNOPSIS
Starts a pending automatic ink query once device operations can run.

.DESCRIPTION
Waits for the transport and active operations to allow the pending ink refresh.

.INPUTS
None.
#>
function Pump-RequestedInkStatus {
    if(-not $state.InkStatusRequested -or $state.Busy -or $state.DeviceTask -or $state.ConnectionWork -or $state.ConnectTask){return}
    $state.InkStatusRequested=$false
    Start-InkStatus -Automatic
}
<#
.SYNOPSIS
Starts an asynchronous cartridge query for a device-backed output.

.DESCRIPTION
Automatic refreshes use the same transport checks as manual queries.

.PARAMETER Automatic
Marks requests triggered by the GUI instead of the cartridge status button.

.INPUTS
None.
#>
function Start-InkStatus([switch]$Automatic) {
    if($state.Busy -or $state.DeviceTask){return}
    $queueStatus=$false
    try{
        switch(Get-Choice $ui.Transport){
            'TCP'{
                $address=$ui.HostBox.Text.Trim();if(-not $address){if($Automatic){return};throw (Get-VirageText 'Specify the printer address.')}
                $arguments=@('--status-tcp',$address)
            }
            'USB'{
                $selector=Get-Choice $ui.Usb;if(-not $selector){if($Automatic){return};throw (Get-VirageText 'Select a USB printer.')}
                $arguments=@('--status-usb',$selector)
            }
            'RAW'{
                $queue=Get-Choice $ui.Queue;if(-not $queue){if($Automatic){return};throw (Get-VirageText 'Select a Windows print queue.')}
                $queueStatus=$true
                $arguments=@('--status-queue',$queue,'--json')
            }
            default{if($Automatic){return};throw (Get-VirageText 'Select TCP/IP, direct USB or a Windows print queue to read ink levels.')}
        }
        if($ui.ContainsKey('Model') -and $ui.Model){$model=Get-Choice $ui.Model;if($model){$arguments+=@('--model',$model)}}
        $requestKey=$arguments -join [char]0
        if($Automatic -and $state.LastInkRequest -ceq $requestKey){return}
        $state.LastInkRequest=$requestKey
        Assert-NativeDeviceProtocol
        foreach($item in @($ui.InkBars.Controls)){$item.Dispose()};$ui.InkBars.Controls.Clear()
        $process=New-VirageProcess (Join-Path $runtime 'escputil.exe') $arguments $runtime
        $state.DeviceTask=@{Process=$process;Output=$process.StandardOutput.ReadToEndAsync();Error=$process.StandardError.ReadToEndAsync();Started=[DateTime]::UtcNow;QueueStatus=$queueStatus;TimeoutSeconds=$(if($queueStatus){30}else{15})}
        $state.InkStatusMessage='Reading ink levels...'
        Set-VirageStatus 'Reading ink levels...'
        Set-ToolsBusy $true
    }catch{
        $message=$_.Exception.GetBaseException().Message
        if($queueStatus){
            Add-Log $message -Role Error
            $message='Ink levels could not be read through the Windows queue. Check that the printer is on and connected.'
        }
        if($Automatic){
            $state.InkStatusMessage=$message
            Set-VirageStatus $message -Role Error
        }else{Show-Problem (Get-VirageText $message)}
    }
}
<#
.SYNOPSIS
Maps printer ink names to colours for the cartridge and curve displays.

.DESCRIPTION
Normalizes the ink name and maps it to the palette used by ink levels and profile curves.

.PARAMETER Name
Model or profile channel name used to choose the ink colour.

.INPUTS
None.

.OUTPUTS
System.Drawing.Color. Display colour for the named ink.
#>
function Get-InkDisplayColor([string]$Name){
    $key=$Name.ToUpperInvariant() -replace '[^A-Z0-9]',''
    $colors=@{
        K='#202020';PK='#202020';MK='#303030';BLACK='#202020';PHOTOBLACK='#202020';MATTEBLACK='#303030'
        C='#00AFCB';CYAN='#00AFCB';LC='#7DD7E8';LIGHTCYAN='#7DD7E8'
        M='#D52A91';MAGENTA='#D52A91';VM='#D52A91';VIVIDMAGENTA='#D52A91'
        LM='#F0A1CA';LIGHTMAGENTA='#F0A1CA';VLM='#F0A1CA';VIVIDLIGHTMAGENTA='#F0A1CA'
        Y='#F2D322';YELLOW='#F2D322'
        LK='#858585';GY='#858585';GRAY='#858585';GREY='#858585';LIGHTBLACK='#858585'
        LLK='#BFC4CA';LGY='#BFC4CA';LIGHTGRAY='#BFC4CA';LIGHTGREY='#BFC4CA';LIGHTLIGHTBLACK='#BFC4CA'
        V='#8A2BE2';VIOLET='#8A2BE2'
        R='#D63D3D';RED='#D63D3D';B='#3568CF';BLUE='#3568CF';G='#35A657';GR='#35A657';GREEN='#35A657'
        O='#EF8B22';OR='#EF8B22';ORANGE='#EF8B22';GO='#CBD6DE';GL='#CBD6DE';GLOSS='#CBD6DE';GLOSSOPTIMIZER='#CBD6DE';GLOSSENHANCER='#CBD6DE'
    }
    $hex='#89929B'
    if($colors.ContainsKey($key)){$hex=$colors[$key]}
    else{
        foreach($alias in @('GLOSSOPTIMIZER','GLOSSENHANCER','VIVIDLIGHTMAGENTA','LIGHTLIGHTBLACK','LIGHTCYAN','LIGHTMAGENTA','LIGHTBLACK','LIGHTGRAY','LIGHTGREY','PHOTOBLACK','MATTEBLACK','ORANGE','GREEN','VIOLET','CYAN','MAGENTA','YELLOW','BLACK','GRAY','GREY','RED','BLUE')){
            if($key.Contains($alias)){$hex=$colors[$alias];break}
        }
    }
    return [Drawing.ColorTranslator]::FromHtml($hex)
}
<#
.SYNOPSIS
Loads the XML profile used to draw the curve preview.

.DESCRIPTION
Exports a normalized profile through the engine for the current model, then removes the
temporary export.

.PARAMETER Path
Profile file to open for the preview.

.INPUTS
None.

.OUTPUTS
System.Xml.XmlDocument. Profile document used by the chart.
#>
function Read-CurvePreviewProfile([string]$Path) {
    $source=(Get-Item -LiteralPath $Path -ErrorAction Stop).FullName
    $export=Join-Path ([IO.Path]::GetTempPath()) ('VirageCurve-'+[guid]::NewGuid().ToString('N')+'.tiragecurves')
    try{
        $null=Invoke-VirageQuery $runtime 'virage-print.exe' @('--driver',(Get-Choice $ui.Model),'--curveset',$source,'--export-profile',$export)
        return ,([xml][IO.File]::ReadAllText($export))
    }finally{if([IO.File]::Exists($export)){[IO.File]::Delete($export)}}
}

<#
.SYNOPSIS
Builds a chart from the per-ink curve data in a profile.

.DESCRIPTION
Builds chart series from the XML data for the available ink channels.

.PARAMETER Profile
Loaded XML profile containing the curve data.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.DataVisualization.Charting.Chart. Chart containing the profile's curve
series.
#>
function New-CurvePreviewChart([xml]$Profile) {
    Add-Type -AssemblyName System.Windows.Forms.DataVisualization
    $palette=$script:viragePalette
    $chart=New-Object Windows.Forms.DataVisualization.Charting.Chart
    try{
        $chart.Dock='Fill';$chart.Margin=[Windows.Forms.Padding]::new(0);$chart.BackColor=$palette.Background
        $chart.AntiAliasing='All';$chart.TextAntiAliasingQuality='High'
        $plot=$chart.ChartAreas.Add('Curves')
        # Use more of the chart area while leaving the legend's width automatic.
        $plot.InnerPlotPosition=[Windows.Forms.DataVisualization.Charting.ElementPosition]::new(9.5,1.5,90,86)
        $plot.BackColor=$palette.Field
        $plot.BorderColor=$palette.Track;$plot.BorderDashStyle='Solid'
        $plot.AxisX.Title=Get-VirageText 'Входной тон, %'
        $plot.AxisY.Title=Get-VirageText 'Подача чернил, %'
        foreach($axis in @($plot.AxisX,$plot.AxisY)){
            $axis.Minimum=0;$axis.Maximum=100;$axis.Interval=25
            $axis.LineColor=$palette.Muted;$axis.TitleForeColor=$palette.Foreground
            $axis.LabelStyle.ForeColor=$palette.Muted;$axis.LabelStyle.Format='0'
            $axis.MajorGrid.LineColor=$palette.Track;$axis.MajorTickMark.LineColor=$palette.Muted
        }
        $legend=$chart.Legends.Add('Channels')
        $legend.Docking='Right';$legend.Alignment='Center';$legend.LegendStyle='Column'
        $legend.BackColor=$palette.Background;$legend.ForeColor=$palette.Foreground
        $inputs=@($Profile.SelectNodes('/tirageCurveSet/input'))
        foreach($inputNode in $inputs){
            foreach($slot in $inputNode.SelectNodes('slot')){
                $samples=$slot.SelectSingleNode('curve/sequence')
                if(-not $samples){continue}
                $values=$samples.InnerText.Trim() -split '\s+'
                if($values.Count -lt 2){continue}
                $channel=$slot.GetAttribute('name')
                $name=if($inputs.Count -gt 1){$inputNode.GetAttribute('name')+' · '+$channel}else{$channel}
                $color=Get-InkDisplayColor $channel
                if($palette.Mode -eq 'contrast'){$color=$palette.FieldText}
                elseif($palette.Mode -eq 'dark' -and $channel -match '^(k|pk|mk|black|photo.?black|matte.?black)$'){
                    $color=[Drawing.Color]::WhiteSmoke
                }elseif($palette.Mode -eq 'light'){
                    $color=[Drawing.Color]::FromArgb([int]($color.R*0.77),[int]($color.G*0.77),[int]($color.B*0.77))
                }
                $series=$chart.Series.Add($name)
                $series.ChartType='Line';$series.BorderWidth=2;$series.Color=$color
                $series.BorderDashStyle=switch -Regex ($channel){
                    '^(lk|gray|grey|light.?black)$' {'Dash';break}
                    '^(llk|light.?gray|light.?grey|light.?light.?black)$' {'Dot';break}
                    default {'Solid'}
                }
                $series.ToolTip=$name+' · #VALX{0.0}% / #VALY{0.0}%'
                for($i=0;$i -lt $values.Count;$i++){
                    $ink=[double]::Parse($values[$i],[Globalization.CultureInfo]::InvariantCulture)
                    [void]$series.Points.AddXY(100.0*$i/($values.Count-1),100.0*$ink/65535.0)
                }
            }
        }
        if($chart.Series.Count -eq 0){throw (Get-VirageText 'В профиле нет кривых для отображения.')}
        return ,$chart
    }catch{$chart.Dispose();throw}
}

<#
.SYNOPSIS
Opens a dialog showing the selected profile's ink curves.

.DESCRIPTION
Loads the curve data and opens a dialog owned by the main window.

.PARAMETER Path
Selected profile file to preview.

.INPUTS
None.
#>
function Show-CurvePreview([string]$Path) {
    $font=$null
    $dialog=New-Object Windows.Forms.Form
    try{
        $profile=Read-CurvePreviewProfile $Path
        $chart=New-CurvePreviewChart $profile
        $dialog.Text=(Get-VirageText 'Кривые профиля')+' · '+[IO.Path]::GetFileName($Path)
        $dialog.StartPosition='CenterParent';$dialog.ShowInTaskbar=$false;$dialog.MaximizeBox=$false;$dialog.MinimizeBox=$false
        $dialog.ClientSize=[Drawing.Size]::new(860,520);$dialog.MinimumSize=[Drawing.Size]::new(610,390)
        $dialog.BackColor=$script:viragePalette.Background
        $dialog.Padding=[Windows.Forms.Padding]::new(4)
        $font=[Drawing.Font]::new($dialog.Font.FontFamily,($dialog.Font.SizeInPoints+1))
        $plot=$chart.ChartAreas[0]
        foreach($axis in @($plot.AxisX,$plot.AxisY)){
            $axis.LabelStyle.Font=$font;$axis.TitleFont=$font
        }
        $chart.Legends[0].Font=$font
        $dialog.Controls.Add($chart)
        $close=New-Button (Get-VirageText 'Закрыть')
        $close.Font=$font
        $close.DialogResult='Cancel';$dialog.CancelButton=$close
        if($script:viragePalette.Mode -eq 'dark'){
            $close.FlatStyle='Flat';$close.UseVisualStyleBackColor=$false
            $close.ForeColor=$script:viragePalette.Foreground;$close.BackColor=$script:viragePalette.Button
        }
        $chart.Controls.Add($close)
        $chart.Add_PostPaint({
            param($sender,$eventArgs)
            if($eventArgs.ChartElement -isnot [Windows.Forms.DataVisualization.Charting.Legend]){return}
            $button=$sender.FindForm().CancelButton
            $plot=$sender.ChartAreas[0]
            $legend=$eventArgs.ChartElement.Position
            $center=($legend.X+$legend.Width/2)*$sender.ClientSize.Width/100.0
            $plotBottom=$plot.Position.Y+($plot.InnerPlotPosition.Y+$plot.InnerPlotPosition.Height)*$plot.Position.Height/100.0
            $legendBottom=($legend.Y+$legend.Height)*$sender.ClientSize.Height/100.0
            $y=[math]::Max($plotBottom*$sender.ClientSize.Height/100.0-$button.Height,$legendBottom+6)
            $x=[math]::Min($sender.ClientSize.Width-$button.Width,$center-$button.Width/2)
            $location=[Drawing.Point]::new([int]$x,[int][math]::Min($sender.ClientSize.Height-$button.Height,$y))
            if($button.Location -ne $location){$button.Location=$location}
        })
        [void]$dialog.ShowDialog($ui.Form)
    }catch{Show-Problem $_.Exception.Message}
    finally{
        $dialog.Dispose()
        if($font){$font.Dispose()}
    }
}

<#
.SYNOPSIS
Builds a labelled and colour-coded ink level indicator.

.DESCRIPTION
Creates the visual cartridge row using the ink colour and displayed percentage.

.PARAMETER Name
Channel name displayed beside the indicator.

.PARAMETER Percent
Reported cartridge level as an integer percentage.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.Control. Root control for one cartridge indicator.
#>
function New-InkLevelBar([string]$Name,[int]$Percent){
    # Plain panels have no native progress-bar animation or theme-green fill.
    $track=New-Object Windows.Forms.Panel
    $track.Name='InkLevelTrack';$track.Size=New-Object Drawing.Size(80,14)
    $track.Margin=New-Object Windows.Forms.Padding(0,0,0,2)
    $track.BorderStyle='FixedSingle';$track.BackColor=Get-VirageThemeColor 'Track'
    $track.Tag=$Percent;$track.AccessibleRole='ProgressBar'
    $track.AccessibleName=$Name+': '+$(if($Percent -ge 0 -and $Percent -le 100){[string]$Percent+'%'}else{'--'})
    if($Percent -ge 0 -and $Percent -le 100){
        $fill=New-Object Windows.Forms.Panel
        $fill.Name='InkLevelFill';$fill.Dock='Left';$fill.Tag=Get-InkDisplayColor $Name
        $fill.BackColor=$(if($script:viragePalette.Mode -eq 'contrast'){Get-VirageThemeColor 'Selected'}else{$fill.Tag})
        $fill.Width=[int][Math]::Round($track.ClientSize.Width*$Percent/100.0)
        $track.Controls.Add($fill)
        $track.Add_SizeChanged({param($sender,$eventArgs)
            if($sender.Controls.Count){$sender.Controls[0].Width=[int][Math]::Round($sender.ClientSize.Width*[int]$sender.Tag/100.0)}
        })
    }
    return $track
}

<#
.SYNOPSIS
Collects an ink query result and updates the cartridge panel on the UI thread.

.DESCRIPTION
Collects the completed query, updates the reading or error, and releases the pending task.

.INPUTS
None.
#>
function Pump-InkStatus {
    $task=$state.DeviceTask;if(-not $task){return}
    if(-not $task.Process.HasExited){
        if(([DateTime]::UtcNow-$task.Started).TotalSeconds -gt $task.TimeoutSeconds){$task.Process.Kill();$task.Process.WaitForExit()}
        else{return}
    }
    if(-not $task.Output.IsCompleted -or -not $task.Error.IsCompleted){return}
    try{
        $output=$task.Output.GetAwaiter().GetResult();$errorText=$task.Error.GetAwaiter().GetResult()
        if($task.Process.ExitCode -ne 0){throw $(if($errorText.Trim()){$errorText.Trim()}else{'Native status helper failed: '+$task.Process.ExitCode})}
        $snapshot=$output|ConvertFrom-Json;$inks=@($snapshot.inks)
        foreach($item in @($ui.InkBars.Controls)){$item.Dispose()};$ui.InkBars.Controls.Clear()
        foreach($ink in $inks){
            # Shrink each cartridge to its content; default FlowLayoutPanel sizes waste space and cause extra rows.
            $panel=New-Object Windows.Forms.FlowLayoutPanel;$panel.FlowDirection='TopDown';$panel.AutoSize=$true;$panel.AutoSizeMode='GrowAndShrink';$panel.WrapContents=$false
            $panel.Margin=New-Object Windows.Forms.Padding(0,2,10,2)
            $nameLabel=New-Label $ink.name;$nameLabel.Margin=New-Object Windows.Forms.Padding(0,0,0,2)
            $panel.Controls.Add($nameLabel)
            $bar=New-InkLevelBar ([string]$ink.name) ([int]$ink.percent)
            $panel.Controls.Add($bar)
            $levelLabel=New-Label $(if($ink.percent -ge 0){[string]$ink.percent+'%'}else{'--'})
            $levelLabel.Margin=New-Object Windows.Forms.Padding(0)
            $panel.Controls.Add($levelLabel)
            $ui.InkBars.Controls.Add($panel)
        }
        if($inks.Count){
            $state.InkStatusMessage='Reported by the printer. Unknown levels are shown as --.'
            Set-VirageStatus 'Уровни чернил обновлены · См. вкладку «Соединение»' -Role Success
        }else{
            $state.InkStatusMessage=if($task.QueueStatus){
                'Ink levels could not be read through the Windows queue. Check that the printer is on and connected.'
            }else{
                'Ink levels are unavailable. Check SNMP access or the USB connection.'
            }
            Set-VirageStatus $state.InkStatusMessage -Role Warning
        }
    }catch{
        $detail=$_.Exception.GetBaseException().Message
        Add-Log $detail -Role Error
        $state.InkStatusMessage=if($task.QueueStatus){
            if($detail -ceq 'Wait until the selected Windows print queue is empty before reading Epson ink levels.'){
                'Wait until the selected Windows print queue is empty before reading Epson ink levels.'
            }else{
                'Ink levels could not be read through the Windows queue. Check that the printer is on and connected.'
            }
        }else{$detail}
        Set-VirageStatus $state.InkStatusMessage -Role Error
    }
    finally{$task.Process.Dispose();$state.DeviceTask=$null;Set-ToolsBusy $false;Update-Summary;if($state.CloseAfterStatus){$ui.Form.Close()}}
}
<#
.SYNOPSIS
Starts a background native tool and records its completion callback.

.DESCRIPTION
Captures the redirected streams and saves the completion callback for the GUI timer.

.PARAMETER Exe
Native tool executable path.

.PARAMETER Arguments
Individual argument values passed to the tool.

.PARAMETER Completed
Callback run after successful completion.

.INPUTS
None.
#>
function Start-ToolProcess([string]$Exe,[string[]]$Arguments,[scriptblock]$Completed){
    if($state.Busy -or $state.DeviceTask){return}
    $p=New-VirageProcess (Join-Path $runtime $Exe) $Arguments $runtime
    $state.AuxProcess=$p;$state.AuxOut=$p.StandardOutput.ReadToEndAsync();$state.AuxErr=$p.StandardError.ReadToEndAsync()
    $state.AuxLogPath=$null;$state.AuxCompleted=$Completed;$state.Busy=$true;Set-ToolsBusy $true
    Set-VirageCommand (Format-ViragePowerShellCommand (Join-Path $runtime $Exe) $Arguments)
    Add-Log $ui.Command.Text -Role Value
}
<#
.SYNOPSIS
Finishes a background tool operation and delivers its result to the UI.

.DESCRIPTION
Reads the completed native output, restores GUI availability, and handles tool results.

.INPUTS
None.
#>
function Pump-ToolProcess {
    if($state.DirectCancelStarted -and $state.AuxProcess -and -not $state.AuxProcess.HasExited -and
       ([DateTime]::UtcNow-$state.DirectCancelStarted).TotalSeconds -gt 45){
        $state.DirectCancelStarted=$null;$state.AuxProcess.Kill()
    }
    if(-not $state.AuxProcess -or -not $state.AuxProcess.HasExited -or -not $state.AuxOut.IsCompleted -or -not $state.AuxErr.IsCompleted){return}
    $p=$state.AuxProcess;$code=$p.ExitCode;$done=$state.AuxCompleted
    # escputil returns 3 when it sent network cancellation without an acknowledgement.
    $cancelUnconfirmed=$code -eq 3 -and $state.DirectCancelStarted -and $state.DirectJob.Transport -eq 'TCP'
    $stdout='';$stderr='';$logPath=$state.AuxLogPath;$state.AuxLogPath=$null
    try{$stdout=$state.AuxOut.GetAwaiter().GetResult();$stderr=$state.AuxErr.GetAwaiter().GetResult();Add-Log $stdout;if(-not $cancelUnconfirmed){Add-Log $stderr}}
    catch{$stderr=$_.Exception.GetBaseException().Message;Add-Log $stderr}
    finally{$p.Dispose();$state.AuxProcess=$null;$state.AuxCompleted=$null;$state.DirectCancelStarted=$null;$state.Busy=$false;Set-ToolsBusy $false}
    if($logPath){
        try{[IO.File]::AppendAllText($logPath,("stdout:`r`n"+$stdout+"`r`nstderr:`r`n"+$stderr+"`r`nexit_code="+$code+"`r`n"),(New-Object Text.UTF8Encoding($false)))}catch{Add-Log $_.Exception.Message}
    }
    if($state.CloseAfterJob){
        if($state.PendingTarget -and (Test-Path -LiteralPath $state.PendingTarget.Partial)){Remove-Item -LiteralPath $state.PendingTarget.Partial}
        if($state.TestPageSettings -and (Test-Path -LiteralPath $state.TestPageSettings.Input)){Remove-Item -LiteralPath $state.TestPageSettings.Input}
        $state.PendingTarget=$null;$state.TestPageSettings=$null;$ui.Form.Close();return
    }
    if($code -eq 0){if($done){try{& $done $stdout}catch{Show-Problem $_.Exception.Message}}}
    elseif($cancelUnconfirmed){
        Set-VirageStatus $stderr.Trim() -Role Warning
        Add-Log $stderr.Trim() -Role Warning
    }
    else{
        if($state.PendingTarget -and (Test-Path -LiteralPath $state.PendingTarget.Partial)){Remove-Item -LiteralPath $state.PendingTarget.Partial}
        if($state.TestPageSettings -and (Test-Path -LiteralPath $state.TestPageSettings.Input)){Remove-Item -LiteralPath $state.TestPageSettings.Input}
        $state.PendingTarget=$null;$state.TestPageSettings=$null
        $message=(Get-VirageText 'Tool failed, exit code: ')+$code
        $detail=$(if($stderr.Trim()){$stderr.Trim()}else{$stdout.Trim()})
        if($detail.Length -gt 3000){$detail=$detail.Substring($detail.Length-3000)}
        if($detail){$message+="`r`n"+$detail}
        if($logPath){$message+="`r`nlog="+$logPath}
        Show-Problem $message
    }
    if($state.CloseAfterJob -and -not $state.Busy){$ui.Form.Close()}
}
<#
.SYNOPSIS
Adds the ink channel count to a calibration target filename.

.PARAMETER Path
Suggested or selected TIFF path.

.PARAMETER Channels
Number of ink channels in the generated target.

.OUTPUTS
System.String. TIFF path with the channel count before the extension.
#>
function Get-CalibrationTargetPath([string]$Path,[ValidateRange(1,10)][int]$Channels) {
    $directory=[IO.Path]::GetDirectoryName($Path)
    $baseName=[IO.Path]::GetFileNameWithoutExtension($Path) -replace '[-_]\d+ch$',''
    $name='{0}-{1}ch{2}' -f $baseName,$Channels,[IO.Path]::GetExtension($Path)
    if($directory){return [IO.Path]::Combine($directory,$name)}
    return $name
}

<#
.SYNOPSIS
Generates a calibration TIFF with the settings for the requested target type.

.DESCRIPTION
Takes patch and channel settings from the GUI and starts the native target generator.

.PARAMETER Type
Requested calibration or linearization target kind.

.INPUTS
None.
#>
function Generate-Target([string]$Type){
    if($state.Busy -or $state.DeviceTask){return}
    try{
        $calibration=$Type -eq 'calibration'
        $defaultName='VirageRIP-'+$Type+'.tif'
        if($calibration){
            $channels=[int](Get-Choice $ui.TargetChannels)
            $defaultName=Get-CalibrationTargetPath $defaultName $channels
        }
        $dialog=New-Object Windows.Forms.SaveFileDialog;$dialog.Filter='TIFF|*.tif';$dialog.DefaultExt='tif';$dialog.AddExtension=$true
        $dialog.FileName=$defaultName
        # The calibration filename is finalized after the dialog returns.
        $dialog.OverwritePrompt=-not $calibration
        try{if($dialog.ShowDialog($ui.Form) -ne 'OK'){return};$destination=$dialog.FileName}finally{$dialog.Dispose()}
        if($calibration){$destination=Get-CalibrationTargetPath $destination $channels}
        if($ui.Input.Text -and [IO.Path]::GetFullPath($ui.Input.Text) -eq [IO.Path]::GetFullPath($destination)){throw (Get-VirageText 'Choose a different file from the current input image.')}
        $overwrite=Test-Path -LiteralPath $destination -PathType Leaf
        if($calibration -and $overwrite){
            $prompt=(Get-VirageText 'Перезаписать выходной PRN-файл?').Replace('PRN','TIFF')+"`r`n"+$destination
            if([Windows.Forms.MessageBox]::Show($ui.Form,$prompt,'VirageRIP Light','YesNo','Question') -ne 'Yes'){return}
        }
        $partial=$destination+'.'+[guid]::NewGuid().ToString('N')+'.partial'
        $dpi=Get-Choice $ui[$Type+'Dpi'];$args=@('--type',$Type,'--output',$partial,'--dpi',$dpi,'--numbers',([int]$ui[$Type+'Numbers'].Checked).ToString())
        if($Type -eq 'calibration'){
            $args+=@('--channels',[string]$channels,'--separators',([int]$ui['calibrationSeparators'].Checked).ToString(),'--names',([int]$ui['calibrationChannel names'].Checked).ToString())
        }else{
            $args+=@('--steps',(Get-Choice $ui.TargetSteps),'--patch-mm',((Get-LengthMm $ui.TargetPatch).ToString([Globalization.CultureInfo]::InvariantCulture)),'--inverse',([int]$ui['linearizationReverse patch order'].Checked).ToString())
        }
        $args+=@('--header',([int]$ui[$Type+'Header'].Checked).ToString(),'--title',$ui[$Type+'Title'].Text,'--printer-label',(Get-Choice $ui.Model))
        if($ui[$Type+'Note'].Text){$args+=@('--note',$ui[$Type+'Note'].Text)}
        $state.PendingTarget=@{Partial=$partial;Destination=$destination;Type=$Type;Dpi=[int]$dpi;Overwrite=$overwrite}
        Start-ToolProcess 'testpattern.exe' $args {
            $job=$state.PendingTarget
            Move-Item -LiteralPath $job.Partial -Destination $job.Destination -Force:$job.Overwrite
            $ui.Input.Text=$job.Destination;$ui.Dpi.Value=$job.Dpi;$ui.Fit.Checked=$false
            foreach($pair in @(@($ui.Rotation,'0'),@($ui.RasterDepth,'16'))){
                $combo=$pair[0];for($index=0;$index -lt $combo.Items.Count;$index++){if($combo.Items[$index].Value -eq $pair[1]){$combo.SelectedIndex=$index;break}}
            }
            $ui.Position.Checked=$false;$ui.Copies.Value=1
            if($job.Type -eq 'calibration'){$ui.ModeChart.Checked=$true}else{$ui.ModeProfile.Checked=$true}
            $state.PendingTarget=$null;Set-TargetActualSizeRotation;Request-PreviewUpdate;Update-Summary
            Add-Log ((Get-VirageText 'Target saved: ')+$job.Destination)
        }
    }catch{Show-Problem $_.Exception.Message}
}
<#
.SYNOPSIS
Selects the image rotation used for actual-size calibration output.

.DESCRIPTION
Tries native layout at 0 and 90 degrees with fitting disabled, preserving physical patch size.

.INPUTS
None.
#>
function Set-TargetActualSizeRotation {
    # Read-only layout queries: preserve physical patch sizes and the selected paper.
    if(-not $state.Capabilities){return}
    $settings=Get-UiSettings;$settings.Fit=$false;$settings.Position=$false
    foreach($angle in @('0','90')){
        $settings.Rotation=$angle
        try{
            $arguments=New-ViragePreviewArguments $settings $state.Capabilities 'Layout'
            $null=Invoke-VirageQuery $runtime 'virage-print.exe' $arguments
            for($i=0;$i -lt $ui.Rotation.Items.Count;$i++){
                if($ui.Rotation.Items[$i].Value -eq $angle){$ui.Rotation.SelectedIndex=$i;break}
            }
            return
        }catch{Add-Log ('Target layout '+$angle+': '+$_.Exception.Message)}
    }
    Add-Log 'Target saved at 1:1. Select a larger paper size or reduce patch size; automatic scaling remains disabled.'
}
<#
.SYNOPSIS
Obtains the model-specific byte sequence for a maintenance operation.

.DESCRIPTION
Asks the runtime for the selected operation's model-specific command bytes.

.PARAMETER Action
Maintenance action ID requested by the GUI.

.PARAMETER Model
Native driver ID for the target printer.

.INPUTS
None.

.OUTPUTS
System.Byte[]. Native command sequence as a single byte array.
#>
function Get-MaintenanceBytes([string]$Action,[Parameter(Mandatory=$true)][string]$Model){
    # The C escputil module owns model-specific commands and session framing.
    # Never fall back to constructing a guessed command in the GUI.
    $query=Invoke-VirageQuery $runtime 'escputil.exe' @('--emit-maintenance',$Action,'--model',$Model)
    $hex=$query.Output.Trim()
    if($hex -notmatch '\A[0-9a-fA-F]+\z' -or $hex.Length%2 -ne 0 -or $hex.Length -gt 4096){throw 'Invalid native maintenance command response'}
    $bytes=New-Object byte[] ($hex.Length/2)
    for($i=0;$i -lt $bytes.Length;$i++){$bytes[$i]=[Convert]::ToByte($hex.Substring(2*$i,2),16)}
    return ,$bytes
}
<#
.SYNOPSIS
Runs the selected maintenance operation through the current output transport.

.DESCRIPTION
Selects how to send the device action according to the active output method.

.PARAMETER Action
Maintenance action ID selected by the user.

.INPUTS
None.
#>
function Start-Maintenance([string]$Action){
    if($state.Busy -or $state.DeviceTask){return}
    $state.AuxLogPath=$null
    try{
        $model=$ui.Model.SelectedItem
        if(-not $model -or -not $model.Value){throw (Get-VirageText 'Select the printer model on the Print tab.')}
        $driver=[string]$model.Value
        $modelLabel=[string]$model.Label
        $s=Get-UiSettings
        $args=@('--input','-','--title',('VirageRIP Light '+$Action))
        $destination=switch($s.Transport){
            'TCP'{
                if(-not $s.Host){throw (Get-VirageText 'Specify the printer address.')}
                $args+=@('--host',$s.Host,'--port',[string]$s.Port)
                $s.Host
            }
            'USB'{
                if(-not $s.Usb){throw (Get-VirageText 'Select a USB printer.')}
                $args+=@('--usb',$s.Usb)
                $s.Usb
            }
            'RAW'{
                if(-not $s.Queue){throw (Get-VirageText 'Select a Windows print queue.')}
                $args+=@('--printer',$s.Queue)
                $s.Queue
            }
            'File'{$s.Output}
        }
        if($s.Transport -eq 'File'){$warning=Get-VirageText 'This will save a maintenance command to the selected PRN file.'}
        elseif($Action -eq 'clean'){$warning=Get-VirageText 'Run one standard head-cleaning cycle? This uses ink. Wait until the printer is idle. Once accepted by the printer, the cleaning cycle cannot be cancelled.'}
        else{$warning=Get-VirageText 'Load a blank A4 sheet in the selected printer. Print the native nozzle check?'}
        $summary=(@($modelLabel,$s.Transport,$destination)|Where-Object {$_}) -join ' / '
        if([Windows.Forms.MessageBox]::Show($ui.Form,($warning+"`r`n"+$summary),'VirageRIP Light','YesNo','Warning') -ne 'Yes'){return}
        if($s.Transport -eq 'File'){
            if(-not $s.Output){Browse-Output;$s.Output=$ui.Output.Text.Trim();if(-not $s.Output){return}}
            if(Test-Path -LiteralPath $s.Output){if([Windows.Forms.MessageBox]::Show($ui.Form,(Get-VirageText 'Перезаписать выходной PRN-файл?'),'VirageRIP Light','YesNo','Question') -ne 'Yes'){return}}
            if($s.Input -and [IO.Path]::GetFullPath($s.Input) -eq [IO.Path]::GetFullPath($s.Output)){throw (Get-VirageText 'Choose a different file from the current input image.')}
            [IO.File]::WriteAllBytes($s.Output,(Get-MaintenanceBytes $Action $driver));Add-Log ((Get-VirageText 'Maintenance command saved: ')+$s.Output);return
        }
        # Keep byte-accurate command diagnostics privately, outside the installation.
        $bytes=Get-MaintenanceBytes $Action $driver
        $command=Format-ViragePowerShellCommand (Join-Path $runtime 'virage-submit.exe') $args
        Set-VirageCommand $command
        Add-Log $command -Role Value
        $logDirectory=Join-Path $env:LOCALAPPDATA 'VirageRIP/Logs'
        [void][IO.Directory]::CreateDirectory($logDirectory)
        $state.AuxLogPath=Join-Path $logDirectory ('maintenance-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N')+'.log')
        [IO.File]::WriteAllText($state.AuxLogPath,("action="+$Action+"`r`nmodel="+$driver+"`r`n"+$command+"`r`nbytes="+[BitConverter]::ToString($bytes)+"`r`n"),(New-Object Text.UTF8Encoding($false)))
        Add-Log ('[maintenance] log='+$state.AuxLogPath)
        # Submit uses stdin so no residual maintenance PRN needs cleanup.
        $p=New-VirageProcess (Join-Path $runtime 'virage-submit.exe') $args $runtime -InputBytes $bytes
        $state.AuxProcess=$p;$state.AuxOut=$p.StandardOutput.ReadToEndAsync();$state.AuxErr=$p.StandardError.ReadToEndAsync()
        $state.AuxCompleted={Add-Log (Get-VirageText 'Maintenance command sent. Wait for the printer to finish.');Set-VirageStatus 'Maintenance command sent. Wait for the printer to finish.' -Role Success}
        $state.Busy=$true;Set-ToolsBusy $true
    }catch{
        if($state.AuxLogPath){try{[IO.File]::AppendAllText($state.AuxLogPath,("startup_error="+$_.Exception.Message+"`r`n"),(New-Object Text.UTF8Encoding($false)))}catch{}}
        Show-Problem $_.Exception.Message
    }
}
<#
.SYNOPSIS
Starts the A4 test page operation for the current printer.

.DESCRIPTION
Uses the selected printer and connection settings to initiate the test page workflow.

.INPUTS
None.
#>
function Start-A4TestPage {
    if($state.Busy -or $state.DeviceTask){return}
    try{
        $s=Get-UiSettings
        if(-not $s.Curves[0]){throw (Get-VirageText 'Select a curve profile before printing the tonal test page.')}
        $s.Page='A4';$s.Orientation='Portrait';$s.Mode='Profile';$s.Fit=$false;$s.Rotation='0';$s.Position=$false;$s.Copies=1;$s.Dpi=360;$s.RasterDepth='16'
        $s.Input=Join-Path ([IO.Path]::GetTempPath()) ('VirageRIP-test-'+[guid]::NewGuid().ToString('N')+'.tif')
        if([Windows.Forms.MessageBox]::Show($ui.Form,(Get-VirageText 'Load a blank A4 sheet. One tonal test page will be printed using the selected paper, feed, resolution and curve profiles. Continue?'),'VirageRIP Light','YesNo','Warning') -ne 'Yes'){return}
        $state.TestPageSettings=$s
        Start-ToolProcess 'testpattern.exe' @('--type','test','--output',$s.Input,'--dpi','360','--printer-label',$s.Driver) {
            $settings=$state.TestPageSettings;$state.TestPageSettings=$null;$state.TempJobFile=$settings.Input
            Start-GuiJob -SettingsOverride $settings
            if(-not $state.Busy -and $state.TempJobFile){if(Test-Path -LiteralPath $state.TempJobFile){Remove-Item -LiteralPath $state.TempJobFile};$state.TempJobFile=$null}
        }
    }catch{Show-Problem $_.Exception.Message}
}
