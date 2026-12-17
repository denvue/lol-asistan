# His: yumuşak geçişler ve konuma göre sağdan/soldan gelen sakin arayüz sesleri.
# lol-app.ps1 bu dosyayı pencere kurulduktan sonra dot-source eder.
# Ayarlar: uiAnim (animasyonlar), uiSounds (arayüz sesleri). Test görüntüsü modunda ikisi de kapalıdır.

# ---- Animasyon ------------------------------------------------------------------------------------------
$Ease = New-Object Windows.Media.Animation.CubicEase; $Ease.EasingMode = 'EaseOut'; $Ease.Freeze()
function Test-Anim { [bool]$Ayar.uiAnim -and -not $Ekran }
function New-Sure([int]$Ms) { New-Object Windows.Duration ([TimeSpan]::FromMilliseconds($Ms)) }
# Gecikmeli geçiş: gecikme boyunca başlangıç değerinde bekler, sonra yumuşakça hedefe gider.
function New-GecisAnim([double]$From, [double]$To, [int]$Ms, [int]$DelayMs = 0) {
    $a = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    $a.Duration = New-Sure ($DelayMs + $Ms)
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame $From, ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero))))
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame $From, ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($DelayMs)))))
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.EasingDoubleKeyFrame $To, ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($DelayMs + $Ms))), $Ease))
    $a
}
# Giriş: aşağıdan hafifçe yükselerek belirir.
function Start-Giris($El, [int]$DelayMs = 0, [double]$Dy = 14, [int]$Ms = 300) {
    if (-not $El -or -not (Test-Anim)) { return }
    $tt = New-Object Windows.Media.TranslateTransform
    $El.RenderTransform = $tt
    $El.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-GecisAnim 0 1 $Ms $DelayMs))
    $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, (New-GecisAnim $Dy 0 ([int]($Ms * 1.4)) $DelayMs))
}
# Dolum: çubuk soldan sağa dolar.
function Start-Dolum($El, [int]$DelayMs = 0, [int]$Ms = 800) {
    if (-not $El -or -not (Test-Anim)) { return }
    $sc = New-Object Windows.Media.ScaleTransform 1, 1
    $El.RenderTransformOrigin = '0,0.5'; $El.RenderTransform = $sc
    $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, (New-GecisAnim 0 1 $Ms $DelayMs))
}
# Anahtar: tıklanınca topuz yeni yerine kayarak gider.
function Start-Kay($Cb) {
    if (-not (Test-Anim) -or -not $Cb.Template) { return }
    $k = $Cb.Template.FindName('K', $Cb)
    if (-not $k) { return }
    $tt = New-Object Windows.Media.TranslateTransform
    $k.RenderTransform = $tt
    $a = New-Object Windows.Media.Animation.DoubleAnimation
    $a.From = [double]$(if ($Cb.IsChecked) { -20 } else { 20 }); $a.To = [double]0; $a.Duration = New-Sure 180; $a.EasingFunction = $Ease
    $tt.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, $a)
}
# Renk geçişi: satırların üzerine gelince zemin yumuşakça açılır.
function Start-Renk($El, [string]$Key, [int]$Ms) {
    $b = $El.Background
    if ($b -isnot [Windows.Media.SolidColorBrush] -or $b.IsFrozen) { return }
    $a = New-Object Windows.Media.Animation.ColorAnimation
    $a.To = $El.Resources[$Key]; $a.Duration = New-Sure $(if (Test-Anim) { $Ms } else { 0 })
    $b.BeginAnimation([Windows.Media.SolidColorBrush]::ColorProperty, $a)
}

# ---- Ses ---------------------------------------------------------------------------------------------------
# Sesler dosyadan gelmez; açılışta hesaplanır (yumuşak girişli, çabuk sönen sinüs tonları, pentatonik dizi).
# Her ses 7 farklı sağ/sol konumu için önceden hazırlanır: uzak kulağa ses daha kısık, biraz geç ve biraz boğuk gider.
$SesKaynak = @'
using System;
using System.Runtime.InteropServices;
public static class LaSes {
    const int SR = 32000;
    public const int Pans = 7, Pitches = 5, Types = 6;
    [DllImport("winmm.dll")] static extern bool PlaySound(IntPtr pszSound, IntPtr hmod, uint fdwSound);
    const uint SND_ASYNC = 0x0001, SND_NODEFAULT = 0x0002, SND_MEMORY = 0x0004;
    static IntPtr[] bank;
    public static volatile bool On = true;
    static int lastHover, lastBig, bigLen;

