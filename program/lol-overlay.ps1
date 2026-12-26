# LoL Asistan paneli
#  1) Şampiyon seçiminde League istemcisinin üstünde küçük kart:
#       Claude'un notu (data\claude-not.txt), asistanın ilk 3'ü ve rün (data\son-secim.json),
#       ormancıysan ilk tur rotası (data\orman-rota.json).
#     Sürükleyerek taşınır (yeri hatırlanır), ✕ bu seçim için gizler.
#  2) Oyunda, ormancıysan, ilk turu oyunun mini haritasının üstüne çizer (0:00 - 3:10).
#     Tıklamalar alttaki oyuna geçer. Oyun "Kenarlıksız" pencere modunda olmalı.
param(
    [string]$DataDir = (Join-Path $PSScriptRoot 'data'),
    [switch]$Demo,       # test: istemci şampiyon seçiminde olmasa da kartı göster
    [string]$Snapshot,   # test: kartın görüntüsünü bu PNG'ye kaydet ve çık
    [string]$MapSnapshot, # test: mini harita rotasını şematik harita üstüne çizip bu PNG'ye kaydet ve çık
    [string]$ScoutSnapshot, # test: oyuncu analizi penceresini bu PNG'ye kaydet ve çık
    [string]$MapDone = '',  # test: MapSnapshot'ta kesilmiş adımlar, ör. "0,4" (0'dan sayılır)
    [int]$MapStage = 1,    # test: MapSnapshot'ta kaçıncı tur
    [string]$LiveDir = '',  # test: oyunun canlı verisi yerine bu klasördeki json dosyaları okunur
    [switch]$AdviceTest,   # test: eşya/altın hesabını bir kez çalıştırıp yazdır ve çık
    [string]$TabSnapshot,  # test: -AdviceTest ile birlikte, Tab panelini bu PNG'ye kaydet
    [string]$TipSnapshot,  # test: ipucu penceresini bu PNG'ye kaydet ve çık
    [string]$MomentTest,   # test: öldürme/ölüm anı mantığını yazdır, iki görüntüyü bu klasöre kaydet ve çık
    [int]$ParentPid = 0    # başlatıcı: bu süreç kapanınca panel de kapanır
)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
. (Join-Path $PSScriptRoot 'lcu-common.ps1')
. (Join-Path $PSScriptRoot 'lol-items.ps1')

if (-not ('OvlW32' -as [type])) {
    Add-Type @'
using System; using System.Runtime.InteropServices;
public static class OvlW32 {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vKey);
}
'@
}

$noteFile  = Join-Path $DataDir 'claude-not.txt'
# Uygulama ayarları (data\ayarlar.json, LoL Asistan uygulamasından): kapatılan özellik çalışmaz
$AyarFile = Join-Path $DataDir 'ayarlar.json'
$script:AyarObj = $null; $script:AyarT = [datetime]::MinValue; $script:AyarTry = [datetime]::MinValue
function Get-Ayar([string]$Key) {
    if (((Get-Date) - $script:AyarTry).TotalSeconds -ge 2) {
        $script:AyarTry = Get-Date
        try {
            if (Test-Path $AyarFile) {
                $t = (Get-Item $AyarFile).LastWriteTime
                if ($t -ne $script:AyarT) { $script:AyarT = $t; $script:AyarObj = [IO.File]::ReadAllText($AyarFile, [Text.Encoding]::UTF8) | ConvertFrom-Json }
            } else { $script:AyarObj = $null }
        } catch { }
    }
    if ($script:AyarObj -and $null -ne $script:AyarObj.$Key) { return [bool]$script:AyarObj.$Key }
    $true
}
$selFile   = Join-Path $DataDir 'son-secim.json'
$routeFile = Join-Path $DataDir 'orman-rota.json'
$planFile  = Join-Path $DataDir 'esya-plan.json'
$scoutFile = Join-Path $DataDir 'oyuncu-analiz.json'
$posFile   = Join-Path $DataDir 'overlay-pos.json'
$mmFile    = Join-Path $DataDir 'minimap.json'
$tr        = [Globalization.CultureInfo]'tr-TR'
$RolTr     = @{ top = 'Üst'; jungle = 'Orman'; middle = 'Orta'; bottom = 'Alt'; support = 'Destek' }
$ItemsOk   = Initialize-ItemData $DataDir

function Write-OvlLog([string]$m) { Write-Host "[$(Get-Date -Format HH:mm:ss)] $m" }
function Read-JsonFile([string]$p) { [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) | ConvertFrom-Json }

# --- Oyun ayarları: pencere modu ve mini harita boyutu --------------------------------------------
$GameCfg = @{ WindowMode = -1; MinimapScale = 1.0; GlobalScale = 0.0; Path = ''; Stamp = ''; Dirs = @() }
function Read-GameCfg {
    try {
        # Kurulum klasörü bir kez bulununca saklanır: süreç sorgusu yavaş (yaklaşık 0,3 sn) ve bu işlev 30 saniyede bir çalışır
        $dirs = @($GameCfg.Dirs)
        if (-not $dirs.Count) {
        foreach ($n in 'LeagueClientUx.exe', 'League of Legends.exe') {
            $pr = Get-CimInstance Win32_Process -Filter "name='$n'" -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($pr -and $pr.ExecutablePath) {
                $d = Split-Path $pr.ExecutablePath -Parent
                if ($n -eq 'League of Legends.exe') { $d = Split-Path $d -Parent }   # ...\League of Legends\Game\ → bir üst
                $dirs += $d
            }
        }
        $surectenGeldi = $dirs.Count -gt 0
        $dirs += 'C:\Riot Games\League of Legends', 'D:\Riot Games\League of Legends'
        $dirs = @($dirs | Where-Object { $_ -and [IO.Directory]::Exists($_) } | Select-Object -Unique)   # olmayan sürücü hata yazdırmasın
        if ($surectenGeldi) { $GameCfg.Dirs = $dirs }
        }
        $cfgPath = $dirs | ForEach-Object { [IO.Path]::Combine($_, 'Config\game.cfg') } | Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
        $psPath = $dirs | ForEach-Object { [IO.Path]::Combine($_, 'Config\PersistedSettings.json') } | Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
        $stamp = (@($cfgPath, $psPath) | Where-Object { $_ } | ForEach-Object { "$_|" + [IO.File]::GetLastWriteTimeUtc($_).Ticks }) -join ';'
        if (-not $stamp -or $stamp -eq $GameCfg.Stamp) { return }   # dosyalar değişmediyse yeniden okuma
        $inv = [Globalization.CultureInfo]::InvariantCulture
        $v = @{}
        # Hesaba bağlı ayarlar (istemci bunları oyuna aktarır). game.cfg henüz yoksa ya da değer orada yoksa ölçekler buradan gelir.
        if ($psPath) {
            try {
                $j = Get-Content -LiteralPath $psPath -Raw -Encoding UTF8 | ConvertFrom-Json
                $gf = @($j.files | Where-Object { $_.name -eq 'Game.cfg' })[0]
                $hud = @($gf.sections | Where-Object { $_.name -eq 'HUD' })[0]
                foreach ($s in @($hud.settings)) { if ($s.name -in 'MinimapScale', 'GlobalScale') { $v[[string]$s.name] = [double]::Parse([string]$s.value, $inv) } }
            } catch { }
        }
        # Oyunun kendi dosyası varsa o geçerlidir (pencere modu yalnızca orada yazar)
        if ($cfgPath) {
            $GameCfg.Path = $cfgPath
            foreach ($line in [IO.File]::ReadAllLines($cfgPath)) {
                if ($line -match '^WindowMode=(\d+)') { $GameCfg.WindowMode = [int]$Matches[1] }
                if ($line -match '^MinimapScale=([\d.]+)') { $v['MinimapScale'] = [double]::Parse($Matches[1], $inv) }
                if ($line -match '^GlobalScale=([\d.]+)') { $v['GlobalScale'] = [double]::Parse($Matches[1], $inv) }
            }
        }
        foreach ($k in 'MinimapScale', 'GlobalScale') { if ($v.ContainsKey($k)) { $GameCfg[$k] = $v[$k] } }
        $GameCfg.Stamp = $stamp
    } catch { }
}
Read-GameCfg
# Arayüz ölçeği: işaretler 0'da ölçüldü; daha büyük arayüzde aynı orana göre büyür (yaklaşık)
function Get-HudK { 1.0 + 0.5 * [double]$GameCfg.GlobalScale }
# Mini harita yeri: oyun penceresinin sağ alt köşesine göre. data\minimap.json ile düzeltilebilir.
$MM = $null
if (Test-Path $mmFile) { try { $MM = Read-JsonFile $mmFile } catch { } }
function Get-MinimapGeom([int]$GameH) {
    if ($MM) { return @{ Size = [double]$MM.size; Right = [double]$MM.right; Bottom = [double]$MM.bottom } }
    @{ Size = [Math]::Round($GameH * (0.2 + 0.0633 * $GameCfg.MinimapScale)); Right = 0; Bottom = 0 }
}

# --- Seçim kartı ----------------------------------------------------------------------------------
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Ascendo Paneli" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" FontFamily="Segoe UI">
  <Border x:Name="Card" CornerRadius="6" Background="#E60A1014" BorderBrush="#C8AA6E" BorderThickness="1"
          Padding="12,8,12,10" MinWidth="280" MaxWidth="380" Cursor="SizeAll">
    <StackPanel>
      <DockPanel>
        <TextBlock x:Name="CloseBtn" DockPanel.Dock="Right" Text="✕" Foreground="#8A8A8A" FontSize="13"
                   Cursor="Hand" Margin="10,0,0,0" ToolTip="Bu seçim için gizle"/>
        <TextBlock x:Name="Header" Text="ASCENDO" Foreground="#C8AA6E" FontWeight="Bold" FontSize="12"/>
      </DockPanel>
      <TextBlock x:Name="Note" Foreground="#F0E6D2" FontSize="15" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,5,0,0"/>
      <StackPanel x:Name="BanBox" Margin="0,6,0,0" Visibility="Collapsed">
        <TextBlock x:Name="BanHead" Foreground="#E84057" FontSize="11" FontWeight="Bold" Text="BAN: tıkla, banlasın"/>
        <WrapPanel x:Name="BanList" Margin="0,3,0,0"/>
        <TextBlock x:Name="BanMsg" Foreground="#A09B8C" FontSize="11" TextWrapping="Wrap"/>
      </StackPanel>
      <TextBlock x:Name="Hover" Foreground="#F0E6D2" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,0"/>
      <TextBlock x:Name="Recs" Foreground="#A09B8C" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,0"/>
      <TextBlock x:Name="Rune" Foreground="#0AC8B9" FontSize="12" TextWrapping="Wrap" Margin="0,4,0,0"/>
      <TextBlock x:Name="Items" Foreground="#F0E6D2" FontSize="12" TextWrapping="Wrap" Margin="0,4,0,0"/>
      <TextBlock x:Name="ItemWhy" Foreground="#A09B8C" FontSize="11" TextWrapping="Wrap" Margin="0,1,0,0"/>
      <TextBlock x:Name="Route" Foreground="#C8AA6E" FontSize="12" TextWrapping="Wrap" Margin="0,4,0,0"/>
      <TextBlock x:Name="Warn" Foreground="#FF9F43" FontSize="12" TextWrapping="Wrap" Margin="0,2,0,0"/>
    </StackPanel>
  </Border>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'Card', 'CloseBtn', 'Header', 'Note', 'BanBox', 'BanHead', 'BanList', 'BanMsg', 'Hover', 'Recs', 'Rune', 'Items', 'ItemWhy', 'Route', 'Warn') { $ui[$n] = $win.FindName($n) }

# --- Mini harita rotası (oyun içi) -----------------------------------------------------------------
$HeadH = 140
[xml]$mapXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="LoL Rota" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize" FontFamily="Segoe UI">
  <Grid x:Name="Root">
    <Grid.RowDefinitions><RowDefinition x:Name="HeadRow" Height="140"/><RowDefinition Height="*"/></Grid.RowDefinitions>
    <Border Grid.Row="0" VerticalAlignment="Bottom" Background="#D90A1014" BorderBrush="#C8AA6E" BorderThickness="1"
            CornerRadius="4" Padding="7,3" Margin="0,0,0,4">
      <StackPanel>
        <TextBlock x:Name="MapTitle" Foreground="#F0E6D2" FontWeight="SemiBold" FontSize="12" TextWrapping="Wrap"/>
        <TextBlock x:Name="MapWarn" Foreground="#FF9F43" FontSize="11" TextWrapping="Wrap"/>
        <TextBlock x:Name="MapGold" FontSize="11" TextWrapping="Wrap" Margin="0,2,0,0" Visibility="Collapsed"/>
      </StackPanel>
    </Border>
    <Canvas x:Name="MapCanvas" Grid.Row="1"/>
  </Grid>
</Window>
'@
$mapWin = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $mapXaml))
$mui = @{}
foreach ($n in 'Root', 'MapTitle', 'MapWarn', 'MapGold', 'MapCanvas') { $mui[$n] = $mapWin.FindName($n) }

# --- Yükleme ekranı oyuncu analizi (lol-scout.ps1 yazar) --------------------------------------------
[xml]$scoutXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="LoL Analiz" WindowStyle="None" AllowsTransparency="True" Background="Transparent" SizeToContent="WidthAndHeight"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize" FontFamily="Segoe UI">
  <Border Background="#E60A1014" BorderBrush="#C8AA6E" BorderThickness="1" CornerRadius="6" Padding="10,6,10,8">
    <StackPanel>
      <DockPanel>
        <TextBlock x:Name="SClose" DockPanel.Dock="Right" Text="✕" Visibility="Collapsed"/>
        <TextBlock x:Name="SHeader" Foreground="#C8AA6E" FontWeight="Bold" FontSize="12"/>
      </DockPanel>
      <TextBlock x:Name="SClaude" Foreground="#C8AA6E" FontSize="12" TextWrapping="Wrap" MaxWidth="560" Margin="0,3,0,2"/>
      <TextBlock x:Name="SNotes" Foreground="#F0E6D2" FontSize="12" TextWrapping="Wrap" MaxWidth="560" Margin="0,3,0,5"/>
      <Grid x:Name="SGrid"/>
    </StackPanel>
  </Border>
</Window>
"@
$scWin = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $scoutXaml))
$sui = @{}
foreach ($n in 'SClose', 'SHeader', 'SClaude', 'SNotes', 'SGrid') { $sui[$n] = $scWin.FindName($n) }
$RankCol = @('#8C8C8C', '#A0715E', '#B4C2C9', '#E0B24F', '#4FB7A8', '#3FBF6F', '#7A8CFF', '#B05CFF', '#E84057', '#F4C874')
$WeakTag = 'Şampiyonda yeni|mağlubiyet|Rolü dışında'

