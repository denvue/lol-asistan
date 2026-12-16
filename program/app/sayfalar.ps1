# LoL Asistan uygulaması: sayfalar (lol-app.ps1 bu dosyayı içeri alır)

$TierCache = @{}
$TierColor = @{ 'S+' = 'FF7A45'; 'S' = 'F5C451'; 'A' = '3DD68C'; 'B' = '4DA3FF'; 'C' = '8B94A7' }
$TierTr = @{ IRON = 'Demir'; BRONZE = 'Bronz'; SILVER = 'Gümüş'; GOLD = 'Altın'; PLATINUM = 'Platin'; EMERALD = 'Zümrüt'; DIAMOND = 'Elmas'
             MASTER = 'Usta'; GRANDMASTER = 'Büyükusta'; CHALLENGER = 'Şampiyon' }
$TierRankColor = @{ IRON = '#8C7F7A'; BRONZE = '#B5806A'; SILVER = '#A9B4C0'; GOLD = '#E0B354'; PLATINUM = '#45C2B1'; EMERALD = '#2FC17B'
                    DIAMOND = '#7F9CF5'; MASTER = '#C06BEB'; GRANDMASTER = '#EF5B53'; CHALLENGER = '#F6D27A' }
$QueueTr = @{ 420 = 'Dereceli'; 440 = 'Esnek'; 400 = 'Normal'; 430 = 'Normal'; 480 = 'Hızlı Oyun'; 490 = 'Hızlı Oyun'; 450 = 'ARAM'; 2400 = 'ARAM: Kaos'; 1300 = 'Nexus Yarışı'
              1700 = 'Arena'; 1710 = 'Arena'; 900 = 'URF'; 1900 = 'URF'; 830 = 'Yapay Zekâ'; 840 = 'Yapay Zekâ'; 850 = 'Yapay Zekâ'; 0 = 'Özel' }
$ShardInfo = @{ 5008 = @('Uyarlanabilir Güç', 'statmodsadaptiveforceicon'); 5005 = @('Saldırı Hızı', 'statmodsattackspeedicon'); 5007 = @('Yetenek Hızı', 'statmodscdrscalingicon')
                5010 = @('Hareket Hızı', 'statmodsmovementspeedicon'); 5001 = @('Artan Can', 'statmodshealthscalingicon'); 5011 = @('Can', 'statmodshealthplusicon')
                5013 = @('Direnç ve Yavaşlatma Direnci', 'statmodstenacityicon'); 5002 = @('Zırh', 'statmodsarmoricon'); 5003 = @('Büyü Direnci', 'statmodsmagicresicon') }
$ShardFile = @{ 5008 = 'StatModsAdaptiveForceIcon.png'; 5005 = 'StatModsAttackSpeedIcon.png'; 5007 = 'StatModsCDRScalingIcon.png'; 5010 = 'StatModsMovementSpeedIcon.png'
               5001 = 'StatModsHealthScalingIcon.png'; 5011 = 'StatModsHealthPlusIcon.png'; 5013 = 'StatModsTenacityIcon.png'; 5002 = 'StatModsArmorIcon.png'; 5003 = 'StatModsMagicResIcon.MagicResist_Fix.png' }
function Get-ShardSrc([int]$Id) {
    if (-not $ShardFile.ContainsKey($Id)) { return $null }
    $k = "perk-images/StatMods/$($ShardFile[$Id])"; $name = "rune-$($k -creplace '[^A-Za-z0-9_.-]', '_')"
    if ($ImgHave.Contains($name)) { Join-Path $ImgDir $name } else { $null }
}

# --- Ortak hesaplar --------------------------------------------------------------------------------
function Get-MainLane([int]$Cid) {
    $m = if ($Meta) { $Meta['champs']["$Cid"] } else { $null }
    if (-not $m) { return 'jungle' }
    $best = 'top'; $bv = -1
    foreach ($l in $Lanes) { $v = [double]$m['lanes'][$l]; if ($v -gt $bv) { $bv = $v; $best = $l } }
    $best
}
function Get-TierList([string]$Lane) {
    if ($TierCache.ContainsKey($Lane)) { return $TierCache[$Lane] }
    $rows = New-Object Collections.ArrayList
    $ld = $Meta['lanes'][$Lane]
    foreach ($k in $ld.Keys) {
        $d = $ld[$k]; $pr = [double]$d['pr']; $wr = [double]$d['wr']
        if ($pr -lt 0.5) { continue }
        $b = $Builds["$k|$Lane"]
        [void]$rows.Add([pscustomobject]@{ Cid = [int]$k; Wr = $wr; Pr = $pr; Score = $wr + 0.45 * [Math]::Sqrt($pr); N = $(if ($b) { [int]$b['n'] } else { 0 }); Tier = ''; Rank = 0 })
    }
    $sorted = @($rows | Sort-Object Score -Descending)
    $n = [Math]::Max(1, $sorted.Count)
    for ($i = 0; $i -lt $sorted.Count; $i++) {
        $q = $i / $n
        $sorted[$i].Tier = if ($q -lt 0.06) { 'S+' } elseif ($q -lt 0.2) { 'S' } elseif ($q -lt 0.45) { 'A' } elseif ($q -lt 0.75) { 'B' } else { 'C' }
        $sorted[$i].Rank = $i + 1
    }
    $TierCache[$Lane] = $sorted
    $sorted
}
# Koridor eşleşmeleri: sadece o koridorda gerçekten oynanan rakipler (kademe listesindekiler), en az 100 oyun
$MuCache = @{}
function Get-Matchups([int]$Cid, [string]$Lane) {
    $key = "$Cid|$Lane"
    if ($MuCache.ContainsKey($key)) { return $MuCache[$key] }
    $d = $Meta['lanes'][$Lane]["$Cid"]; $out = @()
    if ($d -and $d['vs'] -and $d['vs'][$Lane]) {
        $ok = @{}; foreach ($r in @(Get-TierList $Lane)) { $ok[$r.Cid] = 1 }
        $vs = $d['vs'][$Lane]
        $out = @(foreach ($k in $vs.Keys) { $p = $vs[$k]; if ([int]$p[1] -ge 100 -and $ok.ContainsKey([int]$k)) { [pscustomobject]@{ Cid = [int]$k; Wr = [double]$p[0]; N = [int]$p[1] } } })
    }
    $MuCache[$key] = $out
    $out
}
function Get-Tier([int]$Cid, [string]$Lane) { $r = @(Get-TierList $Lane) | Where-Object { $_.Cid -eq $Cid } | Select-Object -First 1; if ($r) { $r.Tier } else { '' } }
function New-TierBadge([string]$Tier, [double]$W = 34, [double]$Size = 12.5) {
    $b = New-Object Windows.Controls.Border
    if (-not $Tier) { $Tier = '-' }
    $hex = if ($TierColor.ContainsKey($Tier)) { $TierColor[$Tier] } else { '5C6578' }
    $b.Background = Get-Br "#2E$hex"; $b.CornerRadius = '7'; $b.Width = $W; $b.Height = 24; $b.VerticalAlignment = 'Center'; $b.HorizontalAlignment = 'Left'
    $tx = New-T $Tier $Size "#$hex" 'Bold'; $tx.HorizontalAlignment = 'Center'; $b.Child = $tx
    $b
}
# 18 seviyelik beceri sırası: Master+ en çok oynanan sıra, eksik seviyeler önceliğe göre (lol-items.ps1 ile aynı kural)
function Get-SkillSeq([int]$Cid, [string]$Lane) {
    $bd = $Builds["$Cid|$Lane"]
    if (-not $bd) { foreach ($l in $Lanes) { $bd = $Builds["$Cid|$l"]; if ($bd) { break } } }
    if (-not $bd) { return '' }
    $set0 = @($bd['sets'])[0]
    $prio = if ($set0 -and $set0['skillPrio']) { [string]$set0['skillPrio'] } elseif ($bd['skill']) { [string]@($bd['skill'])[0]['prio'] } else { 'QWE' }
    $map = @{ '1' = 'Q'; '2' = 'W'; '3' = 'E'; '4' = 'R' }
    $seq = New-Object Collections.Generic.List[string]
    if ($set0 -and $set0['skillOrder']) { foreach ($ch in ([string]$set0['skillOrder']).ToCharArray()) { if ($map.ContainsKey([string]$ch)) { $seq.Add($map[[string]$ch]) } } }
    if (-not $seq.Count) { foreach ($ch in $prio.ToCharArray()) { $seq.Add([string]$ch) } }
    while ($seq.Count -lt 18) {
        $lvl = $seq.Count + 1
        $cnt = @{}; foreach ($s in $seq) { $cnt[$s] = 1 + [int]$cnt[$s] }
        if (@(6, 11, 16) -contains $lvl -and [int]$cnt['R'] -lt 3) { $seq.Add('R'); continue }
        $pick = @($prio.ToCharArray() | ForEach-Object { [string]$_ } | Where-Object { [int]$cnt[$_] -lt 5 }) | Select-Object -First 1
        if (-not $pick) { break }
        $seq.Add($pick)
    }
    -join $seq
}
# Yetenek simgeleri (şampiyon başına Data Dragon dosyası, önbellekli)
function Get-Abil([int]$Cid) {
    if ($DD.Abil.ContainsKey($Cid)) { return $DD.Abil[$Cid] }
    if (-not $DD.Champ.ContainsKey($Cid) -or -not $DD.Ver) { return $null }
    $id = $DD.Champ[$Cid].Id
    $f = Join-Path (Join-Path $DdDir $DD.Ver) "champion-$id.json"
    $j = Read-J $f
    if ($j) {
        $c = $j['data'][$id]; $a = @{ P = @{ Src = (Get-ImgSrc 'passive' ([string]$c['passive']['image']['full'])); Name = [string]$c['passive']['name'] } }
        $keys = 'Q', 'W', 'E', 'R'
        for ($i = 0; $i -lt 4; $i++) { $s = $c['spells'][$i]; $a[$keys[$i]] = @{ Src = (Get-ImgSrc 'spell' ([string]$s['image']['full'])); Name = [string]$s['name'] } }
        $DD.Abil[$Cid] = $a
        return $a
    }
    if (-not $st.AbilBusy.ContainsKey($Cid)) {
        $st.AbilBusy[$Cid] = 1
        Start-Bg {
            param($Ver, $Id, $File, $ImgDir)
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            try {
                $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8; $wc.Headers['User-Agent'] = 'LoL-Asistan'
                $txt = $wc.DownloadString("https://ddragon.leagueoflegends.com/cdn/$Ver/data/tr_TR/champion/$Id.json")
                # yetenek simgeleri de diske: sayfa bir sonraki çizimde hazır bulur
                $c = ($txt | ConvertFrom-Json).data.$Id
                $want = @(@('passive', $c.passive.image.full)) + @($c.spells | ForEach-Object { , @('spell', $_.image.full) })
                foreach ($w in $want) {
                    $dst = Join-Path $ImgDir "$($w[0])-$($w[1] -creplace '[^A-Za-z0-9_.-]', '_')"
                    if (-not (Test-Path $dst)) { try { $wc.DownloadFile("https://ddragon.leagueoflegends.com/cdn/$Ver/img/$($w[0])/$($w[1])", "$dst.tmp"); Move-Item "$dst.tmp" $dst -Force } catch { } }
                }
                [IO.File]::WriteAllText($File, $txt, (New-Object Text.UTF8Encoding $false)); 'ok'
            } catch { 'hata' }
        } @($DD.Ver, $id, $f, $ImgDir) {
            param($r)
            if ($r -ne 'ok') { return }
            foreach ($x in [IO.Directory]::GetFiles($ImgDir, '*-*.png')) { [void]$ImgHave.Add([IO.Path]::GetFileName($x)) }
            if ($st.Page -eq 'PageChamp') { Render-Champ } elseif ($st.Page -eq 'PageLive') { $st.SelSig = ''; $st.LiveSig = '' }
        }
    }
    $null
}
function New-SkillGrid([string]$Seq, [int]$Cid) {
    $abil = Get-Abil $Cid
    $g = New-Object Windows.Controls.Grid
    $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = '46'; [void]$g.ColumnDefinitions.Add($cd)
    for ($i = 0; $i -lt 18; $i++) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = '*'; [void]$g.ColumnDefinitions.Add($cd) }
    for ($r = 0; $r -lt 5; $r++) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = 'Auto'; [void]$g.RowDefinitions.Add($rd) }
    for ($i = 0; $i -lt 18; $i++) { $t = New-T ([string]($i + 1)) 10.5 $C.Muted 'Normal' '0,0,0,4'; $t.HorizontalAlignment = 'Center'; [void](Add-Cell $g $t ($i + 1) 0) }
    $keys = 'Q', 'W', 'E', 'R'
    for ($k = 0; $k -lt 4; $k++) {
        $key = $keys[$k]
        $hd = New-Grid @('Auto') '0,2,6,2'
        if ($abil -and $abil[$key]) { [void](Add-Cell $hd (New-Icon $abil[$key].Src 30 '7' "$key · $($abil[$key].Name)") 0) }
        else { $bx = New-Object Windows.Controls.Border; $bx.Width = 30; $bx.Height = 30; $bx.CornerRadius = '7'; $bx.Background = Get-Br '#1E242E'; [void](Add-Cell $hd $bx 0) }
        $lb = New-Object Windows.Controls.Border; $lb.Background = Get-Br '#CC0B0D12'; $lb.CornerRadius = '4'; $lb.HorizontalAlignment = 'Right'; $lb.VerticalAlignment = 'Bottom'; $lb.Padding = '3,0'
        $lb.Child = New-T $key 9.5 $C.Text 'Bold'; [void](Add-Cell $hd $lb 0)
        [void](Add-Cell $g $hd 0 ($k + 1))
        for ($i = 0; $i -lt 18; $i++) {
            $on = $i -lt $Seq.Length -and [string]$Seq[$i] -eq $key
            $cell = New-Object Windows.Controls.Border; $cell.Height = 30; $cell.Margin = '2'; $cell.CornerRadius = '6'
            if ($on) {
                $cell.Background = Get-Br $(if ($key -eq 'R') { '#C8AA6E' } else { '#0AC8B9' })
                $t = New-T $key 12 '#06191A' 'Bold'; $t.HorizontalAlignment = 'Center'; $cell.Child = $t
            } else { $cell.Background = Get-Br '#181D26' }
            [void](Add-Cell $g $cell ($i + 1) ($k + 1))
        }
    }
    $g
}
function New-RuneTree([int[]]$Pri, [int[]]$Sec, [int[]]$Mod) {
    $wrap = New-Grid @('*', '*', 'Auto')
    # Ana ağaç
    $ks = [int]$Pri[0]; $style = if ($DD.Rune.ContainsKey($ks)) { $DD.Rune[$ks].Style } else { 0 }
    $sub = if ($Sec.Count -and $DD.Rune.ContainsKey([int]$Sec[0])) { $DD.Rune[[int]$Sec[0]].Style } else { 0 }
    foreach ($side in 0, 1) {
        $sid = if ($side -eq 0) { $style } else { $sub }
        $sel = if ($side -eq 0) { $Pri } else { $Sec }
        $col = New-Stack 'Vertical' $(if ($side -eq 0) { '0,0,18,0' } else { '0,0,18,0' })
        $hd = New-Stack 'Horizontal' '0,0,0,12'
        if ($DD.Style.ContainsKey($sid)) { [void](Add-Kid $hd (New-RuneIcon $sid 24 '0,0,8,0')); [void](Add-Kid $hd (New-T $DD.Style[$sid].Name 13.5 $C.Text 'SemiBold')) }
        [void](Add-Kid $col $hd)
        $slots = if ($DD.Style.ContainsKey($sid)) { @($DD.Style[$sid].Slots) } else { @() }
        $from = if ($side -eq 0) { 0 } else { 1 }
        for ($si = $from; $si -lt $slots.Count; $si++) {
            $row = New-Stack 'Horizontal' '0,0,0,10'; $row.HorizontalAlignment = 'Center'
            foreach ($rid in @($slots[$si])) {
                $big = $side -eq 0 -and $si -eq 0
                $ic = New-RuneIcon $rid $(if ($big) { 46 } else { 34 }) '5,0'
                if ($sel -notcontains $rid) { $ic.Opacity = 0.22 } else { $ic.BorderBrush = Get-Br $(if ($side -eq 0) { '#C8AA6E' } else { '#0AC8B9' }); $ic.BorderThickness = '2' }
                [void](Add-Kid $row $ic)
            }
            [void](Add-Kid $col $row)
        }
        if (-not $slots.Count) { foreach ($rid in $sel) { [void](Add-Kid $col (New-T $(if ($DD.Rune.ContainsKey([int]$rid)) { $DD.Rune[[int]$rid].Name } else { "#$rid" }) 12 $C.Sub)) } }
        [void](Add-Cell $wrap $col $side)
    }
    # Parçalar: her sırada seçilen
    $sc = New-Stack 'Vertical'
    [void](Add-Kid $sc (New-T 'Parçalar' 13.5 $C.Text 'SemiBold' '0,2,0,14'))
    for ($ri = 0; $ri -lt [Math]::Min(3, $Mod.Count); $ri++) {
        $sh = [int]$Mod[$ri]; $info = $ShardInfo[$sh]
        $row = New-Stack 'Horizontal' '0,0,0,10'
        $src = if ($info) { Get-ShardSrc $sh } else { $null }
        $ic = New-Icon $src 26 '13' '' -Margin '0,0,10,0'
        if ($ic.Background -is [Windows.Media.ImageBrush]) { $ic.Background.Stretch = 'Uniform' }
        $ic.BorderBrush = Get-Br '#C8AA6E'; $ic.BorderThickness = '1.5'
        [void](Add-Kid $row $ic)
        [void](Add-Kid $row (New-T $(if ($info) { $info[0] } else { "#$sh" }) 12.5 $C.Sub))
        [void](Add-Kid $sc $row)
    }
    [void](Add-Cell $wrap $sc 2)
    $wrap
}
function New-StatLine([string]$Text) { New-T $Text 11.5 $C.Muted 'Normal' '0,6,0,0' }
function Format-Ago([long]$Ms) {
    $d = (Get-Date) - [DateTimeOffset]::FromUnixTimeMilliseconds($Ms).LocalDateTime
    if ($d.TotalMinutes -lt 60) { return "$([int][Math]::Max(1, $d.TotalMinutes)) dk önce" }
    if ($d.TotalHours -lt 24) { return "$([int]$d.TotalHours) saat önce" }
    "$([int]$d.TotalDays) gün önce"
}
function Format-Dur([double]$Sec) { '{0}:{1:00}' -f [int][Math]::Floor($Sec / 60), [int]($Sec % 60) }

