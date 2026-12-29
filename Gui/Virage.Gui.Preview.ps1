# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
# Native read-only queries supply all printable bounds and image placement.

<#
.SYNOPSIS
Displays and edits the image placement on the Layout tab.

.DESCRIPTION
Start-VirageRIP.ps1 dot-sources this file to display the image thumbnail, page
bounds and rulers and to handle cropping, dragging and scaling. Read-only
virage-print.exe queries provide the thumbnail and printable geometry.
#>



<#
.SYNOPSIS
Creates the layout preview controls and connects painting, input, and resize events.

.DESCRIPTION
Registers handlers for painting, pointer placement, sizing handles, and tool actions on the
layout tab.

.PARAMETER LayoutTab
Layout tab container that owns the print preview controls.

.INPUTS
None.
#>
function Initialize-PrintPreview($LayoutTab) {
    $oldBody=$LayoutTab.Body;$LayoutTab.Page.Controls.Remove($oldBody)
    $split=New-Object Windows.Forms.TableLayoutPanel;$split.Dock='Fill';$split.ColumnCount=2;$split.RowCount=1
    [void]$split.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',44)))
    [void]$split.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',56)))
    $ui.LayoutSettings=$oldBody
    $settingsHost=[Windows.Forms.Panel]::new()
    $settingsHost.Dock='Fill';$settingsHost.AutoScroll=$true
    $settingsHost.Padding=[Windows.Forms.Padding]::new(0,0,8,0)
    $settingsHost.Margin=[Windows.Forms.Padding]::new(0,3,0,0)
    $oldBody.Dock='Top'
    $settingsHost.Controls.Add($oldBody)
    $leftColumn=[Windows.Forms.TableLayoutPanel]::new()
    $leftColumn.Dock='Fill';$leftColumn.Margin=[Windows.Forms.Padding]::new(0)
    $leftColumn.ColumnCount=1;$leftColumn.RowCount=1
    [void]$leftColumn.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
    [void]$leftColumn.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100))
    $leftColumn.Controls.Add($settingsHost,0,0);$split.Controls.Add($leftColumn,0,0)
    $settingsHost.Add_Resize({Resize-LayoutSettings})
    $right=[VirageRIP.ThemedGroupBox]::new();$right.Text=(Get-VirageText 'Предпросмотр и размещение');$right.Dock='Fill'
    $right.Padding=[Windows.Forms.Padding]::new(10,24,10,5);$right.Margin=[Windows.Forms.Padding]::new(3,3,3,0);$split.Controls.Add($right,1,0)
    $LayoutTab.Page.AutoScroll=$false;$LayoutTab.Page.Controls.Add($split);$ui.LayoutColumns=$split
    $script:editors.Add($right)
    foreach($group in $oldBody.Controls){foreach($table in $group.Controls){
        if($table -is [Windows.Forms.TableLayoutPanel]){
            $table.ColumnStyles[0].Width=if($group -eq $ui.ImageGroup){175}else{135}
        }
    }}
    $placement=$ui.Orientation.Parent
    $imagePadding=$ui.ImageGroup.Padding
    $ui.ImageGroup.Padding=[Windows.Forms.Padding]::new($imagePadding.Left,16,$imagePadding.Right,3)
    $ui.ImageGroup.Margin=[Windows.Forms.Padding]::new(0,0,0,3)
    $placementPadding=$placement.Parent.Padding
    $placement.Parent.Padding=[Windows.Forms.Padding]::new($placementPadding.Left,10,$placementPadding.Right,$placementPadding.Bottom)
    $placement.Parent.AutoSize=$false;$placement.Parent.Dock='Fill'
    $oldBody.RowStyles[$oldBody.GetRow($placement.Parent)].SizeType='Absolute'
    $placement.AutoSize=$false;$placement.Dock='Fill'
    foreach($row in $placement.RowStyles){$row.SizeType='Percent';$row.Height=1}
    $ui.Rotation.Anchor='Left,Right'
    $placement.ColumnStyles[0].Width=175
    foreach($control in $placement.Controls){
        if($control -is [Windows.Forms.Label]){$control.Margin=[Windows.Forms.Padding]::new(3,4,8,4)}
    }
    Initialize-PrintSummary ([pscustomobject]@{Body=$leftColumn;Page=$LayoutTab.Page})
    $leftColumn.RowStyles[1].SizeType='Absolute'
    $leftColumn.Add_SizeChanged({Request-LayoutSectionResize})
    $ui.ImageGroup.Add_SizeChanged({Request-LayoutSectionResize})
    Resize-LayoutSettings
    $body=New-Object Windows.Forms.TableLayoutPanel;$body.Dock='Fill';$body.ColumnCount=1;$body.RowCount=4
    [void]$body.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',36)))
    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    [void]$body.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute',30))

    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',36)))
    $right.Controls.Add($body)
    $toolbar=New-Flow;$toolbar.WrapContents=$false
    $ui.PreviewToolbar=$toolbar
    $toolbarRow=[Windows.Forms.TableLayoutPanel]::new()
    $toolbarRow.Dock='Fill';$toolbarRow.Margin=[Windows.Forms.Padding]::new(0)
    $toolbarRow.ColumnCount=2;$toolbarRow.RowCount=1
    [void]$toolbarRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
    [void]$toolbarRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
    [void]$toolbarRow.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100))
    $toolbarRow.Controls.Add($toolbar,0,0)
    $body.Controls.Add($toolbarRow,0,0)
    $vertical=New-PreviewToolbarButton 'Vertical' 'Центрировать по вертикали' {Center-PreviewImage 'Vertical'}
    $horizontal=New-PreviewToolbarButton 'Horizontal' 'Центрировать по горизонтали' {Center-PreviewImage 'Horizontal'}
    $topLeft=New-PreviewToolbarButton 'AlignTopLeft' 'Preview.AlignTopLeft' {Align-PreviewImageTopLeft}
    $center=New-PreviewToolbarButton 'Center' 'По центру' {Center-PreviewImage}
    $fit=New-PreviewToolbarButton 'Fit' 'Вписать' {
        $ui.Fit.Checked=$true;$ui.Position.Checked=$false
        $ui.Rotation.SelectedIndex=$(if(Get-PreviewPageTurn){2}else{0})
        Request-PreviewUpdate
    }
    $ui.PreviewFill=New-PreviewToolbarButton 'Fill' 'Заполнить область фотографией' {Fill-PreviewImage}
    $ui.PreviewFillPage=New-PreviewToolbarButton 'FillPage' 'Заполнить весь лист' {Stretch-PreviewToPrintable}
    $ui.Flip=New-Object VirageRIP.PreviewToggleButton
    $ui.Flip.Glyph=[VirageRIP.PreviewGlyph]::Flip
    $ui.Flip.Appearance='Button'
    $ui.Flip.Add_CheckedChanged({Request-PreviewUpdate})
    Set-PreviewToolbarButton $ui.Flip 'Flip (mirror)'
    $ui.Negative=New-Object VirageRIP.PreviewToggleButton
    $ui.Negative.Glyph=[VirageRIP.PreviewGlyph]::Negative
    $ui.Negative.Appearance='Button'
    $ui.Negative.Enabled=$false
    $ui.Negative.Add_CheckedChanged({Request-PreviewUpdate})
    Set-PreviewToolbarButton $ui.Negative 'Negative'
    $ui.PreviewRotate=New-PreviewToolbarButton 'RotatePhoto' '90° против часовой стрелки' {
        $selected=Get-Choice $ui.Rotation
        $angle=if($selected -ne 'auto'){[int]$selected}elseif($state.Preview.Pose){[int]$state.Preview.Pose.rotation}else{0}
        $ui.Rotation.SelectedIndex=1+[int]((($angle+90)%360)/90)
    }
    $ui.PreviewRotate.Enabled=$fullPhotoRotation
    $reset=New-PreviewToolbarButton 'ResetCrop' 'Reset crop' {Reset-PreviewCrop}
    $ui.PreviewPanorama=New-PreviewToolbarButton 'Panorama' 'Preview.FitPanorama' {Fit-PreviewPanorama}
    foreach($button in @($vertical,$horizontal,$topLeft,$center,$fit,$ui.PreviewFill,$ui.PreviewFillPage,$ui.Flip,$ui.Negative,$ui.PreviewRotate,$reset,$ui.PreviewPanorama)){$toolbar.Controls.Add($button)}
    $ui.PreviewCanvas=New-Object VirageRIP.PreviewPanel
    $ui.PreviewCanvas.AccessibleName=$right.Text
    $ui.PreviewCanvas.Dock='Fill';$ui.PreviewCanvas.BackColor=[Drawing.Color]::FromArgb(222,227,233)
    $ui.PreviewCanvasHost=[Windows.Forms.Panel]::new()
    $ui.PreviewCanvasHost.Dock='Fill'
    $ui.PreviewCanvasHost.Margin=$ui.PreviewCanvas.Margin
    $ui.PreviewCanvas.Margin=[Windows.Forms.Padding]::new(0)
    $ui.PreviewScrollX=[Windows.Forms.HScrollBar]::new()
    $ui.PreviewScrollY=[Windows.Forms.VScrollBar]::new()
    $ui.PreviewScrollX.Dock='Bottom';$ui.PreviewScrollY.Dock='Right'
    $ui.PreviewScrollX.Tag='X';$ui.PreviewScrollY.Tag='Y'
    foreach($bar in @($ui.PreviewScrollX,$ui.PreviewScrollY)){
        $bar.Visible=$false
        $bar.Add_Scroll({
            param($sender,$eventArgs)
            Reset-PreviewPhotoTip
            $preview=$state.Preview
            $axis=$sender.Tag
            $preview['PageViewOffset'+$axis]=$preview['PageScrollStart'+$axis]-$eventArgs.NewValue
            $ui.PreviewCanvas.Invalidate()
        })
    }
    $ui.PreviewCanvasHost.Controls.AddRange([Windows.Forms.Control[]]@($ui.PreviewCanvas,$ui.PreviewScrollY,$ui.PreviewScrollX))
    $body.Controls.Add($ui.PreviewCanvasHost,0,1)
    $measurements=New-Object Windows.Forms.TableLayoutPanel
    $measurements.Dock='Fill';$measurements.ColumnCount=10;$measurements.RowCount=1
    $measurements.Margin=[Windows.Forms.Padding]::new(0)
    for($i=0;$i -lt 9;$i++){[void]$measurements.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))}
    [void]$measurements.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
    [void]$measurements.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100))
    $ui.PreviewTop=New-Number -5000 5000 3.2 2
    $ui.PreviewLeft=New-Number -5000 5000 3.2 2
    $ui.PreviewWidth=New-Number 0.01 100000000 0.01 2
    $ui.PreviewHeight=New-Number 0.01 100000000 0.01 2
    $measurementFont=[Drawing.Font]::new($font.FontFamily,9)
    $state.PreviewMeasurementHints=@()
    $column=0
    foreach($field in @(@('Сверху (Y), мм',$ui.PreviewTop),@('Слева (X), мм',$ui.PreviewLeft),
                        @('Ширина, мм',$ui.PreviewWidth),@('Высота, мм',$ui.PreviewHeight))){
        $label=New-Label '';$label.Anchor='Right';$label.Font=$measurementFont;$label.Margin=[Windows.Forms.Padding]::new(1,0,1,0)
        $fieldControl=$field[1]
        $fieldControl.Font=$measurementFont;$fieldControl.Width=if($fieldControl.Minimum -lt 0){62}else{57};$fieldControl.TextAlign='Right';$fieldControl.Anchor='Left'
        $fieldControl.Margin=[Windows.Forms.Padding]::new(1,2,3,2)
        $measurements.Controls.Add($label,$column,0)
        $measurements.Controls.Add($fieldControl,($column+1),0)
        $state.PreviewMeasurementHints+=[pscustomobject]@{Source=$field[0];Label=$label;Control=$fieldControl}
        if($fieldControl -eq $ui.PreviewTop){$ui.PreviewTopCaption=$label}
        elseif($fieldControl -eq $ui.PreviewLeft){$ui.PreviewLeftCaption=$label}
        $column+=2
    }
    $unitLabel=New-LengthLabel 'mm';$unitLabel.Font=$measurementFont
    $unitLabel.Margin=[Windows.Forms.Padding]::new(0)
    $measurements.Controls.Add($unitLabel,$column,0)
    $body.Controls.Add($measurements,0,2)
    $ui.PreviewPlacementControls=@($ui.PreviewLeft,$ui.PreviewTop,$ui.PreviewWidth,$ui.PreviewHeight,$ui.PreviewScale,$vertical,$horizontal,$topLeft,$center,$ui.PreviewFill,$ui.PreviewFillPage,$ui.PreviewPanorama)
    foreach($control in $ui.PreviewPlacementControls){$control.Enabled=$false}
    $ui.PreviewClipInfo=[VirageRIP.PreviewStatusLabel]::new()
    $ui.PreviewClipInfo.AutoSize=$false;$ui.PreviewClipInfo.Dock='Fill'
    $ui.PreviewClipInfo.Margin=[Windows.Forms.Padding]::new(3,0,8,0)
    $ui.PreviewClipInfo.AutoEllipsis=$true;$ui.PreviewClipInfo.TextAlign='MiddleRight'
    $ui.PreviewClipInfo.ForeColor=(Get-VirageThemeColor 'Warning')
    $ui.PreviewClipInfo.Visible=$false
    $toolbarRow.Controls.Add($ui.PreviewClipInfo,1,0)
    $ui.PreviewInfo=New-Label (Get-VirageText 'Выберите изображение');$ui.PreviewInfo.Dock='Fill';$ui.PreviewInfo.AutoSize=$false
    $ui.PreviewInfo.Margin=[Windows.Forms.Padding]::new(3,2,8,2)
    $ui.PreviewInfo.AutoEllipsis=$true
    $ui.PreviewInfo.Add_TextChanged({param($sender,$eventArgs) $toolTip.SetToolTip($sender,$sender.Text)})
    $ui.PreviewInfo.ForeColor=(Get-VirageThemeColor 'Muted');$body.Controls.Add($ui.PreviewInfo,0,3)
    $state.Preview=@{
        Crop=@();RenderCrop=@();CropSource='';OrientedCrop='';Image=$null;Oriented=$null;Angle=-1;Pose=$null;Meta=$null;Process=$null;OutTask=$null;ErrTask=$null
        Desired=$null;DesiredSource='';DesiredThumbnail='';DesiredPose='';ThumbnailKey='';PoseKey='';Due=[datetime]::MinValue
        PredictedPoseKey='';QuietPoseKey='';ActiveKind='';ActiveKey='';ActivePath='';Started=[datetime]::MinValue;Sequence=0;Sync=$false;Drag=$null
        PageRect=$null;ImageRect=$null;Pointer=$null;PhotoTipVisible=$false;Zoom=1.0;Simulated=$false;Pending=$false;Clipped=$false;ViewTurned=$false;LegacyFeedPosition=$false;StretchPage=$false
        PageViewScale=1.0;PageViewMaxScale=6.0;PageViewOffsetX=0.0;PageViewOffsetY=0.0;PageViewCenter=[Drawing.PointF]::Empty
        PageScrollStartX=0.0;PageScrollStartY=0.0
        Work=(Join-Path ([IO.Path]::GetTempPath()) ('ViragePreview-'+[guid]::NewGuid().ToString('N')))
    }
    $ui.PreviewCanvas.Add_Paint({param($sender,$eventArgs) Paint-PrintPreview $eventArgs.Graphics $eventArgs.ClipRectangle})
    $ui.PreviewCanvas.Add_Resize({Reset-PreviewPhotoTip;$ui.PreviewCanvas.Invalidate()})
    $ui.PreviewPhotoTip=[Windows.Forms.ToolTip]::new()
    $ui.PreviewPhotoTipTimer=[Windows.Forms.Timer]::new()
    $ui.PreviewPhotoTipTimer.Interval=700
    $ui.PreviewPhotoTipTimer.Add_Tick({
        param($sender,$eventArgs)
        $sender.Stop()
        $canvas=$ui.PreviewCanvas
        $point=$state.Preview.Pointer
        if($null -eq $point -or -not $canvas.Visible -or -not $ui.Form.ContainsFocus -or
            [Windows.Forms.Control]::MouseButtons -ne 'None'){return}
        if($canvas.PointToClient([Windows.Forms.Cursor]::Position) -ne $point){return}
        Show-PreviewPhotoTip $point
    })
    $ui.PreviewCanvas.Add_VisibleChanged({if(-not $ui.PreviewCanvas.Visible){Reset-PreviewPhotoTip}})
    $ui.Form.Add_Deactivate({Reset-PreviewPhotoTip})
    $ui.PreviewCanvas.Add_Disposed({
        $ui.PreviewPhotoTipTimer.Dispose()
        $ui.PreviewPhotoTip.Dispose()
    })
    Initialize-PreviewContextMenu
    $ui.PreviewCanvas.Add_MouseDown({
        param($sender,$eventArgs)
        Reset-PreviewPhotoTip
        if($eventArgs.Button -eq 'Left'){Begin-PreviewDrag $eventArgs.Location}
    })
    $ui.PreviewCanvas.Add_MouseMove({
        param($sender,$eventArgs)
        $point=$eventArgs.Location
        if($state.Preview.Pointer -ne $point){
            Reset-PreviewPhotoTip
            $state.Preview.Pointer=$point
            if([Windows.Forms.Control]::MouseButtons -eq 'None' -and (Test-PreviewPhotoPoint $point)){
                $ui.PreviewPhotoTipTimer.Start()
            }
        }
        Move-PreviewDrag $point
        Update-PreviewPointerStatus
    })
    $ui.PreviewCanvas.Add_MouseLeave({
        param($sender,$eventArgs)
        $state.Preview.Pointer=$null
        Reset-PreviewPhotoTip
        Update-PreviewPointerStatus
    })
    $ui.PreviewCanvas.Add_MouseUp({param($sender,$eventArgs)
        if($eventArgs.Button -eq 'Left'){End-PreviewDrag}
        if($eventArgs.Button -eq 'Right' -and (Test-PreviewPhotoPoint $eventArgs.Location)){
            $ui.PreviewContextMenu.Show($sender,$eventArgs.Location)
        }
    })
    $ui.PreviewCanvas.Add_MouseCaptureChanged({param($sender,$eventArgs)
        if(-not $sender.Capture){End-PreviewDrag}
    })
    $wheel={
        param($sender,$eventArgs)
        if($eventArgs -is [Windows.Forms.HandledMouseEventArgs] -and $eventArgs.Handled){return}
        $canvas=$ui.PreviewCanvas
        if(-not $canvas.Visible){return}
        $point=$canvas.PointToClient($sender.PointToScreen($eventArgs.Location))
        if(-not $canvas.ClientRectangle.Contains($point)){return}
        $control=([Windows.Forms.Control]::ModifierKeys -band [Windows.Forms.Keys]::Control) -ne 0
        if(Invoke-PreviewWheel $point $eventArgs.Delta $control){
            if($eventArgs -is [Windows.Forms.HandledMouseEventArgs]){$eventArgs.Handled=$true}
        }
    }
    $ui.PreviewCanvas.Add_MouseWheel($wheel)
    $ui.Form.Add_MouseWheel($wheel)
    $ui.PreviewCanvas.Add_KeyDown({param($sender,$eventArgs) Reset-PreviewPhotoTip;Move-PreviewFromKey $eventArgs})
    $ui.PreviewLeft.Add_ValueChanged({Move-PreviewFromNumbers})
    $ui.PreviewTop.Add_ValueChanged({Move-PreviewFromNumbers})
    foreach($coordinate in @($ui.PreviewLeft,$ui.PreviewTop)){
        $coordinate.Add_TextChanged({param($sender,$eventArgs) Update-PreviewCoordinateColor $sender})
    }
    $ui.PreviewScale.Add_ValueChanged({Resize-PreviewImage})
    $ui.PreviewWidth.Add_ValueChanged({param($sender,$eventArgs) Resize-PreviewFromLength $sender})
    $ui.PreviewHeight.Add_ValueChanged({param($sender,$eventArgs) Resize-PreviewFromLength $sender})
}
<#
.SYNOPSIS
Creates the photo's context menu.

