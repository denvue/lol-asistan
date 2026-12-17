# Maçlar: maç geçmişi listesi ve tek maçın analizi. Veri: st.Arsiv (lol-arsiv.ps1'in index'i, ölçü sürümü 2).
# Maç sayfası üç soruya cevap verir: bu maçta ne oldu (hüküm), ölçülerin hedefe ve kendi ortalamana göre nerede,
# maç dakika dakika nasıl aktı (altın farkı, ölümler, hedefler). lol-app.ps1 bu dosyayı koc.ps1'den sonra dot-source eder.

$MacCanavarTr = @{ DRAGON = 'Ejder'; BARON_NASHOR = 'Baron'; RIFTHERALD = 'Vadi Alameti'; HORDE = 'Hiçlik Böceği'; ATAKHAN = 'Atakhan'; ELDER_DRAGON = 'Kadim Ejder' }
$MacKoridorTr = @{ TOP = 'Üst'; JUNGLE = 'Orman'; MIDDLE = 'Orta'; MID = 'Orta'; BOTTOM = 'Alt'; NONE = '' }

function Get-MacListe { @($st.Arsiv | Where-Object { $_ } | Sort-Object { [long]$_.zaman } -Descending) }
function Get-MacKuyruk($G) { if ($QueueTr.ContainsKey([int]$G.kuyruk)) { $QueueTr[[int]$G.kuyruk] } else { 'Diğer mod' } }
function Get-MacRol($G) {
    if ([string]$G.rol -like '*SUPPORT*') { return 'Destek' }
    $k = [string]$G.koridor; if ($MacKoridorTr.ContainsKey($k)) { $MacKoridorTr[$k] } else { '' }
}
function Get-MacOrtalama($Set, [scriptblock]$Deger) {
    $v = @(@($Set) | ForEach-Object { & $Deger $_ })
    if ($v.Count) { ($v | Measure-Object -Average).Average } else { $null }
}
# Bu maç dışındaki maçlarının ortalaması (kendi ölçün)
function Get-MacOrt($G) {
    $o = @($st.Arsiv | Where-Object { $_ -and [long]$_.id -ne [long]$G.id })
    if ($o.Count -lt 3) { return $null }
    $tas = @($o | Where-Object { Test-KocTasiyici $_ })
    @{ Mac = $o.Count
       d = (Get-MacOrtalama $o { param($x) [double]$x.d }); zincir = (Get-MacOrtalama $o { param($x) [double]$x.olumZincir })
       cs10 = (Get-MacOrtalama $tas { param($x) [double]$x.cs10 })
       gorusDk = (Get-MacOrtalama $tas { param($x) if ([double]$x.sure -gt 0) { [double]$x.gorus / [double]$x.sure } else { 0 } })
       katilim = (Get-MacOrtalama $o { param($x) [double]$x.katilim }) }
}
# Hüküm: bir başlık, en çok dört madde, bir sonraki maç için tek iş. Kurallar basit ve açık; hedefler koç kartındakilerle aynı.
function Get-MacHukum($G) {
    $won = [bool]$G.kazandi; $d = [int]$G.d; $z = [int]$G.olumZincir
    $seri = @($G.altinSeri | ForEach-Object { [int]$_ })
    $enOn = if ($seri.Count) { ($seri | Measure-Object -Maximum).Maximum } else { 0 }
    $enGeri = if ($seri.Count) { ($seri | Measure-Object -Minimum).Minimum } else { 0 }
    $a15 = if ($null -ne $G.takimAltin15) { [int]$G.takimAltin15 } else { 0 }
    $baslik = if ($won) {
        if ($enGeri -le -3000) { 'Geriden gelen zafer' } elseif ($z -ge 3 -or $d -ge 8) { 'Kazandın ama pahalıya' } elseif ($d -le 3) { 'Temiz zafer' } else { 'Sağlam zafer' }
    } else {
        if ($z -ge 3) { 'Bu maçı arka arkaya ölümler götürdü' } elseif ($enOn -ge 3000) { 'Öndeyken verilen maç' } elseif ($d -ge 8) { 'Çok ölüm, az etki' }
        elseif ($a15 -le -3000) { 'Maç erken koptu' } else { 'Yakın maç, küçük farklar' }
    }
    $kotu = @(); $iyi = @()
    $olumler = @($G.olumler | Where-Object { $_ })
    if ($z -ge 2) { $kotu += "$d ölümünün $z tanesi, bir önceki ölümünden sonraki 2,5 dakika içinde geldi. Doğar doğmaz geri dönüp yine öldün." }
    elseif ($d -ge 7) { $kotu += "$d kez öldün. Her ölüm rakibe altın, sana haritada kayıp zaman." }
    elseif ($d -le 3) { $iyi += "Sadece $d kez öldün." }
    if ([int]$G.olumHedefOncesi -ge 2) { $kotu += "$([int]$G.olumHedefOncesi) ölümün rakibin ejder ya da baron almasından hemen önceydi. Takımın o hedefe sensiz gitti." }
    $bolge = $olumler | Group-Object bolge | Sort-Object Count -Descending | Select-Object -First 1
    if ($bolge -and $bolge.Count -ge 3 -and $KocBolgeTr.ContainsKey([string]$bolge.Name)) { $kotu += "Ölümlerinin $($bolge.Count) tanesi aynı yerde: $($KocBolgeTr[[string]$bolge.Name])." }
    if (Test-KocTasiyici $G) {
        $cs10 = [int]$G.cs10
        if ($cs10 -ge 60) { $iyi += "10. dakikada $cs10 minyon aldın, hedefin üstünde." } elseif ($cs10 -lt 50) { $kotu += "10. dakikada $cs10 minyon aldın. Hedef 60, aradaki fark yaklaşık $([int]((60 - $cs10) * 20)) altın." }
    }
    $kat = [double]$G.katilim
    if ($kat -ge 0.6) { $iyi += "Takımının öldürmelerinin %$([int]($kat * 100)) kadarında sen de vardın." } elseif ($kat -le 0.35 -and $kat -gt 0) { $kotu += "Takımının öldürmelerinin yalnızca %$([int]($kat * 100)) kadarında vardın. Savaşlar sensiz dönmüş." }
    if ([double]$G.hasarPay -ge 0.3) { $iyi += "Takım hasarının %$([int]([double]$G.hasarPay * 100)) kadarı senden." }
    if ($a15 -ge 2000) { $iyi += "15. dakikada takımın $(Format-N $a15) altın öndeydi." } elseif ($a15 -le -2000) { $kotu += "15. dakikada takımın $(Format-N ([Math]::Abs($a15))) altın gerideydi." }
    if (-not $won -and $enOn -ge 3000) { $kotu += "Maçın bir anında $(Format-N $enOn) altın öndeydiniz ve bu fark eridi." }
    $ki = @($kotu | ForEach-Object { @{ Iyi = $false; Yazi = $_ } }); $ii = @($iyi | ForEach-Object { @{ Iyi = $true; Yazi = $_ } })
    $sira = if ($won) { $ii + $ki } else { $ki + $ii }
    $m = @($sira | Select-Object -First 4)
    # Bir sonraki maç için tek iş: bu maçta hedefinden en uzak kalan alışkanlık
    $tek = $null; $enFark = 0.0
    foreach ($def in $KocDefs) {
        if ($def.Tasiyici -and -not (Test-KocTasiyici $G)) { continue }
        $v = [double](& $def.Deger $G)
        $f = if ($def.Yon -eq 'az') { ($v - $def.Hedef) / $def.Hedef } else { ($def.Hedef - $v) / $def.Hedef }
        if ($f -gt $enFark) { $enFark = $f; $tek = $def }
    }
    @{ Baslik = $baslik; Maddeler = $m; Tek = $tek }
}

