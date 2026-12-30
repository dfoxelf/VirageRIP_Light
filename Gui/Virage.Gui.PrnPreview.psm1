# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Opens the raster preview of a saved PRN file.

.DESCRIPTION
Start-VirageRIP.ps1 imports this module to open the preview after a successful
PRN job. PowerShell owns the window and runs virage-unprint. The embedded C#
reader averages the decoded raster for Fit and draws only the visible pixels when zoomed in.

.COMPONENT
VirageRIP PRN Preview
#>

Set-StrictMode -Version 2.0
Add-Type -AssemblyName System.Windows.Forms
Import-Module (Join-Path $PSScriptRoot 'Virage.Gui.Core.psm1')

<#
.SYNOPSIS
Loads the C# raster renderer and packed drop-code reader once.

.DESCRIPTION
Compiles the embedded C# once for efficient pixel access and viewport drawing.

.INPUTS
None.
#>
function Initialize-ViragePrnRaster {
    if('Virage.PrnRaster' -as [type]){return}
    Add-Type -ReferencedAssemblies System.Drawing,System.Windows.Forms -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace Virage
{
    /// <summary>Provides a buffered viewport that can receive the Space shortcut directly.</summary>
    public sealed class PrnViewport : Panel {
        /// <summary>Enables keyboard focus and buffered raster painting.</summary>
        public PrnViewport() {
            SetStyle(ControlStyles.Selectable | ControlStyles.UserPaint |
                ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            TabStop = true;
        }
    }

    /// <summary>Tracks the panning shortcut before WinForms processes control-specific keys.</summary>
    public sealed class PrnInput : IMessageFilter, IDisposable
    {
        private const int VirtualKeySpace = 0x20;
        private const int KeyDown = 0x0100;
        private const int KeyUp = 0x0101;
        private readonly Form window;
        private readonly Control view;
        private bool spaceDown;

        /// <summary>Monitors keyboard messages on the UI thread for this preview window.</summary>
        public PrnInput(Form window, Control view)
        {
            this.window = window;
            this.view = view;
            window.Deactivate += ClearSpace;
            Application.AddMessageFilter(this);
        }

        /// <summary>Reads the Space key state in the mouse message's input queue.</summary>
        [DllImport("user32.dll")]
        private static extern short GetKeyState(int virtualKey);

        /// <summary>Detects Space held before the preview received keyboard input.</summary>
        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int virtualKey);

        /// <summary>Indicates whether the Space panning modifier is held.</summary>
        public bool IsSpaceDown
        {
            get { return spaceDown || GetKeyState(VirtualKeySpace) < 0 || GetAsyncKeyState(VirtualKeySpace) < 0; }
        }

        /// <summary>Reports a change in the tracked modifier so the viewport can update its cursor.</summary>
        public event EventHandler SpaceChanged;

        /// <summary>Reserves Space for panning while the preview owns the keyboard input.</summary>
        public bool PreFilterMessage(ref Message message)
        {
            if ((message.Msg != KeyDown && message.Msg != KeyUp) || message.WParam.ToInt64() != VirtualKeySpace)
                return false;

            Control target = Control.FromChildHandle(message.HWnd);
            if (target == null || target.FindForm() != window)
                return false;

            bool pressed = message.Msg == KeyDown;
            if (pressed != spaceDown)
            {
                spaceDown = pressed;
                EventHandler changed = SpaceChanged;
                if (changed != null)
                    changed(view, EventArgs.Empty);
            }

            return true;
        }

        /// <summary>Clears the modifier when release events can be delivered to another window.</summary>
        private void ClearSpace(object sender, EventArgs e)
        {
            spaceDown = false;
        }

        /// <summary>Unregisters the message filter when its preview is closed.</summary>
        public void Dispose()
        {
            Application.RemoveMessageFilter(this);
            window.Deactivate -= ClearSpace;
        }
    }

    /// <summary>Supplies the shared dark palette to the preview's toolbar and menu.</summary>
    public sealed class PrnToolbarColors : ProfessionalColorTable
    {
        private readonly Color background, menu, border, selected;

        /// <summary>Uses the palette supplied by the main window.</summary>
        public PrnToolbarColors(Color background, Color menu, Color border, Color selected)
        {
            this.background = background;
            this.menu = menu;
            this.border = border;
            this.selected = selected;
        }

        public override Color ToolStripGradientBegin { get { return background; } }
        public override Color ToolStripGradientMiddle { get { return background; } }
        public override Color ToolStripGradientEnd { get { return background; } }
        public override Color ToolStripBorder { get { return border; } }
        public override Color ToolStripDropDownBackground { get { return menu; } }
        public override Color ImageMarginGradientBegin { get { return menu; } }
        public override Color ImageMarginGradientMiddle { get { return menu; } }
        public override Color ImageMarginGradientEnd { get { return menu; } }
        public override Color MenuBorder { get { return border; } }
        public override Color MenuItemBorder { get { return border; } }
        public override Color MenuItemSelected { get { return selected; } }
        public override Color MenuItemSelectedGradientBegin { get { return selected; } }
        public override Color MenuItemSelectedGradientEnd { get { return selected; } }
        public override Color MenuItemPressedGradientBegin { get { return selected; } }
        public override Color MenuItemPressedGradientMiddle { get { return selected; } }
        public override Color MenuItemPressedGradientEnd { get { return selected; } }
        public override Color ButtonSelectedBorder { get { return border; } }
        public override Color ButtonSelectedGradientBegin { get { return selected; } }
        public override Color ButtonSelectedGradientMiddle { get { return selected; } }
        public override Color ButtonSelectedGradientEnd { get { return selected; } }
        public override Color ButtonPressedBorder { get { return border; } }
        public override Color ButtonPressedGradientBegin { get { return selected; } }
        public override Color ButtonPressedGradientMiddle { get { return selected; } }
        public override Color ButtonPressedGradientEnd { get { return selected; } }
        public override Color CheckBackground { get { return selected; } }
        public override Color SeparatorDark { get { return border; } }
        public override Color SeparatorLight { get { return menu; } }
    }

    /// <summary>Reads exact per-channel drop codes from the decoder's packed sidecar.</summary>
    public sealed class PrnDropMap : IDisposable
    {
        private readonly FileStream stream;
        private readonly long offset, rowBytes;
        private readonly int width, height, bits, fieldsPerByte;
        private readonly byte[] buffer;
        public readonly int[] Channels;

        /// <summary>Validates the sidecar header and opens the indexed channel planes for random access.</summary>
        public PrnDropMap(string path, int width, int height)
        {
            this.width = width;
            this.height = height;
            stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete);
            try
            {
                string magic = PrnRaster.HeaderLine(stream);
                string[] fields = PrnRaster.HeaderLine(stream).Split(' ');
                int mapWidth, mapHeight;
                uint mask;
                if (magic != "VRD1" || fields.Length != 4 ||
                    !int.TryParse(fields[0], out mapWidth) || !int.TryParse(fields[1], out mapHeight) ||
                    mapWidth != width || mapHeight != height ||
                    !int.TryParse(fields[2], out bits) || (bits != 1 && bits != 2 && bits != 4 && bits != 8) ||
                    !uint.TryParse(fields[3], System.Globalization.NumberStyles.HexNumber,
                        System.Globalization.CultureInfo.InvariantCulture, out mask) || (mask >> 20) != 0)
                    throw new InvalidDataException("Invalid virage-unprint drop map header.");
                var channels = new System.Collections.Generic.List<int>();
                for (int c = 0; c < 20; ++c)
                    if ((mask & (1u << c)) != 0) channels.Add(c);
                Channels = channels.ToArray();
                buffer = new byte[Channels.Length];
                fieldsPerByte = 8 / bits;
                rowBytes = ((long)width * Channels.Length + fieldsPerByte - 1) / fieldsPerByte;
                offset = stream.Position;
                if (stream.Length - offset != checked(rowBytes * height))
                    throw new InvalidDataException("Incomplete virage-unprint drop map.");
            }
            catch { stream.Dispose(); throw; }
        }

        /// <summary>Reads the channel codes for one source pixel at the supplied raster coordinates.</summary>
        public int[] ReadCodes(int x, int y)
        {
            if (x < 0 || x >= width || y < 0 || y >= height)
                throw new ArgumentOutOfRangeException();
            var codes = new int[Channels.Length];
            if (codes.Length == 0) return codes;
            long field = (long)x * codes.Length;
            int first = (int)(field % fieldsPerByte);
            int count = (first + codes.Length + fieldsPerByte - 1) / fieldsPerByte;
            stream.Position = offset + y * rowBytes + field / fieldsPerByte;
            PrnRaster.ReadBytes(stream, buffer, count);
            int mask = (1 << bits) - 1;
            for (int i = 0; i < codes.Length; ++i)
                codes[i] = (buffer[(first + i) / fieldsPerByte] >> ((first + i) % fieldsPerByte * bits)) & mask;
            return codes;
        }

        /// <summary>Closes the packed drop-code file.</summary>
        public void Dispose()
        {
            stream.Dispose();
        }
    }

    /// <summary>Renders the decoded raster using a reduced overview and on-demand full-resolution tiles.</summary>
    public sealed class PrnRaster : IDisposable
    {
        private readonly FileStream stream;
        private readonly long offset;
        private readonly byte[] pixel = new byte[3];
        public readonly int Width, Height;
        private readonly Bitmap overview;

        /// <summary>Reads raster geometry and builds the overview, observing cancellation.</summary>
        private PrnRaster(string path, CancellationToken token)
        {
            stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete);
            try
            {
                string magic = HeaderLine(stream);
                string[] size = HeaderLine(stream).Split(' ');
                if (magic != "P6" || size.Length != 2 || !int.TryParse(size[0], out Width) ||
                    !int.TryParse(size[1], out Height) || Width <= 0 || Height <= 0 ||
                    Width > int.MaxValue / 3 || HeaderLine(stream) != "255")
                    throw new InvalidDataException("Invalid virage-unprint PPM header.");
                offset = stream.Position;
                if (stream.Length - offset != (long)Width * 3 * Height)
                    throw new InvalidDataException("Incomplete virage-unprint PPM raster.");
                overview = CreateOverview(token);
            }
            catch { stream.Dispose(); throw; }
        }

        /// <summary>Reads one ASCII header line from the current file position.</summary>
        internal static string HeaderLine(FileStream stream)
        {
            var line = new StringBuilder();
            while (line.Length < 64)
            {
                int next = stream.ReadByte();
                if (next == '\n') return line.ToString().TrimEnd('\r');
                if (next < 0) break;
                line.Append((char)next);
            }
            throw new InvalidDataException("Incomplete virage-unprint raster header.");
        }

        /// <summary>Fills the requested portion of a buffer or reports a truncated file.</summary>
        internal static void ReadBytes(FileStream stream, byte[] buffer, int length)
        {
            int read = 0;
            while (read < length)
            {
                int count = stream.Read(buffer, read, length - read);
                if (count == 0) throw new EndOfStreamException();
                read += count;
            }
        }

        /// <summary>Allocates the bitmap and exposes its locked pixel buffer to the supplied writer.</summary>
        private static Bitmap MakeBitmap(int width, int height, Action<BitmapData> writePixels)
        {
            var bitmap = new Bitmap(width, height, PixelFormat.Format24bppRgb);
            try
            {
                BitmapData data = bitmap.LockBits(new Rectangle(0, 0, width, height),
                    ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
                try { writePixels(data); }
                finally { bitmap.UnlockBits(data); }
                return bitmap;
            }
            catch { bitmap.Dispose(); throw; }
        }

        /// <summary>Averages the source dots into an overview for reduced views.</summary>
        private Bitmap CreateOverview(CancellationToken token)
        {
            double scale = Math.Min(1.0, 2048.0 / Math.Max(Width, Height));
            int width = Math.Max(1, (int)(Width * scale)), height = Math.Max(1, (int)(Height * scale));
            var columnEnds = new int[width + 1];
            for (int x = 0; x <= width; ++x) columnEnds[x] = (int)((long)x * Width / width);
            var row = new byte[Width * 3];
            var output = new byte[width * 3];
            var sums = new long[output.Length];
            return MakeBitmap(width, height, data =>
            {
                int firstRow = 0;
                for (int y = 0; y < height; ++y)
                {
                    int endRow = (int)((long)(y + 1) * Height / height);
                    Array.Clear(sums, 0, sums.Length);
                    for (int sy = firstRow; sy < endRow; ++sy)
                    {
                        token.ThrowIfCancellationRequested();
                        ReadBytes(stream, row, row.Length);
                        // Accumulate each block of this row in local registers.
                        // Larger totals across all contributing rows stay 64-bit.
                        for (int x = 0; x < width; ++x)
                        {
                            int red = 0, green = 0, blue = 0;
                            int end = columnEnds[x + 1] * 3;
                            for (int i = columnEnds[x] * 3; i < end; i += 3)
                            {
                                red += row[i];
                                green += row[i + 1];
                                blue += row[i + 2];
                            }
                            sums[x * 3] += blue;
                            sums[x * 3 + 1] += green;
                            sums[x * 3 + 2] += red;
                        }
                    }
                    for (int x = 0; x < width; ++x)
                    {
                        long count = (long)(endRow - firstRow) * (columnEnds[x + 1] - columnEnds[x]);
                        for (int c = 0; c < 3; ++c) output[x * 3 + c] = (byte)((sums[x * 3 + c] + count / 2) / count);
                    }
                    Marshal.Copy(output, 0, IntPtr.Add(data.Scan0, y * data.Stride), output.Length);
                    firstRow = endRow;
                }
            });
        }

        /// <summary>Reads one RGB pixel from the full-resolution decoded raster.</summary>
        public Color ReadColor(int x, int y)
        {
            if (x < 0 || x >= Width || y < 0 || y >= Height)
                throw new ArgumentOutOfRangeException(x < 0 || x >= Width ? "x" : "y");
            stream.Position = offset + ((long)y * Width + x) * 3;
            ReadBytes(stream, pixel, pixel.Length);
            return Color.FromArgb(pixel[0], pixel[1], pixel[2]);
        }

        /// <summary>Loads only the requested rectangle at the decoded raster's full resolution.</summary>
        private Bitmap ReadTile(int left, int top, int width, int height)
        {
            var row = new byte[width * 3];
            return MakeBitmap(width, height, data =>
            {
                for (int y = 0; y < height; ++y)
                {
                    stream.Position = offset + ((long)(top + y) * Width + left) * 3;
                    ReadBytes(stream, row, row.Length);
                    for (int i = 0; i < row.Length; i += 3)
                    {
                        byte red = row[i];
                        row[i] = row[i + 2];
                        row[i + 2] = red;
                    }
                    Marshal.Copy(row, 0, IntPtr.Add(data.Scan0, y * data.Stride), row.Length);
                }
            });
        }

        /// <summary>Loads a raster on a worker thread so the preview window can keep processing input.</summary>
        public static Task<PrnRaster> LoadAsync(string path, CancellationToken token)
        {
            return Task.Run(() => new PrnRaster(path, token), token);
        }

        // A window can close while the overview is still being built.
        /// <summary>Disposes a successfully loaded raster after its owning window has closed.</summary>
        public static void DisposeWhenLoaded(Task<PrnRaster> loading)
        {
            loading.ContinueWith(task =>
            {
                if (task.Status == TaskStatus.RanToCompletion) task.Result.Dispose();
                else if (task.IsFaulted) task.Exception.Handle(error => true);
            }, TaskScheduler.Default);
        }

        /// <summary>Draws the feed raster in the orientation used by the page layout.</summary>
        public void Paint(Graphics graphics, Rectangle image, Rectangle clip, bool viewTurned)
        {
            if (!viewTurned)
            {
                PaintFeedRaster(graphics, image, clip);
                return;
            }

            var state = graphics.Save();
            try
            {
                using (var turn = new Matrix(0, 1, -1, 0, image.Right, image.Top))
                    graphics.MultiplyTransform(turn);
                var feedImage = new Rectangle(0, 0, image.Height, image.Width);
                var feedClip = new Rectangle(clip.Top - image.Top, image.Right - clip.Right, clip.Height, clip.Width);
                PaintFeedRaster(graphics, feedImage, feedClip);
            }
            finally { graphics.Restore(state); }
        }

        /// <summary>Draws the overview or visible full-resolution pixels in feed coordinates.</summary>
        private void PaintFeedRaster(Graphics graphics, Rectangle image, Rectangle clip)
        {
            var visible = Rectangle.Intersect(image, clip);
            if (visible.Width <= 0 || visible.Height <= 0) return;

            double sx = (double)image.Width / Width, sy = (double)image.Height / Height;
            // Reduce with filtering, but show exact dot boundaries at 1:1 and above.
            graphics.InterpolationMode = sx < 1 || sy < 1
                ? InterpolationMode.HighQualityBilinear : InterpolationMode.NearestNeighbor;
            graphics.PixelOffsetMode = PixelOffsetMode.Half;
            if (sx < 0.5 && sy < 0.5)
            {
                graphics.DrawImage(overview, image);
                return;
            }

            int left = (int)Math.Floor((visible.Left - image.Left) / sx);
            int top = (int)Math.Floor((visible.Top - image.Top) / sy);
            int right = Math.Min(Width, (int)Math.Ceiling((visible.Right - image.Left) / sx));
            int bottom = Math.Min(Height, (int)Math.Ceiling((visible.Bottom - image.Top) / sy));
            if (right <= left || bottom <= top) return;
            using (var tile = ReadTile(left, top, right - left, bottom - top))
            {
                if (sx == 1 && sy == 1)
                {
                    graphics.DrawImageUnscaled(tile, visible.Location);
                    return;
                }
                var target = new RectangleF(
                    (float)(image.Left + left * sx), (float)(image.Top + top * sy),
                    (float)(tile.Width * sx), (float)(tile.Height * sy));
                graphics.DrawImage(tile, target, new RectangleF(0, 0, tile.Width, tile.Height), GraphicsUnit.Pixel);
            }
        }

        /// <summary>Releases the bitmap and file resources owned by the renderer.</summary>
        public void Dispose()
        {
            stream.Dispose();
            overview.Dispose();
        }
    }
}
'@ -ErrorAction Stop
}