function Add-ScoutCell([int]$Row, [int]$Col, $Parts, [switch]$Bold) {
    # $Parts: @(@(metin, renk), ...)
    $tb = New-Object Windows.Controls.TextBlock
    $tb.FontSize = 12; $tb.Margin = New-Object Windows.Thickness 0, 1, 12, 1
    if ($Bold) { $tb.FontWeight = [Windows.FontWeights]::SemiBold }
    $first = $true
    foreach ($pt in $Parts) {
        if (-not $first) { $sep = New-Object Windows.Documents.Run ' · '; $sep.Foreground = New-Brush '#5B5A56'; $tb.Inlines.Add($sep) }
        $run = New-Object Windows.Documents.Run ([string]$pt[0]); $run.Foreground = New-Brush ([string]$pt[1]); $tb.Inlines.Add($run); $first = $false
    }
    [Windows.Controls.Grid]::SetRow($tb, $Row); [Windows.Controls.Grid]::SetColumn($tb, $Col)
    [void]$sui.SGrid.Children.Add($tb)
}

function Show-Scout($J) {
    $g = $sui.SGrid; $g.Children.Clear(); $g.RowDefinitions.Clear(); $g.ColumnDefinitions.Clear()
    foreach ($i in 1..5) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = [Windows.GridLength]::Auto; $g.ColumnDefinitions.Add($cd) }
    $done = [int]$J.histDone; $tot = [int]$J.total
    $sui.SHeader.Text = 'OYUNCU ANALİZİ' + $(if ($done -lt $tot) { "  ·  maç geçmişleri $done/$tot…" } else { '' })
    $sui.SNotes.Text = (@($J.notes) -join "`n")
    $sui.SNotes.Visibility = if (@($J.notes).Count) { 'Visible' } else { 'Collapsed' }
    $r = 0
    $secs = @(
        @{ T = 'RAKİP'; C = '#E84057'; Enemy = $true;  L = @($J.players | Where-Object { $_.team -ne $J.myTeam }) },
        @{ T = 'TAKIMIN'; C = '#4A9EFF'; Enemy = $false; L = @($J.players | Where-Object { $_.team -eq $J.myTeam }) })
    foreach ($sec in $secs) {
        $g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition)); Add-ScoutCell $r 0 @(, @($sec.T, $sec.C)) -Bold; $r++
        foreach ($p in $sec.L) {
            $g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition))
            Add-ScoutCell $r 0 @(, @(([string]$p.champ + $(if ($p.me) { ' (sen)' } else { '' })), '#F0E6D2')) -Bold
            $rc = if ([int]$p.rankScore -ge 0) { $RankCol[[Math]::Min(9, [int][Math]::Floor([int]$p.rankScore / 4))] } else { '#8C8C8C' }
            Add-ScoutCell $r 1 @(, @([string]$p.rank, $rc))
            $cg = if (-not $p.hist) { '…' } else { "$($p.champGames) maç" + $(if ($p.champWr -ne $null) { " %$($p.champWr)" } else { '' }) + $(if ($p.champKda -ne $null) { " KDA $($p.champKda)" } else { '' }) }
            Add-ScoutCell $r 2 @(@($cg, '#A09B8C'), @("$([int]([int]$p.mastery / 1000))k", '#A09B8C'))
            $parts = @()
            foreach ($t in @($p.tags)) {
                $isWeak = $t -match $WeakTag
                # Rakipte zayıflık yeşil (fırsat), güç turuncu (dikkat); takımında tersi
                $col = if ($sec.Enemy) { if ($isWeak) { '#3FD68F' } else { '#FF9F43' } } else { if ($isWeak) { '#FF9F43' } else { '#3FD68F' } }
                $parts += , @([string]$t, $col)
            }
            if ($p.premade) { $parts += , @([string]$p.premade, '#C8AA6E') }
            if ($parts.Count) { Add-ScoutCell $r 3 $parts }
            $r++
        }
    }
}

function Update-Scout([IntPtr]$G) {
    # Sol üst: yükleme ekranında ve ilk 60 sn tam tablo; sonra sadece yeni bir not gelince 30 sn. Tıklamalar hep oyuna geçer.
    $note = ''; $nt = [datetime]::MinValue
    if (Test-Path $noteFile) {
        $nt = (Get-Item $noteFile).LastWriteTime
        if ($nt -ge $st.GameStart.AddMinutes(-15)) { $note = ([IO.File]::ReadAllText($noteFile, [Text.Encoding]::UTF8)).Trim() }
    }
    if ($note -and $nt -ne $st.NoteStamp) { $st.NoteStamp = $nt; $st.NoteAt = Get-Date; $st.ScoutHidden = $false }   # yeni not gelince pencere yeniden açılır
    # Pencere tıklanamadığı için kendi kapanır: tablo ilk 60 saniye, yeni bir not 30 saniye görünür; sonra ekran boş kalır
    if ($st.GameTime -ge 60) { if (-not $note -or -not $st.NoteAt -or ((Get-Date) - $st.NoteAt).TotalSeconds -gt 30) { if ($scWin.IsVisible) { $scWin.Hide() }; return } }
    $t = [datetime]::MinValue
    $hasScout = Test-Path $scoutFile
    if ($hasScout) { $t = (Get-Item $scoutFile).LastWriteTime; $hasScout = $t -ge $st.GameStart }
    $ok = ($hasScout -or $note) -and -not $st.ScoutHidden -and $G -ne [IntPtr]::Zero -and
          [OvlW32]::GetForegroundWindow() -eq $G -and -not [OvlW32]::IsIconic($G)
    if (-not $ok) { if ($scWin.IsVisible) { $scWin.Hide() }; return }
    if ($hasScout -and $t -ne $st.ScoutStamp) {
        $st.ScoutStamp = $t
        try { Show-Scout (Read-JsonFile $scoutFile) } catch { }
    }
    if (-not $hasScout) { $sui.SNotes.Visibility = 'Collapsed'; $sui.SGrid.Children.Clear() }
    $compact = $st.GameTime -ge 60
    $sui.SClaude.Text = $note
    $sui.SClaude.Visibility = if ($note) { 'Visible' } else { 'Collapsed' }
    $sui.SGrid.Visibility = if ($compact) { 'Collapsed' } else { 'Visible' }
    if ($compact) { $sui.SHeader.Text = 'ASCENDO  ·  maç notları' }
    $r = New-Object OvlW32+RECT
    if ([OvlW32]::GetWindowRect($G, [ref]$r)) { $scWin.Left = $r.L + 14; $scWin.Top = $r.T + 14 }
    if (-not $scWin.IsVisible) { $scWin.Show() }
}

function Start-Scout {
    $st.GameStart = (Get-Date).AddSeconds(-2); $st.ScoutHidden = $false; $st.ScoutStamp = [datetime]::MinValue
    $args1 = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'lol-scout.ps1')`" -DataDir `"$DataDir`""
    try { Start-Process powershell -ArgumentList $args1 -WindowStyle Hidden; Write-OvlLog 'Maç başladı: oyuncu analizi çalışıyor (sol üstte görünecek).' } catch { Write-OvlLog "Oyuncu analizi başlatılamadı: $($_.Exception.Message)" }
}

# Kamp yerleri (oyun birimi, mavi takım). Kırmızı takımınki haritanın merkezine göre aynası.
$MapW = 14870.0; $MapH = 14980.0
$Camps = @{ blue = @(3821, 8101); gromp = @(2288, 8448); wolves = @(3783, 6495); raptors = @(6823, 5508); red = @(7765, 4020); krugs = @(8482, 2705) }
$AbsPts = @{ scuttleTop = @(4400, 9600); scuttleBot = @(10500, 5160); gankTop = @(2770, 12680); gankBot = @(12100, 2300) }
$CampTr = @{ blue = 'Mavi'; gromp = 'Kurbağa'; wolves = 'Kurtlar'; raptors = 'Kuşlar'; red = 'Kırmızı'; krugs = 'Krug'
             scuttleTop = 'Üst yengeç'; scuttleBot = 'Alt yengeç'; gankTop = 'Üst gank'; gankBot = 'Alt gank' }
$SideSwap = @{ blue = 'red'; red = 'blue'; gromp = 'krugs'; krugs = 'gromp'; wolves = 'raptors'; raptors = 'wolves' }

function New-Brush([string]$hex) { $b = New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($hex)); $b.Freeze(); $b }
$BrLine = New-Brush '#FF0AC8B9'; $BrShadow = New-Brush '#B0000000'; $BrCamp = New-Brush '#FFC8AA6E'
$BrStart = New-Brush '#FF3DDC84'; $BrEnd = New-Brush '#FFFF9F43'; $BrDark = New-Brush '#FF0A1014'; $BrMarkBg = New-Brush '#E60A1014'

function Get-CampPx([string]$Key, [string]$Side, [double]$S) {
    if ($AbsPts.ContainsKey($Key)) { $p = $AbsPts[$Key] }
    else { $p = $Camps[$Key]; if ($Side -eq 'CHAOS') { $p = @(($MapW - $p[0]), ($MapH - $p[1])) } }
    New-Object Windows.Point (($p[0] / $MapW) * $S), ((1 - $p[1] / $MapH) * $S)
}
function Add-Shape($el, [double]$x, [double]$y) { [Windows.Controls.Canvas]::SetLeft($el, $x); [Windows.Controls.Canvas]::SetTop($el, $y); [void]$mui.MapCanvas.Children.Add($el) }
function Add-Line([Windows.Point]$a, [Windows.Point]$b, $brush, [double]$th) {
    $l = New-Object Windows.Shapes.Line
    $l.X1 = $a.X; $l.Y1 = $a.Y; $l.X2 = $b.X; $l.Y2 = $b.Y; $l.Stroke = $brush; $l.StrokeThickness = $th
    $l.StrokeStartLineCap = 'Round'; $l.StrokeEndLineCap = 'Round'
    [void]$mui.MapCanvas.Children.Add($l)
}
function Add-Arrow([Windows.Point]$a, [Windows.Point]$b, [double]$sz) {
    $dx = $b.X - $a.X; $dy = $b.Y - $a.Y; $len = [Math]::Sqrt($dx * $dx + $dy * $dy); if ($len -lt 1) { return }
    $ux = $dx / $len; $uy = $dy / $len; $mx = $a.X + $dx * 0.55; $my = $a.Y + $dy * 0.55
    $pg = New-Object Windows.Shapes.Polygon
    $pts = New-Object Windows.Media.PointCollection
    $pts.Add((New-Object Windows.Point ($mx + $ux * $sz), ($my + $uy * $sz)))
    $pts.Add((New-Object Windows.Point ($mx - $ux * $sz * 0.8 + $uy * $sz * 0.8), ($my - $uy * $sz * 0.8 - $ux * $sz * 0.8)))
    $pts.Add((New-Object Windows.Point ($mx - $ux * $sz * 0.8 - $uy * $sz * 0.8), ($my - $uy * $sz * 0.8 + $ux * $sz * 0.8)))
    $pg.Points = $pts; $pg.Fill = $BrLine
    [void]$mui.MapCanvas.Children.Add($pg)
}
function Add-Marker([Windows.Point]$p, [string]$label, $fill, [double]$r) {
    $e = New-Object Windows.Shapes.Ellipse
    # Küçük koyu daire, renkli ince halka ve renkli rakam: haritayı kapatmadan okunur
    $e.Width = 2 * $r; $e.Height = 2 * $r; $e.Fill = $BrMarkBg; $e.Stroke = $fill; $e.StrokeThickness = 1.3
    Add-Shape $e ($p.X - $r) ($p.Y - $r)
    $t = New-Object Windows.Controls.TextBlock
    $fs = [Math]::Max(8, $r * 1.25)
    $t.Text = $label; $t.Width = 2 * $r; $t.Height = 2 * $r; $t.TextAlignment = 'Center'; $t.FontWeight = 'Bold'; $t.FontSize = $fs
    $t.LineHeight = 2 * $r; $t.LineStackingStrategy = 'BlockLineHeight'
    $t.Foreground = $fill
    Add-Shape $t ($p.X - $r) ($p.Y - $r - $fs * 0.12)
}

# Sonraki turların sırası (seçimde belirlenen ilk turdan sabit kural): küçük kamplar 2:15'te, buff'lar 5:00'te
# geri geldiği için önce küçük kamplar ilk turdaki sırayla, sonra buff'lar. Maç içi duruma göre değişmez.
function Get-RotationSteps([string[]]$Steps) {
    $camps = @($Steps | Where-Object { $Camps.ContainsKey($_) })
    @($camps | Where-Object { $_ -notin 'red', 'blue' }) + @($camps | Where-Object { $_ -in 'red', 'blue' })
}
# Bu maçta çizilecek adımlar: rota başka taraf için planlandıysa aynı kanattaki kamplara çevrilir
function Get-LiveSteps($Route, [string]$Side, [int]$Stage) {
    $steps = @($Route.steps | ForEach-Object { [string]$_ })
    if ($Route.side -and $Side -and $Route.side -ne $Side) { $steps = @($steps | ForEach-Object { if ($SideSwap.ContainsKey($_)) { $SideSwap[$_] } else { $_ } }) }
    if ($Stage -ge 2) { $steps = @(Get-RotationSteps $steps) }
    $steps
}
# Gank adımı: kendisinden sonraki bir kamp kesildiyse geçilmiş sayılır
function Test-StepDone([string[]]$Steps, [int]$i, [int[]]$DoneIdx) {
    if ($DoneIdx -contains $i) { return $true }
    if ($Steps[$i] -like 'gank*') { return [bool]@($DoneIdx | Where-Object { $_ -gt $i }).Count }
    $false
}

