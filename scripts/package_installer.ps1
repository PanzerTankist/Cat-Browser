<#
.SYNOPSIS
    Шаг 5: Упаковывает готовую сборку Cat Browser в единый автономный SFX-установщик CatBrowserSetup.exe.

.DESCRIPTION
    1. Компилирует нативный деинсталлятор Uninstall-CatBrowser.exe и кладёт его внутрь сборки.
    2. Компилирует нативный GUI SFX-загрузчик CatSetupStub.exe (с иконкой cat.ico, без внешних зависимостей).
    3. Сжимает папку сборки в оптимизированный ZIP-архив и склеивает его с CatSetupStub.exe
       (+ 16-байтный футер [Int64 zipOffset]["CATSFX01"]) в единый CatBrowserSetup.exe!
    4. Установщик работает без прав Администратора (в %LOCALAPPDATA%\CatBrowser\Application),
       создаёт ярлыки (Рабочий стол + Пуск), регистрирует Cat Browser в Windows «Приложения по умолчанию»
       (http/https/.html/.pdf/.webp) и добавляет запись в «Установка и удаление программ».

.EXAMPLE
    .\scripts\package_installer.ps1
    .\scripts\package_installer.ps1 -SourceDir "F:\cat_chromium_build\stage\CatBrowser"
#>

[CmdletBinding()]
param(
    [string]$SourceDir = "",
    [string]$OutFile   = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$RepoRoot     = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($SourceDir)) { $SourceDir = Join-Path $RepoRoot "dist\CatBrowser" }
if ([string]::IsNullOrWhiteSpace($OutFile))   { $OutFile   = Join-Path $RepoRoot "dist\CatBrowserSetup.exe" }
$InstallerDir = Join-Path $RepoRoot "installer"
$AssetsDir   = Join-Path $RepoRoot "assets"
$TmpDir      = Join-Path $RepoRoot ".tmp\sfx_build"
$IconPath    = Join-Path $AssetsDir "icons\cat.ico"
$LogoPngPath = Join-Path $AssetsDir "icons\logo.png"
$ManifestPath = Join-Path $InstallerDir "app.manifest"
$CscPath     = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if (-not (Test-Path $SourceDir)) {
    throw "Папка сборки не найдена: $SourceDir. Сначала запустите .\scripts\build.ps1"
}
if (-not (Test-Path $CscPath)) {
    throw "Не найден компилятор C# (.NET Framework 4): $CscPath"
}

if (-not (Test-Path $IconPath)) {
    & (Join-Path $PSScriptRoot "generate_icon.ps1")
}

if (Test-Path $TmpDir) { Remove-Item $TmpDir -Recurse -Force }
New-Item -ItemType Directory -Path $TmpDir -Force | Out-Null

# ---------------------------------------------------------------------------
# 1. Компиляция деинсталлятора, лаунчера и встроенного апдейтера прямо в сборку
# ---------------------------------------------------------------------------
Write-Host "`n[CAT SETUP] 1/4 Компиляция CatBrowser.exe, CatUpdater.exe и Uninstall-CatBrowser.exe..." -ForegroundColor Cyan
$uninstCs  = Join-Path $InstallerDir "CatUninstall.cs"
$uninstExe = Join-Path $SourceDir "Uninstall-CatBrowser.exe"

$uninstArgs = @(
    "/nologo",
    "/target:winexe",
    "/optimize+",
    "/r:System.Windows.Forms.dll",
    "/win32icon:$IconPath",
    "/win32manifest:$ManifestPath",
    "/out:$uninstExe",
    $uninstCs
)
& $CscPath @uninstArgs
if ($LASTEXITCODE -ne 0) { throw "Ошибка компиляции CatUninstall.cs ($LASTEXITCODE)" }

$launcherCs  = Join-Path $RepoRoot "src\CatLauncher.cs"
$launcherExe = Join-Path $SourceDir "CatBrowser.exe"
if (Test-Path $launcherCs) {
    $launcherArgs = @(
        "/nologo",
        "/target:winexe",
        "/optimize+",
        "/win32icon:$IconPath",
        "/out:$launcherExe",
        $launcherCs
    )
    & $CscPath @launcherArgs
    if ($LASTEXITCODE -ne 0) { throw "Ошибка компиляции CatLauncher.cs ($LASTEXITCODE)" }
}

