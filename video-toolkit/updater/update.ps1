# Video Toolkit — обновление уже установленной копии до версии из этого архива.
# Работает в двух раскладках:
#   1) update-архив:  <этот файл> + payload\video-toolkit\... + payload\bin\yt-dlp.exe
#   2) полный архив:  <этот файл> рядом с video-toolkit\... и bin\yt-dlp.exe
# Папка установки ищется в реестре native host / задаче Планировщика; можно указать -InstallDir.
param([string]$InstallDir)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Get-ManifestVersion([string]$root) {
    try { return (Get-Content (Join-Path $root 'video-toolkit\extension\manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json).version } catch { return '?' }
}

# --- где лежат новые файлы ---
$payloadDir = Join-Path $PSScriptRoot 'payload'
if (Test-Path -LiteralPath (Join-Path $payloadDir 'video-toolkit\extension\manifest.json')) { $srcRoot = $payloadDir }
elseif (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'video-toolkit\extension\manifest.json')) { $srcRoot = $PSScriptRoot }
else { throw 'Не найдены новые файлы (video-toolkit\extension\manifest.json). Распакуйте update-архив целиком.' }
$newVersion = Get-ManifestVersion $srcRoot

# --- поиск установленной копии ---
function Find-InstallRoot {
    $keys = @(
        'HKCU:\Software\Chromium\NativeMessagingHosts\com.videotoolkit.host',
        'HKCU:\Software\Google\Chrome\NativeMessagingHosts\com.videotoolkit.host',
        'HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\com.videotoolkit.host',
        'HKCU:\Software\BraveSoftware\Brave-Browser\NativeMessagingHosts\com.videotoolkit.host'
    )
    foreach ($k in $keys) {
        try {
            if (-not (Test-Path -LiteralPath $k)) { continue }
            $man = (Get-Item -LiteralPath $k).GetValue('')
            if (-not $man) { continue }
            $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $man)))
            if (Test-Path -LiteralPath (Join-Path $root 'video-toolkit\extension\manifest.json')) { return $root }
        } catch { }
    }
    try {
        $task = Get-ScheduledTask -TaskName 'VideoToolkitRevealWatcher' -ErrorAction Stop
        foreach ($a in $task.Actions) {
            if ($a.Arguments -match '"([^"]+run-watcher-hidden\.vbs)"') {
                $vbs = $Matches[1]
                $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $vbs)))
                if (Test-Path -LiteralPath (Join-Path $root 'video-toolkit\extension\manifest.json')) { return $root }
            }
        }
    } catch { }
    return $null
}

if (-not $InstallDir) { $InstallDir = Find-InstallRoot }
if (-not $InstallDir) {
    Write-Host 'Не удалось автоматически найти установленный Video Toolkit.' -ForegroundColor Yellow
    $InstallDir = Read-Host 'Укажите папку установки (внутри должны быть bin и video-toolkit)'
}
if (-not $InstallDir) { throw 'Папка установки не указана.' }
$InstallDir = $InstallDir.Trim().Trim('"')
if (-not (Test-Path -LiteralPath $InstallDir)) { throw "Папка не найдена: $InstallDir" }
$root = (Resolve-Path -LiteralPath $InstallDir).Path
if (-not (Test-Path -LiteralPath (Join-Path $root 'video-toolkit\extension\manifest.json'))) { throw "В папке $root нет video-toolkit\extension\manifest.json. Укажите корень установки VideoToolkit." }
if (-not (Test-Path -LiteralPath (Join-Path $root 'bin\yt-dlp.exe'))) { throw "В папке $root нет bin\yt-dlp.exe. Укажите корень установки VideoToolkit." }

if (-not (Get-Command pwsh -ErrorAction SilentlyContinue)) { throw 'Нужен PowerShell 7 (pwsh). Установите: winget install --id Microsoft.PowerShell -e' }

$oldVersion = Get-ManifestVersion $root
Write-Host ('Найдена установка: {0}' -f $root)
Write-Host ('Версия: {0}  →  {1}' -f $oldVersion, $newVersion)
if ($oldVersion -eq $newVersion) { Write-Host 'Версия уже совпадает с архивом — файлы всё равно обновлю (это безопасно).' -ForegroundColor DarkGray }

