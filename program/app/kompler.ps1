# Ascendo: TFT Komplari (statik komp kademe listesi)
# Not: Riot kurali geregi canli ya da duruma gore oneri yok, rakip izlenmez, istatistik sayisi gosterilmez; yalniz kademe (S ... D).
#      Liste mac oncesi bilinen, oyundaki duruma gore degismeyen veridir (data\tft-kompler.json).

$TftDb = Read-J (Join-Path $DataDir 'tft-kompler.json')
$TftCostCol = @{ 1 = '#8F97A3'; 2 = '#3DB870'; 3 = '#4DA3FF'; 4 = '#C06BEB'; 5 = '#E5A000'; 7 = '#F0545C' }   # maliyet çerçevesi (7: özel birim)
$TftLvlCol = @{ b = @('#2C2019', '#E0A070'); s = @('#262B33', '#D5DEE8'); g = @('#322A15', '#F2CF6B'); u = @('#301C15', '#F59466'); p = @('#241D33', '#CDA8FF') }   # özellik basamağı: zemin, yazı
$TftZorCol = @{ Kolay = '#3DD68C'; Orta = '#F5B342'; Zor = '#F0545C' }

# Simge: indirilmişse diskten, değilse Data Dragon'dan (verinin doğrulandığı sürüm)
function Get-TftImg([string]$Kind, [string]$Id) {
    $n = "$Kind-$Id.png"
    if ($ImgHave.Contains($n)) { return (Join-Path $ImgDir $n) }
    "https://ddragon.leagueoflegends.com/cdn/$($TftDb['dd'])/img/$Kind/$Id.png"
}
function Get-TftTempoTur([string]$Tempo) { if ($Tempo -like 'Seviye*') { 'rolle' } elseif ($Tempo -like 'Hızlı*') { 'hizli' } else { 'standart' } }

# Zorluk ve tempo süzgeci + arama (komp adı, şampiyon adı, özellik adı)
function Test-TftKomp($K, [string]$Q) {
    if ([string]$st.TftZor -and [string]$K['zor'] -ne [string]$st.TftZor) { return $false }
    if ([string]$st.TftTempo -and (Get-TftTempoTur ([string]$K['tempo'])) -ne [string]$st.TftTempo) { return $false }
    if (-not $Q) { return $true }
    if ((ConvertTo-Fold ([string]$K['ad'])) -like "*$Q*") { return $true }
    foreach ($u in $K['sampiyon']) { if ((ConvertTo-Fold ([string]$TftDb['sampiyon'][[string]$u[0]]['n'])) -like "*$Q*") { return $true } }
    foreach ($o in $K['ozel']) { if ((ConvertTo-Fold ([string]$TftDb['ozellik'][[string]$o[0]])) -like "*$Q*") { return $true } }
    $false
}

# Özellik hapı: simge + basamak sayısı + ad (tekil özelliklerde ad yalnız ipucunda)
function New-TftTrait($O) {
    $id = [string]$O[0]; $n = [int]$O[1]; $lv = [string]$O[2]
    $col = $TftLvlCol[$lv]; if (-not $col) { $col = $TftLvlCol['b'] }
    $ad = [string]$TftDb['ozellik'][$id]
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Br $col[0]; $b.CornerRadius = '8'; $b.Padding = '7,3'; $b.Margin = '0,0,5,5'; $b.ToolTip = "$ad · $n"
    $h = New-Stack 'Horizontal'
    $im = New-Object Windows.Controls.Image; $im.Width = 14; $im.Height = 14; $im.Margin = '0,0,5,0'; $im.Source = New-Bmp (Get-TftImg 'tft-trait' $id); $im.VerticalAlignment = 'Center'
    [void](Add-Kid $h $im)
    [void](Add-Kid $h (New-T ([string]$n) 11.5 $col[1] 'Bold'))
    if ($lv -ne 'u') { [void](Add-Kid $h (New-T $ad 11 $col[1] 'Normal' '5,0,0,0')) }
    $b.Child = $h
    $b
}