<#
.SYNOPSIS
Returns the viewport position of the raster origin at its current zoom and scroll.

.DESCRIPTION
Centres axes that fit in the viewport and takes scroll offsets into account for larger axes.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.INPUTS
None.

.OUTPUTS
System.Drawing.Point. Image origin in viewport client pixels.
#>
function Get-ViragePrnImageOrigin($State) {
    $x=if($State.Horizontal.Visible){-$State.Horizontal.Value}else{[math]::Floor(($State.View.Width-$State.ImageSize.Width)/2)-$State.PanX}
    $y=if($State.Vertical.Visible){-$State.Vertical.Value}else{[math]::Floor(($State.View.Height-$State.ImageSize.Height)/2)-$State.PanY}
    [Drawing.Point]::new($x,$y)
}

<#
.SYNOPSIS
Converts the selected source rectangle into viewport bounds for drawing.

.DESCRIPTION
Uses the raster origin and current zoom to draw the selection outline over its source pixels.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.INPUTS
None.

.OUTPUTS
System.Drawing.Rectangle. Selection outline in viewport client pixels, or an empty rectangle.
#>
function Get-ViragePrnSelectionBounds($State) {
    $selection=$State.Selection
    if($selection.IsEmpty){return [Drawing.Rectangle]::Empty}
    $origin=Get-ViragePrnImageOrigin $State
    $sx=$State.ImageSize.Width/[double]$State.ViewPixels.Width
    $sy=$State.ImageSize.Height/[double]$State.ViewPixels.Height
    [Drawing.Rectangle]::FromLTRB(
        ($origin.X+[int][math]::Round($selection.Left*$sx)),
        ($origin.Y+[int][math]::Round($selection.Top*$sy)),
        ($origin.X+[int][math]::Round($selection.Right*$sx)),
        ($origin.Y+[int][math]::Round($selection.Bottom*$sy)))
}