    static void Add(double[] b, double t0, double f, double amp, double att, double tau) {
        int s0 = (int)(t0 * SR);
        for (int i = s0; i < b.Length; i++) {
            double t = (i - s0) / (double)SR;
            double env = (t < att ? 0.5 - 0.5 * Math.Cos(Math.PI * t / att) : 1.0) * Math.Exp(-t / tau);
            double w = 2 * Math.PI * f * t;
            b[i] += amp * env * (Math.Sin(w) + 0.20 * Math.Exp(-t / (tau * 0.5)) * Math.Sin(2 * w) + 0.05 * Math.Exp(-t / (tau * 0.3)) * Math.Sin(3 * w));
        }
    }
    // 0 uzerine gelme, 1 tiklama, 2 sayfa degisimi, 3 acma, 4 kapama, 5 geri
    static double[] Mono(int type, int pitch, double vol) {
        double[] hov = { 392.00, 440.00, 523.25, 587.33, 659.25 };
        double[] b; double peak;
        switch (type) {
            case 0: b = new double[(int)(0.15 * SR)]; Add(b, 0, hov[pitch], 1.0, 0.010, 0.032); peak = 0.050; break;
            case 1: b = new double[(int)(0.30 * SR)]; Add(b, 0, 261.63, 1.0, 0.007, 0.060); Add(b, 0, 392.00, 0.45, 0.007, 0.050); Add(b, 0, 130.81, 0.5, 0.005, 0.028); peak = 0.115; break;
            case 2: b = new double[(int)(0.50 * SR)]; Add(b, 0, 392.00, 0.8, 0.012, 0.090); Add(b, 0.080, 523.25, 0.9, 0.012, 0.120); peak = 0.100; break;
            case 3: b = new double[(int)(0.42 * SR)]; Add(b, 0, 329.63, 0.8, 0.010, 0.070); Add(b, 0.065, 440.00, 0.9, 0.010, 0.100); peak = 0.100; break;
            case 4: b = new double[(int)(0.42 * SR)]; Add(b, 0, 440.00, 0.8, 0.010, 0.070); Add(b, 0.065, 329.63, 0.9, 0.010, 0.100); peak = 0.090; break;
            default: b = new double[(int)(0.42 * SR)]; Add(b, 0, 523.25, 0.8, 0.010, 0.070); Add(b, 0.065, 392.00, 0.9, 0.010, 0.100); peak = 0.090; break;
        }
        double mx = 1e-9; for (int i = 0; i < b.Length; i++) mx = Math.Max(mx, Math.Abs(b[i]));
        int fade = (int)(0.012 * SR);
        for (int i = 0; i < b.Length; i++) {
            double g = peak * vol / mx;
            int rest = b.Length - 1 - i; if (rest < fade) g *= rest / (double)fade;
            b[i] *= g;
        }
        return b;
    }
    public static byte[] Wav(int type, double pan, int pitch, double vol) {
        double[] m = Mono(type, pitch, vol);
        double p = Math.Max(-1, Math.Min(1, pan)) * 0.78;                 // tam kenara yaslanmaz: kulagi yormaz
        double th = (p + 1) * Math.PI / 4, gl = Math.Cos(th) * 1.4142, gr = Math.Sin(th) * 1.4142;   // ortada 1,0
        int d = (int)Math.Round(Math.Abs(p) * 0.00060 * SR);              // uzak kulaga gecikme (en cok ~0,5 ms)
        int n = m.Length + d;
        double[] L = new double[n], R = new double[n];
        int dl = p > 0 ? d : 0, dr = p < 0 ? d : 0;
        for (int i = 0; i < m.Length; i++) { L[i + dl] = m[i] * gl; R[i + dr] = m[i] * gr; }
        if (Math.Abs(p) > 0.05) {                                         // uzak kulak biraz bogulur (bas golgesi)
            double fc = 9000 - 6500 * Math.Abs(p), a = 1 - Math.Exp(-2 * Math.PI * fc / SR), y = 0;
            double[] far = p > 0 ? L : R;
            for (int i = 0; i < n; i++) { y += a * (far[i] - y); far[i] = y; }
        }
        byte[] w = new byte[44 + n * 4];
        Action<int, string> tag = (o, s) => { for (int i = 0; i < 4; i++) w[o + i] = (byte)s[i]; };
        Action<int, int> i32 = (o, v) => { w[o] = (byte)v; w[o + 1] = (byte)(v >> 8); w[o + 2] = (byte)(v >> 16); w[o + 3] = (byte)(v >> 24); };
        Action<int, int> i16 = (o, v) => { w[o] = (byte)v; w[o + 1] = (byte)(v >> 8); };
        tag(0, "RIFF"); i32(4, 36 + n * 4); tag(8, "WAVE"); tag(12, "fmt "); i32(16, 16); i16(20, 1); i16(22, 2);
        i32(24, SR); i32(28, SR * 4); i16(32, 4); i16(34, 16); tag(36, "data"); i32(40, n * 4);
        for (int i = 0; i < n; i++) {
            i16(44 + i * 4, (int)Math.Round(Math.Max(-1, Math.Min(1, L[i])) * 32767));
            i16(46 + i * 4, (int)Math.Round(Math.Max(-1, Math.Min(1, R[i])) * 32767));
        }
        return w;
    }
    public static void Build(double vol) {
        IntPtr[] nb = new IntPtr[Types * Pans * Pitches];
        for (int t = 0; t < Types; t++)
            for (int pa = 0; pa < Pans; pa++)
                for (int q = 0; q < Pitches; q++) {
                    int idx = (t * Pans + pa) * Pitches + q;
                    if (t != 0 && q > 0) { nb[idx] = nb[idx - q]; continue; }
                    byte[] w = Wav(t, -1 + 2.0 * pa / (Pans - 1), q, vol);
                    IntPtr h = Marshal.AllocHGlobal(w.Length); Marshal.Copy(w, 0, h, w.Length); nb[idx] = h;
                }
        bank = nb;   // eski bellek bilerek birakilir: o an caliniyor olabilir
    }
    public static void Play(int type, double pan, double y) {
        IntPtr[] b = bank;
        if (!On || b == null || type < 0 || type >= Types) return;
        int now = Environment.TickCount;
        // Tek ses kanali var: yeni ses eskisini keser. Uzerine gelme sesi, buyuk bir ses (tik, sayfa, anahtar) sonene kadar
        // ve bir onceki uzerine gelme sesi duyulmaz olana kadar calmaz; boylece hicbir ses duyulur yerde kesilmez.
        if (type == 0) { if (unchecked(now - lastHover) < 110 || unchecked(now - lastBig) < bigLen) return; lastHover = now; }
        else { lastBig = now; bigLen = type == 1 ? 300 : type == 2 ? 500 : 420; }
        int pa = (int)Math.Round((Math.Max(-1, Math.Min(1, pan)) + 1) / 2 * (Pans - 1));
        int q = type == 0 ? (int)Math.Round((1 - Math.Max(0, Math.Min(1, y))) * (Pitches - 1)) : 0;
        try { PlaySound(b[(type * Pans + pa) * Pitches + q], IntPtr.Zero, SND_MEMORY | SND_ASYNC | SND_NODEFAULT); } catch { }
    }
}
'@
$st.SesHazir = $false
function Start-Ses {
    if ($Ekran -or $st.SesHazir -or $st.SesBusy) { return }
    $st.SesBusy = $true
    Start-Bg {
        param($Src)
        try { if (-not ('LaSes' -as [type])) { Add-Type -TypeDefinition $Src -Language CSharp }; [LaSes]::Build(1.0); $true } catch { [string]$_.Exception.Message }
    } @($SesKaynak) {
        param($r)
        $st.SesBusy = $false
        if ($r -eq $true -and ('LaSes' -as [type])) { [LaSes]::On = [bool]$Ayar.uiSounds; $st.SesHazir = $true } else { Write-AppLog "Arayüz sesleri hazırlanamadı: $r" }
    }
}
function Set-SesAcik([bool]$On) { if ($st.SesHazir) { [LaSes]::On = $On } }

