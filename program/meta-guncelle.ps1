<#
  Meta Güncelle
  -------------
  Güncel yamanın istatistiklerini lolalytics.com'dan (Emerald+, dereceli) çekip
  data\meta.json dosyasını oluşturur. LoL Asistan bu dosyayı kullanır.
  Her yeni yamada bir kez çalıştır. İstekler sırayla ve aralıklı gider,
  önbelleğe yazılır; yarıda kesilirse tekrar çalıştırınca kaldığı yerden devam eder.

  Parametreler:
    -Patch    Yama (varsayılan: Riot Data Dragon'daki en yeni sürüm, ör. 16.24)
    -Tier     Lig filtresi (varsayılan emerald_plus)
    -DelayMs  İstekler arası bekleme (varsayılan 600)
    -MinPr    Bu oynanma oranının altındaki şampiyonları atla (varsayılan 0.3)
#>
param(
    [string]$Patch = '',
    [string]$Tier = 'emerald_plus',
    [int]$DelayMs = 600,
    [double]$MinPr = 0.3
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$DataDir = Join-Path $PSScriptRoot 'data'
New-Item -ItemType Directory -Force $DataDir | Out-Null

function Write-Log([string]$Message, [string]$Color = 'Gray') {
    Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) -ForegroundColor $Color
}
function New-Web {
    $wc = New-Object Net.WebClient
    $wc.Encoding = [Text.Encoding]::UTF8
    $wc.Headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36'
    $wc
}

# --- Şampiyon listesi (Riot Data Dragon) --------------------------------------------------------
$web = New-Web
$ddVer = ($web.DownloadString('https://ddragon.leagueoflegends.com/api/versions.json') | ConvertFrom-Json)[0]
if (-not $Patch) { $Patch = ($ddVer -split '\.')[0..1] -join '.' }
$champJson = $web.DownloadString("https://ddragon.leagueoflegends.com/cdn/$ddVer/data/en_US/champion.json") | ConvertFrom-Json
$Slug = @{}; $NameOf = @{}
foreach ($p in $champJson.data.PSObject.Properties) {
    $cid = [int]$p.Value.key
    $s = $p.Value.id.ToLower()
    if ($s -eq 'monkeyking') { $s = 'wukong' }
    $Slug[$cid] = $s; $NameOf[$cid] = $p.Value.name
}
Write-Log "Yama $Patch, lig $Tier, $($Slug.Count) şampiyon." 'Cyan'

$CacheDir = Join-Path $DataDir "cache\$Patch-$Tier"
New-Item -ItemType Directory -Force $CacheDir | Out-Null
$script:Requests = 0

function Get-Lola([string]$Ep, [string]$ChampSlug, [string]$Lane, [string]$VsLane = '') {
    $key = "$Ep-$ChampSlug-$Lane" + $(if ($VsLane) { "-vs-$VsLane" } else { '' })
    $file = Join-Path $CacheDir "$key.json"
    if (Test-Path $file) { return ([IO.File]::ReadAllText($file, [Text.Encoding]::UTF8) | ConvertFrom-Json) }
    $u = "https://a1.lolalytics.com/mega/?ep=$Ep&v=1&patch=$Patch&c=$ChampSlug&lane=$Lane&tier=$Tier&queue=ranked&region=all"
    if ($VsLane) { $u += "&vslane=$VsLane" }
    Start-Sleep -Milliseconds $DelayMs
    $script:Requests++
    for ($try = 1; $try -le 3; $try++) {
        try {
            $raw = (New-Web).DownloadString($u)
            if (-not $raw.TrimStart().StartsWith('{')) { return $null }
            [IO.File]::WriteAllText($file, $raw, [Text.Encoding]::UTF8)
            return ($raw | ConvertFrom-Json)
        } catch {
            if ($try -eq 3) { Write-Log "  istek başarısız: $key ($($_.Exception.Message))" 'DarkYellow'; return $null }
            Start-Sleep -Seconds (3 * $try)
        }
    }
}

$Lanes = 'top', 'jungle', 'middle', 'bottom', 'support'
$Seed  = @{ top = 86; jungle = 64; middle = 103; bottom = 222; support = 412 }   # Garen, Lee Sin, Ahri, Jinx, Thresh
# Her rol için hangi rakip rollerine karşı veri çekilecek (puanlamada ağırlığı olanlar)
$VsLanes = @{
    top     = @('top', 'jungle')
    middle  = @('middle', 'jungle')
    jungle  = @('jungle', 'top', 'middle', 'bottom', 'support')
    bottom  = @('bottom', 'support', 'jungle')
    support = @('support', 'bottom', 'jungle')
}

$meta = [ordered]@{
    patch = $Patch; tier = $Tier; updated = (Get-Date).ToString('s'); source = 'lolalytics.com'
    avgWr = $null; vsLaneSupported = $true; champs = [ordered]@{}; lanes = [ordered]@{}
}
$offset = $null

# 1) Her rolde oynanan şampiyonları bul
$cands = @{}
foreach ($lane in $Lanes) {
    $r = Get-Lola 'counter' $Slug[$Seed[$lane]] $lane
    if (-not $r -or -not $r.counters) { Write-Log "$lane listesi alınamadı." 'Red'; continue }
    if ($null -eq $offset) { $offset = [double]$r.stats.avgWr - 50; $meta.avgWr = [double]$r.stats.avgWr }
    $cands[$lane] = @(@($Seed[$lane]) + @($r.counters | ForEach-Object { [int]$_.cid }) | Select-Object -Unique)
    Write-Log ("{0,-8}: {1} aday şampiyon" -f $lane, $cands[$lane].Count)
}
if ($null -eq $offset) { Write-Log 'Lolalytics verisi alınamadı, çıkılıyor.' 'Red'; exit 1 }

# 2) Her (şampiyon, rol) için matchup ve rün verisi
$total = ($cands.Values | ForEach-Object { $_.Count } | Measure-Object -Sum).Sum
$done = 0
foreach ($lane in $Lanes) {
    if (-not $cands[$lane]) { continue }
    $meta.lanes[$lane] = [ordered]@{}
    foreach ($cid in $cands[$lane]) {
        $done++
        if (-not $Slug.ContainsKey($cid)) { continue }
        $cslug = $Slug[$cid]   # dikkat: PowerShell'de $slug ile $Slug aynı değişken
        $main = Get-Lola 'counter' $cslug $lane $lane
        if (-not $main -or -not $main.stats -or [int]$main.stats.cid -ne $cid) { continue }
        $st = $main.stats
        if (-not $meta.champs.Contains("$cid")) { $meta.champs["$cid"] = [ordered]@{ name = $NameOf[$cid]; lanes = $st.lanes } }
        $pr = [double]$st.pr
        if ($pr -lt $MinPr) { continue }

        $entry = [ordered]@{ wr = [Math]::Round([double]$st.wr - $offset, 2); pr = $pr; vs = [ordered]@{}; runes = $null }
        foreach ($vl in $VsLanes[$lane]) {
            $res = if ($vl -eq $lane) { $main } elseif ($meta.vsLaneSupported) { Get-Lola 'counter' $cslug $lane $vl } else { $null }
            if (-not $res -or -not $res.counters) { continue }
            if ($vl -ne $lane -and [string]$res.stats.vsLane -ne $vl) {
                $meta.vsLaneSupported = $false
                Write-Log 'Not: diğer rollere karşı veri desteklenmiyor, sadece koridor rakibi kullanılacak.' 'DarkYellow'
                continue
            }
            $m = [ordered]@{}
            foreach ($c in $res.counters) { $m["$($c.cid)"] = @([Math]::Round([double]$c.vsWr - $offset, 2), [int]$c.n) }
            $entry.vs[$vl] = $m
        }
        $rr = Get-Lola 'rune' $cslug $lane
        if ($rr -and $rr.summary.runes.pick.set) {
            $set = $rr.summary.runes.pick.set
            $entry.runes = [ordered]@{ pri = @($set.pri); sec = @($set.sec); mod = @($set.mod)
                                       wr = [Math]::Round([double]$rr.summary.runes.pick.wr - $offset, 2); n = [int]$rr.summary.runes.pick.n }
        }
        # Alt koridor ikilisi: nişancı için desteklerle, destek için nişancılarla birlikte kazanma oranı
        $wl = @{ bottom = 'support'; support = 'bottom' }[$lane]
        if ($wl) {
            $tr = Get-Lola 'build-team' $cslug $lane
            if ($tr -and $tr.team -and $tr.team.$wl) {
                $m = [ordered]@{}
                foreach ($t in $tr.team.$wl) { $m["$([int]$t[0])"] = @([Math]::Round([double]$t[1] - $offset, 2), [int]$t[5]) }
                $entry['with'] = [ordered]@{ $wl = $m }
            }
        }
        $meta.lanes[$lane]["$cid"] = $entry
        Write-Host ("`r  {0,4}/{1}  {2,-8} {3,-14} kazanma %{4,5:N1}  oynanma %{5,4:N1}   istek: {6}     " -f $done, $total, $lane, $NameOf[$cid], $entry.wr, $pr, $script:Requests) -NoNewline
    }
    Write-Host ''
    Write-Log ("{0,-8}: {1} şampiyon kaydedildi" -f $lane, $meta.lanes[$lane].Count) 'Green'
}

$out = Join-Path $DataDir 'meta.json'
$meta | ConvertTo-Json -Depth 8 -Compress | Set-Content $out -Encoding UTF8
Write-Log ("Bitti: {0} ({1:N0} KB), {2} yeni istek." -f $out, ((Get-Item $out).Length / 1KB), $script:Requests) 'Cyan'