<#
.SYNOPSIS
Stores a mouse selection in view pixels after clipping it to the raster.

.DESCRIPTION
Converts the drag endpoints to oriented raster coordinates so the selected region remains valid after a
zoom.

.PARAMETER State
Viewer state where the source selection is stored.

.PARAMETER Start
Mouse-down point in viewport pixels.

.PARAMETER End
Current pointer position in viewport pixels.

.INPUTS
None.
#>
function Set-ViragePrnSelection($State,[Drawing.Point]$Start,[Drawing.Point]$End) {
    $origin=Get-ViragePrnImageOrigin $State
    $image=[Drawing.Rectangle]::new($origin,$State.ImageSize)
    $drag=[Drawing.Rectangle]::FromLTRB(
        [math]::Min($Start.X,$End.X),[math]::Min($Start.Y,$End.Y),
        [math]::Max($Start.X,$End.X),[math]::Max($Start.Y,$End.Y))
    $visible=[Drawing.Rectangle]::Intersect($image,$State.View.ClientRectangle)
    $area=[Drawing.Rectangle]::Intersect($drag,$visible)
    $State.Selection=[Drawing.Rectangle]::Empty
    if($area.Width -gt 0 -and $area.Height -gt 0){
        $sx=$State.ViewPixels.Width/[double]$image.Width
        $sy=$State.ViewPixels.Height/[double]$image.Height
        $State.Selection=[Drawing.Rectangle]::FromLTRB(
            [math]::Floor(($area.Left-$image.Left)*$sx),
            [math]::Floor(($area.Top-$image.Top)*$sy),
            [math]::Min($State.ViewPixels.Width,[math]::Ceiling(($area.Right-$image.Left)*$sx)),
            [math]::Min($State.ViewPixels.Height,[math]::Ceiling(($area.Bottom-$image.Top)*$sy)))
    }
    $State.View.Invalidate()
}

<#
.SYNOPSIS
Fits the selected raster rectangle into the viewport and clears the selection.

.DESCRIPTION
Computes magnification from the selected region and centres it after the viewport is resized.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.INPUTS
None.
#>
function Zoom-ViragePrnSelection($State) {
    $area=$State.Selection
    if($area.IsEmpty){return}
    $width=[math]::Max(1,$State.Host.ClientSize.Width-[Windows.Forms.SystemInformation]::VerticalScrollBarWidth)
    $height=[math]::Max(1,$State.Host.ClientSize.Height-[Windows.Forms.SystemInformation]::HorizontalScrollBarHeight)
    $scale=[math]::Min($width/($area.Width*$State.PixelScaleX),$height/($area.Height*$State.PixelScaleY))
    $State.Scale=[math]::Max($State.Scale,[math]::Min(16.0,$scale))
    $State.FitMode=''
    $State.PanX=0;$State.PanY=0
    $State.Selection=[Drawing.Rectangle]::Empty
    Update-ViragePrnViewport $State
    $x=($area.Left+$area.Width/2.0)*$State.ImageSize.Width/$State.ViewPixels.Width
    $y=($area.Top+$area.Height/2.0)*$State.ImageSize.Height/$State.ViewPixels.Height
    Set-ViragePrnScroll $State ($x-$State.View.Width/2.0) ($y-$State.View.Height/2.0)
}

<#
.SYNOPSIS
Chooses the cursor for the current selection or panning operation.

.DESCRIPTION
Chooses a cursor based on mouse position relative to the selection and current drag state.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.PARAMETER Position
Pointer position in viewport client pixels.

.INPUTS
None.
#>
function Update-ViragePrnCursor($State,[Drawing.Point]$Position) {
    $State.View.Cursor=if(-not $State.Raster){
        [Windows.Forms.Cursors]::Default
    }elseif(($State.Drag -and $State.Drag.Kind -eq 'Pan') -or $State.Input.IsSpaceDown){
        [Windows.Forms.Cursors]::SizeAll
    }elseif(-not $State.Drag -and (Get-ViragePrnSelectionBounds $State).Contains($Position)){
        [Windows.Forms.Cursors]::Hand
    }else{
        [Windows.Forms.Cursors]::Cross
    }
}

<#
.SYNOPSIS
Reports the source pixel and exact drop codes under the cursor.

.DESCRIPTION
Reads the RGB pixel and enabled channel codes from the full-resolution decoder data.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.PARAMETER Position
Mouse position in viewport client pixels.

.INPUTS
None.
#>
function Update-ViragePrnPixelStatus($State,[Drawing.Point]$Position) {
    if(-not $State.Raster -or $State.ImageSize.IsEmpty){return}
    $origin=Get-ViragePrnImageOrigin $State
    $image=[Drawing.Rectangle]::new($origin,$State.ImageSize)
    if(-not $State.View.ClientRectangle.Contains($Position) -or -not $image.Contains($Position)){
        $State.Pixel=[Drawing.Point]::new(-1,-1)
        $State.PixelStatus.Text=$State.StatusText.Pointer
        if($State.Palette){$State.PixelStatus.ForeColor=$State.Palette.Muted}
        $State.PixelColor.Visible=$false
        $State.PixelDrops.Visible=$false
        return
    }
    $x=[int][math]::Floor(($Position.X-$origin.X)*[double]$State.ViewPixels.Width/$image.Width)
    $y=[int][math]::Floor(($Position.Y-$origin.Y)*[double]$State.ViewPixels.Height/$image.Height)
    if($State.ViewTurned){
        # Map the displayed pixel back to the original PPM and VRD coordinates.
        $x,$y=$y,($State.Raster.Height-1-$x)
    }
    if($State.Pixel.X -eq $x -and $State.Pixel.Y -eq $y){return}
    $State.Pixel=[Drawing.Point]::new($x,$y)
    $detail='—'
    if($State.DropMap){
        try {
            $codes=$State.DropMap.ReadCodes($x,$y)
            if($codes.Count){
                $detail=$(for($i=0;$i -lt $codes.Count;$i++){
                    '{0}={1}' -f $State.DropLabels[$i],$codes[$i]
                }) -join '  '
            }
        } catch {
            $State.DropMap.Dispose()
            $State.DropMap=$null
        }
    }
    if(-not $State.DropMap){$detail=$State.StatusText.Unavailable}
    $State.PixelStatus.Text='X={0}, Y={1}' -f $x,$y
    $State.PixelDrops.Text=$detail
    if($State.Palette){
        $State.PixelStatus.ForeColor=$State.Palette.Foreground
        $State.PixelDrops.ForeColor=if($State.DropMap){$State.Palette.Foreground}else{$State.Palette.Warning}
    }
    $State.PixelDrops.Visible=$true
    $color=try{$State.Raster.ReadColor($x,$y)}catch{$null}
    if($null -ne $color){
        $State.PixelSwatch.BackColor=$color
        $State.PixelRgb.Text='#{0:X2}{1:X2}{2:X2}' -f $color.R,$color.G,$color.B
    }else{
        $State.PixelRgb.Text='—'
    }
    $State.PixelSwatch.Visible=$null -ne $color
    $State.PixelColor.Visible=$true
}

<#
.SYNOPSIS
Clamps the requested raster scroll position to its visible range.

.DESCRIPTION
Updates the visible scrollbars, invalidates the raster view, and refreshes the pixel status.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.PARAMETER X
Requested horizontal scroll offset in viewport pixels.

.PARAMETER Y
Requested vertical scroll offset in viewport pixels.

.PARAMETER Pan
Also moves the raster along axes where it fits without a scrollbar.