# Tıklanabilir en yakın öge: düğmeler ve el imleci verilen satırlar
function Get-Etkilesim($El) {
    $n = 0
    while ($El -and $n -lt 40) {
        if ($El -is [Windows.Controls.Primitives.ButtonBase]) { return $El }
        if ($El -is [Windows.FrameworkElement] -and $El.Cursor -eq [Windows.Input.Cursors]::Hand) { return $El }
        $El = if ($El -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($El) } else { [Windows.LogicalTreeHelper]::GetParent($El) }
        $n++
    }
    $null
}
# İmlecin penceredeki yeri: x -1 (sol) .. +1 (sağ), y 0 (üst) .. 1 (alt). Testte hazır konum da verilebilir.
function Get-SesYer($E) {
    if ($E -is [array]) { return $E }
    $p = $E.GetPosition($win)
    @((2 * $p.X / [Math]::Max(1, $win.ActualWidth) - 1), ($p.Y / [Math]::Max(1, $win.ActualHeight)))
}
function Invoke-SesUzerine($Src, $E) {
    if (-not $st.SesHazir -or [object]::ReferenceEquals($Src, $st.SesSrc)) { return }
    $st.SesSrc = $Src
    $hit = Get-Etkilesim $Src
    if ($hit -and -not [object]::ReferenceEquals($hit, $st.SesHit)) { $y = Get-SesYer $E; [LaSes]::Play(0, $y[0], $y[1]) }
    $st.SesHit = $hit
}
function Invoke-SesTik($Src, $E) {
    if (-not $st.SesHazir) { return }
    $hit = Get-Etkilesim $Src
    if (-not $hit) { return }
    $y = Get-SesYer $E
    $t = if ($hit -is [Windows.Controls.CheckBox]) { if ($hit.IsChecked) { 4 } else { 3 } }
         elseif ($hit -is [Windows.Controls.RadioButton]) { if ($hit.IsChecked) { 1 } else { 2 } }
         else { 1 }
    [LaSes]::Play($t, $y[0], $y[1])
}
$win.Add_PreviewMouseMove({ Invoke-SesUzerine $_.OriginalSource $_ })
$win.Add_MouseLeave({ $st.SesSrc = $null; $st.SesHit = $null })
$win.Add_PreviewMouseLeftButtonDown({ Invoke-SesTik $_.OriginalSource $_ })
