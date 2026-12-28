<#
  LoL Asistan
  -----------
  1) Maç bulununca otomatik kabul eder.
  2) Şampiyon seçiminde senin rolün için en iyi pick'leri puanlar. Puan şunlardan oluşur:
       - Şampiyonun bu yamadaki gücü
       - Rakip takımın 5 şampiyonuna karşı matchup'ları (koridor rakibin en ağır)
       - Takım arkadaşlarınla sinerji
       - Takımın AP/AD ve ön saf (tank) dengesi
       - Senin o şampiyondaki ustalığın ve son maçlardaki kazanma oranın
  3) Şampiyonunu kilitleyince bu yamanın en iyi rün sayfasını "Claude: ..." adıyla kurar.
  4) Seçim durumunu data\son-secim.json dosyasına yazar (Claude detaylı yorum için okur).

  Veri: data\meta.json (meta-guncelle.ps1 ile her yamada güncellenir).

  Parametreler:
    -NoAutoAccept   Maçları otomatik kabul etme
    -NoRunes        Rün sayfası kurma
    -NoBeep         Ses çıkarma
    -DataDir        Veri klasörü (test için)
    -DryRun         İstemciye hiçbir şey yazma (test için)
#>
param(
    [switch]$NoAutoAccept,
    [switch]$NoRunes,
    [switch]$NoItems,
    [switch]$NoBeep,
    [string]$DataDir = '',
    [switch]$DryRun,
    [int]$ParentPid = 0      # uygulama: bu süreç kapanınca asistan da durur
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lcu-common.ps1"
if (-not $DataDir) { $DataDir = Join-Path $PSScriptRoot 'data' }

function Write-Log([string]$Message, [string]$Color = 'Gray') {
    Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) -ForegroundColor $Color
}
function Beep([int[]]$Notes) { if (-not $NoBeep -and (Get-Ayar 'beep')) { foreach ($n in $Notes) { [Console]::Beep($n, 150) } } }
function Read-Json([string]$Path) { [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json }
function Clamp([double]$v, [double]$lo, [double]$hi) { [Math]::Max($lo, [Math]::Min($hi, $v)) }

# Uygulama ayarları (data\ayarlar.json, LoL Asistan uygulamasından): kapatılan özellik çalışmaz
$AyarFile = Join-Path $DataDir 'ayarlar.json'
$script:AyarObj = $null; $script:AyarT = [datetime]::MinValue; $script:AyarTry = [datetime]::MinValue
function Get-Ayar([string]$Key) {
    if (((Get-Date) - $script:AyarTry).TotalSeconds -ge 2) {
        $script:AyarTry = Get-Date
        try {
            if (Test-Path $AyarFile) {
                $t = (Get-Item $AyarFile).LastWriteTime
                if ($t -ne $script:AyarT) { $script:AyarT = $t; $script:AyarObj = [IO.File]::ReadAllText($AyarFile, [Text.Encoding]::UTF8) | ConvertFrom-Json }
            } else { $script:AyarObj = $null }
        } catch { }
    }
    if ($script:AyarObj -and $null -ne $script:AyarObj.$Key) { return [bool]$script:AyarObj.$Key }
    $true
}

$Lanes   = 'top', 'jungle', 'middle', 'bottom', 'support'
$LaneTr  = @{ top = 'Üst'; jungle = 'Orman'; middle = 'Orta'; bottom = 'Nişancı'; support = 'Destek'; aram = 'ARAM' }
$LcuLane = @{ top = 'top'; jungle = 'jungle'; middle = 'middle'; bottom = 'bottom'; utility = 'support' }

# --- Veriler -------------------------------------------------------------------------------
$Meta = $null
$MetaFile = Join-Path $DataDir 'meta.json'
if (Test-Path $MetaFile) { $Meta = Read-Json $MetaFile }
# Maça göre eşya/rün motoru (data\builds.json + data\items.json, build-guncelle.ps1 ile)
. "$PSScriptRoot\lol-items.ps1"
$ItemsReady = Initialize-ItemData $DataDir

# Şampiyon isimleri/etiketleri ve hasar tipi istemciden (ilk bağlantıda doldurulur)
$Champ = @{}          # id -> @{ Name; Tags; Dmg }
function Initialize-Champions([hashtable]$Cred) {
    if ($Champ.Count) { return }
    foreach ($c in (Invoke-Lcu $Cred 'GET' '/lol-game-data/assets/v1/champion-summary.json')) {
        if ($c.id -gt 0) { $Champ[[int]$c.id] = @{ Name = $c.name; Alias = [string]$c.alias; Tags = @($c.roles); Dmg = $null } }
    }
}
function Get-ChampName([int]$Id) { if ($Champ.ContainsKey($Id)) { $Champ[$Id].Name } else { "#$Id" } }
function Get-Dmg([hashtable]$Cred, [int]$Id) {
    if (-not $Champ.ContainsKey($Id)) { return '' }
    if ($null -eq $Champ[$Id].Dmg) {
        try { $Champ[$Id].Dmg = [string](Invoke-Lcu $Cred 'GET' "/lol-game-data/assets/v1/champions/$Id.json").tacticalInfo.damageType }
        catch { $Champ[$Id].Dmg = '' }
    }
    $Champ[$Id].Dmg
}
function Test-Frontline([int]$Id) { $Champ.ContainsKey($Id) -and ($Champ[$Id].Tags -contains 'tank') }

# Rün isimleri (Türkçe) istemciden
$PerkName = @{}; $PerkStyle = @{}   # rün id -> isim, rün id -> stil id
function Initialize-Perks([hashtable]$Cred) {
    if ($PerkStyle.Count) { return }
    foreach ($p in (Invoke-Lcu $Cred 'GET' '/lol-perks/v1/perks'))  { $PerkName[[int]$p.id] = $p.name }
    foreach ($s in (Invoke-Lcu $Cred 'GET' '/lol-perks/v1/styles')) {
        $PerkName[[int]$s.id] = $s.name
        foreach ($slot in $s.slots) {
            if ($slot.type -ne 'kStatMod') { foreach ($perkId in $slot.perks) { $PerkStyle[[int]$perkId] = [int]$s.id } }
        }
    }
}

# --- Oyuncu profili: ustalık + son maçlardaki kazanma oranı ------------------------------------
$Mastery = @{}      # cid -> puan
$Personal = @{}     # cid -> @{ G; W }
function Update-Profile([hashtable]$Cred) {
    try { foreach ($m in (Invoke-Lcu $Cred 'GET' '/lol-champion-mastery/v1/local-player/champion-mastery')) { $Mastery[[int]$m.championId] = [int]$m.championPoints } } catch { }
    $script:Personal = @{}
    foreach ($beg in 0, 20, 40, 60, 80) {
        try { $mh = Invoke-Lcu $Cred 'GET' "/lol-match-history/v1/products/lol/current-summoner/matches?begIndex=$beg&endIndex=$($beg + 19)" } catch { break }
        $games = @($mh.games.games)
        foreach ($g in $games) {
            if ($g.queueId -notin 400, 420, 430, 440, 490) { continue }   # sadece Sihirdar Vadisi
            $p = $g.participants[0]; $cid = [int]$p.championId
            if (-not $script:Personal.ContainsKey($cid)) { $script:Personal[$cid] = @{ G = 0; W = 0 } }
            $script:Personal[$cid].G++; if ($p.stats.win) { $script:Personal[$cid].W++ }
        }
        if ($games.Count -lt 20) { break }
    }
}

# --- Rakip rollerini tahmin et (dereceli seçimde rakip rolleri gizli) ----------------------------
function Get-LanePr([int]$Cid, [string]$Lane) {
    # Şampiyonun oyunlarının yüzde kaçı bu rolde (lolalytics rol dağılımı)
    $share = $Meta.champs."$Cid".lanes.$Lane
    if ($null -ne $share) { return [double]$share }
    $x = $Meta.lanes.$Lane."$Cid"
    if ($x) { [double]$x.pr } else { 0.0 }
}
function Get-Permutations([object[]]$Items) {
    if ($Items.Count -le 1) { return ,@(,$Items) }
    $out = @()
    for ($i = 0; $i -lt $Items.Count; $i++) {
        $rest = @(); for ($j = 0; $j -lt $Items.Count; $j++) { if ($j -ne $i) { $rest += $Items[$j] } }
        foreach ($p in (Get-Permutations $rest)) { $out += ,(@($Items[$i]) + $p) }
    }
    ,$out
}
# Verilen şampiyonlara, boş roller içinden en olası rol atamasını bulur.
function Resolve-Lanes([int[]]$Cids, [string[]]$FreeLanes) {
    $result = @{}
    if (-not $Cids.Count -or -not $Meta) { return $result }
    $best = $null; $bestScore = [double]::NegativeInfinity
    $lanesToUse = @($FreeLanes)
    foreach ($perm in (Get-Permutations $lanesToUse)) {
        $score = 0.0
        for ($i = 0; $i -lt $Cids.Count -and $i -lt $perm.Count; $i++) { $score += [Math]::Log((Get-LanePr $Cids[$i] $perm[$i]) + 0.05) }
        if ($score -gt $bestScore) { $bestScore = $score; $best = $perm }
    }
    for ($i = 0; $i -lt $Cids.Count -and $i -lt $best.Count; $i++) { $result[$Cids[$i]] = $best[$i] }
    $result
}

# --- Puanlama motoru ---------------------------------------------------------------------------
$ShrinkK = 400   # az oyunlu matchup'ları ortalamaya çeker
function Get-Shrunk([object]$Pair, [double]$Base) {
    if (-not $Pair) { return $null }
    $wr = [double]$Pair[0]; $g = [double]$Pair[1]
    if ($g -le 0) { return $null }
    ($wr - $Base) * $g / ($g + $ShrinkK)
}
function Get-MatchupWeight([string]$MyLane, [string]$TheirLane) {
    if ($MyLane -eq $TheirLane) { return 1.0 }
    $botDuo = @('bottom', 'support')
    if ($botDuo -contains $MyLane -and $botDuo -contains $TheirLane) { return 0.8 }
    if ($MyLane -eq 'jungle' -or $TheirLane -eq 'jungle') { return 0.5 }
    0.3
}

function Get-Recommendations([hashtable]$Cred, [string]$MyLane, [hashtable]$AllyLanes, [hashtable]$EnemyLanes, [int[]]$Unavailable, [int[]]$Pickable) {
    $laneData = $Meta.lanes.$MyLane
    if (-not $laneData) { return @() }
    # Takım profili
    $allyIds = @($AllyLanes.Keys)
    $ap = 0; $ad = 0; $front = 0
    foreach ($a in $allyIds) { switch (Get-Dmg $Cred $a) { 'kMagic' { $ap++ } 'kPhysical' { $ad++ } 'kMixed' { $ap += 0.5; $ad += 0.5 } }; if (Test-Frontline $a) { $front++ } }

    $rows = @()
    foreach ($prop in $laneData.PSObject.Properties) {
        $cid = [int]$prop.Name; $d = $prop.Value
        if ($Unavailable -contains $cid) { continue }
        if ($Pickable.Count -and -not ($Pickable -contains $cid)) { continue }
        $m = if ($Mastery.ContainsKey($cid)) { $Mastery[$cid] } else { 0 }
        if ([double]$d.pr -lt 0.4 -and $m -lt 30000) { continue }
        $base = [double]$d.wr

        $sBase = Clamp ($base - 50) -4 4
        # Rakiplere karşı
        $sLane = 0.0; $sVs = 0.0; $vsNotes = @()
        foreach ($e in $EnemyLanes.Keys) {
            $el = $EnemyLanes[$e]
            $delta = Get-Shrunk $d.vs.$el."$e" $base
            if ($null -eq $delta) { continue }
            $w = Get-MatchupWeight $MyLane $el
            if ($el -eq $MyLane) { $sLane += $delta * $w } else { $sVs += $delta * $w }
            if ([Math]::Abs($delta) -ge 1.5) { $vsNotes += ('{0} {1}{2:N1}' -f (Get-ChampName $e), $(if ($delta -ge 0) { '+' } else { '' }), $delta) }
        }
        # Takım arkadaşlarıyla sinerji
        $sSyn = 0.0
        foreach ($a in $allyIds) {
            $delta = Get-Shrunk $d.with.($AllyLanes[$a])."$a" $base
            if ($null -ne $delta) { $sSyn += $delta * 0.4 }
        }
        # Takım dengesi
        $sComp = 0.0; $compNote = ''
        if ($allyIds.Count -ge 2) {
            $dmg = Get-Dmg $Cred $cid
            if ($ap -lt 1 -and $dmg -eq 'kMagic')      { $sComp += 1.0; $compNote = 'takıma AP katar' }
            elseif ($ad -lt 1 -and $dmg -eq 'kPhysical') { $sComp += 1.0; $compNote = 'takıma AD katar' }
            elseif ($ap -ge 3 -and $dmg -eq 'kMagic')  { $sComp -= 0.7; $compNote = 'takım zaten AP ağır' }
            elseif ($ad -ge 3 -and $dmg -eq 'kPhysical') { $sComp -= 0.7; $compNote = 'takım zaten AD ağır' }
            if ($front -eq 0 -and $allyIds.Count -ge 3 -and (Test-Frontline $cid)) { $sComp += 0.7; $compNote = (@($compNote, 'ön saf eksik') | Where-Object { $_ }) -join ', ' }
        }
        # Oyuncu
        # Az oynanan şampiyonda gerçek kazanma oranı ortalamanın epey altında kalır
        $sMe = if ($m -ge 30000) { Clamp ([Math]::Log10($m / 10000 + 1) * 1.2) 0 1.5 } elseif ($m -ge 10000) { -0.8 } elseif ($m -ge 3000) { -1.8 } else { -3.0 }
        $pg = 0; $pw = 0
        if ($Personal.ContainsKey($cid)) { $pg = $Personal[$cid].G; $pw = $Personal[$cid].W }
        if ($pg -ge 3) { $sMe += Clamp ((($pw / $pg) - 0.5) * 6 * $pg / ($pg + 10)) -1.5 1.5 }

        $stat = $sBase + $sLane + $sVs + $sSyn
        $rows += [pscustomobject]@{
            Cid = $cid; Name = Get-ChampName $cid; Score = $stat + $sComp + $sMe
            EstWr = 50 + $stat; Base = $sBase; Lane = $sLane; Vs = $sVs; Syn = $sSyn; Comp = $sComp; Me = $sMe
            Mastery = $m; PG = $pg; PW = $pw; Tier = $d.tier; Notes = ($vsNotes -join ', '); CompNote = $compNote
        }
    }
    $rows | Sort-Object Score -Descending
}

# --- Ban önerisi -------------------------------------------------------------------------------
# Banın değeri = rakibin onu seçme olasılığı (Master+ seçilme oranı) × sana karşı getireceği avantaj.
# Avantaj = şampiyonun meta gücü (kazanma oranı − %50) + oynayacağın şampiyona karşı counter etkisi (×1,5).
# Takım arkadaşlarının seçmek istediği, zaten banlanan ve senin oynayacağın şampiyonlar banlanmaz.
function Get-BanRecommendations([hashtable]$Info, [object[]]$Recs, $S) {
    if (-not $Meta -or -not $Info.MyLane) { return @() }
    $me = $S.myTeam | Where-Object { $_.cellId -eq $S.localPlayerCellId } | Select-Object -First 1
    $myCid = if ($Info.MyPick -gt 0) { $Info.MyPick } elseif ([int]$me.championPickIntent -gt 0) { [int]$me.championPickIntent } elseif ($Recs.Count) { [int]$Recs[0].Cid } else { 0 }
    $skip = New-Object 'Collections.Generic.HashSet[int]'
    foreach ($b in $Info.Bans) { [void]$skip.Add([int]$b) }
    foreach ($a in $S.myTeam) { foreach ($c in [int]$a.championId, [int]$a.championPickIntent) { if ($c -gt 0) { [void]$skip.Add($c) } } }
    foreach ($e in $S.theirTeam) { if ([int]$e.championId -gt 0) { [void]$skip.Add([int]$e.championId) } }
    foreach ($grp in $S.actions) { foreach ($a in $grp) { if ($a.type -eq 'ban' -and $a.isAllyAction -and [int]$a.championId -gt 0) { [void]$skip.Add([int]$a.championId) } } }
    foreach ($r in ($Recs | Select-Object -First 2)) { [void]$skip.Add([int]$r.Cid) }
    if ($myCid -gt 0) { [void]$skip.Add($myCid) }

    $myData = if ($myCid -gt 0) { $Meta.lanes.($Info.MyLane)."$myCid" } else { $null }
    $myBase = if ($myData) { [double]$myData.wr } else { 50.0 }
    $acc = @{}
    foreach ($l in $Lanes) {
        $laneData = $Meta.lanes.$l
        if (-not $laneData) { continue }
        $laneW = [Math]::Max(0.35, (Get-MatchupWeight $Info.MyLane $l))
        foreach ($prop in $laneData.PSObject.Properties) {
            $cid = [int]$prop.Name; $d = $prop.Value
            if ($skip.Contains($cid)) { continue }
            $pr = [double]$d.pr
            if ($pr -lt 1.0) { continue }
            $metaAdv = Clamp ([double]$d.wr - 50) -3 6
            $counter = 0.0
            if ($myData) {
                $delta = Get-Shrunk $myData.vs.$l."$cid" $myBase
                if ($null -ne $delta) { $counter = -$delta * (Get-MatchupWeight $Info.MyLane $l) }
            }
            $val = ($pr / 100) * ($metaAdv + 1.5 * $counter) * $laneW
            if (-not $acc.ContainsKey($cid)) { $acc[$cid] = @{ Val = 0.0; Best = -1e9; Lane = $l; Wr = 0.0; Pr = 0.0; Counter = 0.0 } }
            $x = $acc[$cid]; $x.Val += $val
            if ($val -gt $x.Best) { $x.Best = $val; $x.Lane = $l; $x.Wr = [double]$d.wr; $x.Pr = $pr; $x.Counter = $counter }
        }
    }
    $myName = if ($myCid -gt 0) { Get-ChampName $myCid } else { '' }
    $out = foreach ($cid in $acc.Keys) {
        $x = $acc[$cid]
        if ($x.Val -le 0) { continue }
        $why = if ($x.Counter -ge 1.0 -and $myName) { '{0} karşısında güçlü ({1:+0.0})' -f $myName, $x.Counter }
               else { '{0} %{1:N1} kazanma, %{2:N0} seçilme' -f $LaneTr[$x.Lane], $x.Wr, $x.Pr }
        [pscustomobject]@{ Cid = $cid; Name = Get-ChampName $cid; Value = $x.Val; Lane = $x.Lane; Why = $why }
    }
    @($out | Sort-Object Value -Descending | Select-Object -First 5)
}
# Seçimde gösterdiğin (henüz kilitlemediğin) şampiyon: bu rolde kime karşı zorlanır, kime karşı rahat, bu maçtaki rakiplere karşı nasıl
function Get-HoverInfo([hashtable]$Info, $S) {
    if (-not $Meta -or -not $Info.MyLane -or $Info.MyLocked) { return $null }
    $me = $S.myTeam | Where-Object { $_.cellId -eq $S.localPlayerCellId } | Select-Object -First 1
    $cid = if ($Info.MyPick -gt 0) { $Info.MyPick } else { [int]$me.championPickIntent }
    if ($cid -le 0) { return $null }
    $lane = $Info.MyLane; $name = Get-ChampName $cid
    $d = $Meta.lanes.$lane."$cid"
    if (-not $d) { return [ordered]@{ id = $cid; champion = $name; lines = @("$name $($LaneTr[$lane]) rolünde çok az oynanıyor, karşılaşma verisi yok."); counters = @() } }
    $base = [double]$d.wr
    $fmt = { param($v) $(if ($v -ge 0) { '+' } else { '−' }) + ([Math]::Abs($v)).ToString('0.0', [Globalization.CultureInfo]'tr-TR') }
    $rows = @()
    if ($d.vs -and $d.vs.$lane) { foreach ($p in $d.vs.$lane.PSObject.Properties) { $x = Get-Shrunk $p.Value $base; if ($null -ne $x) { $rows += [pscustomobject]@{ Cid = [int]$p.Name; D = [double]$x } } } }
    $gone = @($Info.Bans) + @($Info.AllyLanes.Keys)
    $worst = @($rows | Where-Object { $_.D -le -0.5 -and $gone -notcontains $_.Cid } | Sort-Object D | Select-Object -First 3)
    $best = @($rows | Where-Object { $_.D -ge 0.5 } | Sort-Object D -Descending | Select-Object -First 3)
    $lines = @('{0} · {1} · %{2} kazanma' -f $name, $LaneTr[$lane], $base.ToString('0.0', [Globalization.CultureInfo]'tr-TR'))
    if ($worst.Count) { $lines += 'Zorlandığı: ' + (($worst | ForEach-Object { "$(Get-ChampName $_.Cid) ($(& $fmt $_.D))" }) -join ' · ') }
    if ($best.Count) { $lines += 'Rahat ettiği: ' + (($best | ForEach-Object { "$(Get-ChampName $_.Cid) ($(& $fmt $_.D))" }) -join ' · ') }
    $vs = @()
    foreach ($e in $Info.EnemyLanes.Keys) { $el = $Info.EnemyLanes[$e]; if ($d.vs -and $d.vs.$el) { $x = Get-Shrunk $d.vs.$el."$e" $base; if ($null -ne $x) { $vs += "$(Get-ChampName $e) $(& $fmt $x)" } } }
    if ($vs.Count) { $lines += 'Bu maçtaki rakiplere karşı: ' + ($vs -join ' · ') }
    $free = @($worst | Where-Object { @($Info.EnemyLanes.Keys) -notcontains $_.Cid })
    [ordered]@{ id = $cid; champion = $name; lines = $lines; counters = @($free | ForEach-Object { [ordered]@{ id = $_.Cid; champion = (Get-ChampName $_.Cid) } }) }
}

# Alt koridor ikilisi: yanındakinin gösterdiği/kilitlediği şampiyona göre sana en uygunlar,
# o henüz seçmediyse senin gösterdiğin şampiyonun en iyi eşleri. Veri: meta.json içindeki "with" (ikili kazanma oranı).
function Get-DuoInfo([hashtable]$Info, $S) {
    if (-not $Meta -or $Info.MyLane -notin 'bottom', 'support') { return $null }
    $lane = $Info.MyLane; $pl = if ($lane -eq 'bottom') { 'support' } else { 'bottom' }
    $plTr = if ($pl -eq 'support') { 'destekler' } else { 'nişancılar' }; $myTr = if ($lane -eq 'support') { 'destekler' } else { 'nişancılar' }
    $me = $S.myTeam | Where-Object { $_.cellId -eq $S.localPlayerCellId } | Select-Object -First 1
    $mate = $S.myTeam | Where-Object { $_.cellId -ne $S.localPlayerCellId -and $LcuLane[[string]$_.assignedPosition] -eq $pl } | Select-Object -First 1
    $pc = 0; $pLocked = $false
    if ($mate) { if ([int]$mate.championId -gt 0) { $pc = [int]$mate.championId; $pLocked = $true } else { $pc = [int]$mate.championPickIntent } }
    $mc = if ($Info.MyPick -gt 0) { [int]$Info.MyPick } else { [int]$me.championPickIntent }
    $fmt = { param($v) $(if ($v -ge 0) { '+' } else { '−' }) + ([Math]::Abs($v)).ToString('0.0', [Globalization.CultureInfo]'tr-TR') }
    $pair = $null
    if ($mc -gt 0 -and $pc -gt 0) {
        $d = $Meta.lanes.$lane."$mc"
        if ($d -and $d.with -and $d.with.$pl) { $x = Get-Shrunk $d.with.$pl."$pc" ([double]$d.wr); if ($null -ne $x) { $pair = "$(Get-ChampName $mc) + $(Get-ChampName $pc): $(& $fmt $x)" } }
    }
    $rows = @(); $title = ''; $kind = ''
    if ($pc -gt 0 -and -not $Info.MyLocked) {
        # Yanındaki belli: senin rolündeki her şampiyonun onunla ikili sonucu
        foreach ($p in $Meta.lanes.$lane.PSObject.Properties) {
            $cid = [int]$p.Name; $d = $p.Value
            if ($Info.Unavailable -contains $cid -or [double]$d.pr -lt 1 -or -not $d.with -or -not $d.with.$pl) { continue }   # az oynananlar yanıltır
            $x = Get-Shrunk $d.with.$pl."$pc" ([double]$d.wr)
            if ($null -ne $x) { $rows += [pscustomobject]@{ Cid = $cid; D = [double]$x } }
        }
        $title = "$(Get-ChampName $pc) ile en iyi giden $myTr"; $kind = 'ben'
        if (-not $pLocked) { $title += ' (henüz kilitlemedi)' }
    } elseif ($pc -le 0 -and $mc -gt 0) {
        # Yanındaki henüz göstermedi: senin şampiyonunun en iyi eşleri
        $d = $Meta.lanes.$lane."$mc"
        if ($d -and $d.with -and $d.with.$pl) {
            $gone = @($Info.Bans) + @($Info.EnemyLanes.Keys) + @($Info.AllyLanes.Keys)
            foreach ($p in $d.with.$pl.PSObject.Properties) {
                $pd = $Meta.lanes.$pl.($p.Name)
                if ($gone -contains [int]$p.Name -or -not $pd -or [double]$pd.pr -lt 1) { continue }
                $x = Get-Shrunk $p.Value ([double]$d.wr)
                if ($null -ne $x) { $rows += [pscustomobject]@{ Cid = [int]$p.Name; D = [double]$x } }
            }
        }
        $title = "$(Get-ChampName $mc) ile en iyi giden $plTr"; $kind = 'es'
    }
    $top = @($rows | Where-Object { $_.D -gt 0 } | Sort-Object D -Descending | Select-Object -First 4)
    if (-not $top.Count -and -not $pair) { return $null }
    [ordered]@{ kind = $kind; title = $title; pair = $pair
                list = @($top | ForEach-Object { [ordered]@{ id = $_.Cid; champion = (Get-ChampName $_.Cid); delta = [Math]::Round($_.D, 1); text = (& $fmt $_.D) } }) }
}

function Get-BanStatus($S) {
    # 'yok' (ban aşaması yok), 'bekliyor' (senin banın henüz atılmadı), 'bitti'
    $mine = @(foreach ($grp in $S.actions) { foreach ($a in $grp) { if ($a.type -eq 'ban' -and $a.actorCellId -eq $S.localPlayerCellId) { $a } } })
    if (-not $mine.Count) {
        $any = @(foreach ($grp in $S.actions) { foreach ($a in $grp) { if ($a.type -eq 'ban') { $a } } })
        if ($any.Count) { return 'bitti' }
        if ($S.timer.phase -eq 'PLANNING') { return 'bekliyor' }
        return 'yok'
    }
    if (@($mine | Where-Object { -not $_.completed }).Count) { 'bekliyor' } else { 'bitti' }
}

# --- Seçim ekranı ------------------------------------------------------------------------------
function Get-SessionInfo([hashtable]$Cred, $S) {
    $me = $S.myTeam | Where-Object { $_.cellId -eq $S.localPlayerCellId } | Select-Object -First 1
    $myLane = if ($me.assignedPosition) { $LcuLane[[string]$me.assignedPosition] } else { '' }
    $allyLanes = @{}
    $allyUnknown = @()
    foreach ($a in $S.myTeam) {
        if ($a.cellId -eq $S.localPlayerCellId -or $a.championId -le 0) { continue }
        if ($a.assignedPosition) { $allyLanes[[int]$a.championId] = $LcuLane[[string]$a.assignedPosition] } else { $allyUnknown += [int]$a.championId }
    }
    if ($allyUnknown.Count) {
        $free = @($Lanes | Where-Object { $_ -ne $myLane -and -not ($allyLanes.Values -contains $_) })
        $r = Resolve-Lanes $allyUnknown $free; foreach ($k in $r.Keys) { $allyLanes[$k] = $r[$k] }
    }
    $enemyIds = @($S.theirTeam | Where-Object { $_.championId -gt 0 } | ForEach-Object { [int]$_.championId })
    $enemyLanes = @{}
    $enemyKnown = @{}
    foreach ($e in $S.theirTeam) { if ($e.championId -gt 0 -and $e.assignedPosition) { $enemyKnown[[int]$e.championId] = $LcuLane[[string]$e.assignedPosition] } }
    if ($enemyKnown.Count -eq $enemyIds.Count) { $enemyLanes = $enemyKnown }
    else { $enemyLanes = Resolve-Lanes $enemyIds $Lanes }

    $bans = @()
    foreach ($grp in $S.actions) { foreach ($a in $grp) { if ($a.type -eq 'ban' -and $a.completed -and $a.championId -gt 0) { $bans += [int]$a.championId } } }
    $myLocked = $false
    foreach ($grp in $S.actions) { foreach ($a in $grp) { if ($a.actorCellId -eq $S.localPlayerCellId -and $a.type -eq 'pick' -and $a.completed) { $myLocked = $true } } }
    @{
        Side = $(if ([int]$me.team -eq 2) { 'CHAOS' } else { 'ORDER' })   # 1 = mavi taraf, 2 = kırmızı taraf
        MyLane = $myLane; MyPick = [int]$me.championId; MyLocked = $myLocked
        AllyLanes = $allyLanes; EnemyLanes = $enemyLanes; Bans = $bans
        Unavailable = @(@($allyLanes.Keys) + $enemyIds + $bans)
    }
}

function Show-ChampSelect([hashtable]$Cred, [hashtable]$Info, [object[]]$Recs) {
    Write-Host ''
    $hdr = if ($Info.MyLane) { $LaneTr[$Info.MyLane] } else { 'rol yok' }
    $patch = if ($Meta) { $Meta.patch } else { '?' }
    Write-Log ("=== ŞAMPİYON SEÇİMİ  {0}  (yama {1}) ===" -f $hdr, $patch) 'Cyan'
    $fmt = { param($h) ($h.Keys | Sort-Object { $Lanes.IndexOf($h[$_]) } | ForEach-Object { '{0} ({1})' -f (Get-ChampName $_), $LaneTr[$h[$_]] }) -join ', ' }
    Write-Host ('  Takımın : ' + $(if ($Info.AllyLanes.Count) { & $fmt $Info.AllyLanes } else { '-' }))
    Write-Host ('  Rakip   : ' + $(if ($Info.EnemyLanes.Count) { & $fmt $Info.EnemyLanes } else { '-' }))
    if ($Info.Bans.Count) { Write-Host ('  Banlar  : ' + (($Info.Bans | ForEach-Object { Get-ChampName $_ }) -join ', ')) -ForegroundColor DarkGray }
    if (-not $Meta) { Write-Host '  Meta verisi yok: önce meta-guncelle.ps1 çalıştır.' -ForegroundColor Red; return }
    if (-not $Info.MyLane) { Write-Host '  (Bu modda rol yok, öneri yapılmıyor.)' -ForegroundColor DarkGray; return }
    if (-not $Recs.Count) { Write-Host '  Bu rol için veri yok.' -ForegroundColor DarkGray; return }

    Write-Host '  Öneriler (puan = istatistik + takım dengesi + senin ustalığın):' -ForegroundColor Yellow
    $hasSyn = [bool]($Recs | Where-Object { $_.Syn -ne 0 } | Select-Object -First 1)
    $i = 0
    foreach ($r in ($Recs | Select-Object -First 6)) {
        $i++
        $mine = if ($r.PG -gt 0) { '{0}k ust., son {1} maçta {2}G' -f [int]($r.Mastery / 1000), $r.PG, $r.PW } elseif ($r.Mastery -gt 0) { '{0}k ust.' -f [int]($r.Mastery / 1000) } else { 'hiç oynamamışsın' }
        $color = if ($i -eq 1) { 'Green' } else { 'Gray' }
        $syn = if ($hasSyn) { ' sinerji {0,4:N1}' -f $r.Syn } else { '' }
        Write-Host ("  {0}. {1,-13} puan {2,5:N1} | istatistik %{3:N1} | koridor {4,4:N1} rakipler {5,4:N1}{6} takım {7,4:N1} sen {8,4:N1}" -f $i, $r.Name, $r.Score, $r.EstWr, $r.Lane, $r.Vs, $syn, $r.Comp, $r.Me) -ForegroundColor $color
        $extra = @($mine); if ($r.Notes) { $extra += $r.Notes }; if ($r.CompNote) { $extra += $r.CompNote }
        Write-Host ('       ' + ($extra -join ' · ')) -ForegroundColor DarkGray
    }
}

function Save-State([hashtable]$Info, [object[]]$Recs, [string]$RuneText, [object[]]$BanRecs = @(), [string]$BanStatus = '', [int]$Queue = 0, [int[]]$Bench = @(), [int[]]$Pickable = @(), $Hover = $null, $Duo = $null) {
    $toNames = { param($h) $o = [ordered]@{}; foreach ($k in $h.Keys) { $o[(Get-ChampName $k)] = $h[$k] }; $o }
    $toIds = { param($h) $o = [ordered]@{}; foreach ($k in $h.Keys) { $o["$k"] = $h[$k] }; $o }   # JSON anahtarı metin olmalı
    $state = [ordered]@{
        time = (Get-Date).ToString('s'); patch = $(if ($Meta) { $Meta.patch } else { '' })
        myLane = $Info.MyLane; myPick = $(if ($Info.MyPick -gt 0) { Get-ChampName $Info.MyPick } else { '' }); locked = $Info.MyLocked
        allies = (& $toNames $Info.AllyLanes); enemies = (& $toNames $Info.EnemyLanes)
        bans = @($Info.Bans | ForEach-Object { Get-ChampName $_ })
        myPickId = $Info.MyPick; banIds = @($Info.Bans); allyIds = (& $toIds $Info.AllyLanes); enemyIds = (& $toIds $Info.EnemyLanes)
        recommendations = @($Recs | Select-Object -First 10 | ForEach-Object {
            [ordered]@{ id = $_.Cid; champion = $_.Name; score = [Math]::Round($_.Score, 2); estWr = [Math]::Round($_.EstWr, 1); base = [Math]::Round($_.Base, 2)
                        lane = [Math]::Round($_.Lane, 2); vsOthers = [Math]::Round($_.Vs, 2); synergy = [Math]::Round($_.Syn, 2); comp = [Math]::Round($_.Comp, 2)
                        me = [Math]::Round($_.Me, 2); mastery = $_.Mastery; recentGames = $_.PG; recentWins = $_.PW; notes = $_.Notes; compNote = $_.CompNote } })
        runes = $RuneText
        banStatus = $BanStatus
        queueId = $Queue; bench = @($Bench); pickable = @($Pickable)
        hover = $Hover; duo = $Duo
        banRecommendations = @($BanRecs | Select-Object -First 5 | ForEach-Object { [ordered]@{ id = $_.Cid; champion = $_.Name; lane = $_.Lane; value = [Math]::Round($_.Value, 3); why = $_.Why } })
    }
    try { $state | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $DataDir 'son-secim.json') -Encoding UTF8 } catch { }
}