.INPUTS
None.
#>
function Set-ViragePrnScroll($State,[double]$X,[double]$Y,[switch]$Pan) {
    if($State.Horizontal.Visible){
        $State.Horizontal.Value=[int][math]::Max(0,[math]::Min($X,$State.ImageSize.Width-$State.View.Width))
    }elseif($Pan){
        $limit=[math]::Max(0,($State.View.Width+$State.ImageSize.Width)/2-[math]::Min(24,$State.ImageSize.Width))
        $State.PanX=[int][math]::Max(-$limit,[math]::Min($X,$limit))
    }
    if($State.Vertical.Visible){
        $State.Vertical.Value=[int][math]::Max(0,[math]::Min($Y,$State.ImageSize.Height-$State.View.Height))
    }elseif($Pan){
        $limit=[math]::Max(0,($State.View.Height+$State.ImageSize.Height)/2-[math]::Min(24,$State.ImageSize.Height))
        $State.PanY=[int][math]::Max(-$limit,[math]::Min($Y,$limit))
    }
    if($State.Raster){$State.Fit.Enabled=$State.FitMode -ne 'Window' -or $State.PanX -ne 0 -or $State.PanY -ne 0}
    $State.View.Invalidate()
    Update-ViragePrnPixelStatus $State ($State.View.PointToClient([Windows.Forms.Cursor]::Position))
}

<#
.SYNOPSIS
Recomputes the display scale, scrollbar ranges, and raster drawing area.

.DESCRIPTION
Accounts for the space occupied by each scrollbar when calculating fit scale and scroll limits.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.INPUTS
None.
#>
function Update-ViragePrnViewport($State) {
    $width=[math]::Max(1,$State.Host.ClientSize.Width)
    $height=[math]::Max(1,$State.Host.ClientSize.Height)
    $scrollWidth=[Windows.Forms.SystemInformation]::VerticalScrollBarWidth
    $scrollHeight=[Windows.Forms.SystemInformation]::HorizontalScrollBarHeight
    $showX=$false
    $showY=$false
    if($State.Raster){
        $rasterWidth=$State.ViewPixels.Width*$State.PixelScaleX
        $rasterHeight=$State.ViewPixels.Height*$State.PixelScaleY
        $fit=[math]::Min($width/$rasterWidth,$height/$rasterHeight)
        switch($State.FitMode){
            'Window' {$State.Scale=$fit}
            'Shrink' {$State.Scale=[math]::Min(1.0,$fit)}
            'Width' {
                if([math]::Round($width*$rasterHeight/$rasterWidth) -gt $height){
                    $State.Scale=[math]::Max(1,($width-$scrollWidth))/$rasterWidth
                }else{$State.Scale=$width/$rasterWidth}
            }
            'Height' {
                if([math]::Round($height*$rasterWidth/$rasterHeight) -gt $width){
                    $State.Scale=[math]::Max(1,($height-$scrollHeight))/$rasterHeight
                }else{$State.Scale=$height/$rasterHeight}
            }
        }
        $imageWidth=[int][math]::Max(1,[math]::Round($rasterWidth*$State.Scale))
        $imageHeight=[int][math]::Max(1,[math]::Round($rasterHeight*$State.Scale))
        $State.ImageSize=[Drawing.Size]::new($imageWidth,$imageHeight)
        $showX=$imageWidth -gt $width
        $showY=$imageHeight -gt ($height-$(if($showX){$scrollHeight}else{0}))
        if($showY){$showX=$imageWidth -gt ($width-$scrollWidth)}
        $State.Actual.Enabled=[bool]$State.FitMode -or $State.Scale -ne 1
        $State.ZoomMenu.Enabled=$true
        $State.ZoomMenu.Text='{0:0.##}%' -f ($State.Scale*100)
        foreach($item in $State.ZoomMenu.DropDownItems){
            if($item.Tag){
                $item.Checked=if($item.Tag.Mode){$State.FitMode -eq $item.Tag.Mode}
                    else{-not $State.FitMode -and [math]::Abs($item.Tag.Scale-$State.Scale) -lt 0.000001}
            }
        }
        $State.ZoomIn.Enabled=$State.Scale -lt [math]::Max(16.0,$fit)
        $State.ZoomOut.Enabled=$State.Scale -gt [math]::Min(0.01,$fit)
        $State.Status.Text='{0} × {1} px  ·  {2:0.##}%' -f $State.ViewPixels.Width,$State.ViewPixels.Height,($State.Scale*100)
    }
    if($showX){$height=[math]::Max(1,($height-$scrollHeight))}
    if($showY){$width=[math]::Max(1,($width-$scrollWidth))}
    $State.View.Size=[Drawing.Size]::new($width,$height)
    $State.Horizontal.Visible=$showX
    $State.Vertical.Visible=$showY
    if($showX){
        $State.Horizontal.SetBounds(0,$height,$width,$scrollHeight)
        $State.Horizontal.Maximum=$State.ImageSize.Width-1
        $State.Horizontal.LargeChange=$width
    }else{$State.Horizontal.Value=0}
    if($showY){
        $State.Vertical.SetBounds($width,0,$scrollWidth,$height)
        $State.Vertical.Maximum=$State.ImageSize.Height-1
        $State.Vertical.LargeChange=$height
    }else{$State.Vertical.Value=0}
    $x=if($showX){$State.PanX=0;$State.Horizontal.Value}else{$State.PanX}
    $y=if($showY){$State.PanY=0;$State.Vertical.Value}else{$State.PanY}
    Set-ViragePrnScroll $State $x $y -Pan
    Update-ViragePrnCursor $State ($State.View.PointToClient([Windows.Forms.Cursor]::Position))
}

<#
.SYNOPSIS
Sets a manual zoom or fit mode, keeping the anchor point stable when possible.

.DESCRIPTION
Tracks the anchor before recomputing the viewport and restores its approximate screen position
afterwards.

.PARAMETER State
Viewer state including the scroll position and loaded raster.

.PARAMETER Scale
Positive share of the 1:1 scale, which preserves the print proportions. Use zero or less for FitMode.

.PARAMETER Anchor
Point in viewport pixels to preserve while zooming.

.PARAMETER FitMode
Fit calculation used only when Scale is zero or less. Defaults to Window.


.INPUTS
None.
#>
function Set-ViragePrnZoom($State,[double]$Scale,[Drawing.Point]$Anchor,[string]$FitMode='Window') {
    if(-not $State.Raster){return}
    $origin=Get-ViragePrnImageOrigin $State
    $x=($Anchor.X-$origin.X)/[double]$State.ImageSize.Width
    $y=($Anchor.Y-$origin.Y)/[double]$State.ImageSize.Height
    $State.PanX=0;$State.PanY=0
    if($Scale -le 0){
        $State.FitMode=$FitMode
        $State.Selection=[Drawing.Rectangle]::Empty
    }else{
        $State.FitMode=''
        $State.Scale=$Scale
    }
    Update-ViragePrnViewport $State
    Set-ViragePrnScroll $State (($x*$State.ImageSize.Width)-$Anchor.X) (($y*$State.ImageSize.Height)-$Anchor.Y)
}

<#
.SYNOPSIS
Applies relative zoom steps around the given viewport point.

.DESCRIPTION
Multiplies the scale by 1.25 per step and clamps the resulting zoom.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.PARAMETER Steps
Signed step count. Positive values zoom in and negative values zoom out.

.PARAMETER Anchor
Viewport client point to keep under the cursor if scroll limits allow it.

.INPUTS
None.
#>
function Step-ViragePrnZoom($State,[double]$Steps,[Drawing.Point]$Anchor) {
    if(-not $State.Raster){return}
    $fit=[math]::Min($State.Host.Width/($State.ViewPixels.Width*$State.PixelScaleX),
        $State.Host.Height/($State.ViewPixels.Height*$State.PixelScaleY))
    $scale=$State.Scale*[math]::Pow(1.25,$Steps)
    $scale=[math]::Max([math]::Min(0.01,$fit),[math]::Min([math]::Max(16.0,$fit),$scale))
    Set-ViragePrnZoom $State $scale $Anchor
}

<#
.SYNOPSIS
Creates a magnifier bitmap for the zoom-in or zoom-out button.

.DESCRIPTION
Draws the magnifier into a transparent 16 by 16 bitmap for the toolbar.

.PARAMETER Increase
Includes a vertical line to make a plus sign. The default is a minus sign.

.PARAMETER Foreground
Stroke color from the active GUI palette.

.INPUTS
None.

.OUTPUTS
System.Drawing.Bitmap. Toolbar icon drawn at 16 by 16 pixels.
#>
function New-ViragePrnZoomIcon([switch]$Increase,[Drawing.Color]$Foreground=[Drawing.SystemColors]::ControlText) {
    $image=[Drawing.Bitmap]::new(16,16,[Drawing.Imaging.PixelFormat]::Format32bppPArgb)
    $graphics=[Drawing.Graphics]::FromImage($image)
    $pen=[Drawing.Pen]::new($Foreground,1.4)
    try {
        $graphics.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $pen.StartCap=$pen.EndCap=[Drawing.Drawing2D.LineCap]::Round
        $graphics.DrawLine($pen,[single]10.1,[single]10.1,[single]14.5,[single]14.5)
        $graphics.DrawEllipse($pen,[single]1.7,[single]1.7,[single]9.7,[single]9.7)
        $graphics.DrawLine($pen,[single]4.4,[single]6.5,[single]8.6,[single]6.5)
        if($Increase){$graphics.DrawLine($pen,[single]6.5,[single]4.4,[single]6.5,[single]8.6)}
    } finally {
        $pen.Dispose()
        $graphics.Dispose()
    }
    return $image
}