$busy = Get-Process VideoToolkitHost, yt-dlp -ErrorAction SilentlyContinue
if ($busy) {
    Write-Host 'Сейчас работает загрузка или native host. Дождитесь окончания скачивания и запустите update.cmd ещё раз.' -ForegroundColor Yellow
    exit 1
}

# --- резервная копия расширения и yt-dlp ---
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = Join-Path $root ('update-backup-' + $stamp)
try {
    New-Item -ItemType Directory -Force -Path (Join-Path $backup 'video-toolkit'), (Join-Path $backup 'bin') | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'video-toolkit\extension') -Destination (Join-Path $backup 'video-toolkit\extension') -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $root 'bin\yt-dlp.exe') -Destination (Join-Path $backup 'bin\yt-dlp.exe') -Force
    Write-Host ('Резервная копия: {0}' -f $backup) -ForegroundColor DarkGray
} catch {
    Write-Host ('Не удалось сделать резервную копию: {0}' -f $_.Exception.Message) -ForegroundColor Yellow
    exit 1
}

# --- копируем новые файлы поверх (логи и downloads не трогаем) ---
Write-Host 'Копирую новые файлы...'
Copy-Item -Path (Join-Path $srcRoot 'video-toolkit\*') -Destination (Join-Path $root 'video-toolkit') -Recurse -Force
Copy-Item -LiteralPath (Join-Path $srcRoot 'bin\yt-dlp.exe') -Destination (Join-Path $root 'bin\yt-dlp.exe') -Force
foreach ($f in 'README-INSTALL.txt','THIRD-PARTY-NOTICES.txt','install.cmd','update.cmd','update.ps1','README-UPDATE.txt','update-from-github.cmd','update-from-github.ps1') {
    $sf = Join-Path $srcRoot $f
    if (Test-Path -LiteralPath $sf) { Copy-Item -LiteralPath $sf -Destination (Join-Path $root $f) -Force }
}

# --- перерегистрируем host/watcher и проверяем ---
Write-Host 'Перерегистрирую native host и фоновый помощник...'
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'video-toolkit\extension\install.ps1')
if ($LASTEXITCODE -ne 0) { throw "install.ps1 завершился с кодом $LASTEXITCODE. Резервная копия: $backup" }

$after = Get-ManifestVersion $root
$ytVer = ''
try {
    $tmpDir = Join-Path $root 'bin\tmp'
    New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
    $oldTmp = $env:TMP; $oldTemp = $env:TEMP
    try {
        $env:TMP = $tmpDir; $env:TEMP = $tmpDir
        $ytVer = (& (Join-Path $root 'bin\yt-dlp.exe') --version 2>$null | Select-Object -Last 1).Trim()
    } finally { $env:TMP = $oldTmp; $env:TEMP = $oldTemp }
} catch { }
$watcher = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like '*reveal-watcher.ps1*' } | Select-Object -First 1

Write-Host ''
Write-Host ('ГОТОВО: Video Toolkit {0} → {1}, yt-dlp {2}' -f $oldVersion, $after, $ytVer) -ForegroundColor Green
if ($watcher) { Write-Host ('Фоновый помощник работает скрыто (PID {0}).' -f $watcher.ProcessId) } else { Write-Host 'ВНИМАНИЕ: watcher не запущен — перезапустите install.cmd.' -ForegroundColor Yellow }
Write-Host ''
Write-Host 'Осталось перезагрузить расширение в браузере:' -ForegroundColor Yellow
Write-Host '  1. Откройте helium://extensions (или chrome://extensions / edge://extensions).'
Write-Host '  2. На карточке Video Toolkit нажмите кнопку обновления ↻.'
Write-Host '  3. Обновите страницу YouTube (F5). Внизу панели появится кнопка «Обновить yt-dlp».'
Write-Host ('Резервную копию можно удалить позже: {0}' -f $backup) -ForegroundColor DarkGray
exit 0
