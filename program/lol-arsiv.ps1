param(
    [string]$DataDir = (Join-Path $PSScriptRoot 'data'),
    [switch]$Yeniden      # index'i ham kayitlardan bastan hesapla (olcu degisince)
)
# Mac arsivi: istemcinin verdigi son maclari (ozet + dakika dakika cizelge) diske yazar ve
# her mac icin olculeri hesaplar. Istemci sadece son 20 maci verdigi icin arsiv zamanla birikir.
# Sadece istemcinin kendi API'sini (127.0.0.1) kullanir. Hicbir sey disari gonderilmez.
#   data\arsiv\maclar\<gameId>.json  ham kayit { game, timeline }
#   data\arsiv\index.json            mac basina olculer (dashboard bunu okur)
#   data\arsiv\lp.json               derece / LP gecmisi (her degisimde bir satir)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lcu-common.ps1')
$Root = Join-Path $DataDir 'arsiv'
$RawDir = Join-Path $Root 'maclar'
New-Item -ItemType Directory -Force $RawDir | Out-Null
$IndexFile = Join-Path $Root 'index.json'
$LpFile = Join-Path $Root 'lp.json'
$SrQueues = 400, 420, 430, 440, 480, 490     # Sihirdar Vadisi: normal, dereceli tek/cift, kor, esnek, hizli
function Write-ArsivLog([string]$m) { Write-Host "[$(Get-Date -Format HH:mm:ss)] $m" }
function Read-JsonFile([string]$Path) { if (Test-Path $Path) { Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null } }
function Write-JsonFile([string]$Path, $Obj, [int]$Depth = 6) {
    $tmp = "$Path.tmp"
    ConvertTo-Json -InputObject $Obj -Depth $Depth -Compress | Set-Content $tmp -Encoding UTF8
    Move-Item $tmp $Path -Force
}

