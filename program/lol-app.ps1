<#
  LoL Asistan uygulaması
  ----------------------
  Ana pencere: sol menü (Ana Sayfa, Canlı, Şampiyonlar, Ayarlar), üstte şampiyon arama ve istemci durumu.
  Asistanı (otomatik kabul, ban/şampiyon önerisi, rün ve eşya seti) ve oyun içi paneli arka planda çalıştırır.
  Ayarlar data\ayarlar.json'da; motorlar her birkaç saniyede bir okur.
#>
param(
    [int]$Bekle = 0,         # güncelleme sonrası yeniden açılış: bu işlem kapanana kadar bekle
    [switch]$GuncelleTest,   # test: geliştirme klasöründe de güncelleme kontrolü yap
    [long]$MacOrnek = 0,     # test: -Ekran ile birlikte, bu maçın analiz sayfasını çek
    [string]$Ekran = '',     # test: sayfaların görüntülerini bu klasöre kaydet ve çık
    [switch]$MotorYok,       # test: asistanı ve oyun içi paneli başlatma
    [switch]$Tepside,        # Windows açılışında: pencereyi açmadan tepside başla
    [switch]$CanliOrnek,     # test: Canlı sayfasında son seçim dosyasını eski de olsa göster
    [string]$OyunOrnek = '', # test: oyun verisini bu JSON dosyasından oku (Live Client Data biçimi)
    [switch]$HisTest,        # test: animasyon ve ses yollarını kendi kendine çalıştır (neredeyse sessiz), sonucu günlüğe yaz ve çık
    [string]$ProfilOrnek = '' # test: istemci kapalıyken profili ve maç arşivini bu klasörden oku (me.json, ranked.json, history.json, arsiv\)
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Web.Extensions, System.Windows.Forms, System.Drawing
$Root    = $PSScriptRoot
$DataDir = Join-Path $Root 'data'
$AppDir  = Join-Path $Root 'app'
$ImgDir  = Join-Path $DataDir 'img'
$DdDir   = Join-Path $DataDir 'ddragon'
New-Item -ItemType Directory -Force $ImgDir, $DdDir | Out-Null
. (Join-Path $Root 'lcu-common.ps1')
$AppVer = '1.0'
try { $sv = [string]((Get-Content (Join-Path $Root 'surum.json') -Raw -ErrorAction Stop | ConvertFrom-Json).surum); if ($sv) { $AppVer = $sv } } catch { }
if ($Bekle) { try { Wait-Process -Id $Bekle -Timeout 20 -ErrorAction SilentlyContinue } catch { } }

# --- Tek kopya: ikinci açılış var olan pencereyi öne getirir ------------------------------------------
$mutex = New-Object Threading.Mutex($false, 'Local\LoLAsistanUygulama')
$ownMutex = $false; try { $ownMutex = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $ownMutex = $true }
$showEvt = New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::AutoReset, 'Local\LoLAsistanGoster')
if (-not $ownMutex -and -not $Ekran -and -not $HisTest) { [void]$showEvt.Set(); return }

# --- Veriler ------------------------------------------------------------------------------------------
$JS = New-Object Web.Script.Serialization.JavaScriptSerializer; $JS.MaxJsonLength = [int]::MaxValue
function Read-J([string]$Path) {
    if (Test-Path $Path) { try { return , $JS.DeserializeObject([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)) } catch { } }
    $null
}
# Sürümle gelen veri (veri\ klasörü): data\ içindeki yoksa, okunamıyorsa ya da daha eskiyse yerine konur.
# Kullanıcının kendi güncellediği daha yeni veri ezilmez. (Güncelleme data\ klasörüne dokunmadığı için veri bu yoldan gelir.)
function Install-ShippedData([string]$From, [string]$To) {
    $n = 0
    foreach ($vf in @(@('meta.json', 'updated'), @('tft-kompler.json', 'tarih'))) {
        try {
            $src = Join-Path $From $vf[0]; if (-not (Test-Path $src)) { continue }
            $dst = Join-Path $To $vf[0]
            $yeni = Read-J $src; if (-not $yeni) { continue }
            $eski = Read-J $dst
            if (-not $eski -or [string]::CompareOrdinal([string]$yeni[$vf[1]], [string]$eski[$vf[1]]) -gt 0) { Copy-Item $src $dst -Force; $n++ }
        } catch { }
    }
    $n
}
[void](Install-ShippedData (Join-Path $Root 'veri') $DataDir)
$Meta = Read-J (Join-Path $DataDir 'meta.json')
$BuildsAll = Read-J (Join-Path $DataDir 'builds.json')
$Builds = if ($BuildsAll) { $BuildsAll['builds'] } else { @{} }
$ItemsDb = Read-J (Join-Path $DataDir 'items.json'); if (-not $ItemsDb) { $ItemsDb = @{} }
$Lanes  = 'top', 'jungle', 'middle', 'bottom', 'support'
$LaneTr = @{ top = 'Üst'; jungle = 'Orman'; middle = 'Orta'; bottom = 'Nişancı'; support = 'Destek' }

# --- Ayarlar ------------------------------------------------------------------------------------------
$AyarFile = Join-Path $DataDir 'ayarlar.json'
$AyarDef = [ordered]@{ autoAccept = $true; autoRunes = $true; itemSets = $true; selectCard = $true; beep = $true; autoLive = $true
                       scout = $true; minimapRoute = $true; itemStrip = $true; tips = $true; moments = $true; tabGold = $true; skillHint = $true; augPanel = $true
                       startWithWindows = $false; toTray = $true; uiSounds = $true; uiAnim = $true; autoUpdate = $true }
$Ayar = [ordered]@{}; foreach ($k in $AyarDef.Keys) { $Ayar[$k] = $AyarDef[$k] }
$saved = Read-J $AyarFile
if ($saved) { foreach ($k in @($saved.Keys)) { if ($Ayar.Contains($k)) { $Ayar[$k] = [bool]$saved[$k] } } }
function Save-Ayar { try { ($Ayar | ConvertTo-Json) | Set-Content $AyarFile -Encoding UTF8 } catch { } }
if (-not (Test-Path $AyarFile)) { Save-Ayar }

# --- Görsel yardımcılar ------------------------------------------------------------------------------
$BrCache = @{}
function Get-Br([string]$Hex) {
    if (-not $BrCache.ContainsKey($Hex)) { $b = New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($Hex)); $b.Freeze(); $BrCache[$Hex] = $b }
    $BrCache[$Hex]
}
$C = @{ Bg = '#0E0E10'; Card = '#18181B'; CardHi = '#222226'; Line = '#2A2A2F'; Text = '#F5F5F6'; Sub = '#A3A3AD'; Muted = '#6E6E78'
        Accent = '#D9B25A'; Gold = '#D9B25A'; Win = '#3DD68C'; Loss = '#F0545C'; Warn = '#F5B342' }