# ---- Maç geçmişi -----------------------------------------------------------------------------------------
function New-MacSatir($G) {
    $won = [bool]$G.kazandi; $renk = if ($won) { $C.Win } else { $C.Loss }
    $row = New-Grid @('Auto', '190', '*', '110', '96', '30', '3')
    [void](Add-Cell $row (New-ChampIcon ([int]$G.sampiyon) 44 '12' '14,10,14,10') 0)
    $nm = New-Stack 'Vertical'; $nm.VerticalAlignment = 'Center'
    [void](Add-Kid $nm (New-T (Get-CName ([int]$G.sampiyon)) 14 $C.Text 'Bold'))
    $alt = @((Get-MacKuyruk $G), (Get-MacRol $G), (Format-Ago ([long]$G.zaman))) | Where-Object { $_ }
    [void](Add-Kid $nm (New-T ($alt -join ' · ') 11.5 $C.Muted 'Normal' '0,2,0,0'))
    [void](Add-Cell $row $nm 1)
    $h = Get-MacHukum $G
    $hk = New-Stack 'Vertical'; $hk.VerticalAlignment = 'Center'
    [void](Add-Kid $hk (New-T $(if ($won) { 'Zafer' } else { 'Bozgun' }) 10.5 $renk 'Bold'))
    $bt = New-T $h.Baslik 13 $C.Text 'SemiBold' '0,2,12,0'; $bt.TextTrimming = 'CharacterEllipsis'; [void](Add-Kid $hk $bt)
    [void](Add-Cell $row $hk 2)
    $kd = New-Stack 'Vertical'; $kd.VerticalAlignment = 'Center'
    [void](Add-Kid $kd (New-T 'K / D / A' 9.5 $C.Muted 'Bold'))
    [void](Add-Kid $kd (New-T ("{0} / {1} / {2}" -f $G.k, $G.d, $G.a) 13 $C.Text 'Bold' '0,2,0,0'))
    [void](Add-Cell $row $kd 3)
    $cs = New-Stack 'Vertical'; $cs.VerticalAlignment = 'Center'
    [void](Add-Kid $cs (New-T 'MİNYON / DK' 9.5 $C.Muted 'Bold'))
    [void](Add-Kid $cs (New-T (Format-K ([double]$G.csDk) 1) 13 $C.Sub 'SemiBold' '0,2,0,0'))
    [void](Add-Cell $row $cs 4)
    [void](Add-Cell $row (New-Glyph 'E76C' 11 $C.Muted) 5)
    $strip = New-Object Windows.Controls.Border; $strip.Background = Get-Br $renk; $strip.CornerRadius = '2'; $strip.Margin = '0,12,0,12'; [void](Add-Cell $row $strip 6)
    $wrap = New-Object Windows.Controls.Border; $wrap.CornerRadius = '14'; $wrap.Margin = '0,0,0,8'; $wrap.Child = $row; $wrap.Tag = [long]$G.id
    Set-Hover $wrap '#18181B' '#222226'
    $wrap.Add_MouseLeftButtonUp({ Open-Mac ([long]$this.Tag) })
    $wrap
}
function Render-Matches {
    $b = $ui.MatchesBody; $b.Children.Clear()
    $games = @(Get-MacListe)
    if (-not $games.Count) {
        [void](Add-Kid $b (New-PageTitle 'Maçlar' 'Oynadığın her maç burada birikir.'))
        [void](Add-Kid $b (New-Empty 'E81C' 'Henüz maç yok' $(if ($st.Ok) { 'Maçların yükleniyor. Sihirdar Vadisi maçları oynadıkça burada görünür.' } else { 'League açılınca son maçların buraya alınır ve her biri için analiz hazırlanır.' })))
        return
    }
    $w = @($games | Where-Object { $_.kazandi }).Count
    [void](Add-Kid $b (New-PageTitle 'Maçlar' "$($games.Count) maç arşivde · bir maça tıkla, analizi açılsın"))
    $son = @($games | Select-Object -First 10)
    $sw = @($son | Where-Object { $_.kazandi }).Count
    $ozet = New-Grid @('*', '16', '*', '16', '*', '16', '*') '0,0,0,16'
    [void](Add-Cell $ozet (New-KocKutu "Son $($son.Count) maç" "$sw G  $($son.Count - $sw) M" "Arşivin tamamı: $w G $($games.Count - $w) M" $(if ($sw * 2 -ge $son.Count) { $C.Win } else { $C.Loss })) 0)
    $od = Get-MacOrtalama $son { param($x) [double]$x.d }
    [void](Add-Cell $ozet (New-KocKutu 'Maç başı ölüm' (Format-K $od 1) 'Hedef en çok 5' $(if ($od -le 5) { $C.Win } elseif ($od -le 6.5) { $C.Warn } else { $C.Loss })) 2)
    $oz = Get-MacOrtalama $son { param($x) [double]$x.olumZincir }
    [void](Add-Cell $ozet (New-KocKutu 'Arka arkaya ölüm' (Format-K $oz 1) 'Hedef en çok 1,5' $(if ($oz -le 1.5) { $C.Win } elseif ($oz -le 2) { $C.Warn } else { $C.Loss })) 4)
    $basliklar = $son | ForEach-Object { (Get-MacHukum $_).Baslik } | Group-Object | Sort-Object Count -Descending | Select-Object -First 1
    [void](Add-Cell $ozet (New-KocKutu 'En sık hikâye' "$($basliklar.Count) maç" ([string]$basliklar.Name)) 6)
    [void](Add-Kid $b $ozet)
    $list = New-Stack 'Vertical'
    foreach ($g in $games) { [void](Add-Kid $list (New-MacSatir $g)) }
    [void](Add-Kid $b $list)
}
function Open-Mac([long]$Id) {
    $st.MacId = $Id
    Render-Match
    Show-Page 'PageMatch'
}