# Şampiyon: maliyet renkli çerçeve, 3 yıldız hedefi, taşıyıcı (altın ad), açılması gereken (kilit)
function New-TftUnit($U, [bool]$Carry) {
    $id = [string]$U[0]; $star = [int]$U[1]; $lock = [int]$U[2]
    $ch = $TftDb['sampiyon'][$id]; $name = [string]$ch['n']; $cost = [int]$ch['c']
    $s = New-Stack 'Vertical' '0,0,6,4'; $s.Width = 52
    $g = New-Object Windows.Controls.Grid; $g.Width = 46; $g.Height = 46; $g.HorizontalAlignment = 'Center'
    $ic = New-Icon (Get-TftImg 'tft-champion' $id) 46 '11' ''
    $cc = $TftCostCol[$cost]; if (-not $cc) { $cc = $TftCostCol[1] }
    $ic.BorderBrush = Get-Br $cc; $ic.BorderThickness = '2'
    [void]$g.Children.Add($ic)
    if ($lock) {
        $lb = New-Object Windows.Controls.Border; $lb.Width = 17; $lb.Height = 17; $lb.CornerRadius = '6'; $lb.Background = Get-Br '#E6141416'
        $lb.HorizontalAlignment = 'Right'; $lb.VerticalAlignment = 'Bottom'
        $lg = New-Glyph 'E72E' 9 '#F5F5F6'; $lg.HorizontalAlignment = 'Center'; $lb.Child = $lg
        [void]$g.Children.Add($lb)
    }
    [void](Add-Kid $s $g)
    $st3 = New-T $(if ($star -ge 3) { '★★★' } else { ' ' }) 9 '#F2CF6B'; $st3.HorizontalAlignment = 'Center'; [void](Add-Kid $s $st3)
    $nm = New-T $name 10 $(if ($Carry) { $C.Gold } else { $C.Sub }) $(if ($Carry) { 'Bold' } else { 'Normal' }); $nm.HorizontalAlignment = 'Center'; [void](Add-Kid $s $nm)
    $tip = "$name · $cost altın"
    if ($Carry) { $tip += ' · taşıyıcı' }
    if ($star -ge 3) { $tip += ' · 3 yıldız hedefi' }
    if ($lock) { $tip += ' · kilidi açılmalı' }
    $s.ToolTip = $tip
    $s
}

# Tek komp satırı: solda ad, tempo, zorluk ve not; sağda özellikler ve kadro
function New-TftRow($K) {
    $row = New-Object Windows.Controls.Border
    $row.Background = Get-Br '#1C1C20'; $row.CornerRadius = '14'; $row.Padding = '14,12,10,8'; $row.Margin = '0,0,0,8'
    $g = New-Grid @('230', '*')
    $left = New-Stack 'Vertical' '0,0,16,0'
    $nm = New-H ([string]$K['ad']) 15 $C.Text 'Bold'; $nm.TextWrapping = 'Wrap'
    [void](Add-Kid $left $nm)
    $chips = New-Stack 'Horizontal' '0,7,0,0'
    [void](Add-Kid $chips (New-Chip ([string]$K['tempo']) '#26262B' $C.Sub '0,0,6,0' 11))
    [void](Add-Kid $chips (New-Chip ([string]$K['zor']) '#26262B' $TftZorCol[[string]$K['zor']] '0' 11))
    [void](Add-Kid $left $chips)
    [void](Add-Kid $left (New-Wrap ([string]$K['not']) 11 $C.Muted '0,8,0,0'))
    [void](Add-Cell $g $left 0)
    $right = New-Stack 'Vertical'
    $tw = New-Wrapp '0,0,0,3'
    foreach ($o in $K['ozel']) { [void](Add-Kid $tw (New-TftTrait $o)) }
    [void](Add-Kid $right $tw)
    $uw = New-Wrapp
    $carry = @($K['tasiyici'])
    foreach ($u in $K['sampiyon']) { [void](Add-Kid $uw (New-TftUnit $u ($carry -contains [string]$u[0]))) }
    [void](Add-Kid $right $uw)
    [void](Add-Cell $g $right 1)
    $row.Child = $g
    $row
}

# Satırlar parça parça eklenir (pencere donmasın)
function Step-TftRows {
    $q = $st.TftKuyruk
    if (-not $q -or $st.Page -ne 'PageComps') { $st.TftKuyruk = $null; $tftTimer.Stop(); return }
    try {
        $son = [Math]::Min($q.List.Count, $q.Next + 3)
        for ($i = $q.Next; $i -lt $son; $i++) { [void](Add-Kid $q.List[$i][0] (New-TftRow $q.List[$i][1])) }
        $q.Next = $son
        if ($son -ge $q.List.Count) { $st.TftKuyruk = $null; $tftTimer.Stop() }
    } catch { $st.TftKuyruk = $null; $tftTimer.Stop(); Write-AppLog "TFT komp listesi tamamlanamadı: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)" }
}
$tftTimer = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)
$tftTimer.Interval = [TimeSpan]::FromMilliseconds(12)
$tftTimer.Add_Tick({ Step-TftRows })
$tftSearchTimer = New-Object Windows.Threading.DispatcherTimer
$tftSearchTimer.Interval = [TimeSpan]::FromMilliseconds(220)
$tftSearchTimer.Add_Tick({ $tftSearchTimer.Stop(); Fill-Comps })

