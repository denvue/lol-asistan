# Ascendo: Takviyeler (ARAM Şamata + Arena), seçimde şampiyon kartı, istemcide tıkla-seç / tıkla-banla
# Not: Riot kuralı gereği takviyelerde kazanma oranı gösterilmez; yalnız kademe (S+ ... D) gösterilir.

$AugDb = Read-J (Join-Path $DataDir 'takviye.json')
$TierColor['D'] = 'D9626B'
$AugTagTr = @{ kDamage = 'Hasar'; kUtility = 'Fayda'; kResilience = 'Dayanıklılık'; kGeneral = 'Genel'; kSpeed = 'Hız'; kAlly = 'Takım'; kEconomy = 'Ekonomi'; kQuest = 'Görev'; kQuestline = 'Görev' }
$AugRarCol = @{ S = '#AEB9C6'; G = '#E0B354'; P = '#C06BEB' }
$AugRarTr = @{ S = 'Gümüş'; G = 'Altın'; P = 'Prizmatik' }
$AugRarOrder = @{ P = 0; G = 1; S = 2 }
$AugTierOrder = 'S+', 'S', 'A', 'B', 'C', 'D'
$AugName = @{}          # istemcinin dilindeki isimler (istemci açıkken güncellenir)
$ClassTr = @{ Fighter = 'Dövüşçü'; Tank = 'Tank'; Mage = 'Büyücü'; Assassin = 'Suikastçı'; Marksman = 'Nişancı'; Support = 'Destek' }

function Get-AugName([string]$Id) {
    if ($AugName.ContainsKey($Id)) { return $AugName[$Id] }
    [string]$AugDb['aug'][$Id]['n']
}
function Get-AugIconSrc([string]$Id) {
    $n = "takviye-$Id.png"
    if ($ImgHave.Contains($n)) { Join-Path $ImgDir $n } else { $null }
}
function Get-ModeTier([string]$Mode, [int]$Cid) {
    if (-not $AugDb) { return '' }
    $m = $AugDb["${Mode}Champ"]
    if ($m -and $m.ContainsKey("$Cid")) { [string]$m["$Cid"] } else { '' }
}
function Get-QueueMode([int]$Q) {
    if ($Q -in 1700, 1710) { 'arena' } elseif ($Q -eq 2400) { 'mayhem' } elseif ($Q -eq 450) { 'aram' } else { 'sr' }
}

# --- Takviye simgeleri ve istemci dilindeki isimler: istemci açıkken yerelden (127.0.0.1) indirilir -----
function Start-AugIcons {
    if ($st.AugBusy -or -not $st.Ok -or -not $st.Cred -or -not $AugDb -or $Ekran) { return }
    $need = New-Object Collections.ArrayList
    foreach ($id in @($AugDb['aug'].Keys)) { if (-not $ImgHave.Contains("takviye-$id.png")) { [void]$need.Add("$id|" + [string]$AugDb['aug'][$id]['i']) } }
    $wantNames = -not $st.AugNames
    if (-not $need.Count -and -not $wantNames) { return }
    $st.AugBusy = $true
    Start-Bg {
        param($Root, $Cred, $ImgDir, $Need, $WantNames)
        . (Join-Path $Root 'lcu-common.ps1')
        $got = New-Object Collections.ArrayList; $names = @{}; $fail = 0; $err = ''
        try {
            $wc = New-LcuWebClient $Cred
            foreach ($x in $Need) {
                $p = ([string]$x) -split '\|', 2
                try {
                    $bytes = $wc.DownloadData("https://127.0.0.1:$($Cred.Port)/lol-game-data/assets/$($p[1])")
                    if ($bytes.Length -gt 200) { [IO.File]::WriteAllBytes((Join-Path $ImgDir "takviye-$($p[0]).png"), $bytes); [void]$got.Add("takviye-$($p[0]).png") } else { $fail++ }
                } catch { $fail++; if (-not $err) { $err = $_.Exception.Message } }
            }
            if ($WantNames) {
                $raw = $wc.DownloadString("https://127.0.0.1:$($Cred.Port)/lol-game-data/assets/v1/cherry-augments.json")
                foreach ($a in ($raw | ConvertFrom-Json)) { if ($a.nameTRA) { $names[[string]$a.id] = [string]$a.nameTRA } }
            }
            $wc.Dispose()
        } catch { }
        @{ Got = @($got); Names = $names; Fail = $fail; Err = $err }
    } @($Root, $st.Cred, $ImgDir, @($need), $wantNames) {
        param($r)
        $st.AugBusy = $false
        if (-not $r) { Write-AppLog 'Takviye simgeleri: iş sonuç vermedi'; return }
        if ([int]$r.Fail -gt 0 -or @($r.Got).Count) { Write-AppLog "Takviye simgeleri: $(@($r.Got).Count) indirildi, $($r.Fail) olmadı $($r.Err)" }
        foreach ($f in @($r.Got)) { [void]$ImgHave.Add([string]$f) }
        if ($r.Names -and $r.Names.Count) { foreach ($k in @($r.Names.Keys)) { if ($AugDb['aug'].ContainsKey($k)) { $AugName[$k] = [string]$r.Names[$k] } }; $st.AugNames = $true }
        if (@($r.Got).Count -and $st.Page -eq 'PageAugs') { Fill-Augs }
    }
}

