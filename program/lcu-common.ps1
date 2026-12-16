# Ortak LCU (League istemcisi) yardımcıları. Diğer scriptler bunu dot-source eder:
#   . "$PSScriptRoot\lcu-common.ps1"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
if (-not ('LcuCertPolicy' -as [type])) {
    Add-Type -TypeDefinition @"
using System.Net;
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;
public static class LcuCertPolicy {
    public static void Install() {
        ServicePointManager.ServerCertificateValidationCallback = Validate;
    }
    static bool Validate(object sender, X509Certificate cert, X509Chain chain, SslPolicyErrors errors) {
        if (errors == SslPolicyErrors.None) return true;
        HttpWebRequest req = sender as HttpWebRequest;
        return req != null && req.RequestUri.IsLoopback;
    }
}
"@
}
[LcuCertPolicy]::Install()

function Get-LcuCredentials([string]$LeaguePath = '') {
    $proc = Get-CimInstance Win32_Process -Filter "name='LeagueClientUx.exe'" -ErrorAction SilentlyContinue |
            Select-Object -First 1
    if (-not $proc) { return $null }
    if ($proc.CommandLine) {
        $port  = [regex]::Match($proc.CommandLine, '--app-port=(\d+)').Groups[1].Value
        $token = [regex]::Match($proc.CommandLine, '--remoting-auth-token=([\w-]+)').Groups[1].Value
        if ($port -and $token) { return @{ Port = $port; Token = $token } }
    }
    $dirs = @()
    if ($LeaguePath)          { $dirs += $LeaguePath }
    if ($proc.ExecutablePath) { $dirs += (Split-Path $proc.ExecutablePath -Parent) }
    $dirs += 'C:\Riot Games\League of Legends', 'D:\Riot Games\League of Legends'
    foreach ($d in $dirs) {
        $lock = Join-Path $d 'lockfile'
        if (Test-Path $lock) {
            try {
                $fs = [IO.File]::Open($lock, 'Open', 'Read', 'ReadWrite')
                $sr = New-Object IO.StreamReader($fs)
                $parts = $sr.ReadToEnd().Split(':')
                $sr.Close()
                if ($parts.Count -ge 5) { return @{ Port = $parts[2]; Token = $parts[3] } }
            } catch { }
        }
    }
    return $null
}

function New-LcuWebClient([hashtable]$Cred) {
    $wc = New-Object Net.WebClient
    $wc.Encoding = [Text.Encoding]::UTF8
    if ($Cred) {
        $auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("riot:$($Cred.Token)"))
        $wc.Headers['Authorization'] = "Basic $auth"
    }
    $wc.Headers['Accept'] = 'application/json'
    return $wc
}

# UTF-8 güvenli LCU isteği: GET/POST/PUT/PATCH/DELETE. Sadece 127.0.0.1'e gider.
function Invoke-Lcu([hashtable]$Cred, [string]$Method, [string]$Path, $Body = $null) {
    $wc = New-LcuWebClient $Cred
    $uri = "https://127.0.0.1:$($Cred.Port)$Path"
    try {
        if ($Method -eq 'GET') {
            $raw = $wc.DownloadString($uri)
        } else {
            $wc.Headers['Content-Type'] = 'application/json'
            $json = if ($null -eq $Body) { '' } elseif ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 20 -Compress }
            $raw = $wc.UploadString($uri, $Method, $json)
        }
    } finally { $wc.Dispose() }
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    return ($raw | ConvertFrom-Json)
}
