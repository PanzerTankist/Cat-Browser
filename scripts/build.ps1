<#
.SYNOPSIS
    Cat Browser — автоматическая сборка минималистичного браузера поверх Ungoogled Chromium (Windows x64/arm64).

.DESCRIPTION
    1. Запрашивает актуальный (или указанный) релиз ungoogled-software/ungoogled-chromium-windows через GitHub API.
    2. Скачивает портативный .zip архив в .cache/ (с проверкой SHA-256 при наличии) и распаковывает в dist/CatBrowser.
    3. Очищает неиспользуемые локали (оставляет en-US и ru) и лишние бинарники (<350 МБ).
    4. Применяет config/initial_preferences (DuckDuckGo или Brave Search) строго в UTF-8 без BOM.
    5. Встраивает блокировщик Cat Shield (или uBlock Origin Lite), темы и Switch-Theme.cmd.
    6. Генерирует иконку cat.ico + плитки VisualElements, патчит PE-метаданные (rcedit),
       вшивает иконку в cat.exe (IDR_MAINFRAME) и chrome.dll (ID 101 — Windows Taskbar!),
       патчит локали (.pak) и встраивает нативную Новую вкладку прямо в resources.pak.
    7. Компилирует нативный GUI-лаунчер CatBrowser.exe и создаёт ярлык Cat Browser.lnk.

.EXAMPLE
    .\scripts\build.ps1 -KeepCache
    .\scripts\build.ps1 -SearchEngine brave -KeepCache
#>

[CmdletBinding()]
param(
    [string]$Version = "latest",

    [ValidateSet("x64", "arm64")]
    [string]$Architecture = "x64",

    [ValidateSet("duckduckgo", "brave")]
    [string]$SearchEngine = "duckduckgo",

    [string[]]$KeepLocales = @("en-US", "ru"),

    [switch]$KeepCache,
    [switch]$SkipAdblock,
    [switch]$SkipRebrand,
    [switch]$SkipPakPatch
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# ---------------------------------------------------------------------------
# Пути проекта
# ---------------------------------------------------------------------------
$RepoRoot    = Split-Path -Parent $PSScriptRoot
$ConfigDir   = Join-Path $RepoRoot "config"
$AssetsDir   = Join-Path $RepoRoot "assets"
$UiSrcDir    = Join-Path $RepoRoot "ui"
$ExtSrcDir   = Join-Path $RepoRoot "extensions"
$ThemesSrc   = Join-Path $RepoRoot "themes"
$ToolsDir    = Join-Path $RepoRoot "tools"
$CacheDir    = Join-Path $RepoRoot ".cache"
$TmpDir      = Join-Path $RepoRoot ".tmp"
$DistRoot    = Join-Path $RepoRoot "dist"
$DistDir     = Join-Path $DistRoot "CatBrowser"

$Utf8NoBom   = New-Object System.Text.UTF8Encoding($false)

Add-Type -AssemblyName System.IO.Compression.FileSystem

function Write-Step {
    param([string]$Message)
    Write-Host "`n[CAT BUILD] $Message" -ForegroundColor Cyan
}

function Write-Info {
    param([string]$Message)
    Write-Host "  -> $Message" -ForegroundColor Gray
}

function Write-Warn {
    param([string]$Message)
    Write-Host "  [!] $Message" -ForegroundColor Yellow
}

function Get-DirectorySizeMB {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return 0 }
    $bytes = (Get-ChildItem -Path $Path -Recurse -File -ErrorAction SilentlyContinue |
              Measure-Object -Property Length -Sum).Sum
    if (-not $bytes) { return 0 }
    return [math]::Round($bytes / 1MB, 2)
}

function Get-GitHubHeaders {
    $headers = @{
        "User-Agent" = "Cat-Browser-Builder/1.2"
        "Accept"     = "application/vnd.github+json"
    }
    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN)) {
        $headers["Authorization"] = "Bearer $($env:GITHUB_TOKEN)"
    }
    return $headers
}

