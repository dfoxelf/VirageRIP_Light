# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
# Dot-sourced by Start-VirageRIP.ps1; all events execute on the WinForms thread.
# Physical lengths stay in millimetres; the numeric controls display the chosen unit.

<#
.SYNOPSIS
Implements shared controls and print-job handling for the main window.

.DESCRIPTION
Start-VirageRIP.ps1 dot-sources this file to build the controls, apply
preferences and run jobs. The functions use the main window state and run
on its WinForms thread. Physical lengths are stored in millimetres.
#>



<#
.SYNOPSIS
Returns the number of millimetres in one unit currently displayed by the GUI.

.DESCRIPTION
Returns 25.4 for inches and 1 for millimetres. Use it when translating between the editor and
stored physical dimensions.

.INPUTS
None.

.OUTPUTS
System.Decimal. The number of millimetres per display unit.
#>
function Get-LengthFactor {
    if($state.LengthUnit -eq 'in'){return [decimal]25.4}
    return [decimal]1
}
<#
.SYNOPSIS
Returns the localized symbol for the displayed length unit.

.DESCRIPTION
Chooses the written symbol for the language and unit currently selected.

.INPUTS
None.

.OUTPUTS
System.String. Localized abbreviation for the current unit.
#>
function Get-LengthSymbol {
    if($state.LengthUnit -eq 'in'){return 'in'}
    if((Get-VirageLanguage) -in @('ru-RU','uk-UA','bg-BG')){return 'мм'}
    return 'mm'
}
<#
.SYNOPSIS
Formats a localized length-related message with the current unit symbol.

.DESCRIPTION
Resolves the message through the active language, then substitutes the appropriate unit text.

.PARAMETER Source
Source phrase used for translation and unit substitution.

.INPUTS
None.

.OUTPUTS
System.String. Localized message template with the current unit representation.
#>
function Get-LengthMessage([string]$Source) {
    $text=Get-VirageText $Source
    $text=[regex]::Replace($text,'(?i)(?<!\p{L})(?:mm|мм)(?!\p{L})',(Get-LengthSymbol))
    return $text.Replace(':0.#}',':0.###}')
}
<#
.SYNOPSIS
Creates a label that can be refreshed when the language or length unit changes.

.DESCRIPTION
Registers the original phrase so later unit changes can update the label in place.

.PARAMETER Source
Length caption used as the translation source.

.PARAMETER WithoutUnit
Shows the unit in the tooltip when the row already displays a shared unit.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.Label. The registered length-sensitive caption.
#>
function New-LengthLabel([string]$Source,[switch]$WithoutUnit) {
    $label=New-Label (Get-LengthMessage $Source)
    if(-not $state.LengthLabels){$state.LengthLabels=New-Object 'Collections.Generic.List[object]'}
    $state.LengthLabels.Add([pscustomobject]@{Control=$label;Source=$Source;WithoutUnit=$WithoutUnit.IsPresent})
    return $label
}
<#
.SYNOPSIS
Refreshes registered labels and tooltips that include the current unit.

.DESCRIPTION
Regenerates the unit-sensitive strings for registered controls without changing the saved
lengths.

.INPUTS
None.
#>
function Update-LengthLabels {
    $unitSuffix='\s*,?\s*(?:\((?:mm|мм|in)\)|(?:mm|мм|in))$'
    foreach($entry in $state.LengthLabels){
        $text=Get-LengthMessage $entry.Source
        if($entry.PSObject.Properties['WithoutUnit'] -and $entry.WithoutUnit){
            $entry.Control.Text=$text -replace $unitSuffix,''
            $toolTip.SetToolTip($entry.Control,$text)
        }else{$entry.Control.Text=$text}
    }
    foreach($field in @(@('WidthMm','Ширина, мм'),@('HeightMm','Высота, мм'))){
        $control=$ui[$field[0]]
        $label=(Get-LengthMessage $field[1]) -replace $unitSuffix,''
        $maximum=$control.Maximum.ToString('0.####')
        $toolTip.SetToolTip($control,('{0} ≤ {1} {2}' -f $label,$maximum,(Get-LengthSymbol)))
    }
    foreach($entry in $state.PreviewMeasurementHints){
        $hint=Get-LengthMessage $entry.Source
        $entry.Label.Text=$hint -replace $unitSuffix,''
        $entry.Control.AccessibleName=$hint
        $toolTip.SetToolTip($entry.Label,$hint)
        $toolTip.SetToolTip($entry.Control,$hint)
    }
}
<#
.SYNOPSIS
Registers the numeric fields whose display values represent physical lengths.

.DESCRIPTION
Records each field's base limits, precision, and value so unit changes can preserve them.

.INPUTS
None.
#>
function Initialize-LengthFields {
    $state.LengthUnit='mm';$state.UpdatingUnits=$false;$state.LengthFields=@{}
    foreach($name in @('WidthMm','HeightMm','LeftMm','TopMm','PreviewLeft','PreviewTop','PreviewWidth','PreviewHeight','TargetPatch')){
        $control=$ui[$name]
        if($control){
            $state.LengthFields[$control]=[pscustomobject]@{
                Millimeters=[decimal]$control.Value;Display=[decimal]$control.Value
                Minimum=[decimal]$control.Minimum;Maximum=[decimal]$control.Maximum
                Increment=[decimal]$control.Increment;Decimals=[int]$control.DecimalPlaces
                FixedDecimals=$name -in @('LeftMm','TopMm','PreviewLeft','PreviewTop','PreviewWidth','PreviewHeight')
            }
        }
    }
}
<#
.SYNOPSIS
Reads a length control in canonical millimetres.

.DESCRIPTION
Uses the current unit factor to convert the editor to millimetres and synchronizes the stored
value.

.PARAMETER Control
NumericUpDown editor containing a physical measurement.

.INPUTS
None.

.OUTPUTS
System.Decimal. Physical value in millimetres.
#>
function Get-LengthMm([Windows.Forms.NumericUpDown]$Control) {
    if(-not $state.LengthFields -or -not $state.LengthFields.ContainsKey($Control)){return [decimal]$Control.Value}
    $entry=$state.LengthFields[$Control]
    if(-not $state.UpdatingUnits -and $entry.Display -ne $Control.Value){
        $entry.Millimeters=[decimal]$Control.Value*(Get-LengthFactor)
        $entry.Display=[decimal]$Control.Value
    }
    return [decimal]$entry.Millimeters
}
<#
.SYNOPSIS
Displays a millimetre value using the current unit and the field's bounds.

.DESCRIPTION
Keeps the displayed value and the canonical millimetre entry in sync.

.PARAMETER Control
Numeric editor registered as a length field.

.PARAMETER ValueMm
Physical length in millimetres, independent of the displayed unit.

.INPUTS
None.
#>
function Set-LengthMm([Windows.Forms.NumericUpDown]$Control,[decimal]$ValueMm) {
    if(-not $state.LengthFields -or -not $state.LengthFields.ContainsKey($Control)){$Control.Value=$ValueMm;return}
    $entry=$state.LengthFields[$Control]
    $entry.Millimeters=[math]::Min($entry.Maximum,[math]::Max($entry.Minimum,$ValueMm))
    $entry.Display=$entry.Millimeters/(Get-LengthFactor)
    $Control.Value=$entry.Display
    $entry.Display=[decimal]$Control.Value
}
<#
.SYNOPSIS
Changes the displayed length unit while preserving the physical settings.

.DESCRIPTION
Pauses control synchronization while bounds and values are converted.

.PARAMETER unit
Display unit ID. Use mm for millimetres or in for inches.

.INPUTS
None.
#>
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
            $control.DecimalPlaces=$(if($unit -eq 'in' -and -not $entry.FixedDecimals){[math]::Max(4,$entry.Decimals+2)}else{$entry.Decimals})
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

<#
.SYNOPSIS
Creates an auto-sized label using the active translation.

.DESCRIPTION
Stores the caption's translation binding for later language changes.

.PARAMETER Text
Original caption or resource phrase.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.Label. Localized caption control.
#>
function New-Label([string]$Text) {
    $label = New-Object Windows.Forms.Label
    $label.Text=$Text; $label.AutoSize=$true; $label.Anchor='Left'
    $label.Margin=New-Object Windows.Forms.Padding(3,5,8,5)
    return $label
}
<#
.SYNOPSIS
Creates a text box with the standard settings used in GUI rows.

.DESCRIPTION
Creates the standard text editor for entry fields in settings rows.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.TextBox. Standard text field.
#>
function New-Text {
    $box=New-Object Windows.Forms.TextBox; $box.Dock='Fill'
    $box.Margin=New-Object Windows.Forms.Padding(3,3,3,3)
    return $box
}
<#
.SYNOPSIS
Creates a choice control with the requested editing behaviour.

.DESCRIPTION
Uses a drop-down list by default and allows typing for fields that accept free-form text.

.PARAMETER Editable
Allows the user to type a value instead of being limited to listed choices.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.ComboBox. Configured choice editor.
#>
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
<#
.SYNOPSIS
Wraps the transport selector in its alignment and sizing container.

.DESCRIPTION
Uses a host panel to position the transport selector alongside the connection controls.

.PARAMETER Combo
WinForms ComboBox used to select the output transport.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.Panel. Host panel containing the selector.
#>
function New-TransportComboHost([Windows.Forms.ComboBox]$Combo) {
    $panel=[Windows.Forms.Panel]::new()
    $panel.Anchor='Left,Right'
    $panel.Height=$Combo.PreferredHeight
    $panel.Margin=$Combo.Margin
    $panel.MinimumSize=[Drawing.Size]::new(0,$Combo.PreferredHeight)
    $Combo.Dock='None'
    $Combo.Anchor='Top,Left'
    $panel.Controls.Add($Combo)
    $panel.Add_Layout({
        param($sender,$eventArgs)
        if(-not $sender.Controls.Count){return}
        $combo=$sender.Controls[0]
        $height=$combo.PreferredHeight
        $top=[int][math]::Floor(($sender.ClientSize.Height-$height)/2)
        $sender.SuspendLayout()
        try{$combo.SetBounds(0,$top,$sender.ClientSize.Width,$height)}
        finally{$sender.ResumeLayout($false)}
    })
    $Combo.Add_FontChanged({
        param($sender,$eventArgs)
        if(-not $sender.Parent){return}
        $sender.Parent.MinimumSize=[Drawing.Size]::new(0,$sender.PreferredHeight)
        $sender.Parent.Height=$sender.PreferredHeight
        $sender.Parent.PerformLayout()
    })
    return $panel
}

<#
.SYNOPSIS
Creates a numeric editor with the supplied range, value, and precision.

.DESCRIPTION
Applies the requested numeric bounds and decimal display before returning the control.

.PARAMETER Min
Smallest accepted numeric value.

.PARAMETER Max
Largest accepted numeric value.

.PARAMETER Value
Initial numeric value within the range.

.PARAMETER Decimals
Number of decimal places displayed. Defaults to zero.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.NumericUpDown. Configured numeric editor.
#>
function New-Number([decimal]$Min,[decimal]$Max,[decimal]$Value,[int]$Decimals=0) {
    $box=New-Object Windows.Forms.NumericUpDown
    $box.Minimum=$Min; $box.Maximum=$Max; $box.DecimalPlaces=$Decimals; $box.Value=$Value
    $box.Width=110; $box.Anchor='Left'; $box.Margin=New-Object Windows.Forms.Padding(3,3,3,3)
    return $box
}
<#
.SYNOPSIS
Updates button sizing to fit its current label and font.

.DESCRIPTION
Updates the button using the current text metrics so translated labels fit.

.PARAMETER Button
WinForms button whose size is recalculated.

.INPUTS
None.
#>
function Resize-VirageButton([Windows.Forms.ButtonBase]$Button) {
    $probe=New-Object Windows.Forms.TextBox
    try{
        $probe.Font=$Button.Font
        $Button.Height=$probe.PreferredHeight
        $textSize=[Windows.Forms.TextRenderer]::MeasureText($Button.Text,$Button.Font)
        $Button.Width=[math]::Max(90,$textSize.Width+$Button.Font.Height+$Button.Padding.Horizontal)
    }finally{$probe.Dispose()}
}
<#
.SYNOPSIS
Creates a themed button with a localized caption.

.DESCRIPTION
Creates a button that participates in the GUI theme and language updates.

.PARAMETER Text
Caption source phrase translated for display.

.INPUTS
None.

.OUTPUTS
VirageRIP.ThemedButton. Button with the requested caption.
#>
function New-Button([string]$Text) {
    $button=New-Object VirageRIP.ThemedButton
    $button.AutoSize=$false;$button.MinimumSize=New-Object Drawing.Size(90,0)
    $button.Margin=New-Object Windows.Forms.Padding(3);$button.Anchor='Left'
    $button.Add_FontChanged({param($sender,$eventArgs) Resize-VirageButton $sender})
    $button.Add_TextChanged({param($sender,$eventArgs) Resize-VirageButton $sender})
    $button.Text=$Text;Resize-VirageButton $button
    return $button
}
<#
.SYNOPSIS
Creates the flow container used to group controls in one row.

.DESCRIPTION
Returns the WinForms flow container used for related controls in a settings row.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.FlowLayoutPanel. Container for grouping row controls.
#>
function New-Flow {
    $flow=New-Object Windows.Forms.FlowLayoutPanel
    $flow.AutoSize=$true; $flow.Dock='Fill'; $flow.WrapContents=$true
    $flow.Margin=New-Object Windows.Forms.Padding(0)
    return $flow
}
<#
.SYNOPSIS
Creates a tab page and returns the panel used to arrange its sections.

.DESCRIPTION
Adds a page to the navigation control and returns the section layout for populating it.

