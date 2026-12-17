# Ascendo'yu GitHub'daki son sürüme günceller (denvue/lol-asistan, main dalı). Uygulama bunu kendisi çağırır:
#   -Hazirla  yeni sürüm var mı bakar; varsa indirir, açar, betiklerin sözdizimini denetler. Sonucu nesne olarak döner.
#             Git kopyasında (geliştirme klasörü) indirmek yerine 'git merge --ff-only' yapar; yerel değişiklik varsa dokunmaz.
#   -Uygula   uygulama kapanınca hazırlanan dosyaları kurulum klasörüne kopyalar ve uygulamayı yeniden açar.
# Sadece GitHub'ın herkese açık adreslerini kullanır; hiçbir kişisel bilgi gönderilmez.
param(
    [switch]$Hazirla,
    [switch]$Uygula,
    [string]$Klasor = '',        # -Uygula: indirilen sürümün program klasörü (boşsa sadece yeniden açar)
    [string]$Sha = '',
    [string]$Tarih = '',         # sürümün commit tarihi (ISO); veri dosyaları bundan yeniyse ezilmez
    [int]$AppPid = 0,
    [switch]$Tepside             # yeniden açarken pencere göstermeden tepside başlat
)
$ErrorActionPreference = 'Stop'
$Repo    = 'denvue/lol-asistan'
$Dal     = 'main'
$Root    = $PSScriptRoot
$DataDir = Join-Path $Root 'data'
$SurumF  = Join-Path $Root 'surum.txt'
$LogF    = Join-Path $DataDir 'surum-guncelleme.log'
$Ua      = @{ 'User-Agent' = 'LoL-Asistan' }
New-Item -ItemType Directory -Force $DataDir | Out-Null
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
function Write-SLog([string]$M) { try { Add-Content $LogF ("[{0}] {1}" -f (Get-Date -Format 'dd.MM HH:mm:ss'), $M) -Encoding UTF8 } catch { } }
function New-Sonuc([string]$Durum, [string]$Mesaj, [string]$S = '', [string]$K = '', [string]$T = '') {
    [pscustomobject]@{ Durum = $Durum; Mesaj = $Mesaj; Sha = $S; Klasor = $K; Tarih = $T }
}
# Bir klasördeki tüm .ps1 dosyaları hatasız ayrıştırılıyor mu (yarım kalmış bir commit herkesi bozmasın)
function Test-Betikler([string]$Dir) {
    foreach ($f in Get-ChildItem $Dir -Recurse -Filter *.ps1 -File) {
        $tok = $null; $err = $null
        [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
        if ($err.Count) { return "$($f.Name): $($err[0].Message) (satır $($err[0].Extent.StartLineNumber))" }
    }
    foreach ($need in 'lol-app.ps1', 'lcu-common.ps1', 'app\arayuz.xaml', 'app\sayfalar.ps1') {
        if (-not (Test-Path (Join-Path $Dir $need))) { return "$need eksik" }
    }
    ''
}

# ---------------------------------------------------------------------------------------------------------
if ($Hazirla) {
    try {
        $GitDir = Join-Path (Split-Path $Root -Parent) '.git'
        if (Test-Path $GitDir) {
            # Geliştirme kopyası: yerel değişiklik yoksa ve sadece ileri sarma gerekiyorsa çek
            $repoDir = Split-Path $Root -Parent
            $git = { param([string[]]$A) $o = & git -C $repoDir @A 2>&1; if ($LASTEXITCODE) { throw "git $($A -join ' '): $o" }; $o }
            & $git @('fetch', '-q', 'origin', $Dal) | Out-Null
            $yerel = (& $git @('rev-parse', 'HEAD')).Trim(); $uzak = (& $git @('rev-parse', "origin/$Dal")).Trim()
            if ($yerel -eq $uzak) { return New-Sonuc 'guncel' 'Git kopyası güncel' $yerel }
            if (@(& git -C $repoDir status --porcelain --untracked-files=no 2>$null).Count) { return New-Sonuc 'atla' 'Git kopyasında kaydedilmemiş değişiklik var; güncelleme atlandı' $uzak }
            & git -C $repoDir merge-base --is-ancestor HEAD "origin/$Dal" 2>$null
            if ($LASTEXITCODE) { return New-Sonuc 'atla' 'Git kopyası uzaktakinden ayrışmış; güncelleme atlandı' $uzak }
            $hata = ''
            # Önce uzak sürümün betiklerini geçici bir klasörde denetle
            $tmp = Join-Path ([IO.Path]::GetTempPath()) ("ascendo-git-" + $uzak.Substring(0, 7))
            if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
            New-Item -ItemType Directory -Force $tmp | Out-Null
            $zip = Join-Path $tmp 'p.zip'
            & git -C $repoDir archive --format=zip -o $zip "origin/$Dal" program
            Expand-Archive $zip $tmp -Force
            $hata = Test-Betikler (Join-Path $tmp 'program')
            Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
            if ($hata) { Write-SLog "Git: $($uzak.Substring(0,7)) uygulanmadı: $hata"; return New-Sonuc 'hata' "Yeni sürümde hata var: $hata" $uzak }
            & $git @('merge', '-q', '--ff-only', "origin/$Dal") | Out-Null
            Write-SLog "Git: $($yerel.Substring(0,7)) -> $($uzak.Substring(0,7)) çekildi"
            return New-Sonuc 'hazir' 'Git kopyası güncellendi; yeniden açılınca geçerli olur' $uzak ''
        }

        $c = Invoke-RestMethod "https://api.github.com/repos/$Repo/commits/$Dal" -Headers $Ua -TimeoutSec 20
        $sha = [string]$c.sha; $tarih = [string]$c.commit.committer.date
        $kurulu = if (Test-Path $SurumF) { (Get-Content $SurumF -Raw).Trim() } else { '' }
        if ($sha -eq $kurulu) { return New-Sonuc 'guncel' 'Güncel' $sha }
        $isDir = Join-Path $DataDir 'surum'
        $hedef = Join-Path $isDir $sha.Substring(0, 12)
        $prog = Join-Path $hedef "lol-asistan-$sha\program"
        if (-not (Test-Path (Join-Path $prog 'lol-app.ps1'))) {
            if (Test-Path $isDir) { Remove-Item $isDir -Recurse -Force -ErrorAction SilentlyContinue }   # eski yarım indirmeler
            New-Item -ItemType Directory -Force $hedef | Out-Null
            $zip = Join-Path $hedef 'surum.zip'
            Invoke-WebRequest "https://codeload.github.com/$Repo/zip/$sha" -Headers $Ua -OutFile $zip -UseBasicParsing -TimeoutSec 120
            Expand-Archive $zip $hedef -Force
            Remove-Item $zip -Force
        }
        if (-not (Test-Path $prog)) { throw 'İndirilen pakette program klasörü yok' }
        $hata = Test-Betikler $prog
        if ($hata) { Write-SLog "$($sha.Substring(0,7)) uygulanmadı: $hata"; return New-Sonuc 'hata' "Yeni sürümde hata var: $hata" $sha }
        Write-SLog "$($sha.Substring(0,7)) indirildi ve denetlendi ($($c.commit.message -split "`n" | Select-Object -First 1))"
        return New-Sonuc 'hazir' 'Yeni sürüm hazır' $sha $prog $tarih
    } catch {
        Write-SLog "Denetim yapılamadı: $($_.Exception.Message)"
        return New-Sonuc 'hata' $_.Exception.Message
    }
}

# ---------------------------------------------------------------------------------------------------------
if ($Uygula) {
    try {
        # Uygulamanın (ve motorlarının) kapanmasını bekle
        if ($AppPid) { try { Wait-Process -Id $AppPid -Timeout 60 -ErrorAction Stop } catch { } }
        $sonSure = (Get-Date).AddSeconds(30)
        while ((Get-Date) -lt $sonSure -and @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.Contains($Root) -and $_.CommandLine -match 'lol-(app|asistan|overlay)\.ps1' }).Count) { Start-Sleep -Milliseconds 500 }
        if ($Klasor -and (Test-Path (Join-Path $Klasor 'lol-app.ps1'))) {
            $verTarih = [datetime]::MinValue; if ($Tarih) { try { $verTarih = [datetime]::Parse($Tarih).ToLocalTime() } catch { } }
            $n = 0
            foreach ($f in Get-ChildItem $Klasor -Recurse -File) {
                $rel = $f.FullName.Substring($Klasor.Length).TrimStart('\')
                $to = Join-Path $Root $rel
                if ($rel -like 'data\*') {
                    # İstatistik verisi: uygulama kendi güncellediyse (sürümden daha yeni) ezme
                    if ((Test-Path $to) -and (Get-Item $to).LastWriteTime -gt $verTarih) { continue }
                }
                New-Item -ItemType Directory -Force (Split-Path $to -Parent) | Out-Null
                Copy-Item $f.FullName $to -Force; $n++
            }
            Get-ChildItem $Root -Recurse -File | Where-Object { $_.FullName -notlike "$DataDir\*" } | Unblock-File -ErrorAction SilentlyContinue
            if ($Sha) { Set-Content $SurumF $Sha -Encoding ASCII }
            Write-SLog "$($Sha.Substring(0, [Math]::Min(7, $Sha.Length))) uygulandı ($n dosya)"
            Remove-Item (Join-Path $DataDir 'surum') -Recurse -Force -ErrorAction SilentlyContinue
        }
    } catch {
        Write-SLog "Uygulanamadı: $($_.Exception.Message)"
    }
    # Her durumda uygulamayı yeniden aç
    $ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arg = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$(Join-Path $Root 'lol-app.ps1')`""
    if ($Tepside) { $arg += ' -Tepside' }
    Start-Process $ps -ArgumentList $arg -WorkingDirectory $Root -WindowStyle Hidden
}