# --- Takviye kutucuğu ---------------------------------------------------------------------------------
function New-AugTile([string]$Id) {
    $a = $AugDb['aug'][$Id]; $rar = [string]$a['r']; $name = Get-AugName $Id
    $tile = New-Object Windows.Controls.Border
    $tile.Width = 88; $tile.Margin = '0,0,6,8'; $tile.Padding = '4,7,4,5'; $tile.CornerRadius = '12'; $tile.Background = Get-Br '#00000000'
    $s = New-Stack 'Vertical'
    $src = Get-AugIconSrc $Id
    $ic = New-Icon $src 50 '14' ''
    $ic.HorizontalAlignment = 'Center'; $ic.BorderBrush = Get-Br $AugRarCol[$rar]; $ic.BorderThickness = '2'
    if (-not $src) { $q = New-T $name.Substring(0, 1) 18 $C.Muted 'Bold'; $q.HorizontalAlignment = 'Center'; $ic.Child = $q }
    [void](Add-Kid $s $ic)
    $nm = New-T $name 10.5 $C.Text 'SemiBold' '0,6,0,0'
    $nm.TextWrapping = 'Wrap'; $nm.TextAlignment = 'Center'; $nm.MaxHeight = 30; $nm.HorizontalAlignment = 'Center'
    [void](Add-Kid $s $nm)
    $tags = @(@($a['t']) | ForEach-Object { $AugTagTr[[string]$_] } | Where-Object { $_ } | Select-Object -Unique)
    $tile.ToolTip = $name + ' · ' + $AugRarTr[$rar] + $(if ($tags.Count) { ' · ' + ($tags -join ', ') } else { '' })
    $tile.Child = $s
    $tile.Add_MouseEnter({ $this.Background = Get-Br '#222226' })
    $tile.Add_MouseLeave({ $this.Background = Get-Br '#00000000' })
    $tile
}

function Step-AugTiles {
    $q = $st.AugQ2
    if (-not $q -or $st.Page -ne 'PageAugs') { $st.AugQ2 = $null; $augTimer.Stop(); return }
    try {
        $son = [Math]::Min($q.List.Count, $q.Next + 8)
        for ($i = $q.Next; $i -lt $son; $i++) { [void](Add-Kid $q.List[$i][0] (New-AugTile ([string]$q.List[$i][1]))) }
        $q.Next = $son
        if ($son -ge $q.List.Count) { $st.AugQ2 = $null; $augTimer.Stop() }
    } catch { $st.AugQ2 = $null; $augTimer.Stop(); Write-AppLog "Takviye listesi tamamlanamadı: $($_.Exception.Message)" }
}
$augTimer = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)
$augTimer.Interval = [TimeSpan]::FromMilliseconds(12)
$augTimer.Add_Tick({ Step-AugTiles })
$augSearchTimer = New-Object Windows.Threading.DispatcherTimer
$augSearchTimer.Interval = [TimeSpan]::FromMilliseconds(220)
$augSearchTimer.Add_Tick({ $augSearchTimer.Stop(); Fill-Augs })

