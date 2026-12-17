# Koç ve ana sayfa. Ana sayfa üç soruya cevap verir: nereye gidiyorsun (Hedefin), bu hafta neye odaklan
# (Bu hafta tek işin), son maçlarında nasıl gitti (Son maçların). Gerisi diğer sekmelerde.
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

function New-KocBar([double]$Oran, [string]$Renk) {
    $o = [Math]::Max(0.0, [Math]::Min(1.0, $Oran))
    $g = New-Object Windows.Controls.Grid; $g.Height = 12; $g.Margin = '0,14,0,8'
    $bg = New-Object Windows.Controls.Border; $bg.Height = 4; $bg.Background = Get-Br '#1B212C'; $bg.VerticalAlignment = 'Center'; [void]$g.Children.Add($bg)
    $in = New-Grid @("$([Math]::Max(0.001, $o))*", 'Auto', "$([Math]::Max(0.001, 1 - $o))*")
    $fill = New-Object Windows.Controls.Border; $fill.Height = 4; $fill.Background = Get-Br $Renk; $fill.VerticalAlignment = 'Center'; [void](Add-Cell $in $fill 0)
    $tip = New-Object Windows.Shapes.Rectangle; $tip.Width = 8; $tip.Height = 8; $tip.Fill = Get-Br $Renk; $tip.Stroke = Get-Br '#0C1018'; $tip.StrokeThickness = 1; $tip.Margin = '-4,0,-4,0'; $tip.VerticalAlignment = 'Center'
    $tip.RenderTransformOrigin = '0.5,0.5'; $tip.RenderTransform = New-Object Windows.Media.RotateTransform 45
    [void](Add-Cell $in $tip 1)
    [void]$g.Children.Add($in)
    $g
}
function New-KocBaslik([string]$Text) { New-Etiket $Text '0,0,0,12' }
function New-KocIkili([string]$Sol, [string]$Sag, [string]$SolRenk = '', [string]$SagRenk = '') {
    $g = New-Grid @('*', 'Auto')
    [void](Add-Cell $g (New-T $Sol 12.5 $(if ($SolRenk) { $SolRenk } else { $C.Sub })) 0)
    [void](Add-Cell $g (New-T $Sag 12.5 $(if ($SagRenk) { $SagRenk } else { $C.Muted })) 1)
    $g
}

# ---- Hedefin -----------------------------------------------------------------------------------------
function Add-KocHedef($Body, $P) {
    $q = $null
    if ($P -and $P.Rank) { if ($P.Rank.queueMap) { $q = $P.Rank.queueMap.RANKED_SOLO_5x5 }; if (-not $q) { $q = @($P.Rank.queues | Where-Object { $_.queueType -eq 'RANKED_SOLO_5x5' })[0] } }
    $hc = New-Stack 'Vertical'
    [void](Add-Kid $hc (New-KocBaslik 'HEDEFİN'))
    if (-not ($q -and $q.tier -and [string]$q.tier -notin 'NONE', '')) {
        if (-not ($P -and $P.Me)) { return }
        [void](Add-Kid $hc (New-H 'Yerleştirme maçlarını bitir' 26))
        [void](Add-Kid $hc (New-Wrap 'Derecen belli olunca bir sonraki kademeye kalan yol burada görünür.' 13 $C.Sub '0,8,0,0'))
        [void](Add-Kid $Body (New-Card $hc '0,0,0,16' '24')); return
    }
    $lig = [string]$q.tier; $kad = [string]$q.division; $lp = [int]$q.leaguePoints
    $renk = if ($TierRankColor.ContainsKey($lig)) { $TierRankColor[$lig] } else { $C.Accent }
    $sonraki = Get-KocSonraki $lig $kad
    $yz = $KocTrYuzde[(Get-KocAnahtar $lig $kad)]
    $yzTxt = if ($null -ne $yz) { "TR'de üst %{0}" -f (Format-K $yz $(if ($yz -lt 10) { 1 } else { 0 })) } else { '' }
    $ust = New-Grid @('*', 'Auto')
    if ($sonraki) {
        $kalan = [Math]::Max(0, 100 - $lp); $kz = Get-KocLpKazanc
        $gal = [Math]::Max(1, [int][Math]::Ceiling($kalan / $kz))
        $big = "{0}{1} {2}{3} galibiyet" -f (Get-KocLigAd $sonraki.Lig $sonraki.Kademe), $KocEk[[string]$sonraki.Kademe], $(if ($kalan -le 15) { '' } else { 'yaklaşık ' }), $gal
        [void](Add-Cell $ust (New-H $big 26) 0)
    } else {
        [void](Add-Cell $ust (New-H ("{0} · {1} LP" -f (Get-KocLigAd $lig $kad), $lp) 26) 0)
    }
    if ($yzTxt) { [void](Add-Cell $ust (New-H $yzTxt 16 $C.Gold 'Bold') 1) }
    [void](Add-Kid $hc $ust)
    if ($sonraki) {
        [void](Add-Kid $hc (New-KocBar ($lp / 100.0) $renk))
        [void](Add-Kid $hc (New-T ("{0} · {1} LP" -f (Get-KocLigAd $lig $kad), $lp) 12.5 $renk 'SemiBold'))
    } else {
        [void](Add-Kid $hc (New-T 'Bu ligde sıralama LP ile belirlenir.' 12.5 $C.Muted 'Normal' '0,8,0,0'))
    }
    [void](Add-Kid $Body (New-Card $hc '0,0,0,16' '24'))
}