# ARAM ailesi mi (Sonsuz Uçurum haritası: normal ARAM ve Şamata)?
function Test-Aram([hashtable]$Cred) {
    try { $g = Invoke-Lcu $Cred 'GET' '/lol-gameflow/v1/session'; return ([int]$g.map.id -eq 12 -or [string]$g.gameData.queue.gameMode -eq 'ARAM') } catch { return $false }
}

# --- Rün sayfası ---------------------------------------------------------------------------------
function Set-RunePage([hashtable]$Cred, [int]$Cid, [string]$Lane, [int[]]$Override = @(), [string]$Why = '') {
    if ($Override.Count -eq 9) {
        $perks = @($Override)   # Master+ en popüler sayfa, maça göre ayarlı (lol-items.ps1)
    } else {
        $d = $Meta.lanes.$Lane."$Cid"
        if (-not $d -or -not $d.runes) {
            foreach ($l in $Lanes) { $x = $Meta.lanes.$l."$Cid"; if ($x -and $x.runes) { $d = $x; $Lane = $l; break } }
        }
        if (-not $d -or -not $d.runes) { Write-Log "$(Get-ChampName $Cid) için rün verisi yok." 'DarkYellow'; return '' }
        $r = $d.runes
        $perks = @(@($r.pri) + @($r.sec) + @($r.mod) | ForEach-Object { [int]$_ })
    }
    if ($perks.Count -ne 9) { Write-Log "Rün verisi eksik ($($perks.Count)/9)." 'DarkYellow'; return '' }
    $primary = $PerkStyle[$perks[0]]; $sub = $PerkStyle[$perks[4]]
    if (-not $primary -or -not $sub) { Write-Log 'Rün stilleri bulunamadı.' 'DarkYellow'; return '' }
    $name = "Ascendo: $(Get-ChampName $Cid) $($LaneTr[$Lane])"
    $body = @{ name = $name; primaryStyleId = $primary; subStyleId = $sub; selectedPerkIds = $perks; current = $true }
    $text = '{0} ({1}) + {2}: {3}' -f $PerkName[$primary], $PerkName[$perks[0]], $PerkName[$sub], (($perks[1..5] | ForEach-Object { $PerkName[$_] }) -join ', ')
    if ($Why) { $text += " · $Why" }

    if ($DryRun) { Write-Log "[DryRun] Rün sayfası hazırlandı: $text" 'Magenta'; return $text }
    $pages = @(Invoke-Lcu $Cred 'GET' '/lol-perks/v1/pages')
    $mine = $pages | Where-Object { $_.isEditable -and ([string]$_.name) -match '^(Ascendo|Claude)' } | Select-Object -First 1
    if ($mine) {
        try { Invoke-Lcu $Cred 'DELETE' "/lol-perks/v1/pages/$($mine.id)" | Out-Null } catch { }
    } else {
        $inv = Invoke-Lcu $Cred 'GET' '/lol-perks/v1/inventory'
        if (-not $inv.canAddCustomPage) {
            Write-Log "Rün sayfası kurulamadı: boş sayfa yeri yok. Bir sayfanın adını 'Ascendo' ile başlat ya da birini sil." 'Red'
            return $text
        }
    }
    $new = Invoke-Lcu $Cred 'POST' '/lol-perks/v1/pages' $body
    if ($new -and $new.id) { try { Invoke-Lcu $Cred 'PUT' '/lol-perks/v1/currentpage' ([string]$new.id) | Out-Null } catch { } }
    Write-Log "Rün sayfası kuruldu: $name" 'Green'
    Write-Host "   $text"
    $text
}

