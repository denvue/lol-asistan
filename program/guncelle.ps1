# LoL Asistan: yeni yamanın istatistiklerini ve üst seviye build verisini indirir (15-25 dk)
param([switch]$Sessiz)
$root = $PSScriptRoot
$data = Join-Path $root 'data'
try { $Host.UI.RawUI.WindowTitle = 'LoL Asistan - veri güncelleme' } catch { }
$lock = Join-Path $data 'guncelleme.lock'
if (Test-Path $lock) {
    $p = 0; [int]::TryParse((Get-Content $lock -Raw).Trim(), [ref]$p) | Out-Null
    if ($p -and $p -ne $PID -and (Get-Process -Id $p -ErrorAction SilentlyContinue)) { Write-Host 'Güncelleme zaten çalışıyor.'; if (-not $Sessiz) { Read-Host 'Kapatmak için Enter' }; return }
}
Set-Content $lock $PID
$ok = $false
try {
    Write-Host "[$(Get-Date -Format HH:mm:ss)] 1/2: şampiyon istatistikleri (lolalytics, Emerald+)"
    $global:LASTEXITCODE = 0
    & (Join-Path $root 'meta-guncelle.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'lolalytics verisi alınamadı' }
    Write-Host "[$(Get-Date -Format HH:mm:ss)] 2/2: üst seviye build, eşya ve beceri sıraları (Master+)"
    & (Join-Path $root 'build-guncelle.ps1')
    $ok = $true
    Write-Host "[$(Get-Date -Format HH:mm:ss)] Bitti. LoL Asistan'ı kapatıp yeniden açınca yeni veriler kullanılır."
} catch {
    Write-Host "[$(Get-Date -Format HH:mm:ss)] Güncelleme yarıda kaldı: $($_.Exception.Message). Tekrar çalıştırınca kaldığı yerden devam eder; eski veriler kullanılmaya devam ediyor."
} finally { Remove-Item $lock -ErrorAction SilentlyContinue }
if (-not $Sessiz) { Read-Host 'Kapatmak için Enter' }
