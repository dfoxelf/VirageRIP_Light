# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
# UISettings theme detection and DWM title-bar support follow Microsoft Learn:
# https://learn.microsoft.com/windows/apps/desktop/modernize/ui/apply-windows-themes

<#
.SYNOPSIS
Applies the Windows theme and draws shared GUI controls and icons.

.DESCRIPTION
Start-VirageRIP.ps1 dot-sources this file to detect the system theme,
build the palette and style the main window, splash and controls.
#>

$script:virageThemeSettings=$null
$script:viragePalette=$null
$script:virageThemeRoles=@{}
$script:virageComboStyled=@{}
$script:virageThemeChecked=[datetime]::MinValue
<#
.SYNOPSIS
Reads the current Windows theme, giving high contrast priority.

.DESCRIPTION
Reads Windows high contrast and app theme preferences to choose the GUI palette.

.INPUTS
None.

.OUTPUTS
System.String. Theme ID: light, dark, or contrast.
#>
function Get-VirageSystemTheme {
    if([Windows.Forms.SystemInformation]::HighContrast){return 'contrast'}
    try{
        if(-not $script:virageThemeSettings){
            $type=[Windows.UI.ViewManagement.UISettings,Windows.UI.ViewManagement,ContentType=WindowsRuntime]
            $script:virageThemeSettings=[Activator]::CreateInstance($type)
        }
        $colorType=[Windows.UI.ViewManagement.UIColorType,Windows.UI.ViewManagement,ContentType=WindowsRuntime]
        $foreground=$script:virageThemeSettings.GetColorValue($colorType::Foreground)
        if(5*$foreground.G+2*$foreground.R+$foreground.B -gt 8*128){return 'dark'}
    }catch{}
    return 'light'
}
<#
.SYNOPSIS
Returns the GUI colours for light, dark, or high-contrast mode.

.DESCRIPTION
Creates the palette used by WinForms controls and custom drawing surfaces.

.PARAMETER Mode
Windows GUI palette ID: light, dark, or contrast.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Colour values keyed by semantic role, with the selected mode ID.
#>
function Get-VirageThemePalette([ValidateSet('light','dark','contrast')][string]$Mode){
    if($Mode -eq 'contrast'){
        return @{Mode=$Mode;Background=[Drawing.SystemColors]::Control;Foreground=[Drawing.SystemColors]::ControlText;Field=[Drawing.SystemColors]::Window;FieldText=[Drawing.SystemColors]::WindowText;Button=[Drawing.SystemColors]::Control;Muted=[Drawing.SystemColors]::ControlText;HeadingDetail=[Drawing.Color]::Empty;Success=[Drawing.SystemColors]::ControlText;Error=[Drawing.SystemColors]::ControlText;Warning=[Drawing.SystemColors]::ControlText;Track=[Drawing.SystemColors]::GrayText;Canvas=[Drawing.SystemColors]::ControlDark;Selected=[Drawing.SystemColors]::Highlight;SelectedText=[Drawing.SystemColors]::HighlightText}
    }
    if($Mode -eq 'dark'){
        return @{Mode=$Mode;Background=[Drawing.ColorTranslator]::FromHtml('#202124');Foreground=[Drawing.ColorTranslator]::FromHtml('#ECEEF2');Field=[Drawing.ColorTranslator]::FromHtml('#2B2D31');FieldText=[Drawing.ColorTranslator]::FromHtml('#F0F1F4');Button=[Drawing.ColorTranslator]::FromHtml('#35383D');Muted=[Drawing.ColorTranslator]::FromHtml('#BCC2CD');HeadingDetail=[Drawing.ColorTranslator]::FromHtml('#8CC8FF');Success=[Drawing.ColorTranslator]::FromHtml('#79D6A2');Error=[Drawing.ColorTranslator]::FromHtml('#FF9292');Warning=[Drawing.ColorTranslator]::FromHtml('#FFB257');Track=[Drawing.ColorTranslator]::FromHtml('#454A53');Canvas=[Drawing.ColorTranslator]::FromHtml('#333840');Selected=[Drawing.ColorTranslator]::FromHtml('#3C4149');SelectedText=[Drawing.ColorTranslator]::FromHtml('#FFFFFF')}
    }
    return @{Mode=$Mode;Background=[Drawing.SystemColors]::Control;Foreground=[Drawing.SystemColors]::ControlText;Field=[Drawing.SystemColors]::Window;FieldText=[Drawing.SystemColors]::WindowText;Button=[Drawing.SystemColors]::Control;Muted=[Drawing.Color]::DimGray;HeadingDetail=[Drawing.ColorTranslator]::FromHtml('#005A9C');Success=[Drawing.Color]::SeaGreen;Error=[Drawing.Color]::Firebrick;Warning=[Drawing.Color]::DarkOrange;Track=[Drawing.ColorTranslator]::FromHtml('#EBEEF3');Canvas=[Drawing.Color]::FromArgb(222,227,233);Selected=[Drawing.SystemColors]::Window;SelectedText=[Drawing.SystemColors]::WindowText}
}
<#
.SYNOPSIS
Returns a colour for the requested role in the active palette.

.DESCRIPTION
Looks up an individual role so drawing code uses the same colours as the main window.

.PARAMETER Role
Semantic colour key in the active palette.

.INPUTS
None.

.OUTPUTS
System.Drawing.Color. Colour associated with the requested role.
#>
function Get-VirageThemeColor([string]$Role){
    if(-not $script:viragePalette){$script:viragePalette=Get-VirageThemePalette (Get-VirageSystemTheme)}
    return $script:viragePalette[$Role]
}
<#
.SYNOPSIS
Loads the custom WinForms controls and Windows theme interop types once.

.DESCRIPTION
Compiles the inline C# if its types are not already loaded in the current PowerShell process.

