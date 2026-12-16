# Builds Video Toolkit release artifacts from this repository.
# Usage: .\scripts\build-release.ps1 [-BinDir ..\bin] [-OutDir .\dist] [-Repository garmad0n/video-toolkit] [-SkipPortable]
param(
    [string]$BinDir,
    [string]$OutDir,
    [string]$Repository = 'garmad0n/video-toolkit',
    [switch]$SkipPortable
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$repo = Split-Path -Parent $PSScriptRoot
if (-not $BinDir) { $BinDir = Join-Path (Split-Path -Parent $repo) 'bin' }
if (-not $OutDir) { $OutDir = Join-Path $repo 'dist' }
$BinDir = (Resolve-Path -LiteralPath $BinDir).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$version = (Get-Content (Join-Path $repo 'video-toolkit\extension\manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json).version
$tag = "v$version"
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "Не найден $csc" }
Write-Host "Building Video Toolkit $version"

$buildDir = Join-Path $repo 'build'
if (Test-Path $buildDir) { Remove-Item -LiteralPath $buildDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null

# --- 1. compile host exe ---
$hostSrcDir = Join-Path $repo 'video-toolkit\extension\host'
$stageHost = Join-Path $buildDir 'hostbuild'
New-Item -ItemType Directory -Force -Path $stageHost | Out-Null
Copy-Item (Join-Path $hostSrcDir 'VideoToolkitHost.cs') $stageHost -Force
$hostExe = Join-Path $stageHost 'VideoToolkitHost.exe'
& $csc /nologo /utf8output /target:exe /optimize+ /out:$hostExe /r:System.Web.Extensions.dll /r:System.Core.dll (Join-Path $stageHost 'VideoToolkitHost.cs') | Select-Object -First 10
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $hostExe)) { throw "csc failed ($LASTEXITCODE)" }
Write-Host 'Host compiled OK'

# --- 2. portable root staging ---
$portable = Join-Path $buildDir 'VideoToolkit'
$vt = Join-Path $portable 'video-toolkit'
$ext = Join-Path $vt 'extension'
New-Item -ItemType Directory -Force -Path $ext, (Join-Path $vt 'updater'), (Join-Path $portable 'bin\deno'), (Join-Path $portable 'bin\ff') | Out-Null
# root docs & commands
foreach ($f in 'install.cmd','README-INSTALL.txt','THIRD-PARTY-NOTICES.txt') { Copy-Item (Join-Path $repo ('packaging\' + $f)) $portable -Force }
Copy-Item (Join-Path $repo 'video-toolkit\updater\*') $portable -Force
# scripts + extension source
Copy-Item (Join-Path $repo 'video-toolkit\*.ps1') $vt -Force
Copy-Item (Join-Path $repo 'video-toolkit\extension\*') $ext -Recurse -Force
Copy-Item $hostExe (Join-Path $ext 'host\VideoToolkitHost.exe') -Force
# updater source also inside video-toolkit\updater for reference (harmless)
Copy-Item (Join-Path $repo 'video-toolkit\updater\*') (Join-Path $vt 'updater') -Force
# binaries
Copy-Item (Join-Path $BinDir 'yt-dlp.exe') (Join-Path $portable 'bin\yt-dlp.exe') -Force
Copy-Item (Join-Path $BinDir 'deno\deno.exe') (Join-Path $portable 'bin\deno\deno.exe') -Force
$ffSrc = Get-ChildItem (Join-Path $BinDir 'ff') -Directory | Where-Object Name -like 'ffmpeg-*' | Select-Object -First 1
if (-not $ffSrc) { throw 'Не найдена папка bin\ff\ffmpeg-*' }
$ffDst = Join-Path $portable ('bin\ff\' + $ffSrc.Name)
New-Item -ItemType Directory -Force -Path (Join-Path $ffDst 'bin') | Out-Null
foreach ($f in 'ffmpeg.exe','ffprobe.exe') { Copy-Item (Join-Path $ffSrc.FullName ('bin\' + $f)) (Join-Path $ffDst ('bin\' + $f)) -Force }
foreach ($f in 'LICENSE','README.txt') { $s = Join-Path $ffSrc.FullName $f; if (Test-Path $s) { Copy-Item $s $ffDst -Force } }

# --- 3. update payload staging ---
$updRootName = "VideoToolkit-update-$version"
$updRoot = Join-Path $buildDir $updRootName
$payload = Join-Path $updRoot 'payload'
New-Item -ItemType Directory -Force -Path (Join-Path $payload 'bin'), (Join-Path $payload 'video-toolkit') | Out-Null
foreach ($f in 'update.cmd','update.ps1','README-UPDATE.txt','update-from-github.cmd','update-from-github.ps1') { Copy-Item (Join-Path $repo ('video-toolkit\updater\' + $f)) $updRoot -Force }
foreach ($f in 'README-INSTALL.txt','THIRD-PARTY-NOTICES.txt','install.cmd','update.cmd','update.ps1','README-UPDATE.txt','update-from-github.cmd','update-from-github.ps1') { Copy-Item (Join-Path $portable $f) (Join-Path $payload $f) -Force }
Copy-Item (Join-Path $portable 'bin\yt-dlp.exe') (Join-Path $payload 'bin\yt-dlp.exe') -Force
Copy-Item (Join-Path $vt 'dl.ps1'), (Join-Path $vt 'probe.ps1'), (Join-Path $vt 'to-mp3.ps1') (Join-Path $payload 'video-toolkit') -Force
Copy-Item $ext (Join-Path $payload 'video-toolkit\extension') -Recurse -Force

# --- 4. archives + update.json ---
$updZip = Join-Path $OutDir ("VideoToolkit-update-$version.zip")
if (Test-Path $updZip) { Remove-Item $updZip -Force }
Compress-Archive -LiteralPath $updRoot -DestinationPath $updZip -CompressionLevel Optimal
$updHash = (Get-FileHash -LiteralPath $updZip -Algorithm SHA256).Hash
if (-not $SkipPortable) {
    $portZip = Join-Path $OutDir ("VideoToolkit-portable-$version.zip")
    if (Test-Path $portZip) { Remove-Item $portZip -Force }
    Compress-Archive -LiteralPath $portable -DestinationPath $portZip -CompressionLevel Optimal
    Write-Host ("Portable: {0} ({1:N1} MB)" -f $portZip, ((Get-Item $portZip).Length / 1MB))
}
$meta = [ordered]@{
    version    = $version
    tag        = $tag
    url        = "https://github.com/$Repository/releases/download/$tag/VideoToolkit-update-$version.zip"
    sha256     = $updHash
    size       = (Get-Item $updZip).Length
    published  = (Get-Date).ToString('yyyy-MM-dd')
    repository = $Repository
    notes      = "Video Toolkit $version"
}
$meta | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutDir 'update.json') -Encoding UTF8
Write-Host ("Update:   {0} ({1:N2} MB)" -f $updZip, ((Get-Item $updZip).Length / 1MB))
Write-Host ("SHA-256:  {0}" -f $updHash)
Remove-Item -LiteralPath $buildDir -Recurse -Force -ErrorAction SilentlyContinue
