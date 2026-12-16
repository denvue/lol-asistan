# Koç: ana sayfadaki "Hedef" ve "Bu haftanın alışkanlığı" kartları.
# Veri: st.Profile.Rank (istemci), st.Arsiv (lol-arsiv.ps1'in index'i), st.Lp (LP geçmişi).
# lol-app.ps1 bu dosyayı dot-source eder.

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
$KocBolgeTr = @{ ust = 'üst koridorda'; orta = 'orta koridorda'; alt = 'alt koridorda'; nehir = 'nehirde'; kendiOrman = 'kendi ormanında'
                 rakipOrman = 'rakip ormanda'; kendiUs = 'kendi üssünde'; rakipUs = 'rakip üste' }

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
    if ($gains.Count -ge 3) { @{ Lp = [Math]::Max(5, ($gains | Measure-Object -Average).Average); Olculdu = $true } } else { @{ Lp = 20.0; Olculdu = $false } }
}

# --- Alışkanlıklar: her biri arşivdeki bir ölçüye bağlı. Hedefler şimdilik geçici (koç kaynaklarındaki genel değerler);
#     derece ortalamaları toplandıkça veriyle değiştirilecek. --------------------------------------------------
function Get-KocAliskanliklar {
    $games = @($st.Arsiv | Where-Object { $_ } | Sort-Object { [long]$_.zaman } | Select-Object -Last 20)
    if ($games.Count -lt 5) { return @{ Mac = $games.Count; Liste = @() } }
    $tasiyici = @($games | Where-Object { [string]$_.rol -notlike '*SUPPORT*' -and $null -ne $_.cs10 })
    $defs = @(
        @{ Id = 'zincir'; Ad = 'Öldükten sonra takımını bekle'; Olcu = 'Maç başı zincirleme ölüm'; Hedef = 1.5; Yon = 'az'; Dec = 1; Set = $games
           Deger = { param($g) [double]$g.olumZincir }
           Neden = 'Doğar doğmaz tek başına geri dönünce kısa sürede yine ölüyorsun. Öldüysen takımın toplanana kadar minyon al, sonra birlikte ilerle.' }
        @{ Id = 'olum'; Ad = 'Daha az öl'; Olcu = 'Maç başı ölüm'; Hedef = 5.0; Yon = 'az'; Dec = 1; Set = $games
           Deger = { param($g) [double]$g.d }
           Neden = 'Her ölüm rakibe altın, sana kayıp zaman. Öldürme alamayacağın savaşa girmemek, girdiğin savaşı kazanmak kadar değerli.' }
        @{ Id = 'cs10'; Ad = 'İlk 10 dakikada minyon kaçırma'; Olcu = '10. dakikada minyon'; Hedef = 60.0; Yon = 'cok'; Dec = 0; Set = $tasiyici
           Deger = { param($g) [double]$g.cs10 }
           Neden = 'Minyon en güvenli altın kaynağı. 15 minyon bir öldürme eder; koridorda kaçan her dalga eşyanı geciktirir.' }
        @{ Id = 'gorus'; Ad = 'Totem koy, kontrol totemi al'; Olcu = 'Dakika başı görüş skoru'; Hedef = 0.6; Yon = 'cok'; Dec = 2; Set = $tasiyici
           Deger = { param($g) if ([double]$g.sure -gt 0) { [double]$g.gorus / [double]$g.sure } else { 0 } }
           Neden = 'Görüş sadece desteğin işi değil. Totemin olduğu yerde baskın yemezsin; üsse her dönüşte bir kontrol totemi al.' }
    )
    $out = @()
    foreach ($d in $defs) {
        $set = @($d.Set); if ($set.Count -lt 3) { continue }
        $vals = @($set | ForEach-Object { & $d.Deger $_ })
        $avg = ($vals | Measure-Object -Average).Average
        $fark = if ($d.Yon -eq 'az') { ($avg - $d.Hedef) / $d.Hedef } else { ($d.Hedef - $avg) / $d.Hedef }
        $son5 = @($vals | Select-Object -Last 5); $once = @($vals | Select-Object -First ([Math]::Max(0, $vals.Count - 5)))
        $out += @{ Id = $d.Id; Ad = $d.Ad; Olcu = $d.Olcu; Neden = $d.Neden; Hedef = $d.Hedef; Yon = $d.Yon; Dec = $d.Dec
                   Ort = $avg; Fark = $fark; Son = $vals[-1]; Mac = $set.Count
                   Son5 = ($son5 | Measure-Object -Average).Average
                   Once = $(if ($once.Count -ge 3) { ($once | Measure-Object -Average).Average } else { $null }) }
    }
    @{ Mac = $games.Count; Liste = @($out | Sort-Object { $_.Fark } -Descending); Maclar = $games }
}