# ---- Bu hafta tek işin ---------------------------------------------------------------------------------
function Add-KocAliskanlik($Body, $K) {
    $ac = New-Stack 'Vertical'
    [void](Add-Kid $ac (New-KocBaslik 'BU HAFTA TEK İŞİN'))
    if (-not $K.Liste.Count) {
        [void](Add-Kid $ac (New-H 'Birkaç maç oyna' 22))
        [void](Add-Kid $ac (New-Wrap ("Şu an {0} maçın kayıtlı. 5 maç olunca sana en çok kazandıracak tek şeyi burada söyleyeceğim." -f $K.Mac) 13 $C.Sub '0,8,0,0'))
        [void](Add-Kid $Body (New-Card $ac '0,0,0,16' '24')); return
    }
    $a = $K.Liste[0]; $d = $a.Def
    if ($a.Fark -le 0) {
        [void](Add-Kid $ac (New-H 'Hepsi hedefte, böyle devam' 22 $C.Win))
        [void](Add-Kid $ac (New-Wrap 'Son maçlarında ölüm, minyon ve görüş hedefin üstünde.' 13 $C.Sub '0,8,0,0'))
    } else {
        [void](Add-Kid $ac (New-H $d.Ad 22))
        [void](Add-Kid $ac (New-Wrap $d.Kisa 13 $C.Sub '0,8,0,0'))
        [void](Add-Kid $ac (New-KocBar (Get-KocOran $a) (Get-KocRenk $a.Fark)))
        [void](Add-Kid $ac (New-KocIkili ($d.Sende -f (Format-K $a.Ort $d.Dec)) (Get-KocHedefYazi $d)))
    }
    # Ayrıntı: tıklayınca açılır
    $det = New-Stack 'Vertical' '0,12,0,0'; $det.Visibility = $(if ($st.KocAcik) { 'Visible' } else { 'Collapsed' })
    if ($a.Fark -gt 0 -and $null -ne $a.Once) {
        $iyi = if ($d.Yon -eq 'az') { $a.Son5 -le 0.85 * $a.Once } else { $a.Son5 -ge 1.15 * $a.Once }     # en az %15 fark yoksa gelişme sayma
        [void](Add-Kid $det (New-T ("Son 5 maçta {0}, öncesinde {1}: {2}" -f (Format-K $a.Son5 $d.Dec), (Format-K $a.Once $d.Dec), $(if ($iyi) { 'iyiye gidiyor' } else { 'henüz düzelmedi' })) 12.5 $(if ($iyi) { $C.Win } else { $C.Sub }) 'Normal' '0,0,0,10'))
    }
    foreach ($o in @($K.Liste | Select-Object -Skip 1)) {
        $r = New-KocIkili ($o.Def.Sende -f (Format-K $o.Ort $o.Def.Dec)) (Get-KocHedefYazi $o.Def) (Get-KocRenk $o.Fark); $r.Margin = '0,0,0,6'
        [void](Add-Kid $det $r)
    }
    $ol = @($K.Maclar | ForEach-Object { $_.olumler } | Where-Object { $_ -and $_.bolge })
    if ($ol.Count -ge 10) {
        $top = $ol | Group-Object bolge | Sort-Object Count -Descending | Select-Object -First 1
        $hedef = @($ol | Where-Object { $_.hedefOncesi }).Count
        $txt = "En çok öldüğün yer: {0} (%{1})." -f $KocBolgeTr[[string]$top.Name], [int](100.0 * $top.Count / $ol.Count)
        if ($hedef) { $txt += " {0} ölümünün {1} tanesi rakip ejder ya da baron almadan hemen önce." -f $ol.Count, $hedef }
        [void](Add-Kid $det (New-Wrap $txt 12.5 $C.Sub '0,6,0,0'))
    }
    [void](Add-Kid $det (New-T ("Son {0} maçına göre. Hedefler şimdilik genel değerler." -f $K.Mac) 11.5 $C.Muted 'Normal' '0,8,0,0'))
    $lnk = New-T $(if ($st.KocAcik) { 'Ayrıntıyı gizle' } else { 'Diğer ölçüleri göster' }) 12.5 $C.Accent 'Normal' '0,12,0,0'
    $lnk.Cursor = [Windows.Input.Cursors]::Hand; $lnk.HorizontalAlignment = 'Left'; $lnk.Tag = $det
    $lnk.Add_MouseLeftButtonUp({
        $st.KocAcik = -not $st.KocAcik
        $this.Tag.Visibility = $(if ($st.KocAcik) { 'Visible' } else { 'Collapsed' })
        $this.Text = $(if ($st.KocAcik) { 'Ayrıntıyı gizle' } else { 'Diğer ölçüleri göster' })
    })
    [void](Add-Kid $ac $lnk); [void](Add-Kid $ac $det)
    [void](Add-Kid $Body (New-Card $ac '0,0,0,16' '24'))
}

