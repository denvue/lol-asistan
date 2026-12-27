# Maça göre eşya, bot ve rün motoru. lol-asistan.ps1 ve lol-overlay.ps1 dot-source eder.
#
# Temel: Master+ oyuncuların BU şampiyonda her eşya sırasında gerçekten aldığı eşyalar (data\builds.json).
# Üstüne: rakip takımın profili (fiziksel/büyü hasarı, iyileşme, kalkan, CC, patlama, tank)
# ve oyun içindeyse kimin beslendiği. Böylece sadece üst seviyede kullanılan eşyalar arasından,
# bu maça en uygun olanlar seçilir.
#   Kullanım: . .\lol-items.ps1; Initialize-ItemData $DataDir; Get-ItemPlan ...

$ItemsDb = $null; $BuildsDb = $null
. "$PSScriptRoot\build-parse.ps1"
function Initialize-ItemData([string]$Dir) {
    $f = Join-Path $Dir 'items.json'; $b = Join-Path $Dir 'builds.json'
    if (Test-Path $f) { $script:ItemsDb = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json }
    if (Test-Path $b) { $script:BuildsDb = ([IO.File]::ReadAllText($b, [Text.Encoding]::UTF8) | ConvertFrom-Json).builds }
    [bool]($script:ItemsDb -and $script:BuildsDb)
}
function Get-ItemName([int]$Id) { $x = $ItemsDb."$Id"; if ($x) { [string]$x.name } else { "#$Id" } }
function Get-ItemFlags([int]$Id) { $x = $ItemsDb."$Id"; if ($x) { @($x.flags) } else { @() } }
function Get-ItemGold([int]$Id) { $x = $ItemsDb."$Id"; if ($x) { [int]$x.gold } else { 0 } }

# --- Şampiyon özellikleri ----------------------------------------------------------------------------
# Elle seçilmiş listeler (üst seviye bilgi): iyileşme, kalkan, sert CC, patlama hasarı
$HealW   = @{ 266 = 1; 16 = 1; 350 = 1; 517 = 1; 8 = 1; 36 = 1; 19 = 1; 9 = 0.8; 233 = 1; 50 = 1; 420 = 1; 37 = 0.5; 267 = 0.5; 147 = 0.5
              888 = 0.5; 106 = 0.7; 48 = 0.7; 360 = 0.7; 114 = 0.7; 887 = 0.7; 234 = 0.7; 200 = 0.6; 75 = 0.7; 2 = 0.8; 57 = 0.5; 154 = 0.6
              902 = 0.7; 44 = 0.5; 141 = 0.6; 76 = 0.5; 39 = 0.5 }
$ShieldW = @{ 117 = 1; 40 = 1; 43 = 1; 875 = 0.8; 147 = 0.6; 888 = 0.7; 350 = 0.6; 99 = 0.6; 61 = 0.6; 427 = 0.8; 25 = 0.5; 98 = 0.6
              82 = 0.8; 526 = 0.5; 44 = 0.6; 902 = 1; 37 = 0.6; 92 = 0.5; 164 = 0.5; 497 = 0.6 }
$HardCC  = @(89, 111, 32, 113, 127, 90, 25, 526, 57, 154, 33, 72, 1, 22, 412, 53, 12, 254, 19, 4, 45, 518, 143, 99, 59, 78, 497, 31, 3,
             516, 85, 62, 14, 131, 80, 876, 54, 20, 44, 201, 888, 267, 34, 134, 9, 120, 555, 157, 777, 5, 60, 79, 432, 142, 103, 711, 50, 223)
$BurstMage = @(7, 134, 45, 1, 103, 142, 99, 711, 63, 518)

$ChampTraits = @{}
function Get-ChampTraits([hashtable]$Cred, [int]$Cid) {
    if ($ChampTraits.ContainsKey($Cid)) { return $ChampTraits[$Cid] }
    $t = @{ Dmg = ''; Tags = @(); Name = "#$Cid"; Alias = '' }
    try {
        $c = Invoke-Lcu $Cred 'GET' "/lol-game-data/assets/v1/champions/$Cid.json"
        $t.Dmg = [string]$c.tacticalInfo.damageType; $t.Tags = @($c.roles); $t.Name = [string]$c.name; $t.Alias = [string]$c.alias
    } catch { return $t }   # istemci hazır değilse saklama, sonraki sefer yeniden denenir
    $ChampTraits[$Cid] = $t
    $t
}

