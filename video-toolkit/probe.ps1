<#
.SYNOPSIS
    Короткая человекочитаемая сводка о медиафайле (через ffprobe).

.EXAMPLE
    .\probe.ps1 "..\downloads\video.mp4"
    .\probe.ps1 "C:\Users\i4209\Downloads\song.mp3"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Path
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$root = Split-Path -Parent $PSScriptRoot
$ffprobe = Get-ChildItem (Join-Path $root 'bin\ff') -Recurse -Filter 'ffprobe.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $ffprobe) { throw 'Не найден ffprobe в bin\ff' }

$item = Get-Item -LiteralPath $Path
$json = & $ffprobe.FullName -v error -print_format json -show_format -show_streams $item.FullName 2>$null | Out-String | ConvertFrom-Json
if (-not $json) { throw "ffprobe не смог прочитать файл: $($item.FullName)" }

$dur = 0.0
if ($json.format.duration) { $dur = [double]$json.format.duration }
$ts = [TimeSpan]::FromSeconds($dur)
$durStr = if ($ts.TotalHours -ge 1) { '{0}:{1:00}:{2:00}' -f [int]$ts.TotalHours, $ts.Minutes, $ts.Seconds } else { '{0}:{1:00}' -f [int]$ts.TotalMinutes, $ts.Seconds }
$br = 0; if ($json.format.bit_rate) { $br = [int]([double]$json.format.bit_rate / 1000) }

Write-Host ('Файл:      {0}' -f $item.FullName)
Write-Host ('Размер:    {0} МБ' -f [Math]::Round($item.Length / 1MB, 2))
Write-Host ('Контейнер: {0}' -f $json.format.format_name)
Write-Host ('Длит-сть:  {0} ({1:N2} с)' -f $durStr, $dur)
Write-Host ('Битрейт:   {0} кбит/с' -f $br)
Write-Host 'Потоки:'
foreach ($s in $json.streams) {
    if ($s.codec_type -eq 'video') {
        $fps = ''
        if ($s.r_frame_rate -and $s.r_frame_rate -ne '0/0') {
            $p = $s.r_frame_rate -split '/'
            if ($p.Count -eq 2 -and [double]$p[1] -gt 0) { $fps = ' @ {0} fps' -f [Math]::Round([double]$p[0] / [double]$p[1], 3) }
        }
        $vbr = if ($s.bit_rate) { ', ~{0} кбит/с' -f [int]([double]$s.bit_rate / 1000) } else { '' }
        Write-Host ('  #{0} видео: {1} {2}x{3}{4}{5}' -f $s.index, $s.codec_name, $s.width, $s.height, $fps, $vbr)
    }
    elseif ($s.codec_type -eq 'audio') {
        $abr = if ($s.bit_rate) { ', ~{0} кбит/с' -f [int]([double]$s.bit_rate / 1000) } else { '' }
        Write-Host ('  #{0} звук:  {1}, {2} Гц, {3} канал(ов){4}' -f $s.index, $s.codec_name, $s.sample_rate, $s.channels, $abr)
    }
    else {
        Write-Host ('  #{0} {1}: {2}' -f $s.index, $s.codec_type, $s.codec_name)
    }
}