# --- Eşya planı: ekrana yaz ve istemciye eşya seti olarak kaydet ------------------------------------
function Show-Plan($Plan) {
    Write-Log ("Eşya planı ({0}, {1} oyun): {2}" -f $(if ($Plan.tier -eq 'master_plus') { 'Master+' } elseif ($Plan.tier -eq 'aram') { 'ARAM' } else { 'Emerald+' }), $Plan.games, (Format-PlanShort $Plan)) 'Green'
    $i = 0
    foreach ($it in $Plan.items) { $i++; if ($it.why) { Write-Host "   $i. $($it.name): $($it.why)" } }
    if ($Plan.bootsWhy) { Write-Host "   Bot $($Plan.bootsName): $($Plan.bootsWhy)" }
    if ($Plan.early) { Write-Host "   $($Plan.early)" -ForegroundColor Yellow }
    if ($Plan.skill) { Write-Host "   Beceri önceliği: $(([string]$Plan.skill).ToCharArray() -join ' > ')" }
}

# İstemci setleri oyuna Config\Champions\<Ad>\Recommended\RIOT_ItemSet_N.json olarak aktarır ve sıra puanını kendisi düşük yazar.
# Başka uygulamaların her şampiyonda görünen "öncelikli" setleri (ör. Blitz, Config\Global) bu yüzden mağazada üste çıkar.
# Aktarılan dosyada yalnız bizim setin sıra puanını yükseltir. İstemci dosyayı 1-2 sn gecikmeli yazıp puanı geri çektiği için
# tek sefer yetmez: seçim ve oyun açılışı boyunca döngüden çağrılır. Dönen: set şu an listede önde mi.
function Set-ItemSetFirst([hashtable]$Cred, [string]$Title, [string]$LolDir = '') {
    if (-not $LolDir) { $LolDir = [string](Invoke-Lcu $Cred 'GET' '/data-store/v1/install-dir') }
    $done = $false
    foreach ($f in @(Get-ChildItem (Join-Path $LolDir 'Config\Champions') -Recurse -Filter 'RIOT_ItemSet_*.json' -File -ErrorAction SilentlyContinue)) {
        try {
            $t = [IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8)
            if (($t | ConvertFrom-Json).title -ne $Title) { continue }
            if ($t -notmatch '"priority":true,"sortrank":2000000000\b') {
                $n = ([regex]'"sortrank":\s*-?\d+').Replace($t, '"priority":true,"sortrank":2000000000', 1)
                if ($n -eq $t) { continue }
                [IO.File]::WriteAllText($f.FullName, $n, (New-Object Text.UTF8Encoding $false))
            }
            $done = $true
        } catch { }   # dosya o anda yazılıyor olabilir: bir sonraki turda
    }
    $done
}

