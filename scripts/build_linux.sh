#!/usr/bin/env bash
set -euo pipefail

# Cat Browser Linux x86_64 Builder
# Produces:
#   - dist/linux/CatBrowser-<VER>-x86_64.AppImage
#   - dist/linux/cat-browser_<VER>_amd64.deb
#   - dist/linux/CatBrowser-<VER>-linux-x86_64.tar.gz

APP_VERSION="${APP_VERSION:-1.2.0}"
TOR_VERSION="${TOR_VERSION:-16.0.3}"
BUILD_FORMATS="${BUILD_FORMATS:-deb}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CACHE_DIR="$REPO_ROOT/.cache/linux"
WORK_DIR="${WORK_DIR:-/tmp/cat-browser-linux-build}"
OUT_DIR="$REPO_ROOT/dist/linux"

mkdir -p "$CACHE_DIR" "$OUT_DIR"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

echo ""
echo "============================================================"
echo "  Cat Browser v${APP_VERSION} — Linux x86_64 Builder"
echo "============================================================"

# 1. Resolve latest ungoogled-chromium-portablelinux x86_64 .tar.xz
echo "[1/6] Resolving latest ungoogled-chromium-portablelinux release..."
UC_INFO="$(python3 - <<'PY'
import json, os, urllib.request, sys
url = "https://api.github.com/repos/ungoogled-software/ungoogled-chromium-portablelinux/releases/latest"
headers = {"User-Agent": "Cat-Browser-Builder/1.1", "Accept": "application/vnd.github+json"}
token = os.environ.get("GITHUB_TOKEN", "").strip()
if token:
    headers["Authorization"] = f"Bearer {token}"
req = urllib.request.Request(url, headers=headers)
with urllib.request.urlopen(req, timeout=20) as r:
    rel = json.loads(r.read().decode("utf-8"))
for a in rel.get("assets", []):
    name = a.get("name", "")
    if name.endswith("_linux.tar.xz"):
        print(rel["tag_name"])
        print(name)
        print(a["browser_download_url"])
        sys.exit(0)
sys.exit(1)
PY
)"
UC_TAG="$(echo "$UC_INFO" | sed -n '1p')"
UC_NAME="$(echo "$UC_INFO" | sed -n '2p')"
UC_URL="$(echo "$UC_INFO" | sed -n '3p')"
echo "  -> Found: $UC_TAG ($UC_NAME)"

UC_ARCHIVE="$CACHE_DIR/$UC_NAME"
if [ ! -f "$UC_ARCHIVE" ]; then
  echo "  -> Downloading $UC_NAME..."
  curl -fL --progress-bar "$UC_URL" -o "$UC_ARCHIVE.part"
  mv "$UC_ARCHIVE.part" "$UC_ARCHIVE"
else
  echo "  -> Using cached $UC_ARCHIVE"
fi

# 2. Extract Ungoogled Chromium
echo "[2/6] Extracting Ungoogled Chromium..."
STAGE="$WORK_DIR/CatBrowser"
mkdir -p "$STAGE"
tar -xf "$UC_ARCHIVE" -C "$WORK_DIR/uc_raw" 2>/dev/null || { mkdir -p "$WORK_DIR/uc_raw"; tar -xf "$UC_ARCHIVE" -C "$WORK_DIR/uc_raw"; }
CHROME_BIN="$(find "$WORK_DIR/uc_raw" -maxdepth 3 -name chrome -type f | head -n 1)"
if [ -z "$CHROME_BIN" ]; then
  echo "ERROR: chrome binary not found in archive!" >&2
  exit 1
fi
cp -a "$(dirname "$CHROME_BIN")/." "$STAGE/"
rm -rf "$WORK_DIR/uc_raw"

# Trim unused locales (keep en-US and ru)
if [ -d "$STAGE/locales" ]; then
  find "$STAGE/locales" -maxdepth 1 -type f -name '*.pak' ! -name 'en-US.pak' ! -name 'ru.pak' -delete
fi

# 3. Download & bundle official Tor Expert Bundle for Linux x86_64
echo "[3/6] Bundling Tor Expert Bundle (${TOR_VERSION}) for Linux x86_64..."
TOR_NAME="tor-expert-bundle-linux-x86_64-${TOR_VERSION}.tar.gz"
TOR_ARCHIVE="$CACHE_DIR/$TOR_NAME"
TOR_URL="https://archive.torproject.org/tor-package-archive/torbrowser/${TOR_VERSION}/${TOR_NAME}"
if [ ! -f "$TOR_ARCHIVE" ]; then
  echo "  -> Downloading $TOR_NAME..."
  curl -fL --progress-bar "$TOR_URL" -o "$TOR_ARCHIVE.part"
  mv "$TOR_ARCHIVE.part" "$TOR_ARCHIVE"
else
  echo "  -> Using cached $TOR_ARCHIVE"
