param(
  [Parameter(Mandatory=$true)][string]$Setup,
  [Parameter(Mandatory=$true)][string]$Exe,
  [Parameter(Mandatory=$true)][string]$Media,
  [Parameter(Mandatory=$true)][string]$OutDir
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;
public static class Grab2 {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    public static Bitmap Shot(IntPtr hwnd) {
        RECT r; if (!GetWindowRect(hwnd, out r)) return null;
        int w = r.Right - r.Left, h = r.Bottom - r.Top;
        if (w <= 0 || h <= 0) return null;
        var bmp = new Bitmap(w, h);
        using (var g = Graphics.FromImage(bmp)) {
            IntPtr dc = g.GetHdc(); PrintWindow(hwnd, dc, 2); g.ReleaseHdc(dc);
        }
        return bmp;
    }
}
"@ -ReferencedAssemblies System.Drawing

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function Save-Shot($proc, $name) {
  $proc.Refresh()
  if ($proc.MainWindowHandle -eq 0) { Write-Output "no window for $name"; return $false }
  [void][Grab2]::ShowWindow($proc.MainWindowHandle, 5)
  [void][Grab2]::SetForegroundWindow($proc.MainWindowHandle)
  Start-Sleep -Seconds 2
  $bmp = [Grab2]::Shot($proc.MainWindowHandle)
  if (-not $bmp) { Write-Output "no bitmap for $name"; return $false }
  $bmp.Save((Join-Path $OutDir $name), [System.Drawing.Imaging.ImageFormat]::Png)
  Write-Output "$name $($bmp.Width)x$($bmp.Height) title='$($proc.MainWindowTitle)'"
  return $true
}

# 1. the installer's own first page
$setup = Start-Process -FilePath $Setup -PassThru
for ($i = 0; $i -lt 30; $i++) { Start-Sleep -Milliseconds 500; $setup.Refresh(); if ($setup.MainWindowHandle -ne 0) { break } }
Start-Sleep -Seconds 4
Save-Shot $setup 'installer.png' | Out-Null
Stop-Process -Id $setup.Id -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2

# 2. silent install, then the player with its controls showing
Start-Process -FilePath $Setup -ArgumentList '/S' -Wait
if (-not (Test-Path -LiteralPath $Exe)) { throw "Player not installed at $Exe" }
$app = Start-Process -FilePath $Exe -ArgumentList ('"' + $Media + '"') -PassThru
for ($i = 0; $i -lt 40; $i++) { Start-Sleep -Seconds 1; $app.Refresh(); if ($app.MainWindowHandle -ne 0) { break } }
Start-Sleep -Seconds 6
$app.Refresh()
[void][Grab2]::SetCursorPos(500, 300)
Start-Sleep -Seconds 3
Save-Shot $app 'player-controls.png' | Out-Null

# 3. the settings window, which carries the About panel
Add-Type -AssemblyName System.Windows.Forms
[void][Grab2]::SetForegroundWindow($app.MainWindowHandle)
[System.Windows.Forms.SendKeys]::SendWait('^,')
Start-Sleep -Seconds 4
$windows = Get-Process -Id $app.Id | Select-Object -ExpandProperty MainWindowTitle
Write-Output "titles after Ctrl+comma: $windows"
Save-Shot $app 'settings.png' | Out-Null

# 4. the icon inside the installed executable
$icon = [System.Drawing.Icon]::ExtractAssociatedIcon($Exe)
$icon.ToBitmap().Save((Join-Path $OutDir 'icon-installed.png'), [System.Drawing.Imaging.ImageFormat]::Png)
Write-Output "icon-installed.png written"