# ---------------------------------------------------------------------------
# 1. Получение метаданных релиза Ungoogled Chromium for Windows
# ---------------------------------------------------------------------------
function Resolve-UngoogledRelease {
    param([string]$RequestedVersion, [string]$Arch)

    $apiBase = "https://api.github.com/repos/ungoogled-software/ungoogled-chromium-windows/releases"
    $apiUrl  = if ($RequestedVersion -eq "latest") { "$apiBase/latest" } else { "$apiBase/tags/$RequestedVersion" }

    Write-Step "Запрос релиза Ungoogled Chromium ($RequestedVersion / $Arch)..."
    Write-Info "API: $apiUrl"

    $release = Invoke-RestMethod -Uri $apiUrl -Headers (Get-GitHubHeaders) -Method Get

    $zipPattern = "^ungoogled-chromium_.*_windows_$([regex]::Escape($Arch))\.zip$"
    $zipAsset   = $release.assets | Where-Object { $_.name -match $zipPattern } | Select-Object -First 1

    if (-not $zipAsset) {
        $available = ($release.assets | ForEach-Object { $_.name }) -join ", "
        throw "Не найден портативный ZIP для архитектуры '$Arch' в релизе '$($release.tag_name)'. Доступные файлы: $available"
    }

    $shaAsset = $release.assets | Where-Object { $_.name -eq "$($zipAsset.name).sha256" } | Select-Object -First 1
    $expectedSha256 = $null

    if ($shaAsset) {
        $shaText = (Invoke-RestMethod -Uri $shaAsset.browser_download_url -Headers (Get-GitHubHeaders)).Trim()
        if ($shaText -match "([0-9a-fA-F]{64})") {
            $expectedSha256 = $Matches[1].ToLowerInvariant()
        }
    } elseif ($release.body -and ($release.body -match "([0-9a-fA-F]{64})\s+\*?$([regex]::Escape($zipAsset.name))")) {
        $expectedSha256 = $Matches[1].ToLowerInvariant()
    }

    return [PSCustomObject]@{
        TagName        = $release.tag_name
        AssetName      = $zipAsset.name
        DownloadUrl    = $zipAsset.browser_download_url
        SizeMB         = [math]::Round($zipAsset.size / 1MB, 2)
        ExpectedSha256 = $expectedSha256
    }
}

# ---------------------------------------------------------------------------
# 2. Скачивание и верификация архива
# ---------------------------------------------------------------------------
function Get-ReleaseArchive {
    param([PSCustomObject]$ReleaseInfo)

    if (-not (Test-Path $CacheDir)) {
        New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null
    }

    $zipPath = Join-Path $CacheDir $ReleaseInfo.AssetName

    if (Test-Path $zipPath) {
        Write-Step "Найден кэшированный архив: $($ReleaseInfo.AssetName)"
    } else {
        Write-Step "Скачивание $($ReleaseInfo.AssetName) (~$($ReleaseInfo.SizeMB) МБ)..."
        $tmpDownload = "$zipPath.part"
        if (Test-Path $tmpDownload) { Remove-Item $tmpDownload -Force }

        Invoke-WebRequest -Uri $ReleaseInfo.DownloadUrl -OutFile $tmpDownload -Headers (Get-GitHubHeaders)
        Move-Item -Path $tmpDownload -Destination $zipPath -Force
    }

    $actualSha256 = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Info "SHA-256: $actualSha256"

    if ($ReleaseInfo.ExpectedSha256) {
        if ($actualSha256 -ne $ReleaseInfo.ExpectedSha256) {
            Remove-Item $zipPath -Force
            throw "Ошибка контрольной суммы SHA-256! Ожидалось: $($ReleaseInfo.ExpectedSha256), получено: $actualSha256"
        }
        Write-Info "Контрольная сумма SHA-256 подтверждена."
    }

    return $zipPath
}

# ---------------------------------------------------------------------------
# 3. Распаковка с выравниванием корневой директории
# ---------------------------------------------------------------------------
function Expand-ChromiumArchive {
    param([string]$ZipPath)

    Write-Step "Распаковка в $DistDir..."

    if (Test-Path $TmpDir)  { Remove-Item $TmpDir -Recurse -Force }
    if (Test-Path $DistDir) { Remove-Item $DistDir -Recurse -Force }

    New-Item -ItemType Directory -Path $TmpDir -Force | Out-Null
    New-Item -ItemType Directory -Path $DistRoot -Force | Out-Null

    [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $TmpDir)

    $chromeExe = Get-ChildItem -Path $TmpDir -Filter "chrome.exe" -Recurse -File | Select-Object -First 1
    if (-not $chromeExe) {
        throw "В распакованном архиве не найден chrome.exe!"
    }

    Move-Item -Path $chromeExe.Directory.FullName -Destination $DistDir -Force
    if (Test-Path $TmpDir) { Remove-Item $TmpDir -Recurse -Force }

    Write-Info "Распаковано успешно. Исходный размер: $(Get-DirectorySizeMB $DistDir) МБ"
}