.PARAMETER Title
Source caption used for the tab label.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Page and Body references for the new tab.
#>
function Add-Tab([string]$Title) {
    $page=New-Object Windows.Forms.TabPage
    $page.Text=$Title; $page.Padding=New-Object Windows.Forms.Padding(10); $page.AutoScroll=$true
    $body=New-Object Windows.Forms.TableLayoutPanel
    $body.ColumnCount=1; $body.RowCount=0; $body.AutoSize=$true; $body.Dock='Top'
    [void]$body.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    $page.Controls.Add($body); $ui.Tabs.TabPages.Add($page)
    return [pscustomobject]@{Page=$page; Body=$body}
}
<#
.SYNOPSIS
Adds a titled group of settings to the selected tab column.

.DESCRIPTION
Creates the group box and its form layout and inserts it into the requested column.

.PARAMETER Tab
Parent tab layout returned by Add-Tab.

.PARAMETER Title
Source caption used for the group box.

.PARAMETER Column
Zero-based column of the parent tab layout.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Group and Table references for the new section.
#>
function Add-Section($Tab,[string]$Title,[int]$Column=0) {
    $group=[VirageRIP.ThemedGroupBox]::new(); $group.Text=$Title; $group.AutoSize=$true; $group.Dock='Fill'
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
<#
.SYNOPSIS
Adds a label and editor with an optional action button to the section.

.DESCRIPTION
Places the label, editor, and optional button in the section grid on a new row.

.PARAMETER Section
Parent layout returned by Add-Section.

.PARAMETER Label
Source caption displayed next to the editor.

.PARAMETER Control
Editor or container to place in the row.

.PARAMETER Button
Optional action placed alongside the editor.

.INPUTS
None.
#>
function Add-Row($Section,[string]$Label,[Windows.Forms.Control]$Control,[Windows.Forms.Control]$Button=$null) {
    $table=$Section.Table; $row=$table.RowCount; $table.RowCount++
    [void]$table.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
    $caption=New-Label $Label;$caption.MaximumSize=New-Object Drawing.Size(180,0);$table.Controls.Add($caption,0,$row); $table.Controls.Add($Control,1,$row)
    if($Button){$table.Controls.Add($Button,2,$row)}else{$table.SetColumnSpan($Control,2)}
}
<#
.SYNOPSIS
Adds a localized explanatory label that spans the section's columns.

.DESCRIPTION
Uses a full-width label for explanatory copy below related settings.

.PARAMETER Section
Parent layout returned by Add-Section.

.PARAMETER Text
Source phrase displayed in the note.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.Label. The added full-width note.
#>
function Add-Note($Section,[string]$Text) {
    $label=New-Label $Text; $label.ForeColor=(Get-VirageThemeColor 'Muted')
    $label.MaximumSize=New-Object Drawing.Size(830,0)
    $row=$Section.Table.RowCount; $Section.Table.RowCount++
    [void]$Section.Table.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
    $Section.Table.Controls.Add($label,0,$row); $Section.Table.SetColumnSpan($label,3)
    return $label
}
<#
.SYNOPSIS
Adds a control spanning the columns of the current section row.

.DESCRIPTION
Adds a new spanning row for content that needs the full section width.

.PARAMETER Section
Parent layout returned by Add-Section.

.PARAMETER Control
WinForms control spanning the row.

.INPUTS
None.
#>
function Add-WideControl($Section,$Control) {
    $row=$Section.Table.RowCount;$Section.Table.RowCount++
    [void]$Section.Table.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
    $Section.Table.Controls.Add($Control,0,$row);$Section.Table.SetColumnSpan($Control,3)
}
<#
.SYNOPSIS
Returns the number of curve profile inputs active for the selected mode.

.DESCRIPTION
Uses the current curve controls to determine the active blend width.

.INPUTS
None.

.OUTPUTS
System.Int32. Number of active curve inputs.
#>
function Get-ActiveCurveCount {
    if(-not $ui.Curves[0].Text.Trim()){return 0}
    if(-not $ui.Curves[1].Text.Trim()){return 1}
    if(-not $ui.Curves[2].Text.Trim()){return 2}
    return 3
}
<#
.SYNOPSIS
Applies percentage values to a group of curve sliders and readouts.

.DESCRIPTION
Keeps slider positions and displayed percentages synchronized while updating the blend state.

.PARAMETER Group
Index of the blend group to update.

.PARAMETER Values
Integer percentage values for the profiles in the group.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Updates the selected curve weight and redistributes the rest of its group.

.DESCRIPTION
Calls the shared weight redistribution helper and applies its result to the sliders.

.PARAMETER Group
Index of the blend group being edited.

.PARAMETER Index
Zero-based index of the profile in the group.

.PARAMETER Value
Requested integer percentage for that profile.

.INPUTS
None.
#>
function Change-Blend([int]$Group,[int]$Index,[int]$Value) {
    if($state.UpdatingBlend){return}
    $active=Get-ActiveCurveCount
    if($active -eq 0 -or $Index -ge $active){Update-CurveActivity;return}
    $values=Set-VirageBlendWeight $state.BlendCache[$Group] $Index $Value $active
    Set-BlendGroup $Group $values;Update-Summary
}
<#
.SYNOPSIS
Refreshes which curve inputs and blending controls are available.

.DESCRIPTION
Applies the current job mode to the profile fields and blends so unavailable curves cannot be
edited.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Shows the blend controls applicable to the current curve configuration.

.DESCRIPTION
Changes both panels in one layout pass so other sections move only after the new blend mode is visible.

.INPUTS
None.
#>
function Update-BlendVisibility {
    $containers=@()
    for($container=$ui.AllTonePanel.Parent;$container;$container=$container.Parent){
        $containers+=,$container
        $container.SuspendLayout()
        if($container -is [Windows.Forms.TabPage]){break}
    }
    try{
        if($ui.SplitTone.Checked){$ui.AllTonePanel.Visible=$false;$ui.SplitTonePanel.Visible=$true}
        else{$ui.SplitTonePanel.Visible=$false;$ui.AllTonePanel.Visible=$true}
    }finally{
        foreach($container in $containers){$container.ResumeLayout($true)}
    }
}
<#
.SYNOPSIS
Adds a weight slider and percentage readout for one profile in a blend group.

.DESCRIPTION
Wires the slider's change event to profile blend redistribution and stores the corresponding
display control.

.PARAMETER Table
WinForms table that holds the blend widgets.

.PARAMETER Row
Target row index in the table.

.PARAMETER Group
Blend group index.

.PARAMETER Index
Profile index within the group.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Creates the grid that holds the curve blend sliders.

.DESCRIPTION
Builds the table used to align the sliders with their numeric readouts.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.TableLayoutPanel. Container for the blend controls.
#>
function New-BlendTable {
    $table=New-Object Windows.Forms.TableLayoutPanel;$table.ColumnCount=3;$table.RowCount=3;$table.AutoSize=$true;$table.Dock='Top'
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',90)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',64)))
    return $table
}
<#
.SYNOPSIS
Returns the stable value of a selector's current choice.

.DESCRIPTION
Prefers the selected item's stable Value and uses control text for editable choices.

.PARAMETER Control
Choice control to read, such as a ComboBox.

.INPUTS
None.

.OUTPUTS
System.String. Selected stable value or the control text.
#>
function Get-Choice($Control) {
    if($Control -eq $ui.Orientation -and $ui.OrientationChoices){
        foreach($radio in $ui.OrientationChoices.Values){if($radio.Checked){return [string]$radio.Tag}}
        return 'portrait'
    }
    if($null -ne $Control.SelectedItem -and $Control.SelectedItem.PSObject.Properties['Value']){return [string]$Control.SelectedItem.Value}
    return [string]$Control.Text
}
<#
.SYNOPSIS
Populates a selector and restores the preferred value when present.

.DESCRIPTION
Rebuilds items with display labels and stable IDs, trying the current selection before the
preferred default.

.PARAMETER Control
Choice control to repopulate.

.PARAMETER Values
Choice IDs or objects with Value and Label properties.

.PARAMETER Preferred
Stable value tried when the current selection is unavailable.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Creates the read-only formatted text control for logs and native commands.

.DESCRIPTION
Returns a formatted WinForms text control suitable for read-only logs and command output.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.RichTextBox. The formatted output pane.
#>
function New-DiagnosticText {
    $box=New-Object Windows.Forms.RichTextBox
    $box.Dock='Fill';$box.ReadOnly=$true;$box.DetectUrls=$false;$box.WordWrap=$true
    $box.ScrollBars='Vertical';$box.Font=[Drawing.Font]::new('Consolas',9)
    $box.Margin=[Windows.Forms.Padding]::new(3)
    return $box
}

<#
.SYNOPSIS
Returns the active theme's diagnostic text colours by semantic role.

.DESCRIPTION
Maps diagnostic roles to drawing colours so severity remains readable across themes.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Diagnostic drawing colours indexed by role.
#>
function Get-DiagnosticColors {
    $palette=$script:viragePalette
    $dark=$palette.Mode -eq 'dark'
    if($state.DiagnosticColors -and $state.DiagnosticColors.Mode -eq $palette.Mode){return $state.DiagnosticColors}
    $contrast=$palette.Mode -eq 'contrast'
    $state.DiagnosticColors=@{
        Mode=$palette.Mode
        Default=$palette.FieldText
        Muted=if($contrast){$palette.FieldText}else{$palette.Muted}
        Error=if($contrast){$palette.FieldText}else{$palette.Error}
        Warning=if($contrast){$palette.FieldText}elseif($dark){$palette.Warning}else{[Drawing.ColorTranslator]::FromHtml('#8A4B08')}
        Success=if($contrast){$palette.FieldText}else{$palette.Success}
        Key=if($contrast){$palette.FieldText}else{[Drawing.ColorTranslator]::FromHtml($(if($dark){'#9ACDFF'}else{'#15568E'}))}
        Value=if($contrast){$palette.FieldText}else{[Drawing.ColorTranslator]::FromHtml($(if($dark){'#AFDEBF'}else{'#25634A'}))}
        Program=if($contrast){$palette.FieldText}else{[Drawing.ColorTranslator]::FromHtml($(if($dark){'#FFBC76'}else{'#944600'}))}
    }
    return $state.DiagnosticColors
}

<#
.SYNOPSIS
Displays the generated native command with diagnostic highlighting.

.DESCRIPTION
Updates the visible, copyable command with the current syntax colours.

.PARAMETER Text
Complete PowerShell command to show in the diagnostic pane.

.INPUTS
None.
#>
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

<#
.SYNOPSIS
Clears both the stored log entries and the visible journal.

.DESCRIPTION
Resets the GUI log buffer together with the text control so a theme refresh starts from an
empty journal.

.INPUTS
None.
#>
function Clear-VirageLog {
    $state.DiagnosticLog=New-Object 'Collections.Generic.Queue[object]'
    $state.DiagnosticLogLength=0
    $ui.Log.Clear()
}

<#
.SYNOPSIS
Renders a stored log entry using its diagnostic role and timestamp.

.DESCRIPTION
Writes the saved timestamp and message using the appropriate formatting for their roles.

.PARAMETER Entry
Stored diagnostic entry with its text, timestamp, and role.

.PARAMETER Colors
Active diagnostic palette used to render the entry.

.INPUTS
None.
#>
function Add-DiagnosticLogEntry($Entry,$Colors) {
    $box=$ui.Log
    $box.Select($box.TextLength,0)
    $box.SelectionColor=$Colors.Muted
    $box.SelectionIndent=4
    $box.SelectionHangingIndent=[Windows.Forms.TextRenderer]::MeasureText(
        $Entry.Stamp,$box.Font,[Drawing.Size]::Empty,[Windows.Forms.TextFormatFlags]::NoPadding).Width
    $box.AppendText($Entry.Stamp)

    $box.SelectionColor=$Colors[$Entry.Role]
    if($Entry.PrefixLength){
        $box.AppendText($Entry.Text.Substring(0,$Entry.PrefixLength))
        $box.SelectionColor=$Colors.Default
        $offset=$Entry.PrefixLength
        foreach($field in $Entry.Fields){
            $box.AppendText($Entry.Text.Substring($offset,$field.Index-$offset))
            $box.SelectionColor=$Colors.Key
            $box.AppendText($field.Value)
            $box.SelectionColor=$Colors.Default
            $offset=$field.Index+$field.Length
        }
        $box.AppendText($Entry.Text.Substring($offset))
    }else{
        $box.AppendText($Entry.Text)
    }
    $box.AppendText("`n")
}

<#
.SYNOPSIS
Records a diagnostic message and appends it to the visible journal.

.DESCRIPTION
Keeps the entries required to redraw the journal when the theme changes.

.PARAMETER Text
Diagnostic message to append.

.PARAMETER Role
Semantic colour role such as Warning, Success, or Error.

.INPUTS
None.
#>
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
        $message=$line
        if($message.Length -gt 131000){$message=$message.Substring(0,131000)+'…'}
        $kind=$Role
        $prefix=[regex]::Match($message,'^(?:(?:virage-print:\s*)?(?<record>LAYOUT|RASTER|PROFILE|STREAM|TIMING|INK|RESAMPLE|DITHER|CANCEL|VIRAGE_SPOOL_JOB)\b|(?:(?:virage-print|gutenprint|TIFF):\s*)?(?<level>warning|fatal error|error|failed|cannot|invalid)\b(?:\s+[A-Z]+\d+)?\s*:?)','IgnoreCase')
        $fields=@()
        if($prefix.Groups['record'].Success){
            if($kind -eq 'Default'){$kind='Key'}
            # Match named fields outside quoted paths or values.
            $fields=@([regex]::Matches($message, '"(?:\\.|[^"\\])*"|(?<key>(?<!\S)[A-Za-z_][A-Za-z0-9_]*(?==\S))') |
                ForEach-Object {$_.Groups['key']} | Where-Object Success)
        }elseif($prefix.Groups['level'].Success -and $kind -eq 'Default'){
            $kind=if($prefix.Groups['level'].Value -eq 'warning'){'Warning'}else{'Error'}
        }
        $entry=@{Stamp=$stamp;Text=$message;Role=$kind;PrefixLength=$prefix.Length;Fields=$fields;Length=($stamp.Length+$message.Length+1)}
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