function Show-RouteOnMap($Route, [string]$Side, [double]$S, [switch]$Schematic, [int[]]$DoneIdx = @(), [int]$Stage = 1, [switch]$KeepHeader) {
    $mui.MapCanvas.Children.Clear()
    $mui.MapCanvas.Width = $S; $mui.MapCanvas.Height = $S
    $mapWin.Width = $S; $mapWin.Height = $S + $HeadH
    if ($Schematic) {
        # Sadece test görüntüsü için: koyu kare, koridorlar ve nehir
        $bg = New-Object Windows.Shapes.Rectangle; $bg.Width = $S; $bg.Height = $S; $bg.Fill = (New-Brush '#FF1B2A22'); Add-Shape $bg 0 0
        $g = New-Brush '#FF55606A'
        Add-Line (New-Object Windows.Point (0.07 * $S), (0.93 * $S)) (New-Object Windows.Point (0.07 * $S), (0.07 * $S)) $g 6
        Add-Line (New-Object Windows.Point (0.07 * $S), (0.07 * $S)) (New-Object Windows.Point (0.93 * $S), (0.07 * $S)) $g 6
        Add-Line (New-Object Windows.Point (0.07 * $S), (0.93 * $S)) (New-Object Windows.Point (0.93 * $S), (0.93 * $S)) $g 6
        Add-Line (New-Object Windows.Point (0.93 * $S), (0.93 * $S)) (New-Object Windows.Point (0.93 * $S), (0.07 * $S)) $g 6
        Add-Line (New-Object Windows.Point (0.1 * $S), (0.9 * $S)) (New-Object Windows.Point (0.9 * $S), (0.1 * $S)) $g 6
        Add-Line (New-Object Windows.Point (0.15 * $S), (0.15 * $S)) (New-Object Windows.Point (0.85 * $S), (0.85 * $S)) (New-Brush '#FF2E5C7A') 10
        foreach ($k in $Camps.Keys) { foreach ($sd in 'ORDER', 'CHAOS') { $p = Get-CampPx $k $sd $S; $d = New-Object Windows.Shapes.Ellipse; $d.Width = 6; $d.Height = 6; $d.Fill = $g; Add-Shape $d ($p.X - 3) ($p.Y - 3) } }
    }
    $all = @(Get-LiveSteps $Route $Side $Stage)
    # Kesilen kamplar haritadan kalkar (altındaki oyunun kendi sayacı görünsün); numaralar aynı kalır
    $total = @($all | Where-Object { $_ -notlike 'gank*' }).Count
    $nDone = @($DoneIdx).Count
    $keep = @(for ($i = 0; $i -lt $all.Count; $i++) { if (-not (Test-StepDone $all $i $DoneIdx)) { $i } })
    $steps = @($keep | ForEach-Object { $all[$_] })
    $r = [Math]::Max(5.5, $S * 0.021)   # eskiden 0.03: haritada fazla yer kaplıyordu
    # Yarı saydam; sonraki turlarda işaret kampın biraz üstünde ve daha ince (oyunun saniye sayacı açık kalsın)
    $mui.MapCanvas.Opacity = if ($Stage -ge 2) { 0.6 } else { 0.85 }
    $lift = if ($Stage -ge 2) { $r * 1.5 } else { 0 }
    $pts = @($steps | ForEach-Object { $q = Get-CampPx $_ $Side $S; New-Object Windows.Point $q.X, ($q.Y - $lift) })
    if ($Stage -ge 2) { $r = $r * 0.8 }
    $thS = if ($Stage -ge 2) { 2.4 } else { 3.2 }; $thL = if ($Stage -ge 2) { 1.1 } else { 1.5 }
    # Sonraki turlarda çizgi yok: yol kendi üstünden geçip karışıyordu, sıra numarası yeter
    if ($Stage -lt 2) { for ($i = 0; $i -lt $pts.Count - 1; $i++) { Add-Line $pts[$i] $pts[$i + 1] $BrShadow $thS } }
    if ($Stage -lt 2) { for ($i = 0; $i -lt $pts.Count - 1; $i++) { Add-Line $pts[$i] $pts[$i + 1] $BrLine $thL; Add-Arrow $pts[$i] $pts[$i + 1] ($r * 0.5) } }
    for ($i = 0; $i -lt $pts.Count; $i++) {
        $fill = if ($i -eq 0) { $BrStart } elseif ($i -eq $pts.Count - 1) { $BrEnd } else { $BrCamp }
        $label = if ($steps[$i] -like 'scuttle*') { 'Y' } elseif ($steps[$i] -like 'gank*') { 'G' } else { [string]($keep[$i] + 1) }
        Add-Marker $pts[$i] $label $fill $r
    }
    if ($KeepHeader) { return }   # başlıkta eşya şeridi kalsın
    $head = if ($Stage -ge 2) { "$Stage. TUR" } else { 'ROTA' }
    $mui.MapTitle.Text = $(if ($nDone) { "$head  ($nDone/$total bitti)  " } else { "$head  " }) + (($steps | ForEach-Object { $CampTr[$_] }) -join ' → ')
    if ($Stage -ge 2) { $mui.MapWarn.Text = 'Seçimde planlandı: kamplar kestiğin sırayla geri gelir, saniyeleri oyunun haritasında.' }
    else { $w = @("Gank: $($Route.gank)"); if ($Route.warning) { $w += $Route.warning }; $mui.MapWarn.Text = $w -join ' · ' }
}

# Odak çalmasın, Alt+Tab listesinde görünmesin; harita katmanı tıklamaları oyuna geçirsin
$win.Add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $win).Handle
    [void][OvlW32]::SetWindowLong($h, -20, ([OvlW32]::GetWindowLong($h, -20) -bor 0x08000000 -bor 0x80))
})
# Oyunun üstündeki sol üst pencere tıklamayı yutmamalı: WS_EX_TRANSPARENT (0x20) + WS_EX_LAYERED (0x80000) ile fare oyuna geçer.
# (Eskiden tıklanabiliyordu; kapatma çarpısını ıskalayan her tıklama oyuna gitmiyordu.)
$scWin.Add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $scWin).Handle
    [void][OvlW32]::SetWindowLong($h, -20, ([OvlW32]::GetWindowLong($h, -20) -bor 0x08000000 -bor 0x80 -bor 0x20 -bor 0x80000))
})
$sui.SClose.Add_MouseLeftButtonUp({ $st.ScoutHidden = $true; $scWin.Hide() })
$mapWin.Add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $mapWin).Handle
    $null = $h
    [void][OvlW32]::SetWindowLong($h, -20, ([OvlW32]::GetWindowLong($h, -20) -bor 0x08000000 -bor 0x80 -bor 0x20 -bor 0x80000))
})

# --- Test: mini harita görüntüsü --------------------------------------------------------------------
if ($ScoutSnapshot) {
    Show-Scout (Read-JsonFile $scoutFile)
    $root = $scWin.Content
    $root.Measure((New-Object Windows.Size ([double]::PositiveInfinity), ([double]::PositiveInfinity)))
    $root.Arrange((New-Object Windows.Rect 0, 0, $root.DesiredSize.Width, $root.DesiredSize.Height)); $root.UpdateLayout()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int][Math]::Ceiling($root.DesiredSize.Width)), ([int][Math]::Ceiling($root.DesiredSize.Height)), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($ScoutSnapshot); $enc.Save($fs); $fs.Close()
    Write-OvlLog "Analiz görüntüsü kaydedildi: $([int]$root.DesiredSize.Width)x$([int]$root.DesiredSize.Height)"
    return
}
if ($MapSnapshot) {
    $route = Read-JsonFile $routeFile
    $S = 340
    Show-RouteOnMap $route ([string]$route.side) $S -Schematic -DoneIdx @($MapDone -split ',' | Where-Object { $_ -ne '' } | ForEach-Object { [int]$_ }) -Stage $MapStage
    $mui.Root.Background = New-Brush '#FF000000'
    $mui.Root.Measure((New-Object Windows.Size $S, ($S + $HeadH))); $mui.Root.Arrange((New-Object Windows.Rect 0, 0, $S, ($S + $HeadH))); $mui.Root.UpdateLayout()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$S), ([int]($S + $HeadH)), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($mui.Root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($MapSnapshot); $enc.Save($fs); $fs.Close()
    Write-OvlLog "Harita görüntüsü kaydedildi: $($route.side) $($route.text)"
    return
}

# --- Durum ve yardımcılar ----------------------------------------------------------------------------
$st = @{
    Phase = ''; CsStart = [datetime]::MinValue; Hidden = $false; Dragging = $false
    Cred = $null; CredTry = [datetime]::MinValue
    Hwnd = [IntPtr]::Zero; HwndTry = [datetime]::MinValue
    GameHwnd = [IntPtr]::Zero; GameHwndTry = [datetime]::MinValue
    SelTime = [datetime]::MinValue; Off = $null
    LiveSide = ''; MapKey = ''; LiveTry = [datetime]::MinValue; GameTime = -1.0
    ItemTry = [datetime]::MinValue; ItemAdv = $null; AdvErr = ''; GameMode = ''; BanMsgKeep = $false
    AnPrev = $null; AnStreak = 0; AnDeathN = 0; AnNew = $null; AnUntil = [datetime]::MinValue
    Tips = (New-Object Collections.Queue); TipUntil = [datetime]::MinValue; TipNext = 0; TipCan = $false; TipFed = @()
    GameStart = [datetime]::MaxValue; ScoutHidden = $false; ScoutStamp = [datetime]::MinValue; NoteStamp = [datetime]::MinValue; TabSince = $null; TabShot = $false; TabKey = ''; SkTry = [datetime]::MinValue; SkIdTry = [datetime]::MinValue; MyCid = 0; SkillOrder = ''; SkLast = ''; RouteStage = 1; StageDone = $false; P2Start = 0.0; LastProg = 0.0; DoneIdx = (New-Object 'System.Collections.Generic.List[int]'); JPrev = $null; JPend = $false; JLast = [datetime]::MinValue; JBase = $null; JGold = 0.0; JCs = 0; JBuff = ''; JBuffAt = [datetime]::MinValue; JBuffWhy = ''; BuffLast = @{}; JLastKey = ''; JSide = ''; CampAt = @{}; CsTry = [datetime]::MinValue; MeName = ''; ParentTry = [datetime]::MinValue; CfgTry = Get-Date
}
if (Test-Path $posFile) { try { $st.Off = Read-JsonFile $posFile } catch { } }

function Get-Phase {
    if ($Demo) { return 'ChampSelect' }
    if (-not $st.Cred) {
        if (((Get-Date) - $st.CredTry).TotalSeconds -lt 5) { return '' }
        $st.CredTry = Get-Date
        $st.Cred = Get-LcuCredentials
        if (-not $st.Cred) { return '' }
    }
    try { return [string](Invoke-Lcu $st.Cred 'GET' '/lol-gameflow/v1/gameflow-phase') }
    catch { $st.Cred = $null; return '' }
}
function Get-ProcHwnd([string]$Name, [string]$Key) {
    $tryKey = "${Key}Try"
    if ($st[$Key] -eq [IntPtr]::Zero -or ((Get-Date) - $st[$tryKey]).TotalSeconds -ge 5) {
        $st[$tryKey] = Get-Date
        $p = Get-Process $Name -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
        $st[$Key] = if ($p) { $p.MainWindowHandle } else { [IntPtr]::Zero }
    }
    $st[$Key]
}
function Invoke-Live([string]$Path) {
    if ($LiveDir) { foreach ($x in ([IO.File]::ReadAllText((Join-Path $LiveDir ((Split-Path $Path -Leaf) + '.json')), [Text.Encoding]::UTF8) | ConvertFrom-Json)) { $x }; return }
    $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8
    # PS 5.1: ConvertFrom-Json diziyi tek nesne olarak verir; foreach ile elemanlarına aç
    try { foreach ($x in ($wc.DownloadString("https://127.0.0.1:2999$Path") | ConvertFrom-Json)) { $x } } finally { $wc.Dispose() }
}
function Get-FreshRoute {
    if (-not (Test-Path $routeFile)) { return $null }
    $t = (Get-Item $routeFile).LastWriteTime
    if (-not $Demo -and ($t -lt $st.CsStart -or ((Get-Date) - $t).TotalMinutes -gt 45)) { return $null }
    try { Read-JsonFile $routeFile } catch { $null }
}

# Ban önerisi: tıklanınca (sadece o zaman) istemcide banlar
function New-BanChip([int]$Cid, [string]$Name, [string]$Why) {
    $b = New-Object Windows.Controls.Border
    $b.Background = New-Brush '#2A1418'; $b.BorderBrush = New-Brush '#E84057'; $b.BorderThickness = New-Object Windows.Thickness 1
    $b.CornerRadius = New-Object Windows.CornerRadius 4; $b.Padding = New-Object Windows.Thickness 8, 2, 8, 3; $b.Margin = New-Object Windows.Thickness 0, 0, 6, 4
    $b.Cursor = [Windows.Input.Cursors]::Hand; $b.Tag = "$Cid|$Name"; $b.ToolTip = $Why
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $Name; $t.Foreground = New-Brush '#F0E6D2'; $t.FontSize = 12; $t.FontWeight = [Windows.FontWeights]::SemiBold
    $b.Child = $t
    $b.Add_MouseLeftButtonDown({
        param($sender, $e)
        $e.Handled = $true   # kart sürüklenmesin
        $p = ([string]$sender.Tag).Split('|')
        $msg = ''
        try {
            if (-not $st.Cred) { $msg = 'İstemciye bağlı değil.' }
            else {
                switch (Invoke-BanChampion $st.Cred ([int]$p[0])) {
                    'banlandi'    { $msg = "$($p[1]) banlandı ✓" }
                    'isaretlendi' { $msg = "$($p[1]) işaretlendi. Ban sıran gelince bir kez daha tıkla." }
                    default       { $msg = 'Atılacak banın yok.' }
                }
            }
        } catch { $msg = "Banlanamadı: $($_.Exception.Message)" }
        $ui.BanMsg.Text = $msg; $st.BanMsgKeep = $true
        Write-OvlLog "Ban tıklaması: $msg"
    })
    $b
}