# ---------------------------------------------------------------------------
# 4. Очистка лишних локалей и неиспользуемых бинарников
# ---------------------------------------------------------------------------
function Remove-ChromiumBloat {
    param([string[]]$AllowedLocales)

    Write-Step "Очистка неиспользуемых локалей и лишних компонентов..."

    $localesDir = Join-Path $DistDir "locales"
    if (Test-Path $localesDir) {
        $keepFiles = $AllowedLocales | ForEach-Object { "$_.pak" }
        $removedCount = 0
        Get-ChildItem -Path $localesDir -Filter "*.pak" -File | ForEach-Object {
            if ($keepFiles -notcontains $_.Name) {
                Remove-Item $_.FullName -Force
                $removedCount++
            }
        }
        Write-Info "Удалено лишних локалей: $removedCount (оставлены: $($AllowedLocales -join ', '))"
    }

    foreach ($file in @("chrome_pwa_launcher.exe", "notification_helper.exe", "elevation_service.exe")) {
        $target = Join-Path $DistDir $file
        if (Test-Path $target) {
            Remove-Item $target -Force
            Write-Info "Удалён лишний бинарник: $file"
        }
    }

    Write-Info "Размер после очистки: $(Get-DirectorySizeMB $DistDir) МБ"
}

# ---------------------------------------------------------------------------
# 5. Инъекция initial_preferences (UTF-8 без BOM)
# ---------------------------------------------------------------------------
function Install-InitialPreferences {
    param([string]$Engine)

    Write-Step "Установка config/initial_preferences (поиск: $Engine)..."

    $srcPrefs = Join-Path $ConfigDir "initial_preferences"
    if (-not (Test-Path $srcPrefs)) {
        throw "Не найден файл конфигурации: $srcPrefs"
    }

    $rawJson = [System.IO.File]::ReadAllText($srcPrefs, $Utf8NoBom)
    $prefsObj = $rawJson | ConvertFrom-Json

    if ($Engine -eq "brave") {
        $prefsObj.default_search_provider_data.template_url_data = [PSCustomObject]@{
            short_name           = "Brave Search"
            keyword              = "brv"
            url                  = "https://search.brave.com/search?q={searchTerms}"
            favicon_url          = "https://cdn.search.brave.com/serp/v2/_app/immutable/assets/favicon-32x32.B2iBzfE_.png"
            safe_for_autoreplace = $false
            prepopulate_id       = 109
        }
    }

    $finalJson = $prefsObj | ConvertTo-Json -Depth 16
    $dstPrefs  = Join-Path $DistDir "initial_preferences"
    [System.IO.File]::WriteAllText($dstPrefs, $finalJson, $Utf8NoBom)
    Write-Info "Записан $dstPrefs (UTF-8 без BOM)"
}

# ---------------------------------------------------------------------------
# 6. uBlock Origin Lite (MV3), Cat Browser Identity и темы
# ---------------------------------------------------------------------------
function Expand-Crx3ToDirectory {
    param([string]$CrxPath, [string]$OutDir)

    $bytes = [System.IO.File]::ReadAllBytes($CrxPath)
    # CRX3 magic: "Cr24" (4) + version=3 (4) + header_len (4) + header_bytes -> ZIP
    if ($bytes.Length -lt 16 -or $bytes[0] -ne 0x43 -or $bytes[1] -ne 0x72 -or $bytes[2] -ne 0x32 -or $bytes[3] -ne 0x34) {
        throw "Неверный формат CRX3."
    }
    $headerLen = [BitConverter]::ToUInt32($bytes, 8)
    $zipOffset = 12 + [int]$headerLen
    $zipTmp    = "$CrxPath.zip"

    $fs = [System.IO.File]::Open($zipTmp, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $fs.Write($bytes, $zipOffset, $bytes.Length - $zipOffset)
    $fs.Dispose()

    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipTmp, $OutDir)
    Remove-Item $zipTmp -Force -ErrorAction SilentlyContinue

    # _metadata из CWS CRX3 мешает загрузке как unpacked extension — удаляем
    $metaDir = Join-Path $OutDir "_metadata"
    if (Test-Path $metaDir) { Remove-Item $metaDir -Recurse -Force }
}