function New-T([string]$Text, [double]$Size = 13, [string]$Color = '#F5F5F6', [string]$Weight = 'Normal', [string]$Margin = '0') {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = $Size; $t.Foreground = Get-Br $Color; $t.FontWeight = $Weight; $t.Margin = $Margin
    $t.TextTrimming = 'CharacterEllipsis'; $t.VerticalAlignment = 'Center'
    $t
}
# Yazi: tek aile. app\fontlar klasorunde yazi tipi dosyalari varsa onlar, yoksa Segoe UI.
$FontHead = New-Object Windows.Media.FontFamily 'Segoe UI'
$TrCult = [Globalization.CultureInfo]'tr-TR'
function New-H([string]$Text, [double]$Size = 20, [string]$Color = '#F5F5F6', [string]$Weight = 'Bold', [string]$Margin = '0') {
    $t = New-T $Text $Size $Color $Weight $Margin; $t.FontFamily = $FontHead
    if ($Size -ge 16) { [Windows.Media.TextOptions]::SetTextFormattingMode($t, 'Ideal') }
    $t
}
# Kucuk etiket: BUYUK HARF, kalin, harf arasi biraz acik.
function ConvertTo-Etiket([string]$Text) { ($Text.ToUpper($TrCult).ToCharArray() -join [string][char]0x200A) }
function New-Etiket([string]$Text, [string]$Margin = '0,0,0,10', [string]$Color = '') {
    if (-not $Color) { $Color = $C.Sub }
    New-T (ConvertTo-Etiket $Text) 11 $Color 'Bold' $Margin
}
# Buyuk gorsel (sampiyon resmi): simgelerden ayri, daha yuksek cozunurlukte acilir.
function New-BmpBuyuk([string]$Src, [int]$Width = 760) {
    if (-not $Src) { return $null }
    $k = "b$Width|$Src"
    if ($ImgCache.ContainsKey($k)) { return $ImgCache[$k] }
    try {
        $b = New-Object Windows.Media.Imaging.BitmapImage
        $b.BeginInit(); $b.UriSource = New-Object Uri $Src; $b.DecodePixelWidth = $Width
        if ($Src -notlike 'http*') { $b.CacheOption = 'OnLoad' }
        $b.EndInit()
        $ImgCache[$k] = $b
        return $b
    } catch { return $null }
}
function New-Wrap([string]$Text, [double]$Size = 12.5, [string]$Color = '#A3A3AD', [string]$Margin = '0') {
    $t = New-T $Text $Size $Color 'Normal' $Margin; $t.TextWrapping = 'Wrap'; $t.TextTrimming = 'None'; $t
}
function New-Glyph([string]$Code, [double]$Size = 14, [string]$Color = '#A3A3AD', [string]$Margin = '0') {
    $t = New-T ([string][char][Convert]::ToInt32($Code, 16)) $Size $Color 'Normal' $Margin; $t.FontFamily = 'Segoe MDL2 Assets'; $t
}
function New-Stack([string]$Orient = 'Vertical', [string]$Margin = '0') { $s = New-Object Windows.Controls.StackPanel; $s.Orientation = $Orient; $s.Margin = $Margin; $s }
function New-Wrapp([string]$Margin = '0') { $w = New-Object Windows.Controls.WrapPanel; $w.Margin = $Margin; $w }
function Add-Kid($Parent, $Child) { if ($null -ne $Child) { [void]$Parent.Children.Add($Child) }; $Child }
function New-Grid([string[]]$Cols, [string]$Margin = '0') {
    $g = New-Object Windows.Controls.Grid; $g.Margin = $Margin
    foreach ($c in $Cols) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $c; [void]$g.ColumnDefinitions.Add($cd) }
    $g
}
function Add-Cell($Grid, $El, [int]$Col, [int]$Row = 0, [int]$Span = 1) {
    [Windows.Controls.Grid]::SetColumn($El, $Col); [Windows.Controls.Grid]::SetRow($El, $Row)
    if ($Span -gt 1) { [Windows.Controls.Grid]::SetColumnSpan($El, $Span) }
    [void]$Grid.Children.Add($El); $El
}
function New-Card($Child, [string]$Margin = '0,0,0,16', [string]$Padding = '22') {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Br $C.Card; $b.CornerRadius = '18'
    $b.Padding = $Padding; $b.Margin = $Margin; $b.Child = $Child
    $b
}
function New-Chip([string]$Text, [string]$Bg = '#222226', [string]$Fg = '#A3A3AD', [string]$Margin = '0,0,6,0', [double]$Size = 11.5) {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Br $Bg; $b.CornerRadius = '8'; $b.Padding = '8,3'; $b.Margin = $Margin; $b.VerticalAlignment = 'Center'
    $b.Child = New-T $Text $Size $Fg 'SemiBold'
    $b
}
function New-Head([string]$Text, [string]$Sub = '', [string]$Margin = '0,0,0,14') {
    $s = New-Stack 'Vertical' $Margin
    [void](Add-Kid $s (New-H $Text 16 $C.Text 'Bold'))
    if ($Sub) { [void](Add-Kid $s (New-T $Sub 12 $C.Muted 'Normal' '0,3,0,0')) }
    $s
}
function New-PageTitle([string]$Text, [string]$Sub = '') {
    $s = New-Stack 'Vertical' '0,4,0,20'
    [void](Add-Kid $s (New-H $Text 28 $C.Text 'Black'))
    if ($Sub) { [void](Add-Kid $s (New-T $Sub 13 $C.Sub 'Normal' '0,4,0,0')) }
    $s
}
function Set-Hover($El, [string]$Normal, [string]$Hover) {
    $El.Cursor = 'Hand'
    $El.Resources['nc'] = [Windows.Media.ColorConverter]::ConvertFromString($Normal); $El.Resources['hc'] = [Windows.Media.ColorConverter]::ConvertFromString($Hover)
    $El.Background = New-Object Windows.Media.SolidColorBrush $El.Resources['nc']
    $El.Add_MouseEnter({ Start-Renk $this 'hc' 110 })
    $El.Add_MouseLeave({ Start-Renk $this 'nc' 240 })
}

# --- Riot Data Dragon: isimler ve simgeler (önbellekli) --------------------------------------------
$DD = @{ Ver = ''; Champ = @{}; Rune = @{}; Style = @{}; Spell = @{}; Abil = @{} }
$ImgHave = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($f in [IO.Directory]::GetFiles($ImgDir)) { [void]$ImgHave.Add([IO.Path]::GetFileName($f)) }
$ImgCache = @{}