# --- Arama -----------------------------------------------------------------------------------------
$SearchIdx = $null
function Update-Search {
    $raw = $ui.SearchBox.Text
    $q = ConvertTo-Fold $raw
    if ($st.Page -eq 'PageChamps' -and $st.Filter -ne $q) { $st.Filter = $q; Render-Champs }
    if (-not $q) { $ui.SearchPop.IsOpen = $false; $st.SearchHits = @(); return }
    $all = New-Object Collections.ArrayList
    foreach ($k in $Meta['champs'].Keys) { $cid = [int]$k; [void]$all.Add(@{ Cid = $cid; F = (ConvertTo-Fold (Get-CName $cid)) }) }
    $hits = @(@($all | Where-Object { $_.F.StartsWith($q) } | Sort-Object { $_.F }) + @($all | Where-Object { -not $_.F.StartsWith($q) -and $_.F.Contains($q) } | Sort-Object { $_.F })) | Select-Object -First 7
    $st.SearchHits = @($hits | ForEach-Object { @{ Cid = $_.Cid; Lane = (Get-MainLane $_.Cid) } })
    $ui.SearchList.Children.Clear()
    if (-not $st.SearchHits.Count) {
        [void](Add-Kid $ui.SearchList (New-T 'Şampiyon bulunamadı' 12.5 $C.Muted 'Normal' '12,10'))
    }
    foreach ($h in $st.SearchHits) {
        $row = New-Object Windows.Controls.Border; $row.CornerRadius = '8'; $row.Padding = '8,6'; $row.Tag = $h
        Set-Hover $row '#00000000' '#1E2430'
        $g = New-Grid @('Auto', '*', 'Auto', 'Auto')
        [void](Add-Cell $g (New-ChampIcon $h.Cid 34 '8' '0,0,12,0') 0)
        $nm = New-Stack 'Vertical'; [void](Add-Kid $nm (New-T (Get-CName $h.Cid) 13.5 $C.Text 'SemiBold')); [void](Add-Kid $nm (New-T $LaneTr[$h.Lane] 11.5 $C.Muted))
        [void](Add-Cell $g $nm 1)
        $wr = $Meta['lanes'][$h.Lane]["$($h.Cid)"]
        if ($wr) { [void](Add-Cell $g (New-T (Format-Pct $wr['wr']) 12.5 (Get-WrColor ([double]$wr['wr'])) 'SemiBold' '0,0,12,0') 2) }
        [void](Add-Cell $g (New-TierBadge (Get-Tier $h.Cid $h.Lane)) 3)
        $row.Child = $g
        $row.Add_MouseLeftButtonUp({ $h = $this.Tag; $ui.SearchPop.IsOpen = $false; $ui.SearchBox.Text = ''; Open-Champ $h.Cid $h.Lane })
        [void](Add-Kid $ui.SearchList $row)
    }
    $ui.SearchPop.IsOpen = $true
}

