<#
.SYNOPSIS
    Превращает видео (или любой медиафайл со звуком) в MP3.

.DESCRIPTION
    Берёт звуковую дорожку, кодирует в MP3 (libmp3lame, CBR), сохраняет рядом
    с исходником (или туда, куда указано в -Out).

    Если ffmpeg не может писать в целевую папку (на этой машине это бывало с
    C:\Users\...\Downloads — "Permission denied"), файл сначала пишется во
    временную папку workspace, а затем копируется через PowerShell. Если и
    копирование не удалось, результат остаётся в ..\downloads.

.PARAMETER Path
    Исходный файл.

.PARAMETER BitrateK
    Битрейт MP3 в кбит/с (по умолчанию 192). Для исходников с низким битрейтом
    (например, AAC 45 кбит/с) достаточно 128.

.PARAMETER Out
    Полный путь к результату. По умолчанию — рядом с исходником, то же имя с .mp3.

.PARAMETER Force
    Перезаписать существующий MP3 (по умолчанию создаётся имя с суффиксом " (2)").

.EXAMPLE
    .\to-mp3.ps1 "C:\Users\i4209\Downloads\clip.mp4"
.EXAMPLE
    .\to-mp3.ps1 "..\downloads\video.mp4" -BitrateK 128 -Out "..\downloads\audio.mp3"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Path,

    [ValidateRange(32, 320)]
    [int]$BitrateK = 192,

    [string]$Out,

    [switch]$Force
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$root = Split-Path -Parent $PSScriptRoot
$ffmpeg = Get-ChildItem (Join-Path $root 'bin\ff') -Recurse -Filter 'ffmpeg.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
$ffprobe = Get-ChildItem (Join-Path $root 'bin\ff') -Recurse -Filter 'ffprobe.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $ffmpeg -or -not $ffprobe) { throw 'Не найден ffmpeg/ffprobe в bin\ff' }

$src = (Get-Item -LiteralPath $Path).FullName

$srcInfo = & $ffprobe.FullName -v error -print_format json -show_format -show_streams $src 2>$null | Out-String | ConvertFrom-Json
$srcAudio = $srcInfo.streams | Where-Object { $_.codec_type -eq 'audio' } | Select-Object -First 1
if (-not $srcAudio) { throw "В файле нет звуковой дорожки: $src" }
$srcDur = [double]$srcInfo.format.duration

if (-not $Out) {
    $dir = Split-Path -Parent $src
    $base = [IO.Path]::GetFileNameWithoutExtension($src)
    $Out = Join-Path $dir ($base + '.mp3')
    if ((Test-Path -LiteralPath $Out) -and (-not $Force)) {
        $n = 2
        while (Test-Path -LiteralPath (Join-Path $dir ("$base ($n).mp3"))) { $n++ }
        $Out = Join-Path $dir ("$base ($n).mp3")
    }
}

Write-Host ('Исходник: {0}' -f $src)
Write-Host ('  звук: {0}, {1} Гц, {2} канал(ов), ~{3} кбит/с, {4:N2} с' -f $srcAudio.codec_name, $srcAudio.sample_rate, $srcAudio.channels, [int]([double]$srcAudio.bit_rate / 1000), $srcDur)

$tmpDir = Join-Path $root 'bin\tmp'
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
$tmpOut = Join-Path $tmpDir ('to-mp3-' + [guid]::NewGuid().ToString('N') + '.mp3')

& $ffmpeg.FullName -y -hide_banner -loglevel error -i $src -vn -map 0:a:0 -c:a libmp3lame -b:a "${BitrateK}k" -id3v2_version 3 -map_metadata 0 $tmpOut
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tmpOut)) { throw "ffmpeg не смог сконвертировать (код $LASTEXITCODE)" }

$final = $Out
try {
    Copy-Item -LiteralPath $tmpOut -Destination $Out -Force -ErrorAction Stop
}
catch {
    $fallbackDir = Join-Path $root 'downloads'
    New-Item -ItemType Directory -Force -Path $fallbackDir | Out-Null
    $final = Join-Path $fallbackDir ([IO.Path]::GetFileName($Out))
    Copy-Item -LiteralPath $tmpOut -Destination $final -Force
    Write-Host ('ВНИМАНИЕ: не удалось записать в {0} ({1}). Файл сохранён в {2}' -f $Out, $_.Exception.Message, $final) -ForegroundColor Yellow
}
Remove-Item -LiteralPath $tmpOut -Force -ErrorAction SilentlyContinue

$resInfo = & $ffprobe.FullName -v error -print_format json -show_format -show_streams $final 2>$null | Out-String | ConvertFrom-Json
$resAudio = $resInfo.streams | Select-Object -First 1
$resDur = [double]$resInfo.format.duration
$resItem = Get-Item -LiteralPath $final

Write-Host ''
Write-Host ('ГОТОВО: {0}' -f $resItem.FullName) -ForegroundColor Green
Write-Host ('  MP3 | {0} Гц | {1} канал(ов) | ~{2} кбит/с | {3:N2} с | {4} КБ' -f $resAudio.sample_rate, $resAudio.channels, [int]([double]$resAudio.bit_rate / 1000), $resDur, [Math]::Round($resItem.Length / 1KB, 1))
Write-Host ('FILE={0}' -f $resItem.FullName)