.INPUTS
None.
#>
function Initialize-VirageThemeTypes {
    if('VirageRIP.ThemedTabs' -as [type]){return}
    Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;
namespace VirageRIP {
    /// <summary>Displays the preview sample for the active job mode.</summary>
    public sealed class JobModeSample : Control {
        private int mode;
        /// <summary>Enables custom painting for the job mode indicator.</summary>
        public JobModeSample() {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                ControlStyles.OptimizedDoubleBuffer, true);
            AccessibleRole = AccessibleRole.Graphic;
        }

        public int Mode {
            get { return mode; }
            set {
                if (mode == value) return;
                mode = value;
                Invalidate();
            }
        }

        /// <summary>Draws the sample for the current job mode.</summary>
        protected override void OnPaint(PaintEventArgs e) {
            base.OnPaint(e);
            var graphics = e.Graphics;
            graphics.ScaleTransform(Width / 96f, Height / 58f);
            graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            using (var background = new SolidBrush(Color.FromArgb(245, 246, 248)))
            using (var outline = new Pen(ForeColor, 0.9f))
            using (var fill = new SolidBrush(Color.Gray)) {
                graphics.FillRectangle(background, 1, 1, 94, 56);
                graphics.DrawRectangle(outline, 1, 1, 94, 56);
                if (mode == 0) {
                    fill.Color = Color.FromArgb(207, 212, 219);
                    graphics.FillRectangle(fill, 6, 6, 84, 46);
                    fill.Color = Color.WhiteSmoke;
                    graphics.FillEllipse(fill, 64, 10, 12, 12);
                    fill.Color = Color.FromArgb(123, 132, 144);
                    graphics.FillPolygon(fill, new Point[] { new Point(6, 48), new Point(32, 19), new Point(55, 43), new Point(71, 27), new Point(90, 45), new Point(90, 52), new Point(6, 52) });
                    fill.Color = Color.FromArgb(61, 70, 81);
                    graphics.FillPolygon(fill, new Point[] { new Point(6, 48), new Point(20, 36), new Point(37, 46), new Point(53, 38), new Point(69, 45), new Point(90, 39), new Point(90, 52), new Point(6, 52) });
                    return;
                }
                graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.None;
                if (mode == 1) {
                    for (int col = 0; col < 7; col++) {
                        int strength = col + 1;
                        fill.Color = Color.FromArgb(255 - 223 * strength / 7,
                            255 - 213 * strength / 7, 255 - 201 * strength / 7);
                        graphics.FillRectangle(fill, 8 + col * 12, 22, 10, 14);
                    }
                } else {
                    // The RGB ink separation TIFF uses cyan for the paper and
                    // keeps the red selector fixed while green records coverage.
                    fill.Color = Color.FromArgb(127, 255, 255);
                    graphics.FillRectangle(fill, 2, 2, 93, 55);
                    fill.Color = Color.FromArgb(127, 78, 218);
                    graphics.FillRectangle(fill, 6, 5, 28, 1);
                    graphics.FillRectangle(fill, 6, 8, 18, 1);
                    const int channelCount = 6;
                    const int toneSteps = 7;
                    for (int channel = 0; channel < channelCount; channel++) {
                        int red = 255 - (128 >> channel);
                        int y = 12 + channel * 7;
                        for (int tone = 0; tone < toneSteps; tone++) {
                            int green = 255 - 255 * tone / (toneSteps - 1);
                            fill.Color = Color.FromArgb(red, green, 255);
                            graphics.FillRectangle(fill, 7 + tone * 12, y, 11, 5);
                        }
                    }
                }
            }
        }
    }

    /// <summary>Keeps the profile path editor and its action buttons aligned in a single field.</summary>
    public sealed class ProfilePathField : Panel {
        public readonly TextBox PathBox;
        public readonly Button ClearButton;

        /// <summary>Creates the profile field and its child controls.</summary>
        public ProfilePathField() {
            BorderStyle = BorderStyle.FixedSingle;
            Anchor = AnchorStyles.Left | AnchorStyles.Right;
            Margin = new Padding(3);
            TabStop = false;
            PathBox = new TextBox { BorderStyle = BorderStyle.None, TabIndex = 0 };
            ClearButton = new Button { Text = "\u00d7", FlatStyle = FlatStyle.Flat,
                UseVisualStyleBackColor = false, TabIndex = 1 };
            ClearButton.FlatAppearance.BorderSize = 0;
            ClearButton.Click += delegate { PathBox.Clear(); };
            Controls.Add(PathBox);
            Controls.Add(ClearButton);
            FitHeight();
        }

        /// <summary>Refreshes the field height after a font change.</summary>
        protected override void OnFontChanged(EventArgs e) {
            base.OnFontChanged(e);
            FitHeight();
        }

        /// <summary>Matches the field height to the editor's preferred height.</summary>
        private void FitHeight() {
            using (var probe = new TextBox { Font = Font }) Height = probe.PreferredHeight;
        }

        /// <summary>Returns the field size needed by its editor and buttons.</summary>
        public override Size GetPreferredSize(Size proposedSize) {
            return new Size(80, Height);
        }

        /// <summary>Positions the path editor beside its action buttons.</summary>
        protected override void OnLayout(LayoutEventArgs e) {
            base.OnLayout(e);
            if (PathBox == null || ClearButton == null) return;
            int width = ClientSize.Width, height = ClientSize.Height;
            int clearWidth = Math.Min(width, height);
            int inset = Math.Max(4, Font.Height / 3);
            ClearButton.SetBounds(width - clearWidth, 0, clearWidth, height);
            PathBox.SetBounds(inset, Math.Max(0, (height - PathBox.PreferredHeight) / 2),
                Math.Max(0, width - clearWidth - inset - 2), PathBox.PreferredHeight);
        }
    }

    /// <summary>Provides the focusable surface that receives layout preview input.</summary>
    public sealed class PreviewPanel : Panel {
        /// <summary>Configures the drawing surface for keyboard focus and buffered painting.</summary>
        public PreviewPanel() {
            SetStyle(ControlStyles.Selectable | ControlStyles.UserPaint |
                ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            TabStop = true;
        }

        /// <summary>Keeps preview navigation keys available to the drawing surface.</summary>
        protected override bool IsInputKey(Keys keyData) {
            switch (keyData & Keys.KeyCode) {
                case Keys.Left:
                case Keys.Right:
                case Keys.Up:
                case Keys.Down:
                    return true;
                default:
                    return base.IsInputKey(keyData);
            }
        }
    }

    /// <summary>Draws the clipping warning or two stable, buffered pointer coordinates.</summary>
    public sealed class PreviewStatusLabel : Label {
        private string coordinateText, topLabel, leftLabel, topValue, leftValue, unit;
        private const TextFormatFlags AxisFlags = TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix |
            TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine;

        /// <summary>Buffers status painting so faster pointer updates do not erase the previous frame.</summary>
        public PreviewStatusLabel() {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                ControlStyles.OptimizedDoubleBuffer, true);
        }

        /// <summary>Updates the readout only when the rounded values have changed.</summary>
        public void SetCoordinates(string top, string y, string left, string x, string units) {
            string value = top + " = " + y + "  ·  " + left + " = " + x + " " + units;
            if (Text == value) return;
            topLabel = top; topValue = y;
            leftLabel = left; leftValue = x;
            unit = units;
            coordinateText = value;
            AutoEllipsis = false;
            Text = value;
        }

        /// <summary>Keeps each axis aligned and uses two lines when the toolbar leaves little space.</summary>
        protected override void OnPaint(PaintEventArgs e) {
            if (coordinateText == null || Text != coordinateText) {
                base.OnPaint(e);
                return;
            }
            var graphics = e.Graphics;
            int topWidth = Measure(graphics, topLabel + "  -0000.00");
            int leftWidth = Measure(graphics, leftLabel + "  -0000.00 " + unit);
            int gap = 12;
            int right = ClientSize.Width;
            if (right >= topWidth + leftWidth + gap) {
                DrawAxis(graphics, new Rectangle(right - topWidth - leftWidth - gap, 0,
                    topWidth, ClientSize.Height), topLabel, topValue);
                DrawAxis(graphics, new Rectangle(right - leftWidth, 0,
                    leftWidth, ClientSize.Height), leftLabel, leftValue + " " + unit);
            } else {
                int lineHeight = ClientSize.Height / 2;
                int width = Math.Min(right, Math.Max(topWidth, leftWidth));
                DrawAxis(graphics, new Rectangle(right - width, 0, width, lineHeight), topLabel, topValue);
                DrawAxis(graphics, new Rectangle(right - width, lineHeight, width, ClientSize.Height - lineHeight),
                    leftLabel, leftValue + " " + unit);
            }
        }

        private int Measure(Graphics graphics, string text) {
            return TextRenderer.MeasureText(graphics, text, Font, System.Drawing.Size.Empty, AxisFlags).Width;
        }

        private void DrawAxis(Graphics graphics, Rectangle bounds, string caption, string value) {
            int valueWidth = Measure(graphics, value);
            int captionWidth = Math.Max(0, bounds.Width - valueWidth - 4);
            var captionBounds = new Rectangle(bounds.Left, bounds.Top, captionWidth, bounds.Height);
            TextRenderer.DrawText(graphics, caption, Font, captionBounds, ForeColor, AxisFlags | TextFormatFlags.EndEllipsis);
            TextRenderer.DrawText(graphics, value, Font, bounds, ForeColor, AxisFlags | TextFormatFlags.Right);
        }
    }

    /// <summary>Exposes the Windows calls needed for window activation and theming.</summary>
    public static class ThemeNative {
        /// <summary>Requests foreground activation for an existing window.</summary>
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool SetForegroundWindow(IntPtr hwnd);
        /// <summary>Applies a Windows show command to an existing window.</summary>
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool ShowWindow(IntPtr hwnd, int command);
        /// <summary>Sets an attribute on the window through the Desktop Window Manager.</summary>
        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
    }
    /// <summary>Renders the Light edition signature at the requested size.</summary>
    public static class LightSignature {
        public const float Aspect = 100f / 46f;
        /// <summary>Draws the signature strokes in the supplied drawing bounds.</summary>
        public static void Draw(Graphics graphics, RectangleF area, Color color) {
            var state=graphics.Save();
            try {
                graphics.TranslateTransform(area.X+area.Width/2,area.Y+area.Height/2);
                graphics.RotateTransform(-7);
                graphics.TranslateTransform(-area.Width/2,-area.Height/2);
                graphics.ScaleTransform(area.Width/100f,area.Height/46f);
                graphics.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                Stroke(graphics, color, 2.55f, new float[] {
                    3f, 28f,
                    12f, 26f, 22f, 17f, 25f, 8f,
                    29f, -2f, 18f, 3f, 13f, 16f,
                    9f, 24f, 7f, 30f, 4f, 32f,
                    11f, 28f, 17f, 35f, 25f, 30f,
                    28f, 28f, 31f, 25f, 33f, 22f,
                });
                Stroke(graphics, color, 2.35f, new float[] {
                    34f, 20f,
                    31f, 24f, 29f, 30f, 33f, 30f,
                    36f, 30f, 39f, 26f, 41f, 23f,
                    43f, 19f, 49f, 16f, 52f, 19f,
                    53f, 20f, 52f, 22f, 50f, 24f,
                    47f, 28f, 42f, 29f, 41f, 26f,
                    40f, 24f, 42f, 20f, 45f, 19f,
                });
                Stroke(graphics, color, 2.45f, new float[] {
                    53f, 17f,
                    50f, 24f, 47f, 37f, 41f, 41f,
                    37f, 44f, 32f, 41f, 35f, 37f,
                    38f, 32f, 47f, 30f, 54f, 24f,
                    60f, 19f, 66f, 8f, 66f, 5f,
                    64f, 2f, 58f, 12f, 56f, 17f,
                    54f, 22f, 53f, 25f, 52f, 28f,
                    58f, 21f, 65f, 16f, 67f, 19f,
                    68f, 21f, 64f, 26f, 67f, 26f,
                    70f, 26f, 74f, 22f, 77f, 18f,
                });
                Stroke(graphics, color, 2.4f, new float[] {
                    81f, 9f,
                    78f, 13f, 73f, 23f, 76f, 25f,
                    79f, 27f, 84f, 24f, 88f, 21f,
                });
                Stroke(graphics, color, 1.55f, new float[] {
                    88f, 21f,
                    92f, 19f, 95f, 16f, 97f, 14f,
                });
                Stroke(graphics, color, 1.8f, new float[] {
                    71f, 17f,
                    77f, 16f, 84f, 15f, 88f, 13f,
                });
                Stroke(graphics, color, 2.5f, new float[] {
                    36f, 15f,
                    36.3f, 14.7f, 36.6f, 14.4f, 36.9f, 14.1f,
                });
            } finally { graphics.Restore(state); }
        }
        /// <summary>Draws one path of the signature using the supplied colour and weight.</summary>
        private static void Stroke(Graphics graphics, Color color, float weight, float[] points) {
            using(var pen=new Pen(color,weight)) {
                pen.StartCap=pen.EndCap=System.Drawing.Drawing2D.LineCap.Round;
                pen.LineJoin=System.Drawing.Drawing2D.LineJoin.Round;
                var curve=new PointF[points.Length/2];
                for(int i=0;i<curve.Length;i++) curve[i]=new PointF(points[i*2],points[i*2+1]);
                graphics.DrawBeziers(pen,curve);
            }
        }
    }

    /// <summary>Displays the VirageRIP name and Light edition signature as a scalable control.</summary>
    public sealed class Wordmark : Control {
        public Color LeftColor { get; set; }
        public Color RightColor { get; set; }
        public Color LightColor { get; set; }
        private const string NameText = "VirageRIP";
        private const string EditionText = "Light";
        /// <summary>Configures the control used to paint the wordmark.</summary>
        public Wordmark() {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.SupportsTransparentBackColor,true);
            AutoSize=true; TabStop=false; Text=NameText + " " + EditionText; AccessibleName=Text; AccessibleRole=AccessibleRole.StaticText;
            LeftColor=Color.FromArgb(6,23,56); RightColor=Color.FromArgb(255,128,0); LightColor=Color.FromArgb(39,107,155);
        }
        /// <summary>Computes where the Light signature fits beside the measured name.</summary>
        private static RectangleF GetEditionBounds(SizeF name) {
            float width=name.Height*1.52f;
            return new RectangleF(name.Width-name.Height*0.19f,name.Height*0.60f,width,width/LightSignature.Aspect);
        }

        /// <summary>Measures the name and signature for layout.</summary>
        public override Size GetPreferredSize(Size proposedSize) {
            using(var g=CreateGraphics())
            using(var f=(StringFormat)StringFormat.GenericTypographic.Clone()) {
                SizeF name=g.MeasureString(NameText,Font,PointF.Empty,f);
                RectangleF edition=GetEditionBounds(name);
                float rotationPadding=edition.Width*0.062f;
                return new Size((int)Math.Ceiling(edition.Right+rotationPadding)+2,
                    (int)Math.Ceiling(Math.Max(name.Height,edition.Bottom+rotationPadding))+2);
            }
        }

        /// <summary>Updates the wordmark layout when its font changes.</summary>
        protected override void OnFontChanged(EventArgs e) {
            base.OnFontChanged(e);
            if(AutoSize) Size=GetPreferredSize(Size.Empty);
            Invalidate();
        }

        /// <summary>Draws the name and edition signature.</summary>
        protected override void OnPaint(PaintEventArgs e) {
            base.OnPaint(e);
            e.Graphics.TextRenderingHint=System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            using(var f=(StringFormat)StringFormat.GenericTypographic.Clone())
            using(var primary=new SolidBrush(LeftColor))
            using(var rip=new SolidBrush(RightColor)) {
                var origin=PointF.Empty;
                SizeF name=e.Graphics.MeasureString(NameText,Font,origin,f);
                e.Graphics.DrawString(NameText,Font,primary,origin,f);
                f.SetMeasurableCharacterRanges(new [] { new CharacterRange(6,3) });
                Region[] ranges=e.Graphics.MeasureCharacterRanges(NameText,Font,new RectangleF(0,0,Width,Height),f);
                var state=e.Graphics.Save();
                try {
                    e.Graphics.SetClip(ranges[0],System.Drawing.Drawing2D.CombineMode.Intersect);
                    e.Graphics.DrawString(NameText,Font,rip,origin,f);
                } finally {
                    e.Graphics.Restore(state);
                    ranges[0].Dispose();
                }
                LightSignature.Draw(e.Graphics,GetEditionBounds(name),LightColor);
            }
        }
    }

    public enum PreviewGlyph { None, Vertical, Horizontal, Center, Fit, Flip, RotatePhoto, ResetCrop, NetworkSearch, Fill, FillPage, Negative, AlignTopLeft, Panorama }

    /// <summary>Contains the drawing routines for the layout preview toolbar glyphs.</summary>
    internal static class PreviewIcons {
        /// <summary>Draws the selected toolbar glyph inside the button bounds.</summary>
        public static void Draw(Graphics graphics, Rectangle bounds, PreviewGlyph glyph, Color color) {
            var state = graphics.Save();
            try {
                float size = Math.Min(bounds.Width, bounds.Height) * 0.62f;
                graphics.TranslateTransform(bounds.Left + (bounds.Width-size)/2, bounds.Top + (bounds.Height-size)/2);
                graphics.ScaleTransform(size/20f, size/20f);
                graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                using (var pen = new Pen(color, 1.55f)) {
                    pen.StartCap = pen.EndCap = System.Drawing.Drawing2D.LineCap.Round;
                    pen.LineJoin = System.Drawing.Drawing2D.LineJoin.Round;
                    switch (glyph) {
                        case PreviewGlyph.Vertical:
                            graphics.DrawRectangle(pen, 6, 5, 8, 10);
                            graphics.DrawLine(pen, 10, 1, 10, 5);
                            graphics.DrawLine(pen, 10, 15, 10, 19);
                            break;
                        case PreviewGlyph.Horizontal:
                            graphics.DrawRectangle(pen, 5, 6, 10, 8);
                            graphics.DrawLine(pen, 1, 10, 5, 10);
                            graphics.DrawLine(pen, 15, 10, 19, 10);
                            break;
                        case PreviewGlyph.AlignTopLeft:
                            graphics.DrawLines(pen, new Point[] { new Point(2, 18), new Point(2, 2), new Point(18, 2) });
                            graphics.DrawRectangle(pen, 6, 6, 9, 8);
                            break;
                        case PreviewGlyph.Center:
                            graphics.DrawRectangle(pen, 2, 2, 16, 16);
                            graphics.DrawEllipse(pen, 7, 7, 6, 6);
                            graphics.DrawLine(pen, 10, 4, 10, 7);
                            graphics.DrawLine(pen, 10, 13, 10, 16);
                            graphics.DrawLine(pen, 4, 10, 7, 10);
                            graphics.DrawLine(pen, 13, 10, 16, 10);
                            break;
                        case PreviewGlyph.Fit:
                            graphics.DrawRectangle(pen, 5, 6, 10, 8);
                            graphics.DrawLines(pen, new Point[] { new Point(2, 6), new Point(2, 2), new Point(6, 2) });
                            graphics.DrawLines(pen, new Point[] { new Point(14, 2), new Point(18, 2), new Point(18, 6) });
                            graphics.DrawLines(pen, new Point[] { new Point(2, 14), new Point(2, 18), new Point(6, 18) });
                            graphics.DrawLines(pen, new Point[] { new Point(14, 18), new Point(18, 18), new Point(18, 14) });
                            break;
                        case PreviewGlyph.Fill:
                            graphics.DrawLines(pen, new Point[] { new Point(5, 1), new Point(5, 15), new Point(19, 15) });
                            graphics.DrawLines(pen, new Point[] { new Point(1, 5), new Point(15, 5), new Point(15, 19) });
                            using (var photo = new SolidBrush(color)) {
                                graphics.FillEllipse(photo, 7, 7, 2.4f, 2.4f);
                                graphics.FillPolygon(photo, new PointF[] {
                                    new PointF(5.5f, 15), new PointF(8.7f, 10.8f), new PointF(10.3f, 12.6f),
                                    new PointF(12.5f, 9.8f), new PointF(14.5f, 12.1f), new PointF(14.5f, 15)
                                });
                            }
                            break;
                        case PreviewGlyph.FillPage:
                            using (var photo = new SolidBrush(color)) {
                                graphics.FillEllipse(photo, 5.5f, 4.5f, 2.6f, 2.6f);
                                graphics.FillPolygon(photo, new PointF[] {
                                    new PointF(3, 14), new PointF(7, 9.5f), new PointF(10, 12.5f),
                                    new PointF(13.5f, 8.5f), new PointF(17, 12), new PointF(17, 19), new PointF(3, 19)
                                });
                            }
                            graphics.DrawLines(pen, new Point[] { new Point(3, 1), new Point(12, 1), new Point(17, 6),
                                new Point(17, 19), new Point(3, 19), new Point(3, 1) });
                            graphics.DrawLines(pen, new Point[] { new Point(12, 1), new Point(12, 6), new Point(17, 6) });
                            break;
                        case PreviewGlyph.Panorama:
                            graphics.DrawRectangle(pen, 2, 6, 16, 8);
                            graphics.DrawLines(pen, new PointF[] { new PointF(3, 12.5f),
                                new PointF(7, 9.5f), new PointF(10, 12), new PointF(13.5f, 9),
                                new PointF(17, 12.5f) });
                            graphics.DrawLine(pen, 2, 17.5f, 18, 17.5f);
                            graphics.DrawLine(pen, 2, 16, 2, 19);
                            graphics.DrawLine(pen, 18, 16, 18, 19);
                            break;
                        case PreviewGlyph.Flip:
                            graphics.DrawPolygon(pen, new Point[] { new Point(2, 15), new Point(7, 6), new Point(7, 15) });
                            graphics.DrawPolygon(pen, new Point[] { new Point(18, 15), new Point(13, 6), new Point(13, 15) });
                            for (int y = 2; y <= 17; y += 5) graphics.DrawLine(pen, 10, y, 10, y+1);
                            break;
                        case PreviewGlyph.Negative:
                            using (var fill = new SolidBrush(color)) {
                                graphics.FillRectangle(fill, 10, 4, 7, 12);
                                graphics.DrawRectangle(pen, 3, 4, 14, 12);
                                graphics.FillEllipse(fill, 6, 8, 3, 4);
                            }
                            break;
                        case PreviewGlyph.RotatePhoto:
                            graphics.DrawArc(pen, 2, 2, 16, 16, 52, -166);
                            graphics.DrawLines(pen, new PointF[] { new PointF(10.3f, 1.4f),
                                new PointF(6.7f, 2.7f), new PointF(8.7f, 6.1f) });
                            using (var markFont = new Font("Segoe UI", 9.5f, FontStyle.Bold, GraphicsUnit.Pixel))
                            using (var markBrush = new SolidBrush(color))
                            using (var markFormat = new StringFormat {
                                Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center
                            }) {
                                graphics.DrawString("90\u00b0", markFont, markBrush,
                                    new PointF(9.0f, 13.1f), markFormat);
                            }
                            break;
                        case PreviewGlyph.ResetCrop:
                            graphics.DrawLines(pen, new Point[] { new Point(4, 1), new Point(4, 14), new Point(10, 14) });
                            graphics.DrawLines(pen, new Point[] { new Point(1, 4), new Point(14, 4), new Point(14, 10) });
                            graphics.DrawLine(pen, 13, 13, 19, 19);
                            graphics.DrawLine(pen, 19, 13, 13, 19);
                            break;
                    }
                }
            } finally { graphics.Restore(state); }
        }
    }

    /// <summary>Draws a checkable toolbar button with a preview glyph.</summary>
    public sealed class PreviewToggleButton : CheckBox {
        public PreviewGlyph Glyph { get; set; }
        public Color CheckedGlyphColor { get; set; }
        /// <summary>Paints the toggle's current state and its glyph.</summary>
        protected override void OnPaint(PaintEventArgs e) {
            base.OnPaint(e);
            Color color = !Enabled ? SystemColors.GrayText : Checked ? CheckedGlyphColor : ForeColor;
            PreviewIcons.Draw(e.Graphics, ClientRectangle, Glyph, color);
        }
    }

    /// <summary>Paints a command button using the active GUI palette.</summary>
    public sealed class ThemedButton : Button {
        public bool DarkPalette { get; set; }
        public Color DisabledTextColor { get; set; }
        public PreviewGlyph Glyph { get; set; }
        /// <summary>Draws the button with the colours for its current visual state.</summary>
        protected override void OnPaint(PaintEventArgs e) {
            if(Enabled || !DarkPalette) {
                base.OnPaint(e);
            } else {
                e.Graphics.Clear(BackColor);
                Rectangle r=ClientRectangle; r.Width--; r.Height--;
                using(var p=new Pen(DisabledTextColor)) e.Graphics.DrawRectangle(p,r);
                r.X += Padding.Left; r.Width -= Padding.Horizontal;
                TextRenderer.DrawText(e.Graphics,Text,Font,r,DisabledTextColor,TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
            }
            if (Glyph != PreviewGlyph.None) {
                Color color = Enabled ? ForeColor : DarkPalette ? DisabledTextColor : SystemColors.GrayText;
                if (Glyph == PreviewGlyph.NetworkSearch) {
                    var bounds = new Rectangle(5, 0, Padding.Left, ClientSize.Height);
                    using (var iconFont = new Font("Segoe MDL2 Assets", Font.Size + 1f))
                        TextRenderer.DrawText(e.Graphics, "\uEDA5", iconFont, bounds, color,
                            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
                } else {
                    PreviewIcons.Draw(e.Graphics, ClientRectangle, Glyph, color);
                }
            }
        }
    }
    /// <summary>Keeps group captions readable when their controls are locked in the dark theme.</summary>
    public sealed class ThemedGroupBox : GroupBox {
        private bool dark;
        private Color disabledCaption, frameBorder, detailColor;
        private string captionPrefix, captionDetail;

        /// <summary>Updates the colors used by custom group headings.</summary>
        public void SetHeadingPalette(bool darkMode, Color muted, Color border, Color detail) {
            dark = darkMode;
            disabledCaption = muted;
            frameBorder = border;
            detailColor = detail;
            Invalidate();
        }

        /// <summary>Sets the complete heading and identifies the detail to draw in blue.</summary>
        public void SetHeading(string prefix, string detail) {
            if (captionPrefix == prefix && captionDetail == detail) return;
            captionPrefix = prefix;
            captionDetail = detail;
            Text = (prefix + detail).Replace("&", "&&");
            Invalidate();
        }

        /// <summary>Paints two-color headings and keeps disabled dark headings readable.</summary>
        protected override void OnPaint(PaintEventArgs e) {
            bool customHeading = !detailColor.IsEmpty && !String.IsNullOrEmpty(captionDetail);
            if (!customHeading && (Enabled || !dark)) {
                base.OnPaint(e);
                return;
            }

            Rectangle bounds = ClientRectangle;
            int top = String.IsNullOrEmpty(Text) ? 0 : Font.Height / 2;
            if (bounds.Width < 2 || bounds.Height <= top + 1) return;
            if (Enabled || !dark) {
                // A native caption can wrap before custom text is painted. Draw only the frame.
                GroupBoxRenderer.DrawGroupBox(e.Graphics,
                    new Rectangle(0, top, bounds.Width, bounds.Height - top),
                    Enabled ? System.Windows.Forms.VisualStyles.GroupBoxState.Normal
                            : System.Windows.Forms.VisualStyles.GroupBoxState.Disabled);
            } else {
                using (var pen = new Pen(frameBorder))
                    e.Graphics.DrawRectangle(pen, 0, top, bounds.Width - 1, bounds.Height - top - 1);
            }
            if (String.IsNullOrEmpty(Text) || bounds.Width <= 16) return;
            TextFormatFlags flags = TextFormatFlags.NoPadding | TextFormatFlags.SingleLine |
                TextFormatFlags.VerticalCenter;
            Size unconstrained = new Size(Int32.MaxValue, Int32.MaxValue);
            int width = bounds.Width - 16;
            int prefixWidth = 0;
            int detailWidth = 0;
            string caption = customHeading ? captionPrefix + captionDetail : Text;
            if (customHeading) flags |= TextFormatFlags.NoPrefix;
            bool accent = Enabled && customHeading;
            if (accent) {
                prefixWidth = TextRenderer.MeasureText(e.Graphics, captionPrefix, Font, unconstrained, flags).Width;
                detailWidth = TextRenderer.MeasureText(e.Graphics, captionDetail, Font, unconstrained, flags).Width;
                width = Math.Min(width, prefixWidth + detailWidth);
            } else {
                width = Math.Min(width, TextRenderer.MeasureText(e.Graphics, caption, Font, unconstrained, flags).Width);
            }
            using (var fill = new SolidBrush(BackColor))
                e.Graphics.FillRectangle(fill, 6, 0, width + 4, Font.Height + 1);
            if (!accent) {
                TextRenderer.DrawText(e.Graphics, caption, Font, new Rectangle(8, 0, width, Font.Height),
                    dark ? disabledCaption : SystemColors.GrayText, flags | TextFormatFlags.EndEllipsis);
                return;
            }
            TextRenderer.DrawText(e.Graphics, captionPrefix, Font,
                new Rectangle(8, 0, Math.Min(prefixWidth, width), Font.Height), ForeColor,
                prefixWidth <= width ? flags : flags | TextFormatFlags.EndEllipsis);
            if (prefixWidth < width) {
                int remaining = width - prefixWidth;
                TextRenderer.DrawText(e.Graphics, captionDetail, Font,
                    new Rectangle(8 + prefixWidth, 0, remaining, Font.Height), detailColor,
                    detailWidth <= remaining ? flags : flags | TextFormatFlags.EndEllipsis);
            }
        }
    }

    // Native tab selection, keyboard navigation and page layout are retained.
    /// <summary>Draws the tab strip and manages layout during page switches.</summary>
    public sealed class ThemedTabs : TabControl {
        private bool custom;
        private Color surface, text, selected;
        /// <summary>Updates the colours used to paint the tab strip and active tab.</summary>
        public void SetPalette(bool dark, Color background, Color foreground, Color active) {
            custom=dark; surface=background; text=foreground; selected=active;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, dark);
            Invalidate();
        }
        /// <summary>Refreshes the tab selection while coordinating child layout.</summary>
        protected override void OnSelectedIndexChanged(EventArgs e) {
            var held = new System.Collections.Generic.List<Control>();
            // Showing a page changes many descendant visibility flags at once.
            // Apply the resulting layouts after both pages have settled.
            try {
                TabPage selectedPage = SelectedTab;
                foreach (TabPage page in TabPages) {
                    if (page.Visible || page == selectedPage) SuspendPageLayouts(page, held);
                }
                base.OnSelectedIndexChanged(e);
            } finally {
                for (int i = held.Count - 1; i >= 0; i--)
                    held[i].ResumeLayout(true);
            }
            if (custom) Invalidate();
        }

        /// <summary>Pauses layout for descendants and records the controls that must resume it.</summary>
        private static void SuspendPageLayouts(Control control, System.Collections.Generic.List<Control> held) {
            if (!control.HasChildren) return;
            control.SuspendLayout();
            held.Add(control);
            foreach (Control child in control.Controls) SuspendPageLayouts(child, held);
        }
        /// <summary>Paints the themed tab strip and its selected state.</summary>
        protected override void OnPaint(PaintEventArgs e) {
            if(!custom) { base.OnPaint(e); return; }
            e.Graphics.Clear(surface);
            for(int i=0;i<TabCount;i++) {
                Rectangle r=GetTabRect(i);
                using(var b=new SolidBrush(i==SelectedIndex ? selected : surface)) e.Graphics.FillRectangle(b,r);
                TextRenderer.DrawText(e.Graphics,TabPages[i].Text,Font,r,text,TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
                if(i==SelectedIndex) {
                    using(var b=new SolidBrush(Color.FromArgb(255,122,0))) e.Graphics.FillRectangle(b,r.X,r.Bottom-2,r.Width,2);
                    if(Focused) ControlPaint.DrawFocusRectangle(e.Graphics,Rectangle.Inflate(r,-4,-4),text,selected);
                }
            }
        }
    }
}
'@
}
<#
.SYNOPSIS
Applies the active theme to the print summary's captions and values.