.DESCRIPTION
Adds the two size editors and routes the remaining menu items through the existing
toolbar controls. Captions, availability, and toggle states are refreshed when it opens.

.INPUTS
None.
#>
function Initialize-PreviewContextMenu {
    $menu=[Windows.Forms.ContextMenuStrip]::new()
    $ui.PreviewContextMenu=$menu
    $menu.ShowImageMargin=$false
    $menu.ShowCheckMargin=$true
    foreach($control in @($ui.PreviewWidth,$ui.PreviewHeight)){
        $item=[Windows.Forms.ToolStripMenuItem]::new()
        $item.Tag=$control
        $item.Add_Click({param($sender,$eventArgs) Show-PreviewSizeDialog $sender.Tag $sender.Text})
        [void]$menu.Items.Add($item)
    }
    [void]$menu.Items.Add([Windows.Forms.ToolStripSeparator]::new())
    foreach($button in $ui.PreviewToolbar.Controls){
        $item=[Windows.Forms.ToolStripMenuItem]::new()
        $item.Tag=$button
        $item.Add_Click({
            param($sender,$eventArgs)
            $button=$sender.Tag
            if($state.Busy -or $state.Preview.Pending -or -not $state.Preview.Pose -or -not $button.Enabled){return}
            if($button -is [Windows.Forms.CheckBox]){$button.Checked=-not $button.Checked}
            else{$button.PerformClick()}
        })
        [void]$menu.Items.Add($item)
    }
    [void]$menu.Items.Add([Windows.Forms.ToolStripSeparator]::new())
    $fileInfo=[Windows.Forms.ToolStripMenuItem]::new()
    $fileInfo.Name='TiffInfo'
    $fileInfo.Add_Click({Show-PreviewTiffInfo})
    [void]$menu.Items.Add($fileInfo)
    $menu.Add_Opening({
        param($sender,$eventArgs)
        if($state.Busy -or $state.Preview.Pending -or -not $state.Preview.Pose){
            $eventArgs.Cancel=$true
            return
        }
        $info=$sender.Items['TiffInfo']
        $info.Text=Get-VirageText 'Preview.TiffInfo'
        $info.Enabled=$null -ne (Get-PreviewTiffFile)
        foreach($item in $sender.Items){
            $target=$item.Tag
            if(-not $target){continue}
            if($target -eq $ui.PreviewWidth){$item.Text=Get-VirageText 'Preview.SetWidth'}
            elseif($target -eq $ui.PreviewHeight){$item.Text=Get-VirageText 'Preview.SetHeight'}
            else{$item.Text=$target.AccessibleName}
            $item.Enabled=$target.Enabled
            $item.Checked=($target -is [Windows.Forms.CheckBox]) -and $target.Checked
        }
    })
    $ui.PreviewCanvas.Add_Disposed({if($ui.PreviewContextMenu){$ui.PreviewContextMenu.Dispose()}})
}

<#
.SYNOPSIS
Prompts for a width or height in the current layout unit.

.DESCRIPTION
Uses the existing layout size field to apply the confirmed value and preserve the photo's aspect ratio.

.PARAMETER Control
The corresponding width or height field below the layout preview.

.PARAMETER Caption
Localized dialog title and accessible name for the size editor.

.INPUTS
None.
#>
function Show-PreviewSizeDialog([Windows.Forms.NumericUpDown]$Control,[string]$Caption) {
    if(-not $Control.Enabled -or $state.Busy -or $state.Preview.Pending -or -not $state.Preview.Pose){return}
    $dialog=[Windows.Forms.Form]::new()
    try {
        $dialog.Text=$Caption
        $dialog.Font=$ui.Form.Font;$dialog.StartPosition='CenterParent'
        $dialog.ShowInTaskbar=$false;$dialog.FormBorderStyle='FixedDialog'
        $dialog.MinimizeBox=$false;$dialog.MaximizeBox=$false
        $dialog.AutoSize=$true;$dialog.AutoSizeMode='GrowAndShrink'
        $dialog.BackColor=Get-VirageThemeColor 'Background'
        $dialog.ForeColor=Get-VirageThemeColor 'Foreground'
        $body=New-Flow
        $body.FlowDirection='TopDown';$body.WrapContents=$false
        $body.Padding=[Windows.Forms.Padding]::new(12)
        $size=New-Flow
        $size.WrapContents=$false
        $editor=New-Number $Control.Minimum $Control.Maximum $Control.Value $Control.DecimalPlaces
        $editor.Increment=$Control.Increment
        $editor.AccessibleName=$Caption
        $editor.Width=100;$editor.TextAlign='Right'
        $editor.BackColor=Get-VirageThemeColor 'Field';$editor.ForeColor=Get-VirageThemeColor 'FieldText'
        $unit=New-Label (Get-LengthSymbol)
        $unit.Anchor='Left'
        $size.Controls.AddRange([Windows.Forms.Control[]]@($editor,$unit))
        $body.Controls.Add($size)
        $buttons=New-Flow
        $buttons.WrapContents=$false
        $apply=New-Button 'OK'
        $cancel=New-Button (Get-VirageText 'Отмена')
        foreach($button in @($apply,$cancel)){
            $button.UseVisualStyleBackColor=$false
            $button.BackColor=Get-VirageThemeColor 'Button';$button.ForeColor=Get-VirageThemeColor 'Foreground'
        }
        $apply.DialogResult='OK';$cancel.DialogResult='Cancel'
        $buttons.Controls.AddRange([Windows.Forms.Control[]]@($apply,$cancel))
        $body.Controls.Add($buttons);$dialog.Controls.Add($body)
        $dialog.AcceptButton=$apply;$dialog.CancelButton=$cancel;$dialog.ActiveControl=$editor
        if($dialog.ShowDialog($ui.Form) -eq 'OK'){$Control.Value=$editor.Value}
    } finally {$dialog.Dispose()}
}

<#
.SYNOPSIS
Identifies a selected TIFF or BigTIFF by its file header.

.DESCRIPTION
Reads only the first four bytes and returns the file information when the signature matches.

.INPUTS
None.

.OUTPUTS
System.IO.FileInfo. The selected TIFF file, if available.
#>
function Get-PreviewTiffFile {
    try {
        $file=Get-Item -LiteralPath $ui.Input.Text -ErrorAction Stop
        if($file -isnot [IO.FileInfo]){return}
        $reader=[IO.BinaryReader]::new([IO.File]::OpenRead($file.FullName))
        try {
            # BinaryReader reads little endian. These are the TIFF and BigTIFF signatures in both byte orders.
            if($reader.ReadUInt32() -in @(0x002A4949,0x002B4949,0x2A004D4D,0x2B004D4D)){return $file}
        } finally {$reader.Dispose()}
    } catch {return}
}

<#
.SYNOPSIS
Applies the active VirageRIP theme to the TIFF properties dialog.

.DESCRIPTION
Uses the journal's colors for TIFF headings, property names, values, and diagnostics.
Preserves the user's selection when the theme changes.

.PARAMETER Dialog
TIFF properties window containing the report and close button in its Tag.

.INPUTS
None.
#>
function Set-PreviewTiffInfoTheme([Windows.Forms.Form]$Dialog) {
    $report=$Dialog.Tag
    $box=$report.TextBox
    $palette=$script:viragePalette
    $colors=Get-DiagnosticColors
    $Dialog.BackColor=$palette.Background;$Dialog.ForeColor=$palette.Foreground
    $report.Actions.BackColor=$palette.Background
    $report.Brand.LeftColor=$ui.Wordmark.LeftColor
    $report.Brand.RightColor=$ui.Wordmark.RightColor
    $report.Brand.LightColor=$ui.Wordmark.LightColor
    $report.Brand.Invalidate()
    $report.Close.BackColor=$palette.Button;$report.Close.ForeColor=$palette.Foreground
    $report.Close.DarkPalette=$palette.Mode -eq 'dark'
    $report.Close.DisabledTextColor=$palette.Muted
    $box.BackColor=$palette.Field;$box.ForeColor=$palette.FieldText
    if([Environment]::OSVersion.Version.Build -ge 22000){
        $dark=[int]($palette.Mode -eq 'dark')
        [void][VirageRIP.ThemeNative]::DwmSetWindowAttribute($Dialog.Handle,20,[ref]$dark,4)
    }
    $start=$box.SelectionStart;$length=$box.SelectionLength
    $text=$box.Text
    $bold=[Drawing.Font]::new($box.Font,[Drawing.FontStyle]::Bold)
    $box.SuspendLayout()
    try {
        $box.SelectAll()
        $box.SelectionFont=$box.Font
        $box.SelectionColor=$colors.Default
        $pattern='(?m)^(?<heading>TIFF Directory[^\r\n]*|(?:IFD|SubIFD)[ \t]+\d+[^\r\n]*|EXIF|GPS|(?:Big)?TIFF · [^\r\n]*)[ \t]*$|^(?<diagnostic>TIFF(?: warning)?:[^\r\n]*)|^[ \t]*(?<key>\p{L}[^:\r\n]{0,62}?)[ \t]*:[ \t]*(?<value>[^\r\n]+)'
        foreach($match in [regex]::Matches($text,$pattern)){
            $heading=$match.Groups['heading'];$diagnostic=$match.Groups['diagnostic']
            if($heading.Success){
                $box.Select($heading.Index,$heading.Length)
                $box.SelectionFont=$bold;$box.SelectionColor=$colors.Key
            }elseif($diagnostic.Success){
                $box.Select($diagnostic.Index,$diagnostic.Length)
                $box.SelectionColor=if($diagnostic.Value.StartsWith('TIFF warning:')){$colors.Warning}else{$colors.Error}
            }else{
                $key=$match.Groups['key'];$value=$match.Groups['value']
                $box.Select($key.Index,$key.Length)
                $box.SelectionColor=$colors.Key
                $box.Select($value.Index,$value.Length)
                $box.SelectionColor=$colors.Value
            }
        }
        $box.Select($start,$length)
    } finally {
        $box.ResumeLayout()
        $bold.Dispose()
    }
}

<#
.SYNOPSIS
Displays the selected TIFF's file properties and embedded metadata.

.DESCRIPTION
Runs the native TIFF metadata query and displays its report in a read-only window.

