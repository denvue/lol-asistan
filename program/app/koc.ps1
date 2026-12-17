# Koç ve ana sayfa. Ana sayfa üç soruya cevap verir: nereye gidiyorsun (hedef kartı ve durum kutuları), bu hafta neye odaklan
# (Bu hafta tek işin), son maçlarında nasıl gitti (Son maçların). Pano düzeni: solda hedef ve alışkanlık, sağda maçlar.
# Veri: st.Profile (istemci), st.Arsiv (lol-arsiv.ps1'in index'i), st.Lp (LP geçmişi).
# lol-app.ps1 bu dosyayı sayfalar.ps1'den sonra dot-source eder.

$KocTr = [Globalization.CultureInfo]'tr-TR'
function Format-K([double]$V, [int]$Dec = 1) { $V.ToString("N$Dec", $KocTr) }

# TR sunucusu derece dağılımı: "üst yüzde kaç" (op.gg TR, 16 Aralık 2026). Sezon içinde kayar; ara ara güncellenmeli.
$KocTrYuzde = @{
    'CHALLENGER' = 0.02; 'GRANDMASTER' = 0.08; 'MASTER' = 0.79
    'DIAMOND I' = 1.5; 'DIAMOND II' = 2.9; 'DIAMOND III' = 3.5; 'DIAMOND IV' = 5
    'EMERALD I' = 8.6; 'EMERALD II' = 11; 'EMERALD III' = 14; 'EMERALD IV' = 20
    'PLATINUM I' = 22; 'PLATINUM II' = 26; 'PLATINUM III' = 31; 'PLATINUM IV' = 38
    'GOLD I' = 42; 'GOLD II' = 47; 'GOLD III' = 53; 'GOLD IV' = 61
    'SILVER I' = 65; 'SILVER II' = 70; 'SILVER III' = 75; 'SILVER IV' = 80
    'BRONZE I' = 84; 'BRONZE II' = 88; 'BRONZE III' = 92; 'BRONZE IV' = 96
    'IRON I' = 98; 'IRON II' = 99; 'IRON III' = 100; 'IRON IV' = 100
}
$KocLigler = 'IRON', 'BRONZE', 'SILVER', 'GOLD', 'PLATINUM', 'EMERALD', 'DIAMOND', 'MASTER', 'GRANDMASTER', 'CHALLENGER'
$KocKademeler = 'IV', 'III', 'II', 'I'
$KocEk = @{ 'IV' = "'e"; 'III' = "'e"; 'II' = "'ye"; 'I' = "'e"; '' = "'a" }      # Gümüş IV'e, Altın II'ye, Ustalık'a
$KocBolgeTr = @{ ust = 'üst koridor'; orta = 'orta koridor'; alt = 'alt koridor'; nehir = 'nehir'; kendiOrman = 'kendi ormanın'
                 rakipOrman = 'rakip orman'; kendiUs = 'kendi üssün'; rakipUs = 'rakip üs' }

function Get-KocAnahtar([string]$Lig, [string]$Kademe) { if ($Lig -in 'MASTER', 'GRANDMASTER', 'CHALLENGER') { $Lig } else { "$Lig $Kademe" } }
function Get-KocLigAd([string]$Lig, [string]$Kademe) {
    $ad = if ($TierTr.ContainsKey($Lig)) { $TierTr[$Lig] } else { $Lig }
    if ($Lig -in 'MASTER', 'GRANDMASTER', 'CHALLENGER' -or -not $Kademe -or $Kademe -eq 'NA') { $ad } else { "$ad $Kademe" }
}
# Bir sonraki kademe: Bronz I -> Gümüş IV, Gümüş IV -> Gümüş III. Ustalık ve üstünde kademe yok.
function Get-KocSonraki([string]$Lig, [string]$Kademe) {
    $li = [Array]::IndexOf($KocLigler, $Lig); $ki = [Array]::IndexOf($KocKademeler, $Kademe)
    if ($li -lt 0 -or $li -ge 7 -or $ki -lt 0) { return $null }
    if ($ki -lt 3) { return @{ Lig = $Lig; Kademe = $KocKademeler[$ki + 1] } }
    $n = $KocLigler[$li + 1]
    @{ Lig = $n; Kademe = $(if ($n -eq 'MASTER') { '' } else { 'IV' }) }
}
# Galibiyet başına ortalama LP: LP geçmişinde yeterli kayıt varsa oradan, yoksa 20 varsayılır.
function Get-KocLpKazanc {
    $rows = @($st.Lp | Where-Object { $_ -and $_.kuyruk -eq 'RANKED_SOLO_5x5' })
    $gains = @()
    for ($i = 1; $i -lt $rows.Count; $i++) {
        $a = $rows[$i - 1]; $b = $rows[$i]
        if ($a.lig -eq $b.lig -and $a.kademe -eq $b.kademe -and ([int]$b.galibiyet - [int]$a.galibiyet) -eq 1 -and [int]$b.yenilgi -eq [int]$a.yenilgi) { $gains += ([int]$b.lp - [int]$a.lp) }
    }
    if ($gains.Count -ge 3) { [Math]::Max(5, ($gains | Measure-Object -Average).Average) } else { 20.0 }
}