<#
.SYNOPSIS
Opens the localized controls and keyboard shortcuts help for the PRN preview.

.DESCRIPTION
Uses the viewer's localized help data and opens a dialog owned by the preview window.

.PARAMETER State
PRN viewer state containing the raster, viewport controls, and current zoom and selection.

.INPUTS
None.
#>
function Show-ViragePrnPreviewHelp($State) {
    $help=$State.HelpText
    $owner=$State.Window
    $dialog=[Windows.Forms.Form]::new()
    $dialog.Name='ViragePrnHelp'
    $dialog.Text=$help.Caption+' — '+$State.PreviewTitle
    $dialog.StartPosition='CenterParent'
    $dialog.ShowInTaskbar=$false
    $dialog.MinimizeBox=$false
    $dialog.AutoScaleMode='Font'
    $dialog.Font=$owner.Font
    if($owner.Icon){$dialog.Icon=$owner.Icon}
    $dialog.Size=[Drawing.Size]::new(660,500)
    $dialog.MinimumSize=[Drawing.Size]::new(420,320)

    $buttons=[Windows.Forms.FlowLayoutPanel]::new()
    $buttons.Dock='Bottom'
    $buttons.AutoSize=$true
    $buttons.FlowDirection='RightToLeft'
    $buttons.Padding=[Windows.Forms.Padding]::new(8,4,8,4)
    $close=[Windows.Forms.Button]::new()
    $close.Text=$help.Close
    $close.AutoSize=$true
    $close.DialogResult='Cancel'
    $buttons.Controls.Add($close)
    $dialog.CancelButton=$close

    $panel=[Windows.Forms.Panel]::new()
    $panel.Dock='Fill'
    $panel.Padding=[Windows.Forms.Padding]::new(14)
    $panel.BackColor=[Drawing.SystemColors]::Window
    $content=[Windows.Forms.RichTextBox]::new()
    $content.Name='PrnHelpContent'
    $content.Dock='Fill'
    $content.BorderStyle='None'
    $content.BackColor=[Drawing.SystemColors]::Window
    $content.ForeColor=[Drawing.SystemColors]::WindowText
    $content.ReadOnly=$true
    $content.DetectUrls=$false
    $content.ScrollBars='Vertical'
    if($State.Palette){
        $palette=$State.Palette
        $dialog.BackColor=$palette.Background
        $dialog.ForeColor=$palette.Foreground
        $panel.BackColor=$palette.Field
        $content.BackColor=$palette.Field
        $content.ForeColor=$palette.FieldText
        if($palette.Mode -eq 'dark'){
            $close.UseVisualStyleBackColor=$false
            $close.BackColor=$palette.Button
            $close.ForeColor=$palette.Foreground
        }
    }
    $panel.Controls.Add($content)
    $dialog.Controls.Add($panel)
    $dialog.Controls.Add($buttons)

    $sections=@(
        @{Title=$State.ToolbarHints.Zoom; Lines=@($help.ZoomBody,$State.ToolbarHints.Actual)}
        @{Title=$help.Navigation; Lines=@($State.StatusText.Selection,$help.Wheel)}
        @{Title=$help.Inspection; Lines=@($State.StatusText.Pointer,$State.StatusText.Legend)}
        @{Title=$help.OutputTitle; Lines=@($help.Display,$help.Channels,$help.Passes)}
    )
    $bold=[Drawing.Font]::new($dialog.Font,[Drawing.FontStyle]::Bold)
    try {
        foreach($section in $sections){
            $content.Select($content.TextLength,0)
            $content.SelectionFont=$bold
            $content.AppendText($section.Title+[Environment]::NewLine)
            $content.SelectionFont=$dialog.Font
            $content.AppendText(($section.Lines -join [Environment]::NewLine)+[Environment]::NewLine+[Environment]::NewLine)
        }
        $content.Select(0,0)
        $dialog.ActiveControl=$content
        $dialog.Tag=$content
        $dialog.Add_Shown({
            param($sender,$eventArgs)
            $sender.Tag.ScrollToCaret()
        })
        [void]$dialog.ShowDialog($owner)
    } finally {
        $dialog.Dispose()
        $bold.Dispose()
    }
}

<#
.SYNOPSIS
Applies the shared VirageRIP theme to an open PRN preview.

.DESCRIPTION
Updates the preview surface, toolbar, and status colors using the main window's active palette.

.PARAMETER Window
Open PRN preview form.

.PARAMETER Palette
Palette returned by Get-VirageThemePalette.

.INPUTS
None.
#>
function Set-ViragePrnPreviewTheme([Windows.Forms.Form]$Window,[hashtable]$Palette) {
    $preview=$Window.Tag
    $preview.Palette=$Palette
    $Window.BackColor=$Palette.Background
    $Window.ForeColor=$Palette.Foreground
    $preview.Host.BackColor=$Palette.Canvas
    $preview.View.BackColor=$Palette.Canvas
    $preview.ErrorLabel.BackColor=$Palette.Field
    $preview.ErrorLabel.ForeColor=$Palette.Error
    $preview.Status.ForeColor=$Palette.Muted
    $preview.Legend.ForeColor=$Palette.Muted
    $preview.SelectionHint.ForeColor=$Palette.Muted
    $preview.PixelStatus.ForeColor=if($preview.Pixel.X -ge 0){$Palette.Foreground}else{$Palette.Muted}
    $preview.PixelDrops.ForeColor=if($preview.DropMap){$Palette.Foreground}else{$Palette.Warning}
    $preview.Toolbar.BackColor=$Palette.Button
    $preview.Toolbar.ForeColor=$Palette.Foreground
    $preview.ZoomMenu.DropDown.BackColor=$Palette.Field
    foreach($item in $preview.ZoomMenu.DropDownItems){$item.ForeColor=$Palette.FieldText}
    if($Palette.Mode -eq 'dark'){
        $colors=[Virage.PrnToolbarColors]::new($Palette.Button,$Palette.Field,$Palette.Track,$Palette.Selected)
        $preview.Toolbar.Renderer=[Windows.Forms.ToolStripProfessionalRenderer]::new($colors)
    }else{
        $preview.Toolbar.RenderMode='System'
    }
    $preview.ZoomMenu.DropDown.Renderer=$preview.Toolbar.Renderer
    $previousIcons=$preview.ZoomIcons
    $preview.ZoomIcons=@((New-ViragePrnZoomIcon -Increase -Foreground $Palette.Foreground),
        (New-ViragePrnZoomIcon -Foreground $Palette.Foreground))
    $preview.ZoomIn.Image=$preview.ZoomIcons[0]
    $preview.ZoomOut.Image=$preview.ZoomIcons[1]
    foreach($icon in $previousIcons){$icon.Dispose()}
    if(('VirageRIP.ThemeNative' -as [type]) -and [Environment]::OSVersion.Version.Build -ge 22000){
        $dark=[int]($Palette.Mode -eq 'dark')
        [void][VirageRIP.ThemeNative]::DwmSetWindowAttribute($Window.Handle,20,[ref]$dark,4)
    }
}