.INPUTS
None.
#>
function Show-PreviewTiffInfo {
    $file=Get-PreviewTiffFile
    if(-not $file){return}
    $dialog=[Windows.Forms.Form]::new()
    try {
        $dialog.Name='ViragePreviewTiffInfo'
        $dialog.Owner=$ui.Form
        $dialog.Text=(Get-VirageText 'Preview.TiffInfo')+' — '+$file.Name
        $dialog.Font=$ui.Form.Font;$dialog.StartPosition='CenterParent'
        $dialog.Size=[Drawing.Size]::new(740,580)
        $dialog.MinimumSize=[Drawing.Size]::new(430,320)
        $dialog.ShowInTaskbar=$false;$dialog.MinimizeBox=$false
        $dialog.Icon=$ui.Form.Icon

        $header=New-Flow
        $header.Dock='Top';$header.WrapContents=$false;$header.AutoSizeMode='GrowAndShrink'
        $header.Padding=[Windows.Forms.Padding]::new(12,5,12,5)
        $brand=[VirageRIP.Wordmark]::new()
        $brand.Font=$ui.Wordmark.Font
        $brand.Margin=[Windows.Forms.Padding]::new(0)
        $header.Controls.Add($brand)

        $text=[Windows.Forms.RichTextBox]::new()
        $text.Dock='Fill';$text.ReadOnly=$true;$text.WordWrap=$false;$text.DetectUrls=$false
        $text.ScrollBars='Both'
        $summary=($file | Format-List FullName,Length,Attributes,CreationTime,LastWriteTime,LastAccessTime |
            Out-String -Width 4096).Trim()
        try {
            $result=Invoke-VirageQuery $runtime 'virage-print.exe' @('--tiff-info',$file.FullName) -AllowedExitCodes @(0,1)
            # XMP packets reserve whitespace after the XML for future edits.
            $metadata=$result.Output.Trim() -replace '(</x:xmpmeta>[ \t]*(?>\r\n|\n|\r))[ \t\r\n]+(?=<\?xpacket[ \t]+end[ \t]*=[ \t]*["''][wr]["''][ \t]*\?>)','$1'
            $text.Text=(@($summary,$metadata,$result.Error.Trim()) | Where-Object {$_}) -join
                ([Environment]::NewLine+[Environment]::NewLine)
        } catch {
            $text.Text=$summary+[Environment]::NewLine+[Environment]::NewLine+$_.Exception.Message
        }
        $dialog.Controls.Add($text)
        $actions=New-Flow
        $actions.Dock='Bottom';$actions.FlowDirection='RightToLeft'
        $close=New-Button (Get-VirageText 'Закрыть')
        $close.DialogResult='Cancel';$close.UseVisualStyleBackColor=$false
        $actions.Controls.Add($close);$dialog.Controls.Add($actions)
        $dialog.Controls.Add($header)
        $dialog.CancelButton=$close;$dialog.ActiveControl=$text
        $dialog.Tag=@{TextBox=$text;Actions=$actions;Close=$close;Brand=$brand}
        Set-PreviewTiffInfoTheme $dialog
        [void]$dialog.ShowDialog($ui.Form)
    } finally {$dialog.Dispose()}
}

<#
.SYNOPSIS
Checks whether a point is over the current photo in the layout preview.

.DESCRIPTION
Uses the drawn photo bounds and excludes busy, pending, and active drag states.

.PARAMETER Point
Pointer position in client pixels.

.INPUTS
None.

.OUTPUTS
System.Boolean. True when the photo can receive a new pointer action.
#>
function Test-PreviewPhotoPoint([Drawing.Point]$Point) {
    $preview=$state.Preview
    return (-not $state.Busy -and -not $preview.Pending -and -not $preview.Drag -and
        $preview.Image -and $preview.Pose -and $preview.ImageRect -and $preview.ImageRect.Contains($Point.X,$Point.Y))
}

<#
.SYNOPSIS
Cancels the pending tooltip and hides any displayed photo tooltip.

.DESCRIPTION
Runs when the pointer moves, the user begins an interaction, or the preview loses focus or visibility.

.INPUTS
None.
#>
function Reset-PreviewPhotoTip {
    if($ui.PreviewCanvas.IsDisposed){return}
    if($ui.PreviewPhotoTipTimer){$ui.PreviewPhotoTipTimer.Stop()}
    if($state.Preview.PhotoTipVisible){
        $ui.PreviewPhotoTip.Hide($ui.PreviewCanvas)
        $state.Preview.PhotoTipVisible=$false
    }
}

<#
.SYNOPSIS
Shows the photo's tooltip after the pointer has stopped moving.

.DESCRIPTION
Shows the placed height and width in the current layout unit, followed by the mouse shortcuts.

.PARAMETER Point
Pointer position in client pixels.

.INPUTS
None.
#>
function Show-PreviewPhotoTip([Drawing.Point]$Point) {
    if($ui.PreviewContextMenu.Visible -or -not (Test-PreviewPhotoPoint $Point)){return}
    $factor=25.4/(72*(Get-LengthFactor))
    $pose=$state.Preview.Pose
    $width=$pose.width_pt*$factor;$height=$pose.height_pt*$factor
    if(Get-PreviewPageTurn $pose.page_width_pt $pose.page_height_pt){$width,$height=$height,$width}
    $format=Get-VirageText 'Preview.PhotoDimensions'
    $text=($format -f $height,$width,(Get-LengthSymbol))+[Environment]::NewLine+
        (Get-VirageText 'Preview.PhotoMouseHint')
    $position=[Drawing.Point]::new(($Point.X+12),($Point.Y+20))
    $ui.PreviewPhotoTip.Show($text,$ui.PreviewCanvas,$position,3500)
    $state.Preview.PhotoTipVisible=$true
}

<#
.SYNOPSIS
Sets the localized caption and accessibility information for a preview button.

.DESCRIPTION
Keeps visible tooltips and accessibility names bound to the same localized phrase.

.PARAMETER Button
Existing WinForms preview toolbar control.

.PARAMETER Caption
Source phrase used for the tooltip and accessible name.

.INPUTS
None.
#>
function Set-PreviewToolbarButton([Windows.Forms.ButtonBase]$Button,[string]$Caption) {
    $Button.AutoSize=$false
    $Button.Size=[Drawing.Size]::new(34,30)
    $Button.Margin=[Windows.Forms.Padding]::new(3,2,3,2)
    $Button.AccessibleName=Get-VirageText $Caption
    $toolTip.SetToolTip($Button,$Button.AccessibleName)
}
<#
.SYNOPSIS
Creates an icon button bound to the supplied preview action.

.DESCRIPTION
Binds the click action and configures the accessible caption for the custom glyph.

.PARAMETER Glyph
Icon identifier rendered on the button.

.PARAMETER Caption
Source caption used for accessibility and the tooltip.

.PARAMETER Action
Script block invoked when the button is clicked.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.ButtonBase. Configured icon button.
#>
function New-PreviewToolbarButton([VirageRIP.PreviewGlyph]$Glyph,[string]$Caption,[scriptblock]$Action) {
    $button=New-Object VirageRIP.ThemedButton
    $button.Glyph=$Glyph
    Set-PreviewToolbarButton $button $Caption
    $button.Add_Click($Action)
    return $button
}
<#
.SYNOPSIS
Reflows the layout tab settings and preview for the available window size.

.DESCRIPTION
Recomputes the settings and preview widths as the available client area changes.

.INPUTS
None.
#>
function Resize-LayoutSettings {
    if(-not $ui.ContainsKey('LayoutSettings')){return}
    $portrait=$ui.OrientationChoices['portrait']
    $millimeters=$ui.LengthUnits['mm']
    $firstColumn=[math]::Max($portrait.PreferredSize.Width+$portrait.Margin.Horizontal,
                            $millimeters.PreferredSize.Width+$millimeters.Margin.Horizontal)+6
    foreach($radioPanel in @($millimeters.Parent,$ui.Orientation)){
        if($radioPanel.ColumnStyles[0].Width -ne $firstColumn){$radioPanel.ColumnStyles[0].Width=$firstColumn}
    }
    $width=[math]::Max(260,$ui.LayoutSettings.Parent.ClientSize.Width-52)
    foreach($group in $ui.LayoutSettings.Controls){foreach($table in $group.Controls){
        if($table -isnot [Windows.Forms.TableLayoutPanel]){continue}
        $captionWidth=[int]$table.ColumnStyles[0].Width
        foreach($control in $table.Controls){
            if($control -is [Windows.Forms.Label]){
                $maximum=$(if($table.GetColumnSpan($control) -eq 3){$width}else{$captionWidth-10})
                if($control.MaximumSize.Width -ne $maximum){
                    $control.MaximumSize=[Drawing.Size]::new($maximum,0)
                }
            }elseif($control -is [Windows.Forms.CheckBox]){
                $maximum=[math]::Max(150,$width-$captionWidth-5)
                if($control.MaximumSize.Width -ne $maximum){
                    $control.MaximumSize=[Drawing.Size]::new($maximum,0)
                }
            }
        }
    }}
    Request-LayoutSectionResize
}
<#
.SYNOPSIS
Queues layout section sizing after WinForms finishes arranging the controls.

.DESCRIPTION
Coalesces resize notifications so the height calculation sees the final sizes
of the column and image group.

.INPUTS
None.
#>
function Request-LayoutSectionResize {
    if(-not $ui.PrintSummaryTable -or $state.LayoutSectionsSizing -or $state.LayoutSectionResizePending){return}
    if(-not $ui.Form.IsHandleCreated){
        Resize-LayoutSections
        return
    }
    $state.LayoutSectionResizePending=$true
    [void]$ui.Form.BeginInvoke([Action]{
        $state.LayoutSectionResizePending=$false
        Resize-LayoutSections
    })
}
<#
.SYNOPSIS
Distributes unused height between placement settings and the print summary.

.DESCRIPTION
Reserves the minimum height for both groups and shares any extra space per row.
The image section keeps its preferred height. At short window sizes, the
settings pane can scroll while the complete summary stays visible.

.INPUTS
None.
#>
function Resize-LayoutSections {
    if(-not $ui.PrintSummaryTable -or $ui.PrintSummaryTable.RowCount -eq 0 -or $state.LayoutSectionsSizing){return}
    $state.LayoutSectionsSizing=$true
    try{
        $placement=$ui.Orientation.Parent
        $placementGroup=$placement.Parent
        $summary=$ui.PrintSummaryTable
        $summaryGroup=$summary.Parent
        $settingsHost=$ui.LayoutSettings.Parent
        $leftColumn=$settingsHost.Parent
        $placementRow=$ui.LayoutSettings.RowStyles[$ui.LayoutSettings.GetRow($placementGroup)]
        $placementFrame=$placementGroup.DisplayRectangle.Top+$placementGroup.Padding.Bottom
        $summaryFrame=$summaryGroup.DisplayRectangle.Top+$summaryGroup.Padding.Bottom
        $placement.SuspendLayout()
        $summary.SuspendLayout()
        try{
            # Measure every placement row at equal weight before assigning the spare pixels.
            foreach($style in $placement.RowStyles){$style.Height=1}
            $placementHeight=$placement.GetPreferredSize([Drawing.Size]::new($placement.Width,0)).Height+$placementFrame
            $summaryHeight=($summary.Font.Height+2)*$summary.RowCount+$summaryFrame
            $settingsHeight=$ui.ImageGroup.Bottom+$ui.ImageGroup.Margin.Bottom+
                $placementHeight+$placementGroup.Margin.Vertical+$settingsHost.Margin.Vertical+$settingsHost.Padding.Vertical
            $extra=[math]::Max(0,$leftColumn.ClientSize.Height-$settingsHeight-$summaryHeight)
            $placementExtra=[int][math]::Floor($extra*$placement.RowCount/($placement.RowCount+$summary.RowCount))
            $summaryHeight+=$extra-$placementExtra
            $placementHeight+=$placementExtra
            $summaryRow=$leftColumn.RowStyles[1]
            if($summaryRow.Height -ne $summaryHeight){
                $summaryRow.Height=$summaryHeight
                $leftColumn.PerformLayout()
            }
            $placementRowHeight=$placementHeight+$placementGroup.Margin.Vertical
            if($placementRow.Height -ne $placementRowHeight){
                $placementRow.Height=$placementRowHeight
                $ui.LayoutSettings.PerformLayout()
            }
            foreach($section in @(@($placement,($placementHeight-$placementFrame)),@($summary,($summaryHeight-$summaryFrame)))){
                $table,$contentHeight=$section
                $rowHeight=[int][math]::Floor($contentHeight/$table.RowCount)
                $remainder=$contentHeight%$table.RowCount
                for($row=0;$row -lt $table.RowCount;$row++){
                    $height=$rowHeight+[int]($row -lt $remainder)
                    if($table.RowStyles[$row].Height -ne $height){$table.RowStyles[$row].Height=$height}
                }
            }
        }finally{
            $placement.ResumeLayout($true)
            $summary.ResumeLayout($true)
        }
    }finally{$state.LayoutSectionsSizing=$false}
}
<#
.SYNOPSIS
Disposes the cached preview image and its transformed variants.

.DESCRIPTION
Releases the image objects held by the preview cache before loading another source.

.INPUTS
None.
#>
function Clear-PreviewBitmaps {
    $p=$state.Preview
    if($p.Oriented){$p.Oriented.Dispose();$p.Oriented=$null}
    if($p.Image){$p.Image.Dispose();$p.Image=$null}
    $p.Angle=-1
}
<#
.SYNOPSIS
Queues a debounced native layout or thumbnail request.

.DESCRIPTION
Quiet placement changes can repaint a provisional layout while the native result is pending.

.PARAMETER QuietPlacement
Updates a changed pose without treating the existing thumbnail as stale.