# Tier satırlarını (süzgece göre) yeniden doldurur; kutucuklar parça parça eklenir
function Fill-Augs {
    $h = $st.AugHost
    if (-not $h -or -not $AugDb) { return }
    $augTimer.Stop(); $h.Children.Clear(); $st.AugQ2 = $null
    $mode = [string]$st.AugMode; $map = $AugDb[$mode]; $rarF = [string]$st.AugRar; $q = ConvertTo-Fold ([string]$st.AugQ)
    $queue = New-Object Collections.ArrayList
    foreach ($t in $AugTierOrder) {
        $ids = @(@($map.Keys) | Where-Object { [string]$map[$_] -eq $t } | Where-Object {
            $a = $AugDb['aug'][$_]
            ((-not $rarF) -or ([string]$a['r'] -eq $rarF)) -and ((-not $q) -or ((ConvertTo-Fold (Get-AugName $_)) -like "*$q*") -or ((ConvertTo-Fold ([string]$a['k'])) -like "*$q*"))
        } | Sort-Object { $AugRarOrder[[string]$AugDb['aug'][$_]['r']] }, { Get-AugName $_ })
        if (-not $ids.Count) { continue }
        $row = New-Grid @('62', '*')
        $badge = New-TierBadge $t 46 16; $badge.Height = 30; $badge.VerticalAlignment = 'Top'; $badge.Margin = '0,6,0,0'
        [void](Add-Cell $row $badge 0)
        $wp = New-Wrapp; [void](Add-Cell $row $wp 1)
        [void](Add-Kid $h (New-Card $row '0,0,0,12' '14,10,14,4'))
        foreach ($id in $ids) { [void]$queue.Add(@($wp, $id)) }
    }
    if (-not $queue.Count) { [void](Add-Kid $h (New-Empty 'E721' 'Eşleşen takviye yok' 'Arama veya nadirlik süzgecini değiştir.')); return }
    $st.AugQ2 = @{ List = $queue; Next = 0 }
    $augTimer.Start()
}

function Render-Augs {
    $b = $ui.AugsBody; $b.Children.Clear(); $augTimer.Stop(); $st.AugQ2 = $null; $st.AugHost = $null
    if (-not $AugDb) {
        [void](Add-Kid $b (New-PageTitle 'Takviyeler' 'ARAM Şamata ve Arena'))
        [void](Add-Kid $b (New-Empty 'E7BA' 'Takviye verisi yok' 'data\takviye.json bulunamadı. Uygulamayı güncelleyince gelir.'))
        return
    }
    if (-not $st.AugMode) { $st.AugMode = 'mayhem' }
    [void](Add-Kid $b (New-PageTitle 'Takviyeler' "ARAM Şamata ve Arena · Yama $($AugDb['yama']) · göreceli kademe sıralaması"))
    $bar = New-Grid @('Auto', 'Auto', '*', 'Auto') '0,0,0,16'
    $ps = New-Stack 'Horizontal' '0,0,22,0'
    foreach ($m in @(@('mayhem', 'ARAM Şamata'), @('arena', 'Arena'))) {
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.Resources['Pill']; $rb.Content = $m[1]; $rb.Tag = $m[0]; $rb.GroupName = 'augmode'
        $rb.IsChecked = ($st.AugMode -eq $m[0])
        $rb.Add_Checked({ $st.AugMode = [string]$this.Tag; Fill-Augs })
        [void](Add-Kid $ps $rb)
    }
    [void](Add-Cell $bar $ps 0)
    $rs = New-Stack 'Horizontal'
    foreach ($m in @(@('', 'Hepsi'), @('S', 'Gümüş'), @('G', 'Altın'), @('P', 'Prizmatik'))) {
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.Resources['Pill']; $rb.Content = $m[1]; $rb.Tag = $m[0]; $rb.GroupName = 'augrar'
        $rb.IsChecked = ([string]$st.AugRar -eq $m[0])
        $rb.Add_Checked({ $st.AugRar = [string]$this.Tag; Fill-Augs })
        [void](Add-Kid $rs $rb)
    }
    [void](Add-Cell $bar $rs 1)
    $tb = New-Object Windows.Controls.TextBox; $tb.Style = $win.Resources['Search']; $tb.Tag = 'Takviye ara...'; $tb.Width = 260; $tb.HorizontalAlignment = 'Right'; $tb.Text = [string]$st.AugQ
    $tb.Add_TextChanged({ $st.AugQ = $this.Text; $augSearchTimer.Stop(); $augSearchTimer.Start() })
    [void](Add-Cell $bar $tb 3)
    [void](Add-Kid $b $bar)
    $host1 = New-Stack 'Vertical'; $st.AugHost = $host1; [void](Add-Kid $b $host1)
    [void](Add-Kid $b (New-Wrap 'Kademeler, yamadaki maç verilerinden derlenen göreceli bir sıralamadır; kazanma oranı Riot kuralı gereği gösterilmez. Simgenin çerçevesi nadirliği gösterir: gümüş, altın, prizmatik. Oyun içinde F8''i basılı tutarak aynı listenin S+, S ve A özetini görebilirsin.' 11.5 $C.Muted '2,4,0,0'))
    Fill-Augs
    Start-AugIcons
}