<#
.SYNOPSIS
Repaints the journal and command view using the active theme.

.DESCRIPTION
Re-renders saved log and command content so previously displayed text uses the new colours.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Renders the stored status message with its current theme and localization.

.DESCRIPTION
Resolves stored message text and substitution values at display time.

.INPUTS
None.
#>
function Update-VirageStatus {
    if($ui.InkStatus){$ui.InkStatus.Text=Get-VirageText $state.InkStatusMessage}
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
<#
.SYNOPSIS
Stores a status message and severity and updates the status display.

.DESCRIPTION
Remembers the last connection notice while allowing an active job's status to keep priority.

.PARAMETER Message
Status phrase or formatting template.

.PARAMETER Role
Semantic colour role for the visible status.

.PARAMETER Values
Optional values used to format the localized message.

.PARAMETER Connection
Records the notice as connection status as well as updating the display when idle.

.INPUTS
None.
#>
function Set-VirageStatus {
    param([string]$Message,[string]$Role='Muted',[object[]]$Values=@(),[switch]$Connection)
    $notice=@{Message=$Message;Role=$Role;Values=$Values}
    if($Connection){$state.ConnectionNotice=$notice}
    if(-not $Connection -or (-not $state.Busy -and -not $state.DeviceTask)){
        $state.StatusNotice=$notice
    }
    Update-VirageStatus
}
<#
.SYNOPSIS
Reports an error in the status bar and journal, and shows a warning dialog outside self-test mode.

.DESCRIPTION
Uses the same diagnostic text for user-visible status, journal, and interactive error
reporting.

.PARAMETER Message
Error detail shown to the user.

.INPUTS
None.
#>
function Show-Problem([string]$Message) {
    Set-VirageStatus $Message -Role Error
    Add-Log ((Get-VirageText 'Ошибка: ')+$Message) -Role Error
    if(-not $SelfTest){[void][Windows.Forms.MessageBox]::Show($ui.Form,$Message,'VirageRIP Light','OK','Warning')}
}
<#
.SYNOPSIS
Creates the print summary beneath the layout controls.

.DESCRIPTION
Builds a compact, two-column list with full values available in tooltips.

.PARAMETER Tab
Layout tab that owns the print summary section.

.INPUTS
None.
#>
function Initialize-PrintSummary($Tab) {
    $section=Add-Section $Tab (Get-VirageText 'PrintSummary.Title')
    [void]$script:editors.Remove($section.Group)
    $section.Group.Name='PrintSummary'
    $section.Group.Margin=[Windows.Forms.Padding]::new(0,0,8,0)
    $section.Group.Padding=[Windows.Forms.Padding]::new(10,5,10,2)
    $table=$section.Table
    $table.AutoSize=$false;$table.Dock='Fill'
    $table.ColumnCount=2;$table.ColumnStyles.Clear()
    [void]$table.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',32))
    [void]$table.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',68))
    $captions=[ordered]@{
        Mode='Режим задания'; Paper='Формат листа'; Media='Тип бумаги'
        Resolution='Разрешение'; Direction='Направление печати'; Dither='Дизеринг'
        Curves='Профили'; Destination='Отправить в'; Copies='Копий'
    }
    $ui.PrintSummaryRows=[ordered]@{}
    foreach($key in $captions.Keys){
        $caption=New-Label ''
        $value=New-Label ''
        foreach($label in @($caption,$value)){
            $label.AutoSize=$false;$label.AutoEllipsis=$true;$label.UseMnemonic=$false
            $label.Dock='Fill';$label.TextAlign='MiddleLeft'
            $label.Margin=[Windows.Forms.Padding]::new(2,0,4,0)
        }
        $row=$table.RowCount
        $table.RowCount++
        [void]$table.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',1))
        $table.Controls.Add($caption,0,$row);$table.Controls.Add($value,1,$row)
        $ui.PrintSummaryRows[$key]=@{Caption=$caption;Source=$captions[$key];Value=$value}
    }
    $ui.PrintSummaryTable=$table
}

<#
.SYNOPSIS
Refreshes the summary with the selected print settings.

.DESCRIPTION
Uses the selectors' display labels, known source depth, and current output destination.
Shows the black position in the mode row when applicable and the printer model in the status bar.

.INPUTS
None.
#>
function Update-PrintSummary {
    if(-not $ui.PrintSummaryRows -or -not $state.Ready){return}
    $mode=if($ui.ModeSingle.Checked){(Get-VirageText 'Один канал: ')+(Get-Choice $ui.CalSlot)}
        elseif($ui.ModeChart.Checked){Get-VirageText 'RGB-таблица каналов'}
        else{Get-VirageText 'Профильная печать'}
    $bits=Get-Choice $ui.RasterDepth
    $preview=$state.Preview
    if($bits -notin @('8','16') -and $preview.Image -and $preview.Meta -and $preview.Meta.PSObject.Properties['source_bits']){
        $bits=[string]$preview.Meta.source_bits
    }
    $depth=switch($bits){
        '8'{Get-VirageText '8 бит на канал'}
        '16'{Get-VirageText '16 бит на канал'}
        default{Get-VirageText 'Как в исходном файле'}
    }
    $orientation=$ui.OrientationChoices[(Get-Choice $ui.Orientation)].Text
    $paperSize=if($ui.PaperInfo.Text -ne '—'){$ui.PaperInfo.Text}
    $black=if($state.Capabilities -and $state.Capabilities.BlackPositions.Count -gt 1){$ui.Black.Text}
    $drop=if($ui.DropCode.Tag -and $ui.FixedDrop.Checked){$ui.DropCode.Text}
    $profiles=if($ui.ModeProfile.Checked){
        $count=Get-ActiveCurveCount
        for($i=0;$i -lt $count;$i++){($ui.Curves[$i].Text.Trim() -split '[/\\]')[-1]}
    }
    $target=switch(Get-Choice $ui.Transport){
        'File'{($ui.Output.Text.Trim() -split '[/\\]')[-1]}
        'USB'{$ui.Usb.Text}
        'RAW'{$ui.Queue.Text}
        'TCP'{
            $hostName=$ui.HostBox.Text.Trim()
            if($hostName){
                if($hostName.Contains(':') -and -not $hostName.StartsWith('[')){$hostName='['+$hostName+']'}
                '{0}:{1}' -f $hostName,$ui.Port.Value
            }
        }
    }
    $model=$ui.Model.Text
    $caption=Get-VirageText 'PrintSummary.Title'
    if($model){$caption+=' — '}
    $ui.PrintSummaryTable.Parent.SetHeading($caption,$model)
    if($ui.StatusModel.Text -cne $model){
        $ui.StatusModel.Text=$model
        $toolTip.SetToolTip($ui.StatusModel,$model)
    }
    $values=@{
        Mode=@($mode,$depth,$black)
        Paper=@($ui.Page.Text,$paperSize,$orientation)
        Media=@($ui.Media.Text,$ui.Slot.Text)
        Resolution=@($ui.Resolution.Text)
        Direction=@($ui.Direction.Text)
        Dither=@($ui.Dither.Text,$drop)
        Curves=@($profiles)
        Destination=@($ui.Transport.Text,$target)
        Copies=@([string]([int]$ui.Copies.Value))
    }
    foreach($key in $ui.PrintSummaryRows.Keys){
        $row=$ui.PrintSummaryRows[$key]
        $caption=Get-VirageText $row.Source
        if($key -eq 'Media'){$caption+=' / '+(Get-VirageText 'Подача бумаги')}
        if($row.Caption.Text -cne $caption){
            $row.Caption.Text=$caption
            $toolTip.SetToolTip($row.Caption,$caption)
        }
        $text=($values[$key] | Where-Object {$_}) -join '  ·  '
        if(-not $text){$text='—'}
        if($row.Value.Text -cne $text){
            $row.Value.Text=$text
            $toolTip.SetToolTip($row.Value,$text)
        }
    }
}
<#
.SYNOPSIS
Synchronizes the print summary and dependent controls with current settings.

.DESCRIPTION
Keeps the command and settings-dependent controls synchronized after a GUI edit.

.INPUTS
None.
#>
function Update-Summary {
    if(-not $state.Ready){return}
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
    $ui.Negative.Enabled=[bool]($state.Capabilities.NegativeSupported -and -not $ui.ModeChart.Checked)
    $ui.CalSlot.Enabled=$ui.ModeSingle.Checked; $ui.CalLimit.Enabled=-not $ui.ModeProfile.Checked
    $ui.Start.Text=$(if((Get-Choice $ui.Transport) -eq 'File'){(Get-VirageText 'Сформировать PRN')}elseif($ui.ModeProfile.Checked){(Get-VirageText 'Печатать')}else{(Get-VirageText 'Печатать калибровку')})
    $id=Get-Choice $ui.Page
    $custom=$id -eq 'Custom'
    $ui.CustomSize.Visible=$custom;$ui.CustomSizeCaption.Visible=$custom
    $ui.PositionFields.Enabled=$ui.Position.Checked
    $size=if($custom){
        @((Get-LengthMm $ui.WidthMm),(Get-LengthMm $ui.HeightMm))
    }elseif($papers.ContainsKey($id) -and $papers[$id].Width -gt 0 -and $papers[$id].Height -gt 0){
        @(($papers[$id].Width*25.4/72),($papers[$id].Height*25.4/72))
    }
    $ui.PaperInfo.Text=if($size){
        '{0:0.##} × {1:0.##} {2}' -f ($size[0]/(Get-LengthFactor)),($size[1]/(Get-LengthFactor)),(Get-LengthSymbol)
    }else{'—'}
    $toolTip.SetToolTip($ui.PaperInfo,$(if($size){$ui.PaperInfo.Text}else{Get-VirageText 'Размер листа проверяется RIP перед отправкой.'}))
    Update-PrintSummary
    Request-PreviewUpdate
}
<#
.SYNOPSIS
Creates the controls for driver-specific print options.

.DESCRIPTION
Creates the option controls before a selected driver supplies their values and availability.

.PARAMETER Tab
Parent print tab layout for the advanced settings.

.INPUTS
None.
#>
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
        $hint=Get-VirageText ('AdvancedPrint.Hint.'+$name)
        $toolTip.SetToolTip($label,$hint)
        $toolTip.SetToolTip($combo,$hint)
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

<#
.SYNOPSIS
Repopulates driver-specific options with the current capability choices.

.DESCRIPTION
Applies model-specific capability choices and availability to controls already created.

.PARAMETER Capabilities
Resolved capability record for the current printer and black ink.

.INPUTS
None.
#>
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
                [pscustomobject]@{Value=$_.Value;Label=(Get-VirageText $_.Label)}
            })
            $preferred=if($overrides -and $overrides.ContainsKey($name)){$overrides[$name]}else{'default'}
            $field.Combo.SelectedIndex=-1
            Set-Choices $field.Combo $choices $preferred
        }
        $ui.AdvancedPrintGroup.Visible=$Capabilities.Advanced.Count -gt 0
    }finally{$ui.AdvancedPrintGroup.ResumeLayout($true)}
}

<#
.SYNOPSIS
Collects the selected advanced options for native argument construction.

.DESCRIPTION
Returns the advanced values that the command builder uses when the driver supports them.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Selected values for advanced options.
#>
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

<#
.SYNOPSIS
Refreshes the fixed-drop list for the current print mode and preserves a valid selection.

.DESCRIPTION
Queries the effective printer mode and rebuilds the choices using native drop codes.

.PARAMETER Preferred
Optional fixed-drop ID to restore if supported in the current mode.