$updaterCs  = Join-Path $RepoRoot "src\CatUpdater.cs"
$updaterExe = Join-Path $SourceDir "CatUpdater.exe"
if (Test-Path $updaterCs) {
    $updaterArgs = @(
        "/nologo",
        "/target:winexe",
        "/optimize+",
        "/r:System.Windows.Forms.dll",
        "/r:System.Drawing.dll",
        "/win32icon:$IconPath",
        "/win32manifest:$ManifestPath",
        "/resource:$LogoPngPath,cat_logo.png",
        "/out:$updaterExe",
        $updaterCs
    )
    & $CscPath @updaterArgs
    if ($LASTEXITCODE -ne 0) { throw "Ошибка компиляции CatUpdater.cs ($LASTEXITCODE)" }
}

[System.IO.File]::WriteAllText((Join-Path $SourceDir "cat_version.txt"), "1.1.0", (New-Object System.Text.UTF8Encoding($false)))

# ---------------------------------------------------------------------------
# 2. Компиляция GUI SFX-загрузчика CatSetupStub.exe
# ---------------------------------------------------------------------------
Write-Host "[CAT SETUP] 2/4 Компиляция GUI-установщика CatSetupStub.exe..." -ForegroundColor Cyan
$setupCs   = Join-Path $InstallerDir "CatSetup.cs"
$stubExe   = Join-Path $TmpDir "CatSetupStub.exe"

$setupArgs = @(
    "/nologo",
    "/target:winexe",
    "/optimize+",
    "/r:System.Windows.Forms.dll",
    "/r:System.Drawing.dll",
    "/r:System.IO.Compression.dll",
    "/r:System.IO.Compression.FileSystem.dll",
    "/win32icon:$IconPath",
    "/win32manifest:$ManifestPath",
    "/resource:$LogoPngPath,cat_logo.png",
    "/out:$stubExe",
    $setupCs
)
& $CscPath @setupArgs
if ($LASTEXITCODE -ne 0) { throw "Ошибка компиляции CatSetup.cs ($LASTEXITCODE)" }

# ---------------------------------------------------------------------------
# 3. Упаковка сборки CatBrowser в payload.zip (Optimal compression)
# ---------------------------------------------------------------------------
Write-Host "[CAT SETUP] 3/4 Сжатие $SourceDir в payload.zip..." -ForegroundColor Cyan
$payloadZip = Join-Path $TmpDir "payload.zip"
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $SourceDir,
    $payloadZip,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $false
)
$zipMB = [math]::Round((Get-Item $payloadZip).Length / 1MB, 2)
Write-Host "  -> Размер сжатого архива: $zipMB МБ" -ForegroundColor Gray

# ---------------------------------------------------------------------------
# 4. Сборка автономного SFX: [CatSetupStub.exe] + [payload.zip] + [Int64 offset]["CATSFX01"]
# ---------------------------------------------------------------------------
Write-Host "[CAT SETUP] 4/4 Сборка $OutFile..." -ForegroundColor Cyan
$outParent = Split-Path -Parent $OutFile
if (-not (Test-Path $outParent)) { New-Item -ItemType Directory -Path $outParent -Force | Out-Null }
if (Test-Path $OutFile) { Remove-Item $OutFile -Force }

$stubBytes = [System.IO.File]::ReadAllBytes($stubExe)
$zipOffset = [int64]$stubBytes.Length

$outFs = [System.IO.File]::Open($OutFile, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
try {
    $outFs.Write($stubBytes, 0, $stubBytes.Length)

    $zipFs = [System.IO.File]::OpenRead($payloadZip)
    try {
        $zipFs.CopyTo($outFs)
    } finally {
        $zipFs.Dispose()
    }

    $offsetBytes = [BitConverter]::GetBytes($zipOffset)
    $magicBytes  = [System.Text.Encoding]::ASCII.GetBytes("CATSFX01")
    $outFs.Write($offsetBytes, 0, $offsetBytes.Length)
    $outFs.Write($magicBytes, 0, $magicBytes.Length)
} finally {
    $outFs.Dispose()
}

Remove-Item $TmpDir -Recurse -Force -ErrorAction SilentlyContinue

$finalMB = [math]::Round((Get-Item $OutFile).Length / 1MB, 2)
Write-Host "`n============================================================" -ForegroundColor Green
Write-Host "  Автономный установщик Cat Browser готов!" -ForegroundColor Green
Write-Host "  Файл:   $OutFile" -ForegroundColor White
Write-Host "  Размер: $finalMB МБ" -ForegroundColor White
Write-Host "  Тихая установка: CatBrowserSetup.exe /S" -ForegroundColor Gray
Write-Host "============================================================`n" -ForegroundColor Green
