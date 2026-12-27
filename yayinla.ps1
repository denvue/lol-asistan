# Yeni Ascendo surumu yayinlar (ASCII dosya). Kullanim:  powershell -ExecutionPolicy Bypass -File yayinla.ps1 -Surum 1.2
# Yaptigi: program\surum.json'u (surum + her program dosyasinin SHA-256 ozeti) yazar, commit eder, v<surum> etiketi koyar, GitHub'a gonderir.
# Kurulu uygulamalar bir sonraki acilista bu surumu kendiliginden alir.
param([Parameter(Mandatory = $true)][string]$Surum, [switch]$Gonderme)
$ErrorActionPreference = 'Stop'
$kok = $PSScriptRoot
$v = $null; if (-not [version]::TryParse($Surum, [ref]$v)) { throw "Surum numarasi gecersiz: $Surum (ornek: 1.2)" }
$mf = Join-Path $kok 'program\surum.json'
if (Test-Path $mf) { $eski = [version]((Get-Content $mf -Raw | ConvertFrom-Json).surum); if ($v -le $eski) { throw "Yeni surum ($Surum) yayindaki surumden ($eski) buyuk olmali." } }
# Surumle giden veri: guncelleme data\ klasorune dokunmaz, o yuzden paylasilan veri program\veri altinda gider;
# uygulama acilista kendi data\ klasorundekinden yeniyse yerine koyar.
foreach ($n in 'meta.json', 'tft-kompler.json') {
    $s = Join-Path $kok "program\data\$n"; $d = Join-Path $kok "program\veri\$n"
    if ((Test-Path $s) -and (-not (Test-Path $d) -or (Get-FileHash $s).Hash -ne (Get-FileHash $d).Hash)) {
        New-Item -ItemType Directory -Force (Split-Path $d -Parent) | Out-Null; Copy-Item $s $d -Force; git -C $kok add "program/veri/$n"
    }
}
if (@(git -C $kok diff --cached --name-only).Count) { git -C $kok commit -q -m "Surumle giden veri" }
$kirli = @(git -C $kok status --porcelain | Where-Object { $_ -notmatch 'program/surum\.json' })
if ($kirli.Count) { throw "Kaydedilmemis degisiklik var, once commit et:`n$($kirli -join "`n")" }
# Ozetler diskteki dosyalardan degil, GitHub'in zip'e koyacagi baytlardan alinir: core.autocrlf=true iken diskte CRLF, depoda LF olan
# dosyanin ozeti tutmaz ve kurulu uygulamalar guncellemenin tamamini reddeder.
$paket = Join-Path ([IO.Path]::GetTempPath()) "ascendo-yayin-$PID.zip"
git -C $kok -c core.autocrlf=false archive --format=zip -o $paket HEAD program
if ($LASTEXITCODE) { throw 'git archive basarisiz' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($paket)
$sha = [Security.Cryptography.SHA256]::Create()
$dosyalar = [ordered]@{}
try {
    foreach ($f in @(git -C $kok ls-files program | Sort-Object)) {
        $rel = $f.Substring('program/'.Length)
        if ($rel -like 'data/*' -or $rel -eq 'surum.json') { continue }
        $e = $zip.GetEntry($f); if (-not $e) { throw "Arsivde yok: $f" }
        $akis = $e.Open()
        try { $dosyalar[$rel] = [BitConverter]::ToString($sha.ComputeHash($akis)) -replace '-' } finally { $akis.Dispose() }
    }
} finally { $zip.Dispose(); Remove-Item $paket -ErrorAction SilentlyContinue }
$json = [ordered]@{ surum = $Surum; tarih = (Get-Date -Format 'yyyy-MM-dd'); dosyalar = $dosyalar } | ConvertTo-Json
[IO.File]::WriteAllText($mf, $json)   # BOM'suz
git -C $kok add program/surum.json
git -C $kok commit -q -m "Surum $Surum"
git -C $kok tag "v$Surum"
"Surum $Surum hazir: $($dosyalar.Count) dosya."
if (-not $Gonderme) { git -C $kok push origin main "v$Surum" }