.DESCRIPTION
Uses the journal's accent for resolution and standard text in high contrast.

.INPUTS
None.
#>
function Update-PrintSummaryTheme {
    if(-not $ui.PrintSummaryRows){return}
    $palette=$script:viragePalette
    $colors=Get-DiagnosticColors
    foreach($key in $ui.PrintSummaryRows.Keys){
        $row=$ui.PrintSummaryRows[$key]
        $row.Caption.ForeColor=$palette.Muted
        $row.Value.ForeColor=if($key -eq 'Resolution'){$colors.Key}else{$palette.Foreground}
    }
}
<#
.SYNOPSIS
Applies the theme's warning colour to negative preview coordinates.

.DESCRIPTION
Checks the displayed numeric text so a partially edited coordinate is coloured immediately.
High contrast keeps its standard text colour.

.PARAMETER Control
Preview coordinate editor whose foreground colour is updated.

.INPUTS
None.
#>
function Update-PreviewCoordinateColor([Windows.Forms.NumericUpDown]$Control){
    [decimal]$value=0
    $role='FieldText'
    if($script:viragePalette.Mode -ne 'contrast' -and [decimal]::TryParse($Control.Text,[ref]$value) -and $value -lt 0){
        $role='Error'
    }
    $Control.ForeColor=Get-VirageThemeColor $role
}
<#
.SYNOPSIS
Applies a palette to the window and refreshes custom drawing surfaces.

