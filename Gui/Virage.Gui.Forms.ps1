# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
# Dot-sourced by Start-VirageRIP.ps1; all events execute on the WinForms thread.
# Physical lengths stay in millimetres; the numeric controls display the chosen unit.
function Get-LengthFactor {
    if($state.LengthUnit -eq 'in'){return [decimal]25.4}
    return [decimal]1
}
function Get-LengthSymbol {
    if($state.LengthUnit -eq 'in'){return 'in'}
    if((Get-VirageLanguage) -in @('ru-RU','uk-UA','bg-BG')){return 'мм'}
    return 'mm'
}
function Get-LengthMessage([string]$Source) {
    $text=Get-VirageText $Source
    $text=[regex]::Replace($text,'(?i)(?<!\p{L})(?:mm|мм)(?!\p{L})',(Get-LengthSymbol))
    return $text.Replace(':0.#}',':0.###}')
}
function New-LengthLabel([string]$Source) {
    $label=New-Label (Get-LengthMessage $Source)
    if(-not $state.LengthLabels){$state.LengthLabels=New-Object 'Collections.Generic.List[object]'}
    $state.LengthLabels.Add([pscustomobject]@{Control=$label;Source=$Source})
    return $label
}
function Update-LengthLabels {
    foreach($entry in $state.LengthLabels){$entry.Control.Text=Get-LengthMessage $entry.Source}
}
function Initialize-LengthFields {
    $state.LengthUnit='mm';$state.UpdatingUnits=$false;$state.LengthFields=@{}
    foreach($name in @('WidthMm','HeightMm','LeftMm','TopMm','PreviewLeft','PreviewTop','PreviewWidth','PreviewHeight','TargetPatch')){
        $control=$ui[$name]
        if($control){
            $state.LengthFields[$control]=[pscustomobject]@{
                Millimeters=[decimal]$control.Value;Display=[decimal]$control.Value
                Minimum=[decimal]$control.Minimum;Maximum=[decimal]$control.Maximum
                Increment=[decimal]$control.Increment;Decimals=[int]$control.DecimalPlaces
            }
        }
    }
}
function Get-LengthMm([Windows.Forms.NumericUpDown]$Control) {
    if(-not $state.LengthFields -or -not $state.LengthFields.ContainsKey($Control)){return [decimal]$Control.Value}
    $entry=$state.LengthFields[$Control]
    if(-not $state.UpdatingUnits -and $entry.Display -ne $Control.Value){
        $entry.Millimeters=[decimal]$Control.Value*(Get-LengthFactor)
        $entry.Display=[decimal]$Control.Value
    }
    return [decimal]$entry.Millimeters
}
function Set-LengthMm([Windows.Forms.NumericUpDown]$Control,[decimal]$ValueMm) {
    if(-not $state.LengthFields -or -not $state.LengthFields.ContainsKey($Control)){$Control.Value=$ValueMm;return}
    $entry=$state.LengthFields[$Control]
    $entry.Millimeters=[math]::Min($entry.Maximum,[math]::Max($entry.Minimum,$ValueMm))
    $entry.Display=$entry.Millimeters/(Get-LengthFactor)
    $Control.Value=$entry.Display
    $entry.Display=[decimal]$Control.Value
}
function Set-LengthUnit([string]$unit) {
    if($unit -notin @('mm','in') -or -not $state.LengthFields){return}
    if($state.LengthUnit -eq $unit){Update-LengthLabels;return}
    foreach($control in @($state.LengthFields.Keys)){[void](Get-LengthMm $control)}
    $ready=$state.Ready;$sync=$state.Preview.Sync
    $state.Ready=$false;$state.Preview.Sync=$true;$state.UpdatingUnits=$true
    try{
        $state.LengthUnit=$unit;$factor=Get-LengthFactor
        foreach($control in @($state.LengthFields.Keys)){
            $entry=$state.LengthFields[$control]
            # Widen first so changing units cannot clamp a saved physical measurement.
            $control.Minimum=0;$control.Maximum=[math]::Max($control.Maximum,$entry.Maximum)
            $control.DecimalPlaces=$(if($unit -eq 'in'){[math]::Max(4,$entry.Decimals+2)}else{$entry.Decimals})
            $control.Maximum=$entry.Maximum/$factor;$control.Minimum=$entry.Minimum/$factor
            $control.Increment=$(if($unit -eq 'in'){[decimal]0.01}else{$entry.Increment})
            Set-LengthMm $control $entry.Millimeters
        }
        Update-LengthLabels
    }finally{$state.UpdatingUnits=$false;$state.Preview.Sync=$sync;$state.Ready=$ready}
    Update-Summary
    if($state.Preview.Pose -and -not $state.Preview.Pending){Update-PreviewNumbers}
    $ui.PreviewCanvas.Invalidate()
}

function New-Label([string]$Text) {
    $label = New-Object Windows.Forms.Label
    $label.Text=$Text; $label.AutoSize=$true; $label.Anchor='Left'
    $label.Margin=New-Object Windows.Forms.Padding(3,5,8,5)
    return $label
}
function New-Text {
    $box=New-Object Windows.Forms.TextBox; $box.Dock='Fill'
    $box.Margin=New-Object Windows.Forms.Padding(3,3,3,3)
    return $box
}
function New-Combo([bool]$Editable=$false) {
    $box=New-Object Windows.Forms.ComboBox; $box.Dock='Fill'
    $box.Margin=New-Object Windows.Forms.Padding(3,3,3,3)
    $box.DropDownStyle=$(if($Editable){'DropDown'}else{'DropDownList'})
    $box.DisplayMember='Label'; $box.ValueMember='Value'
    $box.Add_DropDown({
        param($sender,$eventArgs)
        $width=$sender.Width
        foreach($item in $sender.Items){$width=[math]::Max($width,[Windows.Forms.TextRenderer]::MeasureText($sender.GetItemText($item),$sender.Font).Width+28)}
        $sender.DropDownWidth=[math]::Min($width,[Windows.Forms.Screen]::FromControl($sender).WorkingArea.Width-40)
    })
    return $box
}
function New-Number([decimal]$Min,[decimal]$Max,[decimal]$Value,[int]$Decimals=0) {
    $box=New-Object Windows.Forms.NumericUpDown
    $box.Minimum=$Min; $box.Maximum=$Max; $box.DecimalPlaces=$Decimals; $box.Value=$Value
    $box.Width=110; $box.Anchor='Left'; $box.Margin=New-Object Windows.Forms.Padding(3,3,3,3)
    return $box
}
function Resize-VirageButton([Windows.Forms.ButtonBase]$Button) {
    $probe=New-Object Windows.Forms.TextBox
    try{
        $probe.Font=$Button.Font
        $Button.Height=$probe.PreferredHeight
        $textSize=[Windows.Forms.TextRenderer]::MeasureText($Button.Text,$Button.Font)
        $Button.Width=[math]::Max(90,$textSize.Width+$Button.Font.Height+$Button.Padding.Horizontal)
    }finally{$probe.Dispose()}
}
function New-Button([string]$Text) {
    $button=New-Object VirageRIP.ThemedButton
    $button.AutoSize=$false;$button.MinimumSize=New-Object Drawing.Size(90,0)
    $button.Margin=New-Object Windows.Forms.Padding(3);$button.Anchor='Left'
    $button.Add_FontChanged({param($sender,$eventArgs) Resize-VirageButton $sender})
    $button.Add_TextChanged({param($sender,$eventArgs) Resize-VirageButton $sender})
    $button.Text=$Text;Resize-VirageButton $button
    return $button
}
function New-Flow {
    $flow=New-Object Windows.Forms.FlowLayoutPanel
    $flow.AutoSize=$true; $flow.Dock='Fill'; $flow.WrapContents=$true
    $flow.Margin=New-Object Windows.Forms.Padding(0)
    return $flow
}
function Add-Tab([string]$Title) {
    $page=New-Object Windows.Forms.TabPage
    $page.Text=$Title; $page.Padding=New-Object Windows.Forms.Padding(10); $page.AutoScroll=$true
    $body=New-Object Windows.Forms.TableLayoutPanel
    $body.ColumnCount=1; $body.RowCount=0; $body.AutoSize=$true; $body.Dock='Top'
    [void]$body.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    $page.Controls.Add($body); $ui.Tabs.TabPages.Add($page)
    return [pscustomobject]@{Page=$page; Body=$body}
}
function Add-Section($Tab,[string]$Title,[int]$Column=0) {
    $group=New-Object Windows.Forms.GroupBox; $group.Text=$Title; $group.AutoSize=$true; $group.Dock='Fill'
    $group.Padding=New-Object Windows.Forms.Padding(12,22,12,8)
    $group.Margin=New-Object Windows.Forms.Padding(0,0,0,8)
    $table=New-Object Windows.Forms.TableLayoutPanel
    $table.ColumnCount=3; $table.RowCount=0; $table.AutoSize=$true; $table.Dock='Top'
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',190)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
    $group.Controls.Add($table)
    if($Column -eq 0){
        $Tab.Body.RowCount++
        [void]$Tab.Body.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
    }
    $Tab.Body.Controls.Add($group,$Column,($Tab.Body.RowCount-1))
    if($Tab.Page -ne $ui.LogTab.Page){$script:editors.Add($group)}
    return [pscustomobject]@{Group=$group; Table=$table}
}
function Add-Row($Section,[string]$Label,[Windows.Forms.Control]$Control,[Windows.Forms.Control]$Button=$null) {
    $table=$Section.Table; $row=$table.RowCount; $table.RowCount++
    [void]$table.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
    $caption=New-Label $Label;$caption.MaximumSize=New-Object Drawing.Size(180,0);$table.Controls.Add($caption,0,$row); $table.Controls.Add($Control,1,$row)
    if($Button){$table.Controls.Add($Button,2,$row)}else{$table.SetColumnSpan($Control,2)}
}
function Add-Note($Section,[string]$Text) {
    $label=New-Label $Text; $label.ForeColor=(Get-VirageThemeColor 'Muted')
    $label.MaximumSize=New-Object Drawing.Size(830,0)
    $row=$Section.Table.RowCount; $Section.Table.RowCount++
    [void]$Section.Table.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
    $Section.Table.Controls.Add($label,0,$row); $Section.Table.SetColumnSpan($label,3)
    return $label
}
function Add-WideControl($Section,$Control) {
    $row=$Section.Table.RowCount;$Section.Table.RowCount++
    [void]$Section.Table.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
    $Section.Table.Controls.Add($Control,0,$row);$Section.Table.SetColumnSpan($Control,3)
}
function Get-ActiveCurveCount {
    if(-not $ui.Curves[0].Text.Trim()){return 0}
    if(-not $ui.Curves[1].Text.Trim()){return 1}
    if(-not $ui.Curves[2].Text.Trim()){return 2}
    return 3
}
function Set-BlendGroup([int]$Group,[int[]]$Values) {
    $state.UpdatingBlend=$true
    try{
        for($k=0;$k -lt 3;$k++){
            $value=$Values[$k]
            if($Group -eq 0){$ui.AllWeights[$k].Value=$value;$ui.AllSliders[$k].Value=$value}
            else{$ui.Weights[$k][$Group-1].Value=$value;$ui.WeightSliders[$k][$Group-1].Value=$value}
        }
        $state.BlendCache[$Group]=[int[]]@($Values)
    }finally{$state.UpdatingBlend=$false}
}
function Change-Blend([int]$Group,[int]$Index,[int]$Value) {
    if($state.UpdatingBlend){return}
    $active=Get-ActiveCurveCount
    if($active -eq 0 -or $Index -ge $active){Update-CurveActivity;return}
    $values=Set-VirageBlendWeight $state.BlendCache[$Group] $Index $Value $active
    Set-BlendGroup $Group $values;Update-Summary
}
function Update-CurveActivity {
    if(-not $state.Ready -or $state.UpdatingBlend){return}
    $active=Get-ActiveCurveCount
    for($group=0;$group -lt 4;$group++){
        $values=$(if($active -eq 0){[int[]]@(100,0,0)}else{Get-VirageNormalizedBlend $state.BlendCache[$group] $active})
        Set-BlendGroup $group $values
        for($k=0;$k -lt 3;$k++){
            $enabled=$k -lt $active
            if($group -eq 0){$ui.AllWeights[$k].Enabled=$enabled;$ui.AllSliders[$k].Enabled=$enabled}
            else{$ui.Weights[$k][$group-1].Enabled=$enabled;$ui.WeightSliders[$k][$group-1].Enabled=$enabled}
        }
    }
    for($k=0;$k -lt 3;$k++){
        $enabled=$k -eq 0 -or $active -ge $k
        $hasPath=[bool]$ui.Curves[$k].Text.Trim()
        $ui.Curves[$k].Enabled=$enabled
        $ui.CurveBrowse[$k].Enabled=$enabled
        $ui.CurvePreview[$k].Enabled=$enabled -and $hasPath
        $ui.CurveClear[$k].Enabled=$hasPath
    }
    foreach($presetButton in $ui.BlendPresets){
        $required=($presetButton.Tag -ne 0).Count
        $presetButton.Enabled=$active -ge $required
    }
    Update-Summary
}
function Update-BlendVisibility {
    $ui.AllTonePanel.Visible=-not $ui.SplitTone.Checked;$ui.SplitTonePanel.Visible=$ui.SplitTone.Checked
    Update-Summary
}
function Add-BlendSlider($Table,[int]$Row,[int]$Group,[int]$Index) {
    $Table.Controls.Add((New-Label ((Get-VirageText 'Профиль ')+($Index+1))),0,$Row)
    $slider=New-Object Windows.Forms.TrackBar;$slider.Minimum=0;$slider.Maximum=100;$slider.SmallChange=1;$slider.LargeChange=5
    $slider.TickStyle='None';$slider.AutoSize=$false;$slider.Height=30;$slider.Dock='Fill';$slider.Margin=New-Object Windows.Forms.Padding(0,3,0,3)
    $number=New-Number 0 100 $(if($Index -eq 0){100}else{0});$number.Width=58
    $tag=[pscustomobject]@{Group=$Group;Index=$Index};$slider.Tag=$tag;$number.Tag=$tag
    $slider.Add_ValueChanged({param($sender,$eventArgs) Change-Blend $sender.Tag.Group $sender.Tag.Index ([int]$sender.Value)})
    $number.Add_ValueChanged({param($sender,$eventArgs) Change-Blend $sender.Tag.Group $sender.Tag.Index ([int]$sender.Value)})
    $Table.Controls.Add($slider,1,$Row);$Table.Controls.Add($number,2,$Row)
    if($Group -eq 0){$ui.AllSliders[$Index]=$slider;$ui.AllWeights[$Index]=$number}
    else{$ui.WeightSliders[$Index][$Group-1]=$slider;$ui.Weights[$Index][$Group-1]=$number}
}
function New-BlendTable {
    $table=New-Object Windows.Forms.TableLayoutPanel;$table.ColumnCount=3;$table.RowCount=3;$table.AutoSize=$true;$table.Dock='Top'
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',90)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',64)))
    return $table
}
function Get-Choice($Control) {
    if($Control -eq $ui.Orientation -and $ui.OrientationChoices){
        foreach($radio in $ui.OrientationChoices.Values){if($radio.Checked){return [string]$radio.Tag}}
        return 'portrait'
    }
    if($null -ne $Control.SelectedItem -and $Control.SelectedItem.PSObject.Properties['Value']){return [string]$Control.SelectedItem.Value}
    return [string]$Control.Text
}
function Set-Choices($Control,[object[]]$Values,[string]$Preferred='') {
    $previous=Get-Choice $Control; $Control.BeginUpdate()
    try {
        $Control.Items.Clear()
        foreach($item in $Values){
            if($item -is [string]){$item=[pscustomobject]@{Value=$item; Label=$item}}
            if($Control -ne $ui.Language -and $item.PSObject.Properties['Label']){
                $binding=Get-VirageTextBinding ([string]$item.Label)
                if($item.PSObject.Properties['TextBinding']){$item.TextBinding=$binding}
                else{$item|Add-Member -NotePropertyName TextBinding -NotePropertyValue $binding}
            }
            [void]$Control.Items.Add($item)
        }
        $chosen=-1
        foreach($wanted in @($previous,$Preferred)){
            if(-not $wanted){continue}
            for($i=0;$i -lt $Control.Items.Count;$i++){if($Control.Items[$i].Value -eq $wanted){$chosen=$i;break}}
            if($chosen -ge 0){break}
        }
        if($chosen -lt 0 -and $Control.Items.Count){$chosen=0}
        $Control.SelectedIndex=$chosen
    }finally{$Control.EndUpdate()}
}
function New-DiagnosticText {
    $box=New-Object Windows.Forms.RichTextBox
    $box.Dock='Fill';$box.ReadOnly=$true;$box.DetectUrls=$false;$box.WordWrap=$true
    $box.ScrollBars='Vertical';$box.Font=[Drawing.Font]::new('Consolas',9)
    $box.Margin=[Windows.Forms.Padding]::new(3)
    return $box
}