# --- Olculer: tek macin ham kaydindan ozet satiri -------------------------------------------------
function Get-MacOlcu($Game, $Timeline, [string]$Puuid) {
    $ident = $Game.participantIdentities | Where-Object { $_.player.puuid -eq $Puuid } | Select-Object -First 1
    if (-not $ident) { return $null }
    $myId = [int]$ident.participantId
    $me = $Game.participants | Where-Object { $_.participantId -eq $myId } | Select-Object -First 1
    $s = $me.stats
    $team = @{}; foreach ($p in $Game.participants) { $team[[int]$p.participantId] = [int]$p.teamId }
    $myTeam = $team[$myId]
    $durMin = [Math]::Max(1, [double]$Game.gameDuration / 60)
    $teamKills = 0; foreach ($p in $Game.participants) { if ($p.teamId -eq $myTeam) { $teamKills += [int]$p.stats.kills } }
    $cs = [int]$s.totalMinionsKilled + [int]$s.neutralMinionsKilled

    $frames = @(); if ($Timeline -and $Timeline.frames) { $frames = @($Timeline.frames) }
    function Get-TeamGoldDiff([int]$Fi) {
        if ($Fi -ge $frames.Count) { return $null }
        $a = 0; $b = 0
        foreach ($k in $frames[$Fi].participantFrames.PSObject.Properties) { $v = $k.Value; if ($team[[int]$v.participantId] -eq $myTeam) { $a += [int]$v.totalGold } else { $b += [int]$v.totalGold } }
        $a - $b
    }
    function Get-MyFrame([int]$Fi) {
        if ($Fi -ge $frames.Count) { return $null }
        $frames[$Fi].participantFrames.PSObject.Properties | ForEach-Object { $_.Value } | Where-Object { [int]$_.participantId -eq $myId } | Select-Object -First 1
    }
    $f10 = Get-MyFrame 10
    $allEv = @($frames | ForEach-Object { $_.events } | Where-Object { $_ })
    $kills = @($allEv | Where-Object { $_.type -eq 'CHAMPION_KILL' })
    # Rakibin aldigi buyuk hedefler (ejder, baron, herald...): oncesindeki 60 sn icindeki olum "hedef oncesi" sayilir
    $hedefler = @($allEv | Where-Object { $_.type -eq 'ELITE_MONSTER_KILL' -and $team.ContainsKey([int]$_.killerId) -and $team[[int]$_.killerId] -ne $myTeam } | ForEach-Object { [long]$_.timestamp })
    # Harita bolgesi (yaklasik): mavi us sol altta (0,0), kirmizi us sag ustte; nehir x+y ~ 14800 cizgisinde
    function Get-Bolge([int]$X, [int]$Y) {
        $s = $X + $Y; $kendiYari = if ($myTeam -eq 100) { $s -lt 14800 } else { $s -gt 14800 }
        if ($s -lt 5500 -or $s -gt 24300) { return $(if ($kendiYari) { 'kendiUs' } else { 'rakipUs' }) }
        if ($X -lt 2300 -or $Y -gt 12600) { return 'ust' }
        if ($Y -lt 2300 -or $X -gt 12600) { return 'alt' }
        if ([Math]::Abs($X - $Y) -lt 1400) { return 'orta' }
        if ([Math]::Abs($s - 14800) -lt 1300) { return 'nehir' }
        if ($kendiYari) { 'kendiOrman' } else { 'rakipOrman' }
    }
    $myKillTimes = @($kills | Where-Object { [int]$_.killerId -eq $myId } | ForEach-Object { [long]$_.timestamp })
    $olumler = @(); $prev = -1; $zincir = 0
    foreach ($d in @($kills | Where-Object { [int]$_.victimId -eq $myId } | Sort-Object timestamp)) {
        $ts = [long]$d.timestamp; $m = $ts / 60000
        $diff = Get-TeamGoldDiff ([Math]::Min([int][Math]::Floor($m), $frames.Count - 1))
        $afterKill = [bool]($myKillTimes | Where-Object { $_ -le $ts -and ($ts - $_) -le 45000 })
        $isZincir = ($prev -ge 0 -and ($ts - $prev) -le 150000)      # onceki olumden sonraki 2,5 dk icinde yine olum
        if ($isZincir) { $zincir++ }
        $olumler += [ordered]@{
            dk = [Math]::Round($m, 1); x = [int]$d.position.x; y = [int]$d.position.y
            oldurenler = 1 + @($d.assistingParticipantIds).Count
            oldurmeSonrasi = $afterKill; zincir = $isZincir
            bolge = (Get-Bolge ([int]$d.position.x) ([int]$d.position.y))
            hedefOncesi = [bool]($hedefler | Where-Object { $_ -ge $ts -and ($_ - $ts) -le 60000 })
            takimAltin = $(if ($null -eq $diff) { 0 } else { [int]$diff })
        }
        $prev = $ts
    }
    $takim = @($Game.participantIdentities | Where-Object { $team[[int]$_.participantId] -eq $myTeam -and $_.player.puuid -ne $Puuid } |
        ForEach-Object { [ordered]@{ puuid = [string]$_.player.puuid; ad = "$($_.player.gameName)#$($_.player.tagLine)" } })
    # Mac sayfasi icin: dakika dakika takim altin farki, buyuk hedefler, oldurmelerim, on oyuncunun ozeti
    $altinSeri = @(); for ($fi = 0; $fi -lt $frames.Count; $fi++) { $altinSeri += [int](Get-TeamGoldDiff $fi) }
    $hedefSeri = @($allEv | Where-Object { $_.type -eq 'ELITE_MONSTER_KILL' -and $team.ContainsKey([int]$_.killerId) } | Sort-Object timestamp | ForEach-Object {
        [ordered]@{ dk = [Math]::Round([long]$_.timestamp / 60000, 1); tur = [string]$_.monsterType; alt = [string]$_.monsterSubType; biz = ($team[[int]$_.killerId] -eq $myTeam) } })
    $kuleSeri = @($allEv | Where-Object { $_.type -eq 'BUILDING_KILL' -and $_.buildingType -eq 'TOWER_BUILDING' } | Sort-Object timestamp | ForEach-Object {
        [ordered]@{ dk = [Math]::Round([long]$_.timestamp / 60000, 1); biz = ([int]$_.teamId -ne $myTeam) } })
    $adlar = @{}; foreach ($pi in $Game.participantIdentities) { $adlar[[int]$pi.participantId] = [string]$pi.player.gameName }
    $takimHasar = 0; foreach ($p in $Game.participants) { if ($p.teamId -eq $myTeam) { $takimHasar += [int]$p.stats.totalDamageDealtToChampions } }
    $oyuncular = @($Game.participants | ForEach-Object {
        [ordered]@{ takim = [int]$_.teamId; ben = ([int]$_.participantId -eq $myId); sampiyon = [int]$_.championId; ad = $adlar[[int]$_.participantId]
            k = [int]$_.stats.kills; d = [int]$_.stats.deaths; a = [int]$_.stats.assists
            cs = [int]$_.stats.totalMinionsKilled + [int]$_.stats.neutralMinionsKilled; hasar = [int]$_.stats.totalDamageDealtToChampions; altin = [int]$_.stats.goldEarned } })
    [ordered]@{
        surum = 2
        altinSeri = $altinSeri; hedefSeri = $hedefSeri; kuleSeri = $kuleSeri; oyuncular = $oyuncular
        oldurmeDk = @($myKillTimes | ForEach-Object { [Math]::Round($_ / 60000, 1) })
        hasarPay = $(if ($takimHasar) { [Math]::Round([int]$s.totalDamageDealtToChampions / $takimHasar, 2) } else { 0 })
        benimTakim = $myTeam
        id = [long]$Game.gameId; zaman = [long]$Game.gameCreation; kuyruk = [int]$Game.queueId; yama = (([string]$Game.gameVersion) -split '\.')[0..1] -join '.'
        sure = [Math]::Round($durMin, 1); sampiyon = [int]$me.championId; koridor = [string]$me.timeline.lane; rol = [string]$me.timeline.role
        kazandi = [bool]$s.win; k = [int]$s.kills; d = [int]$s.deaths; a = [int]$s.assists
        cs = $cs; csDk = [Math]::Round($cs / $durMin, 2)
        cs10 = $(if ($f10) { [int]$f10.minionsKilled + [int]$f10.jungleMinionsKilled } else { $null })
        altin10 = $(if ($f10) { [int]$f10.totalGold } else { $null })
        takimAltin15 = (Get-TeamGoldDiff 15)
        gorus = [int]$s.visionScore; totem = [int]$s.wardsPlaced; kontrolTotem = [int]$s.visionWardsBoughtInGame
        hasar = [int]$s.totalDamageDealtToChampions; altin = [int]$s.goldEarned
        katilim = $(if ($teamKills) { [Math]::Round(([int]$s.kills + [int]$s.assists) / $teamKills, 2) } else { 0 })
        olumErken = @($olumler | Where-Object { $_.dk -lt 10 }).Count
        olumOrta = @($olumler | Where-Object { $_.dk -ge 10 -and $_.dk -lt 20 }).Count
        olumGec = @($olumler | Where-Object { $_.dk -ge 20 }).Count
        olumZincir = $zincir
        olumTeke = @($olumler | Where-Object { $_.oldurenler -eq 1 }).Count
        olumHedefOncesi = @($olumler | Where-Object { $_.hedefOncesi }).Count
        olumler = $olumler; takim = $takim
    }
}