.INPUTS
None.
#>
function Request-PreviewUpdate([switch]$QuietPlacement) {
    if(-not $state.Ready -or -not $ui.ContainsKey('PreviewCanvas')){return}
    $p=$state.Preview
    if($p.Sync -or $p.Simulated -or $state.Busy){return}
    Sync-ViragePdfSource
    $settings=Get-UiSettings;$p.Desired=$settings
    if(-not $settings.Input -or -not(Test-Path -LiteralPath $settings.Input -PathType Leaf)){
        Clear-PreviewBitmaps;$p.Pose=$null;$p.Meta=$null;$p.ImageRect=$null;$p.Pending=$false
        $p.Crop=@();$p.RenderCrop=@();$p.CropSource=''
        $p.DesiredSource='';$p.DesiredThumbnail='';$p.DesiredPose=''
        $p.ThumbnailKey='';$p.PoseKey='';$p.PredictedPoseKey='';$p.QuietPoseKey=''
        Reset-PreviewPhotoTip
        Update-PrintSummary
        foreach($control in $ui.PreviewPlacementControls){$control.Enabled=$false}
        Update-PreviewClipping
        $ui.PreviewInfo.Text=if($state.Pdf.Error){Get-VirageText $state.Pdf.Error}
            elseif($state.Pdf.Source){Get-VirageText 'Подготовка предпросмотра…'}
            else{(Get-VirageText 'Выберите TIFF / PGM / PPM') -replace 'TIFF\s*/-?\s*PGM\s*/-?\s*PPM','TIFF / PGM / PPM / PDF'}
        $ui.PreviewCanvas.Invalidate();return
    }
    $file=Get-Item -LiteralPath $settings.Input
    $sourceKey=$file.FullName+'|'+$file.Length+'|'+$file.LastWriteTimeUtc.Ticks
    if($p.CropSource -ne $sourceKey){$p.Crop=@();$p.CropSource=$sourceKey}
    $settings.Crop=@($p.Crop);$settings.CropSource=$p.CropSource
    $geometry=[ordered]@{}
    foreach($key in @('Flip','Negative','ViewTurned','ViewCoordinates','Crop','Driver','Black','Resolution','Media','Slot','Page','WidthMm','HeightMm','Dpi','Fit','StretchPage','Orientation','Rotation','Position','LeftMm','TopMm','RasterDepth','Advanced')){$geometry[$key]=$settings[$key]}
    $poseKey=$sourceKey+'|'+($geometry|ConvertTo-Json -Depth 8 -Compress)
    if($p.DesiredSource -ne $sourceKey){
        Clear-PreviewBitmaps;$p.Pose=$null;$p.Meta=$null
        $p.PageViewScale=1.0;$p.PageViewOffsetX=0.0;$p.PageViewOffsetY=0.0
        Update-PrintSummary
    }
    $thumbnailKey=$sourceKey+'|'+[bool]$settings.Negative
    if($p.DesiredPose -eq $poseKey -and $p.DesiredThumbnail -eq $thumbnailKey){return}
    Reset-PreviewPhotoTip
    $p.DesiredThumbnail=$thumbnailKey
    $p.Pending=-not $QuietPlacement
    $p.QuietPoseKey=''
    if($QuietPlacement){
        $p.PredictedPoseKey=$poseKey;$p.QuietPoseKey=$poseKey
    }else{
        foreach($control in $ui.PreviewPlacementControls){$control.Enabled=$false}
        if(-not $p.Pose){Update-PreviewClipping}
    }
    $p.DesiredSource=$sourceKey;$p.DesiredPose=$poseKey;$p.Due=[datetime]::UtcNow.AddMilliseconds(300)
    if(-not $state.Capabilities -or -not $state.Capabilities.PreviewSupported){
        $ui.PreviewInfo.Text=(Get-VirageText 'Установленный движок не поддерживает предпросмотр. Пересоберите RIP: .\Build-Windows.ps1, затем перезапустите GUI.').Replace('Build-Windows.ps1', 'Build-Windows.ps1 -Build');$ui.PreviewCanvas.Invalidate();return
    }
    if(-not $QuietPlacement){
        $ui.PreviewInfo.Text=(Get-VirageText 'Подготовка предпросмотра…');$ui.PreviewCanvas.Invalidate()
    }
}
<#
.SYNOPSIS
Starts due preview work and applies only results that still match the active settings.

.DESCRIPTION
Runs from the UI timer. Discards stale worker results before applying layout or replacing the
thumbnail.

.INPUTS
None.
#>
function Pump-PrintPreview {
    if(-not $ui.ContainsKey('PreviewCanvas')){return}
    $p=$state.Preview
    if($p.Drag){return}
    if($p.Process){
        if(-not $p.Process.HasExited){
            if(([datetime]::UtcNow-$p.Started).TotalSeconds -gt 30){$p.Process.Kill();$ui.PreviewInfo.Text=(Get-VirageText 'Предпросмотр не получен за 30 секунд.')}
            return
        }
        if(-not $p.OutTask.IsCompleted -or -not $p.ErrTask.IsCompleted){return}
        try{
            $stdout=$p.OutTask.GetAwaiter().GetResult();$stderr=$p.ErrTask.GetAwaiter().GetResult()
            $current=($p.ActiveKind -eq 'Thumbnail' -and $p.ActiveKey -eq $p.DesiredThumbnail) -or ($p.ActiveKind -eq 'Layout' -and $p.ActiveKey -eq $p.DesiredPose)
            if($current){
                if($p.Process.ExitCode -ne 0){throw $stderr.Trim()}
                $data=$stdout|ConvertFrom-Json
                $redraw=$true
                if($p.ActiveKind -eq 'Thumbnail'){
                    $info=Get-Item -LiteralPath $p.ActivePath
                    $largeThumbnail=$state.Capabilities.LargeThumbnailSupported
                    $maximumSide=if($largeThumbnail){8192}else{1024}
                    $maximumBytes=if($largeThumbnail){13MB}else{4MB}
                    if($info.Length -gt $maximumBytes){
                        throw ((Get-VirageText 'Уменьшенное изображение превышает 4 МБ.').Replace('4',[string]($maximumBytes/1MB)))
                    }
                    $stream=[IO.File]::OpenRead($p.ActivePath)
                    try{
                        $decoded=[Drawing.Image]::FromStream($stream)
                        try{
                            if($decoded.Width -gt $maximumSide -or $decoded.Height -gt $maximumSide){
                                throw ((Get-VirageText 'Предпросмотр превышает 1024 пикселя.').Replace('1024',[string]$maximumSide))
                            }
                            if([long]$decoded.Width*$decoded.Height -gt 4MB){
                                throw (Get-VirageText 'Уменьшенное изображение превышает 4 МБ.')
                            }
                            $bitmap=New-Object Drawing.Bitmap($decoded)
                        }finally{$decoded.Dispose()}
                    }finally{$stream.Dispose()}
                    Clear-PreviewBitmaps;$p.Image=$bitmap;$p.Meta=$data;$p.ThumbnailKey=$p.ActiveKey
                    Update-PrintSummary
                }else{
                    if($p.ActiveKey -eq $p.QuietPoseKey -and $p.Pose){
                        $redraw=$false
                        foreach($key in @('left_pt','top_pt','width_pt','height_pt','rotation','page_width_pt','page_height_pt')){
                            if([math]::Abs($p.Pose.$key-$data.$key) -gt 0.0001){$redraw=$true;break}
                        }
                    }
                    $p.Pose=$data;$p.RenderCrop=@($p.Desired.Crop);$p.RenderFlip=[bool]$p.Desired.Flip
                    $p.PoseKey=$p.ActiveKey;$p.Pending=$false
                    if($p.LegacyFeedPosition){Convert-LegacyPreviewPosition $data}
                    Update-PreviewNumbers
                }
                if($redraw){$ui.PreviewCanvas.Invalidate()}
            }
        }catch{
            # Retry only on another setting/file change or the refresh button.
            if($p.ActiveKind -eq 'Thumbnail'){
                $p.ThumbnailKey=$p.ActiveKey
            }else{
                $p.PoseKey=$p.ActiveKey;$p.Pending=$false
                if($p.ActiveKey -ne $p.PredictedPoseKey){$p.Pose=$null;Update-PreviewClipping}
                elseif($p.Pose){Update-PreviewNumbers}
                $ui.PreviewCanvas.Invalidate()
            }
            $ui.PreviewInfo.Text=(Get-VirageText 'Предпросмотр: ')+$_.Exception.Message
        }finally{
            $p.Process.Dispose();$p.Process=$null
            if($p.ActivePath -and (Test-Path -LiteralPath $p.ActivePath)){Remove-Item -LiteralPath $p.ActivePath -Force}
            $p.ActivePath=''
        }
    }
    if($state.Busy -or $p.Simulated -or -not $p.DesiredSource -or -not $state.Capabilities -or -not $state.Capabilities.PreviewSupported -or [datetime]::UtcNow -lt $p.Due){return}
    $kind=$(if($p.ThumbnailKey -ne $p.DesiredThumbnail){'Thumbnail'}elseif($p.PoseKey -ne $p.DesiredPose){'Layout'}else{''})
    if(-not $kind){
        if($p.Pending){$p.Pending=$false;Update-PreviewNumbers;$ui.PreviewCanvas.Invalidate()}
        return
    }
    try{
        [void][IO.Directory]::CreateDirectory($p.Work);$p.Sequence++
        $target=$(if($kind -eq 'Thumbnail'){Join-Path $p.Work ('thumb-'+$p.Sequence+'.bmp')}else{''})
        $arguments=New-ViragePreviewArguments $p.Desired $state.Capabilities $kind $target
        $p.Process=New-VirageProcess (Join-Path $runtime 'virage-print.exe') $arguments $runtime
        $p.OutTask=$p.Process.StandardOutput.ReadToEndAsync();$p.ErrTask=$p.Process.StandardError.ReadToEndAsync()
        $p.ActiveKind=$kind;$p.ActiveKey=$(if($kind -eq 'Thumbnail'){$p.DesiredThumbnail}else{$p.DesiredPose});$p.ActivePath=$target;$p.Started=[datetime]::UtcNow
    }catch{
        if($kind -eq 'Thumbnail'){
            $p.ThumbnailKey=$p.DesiredThumbnail
        }else{
            $p.PoseKey=$p.DesiredPose;$p.Pending=$false
            if($p.Pose){Update-PreviewNumbers}
            $ui.PreviewCanvas.Invalidate()
        }
        $ui.PreviewInfo.Text=(Get-VirageText 'Предпросмотр: ')+$_.Exception.Message
    }
}
<#
.SYNOPSIS
Returns the cached thumbnail transformed for the current image rotation and mirroring.

.DESCRIPTION
Reuses the oriented bitmap when the cached transform still matches the current rotation and
mirror settings.

.INPUTS
None.

