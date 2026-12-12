<#
.SYNOPSIS
    生成适合 Windows 小尺寸显示的硬链接图标。
#>
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$project = Split-Path -Parent $MyInvocation.MyCommand.Path
$preview = Join-Path $project 'HardlinkTool-icon.png'
$output = Join-Path $project 'HardlinkTool.ico'

function New-IconBitmap([int]$size) {
    $bitmap = New-Object Drawing.Bitmap($size, $size, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    $graphics.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.ScaleTransform($size / 256.0, $size / 256.0)
    $graphics.Clear([Drawing.Color]::Transparent)

    $shape = New-Object Drawing.Drawing2D.GraphicsPath
    $shape.AddArc(12, 12, 68, 68, 180, 90)
    $shape.AddArc(176, 12, 68, 68, 270, 90)
    $shape.AddArc(176, 176, 68, 68, 0, 90)
    $shape.AddArc(12, 176, 68, 68, 90, 90)
    $shape.CloseFigure()
    $background = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(16, 43, 86))
    $graphics.FillPath($background, $shape)
    $border = New-Object Drawing.Pen([Drawing.Color]::FromArgb(44, 92, 153), 4)
    $graphics.DrawPath($border, $shape)

    $shadow = New-Object Drawing.Pen([Drawing.Color]::FromArgb(8, 28, 60), 36)
    $white = New-Object Drawing.Pen([Drawing.Color]::FromArgb(246, 250, 255), 25)
    $cyan = New-Object Drawing.Pen([Drawing.Color]::FromArgb(83, 215, 241), 25)
    foreach ($pen in @($shadow, $white, $cyan)) {
        $pen.LineJoin = [Drawing.Drawing2D.LineJoin]::Round
    }

    $graphics.TranslateTransform(95, 157)
    $graphics.RotateTransform(-42)
    $graphics.DrawEllipse($shadow, -66, -35, 132, 70)
    $graphics.DrawEllipse($white, -66, -35, 132, 70)
    $graphics.ResetTransform()
    $graphics.ScaleTransform($size / 256.0, $size / 256.0)

    $graphics.TranslateTransform(161, 99)
    $graphics.RotateTransform(-42)
    $graphics.DrawEllipse($shadow, -66, -35, 132, 70)
    $graphics.DrawEllipse($cyan, -66, -35, 132, 70)
    $graphics.ResetTransform()

    foreach ($item in @($shape, $background, $border, $shadow, $white, $cyan, $graphics)) { $item.Dispose() }
    return $bitmap
}

function Get-IconImage([int]$size) {
    $bitmap = New-IconBitmap $size
    try {
        $stream = New-Object IO.MemoryStream
        $writer = New-Object IO.BinaryWriter($stream)
        try {
            if ($size -eq 256) {
                $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
            } else {
                $writer.Write([int]40)
                $writer.Write([int]$size)
                $writer.Write([int]($size * 2))
                $writer.Write([int16]1)
                $writer.Write([int16]32)
                $writer.Write([int]0)
                $writer.Write([int]($size * $size * 4))
                $writer.Write([int]0)
                $writer.Write([int]0)
                $writer.Write([int]0)
                $writer.Write([int]0)
                for ($y = $size - 1; $y -ge 0; $y--) {
                    for ($x = 0; $x -lt $size; $x++) {
                        $pixel = $bitmap.GetPixel($x, $y)
                        $writer.Write([byte]$pixel.B)
                        $writer.Write([byte]$pixel.G)
                        $writer.Write([byte]$pixel.R)
                        $writer.Write([byte]$pixel.A)
                    }
                }
                $maskStride = [int]([Math]::Ceiling($size / 32.0) * 4)
                $writer.Write((New-Object byte[] ($maskStride * $size)))
            }
            return ,$stream.ToArray()
        } finally {
            $writer.Dispose()
            $stream.Dispose()
        }
    } finally {
        $bitmap.Dispose()
    }
}

$large = New-IconBitmap 256
try { $large.Save($preview, [Drawing.Imaging.ImageFormat]::Png) }
finally { $large.Dispose() }

$sizes = @(16, 32, 48, 256)
$images = @($sizes | ForEach-Object { Get-IconImage $_ })
$stream = New-Object IO.MemoryStream
$writer = New-Object IO.BinaryWriter($stream)
try {
    $writer.Write([int16]0)
    $writer.Write([int16]1)
    $writer.Write([int16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $size = $sizes[$i]
        $writer.Write([byte]($size -band 255))
        $writer.Write([byte]($size -band 255))
        $writer.Write([byte]0)
        $writer.Write([byte]0)
        $writer.Write([int16]1)
        $writer.Write([int16]32)
        $writer.Write([int]$images[$i].Length)
        $writer.Write([int]$offset)
        $offset += $images[$i].Length
    }
    foreach ($image in $images) { $writer.Write([byte[]]$image) }
    [IO.File]::WriteAllBytes($output, $stream.ToArray())
} finally {
    $writer.Dispose()
    $stream.Dispose()
}
Write-Output "已生成：$output"