function Update-Card {
    $fresh = { param($t) $Demo -or $t -ge $st.CsStart }
    if (Test-Path $selFile) {
        $t = (Get-Item $selFile).LastWriteTime
        if ($t -ne $st.SelTime) {
            $st.SelTime = $t
            $ui.Recs.Text = ''; $ui.Rune.Text = ''; $ui.Header.Text = 'ASCENDO'; $ui.Hover.Text = ''; $ui.BanBox.Visibility = 'Collapsed'
            if (& $fresh $t) {
                try {
                    $s = Read-JsonFile $selFile
                    $rol = if ($s.myLane -and $RolTr.ContainsKey([string]$s.myLane)) { $RolTr[[string]$s.myLane] } else { '' }
                    $ui.Header.Text = if ($rol) { "ASCENDO  ·  $rol" } else { 'ASCENDO' }
                    $i = 0
                    $recs = @($s.recommendations | Select-Object -First 3 | ForEach-Object { $i++; '{0}. {1} {2}' -f $i, $_.champion, ([double]$_.score).ToString('0.0', $tr) })
                    $ui.Recs.Text = if ($recs.Count) { 'Asistan: ' + ($recs -join '  ·  ') } else { '' }
                    # Ban sırası gelmeden (seçim ekranı açılır açılmaz) ban önerisi
                    if ($s.banStatus -eq 'bekliyor' -and @($s.banRecommendations).Count) {
                        $ui.BanList.Children.Clear()
                        foreach ($x in @($s.banRecommendations | Select-Object -First 4)) { [void]$ui.BanList.Children.Add((New-BanChip ([int]$x.id) ([string]$x.champion) ([string]$x.why))) }
                        if ($s.hover) { foreach ($x in @($s.hover.counters | Select-Object -First 2)) { if (@($s.banRecommendations | Select-Object -First 4 | ForEach-Object { [int]$_.id }) -notcontains [int]$x.id) { [void]$ui.BanList.Children.Add((New-BanChip ([int]$x.id) ([string]$x.champion) "$($s.hover.champion) buna karşı zorlanıyor")) } } }
                        if (-not $st.BanMsgKeep) { $ui.BanMsg.Text = [string]@($s.banRecommendations)[0].why }
                        $ui.BanBox.Visibility = 'Visible'
                    } else { $st.BanMsgKeep = $false }
                    $hv = @(); if ($s.hover -and -not $s.locked) { $hv += @($s.hover.lines) }
                    if ($s.duo) {
                        if ($s.duo.list -and @($s.duo.list).Count) { $hv += "$($s.duo.title): " + ((@($s.duo.list) | ForEach-Object { "$($_.champion) ($($_.text))" }) -join ' · ') }
                        if ($s.duo.pair) { $hv += "İkiliniz: $($s.duo.pair)" }
                    }
                    $ui.Hover.Text = ($hv -join "`n")
                    if ($s.locked -and $s.runes) { $ui.Rune.Text = "Rün kuruldu ✓  " + ([string]$s.runes).Split(':')[0] }
                } catch { Write-OvlLog "son-secim okunamadı: $($_.Exception.Message)" }
            }
        }
    }
    $route = Get-FreshRoute
    if ($route) {
        $ui.Route.Text = "Rota ($(if ($route.side -eq 'ORDER') { 'mavi' } else { 'kırmızı' })): $($route.text) · gank: $($route.gank)"
        $w = @(); if ($route.warning) { $w += $route.warning }
        if ($GameCfg.WindowMode -eq 0) { $w += 'Oyun tam ekranda, harita rotası görünmez: Ayarlar > Video > Pencere Modu: Kenarlıksız.' }
        $ui.Warn.Text = $w -join "`n"
    } else { $ui.Route.Text = ''; $ui.Warn.Text = '' }
    # Eşya planı (Master+ verisi, rakiplere göre)
    $ui.Items.Text = ''; $ui.ItemWhy.Text = ''
    if ((Test-Path $planFile) -and (& $fresh (Get-Item $planFile).LastWriteTime)) {
        try {
            $pl = Read-JsonFile $planFile
            $ui.Items.Text = 'Eşya: ' + (Format-PlanShort $pl)
            $why = @(); $i = 0
            foreach ($it in $pl.items) { $i++; if ($it.why) { $why += "${i}: $(([string]$it.why).Split(';')[0])" } }
            if ($pl.early) { $why += $pl.early }
            if ($pl.skill) { $why += "Beceri: $(([string]$pl.skill).ToCharArray() -join ' > ')" }
            $ui.ItemWhy.Text = $why -join "`n"
        } catch { }
    }
    foreach ($n in 'Hover', 'Recs', 'Rune', 'Items', 'ItemWhy', 'Route', 'Warn') { $ui[$n].Visibility = if ($ui[$n].Text) { 'Visible' } else { 'Collapsed' } }
    $noteText = ''
    if (Test-Path $noteFile) {
        $t = (Get-Item $noteFile).LastWriteTime
        if (& $fresh $t) { $noteText = ([IO.File]::ReadAllText($noteFile, [Text.Encoding]::UTF8)).Trim() }
    }
    if ($ui.Note.Text -ne $noteText) { $ui.Note.Text = $noteText }
    $ui.Note.Visibility = if ($noteText) { 'Visible' } else { 'Collapsed' }
}

function Set-CardPosition([IntPtr]$h) {
    $r = New-Object OvlW32+RECT
    if (-not [OvlW32]::GetWindowRect($h, [ref]$r)) { return }
    $w = if ($win.ActualWidth -gt 0) { $win.ActualWidth } else { 330 }
    # Varsayılan yer: istemcinin sol altı. Sürüklenirse yeni yer kaydedilir.
    if (-not $st.Off) { $st.Off = [pscustomobject]@{ X = 12; Y = ($r.B - $r.T) - 250 } }
    $x = $r.L + [double]$st.Off.X; $y = $r.T + [double]$st.Off.Y
    $sw = [Windows.SystemParameters]::VirtualScreenWidth; $sh = [Windows.SystemParameters]::VirtualScreenHeight
    $x = [Math]::Max(0, [Math]::Min($x, $sw - $w)); $y = [Math]::Max(0, [Math]::Min($y, $sh - 60))
    if ([Math]::Abs($win.Left - $x) -gt 0.5) { $win.Left = $x }
    if ([Math]::Abs($win.Top - $y) -gt 0.5) { $win.Top = $y }
}

# --- Oyun içi: ilk 3:10 orman rotası, sonra sıradaki eşya ------------------------------------------
$AliasId = @{}
$LivePos = @{ TOP = 'top'; JUNGLE = 'jungle'; MIDDLE = 'middle'; BOTTOM = 'bottom'; UTILITY = 'support' }
function Get-LiveCid($Player) {
    if (-not $AliasId.Count -and $st.Cred) {
        try { foreach ($c in (Invoke-Lcu $st.Cred 'GET' '/lol-game-data/assets/v1/champion-summary.json')) { if ($c.id -gt 0) { $AliasId[[string]$c.alias] = [int]$c.id } } } catch { }
    }
    $a = ([string]$Player.rawChampionName) -replace '^game_character_displayname_', ''
    if ($AliasId.ContainsKey($a)) { $AliasId[$a] } else { 0 }
}

function Write-AdvErr([string]$m) { if ($m -ne $st.AdvErr) { $st.AdvErr = $m; Write-OvlLog "Eşya/altın hesabı: $m" } }
function Add-Tip([string]$t) { if ($t -and (Get-Ayar 'tips')) { $st.Tips.Enqueue($t) } }
function Get-ItemAdvice {
    # 5 saniyede bir: altın farkı (her modda), rakiplerin kim olduğu, kimin beslendiği ve senin eşyalarına göre sıradaki eşya
    if (-not $st.Cred -and -not $LiveDir) { return $null }
    if (((Get-Date) - $st.ItemTry).TotalSeconds -lt 5) { return $st.ItemAdv }
    $st.ItemTry = Get-Date
    try {
        $meName = [string](Invoke-Live '/liveclientdata/activeplayername')
        $pl = @(Invoke-Live '/liveclientdata/playerlist')
        $me = $pl | Where-Object { $_.riotId -eq $meName -or $_.summonerName -eq $meName } | Select-Object -First 1
        if (-not $me) { Write-AdvErr 'oyuncu listesinde kendini bulamadı (izleyici modu olabilir)'; return $null }
        if (-not $st.LiveSide) { $st.LiveSide = [string]$me.team }
        # Kendi skorun (Tab panelinde gösterilir): öldürme/ölüm/asist, minyon, takım öldürmelerine katılım
        $tk = 0; foreach ($x in $pl) { if ($x.team -eq $me.team) { $tk += [int]$x.scores.kills } }
        $st.Kda = @{ K = [int]$me.scores.kills; D = [int]$me.scores.deaths; A = [int]$me.scores.assists; Cs = [int]$me.scores.creepScore; TeamK = $tk }
        $adv = @{ L1 = ''; L2 = ''; Gold = @(); Team = 0; HasGold = $false }
        # 1) Altın farkı (eşya değeri; Tab ekranındaki eşyalardan): koridor koridor ve takım. Eşya planından bağımsız.
        if ($ItemsDb) {
            $val = { param($p) $s = 0; foreach ($it in @($p.items)) { $s += (Get-ItemGold ([int]$it.itemID)) * [Math]::Max(1, [int]$it.count) }; $s }
            $lbl = @{ TOP = 'Üst'; JUNGLE = 'Orm'; MIDDLE = 'Orta'; BOTTOM = 'Alt'; UTILITY = 'Dst' }
            $gd = @(); $tm = 0; $te = 0
            foreach ($x in $pl) { if ($x.team -eq $me.team) { $tm += (& $val $x) } else { $te += (& $val $x) } }
            foreach ($pos in 'TOP', 'JUNGLE', 'MIDDLE', 'BOTTOM', 'UTILITY') {
                $a = $pl | Where-Object { $_.team -eq $me.team -and $_.position -eq $pos } | Select-Object -First 1
                $b = $pl | Where-Object { $_.team -ne $me.team -and $_.position -eq $pos } | Select-Object -First 1
                if ($a -and $b) { $gd += , @($(if ($a.riotId -eq $me.riotId) { 'Sen' } else { $lbl[$pos] }), ((& $val $a) - (& $val $b)), [string]$a.championName, [string]$b.championName) }
            }
            $adv.Gold = $gd; $adv.Team = ($tm - $te); $adv.HasGold = $true
        }
        $st.ItemAdv = $adv
        # 2) Sıradaki eşya
        $cid = Get-LiveCid $me
        if (-not $cid) { Write-AdvErr "şampiyon tanınmadı ($($me.championName))"; return $adv }
        $lane = $LivePos[[string]$me.position]
        if ($st.GameMode -eq 'ARAM' -or $st.GameMode -eq 'KIWI') {
            $lane = 'aram'
            try { [void](Get-AramBuild $cid (([string]$me.rawChampionName) -replace '^game_character_displayname_', '').ToLower().Replace('monkeyking', 'wukong') $DataDir) } catch { }
        }
        if (-not $lane -and (Test-Path $planFile)) { try { $lane = [string](Read-JsonFile $planFile).lane } catch { } }
        if (-not $lane) { $lane = 'top' }   # koridor bilinmiyorsa şampiyonun bulunan ilk build'i kullanılır
        $owned = @($me.items | ForEach-Object { [int]$_.itemID })
        $fed = @()
        $enemies = @($pl | Where-Object { $_.team -ne $me.team } | ForEach-Object {
            $k = [int]$_.scores.kills; $d = [int]$_.scores.deaths
            $w = [Math]::Max(0.6, [Math]::Min(2.5, 1 + ($k - $d) * 0.12 + $k * 0.04))
            if ($w -ge 1.6) { $fed += "$($_.championName) $k/$d" }
            @{ Cid = (Get-LiveCid $_); W = $w } })
        $plan = Get-ItemPlan $st.Cred $cid $lane $enemies $owned
        if (-not $plan) { Write-AdvErr "$($me.championName) için build verisi yok"; return $adv }
        $todo = @($plan.items | Where-Object { $owned -notcontains [int]$_.id })
        $hasBoots = @($owned | Where-Object { ((Get-ItemFlags $_) -contains 'boots') -and (Get-ItemGold $_) -gt 400 }).Count -gt 0
        $gold = 0.0; try { $gold = [double](Invoke-Live '/liveclientdata/activeplayer').currentGold } catch { }
        $l1 = ''; $l2 = @(); $nextId = 0; $can = $false
        if ($todo.Count) {
            $n = $todo[0]; $nextId = [int]$n.id
            # Mağazada tam olarak ne alınacak: elindeki parçalar + altınına göre alt eşyalar
            $bl = Get-BuyList ([int]$n.id) $owned $gold
            if ($bl.canFinish) { $can = $true; $l1 = "ŞİMDİ AL: $($n.name) ✓  ($($bl.remaining) altın)" }
            elseif (@($bl.buys).Count) {
                $spent = (@($bl.buys) | ForEach-Object { $_.cost } | Measure-Object -Sum).Sum
                $l1 = 'ŞİMDİ AL: ' + ((@($bl.buys) | ForEach-Object { "$(Get-ItemName $_.id) ($($_.cost))" }) -join ' + ') +
                      "  →  $($n.name) için sonra $([int]($bl.remaining - $spent)) altın"
            } else { $l1 = "SIRADAKİ: $($n.name) · $([int]$gold)/$($bl.remaining) altın" }
            if ($n.why) { $l2 += "Neden: $($n.why)" }
            if ($todo.Count -gt 1) { $l2 += 'Sonra: ' + ((@($todo | Select-Object -Skip 1 -First 2) | ForEach-Object { $_.name }) -join ' → ') }
        } else { $l1 = 'Build tamam. Duruma göre: Koruyucu Melek / Cıva Yatağan / Zhonya' }
        if (-not $hasBoots -and $plan.bootsName) { $l2 += "Bot: $($plan.bootsName)" + $(if ($plan.bootsWhy) { " ($($plan.bootsWhy))" } else { '' }) }
        if ($fed.Count) { $l2 += "Beslenen: $($fed -join ', ')" }
        $adv.L1 = $l1; $adv.L2 = ($l2 -join ' · ')
        # 3) Kısa ipuçları: sadece bir şey değiştiğinde, haritanın üstünde birkaç saniye
        if ($nextId -and $st.TipNext -and $nextId -ne $st.TipNext -and ($owned -notcontains $st.TipNext)) {
            Add-Tip ("Plan değişti: sıradaki $($todo[0].name)" + $(if ($todo[0].why) { " ($($todo[0].why))" } else { '' }))
        }
        if ($can -and -not $st.TipCan) { Add-Tip "Altının yetiyor: $($todo[0].name). Üsse dönünce al." }
        foreach ($f in $fed) { $nm = ($f -split ' \d+/\d+$')[0]; if ($st.TipFed -notcontains $nm) { $st.TipFed += $nm; Add-Tip "$nm beslendi ($(($f -split " ")[-1])). Tek başına karşısına çıkma." } }
        $st.TipNext = $nextId; $st.TipCan = $can
        $st.AdvErr = ''
    } catch { Write-AdvErr $_.Exception.Message }
    $st.ItemAdv
}

# --- Kısa ipucu: mini haritanın üstünde birkaç saniye görünüp kaybolur, tıklamayı tutmaz ----------
[xml]$tipXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="LoL Ipucu" WindowStyle="None" AllowsTransparency="True" Background="Transparent" SizeToContent="WidthAndHeight"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize" FontFamily="Segoe UI">
  <Border x:Name="TipRoot" Background="#F00A1014" BorderBrush="#0AC8B9" BorderThickness="1" CornerRadius="5" Padding="10,6">
    <TextBlock x:Name="TipText" Foreground="#F0E6D2" FontSize="13" FontWeight="SemiBold" TextWrapping="Wrap" MaxWidth="300"/>
  </Border>
