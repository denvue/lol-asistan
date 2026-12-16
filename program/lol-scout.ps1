param(
    [string]$DataDir = (Join-Path $PSScriptRoot 'data'),
    [long]$TestGameId = 0      # Deneme: eski bir maçın oyuncularıyla çalıştır
)
# Yükleme ekranı oyuncu analizi (Porofessor tarzı). İsimler yükleme ekranında zaten görünür;
# seçim ekranında isim çözülmez. Sadece istemcinin kendi API'sini (127.0.0.1) kullanır.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lcu-common.ps1')
$out = Join-Path $DataDir 'oyuncu-analiz.json'
function Write-ScoutLog([string]$m) { Write-Host "[$(Get-Date -Format HH:mm:ss)] $m" }

$cred = Get-LcuCredentials
if (-not $cred) { Write-ScoutLog 'İstemci yok.'; exit 1 }
$meP = [string](Invoke-Lcu $cred 'GET' '/lol-summoner/v1/current-summoner').puuid
$Champ = @{}
foreach ($c in (Invoke-Lcu $cred 'GET' '/lol-game-data/assets/v1/champion-summary.json')) { if ($c.id -gt 0) { $Champ[[int]$c.id] = [string]$c.name } }

# --- Oyuncular -------------------------------------------------------------------------------------
$players = @()
if ($TestGameId) {
    $g = Invoke-Lcu $cred 'GET' "/lol-match-history/v1/games/$TestGameId"
    $gameId = $TestGameId; $queueId = [int]$g.queueId
    foreach ($p in $g.participants) {
        $id = ($g.participantIdentities | Where-Object { $_.participantId -eq $p.participantId }).player
        $players += [pscustomobject]@{ Puuid = [string]$id.puuid; Name = "$($id.gameName)#$($id.tagLine)"; Cid = [int]$p.championId; Team = [int]$p.teamId; Pos = '' }
    }
} else {
    $s = Invoke-Lcu $cred 'GET' '/lol-gameflow/v1/session'
    $gameId = $s.gameData.gameId; $queueId = [int]$s.gameData.queue.id
    $s.gameData | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $DataDir 'scout-debug.json') -Encoding UTF8
    $sel = @{}
    foreach ($x in @($s.gameData.playerChampionSelections)) { if ($x.puuid) { $sel[[string]$x.puuid] = [int]$x.championId } }
    foreach ($t in @(@{ N = 100; L = $s.gameData.teamOne }, @{ N = 200; L = $s.gameData.teamTwo })) {
        foreach ($p in @($t.L)) {
            if (-not $p.puuid) { continue }
            $cid = if ($p.championId) { [int]$p.championId } elseif ($sel.ContainsKey([string]$p.puuid)) { $sel[[string]$p.puuid] } else { 0 }
            $nm = if ($p.gameName) { "$($p.gameName)#$($p.tagLine)" } elseif ($p.summonerName) { [string]$p.summonerName } else { '' }
            $players += [pscustomobject]@{ Puuid = [string]$p.puuid; Name = $nm; Cid = $cid; Team = $t.N; Pos = ([string]$p.selectedPosition).ToLower() }
        }
    }
}
if (-not $players.Count) { Write-ScoutLog 'Oyuncu listesi boş.'; exit 1 }
$myTeam = @($players | Where-Object { $_.Puuid -eq $meP })[0].Team
if (-not $myTeam) { $myTeam = 100 }
Write-ScoutLog "Maç $gameId (kuyruk $queueId): $($players.Count) oyuncu analiz ediliyor…"