function Install-UBlockOriginLite {
    param([string]$ExtDstRoot, [string]$MajorVersion)

    Write-Step "Загрузка uBlock Origin Lite (MV3)..."
    if (-not (Test-Path $CacheDir)) { New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null }

    $tmpExt = Join-Path $TmpDir "ubol_unpack"
    if (Test-Path $tmpExt) { Remove-Item $tmpExt -Recurse -Force }
    New-Item -ItemType Directory -Path $tmpExt -Force | Out-Null

    $loaded = $false
    $tagLabel = ""

    # 1. Основной источник: GitHub uBlockOrigin/uBOL-home (последние 10 релизов, т.к. latest бывает Firefox-only)
    try {
        $rels = Invoke-RestMethod -Uri "https://api.github.com/repos/uBlockOrigin/uBOL-home/releases?per_page=10" -Headers (Get-GitHubHeaders) -Method Get
        $matchedRel = $null
        $asset = $null
        foreach ($r in $rels) {
            $cand = $r.assets | Where-Object { $_.name -match "^uBOLite_.*\.chromium(\.mv3)?\.zip$" } | Select-Object -First 1
            if ($cand) {
                $matchedRel = $r
                $asset = $cand
                break
            }
        }

        if ($asset) {
            $zipPath = Join-Path $CacheDir $asset.name
            if (Test-Path $zipPath) {
                Write-Info "Используется кэш uBOLite: $($asset.name)"
            } else {
                Write-Info "Скачивание $($asset.name) ($([math]::Round($asset.size / 1MB, 2)) МБ)..."
                $tmpPart = "$zipPath.part"
                if (Test-Path $tmpPart) { Remove-Item $tmpPart -Force }
                Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $tmpPart -Headers (Get-GitHubHeaders)
                Move-Item -Path $tmpPart -Destination $zipPath -Force
            }
            [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $tmpExt)
            $tagLabel = $matchedRel.tag_name
            $loaded = $true
        }
    } catch {
        Write-Warn "GitHub uBOL-home недоступен ($($_.Exception.Message)) — пробуем Chrome Web Store CRX..."
    }

    # 2. Резервный источник: официальный Chrome Web Store CRX3 (ID: ddkjiahejlhfcafbddmgiahcphecmpfh)
    if (-not $loaded) {
        $cwsId  = "ddkjiahejlhfcafbddmgiahcphecmpfh"
        $crxUrl = "https://clients2.google.com/service/update2/crx?response=redirect&acceptformat=crx2,crx3&prodversion=$MajorVersion.0.0.0&x=id%3D$cwsId%26installsource%3Dondemand%26uc"
        $crxPath = Join-Path $CacheDir "uBOLite_cws.crx"
        if (-not (Test-Path $crxPath)) {
            Write-Info "Скачивание uBlock Origin Lite из Chrome Web Store..."
            Invoke-WebRequest -Uri $crxUrl -OutFile $crxPath -Headers @{ "User-Agent" = "Mozilla/5.0" }
        }
        Expand-Crx3ToDirectory -CrxPath $crxPath -OutDir $tmpExt
        $tagLabel = "ChromeWebStore"
        $loaded = $true
    }

    $manifest = Get-ChildItem -Path $tmpExt -Filter "manifest.json" -Recurse -File | Select-Object -First 1
    if (-not $manifest) { throw "В архиве uBlock Origin Lite не найден manifest.json!" }

    $ublockDst = Join-Path $ExtDstRoot "ublock_ext"
    if (Test-Path $ublockDst) { Remove-Item $ublockDst -Recurse -Force }
    Move-Item -Path $manifest.Directory.FullName -Destination $ublockDst -Force
    if (Test-Path $tmpExt) { Remove-Item $tmpExt -Recurse -Force }

    Write-Info "uBlock Origin Lite ($tagLabel) установлен в extensions\ublock_ext"
    return "ublock_ext"
}

function Install-CatIdentity {
    param([string]$ExtDstRoot, [string]$MajorVersion)

    $src = Join-Path $ExtSrcDir "cat_identity"
    if (-not (Test-Path (Join-Path $src "manifest.json"))) { return $null }

    $dst = Join-Path $ExtDstRoot "cat_identity"
    if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
    Copy-Item -Path $src -Destination $dst -Recurse -Force

    foreach ($file in @("headers.json", "identity.js")) {
        $p = Join-Path $dst $file
        if (Test-Path $p) {
            $txt = [System.IO.File]::ReadAllText($p, $Utf8NoBom).Replace("__MAJOR__", $MajorVersion)
            [System.IO.File]::WriteAllText($p, $txt, $Utf8NoBom)
        }
    }

    Write-Info "Cat Browser Identity (v$MajorVersion.0.0.0) установлен в extensions\cat_identity"
    return "cat_identity"
}