# ---- Tek maç ---------------------------------------------------------------------------------------------
# Ölçü kutusu: değer, hedefe göre renk, altında hedef ve kendi ortalaman
function New-MacOlcu([string]$Etiket, [string]$Deger, [string]$Renk, [double]$Oran, [string]$Alt) {
    $s = New-Stack 'Vertical'
    [void](Add-Kid $s (New-Etiket $Etiket '0,0,0,8'))
    [void](Add-Kid $s (New-H $Deger 26 $Renk 'Black'))
    $bar = New-KocBar $Oran $Renk 120; $bar.Margin = '0,10,0,0'; [void](Add-Kid $s $bar)
    if ($Alt) { [void](Add-Kid $s (New-Wrap $Alt 11.5 $C.Sub '0,8,0,0')) }
    New-Card $s '0' '18'
}
function Get-MacOrtYazi([string]$On, $Deger, [int]$Dec) { if ($null -ne $Deger) { "$On · ortalaman $(Format-K ([double]$Deger) $Dec)" } else { $On } }
function Get-MacOlumYazi($O) {
    $p = @("$(Format-K ([double]$O.dk) 1). dk")
    if ($KocBolgeTr.ContainsKey([string]$O.bolge)) { $p += $KocBolgeTr[[string]$O.bolge] }
    $p += $(if ([int]$O.oldurenler -le 1) { 'teke tek' } else { "$([int]$O.oldurenler) kişi öldürdü" })
    if ($O.zincir) { $p += 'az önce de ölmüştün' }
    if ($O.oldurmeSonrasi) { $p += 'öldürmenin hemen ardından' }
    if ($O.hedefOncesi) { $p += 'rakip hedef almadan hemen önce' }
    $p -join ' · '
}
# Zaman çizgisi: üstte takım altın farkı, altta ölümlerin, öldürmelerin ve büyük hedefler. 1000 x 232 birimlik tuval, kutuya göre ölçeklenir.
function New-MacCizgi($G) {
    $W = 1000.0; $H = 232.0; $sol = 8.0; $sag = 992.0; $ust = 10.0; $orta = 80.0; $yar = 70.0; $altY = 150.0
    $seri = @($G.altinSeri | ForEach-Object { [double]$_ })
    $dkMax = [Math]::Max(1.0, [double]$G.sure)
    $cv = New-Object Windows.Controls.Canvas; $cv.Width = $W; $cv.Height = $H
    $xf = { param([double]$dk) $sol + ($sag - $sol) * [Math]::Min(1.0, $dk / $dkMax) }
    $ekle = { param($el, [double]$x, [double]$y) [Windows.Controls.Canvas]::SetLeft($el, $x); [Windows.Controls.Canvas]::SetTop($el, $y); [void]$cv.Children.Add($el) }
    $cizgi = { param([double]$x1, [double]$y1, [double]$x2, [double]$y2, [string]$renk)
        $l = New-Object Windows.Shapes.Line; $l.X1 = $x1; $l.Y1 = $y1; $l.X2 = $x2; $l.Y2 = $y2; $l.Stroke = Get-Br $renk; $l.StrokeThickness = 1; [void]$cv.Children.Add($l) }
    for ($m = 0; $m -le $dkMax; $m += 5) {
        $x = & $xf $m
        & $cizgi $x $ust $x 196 '#222226'
        & $ekle (New-T "$m" 10.5 $C.Muted) ($x + 3) 198
    }
    if ($seri.Count -ge 2) {
        $tepe = [Math]::Max(2000.0, ($seri | ForEach-Object { [Math]::Abs($_) } | Measure-Object -Maximum).Maximum)
        $pts = New-Object Windows.Media.PointCollection; $lp = New-Object Windows.Media.PointCollection
        $pts.Add((New-Object Windows.Point (& $xf 0), $orta))
        for ($i = 0; $i -lt $seri.Count; $i++) {
            $pt = New-Object Windows.Point (& $xf ([Math]::Min([double]$i, $dkMax))), ($orta - $yar * $seri[$i] / $tepe)
            $pts.Add($pt); $lp.Add($pt)
        }
        $pts.Add((New-Object Windows.Point (& $xf ([Math]::Min([double]($seri.Count - 1), $dkMax))), $orta))
        $pg = New-Object Windows.Shapes.Polygon; $pg.Points = $pts
        $gb = New-Object Windows.Media.LinearGradientBrush; $gb.MappingMode = 'Absolute'; $gb.StartPoint = New-Object Windows.Point 0, ($orta - $yar); $gb.EndPoint = New-Object Windows.Point 0, ($orta + $yar)
        foreach ($s in @(@('#883DD68C', 0.0), @('#1A3DD68C', 0.5), @('#1AF0545C', 0.5), @('#88F0545C', 1.0))) {
            $gb.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString($s[0])), ([double]$s[1])))
        }
        $pg.Fill = $gb; [void]$cv.Children.Add($pg)
        $pl = New-Object Windows.Shapes.Polyline; $pl.Points = $lp; $pl.Stroke = Get-Br '#F5F5F6'; $pl.StrokeThickness = 1.6; $pl.StrokeLineJoin = 'Round'; [void]$cv.Children.Add($pl)
        & $cizgi $sol $orta $sag $orta '#4A4A52'
        & $ekle (New-T "+$(Format-N $tepe) altın" 10 $C.Win) ($sol + 4) ($orta - $yar - 2)
        & $ekle (New-T "-$(Format-N $tepe) altın" 10 $C.Loss) ($sol + 4) ($orta + $yar - 13)
    }
    foreach ($h in @($G.hedefSeri | Where-Object { $_ })) {
        $r = New-Object Windows.Shapes.Rectangle; $r.Width = 9; $r.Height = 9; $r.RadiusX = 2; $r.RadiusY = 2; $r.Fill = Get-Br $(if ($h.biz) { $C.Win } else { $C.Loss })
        $ad = if ($MacCanavarTr.ContainsKey([string]$h.tur)) { $MacCanavarTr[[string]$h.tur] } else { [string]$h.tur }
        $r.ToolTip = "{0}. dk · {1} · {2}" -f (Format-K ([double]$h.dk) 1), $ad, $(if ($h.biz) { 'takımın aldı' } else { 'rakip aldı' })
        & $ekle $r ((& $xf ([double]$h.dk)) - 4.5) ($altY + 30)
    }
    foreach ($k in @($G.oldurmeDk | Where-Object { $null -ne $_ })) {
        $e = New-Object Windows.Shapes.Ellipse; $e.Width = 7; $e.Height = 7; $e.Fill = Get-Br $C.Gold; $e.ToolTip = "{0}. dk · öldürme" -f (Format-K ([double]$k) 1)
        & $ekle $e ((& $xf ([double]$k)) - 3.5) ($altY + 16)
    }
    foreach ($o in @($G.olumler | Where-Object { $_ })) {
        $boy = if ($o.zincir) { 13.0 } else { 9.0 }
        $e = New-Object Windows.Shapes.Ellipse; $e.Width = $boy; $e.Height = $boy; $e.Fill = Get-Br $C.Loss
        if ($o.zincir) { $e.Stroke = Get-Br '#F5F5F6'; $e.StrokeThickness = 1.6 }
        $e.ToolTip = (Get-MacOlumYazi $o)
        $x = & $xf ([double]$o.dk)
        & $cizgi $x $ust $x $altY '#55F0545C'
        & $ekle $e ($x - $boy / 2) ($altY - $boy / 2)
    }
    $vb = New-Object Windows.Controls.Viewbox; $vb.Stretch = 'Uniform'; $vb.Child = $cv
    $vb
}
function New-MacLejant([string]$Renk, [string]$Yazi, [switch]$Kare, [switch]$Halka) {
    $s = New-Stack 'Horizontal' '0,0,18,0'
    $e = if ($Kare) { New-Object Windows.Shapes.Rectangle } else { New-Object Windows.Shapes.Ellipse }
    if ($Kare) { $e.RadiusX = 2; $e.RadiusY = 2 }
    $e.Width = 9; $e.Height = 9; $e.Fill = Get-Br $Renk; $e.VerticalAlignment = 'Center'; $e.Margin = '0,0,6,0'
    if ($Halka) { $e.Stroke = Get-Br '#F5F5F6'; $e.StrokeThickness = 1.4; $e.Width = 11; $e.Height = 11 }
    [void](Add-Kid $s $e); [void](Add-Kid $s (New-T $Yazi 11.5 $C.Sub)); $s
}
function New-MacTakim($G, [int]$Takim, [string]$Baslik) {
    $s = New-Stack 'Vertical'
    [void](Add-Kid $s (New-Etiket $Baslik '0,0,0,10'))
    $hep = @($G.oyuncular | Where-Object { $_ }); $tepe = [Math]::Max(1, ($hep | ForEach-Object { [int]$_.hasar } | Measure-Object -Maximum).Maximum)
    foreach ($p in @($hep | Where-Object { [int]$_.takim -eq $Takim })) {
        $row = New-Grid @('Auto', '*', '78', '92')
        [void](Add-Cell $row (New-ChampIcon ([int]$p.sampiyon) 30 '8' '0,0,10,0') 0)
        $ad = New-T $(if ($p.ben) { 'Sen' } elseif ($p.ad) { [string]$p.ad } else { Get-CName ([int]$p.sampiyon) }) 12.5 $(if ($p.ben) { $C.Gold } else { $C.Text }) $(if ($p.ben) { 'Bold' } else { 'Normal' })
        $ad.TextTrimming = 'CharacterEllipsis'; $ad.Margin = '0,0,8,0'; [void](Add-Cell $row $ad 1)
        [void](Add-Cell $row (New-T ("{0} / {1} / {2}" -f $p.k, $p.d, $p.a) 12.5 $C.Sub 'SemiBold') 2)
        $hs = New-Stack 'Vertical'; $hs.VerticalAlignment = 'Center'
        $hb = New-KocBar ([int]$p.hasar / $tepe) $(if ($p.ben) { $C.Gold } else { '#6E6E78' }); $hb.Height = 5
        $hs.ToolTip = "Şampiyonlara hasar: $(Format-N ([int]$p.hasar))"
        [void](Add-Kid $hs (New-T (Format-N ([int]$p.hasar)) 10.5 $C.Muted 'Normal' '0,0,0,3')); [void](Add-Kid $hs $hb)
        [void](Add-Cell $row $hs 3)
        $row.Margin = '0,0,0,9'
        [void](Add-Kid $s $row)
    }
    $s
}
function Render-Match {
    $b = $ui.MatchBody; $b.Children.Clear()
    $g = $st.Arsiv | Where-Object { $_ -and [long]$_.id -eq [long]$st.MacId } | Select-Object -First 1
    $back = New-Stack 'Horizontal' '0,0,0,14'; $back.Cursor = 'Hand'; $back.HorizontalAlignment = 'Left'; $back.Background = Get-Br '#00000000'
    [void](Add-Kid $back (New-Glyph 'E72B' 12 $C.Sub '0,0,8,0')); [void](Add-Kid $back (New-T 'Maçlar' 12.5 $C.Sub))
    $back.Add_MouseLeftButtonUp({ Show-Page 'PageMatches' })
    [void](Add-Kid $b $back)
    if (-not $g) { [void](Add-Kid $b (New-Empty 'E81C' 'Maç bulunamadı' 'Bu maç arşivde yok.')); return }
    $won = [bool]$g.kazandi; $renk = if ($won) { $C.Win } else { $C.Loss }
    $h = Get-MacHukum $g; $ort = Get-MacOrt $g

    # Başlık: şampiyon, sonuç, hüküm
    $hg = New-Grid @('Auto', '*', 'Auto')
    $ic = New-ChampIcon ([int]$g.sampiyon) 84 '18' '0,0,22,0'; $ic.BorderBrush = Get-Br $renk; $ic.BorderThickness = '2'; [void](Add-Cell $hg $ic 0)
    $info = New-Stack 'Vertical'; $info.VerticalAlignment = 'Center'
    $alt = @($(if ($won) { 'ZAFER' } else { 'BOZGUN' }), (Get-CName ([int]$g.sampiyon)), (Get-MacRol $g), (Get-MacKuyruk $g), "$([int][Math]::Round([double]$g.sure)) dk", (Format-Ago ([long]$g.zaman))) | Where-Object { $_ }
    [void](Add-Kid $info (New-T ($alt -join '  ·  ') 11.5 $renk 'Bold'))
    $bt = New-H $h.Baslik 30 $C.Text 'Black' '0,4,0,0'; $bt.TextWrapping = 'Wrap'; [void](Add-Kid $info $bt)
    [void](Add-Cell $hg $info 1)
    $kda = New-Stack 'Vertical'; $kda.VerticalAlignment = 'Center'; $kda.Margin = '20,0,4,0'
    $kl = New-T 'K / D / A' 10 $C.Muted 'Bold'; $kl.HorizontalAlignment = 'Right'; [void](Add-Kid $kda $kl)
    $kv = New-H ("{0} / {1} / {2}" -f $g.k, $g.d, $g.a) 24 $C.Text 'Black' '0,2,0,0'; $kv.HorizontalAlignment = 'Right'; [void](Add-Kid $kda $kv)
    [void](Add-Cell $hg $kda 2)
    $hc = New-Card $hg '0,0,0,16' '22'; $hc.Background = New-KocTon $renk 40 -Sagda
    [void](Add-Kid $b $hc)

    # Ne oldu + bir sonraki maç için tek iş
    $ust = New-Grid @('*', '16', '330') '0,0,0,16'
    $ne = New-Stack 'Vertical'
    [void](Add-Kid $ne (New-Etiket 'Bu maçta ne oldu' '0,0,0,12'))
    if (-not $h.Maddeler.Count) { [void](Add-Kid $ne (New-Wrap 'Bu maçta öne çıkan bir şey yok: ölçülerin hedefe yakın.' 13 $C.Sub)) }
    foreach ($m in $h.Maddeler) {
        $r = New-Grid @('Auto', '*'); $r.Margin = '0,0,0,10'
        $nok = New-Object Windows.Shapes.Ellipse; $nok.Width = 8; $nok.Height = 8; $nok.Margin = '0,6,12,0'; $nok.VerticalAlignment = 'Top'; $nok.Fill = Get-Br $(if ($m.Iyi) { $C.Win } else { $C.Loss })
        [void](Add-Cell $r $nok 0); [void](Add-Cell $r (New-Wrap $m.Yazi 13.5 $C.Text) 1)
        [void](Add-Kid $ne $r)
    }
    [void](Add-Cell $ust (New-Card $ne '0' '22') 0)
    $tk = New-Stack 'Vertical'
    [void](Add-Kid $tk (New-Etiket 'Bir sonraki maçta tek işin' '0,0,0,12' $C.Gold))
    if ($h.Tek) {
        $th = New-H $h.Tek.Ad 19 $C.Text 'Black'; $th.TextWrapping = 'Wrap'; [void](Add-Kid $tk $th)
        [void](Add-Kid $tk (New-Wrap $h.Tek.Kisa 12.5 $C.Sub '0,8,0,0'))
        $v = [double](& $h.Tek.Deger $g)
        [void](Add-Kid $tk (New-Wrap ("Bu maçta: {0}. {1}." -f (Format-K $v $h.Tek.MacDec), (Get-KocHedefYazi $h.Tek)) 12 $C.Muted '0,10,0,0'))
    } else {
        [void](Add-Kid $tk (New-H 'Aynısını yap' 19 $C.Text 'Black'))
        [void](Add-Kid $tk (New-Wrap 'Bu maçta alışkanlıklarının hepsi hedefindeydi.' 12.5 $C.Sub '0,8,0,0'))
    }
    [void](Add-Cell $ust (New-Card $tk '0' '22') 2)
    [void](Add-Kid $b $ust)

    # Ölçüler: hedefe göre renk, altında kendi ortalaman
    $tas = Test-KocTasiyici $g
    $olc = if ($tas) { New-Grid @('*', '14', '*', '14', '*', '14', '*', '14', '*') '0,0,0,16' } else { New-Grid @('*', '14', '*', '14', '*', '14', '*') '0,0,0,16' }
    $kol = 0
    $d = [int]$g.d; $rd = if ($d -le 5) { $C.Win } elseif ($d -le 7) { $C.Warn } else { $C.Loss }
    [void](Add-Cell $olc (New-MacOlcu 'Ölüm' "$d" $rd ([Math]::Min(1.0, 5.0 / [Math]::Max(1, $d))) (Get-MacOrtYazi 'Hedef en çok 5' $(if ($ort) { $ort.d }) 1)) $kol); $kol += 2
    $z = [int]$g.olumZincir; $rz = if ($z -le 1) { $C.Win } elseif ($z -le 2) { $C.Warn } else { $C.Loss }
    [void](Add-Cell $olc (New-MacOlcu 'Arka arkaya ölüm' "$z" $rz ([Math]::Min(1.0, 1.5 / [Math]::Max(1, $z))) (Get-MacOrtYazi 'Hedef en çok 1' $(if ($ort) { $ort.zincir }) 1)) $kol); $kol += 2
    if ($tas) {
        $cs10 = [int]$G.cs10; $rc = if ($cs10 -ge 60) { $C.Win } elseif ($cs10 -ge 50) { $C.Warn } else { $C.Loss }
        [void](Add-Cell $olc (New-MacOlcu '10. dk minyon' "$cs10" $rc ([Math]::Min(1.0, $cs10 / 60.0)) (Get-MacOrtYazi 'Hedef en az 60' $(if ($ort) { $ort.cs10 }) 0)) $kol); $kol += 2
    }
    $gd = if ([double]$g.sure -gt 0) { [double]$g.gorus / [double]$g.sure } else { 0 }; $rg = if ($gd -ge 0.6) { $C.Win } elseif ($gd -ge 0.45) { $C.Warn } else { $C.Loss }
    [void](Add-Cell $olc (New-MacOlcu 'Görüş / dk' (Format-K $gd 2) $rg ([Math]::Min(1.0, $gd / 0.6)) (Get-MacOrtYazi 'Hedef en az 0,6' $(if ($ort) { $ort.gorusDk }) 2)) $kol); $kol += 2
    $kat = [double]$g.katilim; $rk = if ($kat -ge 0.5) { $C.Win } elseif ($kat -ge 0.35) { $C.Warn } else { $C.Loss }
    [void](Add-Cell $olc (New-MacOlcu 'Öldürmeye katılım' "%$([int]($kat * 100))" $rk $kat (Get-MacOrtYazi 'Hedef en az %50' $(if ($ort -and $null -ne $ort.katilim) { $ort.katilim * 100 }) 0)) $kol)
    [void](Add-Kid $b $olc)

    # Maçın akışı
    $ak = New-Stack 'Vertical'
    $ab = New-Grid @('*', 'Auto') '0,0,0,6'
    [void](Add-Cell $ab (New-Etiket 'Maçın akışı' '0') 0)
    $lj = New-Stack 'Horizontal'
    [void](Add-Kid $lj (New-MacLejant $C.Loss 'Ölümün')); [void](Add-Kid $lj (New-MacLejant $C.Loss 'Arka arkaya ölüm' -Halka)); [void](Add-Kid $lj (New-MacLejant $C.Gold 'Öldürmen'))
    [void](Add-Kid $lj (New-MacLejant $C.Win 'Takımın hedef aldı' -Kare)); [void](Add-Kid $lj (New-MacLejant $C.Loss 'Rakip hedef aldı' -Kare))
    [void](Add-Cell $ab $lj 1)
    [void](Add-Kid $ak $ab)
    [void](Add-Kid $ak (New-T 'Çizgi takımının altın farkı: sıfırın üstünde öndesiniz, altında geridesiniz. İşaretlerin üstüne gelince ayrıntısı çıkar.' 11.5 $C.Muted 'Normal' '0,0,0,8'))
    [void](Add-Kid $ak (New-MacCizgi $g))
    [void](Add-Kid $b (New-Card $ak '0,0,0,16' '22'))

    # Ölümler ve oyuncular
    $altg = New-Grid @('*', '16', '*')
    $ol = New-Stack 'Vertical'
    $olumler = @($g.olumler | Where-Object { $_ })
    [void](Add-Kid $ol (New-Etiket "Ölümlerin ($($olumler.Count))" '0,0,0,10'))
    if (-not $olumler.Count) { [void](Add-Kid $ol (New-Wrap 'Bu maçta hiç ölmedin.' 13 $C.Win)) }
    foreach ($o in $olumler) {
        $r = New-Grid @('58', '*'); $r.Margin = '0,0,0,8'
        [void](Add-Cell $r (New-T ("{0}. dk" -f (Format-K ([double]$o.dk) 0)) 12.5 $(if ($o.zincir) { $C.Loss } else { $C.Sub }) 'Bold') 0)
        $yz = (Get-MacOlumYazi $o) -replace '^[^·]*· ', ''
        [void](Add-Cell $r (New-Wrap $yz 12.5 $C.Text) 1)
        [void](Add-Kid $ol $r)
    }
    [void](Add-Cell $altg (New-Card $ol '0' '22') 0)
    $oy = New-Stack 'Vertical'
    $benim = [int]$g.benimTakim
    [void](Add-Kid $oy (New-MacTakim $g $benim 'Takımın'))
    $rk2 = New-MacTakim $g $(if ($benim -eq 100) { 200 } else { 100 }) 'Rakip'; $rk2.Margin = '0,10,0,0'; [void](Add-Kid $oy $rk2)
    [void](Add-Cell $altg (New-Card $oy '0' '22') 2)
    [void](Add-Kid $b $altg)
}
