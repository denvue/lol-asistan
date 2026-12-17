@echo off
rem Ascendo kurulumu: son surumu internetten indirir ve kurar (yonetici izni gerekmez). Arkadasina sadece bu dosyayi gondermen yeter.
echo Ascendo indiriliyor...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol='Tls12'; $t=Join-Path $env:TEMP 'ascendo-kur'; Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $t | Out-Null; $m=(New-Object Net.WebClient).DownloadString('https://raw.githubusercontent.com/denvue/lol-asistan/main/program/surum.json') | ConvertFrom-Json; Invoke-WebRequest ('https://github.com/denvue/lol-asistan/archive/refs/tags/v'+$m.surum+'.zip') -OutFile (Join-Path $t 'a.zip') -UseBasicParsing; Expand-Archive (Join-Path $t 'a.zip') $t; & (Join-Path @(Get-ChildItem $t -Directory)[0].FullName 'kurulum\kur.ps1')"
if errorlevel 1 (
  echo.
  echo Kurulum tamamlanamadi. Yukaridaki hata mesajina bak.
)
pause
