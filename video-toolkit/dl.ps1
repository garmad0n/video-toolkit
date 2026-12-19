<#
.SYNOPSIS
    Скачивает видео или звук с YouTube (и других сайтов, которые понимает yt-dlp).

.DESCRIPTION
    Один вызов делает всё: берёт локальные yt-dlp + Deno + ffmpeg из ..\bin,
    выбирает лучший формат (по умолчанию до 1080p, H.264/AAC в MP4),
    склеивает видео и звук, проверяет результат через ffprobe и делает превью-кадр.

    Плейлисты по умолчанию игнорируются (скачивается только видео из ссылки).
    Это защищает от бесконечных YouTube-радио (list=RD...), которые подсовывает YouTube Music.

.PARAMETER Url
    Одна или несколько ссылок.

.PARAMETER Mode
    video (по умолчанию) — MP4 с видео и звуком;
    mp3  — только звук в MP3 (перекодируется через libmp3lame);
    m4a  — только звук в m4a без перекодирования (быстро, без потери качества).

.PARAMETER MaxRes
    Максимальная «короткая сторона» кадра. 1080 → для горизонтальных 1920x1080,
    для вертикальных Shorts 1080x1920. Работает и для квадратных.

.PARAMETER Codec
    Предпочтительный видеокодек: h264 (по умолчанию, максимальная совместимость),
    av1 (самый компактный), vp9 (webm), best (на усмотрение yt-dlp).
    Если выбранного кодека у видео нет, yt-dlp молча возьмёт следующий лучший.

.PARAMETER OutDir
    Куда сохранять. По умолчанию ..\downloads.

.PARAMETER Name
    Своё имя файла без расширения (удобно для одного ролика).

.PARAMETER BitrateK
    Битрейт MP3 в кбит/с (по умолчанию 192). Для MP3-режима.

.PARAMETER Playlist
    Разрешить скачивание всего плейлиста (по умолчанию — нет).

.PARAMETER Archive
    Не качать повторно то, что уже есть в video-toolkit\archive.txt.

.PARAMETER NoPreview
    Не делать превью-кадр.

.EXAMPLE
    .\dl.ps1 "https://www.youtube.com/watch?v=XXXXXXXXXXX"
.EXAMPLE
    .\dl.ps1 "https://youtu.be/XXXXXXXXXXX" -Mode mp3 -BitrateK 192
.EXAMPLE
    .\dl.ps1 "https://www.youtube.com/shorts/XXXXXXXXXXX" -MaxRes 1080 -Codec av1
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string[]]$Url,

    [ValidateSet('video', 'mp3', 'm4a')]
    [string]$Mode = 'video',

    [ValidateRange(144, 4320)]
    [int]$MaxRes = 1080,

    [ValidateSet('h264', 'av1', 'vp9', 'best')]
    [string]$Codec = 'h264',

    [string]$OutDir,

    [string]$Name,

    [ValidateRange(32, 320)]
    [int]$BitrateK = 192,

    [switch]$Playlist,
    [switch]$Archive,
    [switch]$NoPreview,
    [switch]$Force,
    [string]$CookiesPath
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$root   = Split-Path -Parent $PSScriptRoot
$ytdlp  = Join-Path $root 'bin\yt-dlp.exe'
$denoDir = Join-Path $root 'bin\deno'

if (-not (Test-Path -LiteralPath $ytdlp)) { throw "Не найден yt-dlp: $ytdlp" }
if (-not (Test-Path -LiteralPath (Join-Path $denoDir 'deno.exe'))) {
    throw "Не найден Deno: $denoDir\deno.exe. Без него YouTube отвечает 'Please sign in' даже на публичные видео."
}

$ffmpeg = Get-ChildItem (Join-Path $root 'bin\ff') -Recurse -Filter 'ffmpeg.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
$ffprobe = Get-ChildItem (Join-Path $root 'bin\ff') -Recurse -Filter 'ffprobe.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $ffmpeg -or -not $ffprobe) { throw 'Не найден ffmpeg/ffprobe в bin\ff' }
$ffBin = $ffmpeg.DirectoryName