# --- Ana Sayfa ---------------------------------------------------------------------------------------
function Get-MainRole {
    if ($st.MainRole) { return $st.MainRole }
    $cnt = @{}
    if ($st.Profile -and $st.Profile.Hist) {
        foreach ($g in @($st.Profile.Hist.games.games)) {
            if ([int]$g.queueId -notin 400, 420, 430, 440, 490) { continue }
            $tl = $g.participants[0].timeline
            $l = switch ([string]$tl.lane) { 'JUNGLE' { 'jungle' } 'TOP' { 'top' } { $_ -in 'MIDDLE', 'MID' } { 'middle' } 'BOTTOM' { if ([string]$tl.role -like '*SUPPORT*') { 'support' } else { 'bottom' } } default { '' } }
            if ($l) { $cnt[$l] = 1 + [int]$cnt[$l] }
        }
    }
    if ($cnt.Count) { $st.MainRole = ($cnt.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1).Key; return $st.MainRole }
    $sel = Read-J (Join-Path $DataDir 'son-secim.json')
    if ($sel -and $sel['myLane']) { return [string]$sel['myLane'] }
    'jungle'
}
function Render-Home {
    $b = $ui.HomeBody; $b.Children.Clear()
    $P = $st.Profile
    # Profil kartı
    $hero = New-Grid @('Auto', '*', 'Auto')
    if ($P -and $P.Me) {
        $me = $P.Me
        $ic = New-Icon (Get-ImgSrc 'profileicon' ([string]$me.profileIconId)) 78 '39' '' -Margin '0,0,20,0'
        $ic.BorderBrush = Get-Br $C.Gold; $ic.BorderThickness = '2'
        [void](Add-Cell $hero $ic 0)
        $nm = New-Stack 'Vertical'; $nm.VerticalAlignment = 'Center'
        $line = New-Stack 'Horizontal'
        [void](Add-Kid $line (New-T ([string]$me.gameName) 26 $C.Text 'Bold'))
        [void](Add-Kid $line (New-T " #$($me.tagLine)" 18 $C.Muted 'Normal' '2,6,0,0'))
        [void](Add-Kid $nm $line)
        $chips = New-Stack 'Horizontal' '0,8,0,0'
        [void](Add-Kid $chips (New-Chip "Seviye $($me.summonerLevel)" '#1A1F29' $C.Sub))
        [void](Add-Kid $chips (New-Chip "Ana rol: $($LaneTr[(Get-MainRole)])" '#0D2C2B' $C.Accent))
        [void](Add-Kid $nm $chips)
        [void](Add-Cell $hero $nm 1)
        # Dereceli
        $q = $null
        if ($P.Rank) { if ($P.Rank.queueMap) { $q = $P.Rank.queueMap.RANKED_SOLO_5x5 }; if (-not $q) { $q = @($P.Rank.queues | Where-Object { $_.queueType -eq 'RANKED_SOLO_5x5' })[0] } }
        $rk = New-Stack 'Vertical'; $rk.VerticalAlignment = 'Center'; $rk.HorizontalAlignment = 'Right'
        if ($q -and $q.tier -and [string]$q.tier -notin 'NONE', '') {
            $tier = [string]$q.tier
            $rc = if ($TierRankColor.ContainsKey($tier)) { $TierRankColor[$tier] } else { $C.Text }
            $div = if ($tier -in 'MASTER', 'GRANDMASTER', 'CHALLENGER') { '' } else { " $($q.division)" }
            $t1 = New-T "$($TierTr[$tier])$div" 22 $rc 'Bold'; $t1.HorizontalAlignment = 'Right'; [void](Add-Kid $rk $t1)
            $w = [int]$q.wins; $l = [int]$q.losses; $wr = if ($w + $l) { 100.0 * $w / ($w + $l) } else { 0 }
            $t2 = New-T ("{0} LP · {1}G {2}M · {3}" -f $q.leaguePoints, $w, $l, (Format-Pct $wr 0)) 12.5 $C.Sub 'Normal' '0,4,0,0'; $t2.HorizontalAlignment = 'Right'; [void](Add-Kid $rk $t2)
            $t3 = New-T 'Dereceli Tek/Çift' 11.5 $C.Muted 'Normal' '0,3,0,0'; $t3.HorizontalAlignment = 'Right'; [void](Add-Kid $rk $t3)
        } else { [void](Add-Kid $rk (New-T 'Dereceli: derecesiz' 13 $C.Sub)) }
        [void](Add-Cell $hero $rk 2)
    } else {
        $logo = New-Icon (Join-Path $AppDir 'logo.png') 64 '32' -Margin '0,0,20,0'
        [void](Add-Cell $hero $logo 0)
        $nm = New-Stack 'Vertical'; $nm.VerticalAlignment = 'Center'
        if ($st.Ok) { [void](Add-Kid $nm (New-T 'Profil yükleniyor...' 22 $C.Text 'Bold')) }
        else {
            [void](Add-Kid $nm (New-T 'League istemcisi kapalı' 22 $C.Text 'Bold'))
            [void](Add-Kid $nm (New-Wrap 'League''i açınca profilin, derecen ve son maçların burada görünür. Asistan arka planda bekliyor; maç bulununca kendisi kabul eder.' 13 $C.Sub '0,6,0,0'))
        }
        [void](Add-Cell $hero $nm 1)
    }
    $hc = New-Card $hero '0,0,0,18' '24'
    $grad = New-Object Windows.Media.LinearGradientBrush; $grad.StartPoint = '0,0'; $grad.EndPoint = '1,1'
    $grad.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString('#17252B')), 0))
    $grad.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString('#141820')), 0.6))
    $hc.Background = $grad
    [void](Add-Kid $b $hc)
    Add-KocCards $b $P

    # İki sütun: son maçlar | asistan + etkinlik
    $cols = New-Grid @('3*', '2*')
    $left = New-Stack 'Vertical' '0,0,16,0'; $right = New-Stack 'Vertical'
    [void](Add-Cell $cols $left 0); [void](Add-Cell $cols $right 1)
    $mc = New-Stack 'Vertical'
    [void](Add-Kid $mc (New-Head 'Son Maçlar' 'Bu hesabın son oyunları'))
    $games = @()
    if ($P -and $P.Hist) { $games = @($P.Hist.games.games | Sort-Object { [long]$_.gameCreation } -Descending | Select-Object -First 8) }
    if (-not $games.Count) { [void](Add-Kid $mc (New-T $(if ($st.Ok) { 'Maç geçmişi yükleniyor...' } else { 'İstemci açılınca görünür.' }) 12.5 $C.Muted)) }
    foreach ($g in $games) { [void](Add-Kid $mc (New-MatchRow $g)) }
    [void](Add-Kid $left (New-Card $mc))

    $ac = New-Stack 'Vertical'
    [void](Add-Kid $ac (New-Head 'Asistan' 'Hızlı aç/kapa; hepsi Ayarlar''da'))
    foreach ($k in @(@('autoAccept', 'Otomatik kabul', 'Maç bulununca kabul eder'), @('autoRunes', 'Otomatik rün', 'Kilitleyince rün sayfasını kurar'), @('itemSets', 'Eşya seti', 'Mağazaya maça göre set yazar'), @('selectCard', 'Seçim kartı', 'İstemcinin üstünde öneri kartı'))) {
        [void](Add-Kid $ac (New-ToggleRow $k[0] $k[1] $k[2] -Compact))
    }
    [void](Add-Kid $right (New-Card $ac))
    $ec = New-Stack 'Vertical'
    [void](Add-Kid $ec (New-Head 'Etkinlik' 'Asistanın son yaptıkları'))
    $log = @(Get-EngineLog 7)
    if (-not $log.Count) { [void](Add-Kid $ec (New-T 'Henüz bir şey yok.' 12.5 $C.Muted)) }
    foreach ($ln in ($log | Select-Object -Last 7)) {
        $m = [regex]::Match($ln, '^\[(\d\d:\d\d):\d\d\] (.*)$')
        $row = New-Grid @('Auto', '*') '0,0,0,8'
        [void](Add-Cell $row (New-T $m.Groups[1].Value 11.5 $C.Muted 'Normal' '0,0,10,0') 0)
        $tx = New-Wrap $m.Groups[2].Value 12 $(if ($m.Groups[2].Value -match 'KABUL|kuruldu') { $C.Win } else { $C.Sub }); [void](Add-Cell $row $tx 1)
        [void](Add-Kid $ec $row)
    }
    [void](Add-Kid $right (New-Card $ec))
    [void](Add-Kid $b $cols)

    # Rolünde öne çıkanlar
    if ($Meta) {
        $role = Get-MainRole
        $sc = New-Stack 'Vertical'
        [void](Add-Kid $sc (New-Head "Bu yama öne çıkanlar · $($LaneTr[$role])" "Yama $($Meta['patch']) · Emerald+ kazanma ve seçilme oranına göre"))
        $wp = New-Object Windows.Controls.Primitives.UniformGrid; $wp.Columns = 8; $wp.Rows = 1
        foreach ($r in @(Get-TierList $role | Select-Object -First 8)) {
            $tile = New-Object Windows.Controls.Border; $tile.CornerRadius = '12'; $tile.Padding = '10,12'; $tile.Margin = '0,0,10,0'; $tile.Tag = @{ Cid = $r.Cid; Lane = $role }
            Set-Hover $tile '#181D26' '#202634'
            $ts = New-Stack 'Vertical'
            $ci = New-ChampIcon $r.Cid 56 '12'; $ci.HorizontalAlignment = 'Center'; [void](Add-Kid $ts $ci)
            $tn = New-T (Get-CName $r.Cid) 12.5 $C.Text 'SemiBold' '0,8,0,0'; $tn.HorizontalAlignment = 'Center'; [void](Add-Kid $ts $tn)
            $tl = New-Stack 'Horizontal' '0,6,0,0'; $tl.HorizontalAlignment = 'Center'
            [void](Add-Kid $tl (New-TierBadge $r.Tier 30 11.5)); [void](Add-Kid $tl (New-T (Format-Pct $r.Wr) 12 (Get-WrColor $r.Wr) 'SemiBold' '8,0,0,0'))
            [void](Add-Kid $ts $tl)
            $tile.Child = $ts
            $tile.Add_MouseLeftButtonUp({ Open-Champ $this.Tag.Cid $this.Tag.Lane })
            [void](Add-Kid $wp $tile)
        }
        [void](Add-Kid $sc $wp)
        [void](Add-Kid $b (New-Card $sc))
    }
}
function New-MatchRow($Game) {
    $p = $Game.participants[0]; $s = $p.stats
    $won = [bool]$s.win; $remake = [double]$Game.gameDuration -lt 300
    $col = if ($remake) { $C.Muted } elseif ($won) { $C.Win } else { $C.Loss }
    $row = New-Object Windows.Controls.Border; $row.CornerRadius = '10'; $row.Margin = '0,0,0,8'; $row.Padding = '0,0,14,0'
    $row.Background = Get-Br $(if ($remake) { '#171B23' } elseif ($won) { '#14211E' } else { '#22171C' })
    $g = New-Grid @('4', 'Auto', '*', '92', '74', 'Auto', 'Auto')
    $strip = New-Object Windows.Controls.Border; $strip.Background = Get-Br $col; $strip.CornerRadius = '10,0,0,10'; [void](Add-Cell $g $strip 0)
    [void](Add-Cell $g (New-ChampIcon ([int]$p.championId) 44 '10' '12,10,14,10') 1)
    $r1 = New-Stack 'Vertical'; $r1.VerticalAlignment = 'Center'
    [void](Add-Kid $r1 (New-T $(if ($remake) { 'Yeniden' } elseif ($won) { 'Zafer' } else { 'Bozgun' }) 14 $col 'Bold'))
    $qn = if ($QueueTr.ContainsKey([int]$Game.queueId)) { $QueueTr[[int]$Game.queueId] } else { 'Diğer mod' }
    [void](Add-Kid $r1 (New-T "$qn · $(Format-Ago ([long]$Game.gameCreation))" 11.5 $C.Muted 'Normal' '0,2,0,0'))
    [void](Add-Cell $g $r1 2)
    $k = [int]$s.kills; $d = [int]$s.deaths; $a = [int]$s.assists
    $kda = if ($d) { ($k + $a) / $d } else { $k + $a }
    $r2 = New-Stack 'Vertical'; $r2.VerticalAlignment = 'Center'
    [void](Add-Kid $r2 (New-T "$k / $d / $a" 14 $C.Text 'SemiBold'))
    [void](Add-Kid $r2 (New-T ("{0} KDA" -f $kda.ToString('0.0', [Globalization.CultureInfo]'tr-TR')) 11.5 $(if ($kda -ge 4) { $C.Gold } else { $C.Muted }) 'Normal' '0,2,0,0'))
    [void](Add-Cell $g $r2 3)
    $cs = [int]$s.totalMinionsKilled + [int]$s.neutralMinionsKilled; $min = [Math]::Max(1, [double]$Game.gameDuration / 60)
    $r3 = New-Stack 'Vertical'; $r3.VerticalAlignment = 'Center'
    [void](Add-Kid $r3 (New-T "$cs CS" 13 $C.Text 'SemiBold'))
    [void](Add-Kid $r3 (New-T ("{0}/dk" -f ($cs / $min).ToString('0.0', [Globalization.CultureInfo]'tr-TR')) 11.5 $C.Muted 'Normal' '0,2,0,0'))
    [void](Add-Cell $g $r3 4)
    $its = New-Stack 'Horizontal'; $its.VerticalAlignment = 'Center'
    foreach ($n in 0..6) { [void](Add-Kid $its (New-ItemIcon ([int]$s."item$n") $(if ($n -eq 6) { 22 } else { 25 }) $(if ($n -eq 5) { '0,0,7,0' } else { '0,0,3,0' }))) }
    [void](Add-Cell $g $its 5)
    $du = New-T (Format-Dur ([double]$Game.gameDuration)) 12 $C.Muted 'Normal' '10,0,0,0'; [void](Add-Cell $g $du 6)
    $row.Child = $g
    $row
}

# --- Ayar satırı (anahtar) -----------------------------------------------------------------------------
function New-ToggleRow([string]$Key, [string]$Title, [string]$Desc, [switch]$Compact) {
    $g = New-Grid @('*', 'Auto') $(if ($Compact) { '0,0,0,12' } else { '0,0,0,18' })
    $t = New-Stack 'Vertical'
    [void](Add-Kid $t (New-T $Title $(if ($Compact) { 13 } else { 14 }) $C.Text 'SemiBold'))
    if ($Desc) { [void](Add-Kid $t (New-Wrap $Desc $(if ($Compact) { 11.5 } else { 12.5 }) $C.Muted '0,2,12,0')) }
    [void](Add-Cell $g $t 0)
    $cb = New-Object Windows.Controls.CheckBox; $cb.Style = $win.Resources['Switch']; $cb.VerticalAlignment = 'Center'; $cb.Tag = $Key
    $cb.IsChecked = [bool]$Ayar[$Key]
    $cb.Add_Checked({ Set-AyarFromUi $this })
    $cb.Add_Unchecked({ Set-AyarFromUi $this })
    [void](Add-Cell $g $cb 1)
    $g
}
function Set-AyarFromUi($Cb) {
    $k = [string]$Cb.Tag; $v = [bool]$Cb.IsChecked
    if ($Ayar[$k] -eq $v) { return }
    $Ayar[$k] = $v; Save-Ayar
    if ($k -eq 'startWithWindows') { try { Set-Autostart $v } catch { Show-Toast 'Windows açılışı ayarlanamadı'; return } }
    Show-Toast $(if ($v) { 'Açıldı' } else { 'Kapatıldı' }) 2
}

