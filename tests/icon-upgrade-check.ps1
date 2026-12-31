param(
  [Parameter(Mandatory=$true)][string]$SetupPath,
  [Parameter(Mandatory=$true)][string]$IconSource,
  [string]$InstallDir = "$env:LOCALAPPDATA\Programs\Mero Player",
  [string]$OutDir = "$env:GITHUB_WORKSPACE\branding",
  [string]$DecoyIcon = "$env:GITHUB_WORKSPACE\apps\desktop\native\icons\plugin.ico"
)
# Proves the upgrade path replaces the shortcut icon instead of keeping the one
# from the first install, then reads back what the Start-menu shortcut points at.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$shortcutIco = Join-Path $InstallDir 'mero-player-shortcut.ico'
$lnk = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Mero Player.lnk"

# Stand in for the icon file an older install left behind.
Copy-Item $DecoyIcon $shortcutIco -Force
$decoyHash = (Get-FileHash $shortcutIco).Hash
Write-Output "seeded previous icon: $decoyHash"

Start-Process -FilePath $SetupPath -ArgumentList '/S' -Wait
Start-Sleep -Seconds 3

if (-not (Test-Path $shortcutIco)) { throw 'The installer did not write the shortcut icon.' }
$installedHash = (Get-FileHash $shortcutIco).Hash
$expectedHash = (Get-FileHash $IconSource).Hash
Write-Output "after upgrade : $installedHash"
Write-Output "expected icon : $expectedHash"
Write-Output ("same as the shipped icon: " + ($installedHash -eq $expectedHash))
Write-Output ("still the previous icon: " + ($installedHash -eq $decoyHash))

if (Test-Path $lnk) {
  $shell = New-Object -ComObject WScript.Shell
  $sc = $shell.CreateShortcut($lnk)
  Write-Output "shortcut        : $lnk"
  Write-Output "  target        : $($sc.TargetPath)"
  Write-Output "  icon location : $($sc.IconLocation)"
  Write-Output "  working dir   : $($sc.WorkingDirectory)"
} else {
  Write-Output "no Start-menu shortcut found at $lnk"
}
Get-ChildItem "$env:APPDATA\Microsoft\Windows\Start Menu\Programs" -Filter '*Mero*' |
  ForEach-Object { Write-Output ("start menu entry: " + $_.FullName) }
Get-ChildItem $InstallDir | Select-Object Name, Length |
  ForEach-Object { Write-Output ("install dir    : {0} {1}" -f $_.Name, $_.Length) }

# Pull the shortcut icon out at the sizes Windows actually shows it.
$bytes = [System.IO.File]::ReadAllBytes($shortcutIco)
$count = [BitConverter]::ToUInt16($bytes, 4)
Write-Output "shortcut icon entries: $count"
foreach ($i in 0..($count - 1)) {
  $off = 6 + ($i * 16)
  $w = $bytes[$off]; if ($w -eq 0) { $w = 256 }
  $h = $bytes[$off + 1]; if ($h -eq 0) { $h = 256 }
  $size = [BitConverter]::ToUInt32($bytes, $off + 8)
  $pos = [BitConverter]::ToUInt32($bytes, $off + 12)
  Write-Output ("  entry {0}: {1}x{2} {3} bytes at {4}" -f $i, $w, $h, $size, $pos)
  if (@(16, 48, 256) -contains $w) {
    $isPng = $bytes[$pos] -eq 0x89 -and $bytes[$pos + 1] -eq 0x50
    $out = Join-Path $OutDir ("shortcut-ico-$w.png")
    if ($isPng) {
      [System.IO.File]::WriteAllBytes($out, $bytes[$pos..($pos + $size - 1)])
    } else {
      $ico = New-Object System.Drawing.Icon($shortcutIco, $w, $h)
      $ico.ToBitmap().Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
    }
    Write-Output ("  wrote " + $out)
  }
}
