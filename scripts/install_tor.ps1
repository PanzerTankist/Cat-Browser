<#
.SYNOPSIS
    Скачивает официальный Tor Expert Bundle (Windows x64) с torproject.org
    и устанавливает минимальный набор (tor.exe + geoip) в <TargetDir>\tor.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$TargetDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$CacheDir = Join-Path $RepoRoot "cache"
New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null

$torDst = Join-Path $TargetDir "tor"
if (Test-Path (Join-Path $torDst "tor.exe")) {
    Write-Host "  -> Tor уже установлен в $torDst" -ForegroundColor Gray
    exit 0
}

Write-Host "`n[CAT TOR] Поиск последней версии официального Tor Expert Bundle (Windows x64)..." -ForegroundColor Cyan
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$page = (Invoke-WebRequest -Uri "https://www.torproject.org/download/tor/" -UseBasicParsing).Content
$match = [regex]::Match($page, 'href="([^"]*tor-expert-bundle-windows-x86_64-[0-9\.]+[^"]*\.tar\.gz)"', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
if (-not $match.Success) {
    throw "Не удалось найти ссылку на tor-expert-bundle-windows-x86_64 на torproject.org"
}

$url = $match.Groups[1].Value
if ($url.StartsWith("/")) {
    $url = "https://www.torproject.org$url"
}
$fileName  = [System.IO.Path]::GetFileName($url)
$cacheFile = Join-Path $CacheDir $fileName

if (-not (Test-Path $cacheFile)) {
    Write-Host "  -> Скачивание $fileName с torproject.org..." -ForegroundColor Gray
    Invoke-WebRequest -Uri $url -OutFile $cacheFile -UseBasicParsing
} else {
    Write-Host "  -> Используется кэш: $cacheFile" -ForegroundColor Gray
}

$tmpDir = Join-Path $env:TEMP ("cat_tor_extract_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
try {
    Write-Host "  -> Распаковка tor.exe и баз GeoIP..." -ForegroundColor Gray
    & tar.exe -xzf $cacheFile -C $tmpDir
    if ($LASTEXITCODE -ne 0) {
        throw "tar.exe завершился с кодом $LASTEXITCODE"
    }

    New-Item -ItemType Directory -Path $torDst -Force | Out-Null

    $torBinDir = Join-Path $tmpDir "tor"
    if (-not (Test-Path (Join-Path $torBinDir "tor.exe"))) {
        $foundExe = Get-ChildItem $tmpDir -Filter "tor.exe" -Recurse | Select-Object -First 1
        if (-not $foundExe) { throw "tor.exe не найден в архиве Tor Expert Bundle." }
        $torBinDir = $foundExe.DirectoryName
    }

    # Копируем tor.exe и нужные DLL (без тяжёлых лишних утилит)
    Copy-Item (Join-Path $torBinDir "tor.exe") -Destination $torDst -Force
    Get-ChildItem $torBinDir -Filter "*.dll" -ErrorAction SilentlyContinue | ForEach-Object {
        Copy-Item $_.FullName -Destination $torDst -Force
    }

    # Копируем geoip / geoip6 (если есть в data\)
    foreach ($geo in @("geoip", "geoip6")) {
        $geoFile = Get-ChildItem $tmpDir -Filter $geo -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($geoFile) {
            Copy-Item $geoFile.FullName -Destination (Join-Path $torDst $geo) -Force
        }
    }

    Write-Host "  -> Tor установлен в $torDst (tor.exe готов)" -ForegroundColor Green
} finally {
    Remove-Item $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
}