# --- Yeniden hesaplama: istemci gerekmez ----------------------------------------------------------
$OlcuSurum = 2      # Get-MacOlcu'nun urettigi alanlar degisince artir: eski index kendiliginden yeniden hesaplanir
function Update-IndexHepsi {
    $rows = @()
    foreach ($f in Get-ChildItem $RawDir -Filter *.json) {
        $r = Read-JsonFile $f.FullName
        $o = Get-MacOlcu $r.game $r.timeline ([string]$r.puuid)
        if ($o) { $rows += $o }
    }
    Write-JsonFile $IndexFile @($rows | Sort-Object { $_.zaman })
    Write-ArsivLog "Index yeniden hesaplandi: $($rows.Count) mac."
}
if ($Yeniden) { Update-IndexHepsi; return }
# Eski surumle yazilmis index: ham kayitlardan bastan hesapla (istemci gerekmez)
$eski = Read-JsonFile $IndexFile
if ($eski -and (@($eski) | Where-Object { [int]$_.surum -lt $OlcuSurum })) { Update-IndexHepsi }

# --- Istemciden cek --------------------------------------------------------------------------------
$cred = Get-LcuCredentials
if (-not $cred) { Write-ArsivLog 'Istemci acik degil.'; return }
$meS = Invoke-Lcu $cred 'GET' '/lol-summoner/v1/current-summoner'
$puuid = [string]$meS.puuid