function Install-BundledExtensions {
    param([string]$BuildVersion)

    $major   = ($BuildVersion -split "\.")[0]
    $dstBase = Join-Path $DistDir "extensions"
    if (-not (Test-Path $dstBase)) { New-Item -ItemType Directory -Path $dstBase -Force | Out-Null }

    $installed = [System.Collections.Generic.List[string]]::new()

    if (-not $SkipAdblock) {
        $ubName = Install-UBlockOriginLite -ExtDstRoot $dstBase -MajorVersion $major
        $installed.Add($ubName)
    }

    $idName = Install-CatIdentity -ExtDstRoot $dstBase -MajorVersion $major
    if ($idName) { $installed.Add($idName) }

    $shieldSrc = Join-Path $RepoRoot "extensions\cat_privacy_shield"
    if (Test-Path $shieldSrc) {
        $shieldDst = Join-Path $dstBase "cat_privacy_shield"
        if (Test-Path $shieldDst) { Remove-Item $shieldDst -Recurse -Force }
        Copy-Item -Path $shieldSrc -Destination $shieldDst -Recurse -Force
        Write-Info "Cat Privacy Shield установлен в extensions\cat_privacy_shield"
        $installed.Add("cat_privacy_shield")
    }

    if (Test-Path $ThemesSrc) {
        $themesDst = Join-Path $DistDir "themes"
        if (Test-Path $themesDst) { Remove-Item $themesDst -Recurse -Force }
        Copy-Item -Path $ThemesSrc -Destination $themesDst -Recurse -Force
    }

    $switchScript = Join-Path $PSScriptRoot "switch_theme.ps1"
    if (Test-Path $switchScript) {
        Copy-Item -Path $switchScript -Destination (Join-Path $DistDir "Switch-Theme.ps1") -Force
        $switchCmd = "@echo off`r`npowershell -ExecutionPolicy Bypass -File `"%~dp0Switch-Theme.ps1`"`r`n"
        [System.IO.File]::WriteAllText((Join-Path $DistDir "Switch-Theme.cmd"), $switchCmd, $Utf8NoBom)
    }

    $proxyScript = Join-Path $PSScriptRoot "set_proxy.ps1"
    if (Test-Path $proxyScript) {
        Copy-Item -Path $proxyScript -Destination (Join-Path $DistDir "Set-Proxy.ps1") -Force
        $proxyCmd = "@echo off`r`npowershell -ExecutionPolicy Bypass -File `"%~dp0Set-Proxy.ps1`"`r`n"
        [System.IO.File]::WriteAllText((Join-Path $DistDir "Set-Proxy.cmd"), $proxyCmd, $Utf8NoBom)
    }

    return $installed.ToArray()
}

# ---------------------------------------------------------------------------
# 7. Иконка cat.ico, PE-ресурсы cat.exe + chrome.dll (Taskbar!) и патчинг .pak
# ---------------------------------------------------------------------------
function Ensure-IconsAndTiles {
    $iconPath  = Join-Path $AssetsDir "icons\cat.ico"
    $tilesSrc  = Join-Path $AssetsDir "VisualElements"
    $genScript = Join-Path $PSScriptRoot "generate_icon.ps1"

    $needsRegen = (-not (Test-Path $iconPath)) -or
                  (-not (Test-Path (Join-Path $tilesSrc "Logo.png"))) -or
                  ((Test-Path $genScript) -and ((Get-Item $genScript).LastWriteTimeUtc -gt (Get-Item $iconPath).LastWriteTimeUtc))

    if ($needsRegen -and (Test-Path $genScript)) {
        Write-Step "Генерация assets/icons/cat.ico и плиток VisualElements..."
        & $genScript
    }

    if (Test-Path $tilesSrc) {
        $tilesDst = Join-Path $DistDir "VisualElements"
        if (-not (Test-Path $tilesDst)) { New-Item -ItemType Directory -Path $tilesDst -Force | Out-Null }
        Copy-Item -Path (Join-Path $tilesSrc "*.png") -Destination $tilesDst -Force
    }
}