# --- Veri çekme. İstemci maç geçmişi isteklerini sırayla işliyor (oyuncu başı ~5 sn), o yüzden:
#     1) herkesin rank + ustalığı (hızlı) -> hemen yaz; 2) maç geçmişleri rakipten başlayarak, her oyuncudan sonra yaz.
function Get-LcuJson([string]$Path, [int]$TimeoutMs = 15000) {
    $req = [Net.HttpWebRequest]::Create("https://127.0.0.1:$($cred.Port)$Path")
    $req.Headers['Authorization'] = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("riot:$($cred.Token)"))
    $req.Accept = 'application/json'; $req.Timeout = $TimeoutMs; $req.ReadWriteTimeout = $TimeoutMs
    $resp = $req.GetResponse()
    try { $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8); $sr.ReadToEnd() | ConvertFrom-Json } finally { $resp.Close() }
}
$raw = @{}
foreach ($p in $players) {
    $d = @{ Ranked = $null; Mastery = $null; Games = @(); Hist = $false }
    try { $d.Ranked = Get-LcuJson "/lol-ranked/v1/ranked-stats/$($p.Puuid)" 5000 } catch { }
    try {
        $ms = Get-LcuJson "/lol-champion-mastery/v1/$($p.Puuid)/champion-mastery" 5000
        foreach ($x in $ms) { if ([int]$x.championId -eq $p.Cid) { $d.Mastery = $x; break } }
    } catch { }
    $raw[$p.Puuid] = $d
}

# --- Analiz ---------------------------------------------------------------------------------------
$SR = @(400, 420, 430, 440, 490)
$TierIx = @{ IRON = 0; BRONZE = 1; SILVER = 2; GOLD = 3; PLATINUM = 4; EMERALD = 5; DIAMOND = 6; MASTER = 7; GRANDMASTER = 8; CHALLENGER = 9 }
$TierTr = @{ IRON = 'Demir'; BRONZE = 'Bronz'; SILVER = 'Gümüş'; GOLD = 'Altın'; PLATINUM = 'Platin'; EMERALD = 'Zümrüt'; DIAMOND = 'Elmas'; MASTER = 'Ustalık'; GRANDMASTER = 'Büyük Ustalık'; CHALLENGER = 'Challenger' }
$DivIx = @{ IV = 0; III = 1; II = 2; I = 3 }
$RolTr = @{ top = 'Üst'; jungle = 'Orman'; middle = 'Orta'; bottom = 'Alt'; support = 'Destek' }
function Get-Role($part) {
    $l = [string]$part.timeline.lane; $r = [string]$part.timeline.role
    if ($l -eq 'TOP') { return 'top' }
    if ($l -eq 'JUNGLE') { return 'jungle' }
    if ($l -eq 'MIDDLE' -or $l -eq 'MID') { return 'middle' }
    if ($l -eq 'BOTTOM') { if ($r -match 'SUPPORT') { return 'support' } else { return 'bottom' } }
    ''
}