# --- Alışkanlıklar: her biri arşivdeki bir ölçüye bağlı. Hedefler şimdilik geçici (koç kaynaklarındaki genel değerler);
#     derece ortalamaları toplandıkça veriyle değiştirilecek.
#     Sende / MacKotu: {0} yerine değer gelir. Tasiyici: sadece destek olmayan maçlarda ölçülür. ----------------
$KocDefs = @(
    @{ Id = 'zincir'; Ad = 'Öldükten sonra takımını bekle'; Kisa = 'Doğar doğmaz tek başına dönünce yine ölüyorsun.'
       Sende = 'Maç başı {0} kez oluyor'; MacKotu = '{0} kez arka arkaya öldün'; Hedef = 1.5; Yon = 'az'; Dec = 1; MacDec = 0; Tasiyici = $false
       Deger = { param($g) [double]$g.olumZincir } }
    @{ Id = 'olum'; Ad = 'Daha az öl'; Kisa = 'Her ölüm rakibe altın, sana kayıp zaman.'
       Sende = 'Maç başı {0} ölüm'; MacKotu = '{0} kez öldün'; Hedef = 5.0; Yon = 'az'; Dec = 1; MacDec = 0; Tasiyici = $false
       Deger = { param($g) [double]$g.d } }
    @{ Id = 'cs10'; Ad = 'İlk 10 dakikada minyon kaçırma'; Kisa = 'Minyon en güvenli altın. 15 minyon bir öldürme eder.'
       Sende = '10. dakikada {0} minyon'; MacKotu = '10. dakikada {0} minyon'; Hedef = 60.0; Yon = 'cok'; Dec = 0; MacDec = 0; Tasiyici = $true
       Deger = { param($g) [double]$g.cs10 } }
    @{ Id = 'gorus'; Ad = 'Totem koy, kontrol totemi al'; Kisa = 'Totemin olduğu yerde baskın yemezsin.'
       Sende = 'Dakika başı görüş {0}'; MacKotu = 'Görüş skoru düşük ({0}/dk)'; Hedef = 0.6; Yon = 'cok'; Dec = 2; MacDec = 2; Tasiyici = $true
       Deger = { param($g) if ([double]$g.sure -gt 0) { [double]$g.gorus / [double]$g.sure } else { 0 } } }
)
function Test-KocTasiyici($G) { [string]$G.rol -notlike '*SUPPORT*' -and $null -ne $G.cs10 }
function Get-KocAliskanliklar {
    $games = @($st.Arsiv | Where-Object { $_ } | Sort-Object { [long]$_.zaman } | Select-Object -Last 20)
    if ($games.Count -lt 5) { return @{ Mac = $games.Count; Liste = @(); Maclar = $games } }
    $out = @()
    foreach ($d in $KocDefs) {
        $set = if ($d.Tasiyici) { @($games | Where-Object { Test-KocTasiyici $_ }) } else { $games }
        if ($set.Count -lt 3) { continue }
        $vals = @($set | ForEach-Object { & $d.Deger $_ })
        $avg = ($vals | Measure-Object -Average).Average
        $fark = if ($d.Yon -eq 'az') { ($avg - $d.Hedef) / $d.Hedef } else { ($d.Hedef - $avg) / $d.Hedef }
        $son5 = @($vals | Select-Object -Last 5); $once = @($vals | Select-Object -First ([Math]::Max(0, $vals.Count - 5)))
        $out += @{ Def = $d; Ort = $avg; Fark = $fark
                   Son5 = ($son5 | Measure-Object -Average).Average
                   Once = $(if ($once.Count -ge 3) { ($once | Measure-Object -Average).Average } else { $null }) }
    }
    @{ Mac = $games.Count; Liste = @($out | Sort-Object { $_.Fark } -Descending); Maclar = $games }
}
# Hedefe ne kadar yakın: 0..1 (çubuk için)
function Get-KocOran($A) {
    $d = $A.Def
    if ($d.Yon -eq 'az') { if ($A.Ort -le 0) { 1.0 } else { [Math]::Min(1.0, $d.Hedef / $A.Ort) } } else { [Math]::Min(1.0, $A.Ort / $d.Hedef) }
}
function Get-KocRenk([double]$Fark) { if ($Fark -le 0) { $C.Win } elseif ($Fark -le 0.25) { $C.Warn } else { $C.Loss } }
function Get-KocHedefYazi($D) { "Hedef: {0} {1}" -f $(if ($D.Yon -eq 'az') { 'en çok' } else { 'en az' }), (Format-K $D.Hedef $D.Dec) }