# ---- Son maçların: her maça koçun tek yorumu ----------------------------------------------------------
function Add-KocMaclar($Body, $K, $P) {
    $games = @($K.Maclar | Sort-Object { [long]$_.zaman } -Descending | Select-Object -First 5)
    $mc = New-Stack 'Vertical'
    [void](Add-Kid $mc (New-KocBaslik 'SON MAÇLARIN'))
    if (-not $games.Count) {
        # Arşiv yoksa istemcinin maç geçmişine düş
        $hist = @(); if ($P -and $P.Hist) { $hist = @($P.Hist.games.games | Sort-Object { [long]$_.gameCreation } -Descending | Select-Object -First 5) }
        if (-not $hist.Count) { [void](Add-Kid $mc (New-T $(if ($st.Ok) { 'Maçların yükleniyor...' } else { 'League açılınca burada görünür.' }) 12.5 $C.Muted)) }
        foreach ($g in $hist) { [void](Add-Kid $mc (New-MatchRow $g)) }
        [void](Add-Kid $Body (New-Card $mc '0,0,0,16' '24')); return
    }
    $odak = if ($K.Liste.Count -and $K.Liste[0].Fark -gt 0) { $K.Liste[0].Def } else { $null }
    $i = 0
    foreach ($g in $games) {
        $won = [bool]$g.kazandi
        $row = New-Grid @('Auto', 'Auto', '*', 'Auto')
        $dot = New-Object Windows.Shapes.Rectangle; $dot.Width = 7; $dot.Height = 7; $dot.RenderTransformOrigin = '0.5,0.5'; $dot.RenderTransform = New-Object Windows.Media.RotateTransform 45; $dot.Fill = Get-Br $(if ($won) { $C.Win } else { $C.Loss }); $dot.Margin = '2,0,14,0'; $dot.VerticalAlignment = 'Center'
        $dot.ToolTip = $(if ($won) { 'Zafer' } else { 'Bozgun' })
        [void](Add-Cell $row $dot 0)
        [void](Add-Cell $row (New-ChampIcon ([int]$g.sampiyon) 32 '3' '0,0,12,0') 1)
        $nm = New-Stack 'Horizontal'
        [void](Add-Kid $nm (New-H (Get-CName ([int]$g.sampiyon)) 15 $C.Text 'Bold'))
        [void](Add-Kid $nm (New-T ("{0}/{1}/{2}" -f $g.k, $g.d, $g.a) 12.5 $C.Sub 'Normal' '10,0,0,0'))
        [void](Add-Cell $row $nm 2)
        $yorum = ''; $yr = $C.Muted
        if ($odak) {
            if ($odak.Tasiyici -and -not (Test-KocTasiyici $g)) { $yorum = 'Destek maçı' }
            else {
                $v = & $odak.Deger $g
                $ok = if ($odak.Yon -eq 'az') { $v -le $odak.Hedef } else { $v -ge $odak.Hedef }
                if ($ok) { $yorum = 'Hedefi tutturdun'; $yr = $C.Win } else { $yorum = $odak.MacKotu -f (Format-K $v $odak.MacDec); $yr = $(if ($won) { $C.Sub } else { $C.Loss }) }
            }
        }
        [void](Add-Cell $row (New-T $yorum 12.5 $yr) 3)
        $wrap = New-Object Windows.Controls.Border; $wrap.Padding = '0,10'; $wrap.Child = $row
        if ($i -gt 0) { $wrap.BorderBrush = Get-Br $C.Line; $wrap.BorderThickness = '0,1,0,0' }
        [void](Add-Kid $mc $wrap); $i++
    }
    [void](Add-Kid $Body (New-Card $mc '0,0,0,16' '24'))
}