# --- İstemcide işlem: seç / banla / yedekle değiş -----------------------------------------------------
# Her tıklama tek bir işlemdir; kendi kendine kilitleme yok. Seçme yalnız imleç koyar (kilitlemeyi sen yaparsın).
$SelActWork = {
    param($Root, $Cred, $Kind, $Cid, $Complete)
    . (Join-Path $Root 'lcu-common.ps1')
    try {
        if ($Kind -eq 'swap') {
            Invoke-Lcu $Cred 'POST' "/lol-champ-select/v1/session/bench/swap/$Cid" | Out-Null
            return @{ Ok = $true; Kind = $Kind; Cid = $Cid }
        }
        $s = Invoke-Lcu $Cred 'GET' '/lol-champ-select/v1/session'
        $me = [int]$s.localPlayerCellId
        $act = $null
        foreach ($grp in $s.actions) {
            foreach ($a in $grp) {
                if ([int]$a.actorCellId -eq $me -and [string]$a.type -eq $Kind -and -not $a.completed) { if (-not $act -or $a.isInProgress) { $act = $a } }
            }
        }
        if (-not $act) { return @{ Ok = $false; Kind = $Kind; Cid = $Cid; Msg = $(if ($Kind -eq 'ban') { 'Ban sırası sende değil' } else { 'Bu modda seçilecek bir sıra bulunamadı' }) } }
        if ($Kind -eq 'ban' -and -not $act.isInProgress) { return @{ Ok = $false; Kind = $Kind; Cid = $Cid; Msg = 'Ban sırası henüz sende değil' } }
        Invoke-Lcu $Cred 'PATCH' "/lol-champ-select/v1/session/actions/$($act.id)" @{ championId = $Cid } | Out-Null
        if ($Complete) { Invoke-Lcu $Cred 'POST' "/lol-champ-select/v1/session/actions/$($act.id)/complete" | Out-Null }
        return @{ Ok = $true; Kind = $Kind; Cid = $Cid }
    } catch { return @{ Ok = $false; Kind = $Kind; Cid = $Cid; Msg = $_.Exception.Message } }
}
function Invoke-SelAction([string]$Kind, [int]$Cid, [bool]$Complete = $false) {
    if ($CanliOrnek) { Show-Toast 'Bu bir örnek ekran: istemciye bir şey gönderilmedi.'; return }
    if ($st.Phase -ne 'ChampSelect' -or -not $st.Cred) { Show-Toast 'Şampiyon seçimi açık değil.'; return }
    if ($st.SelBusy) { return }
    $st.SelBusy = $true
    Start-Bg $SelActWork @($Root, $st.Cred, $Kind, $Cid, $Complete) {
        param($r)
        $st.SelBusy = $false
        if ($r -and $r.Ok) {
            $nm = Get-CName ([int]$r.Cid)
            switch ([string]$r.Kind) {
                'ban' { Show-Toast "$nm banlandı." 4 }
                'swap' { Show-Toast "$nm ile değiştirildi." 4 }
                default { Show-Toast "$nm istemcide seçildi. Kilitlemek senin elinde." 4 }
            }
        } else {
            $why = if ($r -and $r.Msg) { [string]$r.Msg } else { 'istemciye ulaşılamadı' }
            Show-Toast "Olmadı: $why" 5
        }
    }
}
# Öneri satırı: tıklanınca istemcide seç (kilitleme yok) ya da yedektekiyle değiş
function Set-PickClick($El, [int]$Cid, [string]$Kind = 'pick') {
    $El.Cursor = 'Hand'; $El.Tag = @{ Cid = $Cid; Kind = $Kind; B0 = $El.BorderBrush; T0 = $El.BorderThickness }
    $El.Add_MouseEnter({ $this.BorderBrush = Get-Br '#9A8140'; $this.BorderThickness = '1' })
    $El.Add_MouseLeave({ $this.BorderBrush = $this.Tag.B0; $this.BorderThickness = $this.Tag.T0 })
    $El.Add_MouseLeftButtonUp({ Invoke-SelAction ([string]$this.Tag.Kind) ([int]$this.Tag.Cid) $false })
}
# Ban kutusu: ilk tık onay ister, ikinci tık (4 sn içinde) banlar
function Set-BanClick($El, [int]$Cid, $Label) {
    $El.Cursor = 'Hand'; $El.Tag = @{ Cid = $Cid; At = [datetime]::MinValue; Label = $Label }
    $El.Add_MouseLeftButtonUp({
        $t = $this.Tag
        if (((Get-Date) - $t.At).TotalSeconds -lt 4) {
            $t.At = [datetime]::MinValue; $t.Label.Text = 'Banlanıyor...'
            Invoke-SelAction 'ban' ([int]$t.Cid) $true
        } else {
            $t.At = Get-Date; $t.Label.Text = 'Emin misin? Tekrar tıkla'; $t.Label.Foreground = Get-Br '#F0545C'
        }
    })
}