function Set-ItemSet([hashtable]$Cred, [int]$Cid, $Plan) {
    # Oyun içi mağazada "Ascendo: <şampiyon>" seti. Senin diğer setlerine dokunmaz.
    $blk = { param([string]$Title, $Ids) [ordered]@{ type = $Title; items = @(@($Ids) | Where-Object { $_ } | ForEach-Object { [ordered]@{ id = [string]$_; count = 1 } }) } }
    $blocks = @()
    if (@($Plan.start).Count) { $blocks += & $blk $(if ($Plan.tier -eq 'aram') { 'Başlangıç (ARAM en popüler)' } else { 'Başlangıç (Master+ en popüler)' }) $Plan.start }
    if ($Plan.early) {
        $ah = @($Plan.items | Where-Object { (Get-ItemFlags $_.id) -contains 'antiheal' })[0]
        $comp = if ($ah) { @($ItemsDb."$($ah.id)".from | Where-Object { (Get-ItemFlags $_) -contains 'antiheal' })[0] } else { $null }
        if ($comp) { $blocks += & $blk 'ERKEN: ağır yara parçası' @($comp) }
    }
    $core = @($Plan.items | Select-Object -First 3)
    $blocks += & $blk ('Çekirdek: ' + (($core | ForEach-Object { $_.name }) -join ' > ')) @($core | ForEach-Object { $_.id })
    if ($Plan.boots) { $blocks += & $blk ("Bot: $($Plan.bootsName)" + $(if ($Plan.bootsWhy) { " ($($Plan.bootsWhy))" } else { '' })) @($Plan.boots) }
    $n = 3
    foreach ($it in @($Plan.items | Select-Object -Skip 3)) {
        $n++
        $blocks += & $blk ("$n. eşya" + $(if ($it.why) { ": $($it.why)" } else { '' })) @($it.id)
    }
    $title = "Ascendo: $(Get-ChampName $Cid)"
    if ($DryRun) { Write-Log "[DryRun] Eşya seti hazırlandı: $title ($($blocks.Count) blok)" 'Magenta'; return $true }
    $sid = (Invoke-Lcu $Cred 'GET' '/lol-summoner/v1/current-summoner').summonerId
    $cur = Invoke-Lcu $Cred 'GET' "/lol-item-sets/v1/item-sets/$sid/sets"
    $backup = Join-Path $DataDir 'esya-setleri-yedek.json'
    if (-not (Test-Path $backup)) { $cur | ConvertTo-Json -Depth 20 | Set-Content $backup -Encoding UTF8 }   # ilk yazımdan önce yedek
    $keep = @($cur.itemSets | Where-Object { ([string]$_.title) -notmatch '^(Ascendo|Claude)' })
    $new = [ordered]@{
        title = $title; type = 'custom'; map = 'any'; mode = 'any'; sortrank = 0; startedFrom = 'blank'
        associatedChampions = @($Cid); associatedMaps = @(); preferredItemSlots = @(); blocks = $blocks
        uid = [guid]::NewGuid().ToString()
    }
    $body = [ordered]@{ accountId = $cur.accountId; itemSets = @(@($new) + $keep); timestamp = [long]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) }
    Invoke-Lcu $Cred 'PUT' "/lol-item-sets/v1/item-sets/$sid/sets" $body | Out-Null
    $after = Invoke-Lcu $Cred 'GET' "/lol-item-sets/v1/item-sets/$sid/sets"
    $mine = @($after.itemSets | Where-Object { $_.title -eq $title })
    $others = @($after.itemSets | Where-Object { ([string]$_.title) -notmatch '^(Ascendo|Claude)' })
    if ($mine.Count -and $others.Count -eq $keep.Count) { $script:itemTitle = $title; Write-Log "Eşya seti kuruldu: $title" 'Green'; return $true }
    Write-Log "Eşya seti doğrulanamadı (benim: $($mine.Count), diğer: $($others.Count)/$($keep.Count))" 'Red'
    $false
}