function Ensure-Rcedit {
    $rcedit = Join-Path $ToolsDir "rcedit-x64.exe"
    if (Test-Path $rcedit) { return $rcedit }

    $cmd = Get-Command "rcedit-x64.exe", "rcedit.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }

    Write-Info "Скачивание rcedit-x64.exe v2.0.0 (~1.2 МБ)..."
    if (-not (Test-Path $ToolsDir)) { New-Item -ItemType Directory -Path $ToolsDir -Force | Out-Null }
    $tmpRc = "$rcedit.part"
    Invoke-WebRequest -Uri "https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe" -OutFile $tmpRc -Headers (Get-GitHubHeaders)
    Move-Item -Path $tmpRc -Destination $rcedit -Force
    return $rcedit
}

function Invoke-Rebranding {
    param([string]$BuildVersion)

    Write-Step "Ребрендинг бинарника -> cat.exe (Cat Browser)..."

    $chromeExe = Join-Path $DistDir "chrome.exe"
    $catExe    = Join-Path $DistDir "cat.exe"

    if (Test-Path $chromeExe) {
        Rename-Item -Path $chromeExe -NewName "cat.exe" -Force
        Write-Info "Переименован: chrome.exe -> cat.exe"
    }

    Ensure-IconsAndTiles

    $oldVisualManifest = Join-Path $DistDir "chrome.VisualElementsManifest.xml"
    if (Test-Path $oldVisualManifest) { Remove-Item $oldVisualManifest -Force }

    $visualManifestXml = @"
<Application xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <VisualElements
      ShowNameOnSquare150x150Logo="on"
      Square150x150Logo="VisualElements\Logo.png"
      Square70x70Logo="VisualElements\SmallLogo.png"
      ForegroundText="dark"
      BackgroundColor="#FAFAFA"/>
</Application>
"@
    [System.IO.File]::WriteAllText((Join-Path $DistDir "cat.VisualElementsManifest.xml"), $visualManifestXml, $Utf8NoBom)

    if (-not $SkipRebrand) {
        # Блок A: Версия и метаданные cat.exe (rcedit)
        try {
            $rcedit = Ensure-Rcedit
            $cleanVersion = ($BuildVersion -split "-")[0]
            $rcArgs = @(
                $catExe,
                "--set-version-string", "ProductName", "Cat Browser",
                "--set-version-string", "FileDescription", "Cat Browser",
                "--set-version-string", "CompanyName", "Cat Project",
                "--set-version-string", "InternalName", "cat.exe",
                "--set-version-string", "OriginalFilename", "cat.exe",
                "--set-file-version", $cleanVersion,
                "--set-product-version", $cleanVersion
            )
            & $rcedit @rcArgs
            if ($LASTEXITCODE -ne 0) { throw "rcedit вернул код $LASTEXITCODE" }
            Write-Info "PE-метаданные cat.exe пропатчены через rcedit."
        } catch {
            Write-Warn "rcedit: $($_.Exception.Message)"
        }

        # Блок B (независимый!): Иконки cat.exe (Проводник) и chrome.dll ID 101 (Windows Taskbar / Alt+Tab!)
        $iconPath    = Join-Path $AssetsDir "icons\cat.ico"
        $iconPatcher = Join-Path $PSScriptRoot "patch_exe_icon.ps1"
        $chromeDll   = Join-Path $DistDir "chrome.dll"

        if ((Test-Path $iconPath) -and (Test-Path $iconPatcher)) {
            & $iconPatcher -BinaryPath $catExe -IcoPath $iconPath -TargetType ChromiumExe
            if (Test-Path $chromeDll) {
                & $iconPatcher -BinaryPath $chromeDll -IcoPath $iconPath -TargetType ChromiumDll
            }
        }
    }

    if (-not $SkipPakPatch) {
        $patchScript  = Join-Path $PSScriptRoot "patch_resources.py"
        $localesDir   = Join-Path $DistDir "locales"
        $resourcesPak = Join-Path $DistDir "resources.pak"
        $ntpHtml      = Join-Path $UiSrcDir "newtab.html"
        $ntpJs        = Join-Path $UiSrcDir "newtab.js"
        $pyCmd        = Get-Command "python", "py" -ErrorAction SilentlyContinue | Select-Object -First 1

        if ((Test-Path $patchScript) -and $pyCmd) {
            if (Test-Path $localesDir) {
                Write-Step "Патчинг локализационных .pak (Chromium -> Cat Browser)..."
                & $pyCmd.Source $patchScript locales $localesDir
            }
            if ((Test-Path $resourcesPak) -and (Test-Path $ntpHtml) -and (Test-Path $ntpJs)) {
                Write-Step "Встраивание нативной Новой вкладки Cat в resources.pak (без расширений)..."
                & $pyCmd.Source $patchScript ntp $resourcesPak $ntpHtml $ntpJs
            }
            $iconIco = Join-Path $AssetsDir "icons\cat.ico"
            $iconSvg = Join-Path $AssetsDir "icons\cat_logo.svg"
            if ((Test-Path $iconIco) -and (Test-Path $iconSvg)) {
                Write-Step "Замена внутренних логотипов Chromium (Настройки, О браузере, иконки) на Cat Browser..."
                & $pyCmd.Source $patchScript logos $DistDir $iconIco $iconSvg
            }
        } else {
            Write-Warn "Python не найден в PATH — патчинг .pak и нативного NTP пропущен."
        }
    }
}

