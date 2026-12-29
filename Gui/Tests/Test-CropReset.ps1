# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Checks that resetting the Layout crop preserves the image placement.

.DESCRIPTION
Exercises the crop reset across rotations, mirror settings and scales using
in-memory fixtures. It checks the origin, scale and confirmation request.

.PARAMETER GuiDirectory
Directory containing the GUI scripts. Defaults to the parent of this test directory.

.EXAMPLE
./Gui/Tests/Test-CropReset.ps1
#>

param([string]$GuiDirectory='')
$ErrorActionPreference='Stop'
if(-not $GuiDirectory){$GuiDirectory=Split-Path $PSScriptRoot -Parent}
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
. (Join-Path $GuiDirectory 'Virage.Gui.Preview.ps1')
# Real placement code and controls, without the full application or a printer.

<#
.SYNOPSIS
Assigns a numeric value directly in the crop reset fixture.

.DESCRIPTION
Sets the fixture control directly so assertions can inspect the resulting position.

.PARAMETER Control
Fixture numeric control updated by the preview.

.PARAMETER Value
Value written to the fixture control.

.INPUTS
None.
#>
function Set-LengthMm($Control,[decimal]$Value){$Control.Value=$Value}
<#
.SYNOPSIS
Stubs the numeric field refresh for the crop reset fixture.

.DESCRIPTION
Provides the dependency expected by the preview code without opening a GUI.

.INPUTS
None.
#>
function Update-PreviewNumbers {}
<#
.SYNOPSIS
Counts preview refresh requests from crop reset operations.

.DESCRIPTION
Increments the scenario counter instead of starting the native preview process.

.INPUTS
None.
#>
function Request-PreviewUpdate {$script:queries++}
<#
.SYNOPSIS
Creates a numeric control with extra precision for crop placement assertions.

.DESCRIPTION
Sets decimal precision and range for placement comparisons.

.PARAMETER maximum
Largest value accepted by the fixture control.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.NumericUpDown. Fixture editor with test precision.
#>
function Number($maximum){$n=New-Object Windows.Forms.NumericUpDown;$n.Maximum=$maximum;$n.DecimalPlaces=8;return $n}
$ui=@{Fit=(New-Object Windows.Forms.CheckBox);Position=(New-Object Windows.Forms.CheckBox);Flip=(New-Object Windows.Forms.CheckBox);Rotation=(New-Object Windows.Forms.ComboBox);Dpi=(Number 1000000);LeftMm=(Number 5000);TopMm=(Number 5000);PreviewCanvas=(New-Object Windows.Forms.Panel)}
$ui.Rotation.Items.AddRange([object[]]@('auto','0','90'))
$checks=0
try{
    # Known crop locations within the full image, after mirroring and rotation.
    foreach($case in @(@(0,$false,100,50),@(0,$true,300,50),@(90,$false,150,100),@(90,$true,150,300))){
        foreach($pitch in @(0.15,0.075)){
            $rotation=$case[0];$flip=$case[1]
            $fullWidth=$(if($rotation -eq 90){600}else{1000})*$pitch
            $fullHeight=$(if($rotation -eq 90){1000}else{600})*$pitch
            $pose=[pscustomobject]@{bounds=@(9.0,0.0,500.0,700.0);source_width=600;source_height=400;rotation=$rotation;left_pt=(100+$case[2]*$pitch);top_pt=(100+$case[3]*$pitch);width_pt=($(if($rotation -eq 90){400}else{600})*$pitch);height_pt=($(if($rotation -eq 90){600}else{400})*$pitch)}
            $state=@{Busy=$false;Preview=@{Pending=$false;Sync=$false;Crop=@(100,50,600,400);RenderCrop=@(100,50,600,400);RenderFlip=$flip;Pose=$pose;Meta=[pscustomobject]@{source_width=1000;source_height=600};DesiredPose='reset-test'}}
            $ui.Fit.Checked=$false;$ui.Position.Checked=$true;$ui.Flip.Checked=$flip;$ui.Dpi.Value=[decimal](72/$pitch)
            $script:queries=0
            Reset-PreviewCrop
            $restored=$state.Preview.Pose
            if($ui.Fit.Checked -or @($state.Preview.Crop).Count -or @($state.Preview.RenderCrop).Count){throw 'Reset must clear crop without fitting'}
            if([math]::Abs($restored.width_pt-$fullWidth) -gt 0.00001 -or [math]::Abs($restored.height_pt-$fullHeight) -gt 0.00001){throw 'Reset changed image scale'}
            if([math]::Abs($restored.left_pt-100) -gt 0.00001 -or [math]::Abs($restored.top_pt-100) -gt 0.00001){throw 'Reset did not restore the uncropped image origin'}
            if([math]::Abs([double]$ui.Dpi.Value-72/$pitch) -gt 0.00001 -or $restored.rotation -ne $rotation -or $ui.Flip.Checked -ne $flip){throw 'Reset changed PPI, rotation or mirror'}
            if($script:queries -ne 1){throw 'Reset must request one native confirmation'}
            $checks++
            # A second click has no placement side effects, including Fit state.
            $ui.Fit.Checked=$true;Reset-PreviewCrop
            if(-not $ui.Fit.Checked -or $script:queries -ne 1){throw 'Reset without a crop must be a no-op'}
            $checks++
        }
    }
    # Restoring a large photograph must not silently reduce its pixel pitch.
    $state.Preview.Crop=@(100,50,600,400);$state.Preview.Pose=[pscustomobject]@{bounds=@(9.0,0.0,500.0,700.0);source_width=600;source_height=400;rotation=0;left_pt=69.0;top_pt=30.0;width_pt=360.0;height_pt=240.0}
    $state.Preview.RenderFlip=$false;$ui.Fit.Checked=$false
    Reset-PreviewCrop
    if([math]::Abs($state.Preview.Pose.width_pt-600) -gt 0.00001 -or $ui.Fit.Checked){throw 'Oversize reset silently fitted the photograph'}
    $checks++
    [pscustomobject]@{checks=$checks;rotationCases=2;mirrorCases=2;scales=2;preservesScale=$true;physicalPrintJobs=0}|ConvertTo-Json
}finally{foreach($c in $ui.Values){if($c -is [IDisposable]){$c.Dispose()}}}