# ---- Görsel parçalar -----------------------------------------------------------------------------------
$KocBirim = @{ zincir = 'maç başı'; olum = 'ölüm / maç'; cs10 = '10. dk minyon'; gorus = 'görüş / dk' }
$KocKisaAd = @{ zincir = 'Arka arkaya ölüm'; olum = 'Maç başı ölüm'; cs10 = '10. dakikada minyon'; gorus = 'Dakika başı görüş' }

function New-KocBar([double]$Oran, [string]$Renk, [int]$DelayMs = -1) {
    $o = [Math]::Max(0.0, [Math]::Min(1.0, $Oran))
    $g = New-Object Windows.Controls.Grid; $g.Height = 8
    $bg = New-Object Windows.Controls.Border; $bg.Background = Get-Br '#2A2A2F'; $bg.CornerRadius = '4'; [void]$g.Children.Add($bg)
    $in = New-Grid @("$([Math]::Max(0.001, $o))*", "$([Math]::Max(0.001, 1 - $o))*")
    $fill = New-Object Windows.Controls.Border; $fill.Background = Get-Br $Renk; $fill.CornerRadius = '4'; [void](Add-Cell $in $fill 0)
    [void]$g.Children.Add($in)
    if ($DelayMs -ge 0) { Start-Dolum $in $DelayMs }
    $g
}
# Halka gösterge: hedefe ne kadar yakın olduğunu gösterir, ortasında değer yazar.
function New-KocHalka([double]$Oran, [string]$Renk, [string]$Buyuk, [string]$Kucuk, [double]$Size = 116) {
    $o = [Math]::Max(0.0, [Math]::Min(1.0, $Oran)); $t = 9.0
    $g = New-Object Windows.Controls.Grid; $g.Width = $Size; $g.Height = $Size
    $bg = New-Object Windows.Shapes.Ellipse; $bg.Stroke = Get-Br '#2A2A2F'; $bg.StrokeThickness = $t; [void]$g.Children.Add($bg)
    $cev = [Math]::PI * ($Size - $t) / $t
    $fg = New-Object Windows.Shapes.Ellipse; $fg.Stroke = Get-Br $Renk; $fg.StrokeThickness = $t; $fg.StrokeDashCap = 'Round'
    $dc = New-Object Windows.Media.DoubleCollection; $dc.Add([Math]::Max(0.001, $o * $cev - 1)); $dc.Add($cev * 2); $fg.StrokeDashArray = $dc
    $fg.RenderTransformOrigin = '0.5,0.5'; $fg.RenderTransform = New-Object Windows.Media.RotateTransform -90
    [void]$g.Children.Add($fg)
    $s = New-Stack 'Vertical'; $s.VerticalAlignment = 'Center'; $s.HorizontalAlignment = 'Center'
    $b = New-H $Buyuk 27 $C.Text 'Black'; $b.HorizontalAlignment = 'Center'; [void](Add-Kid $s $b)
    $k = New-T $Kucuk 10.5 $C.Sub 'SemiBold' '0,1,0,0'; $k.HorizontalAlignment = 'Center'; [void](Add-Kid $s $k)
    [void]$g.Children.Add($s)
    $g
}
# Etiket üstte, değer altta
function New-KocCift([string]$Etiket, [string]$Deger, [string]$Renk = '', [string]$Margin = '0,0,34,0') {
    $s = New-Stack 'Vertical' $Margin
    [void](Add-Kid $s (New-T $Etiket 11.5 $C.Sub))
    [void](Add-Kid $s (New-H $Deger 15 $(if ($Renk) { $Renk } else { $C.Text }) 'Bold' '0,3,0,0'))
    $s
}
# Bir rengin soluk tonundan zemine geçen yatay dolgu
function New-KocTon([string]$Renk, [int]$Alfa, [switch]$Sagda, [string]$Zemin = '#1F1F23') {
    $c = [Windows.Media.ColorConverter]::ConvertFromString($Renk); $ton = [Windows.Media.Color]::FromArgb([byte]$Alfa, $c.R, $c.G, $c.B)
    $z = [Windows.Media.ColorConverter]::ConvertFromString($Zemin)
    $br = if ($Sagda) { New-Object Windows.Media.LinearGradientBrush $z, $ton, 0.0 } else { New-Object Windows.Media.LinearGradientBrush $ton, $z, 0.0 }
    $br.Freeze(); $br
}
function New-KocKutu([string]$Etiket, [string]$Buyuk, [string]$Alt, [string]$Renk = '') {
    $s = New-Stack 'Vertical'; $s.VerticalAlignment = 'Center'
    [void](Add-Kid $s (New-Etiket $Etiket '0,0,0,8'))
    [void](Add-Kid $s (New-H $Buyuk 27 $(if ($Renk) { $Renk } else { $C.Text }) 'Black'))
    if ($Alt) { [void](Add-Kid $s (New-Wrap $Alt 12 $C.Sub '0,5,0,0')) }
    New-Card $s '0' '20'
}

