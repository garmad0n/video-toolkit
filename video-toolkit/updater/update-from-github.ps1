# Video Toolkit — обновление до последнего GitHub Release.
# Запускается вручную (update-from-github.cmd) или из консоли:
#   pwsh -NoProfile -ExecutionPolicy Bypass -File .\update-from-github.ps1 [-CheckOnly] [-InstallDir "C:\VideoToolkit"]
param(
    [string]$Repository = 'garmad0n/video-toolkit',
    [switch]$CheckOnly,
    [string]$InstallDir
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Get-ManifestVersion([string]$root) {
    try { return (Get-Content (Join-Path $root 'video-toolkit\extension\manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json).version } catch { return '?' }
}
function Parse-Ver([string]$v) {
    $n = $null; $x = $v.Trim().TrimStart('v','V')
    if ([version]::TryParse($x, [ref]$n)) { return $n }
    return [version]'0.0'
}

if (-not $InstallDir) {
    $candidates = @($PSScriptRoot, (Split-Path -Parent $PSScriptRoot))
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $c 'video-toolkit\extension\manifest.json')) { $InstallDir = $c; break }
    }
}
if (-not $InstallDir) { throw 'Не найдена папка установки Video Toolkit. Запустите скрипт из папки установки или укажите -InstallDir.' }
$InstallDir = (Resolve-Path -LiteralPath ($InstallDir.Trim().Trim('"'))).Path
if (-not (Test-Path -LiteralPath (Join-Path $InstallDir 'video-toolkit\extension\manifest.json'))) { throw "В $InstallDir нет video-toolkit\extension\manifest.json" }
$current = Get-ManifestVersion $InstallDir

Write-Host ('Video Toolkit: установлена версия {0}' -f $current)
Write-Host ('Проверяю последний релиз GitHub: {0} ...' -f $Repository)
$headers = @{ 'User-Agent' = 'VideoToolkit-Updater'; 'Accept' = 'application/vnd.github+json' }
$rel = Invoke-RestMethod -Uri ("https://api.github.com/repos/$Repository/releases/latest") -Headers $headers -TimeoutSec 30
$latest = ([string]$rel.tag_name).TrimStart('v')

if ((Parse-Ver $latest) -le (Parse-Ver $current)) {
    Write-Host ('Установлена последняя версия: {0}' -f $current) -ForegroundColor Green
    exit 0
}
Write-Host ('Доступно обновление: {0}  →  {1}' -f $current, $latest) -ForegroundColor Yellow
if ($CheckOnly) { exit 0 }

$assetJson = $rel.assets | Where-Object { $_.name -eq 'update.json' } | Select-Object -First 1
if (-not $assetJson) { throw 'В последнем релизе нет asset update.json' }
$meta = Invoke-RestMethod -Uri $assetJson.browser_download_url -Headers $headers -TimeoutSec 30
if ([string]$meta.version -ne $latest) { throw "update.json: версия $($meta.version) не совпадает с тегом $latest" }
$zipUrl = [string]$meta.url
$expected = ([string]$meta.sha256).ToLowerInvariant()
if (-not $zipUrl -or -not $expected) { throw 'update.json: нет url или sha256' }

$tmpRoot = Join-Path ([IO.Path]::GetTempPath()) ('vt-update-' + [guid]::NewGuid().ToString('N').Substring(0,8))
New-Item -ItemType Directory -Force -Path $tmpRoot | Out-Null
try {
    $zipPath = Join-Path $tmpRoot 'update.zip'
    Write-Host 'Скачиваю архив обновления...'
    Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -Headers $headers -TimeoutSec 300 -UseBasicParsing
    $actual = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) { throw "SHA-256 не совпадает: ожидался $expected, получен $actual" }
    Write-Host 'SHA-256 OK. Распаковываю...'
    Expand-Archive -LiteralPath $zipPath -DestinationPath $tmpRoot -Force
    $updScript = Get-ChildItem -LiteralPath $tmpRoot -Recurse -Filter 'update.ps1' | Where-Object { $_.DirectoryName -like '*VideoToolkit-update-*' } | Select-Object -First 1
    if (-not $updScript) { throw 'В архиве обновления нет update.ps1' }
    & pwsh -NoProfile -ExecutionPolicy Bypass -File $updScript.FullName -InstallDir $InstallDir
    if ($LASTEXITCODE -ne 0) { throw "update.ps1 завершился с кодом $LASTEXITCODE" }
    Write-Host ''
    Write-Host ('Обновление до {0} установлено. Перезагрузите расширение в браузере (кнопка ↻) и обновите вкладку YouTube (F5).' -f $latest) -ForegroundColor Green
}
finally {
    try { Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}
exit 0