# --- Orman rotası (ilk tur) ------------------------------------------------------------------------
# 26.x zamanları: buff/kurt/kuş 0:55, kurbağa/krug 1:07, yengeç 2:55, ejder 5:00, larvalar 8:00 (üst).
# Mantık: turu, öndeki koridorun ve ilk objektifin (5:00 ejder) tarafında bitir; diğer taraftan başla.
# Erken gank şampiyonu + önde koridor varsa 3 kamp + seviye 3 gank.
$EarlyGankers = @(60, 64, 59, 5, 421, 35, 56, 80, 254, 246, 91, 233, 234)          # Elise, Lee Sin, J4, Xin, Rek'Sai, Shaco, Nocturne, Pantheon, Vi, Qiyana, Talon, Briar, Viego
$Invaders     = @(64, 35, 76, 203, 421, 5, 60, 104, 121, 233, 59, 234, 91, 246, 80)  # erken istila/düello tehdidi
$CampTr = @{ blue = 'Mavi'; gromp = 'Kurbağa'; wolves = 'Kurtlar'; raptors = 'Kuşlar'; red = 'Kırmızı'; krugs = 'Krug'
             scuttleTop = 'Üst yengeç'; scuttleBot = 'Alt yengeç'; gankTop = 'Üst gank'; gankBot = 'Alt gank' }

