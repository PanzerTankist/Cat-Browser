<div align="center">

<!-- Раскомментируй строку ниже, когда добавишь логотип в папку assets/ -->
<!-- <img src="assets/logo.png" alt="Cat Browser Logo" width="96" height="96"> -->

# Cat Browser

**An ultra-minimalist, fast, and privacy-focused web browser for Windows built on Ungoogled Chromium.**

*Zero bloat. Zero telemetry. Total visual quiet.*

[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11%20(x64)-0D0D0F?style=flat-square&logo=windows&logoColor=white)](https://github.com/ВАШ_НИК/Cat-Browser/releases)
[![Engine](https://img.shields.io/badge/Core-Ungoogled%20Chromium-16161A?style=flat-square&logo=googlechrome&logoColor=white)](https://github.com/ungoogled-software/ungoogled-chromium)
[![License](https://img.shields.io/badge/License-MIT-27272A?style=flat-square)](LICENSE)
[![Latest Release](https://img.shields.io/github/v/release/PanzerTankist/Cat-Browser?style=flat-square&color=E4E4E7&labelColor=16161A)](https://github.com/ВАШ_НИК/Cat-Browser/releases)

[Download Latest Release](https://github.com/PanzerTankist/Cat-Browser/releases) · [Report a Bug](https://github.com/PanzerTankist/Cat-Browser/issues) · [Request a Feature](https://github.com/PanzerTankist/Cat-Browser/issues)

</div>

---

<!-- Замени путь на актуальный скриншот браузера -->
![Cat Browser Preview](assets/preview.png)

## Why Cat Browser?

Modern browsers have become overloaded with AI sidebars, shopping widgets, news feeds, and background telemetry. **Cat Browser** is built around the opposite philosophy: a clean, quiet, distraction-free interface powered by the speed and compatibility of **Ungoogled Chromium**.

### Key Features

* **Ultra-Minimalist UI & New Tab** — No weather widgets, news feeds, or visual noise. Just a clean new tab page with two simple controls — add a shortcut or customize the page — and a stripped-back toolbar.
* **Ungoogled Chromium Core** — Full compatibility with modern web standards and Chrome extensions, with Google services, trackers, and background telemetry removed.
* **Privacy Hardened Out of the Box** — Strict defaults enabled from the first launch: HTTPS-Only mode, third-party cookie blocking, WebRTC leak protection, and privacy-respecting search.
* **Lightweight & Fast** — Instant startup and low resource overhead without bloated background services.
* **100% Open Source** — Transparent configuration, build scripts, and packaging.

---

## Installation

1. Go to the [**Releases**](https://github.com/PanzerTankist/Cat-Browser/releases) page.
2. Download the latest `CatBrowserSetup.exe` (or portable `.zip` archive).
3. Run the installer and launch **Cat Browser**.

> **Note on Windows SmartScreen:**  
> Because Cat Browser is a brand-new indie open-source project without a commercial EV code-signing certificate yet, Windows SmartScreen may display an *"Unknown publisher"* warning on first run. Click **More info → Run anyway** to proceed. All build scripts and configurations are publicly available in this repository for inspection.

---

## Building from Source

To build and package **Cat Browser** locally on Windows 10/11 (x64):

```powershell
git clone [https://github.com/ВАШ_НИК/Cat-Browser.git](https://github.com/PanzerTankist/Cat-Browser.git)
cd Cat-Browser
.\build.ps1