# Derece / LP kaydi: sadece degistiyse yeni satir
try {
    $rk = Invoke-Lcu $cred 'GET' '/lol-ranked/v1/current-ranked-stats'
    $lp = @(); $old = Read-JsonFile $LpFile; if ($old) { $lp = @($old) }
    foreach ($q in @($rk.queues | Where-Object { $_.queueType -in 'RANKED_SOLO_5x5', 'RANKED_FLEX_SR' -and $_.tier })) {
        $last = $lp | Where-Object { $_.kuyruk -eq $q.queueType } | Select-Object -Last 1
        $sig = "$($q.tier)|$($q.division)|$($q.leaguePoints)|$($q.wins)|$($q.losses)"
        if (-not $last -or "$($last.lig)|$($last.kademe)|$($last.lp)|$($last.galibiyet)|$($last.yenilgi)" -ne $sig) {
            $lp += [ordered]@{ zaman = [DateTimeOffset]::Now.ToUnixTimeMilliseconds(); kuyruk = [string]$q.queueType; lig = [string]$q.tier; kademe = [string]$q.division
                lp = [int]$q.leaguePoints; galibiyet = [int]$q.wins; yenilgi = [int]$q.losses; enYuksekLig = [string]$q.highestTier; enYuksekKademe = [string]$q.highestDivision }
            Write-ArsivLog "LP kaydi: $($q.queueType) $($q.tier) $($q.division) $($q.leaguePoints) LP"
        }
    }
    Write-JsonFile $LpFile @($lp)
} catch { Write-ArsivLog "LP okunamadi: $($_.Exception.Message)" }

# Maclar
$h = Invoke-Lcu $cred 'GET' '/lol-match-history/v1/products/lol/current-summoner/matches?begIndex=0&endIndex=19'
$list = @($h.games.games | Where-Object { $_.queueId -in $SrQueues -and $_.gameDuration -ge 300 })
$index = @(); $old = Read-JsonFile $IndexFile; if ($old) { $index = @($old) }
$have = @{}; foreach ($r in $index) { $have[[string]$r.id] = 1 }
$yeni = 0
foreach ($g in $list) {
    $id = [string]$g.gameId
    if ($have.ContainsKey($id)) { continue }
    try {
        $game = Invoke-Lcu $cred 'GET' "/lol-match-history/v1/games/$id"
        $tl = $null; try { $tl = Invoke-Lcu $cred 'GET' "/lol-match-history/v1/game-timelines/$id" } catch { Write-ArsivLog "Cizelge yok ($id)." }
        Write-JsonFile (Join-Path $RawDir "$id.json") ([ordered]@{ puuid = $puuid; game = $game; timeline = $tl }) 14
        $o = Get-MacOlcu $game $tl $puuid
        if ($o) { $index += $o; $yeni++ }
    } catch { Write-ArsivLog "Mac alinamadi ($id): $($_.Exception.Message)" }
}
Write-JsonFile $IndexFile @($index | Sort-Object { $_.zaman })
Write-ArsivLog "Arsiv: $yeni yeni mac, toplam $($index.Count)."