function Get-LaneAdv([hashtable]$Info, [string]$Lane) {
    # Bizim koridorcunun rakibine karşı kazanma oranı farkı (az oyunlu eşleşmeler 0'a çekilir)
    $a = @($Info.AllyLanes.Keys | Where-Object { $Info.AllyLanes[$_] -eq $Lane })[0]
    $e = @($Info.EnemyLanes.Keys | Where-Object { $Info.EnemyLanes[$_] -eq $Lane })[0]
    if (-not $a -or -not $e) { return $null }
    Get-Shrunk $Meta.lanes.$Lane."$a".vs.$Lane."$e" 50
}

function Get-JungleRoute([hashtable]$Info) {
    $side = $Info.Side
    $top = Get-LaneAdv $Info 'top'; $mid = Get-LaneAdv $Info 'middle'
    $bb = @(@((Get-LaneAdv $Info 'bottom'), (Get-LaneAdv $Info 'support')) | Where-Object { $null -ne $_ })
    $bot = if ($bb.Count) { ($bb | Measure-Object -Average).Average } else { $null }
    $t = if ($null -ne $top) { [double]$top } else { 0.0 }
    $b = if ($null -ne $bot) { [double]$bot } else { 0.0 }
    $fmt = { param($v) $(if ($v -ge 0) { '+' } else { '' }) + $v.ToString('0.0', [Globalization.CultureInfo]'tr-TR') }

    # Hangi tarafta bitir: ejder (5:00) alt tarafta, bu yüzden alt öncelikli; üst açıkça öndeyse üst.
    if ($t - $b -gt 2) { $end = 'top'; $reason = "üst koridor önde ($(& $fmt $t)), 8:00 larvalar" }
    else {
        $end = 'bot'
        $reason = if ($b -ge 1) { "alt koridor önde ($(& $fmt $b)), 5:00 ejder" } else { '5:00 ejder için alt tarafta bitir' }
    }
    $endAdv = if ($end -eq 'top') { $t } else { $b }

    $seqA = 'blue', 'gromp', 'wolves', 'raptors', 'red', 'krugs'   # mavi takımda üstten başlar, altta biter
    $seqB = 'red', 'krugs', 'raptors', 'wolves', 'blue', 'gromp'
    $type = 'full'
    if ($EarlyGankers -contains $Info.MyPick -and $endAdv -ge 1.5) {
        $type = 'gank3'
        $three = @{ 'ORDER-bot' = @('blue', 'gromp', 'red'); 'ORDER-top' = @('red', 'krugs', 'blue')
                    'CHAOS-bot' = @('red', 'krugs', 'blue'); 'CHAOS-top' = @('blue', 'gromp', 'red') }
        $steps = @($three["$side-$end"]) + $(if ($end -eq 'top') { 'gankTop' } else { 'gankBot' })
        $reason = "seviye 3 gank: $reason"
    } else {
        $useA = ($side -eq 'ORDER' -and $end -eq 'bot') -or ($side -eq 'CHAOS' -and $end -eq 'top')
        $steps = @($(if ($useA) { $seqA } else { $seqB })) + $(if ($end -eq 'top') { 'scuttleTop' } else { 'scuttleBot' })
    }
    $gank = if ($end -eq 'top') { 'üst' } else { 'alt' }
    if ($null -ne $mid -and $mid -ge 2) { $gank += ' veya orta' }

    # Rakip ormancıya göre uyarı
    $warn = ''
    $ej = @($Info.EnemyLanes.Keys | Where-Object { $Info.EnemyLanes[$_] -eq 'jungle' })[0]
    if ($ej) {
        $mine = $Meta.lanes.jungle."$($Info.MyPick)"
        $d = if ($mine) { Get-Shrunk $mine.vs.jungle."$ej" ([double]$mine.wr) } else { $null }
        $en = Get-ChampName $ej
        if ($null -ne $d -and $d -ge 2) { $warn = "$en karşısında 1v1 öndesin ($(& $fmt $d)): 3:00 civarı onun kampını çalabilirsin." }
        elseif ($Invaders -contains $ej) { $warn = "$en erken istila edebilir: başlangıç kampına ward at, 1v1 kaçın." }
        elseif ($null -ne $d -and $d -le -2) { $warn = "$en 1v1'de güçlü ($(& $fmt $d)): onun gittiği tarafın tersinde çiftlik yap." }
    }
    [ordered]@{
        time = (Get-Date).ToString('s'); champion = Get-ChampName $Info.MyPick; side = $side; type = $type
        steps = @($steps); end = $end; gank = $gank; reason = $reason; warning = $warn
        text = (($steps | ForEach-Object { $CampTr[$_] }) -join ' → ')
    }
}