function Get-DiagnosticColors {
    $palette=$script:viragePalette
    $dark=$palette.Mode -eq 'dark'
    if($state.DiagnosticColors -and $state.DiagnosticColors.Mode -eq $palette.Mode){return $state.DiagnosticColors}
    $contrast=$palette.Mode -eq 'contrast'
    $state.DiagnosticColors=@{
        Mode=$palette.Mode
        Default=$palette.FieldText;Muted=$palette.Muted
        Error=$palette.Error;Warning=$palette.Warning;Success=$palette.Success
        Key=if($contrast){$palette.FieldText}else{[Drawing.ColorTranslator]::FromHtml($(if($dark){'#9ACDFF'}else{'#15568E'}))}
        Value=if($contrast){$palette.FieldText}else{[Drawing.ColorTranslator]::FromHtml($(if($dark){'#AFDEBF'}else{'#25634A'}))}
        Program=if($contrast){$palette.FieldText}else{[Drawing.ColorTranslator]::FromHtml($(if($dark){'#FFBC76'}else{'#944600'}))}
    }
    return $state.DiagnosticColors
}

function Set-VirageCommand([string]$Text) {
    $box=$ui.Command
    $colors=Get-DiagnosticColors
    $box.Text=$Text
    if(-not $Text){return}
    $box.SelectAll();$box.SelectionColor=$colors.Default
    $box.SelectionIndent=6;$box.SelectionHangingIndent=14

    $parseErrors=$null
    $program=$true
    foreach($token in [Management.Automation.PSParser]::Tokenize($Text,[ref]$parseErrors)){
        if($token.Type -eq 'Operator'){$color=$colors.Muted}
        elseif($program){$color=$colors.Program;$program=$false}
        elseif($token.Content -match '^--[a-z][a-z0-9-]*$'){$color=$colors.Key}
        else{$color=$colors.Value}
        $box.Select($token.Start,$token.Length);$box.SelectionColor=$color
    }
    $box.Select(0,0);$box.ScrollToCaret()
}

function Clear-VirageLog {
    $state.DiagnosticLog=New-Object 'Collections.Generic.Queue[object]'
    $state.DiagnosticLogLength=0
    $ui.Log.Clear()
}

function Add-DiagnosticLogEntry($Entry,$Colors) {
    $box=$ui.Log
    $box.Select($box.TextLength,0)
    $box.SelectionColor=$Colors.Muted
    $box.AppendText($Entry.Stamp)
    $box.SelectionColor=$Colors[$Entry.Role]
    $box.AppendText($Entry.Text+"`n")
}

function Add-Log([string]$Text,[ValidateSet('Default','Key','Error','Warning','Success','Value')][string]$Role='Default') {
    if([string]::IsNullOrWhiteSpace($Text)){return}
    if(-not $state.ContainsKey('DiagnosticLog')){Clear-VirageLog}
    $colors=Get-DiagnosticColors
    $box=$ui.Log
    $followsTail=$box.SelectionLength -eq 0 -and $box.SelectionStart -eq $box.TextLength
    $selectionStart=$box.SelectionStart;$selectionLength=$box.SelectionLength
    $removed=0
    $stamp=[datetime]::Now.ToString('HH:mm:ss')+'   '

    foreach($line in ([regex]::Split($Text.TrimEnd([char]13,[char]10),'\r\n|\n|\r'))){
        $kind=$Role
        if($kind -eq 'Default'){
            $kind=switch -Regex ($line){
                '^(?:warning\b|(?:virage-print|gutenprint|TIFF):\s*warning\b)' {'Warning';break}
                '^(?:error\b|(?:virage-print|gutenprint|TIFF):\s*(?:error|failed|cannot|invalid)\b)' {'Error';break}
                '^(?:LAYOUT|RASTER|PROFILE|STREAM|TIMING|VIRAGE_SPOOL_JOB)\b' {'Key';break}
                default {'Default'}
            }
        }
        $message=$line
        if($message.Length -gt 131000){$message=$message.Substring(0,131000)+'…'}
        $entry=@{Stamp=$stamp;Text=$message;Role=$kind;Length=($stamp.Length+$message.Length+1)}
        $state.DiagnosticLog.Enqueue($entry)
        $state.DiagnosticLogLength+=$entry.Length
        Add-DiagnosticLogEntry $entry $colors
    }
    if($state.DiagnosticLogLength -gt 131072){
        while($state.DiagnosticLogLength -gt 98304 -and $state.DiagnosticLog.Count -gt 1){
            $old=$state.DiagnosticLog.Dequeue()
            $state.DiagnosticLogLength-=$old.Length;$removed+=$old.Length
        }
        if($removed){
            $box.ReadOnly=$false
            try{$box.Select(0,$removed);$box.SelectedText=''}finally{$box.ReadOnly=$true}
        }
    }
    if($followsTail){$box.Select($box.TextLength,0);$box.ScrollToCaret()}
    else{$box.Select([math]::Max(0,$selectionStart-$removed),$selectionLength)}
}