.OUTPUTS
System.Drawing.Bitmap. Cached thumbnail transformed for the current view, if available.
#>
function Get-OrientedThumbnail {
    $p=$state.Preview
    if(-not $p.Image){return $null}
    $useDetail=$null -ne $state.Pdf.Detail -and $p.PageViewScale -gt 1
    $source=if($useDetail){$state.Pdf.Detail}else{$p.Image}
    $angle=$(if($p.Pose){[int]$p.Pose.rotation}else{0})
    $viewMirror=$p.RenderFlip -and $state.Capabilities.MirrorAxisSupported
    $cropKey=(@($p.RenderCrop) -join ',')+'|'+[bool]$p.RenderFlip+'|'+[bool]$p.ViewTurned+'|'+$useDetail
    if(-not $p.Oriented -or $p.Angle -ne $angle -or $p.OrientedCrop -ne $cropKey){
        if($p.Oriented){$p.Oriented.Dispose()}
        if(@($p.RenderCrop).Count -eq 4 -and $p.Meta){
            $x=[int][math]::Floor($p.RenderCrop[0]*$source.Width/$p.Meta.source_width)
            $y=[int][math]::Floor($p.RenderCrop[1]*$source.Height/$p.Meta.source_height)
            $right=[int][math]::Ceiling(($p.RenderCrop[0]+$p.RenderCrop[2])*$source.Width/$p.Meta.source_width)
            $bottom=[int][math]::Ceiling(($p.RenderCrop[1]+$p.RenderCrop[3])*$source.Height/$p.Meta.source_height)
            $region=New-Object Drawing.Rectangle($x,$y,([math]::Max(1,$right-$x)),([math]::Max(1,$bottom-$y)))
            $p.Oriented=$source.Clone($region,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
        }else{$p.Oriented=New-Object Drawing.Bitmap($source)}
        $p.Angle=$angle;$p.OrientedCrop=$cropKey
        if($p.RenderFlip -and -not $viewMirror){$p.Oriented.RotateFlip([Drawing.RotateFlipType]::RotateNoneFlipX)}
        switch($angle){
            90{$p.Oriented.RotateFlip([Drawing.RotateFlipType]::Rotate270FlipNone)}
            180{$p.Oriented.RotateFlip([Drawing.RotateFlipType]::Rotate180FlipNone)}
            270{$p.Oriented.RotateFlip([Drawing.RotateFlipType]::Rotate90FlipNone)}
        }
        if($viewMirror){
            $flipped=if($p.ViewTurned){[Drawing.RotateFlipType]::RotateNoneFlipY}else{[Drawing.RotateFlipType]::RotateNoneFlipX}
            $p.Oriented.RotateFlip($flipped)
        }
    }
    return $p.Oriented
}
<#
.SYNOPSIS
Determines whether the paper view needs a quarter turn for the selected orientation.

.DESCRIPTION
Compares the requested page view with the available page geometry.

.PARAMETER Width
Paper width in native orientation, in points. Zero requests the default geometry.

.PARAMETER Height
Paper height in native orientation, in points. Zero requests the default geometry.

.INPUTS
None.

.OUTPUTS
System.Boolean. Whether the paper view needs a quarter turn.
#>
function Get-PreviewPageTurn([double]$Width=0,[double]$Height=0) {
    if($Width -le 0 -or $Height -le 0){
        $id=Get-Choice $ui.Page
        if($id -eq 'Custom'){$Width=[double](Get-LengthMm $ui.WidthMm);$Height=[double](Get-LengthMm $ui.HeightMm)}
        elseif($papers.ContainsKey($id)){$Width=$papers[$id].Width;$Height=$papers[$id].Height}
        elseif($state.Preview.Pose){$Width=$state.Preview.Pose.page_width_pt;$Height=$state.Preview.Pose.page_height_pt}
    }
    if((Get-Choice $ui.Orientation) -eq 'landscape'){return $Width -lt $Height}
    return $Width -gt $Height
}
<#
.SYNOPSIS
Applies a change in paper orientation to the current preview placement.

.DESCRIPTION
Recalculates the display when portrait or landscape view changes.

.INPUTS
None.
#>
function Apply-LayoutOrientation {
    if(-not $state.Ready){return}
    $ui.Rotation.SelectedIndex=$(if(Get-PreviewPageTurn){2}else{1})
    Update-Summary
}
<#
.SYNOPSIS
Projects the print image pose into a rectangle on the displayed sheet.

.DESCRIPTION
Translates native point measurements into canvas pixels and swaps axes for a turned paper view.

.PARAMETER Pose
Native layout record containing page and image geometry.

.PARAMETER Page
Paper rectangle in canvas pixels.

.PARAMETER Zoom
Canvas pixels per point.

.PARAMETER Turned
Whether to project the paper as a quarter-turned view.

.INPUTS
None.

.OUTPUTS
System.Drawing.RectangleF. Image bounds in canvas pixels.
#>
function Get-PreviewImageRectangle($Pose,[Drawing.RectangleF]$Page,[double]$Zoom,[bool]$Turned) {
    if($Turned){
        return [Drawing.RectangleF]::new(
            ($Page.Left+($Pose.page_height_pt-$Pose.top_pt-$Pose.height_pt)*$Zoom),
            ($Page.Top+$Pose.left_pt*$Zoom),($Pose.height_pt*$Zoom),($Pose.width_pt*$Zoom))
    }
    return [Drawing.RectangleF]::new(
        ($Page.Left+$Pose.left_pt*$Zoom),($Page.Top+$Pose.top_pt*$Zoom),
        ($Pose.width_pt*$Zoom),($Pose.height_pt*$Zoom))
}
<#
.SYNOPSIS
Sets the range and thumb position of a sheet scrollbar.

.DESCRIPTION
Maps the sheet's visible offset to a positive scrollbar value. Allows a small margin past
each edge so the sheet outline and handles stay visible.

.PARAMETER Bar
Scrollbar whose Tag identifies the horizontal or vertical axis.

.PARAMETER Visible
Whether the enlarged sheet overflows on this axis.

.PARAMETER Span
Full length of the sheet on this axis, in screen pixels.

.PARAMETER Available
Drawable viewport length after accounting for the perpendicular scrollbar.

.INPUTS
None.
#>
function Set-PreviewPageScrollbar([Windows.Forms.ScrollBar]$Bar,[bool]$Visible,[double]$Span,[double]$Available) {
    $preview=$state.Preview
    $axis=$Bar.Tag
    $offsetKey='PageViewOffset'+$axis
    if($Bar.Visible -ne $Visible){$Bar.Visible=$Visible}
    if(-not $Visible){
        $preview[$offsetKey]=0.0
        return
    }
    $extent=[math]::Max(1,[int][math]::Floor($Available))
    $limit=($Span-$Available)/2.0
    $range=[int][math]::Ceiling(2*$limit)
    $preview['PageScrollStart'+$axis]=$limit
    $preview[$offsetKey]=[math]::Max(-$limit,[math]::Min($limit,$preview[$offsetKey]))
    $Bar.Maximum=$range+$extent-1
    $Bar.LargeChange=$extent
    $Bar.SmallChange=28
    $Bar.Value=[int]($limit-$preview[$offsetKey])
}

<#
.SYNOPSIS
Shows scrollbars for the axes that overflow in the enlarged sheet view.

.DESCRIPTION
Accounts for the space used by each visible scrollbar. The original host size still determines
the fit scale, so showing a scrollbar does not change the scale.

.PARAMETER Width
Drawable viewport width before scrollbars.

.PARAMETER Height
Drawable viewport height before scrollbars.

.PARAMETER PageWidth
Current sheet width in screen pixels.

.PARAMETER PageHeight
Current sheet height in screen pixels.

.INPUTS
None.

.OUTPUTS
System.Double[]. Drawable viewport width and height after reserving scrollbars.
#>
function Update-PreviewPageScrollbars([double]$Width,[double]$Height,[double]$PageWidth,[double]$PageHeight) {
    $showX=$false;$showY=$false
    $scrollWidth=[Windows.Forms.SystemInformation]::VerticalScrollBarWidth
    $scrollHeight=[Windows.Forms.SystemInformation]::HorizontalScrollBarHeight
    if($state.Preview.PageViewScale -gt 1){
        $showX=$PageWidth -gt $Width
        $showY=$PageHeight -gt ($Height-$(if($showX){$scrollHeight}else{0}))
        if($showY){$showX=$PageWidth -gt ($Width-$scrollWidth)}
    }
    $viewportWidth=$Width-$(if($showY){$scrollWidth}else{0})
    $viewportHeight=$Height-$(if($showX){$scrollHeight}else{0})
    Set-PreviewPageScrollbar $ui.PreviewScrollX $showX $PageWidth $viewportWidth
    Set-PreviewPageScrollbar $ui.PreviewScrollY $showY $PageHeight $viewportHeight
    return @($viewportWidth,$viewportHeight)
}

<#
.SYNOPSIS
Draws the sheet, image preview, rulers, and placement controls using the active theme.

.DESCRIPTION
Uses native page geometry when available and falls back to the selected paper size while
loading.

.PARAMETER Graphics
Drawing surface supplied by the WinForms paint event.

.PARAMETER Clip
Invalidated canvas region. An empty rectangle leaves the default clipping behaviour.

.INPUTS
None.
#>
function Paint-PrintPreview($Graphics,[Drawing.Rectangle]$Clip=[Drawing.Rectangle]::Empty) {
    $p=$state.Preview;$canvas=$ui.PreviewCanvas
    $hostSize=$ui.PreviewCanvasHost.ClientSize
    $pw=0.0;$ph=0.0
    if($p.Pose){$pw=[double]$p.Pose.page_width_pt;$ph=[double]$p.Pose.page_height_pt}
    elseif((Get-Choice $ui.Page) -eq 'Custom'){$pw=[double](Get-LengthMm $ui.WidthMm)*72/25.4;$ph=[double](Get-LengthMm $ui.HeightMm)*72/25.4}
    elseif($papers.ContainsKey((Get-Choice $ui.Page))){$paper=$papers[(Get-Choice $ui.Page)];$pw=$paper.Width;$ph=$paper.Height}
    if($pw -le 0 -or $ph -le 0 -or $canvas.ClientSize.Width -lt 50 -or $canvas.ClientSize.Height -lt 50){return}
    $landscape=Get-PreviewPageTurn $pw $ph
    $vw=$(if($landscape){$ph}else{$pw});$vh=$(if($landscape){$pw}else{$ph})
    $leftGutter=[math]::Max(58,3.0*$font.Height)
    $topGutter=[math]::Max(36,$font.Height+17)
    $availableWidth=$hostSize.Width-$leftGutter-19
    $availableHeight=$hostSize.Height-$topGutter-14
    if($availableWidth -le 0 -or $availableHeight -le 0){return}
    $fitWidth=$availableWidth/$vw;$fitHeight=$availableHeight/$vh
    $fitZoom=[math]::Min($fitWidth,$fitHeight)
    # The fit view of a panorama is narrow. Let the other axis reach the viewport too.
    $p.PageViewMaxScale=[math]::Max(6.0,1.25*[math]::Max($fitWidth,$fitHeight)/$fitZoom)
    $zoom=$fitZoom*$p.PageViewScale
    $pageWidth=$vw*$zoom;$pageHeight=$vh*$zoom
    $viewportWidth,$viewportHeight=Update-PreviewPageScrollbars $availableWidth $availableHeight $pageWidth $pageHeight
    $centerX=$leftGutter+$viewportWidth/2;$centerY=$topGutter+$viewportHeight/2
    $p.PageViewCenter=[Drawing.PointF]::new($centerX,$centerY)
    $left=$centerX-$pageWidth/2+$p.PageViewOffsetX
    $top=$centerY-$pageHeight/2+$p.PageViewOffsetY
    $page=[Drawing.RectangleF]::new($left,$top,$pageWidth,$pageHeight)
    $viewChanged=-not $p.PageRect -or -not $p.PageRect.Equals($page)
    $p.PageRect=$page
    if($Clip.IsEmpty -or -not $p.PageRect.Contains([Drawing.RectangleF]$Clip)){
        Draw-PreviewRulers $Graphics $p.PageRect $vw $vh $zoom
    }
    $p.Zoom=$zoom;$p.ViewTurned=$landscape;$p.ImageRect=$null
    if($viewChanged){Update-PreviewPointerStatus}
    if($p.Pose){$p.ImageRect=Get-PreviewImageRectangle $p.Pose $p.PageRect $zoom $landscape}
    $saved=$Graphics.Save()
    $matrix=$(if($landscape){New-Object Drawing.Drawing2D.Matrix(0,1,-1,0,([single]($left+$ph*$zoom)),([single]$top))}else{New-Object Drawing.Drawing2D.Matrix(1,0,0,1,([single]$left),([single]$top))})
    try{
        $Graphics.MultiplyTransform($matrix)
        $physical=New-Object Drawing.RectangleF(0,0,([single]($pw*$zoom)),([single]($ph*$zoom)))
        Draw-PhysicalPrintPreview $Graphics $physical $zoom
        # The physical leading edge is at y=0 in both views.
        $middle=[single]($physical.Width/2)
        $triangle=[Drawing.PointF[]]@((New-Object Drawing.PointF(($middle-7),-11)),(New-Object Drawing.PointF(($middle+7),-11)),(New-Object Drawing.PointF($middle,-1)))
        $Graphics.FillPolygon([Drawing.Brushes]::DarkOrange,$triangle)
        $tip=[Drawing.PointF[]]@($triangle[2]);$matrix.TransformPoints($tip)
        $p.FeedMarkerTip=$tip[0]
        $basePoint=[Drawing.PointF[]]@([Drawing.PointF]::new($middle,$triangle[0].Y));$matrix.TransformPoints($basePoint)
        $p.FeedMarkerBase=$basePoint[0]
    }finally{$Graphics.Restore($saved);$matrix.Dispose()}
    if($p.Image -and $p.Pose){foreach($handle in @(Get-PreviewHandles)){
        $r=$handle.Rect;$brush=$(if($handle.Kind -eq 'Crop'){[Drawing.Brushes]::White}else{[Drawing.Brushes]::DarkOrange})
        $Graphics.FillRectangle($brush,$r);$Graphics.DrawRectangle([Drawing.Pens]::Black,$r.X,$r.Y,$r.Width,$r.Height)
    }}
}
<#
.SYNOPSIS
Chooses a readable ruler interval at or above the requested minimum spacing.

.DESCRIPTION
Rounds up to the nearest 1, 2, or 5 times a power of ten for readable labels.

.PARAMETER Minimum
Positive minimum spacing between major ticks, in the current display unit.

.INPUTS
None.

.OUTPUTS
System.Double. Major tick spacing in the display unit.
#>
function Get-PreviewRulerStep([double]$Minimum) {
    $power=[math]::Pow(10,[math]::Floor([math]::Log10($Minimum)))
    foreach($multiple in @(1,2,5,10)){
        $step=$multiple*$power
        if($step -ge $Minimum){return $step}
    }
}
<#
.SYNOPSIS
Draws the preview ruler ticks and labels in the selected length unit.

.DESCRIPTION
Converts paper points to the selected display unit and derives intervals from the available
pixel space.

.PARAMETER Graphics
Preview canvas drawing surface.

.PARAMETER Page
Displayed paper rectangle in canvas pixels.

.PARAMETER Width
Displayed horizontal paper dimension in points.

.PARAMETER Height
Displayed vertical paper dimension in points.

.PARAMETER Zoom
Canvas pixels per paper point.

.INPUTS
None.
#>
function Draw-PreviewRulers($Graphics,[Drawing.RectangleF]$Page,[double]$Width,[double]$Height,[double]$Zoom) {
    $pointsPerUnit=72.0*(Get-LengthFactor)/25.4
    $pixelsPerUnit=$Zoom*$pointsPerUnit
    $color=Get-VirageThemeColor 'Muted'
    $pen=[Drawing.Pen]::new($color)
    $brush=[Drawing.SolidBrush]::new($color)
    $labelFont=[Drawing.Font]::new($font.FontFamily,8)
    try{
        $top=[single]($Page.Top-13);$left=[single]($Page.Left-13)
        $Graphics.DrawLine($pen,$Page.Left,$top,$Page.Right,$top)
        $Graphics.DrawLine($pen,$left,$Page.Top,$left,$Page.Bottom)
        $unit=Get-LengthSymbol
        $unitSize=$Graphics.MeasureString($unit,$labelFont)
        $Graphics.DrawString($unit,$labelFont,$brush,[single]($left-$unitSize.Width-2),[single]($top-$unitSize.Height))
        foreach($horizontal in @($true,$false)){
            $length=if($horizontal){$Width}else{$Height}
            $minimumPixels=if($horizontal){[math]::Max(58,4.0*$labelFont.Height)}else{[math]::Max(30,2.0*$labelFont.Height)}
            $major=Get-PreviewRulerStep ($minimumPixels/$pixelsPerUnit)
            $minor=$major/5
            $count=[int][math]::Floor($length/($minor*$pointsPerUnit)+1e-8)
            $minorPixels=$minor*$pixelsPerUnit
            $visible=$Graphics.VisibleClipBounds
            $labelPadding=[math]::Max(64,6*$labelFont.Height)
            $origin,$clipStart,$clipEnd=if($horizontal){@($Page.Left,$visible.Left,$visible.Right)}else{@($Page.Top,$visible.Top,$visible.Bottom)}
            $first=[math]::Max(0,[math]::Ceiling(($clipStart-$origin-$labelPadding)/$minorPixels))
            $last=[math]::Min($count,[math]::Floor(($clipEnd-$origin+$labelPadding)/$minorPixels))
            for($i=$first;$i -le $last;$i++){
                $offset=$i*$minorPixels
                $isMajor=$i%5 -eq 0
                $tick=if($isMajor){6}else{3}
                if($horizontal){
                    $x=[single]($Page.Left+$offset)
                    $Graphics.DrawLine($pen,$x,$top,$x,[single]($top-$tick))
                }else{
                    $y=[single]($Page.Top+$offset)
                    $Graphics.DrawLine($pen,$left,$y,[single]($left-$tick),$y)
                }
                if($isMajor){
                    $label=($i*$minor).ToString('0.####')
                    $extent=$Graphics.MeasureString($label,$labelFont)
                    if($horizontal){
                        $Graphics.DrawString($label,$labelFont,$brush,[single]($x-$extent.Width/2),[single]($top-$tick-$extent.Height))
                    }else{
                        $Graphics.DrawString($label,$labelFont,$brush,[single]($left-$tick-$extent.Width),[single]($y-$extent.Height/2))
                    }
                }
            }
        }
    }finally{$labelFont.Dispose();$brush.Dispose();$pen.Dispose()}
}
<#
.SYNOPSIS
Renders the preview using the physical page and image geometry.

.DESCRIPTION
Draws the source image at the physical position represented by native layout data.

.PARAMETER Graphics
Preview canvas drawing surface.

.PARAMETER rect
Displayed page bounds in canvas pixels.

.PARAMETER zoom
Canvas pixels per paper point.

.INPUTS
None.
#>
function Draw-PhysicalPrintPreview($Graphics,$rect,$zoom) {
    $p=$state.Preview;$canvas=$ui.PreviewCanvas
    $Graphics.FillRectangle([Drawing.Brushes]::White,$rect);$Graphics.DrawRectangle([Drawing.Pens]::Gray,$rect.X,$rect.Y,$rect.Width,$rect.Height)
    if(-not $p.Image){
        $message=$(if($p.Pose){(Get-VirageText 'Загрузка изображения…')}else{$ui.PreviewInfo.Text})
        $format=New-Object Drawing.StringFormat
        $format.Alignment='Center';$format.LineAlignment='Center'
        $textRect=New-Object Drawing.RectangleF(([single]($rect.X+12)),([single]($rect.Y+12)),([single]([math]::Max(1,$rect.Width-24))),([single]([math]::Max(1,$rect.Height-24))))
        try{$Graphics.DrawString($message,$font,[Drawing.Brushes]::DimGray,$textRect,$format)}finally{$format.Dispose()}
    }
    if($p.Pose){
        $b=$p.Pose.bounds
        $bounds=New-Object Drawing.RectangleF(([single]($rect.X+$b[0]*$zoom)),([single]($rect.Y+$b[1]*$zoom)),([single](($b[2]-$b[0])*$zoom)),([single](($b[3]-$b[1])*$zoom)))
        $imageRect=New-Object Drawing.RectangleF(([single]($rect.X+$p.Pose.left_pt*$zoom)),([single]($rect.Y+$p.Pose.top_pt*$zoom)),([single]($p.Pose.width_pt*$zoom)),([single]($p.Pose.height_pt*$zoom)))
        $bitmap=Get-OrientedThumbnail
        $printable=[Drawing.RectangleF]::Intersect($rect,$bounds)
        $saved=$Graphics.Save()
        try{
            $Graphics.InterpolationMode=if($p.Drag -and $p.Drag.Kind -eq 'Move'){'NearestNeighbor'}else{'HighQualityBicubic'}
            if($bitmap){
                if($state.Pdf.Detail -and $p.PageViewScale -gt 1 -and $p.Desired.Negative){
                    $matrix=[Drawing.Imaging.ColorMatrix]::new()
                    $matrix.Matrix00=$matrix.Matrix11=$matrix.Matrix22=-1
                    $matrix.Matrix40=$matrix.Matrix41=$matrix.Matrix42=1
                    $attributes=[Drawing.Imaging.ImageAttributes]::new()
                    try{
                        $attributes.SetColorMatrix($matrix)
                        $destination=[Drawing.PointF[]]@(
                            [Drawing.PointF]::new($imageRect.Left,$imageRect.Top)
                            [Drawing.PointF]::new($imageRect.Right,$imageRect.Top)
                            [Drawing.PointF]::new($imageRect.Left,$imageRect.Bottom)
                        )
                        $source=[Drawing.RectangleF]::new(0,0,$bitmap.Width,$bitmap.Height)
                        $Graphics.DrawImage($bitmap,$destination,$source,[Drawing.GraphicsUnit]::Pixel,$attributes)
                    }finally{$attributes.Dispose()}
                }else{$Graphics.DrawImage($bitmap,$imageRect)}
                if(-not $printable.Contains($imageRect)){
                    $shade=New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(115,38,26,18))
                    $clipped=$Graphics.Save()
                    try{
                        $Graphics.SetClip($printable,[Drawing.Drawing2D.CombineMode]::Exclude)
                        $Graphics.FillRectangle($shade,$imageRect)
                    }finally{$Graphics.Restore($clipped);$shade.Dispose()}
                }
            }
            $Graphics.DrawRectangle([Drawing.Pens]::Gray,$rect.X,$rect.Y,$rect.Width,$rect.Height)
            $pen=New-Object Drawing.Pen([Drawing.Color]::DarkGray,1);$pen.DashStyle='Dash'
            try{$Graphics.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width,$bounds.Height)}finally{$pen.Dispose()}
            $Graphics.DrawRectangle([Drawing.Pens]::SteelBlue,$imageRect.X,$imageRect.Y,$imageRect.Width,$imageRect.Height)
        }finally{$Graphics.Restore($saved)}
    }elseif($p.Image){
        $bitmap=Get-OrientedThumbnail
        $scale=[math]::Min(($rect.Width-20)/$bitmap.Width,($rect.Height-20)/$bitmap.Height)
        $Graphics.DrawImage($bitmap,([single]($rect.X+($rect.Width-$bitmap.Width*$scale)/2)),([single]($rect.Y+($rect.Height-$bitmap.Height*$scale)/2)),([single]($bitmap.Width*$scale)),([single]($bitmap.Height*$scale)))
    }
}
<#
.SYNOPSIS
Returns the image width used for fitting the current pose.

