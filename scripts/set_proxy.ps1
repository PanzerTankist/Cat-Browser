<#
.SYNOPSIS
    Переключение сетевого режима Cat Browser: встроенный Tor (по умолчанию), свой прокси или прямое подключение.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$BaseDir   = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$ProxyFile = Join-Path $BaseDir "cat_proxy.txt"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

Clear-Host
Write-Host "=================================================" -ForegroundColor Cyan
Write-Host "   Cat Browser - Режим анонимности (IP / Tor)    " -ForegroundColor Cyan
Write-Host "=================================================" -ForegroundColor Cyan

$modeText = "Встроенный Tor (анонимный IP, по умолчанию)"
if (Test-Path $ProxyFile) {
    $current = (Get-Content $ProxyFile -Encoding UTF8 | Where-Object { $_.Trim() -ne "" -and -not $_.Trim().StartsWith("#") } | Select-Object -First 1)
    if ($current -ieq "DIRECT") {
        $modeText = "Прямое подключение (макс. скорость, реальный IP)"
    } elseif ($current) {
        $modeText = "Свой прокси: $current"
    }
}
Write-Host "Текущий режим: $modeText`n" -ForegroundColor Green

Write-Host "  [1] Встроенный Tor (скрывает IP и страну, по умолчанию)"
Write-Host "  [2] Свой SOCKS5 / HTTP / HTTPS прокси"
Write-Host "  [3] Прямое подключение (без Tor/прокси, макс. скорость)"
Write-Host ""
$choice = Read-Host "Выберите вариант (1-3)"

switch ($choice.Trim()) {
    "1" {
        if (Test-Path $ProxyFile) { Remove-Item $ProxyFile -Force }
        Write-Host "`nВключён встроенный Tor. Перезапустите Cat Browser." -ForegroundColor Green
    }
    "2" {
        Write-Host "`nПримеры: socks5://1.2.3.4:1080  или  http://1.2.3.4:8080" -ForegroundColor Gray
        $custom = (Read-Host "Введите адрес прокси").Trim()
        if ($custom -eq "") {
            Write-Host "Отменено." -ForegroundColor Yellow
        } else {
            [System.IO.File]::WriteAllText($ProxyFile, "# Custom proxy for Cat Browser`r`n$custom`r`n", $Utf8NoBom)
            Write-Host "`nУстановлен прокси: $custom. Перезапустите Cat Browser." -ForegroundColor Green
        }
    }
    "3" {
        [System.IO.File]::WriteAllText($ProxyFile, "# Direct mode (Tor disabled)`r`nDIRECT`r`n", $Utf8NoBom)
        Write-Host "`nВключено прямое подключение (без Tor). Перезапустите Cat Browser." -ForegroundColor Yellow
    }
    default {
        Write-Host "`nНеверный выбор." -ForegroundColor Red
    }
}

Write-Host ""
Read-Host "Нажмите Enter для выхода"