function New-Row($p) {
    $d = $raw[$p.Puuid]; $hist = [bool]($d -and $d.Hist)
    $row = [ordered]@{
        team = $p.Team; me = ($p.Puuid -eq $meP); name = $p.Name; cid = $p.Cid; champ = $Champ[[int]$p.Cid]; pos = $p.Pos
        rank = 'Derecesiz'; rankScore = -1; rankGames = 0
        mastery = 0; champGames = 0; champWr = $null; champKda = $null
        recentN = 0; recentWr = $null; streak = 0; mainRole = ''; tags = @(); premade = ''; gameIds = @(); hist = $hist
    }
    if ($d) {
        foreach ($qn in 'RANKED_SOLO_5x5', 'RANKED_FLEX_SR') {
            $q = $d.Ranked.queueMap.$qn
            if ($q -and $q.tier -and $q.tier -ne 'NONE') {
                $div = if ($TierIx[[string]$q.tier] -ge 7) { '' } else { " $($q.division)" }
                $row.rank = "$($TierTr[[string]$q.tier])$div $($q.leaguePoints) LP" + $(if ($qn -eq 'RANKED_FLEX_SR') { ' (esnek)' } else { '' })
                $row.rankScore = $TierIx[[string]$q.tier] * 4 + $(if ($DivIx.ContainsKey([string]$q.division)) { $DivIx[[string]$q.division] } else { 3 })
                $row.rankGames = [int]$q.wins + [int]$q.losses   # başkalarının mağlubiyeti istemcide 0 görünüyor: oran hesaplanmıyor
                break
            }
        }
        if ($d.Mastery) { $row.mastery = [int]$d.Mastery.championPoints }
        $all = @($d.Games | Sort-Object { [long]$_.gameCreation } -Descending)
        $row.gameIds = @($all | ForEach-Object { "$($_.gameId):$($_.participants[0].teamId)" })
        $sr = @($all | Where-Object { $SR -contains [int]$_.queueId })
        $row.recentN = $sr.Count
        if ($sr.Count) {
            $w = @($sr | Where-Object { $_.participants[0].stats.win }).Count
            $row.recentWr = [Math]::Round(100.0 * $w / $sr.Count)
            $first = [bool]$sr[0].participants[0].stats.win; $k = 0
            foreach ($x in $sr) { if ([bool]$x.participants[0].stats.win -eq $first) { $k++ } else { break } }
            $row.streak = if ($first) { $k } else { -$k }
            $roles = @($sr | ForEach-Object { Get-Role $_.participants[0] } | Where-Object { $_ } | Group-Object | Sort-Object Count -Descending)
            if ($roles.Count -and $roles[0].Count -ge 3) { $row.mainRole = $roles[0].Name }
            $cg = @($sr | Where-Object { [int]$_.participants[0].championId -eq $p.Cid })
            $row.champGames = $cg.Count
            if ($cg.Count) {
                $row.champWr = [Math]::Round(100.0 * @($cg | Where-Object { $_.participants[0].stats.win }).Count / $cg.Count)
                $k = ($cg | ForEach-Object { [int]$_.participants[0].stats.kills } | Measure-Object -Sum).Sum
                $dd = ($cg | ForEach-Object { [int]$_.participants[0].stats.deaths } | Measure-Object -Sum).Sum
                $a = ($cg | ForEach-Object { [int]$_.participants[0].stats.assists } | Measure-Object -Sum).Sum
                $row.champKda = [Math]::Round(($k + $a) / [Math]::Max(1, $dd), 1)
            }
        }
    }
    $t = @()
    if ($row.mastery -ge 400000 -or ($row.recentN -ge 8 -and $row.champGames / $row.recentN -ge 0.5)) { $t += 'OTP' }
    elseif ($row.mastery -ge 100000) { $t += 'Deneyimli' }
    if ($p.Cid -and $row.mastery -lt 8000 -and (-not $hist -or $row.champGames -le 1)) { $t += 'Şampiyonda yeni' }
    if ($row.streak -ge 3) { $t += "$($row.streak) galibiyet serisi" }
    if ($row.streak -le -3) { $t += "$(-$row.streak) mağlubiyet serisi" }
    if ($row.recentN -ge 10 -and $row.recentWr -ge 65) { $t += "Son maçlar %$($row.recentWr)" }
    if ($row.pos -and $row.mainRole -and $row.pos -ne $row.mainRole -and $RolTr[$row.pos]) { $t += "Rolü dışında (ana: $($RolTr[$row.mainRole]))" }
    $row.tags = $t
    $row
}