</Window>
'@
$tipWin = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $tipXaml))
$tipText = $tipWin.FindName('TipText')
$tipWin.Add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $tipWin).Handle
    [void][OvlW32]::SetWindowLong($h, -20, ([OvlW32]::GetWindowLong($h, -20) -bor 0x08000000 -bor 0x80 -bor 0x20 -bor 0x80000))
})
$TipSec = 6
function Update-Tip($R, $Geo) {
    # $R: oyun penceresi; $Geo: mini harita. $null gelirse ipucu gizlenir.
    if (-not $R) { if ($tipWin.IsVisible) { $tipWin.Hide() }; return }
    if ($tipWin.IsVisible -and (Get-Date) -ge $st.TipUntil) { $tipWin.Hide() }
    if (-not $tipWin.IsVisible -and $st.Tips.Count) {
        $tipText.Text = [string]$st.Tips.Dequeue()
        $st.TipUntil = (Get-Date).AddSeconds($TipSec)
        $tipWin.Show(); $tipWin.UpdateLayout()
        Write-OvlLog "İpucu: $($tipText.Text)"
    }
    if ($tipWin.IsVisible) {
        $top = if ($mapWin.IsVisible) { $mapWin.Top + $HeadH - $mui.Root.Children[0].ActualHeight - 4 } else { $R.B - $Geo.Bottom - $Geo.Size }
        $tipWin.Left = $R.R - $Geo.Right - $tipWin.ActualWidth
        $tipWin.Top = $top - $tipWin.ActualHeight - 6
    }
}

# --- An: öldürme aldığında ya da öldüğünde ekranın üst ortasında 2-3 saniyelik küçük animasyon, tıklamayı tutmaz ---
[xml]$anXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="LoL An" WindowStyle="None" AllowsTransparency="True" Background="Transparent" SizeToContent="WidthAndHeight"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize" FontFamily="Segoe UI">
  <Grid x:Name="AnGrid">
    <StackPanel x:Name="AnRoot" Margin="30,22" Opacity="0" RenderTransformOrigin="0.5,0.5" HorizontalAlignment="Center">
      <StackPanel.RenderTransform>
        <TransformGroup><ScaleTransform x:Name="AnScale"/><TranslateTransform x:Name="AnMove"/></TransformGroup>
      </StackPanel.RenderTransform>
      <StackPanel.Effect><DropShadowEffect Color="#000000" BlurRadius="14" ShadowDepth="1" Opacity="0.95"/></StackPanel.Effect>
      <TextBlock x:Name="AnText" FontFamily="Bahnschrift Condensed, Bahnschrift, Segoe UI" FontSize="30" FontWeight="Bold" Foreground="#F2C75C" HorizontalAlignment="Center"/>
      <Rectangle x:Name="AnDot" Width="34" Height="2" Fill="#F2C75C" HorizontalAlignment="Center" Margin="0,3,0,4"/>
      <TextBlock x:Name="AnSub" FontFamily="Bahnschrift, Segoe UI" FontSize="13" FontWeight="SemiBold" Foreground="#E8E4DA" HorizontalAlignment="Center"/>
    </StackPanel>
  </Grid>
</Window>
'@
$anWin = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $anXaml))
$anUi = @{}; foreach ($n in 'AnGrid', 'AnRoot', 'AnScale', 'AnMove', 'AnDot', 'AnText', 'AnSub') { $anUi[$n] = $anWin.FindName($n) }
$anWin.Add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $anWin).Handle
    [void][OvlW32]::SetWindowLong($h, -20, ([OvlW32]::GetWindowLong($h, -20) -bor 0x08000000 -bor 0x80 -bor 0x20 -bor 0x80000))
})
$AnKill  = 'Güzel öldürme', 'İki oldu, devam', 'Seri başladı', 'Durdurulamıyorsun'
$AnDeath = 'Gri ekran sana yakışıyor.', 'Fıskiye seni özlemişti.', 'Haritaya bakmak ücretsiz.', 'Cesurdu ama akıllıca değildi.', 'Rakip teşekkür ediyor.',
           'Bu dövüşü kim istedi?', 'Altın dağıtma günü mü?', 'Yine mi sen?', 'Plan neydi tam olarak?', 'Fıskiyede görüşürüz.'
$AnDeathSira = @($AnDeath | Sort-Object { Get-Random })   # her açılışta farklı sıra, hepsi dönmeden tekrar etmez
function Get-Moment([int]$K, [int]$D, [int]$A) {
    # Skor bir öncekine göre değiştiyse ne gösterileceğini döndürür. İlk okuma yalnızca başlangıç değeridir.
    $p = $st.AnPrev; $st.AnPrev = @{ K = $K; D = $D; A = $A }
    if (-not $p) { return $null }
    $sub = "$K / $D / $A"
    $dk = $K - $p.K; $dd = $D - $p.D
    if ($dd -gt 0) {
        $st.AnStreak = 0
        if ($dk -gt 0) { return @{ Kind = 'death'; Text = 'Takas: birini aldın, sen de gittin.'; Sub = $sub } }
        $st.AnDeathN++
        return @{ Kind = 'death'; Text = $AnDeathSira[($st.AnDeathN - 1) % $AnDeathSira.Count]; Sub = $sub }
    }
    if ($dk -gt 0) {
        $st.AnStreak += $dk
        $t = if ($dk -ge 2) { "$dk öldürme birden!" } else { $AnKill[[Math]::Min($st.AnStreak, $AnKill.Count) - 1] }
        return @{ Kind = 'kill'; Text = $t; Sub = $sub }
    }
    $null
}
function Set-MomentLook($M) {
    $kill = $M.Kind -eq 'kill'
    $bc = New-Object Windows.Media.BrushConverter
    $anUi.AnText.Text = ([string]$M.Text).ToUpper($tr); $anUi.AnSub.Text = [string]$M.Sub
    $anUi.AnDot.Fill = $bc.ConvertFromString($(if ($kill) { '#F2C75C' } else { '#D9645A' }))
    $anUi.AnText.Foreground = $bc.ConvertFromString($(if ($kill) { '#F2C75C' } else { '#D8D4CC' }))
}
function Show-Moment($M, $R) {
    $kill = $M.Kind -eq 'kill'
    Set-MomentLook $M
    if (-not $anWin.IsVisible) { $anWin.Show() }
    $anWin.UpdateLayout()
    $anWin.Left = ($R.L + $R.R) / 2 - $anWin.ActualWidth / 2
    $anWin.Top = $R.T + ($R.B - $R.T) * 0.27
    $hold = if ($kill) { 2000 } else { 2700 }
    $st.AnUntil = (Get-Date).AddMilliseconds($hold + 400)
    $kt = { param($ms) [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($ms)) }
    $op = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    foreach ($f in @(0, 0), @(1, 200), @(1, $hold), @(0, ($hold + 450))) { [void]$op.KeyFrames.Add((New-Object Windows.Media.Animation.LinearDoubleKeyFrame ([double]$f[0]), (& $kt $f[1]))) }
    $op.Add_Completed({ if ((Get-Date) -ge $st.AnUntil -and $anWin.IsVisible) { $anWin.Hide() } })
    $anUi.AnRoot.BeginAnimation([Windows.UIElement]::OpacityProperty, $op)
    $mv = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    if ($kill) {
        # Öldürme: küçükten hafif taşarak büyür, aşağıdan yerine oturur
        $sc = New-Object Windows.Media.Animation.DoubleAnimation 0.78, 1.0, ([Windows.Duration][TimeSpan]::FromMilliseconds(340))
        $ease = New-Object Windows.Media.Animation.BackEase; $ease.Amplitude = 0.6; $ease.EasingMode = 'EaseOut'; $sc.EasingFunction = $ease
        $anUi.AnScale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $sc)
        $anUi.AnScale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $sc)
        foreach ($f in @(10, 0), @(0, 300), @(0, $hold), @(-8, ($hold + 450))) { [void]$mv.KeyFrames.Add((New-Object Windows.Media.Animation.LinearDoubleKeyFrame ([double]$f[0]), (& $kt $f[1]))) }
    } else {
        # Ölüm: belirir, yavaşça aşağı süzülerek kaybolur
        $anUi.AnScale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $null); $anUi.AnScale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $null)
        $anUi.AnScale.ScaleX = 1; $anUi.AnScale.ScaleY = 1
        foreach ($f in @(-6, 0), @(0, 500), @(2, $hold), @(10, ($hold + 450))) { [void]$mv.KeyFrames.Add((New-Object Windows.Media.Animation.LinearDoubleKeyFrame ([double]$f[0]), (& $kt $f[1]))) }
    }
    $anUi.AnMove.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $mv)
    Write-OvlLog "An: $($M.Kind) · $($M.Text) ($($M.Sub))"
}

function Format-Gold([double]$d) {
    if ([Math]::Abs($d) -ge 1000) { '{0}{1:0.0}k' -f $(if ($d -ge 0) { '+' } else { '−' }), ([Math]::Abs($d) / 1000) }
    else { '{0}{1:0}' -f $(if ($d -ge 0) { '+' } else { '−' }), [Math]::Abs($d) }
}
function Set-GoldLine($Adv) {
    $tb = $mui.MapGold; $tb.Inlines.Clear()
    if (-not $Adv -or -not $Adv.HasGold) { $tb.Visibility = 'Collapsed'; return }
    $tb.Visibility = 'Visible'
    $add = { param($t, $c) $r = New-Object Windows.Documents.Run $t; $r.Foreground = New-Brush $c; $tb.Inlines.Add($r) }
    & $add 'Altın farkı: ' '#A09B8C'
    $first = $true
    foreach ($x in @($Adv.Gold)) {
        if (-not $first) { & $add ' · ' '#5B5A56' }; $first = $false
        & $add "$($x[0]) " $(if ($x[0] -eq 'Sen') { '#F0E6D2' } else { '#A09B8C' })
        & $add (Format-Gold $x[1]) $(if ($x[1] -ge 0) { '#3FD68F' } else { '#E84057' })
    }
    & $add '  |  Takım ' '#C8AA6E'
    & $add (Format-Gold $Adv.Team) $(if ($Adv.Team -ge 0) { '#3FD68F' } else { '#E84057' })
}

# --- Tab basılıyken: koridor koridor altın farkı (Blitz tarzı) --------------------------------------
[xml]$tabXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="LoL Tab" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize" FontFamily="Segoe UI">
  <Canvas x:Name="TCanvas"/>
</Window>
"@
$tabWin = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $tabXaml))
$tCanvas = $tabWin.FindName('TCanvas')
$tabWin.Add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $tabWin).Handle
    [void][OvlW32]::SetWindowLong($h, -20, ([OvlW32]::GetWindowLong($h, -20) -bor 0x08000000 -bor 0x80 -bor 0x20 -bor 0x80000))
})
# Skor tablosu hizası (oyun penceresine oran; 1920x1080 Tab ekranından ölçüldü). data\tab-hiza.json ile değiştirilebilir.
$TabGeo = [pscustomobject]@{ edgeX = 0.8005; header = 0.2519; row1 = 0.3231; step = 0.07037 }
$tabPosFile = Join-Path $DataDir 'tab-hiza.json'
if (Test-Path $tabPosFile) { try { $TabGeo = Read-JsonFile $tabPosFile } catch { } }

function New-TabPill([string]$Text, [string]$Color, [string]$Sub = '', [int]$Size = 14) {
    $b = New-Object Windows.Controls.Border
    $b.Background = New-Brush '#E60A1014'; $b.BorderBrush = New-Brush $Color; $b.BorderThickness = New-Object Windows.Thickness 1
    $b.CornerRadius = New-Object Windows.CornerRadius 4; $b.Padding = New-Object Windows.Thickness 6, 1, 6, 1
    $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $Text; $t.Foreground = New-Brush $Color; $t.FontSize = $Size; $t.FontWeight = [Windows.FontWeights]::Bold
    [void]$sp.Children.Add($t)
    if ($Sub) { $s = New-Object Windows.Controls.TextBlock; $s.Text = "  $Sub"; $s.Foreground = New-Brush '#A09B8C'; $s.FontSize = 11; $s.VerticalAlignment = 'Center'; [void]$sp.Children.Add($s) }
    $b.Child = $sp
    $b
}

function Get-MyStatLines {
    # Tab panelinin altındaki küçük liste: yalnız kendi skorun
    $k = $st.Kda; if (-not $k) { return @() }
    $tr = [Globalization.CultureInfo]'tr-TR'
    $oran = if ([int]$k.D -eq 0) { 'kusursuz' } else { (([int]$k.K + [int]$k.A) / [int]$k.D).ToString('0.0', $tr) }
    $l = @(, @('KDA', "$($k.K)/$($k.D)/$($k.A)", $oran))
    $dk = [double]$st.GameTime / 60
    $l += , @('Minyon', "$($k.Cs)", $(if ($dk -ge 1) { ([int]$k.Cs / $dk).ToString('0.0', $tr) + '/dk' } else { '' }))
    if ([int]$k.TeamK -gt 0) { $l += , @('Katılım', ('%{0:0}' -f (100.0 * ([int]$k.K + [int]$k.A) / [int]$k.TeamK)), '') }
    $l
}
function Show-TabGold($Adv, [IntPtr]$G, [switch]$NoShow) {
    $rc = New-Object OvlW32+RECT
    if (-not [OvlW32]::GetWindowRect($G, [ref]$rc)) { return }
    $w = $rc.R - $rc.L; $h = $rc.B - $rc.T
    $stats = @(Get-MyStatLines)
    $key = "$w|$h|" + ((@($Adv.Gold) | ForEach-Object { "$($_[0])$($_[1])" }) -join '|') + "|$($Adv.Team)|" + ((@($stats) | ForEach-Object { $_ -join ':' }) -join '|')
    if ($key -ne $st.TabKey) {
        $st.TabKey = $key
        $tCanvas.Children.Clear()
        $k = Get-HudK; $ty = { param($ratio) (0.153 + ($ratio - 0.153) * $k) * $h }
        $top0 = (& $ty ([double]$TabGeo.header)) - 16
        # Takım farkı: tablonun başlık satırı hizasında
        $tp = New-TabPill ("Takım " + (Format-Gold $Adv.Team)) $(if ($Adv.Team -ge 0) { '#3FD68F' } else { '#E84057' }) '' 15
        [Windows.Controls.Canvas]::SetLeft($tp, 0); [Windows.Controls.Canvas]::SetTop($tp, 0); [void]$tCanvas.Children.Add($tp)
        # Koridorlar: her satırın hizasında (üst, orman, orta, alt, destek)
        $i = 0
        foreach ($x in @($Adv.Gold)) {
            $pill = New-TabPill (Format-Gold $x[1]) $(if ($x[1] -ge 0) { '#3FD68F' } else { '#E84057' }) $(if ($x[0] -eq 'Sen') { 'sen' } else { '' })
            $y = (& $ty ([double]$TabGeo.row1 + $i * [double]$TabGeo.step)) - 13 - $top0
            [Windows.Controls.Canvas]::SetLeft($pill, 0); [Windows.Controls.Canvas]::SetTop($pill, $y); [void]$tCanvas.Children.Add($pill)
            $i++
        }
        $tabWin.Width = 160
        $tabH = (& $ty ([double]$TabGeo.row1 + 5 * [double]$TabGeo.step)) - $top0
        # Kendi skorun: koridor farklarının altında küçük bir liste
        if ($stats.Count) {
            $box = New-Object Windows.Controls.Border
            $box.Background = New-Brush '#E60A1014'; $box.CornerRadius = New-Object Windows.CornerRadius 4; $box.Padding = New-Object Windows.Thickness 7, 4, 7, 4
            $sp = New-Object Windows.Controls.StackPanel
            foreach ($ln in $stats) {
                $row = New-Object Windows.Controls.TextBlock; $row.FontSize = 11
                foreach ($part in @(@("$($ln[0])  ", '#A09B8C', $false), @([string]$ln[1], '#F0E6D2', $true), @($(if ($ln[2]) { "  $($ln[2])" } else { '' }), '#C8AA6E', $false))) {
                    if (-not $part[0]) { continue }
                    $run = New-Object Windows.Documents.Run ([string]$part[0]); $run.Foreground = New-Brush $part[1]; if ($part[2]) { $run.FontWeight = [Windows.FontWeights]::Bold }
                    $row.Inlines.Add($run)
                }
                [void]$sp.Children.Add($row)
            }
            $box.Child = $sp
            [Windows.Controls.Canvas]::SetLeft($box, 0); $by = (& $ty ([double]$TabGeo.row1 + 4 * [double]$TabGeo.step)) - 13 - $top0 + 30   # son koridor etiketinin hemen altı
            if (-not @($Adv.Gold).Count) { $by = 30 }   # koridor yoksa (ARAM) takım etiketinin hemen altı
            [Windows.Controls.Canvas]::SetTop($box, $by); [void]$tCanvas.Children.Add($box)
            $tabH = [Math]::Max($tabH, $by + 10 + 16 * $stats.Count)
        }
        $tabWin.Height = $tabH
        $st.TabTop0 = $top0
    }
    $tabWin.Left = $rc.L + $w / 2 + ([double]$TabGeo.edgeX - 0.5) * 1920 * ($h / 1080.0) * (Get-HudK) + 6
    $tabWin.Top = $rc.T + $st.TabTop0
    if (-not $NoShow -and -not $tabWin.IsVisible) { $tabWin.Show() }
}

