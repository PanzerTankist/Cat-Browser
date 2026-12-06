<p align="center">
  <img src="assets/icons/logo.png" alt="Cat Browser Logo" width="96" height="96" />
</p>

<h1 align="center">Cat Browser</h1>

<p align="center">
  <strong>Minimal, fast &amp; private Windows browser built on Ungoogled Chromium 158.</strong><br/>
  Zero telemetry. Built-in Tor. macOS Tahoe–style hardware rounded corners.
</p>

<p align="center">
  <a href="https://github.com/PanzerTankist/Cat-Browser/releases/latest">
    <img src="https://img.shields.io/github/v/release/PanzerTankist/Cat-Browser?style=for-the-badge&color=141519&label=Download" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/Chromium-158.0.8127.107-4f46e5?style=for-the-badge" alt="Chromium 158" />
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0ea5e9?style=for-the-badge" alt="Windows x64" />
  <img src="https://img.shields.io/badge/Telemetry-Zero-10b981?style=for-the-badge" alt="Zero Telemetry" />
</p>

<p align="center">
  <img src="assets/screenshots/cat-browser.jpg" alt="Cat Browser Preview" width="760" />
</p>

---

## Features

- **Zero Telemetry & Clean Chromium 158 Core** — Compiled from Ungoogled Chromium (`158.0.8127.107`) with Google accounts, sync, background services, Privacy Sandbox, Cast, Lens, and *"Managed by your organization"* nag banners removed in C++.
- **Built-in Fast Tor + Live Toggle** — Bundled Tor Expert Bundle with warm-circuit startup and a live **`Built-in Tor: ON / OFF`** switch directly in `cat://settings` (no browser restart required).
- **Cat Privacy Shield + uBlock Origin Lite (MV3)** — Blocks ads, trackers, WebRTC IP leaks, geolocation requests, WebGL/Audio fingerprinting, and tracking URL parameters out of the box.
- **Native `cat://` URL Scheme** — Type `cat://settings`, `cat://extensions`, `cat://flags`, and more natively in the address bar.
- **macOS Tahoe–Style Hardware Rounded Corners** — Configurable right in `cat://settings/appearance` (`0px`, `4px`, `8px`, `16px`, `22px`, `28px`) powered by hardware anti-aliased DirectComposition (`IDCompositionRectangleClip`) on Windows 11 with zero border artifacts.
- **Live macOS Window Buttons Toggle** — Switch between authentic top-left macOS traffic lights (with synchronized group hover glyphs) and standard top-right Windows buttons in `cat://settings/appearance` without restarting.
- **Floating Pill Tabs & Compact Omnibox** — Helium-inspired minimal light UI with floating squircle tabs and a compact 30dp address bar patched in C++.
- **Native New Tab Page (`cat://newtab`)** — Embedded directly into `resources.pak` (instant load, no `chrome-extension://` bar), with custom wallpaper upload (stored locally in IndexedDB), real site favicons, 4 color palettes, and optional clock/shortcuts.
- **First-Run Welcome & Import Wizard** — Choose English or Russian, pick Tor or Direct mode, and import Bookmarks, History, Cookies, and Passwords from Chrome, Edge, Brave, Opera, Opera GX, Vivaldi, or Yandex.
- **Modern HiDPI Zero-Admin Installer** — Crisp Per-Monitor V2 DPI installer (`CatBrowserSetup.exe`) that installs into `%LOCALAPPDATA%\CatBrowser\Application` without UAC/Admin rights, registers Windows Default Browser associations, and supports silent install (`/S`).

<p align="center">
  <img src="assets/screenshots/cat-installer.png" alt="Cat Browser Installer" width="460" />
</p>

---

## Installation

1. Download **`CatBrowserSetup.exe`** from [**GitHub Releases**](https://github.com/PanzerTankist/Cat-Browser/releases/latest).
2. Run `CatBrowserSetup.exe` — no Administrator rights required.
3. Optional silent install:
   ```powershell
   .\CatBrowserSetup.exe /S
   ```

> **Note:** Since `CatBrowserSetup.exe` is an independent open-source build without a paid EV code-signing certificate, Windows SmartScreen may show *"Windows protected your PC"* on first run. Click **More info → Run anyway** (you can verify the SHA-256 checksum listed on the release page).

---

## Building from Source

### Requirements
- Windows 10/11 x64
- Visual Studio 2022 Build Tools (Desktop C++ + ATL/MFC) & Windows 11 SDK
- Python 3.11+, 7-Zip, ~150 GB free SSD space, 32 GB RAM (for full C++ Chromium compilation)

### Package Standalone Installer
```powershell
.\scripts\package_installer.ps1 -SourceDir "F:\cat_chromium_build\stage\CatBrowser"
```

### Full C++ Chromium Build
```powershell
.\cloud_build\build_in_cloud.ps1 -WorkDir "F:\cat_chromium_build"
```

---

## Project Structure

```text
Cat-Browser/
├── assets/             # App icons (ICO/PNG/SVG), VisualElements & screenshots
├── chromium_patches/   # Custom C++ patches for Ungoogled Chromium 158
├── config/             # initial_preferences, privacy policies & flags
├── extensions/         # Cat Privacy Shield & uBlock Origin Lite integration
├── installer/          # HiDPI C# SFX installer (CatSetup.cs), app.manifest & uninstaller
├── scripts/            # Build, resource patching & packaging automation
├── src/                # Native CatBrowser.exe launcher & CatWelcome.exe import wizard
├── themes/             # Light/dark minimal browser themes
└── ui/                 # Native New Tab page (newtab.html + newtab.js)
```

---

## Credits

- [Ungoogled Chromium](https://github.com/ungoogled-software/ungoogled-chromium)
- [Tor Project](https://www.torproject.org/)
- [uBlock Origin Lite](https://github.com/uBlockOrigin/uBOL-home)