# --- Şampiyonlar ---------------------------------------------------------------------------------------
function Render-Champs {
    $b = $ui.ChampsBody; $b.Children.Clear()
    if (-not $Meta) { [void](Add-Kid $b (New-PageTitle 'Şampiyonlar' 'İstatistik verisi yok: Ayarlar > Verileri güncelle')); return }
    if (-not $st.ChampsLane) { $st.ChampsLane = Get-MainRole }
    $lane = $st.ChampsLane
    [void](Add-Kid $b (New-PageTitle 'Şampiyonlar' "Yama $($Meta['patch']) · Emerald+ dereceli · kademe: kazanma ve seçilme oranından"))
    $bar = New-Grid @('*', 'Auto') '0,0,0,16'
    $pills = New-Stack 'Horizontal'
    foreach ($l in $Lanes) {
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.Resources['Pill']; $rb.Content = $LaneTr[$l]; $rb.Tag = $l; $rb.GroupName = 'champslane'
        $rb.IsChecked = ($l -eq $lane)
        $rb.Add_Checked({ $st.ChampsLane = [string]$this.Tag; Render-Champs })
        [void](Add-Kid $pills $rb)
    }
    [void](Add-Cell $bar $pills 0)
    $rows = @(Get-TierList $lane)
    if ($st.Filter) { $rows = @($rows | Where-Object { (ConvertTo-Fold (Get-CName $_.Cid)).Contains($st.Filter) }) }
    [void](Add-Cell $bar (New-T "$($rows.Count) şampiyon" 12.5 $C.Muted) 1)
    [void](Add-Kid $b $bar)

    $list = New-Stack 'Vertical'
    $cols = @('54', '*', '84', '96', '90', '104', '132', '30')
    $hd = New-Grid $cols '0,0,0,6'
    $i = 0
    foreach ($h in '#', 'Şampiyon', 'Kademe', 'Kazanma', 'Seçilme', 'Master+ oyun', 'Zorlandığı', '') { [void](Add-Cell $hd (New-T $h 11.5 $C.Muted 'SemiBold' '14,0,0,0') $i); $i++ }
    [void](Add-Kid $list $hd)
    foreach ($r in $rows) {
        $row = New-Object Windows.Controls.Border; $row.CornerRadius = '10'; $row.Margin = '0,0,0,4'; $row.Padding = '0,7'; $row.Tag = @{ Cid = $r.Cid; Lane = $lane }
        Set-Hover $row '#00000000' '#1A1F29'
        $g = New-Grid $cols
        [void](Add-Cell $g (New-T ([string]$r.Rank) 13 $C.Muted 'SemiBold' '16,0,0,0') 0)
        $nm = New-Stack 'Horizontal'
        [void](Add-Kid $nm (New-ChampIcon $r.Cid 38 '9' '0,0,12,0')); [void](Add-Kid $nm (New-T (Get-CName $r.Cid) 14 $C.Text 'SemiBold'))
        [void](Add-Cell $g $nm 1)
        $tb = New-TierBadge $r.Tier 38 13; $tb.Margin = '14,0,0,0'; [void](Add-Cell $g $tb 2)
        [void](Add-Cell $g (New-T (Format-Pct $r.Wr 2) 13.5 (Get-WrColor $r.Wr) 'SemiBold' '14,0,0,0') 3)
        [void](Add-Cell $g (New-T (Format-Pct $r.Pr) 13 $C.Sub 'Normal' '14,0,0,0') 4)
        [void](Add-Cell $g (New-T $(if ($r.N) { Format-N $r.N } else { '-' }) 13 $C.Sub 'Normal' '14,0,0,0') 5)
        $cn = New-Stack 'Horizontal' '14,0,0,0'
        foreach ($m in @(Get-Matchups $r.Cid $lane | Sort-Object Wr | Select-Object -First 3)) { [void](Add-Kid $cn (New-ChampIcon $m.Cid 26 '6' '0,0,5,0' "$(Get-CName $m.Cid): $(Format-Pct $m.Wr)")) }
        [void](Add-Cell $g $cn 6)
        [void](Add-Cell $g (New-Glyph 'E76C' 11 $C.Muted) 7)
        $row.Child = $g
        $row.Add_MouseLeftButtonUp({ Open-Champ $this.Tag.Cid $this.Tag.Lane })
        [void](Add-Kid $list $row)
    }
    [void](Add-Kid $b (New-Card $list '0' '10,14'))
}
function Open-Champ([int]$Cid, [string]$Lane) {
    if (-not $Lane -or -not $Meta['lanes'][$Lane]["$Cid"]) { $Lane = Get-MainLane $Cid }
    $st.ChampCid = $Cid; $st.ChampLane = $Lane
    Render-Champ
    Show-Page 'PageChamp'
}
function Render-Champ {
    $b = $ui.ChampBody; $b.Children.Clear()
    $cid = $st.ChampCid; $lane = $st.ChampLane
    if (-not $cid) { return }
    $d = $Meta['lanes'][$lane]["$cid"]; $bd = $Builds["$cid|$lane"]
    $back = New-Stack 'Horizontal' '0,0,0,14'; $back.Cursor = 'Hand'; $back.HorizontalAlignment = 'Left'; $back.Background = Get-Br '#00000000'
    [void](Add-Kid $back (New-Glyph 'E72B' 12 $C.Sub '0,0,8,0')); [void](Add-Kid $back (New-T 'Şampiyonlar' 12.5 $C.Sub))
    $back.Add_MouseLeftButtonUp({ Show-Page 'PageChamps' })
    [void](Add-Kid $b $back)

    # Başlık
    $hg = New-Grid @('Auto', '*', 'Auto')
    $ic = New-ChampIcon $cid 88 '18' '0,0,22,0'; $ic.BorderBrush = Get-Br $C.Gold; $ic.BorderThickness = '2'
    [void](Add-Cell $hg $ic 0)
    $info = New-Stack 'Vertical'; $info.VerticalAlignment = 'Center'
    $nl = New-Stack 'Horizontal'
    [void](Add-Kid $nl (New-T (Get-CName $cid) 30 $C.Text 'Bold'))
    if ($DD.Champ.ContainsKey($cid)) { [void](Add-Kid $nl (New-T $DD.Champ[$cid].Title 14 $C.Muted 'Normal' '12,10,0,0')) }
    [void](Add-Kid $info $nl)
    $pills = New-Stack 'Horizontal' '0,10,0,0'
    foreach ($l in $Lanes) {
        $ld = $Meta['lanes'][$l]["$cid"]
        if (-not $ld -or ([double]$ld['pr'] -lt 0.3 -and $l -ne $lane)) { continue }
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.Resources['Pill']; $rb.Content = $LaneTr[$l]; $rb.Tag = $l; $rb.GroupName = 'champlane'
        $rb.IsChecked = ($l -eq $lane)
        $rb.Add_Checked({ $st.ChampLane = [string]$this.Tag; Render-Champ })
        [void](Add-Kid $pills $rb)
    }
    [void](Add-Kid $info $pills)
    [void](Add-Cell $hg $info 1)
    $stats = New-Stack 'Horizontal'; $stats.VerticalAlignment = 'Center'
    $tier = Get-Tier $cid $lane
    foreach ($s in @(@('Kademe', $null), @('Kazanma', $(if ($d) { Format-Pct $d['wr'] 2 } else { '-' })), @('Seçilme', $(if ($d) { Format-Pct $d['pr'] } else { '-' })), @('Master+ oyun', $(if ($bd) { Format-N $bd['n'] } else { '-' })))) {
        $box = New-Stack 'Vertical' '22,0,0,0'
        [void](Add-Kid $box (New-T $s[0] 11.5 $C.Muted))
        if ($null -eq $s[1]) { $tb = New-TierBadge $tier 44 15; $tb.Margin = '0,6,0,0'; [void](Add-Kid $box $tb) }
        else { [void](Add-Kid $box (New-T $s[1] 20 $(if ($s[0] -eq 'Kazanma' -and $d) { Get-WrColor ([double]$d['wr']) } else { $C.Text }) 'Bold' '0,4,0,0')) }
        [void](Add-Kid $stats $box)
    }
    [void](Add-Cell $hg $stats 2)
    $hc = New-Card $hg '0,0,0,18' '24'
    [void](Add-Kid $b $hc)
    if (-not $d) { [void](Add-Kid $b (New-Card (New-T 'Bu rol için veri yok.' 13 $C.Sub))); return }

    $cols = New-Grid @('3*', '2*')
    $left = New-Stack 'Vertical' '0,0,16,0'; $right = New-Stack 'Vertical'
    [void](Add-Cell $cols $left 0); [void](Add-Cell $cols $right 1)
    $set0 = if ($bd) { @($bd['sets'])[0] } else { $null }

    # Rünler
    $rn = if ($set0 -and $set0['runes']) { $set0['runes'] } else { $d['runes'] }
    if ($rn) {
        $rs = New-Stack 'Vertical'
        $rwr = if ($set0 -and $set0['runesWr']) { "Kazanma $(Format-Pct $set0['runesWr']) · $(Format-N $set0['runesN']) oyun · Master+" } elseif ($d['runes']['wr']) { "Kazanma $(Format-Pct $d['runes']['wr']) · $(Format-N $d['runes']['n']) oyun · Emerald+" } else { '' }
        [void](Add-Kid $rs (New-Head 'Rünler' $rwr '0,0,0,16'))
        [void](Add-Kid $rs (New-RuneTree @($rn['pri'] | ForEach-Object { [int]$_ }) @($rn['sec'] | ForEach-Object { [int]$_ }) @($rn['mod'] | ForEach-Object { [int]$_ })))
        [void](Add-Kid $left (New-Card $rs))
    }
    # Eşyalar
    if ($bd) {
        $is = New-Stack 'Vertical'
        [void](Add-Kid $is (New-Head 'Eşya Dizilimi' "Master+ oyuncuların bu şampiyonda aldıkları · $(Format-N $bd['n']) oyun" '0,0,0,16'))
        $top = New-Grid @('Auto', 'Auto', '*') '0,0,0,18'
        $st0 = @($bd['start'])[0]
        if ($st0) {
            $c1 = New-Stack 'Vertical' '0,0,30,0'; [void](Add-Kid $c1 (New-T 'Başlangıç' 12 $C.Sub 'SemiBold' '0,0,0,8'))
            $r1 = New-Stack 'Horizontal'; foreach ($i in @($st0['ids'])) { [void](Add-Kid $r1 (New-ItemIcon ([int]$i) 40 '0,0,6,0')) }; [void](Add-Kid $c1 $r1)
            [void](Add-Kid $c1 (New-StatLine "Kazanma $(Format-Pct $st0['wr']) · Seçilme $(Format-Pct $st0['pr'])"))
            [void](Add-Cell $top $c1 0)
        }
        if ($set0 -and $set0['core']) {
            $c2 = New-Stack 'Vertical' '0,0,30,0'; [void](Add-Kid $c2 (New-T 'Çekirdek eşyalar' 12 $C.Sub 'SemiBold' '0,0,0,8'))
            $r2 = New-Stack 'Horizontal'; $first = $true
            foreach ($i in @($set0['core'])) { if (-not $first) { [void](Add-Kid $r2 (New-Glyph 'E76C' 10 $C.Muted '6,0,6,0')) }; $first = $false; [void](Add-Kid $r2 (New-ItemIcon ([int]$i) 40)) }
            [void](Add-Kid $c2 $r2)
            [void](Add-Kid $c2 (New-StatLine "Kazanma $(Format-Pct $set0['coreWr']) · $(Format-N $set0['coreN']) oyun"))
            [void](Add-Cell $top $c2 1)
        }
        $boots = @(@($bd['boots']) | Where-Object { [int]$_['id'] -notin 9999, 0, 1001 -and [double]$_['pr'] -ge 3 } | Select-Object -First 2)
        if ($boots.Count) {
            $c3 = New-Stack 'Vertical'; [void](Add-Kid $c3 (New-T 'Botlar' 12 $C.Sub 'SemiBold' '0,0,0,8'))
            $r3 = New-Stack 'Horizontal'
            foreach ($x in $boots) { $bx = New-Stack 'Vertical' '0,0,14,0'; [void](Add-Kid $bx (New-ItemIcon ([int]$x['id']) 40)); [void](Add-Kid $bx (New-T (Format-Pct $x['wr']) 11.5 (Get-WrColor ([double]$x['wr'])) 'SemiBold' '0,5,0,0')); [void](Add-Kid $bx (New-T (Format-Pct $x['pr']) 10.5 $C.Muted)); [void](Add-Kid $r3 $bx) }
            [void](Add-Kid $c3 $r3)
            [void](Add-Cell $top $c3 2)
        }
        [void](Add-Kid $is $top)
        [void](Add-Kid $is (New-T 'Sıraya göre seçenekler' 12 $C.Sub 'SemiBold' '0,0,0,10'))
        $og = New-Grid @('*', '*', '*', '*', '*')
        $slots = 'item1', 'item2', 'item3', 'item4', 'item5'
        for ($si = 0; $si -lt 5; $si++) {
            $cs = New-Stack 'Vertical' '0,0,10,0'
            [void](Add-Kid $cs (New-T "$($si + 1). eşya" 11.5 $C.Muted 'Normal' '0,0,0,8'))
            foreach ($x in @(@($bd['items'][$slots[$si]]) | Where-Object { $_ } | Select-Object -First 3)) {
                $rr = New-Grid @('Auto', '*') '0,0,0,8'
                [void](Add-Cell $rr (New-ItemIcon ([int]$x['id']) 34 '0,0,8,0') 0)
                $tx = New-Stack 'Vertical'; [void](Add-Kid $tx (New-T (Format-Pct $x['wr']) 12 (Get-WrColor ([double]$x['wr'])) 'SemiBold')); [void](Add-Kid $tx (New-T (Format-Pct $x['pr']) 10.5 $C.Muted))
                [void](Add-Cell $rr $tx 1)
                [void](Add-Kid $cs $rr)
            }
            [void](Add-Cell $og $cs $si)
        }
        [void](Add-Kid $is $og)
        [void](Add-Kid $left (New-Card $is))
    }
    # Beceri sırası
    $seq = Get-SkillSeq $cid $lane
    if ($seq) {
        $ks = New-Stack 'Vertical'
        $prio = if ($set0 -and $set0['skillPrio']) { [string]$set0['skillPrio'] } elseif ($bd -and $bd['skill']) { [string]@($bd['skill'])[0]['prio'] } else { '' }
        $hh = New-Grid @('*', 'Auto') '0,0,0,14'
        [void](Add-Cell $hh (New-Head 'Beceri Sırası' 'Master+ en çok oynanan sıra' '0') 0)
        if ($prio) {
            $pp = New-Stack 'Horizontal'; $pp.VerticalAlignment = 'Center'; $first = $true
            foreach ($ch in $prio.ToCharArray()) { if (-not $first) { [void](Add-Kid $pp (New-Glyph 'E76C' 9 $C.Muted '6,0,6,0')) }; $first = $false; [void](Add-Kid $pp (New-Chip ([string]$ch) '#0D2C2B' $C.Accent '0' 13)) }
            [void](Add-Cell $hh $pp 1)
        }
        [void](Add-Kid $ks $hh)
        [void](Add-Kid $ks (New-SkillGrid $seq $cid))
        [void](Add-Kid $left (New-Card $ks))
    }
    # Sağ: büyüler, eşleşmeler
    if ($bd -and $bd['spells']) {
        $ss = New-Stack 'Vertical'
        [void](Add-Kid $ss (New-Head 'Sihirdar Büyüleri' '' '0,0,0,12'))
        foreach ($sp in @(@($bd['spells']) | Where-Object { [double]$_['pr'] -ge 2 } | Select-Object -First 2)) {
            $rr = New-Grid @('Auto', 'Auto', '*') '0,0,0,10'
            $ids = @($sp['ids'])
            [void](Add-Cell $rr (New-SpellIcon ([int]$ids[0]) 36 '0,0,6,0') 0); [void](Add-Cell $rr (New-SpellIcon ([int]$ids[1]) 36 '0,0,14,0') 1)
            $tx = New-Stack 'Vertical'; $tx.VerticalAlignment = 'Center'
            [void](Add-Kid $tx (New-T "Kazanma $(Format-Pct $sp['wr'])" 12.5 (Get-WrColor ([double]$sp['wr'])) 'SemiBold')); [void](Add-Kid $tx (New-T "Seçilme $(Format-Pct $sp['pr'])" 11.5 $C.Muted))
            [void](Add-Cell $rr $tx 2)
            [void](Add-Kid $ss $rr)
        }
        [void](Add-Kid $right (New-Card $ss))
    }
    $mu = @(Get-Matchups $cid $lane)
    if ($mu.Count) {
        foreach ($side in 'best', 'worst') {
            $ms = New-Stack 'Vertical'
            $pick = if ($side -eq 'best') { @($mu | Sort-Object Wr -Descending | Select-Object -First 5) } else { @($mu | Sort-Object Wr | Select-Object -First 5) }
            [void](Add-Kid $ms (New-Head $(if ($side -eq 'best') { 'Güçlü Olduğu' } else { 'Zorlandığı' }) "$($LaneTr[$lane]) rakiplerine karşı, en az 100 oyun" '0,0,0,12'))
            foreach ($m in $pick) {
                $rr = New-Object Windows.Controls.Border; $rr.CornerRadius = '8'; $rr.Padding = '6,5'; $rr.Margin = '0,0,0,4'; $rr.Tag = @{ Cid = $m.Cid; Lane = $lane }
                Set-Hover $rr '#00000000' '#1A1F29'
                $g = New-Grid @('Auto', '*', 'Auto')
                [void](Add-Cell $g (New-ChampIcon $m.Cid 32 '8' '0,0,10,0') 0)
                [void](Add-Cell $g (New-T (Get-CName $m.Cid) 13 $C.Text 'SemiBold') 1)
                $tx = New-Stack 'Vertical'; $t1 = New-T (Format-Pct $m.Wr) 13 (Get-WrColor $m.Wr) 'Bold'; $t1.HorizontalAlignment = 'Right'; [void](Add-Kid $tx $t1)
                $t2 = New-T "$(Format-N $m.N) oyun" 10.5 $C.Muted; $t2.HorizontalAlignment = 'Right'; [void](Add-Kid $tx $t2)
                [void](Add-Cell $g $tx 2)
                $rr.Child = $g
                $rr.Add_MouseLeftButtonUp({ Open-Champ $this.Tag.Cid $this.Tag.Lane })
                [void](Add-Kid $ms $rr)
            }
            [void](Add-Kid $right (New-Card $ms))
        }
    }
    [void](Add-Kid $b $cols)
}