.DESCRIPTION
Computes the reference width for the layout scale percentage from the printable bounds and
aspect ratio.

.PARAMETER Pose
Native layout record used to determine the printable bounds and image ratio.

.INPUTS
None.

.OUTPUTS
System.Double. Fitted image width in points.
#>
function Get-PreviewFitWidth($Pose) {
    $sw=$(if($Pose.rotation % 180 -ne 0){[double]$Pose.source_height}else{[double]$Pose.source_width})
    $sh=$(if($Pose.rotation % 180 -ne 0){[double]$Pose.source_width}else{[double]$Pose.source_height})
    $b=$Pose.bounds;return $sw*[math]::Min(($b[2]-$b[0])/$sw,($b[3]-$b[1])/$sh)
}
<#
.SYNOPSIS
Converts coordinates between the on-screen sheet and native feed orientation.

.DESCRIPTION
Applies the quarter-turn transform when supported and needed. Otherwise returns the two
coordinates unchanged.

.PARAMETER Pose
Native layout record with paper dimensions.

.PARAMETER X
Horizontal position in points in the source coordinate system.

.PARAMETER Y
Vertical position in points in the source coordinate system.

.PARAMETER Height
Image height along the native feed axis, in points.

.PARAMETER FromView
Converts preview coordinates back to feed coordinates. The default converts feed coordinates to
the view.

.INPUTS
None.

.OUTPUTS
System.Double. Two values, horizontal and vertical, in points.
#>
function Convert-ViragePreviewPosition($Pose,[double]$X,[double]$Y,[double]$Height,[switch]$FromView) {
    if($state.Capabilities.ViewCoordinatesSupported -and (Get-PreviewPageTurn $Pose.page_width_pt $Pose.page_height_pt)){
        if($FromView){return @($Y,($Pose.page_height_pt-$X-$Height))}
        return @(($Pose.page_height_pt-$Y-$Height),$X)
    }
    return @($X,$Y)
}

<#
.SYNOPSIS
Converts saved placement coordinates from the previous coordinate convention.

.DESCRIPTION
Rewrites the position controls in the current coordinate convention while suppressing recursive
editor updates.

.PARAMETER Pose
Native layout produced from the previously saved feed coordinates.

.INPUTS
None.
#>
function Convert-LegacyPreviewPosition($Pose) {
    $p=$state.Preview
    $position=Convert-ViragePreviewPosition $Pose $Pose.left_pt $Pose.top_pt $Pose.height_pt
    $p.Sync=$true
    try{
        Set-LengthMm $ui.LeftMm ([decimal]([math]::Round($position[0]*25.4/72,8)))
        Set-LengthMm $ui.TopMm ([decimal]([math]::Round($position[1]*25.4/72,8)))
        $p.LegacyFeedPosition=$false
    }finally{$p.Sync=$false}
}

<#
.SYNOPSIS
Updates the location or clipping indicator above the canvas.

.DESCRIPTION
Shows the X and Y coordinates in the current layout unit unless the printable edges clip the image.

.INPUTS
None.
#>
function Update-PreviewClipping {
    $preview=$state.Preview
    $pose=$preview.Pose
    $preview.Clipped=$false
    if(-not $pose){
        $toolTip.SetToolTip($ui.PreviewClipInfo,'')
        $ui.PreviewClipInfo.Text=''
        $ui.PreviewClipInfo.Visible=$false
        return
    }
    $left=[math]::Min($pose.width_pt,[math]::Max(0.0,[math]::Max(0.0,$pose.bounds[0])-$pose.left_pt))
    $top=[math]::Min($pose.height_pt,[math]::Max(0.0,[math]::Max(0.0,$pose.bounds[1])-$pose.top_pt))
    $right=[math]::Min($pose.width_pt,[math]::Max(0.0,$pose.left_pt+$pose.width_pt-[math]::Min($pose.page_width_pt,$pose.bounds[2])))
    $bottom=[math]::Min($pose.height_pt,[math]::Max(0.0,$pose.top_pt+$pose.height_pt-[math]::Min($pose.page_height_pt,$pose.bounds[3])))
    if(Get-PreviewPageTurn $pose.page_width_pt $pose.page_height_pt){
        $left,$top,$right,$bottom=$top,$right,$bottom,$left
    }
    $edges=@($left,$top,$right,$bottom);$arrows=@('←','↑','→','↓')
    $format=if($state.LengthUnit -eq 'in'){'0.####'}else{'0.##'}
    $factor=25.4/(72*(Get-LengthFactor))
    $minimum=if($state.LengthUnit -eq 'in'){0.00005}else{0.005}
    $parts=for($i=0;$i -lt $edges.Count;$i++){
        if($edges[$i]*$factor -ge $minimum){
            '{0} {1} {2}' -f $arrows[$i],($edges[$i]*$factor).ToString($format),(Get-LengthSymbol)
        }
    }
    $preview.Clipped=[bool]$parts
    if($preview.Clipped){
        $message=(Get-VirageText 'Обрезается при печати')+'  '+($parts -join '  ·  ')
        if($ui.PreviewClipInfo.Text -cne $message){
            $ui.PreviewClipInfo.AutoEllipsis=$true
            $ui.PreviewClipInfo.Text=$message
            $toolTip.SetToolTip($ui.PreviewClipInfo,$message)
        }
        $ui.PreviewClipInfo.ForeColor=Get-VirageThemeColor 'Warning'
    }else{
        if($toolTip.GetToolTip($ui.PreviewClipInfo)){$toolTip.SetToolTip($ui.PreviewClipInfo,'')}
        $ui.PreviewClipInfo.ForeColor=Get-VirageThemeColor 'Muted'
        Update-PreviewPointerStatus
        return
    }
    $ui.PreviewClipInfo.Visible=$true
}

<#
.SYNOPSIS
Shows the pointer position on the sheet when no clipping warning is active.

.DESCRIPTION
Converts the pointer's canvas coordinates to the current layout unit, measured from
the upper-left corner of the sheet as displayed.

.INPUTS
None.
#>
function Update-PreviewPointerStatus {
    $preview=$state.Preview
    if($preview.Clipped){return}
    $pointer=$preview.Pointer;$page=$preview.PageRect
    if($preview.Pose -and $null -ne $pointer -and $page -and $ui.PreviewCanvas.ClientRectangle.Contains($pointer)){
        $factor=25.4/(72*$preview.Zoom*(Get-LengthFactor))
        $x=(($pointer.X-$page.X)*$factor).ToString('0.00')
        $y=(($pointer.Y-$page.Y)*$factor).ToString('0.00')
        $ui.PreviewClipInfo.SetCoordinates($ui.PreviewTopCaption.Text,$y,$ui.PreviewLeftCaption.Text,$x,(Get-LengthSymbol))
        if(-not $ui.PreviewClipInfo.Visible){$ui.PreviewClipInfo.Visible=$true}
    }else{
        $ui.PreviewClipInfo.Text=''
        $ui.PreviewClipInfo.Visible=$false
    }
}

<#
.SYNOPSIS
Synchronizes the X and Y numeric controls with the current placement.

.DESCRIPTION
Copies current image position into the coordinate controls in the selected display unit.

.INPUTS
None.
#>
function Update-PreviewPositionNumbers {
    $pose=$state.Preview.Pose
    $position=Convert-ViragePreviewPosition $pose $pose.left_pt $pose.top_pt $pose.height_pt
    Set-LengthMm $ui.PreviewLeft ([decimal]([math]::Round($position[0]*25.4/72,8)))
    Set-LengthMm $ui.PreviewTop ([decimal]([math]::Round($position[1]*25.4/72,8)))
    Update-PreviewClipping
}
<#
.SYNOPSIS
Refreshes numeric position and size fields from the current preview geometry.

.DESCRIPTION
Updates displayed size and position after a placement, crop, or native layout change.

.INPUTS
None.
#>
function Update-PreviewNumbers {
    $p=$state.Preview;if(-not $p.Pose){return}
    foreach($control in $ui.PreviewPlacementControls){$control.Enabled=-not $state.Busy}
    $canFill=-not $state.Busy -and $state.Capabilities.ClippingSupported
    $ui.PreviewFill.Enabled=$canFill
    $ui.PreviewFillPage.Enabled=-not $state.Busy -and $state.Capabilities.StretchPageSupported
    $shortSide=[math]::Min($p.Pose.source_width,$p.Pose.source_height)
    $longSide=[math]::Max($p.Pose.source_width,$p.Pose.source_height)
    $ui.PreviewPanorama.Enabled=-not $state.Busy -and -not $p.Pending -and
        $state.Capabilities.Pages -contains 'Custom' -and $shortSide -gt 0 -and $longSide -ge 3*$shortSide
    $p.Sync=$true
    try{
        Update-PreviewPositionNumbers
        $width=$p.Pose.width_pt;$height=$p.Pose.height_pt
        if(Get-PreviewPageTurn $p.Pose.page_width_pt $p.Pose.page_height_pt){$width,$height=$height,$width}
        Set-LengthMm $ui.PreviewWidth ([decimal]($width*25.4/72))
        Set-LengthMm $ui.PreviewHeight ([decimal]($height*25.4/72))
        foreach($control in @($ui.PreviewWidth,$ui.PreviewHeight)){
            $control.Width=if($control.Value -ge 1000){
                [math]::Max(57,[Windows.Forms.TextRenderer]::MeasureText($control.Value.ToString('F2'),$control.Font).Width+18)
            }else{57}
        }
        $fitWidth=Get-PreviewFitWidth $p.Pose
        $pct=$p.Pose.width_pt/$fitWidth*100
        $maxPercent=100.0
        if($state.Capabilities.ClippingSupported){
            $sourceWidth=if($p.Pose.rotation % 180 -ne 0){$p.Pose.source_height}else{$p.Pose.source_width}
            $maxPercent=[math]::Max($maxPercent,$sourceWidth*7200.0/([double]$ui.Dpi.Minimum*(Get-ViragePdfPreviewScale)*$fitWidth))
        }
        $ui.PreviewScale.Maximum=[decimal]([math]::Ceiling([math]::Max($maxPercent,$pct)))
        $ui.PreviewScale.Value=[decimal]([math]::Max(0.1,$pct))
        $ui.PreviewInfo.Text=Get-VirageText 'Щёлкните по изображению и двигайте его стрелками  ← ↑ → ↓  0,1 мм · Shift  1 мм'
    }finally{$p.Sync=$false}
}
<#
.SYNOPSIS
Applies the requested image origin and width to the print settings.

.DESCRIPTION
Keeps the native pose and the displayed position fields synchronized and derives image resolution from the requested width.

.PARAMETER X
Image origin along the native paper width axis, in points.

.PARAMETER Y
Image origin along the native paper feed axis, in points.

.PARAMETER Width
Requested image width in points.

.PARAMETER AllowPending
Allows an edit while a native preview response is still pending.

.INPUTS
None.
#>
function Set-PreviewPlacement([double]$X,[double]$Y,[double]$Width,[switch]$AllowPending) {
    $p=$state.Preview;if(-not $p.Pose -or ($p.Pending -and -not $AllowPending) -or $state.Busy){return}
    $pose=$p.Pose;$b=$pose.bounds
    $sw=$(if($pose.rotation % 180 -ne 0){[double]$pose.source_height}else{[double]$pose.source_width})
    $sh=$(if($pose.rotation % 180 -ne 0){[double]$pose.source_width}else{[double]$pose.source_height})
    $ppiScale=Get-ViragePdfPreviewScale
    $dpi=[math]::Ceiling(($sw*72/($Width*$ppiScale))*1e8)/1e8
    $dpi=[math]::Max([double]$ui.Dpi.Minimum,[math]::Min([double]$ui.Dpi.Maximum,$dpi))
    $w=$sw*72/($dpi*$ppiScale);$h=$sh*72/($dpi*$ppiScale)
    $x=$X;$y=$Y
    if(-not $state.Capabilities.ClippingSupported){
        $x=[math]::Max([double]$b[0],[math]::Min($X,[double]$b[2]-$w))
        $y=[math]::Max([double]$b[1],[math]::Min($Y,[double]$b[3]-$h))
    }
    $p.Sync=$true
    try{
        $p.StretchPage=$false
        $ui.Fit.Checked=$false;$ui.Rotation.SelectedIndex=1+[int]($pose.rotation/90)
        $ui.Dpi.Value=[decimal]$dpi;$ui.Position.Checked=$true
        $position=Convert-ViragePreviewPosition $pose $x $y $h
        $p.LegacyFeedPosition=$false
        Set-LengthMm $ui.LeftMm ([decimal]([math]::Round($position[0]*25.4/72,8)))
        Set-LengthMm $ui.TopMm ([decimal]([math]::Round($position[1]*25.4/72,8)))
        $feed=Convert-ViragePreviewPosition $pose ([double](Get-LengthMm $ui.LeftMm)*72/25.4) ([double](Get-LengthMm $ui.TopMm)*72/25.4) $h -FromView
        $pose.left_pt=$feed[0]
        $pose.top_pt=$feed[1]
        $pose.width_pt=$w;$pose.height_pt=$h
    }finally{$p.Sync=$false}
    Update-PreviewNumbers;$ui.PreviewCanvas.Invalidate()
}
<#
.SYNOPSIS
Returns the active drag handle rectangles for the visible image.