# Rakip takımın tehdit profili. $Enemies: @(@{ Cid; W }) — W oyunda beslenmişliğe göre ağırlık (seçimde 1).
function Get-EnemyProfile([hashtable]$Cred, [object[]]$Enemies) {
    $p = @{ Phys = 0.0; Magic = 0.0; Heal = 0.0; Shield = 0.0; CC = 0.0; Burst = 0.0; Tanks = 0.0; HealNames = @(); TankNames = @(); BurstNames = @(); CCNames = @() }
    foreach ($e in $Enemies) {
        $cid = [int]$e.Cid; if ($cid -le 0) { continue }
        $w = if ($e.W) { [double]$e.W } else { 1.0 }
        $t = Get-ChampTraits $Cred $cid
        switch ($t.Dmg) { 'kPhysical' { $p.Phys += $w } 'kMagic' { $p.Magic += $w } default { $p.Phys += 0.5 * $w; $p.Magic += 0.5 * $w } }
        if ($HealW.ContainsKey($cid)) { $p.Heal += $HealW[$cid] * $w; if ($HealW[$cid] -ge 0.6) { $p.HealNames += $t.Name } }
        if ($ShieldW.ContainsKey($cid)) { $p.Shield += $ShieldW[$cid] * $w }
        if ($HardCC -contains $cid) { $p.CC += $w; $p.CCNames += $t.Name }
        if ($t.Tags -contains 'assassin') { $p.Burst += $w; $p.BurstNames += $t.Name } elseif ($BurstMage -contains $cid) { $p.Burst += 0.7 * $w; $p.BurstNames += $t.Name }
        if ($t.Tags -contains 'tank') { $p.Tanks += $w; $p.TankNames += $t.Name } elseif ($t.Tags -contains 'fighter') { $p.Tanks += 0.35 * $w }
    }
    $tot = $p.Phys + $p.Magic
    $p.PhysShare = if ($tot -gt 0) { $p.Phys / $tot } else { 0.5 }
    $p
}

function Get-SitBonus([string[]]$Flags, [hashtable]$P, [hashtable]$Have) {
    # Bu eşyanın bu maçtaki ek değeri ve nedeni
    $b = 0.0; $why = @()
    $names = { param($l) (@($l | Select-Object -Unique | Select-Object -First 3)) -join ', ' }
    if ($Flags -contains 'antiheal') {
        if ($Have.antiheal) { $b -= 1.0 }
        elseif ($P.Heal -ge 1.2) { $b += 2.6; $why += "Ağır Yara: $(& $names $P.HealNames)" }
        elseif ($P.Heal -ge 0.6) { $b += 1.2; $why += "Ağır Yara: $(& $names $P.HealNames)" }
    }
    $ex = ($P.PhysShare - 0.5) * 2   # +1: hep fiziksel, -1: hep büyü
    if ($Flags -contains 'armor' -and -not ($Flags -contains 'mr')) {
        $k = if ($Have.armor -ge 2) { 0.6 } else { 1.8 }
        $b += $k * $ex; if ($ex -ge 0.3) { $why += "Zırh: rakibin %$([int]($P.PhysShare * 100))'i fiziksel" }
    }
    if ($Flags -contains 'mr' -and -not ($Flags -contains 'armor')) {
        $k = if ($Have.mr -ge 2) { 0.6 } else { 1.8 }
        $b -= $k * $ex; if ($ex -le -0.3) { $why += "Büyü direnci: rakibin %$([int]((1 - $P.PhysShare) * 100))'i büyü" }
    }
    if (($Flags -contains 'armorpen' -or $Flags -contains 'magicpen') -and $P.Tanks -ge 1.5) { $b += 0.5 * $P.Tanks; $why += "% delme: $(& $names $P.TankNames)" }
    if ($Flags -contains 'lethality') { if ($P.Tanks -ge 2) { $b -= 0.35 * $P.Tanks } elseif ($P.Tanks -le 0.8) { $b += 0.4; $why += 'Ölümcüllük: rakip kırılgan' } }
    if ($Flags -contains 'hpdmg' -and $P.Tanks -ge 1.5) { $b += 0.5 * $P.Tanks; $why += "% can hasarı: tanklar" }
    if ($Flags -contains 'tenacity' -and $P.CC -ge 2.5) { $b += 0.45 * $P.CC; $why += "Direnç: $(& $names $P.CCNames)" }
    if ($Flags -contains 'antiburst' -and $P.Burst -ge 1.4) { $b += 0.6 * $P.Burst; $why += "Patlama koruması: $(& $names $P.BurstNames)" }
    if ($Flags -contains 'cleanse' -and $P.CC -ge 3) { $b += 0.4; }
    if ($Flags -contains 'antishield' -and $P.Shield -ge 1.2) { $b += 0.9 * $P.Shield; $why += 'Kalkan kırıcı' }
    @{ B = $b; Why = ($why -join '; ') }
}