# ---------------------------------------------------------------------------
# 8. Компиляция нативного лаунчера CatBrowser.exe и создание ярлыка
# ---------------------------------------------------------------------------
function New-Launchers {
    param([string[]]$BundledExtensions, [string]$BuildVersion)

    Write-Step "Компиляция нативного лаунчера CatBrowser.exe и генерация ярлыка..."

    $major     = ($BuildVersion -split "\.")[0]
    $catUA     = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) CatBrowser/$major.0.0.0 Safari/537.36"
    $flagsFile = Join-Path $ConfigDir "null_flags.json"
    $flagsCfg  = ([System.IO.File]::ReadAllText($flagsFile, $Utf8NoBom)) | ConvertFrom-Json

    $flagLines = [System.Collections.Generic.List[string]]::new()
    $flagLines.Add("# Cat Browser launch flags (one flag per line)")
    $flagLines.Add("--user-data-dir=$($flagsCfg.user_data_dir_env)")
    $flagLines.Add("--user-agent=$catUA")
    foreach ($f in $flagsCfg.flags) { $flagLines.Add($f) }
    $flagsTxtPath = Join-Path $DistDir "cat_flags.txt"
    [System.IO.File]::WriteAllText($flagsTxtPath, ($flagLines -join "`r`n") + "`r`n", $Utf8NoBom)

    $launcherCs  = Join-Path $RepoRoot "src\CatLauncher.cs"
    $launcherExe = Join-Path $DistDir "CatBrowser.exe"
    $cscPath     = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    $iconPath    = Join-Path $AssetsDir "icons\cat.ico"

    $launcherReady = $false
    if ((Test-Path $launcherCs) -and (Test-Path $cscPath)) {
        $cscArgs = @("/nologo", "/target:winexe", "/optimize+", "/r:System.Windows.Forms.dll", "/r:System.Drawing.dll", "/out:$launcherExe")
        if (Test-Path $iconPath) { $cscArgs += "/win32icon:$iconPath" }
        $cscArgs += $launcherCs

        & $cscPath @cscArgs
        if ($LASTEXITCODE -eq 0 -and (Test-Path $launcherExe)) {
            $launcherReady = $true
            $kb = [math]::Round((Get-Item $launcherExe).Length / 1KB, 1)
            Write-Info "Скомпилирован нативный лаунчер: $launcherExe ($kb КБ)"
        }
    }

    $torScript = Join-Path $PSScriptRoot "install_tor.ps1"
    if (Test-Path $torScript) {
        try {
            & $torScript -TargetDir $DistDir
        } catch {
            Write-Warn "Не удалось скачать Tor Expert Bundle: $($_.Exception.Message)"
        }
    }
    $torCmd = "@echo off`r`nstart `"`" `"%~dp0CatBrowser.exe`" --tor %*`r`n"
    [System.IO.File]::WriteAllText((Join-Path $DistDir "CatBrowser-Tor.cmd"), $torCmd, $Utf8NoBom)

    $cmdFlags = [System.Collections.Generic.List[string]]::new()
    $cmdFlags.Add("--user-data-dir=`"$($flagsCfg.user_data_dir_env)`"")
    foreach ($f in $flagsCfg.flags) { $cmdFlags.Add($f) }
    if ($BundledExtensions -and $BundledExtensions.Count -gt 0) {
        $extRelCmd = ($BundledExtensions | ForEach-Object { "%~dp0extensions\$_" }) -join ","
        $cmdFlags.Add("--load-extension=`"$extRelCmd`"")
    }
    $cmdLauncher = "@echo off`r`nsetlocal`r`nstart `"`" `"%~dp0cat.exe`" $($cmdFlags -join ' ') %*`r`n"
    $cmdPath = Join-Path $DistDir "Launch-Cat.cmd"
    [System.IO.File]::WriteAllText($cmdPath, $cmdLauncher, $Utf8NoBom)

    $wsh = New-Object -ComObject WScript.Shell
    $lnkPath = Join-Path $DistDir "Cat Browser.lnk"
    $shortcut = $wsh.CreateShortcut($lnkPath)
    $shortcut.WorkingDirectory = $DistDir
    if ($launcherReady) {
        $shortcut.TargetPath = $launcherExe
        $shortcut.Arguments = ""
        $shortcut.IconLocation = "$launcherExe,0"
    } else {
        $shortcut.TargetPath = $cmdPath
        $shortcut.Arguments = ""
        $shortcut.IconLocation = "$(Join-Path $DistDir 'cat.exe'),0"
    }
    $shortcut.Description = "Cat Browser — fast, quiet, minimal"
    $shortcut.Save()
    Write-Info "Создан ярлык: $lnkPath"
}