.DESCRIPTION
Updates existing controls, rebuilds theme-sensitive styles, and repaints affected surfaces.

.PARAMETER Mode
Windows GUI palette ID: light, dark, or contrast.

.INPUTS
None.
#>
function Apply-VirageTheme([ValidateSet('light','dark','contrast')][string]$Mode){
    $previous=$script:viragePalette
    $palette=Get-VirageThemePalette $Mode
    if(-not $previous){$previous=Get-VirageThemePalette 'light'}
    $base=Get-VirageThemePalette 'light'
    $script:viragePalette=$palette
    <#
    .SYNOPSIS
    Applies theme colours to one control and recursively updates its children.

    .DESCRIPTION
    Walks children after updating the parent and applies special handling for themed controls.

    .PARAMETER control
    Root control of the subtree to recolour.

    .INPUTS
    None.
    #>
    function Paint-Control($control){
        if($control -is [Windows.Forms.RichTextBox]){
            $control.BackColor=$palette.Field
            return
        }
        if($control.Name -in @('InkLevelFill','PrnInkSwatch') -and $control.Tag -is [Drawing.Color]){
            $control.BackColor=$(if($Mode -eq 'contrast'){$palette.Selected}else{$control.Tag})
            return
        }
        $color=$control.ForeColor.ToArgb();$text=$palette.Foreground
        $semantic=$null
        if($previous.Mode -eq 'contrast'){$semantic=$script:virageThemeRoles[$control]}
        else{
            foreach($role in @('Muted','Success','Error','Warning')){
                if($color -eq $previous[$role].ToArgb() -or $color -eq $base[$role].ToArgb()){$semantic=$role;break}
            }
        }
        if($semantic){$text=$palette[$semantic];$script:virageThemeRoles[$control]=$semantic}
        $control.BackColor=$palette.Background;$control.ForeColor=$text
        if($control -is [VirageRIP.ThemedGroupBox]){
            $border=if($Mode -eq 'dark'){$palette.Track}else{[Drawing.SystemColors]::ControlDark}
            $control.SetHeadingPalette(($Mode -eq 'dark'),$palette.Muted,$border,$palette.HeadingDetail)
        }
        if($control -is [Windows.Forms.TextBoxBase] -or $control -is [Windows.Forms.ComboBox] -or $control -is [Windows.Forms.NumericUpDown]){
            $control.BackColor=$palette.Field;$control.ForeColor=$palette.FieldText
        }
        if($control -is [VirageRIP.ProfilePathField]){$control.BackColor=$palette.Field}
        if($control -is [Windows.Forms.TabPage]){$control.UseVisualStyleBackColor=$false}
        if($control.Parent -is [VirageRIP.ProfilePathField] -and $control -is [Windows.Forms.Button]){
            $control.BackColor=$palette.Field
            $control.ForeColor=$palette.FieldText
            $control.FlatAppearance.MouseOverBackColor=$palette.Track
            $control.FlatAppearance.MouseDownBackColor=$palette.Track
        }elseif($control -is [Windows.Forms.Button]){
            if($control -is [VirageRIP.ThemedButton]){$control.DarkPalette=($Mode -eq 'dark');$control.DisabledTextColor=$palette.Muted}
            $control.UseVisualStyleBackColor=($Mode -ne 'dark')
            $control.FlatStyle=$(if($Mode -eq 'dark' -or $control -eq $ui.Start){'Flat'}else{'Standard'})
            $control.BackColor=$palette.Button;$control.ForeColor=$palette.Foreground
            if($control -eq $ui.Start){
                $control.UseVisualStyleBackColor=$false
                $control.BackColor=$(if($Mode -eq 'contrast'){$palette.Selected}else{[Drawing.Color]::FromArgb(35,95,150)})
                $control.ForeColor=$(if($Mode -eq 'contrast'){$palette.SelectedText}else{[Drawing.Color]::White})
            }
        }
        if($control -is [Windows.Forms.ComboBox]){
            $control.FlatStyle=$(if($Mode -eq 'dark'){'Flat'}else{'Standard'})
            if(-not $script:virageComboStyled.ContainsKey($control)){
                $control.Add_DrawItem({
                    param($sender,$eventArgs)
                    $p=$script:viragePalette
                    $back=$p.Field;$fore=$p.FieldText
                    if(($eventArgs.State -band [Windows.Forms.DrawItemState]::Selected) -ne 0){$back=$p.Selected;$fore=$p.SelectedText}
                    $brush=New-Object Drawing.SolidBrush($back)
                    try{$eventArgs.Graphics.FillRectangle($brush,$eventArgs.Bounds)}finally{$brush.Dispose()}
                    $text=$(if($eventArgs.Index -ge 0){$sender.GetItemText($sender.Items[$eventArgs.Index])}else{$sender.Text})
                    [Windows.Forms.TextRenderer]::DrawText($eventArgs.Graphics,$text,$sender.Font,$eventArgs.Bounds,$fore,([Windows.Forms.TextFormatFlags]'Left,VerticalCenter,NoPrefix,EndEllipsis'))
                    $eventArgs.DrawFocusRectangle()
                })
                $script:virageComboStyled[$control]=$true
            }
            $control.DrawMode=$(if($Mode -eq 'dark'){'OwnerDrawFixed'}else{'Normal'})
        }
        if($control -is [Windows.Forms.CheckBox]){$control.UseVisualStyleBackColor=($Mode -ne 'dark')}
        if($control -is [VirageRIP.PreviewToggleButton]){
            $control.CheckedGlyphColor=$(if($Mode -eq 'contrast'){$palette.SelectedText}else{$palette.Foreground})
            $control.UseVisualStyleBackColor=$false
            $control.FlatStyle='Flat';$control.FlatAppearance.BorderSize=1
            $control.BackColor=$palette.Button
            $control.FlatAppearance.BorderColor=$(if($Mode -eq 'dark'){[Drawing.ColorTranslator]::FromHtml('#747E8B')}elseif($Mode -eq 'contrast'){$palette.Foreground}else{[Drawing.SystemColors]::ControlDark})
            $control.FlatAppearance.CheckedBackColor=$(switch($Mode){
                'dark'{[Drawing.ColorTranslator]::FromHtml('#294967')}
                'contrast'{$palette.Selected}
                default{[Drawing.ColorTranslator]::FromHtml('#DBEEFC')}
            })
        }
        if($control -eq $ui.PreviewCanvas){$control.BackColor=$palette.Canvas}
        if($control.Name -eq 'InkLevelTrack'){$control.BackColor=$palette.Track}
        foreach($child in $control.Controls){Paint-Control $child}
    }
    # A successful/failed connection is a semantic color, not generic button chrome.
    $ui.Form.SuspendLayout()
    try{
        Paint-Control $ui.Form
        if($Mode -eq 'contrast'){
            $ui.Wordmark.LeftColor=$palette.Foreground;$ui.Wordmark.RightColor=$palette.Foreground;$ui.Wordmark.LightColor=$palette.Foreground
        }else{
            $ui.Wordmark.LeftColor=[Drawing.ColorTranslator]::FromHtml($(if($Mode -eq 'dark'){'#B4D9FF'}else{'#061738'}))
            $ui.Wordmark.RightColor=[Drawing.ColorTranslator]::FromHtml('#FF8000')
            $ui.Wordmark.LightColor=[Drawing.ColorTranslator]::FromHtml($(if($Mode -eq 'dark'){'#A9D7F5'}else{'#276B9B'}))
        }
        if($ui.HolidayGreeting){
            $ui.HolidayGreeting.ForeColor=if($Mode -eq 'contrast'){$palette.Foreground}else{
                [Drawing.ColorTranslator]::FromHtml($(if($Mode -eq 'dark'){'#FFD298'}else{'#78410C'}))
            }
        }
        Update-ConnectionResultTheme
        Update-VirageStatus
        foreach($previewWindow in $ui.Form.OwnedForms){
            if($previewWindow.Name -eq 'ViragePrnPreview'){Set-ViragePrnPreviewTheme $previewWindow $palette}
            elseif($previewWindow.Name -eq 'ViragePreviewTiffInfo'){Set-PreviewTiffInfoTheme $previewWindow}
        }
        Update-PrintSummaryTheme
        if($ui.PreviewClipInfo){Update-PreviewClipping}
        foreach($coordinate in @($ui.PreviewLeft,$ui.PreviewTop)){
            if($coordinate){Update-PreviewCoordinateColor $coordinate}
        }
        Update-DiagnosticTextTheme
        $ui.Tabs.SetPalette(($Mode -eq 'dark'),$palette.Background,$palette.Foreground,$palette.Selected)
        if($ui.Form.IsHandleCreated -and [Environment]::OSVersion.Version.Build -ge 22000){
            $dark=[int]($Mode -eq 'dark')
            [void][VirageRIP.ThemeNative]::DwmSetWindowAttribute($ui.Form.Handle,20,[ref]$dark,4)
        }
    }finally{$ui.Form.ResumeLayout($true)}
    $ui.Form.Invalidate($true)
}
<#
.SYNOPSIS
Applies the Windows palette when the theme changes or a refresh is forced.