function Import-DDragon {
    $verFile = Join-Path $DdDir 'surum.txt'
    if (-not (Test-Path $verFile)) { return $false }
    $ver = ([IO.File]::ReadAllText($verFile)).Trim(); $dir = Join-Path $DdDir $ver
    $ch = Read-J (Join-Path $dir 'champion.json'); if (-not $ch) { return $false }
    $DD.Champ = @{}
    foreach ($v in $ch['data'].Values) { $DD.Champ[[int]$v['key']] = @{ Id = [string]$v['id']; Name = [string]$v['name']; Title = [string]$v['title']; Tags = @($v['tags']) } }
    $ru = Read-J (Join-Path $dir 'runesReforged.json')
    if ($ru) {
        foreach ($s in $ru) {
            $DD.Style[[int]$s['id']] = @{ Name = [string]$s['name']; Icon = [string]$s['icon']; Slots = @(foreach ($slot in $s['slots']) { , @(foreach ($r in $slot['runes']) { [int]$r['id'] }) }) }
            foreach ($slot in $s['slots']) { foreach ($r in $slot['runes']) { $DD.Rune[[int]$r['id']] = @{ Name = [string]$r['name']; Icon = [string]$r['icon']; Style = [int]$s['id']; Desc = ([string]$r['shortDesc'] -replace '<[^>]+>', '') } } }
        }
    }
    $sp = Read-J (Join-Path $dir 'summoner.json')
    if ($sp) { foreach ($v in $sp['data'].Values) { $DD.Spell[[int]$v['key']] = @{ Id = [string]$v['id']; Name = [string]$v['name'] } } }
    $DD.Ver = $ver
    $true
}
function Get-ImgSrc([string]$Kind, [string]$Key) {
    if (-not $Key) { return $null }
    $name = "$Kind-$($Key -creplace '[^A-Za-z0-9_.-]', '_')"; if (-not $name.EndsWith('.png')) { $name += '.png' }
    if ($ImgHave.Contains($name)) { return (Join-Path $ImgDir $name) }
    if ($Kind -eq 'rune') { return "https://ddragon.leagueoflegends.com/cdn/img/$Key" }
    if (-not $DD.Ver) { return $null }
    $k = $Key -replace '\.png$', ''
    "https://ddragon.leagueoflegends.com/cdn/$($DD.Ver)/img/$Kind/$k.png"
}
function New-Bmp([string]$Src) {
    if (-not $Src) { return $null }
    if ($ImgCache.ContainsKey($Src)) { return $ImgCache[$Src] }
    try {
        $b = New-Object Windows.Media.Imaging.BitmapImage
        $b.BeginInit(); $b.UriSource = New-Object Uri $Src; $b.DecodePixelWidth = 128
        if ($Src -notlike 'http*') { $b.CacheOption = 'OnLoad' }
        $b.EndInit()
        $ImgCache[$Src] = $b
        return $b
    } catch { return $null }
}
# Yuvarlatılmış simge: şampiyonlarda kenar çerçevesi kırpılır
function New-Icon([string]$Src, [double]$Size = 36, [string]$Radius = '10', [string]$Tip = '', [switch]$Crop, [string]$Margin = '0') {
    $b = New-Object Windows.Controls.Border
    $b.Width = $Size; $b.Height = $Size; $b.CornerRadius = $Radius; $b.Margin = $Margin; $b.Background = Get-Br '#26262B'; $b.VerticalAlignment = 'Center'
    $bmp = New-Bmp $Src
    if ($bmp) {
        $ib = New-Object Windows.Media.ImageBrush $bmp; $ib.Stretch = 'UniformToFill'
        if ($Crop) { $ib.Viewbox = New-Object Windows.Rect 0.07, 0.07, 0.86, 0.86 }
        $b.Background = $ib
    }
    if ($Tip) { $b.ToolTip = $Tip }
    $b
}
function Get-CName([int]$Cid) {
    if ($DD.Champ.ContainsKey($Cid)) { return $DD.Champ[$Cid].Name }
    $m = if ($Meta) { $Meta['champs']["$Cid"] } else { $null }
    if ($m) { [string]$m['name'] } else { "#$Cid" }
}
function New-ChampIcon([int]$Cid, [double]$Size = 36, [string]$Radius = '9', [string]$Margin = '0', [string]$Tip = '') {
    $src = if ($DD.Champ.ContainsKey($Cid)) { Get-ImgSrc 'champion' $DD.Champ[$Cid].Id } else { $null }
    New-Icon $src $Size $Radius $(if ($Tip) { $Tip } else { Get-CName $Cid }) -Crop -Margin $Margin
}
function Get-ItemName([int]$Id) { $x = $ItemsDb["$Id"]; if ($x) { [string]$x['name'] } else { "#$Id" } }
function New-ItemIcon([int]$Id, [double]$Size = 36, [string]$Margin = '0', [string]$Tip = '') {
    if ($Id -le 0) { $b = New-Icon $null $Size '8' '' -Margin $Margin; $b.Background = Get-Br '#1A1A1E'; return $b }
    New-Icon (Get-ImgSrc 'item' "$Id") $Size '8' $(if ($Tip) { $Tip } else { Get-ItemName $Id }) -Margin $Margin
}
function New-RuneIcon([int]$Id, [double]$Size = 32, [string]$Margin = '0') {
    $r = $DD.Rune[$Id]; if (-not $r) { $r = $DD.Style[$Id] }
    $src = if ($r) { Get-ImgSrc 'rune' $r.Icon } else { $null }
    $i = New-Icon $src $Size ([string]($Size / 2)) $(if ($r) { $r.Name } else { "#$Id" }) -Margin $Margin
    $i.Background = if ($i.Background -is [Windows.Media.ImageBrush]) { $i.Background } else { Get-Br '#26262B' }
    if ($i.Background -is [Windows.Media.ImageBrush]) { $i.Background.Stretch = 'Uniform' }
    $i
}
function New-SpellIcon([int]$Key, [double]$Size = 32, [string]$Margin = '0') {
    $s = $DD.Spell[$Key]
    New-Icon $(if ($s) { Get-ImgSrc 'spell' $s.Id } else { $null }) $Size '8' $(if ($s) { $s.Name } else { '' }) -Margin $Margin
}
function Format-Pct($v, [int]$Dec = 1) { if ($null -eq $v) { return '-' }; '%' + ([double]$v).ToString("N$Dec", [Globalization.CultureInfo]'tr-TR') }
function Format-N($v) {
    $n = [double]$v
    if ($n -ge 1000000) { return ($n / 1000000).ToString('0.#', [Globalization.CultureInfo]'tr-TR') + ' Mn' }
    if ($n -ge 1000) { return ($n / 1000).ToString('0.#', [Globalization.CultureInfo]'tr-TR') + ' B' }
    [string][int]$n
}
function Get-WrColor([double]$Wr) { if ($Wr -ge 52) { '#3DD68C' } elseif ($Wr -ge 50.5) { '#8FE3B5' } elseif ($Wr -le 48) { '#F0545C' } elseif ($Wr -le 49.5) { '#F29A9E' } else { '#D0D0D6' } }
function ConvertTo-Fold([string]$S) {
    $s = $S.ToLower([Globalization.CultureInfo]'tr-TR')
    $s = $s.Replace('ı', 'i').Replace('ş', 's').Replace('ğ', 'g').Replace('ü', 'u').Replace('ö', 'o').Replace('ç', 'c')
    $s -replace "[^a-z0-9]", ''
}

# --- Arka plan işleri: yavaş istekler pencereyi dondurmasın -----------------------------------------
$Pool = [RunspaceFactory]::CreateRunspacePool(1, 6); $Pool.Open()
$Jobs = New-Object Collections.ArrayList
function Start-Bg([scriptblock]$Work, [object[]]$ArgList = @(), [scriptblock]$Done = $null) {
    $ps = [PowerShell]::Create(); $ps.RunspacePool = $Pool
    [void]$ps.AddScript($Work.ToString())
    foreach ($a in $ArgList) { [void]$ps.AddArgument($a) }
    [void]$Jobs.Add(@{ PS = $ps; H = $ps.BeginInvoke(); Done = $Done })
}
function Step-Jobs {
    foreach ($j in @($Jobs)) {
        if (-not $j.H.IsCompleted) { continue }
        $Jobs.Remove($j)
        $res = $null
        try { $out = $j.PS.EndInvoke($j.H); $res = if ($out.Count -eq 1) { $out[0] } elseif ($out.Count) { @($out) } else { $null } } catch { $res = $null }
        $j.PS.Dispose()
        if ($j.Done) { try { & $j.Done $res } catch { Write-AppLog "İş sonucu işlenemedi: $($_.Exception.Message)" } }
    }
}
$AppLog = Join-Path $DataDir 'uygulama.log'
function Write-AppLog([string]$M) { try { Add-Content $AppLog ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $M) -Encoding UTF8 } catch { } }