# ARAM build'i: şampiyon belli olunca tek sayfa indirilir, 3 gün saklanır (data\cache\aram).
# İndirilemezse eski kayıt kullanılır. Sonuç "<id>|aram" anahtarıyla build tablosuna eklenir.
$AramDb = @{}
function Get-AramBuild([int]$Cid, [string]$Slug, [string]$Dir) {
    if ($AramDb.ContainsKey($Cid)) { return $AramDb[$Cid] }
    $cdir = Join-Path $Dir 'cache\aram'
    $f = Join-Path $cdir "$Cid.json"
    $e = $null
    if ((Test-Path $f) -and ((Get-Date) - (Get-Item $f).LastWriteTime).TotalDays -lt 3) {
        try { $e = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { $e = $null }
    }
    if (-not $e -and $Slug) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8
            $wc.Headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
            $r = ConvertFrom-BuildPage ($wc.DownloadString("https://lolalytics.com/lol/$Slug/aram/build/"))
            $r['tier'] = 'aram'
            New-Item -ItemType Directory -Force $cdir | Out-Null
            $txt = $r | ConvertTo-Json -Depth 9 -Compress
            [IO.File]::WriteAllText($f, $txt, (New-Object Text.UTF8Encoding $false))
            $e = $txt | ConvertFrom-Json
        } catch {
            if (Test-Path $f) { try { $e = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { } }
            if (-not $e) { throw }
        }
    }
    if ($e) { $script:AramDb[$Cid] = $e }
    $e
}

function Get-BuildEntry([int]$Cid, [string]$Lane) {
    if ($Lane -eq 'aram') { return $AramDb[$Cid] }
    if (-not $BuildsDb) { return $null }
    $e = $BuildsDb."$Cid|$Lane"
    if (-not $e) { foreach ($l in 'top', 'jungle', 'middle', 'bottom', 'support') { $e = $BuildsDb."$Cid|$l"; if ($e) { break } } }
    $e
}