# Kademe kartlarını (süzgece göre) yeniden doldurur
function Fill-Comps {
    $h = $st.TftHost
    if (-not $h -or -not $TftDb) { return }
    $tftTimer.Stop(); $h.Children.Clear(); $st.TftKuyruk = $null
    $q = ConvertTo-Fold ([string]$st.TftAra)
    $queue = New-Object Collections.ArrayList
    foreach ($t in 'S', 'A', 'B', 'C', 'D') {
        $list = @($TftDb['komp'] | Where-Object { [string]$_['k'] -eq $t -and (Test-TftKomp $_ $q) })
        if (-not $list.Count) { continue }
        $grid = New-Grid @('62', '*')
        $badge = New-TierBadge $t 46 16; $badge.Height = 30; $badge.VerticalAlignment = 'Top'; $badge.Margin = '0,10,0,0'
        [void](Add-Cell $grid $badge 0)
        $col = New-Stack 'Vertical'; [void](Add-Cell $grid $col 1)
        [void](Add-Kid $h (New-Card $grid '0,0,0,12' '14,12,14,4'))
        foreach ($k in $list) { [void]$queue.Add(@($col, $k)) }
    }
    if (-not $queue.Count) { [void](Add-Kid $h (New-Empty 'E721' 'Eşleşen komp yok' 'Arama, zorluk veya tempo süzgecini değiştir.')); return }
    $st.TftKuyruk = @{ List = $queue; Next = 0 }
    $tftTimer.Start()
}

function New-TftPills([string]$Group, [string]$Key, $Items) {
    $s = New-Stack 'Horizontal' '0,0,14,0'
    foreach ($m in $Items) {
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.Resources['Pill']; $rb.Content = $m[1]; $rb.GroupName = $Group
        $rb.Tag = @{ Key = $Key; Val = $m[0] }
        $rb.IsChecked = ([string]$st[$Key] -eq $m[0])
        $rb.Add_Checked({ $st[[string]$this.Tag.Key] = [string]$this.Tag.Val; Fill-Comps })
        [void](Add-Kid $s $rb)
    }
    $s
}

function Render-Comps {
    $b = $ui.CompsBody; $b.Children.Clear(); $tftTimer.Stop(); $st.TftKuyruk = $null; $st.TftHost = $null
    if (-not $TftDb) {
        [void](Add-Kid $b (New-PageTitle 'TFT Kompları' 'Takım Savaşı Taktikleri'))
        [void](Add-Kid $b (New-Empty 'E7BA' 'Komp verisi yok' 'data\tft-kompler.json bulunamadı. Programı kurulum dosyasıyla yeniden kurunca gelir.'))
        return
    }
    $tarih = [string]$TftDb['tarih']
    try { $tarih = [datetime]::ParseExact($tarih, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture).ToString('d MMMM yyyy', $TrCult) } catch { }
    [void](Add-Kid $b (New-PageTitle 'TFT Kompları' "Set $($TftDb['set']) · Yama $($TftDb['yama']) · veri tarihi $tarih · göreceli kademe sıralaması"))
    $bar = New-Grid @('Auto', 'Auto', '*') '0,0,0,16'
    [void](Add-Cell $bar (New-TftPills 'tftzor' 'TftZor' @(@('', 'Her zorluk'), @('Kolay', 'Kolay'), @('Orta', 'Orta'), @('Zor', 'Zor'))) 0)
    [void](Add-Cell $bar (New-TftPills 'tfttempo' 'TftTempo' @(@('', 'Her tempo'), @('rolle', 'Rolle'), @('hizli', 'Hızlı'), @('standart', 'Standart'))) 1)
    $tb = New-Object Windows.Controls.TextBox; $tb.Style = $win.Resources['Search']; $tb.Tag = 'Komp, şampiyon, özellik...'; $tb.Width = 220; $tb.HorizontalAlignment = 'Right'; $tb.Text = [string]$st.TftAra
    $tb.Add_TextChanged({ $st.TftAra = $this.Text; $tftSearchTimer.Stop(); $tftSearchTimer.Start() })
    [void](Add-Cell $bar $tb 2)
    [void](Add-Kid $b $bar)
    $host1 = New-Stack 'Vertical'; $st.TftHost = $host1; [void](Add-Kid $b $host1)
    [void](Add-Kid $b (New-Wrap 'Kademeler göreceli bir sıralamadır; MetaTFT''in herkese açık komp listesinden (dereceli, Platin+) alınmıştır. Kazanma oranı ve ortalama sıra gösterilmez. Liste maç öncesi bilgidir: oyundaki durumuna göre değişmez, rakipleri izlemez. Çerçeve rengi maliyeti (gri 1, yeşil 2, mavi 3, mor 4, altın 5, kırmızı 7: özel birim), ★★★ üç yıldız hedefini, altın ad taşıyıcıyı, kilit simgesi açılması gereken şampiyonu gösterir.' 11.5 $C.Muted '2,4,0,0'))
    Fill-Comps
}