# --- Program güncellemesi ------------------------------------------------------------------------------
# Açılışta GitHub'daki surum.json'a bakılır (arka planda). Yeni sürüm varsa indirilir, her dosyanın özeti doğrulanır,
# data\guncelleme\hazir'a konur; uygulama dosyaları yerine koyup kendini yeniden açar. Geliştirme klasöründe (yanında .git olan) çalışmaz.
$GuncelleBetik = Join-Path $Root 'surum-guncelle.ps1'
$GuncelleAcik = (Test-Path $GuncelleBetik) -and -not $Ekran -and -not $HisTest -and ($GuncelleTest -or -not (Test-Path (Join-Path (Split-Path $Root -Parent) '.git')))
function Start-Yeniden([switch]$Gizli) {
    $lnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'LoL Asistan\LoL Asistan.lnk'
    $kisayolBizim = $false
    if (-not $Gizli -and -not $GuncelleTest -and (Test-Path $lnk)) { try { $kisayolBizim = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk).Arguments -like "*$Root*" } catch { } }
    if ($kisayolBizim) { Start-Process $lnk; return }   # kısayoldan açılınca görev çubuğunda doğru simge görünür
    $a = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$(Join-Path $Root 'lol-app.ps1')`" -Bekle $PID"
    if ($Gizli) { $a += ' -Tepside' }; if ($MotorYok) { $a += ' -MotorYok' }; if ($GuncelleTest) { $a += ' -GuncelleTest' }
    Start-Process powershell -ArgumentList $a -WindowStyle Hidden -WorkingDirectory $Root
}
function Install-Guncelleme {
    $r = [string](& $GuncelleBetik -Kok $Root -Uygula)
    if ($r -like 'UYGULANDI*') { Write-AppLog "Güncelleme kuruldu: $r"; try { Set-Content (Join-Path $DataDir 'guncellendi.txt') ($r -replace '^UYGULANDI ', '') } catch { }; return $true }
    if ($r -ne 'YOK') { Write-AppLog "Güncelleme kurulamadı: $r" }
    $false
}
function Start-GuncelleKontrol {
    $st.SurumAt = Get-Date; $st.SurumBusy = $true
    Start-Bg { param($Betik, $Kok) [string](& $Betik -Kok $Kok) } @($GuncelleBetik, $Root) {
        param($r)
        $st.SurumBusy = $false
        if ([string]$r -ne $st.SurumSon) { $st.SurumSon = [string]$r; Write-AppLog "Güncelleme kontrolü: $r" }
        if ([string]$r -like 'HAZIR*') { $st.SurumHazir = [string]$r }
    }
}
if ($GuncelleAcik -and $Ayar.autoUpdate -and (Test-Path (Join-Path $DataDir 'guncelleme\hazir\surum.json')) -and (Install-Guncelleme)) {
    try { $mutex.ReleaseMutex() } catch { }; try { $mutex.Close() } catch { }
    Start-Yeniden -Gizli:$Tepside
    return
}

# --- Pencere ------------------------------------------------------------------------------------------
$win = [Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText((Join-Path $AppDir 'arayuz.xaml'), [Text.Encoding]::UTF8))
$ui = @{}
foreach ($n in 'Root', 'Logo', 'NavHome', 'NavMatches', 'PageMatches', 'MatchesBody', 'PageMatch', 'MatchBody', 'NavLive', 'NavChamps', 'NavSettings', 'LiveDot', 'PatchLbl', 'SearchBox', 'StatusDot', 'StatusText',
               'BtnMin', 'BtnMax', 'BtnClose', 'SearchPop', 'SearchPopBody', 'SearchList', 'PageHome', 'HomeBody', 'PageLive', 'LiveBody',
               'PageChamps', 'ChampsBody', 'PageChamp', 'ChampBody', 'NavAugs', 'PageAugs', 'AugsBody', 'NavComps', 'PageComps', 'CompsBody', 'NavGb', 'PageGb', 'GbBody', 'PageSettings', 'SettingsBody', 'Toast', 'ToastText', 'ProfBox', 'ProfName', 'ProfTag', 'ProfIcon') { $ui[$n] = $win.FindName($n) }
# Simge dosyasının adı bilerek 'ascendo.ico': Windows kısayol simgesini dosya yoluna göre hafızada tutar, eski yolda (ikon.ico) eski resmi göstermeyi sürdürür
$iconPath = Join-Path $Root 'ascendo.ico'
if (-not (Test-Path $iconPath)) { $iconPath = Join-Path $Root 'ikon.ico' }
if (Test-Path (Join-Path $AppDir 'logo.png')) { $ui.Logo.Source = New-Bmp (Join-Path $AppDir 'logo.png') }
# Simge bellekten okunur (dosya kilitlenmesin) ve tüm kareleriyle verilir: Windows görev çubuğu ve pencere için uygun boyu kendi seçer.
if (Test-Path $iconPath) { try { $icoMs = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($iconPath)); $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create($icoMs, [Windows.Media.Imaging.BitmapCreateOptions]::None, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad) } catch { Write-AppLog "Pencere simgesi yüklenemedi: $($_.Exception.Message)" } }
$ui.PatchLbl.Text = if ($Meta) { "Yama $($Meta['patch'])" } else { 'Veri yok' }

$st = @{ Page = 'PageHome'; Cred = $null; Ok = $false; Phase = ''; PollBusy = $false; PollAt = [datetime]::MinValue
         Profile = $null; ProfBusy = $false; ProfAt = [datetime]::MinValue; ProfErr = ''
         Live = $null; LiveBusy = $false; LiveAt = [datetime]::MinValue; SelSig = ''; LiveSig = ''
         ChampCid = 0; ChampLane = ''; ChampsLane = ''; Filter = ''; ToastUntil = [datetime]::MinValue
         TrayTip = $false; Quit = $false; EnginePids = @(); MainRole = ''; Prefetch = 'yok'; DdBusy = $false; UpdProc = $null; AbilBusy = @{}
         UpdAt = [datetime]::MinValue; YamaAt = [datetime]::MinValue; YamaInfo = $null; EngineRestart = $false; NavLock = $false; SearchHits = @(); UpdText = $null
         SurumAt = [datetime]::MinValue; SurumBusy = $false; SurumHazir = $null }   # ilk sürüm denetimi açılışta, sonra 3 saatte bir

function Get-LivePhase { if ($OyunOrnek) { 'InProgress' } elseif ($CanliOrnek) { 'ChampSelect' } else { $st.Phase } }
function Show-Toast([string]$Text, [int]$Sec = 3) { $ui.ToastText.Text = $Text; $ui.Toast.Visibility = 'Visible'; $st.ToastUntil = (Get-Date).AddSeconds($Sec) }

. (Join-Path $AppDir 'sayfalar.ps1')
. (Join-Path $AppDir 'koc.ps1')
. (Join-Path $AppDir 'mac.ps1')
. (Join-Path $AppDir 'takviye.ps1')
. (Join-Path $AppDir 'kompler.ps1')
. (Join-Path $AppDir 'geribildirim.ps1')
. (Join-Path $AppDir 'his.ps1')
# Yazi tipi dosyalari varsa (app\fontlar\*.ttf) pencere ve basliklar onu kullanir
$fontDir = Join-Path $AppDir 'fontlar'
if (@(Get-ChildItem $fontDir -Filter *.ttf -ErrorAction SilentlyContinue).Count) {
    try { $FontHead = New-Object Windows.Media.FontFamily ((New-Object Uri ($fontDir + '\')), ('./#' + (Get-Content (Join-Path $fontDir 'aile.txt') -ErrorAction Stop | Select-Object -First 1).Trim())); $win.FontFamily = $FontHead } catch { Write-AppLog "Yazı tipi yüklenemedi: $($_.Exception.Message)" }
}
function Update-ProfChip {
    $me = if ($st.Profile) { $st.Profile.Me } else { $null }
    if (-not $me) { $ui.ProfBox.Visibility = 'Collapsed'; return }
    $ui.ProfName.Text = [string]$me.gameName; $ui.ProfTag.Text = "#$($me.tagLine)"
    $bmp = New-Bmp (Get-ImgSrc 'profileicon' ([string]$me.profileIconId))
    if ($bmp) { $ib = New-Object Windows.Media.ImageBrush $bmp; $ib.Stretch = 'UniformToFill'; $ui.ProfIcon.Background = $ib }
    $ui.ProfBox.Visibility = 'Visible'
}
# Maç arşivi diskteyse istemci kapalıyken de koç kartı görünsün
foreach ($kv in @(@('Arsiv', 'index.json'), @('Lp', 'lp.json'))) {
    $f = Join-Path $DataDir (Join-Path 'arsiv' $kv[1])
    if (Test-Path $f) { try { $x = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; $st[$kv[0]] = @($x) } catch { } }
}
if ($ProfilOrnek) {
    $rj = { param($n) $f = Join-Path $ProfilOrnek $n; if (Test-Path $f) { $x = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; , $x } else { $null } }
    $hx = & $rj 'history.json'; $ax = & $rj 'arsiv\index.json'; $lx = & $rj 'arsiv\lp.json'
    $st.Profile = @{ Me = (& $rj 'me.json'); Rank = (& $rj 'ranked.json'); Hist = @{ games = @{ games = @($hx) } } }
    $st.Arsiv = @($ax); $st.Lp = @($lx)
}

function Show-Page([string]$Name) {
    foreach ($p in 'PageHome', 'PageMatches', 'PageMatch', 'PageLive', 'PageChamps', 'PageChamp', 'PageAugs', 'PageComps', 'PageGb', 'PageSettings') { $ui[$p].Visibility = $(if ($p -eq $Name) { 'Visible' } else { 'Collapsed' }) }
    $st.Page = $Name; $st.AnimNext = $true; $swPage = [Diagnostics.Stopwatch]::StartNew()
    $nav = @{ PageHome = 'NavHome'; PageMatches = 'NavMatches'; PageMatch = 'NavMatches'; PageLive = 'NavLive'; PageChamps = 'NavChamps'; PageChamp = 'NavChamps'; PageAugs = 'NavAugs'; PageComps = 'NavComps'; PageGb = 'NavGb'; PageSettings = 'NavSettings' }[$Name]
    if (-not $ui[$nav].IsChecked) { $st.NavLock = $true; $ui[$nav].IsChecked = $true; $st.NavLock = $false }
    try {
        switch ($Name) {
            'PageHome' { Render-Home }
            'PageMatches' { Render-Matches }
            'PageLive' { $st.SelSig = ''; $st.LiveSig = ''; Render-Live }
            'PageChamps' { Render-Champs }
            'PageAugs' { Render-Augs }
            'PageComps' { Render-Comps }
            'PageGb' { Render-Gb }
            'PageSettings' { Render-Settings }
        }
    } catch { Write-AppLog "$Name çizilemedi: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptName | Split-Path -Leaf):$($_.InvocationInfo.ScriptLineNumber)" }
    Update-ProfChip
    if ($HisTest) { Write-AppLog "HisTest: $Name çizimi $($swPage.ElapsedMilliseconds) ms" }
    if ($Name -ne 'PageHome') { Start-Giris $ui[$Name].Content 0 8 170 }   # sayfa geçişi kısa: tıklama gecikmiş hissettirmesin
    $ui[$Name].ScrollToTop()
}
$ui.NavHome.Add_Checked({ if (-not $st.NavLock) { Show-Page 'PageHome' } })
$ui.NavMatches.Add_Checked({ if (-not $st.NavLock) { Show-Page 'PageMatches' } })
$ui.NavLive.Add_Checked({ if (-not $st.NavLock) { Show-Page 'PageLive' } })
$ui.NavChamps.Add_Checked({ if (-not $st.NavLock) { Show-Page 'PageChamps' } })
if (-not $TakviyeListesi) { $ui.NavAugs.Visibility = 'Collapsed' }
$ui.NavAugs.Add_Checked({ if (-not $st.NavLock) { Show-Page 'PageAugs' } })
$ui.NavComps.Add_Checked({ if (-not $st.NavLock) { Show-Page 'PageComps' } })
$ui.NavGb.Add_Checked({ if (-not $st.NavLock) { Show-Page 'PageGb' } })
$ui.NavSettings.Add_Checked({ if (-not $st.NavLock) { Show-Page 'PageSettings' } })

# Pencere düğmeleri; büyütülünce kenarlar ekrandan taşmasın
$ui.BtnMin.Add_Click({ $win.WindowState = 'Minimized' })
$ui.BtnMax.Add_Click({ $win.WindowState = $(if ($win.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) })
$win.Add_StateChanged({
    $max = $win.WindowState -eq 'Maximized'
    $ui.Root.Margin = $(if ($max) { '7' } else { '0' }); $ui.Root.BorderThickness = $(if ($max) { '0' } else { '1' })
    $ui.BtnMax.Content = [string][char]$(if ($max) { 0xE923 } else { 0xE922 })
})
$ui.BtnClose.Add_Click({ Close-Main })

# Arama
$ui.SearchBox.Add_TextChanged({ Update-Search })
$ui.SearchBox.Add_KeyDown({
    if ($_.Key -eq 'Return') { $first = @($st.SearchHits)[0]; if ($first) { Open-Champ $first.Cid $first.Lane; $ui.SearchBox.Text = ''; $ui.SearchPop.IsOpen = $false } }
    elseif ($_.Key -eq 'Escape') { $ui.SearchBox.Text = ''; $ui.SearchPop.IsOpen = $false }
})
$ui.SearchBox.Add_GotKeyboardFocus({ if ($ui.SearchBox.Text) { Update-Search } })

# --- İstemci durumu: 2 sn'de bir (arka planda) --------------------------------------------------------
$PhaseTr = @{ None = 'Ana ekran'; Lobby = 'Lobide'; Matchmaking = 'Maç aranıyor'; ReadyCheck = 'Maç bulundu'; ChampSelect = 'Şampiyon seçimi'
              GameStart = 'Oyun açılıyor'; InProgress = 'Oyunda'; WaitingForStats = 'Oyun bitti'; PreEndOfGame = 'Oyun bitti'; EndOfGame = 'Oyun bitti'; Reconnect = 'Yeniden bağlan' }
$PollWork = {
    param($Root, $Cred)
    . (Join-Path $Root 'lcu-common.ps1')
    $c = $Cred
    foreach ($try in 1, 2) {
        if (-not $c) { $c = Get-LcuCredentials }
        if (-not $c) { return @{ Ok = $false } }
        try { return @{ Ok = $true; Cred = $c; Phase = [string](Invoke-Lcu $c 'GET' '/lol-gameflow/v1/gameflow-phase') } } catch { $c = $null }
    }
    @{ Ok = $false }
}
function Update-Status($R) {
    $st.PollBusy = $false
    $wasOk = $st.Ok; $oldPhase = $st.Phase
    $st.Ok = [bool]($R -and $R.Ok)
    if ($st.Ok) { $st.Cred = $R.Cred; $st.Phase = [string]$R.Phase } else { $st.Cred = $null; $st.Phase = '' }
    $ui.StatusDot.Fill = Get-Br $(if (-not $st.Ok) { $C.Muted } elseif ($st.Phase -in 'ChampSelect', 'InProgress') { $C.Win } else { $C.Accent })
    $ui.StatusText.Text = if (-not $st.Ok) { 'İstemci kapalı' } else { 'Bağlı · ' + $(if ($PhaseTr.ContainsKey($st.Phase)) { $PhaseTr[$st.Phase] } else { $st.Phase }) }
    $ui.LiveDot.Visibility = $(if ($st.Phase -in 'ChampSelect', 'InProgress') { 'Visible' } else { 'Collapsed' })
    if ($st.Ok -and -not $wasOk) { Start-Profile }
    if (-not $st.Ok -and $wasOk) { $st.Profile = $null; Update-ProfChip; if ($st.Page -eq 'PageHome') { Render-Home } }
    if ($st.Phase -ne $oldPhase) {
        if ($st.Phase -eq 'ChampSelect' -and $Ayar.autoLive -and $st.Page -ne 'PageLive') { Show-Page 'PageLive' }
        if ($oldPhase -in 'InProgress', 'WaitingForStats', 'PreEndOfGame' -and $st.Phase -in 'EndOfGame', 'None', 'Lobby') { $st.ProfAt = (Get-Date).AddSeconds(-50) }   # maç geçmişi birazdan yenilensin
        if ($st.Page -eq 'PageLive') { $st.SelSig = ''; $st.LiveSig = ''; Render-Live }
    }
}
function Start-Profile {
    if ($st.ProfBusy -or -not $st.Cred) { return }
    $st.ProfBusy = $true; $st.ProfAt = Get-Date
    Start-Bg {
        param($Root, $Cred)
        . (Join-Path $Root 'lcu-common.ps1')
        $o = @{ Me = $null; Rank = $null; Hist = $null; Arsiv = $null; Lp = $null }
        try { $o.Me = Invoke-Lcu $Cred 'GET' '/lol-summoner/v1/current-summoner' } catch { }
        try { $o.Rank = Invoke-Lcu $Cred 'GET' '/lol-ranked/v1/current-ranked-stats' } catch { }
        try { $o.Hist = Invoke-Lcu $Cred 'GET' '/lol-match-history/v1/products/lol/current-summoner/matches?begIndex=0&endIndex=19' } catch { }
        # Maç arşivi: yeni maçları diske yaz, sonra koç kartları için index'i oku
        try { & (Join-Path $Root 'lol-arsiv.ps1') *> $null } catch { }
        foreach ($kv in @(@('Arsiv', 'index.json'), @('Lp', 'lp.json'))) {
            $f = Join-Path $Root (Join-Path 'data\arsiv' $kv[1])
            if (Test-Path $f) { try { $x = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; $o[$kv[0]] = @($x) } catch { } }
        }
        $o
    } @($Root, $st.Cred) { param($r) $st.ProfBusy = $false; if ($r -and $r.Me) { $st.Profile = $r }; Update-ProfChip; if ($r -and $r.Arsiv) { $st.Arsiv = $r.Arsiv; $st.Lp = $r.Lp }; if ((Get-HomeSig) -ne $st.HomeSig) { if ($st.Page -eq 'PageHome') { Render-Home } elseif ($st.Page -eq 'PageMatches') { $st.HomeSig = Get-HomeSig; Render-Matches } } }
}

# --- Data Dragon: sürüm, Türkçe isimler, simgeler ----------------------------------------------------
function Start-DDragon {
    if ($st.DdBusy) { return }
    $st.DdBusy = $true
    Start-Bg {
        param($DdDir)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8; $wc.Headers['User-Agent'] = 'LoL-Asistan'
        try {
            $ver = [regex]::Match($wc.DownloadString('https://ddragon.leagueoflegends.com/api/versions.json'), '"([0-9.]+)"').Groups[1].Value
            if (-not $ver) { throw 'sürüm okunamadı' }
            $dir = Join-Path $DdDir $ver
            if (-not (Test-Path (Join-Path $dir 'summoner.json'))) {
                New-Item -ItemType Directory -Force $dir | Out-Null
                foreach ($f in 'champion.json', 'runesReforged.json', 'summoner.json') {
                    $t = $wc.DownloadString("https://ddragon.leagueoflegends.com/cdn/$ver/data/tr_TR/$f")
                    [IO.File]::WriteAllText((Join-Path $dir $f), $t, (New-Object Text.UTF8Encoding $false))
                }
            }
            [IO.File]::WriteAllText((Join-Path $DdDir 'surum.txt'), $ver)
            "tamam $ver"
        } catch { "hata: $($_.Exception.Message)" }
    } @($DdDir) {
        param($r)
        $st.DdBusy = $false
        Write-AppLog "Data Dragon: $r"
        $had = $DD.Ver
        if (Import-DDragon) { if ($DD.Ver -ne $had) { Invoke-Rerender }; Start-Prefetch }
    }
}
# Simgeleri bir kez indir (şampiyon, eşya, rün, büyü): sonra her şey diskten açılır
function Start-Prefetch {
    if ($st.Prefetch -ne 'yok' -or -not $DD.Ver) { return }
    $want = @{}
    foreach ($c in $DD.Champ.Values) { $want["champion|$($c.Id)"] = 1 }
    foreach ($b in $Builds.Values) {
        foreach ($slot in 'item1', 'item2', 'item3', 'item4', 'item5') { foreach ($x in @($b['items'][$slot]) | Select-Object -First 6) { if ($x) { $want["item|$($x['id'])"] = 1 } } }
        foreach ($x in @($b['boots']) | Select-Object -First 4) { if ($x) { $want["item|$($x['id'])"] = 1 } }
        foreach ($x in @($b['start']) | Select-Object -First 3) { foreach ($i in @($x['ids'])) { $want["item|$i"] = 1 } }
        foreach ($s in @($b['sets'])) { foreach ($i in @($s['core']) + @($s['start'])) { if ($i) { $want["item|$i"] = 1 } } }
    }
    foreach ($r in $DD.Rune.Values) { $want["rune|$($r.Icon)"] = 1 }
    foreach ($s in $DD.Style.Values) { $want["rune|$($s.Icon)"] = 1 }
    foreach ($s in $DD.Spell.Values) { $want["spell|$($s.Id)"] = 1 }
    if ($TftDb) {   # TFT komp sayfasının şampiyon ve özellik simgeleri
        foreach ($id in @($TftDb['sampiyon'].Keys)) { $want["tft-champion|$id"] = 1 }
        foreach ($id in @($TftDb['ozellik'].Keys)) { $want["tft-trait|$id"] = 1 }
    }
    foreach ($fn in 'StatModsAdaptiveForceIcon', 'StatModsAttackSpeedIcon', 'StatModsCDRScalingIcon', 'StatModsMovementSpeedIcon', 'StatModsHealthScalingIcon', 'StatModsHealthPlusIcon', 'StatModsTenacityIcon', 'StatModsArmorIcon', 'StatModsMagicResIcon.MagicResist_Fix') { $want["rune|perk-images/StatMods/$fn.png"] = 1 }
    $list = @()
    foreach ($k in $want.Keys) {
        $kind, $key = $k -split '\|', 2
        if ($kind -eq 'item' -and ($key -notmatch '^\d+$' -or $key -in '0', '9999')) { continue }   # 9999: bot yok
        $name = "$kind-$($key -creplace '[^A-Za-z0-9_.-]', '_')"; if (-not $name.EndsWith('.png')) { $name += '.png' }
        if (-not $ImgHave.Contains($name)) {
            $ver = if ($kind -like 'tft-*') { [string]$TftDb['dd'] } else { $DD.Ver }   # TFT kimlikleri verinin doğrulandığı sürüme ait
            $url = if ($kind -eq 'rune') { "https://ddragon.leagueoflegends.com/cdn/img/$key" } else { "https://ddragon.leagueoflegends.com/cdn/$ver/img/$kind/$key.png" }
            $list += , @($url, (Join-Path $ImgDir $name))
        }
    }
    if (-not $list.Count) { $st.Prefetch = 'bitti'; return }
    $st.Prefetch = 'iniyor'
    $parts = [Math]::Min(3, $list.Count); $st.PrefLeft = $parts; $st.PrefOk = 0; $st.PrefBad = 0; $st.PrefMiss = ''
    Write-AppLog "Simgeler indiriliyor: $($list.Count) ($parts kol)"
    for ($k = 0; $k -lt $parts; $k++) {
        $chunk = @(for ($i = $k; $i -lt $list.Count; $i += $parts) { , $list[$i] })
        Start-Bg {
            param($List)
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'LoL-Asistan'
            $ok = 0; $bad = 0; $miss = @()
            foreach ($p in $List) {
                try { $tmp = "$($p[1]).tmp"; $wc.DownloadFile($p[0], $tmp); Move-Item $tmp $p[1] -Force; $ok++ } catch { $bad++; $miss += $p[0] }
            }
            @{ Ok = $ok; Bad = $bad; Miss = ($miss | Select-Object -First 2) -join ', ' }
        } @(, $chunk) {
            param($r)
            foreach ($f in [IO.Directory]::GetFiles($ImgDir)) { [void]$ImgHave.Add([IO.Path]::GetFileName($f)) }
            if ($r) { $st.PrefOk += $r.Ok; $st.PrefBad += $r.Bad; if ($r.Miss) { $st.PrefMiss += " $($r.Miss)" } }
            $st.PrefLeft--
            if ($st.PrefLeft -le 0) { $st.Prefetch = 'bitti'; Write-AppLog "Simgeler indi: $($st.PrefOk) tamam, $($st.PrefBad) hata$($st.PrefMiss)" }
        }
    }
}
function Invoke-Rerender {
    switch ($st.Page) { 'PageHome' { Render-Home } 'PageMatches' { Render-Matches } 'PageMatch' { Render-Match } 'PageLive' { $st.SelSig = ''; $st.LiveSig = ''; Render-Live } 'PageChamps' { Render-Champs } 'PageChamp' { Render-Champ } 'PageAugs' { Render-Augs } 'PageComps' { Render-Comps } 'PageSettings' { Render-Settings } }
}

# --- Motorlar: asistan ve oyun içi panel ---------------------------------------------------------------
function Start-Engines {
    if ($MotorYok -or $Ekran -or $HisTest) { return }
    $procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine })
    foreach ($e in @(@{ F = 'lol-asistan.ps1'; Sta = ''; Log = 'asistan' }, @{ F = 'lol-overlay.ps1'; Sta = '-STA '; Log = 'panel' })) {
        if ($procs | Where-Object { $_.CommandLine -like "*$($e.F)*" }) { Write-AppLog "$($e.F) zaten çalışıyor."; continue }
        $path = Join-Path $Root $e.F
        $a = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden $($e.Sta)-File `"$path`" -ParentPid $PID"
        try {
            $p = Start-Process powershell -ArgumentList $a -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $DataDir "$($e.Log).log") -RedirectStandardError (Join-Path $DataDir "$($e.Log)-hata.log")
            $st.EnginePids += $p.Id
            Write-AppLog "$($e.F) başlatıldı (PID $($p.Id))."
        } catch { Write-AppLog "$($e.F) başlatılamadı: $($_.Exception.Message)" }
    }
}
function Stop-Engines { foreach ($p in $st.EnginePids) { try { Stop-Process -Id $p -Force -ErrorAction Stop } catch { } } }
$OemEnc = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
function Get-EngineLog([int]$Count = 8) {
    $f = Join-Path $DataDir 'asistan.log'
    if (-not (Test-Path $f)) { return @() }
    try {
        $fs = [IO.File]::Open($f, 'Open', 'Read', 'ReadWrite'); $sr = New-Object IO.StreamReader($fs, $OemEnc); $all = $sr.ReadToEnd(); $sr.Close()
        @($all -split "`r?`n" | Where-Object { $_ -match '^\[\d\d:\d\d:\d\d\] ' } | Select-Object -Last $Count)
    } catch { @() }
}