# Deno обязан быть в PATH — иначе не решится JS-челлендж YouTube.
$env:PATH = "$denoDir;$env:PATH"

# TEMP держим внутри workspace: PyInstaller-yt-dlp не умеет распаковываться в системный TEMP под DSH.
$tmp = Join-Path $root 'bin\tmp'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$env:TMP = $tmp
$env:TEMP = $tmp
$cacheDir = Join-Path $tmp 'cache'

if (-not $OutDir) { $OutDir = Join-Path $root 'downloads' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path
$previewsDir = Join-Path $OutDir 'previews'

$template = if ($Name) { Join-Path $OutDir ($Name + '.%(ext)s') } else { Join-Path $OutDir '%(title)s [%(id)s].%(ext)s' }

function Get-Fps([string]$rate) {
    if (-not $rate) { return $null }
    $parts = $rate -split '/'
    if ($parts.Count -eq 2) {
        $num = [double]$parts[0]; $den = [double]$parts[1]
        if ($den -gt 0 -and $num -gt 0) { return [Math]::Round($num / $den, 3) }
    }
    $v = 0.0
    if ([double]::TryParse($rate, [ref]$v)) { return $v }
    return $null
}

function Format-Duration([double]$sec) {
    $ts = [TimeSpan]::FromSeconds($sec)
    if ($ts.TotalHours -ge 1) { return ('{0}:{1:00}:{2:00}' -f [int]$ts.TotalHours, $ts.Minutes, $ts.Seconds) }
    return ('{0}:{1:00}' -f [int]$ts.TotalMinutes, $ts.Seconds)
}

$started = Get-Date

foreach ($u in $Url) {
    $u = $u.Trim()
    if (-not $u) { continue }

    $baseArgs = @('--ffmpeg-location', $ffBin, '--cache-dir', $cacheDir, '--no-mtime', '--newline')
    if (-not $Playlist) { $baseArgs += '--no-playlist' }
    if ($Force) { $baseArgs += '--force-overwrites' }
    if ($Archive) { $baseArgs += @('--download-archive', (Join-Path $PSScriptRoot 'archive.txt')) }
    if ($CookiesPath -and (Test-Path -LiteralPath $CookiesPath)) { $baseArgs += @('--cookies', $CookiesPath) }
    $baseArgs += @('-o', $template)

    # Сначала штатный набор клиентов YouTube. Если YouTube отвечает bot-check
    # («Sign in to confirm you're not a bot»), пробуем запасные player clients:
    # web_embedded (muxed HLS до 1080p) и mweb (360p progressive).
    $clientStrategies = if ($u -match 'youtube\.com|youtu\.be') { @($null, 'web_embedded', 'mweb') } else { @($null) }
    $ok = $false
    foreach ($client in $clientStrategies) {
        $ypArgs = @($baseArgs)
        if ($client) { $ypArgs += @('--extractor-args', "youtube:player_client=$client") }
        switch ($Mode) {
            'video' {
                $sort = "res:$MaxRes"
                $merge = 'mp4'
                switch ($Codec) {
                    'h264' { $sort += ',vcodec:h264'; $merge = 'mp4' }
                    'av1'  { $sort += ',vcodec:av01'; $merge = 'mp4' }
                    'vp9'  { $sort += ',vcodec:vp9';  $merge = 'webm' }
                    'best' { }
                }
                if ($client) {
                    # У запасных клиентов форматы muxed (видео+звук одним потоком, обычно HLS).
                    $ypArgs += @('-f', 'b', '-S', $sort, '--merge-output-format', $merge)
                } else {
                    # ba[ext=m4a] — AAC-звук как в обычном MP4 (совместимость с Windows/браузерами);
                    # Opus в MP4 играет не везде, поэтому он только запасной вариант.
                    $ypArgs += @('-f', 'bv*+ba[ext=m4a]/bv*+ba/b', '-S', $sort, '--merge-output-format', $merge)
                }
            }
            'mp3' {
                if ($client) {
                    # У запасных клиентов нет audio-only: берём лёгкий muxed-поток ~360p и извлекаем звук.
                    $ypArgs += @('-f', 'b', '-S', 'res:360', '-x', '--audio-format', 'mp3', '--audio-quality', "${BitrateK}K")
                } else {
                    $ypArgs += @('-f', 'ba/b', '-x', '--audio-format', 'mp3', '--audio-quality', "${BitrateK}K")
                }
            }
            'm4a' {
                if ($client) {
                    $ypArgs += @('-f', 'b', '-S', 'res:360', '-x', '--audio-format', 'm4a')
                } else {
                    $ypArgs += @('-f', 'ba[ext=m4a]/ba')
                }
            }
        }
        if ($client) { Write-Host "[пробую запасной player_client=$client]" -ForegroundColor DarkGray }
        $ypArgs += $u
        & $ytdlp @ypArgs
        if ($LASTEXITCODE -eq 0) { $ok = $true; break }
        if ($client) { Write-Host "player_client=$client завершился с кодом $LASTEXITCODE" -ForegroundColor DarkGray }
    }
    if (-not $ok) {
        Write-Host "ОШИБКА: yt-dlp не смог скачать $u (все варианты клиентов не сработали)" -ForegroundColor Red
        continue
    }
}

# --- что появилось нового: сводка + превью ---
$extRe = '^\.(mp4|mkv|webm|mov|mp3|m4a|opus|ogg)$'
$newFiles = @(Get-ChildItem -LiteralPath $OutDir -File -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -ge $started.AddSeconds(-3) -and $_.Extension -match $extRe })

