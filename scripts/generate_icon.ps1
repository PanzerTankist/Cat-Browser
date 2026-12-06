<#
.SYNOPSIS
    Генерирует мультиразмерный Windows-значок assets/icons/cat.ico (16..256px)
    и плитки VisualElements (Logo.png 150x150, SmallLogo.png 70x70) средствами .NET System.Drawing.
    Минималистичный геометрический силуэт кота на графитовом скворкле — чётко виден в Taskbar.
#>

[CmdletBinding()]
param(
    [string]$OutIconDir  = "",
    [string]$OutTilesDir = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutIconDir))  { $OutIconDir  = Join-Path $RepoRoot "assets\icons" }
if ([string]::IsNullOrWhiteSpace($OutTilesDir)) { $OutTilesDir = Join-Path $RepoRoot "assets\VisualElements" }

Add-Type -AssemblyName System.Drawing

function New-RoundedRectPath {
    param([float]$X, [float]$Y, [float]$Width, [float]$Height, [float]$Radius)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $Radius * 2
    $path.AddArc($X, $Y, $d, $d, 180, 90)
    $path.AddArc($X + $Width - $d, $Y, $d, $d, 270, 90)
    $path.AddArc($X + $Width - $d, $Y + $Height - $d, $d, $d, 0, 90)
    $path.AddArc($X, $Y + $Height - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function New-CatBitmap {
    param(
        [int]$Size,
        [switch]$TransparentPlate
    )

    $bmp = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.Clear([System.Drawing.Color]::Transparent)

    $s = [float]$Size / 256.0
    $dark  = [System.Drawing.Color]::FromArgb(255, 20, 20, 23)
    $white = [System.Drawing.Color]::FromArgb(255, 255, 255, 255)

    if (-not $TransparentPlate) {
        $rectPath = New-RoundedRectPath -X (6.0 * $s) -Y (6.0 * $s) -Width (244.0 * $s) -Height (244.0 * $s) -Radius (60.0 * $s)
        $bgBrush = New-Object System.Drawing.SolidBrush($dark)
        $g.FillPath($bgBrush, $rectPath)
        $bgBrush.Dispose()
        $rectPath.Dispose()
    }

    $catFill = if ($TransparentPlate) { $dark } else { $white }
    $eyeFill = if ($TransparentPlate) { $white } else { $dark }

    $catBrush = New-Object System.Drawing.SolidBrush($catFill)
    $eyeBrush = New-Object System.Drawing.SolidBrush($eyeFill)

    # 1. Левое и правое треугольные ушки
    $leftEar = @(
        (New-Object System.Drawing.PointF((60.0 * $s), (138.0 * $s))),
        (New-Object System.Drawing.PointF((64.0 * $s), (62.0 * $s))),
        (New-Object System.Drawing.PointF((118.0 * $s), (102.0 * $s)))
    )
    $rightEar = @(
        (New-Object System.Drawing.PointF((196.0 * $s), (138.0 * $s))),
        (New-Object System.Drawing.PointF((192.0 * $s), (62.0 * $s))),
        (New-Object System.Drawing.PointF((138.0 * $s), (102.0 * $s)))
    )
    $g.FillPolygon($catBrush, $leftEar)
    $g.FillPolygon($catBrush, $rightEar)

    # 2. Мягкая округлая голова кота
    $g.FillEllipse($catBrush, (58.0 * $s), (90.0 * $s), (140.0 * $s), (118.0 * $s))

    # 3. Чистые минималистичные глаза
    $eyeR = [math]::Max(1.2, 10.5 * $s)
    $g.FillEllipse($eyeBrush, (103.0 * $s) - $eyeR, (147.0 * $s) - $eyeR, $eyeR * 2, $eyeR * 2)
    $g.FillEllipse($eyeBrush, (153.0 * $s) - $eyeR, (147.0 * $s) - $eyeR, $eyeR * 2, $eyeR * 2)

    $catBrush.Dispose()
    $eyeBrush.Dispose()
    $g.Dispose()
    return $bmp
}

function Save-MultiSizeIco {
    param(
        [string]$Path,
        [int[]]$Sizes = @(16, 24, 32, 48, 64, 128, 256)
    )

    $pngBlobs = [System.Collections.Generic.List[byte[]]]::new()
    foreach ($sz in $Sizes) {
        $bmp = New-CatBitmap -Size $sz
        $ms = New-Object System.IO.MemoryStream
        $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $pngBlobs.Add($ms.ToArray())
        $ms.Dispose()
        $bmp.Dispose()
    }

    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $bw = New-Object System.IO.BinaryWriter($fs)

    $bw.Write([uint16]0)
    $bw.Write([uint16]1)
    $bw.Write([uint16]$Sizes.Count)

    $dataOffset = 6 + (16 * $Sizes.Count)
    for ($i = 0; $i -lt $Sizes.Count; $i++) {
        $sz   = $Sizes[$i]
        $blob = $pngBlobs[$i]
        $dim  = if ($sz -ge 256) { [byte]0 } else { [byte]$sz }

        $bw.Write($dim)
        $bw.Write($dim)
        $bw.Write([byte]0)
        $bw.Write([byte]0)
        $bw.Write([uint16]1)
        $bw.Write([uint16]32)
        $bw.Write([uint32]$blob.Length)
        $bw.Write([uint32]$dataOffset)
        $dataOffset += $blob.Length
    }

    foreach ($blob in $pngBlobs) {
        $bw.Write($blob)
    }

    $bw.Flush()
    $bw.Dispose()
    $fs.Dispose()
}

if (-not (Test-Path $OutIconDir))  { New-Item -ItemType Directory -Path $OutIconDir -Force | Out-Null }
if (-not (Test-Path $OutTilesDir)) { New-Item -ItemType Directory -Path $OutTilesDir -Force | Out-Null }

$icoPath = Join-Path $OutIconDir "cat.ico"
Save-MultiSizeIco -Path $icoPath

$logo150 = New-CatBitmap -Size 150 -TransparentPlate
$logo150.Save((Join-Path $OutTilesDir "Logo.png"), [System.Drawing.Imaging.ImageFormat]::Png)
$logo150.Dispose()

$logo70 = New-CatBitmap -Size 70 -TransparentPlate
$logo70.Save((Join-Path $OutTilesDir "SmallLogo.png"), [System.Drawing.Imaging.ImageFormat]::Png)
$logo70.Dispose()

Write-Host "[CAT ICON] Созданы: $icoPath, Logo.png, SmallLogo.png" -ForegroundColor Green