fi
mkdir -p "$WORK_DIR/tor_raw" "$STAGE/tor"
tar -xzf "$TOR_ARCHIVE" -C "$WORK_DIR/tor_raw"
if [ -d "$WORK_DIR/tor_raw/tor" ]; then
  cp -a "$WORK_DIR/tor_raw/tor/." "$STAGE/tor/"
  chmod -R a+rX "$STAGE/tor"
  chmod +x "$STAGE/tor/tor" 2>/dev/null || true
fi
rm -rf "$WORK_DIR/tor_raw"

# 4. Inject Cat Browser config, extensions, launcher, updater, and patch resources.pak
echo "[4/6] Applying Cat Browser config, extensions, and native New Tab / logos..."
cp "$REPO_ROOT/config/initial_preferences" "$STAGE/initial_preferences"
mkdir -p "$STAGE/extensions"
[ -d "$REPO_ROOT/extensions/cat_privacy_shield" ] && cp -a "$REPO_ROOT/extensions/cat_privacy_shield" "$STAGE/extensions/"
# Bundle full uBlock Origin (MV2)
UBO_ZIP="$CACHE_DIR/ublock_mv2.zip"
if [ ! -f "$UBO_ZIP" ]; then
  echo "  -> Downloading latest full uBlock Origin (MV2)..."
  UBO_URL="$(python3 - <<'PY'
import json, urllib.request
req = urllib.request.Request("https://api.github.com/repos/gorhill/uBlock/releases/latest", headers={"User-Agent": "Cat-Browser-Builder/1.2"})
with urllib.request.urlopen(req, timeout=20) as r:
    rel = json.loads(r.read().decode("utf-8"))
for a in rel.get("assets", []):
    if a.get("name", "").endswith("chromium.zip"):
        print(a["browser_download_url"])
        break
PY
)"
  curl -fL --progress-bar "$UBO_URL" -o "$UBO_ZIP.part"
  mv "$UBO_ZIP.part" "$UBO_ZIP"
fi
mkdir -p "$WORK_DIR/ubo_raw"
python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "$UBO_ZIP" "$WORK_DIR/ubo_raw"
UBO_SRC="$(find "$WORK_DIR/ubo_raw" -maxdepth 2 -name manifest.json -type f | head -n 1 | xargs dirname)"
cp -a "$UBO_SRC" "$STAGE/extensions/ublock_ext"
rm -rf "$WORK_DIR/ubo_raw"

cp "$REPO_ROOT/linux/cat-browser" "$STAGE/cat-browser"
cp "$REPO_ROOT/linux/cat-updater" "$STAGE/cat-updater"
chmod +x "$STAGE/cat-browser" "$STAGE/cat-updater"
# Ensure Unix LF line endings
sed -i 's/\r$//' "$STAGE/cat-browser" "$STAGE/cat-updater"
printf '%s' "$APP_VERSION" > "$STAGE/cat_version.txt"
cp "$REPO_ROOT/assets/icons/logo.png" "$STAGE/cat-browser.png"

# Patch locales, native NTP, and logos using our cross-platform Python patcher
python3 "$REPO_ROOT/scripts/patch_resources.py" locales "$STAGE/locales"
python3 "$REPO_ROOT/scripts/patch_resources.py" ntp "$STAGE/resources.pak" "$REPO_ROOT/ui/newtab.html" "$REPO_ROOT/ui/newtab.js"
python3 "$REPO_ROOT/scripts/patch_resources.py" logos "$STAGE" "$REPO_ROOT/assets/icons/cat.ico" "$REPO_ROOT/assets/icons/cat_logo.svg"

# 5. Build Debian .deb package (and optional .tar.gz / .AppImage when BUILD_FORMATS=all)
echo "[5/6] Building .deb package..."
TAR_OUT=""
if [ "$BUILD_FORMATS" = "all" ]; then
  TAR_OUT="$OUT_DIR/CatBrowser-${APP_VERSION}-linux-x86_64.tar.gz"
  tar -czf "$TAR_OUT" -C "$WORK_DIR" CatBrowser
fi

DEB_ROOT="$WORK_DIR/deb_pkg"
mkdir -p "$DEB_ROOT/DEBIAN" \
         "$DEB_ROOT/opt/cat-browser" \
         "$DEB_ROOT/usr/bin" \
         "$DEB_ROOT/usr/share/applications" \
         "$DEB_ROOT/usr/share/icons/hicolor/256x256/apps"

cp -a "$STAGE/." "$DEB_ROOT/opt/cat-browser/"
ln -sf /opt/cat-browser/cat-browser "$DEB_ROOT/usr/bin/cat-browser"
cp "$REPO_ROOT/assets/icons/logo.png" "$DEB_ROOT/usr/share/icons/hicolor/256x256/apps/cat-browser.png"