function Update-DiagnosticTextTheme {
    if($state.DiagnosticPaletteMode -eq $script:viragePalette.Mode){return}
    $state.DiagnosticPaletteMode=$script:viragePalette.Mode
    Set-VirageCommand $ui.Command.Text
    if(-not $state.ContainsKey('DiagnosticLog')){return}
    $colors=Get-DiagnosticColors
    $box=$ui.Log
    $selectionStart=$box.SelectionStart;$selectionLength=$box.SelectionLength
    $box.Clear()
    foreach($entry in $state.DiagnosticLog){Add-DiagnosticLogEntry $entry $colors}
    $box.Select($selectionStart,$selectionLength)
    $box.ScrollToCaret()
}
function Update-VirageStatus {
    foreach($entry in @(
        @{Control=$ui.Status;Notice=$state.StatusNotice},
        @{Control=$ui.ConnectionStatus;Notice=$state.ConnectionNotice}
    )){
        if(-not $entry.Control -or -not $entry.Notice){continue}
        $notice=$entry.Notice
        $text=Get-VirageText $notice.Message
        if($notice.Values.Count){$text=$text -f $notice.Values}
        if($entry.Control.Text -cne $text){
            $entry.Control.Text=$text
            if($entry.Control -eq $ui.Status){$toolTip.SetToolTip($ui.Status,$text)}
        }
        $entry.Control.ForeColor=Get-VirageThemeColor $notice.Role
    }
}
function Set-VirageStatus {
    param([string]$Message,[string]$Role='Muted',[object[]]$Values=@(),[switch]$Connection)
    $notice=@{Message=$Message;Role=$Role;Values=$Values}
    if($Connection){$state.ConnectionNotice=$notice}
    if(-not $Connection -or (-not $state.Busy -and -not $state.DeviceTask)){
        $state.StatusNotice=$notice
    }
    Update-VirageStatus
}
function Show-Problem([string]$Message) {
    Set-VirageStatus $Message -Role Error
    Add-Log ((Get-VirageText 'Ошибка: ')+$Message) -Role Error
    if(-not $SelfTest){[void][Windows.Forms.MessageBox]::Show($ui.Form,$Message,'VirageRIP Light','OK','Warning')}
}
function Update-Summary {
    if(-not $state.Ready){return}
    $mode=$(if($ui.ModeSingle.Checked){(Get-VirageText 'Один канал: ')+(Get-Choice $ui.CalSlot)}elseif($ui.ModeChart.Checked){(Get-VirageText 'RGB-таблица каналов')}else{(Get-VirageText 'Профильная печать')})
    $ui.ModeCaption.Text=Get-VirageText 'Режим: '
    $ui.ModeSummary.Text=$mode
    if($ui.ModeSingle.Checked){
        $ui.JobModeSample.Mode=1
        $ui.JobModeHint.Text=Get-VirageText 'Одна краска из поля «Канал». Используйте серую шкалу линеаризации или RGB TIFF с тоном в G.'
    }elseif($ui.ModeChart.Checked){
        $ui.JobModeSample.Mode=2
        $ui.JobModeHint.Text=Get-VirageText 'RGB-мишень для проверки чернил. R и B выбирают канал, G задаёт подачу. Мишень можно создать ниже.'
    }else{
        $ui.JobModeSample.Mode=0
        $ui.JobModeHint.Text=Get-VirageText 'Печать чёрно-белых фотографий. Кривые профиля распределяют тон изображения по чернилам.'
    }
    Update-ModeSummaryTheme
    $ui.CalSlot.Enabled=$ui.ModeSingle.Checked; $ui.CalLimit.Enabled=-not $ui.ModeProfile.Checked
    $ui.Start.Text=$(if((Get-Choice $ui.Transport) -eq 'File'){(Get-VirageText 'Сформировать PRN')}elseif($ui.ModeProfile.Checked){(Get-VirageText 'Печатать')}else{(Get-VirageText 'Печатать калибровку')})
    $ui.CustomSize.Enabled=(Get-Choice $ui.Page) -eq 'Custom'; $ui.PositionFields.Enabled=$ui.Position.Checked
    $id=Get-Choice $ui.Page
    if($papers.ContainsKey($id) -and $papers[$id].Width -gt 0 -and $papers[$id].Height -gt 0){
        $ui.PaperInfo.Text=(Get-LengthMessage '{0} · {1:0.#} × {2:0.#} мм') -f $papers[$id].Label,($papers[$id].Width*25.4/72/(Get-LengthFactor)),($papers[$id].Height*25.4/72/(Get-LengthFactor))
    }else{$ui.PaperInfo.Text=(Get-VirageText 'Размер листа проверяется RIP перед отправкой.')}
    Request-PreviewUpdate
}
function Initialize-AdvancedPrintControls($Tab) {
    $section=Add-Section $Tab (Get-VirageText 'Расширенные параметры печати') 1
    $section.Group.Margin=[Windows.Forms.Padding]::new(6,0,0,8)
    $section.Group.Anchor='Left,Top,Right'
    $section.Table.ColumnStyles[0].Width=174
    $ui.AdvancedPrintGroup=$section.Group
    $ui.AdvancedPrintControls=[ordered]@{}
    $state.AdvancedByModel=@{}
    $settings=[ordered]@{
        PageDryTime='Сушка после страницы'
        ScanDryTime='Сушка после прохода'
        ScanMinDryTime='Минимальная сушка после прохода'
        PlatenGap='Зазор печатающей головки'
        PaperThickness='Толщина бумаги'
        VacuumIntensity='Вакуумный прижим'
        FeedAdjustment='Коррекция подачи бумаги'
        Weave='Чередование проходов'
        BandEnhancement='Дополнительные проходы'
    }
    foreach($name in $settings.Keys){
        $combo=New-Combo
        $combo.Tag=$name
        Add-Row $section (Get-VirageText $settings[$name]) $combo
        $label=$section.Table.GetControlFromPosition(0,$section.Table.RowCount-1)
        $ui.AdvancedPrintControls[$name]=[pscustomobject]@{Combo=$combo;Label=$label}
        $combo.Add_SelectedIndexChanged({
            param($sender,$eventArgs)
            if(-not $state.Ready -or -not $state.Capabilities){return}
            $driver=$state.Capabilities.Driver
            if(-not $state.AdvancedByModel.ContainsKey($driver)){$state.AdvancedByModel[$driver]=@{}}
            $selected=Get-Choice $sender
            if($selected -and $selected -ne 'default'){$state.AdvancedByModel[$driver][$sender.Tag]=$selected}
            else{$state.AdvancedByModel[$driver].Remove($sender.Tag)}
        })
    }
    $ui.AdvancedPrintGroup.Visible=$false
}

function Update-AdvancedPrintControls($Capabilities) {
    $overrides=$state.AdvancedByModel[$Capabilities.Driver]
    $ui.AdvancedPrintGroup.SuspendLayout()
    try{
        foreach($name in $ui.AdvancedPrintControls.Keys){
            $field=$ui.AdvancedPrintControls[$name]
            $available=$Capabilities.Advanced.ContainsKey($name)
            $field.Combo.Visible=$field.Label.Visible=$available
            if(-not $available){continue}
            $choices=@([pscustomobject]@{Value='default';Label=(Get-VirageText 'По настройкам бумаги / принтера')})
            $choices+=@($Capabilities.Advanced[$name] | ForEach-Object {
                $label=if($name -in @('PlatenGap','VacuumIntensity','FeedAdjustment') -and $_.Label -match '^\d+$'){
                    (Get-VirageText 'Код ') + $_.Label
                }else{Get-VirageText $_.Label}
                [pscustomobject]@{Value=$_.Value;Label=$label}
            })
            $preferred=if($overrides -and $overrides.ContainsKey($name)){$overrides[$name]}else{'default'}
            $field.Combo.SelectedIndex=-1
            Set-Choices $field.Combo $choices $preferred
        }
        $ui.AdvancedPrintGroup.Visible=$Capabilities.Advanced.Count -gt 0
    }finally{$ui.AdvancedPrintGroup.ResumeLayout($true)}
}

function Get-AdvancedPrintSettings {
    $advanced=@{}
    if($state.Capabilities -and $state.Capabilities.PSObject.Properties['Advanced']){
        foreach($name in $state.Capabilities.Advanced.Keys){
            $value=Get-Choice $ui.AdvancedPrintControls[$name].Combo
            if($value -and $value -ne 'default'){$advanced[$name]=$value}
        }
    }
    return $advanced
}