# ---- Ana sayfa -----------------------------------------------------------------------------------------
function Render-Home {
    $b = $ui.HomeBody; $b.Children.Clear()
    $P = $st.Profile
    $top = New-Grid @('Auto', '*', 'Auto') '2,0,2,18'
    if ($P -and $P.Me) {
        $me = $P.Me
        $ring = New-Object Windows.Controls.Border; $ring.BorderBrush = Get-Br $C.Gold; $ring.BorderThickness = '1.5'; $ring.CornerRadius = '23'; $ring.Padding = '2'; $ring.Margin = '0,0,14,0'
        $ring.Child = New-Icon (Get-ImgSrc 'profileicon' ([string]$me.profileIconId)) 38 '19'
        [void](Add-Cell $top $ring 0)
        $nm = New-Stack 'Horizontal'
        [void](Add-Kid $nm (New-H ([string]$me.gameName) 20))
        [void](Add-Kid $nm (New-T " #$($me.tagLine)" 13 $C.Muted 'Normal' '4,3,0,0'))
        [void](Add-Cell $top $nm 1)
        [void](Add-Cell $top (New-T (ConvertTo-Etiket "Seviye $($me.summonerLevel)") 10.5 $C.Sub 'SemiBold') 2)
    } else {
        [void](Add-Cell $top (New-Icon (Join-Path $AppDir 'logo.png') 36 '18' -Margin '0,0,12,0') 0)
        [void](Add-Cell $top (New-H $(if ($st.Ok) { 'Profil yükleniyor...' } else { 'League kapalı' }) 20) 1)
        if (-not $st.Ok) { [void](Add-Cell $top (New-T 'Açınca derecen ve yeni maçların gelir' 12.5 $C.Muted) 2) }
    }
    [void](Add-Kid $b $top)
    Add-KocHedef $b $P
    $k = Get-KocAliskanliklar
    Add-KocAliskanlik $b $k
    Add-KocMaclar $b $k $P
}
