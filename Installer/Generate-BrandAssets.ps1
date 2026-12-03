# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
param([string]$AssetDirectory=(Join-Path $PSScriptRoot 'Assets'),[switch]$SidebarOnly)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing,System.Windows.Forms
. (Join-Path (Split-Path $PSScriptRoot -Parent) "Gui/Virage.Gui.Theme.ps1")
Initialize-VirageThemeTypes
function Export-Bitmap($Source,$Output,$Width,$Height,$Background,[switch]$WithLight){
    $sourceImage=[Drawing.Image]::FromFile($Source)
    $bitmap=New-Object Drawing.Bitmap($Width,$Height,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $graphics=[Drawing.Graphics]::FromImage($bitmap)
    try{
        $graphics.Clear($Background)
        $graphics.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.DrawImage($sourceImage,0,0,$Width,$Height)
        if($WithLight){
            $signatureWidth=$Width*0.26
            $signatureBounds=[Drawing.RectangleF]::new(
                ($Width*0.823-$signatureWidth/2),($Height*0.447),
                $signatureWidth,($signatureWidth/[VirageRIP.LightSignature]::Aspect))
            [VirageRIP.LightSignature]::Draw($graphics,$signatureBounds,[Drawing.ColorTranslator]::FromHtml('#A9D7F5'))
        }
        $bitmap.Save($Output,[Drawing.Imaging.ImageFormat]::Bmp)
    }finally{$graphics.Dispose();$bitmap.Dispose();$sourceImage.Dispose()}
}
$navy=[Drawing.Color]::FromArgb(3,17,42)
Export-Bitmap (Join-Path $AssetDirectory 'VirageRIP-sidebar-v2.png') (Join-Path $AssetDirectory 'WizardImage-v2.bmp') 328 628 $navy -WithLight
if($SidebarOnly){return}
Export-Bitmap (Join-Path $AssetDirectory 'VirageRIP-icon-v2.png') (Join-Path $AssetDirectory 'WizardSmallImage-v2.bmp') 116 116 ([Drawing.Color]::White)
& (Join-Path $PSScriptRoot 'Generate-Icon.ps1') -InputPath (Join-Path $AssetDirectory 'VirageRIP-icon-v2.png') -OutputPath (Join-Path $PSScriptRoot 'VirageRIP-v2.ico')