# Derece: istemci açıksa oradan, kapalıysa LP geçmişindeki son kayıttan
function Get-KocDerece($P) {
    $q = $null
    if ($P -and $P.Rank) { if ($P.Rank.queueMap) { $q = $P.Rank.queueMap.RANKED_SOLO_5x5 }; if (-not $q) { $q = @($P.Rank.queues | Where-Object { $_.queueType -eq 'RANKED_SOLO_5x5' })[0] } }
    if ($q -and $q.tier -and [string]$q.tier -notin 'NONE', '') {
        return @{ Lig = [string]$q.tier; Kademe = [string]$q.division; Lp = [int]$q.leaguePoints; G = [int]$q.wins; M = [int]$q.losses
                  EnLig = [string]$q.highestTier; EnKademe = [string]$q.highestDivision; Canli = $true }
    }
    $son = @($st.Lp | Where-Object { $_ -and $_.kuyruk -eq 'RANKED_SOLO_5x5' } | Select-Object -Last 1)[0]
    if ($son -and $son.lig) {
        return @{ Lig = [string]$son.lig; Kademe = [string]$son.kademe; Lp = [int]$son.lp; G = [int]$son.galibiyet; M = [int]$son.yenilgi
                  EnLig = [string]$son.enYuksekLig; EnKademe = [string]$son.enYuksekKademe; Canli = $false }
    }
    $null
}