# --- Ana döngü -----------------------------------------------------------------------------------
if ($MyInvocation.InvocationName -eq '.') { return }   # test için dot-source edilince döngüyü başlatma

try { $Host.UI.RawUI.WindowTitle = 'Ascendo' } catch { }
$metaMsg = if ($Meta) { "yama $($Meta.patch), $($Meta.tier)" } else { 'YOK (meta-guncelle.ps1 çalıştır)' }
Write-Log "Ascendo başladı. Meta verisi: $metaMsg. Durdurmak için Ctrl+C." 'Cyan'

$cred = $null; $lastPhase = ''; $acceptedCount = 0
$csSig = ''; $csCore = ''; $banShown = ''; $runeFor = ''; $runeText = ''; $routeFor = ''; $itemFor = ''; $itemTitle = ''; $aramFor = ''; $isAram = $false

while ($true) {
    if ($ParentPid -and -not (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) { Write-Log 'Uygulama kapandı, asistan duruyor.'; break }
    if (-not $cred) {
        $cred = Get-LcuCredentials
        if (-not $cred) {
            if ($lastPhase -ne '__wait') { Write-Log 'League istemcisi bekleniyor...' 'DarkGray' }
            $lastPhase = '__wait'; Start-Sleep -Seconds 5; continue
        }
        Write-Log "İstemci bulundu (port $($cred.Port))." 'Green'
        $tablesAt = [datetime]::MinValue; $tablesWarned = $false; $profileOk = $false
    }

    try { $phase = [string](Invoke-Lcu $cred 'GET' '/lol-gameflow/v1/gameflow-phase') }
    catch { Write-Log 'İstemciye ulaşılamadı, yeniden bağlanılıyor...' 'DarkYellow'; $cred = $null; $lastPhase = ''; Start-Sleep -Seconds 3; continue }

    # Şampiyon ve rün isimleri: istemci yeni açılırken bu istekler hata verebilir. Tablolar dolana kadar 5 saniyede bir yeniden denenir.
    if ((-not $Champ.Count -or -not $PerkStyle.Count) -and ((Get-Date) - $tablesAt).TotalSeconds -ge 5) {
        $tablesAt = Get-Date
        try { Initialize-Champions $cred } catch { if (-not $tablesWarned) { Write-Log "Şampiyon listesi henüz okunamadı, yeniden denenecek: $($_.Exception.Message)" 'DarkYellow' } }
        try { Initialize-Perks $cred } catch { if (-not $tablesWarned) { Write-Log "Rün listesi henüz okunamadı, yeniden denenecek: $($_.Exception.Message)" 'DarkYellow' } }
        if ($Champ.Count -and $PerkStyle.Count) {
            if ($tablesWarned) { Write-Log 'Şampiyon ve rün listesi okundu.' 'Green' }
            $csSig = ''; $runeFor = ''; $aramFor = ''   # seçim ortasında geldiyse kart, rün ve ARAM kurulumu yeniden yapılır
        } else { $tablesWarned = $true }
    }
    if (-not $profileOk -and $Champ.Count) { $profileOk = $true; try { Update-Profile $cred } catch { Write-Log "Profil okunamadı: $($_.Exception.Message)" 'DarkYellow' } }

    if ($phase -ne $lastPhase) {
        $labels = @{ 'None' = 'Ana ekran'; 'Lobby' = 'Lobide'; 'Matchmaking' = 'Sırada (maç aranıyor)'; 'ReadyCheck' = 'Maç bulundu!'
                     'ChampSelect' = 'Şampiyon seçimi'; 'InProgress' = 'Oyunda'; 'EndOfGame' = 'Oyun bitti' }
        Write-Log ("Durum: " + $(if ($labels.ContainsKey($phase)) { $labels[$phase] } else { $phase }))
        if ($phase -eq 'ChampSelect') { $csSig = ''; $csCore = ''; $banShown = ''; $runeFor = ''; $runeText = ''; $routeFor = ''; $itemFor = ''; $itemTitle = ''; $aramFor = ''; $csQueue = 0; $isAram = Test-Aram $cred }
        if ($itemTitle -and $phase -eq 'InProgress') {
            $first = $false; try { $first = Set-ItemSetFirst $cred $itemTitle } catch { }
            if ($first) { Write-Log "Eşya seti mağaza listesinde ilk sırada: $itemTitle" 'Green' } else { Write-Log "Eşya seti öne alınamadı: mağazada '$itemTitle' setini seç" 'DarkYellow' }
        }
        if ($phase -eq 'EndOfGame')   { try { Update-Profile $cred } catch { } }
        $lastPhase = $phase
    }
    if ($itemTitle -and $phase -in 'ChampSelect', 'GameStart') { try { [void](Set-ItemSetFirst $cred $itemTitle) } catch { } }

    switch ($phase) {
        'ReadyCheck' {
            if (-not $NoAutoAccept -and (Get-Ayar 'autoAccept')) {
                try {
                    $rc = Invoke-Lcu $cred 'GET' '/lol-matchmaking/v1/ready-check'
                    if ($rc.state -eq 'InProgress' -and $rc.playerResponse -eq 'None') {
                        Invoke-Lcu $cred 'POST' '/lol-matchmaking/v1/ready-check/accept' | Out-Null
                        $acceptedCount++
                        Write-Log "MAÇ KABUL EDİLDİ ($acceptedCount. kez)" 'Green'
                        Beep 880, 1320
                    }
                } catch { Write-Log "Kabul denemesi başarısız: $($_.Exception.Message)" 'Red' }
            }
            Start-Sleep -Milliseconds 500
        }
        'ChampSelect' {
            try {
                $s = Invoke-Lcu $cred 'GET' '/lol-champ-select/v1/session'
                $info = Get-SessionInfo $cred $s
                # Mod (kuyruk) ve yedek şampiyonlar (ARAM Şamata): arayüz moda göre kart çizer
                if (-not $csQueue) { try { $csQueue = [int](Invoke-Lcu $cred 'GET' '/lol-gameflow/v1/session').gameData.queue.id } catch { } }
                $bench = @(); if ($s.benchEnabled) { $bench = @($s.benchChampions | ForEach-Object { [int]$_.championId }); $info.MyLocked = $true }
                $core = (@($info.AllyLanes.Keys | Sort-Object) + '|' + @($info.EnemyLanes.Keys | Sort-Object) + '|' + @($info.Bans | Sort-Object) + '|' + $info.MyLane + '|' + "$($info.MyPick)/$($info.MyLocked)" + "b$($bench -join '.')" + "q$csQueue") -join ','
                $banStatus = Get-BanStatus $s
                # Ban aşaması bitene kadar takım arkadaşlarının seçme/ban niyetleri de değişiklik sayılır (ban önerisi onlara göre)
                $intents = if ($banStatus -eq 'bekliyor') { @($s.myTeam | ForEach-Object { [int]$_.championPickIntent }) + @(foreach ($grp in $s.actions) { foreach ($a in $grp) { if ($a.type -eq 'ban' -and $a.isAllyAction) { "$($a.championId)$($a.completed)" } } }) } else { @() }
                $myIntent = @($s.myTeam | ForEach-Object { [int]$_.championPickIntent })   # benim ve yanımdakinin gösterdiği (ikili önerisi buna göre)
                $sig = $core + '#' + $banStatus + '#' + ($intents -join ',') + '#' + ($myIntent -join ',')
                if ($sig -ne $csSig) {
                    $coreChanged = $core -ne $csCore
                    $csSig = $sig; $csCore = $core
                    $pickable = @(); try { $pickable = @(Invoke-Lcu $cred 'GET' '/lol-champ-select/v1/pickable-champion-ids' | ForEach-Object { [int]$_ }) } catch { }
                    $recs = @()
                    if ($Meta -and $info.MyLane) { $recs = @(Get-Recommendations $cred $info.MyLane $info.AllyLanes $info.EnemyLanes $info.Unavailable $pickable) }
                    if (-not $info.MyLocked -and $coreChanged) { Show-ChampSelect $cred $info $recs; Beep 660 }
                    $banRecs = @()
                    if ($banStatus -ne 'yok') { try { $banRecs = @(Get-BanRecommendations $info $recs $s) } catch { Write-Log "Ban önerisi hesaplanamadı: $($_.Exception.Message)" 'DarkYellow' } }
                    if ($banStatus -eq 'bekliyor' -and $banRecs.Count) {
                        $bt = (@($banRecs | Select-Object -First 3 | ForEach-Object { "$($_.Name) ($($_.Why))" }) -join ' · ')
                        if ($bt -ne $banShown) { $banShown = $bt; Write-Log "BAN ÖNERİSİ: $bt" 'Magenta' }
                    }
                    # Kilitledikten sonra: rakiplere göre eşya planı (Master+ verisi), rün ve eşya seti
                    $plan = $null
                    if ($ItemsReady -and $info.MyLocked -and $info.MyPick -gt 0 -and $info.MyLane) {
                        try {
                            $plan = Get-ItemPlan $cred $info.MyPick $info.MyLane @($info.EnemyLanes.Keys | ForEach-Object { @{ Cid = [int]$_; W = 1.0 } })
                            if ($plan) {
                                $plan['champion'] = Get-ChampName $info.MyPick; $plan['lane'] = $info.MyLane; $plan['time'] = (Get-Date).ToString('s')
                                $plan | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $DataDir 'esya-plan.json') -Encoding UTF8
                            }
                        } catch { Write-Log "Eşya planı hesaplanamadı: $($_.Exception.Message)" 'DarkYellow' }
                    }
                    if (-not $NoRunes -and (Get-Ayar 'autoRunes') -and $Meta -and $info.MyLocked -and $info.MyPick -gt 0 -and $info.MyLane) {
                        $ov = if ($plan -and $plan.runes) { @($plan.runes) } else { @() }
                        $key = "$($info.MyPick)|$($info.MyLane)|$($ov -join ',')"
                        if ($key -ne $runeFor) {
                            $why = if ($plan) { [string]$plan.runeWhy } else { '' }
                            try { $runeText = Set-RunePage $cred $info.MyPick $info.MyLane $ov $why; if ($runeText) { $runeFor = $key } } catch { Write-Log "Rün sayfası kurulamadı: $($_.Exception.Message)" 'Red' }
                        }
                    }
                    if ($plan -and -not $NoItems -and (Get-Ayar 'itemSets')) {
                        $ikey = "$($info.MyPick)|$(@($plan.items | ForEach-Object { $_.id }) -join ',')|$($plan.boots)"
                        if ($ikey -ne $itemFor) {
                            Show-Plan $plan
                            try { if (Set-ItemSet $cred $info.MyPick $plan) { $itemFor = $ikey } else { $csSig = '' } } catch { Write-Log "Eşya seti yazılamadı: $($_.Exception.Message)" 'Red' }
                        }
                    }
                    # ARAM: koridor yok, rakip görünmez. Şampiyon belli olunca (zar atınca da) ARAM'ın en popüler rün ve eşyaları kurulur.
                    if ($isAram -and $ItemsDb -and $info.MyPick -gt 0 -and "$($info.MyPick)" -ne $aramFor) {
                        $aramFor = "$($info.MyPick)"
                        try {
                            $slug = ([string]$Champ[$info.MyPick].Alias).ToLower(); if ($slug -eq 'monkeyking') { $slug = 'wukong' }
                            $plan = $null
                            if (Get-AramBuild $info.MyPick $slug $DataDir) { $plan = Get-ItemPlan $cred $info.MyPick 'aram' @() }
                            if (-not $plan) { Write-Log "$(Get-ChampName $info.MyPick) için ARAM verisi yok." 'DarkYellow' }
                            else {
                                if (-not $NoRunes -and (Get-Ayar 'autoRunes') -and $plan.runes) { $runeText = Set-RunePage $cred $info.MyPick 'aram' @($plan.runes) '' }
                                if (-not $NoItems -and (Get-Ayar 'itemSets')) { Show-Plan $plan; [void](Set-ItemSet $cred $info.MyPick $plan) }
                            }
                        } catch { Write-Log "ARAM rün/eşya kurulamadı: $($_.Exception.Message)" 'Red' }
                    }
                    $duo = $null; try { $duo = Get-DuoInfo $info $s } catch { Write-Log "İkili önerisi hesaplanamadı: $($_.Exception.Message)" 'DarkYellow' }
                    $hover = $null; try { $hover = Get-HoverInfo $info $s } catch { Write-Log "Gösterilen şampiyon bilgisi hesaplanamadı: $($_.Exception.Message)" 'DarkYellow' }
                    Save-State $info $recs $runeText $banRecs $banStatus $csQueue $bench $(if ($csQueue -in 1700, 1710) { $pickable } else { @() }) $hover $duo
                    if ($Meta -and $info.MyLane -eq 'jungle' -and $info.MyPick -gt 0) {
                        try {
                            $route = Get-JungleRoute $info
                            $route | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $DataDir 'orman-rota.json') -Encoding UTF8
                            if ($info.MyLocked -and "$($info.MyPick)|$($route.text)" -ne $routeFor) {
                                $routeFor = "$($info.MyPick)|$($route.text)"
                                Write-Log "Orman rotası ($(if ($route.side -eq 'ORDER') { 'mavi' } else { 'kırmızı' }) taraf): $($route.text)" 'Green'
                                Write-Host "   Neden: $($route.reason). Gank: $($route.gank). $($route.warning)"
                            }
                        } catch { Write-Log "Orman rotası hesaplanamadı: $($_.Exception.Message)" 'DarkYellow' }
                    }
                }
            } catch { Write-Log "Seçim okunamadı: $($_.Exception.Message)" 'DarkYellow' }
            Start-Sleep -Seconds 1
        }
        'InProgress' { Start-Sleep -Seconds 10 }
        default      { Start-Sleep -Seconds 1 }
    }
}