.DESCRIPTION
Defines corner resize handles and side crop handles and maps the sides to the native paper
orientation.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. One handle record per active crop or resize
control.
#>
function Get-PreviewHandles {
    $p=$state.Preview;if(-not $p.ImageRect -or -not $p.Pose){return}
    $r=$p.ImageRect;$s=9.0
    $points=@(@('TL',$r.Left,$r.Top),@('TR',$r.Right,$r.Top),@('BR',$r.Right,$r.Bottom),@('BL',$r.Left,$r.Bottom),@('T',(($r.Left+$r.Right)/2),$r.Top),@('R',$r.Right,(($r.Top+$r.Bottom)/2)),@('B',(($r.Left+$r.Right)/2),$r.Bottom),@('L',$r.Left,(($r.Top+$r.Bottom)/2)))
    foreach($a in $points){
        $edge=$a[0]
        if($p.ViewTurned){$edge=@{TL='BL';TR='TL';BR='TR';BL='BR';T='L';R='T';B='R';L='B'}[$edge]}
        [pscustomobject]@{Kind=$(if($a[0].Length -eq 2){'Resize'}else{'Crop'});Edge=$edge;ScreenEdge=$a[0];Rect=[Drawing.RectangleF]::new(($a[1]-$s/2),($a[2]-$s/2),$s,$s)}
    }
}
<#
.SYNOPSIS
Finds the preview drag handle at the supplied pointer position.

.DESCRIPTION
Tests the pointer against the active handle rectangles and returns the first hit.

.PARAMETER Point
Pointer position in client pixels relative to the preview canvas.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Matched handle, if the pointer hit one.
#>
function Get-PreviewHandle($Point) {
    foreach($handle in @(Get-PreviewHandles)){if($handle.Rect.Contains($Point.X,$Point.Y)){return $handle}}
    return $null
}
<#
.SYNOPSIS
Resolves source mirroring against the current image rotation.

.DESCRIPTION
Determines the source transform needed to keep the visual mirror direction consistent with
rotation.

.PARAMETER Rotation
Current image rotation in degrees.

.INPUTS
None.

.OUTPUTS
System.String. Native mirror axis ID or an empty string.
#>
function Get-PreviewSourceMirror([int]$Rotation) {
    $p=$state.Preview
    if(-not $p.RenderFlip){return ''}
    if($state.Capabilities.MirrorAxisSupported -and ($p.ViewTurned -xor ($Rotation % 180 -ne 0))){return 'Y'}
    return 'X'
}
<#
.SYNOPSIS
Restores the full source image while preserving pixel scale and adjusting placement for the active transform.

.DESCRIPTION
Restores the uncropped source bounds and recalculates the placement from the crop offset and
transform.

.INPUTS
None.
#>
function Reset-PreviewCrop {
    $p=$state.Preview
    if($state.Busy -or $p.Pending -or @($p.Crop).Count -ne 4 -or -not $p.Pose -or -not $p.Meta){return}
    $pose=$p.Pose.PSObject.Copy();$crop=@($p.Crop)
    $ow=[double]$p.Meta.source_width;$oh=[double]$p.Meta.source_height
    # Keep the current pixel pitch, including any resize performed after cropping.
    $pitch=$pose.width_pt/$(if($pose.rotation % 180 -ne 0){$crop[3]}else{$crop[2]})
    $mirror=Get-PreviewSourceMirror $pose.rotation
    $offsetX=if($mirror -eq 'X'){$ow-$crop[0]-$crop[2]}else{$crop[0]}
    $offsetY=if($mirror -eq 'Y'){$oh-$crop[1]-$crop[3]}else{$crop[1]}
    switch([int]$pose.rotation){
        90{$offsetX,$offsetY=$offsetY,($ow-$offsetX-$crop[2])}
        180{$offsetX,$offsetY=($ow-$offsetX-$crop[2]),($oh-$offsetY-$crop[3])}
        270{$offsetX,$offsetY=($oh-$offsetY-$crop[3]),$offsetX}
    }
    $left=$pose.left_pt-$offsetX*$pitch;$top=$pose.top_pt-$offsetY*$pitch
    $width=$(if($pose.rotation % 180 -ne 0){$oh}else{$ow})*$pitch
    $pose.source_width=[int]$ow;$pose.source_height=[int]$oh
    if($pose.PSObject.Properties['crop_x']){$pose.crop_x=0;$pose.crop_y=0}
    $p.Sync=$true
    try{
        $p.Crop=@();$p.Pose=$pose;$p.RenderCrop=@()
        Set-PreviewPlacement $left $top $width
    }finally{$p.Sync=$false}
    Request-PreviewUpdate
    # If the uncropped photograph exceeds the sheet at this scale, retain its
    # honest preview and the native error; never silently fit or shrink it.
    $p.PredictedPoseKey=$p.DesiredPose
}
<#
.SYNOPSIS
Captures the pointer and geometry needed to move, size, or crop the preview.

.DESCRIPTION
Records the starting mouse and image geometry so subsequent moves are relative to the original
pose.

.PARAMETER Point
Mouse-down point in preview canvas client pixels.

.INPUTS
None.
#>
function Begin-PreviewDrag([Drawing.Point]$Point) {
    $p=$state.Preview
    if($state.Busy -or $p.Pending -or -not $p.Pose -or -not $p.ImageRect){return}
    $handle=Get-PreviewHandle $Point
    if(-not $handle -and -not $p.ImageRect.Contains($Point.X,$Point.Y)){return}
    $ow=[int]$p.Pose.source_width;$oh=[int]$p.Pose.source_height
    if($p.Meta){$ow=[int]$p.Meta.source_width;$oh=[int]$p.Meta.source_height}
    $crop=$(if(@($p.Crop).Count -eq 4){@($p.Crop)}else{@(0,0,$ow,$oh)})
    $p.Drag=@{Kind=$(if($handle){$handle.Kind}else{'Move'});Edge=$(if($handle){$handle.Edge}else{''});Point=$Point;Left=[double]$p.Pose.left_pt;Top=[double]$p.Pose.top_pt;Width=[double]$p.Pose.width_pt;Height=[double]$p.Pose.height_pt;Crop=$crop;OriginalWidth=$ow;OriginalHeight=$oh;Rotation=[int]$p.Pose.rotation}
    [void]$ui.PreviewCanvas.Focus()
    $ui.PreviewCanvas.Capture=$true
    if($p.Drag.Kind -eq 'Move'){$ui.PreviewCanvas.Cursor=[Windows.Forms.Cursors]::SizeAll}
}
<#
.SYNOPSIS
Updates the preview geometry for the active mouse drag using its captured starting state.

.DESCRIPTION
Uses the captured drag mode to update movement, corner sizing, or edge cropping without a
synchronous native query.

.PARAMETER Point
Current pointer position in preview canvas client pixels.

.INPUTS
None.
#>
function Move-PreviewDrag([Drawing.Point]$Point) {
    $p=$state.Preview
    if(-not $p.Drag){
        $h=Get-PreviewHandle $Point
        $cursor='Default'
        if(-not $state.Busy -and -not $p.Pending){
            if($h){$cursor=$(if($h.Kind -eq 'Resize'){if($h.ScreenEdge -in @('TL','BR')){'SizeNWSE'}else{'SizeNESW'}}elseif($h.ScreenEdge -in @('L','R')){'SizeWE'}else{'SizeNS'})}
        }
        $ui.PreviewCanvas.Cursor=$cursor
        return
    }
    $d=$p.Drag;$dx=($Point.X-$d.Point.X)/$p.Zoom;$dy=($Point.Y-$d.Point.Y)/$p.Zoom
    if($p.ViewTurned){$dx,$dy=$dy,(-$dx)}
    if($d.Kind -eq 'Move'){
        if(-not $p.Pose -or $p.Pending -or $state.Busy){return}
        $pose=$p.Pose
        $x=$d.Left+$dx;$y=$d.Top+$dy
        if($p.StretchPage){
            Set-PreviewPlacement $x $y $d.Width
            $d.Height=$pose.height_pt
            return
        }
        if(-not $state.Capabilities.ClippingSupported){
            $b=$pose.bounds
            $x=[math]::Max([double]$b[0],[math]::Min($x,[double]$b[2]-$d.Width))
            $y=[math]::Max([double]$b[1],[math]::Min($y,[double]$b[3]-$d.Height))
        }
        if($x -eq $pose.left_pt -and $y -eq $pose.top_pt){return}
        $pose.left_pt=$x;$pose.top_pt=$y
        $p.Sync=$true
        try{Update-PreviewPositionNumbers}finally{$p.Sync=$false}
        $next=Get-PreviewImageRectangle $pose $p.PageRect $p.Zoom $p.ViewTurned
        # Repaint the old and new image extents, including the drag handles.
        $dirty=[Drawing.RectangleF]::Union($p.ImageRect,$next)
        $dirty.Inflate(7,7)
        $ui.PreviewCanvas.Invalidate([Drawing.Rectangle]::FromLTRB(
            [int][math]::Floor($dirty.Left),[int][math]::Floor($dirty.Top),
            [int][math]::Ceiling($dirty.Right),[int][math]::Ceiling($dirty.Bottom)))
        return
    }
    if($d.Kind -eq 'Resize'){
        $sx=$(if($d.Edge.Contains('L')){-1}else{1});$sy=$(if($d.Edge.Contains('T')){-1}else{1})
        $ax=$d.Left+$(if($sx -lt 0){$d.Width}else{0});$ay=$d.Top+$(if($sy -lt 0){$d.Height}else{0})
        $sourceWidth=if($d.Rotation % 180 -ne 0){$p.Pose.source_height}else{$p.Pose.source_width}
        $maxScale=$sourceWidth*72.0/([double]$ui.Dpi.Minimum*(Get-ViragePdfPreviewScale)*$d.Width)
        if(-not $state.Capabilities.ClippingSupported){
            $b=$p.Pose.bounds
            $maxX=$(if($sx -lt 0){$ax-$b[0]}else{$b[2]-$ax})/$d.Width
            $maxY=$(if($sy -lt 0){$ay-$b[1]}else{$b[3]-$ay})/$d.Height
            $maxScale=[math]::Min($maxX,$maxY)
        }
        $f=1+($sx*$dx*$d.Width+$sy*$dy*$d.Height)/($d.Width*$d.Width+$d.Height*$d.Height)
        $f=[math]::Max(0.01,[math]::Min($maxScale,$f))
        Set-PreviewPlacement ($ax+$(if($sx -lt 0){-$d.Width*$f}else{0})) ($ay+$(if($sy -lt 0){-$d.Height*$f}else{0})) ($d.Width*$f)
        return
    }
    # Convert the displayed edge back to the orientation-corrected source window.
    $edge=$d.Edge
    $sourceEdge=switch([int]$d.Rotation){
        90{@{L='T';R='B';T='R';B='L'}[$edge]}
        180{@{L='R';R='L';T='B';B='T'}[$edge]}
        270{@{L='B';R='T';T='L';B='R'}[$edge]}
        default{$edge}
    }
    $mirror=Get-PreviewSourceMirror $d.Rotation
    if($mirror -eq 'X' -and $sourceEdge -in @('L','R')){$sourceEdge=@{L='R';R='L'}[$sourceEdge]}
    if($mirror -eq 'Y' -and $sourceEdge -in @('T','B')){$sourceEdge=@{T='B';B='T'}[$sourceEdge]}
    $pitch=$(if($d.Rotation % 180 -ne 0){$d.Crop[3]}else{$d.Crop[2]})/$d.Width
    $inward=switch($edge){L{$dx} R{-$dx} T{$dy} B{-$dy}}
    if(-not $state.Capabilities.ClippingSupported){
        $b=$p.Pose.bounds
        $inward=switch($edge){
            L{[math]::Max($b[0]-$d.Left,$inward)}
            R{[math]::Max($d.Left+$d.Width-$b[2],$inward)}
            T{[math]::Max($b[1]-$d.Top,$inward)}
            B{[math]::Max($d.Top+$d.Height-$b[3],$inward)}
        }
    }
    $n=[int][math]::Round($inward*$pitch)
    $x=[int]$d.Crop[0];$y=[int]$d.Crop[1];$w=[int]$d.Crop[2];$h=[int]$d.Crop[3]
    switch($sourceEdge){
        L{$n=[math]::Max(-$x,[math]::Min($w-1,$n));$x+=$n;$w-=$n}
        R{$n=[math]::Max($x+$w-$d.OriginalWidth,[math]::Min($w-1,$n));$w-=$n}
        T{$n=[math]::Max(-$y,[math]::Min($h-1,$n));$y+=$n;$h-=$n}
        B{$n=[math]::Max($y+$h-$d.OriginalHeight,[math]::Min($h-1,$n));$h-=$n}
    }
    $p.Crop=@($x,$y,$w,$h);$p.CropSource=$p.DesiredSource
    $p.Pose.source_width=$w;$p.Pose.source_height=$h
    $nw=$(if($d.Rotation % 180 -ne 0){$h}else{$w})/$pitch;$nh=$(if($d.Rotation % 180 -ne 0){$w}else{$h})/$pitch
    $left=$d.Left+$(if($edge -eq 'L'){$d.Width-$nw}else{0});$top=$d.Top+$(if($edge -eq 'T'){$d.Height-$nh}else{0})
    Set-PreviewPlacement $left $top $nw
    $p.RenderCrop=@($p.Crop);$ui.PreviewCanvas.Invalidate()
}

<#
.SYNOPSIS
Ends mouse capture and requests native confirmation of the finished placement.

.DESCRIPTION
Releases capture and lets the native preview refresh reconcile the provisional geometry.

.INPUTS
None.
#>
function End-PreviewDrag {
    $p=$state.Preview;if(-not $p.Drag){return}
    $drag=$p.Drag
    $p.Drag=$null;$ui.PreviewCanvas.Capture=$false;$ui.PreviewCanvas.Cursor='Default'
    if($drag.Kind -eq 'Move' -and $p.Pose -and ($p.Pose.left_pt -ne $drag.Left -or $p.Pose.top_pt -ne $drag.Top)){
        Set-PreviewPlacement $p.Pose.left_pt $p.Pose.top_pt $drag.Width
    }
    $ui.PreviewCanvas.Invalidate()
    Request-PreviewUpdate
}
<#
.SYNOPSIS
Applies an edited X or Y coordinate to the current preview placement.

.DESCRIPTION
Converts the entered physical coordinates into feed coordinates before committing the pose.

.INPUTS
None.
#>
function Move-PreviewFromNumbers {
    $p=$state.Preview;if($p.Sync -or -not $p.Pose){return}
    $position=Convert-ViragePreviewPosition $p.Pose ([double](Get-LengthMm $ui.PreviewLeft)*72/25.4) ([double](Get-LengthMm $ui.PreviewTop)*72/25.4) $p.Pose.height_pt -FromView
    Set-PreviewPlacement $position[0] $position[1] $p.Pose.width_pt
    Request-PreviewUpdate
}
<#
.SYNOPSIS
Handles movement and removal of the current selection by keyboard.

