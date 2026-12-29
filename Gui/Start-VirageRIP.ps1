# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Starts the VirageRIP Light graphical interface.

.DESCRIPTION
Loads the WinForms interface, printer catalog and saved preferences. Also runs
the GUI self-tests when requested.

.PARAMETER RuntimeDirectory
Directory containing virage-print.exe and the printer XML data. The launcher
looks for the built runtime if omitted.

.PARAMETER SelfTest
Runs the GUI checks, including local PRN generation, without sending a print job.

.PARAMETER PreviewSelfTest
Runs the GUI preview checks and skips the print-job fixtures.

.PARAMETER ReportPath
Optional path for the self-test JSON report.

.PARAMETER ScreenshotPath
Optional path for the first self-test PNG screenshot. Additional views use
related filenames in the same directory.

.PARAMETER TestWorkDirectory
Parent directory for self-test fixtures. The test creates a separate run folder.

.EXAMPLE
./Gui/Start-VirageRIP.ps1 -RuntimeDirectory ./dist
Starts the GUI with the runtime built in dist.

.EXAMPLE
./Gui/Start-VirageRIP.ps1 -PreviewSelfTest -RuntimeDirectory ./dist
Runs the GUI preview checks using the runtime built in dist.

.COMPONENT
VirageRIP GUI
#>

