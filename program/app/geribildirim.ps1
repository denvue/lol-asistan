# Geri bildirim sayfası: kullanıcı sorununu ya da isteğini yazar, tek bir metin olarak Google Form'a gider.
# Adres herkese açıktır ama yalnız yazmaya yarar; yanıtları sadece form sahibi görür. Uygulamada gizli anahtar yoktur.
$GbUrl = 'https://docs.google.com/forms/d/e/1FAIpQLSeqX4QSQ1FQr6KG3-Wrn76cxtKyYBSH6WYTdARHik5P1JOvRQ/formResponse'      # https://docs.google.com/forms/d/e/<kimlik>/formResponse
$GbAlan = 'entry.178975767'     # entry.<numara>
$GbTurler = 'Sorun', 'İstek', 'Diğer'
if (-not $st.ContainsKey('Gb')) { $st.Gb = @{ Tur = 'Sorun'; Metin = ''; Ad = ''; Busy = $false; SonAt = [datetime]::MinValue } }

$GbWork = {
    param($Url, $Alan, $Metin)
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8
        $wc.Headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=utf-8'
        $wc.Headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
        [void]$wc.UploadString($Url, 'POST', ("$Alan=" + [Uri]::EscapeDataString($Metin)))
        @{ Ok = $true }
    } catch { @{ Ok = $false; Msg = $_.Exception.Message } }
}
function Get-GbMetin {
    # Gönderilen her şey bu metindir: tür, sürüm, isteğe bağlı ad ve kullanıcının yazdığı
    $ad = ([string]$st.Gb.Ad).Trim(); if ($ad.Length -gt 40) { $ad = $ad.Substring(0, 40) }
    $m = ([string]$st.Gb.Metin).Trim(); if ($m.Length -gt 2000) { $m = $m.Substring(0, 2000) }
    "[$($st.Gb.Tur)] Ascendo $AppVer" + $(if ($ad) { " | ad: $ad" } else { '' }) + "`n$m"
}
function Send-Gb {
    $m = ([string]$st.Gb.Metin).Trim()
    if ($st.Gb.Busy) { return }
    if ($m.Length -lt 10) { Show-Toast 'Biraz daha anlat: en az 10 karakter.'; return }
    if (-not $GbUrl -or -not $GbAlan) { Show-Toast 'Geri bildirim adresi henüz kurulmadı.' 4; return }
    if (((Get-Date) - $st.Gb.SonAt).TotalSeconds -lt 30) { Show-Toast 'Az önce gönderdin, yarım dakika sonra tekrar dene.' 4; return }
    $st.Gb.Busy = $true; Render-Gb
    Start-Bg $GbWork @($GbUrl, $GbAlan, (Get-GbMetin)) {
        param($r)
        $st.Gb.Busy = $false
        if ($r -and $r.Ok) { $st.Gb.Metin = ''; $st.Gb.SonAt = Get-Date; Show-Toast 'Gönderildi, teşekkürler.' 4; Write-AppLog 'Geri bildirim gönderildi.' }
        else { Show-Toast 'Gönderilemedi. İnternetini kontrol edip tekrar dene.' 5; Write-AppLog "Geri bildirim gönderilemedi: $(if ($r) { $r.Msg })" }
        if ($st.Page -eq 'PageGb') { Render-Gb }
    }
}
function New-GbKutu([string]$Text, [double]$Height, [bool]$Cok) {
    $tb = New-Object Windows.Controls.TextBox
    $tb.Text = $Text; $tb.Background = Get-Br '#18181B'; $tb.Foreground = Get-Br $C.Text; $tb.BorderBrush = Get-Br '#2A2A30'; $tb.BorderThickness = '1'
    $tb.CaretBrush = Get-Br '#D9B25A'; $tb.FontSize = 13.5; $tb.Padding = '12,10'; $tb.Height = $Height
    if ($Cok) { $tb.AcceptsReturn = $true; $tb.TextWrapping = 'Wrap'; $tb.VerticalScrollBarVisibility = 'Auto'; $tb.VerticalContentAlignment = 'Top'; $tb.MaxLength = 2000 }
    else { $tb.VerticalContentAlignment = 'Center'; $tb.MaxLength = 40 }
    $tb
}
function Render-Gb {
    $b = $ui.GbBody; $b.Children.Clear()
    [void](Add-Kid $b (New-PageTitle 'Geri bildirim' 'Bir sorun mu var, bir şey mi eksik? Yaz, doğrudan uygulamayı geliştirene ulaşır.'))
    $s = New-Stack 'Vertical'
    # Tür
    [void](Add-Kid $s (New-T 'Ne hakkında?' 12 $C.Sub 'SemiBold' '0,0,0,8'))
    $tw = New-Wrapp '0,0,0,18'
    foreach ($t in $GbTurler) {
        $sel = $t -eq $st.Gb.Tur
        $ch = New-Object Windows.Controls.Border; $ch.CornerRadius = '16'; $ch.Padding = '16,7'; $ch.Margin = '0,0,8,0'; $ch.Cursor = 'Hand'; $ch.Tag = $t
        $ch.Background = Get-Br $(if ($sel) { '#3A3222' } else { '#1C1C20' }); $ch.BorderBrush = Get-Br $(if ($sel) { '#9A8140' } else { '#2A2A30' }); $ch.BorderThickness = '1'
        $ch.Child = New-T $t 13 $(if ($sel) { '#F0D48A' } else { $C.Sub }) 'SemiBold'
        $ch.Add_MouseLeftButtonUp({ $st.Gb.Tur = [string]$this.Tag; Render-Gb })
        [void](Add-Kid $tw $ch)
    }
    [void](Add-Kid $s $tw)
    # Metin
    [void](Add-Kid $s (New-T 'Ne oldu ya da ne istiyorsun?' 12 $C.Sub 'SemiBold' '0,0,0,8'))
    $tb = New-GbKutu ([string]$st.Gb.Metin) 170 $true
    $tb.Add_TextChanged({ $st.Gb.Metin = $this.Text })
    [void](Add-Kid $s $tb)
    [void](Add-Kid $s (New-Wrap 'Sorunsa: ne yapıyordun, ne olmasını bekliyordun, ne oldu? Hangi modda ve seçimde mi, oyunda mı olduğunu yazarsan daha hızlı düzelir.' 12 $C.Muted '0,8,0,18'))
    # Ad
    [void](Add-Kid $s (New-T 'Adın (istersen)' 12 $C.Sub 'SemiBold' '0,0,0,8'))
    $ab = New-GbKutu ([string]$st.Gb.Ad) 42 $false; $ab.Width = 280; $ab.HorizontalAlignment = 'Left'
    $ab.Add_TextChanged({ $st.Gb.Ad = $this.Text })
    [void](Add-Kid $s $ab)
    # Gönder
    $g = New-Grid @('Auto', '*') '0,22,0,0'
    $btn = New-Object Windows.Controls.Border; $btn.CornerRadius = '12'; $btn.Padding = '26,11'
    $btn.Child = New-T $(if ($st.Gb.Busy) { 'Gönderiliyor...' } else { 'Gönder' }) 14 '#1A1608' 'Bold'
    if ($st.Gb.Busy) { $btn.Background = Get-Br '#6B5A2E' } else { Set-Hover $btn '#D9B25A' '#EBCB7A'; $btn.Add_MouseLeftButtonUp({ Send-Gb }) }
    [void](Add-Cell $g $btn 0)
    $nt = New-Wrap "Gönderilen: yukarıda yazdıkların ve sürüm numarası (Ascendo $AppVer). Başka hiçbir bilgin gönderilmez." 12 $C.Muted '16,0,0,0'; $nt.VerticalAlignment = 'Center'
    [void](Add-Cell $g $nt 1)
    [void](Add-Kid $s $g)
    [void](Add-Kid $b (New-Card $s))
}
