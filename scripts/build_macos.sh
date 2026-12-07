#!/usr/bin/env bash
set -euo pipefail

# Cat Browser macOS Builder (runs on macOS / GitHub Actions macos-latest)
# Produces: dist/macos/CatBrowser-<VER>-macos-<ARCH>.dmg (ARCH = arm64 | x86_64)

APP_VERSION="${APP_VERSION:-1.1.0}"
ARCH="${ARCH:-arm64}"
TOR_VERSION="${TOR_VERSION:-16.0.3}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CACHE_DIR="$REPO_ROOT/.cache/macos"
WORK_DIR="${WORK_DIR:-/tmp/cat-browser-macos-build-${ARCH}}"
OUT_DIR="$REPO_ROOT/dist/macos"

mkdir -p "$CACHE_DIR" "$OUT_DIR"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

echo ""
echo "============================================================"
echo "  Cat Browser v${APP_VERSION} — macOS (${ARCH}) Builder"
echo "============================================================"

# 1. Resolve latest ungoogled-chromium-macos DMG for ARCH
echo "[1/6] Resolving latest ungoogled-chromium-macos release (${ARCH})..."
UC_INFO="$(ARCH="$ARCH" python3 - <<'PY'
import json, os, sys, urllib.request
arch = os.environ["ARCH"]
url = "https://api.github.com/repos/ungoogled-software/ungoogled-chromium-macos/releases/latest"
headers = {"User-Agent": "Cat-Browser-Builder/1.1", "Accept": "application/vnd.github+json"}
token = os.environ.get("GITHUB_TOKEN", "").strip()
if token:
    headers["Authorization"] = f"Bearer {token}"
req = urllib.request.Request(url, headers=headers)
with urllib.request.urlopen(req, timeout=20) as r:
    rel = json.loads(r.read().decode("utf-8"))
for a in rel.get("assets", []):
    name = a.get("name", "")
    if name.endswith(f"_{arch}-macos.dmg"):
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

UC_DMG="$CACHE_DIR/$UC_NAME"
if [ ! -f "$UC_DMG" ]; then
  echo "  -> Downloading $UC_NAME..."
  curl -fL --progress-bar "$UC_URL" -o "$UC_DMG.part"
  mv "$UC_DMG.part" "$UC_DMG"
fi

# 2. Mount DMG and copy Chromium.app -> Cat Browser.app
echo "[2/6] Extracting Chromium.app -> Cat Browser.app..."
MOUNT_DIR="$WORK_DIR/mnt"
mkdir -p "$MOUNT_DIR"
hdiutil attach "$UC_DMG" -mountpoint "$MOUNT_DIR" -nobrowse -readonly -quiet
APP_BUNDLE="$WORK_DIR/Cat Browser.app"
cp -R "$MOUNT_DIR/Chromium.app" "$APP_BUNDLE"
hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet

# 3. Generate native Retina .icns icon & update Info.plist
echo "[3/6] Generating macOS .icns icon and updating Info.plist..."
ICONSET="$WORK_DIR/cat.iconset"
mkdir -p "$ICONSET"
SRC_PNG="$REPO_ROOT/assets/icons/logo.png"
for sz in 16 32 64 128 256; do
  sips -z "$sz" "$sz" "$SRC_PNG" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  if [ "$sz2" -le 512 ]; then
    sips -z "$sz2" "$sz2" "$SRC_PNG" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
  fi
done
iconutil -c icns "$ICONSET" -o "$APP_BUNDLE/Contents/Resources/app.icns"

PLIST="$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName Cat Browser" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Cat Browser" "$PLIST" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string Cat Browser" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier org.catbrowser.CatBrowser" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${APP_VERSION}" "$PLIST" 2>/dev/null || true

# 4. Bundle official Tor Expert Bundle for macOS
echo "[4/6] Bundling Tor Expert Bundle (${TOR_VERSION}) for macOS (${ARCH})..."
TOR_ARCH="aarch64"
[ "$ARCH" = "x86_64" ] && TOR_ARCH="x86_64"
TOR_NAME="tor-expert-bundle-macos-${TOR_ARCH}-${TOR_VERSION}.tar.gz"
TOR_ARCHIVE="$CACHE_DIR/$TOR_NAME"
TOR_URL="https://archive.torproject.org/tor-package-archive/torbrowser/${TOR_VERSION}/${TOR_NAME}"
if [ ! -f "$TOR_ARCHIVE" ]; then
  curl -fL --progress-bar "$TOR_URL" -o "$TOR_ARCHIVE.part"
  mv "$TOR_ARCHIVE.part" "$TOR_ARCHIVE"
fi
mkdir -p "$WORK_DIR/tor_raw" "$APP_BUNDLE/Contents/Resources/tor"
tar -xzf "$TOR_ARCHIVE" -C "$WORK_DIR/tor_raw"
if [ -d "$WORK_DIR/tor_raw/tor" ]; then
  cp -R "$WORK_DIR/tor_raw/tor/." "$APP_BUNDLE/Contents/Resources/tor/"
  chmod -R a+rX "$APP_BUNDLE/Contents/Resources/tor"
  chmod +x "$APP_BUNDLE/Contents/Resources/tor/tor" 2>/dev/null || true