# --- Seçilen şampiyon kartı ---------------------------------------------------------------------------
function New-StatBox([string]$Title, $Value, [string]$Color = '') {
    $box = New-Stack 'Vertical' '20,0,0,0'
    [void](Add-Kid $box (New-T $Title 11.5 $C.Muted))
    if ($Value -is [Windows.UIElement]) { [void](Add-Kid $box $Value) }
    else { [void](Add-Kid $box (New-T ([string]$Value) 18 $(if ($Color) { $Color } else { $C.Text }) 'Bold' '0,4,0,0')) }
    $box
}
function New-PickCard([int]$Cid, [string]$Lane, [bool]$Locked, [int]$Queue, $Sel) {
    $mode = Get-QueueMode $Queue
    $card = New-Stack 'Vertical'
    $g = New-Grid @('Auto', '*', 'Auto')
    $ic = New-ChampIcon $Cid 72 '18' '0,0,18,0'; $ic.BorderBrush = Get-Br $C.Gold; $ic.BorderThickness = '2'
    [void](Add-Cell $g $ic 0)
    $mid = New-Stack 'Vertical'; $mid.VerticalAlignment = 'Center'
    $nl = New-Stack 'Horizontal'
    [void](Add-Kid $nl (New-H (Get-CName $Cid) 24 $C.Text 'Black'))
    [void](Add-Kid $nl (New-Chip $(if ($Locked) { 'Kilitli' } else { 'Gösteriyorsun' }) $(if ($Locked) { '#14211E' } else { '#24211A' }) $(if ($Locked) { $C.Win } else { $C.Accent }) '12,2,0,0' 11))
    [void](Add-Kid $mid $nl)
    if ($DD.Champ.ContainsKey($Cid)) {
        $cls = @($DD.Champ[$Cid].Tags | ForEach-Object { if ($ClassTr.ContainsKey([string]$_)) { $ClassTr[[string]$_] } else { [string]$_ } })
        [void](Add-Kid $mid (New-T ("$($DD.Champ[$Cid].Title) · " + ($cls -join ' / ')) 12 $C.Muted 'Normal' '0,3,0,0'))
    }
    [void](Add-Cell $g $mid 1)
    $stats = New-Stack 'Horizontal'; $stats.VerticalAlignment = 'Center'
    $d = $null
    if ($mode -eq 'sr' -and $Meta -and $Lane) { $d = $Meta['lanes'][$Lane]["$Cid"] }
    if ($mode -eq 'sr') {
        $tier = if ($d) { Get-Tier $Cid $Lane } else { '' }
        if ($tier) { $tb = New-TierBadge $tier 44 15; $tb.Margin = '0,5,0,0'; [void](Add-Kid $stats (New-StatBox 'Kademe' $tb)) }
        if ($d) {
            [void](Add-Kid $stats (New-StatBox 'Kazanma' (Format-Pct $d['wr']) (Get-WrColor ([double]$d['wr']))))
            [void](Add-Kid $stats (New-StatBox 'Seçilme' (Format-Pct $d['pr'])))
        }
    } else {
        $mt = Get-ModeTier $mode $Cid
        if ($mt) { $tb = New-TierBadge $mt 44 15; $tb.Margin = '0,5,0,0'; [void](Add-Kid $stats (New-StatBox $(if ($mode -eq 'arena') { 'Arena kademesi' } else { 'Şamata kademesi' }) $tb)) }
    }
    [void](Add-Cell $g $stats 2)
    [void](Add-Kid $card $g)

    if ($mode -eq 'sr' -and $d) {
        # Koridor rakibine karşı ve genel zorlandığı / güçlü olduğu şampiyonlar
        $mu = @(Get-Matchups $Cid $Lane)
        $enemyLane = $null
        if ($Sel -and $Sel['enemyIds']) { foreach ($k in @($Sel['enemyIds'].Keys)) { if ([string]$Sel['enemyIds'][$k] -eq $Lane) { $enemyLane = [int]$k } } }
        if ($enemyLane) {
            $m1 = $mu | Where-Object { $_.Cid -eq $enemyLane } | Select-Object -First 1
            if ($m1) {
                $r1 = New-Stack 'Horizontal' '0,16,0,0'
                [void](Add-Kid $r1 (New-ChampIcon $enemyLane 30 '8' '0,0,10,0'))
                [void](Add-Kid $r1 (New-T "Koridor rakibin $(Get-CName $enemyLane): karşısında" 12.5 $C.Sub))
                [void](Add-Kid $r1 (New-T (Format-Pct $m1.Wr) 13 (Get-WrColor $m1.Wr) 'Bold' '6,0,0,0'))
                [void](Add-Kid $r1 (New-T "($(Format-N $m1.N) oyun)" 11 $C.Muted 'Normal' '6,0,0,0'))
                [void](Add-Kid $card $r1)
            }
        }
        if (-not $Locked -and $Sel) {   # banlanan ve takımında olan şampiyon karşına çıkamaz
            $gone = @($Sel['banIds']) + @($(if ($Sel['allyIds']) { $Sel['allyIds'].Keys })) | Where-Object { $_ } | ForEach-Object { [int]$_ }
            $mu = @($mu | Where-Object { $gone -notcontains $_.Cid })
        }
        if ($mu.Count) {
            $cg = New-Grid @('*', '*') '0,16,0,0'
            $ci = 0
            foreach ($side in 'worst', 'best') {
                $pick = if ($side -eq 'best') { @($mu | Sort-Object Wr -Descending | Select-Object -First 5) } else { @($mu | Sort-Object Wr | Select-Object -First 5) }
                $cs = New-Stack 'Vertical' $(if ($ci -eq 0) { '0,0,12,0' } else { '12,0,0,0' })
                [void](Add-Kid $cs (New-T $(if ($side -eq 'best') { 'İyi eşleşmeler' } else { 'Kötü eşleşmeler' }) 12.5 $(if ($side -eq 'best') { $C.Win } else { $C.Loss }) 'SemiBold' '0,0,0,8'))
                $wp = New-Wrapp
                foreach ($m in $pick) {
                    $t = New-Stack 'Vertical' '0,0,4,4'; $t.Width = 56
                    $ico = New-ChampIcon $m.Cid 38 '10' '0' "$(Get-CName $m.Cid): $(Format-Pct $m.Wr)"; $ico.HorizontalAlignment = 'Center'
                    if ($enemyLane -eq $m.Cid -or ($Sel -and $Sel['enemyIds'] -and $Sel['enemyIds'].ContainsKey("$($m.Cid)"))) { $ico.BorderBrush = Get-Br $(if ($side -eq 'best') { $C.Win } else { $C.Loss }); $ico.BorderThickness = '2' }
                    [void](Add-Kid $t $ico)
                    $pc = New-T (Format-Pct $m.Wr 1) 10.5 (Get-WrColor $m.Wr) 'SemiBold' '0,2,0,0'; $pc.HorizontalAlignment = 'Center'; [void](Add-Kid $t $pc)
                    $nm = New-T (Get-CName $m.Cid) 10 $C.Sub 'Normal' '0,1,0,0'; $nm.HorizontalAlignment = 'Center'; $nm.TextTrimming = 'CharacterEllipsis'; [void](Add-Kid $t $nm)
                    [void](Add-Kid $wp $t)
                }
                [void](Add-Kid $cs $wp); [void](Add-Cell $cg $cs $ci); $ci++
            }
            [void](Add-Kid $card $cg)
        }
        else { [void](Add-Kid $card (New-Wrap 'Bu şampiyon için bu rolde yeterli karşılaşma verisi yok.' 12 $C.Muted '0,14,0,0')) }
        $more = New-Stack 'Horizontal' '0,8,0,0'; $more.Cursor = 'Hand'; $more.HorizontalAlignment = 'Left'; $more.Background = Get-Br '#00000000'
        [void](Add-Kid $more (New-T 'Tüm detaylar: rün, eşya, beceri' 12 $C.Accent 'SemiBold'))
        [void](Add-Kid $more (New-Glyph 'E76C' 10 $C.Accent '6,0,0,0'))
        $more.Tag = @{ Cid = $Cid; Lane = $Lane }
        $more.Add_MouseLeftButtonUp({ Open-Champ ([int]$this.Tag.Cid) ([string]$this.Tag.Lane) })
        [void](Add-Kid $card $more)
    } elseif ($mode -in 'arena', 'mayhem', 'aram') {
        $hint = New-Stack 'Horizontal' '0,16,0,0'; $hint.Cursor = 'Hand'; $hint.HorizontalAlignment = 'Left'; $hint.Background = Get-Br '#00000000'
        [void](Add-Kid $hint (New-Glyph 'E734' 13 $C.Accent '0,0,8,0'))
        [void](Add-Kid $hint (New-T 'Takviye sıralamasını aç' 12.5 $C.Accent 'SemiBold'))
        $hint.Tag = @{ Mode = $(if ($mode -eq 'arena') { 'arena' } else { 'mayhem' }) }
        $hint.Add_MouseLeftButtonUp({ $st.AugMode = [string]$this.Tag.Mode; Show-Page 'PageAugs' })
        [void](Add-Kid $card $hint)
    } elseif ($mode -eq 'sr') { [void](Add-Kid $card (New-Wrap 'Bu şampiyon bu rolde çok az oynanıyor, karşılaşma verisi yok.' 12 $C.Muted '0,14,0,0')) }
    $card
}

