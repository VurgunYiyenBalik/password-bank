# Generates every platform's app icon from tools/icons/*.png (1024x1024 sources).
#   powershell -ExecutionPolicy Bypass -File tools\icons\Generate-Icons.ps1
param([string]$Root = (Resolve-Path "$PSScriptRoot\..\.."))

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$src = "$PSScriptRoot"
$app = "$Root\app"

function Load([string]$name) { [System.Drawing.Image]::FromFile("$src\$name") }

function RoundedPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = $r * 2
  $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure(); return $p
}

# Draws $image at $size: full square, rounded corners (radius as a fraction of the size), or the
# macOS shape (rounded square at 80.5% of the canvas).
function Render($image, [int]$size, [string]$shape = 'square', [switch]$Opaque) {
  $format = if ($Opaque) { [System.Drawing.Imaging.PixelFormat]::Format24bppRgb } else { [System.Drawing.Imaging.PixelFormat]::Format32bppArgb }
  $bmp = New-Object System.Drawing.Bitmap $size, $size, $format
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = 'HighQualityBicubic'; $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g.CompositingQuality = 'HighQuality'
  if ($Opaque) { $g.Clear([System.Drawing.Color]::FromArgb(255, 0, 70, 160)) } else { $g.Clear([System.Drawing.Color]::Transparent) }
  switch ($shape) {
    'square' { $g.DrawImage($image, 0, 0, $size, $size) }
    'rounded' {
      $path = RoundedPath 0 0 $size $size ($size * 0.22)
      $g.SetClip($path); $g.DrawImage($image, 0, 0, $size, $size)
    }
    'macos' {
      $inset = $size * 0.0977; $content = $size - 2 * $inset
      $path = RoundedPath $inset $inset $content $content ($content * 0.225)
      $g.SetClip($path); $g.DrawImage($image, $inset, $inset, $content, $content)
    }
  }
  $g.Dispose(); return $bmp
}

function SavePng($bmp, [string]$path) {
  New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}

$icon = Load 'icon.png'

# ---- Windows: .ico with PNG entries ----------------------------------------------------------
$sizes = 16, 20, 24, 32, 40, 48, 64, 128, 256
# Classic 32-bit BMP entries below 256 px (read everywhere: title bar, taskbar, Alt+Tab,
# shortcuts); PNG only for 256 px, as Windows recommends.
function IconEntry($bmp) {
  $s = $bmp.Width
  if ($s -ge 256) { $ms = New-Object IO.MemoryStream; $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); return ,$ms.ToArray() }
  $ms = New-Object IO.MemoryStream; $bw = New-Object IO.BinaryWriter $ms
  $bw.Write([UInt32]40); $bw.Write([Int32]$s); $bw.Write([Int32]($s * 2)); $bw.Write([UInt16]1); $bw.Write([UInt16]32)
  $bw.Write([UInt32]0); $bw.Write([UInt32]0); $bw.Write([Int32]0); $bw.Write([Int32]0); $bw.Write([UInt32]0); $bw.Write([UInt32]0)
  for ($y = $s - 1; $y -ge 0; $y--) { for ($x = 0; $x -lt $s; $x++) { $p = $bmp.GetPixel($x, $y); $bw.Write([byte]$p.B); $bw.Write([byte]$p.G); $bw.Write([byte]$p.R); $bw.Write([byte]$p.A) } }
  $maskRow = [Math]::Ceiling($s / 32) * 4
  $bw.Write((New-Object byte[] ($maskRow * $s)))
  return ,$ms.ToArray()
}
$pngs = foreach ($s in $sizes) { $b = Render $icon $s 'rounded'; $e = IconEntry $b; $b.Dispose(); ,$e }
$ico = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $ico
$w.Write([UInt16]0); $w.Write([UInt16]1); $w.Write([UInt16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
  $s = $sizes[$i]; $dim = if ($s -ge 256) { 0 } else { $s }
  $w.Write([byte]$dim); $w.Write([byte]$dim); $w.Write([byte]0); $w.Write([byte]0)
  $w.Write([UInt16]1); $w.Write([UInt16]32); $w.Write([UInt32]$pngs[$i].Length); $w.Write([UInt32]$offset)
  $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $w.Write($p) }
[IO.File]::WriteAllBytes("$app\windows\runner\resources\app_icon.ico", $ico.ToArray())

# ---- Android ---------------------------------------------------------------------------------
$res = "$app\android\app\src\main\res"
foreach ($d in @(@('mdpi', 48), @('hdpi', 72), @('xhdpi', 96), @('xxhdpi', 144), @('xxxhdpi', 192))) {
  SavePng (Render $icon $d[1] 'rounded') "$res\mipmap-$($d[0])\ic_launcher.png"
}
foreach ($layer in 'foreground', 'background', 'monochrome') {
  $img = Load "android-icon-$layer.png"
  SavePng (Render $img 432 'square') "$res\drawable-nodpi\ic_launcher_$layer.png"
  $img.Dispose()
}
New-Item -ItemType Directory -Force "$res\mipmap-anydpi-v26" | Out-Null
@'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
'@ | Set-Content -Encoding utf8 "$res\mipmap-anydpi-v26\ic_launcher.xml"

# ---- iOS and macOS: every file listed in the asset catalogs ------------------------------------
foreach ($set in @(@("$app\ios\Runner\Assets.xcassets\AppIcon.appiconset", 'square', $true), @("$app\macos\Runner\Assets.xcassets\AppIcon.appiconset", 'macos', $false))) {
  $contents = Get-Content "$($set[0])\Contents.json" -Raw | ConvertFrom-Json
  foreach ($entry in $contents.images) {
    if (-not $entry.filename) { continue }
    $points = [double]($entry.size -split 'x')[0]; $scale = [double]($entry.scale -replace 'x', '')
    $px = [int][Math]::Round($points * $scale)
    $bmp = if ($set[2]) { Render $icon $px $set[1] -Opaque } else { Render $icon $px $set[1] }
    SavePng $bmp "$($set[0])\$($entry.filename)"
  }
}

# ---- Linux (packaging) and the in-app logo --------------------------------------------------------
SavePng (Render $icon 256 'rounded') "$app\linux\packaging\password-bank.png"
SavePng (Render $icon 256 'rounded') "$app\assets\logo.png"
$icon.Dispose()
"icons generated"