fi

# 5. Inject config, extensions, patch resources.pak, and wrap launcher
echo "[5/6] Patching resources.pak and installing Cat Browser launcher..."
RES_DIR="$APP_BUNDLE/Contents/Resources"
cp "$REPO_ROOT/config/initial_preferences" "$RES_DIR/initial_preferences"
mkdir -p "$RES_DIR/extensions"
[ -d "$REPO_ROOT/extensions/cat_privacy_shield" ] && cp -R "$REPO_ROOT/extensions/cat_privacy_shield" "$RES_DIR/extensions/"
[ -d "$REPO_ROOT/extensions/adblock_ext" ] && cp -R "$REPO_ROOT/extensions/adblock_ext" "$RES_DIR/extensions/"
printf '%s' "$APP_VERSION" > "$RES_DIR/cat_version.txt"

FW_RES="$(find "$APP_BUNDLE/Contents/Frameworks" -name "resources.pak" -type f | head -n 1)"
if [ -n "$FW_RES" ]; then
  FW_RES_DIR="$(dirname "$FW_RES")"
  python3 "$REPO_ROOT/scripts/patch_resources.py" ntp "$FW_RES" "$REPO_ROOT/ui/newtab.html" "$REPO_ROOT/ui/newtab.js"
  python3 "$REPO_ROOT/scripts/patch_resources.py" logos "$FW_RES_DIR" "$REPO_ROOT/assets/icons/cat.ico" "$REPO_ROOT/assets/icons/cat_logo.svg"
fi

# Wrap Contents/MacOS/Chromium so launching Cat Browser.app starts Tor & loads extensions
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
mv "$MACOS_DIR/Chromium" "$MACOS_DIR/Chromium.bin"
cat > "$MACOS_DIR/Chromium" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
MACOS_DIR="$(cd "$(dirname "$0")" && pwd)"
RES_DIR="$(cd "$MACOS_DIR/../Resources" && pwd)"
APP_SUPPORT="$HOME/Library/Application Support/CatBrowser"
TOR_DATA="$APP_SUPPORT/TorData"
mkdir -p "$APP_SUPPORT" "$TOR_DATA"

# Start bundled Tor warm in background on 127.0.0.1:9050
TOR_BIN="$RES_DIR/tor/tor"
if [ -x "$TOR_BIN" ] && ! nc -z 127.0.0.1 9050 >/dev/null 2>&1; then
  DYLD_LIBRARY_PATH="$RES_DIR/tor:${DYLD_LIBRARY_PATH:-}" \
    nohup "$TOR_BIN" \
      --SocksPort "127.0.0.1:9050 PreferSOCKSNoAuth" \
      --DataDirectory "$TOR_DATA" \
      --ClientUseIPv6 0 \
      --ConnectionPadding 0 \
      --ReducedConnectionPadding 1 \
      --CircuitBuildTimeout 10 \
      --LearnCircuitBuildTimeout 0 \
      --NumEntryGuards 2 \
      --Log "err file $TOR_DATA/tor.log" \
      >/dev/null 2>&1 &
fi

EXT_LIST=""
if [ -d "$RES_DIR/extensions" ]; then
  for d in "$RES_DIR/extensions"/*; do
    [ -d "$d" ] && [ -f "$d/manifest.json" ] || continue
    [ -z "$EXT_LIST" ] && EXT_LIST="$d" || EXT_LIST="$EXT_LIST,$d"
  done
fi

FLAGS=(
  "--user-data-dir=$APP_SUPPORT/UserData"
  "--no-default-browser-check"
  "--disable-background-networking"
  "--disable-component-update"
  "--disable-domain-reliability"
  "--disable-sync"
  "--no-pings"
  "--disable-breakpad"
  "--force-webrtc-ip-handling-policy=disable_non_proxied_udp"
)
[ -n "$EXT_LIST" ] && FLAGS+=("--load-extension=$EXT_LIST")

exec "$MACOS_DIR/Chromium.bin" "${FLAGS[@]}" "$@"
EOF
chmod +x "$MACOS_DIR/Chromium"

# Ad-hoc sign bundle
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

# 6. Create compressed DMG with /Applications shortcut
echo "[6/6] Creating CatBrowser-${APP_VERSION}-macos-${ARCH}.dmg..."
DMG_STAGE="$WORK_DIR/dmg_stage"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"

DMG_OUT="$OUT_DIR/CatBrowser-${APP_VERSION}-macos-${ARCH}.dmg"
rm -f "$DMG_OUT"
hdiutil create -volname "Cat Browser" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT" >/dev/null

rm -rf "$WORK_DIR"
echo ""
echo "============================================================"
echo "  Cat Browser v${APP_VERSION} macOS (${ARCH}) Build Complete!"
echo "============================================================"
ls -lh "$DMG_OUT"
shasum -a 256 "$DMG_OUT"
