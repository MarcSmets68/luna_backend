#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$OwnerId,
    [Parameter(Mandatory)][long]$OwnerStartUtcTicks,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][ValidatePattern('^v12-[a-z-]+-timeout-\d+$')][string]$Prefix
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

    private static bool OwnsVisibleWindow(IntPtr window, uint owner)
    {
        uint pid;
        return GetWindowThreadProcessId(window, out pid) != 0 && pid == owner && IsWindowVisible(window);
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
    if (-not $proc.HasExited) { [V12WindowCapture]::Save($OwnerId, $OutputDirectory, $Prefix) }
} finally { $proc.Dispose() }