.DESCRIPTION
Compares the Windows setting with the active palette before doing the layout and redraw work.

.PARAMETER Force
Reapplies the palette even if the detected theme has not changed.

.INPUTS
None.
#>
function Update-VirageSystemTheme([switch]$Force){
    if(-not $Force -and ([datetime]::UtcNow-$script:virageThemeChecked).TotalSeconds -lt 2){return}
    $script:virageThemeChecked=[datetime]::UtcNow
    $mode=Get-VirageSystemTheme
    if($Force -or -not $script:viragePalette -or $script:viragePalette.Mode -ne $mode){Apply-VirageTheme $mode}
}

<#
.SYNOPSIS
Creates the winter artwork panel shared by the splash and About windows.

.DESCRIPTION
Uses the original emblem and wordmark over a winter photo. In high contrast it draws
with the system colours and skips the photo. The panel owns its image and fonts.

.PARAMETER ArtworkPath
Optional path to the holiday artwork.

.PARAMETER Greeting
The holiday greeting in the active GUI language.

.PARAMETER Size
Size of the banner in logical pixels.

.PARAMETER Palette
Current light, dark or high-contrast palette.

.PARAMETER EmblemPath
Path to the original transparent VirageRIP V emblem.

.INPUTS
None.

.OUTPUTS
System.Windows.Forms.Panel. Banner with detached images and translated text.