# ---- Büyük hedef kartı: sıradaki kademe, kalan yol, arkada son oynadığın şampiyon ----------------------------
function New-KocHedef($D, $K, [bool]$Anim) {
    $root = New-Grid @('5*', '6*'); $root.MinHeight = 252
    $son = @($K.Maclar | Sort-Object { [long]$_.zaman } -Descending | Select-Object -First 1)[0]
    if ($son -and $DD.Champ.ContainsKey([int]$son.sampiyon)) {
        $bmp = New-BmpBuyuk "https://ddragon.leagueoflegends.com/cdn/img/champion/centered/$($DD.Champ[[int]$son.sampiyon].Id)_0.jpg"
        if ($bmp) {
            $art = New-Object Windows.Controls.Border; $art.CornerRadius = '0,18,18,0'; [Windows.Controls.Grid]::SetColumn($art, 1)
            $ib = New-Object Windows.Media.ImageBrush $bmp; $ib.Stretch = 'UniformToFill'; $art.Background = $ib
            $mask = New-Object Windows.Media.LinearGradientBrush; $mask.StartPoint = '0,0'; $mask.EndPoint = '1,0'
            foreach ($gs in @(@('#00000000', 0.0), @('#40000000', 0.30), @('#D9000000', 1.0))) { $mask.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString($gs[0])), $gs[1])) }
            $art.OpacityMask = $mask
            [void]$root.Children.Add($art)
        }
    }
    $s = New-Stack 'Vertical' '28,24,28,24'; $s.VerticalAlignment = 'Center'; $s.HorizontalAlignment = 'Left'
    if (-not $D) {
        [void](Add-Kid $s (New-Etiket 'Hedefin'))
        if ($st.Ok -or $st.Profile) {
            [void](Add-Kid $s (New-H 'Yerleştirme maçlarını bitir' 30 $C.Text 'Black'))
            [void](Add-Kid $s (New-Wrap 'Derecen belli olunca bir sonraki kademeye kalan yol burada görünür.' 13 $C.Sub '0,8,0,0'))
        } else {
            [void](Add-Kid $s (New-H 'League kapalı' 30 $C.Text 'Black'))
            [void](Add-Kid $s (New-Wrap 'Açınca derecen ve yeni maçların buraya gelir.' 13 $C.Sub '0,8,0,0'))
        }
    } else {
        $renk = if ($TierRankColor.ContainsKey($D.Lig)) { $TierRankColor[$D.Lig] } else { $C.Gold }
        $sonraki = Get-KocSonraki $D.Lig $D.Kademe
        $wp = New-Wrapp
        if ($sonraki) {
            $kalan = [Math]::Max(0, 100 - $D.Lp); $gal = [Math]::Max(1, [int][Math]::Ceiling($kalan / (Get-KocLpKazanc)))
            $hr = if ($TierRankColor.ContainsKey($sonraki.Lig)) { $TierRankColor[$sonraki.Lig] } else { $C.Gold }
            [void](Add-Kid $s (New-Etiket 'Sıradaki hedef' '0,0,0,6'))
            [void](Add-Kid $wp (New-H (Get-KocLigAd $sonraki.Lig $sonraki.Kademe).ToUpper($TrCult) 46 $hr 'Black' '0,0,14,0'))
            $yan = New-T (ConvertTo-Etiket ("{0}{1} galibiyet kaldı" -f $(if ($kalan -le 15) { '' } else { 'yaklaşık ' }), $gal)) 11.5 $C.Sub 'Bold' '0,0,0,11'; $yan.VerticalAlignment = 'Bottom'
            [void](Add-Kid $wp $yan)
        } else {
            [void](Add-Kid $s (New-Etiket 'Derecen' '0,0,0,6'))
            [void](Add-Kid $wp (New-H (Get-KocLigAd $D.Lig $D.Kademe).ToUpper($TrCult) 46 $renk 'Black' '0,0,14,0'))
        }
        [void](Add-Kid $s $wp)
        $cz = New-Object Windows.Controls.Border; $cz.Height = 1; $cz.Width = 300; $cz.HorizontalAlignment = 'Left'; $cz.Background = Get-Br '#34343A'; $cz.Margin = '0,14,0,14'
        [void](Add-Kid $s $cz)
        $row = New-Stack 'Horizontal'
        [void](Add-Kid $row (New-KocCift 'Şu an' (Get-KocLigAd $D.Lig $D.Kademe) $renk))
        if ($sonraki) {
            [void](Add-Kid $row (New-KocCift 'Lig puanı' ("{0} / 100" -f $D.Lp)))
            [void](Add-Kid $row (New-KocCift 'Kalan' ("{0} LP" -f [Math]::Max(0, 100 - $D.Lp))))
        } else { [void](Add-Kid $row (New-KocCift 'Lig puanı' ("{0} LP" -f $D.Lp))) }
        [void](Add-Kid $s $row)
        if ($sonraki) { $bar = New-KocBar ($D.Lp / 100.0) $renk $(if ($Anim) { 250 } else { -1 }); $bar.Width = 330; $bar.HorizontalAlignment = 'Left'; $bar.Margin = '0,18,0,0'; [void](Add-Kid $s $bar) }
        if (-not $D.Canli) { [void](Add-Kid $s (New-T 'League kapalı. Son kayıtlı derecen.' 11.5 $C.Muted 'Normal' '0,10,0,0')) }
    }
    [Windows.Controls.Grid]::SetColumnSpan($s, 2); [void]$root.Children.Add($s)
    $card = New-Object Windows.Controls.Border; $card.CornerRadius = '18'; $card.Background = Get-Br $C.Card; $card.Child = $root
    $card
}

