# lolalytics build sayfası çözücü. build-guncelle.ps1 ve lol-items.ps1 dot-source eder.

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
    # PowerShell 5.1 boş adlı alanı ("":) okuyamıyor; ARAM sayfalarında bir tane var
    $json = $Html.Substring($m.Index + $m.Length, $end - $m.Index - $m.Length).Replace('"":', '"_bos":')
    $objs = ($json | ConvertFrom-Json).objs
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
        boots  = @(Get-Rows (& $get 'boots') 8 0.3)
        start  = @((& $get 'startSet') | Select-Object -First 4 | ForEach-Object { $v = @($_); [ordered]@{ ids = @(([string]$v[0]).Split('_') | ForEach-Object { [int]$_ }); wr = $v[1]; pr = $v[2]; n = $v[3] } })
        skill  = @((& $get 'skillOrder') | Select-Object -First 2 | ForEach-Object { $v = @($_); [ordered]@{ prio = $v[0]; wr = $v[1]; pr = $v[2] } })
        spells = @((& $get 'spells') | Select-Object -First 2 | ForEach-Object { $v = @($_); [ordered]@{ ids = @(([string]$v[0]).Split('_') | ForEach-Object { [int]$_ }); wr = $v[1]; pr = $v[2] } })
        sets   = @()
    }
    foreach ($k in 'item1', 'item2', 'item3', 'item4', 'item5') { $out.items[$k] = @(Get-Rows (& $get $k)) }   # @(): boş sonuç JSON'a {} değil [] yazılsın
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