function Save-TabShot([IntPtr]$G) {
    # İlk Tab'da bir kez ekran görüntüsü: skor tablosu hizasını ayarlamak için (sadece bu bilgisayarda kalır)
    try {
        Add-Type -AssemblyName System.Drawing
        $rc = New-Object OvlW32+RECT; [void][OvlW32]::GetWindowRect($G, [ref]$rc)
        $bmp = New-Object Drawing.Bitmap ($rc.R - $rc.L), ($rc.B - $rc.T)
        $gr = [Drawing.Graphics]::FromImage($bmp); $gr.CopyFromScreen($rc.L, $rc.T, 0, 0, $bmp.Size); $gr.Dispose()
        $bmp.Save((Join-Path $DataDir 'tab-ekran.png'), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
        Write-OvlLog 'Tab ekranı kaydedildi (hiza ayarı için).'
    } catch { }
}

# --- F8 basılı tutulurken (yalnız Arena ve ARAM Şamata): takviye kademe listesi ------------------------------
# Oyun başlamadan önce de bilinen sabit bir liste; oyundaki duruma göre değişmez, kazanma oranı göstermez.
$AugDbO = $null
$augFile = Join-Path $DataDir 'takviye.json'
if (Test-Path $augFile) { try { $AugDbO = Read-JsonFile $augFile } catch { Write-OvlLog "takviye.json okunamadı: $($_.Exception.Message)" } }
[xml]$augXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="LoL Takviye" WindowStyle="None" AllowsTransparency="True" Background="Transparent" SizeToContent="WidthAndHeight"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize" FontFamily="Segoe UI">
  <Border x:Name="APBox" Background="#F2090D12" BorderBrush="#6B5A2E" BorderThickness="1" CornerRadius="8" Padding="14,10,14,10">
    <StackPanel>
      <TextBlock x:Name="APTitle" FontSize="13" FontWeight="Bold" Foreground="#F0E6D2"/>
      <StackPanel x:Name="APCols" Orientation="Horizontal" Margin="0,8,0,0"/>
      <TextBlock x:Name="APFoot" FontSize="10.5" Foreground="#8E8A80" Margin="0,8,0,0"/>
    </StackPanel>
  </Border>
</Window>
"@
$augWin = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $augXaml))
$apBox = $augWin.FindName('APBox'); $apTitle = $augWin.FindName('APTitle'); $apCols = $augWin.FindName('APCols'); $apFoot = $augWin.FindName('APFoot')
$augWin.Add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $augWin).Handle
    [void][OvlW32]::SetWindowLong($h, -20, ([OvlW32]::GetWindowLong($h, -20) -bor 0x08000000 -bor 0x80 -bor 0x20 -bor 0x80000))
})
$AugTierCol = @{ 'S+' = '#FF7A45'; 'S' = '#F5C451'; 'A' = '#3DD68C' }
$AugRarCol = @{ P = '#C06BEB'; G = '#E0B354'; S = '#AEB9C6' }
$AugRarTr = @{ P = 'Prizmatik'; G = 'Altın'; S = 'Gümüş' }
$AugModeTr = @{ mayhem = 'ARAM Şamata'; arena = 'Arena' }
$st.AugNames = $null; $st.AugNamesTry = [datetime]::MinValue; $st.Queue = 0; $st.QueueTry = [datetime]::MinValue; $st.AugPanelKey = ''
function Get-AugPanelMode {
    $q = [int]$st.Queue
    if ($q -in 1700, 1710) { 'arena' } elseif ($q -eq 2400) { 'mayhem' } else { '' }
}
function Update-GameQueue {
    # Oyundaki mod: yalnız oyun başlayınca ve bulunana dek 5 sn'de bir sorulur
    if ($st.Queue -or -not $st.Cred -or ((Get-Date) - $st.QueueTry).TotalSeconds -lt 5) { return }
    $st.QueueTry = Get-Date
    try { $st.Queue = [int](Invoke-Lcu $st.Cred 'GET' '/lol-gameflow/v1/session').gameData.queue.id } catch { }
}
function Get-AugNameO([string]$Id) {
    if ($st.AugNames -and $st.AugNames.ContainsKey($Id)) { return $st.AugNames[$Id] }
    [string]$AugDbO.aug.$Id.n
}
function Build-AugPanel([string]$Mode) {
    # İstemcinin dilindeki isimler (bir kez, yerelden)
    if (-not $st.AugNames -and $st.Cred -and ((Get-Date) - $st.AugNamesTry).TotalSeconds -ge 30) {
        $st.AugNamesTry = Get-Date
        try { $nm = @{}; foreach ($a in (Invoke-Lcu $st.Cred 'GET' '/lol-game-data/assets/v1/cherry-augments.json')) { if ($a.nameTRA) { $nm[[string]$a.id] = [string]$a.nameTRA } }; if ($nm.Count) { $st.AugNames = $nm } } catch { }
    }
    $apCols.Children.Clear()
    $apTitle.Text = "Takviye sıralaması · $($AugModeTr[$Mode]) · yama $($AugDbO.yama)"
    $apFoot.Text = 'Yalnız S+, S ve A gösterilir; adı yoksa B veya altıdır. Kademe göreceli bir sıralamadır, kazanma oranı gösterilmez.'
    $map = $AugDbO.$Mode
    foreach ($rar in 'P', 'G', 'S') {
        $col = New-Object Windows.Controls.StackPanel; $col.Width = 340; $col.Margin = New-Object Windows.Thickness 0, 0, 16, 0
        $hd = New-Object Windows.Controls.TextBlock; $hd.Text = $AugRarTr[$rar]; $hd.FontSize = 12; $hd.FontWeight = [Windows.FontWeights]::Bold; $hd.Foreground = New-Brush $AugRarCol[$rar]; $hd.Margin = New-Object Windows.Thickness 0, 0, 0, 3
        [void]$col.Children.Add($hd)
        foreach ($t in 'S+', 'S', 'A') {
            $names = @(foreach ($p in $map.PSObject.Properties) { if ([string]$p.Value -eq $t -and [string]$AugDbO.aug.($p.Name).r -eq $rar) { Get-AugNameO $p.Name } }) | Sort-Object { $_ } -Culture 'tr-TR'
            if (-not $names.Count) { continue }
            $tb = New-Object Windows.Controls.TextBlock; $tb.TextWrapping = 'Wrap'; $tb.FontSize = 10.5; $tb.Margin = New-Object Windows.Thickness 0, 0, 0, 4
            $r1 = New-Object Windows.Documents.Run "$t  "; $r1.FontWeight = [Windows.FontWeights]::Bold; $r1.FontSize = 11.5; $r1.Foreground = New-Brush $AugTierCol[$t]; [void]$tb.Inlines.Add($r1)
            $r2 = New-Object Windows.Documents.Run ($names -join ' · '); $r2.Foreground = New-Brush '#D8D3C6'; [void]$tb.Inlines.Add($r2)
            [void]$col.Children.Add($tb)
        }
        [void]$apCols.Children.Add($col)
    }
}
function Show-AugPanel([IntPtr]$G, [string]$Mode) {
    if (-not $AugDbO) { return }
    $rc = New-Object OvlW32+RECT
    if (-not [OvlW32]::GetWindowRect($G, [ref]$rc)) { return }
    $w = $rc.R - $rc.L; $h = $rc.B - $rc.T
    $key = "$Mode|$($st.AugNames.Count)"
    if ($key -ne $st.AugPanelKey) { $st.AugPanelKey = $key; Build-AugPanel $Mode }
    $k = [Math]::Max(0.5, [Math]::Min(1.5, 0.88 * $h / 1080.0))
    $apBox.LayoutTransform = New-Object Windows.Media.ScaleTransform $k, $k
    $augWin.Left = $rc.L + [Math]::Max(0, ($w - $augWin.ActualWidth) / 2)
    $augWin.Top = $rc.T + 0.012 * $h
    if (-not $augWin.IsVisible) { $augWin.Show() }
}

