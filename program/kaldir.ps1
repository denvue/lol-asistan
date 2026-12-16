# LoL Asistan'ı bu bilgisayardan kaldırır (program klasörü ve kısayollar)
param([switch]$Evet, [string]$KisayolKok = '')
$root = $PSScriptRoot
try { $Host.UI.RawUI.WindowTitle = 'LoL Asistan - kaldır' } catch { }
if (-not $Evet) {
    $c = Read-Host "LoL Asistan kaldırılsın mı? Klasör: $root  (E/H)"
    if ($c -notmatch '^[eEyY]') { 'Vazgeçildi.'; Start-Sleep -Seconds 2; return }
}
# Açıksa kapat (bu pencere hariç)
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.Contains($root) } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
$desk = if ($KisayolKok) { Join-Path $KisayolKok 'Masaustu' } else { [Environment]::GetFolderPath('Desktop') }
$menu = if ($KisayolKok) { Join-Path $KisayolKok 'BaslatMenusu' } else { Join-Path ([Environment]::GetFolderPath('Programs')) 'LoL Asistan' }
Remove-Item (Join-Path $desk 'LoL Asistan.lnk') -ErrorAction SilentlyContinue
Remove-Item $menu -Recurse -Force -ErrorAction SilentlyContinue
Remove-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'LoL Asistan' -ErrorAction SilentlyContinue   # Windows açılışında başlatma
Set-Location ([IO.Path]::GetTempPath())
Start-Sleep -Milliseconds 800
Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path $root) { "Bazı dosyalar silinemedi (açık olabilir): $root" } else { 'LoL Asistan kaldırıldı.' }
'Not: League hesabındaki "Claude: ..." rün sayfaları ve eşya setleri istemciden elle silinebilir.'
if (-not $Evet) { Read-Host 'Kapatmak için Enter' }