# ---- Bu hafta tek işin: halka + alışkanlık + diğer ölçüler ----------------------------------------------------
function New-KocOlcu($O) {
    $renk = Get-KocRenk $O.Fark
    $g = New-Grid @('3', '*')
    $strip = New-Object Windows.Controls.Border; $strip.Background = Get-Br $renk; $strip.CornerRadius = '2'; $strip.Margin = '0,9,0,9'; [void](Add-Cell $g $strip 0)
    $s = New-Stack 'Vertical' '12,10,12,10'
    [void](Add-Kid $s (New-T $KocKisaAd[$O.Def.Id] 11.5 $C.Sub))
    $v = New-Stack 'Horizontal' '0,3,0,0'
    [void](Add-Kid $v (New-H (Format-K $O.Ort $O.Def.Dec) 17 $C.Text 'Bold'))
    [void](Add-Kid $v (New-T ("hedef {0}" -f (Format-K $O.Def.Hedef $O.Def.Dec)) 11.5 $C.Muted 'Normal' '8,3,0,0'))
    [void](Add-Kid $s $v)
    [void](Add-Cell $g $s 1)
    $b = New-Object Windows.Controls.Border; $b.CornerRadius = '10'; $b.Background = New-KocTon $renk 34; $b.Child = $g
    $b
}
function New-KocAliskanlik($K, [bool]$Anim) {
    $ac = New-Stack 'Vertical'
    [void](Add-Kid $ac (New-Etiket 'Bu hafta tek işin' '0,0,0,16'))
    if (-not $K.Liste.Count) {
        [void](Add-Kid $ac (New-H 'Birkaç maç oyna' 22))
        [void](Add-Kid $ac (New-Wrap ("Şu an {0} maçın kayıtlı. 5 maç olunca sana en çok kazandıracak tek şeyi burada söyleyeceğim." -f $K.Mac) 13 $C.Sub '0,8,0,0'))
        return (New-Card $ac '0' '26,22,26,22')
    }
    $a = $K.Liste[0]; $d = $a.Def; $tamam = $a.Fark -le 0
    $ust = New-Grid @('Auto', '*')
    [void](Add-Cell $ust (New-KocHalka (Get-KocOran $a) (Get-KocRenk $a.Fark) (Format-K $a.Ort $d.Dec) $KocBirim[$d.Id]) 0)
    $tx = New-Stack 'Vertical' '26,0,0,0'; $tx.VerticalAlignment = 'Center'
    $bas = New-H $(if ($tamam) { 'Hepsi hedefte, böyle devam' } else { $d.Ad }) 22 $(if ($tamam) { $C.Win } else { $C.Text }) 'Bold'; $bas.TextWrapping = 'Wrap'; $bas.TextTrimming = 'None'
    [void](Add-Kid $tx $bas)
    [void](Add-Kid $tx (New-Wrap $(if ($tamam) { 'Son maçlarında ölüm, minyon ve görüş hedefin üstünde.' } else { $d.Kisa }) 13 $C.Sub '0,6,0,14'))
    $row = New-Stack 'Horizontal'
    [void](Add-Kid $row (New-KocCift 'Şu an' (Format-K $a.Ort $d.Dec) (Get-KocRenk $a.Fark)))
    [void](Add-Kid $row (New-KocCift 'Hedef' ("{0} {1}" -f $(if ($d.Yon -eq 'az') { 'en çok' } else { 'en az' }), (Format-K $d.Hedef $d.Dec))))
    if ($null -ne $a.Once) {
        $iyi = if ($d.Yon -eq 'az') { $a.Son5 -le 0.85 * $a.Once } else { $a.Son5 -ge 1.15 * $a.Once }     # en az %15 fark yoksa gelişme sayma
        [void](Add-Kid $row (New-KocCift 'Son 5 maç' ("{0} · {1}" -f (Format-K $a.Son5 $d.Dec), $(if ($iyi) { 'iyiye gidiyor' } elseif ($tamam) { 'hedefte' } else { 'henüz düzelmedi' })) $(if ($iyi) { $C.Win } else { '' }) '0'))
    }
    [void](Add-Kid $tx $row)
    [void](Add-Cell $ust $tx 1)
    [void](Add-Kid $ac $ust)
    $diger = @($K.Liste | Select-Object -Skip 1)
    if ($diger.Count) {
        $cols = @(); for ($i = 0; $i -lt $diger.Count; $i++) { if ($i) { $cols += '12' }; $cols += '*' }
        $og = New-Grid $cols '0,22,0,0'
        for ($i = 0; $i -lt $diger.Count; $i++) { [void](Add-Cell $og (New-KocOlcu $diger[$i]) ($i * 2)) }
        [void](Add-Kid $ac $og)
    }
    $ol = @($K.Maclar | ForEach-Object { $_.olumler } | Where-Object { $_ -and $_.bolge })
    $not = "Son {0} maçına göre. Hedefler şimdilik genel değerler." -f $K.Mac
    if ($ol.Count -ge 10) {
        $top = $ol | Group-Object bolge | Sort-Object Count -Descending | Select-Object -First 1
        $hedef = @($ol | Where-Object { $_.hedefOncesi }).Count
        $not = ("En çok öldüğün yer {0} (%{1}). " -f $KocBolgeTr[[string]$top.Name], [int](100.0 * $top.Count / $ol.Count)) + $(if ($hedef) { "{0} ölümünün {1} tanesi rakip ejder ya da baron almadan hemen önce. " -f $ol.Count, $hedef } else { '' }) + $not
    }
    [void](Add-Kid $ac (New-Wrap $not 11.5 $C.Muted '0,16,0,0'))
    New-Card $ac '0' '26,22,26,22'
}

