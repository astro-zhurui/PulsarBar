#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

INSTALL=0
RELAUNCH=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --relaunch) INSTALL=1; RELAUNCH=1 ;;
    *) echo "Usage: $0 [--install|--relaunch]" >&2; exit 1 ;;
  esac
done

# Prefer MacOSX26.5.sdk when building with CommandLineTools (avoids Xcode-only SwiftUIMacros)
if [[ -z "${PULSARBAR_SDK_PATH:-}" ]]; then
  if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
    PULSARBAR_SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    PULSARBAR_SDK_VERSION="26.5"
  else
    PULSARBAR_SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
    PULSARBAR_SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
  fi
fi

ARCH="$(uname -m)"
echo "==> Building PulsarBar ($ARCH, SDK ${PULSARBAR_SDK_VERSION:-auto})..."
swift build \
  --build-system native \
  -c release \
  --arch "$ARCH" \
  --sdk "$PULSARBAR_SDK_PATH" \
  -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "${PULSARBAR_SDK_VERSION:-14.0}"

BIN_DIR="$(swift build --build-system native --show-bin-path -c release --arch "$ARCH" --sdk "$PULSARBAR_SDK_PATH")"
EXECUTABLE="$BIN_DIR/PulsarBar"
if [[ ! -x "$EXECUTABLE" ]]; then
  echo "ERROR: Missing compiled binary at $EXECUTABLE" >&2
  exit 1
fi

STAGE="$ROOT/.build/package/PulsarBar.app"
rm -rf "$STAGE"
mkdir -p "$STAGE/Contents/MacOS" \
         "$STAGE/Contents/Resources/Icons" \
         "$STAGE/Contents/Resources/Licenses" \
         "$STAGE/Contents/Helpers"

cp "$EXECUTABLE" "$STAGE/Contents/MacOS/PulsarBar"
chmod +x "$STAGE/Contents/MacOS/PulsarBar"
xcrun strip -x "$STAGE/Contents/MacOS/PulsarBar"

# Embed self-contained CodexBarCLI engine & resource bundle
if [[ ! -x "$ROOT/Vendor/CodexBarEngine/CodexBarCLI" || ! -d "$ROOT/Vendor/CodexBarEngine/CodexBar_CodexBarCore.bundle" ]]; then
  echo "ERROR: Missing Vendor/CodexBarEngine/CodexBarCLI." >&2
  echo "Run ./Scripts/fetch_engine.sh first to fetch the CodexBarCLI engine." >&2
  exit 1
fi
cp "$ROOT/Vendor/CodexBarEngine/CodexBarCLI" "$STAGE/Contents/Helpers/CodexBarCLI"
chmod +x "$STAGE/Contents/Helpers/CodexBarCLI"
ditto "$ROOT/Vendor/CodexBarEngine/CodexBar_CodexBarCore.bundle" \
      "$STAGE/Contents/Helpers/CodexBar_CodexBarCore.bundle"

# Copy icons & third-party MIT license
cp -R "$ROOT/Resources/Icons/." "$STAGE/Contents/Resources/Icons/"
cp "$ROOT/THIRD-PARTY-LICENSES/CodexBar-LICENSE" "$STAGE/Contents/Resources/Licenses/CodexBar-LICENSE"

# Use the same Peek artwork for packaged builds and local regeneration.
ICNS_PATH="$ROOT/Resources/AppIcon.icns"
if [[ ! -f "$ICNS_PATH" ]]; then
  "$ROOT/Scripts/generate_icon.sh"
fi
cp "$ICNS_PATH" "$STAGE/Contents/Resources/AppIcon.icns"

BUNDLE_ID="${PULSARBAR_BUNDLE_ID:-dev.pulsarbar.app}"
cat > "$STAGE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>PulsarBar</string>
    <key>CFBundleDisplayName</key><string>PulsarBar</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key><string>PulsarBar</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.1.0</string>
    <key>CFBundleVersion</key><string>4</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Rui Zhu. Licensed under the MIT License.</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>PulsarBar opens iTerm2 or Terminal when you trigger quick terminal actions.</string>
</dict>
</plist>
PLIST

xattr -cr "$STAGE"
SIGN_ID="${PULSARBAR_SIGN_ID:--}"
codesign --force --sign "$SIGN_ID" "$STAGE/Contents/Helpers/CodexBarCLI"
codesign --force --sign "$SIGN_ID" "$STAGE/Contents/Helpers/CodexBar_CodexBarCore.bundle"
codesign --force --sign "$SIGN_ID" "$STAGE"
codesign --verify --deep --strict --verbose=1 "$STAGE"

echo "==> Built valid bundle: $STAGE"

if [[ "$INSTALL" == "1" ]]; then
  if [[ "$RELAUNCH" == "1" ]]; then
    pkill -x PulsarBar 2>/dev/null || true
    sleep 0.5
  fi
  rm -rf /Applications/PulsarBar.app
  ditto "$STAGE" /Applications/PulsarBar.app
  rm -rf "$STAGE"
  echo "==> Installed to /Applications/PulsarBar.app"
  if [[ "$RELAUNCH" == "1" ]]; then
    open -a /Applications/PulsarBar.app
    echo "==> Launched /Applications/PulsarBar.app"
  fi
fi