.DESCRIPTION
Arrow keys move the image. Delete clears the source path and preview through the
normal input change handler.

.PARAMETER KeyEvent
WinForms key event from the focused preview canvas.

.INPUTS
None.
#>
function Move-PreviewFromKey($KeyEvent) {
    $p=$state.Preview
    if($p.Drag -or $state.Busy -or $KeyEvent.Control -or $KeyEvent.Alt){return}
    if($KeyEvent.KeyCode -eq 'Delete'){
        $KeyEvent.SuppressKeyPress=$true
        $ui.Input.Clear()
        return
    }
    if(-not $p.Pose){return}
    if($p.Pending -and $p.DesiredPose -ne $p.PredictedPoseKey){return}
    $step=$(if($KeyEvent.Shift){1.0}else{0.1})*72/25.4
    $dx=0.0;$dy=0.0
    switch($KeyEvent.KeyCode){
        Left {$dx=-$step}
        Right {$dx=$step}
        Up {$dy=-$step}
        Down {$dy=$step}
        default {return}
    }
    $pose=$p.Pose
    if(Get-PreviewPageTurn $pose.page_width_pt $pose.page_height_pt){$dx,$dy=$dy,(-$dx)}
    $KeyEvent.SuppressKeyPress=$true
    Set-PreviewPlacement ($pose.left_pt+$dx) ($pose.top_pt+$dy) $pose.width_pt -AllowPending
    Request-PreviewUpdate -QuietPlacement
}

<#
.SYNOPSIS
Applies an edited physical dimension to the preview at the current aspect ratio.

.DESCRIPTION
Converts the edited display-unit value to points and adjusts the corresponding native
dimension.

.PARAMETER Control
Edited width or height NumericUpDown control.

.INPUTS
None.
#>
function Resize-PreviewFromLength($Control) {
    $p=$state.Preview
    if($p.Sync -or $p.Pending -or -not $p.Pose -or $state.Busy){return}
    $pose=$p.Pose
    $turned=Get-PreviewPageTurn $pose.page_width_pt $pose.page_height_pt
    $setsWidth=($Control -eq $ui.PreviewWidth) -xor $turned
    $length=[double](Get-LengthMm $Control)*72/25.4
    $width=if($setsWidth){$length}else{$length*$pose.width_pt/$pose.height_pt}
    $sourceWidth=if($pose.rotation % 180 -ne 0){$pose.source_height}else{$pose.source_width}
    $ppiScale=Get-ViragePdfPreviewScale
    $width=[math]::Max($sourceWidth*72.0/([double]$ui.Dpi.Maximum*$ppiScale),[math]::Min($width,$sourceWidth*72.0/([double]$ui.Dpi.Minimum*$ppiScale)))
    if(-not $state.Capabilities.ClippingSupported){$width=[math]::Min($width,(Get-PreviewFitWidth $pose))}
    $top=if($turned){$pose.top_pt+$pose.height_pt*(1-$width/$pose.width_pt)}else{$pose.top_pt}
    Set-PreviewPlacement $pose.left_pt $top $width
    Request-PreviewUpdate
}

<#
.SYNOPSIS
Applies wheel steps to the photo or the sheet view.

.DESCRIPTION
Scales the photo around its center. With Ctrl, scales the sheet view around the pointer
when it is on the sheet, or around the viewport center when it is on the surrounding canvas.

.PARAMETER Point
Pointer position in canvas client pixels.

.PARAMETER Delta
Signed wheel message delta.

.PARAMETER Sheet
Selects the sheet view when Ctrl is held.

.INPUTS
None.

.OUTPUTS
System.Boolean. True when the wheel action was handled.
#>
function Invoke-PreviewWheel([Drawing.Point]$Point,[int]$Delta,[bool]$Sheet) {
    $preview=$state.Preview
    if($Delta -eq 0 -or $preview.Drag){return $false}
    Reset-PreviewPhotoTip
    $steps=$Delta/[double][Windows.Forms.SystemInformation]::MouseWheelScrollDelta
    if($Sheet){
        if(-not $preview.PageRect){return $false}
        $old=$preview.PageViewScale
        $scale=[math]::Max(1.0,[math]::Min($preview.PageViewMaxScale,$old*[math]::Pow(1.25,$steps)))
        if($scale -ne $old){
            if($scale -eq 1.0){
                $preview.PageViewOffsetX=0.0;$preview.PageViewOffsetY=0.0
            }else{
                $ratio=$scale/$old
                $center=$preview.PageViewCenter
                $anchor=if($preview.PageRect.Contains($Point.X,$Point.Y)){$Point}else{$center}
                $preview.PageViewOffsetX=$preview.PageViewOffsetX*$ratio+($anchor.X-$center.X)*(1-$ratio)
                $preview.PageViewOffsetY=$preview.PageViewOffsetY*$ratio+($anchor.Y-$center.Y)*(1-$ratio)
            }
            $preview.PageViewScale=$scale
            if($state.Pdf.Preview){$state.Pdf.DetailDue=[datetime]::UtcNow.AddMilliseconds(200)}
            $preview.Pointer=$Point
            $ui.PreviewCanvas.Invalidate()
        }
        return $true
    }
    if($state.Busy -or $preview.Pending -or -not $preview.Image -or -not $preview.Pose -or
        -not $ui.PreviewScale.Enabled){return $false}
    $current=100.0*$preview.Pose.width_pt/(Get-PreviewFitWidth $preview.Pose)
    $target=[math]::Max([double]$ui.PreviewScale.Minimum,
        [math]::Min([double]$ui.PreviewScale.Maximum,$current*[math]::Pow(1.10,$steps)))
    if([math]::Abs($target-$current) -gt 0.000001){
        Resize-PreviewImage $target -QuietPlacement
    }
    return $true
}

<#
.SYNOPSIS
Recalculates the image placement from the selected scaling controls.

.DESCRIPTION
Uses the fit width as the scale reference and retains the current image centre when resizing.

.PARAMETER Percent
Requested photo size relative to the fit width. Defaults to the scale field.

.PARAMETER QuietPlacement
Updates the preview immediately while waiting for native confirmation of a wheel change.

.INPUTS
None.
#>
function Resize-PreviewImage([double]$Percent=$ui.PreviewScale.Value,[switch]$QuietPlacement) {
    $p=$state.Preview;if($p.Sync -or -not $p.Pose){return}
    $pose=$p.Pose;$width=(Get-PreviewFitWidth $pose)*$Percent/100
    $height=$width*$pose.height_pt/$pose.width_pt
    Set-PreviewPlacement ($pose.left_pt+($pose.width_pt-$width)/2) ($pose.top_pt+($pose.height_pt-$height)/2) $width
    Request-PreviewUpdate -QuietPlacement:$QuietPlacement
}
<#
.SYNOPSIS
Sizes the image proportionally to fill the printable area.

.DESCRIPTION
Keeps the source aspect ratio and centres the result so the entire printable area is covered.

.INPUTS
None.
#>
function Fill-PreviewImage {
    $preview=$state.Preview
    if(-not $preview.Pose -or $preview.Pending -or $state.Busy -or -not $state.Capabilities.ClippingSupported){return}
    $pose=$preview.Pose
    $bounds=$pose.bounds
    $aspect=if($pose.rotation % 180 -ne 0){$pose.source_height/$pose.source_width}else{$pose.source_width/$pose.source_height}
    $width=[math]::Max($bounds[2]-$bounds[0],($bounds[3]-$bounds[1])*$aspect)
    $height=$width/$aspect
    Set-PreviewPlacement (($bounds[0]+$bounds[2]-$width)/2) (($bounds[1]+$bounds[3]-$height)/2) $width
    Request-PreviewUpdate -QuietPlacement
}
<#
.SYNOPSIS
Fits a panorama across the printable width and calculates the required paper length.

.DESCRIPTION
Preserves the current feed and paper width. Uses native layout on custom paper to obtain
the margins, then confirms that the panorama fits at full printable width before editing
the controls. Keeps the crop and sets the long side along the paper feed.

.INPUTS
None.
#>
function Fit-PreviewPanorama {
    $preview=$state.Preview
    if($state.Busy -or $preview.Pending -or -not $preview.Pose -or -not $ui.PreviewPanorama.Enabled){return}

    $pose=$preview.Pose
    $capabilities=$state.Capabilities
    $settings=Get-UiSettings
    $settings.Page='Custom'
    $settings.WidthMm=$pose.page_width_pt*25.4/72
    $settings.HeightMm=$pose.page_height_pt*25.4/72
    $settings.Fit=$true
    $settings.Position=$settings.StretchPage=$settings.ViewTurned=$false
    $settings.Rotation=if($pose.source_width -gt $pose.source_height){'90'}else{'0'}
    $customIndex=-1
    for($i=0;$i -lt $ui.Page.Items.Count;$i++){
        if($ui.Page.Items[$i].Value -eq 'Custom'){$customIndex=$i;break}
    }
    if($customIndex -lt 0){return}

    try{
        $args=New-ViragePreviewArguments $settings $capabilities 'Layout'
        $probe=(Invoke-VirageQuery $runtime 'virage-print.exe' $args).Output | ConvertFrom-Json
        $printableWidth=$probe.bounds[2]-$probe.bounds[0]
        $aspect=[math]::Max($probe.source_width,$probe.source_height)/[math]::Min($probe.source_width,$probe.source_height)
        $verticalMargins=$probe.bounds[1]+($probe.page_height_pt-$probe.bounds[3])
        $requiredMm=($printableWidth*$aspect+$verticalMargins)*25.4/72
        $lengthMm=[math]::Ceiling($requiredMm*10)/10
        $maxLengthMm=$state.LengthFields[$ui.HeightMm].Maximum
        if($lengthMm -gt $maxLengthMm){
            $factor=Get-LengthFactor
            $limitLabel=Get-LengthMessage 'Высота, мм'
            throw ((Get-VirageText 'Недоступное значение: ')+('{0} · {1:0.####} > {2:0.####}' -f $limitLabel,($lengthMm/$factor),($maxLengthMm/$factor)))
        }

        $settings.HeightMm=$lengthMm
        $args=New-ViragePreviewArguments $settings $capabilities 'Layout'
        $result=(Invoke-VirageQuery $runtime 'virage-print.exe' $args).Output | ConvertFrom-Json
        if(($result.bounds[2]-$result.bounds[0])-$result.width_pt -gt 0.02){
            throw ((Get-VirageText 'Недоступное значение: ')+('{0} × {1:0.##} {2}' -f $settings.WidthMm,$lengthMm,(Get-LengthSymbol)))
        }
    }catch{Show-Problem $_.Exception.Message;return}

    $ready=$state.Ready;$state.Ready=$false;$preview.Sync=$true
    try{
        $preview.StretchPage=$false
        $preview.LegacyFeedPosition=$false
        $ui.Page.SelectedIndex=$customIndex
        Set-LengthMm $ui.WidthMm ([decimal]$settings.WidthMm)
        Set-LengthMm $ui.HeightMm ([decimal]$lengthMm)
        $ui.OrientationChoices['portrait'].Checked=$true
        $ui.Rotation.SelectedIndex=if($settings.Rotation -eq '90'){2}else{1}
        $ui.Position.Checked=$false;$ui.Fit.Checked=$true
        $preview.PageViewScale=1.0;$preview.PageViewOffsetX=0.0;$preview.PageViewOffsetY=0.0
    }finally{$preview.Sync=$false;$state.Ready=$ready}
    Update-Summary
}
<#
.SYNOPSIS
Sizes the image independently on each axis to match the printable area.

.DESCRIPTION
Enables native stretching if the selected runtime supports stretching to the printable bounds.

.INPUTS
None.
#>
function Stretch-PreviewToPrintable {
    $p=$state.Preview
    if(-not $p.Pose -or $p.Pending -or $state.Busy -or -not $state.Capabilities.StretchPageSupported){return}
    $p.Sync=$true
    try{
        $ui.Fit.Checked=$false
        $ui.Position.Checked=$false
        $p.StretchPage=$true
    }finally{$p.Sync=$false}
    Request-PreviewUpdate
}
<#
.SYNOPSIS
Centres the image in the printable area along the requested axes.

.DESCRIPTION
Uses the centre of the printable bounds and retains the original position along unselected
axes.

.PARAMETER Axis
Vertical, Horizontal, or Both. Defaults to Both.

.INPUTS
None.
#>
function Center-PreviewImage([ValidateSet('Vertical','Horizontal','Both')][string]$Axis='Both') {
    $p=$state.Preview;if(-not $p.Pose){return}
    $pose=$p.Pose;$b=$pose.bounds
    $turned=Get-PreviewPageTurn $pose.page_width_pt $pose.page_height_pt
    $feedX=if($turned){'Vertical'}else{'Horizontal'}
    $feedY=if($turned){'Horizontal'}else{'Vertical'}
    $x=if($Axis -in @('Both',$feedX)){($b[0]+$b[2]-$pose.width_pt)/2}else{$pose.left_pt}
    $y=if($Axis -in @('Both',$feedY)){($b[1]+$b[3]-$pose.height_pt)/2}else{$pose.top_pt}
    Set-PreviewPlacement $x $y $pose.width_pt
    Request-PreviewUpdate
}
<#
.SYNOPSIS
Aligns the image with the top-left corner of the printable area.

.DESCRIPTION
Uses the intersection of the physical sheet and the driver's printable bounds.
Keeps the current image size, including a full-area stretch that is already aligned.
For a turned sheet, the visible left edge corresponds to the end of the feed axis.

.INPUTS
None.
#>
function Align-PreviewImageTopLeft {
    $preview=$state.Preview
    if(-not $preview.Pose -or $preview.Pending -or $state.Busy -or $preview.StretchPage){return}
    $pose=$preview.Pose
    $bounds=$pose.bounds
    $x=[math]::Max(0.0,$bounds[0])
    $y=if(Get-PreviewPageTurn $pose.page_width_pt $pose.page_height_pt){
        [math]::Min($pose.page_height_pt,$bounds[3])-$pose.height_pt
    }else{
        [math]::Max(0.0,$bounds[1])
    }
    Set-PreviewPlacement $x $y $pose.width_pt
    Request-PreviewUpdate -QuietPlacement
}
<#
.SYNOPSIS
Stops pending preview work and releases owned processes, bitmaps, and temporary files.

.DESCRIPTION
Disposes preview resources on GUI shutdown so temporary output and image handles are released.

.INPUTS
None.
#>
function Close-PrintPreview {
    Stop-ViragePdfWork -Dispose
    if($state.Pdf.Detail){$state.Pdf.Detail.Dispose();$state.Pdf.Detail=$null}
    if(-not $ui.ContainsKey('PreviewCanvas')){return}
    $p=$state.Preview
    if($p.Process){if(-not $p.Process.HasExited){$p.Process.Kill()};$p.Process.Dispose();$p.Process=$null}
    Clear-PreviewBitmaps
    # Delete only the unique, owned preview folder under the system temp root.
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    $owned=[IO.Path]::GetFullPath($p.Work)
    if($owned.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($owned).StartsWith('ViragePreview-') -and [IO.Directory]::Exists($owned)){[IO.Directory]::Delete($owned,$true)}
}