.COMPONENT
VirageRIP GUI
#>
function New-VirageHolidayBanner([string]$ArtworkPath,[string]$Greeting,[Drawing.Size]$Size,[hashtable]$Palette,[string]$EmblemPath) {
    $banner=[Windows.Forms.Panel]::new()
    $banner.Name='VirageHolidayBanner';$banner.Size=$Size
    $contrast=$Palette -and $Palette.Mode -eq 'contrast'
    $banner.BackColor=if($contrast){$Palette.Background}else{[Drawing.ColorTranslator]::FromHtml('#06182E')}
    $banner.BackgroundImageLayout='Stretch'
    if(-not $contrast -and $ArtworkPath -and [IO.File]::Exists($ArtworkPath)){
        try {
            $file=[Drawing.Image]::FromFile($ArtworkPath)
            try{$banner.BackgroundImage=[Drawing.Bitmap]::new($file)}finally{$file.Dispose()}
        }catch{}
    }

    $left=24
    $markTop=[int]($Size.Height*0.22)
    $markWidth=if($Size.Width -ge 500){80}else{64}
    $markImage=$null
    if($EmblemPath -and [IO.File]::Exists($EmblemPath)){
        try {
            $file=[Drawing.Bitmap]::new($EmblemPath)
            try {
                # Use the visible bounds of the V inside the original square icon.
                $visible=[Drawing.Rectangle]::FromLTRB(90,274,1166,954)
                $markImage=$file.Clone($visible,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
            }finally{$file.Dispose()}
        }catch{}
    }
    if($markImage){
        $emblem=[Windows.Forms.Panel]::new()
        $emblem.Name='VirageHolidayEmblem';$emblem.AccessibleName='VirageRIP V';$emblem.TabStop=$false
        $emblem.BackColor=[Drawing.ColorTranslator]::FromHtml('#EDF4FE')
        $inset=if($Size.Width -ge 500){9}else{7}
        $emblem.Bounds=[Drawing.Rectangle]::new($left,$markTop,$markWidth,$markWidth)
        $picture=[Windows.Forms.PictureBox]::new()
        $picture.Name='VirageHolidayEmblemImage';$picture.TabStop=$false
        $innerSize=$markWidth-2*$inset
        # The wide arms of the V carry more visual weight than its tip.
        $opticalOffset=if($markWidth -eq 80){3}else{2}
        $picture.Bounds=[Drawing.Rectangle]::new($inset,($inset+$opticalOffset),$innerSize,$innerSize)
        $picture.SizeMode='Zoom';$picture.Image=$markImage
        $emblem.Controls.Add($picture)
        $banner.Controls.Add($emblem)
    }
    $brand=[VirageRIP.Wordmark]::new()
    $brand.BackColor=[Drawing.Color]::Transparent
    $brand.LeftColor=if($contrast){$Palette.Foreground}else{[Drawing.Color]::White}
    $brand.RightColor=if($contrast){$Palette.Foreground}else{[Drawing.ColorTranslator]::FromHtml('#FFAD5B')}
    $brand.LightColor=if($contrast){$Palette.Foreground}else{[Drawing.ColorTranslator]::FromHtml('#C1E1FF')}
    $brand.Font=[Drawing.Font]::new('Segoe UI Semibold',$(if($Size.Width -ge 500){24.0}else{21.0}))
    if($markImage){
        $brand.Location=[Drawing.Point]::new(($left+$markWidth+14),($markTop+[int](($markWidth-$brand.Height)/2)))
    }else{
        $brand.Location=[Drawing.Point]::new($left,[int]($Size.Height*0.25))
    }
    $banner.Controls.Add($brand)

    $accent=if($contrast){$Palette.Foreground}else{[Drawing.ColorTranslator]::FromHtml('#FFD298')}
    $rule=[Windows.Forms.Panel]::new()
    $rule.BackColor=$accent;$rule.Bounds=[Drawing.Rectangle]::new($left,$markTop-12,32,2)
    $banner.Controls.Add($rule)

    $caption=[Windows.Forms.Label]::new()
    $caption.Name='VirageHolidayGreeting';$caption.Text=$Greeting;$caption.UseMnemonic=$false
    $caption.BackColor=[Drawing.Color]::Transparent
    $caption.ForeColor=$accent
    $caption.Font=[Drawing.Font]::new('Segoe UI Semibold',10.0)
    $captionTop=if($markImage){$markTop+$markWidth+8}else{$brand.Bottom+6}
    $caption.Location=[Drawing.Point]::new($left,$captionTop)
    $caption.Size=[Drawing.Size]::new(([int]($Size.Width*0.71)-$left),($Size.Height-$caption.Top-8))
    $banner.Controls.Add($caption)
    $banner.Tag=@{BrandFont=$brand.Font;CaptionFont=$caption.Font;Emblem=$markImage}
    $banner.Add_Disposed({
        param($sender,$eventArgs)
        if($sender.BackgroundImage){$sender.BackgroundImage.Dispose()}
        if($sender.Tag.Emblem){$sender.Tag.Emblem.Dispose()}
        $sender.Tag.BrandFont.Dispose();$sender.Tag.CaptionFont.Dispose()
    })
    return $banner
}
