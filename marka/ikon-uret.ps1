# Ascendo logosundan (marka\ascendo-logo.svg ile ayni iki yol) program\ascendo.ico ve program\app\logo.png uretir.
# Kullanim: powershell -NoProfile -ExecutionPolicy Bypass -File marka\ikon-uret.ps1
param(
    [string]$Ico = (Join-Path $PSScriptRoot '..\program\ascendo.ico'),
    [string]$Png = (Join-Path $PSScriptRoot '..\program\app\logo.png')
)
Add-Type -AssemblyName PresentationCore, WindowsBase
# Yollar logonun kendi kutusuna tasindi: svg koordinatlarindan (43.5, 51) cikarildi. Kutu 121 x 108.7.
$buyuk = [Windows.Media.Geometry]::Parse('M0,60.5 L60.5,0 L121,60.5 L104,77.5 L60.5,34 L17,77.5 Z')
$kucuk = [Windows.Media.Geometry]::Parse('M28.8,97.3 L60.5,65.7 L92.2,97.3 L80.8,108.7 L60.5,88.3 L40.2,108.7 Z')
$altin = [Windows.Media.Color]::FromRgb(0xE5, 0xA0, 0x00)

function New-LogoResim([int]$S, [double]$Doluluk) {
    $w = 121.0; $h = 108.7
    $k = $S * $Doluluk / $w
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $dc.PushTransform((New-Object Windows.Media.TranslateTransform (($S - $w * $k) / 2), (($S - $h * $k) / 2)))
    $dc.PushTransform((New-Object Windows.Media.ScaleTransform $k, $k))
    $b1 = New-Object Windows.Media.SolidColorBrush $altin
    $b2 = New-Object Windows.Media.SolidColorBrush $altin; $b2.Opacity = 0.7
    $dc.DrawGeometry($b1, $null, $buyuk)
    $dc.DrawGeometry($b2, $null, $kucuk)
    $dc.Pop(); $dc.Pop(); $dc.Close()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap $S, $S, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($dv)
    $rtb
}
function ConvertTo-Png($Resim) {
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($Resim))
    $ms = New-Object IO.MemoryStream; $enc.Save($ms)
    , $ms.ToArray()
}
# Klasik ikon karesi: 40 baytlik baslik + alttan uste BGRA satirlar + 1 bitlik saydamlik maskesi.
# Kucuk kareler boyle yazilir, cunku eski .NET (PowerShell 5.1) PNG kareli ikonu bitmap'e ceviremiyor.
function ConvertTo-Dib($Resim) {
    $S = $Resim.PixelWidth
    $fc = New-Object Windows.Media.Imaging.FormatConvertedBitmap $Resim, ([Windows.Media.PixelFormats]::Bgra32), $null, 0
    $px = New-Object byte[] ($S * $S * 4); $fc.CopyPixels($px, $S * 4, 0)
    $mrow = [int]([Math]::Floor(($S + 31) / 32)) * 4
    $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $ms
    $w.Write([uint32]40); $w.Write([int32]$S); $w.Write([int32]($S * 2)); $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]0); $w.Write([uint32]($S * $S * 4 + $mrow * $S)); $w.Write([int32]0); $w.Write([int32]0); $w.Write([uint32]0); $w.Write([uint32]0)
    for ($y = $S - 1; $y -ge 0; $y--) { $w.Write($px, $y * $S * 4, $S * 4) }
    for ($y = $S - 1; $y -ge 0; $y--) {
        $row = New-Object byte[] $mrow
        for ($x = 0; $x -lt $S; $x++) { if ($px[($y * $S + $x) * 4 + 3] -eq 0) { $row[$x -shr 3] = $row[$x -shr 3] -bor (0x80 -shr ($x -band 7)) } }
        $w.Write($row)
    }
    $w.Flush()
    , $ms.ToArray()
}

# Kucuk boyutlarda logo kareyi tam doldurur (okunsun diye), buyuklerde biraz bosluk kalir.
$boylar = 256, 64, 48, 32, 24, 16
$kareler = foreach ($s in $boylar) {
    $r = New-LogoResim $s $(if ($s -le 24) { 1.0 } else { 0.88 })
    if ($s -ge 256) { , (ConvertTo-Png $r) } else { , (ConvertTo-Dib $r) }
}
$out = New-Object IO.MemoryStream; $bw = New-Object IO.BinaryWriter $out
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$boylar.Count)
$ofs = 6 + 16 * $boylar.Count
for ($i = 0; $i -lt $boylar.Count; $i++) {
    $b = [byte]$(if ($boylar[$i] -ge 256) { 0 } else { $boylar[$i] })
    $bw.Write($b); $bw.Write($b); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$kareler[$i].Length); $bw.Write([uint32]$ofs)
    $ofs += $kareler[$i].Length
}
foreach ($k in $kareler) { $bw.Write([byte[]]$k) }
$bw.Flush()
[IO.File]::WriteAllBytes([IO.Path]::GetFullPath($Ico), $out.ToArray())
[IO.File]::WriteAllBytes([IO.Path]::GetFullPath($Png), (ConvertTo-Png (New-LogoResim 256 0.88)))
"ikon: $([IO.Path]::GetFullPath($Ico)) ($($out.Length) bayt, $($boylar.Count) kare)"