cat > "$DEB_ROOT/usr/share/applications/cat-browser.desktop" <<'EOF'
[Desktop Entry]
Version=1.0
Name=Cat Browser
GenericName=Web Browser
Comment=Minimal, fast & private browser with built-in Tor
Exec=/usr/bin/cat-browser %U
Terminal=false
Icon=cat-browser
Type=Application
Categories=Network;WebBrowser;
MimeType=text/html;text/xml;application/xhtml+xml;x-scheme-handler/http;x-scheme-handler/https;
StartupWMClass=cat-browser
EOF

INSTALLED_KB="$(du -sk "$DEB_ROOT/opt/cat-browser" | awk '{print $1}')"
cat > "$DEB_ROOT/DEBIAN/control" <<EOF
Package: cat-browser
Version: ${APP_VERSION}
Section: web
Priority: optional
Architecture: amd64
Installed-Size: ${INSTALLED_KB}
Maintainer: PanzerTankist <PanzerTankist@users.noreply.github.com>
Homepage: https://github.com/PanzerTankist/Cat-Browser
Description: Minimal, fast & private browser built on Ungoogled Chromium
 Cat Browser is a lightweight, zero-telemetry web browser with built-in Tor,
 Cat Privacy Shield, native New Tab page, and GitHub Releases updater.
EOF

DEB_OUT="$OUT_DIR/cat-browser_${APP_VERSION}_amd64.deb"
if command -v dpkg-deb >/dev/null 2>&1; then
  dpkg-deb --build --root-owner-group "$DEB_ROOT" "$DEB_OUT" >/dev/null
elif command -v ar >/dev/null 2>&1; then
  echo "  -> dpkg-deb not found, assembling .deb cleanly with ar + tar..."
  DEB_TMP="$WORK_DIR/deb_ar"
  mkdir -p "$DEB_TMP"
  printf '2.0\n' > "$DEB_TMP/debian-binary"
  tar --owner=0 --group=0 -czf "$DEB_TMP/control.tar.gz" -C "$DEB_ROOT/DEBIAN" .
  tar --owner=0 --group=0 -cJf "$DEB_TMP/data.tar.xz" -C "$DEB_ROOT" --exclude='./DEBIAN' .
  rm -f "$DEB_OUT"
  (cd "$DEB_TMP" && ar rcs "$DEB_OUT" debian-binary control.tar.gz data.tar.xz)
else
  echo "  -> Skipping .deb (neither dpkg-deb nor ar installed)"
  DEB_OUT=""
fi

# 6. Build Universal AppImage (only when BUILD_FORMATS=all)
APPIMAGE_OUT=""
if [ "$BUILD_FORMATS" = "all" ]; then
echo "[6/6] Building universal x86_64 AppImage..."
APPDIR="$WORK_DIR/CatBrowser.AppDir"
mkdir -p "$APPDIR/usr/bin"
cp -a "$STAGE/." "$APPDIR/usr/bin/"
cp "$REPO_ROOT/assets/icons/logo.png" "$APPDIR/cat-browser.png"
ln -sf cat-browser.png "$APPDIR/.DirIcon"

cat > "$APPDIR/cat-browser.desktop" <<'EOF'
[Desktop Entry]
Name=Cat Browser
GenericName=Web Browser
Comment=Minimal, fast & private browser with built-in Tor
Exec=cat-browser %U
Icon=cat-browser
Type=Application
Categories=Network;WebBrowser;
StartupWMClass=cat-browser
EOF

cat > "$APPDIR/AppRun" <<'EOF'
#!/usr/bin/env bash
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/bin/cat-browser" "$@"
EOF
chmod +x "$APPDIR/AppRun"

APPIMAGETOOL="$CACHE_DIR/appimagetool-x86_64.AppImage"
if [ ! -x "$APPIMAGETOOL" ]; then
  echo "  -> Downloading appimagetool..."
  curl -fL --progress-bar "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage" -o "$APPIMAGETOOL.part"
  chmod +x "$APPIMAGETOOL.part"
  mv "$APPIMAGETOOL.part" "$APPIMAGETOOL"
fi

APPIMAGE_OUT="$OUT_DIR/CatBrowser-${APP_VERSION}-x86_64.AppImage"
ARCH=x86_64 "$APPIMAGETOOL" --appimage-extract-and-run --no-appstream "$APPDIR" "$APPIMAGE_OUT" >/dev/null
chmod +x "$APPIMAGE_OUT"
fi

rm -rf "$WORK_DIR"

echo ""
echo "============================================================"
echo "  Cat Browser v${APP_VERSION} Linux Build Complete!"
echo "============================================================"
ls -lh "$OUT_DIR"
echo ""
echo "SHA-256 Checksums:"
for f in "$APPIMAGE_OUT" "$DEB_OUT" "$TAR_OUT"; do
  [ -n "$f" ] && [ -f "$f" ] && sha256sum "$f"
done
