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
  curl -fL --retry 3 --progress-bar "$UC_URL" -o "$UC_DMG.part"
  mv "$UC_DMG.part" "$UC_DMG"
fi

# 2. Mount DMG and copy Chromium.app -> Cat Browser.app
echo "[2/6] Extracting Chromium.app -> Cat Browser.app..."
MOUNT_DIR="$WORK_DIR/mnt"
mkdir -p "$MOUNT_DIR"
hdiutil attach "$UC_DMG" -mountpoint "$MOUNT_DIR" -nobrowse -readonly -quiet
SRC_APP="$(find "$MOUNT_DIR" -maxdepth 2 -name "*.app" -type d | head -n 1)"
if [ -z "$SRC_APP" ]; then
  hdiutil detach "$MOUNT_DIR" -force -quiet || true
  echo "ERROR: No .app bundle found inside $UC_DMG" >&2
  exit 1
fi
APP_BUNDLE="$WORK_DIR/Cat Browser.app"
cp -R "$SRC_APP" "$APP_BUNDLE"
hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet

# 3. Generate native Retina .icns icon (strictly valid iconutil sizes) & update Info.plist
echo "[3/6] Generating macOS .icns icon and updating Info.plist..."
ICONSET="$WORK_DIR/cat.iconset"
mkdir -p "$ICONSET"
SRC_PNG="$REPO_ROOT/assets/icons/logo.png"

sips -s format png -z 16 16     "$SRC_PNG" --out "$ICONSET/icon_16x16.png"      >/dev/null
sips -s format png -z 32 32     "$SRC_PNG" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
sips -s format png -z 32 32     "$SRC_PNG" --out "$ICONSET/icon_32x32.png"      >/dev/null
sips -s format png -z 64 64     "$SRC_PNG" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
sips -s format png -z 128 128   "$SRC_PNG" --out "$ICONSET/icon_128x128.png"    >/dev/null
sips -s format png -z 256 256   "$SRC_PNG" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -s format png -z 256 256   "$SRC_PNG" --out "$ICONSET/icon_256x256.png"    >/dev/null
sips -s format png -z 512 512   "$SRC_PNG" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -s format png -z 512 512   "$SRC_PNG" --out "$ICONSET/icon_512x512.png"    >/dev/null
sips -s format png -z 1024 1024 "$SRC_PNG" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP_BUNDLE/Contents/Resources/app.icns"

APP_VERSION="$APP_VERSION" PLIST_PATH="$APP_BUNDLE/Contents/Info.plist" python3 - <<'PY'
import os, plistlib
p = os.environ["PLIST_PATH"]
with open(p, "rb") as f:
    data = plistlib.load(f)
data["CFBundleName"] = "Cat Browser"
data["CFBundleDisplayName"] = "Cat Browser"
data["CFBundleIdentifier"] = "org.catbrowser.CatBrowser"
data["CFBundleShortVersionString"] = os.environ["APP_VERSION"]
with open(p, "wb") as f:
    plistlib.dump(data, f)
PY

# 4. Bundle official Tor Expert Bundle for macOS
echo "[4/6] Bundling Tor Expert Bundle (${TOR_VERSION}) for macOS (${ARCH})..."
TOR_ARCH="aarch64"
[ "$ARCH" = "x86_64" ] && TOR_ARCH="x86_64"
TOR_NAME="tor-expert-bundle-macos-${TOR_ARCH}-${TOR_VERSION}.tar.gz"
TOR_ARCHIVE="$CACHE_DIR/$TOR_NAME"
TOR_URL="https://archive.torproject.org/tor-package-archive/torbrowser/${TOR_VERSION}/${TOR_NAME}"
if [ ! -f "$TOR_ARCHIVE" ]; then
  curl -fL --retry 3 --progress-bar "$TOR_URL" -o "$TOR_ARCHIVE.part"
  mv "$TOR_ARCHIVE.part" "$TOR_ARCHIVE"