function Update-FixedDropControls([string]$Preferred='') {
    $driver=Get-Choice $ui.Model
    $resolution=Get-Choice $ui.Resolution
    $algorithm=Get-Choice $ui.Dither
    $choices=@()
    if($state.Capabilities -and $driver -and $resolution -and $algorithm -in @('Ordered','OrderedNew','EvenTone','HybridEvenTone')){
        try{$choices=@(Get-VirageFixedDropChoices $runtime $driver $resolution $algorithm)}
        catch{Add-Log $_.Exception.Message}
    }
    if($choices.Count -lt 2){
        $ui.DropCode.Tag=$null
        $ui.FixedDrop.Checked=$false
        $ui.FixedDropPanel.Visible=$false
        return
    }
    $previous=Get-Choice $ui.DropCode
    $key=$driver+'|'+$resolution
    if($ui.DropCode.Tag -ne $key -or $Preferred){
        $ui.DropCode.Items.Clear()
        if(-not $Preferred){$Preferred=$choices[-1].Value}
        Set-Choices $ui.DropCode $choices $Preferred
        if($previous -ne (Get-Choice $ui.DropCode) -or $ui.DropCode.Tag -ne $key){$ui.FixedDrop.Checked=$false}
        $ui.DropCode.Tag=$key
    }
    $ui.FixedDropPanel.Visible=$true
}
function Refresh-Capabilities([string]$PreferredBlack='') {
    if($state.Busy){return}
    $ready=$state.Ready; $state.Ready=$false; $ui.Form.UseWaitCursor=$true; $state.Capabilities=$null
    try {
        $driver=Get-Choice $ui.Model
        $black=if($PreferredBlack){$PreferredBlack}else{Get-Choice $ui.Black}
        if($ready){Set-VirageStatus 'Загрузка параметров модели {0}…' -Values @($ui.Model.Text)}
        $caps=Get-VirageCapabilities $runtime $driver $black
        $blackLabels=@{Installed=(Get-VirageText 'Установленный чёрный');Photo=(Get-VirageText 'Photo Black');Matte=(Get-VirageText 'Matte Black')}
        $blackChoices=@($caps.BlackPositions | ForEach-Object {[pscustomobject]@{Value=$_;Label=$blackLabels[$_]}})
        if((Get-Choice $ui.Black) -ne $caps.Black){$ui.Black.SelectedIndex=-1}
        Set-Choices $ui.Black $blackChoices $caps.Black
        $ui.Black.Visible=$ui.BlackLabel.Visible=$caps.BlackPositions.Count -gt 1
        $resolutions=@($caps.Options.Resolution | ForEach-Object {
            $id=$_; $label=$id
            if($id -match '^(\d+)(?:x(\d+))?'){$y=$(if($Matches[2]){$Matches[2]}else{$Matches[1]});$label=$Matches[1]+' × '+$y+' DPI  ['+$id+']'}
            [pscustomobject]@{Value=$id;Label=$label}
        })
        Set-Choices $ui.Resolution $resolutions '2880x1440sw'
        $labels=@{Plain=(Get-VirageText 'Обычная (Plain)');Matte=(Get-VirageText 'Матовая (Matte)');MatteHeavy=(Get-VirageText 'Плотная матовая (MatteHeavy)');Photo=(Get-VirageText 'Фотобумага (Photo)');GlossyPhoto=(Get-VirageText 'Глянцевая (GlossyPhoto)');Semigloss=(Get-VirageText 'Полуглянцевая (Semigloss)')}
        Set-Choices $ui.Media @($caps.Options.MediaType | ForEach-Object {[pscustomobject]@{Value=$_;Label=$(if($labels.ContainsKey($_)){$labels[$_]}else{$_})}}) 'Plain'
        $labels=$caps.FeedLabels
        Set-Choices $ui.Slot @($caps.Options.InputSlot | ForEach-Object {[pscustomobject]@{Value=$_;Label=$(if($labels.ContainsKey($_)){Get-VirageText $labels[$_]}else{$_})}}) 'Standard'
        Set-Choices $ui.Dither @($caps.Options.DitherAlgorithm) 'Ordered'
        Set-Choices $ui.Direction @($caps.Options.PrintingDirection | ForEach-Object {[pscustomobject]@{Value=$_;Label=$(if($_ -eq 'Unidirectional'){(Get-VirageText 'В одну сторону')}else{(Get-VirageText 'В обе стороны')})}}) 'Unidirectional'
        Set-Choices $ui.Page @($caps.Pages | ForEach-Object {if($papers.ContainsKey($_)){[pscustomobject]@{Value=$_;Label=$papers[$_].Label}}else{$_}}) 'A4'
        Set-Choices $ui.CalSlot @($caps.Slots) 'K'
        $ui.RasterDepth.Enabled=$caps.RasterDepthSupported
        if(-not $caps.RasterDepthSupported){$ui.RasterDepth.SelectedIndex=0}
        $ui.DepthHint.Text=$(if($caps.RasterDepthSupported){(Get-VirageText '16 бит сохраняет точность исходника. Перевод в 8 бит уменьшает её построчно.')}else{(Get-VirageText 'Сейчас — как в файле. Ручные 8/16 бит станут доступны после пересборки RIP.')})
        Update-AdvancedPrintControls $caps
        $state.Capabilities=$caps
        Update-FixedDropControls
        Set-VirageStatus 'Модель {0} · Параметры загружены' -Values @($ui.Model.Text)
        Add-Log ((Get-VirageText 'Модель: ')+$driver+(Get-VirageText '; разрешений: ')+$caps.Options.Resolution.Count+(Get-VirageText '; физических подач: ')+$caps.Options.InputSlot.Count)
    }catch{Show-Problem $_.Exception.Message}
    finally{$state.Ready=$ready;$ui.Form.UseWaitCursor=$false;$ui.Start.Enabled=$null -ne $state.Capabilities;Update-Summary}
}
function Get-UiSettings {
    $weights=@();$toneWeights=@()
    for($k=0;$k -lt 3;$k++){
        $toneWeights+=,@($ui.Weights[$k]|ForEach-Object{[int]$_.Value})
        $weights+=,$(if($ui.SplitTone.Checked){@($toneWeights[$k])}else{@([int]$ui.AllWeights[$k].Value,[int]$ui.AllWeights[$k].Value,[int]$ui.AllWeights[$k].Value)})
    }
    $active=Get-ActiveCurveCount
    $crop=@()
    if(@($state.Preview.Crop).Count -eq 4 -and (Test-Path -LiteralPath $ui.Input.Text.Trim() -PathType Leaf)){
        $source=Get-Item -LiteralPath $ui.Input.Text.Trim()
        $stamp=$source.FullName+'|'+$source.Length+'|'+$source.LastWriteTimeUtc.Ticks
        if($state.Preview.CropSource -eq $stamp){$crop=@($state.Preview.Crop)}
    }
    return @{
        Flip=$ui.Flip.Checked;ViewTurned=(Get-PreviewPageTurn);Crop=$crop;CropSource=$state.Preview.CropSource
        ViewCoordinates=([bool]$state.Capabilities.ViewCoordinatesSupported -and -not $state.Preview.LegacyFeedPosition)
        Language=(Get-VirageLanguage);LengthUnit=$state.LengthUnit;Driver=(Get-Choice $ui.Model);Black=(Get-Choice $ui.Black);Resolution=(Get-Choice $ui.Resolution);Media=(Get-Choice $ui.Media);Slot=(Get-Choice $ui.Slot)
        Page=(Get-Choice $ui.Page);RasterDepth=(Get-Choice $ui.RasterDepth);Dither=(Get-Choice $ui.Dither);Direction=(Get-Choice $ui.Direction);Input=$ui.Input.Text.Trim();Output=$ui.Output.Text.Trim()
        FixedDrop=$(if($ui.DropCode.Tag -and $ui.FixedDrop.Checked){Get-Choice $ui.DropCode}else{''})
        WidthMm=[double](Get-LengthMm $ui.WidthMm);HeightMm=[double](Get-LengthMm $ui.HeightMm);Dpi=[double]$ui.Dpi.Value;Copies=[int]$ui.Copies.Value
        StretchPage=($state.Preview.StretchPage -and $state.Capabilities.StretchPageSupported -and -not $ui.Fit.Checked -and -not $ui.Position.Checked)
        Orientation=(Get-Choice $ui.Orientation);Fit=$ui.Fit.Checked;Rotation=(Get-Choice $ui.Rotation);Position=($ui.Position.Checked -and -not $ui.Fit.Checked);LeftMm=[double](Get-LengthMm $ui.LeftMm);TopMm=[double](Get-LengthMm $ui.TopMm)
        Mode=$(if($ui.ModeSingle.Checked){'Single'}elseif($ui.ModeChart.Checked){'Chart'}else{'Profile'});CalSlot=(Get-Choice $ui.CalSlot);CalLimit=[int]$ui.CalLimit.Value
        Curves=@(for($k=0;$k -lt 3;$k++){if($k -lt $active){$ui.Curves[$k].Text.Trim()}else{''}});Weights=$weights
        SplitTone=$ui.SplitTone.Checked;AllWeights=@($ui.AllWeights|ForEach-Object{[int]$_.Value});ToneWeights=$toneWeights
        Gamma=[int]$ui.Gamma.Value;Limit=[int]$ui.Limit.Value
        Advanced=(Get-AdvancedPrintSettings)
        Transport=(Get-Choice $ui.Transport);Host=$ui.HostBox.Text.Trim();Port=[int]$ui.Port.Value;Usb=(Get-Choice $ui.Usb);Queue=(Get-Choice $ui.Queue)
    }
}
function Save-UiSettings {
    if($SelfTest){return}
    try{
        $settings=Get-UiSettings
        $settings.AdvancedByModel=$state.AdvancedByModel
        [void][IO.Directory]::CreateDirectory((Split-Path $configPath -Parent))
        [IO.File]::WriteAllText(($configPath+'.tmp'),($settings|ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath ($configPath+'.tmp') -Destination $configPath -Force
    }catch{Add-Log ((Get-VirageText 'Настройки не сохранены: ')+$_.Exception.Message)}
}
function Restore-UiSettings {
    if($SelfTest -or -not(Test-Path -LiteralPath $configPath)){return}
    try{
        $saved=Get-Content -LiteralPath $configPath -Encoding UTF8 -Raw|ConvertFrom-Json
        if($saved.PSObject.Properties['AdvancedByModel'] -and $saved.AdvancedByModel){
            foreach($model in $saved.AdvancedByModel.PSObject.Properties){
                $overrides=@{}
                if($model.Value){
                    foreach($option in $model.Value.PSObject.Properties){
                        if($ui.AdvancedPrintControls.Contains($option.Name)){$overrides[$option.Name]=[string]$option.Value}
                    }
                }
                $state.AdvancedByModel[$model.Name]=$overrides
            }
        }
        if($saved.PSObject.Properties['Language']){
            $locale=Resolve-VirageLanguage ([string]$saved.Language)
            Set-VirageLanguage $locale
            for($i=0;$i -lt $ui.Language.Items.Count;$i++){if($ui.Language.Items[$i].Value -eq $locale){$ui.Language.SelectedIndex=$i;break}}
        }
        if($saved.PSObject.Properties['Driver']){
            for($i=0;$i -lt $ui.Model.Items.Count;$i++){
                if($ui.Model.Items[$i].Value -eq $saved.Driver){$ui.Model.SelectedIndex=$i;break}
            }
        }
        $savedBlack=if($saved.PSObject.Properties['Black']){[string]$saved.Black}else{''}
        Refresh-Capabilities $savedBlack
        if($saved.PSObject.Properties['Orientation'] -and $ui.OrientationChoices.Contains([string]$saved.Orientation)){
            $ui.OrientationChoices[[string]$saved.Orientation].Checked=$true
        }
        foreach($key in @('Resolution','Media','Slot','Page','RasterDepth','Dither','Direction','Rotation','Transport','CalSlot')){
            if($saved.PSObject.Properties[$key]){$ctrl=$ui[$key];for($i=0;$i -lt $ctrl.Items.Count;$i++){if($ctrl.Items[$i].Value -eq [string]$saved.$key){$ctrl.SelectedIndex=$i;break}}}
        }
        $savedDrop=if($saved.PSObject.Properties['FixedDrop']){[string]$saved.FixedDrop}else{''}
        Update-FixedDropControls $savedDrop
        $ui.FixedDrop.Checked=[bool]($savedDrop -and $ui.DropCode.Tag -eq ((Get-Choice $ui.Model)+'|'+(Get-Choice $ui.Resolution)) -and
            (Get-Choice $ui.DropCode) -eq $savedDrop)
        if($saved.PSObject.Properties['Crop'] -and @($saved.Crop).Count -eq 4 -and $saved.PSObject.Properties['CropSource']){$state.Preview.Crop=@($saved.Crop);$state.Preview.CropSource=[string]$saved.CropSource}
        foreach($key in @('Input','Output')){if($saved.PSObject.Properties[$key]){$ui[$key].Text=[string]$saved.$key}}
        foreach($pair in @(@('HostBox','Host'),@('Usb','Usb'),@('Queue','Queue'))){if($saved.PSObject.Properties[$pair[1]]){$ui[$pair[0]].Text=[string]$saved.($pair[1])}}
        foreach($key in @('WidthMm','HeightMm','Dpi','Copies','LeftMm','TopMm','Gamma','Limit','CalLimit','Port')){
            if($saved.PSObject.Properties[$key]){$ctrl=$ui[$key];$value=[decimal]$saved.$key;if($key -in @('WidthMm','HeightMm','LeftMm','TopMm')){Set-LengthMm $ctrl $value}else{$ctrl.Value=[math]::Min($ctrl.Maximum,[math]::Max($ctrl.Minimum,$value))}}
        }
        if($saved.PSObject.Properties['Flip']){$ui.Flip.Checked=[bool]$saved.Flip}
        # Normalize old conflicting preferences without toggling rotation through manual mode.
        if($saved.PSObject.Properties['Fit']){$ui.Fit.Checked=[bool]$saved.Fit}
        if($saved.PSObject.Properties['Position']){$ui.Position.Checked=([bool]$saved.Position -and -not $ui.Fit.Checked)}
        $state.Preview.StretchPage=$saved.PSObject.Properties['StretchPage'] -and $saved.StretchPage -and -not $ui.Fit.Checked -and -not $ui.Position.Checked
        $savedViewCoordinates=$saved.PSObject.Properties['ViewCoordinates'] -and $saved.ViewCoordinates
        $state.Preview.LegacyFeedPosition=$state.Capabilities.ViewCoordinatesSupported -and $ui.Position.Checked -and
            -not $savedViewCoordinates -and (Get-PreviewPageTurn)
        if($saved.PSObject.Properties['Curves'] -and @($saved.Curves).Count -eq 3){for($k=0;$k -lt 3;$k++){$ui.Curves[$k].Text=[string]$saved.Curves[$k]}}
        $toneWeights=$(if($saved.PSObject.Properties['ToneWeights']){$saved.ToneWeights}elseif($saved.PSObject.Properties['Weights']){$saved.Weights}else{$null})
        if($toneWeights -and @($toneWeights).Count -eq 3){
            for($r=0;$r -lt 3;$r++){Set-BlendGroup ($r+1) ([int[]]@($toneWeights[0][$r],$toneWeights[1][$r],$toneWeights[2][$r]))}
        }
        if($saved.PSObject.Properties['AllWeights']){Set-BlendGroup 0 ([int[]]$saved.AllWeights)}
        if($saved.PSObject.Properties['SplitTone']){$ui.SplitTone.Checked=[bool]$saved.SplitTone}
        elseif($saved.PSObject.Properties['Weights']){$ui.SplitTone.Checked=$true}
        if(-not $state.Capabilities.RasterDepthSupported){$ui.RasterDepth.SelectedIndex=0}
        if($saved.PSObject.Properties['LengthUnit']){
            if($ui.LengthUnits.ContainsKey([string]$saved.LengthUnit)){$ui.LengthUnits[[string]$saved.LengthUnit].Checked=$true}
        }
        Update-CurveActivity;Update-BlendVisibility
        if($saved.PSObject.Properties['Mode']){switch([string]$saved.Mode){'Single'{$ui.ModeSingle.Checked=$true};'Chart'{$ui.ModeChart.Checked=$true};default{$ui.ModeProfile.Checked=$true}}}
    }catch{Add-Log ((Get-VirageText 'Не удалось восстановить настройки: ')+$_.Exception.Message)}
}
function Show-Command {
    try{
        if(-not $state.Capabilities){throw (Get-VirageText 'Параметры модели не загружены.')}
        $arguments=New-VirageJobArguments (Get-UiSettings) $state.Capabilities
        Set-VirageCommand (Format-ViragePowerShellCommand (Join-Path $runtime 'virage-print.exe') $arguments)
        $ui.Tabs.SelectedTab=$ui.LogTab.Page
    }catch{Show-Problem $_.Exception.Message}
}
function Start-GuiJob {
    param([hashtable]$SettingsOverride)
    if($state.Busy -or $state.DeviceTask){return}
    try{
        if(-not $state.Capabilities){throw (Get-VirageText 'Параметры модели не загружены.')}
        $settings=$(if($SettingsOverride){$SettingsOverride}else{Get-UiSettings});$arguments=New-VirageJobArguments $settings $state.Capabilities
        if($settings.Transport -eq 'File' -and (Test-Path -LiteralPath $settings.Output)){
            if([Windows.Forms.MessageBox]::Show($ui.Form,(Get-VirageText 'Перезаписать выходной PRN-файл?'),'VirageRIP Light','YesNo','Question') -ne 'Yes'){return}
        }
        Save-UiSettings
        $state.QueueSubmission=$null;$state.QueueCancelPending=$false;$state.DirectJob=$null;$state.DirectBytes=0
        if($settings.Transport -eq 'RAW'){
            Initialize-VirageQueueControl
            $title=[IO.Path]::GetFileName($settings.Input)+' [VirageRIP Light:'+ [guid]::NewGuid().ToString('N')+']'
            $state.QueueSubmission=@{Queue=$settings.Queue;Title=$title;Id=0}
            $arguments+=@('--title',$title)
        }
        Set-VirageCommand (Format-ViragePowerShellCommand (Join-Path $runtime 'virage-print.exe') $arguments)
        Add-Log ((Get-VirageText 'Запуск: ')+'RIP') -Role Key
        Add-Log $ui.Command.Text -Role Value
        if($settings.Transport -ne 'File' -and (Get-VirageCancelSupport $runtime)){
            $name='Local\VirageRIP-Cancel-'+[guid]::NewGuid().ToString('N')
            $state.CancelEvent=New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::ManualReset,$name)
            $arguments+=@('--cancel-event',$name)
        }
        $process=New-VirageProcess (Join-Path $runtime 'virage-print.exe') $arguments $runtime
        $state.Process=$process;$state.Busy=$true;$state.Cancelled=$false;$state.Started=[datetime]::Now;$state.LastSettings=$settings
        $state.Streams=@(
            @{Reader=$process.StandardOutput;Task=$process.StandardOutput.ReadLineAsync();Done=$false},
            @{Reader=$process.StandardError;Task=$process.StandardError.ReadLineAsync();Done=$false;QueueReports=$true}
        )
        foreach($control in $editors){$control.Enabled=$false}
        $ui.Start.Enabled=$false;$ui.Stop.Enabled=$true;$ui.Progress.Style='Marquee'
        Set-VirageStatus ('Формирование и передача · '+'00:00:00')
        $ui.Tabs.SelectedTab=$ui.LogTab.Page
    }catch{if($state.CancelEvent){$state.CancelEvent.Dispose();$state.CancelEvent=$null};Show-Problem $_.Exception.Message}
}
function Stop-GuiJob {
    if(-not $state.Busy -and $state.DirectJob){Start-DirectPrintCancellation;return}
    if(($state.QueueJobs -or $state.QueueSubmission) -and (-not $state.Busy -or $state.LastSettings.Transport -eq 'RAW')){
        $state.QueueCancelPending=$true
        $title=$(if($state.Busy -and $state.QueueSubmission){$state.QueueSubmission.Title}else{$null})
        Request-VirageQueueCancellation $title
    }
    if($state.Process){
        if($state.Cancelled){return}
        if($state.Process.HasExited){
            # The output pump may still be collecting the direct-transfer report.
            if($state.LastSettings.Transport -in @('USB','TCP')){
                $state.Cancelled=$true
                $ui.Stop.Enabled=$false
            }
            return
        }
        $state.Cancelled=$true
        if($state.CancelEvent){
            [void]$state.CancelEvent.Set();$ui.Stop.Enabled=$false
            if($state.LastSettings.Transport -notin @('TCP','USB')){
                Add-Log (Get-VirageText 'Запрошена отмена: прекращаем чтение изображения, завершаем сформированные проходы и страницу. Ожидайте завершения передачи.')
            }
        }else{
            $state.Process.Kill()
            Add-Log $(if($state.LastSettings.Transport -eq 'File'){(Get-VirageText 'Формирование PRN остановлено; файл может быть неполным.')}else{(Get-VirageText 'Этот EXE не поддерживает штатную отмену. Процесс остановлен без гарантии вывода листа; требуется пересборка RIP.')})
        }
    }
}
function Pump-GuiJob {
    if(-not $state.Busy -or -not $state.Process){return}
    foreach($stream in $state.Streams){
        $count=0
        $lines=New-Object 'Collections.Generic.List[string]'
        while(-not $stream.Done -and $stream.Task.IsCompleted -and $count -lt 150){
            try{$line=$stream.Task.GetAwaiter().GetResult()}catch{$line=$null;Add-Log $_.Exception.Message}
            if($null -eq $line){$stream.Done=$true;break}
            if($stream.QueueReports){
                Register-VirageQueueJob $line
                if($line -match '^STREAM .*\bsent=([0-9]+)\b'){$state.DirectBytes=[long]$Matches[1]}
            }
            $lines.Add($line);$stream.Task=$stream.Reader.ReadLineAsync();$count++
        }
        if($lines.Count){Add-Log ($lines -join [char]10)}
    }
    $elapsed=[datetime]::Now-$state.Started
    if($state.Cancelled -and $state.LastSettings.Transport -in @('TCP','USB')){
        Set-VirageStatus 'Отмена печати' -Role Warning
    }else{
        $progressMessage=if($state.Cancelled -and $state.CancelEvent){'Отмена: завершение страницы · '}else{'Формирование и передача · '}
        Set-VirageStatus ($progressMessage+$elapsed.ToString('hh\:mm\:ss'))
    }
    if($state.Process.HasExited -and @($state.Streams|Where-Object{-not $_.Done}).Count -eq 0){
        $gracefulCancel=$null -ne $state.CancelEvent
        if($state.CancelEvent){$state.CancelEvent.Dispose();$state.CancelEvent=$null}
        $exitCode=$state.Process.ExitCode;$state.Process.Dispose();$state.Process=$null;$state.Busy=$false;$state.Streams=@()
        foreach($control in $editors){$control.Enabled=$true}
        $ui.Start.Enabled=$null -ne $state.Capabilities;$ui.Stop.Enabled=$false;$ui.Progress.Style='Blocks';$ui.Progress.Value=0
        $directTransfer=$state.LastSettings.Transport -in @('USB','TCP') -and $state.DirectBytes -gt 0
        $cancelAtPrinter=$state.Cancelled -and $directTransfer
        if($cancelAtPrinter){
            # The sender exit status does not report the outcome of printer cancellation.
            Set-VirageStatus 'Отмена печати' -Role Warning
        }elseif($state.Cancelled){
            if($exitCode -eq 130 -and $state.LastSettings.Transport -in @('TCP','USB')){Set-VirageStatus 'Отмена печати' -Role Warning}
            elseif($gracefulCancel -and $exitCode -eq 130){Set-VirageStatus 'Отмена: поток страницы завершён; ожидайте вывода листа' -Role Warning}
            elseif($gracefulCancel -and $exitCode -ne 0){Set-VirageStatus ((Get-VirageText 'Ошибка при отмене, код ')+$exitCode+(Get-VirageText '. Вывод листа не подтверждён.')) -Role Warning}
            else{Set-VirageStatus 'RIP остановлен' -Role Warning}
        }elseif($exitCode -eq 0){
            Set-VirageStatus $(if($state.LastSettings.Transport -eq 'File'){'PRN-файл сформирован'}else{'Поток передан принтеру'}) -Role Success
        }else{
            Set-VirageStatus ((Get-VirageText 'Задание завершилось с ошибкой, код ')+$exitCode+(Get-VirageText '. Подробности в журнале.')) -Role Error
        }
        $state.QueueSubmission=$null
        if($directTransfer){
            $state.DirectJob=@{}+$state.LastSettings
        }
        $logRole=if($cancelAtPrinter){'Warning'}elseif($exitCode -ne 0 -and (-not $state.Cancelled -or $exitCode -ne 130)){'Error'}elseif($state.Cancelled){'Warning'}else{'Success'}
        Add-Log $ui.Status.Text -Role $logRole
        Update-Summary;Update-CancelAvailability
        if($state.Cancelled -and $state.DirectJob){Start-DirectPrintCancellation;if($state.AuxProcess){return}}
        if($state.TempJobFile){if(Test-Path -LiteralPath $state.TempJobFile){Remove-Item -LiteralPath $state.TempJobFile};$state.TempJobFile=$null}
        if($state.CloseAfterJob){$ui.Form.Close()}
    }
}
function Update-QueueShortcut {
    if($ui.OpenQueue){
        $ui.OpenQueue.Enabled=(Get-Choice $ui.Transport) -eq 'RAW' -and
            -not [string]::IsNullOrWhiteSpace((Get-Choice $ui.Queue))
    }
}
function Show-WindowsPrintQueue {
    if((Get-Choice $ui.Transport) -ne 'RAW'){return}
    try{
        $queue=Get-Choice $ui.Queue
        if([string]::IsNullOrWhiteSpace($queue)){throw (Get-VirageText 'Выберите очередь Windows.')}
        $info=New-Object Diagnostics.ProcessStartInfo
        $info.FileName=Join-Path ([Environment]::SystemDirectory) 'rundll32.exe'
        $info.Arguments='printui.dll,PrintUIEntry /o /n '+(ConvertTo-VirageNativeArgument $queue)
        $info.UseShellExecute=$false;$info.CreateNoWindow=$true
        $process=[Diagnostics.Process]::Start($info)
        if($process){$process.Dispose()}
    }catch{Show-Problem $_.Exception.Message}
}
function Update-Transport {
    Update-QueueShortcut
    if($state.ConnectionWork){$state.ConnectionWork.Current=$false}
    if($state.ConnectClient){$state.ConnectClient.Dispose();$state.ConnectClient=$null;$state.ConnectTask=$null}
    $selected=Get-Choice $ui.Transport
    foreach($name in @('TCP','USB','RAW','File')){$ui.TransportSections[$name].Group.Visible=$name -eq $selected}
    $ui.CheckConnection.Enabled=$selected -in @('TCP','USB','RAW') -and -not $state.ConnectionWork
    $ui.FindNetworkPrinter.Enabled=-not $state.ConnectionWork
    $ui.ConnectionStatus.ForeColor=Get-VirageThemeColor 'Muted'
    $ui.CheckConnection.BackColor=[Drawing.SystemColors]::Control;$ui.CheckConnection.ForeColor=[Drawing.SystemColors]::ControlText;$ui.CheckConnection.UseVisualStyleBackColor=$true
    $state.ConnectionResult=$null
    if($script:viragePalette -and $script:viragePalette.Mode -eq 'dark'){
        $ui.CheckConnection.UseVisualStyleBackColor=$false;$ui.CheckConnection.BackColor=$script:viragePalette.Button;$ui.CheckConnection.ForeColor=$script:viragePalette.Foreground
    }
    if($state.ConnectionNotice -and [object]::ReferenceEquals($state.StatusNotice,$state.ConnectionNotice)){
        Set-VirageStatus 'Готово'
    }
    $state.ConnectionNotice=$null
    $ui.ConnectionStatus.Text=''
    $state.LastInkRequest=$null
    if($ui.InkStatus){$ui.InkStatus.Text=''}
    if($ui.InkBars){foreach($item in @($ui.InkBars.Controls)){$item.Dispose()};$ui.InkBars.Controls.Clear()}
    Update-Summary
}
function Set-ConnectionResult($Success,[string]$Text) {
    $state.ConnectionResult=$Success
    $ui.CheckConnection.Enabled=$true
    Update-ConnectionResultTheme
    $role=if($Success -is [string] -and $Success -eq 'Unverified'){'Warning'}elseif($Success){'Success'}else{'Error'}
    Set-VirageStatus $Text -Role $role -Connection
    if($Success -is [bool] -and $Success){Request-InkStatus}
}
function Update-ConnectionResultTheme {
    $result=$state.ConnectionResult
    if($null -eq $result){return}
    $ui.CheckConnection.UseVisualStyleBackColor=$false
    if($result -is [string] -and $result -eq 'Unverified'){
        $ui.CheckConnection.BackColor=Get-VirageThemeColor 'Button'
        $ui.CheckConnection.ForeColor=Get-VirageThemeColor 'Foreground'
    }elseif($script:viragePalette.Mode -eq 'contrast'){
        $ui.CheckConnection.BackColor=$script:viragePalette.Selected
        $ui.CheckConnection.ForeColor=$script:viragePalette.SelectedText
    }else{
        $ui.CheckConnection.BackColor=$(if($result){[Drawing.Color]::SeaGreen}else{[Drawing.Color]::Firebrick})
        $ui.CheckConnection.ForeColor=[Drawing.Color]::White
    }
}
function Refresh-Devices {
    try{
        if((Get-Choice $ui.Transport) -eq 'USB'){
            $query=Invoke-VirageQuery $runtime 'virage-print.exe' @('--list-usb')
            $items=@();$name=''
            foreach($line in ($query.Output -split '\r?\n')){
                if($line -match '^\S'){$name=$line.Trim()}
                elseif($line -match '^\s+path:\s*(.+)$'){$items+=[pscustomobject]@{Value=$Matches[1];Label=$name}}
            }
            Set-Choices $ui.Usb $items;Set-VirageStatus ('USB-устройств: '+$items.Count) -Connection
        }else{
            $items=@([Drawing.Printing.PrinterSettings]::InstalledPrinters|ForEach-Object{[pscustomobject]@{Value=[string]$_;Label=[string]$_}})
            Set-Choices $ui.Queue $items;Set-VirageStatus ('Очередей Windows: '+$items.Count) -Connection
        }
        Request-InkStatus
    }catch{Show-Problem $_.Exception.Message}
}
function Check-Connection {
    if($state.Busy -or $state.DeviceTask -or $state.ConnectTask -or $state.ConnectionWork){return}
    try{
        switch(Get-Choice $ui.Transport){
            'TCP'{
                $hostName=$ui.HostBox.Text.Trim();if(-not $hostName){throw (Get-VirageText 'Укажите адрес принтера.')}
                $state.ConnectClient=New-Object Net.Sockets.TcpClient
                $state.ConnectTask=$state.ConnectClient.ConnectAsync($hostName,[int]$ui.Port.Value)
                $state.ConnectionStarted=[datetime]::Now;$ui.CheckConnection.Enabled=$false;Set-VirageStatus 'Проверка TCP-соединения…' -Connection
            }
            'USB'{
                $selector=Get-Choice $ui.Usb;if(-not $selector){throw (Get-VirageText 'Выберите USB-принтер.')}
                $query=Invoke-VirageQuery $runtime 'virage-print.exe' @('--list-usb')
                $found=$query.Output.IndexOf($selector,[StringComparison]::OrdinalIgnoreCase) -ge 0
                Set-ConnectionResult $found $(if($found){(Get-VirageText 'USB-устройство найдено; печатные данные не отправлялись.')}else{(Get-VirageText 'USB-устройство не найдено.')})
            }
            'RAW'{
                $queue=Get-Choice $ui.Queue
                if(-not $queue){throw (Get-VirageText 'Выберите очередь Windows.')}
                Start-ConnectionWork 'Get-VirageRawQueueConnection' @($runtime,$queue) 'Проверка принтера очереди Windows…'
            }
        }
    }catch{Set-ConnectionResult $false $_.Exception.Message}
}
function Start-ConnectionWork([string]$Command,[object[]]$Arguments,[string]$Status) {
    $worker=[powershell]::Create()
    try {
        [void]$worker.AddScript({
            param($module,$command,$values)
            $ErrorActionPreference='Stop'
            Import-Module $module
            & $command @values
        }).AddArgument((Join-Path $PSScriptRoot 'Virage.Gui.Core.psm1')).AddArgument($Command).AddArgument($Arguments)
        $state.ConnectionWork=@{Worker=$worker;Pending=$worker.BeginInvoke();Command=$Command;Current=$true}
    }catch{$worker.Dispose();throw}
    $state.ConnectionResult=$null
    $ui.CheckConnection.UseVisualStyleBackColor=$false
    $ui.CheckConnection.BackColor=Get-VirageThemeColor 'Button'
    $ui.CheckConnection.ForeColor=Get-VirageThemeColor 'Foreground'
    $ui.CheckConnection.Enabled=$false
    $ui.FindNetworkPrinter.Enabled=$false
    Set-VirageStatus $Status -Connection
}
function Start-VirageNetworkDiscovery {
    if($state.ConnectTask -or $state.ConnectionWork -or $state.Busy -or $state.DeviceTask){return}
    try {
        Start-ConnectionWork 'Get-VirageNetworkPrinterDetails' @() 'Поиск принтеров Epson в сети…'
    }catch{Show-Problem $_.Exception.Message}
}
function Select-VirageNetworkPrinter([object[]]$Printers) {
    $dialog=[Windows.Forms.Form]::new()
    try{
        $dialog.Text=Get-VirageText 'Сетевые принтеры Epson'
        $dialog.StartPosition='CenterParent'
        $dialog.FormBorderStyle='Sizable'
        $dialog.MinimizeBox=$false;$dialog.ShowInTaskbar=$false
        $dialog.MinimumSize=[Drawing.Size]::new(400,270)
        $dialog.ClientSize=[Drawing.Size]::new(590,410)
        $dialog.Font=$ui.Form.Font
        $dialog.Padding=[Windows.Forms.Padding]::new(12)
        $dialog.BackColor=Get-VirageThemeColor 'Background'
        $dialog.ForeColor=Get-VirageThemeColor 'Foreground'
        $table=[Windows.Forms.DataGridView]::new()
        $table.Dock='Fill';$table.Font=$dialog.Font
        $table.ReadOnly=$true;$table.MultiSelect=$false;$table.SelectionMode='FullRowSelect'
        $table.RowHeadersVisible=$false;$table.AllowUserToAddRows=$false;$table.AllowUserToDeleteRows=$false
        $table.AllowUserToResizeRows=$false;$table.EnableHeadersVisualStyles=$false
        $table.ColumnHeadersHeightSizeMode='AutoSize';$table.CellBorderStyle='SingleHorizontal'
        $table.BackgroundColor=Get-VirageThemeColor 'Field'
        $table.GridColor=Get-VirageThemeColor 'Track'
        $table.DefaultCellStyle.BackColor=$table.BackgroundColor
        $table.DefaultCellStyle.ForeColor=Get-VirageThemeColor 'FieldText'
        if($script:viragePalette.Mode -eq 'dark'){
            $table.DefaultCellStyle.SelectionBackColor=Get-VirageThemeColor 'Selected'
            $table.DefaultCellStyle.SelectionForeColor=Get-VirageThemeColor 'SelectedText'
        }else{
            $table.DefaultCellStyle.SelectionBackColor=[Drawing.SystemColors]::Highlight
            $table.DefaultCellStyle.SelectionForeColor=[Drawing.SystemColors]::HighlightText
        }
        $table.DefaultCellStyle.Padding=[Windows.Forms.Padding]::new(8,0,8,0)
        $table.AlternatingRowsDefaultCellStyle.BackColor=Get-VirageThemeColor 'Background'
        $table.ColumnHeadersDefaultCellStyle.BackColor=Get-VirageThemeColor 'Button'
        $table.ColumnHeadersDefaultCellStyle.ForeColor=$dialog.ForeColor
        $table.ColumnHeadersDefaultCellStyle.SelectionBackColor=$table.ColumnHeadersDefaultCellStyle.BackColor
        $table.ColumnHeadersDefaultCellStyle.SelectionForeColor=$table.ColumnHeadersDefaultCellStyle.ForeColor
        $table.RowTemplate.Height=[math]::Max(26,$table.Font.Height+10)
        $table.AccessibleName=$dialog.Text

        [void]$table.Columns.Add('Printer',(Get-VirageText 'Имя принтера'))
        [void]$table.Columns.Add('Address',(Get-VirageText 'IP-адрес'))
        $printerColumn=$table.Columns['Printer']
        $printerColumn.AutoSizeMode='Fill';$printerColumn.MinimumWidth=160
        $addressColumn=$table.Columns['Address']
        $addressColumn.DefaultCellStyle.Alignment='MiddleRight'
        $addressColumn.HeaderCell.Style.Alignment='MiddleRight'
        $addressColumn.AutoSizeMode='AllCells'
        $addressColumn.MinimumWidth=[Windows.Forms.TextRenderer]::MeasureText('255.255.255.255',$table.Font).Width+32
        $table.Add_SortCompare({
            param($sender,$eventArgs)
            if($eventArgs.Column.Name -ne 'Address'){return}
            $left=$eventArgs.CellValue1.Split('.')
            $right=$eventArgs.CellValue2.Split('.')
            for($i=0;$i -lt 4;$i++){
                $eventArgs.SortResult=([int]$left[$i]).CompareTo([int]$right[$i])
                if($eventArgs.SortResult -ne 0){break}
            }
            $eventArgs.Handled=$true
        })
        foreach($printer in $Printers){
            $row=$table.Rows[$table.Rows.Add([object[]]@($printer.Name,$printer.Address))]
            $row.Tag=$printer
            $row.Cells[0].ToolTipText=$printer.Name
        }
        $table.Sort($printerColumn,[ComponentModel.ListSortDirection]::Ascending)
        $table.CurrentCell=$table.Rows[0].Cells[0]
        $actions=New-Flow
        $actions.Dock='Bottom';$actions.FlowDirection='RightToLeft';$actions.WrapContents=$false
        $actions.Padding=[Windows.Forms.Padding]::new(0,6,0,0)
        $apply=New-Button (Get-VirageText 'Использовать адрес')
        $apply.BackColor=Get-VirageThemeColor 'Button';$apply.ForeColor=Get-VirageThemeColor 'Foreground'
        $apply.DialogResult='OK';$dialog.AcceptButton=$apply
        $cancel=New-Button (Get-VirageText 'Отмена')
        $cancel.BackColor=$apply.BackColor;$cancel.ForeColor=$apply.ForeColor
        $cancel.DialogResult='Cancel';$dialog.CancelButton=$cancel
        $actions.Controls.Add($cancel);$actions.Controls.Add($apply)
        $dialog.Controls.Add($table);$dialog.Controls.Add($actions)
        $table.Add_CellDoubleClick({
            param($sender,$eventArgs)
            if($eventArgs.RowIndex -ge 0 -and $eventArgs.ColumnIndex -ge 0){$dialog.DialogResult='OK'}
        })
        if($dialog.ShowDialog($ui.Form) -eq 'OK' -and $table.CurrentRow){return $table.CurrentRow.Tag}
    }finally{$dialog.Dispose()}
}
function Pump-ConnectionWork {
    $work=$state.ConnectionWork
    if(-not $work -or -not $work.Pending.IsCompleted){return}
    $state.ConnectionWork=$null
    $ui.FindNetworkPrinter.Enabled=$true
    $ui.CheckConnection.Enabled=(Get-Choice $ui.Transport) -in @('TCP','USB','RAW')
    try{
        $result=@($work.Worker.EndInvoke($work.Pending))
    }catch{
        if($work.Current){
            if($work.Command -eq 'Get-VirageRawQueueConnection'){Set-ConnectionResult 'Unverified' ((Get-VirageText 'Проверка принтера не выполнена: ')+$_.Exception.GetBaseException().Message)}
            else{Set-VirageStatus ('Ошибка поиска принтеров: '+$_.Exception.GetBaseException().Message) -Role Error -Connection}
        }
        return
    }finally{$work.Worker.Dispose()}
    if(-not $work.Current){return}
    if($work.Command -eq 'Get-VirageNetworkPrinterDetails'){
        if($state.Busy -or $state.DeviceTask){$state.ConnectionNotice=$null;$ui.ConnectionStatus.Text='';return}
        if(-not $result.Count){Set-VirageStatus 'В сети не найдено принтеров Epson.' -Role Warning -Connection;return}
        Set-VirageStatus 'Найдено: {0} · Выберите принтер' -Values @($result.Count) -Connection
        $printer=Select-VirageNetworkPrinter $result
        if(-not $printer){Set-VirageStatus 'Выбор принтера отменён' -Connection;return}
        $ui.HostBox.Text=$printer.Address
        $driver=Resolve-VirageNetworkPrinterModel $printer.Names @($ui.Model.Items)
        if($driver){
            for($index=0;$index -lt $ui.Model.Items.Count;$index++){
                if($ui.Model.Items[$index].Value -eq $driver){$ui.Model.SelectedIndex=$index;break}
            }
            if($state.Capabilities -and $state.Capabilities.Driver -eq $driver){
                Set-VirageStatus 'IP {0} подставлен · На вкладке «Печать» выбрана модель {1}' -Values @($printer.Address,$ui.Model.Text) -Role Success -Connection
            }else{
                Set-VirageStatus 'IP {0} подставлен · Не удалось загрузить параметры модели {1}' -Values @($printer.Address,$ui.Model.Text) -Role Error -Connection
            }
        }else{
            Set-VirageStatus 'IP {0} подставлен · Выберите модель для {1} на вкладке «Печать»' -Values @($printer.Address,$printer.Name) -Role Warning -Connection
        }
        Request-InkStatus
        return
    }
    switch([string]$result[0]){
        'Connected'{Set-ConnectionResult $true (Get-VirageText 'Принтер очереди Windows доступен. Печатные данные не отправлялись.')}
        'Offline'{Set-ConnectionResult $false (Get-VirageText 'Принтер очереди Windows недоступен. Проверьте питание и подключение.')}
        'MissingQueue'{Set-ConnectionResult $false (Get-VirageText 'Очередь Windows не найдена.')}
        default{Set-ConnectionResult 'Unverified' (Get-VirageText 'Для этого порта Windows не удалось подтвердить подключение принтера.')}
    }
}
function Pump-Connection {
    Pump-ConnectionWork
    if(-not $state.ConnectTask){return}
    if($state.ConnectTask.IsCompleted){
        try{$state.ConnectTask.GetAwaiter().GetResult();Set-ConnectionResult $true (Get-VirageText 'TCP-соединение установлено. Печатные данные не отправлялись.')}
        catch{Set-ConnectionResult $false ((Get-VirageText 'Нет соединения: ')+$_.Exception.GetBaseException().Message)}
        finally{$state.ConnectClient.Dispose();$state.ConnectClient=$null;$state.ConnectTask=$null}
    }elseif(([datetime]::Now-$state.ConnectionStarted).TotalSeconds -gt 4){
        $state.ConnectClient.Dispose();$state.ConnectClient=$null;$state.ConnectTask=$null
        Set-ConnectionResult $false (Get-VirageText 'Нет ответа за 4 секунды. Проверьте адрес, порт и питание принтера.')
    }
}
function Show-VirageAbout {
    $palette=$script:viragePalette
    $dialog=[Windows.Forms.Form]::new()
    try {
        $dialog.Text=Get-VirageText 'About';$dialog.Font=$ui.Form.Font
        $dialog.FormBorderStyle='FixedDialog';$dialog.StartPosition='CenterParent'
        $dialog.MinimizeBox=$false;$dialog.MaximizeBox=$false;$dialog.ShowInTaskbar=$false
        $dialog.AutoScaleMode='Dpi';$dialog.AutoSize=$true;$dialog.AutoSizeMode='GrowAndShrink'
        $dialog.BackColor=$palette.Background;$dialog.ForeColor=$palette.Foreground
        if($guiIcon){$dialog.Icon=$guiIcon}

        $body=[Windows.Forms.TableLayoutPanel]::new()
        $body.ColumnCount=1;$body.RowCount=0;$body.AutoSize=$true;$body.AutoSizeMode='GrowAndShrink';$body.Dock='Fill'
        $body.Padding=[Windows.Forms.Padding]::new(24)
        $body.MinimumSize=[Drawing.Size]::new(404,0)
        $dialog.Controls.Add($body)

        $brand=[VirageRIP.Wordmark]::new()
        $brand.Font=$ui.Wordmark.Font;$brand.Anchor='Left'
        $brand.LeftColor=$ui.Wordmark.LeftColor;$brand.RightColor=$ui.Wordmark.RightColor;$brand.LightColor=$ui.Wordmark.LightColor
        $body.Controls.Add($brand)
        if($productVersion){
            $version=New-Label ((Get-VirageText 'Version {0}') -f $productVersion)
            $version.ForeColor=$palette.Muted;$version.Margin=[Windows.Forms.Padding]::new(0,10,0,14)
            $body.Controls.Add($version)
        }
        $credits=New-Label '© 2026 Alexander Eichhorn'
        $credits.Margin=[Windows.Forms.Padding]::new(0,4,0,4)
        $body.Controls.Add($credits)
        $license=New-Label 'GPL-3.0-only'
        $license.ForeColor=$palette.Muted;$license.Margin=[Windows.Forms.Padding]::new(0,0,0,14)
        $body.Controls.Add($license)
        $repository=[Windows.Forms.LinkLabel]::new()
        $repository.AutoSize=$true;$repository.Anchor='Left'
        $repository.Text='github.com/dfoxelf/VirageRIP_Light'
        $repository.Tag='https://github.com/dfoxelf/VirageRIP_Light'
        $repository.Margin=[Windows.Forms.Padding]::new(0,0,0,16)
        $repository.LinkColor=if($palette.Mode -eq 'contrast'){$palette.Foreground}else{$brand.LightColor}
        $repository.ActiveLinkColor=$repository.LinkColor
        $repository.Add_LinkClicked({param($sender,$eventArgs) Start-Process -FilePath ([string]$sender.Tag)})
        $body.Controls.Add($repository)
        $close=New-Button (Get-VirageText 'Close')
        $close.Anchor='Right';$close.DialogResult='Cancel'
        if($palette.Mode -eq 'dark'){
            $close.FlatStyle='Flat';$close.UseVisualStyleBackColor=$false
            $close.BackColor=$palette.Button;$close.ForeColor=$palette.Foreground
        }
        $body.Controls.Add($close)
        $dialog.CancelButton=$close;$dialog.AcceptButton=$close
        [void]$dialog.ShowDialog($ui.Form)
    }finally{$dialog.Dispose()}
}
function Browse-Input {
    $dialog=New-Object Windows.Forms.OpenFileDialog
    $dialog.Filter=(Get-VirageText 'Изображения TIFF / PGM / PPM|*.tif;*.tiff;*.pgm;*.ppm|Все файлы|*.*');$dialog.CheckFileExists=$true
    try{if($dialog.ShowDialog($ui.Form) -eq 'OK'){$ui.Input.Text=$dialog.FileName}}finally{$dialog.Dispose()}
}
function Browse-Profile($Box) {
    $dialog=New-Object Windows.Forms.OpenFileDialog
    $dialog.Filter=(Get-VirageText 'Профили|*.quad;*.tcp;*.tiragecurves|Все файлы|*.*');$dialog.CheckFileExists=$true
    try{if($dialog.ShowDialog($ui.Form) -eq 'OK'){$Box.Text=$dialog.FileName}}finally{$dialog.Dispose()}
}
function Browse-Output {
    $dialog=New-Object Windows.Forms.SaveFileDialog
    $dialog.Filter=(Get-VirageText 'Печатный поток PRN|*.prn');$dialog.DefaultExt='prn';$dialog.AddExtension=$true
    try{if($dialog.ShowDialog($ui.Form) -eq 'OK'){$ui.Output.Text=$dialog.FileName}}finally{$dialog.Dispose()}
}

function Update-InputInfo {
    if($ui.Input.Text -and (Test-Path -LiteralPath $ui.Input.Text -PathType Leaf)){
        $item=Get-Item -LiteralPath $ui.Input.Text
        $ui.InputInfo.Text=((Get-VirageText '{0} · {1:N1} МБ') -f $item.Name,($item.Length/1MB))
    }else{$ui.InputInfo.Text=(Get-VirageText 'Выберите файл или перетащите его в окно. Изображение обрабатывает RIP построчно.')}
}
function Update-DitherHelp {
    $algorithm=Get-Choice $ui.Dither
    $key='Dither.Help.'+$algorithm
    $description=Get-VirageText $key
    $ui.DitherHelp.Text=if($description -ne $key){$description}else{''}
}
function Apply-UiLanguage {
    if(-not $state.ContainsKey('TextBindings')){$state.TextBindings=@{};$state.HintBindings=@{}}
    $dynamic=@($state.LengthLabels|ForEach-Object{$_.Control})+@($ui.Start,$ui.Status,$ui.ModeCaption,$ui.ModeSummary,$ui.JobModeHint,$ui.PaperInfo,$ui.InputInfo,$ui.PreviewInfo,$ui.PreviewClipInfo,$ui.ConnectionStatus,$ui.DepthHint,$ui.DitherHelp)
    foreach($clear in $ui.CurveClear){
        $clear.AccessibleName=Get-VirageText 'Очистить'
        $toolTip.SetToolTip($clear,$clear.AccessibleName)
    }
    function Translate-Control($control){
        if($control -is [Windows.Forms.ComboBox]){
            if($control -ne $ui.Language){
                $selected=$control.SelectedIndex;$control.BeginUpdate();$changed=$false
                try{
                    foreach($item in $control.Items){
                        if($item.PSObject.Properties['TextBinding'] -and $item.TextBinding){
                            $translated=Get-VirageBoundText $item.TextBinding
                            if($item.Label -cne $translated){$item.Label=$translated;$changed=$true}
                        }
                    }
                    if($changed){$control.DisplayMember='';$control.DisplayMember='Label';$control.SelectedIndex=$selected}
                }finally{$control.EndUpdate()}
            }
        }elseif($control -isnot [Windows.Forms.TextBoxBase] -and $control -notin $dynamic){
            if(-not $state.TextBindings.ContainsKey($control)){
                $binding=Get-VirageTextBinding $control.Text
                # Print tab and Print action have distinct resource identities.
                if($control -is [Windows.Forms.TabPage] -and $control -eq $printTab.Page){$binding=Get-VirageTextBinding 'Печать'}
                if($binding){$state.TextBindings[$control]=$binding}
            }
            if($state.TextBindings.ContainsKey($control)){$control.Text=Get-VirageBoundText $state.TextBindings[$control]}
            if($control -eq $ui.FindNetworkPrinter){$control.AccessibleName=$control.Text}
        }
        if(-not $state.HintBindings.ContainsKey($control)){
            $binding=Get-VirageTextBinding ($toolTip.GetToolTip($control))
            if($binding){$state.HintBindings[$control]=$binding}
        }
        if($state.HintBindings.ContainsKey($control)){
            $hint=Get-VirageBoundText $state.HintBindings[$control]
            $toolTip.SetToolTip($control,$hint)
            if($control.Parent -eq $ui.PreviewToolbar){$control.AccessibleName=$hint}
        }
        foreach($child in $control.Controls){Translate-Control $child}
    }
    function Suspend-TextLayout($control){$control.SuspendLayout();foreach($child in $control.Controls){Suspend-TextLayout $child}}
    function Resume-TextLayout($control){foreach($child in $control.Controls){Resume-TextLayout $child};$control.ResumeLayout($true)}
    $ready=$state.Ready;$state.Ready=$false
    Suspend-TextLayout $ui.Form
    try{
        $selectedLanguage=Get-VirageLanguage
        for($i=0;$i -lt $ui.Language.Items.Count;$i++){if($ui.Language.Items[$i].Value -eq $selectedLanguage){$ui.Language.SelectedIndex=$i;break}}
        Translate-Control $ui.Form
        Update-DitherHelp
        if($ui.DropCode.Items.Count){
            $dropEnabled=$ui.FixedDrop.Checked
            $dropCode=Get-Choice $ui.DropCode
            $ui.DropCode.Tag=$null
            Update-FixedDropControls $dropCode
            $ui.FixedDrop.Checked=$dropEnabled -and (Get-Choice $ui.DropCode) -eq $dropCode
        }
        foreach($control in @($ui.PreviewInfo)){
            $binding=Get-VirageTextBinding $control.Text
            if($binding){$control.Text=Get-VirageBoundText $binding}
        }
    }finally{Resume-TextLayout $ui.Form;$state.Ready=$ready}
    Update-LengthLabels;Update-Summary;Update-InputInfo;Update-VirageStatus
    $ui.DepthHint.Text=$(if($state.Capabilities -and $state.Capabilities.RasterDepthSupported){Get-VirageText '16 бит сохраняет точность исходника. Перевод в 8 бит уменьшает её построчно.'}else{Get-VirageText 'Сейчас — как в файле. Ручные 8/16 бит станут доступны после пересборки RIP.'})
    if($state.Preview.Pose -and -not $state.Preview.Pending){Update-PreviewNumbers}
    $ui.Form.PerformLayout();Resize-LayoutSettings
}

# Queue operations run on worker threads; only this GUI's reported job IDs are used.
function Initialize-VirageQueueControl {
    if('Virage.QueueControl' -as [type]){return}
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
namespace Virage {
 public sealed class QueueResult {
  public string State;
  public string Error;
  public QueueResult(string state, string error = null) { State = state; Error = error; }
 }
 public static class QueueControl {
  [StructLayout(LayoutKind.Sequential)] struct SystemTime {
   public ushort Year, Month, DayOfWeek, Day, Hour, Minute, Second, Milliseconds;
  }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct JobInfo {
   public uint Id;
   public IntPtr Printer, Machine, User, Document, DataType, StatusText;
   public uint Status, Priority, Position, TotalPages, PagesPrinted;
   public SystemTime Submitted;
  }
  [DllImport("winspool.drv", EntryPoint="OpenPrinterW", CharSet=CharSet.Unicode, SetLastError=true)]
  static extern bool OpenPrinter(string name, out IntPtr printer, IntPtr defaults);
  [DllImport("winspool.drv", EntryPoint="GetJobW", SetLastError=true)]
  static extern bool GetJob(IntPtr printer, uint id, uint level, IntPtr data, uint size, out uint needed);
  [DllImport("winspool.drv", EntryPoint="SetJobW", SetLastError=true)]
  static extern bool SetJob(IntPtr printer, uint id, uint level, IntPtr data, uint command);
  [DllImport("winspool.drv", SetLastError=true)] static extern bool ClosePrinter(IntPtr printer);
  static QueueResult Failure(int code) { return new QueueResult("Error", new Win32Exception(code).Message); }
  static bool Gone(int code) { return code == 87 || code == 2 || code == 1168; }
  public static QueueResult Classify(uint id, string title, uint status, uint expectedId, string expectedTitle) {
   if(id != expectedId || !String.Equals(title, expectedTitle, StringComparison.Ordinal))return new QueueResult("Foreign");
   // COMPLETE only means transferred: it does not prove physical completion.
   if((status & (0x100 | 0x80)) != 0)return new QueueResult("Finished");
   if((status & 4) != 0)return new QueueResult("Deleting");
   return new QueueResult("Active");
  }
  public static Task<QueueResult> Begin(string queue, uint id, string title, bool cancel) {
   return Task.Run(() => Operate(queue, id, title, cancel));
  }
  static QueueResult Operate(string queue, uint id, string title, bool cancel) {
   IntPtr printer = IntPtr.Zero, data = IntPtr.Zero;
   try {
    if(id == 0 || String.IsNullOrEmpty(title))return new QueueResult("Foreign");
    if(!OpenPrinter(queue, out printer, IntPtr.Zero))return Failure(Marshal.GetLastWin32Error());
    uint needed;
    if(!GetJob(printer, id, 1, IntPtr.Zero, 0, out needed)) {
     int code = Marshal.GetLastWin32Error();
     if(Gone(code))return new QueueResult("Missing");
     if(code != 122)return Failure(code);
    }
    if(needed < Marshal.SizeOf(typeof(JobInfo)) || needed > 1024 * 1024)return new QueueResult("Error", "Invalid Windows job information size.");
    data = Marshal.AllocHGlobal((int)needed);
    if(!GetJob(printer, id, 1, data, needed, out needed)) {
     int code = Marshal.GetLastWin32Error();
     return Gone(code) ? new QueueResult("Missing") : Failure(code);
    }
    JobInfo job = (JobInfo)Marshal.PtrToStructure(data, typeof(JobInfo));
    QueueResult result = Classify(job.Id, Marshal.PtrToStringUni(job.Document), job.Status, id, title);
    if(!cancel || result.State != "Active")return result;
    // Delete exactly this job, never purge the queue or use JOB_CONTROL_CANCEL.
    if(!SetJob(printer, id, 0, IntPtr.Zero, 5)) {
     int code = Marshal.GetLastWin32Error();
     return Gone(code) ? new QueueResult("Missing") : Failure(code);
    }
    return new QueueResult("Deleting");
   } catch(Exception error) { return new QueueResult("Error", error.Message); }
   finally { if(data != IntPtr.Zero)Marshal.FreeHGlobal(data); if(printer != IntPtr.Zero)ClosePrinter(printer); }
  }
 }
}
'@
}
function Update-CancelAvailability {
    $pending=@($state.QueueJobs | Where-Object {-not $_.CancelRequested}).Count -gt 0
    $activeRip=($state.Busy -and $state.Process -and -not $state.Cancelled)
    $direct=(-not $state.Busy -and $null -ne $state.DirectJob)
    $ui.Stop.Enabled=(-not $state.DeviceTask -and -not $state.AuxProcess -and ($activeRip -or $pending -or $direct))
}
function Register-VirageQueueJob([string]$Line) {
    if($Line -notmatch '\AVIRAGE_SPOOL_JOB ([1-9][0-9]*)\z' -or -not $state.QueueSubmission){return}
    $id=[uint32]$Matches[1];$submission=$state.QueueSubmission
    if($submission.Id){return}
    $submission.Id=$id
    if(-not $state.QueueJobs){$state.QueueJobs=New-Object Collections.ArrayList}
    [void]$state.QueueJobs.Add(@{Queue=$submission.Queue;Id=$id;Title=$submission.Title;Task=$null;NextPoll=[DateTime]::MinValue;CancelRequested=[bool]$state.QueueCancelPending;WasCancel=$false;LastError=$null})
    Update-CancelAvailability
}
function Start-VirageQueueTask($Job,[bool]$Cancel) {
    return [Virage.QueueControl]::Begin($Job.Queue,$Job.Id,$Job.Title,$Cancel)
}
function Request-VirageQueueCancellation([string]$Title) {
    foreach($job in @($state.QueueJobs)){
        if($Title -and $job.Title -cne $Title){continue}
        $job.CancelRequested=$true;$job.NextPoll=[DateTime]::MinValue
    }
    Update-CancelAvailability
}
function Pump-VirageQueueJobs {
    foreach($job in @($state.QueueJobs)) {
        if($job.Task) {
            if(-not $job.Task.IsCompleted){continue}
            $result=$job.Task.GetAwaiter().GetResult();$job.Task=$null
            if($result.State -in @('Missing','Foreign','Finished')){[void]$state.QueueJobs.Remove($job);continue}
            if($result.State -eq 'Error') {
                if($job.LastError -ne $result.Error){Add-Log ('Windows queue #'+$job.Id+': '+$result.Error);$job.LastError=$result.Error}
                if($job.WasCancel){$job.CancelRequested=$false}
            }elseif($result.State -eq 'Deleting') {
                if($job.WasCancel -and -not $job.CancelLogged){Add-Log ('Windows queue #'+$job.Id+': cancellation requested.');$job.CancelLogged=$true}
                $job.CancelRequested=$true
            }else{$job.LastError=$null}
            $job.NextPoll=[DateTime]::UtcNow.AddSeconds(1)
            # A click received during a status read must still issue deletion.
            if($job.CancelRequested -and -not $job.WasCancel -and $result.State -eq 'Active'){$job.NextPoll=[DateTime]::MinValue}
        }
        if([DateTime]::UtcNow -ge $job.NextPoll) {
            $job.WasCancel=$job.CancelRequested
            $job.Task=Start-VirageQueueTask $job $job.WasCancel
        }
    }
    Update-CancelAvailability
}

function Start-DirectPrintCancellation {
    if($state.Busy -or $state.DeviceTask -or -not $state.DirectJob){return}
    $job=$state.DirectJob
    $arguments=@('-q','--cancel-print','--model',$job.Driver)
    switch($job.Transport){
        'USB'{$arguments+=@('--usb',$job.Usb)}
        'TCP'{$arguments+=@('--host',$job.Host)}
        default{return}
    }
    Start-ToolProcess 'escputil.exe' $arguments {
        $state.DirectJob=$null
        $message='Printer cancellation request accepted.'
        Set-VirageStatus $message -Role Success
        Add-Log $message -Role Success
        Update-CancelAvailability
    }
    $state.DirectCancelStarted=[DateTime]::UtcNow
}
