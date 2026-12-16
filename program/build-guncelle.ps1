<#
  Üst seviye build verisi (lolalytics, Master+ dereceli, son yama)
  ------------------------------------------------------------------
  meta.json'daki her şampiyon-rol için build sayfasını indirir ve şunları data\builds.json'a yazar:
    - Her eşya sırası (1.-5. eşya) için üst seviye oyuncuların aldığı eşyalar: kazanma %, seçilme %, oyun sayısı, dakika
    - Bot seçenekleri, başlangıç setleri, beceri sırası, büyüler, en popüler ve en çok kazandıran setler
  Master+ örneklemi küçükse (az oyun) Emerald+ verisine düşer.
  Ayrıca Data Dragon'dan eşya bilgilerini data\items.json'a yazar (Türkçe isim + özellik etiketleri).

  Kullanım:  .\build-guncelle.ps1            (tümü, ~10-15 dk)
             .\build-guncelle.ps1 -Only 104  (tek şampiyon, test)
             .\build-guncelle.ps1 -ParseOnly sayfa.html
#>
param(
    [string]$DataDir = (Join-Path $PSScriptRoot 'data'),
    [string]$Tier = 'master_plus',
    [string]$FallbackTier = 'emerald_plus',
    [int]$MinGames = 400,
    [int[]]$Only = @(),
    [switch]$ItemsOnly,
    [string]$ParseOnly = ''
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Write-Log([string]$m, [string]$c = 'Gray') { Write-Host "[$(Get-Date -Format HH:mm:ss)] $m" -ForegroundColor $c }

# --- Qwik durum çözücü --------------------------------------------------------------------------------
function P36([string]$s) { $n = 0L; foreach ($c in $s.ToLower().ToCharArray()) { $d = if ($c -ge '0' -and $c -le '9') { [int]$c - 48 } else { [int]$c - 87 }; $n = $n * 36 + $d }; $n }
function Resolve-Q($Objs, [long]$i, [int]$depth = 0) {
    if ($depth -gt 14) { return $null }
    $v = $Objs[$i]
    if ($v -is [System.Management.Automation.PSCustomObject]) {
        $o = [ordered]@{}
        foreach ($p in $v.PSObject.Properties) { $o[$p.Name] = if ($p.Value -is [string]) { Resolve-Q $Objs (P36 $p.Value) ($depth + 1) } else { $p.Value } }
        return $o
    }
    if ($v -is [object[]]) { return , @($v | ForEach-Object { if ($_ -is [string]) { Resolve-Q $Objs (P36 $_) ($depth + 1) } else { $_ } }) }
    $v
}
function Get-Rows($list, [int]$Max = 18, [double]$MinPr = 0.4) {
    # [[id, kazanma %, seçilme %, oyun, dakika], ...] -> [{id, wr, pr, n, t}]
    @($list | Where-Object { [double]$_[2] -ge $MinPr } | Select-Object -First $Max | ForEach-Object { [ordered]@{ id = [int]$_[0]; wr = [double]$_[1]; pr = [double]$_[2]; n = [int]$_[3]; t = $(if ($_.Count -gt 4) { [double]$_[4] } else { 0 }) } })
}
function ConvertFrom-BuildPage([string]$Html) {
    $m = [regex]::Match($Html, '<script[^>]*type="qwik/json"[^>]*>')
    if (-not $m.Success) { throw 'qwik/json bulunamadı' }
    $end = $Html.IndexOf('</script>', $m.Index)
    $objs = ($Html.Substring($m.Index + $m.Length, $end - $m.Index - $m.Length) | ConvertFrom-Json).objs
    $big = $null; $sums = @()
    for ($i = 0; $i -lt $objs.Count; $i++) {
        $v = $objs[$i]
        if ($v -isnot [System.Management.Automation.PSCustomObject]) { continue }
        if (-not $big -and $v.PSObject.Properties['item1'] -and $v.PSObject.Properties['boots']) { $big = $v }
        elseif ($v.PSObject.Properties['skillpriority'] -and $v.PSObject.Properties['items']) { $sums += $i }
    }
    if (-not $big) { throw 'build verisi bulunamadı' }
    $get = { param($k) if ($big.PSObject.Properties[$k]) { Resolve-Q $objs (P36 $big.$k) } else { $null } }
    $out = [ordered]@{
        n      = & $get 'n'
        avgWr  = & $get 'avgWr'
        items  = [ordered]@{}
        boots  = Get-Rows (& $get 'boots') 8 0.3
        start  = @((& $get 'startSet') | Select-Object -First 4 | ForEach-Object { $v = @($_); [ordered]@{ ids = @(([string]$v[0]).Split('_') | ForEach-Object { [int]$_ }); wr = $v[1]; pr = $v[2]; n = $v[3] } })
        skill  = @((& $get 'skillOrder') | Select-Object -First 2 | ForEach-Object { $v = @($_); [ordered]@{ prio = $v[0]; wr = $v[1]; pr = $v[2] } })
        spells = @((& $get 'spells') | Select-Object -First 2 | ForEach-Object { $v = @($_); [ordered]@{ ids = @(([string]$v[0]).Split('_') | ForEach-Object { [int]$_ }); wr = $v[1]; pr = $v[2] } })
        sets   = @()
    }
    foreach ($k in 'item1', 'item2', 'item3', 'item4', 'item5') { $out.items[$k] = Get-Rows (& $get $k) }
    foreach ($i in $sums | Select-Object -First 2) {
        $s = Resolve-Q $objs $i
        $out.sets += [ordered]@{
            skillOrder = [string]$s.skillorder.id; skillPrio = [string]$s.skillpriority.id
            runes = $s.runes.set; runesWr = $s.runes.wr; runesN = $s.runes.n
            core = $s.items.core.set; coreWr = $s.items.core.wr; coreN = $s.items.core.n
            start = $s.items.start.set
        }
    }
    $out
}

if ($ParseOnly) {
    $r = ConvertFrom-BuildPage ([IO.File]::ReadAllText($ParseOnly, [Text.Encoding]::UTF8))
    $r | ConvertTo-Json -Depth 8
    return
}

# --- Eşya bilgisi (Data Dragon) -----------------------------------------------------------------------
$wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8
$wc.Headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
$ver = ($wc.DownloadString('https://ddragon.leagueoflegends.com/api/versions.json') | ConvertFrom-Json)[0]
Write-Log "Data Dragon sürümü: $ver" 'Cyan'
$en = ($wc.DownloadString("https://ddragon.leagueoflegends.com/cdn/$ver/data/en_US/item.json") | ConvertFrom-Json).data
$trd = ($wc.DownloadString("https://ddragon.leagueoflegends.com/cdn/$ver/data/tr_TR/item.json") | ConvertFrom-Json).data
$items = [ordered]@{}
foreach ($p in $en.PSObject.Properties) {
    $it = $p.Value; $id = $p.Name
    if (-not $it.gold.purchasable -and -not $it.requiredAlly) { }
    $desc = [string]$it.description
    $plain = ($desc -replace '<[^>]+>', ' ') -replace '\s+', ' '
    $s = $it.stats
    $tags = @($it.tags)
    $f = @()
    if ($plain -match '\bWounds\b') { $f += 'antiheal' }
    if ($s.FlatArmorMod -or $tags -contains 'Armor') { $f += 'armor' }
    if ($s.FlatSpellBlockMod -or $tags -contains 'SpellBlock') { $f += 'mr' }
    if ($s.FlatHPPoolMod -or $tags -contains 'Health') { $f += 'health' }
    if ($plain -match '\d+%\s*Armor Penetration|Armor reduction|reduc\w* .{0,40}Armor') { $f += 'armorpen' }   # yüzde zırh delme: tanklara karşı
    if ($plain -match 'Lethality') { $f += 'lethality' }   # sabit delme: kırılganlara karşı
    if ($plain -match '\d+%\s*Magic Penetration|Magic Resist(ance)? reduction|reduc\w* .{0,40}Magic Resist') { $f += 'magicpen' }
    if ($plain -match 'Tenacity') { $f += 'tenacity' }
    if ($plain -match 'Stasis|Revive|revive') { $f += 'antiburst' }
    if ($plain -match 'Spell Shield|spell shield|Quicksilver|remove all crowd control|Cleanse') { $f += 'antiburst'; $f += 'cleanse' }
    if ($plain -match 'max(imum)? Health (magic |physical |true )?damage|percentage of (the )?enemy''s (current|max(imum)?) Health|% (of )?(the )?(target''s |enemy''s )?(current|max|maximum) Health') { $f += 'hpdmg' }
    if ($id -in @('6695')) { $f += 'antishield' }   # Yılan Dişi
    if ($tags -contains 'Boots') { $f += 'boots' }
    if ($tags -contains 'Damage') { $f += 'ad' }
    if ($tags -contains 'SpellDamage') { $f += 'ap' }
    if ($tags -contains 'CriticalStrike') { $f += 'crit' }
    if ($tags -contains 'AttackSpeed') { $f += 'as' }
    $items[$id] = [ordered]@{
        name = $(if ($trd.$id) { [string]$trd.$id.name } else { [string]$it.name }); en = [string]$it.name
        gold = [int]$it.gold.total; from = @($it.from); flags = @($f | Select-Object -Unique)
    }
}
$items | ConvertTo-Json -Depth 5 -Compress | Set-Content (Join-Path $DataDir 'items.json') -Encoding UTF8
Write-Log "Eşya bilgisi yazıldı: $($items.Count) eşya" 'Green'
if ($ItemsOnly) { return }

# --- Build sayfaları ------------------------------------------------------------------------------------
$meta = [IO.File]::ReadAllText((Join-Path $DataDir 'meta.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
$champs = ($wc.DownloadString("https://ddragon.leagueoflegends.com/cdn/$ver/data/en_US/champion.json") | ConvertFrom-Json).data
$Slug = @{}
foreach ($p in $champs.PSObject.Properties) { $s = $p.Value.id.ToLower(); if ($s -eq 'monkeyking') { $s = 'wukong' }; $Slug[[int]$p.Value.key] = $s }

$cacheDir = Join-Path $DataDir "cache\build-$($meta.patch)"
New-Item -ItemType Directory -Force $cacheDir | Out-Null
$outFile = Join-Path $DataDir 'builds.json'
$builds = [ordered]@{}
$jobs = @()
foreach ($lane in 'top', 'jungle', 'middle', 'bottom', 'support') {
    foreach ($p in $meta.lanes.$lane.PSObject.Properties) {
        $cid = [int]$p.Name
        if ($Only.Count -and -not ($Only -contains $cid)) { continue }
        if ([double]$p.Value.pr -lt 0.5 -and -not $Only.Count) { continue }
        if ($Slug.ContainsKey($cid)) { $jobs += [pscustomobject]@{ Cid = $cid; Lane = $lane; Slug = $Slug[$cid] } }
    }
}
Write-Log "İndirilecek şampiyon-rol: $($jobs.Count)" 'Cyan'
$done = 0; $fail = 0
foreach ($j in $jobs) {
    $done++
    $res = $null
    foreach ($tierTry in @($Tier, $FallbackTier)) {
        $cache = Join-Path $cacheDir "$($j.Slug)-$($j.Lane)-$tierTry.html"
        try {
            if (Test-Path $cache) { $html = [IO.File]::ReadAllText($cache, [Text.Encoding]::UTF8) }
            else {
                Start-Sleep -Milliseconds 700
                $html = $wc.DownloadString("https://lolalytics.com/lol/$($j.Slug)/build/?lane=$($j.Lane)&tier=$tierTry")
                [IO.File]::WriteAllText($cache, $html, [Text.Encoding]::UTF8)
            }
            $r = ConvertFrom-BuildPage $html
            $r['tier'] = $tierTry
            $res = $r
            if ([double]$r.n -ge $MinGames) { break }
        } catch { Write-Log "  $($j.Slug) $($j.Lane) ($tierTry): $($_.Exception.Message)" 'DarkYellow' }
    }
    if ($res) { $builds["$($j.Cid)|$($j.Lane)"] = $res } else { $fail++ }
    if ($done % 10 -eq 0 -or $done -eq $jobs.Count) {
        Write-Log "$done / $($jobs.Count) (hata: $fail)"
        [ordered]@{ patch = $meta.patch; tier = $Tier; updated = (Get-Date).ToString('s'); builds = $builds } | ConvertTo-Json -Depth 9 -Compress | Set-Content $outFile -Encoding UTF8
    }
}
Write-Log "Bitti. $($builds.Count) build yazıldı, $fail hata. Dosya: data\builds.json" 'Green'