# --- Rota ilerlemesi: hangi kamp kesildi? -----------------------------------------------------------
# Kendi sayaç tutmaz: kesilen kampın yeniden doğma süresini oyun zaten mini haritada saniyesiyle gösteriyor.
# Kamp bitişi: CS artışı ya da pasif gelirin üstünde altın (canavar altını), ardından 3 sn sessizlik.
# Hangi kamp: Mavi buff +10 yetenek hızlandırması, Kırmızı buff büyük canavar öldüğü anda can yenilenmesi
# artışı bırakır; iz görülürse o buff silinir. İz yoksa küçük kamplardan planda sıradaki silinir.
function Reset-Jungle([switch]$Stage) {
    $st.DoneIdx = New-Object 'System.Collections.Generic.List[int]'
    $st.JPend = $false; $st.JBuff = ''; $st.StageDone = $false
    if (-not $Stage) { $st.JPrev = $null; $st.BuffLast = @{}; $st.JLastKey = ''; $st.CampAt = @{} }
}
function Set-BuffSeen([string]$Buff, [string]$Why, [datetime]$At) {
    $last = $st.BuffLast[$Buff]
    if ($null -ne $last -and ($st.GameTime - $last) -lt 100) { return }   # aynı buff (savaştan sonra geri gelen yenilenme vb.)
    $st.BuffLast[$Buff] = $st.GameTime; $st.JBuff = $Buff; $st.JBuffAt = $At; $st.JBuffWhy = $Why
}
function Set-CampDone([string]$Which, [string[]]$Steps, [string]$Why) {
    $rest = @(for ($i = 0; $i -lt $Steps.Count; $i++) { if ($Steps[$i] -notlike 'gank*' -and -not $st.DoneIdx.Contains($i)) { $i } })
    # Yeniden doğmamış kamp kesilemez (küçük 2:15, buff 5:00): koridor CS'i ya da istila rotayı bozmasın
    $cand = @($rest | Where-Object { $k = $Steps[$_]; $last = $st.CampAt[$k]; $resp = if ($k -in 'red', 'blue') { 300 } else { 135 }
                                     $null -eq $last -or ($st.GameTime - $last) -ge ($resp - 5) })
    $pick = $null; $how = 'buff izi'
    if ($Which) {
        $pick = $cand | Where-Object { $Steps[$_] -eq $Which } | Select-Object -First 1
        if ($null -eq $pick) { Write-OvlLog "Buff izi ($($CampTr[$Which])) rotadaki kampa uymuyor, rota değişmedi · $Why"; return }
    } else {
        # Küçük kamp: planda sıradaki; plandan saptıysan son kestiğin kampa en yakın olan (yengeç sadece sırası gelince)
        $small = @($cand | Where-Object { $Steps[$_] -notin 'red', 'blue' })
        if ($small.Count) {
            $pick = $small[0]; $how = 'plan sırası'
            $near = @($small | Where-Object { $Steps[$_] -notlike 'scuttle*' })
            if ($st.JLastKey -and $near.Count) {
                $o = Get-CampPx $st.JLastKey $st.JSide 1000; $d = @{}
                foreach ($i in $small) { $q = Get-CampPx $Steps[$i] $st.JSide 1000; $d[$i] = [Math]::Sqrt(($q.X - $o.X) * ($q.X - $o.X) + ($q.Y - $o.Y) * ($q.Y - $o.Y)) }
                $n = $near | Sort-Object { $d[$_] } | Select-Object -First 1
                if ($d[$pick] -gt 1.2 * $d[$n]) { $pick = $n; $how = 'en yakın kamp' }
            }
        } elseif ($cand.Count) { $pick = $cand[0]; $how = 'kalan buff' }
    }
    if ($null -eq $pick) { Write-OvlLog "Kamp dışı CS/altın (koridor ya da istila), rota değişmedi · $Why"; return }
    $st.DoneIdx.Add([int]$pick); $st.LastProg = $st.GameTime; $st.JLastKey = $Steps[$pick]; $st.CampAt[$Steps[$pick]] = $st.GameTime
    $total = @($Steps | Where-Object { $_ -notlike 'gank*' }).Count
    Write-OvlLog "Kamp bitti: $($CampTr[$Steps[$pick]]) ($($st.DoneIdx.Count)/$total, $how) · $Why"
    if ($rest.Count -le 1) { $st.StageDone = $true }
}
function Step-Jungle($S, [string[]]$Steps) {
    $p = $st.JPrev; $st.JPrev = $S
    if (-not $p) { return }
    $dt = ($S.T - $p.T).TotalSeconds
    if ($dt -le 0 -or $dt -gt 10) { return }       # duraklama ya da yeniden bağlanma: bu aralığı sayma
    $same = $S.Items -eq $p.Items                   # eşya/iksir değişmediyse
    $gain = $S.Gold - $p.Gold - 2.1 * $dt           # pasif gelirin üstündeki altın
    $act = ($S.Cs -gt $p.Cs) -or ($same -and $S.KA -eq $p.KA -and $gain -ge 4)
    if ($same) {
        $dAh = $S.AH - $p.AH
        if ($dAh -ge 9) { Set-BuffSeen 'blue' "yetenek hızlandırması +$([int]$dAh)" $S.T }
        if ($p.Regen -gt 0 -and $gain -ge 40) {
            $rr = ($S.Regen - $p.Regen) / $p.Regen - 0.12 * ($S.Lvl - $p.Lvl)
            if ($rr -ge 0.22) { Set-BuffSeen 'red' ('can yenilenmesi +%{0:0}' -f (100 * $rr)) $S.T }
        }
    }
    if ($act) {
        if (-not $st.JPend) { $st.JPend = $true; $st.JGold = 0.0; $st.JCs = 0; $st.JBase = $p }
        $st.JLast = $S.T; $st.JGold += [Math]::Max(0, $gain); $st.JCs += [Math]::Max(0, $S.Cs - $p.Cs)
    }
    $buffOk = $st.JBuff -and ($S.T - $st.JBuffAt).TotalSeconds -le 10
    if ($st.JPend -and ($S.T - $st.JLast).TotalSeconds -ge 3) {
        $st.JPend = $false
        $w = if ($buffOk) { $st.JBuff } else { '' }
        $b = $st.JBase
        $rg = if ($b.Regen -gt 0) { 100 * ($S.Regen - $b.Regen) / $b.Regen } else { 0 }
        $why = 'altın +{0:0}, cs +{1}, yh {2:+0;-0;0}, yenilenme {3:+0;-0;0}%, sv {4}→{5}' -f $st.JGold, $st.JCs, ($S.AH - $b.AH), $rg, $b.Lvl, $S.Lvl
        if ($w) { $why += " [$($st.JBuffWhy)]" }
        $st.JBuff = ''
        Set-CampDone $w $Steps $why
    } elseif (-not $st.JPend -and $buffOk -and ($S.T - $st.JBuffAt).TotalSeconds -ge 4) {
        $w = $st.JBuff; $st.JBuff = ''          # buff izi var, altın/CS hareketi görülmedi: yine o buff
        Set-CampDone $w $Steps $st.JBuffWhy
    }
}
# Turlar: 1 = ilk tur (seçimdeki rota), 2+ = sonraki turlar (sabit sıra). Kesilen kampın işareti gider, tur bitince sonraki tur gelir.
function Update-RouteProgress($Route) {
    $side = if ($st.LiveSide) { $st.LiveSide } else { [string]$Route.side }
    $steps = @(Get-LiveSteps $Route $side $st.RouteStage); $st.JSide = $side
    $end = $false
    if ($st.RouteStage -eq 1) {
        if ($st.GameTime -ge 200 -and $st.DoneIdx.Count -eq 0) { $st.RouteStage = 0; Write-OvlLog 'İlk tur takip edilmedi: rota kapandı.'; return }
        if ($st.GameTime -ge 330) { $end = $true }
    } elseif ($st.GameTime -ge 1200 -or ($st.GameTime - [Math]::Max($st.P2Start, $st.LastProg)) -ge 240) {
        $st.RouteStage = 0; Write-OvlLog 'Ormanda kamp kesilmiyor: tur planı kapandı.'; return
    }
    if (-not $end -and ((Get-Date) - $st.CsTry).TotalMilliseconds -ge 1000) {
        $st.CsTry = Get-Date
        try {
            if (-not $st.MeName) { $st.MeName = [string](Invoke-Live '/liveclientdata/activeplayername') }
            $me = @(Invoke-Live '/liveclientdata/playerlist') | Where-Object { $_.riotId -eq $st.MeName -or $_.summonerName -eq $st.MeName } | Select-Object -First 1
            $ap = Invoke-Live '/liveclientdata/activeplayer'
            if ($me -and $ap) {
                $cst = $ap.championStats
                $snap = @{ T = Get-Date; Gold = [double]$ap.currentGold; Cs = [int]$me.scores.creepScore
                           KA = [int]$me.scores.kills + [int]$me.scores.assists; Lvl = [int]$ap.level
                           Items = (@($me.items | ForEach-Object { "$($_.itemID)x$($_.count)" }) -join ',')
                           AH = [double]$cst.abilityHaste; Regen = [double]$cst.healthRegenRate }
                Step-Jungle $snap $steps
            }
        } catch { }
        if ($st.StageDone) { $end = $true }
    }
    if ($end) {
        Reset-Jungle -Stage
        $st.RouteStage++; $st.P2Start = $st.GameTime
        Write-OvlLog "Tur bitti; $($st.RouteStage). tur planı haritada (yarı saydam)."
    }
}

# --- Beceri puanı: seviye atlayınca hangi yetenek (Blitz tarzı, yetenek ikonunun üstünde) ----------
[xml]$skXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="LoL Beceri" WindowStyle="None" AllowsTransparency="True" Background="Transparent" SizeToContent="WidthAndHeight"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize" FontFamily="Segoe UI">
  <StackPanel Orientation="Horizontal">
    <Border x:Name="SkBox" Background="#F20A1014" BorderBrush="#F0C75E" BorderThickness="2" CornerRadius="5" Padding="7,0,7,1" Margin="6">
      <Border.Effect><DropShadowEffect Color="#F0C75E" BlurRadius="12" ShadowDepth="0" Opacity="0.9"/></Border.Effect>
      <TextBlock x:Name="SkKey" Foreground="#F0C75E" FontSize="20" FontWeight="Bold" HorizontalAlignment="Center"/>
    </Border>
    <TextBlock x:Name="SkNext" Foreground="#F0E6D2" FontSize="11" VerticalAlignment="Center" Margin="0,0,4,0">
      <TextBlock.Effect><DropShadowEffect Color="Black" BlurRadius="3" ShadowDepth="0" Opacity="1"/></TextBlock.Effect>
    </TextBlock>
  </StackPanel>
</Window>
"@
$skWin = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $skXaml))
$skKey = $skWin.FindName('SkKey'); $skNext = $skWin.FindName('SkNext'); $skBox = $skWin.FindName('SkBox')
$skWin.Add_SourceInitialized({
    $h = (New-Object Windows.Interop.WindowInteropHelper $skWin).Handle
    [void][OvlW32]::SetWindowLong($h, -20, ([OvlW32]::GetWindowLong($h, -20) -bor 0x08000000 -bor 0x80 -bor 0x20 -bor 0x80000))
})
# Yetenek ikonlarının merkezi: pencere ortasına göre yatay fark ve alttan yükseklik (1080p, arayüz ölçeği 0'da ölçüldü)
$SkillGeo = @{ Q = -133; W = -90; E = -46; R = -2; IconTop = 990 }
$SkillSpecial = @(77, 60, 126, 76, 43)   # Udyr, Elise, Jayce, Nidalee, Karma: R'yi 6'dan önce alabilir

function Get-NextSkills([string]$Order, [hashtable]$Cur, [int]$Level, [int]$Cid, [int]$Count = 3) {
    $c = @{}; foreach ($k in 'Q', 'W', 'E', 'R') { $c[$k] = [int]$Cur[$k] }
    $points = $Level - ($c.Q + $c.W + $c.E + $c.R)
    $out = @()
    for ($j = 1; $j -le $Count; $j++) {
        $vl = if ($j -le $points) { $Level } else { $Level + ($j - $points) }
        if ($vl -gt 18) { break }
        $legal = {
            param($k)
            if ($SkillSpecial -contains $Cid) { return $true }
            if ($k -eq 'R') { return $c.R -lt $(if ($vl -ge 16) { 3 } elseif ($vl -ge 11) { 2 } elseif ($vl -ge 6) { 1 } else { 0 }) }
            $c[$k] -lt [Math]::Min(5, [Math]::Ceiling($vl / 2))
        }
        $want = @{}; $pick = $null
        for ($i = 0; $i -lt [Math]::Min($vl, $Order.Length); $i++) {
            $k = [string]$Order[$i]; $want[$k] = 1 + [int]$want[$k]
            if ($want[$k] -gt $c[$k] -and (& $legal $k)) { $pick = $k; break }
        }
        if (-not $pick) { foreach ($k in @('R') + @($Order.ToCharArray() | ForEach-Object { [string]$_ } | Select-Object -Unique)) { if (& $legal $k) { $pick = $k; break } } }
        if (-not $pick) { break }
        $out += $pick; $c[$pick]++
    }
    $out
}

function Update-SkillHint($R) {
    if (((Get-Date) - $st.SkTry).TotalMilliseconds -lt 300) { return }
    $st.SkTry = Get-Date
    try {
        if (-not $st.MyCid -or -not $st.SkillOrder) {
            if (((Get-Date) - $st.SkIdTry).TotalSeconds -lt 5) { return }
            $st.SkIdTry = Get-Date
            $meName = [string](Invoke-Live '/liveclientdata/activeplayername')
            $me = @(Invoke-Live '/liveclientdata/playerlist') | Where-Object { $_.riotId -eq $meName -or $_.summonerName -eq $meName } | Select-Object -First 1
            if (-not $me) { return }
            $st.MyCid = Get-LiveCid $me
            $lane = $LivePos[[string]$me.position]
            if (-not $lane -and (Test-Path $planFile)) { try { $lane = [string](Read-JsonFile $planFile).lane } catch { } }
            if ($ItemsOk -and $st.MyCid) { $st.SkillOrder = Get-SkillOrder $st.MyCid $lane }
            if ($st.SkillOrder) { Write-OvlLog "Beceri sırası: $($st.SkillOrder)" }
            if (-not $st.SkillOrder) { return }
        }
        $ap = Invoke-Live '/liveclientdata/activeplayer'
        $lvl = [int]$ap.level
        $cur = @{}; foreach ($k in 'Q', 'W', 'E', 'R') { $cur[$k] = [int]$ap.abilities.$k.abilityLevel }
        $nx = @()
        if ($lvl - ($cur.Q + $cur.W + $cur.E + $cur.R) -gt 0) { $nx = @(Get-NextSkills $st.SkillOrder $cur $lvl $st.MyCid 3) }
        if (-not $nx.Count) { if ($skWin.IsVisible) { $skWin.Hide() }; return }
        $skKey.Text = "▲ $($nx[0])"
        $skNext.Text = if ($nx.Count -gt 1) { 'sonra ' + (($nx | Select-Object -Skip 1) -join ' · ') } else { '' }
        $skNext.Visibility = if ($skNext.Text) { 'Visible' } else { 'Collapsed' }
        if ("$lvl|$($nx -join '')" -ne $st.SkLast) { $st.SkLast = "$lvl|$($nx -join '')"; Write-OvlLog "Seviye $($lvl): $($nx[0]) geliştir (sonra $(($nx | Select-Object -Skip 1) -join ', '))" }
        $w = $R.R - $R.L; $h = $R.B - $R.T; $f = $h / 1080.0
        if (-not $skWin.IsVisible) { $skWin.Show() }
        $skWin.UpdateLayout()
        $k = Get-HudK
        # Yetenek çubuğu alttan ve HUD ortasından (pencere ortasının 50 px solu) ölçeklenir
        $cx = $R.L + $w / 2 - 50 * $f + ($SkillGeo[$nx[0]] + 50) * $f * $k
        # Altın kutunun ortası yetenek ikonunun ortasına; kutu, oyunun "SEVİYE ATLADI" yazısı ve okların üstünde
        $skWin.Left = $cx - 6 - $skBox.ActualWidth / 2
        $skWin.Top = $R.B - (1080 - $SkillGeo.IconTop + 62) * $f * $k - $skWin.ActualHeight + 6
    } catch { if ($skWin.IsVisible) { $skWin.Hide() } }
}

function Update-Game {
    $g = Get-ProcHwnd 'League of Legends' 'GameHwnd'
    if ($g -eq [IntPtr]::Zero) { if ($mapWin.IsVisible) { $mapWin.Hide() }; if ($scWin.IsVisible) { $scWin.Hide() }; if ($skWin.IsVisible) { $skWin.Hide() }; return }
    if (((Get-Date) - $st.LiveTry).TotalMilliseconds -ge 900) {
        $st.LiveTry = Get-Date
        try { $gs = Invoke-Live '/liveclientdata/gamestats'; $st.GameTime = [double]$gs.gameTime; $st.GameMode = [string]$gs.gameMode } catch { $st.GameTime = -1 }
        # Öldürme / ölüm anı: skor saniyede bir okunur, değiştiyse küçük animasyon
        $st.AnNew = $null
        if ($st.GameTime -ge 0 -and (Get-Ayar 'moments')) {
            try {
                if (-not $st.MeName) { $st.MeName = [string](Invoke-Live '/liveclientdata/activeplayername') }
                $me = @(Invoke-Live '/liveclientdata/playerlist') | Where-Object { $_.riotId -eq $st.MeName -or $_.summonerName -eq $st.MeName } | Select-Object -First 1
                if ($me) { $st.AnNew = Get-Moment ([int]$me.scores.kills) ([int]$me.scores.deaths) ([int]$me.scores.assists) }
            } catch { }
        }
    }
    if (Get-Ayar 'scout') { Update-Scout $g } elseif ($scWin.IsVisible) { $scWin.Hide() }
    if ($st.GameTime -lt 0 -or [OvlW32]::GetForegroundWindow() -ne $g -or [OvlW32]::IsIconic($g)) { if ($mapWin.IsVisible) { $mapWin.Hide() }; if ($skWin.IsVisible) { $skWin.Hide() }; Update-Tip $null $null; return }
    $r = New-Object OvlW32+RECT
    if (-not [OvlW32]::GetWindowRect($g, [ref]$r)) { return }
    if (Get-Ayar 'skillHint') { Update-SkillHint $r } elseif ($skWin.IsVisible) { $skWin.Hide() }
    if ($st.AnNew) { Show-Moment $st.AnNew $r; $st.AnNew = $null }
    $geo = Get-MinimapGeom ($r.B - $r.T)
    $route = if (Get-Ayar 'minimapRoute') { Get-FreshRoute } else { $null }
    if ($route -and $st.RouteStage -gt 0) { Update-RouteProgress $route }
    if ($route -and $st.RouteStage -eq 1) {
        # İlk tur: başlıkta rota, haritada ilk tur
        if (-not $st.LiveSide) { [void](Get-ItemAdvice) }
        $side = if ($st.LiveSide) { $st.LiveSide } else { [string]$route.side }
        $key = "route|$side|$($route.time)|$($geo.Size)|$($st.RouteStage)|$($st.DoneIdx -join '.')"
        $mui.MapGold.Visibility = 'Collapsed'
        if ($key -ne $st.MapKey) { $st.MapKey = $key; Show-RouteOnMap $route $side $geo.Size -DoneIdx @($st.DoneIdx) -Stage 1; Write-OvlLog "Harita rotası çizildi: $($mui.MapTitle.Text)" }
    } else {
        # Sonra: başlıkta eşya şeridi + altın farkı; 2. tur ve sonrası haritada yarı saydam
        $adv = Get-ItemAdvice
        if (-not $adv -or -not $adv.L1 -or -not (Get-Ayar 'itemStrip')) { if ($mapWin.IsVisible) { $mapWin.Hide() }; Update-Tip $r $geo; return }
        $side = if ($st.LiveSide) { $st.LiveSide } elseif ($route) { [string]$route.side } else { '' }
        $want = if ($route -and $st.RouteStage -ge 2) { "items|tur|$side|$($route.time)|$($geo.Size)|$($st.RouteStage)|$($st.DoneIdx -join '.')" } else { 'items' }
        if ($st.MapKey -ne $want) {
            $mui.MapCanvas.Children.Clear(); $mapWin.Width = $geo.Size; $mapWin.Height = $geo.Size + $HeadH
            if ($want -ne 'items') { Show-RouteOnMap $route $side $geo.Size -DoneIdx @($st.DoneIdx) -Stage $st.RouteStage -KeepHeader; Write-OvlLog "$($st.RouteStage). tur haritada ($($st.DoneIdx.Count) kamp kesildi)" }
            $st.MapKey = $want
        }
        if ($mui.MapTitle.Text -ne $adv.L1) { $mui.MapTitle.Text = $adv.L1; Write-OvlLog $adv.L1 }
        $mui.MapWarn.Text = $adv.L2
        Set-GoldLine $adv
    }
    $mapWin.Left = $r.R - $geo.Right - $geo.Size
    $mapWin.Top = $r.B - $geo.Bottom - $geo.Size - $HeadH
    if (-not $mapWin.IsVisible) { $mapWin.Show() }
    Update-Tip $r $geo
}