fi
mkdir -p "$WORK_DIR/tor_raw" "$APP_BUNDLE/Contents/Resources/tor"
tar -xzf "$TOR_ARCHIVE" -C "$WORK_DIR/tor_raw"
if [ -d "$WORK_DIR/tor_raw/tor" ]; then
  cp -R "$WORK_DIR/tor_raw/tor/." "$APP_BUNDLE/Contents/Resources/tor/"
  chmod -R a+rX "$APP_BUNDLE/Contents/Resources/tor"
  chmod +x "$APP_BUNDLE/Contents/Resources/tor/tor" 2>/dev/null || true
fi

# 5. Inject config, extensions, patch resources.pak, and compile native Mach-O launcher
echo "[5/6] Patching resources.pak and compiling native Mach-O launcher (${ARCH})..."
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

# Compile a native Mach-O C launcher so codesign + Gatekeeper work cleanly
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
ORIG_EXEC="$(PLIST_PATH="$APP_BUNDLE/Contents/Info.plist" python3 -c 'import os,plistlib; print(plistlib.load(open(os.environ["PLIST_PATH"],"rb")).get("CFBundleExecutable","Chromium"))')"
mv "$MACOS_DIR/$ORIG_EXEC" "$MACOS_DIR/${ORIG_EXEC}.bin"

LAUNCHER_C="$WORK_DIR/cat_mac_launcher.c"
cat > "$LAUNCHER_C" <<EOF
#include <arpa/inet.h>
#include <dirent.h>
#include <libgen.h>
#include <mach-o/dyld.h>
#include <netinet/in.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

extern char **environ;

static int is_tor_open(void) {
  int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) return 0;
  struct timeval tv = {0, 200000};
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
  setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_port = htons(9050);
  addr.sin_addr.s_addr = inet_addr("127.0.0.1");
  int ok = (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0);
  close(fd);
  return ok;
}

static void mkdir_p(const char *path) {
  char tmp[2048];
  snprintf(tmp, sizeof(tmp), "%s", path);
  for (char *p = tmp + 1; *p; p++) {
    if (*p == '/') {
      *p = 0;
      mkdir(tmp, 0755);
      *p = '/';
    }
  }
  mkdir(tmp, 0755);
}

