# LoL Asistan kurulumu: programı kullanıcının Programlar klasörüne kopyalar, masaüstü ve Başlat menüsü kısayolu oluşturur.
# Yönetici izni gerekmez.
param(
    [string]$Hedef = (Join-Path $env:LOCALAPPDATA 'Programs\LoL Asistan'),
    [string]$KisayolKok = '',   # test: kısayolları masaüstü yerine bu klasöre koy
    [switch]$Sessiz             # test: soru sorma
)
$ErrorActionPreference = 'Stop'
try { $Host.UI.RawUI.WindowTitle = 'LoL Asistan - kurulum' } catch { }
$src = Join-Path (Split-Path $PSScriptRoot -Parent) 'program'
Write-Host ''
Write-Host '  LoL Asistan kurulumu' -ForegroundColor Cyan
Write-Host "  Kurulacak yer: $Hedef" -ForegroundColor Gray
Write-Host ''
if (-not (Test-Path (Join-Path $src 'lol-app.ps1'))) { throw "Program dosyaları bulunamadı ($src). Zip'in tamamını bir klasöre çıkarıp Kur.bat'ı oradan çalıştır." }
if ($PSVersionTable.PSVersion.Major -lt 5) { throw 'Windows PowerShell 5.1 gerekli (Windows 10/11 ile gelir).' }

# Eski sürüm açıksa kapat
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.Contains($Hedef) } |
    ForEach-Object { Write-Host "  Açık olan LoL Asistan kapatılıyor (PID $($_.ProcessId))"; Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 500

# Dosyalar (data klasöründeki kişisel ayarlar korunur; program ve istatistik dosyaları yenilenir)
New-Item -ItemType Directory -Force $Hedef | Out-Null
Get-ChildItem $src -File | Copy-Item -Destination $Hedef -Force
New-Item -ItemType Directory -Force (Join-Path $Hedef 'app') | Out-Null
Get-ChildItem (Join-Path $src 'app') -File | Copy-Item -Destination (Join-Path $Hedef 'app') -Force
Remove-Item (Join-Path $Hedef 'baslat.ps1') -ErrorAction SilentlyContinue   # eski sürümün konsol başlatıcısı: artık uygulama var
New-Item -ItemType Directory -Force (Join-Path $Hedef 'data') | Out-Null
foreach ($d in Get-ChildItem (Join-Path $src 'data') -File) {
    $to = Join-Path (Join-Path $Hedef 'data') $d.Name
    # Program kendi güncellediyse (daha yeni yama verisi) eskisiyle ezme
    if (-not (Test-Path $to) -or (Get-Item $to).LastWriteTime -lt $d.LastWriteTime) { Copy-Item $d.FullName $to -Force }
}
Get-ChildItem $Hedef -Recurse -File | Unblock-File
Write-Host "  Dosyalar kopyalandı ($((Get-ChildItem $Hedef -Recurse -File).Count) dosya)." -ForegroundColor Green

# Kısayollar
$desk = if ($KisayolKok) { Join-Path $KisayolKok 'Masaustu' } else { [Environment]::GetFolderPath('Desktop') }
$menu = if ($KisayolKok) { Join-Path $KisayolKok 'BaslatMenusu' } else { Join-Path ([Environment]::GetFolderPath('Programs')) 'LoL Asistan' }
New-Item -ItemType Directory -Force $desk, $menu | Out-Null
$ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$sh = New-Object -ComObject WScript.Shell
function New-Kisayol([string]$Yol, [string]$Betik, [string]$Aciklama, [switch]$Uygulama) {
    $l = $sh.CreateShortcut($Yol)
    $l.TargetPath = $ps
    $l.Arguments = if ($Uygulama) { "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$(Join-Path $Hedef $Betik)`"" } else { "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Hedef $Betik)`"" }
    if ($Uygulama) { $l.WindowStyle = 7 }   # simge durumunda başlasın: konsol penceresi görünmesin
    $l.WorkingDirectory = $Hedef
    $l.IconLocation = "$(Join-Path $Hedef 'ascendo.ico'),0"   # görev çubuğu simgeyi buradan alır (pencereden değil)
    $l.Description = $Aciklama
    $l.Save()
}
New-Kisayol (Join-Path $desk 'LoL Asistan.lnk') 'lol-app.ps1' 'LoL Asistan: seçim önerileri, rün, eşya, oyun içi panel' -Uygulama
New-Kisayol (Join-Path $menu 'LoL Asistan.lnk') 'lol-app.ps1' 'LoL Asistan' -Uygulama
Remove-Item (Join-Path $menu 'Verileri Güncelle.lnk') -ErrorAction SilentlyContinue   # artık uygulamanın Ayarlar sayfasında
New-Kisayol (Join-Path $menu 'LoL Asistan''ı Kaldır.lnk') 'kaldir.ps1' 'LoL Asistan''ı kaldır'
Write-Host '  Masaüstüne ve Başlat menüsüne "LoL Asistan" kısayolu eklendi.' -ForegroundColor Green
Write-Host ''
Write-Host '  Kullanım: masaüstündeki LoL Asistan simgesine çift tıkla. Pencereyi kapatınca saatin yanındaki simgede çalışmaya devam eder.' -ForegroundColor Cyan
Write-Host '  Oyun içi panel için: League ayarları > Video > Pencere Modu: Kenarlıksız.' -ForegroundColor Gray
Write-Host ''
if (-not $Sessiz) {
    $c = Read-Host '  Şimdi açılsın mı? (E/H)'
    if ($c -match '^[eEyY]') { Start-Process $ps -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$(Join-Path $Hedef 'lol-app.ps1')`"" -WorkingDirectory $Hedef -WindowStyle Hidden }
}
