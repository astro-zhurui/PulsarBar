#!/usr/bin/env bash
set -euo pipefail

# Fetches the MIT-licensed CodexBarCLI engine and its resource bundle
# into Vendor/CodexBarEngine/ for bundling inside PulsarBar.app.
#
# Usage:
#   ./Scripts/fetch_engine.sh            # use local /Applications/CodexBar.app or latest GitHub release
#   ./Scripts/fetch_engine.sh v0.87.0    # fetch a specific upstream tag

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/Vendor/CodexBarEngine"
TAG="${1:-}"

mkdir -p "$DEST"

if [[ -z "$TAG" && -x "/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI" && -d "/Applications/CodexBar.app/Contents/Helpers/CodexBar_CodexBarCore.bundle" ]]; then
  echo "==> Copying CodexBarCLI from local /Applications/CodexBar.app..."
  cp "/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI" "$DEST/CodexBarCLI"
  rm -rf "$DEST/CodexBar_CodexBarCore.bundle"
  ditto "/Applications/CodexBar.app/Contents/Helpers/CodexBar_CodexBarCore.bundle" "$DEST/CodexBar_CodexBarCore.bundle"
  chmod +x "$DEST/CodexBarCLI"
  echo "==> Ready: $DEST/CodexBarCLI"
  exit 0
fi

API_URL="https://api.github.com/repos/steipete/CodexBar/releases/latest"
if [[ -n "$TAG" ]]; then
  API_URL="https://api.github.com/repos/steipete/CodexBar/releases/tags/${TAG}"
fi

echo "==> Querying upstream release: $API_URL"
ZIP_URL="$(curl -fsSL "$API_URL" | python3 -c '
import json, sys
data = json.load(sys.stdin)
for a in data.get("assets", []):
    name = a.get("name", "")
    if name.endswith(".zip") and "CodexBar" in name and "dSYM" not in name:
        print(a["browser_download_url"])
        break
')"

if [[ -z "$ZIP_URL" ]]; then
  echo "ERROR: Could not locate CodexBar release zip from $API_URL" >&2
  exit 1
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pulsarbar-engine.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Downloading $ZIP_URL"
curl -fL "$ZIP_URL" -o "$TMP_DIR/CodexBar.zip"
ditto -x -k "$TMP_DIR/CodexBar.zip" "$TMP_DIR/extracted"

APP_PATH="$(find "$TMP_DIR/extracted" -maxdepth 3 -name "CodexBar.app" -type d | head -n 1)"
if [[ -z "$APP_PATH" || ! -x "$APP_PATH/Contents/Helpers/CodexBarCLI" ]]; then
  echo "ERROR: CodexBarCLI not found inside downloaded release archive." >&2
  exit 1
fi

cp "$APP_PATH/Contents/Helpers/CodexBarCLI" "$DEST/CodexBarCLI"
rm -rf "$DEST/CodexBar_CodexBarCore.bundle"
ditto "$APP_PATH/Contents/Helpers/CodexBar_CodexBarCore.bundle" "$DEST/CodexBar_CodexBarCore.bundle"
chmod +x "$DEST/CodexBarCLI"
echo "==> Extracted CodexBarCLI engine to $DEST"