$ui.CloseBtn.Add_MouseLeftButtonUp({ param($sender, $e) $st.Hidden = $true; $win.Hide(); $e.Handled = $true })
$ui.Card.Add_MouseLeftButtonDown({
    param($sender, $e)
    if ($e.OriginalSource -eq $ui.CloseBtn) { return }
    $st.Dragging = $true
    try { $win.DragMove() } catch { }
    $st.Dragging = $false
    $h = Get-ProcHwnd 'LeagueClientUx' 'Hwnd'
    $r = New-Object OvlW32+RECT
    if ($h -ne [IntPtr]::Zero -and [OvlW32]::GetWindowRect($h, [ref]$r)) {
        $st.Off = [pscustomobject]@{ X = [int]($win.Left - $r.L); Y = [int]($win.Top - $r.T) }
        $st.Off | ConvertTo-Json -Compress | Set-Content -Path $posFile -Encoding UTF8
    }
})

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(700)
$timer.Add_Tick({
    try {
        if ($st.Dragging) { return }
        if ($ParentPid -and ((Get-Date) - $st.ParentTry).TotalSeconds -ge 3) {
            $st.ParentTry = Get-Date
            if (-not (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) { Write-OvlLog 'Ana program kapandı, panel kapanıyor.'; $app.Shutdown(); return }
        }
        if (((Get-Date) - $st.CfgTry).TotalSeconds -ge 30) { $st.CfgTry = Get-Date; Read-GameCfg }
        $phase = Get-Phase
        if ($phase -ne $st.Phase) {
            if ($phase -eq 'ChampSelect') { $st.CsStart = (Get-Date).AddSeconds(-2); $st.Hidden = $false; $st.SelTime = [datetime]::MinValue; $st.LiveSide = ''; $st.MapKey = ''; $st.ItemAdv = $null; $st.MyCid = 0; $st.SkillOrder = ''; $st.SkLast = ''; Reset-Jungle; $st.RouteStage = 1; $st.P2Start = 0.0; $st.LastProg = 0.0; $st.MeName = '' }
            if ($phase -eq 'InProgress' -and -not $Demo -and (Get-Ayar 'scout')) { Start-Scout }
            $st.Queue = 0; $st.QueueTry = [datetime]::MinValue
            $st.AnPrev = $null; $st.AnStreak = 0; $st.AnDeathN = 0; $st.AnNew = $null; if ($anWin.IsVisible) { $anWin.Hide() }
            $st.Phase = $phase
        }
        # Seçim kartı
        $h = Get-ProcHwnd 'LeagueClientUx' 'Hwnd'
        $showCard = ($phase -eq 'ChampSelect') -and ($Snapshot -or $Demo -or (Get-Ayar 'selectCard')) -and -not $st.Hidden -and $h -ne [IntPtr]::Zero -and
                    ($Snapshot -or -not [OvlW32]::IsIconic($h)) -and ($Demo -or [OvlW32]::GetForegroundWindow() -eq $h)
        if ($showCard) {
            Update-Card
            if (-not $win.IsVisible) { $win.Show() }
            Set-CardPosition $h
            if ($Snapshot -and $win.ActualWidth -gt 0) {
                $win.UpdateLayout()
                $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$win.ActualWidth), ([int]$win.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
                $bmp.Render($ui.Card)
                $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
                $fs = [IO.File]::Create($Snapshot); $enc.Save($fs); $fs.Close()
                Write-OvlLog "Görüntü kaydedildi. Konum: $([int]$win.Left),$([int]$win.Top)  boyut: $([int]$win.ActualWidth)x$([int]$win.ActualHeight)"
                $app.Shutdown()
            }
        } elseif ($win.IsVisible) { $win.Hide() }
        # Oyun içi harita rotası
        if ($phase -eq 'InProgress') { Update-GameQueue; Update-Game } else { if ($mapWin.IsVisible) { $mapWin.Hide() }; if ($scWin.IsVisible) { $scWin.Hide() }; if ($tipWin.IsVisible) { $tipWin.Hide() }; if ($augWin.IsVisible) { $augWin.Hide() }; if ($anWin.IsVisible) { $anWin.Hide() } }
    } catch { Write-OvlLog "Panel hatası: $($_.Exception.Message)" }
})

# Tab tuşu: 60 ms'de bir bakılır; basılıyken altın farkı penceresi görünür
$tabTimer = New-Object Windows.Threading.DispatcherTimer
$tabTimer.Interval = [TimeSpan]::FromMilliseconds(60)
$tabTimer.Add_Tick({
    try {
        $g = $st.GameHwnd
        $down = ([OvlW32]::GetAsyncKeyState(0x09) -band 0x8000) -ne 0
        $ok = $down -and (Get-Ayar 'tabGold') -and $st.Phase -eq 'InProgress' -and $g -ne [IntPtr]::Zero -and [OvlW32]::GetForegroundWindow() -eq $g -and
              $st.ItemAdv -and $st.ItemAdv.HasGold
        if ($ok) {
            if (-not $st.TabSince) { $st.TabSince = Get-Date }
            Show-TabGold $st.ItemAdv $g
            if (-not $st.TabShot -and ((Get-Date) - $st.TabSince).TotalMilliseconds -ge 500) { $st.TabShot = $true; Save-TabShot $g }
        } else { $st.TabSince = $null; if ($tabWin.IsVisible) { $tabWin.Hide() } }
        # Arena ve ARAM Şamata: F8 basılı tutulurken takviye kademe listesi
        $am = Get-AugPanelMode
        $f8 = ([OvlW32]::GetAsyncKeyState(0x77) -band 0x8000) -ne 0
        $augOk = $TakviyeListesi -and $f8 -and $am -and (Get-Ayar 'augPanel') -and $st.Phase -eq 'InProgress' -and $g -ne [IntPtr]::Zero -and [OvlW32]::GetForegroundWindow() -eq $g
        if ($augOk) { Show-AugPanel $g $am } elseif ($augWin.IsVisible) { $augWin.Hide() }
    } catch { }
})

if ($Snapshot -and $Demo -and -not (Get-Process LeagueClientUx -ErrorAction SilentlyContinue)) {
    # test: istemci kapalıyken seçim kartını ekrana koymadan çiz
    Update-Card
    $root = $win.Content
    $root.Measure((New-Object Windows.Size ([double]::PositiveInfinity), ([double]::PositiveInfinity)))
    $root.Arrange((New-Object Windows.Rect 0, 0, $root.DesiredSize.Width, $root.DesiredSize.Height)); $root.UpdateLayout()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int][Math]::Ceiling($root.DesiredSize.Width)), ([int][Math]::Ceiling($root.DesiredSize.Height)), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($Snapshot); $enc.Save($fs); $fs.Close()
    return
}
if ($AdviceTest) {
    $af = Join-Path $LiveDir 'alias.json'; if (Test-Path $af) { $o = Read-JsonFile $af; foreach ($q in $o.PSObject.Properties) { $AliasId[$q.Name] = [int]$q.Value } }
    $st.Cred = @{}; $st.GameMode = [string](Invoke-Live '/liveclientdata/gamestats').gameMode
    $a = Get-ItemAdvice
    "MOD: $($st.GameMode)"; "L1: $($a.L1)"; "L2: $($a.L2)"; "TAKIM: $($a.Team)  ALTIN VAR: $($a.HasGold)"
    foreach ($g in @($a.Gold)) { "  $($g[0]): $($g[1])  ($($g[2]) / $($g[3]))" }
    "IPUCU: " + (@($st.Tips) -join ' | ')
    $st.GameTime = [double](Invoke-Live '/liveclientdata/gamestats').gameTime
    "SKOR: " + ((@(Get-MyStatLines) | ForEach-Object { $_ -join ' ' }) -join ' | ')
    if ($TabSnapshot) {
        Show-TabGold $a ([OvlW32]::GetForegroundWindow()) -NoShow
        $tCanvas.Measure((New-Object Windows.Size 200, $tabWin.Height)); $tCanvas.Arrange((New-Object Windows.Rect 0, 0, 200, $tabWin.Height)); $tCanvas.UpdateLayout()
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap 200, ([int][Math]::Ceiling($tabWin.Height)), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($tCanvas)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create($TabSnapshot); $enc.Save($fs); $fs.Close()
    }
    return
}
if ($MomentTest) {
    $seq = @(0, 0, 0), @(1, 0, 0), @(1, 0, 1), @(2, 0, 1), @(3, 0, 1), @(4, 0, 1), @(5, 0, 1), @(5, 1, 1), @(6, 1, 1), @(8, 1, 1), @(9, 2, 1), @(9, 3, 1), @(9, 3, 1)
    $out = @(); $shots = @{}
    foreach ($q in $seq) {
        $m = Get-Moment $q[0] $q[1] $q[2]
        $out += ("{0}/{1}/{2} -> {3}" -f $q[0], $q[1], $q[2], $(if ($m) { "$($m.Kind): $($m.Text) [$($m.Sub)]" } else { '-' }))
        if ($m -and -not $shots.ContainsKey($m.Kind)) { $shots[$m.Kind] = $m }
    }
    $out | Out-File (Join-Path $MomentTest 'an.txt') -Encoding utf8
    foreach ($k in $shots.Keys) {
        Set-MomentLook $shots[$k]; $anUi.AnRoot.Opacity = 1
        $gb = New-Object Windows.Media.LinearGradientBrush ([Windows.Media.Color]::FromRgb(58, 84, 52)), ([Windows.Media.Color]::FromRgb(96, 110, 88)), 35; $anUi.AnGrid.Background = $gb
        $root = $anWin.Content
        $root.Measure((New-Object Windows.Size ([double]::PositiveInfinity), ([double]::PositiveInfinity)))
        $root.Arrange((New-Object Windows.Rect 0, 0, $root.DesiredSize.Width, $root.DesiredSize.Height)); $root.UpdateLayout()
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int][Math]::Ceiling($root.DesiredSize.Width)), ([int][Math]::Ceiling($root.DesiredSize.Height)), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($root)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create((Join-Path $MomentTest "an-$k.png")); $enc.Save($fs); $fs.Close()
    }
    if ($Demo) {
        # animasyonu ekranda gerçekten oynat (öldürme, sonra ölüm) ve hata çıkarsa yaz
        $anUi.AnRoot.Opacity = 0; $anUi.AnGrid.Background = $null
        $R = [pscustomobject]@{ L = 0; T = 0; R = [Windows.SystemParameters]::PrimaryScreenWidth; B = [Windows.SystemParameters]::PrimaryScreenHeight }
        $res = @()
        try { Show-Moment $shots['kill'] $R; $res += "kill gösterildi, görünür: $($anWin.IsVisible)" } catch { $res += "kill HATA: $($_.Exception.Message)" }
        $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds(3200); $script:adim = 0
        $t.Add_Tick({
            $script:adim++
            if ($script:adim -eq 1) { $script:res1 = "kill sonrası görünür: $($anWin.IsVisible)"; try { Show-Moment $shots['death'] $R; $script:res2 = 'death gösterildi' } catch { $script:res2 = "death HATA: $($_.Exception.Message)" } }
            else { $t.Stop(); $script:res3 = "death sonrası görünür: $($anWin.IsVisible)"; [Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() }
        })
        $t.Start(); [Windows.Threading.Dispatcher]::Run()
        ($res + $script:res1 + $script:res2 + $script:res3) | Out-File (Join-Path $MomentTest 'an-canli.txt') -Encoding utf8
    }
    return
}
if ($TipSnapshot) {
    $tipText.Text = 'Altının yetiyor: Luden''in Feryadı. Üsse dönünce al.'
    $root = $tipWin.Content
    $root.Measure((New-Object Windows.Size ([double]::PositiveInfinity), ([double]::PositiveInfinity)))
    $root.Arrange((New-Object Windows.Rect 0, 0, $root.DesiredSize.Width, $root.DesiredSize.Height)); $root.UpdateLayout()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int][Math]::Ceiling($root.DesiredSize.Width)), ([int][Math]::Ceiling($root.DesiredSize.Height)), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($TipSnapshot); $enc.Save($fs); $fs.Close()
    return
}
$app = New-Object Windows.Application
$app.ShutdownMode = 'OnExplicitShutdown'
$timer.Start(); $tabTimer.Start()
$wm = switch ($GameCfg.WindowMode) { 0 { 'tam ekran (harita rotası görünmez!)' } 1 { 'pencereli' } 2 { 'kenarlıksız' } default { 'bilinmiyor' } }
Write-OvlLog "Ascendo paneli hazır. Oyun pencere modu: $wm, mini harita ölçeği $($GameCfg.MinimapScale), arayüz ölçeği $($GameCfg.GlobalScale). Kapatmak için bu pencereyi kapat."
[void]$app.Run()
