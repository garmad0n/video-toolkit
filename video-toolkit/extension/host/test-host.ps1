<#
.SYNOPSIS
    Отладочный клиент native messaging host'а (без браузера).

.DESCRIPTION
    Запускает VideoToolkitHost.exe, шлёт ему сообщения в формате Chrome Native Messaging
    ([int32 LE длина][UTF-8 JSON]) и печатает все ответы. Удобно для диагностики:
    работает ли probe, качается ли файл, что в логе.

.EXAMPLE
    .\test-host.ps1 -Url "https://www.youtube.com/shorts/XXXXXXXXXXX"
.EXAMPLE
    .\test-host.ps1 -Url "..." -Mode mp3 -BitrateK 128
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Url,
    [string]$Mode = 'video',
    [int]$MaxRes = 1080,
    [string]$Codec = 'h264',
    [int]$BitrateK = 192,
    [switch]$ProbeOnly,
    [switch]$SkipProbe,
    [string]$RevealPath,
    [switch]$UpdateYtdlp
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$hostExe = Join-Path $PSScriptRoot 'VideoToolkitHost.exe'
if (-not (Test-Path -LiteralPath $hostExe)) { throw "Нет $hostExe — сначала скомпилируйте host" }

$psi = [System.Diagnostics.ProcessStartInfo]::new($hostExe)
$psi.UseShellExecute = $false
$psi.RedirectStandardInput = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.CreateNoWindow = $true
$psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
$psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
$p = [System.Diagnostics.Process]::Start($psi)
$inStream = $p.StandardInput.BaseStream
$outStream = $p.StandardOutput.BaseStream

function Send-Frame($obj) {
    $json = $obj | ConvertTo-Json -Compress -Depth 8
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $len = [BitConverter]::GetBytes([int]$bytes.Length)
    $inStream.Write($len, 0, 4); $inStream.Write($bytes, 0, $bytes.Length); $inStream.Flush()
}

function Read-Frame {
    $lenBuf = New-Object byte[] 4
    $off = 0
    while ($off -lt 4) { $r = $outStream.Read($lenBuf, $off, 4 - $off); if ($r -le 0) { return $null }; $off += $r }
    $len = [BitConverter]::ToInt32($lenBuf, 0)
    $buf = New-Object byte[] $len
    $off = 0
    while ($off -lt $len) { $r = $outStream.Read($buf, $off, $len - $off); if ($r -le 0) { return $null }; $off += $r }
    $txt = [System.Text.Encoding]::UTF8.GetString($buf)
    return ($txt | ConvertFrom-Json -Depth 20)
}

Send-Frame @{ id = 1; cmd = 'ping' }
$ping = Read-Frame
"PING: host=$($ping.data.host) v$($ping.data.version) pwsh=$($ping.data.pwsh)"

if ($UpdateYtdlp) {
    Send-Frame @{ id = 78; cmd = 'update' }
    $ur = Read-Frame
    "UPDATE: " + ($ur | ConvertTo-Json -Compress -Depth 5)
    try { $p.StandardInput.Close() } catch {}
    if (-not $p.WaitForExit(5000)) { try { $p.Kill() } catch {} }
    exit 0
}

if ($RevealPath) {
    Send-Frame @{ id = 77; cmd = 'reveal'; path = $RevealPath }
    $rr = Read-Frame
    "REVEAL: " + ($rr | ConvertTo-Json -Compress -Depth 4)
    try { $p.StandardInput.Close() } catch {}
    if (-not $p.WaitForExit(5000)) { try { $p.Kill() } catch {} }
    exit 0
}

$probeOk = $false
if ($SkipProbe -and -not $ProbeOnly) { $probeOk = $true }
if (-not $SkipProbe) {
    "PROBE $Url ..."
    Send-Frame @{ id = 2; cmd = 'probe'; url = $Url }
    $pr = Read-Frame
    if ($pr.type -eq 'reply') {
        $d = $pr.data
        "  title: $($d.title)"
        "  uploader: $($d.uploader)  duration: $($d.duration) s  formats: $($d.formats.Count)"
        $d.formats | Where-Object { $_.vcodec -ne 'none' } | ForEach-Object { "    {0,-7} {1}x{2} {3} fps {4} {5}" -f $_.format_id, $_.width, $_.height, $_.fps, $_.vcodec.Split('.')[0], $_.acodec.Split('.')[0] } | Select-Object -First 12
        $probeOk = $true
    } else {
        "  ERROR: $($pr.error)"
        "  log: $($pr.logPath)"
        if ($pr.logTail) { $pr.logTail -split "`n" | Select-Object -Last 3 | ForEach-Object { "    $_" } }
    }
}

if (-not $ProbeOnly -and $probeOk) {
    "DOWNLOAD mode=$Mode maxRes=$MaxRes codec=$Codec bitrateK=$BitrateK ..."
    Send-Frame @{ id = 3; cmd = 'download'; url = $Url; mode = $Mode; maxRes = $MaxRes; codec = $Codec; bitrateK = $BitrateK }
    $lastPct = -1
    while ($true) {
        $m = Read-Frame
        if ($null -eq $m) { "  (host closed stdout)"; break }
        if ($m.type -eq 'progress') {
            $pct = [int]$m.percent
            if ($m.phase -ne 'download' -or ($pct % 10 -eq 0 -and $pct -ne $lastPct)) { "  [$($m.phase)] $pct%" }
            $lastPct = $pct
        } elseif ($m.type -eq 'done') {
            "  DONE: $($m.file) ($([math]::Round($m.size/1MB,2)) МБ)"
            break
        } elseif ($m.type -eq 'error') {
            "  ERROR: $($m.error)"
            "  log: $($m.logPath)"
            if ($m.logTail) { $m.logTail -split "`n" | Select-Object -Last 6 | ForEach-Object { "    $_" } }
            break
        } else { "  $($m | ConvertTo-Json -Compress -Depth 4)" }
    }
}

try { $p.StandardInput.Close() } catch {}
if (-not $p.WaitForExit(5000)) { try { $p.Kill() } catch {} }
$errText = $p.StandardError.ReadToEnd()
if ($errText) { "STDERR: $errText" }
"host exit=$($p.ExitCode)"
