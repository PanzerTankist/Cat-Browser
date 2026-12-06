<#
.SYNOPSIS
    Полная локальная/облачная сборка Cat Browser из исходников Ungoogled Chromium (Windows x64)
    с нашими 5 C++ патчами верхней панели (парящие вкладки, компактный тулбар, squircle-омнибокс).

.DESCRIPTION
    Интегрирует патчи chromium_patches/*.patch прямо в пайплайн ungoogled-chromium-windows (build.py),
    который сам скачивает исходники Chromium, clang, gn и ninja (depot_tools НЕ требуется).
    Рекомендуется: 160+ ГБ свободного места на SSD, 32 ГБ RAM, Visual Studio 2022 (C++ + ATL/MFC) и 7-Zip.

.EXAMPLE
    .\cloud_build\build_in_cloud.ps1 -WorkDir "F:\cat_chromium_build"
#>

[CmdletBinding()]
param(
    [string]$WorkDir = "F:\cat_chromium_build",
    [string]$UngoogledTag = "master",
    [string]$VsPath = "",
    [switch]$ResumeCompile
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot  = Split-Path -Parent $PSScriptRoot
$UcDir     = Join-Path $WorkDir "ungoogled-chromium-windows"
$StageDir  = Join-Path $WorkDir "stage\CatBrowser"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Step([string]$msg) { Write-Host "`n[CAT C++ BUILD] $msg" -ForegroundColor Cyan }
function Write-Info([string]$msg) { Write-Host "  -> $msg" -ForegroundColor Gray }

# ---------------------------------------------------------------------------
# 1. Проверка диска, 7-Zip и Visual Studio 2022 C++ (включая Build Tools)
# ---------------------------------------------------------------------------
$driveLetter = (Split-Path -Qualifier $WorkDir).TrimEnd(":")
$drive = Get-PSDrive -Name $driveLetter -ErrorAction SilentlyContinue
if ($drive -and ($drive.Free / 1GB) -lt 130) {
    throw "На диске ${driveLetter}: свободно $([math]::Round($drive.Free / 1GB, 1)) ГБ. Нужно минимум 130 ГБ."
}

if (-not (Get-Command "7z" -ErrorAction SilentlyContinue)) {
    throw "Не найден 7-Zip (7z.exe) в PATH. Установите: winget install 7zip.7zip (или scoop install 7zip)"
}

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if ([string]::IsNullOrWhiteSpace($VsPath) -and (Test-Path $vswhere)) {
    $VsPath = (& $vswhere -products * -prerelease -latest -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1)
}
if ([string]::IsNullOrWhiteSpace($VsPath)) {
    # Резервный поиск vcvars64.bat на дисках C:, D:, F: (для нестандартных папок установки VS 2022)
    $candidates = @(
        "C:\Program Files\Microsoft Visual Studio\2022\*\VC\Auxiliary\Build\vcvars64.bat",
        "C:\Program Files (x86)\Microsoft Visual Studio\2022\*\VC\Auxiliary\Build\vcvars64.bat",
        "D:\*\Microsoft Visual Studio\2022\*\VC\Auxiliary\Build\vcvars64.bat",
        "D:\Visual Studio*\2022\*\VC\Auxiliary\Build\vcvars64.bat",
        "F:\*\Microsoft Visual Studio\2022\*\VC\Auxiliary\Build\vcvars64.bat",
        "F:\Visual Studio*\2022\*\VC\Auxiliary\Build\vcvars64.bat"
    )
    foreach ($pattern in $candidates) {
        $found = Get-Item $pattern -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) {
            $VsPath = Split-Path (Split-Path (Split-Path (Split-Path $found.FullName)))
            break
        }
    }
}
if ([string]::IsNullOrWhiteSpace($VsPath)) {
    throw "Не найден Visual Studio 2022 (vcvars64.bat). Укажите путь вручную: .\cloud_build\build_in_cloud.ps1 -VsPath `"D:\Путь\К\VS2022\Community`""
}
$vsPath = $VsPath
Write-Info "Visual Studio найден: $vsPath"

# Проверяем наличие ATL/MFC (atlsecurity.h) и Windows SDK Debugging Tools (требует Chromium vs_toolchain.py)
$atlHeader = Get-ChildItem (Join-Path $vsPath "VC\Tools\MSVC") -Filter "atlsecurity.h" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $atlHeader) {
    throw "В Visual Studio 2022 BuildTools отсутствует компонент C++ ATL/MFC (atlsecurity.h). Доставьте его через Visual Studio Installer -> Изменить -> Отдельные компоненты -> 'C++ ATL для последних версий средств сборки (x86 и x64)' и 'C++ MFC'."
}
$cdbExe = "C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\cdb.exe"
if (-not (Test-Path $cdbExe)) {
    Write-Host "  [!] Не найден Windows SDK Debugging Tools (cdb.exe). Если gn gen попросит его: Параметры -> Приложения -> Windows Software Development Kit -> Изменить -> Change -> отметить 'Debugging Tools for Windows'." -ForegroundColor Yellow
}

# Проверяем Windows Long Paths
$longPaths = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem" -Name LongPathsEnabled -ErrorAction SilentlyContinue).LongPathsEnabled
if ($longPaths -ne 1) {
    Write-Host "  [!] Внимание: LongPathsEnabled != 1. Если распаковка исходников упрётся в 260 символов, включите LongPathsEnabled в реестре от имени Администратора." -ForegroundColor Yellow
}

New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null

# ---------------------------------------------------------------------------
# 2. Клонирование ungoogled-chromium-windows
# ---------------------------------------------------------------------------
if (-not (Test-Path $UcDir)) {
    Write-Step "Клонирование ungoogled-chromium-windows ($UngoogledTag)..."
    git clone --recurse-submodules https://github.com/ungoogled-software/ungoogled-chromium-windows.git $UcDir
    if ($UngoogledTag -ne "master") {
        Push-Location $UcDir
        git checkout $UngoogledTag
        git submodule update --init --recursive
        Pop-Location
    }
}

# ---------------------------------------------------------------------------
# 3. Интеграция наших 5 C++ патчей верхней панели + GN флагов в ungoogled-chromium
# ---------------------------------------------------------------------------
Write-Step "Встраивание C++ патчей Cat Browser в ungoogled-chromium-windows..."

$catPatchDst = Join-Path $UcDir "patches\extra\cat-browser"
New-Item -ItemType Directory -Path $catPatchDst -Force | Out-Null
Copy-Item (Join-Path $RepoRoot "chromium_patches\*.patch") -Destination $catPatchDst -Force

$ucSeriesFile = Join-Path $UcDir "patches\series"
$seriesText   = [System.IO.File]::ReadAllText($ucSeriesFile, $Utf8NoBom)
$catSeries    = Get-Content (Join-Path $RepoRoot "chromium_patches\series") | Where-Object { $_.Trim() -ne "" }

foreach ($p in $catSeries) {
    $entry = "extra/cat-browser/$p"
    if ($seriesText -notmatch [regex]::Escape($entry)) {
        $seriesText = $seriesText.TrimEnd() + "`n$entry`n"
        Write-Info "Добавлен патч в series: $entry"
    }
}
[System.IO.File]::WriteAllText($ucSeriesFile, $seriesText, $Utf8NoBom)

# Добавляем наши GN флаги (отключаем тяжёлые PDB символы, чтобы экономить место и ОЗУ)
$flagsGnPath = Join-Path $UcDir "flags.windows.gn"
if (Test-Path $flagsGnPath) {
    $gnText = [System.IO.File]::ReadAllText($flagsGnPath, $Utf8NoBom)
    if ($gnText -notmatch "# Cat Browser overrides") {
        $gnText += "`n# Cat Browser overrides`nsymbol_level = 0`nblink_symbol_level = 0`nv8_symbol_level = 0`nchrome_pgo_phase = 0`n"
        [System.IO.File]::WriteAllText($flagsGnPath, $gnText, $Utf8NoBom)
    }
}

# ---------------------------------------------------------------------------
# 4. Запуск официального build.py в окружении MSVC x64 (vcvars64.bat)
# ---------------------------------------------------------------------------
$vcvars = Join-Path $vsPath "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vcvars)) {
    throw "Не найден $vcvars"
}

$py311Dir = Join-Path $WorkDir "py311"
$py311Exe = Join-Path $py311Dir "python.exe"
$pySetupLines = ""
$pyBin = "python"
if (Test-Path $py311Exe) {
    Write-Info "Используется Python 3.11 для совместимости с gsutil/Chromium: $py311Exe"
    $pySetupLines = "set PATH=$py311Dir;%PATH%`r`nset CLOUDSDK_PYTHON=$py311Exe"
    $pyBin = "`"$py311Exe`""
}

$buildPyArgs = if ($ResumeCompile) { "--ci" } else { "" }

# Если при -ResumeCompile gn.exe уже есть, но build.ninja ещё не сгенерирован (например, после сбоя gn gen),
# удаляем только gn.exe, чтобы build.py --ci заново запустил gn gen (сама сборка gn.exe кэширована в out\Release\gn_build)
$gnExePath = Join-Path $UcDir "build\src\out\Default\gn.exe"
$buildNinjaPath = Join-Path $UcDir "build\src\out\Default\build.ninja"
if ($ResumeCompile -and (Test-Path $gnExePath) -and -not (Test-Path $buildNinjaPath)) {
    Remove-Item $gnExePath -Force
}

Write-Step "Старт компиляции Chromium C++ (на Ryzen 5 9600X + 32 ГБ RAM занимает ~1.5-2.5 часа)..."
$buildRunnerCmd = Join-Path $WorkDir "run_uc_build.cmd"
$cmdBody = @"
@echo off
set DEPOT_TOOLS_WIN_TOOLCHAIN=0
set vs2022_install=$vsPath
set GYP_MSVS_VERSION=2022
set GYP_MSVS_OVERRIDE_PATH=$vsPath
$pySetupLines
call "$vcvars"
if errorlevel 1 exit /b 1
cd /d "$UcDir"
$pyBin build.py $buildPyArgs
"@
[System.IO.File]::WriteAllText($buildRunnerCmd, $cmdBody, $Utf8NoBom)

& cmd.exe /c "`"$buildRunnerCmd`""
if ($LASTEXITCODE -ne 0) {
    throw "Компиляция build.py завершилась с кодом $LASTEXITCODE"
}

# ---------------------------------------------------------------------------
# 5. Постобработка: cat.exe, иконки (cat.exe + chrome.dll), нативный NTP, логотипы, uBOLite
# ---------------------------------------------------------------------------
$outRelease = Join-Path $UcDir "build\src\out\Default"
if (-not (Test-Path (Join-Path $outRelease "chrome.exe"))) {
    throw "Не найден собранный chrome.exe в $outRelease"
}

Write-Step "Финальная сборка Cat Browser (иконки, нативный NTP, логотипы, лаунчер)..."
if (Test-Path $StageDir) { Remove-Item $StageDir -Recurse -Force }
New-Item -ItemType Directory -Path $StageDir -Force | Out-Null

$runtimeFiles = @(
    "chrome.exe", "chrome.dll", "chrome_elf.dll", "chrome_100_percent.pak",
    "chrome_200_percent.pak", "resources.pak", "icudtl.dat",
    "v8_context_snapshot.bin", "vk_swiftshader.dll", "vk_swiftshader_icd.json",
    "vulkan-1.dll", "d3dcompiler_47.dll", "libEGL.dll", "libGLESv2.dll"
)
foreach ($f in $runtimeFiles) {
    $sf = Join-Path $outRelease $f
    if (Test-Path $sf) { Copy-Item $sf -Destination $StageDir -Force }
}

$locDst = Join-Path $StageDir "locales"
New-Item -ItemType Directory -Path $locDst -Force | Out-Null
foreach ($loc in @("en-US.pak", "ru.pak")) {
    $sl = Join-Path $outRelease "locales\$loc"
    if (Test-Path $sl) { Copy-Item $sl -Destination $locDst -Force }
}

Rename-Item (Join-Path $StageDir "chrome.exe") -NewName "cat.exe" -Force
& (Join-Path $RepoRoot "scripts\generate_icon.ps1")
$ico = Join-Path $RepoRoot "assets\icons\cat.ico"
$svg = Join-Path $RepoRoot "assets\icons\cat_logo.svg"
& (Join-Path $RepoRoot "scripts\patch_exe_icon.ps1") -BinaryPath (Join-Path $StageDir "cat.exe") -IcoPath $ico -TargetType ChromiumExe
& (Join-Path $RepoRoot "scripts\patch_exe_icon.ps1") -BinaryPath (Join-Path $StageDir "chrome.dll") -IcoPath $ico -TargetType ChromiumDll
python (Join-Path $RepoRoot "scripts\patch_resources.py") locales $locDst
python (Join-Path $RepoRoot "scripts\patch_resources.py") ntp (Join-Path $StageDir "resources.pak") (Join-Path $RepoRoot "ui\newtab.html") (Join-Path $RepoRoot "ui\newtab.js")
python (Join-Path $RepoRoot "scripts\patch_resources.py") logos $StageDir $ico $svg
Copy-Item (Join-Path $RepoRoot "config\initial_preferences") -Destination (Join-Path $StageDir "initial_preferences") -Force

# Копируем uBlock Origin Lite (если уже скачан в dist\CatBrowser\extensions\ublock_ext), Cat Privacy Shield, темы и утилиты
$existingUbol = Join-Path $RepoRoot "dist\CatBrowser\extensions\ublock_ext"
if (Test-Path $existingUbol) {
    $extDst = Join-Path $StageDir "extensions\ublock_ext"
    New-Item -ItemType Directory -Path (Split-Path $extDst) -Force | Out-Null
    Copy-Item $existingUbol -Destination $extDst -Recurse -Force
}
$privacyShieldSrc = Join-Path $RepoRoot "extensions\cat_privacy_shield"
if (Test-Path $privacyShieldSrc) {
    $psDst = Join-Path $StageDir "extensions\cat_privacy_shield"
    New-Item -ItemType Directory -Path (Split-Path $psDst) -Force | Out-Null
    Copy-Item $privacyShieldSrc -Destination $psDst -Recurse -Force
}
if (Test-Path (Join-Path $RepoRoot "themes")) {
    Copy-Item (Join-Path $RepoRoot "themes") -Destination (Join-Path $StageDir "themes") -Recurse -Force
}
if (Test-Path (Join-Path $RepoRoot "scripts\switch_theme.ps1")) {
    Copy-Item (Join-Path $RepoRoot "scripts\switch_theme.ps1") -Destination (Join-Path $StageDir "Switch-Theme.ps1") -Force
    [System.IO.File]::WriteAllText((Join-Path $StageDir "Switch-Theme.cmd"), "@echo off`r`npowershell -ExecutionPolicy Bypass -File `"%~dp0Switch-Theme.ps1`"`r`n", $Utf8NoBom)
}
if (Test-Path (Join-Path $RepoRoot "scripts\set_proxy.ps1")) {
    Copy-Item (Join-Path $RepoRoot "scripts\set_proxy.ps1") -Destination (Join-Path $StageDir "Set-Proxy.ps1") -Force
    [System.IO.File]::WriteAllText((Join-Path $StageDir "Set-Proxy.cmd"), "@echo off`r`npowershell -ExecutionPolicy Bypass -File `"%~dp0Set-Proxy.ps1`"`r`n", $Utf8NoBom)
}

# Генерируем cat_flags.txt (без --user-agent, т.к. бренд Cat Browser уже вшит в C++ патчем 005!)
$flagsCfg = ([System.IO.File]::ReadAllText((Join-Path $RepoRoot "config\null_flags.json"), $Utf8NoBom)) | ConvertFrom-Json
$flagLines = @("# Cat Browser C++ Custom UI launch flags", "--user-data-dir=$($flagsCfg.user_data_dir_env)") + $flagsCfg.flags
[System.IO.File]::WriteAllText((Join-Path $StageDir "cat_flags.txt"), ($flagLines -join "`r`n") + "`r`n", $Utf8NoBom)

& "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /optimize+ /r:System.Windows.Forms.dll /r:System.Drawing.dll "/win32icon:$ico" "/out:$(Join-Path $StageDir 'CatBrowser.exe')" (Join-Path $RepoRoot "src\CatLauncher.cs")

# Встраиваем официальный Tor (tor.exe) для 1-клик режима анонимности CatBrowser-Tor
$torInstaller = Join-Path $RepoRoot "scripts\install_tor.ps1"
if (Test-Path $torInstaller) {
    try { & $torInstaller -TargetDir $StageDir } catch { Write-Warning "Tor не скачан: $($_.Exception.Message)" }
}
[System.IO.File]::WriteAllText((Join-Path $StageDir "CatBrowser-Tor.cmd"), "@echo off`r`nstart `"`" `"%~dp0CatBrowser.exe`" --tor %*`r`n", $Utf8NoBom)

Write-Host "`n============================================================" -ForegroundColor Green
Write-Host "  Cat Browser (Custom C++ Top Bar) готов!" -ForegroundColor Green
Write-Host "  Запуск: $StageDir\CatBrowser.exe" -ForegroundColor White
Write-Host "============================================================`n" -ForegroundColor Green