function Write-Result {
    $rows = @(foreach ($p in $players) { New-Row $p })
    # Hazır grup: aynı takımda son maçlarda birlikte oynamış oyuncular
    $grp = 0
    foreach ($team in 100, 200) {
        $tr = @($rows | Where-Object { $_.team -eq $team })
        for ($i = 0; $i -lt $tr.Count; $i++) {
            for ($j = $i + 1; $j -lt $tr.Count; $j++) {
                $shared = @($tr[$i].gameIds | Where-Object { $tr[$j].gameIds -contains $_ }).Count
                if ($shared -ge 2) {
                    if (-not $tr[$i].premade -and -not $tr[$j].premade) { $grp++; $tr[$i].premade = "Grup $grp"; $tr[$j].premade = "Grup $grp" }
                    elseif ($tr[$i].premade) { $tr[$j].premade = $tr[$i].premade } else { $tr[$i].premade = $tr[$j].premade }
                }
            }
        }
    }
    $enemy = @($rows | Where-Object { $_.team -ne $myTeam })
    $threat = { param($r) $r.rankScore + [Math]::Min(8, $r.mastery / 60000) + [Math]::Max(0, $r.streak) + $(if ($r.champWr -ne $null -and $r.champGames -ge 5) { ($r.champWr - 50) / 5 } else { 0 }) }
    $weak = { param($r) $(if ($r.tags -contains 'Şampiyonda yeni') { 6 } else { 0 }) + [Math]::Max(0, -$r.streak) * 1.5 + $(if (@($r.tags | Where-Object { $_ -like 'Rolü dışında*' }).Count) { 5 } else { 0 }) - $r.rankScore / 4 }
    $why = { param($r) (@($r.rank) + @($r.tags) + @(if ($r.streak -eq -2) { 'son 2 maç kayıp' })) -join ', ' }
    $notes = @()
    if ($enemy.Count) {
        $top = $enemy | Sort-Object { & $threat $_ } -Descending | Select-Object -First 1
        $low = $enemy | Sort-Object { & $weak $_ } -Descending | Select-Object -First 1
        $notes += "En tehlikeli rakip: $($top.champ) — $(& $why $top)"
        $sig = $(if ($low.tags -contains 'Şampiyonda yeni') { 1 } else { 0 }) + $(if ($low.streak -le -2) { 1 } else { 0 }) + @($low.tags | Where-Object { $_ -like 'Rolü dışında*' }).Count
        if ($low.cid -ne $top.cid -and $sig -gt 0) { $notes += "Zayıf halka: $($low.champ) — $(& $why $low)" }
        foreach ($x in @($enemy | Where-Object { $_.premade } | Group-Object premade)) { $notes += $(if ($queueId -eq 420) { "Rakipte birlikte oynayan arkadaşlar (en fazla ikili olabilir): " } else { "Rakipte hazır grup: " }) + (@($x.Group | ForEach-Object { $_.champ }) -join ' + ') }
    }
    foreach ($r in $rows) { $r.Remove('gameIds') }
    $res = [ordered]@{
        time = (Get-Date).ToString('s'); gameId = $gameId; queue = $queueId; myTeam = $myTeam
        histDone = @($rows | Where-Object { $_.hist }).Count; total = $rows.Count; players = $rows; notes = $notes
    }
    $tmp = "$out.tmp"
    $res | ConvertTo-Json -Depth 6 | Set-Content $tmp -Encoding UTF8
    Move-Item $tmp $out -Force
    $script:rows = $rows; $script:notes = $notes
}

Write-Result
Write-ScoutLog 'Rank ve ustalık yazıldı. Maç geçmişleri çekiliyor (rakipten başlayarak)…'
foreach ($p in @($players | Sort-Object { if ($_.Team -ne $myTeam) { 0 } elseif ($_.Puuid -eq $meP) { 2 } else { 1 } })) {
    try { $h = Get-LcuJson "/lol-match-history/v1/products/lol/$($p.Puuid)/matches?begIndex=0&endIndex=19" 15000; $raw[$p.Puuid].Games = @($h.games.games) } catch { }
    $raw[$p.Puuid].Hist = $true
    Write-Result
}

foreach ($r in $rows) {
    $info = @("şampiyonda $($r.champGames) maç" + $(if ($r.champWr -ne $null) { " %$($r.champWr)" } else { '' }), "ustalık $([int]($r.mastery / 1000))k") + @($r.tags) + @($r.premade) | Where-Object { $_ }
    Write-Host ("{0}{1,-12} {2,-22} {3}" -f $(if ($r.team -eq $myTeam) { '  ' } else { '! ' }), $r.champ, $r.rank, ($info -join ' · '))
}
$notes | ForEach-Object { Write-ScoutLog $_ }
Write-ScoutLog "Analiz yazıldı: $out"