# --- Windows açılışı ---------------------------------------------------------------------------------
function Set-Autostart([bool]$On) {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    if ($On) {
        $exe = Join-Path $Root 'LoL Asistan.exe'
        $cmd = if (Test-Path $exe) { "`"$exe`" -Tepside" } else { "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$(Join-Path $Root 'lol-app.ps1')`" -Tepside" }
        Set-ItemProperty $key -Name 'LoL Asistan' -Value $cmd
    } else { Remove-ItemProperty $key -Name 'LoL Asistan' -ErrorAction SilentlyContinue }
}

# --- Tepsi simgesi -----------------------------------------------------------------------------------
$tray = $null
if (-not $Ekran) {
    $tray = New-Object Windows.Forms.NotifyIcon
    $tray.Icon = if (Test-Path $iconPath) { New-Object Drawing.Icon $iconPath, ([Windows.Forms.SystemInformation]::SmallIconSize) } else { [Drawing.SystemIcons]::Application }
    $tray.Text = 'Ascendo'
    $menu = New-Object Windows.Forms.ContextMenuStrip
    [void]$menu.Items.Add('Ascendo''yu aç', $null, { Show-Main })
    [void]$menu.Items.Add('Çıkış', $null, { Exit-App })
    $tray.ContextMenuStrip = $menu
    $tray.Add_DoubleClick({ Show-Main })
    $tray.Visible = $true
}
function Show-Main {
    $win.Show(); if ($win.WindowState -eq 'Minimized') { $win.WindowState = 'Normal' }
    $win.Activate() | Out-Null; $win.Topmost = $true; $win.Topmost = $false
}
function Close-Main {
    if ($Ayar.toTray -and $tray) {
        $win.Hide()
        if (-not $st.TrayTip) { $st.TrayTip = $true; $tray.ShowBalloonTip(3000, 'Ascendo arka planda', 'Otomatik kabul ve öneriler çalışmaya devam ediyor. Simgeye çift tıklayınca açılır.', 'Info') }
    } else { Exit-App }
}
function Exit-App {
    $st.Quit = $true
    Stop-Engines
    if ($tray) { $tray.Visible = $false; $tray.Dispose() }
    try { $Pool.Close() } catch { }
    [Windows.Application]::Current.Shutdown()
}
$win.Add_Closing({ if (-not $st.Quit) { $_.Cancel = $true; Close-Main } })

