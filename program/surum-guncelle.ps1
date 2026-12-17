# Ascendo program guncellemesi (ASCII dosya).
#   Kontrol + indirme:  surum-guncelle.ps1            -> 'GUNCEL <surum>' | 'HAZIR <surum>' | 'HATA <neden>'
#   Yerine koyma:       surum-guncelle.ps1 -Uygula    -> 'UYGULANDI <surum>' | 'YOK' | 'HATA <neden>'
# Yeni surum data\guncelleme\hazir klasorune indirilir; her dosyanin SHA-256 ozeti surum.json'daki ile ayni degilse hicbir sey kurulmaz.
# Kisisel veri (data klasoru: ayarlar, mac arsivi, istatistikler) hic degismez.
param(
    [string]$Kok = $PSScriptRoot,
    [string]$Depo = 'denvue/lol-asistan',
    [string]$ManifestYolu = '',   # test: uzak surum.json yerine bu dosya
    [string]$ZipYolu = '',        # test: indirilecek zip yerine bu dosya
    [switch]$Uygula
)
$ErrorActionPreference = 'Stop'
$gun = Join-Path (Join-Path $Kok 'data') 'guncelleme'
$hazir = Join-Path $gun 'hazir'
$JS = $null
function ConvertFrom-Js([string]$Text) {
    Add-Type -AssemblyName System.Web.Extensions
    $j = New-Object Web.Script.Serialization.JavaScriptSerializer
    $j.DeserializeObject($Text.TrimStart([char]0xFEFF))
}
function Read-Manifest([string]$Path) { if (Test-Path $Path) { try { return ConvertFrom-Js ([IO.File]::ReadAllText($Path)) } catch { } }; $null }
function Get-Surum($M) { $v = $null; if ($M -and [version]::TryParse([string]$M['surum'], [ref]$v)) { $v } else { [version]'0.0' } }
function Test-Yol([string]$Rel) { $Rel -and $Rel -notmatch '\.\.' -and $Rel -notmatch '^[\\/]' -and $Rel -notmatch ':' -and $Rel -notmatch '^data[\\/]' }

try {
    if ($Uygula) {
        $m = Read-Manifest (Join-Path $hazir 'surum.json')
        if (-not $m) { return 'YOK' }
        if ((Get-Surum $m) -le (Get-Surum (Read-Manifest (Join-Path $Kok 'surum.json')))) { Remove-Item $gun -Recurse -Force -ErrorAction SilentlyContinue; return 'YOK' }
        # Kurmadan once bir kez daha dogrula (indirme ile kurma arasinda dosya bozulmus olabilir)
        foreach ($rel in @($m['dosyalar'].Keys)) {
            if (-not (Test-Yol $rel)) { throw "gecersiz yol: $rel" }
            $f = Join-Path $hazir $rel
            if (-not (Test-Path $f) -or (Get-FileHash $f -Algorithm SHA256).Hash -ne [string]$m['dosyalar'][$rel]) { Remove-Item $gun -Recurse -Force -ErrorAction SilentlyContinue; throw "dogrulanamadi: $rel" }
        }
        foreach ($rel in @($m['dosyalar'].Keys)) {
            $to = Join-Path $Kok $rel
            New-Item -ItemType Directory -Force (Split-Path $to -Parent) | Out-Null
            Copy-Item (Join-Path $hazir $rel) $to -Force
        }
        Copy-Item (Join-Path $hazir 'surum.json') (Join-Path $Kok 'surum.json') -Force   # en son: yarida kalirsa bir sonraki acilista yeniden denenir
        Remove-Item $gun -Recurse -Force -ErrorAction SilentlyContinue
        return "UYGULANDI $($m['surum'])"
    }

    $yerel = Get-Surum (Read-Manifest (Join-Path $Kok 'surum.json'))
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'ascendo-updater'
    $metin = if ($ManifestYolu) { [IO.File]::ReadAllText($ManifestYolu) } else { $wc.DownloadString("https://raw.githubusercontent.com/$Depo/main/program/surum.json") }
    $uzak = ConvertFrom-Js $metin
    $us = Get-Surum $uzak
    if ($us -le $yerel) { return "GUNCEL $yerel" }
    $hm = Read-Manifest (Join-Path $hazir 'surum.json')
    if ($hm -and (Get-Surum $hm) -eq $us) { return "HAZIR $us" }

    Remove-Item $gun -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $gun | Out-Null
    $zip = Join-Path $gun 'paket.zip'
    if ($ZipYolu) { Copy-Item $ZipYolu $zip } else { $wc.Headers['User-Agent'] = 'ascendo-updater'; $wc.DownloadFile("https://github.com/$Depo/archive/refs/tags/v$($uzak['surum']).zip", $zip) }
    $ac = Join-Path $gun 'ac'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $ac)
    $ust = @(Get-ChildItem $ac -Directory)[0].FullName
    $src = Join-Path $ust 'program'
    $pm = Read-Manifest (Join-Path $src 'surum.json')
    if (-not $pm -or (Get-Surum $pm) -ne $us) { throw 'paketteki surum beklenenle ayni degil' }
    $tmp = Join-Path $gun 'hazir-tmp'
    foreach ($rel in @($uzak['dosyalar'].Keys)) {
        if (-not (Test-Yol $rel)) { throw "gecersiz yol: $rel" }
        $f = Join-Path $src $rel
        if (-not (Test-Path $f)) { throw "pakette yok: $rel" }
        if ((Get-FileHash $f -Algorithm SHA256).Hash -ne [string]$uzak['dosyalar'][$rel]) { throw "ozet tutmuyor: $rel" }
        $to = Join-Path $tmp $rel
        New-Item -ItemType Directory -Force (Split-Path $to -Parent) | Out-Null
        Copy-Item $f $to -Force
    }
    [IO.File]::WriteAllText((Join-Path $tmp 'surum.json'), $metin)
    Rename-Item $tmp 'hazir'
    Remove-Item $zip, $ac -Recurse -Force -ErrorAction SilentlyContinue
    "HAZIR $us"
} catch {
    if (-not $Uygula) { Remove-Item $gun -Recurse -Force -ErrorAction SilentlyContinue }
    "HATA $($_.Exception.Message)"
}