# ARAM Şamata: elindeki şampiyon ve yedektekiler (tıkla: değiş)
function New-BenchCard([int]$MyCid, $Bench, [string]$Mode) {
    $cs = New-Stack 'Vertical'
    [void](Add-Kid $cs (New-Head 'Yedekteki şampiyonlar' 'Tıkla: bununla değiş · kademe yamadaki ARAM verisine göre' '0,0,0,12'))
    $order = @{ 'S+' = 0; 'S' = 1; 'A' = 2; 'B' = 3; 'C' = 4; 'D' = 5; '' = 6 }
    $myT = Get-ModeTier $Mode $MyCid
    $list = @($Bench | ForEach-Object { [int]$_ } | Sort-Object { $order[(Get-ModeTier $Mode $_)] })
    if (-not $list.Count) { [void](Add-Kid $cs (New-T 'Yedekte şampiyon yok.' 12.5 $C.Muted)); return $cs }
    foreach ($cid in $list) {
        $t = Get-ModeTier $Mode $cid
        $better = $t -and $order[$t] -lt $order[$myT]
        $row = New-Object Windows.Controls.Border; $row.CornerRadius = '12'; $row.Padding = '10,8'; $row.Margin = '0,0,0,6'
        $row.Background = Get-Br $(if ($better) { '#14211E' } else { '#1C1C20' })
        $g = New-Grid @('Auto', '*', 'Auto')
        [void](Add-Cell $g (New-ChampIcon $cid 40 '10' '0,0,12,0') 0)
        $nt = New-Stack 'Vertical'; $nt.VerticalAlignment = 'Center'
        [void](Add-Kid $nt (New-T (Get-CName $cid) 14 $C.Text 'SemiBold'))
        if ($better) { [void](Add-Kid $nt (New-T 'Elindekinden daha yüksek kademe' 11 $C.Win 'Normal' '0,2,0,0')) }
        [void](Add-Cell $g $nt 1)
        $tb = New-TierBadge $t 40 14; [void](Add-Cell $g $tb 2)
        $row.Child = $g
        Set-PickClick $row $cid 'swap'
        [void](Add-Kid $cs $row)
    }
    $cs
}

