<#
.SYNOPSIS
    Устанавливает native messaging host для расширения Video Toolkit (Chrome / Edge / Chromium / Brave).

.DESCRIPTION
    Делает три вещи (всё в HKCU, права администратора не нужны):
      1. При необходимости компилирует host\VideoToolkitHost.exe из VideoToolkitHost.cs (csc.exe из .NET Framework).
      2. Пишет host\com.videotoolkit.host.json с абсолютным путём к exe и allowed_origins для ID расширения
         (ID детерминирован ключом "key" из manifest.json).
      3. Создаёт ключи реестра HKCU\Software\<Браузер>\NativeMessagingHosts\com.videotoolkit.host.

    После этого расширение нужно один раз загрузить в браузере:
      chrome://extensions (или edge://extensions) → включить «Режим разработчика» → «Загрузить распакованное расширение» → выбрать эту папку.

.PARAMETER Uninstall
    Удалить ключи реестра и файл манифеста хоста (само расширение остаётся в браузере).

.EXAMPLE
    .\install.ps1
.EXAMPLE
    .\install.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$extDir = $PSScriptRoot
$hostDir = Join-Path $extDir 'host'
$hostExe = Join-Path $hostDir 'VideoToolkitHost.exe'
$hostCs = Join-Path $hostDir 'VideoToolkitHost.cs'
$hostManifest = Join-Path $hostDir 'com.videotoolkit.host.json'
$hostName = 'com.videotoolkit.host'
$manifestJson = Join-Path $extDir 'manifest.json'

# Для скачивания/показа файла хост запускает PowerShell 7 (pwsh). Без него набор работать не будет.
if (-not (Get-Command pwsh -ErrorAction SilentlyContinue)) {
    Write-Host 'ВНИМАНИЕ: не найден PowerShell 7 (pwsh). Установите его: winget install --id Microsoft.PowerShell -e' -ForegroundColor Yellow
    Write-Host 'После установки закройте и заново откройте терминал, затем перезапустите install.ps1.' -ForegroundColor Yellow
}

$browsers = [ordered]@{
    'Chrome'   = 'HKCU:\Software\Google\Chrome\NativeMessagingHosts'
    'Edge'     = 'HKCU:\Software\Microsoft\Edge\NativeMessagingHosts'
    'Chromium' = 'HKCU:\Software\Chromium\NativeMessagingHosts'
    'Brave'    = 'HKCU:\Software\BraveSoftware\Brave-Browser\NativeMessagingHosts'
}

$taskName = 'VideoToolkitRevealWatcher'
$legacyTask = 'VideoToolkitReveal'

if ($Uninstall) {
    foreach ($tn in @($taskName, $legacyTask)) {
        try {
            if (Get-ScheduledTask -TaskName $tn -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $tn -Confirm:$false; "Удалена задача Планировщика: $tn" }
        } catch { "Не удалось удалить задачу ${tn}: $($_.Exception.Message)" }
    }
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*reveal-watcher.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue; "Остановлен watcher pid=$($_.ProcessId)" }
    foreach ($name in $browsers.Keys) {
        $key = Join-Path $browsers[$name] $hostName
        if (Test-Path $key) { Remove-Item -Path $key -Recurse -Force; "Удалён ключ [$name]: $key" }
        else { "Ключа [$name] нет: $key" }
    }
    if (Test-Path -LiteralPath $hostManifest) { Remove-Item -LiteralPath $hostManifest -Force; "Удалён $hostManifest" }
    "Готово: native host отключён. Само расширение при необходимости удалите на странице chrome://extensions."
    exit 0
}

if (-not (Test-Path -LiteralPath $manifestJson)) { throw "Нет manifest.json рядом со скриптом: $manifestJson" }
$manifest = Get-Content -LiteralPath $manifestJson -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $manifest.key) { throw 'В manifest.json нет поля "key" — невозможно вычислить ID расширения' }
$extId = & {
    $spki = [Convert]::FromBase64String($manifest.key)
    $sha = [System.Security.Cryptography.SHA256]::HashData($spki)
    $hex = ($sha[0..15] | ForEach-Object { $_.ToString('x2') }) -join ''
    -join ($hex.ToCharArray() | ForEach-Object { $c = [int]$_; if ($c -ge 48 -and $c -le 57) { [char]($c + 49) } else { [char]($c + 10) } })
}

# 1) host exe
if (-not (Test-Path -LiteralPath $hostExe)) {
    $csc = @('C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe', 'C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe') | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $csc) { throw "Нет $hostExe и не найден csc.exe (.NET Framework) для компиляции" }
    if (-not (Test-Path -LiteralPath $hostCs)) { throw "Нет ни $hostExe, ни $hostCs" }
    & $csc /nologo /utf8output /target:exe /optimize+ /out:$hostExe /r:System.Web.Extensions.dll /r:System.Core.dll $hostCs
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $hostExe)) { throw "Не удалось скомпилировать host (csc exit $LASTEXITCODE)" }
    "Скомпилирован $hostExe"
} else {
    "Host найден: $hostExe"
}
New-Item -ItemType Directory -Force -Path (Join-Path $extDir 'logs') | Out-Null