# --- Ana zamanlayıcı ---------------------------------------------------------------------------------
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    try {
        Step-Jobs
        if ($showEvt.WaitOne(0)) { Show-Main }
        $now = Get-Date
        if ($ui.Toast.Visibility -eq 'Visible' -and $now -gt $st.ToastUntil) { $ui.Toast.Visibility = 'Collapsed' }
        if (-not $st.PollBusy -and ($now - $st.PollAt).TotalSeconds -ge 2) { $st.PollBusy = $true; $st.PollAt = $now; Start-Bg $PollWork @($Root, $st.Cred) { param($r) Update-Status $r } }
        if ($st.Ok -and -not $st.ProfBusy -and ($now - $st.ProfAt).TotalSeconds -ge 60 -and $st.Phase -notin 'ChampSelect', 'InProgress') { Start-Profile }
        if ($st.Page -eq 'PageLive' -and $win.IsVisible) { Update-LiveTick }
        if ($st.UpdProc) { Update-UpdateProgress }
        if (-not $Ekran -and ($now - $st.YamaAt).TotalHours -ge 6) { $st.YamaAt = $now; Start-YamaCheck }
        if ($GuncelleAcik -and $Ayar.autoUpdate) {
            if (-not $st.SurumBusy -and -not $st.SurumHazir -and ($now - $st.SurumAt).TotalHours -ge 3) { Start-GuncelleKontrol }
            # Seçimde ya da maçtayken bölmeyiz; boşa çıkınca kurulur
            if ($st.SurumHazir -and $st.Phase -notin 'ReadyCheck', 'ChampSelect', 'GameStart', 'InProgress', 'Reconnect') {
                $st.SurumHazir = $null
                if (Install-Guncelleme) { $st.Yeniden = $true; $st.YenidenGizli = -not $win.IsVisible; Exit-App; return }
            }
        }
        if ($st.EngineRestart -and $st.Phase -notin 'ChampSelect', 'GameStart', 'InProgress') { $st.EngineRestart = $false; Stop-Engines; $st.EnginePids = @(); Start-Engines }
        if ($Ekran) { Step-Snapshot }
        if ($HisTest) { Step-HisTest }
    } catch { Write-AppLog "Zamanlayıcı hatası: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)" }
})

