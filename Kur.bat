@echo off
rem LoL Asistan kurulumu (yonetici izni gerekmez)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0kurulum\kur.ps1"
if errorlevel 1 (
  echo.
  echo Kurulum tamamlanamadi. Yukaridaki hata mesajina bak.
)
pause
