#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$OwnerId,
    [Parameter(Mandatory)][long]$OwnerStartUtcTicks,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][ValidatePattern('^v12-[a-z-]+-(?:preview|timeout-\d+)$')][string]$Prefix,
    [string]$PreviewInfo
)

$ErrorActionPreference = 'Stop'
$proc = Get-Process -Id $OwnerId
try {
    if ($proc.StartTime.ToUniversalTime().Ticks -ne $OwnerStartUtcTicks) { throw 'Diagnostic PID no longer belongs to the launched V12 process.' }
    $null = $proc.Handle
    Add-Type -ReferencedAssemblies 'System.Drawing' -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

public static class V12WindowCapture
{
    private delegate bool EnumCallback(IntPtr window, IntPtr state);

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect
    {
        public int Left, Top, Right, Bottom;
    }

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumCallback callback, IntPtr state);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(IntPtr window, out Rect bounds);

    [DllImport("user32.dll")]
    private static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);

    [DllImport("user32.dll")]
    private static extern IntPtr GetAncestor(IntPtr window, uint flags);

    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(IntPtr window);

    [DllImport("user32.dll")]
    private static extern IntPtr GetWindowDpiAwarenessContext(IntPtr window);

    [DllImport("user32.dll")]
    private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);

    [DllImport("user32.dll")]
    private static extern bool PostMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);

    private static bool OwnsVisibleWindow(IntPtr window, uint owner)
    {
        uint pid;
        return GetWindowThreadProcessId(window, out pid) != 0 && pid == owner && IsWindowVisible(window);
    }

    private static Bitmap Capture(IntPtr window, uint owner, uint flags, out Rect bounds)
    {
        bounds = new Rect();
        if (!OwnsVisibleWindow(window, owner) || !GetWindowRect(window, out bounds)) return null;
        int width = bounds.Right - bounds.Left, height = bounds.Bottom - bounds.Top;
        if (width <= 0 || height <= 0 || width > 8192 || height > 8192) return null;
        var image = new Bitmap(width, height, PixelFormat.Format32bppRgb);
        try
        {
            using (var graphics = Graphics.FromImage(image))
            {
                var dc = graphics.GetHdc();
                try { if (PrintWindow(window, dc, flags)) return image; }
                finally { graphics.ReleaseHdc(dc); }
            }
        }
        catch { image.Dispose(); throw; }
        image.Dispose();
        return null;
    }

    public static Rectangle FindPage(int width, int height, int expectedWidth, int expectedHeight, Func<int, int, int> rgb)
    {
        const int empty = 0xff00ff, paper = 0xffffff;
        int left = width, top = height, right = -1, bottom = -1;
        for (int y = 0; y < height; y++)
            for (int x = 0; x < width; x++)
                if (rgb(x, y) == empty)
                {
                    left = Math.Min(left, x); right = Math.Max(right, x);
                    top = Math.Min(top, y); bottom = Math.Max(bottom, y);
                }

        if (left >= right || top >= bottom) return Rectangle.Empty;
        int x1 = width, y1 = height, x2 = -1, y2 = -1;
        for (int y = top + 1; y < bottom; y++)
            for (int x = left + 1; x < right; x++)
                if (rgb(x, y) == paper)
                {
                    x1 = Math.Min(x1, x); x2 = Math.Max(x2, x);
                    y1 = Math.Min(y1, y); y2 = Math.Max(y2, y);
                }
        if (x1 > x2 || y1 > y2 || Math.Abs(x2 - x1 + 1 - expectedWidth) > 3 ||
            Math.Abs(y2 - y1 + 1 - expectedHeight) > 3) return Rectangle.Empty;

        bool ink = false;
        for (int y = y1; y <= y2; y++)
            for (int x = x1; x <= x2; x++)
            {
                int pixel = rgb(x, y);
                if (pixel == empty) return Rectangle.Empty;
                if (pixel != paper) ink = true;
            }
        return ink ? Rectangle.FromLTRB(x1, y1, x2 + 1, y2 + 1) : Rectangle.Empty;
    }

    private static bool SavePreviewPage(Bitmap control, int width, int height, uint dpi, string basename)
    {
        control.Save(basename + "-control.png", ImageFormat.Png);
        var page = FindPage(control.Width, control.Height, width, height,
            (x, y) => control.GetPixel(x, y).ToArgb() & 0xffffff);
        if (page.IsEmpty) return false;
        using (var image = control.Clone(page, PixelFormat.Format32bppRgb))
        {
            image.SetResolution(dpi, dpi);
            image.Save(basename + "-page.png", ImageFormat.Png);
        }
        Console.WriteLine("VSPrinter page: {0} x {1} pixels at {2} DPI and 100% zoom.", page.Width, page.Height, dpi);
        return true;
    }

    public static void SavePreview(uint owner, long hwnd, int twipWidth, int twipHeight, string basename)
    {
        var window = new IntPtr(hwnd);
        if (!OwnsVisibleWindow(window, owner))
            throw new InvalidOperationException("The VSPrinter window is not visible or does not belong to the launched V12 process.");
        var root = GetAncestor(window, 2); // GA_ROOT
        if (!OwnsVisibleWindow(root, owner))
            throw new InvalidOperationException("The VSPrinter top-level window is not owned and visible.");
        uint dpi = GetDpiForWindow(window);
        var previousContext = SetThreadDpiAwarenessContext(GetWindowDpiAwarenessContext(window));
        if (dpi == 0 || previousContext == IntPtr.Zero)
            throw new InvalidOperationException("Could not establish the VSPrinter window DPI.");
        try
        {
            int width = (int)Math.Round(twipWidth * (double)dpi / 1440);
            int height = (int)Math.Round(twipHeight * (double)dpi / 1440);
            Console.WriteLine("VSPrinter expected page: {0} x {1} pixels at {2} DPI.", width, height, dpi);
            for (int attempt = 0; attempt < 3; attempt++)
            {
                foreach (uint flags in new uint[] { 0, 2 })
                {
                    Rect controlBounds;
                    using (var control = Capture(window, owner, flags, out controlBounds))
                        if (control != null && SavePreviewPage(control, width, height, dpi, basename))
                        {
                            if (OwnsVisibleWindow(root, owner)) PostMessage(root, 0x0010, IntPtr.Zero, IntPtr.Zero);
                            return;
                        }
                    Rect dialogBounds;
                    using (var dialog = Capture(root, owner, flags, out dialogBounds))
                    {
                        var crop = Rectangle.FromLTRB(controlBounds.Left - dialogBounds.Left, controlBounds.Top - dialogBounds.Top,
                            controlBounds.Right - dialogBounds.Left, controlBounds.Bottom - dialogBounds.Top);
                        if (dialog == null || crop.Width <= 0 || crop.Height <= 0 ||
                            !new Rectangle(0, 0, dialog.Width, dialog.Height).Contains(crop)) continue;
                        using (var control = dialog.Clone(crop, PixelFormat.Format32bppRgb))
                            if (SavePreviewPage(control, width, height, dpi, basename))
                            {
                                if (OwnsVisibleWindow(root, owner)) PostMessage(root, 0x0010, IntPtr.Zero, IntPtr.Zero);
                                return;
                            }
                    }
                }
                Thread.Sleep(300);
            }
            throw new InvalidOperationException("PrintWindow did not capture a complete, nonblank VSPrinter page at the expected size.");
        }
        finally { SetThreadDpiAwarenessContext(previousContext); }
    }

    public static void Save(uint owner, string directory, string prefix)
    {
        var windows = new List<IntPtr>();
        if (!EnumWindows(delegate(IntPtr window, IntPtr state) {
            if (OwnsVisibleWindow(window, owner)) windows.Add(window);
            return true;
        }, IntPtr.Zero))
            throw new InvalidOperationException("EnumWindows failed.");

        Console.WriteLine("PID {0}: {1} visible top-level window(s).", owner, windows.Count);
        Parallel.ForEach(windows, window => {
            Rect bounds;
            if (!OwnsVisibleWindow(window, owner) || !GetWindowRect(window, out bounds)) return;
            var width = bounds.Right - bounds.Left;
            var height = bounds.Bottom - bounds.Top;
            if (width <= 0 || height <= 0 || width > 16384 || height > 16384) return;
            var filename = prefix + "-" + window.ToInt64().ToString("x") + ".png";
            Console.WriteLine("PrintWindow: {0} ({1}x{2})", filename, width, height);
            using (var image = new Bitmap(width, height, PixelFormat.Format32bppRgb))
            {
                bool success;
                using (var graphics = Graphics.FromImage(image))
                {
                    var dc = graphics.GetHdc();
                    try { success = PrintWindow(window, dc, 0); }
                    finally { graphics.ReleaseHdc(dc); }
                }
                if (success)
                {
                    image.Save(Path.Combine(directory, filename), ImageFormat.Png);
                    Console.WriteLine("Saved: {0}", filename);
                }
                else Console.WriteLine("PrintWindow returned false for {0}.", filename);
            }
        });
    }
}
'@
    if (-not $proc.HasExited) {
        if ($PreviewInfo) {
            $info = @(Get-Content -LiteralPath $PreviewInfo)
            if ($info.Count -ne 3 -or $info[0] -notmatch '^-?[1-9][0-9]*$' -or
                $info[1] -notmatch '^[1-9][0-9]*$' -or $info[2] -notmatch '^[1-9][0-9]*$') {
                throw 'Invalid VSPrinter preview window or page dimensions.'
            }
            [V12WindowCapture]::SavePreview($OwnerId, [long]$info[0], [int]$info[1], [int]$info[2], (Join-Path $OutputDirectory $Prefix))
        } else {
            [V12WindowCapture]::Save($OwnerId, $OutputDirectory, $Prefix)
        }
    }
} finally { $proc.Dispose() }