function New-KocBar([double]$Oran, [string]$Renk) {
    $o = [Math]::Max(0.0, [Math]::Min(1.0, $Oran))
    $g = New-Object Windows.Controls.Grid; $g.Height = 10; $g.Margin = '0,12,0,6'
    $bg = New-Object Windows.Controls.Border; $bg.Background = Get-Br '#1F252F'; $bg.CornerRadius = '5'; [void]$g.Children.Add($bg)
    $in = New-Grid @("$([Math]::Max(0.001, $o))*", "$([Math]::Max(0.001, 1 - $o))*")
    $fill = New-Object Windows.Controls.Border; $fill.Background = Get-Br $Renk; $fill.CornerRadius = '5'; [void](Add-Cell $in $fill 0)
    [void]$g.Children.Add($in)
    $g
}

function Add-KocCards($Body, $P) {
    # ---- Hedef ---------------------------------------------------------------------------------------
    $q = $null
    if ($P -and $P.Rank) { if ($P.Rank.queueMap) { $q = $P.Rank.queueMap.RANKED_SOLO_5x5 }; if (-not $q) { $q = @($P.Rank.queues | Where-Object { $_.queueType -eq 'RANKED_SOLO_5x5' })[0] } }
    if ($q -and $q.tier -and [string]$q.tier -notin 'NONE', '') {
        $lig = [string]$q.tier; $kad = [string]$q.division; $lp = [int]$q.leaguePoints
        $renk = if ($TierRankColor.ContainsKey($lig)) { $TierRankColor[$lig] } else { $C.Accent }
        $hc = New-Stack 'Vertical'
        $sonraki = Get-KocSonraki $lig $kad
        $ust = New-Grid @('*', 'Auto')
        $sol = New-Stack 'Vertical'
        [void](Add-Kid $sol (New-T 'HEDEF' 11 $C.Muted 'SemiBold'))
        if ($sonraki) {
            $sr = if ($TierRankColor.ContainsKey($sonraki.Lig)) { $TierRankColor[$sonraki.Lig] } else { $C.Text }
            $baslik = New-Stack 'Horizontal' '0,6,0,0'
            [void](Add-Kid $baslik (New-T (Get-KocLigAd $lig $kad) 22 $renk 'Bold'))
            [void](Add-Kid $baslik (New-Glyph 'E72A' 14 $C.Muted '12,2,12,0'))
            [void](Add-Kid $baslik (New-T (Get-KocLigAd $sonraki.Lig $sonraki.Kademe) 22 $sr 'Bold'))
            [void](Add-Kid $sol $baslik)
            $kalan = [Math]::Max(0, 100 - $lp); $kz = Get-KocLpKazanc
            $gal = [Math]::Max(1, [int][Math]::Ceiling($kalan / $kz.Lp))
            $alt = "{0} LP · {1} LP kaldı · yaklaşık {2} galibiyet" -f $lp, $kalan, $gal
            [void](Add-Kid $sol (New-T $alt 13 $C.Sub 'Normal' '0,6,0,0'))
        } else {
            [void](Add-Kid $sol (New-T (Get-KocLigAd $lig $kad) 22 $renk 'Bold' '0,6,0,0'))
            [void](Add-Kid $sol (New-T "$lp LP · bu ligde sıralama LP ile belirlenir" 13 $C.Sub 'Normal' '0,6,0,0'))
        }
        [void](Add-Cell $ust $sol 0)
        $sag = New-Stack 'Vertical'; $sag.VerticalAlignment = 'Center'; $sag.HorizontalAlignment = 'Right'
        $yz = $KocTrYuzde[(Get-KocAnahtar $lig $kad)]
        if ($null -ne $yz) {
            $t = New-T ("TR'de üst %{0}" -f (Format-K $yz $(if ($yz -lt 10) { 1 } else { 0 }))) 16 $C.Text 'SemiBold'; $t.HorizontalAlignment = 'Right'; [void](Add-Kid $sag $t)
            if ($sonraki) {
                $ny = $KocTrYuzde[(Get-KocAnahtar $sonraki.Lig $sonraki.Kademe)]
                if ($null -ne $ny) { $t2 = New-T ("{0} olunca üst %{1}" -f (Get-KocLigAd $sonraki.Lig $sonraki.Kademe), (Format-K $ny $(if ($ny -lt 10) { 1 } else { 0 }))) 12 $C.Sub 'Normal' '0,4,0,0'; $t2.HorizontalAlignment = 'Right'; [void](Add-Kid $sag $t2) }
            }
        }
        $hl = [string]$q.highestTier
        if ($hl -and $hl -notin 'NONE', '') { $t3 = New-T ("En yüksek: {0}" -f (Get-KocLigAd $hl ([string]$q.highestDivision))) 12 $C.Muted 'Normal' '0,4,0,0'; $t3.HorizontalAlignment = 'Right'; [void](Add-Kid $sag $t3) }
        [void](Add-Cell $ust $sag 1)
        [void](Add-Kid $hc $ust)
        if ($sonraki) { [void](Add-Kid $hc (New-KocBar ($lp / 100.0) $renk)) }
        [void](Add-Kid $hc (New-T 'Galibiyet tahmini ortalama LP kazancına göre. Yüzdelik: TR dağılımı, 16 Aralık 2026.' 11 $C.Muted 'Normal' '0,4,0,0'))
        [void](Add-Kid $Body (New-Card $hc '0,0,0,16' '22'))
    } elseif ($P -and $P.Me) {
        $hc = New-Stack 'Vertical'
        [void](Add-Kid $hc (New-T 'HEDEF' 11 $C.Muted 'SemiBold'))
        [void](Add-Kid $hc (New-T 'Derecesiz' 22 $C.Text 'Bold' '0,6,0,0'))
        [void](Add-Kid $hc (New-Wrap 'Yerleştirme maçlarını bitirince derecen ve bir sonraki kademeye kalan mesafe burada görünür.' 13 $C.Sub '0,6,0,0'))
        [void](Add-Kid $Body (New-Card $hc '0,0,0,16' '22'))
    }

    # ---- Alışkanlık ----------------------------------------------------------------------------------
    if (-not $st.Arsiv) { return }
    $k = Get-KocAliskanliklar
    $ac = New-Stack 'Vertical'
    [void](Add-Kid $ac (New-T 'BU HAFTANIN ALIŞKANLIĞI' 11 $C.Accent 'SemiBold'))
    if (-not $k.Liste.Count) {
        [void](Add-Kid $ac (New-Wrap ("Maç arşivi birikiyor: {0} maç var. 5 maç olunca en çok kazandıracak alışkanlığı buradan söyleyeceğim." -f $k.Mac) 13 $C.Sub '0,8,0,0'))
        [void](Add-Kid $Body (New-Card $ac '0,0,0,16' '22')); return
    }
    $a = $k.Liste[0]
    if ($a.Fark -le 0) {
        [void](Add-Kid $ac (New-T 'Dört temel ölçünün hepsi hedefte' 20 $C.Win 'Bold' '0,6,0,0'))
        [void](Add-Kid $ac (New-Wrap 'Son maçlarında ölüm, minyon ve görüş hedefin üstünde. Böyle devam.' 13 $C.Sub '0,6,0,0'))
    } else {
        [void](Add-Kid $ac (New-T $a.Ad 20 $C.Text 'Bold' '0,6,0,0'))
        [void](Add-Kid $ac (New-Wrap $a.Neden 13 $C.Sub '0,6,0,10'))
        $sr = New-Stack 'Horizontal'
        [void](Add-Kid $sr (New-Chip ("{0}: {1}" -f $a.Olcu, (Format-K $a.Ort $a.Dec)) '#2A1719' $C.Loss '0,0,8,0' 12.5))
        [void](Add-Kid $sr (New-Chip ("Hedef: {0}{1}" -f $(if ($a.Yon -eq 'az') { 'en çok ' } else { 'en az ' }), (Format-K $a.Hedef $a.Dec)) '#1A1F29' $C.Sub '0,0,8,0' 12.5))
        $sonIyi = if ($a.Yon -eq 'az') { $a.Son -le $a.Hedef } else { $a.Son -ge $a.Hedef }
        [void](Add-Kid $sr (New-Chip ("Son maç: {0}" -f (Format-K $a.Son $a.Dec)) $(if ($sonIyi) { '#11261C' } else { '#1A1F29' }) $(if ($sonIyi) { $C.Win } else { $C.Sub }) '0,0,8,0' 12.5))
        [void](Add-Kid $ac $sr)
        if ($null -ne $a.Once) {
            # En az %15 fark yoksa "değişmedi" say: küçük oynamalar gelişme değil
            $iyilesti = if ($a.Yon -eq 'az') { $a.Son5 -le 0.85 * $a.Once } else { $a.Son5 -ge 1.15 * $a.Once }
            $tr = "Son 5 maç: {0} · önceki maçlar: {1} · {2}" -f (Format-K $a.Son5 $a.Dec), (Format-K $a.Once $a.Dec), $(if ($iyilesti) { 'iyiye gidiyor' } else { 'henüz düzelmedi' })
            [void](Add-Kid $ac (New-T $tr 12 $(if ($iyilesti) { $C.Win } else { $C.Muted }) 'Normal' '0,10,0,0'))
        }
    }
    # Diğer ölçüler
    $dg = New-Wrapp '0,14,0,0'
    foreach ($o in @($k.Liste | Select-Object -Skip 1)) {
        $col = if ($o.Fark -le 0) { $C.Win } elseif ($o.Fark -le 0.25) { $C.Warn } else { $C.Loss }
        [void](Add-Kid $dg (New-Chip ("{0}: {1} (hedef {2})" -f $o.Olcu, (Format-K $o.Ort $o.Dec), (Format-K $o.Hedef $o.Dec)) '#181D26' $col '0,0,8,6' 11.5))
    }
    [void](Add-Kid $ac $dg)
    # Ölüm yerleri
    $ol = @($k.Maclar | ForEach-Object { $_.olumler } | Where-Object { $_ -and $_.bolge })
    if ($ol.Count -ge 10) {
        $top = $ol | Group-Object bolge | Sort-Object Count -Descending | Select-Object -First 1
        $hedef = @($ol | Where-Object { $_.hedefOncesi }).Count
        $txt = "Ölümlerinin %{0}'i {1}." -f [int](100.0 * $top.Count / $ol.Count), $KocBolgeTr[[string]$top.Name]
        if ($hedef) { $txt += " {0} ölümünden {1} tanesi rakibin ejder ya da baron almasından hemen önce." -f $ol.Count, $hedef }
        [void](Add-Kid $ac (New-Wrap $txt 12 $C.Muted '0,6,0,0'))
    }
    [void](Add-Kid $ac (New-T ("Son {0} maçına göre. Hedefler geçici, derece ortalamaları toplandıkça güncellenecek." -f $k.Mac) 11 $C.Muted 'Normal' '0,8,0,0'))
    $card = New-Card $ac '0,0,0,16' '22'; $card.BorderBrush = Get-Br '#17403D'
    [void](Add-Kid $Body $card)
}