param([string]$RuntimeDirectory='', [switch]$SelfTest, [switch]$PreviewSelfTest, [string]$ReportPath='', [string]$ScreenshotPath='', [string]$TestWorkDirectory='')
$ErrorActionPreference='Stop'
if($PreviewSelfTest){$SelfTest=$true}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$script:splash=$null
trap {
    if($splash){Stop-VirageSplash $splash}
    if(-not $SelfTest){
        $prefix='Unable to open VirageRIP Light: '
        if(Get-Command Get-VirageText -ErrorAction SilentlyContinue){$prefix=Get-VirageText 'Не удалось открыть VirageRIP Light: '}
        [void][Windows.Forms.MessageBox]::Show(($prefix+$_.Exception.Message),'VirageRIP Light','OK','Error')
    }else{Write-Host $_.Exception.ToString()}
    exit 1
}
[Windows.Forms.Application]::EnableVisualStyles()
if([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA'){throw 'Start the GUI through VirageRIP.exe (STA mode).'}
if(-not $RuntimeDirectory){$RuntimeDirectory=Split-Path $PSScriptRoot -Parent}
$RuntimeDirectory=[IO.Path]::GetFullPath($RuntimeDirectory)
if(-not(Test-Path -LiteralPath (Join-Path $RuntimeDirectory 'virage-print.exe') -PathType Leaf)){
    $builtRuntime=Join-Path $RuntimeDirectory 'dist'
    if(-not(Test-Path -LiteralPath (Join-Path $builtRuntime 'virage-print.exe') -PathType Leaf)){
        throw 'virage-print.exe was not found beside the GUI launcher or in dist.'
    }
    $RuntimeDirectory=$builtRuntime
}
. (Join-Path $PSScriptRoot 'Virage.Gui.Theme.ps1')
. (Join-Path $PSScriptRoot 'Virage.Gui.Splash.ps1')
Import-Module (Join-Path $PSScriptRoot 'Virage.Gui.Localization.psm1') -Force
$startupLanguage='en-US'
if(-not $SelfTest){
    try{
        $preferences=Get-Content -LiteralPath (Join-Path $env:LOCALAPPDATA 'VirageRIP/gui.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
        $startupLanguage=Resolve-VirageLanguage ([string]$preferences.Language)
    }catch{}
}
$splashLogo=Join-Path $PSScriptRoot 'Assets/VirageRIP-logo-v2.png'
if(-not(Test-Path -LiteralPath $splashLogo -PathType Leaf)){$splashLogo=Join-Path (Split-Path $PSScriptRoot -Parent) 'Installer/Assets/VirageRIP-logo-v2.png'}
$script:holidayArtwork=Join-Path $PSScriptRoot 'Assets/VirageRIP-winter.jpg'
if(-not [IO.File]::Exists($holidayArtwork)){$script:holidayArtwork=Join-Path (Split-Path $PSScriptRoot -Parent) 'Installer/Assets/VirageRIP-winter.jpg'}
$script:holidayEmblem=Join-Path (Split-Path $holidayArtwork -Parent) 'VirageRIP-icon-v2.png'
Set-VirageLanguage $startupLanguage
$startupGreeting=Get-VirageText 'Holiday.Greeting'
$startupMessages=@{modules=(Get-VirageText 'Loading interface modules...');catalog=(Get-VirageText 'Loading printers and paper sizes...');interface=(Get-VirageText 'Preparing the workspace...');settings=(Get-VirageText 'Loading printer options and preferences...');ready=(Get-VirageText 'Готово')}
Set-VirageLanguage 'en-US'
$script:splash=Start-VirageSplash -LogoPath $splashLogo -Language $startupLanguage -Messages $startupMessages -Palette (Get-VirageThemePalette (Get-VirageSystemTheme)) `
    -HolidayArtwork $holidayArtwork -HolidayEmblem $holidayEmblem -HolidayGreeting $startupGreeting -Hidden:$SelfTest
Import-Module (Join-Path $PSScriptRoot 'Virage.Gui.Core.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'Virage.Gui.PrnPreview.psm1')
. (Join-Path $PSScriptRoot 'Virage.Gui.Forms.ps1')
. (Join-Path $PSScriptRoot 'Virage.Gui.Preview.ps1')
. (Join-Path $PSScriptRoot 'Virage.Gui.Tools.ps1')
$script:runtime=$RuntimeDirectory
$script:ui=@{}
$script:state=@{Ready=$false;Busy=$false;CancelEvent=$null;CloseAfterJob=$false;Process=$null;Streams=@();QueueJobs=(New-Object Collections.ArrayList);QueueSubmission=$null;QueueCancelPending=$false;Cancelled=$false;Capabilities=$null;ConnectClient=$null;ConnectTask=$null;ConnectionWork=$null;ConnectionStarted=$null;Started=$null;LastSettings=$null}
$state.Pdf=@{Source='';Identity='';Key='';Attempted='';Due=[datetime]::MinValue;Preview=$null;Print=$null;Work=$null;Error='';Updating=$false
    Detail=$null;DetailAttempted=$false;DetailDue=[datetime]::MinValue}
$script:configPath=Join-Path $env:LOCALAPPDATA 'VirageRIP/gui.json'
Set-VirageSplashStatus $splash 'catalog'
$script:papers=Get-ViragePaperCatalog $runtime
$script:models=@(Get-VirageCatalog $runtime)
$script:toolTip=New-Object Windows.Forms.ToolTip
$script:guiIcon=$null
$script:font=New-Object Drawing.Font('Segoe UI',10)
$script:editors=New-Object 'Collections.Generic.List[Windows.Forms.Control]'

Set-VirageSplashStatus $splash 'interface'
# Layout uses native Windows controls. PDF rendering runs in a separate process.
$ui.Form=New-Object Windows.Forms.Form
$iconPath=Join-Path $runtime 'VirageRIP.exe'
$script:productVersion=''
if(Test-Path -LiteralPath $iconPath -PathType Leaf){
    $guiIcon=[Drawing.Icon]::ExtractAssociatedIcon($iconPath)
    if($guiIcon){$ui.Form.Icon=$guiIcon}
    $script:productVersion=[Diagnostics.FileVersionInfo]::GetVersionInfo($iconPath).ProductVersion
}
if(-not $productVersion){
    $versionOutput=(Invoke-VirageQuery $runtime 'virage-print.exe' @('--version')).Output
    if($versionOutput -match '^VirageRIP Light\s+([^;\s]+)'){$script:productVersion=$Matches[1]}
}
$ui.Form.Text=(('VirageRIP Light '+$productVersion).Trim())
$ui.Form.Font=$font;$ui.Form.Size=New-Object Drawing.Size(1280,880)
$ui.Form.MinimumSize=New-Object Drawing.Size(1120,760);$ui.Form.StartPosition='CenterScreen';$ui.Form.AutoScaleMode='Dpi';$ui.Form.AllowDrop=$true
$ui.Form.SizeGripStyle='Show'
# Leave the corner of the form exposed for the native size grip.
$gripMargin=[Windows.Forms.SystemInformation]::VerticalScrollBarWidth
$ui.Form.Padding=[Windows.Forms.Padding]::new(0,0,$gripMargin,0)
$root=New-Object Windows.Forms.TableLayoutPanel
$root.Dock='Fill';$root.ColumnCount=1;$root.RowCount=4;$root.Padding=[Windows.Forms.Padding]::new(12,12,[math]::Max(0,12-$gripMargin),12)
[void]$root.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
foreach($height in @(48,-1,52,24)){
    [void]$root.RowStyles.Add($(if($height -eq -1){New-Object Windows.Forms.RowStyle('Percent',100)}else{New-Object Windows.Forms.RowStyle('Absolute',$height)}))
}
$ui.Form.Controls.Add($root)
$header=New-Object Windows.Forms.TableLayoutPanel
$header.ColumnCount=5;$header.RowCount=1;$header.Dock='Fill'
$header.Margin=New-Object Windows.Forms.Padding(0)
foreach($column in @('AutoSize','Percent','AutoSize','AutoSize','AutoSize')){
    [void]$header.ColumnStyles.Add($(if($column -eq 'Percent'){New-Object Windows.Forms.ColumnStyle('Percent',100)}else{New-Object Windows.Forms.ColumnStyle('AutoSize')}))
}
[void]$header.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
$ui.Wordmark=New-Object VirageRIP.Wordmark
$ui.Wordmark.Font=New-Object Drawing.Font('Segoe UI Semibold',18)
$ui.Wordmark.Anchor='Left';$ui.Wordmark.Margin=New-Object Windows.Forms.Padding(0)
$header.Controls.Add($ui.Wordmark,0,0)
$subtitle=New-Label (Get-VirageText 'Потоковая печать · TIFF 8/16 бит')
$subtitle.ForeColor=(Get-VirageThemeColor 'Muted')
$subtitle.AutoSize=$false;$subtitle.AutoEllipsis=$true;$subtitle.Dock='Fill';$subtitle.TextAlign='MiddleLeft'
$subtitle.Margin=[Windows.Forms.Padding]::new(0)
$headingLines=[Windows.Forms.TableLayoutPanel]::new()
$headingLines.Dock='Fill';$headingLines.ColumnCount=1;$headingLines.RowCount=2
$headingLines.Margin=[Windows.Forms.Padding]::new(18,0,0,0)
foreach($row in 0,1){[void]$headingLines.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',50))}
$headingLines.Controls.Add($subtitle,0,0)
$ui.HolidayGreeting=New-Label ''
$ui.HolidayGreeting.AutoSize=$false;$ui.HolidayGreeting.AutoEllipsis=$true
$ui.HolidayGreeting.Dock='Fill';$ui.HolidayGreeting.TextAlign='MiddleLeft';$ui.HolidayGreeting.UseMnemonic=$false
$ui.HolidayGreeting.Margin=[Windows.Forms.Padding]::new(0)
$headingLines.Controls.Add($ui.HolidayGreeting,0,1)
$header.Controls.Add($headingLines,1,0)
$languageLabel=New-Label (Get-VirageText 'Language')
$languageLabel.Anchor='Right';$languageLabel.Margin=New-Object Windows.Forms.Padding(16,0,8,0)
$header.Controls.Add($languageLabel,2,0)
$languageCell=New-Object Windows.Forms.Panel
$languageCell.Dock='Fill';$languageCell.Width=210
$languageCell.MinimumSize=[Drawing.Size]::new(210,0)
$languageCell.Margin=New-Object Windows.Forms.Padding(0)
$ui.Language=New-Combo
$ui.Language.Dock='None';$ui.Language.Anchor='Top,Left,Right';$ui.Language.Width=$languageCell.Width
$ui.Language.Margin=New-Object Windows.Forms.Padding(0)
$languageCell.Tag=$ui.Language
$languageCell.Add_Layout({
    param($sender,$eventArgs)
    $combo=$sender.Tag
    $top=[int][math]::Floor(($sender.ClientSize.Height-$combo.Height)/2)
    if($combo.Top -ne $top){$combo.Top=$top}
})
Set-Choices $ui.Language @(Get-VirageLanguages) 'en-US'
$languageCell.Controls.Add($ui.Language)
$header.Controls.Add($languageCell,3,0)
$ui.About=New-Button (Get-VirageText 'About')
$ui.About.Margin=[Windows.Forms.Padding]::new(12,0,0,0)
$ui.About.Add_Click({Show-VirageAbout})
$header.Controls.Add($ui.About,4,0)
$root.Controls.Add($header,0,0)
$ui.Language.Add_SelectedIndexChanged({if($state.Ready){Set-VirageLanguage (Get-Choice $ui.Language);Apply-UiLanguage;Save-UiSettings}})

$ui.Tabs=New-Object VirageRIP.ThemedTabs;$ui.Tabs.Dock='Fill';$root.Controls.Add($ui.Tabs,0,1)
$layoutTab=Add-Tab (Get-VirageText 'Размещение');$printTab=Add-Tab (Get-VirageText 'Печать');$profileTab=Add-Tab (Get-VirageText 'Кривые');$calTab=Add-Tab (Get-VirageText 'Калибровка');$connectionTab=Add-Tab (Get-VirageText 'Соединение');$maintenanceTab=Add-Tab (Get-VirageText 'Maintenance');$ui.LogTab=Add-Tab (Get-VirageText 'Журнал')
# Buffer each tab page and its layout body when switching tabs.
$tabBufferProperty=[Windows.Forms.Control].GetProperty('DoubleBuffered',[Reflection.BindingFlags]'Instance,NonPublic')
foreach($page in $ui.Tabs.TabPages){
    $tabBufferProperty.SetValue($page,$true,$null)
    foreach($body in $page.Controls){$tabBufferProperty.SetValue($body,$true,$null)}
}

$imageSection=Add-Section $layoutTab (Get-VirageText 'Изображение');$section=$imageSection;$ui.Input=New-Text
$browse=New-Button (Get-VirageText 'Открыть…');$browse.Anchor='Top,Left';$browse.Add_Click({Browse-Input})
Add-Row $section 'TIFF / PGM / PPM / PDF' $ui.Input $browse
$fileCaption=$section.Table.GetControlFromPosition(0,$section.Table.GetRow($ui.Input))
$fileCaption.AutoSize=$false;$fileCaption.AutoEllipsis=$true;$fileCaption.Dock='Fill';$fileCaption.TextAlign='MiddleLeft'
$ui.RasterDepthRow=[Windows.Forms.TableLayoutPanel]::new()
$rasterRow=$ui.RasterDepthRow
$rasterRow.AutoSize=$true;$rasterRow.Dock='Fill';$rasterRow.Margin=[Windows.Forms.Padding]::new(0)
$rasterRow.ColumnCount=2;$rasterRow.RowCount=1
[void]$rasterRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
[void]$rasterRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
$ui.RasterDepth=New-Combo
Set-Choices $ui.RasterDepth @([pscustomobject]@{Value='auto';Label=(Get-VirageText 'Как в исходном файле')},[pscustomobject]@{Value='8';Label=(Get-VirageText '8 бит на канал')},[pscustomobject]@{Value='16';Label=(Get-VirageText '16 бит на канал')}) 'auto'
$rasterRow.Controls.Add($ui.RasterDepth,0,0)

$ui.PdfPageRow=[Windows.Forms.TableLayoutPanel]::new()
$ui.PdfPageRow.AutoSize=$true;$ui.PdfPageRow.AutoSizeMode='GrowAndShrink';$ui.PdfPageRow.Dock='Fill'
$ui.PdfPageRow.Margin=[Windows.Forms.Padding]::new($browse.Margin.Left,0,0,0)
$ui.PdfPageRow.ColumnCount=2;$ui.PdfPageRow.RowCount=1
for($column=0;$column -lt 2;$column++){
    [void]$ui.PdfPageRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
}
$ui.PdfPageCaption=New-Label 'PDF'
$ui.PdfPageCaption.Margin=[Windows.Forms.Padding]::new(6,0,2,0)
$toolTip.SetToolTip($ui.PdfPageCaption,(Get-VirageText 'Pdf.PageLabel'))
$rasterRow.Controls.Add($ui.PdfPageCaption,1,0)
$ui.PdfPage=New-Number 1 1 1
$ui.PdfPage.Width=58;$ui.PdfPage.Margin=[Windows.Forms.Padding]::new(0,0,2,0)
$ui.PdfPage.AccessibleName=Get-VirageText 'Pdf.PageLabel'
$editors.Add($ui.PdfPage)
$ui.PdfPageCount=New-Label ''
$ui.PdfPageCount.Margin=[Windows.Forms.Padding]::new(2,0,3,0)
$ui.PdfPageRow.Controls.Add($ui.PdfPage,0,0)
$ui.PdfPageRow.Controls.Add($ui.PdfPageCount,1,0)
$ui.PdfPageRow.Visible=$ui.PdfPageCaption.Visible=$false
$ui.PdfPage.Add_ValueChanged({if($state.Ready -and -not $state.Pdf.Updating){Request-PreviewUpdate}})
Add-Row $section (Get-VirageText 'Передача растра в RIP') $rasterRow $ui.PdfPageRow
$section.Table.SetColumnSpan($rasterRow,2)
$ui.RasterDepthLabel=$section.Table.GetControlFromPosition(0,$section.Table.GetRow($rasterRow))
$ui.RasterDepthLabel.AutoSize=$false;$ui.RasterDepthLabel.AutoEllipsis=$true
$ui.RasterDepthLabel.Dock='Fill';$ui.RasterDepthLabel.TextAlign='MiddleLeft'
$imageRowHeight=[math]::Max($ui.Input.PreferredHeight+$ui.Input.Margin.Vertical,
    $ui.RasterDepth.PreferredHeight+$ui.RasterDepth.Margin.Vertical)
foreach($rowStyle in $section.Table.RowStyles){
    $rowStyle.SizeType='Absolute';$rowStyle.Height=$imageRowHeight
}
$ui.DepthHint=Add-Note $section ''
$ui.ImageGroup=$imageSection.Group
Update-InputInfo
$ui.Input.Add_TextChanged({Update-InputInfo})
$printTab.Body.ColumnCount=2
$printTab.Body.ColumnStyles.Clear()
[void]$printTab.Body.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',52))
[void]$printTab.Body.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',48))
$section=Add-Section $printTab (Get-VirageText 'Принтер и бумага')
$section.Group.Margin=[Windows.Forms.Padding]::new(0,0,6,8)
$section.Table.ColumnStyles[0].Width=156
$section.Group.Anchor='Left,Top,Right'
$ui.Model=New-Combo;Set-Choices $ui.Model $models 'escp2-p600';Add-Row $section (Get-VirageText 'Модель принтера') $ui.Model
$ui.Black=New-Combo
Set-Choices $ui.Black @([pscustomobject]@{Value='Installed';Label=(Get-VirageText 'Установленный чёрный')},[pscustomobject]@{Value='Photo';Label=(Get-VirageText 'Photo Black')},[pscustomobject]@{Value='Matte';Label=(Get-VirageText 'Matte Black')}) 'Installed'
Add-Row $section (Get-VirageText 'Чёрные чернила') $ui.Black
$ui.BlackLabel=$section.Table.GetControlFromPosition(0,$section.Table.RowCount-1)
$ui.Media=New-Combo
Add-Row $section (Get-VirageText 'Тип бумаги') $ui.Media
$ui.Page=New-Combo
$ui.PaperInfo=New-Label ''
$ui.PaperInfo.ForeColor=Get-VirageThemeColor 'Muted'
$ui.PaperInfo.MaximumSize=[Drawing.Size]::new(145,0)
Add-Row $section (Get-VirageText 'Формат листа') $ui.Page $ui.PaperInfo
$ui.CustomSize=New-Flow;$ui.CustomSize.AutoSizeMode='GrowAndShrink';$ui.WidthMm=New-Number 1 5000 105 1;$ui.HeightMm=New-Number 1 5000 148 1
foreach($control in @((New-LengthLabel 'Ширина, мм'),$ui.WidthMm,(New-LengthLabel 'Высота, мм'),$ui.HeightMm)){$ui.CustomSize.Controls.Add($control)}
Add-Row $section (Get-VirageText 'Свой размер') $ui.CustomSize
$ui.CustomSizeCaption=$section.Table.GetControlFromPosition(0,$section.Table.GetRow($ui.CustomSize))
$ui.Slot=New-Combo
Add-Row $section (Get-VirageText 'Подача бумаги') $ui.Slot
$ui.Resolution=New-Combo
Add-Row $section (Get-VirageText 'Разрешение') $ui.Resolution
$ui.Resampling=New-Combo
Set-Choices $ui.Resampling @(
    [pscustomobject]@{Value='driver';Label=(Get-VirageText 'Resample.Direct')}
    [pscustomobject]@{Value='auto';Label=(Get-VirageText 'Resample.Auto')}
    [pscustomobject]@{Value='nearest';Label=(Get-VirageText 'Resample.Nearest')}
    [pscustomobject]@{Value='bilinear';Label=(Get-VirageText 'Resample.Bilinear')}
    [pscustomobject]@{Value='mitchell';Label='Mitchell–Netravali'}
    [pscustomobject]@{Value='lanczos3';Label='Lanczos-3'}
) 'driver'
$ui.Resampling.Enabled=Get-ViragePreviewSupport $runtime -Resampling
Add-Row $section (Get-VirageText 'Resample.Caption') $ui.Resampling
$ui.ResamplingHelp=Add-Note $section ''
$ui.ResamplingHelp.MaximumSize=[Drawing.Size]::new(280,0)
$ui.Resampling.Add_SelectedIndexChanged({Update-ResamplingHelp})
$ui.Direction=New-Combo;Add-Row $section (Get-VirageText 'Направление печати') $ui.Direction
$ui.Dither=New-Combo;Add-Row $section (Get-VirageText 'Дизеринг') $ui.Dither
$ui.DitherHelp=Add-Note $section ''
$ui.DitherHelp.MaximumSize=[Drawing.Size]::new(280,0)
$section.Table.Add_SizeChanged({
    param($sender,$eventArgs)
    foreach($note in @($ui.ResamplingHelp,$ui.DitherHelp)){
        $width=$sender.ClientSize.Width-$note.Margin.Horizontal
        if($width -gt 0 -and $note.MaximumSize.Width -ne $width){
            $note.MaximumSize=[Drawing.Size]::new($width,0)
        }
    }
})
$ui.Dither.Add_SelectedIndexChanged({Update-DitherHelp})
$ui.FixedDropPanel=New-Flow
$ui.FixedDropPanel.AutoSizeMode='GrowAndShrink'
$ui.FixedDrop=New-Object Windows.Forms.CheckBox
$ui.FixedDrop.Text=Get-VirageText 'Печатать каплями одного размера'
$ui.FixedDrop.AutoSize=$true
$ui.DropCode=New-Combo
$ui.DropCode.MinimumSize=New-Object Drawing.Size(135,0)
$ui.DropCode.Enabled=$false
$ui.FixedDropPanel.Controls.Add($ui.FixedDrop)
$ui.FixedDropPanel.Controls.Add($ui.DropCode)
$ui.FixedDropPanel.Visible=$false
Add-WideControl $section $ui.FixedDropPanel
$ui.FixedDrop.Add_CheckedChanged({$ui.DropCode.Enabled=$ui.FixedDrop.Checked})
Initialize-AdvancedPrintControls $printTab
$section=Add-Section $layoutTab (Get-VirageText 'Размещение и печать')
$unitPanel=[Windows.Forms.TableLayoutPanel]::new()
$ui.Orientation=[Windows.Forms.TableLayoutPanel]::new()
foreach($radioPanel in @($unitPanel,$ui.Orientation)){
    $radioPanel.ColumnCount=2;$radioPanel.RowCount=1
    $radioPanel.AutoSize=$true;$radioPanel.Dock='Fill';$radioPanel.Margin=[Windows.Forms.Padding]::new(0)
    [void]$radioPanel.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',112))
    [void]$radioPanel.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
}
$ui.LengthUnits=@{}
foreach($pair in @(@('mm','Millimeters (mm)'),@('in','Inches (in)'))){
    $radio=New-Object Windows.Forms.RadioButton
    $radio.Text=$pair[0];$radio.Tag=$pair[0];$radio.AutoSize=$true
    $radio.Anchor='Left'
    $toolTip.SetToolTip($radio,(Get-VirageText $pair[1]))
    $ui.LengthUnits[$pair[0]]=$radio
    $unitPanel.Controls.Add($radio,$unitPanel.Controls.Count,0)
}
$ui.LengthUnits['mm'].Checked=$true
$unitPanel.ColumnCount=3
$unitPanel.ColumnStyles[1].SizeType='AutoSize'
[void]$unitPanel.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
$copyPanel=[Windows.Forms.TableLayoutPanel]::new()
$copyPanel.AutoSize=$true;$copyPanel.Dock='Fill';$copyPanel.Margin=[Windows.Forms.Padding]::new(0)
$copyPanel.ColumnCount=2;$copyPanel.RowCount=1
[void]$copyPanel.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
[void]$copyPanel.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
$copiesCaption=New-Label (Get-VirageText 'Копий')
$copiesCaption.AutoSize=$false;$copiesCaption.AutoEllipsis=$true;$copiesCaption.Dock='Fill'
$copiesCaption.TextAlign='MiddleRight';$copiesCaption.Margin=[Windows.Forms.Padding]::new(0,0,3,0)
$ui.Copies=New-Number 1 999 1;$ui.Copies.Width=55;$ui.Copies.TextAlign='Right'
$ui.Copies.Margin=[Windows.Forms.Padding]::new(0,0,3,0)
$copyPanel.Controls.Add($copiesCaption,0,0)
$copyPanel.Controls.Add($ui.Copies,1,0)
$unitPanel.Controls.Add($copyPanel,2,0)
Add-Row $section (Get-VirageText 'Measurement units') $unitPanel

$ui.OrientationChoices=[ordered]@{}
foreach($pair in @(@('portrait','Книжная (Portrait)'),@('landscape','Альбомная (Landscape)'))){
    $radio=New-Object Windows.Forms.RadioButton
    $radio.AutoSize=$true;$radio.Text=Get-VirageText $pair[1];$radio.Tag=$pair[0]
    $radio.Anchor='Left'
    $ui.OrientationChoices[$pair[0]]=$radio
    $ui.Orientation.Controls.Add($radio,$ui.Orientation.Controls.Count,0)
}
$ui.OrientationChoices['portrait'].Checked=$true
Add-Row $section (Get-VirageText 'Ориентация макета') $ui.Orientation
$ui.Rotation=New-Combo
$fullPhotoRotation=Get-ViragePreviewSupport $runtime -FullRotation
$rotationChoices=@(
    [pscustomobject]@{Value='auto';Label=(Get-VirageText 'Автоматически: 0° или 90°')}
    [pscustomobject]@{Value='0';Label=(Get-VirageText 'Без поворота')}
    [pscustomobject]@{Value='90';Label=(Get-VirageText '90° против часовой стрелки')}
    if($fullPhotoRotation){
        [pscustomobject]@{Value='180';Label='180°'}
        [pscustomobject]@{Value='270';Label='270°'}
    }
)
Set-Choices $ui.Rotation $rotationChoices 'auto'
Add-Row $section (Get-VirageText 'Поворот') $ui.Rotation
$ui.Fit=New-Object Windows.Forms.CheckBox
$ui.Fit.Text=Get-VirageText 'Вписать в печатную область и центрировать';$ui.Fit.AutoSize=$true;$ui.Fit.Checked=$true
$ui.Fit.Anchor='Left'
$ui.Fit.Margin=[Windows.Forms.Padding]::new(3,3,4,3)
$toolTip.SetToolTip($ui.Fit,$ui.Fit.Text)
Add-Row $section (Get-VirageText 'Масштабирование') $ui.Fit
$layoutNumberFont=[Drawing.Font]::new($font.FontFamily,9)
$layoutNumberWidth=[Windows.Forms.TextRenderer]::MeasureText((-999.99).ToString('F2'),$layoutNumberFont).Width+
    [Windows.Forms.SystemInformation]::VerticalScrollBarWidth+2
$layoutUnitWidth=(@('PPI','mm','мм','in') | ForEach-Object {
    [Windows.Forms.TextRenderer]::MeasureText($_,$font).Width
} | Measure-Object -Maximum).Maximum+2
$sizeRow=[Windows.Forms.TableLayoutPanel]::new()
$sizeRow.ColumnCount=4;$sizeRow.RowCount=1
$sizeRow.AutoSize=$true;$sizeRow.Dock='Fill';$sizeRow.Margin=[Windows.Forms.Padding]::new(0)
[void]$sizeRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
[void]$sizeRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
[void]$sizeRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
[void]$sizeRow.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',$layoutUnitWidth))
$sizeCaption=New-Label (Get-VirageText 'Размер без подгонки')
$sizeCaption.Margin=[Windows.Forms.Padding]::new(1,0,1,0)
$sizeCaption.AutoSize=$false;$sizeCaption.AutoEllipsis=$true;$sizeCaption.Dock='Fill'
$sizeCaption.TextAlign='MiddleRight'
$ui.PreviewScale=New-Number 0.1 100 100 1
$ui.Dpi=New-Number 1 1000000 360 2
$ppiUnit=New-Label 'PPI'
$ppiUnit.Margin=[Windows.Forms.Padding]::new(2,0,0,0)
$sizeRow.Controls.Add($ui.PreviewScale,0,0)
$sizeRow.Controls.Add($sizeCaption,1,0)
$sizeRow.Controls.Add($ui.Dpi,2,0)
$sizeRow.Controls.Add($ppiUnit,3,0)
Add-Row $section (Get-VirageText 'Масштаб, %') $sizeRow
$scaleCaption=$section.Table.GetControlFromPosition(0,$section.Table.GetRow($sizeRow))
foreach($control in @($scaleCaption,$ui.PreviewScale)){
    $toolTip.SetToolTip($control,(Get-VirageText '100% — размер при вписывании в печатную область.'))
}
foreach($control in @($ui.Dpi,$ppiUnit)){
    $toolTip.SetToolTip($control,(Get-VirageText 'PPI исходника'))
}
$ui.Position=New-Object Windows.Forms.CheckBox
$ui.Position.Text=Get-VirageText 'Положение';$ui.Position.AutoSize=$true
$ui.Position.Anchor='Left'
$ui.Position.Margin=[Windows.Forms.Padding]::new(3,3,0,3)
$toolTip.SetToolTip($ui.Position,(Get-VirageText 'Задать положение вручную'))
$positionCaption=[Windows.Forms.TableLayoutPanel]::new()
$ui.PositionFields=[Windows.Forms.TableLayoutPanel]::new()
foreach($panel in @($positionCaption,$ui.PositionFields)){
    $panel.AutoSize=$true;$panel.Dock='Fill';$panel.Margin=[Windows.Forms.Padding]::new(0)
    $panel.RowCount=1
    [void]$panel.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
    [void]$panel.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
}
$positionCaption.ColumnCount=2
$ui.PositionFields.ColumnCount=4
[void]$ui.PositionFields.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
[void]$ui.PositionFields.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',$layoutUnitWidth))
$topCaption=New-LengthLabel 'Сверху (Y), мм' -WithoutUnit
$leftCaption=New-LengthLabel 'Слева (X), мм' -WithoutUnit
$positionUnit=New-LengthLabel 'mm'
$positionUnit.Margin=[Windows.Forms.Padding]::new(2,0,0,0)
foreach($label in @($topCaption,$leftCaption)){
    $label.AutoSize=$false;$label.AutoEllipsis=$true;$label.Dock='Fill'
    $label.TextAlign='MiddleRight';$label.Margin=[Windows.Forms.Padding]::new(0,0,1,0)
}
$positionCaption.Controls.Add($ui.Position,0,0)
$positionCaption.Controls.Add($topCaption,1,0)
$ui.PositionFields.Tag=$topCaption
$ui.PositionFields.Add_EnabledChanged({param($sender,$eventArgs) $sender.Tag.Enabled=$sender.Enabled})
$ui.LeftMm=New-Number -5000 5000 3.2 2
$ui.TopMm=New-Number -5000 5000 3.2 2
foreach($number in @($ui.PreviewScale,$ui.Dpi,$ui.TopMm,$ui.LeftMm)){
    $number.Font=$layoutNumberFont
    $number.Width=$layoutNumberWidth
    $number.TextAlign='Right'
    $number.Margin=[Windows.Forms.Padding]::new(0,3,0,3)
}
foreach($number in @($ui.PreviewScale,$ui.TopMm)){
    $number.Margin=[Windows.Forms.Padding]::new(3,3,0,3)
}
$ui.PositionFields.Controls.Add($ui.TopMm,0,0)
$ui.PositionFields.Controls.Add($leftCaption,1,0)
$ui.PositionFields.Controls.Add($ui.LeftMm,2,0)
$ui.PositionFields.Controls.Add($positionUnit,3,0)
$row=$section.Table.RowCount
$section.Table.RowCount++
[void]$section.Table.RowStyles.Add([Windows.Forms.RowStyle]::new('AutoSize'))
$section.Table.Controls.Add($positionCaption,0,$row)
$section.Table.Controls.Add($ui.PositionFields,1,$row)
$section.Table.SetColumnSpan($ui.PositionFields,2)

$section=Add-Section $profileTab (Get-VirageText 'Профили');$ui.Curves=@();$ui.CurveBrowse=@();$ui.CurvePreview=@();$ui.CurveClear=@()
$section.Table.ColumnStyles[0].SizeType='AutoSize'
for($k=0;$k -lt 3;$k++){
    $field=New-Object VirageRIP.ProfilePathField
    $box=$field.PathBox;$ui.Curves+=,$box
    $button=New-Button (Get-VirageText 'Выбрать…');$button.Tag=$box
    $button.Add_Click({param($sender,$eventArgs) Browse-Profile $sender.Tag});$ui.CurveBrowse+=,$button
    $box.Add_TextChanged({Update-CurveActivity})
    $preview=New-Button (Get-VirageText 'Показать кривую');$preview.Tag=$box;$preview.Enabled=$false
    $preview.Add_Click({param($sender,$eventArgs) Show-CurvePreview $sender.Tag.Text.Trim()})
    $ui.CurvePreview+=,$preview
    $actions=New-Flow;$actions.WrapContents=$false;$actions.Dock='None'
    $actions.Controls.Add($preview);$actions.Controls.Add($button)
    $clear=$field.ClearButton
    $clear.AccessibleName=Get-VirageText 'Очистить'
    $toolTip.SetToolTip($clear,$clear.AccessibleName)
    $ui.CurveClear+=,$clear
    Add-Row $section ((Get-VirageText 'Профиль ')+($k+1)) $field $actions
}
[void](Add-Note $section (Get-VirageText 'Форматы .quad, .tcp, .tiragecurves. Первый профиль обязателен; остальные можно оставить пустыми.'))
$section=Add-Section $profileTab (Get-VirageText 'Смешивание')
$state.UpdatingBlend=$true
$state.BlendCache=@([int[]]@(100,0,0),[int[]]@(100,0,0),[int[]]@(100,0,0),[int[]]@(100,0,0))
$ui.AllWeights=New-Object object[] 3;$ui.AllSliders=New-Object object[] 3
$ui.Weights=@((New-Object object[] 3),(New-Object object[] 3),(New-Object object[] 3))
$ui.WeightSliders=@((New-Object object[] 3),(New-Object object[] 3),(New-Object object[] 3))
$ui.SplitTone=New-Object Windows.Forms.CheckBox;$ui.SplitTone.Text=(Get-VirageText 'Раздельно: света, полутона и тени');$ui.SplitTone.AutoSize=$true
$ui.SplitTone.Add_CheckedChanged({Update-BlendVisibility})
$ui.SplitTone.Anchor='Left'
$blendPresets=New-Flow
$blendPresets.Dock='None';$blendPresets.Anchor='Right';$blendPresets.WrapContents=$false
$ui.BlendPresets=@()
foreach($preset in @(
    @{Text=(Get-VirageText 'Только профиль 1');Weights=[int[]]@(100,0,0)}
    @{Text='75 / 25 / 0';Weights=[int[]]@(75,25,0)}
    @{Text='50 / 50 / 0';Weights=[int[]]@(50,50,0)}
    @{Text='34 / 33 / 33';Weights=[int[]]@(34,33,33)}
)){
    $presetButton=New-Button $preset.Text
    $presetButton.Tag=$preset.Weights
    $presetButton.Add_Click({
        param($sender,$eventArgs)
        for($g=0;$g -lt 4;$g++){Set-BlendGroup $g $sender.Tag}
        Update-Summary
    })
    $ui.BlendPresets+=,$presetButton
    $blendPresets.Controls.Add($presetButton)
}
$blendHeader=New-Object Windows.Forms.TableLayoutPanel
$blendHeader.ColumnCount=2;$blendHeader.RowCount=1;$blendHeader.AutoSize=$true;$blendHeader.Dock='Top'
[void]$blendHeader.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
[void]$blendHeader.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('AutoSize'))
$blendHeader.Controls.Add($ui.SplitTone,0,0)
$blendHeader.Controls.Add($blendPresets,1,0)
Add-WideControl $section $blendHeader
$ui.AllTonePanel=New-BlendTable
for($k=0;$k -lt 3;$k++){Add-BlendSlider $ui.AllTonePanel $k 0 $k}
Add-WideControl $section $ui.AllTonePanel
$ui.SplitTonePanel=New-Object Windows.Forms.TableLayoutPanel
$ui.SplitTonePanel.ColumnCount=3;$ui.SplitTonePanel.RowCount=1;$ui.SplitTonePanel.AutoSize=$true;$ui.SplitTonePanel.Dock='Top'
for($r=0;$r -lt 3;$r++){
    [void]$ui.SplitTonePanel.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',33.333)))
    $region=New-Object Windows.Forms.TableLayoutPanel;$region.ColumnCount=1;$region.RowCount=2;$region.AutoSize=$true;$region.Dock='Fill'
    [void]$region.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    $heading=New-Label @((Get-VirageText 'Света · H'),(Get-VirageText 'Полутона · M'),(Get-VirageText 'Тени · S'))[$r];$heading.Font=New-Object Drawing.Font('Segoe UI Semibold',11)
    $region.Controls.Add($heading,0,0);$sliders=New-BlendTable
    for($k=0;$k -lt 3;$k++){Add-BlendSlider $sliders $k ($r+1) $k}
    $region.Controls.Add($sliders,0,1);$ui.SplitTonePanel.Controls.Add($region,$r,0)
}
Add-WideControl $section $ui.SplitTonePanel
for($g=0;$g -lt 4;$g++){Set-BlendGroup $g ([int[]]@(100,0,0))};$state.UpdatingBlend=$false
$section=Add-Section $profileTab (Get-VirageText 'Поправки')
$adjustmentScale=[Windows.Forms.TableLayoutPanel]::new()
$adjustmentScale.AutoSize=$true;$adjustmentScale.AutoSizeMode='GrowAndShrink';$adjustmentScale.Anchor='Left'
$adjustmentScale.ColumnCount=2;$adjustmentScale.RowCount=1
[void]$adjustmentScale.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',50))
[void]$adjustmentScale.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',50))
[void]$adjustmentScale.RowStyles.Add([Windows.Forms.RowStyle]::new('AutoSize'))
$lightest=New-Label (Get-VirageText 'Adjustment.Lightest')
$darkest=New-Label (Get-VirageText 'Adjustment.Darkest')
$darkest.Anchor='Right'
foreach($label in @($lightest,$darkest)){
    $label.Margin=[Windows.Forms.Padding]::new(0)
    $label.ForeColor=Get-VirageThemeColor 'Muted'
}
$adjustmentScale.Controls.Add($lightest,0,0)
$adjustmentScale.Controls.Add($darkest,1,0)
$section.Table.RowCount=1
[void]$section.Table.RowStyles.Add([Windows.Forms.RowStyle]::new('AutoSize'))
$section.Table.Controls.Add($adjustmentScale,1,0)
$section.Table.SetColumnSpan($adjustmentScale,2)
Add-ValueSlider $section 'Gamma' -15 15 0 (Get-VirageText 'Gamma (−15…+15)')
Add-ValueSlider $section 'Limit' -50 50 0 (Get-VirageText 'Ink Limit (−50…+50)') '%'
# Match the visible ends of the tracks, inside the TrackBar control edges.
$trackInset=8
$adjustmentScale.Margin=[Windows.Forms.Padding]::new(($ui.Gamma.Margin.Left+$trackInset),0,0,0)
$adjustmentScale.MinimumSize=[Drawing.Size]::new(($ui.Gamma.Width-2*$trackInset),0)
[void](Add-Note $section (Get-VirageText '0 — без поправки. Ползунки автоматически сохраняют сумму 100%. В калибровке профили и поправки не применяются.'))

$calTab.Body.ColumnCount=2
$calTab.Body.ColumnStyles.Clear()
[void]$calTab.Body.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',44))
[void]$calTab.Body.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',56))
$section=Add-Section $calTab (Get-VirageText 'Режим задания')
$section.Group.Margin=[Windows.Forms.Padding]::new(0,0,6,8)
$section.Table.ColumnStyles[0].Width=115
$modePanel=New-Object Windows.Forms.FlowLayoutPanel;$modePanel.FlowDirection='TopDown';$modePanel.AutoSize=$true;$modePanel.Dock='Fill';$modePanel.WrapContents=$false
foreach($pair in @(@('ModeProfile',(Get-VirageText 'Обычная печать с профилями')),@('ModeSingle',(Get-VirageText 'Калибровка одного канала')),@('ModeChart',(Get-VirageText 'Калибровочная RGB-таблица каналов')))){
    $radio=New-Object Windows.Forms.RadioButton;$radio.Text=$pair[1];$radio.AutoSize=$true
    $radio.Margin=New-Object Windows.Forms.Padding(3,6,3,6);$radio.Add_CheckedChanged({Update-Summary})
    $ui[$pair[0]]=$radio;$modePanel.Controls.Add($radio)
}
$ui.ModeProfile.Checked=$true;Add-Row $section (Get-VirageText 'Печатать') $modePanel
$guide=New-Object Windows.Forms.TableLayoutPanel
$guide.Dock='Fill';$guide.Height=74;$guide.ColumnCount=2;$guide.RowCount=1
$guide.Margin=[Windows.Forms.Padding]::new(0,4,0,0)
[void]$guide.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',108))
[void]$guide.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
$ui.JobModeSample=New-Object VirageRIP.JobModeSample
$ui.JobModeSample.Size=[Drawing.Size]::new(96,58)
$ui.JobModeSample.Anchor='Left'
$ui.JobModeHint=New-Label ''
$ui.JobModeHint.AutoSize=$false;$ui.JobModeHint.Dock='Fill'
$ui.JobModeHint.TextAlign='MiddleLeft'
$guide.Controls.Add($ui.JobModeSample,0,0)
$guide.Controls.Add($ui.JobModeHint,1,0)
Add-WideControl $section $guide
$section=Add-Section $calTab (Get-VirageText 'Калибровка') 1
$section.Group.Margin=[Windows.Forms.Padding]::new(6,0,0,8)
$section.Table.ColumnStyles[0].Width=165
$ui.CalSlot=New-Combo;Add-Row $section (Get-VirageText 'Канал') $ui.CalSlot
Add-ValueSlider $section 'CalLimit' 0 100 100 (Get-VirageText 'Ink Limit, % (0–100)') '%'
$note=Add-Note $section (Get-VirageText 'Лимит 100% означает полную калибровочную подачу. Он не связан с поправкой Ink Limit на вкладке «Кривые».')
$note.MaximumSize=[Drawing.Size]::new(465,0)

foreach($targetType in @('calibration','linearization')){
    Add-TargetControls $calTab $targetType
    $targetGroup=$calTab.Body.GetControlFromPosition(0,($calTab.Body.RowCount-1))
    $calTab.Body.SetColumnSpan($targetGroup,2)
}

$connectionTab.Body.ColumnCount=2
$connectionTab.Body.ColumnStyles.Clear()
[void]$connectionTab.Body.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',50))
[void]$connectionTab.Body.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',50))
$section=Add-Section $connectionTab (Get-VirageText 'Способ отправки');$ui.Transport=New-Combo
Set-Choices $ui.Transport @([pscustomobject]@{Value='File';Label=(Get-VirageText 'Сохранить PRN-файл')},[pscustomobject]@{Value='TCP';Label=(Get-VirageText 'TCP/IP — принтер в сети')},[pscustomobject]@{Value='USB';Label=(Get-VirageText 'USB — прямое подключение')},[pscustomobject]@{Value='RAW';Label=(Get-VirageText 'Очередь Windows — RAW')}) 'File'
$ui.CheckConnection=New-Button (Get-VirageText 'Проверить связь');$ui.CheckConnection.Add_Click({Check-Connection})
$transportHost=New-TransportComboHost $ui.Transport
Add-Row $section (Get-VirageText 'Отправить в') $transportHost $ui.CheckConnection
$ui.ConnectionStatus=Add-Note $section ''; $ui.TransportSections=@{}
$section.Table.ColumnStyles[0].Width=110
$section.Group.Margin=[Windows.Forms.Padding]::new(0,0,6,8)
$section.Table.Tag=$ui.ConnectionStatus
$section.Table.Add_SizeChanged({
    param($sender,$eventArgs)
    if($sender.Width -gt 12){$sender.Tag.MaximumSize=[Drawing.Size]::new(($sender.Width-12),0)}
})
$section=Add-Section $connectionTab (Get-VirageText 'Выходной файл') 1;$ui.TransportSections.File=$section
$ui.Output=New-Text;$browse=New-Button (Get-VirageText 'Сохранить…');$browse.Add_Click({Browse-Output});Add-Row $section (Get-VirageText 'PRN-файл') $ui.Output $browse
$outputNote=(Add-Note $section (Get-VirageText 'Печатный поток будет записан в файл. Принтер не открывается.'))
$ui.PrnPreview=[Windows.Forms.CheckBox]::new()
$ui.PrnPreview.Text=Get-VirageText 'Предпросмотр растра'
$ui.PrnPreview.AutoSize=$true;$ui.PrnPreview.Anchor='Left'
$toolTip.SetToolTip($ui.PrnPreview,(Get-VirageText 'После сохранения PRN откроется отдельное окно для просмотра дизеринга растра.'))
Add-WideControl $section $ui.PrnPreview
$ui.PrnColor=New-Combo
Set-Choices $ui.PrnColor @(
    [pscustomobject]@{Value='Color';Label=(Get-VirageText 'Цветной растр')}
    [pscustomobject]@{Value='Black';Label=(Get-VirageText 'Чёрные точки')}
    [pscustomobject]@{Value='QuadTone';Label='QuadTone (-Q)'}
) 'Color'
Add-Row $section (Get-VirageText 'Отображение растра') $ui.PrnColor
$prnColorLabel=$section.Table.GetControlFromPosition(0,($section.Table.RowCount-1))
$prnColorLabel.MaximumSize=[Drawing.Size]::new(104,0)
$ui.PrnChannelLabel=New-Label (Get-VirageText 'Каналы (без выбора видны все)')
Add-WideControl $section $ui.PrnChannelLabel
$ui.PrnChannels=New-Flow
$ui.PrnChannelChecks=@()
Add-WideControl $section $ui.PrnChannels
$ui.PrnUnweave=[Windows.Forms.CheckBox]::new()
$ui.PrnUnweave.Text=Get-VirageText 'Разложить проходы'
$ui.PrnUnweave.AutoSize=$true;$ui.PrnUnweave.Anchor='Left'
Add-WideControl $section $ui.PrnUnweave
$toolTip.SetToolTip($ui.PrnColor,(Get-VirageText 'Цветной растр показывает цвета каналов. Чёрные точки показывают все выбранные чернила чёрным. QuadTone (-Q) передаёт каналы оттенками серого.'))
$channelHint=Get-VirageText 'Отметьте каналы принтера, точки которых хотите рассмотреть. Каналы без рабочей кривой неактивны. Если ничего не отметить, видны все точки из PRN.'
$toolTip.SetToolTip($ui.PrnChannels,$channelHint)
$toolTip.SetToolTip($ui.PrnChannelLabel,$channelHint)
$toolTip.SetToolTip($ui.PrnUnweave,(Get-VirageText 'Диагностический режим. Перестраивает вертикальные смещения, чтобы разделить проходы печатающей головки и рассмотреть точки каждого прохода.'))
$ui.PrnPreview.Add_CheckedChanged({Update-PrnPreviewControls -RefreshChannels})
$ui.Tabs.Add_SelectedIndexChanged({
    $state.PrnChannelRefreshAfter=$null
    if($state.Ready -and $ui.PrnPreview.Checked -and $ui.Tabs.SelectedTab -eq $connectionTab.Page){
        $state.PrnChannelRefreshAfter=[datetime]::UtcNow.AddMilliseconds(120)
    }
})
$section.Table.ColumnStyles[0].Width=110
$section.Group.Margin=[Windows.Forms.Padding]::new(6,0,0,8)
$section.Table.Tag=$outputNote
$section.Table.Add_SizeChanged({
    param($sender,$eventArgs)
    if($sender.Width -gt 12){$sender.Tag.MaximumSize=[Drawing.Size]::new(($sender.Width-12),0)}
})
$section=Add-Section $connectionTab 'TCP/IP';$ui.TransportSections.TCP=$section
$connectionTab.Body.SetColumnSpan($section.Group,2)
$ui.HostBox=New-Text
$ui.FindNetworkPrinter=New-Button (Get-VirageText 'Найти принтеры')
$ui.FindNetworkPrinter.Glyph='NetworkSearch'
$ui.FindNetworkPrinter.Padding=[Windows.Forms.Padding]::new(22,0,0,0)
$ui.FindNetworkPrinter.AccessibleName=$ui.FindNetworkPrinter.Text
$ui.FindNetworkPrinter.Add_Click({Start-VirageNetworkDiscovery})
Resize-VirageButton $ui.FindNetworkPrinter
Add-Row $section (Get-VirageText 'IP-адрес или имя') $ui.HostBox $ui.FindNetworkPrinter
$ui.Port=New-Number 1 65535 9100;Add-Row $section (Get-VirageText 'TCP-порт') $ui.Port
$section=Add-Section $connectionTab (Get-VirageText 'Прямой USB');$ui.TransportSections.USB=$section
$connectionTab.Body.SetColumnSpan($section.Group,2)
$ui.Usb=New-Combo $true;$refresh=New-Button (Get-VirageText 'Обновить');$refresh.Add_Click({Refresh-Devices});Add-Row $section (Get-VirageText 'USB-принтер') $ui.Usb $refresh
[void](Add-Note $section (Get-VirageText 'Список использует USBPRINT Windows. Также можно ввести точный путь или уникальный идентификатор устройства.'))
$section=Add-Section $connectionTab (Get-VirageText 'Очередь Windows');$ui.TransportSections.RAW=$section
$connectionTab.Body.SetColumnSpan($section.Group,2)
$ui.Queue=New-Combo $true;$refresh=New-Button (Get-VirageText 'Обновить');$refresh.Add_Click({Refresh-Devices});Add-Row $section (Get-VirageText 'Очередь RAW') $ui.Queue $refresh
$section=Add-Section $connectionTab (Get-VirageText 'Ink cartridge status')
$ui.InkStatusGroup=$section.Group
$connectionTab.Body.SetColumnSpan($section.Group,2)
$ui.InkRefresh=New-Button (Get-VirageText 'Read ink levels');$ui.InkRefresh.Add_Click({Start-InkStatus})
Add-WideControl $section $ui.InkRefresh
# Keep the status frame fitted to the wrapped indicators, including when the window gets wider.
$section.Group.AutoSize=$false;$section.Group.Dock='Top';$section.Table.AutoSizeMode='GrowAndShrink'
$section.Table.Add_SizeChanged({param($sender,$eventArgs) $sender.Parent.Height=$sender.Bottom+$sender.Parent.Padding.Bottom})
$section.Group.Padding=New-Object Windows.Forms.Padding(12,18,12,6)
$ui.InkBars=New-Flow;$ui.InkBars.AutoSizeMode='GrowAndShrink';Add-WideControl $section $ui.InkBars
$ui.InkStatus=Add-Note $section ''

$section=Add-Section $maintenanceTab (Get-VirageText 'Printer maintenance')
$button=New-Button (Get-VirageText 'Head cleaning');$button.Add_Click({Start-Maintenance 'clean'})
Add-Row $section (Get-VirageText 'Standard cleaning cycle') $button
$button=New-Button (Get-VirageText 'Nozzle check');$button.Add_Click({Start-Maintenance 'nozzle'})
Add-Row $section (Get-VirageText 'Printer-generated nozzle pattern') $button
[void](Add-Note $section (Get-VirageText 'Use a blank A4 sheet for the nozzle check. Do not run maintenance while the printer is busy.'))
$section=Add-Section $maintenanceTab (Get-VirageText 'A4 tonal test page')
$button=New-Button (Get-VirageText 'Print A4 test page...');$button.Add_Click({Start-A4TestPage})
Add-WideControl $section $button
[void](Add-Note $section (Get-VirageText 'Load A4 paper. The test uses the current paper, feed, resolution and curve profiles. The lower scales run from black on the left to white on the right.'))

$section=Add-Section $ui.LogTab (Get-VirageText 'Команда PowerShell')
$ui.Command=New-DiagnosticText
$copy=New-Button (Get-VirageText 'Копировать');$copy.Add_Click({if($ui.Command.Text){[Windows.Forms.Clipboard]::SetText($ui.Command.Text)}})
Add-Row $section '' $ui.Command $copy
$commandSection=$section
$section=Add-Section $ui.LogTab (Get-VirageText 'Журнал текущего сеанса')
$ui.Log=New-DiagnosticText
$clear=New-Button (Get-VirageText 'Очистить');$clear.Add_Click({Clear-VirageLog});Add-Row $section '' $ui.Log $clear

# A movable divider lets long commands use more of the Log tab.
$ui.LogSplit=New-Object Windows.Forms.SplitContainer
$ui.LogSplit.Orientation='Horizontal';$ui.LogSplit.Size=New-Object Drawing.Size(1000,560)
$ui.LogSplit.SplitterDistance=280;$ui.LogSplit.Panel1MinSize=120;$ui.LogSplit.Panel2MinSize=140
$ui.LogSplit.SplitterWidth=6;$ui.LogSplit.Dock='Fill'
foreach($entry in @(@($commandSection,$ui.LogSplit.Panel1),@($section,$ui.LogSplit.Panel2))){
    $part=$entry[0];$panel=$entry[1]
    $ui.LogTab.Body.Controls.Remove($part.Group)
    $part.Group.AutoSize=$false;$part.Group.Dock='Fill'
    $part.Table.AutoSize=$false;$part.Table.Dock='Fill'
    $part.Table.ColumnStyles[0].Width=0
    $part.Table.RowStyles[0].SizeType='Percent';$part.Table.RowStyles[0].Height=100
    $panel.Controls.Add($part.Group)
}
$ui.LogTab.Page.Controls.Remove($ui.LogTab.Body);$ui.LogTab.Body.Dispose()
$ui.LogTab.Page.AutoScroll=$false;$ui.LogTab.Page.Controls.Add($ui.LogSplit)

$footer=New-Object Windows.Forms.TableLayoutPanel;$footer.Dock='Fill';$footer.ColumnCount=5;$footer.RowCount=1;$footer.Margin=[Windows.Forms.Padding]::new(3,3,3,6)
[void]$footer.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
[void]$footer.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100))
for($k=0;$k -lt 4;$k++){[void]$footer.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))}
$show=New-Button (Get-VirageText 'Показать команду');$show.Add_Click({Show-Command});$footer.Controls.Add($show,1,0)
$ui.OpenQueue=New-Button (Get-VirageText 'Open print queue');$ui.OpenQueue.Enabled=$false;$ui.OpenQueue.Add_Click({Show-WindowsPrintQueue});$footer.Controls.Add($ui.OpenQueue,2,0)
$ui.Stop=New-Button (Get-VirageText 'Отмена печати');$ui.Stop.Enabled=$false;$ui.Stop.Add_Click({Stop-GuiJob});$footer.Controls.Add($ui.Stop,3,0)
$toolTip.SetToolTip($ui.Stop,(Get-VirageText 'Останавливает текущий процесс RIP. Уже переданные принтеру данные могут продолжить печататься.'))
$ui.Start=New-Button (Get-VirageText 'Сформировать PRN');$ui.Start.BackColor=[Drawing.Color]::FromArgb(35,95,150);$ui.Start.ForeColor=[Drawing.Color]::White
$ui.Start.FlatStyle='Flat';$ui.Start.Add_Click({Start-GuiJob});$footer.Controls.Add($ui.Start,4,0);$root.Controls.Add($footer,0,2)
$statusLine=New-Object Windows.Forms.TableLayoutPanel;$statusLine.ColumnCount=3;$statusLine.RowCount=1;$statusLine.Dock='Fill';$statusLine.Margin=[Windows.Forms.Padding]::new(3,0,3,0)
[void]$statusLine.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
[void]$statusLine.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',210))
[void]$statusLine.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',180)))
$ui.StatusModel=New-Label ''
$ui.StatusModel.AutoSize=$false;$ui.StatusModel.AutoEllipsis=$true;$ui.StatusModel.UseMnemonic=$false
$ui.StatusModel.Dock='Fill';$ui.StatusModel.TextAlign='MiddleRight';$ui.StatusModel.ForeColor=Get-VirageThemeColor 'Muted'
$ui.Status=New-Label (Get-VirageText 'Готово');$ui.Status.AutoSize=$false;$ui.Status.AutoEllipsis=$true
$ui.Status.UseMnemonic=$false;$ui.Status.TextAlign='MiddleLeft';$ui.Status.Dock='Fill';$ui.Status.Margin=[Windows.Forms.Padding]::new(3,0,8,0)
$ui.Progress=New-Object Windows.Forms.ProgressBar;$ui.Progress.Dock='Fill';$ui.Progress.Margin=New-Object Windows.Forms.Padding(8,6,2,6)
$statusLine.Controls.Add($ui.Status,0,0);$statusLine.Controls.Add($ui.StatusModel,1,0)
$statusLine.Controls.Add($ui.Progress,2,0);$root.Controls.Add($statusLine,0,3)

Initialize-PrintPreview $layoutTab
Initialize-LengthFields
foreach($control in @($ui.Direction,$ui.DropCode)){
    $control.Add_SelectedIndexChanged({Update-PrintSummary})
}
$ui.FixedDrop.Add_CheckedChanged({Update-PrintSummary})
$ui.Copies.Add_ValueChanged({Update-PrintSummary})
$ui.Output.Add_TextChanged({Update-PrintSummary})
foreach($radio in $ui.LengthUnits.Values){
    $radio.Add_CheckedChanged({param($sender) if($sender.Checked){Set-LengthUnit $sender.Tag}})
}
foreach($control in @($ui.WidthMm,$ui.HeightMm)){$control.Add_ValueChanged({Update-Summary})}
$ui.Dpi.Add_ValueChanged({
    if($state.Ready -and -not $state.Preview.Sync){$state.Preview.StretchPage=$false}
    Update-Summary
})
foreach($control in @($ui.LeftMm,$ui.TopMm)){
    $control.Add_ValueChanged({
        if($state.Ready -and -not $state.Preview.Sync){$state.Preview.LegacyFeedPosition=$false}
        Update-Summary
    })
}
foreach($control in @($ui.Resolution,$ui.Media,$ui.Slot,$ui.RasterDepth)){$control.Add_SelectedIndexChanged({Update-Summary})}
foreach($control in @($ui.Resolution,$ui.Dither)){
    $control.Add_SelectedIndexChanged({if($state.Ready){Update-FixedDropControls}})
}
$ui.Rotation.Add_SelectedIndexChanged({
    if($state.Ready -and (Get-Choice $ui.Rotation) -eq 'auto'){$ui.Fit.Checked=$true}
    Update-Summary
})
$ui.Input.Add_TextChanged({Request-PreviewUpdate})
$ui.Model.Add_SelectedIndexChanged({if($state.Ready){Refresh-Capabilities}})
$ui.Black.Add_SelectedIndexChanged({if($state.Ready){Refresh-Capabilities}})
foreach($radio in $ui.OrientationChoices.Values){
    $radio.Add_CheckedChanged({param($sender) if($sender.Checked){Apply-LayoutOrientation}})
}
$ui.Page.Add_SelectedIndexChanged({if($state.Ready){Apply-LayoutOrientation}else{Update-Summary}});
foreach($control in @($ui.WidthMm,$ui.HeightMm)){$control.Add_ValueChanged({if($state.Ready -and (Get-Choice $ui.Page) -eq 'Custom'){Apply-LayoutOrientation}})}
$ui.CalSlot.Add_SelectedIndexChanged({Update-Summary})
$ui.Position.Add_CheckedChanged({
    if($ui.Position.Checked){
        $state.Preview.StretchPage=$false
        if($ui.Fit.Checked){$ui.Fit.Checked=$false}
    }
    Update-Summary
})
$ui.Fit.Add_CheckedChanged({
    if($ui.Fit.Checked){$state.Preview.StretchPage=$false;$ui.Position.Checked=$false}
    elseif((Get-Choice $ui.Rotation) -eq 'auto'){
        $rotation=if($state.Preview.Pose){$state.Preview.Pose.rotation}else{if(Get-PreviewPageTurn){90}else{0}}
        $ui.Rotation.SelectedIndex=if($rotation -eq 90){2}else{1}
    }
    Update-Summary
})
$ui.Transport.Add_SelectedIndexChanged({Update-Transport;Request-InkStatus})
$ui.Usb.Add_TextChanged({if($state.Ready -and (Get-Choice $ui.Transport) -eq 'USB'){Update-Transport}})
$ui.Usb.Add_SelectionChangeCommitted({Select-VirageLocalPrinterModel 'USB';Request-InkStatus})
$ui.Queue.Add_SelectionChangeCommitted({Select-VirageLocalPrinterModel 'RAW';Request-InkStatus})
$ui.Usb.Add_Leave({if((Get-Choice $ui.Transport) -eq 'USB'){Request-InkStatus}})
$ui.Queue.Add_Leave({if((Get-Choice $ui.Transport) -eq 'RAW'){
    if(-not $ui.Queue.SelectedItem){Select-VirageLocalPrinterModel 'RAW'}
    Request-InkStatus
}})
$ui.HostBox.Add_Leave({if((Get-Choice $ui.Transport) -eq 'TCP'){Request-InkStatus}})
$ui.Queue.Add_TextChanged({if($state.Ready -and (Get-Choice $ui.Transport) -eq 'RAW'){Update-Transport}else{Update-QueueShortcut}})
$ui.HostBox.Add_TextChanged({if($state.Ready){Update-Transport}})
$ui.Port.Add_ValueChanged({if($state.Ready){Update-Transport}})
$ui.Form.Add_DragEnter({param($sender,$eventArgs) if(-not $state.Busy -and $eventArgs.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)){$eventArgs.Effect=[Windows.Forms.DragDropEffects]::Copy}})
$ui.Form.Add_DragDrop({param($sender,$eventArgs) $files=$eventArgs.Data.GetData([Windows.Forms.DataFormats]::FileDrop);if(-not $state.Busy -and $files.Count -gt 0){$ui.Input.Text=$files[0]}})
$timer=New-Object Windows.Forms.Timer;$timer.Interval=100
$timer.Add_Tick({try{Update-VirageSystemTheme;Pump-GuiJob;Pump-VirageQueueJobs;Pump-ToolProcess;Pump-InkStatus;Pump-Connection;Pump-RequestedInkStatus;Pump-ViragePdfWork;Pump-PrintPreview}catch{Add-Log $_.Exception.Message}})
$timer.Add_Tick({
    if($state.PrnChannelRefreshAfter -and [datetime]::UtcNow -ge $state.PrnChannelRefreshAfter){
        $state.PrnChannelRefreshAfter=$null
        if($ui.Tabs.SelectedTab -eq $connectionTab.Page -and $ui.PrnPreview.Checked){
            Update-PrnPreviewControls -RefreshChannels
        }
    }
})
$ui.Form.Add_FormClosing({param($sender,$eventArgs)
    if($state.DeviceTask){$eventArgs.Cancel=$true;$state.CloseAfterStatus=$true;return}
    if($state.Busy -and -not $state.Cancelled -and [Windows.Forms.MessageBox]::Show($ui.Form,(Get-VirageText 'Остановить текущий RIP и закрыть окно?'),'VirageRIP Light','YesNo','Question') -ne 'Yes'){$eventArgs.Cancel=$true;return}
    if($state.Busy){$eventArgs.Cancel=$true;$state.CloseAfterJob=$true;Stop-GuiJob;return};Save-UiSettings
})
$ui.Form.Add_FormClosed({$timer.Stop();Close-PrintPreview;if($state.ConnectionWork){$state.ConnectionWork.Worker.Dispose()};if($state.ConnectClient){$state.ConnectClient.Dispose()};if($state.Process){$state.Process.Dispose()};if($state.CancelEvent){$state.CancelEvent.Dispose()}})
Set-VirageSplashStatus $splash 'settings'
Refresh-Capabilities;Restore-UiSettings;$state.Ready=$true;Update-CurveActivity;Update-BlendVisibility;Update-Transport;Update-Summary;Apply-UiLanguage;Request-PreviewUpdate
Update-VirageSystemTheme -Force
Set-VirageSplashStatus $splash 'ready'
$ui.Form.Add_Activated({Update-VirageSystemTheme -Force})
$ui.Form.Add_Shown({
    Update-VirageSystemTheme -Force
    if(-not $SelfTest){
        # Raise once during the splash handoff; release TopMost on the next UI turn.
        $ui.Form.TopMost=$true
        $ui.Form.WindowState='Normal';$ui.Form.BringToFront();$ui.Form.Activate()
        [void][VirageRIP.ThemeNative]::SetForegroundWindow($ui.Form.Handle)
    }
    Stop-VirageSplash $splash
    if(-not $SelfTest){
        # Complete the handoff after both UI threads finish their Shown/Close work.
        [void]$ui.Form.BeginInvoke([Action]{
            if(-not $ui.Form.IsDisposed){
                [void][VirageRIP.ThemeNative]::ShowWindow($ui.Form.Handle,9)
                $ui.Form.WindowState='Normal';$ui.Form.TopMost=$false;$ui.Form.BringToFront();$ui.Form.Activate()
                [void][VirageRIP.ThemeNative]::SetForegroundWindow($ui.Form.Handle)
            }
        })
    }
})
Add-Log 'VirageRIP Light GUI · Windows PowerShell + WinForms'
Add-Log (Get-VirageText 'Проверка связи не отправляет печатные данные. Передача потока не означает завершение механической печати.')
if($SelfTest){
    # Invisible window: create real child handles for layout and event checks.
    $ui.Form.Opacity=0;$ui.Form.ShowInTaskbar=$false;$ui.Form.Show()
    [Windows.Forms.Application]::DoEvents()
    $ui.Form.PerformLayout();$root.PerformLayout()
    if((Get-VirageLanguage) -ne 'en-US' -or $layoutTab.Page.Text -ne 'Layout'){throw 'English must be the default GUI language'}
    $methodCell=$connectionTab.Body.GetPositionFromControl($ui.CheckConnection.Parent.Parent)
    $fileCell=$connectionTab.Body.GetPositionFromControl($ui.TransportSections.File.Group)
    if($methodCell.Row -ne $fileCell.Row -or $methodCell.Column -ne 0 -or $fileCell.Column -ne 1 -or
       $ui.PrnPreview.Checked -or -not $toolTip.GetToolTip($ui.PrnPreview)){
        throw 'PRN preview layout, default state or tooltip is incorrect'
    }
    if($ui.InkStatusGroup.Enabled -or $ui.InkRefresh.Enabled){throw 'Ink status is enabled for PRN output'}
    $beforeLanguage=Get-UiSettings
    $ui.Language.SelectedIndex=1
    if($layoutTab.Page.Text -ne 'Размещение' -or (Get-VirageLanguage) -ne 'ru-RU'){throw 'Russian language switch failed'}
    $ui.Language.SelectedIndex=0
    $afterLanguage=Get-UiSettings
    foreach($key in @('Driver','Black','Resolution','Media','Slot','Page','Rotation','Orientation')){if($beforeLanguage[$key] -ne $afterLanguage[$key]){throw ('Language switch changed stable ID '+$key)}}
    if($layoutTab.Page.Text -ne 'Layout'){throw 'English language switch failed'}
    $languageSettings=Get-UiSettings
    $savedDither=$ui.Dither.SelectedIndex
    $ui.Tabs.SelectedTab=$printTab.Page
    $languagesTested=0
    $normalSize=$ui.Form.Size;$ui.Form.Size=$ui.Form.MinimumSize
    foreach($languageChoice in @(Get-VirageLanguages)){
        Set-VirageLanguage $languageChoice.Value;Apply-UiLanguage
        if($layoutTab.Page.Text -ne (Get-VirageText 'Размещение')){throw ('Tab localization failed: '+$languageChoice.Value)}
        $current=Get-UiSettings
        foreach($key in @('Driver','Black','Resolution','Media','Slot','Page','Rotation','Orientation','RasterDepth','Dpi','LeftMm','TopMm')){
            if($current[$key] -ne $languageSettings[$key]){throw ('Localization changed setting '+$key+' in '+$languageChoice.Value)}
        }
        $mmRadio=$ui.LengthUnits['mm'];$inRadio=$ui.LengthUnits['in']
        $portraitRadio=$ui.OrientationChoices['portrait'];$landscapeRadio=$ui.OrientationChoices['landscape']
        if($mmRadio.Top -ne $inRadio.Top -or $portraitRadio.Top -ne $landscapeRadio.Top -or
           ($unitPanel.Left+$mmRadio.Left) -ne ($ui.Orientation.Left+$portraitRadio.Left) -or
           ($unitPanel.Left+$inRadio.Left) -ne ($ui.Orientation.Left+$landscapeRadio.Left) -or
           $portraitRadio.Right -gt $landscapeRadio.Left -or $portraitRadio.Width -lt $portraitRadio.PreferredSize.Width -or $landscapeRadio.Width -lt $landscapeRadio.PreferredSize.Width -or
           -not $unitPanel.ClientRectangle.Contains($inRadio.Bounds) -or
           -not $ui.Orientation.ClientRectangle.Contains($landscapeRadio.Bounds)){
            throw ('Unit and orientation options must fit in aligned columns in '+$languageChoice.Value)
        }
        $toolbar=$ui.PreviewToolbar;$toolbar.PerformLayout()
        if($toolbar.Controls.Count -ne 12 -or $toolbar.Controls[5] -ne $ui.PreviewFill -or
           $toolbar.Controls[6] -ne $ui.PreviewFillPage -or $toolbar.Controls[7] -ne $ui.Flip -or
           $toolbar.Controls[8] -ne $ui.Negative -or $toolbar.Controls[9] -ne $ui.PreviewRotate -or
           $toolbar.Controls[11] -ne $ui.PreviewPanorama -or $toolbar.Parent.Top -ge $ui.PreviewCanvasHost.Top){throw 'Preview commands must be above the sheet, in toolbar order'}
        foreach($button in $toolbar.Controls){
            if($button.Text -or -not $toolTip.GetToolTip($button) -or
               $button.AccessibleName -ne $toolTip.GetToolTip($button) -or
               -not $toolbar.ClientRectangle.Contains($button.Bounds)){
                throw ('Preview icon or tooltip is missing in '+$languageChoice.Value)
            }
        }
        if($toolTip.GetToolTip($toolbar.Controls[0]) -ne (Get-VirageText 'Центрировать по вертикали') -or
           $toolTip.GetToolTip($toolbar.Controls[1]) -ne (Get-VirageText 'Центрировать по горизонтали')){
            throw ('Preview alignment tooltips do not follow the language '+$languageChoice.Value)
        }
        $measurements=$ui.PreviewWidth.Parent
        $fields=@($ui.PreviewTop,$ui.PreviewLeft,$ui.PreviewWidth,$ui.PreviewHeight)
        $previousRight=0
        foreach($field in $fields){
            if($field.DecimalPlaces -ne 2 -or $field.Top -ne $ui.PreviewTop.Top -or $field.Left -lt $previousRight -or
               -not $measurements.ClientRectangle.Contains($field.Bounds) -or
               -not $toolTip.GetToolTip($field) -or $field.AccessibleName -ne $toolTip.GetToolTip($field)){
                throw ('Preview fields must fit on one row and have localized hints in '+$languageChoice.Value)
            }
            $previousRight=$field.Right
        }
        for($index=0;$index -lt $ui.Dither.Items.Count;$index++){
            $ui.Dither.SelectedIndex=$index
            $key='Dither.Help.'+(Get-Choice $ui.Dither)
            $expected=Get-VirageText $key
            if($expected -eq $key -or $ui.DitherHelp.Text -cne $expected -or
               -not $ui.DitherHelp.Visible -or $ui.DitherHelp.Right -gt $ui.DitherHelp.Parent.ClientSize.Width){
                throw ('Dither explanation missing or clipped: '+$languageChoice.Value+' '+$key)
            }
        }
        $ui.Dither.SelectedIndex=$savedDither
        $languagesTested++
    }
    $ui.Tabs.SelectedTab=$layoutTab.Page
    $ui.Form.Size=$normalSize
    Set-VirageLanguage 'en-US';Apply-UiLanguage

    if($ui.Tabs.TabPages.Count -ne 7 -or -not $state.Capabilities){throw 'GUI initialization failed'}
    foreach($slider in @($ui.Gamma,$ui.Limit,$ui.CalLimit)){
        if($slider -isnot [Windows.Forms.TrackBar]){throw 'Adjustment slider missing'}
    }
    $gammaBefore=$ui.Gamma.Value
    $ui.Gamma.Value=-7
    if($ui.Gamma.Tag.Label.Text -ne '-7' -or (Get-UiSettings).Gamma -ne -7){throw 'Gamma slider value was not propagated'}
    $ui.Gamma.Value=$gammaBefore
    $calibrationGrid=$calTab.Body
    if($calibrationGrid.RowCount -ne 3 -or $calibrationGrid.ColumnCount -ne 2 -or
       $calibrationGrid.GetControlFromPosition(0,0).Text -ne (Get-VirageText 'Режим задания') -or
       $calibrationGrid.GetControlFromPosition(1,0).Text -ne (Get-VirageText 'Калибровка')){
        throw 'Calibration settings must be beside Job Mode'
    }
    $targetFrames=@('Generate calibration target','Generate linearization patches')
    for($row=1;$row -le $targetFrames.Count;$row++){
        $targetGroup=$calibrationGrid.GetControlFromPosition(0,$row)
        if($targetGroup.Text -ne (Get-VirageText $targetFrames[$row-1]) -or $calibrationGrid.GetColumnSpan($targetGroup) -ne 2){
            throw ('Unexpected calibration target frame at row '+$row)
        }
    }
    $printerPaper=$printTab.Body.GetControlFromPosition(0,0)
    if($ui.Direction.Parent.Parent -ne $printerPaper -or $ui.Dither.Parent.Parent -ne $printerPaper){throw 'Direction and dithering must be in Printer and paper'}
    $transportTable=$ui.CheckConnection.Parent
    $transportRow=$transportTable.GetRow($transportHost)
    if($ui.Transport.Parent -ne $transportHost -or $transportHost.Parent -ne $transportTable -or
       $transportTable.GetRow($ui.CheckConnection) -ne $transportRow){throw 'Connection button is not beside transport'}
    if($ui.TargetChannels.DropDownStyle -ne 'DropDownList' -or ($ui.TargetChannels.Items.Value -join ',') -ne '1,2,3,4,5,6,7,8,9,10' -or
       (Get-Choice $ui.TargetChannels) -ne '8'){throw 'Calibration channel choices or default differ'}
    foreach($type in @('calibration','linearization')){
        if(-not $ui[$type+'Header'].Checked){throw 'Target header default differs'}
        $ui[$type+'Header'].Checked=$false
        if($ui[$type+'Title'].Enabled -or $ui[$type+'Note'].Enabled){throw 'Disabled header fields remain editable'}
        $ui[$type+'Header'].Checked=$true
        if($ui[$type+'Title'].Text -match '[^\x20-\x7e]'){throw 'Default target title must be printable ASCII'}
    }


    if($ui.Tabs.TabPages[0] -ne $layoutTab.Page -or $layoutTab.Body.GetControlFromPosition(0,0) -ne $imageSection.Group){throw 'Placement must be first, with Image above placement settings'}
    $placementTable=$sizeRow.Parent
    if($placementTable.GetRow($ui.Rotation) -ne $placementTable.GetRow($ui.Orientation)+1 -or
        $placementTable.GetRow($ui.Fit) -ne $placementTable.GetRow($ui.Rotation)+1 -or
        $placementTable.GetColumn($ui.Fit) -ne $placementTable.GetColumn($ui.Rotation)){
        throw 'Rotation must follow orientation, then the scaling caption and Fit on one row'
    }
    if($placementTable.GetRow($positionCaption) -ne $placementTable.GetRow($ui.PositionFields) -or
        $placementTable.GetColumn($ui.PositionFields) -ne $placementTable.GetColumn($sizeRow) -or
        $positionCaption.GetControlFromPosition(0,0) -ne $ui.Position -or
        $ui.PositionFields.GetControlFromPosition(0,0) -ne $ui.TopMm -or
        $ui.PositionFields.GetControlFromPosition(2,0) -ne $ui.LeftMm -or
        -not $toolTip.GetToolTip($ui.Fit) -or -not $toolTip.GetToolTip($ui.Position)){
        throw 'Position must precede its coordinate editors on the same row'
    }
    if($copyPanel.Parent -ne $unitPanel -or $ui.Copies.Parent -ne $copyPanel -or
        $unitPanel.GetColumn($copyPanel) -ne 2){
        throw 'Copies must be to the right of the measurement units'
    }
    if($placementTable.GetRow($sizeRow) -ne $placementTable.GetRow($ui.Fit)+1 -or
        $placementTable.GetColumn($sizeRow) -ne $placementTable.GetColumn($ui.Rotation) -or
        $sizeRow.GetControlFromPosition(0,0) -ne $ui.PreviewScale -or
        $sizeRow.GetControlFromPosition(1,0) -ne $sizeCaption -or
        $sizeRow.GetControlFromPosition(2,0) -ne $ui.Dpi){
        throw 'Scale percentage must be followed by size without fitting on the same row'
    }
    if($ui.PreviewCanvasHost.Parent.RowCount -ne 4 -or $ui.PreviewCanvasHost.Parent.RowStyles[1].SizeType -ne 'Percent'){
        throw 'Preview canvas must use the freed row height'
    }
    if($ui.Gamma.Minimum -ne -15 -or $ui.Gamma.Maximum -ne 15 -or $ui.Limit.Minimum -ne -50 -or $ui.Limit.Maximum -ne 50){throw 'Adjustment ranges differ'}
    Set-ConnectionResult $true 'Self-test'
    if((Get-VirageSystemTheme) -ne 'contrast' -and $ui.CheckConnection.BackColor -ne [Drawing.Color]::SeaGreen){throw 'Connection success must remain green'}
    $themeSettings=Get-UiSettings
    Add-Log 'TIFF: warning: Self-test diagnostic warning'
    Add-Log 'RASTER source_bits=8 raster_bits=16'
    Add-Log 'virage-print: INK mode_density=0.4398 applied_once=1 source=calibration'
    Add-Log 'RESAMPLE method=lanczos3 lanczos_65=none'
    $warningStart=$ui.Log.Text.LastIndexOf('TIFF: warning:',[StringComparison]::Ordinal)
    $detailStart=$ui.Log.Text.LastIndexOf('Self-test diagnostic warning',[StringComparison]::Ordinal)
    $metricStarts=@(foreach($metric in 'source_bits=8','mode_density=0.4398','lanczos_65=none'){
        $ui.Log.Text.LastIndexOf($metric,[StringComparison]::Ordinal)
    })
    $selectedTab=$ui.Tabs.SelectedTab
    foreach($mode in @('dark','light','contrast','dark')){
        Apply-VirageTheme $mode
        $ui.Tabs.SelectedTab=$ui.LogTab.Page
        $ui.Tabs.SelectedTab=$layoutTab.Page
        Apply-VirageTheme $mode
        $ui.Log.Select($warningStart,1)
        $palette=Get-VirageThemePalette $mode
        $diagnosticColors=Get-DiagnosticColors
        if($ui.Log.SelectionColor.ToArgb() -ne $diagnosticColors.Warning.ToArgb()){throw ('Theme refresh erased the diagnostic warning color: '+$mode)}
        $ui.Log.Select($detailStart,1)
        if($ui.Log.SelectionColor.ToArgb() -ne $diagnosticColors.Default.ToArgb()){throw ('Diagnostic details inherited the warning color: '+$mode)}
        foreach($metricStart in $metricStarts){
            $ui.Log.Select($metricStart,1)
            if($ui.Log.SelectionColor.ToArgb() -ne $diagnosticColors.Key.ToArgb()){throw ('Diagnostic metric lost its highlight: '+$mode)}
        }
        if($ui.Command.BackColor.ToArgb() -ne $palette.Field.ToArgb()){throw ('Command field theme failed: '+$mode)}
        if($ui.Model.ForeColor.ToArgb() -ne $palette.FieldText.ToArgb()){throw ('Combo foreground theme failed: '+$mode)}
        if($mode -ne 'contrast' -and $ui.CheckConnection.BackColor -ne [Drawing.Color]::SeaGreen){throw 'Theme change erased connection-success green'}
    }
    $ui.Tabs.SelectedTab=$selectedTab
    Update-VirageSystemTheme -Force
    $afterTheme=Get-UiSettings
    foreach($key in @('Driver','Black','Resolution','Media','Slot','Page','Rotation','Orientation','RasterDepth')){
        if($themeSettings[$key] -ne $afterTheme[$key]){throw ('Theme changed a print setting: '+$key)}
    }
    Update-Transport
    if(-not $TestWorkDirectory){$TestWorkDirectory=Join-Path ([IO.Path]::GetTempPath()) ('VirageGuiTest-'+[guid]::NewGuid().ToString('N'))}
    $TestWorkDirectory=Join-Path $TestWorkDirectory ('run-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($TestWorkDirectory)
    $source=Join-Path $TestWorkDirectory 'GUI input.pgm'
    $data=New-Object byte[] (64*96);for($i=0;$i -lt $data.Length;$i++){$data[$i]=$i%256}
    $file=[IO.File]::Create($source)
    try{$header=[Text.Encoding]::ASCII.GetBytes(('P5'+[char]10+'64 96'+[char]10+'255'+[char]10));$file.Write($header,0,$header.Length);$file.Write($data,0,$data.Length)}finally{$file.Dispose()}
    for($i=0;$i -lt $ui.Resolution.Items.Count;$i++){if($ui.Resolution.Items[$i].Value -eq '720sw'){$ui.Resolution.SelectedIndex=$i;break}}
    for($i=0;$i -lt $ui.Page.Items.Count;$i++){if($ui.Page.Items[$i].Value -eq 'A6'){$ui.Page.SelectedIndex=$i;break}}
    $ui.Input.Text=$source;$ui.ModeSingle.Checked=$true
    # Compare physical geometry and the actual CLI arguments, including custom paper.
    $lengthSnapshot=@{};foreach($control in @($state.LengthFields.Keys)){$lengthSnapshot[$control]=Get-LengthMm $control}
    $unitSettings=Get-UiSettings;$unitSettings.Page='Custom';$unitSettings.Position=$true
    $unitSettings.Transport='File';$unitSettings.Output=Join-Path $TestWorkDirectory 'units-only.prn'
    $printArguments=New-VirageJobArguments $unitSettings $state.Capabilities
    $directionIndex=[Array]::IndexOf($printArguments,'--direction')
    $ditherIndex=[Array]::IndexOf($printArguments,'--dither')
    if($directionIndex -lt 0 -or $ditherIndex -lt 0 -or $printArguments[$directionIndex+1] -ne (Get-Choice $ui.Direction) -or $printArguments[$ditherIndex+1] -ne (Get-Choice $ui.Dither)){throw 'Print arguments differ from the selected direction and dithering'}
    $unitArguments=$printArguments -join [char]0
    for($cycle=0;$cycle -lt 10;$cycle++){
        foreach($unit in @('in','mm')){
            $ui.LengthUnits[$unit].Checked=$true
            foreach($control in @($ui.LeftMm,$ui.TopMm,$ui.PreviewLeft,$ui.PreviewTop,$ui.PreviewWidth,$ui.PreviewHeight)){
                if($control.DecimalPlaces -ne 2){throw 'Placement fields must show two decimal places in both units'}
            }
            $converted=Get-UiSettings
            foreach($key in @('WidthMm','HeightMm','LeftMm','TopMm')){if($converted[$key] -ne $unitSettings[$key]){throw ('Unit switch changed physical '+$key)}}
            $converted.Page='Custom';$converted.Position=$true;$converted.Transport='File';$converted.Output=$unitSettings.Output
            if(((New-VirageJobArguments $converted $state.Capabilities) -join [char]0) -cne $unitArguments){throw 'Unit switch changed CLI coordinates'}
        }
    }
    $ui.LengthUnits['in'].Checked=$true;$ui.LeftMm.Value=1;$ui.TargetPatch.Value=[decimal]0.5
    if((Get-UiSettings).LeftMm -ne 25.4 -or (Get-LengthMm $ui.TargetPatch) -ne [decimal]12.7){throw 'Inch input conversion failed'}
    $ui.LengthUnits['mm'].Checked=$true
    foreach($control in @($lengthSnapshot.Keys)){Set-LengthMm $control $lengthSnapshot[$control]}
    # Save/reload through the real preference code, exclusively in the test directory.
    $unitConfigPath=$configPath;$unitSelfTest=$SelfTest;$unitReady=$state.Ready
    try{
        $configPath=Join-Path $TestWorkDirectory 'units-preferences.json';$SelfTest=$false;$state.Ready=$false
        $ui.LengthUnits['in'].Checked=$true;Save-UiSettings
        $savedUnits=Get-Content $configPath -Raw -Encoding UTF8|ConvertFrom-Json
        if($savedUnits.LengthUnit -ne 'in' -or $savedUnits.WidthMm -ne $unitSettings.WidthMm){throw 'Unit preference save failed'}
        $ui.LengthUnits['mm'].Checked=$true;$ui.LeftMm.Value=17
        Restore-UiSettings
        $restoredUnits=Get-UiSettings
        if($restoredUnits.LengthUnit -ne 'in'){throw 'Unit preference restore failed'}
        foreach($key in @('WidthMm','HeightMm','LeftMm','TopMm')){if($restoredUnits[$key] -ne $unitSettings[$key]){throw ('Unit restore changed physical '+$key)}}
    }finally{
        $configPath=$unitConfigPath;$SelfTest=$unitSelfTest;$state.Ready=$unitReady
        $ui.LengthUnits['mm'].Checked=$true
        foreach($control in @($lengthSnapshot.Keys)){Set-LengthMm $control $lengthSnapshot[$control]}
    }

    $singleOutput=Join-Path $TestWorkDirectory 'single.prn';$ui.Output.Text=$singleOutput
    $ui.PrnPreview.Checked=$true
    if(-not $ui.PrnColor.Enabled -or -not $ui.PrnChannels.Enabled -or -not $ui.PrnUnweave.Enabled){
        throw 'PRN preview options did not become available'
    }
    $ui.PrnColor.SelectedIndex=2
    $channelCheck=@($ui.PrnChannelChecks|Where-Object{$_.Tag.Name -eq (Get-Choice $ui.CalSlot)})
    if($channelCheck.Count -ne 1 -or -not $channelCheck[0].Enabled -or
       @($ui.PrnChannelChecks|Where-Object{$_.Enabled}).Count -ne 1){throw 'Wrong channels for single-ink calibration'}
    $channelCheck[0].Checked=$true
    if(-not $PreviewSelfTest){
    Start-GuiJob
    $deadline=[datetime]::Now.AddSeconds(30)
    while($state.Busy -and [datetime]::Now -lt $deadline){Pump-GuiJob;[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10}
    if($state.Busy -or -not(Test-Path -LiteralPath $singleOutput) -or (Get-Item -LiteralPath $singleOutput).Length -le 128 -or $ui.Status.ForeColor.ToArgb() -ne (Get-VirageThemeColor 'Success').ToArgb()){throw ('GUI single-channel file job failed: '+$ui.Log.Text)}
    $ui.ModeProfile.Checked=$true
    if($ui.InkStatusGroup.Enabled -or $ui.InkRefresh.Enabled){throw 'A completed PRN job enabled ink status'}
    $prnWindow=@($ui.Form.OwnedForms|Where-Object{$_.Name -eq 'ViragePrnPreview'})
    if($prnWindow.Count -ne 1 -or -not $prnWindow[0].Text.EndsWith('single.prn')){throw 'The completed PRN did not open a preview'}
    $prnWindow[0].Close();$ui.PrnPreview.Checked=$false
    if($ui.PrnColor.Enabled -or $ui.PrnChannels.Enabled -or $ui.PrnUnweave.Enabled){
        throw 'PRN preview options remained available with preview off'
    }
    for($k=0;$k -lt 3;$k++){
        $curvePath=Join-Path $TestWorkDirectory ('curve'+$k+'.quad');$lines=New-Object 'Collections.Generic.List[string]'
        $lines.Add('## QuadToneRIP K,C,M,Y')
        foreach($ink in @('K','C','M','Y')){
            $lines.Add('# '+$ink+' Curve')
            for($v=0;$v -lt 256;$v++){$lines.Add([string]$(if($ink -eq 'K'){[int]($v*257*(1-$k*0.2))}else{0}))}
        }
        [IO.File]::WriteAllLines($curvePath,$lines.ToArray(),(New-Object Text.UTF8Encoding($false)))
        $ui.Curves[$k].Text=$curvePath
    }
    $ui.SplitTone.Checked=$true
    Set-BlendGroup 1 ([int[]]@(100,0,0));Set-BlendGroup 2 ([int[]]@(0,100,0));Set-BlendGroup 3 ([int[]]@(0,0,100))
    $blendOutput=Join-Path $TestWorkDirectory 'three-curves.prn';$ui.Output.Text=$blendOutput
    Start-GuiJob;$deadline=[datetime]::Now.AddSeconds(30)
    while($state.Busy -and [datetime]::Now -lt $deadline){Pump-GuiJob;[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10}
    if($state.Busy -or -not(Test-Path -LiteralPath $blendOutput) -or (Get-Item -LiteralPath $blendOutput).Length -le 128 -or $ui.Status.ForeColor.ToArgb() -ne (Get-VirageThemeColor 'Success').ToArgb()){throw ('GUI three-curve file job failed: '+$ui.Log.Text)}
    if(@($ui.Form.OwnedForms|Where-Object{$_.Name -eq 'ViragePrnPreview'}).Count){
        throw 'An unchecked PRN preview setting opened a window'
    }
    Set-BlendGroup 1 ([int[]]@(40,30,30));$ui.WeightSliders[1][0].Value=90
    if($ui.Weights[0][0].Value -ne 10 -or $ui.Weights[1][0].Value -ne 90 -or $ui.Weights[2][0].Value -ne 0){throw 'Cyclic sliders differ'}
    $ui.Weights[1][0].Value=0
    if($ui.WeightSliders[0][0].Value -ne 10 -or $ui.WeightSliders[1][0].Value -ne 0 -or $ui.WeightSliders[2][0].Value -ne 90){throw 'Numeric slider synchronization differs'}
    Set-BlendGroup 0 ([int[]]@(50,30,20));$ui.SplitTone.Checked=$false;$effective=Get-UiSettings
    if($effective.Weights[0][0] -ne 50 -or $effective.Weights[0][2] -ne 50 -or $effective.Weights[2][1] -ne 20){throw 'All-tone weights differ'}
    $ui.SplitTone.Checked=$true
    $large=Join-Path $TestWorkDirectory 'cancel.pgm';$file=[IO.File]::Create($large)
    try{$header=[Text.Encoding]::ASCII.GetBytes(('P5'+[char]10+'2048 4096'+[char]10+'255'+[char]10));$file.Write($header,0,$header.Length);$file.SetLength($header.Length+2048*4096)}finally{$file.Dispose()}
    $ui.Input.Text=$large;$ui.Output.Text=Join-Path $TestWorkDirectory 'cancel.prn'
    Start-GuiJob;Stop-GuiJob;$deadline=[datetime]::Now.AddSeconds(10)
    while($state.Busy -and [datetime]::Now -lt $deadline){Pump-GuiJob;[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10}
    if($state.Busy -or -not $state.Cancelled -or -not $ui.Start.Enabled){throw 'GUI owned-process stop failed'}
    $ui.Input.Text=$source;$ui.Output.Text=$blendOutput
    for($i=0;$i -lt 2000;$i++){Add-Log ('Bounded log check '+$i+' '+('x'*100))}
    if($ui.Log.TextLength -gt 132000){throw 'GUI log is unbounded'}
    Clear-VirageLog;Add-Log (Get-VirageText 'GUI проверен: один канал, три профиля, остановка своего RIP. Физических заданий не отправлялось.')
    # Real local event, mock process: requesting graceful stop must not Kill.
    $state.CancelEvent=New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::ManualReset)
    $state.Process=[pscustomobject]@{HasExited=$false}
    $state.Cancelled=$false
    try{
        Stop-GuiJob
        if(-not $state.Cancelled -or -not $state.CancelEvent.WaitOne(0)){throw 'GUI cancellation did not signal event'}
        Stop-GuiJob # repeated requests are harmless
    }finally{$state.CancelEvent.Dispose();$state.CancelEvent=$null;$state.Process=$null}
    }
    # Exercise actual read-only native queries when the user's EXE supports them.
    $nativePreviewTested=$false;$nativeDragRoundTrip=$false;$landscapeDragRoundTrip=$false
    if($state.Capabilities.PreviewSupported){
        Request-PreviewUpdate;$state.Preview.Due=[datetime]::MinValue
        $deadline=[datetime]::Now.AddSeconds(30)
        while(((-not $state.Preview.Image) -or (-not $state.Preview.Pose)) -and [datetime]::Now -lt $deadline){
            Pump-PrintPreview;[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 20
        }
        if(-not $state.Preview.Image -or -not $state.Preview.Pose){throw ('Native preview failed: '+$ui.PreviewInfo.Text)}
        $blackLabel=$ui.Black.SelectedItem.Label
        if(-not $ui.PrintSummaryRows.Mode.Value.Text.Contains((Get-VirageText '8 бит на канал')) -or
            -not $ui.PrintSummaryRows.Mode.Value.Text.Contains($blackLabel)){
            throw 'Mode summary must report source depth and the selected black ink'
        }
        $savedCaps=$state.Capabilities
        try{
            $state.Capabilities=Get-VirageCapabilities $runtime 'escp2-xp750'
            Update-PrintSummary
            if($ui.PrintSummaryRows.Mode.Value.Text.Contains($blackLabel) -or
                -not $ui.PrintSummaryRows.Mode.Value.Text.Contains((Get-VirageText '8 бит на канал'))){
                throw 'Mode summary must omit the black position on XP-750'
            }
        }finally{
            $state.Capabilities=$savedCaps
            Update-PrintSummary
        }
        if($state.Capabilities.RasterDepthSupported){
            $savedDepth=$ui.RasterDepth.SelectedIndex
            try{
                $ui.RasterDepth.SelectedIndex=2
                if(-not $ui.PrintSummaryRows.Mode.Value.Text.Contains((Get-VirageText '16 бит на канал'))){throw 'Mode summary must report the chosen raster depth'}
            }finally{$ui.RasterDepth.SelectedIndex=$savedDepth}
        }
        if($state.Preview.Meta.source_width -ne 64 -or $state.Preview.Meta.source_height -ne 96){throw 'Native thumbnail source dimensions differ'}
        $nativePreviewTested=$true
        <#
        .SYNOPSIS
        Waits for the native preview layout during the GUI self-test and reports diagnostics on timeout.

        .DESCRIPTION
        Pumps Windows messages during the self-test wait so results can be applied on the UI
        thread.

        .INPUTS
        None.
        #>
        function Wait-PreviewConfirmation {
            $state.Preview.Due=[datetime]::MinValue;$deadline=[datetime]::Now.AddSeconds(30)
            $p=$state.Preview
            while(($p.Pending -or $p.Process -or ($p.QuietPoseKey -and $p.PoseKey -ne $p.QuietPoseKey)) -and [datetime]::Now -lt $deadline){
                Pump-PrintPreview;[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 20
            }
            if($p.Pending -or -not $p.Pose -or ($p.QuietPoseKey -and $p.PoseKey -ne $p.QuietPoseKey)){
                throw ('Preview layout confirmation failed: '+$ui.PreviewInfo.Text)
            }
        }
        $ui.Tabs.SelectedTab=$layoutTab.Page;[Windows.Forms.Application]::DoEvents()
        Wait-PreviewConfirmation
        $state.Preview.Crop=@(4,4,50,80)
        $state.Preview.CropSource=$state.Preview.DesiredSource
        Request-PreviewUpdate;Wait-PreviewConfirmation
        Move-PreviewFromKey ([Windows.Forms.KeyEventArgs]::new([Windows.Forms.Keys]::Delete))
        if($ui.Input.Text -or $state.Preview.Pose -or $state.Preview.Image -or
           @($state.Preview.Crop).Count -or -not (Test-Path -LiteralPath $source -PathType Leaf)){
            throw 'Delete must clear the cropped preview and preserve the source file'
        }
        $ui.Input.Text=$source
        Wait-PreviewConfirmation
        if($state.Preview.Pose.source_width -ne 64 -or $state.Preview.Pose.source_height -ne 96){
            throw 'Reopening the source after Delete must restore the full frame'
        }
        if($fullPhotoRotation){
            $savedRotation=$ui.Rotation.SelectedIndex
            $expectedAngle=$state.Preview.Pose.rotation
            $savedCrop=@($state.Preview.Crop)
            foreach($click in 1..4){
                $expectedAngle=($expectedAngle+90)%360
                $ui.PreviewRotate.PerformClick()
                Wait-PreviewConfirmation
                $printArguments=New-VirageJobArguments (Get-UiSettings) $state.Capabilities
                $rotateIndex=[array]::IndexOf($printArguments,'--rotate')
                if((Get-Choice $ui.Rotation) -ne [string]$expectedAngle -or $state.Preview.Pose.rotation -ne $expectedAngle -or
                   $rotateIndex -lt 0 -or $printArguments[$rotateIndex+1] -ne [string]$expectedAngle -or
                   ($state.Preview.Crop -join ',') -ne ($savedCrop -join ',')){
                    throw 'Toolbar rotation must agree with the preview and print command and preserve the crop'
                }
            }
            $ui.Rotation.SelectedIndex=$savedRotation
            Wait-PreviewConfirmation
        }
        $ui.PreviewWidth.Value=[decimal]22.4;Wait-PreviewConfirmation
        if([math]::Abs((Get-LengthMm $ui.PreviewWidth)-22.4) -gt 0.001 -or [math]::Abs((Get-LengthMm $ui.PreviewHeight)-33.6) -gt 0.001){
            throw 'Portrait size inputs must preserve physical proportions'
        }
        $ui.PreviewCanvas.Refresh()
        if(-not $ui.PreviewCanvas.Focus()){throw 'Preview must accept keyboard focus'}
        $left=$state.Preview.Pose.left_pt
        $rightKey=New-Object Windows.Forms.KeyEventArgs([Windows.Forms.Keys]::Right)
        $shiftRight=New-Object Windows.Forms.KeyEventArgs([Windows.Forms.Keys]::Right -bor [Windows.Forms.Keys]::Shift)
        $sequence=$state.Preview.Sequence;$previewHelp=$ui.PreviewInfo.Text
        Move-PreviewFromKey $rightKey
        Move-PreviewFromKey $shiftRight
        if($state.Preview.Pending -or -not $ui.PreviewScale.Enabled -or $ui.PreviewInfo.Text -ne $previewHelp){
            throw 'Keyboard movement must keep the preview and placement controls active'
        }
        Wait-PreviewConfirmation
        if($state.Preview.Sequence -ne $sequence+1){throw 'Consecutive keys should use one native layout query'}
        if(-not $rightKey.Handled -or -not $shiftRight.Handled -or [math]::Abs(($state.Preview.Pose.left_pt-$left)*25.4/72-1.1) -gt 0.001){
            throw 'Portrait arrow keys must move by 0.1 and 1 mm'
        }
        $pose=$state.Preview.Pose;$savedX=$pose.left_pt
        $ui.PreviewToolbar.Controls[0].PerformClick();Wait-PreviewConfirmation
        $pose=$state.Preview.Pose
        if([math]::Abs($pose.left_pt-$savedX) -gt 0.0001 -or
           [math]::Abs(2*$pose.top_pt+$pose.height_pt-$pose.bounds[1]-$pose.bounds[3]) -gt 0.0001){
            throw 'Portrait vertical alignment must center only the displayed Y axis'
        }
        $ui.PreviewCanvas.Refresh()
        $pageBeforeClip=$state.Preview.PageRect
        if($state.Capabilities.ClippingSupported){
            $rect=$state.Preview.ImageRect
            $point=[Drawing.Point]::new([int]($rect.X+$rect.Width/2),[int]($rect.Y+$rect.Height/2))
            Begin-PreviewDrag $point
            if(-not $state.Preview.Drag){throw 'Preview drag must start before crossing the printable edge'}
            $delta=[int][math]::Ceiling(($state.Preview.Pose.left_pt+12)*$state.Preview.Zoom)
            Move-PreviewDrag ([Drawing.Point]::new($point.X-$delta,$point.Y))
            $ui.PreviewCanvas.Refresh()
            if(-not $state.Preview.PageRect.Equals($pageBeforeClip)){throw 'Paper and rulers must stay fixed during clipping drag'}
            End-PreviewDrag;Wait-PreviewConfirmation;$ui.PreviewCanvas.Refresh()
            if(-not $state.Preview.PageRect.Equals($pageBeforeClip)){throw 'Paper must stay fixed after clipping confirmation'}
            $pose=$state.Preview.Pose
            $clippedMm=([math]::Max(0.0,$pose.bounds[0])-$pose.left_pt)*25.4/72
            $expected='← '+$clippedMm.ToString('0.##')+' '+(Get-LengthSymbol)
            if(-not $ui.PreviewClipInfo.Visible -or -not $ui.PreviewClipInfo.Text.Contains($expected)){
                throw ('Preview clipping: expected '+$expected+'; got '+$ui.PreviewClipInfo.Text+'; visible='+$ui.PreviewClipInfo.Visible)
            }
            $ui.LengthUnits['in'].Checked=$true
            if($ui.PreviewClipInfo.Text -notmatch '\bin\b' -or (Get-LengthSymbol) -ne 'in'){throw 'Preview clipping and ruler units must follow Layout units'}
            $ui.LengthUnits['mm'].Checked=$true
        }
        $ui.Fit.Checked=$true;Wait-PreviewConfirmation;$ui.PreviewCanvas.Refresh()
        if(-not $state.Preview.PageRect.Equals($pageBeforeClip) -or $state.Preview.Clipped){
            throw 'Fit must restore placement without changing paper zoom or leaving a clipping warning'
        }
        if($ui.PreviewInfo.Text -notmatch 'Shift'){throw 'Keyboard help must be visible under the preview'}
        $ui.PreviewScale.Value=50;Wait-PreviewConfirmation
        $ui.PreviewCanvas.Refresh();$rect=$state.Preview.ImageRect
        $point=New-Object Drawing.Point(([int]($rect.X+$rect.Width/2)),([int]($rect.Y+$rect.Height/2)))
        Begin-PreviewDrag $point
        if(-not $state.Preview.Drag){throw 'Native preview drag did not start'}
        $dragSequence=$state.Preview.Sequence
        $savedPrintLeft=Get-LengthMm $ui.LeftMm
        Move-PreviewDrag (New-Object Drawing.Point(($point.X+19),($point.Y+23)))
        Pump-PrintPreview
        if($state.Preview.Sequence -ne $dragSequence -or (Get-LengthMm $ui.LeftMm) -ne $savedPrintLeft){
            throw 'Mouse move must not update print fields or run a native preview query'
        }
        $dragX=[double]$state.Preview.Pose.left_pt;$dragY=[double]$state.Preview.Pose.top_pt
        if([math]::Abs([double](Get-LengthMm $ui.PreviewLeft)-$dragX*25.4/72) -gt 0.00001){
            throw 'Preview coordinates must follow the image during mouse move'
        }
        End-PreviewDrag
        if(-not $state.Preview.Pose -or [math]::Abs($state.Preview.Pose.left_pt-$dragX) -gt 0.00001 -or [math]::Abs($state.Preview.Pose.top_pt-$dragY) -gt 0.00001){throw 'Mouse release must preserve displayed placement while querying native layout'}
        Wait-PreviewConfirmation
        if([math]::Abs($state.Preview.Pose.left_pt-$dragX) -gt 0.01 -or [math]::Abs($state.Preview.Pose.top_pt-$dragY) -gt 0.01){throw ('Native drag position snapped back: '+$dragX+','+$dragY+' -> '+$state.Preview.Pose.left_pt+','+$state.Preview.Pose.top_pt)}
        $nativeDragRoundTrip=$true
        # Reproduce the reported drag -> fit checkbox interaction.
        $ui.Fit.Checked=$true
        if($ui.Position.Checked){throw 'Fit checkbox must clear manual positioning'}
        Wait-PreviewConfirmation
        $fitPose=$state.Preview.Pose
        if([math]::Abs(2*$fitPose.left_pt+$fitPose.width_pt-$fitPose.bounds[0]-$fitPose.bounds[2]) -gt 0.00001 -or [math]::Abs(2*$fitPose.top_pt+$fitPose.height_pt-$fitPose.bounds[1]-$fitPose.bounds[3]) -gt 0.00001){throw 'Fit checkbox must center in native printable bounds'}
        $state.Preview.Sync=$true
        try{$ui.Position.Checked=$false;$ui.Fit.Checked=$true;$ui.OrientationChoices['landscape'].Checked=$true}finally{$state.Preview.Sync=$false}
        Request-PreviewUpdate;Wait-PreviewConfirmation;$ui.PreviewCanvas.Refresh()
        if($state.Preview.Pose.rotation -ne 90 -or $state.Preview.Pose.page_width_pt -ne 297 -or $state.Preview.Pose.page_height_pt -ne 420){throw 'Landscape must turn layout and retain physical A6 feed dimensions'}
        if((Get-PreviewPageTurn 420 297) -or -not(Get-PreviewPageTurn 297 420)){throw 'Landscape orientation must account for physical page aspect'}
        if([math]::Abs($state.Preview.FeedMarkerTip.X-($state.Preview.PageRect.Right+1)) -gt 0.01 -or [math]::Abs($state.Preview.FeedMarkerTip.Y-($state.Preview.PageRect.Top+$state.Preview.PageRect.Height/2)) -gt 0.01){throw 'Print-start marker must be at the right edge of landscape view'}
        if($state.Preview.FeedMarkerTip.X -ge $state.Preview.FeedMarkerBase.X){throw 'Landscape marker must point inward from the right edge'}
        if($state.Preview.PageRect.Width -le $state.Preview.PageRect.Height){throw 'Landscape preview must be horizontal'}
        $ui.PreviewScale.Value=40;Wait-PreviewConfirmation;$ui.PreviewCanvas.Refresh()
        $rect=$state.Preview.ImageRect;$point=New-Object Drawing.Point(([int]($rect.X+$rect.Width/2)),([int]($rect.Y+$rect.Height/2)))
        Begin-PreviewDrag $point
        if(-not $state.Preview.Drag){throw 'Landscape hit test failed'}
        $beforeX=[double]$state.Preview.Pose.left_pt;$beforeY=[double]$state.Preview.Pose.top_pt;$zoom=$state.Preview.Zoom
        Move-PreviewDrag (New-Object Drawing.Point(($point.X+17),($point.Y+11)))
        $dragX=[double]$state.Preview.Pose.left_pt;$dragY=[double]$state.Preview.Pose.top_pt
        if([math]::Abs($dragX-($beforeX+11/$zoom)) -gt 0.01 -or [math]::Abs($dragY-($beforeY-17/$zoom)) -gt 0.01){throw ('Landscape drag axes: before='+$beforeX+','+$beforeY+' after='+$dragX+','+$dragY+' zoom='+$zoom+' turned='+$state.Preview.ViewTurned)}
        End-PreviewDrag;Wait-PreviewConfirmation
        if([math]::Abs($state.Preview.Pose.left_pt-$dragX) -gt 0.01 -or [math]::Abs($state.Preview.Pose.top_pt-$dragY) -gt 0.01){throw 'Landscape native confirmation snapped back'}
        $landscapeDragRoundTrip=$true
        if($state.Capabilities.ViewOriginSupported){
            $ui.Position.Checked=$false;Wait-PreviewConfirmation
            $pose=$state.Preview.Pose
            if([math]::Abs($pose.left_pt-$pose.bounds[0]) -gt 0.0001 -or
               [math]::Abs($pose.top_pt+$pose.height_pt-$pose.bounds[3]) -gt 0.0001){
                throw 'Landscape automatic placement must start at the displayed printable top-left'
            }
            $ui.Position.Checked=$true;Wait-PreviewConfirmation
            if([math]::Abs($state.Preview.Pose.left_pt-$dragX) -gt 0.01 -or [math]::Abs($state.Preview.Pose.top_pt-$dragY) -gt 0.01){
                throw 'Turning manual placement back on must restore the manual coordinates'
            }
        }
        $pose=$state.Preview.Pose;$savedX=$pose.left_pt
        $ui.PreviewToolbar.Controls[1].PerformClick();Wait-PreviewConfirmation
        $pose=$state.Preview.Pose
        if([math]::Abs($pose.left_pt-$savedX) -gt 0.0001 -or
           [math]::Abs(2*$pose.top_pt+$pose.height_pt-$pose.bounds[1]-$pose.bounds[3]) -gt 0.0001){
            throw 'Landscape horizontal alignment must center only the displayed X axis'
        }
        $ui.PreviewHeight.Value=[decimal]18;Wait-PreviewConfirmation
        if([math]::Abs((Get-LengthMm $ui.PreviewHeight)-18) -gt 0.001 -or [math]::Abs((Get-LengthMm $ui.PreviewWidth)-12) -gt 0.001){
            throw 'Landscape size inputs must follow the displayed axes'
        }
        $left=$state.Preview.Pose.left_pt;$top=$state.Preview.Pose.top_pt
        Move-PreviewFromKey (New-Object Windows.Forms.KeyEventArgs([Windows.Forms.Keys]::Down))
        Wait-PreviewConfirmation
        if([math]::Abs(($state.Preview.Pose.left_pt-$left)*25.4/72-0.1) -gt 0.001 -or [math]::Abs($top-$state.Preview.Pose.top_pt) -gt 0.001){
            throw 'Landscape Down key must move down on the displayed sheet'
        }
        $ui.OrientationChoices['portrait'].Checked=$true;Wait-PreviewConfirmation
        if($ui.Fit.Checked -or -not $ui.Position.Checked){throw 'Landscape drag must leave manual placement active in portrait'}
        $ui.Rotation.SelectedIndex=0
        if(-not $ui.Fit.Checked -or $ui.Position.Checked){throw 'Automatic rotation must enable fit and clear manual positioning'}
        Wait-PreviewConfirmation;$ui.PreviewCanvas.Refresh()
        if((Get-Choice $ui.Rotation) -ne 'auto' -or -not $ui.PreviewScale.Enabled){throw 'Automatic rotation must complete in portrait with editable preview'}
        $rect=$state.Preview.ImageRect
        $point=New-Object Drawing.Point(([int]($rect.X+$rect.Width/2)),([int]($rect.Y+$rect.Height/2)))
        Begin-PreviewDrag $point
        if(-not $state.Preview.Drag){throw 'Portrait preview drag did not start after selecting automatic rotation'}
        $angle=$state.Preview.Pose.rotation;$beforeX=$state.Preview.Pose.left_pt
        Move-PreviewDrag (New-Object Drawing.Point(($point.X+17),($point.Y+11)))
        $dragX=$state.Preview.Pose.left_pt;$dragY=$state.Preview.Pose.top_pt
        End-PreviewDrag;Wait-PreviewConfirmation
        if($dragX -le $beforeX -or [math]::Abs($state.Preview.Pose.left_pt-$dragX) -gt 0.01 -or [math]::Abs($state.Preview.Pose.top_pt-$dragY) -gt 0.01 -or $state.Preview.Pose.rotation -ne $angle){throw 'Portrait drag must move the auto-rotated image without changing its angle'}
        $beforeWidth=$state.Preview.Pose.width_pt
        $ui.PreviewScale.Value=50;Wait-PreviewConfirmation
        if($state.Preview.Pose.width_pt -ge $beforeWidth){throw 'Portrait preview scale must remain editable after automatic rotation'}
        $ui.OrientationChoices['landscape'].Checked=$true;Wait-PreviewConfirmation
        $ui.Flip.Checked=$true;Request-PreviewUpdate;Wait-PreviewConfirmation
        $mirrorFlag=if($state.Capabilities.MirrorAxisSupported){'--mirror-axis'}else{'--flip'}
        if(-not $state.Preview.RenderFlip -or (New-ViragePreviewArguments (Get-UiSettings) $state.Capabilities 'Layout') -notcontains $mirrorFlag){throw 'Flip must reach preview and print'}
        if($state.Capabilities.NegativeSupported){
            $tone=$state.Preview.Image.GetPixel(0,0).R
            $ui.Negative.Checked=$true;Wait-PreviewConfirmation
            if([math]::Abs($state.Preview.Image.GetPixel(0,0).R+$tone-255) -gt 1 -or
               (New-VirageJobArguments (Get-UiSettings) $state.Capabilities) -notcontains '--negative'){
                throw 'Negative must invert the preview and reach the print command'
            }
            $ui.Negative.Checked=$false;Wait-PreviewConfirmation
            if($state.Preview.Image.GetPixel(0,0).R -ne $tone){throw 'Negative toggle did not restore the original thumbnail'}
        }
        # Exercise all eight handles against the native layout in both views.
        foreach($orientationIndex in @(0,1)){
            Reset-PreviewCrop;Wait-PreviewConfirmation
            $ui.Position.Checked=$false;$ui.Fit.Checked=$true
            $ui.OrientationChoices[@('portrait','landscape')[$orientationIndex]].Checked=$true;Request-PreviewUpdate;Wait-PreviewConfirmation
            foreach($kind in @('Resize','Crop')){
                for($handleIndex=0;$handleIndex -lt 4;$handleIndex++){
                    Write-Host ('HANDLE CHECK orientation='+$orientationIndex+' kind='+$kind+' index='+$handleIndex)
                    $previous=$state.Preview.Pose.PSObject.Copy()
                    $previousPitch=$previous.width_pt/$(if($previous.rotation -eq 90){$previous.source_height}else{$previous.source_width})
                    $hadCrop=@($state.Preview.Crop).Count -eq 4
                    Reset-PreviewCrop
                    if($hadCrop){
                        $restored=$state.Preview.Pose
                        $restoredPitch=$restored.width_pt/$(if($restored.rotation -eq 90){$restored.source_height}else{$restored.source_width})
                        if($ui.Fit.Checked -or [math]::Abs($previousPitch-$restoredPitch) -gt 0.00001){throw 'Reset crop must keep scale without fitting'}
                    }
                    # Check the frame and full source together BEFORE asynchronous confirmation.
                    if(@($state.Preview.RenderCrop).Count -or $state.Preview.Pose.source_width -ne $state.Preview.Meta.source_width){throw 'Reset crop must restore source and frame atomically'}
                    $immediate=$state.Preview.Pose.PSObject.Copy()
                    Wait-PreviewConfirmation
                    foreach($key in @('width_pt','height_pt','left_pt','top_pt')){if([math]::Abs($immediate.$key-$state.Preview.Pose.$key) -gt 0.00001){throw ('Reset crop stretched after native confirmation: '+$key)}}
                    $ui.PreviewScale.Value=50;Wait-PreviewConfirmation;$ui.PreviewCanvas.Refresh()
                    $p=$state.Preview;$before=$p.Pose|ConvertTo-Json -Depth 5|ConvertFrom-Json
                    $handles=@(Get-PreviewHandles|Where-Object{$_.Kind -eq $kind})
                    if($handles.Count -ne 4){throw ('Missing '+$kind+' handles')}
                    $handle=$handles[$handleIndex];$r=$handle.Rect
                    $pt=New-Object Drawing.Point(([int]($r.X+$r.Width/2)),([int]($r.Y+$r.Height/2)))
                    $cx=$p.ImageRect.X+$p.ImageRect.Width/2;$cy=$p.ImageRect.Y+$p.ImageRect.Height/2
                    $dx=$(if($handle.ScreenEdge.Contains('L')){8}elseif($handle.ScreenEdge.Contains('R')){-8}else{0})
                    $dy=$(if($handle.ScreenEdge.Contains('T')){8}elseif($handle.ScreenEdge.Contains('B')){-8}else{0})
                    Begin-PreviewDrag $pt
                    if(-not $p.Drag -or $p.Drag.Kind -ne $kind){throw ('Handle hit test failed: '+$kind)}
                    Move-PreviewDrag (New-Object Drawing.Point(($pt.X+$dx),($pt.Y+$dy)))
                    $expected=$p.Pose|ConvertTo-Json -Depth 5|ConvertFrom-Json
                    if($kind -eq 'Resize'){
                        if($expected.width_pt -ge $before.width_pt -or [math]::Abs($expected.width_pt/$expected.height_pt-$before.width_pt/$before.height_pt) -gt 0.00001){throw 'Corner resize must shrink proportionally'}
                    }else{
                        if(@($p.Crop).Count -ne 4 -or ($expected.source_width -eq $before.source_width -and $expected.source_height -eq $before.source_height)){throw 'White handle must crop original pixels'}
                        if([math]::Abs(($expected.width_pt/$expected.height_pt)-$(if($expected.rotation -eq 90){$expected.source_height/$expected.source_width}else{$expected.source_width/$expected.source_height})) -gt 0.00001){throw 'Cropped preview aspect is wrong'}
                        $job=Get-UiSettings;$args=New-ViragePreviewArguments $job $state.Capabilities 'Layout'
                        if($args -notcontains '--crop-pixels'){throw 'Crop must reach native printing arguments'}
                        $thumbArgs=New-ViragePreviewArguments $job $state.Capabilities 'Thumbnail' (Join-Path $TestWorkDirectory 'unused.bmp')
                        if($thumbArgs -contains '--crop-pixels'){throw 'Thumbnail cache must retain full original image'}
                    }
                    End-PreviewDrag;Wait-PreviewConfirmation
                    foreach($key in @('left_pt','top_pt','width_pt','height_pt','source_width','source_height')){
                        if([math]::Abs($p.Pose.$key-$expected.$key) -gt 0.01){throw ('Native handle confirmation differs: '+$kind+' '+$orientationIndex+' '+$key)}
                    }
                }
            }
        }
        Reset-PreviewCrop;Wait-PreviewConfirmation
        if($state.Capabilities.ClippingSupported){
            foreach($orientationIndex in @(0,1)){
                $ui.OrientationChoices[@('portrait','landscape')[$orientationIndex]].Checked=$true
                $ui.Fit.Checked=$true;Wait-PreviewConfirmation

                $fitPose=$state.Preview.Pose.PSObject.Copy()
                $ui.PreviewFill.PerformClick();Wait-PreviewConfirmation
                $filled=$state.Preview.Pose
                $bounds=$filled.bounds
                $fitAspect=$fitPose.width_pt/$fitPose.height_pt
                if($ui.Fit.Checked -or -not $ui.Position.Checked -or -not $ui.PreviewClipInfo.Visible -or
                   $filled.width_pt -lt ($bounds[2]-$bounds[0])-0.001 -or $filled.height_pt -lt ($bounds[3]-$bounds[1])-0.001 -or
                   [math]::Abs($filled.width_pt/$filled.height_pt-$fitAspect) -gt 0.00001 -or
                   [math]::Abs(2*$filled.left_pt+$filled.width_pt-$bounds[0]-$bounds[2]) -gt 0.001 -or
                   [math]::Abs(2*$filled.top_pt+$filled.height_pt-$bounds[1]-$bounds[3]) -gt 0.001 -or
                   (New-ViragePreviewArguments (Get-UiSettings) $state.Capabilities 'Layout') -notcontains '--clip-to-printable'){
                    throw 'Fill Photo must center a proportionally scaled image and clip it to the printable bounds'
                }
                if($state.Capabilities.StretchPageSupported){
                    $ui.PreviewFillPage.PerformClick();Wait-PreviewConfirmation
                    $pageFill=$state.Preview.Pose
                    $left=[math]::Max(0.0,$bounds[0]);$top=[math]::Max(0.0,$bounds[1])
                    $right=[math]::Min($pageFill.page_width_pt,$bounds[2]);$bottom=[math]::Min($pageFill.page_height_pt,$bounds[3])
                    if([math]::Abs($pageFill.left_pt-$left) -gt 0.001 -or [math]::Abs($pageFill.top_pt-$top) -gt 0.001 -or
                       [math]::Abs($pageFill.width_pt-($right-$left)) -gt 0.001 -or
                       [math]::Abs($pageFill.height_pt-($bottom-$top)) -gt 0.001 -or
                       $ui.Fit.Checked -or $ui.Position.Checked -or $state.Preview.Clipped -or
                       (New-ViragePreviewArguments (Get-UiSettings) $state.Capabilities 'Layout') -notcontains '--stretch-to-printable'){
                        throw 'Fill Page must stretch the entire photo to all four printable margins'
                    }
                }
                $ui.PreviewToolbar.Controls[4].PerformClick();Wait-PreviewConfirmation
                if(-not $ui.Fit.Checked -or $state.Preview.Clipped){throw 'Fit must restore the full image after Fill Photo'}

                $fitWidth=Get-PreviewFitWidth $state.Preview.Pose
                $ui.PreviewScale.Value=160;Wait-PreviewConfirmation
                $pose=$state.Preview.Pose
                $job=Get-UiSettings
                if([math]::Abs($pose.width_pt/$fitWidth-1.6) -gt 0.001 -or
                   ($pose.width_pt -le $pose.page_width_pt -and $pose.height_pt -le $pose.page_height_pt) -or
                   -not $ui.PreviewClipInfo.Visible -or $job.Fit -or
                   (New-ViragePreviewArguments $job $state.Capabilities 'Layout') -notcontains '--clip-to-printable'){
                    throw 'Scale above 100% must extend beyond the sheet and use print clipping'
                }

                $ui.Fit.Checked=$true;Wait-PreviewConfirmation;$ui.PreviewCanvas.Refresh()
                $p=$state.Preview;$before=$p.Pose.PSObject.Copy()
                $r=(Get-PreviewHandles | Where-Object {$_.ScreenEdge -eq 'BR'}).Rect
                $start=New-Object Drawing.Point(([int]($r.X+$r.Width/2)),([int]($r.Y+$r.Height/2)))
                Begin-PreviewDrag $start
                if($p.Drag.Kind -ne 'Resize'){throw 'Oversize corner drag did not start'}
                Move-PreviewDrag (New-Object Drawing.Point(($start.X+50),($start.Y+50)))
                $grown=$p.Pose.PSObject.Copy()
                End-PreviewDrag;Wait-PreviewConfirmation
                if($grown.width_pt -le $before.width_pt -or
                   [math]::Abs($grown.width_pt/$grown.height_pt-$before.width_pt/$before.height_pt) -gt 0.00001 -or
                   [math]::Abs($p.Pose.width_pt-$grown.width_pt) -gt 0.01){
                    throw 'Corner resize past fit must preserve proportions and survive native confirmation'
                }
                $ui.Fit.Checked=$true;Wait-PreviewConfirmation
            }
        }
        $ui.Flip.Checked=$false;Request-PreviewUpdate;Wait-PreviewConfirmation
        $ui.PreviewCanvas.Refresh()
        if($ScreenshotPath){
            $ui.PreviewCanvas.Refresh();[Windows.Forms.Application]::DoEvents()
            $bitmap=New-Object Drawing.Bitmap($ui.Form.Width,$ui.Form.Height)
            try{$ui.Form.DrawToBitmap($bitmap,(New-Object Drawing.Rectangle(0,0,$bitmap.Width,$bitmap.Height)));$bitmap.Save(($ScreenshotPath+'.landscape.png'),[Drawing.Imaging.ImageFormat]::Png)}finally{$bitmap.Dispose()}
        }
    }else{
        Request-PreviewUpdate
        if($ui.PreviewInfo.Text -notmatch (Get-VirageText 'пересоберите|пересборки')){throw 'Unsupported native preview needs a visible rebuild notice'}
    }
    Clear-PreviewBitmaps
    # Test drag/scale without pretending an older native EXE supports queries.
    $state.Preview.Simulated=$true;$state.Preview.Pending=$false;$ui.OrientationChoices['portrait'].Checked=$true
    $state.Preview.Image=New-Object Drawing.Bitmap(64,96)
    $graphics=[Drawing.Graphics]::FromImage($state.Preview.Image)
    try{$graphics.Clear([Drawing.Color]::LightSteelBlue);$graphics.FillEllipse([Drawing.Brushes]::SteelBlue,8,16,48,48)}finally{$graphics.Dispose()}
    $state.Preview.Image.SetPixel(0,0,[Drawing.Color]::Red);$state.Preview.Image.SetPixel(63,0,[Drawing.Color]::Lime)
    $state.Preview.Image.SetPixel(0,95,[Drawing.Color]::Blue);$state.Preview.Image.SetPixel(63,95,[Drawing.Color]::Yellow)
    $state.Preview.Pose=[pscustomobject]@{page_width_pt=297.0;page_height_pt=420.0;bounds=@(9.0,0.0,288.0,420.0);left_pt=50.0;top_pt=70.0;width_pt=160.0;height_pt=240.0;rotation=0;source_width=64;source_height=96}
    $ui.Tabs.SelectedTab=$layoutTab.Page;[Windows.Forms.Application]::DoEvents();$ui.PreviewCanvas.Refresh()
    $portraitBitmap=Get-OrientedThumbnail
    if($portraitBitmap.GetPixel(0,0).ToArgb() -ne [Drawing.Color]::Red.ToArgb() -or $portraitBitmap.GetPixel(63,95).ToArgb() -ne [Drawing.Color]::Yellow.ToArgb()){throw 'Portrait thumbnail must preserve native orientation without an extra 180-degree turn'}
    $state.Preview.Pose.rotation=90
    $turnedBitmap=Get-OrientedThumbnail
    if($turnedBitmap.GetPixel(0,0).ToArgb() -ne [Drawing.Color]::Lime.ToArgb() -or $turnedBitmap.GetPixel(95,63).ToArgb() -ne [Drawing.Color]::Blue.ToArgb()){throw 'Turned thumbnail must use the same leading source edge as native rotation'}
    $state.Preview.Pose.rotation=0
    if(-not(Get-PreviewPageTurn 420 297) -or (Get-PreviewPageTurn 297 420)){throw 'Portrait orientation must account for physical page aspect'}
    if([math]::Abs($state.Preview.FeedMarkerTip.Y-($state.Preview.PageRect.Top-1)) -gt 0.01){throw 'Leading-edge marker must stay at the top edge in portrait view'}
    $state.Preview.RenderFlip=$true
    $flipped=Get-OrientedThumbnail
    if($flipped.GetPixel(0,0).ToArgb() -ne [Drawing.Color]::Lime.ToArgb() -or $flipped.GetPixel(63,95).ToArgb() -ne [Drawing.Color]::Blue.ToArgb()){throw 'Flip must mirror thumbnail without changing tones'}
    $state.Preview.RenderFlip=$false;[void](Get-OrientedThumbnail)
    Center-PreviewImage
    if([math]::Abs($state.Preview.Pose.left_pt-68.5) -gt 0.00001 -or [math]::Abs($state.Preview.Pose.top_pt-90) -gt 0.00001){throw 'Preview centering differs'}
    $ui.PreviewScale.Value=50
    if([math]::Abs($state.Preview.Pose.width_pt-139.5) -gt 0.00001 -or $ui.Fit.Checked -or -not $ui.Position.Checked){throw 'Preview scale/CLI binding differs'}
    $ui.PreviewCanvas.Refresh();$rect=$state.Preview.ImageRect
    $point=New-Object Drawing.Point(([int]($rect.X+$rect.Width/2)),([int]($rect.Y+$rect.Height/2)))
    Begin-PreviewDrag $point;Move-PreviewDrag (New-Object Drawing.Point(-10000,-10000));End-PreviewDrag
    $settings=Get-UiSettings
    if($state.Capabilities.ClippingSupported){
        if($state.Preview.Pose.left_pt -ge 0 -or $state.Preview.Pose.top_pt -ge 0 -or $settings.LeftMm -ge 0 -or $settings.TopMm -ge 0){throw 'Free drag must preserve negative coordinates'}
        $ui.PreviewTop.Value=600
        if($state.Preview.Pose.top_pt -le $state.Preview.Pose.page_height_pt -or $state.Preview.Pose.rotation -ne 0){throw 'Numeric placement outside the sheet must preserve rotation'}
        Center-PreviewImage
    }else{
        if([math]::Abs($settings.LeftMm-3.175) -gt 0.000001 -or $settings.TopMm -ne 0){throw 'Legacy preview must respect printable bounds'}
    }
    if($ScreenshotPath){
        for($index=0;$index -lt $ui.Tabs.TabPages.Count;$index++){
            $ui.Tabs.SelectedIndex=$index;[Windows.Forms.Application]::DoEvents()
            $target=$(if($index -eq 0){$ScreenshotPath}else{[IO.Path]::Combine([IO.Path]::GetDirectoryName($ScreenshotPath),[IO.Path]::GetFileNameWithoutExtension($ScreenshotPath)+'-'+$index+'.png')})
            $bitmap=New-Object Drawing.Bitmap($ui.Form.Width,$ui.Form.Height)
            try{$ui.Form.DrawToBitmap($bitmap,(New-Object Drawing.Rectangle(0,0,$bitmap.Width,$bitmap.Height)));$bitmap.Save($target,[Drawing.Imaging.ImageFormat]::Png)}
            finally{$bitmap.Dispose()}
        }
    }
    $report=[ordered]@{tabs=@($ui.Tabs.TabPages|ForEach-Object{$_.Text});models=$models.Count;driver=(Get-Choice $ui.Model);resolutions=$state.Capabilities.Options.Resolution.Count;pages=$state.Capabilities.Pages.Count;gamma=@([int]$ui.Gamma.Minimum,[int]$ui.Gamma.Maximum);limit=@([int]$ui.Limit.Minimum,[int]$ui.Limit.Maximum);rasterDepthChoices=$ui.RasterDepth.Items.Count;rasterDepthSupported=$state.Capabilities.RasterDepthSupported;physicalPrintJobs=0;sourceImageDecoded=$false;connectionSuccessGreen=$true;singleChannelFileJob=(-not [bool]$PreviewSelfTest);threeCurveFileJob=(-not [bool]$PreviewSelfTest);ownedProcessStop=(-not [bool]$PreviewSelfTest);cooperativeCancelEvent=(-not [bool]$PreviewSelfTest);boundedLog=(-not [bool]$PreviewSelfTest);cyclicSliders=(-not [bool]$PreviewSelfTest);allToneAndSplitTone=(-not [bool]$PreviewSelfTest);language=(Get-VirageLanguage);languageSwitchPreservesIds=$true;languagesTested=$languagesTested;wordmarkSingleControl=($ui.Wordmark.Text -eq "VirageRIP Light");orientationChoices=$ui.OrientationChoices.Count;previewColumns=$ui.LayoutColumns.ColumnCount;previewTab=$layoutTab.Page.Text;previewFreePlacement=([bool]$state.Capabilities.ClippingSupported);previewScaleBoundToCLI=$true;nativePreviewRuntimeTested=$nativePreviewTested;nativeDragRoundTrip=$nativeDragRoundTrip;landscapeDragRoundTrip=$landscapeDragRoundTrip;landscapePrintStartRight=$true;portraitImageMatchesNativeOrientation=$true;systemTheme=$script:viragePalette.Mode;themeSwitchPreservesIds=$true;highContrastPaletteTested=$true;splashShown=([bool]$splash -and $splash.State.Shown);splashClosed=([bool]$splash -and $splash.State.Closed);imageSectionFirst=$true;lengthUnitsTested=2;lengthUnitCliInvariant=$true;lengthUnitPreferenceRoundTrip=$true;cropResetPreservesScale=$nativePreviewTested;atomicCropReset=$nativePreviewTested;horizontalFlip=$true;previewCornerResizeAndCrop=$nativePreviewTested;fitCheckboxClearsManualPosition=$true;fitCheckboxCentersNativeLayout=$nativeDragRoundTrip}
    if($ReportPath){[IO.File]::WriteAllText($ReportPath,($report|ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding($false)))}
    $report|ConvertTo-Json -Depth 5
    Close-PrintPreview;$ui.Form.Dispose();$timer.Dispose();$layoutNumberFont.Dispose();$font.Dispose();$toolTip.Dispose();if($guiIcon){$guiIcon.Dispose()};exit 0
}
try{$timer.Start();[Windows.Forms.Application]::Run($ui.Form)}finally{Stop-VirageSplash $splash;$timer.Dispose();$ui.Form.Dispose();$layoutNumberFont.Dispose();$font.Dispose();$toolTip.Dispose();if($guiIcon){$guiIcon.Dispose()}}