# --- Test: sayfa görüntüleri -----------------------------------------------------------------------------
$snap = @{ Step = 0; At = Get-Date; Start = Get-Date }
function Save-Shot([string]$Name, $Visual) {
    $Visual.UpdateLayout()
    $w = [Math]::Max(1, [int]$Visual.ActualWidth); $h = [Math]::Max(1, [int]$Visual.ActualHeight)
    $dv = New-Object Windows.Media.DrawingVisual; $ctx = $dv.RenderOpen()
    $ctx.DrawRectangle((Get-Br $C.Bg), $null, (New-Object Windows.Rect 0, 0, $w, $h))
    $ctx.DrawRectangle((New-Object Windows.Media.VisualBrush $Visual), $null, (New-Object Windows.Rect 0, 0, $w, $h)); $ctx.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $w, $h, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $bmp.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create((Join-Path $Ekran "$Name.png")); $enc.Save($fs); $fs.Close()
}
function Step-Snapshot {
    $now = Get-Date
    if ($snap.Step -eq 0) {
        $ready = $DD.Ver -and $st.Prefetch -eq 'bitti' -and -not $st.ProfBusy -and ($now - $snap.Start).TotalSeconds -ge 4
        if ($ready -or ($now - $snap.Start).TotalSeconds -ge 240) { $snap.Step = 1; $snap.At = $now; Show-Page 'PageHome' }
        return
    }
    if (($now - $snap.At).TotalSeconds -lt 1.5) { return }
    $snap.At = $now
    switch ($snap.Step) {
        1 { Save-Shot 'ana-sayfa' $win.Content; Save-Shot 'ana-sayfa-tam' $ui.HomeBody; Show-Page 'PageMatches' }
        2 { Save-Shot 'maclar' $win.Content; $ilk = @(Get-MacListe); if ($MacOrnek) { $ilk = @($ilk | Where-Object { [long]$_.id -eq $MacOrnek }) }; if ($ilk.Count) { Open-Mac ([long]$ilk[0].id) } }
        3 { Save-Shot 'mac' $win.Content; Save-Shot 'mac-tam' $ui.MatchBody; Show-Page 'PageLive' }
        4 {
            Save-Shot 'canli' $win.Content; Save-Shot 'canli-tam' $ui.LiveBody
            if ($CanliOrnek) {   # test kopyasında: aynı seçimi kilitlenmiş hâliyle de çiz
                $f = Join-Path $DataDir 'son-secim.json'; $t = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) -replace '"locked":\s*false', '"locked": true'
                [IO.File]::WriteAllText($f, $t, (New-Object Text.UTF8Encoding $false)); $st.SelSig = ''; Render-Live
            }
        }
        5 { if ($CanliOrnek) { Save-Shot 'canli-kilit-tam' $ui.LiveBody }; Show-Page 'PageChamps' }
        6 { Save-Shot 'sampiyonlar' $win.Content; Open-Champ 64 'jungle' }
        7 { Save-Shot 'sampiyon' $win.Content; Save-Shot 'sampiyon-tam' $ui.ChampBody; $st.AugMode = 'mayhem'; Show-Page 'PageAugs' }
        8 { Save-Shot 'takviye-aram' $win.Content; Save-Shot 'takviye-aram-tam' $ui.AugsBody; $st.AugMode = 'arena'; $st.AugRar = 'P'; Render-Augs }
        9 { Save-Shot 'takviye-arena-prizmatik' $win.Content; $st.AugRar = ''; Show-Page 'PageComps' }
        10 {
            if ($st.TftKuyruk) { return }   # satırlar parça parça çizilir: bitmesini bekle
            Save-Shot 'kompler' $win.Content; Save-Shot 'kompler-tam' $ui.CompsBody; $st.TftAra = 'jinx'; Render-Comps
        }
        11 { if ($st.TftKuyruk) { return }; Save-Shot 'kompler-arama' $win.Content; $st.TftAra = 'zzz'; Render-Comps }
        12 { Save-Shot 'kompler-bos' $win.Content; $st.TftAra = ''; $st.Gb.Metin = 'Seçim ekranında ban önerisine tıkladım, banlamadı. Normal oyundaydım.'; Show-Page 'PageGb' }
        13 { Save-Shot 'geribildirim' $win.Content; $st.Gb.Metin = ''; Show-Page 'PageSettings' }
        14 { Save-Shot 'ayarlar' $win.Content; Save-Shot 'ayarlar-tam' $ui.SettingsBody; $ui.SearchBox.Text = 'ka' }
        15 { Save-Shot 'arama' $ui.SearchPopBody; Write-AppLog 'Görüntüler kaydedildi.'; $st.Quit = $true; [Windows.Application]::Current.Shutdown() }
    }
    $snap.Step++
}