# --- Canlı ----------------------------------------------------------------------------------------------
function Get-FileSig([string[]]$Names) { (@($Names | ForEach-Object { $f = Join-Path $DataDir $_; if (Test-Path $f) { (Get-Item $f).LastWriteTime.Ticks } else { 0 } }) -join '|') }
function Update-LiveTick {
    $phase = Get-LivePhase
    if ($phase -eq 'ChampSelect') {
        $sig = Get-FileSig 'son-secim.json', 'esya-plan.json', 'orman-rota.json'
        if ($sig -ne $st.SelSig) { $st.SelSig = $sig; Render-Live }
    } elseif ($phase -eq 'InProgress') {
        if ($OyunOrnek) { if (-not $st.Live) { $st.Live = [IO.File]::ReadAllText($OyunOrnek, [Text.Encoding]::UTF8) | ConvertFrom-Json; Render-Live }; return }
        if (-not $st.LiveBusy -and ((Get-Date) - $st.LiveAt).TotalSeconds -ge 3) {
            $st.LiveBusy = $true; $st.LiveAt = Get-Date
            Start-Bg {
                param($Root)
                . (Join-Path $Root 'lcu-common.ps1')
                try { $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8; $wc.DownloadString('https://127.0.0.1:2999/liveclientdata/allgamedata') | ConvertFrom-Json } catch { $null }
            } @($Root) { param($r) $st.LiveBusy = $false; $st.Live = $r; if ($st.Page -eq 'PageLive') { Render-Live } }
        }
    }
}
function New-Empty([string]$Glyph, [string]$Title, [string]$Text, [string]$Color = '#8B94A7') {
    $s = New-Stack 'Vertical' '0,30,0,30'; $s.HorizontalAlignment = 'Center'
    $g = New-Glyph $Glyph 40 $Color; $g.HorizontalAlignment = 'Center'; [void](Add-Kid $s $g)
    $t = New-T $Title 20 $C.Text 'Bold' '0,16,0,0'; $t.HorizontalAlignment = 'Center'; [void](Add-Kid $s $t)
    $w = New-Wrap $Text 13 $C.Sub '0,8,0,0'; $w.TextAlignment = 'Center'; $w.MaxWidth = 520; [void](Add-Kid $s $w)
    New-Card $s
}
function Render-Live {
    $b = $ui.LiveBody; $b.Children.Clear()
    $phase = Get-LivePhase
    if (-not $st.Ok -and -not $CanliOrnek -and -not $OyunOrnek) {
        [void](Add-Kid $b (New-PageTitle 'Canlı' 'Seçim ekranı ve oyun sırasında'))
        [void](Add-Kid $b (New-Empty 'E7FC' 'League istemcisi kapalı' 'İstemciyi açınca burası canlanır: seçimde ban ve şampiyon önerileri, kilitleyince rün, eşya ve beceri planı, oyunda koridor farkları.'))
        return
    }
    switch ($phase) {
        'ChampSelect' { Render-LiveSelect; return }
        'InProgress' { Render-LiveGame; return }
    }
    [void](Add-Kid $b (New-PageTitle 'Canlı' 'Seçim ekranı ve oyun sırasında'))
    switch ($phase) {
        'ReadyCheck' { [void](Add-Kid $b (New-Empty 'E73E' 'Maç bulundu!' $(if ($Ayar.autoAccept) { 'Otomatik kabul açık: asistan kabul ediyor.' } else { 'Otomatik kabul kapalı: istemciden kabul et.' }) $C.Win)) }
        'Matchmaking' { [void](Add-Kid $b (New-Empty 'E721' 'Maç aranıyor' $(if ($Ayar.autoAccept) { 'Maç bulununca otomatik kabul edilecek. Seçim başlayınca bu sayfa açılır.' } else { 'Seçim başlayınca bu sayfa açılır.' }) $C.Accent)) }
        default { [void](Add-Kid $b (New-Empty 'E7FC' 'Maç bekleniyor' 'Sıraya gir: seçim başlayınca ban ve şampiyon önerileri burada ve istemcinin üstündeki kartta görünür.')) }
    }
}
function Render-LiveSelect {
    $b = $ui.LiveBody
    $sel = Read-J (Join-Path $DataDir 'son-secim.json')
    $fresh = $sel -and ($CanliOrnek -or ((Get-Date) - [datetime]$sel['time']).TotalMinutes -lt 15)
    $lane = if ($fresh) { [string]$sel['myLane'] } else { '' }
    $sub = if ($lane) { "Rolün: $($LaneTr[$lane]) · Yama $($sel['patch'])" } else { 'Rol bekleniyor' }
    $tg = New-Grid @('*', 'Auto')
    [void](Add-Cell $tg (New-PageTitle 'Şampiyon Seçimi' $sub) 0)
    if ($fresh -and $sel['myPickId'] -and $sel['locked']) { $ch = New-Chip "Kilitlendi: $(Get-CName ([int]$sel['myPickId']))" '#14211E' $C.Win '0' 12.5; [void](Add-Cell $tg $ch 1) }
    [void](Add-Kid $b $tg)
    if (-not $fresh) { [void](Add-Kid $b (New-Empty 'E895' 'Öneriler hazırlanıyor' 'Asistan seçimi okuyor; birkaç saniye içinde burada görünür.')); return }

    $cols = New-Grid @('3*', '2*')
    $left = New-Stack 'Vertical' '0,0,16,0'; $right = New-Stack 'Vertical'
    [void](Add-Cell $cols $left 0); [void](Add-Cell $cols $right 1)

    # Ban önerileri
    $bans = @($sel['banRecommendations'])
    if ($bans.Count -and ([string]$sel['banStatus'] -eq 'bekliyor' -or -not $sel['locked'])) {
        $bs = New-Stack 'Vertical'
        [void](Add-Kid $bs (New-Head 'Ban Önerileri' $(if ($sel['banStatus'] -eq 'bekliyor') { 'Ban aşaması: rolüne ve muhtemel şampiyonuna göre' } else { 'Banlar bitti' }) '0,0,0,14'))
        $ug = New-Object Windows.Controls.Primitives.UniformGrid; $ug.Columns = [Math]::Min(5, $bans.Count); $ug.Rows = 1
        foreach ($x in $bans) {
            $cid = [int]$x['id']
            $t = New-Object Windows.Controls.Border; $t.CornerRadius = '12'; $t.Padding = '10'; $t.Margin = '0,0,10,0'; $t.Background = Get-Br '#1F171B'; $t.BorderBrush = Get-Br '#3A2026'; $t.BorderThickness = '1'
            $ts = New-Stack 'Vertical'
            $ci = New-Grid @('Auto') ; $ci.HorizontalAlignment = 'Center'
            [void](Add-Cell $ci (New-ChampIcon $cid 54 '12') 0)
            $xg = New-Glyph 'E711' 12 '#FFFFFF'; $xb = New-Object Windows.Controls.Border; $xb.Background = Get-Br '#E0434B'; $xb.CornerRadius = '9'; $xb.Width = 18; $xb.Height = 18; $xb.HorizontalAlignment = 'Right'; $xb.VerticalAlignment = 'Top'; $xb.Margin = '0,-5,-5,0'; $xg.HorizontalAlignment = 'Center'; $xg.FontSize = 8; $xb.Child = $xg
            [void](Add-Cell $ci $xb 0)
            [void](Add-Kid $ts $ci)
            $tn = New-T $(if ($cid) { Get-CName $cid } else { [string]$x['champion'] }) 13 $C.Text 'SemiBold' '0,8,0,0'; $tn.HorizontalAlignment = 'Center'; [void](Add-Kid $ts $tn)
            $tw = New-Wrap ([string]$x['why']) 11 $C.Sub '0,4,0,0'; $tw.TextAlignment = 'Center'; [void](Add-Kid $ts $tw)
            $t.Child = $ts
            [void](Add-Kid $ug $t)
        }
        [void](Add-Kid $bs $ug)
        [void](Add-Kid $left (New-Card $bs))
    }
    # Şampiyon önerileri
    $recs = @($sel['recommendations'] | Select-Object -First 5)
    if ($recs.Count -and -not $sel['locked']) {
        $rs = New-Stack 'Vertical'
        [void](Add-Kid $rs (New-Head 'Sana Önerilenler' 'Rakiplere, takımına ve senin ustalığına göre' '0,0,0,14'))
        $i = 0; $maxS = [Math]::Max(0.1, [double]$recs[0]['score'])
        foreach ($r in $recs) {
            $i++; $cid = [int]$r['id']
            $row = New-Object Windows.Controls.Border; $row.CornerRadius = '12'; $row.Padding = '12,10'; $row.Margin = '0,0,0,8'
            $row.Background = Get-Br $(if ($i -eq 1) { '#13252A' } else { '#181D26' }); if ($i -eq 1) { $row.BorderBrush = Get-Br '#1F5E5A'; $row.BorderThickness = '1' }
            $g = New-Grid @('28', 'Auto', '*', 'Auto')
            [void](Add-Cell $g (New-T "$i" 16 $(if ($i -eq 1) { $C.Accent } else { $C.Muted }) 'Bold') 0)
            [void](Add-Cell $g (New-ChampIcon $cid 48 '11' '0,0,14,0') 1)
            $mid = New-Stack 'Vertical'; $mid.VerticalAlignment = 'Center'
            [void](Add-Kid $mid (New-T $(if ($cid) { Get-CName $cid } else { [string]$r['champion'] }) 15 $C.Text 'SemiBold'))
            $notes = @(@($r['notes']) + @($r['compNote']) | Where-Object { $_ })
            $me = @()
            if ([int]$r['recentGames'] -gt 0) { $me += "son maçlarda $($r['recentWins'])/$($r['recentGames'])" }
            if ([int]$r['mastery'] -gt 0) { $me += "ustalık $(Format-N $r['mastery'])" }
            $nw = New-Wrap ((@($me) + @($notes)) -join ' · ') 11.5 $C.Sub '0,3,0,0'; [void](Add-Kid $mid $nw)
            $bar = New-Object Windows.Controls.Border; $bar.Height = 4; $bar.CornerRadius = '2'; $bar.Background = Get-Br '#232A35'; $bar.Margin = '0,8,40,0'
            $fill = New-Object Windows.Controls.Border; $fill.Height = 4; $fill.CornerRadius = '2'; $fill.HorizontalAlignment = 'Left'; $fill.Background = Get-Br $C.Accent
            $fill.Width = [Math]::Max(8, 260 * [Math]::Max(0, [double]$r['score']) / $maxS); $bar.Child = $fill
            [void](Add-Kid $mid $bar)
            [void](Add-Cell $g $mid 2)
            $wr = New-Stack 'Vertical'; $wr.VerticalAlignment = 'Center'
            $w1 = New-T (Format-Pct $r['estWr']) 20 (Get-WrColor ([double]$r['estWr'])) 'Bold'; $w1.HorizontalAlignment = 'Right'; [void](Add-Kid $wr $w1)
            $w2 = New-T 'tahmini kazanma' 10.5 $C.Muted; $w2.HorizontalAlignment = 'Right'; [void](Add-Kid $wr $w2)
            [void](Add-Cell $g $wr 3)
            $row.Child = $g
            [void](Add-Kid $rs $row)
        }
        [void](Add-Kid $left (New-Card $rs))
    }
    # Kilitlendiyse: plan
    $myCid = [int]$sel['myPickId']
    if ($sel['locked'] -and $myCid) {
        $plan = Read-J (Join-Path $DataDir 'esya-plan.json')
        $ps = New-Stack 'Vertical'
        [void](Add-Kid $ps (New-Head "$(Get-CName $myCid) Planı" 'Rakiplerine göre ayarlandı · rün ve eşya seti istemciye yazıldı' '0,0,0,16'))
        $rid = @()
        if ($plan -and $plan['runes']) { $rid = @($plan['runes'] | ForEach-Object { [int]$_ }) }
        if ($rid.Count -eq 9) { [void](Add-Kid $ps (New-RuneTree $rid[0..3] $rid[4..5] $rid[6..8])) }
        if ($sel['runes']) { [void](Add-Kid $ps (New-Wrap ([string]$sel['runes']) 11.5 $C.Muted '0,4,0,16')) }
        if ($plan) {
            $ig = New-Stack 'Horizontal' '0,0,0,16'
            if (@($plan['start']).Count) {
                $c1 = New-Stack 'Vertical' '0,0,28,0'; [void](Add-Kid $c1 (New-T 'Başlangıç' 12 $C.Sub 'SemiBold' '0,0,0,8'))
                $r1 = New-Stack 'Horizontal'; foreach ($x in @($plan['start'])) { [void](Add-Kid $r1 (New-ItemIcon ([int]$x) 40 '0,0,6,0')) }; [void](Add-Kid $c1 $r1); [void](Add-Kid $ig $c1)
            }
            $c2 = New-Stack 'Vertical' '0,0,28,0'; [void](Add-Kid $c2 (New-T 'Eşya sırası' 12 $C.Sub 'SemiBold' '0,0,0,8'))
            $r2 = New-Stack 'Horizontal'; $n = 0
            foreach ($x in @($plan['items'])) {
                $n++
                $bx = New-Grid @('Auto') '0,0,8,0'
                $tip = [string]$x['name'] + $(if ($x['why']) { " · $($x['why'])" } else { '' })
                $icn = New-ItemIcon ([int]$x['id']) 40 '0' $tip
                if ($x['why']) { $icn.BorderBrush = Get-Br $C.Warn; $icn.BorderThickness = '2' }
                [void](Add-Cell $bx $icn 0)
                $nb = New-Object Windows.Controls.Border; $nb.Background = Get-Br '#E00B0D12'; $nb.CornerRadius = '4'; $nb.HorizontalAlignment = 'Left'; $nb.VerticalAlignment = 'Bottom'; $nb.Padding = '3,0'; $nb.Child = New-T "$n" 9.5 $C.Text 'Bold'
                [void](Add-Cell $bx $nb 0)
                [void](Add-Kid $r2 $bx)
            }
            [void](Add-Kid $c2 $r2); [void](Add-Kid $ig $c2)
            if ($plan['boots']) { $c3 = New-Stack 'Vertical'; [void](Add-Kid $c3 (New-T 'Bot' 12 $C.Sub 'SemiBold' '0,0,0,8')); [void](Add-Kid $c3 (New-ItemIcon ([int]$plan['boots']) 40 '0' ([string]$plan['bootsName'] + $(if ($plan['bootsWhy']) { " · $($plan['bootsWhy'])" } else { '' })))); [void](Add-Kid $ig $c3) }
            [void](Add-Kid $ps $ig)
            $whys = @(@($plan['items']) | Where-Object { $_['why'] } | ForEach-Object { "$($_['name']): $($_['why'])" })
            if ($plan['early']) { $whys = @([string]$plan['early']) + $whys }
            foreach ($w in $whys) { $wr = New-Stack 'Horizontal' '0,0,0,6'; [void](Add-Kid $wr (New-Glyph 'E7BA' 12 $C.Warn '0,0,8,0')); [void](Add-Kid $wr (New-Wrap $w 12 $C.Sub)); [void](Add-Kid $ps $wr) }
        }
        $seq = Get-SkillSeq $myCid $lane
        if ($seq) { [void](Add-Kid $ps (New-T 'Beceri sırası' 12 $C.Sub 'SemiBold' '0,12,0,8')); [void](Add-Kid $ps (New-SkillGrid $seq $myCid)) }
        [void](Add-Kid $left (New-Card $ps))
        $route = Read-J (Join-Path $DataDir 'orman-rota.json')
        if ($lane -eq 'jungle' -and $route -and ((Get-Date) - [datetime]$route['time']).TotalMinutes -lt 20) {
            $rc = New-Stack 'Vertical'
            [void](Add-Kid $rc (New-Head 'Orman Rotası' "$(if ($route['side'] -eq 'ORDER') { 'Mavi' } else { 'Kırmızı' }) taraf · $($route['reason'])" '0,0,0,14'))
            $wp = New-Wrapp; $n = 0
            $tr = @{ blue = 'Mavi'; gromp = 'Kurbağa'; wolves = 'Kurtlar'; raptors = 'Kuşlar'; red = 'Kırmızı'; krugs = 'Krug'; scuttleTop = 'Üst yengeç'; scuttleBot = 'Alt yengeç'; gankTop = 'Üst gank'; gankBot = 'Alt gank' }
            $cc = @{ blue = '#4DA3FF'; red = '#F0545C'; scuttleTop = '#0AC8B9'; scuttleBot = '#0AC8B9'; gankTop = '#F5B342'; gankBot = '#F5B342' }
            foreach ($s in @($route['steps'])) {
                $n++
                if ($n -gt 1) { [void](Add-Kid $wp (New-Glyph 'E76C' 9 $C.Muted '2,8,6,0')) }
                $col = if ($cc.ContainsKey([string]$s)) { $cc[[string]$s] } else { '#C9CED8' }
                [void](Add-Kid $wp (New-Chip "$n · $($tr[[string]$s])" '#1A1F29' $col '0,0,4,6' 12))
            }
            [void](Add-Kid $rc $wp)
            if ($route['warning']) { $wr = New-Stack 'Horizontal' '0,8,0,0'; [void](Add-Kid $wr (New-Glyph 'E7BA' 12 $C.Warn '0,0,8,0')); [void](Add-Kid $wr (New-Wrap ([string]$route['warning']) 12 $C.Sub)); [void](Add-Kid $rc $wr) }
            [void](Add-Kid $rc (New-Wrap 'Oyunda mini haritanın üstünde çizilir; kestiğin kamp rotadan kalkar.' 11.5 $C.Muted '0,10,0,0'))
            [void](Add-Kid $left (New-Card $rc))
        }
    }
    # Sağ: takımlar
    foreach ($side in 'allyIds', 'enemyIds') {
        $ts = New-Stack 'Vertical'
        [void](Add-Kid $ts (New-Head $(if ($side -eq 'allyIds') { 'Takımın' } else { 'Rakipler' }) $(if ($side -eq 'enemyIds') { 'Roller tahmini (dereceli seçimde gizli)' } else { '' }) '0,0,0,12'))
        $m = $sel[$side]
        $n = 0
        if ($m) {
            foreach ($k in $m.Keys) {
                $n++; $cid = [int]$k
                $rr = New-Grid @('Auto', '*', 'Auto') '0,0,0,8'
                [void](Add-Cell $rr (New-ChampIcon $cid 38 '9' '0,0,12,0') 0)
                [void](Add-Cell $rr (New-T (Get-CName $cid) 13.5 $(if ($cid -eq $myCid) { $C.Accent } else { $C.Text }) 'SemiBold') 1)
                [void](Add-Cell $rr (New-Chip $LaneTr[[string]$m[$k]] '#1A1F29' $C.Sub '0') 2)
                [void](Add-Kid $ts $rr)
            }
        }
        if (-not $n) { [void](Add-Kid $ts (New-T 'Henüz seçim yok' 12.5 $C.Muted)) }
        [void](Add-Kid $right (New-Card $ts))
    }
    $as = New-Stack 'Vertical'
    [void](Add-Kid $as (New-Head 'Asistan' '' '0,0,0,10'))
    foreach ($k in @(@('autoRunes', 'Otomatik rün'), @('itemSets', 'Eşya seti'), @('selectCard', 'Seçim kartı'))) {
        $rr = New-Grid @('*', 'Auto') '0,0,0,6'
        [void](Add-Cell $rr (New-T $k[1] 12.5 $C.Sub) 0)
        [void](Add-Cell $rr (New-Chip $(if ($Ayar[$k[0]]) { 'Açık' } else { 'Kapalı' }) $(if ($Ayar[$k[0]]) { '#14211E' } else { '#22171C' }) $(if ($Ayar[$k[0]]) { $C.Win } else { $C.Loss }) '0') 1)
        [void](Add-Kid $as $rr)
    }
    [void](Add-Kid $right (New-Card $as))
    [void](Add-Kid $b $cols)
}
function Get-LiveCid($P) {
    $raw = [string]$P.rawChampionName
    $id = $raw -replace '^game_character_displayname_', ''
    foreach ($k in $DD.Champ.Keys) { if ($DD.Champ[$k].Id -eq $id) { return [int]$k } }
    foreach ($k in $DD.Champ.Keys) { if ($DD.Champ[$k].Name -eq [string]$P.championName) { return [int]$k } }
    0
}
function Get-ItemValue($P) { $s = 0; foreach ($it in @($P.items)) { $s += [int]$it.price * [Math]::Max(1, [int]$it.count) }; $s }
function Render-LiveGame {
    $b = $ui.LiveBody
    $L = $st.Live
    if (-not $L -or -not $L.allPlayers) {
        [void](Add-Kid $b (New-PageTitle 'Oyunda' 'Oyun verisi bekleniyor'))
        [void](Add-Kid $b (New-Empty 'E7FC' 'Oyun yükleniyor' 'Yükleme ekranı bitince koridor farkları ve eşya planı burada görünür.'))
        return
    }
    $meName = [string]$L.activePlayer.riotId; if (-not $meName) { $meName = [string]$L.activePlayer.summonerName }
    $players = @($L.allPlayers)
    $me = $players | Where-Object { $_.riotId -eq $meName -or $_.summonerName -eq $meName } | Select-Object -First 1
    if (-not $me) { $me = $players[0] }
    $myTeam = [string]$me.team
    $myCid = Get-LiveCid $me
    $gt = [double]$L.gameData.gameTime
    # Başlık
    $hg = New-Grid @('Auto', '*', 'Auto')
    [void](Add-Cell $hg (New-ChampIcon $myCid 64 '14' '0,0,18,0') 0)
    $hs = New-Stack 'Vertical'; $hs.VerticalAlignment = 'Center'
    [void](Add-Kid $hs (New-T "$(Get-CName $myCid) · Oyunda" 22 $C.Text 'Bold'))
    $sc = $me.scores
    [void](Add-Kid $hs (New-T ("{0} · seviye {1} · {2}/{3}/{4} · {5} CS" -f (Format-Dur $gt), $me.level, $sc.kills, $sc.deaths, $sc.assists, $sc.creepScore) 13 $C.Sub 'Normal' '0,4,0,0'))
    [void](Add-Cell $hg $hs 1)
    $gs = New-Stack 'Vertical'; $gs.VerticalAlignment = 'Center'
    $g1 = New-T ("{0:N0}" -f [double]$L.activePlayer.currentGold) 22 $C.Gold 'Bold'; $g1.HorizontalAlignment = 'Right'; [void](Add-Kid $gs $g1)
    $g2 = New-T 'altının' 11 $C.Muted; $g2.HorizontalAlignment = 'Right'; [void](Add-Kid $gs $g2)
    [void](Add-Cell $hg $gs 2)
    [void](Add-Kid $b (New-Card $hg '0,0,0,18' '22'))

    $cols = New-Grid @('3*', '2*')
    $left = New-Stack 'Vertical' '0,0,16,0'; $right = New-Stack 'Vertical'
    [void](Add-Cell $cols $left 0); [void](Add-Cell $cols $right 1)
    # Koridor farkları (eşya değerine göre)
    $ls = New-Stack 'Vertical'
    [void](Add-Kid $ls (New-Head 'Koridor Farkları' 'Oyuncuların eşya değerine göre (oyunun skor tablosundaki bilgiden)' '0,0,0,14'))
    $pos = @(@('TOP', 'Üst'), @('JUNGLE', 'Orman'), @('MIDDLE', 'Orta'), @('BOTTOM', 'Nişancı'), @('UTILITY', 'Destek'))
    $tot = 0
    foreach ($p in $pos) {
        $a = $players | Where-Object { $_.team -eq $myTeam -and $_.position -eq $p[0] } | Select-Object -First 1
        $e = $players | Where-Object { $_.team -ne $myTeam -and $_.position -eq $p[0] } | Select-Object -First 1
        if (-not $a -or -not $e) { continue }
        $diff = (Get-ItemValue $a) - (Get-ItemValue $e); $tot += $diff
        $rr = New-Grid @('Auto', '70', '*', 'Auto') '0,0,0,10'
        [void](Add-Cell $rr (New-ChampIcon (Get-LiveCid $a) 34 '8' '0,0,10,0') 0)
        [void](Add-Cell $rr (New-T $p[1] 12 $C.Sub) 1)
        $track = New-Grid @('*', '*'); $track.Height = 10; $track.VerticalAlignment = 'Center'; $track.Margin = '0,0,12,0'
        $bg = New-Object Windows.Controls.Border; $bg.Background = Get-Br '#1E242E'; $bg.CornerRadius = '5'; [void](Add-Cell $track $bg 0 0 2)
        $w = [Math]::Min(1.0, [Math]::Abs($diff) / 3000.0)
        $fill = New-Object Windows.Controls.Border; $fill.CornerRadius = '5'; $fill.Background = Get-Br $(if ($diff -ge 0) { $C.Win } else { $C.Loss })
        $fill.HorizontalAlignment = $(if ($diff -ge 0) { 'Left' } else { 'Right' })
        $fill.Tag = $w
        $fill.Add_Loaded({ $this.Width = [Math]::Max(3, $this.Parent.ActualWidth / 2 * [double]$this.Tag) })
        [void](Add-Cell $track $fill $(if ($diff -ge 0) { 1 } else { 0 }))
        $mid = New-Object Windows.Controls.Border; $mid.Width = 2; $mid.Background = Get-Br '#5C6578'; $mid.HorizontalAlignment = 'Right'; [void](Add-Cell $track $mid 0)
        [void](Add-Cell $rr $track 2)
        $et = New-Stack 'Horizontal'
        [void](Add-Kid $et (New-T ('{0}{1:N0}' -f $(if ($diff -ge 0) { '+' } else { '' }), $diff) 13 $(if ($diff -ge 0) { $C.Win } else { $C.Loss }) 'Bold' '0,0,10,0'))
        [void](Add-Kid $et (New-ChampIcon (Get-LiveCid $e) 34 '8'))
        [void](Add-Cell $rr $et 3)
        [void](Add-Kid $ls $rr)
    }
    [void](Add-Kid $ls (New-T ('Takım farkı: {0}{1:N0} altın' -f $(if ($tot -ge 0) { '+' } else { '' }), $tot) 13 $(if ($tot -ge 0) { $C.Win } else { $C.Loss }) 'SemiBold' '0,6,0,0'))
    [void](Add-Kid $left (New-Card $ls))
    # Eşya planı
    $plan = Read-J (Join-Path $DataDir 'esya-plan.json')
    if ($plan -and @($plan['items']).Count) {
        $owned = @($me.items | ForEach-Object { [int]$_.itemID })
        $is = New-Stack 'Vertical'
        [void](Add-Kid $is (New-Head 'Eşya Planı' 'Seçimde rakiplerine göre hazırlandı' '0,0,0,14'))
        $r = New-Stack 'Horizontal'; $next = $true
        foreach ($x in @($plan['items'])) {
            $id = [int]$x['id']; $have = $owned -contains $id
            $bx = New-Stack 'Vertical' '0,0,12,0'
            $icn = New-ItemIcon $id 44 '0' ([string]$x['name'])
            if ($have) { $icn.Opacity = 0.35 } elseif ($next) { $icn.BorderBrush = Get-Br $C.Accent; $icn.BorderThickness = '2' }
            [void](Add-Kid $bx $icn)
            $lbl = if ($have) { 'alındı' } elseif ($next) { 'SIRADAKİ' } else { '' }
            if (-not $have -and $next) { $next = $false }
            [void](Add-Kid $bx (New-T $lbl 10 $(if ($lbl -eq 'SIRADAKİ') { $C.Accent } else { $C.Muted }) 'SemiBold' '0,5,0,0'))
            [void](Add-Kid $r $bx)
        }
        [void](Add-Kid $is $r)
        [void](Add-Kid $left (New-Card $is))
    }
    # Takımlar
    foreach ($side in 'ally', 'enemy') {
        $ts = New-Stack 'Vertical'
        [void](Add-Kid $ts (New-Head $(if ($side -eq 'ally') { 'Takımın' } else { 'Rakipler' }) '' '0,0,0,12'))
        foreach ($p in @($players | Where-Object { ($_.team -eq $myTeam) -eq ($side -eq 'ally') })) {
            $rr = New-Grid @('Auto', '*') '0,0,0,10'
            [void](Add-Cell $rr (New-ChampIcon (Get-LiveCid $p) 36 '9' '0,0,10,0') 0)
            $s = New-Stack 'Vertical'
            [void](Add-Kid $s (New-T ("{0}  {1}/{2}/{3}" -f (Get-CName (Get-LiveCid $p)), $p.scores.kills, $p.scores.deaths, $p.scores.assists) 12.5 $C.Text 'SemiBold'))
            $its = New-Stack 'Horizontal' '0,4,0,0'
            foreach ($it in @($p.items | Where-Object { [int]$_.slot -lt 6 })) { [void](Add-Kid $its (New-ItemIcon ([int]$it.itemID) 20 '0,0,3,0' ([string]$it.displayName))) }
            [void](Add-Kid $s $its)
            [void](Add-Cell $rr $s 1)
            [void](Add-Kid $ts $rr)
        }
        [void](Add-Kid $right (New-Card $ts))
    }
    [void](Add-Kid $b $cols)
}