if ($newFiles.Count -eq 0) {
    Write-Host 'Новых файлов не появилось (возможно, всё уже было скачано или ссылка не дала результата).'
    exit 0
}

foreach ($f in $newFiles) {
    $json = & $ffprobe -v error -print_format json -show_format -show_streams $f.FullName 2>$null | Out-String | ConvertFrom-Json
    $dur = [double]$json.format.duration
    $mb = [Math]::Round($f.Length / 1MB, 2)
    $v = $json.streams | Where-Object { $_.codec_type -eq 'video' -and $_.codec_name -ne 'mjpeg' -and $_.codec_name -ne 'png' } | Select-Object -First 1
    $a = $json.streams | Where-Object { $_.codec_type -eq 'audio' } | Select-Object -First 1
    $ext = $f.Extension.TrimStart('.')
    $aname = if ($a) { switch -Wildcard ($a.codec_name) { 'aac' { 'AAC' } 'mp3' { 'MP3' } 'opus' { 'Opus' } 'vorbis' { 'Vorbis' } default { $a.codec_name } } }
    $acodec = if ($a) { ($aname + $(if ($a.channels -eq 1) { ' mono' } elseif ($a.channels -gt 1) { ' ' + $a.channels + 'ch' } else { '' })) } else { 'без звука' }

    Write-Host ''
    Write-Host ('ФАЙЛ: {0}' -f $f.FullName) -ForegroundColor Green
    Write-Host ('  {0} | {1} | {2} | {3} МБ' -f $ext, (Format-Duration $dur), $acodec, $mb) -ForegroundColor DarkGray
    if ($v) {
        $fps = Get-Fps $v.r_frame_rate
        $vcodec = switch -Wildcard ($v.codec_name) { 'h264' { 'H.264' } 'hevc' { 'H.265' } 'av1' { 'AV1' } 'vp9' { 'VP9' } default { $v.codec_name } }
        Write-Host ('  Видео: {0}x{1} @ {2} fps, {3}' -f $v.width, $v.height, $fps, $vcodec)

        if (-not $NoPreview) {
            New-Item -ItemType Directory -Force -Path $previewsDir | Out-Null
            $thumb = Join-Path $previewsDir ($f.BaseName + '.jpg')
            $ts = [Math]::Min([Math]::Max($dur * 0.1, 1.0), 30.0)
            & $ffmpeg -y -v error -ss $ts -i $f.FullName -frames:v 1 -vf "scale='min(1280,iw)':-2,format=yuvj420p" $thumb 2>$null
            if (Test-Path -LiteralPath $thumb) { Write-Host ('  Превью: {0}' -f $thumb) }
        }
    }
    Write-Host ('FILE={0}' -f $f.FullName)
}