# Arena: kademeye göre öneriler (elindeki şampiyonlar arasından)
function New-ArenaRecCard($Sel) {
    $order = @{ 'S+' = 0; 'S' = 1; 'A' = 2; 'B' = 3; 'C' = 4; 'D' = 5 }
    $taken = @{}
    foreach ($k in @(@($Sel['allyIds'].Keys) + @($Sel['enemyIds'].Keys))) { $taken[[string]$k] = 1 }
    foreach ($k in @($Sel['banIds'])) { $taken[[string][int]$k] = 1 }
    $rows = @(@($Sel['pickable']) | ForEach-Object { [int]$_ } | Where-Object { -not $taken.ContainsKey([string]$_) -and (Get-ModeTier 'arena' $_) } |
              Sort-Object { $order[(Get-ModeTier 'arena' $_)] } | Select-Object -First 6)
    if (-not $rows.Count) { return $null }
    $cs = New-Stack 'Vertical'
    [void](Add-Kid $cs (New-Head 'Arena önerileri' 'Sahip olduklarından kademesi en yüksekler · tıkla: istemcide seç' '0,0,0,12'))
    $i = 0
    foreach ($cid in $rows) {
        $i++; $t = Get-ModeTier 'arena' $cid
        $row = New-Object Windows.Controls.Border; $row.CornerRadius = '12'; $row.Padding = '10,8'; $row.Margin = '0,0,0,6'; $row.Background = Get-Br $(if ($i -eq 1) { '#24211A' } else { '#1C1C20' })
        $g = New-Grid @('Auto', '*', 'Auto')
        [void](Add-Cell $g (New-ChampIcon $cid 40 '10' '0,0,12,0') 0)
        [void](Add-Cell $g (New-T (Get-CName $cid) 14 $C.Text 'SemiBold') 1)
        [void](Add-Cell $g (New-TierBadge $t 40 14) 2)
        $row.Child = $g
        Set-PickClick $row $cid
        [void](Add-Kid $cs $row)
    }
    $cs
}
