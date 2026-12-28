# Video Toolkit

[![AI pair programmer: DeepSeek](https://img.shields.io/badge/AI_pair_programming-DeepSeek-4D6BFE?style=flat-square)](CONTRIBUTORS.md)
[![Contributors](https://img.shields.io/badge/contributors-garmad0n%20%2B%20DeepSeek%20AI-4D6BFE?style=flat-square)](CONTRIBUTORS.md)

Расширение для Chromium-браузеров (Chrome, Helium, Edge, Brave), которое добавляет на YouTube кнопку **«Скачать»**: выбор качества видео или звука (MP3/M4A), прогресс и автоматическое открытие Проводника с готовым файлом.

Исходники лежат в репозитории, а готовые сборки и обновления публикуются в разделе **[Releases](../../releases/latest)**.

## Установка (Windows 10/11 x64)

1. Скачайте `VideoToolkit-portable-<версия>.zip` из последнего Release и распакуйте в постоянную папку, например `C:\VideoToolkit`.
2. Установите **PowerShell 7**: `winget install --id Microsoft.PowerShell -e` (или из Microsoft Store), затем откройте терминал заново.
3. Запустите `install.cmd` из распакованной папки. Он зарегистрирует native host и фоновый помощник для показа файла в Проводнике.
4. В браузере откройте `helium://extensions` / `chrome://extensions` / `edge://extensions`, включите «Режим разработчика» и нажмите **«Загрузить распакованное расширение»**, выбрав папку `video-toolkit\extension`.
5. На YouTube кнопка **«Скачать»** находится слева от лайка под видео. В Shorts нажмите на стрелку над лайком.

Подробная инструкция для получателя — `README-INSTALL.txt` внутри архива.

## Обновление

- **yt-dlp** обновляется сам: кнопка «Обновить yt-dlp» внизу панели или автоматически при ошибке YouTube «Sign in to confirm you're not a bot». Если версия уже последняя, включается запасной режим `web_embedded` / `mweb` (до 1080p).
- **Возрастные видео** (`Sign in to confirm your age`): расширение берёт cookies домена `youtube.com` из текущего профиля браузера (разрешение `cookies`) и передаёт их native host; yt-dlp получает временный Netscape cookie-файл, который удаляется сразу после команды. Нужно быть залогиненным в YouTube в этом браузере.
- **Код программы** — через GitHub Releases: запустите `update-from-github.cmd` в папке установки. Скрипт проверит последний релиз, скачает `VideoToolkit-update-<версия>.zip`, сверит SHA-256 и применит его через `update.ps1` с резервной копией и перезапуском watcher. Ручной вариант того же обновления — `update.cmd` из архива обновления.

## Структура репозитория

- `video-toolkit/extension/` — MV3-расширение (`manifest.json`, `background.js`, `ui.js`, `content.js`, `host/VideoToolkitHost.cs`, `install.ps1`, watcher).
- `video-toolkit/dl.ps1`, `probe.ps1`, `to-mp3.ps1` — скачивание и утилиты.
- `video-toolkit/updater/` — `update.ps1` (применение ZIP-обновления), `update-from-github.ps1` (проверка GitHub Releases и загрузка обновления), `update.cmd`, `update-from-github.cmd`.
- `packaging/` — шаблоны `install.cmd`, `README-INSTALL.txt`, `THIRD-PARTY-NOTICES.txt` для portable-сборки.
- `scripts/build-release.ps1` — сборка Release: компилирует `VideoToolkitHost.exe` из C#, собирает portable-ZIP, update-ZIP и `update.json` с SHA-256.

## Сборка релиза

На машине для сборки нужны:
- Windows и `csc.exe` из .NET Framework 4.x (`C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe`);
- папка `bin/` рядом с репозиторием с `yt-dlp.exe`, `deno\deno.exe`, `ff\ffmpeg-9.1-essentials_build\...` (или укажите `-BinDir`).

```powershell
# версия берётся из video-toolkit/extension/manifest.json
.\scripts\build-release.ps1 -BinDir "..\bin"
```

Результат — в `dist/`: `VideoToolkit-portable-<версия>.zip`, `VideoToolkit-update-<версия>.zip`, `update.json`.

Публикация (GitHub CLI):
```powershell
gh release create v1.3.0 dist/VideoToolkit-update-1.3.0.zip dist/VideoToolkit-portable-1.3.0.zip dist/update.json --title "Video Toolkit 1.3.0"
```

## Лицензия

Код — по MIT (см. `LICENSE`). Сторонние компоненты (`yt-dlp`, Deno, FFmpeg) распространяются под своими лицензиями — см. `packaging/THIRD-PARTY-NOTICES.txt`.

## Авторы

| Участник | Роль |
|---|---|
| **garmad0n** | Автор идеи, владелец проекта: постановка задач, тестирование, эксплуатация, публикация релизов |
| 🤖 **DeepSeek (AI assistant)** | AI-соавтор: архитектура, код расширения и native host, PowerShell-утилиты, сборка релизов, документация |

Подробнее — [`CONTRIBUTORS.md`](CONTRIBUTORS.md).
