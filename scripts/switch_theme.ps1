<#
.SYNOPSIS
    Null Browser — мгновенное переключение темы верхней панели и дизайна вкладок (Горизонтальные / Вертикальные).

.EXAMPLE
    .\Switch-Theme.ps1 -Theme porcelain -Tabs vertical
    .\Switch-Theme.ps1 -Theme warm -Tabs horizontal
    .\Switch-Theme.ps1   # Интерактивное меню
#>

[CmdletBinding()]
param(
    [ValidateSet("", "porcelain", "warm", "mist", "graphite")]
    [string]$Theme = "",

    [ValidateSet("", "horizontal", "vertical")]
    [string]$Tabs = "",

    [switch]$NoRelaunch
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$UserData  = Join-Path $env:LOCALAPPDATA "CatBrowser\User Data"
$PrefsPath = Join-Path $UserData "Default\Preferences"

# Выбираем режим интерактивно, если параметры не переданы
if ([string]::IsNullOrWhiteSpace($Theme)) {
    Write-Host "`n=== Cat Browser — Темы и дизайн вкладок ===" -ForegroundColor Cyan
    Write-Host "  [1] Cat Porcelain    — Светлый белый монохром (без синевы Chrome)"
    Write-Host "  [2] Cat Warm Paper   — Тёплая бумага"
    Write-Host "  [3] Cat Cool Mist    — Холодный туман"
    Write-Host "  [4] Cat Graphite     — Строгий тёмный графит"
    $choice = Read-Host "`nВыберите тему (1-4, Enter = 1)"
    switch ($choice) {
        "2" { $Theme = "warm" }
        "3" { $Theme = "mist" }
        "4" { $Theme = "graphite" }
        default { $Theme = "porcelain" }
    }
}

if ([string]::IsNullOrWhiteSpace($Tabs)) {
    Write-Host "`nРасположение вкладок:" -ForegroundColor Cyan
    Write-Host "  [1] Горизонтальные (классические сверху)"
    Write-Host "  [2] Вертикальные сбоку (стиль Arc / Zen, сворачивание при наведении)"
    $tChoice = Read-Host "Выберите дизайн вкладок (1-2, Enter = не менять)"
    switch ($tChoice) {
        "1" { $Tabs = "horizontal" }
        "2" { $Tabs = "vertical" }
        default { $Tabs = "" }
    }
}

# Закрываем cat.exe, чтобы Chromium не перезаписал Preferences поверх наших изменений
$running = Get-Process -Name "cat" -ErrorAction SilentlyContinue
if ($running) {
    Write-Host "Закрытие Cat Browser для применения темы..." -ForegroundColor Yellow
    $running | Stop-Process -Force
    Start-Sleep -Milliseconds 600
}

if (-not (Test-Path (Split-Path $PrefsPath))) {
    New-Item -ItemType Directory -Path (Split-Path $PrefsPath) -Force | Out-Null
}

if (Test-Path $PrefsPath) {
    $raw = [System.IO.File]::ReadAllText($PrefsPath, $Utf8NoBom)
    $prefs = $raw | ConvertFrom-Json
} else {
    $prefs = [PSCustomObject]@{}
}

function Set-JsonProp {
    param([PSObject]$Obj, [string]$Name, $Value)
    if ($null -ne $Obj.PSObject.Properties[$Name]) {
        $Obj.PSObject.Properties[$Name].Value = $Value
    } else {
        $Obj | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
    }
}

function Remove-JsonProp {
    param([PSObject]$Obj, [string]$Name)
    if ($null -ne $Obj.PSObject.Properties[$Name]) {
        $Obj.PSObject.Properties.Remove($Name)
    }
}

if ($null -eq $prefs.PSObject.Properties["browser"]) {
    Set-JsonProp $prefs "browser" ([PSCustomObject]@{})
}
if ($null -eq $prefs.browser.PSObject.Properties["theme"]) {
    Set-JsonProp $prefs.browser "theme" ([PSCustomObject]@{})
}

$bt = $prefs.browser.theme
Set-JsonProp $bt "follows_system_colors" $false

# Сбрасываем старую расширенную тему (если была) и ставим нативную Chromium ThemeService схему
if ($null -ne $prefs.PSObject.Properties["extensions"] -and $null -ne $prefs.extensions.PSObject.Properties["theme"]) {
    Set-JsonProp $prefs.extensions.theme "id" ""
}

switch ($Theme) {
    "porcelain" {
        Set-JsonProp $bt "color_scheme2" 1
        Set-JsonProp $bt "is_grayscale2" $true
        Set-JsonProp $bt "color_variant2" 2
        Remove-JsonProp $bt "user_color2"
    }
    "warm" {
        # SkColor 0xFFD6C7AE -> signed int32 -2701394 (Neutral variant)
        Set-JsonProp $bt "color_scheme2" 1
        Set-JsonProp $bt "is_grayscale2" $false
        Set-JsonProp $bt "color_variant2" 2
        Set-JsonProp $bt "user_color2" (-2701394)
    }
    "mist" {
        # SkColor 0xFF9BB4D6 -> signed int32 -6572842 (Neutral variant)
        Set-JsonProp $bt "color_scheme2" 1
        Set-JsonProp $bt "is_grayscale2" $false
        Set-JsonProp $bt "color_variant2" 2
        Set-JsonProp $bt "user_color2" (-6572842)
    }
    "graphite" {
        Set-JsonProp $bt "color_scheme2" 2
        Set-JsonProp $bt "is_grayscale2" $true
        Set-JsonProp $bt "color_variant2" 2
        Remove-JsonProp $bt "user_color2"
    }
}

if (-not [string]::IsNullOrWhiteSpace($Tabs)) {
    if ($null -eq $prefs.PSObject.Properties["vertical_tabs"]) {
        Set-JsonProp $prefs "vertical_tabs" ([PSCustomObject]@{})
    }
    if ($Tabs -eq "vertical") {
        Set-JsonProp $prefs.vertical_tabs "enabled" $true
        Set-JsonProp $prefs.vertical_tabs "expand_on_hover" $true
    } else {
        Set-JsonProp $prefs.vertical_tabs "enabled" $false
    }
}

$outJson = $prefs | ConvertTo-Json -Depth 32 -Compress
[System.IO.File]::WriteAllText($PrefsPath, $outJson, $Utf8NoBom)

Write-Host "[CAT THEME] Применена тема: $Theme$(if($Tabs){ " | Вкладки: $Tabs" })" -ForegroundColor Green

if (-not $NoRelaunch) {
    $launcher = Join-Path $PSScriptRoot "CatBrowser.exe"
    if (-not (Test-Path $launcher)) {
        $launcher = Join-Path (Split-Path -Parent $PSScriptRoot) "dist\CatBrowser\CatBrowser.exe"
    }
    if (Test-Path $launcher) {
        Start-Process -FilePath $launcher
    }
}
