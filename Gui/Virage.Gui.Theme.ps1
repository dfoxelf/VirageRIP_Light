# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
# UISettings theme detection and DWM title-bar support follow Microsoft Learn:
# https://learn.microsoft.com/windows/apps/desktop/modernize/ui/apply-windows-themes
$script:virageThemeSettings=$null
$script:viragePalette=$null
$script:virageThemeRoles=@{}
$script:virageComboStyled=@{}
$script:virageThemeChecked=[datetime]::MinValue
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
function Get-VirageThemePalette([ValidateSet('light','dark','contrast')][string]$Mode){
    if($Mode -eq 'contrast'){
        return @{Mode=$Mode;Background=[Drawing.SystemColors]::Control;Foreground=[Drawing.SystemColors]::ControlText;Field=[Drawing.SystemColors]::Window;FieldText=[Drawing.SystemColors]::WindowText;Button=[Drawing.SystemColors]::Control;Muted=[Drawing.SystemColors]::ControlText;Success=[Drawing.SystemColors]::ControlText;Error=[Drawing.SystemColors]::ControlText;Warning=[Drawing.SystemColors]::ControlText;Track=[Drawing.SystemColors]::GrayText;Canvas=[Drawing.SystemColors]::ControlDark;Selected=[Drawing.SystemColors]::Highlight;SelectedText=[Drawing.SystemColors]::HighlightText}
    }
    if($Mode -eq 'dark'){
        return @{Mode=$Mode;Background=[Drawing.ColorTranslator]::FromHtml('#202124');Foreground=[Drawing.ColorTranslator]::FromHtml('#ECEEF2');Field=[Drawing.ColorTranslator]::FromHtml('#2B2D31');FieldText=[Drawing.ColorTranslator]::FromHtml('#F0F1F4');Button=[Drawing.ColorTranslator]::FromHtml('#35383D');Muted=[Drawing.ColorTranslator]::FromHtml('#BCC2CD');Success=[Drawing.ColorTranslator]::FromHtml('#79D6A2');Error=[Drawing.ColorTranslator]::FromHtml('#FF9292');Warning=[Drawing.ColorTranslator]::FromHtml('#FFB257');Track=[Drawing.ColorTranslator]::FromHtml('#454A53');Canvas=[Drawing.ColorTranslator]::FromHtml('#333840');Selected=[Drawing.ColorTranslator]::FromHtml('#3C4149');SelectedText=[Drawing.ColorTranslator]::FromHtml('#FFFFFF')}
    }
    return @{Mode=$Mode;Background=[Drawing.SystemColors]::Control;Foreground=[Drawing.SystemColors]::ControlText;Field=[Drawing.SystemColors]::Window;FieldText=[Drawing.SystemColors]::WindowText;Button=[Drawing.SystemColors]::Control;Muted=[Drawing.Color]::DimGray;Success=[Drawing.Color]::SeaGreen;Error=[Drawing.Color]::Firebrick;Warning=[Drawing.Color]::DarkOrange;Track=[Drawing.ColorTranslator]::FromHtml('#EBEEF3');Canvas=[Drawing.Color]::FromArgb(222,227,233);Selected=[Drawing.SystemColors]::Window;SelectedText=[Drawing.SystemColors]::WindowText}
}
function Get-VirageThemeColor([string]$Role){
    if(-not $script:viragePalette){$script:viragePalette=Get-VirageThemePalette (Get-VirageSystemTheme)}
    return $script:viragePalette[$Role]
}
function Initialize-VirageThemeTypes {
    if('VirageRIP.ThemedTabs' -as [type]){return}
    Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;
namespace VirageRIP {
    public sealed class JobModeSample : Control {
        private int mode;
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

    public sealed class ProfilePathField : Panel {
        public readonly TextBox PathBox;
        public readonly Button ClearButton;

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

        protected override void OnFontChanged(EventArgs e) {
            base.OnFontChanged(e);
            FitHeight();
        }

        private void FitHeight() {
            using (var probe = new TextBox { Font = Font }) Height = probe.PreferredHeight;
        }

        public override Size GetPreferredSize(Size proposedSize) {
            return new Size(80, Height);
        }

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

    public sealed class PreviewPanel : Panel {
        public PreviewPanel() {
            SetStyle(ControlStyles.Selectable | ControlStyles.UserPaint |
                ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            TabStop = true;
        }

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

    public static class ThemeNative {
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool SetForegroundWindow(IntPtr hwnd);
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool ShowWindow(IntPtr hwnd, int command);
        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
    }
    public static class LightSignature {
        public const float Aspect = 100f / 46f;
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

    public sealed class Wordmark : Control {
        public Color LeftColor { get; set; }
        public Color RightColor { get; set; }
        public Color LightColor { get; set; }
        private const string NameText = "VirageRIP";
        private const string EditionText = "Light";
        public Wordmark() {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.SupportsTransparentBackColor,true);
            AutoSize=true; TabStop=false; Text=NameText + " " + EditionText; AccessibleName=Text; AccessibleRole=AccessibleRole.StaticText;
            LeftColor=Color.FromArgb(6,23,56); RightColor=Color.FromArgb(255,128,0); LightColor=Color.FromArgb(39,107,155);
        }
        private static RectangleF GetEditionBounds(SizeF name) {
            float width=name.Height*1.52f;
            return new RectangleF(name.Width-name.Height*0.19f,name.Height*0.60f,width,width/LightSignature.Aspect);
        }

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

        protected override void OnFontChanged(EventArgs e) {
            base.OnFontChanged(e);
            if(AutoSize) Size=GetPreferredSize(Size.Empty);
            Invalidate();
        }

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

    public enum PreviewGlyph { None, Vertical, Horizontal, Center, Fit, Flip, Refresh, ResetCrop, NetworkSearch, Fill, FillPage }

    internal static class PreviewIcons {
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
                        case PreviewGlyph.Flip:
                            graphics.DrawPolygon(pen, new Point[] { new Point(2, 15), new Point(7, 6), new Point(7, 15) });
                            graphics.DrawPolygon(pen, new Point[] { new Point(18, 15), new Point(13, 6), new Point(13, 15) });
                            for (int y = 2; y <= 17; y += 5) graphics.DrawLine(pen, 10, y, 10, y+1);
                            break;
                        case PreviewGlyph.Refresh:
                            graphics.DrawRectangle(pen, 2, 1, 16, 10);
                            graphics.DrawLines(pen, new Point[] { new Point(3, 10), new Point(7, 6), new Point(10, 9), new Point(13, 6), new Point(17, 10) });
                            graphics.DrawLine(pen, 4, 14, 16, 14);
                            graphics.DrawLines(pen, new Point[] { new Point(14, 12), new Point(16, 14), new Point(14, 16) });
                            graphics.DrawLine(pen, 4, 18, 16, 18);
                            graphics.DrawLines(pen, new Point[] { new Point(6, 16), new Point(4, 18), new Point(6, 20) });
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

    public sealed class PreviewFlipButton : CheckBox {
        public Color CheckedGlyphColor { get; set; }
        protected override void OnPaint(PaintEventArgs e) {
            base.OnPaint(e);
            Color color = !Enabled ? SystemColors.GrayText : Checked ? CheckedGlyphColor : ForeColor;
            PreviewIcons.Draw(e.Graphics, ClientRectangle, PreviewGlyph.Flip, color);
        }
    }

    public sealed class ThemedButton : Button {
        public bool DarkPalette { get; set; }
        public Color DisabledTextColor { get; set; }
        public PreviewGlyph Glyph { get; set; }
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
    // Native tab selection, keyboard navigation and page layout are retained.
    public sealed class ThemedTabs : TabControl {
        private bool custom;
        private Color surface, text, selected;
        public void SetPalette(bool dark, Color background, Color foreground, Color active) {
            custom=dark; surface=background; text=foreground; selected=active;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, dark);
            Invalidate();
        }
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

        private static void SuspendPageLayouts(Control control, System.Collections.Generic.List<Control> held) {
            if (!control.HasChildren) return;
            control.SuspendLayout();
            held.Add(control);
            foreach (Control child in control.Controls) SuspendPageLayouts(child, held);
        }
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
function Update-ModeSummaryTheme {
    if(-not $ui.ModeSummary){return}
    if($script:viragePalette.Mode -eq 'contrast'){
        $ui.ModeCaption.ForeColor=[Drawing.SystemColors]::WindowText
        $ui.ModeSummary.ForeColor=[Drawing.SystemColors]::WindowText
        return
    }
    $dark=$script:viragePalette.Mode -eq 'dark'
    $ui.ModeCaption.ForeColor=[Drawing.ColorTranslator]::FromHtml($(if($dark){'#ACD8FA'}else{'#17649A'}))
    $ui.ModeSummary.ForeColor=[Drawing.ColorTranslator]::FromHtml($(if($dark){'#FFAC59'}else{'#A34500'}))
}
function Apply-VirageTheme([ValidateSet('light','dark','contrast')][string]$Mode){
    $previous=$script:viragePalette
    $palette=Get-VirageThemePalette $Mode
    if(-not $previous){$previous=Get-VirageThemePalette 'light'}
    $base=Get-VirageThemePalette 'light'
    $script:viragePalette=$palette
    function Paint-Control($control){
        if($control -is [Windows.Forms.RichTextBox]){
            $control.BackColor=$palette.Field
            return
        }
        if($control.Name -eq 'InkLevelFill' -and $control.Tag -is [Drawing.Color]){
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
        if($control -eq $ui.Flip){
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
        Update-ConnectionResultTheme
        Update-VirageStatus
        Update-ModeSummaryTheme
        Update-DiagnosticTextTheme
        $ui.Tabs.SetPalette(($Mode -eq 'dark'),$palette.Background,$palette.Foreground,$palette.Selected)
        if($ui.Form.IsHandleCreated -and [Environment]::OSVersion.Version.Build -ge 22000){
            $dark=[int]($Mode -eq 'dark')
            [void][VirageRIP.ThemeNative]::DwmSetWindowAttribute($ui.Form.Handle,20,[ref]$dark,4)
        }
    }finally{$ui.Form.ResumeLayout($true)}
    $ui.Form.Invalidate($true)
}
function Update-VirageSystemTheme([switch]$Force){
    if(-not $Force -and ([datetime]::UtcNow-$script:virageThemeChecked).TotalSeconds -lt 2){return}
    $script:virageThemeChecked=[datetime]::UtcNow
    $mode=Get-VirageSystemTheme
    if($Force -or -not $script:viragePalette -or $script:viragePalette.Mode -ne $mode){Apply-VirageTheme $mode}
}