# 18 seviyelik beceri sırası (Q/W/E/R harfleri): Master+ en çok oynanan sıra, eksik kalan seviyeler önceliğe göre
function Get-SkillOrder([int]$Cid, [string]$Lane) {
    $bd = Get-BuildEntry $Cid $Lane
    if (-not $bd) { return '' }
    $set0 = @($bd.sets)[0]
    $prio = if ($set0 -and $set0.skillPrio) { [string]$set0.skillPrio } elseif ($bd.skill) { [string]@($bd.skill)[0].prio } else { 'QWE' }
    $map = @{ '1' = 'Q'; '2' = 'W'; '3' = 'E'; '4' = 'R' }
    $seq = New-Object Collections.Generic.List[string]
    if ($set0 -and $set0.skillOrder) { foreach ($ch in ([string]$set0.skillOrder).ToCharArray()) { if ($map.ContainsKey([string]$ch)) { $seq.Add($map[[string]$ch]) } } }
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

# Ana fonksiyon: eşya sırası, bot, başlangıç, beceri, büyüler ve maça göre rün
function Get-ItemPlan([hashtable]$Cred, [int]$Cid, [string]$Lane, [object[]]$Enemies, [int[]]$Owned = @()) {
    $bd = Get-BuildEntry $Cid $Lane
    if (-not $bd) { return $null }
    $P = Get-EnemyProfile $Cred $Enemies
    $have = @{ antiheal = $false; armor = 0; mr = 0 }
    $chosen = @(); $plan = @()
    $slotW = @{ item1 = 0.35; item2 = 0.6; item3 = 0.8; item4 = 1.0; item5 = 1.0 }
    $ownedFull = @($Owned | Where-Object { (Get-ItemGold $_) -ge 2200 -and -not ((Get-ItemFlags $_) -contains 'boots') })
    foreach ($o in $ownedFull) { $fl = Get-ItemFlags $o; if ($fl -contains 'antiheal') { $have.antiheal = $true }; if ($fl -contains 'armor') { $have.armor++ }; if ($fl -contains 'mr') { $have.mr++ } }
    foreach ($slot in 'item1', 'item2', 'item3', 'item4', 'item5') {
        # Az oynananlarda sıra boş olabilir; eski veri dosyasında boş liste {} diye kayıtlı (id'siz tek satır gibi okunur)
        $rows = @($bd.items.$slot | Where-Object { $_.id -and -not ($chosen -contains [int]$_.id) -and -not ((Get-ItemFlags $_.id) -contains 'boots') -and $_.id -lt 9000 })
        if (-not $rows.Count) { continue }
        $avg = ($rows | Measure-Object -Property wr -Average).Average
        $best = $null; $bestS = [double]::NegativeInfinity; $bestWhy = ''
        foreach ($r in $rows) {
            $id = [int]$r.id
            # Master+ uzlaşısı (seçilme %) + kazanma farkı; maça özel durum bunu geçebilsin diye logaritmik
            $base = 1.0 * [Math]::Log(1 + [double]$r.pr) + 0.1 * ([double]$r.wr - $avg) * [double]$r.n / ([double]$r.n + 300)
            $sit = Get-SitBonus (Get-ItemFlags $id) $P $have
            # Artılar çekirdekte yumuşatılır; eksiler (ör. büyücülere karşı zırh) her sırada tam uygulanır
            $s = $base + $(if ($sit.B -gt 0) { $sit.B * $slotW[$slot] } else { $sit.B })
            if ($ownedFull -contains $id) { $s += 100 }   # zaten aldıysan o sıraya yerleşsin
            if ($s -gt $bestS) { $bestS = $s; $best = $id; $bestWhy = $sit.Why }
        }
        $chosen += $best
        $fl = Get-ItemFlags $best
        if ($fl -contains 'antiheal') { $have.antiheal = $true }; if ($fl -contains 'armor') { $have.armor++ }; if ($fl -contains 'mr') { $have.mr++ }
        $plan += [ordered]@{ id = $best; name = Get-ItemName $best; why = $bestWhy; gold = Get-ItemGold $best }
    }
    # Bot
    $boot = $null; $bootWhy = ''
    $bRows = @($bd.boots | Where-Object { [double]$_.pr -ge 2 -and [int]$_.id -ne 1001 -and [int]$_.id -lt 9000 })
    $bestS = [double]::NegativeInfinity
    foreach ($r in $bRows) {
        $id = [int]$r.id; $fl = Get-ItemFlags $id
        $s = 1.0 * [Math]::Log(1 + [double]$r.pr); $why = ''
        $ex = ($P.PhysShare - 0.5) * 2
        if ($fl -contains 'armor') { $s += 1.6 * $ex; if ($ex -gt 0.2) { $why = "rakibin %$([int]($P.PhysShare * 100))'i fiziksel" } }
        if ($fl -contains 'mr') { $s -= 1.6 * $ex; $s += 0.3 * $P.CC; if ($ex -lt -0.2 -or $P.CC -ge 3) { $why = "büyü hasarı/CC ($(@($P.CCNames | Select-Object -First 2) -join ', '))" } }
        if ($Owned -contains $id) { $s += 100 }
        if ($s -gt $bestS) { $bestS = $s; $boot = $id; $bootWhy = $why }
    }
    # Başlangıç, beceri, büyüler
    $start = @(); if ($bd.start) { $start = @($bd.start[0].ids) }
    $set0 = @($bd.sets)[0]
    $skill = if ($set0 -and $set0.skillPrio) { [string]$set0.skillPrio } elseif ($bd.skill) { [string]@($bd.skill)[0].prio } else { '' }
    # Erken iyileşme kesici parça (çok iyileşme varsa)
    $early = ''
    if ($P.Heal -ge 1.2) {
        $ah = $plan | Where-Object { (Get-ItemFlags $_.id) -contains 'antiheal' } | Select-Object -First 1
        if ($ah) {
            $comp = @($ItemsDb."$($ah.id)".from | Where-Object { (Get-ItemFlags $_) -contains 'antiheal' }) | Select-Object -First 1
            if ($comp) { $early = "Erken $(Get-ItemName $comp) al: $(@($P.HealNames | Select-Object -First 3) -join ', ') çok iyileşiyor." }
        }
    }
    # Rün: Master+ en popüler sayfa, CC çoksa direnç parçası
    $runes = $null; $runeWhy = ''
    if ($set0 -and $set0.runes -and @($set0.runes.pri).Count -eq 4) {
        $perks = @(@($set0.runes.pri) + @($set0.runes.sec) + @($set0.runes.mod) | ForEach-Object { [int]$_ })
        if ($perks.Count -eq 9) {
            if ($P.CC -ge 3 -and $perks[8] -ne 5013) { $perks[8] = 5013; $runeWhy = "direnç parçası: $(@($P.CCNames | Select-Object -First 3) -join ', ')" }
            $runes = $perks
        }
    }
    [ordered]@{
        tier = [string]$bd.tier; games = $bd.n
        start = $start; startNames = @($start | ForEach-Object { Get-ItemName $_ })
        boots = $boot; bootsName = $(if ($boot) { Get-ItemName $boot } else { '' }); bootsWhy = $bootWhy
        items = $plan; skill = $skill; skillOrder = (Get-SkillOrder $Cid $Lane)
        spells = $(if ($bd.spells) { @(@($bd.spells)[0].ids) } else { @() })
        runes = $runes; runeWhy = $runeWhy; early = $early
        profile = [ordered]@{ physShare = [Math]::Round($P.PhysShare, 2); heal = [Math]::Round($P.Heal, 1); cc = [Math]::Round($P.CC, 1); burst = [Math]::Round($P.Burst, 1); tanks = [Math]::Round($P.Tanks, 1); shield = [Math]::Round($P.Shield, 1) }
    }
}

function Format-PlanShort($Plan) {
    # Kart ve harita için kısa metin
    if (-not $Plan) { return '' }
    $i = 0
    $items = ($Plan.items | ForEach-Object { $i++; "$i $($_.name)" }) -join ' → '
    $b = if ($Plan.bootsName) { "Bot: $($Plan.bootsName) · " } else { '' }
    "$b$items"
}

function Get-BuyList([int]$Target, [int[]]$Owned, [double]$Gold) {
    # Hedef eşyaya giden yol: elindeki parçaları düşer, altınının yettiği en büyük parçaları seçer.
    # Dönen: remaining (hedefi tamamlamak için gereken), canFinish, buys = @(@{id; cost}) şimdi alınacaklar
    $pool = New-Object 'System.Collections.Generic.List[int]'
    foreach ($o in $Owned) { if ($o -gt 0) { $pool.Add($o) } }
    $build = {
        param([int]$id)
        if ($pool.Remove($id)) { return @{ id = $id; owned = $true; kids = @() } }
        $kids = @()
        foreach ($c in @($ItemsDb."$id".from)) { if ($c) { $kids += (& $build ([int]$c)) } }
        @{ id = $id; owned = $false; kids = $kids }
    }
    $val = { param($n) if ($n.owned) { [double](Get-ItemGold $n.id) } else { $s = 0.0; foreach ($k in $n.kids) { $s += (& $val $k) }; $s } }
    $cost = { param($n) if ($n.owned) { 0.0 } else { [double](Get-ItemGold $n.id) - (& $val $n) } }
    $root = & $build $Target
    # Ağaçtaki tüm eksik parçalar; her seferinde altının yettiği en pahalısını al (oyuncuların yaptığı gibi)
    $all = New-Object System.Collections.ArrayList
    $flat = { param($n, $par) if ($n.owned) { return }; $n.parent = $par; $n.cost = & $cost $n; $n.done = $false; [void]$all.Add($n); foreach ($k in $n.kids) { & $flat $k $n } }
    & $flat $root $null
    $mark = { param($n) $n.done = $true; foreach ($k in $n.kids) { if (-not $k.owned) { & $mark $k } } }
    $g = $Gold; $buys = @()
    while ($true) {
        $pick = $all | Where-Object { -not $_.done -and $_.cost -le $g } | Sort-Object { $_.cost } -Descending | Select-Object -First 1
        if (-not $pick) { break }
        $buys += @{ id = $pick.id; cost = [int]$pick.cost }; $g -= $pick.cost
        & $mark $pick
        $a = $pick.parent; while ($a) { $a.done = $true; $a = $a.parent }   # üst eşya bu seferlik tamamlanamaz
    }
    $state = @{ Buys = $buys }
    $rem = & $cost $root
    @{ remaining = [int]$rem; canFinish = ($rem -le $Gold -and -not $root.owned); buys = @($state.Buys); have = $root.owned }
}
