# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
# Native read-only queries supply all printable bounds and image placement.
function Initialize-PrintPreview($LayoutTab) {
    $oldBody=$LayoutTab.Body;$LayoutTab.Page.Controls.Remove($oldBody)
    $split=New-Object Windows.Forms.TableLayoutPanel;$split.Dock='Fill';$split.ColumnCount=2;$split.RowCount=1
    [void]$split.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',44)))
    [void]$split.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',56)))
    $left=New-Object Windows.Forms.Panel;$left.Dock='Fill';$left.AutoScroll=$true;$left.Padding=New-Object Windows.Forms.Padding(0,0,8,0);$ui.LayoutSettings=$oldBody
    $left.Add_Resize({Resize-LayoutSettings})
    $oldBody.Dock='Top';$left.Controls.Add($oldBody);$split.Controls.Add($left,0,0)
    $right=New-Object Windows.Forms.GroupBox;$right.Text=(Get-VirageText 'Предпросмотр и размещение');$right.Dock='Fill'
    $right.Padding=New-Object Windows.Forms.Padding(10,24,10,10);$split.Controls.Add($right,1,0)
    $LayoutTab.Page.AutoScroll=$false;$LayoutTab.Page.Controls.Add($split);$ui.LayoutColumns=$split
    $script:editors.Add($right)
    # Compact labels only on the left half of the Placement tab.
    foreach($group in $oldBody.Controls){foreach($table in $group.Controls){if($table -is [Windows.Forms.TableLayoutPanel]){$table.ColumnStyles[0].Width=135}}}
    $placement=$ui.Orientation.Parent
    $placement.Parent.AutoSize=$false;$placement.Parent.Dock='Top'
    $placement.AutoSizeMode='GrowAndShrink'
    $placement.Add_SizeChanged({param($sender,$eventArgs) $sender.Parent.Height=$sender.Bottom+$sender.Parent.Padding.Bottom})
    $placement.ColumnStyles[0].Width=175
    foreach($control in $placement.Controls){
        if($control -is [Windows.Forms.Label]){$control.Margin=New-Object Windows.Forms.Padding(3,4,8,4)}
    }
    Resize-LayoutSettings
    $placement.Parent.Height=$placement.Bottom+$placement.Parent.Padding.Bottom
    $body=New-Object Windows.Forms.TableLayoutPanel;$body.Dock='Fill';$body.ColumnCount=1;$body.RowCount=7
    [void]$body.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',36)))
    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    foreach($height in @(34,34,36)){[void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height)))}
    # Reserve the status area so entering or leaving the printable area does not move the paper.
    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',26)))
    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',36)))
    $right.Controls.Add($body)
    $toolbar=New-Flow;$toolbar.WrapContents=$false
    $ui.PreviewToolbar=$toolbar
    $body.Controls.Add($toolbar,0,0)
    $vertical=New-PreviewToolbarButton 'Vertical' 'Центрировать по вертикали' {Center-PreviewImage 'Vertical'}
    $horizontal=New-PreviewToolbarButton 'Horizontal' 'Центрировать по горизонтали' {Center-PreviewImage 'Horizontal'}
    $center=New-PreviewToolbarButton 'Center' 'По центру' {Center-PreviewImage}
    $fit=New-PreviewToolbarButton 'Fit' 'Вписать' {
        $ui.Fit.Checked=$true;$ui.Position.Checked=$false
        $ui.Rotation.SelectedIndex=$(if(Get-PreviewPageTurn){2}else{0})
        Request-PreviewUpdate
    }
    $ui.PreviewFill=New-PreviewToolbarButton 'Fill' 'Заполнить область фотографией' {Fill-PreviewImage}
    $ui.PreviewFillPage=New-PreviewToolbarButton 'FillPage' 'Заполнить весь лист' {Stretch-PreviewToPrintable}
    $ui.Flip=New-Object VirageRIP.PreviewFlipButton
    $ui.Flip.Appearance='Button'
    $ui.Flip.Add_CheckedChanged({Request-PreviewUpdate})
    Set-PreviewToolbarButton $ui.Flip 'Flip (mirror)'
    $refresh=New-PreviewToolbarButton 'Refresh' 'Обновить' {
        $state.Preview.ThumbnailKey='';$state.Preview.PoseKey='';Request-PreviewUpdate
    }
    $reset=New-PreviewToolbarButton 'ResetCrop' 'Reset crop' {Reset-PreviewCrop}
    foreach($button in @($vertical,$horizontal,$center,$fit,$ui.PreviewFill,$ui.PreviewFillPage,$ui.Flip,$refresh,$reset)){$toolbar.Controls.Add($button)}
    $ui.PreviewCanvas=New-Object VirageRIP.PreviewPanel
    $ui.PreviewCanvas.AccessibleName=$right.Text
    $ui.PreviewCanvas.Dock='Fill';$ui.PreviewCanvas.BackColor=[Drawing.Color]::FromArgb(222,227,233)
    $body.Controls.Add($ui.PreviewCanvas,0,1)
    $measurements=New-Object Windows.Forms.TableLayoutPanel
    $measurements.Dock='Fill';$measurements.ColumnCount=5;$measurements.RowCount=2
    $measurements.Margin=[Windows.Forms.Padding]::new(0)
    for($i=0;$i -lt 4;$i++){[void]$measurements.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))}
    [void]$measurements.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
    for($i=0;$i -lt 2;$i++){[void]$measurements.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',50))}
    $ui.PreviewTop=New-Number -5000 5000 3.2 3
    $ui.PreviewLeft=New-Number -5000 5000 3.2 3
    $ui.PreviewWidth=New-Number 0.01 100000000 0.01 3
    $ui.PreviewHeight=New-Number 0.01 100000000 0.01 3
    $i=0
    foreach($field in @(@('Сверху (Y), мм',$ui.PreviewTop),@('Слева (X), мм',$ui.PreviewLeft),
                        @('Ширина, мм',$ui.PreviewWidth),@('Высота, мм',$ui.PreviewHeight))){
        $label=New-LengthLabel $field[0];$label.Anchor='Right'
        $field[1].Width=110;$field[1].TextAlign='Right'
        $field[1].Margin=[Windows.Forms.Padding]::new(3,3,14,3)
        $column=($i % 2)*2;$row=[int][math]::Floor($i/2)
        $measurements.Controls.Add($label,$column,$row)
        $measurements.Controls.Add($field[1],($column+1),$row)
        $i++
    }
    $body.Controls.Add($measurements,0,2);$body.SetRowSpan($measurements,2)
    $scale=New-Flow
    $ui.PreviewScale=New-Number 0.1 100 100 1;$ui.PreviewScale.Width=85;$ui.PreviewScale.TextAlign='Right'
    $scaleLabel=New-Label (Get-VirageText 'Масштаб, %')
    $scale.Controls.Add($scaleLabel);$scale.Controls.Add($ui.PreviewScale)
    foreach($control in @($scaleLabel,$ui.PreviewScale)){
        $toolTip.SetToolTip($control,(Get-VirageText '100% — размер при вписывании в печатную область.'))
    }
    $body.Controls.Add($scale,0,4)
    $ui.PreviewPlacementControls=@($ui.PreviewLeft,$ui.PreviewTop,$ui.PreviewWidth,$ui.PreviewHeight,$ui.PreviewScale,$vertical,$horizontal,$center,$ui.PreviewFill,$ui.PreviewFillPage)
    foreach($control in $ui.PreviewPlacementControls){$control.Enabled=$false}
    $ui.PreviewClipInfo=New-Label ''
    $ui.PreviewClipInfo.AutoSize=$false;$ui.PreviewClipInfo.Dock='Fill'
    $ui.PreviewClipInfo.Margin=[Windows.Forms.Padding]::new(3,3,8,2)
    $ui.PreviewClipInfo.AutoEllipsis=$true
    $ui.PreviewClipInfo.ForeColor=(Get-VirageThemeColor 'Warning')
    $ui.PreviewClipInfo.Visible=$false
    $ui.PreviewClipInfo.Add_TextChanged({param($sender,$eventArgs) $toolTip.SetToolTip($sender,$sender.Text)})
    $body.Controls.Add($ui.PreviewClipInfo,0,5)
    $ui.PreviewInfo=New-Label (Get-VirageText 'Выберите изображение');$ui.PreviewInfo.Dock='Fill';$ui.PreviewInfo.AutoSize=$false
    $ui.PreviewInfo.Margin=[Windows.Forms.Padding]::new(3,2,8,2)
    $ui.PreviewInfo.AutoEllipsis=$true
    $ui.PreviewInfo.Add_TextChanged({param($sender,$eventArgs) $toolTip.SetToolTip($sender,$sender.Text)})
    $ui.PreviewInfo.ForeColor=(Get-VirageThemeColor 'Muted');$body.Controls.Add($ui.PreviewInfo,0,6)
    $ui.Dpi.DecimalPlaces=6;$ui.Dpi.Maximum=1000000;$ui.Dpi.Width=110;$ui.Copies.Width=55
    $ui.LeftMm.DecimalPlaces=3;$ui.TopMm.DecimalPlaces=3
    $state.Preview=@{
        Crop=@();RenderCrop=@();CropSource='';OrientedCrop='';Image=$null;Oriented=$null;Angle=-1;Pose=$null;Meta=$null;Process=$null;OutTask=$null;ErrTask=$null
        Desired=$null;DesiredSource='';DesiredPose='';ThumbnailKey='';PoseKey='';Due=[datetime]::MinValue
        PredictedPoseKey='';QuietPoseKey='';ActiveKind='';ActiveKey='';ActivePath='';Started=[datetime]::MinValue;Sequence=0;Sync=$false;Drag=$null
        PageRect=$null;ImageRect=$null;Zoom=1.0;Simulated=$false;Pending=$false;ViewTurned=$false;LegacyFeedPosition=$false;StretchPage=$false
        Work=(Join-Path ([IO.Path]::GetTempPath()) ('ViragePreview-'+[guid]::NewGuid().ToString('N')))
    }
    $ui.PreviewCanvas.Add_Paint({param($sender,$eventArgs) Paint-PrintPreview $eventArgs.Graphics})
    $ui.PreviewCanvas.Add_Resize({$ui.PreviewCanvas.Invalidate()})
    $ui.PreviewCanvas.Add_MouseDown({param($sender,$eventArgs) if($eventArgs.Button -eq 'Left'){Begin-PreviewDrag $eventArgs.Location}})
    $ui.PreviewCanvas.Add_MouseMove({param($sender,$eventArgs) Move-PreviewDrag $eventArgs.Location})
    $ui.PreviewCanvas.Add_MouseUp({End-PreviewDrag})
    $ui.PreviewCanvas.Add_KeyDown({param($sender,$eventArgs) Move-PreviewFromKey $eventArgs})
    $toolTip.SetToolTip($ui.PreviewCanvas,(Get-VirageText 'Corners resize; white edge handles crop. Orange triangle marks print start. ←↑→↓: 0.1 mm · Shift + ←↑→↓: 1 mm'))
    $ui.PreviewLeft.Add_ValueChanged({Move-PreviewFromNumbers})
    $ui.PreviewTop.Add_ValueChanged({Move-PreviewFromNumbers})
    $ui.PreviewScale.Add_ValueChanged({Resize-PreviewImage})
    $ui.PreviewWidth.Add_ValueChanged({param($sender,$eventArgs) Resize-PreviewFromLength $sender})
    $ui.PreviewHeight.Add_ValueChanged({param($sender,$eventArgs) Resize-PreviewFromLength $sender})
}
function Set-PreviewToolbarButton([Windows.Forms.ButtonBase]$Button,[string]$Caption) {
    $Button.AutoSize=$false
    $Button.Size=[Drawing.Size]::new(34,30)
    $Button.Margin=[Windows.Forms.Padding]::new(3,2,3,2)
    $Button.AccessibleName=Get-VirageText $Caption
    $toolTip.SetToolTip($Button,$Button.AccessibleName)
}
function New-PreviewToolbarButton([VirageRIP.PreviewGlyph]$Glyph,[string]$Caption,[scriptblock]$Action) {
    $button=New-Object VirageRIP.ThemedButton
    $button.Glyph=$Glyph
    Set-PreviewToolbarButton $button $Caption
    $button.Add_Click($Action)
    return $button
}
function Resize-LayoutSettings {
    if(-not $ui.ContainsKey('LayoutSettings')){return}
    $width=[math]::Max(260,$ui.LayoutSettings.Parent.ClientSize.Width-52)
    foreach($group in $ui.LayoutSettings.Controls){foreach($table in $group.Controls){
        if($table -isnot [Windows.Forms.TableLayoutPanel]){continue}
        $captionWidth=[int]$table.ColumnStyles[0].Width
        foreach($control in $table.Controls){
            if($control -is [Windows.Forms.Label]){
                $maximum=$(if($table.GetColumnSpan($control) -eq 3){$width}else{$captionWidth-10})
                $control.MaximumSize=New-Object Drawing.Size($maximum,0)
            }elseif($control -is [Windows.Forms.CheckBox]){$control.MaximumSize=New-Object Drawing.Size(([math]::Max(150,$width-$captionWidth-5)),0)}
        }
    }}
}
function Clear-PreviewBitmaps {
    $p=$state.Preview
    if($p.Oriented){$p.Oriented.Dispose();$p.Oriented=$null}
    if($p.Image){$p.Image.Dispose();$p.Image=$null}
    $p.Angle=-1
}
function Request-PreviewUpdate([switch]$QuietPlacement) {
    if(-not $state.Ready -or -not $ui.ContainsKey('PreviewCanvas')){return}
    $p=$state.Preview
    if($p.Sync -or $p.Simulated -or $state.Busy){return}
    $settings=Get-UiSettings;$p.Desired=$settings
    if(-not $settings.Input -or -not(Test-Path -LiteralPath $settings.Input -PathType Leaf)){
        Clear-PreviewBitmaps;$p.Pose=$null;$p.DesiredSource='';$p.Pending=$false
        $p.ThumbnailKey='';$p.PoseKey='';$p.QuietPoseKey=''
        foreach($control in $ui.PreviewPlacementControls){$control.Enabled=$false}
        Update-PreviewClipping
        $ui.PreviewInfo.Text=(Get-VirageText 'Выберите TIFF / PGM / PPM');$ui.PreviewCanvas.Invalidate();return
    }
    $file=Get-Item -LiteralPath $settings.Input
    $sourceKey=$file.FullName+'|'+$file.Length+'|'+$file.LastWriteTimeUtc.Ticks
    if($p.CropSource -ne $sourceKey){$p.Crop=@();$p.CropSource=$sourceKey}
    $settings.Crop=@($p.Crop);$settings.CropSource=$p.CropSource
    $geometry=[ordered]@{}
    foreach($key in @('Flip','ViewTurned','ViewCoordinates','Crop','Driver','Black','Resolution','Media','Slot','Page','WidthMm','HeightMm','Dpi','Fit','StretchPage','Orientation','Rotation','Position','LeftMm','TopMm','RasterDepth','Advanced')){$geometry[$key]=$settings[$key]}
    $poseKey=$sourceKey+'|'+($geometry|ConvertTo-Json -Depth 8 -Compress)
    if($p.DesiredSource -ne $sourceKey){Clear-PreviewBitmaps;$p.Pose=$null;$p.Meta=$null}
    if($p.DesiredPose -eq $poseKey -and $p.DesiredSource -eq $sourceKey){return}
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
        $ui.PreviewInfo.Text=(Get-VirageText 'Установленный движок не поддерживает предпросмотр. Пересоберите RIP: .\Build-Windows.ps1, затем перезапустите GUI.');$ui.PreviewCanvas.Invalidate();return
    }
    if(-not $QuietPlacement){
        $ui.PreviewInfo.Text=(Get-VirageText 'Подготовка предпросмотра…');$ui.PreviewCanvas.Invalidate()
    }
}
function Pump-PrintPreview {
    if(-not $ui.ContainsKey('PreviewCanvas')){return}
    $p=$state.Preview
    if($p.Process){
        if(-not $p.Process.HasExited){
            if(([datetime]::UtcNow-$p.Started).TotalSeconds -gt 30){$p.Process.Kill();$ui.PreviewInfo.Text=(Get-VirageText 'Предпросмотр не получен за 30 секунд.')}
            return
        }
        if(-not $p.OutTask.IsCompleted -or -not $p.ErrTask.IsCompleted){return}
        try{
            $stdout=$p.OutTask.GetAwaiter().GetResult();$stderr=$p.ErrTask.GetAwaiter().GetResult()
            $current=($p.ActiveKind -eq 'Thumbnail' -and $p.ActiveKey -eq $p.DesiredSource) -or ($p.ActiveKind -eq 'Layout' -and $p.ActiveKey -eq $p.DesiredPose)
            if($current){
                if($p.Process.ExitCode -ne 0){throw $stderr.Trim()}
                $data=$stdout|ConvertFrom-Json
                $redraw=$true
                if($p.ActiveKind -eq 'Thumbnail'){
                    $info=Get-Item -LiteralPath $p.ActivePath
                    if($info.Length -gt 4MB){throw (Get-VirageText 'Уменьшенное изображение превышает 4 МБ.')}
                    $stream=[IO.File]::OpenRead($p.ActivePath)
                    try{
                        $decoded=[Drawing.Image]::FromStream($stream)
                        try{
                            if($decoded.Width -gt 1024 -or $decoded.Height -gt 1024){throw (Get-VirageText 'Предпросмотр превышает 1024 пикселя.')}
                            $bitmap=New-Object Drawing.Bitmap($decoded)
                        }finally{$decoded.Dispose()}
                    }finally{$stream.Dispose()}
                    Clear-PreviewBitmaps;$p.Image=$bitmap;$p.Meta=$data;$p.ThumbnailKey=$p.ActiveKey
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
    $kind=$(if($p.ThumbnailKey -ne $p.DesiredSource){'Thumbnail'}elseif($p.PoseKey -ne $p.DesiredPose){'Layout'}else{''})
    if(-not $kind){return}
    try{
        [void][IO.Directory]::CreateDirectory($p.Work);$p.Sequence++
        $target=$(if($kind -eq 'Thumbnail'){Join-Path $p.Work ('thumb-'+$p.Sequence+'.bmp')}else{''})
        $arguments=New-ViragePreviewArguments $p.Desired $state.Capabilities $kind $target
        $p.Process=New-VirageProcess (Join-Path $runtime 'virage-print.exe') $arguments $runtime
        $p.OutTask=$p.Process.StandardOutput.ReadToEndAsync();$p.ErrTask=$p.Process.StandardError.ReadToEndAsync()
        $p.ActiveKind=$kind;$p.ActiveKey=$(if($kind -eq 'Thumbnail'){$p.DesiredSource}else{$p.DesiredPose});$p.ActivePath=$target;$p.Started=[datetime]::UtcNow
    }catch{
        if($kind -eq 'Thumbnail'){
            $p.ThumbnailKey=$p.DesiredSource
        }else{
            $p.PoseKey=$p.DesiredPose;$p.Pending=$false
            if($p.Pose){Update-PreviewNumbers}
            $ui.PreviewCanvas.Invalidate()
        }
        $ui.PreviewInfo.Text=(Get-VirageText 'Предпросмотр: ')+$_.Exception.Message
    }
}
function Get-OrientedThumbnail {
    $p=$state.Preview
    if(-not $p.Image){return $null}
    $angle=$(if($p.Pose){[int]$p.Pose.rotation}else{0})
    $viewMirror=$p.RenderFlip -and $state.Capabilities.MirrorAxisSupported
    $cropKey=(@($p.RenderCrop) -join ',')+'|'+[bool]$p.RenderFlip+'|'+[bool]$p.ViewTurned
    if(-not $p.Oriented -or $p.Angle -ne $angle -or $p.OrientedCrop -ne $cropKey){
        if($p.Oriented){$p.Oriented.Dispose()}
        if(@($p.RenderCrop).Count -eq 4 -and $p.Meta){
            $x=[int][math]::Floor($p.RenderCrop[0]*$p.Image.Width/$p.Meta.source_width)
            $y=[int][math]::Floor($p.RenderCrop[1]*$p.Image.Height/$p.Meta.source_height)
            $right=[int][math]::Ceiling(($p.RenderCrop[0]+$p.RenderCrop[2])*$p.Image.Width/$p.Meta.source_width)
            $bottom=[int][math]::Ceiling(($p.RenderCrop[1]+$p.RenderCrop[3])*$p.Image.Height/$p.Meta.source_height)
            $region=New-Object Drawing.Rectangle($x,$y,([math]::Max(1,$right-$x)),([math]::Max(1,$bottom-$y)))
            $p.Oriented=$p.Image.Clone($region,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
        }else{$p.Oriented=New-Object Drawing.Bitmap($p.Image)}
        $p.Angle=$angle;$p.OrientedCrop=$cropKey
        if($p.RenderFlip -and -not $viewMirror){$p.Oriented.RotateFlip([Drawing.RotateFlipType]::RotateNoneFlipX)}
        switch($angle){
            90{$p.Oriented.RotateFlip([Drawing.RotateFlipType]::Rotate270FlipNone)}
            180{$p.Oriented.RotateFlip([Drawing.RotateFlipType]::Rotate180FlipNone)}
            270{$p.Oriented.RotateFlip([Drawing.RotateFlipType]::Rotate270FlipNone)}
        }
        if($viewMirror){
            $flipped=if($p.ViewTurned){[Drawing.RotateFlipType]::RotateNoneFlipY}else{[Drawing.RotateFlipType]::RotateNoneFlipX}
            $p.Oriented.RotateFlip($flipped)
        }
    }
    return $p.Oriented
}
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
function Apply-LayoutOrientation {
    if(-not $state.Ready){return}
    $ui.Rotation.SelectedIndex=$(if(Get-PreviewPageTurn){2}else{1})
    Update-Summary
}
function Paint-PrintPreview($Graphics) {
    $p=$state.Preview;$canvas=$ui.PreviewCanvas
    $pw=0.0;$ph=0.0
    if($p.Pose){$pw=[double]$p.Pose.page_width_pt;$ph=[double]$p.Pose.page_height_pt}
    elseif((Get-Choice $ui.Page) -eq 'Custom'){$pw=[double](Get-LengthMm $ui.WidthMm)*72/25.4;$ph=[double](Get-LengthMm $ui.HeightMm)*72/25.4}
    elseif($papers.ContainsKey((Get-Choice $ui.Page))){$paper=$papers[(Get-Choice $ui.Page)];$pw=$paper.Width;$ph=$paper.Height}
    if($pw -le 0 -or $ph -le 0 -or $canvas.ClientSize.Width -lt 50 -or $canvas.ClientSize.Height -lt 50){return}
    $landscape=Get-PreviewPageTurn $pw $ph
    $vw=$(if($landscape){$ph}else{$pw});$vh=$(if($landscape){$pw}else{$ph})
    $leftGutter=[math]::Max(58,3.0*$font.Height)
    $topGutter=[math]::Max(36,$font.Height+17)
    $availableWidth=$canvas.ClientSize.Width-$leftGutter-19
    $availableHeight=$canvas.ClientSize.Height-$topGutter-14
    if($availableWidth -le 0 -or $availableHeight -le 0){return}
    $zoom=[math]::Min($availableWidth/$vw,$availableHeight/$vh)
    $left=$leftGutter+($availableWidth-$vw*$zoom)/2
    $top=$topGutter+($availableHeight-$vh*$zoom)/2
    $p.PageRect=[Drawing.RectangleF]::new($left,$top,$vw*$zoom,$vh*$zoom)
    Draw-PreviewRulers $Graphics $p.PageRect $vw $vh $zoom
    $p.Zoom=$zoom;$p.ViewTurned=$landscape;$p.ImageRect=$null
    if($p.Pose){
        $pose=$p.Pose
        if($landscape){$x=$ph-$pose.top_pt-$pose.height_pt;$y=$pose.left_pt;$w=$pose.height_pt;$h=$pose.width_pt}
        else{$x=$pose.left_pt;$y=$pose.top_pt;$w=$pose.width_pt;$h=$pose.height_pt}
        $p.ImageRect=New-Object Drawing.RectangleF(([single]($left+$x*$zoom)),([single]($top+$y*$zoom)),([single]($w*$zoom)),([single]($h*$zoom)))
    }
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
function Get-PreviewRulerStep([double]$Minimum) {
    $power=[math]::Pow(10,[math]::Floor([math]::Log10($Minimum)))
    foreach($multiple in @(1,2,5,10)){
        $step=$multiple*$power
        if($step -ge $Minimum){return $step}
    }
}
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
            for($i=0;$i -le $count;$i++){
                $offset=$i*$minor*$pixelsPerUnit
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
            $Graphics.InterpolationMode='HighQualityBicubic'
            if($bitmap){
                $Graphics.DrawImage($bitmap,$imageRect)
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
function Get-PreviewFitWidth($Pose) {
    $sw=$(if($Pose.rotation -eq 90){[double]$Pose.source_height}else{[double]$Pose.source_width})
    $sh=$(if($Pose.rotation -eq 90){[double]$Pose.source_width}else{[double]$Pose.source_height})
    $b=$Pose.bounds;return $sw*[math]::Min(($b[2]-$b[0])/$sw,($b[3]-$b[1])/$sh)
}
function Convert-ViragePreviewPosition($Pose,[double]$X,[double]$Y,[double]$Height,[switch]$FromView) {
    if($state.Capabilities.ViewCoordinatesSupported -and (Get-PreviewPageTurn $Pose.page_width_pt $Pose.page_height_pt)){
        if($FromView){return @($Y,($Pose.page_height_pt-$X-$Height))}
        return @(($Pose.page_height_pt-$Y-$Height),$X)
    }
    return @($X,$Y)
}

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

function Update-PreviewClipping {
    $pose=$state.Preview.Pose
    if(-not $pose){$ui.PreviewClipInfo.Text='';$ui.PreviewClipInfo.Visible=$false;return}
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
    $ui.PreviewClipInfo.Text=if($parts){(Get-VirageText 'Обрезается при печати')+'  '+($parts -join '  ·  ')}else{''}
    $ui.PreviewClipInfo.Visible=[bool]$parts
}

function Update-PreviewNumbers {
    $p=$state.Preview;if(-not $p.Pose){return}
    foreach($control in $ui.PreviewPlacementControls){$control.Enabled=-not $state.Busy}
    $canFill=-not $state.Busy -and $state.Capabilities.ClippingSupported
    $ui.PreviewFill.Enabled=$canFill
    $ui.PreviewFillPage.Enabled=-not $state.Busy -and $state.Capabilities.StretchPageSupported
    $p.Sync=$true
    try{
        $position=Convert-ViragePreviewPosition $p.Pose $p.Pose.left_pt $p.Pose.top_pt $p.Pose.height_pt
        Set-LengthMm $ui.PreviewLeft ([decimal]([math]::Round($position[0]*25.4/72,8)))
        Set-LengthMm $ui.PreviewTop ([decimal]([math]::Round($position[1]*25.4/72,8)))
        $width=$p.Pose.width_pt;$height=$p.Pose.height_pt
        if(Get-PreviewPageTurn $p.Pose.page_width_pt $p.Pose.page_height_pt){$width,$height=$height,$width}
        Set-LengthMm $ui.PreviewWidth ([decimal]($width*25.4/72))
        Set-LengthMm $ui.PreviewHeight ([decimal]($height*25.4/72))
        Update-PreviewClipping
        $fitWidth=Get-PreviewFitWidth $p.Pose
        $pct=$p.Pose.width_pt/$fitWidth*100
        $maxPercent=100.0
        if($state.Capabilities.ClippingSupported){
            $sourceWidth=if($p.Pose.rotation -eq 90){$p.Pose.source_height}else{$p.Pose.source_width}
            $maxPercent=[math]::Max($maxPercent,$sourceWidth*7200.0/([double]$ui.Dpi.Minimum*$fitWidth))
        }
        $ui.PreviewScale.Maximum=[decimal]([math]::Ceiling([math]::Max($maxPercent,$pct)))
        $ui.PreviewScale.Value=[decimal]([math]::Max(0.1,$pct))
        $ui.PreviewInfo.Text=Get-VirageText 'Щёлкните по изображению и двигайте его стрелками  ← ↑ → ↓  0,1 мм · Shift  1 мм'
    }finally{$p.Sync=$false}
}
function Set-PreviewPlacement([double]$X,[double]$Y,[double]$Width,[switch]$AllowPending) {
    $p=$state.Preview;if(-not $p.Pose -or ($p.Pending -and -not $AllowPending) -or $state.Busy){return}
    $pose=$p.Pose;$b=$pose.bounds
    $sw=$(if($pose.rotation -eq 90){[double]$pose.source_height}else{[double]$pose.source_width})
    $sh=$(if($pose.rotation -eq 90){[double]$pose.source_width}else{[double]$pose.source_height})
    $dpi=[math]::Ceiling(($sw*72/$Width)*1e8)/1e8
    $dpi=[math]::Max([double]$ui.Dpi.Minimum,[math]::Min([double]$ui.Dpi.Maximum,$dpi))
    $w=$sw*72/$dpi;$h=$sh*72/$dpi
    $x=$X;$y=$Y
    if(-not $state.Capabilities.ClippingSupported){
        $x=[math]::Max([double]$b[0],[math]::Min($X,[double]$b[2]-$w))
        $y=[math]::Max([double]$b[1],[math]::Min($Y,[double]$b[3]-$h))
    }
    $p.Sync=$true
    try{
        $p.StretchPage=$false
        $ui.Fit.Checked=$false;$ui.Rotation.SelectedIndex=$(if($pose.rotation -eq 90){2}else{1})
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
function Get-PreviewHandles {
    $p=$state.Preview;if(-not $p.ImageRect -or -not $p.Pose){return}
    $r=$p.ImageRect;$s=9.0
    $points=@(@('TL',$r.Left,$r.Top),@('TR',$r.Right,$r.Top),@('BR',$r.Right,$r.Bottom),@('BL',$r.Left,$r.Bottom),@('T',(($r.Left+$r.Right)/2),$r.Top),@('R',$r.Right,(($r.Top+$r.Bottom)/2)),@('B',(($r.Left+$r.Right)/2),$r.Bottom),@('L',$r.Left,(($r.Top+$r.Bottom)/2)))
    foreach($a in $points){
        $edge=$a[0]
        if($p.ViewTurned){$edge=@{TL='BL';TR='TL';BR='TR';BL='BR';T='L';R='T';B='R';L='B'}[$edge]}
        [pscustomobject]@{Kind=$(if($a[0].Length -eq 2){'Resize'}else{'Crop'});Edge=$edge;ScreenEdge=$a[0];Rect=(New-Object Drawing.RectangleF(([single]($a[1]-$s/2)),([single]($a[2]-$s/2)),([single]$s),([single]$s)))}
    }
}
function Get-PreviewHandle($Point) {
    foreach($handle in @(Get-PreviewHandles)){if($handle.Rect.Contains($Point.X,$Point.Y)){return $handle}}
    return $null
}
function Get-PreviewSourceMirror([int]$Rotation) {
    $p=$state.Preview
    if(-not $p.RenderFlip){return ''}
    if($state.Capabilities.MirrorAxisSupported -and ($p.ViewTurned -xor ($Rotation -eq 90))){return 'Y'}
    return 'X'
}
function Reset-PreviewCrop {
    $p=$state.Preview
    if($state.Busy -or $p.Pending -or @($p.Crop).Count -ne 4 -or -not $p.Pose -or -not $p.Meta){return}
    $pose=$p.Pose.PSObject.Copy();$crop=@($p.Crop)
    $ow=[double]$p.Meta.source_width;$oh=[double]$p.Meta.source_height
    # Keep the current pixel pitch, including any resize performed after cropping.
    $pitch=$pose.width_pt/$(if($pose.rotation -eq 90){$crop[3]}else{$crop[2]})
    $mirror=Get-PreviewSourceMirror $pose.rotation
    $offsetX=if($mirror -eq 'X'){$ow-$crop[0]-$crop[2]}else{$crop[0]}
    $offsetY=if($mirror -eq 'Y'){$oh-$crop[1]-$crop[3]}else{$crop[1]}
    if($pose.rotation -eq 90){$v=$offsetX;$offsetX=$offsetY;$offsetY=$ow-$v-$crop[2]}
    $left=$pose.left_pt-$offsetX*$pitch;$top=$pose.top_pt-$offsetY*$pitch
    $width=$(if($pose.rotation -eq 90){$oh}else{$ow})*$pitch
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
}
function Move-PreviewDrag([Drawing.Point]$Point) {
    $p=$state.Preview
    if(-not $p.Drag){
        $h=Get-PreviewHandle $Point
        $cursor='Default'
        if(-not $state.Busy -and -not $p.Pending){
            if($h){$cursor=$(if($h.Kind -eq 'Resize'){if($h.ScreenEdge -in @('TL','BR')){'SizeNWSE'}else{'SizeNESW'}}elseif($h.ScreenEdge -in @('L','R')){'SizeWE'}else{'SizeNS'})}
            elseif($p.ImageRect -and $p.ImageRect.Contains($Point.X,$Point.Y)){$cursor='SizeAll'}
        }
        $ui.PreviewCanvas.Cursor=$cursor;return
    }
    $d=$p.Drag;$dx=($Point.X-$d.Point.X)/$p.Zoom;$dy=($Point.Y-$d.Point.Y)/$p.Zoom
    if($p.ViewTurned){$dx,$dy=$dy,(-$dx)}
    if($d.Kind -eq 'Move'){Set-PreviewPlacement ($d.Left+$dx) ($d.Top+$dy) $d.Width;return}
    if($d.Kind -eq 'Resize'){
        $sx=$(if($d.Edge.Contains('L')){-1}else{1});$sy=$(if($d.Edge.Contains('T')){-1}else{1})
        $ax=$d.Left+$(if($sx -lt 0){$d.Width}else{0});$ay=$d.Top+$(if($sy -lt 0){$d.Height}else{0})
        $sourceWidth=if($d.Rotation -eq 90){$p.Pose.source_height}else{$p.Pose.source_width}
        $maxScale=$sourceWidth*72.0/([double]$ui.Dpi.Minimum*$d.Width)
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
    $edge=$d.Edge;$sourceEdge=$edge
    if($d.Rotation -eq 90){$sourceEdge=@{L='T';R='B';T='R';B='L'}[$edge]}
    $mirror=Get-PreviewSourceMirror $d.Rotation
    if($mirror -eq 'X' -and $sourceEdge -in @('L','R')){$sourceEdge=@{L='R';R='L'}[$sourceEdge]}
    if($mirror -eq 'Y' -and $sourceEdge -in @('T','B')){$sourceEdge=@{T='B';B='T'}[$sourceEdge]}
    $pitch=$(if($d.Rotation -eq 90){$d.Crop[3]}else{$d.Crop[2]})/$d.Width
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
    $nw=$(if($d.Rotation -eq 90){$h}else{$w})/$pitch;$nh=$(if($d.Rotation -eq 90){$w}else{$h})/$pitch
    $left=$d.Left+$(if($edge -eq 'L'){$d.Width-$nw}else{0});$top=$d.Top+$(if($edge -eq 'T'){$d.Height-$nh}else{0})
    Set-PreviewPlacement $left $top $nw
    $p.RenderCrop=@($p.Crop);$ui.PreviewCanvas.Invalidate()
}

function End-PreviewDrag {
    $p=$state.Preview;if(-not $p.Drag){return}
    $p.Drag=$null;$ui.PreviewCanvas.Capture=$false;$ui.PreviewCanvas.Cursor='Default'
    Request-PreviewUpdate
}
function Move-PreviewFromNumbers {
    $p=$state.Preview;if($p.Sync -or -not $p.Pose){return}
    $position=Convert-ViragePreviewPosition $p.Pose ([double](Get-LengthMm $ui.PreviewLeft)*72/25.4) ([double](Get-LengthMm $ui.PreviewTop)*72/25.4) $p.Pose.height_pt -FromView
    Set-PreviewPlacement $position[0] $position[1] $p.Pose.width_pt
    Request-PreviewUpdate
}
function Move-PreviewFromKey($KeyEvent) {
    $p=$state.Preview
    if(-not $p.Pose -or $p.Drag -or $state.Busy -or $KeyEvent.Control -or $KeyEvent.Alt){return}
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

function Resize-PreviewFromLength($Control) {
    $p=$state.Preview
    if($p.Sync -or $p.Pending -or -not $p.Pose -or $state.Busy){return}
    $pose=$p.Pose
    $turned=Get-PreviewPageTurn $pose.page_width_pt $pose.page_height_pt
    $setsWidth=($Control -eq $ui.PreviewWidth) -xor $turned
    $length=[double](Get-LengthMm $Control)*72/25.4
    $width=if($setsWidth){$length}else{$length*$pose.width_pt/$pose.height_pt}
    $sourceWidth=if($pose.rotation -eq 90){$pose.source_height}else{$pose.source_width}
    $width=[math]::Max($sourceWidth*72.0/[double]$ui.Dpi.Maximum,[math]::Min($width,$sourceWidth*72.0/[double]$ui.Dpi.Minimum))
    if(-not $state.Capabilities.ClippingSupported){$width=[math]::Min($width,(Get-PreviewFitWidth $pose))}
    $top=if($turned){$pose.top_pt+$pose.height_pt*(1-$width/$pose.width_pt)}else{$pose.top_pt}
    Set-PreviewPlacement $pose.left_pt $top $width
    Request-PreviewUpdate
}

function Resize-PreviewImage {
    $p=$state.Preview;if($p.Sync -or -not $p.Pose){return}
    $pose=$p.Pose;$width=(Get-PreviewFitWidth $pose)*[double]$ui.PreviewScale.Value/100
    $height=$width*$pose.height_pt/$pose.width_pt
    Set-PreviewPlacement ($pose.left_pt+($pose.width_pt-$width)/2) ($pose.top_pt+($pose.height_pt-$height)/2) $width
    Request-PreviewUpdate
}
function Fill-PreviewImage {
    $preview=$state.Preview
    if(-not $preview.Pose -or $preview.Pending -or $state.Busy -or -not $state.Capabilities.ClippingSupported){return}
    $pose=$preview.Pose
    $bounds=$pose.bounds
    $aspect=if($pose.rotation -eq 90){$pose.source_height/$pose.source_width}else{$pose.source_width/$pose.source_height}
    $width=[math]::Max($bounds[2]-$bounds[0],($bounds[3]-$bounds[1])*$aspect)
    $height=$width/$aspect
    Set-PreviewPlacement (($bounds[0]+$bounds[2]-$width)/2) (($bounds[1]+$bounds[3]-$height)/2) $width
    Request-PreviewUpdate -QuietPlacement
}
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
function Close-PrintPreview {
    if(-not $ui.ContainsKey('PreviewCanvas')){return}
    $p=$state.Preview
    if($p.Process){if(-not $p.Process.HasExited){$p.Process.Kill()};$p.Process.Dispose();$p.Process=$null}
    Clear-PreviewBitmaps
    # Delete only the unique, owned preview folder under the system temp root.
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    $owned=[IO.Path]::GetFullPath($p.Work)
    if($owned.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($owned).StartsWith('ViragePreview-') -and [IO.Directory]::Exists($owned)){[IO.Directory]::Delete($owned,$true)}
}
