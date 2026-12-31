param(
  [Parameter(Mandatory=$true)][string]$SetupPath,
  [Parameter(Mandatory=$true)][string]$ExePath,
  [Parameter(Mandatory=$true)][string]$MediaPath,
  [Parameter(Mandatory=$true)][string]$OutDir
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;
public static class Grab3 {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags, int dx, int dy, uint data, IntPtr extra);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    public static void ClickAt(IntPtr hwnd, int x, int y) {
        RECT r; if (!GetWindowRect(hwnd, out r)) return;
        SetCursorPos(r.Left + x, r.Top + y);
        System.Threading.Thread.Sleep(150);
        mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
        System.Threading.Thread.Sleep(60);
        mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
    }
    public static void RightClickAt(IntPtr hwnd, int x, int y) {
        RECT r; if (!GetWindowRect(hwnd, out r)) return;
        SetCursorPos(r.Left + x, r.Top + y);
        System.Threading.Thread.Sleep(150);
        mouse_event(0x0008, 0, 0, 0, IntPtr.Zero);
        System.Threading.Thread.Sleep(60);
        mouse_event(0x0010, 0, 0, 0, IntPtr.Zero);
    }
    public static void Wiggle() {
        mouse_event(0x0001, 3, 2, 0, IntPtr.Zero);
        System.Threading.Thread.Sleep(60);
        mouse_event(0x0001, -3, -2, 0, IntPtr.Zero);
    }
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

function Grab-Window([int]$TargetId, [string]$Name) {
  $p = Get-Process -Id $TargetId -ErrorAction SilentlyContinue
  if (-not $p) { Write-Output "$Name : process gone"; return }
  $handle = [IntPtr]$p.MainWindowHandle
  if ($handle -eq [IntPtr]::Zero) { Write-Output "$Name : no window"; return }
  [void][Grab3]::ShowWindow($handle, 5)
  [void][Grab3]::SetForegroundWindow($handle)
  [void][Grab3]::Wiggle()
  Start-Sleep -Seconds 2
  $bmp = [Grab3]::Shot($handle)
  if (-not $bmp) { Write-Output "$Name : no bitmap"; return }
  $path = Join-Path $OutDir $Name
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  Write-Output "$Name : $($bmp.Width)x$($bmp.Height) title='$($p.MainWindowTitle)'"
}

function Wait-Window([int]$TargetId, [int]$Seconds) {
  for ($i = 0; $i -lt $Seconds; $i++) {
    Start-Sleep -Seconds 1
    $p = Get-Process -Id $TargetId -ErrorAction SilentlyContinue
    if (-not $p) { return $false }
    if ($p.MainWindowHandle -ne 0) { return $true }
  }
  return $false
}

# 1. the installer's own welcome page
$setupProc = Start-Process -FilePath $SetupPath -PassThru
$setupId = $setupProc.Id
if (Wait-Window $setupId 30) {
  Start-Sleep -Seconds 4
  Grab-Window $setupId 'installer.png'
} else { Write-Output 'installer : never opened a window' }
Stop-Process -Id $setupId -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3

# 2. silent install, then the player with its controls showing
Start-Process -FilePath $SetupPath -ArgumentList '/S' -Wait
if (-not (Test-Path -LiteralPath $ExePath)) { throw "Player not installed at $ExePath" }
$appProc = Start-Process -FilePath $ExePath -ArgumentList ('"' + $MediaPath + '"') -PassThru
$appId = $appProc.Id
if (-not (Wait-Window $appId 40)) { throw 'The player never opened a window.' }
Start-Sleep -Seconds 6
Grab-Window $appId 'player-controls.png'

# 2b. the context menu over the video, the state he complained about
$playerProc = Get-Process -Id $appId
if ($playerProc.MainWindowHandle -ne 0) {
  [void][Grab3]::RightClickAt([IntPtr]$playerProc.MainWindowHandle, 300, 200)
  Start-Sleep -Seconds 3
  Grab-Window $appId 'menu.png'
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
  Start-Sleep -Seconds 1
}

# 3. the settings window, which carries the About panel
[void][Grab3]::SetForegroundWindow([IntPtr]$appProc.MainWindowHandle)
[System.Windows.Forms.SendKeys]::SendWait('^,')
Start-Sleep -Seconds 5
Grab-Window $appId 'settings.png'

# 3.0 the Sound page: the equaliser, presets and effects
$settingsProc = Get-Process -Id $appId
if ($settingsProc.MainWindowHandle -ne 0) {
  [void][Grab3]::ClickAt([IntPtr]$settingsProc.MainWindowHandle, 78, 184)   # Sound
  Start-Sleep -Seconds 4
  Grab-Window $appId 'sound.png'
  [void][Grab3]::ClickAt([IntPtr]$settingsProc.MainWindowHandle, 78, 112)   # back to Appearance
  Start-Sleep -Seconds 2
}

# 3a. his own state: light theme with the green accent, then the menu over video
$settingsProc = Get-Process -Id $appId
if ($settingsProc.MainWindowHandle -ne 0) {
  [void][Grab3]::ClickAt([IntPtr]$settingsProc.MainWindowHandle, 508, 365)   # Studio Light card
  Start-Sleep -Seconds 2
  [void][Grab3]::ClickAt([IntPtr]$settingsProc.MainWindowHandle, 378, 672)   # green accent swatch
  Start-Sleep -Seconds 3
  Grab-Window $appId 'appearance-light.png'
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
  Start-Sleep -Seconds 2
  $playerProc = Get-Process -Id $appId
  if ($playerProc.MainWindowHandle -ne 0) {
    [void][Grab3]::RightClickAt([IntPtr]$playerProc.MainWindowHandle, 300, 200)
    Start-Sleep -Seconds 3
    Grab-Window $appId 'menu-light.png'
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    Start-Sleep -Seconds 1
    [System.Windows.Forms.SendKeys]::SendWait('^,')
    Start-Sleep -Seconds 3
  }
}

# 3b. the About page inside the settings sidebar (System group, last entry)
$settingsProc = Get-Process -Id $appId
if ($settingsProc.MainWindowHandle -ne 0) {
  [void][Grab3]::ClickAt([IntPtr]$settingsProc.MainWindowHandle, 78, 670)
  Start-Sleep -Seconds 4
  Grab-Window $appId 'about.png'
}
Get-Process -Id $appId | ForEach-Object { Write-Output "player window title: $($_.MainWindowTitle)" }

# 4. the icon resources inside the shipped executable, at several sizes
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class IconPick {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    public static extern uint PrivateExtractIcons(string file, int index, int cx, int cy, IntPtr[] icons, uint[] ids, uint count, uint flags);
    [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr icon);
}
"@
foreach ($size in 16, 48, 256) {
  $handles = New-Object IntPtr[] 1
  $ids = New-Object uint32[] 1
  $got = [IconPick]::PrivateExtractIcons($ExePath, 0, $size, $size, $handles, $ids, 1, 0)
  if ($got -ge 1 -and $handles[0] -ne [IntPtr]::Zero) {
    $ico = [System.Drawing.Icon]::FromHandle($handles[0])
    $bmp = $ico.ToBitmap()
    $bmp.Save((Join-Path $OutDir ("exe-icon-$size.png")), [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Output ("exe-icon-$size.png : {0}x{1} from the shipped exe" -f $bmp.Width, $bmp.Height)
    [void][IconPick]::DestroyIcon($handles[0])
  } else { Write-Output "exe-icon-$size.png : nothing extracted" }
}
$assoc = [System.Drawing.Icon]::ExtractAssociatedIcon($ExePath)
$assoc.ToBitmap().Save((Join-Path $OutDir 'icon-installed.png'), [System.Drawing.Imaging.ImageFormat]::Png)
Write-Output 'icon-installed.png written'