function Show-ViragePrnPreview {
    <#
    .SYNOPSIS
    Displays the dither pattern from a saved PRN file in a separate window.

    .DESCRIPTION
    Starts virage-unprint asynchronously and displays the decoded raster.
    The preview opens at the centre of the current screen, belongs to the main
window, and cleans up its temporary raster when closed.

    .PARAMETER Owner
    Main VirageRIP Light window.

    .PARAMETER RuntimeDirectory
    Directory containing virage-unprint.exe.

    .PARAMETER Path
    Absolute path to the completed PRN file.

    .PARAMETER ColorMode
    Color uses the decoder palette, Black uses black dots, and QuadTone uses
    the grayscale QuadTone palette.

    .PARAMETER Channels
    Zero-based decoder channel indices to display. An empty list displays all channels.

    .PARAMETER Unweave
    Alters vertical positioning to inspect the encoded passes.

    .PARAMETER ViewTurned
    Shows the raster with the same clockwise quarter turn as the job's layout.
    Pass inspection uses the original feed axes.

    .PARAMETER ChannelMap
    Decoder indices and corresponding ink names for the printer that produced the PRN.

    .PARAMETER Palette
    Active theme from the main window.

    .PARAMETER MaxDropCode
    Largest usable drop code for this print mode. Zero uses the PRN bit depth.

    .PARAMETER RasterDpiY
    Vertical print resolution used to display the assembled raster at its physical proportions.

    .PARAMETER StatusText
    Localized pointer prompt, drop-code legend and message for unavailable drop codes.

    .PARAMETER Title
    Localized preview caption.

    .PARAMETER FitText
    Localized caption of the button that fits the raster to the window.

    .PARAMETER ToolbarHints
    Localized descriptions for the zoom controls and labels for the fit choices.

    .PARAMETER HelpText
    Localized headings and instructions for the PRN preview help window.

    .PARAMETER ErrorPrefix
    Localized text shown before a decoding error.

    .INPUTS
    None.

    .COMPONENT
    VirageRIP PRN Preview
    #>
    param([Windows.Forms.Form]$Owner, [string]$RuntimeDirectory, [string]$Path,
        [string]$Title, [string]$FitText, [string]$ErrorPrefix,
        [ValidateSet('Color','Black','QuadTone')][string]$ColorMode='Color',
        [ValidateRange(0,19)][int[]]$Channels=@(), [switch]$Unweave, [switch]$ViewTurned,
        [object[]]$ChannelMap=@(),
        [hashtable]$StatusText=@{
            Pointer='Point to the raster to see its coordinates and drop codes.'
            Selection='Drag to select and click inside to zoom. Pan with the middle button or Space + left drag. Esc clears the selection.'
            Legend='0 means no drop. Codes 1–3 represent the drop sizes for the print mode.'
            Unavailable='Drop codes are unavailable.'
        },
        [hashtable]$ToolbarHints=@{
            ZoomIn='Zoom in. Hold Ctrl and turn the mouse wheel to zoom around the pointer.'
            ZoomOut='Zoom out. Hold Ctrl and turn the mouse wheel to zoom around the pointer.'
            Actual='Show the raster at 100% with the print proportions. Drag to inspect another area.'
            Fit='Scale the whole raster to fit in the window.'
            Zoom='Zoom and fit'
            Width='Fit to width'
            Height='Fit to height'
            Shrink='Fit only large images'
        },
        [hashtable]$HelpText=@{
            Caption='Help'
            Close='Close'
            ZoomBody='Choose 10–500% or use the magnifiers. The four fit choices show the full raster, fit its width or height, or shrink only images larger than the window.'
            Navigation='Mouse and keyboard'
            Wheel='Hold Ctrl and turn the mouse wheel to zoom around the pointer.'
            Inspection='Coordinates and drop codes'
            OutputTitle='Connection › Output file'
            Display='Choose color, black dots, or QuadTone grayscale before saving the PRN.'
            Channels='Select the printer channels to inspect. Leaving them unchecked shows all dots in the PRN.'
            Passes='Separate print passes changes vertical offsets to show the dots in each print-head pass.'
        },
        [ValidateRange(0,255)][int]$MaxDropCode=0,[ValidateRange(0,65535)][int]$RasterDpiY=0,[hashtable]$Palette)

    Initialize-ViragePrnRaster
    $window=[Windows.Forms.Form]::new()
    $window.Name='ViragePrnPreview'
    $window.Text=$Title+' — '+[IO.Path]::GetFileName($Path)
    $window.StartPosition='CenterScreen'
    $window.Size=[Drawing.Size]::new(920,680)
    $window.MinimumSize=[Drawing.Size]::new(440,300)
    $window.ShowInTaskbar=$false
    $window.KeyPreview=$true
    $window.AutoScaleMode='Font'
    $window.Font=$Owner.Font
    if($Owner.Icon){$window.Icon=$Owner.Icon}

    $toolbar=[Windows.Forms.ToolStrip]::new()
    $toolbar.Dock='Top'
    $toolbar.GripStyle='Hidden'
    $zoomMenu=[Windows.Forms.ToolStripDropDownButton]::new('—')
    $zoomMenu.Enabled=$false
    $zoomMenu.AccessibleName=$ToolbarHints.Zoom
    $zoomMenu.ToolTipText=$ToolbarHints.Zoom
    [void]$toolbar.Items.Add($zoomMenu)
    foreach($percent in @(10,15,20,25,33,50,67,75,100,125,150,200,250,300,400,500)){
        $item=[Windows.Forms.ToolStripMenuItem]::new(('{0}%' -f $percent))
        $item.Tag=@{Scale=$percent/100.0; Mode=''}
        [void]$zoomMenu.DropDownItems.Add($item)
    }
    [void]$zoomMenu.DropDownItems.Add([Windows.Forms.ToolStripSeparator]::new())
    foreach($entry in @(@('Window',$FitText),@('Width',$ToolbarHints.Width),@('Height',$ToolbarHints.Height),@('Shrink',$ToolbarHints.Shrink))){
        $item=[Windows.Forms.ToolStripMenuItem]::new([string]$entry[1])
        $item.Tag=@{Scale=0; Mode=$entry[0]}
        [void]$zoomMenu.DropDownItems.Add($item)
    }
    $zoomIn=[Windows.Forms.ToolStripButton]::new()
    $zoomOut=[Windows.Forms.ToolStripButton]::new()
    $zoomInIcon=New-ViragePrnZoomIcon -Increase
    $zoomOutIcon=New-ViragePrnZoomIcon
    $zoomIn.Image=$zoomInIcon
    $zoomOut.Image=$zoomOutIcon
    $zoomIn.ToolTipText=$ToolbarHints.ZoomIn
    $zoomOut.ToolTipText=$ToolbarHints.ZoomOut
    $zoomIn.AccessibleName=$ToolbarHints.ZoomIn
    $zoomOut.AccessibleName=$ToolbarHints.ZoomOut
    $zoomIn.DisplayStyle='Image'
    $zoomOut.DisplayStyle='Image'
    $actual=[Windows.Forms.ToolStripButton]::new('1:1')
    $fit=[Windows.Forms.ToolStripButton]::new($FitText)
    $actual.ToolTipText=$ToolbarHints.Actual
    $fit.ToolTipText=$ToolbarHints.Fit
    foreach($button in @($zoomIn,$zoomOut,$actual,$fit)){
        $button.Enabled=$false
        [void]$toolbar.Items.Add($button)
    }
    [void]$toolbar.Items.Add([Windows.Forms.ToolStripSeparator]::new())
    $progress=[Windows.Forms.ToolStripProgressBar]::new()
    $progress.Style='Marquee'
    $status=[Windows.Forms.ToolStripLabel]::new()
    [void]$toolbar.Items.Add($progress)
    [void]$toolbar.Items.Add($status)
    $helpButton=[Windows.Forms.ToolStripButton]::new([string]$HelpText.Caption)
    $helpButton.Name='PrnPreviewHelp'
    $helpButton.Alignment='Right'
    $helpButton.ToolTipText=$HelpText.Caption+' (F1)'
    [void]$toolbar.Items.Add($helpButton)

    $viewportHost=[Windows.Forms.Panel]::new()
    $viewportHost.Dock='Fill'
    $viewportHost.BackColor=[Drawing.SystemColors]::AppWorkspace
    $view=[Virage.PrnViewport]::new()
    $view.BackColor=$viewportHost.BackColor
    $horizontal=[Windows.Forms.HScrollBar]::new()
    $vertical=[Windows.Forms.VScrollBar]::new()
    $horizontal.SmallChange=48
    $vertical.SmallChange=48
    $horizontal.Visible=$false
    $vertical.Visible=$false
    $errorLabel=[Windows.Forms.Label]::new()
    $errorLabel.Dock='Fill'
    $errorLabel.Visible=$false
    $errorLabel.BackColor=[Drawing.SystemColors]::Window
    $errorLabel.Padding=[Windows.Forms.Padding]::new(12)
    $viewportHost.Controls.AddRange([Windows.Forms.Control[]]@($view,$horizontal,$vertical,$errorLabel))
    $inspection=[Windows.Forms.FlowLayoutPanel]::new()
    $inspection.Dock='Bottom'
    $inspection.FlowDirection='TopDown'
    $inspection.WrapContents=$false
    $inspection.AutoSize=$true
    $inspection.AutoSizeMode='GrowAndShrink'
    $inspection.Padding=[Windows.Forms.Padding]::new(6,3,6,3)
    $pixelRow=[Windows.Forms.FlowLayoutPanel]::new()
    $pixelRow.AutoSize=$true
    $pixelRow.AutoSizeMode='GrowAndShrink'
    $pixelRow.Margin=[Windows.Forms.Padding]::new(0)
    $pixelStatus=[Windows.Forms.Label]::new()
    $pixelStatus.AutoSize=$true
    $pixelStatus.Text=$StatusText.Pointer
    $pixelColor=[Windows.Forms.FlowLayoutPanel]::new()
    $pixelColor.AutoSize=$true
    $pixelColor.AutoSizeMode='GrowAndShrink'
    $pixelColor.WrapContents=$false
    $pixelColor.Margin=[Windows.Forms.Padding]::new(3,0,3,0)
    $pixelColor.Visible=$false
    $pixelSwatch=[Windows.Forms.Panel]::new()
    $pixelSwatch.Size=[Drawing.Size]::new(13,13)
    $pixelSwatch.Anchor=[Windows.Forms.AnchorStyles]::None
    $pixelSwatch.BorderStyle='FixedSingle'
    $pixelSwatch.Margin=[Windows.Forms.Padding]::new(0,0,4,2)
    $pixelRgb=[Windows.Forms.Label]::new()
    $pixelRgb.AutoSize=$true
    $pixelRgb.Margin=[Windows.Forms.Padding]::new(0)
    $pixelColor.Controls.AddRange([Windows.Forms.Control[]]@($pixelSwatch,$pixelRgb))
    $pixelDrops=[Windows.Forms.Label]::new()
    $pixelDrops.AutoSize=$true
    $pixelDrops.Visible=$false
    $pixelRow.Controls.AddRange([Windows.Forms.Control[]]@($pixelStatus,$pixelColor,$pixelDrops))
    $legend=[Windows.Forms.Label]::new()
    $legend.AutoSize=$true
    $legend.Text=$StatusText.Legend
    $selectionHint=[Windows.Forms.Label]::new()
    $selectionHint.AutoSize=$true
    $selectionHint.Text=$StatusText.Selection
    $inspection.Controls.AddRange([Windows.Forms.Control[]]@($pixelRow,$legend,$selectionHint))
    $wrapStatus={
        param($sender,$eventArgs)
        $width=[math]::Max(1,$sender.ClientSize.Width-18)
        foreach($label in @($sender.Controls)+@($sender.Controls[0].Controls[0],$sender.Controls[0].Controls[2])){
            if($label.MaximumSize.Width -ne $width){$label.MaximumSize=[Drawing.Size]::new($width,0)}
        }
    }
    $inspection.Add_SizeChanged($wrapStatus)
    $window.Controls.Add($viewportHost)
    $window.Controls.Add($inspection)
    $window.Controls.Add($toolbar)

    $timer=[Windows.Forms.Timer]::new()
    $timer.Interval=80
    $tempBase=Join-Path ([IO.Path]::GetTempPath()) ('VirageRIP-'+[guid]::NewGuid().ToString('N'))
    $channelNames=@{}
    foreach($channel in $ChannelMap){if($null -ne $channel.Index){$channelNames[[int]$channel.Index]=$channel.Name}}
    $preview=@{
        Window=$window; Host=$viewportHost; View=$view; Horizontal=$horizontal; Vertical=$vertical
        Fit=$fit; Actual=$actual; ZoomIn=$zoomIn; ZoomOut=$zoomOut; ZoomMenu=$zoomMenu; ZoomIcons=@($zoomInIcon,$zoomOutIcon)
        Progress=$progress; Status=$status; ErrorLabel=$errorLabel
        Toolbar=$toolbar; Legend=$legend; SelectionHint=$selectionHint; Palette=$null
        PreviewTitle=$Title; ToolbarHints=$ToolbarHints; HelpText=$HelpText
        FitMode='Window'; Scale=1.0; ImageSize=[Drawing.Size]::Empty; PanX=0; PanY=0
        Drag=$null; Selection=[Drawing.Rectangle]::Empty; Input=$null
        Timer=$timer; Path=($tempBase+'.ppm'); DropPath=($tempBase+'.vrd')
        DropMap=$null; DropLabels=@(); ChannelNames=$channelNames
        Pixel=[Drawing.Point]::new(-1,-1); PixelStatus=$pixelStatus; StatusText=$StatusText
        PixelColor=$pixelColor; PixelSwatch=$pixelSwatch; PixelRgb=$pixelRgb; PixelDrops=$pixelDrops
        PixelScaleX=1.0; PixelScaleY=1.0
        ViewTurned=([bool]$ViewTurned -and -not $Unweave); ViewPixels=[Drawing.Size]::Empty
        ErrorPrefix=$ErrorPrefix
        Decoder=$null; DecoderErrors=$null; Loading=$null; Raster=$null
        Cancellation=[Threading.CancellationTokenSource]::new()
    }
    $window.Tag=$preview
    $timer.Tag=$preview
    $view.Tag=$preview
    $viewportHost.Tag=$preview
    $horizontal.Tag=$view
    $vertical.Tag=$view
    $zoomIn.Tag=1
    $zoomOut.Tag=-1
    $fit.Tag=0.0
    $actual.Tag=1.0
    $stepZoom={
        param($sender,$eventArgs)
        $preview=$sender.Owner.FindForm().Tag
        $center=[Drawing.Point]::new(($preview.View.Width -shr 1),($preview.View.Height -shr 1))
        Step-ViragePrnZoom $preview $sender.Tag $center
    }
    $changeScale={
        param($sender,$eventArgs)
        $preview=$sender.Owner.FindForm().Tag
        $center=[Drawing.Point]::new(($preview.View.Width -shr 1),($preview.View.Height -shr 1))
        Set-ViragePrnZoom $preview $sender.Tag $center
    }
    $zoomIn.Add_Click($stepZoom)
    $zoomOut.Add_Click($stepZoom)
    $fit.Add_Click($changeScale)
    $actual.Add_Click($changeScale)
    $helpButton.Add_Click({
        param($sender,$eventArgs)
        Show-ViragePrnPreviewHelp ($sender.Owner.FindForm().Tag)
    })
    $zoomMenu.Add_DropDownItemClicked({
        param($sender,$eventArgs)
        $choice=$eventArgs.ClickedItem.Tag
        if(-not $choice){return}
        $preview=$sender.Owner.FindForm().Tag
        $center=[Drawing.Point]::new(($preview.View.Width -shr 1),($preview.View.Height -shr 1))
        Set-ViragePrnZoom $preview $choice.Scale $center $choice.Mode
    })
    $viewportHost.Add_SizeChanged({param($sender,$eventArgs) Update-ViragePrnViewport $sender.Tag})
    $invalidate={
        param($sender,$eventArgs)
        $view=$sender.Tag
        $view.Invalidate()
        Update-ViragePrnPixelStatus $view.Tag ($view.PointToClient([Windows.Forms.Cursor]::Position))
    }
    $horizontal.Add_ValueChanged($invalidate)
    $vertical.Add_ValueChanged($invalidate)
    $view.Add_Paint({
        param($sender,$eventArgs)
        $preview=$sender.Tag
        if($preview.Raster){
            $image=[Drawing.Rectangle]::new((Get-ViragePrnImageOrigin $preview),$preview.ImageSize)
            $preview.Raster.Paint($eventArgs.Graphics,$image,$eventArgs.ClipRectangle,$preview.ViewTurned)
            $bounds=Get-ViragePrnSelectionBounds $preview
            if($bounds.Width -gt 1 -and $bounds.Height -gt 1){
                $eventArgs.Graphics.DrawRectangle([Drawing.Pens]::Black,$bounds)
                $bounds.Inflate(-1,-1)
                $eventArgs.Graphics.DrawRectangle([Drawing.Pens]::White,$bounds)
            }
        }
    })
    $view.Add_MouseDown({
        param($sender,$eventArgs)
        $preview=$sender.Tag
        if(-not $preview.Raster -or $preview.Drag){return}
        if($eventArgs.Button -eq 'Right'){
            $preview.Selection=[Drawing.Rectangle]::Empty
            $sender.Invalidate()
            Update-ViragePrnCursor $preview $eventArgs.Location
            return
        }
        $pan=$eventArgs.Button -eq 'Middle' -or
            ($eventArgs.Button -eq 'Left' -and $preview.Input.IsSpaceDown)
        if($pan){
            $preview.Drag=@{Kind='Pan'; Button=$eventArgs.Button; Start=$eventArgs.Location
                X=if($preview.Horizontal.Visible){$preview.Horizontal.Value}else{$preview.PanX}
                Y=if($preview.Vertical.Visible){$preview.Vertical.Value}else{$preview.PanY}
            }
        }elseif($eventArgs.Button -eq 'Left'){
            $image=[Drawing.Rectangle]::new((Get-ViragePrnImageOrigin $preview),$preview.ImageSize)
            if(-not $image.Contains($eventArgs.Location)){
                $preview.Selection=[Drawing.Rectangle]::Empty
                $sender.Invalidate()
                return
            }
            $preview.Drag=@{Kind='Selection'; Button=$eventArgs.Button; Start=$eventArgs.Location; Moved=$false}
        }else{return}
        [void]$sender.Focus()
        $sender.Capture=$true
        Update-ViragePrnCursor $preview $eventArgs.Location
    })
    $view.Add_MouseMove({
        param($sender,$eventArgs)
        $preview=$sender.Tag
        $drag=$preview.Drag
        if($drag){
            if($drag.Kind -eq 'Selection' -and -not $drag.Moved -and $preview.Input.IsSpaceDown){
                $drag.Kind='Pan'
                $drag.X=if($preview.Horizontal.Visible){$preview.Horizontal.Value}else{$preview.PanX}
                $drag.Y=if($preview.Vertical.Visible){$preview.Vertical.Value}else{$preview.PanY}
            }
            if($drag.Kind -eq 'Pan'){
                Set-ViragePrnScroll $preview ($drag.X+$drag.Start.X-$eventArgs.X) ($drag.Y+$drag.Start.Y-$eventArgs.Y) -Pan
            }else{
                $size=[Windows.Forms.SystemInformation]::DragSize
                if($drag.Moved -or [math]::Abs($drag.Start.X-$eventArgs.X) -ge ($size.Width/2) -or
                    [math]::Abs($drag.Start.Y-$eventArgs.Y) -ge ($size.Height/2)){
                    $drag.Moved=$true
                    Set-ViragePrnSelection $preview $drag.Start $eventArgs.Location
                }
            }
        }
        Update-ViragePrnCursor $preview $eventArgs.Location
        Update-ViragePrnPixelStatus $preview $eventArgs.Location
    })
    $view.Add_MouseLeave({
        param($sender,$eventArgs)
        Update-ViragePrnPixelStatus $sender.Tag ([Drawing.Point]::new(-1,-1))
    })
    $view.Add_MouseUp({
        param($sender,$eventArgs)
        $preview=$sender.Tag
        $drag=$preview.Drag
        if(-not $drag -or $eventArgs.Button -ne $drag.Button){return}
        $preview.Drag=$null
        $sender.Capture=$false
        if($drag.Kind -eq 'Selection'){
            $size=[Windows.Forms.SystemInformation]::DragSize
            if($drag.Moved -or [math]::Abs($drag.Start.X-$eventArgs.X) -ge ($size.Width/2) -or
                [math]::Abs($drag.Start.Y-$eventArgs.Y) -ge ($size.Height/2)){
                Set-ViragePrnSelection $preview $drag.Start $eventArgs.Location
            }elseif((Get-ViragePrnSelectionBounds $preview).Contains($eventArgs.Location)){
                Zoom-ViragePrnSelection $preview
            }else{
                $preview.Selection=[Drawing.Rectangle]::Empty
                $sender.Invalidate()
            }
        }
        Update-ViragePrnCursor $preview $eventArgs.Location
        Update-ViragePrnPixelStatus $preview $eventArgs.Location
    })
    $view.Add_MouseCaptureChanged({
        param($sender,$eventArgs)
        $preview=$sender.Tag
        if($sender.Capture -or -not $preview.Drag){return}
        if($preview.Drag.Kind -eq 'Selection' -and $preview.Drag.Moved){
            $preview.Selection=[Drawing.Rectangle]::Empty
            $sender.Invalidate()
        }
        $preview.Drag=$null
        Update-ViragePrnCursor $preview ($sender.PointToClient([Windows.Forms.Cursor]::Position))
    })
    $window.Add_KeyDown({
        param($sender,$eventArgs)
        $preview=$sender.Tag
        if($eventArgs.KeyCode -eq 'F1'){
            $eventArgs.SuppressKeyPress=$true
            Show-ViragePrnPreviewHelp $preview
            return
        }
        if($eventArgs.KeyCode -eq 'Escape' -and ($preview.Drag -or -not $preview.Selection.IsEmpty)){
            $preview.Drag=$null
            $preview.View.Capture=$false
            $preview.Selection=[Drawing.Rectangle]::Empty
            $preview.View.Invalidate()
            $eventArgs.SuppressKeyPress=$true
        }else{return}
        Update-ViragePrnCursor $preview ($preview.View.PointToClient([Windows.Forms.Cursor]::Position))
    })
    $wheel={
        param($sender,$eventArgs)
        if($eventArgs -is [Windows.Forms.HandledMouseEventArgs] -and $eventArgs.Handled){return}
        $preview=$sender.Tag
        if(-not $preview.Raster){return}
        $point=$preview.View.PointToClient($sender.PointToScreen($eventArgs.Location))
        if(-not $preview.View.ClientRectangle.Contains($point)){return}
        $steps=$eventArgs.Delta/[double][Windows.Forms.SystemInformation]::MouseWheelScrollDelta
        if([Windows.Forms.Control]::ModifierKeys -band [Windows.Forms.Keys]::Control){
            Step-ViragePrnZoom $preview $steps $point
        }elseif($preview.Vertical.Visible){
            Set-ViragePrnScroll $preview $preview.Horizontal.Value ($preview.Vertical.Value-144*$steps)
        }elseif($preview.Horizontal.Visible){
            Set-ViragePrnScroll $preview ($preview.Horizontal.Value-144*$steps) 0
        }
        if($eventArgs -is [Windows.Forms.HandledMouseEventArgs]){$eventArgs.Handled=$true}
    }
    $view.Add_MouseWheel($wheel)
    $window.Add_MouseWheel($wheel)
    Update-ViragePrnViewport $preview
    $timer.Add_Tick({
        param($sender,$eventArgs)
        $preview=$sender.Tag
        try {
            if($preview.Decoder){
                if(-not $preview.Decoder.HasExited -or -not $preview.DecoderErrors.IsCompleted){return}
                $decoderStatus=$preview.DecoderErrors.GetAwaiter().GetResult()
                if($preview.Decoder.ExitCode -ne 0){
                    throw $decoderStatus.Trim()
                }
                if($decoderStatus -match '(?m)^Dot grid DPI: ([1-9][0-9]*)/([1-9][0-9]*) x ([1-9][0-9]*)\r?$'){
                    # Each decoded column spans one or more horizontal printer units.
                    $dpiX=[double]$Matches[1]/[double]$Matches[2]
                    $dpiY=[double]$Matches[3]
                    $gridDpi=[math]::Max($dpiX,$dpiY)
                    $preview.PixelScaleX=$gridDpi/$dpiX
                    $preview.PixelScaleY=$gridDpi/$dpiY
                }
                $preview.Decoder.Dispose()
                $preview.Decoder=$null
                $preview.Loading=[Virage.PrnRaster]::LoadAsync($preview.Path,$preview.Cancellation.Token)
            }
            if(-not $preview.Loading.IsCompleted){return}
            $preview.Raster=$preview.Loading.GetAwaiter().GetResult()
            $preview.Loading=$null
            if($preview.ViewTurned){
                $preview.ViewPixels=[Drawing.Size]::new($preview.Raster.Height,$preview.Raster.Width)
                $preview.PixelScaleX,$preview.PixelScaleY=$preview.PixelScaleY,$preview.PixelScaleX
            }else{
                $preview.ViewPixels=[Drawing.Size]::new($preview.Raster.Width,$preview.Raster.Height)
            }
            if([IO.File]::Exists($preview.DropPath)){
                try {
                    $preview.DropMap=[Virage.PrnDropMap]::new($preview.DropPath,$preview.Raster.Width,$preview.Raster.Height)
                    $preview.DropLabels=@(foreach($index in $preview.DropMap.Channels){
                        if($preview.ChannelNames.ContainsKey($index)){$preview.ChannelNames[$index]}else{'#'+$index}
                    })
                } catch {
                    $preview.DropMap=$null
                }
            }
            Update-ViragePrnViewport $preview
        } catch {
            $preview.ErrorLabel.Text=$preview.ErrorPrefix+$_.Exception.Message
            $preview.ErrorLabel.Visible=$true
            $preview.ErrorLabel.BringToFront()
        }
        $sender.Stop()
        $preview.Progress.Visible=$false
    })
    $window.Add_Disposed({
        param($sender,$eventArgs)
        $preview=$sender.Tag
        $preview.Timer.Dispose()
        if($preview.Input){$preview.Input.Dispose()}
        foreach($icon in $preview.ZoomIcons){$icon.Dispose()}
        $preview.Cancellation.Cancel()
        $preview.Cancellation.Dispose()
        if($preview.Decoder){
            try {
                if(-not $preview.Decoder.HasExited){
                    try{$preview.Decoder.Kill()}catch [InvalidOperationException]{}
                    $preview.Decoder.WaitForExit()
                }
            }finally{$preview.Decoder.Dispose()}
        }
        if($preview.Loading){[Virage.PrnRaster]::DisposeWhenLoaded($preview.Loading)}
        if($preview.Raster){$preview.Raster.Dispose()}
        if($preview.DropMap){$preview.DropMap.Dispose()}
        foreach($temp in @($preview.Path,$preview.DropPath)){
            try{[IO.File]::Delete($temp)}catch [IO.IOException]{}catch [UnauthorizedAccessException]{}
        }
    })

    try {
        $arguments=@()
        switch($ColorMode){
            'Black'{$arguments+='-b'}
            'QuadTone'{$arguments+='-Q'}
        }
        if($Channels.Count){
            $mask=0
            foreach($channel in $Channels){$mask=$mask -bor (1 -shl $channel)}
            $arguments+=@('-m',$mask.ToString('X5'))
        }
        if($Unweave){$arguments+='-u'}
        $help=Invoke-VirageQuery $RuntimeDirectory 'virage-unprint.exe' @('--help')
        if($help.Error.Contains('--drop-map') -or $help.Output.Contains('--drop-map')){
            $arguments+=@('--drop-map',$preview.DropPath)
        }
        if($MaxDropCode -and ($help.Error.Contains('--max-drop-code') -or $help.Output.Contains('--max-drop-code'))){
            $arguments+=@('--max-drop-code',[string]$MaxDropCode)
        }
        if($RasterDpiY -and -not $Unweave -and ($help.Error.Contains('--raster-dpi-y') -or $help.Output.Contains('--raster-dpi-y'))){
            $arguments+=@('--raster-dpi-y',[string]$RasterDpiY)
        }
        $preview.Decoder=New-VirageProcess (Join-Path $RuntimeDirectory 'virage-unprint.exe') ($arguments+@($Path,$preview.Path)) $RuntimeDirectory
        $preview.DecoderErrors=$preview.Decoder.StandardError.ReadToEndAsync()
        [void]$preview.Decoder.StandardOutput.ReadToEndAsync()
        $preview.Input=[Virage.PrnInput]::new($window,$view)
        $preview.Input.add_SpaceChanged({
            param($sender,$eventArgs)
            $preview=$sender.Tag
            $position=$sender.PointToClient([Windows.Forms.Cursor]::Position)
            if($sender.ClientRectangle.Contains($position)){
                Update-ViragePrnCursor $preview $position
            }
        })
        if($Palette){Set-ViragePrnPreviewTheme $window $Palette}
        $window.ActiveControl=$view
        $window.Show($Owner)
        $timer.Start()
    } catch {
        $window.Dispose()
        throw
    }
}

Export-ModuleMember -Function Show-ViragePrnPreview,Set-ViragePrnPreviewTheme