# --- Test: animasyon ve ses yolları ---------------------------------------------------------------------
$ht = @{ Step = 0; At = Get-Date; Start = Get-Date; Hata = 0; Bekle = 0 }
function Find-Gorsel($Root, [scriptblock]$Test) {
    $q = New-Object Collections.Queue; $q.Enqueue($Root)
    while ($q.Count) {
        $el = $q.Dequeue()
        if (& $Test $el) { return $el }
        if ($el -is [Windows.Media.Visual]) { for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($el); $i++) { $q.Enqueue([Windows.Media.VisualTreeHelper]::GetChild($el, $i)) } }
    }
    $null
}
function Step-HisTest {
    $now = Get-Date
    if (($now - $ht.At).TotalSeconds -lt 1.2) { return }
    $ht.At = $now
    if ($ht.Step -eq 0 -and (-not $st.SesHazir -or -not $DD.Ver)) {
        if (($now - $ht.Start).TotalSeconds -lt 60) { return }
        Write-AppLog "HisTest HATA: ses ya da veri hazır olmadı (ses=$($st.SesHazir))"; $st.Quit = $true; [Windows.Application]::Current.Shutdown(); return
    }
    if ($ht.Step -eq 2 -and $st.ChampQ -and $ht.Bekle -lt 5) { $ht.Bekle++; return }   # liste arka planda doluyor: bitmesini bekle (en çok 6 sn)
    try {
        switch ($ht.Step) {
            0 { [LaSes]::Build(0.0005); $wa = [Windows.SystemParameters]::WorkArea; Write-AppLog "HisTest: ses hazır, animasyon=$(Test-Anim), pencere=$([int]$win.ActualWidth)x$([int]$win.ActualHeight), çalışma alanı=$([int]$wa.Width)x$([int]$wa.Height), ana sayfa imzası=$($st.HomeSig)"; Show-Page 'PageHome' }
            1 { $st.SesSrc = $null; Invoke-SesUzerine $ui.NavChamps @(-0.9, 0.3); Invoke-SesTik $ui.NavChamps @(-0.9, 0.3); Show-Page 'PageChamps' }
            2 {
                if ($st.ChampQ) { throw "şampiyon listesi 7 sn içinde tamamlanmadı ($($st.ChampQ.Next) / $($st.ChampQ.Rows.Count))" }
                $ht.Satir = @($ui.ChampsBody.Children)[-1].Child.Children.Count - 1
                Write-AppLog "HisTest: şampiyon listesi tamam, $($ht.Satir) satır, $($st.ChampMs) ms"
                $row = Find-Gorsel $ui.ChampsBody { param($e) $e -is [Windows.Controls.Border] -and $e.Resources.Contains('hc') }
                if (-not $row) { throw 'üzerine gelinebilir satır bulunamadı' }
                foreach ($ev in [Windows.Input.Mouse]::MouseEnterEvent, [Windows.Input.Mouse]::MouseLeaveEvent) { $a = New-Object Windows.Input.MouseEventArgs ([Windows.Input.Mouse]::PrimaryDevice), 0; $a.RoutedEvent = $ev; $row.RaiseEvent($a) }
                Invoke-SesUzerine $row @(0.2, 0.5); Invoke-SesTik $row @(0.2, 0.5)
                Show-Page 'PageSettings'
            }
            3 {
                $cb = Find-Gorsel $ui.SettingsBody { param($e) $e -is [Windows.Controls.CheckBox] }
                if (-not $cb) { throw 'anahtar bulunamadı' }
                Invoke-SesUzerine $cb @(0.8, 0.4); Invoke-SesTik $cb @(0.8, 0.4)
                $t = New-Object Windows.Controls.CheckBox; $t.Style = $win.Resources['Switch']; $t.IsChecked = $true; $t.Add_Checked({ Start-Kay $this }); $t.Add_Unchecked({ Start-Kay $this }); [void]$ui.SettingsBody.Children.Add($t); $ht.Cb = $t
            }
            4 {   # açık gelen anahtar açılışta oynamamalı, tıklanınca oynamalı
                $knob = $ht.Cb.Template.FindName('K', $ht.Cb); $once = $knob.RenderTransform.HasAnimatedProperties
                $ht.Cb.IsChecked = $false; $sonra = $ht.Cb.Template.FindName('K', $ht.Cb).RenderTransform.HasAnimatedProperties
                Write-AppLog "HisTest: anahtar açılışta oynuyor=$once, tıklanınca oynuyor=$sonra"
                if ($once -or -not $sonra) { throw 'anahtar animasyonu beklenen gibi değil' }
            }
            5 { $ht.Cb.IsChecked = $true; Show-Page 'PageLive' }
            6 { $swc = [Diagnostics.Stopwatch]::StartNew(); Open-Champ 64 'jungle'; Write-AppLog "HisTest: şampiyon sayfası çizimi $($swc.ElapsedMilliseconds) ms, liste kuyruğu boş=$(-not $st.ChampQ)" }
            7 { Show-Page 'PageChamps'; Show-Page 'PageSettings'; Show-Page 'PageMatches'; $ht.MacMs = 0; foreach ($mg in @(Get-MacListe)) { $swm = [Diagnostics.Stopwatch]::StartNew(); Open-Mac ([long]$mg.id); $ht.MacMs = [Math]::Max([int]$ht.MacMs, [int]$swm.ElapsedMilliseconds) }; Write-AppLog "HisTest: $(@(Get-MacListe).Count) maç sayfası çizildi, en yavaşı $($ht.MacMs) ms"; Show-Page 'PageHome' }   # ikinci açılış süreleri (resimler bellekte)
            8 { Write-AppLog "HisTest tamam (hata: $($ht.Hata))"; $st.Quit = $true; if ($tray) { $tray.Visible = $false }; [Windows.Application]::Current.Shutdown() }
        }
    } catch { $ht.Hata++; Write-AppLog "HisTest HATA adım $($ht.Step): $($_.Exception.Message) @ $($_.InvocationInfo.ScriptName | Split-Path -Leaf):$($_.InvocationInfo.ScriptLineNumber)" }
    $ht.Step++
}

# --- Başlat --------------------------------------------------------------------------------------------
$app = New-Object Windows.Application
$app.ShutdownMode = 'OnExplicitShutdown'
$app.Add_DispatcherUnhandledException({ $ht.Hata++; Write-AppLog "Hata: $($_.Exception.Message)"; $_.Handled = $true })
[void](Import-DDragon)
Start-DDragon
if ($DD.Ver) { Start-Prefetch }
Start-Engines
Start-Ses
if ($Ayar.startWithWindows) { try { Set-Autostart $true } catch { } }
# Pencere ekranın çalışma alanına sığsın: ölçekli ekranda (ör. 1080p, %125) 830 yükseklik üstten taşıyor, alttan görev çubuğunun altına giriyordu
if (-not $Ekran) {
    $wa = [Windows.SystemParameters]::WorkArea
    $win.MinWidth = [Math]::Min($win.MinWidth, $wa.Width); $win.MinHeight = [Math]::Min($win.MinHeight, $wa.Height)
    $win.Width = [Math]::Max($win.MinWidth, [Math]::Min($win.Width, $wa.Width - 32)); $win.Height = [Math]::Max($win.MinHeight, [Math]::Min($win.Height, $wa.Height - 32))
}
if ($Ekran) { New-Item -ItemType Directory -Force $Ekran | Out-Null; $win.WindowStartupLocation = 'Manual'; $win.Left = -4000; $win.Top = 0; $win.ShowActivated = $false }
if ($HisTest) { $win.WindowStartupLocation = 'Manual'; $win.Left = -4000; $win.Top = 0; $win.ShowActivated = $false }
if (-not $Tepside -or $Ekran) { $win.Show() }
Show-Page 'PageHome'
$timer.Start()
Write-AppLog "Uygulama açıldı (sürüm $AppVer)."
$gt = Join-Path $DataDir 'guncellendi.txt'
if (Test-Path $gt) { try { Show-Toast "Ascendo $((Get-Content $gt -Raw).Trim()) sürümüne güncellendi" 5 } catch { }; Remove-Item $gt -ErrorAction SilentlyContinue }
[void]$app.Run()
try { $mutex.ReleaseMutex() } catch { }; try { $mutex.Close() } catch { }
if ($st.Yeniden) { Start-Yeniden -Gizli:([bool]$st.YenidenGizli) }