# 2) host manifest
$hostObj = [ordered]@{
    name              = $hostName
    description       = 'Video Toolkit native host: yt-dlp / ffmpeg'
    path              = (Resolve-Path -LiteralPath $hostExe).Path
    type              = 'stdio'
    allowed_origins   = @("chrome-extension://$extId/")
}
$json = $hostObj | ConvertTo-Json -Depth 5
[System.IO.File]::WriteAllText($hostManifest, $json, [System.Text.UTF8Encoding]::new($false))
"Записан $hostManifest"

# 3) registry
foreach ($name in $browsers.Keys) {
    $key = Join-Path $browsers[$name] $hostName
    New-Item -Path $key -Force | Out-Null
    Set-Item -Path $key -Value $hostManifest
    $check = (Get-Item -Path $key).GetValue('')
    if ($check -ne $hostManifest) { throw "Не удалось записать ключ реестра [$name]: $key" }
    "Регистрация [$name]: OK ($key)"
}

# 4) Фоновый помощник показа файла в Проводнике (задача Планировщика при входе в систему).
#    Helium запускает native host в ограниченном контексте: explorer.exe, запущенный из хоста или его дочерних
#    процессов, падает с 0xc0000142. Watcher запускается Планировщиком в обычной интерактивной сессии пользователя
#    и получает задания через reveal-request.txt / reveal-result.txt.
#    Запуск идёт через wscript.exe + run-watcher-hidden.vbs (window style 0): если стартовать powershell.exe напрямую,
#    Windows 11 открывает видимое окно Windows Terminal, хотя у процесса стоит -WindowStyle Hidden.
$taskScript = Join-Path $hostDir 'reveal-watcher.ps1'
$vbsScript = Join-Path $hostDir 'run-watcher-hidden.vbs'
if ((Test-Path -LiteralPath $taskScript) -and (Test-Path -LiteralPath $vbsScript)) {
    try {
        $wscriptExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
        $arg = '//B //Nologo "' + $vbsScript + '"'
        $action = New-ScheduledTaskAction -Execute $wscriptExe -Argument $arg
        $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
            -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Days 3650) `
            -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
        if (Get-ScheduledTask -TaskName $legacyTask -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $legacyTask -Confirm:$false }
        # Перезапустить watcher: wscript запускает powershell скрыто и сразу выходит, поэтому состояние задачи
        # не показатель — ориентируемся на наличие процесса powershell с reveal-watcher.ps1 в командной строке.
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -like '*reveal-watcher.ps1*' } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 500
        Remove-Item (Join-Path $hostDir 'reveal-request.txt'), (Join-Path $hostDir 'reveal-result.txt'), (Join-Path $hostDir 'reveal-request.txt.tmp') -Force -ErrorAction SilentlyContinue
        $startedOk = $false
        $wp = $null
        for ($attempt = 0; $attempt -lt 3 -and -not $startedOk; $attempt++) {
            Start-ScheduledTask -TaskName $taskName
            for ($i = 0; $i -lt 30; $i++) {
                Start-Sleep -Milliseconds 300
                $wp = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like '*reveal-watcher.ps1*' } | Select-Object -First 1
                if ($wp) { $startedOk = $true; break }
            }
        }
        if ($startedOk) {
            "Фоновый помощник показа [$taskName]: работает скрыто (PID $($wp.ProcessId), без окна терминала; при входе в систему)"
        } else {
            Write-Host "ВНИМАНИЕ: задача $taskName зарегистрирована, но watcher сейчас не запущен. Перезапустите install.ps1 или войдите в систему заново." -ForegroundColor Yellow
        }
    } catch {
        Write-Host "ВНИМАНИЕ: не удалось зарегистрировать задачу ${taskName}: $($_.Exception.Message)" -ForegroundColor Yellow
        Write-Host 'Автопоказ в Проводнике может не работать; перезапустите install.ps1 ещё раз.' -ForegroundColor Yellow
    }
} else {
    Write-Host "ВНИМАНИЕ: нет $taskScript или $vbsScript — задача автопоказа не зарегистрирована" -ForegroundColor Yellow
}

Write-Host ''
Write-Host "ID расширения: $extId" -ForegroundColor Green
Write-Host "Папка расширения: $extDir"
Write-Host ''
Write-Host 'Остался один шаг в браузере (один раз):'
Write-Host '  1. Откройте chrome://extensions (или edge://extensions).'
Write-Host '  2. Включите «Режим разработчика» (Developer mode).'
Write-Host '  3. Нажмите «Загрузить распакованное расширение» (Load unpacked).'
Write-Host "  4. Выберите папку: $extDir"
Write-Host 'После загрузки на страницах YouTube появится плавающая кнопка «Скачать».'