int main(int argc, char **argv) {
  char exe_path[2048];
  uint32_t sz = sizeof(exe_path);
  if (_NSGetExecutablePath(exe_path, &sz) != 0) return 1;
  char resolved[2048];
  if (!realpath(exe_path, resolved)) snprintf(resolved, sizeof(resolved), "%s", exe_path);

  char dir_buf[2048];
  snprintf(dir_buf, sizeof(dir_buf), "%s", resolved);
  char *macos_dir = dirname(dir_buf);

  char real_bin[2048];
  snprintf(real_bin, sizeof(real_bin), "%s/%s.bin", macos_dir, "${ORIG_EXEC}");

  char res_dir[2048];
  snprintf(res_dir, sizeof(res_dir), "%s/../Resources", macos_dir);

  const char *home = getenv("HOME");
  if (!home) home = "/tmp";
  char user_data[2048], tor_data[2048], tor_log[2048];
  snprintf(user_data, sizeof(user_data), "%s/Library/Application Support/CatBrowser/UserData", home);
  snprintf(tor_data, sizeof(tor_data), "%s/Library/Application Support/CatBrowser/TorData", home);
  snprintf(tor_log, sizeof(tor_log), "err file %s/tor.log", tor_data);
  mkdir_p(user_data);
  mkdir_p(tor_data);

  int force_direct = 0;
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--direct") == 0) force_direct = 1;
  }

  char tor_bin[2048], tor_dir[2048];
  snprintf(tor_dir, sizeof(tor_dir), "%s/tor", res_dir);
  snprintf(tor_bin, sizeof(tor_bin), "%s/tor", tor_dir);

  if (!force_direct && access(tor_bin, X_OK) == 0 && !is_tor_open()) {
    setenv("DYLD_LIBRARY_PATH", tor_dir, 1);
    char *tor_argv[] = {
      tor_bin,
      "--SocksPort", "127.0.0.1:9050 PreferSOCKSNoAuth",
      "--DataDirectory", tor_data,
      "--ClientUseIPv6", "0",
      "--ConnectionPadding", "0",
      "--ReducedConnectionPadding", "1",
      "--CircuitBuildTimeout", "10",
      "--LearnCircuitBuildTimeout", "0",
      "--NumEntryGuards", "2",
      "--Log", tor_log,
      NULL
    };
    pid_t pid = 0;
    posix_spawn(&pid, tor_bin, NULL, NULL, tor_argv, environ);
  }

  char ext_dir[2048], ext_arg[8192];
  snprintf(ext_dir, sizeof(ext_dir), "%s/extensions", res_dir);
  ext_arg[0] = 0;
  DIR *d = opendir(ext_dir);
  if (d) {
    struct dirent *ent;
    while ((ent = readdir(d)) != NULL) {
      if (ent->d_name[0] == '.') continue;
      char mf[2048];
      snprintf(mf, sizeof(mf), "%s/%s/manifest.json", ext_dir, ent->d_name);
      if (access(mf, R_OK) != 0) continue;
      if (ext_arg[0] == 0) {
        snprintf(ext_arg, sizeof(ext_arg), "--load-extension=%s/%s", ext_dir, ent->d_name);
      } else {
        strncat(ext_arg, ",", sizeof(ext_arg) - strlen(ext_arg) - 1);
        strncat(ext_arg, ext_dir, sizeof(ext_arg) - strlen(ext_arg) - 1);
        strncat(ext_arg, "/", sizeof(ext_arg) - strlen(ext_arg) - 1);
        strncat(ext_arg, ent->d_name, sizeof(ext_arg) - strlen(ext_arg) - 1);
      }
    }
    closedir(d);
  }

  char ud_arg[2100];
  snprintf(ud_arg, sizeof(ud_arg), "--user-data-dir=%s", user_data);

  const char *base_flags[] = {
    ud_arg,
    "--no-default-browser-check",
    "--disable-background-networking",
    "--disable-component-update",
    "--disable-domain-reliability",
    "--disable-sync",
    "--no-pings",
    "--disable-breakpad",
    "--force-webrtc-ip-handling-policy=disable_non_proxied_udp"
  };
  int n_base = (int)(sizeof(base_flags) / sizeof(base_flags[0]));
  char **new_argv = calloc((size_t)(argc + n_base + 4), sizeof(char *));
  int k = 0;
  new_argv[k++] = real_bin;
  for (int i = 0; i < n_base; i++) new_argv[k++] = (char *)base_flags[i];
  if (ext_arg[0] != 0) new_argv[k++] = ext_arg;
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--direct") == 0 || strcmp(argv[i], "--tor") == 0) continue;
    new_argv[k++] = argv[i];
  }
  new_argv[k] = NULL;

  execv(real_bin, new_argv);
  return 127;
}
EOF

clang -arch "$ARCH" -O2 -Wall -o "$MACOS_DIR/$ORIG_EXEC" "$LAUNCHER_C"
chmod +x "$MACOS_DIR/$ORIG_EXEC" "$MACOS_DIR/${ORIG_EXEC}.bin"

# Ad-hoc sign bundle cleanly
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

# 6. Create compressed DMG with /Applications shortcut (with retry against Spotlight lock)
echo "[6/6] Creating CatBrowser-${APP_VERSION}-macos-${ARCH}.dmg..."
DMG_STAGE="$WORK_DIR/dmg_stage"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"

DMG_OUT="$OUT_DIR/CatBrowser-${APP_VERSION}-macos-${ARCH}.dmg"
rm -f "$DMG_OUT"
for attempt in 1 2 3; do
  if hdiutil create -volname "Cat Browser" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT" >/dev/null; then
    break
  fi
  echo "  -> hdiutil attempt $attempt busy, retrying in 3s..."
  sleep 3
done

rm -rf "$WORK_DIR"
echo ""
echo "============================================================"
echo "  Cat Browser v${APP_VERSION} macOS (${ARCH}) Build Complete!"
echo "============================================================"
ls -lh "$DMG_OUT"
shasum -a 256 "$DMG_OUT"