.INPUTS
None.
#>
function Update-FixedDropControls([string]$Preferred='') {
    $driver=Get-Choice $ui.Model
    $resolution=Get-Choice $ui.Resolution
    $algorithm=Get-Choice $ui.Dither
    $choices=@()
    if($state.Capabilities -and $driver -and $resolution -and $algorithm -in @('Ordered','OrderedNew','EvenTone','HybridEvenTone','Adaptive')){
        try{$choices=@(Get-VirageFixedDropChoices $runtime $driver $resolution $algorithm)}
        catch{Add-Log $_.Exception.Message}
    }
    if($choices.Count -lt 2){
        $ui.DropCode.Tag=$null
        $ui.FixedDrop.Checked=$false
        $ui.FixedDropPanel.Visible=$false
        Update-PrintSummary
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
    Update-PrintSummary
}
<#
.SYNOPSIS
Reloads driver capabilities and updates the dependent print selectors.

.DESCRIPTION
Updates the lists of compatible media, feeds, resolutions, and advanced options after a driver
or ink change.

.PARAMETER PreferredBlack
Optional black ink ID to try to preserve.

.INPUTS
None.
#>
function Refresh-Capabilities([string]$PreferredBlack='') {
    if($state.Busy){return}
    $ready=$state.Ready; $state.Ready=$false; $ui.Form.UseWaitCursor=$true; $state.Capabilities=$null
    try {
        $driver=Get-Choice $ui.Model
        $black=if($PreferredBlack){$PreferredBlack}else{Get-Choice $ui.Black}
        if($ready){Set-VirageStatus 'Загрузка параметров модели {0}…' -Values @($ui.Model.Text)}
        $caps=Get-VirageCapabilities $runtime $driver $black
        if($caps.PageMaximumMm){
            $factor=Get-LengthFactor
            foreach($name in 'WidthMm','HeightMm'){
                $control=$ui[$name]
                $value=Get-LengthMm $control
                $entry=$state.LengthFields[$control]
                $entry.Maximum=$caps.PageMaximumMm[$name]
                $control.Maximum=$entry.Maximum/$factor
                Set-LengthMm $control $value
            }
            Update-LengthLabels
        }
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
        Update-LayoutDepthHint
        Update-AdvancedPrintControls $caps
        $state.Capabilities=$caps
        Set-PrnChannelChecks $caps.PrnChannels
        Update-PrnPreviewControls -RefreshChannels
        Update-FixedDropControls
        Set-VirageStatus 'Модель {0} · Параметры загружены' -Values @($ui.Model.Text)
        Add-Log ((Get-VirageText 'Модель: ')+$driver+(Get-VirageText '; разрешений: ')+$caps.Options.Resolution.Count+(Get-VirageText '; физических подач: ')+$caps.Options.InputSlot.Count)
    }catch{Show-Problem $_.Exception.Message}
    finally{$state.Ready=$ready;$ui.Form.UseWaitCursor=$false;$ui.Start.Enabled=$null -ne $state.Capabilities;Update-Summary}
}
<#
.SYNOPSIS
Collects the current editor values into the settings used for preview and printing.

.DESCRIPTION
Returns stable option IDs and canonical physical values for the native command builder.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. A snapshot of settings used by the print and preview commands.
#>
function Get-UiSettings {
    $weights=@();$toneWeights=@()
    for($k=0;$k -lt 3;$k++){
        $toneWeights+=,@($ui.Weights[$k]|ForEach-Object{[int]$_.Value})
        $weights+=,$(if($ui.SplitTone.Checked){@($toneWeights[$k])}else{@([int]$ui.AllWeights[$k].Value,[int]$ui.AllWeights[$k].Value,[int]$ui.AllWeights[$k].Value)})
    }
    $active=Get-ActiveCurveCount
    $inputPath=$ui.Input.Text.Trim()
    $pdfInput=''
    if($inputPath -match '\.pdf$'){
        $pdfInput=$inputPath
        $inputPath=if($state.Pdf.Source -ceq $pdfInput -and $state.Pdf.Preview){$state.Pdf.Preview.Path}else{''}
    }
    $crop=@()
    if($inputPath -and @($state.Preview.Crop).Count -eq 4 -and (Test-Path -LiteralPath $inputPath -PathType Leaf)){
        $source=Get-Item -LiteralPath $inputPath
        $stamp=$source.FullName+'|'+$source.Length+'|'+$source.LastWriteTimeUtc.Ticks
        if($state.Preview.CropSource -eq $stamp){$crop=@($state.Preview.Crop)}
    }
    return @{
        Negative=($ui.Negative.Checked -and $state.Capabilities.NegativeSupported -and -not $ui.ModeChart.Checked)
        Flip=$ui.Flip.Checked;ViewTurned=(Get-PreviewPageTurn);Crop=$crop;CropSource=$state.Preview.CropSource
        ViewCoordinates=([bool]$state.Capabilities.ViewCoordinatesSupported -and -not $state.Preview.LegacyFeedPosition)
        Language=(Get-VirageLanguage);LengthUnit=$state.LengthUnit;Driver=(Get-Choice $ui.Model);Black=(Get-Choice $ui.Black);Resolution=(Get-Choice $ui.Resolution);Media=(Get-Choice $ui.Media);Slot=(Get-Choice $ui.Slot)
        Page=(Get-Choice $ui.Page);Resampling=(Get-Choice $ui.Resampling);RasterDepth=(Get-Choice $ui.RasterDepth);Dither=(Get-Choice $ui.Dither);Direction=(Get-Choice $ui.Direction);Input=$inputPath;PdfInput=$pdfInput;Output=$ui.Output.Text.Trim()
        FixedDrop=$(if($ui.DropCode.Tag -and $ui.FixedDrop.Checked){Get-Choice $ui.DropCode}else{''})
        WidthMm=[double](Get-LengthMm $ui.WidthMm);HeightMm=[double](Get-LengthMm $ui.HeightMm);Dpi=([double]$ui.Dpi.Value*(Get-ViragePdfPreviewScale));Copies=[int]$ui.Copies.Value
        StretchPage=($state.Preview.StretchPage -and $state.Capabilities.StretchPageSupported -and -not $ui.Fit.Checked -and -not $ui.Position.Checked)
        Orientation=(Get-Choice $ui.Orientation);Fit=$ui.Fit.Checked;Rotation=(Get-Choice $ui.Rotation);Position=($ui.Position.Checked -and -not $ui.Fit.Checked);LeftMm=[double](Get-LengthMm $ui.LeftMm);TopMm=[double](Get-LengthMm $ui.TopMm)
        Mode=$(if($ui.ModeSingle.Checked){'Single'}elseif($ui.ModeChart.Checked){'Chart'}else{'Profile'});CalSlot=(Get-Choice $ui.CalSlot);CalLimit=[int]$ui.CalLimit.Value
        Curves=@(for($k=0;$k -lt 3;$k++){if($k -lt $active){$ui.Curves[$k].Text.Trim()}else{''}});Weights=$weights
        SplitTone=$ui.SplitTone.Checked;AllWeights=@($ui.AllWeights|ForEach-Object{[int]$_.Value});ToneWeights=$toneWeights
        Gamma=[int]$ui.Gamma.Value;Limit=[int]$ui.Limit.Value
        Advanced=(Get-AdvancedPrintSettings)
        PreviewPrn=$ui.PrnPreview.Checked;PrnColor=(Get-Choice $ui.PrnColor)
        PrnChannels=@(foreach($check in $ui.PrnChannelChecks){if($check.Checked -and $check.Enabled){$check.Tag.Index}})
        PrnChannelNames=@(foreach($check in $ui.PrnChannelChecks){if($check.Checked){$check.Tag.Name}})
        PrnUnweave=$ui.PrnUnweave.Checked
        Transport=(Get-Choice $ui.Transport);Host=$ui.HostBox.Text.Trim();Port=[int]$ui.Port.Value;Usb=(Get-Choice $ui.Usb);Queue=(Get-Choice $ui.Queue)
    }
}
<#
.SYNOPSIS
Persists the current GUI preferences to the settings file.

.DESCRIPTION
Serializes GUI preferences for recovery at the next startup.

.INPUTS
None.
#>
function Save-UiSettings {
    if($SelfTest){return}
    try{
        $settings=Get-UiSettings
        if($settings.PdfInput){
            $settings.Input=$settings.PdfInput
            $settings.Dpi=[double]$ui.Dpi.Value
            $settings.Crop=@();$settings.CropSource=''
        }
        $settings.Remove('PdfInput')
        $settings.AdvancedByModel=$state.AdvancedByModel
        [void][IO.Directory]::CreateDirectory((Split-Path $configPath -Parent))
        [IO.File]::WriteAllText(($configPath+'.tmp'),($settings|ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath ($configPath+'.tmp') -Destination $configPath -Force
    }catch{Add-Log ((Get-VirageText 'Настройки не сохранены: ')+$_.Exception.Message)}
}
<#
.SYNOPSIS
Restores saved preferences and selections into the available controls.

.DESCRIPTION
Applies saved stable IDs to live controls after the relevant choices are available.

.INPUTS
None.
#>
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
        foreach($key in @('Resolution','Media','Slot','Page','Resampling','RasterDepth','Dither','Direction','Rotation','Transport','CalSlot')){
            if($saved.PSObject.Properties[$key] -and ($key -ne 'Resampling' -or $state.Capabilities.ResamplingSupported)){$ctrl=$ui[$key];for($i=0;$i -lt $ctrl.Items.Count;$i++){if($ctrl.Items[$i].Value -eq [string]$saved.$key){$ctrl.SelectedIndex=$i;break}}}
        }
        $savedDrop=if($saved.PSObject.Properties['FixedDrop']){[string]$saved.FixedDrop}else{''}
        Update-FixedDropControls $savedDrop
        $ui.FixedDrop.Checked=[bool]($savedDrop -and $ui.DropCode.Tag -eq ((Get-Choice $ui.Model)+'|'+(Get-Choice $ui.Resolution)) -and
            (Get-Choice $ui.DropCode) -eq $savedDrop)
        if($saved.PSObject.Properties['Crop'] -and @($saved.Crop).Count -eq 4 -and $saved.PSObject.Properties['CropSource']){$state.Preview.Crop=@($saved.Crop);$state.Preview.CropSource=[string]$saved.CropSource}
        if($saved.PSObject.Properties['PreviewPrn']){$ui.PrnPreview.Checked=[bool]$saved.PreviewPrn}
        if($saved.PSObject.Properties['PrnColor']){
            foreach($item in $ui.PrnColor.Items){
                if($item.Value -eq $saved.PrnColor){$ui.PrnColor.SelectedItem=$item;break}
            }
        }
        foreach($check in $ui.PrnChannelChecks){
            if($saved.PSObject.Properties['PrnChannelNames']){$check.Checked=$check.Tag.Name -in $saved.PrnChannelNames}
            elseif($saved.PSObject.Properties['PrnChannels'] -and $null -ne $check.Tag.Index){$check.Checked=$check.Tag.Index -in $saved.PrnChannels}
        }
        if($saved.PSObject.Properties['PrnUnweave']){$ui.PrnUnweave.Checked=[bool]$saved.PrnUnweave}
        foreach($key in @('Input','Output')){if($saved.PSObject.Properties[$key]){$ui[$key].Text=[string]$saved.$key}}
        foreach($pair in @(@('HostBox','Host'),@('Usb','Usb'),@('Queue','Queue'))){if($saved.PSObject.Properties[$pair[1]]){$ui[$pair[0]].Text=[string]$saved.($pair[1])}}
        foreach($key in @('WidthMm','HeightMm','Dpi','Copies','LeftMm','TopMm','Gamma','Limit','CalLimit','Port')){
            if($saved.PSObject.Properties[$key]){$ctrl=$ui[$key];$value=[decimal]$saved.$key;if($key -in @('WidthMm','HeightMm','LeftMm','TopMm')){Set-LengthMm $ctrl $value}else{$ctrl.Value=[math]::Min($ctrl.Maximum,[math]::Max($ctrl.Minimum,$value))}}
        }
        if($saved.PSObject.Properties['Flip']){$ui.Flip.Checked=[bool]$saved.Flip}
        if($saved.PSObject.Properties['Negative']){$ui.Negative.Checked=[bool]$saved.Negative}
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
<#
.SYNOPSIS
Builds and displays the command for the current job settings.

.DESCRIPTION
Uses the same command construction as a print job to display a copyable preview of its
invocation.

.PARAMETER SettingsOverride
Job settings with a prepared PDF raster when resumed by the PDF worker.

.INPUTS
None.
#>
function Show-Command([hashtable]$SettingsOverride) {
    try{
        if(-not $state.Capabilities){throw (Get-VirageText 'Параметры модели не загружены.')}
        $settings=if($SettingsOverride){$SettingsOverride}else{Get-UiSettings}
        if($settings.PdfInput -and -not $settings.PdfReady){
            if(-not $state.Busy){Invoke-ViragePdfJob $settings 'Command'}
            return
        }
        $arguments=New-VirageJobArguments $settings $state.Capabilities
        Set-VirageCommand (Format-ViragePowerShellCommand (Join-Path $runtime 'virage-print.exe') $arguments)
        $ui.Tabs.SelectedTab=$ui.LogTab.Page
    }catch{Show-Problem $_.Exception.Message}
}
<#
.SYNOPSIS
Validates the current job settings and starts the native print process.

.DESCRIPTION
Stores the selected transport and cancellation information for the completion timer.

.PARAMETER SettingsOverride
Optional job settings supplied by a caller in place of the editor snapshot.

.INPUTS
None.
#>
function Start-GuiJob {
    param([hashtable]$SettingsOverride)
    if($state.Busy -or $state.DeviceTask){return}
    try{
        if(-not $state.Capabilities){throw (Get-VirageText 'Параметры модели не загружены.')}
        if(-not $SettingsOverride){Update-PrnPreviewControls -RefreshChannels}
        $settings=if($SettingsOverride){$SettingsOverride}else{Get-UiSettings}
        if($settings.PdfInput -and -not $settings.PdfReady){Invoke-ViragePdfJob $settings 'Print';return}
        $arguments=New-VirageJobArguments $settings $state.Capabilities
        if($settings.Transport -eq 'File' -and (Test-Path -LiteralPath $settings.Output)){
            if([Windows.Forms.MessageBox]::Show($ui.Form,(Get-VirageText 'Перезаписать выходной PRN-файл?'),'VirageRIP Light','YesNo','Question') -ne 'Yes'){return}
        }
        Save-UiSettings
        $state.QueueSubmission=$null;$state.QueueCancelPending=$false;$state.DirectJob=$null;$state.DirectBytes=0
        if($settings.Transport -eq 'RAW'){
            Initialize-VirageQueueControl
            $sourceName=if($settings.PdfInput){$settings.PdfInput}else{$settings.Input}
            $title=[IO.Path]::GetFileName($sourceName)+' [VirageRIP Light:'+ [guid]::NewGuid().ToString('N')+']'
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
        $state.JobFailure=$null
        $state.Streams=@(
            @{Reader=$process.StandardOutput;Task=$process.StandardOutput.ReadLineAsync();Done=$false},
            @{Reader=$process.StandardError;Task=$process.StandardError.ReadLineAsync();Done=$false;QueueReports=$true}
        )
        Set-VirageEditorsEnabled $false
        $ui.Start.Enabled=$false;$ui.Stop.Enabled=$true;$ui.Progress.Style='Marquee'
        Set-VirageStatus ('Формирование и передача · '+'00:00:00')
        $ui.Tabs.SelectedTab=$ui.LogTab.Page
    }catch{if($state.CancelEvent){$state.CancelEvent.Dispose();$state.CancelEvent=$null};Show-Problem $_.Exception.Message}
}
<#
.SYNOPSIS
Requests cancellation using the mechanism associated with the active job and transport.

.DESCRIPTION
Uses the active submission state to decide whether to signal the engine or request device or
queue cancellation.

.INPUTS
None.
#>
function Stop-GuiJob {
    if($state.Busy -and $state.Pdf.Work -and -not $state.Pdf.Work.Background){
        $state.Cancelled=$true;Stop-ViragePdfWork;return
    }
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
<#
.SYNOPSIS
Recognizes native diagnostics the GUI can explain with a specific localized message.

.DESCRIPTION
Lets the GUI display actionable localized explanations for recognized native diagnostics.

.PARAMETER Line
One line of native process diagnostics.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Message template, substitutions, and diagnostic rank for a
recognized failure.
#>
function Get-VirageNativeJobFailure([string]$Line) {
    if([string]::IsNullOrWhiteSpace($Line)){return}
    $diagnostic=$Line.Trim()
    if($diagnostic -match '^(?:RASTER|LAYOUT|PROFILE|STREAM|TIMING|RESAMPLE|INK|CANCEL|VIRAGE_SPOOL_JOB)\b' -or
       $diagnostic -match '^TIFF input:|^usage:|^--|^virage-print: .+\bplaced at \('){return}
    $message=$diagnostic -replace '^(?:virage-print|gutenprint):\s*',''
    if(-not $message -or $message -match '^(?:warning\b|\d+ non-neutral pixels\b)'){return}
    switch -Regex ($message){
        '^the calibration image mode needs an RGB ink-separation chart \(this source has (\d+) channels\)$' {
            return @{Message='Нужна калибровочная RGB-мишень. Каналов в файле: {0}. Для обычного фото выберите печать с профилем.'
                Values=@([int]$Matches[1]); Rank=4}
        }
        '^calibration slot mode needs a single-channel source$' {
            return @{Message='Для калибровки одного канала выберите изображение в градациях серого.'; Values=@(); Rank=4}
        }
        '^RGB ink selector charts require nearest-neighbour resampling$' {
            return @{Message='Resample.Chart'; Values=@(); Rank=4}
        }
        '^cannot read .+ as 8/16-bit TIFF/PGM/PPM \(-?\d+\)$' {
            return @{Message='Не удалось прочитать изображение. Проверьте формат и целостность файла.'; Values=@(); Rank=4}
        }
    }

    $rank=if($message -match '\((?:see|check) log\)|^stp_(?:start_job|end_job) failed$|^stp_print returned -?\d+$'){1}
        elseif($diagnostic -match '^(?:virage-print|gutenprint|TIFF):' -or $message -match '^(?:error|failed|cannot|invalid)\b'){3}
        else{2}
    return @{Message='Задание не выполнено. {0}'; Values=@($message); Rank=$rank}
}

<#
.SYNOPSIS
Consumes print progress and handles the final outcome on the UI thread.

.DESCRIPTION
Tracks submitted Windows jobs and opens the optional PRN preview after successful file output.

.INPUTS
None.
#>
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
                $failure=Get-VirageNativeJobFailure $line
                if($failure -and (-not $state.JobFailure -or $failure.Rank -ge $state.JobFailure.Rank)){
                    $state.JobFailure=$failure
                }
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
        Set-VirageEditorsEnabled $true
        $ui.Start.Enabled=$null -ne $state.Capabilities;$ui.Stop.Enabled=$false;$ui.Progress.Style='Blocks';$ui.Progress.Value=0
        $directTransfer=$state.LastSettings.Transport -in @('USB','TCP') -and $state.DirectBytes -gt 0
        $cancelAtPrinter=$state.Cancelled -and $directTransfer
        $failureCode=$null
        $completionLogged=$false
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
            if($state.LastSettings.Transport -eq 'File' -and $state.LastSettings.PreviewPrn -and -not $state.CloseAfterJob){
                Add-Log $ui.Status.Text -Role Success
                $completionLogged=$true
                try {
                    $legend=Get-VirageText '0 — нет капли. Коды 1–3 обозначают размеры капель в режиме печати.'
                    $maxDropCode=[int]($state.LastSettings['FixedDrop'])
                    $rasterDpiY=0
                    try {
                        $modeArgs=New-VirageJobArguments $state.LastSettings $state.Capabilities -ForPreview
                        $knownSizes=@(Get-VirageModeDropChoices $runtime $modeArgs -RasterDpiY ([ref]$rasterDpiY))
                        if($knownSizes.Count){
                            if(-not $maxDropCode){$maxDropCode=[int]$knownSizes[-1].Value}
                            $legend=(@((Get-VirageText '0 — нет капли'))+@(foreach($size in $knownSizes){
                                '{0} — {1}' -f $size.Value,$size.Size
                            })) -join '  ·  '
                        }
                    }catch{Add-Log $_.Exception.Message}
                    $previewPath=[IO.Path]::GetFullPath($state.LastSettings.Output)
                    $previewTitle=Get-VirageText 'Предпросмотр растра'
                    Add-Log ((Get-VirageText 'Запуск: ')+$previewTitle+' — '+[IO.Path]::GetFileName($previewPath)) -Role Key
                    Show-ViragePrnPreview -Owner $ui.Form -RuntimeDirectory $runtime -Palette $script:viragePalette `
                        -Path $previewPath `
                        -ColorMode $state.LastSettings.PrnColor -Channels $state.LastSettings.PrnChannels -Unweave:$state.LastSettings.PrnUnweave `
                        -ViewTurned:$state.LastSettings.ViewTurned `
                        -Title $previewTitle -FitText (Get-VirageText 'Вписать') -ErrorPrefix (Get-VirageText 'Ошибка: ') `
                        -ChannelMap $state.Capabilities.PrnChannels -MaxDropCode $maxDropCode -RasterDpiY $rasterDpiY -StatusText @{
                            Pointer=(Get-VirageText 'Наведите курсор на растр, чтобы увидеть координаты и коды капель.')
                            Selection=(Get-VirageText 'Выделите область и щёлкните внутри для увеличения. Средняя кнопка или Пробел + левая — перемещение. Esc снимает выделение.')
                            Legend=$legend
                            Unavailable=(Get-VirageText 'Коды капель недоступны.')
                        } `
                        -ToolbarHints @{
                            ZoomIn=((Get-VirageText 'Увеличить')+'. '+(Get-VirageText 'Ctrl и колесо мыши меняют масштаб вокруг курсора.'))
                            ZoomOut=((Get-VirageText 'Уменьшить')+'. '+(Get-VirageText 'Ctrl и колесо мыши меняют масштаб вокруг курсора.'))
                            Actual=(Get-VirageText 'Один пиксель растра на один пиксель экрана. Перетащите растр мышью, чтобы рассмотреть другой участок.')
                            Fit=(Get-VirageText 'Подобрать масштаб так, чтобы весь растр был виден в окне.')
                            Zoom=(Get-VirageText 'Масштаб и подгонка')
                            Width=(Get-VirageText 'Подогнать по ширине')
                            Height=(Get-VirageText 'Подогнать по высоте')
                            Shrink=(Get-VirageText 'Вписать только большие изображения')
                        } `
                        -HelpText @{
                            Caption=(Get-VirageText 'Справка')
                            Close=(Get-VirageText 'Закрыть')
                            ZoomBody=(Get-VirageText 'Выберите масштаб от 10 до 500% или используйте лупы. Четыре варианта подгонки показывают весь растр, подгоняют его по ширине или высоте либо уменьшают только большие изображения.')
                            Navigation=(Get-VirageText 'Мышь и клавиатура')
                            Wheel=(Get-VirageText 'Ctrl и колесо мыши меняют масштаб вокруг курсора.')
                            Inspection=(Get-VirageText 'Координаты и коды капель')
                            OutputTitle=('{0} › {1}' -f (Get-VirageText 'Соединение'),(Get-VirageText 'Выходной файл'))
                            Display=(Get-VirageText 'Цветной растр показывает цвета каналов. Чёрные точки показывают все выбранные чернила чёрным. QuadTone (-Q) передаёт каналы оттенками серого.')
                            Channels=(Get-VirageText 'Отметьте каналы принтера, точки которых хотите рассмотреть. Каналы без рабочей кривой неактивны. Если ничего не отметить, видны все точки из PRN.')
                            Passes=(Get-VirageText 'Диагностический режим. Перестраивает вертикальные смещения, чтобы разделить проходы печатающей головки и рассмотреть точки каждого прохода.')
                        }
                } catch {
                    Add-Log ((Get-VirageText 'Предпросмотр растра')+' — '+$_.Exception.Message) -Role Error
                }
            }
        }elseif($state.JobFailure){
            Set-VirageStatus $state.JobFailure.Message -Values $state.JobFailure.Values -Role Error
            $failureCode=$exitCode
        }else{
            Set-VirageStatus 'Движок завершился с кодом {0} без сообщения о причине.' -Values @($exitCode) -Role Error
        }
        $state.QueueSubmission=$null
        if($directTransfer){
            $state.DirectJob=@{}+$state.LastSettings
        }
        $logRole=if($cancelAtPrinter){'Warning'}elseif($exitCode -ne 0 -and (-not $state.Cancelled -or $exitCode -ne 130)){'Error'}elseif($state.Cancelled){'Warning'}else{'Success'}
        $completion=$ui.Status.Text
        if($null -ne $failureCode){$completion+=" [exit=$failureCode]"}
        if(-not $completionLogged){Add-Log $completion -Role $logRole}
        $state.JobFailure=$null
        Update-Summary;Update-CancelAvailability
        if($state.Cancelled -and $state.DirectJob){Start-DirectPrintCancellation;if($state.AuxProcess){return}}
        if($state.TempJobFile){if(Test-Path -LiteralPath $state.TempJobFile){Remove-Item -LiteralPath $state.TempJobFile};$state.TempJobFile=$null}
        if($state.CloseAfterJob){$ui.Form.Close()}
    }
}
<#
.SYNOPSIS
Enables the Windows queue shortcut when a queue can be opened.

.DESCRIPTION
Checks the active transport and selected queue before allowing Windows queue navigation.

.INPUTS
None.
#>
function Update-QueueShortcut {
    if($ui.OpenQueue){
        $ui.OpenQueue.Enabled=(Get-Choice $ui.Transport) -eq 'RAW' -and
            -not [string]::IsNullOrWhiteSpace((Get-Choice $ui.Queue))
    }
}
<#
.SYNOPSIS
Opens the selected queue in the Windows print spooler interface.

.DESCRIPTION
Uses the Windows printer interface for the selected queue so the user can inspect spooler jobs.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Builds the raster channel checkboxes from the current channel map.

.DESCRIPTION
Creates channel controls with the model's labels, colours, and enabled states.

.PARAMETER Channels
Channel records used to label and enable individual checks.

.INPUTS
None.
#>
function Set-PrnChannelChecks($Channels) {
    $checked=@($ui.PrnChannelChecks|Where-Object{$_.Checked}|ForEach-Object{$_.Tag.Name})
    $ui.PrnChannels.SuspendLayout()
    foreach($row in @($ui.PrnChannels.Controls)){$row.Dispose()}
    $ui.PrnChannelChecks=@(foreach($channel in $Channels){
        $row=[Windows.Forms.TableLayoutPanel]::new()
        $row.AutoSize=$true
        $row.AutoSizeMode='GrowAndShrink'
        $row.ColumnCount=2
        $row.RowCount=1
        $row.Margin=[Windows.Forms.Padding]::new(0,0,8,2)
        $swatch=[Windows.Forms.Panel]::new()
        $swatch.Size=[Drawing.Size]::new(12,12)
        $swatch.Margin=[Windows.Forms.Padding]::new(3,0,3,0)
        $swatch.Anchor=[Windows.Forms.AnchorStyles]::None
        $swatch.BorderStyle='FixedSingle'
        $swatch.Name='PrnInkSwatch'
        $swatch.Tag=Get-InkDisplayColor $channel.Name
        $swatch.BackColor=$swatch.Tag
        $check=[Windows.Forms.CheckBox]::new()
        $check.AutoSize=$true
        $check.Anchor='Left'
        $check.Margin=[Windows.Forms.Padding]::new(0,2,0,2)
        $check.Text=$channel.Name
        $check.Tag=$channel
        $check.Checked=$channel.Name -in $checked
        $toolTip.SetToolTip($check,$toolTip.GetToolTip($ui.PrnChannelLabel))
        $row.Controls.Add($swatch,0,0)
        $row.Controls.Add($check,1,0)
        $ui.PrnChannels.Controls.Add($row)
        $check
    })
    $ui.PrnChannels.ResumeLayout()
}

<#
.SYNOPSIS
Refreshes PRN preview option availability and optionally rebuilds the channel list.

.DESCRIPTION
Keeps raster settings available according to file output and preview selection.

.PARAMETER RefreshChannels
Rebuilds the per-channel choices from the active settings.

.INPUTS
None.
#>
function Update-PrnPreviewControls([switch]$RefreshChannels) {
    $available=(Get-Choice $ui.Transport) -eq 'File'
    $ui.PrnPreview.Enabled=$available
    $enabled=$available -and $ui.PrnPreview.Checked
    foreach($control in @($ui.PrnColor,$ui.PrnChannelLabel,$ui.PrnChannels,$ui.PrnUnweave)){
        $control.Enabled=$enabled
    }
    if($enabled -and $RefreshChannels -and $state.Capabilities){
        $active=if($ui.ModeSingle.Checked){@(Get-Choice $ui.CalSlot)}
        elseif($ui.ModeChart.Checked){@($state.Capabilities.Slots)}
        elseif(Get-ActiveCurveCount){
            try {
                $profileNames=@(Get-ViragePrnProfileChannels $runtime (Get-UiSettings))
                foreach($channel in $state.Capabilities.PrnChannels){
                    if($channel.ProfileName -in $profileNames){$channel.Name}
                }
            }
            catch {@()}
        }
        foreach($check in $ui.PrnChannelChecks){
            $check.Enabled=$null -ne $check.Tag.Index -and $check.Tag.Name -in $active
        }
    }
}
<#
.SYNOPSIS
Enables cartridge controls only for eligible output transports when editing is allowed.

.DESCRIPTION
Keeps the cartridge panel available only where a status operation can be requested.

.PARAMETER Editable
Whether current application state permits the controls to be used.

.INPUTS
None.
#>
function Update-InkStatusAvailability([bool]$Editable=$true) {
    if($ui.InkStatusGroup){
        $ui.InkStatusGroup.Enabled=$Editable -and -not ($state.Busy -or $state.DeviceTask) -and
            (Get-Choice $ui.Transport) -in @('TCP','USB','RAW')
    }
}
<#
.SYNOPSIS
Applies the requested editing state and reevaluates transport-dependent controls.

.DESCRIPTION
Applies the common editor state and refreshes controls that add transport-specific
restrictions.

.PARAMETER Enabled
Requested editor availability.

.INPUTS
None.
#>
function Set-VirageEditorsEnabled([bool]$Enabled) {
    foreach($control in $editors){$control.Enabled=$Enabled}
    if($Enabled){Update-VirageModelAvailability}
    Update-InkStatusAvailability $Enabled
}
<#
.SYNOPSIS
Shows the controls and actions for the selected output method.

.DESCRIPTION
Updates the connection controls when the output method changes and applies transport-specific
availability.

.INPUTS
None.
#>
function Update-Transport {
    Update-QueueShortcut
    if($state.ConnectionWork){$state.ConnectionWork.Current=$false}
    if($state.ConnectClient){$state.ConnectClient.Dispose();$state.ConnectClient=$null;$state.ConnectTask=$null}
    $selected=Get-Choice $ui.Transport
    Update-VirageModelAvailability
    foreach($name in @('TCP','USB','RAW','File')){$ui.TransportSections[$name].Group.Visible=$name -eq $selected}
    $methodGroup=$ui.CheckConnection.Parent.Parent
    $methodGroup.Parent.SetColumnSpan($methodGroup,$(if($selected -eq 'File'){1}else{2}))
    Update-PrnPreviewControls
    Update-InkStatusAvailability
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
    $state.InkStatusMessage=''
    if($ui.InkStatus){$ui.InkStatus.Text=''}
    if($ui.InkBars){foreach($item in @($ui.InkBars.Controls)){$item.Dispose()};$ui.InkBars.Controls.Clear()}
    Update-Summary
}
<#
.SYNOPSIS
Stores the connection result and updates the visible message.

.DESCRIPTION
Updates the button and status and requests an ink refresh after a verified success.

.PARAMETER Success
Boolean verification result, or Unverified if the connection could not be verified.

.PARAMETER Text
Message displayed for the connection result.

.INPUTS
None.
#>
function Set-ConnectionResult($Success,[string]$Text) {
    $state.ConnectionResult=$Success
    $ui.CheckConnection.Enabled=$true
    Update-ConnectionResultTheme
    $role=if($Success -is [string] -and $Success -eq 'Unverified'){'Warning'}elseif($Success){'Success'}else{'Error'}
    Set-VirageStatus $Text -Role $role -Connection
    if($Success -is [bool] -and $Success){Request-InkStatus}
}
<#
.SYNOPSIS
Applies the active theme colours to the stored connection state.

.DESCRIPTION
Maps the stored connection state to the active theme's button colours.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Refreshes the selectable devices for the current print transport.

.DESCRIPTION
Repopulates the connection device selectors from the available runtime and Windows devices.

.INPUTS
None.
#>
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
        $transport=Get-Choice $ui.Transport
        if($transport -in @('USB','RAW')){Select-VirageLocalPrinterModel $transport}
        Request-InkStatus
    }catch{Show-Problem $_.Exception.Message}
}
<#
.SYNOPSIS
Selects a print profile by its stable driver ID.

.DESCRIPTION
Leaves the current profile selected when the driver is absent from the model list.

.PARAMETER Driver
Driver ID from the printer catalog.

.INPUTS
None.
#>
function Select-ViragePrintModel([string]$Driver) {
    for($index=0;$index -lt $ui.Model.Items.Count;$index++){
        if($ui.Model.Items[$index].Value -eq $Driver){$ui.Model.SelectedIndex=$index;return}
    }
}
<#
.SYNOPSIS
Identifies a supported print profile from the chosen local connection.

.DESCRIPTION
Uses the USB display name or the exact Windows queue's name and driver. Keeps
the selected USB path or queue as the destination.

.PARAMETER Transport
The selected local output method, USB or RAW.

.INPUTS
None.
#>
function Select-VirageLocalPrinterModel([ValidateSet('USB','RAW')][string]$Transport) {
    if(-not $state.Ready -or (Get-Choice $ui.Transport) -ne $Transport){return}
    if($Transport -eq 'USB'){
        $names=@($ui.Usb.SelectedItem.Label)
    }else{
        $queueName=Get-Choice $ui.Queue
        $names=@()
        if($ui.Queue.SelectedItem){$names+= $queueName}
        if($queueName -and (Get-Command Get-Printer -ErrorAction SilentlyContinue)){
            $queue=Get-Printer -ErrorAction SilentlyContinue | Where-Object Name -eq $queueName | Select-Object -First 1
            if($queue){$names=@($queue.Name,$queue.DriverName)}
        }
    }
    Set-VirageConnectionModel (Resolve-ViragePrinterModel $names @($ui.Model.Items))
}
<#
.SYNOPSIS
Returns the current destination used to identify a connected printer.

.DESCRIPTION
Preserves the queue name, USBPRINT selector, or the TCP host and port.

.PARAMETER Transport
The current output method.

.INPUTS
None.

.OUTPUTS
System.String. Connection destination, or no value for file output.
#>
function Get-VirageConnectionTarget([string]$Transport) {
    switch($Transport){
        'USB'{Get-Choice $ui.Usb}
        'RAW'{Get-Choice $ui.Queue}
        'TCP'{
            $address=$ui.HostBox.Text.Trim()
            if($address){'{0}|{1}' -f $address,$ui.Port.Value}
        }
    }
}
# Keep the manual model selector available while connection locking is paused.
$script:lockModelToConnection=$false
<#
.SYNOPSIS
Associates an identified model with the selected connection.

.DESCRIPTION
Keeps the association in memory. An unrecognized device leaves the model
selector available.

.PARAMETER Driver
The supported driver's ID, or an empty value when it could not be identified.

.INPUTS
None.
#>
function Set-VirageConnectionModel([string]$Driver) {
    $transport=Get-Choice $ui.Transport
    $target=Get-VirageConnectionTarget $transport
    $state.ConnectionModel=if($Driver -and $target){
        @{Transport=$transport;Target=$target;Driver=$Driver}
    }
    if(-not $script:lockModelToConnection -and $state.ConnectionModel){
        Select-ViragePrintModel $Driver
    }
    Update-VirageModelAvailability
}
<#
.SYNOPSIS
Updates whether the model selector can be edited.

.DESCRIPTION
When connection locking is enabled, applies the detected profile before locking.
File output and an unrecognized destination allow manual model selection.

.INPUTS
None.
#>
function Update-VirageModelAvailability {
    if(-not $ui.Model -or -not $ui.Transport){return}
    if(-not $script:lockModelToConnection){
        $ui.Model.Enabled=-not $state.Busy
        return
    }
    $transport=Get-Choice $ui.Transport
    $binding=$state.ConnectionModel
    $locked=$false
    if($binding -and $binding.Transport -eq $transport){
        if($binding.Target -eq (Get-VirageConnectionTarget $transport)){
            if($state.Ready -and -not $state.Busy -and (Get-Choice $ui.Model) -ne $binding.Driver){
                Select-ViragePrintModel $binding.Driver
            }
            $locked=$state.Capabilities -and $state.Capabilities.Driver -eq $binding.Driver
        }else{$state.ConnectionModel=$null}
    }
    $ui.Model.Enabled=-not ($locked -or $state.Busy)
}
<#
.SYNOPSIS
Starts the appropriate connection check for the current output method.

.DESCRIPTION
Uses the selected transport to choose the device check to perform without sending a print job.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Runs a connection operation in the background so the GUI remains responsive.

.DESCRIPTION
Stores the asynchronous request for the GUI timer to collect and reports the pending status.

.PARAMETER Command
Connection command run in the background worker.

.PARAMETER Arguments
Argument values passed to that command.

.PARAMETER Status
Pending status displayed while the worker is running.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Starts discovery of Epson network printers from the connection tab.

.DESCRIPTION
Schedules printer discovery off the GUI thread so the connection tab remains responsive.

.INPUTS
None.
#>
function Start-VirageNetworkDiscovery {
    if($state.ConnectTask -or $state.ConnectionWork -or $state.Busy -or $state.DeviceTask){return}
    try {
        Start-ConnectionWork 'Get-VirageNetworkPrinterDetails' @() 'Поиск принтеров Epson в сети…'
    }catch{Show-Problem $_.Exception.Message}
}
<#
.SYNOPSIS
Presents discovered printers for selection and returns the result to the connection workflow.

.DESCRIPTION
Uses discovered addresses and available model information to populate the selection dialog.

.PARAMETER Printers
Discovered printer records offered to the user.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Selected printer record if the dialog was
confirmed.
#>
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
<#
.SYNOPSIS
Collects background discovery or connection results on the UI thread.

.DESCRIPTION
Applies the result of a completed background request and releases the worker resources.

.INPUTS
None.
#>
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
            if($work.Command -eq 'Get-VirageRawQueueConnection'){
                Add-Log ($_.Exception.GetBaseException().Message) -Role Error
                Set-ConnectionResult 'Unverified' 'Для этого порта Windows не удалось подтвердить подключение принтера.'
            }else{Set-VirageStatus ('Ошибка поиска принтеров: '+$_.Exception.GetBaseException().Message) -Role Error -Connection}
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
        $driver=Resolve-ViragePrinterModel $printer.Names @($ui.Model.Items)
        Set-VirageConnectionModel $driver
        if($driver){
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
<#
.SYNOPSIS
Completes the pending connection check and updates its displayed result.

.DESCRIPTION
Advances the pending connection check and updates the interface when it succeeds or fails.

.INPUTS
None.
#>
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
<#
.SYNOPSIS
Opens the localized program information dialog.

.DESCRIPTION
Uses the application's branding, installed version, and active language for the modal dialog.

.INPUTS
None.
#>
function Show-VirageAbout {
    $palette=$script:viragePalette
    $dialog=[Windows.Forms.Form]::new()
    try {
        $dialog.Text=Get-VirageText 'About...';$dialog.Font=$ui.Form.Font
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

        $banner=New-VirageHolidayBanner $holidayArtwork (Get-VirageText 'Holiday.Greeting') ([Drawing.Size]::new(372,150)) $palette $holidayEmblem
        $banner.Margin=[Windows.Forms.Padding]::new(0)
        $body.Controls.Add($banner)
        if($productVersion){
            $version=New-Label ((Get-VirageText 'Version {0}') -f $productVersion)
            $version.ForeColor=$palette.Muted;$version.Margin=[Windows.Forms.Padding]::new(0,10,0,14)
            $body.Controls.Add($version)
        }
        $description=New-Label 'A Windows RIP for fine-art black-and-white printing on Epson inkjet printers.'
        $description.MaximumSize=[Drawing.Size]::new(356,0)
        $description.Margin=[Windows.Forms.Padding]::new(0,0,0,12)
        $body.Controls.Add($description)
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
        $repository.LinkColor=if($palette.Mode -eq 'contrast'){$palette.Foreground}else{$ui.Wordmark.LightColor}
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
<#
.SYNOPSIS
Opens a file dialog and sets the source image selected by the user.

.DESCRIPTION
Stores the selected image path so the existing input-change event can refresh the preview.

.INPUTS
None.
#>
function Browse-Input {
    $dialog=New-Object Windows.Forms.OpenFileDialog
    if($state.Busy){$dialog.Dispose();return}
    $rasterFilter=(Get-VirageText 'Изображения TIFF / PGM / PPM|*.tif;*.tiff;*.pgm;*.ppm|Все файлы|*.*') -split '\|'
    $dialog.Filter='TIFF / PGM / PPM / PDF|'+$rasterFilter[1]+';*.pdf|'+$rasterFilter[2]+'|'+$rasterFilter[3]
    $dialog.CheckFileExists=$true
    try{if($dialog.ShowDialog($ui.Form) -eq 'OK'){$ui.Input.Text=$dialog.FileName}}finally{$dialog.Dispose()}
}
<#
.SYNOPSIS
Opens a profile dialog and writes the selected path to the supplied editor.

.DESCRIPTION
Updates the requested text field when the user confirms a profile selection.

.PARAMETER Box
Text box for the selected profile path.

.INPUTS
None.
#>
function Browse-Profile($Box) {
    $dialog=New-Object Windows.Forms.OpenFileDialog
    $dialog.Filter=(Get-VirageText 'Профили|*.quad;*.tcp;*.tiragecurves|Все файлы|*.*');$dialog.CheckFileExists=$true
    try{if($dialog.ShowDialog($ui.Form) -eq 'OK'){$Box.Text=$dialog.FileName}}finally{$dialog.Dispose()}
}
<#
.SYNOPSIS
Prompts for the path to which the current job will write its output.

.DESCRIPTION
Stores the path when the user confirms where to write the output file.

.INPUTS
None.
#>
function Browse-Output {
    $dialog=New-Object Windows.Forms.SaveFileDialog
    $dialog.Filter=(Get-VirageText 'Печатный поток PRN|*.prn');$dialog.DefaultExt='prn';$dialog.AddExtension=$true
    try{if($dialog.ShowDialog($ui.Form) -eq 'OK'){$ui.Output.Text=$dialog.FileName}}finally{$dialog.Dispose()}
}

<#
.SYNOPSIS
Refreshes the Image group title after an input change.

.DESCRIPTION
Adds the selected file name and size to the localized group title and tooltip.
The tooltip shows the file selection hint when the input is empty.

.INPUTS
None.
#>
function Update-InputInfo {
    $title=Get-VirageText 'Изображение'
    $details=''
    $hint=Get-VirageText 'Выберите файл или перетащите его в окно. Изображение обрабатывает RIP построчно.'
    $item=if($ui.Input.Text){Get-Item -LiteralPath $ui.Input.Text.Trim() -ErrorAction SilentlyContinue}
    if($item -is [IO.FileInfo]){
        $details=(Get-VirageText '{0} · {1:N1} МБ') -f $item.Name,($item.Length/1MB)
        $title+=' - '
        $hint=$details
        if($item.Extension -ieq '.pdf' -and $state.Pdf.Preview){
            $page=$state.Pdf.Preview
            $hint+='  ·  PDF {0}/{1}  ·  {2:N1} × {3:N1} mm' -f $page.Page,$page.Count,$page.WidthMm,$page.HeightMm
        }
    }
    $ui.ImageGroup.SetHeading($title,$details)
    $toolTip.SetToolTip($ui.ImageGroup,$hint)
}

<#
.SYNOPSIS
Refreshes the explanation below the source raster depth selector.

.DESCRIPTION
Describes the available depth choices for the selected print engine.

.INPUTS
None.
#>
function Update-LayoutDepthHint {
    $ui.DepthHint.Text=if($state.Capabilities -and $state.Capabilities.RasterDepthSupported){
        Get-VirageText '16 бит сохраняет точность исходника. Перевод в 8 бит уменьшает её построчно.'
    }else{
        Get-VirageText 'Сейчас — как в файле. Ручные 8/16 бит станут доступны после пересборки RIP.'
    }
}
<#
.SYNOPSIS
Shows the localized explanation for the selected resampling method.

.DESCRIPTION
Selects the resource text associated with the current resampling ID.

.INPUTS
None.
#>
function Update-ResamplingHelp {
    $method=Get-Choice $ui.Resampling
    $key=if($state.Capabilities -and -not $state.Capabilities.ResamplingSupported){'Resample.UpdateEngine'}else{'Resample.Help.'+$method}
    $description=Get-VirageText $key
    $ui.ResamplingHelp.Text=if($description -ne $key){$description}else{''}
}
<#
.SYNOPSIS
Shows the localized explanation for the selected dithering method.

.DESCRIPTION
Selects the resource text associated with the current dithering ID.

.INPUTS
None.
#>
function Update-DitherHelp {
    $algorithm=Get-Choice $ui.Dither
    $key='Dither.Help.'+$algorithm
    $description=Get-VirageText $key
    $ui.DitherHelp.Text=if($description -ne $key){$description}else{''}
}
<#
.SYNOPSIS
Rebinds the window text to the active language while retaining stable selector values.

.DESCRIPTION
Pauses child layouts during text updates and refreshes dynamic labels after translating
controls.

.INPUTS
None.
#>
function Apply-UiLanguage {
    $ui.PdfPage.AccessibleName=Get-VirageText 'Pdf.PageLabel'
    $ui.HolidayGreeting.Text="✦  "+(Get-VirageText 'Holiday.Greeting')
    $toolTip.SetToolTip($ui.HolidayGreeting,(Get-VirageText 'Holiday.Greeting'))
    if(-not $state.ContainsKey('TextBindings')){$state.TextBindings=@{};$state.HintBindings=@{}}
    $dynamic=@($state.LengthLabels|ForEach-Object{$_.Control})+@($ui.Start,$ui.Status,$ui.JobModeHint,$ui.PaperInfo,$ui.StatusModel,$ui.ImageGroup,$ui.PrintSummaryTable.Parent,$ui.PreviewInfo,$ui.PreviewClipInfo,$ui.ConnectionStatus,$ui.InkStatus,$ui.DepthHint,$ui.DitherHelp,$ui.ResamplingHelp)
    foreach($clear in $ui.CurveClear){
        $clear.AccessibleName=Get-VirageText 'Очистить'
        $toolTip.SetToolTip($clear,$clear.AccessibleName)
    }
    <#
    .SYNOPSIS
    Translates a control and its descendants using their stored source bindings.

    .DESCRIPTION
    Uses saved text bindings to translate controls without replacing their stable option
    values.

    .PARAMETER control
    Root control of the subtree to translate.

    .INPUTS
    None.
    #>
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
    <#
    .SYNOPSIS
    Pauses layout for a control tree while its translated text is updated.

    .DESCRIPTION
    Suspends each control before recursively suspending its children.

    .PARAMETER control
    Root control of the subtree being updated.

    .INPUTS
    None.
    #>
    function Suspend-TextLayout($control){$control.SuspendLayout();foreach($child in $control.Controls){Suspend-TextLayout $child}}
    <#
    .SYNOPSIS
    Resumes layout from descendants to parent after a language change.

    .DESCRIPTION
    Resumes child controls before asking the parent to perform layout.

    .PARAMETER control
    Root control of the subtree whose layout was suspended.

    .INPUTS
    None.
    #>
    function Resume-TextLayout($control){foreach($child in $control.Controls){Resume-TextLayout $child};$control.ResumeLayout($true)}
    $ready=$state.Ready;$state.Ready=$false
    Suspend-TextLayout $ui.Form
    try{
        $selectedLanguage=Get-VirageLanguage
        for($i=0;$i -lt $ui.Language.Items.Count;$i++){if($ui.Language.Items[$i].Value -eq $selectedLanguage){$ui.Language.SelectedIndex=$i;break}}
        Translate-Control $ui.Form
        Update-DitherHelp
        Update-ResamplingHelp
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
    Update-LayoutDepthHint
    if($state.Preview.Pose -and -not $state.Preview.Pending){Update-PreviewNumbers}
    $ui.Form.PerformLayout();Resize-LayoutSettings
}

# Queue operations run on worker threads; only this GUI's reported job IDs are used.

<#
.SYNOPSIS
Loads the native Windows spooler interop used to track and cancel RAW jobs.

.DESCRIPTION
Compiles the embedded C# once for identity-checked spooler queries and cancellation.

.INPUTS
None.
#>
function Initialize-VirageQueueControl {
    if('Virage.QueueControl' -as [type]){return}
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
namespace Virage {
 /// <summary>Represents the result of a Windows spooler status or cancellation request.</summary>
 public sealed class QueueResult {
  public string State;
  public string Error;
  /// <summary>Stores the classified queue state and any system error text.</summary>
  public QueueResult(string state, string error = null) { State = state; Error = error; }
 }
 /// <summary>Checks and cancels Windows RAW jobs tracked by the GUI.</summary>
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
  /// <summary>Opens the spooler handle for the named Windows queue.</summary>
  [DllImport("winspool.drv", EntryPoint="OpenPrinterW", CharSet=CharSet.Unicode, SetLastError=true)]
  static extern bool OpenPrinter(string name, out IntPtr printer, IntPtr defaults);
  /// <summary>Reads spooler job data and reports the required buffer size.</summary>
  [DllImport("winspool.drv", EntryPoint="GetJobW", SetLastError=true)]
  static extern bool GetJob(IntPtr printer, uint id, uint level, IntPtr data, uint size, out uint needed);
  /// <summary>Sends a control command for a spooler job.</summary>
  [DllImport("winspool.drv", EntryPoint="SetJobW", SetLastError=true)]
  static extern bool SetJob(IntPtr printer, uint id, uint level, IntPtr data, uint command);
  /// <summary>Releases an open spooler handle.</summary>
  [DllImport("winspool.drv", SetLastError=true)] static extern bool ClosePrinter(IntPtr printer);
  /// <summary>Converts a Win32 error into a result with Windows diagnostic text.</summary>
  static QueueResult Failure(int code) { return new QueueResult("Error", new Win32Exception(code).Message); }
  /// <summary>Recognizes spooler return codes for an unavailable job.</summary>
  static bool Gone(int code) { return code == 87 || code == 2 || code == 1168; }
  /// <summary>Checks job identity before interpreting the spooler's status flags.</summary>
  public static QueueResult Classify(uint id, string title, uint status, uint expectedId, string expectedTitle) {
   if(id != expectedId || !String.Equals(title, expectedTitle, StringComparison.Ordinal))return new QueueResult("Foreign");
   // COMPLETE only means transferred: it does not prove physical completion.
   if((status & (0x100 | 0x80)) != 0)return new QueueResult("Finished");
   if((status & 4) != 0)return new QueueResult("Deleting");
   return new QueueResult("Active");
  }
  /// <summary>Schedules a status or cancellation operation off the UI thread.</summary>
  public static Task<QueueResult> Begin(string queue, uint id, string title, bool cancel) {
   return Task.Run(() => Operate(queue, id, title, cancel));
  }
  /// <summary>Looks up the tracked job and cancels it only if its ID and title still match.</summary>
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
<#
.SYNOPSIS
Reevaluates whether there is an active job that the GUI can cancel.

.DESCRIPTION
Uses current print and queue state to decide whether the stop action can be offered.

.INPUTS
None.
#>
function Update-CancelAvailability {
    $pending=@($state.QueueJobs | Where-Object {-not $_.CancelRequested}).Count -gt 0
    $activeRip=($state.Busy -and $state.Process -and -not $state.Cancelled)
    $direct=(-not $state.Busy -and $null -ne $state.DirectJob)
    $ui.Stop.Enabled=(-not $state.DeviceTask -and -not $state.AuxProcess -and ($activeRip -or $pending -or $direct))
}
<#
.SYNOPSIS
Records the Windows queue job identified by a native submission status line.

.DESCRIPTION
Associates the spooler ID with its queue and expected title to protect against job ID reuse.

.PARAMETER Line
Native submission diagnostic containing the assigned Windows job ID.

.INPUTS
None.
#>
function Register-VirageQueueJob([string]$Line) {
    if($Line -notmatch '\AVIRAGE_SPOOL_JOB ([1-9][0-9]*)\z' -or -not $state.QueueSubmission){return}
    $id=[uint32]$Matches[1];$submission=$state.QueueSubmission
    if($submission.Id){return}
    $submission.Id=$id
    if(-not $state.QueueJobs){$state.QueueJobs=New-Object Collections.ArrayList}
    [void]$state.QueueJobs.Add(@{Queue=$submission.Queue;Id=$id;Title=$submission.Title;Task=$null;NextPoll=[DateTime]::MinValue;CancelRequested=[bool]$state.QueueCancelPending;WasCancel=$false;LastError=$null})
    Update-CancelAvailability
}
<#
.SYNOPSIS
Starts a background status or cancellation operation for one tracked Windows job.

.DESCRIPTION
Passes the queue name, job ID, and expected title to the spooler interop layer.

.PARAMETER Job
Tracked Windows job record to inspect.

.PARAMETER Cancel
Requests cancellation after verifying job identity.

.INPUTS
None.

.OUTPUTS
System.Threading.Tasks.Task[Virage.QueueResult]. Pending spooler query or cancellation.
#>
function Start-VirageQueueTask($Job,[bool]$Cancel) {
    return [Virage.QueueControl]::Begin($Job.Queue,$Job.Id,$Job.Title,$Cancel)
}
<#
.SYNOPSIS
Marks the matching tracked Windows job for cancellation.

.DESCRIPTION
Defers the request so the spooler work can run off the UI thread.

.PARAMETER Title
Expected title of the tracked print job.

.INPUTS
None.
#>
function Request-VirageQueueCancellation([string]$Title) {
    foreach($job in @($state.QueueJobs)){
        if($Title -and $job.Title -cne $Title){continue}
        $job.CancelRequested=$true;$job.NextPoll=[DateTime]::MinValue
    }
    Update-CancelAvailability
}
<#
.SYNOPSIS
Polls tracked jobs, completes cancellation requests, and removes finished records.

.DESCRIPTION
Processes completed spooler tasks and starts due work for the remaining tracked jobs.

.INPUTS
None.
#>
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

<#
.SYNOPSIS
Requests cancellation on the directly connected printer through the device tool.

.DESCRIPTION
Uses the stored destination associated with the job to request printer-side cancellation.

.INPUTS
None.
#>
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

<#
.SYNOPSIS
Tracks the selected PDF and invalidates rasters when its file or page changes.

.DESCRIPTION
Updates the page selector without opening the document on the UI thread.
Schedules the new page for the PDF worker.
#>
function Sync-ViragePdfSource {
    $pdf=$state.Pdf
    $path=$ui.Input.Text.Trim()
    if($path -notmatch '\.pdf$'){$path=''}
    $identity=$path
    $file=$null
    if($path){
        $file=Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if($file -is [IO.FileInfo]){$identity=$file.FullName+'|'+$file.Length+'|'+$file.LastWriteTimeUtc.Ticks}
    }
    if($pdf.Identity -cne $identity){
        if($state.StatusNotice.Message -like 'Pdf.*'){Set-VirageStatus 'Готово'}
        $pdf.Identity=$identity
        $pdf.Source=$path
        $pdf.Updating=$true
        try{
            $ui.PdfPage.Value=1;$ui.PdfPage.Maximum=1
            $ui.PdfPageCount.Text=''
            $toolTip.SetToolTip($ui.PdfPage,'')
        }finally{$pdf.Updating=$false}
    }
    $pdf.FilePath=if($file -is [IO.FileInfo]){$file.FullName}else{''}
    $showPage=[bool]$path
    $ui.PdfPageRow.Visible=$ui.PdfPageCaption.Visible=$showPage
    $depthRow=$ui.RasterDepthRow
    $columnSpan=if($showPage){1}else{2}
    if($depthRow.Parent.GetColumnSpan($depthRow) -ne $columnSpan){$depthRow.Parent.SetColumnSpan($depthRow,$columnSpan)}
    $key=if($file -is [IO.FileInfo]){$identity+'|'+$ui.PdfPage.Value}else{''}
    if($pdf.Key -cne $key){
        foreach($raster in $pdf.Preview,$pdf.Print){
            if($raster){Remove-Item -LiteralPath $raster.Path -ErrorAction SilentlyContinue}
        }
        if($pdf.Detail){$pdf.Detail.Dispose();$pdf.Detail=$null}
        $pdf.DetailAttempted=$false;$pdf.DetailDue=[datetime]::MinValue
        $pdf.Key=$key;$pdf.Preview=$pdf.Print=$null;$pdf.Attempted='';$pdf.Error=''
        $pdf.Due=[datetime]::UtcNow.AddMilliseconds(300)
    }
    if($path -and -not $key){$pdf.Error='Pdf.Open'}
    elseif(-not $path){$pdf.Error=''}
    $ui.PdfPage.Enabled=($ui.PdfPage.Maximum -gt 1 -and -not $state.Busy)
}

<#
.SYNOPSIS
Starts the Windows PDF renderer in an isolated PowerShell process.

.DESCRIPTION
Passes the file and page as JSON on standard input. The GUI reads the result
asynchronously, and can stop the worker without interrupting the print engine.

.PARAMETER Purpose
Preview, Detail, Print, or Command.

.PARAMETER Settings
Job snapshot used when rendering for Print or Command.
#>
function Start-ViragePdfWork([string]$Purpose,[hashtable]$Settings) {
    $pdf=$state.Pdf
    $directory=$state.Preview.Work
    [void][IO.Directory]::CreateDirectory($directory)
    $extension=if($Purpose -eq 'Detail'){'.png'}else{'.tif'}
    $target=Join-Path $directory ('pdf-'+[guid]::NewGuid().ToString('N')+$extension)
    $workerCode={
        $ErrorActionPreference='Stop'
        $ProgressPreference='SilentlyContinue'
        [Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
        [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
        try {
            # Report a failed worker in VirageRIP instead of showing an OS crash dialog.
            Add-Type -Namespace VirageRIP -Name PdfWorkerErrors -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern uint GetErrorMode();
[DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);
[DllImport("kernel32.dll")] public static extern int WerSetFlags(uint flags);
'@
            $failCriticalErrors=0x1;$noFaultBox=0x2;$werNoUi=0x20
            [void][VirageRIP.PdfWorkerErrors]::SetErrorMode(([VirageRIP.PdfWorkerErrors]::GetErrorMode() -bor $failCriticalErrors -bor $noFaultBox))
            [void][VirageRIP.PdfWorkerErrors]::WerSetFlags($werNoUi)
        }catch{[Console]::Error.WriteLine($_.Exception.Message)}
        $request=[Console]::In.ReadToEnd() | ConvertFrom-Json
        Import-Module -Name $request.Module
        $result=Export-ViragePdfPage $request.Path $request.Page $request.Target -Preview:$request.Preview -Detail:$request.Detail
        # Release WinRT and Direct2D objects before the PowerShell host tears down COM.
        [GC]::Collect();[GC]::WaitForPendingFinalizers();[GC]::Collect()
        [Console]::Write(($result | ConvertTo-Json -Compress))
    }
    $command=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($workerCode.ToString()))
    $request=@{
        Module=(Join-Path $PSScriptRoot 'Virage.Gui.Pdf.psm1');Path=$pdf.FilePath
        Page=[int]$ui.PdfPage.Value;Target=$target;Preview=($Purpose -eq 'Preview');Detail=($Purpose -eq 'Detail')
    } | ConvertTo-Json -Compress
    $exe=Join-Path ([Environment]::GetFolderPath('System')) 'WindowsPowerShell/v1.0/powershell.exe'
    $process=New-VirageProcess $exe @('-NoProfile','-NonInteractive','-Sta','-ExecutionPolicy','Bypass','-EncodedCommand',$command) $runtime ([Text.Encoding]::UTF8.GetBytes($request))
    $pdf.Work=@{
        Process=$process;Output=$process.StandardOutput.ReadToEndAsync();Error=$process.StandardError.ReadToEndAsync()
        Key=$pdf.Key;Target=$target;Purpose=$Purpose;Background=($Purpose -in @('Preview','Detail'));Settings=$Settings;Started=[datetime]::UtcNow;Cancelled=$false
    }
    if($Purpose -eq 'Preview'){$pdf.Attempted=$pdf.Key;return}
    if($Purpose -eq 'Detail'){return}
    $state.Busy=$true;$state.Cancelled=$false
    Set-VirageEditorsEnabled $false
    $ui.Start.Enabled=$false;$ui.Stop.Enabled=$true;$ui.Progress.Style='Marquee'
    Set-VirageStatus 'Pdf.Preparing'
}

<#
.SYNOPSIS
Maps the preview crop and physical scale onto the print raster.

.DESCRIPTION
Preview and print have different pixel dimensions. Positions and physical
dimensions stay in the same coordinate system.

.PARAMETER Settings
Job settings that refer to the current PDF preview raster.
#>
function Complete-ViragePdfSettings([hashtable]$Settings) {
    $pdf=$state.Pdf
    $settings=$Settings.Clone()
    if(@($settings.Crop).Count -eq 4){
        $xScale=$pdf.Print.Width/[double]$pdf.Preview.Width
        $yScale=$pdf.Print.Height/[double]$pdf.Preview.Height
        $crop=$settings.Crop
        $left=[int][math]::Floor($crop[0]*$xScale)
        $top=[int][math]::Floor($crop[1]*$yScale)
        $right=[math]::Min($pdf.Print.Width,[math]::Ceiling(($crop[0]+$crop[2])*$xScale))
        $bottom=[math]::Min($pdf.Print.Height,[math]::Ceiling(($crop[1]+$crop[3])*$yScale))
        $settings.Crop=@($left,$top,([int]($right-$left)),([int]($bottom-$top)))
    }
    $settings.Input=$pdf.Print.Path
    $settings.Dpi=$settings.Dpi*$pdf.Print.Ppi/$pdf.Preview.Ppi
    $settings.PdfReady=$true
    return $settings
}

<#
.SYNOPSIS
Prepares a PDF page before starting a job or displaying its command.

.DESCRIPTION
Uses a cached print raster for the same page. Starts a worker when the page
only has a preview raster.

.PARAMETER Settings
Current job snapshot.

.PARAMETER Purpose
Print or Command.
#>
function Invoke-ViragePdfJob([hashtable]$Settings,[string]$Purpose) {
    Sync-ViragePdfSource
    $pdf=$state.Pdf
    if($Settings.Mode -eq 'Chart'){throw (Get-VirageText 'Pdf.Calibration')}
    if($pdf.Error){throw (Get-VirageText $pdf.Error)}
    if(-not $pdf.Preview -or $Settings.Input -ne $pdf.Preview.Path){throw (Get-VirageText 'Pdf.Preparing')}
    if(-not $pdf.Print -or -not [IO.File]::Exists($pdf.Print.Path)){
        [void](New-VirageJobArguments $Settings $state.Capabilities)
        if($pdf.Work -and $pdf.Work.Purpose -eq 'Detail'){
            Stop-ViragePdfWork -Dispose
            $pdf.DetailAttempted=$false
        }
        Start-ViragePdfWork $Purpose $Settings
        return
    }
    $job=Complete-ViragePdfSettings $Settings
    if($Purpose -eq 'Print'){Start-GuiJob $job}else{Show-Command $job}
}

<#
.SYNOPSIS
Stops PDF preparation before any print data is sent.

.DESCRIPTION
Marks the worker as cancelled so the next timer tick can restore the editor.

.PARAMETER Dispose
Waits briefly and disposes the worker while closing the GUI.
#>
function Stop-ViragePdfWork([switch]$Dispose) {
    $work=$state.Pdf.Work
    if(-not $work){return}
    $work.Cancelled=$true
    if(-not $work.Process.HasExited){try{$work.Process.Kill()}catch{}}
    if($Dispose){
        [void]$work.Process.WaitForExit(2000);$work.Process.Dispose();$state.Pdf.Work=$null
        foreach($path in $work.Target,($work.Target+'.partial')){Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue}
    }
}

<#
.SYNOPSIS
Collects finished PDF work and schedules a requested preview.

.DESCRIPTION
Ignores stale results, reports renderer errors and resumes a waiting print
job only after a valid raster arrives.
#>
function Pump-ViragePdfWork {
    $pdf=$state.Pdf
    $work=$pdf.Work
    if(-not $work){
        if(-not $state.Busy -and $pdf.Key -and $pdf.Attempted -ne $pdf.Key -and [datetime]::UtcNow -ge $pdf.Due){
            try{Start-ViragePdfWork 'Preview'}catch{
                $pdf.Attempted=$pdf.Key;$pdf.Error='Pdf.Unavailable'
                Add-Log $_.Exception.Message -Role Error
                Request-PreviewUpdate
            }
        }elseif(-not $state.Busy -and $pdf.Preview -and -not $pdf.DetailAttempted -and
            $state.Preview.PageViewScale -gt 1 -and [datetime]::UtcNow -ge $pdf.DetailDue){
            $pdf.DetailAttempted=$true
            try{Start-ViragePdfWork 'Detail'}catch{Add-Log $_.Exception.Message -Role Warning}
        }
        return
    }
    $process=$work.Process
    if(-not $process.HasExited){
        if(([datetime]::UtcNow-$work.Started).TotalSeconds -gt 90){
            $work.TimedOut=$true
            try{$process.Kill()}catch{}
        }
        return
    }
    if(-not $work.Output.IsCompleted -or -not $work.Error.IsCompleted){return}
    $pdf.Work=$null
    $result=$null
    try {
        $stdout=$work.Output.GetAwaiter().GetResult()
        $stderr=$work.Error.GetAwaiter().GetResult()
        if($work.TimedOut){$result=[pscustomobject]@{Error='Timeout'}}
        elseif(-not $work.Cancelled){
            if($process.ExitCode -ne 0){throw "PDF worker exited with code $($process.ExitCode). $stderr"}
            $result=$stdout | ConvertFrom-Json -ErrorAction Stop
            if(-not $result -or (-not $result.Error -and
                ($result.Path -ne $work.Target -or -not [IO.File]::Exists($work.Target) -or $result.Ppi -le 0))){
                throw 'The PDF worker returned no raster.'
            }
        }
    }catch{
        $result=[pscustomobject]@{Error='Render';Detail=$_.Exception.Message}
    }finally{$process.Dispose()}
    if(-not $work.Background){
        $state.Busy=$false
        Set-VirageEditorsEnabled $true
        $ui.Start.Enabled=$null -ne $state.Capabilities;$ui.Stop.Enabled=$false;$ui.Progress.Style='Blocks'
        if($state.CloseAfterJob){$ui.Form.Close();return}
    }
    Sync-ViragePdfSource
    if($work.Key -cne $pdf.Key -or $work.Cancelled -or $result.Error){
        foreach($path in $work.Target,($work.Target+'.partial')){
            Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue
        }
        if($work.Cancelled){Set-VirageStatus 'RIP остановлен' -Role Warning;return}
        if($work.Key -cne $pdf.Key){Request-PreviewUpdate;return}
        $key='Pdf.'+$result.Error
        if($result.Detail){Add-Log $result.Detail -Role Error}
        if($work.Purpose -eq 'Detail'){return}
        if($work.Purpose -eq 'Preview'){
            $pdf.Error=$key
            Set-VirageStatus $key -Role Error
            Request-PreviewUpdate
        }else{Show-Problem (Get-VirageText $key)}
        return
    }
    if($work.Purpose -eq 'Detail'){
        try{
            $image=[Drawing.Image]::FromFile($work.Target)
            try{
                if([long]$image.Width*$image.Height -gt 12e6 -or [math]::Max($image.Width,$image.Height) -gt 6144){
                    throw 'PDF detail raster exceeds the preview limit.'
                }
                $pdf.Detail=[Drawing.Bitmap]::new($image)
            }finally{$image.Dispose()}
            $ui.PreviewCanvas.Invalidate()
        }catch{Add-Log $_.Exception.Message -Role Warning}
        finally{Remove-Item -LiteralPath $work.Target -ErrorAction SilentlyContinue}
        return
    }
    if($work.Purpose -eq 'Preview'){
        if($state.StatusNotice.Message -like 'Pdf.*'){Set-VirageStatus 'Готово'}
        $pdf.Preview=$result
        $ui.PdfPage.Maximum=$result.Count
        $ui.PdfPage.Enabled=$result.Count -gt 1
        $ui.PdfPageCount.Text='/ '+$result.Count
        $toolTip.SetToolTip($ui.PdfPage,('{0:N1} × {1:N1} mm' -f $result.WidthMm,$result.HeightMm))
        Update-InputInfo
        Request-PreviewUpdate
        return
    }
    $pdf.Print=$result
    Add-Log ('PDF · {0}/{1} · {2:N0} ppi' -f $result.Page,$result.Count,$result.Ppi)
    $job=Complete-ViragePdfSettings $work.Settings
    if($work.Purpose -eq 'Print'){Start-GuiJob $job}else{Set-VirageStatus 'Готово';Show-Command $job}
}

<#
.SYNOPSIS
Converts the PDF placement PPI to the raster used by the preview.

.OUTPUTS
System.Double. Multiplier for the PPI entered in the layout controls.
#>
function Get-ViragePdfPreviewScale {
    # 360 is the layout control's reference PPI for the PDF's original size.
    if($state.Pdf.Preview){return $state.Pdf.Preview.Ppi/360.0}
    return 1.0
}
