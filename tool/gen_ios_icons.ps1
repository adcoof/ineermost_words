# Generate iOS AppIcon PNGs from tool/app_icon_source.png.
# iOS icons must be opaque, so flatten onto the same near-black background
# used by the Android launcher icons. Stepped downscale keeps edges clean.
# ASCII-only source (PS 5.1 safe).
Add-Type -AssemblyName System.Drawing

$src = Join-Path $PSScriptRoot 'app_icon_source.png'
$out = Join-Path $PSScriptRoot '..\ios\Runner\Assets.xcassets\AppIcon.appiconset'
$bg = [System.Drawing.Color]::FromArgb(255, 16, 16, 16)

$icons = @(
    @('Icon-App-20x20@1x.png', 20),
    @('Icon-App-20x20@2x.png', 40),
    @('Icon-App-20x20@3x.png', 60),
    @('Icon-App-29x29@1x.png', 29),
    @('Icon-App-29x29@2x.png', 58),
    @('Icon-App-29x29@3x.png', 87),
    @('Icon-App-40x40@1x.png', 40),
    @('Icon-App-40x40@2x.png', 80),
    @('Icon-App-40x40@3x.png', 120),
    @('Icon-App-60x60@2x.png', 120),
    @('Icon-App-60x60@3x.png', 180),
    @('Icon-App-76x76@1x.png', 76),
    @('Icon-App-76x76@2x.png', 152),
    @('Icon-App-83.5x83.5@2x.png', 167),
    @('Icon-App-1024x1024@1x.png', 1024)
)

function Halve-Down([System.Drawing.Image]$img) {
    $nw = [int]($img.Width / 2)
    $nh = [int]($img.Height / 2)
    $next = New-Object System.Drawing.Bitmap($nw, $nh)
    $g = [System.Drawing.Graphics]::FromImage($next)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.DrawImage($img, 0, 0, $nw, $nh)
    $g.Dispose()
    return $next
}

$source = [System.Drawing.Image]::FromFile($src)
Write-Output ("source: {0}x{1}" -f $source.Width, $source.Height)

foreach ($pair in $icons) {
    $name = $pair[0]
    $target = [int]$pair[1]

    $cur = $source
    $own = $false
    while ($cur.Width -gt ($target * 2)) {
        $next = Halve-Down $cur
        if ($own) { $cur.Dispose() }
        $cur = $next
        $own = $true
    }

    # 24bpp RGB = no alpha channel, which iOS app icons require.
    $bmp = New-Object System.Drawing.Bitmap($target, $target, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.Clear($bg)
    $dest = New-Object System.Drawing.Rectangle(0, 0, $target, $target)
    $g.DrawImage($cur, $dest, 0, 0, $cur.Width, $cur.Height, [System.Drawing.GraphicsUnit]::Pixel)
    $g.Dispose()
    if ($own) { $cur.Dispose() }

    $bmp.Save((Join-Path $out $name), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Output ("wrote {0} ({1}x{1})" -f $name, $target)
}

$source.Dispose()