# ---- Son maçların: her maça koçun tek yorumu ----------------------------------------------------------
function New-KocMaclar($K, [bool]$Anim) {
    $mc = New-Stack 'Vertical'
    $bas = New-Grid @('*', 'Auto') '0,0,0,14'
    [void](Add-Cell $bas (New-Etiket 'Son maçların' '0') 0)
    $tum = New-T 'Tümü' 11.5 $C.Gold 'Bold'; $tum.Cursor = 'Hand'; $tum.Add_MouseLeftButtonUp({ Show-Page 'PageMatches' }); [void](Add-Cell $bas $tum 1)
    [void](Add-Kid $mc $bas)
    $games = @($K.Maclar | Sort-Object { [long]$_.zaman } -Descending | Select-Object -First 7)
    if (-not $games.Count) {
        [void](Add-Kid $mc (New-Wrap $(if ($st.Ok) { 'Maçların yükleniyor...' } else { 'League açılınca maçların burada görünür.' }) 12.5 $C.Muted))
        return (New-Card $mc '0' '20,22,20,14')
    }
    $odak = if ($K.Liste.Count -and $K.Liste[0].Fark -gt 0) { $K.Liste[0].Def } else { $null }
    $i = 0
    foreach ($g in $games) {
        $won = [bool]$g.kazandi; $renk = if ($won) { $C.Win } else { $C.Loss }
        $row = New-Grid @('Auto', '*', 'Auto', '3')
        [void](Add-Cell $row (New-ChampIcon ([int]$g.sampiyon) 38 '11' '12,10,12,10') 0)
        $nm = New-Stack 'Vertical'; $nm.VerticalAlignment = 'Center'
        [void](Add-Kid $nm (New-T (Get-CName ([int]$g.sampiyon)) 13.5 $C.Text 'Bold'))
        $yorum = $(if ($won) { 'Zafer' } else { 'Bozgun' }); $yr = $C.Sub
        if ($odak) {
            if ($odak.Tasiyici -and -not (Test-KocTasiyici $g)) { $yorum = 'Destek maçı' }
            else {
                $v = & $odak.Deger $g
                $ok = if ($odak.Yon -eq 'az') { $v -le $odak.Hedef } else { $v -ge $odak.Hedef }
                if ($ok) { $yorum = 'Hedefi tutturdun'; $yr = $C.Win } else { $yorum = $odak.MacKotu -f (Format-K $v $odak.MacDec); $yr = $(if ($won) { $C.Sub } else { '#F29A9E' }) }
            }
        }
        [void](Add-Kid $nm (New-T $yorum 11.5 $yr 'Normal' '0,2,0,0'))
        [void](Add-Cell $row $nm 1)
        $kd = New-Stack 'Vertical' '8,0,12,0'; $kd.VerticalAlignment = 'Center'
        $kl = New-T 'K / D / A' 9.5 $C.Muted 'Bold'; $kl.HorizontalAlignment = 'Right'; [void](Add-Kid $kd $kl)
        $kv = New-T ("{0} / {1} / {2}" -f $g.k, $g.d, $g.a) 12.5 $C.Text 'Bold' '0,2,0,0'; $kv.HorizontalAlignment = 'Right'; [void](Add-Kid $kd $kv)
        [void](Add-Cell $row $kd 2)
        $strip = New-Object Windows.Controls.Border; $strip.Background = Get-Br $renk; $strip.CornerRadius = '2'; $strip.Margin = '0,11,0,11'; [void](Add-Cell $row $strip 3)
        $wrap = New-Object Windows.Controls.Border; $wrap.CornerRadius = '12'; $wrap.Margin = '0,0,0,8'; $wrap.Background = New-KocTon $renk 44 -Sagda; $wrap.Child = $row
        $wrap.ToolTip = 'Maçın analizini aç'; $wrap.Cursor = 'Hand'; $wrap.Tag = [long]$g.id
        $wrap.Add_MouseLeftButtonUp({ Open-Mac ([long]$this.Tag) })
        [void](Add-Kid $mc $wrap)
        if ($Anim) { Start-Giris $wrap (260 + $i * 45) 8 }
        $i++
    }
    New-Card $mc '0' '20,22,20,14'
}