# --- Ayarlar ----------------------------------------------------------------------------------------------
function Get-WindowMode {
    try {
        $dirs = @()
        $pr = Get-CimInstance Win32_Process -Filter "name='LeagueClientUx.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pr -and $pr.ExecutablePath) { $dirs += Split-Path $pr.ExecutablePath -Parent }
        $dirs += 'C:\Riot Games\League of Legends', 'D:\Riot Games\League of Legends'
        foreach ($d in $dirs) { $f = Join-Path $d 'Config\game.cfg'; if (Test-Path $f) { foreach ($l in Get-Content $f) { if ($l -match '^WindowMode=(\d+)') { return [int]$Matches[1] } } } }
    } catch { }
    -1
}
function Render-Settings {
    $b = $ui.SettingsBody; $b.Children.Clear()
    [void](Add-Kid $b (New-PageTitle 'Ayarlar' 'Değişiklikler hemen uygulanır'))
    $s1 = New-Stack 'Vertical'
    [void](Add-Kid $s1 (New-Head 'Şampiyon Seçimi' '' '0,0,0,18'))
    foreach ($k in @(@('autoAccept', 'Otomatik kabul', 'Maç bulununca kabul eder.'),
                     @('autoRunes', 'Otomatik rün sayfası', 'Kilitleyince Master+ oyuncuların rün sayfasını, rakiplerine göre ayarlayıp kurar ("Claude: ..." adlı sayfa; diğer sayfalarına dokunmaz).'),
                     @('itemSets', 'Eşya seti', 'Mağazaya maça göre eşya seti yazar ("Claude: ..." adlı set).'),
                     @('selectCard', 'Seçim kartı', 'Seçim ekranında istemcinin üstünde ban ve şampiyon önerisi kartı.'),
                     @('autoLive', 'Seçimde Canlı sayfasını aç', 'Seçim başlayınca bu uygulamada Canlı sayfasına geçer.'),
                     @('beep', 'Sesli uyarı', 'Maç kabul edilince ve öneriler gelince kısa bip.'))) { [void](Add-Kid $s1 (New-ToggleRow $k[0] $k[1] $k[2])) }
    [void](Add-Kid $b (New-Card $s1 '0,0,0,16' '24'))

    $s2 = New-Stack 'Vertical'
    $hh = New-Grid @('*', 'Auto') '0,0,0,18'
    [void](Add-Cell $hh (New-Head 'Oyun İçi' '' '0') 0)
    $wm = Get-WindowMode
    $chip = switch ($wm) { 2 { New-Chip 'Pencere modu: Kenarlıksız' '#14211E' $C.Win '0' } 1 { New-Chip 'Pencere modu: Pencereli' '#1A1F29' $C.Sub '0' } 0 { New-Chip 'Tam ekran: oyun içi panel görünmez' '#2A2014' $C.Warn '0' } default { $null } }
    if ($chip) { [void](Add-Cell $hh $chip 1) }
    [void](Add-Kid $s2 $hh)
    if ($wm -eq 0) { [void](Add-Kid $s2 (New-Wrap 'Oyun içi özellikler için League''de Ayarlar > Video > Pencere Modu: Kenarlıksız seç.' 12.5 $C.Warn '0,-8,0,16')) }
    foreach ($k in @(@('scout', 'Oyuncu analizi', 'Yükleme ekranında sol üstte 10 oyuncunun derecesi, ustalığı ve son maçları.'),
                     @('minimapRoute', 'Orman rotası', 'Ormancıysan mini haritada ilk tur ve sonraki turlar; kestiğin kamp rotadan kalkar.'),
                     @('itemStrip', 'ŞİMDİ AL şeridi ve altın farkı', 'Mini haritanın üstünde alınacak parça ve koridor koridor altın farkı.'),
                     @('tabGold', 'Tab altın farkı', 'Tab''a basılı tutunca skor tablosunun yanında farklar.'),
                     @('skillHint', 'Beceri işareti', 'Seviye atlayınca hangi yeteneği geliştireceğin, yetenek çubuğunun üstünde.'))) { [void](Add-Kid $s2 (New-ToggleRow $k[0] $k[1] $k[2])) }
    [void](Add-Kid $b (New-Card $s2 '0,0,0,16' '24'))

    $s3 = New-Stack 'Vertical'
    [void](Add-Kid $s3 (New-Head 'Uygulama' '' '0,0,0,18'))
    [void](Add-Kid $s3 (New-ToggleRow 'startWithWindows' 'Windows açılışında başlat' 'Bilgisayar açılınca tepside sessizce başlar.'))
    [void](Add-Kid $s3 (New-ToggleRow 'toTray' 'Kapatınca tepside çalışsın' 'Pencereyi kapatınca otomatik kabul ve öneriler arka planda sürer. Tamamen çıkmak için tepsi simgesine sağ tıkla > Çıkış.'))
    [void](Add-Kid $b (New-Card $s3 '0,0,0,16' '24'))

    $s4 = New-Stack 'Vertical'
    [void](Add-Kid $s4 (New-Head 'Veriler' '' '0,0,0,14'))
    $mu = if ($Meta) { ([datetime]$Meta['updated']).ToString('dd.MM.yyyy HH:mm') } else { '-' }
    $bu = if ($BuildsAll) { ([datetime]$BuildsAll['updated']).ToString('dd.MM.yyyy HH:mm') } else { '-' }
    $yi = $st.YamaInfo
    if ($yi -and $yi.Latest -ne $yi.Cur -and -not $st.UpdProc) { [void](Add-Kid $s4 (New-Wrap "Yeni yama $($yi.Latest) çıktı. $(if ($yi.Guncelle) { 'Veriler güncelleniyor.' } else { "Veriler $($yi.Bekle) gün sonra kendiliğinden güncellenecek (ilk günlerde istatistik az olur); istersen şimdi de güncelleyebilirsin." })" 12.5 $C.Warn '0,0,0,10')) }
    [void](Add-Kid $s4 (New-Wrap "Yama $(if ($Meta) { $Meta['patch'] } else { '-' }) · şampiyon istatistikleri (Emerald+): $mu · build, eşya ve beceri sıraları (Master+, $(@($Builds.Keys).Count) şampiyon-rol): $bu" 12.5 $C.Sub '0,0,0,14'))
    $bg = New-Stack 'Horizontal'
    $btn = New-Object Windows.Controls.Button; $btn.Style = $win.Resources['Primary']; $btn.Content = 'Verileri şimdi güncelle'
    $btn.IsEnabled = -not $st.UpdProc
    $btn.Add_Click({ Start-DataUpdate })
    [void](Add-Kid $bg $btn)
    $st.UpdText = New-T $(if ($st.UpdProc) { 'Güncelleniyor...' } else { 'Yeni yamada program 3 gün sonra kendisi de günceller (15-25 dk).' }) 12 $C.Muted 'Normal' '14,0,0,0'
    [void](Add-Kid $bg $st.UpdText)
    [void](Add-Kid $s4 $bg)
    [void](Add-Kid $b (New-Card $s4 '0,0,0,16' '24'))

    $s5 = New-Stack 'Vertical'
    [void](Add-Kid $s5 (New-Head "LoL Asistan $AppVer" '' '0,0,0,10'))
    [void](Add-Kid $s5 (New-Wrap 'İstatistikler: lolalytics.com. İsimler ve simgeler: Riot Data Dragon. Sadece Riot''un resmi yerel arayüzlerini kullanır; oyun dosyalarına ve belleğe dokunmaz, senin yerine şampiyon seçmez.' 12 $C.Sub '0,0,0,8'))
    [void](Add-Kid $s5 (New-Wrap 'LoL Asistan, Riot Games tarafından onaylanmamıştır ve Riot Games''in ya da League of Legends''ın yapımında veya yönetiminde resmi olarak yer alan kimselerin görüşlerini yansıtmaz. League of Legends ve Riot Games, Riot Games, Inc.''in ticari markalarıdır.' 11 $C.Muted))
    [void](Add-Kid $b (New-Card $s5 '0,0,0,16' '24'))
}
function Start-DataUpdate([switch]$Auto) {
    if ($st.UpdProc) { return }
    $lock = Join-Path $DataDir 'guncelleme.lock'
    if (Test-Path $lock) {   # başka bir güncelleme sürüyorsa ikincisini açma
        $p = 0; [void][int]::TryParse(([IO.File]::ReadAllText($lock)).Trim(), [ref]$p)
        if ($p -and (Get-Process -Id $p -ErrorAction SilentlyContinue)) { if (-not $Auto) { Show-Toast 'Güncelleme zaten sürüyor' }; return }
    }
    $log = Join-Path $DataDir 'guncelleme.log'
    $g = Join-Path $Root 'guncelle.ps1'
    $a = if (Test-Path $g) { "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$g`" -Sessiz" }
         else { "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"& '$(Join-Path $Root 'meta-guncelle.ps1')'; if (`$LASTEXITCODE) { exit 1 }; & '$(Join-Path $Root 'build-guncelle.ps1')'`"" }
    try {
        $st.UpdProc = Start-Process powershell -ArgumentList $a -WindowStyle Hidden -PassThru -RedirectStandardOutput $log -RedirectStandardError (Join-Path $DataDir 'guncelleme-hata.log')
        Write-AppLog "Veri güncellemesi başladı$(if ($Auto) { ' (yeni yama, otomatik)' }) PID $($st.UpdProc.Id)."
        Show-Toast $(if ($Auto) { "Yeni yama $($st.YamaInfo.Latest): veriler arka planda güncelleniyor (15-25 dk)" } else { 'Veri güncellemesi başladı (15-25 dk)' }) 5
    } catch { Show-Toast 'Güncelleme başlatılamadı' }
    if ($st.Page -eq 'PageSettings') { Render-Settings }
}
function Update-UpdateProgress {
    if (((Get-Date) - $st.UpdAt).TotalSeconds -lt 1) { return }
    $st.UpdAt = Get-Date
    if ($st.UpdProc.HasExited) {
        $code = $st.UpdProc.ExitCode; $st.UpdProc = $null
        $script:Meta = Read-J (Join-Path $DataDir 'meta.json'); $script:BuildsAll = Read-J (Join-Path $DataDir 'builds.json')
        $script:Builds = if ($BuildsAll) { $BuildsAll['builds'] } else { @{} }; $TierCache.Clear(); $MuCache.Clear()
        $ui.PatchLbl.Text = if ($Meta) { "Yama $($Meta['patch'])" } else { 'Veri yok' }
        $st.EngineRestart = $true   # motorlar yeni veriyi okusun (seçimde/oyunda değilken)
        Write-AppLog "Veri güncellemesi bitti (çıkış $code)."
        Show-Toast $(if ($code -eq 0) { "Veriler güncellendi (yama $($Meta['patch']))" } else { 'Güncelleme tamamlanamadı; ayrıntı: data\guncelleme.log' }) 5
        $st.YamaAt = [datetime]::MinValue
        Invoke-Rerender
        return
    }
    if ($st.Page -ne 'PageSettings' -or -not $st.UpdText) { return }
    try {
        $fs = [IO.File]::Open((Join-Path $DataDir 'guncelleme.log'), 'Open', 'Read', 'ReadWrite'); $sr = New-Object IO.StreamReader($fs, $OemEnc); $all = $sr.ReadToEnd(); $sr.Close()
        $line = @($all -split "`r?`n" | Where-Object { $_.Trim() }) | Select-Object -Last 1
        if ($line) { $st.UpdText.Text = $line }
    } catch { }
}
# Yeni yama: Riot'un sürüm listesine bak; yama çıkalı 3 gün olduysa verileri kendisi günceller (ilk günlerde istatistik az olur)
function Start-YamaCheck {
    if (-not $Meta) { return }
    Start-Bg {
        param($Cur, $DataDir)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        try {
            $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'LoL-Asistan'
            $v = [regex]::Match($wc.DownloadString('https://ddragon.leagueoflegends.com/api/versions.json'), '"([0-9.]+)"').Groups[1].Value
            $latest = ($v -split '\.')[0..1] -join '.'
            if ($latest -eq $Cur) { return @{ Cur = $Cur; Latest = $latest; Guncelle = $false; Bekle = 0 } }
            $f = Join-Path $DataDir 'yama-durum.json'; $yama = ''; $ilk = ''
            if (Test-Path $f) { try { $o = Get-Content $f -Raw | ConvertFrom-Json; $yama = [string]$o.yama; $ilk = [string]$o.ilkGorulme } catch { } }
            if ($yama -ne $latest) { $ilk = (Get-Date).ToString('s'); @{ yama = $latest; ilkGorulme = $ilk } | ConvertTo-Json | Set-Content $f -Encoding UTF8 }
            $gun = ((Get-Date) - [datetime]$ilk).TotalDays
            @{ Cur = $Cur; Latest = $latest; Guncelle = ($gun -ge 3); Bekle = [int][Math]::Ceiling(3 - $gun) }
        } catch { $null }
    } @([string]$Meta['patch'], $DataDir) {
        param($r)
        if (-not $r) { return }
        $st.YamaInfo = $r
        if ($r.Guncelle) { Start-DataUpdate -Auto }
        if ($st.Page -eq 'PageSettings') { Render-Settings }
    }
}