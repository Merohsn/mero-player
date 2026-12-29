param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [Parameter(Mandatory=$true)][string]$Media,
  [Parameter(Mandatory=$true)][string]$Out,
  [int]$WaitSeconds = 25
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;
public static class Cap {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    public static Bitmap Grab(IntPtr hwnd) {
        RECT r; if (!GetWindowRect(hwnd, out r)) return null;
        int w = r.Right - r.Left, h = r.Bottom - r.Top;
        if (w <= 0 || h <= 0) return null;
        var bmp = new Bitmap(w, h);
        using (var g = Graphics.FromImage(bmp)) {
            IntPtr dc = g.GetHdc();
            PrintWindow(hwnd, dc, 2);
            g.ReleaseHdc(dc);
        }
        return bmp;
    }
}
"@ -ReferencedAssemblies System.Drawing

function Mean-Luma([System.Drawing.Bitmap]$bmp) {
  $sum = 0.0; $n = 0
  $stepX = [Math]::Max(1, [int]($bmp.Width / 64)); $stepY = [Math]::Max(1, [int]($bmp.Height / 64))
  for ($y = 0; $y -lt $bmp.Height; $y += $stepY) {
    for ($x = 0; $x -lt $bmp.Width; $x += $stepX) {
      $c = $bmp.GetPixel($x, $y); $sum += (0.2126*$c.R + 0.7152*$c.G + 0.0722*$c.B); $n++
    }
  }
  if ($n -eq 0) { return 0 }
  return [Math]::Round($sum / $n, 1)
}

if (-not (Test-Path -LiteralPath $Exe)) { throw "Player not installed at $Exe" }
$p = Start-Process -FilePath $Exe -ArgumentList ('"' + $Media + '"') -PassThru
for ($i = 0; $i -lt 40; $i++) {
  Start-Sleep -Seconds 1
  $p.Refresh()
  if ($p.HasExited) { throw "The player exited with code $($p.ExitCode) before opening a window." }
  if ($p.MainWindowHandle -ne 0) { break }
}
if ($p.MainWindowHandle -eq 0) { throw 'The player never opened a window.' }
Write-Output "window title: $($p.MainWindowTitle)"
[void][Cap]::ShowWindow($p.MainWindowHandle, 5)
[void][Cap]::SetForegroundWindow($p.MainWindowHandle)
Start-Sleep -Seconds $WaitSeconds
$p.Refresh()
if ($p.HasExited) { throw "The player exited with code $($p.ExitCode) while playing." }

$bmp = [Cap]::Grab($p.MainWindowHandle)
if (-not $bmp) { throw 'PrintWindow returned no bitmap.' }
$luma = Mean-Luma $bmp
Write-Output "printwindow $($bmp.Width)x$($bmp.Height) mean luma $luma"
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
if ($luma -lt 6) {
  $screen = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $shot = New-Object System.Drawing.Bitmap $screen.Width, $screen.Height
  $g = [System.Drawing.Graphics]::FromImage($shot)
  $g.CopyFromScreen($screen.X, $screen.Y, 0, 0, $shot.Size)
  $g.Dispose()
  $screenLuma = Mean-Luma $shot
  Write-Output "desktop fallback mean luma $screenLuma"
  if ($screenLuma -gt $luma) { $shot.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png) }
}
Write-Output "saved $Out"