# ---------------------------------------------------------------------------
# Главный пайплайн сборки
# ---------------------------------------------------------------------------
try {
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    $releaseInfo = Resolve-UngoogledRelease -RequestedVersion $Version -Arch $Architecture
    Write-Info "Выбран релиз: $($releaseInfo.TagName) ($($releaseInfo.AssetName))"

    $zipPath = Get-ReleaseArchive -ReleaseInfo $releaseInfo
    Expand-ChromiumArchive -ZipPath $zipPath
    Remove-ChromiumBloat -AllowedLocales $KeepLocales
    Install-InitialPreferences -Engine $SearchEngine
    $bundledExts = Install-BundledExtensions -BuildVersion $releaseInfo.TagName
    Invoke-Rebranding -BuildVersion $releaseInfo.TagName
    New-Launchers -BundledExtensions $bundledExts -BuildVersion $releaseInfo.TagName

    $policiesSrc = Join-Path $ConfigDir "policies.reg"
    if (Test-Path $policiesSrc) {
        Copy-Item -Path $policiesSrc -Destination (Join-Path $DistDir "cat_policies.reg") -Force
    }

    $switchScript  = Join-Path $PSScriptRoot "switch_theme.ps1"
    $existingPrefs = Join-Path $env:LOCALAPPDATA "CatBrowser\User Data\Default\Preferences"
    if ((Test-Path $switchScript) -and (Test-Path $existingPrefs)) {
        try { & $switchScript -Theme porcelain -NoRelaunch } catch {}
    }

    $buildMeta = [PSCustomObject]@{
        name             = "Cat Browser"
        upstream_release = $releaseInfo.TagName
        architecture     = $Architecture
        search_engine    = $SearchEngine
        extensions       = $bundledExts
        built_utc        = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    } | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText((Join-Path $DistDir "cat_build.json"), $buildMeta, $Utf8NoBom)

    if (Test-Path $TmpDir) { Remove-Item $TmpDir -Recurse -Force }
    if (-not $KeepCache -and (Test-Path $CacheDir)) {
        Write-Step "Очистка кэша (.cache/)..."
        Remove-Item $CacheDir -Recurse -Force
    }

    $stopwatch.Stop()
    $finalSize = Get-DirectorySizeMB $DistDir

    Write-Host "`n============================================================" -ForegroundColor Green
    Write-Host "  Cat Browser успешно собран за $([math]::Round($stopwatch.Elapsed.TotalSeconds, 1)) сек!" -ForegroundColor Green
    Write-Host "  База:       ungoogled-chromium $($releaseInfo.TagName) ($Architecture)" -ForegroundColor White
    Write-Host "  Папка:      $DistDir" -ForegroundColor White
    Write-Host "  Размер:     $finalSize МБ" -ForegroundColor White
    Write-Host "  Запуск:     $DistDir\CatBrowser.exe" -ForegroundColor White
    Write-Host "============================================================`n" -ForegroundColor Green
}
catch {
    Write-Host "`n[ОШИБКА СБОРКИ] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