# ---- Ana sayfa: solda hedef ve alışkanlık, ortada durum kutuları, sağda maçlar ---------------------------------
# Ana sayfada görünen verinin imzası: profil her dakika yenilenir, sayfa yalnızca bir şey değiştiyse yeniden çizilir
function Get-HomeSig {
    $D = Get-KocDerece $st.Profile
    $a = @($st.Arsiv | Where-Object { $_ })
    $son = if ($a.Count) { ($a | ForEach-Object { [long]$_.zaman } | Measure-Object -Maximum).Maximum } else { 0 }
    $d = if ($D) { "$($D.Lig)|$($D.Kademe)|$($D.Lp)|$($D.G)|$($D.M)|$($D.EnLig)|$($D.EnKademe)|$($D.Canli)" } else { '-' }
    "$d|$($a.Count)|$son|$([bool]$st.Ok)|$([bool]$st.Profile)"
}
function Render-Home {
    $b = $ui.HomeBody; $b.Children.Clear()
    $anim = [bool]$st.AnimNext; $st.AnimNext = $false
    $st.HomeSig = Get-HomeSig
    $P = $st.Profile; $D = Get-KocDerece $P; $K = Get-KocAliskanliklar
    $hero = New-KocHedef $D $K $anim
    $mid = New-Object Windows.Controls.Grid
    foreach ($h in 1, 0, 1) {
        $rd = New-Object Windows.Controls.RowDefinition
        $rd.Height = if ($h) { New-Object Windows.GridLength 1, ([Windows.GridUnitType]::Star) } else { New-Object Windows.GridLength 16 }
        [void]$mid.RowDefinitions.Add($rd)
    }
    if ($D) {
        $top = $D.G + $D.M
        $sezon = if ($top) { New-KocKutu 'Bu sezon' ('%' + [int][Math]::Round(100.0 * $D.G / $top)) ("{0} galibiyet · {1} yenilgi" -f $D.G, $D.M) } else { New-KocKutu 'Bu sezon' '-' 'Henüz dereceli maç yok' }
        $yz = $KocTrYuzde[(Get-KocAnahtar $D.Lig $D.Kademe)]
        $en = if ($D.EnLig -and $D.EnLig -notin 'NONE', '') { "En yüksek: " + (Get-KocLigAd $D.EnLig $D.EnKademe) } else { '' }
        $sira = New-KocKutu "TR sıralaması" $(if ($null -ne $yz) { "Üst %" + (Format-K $yz $(if ($yz -lt 10) { 1 } else { 0 })) } else { '-' }) $en $C.Gold
    } else {
        $sezon = New-KocKutu 'Bu sezon' '-' 'Dereceli maç oynayınca dolar'
        $sira = New-KocKutu "TR sıralaması" '-' 'Derecen belli olunca görünür'
    }
    [void](Add-Cell $mid $sezon 0 0); [void](Add-Cell $mid $sira 0 2)
    $hab = New-KocAliskanlik $K $anim; $hab.Margin = '0,16,0,0'
    $mac = New-KocMaclar $K $anim
    # Sol: üstte hedef + durum kutuları, altta alışkanlık. Sağ: maçlar, sol sütunla aynı boyda.
    $ust = New-Grid @('*', '16', '232')
    [void](Add-Cell $ust $hero 0); [void](Add-Cell $ust $mid 2)
    $sol = New-Stack 'Vertical'
    [void](Add-Kid $sol $ust); [void](Add-Kid $sol $hab)
    $g = New-Grid @('*', '16', '348')
    [void](Add-Cell $g $sol 0); [void](Add-Cell $g $mac 2)
    [void](Add-Kid $b $g)
    if ($anim) { Start-Giris $hero 0; Start-Giris $mid 70; Start-Giris $hab 140; Start-Giris $mac 210 }
}
